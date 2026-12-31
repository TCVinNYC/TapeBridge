/* Checks the engine's logic without hardware. Run by scripts/test.sh. */
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "options.h"
#include "source/field_assembler.h"
#include "sound/sound.h"

#define CHECK(condition) \
    do { if (!(condition)) { fprintf(stderr, "FAIL %s:%d: %s\n", __FILE__, __LINE__, #condition); exit(1); } } while (0)

static int pictures;
static void check_interleaved(void *height, const uint8_t *frame) {
    pictures++;
    for (int y = 0; y < *(int *)height; y++)
        for (int x = 0; x < PICTURE_WIDTH * 2; x++) CHECK(frame[y * PICTURE_WIDTH * 2 + x] == (y % 2 ? 0x22 : 0x11));
}
static void send_field(FieldAssembler *assembler, int odd, int id, int skip) {
    for (int i = 0; i < assembler->fragments_per_field; i++) {
        uint8_t fragment[FRAGMENT_BYTES] = {FRAGMENT_MARKER, (uint8_t)id, (uint8_t)(odd << 7 | i >> 8), (uint8_t)i};
        memset(fragment + 4, odd ? 0x11 : 0x22, 960);
        if (i != skip) field_assembler_add(assembler, fragment);
    }
}
static void test_fields(bool pal) {
    FieldAssembler assembler;
    int height = picture_height(pal);
    pictures = 0;
    CHECK(field_assembler_init(&assembler, pal, check_interleaved, &height));
    send_field(&assembler, 1, 1, -1); /* joined halfway through a picture: its bottom lines are already gone */
    CHECK(pictures == 0);
    send_field(&assembler, 0, 2, -1);
    CHECK(pictures == 0); /* never paired with top lines from the picture before */
    send_field(&assembler, 1, 3, -1);
    CHECK(pictures == 1);
    send_field(&assembler, 0, 4, 7); /* a missing piece: no picture, and it is counted */
    send_field(&assembler, 1, 5, -1);
    CHECK(pictures == 1);
    send_field(&assembler, 0, 6, -1);
    CHECK(assembler.incomplete_fields == 1 && pictures == 1); /* still in the right order after the damage */
    send_field(&assembler, 1, 7, -1);
    CHECK(pictures == 2);
    send_field(&assembler, 0, 8, -1);
    send_field(&assembler, 0, 9, -1); /* top lines lost altogether */
    CHECK(pictures == 2);
    send_field(&assembler, 1, 10, -1);
    CHECK(pictures == 3);
    field_assembler_free(&assembler);
}

static SoundPlan plan_for(SoundMode mode, int left, int right, double lufs) {
    return sound_plan(&(SoundRequest){.mode = mode}, &(SoundLevels){.peaks = {left, right}, .lufs = lufs});
}
static void test_meter(void) {
    SoundMeter meter = {0};
    int16_t quiet[960], loud[960];
    int peaks[2];
    for (int i = 0; i < 960; i++) {
        quiet[i] = -1600;
        loud[i] = (int16_t)(i % 2 ? -1600 : i % 4 ? 8400 : -11600);
    }
    sound_meter_learn_offset(&meter, quiet, 480);
    sound_meter_add(&meter, quiet, 480);
    sound_meter_take_recent(&meter, peaks);
    CHECK(peaks[0] <= 1 && peaks[1] <= 1); /* an offset is not sound */
    sound_meter_add(&meter, loud, 480);
    sound_meter_take_recent(&meter, peaks);
    CHECK(abs(peaks[0] - 10000) < 120 && peaks[1] <= 1 && meter.clipped == 0);
    SoundLevels levels = sound_meter_levels(&meter);
    CHECK(sound_only_side(&levels) == 0 && levels.side_difference > 40);
}

/* A 997 Hz tone at full scale on one side is defined as -3.01 LUFS. */
static void add_tone(Loudness *loudness, double level_db, double seconds) {
    static unsigned long position;
    double amplitude = pow(10, level_db / 20);
    for (int i = 0; i < (int)(seconds * 48000); i++) loudness_add(loudness, amplitude * sin(2 * M_PI * 997 * (double)position++ / 48000), 0);
}
static void test_sides(void) {
    Loudness same = {0}, upside_down = {0}, unrelated = {0};
    for (int i = 0; i < 48000; i++) {
        double a = sin(2 * M_PI * 440 * i / 48000), b = sin(2 * M_PI * 700 * i / 48000);
        loudness_add(&same, a, a / 2);
        loudness_add(&upside_down, a, -a);
        loudness_add(&unrelated, a, b);
    }
    CHECK(loudness_correlation(&same) > 0.999 && fabs(loudness_side_difference(&same) - 6.02) < 0.01);
    CHECK(loudness_correlation(&upside_down) < -0.999 && fabs(loudness_side_difference(&upside_down)) < 0.01);
    CHECK(fabs(loudness_correlation(&unrelated)) < 0.01);
    CHECK(loudness_correlation(&(Loudness){0}) == 0 && loudness_side_difference(&(Loudness){0}) == 0);
}
static void test_loudness(void) {
    static Loudness steady, clap, silent;
    add_tone(&steady, 0, 5);
    CHECK(fabs(loudness_lufs(&steady) + 3.01) < 0.05);
    add_tone(&clap, -40, 60);
    double quiet = loudness_lufs(&clap);
    CHECK(fabs(quiet + 43.01) < 0.05 && loudness_busiest_seconds(&clap) < 60);
    add_tone(&clap, -200, 30); /* a long pause doesn't count */
    CHECK(fabs(loudness_lufs(&clap) - quiet) < 0.1);
    add_tone(&clap, -30, 20);
    CHECK(loudness_busiest_seconds(&clap) > 89.8 && loudness_busiest_seconds(&clap) < 100.2); /* anywhere inside the loud part */
    add_tone(&silent, -200, 5);
    CHECK(loudness_lufs(&silent) == LOUDNESS_SILENT);
}

static void test_plan(void) {
    SoundPlan plan = plan_for(SOUND_AUTOMATIC, 14437, 13744, -23);
    CHECK(fabs(plan.gain_db - 5) < 0.001 && plan.hold_peaks);
    CHECK(plan_for(SOUND_AUTOMATIC, 32768, 32768, -8).gain_db == -10);
    CHECK(plan_for(SOUND_AUTOMATIC, 300, 300, -60).gain_db == 24);
    CHECK(plan_for(SOUND_AUTOMATIC, 20, 20, -69).gain_db == 0); /* never lifts silence */
        plan = plan_for(SOUND_ORIGINAL, 9000, 0, -20);
    CHECK(plan.gain_db == 0 && !plan.even_out && !plan.hold_peaks && !plan.clean);
    char filters[SOUND_FILTERS_SIZE];
    sound_plan_filters(&plan, filters);
    CHECK(!*filters);
    SoundLevels levels = {{32768, 0}, -20, 60, 0};
    plan = sound_plan(&(SoundRequest){SOUND_MANUAL, -7, true, CHANNELS_AUTOMATIC, 0}, &levels);
    sound_plan_filters(&plan, filters);
    CHECK(strstr(filters, "pan=stereo|c0=1.0000*c0+0.0000*c1|c1=1.0000*c0+0.0000*c1,") == filters && strstr(filters, "afftdn=") && strstr(filters, "volume=-7.000dB,") && strstr(filters, "alimiter="));
    CHECK(filters[strlen(filters) - 1] == ',');
    plan = sound_plan(&(SoundRequest){SOUND_EVEN, 0, true, CHANNELS_MONO, 0}, &(SoundLevels){{9000, 9000}, -20, 0, -0.95});
    sound_plan_filters(&plan, filters);
    CHECK(strlen(filters) < SOUND_FILTERS_SIZE - 1 && filters[strlen(filters) - 1] == ',');
}

/* What the plan makes of one moment of the tape, with its volume. */
static void check_channels(SoundRequest request, SoundLevels levels, double left, double right, double gain_db) {
    SoundPlan plan = sound_plan(&request, &levels);
    double tape[2] = {0.8, 0.4};
    CHECK(fabs(plan.mix[0][0] * tape[0] + plan.mix[0][1] * tape[1] - left) < 0.001);
    CHECK(fabs(plan.mix[1][0] * tape[0] + plan.mix[1][1] * tape[1] - right) < 0.001);
    CHECK(fabs(plan.gain_db - gain_db) < 0.02);
}
static void test_channels(void) {
    SoundLevels stereo = {{20000, 10000}, -20, 6.02, 0.3}, one_side = {{9000, 0}, -23, 60, 0};
    SoundLevels uneven_mono = {{20000, 10000}, -20, 6.02, 0.99}, upside_down = {{9000, 9000}, -20, 0, -0.95};
    check_channels((SoundRequest){.channels = CHANNELS_AUTOMATIC}, stereo, 0.8, 0.4, 2); /* real stereo is left alone */
    check_channels((SoundRequest){.channels = CHANNELS_AUTOMATIC}, one_side, 0.8, 0.8, 1.99); /* both sides will be louder than one */
    check_channels((SoundRequest){.channels = CHANNELS_AUTOMATIC}, uneven_mono, 0.4, 0.4, 5.97);
    check_channels((SoundRequest){.channels = CHANNELS_AUTOMATIC}, upside_down, 0.8, -0.4, 2);
    check_channels((SoundRequest){.channels = CHANNELS_STEREO}, one_side, 0.8, 0.4, 5);
    check_channels((SoundRequest){.channels = CHANNELS_STEREO, .balance_db = 6}, stereo, 0.401, 0.4, 5.97);
    check_channels((SoundRequest){.channels = CHANNELS_SWAPPED, .balance_db = -6}, stereo, 0.4, 0.401, 5.97);
    check_channels((SoundRequest){.channels = CHANNELS_LEFT}, stereo, 0.8, 0.8, -0.04);
    check_channels((SoundRequest){.channels = CHANNELS_RIGHT}, stereo, 0.4, 0.4, 5.98);
    check_channels((SoundRequest){.channels = CHANNELS_MONO}, uneven_mono, 0.6, 0.6, 2.47);
    check_channels((SoundRequest){.channels = CHANNELS_MONO}, one_side, 0.8, 0.8, 1.99); /* half of nothing isn't mixed in */
    check_channels((SoundRequest){.channels = CHANNELS_MONO}, upside_down, 0.2, 0.2, 2.11); /* mixed the right way up, so it doesn't vanish */
    check_channels((SoundRequest){.mode = SOUND_ORIGINAL, .channels = CHANNELS_LEFT}, stereo, 0.8, 0.4, 0);
}

static bool accepts(const char *line) {
    char text[300], *arguments[40] = {"usbtv-capture"};
    int count = 1;
    snprintf(text, sizeof(text), "%s", line);
    for (char *word = strtok(text, " "); word; word = strtok(NULL, " ")) arguments[count++] = word;
    Options options;
    return options_parse(count, arguments, &options);
}
static void test_options(void) {
    CHECK(accepts("--record a.mp4") && accepts("--preview p") && accepts("--list") && accepts("--copy-from a.mkv --record b.mp4 --levels 1:2:-20.5:3:0.9:12.5"));
    CHECK(accepts("--record a --channels swapped --balance-db -6") && !accepts("--record a --channels both") && !accepts("--record a --sound-offset-ms 100"));
    CHECK(accepts("--fix-sound a.mp4 --record b.mp4 --channels mono --sound-offset-ms -250") && !accepts("--copy-from a.mkv --record b.mp4 --levels 1:2:-20:3:1.5:0"));
    CHECK(accepts("--measure a.mp4") && accepts("--fix-sound a.mp4 --record b.mp4 --sound manual --gain-db -6 --clean-sound"));
    CHECK(accepts("--inspect a.avi") && accepts("--play a.avi --pictures p --live-sound s --from 1.5") && !accepts("--play a.avi"));
    CHECK(accepts("--render a.avi --record b.mp4 --from 2 --to 3.5 --crop 0:0:1920:1080 --look /t/a.cube --sharpen 40 --enlarge 4 --detour o:b"));
    CHECK(!accepts("--render a.avi") && !accepts("--render a --record b --from 3 --to 2") && !accepts("--render a --record b --detour o"));
    CHECK(!accepts("--render a --record b --from -1") && !accepts("--render a --record b --enlarge 5") && !accepts("--render a --record b --pixel-shape 8"));
    CHECK(accepts("--record a --look /t/a.cube --control") && !accepts("--record a --look /t/it's.cube") && !accepts("--record a --sharpen 101"));
    CHECK(accepts("--record a.mkv --codec ffv1 --deinterlace off --sharpen 5 --clean-picture --look /t/a.cube --crop 0:60:720:360"));
    CHECK(!accepts("--record a.mov --codec prores --deinterlace off --look /t/it's.cube"));
    CHECK(accepts("--record a --container mkv") && accepts("--record a --container mov --codec h264") && accepts("--record a --container mkv --codec prores --deinterlace off"));
    CHECK(!accepts("--record a --container mp4 --codec prores --deinterlace off") && !accepts("--record a --container mov --codec ffv1 --deinterlace off") && !accepts("--record a --container avi"));
    CHECK(!accepts("--fix-sound a.mp4") && !accepts("--record a --gain-db 25") && !accepts("--copy-from a.mkv --record b.mp4 --levels 1:2"));
    CHECK(accepts("--record a.mkv --codec ffv1 --deinterlace off") && accepts("--record a.mp4 --crop 0:60:720:360"));
    CHECK(!accepts("") && !accepts("--record") && !accepts("--record a --nonsense 1") && !accepts("--copy-from a.mkv"));
    CHECK(!accepts("--record a --video-kbps 1") && !accepts("--record a --crop 0:60:720:480") && !accepts("--record a --codec h264-hw"));
    CHECK(!accepts("--record a --codec prores --deinterlace off --resolution 720p"));
}

static void test_look(void) {
    char filters[LOOK_FILTERS_SIZE];
    look_filters(&(Look){0}, &(LookPictures){.matrix = "bt601", .result = "yuv420p"}, filters);
    CHECK(!*filters);
    look_filters(&(Look){0}, &(LookPictures){.matrix = "bt709", .result = "yuv420p", .are_rgb = true}, filters); /* nothing to change, but still red, green and blue */
    CHECK(strstr(filters, "out_color_matrix=bt709") && !strstr(filters, "lut3d") && !strstr(filters, "convolution"));
    char longest[301];
    memset(longest, 'a', sizeof(longest) - 1);
    longest[sizeof(longest) - 1] = 0;
    CHECK(!look_problem(&(Look){longest, 100}));
    look_filters(&(Look){longest, 100}, &(LookPictures){.matrix = "bt601", .result = "yuv422p10le"}, filters);
    CHECK(strstr(filters, "-100 -200 -100 -200 2400 -200 -100 -200 -100") && strstr(filters, ":1/1200',scale=out") && strstr(filters, "format=yuv422p10le"));
    look_filters(&(Look){longest, 100}, &(LookPictures){.matrix = "bt601", .result = "yuv422p10le", .are_interlaced = true}, filters);
    CHECK(strstr(filters, "0 -200 2400 -200 0 0 0 0 0 0 0 -100") && strstr(filters, ":1/1200',scale=out")); /* never mixes in the lines between, which are another moment */
    CHECK(strlen(filters) < LOOK_FILTERS_SIZE - 1 && strstr(filters, "format=yuv422p10le"));
}

int main(void) {
    test_fields(false);
    test_fields(true);
    test_meter();
    test_loudness();
    test_sides();
    test_plan();
    test_channels();
    test_look();
    freopen("/dev/null", "w", stderr); /* rejected options explain themselves; that's expected here */
    test_options();
    puts("PASS engine: field assembly, damaged fields, sound levels, loudness, sound plan, channels, look, command line");
}
