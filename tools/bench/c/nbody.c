// tools/bench/runtime/nbody.sl in C, for comparison: cc -O2 -ffp-contract=off nbody.c -lm
#include <math.h>
#include <stdio.h>
#include <string.h>
#define DAYS 365.24
#define PI 3.141592653589793
static long bits(double x) { long n; memcpy(&n, &x, 8); return n; }
typedef struct { double x, y, z, vx, vy, vz, mass; } Body;
static void set(Body *b, double x, double y, double z, double vx, double vy, double vz, double mass) {
    *b = (Body){x, y, z, vx * DAYS, vy * DAYS, vz * DAYS, mass * ((4.0 * PI) * PI)};
}
static void advance(Body *bs, double dt) {
    for (int i = 0; i < 5; i++) {
        Body *a = bs + i;
        for (int j = i + 1; j < 5; j++) {
            Body *b = bs + j;
            double dx = a->x - b->x, dy = a->y - b->y, dz = a->z - b->z;
            double d2 = dx * dx + dy * dy + dz * dz;
            double mag = dt / (d2 * sqrt(d2));
            double mb = b->mass * mag, ma = a->mass * mag;
            a->vx -= dx * mb; a->vy -= dy * mb; a->vz -= dz * mb;
            b->vx += dx * ma; b->vy += dy * ma; b->vz += dz * ma;
        }
    }
    for (int i = 0; i < 5; i++) {
        Body *a = bs + i;
        a->x += dt * a->vx; a->y += dt * a->vy; a->z += dt * a->vz;
    }
}
static double energy(Body *bs) {
    double e = 0;
    for (int i = 0; i < 5; i++) {
        Body *a = bs + i;
        e += (a->vx * a->vx + a->vy * a->vy + a->vz * a->vz) * a->mass * 0.5;
        for (int j = i + 1; j < 5; j++) {
            Body *b = bs + j;
            double dx = a->x - b->x, dy = a->y - b->y, dz = a->z - b->z;
            e -= a->mass * b->mass / sqrt(dx * dx + dy * dy + dz * dz);
        }
    }
    return e;
}
int main(void) {
    Body bs[5];
    set(bs, 0, 0, 0, 0, 0, 0, 1);
    set(bs + 1, 4.84143144246472090, -1.16032004402742839, -0.103622044471123109,
        0.00166007664274403694, 0.00769901118419740425, -0.0000690460016972063023, 0.000954791938424326609);
    set(bs + 2, 8.34336671824457987, 4.12479856412430479, -0.403523417114321381,
        -0.00276742510726411831, 0.00499852801234917238, 0.0000230417297573763929, 0.000285885980666130812);
    set(bs + 3, 12.8943695621391310, -15.1111514016986312, -0.223307578892655734,
        0.00296460137564761618, 0.00237847173959480950, -0.0000296589568540237556, 0.0000436624404335156298);
    set(bs + 4, 15.3796971148509165, -25.9193146099879641, 0.179258772950371181,
        0.00268067772490389322, 0.00162824170038242295, -0.0000951592254519715870, 0.0000515138902046611451);
    double px = 0, py = 0, pz = 0;
    for (int i = 0; i < 5; i++) {
        px += bs[i].vx * bs[i].mass; py += bs[i].vy * bs[i].mass; pz += bs[i].vz * bs[i].mass;
    }
    bs[0].vx = -px / bs[0].mass; bs[0].vy = -py / bs[0].mass; bs[0].vz = -pz / bs[0].mass;
    printf("%ld ", bits(energy(bs)));
    for (int i = 0; i < 2000000; i++) advance(bs, 0.01);
    printf("%ld\n", bits(energy(bs)));
}
