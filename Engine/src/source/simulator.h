/* A pretend tape, for trying and testing everything without hardware. */
#ifndef SIMULATOR_H
#define SIMULATOR_H
#include <stdbool.h>
#include "source/source.h"

enum {
    SCENE_TAPE = 1,    /* letterboxed moving picture, loud sound on the left only */
    SCENE_BLANK = 2,   /* plain blue and silent, like a VCR after the tape ends */
    SCENE_STOPPED = 3, /* blue with a camcorder's buttons over it, and silent */
    SCENE_ENDING = 4,  /* the first for a few seconds, then the second */
    SCENE_COUNT = 4
};

Source *simulator_open(int scene, bool pal, Sink sink);

#endif
