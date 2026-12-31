#include "movie/clip.h"
#include <fcntl.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include "ffmpeg/ffmpeg.h"
#include "format/look.h"
#include "movie/movie.h"

enum { SCREEN_WIDTH = 1920, SCREEN_HEIGHT = 1080, FASTEST = 60 };

/* --- Finding out what a clip is --- */

enum { MOST_STREAMS = 32 };

typedef struct {
    char type[16], codec[24], matrix[24], transfer[24], order[16], shape[24], usual_rate[24], average_rate[24];
    int width, height;
    double rotation;
    bool is_cover; /* a still such as a song's sleeve */
} Stream;

typedef struct {
    Stream streams[MOST_STREAMS];
    double seconds;
    bool interlaced;
} Findings;

/* One line of FFprobe's "flat" output: a dotted name, an equals sign and a value, quoted if it's text. */
static void read_line(char *line, Findings *f) {
    char *value = strchr(line, '=');
    if (!value) return;
    *value++ = 0;
    value[strcspn(value, "\n")] = 0;
    size_t length = strlen(value);
    if (length >= 2 && *value == '"') {
        value[length - 1] = 0;
        value++;
    }
    int index, used = 0;
    if (!strcmp(line, "format.duration")) f->seconds = atof(value);
    else if (!strncmp(line, "frames.", 7) && strstr(line, ".interlaced_frame")) f->interlaced |= *value == '1';
    if (sscanf(line, "streams.stream.%d.%n", &index, &used) != 1 || !used || index < 0 || index >= MOST_STREAMS) return;
    const char *field = line + used;
    Stream *stream = &f->streams[index];
    const struct { const char *name; char *text; size_t size; } texts[] = {
        {"codec_type", stream->type, sizeof(stream->type)}, {"codec_name", stream->codec, sizeof(stream->codec)},
        {"color_space", stream->matrix, sizeof(stream->matrix)}, {"color_transfer", stream->transfer, sizeof(stream->transfer)},
        {"field_order", stream->order, sizeof(stream->order)}, {"sample_aspect_ratio", stream->shape, sizeof(stream->shape)},
        {"r_frame_rate", stream->usual_rate, sizeof(stream->usual_rate)}, {"avg_frame_rate", stream->average_rate, sizeof(stream->average_rate)}};
    for (size_t i = 0; i < sizeof(texts) / sizeof(*texts); i++)
        if (!strcmp(field, texts[i].name)) snprintf(texts[i].text, texts[i].size, "%s", value);
    if (!strcmp(field, "width")) stream->width = atoi(value);
    else if (!strcmp(field, "height")) stream->height = atoi(value);
    else if (!strcmp(field, "disposition.attached_pic")) stream->is_cover = *value == '1';
    else if (strstr(field, ".rotation")) stream->rotation = atof(value);
}

/* The one FFmpeg calls "0:V:0" or "0:a:0". NULL if there is none. */
static const Stream *first_stream(const Findings *f, const char *type) {
    for (int i = 0; i < MOST_STREAMS; i++)
        if (!strcmp(f->streams[i].type, type) && !f->streams[i].is_cover) return &f->streams[i];
    return NULL;
}

static double fraction(const char *text) {
    int top = 0, bottom = 0;
    return sscanf(text, "%d/%d", &top, &bottom) == 2 && top > 0 && bottom > 0 ? (double)top / bottom : 0;
}

