# Calling C

An L2 program can call any C function the linker can find: libc's, libm's, or
your own library's. This tutorial covers declaring functions with `extern`,
passing strings, numbers, buffers and structs, getting C's errors, reading a C
header with `cimport`, letting C call L2 words with `callback`, and linking. The
rules in short are in the [language reference](../reference/c.md#extern).

The commands below use `selfhost/l2s`, the compiler `./build.sh` builds (`l2s` once
installed).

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

A string literal pushes its address and length, and the bytes end with a NUL, so
`"-17" drop` leaves exactly the `const char*` C wants.

The raw form only counts: `extern getpid 0 1` takes no argument and returns one
cell; every argument is passed as an integer. Use it for functions that take and
return only integers and pointers, when you do not want to write the prototype.

## Numbers: integers and doubles

libm's functions take and return doubles. Declare them with `double` (or `float`),
and the cells go through the `xmm` registers:

```l2
import stdlib.sl
import float.sl

extern double hypot(double x, double y)
extern double pow(double x, double y)
extern float sqrtf(float x)

word main
  3.0 4.0 hypot fputln              # 5.000000
  2.0 10.0 pow float>int puti cr    # 1024
  2.0 sqrtf fputln                  # 1.414214
  0
end
```

```output
5.000000
1024
1.414214
```

A `float` parameter gets the cell's double narrowed to single precision, and a
`float` result comes back widened to a double, so `sqrtf` and `strtof` work as
`sqrt` and `strtod` do. Pass `3.0`, not `3`: the integer 3 is a cell holding 3,
whose bits as a double are a tiny denormal number, and C gets that. The raw form
of `extern` passes everything in integer registers, so a function taking doubles
needs the C form.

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

Declared as `long`, `strncmp`'s -1 would come back as 4294967295 (the upper 32
bits are whatever the register held), and `0 <` would be false.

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

## Strings and buffers

A string literal ends with a NUL, but a string made at run time, or a piece of
another string, does not have to. C reads a `const char*` up to the first 0 byte,
so it reads past the end of such a string. Copy it into memory with a 0 after it:

```l2
import stdlib.sl

extern int strcasecmp(const char* a, const char* b)

# slice>cstr [*, addr | len] -> [* | ptr]: a copy with a NUL after it
# (free it with len 1 + free)
word slice>cstr
  dup 1 + alloc                   # addr len buf (alloc's memory is zeroed)
  -rot memcpy drop                # buf
end

word main
  "abc,def" drop 3                          # the field "abc": no NUL after it
  over "ABC" drop strcasecmp 0 == puti cr   # 0: C read on, to "abc,def"
  slice>cstr                                # a copy that ends with a NUL
  dup "ABC" drop strcasecmp 0 == puti cr    # 1
  4 free
  0
end
```

```output
0
1
```

