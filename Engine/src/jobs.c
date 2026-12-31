#include "jobs.h"
#include <stdio.h>
#include <stdlib.h>
#include "events.h"
#include "movie/clip.h"
#include "movie/movie.h"

/* Reports how loud a movie is, unless that was passed in. */
static bool learn_levels(const Options *o, const char *movie, SoundLevels *levels) {
    static SoundMeter meter;
    *levels = o->levels;
    if (o->knows_levels) return true;
    if (!movie_measure(movie, o->edit.from, o->edit.to, &meter)) return false;
    *levels = sound_meter_levels(&meter);
    SoundPlan plan = sound_plan(&o->sound, levels);
    event_sound(&plan, levels, loudness_busiest_seconds(&meter.loudness), meter.clipped);
    return true;
}

int work_on_sound(const Options *o) {
    const char *movie = o->measure ? o->measure : o->copy_from ? o->copy_from : o->fix_sound;
    SoundLevels levels;
    if (!learn_levels(o, movie, &levels)) return event_error("unreadable");
    if (o->measure) return EXIT_SUCCESS;
    SoundPlan plan = sound_plan(&o->sound, &levels);
    bool done = o->copy_from ? movie_copy(movie, o->record, &o->format, &plan) : movie_fix_sound(movie, o->record, &o->format, &plan, o->edit.sound_offset_ms);
    return done ? EXIT_SUCCESS : event_error("not_saved");
}

int work_on_clip(const Options *o) {
    const char *path = o->inspect ? o->inspect : o->play ? o->play : o->render;
    Clip clip;
    if (!clip_open(path, &clip)) return event_error("unreadable");
    if (o->inspect) {
        clip_report(&clip);
        return EXIT_SUCCESS;
    }
    const char *problem = clip_problem(&clip, &o->edit, &o->format);
    if (problem) {
        fprintf(stderr, "%s\n", problem);
        return EXIT_BAD_USAGE;
    }
    SoundLevels levels = {0};
    bool changes_sound = o->sound.mode != SOUND_ORIGINAL && *clip.sound_codec && (o->render || (o->live_sound && o->knows_levels));
    if (changes_sound && !learn_levels(o, path, &levels)) return event_error("unreadable");
    SoundPlan plan = sound_plan(&o->sound, &levels);
    const SoundPlan *chosen = changes_sound ? &plan : NULL;
    if (o->play) return clip_play(path, &clip, &o->edit, &o->format, chosen, o->pictures, o->live_sound) ? EXIT_SUCCESS : EXIT_FAILURE;
    return clip_render(path, &clip, &o->edit, &o->format, chosen, o->record) ? EXIT_SUCCESS : event_error("not_saved");
}
