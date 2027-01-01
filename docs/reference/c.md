# C

Calling C functions, being called from C, and libraries that C programs link. (Part of
the [language reference](README.md).)

- [`extern`](#extern)
- [`cimport`](#cimport)
- [`callback`](#callback)
- [What a call of C keeps](#what-a-call-of-c-keeps)
- [A library's C header](#a-librarys-c-header)
- [A Python module](#a-python-module)

```l2
import stdlib.sl
import float.sl

extern double pow(double x, double y)
extern int atoi(const char *text)

word main
  2.0 0.5 pow fputln
  "42 apples" drop atoi puti cr     # a literal's address is a C string
  0
end
```

```output
1.414214
42
```

## `extern`

```
extern NAME ARGS RESULTS                   # raw form: counts only
extern RET NAME(TYPE name, TYPE name, ...)  # C form
extern RET (*NAME)(TYPE name, ...)          # a function pointer's type: NAME calls an address
```

An extern declares a C function (any symbol the linker finds). Arguments are taken
from the data stack in C order, the first one deepest. The C form passes each value
as its type says: integers and pointers in `rdi`, `rsi`, `rdx`, `rcx`, `r8`, `r9`,
`double` and `float` in `xmm0`-`xmm7` (a double is a cell holding its bit pattern; a
`float` parameter gets that double narrowed to single precision), further arguments
on the native stack, and a `struct NAME` (a `cstruct`) by value from the address on
the stack. A `void` function pushes nothing; any other pushes one cell: an integer
result narrower than 64 bits is extended by its declared type (sign-extended for
`int`, `short`, `char` and the signed `intN_t`, zero-extended for the unsigned types
and `bool`), and a `float` result is widened to a double. A returned struct is
copied into newly allocated memory whose address is pushed, to be freed with
`NAME.size free`. For a
variadic function (`extern int printf(const char *fmt, ...)`) the number of extra
arguments, a literal, is pushed last, on top: `"%d %d\n" drop 1 2 2 printf`; the
extra arguments are passed as integers.

Type names: `char`, `short`, `int`, `long`, `long long`, their `unsigned` forms,
`int8_t` ... `uint64_t`, `size_t`, `ssize_t`, `bool`, `float`, `double`, `void`, any
pointer (`T*`), `struct NAME`, and the short names `i8` ... `u64`, `f32`, `f64`,
`isize`, `usize`, `ptr`. An unknown name is taken as an 8-byte integer.

### Function pointers

`extern RET (*NAME)(TYPE name, ...)` declares no function. It makes a word that calls one by its
address: it takes the arguments and, on top of them, the address, and leaves the result.

```
import stdlib.sl

extern int (*visit)(const char *name, size_t len, void *user)

struct Watcher
  field on_event ptr
  field user ptr
end

[*, w:Watcher | name:str] -> [* | r:int]
word notify
  let w:Watcher name:str in
    name w.user@ w.on_event@ visit
  end
end
```

The name is L2's alone: the linker does not see it, and one word serves every function of that type.
The arguments, the result, the kinds and `must-use` are as for a function declared by its name; the
address is a `ptr`. It may be what C passed or stored, a result of `dlsym`, or an L2 word's own
`WORD.cb` ([`callback`](#callback)). It is not checked: 0, or the address of a function of another
type, is as wrong as in C. A quotation or `&WORD` is no C function: call those with `call` and
`qcall`. For a variadic type the number of extra arguments stays last:
`"%d\n" drop 7 address 1 c_printf`. A parameter that is itself a function pointer is written `void*`.
`cimport` makes no such words from a header's typedefs, fields and variables.

Compile-time code can use such a word too, with an address that compile-time code got itself
(`dlsym`'s result, `WORD.cb`): one a program had is not valid there.

### Kinds, linking

The types are [kinds](kinds.md) for the stack check: `double` and `float` are `float`,
`bool` a `bool`, `struct NAME`, `NAME *` of a struct and `enum NAME` that name's kind, another
pointer a `ptr`, C's integer types and the names in `_t` an `int`; `uintptr_t`, `intptr_t` and
unknown names have none. The extra arguments of a variadic function are not checked.

A program that calls a function declared in C form is linked with libc (and libm
when the function takes or returns a `float` or `double`), and so is one whose externs
are all in the raw form; other libraries need `-l`. An extern has
priority 1, so it replaces an L2 word of the same name: `extern free 1 0` takes the
place of the stdlib's `free` everywhere, in the stdlib's own words too. `cimport ... as c`
gives the C functions as `c.free`, `c.abs`, ... instead. See
[tutorials/calling_c.md](../tutorials/calling_c.md).

The compiler links such a program itself, `--linker own` (the default): a
dynamically linked executable (or PIE, or shared library) whose calls of C
functions go through a lazy PLT, whose references to C data (`stdout`,
`environ`) are copy relocations, and which needs the shared libraries it was
given (`DT_NEEDED`; an archive's members are linked in, a linker script such as
`libc.so`'s is read; C's thread-local data is linked as ld links it). What it
cannot link (an `-Wl` option it does not know, a thin archive, an IFUNC symbol, a
linker script command beyond `libc.so`'s; with `--libc`, a library or symbol only
`cc` finds, such as `-l stdc++`) goes to `ld` (`cc` with `--libc`), or is an error with `--linker own`. `--linker ld` links
with ld (cc with `--libc`, ar for `--artifact static`), `--linker cc` with cc;
`L2_LINKER` gives the default (`own`, `ld` or `cc`).

## `cimport`

`cimport "header.h"` (or `cimport "header.h" as P`) reads a C header through the C
preprocessor and declares what it finds: functions as C-form externs, structs as
`cstruct`, unions as `cunion`, enum constants and the header's own integer
`#define`s as constants. All of them have priority -1, so they never replace a
word of the program or the stdlib. The header's typedefs stand for their types (a
`typedef enum` for an int; its name and an enum's tag are kinds, which its constants have and
an `int` fits both ways, as in C), and the structs are laid out as gcc lays them out: a run
of bit-fields takes the bytes it covers, as `_bitsN` fields.

## `callback`

```
word NAME ... end
callback RET NAME(TYPE name, ...)
```

makes the word `NAME` callable from C: `NAME.cb` pushes the address of a C function
with that signature.

```l2
import stdlib.sl

extern void qsort(void *base, size_t n, size_t size, void *compare)

[*, a:ptr | b:ptr] -> [* | order:int]
word ascending @ swap @ swap - end
callback int ascending(const void *a, const void *b)

word main
  [3 1 2] let xs in
    xs 8 + 3 8 ascending.cb qsort    # a list is its length, then its cells
    xs 8 + 3 put_cells
    xs 4 8 * free
  end
  0
end
```

```output
1 2 3
```

When C calls it, the arguments are pushed in C order (the
first deepest; narrower integers extended by their types, a `float` as a double),
`NAME` runs on the program's stacks, and the top cell is returned (nothing for
`void`; narrowed back to single precision for `float`). The entry point saves the
C callee-saved registers. A callback
runs while the program is inside a C call it made (`qsort` calling a comparison) or
in a signal handler that interrupted L2 code, on any thread: each thread's C calls
record its own stacks (the thread header's `TLS_HDR_C_RECORD`, see core/core.sl), and a
thread C started (`pthread_create`'s start routine, a C library's worker) is given
a header, a block of the stdlib's state and stacks of its own at its first callback,
which it keeps until the program ends. A program that declares a callback has the
thread headers on from its start (with a `_start` of its own: from threads.sl's
first `thread_spawn`). Callbacks run only in native code, not in the compile-time VM. See [tutorials/calling_c.md](../tutorials/calling_c.md).

## What a call of C keeps

An `extern` call moves the arguments into the SysV registers, aligns `rsp` and
calls; C preserves `rbx`, `rbp`, `r12`-`r15` and `rsp`, so the stacks survive it.
A callback entry point saves the C callee-saved registers, runs the word on the
program's stacks and restores them.

## A library's C header

`--c-abi` alone gives every word of a library, the stdlib's too, a variadic wrapper
`int64_t l2_NAME(size_t argc, ...)` and a header that declares them. With
`--emit-header` as well, the library has C functions with types in their place, one
for each of the program's own words, under the word's own name:

```l2
import stdlib.sl
import float.sl

struct Point field x i64 field y i64 end

[*, w:float | h:float] -> [* | a:float]
word area f* end

[* | p:Point] -> [* | n:int]
word Point.len2 let p in p.x@ dup * p.y@ dup * + end end

[*, a:int | b:int] -> [*, q:int | r:int]
word divmod 2dup / -rot % end
```

With that in `geo.sl`, `l2s geo.sl --artifact shared --c-abi --emit-header` makes `libgeo.so` and `libgeo.h`:

```text
struct Point {
    int64_t x;
    int64_t y;
};

double area(double w, double h);
int64_t Point_len2(Point *p);
int64_t divmod(int64_t a, int64_t b, int64_t *q);
```

A word's own effect gives its parameters and results, and
[their kinds](kinds.md) the types; a word without one has the
effect its code has, of `int64_t` cells named `x1`, `x2`, ... The top result is
returned; those below it are written through pointers, which come after the
parameters, the deepest first (`NULL`: not wanted).

| Kind | C |
|---|---|
| `int`, no kind | `int64_t` |
| `float` | `double` |
| `bool` | `int`, 0 or 1 |
| `ptr` | `void *` |
| `str` | `const char *s, size_t s_len`; as a result, `const char **s, size_t *s_len` |
| `type Fd int` | `typedef int64_t Fd` |
| an enum, bits | `typedef int64_t Color` and an `enum` of its members, `Color_red` |
| a struct, `cstruct`, `cunion` | a pointer to it; the header defines it, packed as `struct` lays it out |
| a variant | a pointer to a type that is only declared |

- Characters C has no names with become `_` (`even?` is `even_`), and `_` comes before
  a digit at the start. Two words that would have one name each get `__` and the bytes
  of their own in hexadecimal: `my-w` and `my_w` are `my_w__6d792d77` and
  `my_w__6d795f77`.
- A name that C, its library or the runtime's assembly has is an error
  (`c-header-name`); `--emit-header-prefix P` puts P before every name of the header.
- An effect that the word's code does not bear out is an error
  (`c-header-effect`).
- A word that compile-time code added to the program has a function when it is marked `preserve`.
- Private words, macros and `extern`s have no function. Nor do words that take or leave
  a number of cells that varies, whose effect is not known (a recursive word without an
  effect above it) or that have an `R:` effect: a comment in the header names them.
- Any thread may call: a thread of C's gets data and return stacks of its own at its
  first call, which a later thread uses again when it has ended. A function may call C
  that calls the library again. An L2 program, or another L2 library, may be the caller.
- Beside the functions, only the weak symbols `dstack`, `dstack_top`, `sys_argc` and
  `sys_argv` are visible from outside, so a program can link several such libraries,
  static ones too.

## A Python module

`l2 python FILE.sl [DIR]` makes a Python module of a library's words: `NAME.py` and `libNAME.so`. With
the `geo.sl` from above, `l2 python geo.sl` and then

```python
import geo

geo.area(3, 4)                  # 12.0
geo.divmod(7, 2)                # (3, 1)
p = geo.Point(x=3, y=4)
geo.Point_len2(p)               # 25
p.len2()                        # the same: a word T.NAME is a method of the class T
```

The module needs Python 3.8 or later and nothing else; it calls the library through `ctypes`. Each
function has the types of the word's effect, and the comment above the word is its description
(`help(geo)`).

| L2 | Python |
|---|---|
| `int`, `type Fd int` | an `int`; one that does not fit in 64 bits is an `OverflowError` |
| `float`, `bool` | `float`, `bool` |
| `str` | takes a `str` (given as UTF-8) or bytes; gives a `str`. Bytes that are no UTF-8 come through both ways, as `os.fsdecode` has them |
| `List(int)`, `List(float)`, `List(str)`, ... | a list, copied; when the word changes its list, the one it was given changes too |
| a struct | a class with its fields: `geo.Point(x=3, y=4)` makes one, and what a word gives is the library's own, not a copy |
| an enum, bits | an `IntEnum`, an `IntFlag` |
| `ptr`, a variant, a map | the address, an `int`; `ptr` takes bytes, a `bytearray` and the like too |
| `Err` as the last output | none: an error is an exception, `FileNotFoundError` and so on for the system's, `L2Error` with its `code` for others |
| `NAME:T\|0` | `None` for 0 |
| several outputs | a tuple |
| a `const` | a name with the value |

- What a word throws ([except.sl](../../stdlib/except.sl)) and does not catch is an exception too. What ends the program,
  `die`, a division by zero or a bad address, ends Python.
- A text or a list that is `own` in the effect is freed once it has been read. A struct that is `own` is yours: give it
  to the word that frees it. A word that takes something `own` takes only what the module gave you: for
  another it is a `TypeError`, as it is for one given away already.
- A text or a list is there for the word only while it runs. One that keeps an address of it needs a copy of its own.
- Names Python has for itself get a `_` at the end (`from_`, `len_`). Words that take or leave code have
  no function; a comment in the module names them.
- Python's other threads run while a word does.

The module is written by a plugin, [plugins/python.sl](../../stdlib/plugins/python.sl): `l2s -p python geo.sl
--artifact shared --c-abi --emit-header`. One for another language can be made the same way, from
what `ct-program-c-functions` ([compile-time API](compile_time_api.md)) tells of the functions.
