# A C library written in L2

You will write `libtmpl`, a small library that fills in templates: `Dear {name}` becomes `Dear Ann`. It is
written in L2, and a C program uses it like any other library, with a header and `-ltmpl`. On the way,
numbers, strings, structs, errors and callbacks cross the border between the two languages.

The whole library is in [examples/tutorials/tmpl/](../../examples/tutorials/tmpl/): `tmpl.sl`, the C
program `card.c`, and one small C file `call.c`. Read [structs.md](structs.md) and
[calling_c.md](calling_c.md) first. That one is about the other direction, L2 that calls C.
You need a C compiler, `cc`.

## The first function

A library is a file of words without `main`:

<!-- file: first.sl -->

```l2
# docs:skip-check (a library: it has no main)
import stdlib.sl

#count-names [* | text:str] -> [* | n:int]
# The number of { in the text.
word count-names
  let text:str in
    0 text.len for i in text.ptr i + c@ '{' == if 1 + end end
  end
end
```

Three options make it a C library:

```bash
l2s first.sl --artifact shared --c-abi --emit-header
grep count_names libfirst.h
```

```text
[info] wrote libfirst.h
[info] built libfirst.so
int64_t count_names(const char *text, size_t text_len);
```

- `--artifact shared` makes `libfirst.so`. With `static` it is `libfirst.a`.
- `--c-abi --emit-header` gives each of your words a C function, and writes the header `libfirst.h`.

The header comes from the *effect comment*. `text:str` is an address and a length, so C sees two
parameters. `n:int` is an `int64_t`. A `-` cannot be in a C name, so it became `_`. Now a C program:

<!-- file: first.c -->

```c
#include <stdio.h>
#include <string.h>
#include "libfirst.h"

int main(void)
{
    const char *text = "Dear {name}, see you on {day}.";
    printf("%d names\n", (int)count_names(text, strlen(text)));
    return 0;
}
```

```bash
cc first.c -L. -lfirst -Wl,-rpath,. -o first
./first
```

```text
2 names
```

`-Wl,-rpath,.` tells the program to look for the library in this directory. An installed library
does not need it.

There is no start-up call. The L2 side sets itself up at the first call, for each thread that
calls.

## The comment is a promise

The C compiler believes the header, and the header believes your comment. So here a wrong
comment is an error, and not a warning:

<!-- file: wrong.sl -->

```l2
# docs:skip-check (it has a mistake on purpose)
import stdlib.sl

#half [* | n:int] -> [*, h:int | rest:int]
word half 2 / end
```

```bash
l2s wrong.sl --artifact shared --c-abi --emit-header
```

```text
warning: stack effect: word 'half' has the comment [1 in] -> [2 out] (net +1) but its net effect is +0
error[c-header-effect]: 'half' takes 1 and leaves 1 (cells), its effect comment says 1 and 2
  --> /home/you/wrong.sl:5:1
    |
  5 | word half 2 / end
    | ^^^^

1 error(s) emitted
```

