/* What cimport reads from a header: #define and enum constants, unions,
 * bitfields, arrays, nested structs, function-pointer fields and
 * parameters. */
#ifndef CIMPORT_FEATURES_H
#define CIMPORT_FEATURES_H
#define FEAT_MAX 42
#define FEAT_HEX 0x10u
#define FEAT_NEG (-3)
#define FEAT_STR "not a number"
#define FEAT_EXPR (FEAT_MAX * 2 + (1 << 3))
#define FEAT_FN(x) ((x) + 1)
enum color { RED, GREEN = 5, BLUE };
typedef enum { SMALL = 1, LARGE = 1 << 4, HUGE_ONE = LARGE * 2 } size_kind;
union num { long i; double d; char bytes[12]; };
struct flags { unsigned a : 3, b : 5; int c; };
typedef struct { int x, y; } pt;
typedef long (*binop)(long, long);
typedef struct { pt corner; union num n; binop op; long (*op2)(long, long); char name[3][4]; short tail; } box;
long feat_apply(binop f, long a, long b);
long feat_apply2(long (*f)(long, long), long a, long b);
binop feat_plus(void);
long feat_flags_sum(struct flags *f);
#endif
