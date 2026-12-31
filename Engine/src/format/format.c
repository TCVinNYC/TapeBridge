#include "format/format.h"
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "source/picture.h"

Format format_default(void) {
    return (Format){.codec = CODEC_H264, .crf = 18, .video_kbps = 6000, .audio_kbps = 192, .prores_profile = 2};
}

bool parse_int(const char *text, int min, int max, int *result) {
    char *end;
    errno = 0;
    long value = strtol(text, &end, 10);
    if (errno || end == text || *end || value < min || value > max) return false;
    *result = (int)value;
    return true;
}

/* Position of `value` in a NULL-terminated list, or -1. */
static int choice(const char *value, const char *const *names) {
    for (int i = 0; names[i]; i++)
        if (!strcmp(value, names[i])) return i;
    return -1;
}

static bool parse_crop(const char *text, Crop *crop) {
    char extra;
    if (sscanf(text, "%d:%d:%d:%d%c", &crop->x, &crop->y, &crop->width, &crop->height, &extra) != 4) return false;
    bool even = !((crop->x | crop->y | crop->width | crop->height) & 1);
    return even && crop->x >= 0 && crop->y >= 0 && crop->width >= 64 && crop->width <= 8192 && crop->height >= 64 && crop->height <= 8192;
}

int format_set(Format *f, const char *name, const char *value) {
    /* Orders match the enums in format.h. */
    static const char *const codecs[] = {"h264", "h264-hw", "hevc-hw", "prores", "ffv1", NULL};
    static const char *const containers[] = {"mp4", "mov", "mkv", NULL};
    static const char *const sizes[] = {"native", "square-sd", "720p", "1080p", NULL};
    static const char *const motions[] = {"double", "single", "off", NULL};
    static const char *const rates[] = {"quality", "bitrate", NULL};
    static const char *const aspects[] = {"4:3", "16:9", NULL};
    int index = 0;
    bool valid;
    if (!strcmp(name, "--codec")) { valid = (index = choice(value, codecs)) >= 0; if (valid) f->codec = (Codec)index; }
    else if (!strcmp(name, "--container")) { valid = (index = choice(value, containers)) >= 0; if (valid) f->container = (Container)(index + CONTAINER_MP4); }
    else if (!strcmp(name, "--resolution")) { valid = (index = choice(value, sizes)) >= 0; if (valid) f->size = (OutputSize)index; }
    else if (!strcmp(name, "--deinterlace")) { valid = (index = choice(value, motions)) >= 0; if (valid) f->motion = (Motion)index; }
    else if (!strcmp(name, "--rate-control")) { valid = (index = choice(value, rates)) >= 0; f->constant_bitrate = index == 1; }
    else if (!strcmp(name, "--aspect")) { valid = (index = choice(value, aspects)) >= 0; f->widescreen = index == 1; }
    else if (!strcmp(name, "--crf")) valid = parse_int(value, 12, 35, &f->crf);
    else if (!strcmp(name, "--video-kbps")) valid = parse_int(value, 500, 40000, &f->video_kbps);
    else if (!strcmp(name, "--audio-kbps")) valid = parse_int(value, 96, 320, &f->audio_kbps);
    else if (!strcmp(name, "--prores-profile")) valid = parse_int(value, 1, 3, &f->prores_profile);
    else if (!strcmp(name, "--crop")) valid = parse_crop(value, &f->crop);
    else if (!strcmp(name, "--look")) { f->look.table = value; valid = true; }
    else if (!strcmp(name, "--sharpen")) valid = parse_int(value, 0, 100, &f->look.sharpen);
    else return 0;
    return valid ? 1 : -1;
}

bool format_is_master(const Format *f) { return f->codec == CODEC_PRORES || f->codec == CODEC_FFV1; }

const char *format_problem(const Format *f, bool pal) {
    const Crop *crop = &f->crop;
    if (crop->width && (crop->x + crop->width > PICTURE_WIDTH || crop->y + crop->height > picture_height(pal)))
        return "The crop doesn't fit inside the picture.";
    if (look_problem(&f->look)) return look_problem(&f->look);
    if (f->codec == CODEC_PRORES && format_container(f) == CONTAINER_MP4) return "ProRes needs --container mov or mkv.";
    if (f->codec == CODEC_FFV1 && format_container(f) != CONTAINER_MKV) return "FFV1 needs --container mkv.";
    if (format_is_master(f)) {
        if (f->size != SIZE_NATIVE || f->motion != MOTION_INTERLACED)
            return "Editing and lossless formats need --resolution native and --deinterlace off.";
        return NULL;
    }
    if (f->motion == MOTION_INTERLACED) return "H.264 and HEVC need --deinterlace double or single.";
    if (f->codec != CODEC_H264 && !f->constant_bitrate) return "Hardware encoders need --rate-control bitrate.";
    return NULL;
}

Container format_container(const Format *f) {
    if (f->container != CONTAINER_USUAL) return f->container;
    return f->codec == CODEC_PRORES ? CONTAINER_MOV : f->codec == CODEC_FFV1 ? CONTAINER_MKV : CONTAINER_MP4;
}
const char *format_container_name(const Format *f) {
    static const char *const names[] = {[CONTAINER_USUAL] = "", [CONTAINER_MP4] = "mp4", [CONTAINER_MOV] = "mov", [CONTAINER_MKV] = "matroska"};
    return names[format_container(f)];
}
const char *format_working_container(const Format *f) { return f->codec == CODEC_PRORES ? "mov" : "matroska"; }

void format_dimensions(const Format *f, bool pal, int *width, int *height) {
    int source_height = picture_height(pal);
    int crop_width = f->crop.width ? f->crop.width : PICTURE_WIDTH;
    int crop_height = f->crop.width ? f->crop.height : source_height;
    *width = crop_width;
    *height = crop_height;
    if (f->size == SIZE_NATIVE) return;
    if (f->size == SIZE_720) *height = 720;
    if (f->size == SIZE_1080) *height = 1080;
    double pixel = (f->widescreen ? 16.0 / 9.0 : 4.0 / 3.0) * source_height / PICTURE_WIDTH;
    *width = (int)((double)*height * crop_width * pixel / crop_height + 1) & ~1;
}

const char *format_pixel_aspect(const Format *f, bool pal) {
    if (f->size != SIZE_NATIVE) return "1/1";
    if (f->widescreen) return pal ? "64/45" : "32/27";
    return pal ? "16/15" : "8/9";
}
