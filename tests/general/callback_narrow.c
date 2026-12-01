/* Calls L2 callbacks with garbage above their narrow arguments (allowed
 * by the ABI: the callee may use only the declared bits), for
 * callback_narrow.sl. */
typedef long (*wide2)(long, long);
typedef long (*wide8)(long, long, long, long, long, long, long, long);
typedef double (*wide_f)(double);

long call_narrow2(void *f) {
    /* an int -5 and an unsigned char 200, with junk above them */
    return ((wide2)f)((long)0x12345678fffffffbL, (long)0x7eadbeef000000c8L);
}

long call_narrow8(void *f) {
    /* short -3, bool 1, int 7 ... the 7th and 8th (int -2, unsigned short
     * 65535) on the C stack, each with junk above it */
    return ((wide8)f)((long)0x5555555500fffffdL, (long)0x1111111100000001L, 7, 0, 0, 0,
                      (long)0x22222222fffffffeL, (long)0x333333330000ffffL);
}

typedef float (*fcb)(float);
double call_float(void *f) { return (double)((fcb)f)(1.5f); }
