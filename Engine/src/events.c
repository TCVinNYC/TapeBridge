#include "events.h"
#include <stdio.h>
#include <stdlib.h>

int event_error(const char *code) {
    printf("ERROR code=%s\n", code);
    return EXIT_FAILURE;
}

void event_sound(const SoundPlan *plan, const SoundLevels *levels, double busiest_seconds, unsigned long clipped) {
    printf("SOUND gain_db=%.3f only_side=%d peak_l=%d peak_r=%d lufs=%.2f difference=%.2f correlation=%.3f busiest=%.1f clipped=%lu\n", plan->gain_db,
           sound_only_side(levels), levels->peaks[0], levels->peaks[1], levels->lufs, levels->side_difference, levels->correlation, busiest_seconds, clipped);
}
