# A C library written in L2

You will write `libtmpl`, a small library that fills in templates: `Dear {name}` becomes
`Dear Ann`. It is written in L2, and a C program uses it like any other library, with a header
and `-ltmpl`. On the way, numbers, strings, structs, errors and callbacks cross the border
between the two languages.

The whole library is in [examples/tutorials/tmpl/](../../examples/tutorials/tmpl/): `tmpl.sl`,
and the C program `card.c`. Read [structs.md](structs.md) and [calling_c.md](calling_c.md)
first. That one is about the other direction, L2 that calls C. You need a C compiler, `cc`.

## The first function

A library is a file of words without `main`:

<!-- file: first.sl -->

```l2
# docs:skip-check (a library: it has no main)
import stdlib.sl

# The number of { in the text.
[* | text:str] -> [* | n:int]
word count-names
  let text:str in
    0 text.len for i in text.ptr i + u8@ '{' == if 1 + end end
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

The header comes from the *effect*. `text:str` is an address and a length, so C sees two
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

### Try it: what C sees

<!-- exercise: c-name -->

In the header, the word `count-names` is `count_names`: every byte of a name that is not a
letter, a digit or `_` becomes `_`. `c-name` shall do that with a name, as a new string. The
loop over the bytes is there.

```l2 start
import stdlib.sl
import str.sl

[* | name:str] -> [* | own c:str]
word c-name
  str_copy let copy:str in
    copy.len for i in
      copy.ptr i + u8@ let b in
        # your code goes here
      end
    end
    copy
  end
end
```

```l2 tests
import test.sl

test-each "c-name" ( "count-names" "count_names" ) ( "empty?" "empty_" ) ( "x2" "x2" ) ( "Tmpl.new" "Tmpl_new" ) ( "a_b" "a_b" )
  let name:str want:str in name c-name let s:str in s want assert-str= s str_free end end
end
```

<details>
<summary>Hints</summary>

1. `b is_alnum?` is 1 for a letter or a digit. What is left to ask is whether b is '_' already,
   and that makes no difference: '_' becomes '_'.
2. Writing a byte takes the address first: `copy.ptr i + '_' u8!`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import str.sl

[* | name:str] -> [* | own c:str]
word c-name
  str_copy let copy:str in
    copy.len for i in
      copy.ptr i + u8@ let b in
        b is_alnum? not if copy.ptr i + '_' u8! end
      end
    end
    copy
  end
end
```

Worth keeping: two names that differ only in such a byte are one name in C. Look at the header.

</details>

## The effect is a promise

The C compiler believes the header, and the header is made from your effects. So the L2 compiler
must be able to check each of them. This one is wrong:

<!-- file: wrong.sl -->

```l2
# docs:skip-check (it has a mistake on purpose)
import stdlib.sl

[* | n:int] -> [*, h:int | rest:int]
word half 2 / end
```

```bash
l2s wrong.sl --artifact shared --c-abi --emit-header
```

```text
error[effect-wrong]: 'half' leaves 1 cell, [* | int], but its effect says 2, [*, h:int | rest:int]
  --> /home/you/wrong.sl:4:16
    |
  4 | [* | n:int] -> [*, h:int | rest:int]
    |                ^^^^^^^^^^^^^^^^^^^^^
error[c-header-effect]: 'half' takes 1 and leaves 1 (cells), its effect says 1 and 2
  --> /home/you/wrong.sl:5:1
    |
  5 | word half 2 / end
    | ^^^^

2 error(s) emitted
```

