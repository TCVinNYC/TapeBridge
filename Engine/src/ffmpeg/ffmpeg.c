#include "ffmpeg/ffmpeg.h"
#include <errno.h>
#include <limits.h>
#include <mach-o/dyld.h>
#include <signal.h>
#include <spawn.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>

extern char **environ;

enum { MOST_RUNNING = 4 };
static volatile sig_atomic_t running[MOST_RUNNING], is_cancelled;

void arguments_add(Arguments *arguments, const char *const *items) {
    const int limit = (int)(sizeof(arguments->items) / sizeof(*arguments->items)) - 1;
    for (; *items; items++) {
        if (arguments->count == limit) abort(); /* a programming error, not something a tape can cause */
        arguments->items[arguments->count++] = *items;
    }
    arguments->items[arguments->count] = NULL;
}

/* The full path of a program in the same folder as this one. */
static void beside_us(const char *name, char path[PATH_MAX]) {
    char here[PATH_MAX];
    uint32_t size = sizeof(here);
    if (_NSGetExecutablePath(here, &size) || !realpath(here, path)) {
        snprintf(path, PATH_MAX, "%s", name);
        return;
    }
    char *slash = strrchr(path, '/');
    snprintf(slash + 1, PATH_MAX - (size_t)(slash + 1 - path), "%s", name);
}

static pid_t start(const Arguments *arguments, const int *pipes, int pipe_count) {
    posix_spawn_file_actions_t files;
    posix_spawnattr_t attributes;
    posix_spawn_file_actions_init(&files);
    posix_spawnattr_init(&attributes);
    /* Its own group, so Ctrl-C reaches this program first and the movie can be finished. */
    posix_spawnattr_setflags(&attributes, POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_CLOEXEC_DEFAULT);
    posix_spawnattr_setpgroup(&attributes, 0);
    posix_spawn_file_actions_addopen(&files, 0, "/dev/null", 0, 0);
    posix_spawn_file_actions_adddup2(&files, 2, 1); /* standard output carries this program's events */
    posix_spawn_file_actions_adddup2(&files, 2, 2);
    /* Moved out of the way first, because one of them may already be number 3 or 4. */
    for (int i = 0; i < pipe_count; i++) posix_spawn_file_actions_adddup2(&files, pipes[i], 20 + i);
    for (int i = 0; i < pipe_count; i++) {
        posix_spawn_file_actions_adddup2(&files, 20 + i, 3 + i);
        posix_spawn_file_actions_addclose(&files, 20 + i);
    }

    pid_t pid = 0;
    int error = posix_spawn(&pid, arguments->items[0], &files, &attributes, (char *const *)arguments->items, environ);
    posix_spawn_file_actions_destroy(&files);
    posix_spawnattr_destroy(&attributes);
    if (error) {
        fprintf(stderr, "Couldn't start %s: %s\n", arguments->items[0], strerror(error));
        return 0;
    }
    for (int i = 0; i < MOST_RUNNING; i++)
        if (!running[i]) {
            running[i] = pid;
            break;
        }
    if (is_cancelled) kill(pid, SIGKILL);
    return pid;
}

pid_t ffmpeg_start(const Arguments *arguments, const int *pipes, int pipe_count) {
    char program[PATH_MAX];
    beside_us("ffmpeg", program);
    Arguments all = {0};
    ARGUMENTS_ADD(&all, program, "-hide_banner", "-nostdin", "-nostats", "-loglevel", "warning", "-n");
    arguments_add(&all, arguments->items);
    return start(&all, pipes, pipe_count);
}

pid_t ffprobe_start(const Arguments *arguments, int pipe) {
    char program[PATH_MAX];
    beside_us("ffprobe", program);
    Arguments all = {0};
    ARGUMENTS_ADD(&all, program, "-hide_banner", "-loglevel", "error", "-o", "pipe:3");
    arguments_add(&all, arguments->items);
    return start(&all, &pipe, 1);
}

int ffmpeg_wait(pid_t pid) {
    int status = 0;
    while (waitpid(pid, &status, 0) < 0)
        if (errno != EINTR) return -1;
    for (int i = 0; i < MOST_RUNNING; i++)
        if (running[i] == pid) running[i] = 0;
    return WIFEXITED(status) && WEXITSTATUS(status) == 0 ? 0 : -1;
}

void ffmpeg_cancel_all(void) {
    is_cancelled = 1;
    for (int i = 0; i < MOST_RUNNING; i++)
        if (running[i]) kill(running[i], SIGKILL);
}
