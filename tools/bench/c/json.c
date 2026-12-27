// tools/bench/runtime/json.sl in C, for comparison: cc -O2 json.c
// (stdlib/json.sl's parser and writer: the tree in an arena of its own, the
// items of open arrays and objects on a stack, each one's copied to memory of
// its exact size when it closes; strings looked through 16 bytes at a time)
#include <emmintrin.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static void *need(void *p) {
    if (!p) {
        fputs("out of memory\n", stderr);
        exit(1);
    }
    return p;
}

// ---- The arena (stdlib/arena.sl)

typedef struct Chunk { struct Chunk *before; long size; } Chunk;
typedef struct { Chunk *chunk; char *next, *end; long size; } Arena;

static Chunk *chunk_new(Chunk *before, long size) {
    Chunk *c = need(malloc(size));
    *c = (Chunk){before, size};
    return c;
}
static Arena *arena_new(long size) {
    size = (size + 15) & -16;
    Chunk *c = chunk_new(NULL, size);
    Arena *a = (Arena *)(c + 1);
    *a = (Arena){c, (char *)(a + 1), (char *)c + size, size};
    return a;
}
static void *arena_alloc(Arena *a, long n) {
    n = (n + 7) & -8;
    if (a->next + n > a->end) {
        long size = (n + 16 + 15) & -16;
        if (size < a->size) size = a->size;
        a->chunk = chunk_new(a->chunk, size);
        a->next = (char *)(a->chunk + 1);
        a->end = (char *)a->chunk + size;
    }
    void *p = a->next;
    a->next += n;
    return p;
}
static void arena_free(Arena *a) {
    for (Chunk *c = a->chunk, *before; c; c = before) {
        before = c->before;
        free(c);
    }
}

// ---- The string buffer (stdlib/strbuf.sl)

typedef struct { char *data; long len, cap; } Buf;

static Buf *buf_new(long cap) {
    Buf *b = need(malloc(sizeof *b));
    if (cap < 16) cap = 16;
    *b = (Buf){need(malloc(cap)), 0, cap};
    return b;
}
static void buf_free(Buf *b) {
    free(b->data);
    free(b);
}
static void buf_reserve(Buf *b, long extra) {
    long want = b->len + extra;
    if (want <= b->cap) return;
    b->cap = want > b->cap * 2 ? want : b->cap * 2;
    b->data = need(realloc(b->data, b->cap));
}
static void buf_char(Buf *b, char c) {
    if (b->len >= b->cap) buf_reserve(b, 1);
    b->data[b->len++] = c;
}
static void buf_add(Buf *b, const char *s, long n) {
    buf_reserve(b, n);
    memcpy(b->data + b->len, s, n);
    b->len += n;
}
static void buf_int(Buf *b, long n) {
    char digits[20], *p = digits + 20;
    unsigned long u = n;
    if (n < 0) {
        buf_char(b, '-');
        u = -u;
    }
    while (u >= 100) {
        unsigned pair = u % 100;
        u /= 100;
        *--p = '0' + pair % 10;
        *--p = '0' + pair / 10;
    }
    *--p = '0' + u % 10;
    if (u >= 10) *--p = '0' + u / 10;
    buf_add(b, p, digits + 20 - p);
}

// ---- The tree

enum { NUL, BOOL, INT, NUMBER, STRING, ARRAY, OBJECT };
typedef struct Node {
    long type;                                 // an owned arena's root: + 512
    union { long value; const char *text; struct Node **items; struct Member *members; };
    long len, cap;
    Arena *arena;                              // arrays and objects only
    void *index;                               // objects only
} Node;
typedef struct Member { const char *key; long key_len; Node *value; } Member;
#define NODE_SIZE offsetof(Node, arena)
// A string's or a number's text, after its node.
static char *own(Node *n) { return (char *)n + NODE_SIZE; }

