# Calling C

An L2 program can call any C function: those of the C library, or of a library you link.
This tutorial calls a few functions of C's library, then uses a small library of our own:
its header, its structs, and a function of it that calls back into L2.

The exact rules are in the [reference](../reference/c.md).

## Declaring a function

`extern` takes the C prototype:

```l2
import stdlib.sl
import float.sl

extern long labs(long n)
extern int atoi(const char* s)
extern double hypot(double x, double y)

word main
    -42 labs puti cr
    "17" drop atoi puti cr
    3.0 4.0 hypot fputln
    0
end
```

```output
42
17
5.000000
```

The arguments are on the stack in the order of C. The result, if there is one, is one cell.
The types matter:

- `double` and `float` take an L2 float: `3.0`, not `3`. The compiler warns when the
  [kind](kinds.md) is wrong.
- A result narrower than 64 bits is made a full cell by its type. So write the type the C
  function really has. A function that returns `int`, declared as `long`, gives 4294967295
  where it means -1.
- A C string is one cell, an L2 string two. `"17" drop` drops the length.

You need no option for functions of the C library or its math library. `extern` replaces a
word of the same name in the whole program, also in the standard library, and the compiler
prints a note. For C's own `free` or `strlen` use `cimport ... as` (below), which gives the
names a prefix.

### Try it: a function of C's

<!-- exercise: declare -->

`root3` uses `cbrt` of C's math library, which leaves the number that gives x when it is
multiplied by itself twice. But nobody has declared it. In C it is
`double cbrt(double x);`.

```l2 start
import stdlib.sl
import float.sl

# declare cbrt here

[* | float] -> [* | r:float]
word root3 cbrt end
```

```l2 tests
import test.sl

test "of 27 and of 1000"
  27.0 root3 3.0 0.0001 assert-float~
  1000.0 root3 10.0 0.0001 assert-float~
end
```

<details>
<summary>Hints</summary>

1. `extern` and the line as C has it, without the `;`. `labs` above is written like this.
2. `extern double cbrt(double x)`

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import float.sl

extern double cbrt(double x)

[* | float] -> [* | r:float]
word root3 cbrt end
```

Worth keeping: the prototype tells the compiler where the arguments go. Copy it from the manual page,
and do not guess.

</details>

## Strings

C reads a string up to a 0 byte. String literals and the strings of `str.sl` and `strbuf.sl`
have one after their end. A *part* of a string has not, and C reads on:

```l2
import stdlib.sl
import str.sl

extern int atoi(const char* s)

word main
    "12345" drop 2 let part:str in          # "12", a part of "12345"
        part.ptr atoi puti cr               # C sees all of it
        part str_copy let copy:str in
            copy.ptr atoi puti cr
            copy str_free
        end
    end
    0
end
```

```output
12345
12
```

`str_copy` makes a new string, with the 0. The other way round, `strlen` counts the bytes of
a C string, and address and length are an L2 string:

```l2
import stdlib.sl

extern char* getcwd(char* buf, long size)
extern char* setlocale(int category, const char* name)

word main
    4096 alloc let buf in                           # memory for C to write into
        buf 4096 getcwd 0 == if "no directory" puts end
        buf u8@ putc cr                             # its first character
        buf 4096 free
    end
    0 0 setlocale dup strlen puts                   # a string that C keeps
    0
end
```

```output
/
C
```

Who frees what is C's rule, not L2's: read the manual of the function. Memory of C's `malloc`
goes back with C's `free`.

### Try it: a part of a text

<!-- exercise: year -->

`year` shall leave the first four digits of a date such as "2026-12-28" as a number. With
"20261228" it takes too much, because C reads up to a 0 byte. Mend it.

```l2 start
import stdlib.sl
import str.sl

extern int atoi(const char* s)

[* | date:str] -> [* | y:int]
word year
  let date:str in date.ptr atoi end
end
```

```l2 tests
import test.sl

test-each "year" ( "2026-12-28" 2026 ) ( "20261228" 2026 ) ( "1999" 1999 )
  let date:str want in date year want assert= end
end

test "nothing is left on the heap"
  halloc_count "20261228" year drop halloc_count swap - 0 assert=
