/* How a picture's colours and sharpness are changed. */
#ifndef LOOK_H
#define LOOK_H
#include <stdbool.h>

/* Averages away tape noise wherever the picture holds still. The best of the filters fast enough to
 * keep up while recording; docs/validation.md has the comparison. */
#define CLEAN_PICTURE CLEAN_OVER(9)
/* The same stretch of time in interlaced pictures, which hold two moments each. It compares every spot only with
 * itself, so the two never mix. */
#define CLEAN_INTERLACED_PICTURE CLEAN_OVER(5)
#define CLEAN_OVER(pictures) "atadenoise=0a=.04:0b=.08:1a=.05:1b=.1:2a=.05:2b=.1:s=" #pictures

/* The app works out what every colour becomes and passes it as a table. Its preview uses the same table,
 * so what people see is what is saved. */
typedef struct {
    const char *table; /* a .cube file, or NULL to leave colours alone */
    int sharpen;       /* 0 to 100 */
} Look;

/* NULL if it can be used, otherwise a sentence saying why not. */
const char *look_problem(const Look *look);

/* The pictures a look is applied to. */
typedef struct {
    const char *matrix; /* how the movie turns brightness and colour into red, green and blue */
    const char *result; /* the YUV pixel format wanted in the end */
    bool are_rgb, are_interlaced;
} LookPictures;

enum { LOOK_FILTERS_SIZE = 1000 };
/* Writes FFmpeg filters that apply the look. Writes nothing if there is nothing to do, unless the pictures are RGB
 * and still have to be turned back. No comma at either end. */
void look_filters(const Look *look, const LookPictures *pictures, char out[LOOK_FILTERS_SIZE]);

#endif