typedef struct {
    const char *start, *end, *at;
    const char *error;
    const char *error_at;
    long depth;
    Arena *arena;
    long *stack, used, room;                   // cells
    long first[64];
} Parser;

static Node *value(Parser *p);

static Node *node(Parser *p, long extra, long type, long v) {
    Node *n = arena_alloc(p->arena, NODE_SIZE + extra + (type >= ARRAY ? 8 : 0) + (type == OBJECT ? 8 : 0));
    n->type = type;
    n->value = v;
    n->len = n->cap = 0;
    if (type >= ARRAY) n->arena = p->arena;
    if (type == OBJECT) n->index = NULL;
    return n;
}
static void push(Parser *p, long cell) {
    if (p->used == p->room) {
        long *more = need(malloc(p->room * 2 * 8));
        memcpy(more, p->stack, p->used * 8);
        if (p->stack != p->first) free(p->stack);
        p->stack = more;
        p->room *= 2;
    }
    p->stack[p->used++] = cell;
}
static Node *close_items(Parser *p, long start, long type, long cells) {
    long n = p->used - start;
    Node *o = node(p, 0, type, 0);
    if (n > 0) {
        o->items = arena_alloc(p->arena, n * 8);
        memcpy(o->items, p->stack + start, n * 8);
    }
    o->len = o->cap = n / cells;
    p->used = start;
    return o;
}
static Node *fail(Parser *p, const char *why) {
    if (!p->error) {
        p->error = why;
        p->error_at = p->at;
    }
    return NULL;
}
static int peek(const Parser *p) { return p->at < p->end ? (unsigned char)*p->at : -1; }
static void skip_space(Parser *p) {
    while (p->at < p->end && (*p->at == ' ' || *p->at == '\n' || *p->at == '\t' || *p->at == '\r')) p->at++;
}
static int is_digit(int c) { return c >= '0' && c <= '9'; }
static void skip_digits(Parser *p) {
    while (p->at < p->end && is_digit(*p->at)) p->at++;
}

// ---- Parsing

