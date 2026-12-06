import stdlib.sl
import float.sl

# The short type names f32 and f64 are float and double: in xmm registers,
# in and out of C functions, callbacks and compile-time C calls.

extern f32 half_f32(f32 x)
extern f64 half_f64(f64 x)
extern f64 call_f32_f64(ptr f, ptr g)
extern f64 sqrt(f64 x)

word twice 2.0 f* end
callback f32 twice(f32 x)
word quarter 4.0 f/ end
callback f64 quarter(f64 x)

word roots 16.0 sqrt fputln end
compile-time roots

word main
    5.0 half_f32 fputln
    3.0 half_f64 fputln
    twice.cb quarter.cb call_f32_f64 fputln
    roots
    0
end
