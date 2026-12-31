#include "capture.h"
#include <fcntl.h>
#include <math.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#include "events.h"
#include "movie/recording.h"
#include "preview/monitor.h"
#include "source/picture.h"
#include "source/simulator.h"
#include "source/usb_adapter.h"

static const double REPORT_EVERY = 0.25, CHECK_DISK_EVERY = 5;

static volatile sig_atomic_t stop_requested;
static void request_stop(int signal) { (void)signal; stop_requested = 1; }

/* With --control, standard input may say "stop keep=SECONDS": end the recording, and leave out everything after that.
 * "noise-preview on" and "noise-preview off" change only what is shown. If it closes, whoever was in control is gone,
 * so the recording is finished rather than left running or lost. */
typedef struct {
    bool is_open;
    char line[128];
    size_t length;
    double keep_seconds; /* 0 for everything */
    bool previews_noise;
} Control;

static void control_open(Control *control, bool wanted) {
    *control = (Control){.is_open = wanted};
    if (wanted) fcntl(STDIN_FILENO, F_SETFL, fcntl(STDIN_FILENO, F_GETFL) | O_NONBLOCK);
}

static void obey(Control *control) {
    double keep;
    if (sscanf(control->line, "stop keep=%lf", &keep) == 1 && keep > 0) {
        control->keep_seconds = keep;
        stop_requested = 1;
    } else if (!strcmp(control->line, "noise-preview on")) control->previews_noise = true;
    else if (!strcmp(control->line, "noise-preview off")) control->previews_noise = false;
}

static void control_read(Control *control) {
    char next;
    while (control->is_open) {
        ssize_t got = read(STDIN_FILENO, &next, 1);
        if (got == 0) {
            control->is_open = false;
            stop_requested = 1;
        }
        if (got != 1) return;
        if (next != '\n') {
            if (control->length < sizeof(control->line) - 1) control->line[control->length++] = next;
            continue;
        }
        control->line[control->length] = 0;
        control->length = 0;
        obey(control);
    }
}

typedef struct {
    bool warming_up, sound_settled; /* start-up noise is dropped, picture and sound together */
    bool failed;
    unsigned long pictures, lost_while_warming;
    SoundMeter meter;
    Monitor monitor;
    Recording *recording; /* NULL when only previewing */
} Capture;

static double now(void) {
    struct timespec time;
    clock_gettime(CLOCK_MONOTONIC, &time);
    return (double)time.tv_sec + (double)time.tv_nsec / 1e9;
}

static void take_picture(void *context, const uint8_t *yuyv) {
    Capture *c = context;
    if (c->warming_up) return;
    c->pictures++;
    monitor_picture(&c->monitor, yuyv);
    if (c->recording && !recording_add_picture(c->recording, yuyv)) c->failed = true;
}

static void take_sound(void *context, const int16_t *stereo, size_t frames) {
    Capture *c = context;
    if (c->warming_up) {
        if (c->sound_settled) sound_meter_learn_offset(&c->meter, stereo, frames);
        return;
    }
    sound_meter_add(&c->meter, stereo, frames);
    monitor_sound(&c->monitor, stereo, frames, c->meter.offset);
    if (c->recording && !recording_add_sound(c->recording, stereo, frames)) c->failed = true;
}

static void report(Capture *c, const Source *source, double elapsed) {
    int peaks[2];
    sound_meter_take_recent(&c->meter, peaks);
    SoundLevels levels = sound_meter_levels(&c->meter);
    double gain_db = sound_plan(&(SoundRequest){.mode = SOUND_AUTOMATIC}, &levels).gain_db;
    printf("METRICS elapsed=%.2f frames=%lu incomplete=%lu errors=%lu peak_l=%d peak_r=%d gain_db=%.1f difference=%.1f correlation=%.3f clipped=%lu video_bytes=%llu\n",
           elapsed, c->pictures, source->stats.incomplete_fields - c->lost_while_warming, source->stats.usb_errors, peaks[0], peaks[1], gain_db,
           levels.side_difference, levels.correlation,
           c->meter.clipped, c->recording ? recording_video_bytes(c->recording) : 0);
}

