#include "cimport_layout.h"

real half(real x) { return x / 2; }
real2 half2(real2 x) { return x / 2; }
byte lowb(int x) { return (byte)x; }
color next_color(color c) { return c == RED ? GREEN : RED; }
void fill(outer_t *o) {
  o->flags = 5;
  o->more = 17;
  o->big = 123456789;
  o->ch = 'q';
  o->uc = 200;
  o->f = 2.5f;
}
