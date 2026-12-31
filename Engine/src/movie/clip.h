/* Reads, plays and re-makes finished movies of any kind FFmpeg knows, whoever made them.
 * The original is never changed. */
#ifndef CLIP_H
#define CLIP_H
#include <stdbool.h>
#include "format/format.h"
#include "sound/sound.h"

typedef struct {
    double seconds;
    int width, height;        /* the right way up, before any crop; always even */
    int rate_top, rate_bottom; /* pictures per second once interlaced ones are separated, as a fraction */
    char shape[24];           /* of one pixel, such as "8/9" */
    char picture_codec[24], sound_codec[24]; /* empty if there is none */
    const char *matrix;       /* FFmpeg's name for how colours are stored */
    bool interlaced, high_dynamic_range;
} Clip;

/* False if there is no picture that can be read. */
bool clip_open(const char *path, Clip *clip);
/* Reports it as a CLIP event. */
void clip_report(const Clip *clip);

/* What to take from a clip and what to do to it. */
typedef struct {
    double from, to;          /* seconds; `to` 0 means until the end */
    const char *shape;        /* of one pixel, or NULL to keep the clip's own */
    int enlarge;              /* 1 to 4 times the width and height */
    /* Two FIFOs the app has made. Every picture leaves through the first, as BGRA, and is expected back
     * through the second, `enlarge` times as large. NULL to keep pictures inside FFmpeg. */
    const char *detour_out, *detour_back;
    int sound_offset_ms;      /* positive plays the sound later */
} ClipEdit;

/* NULL if the edit fits the clip, otherwise a sentence saying why not. */
const char *clip_problem(const Clip *clip, const ClipEdit *edit, const Format *format);

/* Sends pictures (BGRA, no larger than a full HD screen) and sound (48 kHz stereo) to FIFOs, as fast as they are read.
 * Announces the size with a PICTURES event first. Only the crop and `plan` (NULL to leave the sound alone) are carried out. */
bool clip_play(const char *path, const Clip *clip, const ClipEdit *edit, const Format *format, const SoundPlan *plan, const char *pictures, const char *sound);
/* Makes a new movie, with PROGRESS events along the way. Without a `plan`, the sound is copied or left alone. */
bool clip_render(const char *path, const Clip *clip, const ClipEdit *edit, const Format *format, const SoundPlan *plan, const char *output);

#endif
