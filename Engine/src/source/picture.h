/* The one picture format the adapter produces: 720 pixels wide, interlaced, YUYV 4:2:2. */
#ifndef PICTURE_H
#define PICTURE_H
#include <stdbool.h>
#include <stddef.h>

enum { PICTURE_WIDTH = 720 };
#define PICTURE_ORDER "bff" /* the bottom lines were filmed first; field_assembler.c sees to it */

static inline int picture_height(bool pal) { return pal ? 576 : 480; }
static inline size_t picture_bytes(bool pal) { return (size_t)PICTURE_WIDTH * (size_t)picture_height(pal) * 2; }
static inline double picture_rate(bool pal) { return pal ? 25.0 : 30000.0 / 1001.0; }

#endif
