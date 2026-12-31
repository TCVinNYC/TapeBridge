#include "movie/recording.h"
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/param.h>
#include <sys/stat.h>
#include <sys/statvfs.h>
#include <unistd.h>
#include "movie/encoder.h"
#include "movie/movie.h"

static const unsigned long long SPARE_BYTES = 256ULL * 1024 * 1024;

struct Recording {
    Format format;
    Encoder *encoder;
    FILE *sound;
    bool damaged;
    char path[MAXPATHLEN], video_path[MAXPATHLEN + 40], sound_path[MAXPATHLEN + 40], joined_path[MAXPATHLEN + 40];
};

static unsigned long long file_bytes(const char *path) {
    struct stat info;
    return stat(path, &info) == 0 ? (unsigned long long)info.st_size : 0;
}

Recording *recording_start(const char *path, bool pal, const Format *format) {
    if (access(path, F_OK) == 0) {
        fprintf(stderr, "%s already exists. It was not replaced.\n", path);
        return NULL;
    }
    Recording *r = calloc(1, sizeof(*r));
    if (!r) return NULL;
    r->format = *format;
    int id = getpid();
    snprintf(r->path, sizeof(r->path), "%s", path);
    snprintf(r->video_path, sizeof(r->video_path), "%s.video-%d.%s", r->path, id, format->codec == CODEC_PRORES ? "mov" : "mkv");
    snprintf(r->sound_path, sizeof(r->sound_path), "%s.audio-%d.pcm", r->path, id);
    snprintf(r->joined_path, sizeof(r->joined_path), "%s.final-%d.tmp", r->path, id);
    int file = open(r->sound_path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0600);
    r->sound = file < 0 ? NULL : fdopen(file, "wb");
    r->encoder = r->sound ? encoder_start(r->video_path, pal, format) : NULL;
    if (r->encoder) return r;
    perror("Couldn't start the recording");
    if (r->sound) {
        fclose(r->sound);
        unlink(r->sound_path);
    }
    free(r);
    return NULL;
}

bool recording_add_picture(Recording *r, const uint8_t *yuyv) {
    if (!encoder_add(r->encoder, yuyv)) r->damaged = true;
    return !r->damaged;
}

bool recording_add_sound(Recording *r, const int16_t *stereo, size_t frames) {
    if (fwrite(stereo, 4, frames, r->sound) != frames) r->damaged = true;
    return !r->damaged;
}

unsigned long long recording_video_bytes(const Recording *r) { return file_bytes(r->video_path); }

bool recording_has_room(const Recording *r) {
    struct statvfs disk;
    if (statvfs(r->sound_path, &disk) != 0) return true;
    unsigned long long available = (unsigned long long)disk.f_bavail * disk.f_frsize;
    return available >= file_bytes(r->video_path) + file_bytes(r->sound_path) + SPARE_BYTES;
}

bool recording_finish(Recording *r, const SoundPlan *plan, double keep_seconds) {
    bool saved = fclose(r->sound) == 0;
    saved = encoder_finish(r->encoder) && saved && !r->damaged;
    saved = saved && movie_join(r->video_path, r->sound_path, r->joined_path, &r->format, plan, keep_seconds) &&
            renamex_np(r->joined_path, r->path, RENAME_EXCL) == 0;
    if (saved) {
        unlink(r->video_path);
        unlink(r->sound_path);
    } else fprintf(stderr, "The movie couldn't be finished. Its picture and sound are safe in:\n%s\n%s\n", r->video_path, r->sound_path);
    free(r);
    return saved;
}
