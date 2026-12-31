#include "preview/noise_preview.h"
#include <fcntl.h>
#include <pthread.h>
#include <signal.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/resource.h>
#include <unistd.h>
#include "ffmpeg/byte_queue.h"
#include "ffmpeg/ffmpeg.h"
#include "format/look.h"
#include "preview/picture_file.h"
#include "source/picture.h"

enum { WAITING_PICTURES = 30, POLITENESS = 10 };

struct NoisePreview {
    const char *path;
    size_t picture_bytes;
    pid_t ffmpeg;
    ByteQueue *queue;
    FILE *results;
    pthread_t thread;
    atomic_bool is_showing;
};

static void *show_results(void *argument) {
    NoisePreview *preview = argument;
    size_t both = preview->picture_bytes * 2;
    uint8_t *pictures = malloc(both);
    while (pictures && fread(pictures, both, 1, preview->results) == 1) {
        atomic_store(&preview->is_showing, true);
        picture_file_replace(preview->path, "noise", pictures, both);
    }
    free(pictures);
    return NULL;
}

/* FFmpeg reads pictures as its pipe:3 and answers through pipe:4. */
static pid_t start_ffmpeg(bool pal, int in, int out) {
    char filters[400];
    snprintf(filters, sizeof(filters), "bwdif=mode=send_field:parity=" PICTURE_ORDER ":deint=all,split[plain][noisy];[noisy]" CLEAN_PICTURE "[clean];[plain][clean]vstack,fps=%s",
             pal ? "25/2" : "15000/1001"); /* as often as the ordinary preview */
    Arguments args = {0};
    ARGUMENTS_ADD(&args, "-f", "rawvideo", "-pixel_format", "yuyv422", "-video_size", pal ? "720x576" : "720x480", "-framerate", pal ? "25" : "30000/1001", "-i", "pipe:3",
                  "-vf", filters, "-c:v", "rawvideo", "-pix_fmt", "yuyv422", "-flush_packets", "1", "-f", "rawvideo", "pipe:4");
    pid_t pid = ffmpeg_start(&args, (const int[]){in, out}, 2);
    if (pid) setpriority(PRIO_PROCESS, (id_t)pid, POLITENESS); /* a recording comes first */
    return pid;
}

NoisePreview *noise_preview_start(const char *path, bool pal) {
    int in[2], out[2];
    NoisePreview *preview = calloc(1, sizeof(*preview));
    if (!preview) return NULL;
    preview->path = path;
    preview->picture_bytes = picture_bytes(pal);
    if (pipe(in) < 0) {
        free(preview);
        return NULL;
    }
    if (pipe(out) < 0) {
        close(in[0]);
        close(in[1]);
        free(preview);
        return NULL;
    }
    preview->ffmpeg = start_ffmpeg(pal, in[0], out[1]);
    close(in[0]);
    close(out[1]);
    preview->results = fdopen(out[0], "rb");
    preview->queue = byte_queue_open(in[1], preview->picture_bytes * WAITING_PICTURES);
    if (preview->ffmpeg && preview->results && preview->queue && pthread_create(&preview->thread, NULL, show_results, preview) == 0) return preview;
    if (preview->ffmpeg) kill(preview->ffmpeg, SIGKILL);
    if (preview->queue) byte_queue_close(preview->queue);
    if (preview->results) fclose(preview->results);
    else close(out[0]);
    if (preview->ffmpeg) ffmpeg_wait(preview->ffmpeg);
    free(preview);
    return NULL;
}

bool noise_preview_add(NoisePreview *preview, const uint8_t *yuyv) { return byte_queue_push(preview->queue, yuyv, preview->picture_bytes); }
bool noise_preview_is_showing(const NoisePreview *preview) { return atomic_load(&preview->is_showing); }

void noise_preview_stop(NoisePreview *preview) {
    /* Nothing it still holds is worth waiting for, and once it is gone neither thread has anything to wait for. */
    kill(preview->ffmpeg, SIGKILL);
    byte_queue_close(preview->queue);
    pthread_join(preview->thread, NULL);
    fclose(preview->results);
    ffmpeg_wait(preview->ffmpeg);
    free(preview);
}
