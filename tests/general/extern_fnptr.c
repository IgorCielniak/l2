#include <stdarg.h>
#include <stdio.h>
#include <stdint.h>
/* The functions extern_fnptr.sl calls by their addresses. */
struct pt { long x, y; }; struct big { long a, b, c; }; struct mix { double d; long i; };
int f_int(int a, int b){ return a-b; }
unsigned f_u(unsigned a){ return a+1; } short f_s(short a){ return a; } unsigned short f_us(unsigned short a){return a;}
signed char f_c(signed char a){return a;} unsigned char f_uc(unsigned char a){return a;} long long f_l(long long a){return a*2;}
_Bool f_b(int a){return a>3;}
double f_d(double a, double b){ return a/b; } float f_f(float a, double b, float c){ return a*b+c; }
long f_many(long a,long b,long c,long d,long e,long f,long g,long h){ return a+10*b+100*c+1000*d+10000*e+100000*f+1000000*g+10000000*h; }
long f_six(long a,long b,long c,long d,long e,long f){ return a+10*b+100*c+1000*d+10000*e+100000*f; }
double f_manyd(double a,double b,double c,double d,double e,double f,double g,double h,double i,float j,long k){ return a+2*b+3*c+4*d+5*e+6*f+7*g+8*h+9*i+10*j+11*k; }
struct pt f_pt(struct pt a,long k){ a.x+=k; a.y*=k; return a; } struct big f_big(struct big a, struct mix m){ a.a+=m.i; a.b+=(long)m.d; return a; }
struct mix f_mix(struct mix m, double k){ m.d*=k; m.i++; return m; }
void f_void(char *p){ *p='Z'; }
/* 0 when the stack is aligned at the call: the frame is 16 bytes below it then */
long f_align(void){ return (long)__builtin_frame_address(0) & 15; }
void *fns[]={f_int,f_u,f_s,f_us,f_c,f_uc,f_l,f_b,f_d,f_f,f_many,f_six,f_manyd,f_pt,f_big,f_mix,f_void,f_align,printf};
void *fn(int i){ return fns[i]; }