/* Runs until something ends the capture, and says what did. */
static const char *run(Capture *c, Source *source, const Options *options, Control *control) {
    double opened = now(), started = opened, last_picture = opened, next_report = 0, next_disk = 0;
    unsigned long seen = 0;
    pid_t parent = getppid();
    c->warming_up = source->warm_up > 0;
    for (;;) {
        if (source->poll(source) < 0) return "adapter_lost";
        monitor_flush(&c->monitor);
        bool previewed_noise = control->previews_noise;
        control_read(control);
        if (control->previews_noise != previewed_noise) monitor_preview_noise(&c->monitor, control->previews_noise);
        double time = now();
        if (stop_requested) return "stopped";
        /* If the app was force-quit, finish up instead of holding the adapter forever. */
        if (parent != 1 && getppid() != parent) return "stopped";
        if (c->failed) return "encoder_failed";
        if (c->warming_up) {
            c->sound_settled = time - opened >= source->warm_up / 2;
            if (time - opened < source->warm_up) continue;
            c->warming_up = false;
            started = last_picture = time;
            c->lost_while_warming = source->stats.incomplete_fields;
        }
        if (c->pictures != seen) {
            seen = c->pictures;
            last_picture = time;
        }
        const char *reason = NULL;
        if (time - last_picture >= options->stall_seconds) reason = "no_picture";
        else if (options->seconds && time - started >= options->seconds) reason = "time_limit";
        else if (c->recording && time >= next_disk) {
            next_disk = time + CHECK_DISK_EVERY;
            if (!recording_has_room(c->recording)) reason = "disk_full";
        }
        if (time >= next_report) {
            next_report = time + REPORT_EVERY;
            report(c, source, time - started);
        }
        if (reason) return reason;
    }
}

static Source *open_source(const Options *o, Sink sink, AdapterError *error) {
    if (!o->simulate) return usb_adapter_open(o->device, o->pal, o->svideo, sink, error);
    *error = ADAPTER_FAILED;
    return simulator_open(o->simulate, o->pal, sink);
}

int capture(const Options *o) {
    static const char *const codes[] = {
        [ADAPTER_OK] = "", [ADAPTER_MISSING] = "adapter_missing", [ADAPTER_BUSY] = "adapter_busy", [ADAPTER_FAILED] = "adapter_failed"};
    Capture c = {0};
    Control control;
    AdapterError error;
    signal(SIGINT, request_stop);
    signal(SIGTERM, request_stop);
    signal(SIGPIPE, SIG_IGN);

    Source *source = open_source(o, (Sink){take_picture, take_sound, &c}, &error);
    if (!source) return event_error(codes[error]);
    monitor_open(&c.monitor, o->preview, o->live_sound, o->pal);
    if (o->record && !(c.recording = recording_start(o->record, o->pal, &o->format))) {
        source->close(source);
        monitor_close(&c.monitor);
        return event_error("cannot_record");
    }
    control_open(&control, o->control);
    const char *reason = run(&c, source, o, &control);
    printf("END reason=%s\n", reason);
    source->close(source);
    monitor_close(&c.monitor);

    if (c.recording) {
        SoundLevels levels = sound_meter_levels(&c.meter);
        SoundPlan plan = sound_plan(&o->sound, &levels);
        event_sound(&plan, &levels, loudness_busiest_seconds(&c.meter.loudness), c.meter.clipped);
        if (!recording_finish(c.recording, &plan, control.keep_seconds)) return event_error("not_saved");
        unsigned long kept = control.keep_seconds > 0 ? (unsigned long)lround(control.keep_seconds * picture_rate(o->pal)) : c.pictures;
        printf("SAVED frames=%lu\n", kept < c.pictures ? kept : c.pictures);
    }
    return c.pictures ? EXIT_SUCCESS : EXIT_FAILURE;
}
