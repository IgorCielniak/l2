# C functions called by their addresses: extern RET (*NAME)(TYPE name, ...)
# makes a word that takes the arguments and, on top, the address.  Integers
# of each width, floats, more arguments than registers, structs by value,
# no arguments, a variadic one, the stack's alignment (0) and the data
# stack's depth after them all (0).

import stdlib.sl
import float.sl
cstruct Pt cfield x long cfield y long end
cstruct Big cfield a long cfield b long cfield c long end
cstruct Mix cfield d double cfield i long end
extern void* fn(int i)
extern int (*c_ii)(int a, int b)
extern unsigned int (*c_u)(unsigned int a)
extern short (*c_s)(short a)
extern unsigned short (*c_us)(unsigned short)
extern signed char (*c_c)(signed char a)
extern unsigned char (*c_uc)(unsigned char a)
extern long long ( * c_l ) (long long a)
extern bool (*c_b)(int a)
extern double (*c_dd)(double a, double b)
extern float (*c_f)(float a, double b, float c)
extern long (*c_many)(long a, long b, long c, long d, long e, long f, long g, long h)
extern long (*c_six)(long a, long b, long c, long d, long e, long f)
extern double (*c_manyd)(double a, double b, double c, double d, double e, double f, double g, double h, double i, float j, long k)
extern struct Pt (*c_pt)(struct Pt a, long k)
extern struct Big (*c_big)(struct Big a, struct Mix m)
extern struct Mix (*c_mix)(struct Mix m, double k)
extern void (*c_void)(char *p)
extern long (*c_none)(void)
extern int (*c_printf)(const char *fmt, ...)
extern int fflush(void* f)
word pi puti cr end
word main
  0 fflush drop
  3 10 0 fn c_ii pi  -1 1 fn c_u pi  -5 2 fn c_s pi  -5 3 fn c_us pi  -7 4 fn c_c pi  -7 5 fn c_uc pi
  1 40 shl 6 fn c_l pi  4 7 fn c_b pi 1 7 fn c_b pi
  7.0 2.0 8 fn c_dd fputln  1.5 2.0 0.25 9 fn c_f fputln
  1 2 3 4 5 6 7 8 10 fn c_many pi   1 2 3 4 5 6 11 fn c_six pi
  1.0 2.0 3.0 4.0 5.0 6.0 7.0 8.0 9.0 10.5 11 12 fn c_manyd fputln
  Pt.size alloc let p in p 3 Pt.x! p 4 Pt.y! p 5 13 fn c_pt let q in q Pt.x@ pi q Pt.y@ pi q Pt.size free p Pt.size free end end
  Big.size alloc Mix.size alloc let b m in b 1 Big.a! b 2 Big.b! b 3 Big.c! m 2.5 Mix.d! m 9 Mix.i!
     b m 14 fn c_big let r in r Big.a@ pi r Big.b@ pi r Big.c@ pi r Big.size free end
     m 2.0 15 fn c_mix let r in r Mix.d@ fputln r Mix.i@ pi r Mix.size free end
     b Big.size free m Mix.size free end
  8 alloc let s in s 'a' u8! s 16 fn c_void s u8@ pi s 8 free end
  17 fn c_none pi
  "%d-%s-%ld\n" drop 42 "yes" drop 7 18 fn 3 c_printf drop 0 fflush drop
  depth pi
  0
end
