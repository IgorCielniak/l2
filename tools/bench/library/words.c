// tools/bench/library/words.sl's cases the way one would usually write them in C: the C library where it has
// the thing, a few lines of plain C where not.  A case that is missing here has no usual way (maps, JSON).
// The third number of a line is a check: it has to be the one that words.sl gives.
#define _GNU_SOURCE
#include <ctype.h>
#include <fcntl.h>
#include <pthread.h>
#include <regex.h>
#include <setjmp.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

typedef struct { char *p; long n; } Str;
#define S(text) ((Str){text, sizeof text - 1})
// (the compiler does not know what p is any more: nothing is moved out of a loop)
#define HIDE(p) __asm__ volatile("" : "+r"(p) : : "memory")

static Str words[8] = {S("a"), S("beta"), S("gamma ray"), S("delta wing 4"), S("epsilon"), S("zeta function"), S("eta"), S("a theta of some length")};
static Str same[8];
static Str rows[8] = {
    S("the quick brown fox jumps over the lazy dog near item17"),
    S("  some words with room around them, and a needle inside   "),
    S("key=value; other=thing; last=one"),
    S("GET /index.html HTTP/1.1 and the rest of the line"),
    S("a line, with commas, and the word the, three times the"),
    S("Nothing To See Here, Move Along NOW please"),
    S("1234 5678 9012 numbers 3456 and words7"),
    S("the last of them has <b>marks</b> & the needle")};
static Str numbers[8] = {S("7"), S("-42"), S("1234"), S("99999"), S("-7654321"), S("1234567890"), S("0"), S("9007199254740993")};
static Str reals[8] = {S("0.5"), S("-3.25"), S("3.14159265"), S("1e10"), S("2.718281828459045"), S("-0.001"), S("123456.789"), S("6.02214076e23")};
static long ints[1000];
static char *text, *room;
static long text_len;
static const char *file = "/tmp/l2-bench-words.txt";

static void *need(void *p) { if (!p) abort(); return p; }
static Str dup_str(const char *p, long n) { char *q = need(malloc(n + 1)); memcpy(q, p, n); q[n] = 0; return (Str){q, n}; }

static void prepare(void) {
    for (int i = 0; i < 8; i++) same[i] = dup_str(words[i].p, words[i].n);
    unsigned long x = 1;
    for (int i = 0; i < 1000; i++) { x = x * 6364136223846793005UL + 1442695040888963407UL; ints[i] = x >> 33; }
    text = need(malloc(1 << 16));
    for (int i = 0; i < 512; i++) { Str s = rows[i & 7]; memcpy(text + text_len, s.p, s.n); text_len += s.n; text[text_len++] = '\n'; }
    memcpy(text + text_len, "zebra\x01", 7); text_len += 6;
    room = need(malloc(1 << 20));
    FILE *f = need(fopen(file, "w")); fwrite(text, 1, text_len, f); fclose(f);
}

typedef struct { Str *at; long n, cap; } List;
static void push(List *l, char *p, long n) {
    if (l->n == l->cap) { l->cap = l->cap ? l->cap * 2 : 8; l->at = need(realloc(l->at, l->cap * sizeof *l->at)); }
    l->at[l->n++] = (Str){p, n};
}
typedef struct { char *p; long n, cap; } Buf;
static void room_for(Buf *b, long n) {
    if (b->n + n > b->cap) { while (b->n + n > b->cap) b->cap *= 2; b->p = need(realloc(b->p, b->cap)); }
}
static Buf buf(long cap) { return (Buf){need(malloc(cap)), 0, cap}; }
static void add(Buf *b, const char *p, long n) { room_for(b, n); memcpy(b->p + b->n, p, n); b->n += n; }
static void add_char(Buf *b, char c) { room_for(b, 1); b->p[b->n++] = c; }

#define CASE(name) static long name(long n) { long x = 0; for (long i = 0; i < n; i++) {
#define END } return x; }