/* A steady rate for a clip that may not have one: phones and screen recorders often skip pictures. */
static void choose_rate(Clip *clip, const Stream *stream) {
    static const int standard[][2] = {{24000, 1001}, {24, 1}, {25, 1}, {30000, 1001}, {30, 1}, {48, 1}, {50, 1}, {60000, 1001}, {60, 1}};
    double rate = fraction(stream->usual_rate), average = fraction(stream->average_rate);
    /* The usual rate keeps the smoothest parts smooth, but is sometimes just how finely time is counted. */
    if (average > FASTEST + 0.1) average = 0; /* some files make this up */
    if (average && (rate > FASTEST + 0.1 || rate < average)) rate = average;
    if (!rate) rate = 25;
    if (rate > FASTEST) rate = FASTEST;
    clip->rate_top = (int)lround(rate * 1000);
    clip->rate_bottom = 1000;
    double nearest = 0.02;
    for (size_t i = 0; i < sizeof(standard) / sizeof(*standard); i++) {
        double distance = fabs((double)standard[i][0] / standard[i][1] / rate - 1);
        if (distance >= nearest) continue;
        nearest = distance;
        clip->rate_top = standard[i][0];
        clip->rate_bottom = standard[i][1];
    }
    if (clip->interlaced && rate <= FASTEST / 2.0 + 0.1) clip->rate_top *= 2;
}

static const char *choose_matrix(const Stream *stream) {
    if (!strcmp(stream->matrix, "bt709")) return "bt709";
    if (!strncmp(stream->matrix, "bt2020", 6)) return "bt2020";
    if (!strcmp(stream->matrix, "smpte170m") || !strcmp(stream->matrix, "bt470bg")) return "bt601";
    return stream->height > 576 ? "bt709" : "bt601"; /* what players assume when a clip doesn't say */
}

static bool probe(const char *path, Findings *findings) {
    int ends[2];
    if (pipe(ends) < 0) return false;
    Arguments args = {0};
    /* The first packets are decoded too, because containers are often wrong about interlacing. */
    ARGUMENTS_ADD(&args, "-read_intervals", "%+#100", "-show_entries",
                  "format=duration:frame=interlaced_frame:stream=codec_type,codec_name,width,height,sample_aspect_ratio,field_order,r_frame_rate,avg_frame_rate,color_space,color_transfer"
                  ":stream_disposition=attached_pic:stream_side_data=rotation", "-of", "flat", path);
    pid_t pid = ffprobe_start(&args, ends[1]);
    close(ends[1]);
    FILE *report = fdopen(ends[0], "r");
    char line[512];
    while (report && fgets(line, sizeof(line), report)) read_line(line, findings);
    if (report) fclose(report);
    else close(ends[0]);
    return pid && ffmpeg_wait(pid) == 0;
}

bool clip_open(const char *path, Clip *clip) {
    static Findings found;
    *clip = (Clip){.shape = "1/1"};
    found = (Findings){0};
    if (!probe(path, &found)) return false;
    const Stream *picture = first_stream(&found, "video"), *sound = first_stream(&found, "audio");
    if (!picture || found.seconds <= 0 || picture->width < 16 || picture->height < 16) return false;
    clip->seconds = found.seconds;
    clip->interlaced = found.interlaced || (*picture->order && strcmp(picture->order, "progressive") && strcmp(picture->order, "unknown"));
    clip->high_dynamic_range = !strcmp(picture->transfer, "smpte2084") || !strcmp(picture->transfer, "arib-std-b67");
    snprintf(clip->picture_codec, sizeof(clip->picture_codec), "%s", picture->codec);
    if (sound) snprintf(clip->sound_codec, sizeof(clip->sound_codec), "%s", sound->codec);
    bool sideways = fabs(fmod(fabs(picture->rotation), 180) - 90) < 1;
    clip->width = (sideways ? picture->height : picture->width) & ~1;
    clip->height = (sideways ? picture->width : picture->height) & ~1;
    int across, down;
    if (sscanf(picture->shape, "%d:%d", &across, &down) == 2 && across > 0 && down > 0)
        snprintf(clip->shape, sizeof(clip->shape), "%d/%d", sideways ? down : across, sideways ? across : down);
    clip->matrix = choose_matrix(picture);
    choose_rate(clip, picture);
    return true;
}

void clip_report(const Clip *c) {
    printf("CLIP seconds=%.3f width=%d height=%d shape=%s rate=%d/%d interlaced=%d hdr=%d picture=%s sound=%s\n", c->seconds, c->width, c->height,
           c->shape, c->rate_top, c->rate_bottom, c->interlaced, c->high_dynamic_range, c->picture_codec, *c->sound_codec ? c->sound_codec : "none");
}

