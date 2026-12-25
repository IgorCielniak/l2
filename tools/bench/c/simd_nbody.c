// tools/bench/runtime/simd_nbody.sl in C, for comparison: cc -O2 -ffp-contract=off simd_nbody.c -lm
#include <emmintrin.h>
#include <math.h>
#include <stdio.h>
#include <string.h>
#define PI 3.141592653589793
#define DAYS 365.24
#define STEPS 2000000
typedef struct { __m128d xy, z, vxy, vz; double mass; } Body;
static double sum(__m128d v) { return _mm_cvtsd_f64(_mm_add_sd(v, _mm_unpackhi_pd(v, v))); }
static void set(Body *b, double x, double y, double z, double vx, double vy, double vz, double mass) {
    b->xy = _mm_set_pd(y, x), b->z = _mm_set_pd(0, z);
    b->vxy = _mm_set_pd(vy * DAYS, vx * DAYS), b->vz = _mm_set_pd(0, vz * DAYS);
    b->mass = mass * (4.0 * PI * PI);
}
__attribute__((noinline)) static void advance(Body *bs, double dt) {
    __m128d dt2 = _mm_set1_pd(dt);
    for (int i = 0; i < 5; i++) {
        Body *a = bs + i;
        for (int j = i + 1; j < 5; j++) {
            Body *b = bs + j;
            __m128d d = _mm_sub_pd(a->xy, b->xy), e = _mm_sub_pd(a->z, b->z);
            double d2 = sum(_mm_mul_pd(d, d)) + _mm_cvtsd_f64(_mm_mul_pd(e, e));
            double mag = dt / (d2 * sqrt(d2));
            __m128d mb = _mm_set1_pd(b->mass * mag), ma = _mm_set1_pd(a->mass * mag);
            a->vxy = _mm_sub_pd(a->vxy, _mm_mul_pd(d, mb));
            a->vz = _mm_sub_pd(a->vz, _mm_mul_pd(e, mb));
            b->vxy = _mm_add_pd(b->vxy, _mm_mul_pd(d, ma));
            b->vz = _mm_add_pd(b->vz, _mm_mul_pd(e, ma));
        }
    }
    for (int i = 0; i < 5; i++) {
        bs[i].xy = _mm_add_pd(bs[i].xy, _mm_mul_pd(dt2, bs[i].vxy));
        bs[i].z = _mm_add_pd(bs[i].z, _mm_mul_pd(dt2, bs[i].vz));
    }
}
static double energy(Body *bs) {
    double e = 0;
    for (int i = 0; i < 5; i++) {
        Body *a = bs + i;
        double vz = _mm_cvtsd_f64(a->vz);
        e += (sum(_mm_mul_pd(a->vxy, a->vxy)) + vz * vz) * a->mass * 0.5;
        for (int j = i + 1; j < 5; j++) {
            __m128d d = _mm_sub_pd(a->xy, bs[j].xy), f = _mm_sub_pd(a->z, bs[j].z);
            e -= a->mass * bs[j].mass / sqrt(sum(_mm_mul_pd(d, d)) + _mm_cvtsd_f64(_mm_mul_pd(f, f)));
        }
    }
    return e;
}
static void offset(Body *bs) {
    __m128d p = _mm_setzero_pd(), q = p, sign = _mm_set1_pd(-0.0);
    for (int i = 0; i < 5; i++) {
        __m128d m = _mm_set1_pd(bs[i].mass);
        p = _mm_add_pd(p, _mm_mul_pd(bs[i].vxy, m));
        q = _mm_add_pd(q, _mm_mul_pd(bs[i].vz, m));
    }
    __m128d m = _mm_set1_pd(bs->mass);
    bs->vxy = _mm_div_pd(_mm_xor_pd(p, sign), m);
    bs->vz = _mm_div_pd(_mm_xor_pd(q, sign), m);
}
static void show(double x) {
    long n;
    memcpy(&n, &x, 8);
    printf("%ld\n", n);
}
int main(void) {
    static Body bs[5];
    set(bs, 0, 0, 0, 0, 0, 0, 1);
    set(bs + 1, 4.84143144246472090, -1.16032004402742839, -0.103622044471123109, 0.00166007664274403694, 0.00769901118419740425, -0.0000690460016972063023, 0.000954791938424326609);
    set(bs + 2, 8.34336671824457987, 4.12479856412430479, -0.403523417114321381, -0.00276742510726411831, 0.00499852801234917238, 0.0000230417297573763929, 0.000285885980666130812);
    set(bs + 3, 12.8943695621391310, -15.1111514016986312, -0.223307578892655734, 0.00296460137564761618, 0.00237847173959480950, -0.0000296589568540237556, 0.0000436624404335156298);
    set(bs + 4, 15.3796971148509165, -25.9193146099879641, 0.179258772950371181, 0.00268067772490389322, 0.00162824170038242295, -0.0000951592254519715870, 0.0000515138902046611451);
    offset(bs);
    show(energy(bs));
    for (int i = 0; i < STEPS; i++) advance(bs, 0.01);
    show(energy(bs));
}
