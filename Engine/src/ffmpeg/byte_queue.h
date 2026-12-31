/* A bounded queue that writes to a file descriptor on its own thread, so a slow reader
 * can never hold up USB. */
#ifndef BYTE_QUEUE_H
#define BYTE_QUEUE_H
#include <stdbool.h>
#include <stddef.h>

typedef struct ByteQueue ByteQueue;

ByteQueue *byte_queue_open(int descriptor, size_t capacity); /* takes ownership of the descriptor */
/* False if the queue is full or its reader has gone. After that every push fails. */
bool byte_queue_push(ByteQueue *queue, const void *data, size_t size);
/* Writes out what is left and frees the queue. False if anything was lost. */
bool byte_queue_close(ByteQueue *queue);

#endif