(C's `strcmp` would do here too, but an `extern` named `strcmp` would replace the
stdlib's own `strcmp` word, which compares two L2 strings: see
[One name, one function](#one-name-one-function).)

A function that writes into a buffer gets memory from `alloc`, and its result says
how much it wrote. `snprintf` returns the length of what it wrote, so the buffer's
address and that length are an L2 string:

```l2
import stdlib.sl

extern int snprintf(char* buf, long size, const char* fmt, ...)

word main
  64 alloc                                          # a buffer for C to write into
  dup 64 "%s=%d" drop "width" drop 80 2 snprintf    # buf count
  over swap puts                                    # buf, as a string of count bytes
  64 free
  0
end
```

```output
width=80
```

An output parameter (`char**`, `int*`, ...) is the address of memory C writes
into. `strtol` stores where the number ended through its `char** end`:

```l2
import stdlib.sl

extern long strtol(const char* s, char** end, int base)

word main
  8 alloc                             # a cell for strtol's end pointer
  "123abc" drop over 10 strtol        # cell 123
  puti cr                             # 123
  dup @ dup strlen puts               # the rest of the text: abc
  8 free
  0
end
```

```output
123
abc
```

## Variadic functions and C's output

For a variadic function, push the number of extra arguments last, on top; it
must be a literal number written right before the call (`2 snprintf` above):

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

The extra arguments are passed as integers, so `%f` does not work: C reads a
double from `xmm0`, where the cell is not. Format a double with `float.sl`'s
`f>str` or `fput` instead.

C's `printf` writes into stdio's buffer, while L2's output words write at once,
and an L2 program does not flush C's buffers when it exits: call `fflush` (with 0,
all streams) after printing, or build with `--libc`, which lets the C library
start the program and run its exit handlers, so the buffers are flushed at exit
(and `atexit` works). Without either, output printed by C can come out after
output L2 printed later, or not at all.

## C's errors: `errno`

A libc function that fails usually returns -1 or a null pointer and leaves the
reason in `errno`. `errno` is a C `int` in thread-local memory; libc's
`__errno_location` gives its address:

```l2
import stdlib.sl

extern void* fopen(const char* path, const char* mode)
extern int* __errno_location()
extern char* strerror(int errnum)

word main
  "/no/such/file" drop "r" drop fopen     # 0: it failed
  0 == if
    __errno_location @ 0xffffffff band    # errno: an int, 4 bytes of the cell
    dup puti ": " write_buf
    strerror dup strlen puts
  end
  0
end
```

```output
2: No such file or directory
```

`@` reads 8 bytes, so the mask keeps the `int`'s 4. Read `errno` right after the
failing call: any later C call may change it. (The stdlib's own system calls,
`syscall.open` and the rest, return the negated error number instead and do not
touch `errno`.)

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
memory laid out by the `cstruct`, from `NAME.size alloc`. A `cstruct` has
`@` and `!` words for the fields of every C number type (`Stat.st_mode@` reads an
`unsigned int`'s 4 bytes), `[]` words for its arrays (`p i Msg.data@[]`) and the
fields of a struct in it by their path (`Stat.st_mtim.tv_sec@`).

## One name, one function

An extern is a word like any other, and has priority 1, above an ordinary word's 0.
Declaring `extern free 1 0` or `extern long strlen(const char* s)` after
`import stdlib.sl` replaces the stdlib's `free` or `strlen` everywhere, also inside
the stdlib, which then calls C's function with its own arguments. The compiler
says so with a note such as `[note] word strcmp: using priority 1 over 0`. And
two declarations of the same C function are two candidates: the newer one wins, so
two headers or files declaring one function differently leave only the last
declaration for every caller. Give such declarations their own names with
`cimport ... as`.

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
selfhost/l2s prog.sl -L. -lgeom -o prog                # libgeom.so
LD_LIBRARY_PATH=. ./prog
selfhost/l2s prog.sl -l ./libgeom.a -o prog            # the static library
```

The options can also live in the source, in a `flags` line at the top:
`flags "-L. -lgeom"`. libc is linked by itself when the program calls a function
declared in C form (and libm for one that takes or returns a `double` or
`float`); a program whose externs are all raw needs `-lc`.

A program that links a shared library from a directory the loader does not search
fails at start with `cannot open shared object file`: set `LD_LIBRARY_PATH`,
install the library where the loader looks, or link the static library.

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

The word must take exactly the arguments and leave exactly the one result the
signature says: C does not look at the data stack, so a callback that leaves an
extra cell, or takes one too many, corrupts it for the code after the C call.

A callback is called while the program is inside a C call it made (as here, from
`qsort`), or from a signal handler that interrupted L2 code; the stdlib's
`signal_handle` (`stdlib/process.sl`) installs a callback word as a handler.
Callbacks run in a built program, and so under `--ct-run-main` and `--script`, which
build the program and run it. Code the compiler runs at compile time (a `compile-time` word, a
macro) makes its C calls in a helper process, where a callback's address means
nothing: C that calls it stops the helper (the error is `the helper calling C
functions at compile time stopped`).

## Common mistakes

- A string literal pushes two cells. A `const char*` parameter takes one: write
  `"text" drop`. Without the `drop`, C gets the length as the pointer and the
  arguments after it shift by one.
- An integer where C wants a double (`3` for `3.0`) passes the integer's bits as
  a double.
- A result declared wider than it is (`long` for an `int`) keeps garbage in the
  upper bits; one declared narrower loses bits.
- Output from `printf` and the like needs `fflush` or `--libc`.
- An `extern` with the name of a stdlib word replaces that word for the whole
  program, stdlib included.

## Next steps

- [embedding.md](embedding.md) goes the other way: C and Python programs that
  compile and run L2 through libl2.
- The [reference](../reference/c.md#extern) lists every C type name `extern` takes.