A wrong type is found too, such as an output `r:float` when the word leaves an int. But what the
compiler cannot know, an address of what, it has to believe. So read the header once with your own
eyes.
[The table of kinds](../reference/c.md#a-librarys-c-header) says which C type each kind becomes.

## Errors and structs

`tmpl-render` can fail in two ways: a `{` has no `}`, or a name has no value. A library must not
print a message or end the program. That is the program's decision. It says what happened, in a
form that C can test:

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
# The text with each {name} replaced by what lookup says, a new string for
# tmpl_free.  When the text is wrong, out is NULL and err says where.
[*, text:str, lookup:ptr, user:ptr | err:TmplError] -> [*, own out:str | status:TmplStatus]
word tmpl-render
  let text:str lookup user err:TmplError in
    text.len 64 + strbuf_new 0 let sb at in
      while at text.len < do
        text.ptr at + text.len at - '{' index_of_byte let open in
          open 0 < if text.len at - open! end
          sb text.ptr at + open strbuf_append sb!
          open at+!
        end
        at text.len >= if break end
        # (at the {)
        text.ptr at + text.len at - '}' index_of_byte let close in
          close 0 < if
            err text at __set-place
            sb strbuf_free 0 0 TmplStatus.unclosed ret
          end
          text.ptr at + 1 + close 1 - user lookup call_lookup let value in
            value not if
              err text at __set-place
              sb strbuf_free 0 0 TmplStatus.unknown ret
            end
            sb value dup strlen strbuf_append sb!
          end
          close 1 + at+!
        end
      end
      sb strbuf_detach TmplStatus.ok
    end
  end
end
```

Its effect is long, because it is the interface:

- A word can leave several results. C returns the top one, the status. The others go out through
  pointers, after the parameters: `const char **out, size_t *out_len`.
- `err:TmplError` is a pointer to the struct. The header defines the struct with the same
  fields, so C can have one on its stack.
- Pointers from C can be NULL. `__set-place` checks that:

```l2
# docs:skip-check (a part of examples/tutorials/tmpl/tmpl.sl)
# The line and column of byte `at`, for an err that is not NULL.
[*, err:TmplError, text:ptr, len:int | at:int] -> [*]
word __set-place
  let err:TmplError text:str at in
    err not if ret end
    1 1 let line column in
      at for i in
        text.ptr i + u8@ '\n' == if 1 line+! 1 column! else 1 column+! end
      end
      line err.line!  column err.column!
    end
  end
end
```

Its name begins with `__`, so it is private to the file, and C does not see it.

One more thing about errors: a `throw` that nothing in the library catches ends the whole
program, C's part too. Catch it in the word that C calls, and return a status.

### Try it: say what happened

<!-- exercise: port-of -->

A library does not print a message and does not end the program. `port-of` shall leave a number
and a status: `PortStatus.ok` and the port, or 0 and why not. "80x" and "" are
`PortStatus.not_a_number`, and what is not from 1 to 65535 is `PortStatus.out_of_range`. There
is only the effect yet. Write the whole word.

```l2 start
import stdlib.sl
import str.sl
import lang/enum.sl

enum PortStatus ok not_a_number out_of_range end

[* | text:str] -> [*, port:int | status:PortStatus]
```

```l2 tests
import test.sl

test-each "port-of" ( "80" 80 PortStatus.ok ) ( "65535" 65535 PortStatus.ok )
  ( "80x" 0 PortStatus.not_a_number ) ( "" 0 PortStatus.not_a_number )
  ( "0" 0 PortStatus.out_of_range ) ( "65536" 0 PortStatus.out_of_range ) ( "-1" 0 PortStatus.out_of_range )
  let text:str port status in
    text port-of status assert= port assert=
  end
end
```

<details>
<summary>Hints</summary>

1. `parse_int` leaves a number and a flag. Say no first: when the flag is 0, drop the number,
   and leave 0 and the status with `ret`.
2. Then the range: `dup 1 < over 65535 > or if drop 0 PortStatus.out_of_range ret end`. What
   is left is a good port.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import str.sl
import lang/enum.sl

enum PortStatus ok not_a_number out_of_range end

[* | text:str] -> [*, port:int | status:PortStatus]
word port-of
  parse_int not if drop 0 PortStatus.not_a_number ret end
  dup 1 < over 65535 > or if drop 0 PortStatus.out_of_range ret end
  PortStatus.ok
end
```

Worth keeping: the result on top is what the C function returns. So put the status there, and
the rest below it.

</details>

### Try it: at the border

<!-- exercise: root -->

`whole-root` throws an error for a negative number. In C nobody catches it, and the whole program
would end. `root` is what C calls: it shall leave the result and 1, or 0 and 0 when there was
an error.

```l2 start
import stdlib.sl
import except.sl

# The whole root of n.
[* | n:int] -> [* | root:int]
word whole-root
  dup 0 < if "no root of a negative number" throw_msg end
  0 let n r in
    while r 1 + dup * n <= do 1 r+! end
    r
  end
end

[* | n:int] -> [*, root:int | ok:bool]
word root
  whole-root 1
end
```

```l2 tests
import test.sl

test "of 17"
  17 root 1 assert= 4 assert=
end

test "of -1"
  -1 root 0 assert= 0 assert=
end
```

<details>
<summary>Hints</summary>

1. `try ... catch ... end`: the part after `catch` runs when something was thrown, with the
   error on the stack. `err_free` takes it.
2. In `try`, the stack is put back to what it was before. So name the number first, and both
   parts leave two cells: `try n whole-root 1 catch err_free 0 0 end`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import except.sl

# The whole root of n.
[* | n:int] -> [* | root:int]
word whole-root
  dup 0 < if "no root of a negative number" throw_msg end
  0 let n r in
    while r 1 + dup * n <= do 1 r+! end
    r
  end
end

[* | n:int] -> [*, root:int | ok:bool]
word root
  let n in
    try n whole-root 1 catch err_free 0 0 end
  end
end
```

Worth keeping: no error crosses the border to C. The word that C calls catches it and says so in its
result.

</details>

## Who frees it?

The result is a new string from L2's heap. C's `free` does not know that heap. So a library that
gives out memory also takes it back:

```l2
# docs:skip-check (a part of examples/tutorials/tmpl/tmpl.sl)
# Gives a string of tmpl_render back.
[* | own out:str] -> [*]
word tmpl-free
  over if str_free else 2drop end
end
```

The rule for C programmers is one sentence: what `tmpl_render` gives in `out`, give to
`tmpl_free`. The other direction is easier. The text belongs to C, and L2 only reads it during
the call. If you want to keep it, copy it (`str_copy`).

`strbuf_detach` puts a zero byte after the string, so C can use it as an ordinary C string too.

### Try it: whose text is it

<!-- exercise: remember -->

A program gives the library a name to keep, and asks for it later. In between, C uses its
memory for something else, and then the name is wrong. Mend `remember`: the library needs a
text of its own. What it kept before has to be freed.

```l2 start
import stdlib.sl
import str.sl
import lang/gvars.sl

global kept
global kept_len

[* | name:str] -> [*]
word remember
  let name:str in
    name.ptr kept! name.len kept_len!
  end
end

[*] -> [* | name:str]
word remembered kept@ kept_len@ end
```

```l2 tests
import test.sl

test "C writes over its memory"
  "Ann" str_copy let text:str in
    text remember
    text.ptr 'x' u8!
    remembered "Ann" assert-str=
    text str_free
  end
end

test "the name before is freed"
  "Ann" remember
  halloc_count
  "Bo" remember
  halloc_count assert=
  remembered "Bo" assert-str=
end
```

<details>
<summary>Hints</summary>

1. `str_copy` makes a text of your own. Keep the address and the length of that one.
2. Before the new one is kept, the old one goes: `kept@ if remembered str_free end`. The first
   time there is none, and `kept@` is 0.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import str.sl
import lang/gvars.sl

global kept
global kept_len

[* | name:str] -> [*]
word remember
  str_copy let name:str in
    kept@ if remembered str_free end
    name.ptr kept! name.len kept_len!
  end
end

[*] -> [* | name:str]
word remembered kept@ kept_len@ end
```

Worth keeping: what C gives you is yours until the call ends. To keep it, copy it.

</details>

## Calling back

Where do the values come from? Only the program knows. It gives us a function, `lookup`, and a
pointer `user` that we hand on without a look at it. That is the usual way in C.

So we have the address of a C function, and not its name. `extern` can describe such a function
too. Write the name as C does for a function pointer, `(*NAME)`:

```l2
# docs:skip-check (a part of examples/tutorials/tmpl/tmpl.sl)
extern const char* (*call_lookup)(const char* name, size_t len, void* user)
```

`call_lookup` is not a function in some library. It is a word that calls any function of this
type. It takes the arguments, and the address on top of them. In `tmpl-render` that is the line

```l2
# docs:skip-check (a part of examples/tutorials/tmpl/tmpl.sl)
          text.ptr at + 1 + close 1 - user lookup call_lookup let value in
```

The result is what the C function returned, here an address that may be NULL.

The callback may call the library again, for example to fill in a value that has names in it.

### Try it: ask the program

<!-- exercise: length-of -->

The program gives us a C function, and only its address. `length-of` shall ask it for the value
of a name, and leave how long the value is, or -1 when the function returned NULL. `ask` calls
any function of this type, with its address on top of the arguments.

```l2 start
import stdlib.sl

extern const char* (*ask)(const char* name, size_t len, void* user)

[*, name:str, lookup:ptr | user:ptr] -> [* | n:int]
word length-of
  let name:str lookup user in
    # your code goes here
  end
end
```

```l2 tests
import test.sl
import str.sl

[*, name:ptr, len:int | user:ptr] -> [* | value:ptr]
word find-value
  let name:str user in
    name "day" streq if "Monday" drop ret end
    name "user" streq if user ret end
    0
  end
end
callback char* find-value(const char* name, size_t len, void* user)

test "a value"
  "day" find-value.cb 0 length-of 6 assert=
end

test "none"
  "night" find-value.cb 0 length-of -1 assert=
end

test "user is handed on"
  "user" find-value.cb "me" drop length-of 2 assert=
end
```

<details>
<summary>Hints</summary>

1. The arguments as C has them, then the address: `name user lookup ask`. (`name` is the
   address and the length already.)
2. Name what comes back. 0 is NULL. Else `strlen` counts up to the 0 byte.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl

extern const char* (*ask)(const char* name, size_t len, void* user)

[*, name:str, lookup:ptr | user:ptr] -> [* | n:int]
word length-of
  let name:str lookup user in
    name user lookup ask let value in
      value if value strlen else -1 end
    end
  end
end
```

Worth keeping: a callback comes with a `user` pointer that you hand on and never look at. It is
how the program finds its own data again.

</details>

## Building it

The library is one command:

```bash
cp examples/tutorials/tmpl/tmpl.sl examples/tutorials/tmpl/card.c .
l2s tmpl.sl --artifact shared --c-abi --emit-header -o libtmpl.so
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

`lookup` is an ordinary C function. Its cast to `void *` is there because `ptr` is `void *` in
the header.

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

With a static library the program is one file, and needs no `libtmpl.so` where it runs:

```bash
l2s tmpl.sl --artifact static --c-abi --emit-header -o libtmpl.a
cc card.c libtmpl.a -o card-static
./card-static name=Bo day=Friday < card.txt
```

```text
[info] wrote libtmpl.h
[info] built libtmpl.a
Dear Bo,
see you on Friday.
```

## From Python

The same library can be a Python module. `l2 python` makes it from the L2 file, and needs no C
compiler. With the first library of this page:

<!-- not run: Python is not needed to test L2 -->

```bash
l2 python first.sl
python3 -c 'import first; print(first.count_names("Dear {name}, see you on {day}."))'
```

```text
made ./first.py and ./libfirst.so
2
```

The effects become Python's types: a `str` is a `str`, a `List(int)` a list, a struct a class. An
`Err` on top of the results becomes an exception.
[The reference](../reference/c.md#a-python-module) has the whole table.

## Before you give it away

- **Names.** C has one space for all names. We began each word with `tmpl-`.
  `--emit-header-prefix P` puts `P` before every name in the header, if you did not.
- **What is visible.** Look at it. Only the words of the header should be there:

```bash
nm -D --defined-only libtmpl.so | grep ' T ' | cut -d ' ' -f 3
```

```text
tmpl_free
tmpl_render
```

- **Threads.** Any thread of the program may call the library. Each gets L2 stacks of its own.
  Your globals are shared, as in C, so protect them. `libtmpl` has none.
- **The struct is a part of the interface.** A new field in `TmplError` changes its size, and
  programs built with the old header break.

## Exercises

1. Write `{{` for a plain `{`.
2. Let `lookup` say how long its value is, so that a value may hold a zero byte.
3. Write a C program that calls `tmpl_render` with `err` NULL. What does it print for a wrong text?

### Solutions

1. In `tmpl-render`, at the `{`, before the search for the `}`:

   ```l2
   # docs:skip-check (a part of a word)
   at 1 + text.len < and-if text.ptr at + 1 + u8@ '{' == end if
     sb "{" strbuf_append sb!  2 at+!  continue
   end
   ```

2. Give `lookup` one more parameter, `size_t *value_len`, in the `extern` and in `card.c`. In L2
   make a cell for it once, with `8 alloc`, pass its address, and read it with `@` after the
   call. Free it on every way out: `defer` does that.

3. It gets the status as before, and no place. `__set-place` returns at once.

## Next steps

- [The header's rules](../reference/c.md#a-librarys-c-header): every kind, and how names are made.
- [embedding.md](embedding.md): the L2 compiler itself as a C library.
- [threads.md](threads.md): globals that several threads use.
