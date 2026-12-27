# --emit-header in l2s: a library's words as C functions with the types of
# their effects' kinds.  The header; C and C++ programs that include it and
# link the library (each --artifact, several levels, the run-time checks):
# integers, doubles, more arguments than registers, strings, structs, enums,
# results by pointer; C called from L2 that calls L2 again; threads, those
# older than the library too; an L2 program and another L2 library as the
# caller; names C has, effects that are wrong, the options.
#
# A C compiler (cc) is needed; g++ for the C++ program, nm for the names.
#
#   selfhost/l2s tools/l2tests/test_emit_header.sl -o build/l2tests/test_emit_header
#   build/l2tests/test_emit_header

import ./tools_support.sl

const GEO "import stdlib.sl
import float.sl
import enum.sl
import threads.sl
import arr.sl

struct Point field x i64 field y i64 end
cstruct Pair cfield a short cfield b float end
cstruct Node
    cfield id int
    cfield name char 5
    cfield next struct Node *
    cfield at struct Pair 2
    cfield w double
end
cunion Any cfield i int cfield n struct Node end
enum Color red green 5 blue end
bits Perm read write end
variant Shape case circle r:int case dot end
kind Fd int
kind Meters float
struct Mixed
    field tag u8
    field w f32
    field raw 3
    field size u64
    field to ptr
    field at Point
    field next Mixed*
    field fd Fd
    field tags u16 3
    field pair Point 2
    field shape Shape
end

#area [*, w:float | h:float] -> [* | a:float]
word area f* end

#greet [*, name:str | n:int] -> [*]
word greet for 2dup puts end 2drop end

#Point.len2 [* | p:Point] -> [* | n:int]
word Point.len2 let p in p Point.x@ dup * p Point.y@ dup * + end end

#divmod [*, a:int | b:int] -> [*, q:int | r:int]
word divmod 2dup / -rot % end

#swap-it [*, a:float | b:int] -> [*, b | a]
word swap-it swap end

#many [*, a:int, b:float, c:int, d:float, e:int, f:float, g:int, h:float, i:int, j:float, k:int, l:float, m:int, n:float, o:int, p:float, q:float, r:float, s:flag | t:byte] -> [*, ints:int | floats:float]
# The integers' digits base 3 and the floats' base 2.
word many
    let a b c d e f g h i j k l m n o p q r s t in
        a 3 * c + 3 * e + 3 * g + 3 * i + 3 * k + 3 * m + 3 * o + 3 * s + 3 * t +
        b 2.0 f* d f+ 2.0 f* f f+ 2.0 f* h f+ 2.0 f* j f+ 2.0 f* l f+ 2.0 f* n f+ 2.0 f* p f+ 2.0 f* q f+ 2.0 f* r f+
    end
end

#half [* | b:byte] -> [*, odd:flag | half:byte]
word half dup 1 band swap 2 / end

#even? [* | n:int] -> [* | even:flag]
word even? 2 % 0 == if 256 else 0 end end

#next-color [* | c:Color] -> [* | c:Color]
word next-color Color.red == if Color.green else Color.blue end as Color end

#may [* | p:Perm] -> [* | p:Perm]
word may end

#fd [* | n:int] -> [* | fd:Fd]
word fd 1 + as Fd end

#far [* | m:Meters] -> [* | m:Meters]
word far as float 2.0 f* as Meters end

#circle [* | r:int] -> [* | s:Shape]
word circle Shape.circle end

#radius [* | s:Shape] -> [* | r:int]
word radius Shape.circle.r@ end

#name-of [* | c:Color] -> [* | s:str]
word name-of Color.name end

#mixed-size [* | m:Mixed] -> [* | n:int]
word mixed-size Mixed.size@ end

#node-id [* | u:Any] -> [* | n:Node]
word node-id Any.n.offset + as Node end

# No effect comment: from its code.
word incr 1 + end
word nothing end

