/* Measures sound as it arrives and decides, once, what should be done to it. */
#ifndef SOUND_H
#define SOUND_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include "sound/loudness.h"

/* Some adapters add a constant offset to every sample. Unless it is removed first,
 * silence looks loud. */
typedef struct {
    double offset[2];
    double offset_sum[2];
    unsigned long offset_count;
    int recent_peak[2];  /* since sound_meter_take_recent */
    int highest_peak[2]; /* since the start */
    unsigned long clipped;
    Loudness loudness;
} SoundMeter;

void sound_meter_learn_offset(SoundMeter *meter, const int16_t *stereo, size_t frames);
void sound_meter_add(SoundMeter *meter, const int16_t *stereo, size_t frames);
void sound_meter_take_recent(SoundMeter *meter, int peaks[2]);

/* What a whole recording measured: all that is needed to decide what to do to it. */
typedef struct {
    int peaks[2];
    double lufs;
    double side_difference; /* dB the left side is louder than the right */
    double correlation;     /* from -1 to 1; see loudness.h */
} SoundLevels;
SoundLevels sound_meter_levels(const SoundMeter *meter);
/* 0 for left or 1 for right when the other side is dead, otherwise -1. */
int sound_only_side(const SoundLevels *levels);

typedef enum {
    SOUND_AUTOMATIC, /* one volume for the whole tape, chosen so voices are easy to hear */
    SOUND_EVEN,      /* as automatic, but quiet and loud parts are brought closer together */
    SOUND_MANUAL,    /* one volume for the whole tape, chosen by a person */
    SOUND_ORIGINAL   /* untouched, whatever else is asked for */
} SoundMode;

typedef enum {
    /* As the tape has them, with three faults repaired: a dead side gets the other side's sound,
     * a mono recording gets equal sides, and a side that is upside down is turned the right way up. */
    CHANNELS_AUTOMATIC,
    CHANNELS_STEREO,  /* as the tape has them */
    CHANNELS_MONO,    /* both mixed into one, heard on both sides */
    CHANNELS_LEFT,    /* the left one, heard on both sides */
    CHANNELS_RIGHT,
    CHANNELS_SWAPPED
} SoundChannels;

typedef struct {
    SoundMode mode;
    int manual_db;
    bool clean; /* reduce hiss and hum */
    SoundChannels channels;
    int balance_db; /* turns the left side down when positive, the right when negative; only for STEREO and SWAPPED */
} SoundRequest;

/* Every mode except ORIGINAL also holds back peaks. */
typedef struct {
    double gain_db;
    double mix[2][2]; /* how much of the tape's left and right go into the new left, then the new right */
    bool even_out, hold_peaks, clean;
} SoundPlan;

SoundPlan sound_plan(const SoundRequest *request, const SoundLevels *levels);
/* Writes the FFmpeg filters that carry out the plan, each followed by a comma. */
enum { SOUND_FILTERS_SIZE = 384 };
void sound_plan_filters(const SoundPlan *plan, char out[SOUND_FILTERS_SIZE]);

#endif
