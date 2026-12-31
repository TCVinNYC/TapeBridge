/* One capture: from opening the source until the preview ends or the recording is saved. */
#ifndef CAPTURE_H
#define CAPTURE_H
#include "options.h"

/* Returns the exit status. */
int capture(const Options *options);

#endif
