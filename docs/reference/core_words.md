# Core runtime words

The words every program has. (Part of the [language reference](README.md).)

- [Stack](#stack)
- [Return stack](#return-stack)
- [Arithmetic](#arithmetic)
- [Comparison and logic](#comparison-and-logic)
- [Memory](machine.md#memory)
- [System and control](#system-and-control)
- [Input and output](#input-and-output)
- [Strings](#strings)

These are the words of `stdlib/core.sl`, `mem.sl` and `io.sl`, which
`import stdlib.sl` brings in. `l2s --docs` lists them and the rest of the stdlib
(see [Standard library modules](stdlib.md)), each with its comment.

## Stack

| Word | Effect |
|---|---|
| `dup` | `[* \| x] -> [*, x \| x]` |
| `drop` | `[* \| x] -> [*]` |
| `ignore` | `[* \| x] -> [*]`: `drop`, for a must-use result dropped on purpose |
| `swap` | `[*, a \| b] -> [*, b \| a]` |
| `over` | `[*, a \| b] -> [*, a, b \| a]` |
| `rot` | `[*, a, b \| c] -> [*, b, c \| a]` |
| `-rot` | `[*, a, b \| c] -> [*, c, a \| b]` |
| `nip` | `[*, a \| b] -> [* \| b]` |
| `tuck` | `[*, a \| b] -> [*, b, a \| b]` |
| `2dup` | `[*, a \| b] -> [*, a, b, a \| b]` |
| `2drop` | `[*, a \| b] -> [*]` |
| `2swap` | `[*, a, b, c \| d] -> [*, c, d, a \| b]` |
| `2over` | `[*, a, b, c \| d] -> [*, a, b, c, d, a \| b]` |
| `3dup`, `4dup` | copy the top three, four cells |
| `pick` | `[* \| n] -> [* \| x]`: the cell n below the top (`0 pick` is `dup`) |
| `depth` | `[*] -> [* \| n]`: the number of cells on the data stack the code runs on (below 0 after the stack underflowed) |

`depth`, mem.sl's `stack_bounds` and `is_stack_addr?` measure the data stack
the code runs on: the thread's own, or the one a coroutine runs on.
A library that runs code on a data stack of its own (gen.sl's generators and
async.sl's tasks do, and so may a program's own coroutines) says so with
mem.sl's `stack_bounds_set [*, low | high] -> [*]` when it switches to that
stack, and when it switches back it sets what `stack_bounds` gave before
(`0 0` is the thread's own). The bounds are kept per thread, and a `throw`
caught outside a generator puts back the ones of the `try`.

## Return stack

| Word | Effect |
|---|---|
| `>r` | `[* \| x] -> [*]  R: [*] -> [* \| x]`: move a cell to the return stack |
| `r>` | `[*] -> [* \| x]  R: [* \| x] -> [*]`: move it back |
| `r@` | `[*] -> [* \| x]  R: [* \| x] -> [* \| x]`: copy the top of the return stack (the `for` counter) |
| `rdrop` | `[*] -> [*]  R: [* \| x] -> [*]`: drop the top of the return stack |
| `rswap` | `[*] -> [*]  R: [*, a \| b] -> [*, b \| a]`: swap the top two return stack cells |
| `rpick` | `[* \| n] -> [* \| x]  R: [*, n ... \| x] -> [*, n ... \| x]`: the return stack cell n below the top (`0 rpick` is `r@`) |

## Arithmetic

| Word | Effect |
|---|---|
| `+` `-` `*` | `[*, a \| b] -> [* \| c]`, wrapping at 64 bits |
| `/` `%` | signed division and remainder, truncating toward zero; dividing by 0 (or `INT64_MIN -1 /`) raises SIGFPE |
| `u/` `u%` `u/mod` | unsigned division; `u/mod` is `[*, a \| b] -> [*, rem \| quot]` |
| `um*` | `[*, a \| b] -> [*, lo \| hi]`: the 128-bit unsigned product |
| `neg` `abs` `inc` `dec` | `[* \| x] -> [* \| y]` |
| `min` `max` `umin` `umax` | `[*, a \| b] -> [* \| c]` |
| `clamp` | `[*, x, lo \| hi] -> [* \| y]` |

## Comparison and logic

| Word | Effect |
|---|---|
| `==` `!=` `<` `>` `<=` `>=` | `[*, a \| b] -> [* \| flag]`, signed |
| `u<` `u>` `u<=` `u>=` | the same, unsigned |
| `and` `or` | `[*, a \| b] -> [* \| flag]`: logical, any nonzero cell is true |
| `not` | `[* \| x] -> [* \| flag]`: 1 for 0, else 0 |
| `band` `bor` `bxor` | bitwise |
| `bnot` | bitwise complement |
| `bitnot` | flips the lowest bit (a 0/1 flag) |
| `shl` `sal` `shr` `sar` `rol` `ror` | `[*, x \| n] -> [* \| y]`: shifts and rotations; the count is taken mod 64 |

## Memory

| Word | Effect |
|---|---|
| `@` | `[* \| addr] -> [* \| x]`: load a cell |
| `!` | `[*, addr \| x] -> [*]`: store a cell |
| `u8@` | `[* \| addr] -> [* \| byte]`: load a byte (0 to 255) |
| `u8!` | `[*, addr \| byte] -> [*]`: store the low byte |
| `+!` | `[*, addr \| n] -> [*]`: add n to the cell at addr |
| `cells` | `[* \| n] -> [* \| bytes]`: n * 8 |
| `cell@` | `[*, addr \| i] -> [* \| x]`: cell i of the array at addr |
| `cell!` | `[*, addr, i \| x] -> [*]` |
| `alloc` | `[* \| size] -> [* \| addr]`: zeroed memory (`mmap`; the arena's in an `arena-scope` that takes it) |
| `free` | `[*, addr \| size] -> [*]` (`munmap`; nothing for an arena-scope's memory) |
| `realloc` | `[*, addr, old_len \| new_len] -> [* \| new_addr]` |
| `map_alloc`, `map_free`, `map_realloc` | the same, always mappings (never an arena-scope's) |
| `memcpy` | `[*, dst, src \| len] -> [*, dst \| len]`: the regions must not overlap |
| `memmove` | `[*, dst, src \| len] -> [*]`: the regions may overlap |
| `memcmp` | `[*, a, b \| len] -> [* \| n]`: 0 when equal, else the difference of the first differing bytes (unsigned) |
| `memeq` | `[*, a, b \| len] -> [* \| flag]` |
| `memset` | `[*, addr, len \| byte] -> [*]`: the low byte of `byte`, nothing for a `len` of 0 or less; unlike C's, it returns nothing (also `memset_bytes`) |
| `memzero` | `[*, addr \| len] -> [*]` |
| `mmap` | `[*, addr, len, prot, flags, fd \| offset] -> [* \| result]` |
| `munmap` | `[*, addr \| len] -> [* \| result]` |

A length of 0 or less copies or sets nothing, and `memcmp` and `memeq` take two
regions of that length as equal. `uint>buf [*, buf, n, base | width] -> [* | end]`
writes an unsigned number in base 2 to 36 at buf, zero-padded to width digits,
and `hex_char` and `hex_digit_value` convert one digit. `u8@` and `u8!` were called `c@` and `c!`, names
that still work; `l2 migrate --rule bytes --write .` writes the new ones ([tools](../tools.md#c-and-c-are-u8-and-u8)). mem.sl has the sized loads and stores, little
endian: `u16@ i16@ u32@ i32@ i8@` load and zero- or sign-extend, `u16! u32!`
store the low bytes, `f32@` and `f32!` load and store a 32-bit float (a double
on the stack), and `sext8 sext16 sext32 zext32` extend a value already on
the stack. `mmap` and `munmap` give a negative errno on
failure.

## System and control

| Word | Effect |
|---|---|
| `syscall` | `[*, a1 ... an, n \| nr] -> [* \| result]`: system call `nr` with `n` arguments (0 to 6), the first deepest |
| `exit` | `[* \| code] -> [*]`: end the process |
| `call` | `[*, args ... \| addr] -> [*, results ...]`: call a word pointer |
| `jmp` | `[*, args ... \| addr] -> [*, results ...]`: jump to it |
| `argc` | `[*] -> [* \| n]` |
| `argv` | `[*] -> [* \| ptr]`: the array of C strings |
| `argv@` | `[* \| n] -> [* \| ptr]`: argument n, a C string (0 is the program's name) |
| `envp` | `[*] -> [* \| ptr]`: the environment, an array of `NAME=value` C strings |
| `get_addr` | `[*] -> [* \| addr]`: the address of the instruction after it (a later `jmp` to it goes back there) |
| `time` | `[*] -> [* \| seconds]`: since the epoch |
| `rand` | `[*] -> [* \| n]`: 0 to 32767, from a linear congruential generator seeded from the clock (`stdlib/rand.sl` has better generators) |
| `srand` | `[* \| seed] -> [*]`: sets `rand`'s state, so the same seed gives the same numbers (0: the next `rand` seeds it from the clock) |
| `tls` | `[*] -> [* \| block]`: the running thread's block (`TLS_SIZE` bytes) where the stdlib keeps its state: the innermost `try`, `rand`'s state, the running scheduler and generator, the buffers `int>str` and `uint>str` return; each thread has its own (see `threads.sl`) |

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
| `write_buf` | `[*, addr \| len] -> [*]`: write the string to stdout |
| `puts` | `[*, addr \| len] -> [*]`: the string and a newline |
| `putc` | `[* \| char] -> [*]` |
| `puti` | `[* \| n] -> [*]`: a signed decimal, no newline |
| `putu` | `[* \| n] -> [*]`: an unsigned decimal |
| `cr` | `[*] -> [*]`: a newline |
| `ewrite_buf`, `eputs`, `ecr` | the same on stderr |
| `die` | `[*, addr \| len] -> [*]`: `error: ` and the message on stderr, exit status 1 (fmt.sl's `dief` formats the message as `printf` does) |
| `read` | `[*, fd, buf \| len] -> [* \| n]`: bytes read (0 at the end), or a negative errno |
| `input` | `[*, buf \| len] -> [* \| n]`: `read` from stdin |
| `open_pipe` | `[*] -> [*, read_fd \| write_fd]`: a new pipe, both ends closed on exec; the negative errno twice on failure |
| `close` | `[* \| fd] -> [* \| res]`: 0, or a negative errno |
| `seek` | `[*, fd, offset \| whence] -> [* \| pos]`: `SEEK_SET`, `SEEK_CUR` or `SEEK_END`; the new offset, or a negative errno |
| `space`, `spaces` | `[*] -> [*]`, `[* \| n] -> [*]`: one space, n spaces |
| `putiln`, `putuln` | `[* \| n] -> [*]`: `puti cr`, `putu cr` |
| `put_cells` | `[*, addr \| n] -> [*]`: n cells in decimal, spaces between, then a newline (`arr_put` for a list) |
| `arg` | `[* \| n] -> [*, addr \| len]`: command-line argument n as a string, `0 0` past the last |
| `active_argc`, `active_arg` | `[*] -> [* \| n]`, `[* \| n] -> [*, addr \| len]`: `argc` and `arg` without the commented-out arguments (`--/help`, `-/v`) before a `--` |
| `arg_commented?` | `[*, addr \| len] -> [* \| flag]`: the argument is commented out: a `/` after its dashes (`-/...`, `--/...`) |
| `arg_comments_out?` | `[*, addr, len, opt \| optn] -> [* \| flag]`: the argument is the option opt commented out with no `=value` in it (`--/jobs` of `--jobs`, `-/j` of `-j`), so its value is dropped too |
| `getenv` | `[*, name_addr \| name_len] -> [*, addr, len \| found]`: an environment variable (`env_lookup` for another environment) |
| `read_all`, `write_all` | `[*, fd, buf \| len] -> [* \| n]`: read or write until all `len` bytes are done (or the input ends) |
| `getc` | `[*] -> [* | char]`: a byte from stdin, -1 at the end, -errno on an error (a read interrupted by a signal is retried) |
| `geti` | `[*] -> [* \| n]`: a decimal integer read from stdin: spaces and tabs before it skipped, an optional `-`, the digits up to the end of the line or input (other characters skipped) |
| `uint>str` | `[* \| n] -> [*, addr \| len]`: the digits, valid until the next `puti`, `putu` or `uint>str` |

The output words write with a system call each time; there is no buffer to flush.
`stdlib/bufio.sl` has a buffered writer, and C's `printf` output needs `fflush`.

## Strings

`mem.sl` has the few string words every program gets:

| Word | Effect |
|---|---|
| `strlen` | `[* \| addr] -> [* \| len]`: the length of a NUL-terminated string |
| `streq` | `[*, a, alen, b \| blen] -> [* \| flag]` |
| `strcmp` | `[*, a, alen, b \| blen] -> [* \| n]`: negative, 0 or positive, comparing unsigned bytes; a string sorts before a longer one it begins |
| `index_of_byte`, `last_index_of_byte` | `[*, addr, len \| byte] -> [* \| index]`: the first (last) byte equal to `byte`, -1 when absent |

`mem.sl` also has the big-endian loads and stores `be16@`, `be32@`, `be64@`, `be16!`,
`be32!`, `be64!` (`[* | addr] -> [* | x]`, `[*, addr | x] -> [*]`) and `cells_swap`
(`[*, p | q] -> [*]`).

The rest are in `stdlib/str.sl` (`import str.sl`):

| Word | Effect |
|---|---|
| `starts_with?`, `ends_with?` | `[*, a, alen, b \| blen] -> [* \| flag]` |
| `index_of`, `last_index_of` | `[*, a, alen, b \| blen] -> [* \| index]`: where `b` first (last) occurs in `a`, or -1; an empty `b` occurs at 0 (`last_index_of`: at the end) |
| `contains?` | `[*, a, alen, b \| blen] -> [* \| flag]`: `index_of 0 >=` |
| `count_byte`, `count_of` | `[*, addr, len \| byte] -> [* \| n]`, `[*, a, alen, b \| blen] -> [* \| n]`: how many times the byte (the string) occurs |
| `is_space?` | `[* \| byte] -> [* \| flag]`: space, tab, newline, vertical tab, form feed, carriage return |
| `trim`, `ltrim`, `rtrim` | `[*, addr \| len] -> [*, addr \| len]`: without the white space at both ends, the start, the end |
| `parse_int` | `[*, addr \| len] -> [*, n \| ok]`: an optional `-` and decimal digits, or `0x`, `0b`, `0o` and digits; anything else is `0 0` |
| `int>str`, `int>hex`, `int>base` | `[* \| n] -> [*, addr \| len]`: the digits in a static buffer that the next of these calls overwrites (`str_copy` keeps them) |
| `str_copy`, `str_cat` | `[*, addr \| len] -> [*, addr \| len]`, `[*, a, alen, b \| blen] -> [*, addr \| len]`: a new string; free it with `str_free` |
| `split`, `split_char`, `join` | a string list of the parts between separators; the parts joined with a separator |
| `lines` | `[*, addr \| len] -> [* \| sl]`: the lines, as a string list (a final newline does not start another line) |
| `glob_match?` | `[*, addr, len, pattern \| plen] -> [* \| flag]`: whether the whole string matches a glob (`*`, `?`, `[a-z]`, `[!x]` or `[^x]`, as fnmatch) |
| `hex_digit_value`, `hex_char` | `[* \| byte] -> [* \| value]` (-1 for a non-digit), `[* \| value] -> [* \| byte]` (lowercase) |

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
import enum.sl
import derive.sl

struct Point field x i32 field y i32 end derive show
enum Color red green end

#report [*, p:Point, c:Color | s:str] -> [*]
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
compiler then knows each value's kind there, from an effect comment, a `let` name or
`as KIND`. An integer is printed as `%d` does it, a `ptr` as `%p`, a `str` (its two
cells) as `%s`, a `float` as the shortest text that reads back as it (`%f` when a
precision is given). A type with a `show` word, made by `derive show` or written by hand
(`NAME.show [*, sb:ptr | v] -> [* | sb:ptr]`), is printed by it; an enum's or a bit set's
value without one by its name. Width and precision are those of `%s`. A kind that is not
known is an error at the `%v` (`format-kind-unknown`), and so is a type nothing prints
(`format-show-missing`); in code run at compile time values have no kinds, so there `%v`
is an error too. In a format that is no literal, `%v` takes two cells, the value and the
address of its show word: `p &Point.show fmt printf`.

The words of `fmt.sl` have this from their modifier `takes-format`, which a word of
yours that hands its arguments on takes as well:

```
#logf [*, args ..., fmt:str] -> [*]
word logf "log: " eprintf eprintf end
takes-format
```