CASE(str_copy) Str s = words[i & 7]; HIDE(s.p); Str c = dup_str(s.p, s.n); HIDE(c.p); x += c.n; free(c.p); END
CASE(str_cat) Str a = words[i & 7], b = words[(i + 1) & 7]; char *q = need(malloc(a.n + b.n + 1)); memcpy(q, a.p, a.n); memcpy(q + a.n, b.p, b.n); q[a.n + b.n] = 0; HIDE(q); x += a.n + b.n; free(q); END
CASE(streq) Str a = words[i & 7], b = same[i & 7]; HIDE(a.p); x += a.n == b.n && !memcmp(a.p, b.p, a.n); END
CASE(starts_with) Str a = rows[i & 7]; HIDE(a.p); x += a.n >= 4 && !memcmp(a.p, "the ", 4); END
CASE(index_of_line) Str a = rows[i & 7]; HIDE(a.p); char *q = memmem(a.p, a.n, "needle", 6); x += q ? q - a.p : -1; END
CASE(index_of_text) char *p = text; HIDE(p); char *q = memmem(p, text_len - (i & 3), "zebra", 5); x += q ? q - p : -1; END
CASE(index_of_byte) char *p = text; HIDE(p); char *q = memchr(p, 'z', text_len - (i & 3)); x += q ? q - p : -1; q = memchr(p, 1, text_len - ((i & 3) - 1)); x += q ? q - p : -1; END
CASE(count_byte) char *p = text; HIDE(p); long n_ = text_len - (i & 3), k = 0; for (long j = 0; j < n_; j++) k += p[j] == '\n'; x += k; END
CASE(trim) Str a = rows[i & 7]; HIDE(a.p); while (a.n && isspace((unsigned char)*a.p)) a.p++, a.n--; while (a.n && isspace((unsigned char)a.p[a.n - 1])) a.n--; x += a.n; END

static List split(char *p, long n, char c) {
    List l = {0};
    for (char *end = p + n;;) {
        char *q = memchr(p, c, end - p);
        if (!q) { push(&l, p, end - p); return l; }
        push(&l, p, q - p); p = q + 1;
    }
}
CASE(split_char) Str a = rows[i & 7]; HIDE(a.p); List l = split(a.p, a.n, ' '); HIDE(l.at); x += l.n; free(l.at); END
CASE(split_ws) Str a = rows[i & 7]; HIDE(a.p); List l = {0}; long j = 0;
    for (;;) { while (j < a.n && isspace((unsigned char)a.p[j])) j++; if (j == a.n) break; long k = j; while (j < a.n && !isspace((unsigned char)a.p[j])) j++; push(&l, a.p + k, j - k); }
    HIDE(l.at); x += l.n; free(l.at); END
CASE(lines) char *p = text; HIDE(p); List l = split(p, text_len - (i & 3), '\n'); HIDE(l.at); x += l.n; free(l.at); END
CASE(join) Str *l = i & 1 ? words : rows; HIDE(l); long m = 14; for (int j = 0; j < 8; j++) m += l[j].n; char *q = need(malloc(m + 1)), *r = q;
    for (int j = 0; j < 8; j++) { if (j) { memcpy(r, ", ", 2); r += 2; } memcpy(r, l[j].p, l[j].n); r += l[j].n; } *r = 0; HIDE(q); x += m; free(q); END
CASE(replace) char *p = text, *end = text + text_len - (i & 3); HIDE(p); Buf b = buf(text_len);
    for (char *q; (q = memmem(p, end - p, "the", 3)); p = q + 3) { add(&b, p, q - p); add(&b, "that", 4); } add(&b, p, end - p); HIDE(b.p); x += b.n; free(b.p); END
CASE(to_lower) Str a = rows[i & 7]; HIDE(a.p); char *q = need(malloc(a.n + 1)); for (long j = 0; j < a.n; j++) q[j] = tolower((unsigned char)a.p[j]); q[a.n] = 0; HIDE(q); x += (unsigned char)*q; free(q); END
CASE(parse_int) Str a = numbers[i & 7]; HIDE(a.p); x += strtol(a.p, 0, 10); END
CASE(int_str) char b[24]; char *q = b; int k = snprintf(q, 24, "%ld", ints[i % 1000]); HIDE(q); x += k; END
CASE(utf8_valid) char *p = text; HIDE(p); long n_ = text_len - (i & 3), j = 0; int ok = 1;
    while (j < n_) { unsigned char c = p[j]; int k = c < 128 ? 1 : c >= 0xc2 && c < 0xe0 ? 2 : c >= 0xe0 && c < 0xf0 ? 3 : c >= 0xf0 && c < 0xf5 ? 4 : 0;
        if (!k || j + k > n_) { ok = 0; break; } for (int m = 1; m < k; m++) if ((p[j + m] & 0xc0) != 0x80) ok = 0; j += k; } x += ok; END

