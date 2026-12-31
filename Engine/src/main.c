/* The capture engine. The app runs it as a child process; it also works from a terminal.
 * Standard output carries events for programs (docs/engine-protocol.md), standard error text for people. */
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include "capture.h"
#include "ffmpeg/ffmpeg.h"
#include "jobs.h"
#include "options.h"
#include "source/usb_adapter.h"

static void cancel(int signal) { (void)signal; ffmpeg_cancel_all(); }

int main(int count, char **arguments) {
    Options options;
    setvbuf(stdout, NULL, _IOLBF, 0);
    if (!options_parse(count, arguments, &options)) return EXIT_BAD_USAGE;
    if (options.action != ACTION_CAPTURE) { /* there is nothing to finish, so stopping means giving up */
        const struct sigaction giving_up = {.sa_handler = cancel}; /* without SA_RESTART, so nothing keeps waiting for the app */
        sigaction(SIGINT, &giving_up, NULL);
        sigaction(SIGTERM, &giving_up, NULL);
        signal(SIGPIPE, SIG_IGN);
    }
    switch (options.action) {
    case ACTION_HELP: puts(OPTIONS_HELP); return EXIT_SUCCESS;
    case ACTION_LIST: usb_adapter_list(); return EXIT_SUCCESS;
    case ACTION_COPY:
    case ACTION_MEASURE:
    case ACTION_FIX_SOUND: return work_on_sound(&options);
    case ACTION_INSPECT:
    case ACTION_PLAY:
    case ACTION_RENDER: return work_on_clip(&options);
    case ACTION_CAPTURE: return capture(&options);
    }
    return EXIT_BAD_USAGE;
}
