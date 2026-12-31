#include "sound/loudness.h"
#include <math.h>

enum { STEP_FRAMES = 4800, WINDOW_STEPS = 4, BUSY_STEPS = 100 };

static double lufs(double energy) { return -0.691 + 10 * log10(energy); }

/* The two filters BS.1770 specifies at 48 kHz: the effect of a head, then a gentle bass cut. */
static double weighted(double state[4], double x) {
    double y = 1.53512485958697 * x + state[0];
    state[0] = -2.69169618940638 * x + 1.69065929318241 * y + state[1];
    state[1] = 1.19839281085285 * x - 0.73248077421585 * y;
    double z = y + state[2];
    state[2] = -2 * y + 1.99004745483398 * z + state[3];
    state[3] = y - 0.99007225036621 * z;
    return z;
}

static void finish_step(Loudness *l) {
    double energy = l->step_energy / STEP_FRAMES;
    l->step_energy = 0;
    l->step_frames = 0;
    l->recent[l->steps % WINDOW_STEPS] = energy;
    l->busy_sum += energy - l->busy[l->steps % BUSY_STEPS];
    l->busy[l->steps % BUSY_STEPS] = energy;
    l->steps++;
    if (l->busy_sum > l->busiest_sum) {
        l->busiest_sum = l->busy_sum;
        l->busiest_step = l->steps;
    }
    if (l->steps < WINDOW_STEPS) return;
    double window = (l->recent[0] + l->recent[1] + l->recent[2] + l->recent[3]) / WINDOW_STEPS;
    int bin = window > 0 ? (int)floor((lufs(window) - LOUDNESS_SILENT) * 10) : -1;
    if (bin < 0) return;
    if (bin >= LOUDNESS_BINS) bin = LOUDNESS_BINS - 1;
    l->count[bin]++;
    l->energy[bin] += window;
}

void loudness_add(Loudness *l, double left, double right) {
    double a = weighted(l->filter[0], left), b = weighted(l->filter[1], right);
    l->step_energy += a * a + b * b;
    l->side_energy[0] += a * a;
    l->side_energy[1] += b * b;
    l->shared_energy += a * b;
    if (++l->step_frames == STEP_FRAMES) finish_step(l);
}

static double average_from(const Loudness *l, int first) {
    double energy = 0;
    unsigned long count = 0;
    for (int bin = first < 0 ? 0 : first; bin < LOUDNESS_BINS; bin++) {
        energy += l->energy[bin];
        count += l->count[bin];
    }
    return count ? lufs(energy / (double)count) : LOUDNESS_SILENT;
}

double loudness_lufs(const Loudness *l) {
    double everything = average_from(l, 0);
    if (everything <= LOUDNESS_SILENT) return LOUDNESS_SILENT;
    /* Pauses more than 10 below the average don't count. */
    return average_from(l, (int)floor((everything - 10 - LOUDNESS_SILENT) * 10));
}

double loudness_busiest_seconds(const Loudness *l) {
    return l->busiest_step > BUSY_STEPS ? (double)(l->busiest_step - BUSY_STEPS) / 10 : 0;
}

double loudness_side_difference(const Loudness *l) {
    double left = l->side_energy[0], right = l->side_energy[1];
    if (left + right <= 0) return 0;
    return fmax(-60, fmin(60, 10 * log10(fmax(left, 1e-12) / fmax(right, 1e-12))));
}

double loudness_correlation(const Loudness *l) {
    double both = sqrt(l->side_energy[0] * l->side_energy[1]);
    return both > 0 ? l->shared_energy / both : 0;
}
