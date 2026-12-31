/* The file the app reads live pictures from. */
#ifndef PICTURE_FILE_H
#define PICTURE_FILE_H
#include <stddef.h>

/* Replaces it in one step, so a reader never sees half a picture, by way of one beside it whose name ends in `writer`. */
void picture_file_replace(const char *path, const char *writer, const void *data, size_t size);

#endif