static Node *literal(Parser *p, const char *word, long n, long type, long v) {
    if (p->end - p->at < n || memcmp(p->at, word, n)) return fail(p, "invalid literal");
    p->at += n;
    return node(p, 0, type, v);
}
// 1 an integer, 0 with a fraction or an exponent, -1 malformed.
static int scan_number(Parser *p) {
    int kind = 1;
    if (peek(p) == '-') p->at++;
    if (peek(p) == '0') p->at++;
    else if (is_digit(peek(p))) skip_digits(p);
    else kind = -1;
    if (kind >= 0 && peek(p) == '.') {
        kind = 0;
        p->at++;
        if (is_digit(peek(p))) skip_digits(p);
        else kind = -1;
    }
    if (kind >= 0 && (peek(p) == 'e' || peek(p) == 'E')) {
        kind = 0;
        p->at++;
        if (peek(p) == '+' || peek(p) == '-') p->at++;
        if (is_digit(peek(p))) skip_digits(p);
        else kind = -1;
    }
    if (kind < 0) fail(p, "invalid number");
    return kind;
}
static int text_int(const char *s, long n, long *v) {
    int minus = n && *s == '-';
    long x = 0;                                // minus the magnitude
    for (long i = minus; i < n; i++)
        if (__builtin_mul_overflow(x, 10, &x) || __builtin_sub_overflow(x, s[i] - '0', &x)) return 0;
    if (!minus && __builtin_sub_overflow(0, x, &x)) return 0;
    *v = x;
    return 1;
}
static Node *number(Parser *p) {
    const char *s = p->at;
    int kind = scan_number(p);
    if (kind < 0) return NULL;
    long n = p->at - s, v;
    if (kind && text_int(s, n, &v)) return node(p, 0, INT, v);
    Node *o = node(p, n + 1, NUMBER, 0);
    memcpy(own(o), s, n);
    own(o)[n] = 0;
    o->text = own(o);
    o->len = n;
    return o;
}
// How many bytes come before the first quote, backslash or control byte.
static long plain(const char *s, long n) {
    const __m128i control = _mm_set1_epi8(31), quote = _mm_set1_epi8('"'), slash = _mm_set1_epi8('\\');
    long i = 0;
    while (i < n) {
        if (n - i < 16 && ((uintptr_t)(s + i) & 4095) > 4080) {
            // (sixteen bytes would go into the next page)
            unsigned char c = s[i];
            if (c < 32 || c == '"' || c == '\\') return i;
            i++;
            continue;
        }
        __m128i b = _mm_loadu_si128((const __m128i *)(s + i));
        __m128i hit = _mm_or_si128(_mm_or_si128(_mm_cmpeq_epi8(_mm_min_epu8(b, control), b), _mm_cmpeq_epi8(b, quote)), _mm_cmpeq_epi8(b, slash));
        int bits = _mm_movemask_epi8(hit);
        if (bits) {
            i += __builtin_ctz(bits);
            return i < n ? i : n;
        }
        i += 16;
    }
    return n;
}
static const char *string_end(const Parser *p) {
    for (const char *s = p->at;; s++) {
        s += plain(s, p->end - s);
        if (s >= p->end) return NULL;
        if (*s == '"') return s;
        if (*s == '\\') s++;
    }
}
static long hex4(Parser *p) {
    long v = 0;
    for (int i = 0; i < 4; i++) {
        int c = peek(p), d;
        if (is_digit(c)) d = c - '0';
        else if ((c | 32) >= 'a' && (c | 32) <= 'f') d = (c | 32) - 'a' + 10;
        else return -1;
        v = v << 4 | d;
        p->at++;
    }
    return v;
}
static long unicode(Parser *p) {
    long c = hex4(p);
    if (c < 0) {
        fail(p, "invalid \\u escape");
        return -1;
    }
    if (c >= 0xd800 && c <= 0xdbff) {
        if (peek(p) == '\\') {
            p->at++;
            if (peek(p) == 'u') {
                p->at++;
                long low = hex4(p);
                if (low >= 0xdc00 && low <= 0xdfff) return ((c - 0xd800) << 10) + (low - 0xdc00) + 0x10000;
            }
        }
        fail(p, "invalid surrogate pair");
        return -1;
    }
    if (c >= 0xdc00 && c <= 0xdfff) {
        fail(p, "invalid surrogate pair");
        return -1;
    }
    return c;
}
static long escape(Parser *p) {
    int c = peek(p);
    p->at++;
    switch (c) {
    case '"': case '\\': case '/': return c;
    case 'b': return '\b';
    case 'f': return '\f';
    case 'n': return '\n';
    case 'r': return '\r';
    case 't': return '\t';
    case 'u': return unicode(p);
    }
    p->at--;
    fail(p, "invalid escape");
    return -1;
}
static char *put_utf8(char *d, long c) {
    if (c < 0x80) *d++ = c;
    else if (c < 0x800) {
        *d++ = 0xc0 | c >> 6;
        *d++ = 0x80 | (c & 63);
    } else if (c < 0x10000) {
        *d++ = 0xe0 | c >> 12;
        *d++ = 0x80 | (c >> 6 & 63);
        *d++ = 0x80 | (c & 63);
    } else {
        *d++ = 0xf0 | c >> 18;
        *d++ = 0x80 | (c >> 12 & 63);
        *d++ = 0x80 | (c >> 6 & 63);
        *d++ = 0x80 | (c & 63);
    }
    return d;
}
static long decode(Parser *p, const char *end, char *buf) {
    char *d = buf;
    for (;;) {
        long n = plain(p->at, end - p->at);
        memcpy(d, p->at, n);
        d += n;
        p->at += n;
        if (p->at >= end) return d - buf;
        if (*p->at != '\\') {
            fail(p, "control character in string");
            return -1;
        }
        p->at++;
        long c = escape(p);
        if (c < 0) return -1;
        d = put_utf8(d, c);
    }
}
static const char *string_start(Parser *p) {
    p->at++;
    const char *end = string_end(p);
    if (!end) {
        p->at = p->end;
        fail(p, "unterminated string");
    }
    return end;
}
static const char *read_key(Parser *p, long *len) {
    const char *end = string_start(p);
    if (!end) return NULL;
    char *buf = arena_alloc(p->arena, end - p->at + 1);
    long n = decode(p, end, buf);
    if (n < 0) return NULL;
    buf[n] = 0;
    p->at++;
    *len = n;
    return buf;
}
static Node *string(Parser *p) {
    const char *end = string_start(p);
    if (!end) return NULL;
    Node *o = node(p, end - p->at + 1, STRING, 0);
    long n = decode(p, end, own(o));
    if (n < 0) return NULL;
    o->text = own(o);
    o->len = n;
    own(o)[n] = 0;
    p->at++;
    return o;
}
// After an item: 1 another follows, 0 it was the last, -1 an error.
static int after_item(Parser *p, char close, const char *why) {
    skip_space(p);
    int c = peek(p);
    if (c == ',' || c == close) {
        p->at++;
        return c == ',';
    }
    fail(p, why);
    return -1;
}
static int enter(Parser *p) {
    if (++p->depth <= 512) return 1;
    fail(p, "nesting too deep");
    return 0;
}
static Node *array(Parser *p) {
    Node *o = NULL;
    p->at++;
    if (enter(p)) {
        long start = p->used;
        int more = 1;
        skip_space(p);
        if (peek(p) == ']') {
            p->at++;
            more = 0;
        }
        while (more > 0) {
            Node *v = value(p);
            if (!v) {
                more = -1;
                break;
            }
            push(p, (long)v);
            more = after_item(p, ']', "expected ',' or ']'");
        }
        if (more == 0) o = close_items(p, start, ARRAY, 1);
        else p->used = start;
    }
    p->depth--;
    return o;
}
static Node *object(Parser *p) {
    Node *o = NULL;
    p->at++;
    if (enter(p)) {
        long start = p->used;
        int more = 1;
        skip_space(p);
        if (peek(p) == '}') {
            p->at++;
            more = 0;
        }
        while (more > 0) {
            more = -1;
            skip_space(p);
            if (peek(p) != '"') {
                fail(p, "expected a string key");
                break;
            }
            long n;
            const char *key = read_key(p, &n);
            if (!key) break;
            skip_space(p);
            if (peek(p) != ':') {
                fail(p, "expected ':'");
                break;
            }
            p->at++;
            Node *v = value(p);
            if (!v) break;
            push(p, (long)key);
            push(p, n);
            push(p, (long)v);
            more = after_item(p, '}', "expected ',' or '}'");
        }
        if (more == 0) o = close_items(p, start, OBJECT, 3);
        else p->used = start;
    }
    p->depth--;
    return o;
}
static Node *value(Parser *p) {
    skip_space(p);
    switch (peek(p)) {
    case '{': return object(p);
    case '[': return array(p);
    case '"': return string(p);
    case 't': return literal(p, "true", 4, BOOL, 1);
    case 'f': return literal(p, "false", 5, BOOL, 0);
    case 'n': return literal(p, "null", 4, NUL, 0);
    case '-':
    case '0': case '1': case '2': case '3': case '4':
    case '5': case '6': case '7': case '8': case '9': return number(p);
    case -1: return fail(p, "unexpected end of input");
    }
    return fail(p, "unexpected character");
}
// The root (an array or an object, which this program's document is).
static Node *parse(const char *s, long n) {
    long size = n * 4 + 256;
    Arena *a = arena_new(size < 1048576 ? size : 1048576);
    Parser *p = need(malloc(sizeof *p));
    memset(p, 0, offsetof(Parser, first));
    p->start = p->at = s;
    p->end = s + n;
    p->arena = a;
    p->stack = p->first;
    p->room = 64;
    Node *o = value(p);
    if (o) {
        skip_space(p);
        if (p->at < p->end) o = fail(p, "unexpected data after the value");
    }
    if (p->error) {
        fprintf(stderr, "json: %s at %ld\n", p->error, (long)(p->error_at - p->start));
        exit(1);
    }
    o->type |= 512;
    if (p->stack != p->first) free(p->stack);
    free(p);
    return o;
}

