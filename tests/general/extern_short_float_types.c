/* Floats through the short type names f32 and f64. */
float half_f32(float x) { return x / 2; }
double half_f64(double x) { return x / 2; }
double call_f32_f64(float (*f)(float), double (*g)(double)) { return (double)f(1.5f) + g(0.25); }
