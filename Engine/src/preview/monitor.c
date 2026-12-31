#include "preview/monitor.h"
#include <fcntl.h>
#include <math.h>
#include <string.h>
#include <unistd.h>
#include "preview/picture_file.h"
#include "source/picture.h"

void monitor_open(Monitor *monitor, const char *picture_path, const char *sound_path, bool pal) {
    *monitor = (Monitor){.picture_path = picture_path, .picture_bytes = picture_bytes(pal), .pal = pal, .sound_pipe = -1};
    if (sound_path) monitor->sound_pipe = open(sound_path, O_WRONLY | O_NONBLOCK | O_CLOEXEC);
}

void monitor_preview_noise(Monitor *monitor, bool on) {
    if (on == (monitor->noise != NULL) || !monitor->picture_path) return;
    if (!on) noise_preview_stop(monitor->noise);
    monitor->noise = on ? noise_preview_start(monitor->picture_path, monitor->pal) : NULL;
}

void monitor_picture(Monitor *monitor, const uint8_t *yuyv) {
    if (!monitor->picture_path) return;
    if (monitor->noise && !noise_preview_add(monitor->noise, yuyv)) monitor_preview_noise(monitor, false);
    if (monitor->noise && noise_preview_is_showing(monitor->noise)) return;
    if (monitor->pictures++ % 2 == 0) picture_file_replace(monitor->picture_path, "live", yuyv, monitor->picture_bytes);
}

void monitor_sound(Monitor *monitor, const int16_t *stereo, size_t frames, const double offset[2]) {
    size_t size = frames * 4;
    if (monitor->sound_pipe < 0) return;
    if (monitor->waiting_bytes + size > sizeof(monitor->waiting)) monitor->waiting_bytes = 0; /* the listener fell behind: skip ahead */
    if (size > sizeof(monitor->waiting)) return;
    for (size_t i = 0; i < frames * 2; i++) {
        int16_t sample = (int16_t)fmax(-32768, fmin(32767, stereo[i] - offset[i & 1]));
        memcpy(monitor->waiting + monitor->waiting_bytes + i * 2, &sample, 2);
    }
    monitor->waiting_bytes += size;
}

void monitor_flush(Monitor *monitor) {
    enum { CHUNK = 256 }; /* a pipe takes all of a write this small or none, so left and right never swap */
    size_t sent = 0;
    while (monitor->waiting_bytes - sent >= CHUNK && write(monitor->sound_pipe, monitor->waiting + sent, CHUNK) == CHUNK) sent += CHUNK;
    if (!sent) return;
    monitor->waiting_bytes -= sent;
    memmove(monitor->waiting, monitor->waiting + sent, monitor->waiting_bytes);
}

void monitor_close(Monitor *monitor) {
    monitor_preview_noise(monitor, false);
    if (monitor->sound_pipe >= 0) close(monitor->sound_pipe);
    monitor->sound_pipe = -1;
}
