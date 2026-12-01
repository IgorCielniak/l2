# Calling C

An L2 program can call any C function the linker can find: libc's, libm's, or
your own library's. This tutorial covers declaring functions with `extern`,
passing strings, numbers and structs, reading a C header with `cimport`, letting
C call L2 words with `callback`, and linking. The rules in short are in the
[language reference](../reference.md#extern).

## Declaring a function

The C form of `extern` copies the C prototype:

```l2
import stdlib.sl
import float.sl

extern long labs(long n)
extern int atoi(const char* s)
extern double atof(const char* s)

word main
  -42 labs puti cr                          # 42
  "-17" drop atoi puti cr                   # -17
  "2.5" drop atof 4.0 f* float>int puti cr  # 10
  0
end
```

```output
42
-17
10
```

The arguments are taken from the data stack in C order, the first one deepest,
and the result is pushed. The types decide the registers: integers and pointers
go in `rdi`, `rsi`, `rdx`, `rcx`, `r8`, `r9`, doubles in `xmm0`-`xmm7`, the rest on
the native stack, as the SysV ABI says. A double is a cell holding its IEEE bit
pattern, so `2.5`, `atof`'s result and `stdlib/float.sl`'s words (`f+`, `f*`,
`int>float`, `float>int`, `fputln`, ...) work together.
A `float` parameter gets the cell's double narrowed to single precision, and a
`float` result comes back widened to a double, so `sqrtf` and `strtof` work as
`sqrt` and `strtod` do.

A string literal pushes its address and length, and the bytes end with a NUL, so
`"-17" drop` leaves exactly the `const char*` C wants. For a string built at run
time, make sure it ends with a 0 byte.

The raw form only counts: `extern getpid 0 1` takes no argument and returns one
cell; every argument is passed as an integer.

## Results

A function declared `void` pushes nothing; any other pushes its result as one
cell. A result narrower than 64 bits is extended by its declared type, since the
ABI leaves the bits above it undefined: an `int`, `short`, `char` or `intN_t` is
sign-extended (a negative `int` is a negative cell), an unsigned type or `bool` is
zero-extended. So declare the type the C function really returns:

```l2
import stdlib.sl

extern int strncmp(const char* a, const char* b, long n)

word main
  "abc" drop "abd" drop 3 strncmp 0 < puti cr   # 1: negative
  "b" drop "a" drop 1 strncmp 0 > puti cr       # 1: positive
  0
end
```

```output
1
1
```

A function returning a pointer to a C string gives its address; the stdlib's
`strlen` counts the bytes up to the NUL, which makes it an L2 string:

```l2
import stdlib.sl

extern char* strerror(int errnum)

word main
  2 strerror            # the message for ENOENT
  dup strlen puts
  0
end
```

```output
No such file or directory
```

## Variadic functions and C's output

For a variadic function, push the number of extra arguments last, on top; it
must be a literal number written right before the call:

```l2
import stdlib.sl

extern int printf(const char* fmt, ...)
extern int fflush(void* stream)

word main
  "%s has %d letters\n" drop "word" drop 4 2 printf drop
  0 fflush drop
  0
end
```

```output
word has 4 letters
```

The extra arguments are passed as integers. C's `printf` writes into stdio's
buffer, while L2's output words write at once, and an L2 program does not flush
C's buffers when it exits: call `fflush` (with 0, all streams) after printing, or
build with `--libc`, which lets the C library start the program and run its exit
handlers, so the buffers are flushed at exit (and `atexit` works).

## Structs

A `cstruct` has the layout C gives the same struct. A function taking a struct by
value takes the address of one on the data stack; a function returning a struct
gets new memory (as from `alloc`), copies the result into it and pushes its
address, which you free with `NAME.size free`:

```l2
import stdlib.sl

cstruct LDiv
  cfield quot long
  cfield rem long
end

extern struct LDiv ldiv(long numer, long denom)

word main
  17 5 ldiv                   # a new LDiv
  dup LDiv.quot@ puti cr      # 3
  dup LDiv.rem@ puti cr       # 2
  LDiv.size free
  0
end
```

```output
3
2
```

A struct pointer (`struct timespec*`) is an ordinary pointer: pass the address of
memory laid out by the `cstruct`.

## One name, one function

An extern is a word like any other, and has priority 1, above an ordinary word's 0.
Declaring `extern free 1 0` or `extern long strlen(const char* s)` after
`import stdlib.sl` replaces the stdlib's `free` or `strlen` everywhere, also inside
the stdlib. And two declarations of the same C function are two candidates: the
newer one wins, so a variadic `printf` declared after `import float.sl` replaces
`float.sl`'s two-argument one, which `fputln` was written for. Give such
declarations their own names with `cimport ... as`.

## Reading a header: `cimport`

`cimport` reads a C header through the C compiler's preprocessor (`cc -E`) and
declares its functions as externs, its structs and unions as `cstruct` and
`cunion`, and its enum constants and integer `#define`s as constants. Everything
it declares has priority -1, so it never replaces your words or the stdlib's.
With `as`, the names get a prefix:

```l2
import stdlib.sl

cimport "/usr/include/stdlib.h" as c

word main
  -5 c.labs puti cr           # 5
  16 c.malloc                 # C's malloc and free, not the stdlib's
  dup 0 != puti cr            # 1
  c.free
  0
end
```

```output
5
1
```

A struct passed by value must be written `struct NAME` in the header: a typedef
name (`typedef struct { ... } Vec;` used as `Vec`) is not resolved in function
signatures and is passed as an 8-byte integer.

## Your own C library

Given `geom.c`:

```c
long add3(long a, long b, long c) { return a + b + c; }
```

build it as a shared or a static library:

```bash
cc -shared -fPIC -o libgeom.so geom.c                 # shared
cc -c -o geom.o geom.c && ar rcs libgeom.a geom.o     # static
```

declare the function:

```l2
import stdlib.sl

extern long add3(long a, long b, long c)

word main
  1 2 3 add3 puti cr
  0
end
```

and link it with `-l` (a name, or a path to a `.so` or `.a`) and `-L` for the
directory to search:

```bash
python3 main.py prog.sl -L. -lgeom -o prog          # libgeom.so
LD_LIBRARY_PATH=. ./prog
python3 main.py prog.sl -l ./libgeom.a -o prog      # the static library
./build/l2c prog.sl -l ./libgeom.a -o prog          # the same with l2c
```

The options can also live in the source, in a `flags` line at the top:
`flags "-L. -lgeom"`. libc is linked by itself when the program calls a function
declared in C form (and libm for one that takes or returns a `double` or
`float`); a program whose externs are all raw needs `-lc`.

## C calling L2: `callback`

`callback` gives an L2 word a C entry point. `NAME.cb` pushes the address of a C
function with the declared signature; when C calls it, its arguments are pushed in
C order (the first deepest), the word runs on the program's stacks, and the top
cell is returned. Here `qsort` sorts a list of cells with an L2 comparison:

```l2
import stdlib.sl

extern void qsort(void* base, long n, long size, void* cmp)

# qsort's comparison: [*, a_ptr | b_ptr] -> [* | order]
word by-value @ swap @ swap - end
callback int by-value(const void* a, const void* b)

word main
  [ 5 3 9 1 7 ]                       # a list: its length, then the cells
  dup 8 + over @ 8 by-value.cb qsort  # base n size cmp
  dup 8 + over @ for                  # print the cells in order
    dup @ puti " " write_buf 8 +
  end drop cr
  dup @ 1 + 8 * free
  0
end
```

```text
1 3 5 7 9
```

A callback is called while the program is inside a C call it made (as here, from
`qsort`), or from a signal handler that interrupted L2 code; the stdlib's
`signal_handle` (`stdlib/process.sl`) installs a callback word as a handler.
Callbacks run only in native code: the compile-time VM, which runs `main` for
`l2c --ct-run-main` and for `L2_CT_RUN_VM=1`, cannot hand C a word.
