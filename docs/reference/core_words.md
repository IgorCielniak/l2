# Core runtime words

The words every program has. (Part of the [language reference](README.md).)

- [Stack](#stack)
- [Return stack](#return-stack)
- [Arithmetic](#arithmetic)
- [Comparison and logic](#comparison-and-logic)
- [Memory](#memory)
- [System and control](#system-and-control)
- [Input and output](#input-and-output)
- [Strings](#strings)

These are the words of `stdlib/core/core.sl`, `core/mem.sl` and `core/io.sl`, which
`import stdlib.sl` brings in. `l2s --docs` lists them and the rest of the stdlib
(see [Standard library modules](stdlib.md)), each with its comment.

An effect says what a word takes and leaves, the top of the stack last
([Stack effects](definitions.md#stack-effects)): `swap` takes `a` and `b`, with `b` on top, and
leaves `b` and `a`. In the tables `own` marks memory the caller has to free, `tmp` a result that
a later call overwrites, and `err:Err` the error of a word that can fail, 0 when all went well.

```l2
import stdlib.sl

word main
  3 4 over + * puti cr           # 3 4 3, 3 7, 21
  10 3 2dup / puti " " write_buf % puti cr
  "hello" dup puti " " write_buf puts
  0
end
```

```output
21
3 1
5 hello
```

## Stack

| Word | Effect |
|---|---|
| `dup` | `[* \| a] -> [*, a \| a]` |
| `drop` | `[* \| any] -> [*]` |
| `ignore` | `[* \| any] -> [*]`: `drop`, for an error (or another must-use result) dropped on purpose: one cell, the values under it stay |
| `swap` | `[*, a \| b] -> [*, b \| a]` |
| `over` | `[*, a \| b] -> [*, a, b \| a]` |
| `rot` | `[*, a, b \| c] -> [*, b, c \| a]` |
| `-rot` | `[*, a, b \| c] -> [*, c, a \| b]` |
| `nip` | `[*, a:any \| b] -> [* \| b]` |
| `tuck` | `[*, a \| b] -> [*, b, a \| b]` |
| `2dup` | `[*, a \| b] -> [*, a, b, a \| b]` |
| `2drop` | `[*, a:any \| b:any] -> [*]` |
| `2swap` | `[*, a, b, c \| d] -> [*, c, d, a \| b]` |
| `2over` | `[*, a, b, c \| d] -> [*, a, b, c, d, a \| b]` |
| `3dup`, `4dup` | copy the top three, four cells |
| `pick` | `[* \| n:int] -> [* \| any]`: the cell n below the top (`0 pick` is `dup`) |
| `depth` | `[*] -> [* \| n:int]`: the number of cells on the data stack the code runs on (below 0 after the stack underflowed) |

`depth`, core/mem.sl's `stack_bounds` and `is_stack_addr?` measure the data stack
the code runs on: the thread's own, or the one a coroutine runs on.
A library that runs code on a data stack of its own (gen.sl's generators and
async.sl's tasks do, and so may a program's own coroutines) says so with
core/mem.sl's `stack_bounds_set [*, low:ptr | high:ptr] -> [*]` when it switches to that
stack, and when it switches back it sets what `stack_bounds` gave before
(`0 0` is the thread's own). The bounds are kept per thread, and a `throw`
caught outside a generator puts back the ones of the `try`.

## Return stack

| Word | Effect |
|---|---|
| `>r` | `[* \| any] -> [*]  R: [*] -> [* \| any]`: move a cell to the return stack |
| `r>` | `[*] -> [* \| any]  R: [* \| any] -> [*]`: move it back |
| `r@` | `[*] -> [* \| any]  R: [* \| a] -> [* \| a]`: copy the top of the return stack (the `for` counter) |
| `rdrop` | `[*] -> [*]  R: [* \| any] -> [*]`: drop the top of the return stack |
| `rswap` | `[*] -> [*]  R: [*, a \| b] -> [*, b \| a]`: swap the top two return stack cells |
| `rpick` | `[* \| n:int] -> [* \| any]  R: [*, n ... \| a] -> [*, n ... \| a]`: the return stack cell n below the top (`0 rpick` is `r@`) |

## Arithmetic

| Word | Effect |
|---|---|
| `+` `-` `*` | `[*, a:any \| b:any] -> [* \| c:any]`, wrapping at 64 bits |
| `/` `%` | signed division and remainder, truncating toward zero; dividing by 0 (or `INT64_MIN -1 /`) raises SIGFPE |
| `u/` `u%` `u/mod` | unsigned division; `u/mod` is `[*, a:any \| b:any] -> [*, rem:int \| quot:int]` |
| `um*` | `[*, a:any \| b:any] -> [*, lo:int \| hi:int]`: the 128-bit unsigned product |
| `neg` `abs` `inc` `dec` | `[* \| any] -> [* \| y:any]` |
| `min` `max` `umin` `umax` | `[*, a:any \| b:any] -> [* \| c:any]` |
| `clamp` | `[*, int, lo:int \| hi:int] -> [* \| y:int]` |

## Comparison and logic

| Word | Effect |
|---|---|
| `==` `!=` `<` `>` `<=` `>=` | `[*, a:any \| b:any] -> [* \| bool]`, signed |
| `u<` `u>` `u<=` `u>=` | the same, unsigned |
| `and` `or` | `[*, a:any \| b:any] -> [* \| bool]`: logical, any nonzero cell is true |
| `not` | `[* \| any] -> [* \| bool]`: 1 for 0, else 0 |
| `band` `bor` `bxor` | bitwise |
| `bnot` | bitwise complement |
| `bitnot` | flips the lowest bit (a 0/1 flag) |
| `shl` `sal` `shr` `sar` `rol` `ror` | `[*, int \| n:int] -> [* \| y:int]`: shifts and rotations; the count is taken mod 64 |

## Memory

| Word | Effect |
|---|---|
| `@` | `[* \| addr:ptr] -> [* \| any]`: load a cell |
| `!` | `[*, addr:ptr \| any] -> [*]`: store a cell |
| `u8@` | `[* \| addr:ptr] -> [* \| byte:int]`: load a byte (0 to 255) |
| `u8!` | `[*, addr:ptr \| byte:int] -> [*]`: store the low byte |
| `+!` | `[*, addr:ptr \| n:int] -> [*]`: add n to the cell at addr |
| `cells` | `[* \| n:int] -> [* \| bytes:int]`: n * 8 |
| `cell@` | `[*, addr:ptr \| i:int] -> [* \| any]`: cell i of the array at addr |
| `cell!` | `[*, addr:ptr, i:int \| any] -> [*]` |
| `alloc` | `[* \| size:int] -> [* \| own addr:ptr]`: zeroed memory (`mmap`; the arena's in an `arena-scope` that takes it) |
| `free` | `[*, own addr:ptr \| size:int] -> [*]` (`munmap`; nothing for an arena-scope's memory) |
| `realloc` | `[*, own addr:ptr, old_len:int \| new_len:int] -> [* \| own new_addr:ptr]` |
| `map_alloc`, `map_free`, `map_realloc` | the same, always mappings (never an arena-scope's) |
| `memcpy` | `[*, dst:ptr, src:ptr \| len:int] -> [*, dst:ptr \| len:int]`: the regions must not overlap |
| `memmove` | `[*, dst:ptr, src:ptr \| len:int] -> [*]`: the regions may overlap |
| `memcmp` | `[*, a:ptr, b:ptr \| len:int] -> [* \| n:int]`: 0 when equal, else the difference of the first differing bytes (unsigned) |
| `memeq` | `[*, a:ptr, b:ptr \| len:int] -> [* \| bool]` |
| `memset` | `[*, addr:ptr, len:int \| byte:int] -> [*]`: the low byte of `byte`, nothing for a `len` of 0 or less; unlike C's, it returns nothing (also `memset_bytes`) |
| `memzero` | `[*, addr:ptr \| len:int] -> [*]` |
| `mmap` | `[*, addr:ptr, len:int, prot:int, flags:int, fd:any \| offset:int] -> [* \| addr:ptr\|Err]`: the system call, `checked` takes the error apart |
| `munmap` | `[*, addr:ptr \| len:int] -> [* \| err:Err]` |

A length of 0 or less copies or sets nothing, and `memcmp` and `memeq` take two
regions of that length as equal. `uint>buf [*, buf:ptr, n:int, base:int | width:int] -> [* | end:ptr]`
writes an unsigned number in base 2 to 36 at buf, zero-padded to width digits,
and `hex_char` and `hex_digit_value` convert one digit. `u8@` and `u8!` were called `c@` and `c!`;
`l2 migrate --rule bytes --write .` writes the new names ([tools](../migrate.md#c-and-c-are-u8-and-u8)). core/mem.sl has the sized loads and stores, little
endian: `u16@ i16@ u32@ i32@ i8@` load and zero- or sign-extend, `u16! u32!`
store the low bytes, `f32@` and `f32!` load and store a 32-bit float (a double
on the stack), and `sext8 sext16 sext32 zext32` extend a value already on
the stack.

## System and control

| Word | Effect |
|---|---|
| `syscall` | `[*, ..., n:int \| nr:any] -> [* \| result:any]`: system call `nr` with `n` arguments (0 to 6), the first deepest |
| `exit` | `[* \| code:int] -> [*]`: end the process |
| `call` | `[*, args ... \| addr:ptr] -> [*, results ...]`: call a word pointer |
| `jmp` | `[*, args ... \| addr:ptr] -> [*, results ...]`: jump to it |
| `argc` | `[*] -> [* \| n:int]` |
| `argv` | `[*] -> [* \| ptr]`: the array of C strings |
| `argv@` | `[* \| n:int] -> [* \| ptr]`: argument n, a C string (0 is the program's name) |
| `envp` | `[*] -> [* \| ptr]`: the environment, an array of `NAME=value` C strings |
| `get_addr` | `[*] -> [* \| addr:ptr]`: the address of the instruction after it (a later `jmp` to it goes back there) |
| `time` | `[*] -> [* \| seconds:int]`: since the epoch |
| `rand` | `[*] -> [* \| n:int]`: 0 to 32767, from a linear congruential generator seeded from the clock (`stdlib/rand.sl` has better generators) |
| `srand` | `[* \| seed:int] -> [*]`: sets `rand`'s state, so the same seed gives the same numbers (0: the next `rand` seeds it from the clock) |
| `tls` | `[*] -> [* \| block:ptr]`: the running thread's block (`TLS_SIZE` bytes) where the stdlib keeps its state: the innermost `try`, `rand`'s state, the running scheduler and generator, the buffers `int>str` and `uint>str` return; each thread has its own (see `threads.sl`) |

```l2
import stdlib.sl

word main
  1 "hi\n" 3 1 syscall drop     # write(1, "hi\n", 3)
  0
end
```

```output
hi
```

## Input and output

| Word | Effect |
|---|---|
| `write_buf` | `[*, addr:ptr \| len:int] -> [*]`: write the string to stdout |
| `puts` | `[*, addr:ptr \| len:int] -> [*]`: the string and a newline |
| `putc` | `[* \| char:int] -> [*]` |
| `puti` | `[* \| n:int] -> [*]`: a signed decimal, no newline |
| `putu` | `[* \| n:int] -> [*]`: an unsigned decimal |
| `cr` | `[*] -> [*]`: a newline |
| `ewrite_buf`, `eputs`, `ecr` | the same on stderr |
| `die` | `[*, addr:ptr \| len:int] -> [*]`: `error: ` and the message on stderr, exit status 1 (fmt.sl's `dief` formats the message as `printf` does) |
| `read` | `[*, fd:Fd, buf:ptr \| len:int] -> [*, n:int \| err:Err]`: how many bytes one system call read, 0 at the end |
| `input` | `[*, buf:ptr \| len:int] -> [*, n:int \| err:Err]`: `read` from stdin |
| `open_pipe` | `[*] -> [*, read_fd:Fd, write_fd:Fd \| err:Err]`: a new pipe, both ends closed on exec |
| `close` | `[* \| fd:Fd] -> [* \| err:Err]` |
| `seek` | `[*, fd:Fd, offset:int \| whence:int] -> [*, pos:int \| err:Err]`: `SEEK_SET`, `SEEK_CUR` or `SEEK_END`; the new offset |
| `space`, `spaces` | `[*] -> [*]`, `[* \| n:int] -> [*]`: one space, n spaces |
| `putiln`, `putuln` | `[* \| n:int] -> [*]`: `puti cr`, `putu cr` |
| `put_cells` | `[*, addr:ptr \| n:int] -> [*]`: n cells in decimal, spaces between, then a newline (`arr_put` for a list) |
| `arg` | `[* \| n:int] -> [*, addr:ptr \| len:int]`: command-line argument n as a string, `0 0` past the last |
| `active_argc`, `active_arg` | `[*] -> [* \| n:int]`, `[* \| n:int] -> [*, addr:ptr \| len:int]`: `argc` and `arg` without the commented-out arguments (`--/help`, `-/v`) before a `--` |
| `arg_commented?` | `[*, addr:ptr \| len:int] -> [* \| bool]`: the argument is commented out: a `/` after its dashes (`-/...`, `--/...`) |
| `arg_comments_out?` | `[*, addr:ptr, len:int, opt:ptr \| optn:int] -> [* \| bool]`: the argument is the option opt commented out with no `=value` in it (`--/jobs` of `--jobs`, `-/j` of `-j`), so its value is dropped too |
| `getenv` | `[*, name_addr:ptr \| name_len:int] -> [*, addr:ptr, len:int \| found:bool]`: an environment variable (`env_lookup` for another environment) |
| `read_all` | `[*, fd:Fd, buf:ptr \| len:int] -> [*, n:int \| err:Err]`: reads until `len` bytes are there or the input ends; how many, also when there is an error |
| `write_all` | `[*, fd:Fd, buf:ptr \| len:int] -> [* \| err:Err]`: writes until all `len` bytes are out |
| `getc` | `[*] -> [*, char:int \| err:Err]`: a byte from stdin, -1 at the end (a read interrupted by a signal is retried) |
| `geti` | `[*] -> [* \| n:int]`: a decimal integer read from stdin: spaces and tabs before it skipped, an optional `-`, the digits up to the end of the line or input (other characters skipped) |
| `uint>str` | `[* \| n:int] -> [*, tmp addr:ptr \| len:int]`: the digits, valid until the next `puti`, `putu` or `uint>str` |

The output words write with a system call each time; there is no buffer to flush.
`stdlib/bufio.sl` has a buffered writer, and C's `printf` output needs `fflush`.

## Strings

`core/mem.sl` has the few string words every program gets:

| Word | Effect |
|---|---|
| `strlen` | `[* \| addr:ptr] -> [* \| len:int]`: the length of a NUL-terminated string |
| `streq` | `[*, a:ptr, alen:int, b:ptr \| blen:int] -> [* \| bool]` |
| `strcmp` | `[*, a:ptr, alen:int, b:ptr \| blen:int] -> [* \| n:int]`: negative, 0 or positive, comparing unsigned bytes; a string sorts before a longer one it begins |
| `index_of_byte`, `last_index_of_byte` | `[*, addr:ptr, len:int \| byte:int] -> [* \| index:int]`: the first (last) byte equal to `byte`, -1 when absent |

`core/mem.sl` also has the big-endian loads and stores `be16@`, `be32@`, `be64@`, `be16!`,
`be32!`, `be64!` (`[* | addr:ptr] -> [* | any]`, `[*, addr:ptr | any] -> [*]`) and `cells_swap`
(`[*, p:ptr | q:ptr] -> [*]`, the cells at two addresses exchanged).

The rest are in `stdlib/str.sl` (`import str.sl`):

| Word | Effect |
|---|---|
| `starts_with?`, `ends_with?` | `[*, a:ptr, alen:int, b:ptr \| blen:int] -> [* \| bool]` |
| `index_of`, `last_index_of` | `[*, a:ptr, alen:int, b:ptr \| blen:int] -> [* \| index:int]`: where `b` first (last) occurs in `a`, or -1; an empty `b` occurs at 0 (`last_index_of`: at the end) |
| `contains?` | `[*, a:ptr, alen:int, b:ptr \| blen:int] -> [* \| bool]`: `index_of 0 >=` |
| `count_byte`, `count_of` | `[*, addr:ptr, len:int \| byte:int] -> [* \| n:int]`, `[*, a:ptr, alen:int, b:ptr \| blen:int] -> [* \| n:int]`: how many times the byte (the string) occurs |
| `is_space?` | `[* \| byte:int] -> [* \| bool]`: space, tab, newline, vertical tab, form feed, carriage return |
| `trim`, `ltrim`, `rtrim` | `[*, addr:ptr \| len:int] -> [*, addr:ptr \| len:int]`: without the white space at both ends, the start, the end |
| `parse_int` | `[*, addr:ptr \| len:int] -> [*, n:int \| ok:bool]`: an optional `-` and decimal digits, or `0x`, `0b`, `0o` and digits; anything else is `0 0` |
| `int>str`, `int>hex`, `int>base` | `[* \| n:int] -> [*, tmp addr:ptr \| len:int]` (`int>base`: `[*, n:int \| base:int]`): the digits in a static buffer that the next of these calls overwrites (`str_copy` keeps them) |
| `str_copy`, `str_cat` | `[*, addr:ptr \| len:int] -> [*, own addr:ptr \| len:int]`, `[*, a:ptr, alen:int, b:ptr \| blen:int] -> [*, own addr:ptr \| len:int]`: a new string; free it with `str_free` |
| `split`, `split_char`, `join` | a string list of the parts between separators; the parts joined with a separator |
| `lines` | `[*, addr:ptr \| len:int] -> [* \| own sl:List(str)]`: the lines, as a string list (a final newline does not start another line) |
| `glob_match?` | `[*, addr:ptr, len:int, pattern:ptr \| plen:int] -> [* \| bool]`: whether the whole string matches a glob (`*`, `?`, `[a-z]`, `[!x]` or `[^x]`, as fnmatch) |
| `hex_digit_value`, `hex_char` | `[* \| byte:int] -> [* \| value:int]` (-1 for a non-digit), `[* \| value:int] -> [* \| byte:int]` (lowercase) |

```l2
import stdlib.sl
import str.sl
import fmt.sl

word main
  "hello world" "o" index_of puti cr          # 4
  "hello world" "o" last_index_of puti cr     # 7
  "hello world" "xyz" contains? puti cr       # 0
  "-42" parse_int drop puti cr
  "4x2" parse_int puti cr drop                # ok is 0: not a number
  -42 int>str puts
  "  pad  " trim write_buf "|" puts
  "foo" 12 "bar" "%s: %d and %s" sprintf 2dup puts str_free
  0
end
```

```output
4
7
0
-42
0
-42
pad|
foo: 12 and bar
```

`str.sl` has more (`replace`, `parse_base`, `parse_hex`, case conversion, UTF-8,
string lists, ...), and `stdlib/fmt.sl` has printf-style formatting (`printf`,
`sprintf`) with flags, widths and precisions, doubles included (`%f %e %g`).

`%v` prints a value by its [kind](kinds.md):

```l2
import stdlib.sl
import fmt.sl
import lang/enum.sl
import lang/derive.sl

struct Point field x i32 field y i32 end derive show
enum Color red green end

[*, p:Point, c:Color | s:str] -> [*]
word report "%v, %v: %v\n" printf end

word main
  Point.size alloc let p:Point in
    1 p.x! 2 p.y!
    p Color.green "a name" report
    42 1.5 1.5 "%4v|%v|%.2v\n" printf
    p Point.size free
  end
  0
end
```

```output
Point(x: 1, y: 2), green: a name
  42|1.5|1.50
```

The format must be a literal (or a `const` that is one) right before the call: the
compiler then knows each value's kind there, from an effect, a `let` name or
`as KIND`. An integer is printed as `%d` does it, a `ptr` as `%p`, a `str` (its two
cells) as `%s`, a `float` as the shortest text that reads back as it (`%f` when a
precision is given). A type with a `show` word, made by `derive show` or written by hand
(`NAME.show [*, sb:ptr | v:any] -> [* | sb:ptr]`), is printed by it; an enum's or a bit set's
value without one by its name. Width and precision are those of `%s`. A kind that is not
known is an error at the `%v` (`format-kind-unknown`), and so is a type nothing prints
(`format-show-missing`); in code run at compile time values have no kinds, so there `%v`
is an error too. In a format that is no literal, `%v` takes two cells, the value and the
address of its show word: `p &Point.show fmt printf`.

The kinds of the other values are checked as well: a number for `%s`, a text for `%d` or an
integer for `%f` is told (`warning-kinds`), as two values in the wrong order are. An address may be
printed by `%x`, `%p` and the like.

The words of `fmt.sl` have this from their modifier `takes-format`, which a word of
yours that hands its arguments on takes as well (`eprintf` is `printf` on stderr):

```
[*, args ... | fmt:str] -> [*]
word logf "log: " eprintf eprintf end
takes-format
```
