/* What the finished movie should be. The input is always standard definition. */
#ifndef FORMAT_H
#define FORMAT_H
#include <stdbool.h>
#include <stddef.h>
#include "format/look.h"

typedef enum { CODEC_H264, CODEC_H264_HARDWARE, CODEC_HEVC_HARDWARE, CODEC_PRORES, CODEC_FFV1 } Codec;
typedef enum { SIZE_NATIVE, SIZE_SQUARE, SIZE_720, SIZE_1080 } OutputSize;
typedef enum { MOTION_SMOOTH, MOTION_HALF, MOTION_INTERLACED } Motion;
typedef enum { CONTAINER_USUAL, CONTAINER_MP4, CONTAINER_MOV, CONTAINER_MKV } Container; /* the usual one for the codec, or a choice */
typedef struct { int x, y, width, height; } Crop; /* width 0 means the whole picture */

typedef struct {
    Codec codec;
    Container container;
    OutputSize size;
    Motion motion;
    bool constant_bitrate; /* aim for video_kbps instead of a steady quality */
    int crf, video_kbps, audio_kbps, prores_profile;
    bool widescreen;
    Crop crop;
    bool clean_picture;
    Look look;
} Format;

Format format_default(void);
/* Applies one command-line setting. 1 if applied, 0 if the name is unknown, -1 if the value is invalid. */
int format_set(Format *format, const char *name, const char *value);
/* NULL if the combination works, otherwise a sentence saying why not. */
const char *format_problem(const Format *format, bool pal);

bool format_is_master(const Format *format); /* keeps the tape's interlaced pictures, and sound that isn't compressed */
Container format_container(const Format *format); /* never CONTAINER_USUAL */
const char *format_container_name(const Format *format); /* FFmpeg's name for it */
const char *format_working_container(const Format *format); /* and for the video-only file while recording */
void format_dimensions(const Format *format, bool pal, int *width, int *height);
const char *format_pixel_aspect(const Format *format, bool pal);

/* Parses a whole number and checks its range. */
bool parse_int(const char *text, int min, int max, int *result);

#endif