CASE(buf_append) Buf b = buf(16); for (int j = 0; j < 100; j++) add(&b, words[j & 7].p, words[j & 7].n); HIDE(b.p); x += b.n; free(b.p); END
CASE(buf_char) Buf b = buf(16); for (int j = 0; j < 1000; j++) add_char(&b, (j & 63) + 32); HIDE(b.p); x += b.n; free(b.p); END
CASE(buf_int) Buf b = buf(16); for (int j = 0; j < 100; j++) { char t[24]; int k = snprintf(t, 24, "%ld", ints[j]); add(&b, t, k); } HIDE(b.p); x += b.n; free(b.p); END
CASE(format) char *q; int k = asprintf(&q, "%ld of %s", i & 7, words[i & 7].p); HIDE(q); x += k; free(q); END
CASE(format_float) char *q; int k = asprintf(&q, "%.3f", (i % 1000) / 8.0); HIDE(q); x += k; free(q); END
CASE(str_float) Str a = reals[i & 7]; HIDE(a.p); double d = strtod(a.p, 0); x += (d >= 9.3e18 ? (long)0x8000000000000000 : (long)d) & 255; END

CASE(da_push) long *a = 0, cap = 0, k = 0; for (long j = 0; j < 1000; j++) { if (k == cap) { cap = cap ? cap * 2 : 8; a = need(realloc(a, cap * 8)); } HIDE(a); a[k++] = j; } HIDE(a); x += k; free(a); END
CASE(da_get) long *a = ints, k = 0; HIDE(a); for (int j = 0; j < 1000; j++) k += a[j]; x += (k ^ i) & 1023; END
static int rising(const void *a, const void *b) { long x = *(long *)a, y = *(long *)b; return (x > y) - (x < y); }
static int falling(const void *a, const void *b) { return rising(b, a); }
CASE(sort) memcpy(room, ints, 8000); qsort(room, 1000, 8, rising); x += ((long *)room)[500] & 1023; END
CASE(sort_by) memcpy(room, ints, 8000); qsort(room, 1000, 8, falling); x += ((long *)room)[500] & 1023; END
static long lower_bound(long n) {
    long x = 0, *a = (long *)room; memcpy(room, ints, 8000); qsort(room, 1000, 8, rising);
    for (long i = 0; i < n; i++) { long v = ints[i % 1000], lo = 0, hi = 1000; while (lo < hi) { long m = (lo + hi) / 2; if (a[m] < v) lo = m + 1; else hi = m; } x += lo; }
    return x;
}

CASE(block) long *p = need(malloc((i & 7) * 8 + 24)); HIDE(p); *p = i; HIDE(p); x += *p & 1; free(p); END
CASE(blocks) long **r = (long **)room; for (long j = 0; j < 100; j++) { long *p = need(malloc((j * 37 & 511) + 16)); HIDE(p); *p = j; r[j] = p; } for (long j = 0; j < 100; j++) { x += *r[j]; free(r[j]); } END
CASE(grow) long *p = need(malloc(16)); for (int j = 0; j < 10; j++) { p = need(realloc(p, 32L << j)); HIDE(p); } *p = 5; HIDE(p); x += *p; free(p); END
typedef struct Chunk { struct Chunk *before; } Chunk;
CASE(arena) Chunk *c = need(malloc(4096)); c->before = 0; char *next = (char *)(c + 1), *end = (char *)c + 4096;
    for (long j = 0; j < 1000; j++) { if (next + 24 > end) { Chunk *d = need(malloc(4096)); d->before = c; c = d; next = (char *)(c + 1); end = (char *)c + 4096; } long *p = (long *)next; next += 24; HIDE(p); *p = j; }
    while (c) { Chunk *b = c->before; free(c); c = b; } x += 1; END
