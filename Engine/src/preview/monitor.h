/* Lets the app watch and listen while the tape plays. Losing data here never affects a recording. */
#ifndef MONITOR_H
#define MONITOR_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include "preview/noise_preview.h"

enum { MONITOR_SOUND_BYTES = 96000 }; /* half a second; adapters deliver sound in 0.1 s bursts */

typedef struct {
    const char *picture_path; /* NULL for none. Replaced whole, so a reader never sees half a picture. */
    size_t picture_bytes;
    bool pal;
    unsigned long pictures;
    NoisePreview *noise; /* NULL while it isn't wanted */
    int sound_pipe; /* -1 for none */
    uint8_t waiting[MONITOR_SOUND_BYTES];
    size_t waiting_bytes;
} Monitor;

/* `sound_path` names a FIFO that the reader has already opened, or is NULL. */
void monitor_open(Monitor *monitor, const char *picture_path, const char *sound_path, bool pal);
void monitor_picture(Monitor *monitor, const uint8_t *yuyv); /* passes on every second picture */
/* While this is on, the file holds two pictures instead: without noise reduction, and with it below. */
void monitor_preview_noise(Monitor *monitor, bool on);
/* Queues sound with the offset removed and the gain applied, as it will be in the movie. */
void monitor_sound(Monitor *monitor, const int16_t *stereo, size_t frames, const double offset[2]);
/* Sends as much queued sound as the pipe will take. A named pipe holds only 8 KB, so call this often. */
void monitor_flush(Monitor *monitor);
void monitor_close(Monitor *monitor);

#endif
