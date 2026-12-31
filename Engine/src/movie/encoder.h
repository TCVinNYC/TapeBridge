/* Encodes pictures while they arrive. */
#ifndef ENCODER_H
#define ENCODER_H
#include <stdbool.h>
#include <stdint.h>
#include "format/format.h"

typedef struct Encoder Encoder;

/* Starts writing a video-only file. NULL if the encoder couldn't start. */
Encoder *encoder_start(const char *path, bool pal, const Format *format);
/* False if the encoder has fallen too far behind; the recording should stop. */
bool encoder_add(Encoder *encoder, const uint8_t *yuyv);
/* Finishes the file and frees the encoder. False if it is incomplete. */
bool encoder_finish(Encoder *encoder);

#endif
