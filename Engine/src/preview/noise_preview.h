/* Runs the noise filter on the live picture, so people can see what it does before it is in a movie. */
#ifndef NOISE_PREVIEW_H
#define NOISE_PREVIEW_H
#include <stdbool.h>
#include <stdint.h>

typedef struct NoisePreview NoisePreview;

/* Keeps two pictures of the same moment in the file at `path`, one above the other: without the filter, and with it.
 * Both are whole pictures rather than halves, as in the finished movie. NULL if it can't start. */
NoisePreview *noise_preview_start(const char *path, bool pal);
/* False if this Mac can't keep up. Then it has to be stopped. Never waits. */
bool noise_preview_add(NoisePreview *preview, const uint8_t *yuyv);
/* True once it writes to the file, which nobody else should do from then on. */
bool noise_preview_is_showing(const NoisePreview *preview);
void noise_preview_stop(NoisePreview *preview);

#endif
