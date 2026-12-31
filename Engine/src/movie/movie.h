/* Everything that happens to a finished file: joining, copying, measuring and changing its sound.
 * None of these ever replace a file or change the one they read. */
#ifndef MOVIE_H
#define MOVIE_H
#include <stdbool.h>
#include "format/format.h"
#include "sound/sound.h"

/* Joins a video-only file with raw 48 kHz stereo sound. The picture is not encoded again.
 * With `keep_seconds`, everything after that is left out. */
bool movie_join(const char *video, const char *raw_sound, const char *output, const Format *format, const SoundPlan *plan, double keep_seconds);
/* Makes an MP4 that plays anywhere from a finished master, with the format's crop and look. */
bool movie_copy(const char *master, const char *output, const Format *format, const SoundPlan *plan);
/* Listens to a movie, or from one second to another. `to` 0 means until the end. False if its sound can't be read. */
bool movie_measure(const char *movie, double from, double to, SoundMeter *meter);
/* The same picture, untouched, with its sound changed, and played `offset_ms` later (earlier if negative). */
bool movie_fix_sound(const char *movie, const char *output, const Format *format, const SoundPlan *plan, int offset_ms);

/* For others that make movies: the filters that carry out a plan (NULL to leave the sound alone), and names. A file is
 * written under its working name, and settling it gives it its real one, or removes it if it `is_whole` isn't true. */
typedef char MovieSoundFilters[SOUND_FILTERS_SIZE + 64];
void movie_sound_filters(const SoundPlan *plan, MovieSoundFilters out);
enum { MOVIE_WORKING_NAME = 1024 + 40 };
void movie_working_name(const char *output, char out[MOVIE_WORKING_NAME]);
bool movie_settle(const char *working, const char *output, bool is_whole);

#endif
