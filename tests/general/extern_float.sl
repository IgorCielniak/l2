import stdlib.sl
import float.sl

# A C float argument is L2's double narrowed, and a float result is widened
# to a double (in registers and on the C stack, natively and in the
# compile-time VMs).

extern float half_f(float x)
extern float mix_f(int n, float a, double b, float c)
extern double widen_f(float x)
extern float sum9_f(float a, float b, float c, float d, float e, float f, float g, float h, float i)

word main
    3.0 half_f fputln                         # 1.5
    2 1.25 10.0 0.5 mix_f fputln              # 2 * 1.25 + 10 - 0.5
    0.75 widen_f fputln
    1.0 2.0 3.0 4.0 5.0 6.0 7.0 8.0 0.5 sum9_f fputln     # 36 + 5
    0
end