const char *clip_problem(const Clip *clip, const ClipEdit *edit, const Format *f) {
    if (f->crop.width && (f->crop.x + f->crop.width > clip->width || f->crop.y + f->crop.height > clip->height)) return "The crop doesn't fit inside the picture.";
    if (edit->from >= clip->seconds) return "The clip ends before the chosen start.";
    if (f->codec != CODEC_H264 && f->codec != CODEC_PRORES) return "Clips are saved with --codec h264 or prores.";
    return NULL;
}

/* --- Pictures --- */

typedef struct { int width, height; } Size;

static Size picture_size(const Clip *clip, const Format *f) {
    return f->crop.width ? (Size){f->crop.width, f->crop.height} : (Size){clip->width, clip->height};
}

/* Whole pictures at a steady rate, cropped, still in the clip's own colours. */
static void whole_pictures(const Clip *clip, const Format *f, char *out, size_t size) {
    Size kept = picture_size(clip, f);
    snprintf(out, size, "%sfps=fps=%d/%d:start_time=0,crop=%d:%d:%d:%d:exact=1%s", clip->interlaced ? "bwdif=mode=send_field:parity=auto:deint=all," : "",
             clip->rate_top, clip->rate_bottom, kept.width, kept.height, f->crop.width ? f->crop.x : 0, f->crop.width ? f->crop.y : 0, f->clean_picture ? "," CLEAN_PICTURE : "");
}

/* Only the chosen part is read. FFmpeg finds the exact picture, not just the nearest easy one. */
typedef struct { char from[24], length[24]; } Part;
static void add_clip(Arguments *args, Part *part, const ClipEdit *edit, const char *path) {
    if (edit->from > 0) {
        snprintf(part->from, sizeof(part->from), "%.4f", edit->from);
        ARGUMENTS_ADD(args, "-ss", part->from);
    }
    if (edit->to > edit->from) {
        snprintf(part->length, sizeof(part->length), "%.4f", edit->to - edit->from);
        ARGUMENTS_ADD(args, "-t", part->length);
    }
    ARGUMENTS_ADD(args, "-i", path);
}

/* The same part for its sound, which may be moved in time. */
typedef struct { char from[24], length[24], delay[24]; } SoundPart;
static void add_clip_for_sound(Arguments *args, SoundPart *part, const ClipEdit *edit, const char *path) {
    double start = edit->from - edit->sound_offset_ms / 1000.0;
    if (start > 0) {
        snprintf(part->from, sizeof(part->from), "%.4f", start);
        ARGUMENTS_ADD(args, "-ss", part->from);
    } else if (start < 0) {
        snprintf(part->delay, sizeof(part->delay), "%.4f", -start);
        ARGUMENTS_ADD(args, "-itsoffset", part->delay);
    }
    if (edit->to > edit->from) {
        snprintf(part->length, sizeof(part->length), "%.4f", edit->to - edit->from);
        ARGUMENTS_ADD(args, "-t", part->length);
    }
    ARGUMENTS_ADD(args, "-i", path);
}

/* Starts sending pictures to a FIFO. Waits until the app has opened its end. */
static pid_t send_pictures(const char *path, const Clip *clip, const ClipEdit *edit, const Format *f, Size size, const char *fifo) {
    char whole[320], filters[512];
    Part part;
    whole_pictures(clip, f, whole, sizeof(whole));
    snprintf(filters, sizeof(filters), "%s,scale=%d:%d:in_color_matrix=%s:out_range=pc:flags=bicubic+accurate_rnd+full_chroma_int,format=bgra", whole, size.width, size.height, clip->matrix);
    printf("PICTURES width=%d height=%d rate=%d/%d\n", size.width, size.height, clip->rate_top, clip->rate_bottom);
    int end = open(fifo, O_WRONLY | O_CLOEXEC);
    if (end < 0) return 0;
    Arguments args = {0};
    add_clip(&args, &part, edit, path);
    ARGUMENTS_ADD(&args, "-map", "0:V:0", "-vf", filters, "-c:v", "rawvideo", "-f", "rawvideo", "pipe:3");
    pid_t pid = ffmpeg_start(&args, &end, 1);
    close(end);
    return pid;
}