end
```

<details>
<summary>Hints</summary>

1. The first four bytes are the string `date.ptr 4`. `str_copy` makes a new string of them,
   with a 0 after it.
2. `date.ptr 4 str_copy let part:str in part.ptr atoi part str_free end`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import str.sl

extern int atoi(const char* s)

[* | date:str] -> [* | y:int]
word year
  let date:str in
    date.ptr 4 str_copy let part:str in
      part.ptr atoi
      part str_free
    end
  end
end
```

Worth keeping: a part of a string has no 0 after it. Copy it before you give it to C.

</details>

### Try it: where is it

<!-- exercise: where -->

`where` shall leave at which byte of a text the first c is, or -1 when there is none. Use C's
`strchr`. It leaves the *address* of the byte, or 0. There is only the effect yet. Write the
whole word.

```l2 start
import stdlib.sl

extern char* strchr(const char* s, int c)

[*, text:str | c:int] -> [* | i:int]
```

```l2 tests
import test.sl

test-each "where" ( "hello" 'l' 2 ) ( "hello" 'h' 0 ) ( "hello" 'x' -1 )
  let text:str c want in text c where want assert= end
end
```

<details>
<summary>Hints</summary>

1. C wants the text's address and the byte: `text.ptr c strchr`. Name the result.
2. Two cases: 0 means -1. Else the difference of the two addresses: `p text.ptr -`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl

extern char* strchr(const char* s, int c)

[*, text:str | c:int] -> [* | i:int]
word where
  let text:str c in
    text.ptr c strchr let p in
      p if p text.ptr - else -1 end
    end
  end
end
```

Worth keeping: 0 is C's "there is none" for an address. Ask before you count with it.

</details>

## Functions with any number of arguments

For `printf` and its like, push the number of *extra* arguments last. It has to be a number
written there:

```l2
import stdlib.sl

extern int snprintf(char* buf, long size, const char* fmt, ...)

word main
    64 alloc let buf in
        buf 64 "%s=%d" drop "width" drop 80 2 snprintf let n in
            buf n puts
        end
        buf 64 free
    end
    0
end
```

```output
width=80
```

The extra arguments are passed as whole numbers, so `%f` does not work. `fmt.sl`'s `sprintf`
formats floats.

C's `printf` keeps its output in a buffer, and an L2 program ends without writing it. Call
`fflush` with 0, or build with `--libc`: then the C library starts and ends the program.

### Try it: a colour in hex

<!-- exercise: colour -->

`255 128 0 colour` shall leave "#ff8000", as a new string. C's `snprintf` writes it: the format
is "#%02x%02x%02x", and with its 0 the text has 8 bytes.

```l2 start
import stdlib.sl
import str.sl

extern int snprintf(char* buf, long size, const char* fmt, ...)

[*, r:int, g:int | b:int] -> [* | s:str]
word colour
  8 alloc let r g b buf in
    # your code goes here
    buf 0 str_copy
    buf 8 free
  end
end
```

```l2 tests
import test.sl

test-each "colour" ( 255 128 0 "#ff8000" ) ( 1 2 3 "#010203" )
  let r g b want:str in r g b colour let s:str in s want assert-str= s str_free end end
end
```

<details>
<summary>Hints</summary>

1. After the buffer, its size and the format come the three numbers, and last *how many* extra
   ones there are: 3. The format's length is dropped.
2. `buf 8 "#%02x%02x%02x" drop r g b 3 snprintf` leaves how long the text is. That is what
   `buf N str_copy` needs in the place of 0.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import str.sl

extern int snprintf(char* buf, long size, const char* fmt, ...)

[*, r:int, g:int | b:int] -> [* | s:str]
word colour
  8 alloc let r g b buf in
    buf 8 "#%02x%02x%02x" drop r g b 3 snprintf let n in
      buf n str_copy
    end
    buf 8 free
  end
end
```

Worth keeping: for a function with `...` the number of extra arguments comes last, on top of them.

</details>

## Errors: `errno`

When a C function fails, the reason is in `errno`. `__errno_location` gives its address, and
it is an `int`, 4 bytes:

