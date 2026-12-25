# Running L2 text from a program

A program can compile and run L2 while it runs: a rule file, a line the user typed, a
plugin. The compiler is there as a library, `libl2`. This tutorial uses it from an L2
program first, then from C and from Python.

`./build.sh` builds the library as `build/libl2.a` and `build/libl2.so`. The commands below
run in the top directory of the repository.

## From L2: `eval`

`eval.sl` has the words. `eval` runs a text on the stack of your program. It leaves what the
text leaves, and a flag on top:

<!-- file: texts.sl -->

```l2
# docs:skip-check (needs libl2)
import stdlib.sl
import eval.sl

word main
    10 "dup *" eval drop puti cr            # the text takes the 10
    "word twice 2 * end" eval drop          # a definition stays
    21 "twice" eval drop puti cr
    "nosuchword" eval not if "that failed" puts end
    0
end
```

```bash
l2s texts.sl -o texts
./texts 2> /dev/null
```

```text
[info] built texts
100
42
that failed
```

When the text has an error, `eval` prints the message on stderr (left out here), puts the
stack back as it was and leaves only the 0. The compiler of your program cannot know what a
text does to the stack. It takes every text as one that leaves the stack as it is, and warns
when the rest of the word does not fit that.

### A rule file

A shop wants to change its discount without a new program. The rule is in a file:

<!-- file: rules.sl -->

```l2
word discount let price in price 100 > if price 10 - else price end end end
```

<!-- file: prices.sl -->

```l2
# docs:skip-check (needs libl2)
import stdlib.sl
import eval.sl

preserve word tax let price in price 3 * 100 / end end

word main
    "rules.sl" eval-file not if "no rules" eputs 1 ret end
    150 "discount" eval drop puti cr                  # 150 again if this fails

    "discount dup tax +" compile-word let final in    # compiled once
        final 0 == if 1 ret end
        [ 50 200 1000 ] let prices in
            prices @ for i in
                prices i 1 + 8 * + @ final call puti cr
            end
        end
    end
    0
end
```

```bash
l2s prices.sl --word-table -o prices
./prices
```

```text
[info] built prices
140
51
195
1019
```

- `eval-file` runs a file.
- `compile-word` compiles a text and gives the address of its code, for `call`. Use it for
  a text that runs often. The address is 0 when the text has an error.
- The text uses `tax`, a word of the program. `--word-table` puts a table of its words into
  the program, so that texts can call them. The table has the words that `main` uses. For
  one that only texts use, write `preserve` before it.

## From C

[libs/l2.h](../../libs/l2.h) has the C functions. An `l2_ctx` is a context: what one text
defines, the next texts can use. This program evaluates each line it reads:

<!-- file: calc.c -->

```c
#include "libs/l2.h"
#include <stdio.h>
#include <string.h>

int main(void) {
    l2_ctx *ctx = l2_ctx_new();
    l2_ctx_set_sandbox(ctx, 1);
    char line[1024];
    int64_t value = 0;
    while (fgets(line, sizeof line, stdin)) {
        long len = (long)strcspn(line, "\n");
        if (l2_ctx_eval(ctx, line, len, &value) == L2_EVAL_STATUS_OK)
            printf("= %lld\n", (long long)value);
        else
            printf("error\n");
        fflush(stdout);
    }
    l2_ctx_free(ctx);
    return 0;
}
```

```bash
cc calc.c -I. -Lbuild -ll2 -Wl,-rpath,build -o calc
printf '2 3 + 4 *\nword sq dup * end\n7 sq\nnosuchword\n60 syscall\n1 0 /\n7 sq\n' |
    ./calc 2> errors.txt
grep syscall errors.txt
```

```text
= 20
= 0
= 49
error
error
error
= 49
[error] [eval-sandboxed] 'syscall' is not allowed in a sandboxed eval
```

