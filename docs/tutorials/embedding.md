# Embedding L2: libl2 from C and Python

`libl2` is an L2 compiler as a library: a program in C, Python or L2 itself can
compile and run L2 source while it runs. It is l2s's library
(`selfhost/libl2s.sl`, l2s as a library, [below](#l2ss-library-libl2s)). `main.c`,
the retired compiler in C, has a library with the same C API, which only `make l2c`
builds now (`build/libl2c.*`); notes below say where it differs. This
tutorial shows the C API of
[libs/l2.h](../../libs/l2.h), a small host built on it, the Python bindings in
[libs/l2.py](../../libs/l2.py), and eval from an L2 program.

## Building and linking

```bash
make                                 # selfhost/l2s, build/libl2.so, build/libl2.a, the tools
bash tools/build_l2_lib.sh           # the libraries alone, as a script
```

The library is built as `build/libl2s.*` (by `tools/build_libl2s.sh`, with
`selfhost/l2s`), and `build/libl2.*` is a copy of it. Without `selfhost/l2s`, the
build makes it from its seed first (`selfhost/seed/l2s`).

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
brings, so a C program links the shared library. It has all of `l2.h` but `l2_cli`.

The library compiles eval'd code to native code in memory and runs it on the
caller's stacks; main.c's retired library runs it in its compile-time VM.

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
- Write `import stdlib.sl` in source that uses `puts`, `min`, `alloc` and the rest
  of the stdlib. l2s's library has the stdlib from its first eval on, so there it
  changes nothing; main.c's knows only the built-in stack and arithmetic words
  without it. Output goes to the process's stdout.
- A failing eval (an unknown word, a compile error) prints its diagnostic on
  stderr, in the compilers' format, and returns `L2_EVAL_STATUS_ERROR`. It does not
  end the process.
- In l2s's library eval'd code is native code, as in a compiled program, but a
  fault in it (a division by zero, reading address 0, calls too deep, taking a
  value from the empty stack) ends the eval, not the host: it is reported on
  stderr and the eval fails. The library sets its own handlers for SIGSEGV,
  SIGBUS, SIGFPE and SIGILL (and an alternate signal stack) while eval'd code
  runs, and puts the host's back after; a fault of another thread at that time
  goes to the host's handler. main.c's library runs eval'd code in its VM and
  reports these as failed evals too.
- `exit` in eval'd code ends the eval, not the host.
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
can still write anywhere in the process: a write to a bad address fails the eval,
but one to a good address can break the host. Treat it as a guard against
mistakes, not against an attacker.

## A worked example: a calculator host

A host that reads lines from its input and evaluates each in one context: the
definitions a line makes stay for the lines after it, and a line that fails is
reported without ending the program.

```c
#include "libs/l2.h"
#include <stdio.h>
#include <string.h>

int main(void) {
    l2_ctx *ctx = l2_ctx_new();
    l2_ctx_set_sandbox(ctx, 1);                  /* no syscalls, C calls, :asm */
    char line[1024];
    int64_t value = 0;
    while (fgets(line, sizeof line, stdin)) {
        long len = (long)strcspn(line, "\n");
        if (len == 0) continue;
        if (l2_ctx_eval(ctx, line, len, &value) == L2_EVAL_STATUS_OK)
            printf("= %lld\n", (long long)value);
        else
            printf("error\n");                   /* the diagnostic is on stderr */
        fflush(stdout);
    }
    l2_ctx_free(ctx);
    return 0;
}
```

```bash
cc -O2 calc.c -I. -Lbuild -ll2 -Wl,-rpath,build -o calc
printf '2 3 + 4 *\nword sq dup * end\n7 sq\nnosuchword\n60 syscall\n7 sq 1 -\n' | ./calc 2>/dev/null
```

```text
= 20
= 0
= 49
error
error
= 48
```

- `word sq dup * end` leaves nothing, so its result is 0; `sq` stays for `7 sq`.
- `nosuchword` fails to compile and `60 syscall` is refused by the sandbox; both
  print their diagnostic on stderr (hidden here by `2>/dev/null`) and the loop goes
  on.
- The host flushes its own `printf`s after each line, so they stay in order with
  what eval'd code writes with `puts`, which writes to the file descriptor at once.

To hand values from C to L2, put them in the source text
(`snprintf(src, sizeof src, "%lld %lld sq +", a, b)`), or compile the code once
and call it with your own stack ([below](#compiling-to-native-code)).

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

## Compiling to native code

`l2_compile(src, len)` returns a pointer to native code that runs the snippet with
L2's calling convention (`r12` is the data stack pointer, the stack grows down);
`l2_release` frees it. From L2, `call` runs it; from C,
`l2_invoke_trampoline(fn, r12)` calls it with a data stack of your own and returns
the new stack pointer:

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

The snippet takes its inputs from the cells the caller pushed, so compiled code is
how a host calls an L2 word with arguments many times without building source text
each time. With l2s's library, a word an eval defined can be called this way:

```c
#include "libs/l2.h"
#include <stdio.h>
#include <stdint.h>
#include <string.h>

int main(void) {
    int64_t out;
    const char *def = "import stdlib.sl\nword limit rot min max end";   /* x lo hi -> y */
    if (l2_eval_ex(def, (long)strlen(def), &out) != L2_EVAL_STATUS_OK) return 1;
    void *limit = l2_compile_cstr("limit");      /* compiled once */
    if (!limit) return 1;
    long cases[][3] = {{5, 0, 10}, {-3, 0, 10}, {42, 0, 10}};
    for (int i = 0; i < 3; i++) {
        int64_t stack[16];
        int64_t *top = stack + 16;
        *--top = cases[i][0];                    /* x, the deepest */
        *--top = cases[i][1];                    /* lo */
        *--top = cases[i][2];                    /* hi, on top */
        top = (int64_t *)l2_invoke_trampoline(limit, (uint64_t)top);
        printf("limit(%ld, %ld, %ld) = %lld\n",
               cases[i][0], cases[i][1], cases[i][2], (long long)*top);
    }
    l2_release(limit);
    return 0;
}
```

```text
limit(5, 0, 10) = 5
limit(-3, 0, 10) = 0
limit(42, 0, 10) = 10
```

The libraries differ here:

- l2s's compiles any snippet with l2s and its own assembler, string literals and
  calls of earlier evals' words included. Its code is never freed (a definition
  may still point at it), so `l2_release` does nothing. `l2_jit_from_asm(src,
  len)` assembles x86-64 text (NASM syntax) with the same assembler, and so does
  `l2_ks_assemble(src, &buf, &len)`, its bytes in a `malloc` buffer the caller
  frees (the text's alone, at address 0). `l2_ks_available()` is 1.
- main.c's assembles the snippet with an assembler it loads when it can, so a snippet should be
  self-contained. One it cannot assemble (one with a string literal, or one calling
  a word an eval defined, as `limit` above) runs through eval when it is called,
  and then it takes the caller's cells only from an L2 program's own data stack,
  not from a stack a C host made for `l2_invoke_trampoline`.

## The compiler's command line

`l2_cli(argc, argv)` runs the compiler on a command line, as the `l2s`
program would (`argv[0]` is the program's name), and returns its exit status. It
runs in a child of the host, so a failed compile returns 1 and the host goes on.
The diagnostics go to the host's stderr, and the host's buffered output is
written first. l2s finds the stdlib in the library's tree (`$L2_ROOT` when it is
set).

```c
char *args[] = {"l2", "prog.sl", "-o", "prog", NULL};
int status = l2_cli(4, args);
```

### Compiling texts, with the diagnostics as structs

A build (`l2_build`) is the same compile for a host that has the program in memory
and wants to know what is wrong with it. Its sources are texts with names: the first
is the program, and an import finds the others under their names before it looks for
files. Its options are l2s's.

```c
#include "libs/l2.h"
#include <stdio.h>

int main(void) {
    l2_build *b = l2_build_new();
    l2_build_source(b, "main.sl", "import stdlib.sl\nimport rules.sl\n"
                                  "word main 200 half puti cr 0 end\n", -1);
    l2_build_source(b, "rules.sl", "word half 2 / end\n", -1);
    l2_build_option(b, "-o");
    l2_build_option(b, "prog");
    l2_build_set_timeout(b, 10000);              /* milliseconds */
    int status = l2_build_run(b);                /* 0: ./prog is there */
    l2_diagnostic d;
    for (int i = 0; l2_build_diag(b, i, &d); i++)
        fprintf(stderr, "%s:%ld:%ld: %s: %s\n", d.path ? d.path : "-",
                (long)d.line, (long)d.column, d.severity, d.message);
    l2_build_free(b);
    return status != 0;
}
```

`l2_build_run` returns l2s's exit status, 128 and the signal's number when the
compile crashed, -2 when it took longer than the timeout and -1 when it could not be
started. What else it wrote (compile-time code's output, the assembly with
`--emit-asm -o -`) is `l2_build_output`'s. The strings stay until the build's next
run or its end. A text of length -1 goes up to its NUL.

Like `l2_cli`, a build runs in a child of the host: compile-time code that crashes,
exits or never ends does not take the host down, and the host's SIGCHLD handler does
not hear of the child. It is no sandbox: compile-time code has the host's rights.
One compile runs at a time, and evals in other threads wait for it.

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
selfhost/l2s host.sl -o host -l build/libl2.a
./host
```

(The `l2` block above is only compiled by the documentation tests, since running
it needs `libl2.a` linked.) An error in eval'd source ends only that eval: the
data stack is as it was before the call, minus the eval's own arguments.

Eval'd code can call the program's own words when the program is built with
`--source-embed` (eval reads the program's source) or with `--word-table` (eval
calls the compiled words). The table has only the words `main` reaches and the
`preserve` ones: add `--no-dce`, or mark a word `preserve`, for a word only eval'd
text names. Code run by `eval` behaves as in a compiled
program: strings are an address and a length, `extern` functions are called, and
`exit` ends the eval'd program (not the host).

## l2s's library: libl2s

The self-hosted compiler's library, `selfhost/libl2s.sl`, is `libl2`
(`build/libl2s.so` is the same library under its own name):

```bash
bash tools/build_libl2s.sh      # build/libl2s.a and build/libl2s.so, with selfhost/l2s
make libl2s-full                # build/libl2s-full.a: the static library with l2_cli and l2_build_* too
```

It compiles eval'd text with l2s itself into memory and runs it as native code, so
a loop in eval'd code runs as fast as a compiled program's (main.c's library runs
it in its compile-time VM). The first eval starts the session, which compiles the
stdlib (about 15 ms); each eval after it costs some microseconds. Eval'd code goes
through l2s's optimizer (folding, inlining small words, an earlier eval's too, tail
jumps, the asm pass), and the library has only the words its entry points reach
(`--library-dce`). Only `l2_cli` and `l2_build_*` reach l2s's command line:
`build/libl2s.so` has them, `build/libl2s.a` does not, and `build/libl2s-full.a` is
the static library for an L2 program that calls them.

An L2 program reaches it through `stdlib/eval.sl`, without the C API. l2s links
`build/libl2s.a` into a program that imports it (`L2S_LIB` names another archive,
such as `build/libl2s-full.a`); another compiler links it with
`-l build/libl2s.a`:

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
`--source-embed` or `--word-table` (with `--no-dce` or `preserve` for the words
`main` does not reach), eval'd code may import `eval.sl` and eval in
turn, and evals from several threads run one at a time. (The blocks of this
section are only compiled by the documentation tests.)

A program that loads rules from a file and calls them, and compiles a text once
to call it many times:

```l2
import stdlib.sl
import eval.sl

word tax 3 * 100 / end                         # the program's own word

word main
  "rules.sl" eval-file drop                    # defines discount
  eval-ok? not if "rules.sl failed" puts 1 exit end
  150 "discount" eval drop puti cr             # 140
  "dup tax +" compile-word                     # compiled once: an xt
  dup 0 == if "compile failed" puts 1 exit end
  200 over call puti cr                        # 206
  1000 over call puti cr                       # 1030
  drop
  0
end
```

with `rules.sl`:

```text
word discount  dup 100 > if 10 - end end
```

```bash
selfhost/l2s prices.sl --source-embed -o prices && ./prices
```

```text
140
206
1030
```

`"dup tax +"` calls `tax`, a word of the program that `main` never calls itself:
without `--source-embed` the text fails to compile with `unknown word 'tax'`
(`--word-table` works too, with `--no-dce` or with `preserve word tax`). The path given
to `eval-file` is opened as the program would open it, relative to its working
directory.

`stdlib/l2build.sl` has the builds of `libs/l2.h` for L2 programs (see
[above](#compiling-texts-with-the-diagnostics-as-structs)), with `BuildDiag` for a
diagnostic:

```l2
import stdlib.sl
import l2build.sl

word main
  l2_build_new
  let b in
    b "main.sl" "import stdlib.sl\nword main oops 0 end" l2_build_source
    b "--check" l2_build_option
    b l2_build_run puti cr                 # 1
    b l2_build_diags for i in
      b i l2_build_diag
      let d in
        d BuildDiag.line@ puti ": " write_buf
        d BuildDiag.message@ dup strlen puts  # 2: unknown word 'oops'
      end
    end
    b l2_build_free
  end
  0
end
```

l2s links such a program with `build/libl2s.so`, which it loads from there when it
runs. `L2S_LIB=build/libl2s-full.a` puts the library into the program (5 MB). To run
the l2s program instead, several compiles at a time and with a cache, use
[build.sl](build.md).

## Common mistakes

- Expecting a definition in one context to be seen in another: each `l2_ctx` has
  its own; the default context (`l2_eval_ex`, `l2_compile`) is one more.
- Leaving out `import stdlib.sl` in text for main.c's retired library: `puts` and
  `min` are unknown there without it.
- Mixing C's buffered output with L2's unbuffered output without flushing: the
  lines come out of order.
- Trusting the sandbox with hostile code: it refuses the ways out to the system,
  but eval'd code still runs in the host's memory.
- Calling `l2_compile`d code that uses a word an eval defined, with main.c's
  retired library, from a C stack: build that call as source text instead.

## Next steps

- [calling_c.md](calling_c.md) is the other direction: L2 calling C functions.
- [libs/l2.h](../../libs/l2.h) states the contract of every function: results,
  errors, state and threads.