A wrong kind, `n:float` for an `int`, is only a warning, and the compiler does not always see it. So read
the header once with your own eyes.
[The table of kinds](../reference/c.md#a-librarys-c-header) says which C type each kind becomes.

## Errors and structs

`tmpl-render` can fail in two ways: a `{` has no `}`, or a name has no value. A library must not print a message or end
the program. That is the program's decision. It says what happened, in a form that C can test:

```l2
# docs:skip-check (a part of examples/tutorials/tmpl/tmpl.sl)
enum TmplStatus ok unclosed unknown end

# Where a text is wrong; both count from 1.
struct TmplError
  field line i64
  field column i64
end
```

And the main word:

```l2
# docs:skip-check (a part of examples/tutorials/tmpl/tmpl.sl)
#tmpl-render [*, text:str, lookup:ptr, user:ptr | err:TmplError] -> [*, out:str | status:TmplStatus]
# The text with each {name} replaced by what lookup says, a new string for
# tmpl_free.  When the text is wrong, out is NULL and err says where.
word tmpl-render
  let text:str lookup user err:TmplError in
    text.len 64 + strbuf_new 0 let sb at in
      while at text.len < do
        text.ptr at + text.len at - '{' index_of_byte let open in
          open 0 < if text.len at - open! end
          sb text.ptr at + open strbuf_append sb!
          at open + at!
        end
        at text.len >= if break end
        # (at the {)
        text.ptr at + text.len at - '}' index_of_byte let close in
          close 0 < if
            err text at __set-place
            sb strbuf_free 0 0 TmplStatus.unclosed ret
          end
          lookup text.ptr at + 1 + close 1 - user tmpl_call_lookup let value in
            value not if
              err text at __set-place
              sb strbuf_free 0 0 TmplStatus.unknown ret
            end
            sb value dup strlen strbuf_append sb!
          end
          at close + 1 + at!
        end
      end
      sb strbuf_detach TmplStatus.ok
    end
  end
end
```

Its comment is long, because it is the interface:

- A word can leave several results. C returns the top one, the status. The others go out through
  pointers, after the parameters: `const char **out, size_t *out_len`.
- `err:TmplError` is a pointer to the struct. The header defines the struct with the same fields, so C can have
  one on its stack.
- Pointers from C can be NULL. `__set-place` checks that:

```l2
# docs:skip-check (a part of examples/tutorials/tmpl/tmpl.sl)
#__set-place [*, err:TmplError, text, len | at] -> [*]
# The line and column of byte `at`, for an err that is not NULL.
word __set-place
  let err:TmplError text:str at in
    err not if ret end
    1 1 let line column in
      at for i in
        text.ptr i + c@ '\n' == if line 1 + line! 1 column! else column 1 + column! end
      end
      line err.line!  column err.column!
    end
  end
end
```

Its name begins with `__`, so it is private to the file, and C does not see it.

One more thing about errors: a `throw` that nothing in the library catches ends the whole program, C's part too. Catch it
in the word that C calls, and return a status.

## Who frees it?

The result is a new string from L2's heap. C's `free` does not know that heap. So a library that
gives out memory also takes it back:

```l2
# docs:skip-check (a part of examples/tutorials/tmpl/tmpl.sl)
#tmpl-free [* | out:str] -> [*]
# Gives a string of tmpl_render back.
word tmpl-free
  over if str_free else 2drop end
end
```

The rule for C programmers is one sentence: what `tmpl_render` gives in `out`, give to `tmpl_free`. The other direction
is easier. The text belongs to C, and L2 only reads it during the call. If you want to keep it, copy it
(`str_copy`).

`strbuf_detach` puts a zero byte after the string, so C can use it as an ordinary C string too.

## Calling back

Where do the values come from? Only the program knows. It gives us a function, `lookup`, and a pointer
`user` that we hand on without a look at it. That is the usual way in C.

L2 calls C functions by name, with `extern`. It has no call through an address. So one small C file does this step, and becomes a part of
the library:

<!-- file: call.c -->

```c
/* L2 can call a C function by its name only, not by its address.  This does it. */
#include <stddef.h>

const char *tmpl_call_lookup(const char *(*lookup)(const char *name, size_t len, void *user),
                             const char *name, size_t len, void *user)
{
    return lookup(name, len, user);
}
```

`tmpl.sl` declares it like any C function:

```l2
# docs:skip-check (a part of examples/tutorials/tmpl/tmpl.sl)
extern const char* tmpl_call_lookup(void* lookup, const char* name, size_t len, void* user)
```

The callback may call the library again, for example to fill in a value that has names in it.

## Building it

First the C file, then the library with it. `-fPIC` is needed for code in a shared library:

```bash
cp examples/tutorials/tmpl/tmpl.sl examples/tutorials/tmpl/card.c .
cc -c -fPIC call.c -o call.o
l2s tmpl.sl call.o --artifact shared --c-abi --emit-header -o libtmpl.so
sed -n '/^typedef/,/^void/p' libtmpl.h
```

```text
[info] wrote libtmpl.h
[info] built libtmpl.so
typedef struct TmplError TmplError;
typedef int64_t TmplStatus;
enum {
    TmplStatus_ok = 0,
    TmplStatus_unclosed = 1,
    TmplStatus_unknown = 2,
    TmplStatus_count = 3
};

struct TmplError {
    int64_t line;
    int64_t column;
};

TmplStatus tmpl_render(const char *text, size_t text_len, void *lookup, void *user, TmplError *err, const char **out, size_t *out_len);
void tmpl_free(const char *out, size_t out_len);
```

An enum's members carry its name, `TmplStatus_ok`. `TmplStatus_count` is the number of members.

## The C program

`card` takes the values from its command line and the text from stdin:

<!-- file: card.c -->

```c
/* card - fills in a text from stdin: card NAME=VALUE ... */
#include <stdio.h>
#include <string.h>
#include "libtmpl.h"

/* The value of a name in argv (user), or NULL. */
static const char *lookup(const char *name, size_t len, void *user)
{
    for (char **arg = user; *arg; arg++)
        if (strncmp(*arg, name, len) == 0 && (*arg)[len] == '=')
            return *arg + len + 1;
    return NULL;
}

int main(int argc, char **argv)
{
    char text[4096];
    size_t len = fread(text, 1, sizeof text, stdin);
    TmplError err;
    const char *out;
    size_t out_len;

    (void)argc;
    TmplStatus status = tmpl_render(text, len, (void *)lookup, argv + 1, &err, &out, &out_len);
    if (status != TmplStatus_ok) {
        fprintf(stderr, "card: line %d, column %d: %s\n", (int)err.line, (int)err.column,
                status == TmplStatus_unclosed ? "a { without a }" : "no value for this name");
        return 1;
    }
    fwrite(out, 1, out_len, stdout);
    tmpl_free(out, out_len);
    return 0;
}
```

`lookup` is an ordinary C function. Its cast to `void *` is there because `ptr` is `void *` in the header.

```bash
cc -Wall card.c -L. -ltmpl -Wl,-rpath,. -o card
printf 'Dear {name},\nsee you on {day}.\n' > card.txt
./card name=Ann day=Monday < card.txt
./card name=Ann < card.txt
echo "status $?"
echo 'Dear {name' | ./card name=Ann
```

```text
Dear Ann,
see you on Monday.
card: line 2, column 12: no value for this name
status 1
card: line 1, column 6: a { without a }
```

## A static library

With a static library the program is one file, and needs no `libtmpl.so` where it runs. An archive is a set
of object files, so `ar` puts `call.o` into it:

```bash
l2s tmpl.sl --artifact static --c-abi --emit-header -o libtmpl.a
ar r libtmpl.a call.o
cc card.c libtmpl.a -o card-static
./card-static name=Bo day=Friday < card.txt
```

```text
[info] wrote libtmpl.h
[info] built libtmpl.a
Dear Bo,
see you on Friday.
```

## Before you give it away

- **Names.** C has one space for all names. We began each word with `tmpl-`. `--emit-header-prefix P` puts `P` before
  every name in the header, if you did not.
- **What is visible.** Look at it. `tmpl_call_lookup` is there because it is a C function that is not
  `static`:

```bash
nm -D --defined-only libtmpl.so | grep ' T ' | cut -d ' ' -f 3
```

```text
tmpl_call_lookup
tmpl_free
tmpl_render
```

- **Threads.** Any thread of the program may call the library. Each gets L2 stacks of its own. Your globals are shared, as
  in C, so protect them. `libtmpl` has none.
- **The struct is a part of the interface.** A new field in `TmplError` changes its size, and programs
  built with the old header break.

## Exercises

1. Write `{{` for a plain `{`.
2. Let `lookup` say how long its value is, so that a value may hold a zero byte.
3. Write a C program that calls `tmpl_render` with `err` NULL. What does it print for a wrong text?

### Solutions

1. In `tmpl-render`, at the `{`, before the search for the `}`:

   ```l2
   # docs:skip-check (a part of a word)
   at 1 + text.len < if text.ptr at + 1 + c@ '{' == else 0 end if
     sb "{" strbuf_append sb!  at 2 + at!  continue
   end
   ```

2. Give `lookup` one more parameter, `size_t *value_len`, in `call.c`, in the `extern` and in `card.c`. In L2 make a cell for it once, with
   `8 alloc`, pass its address, and read it with `@` after the call. Free it on every way out: `defer` does that.

3. It gets the status as before, and no place. `__set-place` returns at once.

## Next steps

- [The header's rules](../reference/c.md#a-librarys-c-header): every kind, and how names are made.
- [embedding.md](embedding.md): the L2 compiler itself as a C library.
- [threads.md](threads.md): globals that several threads use.
