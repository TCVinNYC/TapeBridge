#include "options.h"
#include <math.h>
#include <stdio.h>
#include <string.h>
#include "source/simulator.h"

const char OPTIONS_HELP[] =
    "usbtv-capture: records USBTV007 video adapters. Events are described in docs/engine-protocol.md.\n"
    "\n"
    "  usbtv-capture --list\n"
    "  usbtv-capture --record PATH [source] [format]      record a tape; Ctrl-C finishes the movie\n"
    "  usbtv-capture --preview PATH [source]              watch without recording\n"
    "\n"
    "Finished movies, of any common kind\n"
    "  usbtv-capture --inspect MOVIE                      report its size, length and kind\n"
    "  usbtv-capture --measure MOVIE                      report how loud it is\n"
    "  usbtv-capture --play MOVIE --pictures FIFO --live-sound FIFO\n"
    "  usbtv-capture --render MOVIE --record PATH         a new movie from it, with any of the options below\n"
    "  usbtv-capture --fix-sound MOVIE --record PATH      same picture, untouched, with new sound\n"
    "  usbtv-capture --copy-from MASTER --record PATH     an MP4 from a finished master, with a crop or look\n"
    "\n"
    "Source  --device KEY  --pal  --svideo  --seconds N  --stall-seconds 3..60\n"
    "        --simulate 1..4 (1 moving picture, 2 blank, 3 stopped camcorder, 4 a tape that ends; needs no hardware)\n"
    "        --preview PATH (newest picture, raw YUYV)  --live-sound FIFO (48 kHz stereo)\n"
    "        --control (standard input may say: stop keep=SECONDS, noise-preview on, noise-preview off)\n"
    "Format  --codec h264|h264-hw|hevc-hw|prores|ffv1  --container mp4|mov|mkv  --resolution native|square-sd|720p|1080p\n"
    "        --deinterlace double|single|off  --aspect 4:3|16:9\n"
    "        --rate-control quality|bitrate  --crf 12..35  --video-kbps 500..40000\n"
    "        --audio-kbps 96..320  --prores-profile 1..3  --crop X:Y:W:H\n"
    "Look    --clean-picture (less tape noise)  --look FILE.cube (new colours)  --sharpen 0..100\n"
    "Sound   --sound automatic|even|manual|original  --gain-db -24..24 (with manual)  --clean-sound (less hiss and hum)\n"
    "        --channels automatic|stereo|mono|left|right|swapped  --balance-db -24..24 (with stereo or swapped; negative favours left)\n"
    "        --levels LEFT:RIGHT:LUFS:DIFFERENCE:CORRELATION:BUSIEST (from an earlier SOUND event, to skip measuring a finished movie)\n"
    "Movie   --from SECONDS  --to SECONDS  --sound-offset-ms -1000..1000 (positive plays the sound later)\n"
    "        --pixel-shape W/H  --enlarge 1..4  --detour OUT_FIFO:BACK_FIFO (every picture passes through another program)";

static bool parse_sound(const char *value, SoundMode *mode) {
    if (!strcmp(value, "automatic")) *mode = SOUND_AUTOMATIC;
    else if (!strcmp(value, "even")) *mode = SOUND_EVEN;
    else if (!strcmp(value, "manual")) *mode = SOUND_MANUAL;
    else if (!strcmp(value, "original")) *mode = SOUND_ORIGINAL;
    else return false;
    return true;
}

static bool parse_channels(const char *value, SoundChannels *channels) {
    static const char *const names[] = {
        [CHANNELS_AUTOMATIC] = "automatic", [CHANNELS_STEREO] = "stereo", [CHANNELS_MONO] = "mono",
        [CHANNELS_LEFT] = "left", [CHANNELS_RIGHT] = "right", [CHANNELS_SWAPPED] = "swapped"};
    for (size_t i = 0; i < sizeof(names) / sizeof(*names); i++)
        if (!strcmp(value, names[i])) {
            *channels = (SoundChannels)i;
            return true;
        }
    return false;
}

static bool parse_levels(const char *value, Options *o) {
    char extra;
    SoundLevels *levels = &o->levels;
    o->knows_levels = true;
    return sscanf(value, "%d:%d:%lf:%lf:%lf:%lf%c", &levels->peaks[0], &levels->peaks[1], &levels->lufs, &levels->side_difference,
                  &levels->correlation, &o->busiest_seconds, &extra) == 6 &&
           levels->peaks[0] >= 0 && levels->peaks[1] >= 0 && levels->lufs >= LOUDNESS_SILENT && levels->lufs <= 10 &&
           fabs(levels->side_difference) <= 60 && fabs(levels->correlation) <= 1 && o->busiest_seconds >= 0;
}

static bool parse_seconds(const char *value, double *seconds) {
    char extra;
    return sscanf(value, "%lf%c", seconds, &extra) == 1 && *seconds >= 0 && *seconds < 1e6;
}

static bool parse_shape(const char *value, const char **shape) {
    int across, down;
    char extra;
    *shape = value;
    return sscanf(value, "%d/%d%c", &across, &down, &extra) == 2 && across > 0 && down > 0 && across < 100000 && down < 100000;
}

/* Splits the value in place: the two names are separated by a colon. */
static bool parse_detour(char *value, ClipEdit *edit) {
    char *colon = strchr(value, ':');
    if (!colon || colon == value || !colon[1]) return false;
    *colon = 0;
    edit->detour_out = value;
    edit->detour_back = colon + 1;
    return true;
}

