// tools/bench/runtime/hashmap.sl in C, for comparison: cc -O2 hashmap.c
// (stdlib/hashmap.sl's map: open addressing, linear probing, the keys, the
// values and a byte of state for each slot in one block of memory)
#include <stdio.h>
#include <stdlib.h>
enum { EMPTY, LIVE, DEAD };
typedef struct {
    long count, cap;
    long *keys, *vals;
    unsigned char *flags;
    long dead;
} Map;
static void arrays(Map *m, long cap) {
    m->keys = calloc(cap, 17);
    if (!m->keys) {
        fputs("out of memory\n", stderr);
        exit(1);
    }
    m->vals = m->keys + cap;
    m->flags = (unsigned char *)(m->vals + cap);
    m->cap = cap;
}
static Map *map_new(long hint) {
    long cap = 8;
    while (cap < hint) cap *= 2;
    Map *m = calloc(1, sizeof *m);
    if (!m) exit(1);
    arrays(m, cap);
    return m;
}
static void map_free(Map *m) {
    free(m->keys);
    free(m);
}
static unsigned long hash(unsigned long x) {
    x = (x ^ x >> 30) * 0xbf58476d1ce4e5b9;
    x = (x ^ x >> 27) * 0x94d049bb133111eb;
    return x ^ x >> 31;
}
// The key's slot, *found 1; else the slot for it, *found 0.
static long probe(const Map *m, long key, int *found) {
    long mask = m->cap - 1, i = hash(key) & mask, dead = -1;
    for (;; i = (i + 1) & mask) {
        if (m->flags[i] == EMPTY) {
            *found = 0;
            return dead < 0 ? i : dead;
        }
        if (m->flags[i] == DEAD) {
            if (dead < 0) dead = i;
        } else if (m->keys[i] == key) {
            *found = 1;
            return i;
        }
    }
}
static void resize(Map *m, long cap) {
    Map old = *m;
    arrays(m, cap);
    m->dead = 0;
    long mask = cap - 1;
    for (long i = 0; i < old.cap; i++) {
        if (old.flags[i] != LIVE) continue;
        long to = hash(old.keys[i]) & mask;
        while (m->flags[to] != EMPTY) to = (to + 1) & mask;
        m->flags[to] = LIVE;
        m->keys[to] = old.keys[i];
        m->vals[to] = old.vals[i];
    }
    free(old.keys);
}
static void map_set(Map *m, long key, long val) {
    if (m->count * 10 >= m->cap * 7) resize(m, m->cap * 2);
    else if ((m->count + m->dead) * 10 >= m->cap * 7) resize(m, m->count * 2 >= m->cap ? m->cap * 2 : m->cap);
    int found;
    long i = probe(m, key, &found);
    m->keys[i] = key;
    m->vals[i] = val;
    if (m->flags[i] == DEAD) m->dead--;
    m->flags[i] = LIVE;
    if (!found) m->count++;
}
static int map_get(const Map *m, long key, long *val) {
    int found;
    long i = probe(m, key, &found);
    *val = found ? m->vals[i] : 0;
    return found;
}
int main(void) {
    Map *m = map_new(16);
    for (long i = 2000000; i > 0; i--) map_set(m, i, i * 3);
    long sum = 0, val;
    for (long i = 2000000; i > 0; i--) {
        map_get(m, i, &val);
        sum += val;
    }
    printf("%ld\n", sum);
    map_free(m);
}
