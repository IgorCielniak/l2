# Embedding L2: libl2 from C and Python

`libl2` is an L2 compiler as a library: a program in C, Python or L2 itself can
compile and run L2 source while it runs. Two compilers build it with the same C
API: the self-hosted compiler (`selfhost/libl2s.sl`, l2s as a library: the
default, [below](#l2ss-library-libl2s)) and the C compiler of `main.c`
(`L2_LIB_FROM=main.c`). This tutorial shows the C API of
[libs/l2.h](../../libs/l2.h), the Python bindings in
[libs/l2.py](../../libs/l2.py), and eval from an L2 program.

## Building and linking

```bash
bash tools/build_l2_lib.sh      # build/libl2.so, build/libl2.a (and build/l2c)
L2_LIB_FROM=main.c bash tools/build_l2_lib.sh   # the same, libl2 main.c's
```

Both libraries are built either way, l2s's as `build/libl2s.*` and main.c's as
`build/libl2c.*`; `build/libl2.*` is a copy of the chosen one (`make` and
`make L2_LIB_FROM=main.c` do the same).

A C host includes `libs/l2.h` and links `build/libl2.so`:

```bash
cc -O2 host.c -I. -Lbuild -ll2 -Wl,-rpath,build -o host
```

`make install` puts `libl2.so`, `libl2.a`, `l2.h` and a `libl2.pc` for
`pkg-config` under `PREFIX` (default `/usr/local`), with the stdlib, which the
installed library finds by itself:

```bash
cc -O2 host.c $(pkg-config --cflags --libs libl2) -o host
```

`libl2.a` is for L2 programs (below): it expects the runtime an L2 program
brings, so a C program links the shared library.

## Evaluating source from C

`l2_eval_ex` compiles and runs a piece of L2 source and gives back the integer it
leaves on top of the stack (0 when it leaves nothing):

```c
#include "libs/l2.h"
#include <stdio.h>

int main(void) {
    int64_t result = 0;
    if (l2_eval_ex("5 2 *", 5, &result) == L2_EVAL_STATUS_OK)
        printf("5 * 2 = %lld\n", (long long)result);   // 5 * 2 = 10
    return 0;
}
```

- The source is run as it is, like the body of a word: `"5 2 *"` computes 10.
  Definitions are compiled and kept, but not called: `word main 5 2 * end` defines
  `main` and the result is 0.
- The stack and arithmetic words need no import; `puts`, `alloc` and the rest of the
  stdlib need `import stdlib.sl` in the source. Output goes to the process's stdout.
- A failing eval (an unknown word, a compile error, a failure while it runs) prints
  its diagnostic on stderr, in the compilers' format, and returns
  `L2_EVAL_STATUS_ERROR`. It does not end the process.
- `l2_eval(src, len)` and `l2_eval_cstr(src)` are the older API: they return an
  `int` (so large results are cut) and -1 on failure, which `l2_eval_last_failed()`
  tells apart from a result of -1.
- These functions share one context: what one eval defines, the next can use.

## Contexts

An `l2_ctx` is a context of its own, with its own definitions:

```c
#include "libs/l2.h"
#include <stdio.h>
#include <string.h>

static int64_t run(l2_ctx *ctx, const char *src) {
    int64_t out = 0;
    if (l2_ctx_eval(ctx, src, (long)strlen(src), &out) != L2_EVAL_STATUS_OK)
        fprintf(stderr, "eval failed: %s\n", src);
    return out;
}

int main(void) {
    l2_ctx *a = l2_ctx_new();
    l2_ctx *b = l2_ctx_new();
    run(a, "import stdlib.sl\nword scale 10 * end");
    run(b, "import stdlib.sl\nword scale 100 * end");
    printf("a: %lld\n", (long long)run(a, "4 scale"));   // a: 40
    printf("b: %lld\n", (long long)run(b, "4 scale"));   // b: 400
    l2_ctx_free(a);
    l2_ctx_free(b);
    return 0;
}
```

The `l2_ctx` functions take one lock, so threads may use contexts at any time;
their evals run one at a time. The other functions of `l2.h` take no lock: call
them from one thread, or hold a lock of your own around them.

```c
#include "libs/l2.h"
#include <pthread.h>
#include <stdio.h>
#include <string.h>

static void *worker(void *arg) {
    long id = (long)arg;
    char src[64];
    int64_t out = 0;
    l2_ctx *ctx = l2_ctx_new();
    snprintf(src, sizeof src, "word id %ld end", id);
    l2_ctx_eval(ctx, src, (long)strlen(src), &out);
    l2_ctx_eval(ctx, "id 100 *", 8, &out);
    l2_ctx_free(ctx);
    return (void *)(long)out;
}

int main(void) {
    pthread_t threads[4];
    for (long i = 0; i < 4; i++)
        pthread_create(&threads[i], NULL, worker, (void *)(i + 1));
    for (int i = 0; i < 4; i++) {
        void *result;
        pthread_join(threads[i], &result);
        printf("thread %d: %ld\n", i, (long)result);   // 100, 200, 300, 400
    }
    return 0;
}
```

(build it with `-lpthread`.)

## The sandbox

`l2_ctx_set_sandbox(ctx, 1)` makes a context refuse, in code outside the stdlib,
`:asm` definitions, `extern`, `cimport`, calls of C functions, `syscall`, `call`
and `jmp`; such an eval fails with `eval-sandboxed`:

```text
[error] [eval-sandboxed] 'syscall' is not allowed in a sandboxed eval
```

The stdlib's words still work (`puts` writes to stdout). The sandbox keeps eval'd
code from reaching the system directly; it does not make memory access safe: `!`
can still write anywhere in the process.

## From Python

[libs/l2.py](../../libs/l2.py) wraps the contexts with `ctypes`:

```python
import sys
sys.path.insert(0, "libs")         # run from the checkout's root
import l2

with l2.Context() as ctx:          # definitions stay between evals
    ctx.eval("import stdlib.sl\nword sq dup * end")
    print(ctx.eval("7 sq"), flush=True)   # 49
    ctx.eval('"printed by L2" puts')
    try:
        ctx.eval("nosuchword")
    except l2.L2Error:             # the diagnostic went to stderr
        print("failed")

sandboxed = l2.Context(sandbox=True)
try:
    sandboxed.eval("60 syscall")
except l2.L2Error:
    print("refused")

print(l2.eval("40 2 +"))           # a shared default context: 42
```

```text
49
printed by L2
failed
refused
42
```

- `Context(sandbox=False, library=None)` makes a context; `eval(source)` returns the
  integer left on top (0 for none) or raises `L2Error`; `close()` frees it, as does
  leaving a `with` block.
- The module-level `l2.eval` uses one shared context.
- The library is the `library` argument, else `$L2_LIB`, else the checkout's
  `build/libl2.so`, else an installed `libl2`.
- L2's output words write to the file descriptor at once, and after each eval the
  bindings flush C's stdio buffers (for code that called `printf`). Python buffers
  its own `print`s when stdout is not a terminal, so flush them (`flush=True`) before
  an eval that prints, to keep the order.

## Eval from an L2 program

An L2 program can link `libl2.a` and compile code while it runs. `eval_env` runs
source on the program's own data stack: it takes the source and the stack pointer
(`get_stack_top`), and the cells the source leaves are the program's.
`eval_file` evaluates a file the same way, and `l2_eval_last_failed` tells
whether the last eval failed:

```l2
import stdlib.sl

extern eval_env 3 0
extern eval_file 2 0
extern l2_eval_last_failed 0 1

word main
  10 "dup *" get_stack_top eval_env   # runs `dup *` on the 10
  puti cr                             # 100
  "nosuchword" get_stack_top eval_env
  l2_eval_last_failed puti cr         # 1, after the diagnostic on stderr
  0
end
```

```bash
python3 main.py host.sl -o host -l build/libl2.a -lc
./host
```

(The `l2` block above is only compiled by the documentation tests, since running
it needs `libl2.a` linked.) An error in eval'd source ends only that eval: the
data stack is as it was before the call, minus the eval's own arguments.

Eval'd code can call the program's own words when the program is built with
`--source-embed` (eval reads the program's source) or with `--word-table` and
`--no-dce` (eval calls the compiled words); see the README's runtime library
section. Code run by `eval` behaves as in a compiled program: strings are an
address and a length, `extern` functions are called, and `exit` ends the eval'd
program (not the host).

## Compiling to native code

`l2_compile(src, len)` returns a pointer to native code that runs the snippet with
L2's calling convention (`r12` is the data stack pointer); `l2_release` frees it.
From L2, `call` runs it; from C, `l2_invoke_trampoline(fn, r12)` calls it with a
data stack of your own and returns the new stack pointer:

```c
#include "libs/l2.h"
#include <stdio.h>
#include <stdint.h>

int main(void) {
    int64_t stack[64];
    int64_t *top = stack + 64;                 /* empty: r12 at the end, it grows down */
    void *fn = l2_compile_cstr("3 4 +");
    if (!fn) return 1;
    top = (int64_t *)l2_invoke_trampoline(fn, (uint64_t)top);
    printf("%lld\n", (long long)*top);         /* 7 */
    l2_release(fn);
    return 0;
}
```

A snippet may use cells the caller pushed (`10 *` multiplies the top of the
stack). `l2_compile` assembles the snippet with keystone when it can; a snippet
it cannot assemble (one with a string literal, say) runs through eval when it is
called, and then it takes the caller's cells only from an L2 program's own data
stack, not from a stack a C host made for `l2_invoke_trampoline`. `l2_jit_from_asm(src, len)` assembles x86-64 text with keystone into
executable memory (`l2_jit_release` frees it), and `l2_ks_available()` tells
whether keystone could be loaded.

## l2s's library: libl2s

The self-hosted compiler has a library of its own, `selfhost/libl2s.sl`, with the
same C API (`libs/l2.h`, and so `libs/l2.py`); it is the default `libl2`, and
`build/libl2s.so` is the same library under its own name:

```bash
bash tools/build_libl2s.sh      # build/libl2s.a and build/libl2s.so, with selfhost/l2s
```

It compiles eval'd text with l2s itself into memory and runs it as native code,
so a loop in eval'd code runs as fast as a compiled program's (main.c's library
runs it in its compile-time VM); the first eval starts the session (about 30 ms: the stdlib is
compiled), and each eval after it costs some tens of microseconds. Eval'd code
goes through l2s's optimizer (folding, inlining small words, an earlier eval's
too, tail jumps, the asm pass), and the library has only the words its entry
points reach (`--library-dce`), not l2s's command line. An L2 program built by
l2s imports `stdlib/eval.sl`, and l2s links `build/libl2s.a` into it:

```l2
import stdlib.sl
import eval.sl

word main
  "1 2 +" eval               # 3 1: what the text leaves, then a success flag
  drop puti cr               # 3
  10 "dup *" eval drop       # the text works on the caller's cells
  puti cr                    # 100
  "nosuchword" eval puti cr  # 0 alone, after the diagnostic on stderr
  0
end
```

`eval-file` takes a path, `eval-ok?` tells whether the last eval succeeded,
`compile-word` compiles a text without running it (its code for `call`), and
`jit-asm` assembles x86-64 text with l2s's own assembler. Definitions stay from one
eval to the next, the program's words are there when it is built with
`--source-embed` or `--word-table` (the table has the words `main` reaches, as
l2c's, and the `preserve` ones), eval'd code may import `eval.sl` and eval in
turn, and evals from several threads run one at a time. (The block above is only
compiled by the documentation tests.)
