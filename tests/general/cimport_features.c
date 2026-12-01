#include "cimport_features.h"
static long plus(long a, long b) { return a + b; }
binop feat_plus(void) { return plus; }
long feat_apply(binop f, long a, long b) { return f(a, b); }
long feat_apply2(long (*f)(long, long), long a, long b) { return f(a, b) * 2; }
long feat_flags_sum(struct flags *f) { return f->a + f->b + f->c; }
