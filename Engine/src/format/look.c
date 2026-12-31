#include "format/look.h"
#include <stdio.h>
#include <string.h>

const char *look_problem(const Look *look) {
    /* The path becomes part of a filter description, where anything unusual would need escaping. */
    static const char plain[] = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789/._-+";
    if (look->table && look->table[strspn(look->table, plain)]) return "--look needs a path without spaces or symbols.";
    return look->table && strlen(look->table) > 300 ? "The path after --look is too long." : NULL;
}

/* Each pixel moves away from the average of its neighbours. The app's preview uses the same numbers. */
static void sharpening(int amount, bool interlaced, char *out, size_t size) {
    int near = -2 * amount, corner = -amount, centre = 1200 + 12 * amount;
    char grid[96];
    /* Interlaced, the lines above and below are another moment, so it reaches past them. */
    if (interlaced) snprintf(grid, sizeof(grid), "0 %d %d %d 0 0 0 0 0 0 0 %d %d %d 0 0 0 0 0 0 0 %d %d %d 0", corner, near, corner, near, centre, near, corner, near, corner);
    else snprintf(grid, sizeof(grid), "%d %d %d %d %d %d %d %d %d", corner, near, corner, near, centre, near, corner, near, corner);
    snprintf(out, size, "convolution='%s:%s:%s:%s:1/1200:1/1200:1/1200:1/1200',", grid, grid, grid, grid);
}

void look_filters(const Look *look, const LookPictures *pictures, char out[LOOK_FILTERS_SIZE]) {
    char table[360] = "", sharpen[420] = "", to_rgb[64] = "";
    *out = 0;
    if (!look->table && !look->sharpen && !pictures->are_rgb) return;
    if (!pictures->are_rgb) snprintf(to_rgb, sizeof(to_rgb), "scale=in_color_matrix=%s:out_range=pc,", pictures->matrix);
    if (look->table) snprintf(table, sizeof(table), "lut3d=file=%s:interp=trilinear,", look->table);
    if (look->sharpen) sharpening(look->sharpen, pictures->are_interlaced, sharpen, sizeof(sharpen));
    const char *working = strstr(pictures->result, "10") ? "gbrp10le" : "gbrp"; /* as fine as the movie can hold */
    snprintf(out, LOOK_FILTERS_SIZE, "%sformat=%s,%s%sscale=out_color_matrix=%s:out_range=tv,format=%s", to_rgb, working, table, sharpen, pictures->matrix, pictures->result);
}
