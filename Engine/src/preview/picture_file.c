#include "preview/picture_file.h"
#include <stdbool.h>
#include <stdio.h>
#include <sys/param.h>
#include <unistd.h>

void picture_file_replace(const char *path, const char *writer, const void *data, size_t size) {
    char temporary[MAXPATHLEN];
    snprintf(temporary, sizeof(temporary), "%s.%s", path, writer);
    FILE *file = fopen(temporary, "wb");
    if (!file) return;
    bool written = fwrite(data, size, 1, file) == 1;
    if (fclose(file) == 0 && written) rename(temporary, path);
    else unlink(temporary);
}