#any-many [* ...] -> [* | n]
word any-many 0 end

#apply [*, x | f] -> [* | y]
word apply qcall end

word __mine 3 end

extern int64_t call_back(int64_t n, int64_t deep)

#down [*, n:int | deep:int] -> [* | sum:int]
# Itself through C, its own cells under the call.
word down
    let n deep in
        n 0 == if deep ret end
        n 1000 * n 1 - deep 1 + call_back +
    end
end

inline word twice 2 * end

global hits
#bump [* | n:int] -> [*]
word bump for hits 1 atomic_add drop end end

#hits-now [*] -> [* | n:int]
word hits-now hits @ end

#list-sum [* | n:int] -> [* | sum:int]
# A list literal and the heap, which each thread has its state for.
word list-sum
    let n in
        [ n 1 + 2 + n ]
        let l in l 8 + @ l 16 + @ + l arr_free 16 halloc hfree end
    end
end

word main 0 end
"

# The declarations of GEO's header.
const GEO_H "typedef struct Point Point;
typedef struct Pair Pair;
typedef struct Node Node;
typedef union Any Any;
typedef struct Shape Shape;
typedef struct Mixed Mixed;
typedef int64_t Fd;
typedef int64_t Color;
enum {
    Color_red = 0,
    Color_green = 5,
    Color_blue = 6,
    Color_count = 3
};
typedef int64_t Perm;
enum {
    Perm_read = 1,
    Perm_write = 2,
    Perm_all = 3,
    Perm_count = 2
};
typedef double Meters;

struct Point {
    int64_t x;
    int64_t y;
};

struct Pair {
    int16_t a;
    float b;
};

struct Node {
    int32_t id;
    char name[5];
    Node *next;
    Pair at[2];
    double w;
};

union Any {
    int32_t i;
    Node n;
};

struct Mixed {
    uint8_t tag;
    float w;
    unsigned char raw[3];
    uint64_t size;
    void *to;
    Point at;
    Mixed *next;
    Fd fd;
    uint16_t tags[3];
    Point pair[2];
    Shape *shape;
} __attribute__((packed));

double area(double w, double h);
void greet(const char *name, size_t name_len, int64_t n);
int64_t Point_len2(Point *p);
int64_t divmod(int64_t a, int64_t b, int64_t *q);
double swap_it(double a, int64_t b, int64_t *b_);
double many(int64_t a, double b, int64_t c, double d, int64_t e, double f, int64_t g, double h, int64_t i, double j, int64_t k, double l, int64_t m, double n, int64_t o, double p, double q, double r, int s, uint8_t t, int64_t *ints);
uint8_t half(uint8_t b, int *odd);
int even_(int64_t n);
Color next_color(Color c);
Perm may(Perm p);
Fd fd(int64_t n);
Meters far(Meters m);
Shape *circle(int64_t r);
int64_t radius(Shape *s);
void name_of(Color c, const char **s, size_t *s_len);
int64_t mixed_size(Mixed *m);
Node *node_id(Any *u);
int64_t incr(int64_t x1);
void nothing(void);
int64_t apply(int64_t x, int64_t f);
int64_t down(int64_t n, int64_t deep);
int64_t twice(int64_t x1);
void bump(int64_t n);
int64_t hits_now(void);
int64_t list_sum(int64_t n);

/* any-many: it takes or leaves a number of cells that varies */
/* main: a program's start */
"

const DRIVER "#include \"libgeo.h\"
#include <pthread.h>
#include <stdio.h>
#include <string.h>

int64_t call_back(int64_t n, int64_t deep) { return down(n, deep); }

static int fails;
#define CHECK(e) do { if (!(e)) { printf(\"failed: %s\\n\", #e); fails++; } } while (0)

