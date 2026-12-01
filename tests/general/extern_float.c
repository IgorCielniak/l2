/* C functions with float arguments and results, for extern_float.sl. */
float half_f(float x) { return x / 2.0f; }
float mix_f(int n, float a, double b, float c) { return (float)(n * a + b - c); }
double widen_f(float x) { return (double)x; }
/* nine floats: the ninth is passed on the stack */
float sum9_f(float a, float b, float c, float d, float e, float f, float g, float h, float i) {
    return a + b + c + d + e + f + g + h + 10.0f * i;
}