/* --- Playing --- */

static pid_t send_sound(const char *path, const ClipEdit *edit, const SoundPlan *plan, const char *fifo) {
    SoundPart part;
    MovieSoundFilters filters;
    movie_sound_filters(plan, filters);
    int end = open(fifo, O_WRONLY | O_CLOEXEC);
    if (end < 0) return 0;
    Arguments args = {0};
    add_clip_for_sound(&args, &part, edit, path);
    ARGUMENTS_ADD(&args, "-map", "0:a:0", "-af", filters, "-ac", "2", "-c:a", "pcm_s16le", "-f", "s16le", "pipe:3");
    pid_t pid = ffmpeg_start(&args, &end, 1);
    close(end);
    return pid;
}

bool clip_play(const char *path, const Clip *clip, const ClipEdit *edit, const Format *f, const SoundPlan *plan, const char *pictures, const char *sound) {
    Size size = picture_size(clip, f);
    double fit = fmin(1, fmin((double)SCREEN_WIDTH / size.width, (double)SCREEN_HEIGHT / size.height));
    size = (Size){(int)(size.width * fit) & ~1, (int)(size.height * fit) & ~1};
    pid_t showing = pictures ? send_pictures(path, clip, edit, f, size, pictures) : 0;
    pid_t sounding = sound && *clip->sound_codec ? send_sound(path, edit, plan, sound) : 0;
    /* The app closes its end when it has seen enough, which FFmpeg reports as a failure. It isn't one. */
    if (showing) ffmpeg_wait(showing);
    if (sounding) ffmpeg_wait(sounding);
    return true;
}

/* --- Making a new movie --- */

/* Passes on how far FFmpeg has got. */
static void follow_progress(int end) {
    char line[128];
    FILE *report = fdopen(end, "r");
    while (report && fgets(line, sizeof(line), report)) {
        long long microseconds;
        if (sscanf(line, "out_time_us=%lld", &microseconds) == 1 && microseconds > 0) printf("PROGRESS seconds=%.1f\n", (double)microseconds / 1e6);
    }
    if (report) fclose(report);
    else close(end);
}

static bool copies_into(const char *codec, bool mp4) {
    static const char *const kinds[] = {"aac", "alac", "mp3", "ac3"};
    for (size_t i = 0; mp4 && i < sizeof(kinds) / sizeof(*kinds); i++)
        if (!strcmp(codec, kinds[i])) return true;
    return !mp4 && !strcmp(codec, "pcm_s16le");
}

