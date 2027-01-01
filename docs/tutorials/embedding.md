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

### Try it: a rule in a text

<!-- exercise: with-rule -->

A shop keeps its rule as a text, such as "10 -" or "2 /". `with-rule` shall leave the price
after the rule. When the text has an error, the price stays as it is.

```l2 start
import stdlib.sl
import eval.sl

[*, price:int | rule:str] -> [* | price:int]
word with-rule
  2drop
end
```

```l2 tests
import test.sl

test-each "with-rule" ( 100 "10 -" 90 ) ( 100 "2 /" 50 ) ( 100 "dup 50 > if 1 - end" 99 ) ( 100 "10 oops" 100 )
  let price rule:str want in price rule with-rule want assert= end
end
```

<details>
<summary>Hints</summary>

1. The text works on the stack of your program. The price is there already, right below the
   text.
2. `eval` runs it, and leaves a flag on top. After an error the stack is as it was before, so
   the flag changes nothing here.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import eval.sl

[*, price:int | rule:str] -> [* | price:int]
word with-rule eval drop end
```

Worth keeping: a text that fails leaves the stack as it found it. So a program can go on.

</details>

### Try it: a word from a text

<!-- exercise: discounted -->

Now the text holds a definition, of a word `discount` that takes a price and leaves one.
`discounted` shall run the text, and then `discount` on the price. When the text has an error,
the price stays as it is.

```l2 start
import stdlib.sl
import eval.sl

[*, price:int | rules:str] -> [* | price:int]
word discounted
  let price rules:str in
    # your code goes here
    price
  end
end
```

```l2 tests
import test.sl

test "a rule"
  200 "word discount 20 - end" discounted 180 assert=
end

test "a longer one"
  80 "word small? 100 < end word discount dup small? not if 20 - end end" discounted 80 assert=
end

test "a text with an error"
  200 "word discount 20 oops end" discounted 200 assert=
end
```

<details>
<summary>Hints</summary>

1. Your program has no word `discount` when it is compiled, so it cannot call it by name. But
   a second text can: "discount".
2. `rules eval not if price ret end`, and then the price and `"discount" eval drop`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import eval.sl

[*, price:int | rules:str] -> [* | price:int]
word discounted
  let price rules:str in
    rules eval not if price ret end
    price "discount" eval drop
  end
end
```

Worth keeping: what one text defines, the next one can use.

</details>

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
import arr.sl

[* | price:int] -> [* | tax:int]
preserve word tax let price in price 3 * 100 / end end

word main
    "rules.sl" eval-file not if "no rules" eputs 1 ret end
    150 "discount" eval drop puti cr                  # 150 again if this fails

    "discount dup tax +" compile-word let final in    # compiled once
        final 0 == if 1 ret end
        [ 50 200 1000 ] let prices:Arr(int) in
            prices foreach final call puti cr end
            prices arr_free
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

### Try it: once for many

<!-- exercise: change-all -->

`change-all` shall put each of n cells through a rule. `eval` would compile the text again for
each of them. Compile it once. When the text has an error, the cells stay as they are.

```l2 start
import stdlib.sl
import eval.sl

[*, cells:ptr, n:int | rule:str] -> [*]
word change-all
  compile-word let cells n rule in
    # your code goes here
  end
end
```

```l2 tests
import test.sl

test "three cells, twice as much"
  3 cells alloc let a in
    a 1 !  a 8 + 20 !  a 16 + 300 !
    a 3 "2 *" change-all
    a @ 2 assert=  a 8 + @ 40 assert=  a 16 + @ 600 assert=
    a 3 "oops" change-all
    a @ 2 assert=
    a 3 cells free
  end
end
```

<details>
<summary>Hints</summary>

1. `rule` is the address of the compiled text, or 0 when it has an error. `value rule call`
   runs it on a value.
2. In a loop over i the cell is at `cells i 8 * +`. `!` wants the address below the new value:
   `cells i 8 * + dup @ rule call !`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import eval.sl

[*, cells:ptr, n:int | rule:str] -> [*]
word change-all
  compile-word let cells n rule in
    rule 0 == if ret end
    n for i in cells i 8 * + dup @ rule call ! end
  end
end
```

Worth keeping: compile a text once when it runs often. A call of the address costs no more than
a call of any other word.

</details>

## From C

[bindings/l2.h](../../bindings/l2.h) has the C functions. An `l2_ctx` is a context: what one text
defines, the next texts can use. This program evaluates each line it reads:

<!-- file: calc.c -->

```c
#include "bindings/l2.h"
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
#include "bindings/l2.h"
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

[bindings/l2.py](../../bindings/l2.py) has the contexts for Python:

<!-- file: calc.py -->

```python
import sys
sys.path.insert(0, "bindings")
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

An editor, or a tool that makes L2, wants to compile a program from memory and get the errors as
data. That is a *build*. `l2build.sl` has it for L2, and `bindings/l2.h` for C, with the same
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
        b "rules.sl" "[* | n:int] -> [* | r:int]\nword half 2 / end\n" l2_build_source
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

### Try it: how many mistakes

<!-- exercise: mistakes -->

`mistakes` shall leave how many messages the compiler has for a program that is given as a
text. There is only the effect yet. Write the whole word, and free what it makes.

```l2 start
import stdlib.sl
import l2build.sl

[* | source:str] -> [* | n:int]
```

```l2 tests
import test.sl

@timeout 10000
test "none"
  "import stdlib.sl\nword main 0 end\n" mistakes 0 assert=
end

@timeout 10000
test "a word that is not there"
  "import stdlib.sl\nword main oops 0 end\n" mistakes 1 assert=
end

@timeout 10000
test "two ends too many"
  "import stdlib.sl\nword a 1 end end\nword main 0 end end\n" mistakes 2 assert=
end
```

<details>
<summary>Hints</summary>

1. The steps are those of `check.sl` above: `l2_build_new`, a source with its name, the option
   "--check", `l2_build_run`, whose status you do not need, and `l2_build_diags`.
2. The number is on the stack when you free the build: `b l2_build_diags b l2_build_free`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import l2build.sl

[* | source:str] -> [* | n:int]
word mistakes
  let source:str in
    l2_build_new let b in
      b "main.sl" source l2_build_source
      b "--check" l2_build_option
      b l2_build_run drop
      b l2_build_diags
      b l2_build_free
    end
  end
end
```

Worth keeping: the compiler as a library gives you its messages as data: the line, the text, the
kind.

</details>

## Next steps

- [Calling C](calling_c.md) is the other direction.
- [bindings/l2.h](../../bindings/l2.h) says for each function what it returns and which thread may
  call it.