CASE(copy_small) Str a = words[i & 7]; char *q = room; HIDE(q); memcpy(q, a.p, a.n); HIDE(q); x += (unsigned char)*q + a.n; END
CASE(copy_text) char *q = room; HIDE(q); memcpy(q, text, text_len - (i & 3)); HIDE(q); x += (unsigned char)q[i & 7]; END
static long same_text(long n) { long x = 0; memcpy(room, text, text_len); for (long i = 0; i < n; i++) { char *q = room; HIDE(q); x += !memcmp(q, text, text_len - (i & 3)); } return x; }
CASE(fill) char *q = room; HIDE(q); memset(q, i & 7, 4096); HIDE(q); x += q[77]; END

CASE(re_compile) regex_t re; if (regcomp(&re, "([a-z]+)([0-9]+)", REG_EXTENDED)) abort(); x += re.re_nsub + 1; regfree(&re); END
static long re_find(long n) { long x = 0; regex_t re; if (regcomp(&re, "[a-z]+[0-9]+", REG_EXTENDED)) abort(); for (long i = 0; i < n; i++) { regmatch_t m; x += !regexec(&re, rows[i & 7].p, 1, &m, 0); } regfree(&re); return x; }
CASE(html) Str a = rows[i & 7]; HIDE(a.p); Buf b = buf(64); for (long j = 0; j < a.n; j++) switch (a.p[j]) { case '&': add(&b, "&amp;", 5); break; case '<': add(&b, "&lt;", 4); break; case '>': add(&b, "&gt;", 4); break; default: add_char(&b, a.p[j]); } HIDE(b.p); x += b.n; free(b.p); END
CASE(url) Str a = rows[i & 7]; HIDE(a.p); char *q = need(malloc(a.n * 3 + 1)), *r = q; for (long j = 0; j < a.n; j++) { unsigned char c = a.p[j]; if (isalnum(c) || strchr("-._~", c)) *r++ = c; else { *r++ = '%'; *r++ = "0123456789ABCDEF"[c >> 4]; *r++ = "0123456789ABCDEF"[c & 15]; } } HIDE(q); x += r - q; free(q); END
CASE(base64) static const char d[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"; unsigned char *p = (unsigned char *)text; HIDE(p); long n_ = text_len - (i & 3), j = 0; char *q = need(malloc((n_ + 2) / 3 * 4 + 1)), *r = q;
    for (; j + 2 < n_; j += 3) { unsigned v = p[j] << 16 | p[j + 1] << 8 | p[j + 2]; *r++ = d[v >> 18]; *r++ = d[v >> 12 & 63]; *r++ = d[v >> 6 & 63]; *r++ = d[v & 63]; }
    if (j < n_) { unsigned v = p[j] << 16 | (j + 1 < n_ ? p[j + 1] << 8 : 0); *r++ = d[v >> 18]; *r++ = d[v >> 12 & 63]; *r++ = j + 1 < n_ ? d[v >> 6 & 63] : '='; *r++ = '='; } HIDE(q); x += r - q; free(q); END
CASE(hex) unsigned char *p = (unsigned char *)text; HIDE(p); long n_ = text_len - (i & 3); for (long j = 0; j < n_; j++) { room[j * 2] = "0123456789abcdef"[p[j] >> 4]; room[j * 2 + 1] = "0123456789abcdef"[p[j] & 15]; } x += n_ * 2; END
static long fnv(long n) { unsigned long x = 0; for (long i = 0; i < n; i++) { Str a = rows[i & 7]; HIDE(a.p); unsigned long h = 0xcbf29ce484222325UL; for (long j = 0; j < a.n; j++) h = (h ^ (unsigned char)a.p[j]) * 0x100000001b3UL; x ^= h; } return x & 1023; }

CASE(now) struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); x += t.tv_sec * 1000000000 + t.tv_nsec > 0; END
CASE(time_text) time_t t = i * 86399; struct tm m; gmtime_r(&t, &m); char *q = need(malloc(32)); long k = strftime(q, 32, "%Y-%m-%d %H:%M:%S", &m); HIDE(q); x += k; free(q); END
CASE(path) Str a = words[i & 7]; char *q = need(malloc(9 + a.n + 1)); memcpy(q, "some/dir/", 9); memcpy(q + 9, a.p, a.n); q[9 + a.n] = 0; HIDE(q); x += 9 + a.n; free(q); END
CASE(exists) struct stat s; x += !stat(file, &s); END
CASE(read_all) int fd = open(file, O_RDONLY | O_CLOEXEC); struct stat s; fstat(fd, &s); char *q = need(malloc(s.st_size + 1)); long k = 0, r; while ((r = read(fd, q + k, s.st_size + 1 - k)) > 0) k += r; HIDE(q); close(fd); x += k; free(q); END
CASE(read_rows) FILE *f = need(fopen(file, "r")); char *l = 0; size_t cap = 0; long k; while ((k = getline(&l, &cap, f)) >= 0) x += k - (l[k - 1] == '\n'); free(l); fclose(f); END
static jmp_buf back;
static long tries(long n) { volatile long x = 0; for (volatile long i = 0; i < n; i++) if (!_setjmp(back)) x += i & 3; return x; }
static long throws(long n) { volatile long x = 0; for (volatile long i = 0; i < n; i++) { int e = _setjmp(back); if (!e) _longjmp(back, (i & 1) + 5); x += e; } return x; }
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
CASE(mutex) pthread_mutex_lock(&lock); x += i & 1; HIDE(x); pthread_mutex_unlock(&lock); END

