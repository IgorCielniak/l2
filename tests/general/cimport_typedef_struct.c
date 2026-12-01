#include "cimport_typedef_struct.h"
long dot(Vec a, Vec b) { return a.x * b.x + a.y * b.y; }
long pdot(struct Pt a, struct Pt b) { return a.x * b.x + a.y * b.y; }
Vec vmake(long x, long y) { Vec v = {x, y}; return v; }
