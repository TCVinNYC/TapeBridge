/* What the command line asks for. */
#ifndef OPTIONS_H
#define OPTIONS_H
#include <stdbool.h>
#include "format/format.h"
#include "movie/clip.h"
#include "sound/sound.h"

typedef struct {
    enum { ACTION_CAPTURE, ACTION_COPY, ACTION_MEASURE, ACTION_FIX_SOUND, ACTION_INSPECT, ACTION_PLAY, ACTION_RENDER, ACTION_LIST, ACTION_HELP } action;
    const char *device, *record, *copy_from, *fix_sound, *measure, *inspect, *play, *render, *preview, *pictures, *live_sound;
    int simulate, seconds, stall_seconds; /* 0 seconds means no limit */
    bool pal, svideo;
    bool control;             /* standard input carries commands */
    SoundRequest sound;
    ClipEdit edit;            /* for finished movies */
    bool knows_levels;        /* false: listen to the movie first */
    SoundLevels levels;
    double busiest_seconds;
    Format format;
} Options;

enum { EXIT_BAD_USAGE = 2 };

/* False, after explaining why on standard error, if the command line can't be used. */
bool options_parse(int count, char **arguments, Options *options);
extern const char OPTIONS_HELP[];

#endif
