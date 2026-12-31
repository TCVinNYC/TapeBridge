/* What more than one job reports to the program that started the engine. docs/engine-protocol.md describes every event. */
#ifndef EVENTS_H
#define EVENTS_H
#include "sound/sound.h"

/* Returns EXIT_FAILURE, so a job can end with it. */
int event_error(const char *code);
void event_sound(const SoundPlan *plan, const SoundLevels *levels, double busiest_seconds, unsigned long clipped);

#endif
