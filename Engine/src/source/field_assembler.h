/* Puts the adapter's picture fragments back in order. Knows nothing about USB. */
#ifndef FIELD_ASSEMBLER_H
#define FIELD_ASSEMBLER_H
#include <stdbool.h>
#include <stdint.h>
#include "source/picture.h"

enum {
    FRAGMENT_BYTES = 964,   /* 4-byte header and 960 bytes of picture */
    FRAGMENT_MARKER = 0x88, /* first byte of every fragment */
    MAX_FRAGMENTS = 432     /* per field, for the taller PAL picture */
};

typedef struct {
    void (*picture)(void *context, const uint8_t *yuyv);
    void *context;
    uint8_t *frame;
    int fragments_per_field;
    int field_id[2], received[2];
    bool seen[2][MAX_FRAGMENTS], complete[2];
    unsigned long incomplete_fields;
} FieldAssembler;

bool field_assembler_init(FieldAssembler *assembler, bool pal,
                          void (*picture)(void *context, const uint8_t *yuyv), void *context);
/* Adds one FRAGMENT_BYTES fragment. Calls `picture` when both fields of a picture are whole;
 * damaged pictures are counted and dropped, never patched up. */
void field_assembler_add(FieldAssembler *assembler, const uint8_t *fragment);
void field_assembler_free(FieldAssembler *assembler);

#endif
