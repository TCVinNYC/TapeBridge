/* One recording on disk. While it runs, picture and sound are kept in separate working files beside
 * the final name; they are deleted only once the finished movie is safely in place. */
#ifndef RECORDING_H
#define RECORDING_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include "format/format.h"
#include "sound/sound.h"

typedef struct Recording Recording;

Recording *recording_start(const char *path, bool pal, const Format *format); /* NULL if it can't start */
bool recording_add_picture(Recording *recording, const uint8_t *yuyv);
bool recording_add_sound(Recording *recording, const int16_t *stereo, size_t frames);
unsigned long long recording_video_bytes(const Recording *recording);
/* False when there is no longer room to finish: joining needs space for a second copy. */
bool recording_has_room(const Recording *recording);
/* Joins and names the movie, then frees the recording. If this fails, the working files are kept.
 * With `keep_seconds`, only that much of the start is kept; 0 keeps everything. */
bool recording_finish(Recording *recording, const SoundPlan *plan, double keep_seconds);

#endif
