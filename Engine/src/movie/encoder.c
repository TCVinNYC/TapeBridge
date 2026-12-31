#include "movie/encoder.h"
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
#include "ffmpeg/byte_queue.h"
#include "ffmpeg/ffmpeg.h"
#include "source/picture.h"

enum { QUEUE_BYTES = 64 * 1024 * 1024 }; /* about 3 seconds of pictures */

struct Encoder {
    pid_t ffmpeg;
    ByteQueue *queue;
    size_t picture_bytes;
};

static void picture_filters(const Format *f, bool pal, char *out, size_t size) {
    char fields[160], crop[64] = "", look[LOOK_FILTERS_SIZE], shape[80];
    bool master = format_is_master(f);
    if (master) snprintf(fields, sizeof(fields), "setfield=" PICTURE_ORDER "%s", f->clean_picture ? "," CLEAN_INTERLACED_PICTURE : "");
    else snprintf(fields, sizeof(fields), "bwdif=mode=%s:parity=" PICTURE_ORDER ":deint=all%s",
                  f->motion == MOTION_SMOOTH ? "send_field" : "send_frame", f->clean_picture ? "," CLEAN_PICTURE : "");
    if (f->crop.width) snprintf(crop, sizeof(crop), ",crop=%d:%d:%d:%d", f->crop.width, f->crop.height, f->crop.x, f->crop.y);
    const char *pixels = f->codec == CODEC_PRORES ? "yuv422p10le" : f->codec == CODEC_FFV1 ? "yuv422p" : "yuv420p";
    look_filters(&f->look, &(LookPictures){.matrix = "bt601", .result = pixels, .are_interlaced = master}, look);
    if (f->size == SIZE_NATIVE) snprintf(shape, sizeof(shape), ",setsar=%s", format_pixel_aspect(f, pal));
    else {
        int width, height;
        format_dimensions(f, pal, &width, &height);
        snprintf(shape, sizeof(shape), ",scale=%d:%d:flags=lanczos,setsar=1", width, height);
    }
    snprintf(out, size, "%s%s%s%s%s", fields, crop, *look ? "," : "", look, shape);
}

Encoder *encoder_start(const char *path, bool pal, const Format *f) {
    char filters[LOOK_FILTERS_SIZE + 300], crf[16], bitrate[24], buffer[24], profile[8];
    picture_filters(f, pal, filters, sizeof(filters));
    snprintf(crf, sizeof(crf), "%d", f->crf);
    snprintf(bitrate, sizeof(bitrate), "%dk", f->video_kbps);
    snprintf(buffer, sizeof(buffer), "%dk", f->video_kbps * 2);
    snprintf(profile, sizeof(profile), "%d", f->prores_profile);

    Arguments args = {0};
    ARGUMENTS_ADD(&args, "-f", "rawvideo", "-pixel_format", "yuyv422", "-video_size", pal ? "720x576" : "720x480",
                  "-framerate", pal ? "25" : "30000/1001", "-i", "pipe:3", "-an", "-vf", filters);
    switch (f->codec) {
    case CODEC_PRORES:
        ARGUMENTS_ADD(&args, "-c:v", "prores_ks", "-profile:v", profile, "-pix_fmt", "yuv422p10le", "-flags", "+ildct");
        break;
    case CODEC_FFV1:
        ARGUMENTS_ADD(&args, "-c:v", "ffv1", "-level", "3", "-coder", "1", "-context", "1", "-slicecrc", "1",
                      "-pix_fmt", "yuv422p", "-flags", "+ildct");
        break;
    case CODEC_H264:
        ARGUMENTS_ADD(&args, "-c:v", "libx264", "-preset", "veryfast", "-pix_fmt", "yuv420p");
        if (f->constant_bitrate) ARGUMENTS_ADD(&args, "-b:v", bitrate, "-maxrate", bitrate, "-bufsize", buffer);
        else ARGUMENTS_ADD(&args, "-crf", crf);
        break;
    case CODEC_H264_HARDWARE:
    case CODEC_HEVC_HARDWARE:
        ARGUMENTS_ADD(&args, "-c:v", f->codec == CODEC_H264_HARDWARE ? "h264_videotoolbox" : "hevc_videotoolbox",
                      "-b:v", bitrate, "-pix_fmt", "nv12", "-allow_sw", "0");
        break;
    }
    ARGUMENTS_ADD(&args, "-colorspace", "smpte170m", "-color_range", "tv", "-f", format_working_container(f), path);

    int ends[2];
    Encoder *encoder = calloc(1, sizeof(*encoder));
    if (!encoder || pipe(ends) < 0) {
        free(encoder);
        return NULL;
    }
    encoder->picture_bytes = picture_bytes(pal);
    encoder->ffmpeg = ffmpeg_start(&args, &ends[0], 1);
    close(ends[0]);
    encoder->queue = byte_queue_open(ends[1], QUEUE_BYTES);
    if (encoder->ffmpeg && encoder->queue) return encoder;
    if (encoder->queue) byte_queue_close(encoder->queue);
    if (encoder->ffmpeg) ffmpeg_wait(encoder->ffmpeg);
    free(encoder);
    return NULL;
}

bool encoder_add(Encoder *encoder, const uint8_t *yuyv) {
    return byte_queue_push(encoder->queue, yuyv, encoder->picture_bytes);
}

bool encoder_finish(Encoder *encoder) {
    bool delivered = byte_queue_close(encoder->queue);
    bool encoded = ffmpeg_wait(encoder->ffmpeg) == 0;
    free(encoder);
    return delivered && encoded;
}
