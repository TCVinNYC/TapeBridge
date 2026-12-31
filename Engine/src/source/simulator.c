#include "source/simulator.h"
#include <math.h>
#include <stdlib.h>
#include <time.h>
#include "source/picture.h"

typedef struct {
    Source source;
    Sink sink;
    int scene;
    bool pal;
    unsigned long pictures, tone_position;
    struct timespec started;
    uint32_t grain;
    uint8_t *frame;
} Simulator;

static const double ENDS_AFTER = 4; /* seconds */

typedef struct { uint8_t luma, u, v; } Colour;

static Colour tape_colour(int x, int y, int height, unsigned long picture) {
    int bar = height / 8;
    if (y < bar || y >= height - bar) return (Colour){16, 128, 128};
    int field = (int)(picture * 2 + (unsigned long)!(y & 1)); /* bottom lines first, like the adapter's pictures */
    int dx = x - field * 4 % PICTURE_WIDTH, dy = y - height / 2;
    if (dx * dx + dy * dy < 60 * 60) return (Colour){210, 100, 160};
    return (Colour){(uint8_t)(70 + (y - bar) * 90 / height), (uint8_t)(150 - y * 40 / height), (uint8_t)(110 + x * 30 / PICTURE_WIDTH)};
}

/* What is on right now. */
static int scene_now(const Simulator *s) {
    if (s->scene != SCENE_ENDING) return s->scene;
    return (double)s->pictures / picture_rate(s->pal) < ENDS_AFTER ? SCENE_TAPE : SCENE_BLANK;
}

static Colour colour_at(const Simulator *s, int scene, int x, int y) {
    int height = picture_height(s->pal);
    if (scene == SCENE_TAPE) return tape_colour(x, y, height, s->pictures);
    bool button = scene == SCENE_STOPPED && y > height * 3 / 4 && y < height * 7 / 8 && x % 144 > 20 && x % 144 < 130;
    return button ? (Colour){200, 128, 128} : (Colour){41, 240, 110};
}

/* Tape noise: a little brighter or darker, different every time. */
static uint8_t add_grain(Simulator *s, uint8_t luma) {
    s->grain ^= s->grain << 13;
    s->grain ^= s->grain >> 17;
    s->grain ^= s->grain << 5;
    return (uint8_t)(luma + (s->grain >> 8) % 13 - 6);
}

static void deliver(Simulator *s) {
    int scene = scene_now(s);
    for (int y = 0; y < picture_height(s->pal); y++)
        for (int x = 0; x < PICTURE_WIDTH; x += 2) {
            Colour colour = colour_at(s, scene, x, y);
            uint8_t *pixels = s->frame + ((size_t)y * PICTURE_WIDTH + (size_t)x) * 2;
            bool grainy = scene == SCENE_TAPE && colour.luma > 16;
            pixels[0] = grainy ? add_grain(s, colour.luma) : colour.luma;
            pixels[2] = grainy ? add_grain(s, colour.luma) : colour.luma;
            pixels[1] = colour.u;
            pixels[3] = colour.v;
        }
    /* NTSC has 1601.6 samples per picture */
    int16_t sound[1920 * 2] = {0};
    size_t frames = s->pal ? 1920 : s->pictures % 5 < 3 ? 1602 : 1601;
    if (scene == SCENE_TAPE)
        for (size_t i = 0; i < frames; i++) sound[i * 2] = (int16_t)(30000 * sin(2 * M_PI * (double)(s->tone_position++ % 109) / 109));
    s->pictures++;
    /* With nothing on the tape, a player has no steady signal to send, and some pictures never arrive. */
    bool is_lost = s->scene == SCENE_ENDING && scene == SCENE_BLANK && s->pictures % 4 == 0;
    if (!is_lost) s->sink.picture(s->sink.context, s->frame);
    s->sink.sound(s->sink.context, sound, frames);
}

static int simulator_poll(Source *source) {
    Simulator *s = (Simulator *)source;
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    double elapsed = (double)(now.tv_sec - s->started.tv_sec) + (double)(now.tv_nsec - s->started.tv_nsec) / 1e9;
    double wait = (double)s->pictures / picture_rate(s->pal) - elapsed;
    if (wait > 0) nanosleep(&(struct timespec){0, (long)(fmin(wait, 0.1) * 1e9)}, NULL);
    else deliver(s);
    return 0;
}

static void simulator_close(Source *source) {
    free(((Simulator *)source)->frame);
    free(source);
}

Source *simulator_open(int scene, bool pal, Sink sink) {
    Simulator *s = calloc(1, sizeof(*s));
    if (!s) return NULL;
    *s = (Simulator){.source = {.poll = simulator_poll, .close = simulator_close}, .sink = sink, .scene = scene, .pal = pal, .grain = 1};
    s->frame = malloc(picture_bytes(pal));
    clock_gettime(CLOCK_MONOTONIC, &s->started);
    if (s->frame) return &s->source;
    free(s);
    return NULL;
}
