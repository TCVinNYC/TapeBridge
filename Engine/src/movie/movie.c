#include "movie/movie.h"
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <strings.h>
#include <unistd.h>
#include "ffmpeg/ffmpeg.h"
#include "source/picture.h"

/* Removes the constant offset some adapters add, and the thump that removing it causes at the start. */
#define CLEAN_START "highpass=f=12,afade=t=in:d=0.15,"
#define FROM_THE_START "aresample=48000:first_pts=0," /* silence fills any gap, and what comes before the picture is cut */

static bool run(const Arguments *args) {
    pid_t pid = ffmpeg_start(args, NULL, 0);
    return pid && ffmpeg_wait(pid) == 0;
}

/* Runs `args` with a temporary name added. The real name appears only once the file is whole. */
static bool run_into(Arguments *args, const char *output) {
    char working[MOVIE_WORKING_NAME];
    movie_working_name(output, working);
    ARGUMENTS_ADD(args, working);
    return movie_settle(working, output, run(args));
}

void movie_working_name(const char *output, char out[MOVIE_WORKING_NAME]) { snprintf(out, MOVIE_WORKING_NAME, "%s.working-%d.tmp", output, getpid()); }

bool movie_settle(const char *working, const char *output, bool is_whole) {
    if (is_whole && renamex_np(working, output, RENAME_EXCL) == 0) return true;
    unlink(working);
    return false;
}

static void sound_filters(const char *start, const SoundPlan *plan, const char *end, MovieSoundFilters out) {
    char planned[SOUND_FILTERS_SIZE];
    sound_plan_filters(plan, planned);
    snprintf(out, sizeof(MovieSoundFilters), "%s%s%s", start, planned, end);
}

void movie_sound_filters(const SoundPlan *plan, MovieSoundFilters out) {
    if (plan) sound_filters(FROM_THE_START CLEAN_START, plan, "anull", out);
    else snprintf(out, sizeof(MovieSoundFilters), FROM_THE_START "anull");
}

bool movie_join(const char *video, const char *raw_sound, const char *output, const Format *f, const SoundPlan *plan, double keep_seconds) {
    MovieSoundFilters filters;
    char bitrate[16], keep[24], planned[SOUND_FILTERS_SIZE];
    bool master = format_is_master(f), mkv = format_container(f) == CONTAINER_MKV;
    sound_plan_filters(plan, planned);
    /* In a master, sound that isn't to be changed is stored exactly as it was heard. */
    sound_filters(master && !*planned ? "" : CLEAN_START, plan, "apad", filters);
    snprintf(bitrate, sizeof(bitrate), "%dk", f->audio_kbps);

    Arguments args = {0};
    ARGUMENTS_ADD(&args, "-i", video, "-f", "s16le", "-ar", "48000", "-ac", "2", "-i", raw_sound,
                  "-map", "0:V:0", "-map", "1:a:0", "-c:v", "copy");
    if (f->codec == CODEC_HEVC_HARDWARE && !mkv) ARGUMENTS_ADD(&args, "-tag:v", "hvc1"); /* or QuickTime won't open it */
    if (master) ARGUMENTS_ADD(&args, "-c:a", "pcm_s16le");
    else ARGUMENTS_ADD(&args, "-c:a", "aac", "-b:a", bitrate);
    if (!master && !mkv) ARGUMENTS_ADD(&args, "-movflags", "+faststart");
    if (keep_seconds > 0) {
        snprintf(keep, sizeof(keep), "%.3f", keep_seconds);
        ARGUMENTS_ADD(&args, "-t", keep);
    }
    ARGUMENTS_ADD(&args, "-af", filters, "-shortest", "-f", format_container_name(f), output);
    return run(&args);
}

bool movie_copy(const char *master, const char *output, const Format *f, const SoundPlan *plan) {
    MovieSoundFilters filters;
    char picture[LOOK_FILTERS_SIZE + 260], look[LOOK_FILTERS_SIZE], crop[64] = "";
    sound_filters(CLEAN_START, plan, "anull", filters);
    if (f->crop.width) snprintf(crop, sizeof(crop), ",crop=%d:%d:%d:%d", f->crop.width, f->crop.height, f->crop.x, f->crop.y);
    look_filters(&f->look, &(LookPictures){.matrix = "bt601", .result = "yuv420p"}, look);
    snprintf(picture, sizeof(picture), "bwdif=mode=send_field:parity=" PICTURE_ORDER ":deint=all%s%s%s%s", f->clean_picture ? "," CLEAN_PICTURE : "", crop, *look ? "," : "", look);
    Arguments args = {0};
    ARGUMENTS_ADD(&args, "-i", master, "-vf", picture, "-c:v", "libx264", "-preset", "veryfast", "-crf", "18", "-pix_fmt", "yuv420p",
                  "-af", filters, "-c:a", "aac", "-b:a", "192k", "-movflags", "+faststart", "-f", "mp4");
    return run_into(&args, output);
}

bool movie_measure(const char *movie, double from, double to, SoundMeter *meter) {
    int ends[2];
    char start[24], length[24];
    if (pipe(ends) < 0) return false;
    snprintf(start, sizeof(start), "%.3f", from);
    snprintf(length, sizeof(length), "%.3f", to - from);
    Arguments args = {0};
    if (from > 0) ARGUMENTS_ADD(&args, "-ss", start);
    if (to > from) ARGUMENTS_ADD(&args, "-t", length);
    ARGUMENTS_ADD(&args, "-i", movie, "-map", "0:a:0", "-af", CLEAN_START "anull", "-c:a", "pcm_s16le", "-ar", "48000", "-ac", "2", "-f", "s16le", "pipe:3");
    pid_t pid = ffmpeg_start(&args, &ends[1], 1);
    close(ends[1]);
    FILE *sound = fdopen(ends[0], "rb");
    int16_t stereo[4096 * 2];
    size_t frames;
    while (sound && (frames = fread(stereo, 4, 4096, sound)) > 0) sound_meter_add(meter, stereo, frames);
    if (sound) fclose(sound);
    else close(ends[0]);
    return pid && ffmpeg_wait(pid) == 0;
}

bool movie_fix_sound(const char *movie, const char *output, const Format *f, const SoundPlan *plan, int offset_ms) {
    MovieSoundFilters filters;
    char bitrate[16], offset[24];
    const char *dot = strrchr(output, '.');
    bool mkv = dot && !strcasecmp(dot, ".mkv"), mov = dot && !strcasecmp(dot, ".mov");
    snprintf(bitrate, sizeof(bitrate), "%dk", f->audio_kbps);
    snprintf(offset, sizeof(offset), "%.3f", offset_ms / 1000.0);
    movie_sound_filters(plan, filters);
    Arguments args = {0};
    /* The movie twice: once for its picture, and once for its sound, moved in time. */
    ARGUMENTS_ADD(&args, "-i", movie, "-itsoffset", offset, "-i", movie, "-map", "0:V:0", "-map", "1:a:0", "-af", filters, "-c:v", "copy");
    if (mkv || mov) ARGUMENTS_ADD(&args, "-c:a", "pcm_s16le", "-f", mkv ? "matroska" : "mov");
    else ARGUMENTS_ADD(&args, "-c:a", "aac", "-b:a", bitrate, "-movflags", "+faststart", "-f", "mp4");
    return run_into(&args, output);
}
