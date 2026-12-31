#include "source/field_assembler.h"
#include <stdlib.h>
#include <string.h>

enum { PART_BYTES = 480 }; /* a third of a line; each fragment carries two */

bool field_assembler_init(FieldAssembler *assembler, bool pal,
                          void (*picture)(void *context, const uint8_t *yuyv), void *context) {
    *assembler = (FieldAssembler){.picture = picture, .context = context, .field_id = {-1, -1}};
    assembler->fragments_per_field = PICTURE_WIDTH * picture_height(pal) / 960;
    assembler->frame = calloc(1, picture_bytes(pal));
    return assembler->frame != NULL;
}

void field_assembler_add(FieldAssembler *a, const uint8_t *fragment) {
    if (fragment[0] != FRAGMENT_MARKER) return;
    int id = fragment[1], odd = fragment[2] >> 7, index = (fragment[2] & 15) << 8 | fragment[3];
    if (index >= a->fragments_per_field) return;

    if (index == 0 || a->field_id[odd] != id) {
        if (index != 0) return; /* joined mid-field: wait for the next one to start */
        if (a->received[odd] && a->received[odd] != a->fragments_per_field) a->incomplete_fields++;
        memset(a->seen[odd], 0, sizeof(a->seen[odd]));
        a->field_id[odd] = id;
        a->received[odd] = 0;
        a->complete[odd] = false;
    }
    if (a->seen[odd][index]) return;
    a->seen[odd][index] = true;
    a->received[odd]++;

    for (int half = 0; half < 2; half++) {
        int part = index * 2 + half;
        int line = part / 3 * 2 + !odd; /* fields interleave: every other line */
        memcpy(a->frame + (size_t)(line * 3 + part % 3) * PART_BYTES, fragment + 4 + PART_BYTES * half, PART_BYTES);
    }
    if (a->received[odd] != a->fragments_per_field) return;
    a->complete[odd] = true;
    /* Bottom lines come first, as DV cameras film them. Pairing the other way mixes two neighbouring pictures and makes movement jerk. */
    if (odd && a->complete[0]) {
        a->picture(a->context, a->frame);
        a->complete[0] = a->complete[1] = false;
    }
}

void field_assembler_free(FieldAssembler *assembler) {
    free(assembler->frame);
    assembler->frame = NULL;
}
