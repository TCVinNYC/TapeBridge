/* Where pictures and sound come from. The adapter and the simulated tape both implement this,
 * so the rest of the engine cannot tell them apart. */
#ifndef SOURCE_H
#define SOURCE_H
#include <stddef.h>
#include <stdint.h>

/* Called on the thread that polls the source. The data is only valid during the call. */
typedef struct {
    void (*picture)(void *context, const uint8_t *yuyv);
    void (*sound)(void *context, const int16_t *stereo, size_t frames); /* 48 kHz */
    void *context;
} Sink;

typedef struct {
    unsigned long incomplete_fields; /* half-pictures that arrived with pieces missing */
    unsigned long usb_errors;
} SourceStats;

typedef struct Source Source;
struct Source {
    int (*poll)(Source *source);  /* Delivers what has arrived, waiting up to 0.1 s. Negative when the source is gone. */
    void (*close)(Source *source); /* Stops and frees the source. */
    SourceStats stats;
    double warm_up;                /* Seconds of start-up noise to throw away. */
};

#endif