/* Handles options that take no value. */
static bool parse_switch(const char *name, Options *o) {
    if (!strcmp(name, "--help")) o->action = ACTION_HELP;
    else if (!strcmp(name, "--list")) o->action = ACTION_LIST;
    else if (!strcmp(name, "--pal")) o->pal = true;
    else if (!strcmp(name, "--svideo")) o->svideo = true;
    else if (!strcmp(name, "--clean-picture")) o->format.clean_picture = true;
    else if (!strcmp(name, "--clean-sound")) o->sound.clean = true;
    else if (!strcmp(name, "--control")) o->control = true;
    else return false;
    return true;
}

/* 1 if applied, 0 if the name is unknown, -1 if the value is invalid. */
static int parse_value(const char *name, char *value, Options *o) {
    bool valid = true;
    if (!strcmp(name, "--device")) o->device = value;
    else if (!strcmp(name, "--record")) o->record = value;
    else if (!strcmp(name, "--copy-from")) o->copy_from = value;
    else if (!strcmp(name, "--fix-sound")) o->fix_sound = value;
    else if (!strcmp(name, "--measure")) o->measure = value;
    else if (!strcmp(name, "--inspect")) o->inspect = value;
    else if (!strcmp(name, "--play")) o->play = value;
    else if (!strcmp(name, "--render")) o->render = value;
    else if (!strcmp(name, "--pictures")) o->pictures = value;
    else if (!strcmp(name, "--from")) valid = parse_seconds(value, &o->edit.from);
    else if (!strcmp(name, "--to")) valid = parse_seconds(value, &o->edit.to);
    else if (!strcmp(name, "--pixel-shape")) valid = parse_shape(value, &o->edit.shape);
    else if (!strcmp(name, "--enlarge")) valid = parse_int(value, 1, 4, &o->edit.enlarge);
    else if (!strcmp(name, "--detour")) valid = parse_detour(value, &o->edit);
    else if (!strcmp(name, "--preview")) o->preview = value;
    else if (!strcmp(name, "--live-sound")) o->live_sound = value;
    else if (!strcmp(name, "--simulate")) valid = parse_int(value, 1, SCENE_COUNT, &o->simulate);
    else if (!strcmp(name, "--seconds")) valid = parse_int(value, 1, 24 * 3600, &o->seconds);
    else if (!strcmp(name, "--stall-seconds")) valid = parse_int(value, 3, 60, &o->stall_seconds);
    else if (!strcmp(name, "--sound")) valid = parse_sound(value, &o->sound.mode);
    else if (!strcmp(name, "--gain-db")) valid = parse_int(value, -24, 24, &o->sound.manual_db);
    else if (!strcmp(name, "--channels")) valid = parse_channels(value, &o->sound.channels);
    else if (!strcmp(name, "--balance-db")) valid = parse_int(value, -24, 24, &o->sound.balance_db);
    else if (!strcmp(name, "--sound-offset-ms")) valid = parse_int(value, -1000, 1000, &o->edit.sound_offset_ms);
    else if (!strcmp(name, "--levels")) valid = parse_levels(value, o);
    else return format_set(&o->format, name, value);
    return valid ? 1 : -1;
}

bool options_parse(int count, char **arguments, Options *o) {
    *o = (Options){.stall_seconds = 8, .format = format_default(), .edit = {.enlarge = 1}};
    for (int i = 1; i < count; i++) {
        if (parse_switch(arguments[i], o)) continue;
        char *value = i + 1 < count ? arguments[i + 1] : NULL;
        int result = value ? parse_value(arguments[i], value, o) : 0;
        if (result != 1) {
            fprintf(stderr, "%s: %s %s\nSee --help.\n", result ? "Invalid value" : "Unknown or incomplete option", arguments[i], value ? value : "");
            return false;
        }
        i++;
    }
    if (o->action != ACTION_CAPTURE) return true;
    const char *problem = NULL;
    if (o->inspect) o->action = ACTION_INSPECT;
    else if (o->measure) o->action = ACTION_MEASURE;
    else if (o->play) o->action = ACTION_PLAY;
    else if (o->render) o->action = ACTION_RENDER;
    else if (o->copy_from) o->action = ACTION_COPY;
    else if (o->fix_sound) o->action = ACTION_FIX_SOUND;

    bool makes_file = o->action == ACTION_RENDER || o->action == ACTION_COPY || o->action == ACTION_FIX_SOUND;
    bool moves_sound = o->action == ACTION_RENDER || o->action == ACTION_PLAY || o->action == ACTION_FIX_SOUND;
    if (makes_file && !o->record) problem = "This needs --record for the new file.";
    else if (o->edit.sound_offset_ms && !moves_sound) problem = "--sound-offset-ms only works on finished movies.";
    else if (o->edit.to > 0 && o->edit.to <= o->edit.from) problem = "--to must come after --from.";
    else if (o->action == ACTION_PLAY && !o->pictures && !o->live_sound) problem = "Nothing to do. Use --pictures or --live-sound.";
    else if (o->action != ACTION_CAPTURE) problem = look_problem(&o->format.look);
    else if (!o->record && !o->preview) problem = "Nothing to do. Use --record or --preview.";
    else problem = format_problem(&o->format, o->pal);
    if (problem) fprintf(stderr, "%s\n", problem);
    return !problem;
}