- `l2_ctx_eval` gives the value on top of the stack as an `int64_t`, 0 when there is none.
- An error ends the evaluation, not your program. The message goes to stderr. The same is
  true for a division by zero, a bad address, and an error that no `try` catches. `exit` in
  the text ends the evaluation too, without an error.
- `l2_ctx_set_sandbox` refuses system calls, C functions and assembly. It protects from
  mistakes, not from an attacker: the text still runs in your process and can write to its
  memory.
- L2 writes its output at once, C keeps it in a buffer. `fflush` keeps them in order.
- Threads may use contexts at any time. Their evaluations run one after the other.

`./build.sh install` installs the library with a file for `pkg-config`. Then the command is
`cc calc.c $(pkg-config --cflags --libs libl2) -o calc`, and the header is `l2.h`.

### Calling a word many times

`l2_compile_cstr` compiles a text once. `l2_invoke_trampoline` runs it on a stack that you
give, an array of cells. It grows down, and the function returns the new top:

<!-- file: limit.c -->

```c
#include "libs/l2.h"
#include <stdio.h>

int main(void) {
    void *limit = l2_compile_cstr("clamp");          /* value low high -> value */
    if (!limit) return 1;
    long values[] = {5, -3, 42};
    for (int i = 0; i < 3; i++) {
        int64_t stack[64], *top = stack + 64;        /* empty */
        *--top = values[i];
        *--top = 0;
        *--top = 10;
        top = (int64_t *)l2_invoke_trampoline(limit, (uint64_t)top);
        printf("%lld\n", (long long)*top);
    }
    l2_release(limit);
    return 0;
}
```

```bash
cc limit.c -I. -Lbuild -ll2 -Wl,-rpath,build -o limit
./limit
```

```text
5
0
10
```

## From Python

[libs/l2.py](../../libs/l2.py) has the contexts for Python:

<!-- file: calc.py -->

```python
import sys
sys.path.insert(0, "libs")
import l2

with l2.Context(sandbox=True) as ctx:
    ctx.eval("word sq dup * end")
    print(ctx.eval("7 sq"))
    try:
        ctx.eval("60 syscall")
    except l2.L2Error:
        print("refused")
```

<!-- not run: Python is not needed to test L2 -->

```bash
python3 calc.py
```

```text
[error] [eval-sandboxed] 'syscall' is not allowed in a sandboxed eval
49
refused
```

`l2.eval` is the same without a context of your own. The module looks for the library in
`$L2_LIB`, then in `build/`, then where it is installed. The message of an error goes to
stderr here too.

## Compiling whole programs

An editor, or a tool that makes L2, wants to compile a program from memory and get the
errors as data. That is a *build*. `l2build.sl` has it for L2, and `l2.h` for C, with the same
names:

<!-- file: check.sl -->

```l2
# docs:skip-check (needs libl2)
import stdlib.sl
import fmt.sl
import l2build.sl

word main
    l2_build_new let b in
        b "main.sl" "import stdlib.sl\nimport rules.sl\nword main 3 half oops 0 end\n" l2_build_source
        b "rules.sl" "word half 2 / end\n" l2_build_source
        b "--check" l2_build_option
        b l2_build_run "status %d\n" printf
        b l2_build_diags for i in
            b i l2_build_diag let d in
                d BuildDiag.line@ d BuildDiag.message@ dup strlen "line %d: %s\n" printf
            end
        end
        b l2_build_free
    end
    0
end
```

```bash
l2s check.sl -o check
./check
```

```text
[info] built check
status 1
line 3: unknown word 'oops'
```

The first source is the program. An `import` finds the others by name, before it looks for
files. The options are those of `l2s`. The compile runs in a process of its own, so a macro
that crashes or never ends does not harm your program (`l2_build_set_timeout`). It is not a
sandbox: compile-time code can do all that you can.

To run `l2s` itself for many files, use a [build script](build.md).

## Next steps

- [Calling C](calling_c.md) is the other direction.
- [libs/l2.h](../../libs/l2.h) says for each function what it returns and which thread may
  call it.
