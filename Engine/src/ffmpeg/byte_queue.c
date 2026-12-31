#include "ffmpeg/byte_queue.h"
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

enum { WRITE_BYTES = 65536, STALLED_MS = 5000 };

struct ByteQueue {
    unsigned char *data;
    size_t capacity, read_at, write_at, used;
    int descriptor;
    bool closing, failed;
    pthread_mutex_t lock;
    pthread_cond_t changed;
    pthread_t thread;
};

static bool write_all(int descriptor, const unsigned char *data, size_t size) {
    while (size) {
        ssize_t written = write(descriptor, data, size);
        if (written > 0) {
            data += written;
            size -= (size_t)written;
        } else if (written < 0 && errno == EAGAIN) {
            struct pollfd ready = {descriptor, POLLOUT, 0};
            int result = poll(&ready, 1, STALLED_MS);
            if (result == 0 || (result > 0 && ready.revents & (POLLERR | POLLHUP | POLLNVAL))) return false;
        } else if (!(written < 0 && errno == EINTR)) return false;
    }
    return true;
}

static void *write_loop(void *argument) {
    ByteQueue *q = argument;
    unsigned char chunk[WRITE_BYTES];
    pthread_mutex_lock(&q->lock);
    for (;;) {
        while (!q->used && !q->closing && !q->failed) pthread_cond_wait(&q->changed, &q->lock);
        if (q->failed || !q->used) break;
        size_t size = q->used < sizeof(chunk) ? q->used : sizeof(chunk);
        if (size > q->capacity - q->read_at) size = q->capacity - q->read_at;
        memcpy(chunk, q->data + q->read_at, size);
        q->read_at = (q->read_at + size) % q->capacity;
        q->used -= size;
        pthread_mutex_unlock(&q->lock);
        bool written = write_all(q->descriptor, chunk, size);
        pthread_mutex_lock(&q->lock);
        if (!written) q->failed = true;
    }
    pthread_mutex_unlock(&q->lock);
    close(q->descriptor);
    return NULL;
}

ByteQueue *byte_queue_open(int descriptor, size_t capacity) {
    ByteQueue *q = calloc(1, sizeof(*q));
    unsigned char *data = malloc(capacity);
    if (q && data) {
        q->data = data;
        q->capacity = capacity;
        q->descriptor = descriptor;
        pthread_mutex_init(&q->lock, NULL);
        pthread_cond_init(&q->changed, NULL);
        fcntl(descriptor, F_SETFL, fcntl(descriptor, F_GETFL) | O_NONBLOCK);
        if (pthread_create(&q->thread, NULL, write_loop, q) == 0) return q;
        pthread_mutex_destroy(&q->lock);
        pthread_cond_destroy(&q->changed);
    }
    free(data);
    free(q);
    close(descriptor);
    return NULL;
}

bool byte_queue_push(ByteQueue *q, const void *data, size_t size) {
    pthread_mutex_lock(&q->lock);
    if (q->closing || size > q->capacity - q->used) q->failed = true;
    bool accepted = !q->failed;
    if (accepted) {
        size_t first = size < q->capacity - q->write_at ? size : q->capacity - q->write_at;
        memcpy(q->data + q->write_at, data, first);
        memcpy(q->data, (const unsigned char *)data + first, size - first);
        q->write_at = (q->write_at + size) % q->capacity;
        q->used += size;
    }
    pthread_cond_signal(&q->changed);
    pthread_mutex_unlock(&q->lock);
    return accepted;
}

bool byte_queue_close(ByteQueue *q) {
    pthread_mutex_lock(&q->lock);
    q->closing = true;
    pthread_cond_signal(&q->changed);
    pthread_mutex_unlock(&q->lock);
    pthread_join(q->thread, NULL);
    bool complete = !q->failed;
    pthread_mutex_destroy(&q->lock);
    pthread_cond_destroy(&q->changed);
    free(q->data);
    free(q);
    return complete;
}