```l2
import stdlib.sl
import errno.sl

extern ptr fopen(const char* path, const char* mode)
extern int* __errno_location()

word main
    "/no/such/file" drop "r" drop fopen 0 == if
        __errno_location @ 0xffffffff band strerror puts
    end
    0
end
```

```output
No such file or directory
```

Read it at once: the next call may change it. In C the number is above 0, and an `Err` of L2 is
below it: `__errno_location i32@ neg as Err` makes one of it, which a word can leave for its caller
([errors.md](errors.md)). `strerror` takes both. L2's own words and system calls do not use `errno`.

## A library

Now a library of our own. This is its header:

<!-- file: geom.h -->

```c
struct Point { double x, y; };
enum Shape { SHAPE_LINE, SHAPE_BOX };

double distance(struct Point a, struct Point b);
const char *shape_name(enum Shape s);

/* calls fn for each corner of the box between two points */
void each_corner(struct Point *box, void (*fn)(int n, double x, double y));
```

<!-- file: geom.c -->

```c
#include "geom.h"
#include <math.h>

double distance(struct Point a, struct Point b) { return hypot(a.x - b.x, a.y - b.y); }

const char *shape_name(enum Shape s) { return s == SHAPE_BOX ? "box" : "line"; }

void each_corner(struct Point *box, void (*fn)(int n, double x, double y)) {
    fn(0, box[0].x, box[0].y);
    fn(1, box[1].x, box[0].y);
    fn(2, box[1].x, box[1].y);
    fn(3, box[0].x, box[1].y);
}
```

`cimport` reads the header, so you need not write any `extern`. It declares the functions,
the structs and the constants, here with `geom.` before each name. (It runs `cc -E` on the
header, so it needs a C compiler.)

<!-- file: corners.sl -->

```l2
# docs:skip-check (needs the library built below)
flags "-L. -lgeom -lm"

import stdlib.sl
import float.sl
import fmt.sl
cimport "./geom.h" as geom

[*, n:int, x:float | y:float] -> [*]
word on-corner
    let n:int x:float y:float in n x y "corner %d: %.1f, %.1f\n" printf end
end
callback void on-corner(int n, double x, double y)

word main
    geom.Point.size 2 * alloc as geom.Point let box in
        box 1.0 geom.Point.x!  box 1.0 geom.Point.y!
        box 1 geom.Point.[] let far in
            far 4.0 geom.Point.x!  far 5.0 geom.Point.y!
            box far geom.distance "distance %.2f\n" printf
        end
        box on-corner.cb geom.each_corner
        box geom.Point.size 2 * free
    end
    geom.SHAPE_BOX geom.shape_name dup strlen puts
    0
end
```

```bash
cc -c geom.c && ar rcs libgeom.a geom.o
l2s corners.sl -o corners
./corners
```

```text
[info] built corners
distance 5.00
corner 0: 1.0, 1.0
corner 1: 4.0, 1.0
corner 2: 4.0, 5.0
corner 3: 1.0, 5.0
box
```

What happens there:

- `flags` at the top holds options of the compiler: look for libraries in this directory
  (`-L.`), and link `libgeom` and the math library, which `geom.c` uses. You can give them
  on the command line too.
- A C struct has the words of a [struct](structs.md): `geom.Point.x!`, `geom.Point.size`.
  A function that takes a struct *by value*, as `distance` does, gets its address from you.
  The compiler copies it. One that returns a struct gives you the address of new memory:
  free it with `NAME.size free`.
- `callback` makes an L2 word callable from C. `on-corner.cb` is the C function. C's
  arguments come on the stack in their order. The word must take all of them, and leave one
  value, or none for `void`.

With a shared library (`cc -shared -fPIC -o libgeom.so geom.c`) nothing changes in the
program. But the system has to find the library when the program starts: set
`LD_LIBRARY_PATH`, or install it.

Without a header, write the struct yourself, with the types of C:

```l2
import stdlib.sl

cstruct LDiv
    cfield quot long
    cfield rem long
end

extern struct LDiv ldiv(long a, long b)

word main
    17 5 ldiv let d in
        d LDiv.quot@ puti " " write_buf d LDiv.rem@ puti cr
        d LDiv.size free
    end
    0
end
```