// Nodes in an arena go with it; the walk is for those that were added from
// the heap.
static void node_free(Node *n) {
    if (!n) return;
    switch (n->type & 255) {
    case ARRAY:
        for (long i = 0; i < n->len; i++) node_free(n->items[i]);
        n->len = 0;
        break;
    case OBJECT:
        for (long i = 0; i < n->len; i++) node_free(n->members[i].value);
        n->len = 0;
        break;
    }
    if (n->type & 512) arena_free(n->arena);
}

// ---- Writing

static void emit_string(Buf *b, const char *s, long n) {
    long k = plain(s, n);
    if (k == n) {
        buf_reserve(b, n + 2);
        buf_char(b, '"');
        buf_add(b, s, n);
        buf_char(b, '"');
        return;
    }
    buf_char(b, '"');
    for (;;) {
        buf_add(b, s, k);
        s += k;
        n -= k;
        if (n == 0) break;
        unsigned char c = *s;
        switch (c) {
        case '"': buf_add(b, "\\\"", 2); break;
        case '\\': buf_add(b, "\\\\", 2); break;
        case '\n': buf_add(b, "\\n", 2); break;
        case '\r': buf_add(b, "\\r", 2); break;
        case '\t': buf_add(b, "\\t", 2); break;
        case '\b': buf_add(b, "\\b", 2); break;
        case '\f': buf_add(b, "\\f", 2); break;
        default:
            buf_add(b, "\\u00", 4);
            buf_char(b, "0123456789abcdef"[c >> 4]);
            buf_char(b, "0123456789abcdef"[c & 15]);
        }
        s++;
        n--;
        k = plain(s, n);
    }
    buf_char(b, '"');
}
static void emit(Buf *b, const Node *n) {
    switch (n->type & 255) {
    case BOOL:
        if (n->value) buf_add(b, "true", 4);
        else buf_add(b, "false", 5);
        break;
    case INT: buf_int(b, n->value); break;
    case NUMBER: buf_add(b, n->text, n->len); break;
    case STRING: emit_string(b, n->text, n->len); break;
    case ARRAY:
        buf_char(b, '[');
        for (long i = 0; i < n->len; i++) {
            if (i) buf_char(b, ',');
            emit(b, n->items[i]);
        }
        buf_char(b, ']');
        break;
    case OBJECT:
        buf_char(b, '{');
        for (long i = 0; i < n->len; i++) {
            const Member *m = n->members + i;
            if (i) buf_char(b, ',');
            emit_string(b, m->key, m->key_len);
            buf_char(b, ':');
            emit(b, m->value);
        }
        buf_char(b, '}');
        break;
    default: buf_add(b, "null", 4);
    }
}

int main(void) {
    static const char text[] = "{\"name\": \"widget\", \"tags\": [\"a\", \"bb\", \"ccc\"], \"size\": 12345, \"ok\": true, "
                               "\"nested\": {\"x\": -7, \"y\": [1, 2, 3, 4, 5]}}";
    long sum = 0;
    for (long i = 100000; i > 0; i--) {
        Node *doc = parse(text, sizeof text - 1);
        Buf *b = buf_new(64);
        emit(b, doc);
        sum += b->len;
        buf_free(b);
        node_free(doc);
    }
    printf("%ld\n", sum);
}
