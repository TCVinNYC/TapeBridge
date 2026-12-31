/* Work on finished movies. The movie itself is never changed. Each returns the exit status. */
#ifndef JOBS_H
#define JOBS_H
#include "options.h"

/* Measuring, copying a master to an MP4, and changing only the sound. */
int work_on_sound(const Options *options);
/* Inspecting, playing and re-making a clip of any kind. */
int work_on_clip(const Options *options);

#endif
