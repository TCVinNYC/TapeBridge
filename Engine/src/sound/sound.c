#include "sound/sound.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

enum {
    CLIPPED = 32760,
    /* With nothing plugged in, noise peaks around 20. Real sound on the other side is far above this. */
    DEAD_SIDE = 60,
    LIVE_SIDE = 400
};
/* The Audio Engineering Society's recommendation for speech and mixed sound (AES TD1008). */
static const double TARGET_LUFS = -18;
static const double MAX_BOOST_DB = 24, MAX_CUT_DB = 24;
/* Real stereo stays well inside these, so anything beyond is a mono recording. */
static const double SAME_SOUND = 0.9, UPSIDE_DOWN = -0.8;

void sound_meter_learn_offset(SoundMeter *meter, const int16_t *stereo, size_t frames) {
    for (size_t i = 0; i < frames * 2; i++) meter->offset_sum[i & 1] += stereo[i];
    meter->offset_count += frames;
    for (int side = 0; side < 2; side++) meter->offset[side] = meter->offset_sum[side] / (double)meter->offset_count;
}

void sound_meter_add(SoundMeter *meter, const int16_t *stereo, size_t frames) {
    for (size_t i = 0; i < frames * 2; i++) {
        int side = i & 1;
        meter->offset[side] += (stereo[i] - meter->offset[side]) / 48000.0; /* follows slow drift only */
        int level = abs((int)lrint(stereo[i] - meter->offset[side]));
        if (level > meter->recent_peak[side]) meter->recent_peak[side] = level;
        if (level > meter->highest_peak[side]) meter->highest_peak[side] = level;
        if (abs(stereo[i]) >= CLIPPED) meter->clipped++;
    }
    for (size_t i = 0; i < frames; i++)
        loudness_add(&meter->loudness, (stereo[i * 2] - meter->offset[0]) / 32768, (stereo[i * 2 + 1] - meter->offset[1]) / 32768);
}

SoundLevels sound_meter_levels(const SoundMeter *meter) {
    const Loudness *loudness = &meter->loudness;
    return (SoundLevels){{meter->highest_peak[0], meter->highest_peak[1]}, loudness_lufs(loudness),
                         loudness_side_difference(loudness), loudness_correlation(loudness)};
}

int sound_only_side(const SoundLevels *levels) {
    for (int side = 0; side < 2; side++)
        if (levels->peaks[side] >= LIVE_SIDE && levels->peaks[!side] <= DEAD_SIDE) return side;
    return -1;
}

void sound_meter_take_recent(SoundMeter *meter, int peaks[2]) {
    for (int side = 0; side < 2; side++) {
        peaks[side] = meter->recent_peak[side];
        meter->recent_peak[side] = 0;
    }
}

/* Turns down whichever side is louder by `difference` dB. Never turns one up, which could distort. */
static void even_sides(double difference, double *left, double *right) {
    *(difference > 0 ? left : right) *= pow(10, -fabs(difference) / 20);
}

static void choose_mix(const SoundRequest *request, const SoundLevels *levels, double mix[2][2]) {
    int only = sound_only_side(levels);
    bool upside_down = only < 0 && levels->correlation < UPSIDE_DOWN;
    double left = 1, right = 1;
    if (request->channels == CHANNELS_LEFT) only = 0;
    if (request->channels == CHANNELS_RIGHT) only = 1;
    mix[0][0] = mix[0][1] = mix[1][0] = mix[1][1] = 0;
    switch (request->channels) {
    case CHANNELS_STEREO:
        even_sides(request->balance_db, &left, &right);
        mix[0][0] = left;
        mix[1][1] = right;
        return;
    case CHANNELS_SWAPPED:
        even_sides(request->balance_db, &left, &right);
        mix[0][1] = left;
        mix[1][0] = right;
        return;
    default: break;
    }
    if (only >= 0) mix[0][only] = mix[1][only] = 1;
    else if (request->channels == CHANNELS_MONO) {
        mix[0][0] = mix[1][0] = 0.5;
        mix[0][1] = mix[1][1] = upside_down ? -0.5 : 0.5; /* or the two would cancel out */
    } else {
        if (upside_down || levels->correlation > SAME_SOUND) even_sides(levels->side_difference, &left, &right);
        mix[0][0] = left;
        mix[1][1] = upside_down ? -right : right;
    }
}

/* How much louder the mix is than the tape's own two sides, in dB. */
static double mix_change(const double mix[2][2], const SoundLevels *levels) {
    double ratio = pow(10, levels->side_difference / 10), left = ratio / (1 + ratio), right = 1 / (1 + ratio);
    double shared = levels->correlation * sqrt(left * right), energy = 0;
    for (int side = 0; side < 2; side++)
        energy += mix[side][0] * mix[side][0] * left + mix[side][1] * mix[side][1] * right + 2 * mix[side][0] * mix[side][1] * shared;
    return 10 * log10(fmax(energy, 1e-6));
}

SoundPlan sound_plan(const SoundRequest *request, const SoundLevels *levels) {
    SoundPlan plan = {.mix = {{1, 0}, {0, 1}}};
    if (request->mode == SOUND_ORIGINAL) return plan;
    bool silent = levels->peaks[0] <= DEAD_SIDE && levels->peaks[1] <= DEAD_SIDE; /* lifting pure silence would only lift hiss */
    if (!silent) choose_mix(request, levels, plan.mix);
    plan.clean = request->clean;
    plan.even_out = request->mode == SOUND_EVEN;
    plan.hold_peaks = !plan.even_out;
    if (request->mode == SOUND_MANUAL) plan.gain_db = request->manual_db;
    if (request->mode == SOUND_AUTOMATIC && !silent && levels->lufs > LOUDNESS_SILENT)
        plan.gain_db = fmax(-MAX_CUT_DB, fmin(MAX_BOOST_DB, TARGET_LUFS - levels->lufs - mix_change(plan.mix, levels)));
    return plan;
}

void sound_plan_filters(const SoundPlan *plan, char out[SOUND_FILTERS_SIZE]) {
    const double (*mix)[2] = plan->mix;
    char sides[80] = "", gain[32] = "";
    if (mix[0][0] != 1 || mix[0][1] != 0 || mix[1][0] != 0 || mix[1][1] != 1)
        snprintf(sides, sizeof(sides), "pan=stereo|c0=%.4f*c0%+.4f*c1|c1=%.4f*c0%+.4f*c1,", mix[0][0], mix[0][1], mix[1][0], mix[1][1]);
    if (fabs(plan->gain_db) >= 0.001) snprintf(gain, sizeof(gain), "volume=%.3fdB,", plan->gain_db);
    snprintf(out, SOUND_FILTERS_SIZE, "%s%s%s%s%s",
             sides,
             /* cuts rumble and mains hum, then follows the steady hiss and takes it down */
             plan->clean ? "highpass=f=80,afftdn=nr=16:nf=-45:tn=1:ad=0.5," : "",
             gain,
             /* loudnorm works at 192 kHz, so return to 48 kHz */
             plan->even_out ? "loudnorm=I=-18:TP=-2:LRA=11,aresample=48000," : "",
             /* limiting at 192 kHz catches peaks that fall between samples */
             plan->hold_peaks ? "aresample=192000,alimiter=limit=-2dB:attack=5:release=80:level=0:latency=1,aresample=48000," : "");
}
