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
        buf c@ putc cr                              # its first character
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

Read it at once: the next call may change it. The system calls of L2 (`syscall.open`) do not
use it. They return the negative number.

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

word by-value let a b in a @ b @ - end end
callback int by-value(const void* a, const void* b)

#env [* | name:str] -> [* | value:str]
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