```output
3 2
```

## A result by its address: `&x`

A C function has one result. For a second one it often takes an address, and writes there.
`double modf(double x, double* whole)` splits a number: its result is the part after the
point, and the part before it goes to the address `whole`. A local has such an address:
`&whole` is the address of the cell the `let` name `whole` stands for.

```l2
import stdlib.sl
import float.sl

extern double modf(double x, double* whole)

word main
    0.0 let whole:float in
        3.75 &whole modf fputln
        whole fputln
    end
    0
end
```

```output
0.750000
3.000000
```

After the call `whole` has what C wrote. Two things to know:

- The address is good only inside the `let` block. After its `end` the cell is used for something
  else, and the compiler warns when the address is still on the stack there.
- A cell has 8 bytes, and so have C's `long`, `double` and pointers. An `int*` gets 4 bytes: start the
  local with 0 and read it with `&n i32@`, so that a number below 0 is right too.

The same works between words of your own: `17 5 &q &r divmod`, where the word stores with `!`.

### Try it: two answers

<!-- exercise: hex -->

`strtol` reads a number at the start of a text, and stores at `end` the *address* where it stopped.
`"ff rest" read-hex` shall leave the number, 255, and how many characters it had, 2.

```l2 start
import stdlib.sl
import str.sl

extern long strtol(const char* text, char** end, int base)

[*, text:ptr | len:int] -> [*, n:int | used:int]
word read-hex
  drop 0 let text stop in
    0 0
  end
end
```

```l2 tests
import test.sl

test-each "numbers" ( "ff rest" 255 2 ) ( "10" 16 2 ) ( "7fff,1" 32767 4 ) ( "-a" -10 2 )
  let text:str n used in text read-hex used assert= n assert= end
end

test "no number"
  "zz" read-hex 0 assert= 0 assert=
end
```

<details>
<summary>Hints</summary>

1. C writes into the local `stop` when you give its address: `text &stop 16 strtol`.
2. After the call `stop` is an address in the text.
3. The address where it stopped, less the one where the text begins: `stop text -`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import str.sl

extern long strtol(const char* text, char** end, int base)

[*, text:ptr | len:int] -> [*, n:int | used:int]
word read-hex
  drop 0 let text stop in
    text &stop 16 strtol
    stop text -
  end
end
```

Worth keeping: `type**` in a C declaration mostly means: give me the address of a cell, and I put a
pointer in it. `&x` is such an address.

</details>

## Exercises

1. Sort an array of cells with C's `qsort`:
   `void qsort(void* base, long n, long size, void* compare)`. The comparison gets the
   *addresses* of two elements.
2. Write `env` (`[* | name:str] -> [* | value:str]`) with C's `getenv`. It returns 0 when the
   variable is not set. Then give an empty string.

### Solutions

```l2
import stdlib.sl
import str.sl

extern void qsort(void* base, long n, long size, void* compare)
extern char* secure_getenv(const char* name)

[*, a:ptr | b:ptr] -> [* | any]
word by-value let a b in a @ b @ - end end
callback int by-value(const void* a, const void* b)

[* | name:str] -> [* | value:str]
word env
    str_copy let name:str in
        name.ptr secure_getenv let value in
            name str_free
            value 0 == if "" else value dup strlen end
        end
    end
end

word main
    3 cells alloc let a in
        a 30 !  a 8 + 10 !  a 16 + 20 !
        a 3 8 by-value.cb qsort
        a 3 put_cells
        a 3 cells free
    end
    "NO_SUCH_VARIABLE" env nip puti cr
    0
end
```

```output
10 20 30
0
```

(`secure_getenv` is `getenv` for a normal program. An `extern` named `getenv` would replace
L2's own.)

## Next steps

- [Embedding L2](embedding.md): C and Python programs that run L2.
- [A C library written in L2](c_library.md): the other direction, a library that C programs
  link. [The reference](../reference/c.md#a-librarys-c-header) has all its rules.
- [Function pointers](../reference/c.md#function-pointers): calling a C function by its address.
- `--linker cc` and `--linker ld` link with the tools of your system instead of the
  compiler's own linker.
