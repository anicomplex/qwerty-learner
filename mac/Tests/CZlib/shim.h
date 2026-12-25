#include <zlib.h>
static inline long inflate_raw(unsigned char *out, long outLen, const unsigned char *in, long inLen) {
    z_stream s = {0}; if (inflateInit2(&s, -15) != Z_OK) return -1;
    s.next_in = (unsigned char *)in; s.avail_in = inLen; s.next_out = out; s.avail_out = outLen;
    int r = inflate(&s, Z_FINISH); long n = s.total_out; inflateEnd(&s); return r == Z_STREAM_END ? n : -1;
}