static int count; static char **parts;
static long ns(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec * 1000000000 + t.tv_nsec; }
static long once(long (*f)(long), long n) { long a = ns(); volatile long x = f(n); (void)x; return ns() - a; }
static void run(const char *name, long (*f)(long)) {
    int want = count < 2;
    for (int i = 1; i < count; i++) want |= strstr(name, parts[i]) != 0;
    if (!want) return;
    long check = f(3), n = 1, best = 0x7fffffffffffffff;
    while (once(f, n) < 1000000) n *= 2;
    for (int i = 0; i < 15; i++) { long t = once(f, n); if (t < best) best = t; }
    printf("%s\t%ld\t%ld\n", name, best * 10 / n, check);
    fflush(stdout);
}
int main(int argc, char **argv) {
    count = argc; parts = argv; prepare();
    run("str_copy", str_copy); run("str_cat", str_cat); run("streq", streq); run("starts_with?", starts_with);
    run("index_of_line", index_of_line); run("index_of_text", index_of_text); run("index_of_byte", index_of_byte);
    run("count_byte", count_byte); run("trim", trim); run("split_char", split_char); run("split_ws", split_ws);
    run("lines", lines); run("join", join); run("replace", replace); run("to_lower", to_lower);
    run("parse_int", parse_int); run("int>str", int_str); run("utf8_valid?", utf8_valid);
    run("strbuf_append", buf_append); run("strbuf_append_char", buf_char); run("strbuf_append_int", buf_int);
    run("sprintf", format); run("sprintf_float", format_float); run("str>float", str_float);
    run("da_push", da_push); run("da_get", da_get); run("sort", sort); run("sort_by", sort_by); run("lower_bound", lower_bound);
    run("halloc", block); run("halloc_many", blocks); run("hrealloc", grow); run("arena_alloc", arena);
    run("memcpy_small", copy_small); run("memcpy_text", copy_text); run("memeq_text", same_text); run("memset", fill);
    run("regex_compile", re_compile); run("regex_search", re_find); run("html_text", html); run("url_encode", url);
    run("base64_encode", base64); run("hex_encode", hex); run("fnv1a64", fnv);
    run("monotonic_ns", now); run("time_format", time_text); run("path_join", path); run("exists?", exists);
    run("file_read", read_all); run("read_lines", read_rows); run("try", tries); run("throw", throws); run("mutex", mutex);
    return 0;
}