static void *worker(void *arg) {
    int64_t k = (int64_t)(intptr_t)arg;
    for (int64_t i = 0; i < 2000; i++) {
        if (area((double)k, (double)i) != (double)(k * i)) fails++;
        if (list_sum(k + i) != 2 * (k + i) + 3) fails++;
        if (down(5, k) != 15000 + k + 5) fails++;
        bump(3);
    }
    return NULL;
}

int main(void) {
    CHECK(area(2.5, 4.0) == 10.0);
    greet(\"hello\", 5, 2);
    Point p = { 3, 4 };
    CHECK(Point_len2(&p) == 25);
    int64_t q;
    CHECK(divmod(17, 5, &q) == 2);
    CHECK(q == 3);
    CHECK(divmod(-17, 5, NULL) == -2);
    int64_t b;
    CHECK(swap_it(1.5, -7, &b) == 1.5);
    CHECK(b == -7);
    int64_t ints;
    CHECK(many(1, 1.0, 0, 0.0, 2, 1.0, 0, 1.0, 1, 0.0, 0, 0.0, 2, 1.0, -1, 0.0, 1.0, 1.0, -1, 255, &ints) == 715);
    CHECK(ints == 24597);
    int odd;
    CHECK(half(255, &odd) == 127);
    CHECK(odd == 1);
    CHECK(even_(4) == 1 && even_(3) == 0);
    CHECK(next_color(Color_red) == Color_green && next_color(Color_green) == Color_blue);
    CHECK(may(Perm_read | Perm_write) == Perm_all);
    CHECK(fd(4) == 5);
    CHECK(far(1.25) == 2.5);
    Shape *s = circle(9);
    CHECK(radius(s) == 9);
    const char *name;
    size_t len;
    name_of(Color_blue, &name, &len);
    CHECK(len == 4 && memcmp(name, \"blue\", 4) == 0);
    Mixed m;
    memset(&m, 0, sizeof m);
    m.size = 77;
    CHECK(sizeof m == 1 + 4 + 3 + 8 + 8 + 16 + 8 + 8 + 6 + 32 + 8);
    m.next = &m;
    m.at = p;
    Point at = m.next->at;
    CHECK(Point_len2(&at) == 25);
    CHECK(mixed_size(&m) == 77);
    Any u;
    CHECK(sizeof u == 48);
    CHECK(node_id(&u) == &u.n);
    CHECK(incr(41) == 42);
    nothing();
    CHECK(twice(21) == 42);
    CHECK(down(100, 0) == 100 * 101 / 2 * 1000 + 100);
    pthread_t t[8];
    for (int round = 0; round < 3; round++) {
        for (int i = 0; i < 8; i++) pthread_create(&t[i], NULL, worker, (void *)(intptr_t)i);
        for (int i = 0; i < 8; i++) pthread_join(t[i], NULL);
    }
    CHECK(hits_now() == 3 * 8 * 2000 * 3);
    if (!fails) printf(\"typed functions ok\\n\");
    return fails != 0;
}
"

# Threads that are older than the library, and many one after the other.
const LATE "#include <dlfcn.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
/* threads older than the library; the first caller ends before others */
static double (*area)(double, double);
static int64_t (*list_sum)(int64_t);
static pthread_barrier_t b;
static int bad;
static void *old(void *a) {
    pthread_barrier_wait(&b);
    for (int i = 0; i < 200; i++) if (area(i, 2) != 2 * i || list_sum(i) != 2 * i + 3) bad++;
    return a;
}
int main(int c, char **v) {
    (void)c;
    pthread_t t[4];
    pthread_barrier_init(&b, 0, 5);
    for (int i = 0; i < 4; i++) pthread_create(&t[i], 0, old, 0);
    void *h = dlopen(v[1], RTLD_NOW);
    if (!h) { puts(dlerror()); return 2; }
    *(void **)&area = dlsym(h, \"area\");
    *(void **)&list_sum = dlsym(h, \"list_sum\");
    pthread_barrier_wait(&b);
    for (int i = 0; i < 4; i++) pthread_join(t[i], 0);
    pthread_barrier_init(&b, 0, 1);
    for (int i = 0; i < 50; i++) { pthread_create(&t[0], 0, old, 0); pthread_join(t[0], 0); }
    printf(\"late %s\\n\", bad ? \"bad\" : \"ok\");
    return bad != 0;
}
"

# A library that calls GEO's, and an L2 program that calls both, from its own
# threads and through a callback.
const OTHER "import stdlib.sl
import float.sl
extern double area(double w, double h)
extern int64_t down(int64_t n, int64_t deep)
#volume [*, w:float, h:float | d:float] -> [* | v:float]
word volume -rot area f* end
#other-down [*, n:int | deep:int] -> [* | s:int]
word other-down down 1 + end
"

const HOST "import stdlib.sl
import float.sl
import threads.sl
import arr.sl
extern double area(double w, double h)
extern double volume(double w, double h, double d)
extern int64_t other_down(int64_t n, int64_t deep)
extern int64_t list_sum(int64_t n)
#call_back [*, n | d] -> [* | r]
word call_back other_down end
callback int64_t call_back(int64_t n, int64_t d)
extern void set_back(void* f)
word work
    let k in
        [ k 1 ]
        let l in
            1000 for k r@ + list_sum k r@ + 2 * 3 + != if \"bad\" puts end end
            l 8 + @ l arr_free
        end
        k 5 other_down +
    end
end
word main
    2.0 3.0 area fputln
    2.0 3.0 4.0 volume fputln
    call_back.cb set_back
    3 0 other_down putiln
    4 for &work r@ thread_spawn end 4 for thread_join putiln end
    2.0 3.0 area fputln
    0
end
"

const BACK "#include <stdint.h>
static int64_t (*f)(int64_t, int64_t);
void set_back(void *p) { f = p; }
int64_t call_back(int64_t n, int64_t deep) { return f(n, deep); }
"

#lib [*, name, name_len, out, out_len, args | args_len] -> [*]
# NAME.sl of the scratch directory compiled to OUT there with --c-abi and the
# arguments.
word lib
    let n nn o on a an in
        scratch l2s-in n nn ".sl" str_cat cmd_arg "-o" cmd_arg o on cmd_arg "--c-abi" cmd_arg a an args
        "--no-cache" cmd_arg "--temp-dir" cmd_arg "tmp" cmd_arg run
    end
end

#built [*, name, name_len, out, out_len, args | args_len] -> [*]
# lib, without a warning.
word built lib err "" assert-str= code 0 assert= end

#cc-ok [*, args | args_len] -> [*]
# cc with the arguments, in the scratch directory, without a warning.
word cc-ok
    "cc" have? not if "no C compiler (cc)" fail-test end
    "cc" cmd_new -rot args scratch cmd_cwd run
    code 0 != if "cc failed:\n" report str_cat fail-test end
    err "" assert-str=
end

#says [*, program, program_len, args, args_len, text | text_len] -> [*]
# The program of the scratch directory, which finds its libraries there,
# prints the text and exits with 0.
word says
    let p pn a an t tn in
        p pn scratch-path cmd_new a an args "LD_LIBRARY_PATH" scratch cmd_env scratch cmd_cwd run
        report t tn assert-contains
        code 0 assert=
    end
end

test "the header: the kinds as C types, structs, enums, what is left out"
    "geo.sl" GEO write-scratch 2drop
    "geo" "libgeo.so" "--artifact shared --emit-header" built
    "libgeo.h" read-scratch GEO_H assert-contains
    "libgeo.h" read-scratch "#ifndef L2_WRAPPERS_GEO_H\n" assert-contains
    # (the C functions alone, not the words' own names nor the stdlib's)
    "nm" have? if
        "nm" cmd_new "-D --defined-only libgeo.so" args scratch cmd_cwd run
        out " T area\n" assert-contains
        out " w_" assert-not-contains
        out " T l2_" assert-not-contains
        out "l2_tls_on" assert-not-contains
    end
end

test-each "C calls the words"
    ( "--artifact shared" "so" )
    ( "--artifact static" "a" )
    ( "--artifact obj" "o" )
    ( "--artifact shared -O3" "so" )
    ( "--artifact static -O0" "a" )
    ( "--artifact shared --debug" "so" )
    ( "--artifact static --backend nasm" "a" )
    ( "--artifact shared --check-dstack --check-rstack --check-overflow" "so" )
    let f fn x xn in
        "geo.sl" GEO write-scratch 2drop
        "driver.c" DRIVER write-scratch 2drop
        "libgeo." x xn str_cat
        let o on in
            "geo" o on f fn " --emit-header" str_cat built
            "-Wall -Wextra -pedantic -std=c11 driver.c " o on str_cat " -lpthread -o driver" str_cat cc-ok
        end
        "driver" "" "hello\nhello\ntyped functions ok\n" says
    end
end

test "an array of open length is C's flexible array member"
    "open.sl" "import stdlib.sl
struct Row field a i32 field b i32 end
struct Msg field n i64 field rows Row ... end
struct Pack field n u8 field v i64 ... end
#msg_sum [* | m:Msg] -> [* | n:int]
word msg_sum let m:Msg in 0 m.n@ for i in i m.rows[] Row.a@ + end end end
#pack_at [*, p:Pack | i:int] -> [* | n:int]
word pack_at let p:Pack i in i p.v@[] end end
" write-scratch 2drop
    "driver.c" "#include <stdio.h>
#include <stdlib.h>
#include \"libopen.h\"
int main(void) {
    Msg *m = malloc(sizeof *m + 3 * sizeof m->rows[0]);
    Pack *p = malloc(sizeof *p + 2 * sizeof p->v[0]);
    m->n = 3;
    for (int i = 0; i < 3; i++) m->rows[i].a = 10 + i;
    p->v[1] = -7;
    printf(\"%zu %zu %ld %ld\\n\", sizeof *m, sizeof *p, (long)msg_sum(m), (long)pack_at(p, 1));
    return 0;
}
" write-scratch 2drop
    "open" "libopen.so" "--artifact shared --emit-header" built
    "-Wall -Wextra -pedantic -std=c11 driver.c libopen.so -o driver" cc-ok
    "driver" "" "8 1 33 -7\n" says
end

test "C++ includes the header"
    "g++" have? not if "no g++" skip-test end
    "geo.sl" GEO write-scratch 2drop
    "driver.cpp" "#include <cstdint>\nextern \"C\" int64_t call_back(int64_t n, int64_t deep);\n" DRIVER str_cat write-scratch 2drop
    "geo" "libgeo.a" "--artifact static --emit-header" built
    "g++" cmd_new "-Wall -Wextra driver.cpp libgeo.a -lpthread -o driver" args scratch cmd_cwd run
    report code 0 assert= 2drop
    "driver" "" "typed functions ok\n" says
end

const CALLS "import stdlib.sl
extern int (*visit)(const char *name, size_t len, void *user)
extern double (*mix)(double a, int b, float c)
extern long (*sum8)(long a, long b, long c, long d, long e, long f, long g, long h)

#each-word [*, text:str, visit:ptr | user:ptr] -> [* | sum:int]
word each-word
    0 0 let text:str v user from sum in
        text.len 1 + for i in
            i text.len == if 1 else text.ptr i + u8@ 32 == end if
                text.ptr from + i from - user v visit sum + sum!
                i 1 + from!
            end
        end
        sum
    end
end

#blend [*, x:float, n:int | f:ptr] -> [* | y:float]
word blend let x:float n f in x n 0.5 f mix end end

#eight [* | f:ptr] -> [* | n:int]
word eight let f in 1 2 3 4 5 6 7 8 f sum8 end end

"

const CALLER "#include <stdio.h>
#include \"libcalls.h\"
static int seen(const char *name, size_t len, void *user)
{
    long *n = user;
    printf(\"%ld:%.*s \", ++*n, (int)len, name);
    /* the library again, from inside its call */
    return (int)len + (*n == 1 ? (int)each_word(\"x yz\", 4, (void *)seen, user) : 0);
}
static double mixed(double a, int b, float c) { return a * b + c; }
static long eights(long a, long b, long c, long d, long e, long f, long g, long h)
{
    return a + 2*b + 3*c + 4*d + 5*e + 6*f + 7*g + 8*h;
}
int main(void)
{
    long n = 0;
    int sum = (int)each_word(\"one three\", 9, (void *)seen, &n);
    printf(\"%d %g %d\\n\", sum, blend(1.5, -3, (void *)mixed), (int)eight((void *)eights));
    return 0;
}
"

test-each "a C program's functions, called by their addresses"
    ( "--artifact shared" "so" )
    ( "--artifact static" "a" )
    ( "--artifact shared -O3" "so" )
    ( "--artifact static -O0" "a" )
    ( "--artifact static --backend nasm" "a" )
    let f fn x xn in
        "calls.sl" CALLS write-scratch 2drop
        "caller.c" CALLER write-scratch 2drop
        "libcalls." x xn str_cat
        let o on in
            "calls" o on f fn " --emit-header" str_cat built
            "-Wall -Wextra caller.c " o on str_cat " -lpthread -o caller" str_cat cc-ok
        end
        "caller" "" "1:one 2:x 3:yz 4:three 11 -4 204\n" says
        # (the words' names are no symbols)
        "nm" have? if
            "nm" cmd_new "libcalls." x xn str_cat args scratch cmd_cwd run
            out " U visit" assert-not-contains
            out " U mix" assert-not-contains
        end
    end
end

test "threads older than the library; without rdgsbase"
    "geo.sl" GEO write-scratch 2drop
    "late.c" LATE write-scratch 2drop
    "back.c" BACK write-scratch 2drop
    "-shared -fPIC back.c -o libback.so" cc-ok
    "geo" "libgeo.so" "--artifact shared --emit-header -L . -l back" built
    "late.c -lpthread -ldl -o late" cc-ok
    "late" "./libgeo.so" "late ok\n" says
    # (a library that cannot see that the kernel allows it asks the kernel
    # for the thread's GS base)
    "libslow.so" "libgeo.so" read-scratch "/proc/self/auxv" "/proc/self/nope" replace write-scratch 2drop
    "late" "./libslow.so" "late ok\n" says
end

test-each "an L2 program and another L2 library call the words"
    ( "" ) ( "-O3" ) ( "--debug" )
    let f fn in
        "geo.sl" GEO write-scratch 2drop
        "other.sl" OTHER write-scratch 2drop
        "host.sl" HOST write-scratch 2drop
        "back.c" BACK write-scratch 2drop
        "-shared -fPIC back.c -o libback.so" cc-ok
        "geo" "libgeo.so" "--artifact shared --emit-header -L . -l back" built
        "other" "libother.so" "--artifact shared --emit-header -L . -l geo" built
        scratch l2s-in "host.sl" cmd_arg "-o" cmd_arg "host" cmd_arg f fn args
        "--no-cache -L . -l geo -l other -l back" args run
        err "" assert-str= code 0 assert=
        "host" "" "6.000000\n24.000000\n6007\n1009\n3012\n6015\n10018\n6.000000\n" says
    end
end

#header-of [*, source, source_len, args | args_len] -> [*]
# The source as n.sl, compiled to n.o with --emit-header and the arguments.
word header-of
    let s sn a an in
        "n.sl" "import stdlib.sl\n" s sn str_cat write-scratch 2drop
        "n" "n.o" "--artifact obj --emit-header " a an str_cat lib
    end
end

test "names: made C's, two words with one, those the assembler knows"
    "word my-w 7 end\nword my_w 8 end\nword 2nd 9 end\nword add + end\nword rax 1 end\nword mov 2 end\n" "" header-of
    err "" assert-str= code 0 assert=
    "n.h" read-scratch "
int64_t my_w__6d792d77(void);
int64_t my_w__6d795f77(void);
int64_t _2nd(void);
int64_t add(int64_t x1, int64_t x2);
int64_t rax(void);
int64_t mov(void);
" assert-contains
end

test-each "names C has already"
    ( "word qsort 1 end" "'qsort' is C's" "'qsort'" )
    ( "word class 1 end" "'class' is C's" "'class'" )
    ( "word dstack_top 1 end" "'dstack_top' is the assembly's" "'dstack_top'" )
    ( "struct FILE field a 8 end\n#f [* | f:FILE] -> [* | n:int]\nword f FILE.a@ end" "'FILE' is C's" "'FILE'" )
    ( "extern int helper(int)\nword h-elper 1 end\nword use 1 helper end" "" "helper" )
    let s sn m mn n nn in
        s sn "" header-of
        mn if
            err "error[c-header-name]: " m mn str_cat ": rename it, or give --emit-header-prefix P" str_cat assert-contains
            code 1 assert=
        else
            err "" assert-str= code 0 assert=
        end
        s sn "--emit-header-prefix geo_" header-of
        err "" assert-str= code 0 assert=
        "n.h" read-scratch "geo_" assert-contains
    end
end

test "--emit-header-prefix is on every name"
    "import enum.sl\nenum Color red green end\nstruct P field a 8 end\nkind Fd int\n#f [*, c:Color, p:P | d:Fd] -> [*]\nword f 2drop drop end\n"
    "--emit-header-prefix=x_" header-of
    err "" assert-str= code 0 assert=
    "n.h" read-scratch "typedef struct x_P x_P;
typedef int64_t x_Fd;
typedef int64_t x_Color;
enum {
    x_Color_red = 0,
    x_Color_green = 1,
    x_Color_count = 2
};

struct x_P {
    int64_t a;
};

void x_f(x_Color c, x_P *p, x_Fd d);
" assert-contains
end

test "an effect comment that is wrong is an error"
    "#two [* | n] -> [* | m]\nword two dup end\n" "" header-of
    err "error[c-header-effect]: 'two' takes 1 and leaves 2 (cells), its effect comment says 1 and 1" assert-contains
    code 1 assert=
    "#wide [* | n:int] -> [* | m:float]\nword wide 3 + end\n" "" header-of
    err "error[c-header-effect]: 'wide' leaves an int for its output m:float" assert-contains
    code 1 assert=
end

test "FILE, and beside the assembly"
    "word one 1 end\n" "" header-of
    "n" "n.o" "--artifact obj --emit-header=other.h" lib
    code 0 assert=
    "other.h" read-scratch "int64_t one(void);" assert-contains
    "n" "n.asm" "--artifact obj --emit-asm --emit-header=asm.h" lib
    code 0 assert=
    "asm.h" read-scratch "int64_t one(void);" assert-contains
    "n.asm" read-scratch "global one:function" assert-contains
end

test-each "options"
    ( "--artifact shared --emit-header" "--emit-header needs --c-abi" )
    ( "--artifact shared --c-abi --emit-header-prefix q" "--emit-header-prefix needs --emit-header" )
    ( "--artifact shared --c-abi --emit-header --emit-header-prefix 9q" "--emit-header-prefix takes the start of a C name" )
    ( "--artifact module --c-abi --emit-header" "--emit-header cannot be used with --artifact module" )
    ( "--artifact shared --c-abi --emit-header --extern-runtime" "--emit-header cannot be used with --extern-runtime" )
    let a an m mn in
        "n.sl" "word one 1 end\n" write-scratch 2drop
        scratch l2s-in "n.sl" cmd_arg a an args run
        err m mn assert-contains
        code 2 assert=
    end
end
