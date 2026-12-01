import stdlib.sl
import float.sl

# A callback's int, short, char and bool arguments are extended by their
# types (the bits above them are not the caller's), a float argument
# becomes a double and a float result is narrowed back.

extern long call_narrow2(void* f)
extern long call_narrow8(void* f)
extern double call_float(void* f)

word pair  swap 1000 * + end      # a * 1000 + b
callback long pair(int a, unsigned char b)

word eight
    with a b c d e f g h in
        a @ b @ + c @ + d @ + e @ + f @ + g @ + h @ +
    end
end
callback long eight(short a, bool b, int c, int d, int e, int f, int g, unsigned short h)

word triple 3.0 f* end
callback float triple(float x)

word main
    pair.cb call_narrow2 puti cr        # -5 * 1000 + 200
    eight.cb call_narrow8 puti cr       # -3 + 1 + 7 - 2 + 65535
    triple.cb call_float fputln         # 4.5
    0
end
