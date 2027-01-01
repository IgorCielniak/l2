/* Declared twice, as headers do (extern_same_signature.sl). */
struct Pt { long x, y; };
long bar(long);
long bar(long);
long pt_x(struct Pt *p);
long pt_x(struct Pt *p);
long pt_sum(struct Pt p);
long pt_sum(struct Pt p);