bool clip_render(const char *path, const Clip *clip, const ClipEdit *edit, const Format *f, const SoundPlan *plan, const char *output) {
    bool mp4 = f->codec == CODEC_H264, detour = edit->detour_out && edit->detour_back;
    const char *pixels = mp4 ? "yuv420p" : "yuv422p10le";
    const Size size = picture_size(clip, f), large = {size.width * edit->enlarge, size.height * edit->enlarge};
    char filters[LOOK_FILTERS_SIZE + 700], look[LOOK_FILTERS_SIZE], whole[320], enlarge[64] = "", dimensions[24], rate[24], crf[8], bitrate[16], profile[8], length[24];
    MovieSoundFilters sound;
    Part picture_part;
    SoundPart sound_part;
    look_filters(&f->look, &(LookPictures){.matrix = clip->matrix, .result = pixels, .are_rgb = detour}, look);
    whole_pictures(clip, f, whole, sizeof(whole));
    if (edit->enlarge > 1 && !detour) snprintf(enlarge, sizeof(enlarge), ",scale=%d:%d:flags=lanczos", large.width, large.height);
    snprintf(filters, sizeof(filters), "%s%s%s%s,setsar=%s,format=%s", detour ? "null" : whole, *look ? "," : "", look, enlarge, edit->shape ? edit->shape : clip->shape, pixels);
    snprintf(dimensions, sizeof(dimensions), "%dx%d", large.width, large.height);
    snprintf(rate, sizeof(rate), "%d/%d", clip->rate_top, clip->rate_bottom);
    snprintf(crf, sizeof(crf), "%d", f->crf);
    snprintf(bitrate, sizeof(bitrate), "%dk", f->audio_kbps);
    snprintf(profile, sizeof(profile), "%d", f->prores_profile);
    snprintf(length, sizeof(length), "%.4f", (edit->to > edit->from ? edit->to : clip->seconds) - edit->from);

    int progress[2], pipes[2] = {-1, -1}, pipe_count = 1;
    if (pipe(progress) < 0) return false;
    pipes[0] = progress[1];
    fcntl(progress[0], F_SETFD, FD_CLOEXEC);
    Arguments args = {0};
    ARGUMENTS_ADD(&args, "-progress", "pipe:3");
    pid_t sender = 0;
    if (detour) {
        sender = send_pictures(path, clip, edit, f, size, edit->detour_out);
        pipes[1] = sender ? open(edit->detour_back, O_RDONLY | O_CLOEXEC) : -1;
        if (pipes[1] < 0) {
            close(progress[0]);
            close(progress[1]);
            return false;
        }
        pipe_count = 2;
        ARGUMENTS_ADD(&args, "-f", "rawvideo", "-pixel_format", "bgra", "-video_size", dimensions, "-framerate", rate, "-i", "pipe:4");
    } else add_clip(&args, &picture_part, edit, path);
    bool has_sound = *clip->sound_codec, is_whole = edit->from <= 0 && edit->to <= 0 && !edit->sound_offset_ms;
    if (has_sound) add_clip_for_sound(&args, &sound_part, edit, path);
    ARGUMENTS_ADD(&args, "-map", "0:V:0", "-vf", filters);
    if (has_sound) {
        ARGUMENTS_ADD(&args, "-map", "1:a:0");
        if (!plan && is_whole && copies_into(clip->sound_codec, mp4)) ARGUMENTS_ADD(&args, "-c:a", "copy");
        else {
            movie_sound_filters(plan, sound);
            ARGUMENTS_ADD(&args, "-af", sound, "-ar", "48000", "-ac", "2");
            if (mp4) ARGUMENTS_ADD(&args, "-c:a", "aac", "-b:a", bitrate);
            else ARGUMENTS_ADD(&args, "-c:a", "pcm_s16le");
        }
    }
    if (!is_whole) ARGUMENTS_ADD(&args, "-t", length); /* sound that was moved doesn't outlast the picture */
    if (mp4) ARGUMENTS_ADD(&args, "-c:v", "libx264", "-preset", "veryfast", "-crf", crf);
    else ARGUMENTS_ADD(&args, "-c:v", "prores_ks", "-profile:v", profile);
    bool is_601 = !strcmp(clip->matrix, "bt601");
    const char *matrix = is_601 ? "smpte170m" : !strcmp(clip->matrix, "bt2020") ? "bt2020nc" : "bt709";
    ARGUMENTS_ADD(&args, "-colorspace", matrix, "-color_range", "tv", "-movflags", "+faststart", "-f", mp4 ? "mp4" : "mov");

    char working[MOVIE_WORKING_NAME];
    movie_working_name(output, working);
    ARGUMENTS_ADD(&args, working);
    pid_t maker = ffmpeg_start(&args, pipes, pipe_count);
    for (int i = 0; i < pipe_count; i++) close(pipes[i]);
    follow_progress(progress[0]);
    bool sent = !sender || ffmpeg_wait(sender) == 0, made = maker && ffmpeg_wait(maker) == 0;
    return movie_settle(working, output, sent && made);
}
