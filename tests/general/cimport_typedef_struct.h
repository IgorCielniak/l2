/* A struct named only by its typedef, and one by its tag, passed and
 * returned by value (cimport_typedef_struct.sl). */
typedef struct { long x, y; } Vec;
struct Pt { long x, y; };
long dot(Vec a, Vec b);
long pdot(struct Pt a, struct Pt b);
Vec vmake(long x, long y);
