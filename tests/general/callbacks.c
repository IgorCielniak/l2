/* C functions for callbacks.sl: they call the L2 words they are given. */
double apply_twice(double (*fn)(double), double x) { return fn(fn(x)); }

long call8(long (*fn)(long, long, long, long, long, long, long, long)) { return fn(1, 2, 3, 4, 5, 6, 7, 8); }

long call_nested(long (*fn)(long), long x) { return fn(x) * 10; }
