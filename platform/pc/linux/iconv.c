// platform/pc/linux/iconv.c (WS1): becomes libiconv.so.2 beside the game. The ready-made SDL3 for Linux (tools/pins.json) asks
// GNU libiconv for text conversion under these three names. Every Linux has the same functions in its C library already.
#include <iconv.h>
#include <stddef.h>

iconv_t libiconv_open(const char *to, const char *from) { return iconv_open(to, from); }
size_t libiconv(iconv_t c, char **in, size_t *in_left, char **out, size_t *out_left) { return iconv(c, in, in_left, out, out_left); }
int libiconv_close(iconv_t c) { return iconv_close(c); }
