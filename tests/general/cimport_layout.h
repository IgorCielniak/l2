/* Structs laid out as the C compiler lays them out, and the header's
 * typedefs in signatures and fields (cimport_layout.sl). */
#define N 4
typedef double real;
typedef real real2;
typedef unsigned char byte;
typedef unsigned short u16;
typedef enum { RED, GREEN } color;

typedef struct inner { int a; char b; } inner_t;
typedef struct {
  char c;
  inner_t in;
  double d;
  int arr[N * 2];
  unsigned flags : 3;
  unsigned more : 5;
  unsigned long big : 40;
  int (*cb)(int, int);
  char name[16], *ptr, ch;
  const char *s;
  long long ll;
  unsigned char uc;
  short sh[3][2];
  struct inner in2;
  float f;
} outer_t;

/* A bit-field's unit is its type's, but the next field takes the next byte. */
struct small_bits { int a : 3; char c; };
/* A bit-field that does not fit what is left of its unit starts the next. */
struct split_bits { char c; int a : 20; int b : 20; short s; };
/* Typedefs of fields, and a flexible array member (no room). */
struct typed { byte b; u16 w; real r; color k; byte tail[]; };
union un { int i; double d; char c[12]; unsigned bits : 7; };

real half(real x);
real2 half2(real2 x);
byte lowb(int x);
color next_color(color c);
void fill(outer_t *o);
