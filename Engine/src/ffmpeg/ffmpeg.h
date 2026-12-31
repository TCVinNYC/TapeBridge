/* Runs the copies of FFmpeg and FFprobe that sit beside this program. */
#ifndef FFMPEG_H
#define FFMPEG_H
#include <sys/types.h>

/* A growing, always NULL-terminated argument list. Text is not copied. */
typedef struct {
    const char *items[96];
    int count;
} Arguments;

void arguments_add(Arguments *arguments, const char *const *items); /* NULL-terminated */
#define ARGUMENTS_ADD(arguments, ...) arguments_add(arguments, (const char *const[]){__VA_ARGS__, NULL})

/* Starts FFmpeg with quiet defaults, never overwriting files. It sees `pipes`, if there are any, as
 * pipe:3 and pipe:4. Returns 0 if it couldn't start. */
pid_t ffmpeg_start(const Arguments *arguments, const int *pipes, int pipe_count);
/* Starts FFprobe, which reports on a file. */
pid_t ffprobe_start(const Arguments *arguments, int pipe);
/* Waits for it to end. 0 if it succeeded. */
int ffmpeg_wait(pid_t pid);
/* Ends everything started here, now and from now on. Safe to call from a signal handler. */
void ffmpeg_cancel_all(void);

#endif
