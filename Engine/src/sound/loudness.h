/* How loud sound seems to people, measured the way broadcasters do (ITU-R BS.1770), in LUFS.
 * One clap barely changes it, unlike a peak. */
#ifndef LOUDNESS_H
#define LOUDNESS_H

enum { LOUDNESS_BINS = 760 }; /* tenths of a LUFS, from -70 up */

/* Start with all zeros. Expects 48 kHz. */
typedef struct {
    double filter[2][4];
    double step_energy;     /* of the 0.1 s being collected */
    double recent[4];       /* the last 0.4 s, in steps */
    double busy[100];       /* the last 10 s, in steps */
    double busy_sum, busiest_sum;
    int step_frames;
    unsigned long steps, busiest_step;
    unsigned long count[LOUDNESS_BINS];
    double energy[LOUDNESS_BINS];
    double side_energy[2], shared_energy;
} Loudness;

#define LOUDNESS_SILENT (-70.0)

/* Samples from -1 to 1. */
void loudness_add(Loudness *loudness, double left, double right);
/* For everything so far. Silence and near-silent stretches don't count. */
double loudness_lufs(const Loudness *loudness);
/* Where the loudest 10 seconds begin: a good place to listen. */
double loudness_busiest_seconds(const Loudness *loudness);
/* How much louder the left side is than the right, in dB, within 60 either way. */
double loudness_side_difference(const Loudness *loudness);
/* 1 when both sides carry the same sound, 0 when they are unrelated, -1 when one is the other upside down. */
double loudness_correlation(const Loudness *loudness);

#endif
