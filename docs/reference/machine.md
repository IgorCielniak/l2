# Memory and the calling convention

What is in memory, what is in the registers, and what an `:asm` word may touch. (Part
of the [language reference](README.md).)

- [Cells and stacks](#cells-and-stacks)
- [Memory](#memory)
- [Calling convention](#calling-convention)
  - [What an `:asm` body may use](#what-an-asm-body-may-use)

## Cells and stacks

Every value on the stacks is a cell of 64 bits. Numbers, characters, addresses,
flags and the bit patterns of doubles are all cells; the words decide what a cell
means. Comparisons and logical words push 1 for true and 0 for false, and `if`,
`while` and `and`/`or`/`not` take any nonzero cell as true.

A program has two stacks of its own, besides the native stack:

| Stack | Register | Size | Holds |
|---|---|---|---|
| data stack | `r12` | 64 KiB (`--stack-size`) | arguments and results |
| return stack | `r13` | 64 KiB (`--rstack-size`) | `>r` cells, `for` counters, `let` frames |
| native stack | `rsp` | the process's | return addresses of word calls, C calls |

Both L2 stacks grow downward and `r12`/`r13` point at their top cell. Below
each is an inaccessible page: a program that runs over the end of a stack stops there,
before it writes over anything, with a line that names the stack, and ends by the signal
(exit status 139):

    error: return stack overflow (a recursion without an end? --rstack-size makes the stack larger, --crash-handler names the words)

With `--crash-handler` the line has the word and its place, and the callers follow
([what a crash says](../compiler.md#what-a-crash-says)).

It says so for the native stack too, for a data stack a program took far more from than
there was, and for the stacks of threads, generators and tasks. The page costs a running
program nothing: no call checks anything. Two cases end by the signal without the line:
the native stack of a thread that C started, and a program with an `:asm _start` of its
own, whose stacks have no such page. A smaller underflow goes on with wrong values:
`--check-dstack` stops at the word.

Integer arithmetic wraps around at 64 bits, unchecked. Under `--check-overflow` the
stdlib's `+`, `-`, `*`, `neg`, `abs`, `inc`, `dec`, `shl`, `sal` and `+!` stop the
program when the signed result does not fit, with exit status 134:

    error: integer overflow in word: f (area.sl:12): 9223372036854775807 + 1

A `shl` stops when its count is not 0 to 63 or when neither `shr` nor `sar` by the
count gives the value back: a shift into the sign bit is allowed (`1 63 shl`,
`0xff 56 shl`), one that loses bits is not (`3 63 shl`). Code that wraps on purpose
is in words marked `wrapping`. The line is that of the source: a macro's call, an
inline word's own body. Not checked: compile-time code, `:asm` words, the unsigned and
floating-point words, `for`'s counter. The option goes with every `-O` level,
`--debug`, `--ct-run-main` and `--leak-check`; sums of constants are then done at run
time, and each operation takes a few instructions more.

A program that wants to handle an overflow installs its handler with
`signal_handle_fault` of `fault.sl`, which runs it on stacks with room (`stack_guard`
makes the lowest page of each stack inaccessible: only a program with an `:asm _start`
needs it); `fault_stack` names the stack that overflowed. `tui/tui.sl` does both, so
`tui_on_crash` words run for an overflow too.

## Memory

| Where | What lives there |
|---|---|
| read-only data (`.rodata`) | string and float literals, embedded files |
| data section | `global` and `sized_global` variables, what compile-time code adds with `ct-output-append-data` |
| `.bss` | the stacks, `{ ... }` lists, the main thread's block `tls` points at |
| anonymous mappings | `alloc`, `[ ... ]` lists, structs returned by C functions |

`alloc` (`[* | size:int] -> [* | own addr:ptr]`) maps `size` zeroed bytes with `mmap`;
`free` (`[*, own addr:ptr | size:int] -> [*]`) unmaps them, so it needs the size that was
allocated. `realloc` (`[*, own addr:ptr, old_len:int | new_len:int] -> [* | own new_addr:ptr]`)
copies into a new mapping and frees the old one. Each takes whole pages of 4 KB: for many small
blocks use the heap, `halloc` and `hfree` of `hma.sl` ([allocators](stdlib.md)). When no memory can be had `alloc`, `realloc`,
`halloc` and `hrealloc` call `oom_handler` (a word pointer set with `&word oom_handler!`)
if one is set, retry once, then print `out of memory: N bytes in WORD` to stderr and
exit with status 1; `try_alloc`, `try_halloc` and `try_hrealloc` leave 0
instead. `--leak-check` reports what was not freed.
`--check-memory` builds a program whose `halloc`, `salloc`, `blk_alloc` and
`arena_alloc` blocks have guard bytes on both sides and whose freed blocks are
poisoned (`0xfd`) and kept from reuse a while: an overrun, an underrun, a write
after a free, a double free, a free of what is no block or `free` on a block that is not from `alloc` is reported on stderr
at the free or at exit, with the words that allocated and freed the block, and the
program exits 1. In a program that calls C functions, C's `malloc`, `calloc`,
`realloc` and `free` are checked the same way, the libraries' own calls too.
The index of `da_get`, `da_set_at`, `strlist_get`, `arr_get`, `arr_set_at`, `dq_get`, `dq_set_at`,
`dq_front` and `dq_back` is checked too, and one outside of its list reported with the word that used it.
`--check-memory=full` also checks each `@`, `!`, `u8@`, `u8!` and
`+!`, what `memcpy`, `memmove`, `memcmp`, `memeq`, `memset_bytes`, `strlen` and
`index_of_byte` use, and before each system call the memory it reads or fills: a buffer with
its length, a path, a struct, the pieces of `writev` (the program is built as `-O0`). It does
not see what `ioctl` and `fcntl` take, nor what an io_uring does later. Both turn on `--crash-handler`; for a library
they do nothing, and without them the code is unchanged. See
[the memory tutorial](../tutorials/memory.md#overruns-and-use-after-free).

`[ a b c ]` runs the code between the brackets and captures the cells it leaves
into a new mapping laid out as the count followed by the cells; it pushes the
address. Free it with `arr_free` of `arr.sl`, which is `dup @ 1 + 8 * free`. `{ 1 2 3 }` has the same layout in a
block of `.bss` of its own; it holds integer and character literals only, and the
code stores them into the block each time it runs. `{ 1 2 }:5` has 5 cells (the
missing ones 0) and `{}:5` five zeros.

```l2
import stdlib.sl

word main
  [ 1 2 + 10 20 ]                # 3 10 20
  dup @ puti cr                  # the count: 3
  dup 8 + @ puti cr              # the first cell: 3
  dup @ 1 + 8 * free
  { 7 8 }:4
  dup @ puti cr                  # 4
  dup 16 + @ puti cr             # the second cell: 8
  32 + @ puti cr                 # the fourth cell: 0
  0
end
```

```output
3
3
4
8
0
```

## Calling convention

A word is called with `call` and returns with `ret`; the return address is on the
native stack (a call in tail position may be a jump). Its arguments are the cells on top of the data stack, and it leaves
its results there. Between words:

- `r12` points at the top cell of the data stack; a word changes it by its stack
  effect and nothing else.
- `r13` points at the top of the return stack. A word returns with `r13` as it found
  it, unless its `R:` effect says otherwise (`--check-rstack` checks this); `>r`,
  `r>` and `rdrop` are such words.
- `rbp` points at the current `let` frame. A word that changes it restores it
  before it returns.
- `rsp` is the native stack: balanced at every return.
- No other register keeps a value across a call: the compiler keeps values in
  registers (the stack cache) only inside a word, and writes them back before any
  call.

At `-O3` a word whose effect is known (its effect, or the one shape its code
bears out) and that keeps to its own cells also gets a register body: other `-O3`
code calls it with the arguments in `rdi`, `rsi`, `rdx`, `rcx`, `r8`, `r9` and the
results in `rax`, `rdx`, `rcx`, `rsi`, and it keeps `rbx` and `r14`; an argument or a
result the body works on as a double is in `xmm0` to `xmm5` instead (argument n in
xmm n, result n in xmm n). Its usual
entry, which everything else calls, follows the rules above and moves the cells in
and out. `--ir-report` says which words have one.

What is said here of `-O3` holds without an `-O` and at `-O2` too for the words with
loops, which those levels compile through the same form
([compiler.md](../compiler.md#what-the-default-level-does)); `-O1` keeps every word on the stacks.

At `-O3` doubles stay in xmm registers from one operation to the next: the results of
float.sl's `f+ f- f* f/ fsqrt fneg fabs`, `int>float`, comparisons and the like, and of
other `:asm` words with declared xmm operands, in locals, across loops and joins. A call
takes every xmm register, so a double that is needed after one is kept in the word's
frame meanwhile. The results are bit for bit those of `-O0`: nothing is reordered or
fused, and a NaN keeps its bits. A program that may change how doubles are rounded (an
`:asm` body with `ldmxcsr`, or an extern `fesetround`, `fesetenv`, `feupdateenv` or
`feholdexcept`) gets none of this, and with `--debug` every local stays in memory at
`-O3` too, where `l2 db`'s `rstack` shows it.

The vectors of 128 bits of `simd.sl`, and those of a program's own `:asm` words with operands
of a kind of two cells in an xmm register, stay in xmm registers in the same way, and are kept
in 16 bytes of the frame across a call. As arguments and results of a register body they
are two cells, in general registers. In a program built with `--leak-check` every word is called.

### What an `:asm` body may use

An `:asm` body may change `rax`, `rbx`, `rcx`, `rdx`, `rsi`, `rdi`, `r8`-`r11`,
`r14`, `r15`, the flags and the `xmm` registers without saving them (the stdlib's
own `:asm` words do). It must leave `r12` pointing at its results, keep `r13`,
`rbp` and `rsp` as described above (push and pop on `rsp` in pairs; save `rbp` if it
uses it), and leave the direction flag clear. The body is followed by a `ret`.

A small body (up to 8 lines besides a final `ret`, without labels and without
`rsp`) is inlined into its callers at every level from `-O0` to `-O3`, and called
under `--fast-build` and `--no-auto-inline`, so it must work both ways. A body with
code after a `ret` is never inlined, and a `ret` at its end is left out when it is.
At `-O3` an `:asm` word that keeps to its own cells may be read as code on registers
and put in place, or called with only the registers it names taken as changed. To
call C from an `:asm` body, align `rsp` to 16 bytes first, as the SysV ABI requires.
