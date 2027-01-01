# Memory and allocators

L2 has no garbage collector. A program asks for memory and gives it back
itself. This tutorial shows where memory comes from, how to pick an
allocator for a job, and how to find the memory you forgot to free.

It builds `tally`, a program that counts the distinct lines of its input,
ignoring case. The whole program is
[examples/tutorials/tally.sl](../../examples/tutorials/tally.sl). Read
[control_flow.md](control_flow.md) first if `let` and `defer` are new to you.

## Where memory comes from

| Source | Get | Give back | Good for |
|---|---|---|---|
| `core/mem.sl` | `alloc` `[* \| size:int] -> [* \| addr:ptr]` | `free` `[*, addr:ptr \| size:int] -> [*]` | large blocks, a few at a time |
| `hma.sl`, the heap | `halloc` `[* \| size:int] -> [* \| addr:ptr]` | `hfree` `[* \| addr:ptr] -> [*]` | many objects of mixed sizes |
| `pool.sl` | `pool_alloc` `[* \| pool:ptr] -> [* \| addr:ptr]` | `pool_release` `[*, pool:ptr \| addr:ptr] -> [*]` | many objects of one size |
| `arena.sl` | `arena_alloc` `[*, arena:ptr \| size:int] -> [* \| addr:ptr]` | `arena_free`, all at once | everything that dies together |

`stdlib.sl` imports `core/mem.sl`; the others are imported by name.

`alloc` maps fresh pages from the kernel. The memory is zeroed. `free` needs
the size you asked for, because the kernel unmaps by size:

```l2
import stdlib.sl

word main
  100 alloc let buf in
    defer buf 100 free end
    buf 42 !            # the first cell
    buf @ puti cr
  end
  0
end
```

```output
42
```

Each `alloc` is a system call and takes at least a page (4096 bytes). That is
fine for a buffer, and slow for a million small objects.

### Try it: a row of numbers

<!-- exercise: numbers -->

`numbers` shall leave a new block of n cells with 0, 1, 2 and so on in them. The block is
there already. A cell has 8 bytes, so cell number i is `i 8 *` bytes after the first.

```l2 start
import stdlib.sl

[* | n:int] -> [* | addr:ptr]
word numbers
  let n in
    n 8 * alloc
    let buf in
      # your code goes here
      buf
    end
  end
end
```

```l2 tests
import test.sl

test "the first cell is 0"
  5 numbers let buf in
    buf @ 0 assert=
    buf 40 free
  end
end

test "the last of 5 is 4"
  5 numbers let buf in
    buf 32 + @ 4 assert=
    buf 40 free
  end
end

test "number 700 of 1000 is 700"
  1000 numbers let buf in
    buf 700 8 * + @ 700 assert=
    buf 8000 free
  end
end
```

<details>
<summary>Hints</summary>

1. Go over the numbers with `n for i in ... end`. In the loop, store `i` in cell number `i`.
2. `!` takes the address first and then the value. The address is `buf i 8 * +`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl

[* | n:int] -> [* | addr:ptr]
word numbers
  let n in
    n 8 * alloc
    let buf in
      n for i in buf i 8 * + i ! end
      buf
    end
  end
end
```

Worth keeping: cell number i of a block is at `buf i 8 * +`.

</details>

## The heap

`halloc` takes memory from `hma.sl`'s heap, a general allocator. `hfree` needs
only the address. Most of the stdlib uses the heap: a string from `str_copy`,
`str_cat` or `to_lower` is a heap block, and you free it with `str_free`.

A word's effect says who frees what: `own` before a result is memory that is yours now, and
`own` before an input is memory that the word takes from you. `to_lower` is
`[* | s:str] -> [* | own s:str]`, `str_free` is `[* | own s:str] -> [*]`. Write it in your
effects too. The compiler follows the memory through your words, and warns when one frees it
twice, uses it after it was freed, or frees it on one way out and not on another.

`halloc_count` (`[*] -> [* | n:int]`) is the number of heap blocks in use. It is a
cheap way to check a piece of code for leaks:

```l2
import stdlib.sl
import str.sl

word main
  halloc_count puti cr
  "hello" to_upper            # a new string on the heap
  halloc_count puti cr
  2dup puts str_free
  halloc_count puti cr
  0
end
```

```output
0
1
HELLO
0
```

### Try it: give it back

<!-- exercise: same -->

`same?` shall say whether two texts are the same when upper and lower case do not matter.
Make both lower case, compare them, and leave nothing on the heap: the last test counts
the blocks. There is only the effect yet. Write the whole word.

```l2 start
import stdlib.sl
import str.sl

[*, a:str | b:str] -> [* | yes:bool]
```

```l2 tests
import test.sl

test "Apple and APPLE are the same"
  "Apple" "APPLE" same? 1 assert=
end

test "Apple and pear are not"
  "Apple" "pear" same? 0 assert=
end

test "nothing is left on the heap"
  halloc_count
  "Apple" "APPLE" same? drop
  halloc_count swap - 0 assert=
end
```

<details>
<summary>Hints</summary>

1. `to_lower` makes a new string each time, and you free it. So each of the two needs a
   name: `to_lower let b:str in to_lower let a:str in`.
2. `a b streq` leaves the answer. It can stay on the stack while you free: `a str_free`
   takes only what is above it.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import str.sl

[*, a:str | b:str] -> [* | yes:bool]
word same?
  to_lower let b:str in
    to_lower let a:str in
      a b streq
      a str_free b str_free
    end
  end
end
```

Worth keeping: who makes a string frees it. The result may wait on the stack meanwhile.

</details>

## Many objects of one size: a pool

`tally` keeps one entry per distinct line. An entry is a *struct*, a block of memory whose
parts have names:

```l2
# docs:skip-check (a part of examples/tutorials/tally.sl)
struct Entry
  field text str        # the first spelling (in the arena)
  field count int
end
```

`Entry.size` is its size in bytes, 24 here: a string is two cells. With `let e:Entry in` the
name `e` has the fields: `e.count@` reads one, `3 e.count!` writes it and `1 e.count+!` adds
to it ([structs.md](structs.md) has more).

All entries have the same size, so a pool is the right allocator. A pool hands out objects
and takes them back in a few instructions, however many there are, and `pool_free` gives all
of them back at once:

```l2
import stdlib.sl
import str.sl
import pool.sl

struct Entry
  field text str
  field count int
end

word main
  Entry.size pool_new let pool in
    defer pool pool_free end
    pool pool_alloc pool pool_alloc let a:Entry b:Entry in
      3 a.count!
      4 b.count!
      a.count@ b.count@ + puti cr
      pool pool_len puti " in use" puts
      pool b pool_release
      pool pool_len puti " in use" puts
    end
  end
  0
end
```

```output
7
2 in use
1 in use
```

The contents of a new pool object are not cleared. Set every field.

### Try it: a new entry

<!-- exercise: entry -->

`new-entry` shall take an entry from the pool, set all its fields, and leave it. A new entry
has the count 0. Do not count on luck there: the pool may hand out an entry that was used
before, with the old numbers still in it.

```l2 start
import stdlib.sl
import str.sl
import pool.sl

struct Entry
  field text str
  field count int
end

[*, pool:ptr | text:str] -> [* | e:Entry]
word new-entry
  let pool text:str in
    pool pool_alloc
    let e:Entry in
      # your code goes here
      e
    end
  end
end
```

```l2 tests
import test.sl

test "it has its text"
  Entry.size pool_new let pool in
    pool "pear" new-entry let e:Entry in
      e.text@ "pear" assert-str=
    end
    pool pool_free
  end
end

test "its count is 0, also when the memory was used before"
  Entry.size pool_new let pool in
    pool "pear" new-entry let e:Entry in
      7 e.count!
      pool e pool_release
    end
    pool "plum" new-entry let e:Entry in
      e.count@ 0 assert=
    end
    pool pool_free
  end
end
```

<details>
<summary>Hints</summary>

1. The entry has two fields, and `VALUE e.NAME!` sets one.
2. `text e.text!` sets the first one. Then comes `count`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import str.sl
import pool.sl

struct Entry
  field text str
  field count int
end

[*, pool:ptr | text:str] -> [* | e:Entry]
word new-entry
  let pool text:str in
    pool pool_alloc
    let e:Entry in
      text e.text!
      0 e.count!
      e
    end
  end
end
```

Worth keeping: memory from a pool or the heap is not cleared. Set every field.

</details>

`tally` does this with `lang/fill.sl`, which has a form for a whole struct. It takes the
address and leaves it, and a field that is missing is an error:

```l2
# docs:skip-check (a part of examples/tutorials/tally.sl)
    pool pool_alloc Entry{ text: arena line arena_strdup  count: 0 }
```

## Memory that dies together: arenas

An arena hands out memory by moving a pointer. Nothing is freed one by one:
`arena_free` gives back everything at once. That suits data with one lifetime,
such as the text of all entries, which lives until the report is printed.
`arena_strdup` (`[*, arena:ptr | s:str] -> [* | s:str]`) copies a string into an arena:

```l2
import stdlib.sl
import arena.sl

word main
  4096 arena_new let arena in   # chunks of 4 KiB
    defer arena arena_free end  # both strings at once
    arena "apple" arena_strdup
    arena "pear" arena_strdup
    puts puts
  end
  0
end
```

```output
pear
apple
```

### Scratch memory: `arena-scope`

Each line of input needs a lower-case copy, the key it is counted under. The key
is needed only while the line is looked up. `arena-scope BODY end` runs BODY with
a fresh arena, `arena_current`, and frees it wherever the block is left: at its
`end`, at a `ret`, a `break`, or a throw. This is `tally`'s lookup:

```l2
# docs:skip-check (a part of examples/tutorials/tally.sl)
# The line's entry: the one of its lower-case key, or a new one.
[*, map:Map(str Entry), list:List(Entry), pool:ptr, arena:ptr | line:str] -> [* | entry:Entry]
word entry-for
  let map list pool arena line:str in
    arena-scope
      arena_current line arena_strdup to_lower!
      let key:str in
        map key smap_find if ret end
        drop
        pool arena line new-entry
        let e in
          list e da_push drop
          map key e smap_set drop
          e
        end
      end
    end
  end
end
```

`smap.sl` is a map whose keys are strings, and `dyn_arr.sl` an array that grows;
`Map(str Entry)` and `List(Entry)` say what is in them ([containers.md](containers.md)).
`to_lower!` changes the copy in place. The `ret` leaves the scope early, and the
scratch arena is freed anyway. `smap_set` copies the key into the map's own
memory, so the map does not care that the scratch copy goes away.

Scopes nest, and a word called inside a scope sees it as `arena_current`.

### Try it: nothing to free

<!-- exercise: starts -->

`starts?` says whether a text starts with another one when upper and lower case do not
matter. Write it with `arena-scope`. Then both copies are gone at the end of the block, and
you free nothing yourself.

```l2 start
import stdlib.sl
import str.sl
import arena.sl

[*, text:str | start:str] -> [* | yes:bool]
word starts?
  let text:str start:str in
    arena-scope
      # your code goes here
    end
  end
end
```

```l2 tests
import test.sl

test "Banana starts with BAN"
  "Banana" "BAN" starts? 1 assert=
end

test "Banana does not start with NAN"
  "Banana" "NAN" starts? 0 assert=
end

test "nothing is left on the heap"
  halloc_count
  "Banana" "BAN" starts? drop
  halloc_count swap - 0 assert=
end
```

<details>
<summary>Hints</summary>

1. `arena_current text arena_strdup to_lower!` leaves a copy in lower case. The word above
   does the same with its key.
2. Do that for both texts, one after the other. Then the two copies are on the stack, in
   the order `starts_with?` wants them.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import str.sl
import arena.sl

[*, text:str | start:str] -> [* | yes:bool]
word starts?
  let text:str start:str in
    arena-scope
      arena_current text arena_strdup to_lower!
      arena_current start arena_strdup to_lower!
      starts_with?
    end
  end
end
```

Worth keeping: `arena-scope` is for copies that only this word needs. It frees them on every way out.

</details>

## Containers in an allocator

The containers (`dyn_arr.sl`, `hashmap.sl`, `pq.sl`, `deque.sl`, `strbuf.sl`)
take their memory from the heap by default. Each has a `_new_in` word that
takes an allocator instead: a record of three words, for alloc, free and realloc.
`arena arena_memory` is the one of an arena:

```l2
import stdlib.sl
import arena.sl
import dyn_arr.sl

word main
  65536 arena_new let arena in
    defer arena arena_free end
    4 arena arena_memory da_new_in      # an array whose memory is the arena's
    100 for i in i da_push end
    da_len puti " cells, " write_buf
    halloc_count puti " heap blocks" puts
  end
  0
end
```

```output
100 cells, 0 heap blocks
```

The array needs no `da_free`: it goes with the arena. The other allocators are
`allocator_hma` (the default), `pool_allocator` and `slab_allocator`. Those are freed with
`allocator_free`, after the containers that use them.

## The whole program

`tally` makes the pool and the arena, then the list and the map, reads the lines and
prints the report. Each `defer` stands right after what it gives back, and they run in
reverse order: what was made last goes first. `main` prints how many heap blocks are left
after that:

```l2
# docs:skip-check (a part of examples/tutorials/tally.sl)
# Counts the lines of the input and prints the report.
[*] -> [*]
word tally
  Entry.size pool_new 65536 arena_new let pool arena in
    defer pool pool_free end
    defer arena arena_free end
    16 arena arena_memory da_new_in 64 smap_new 0 4096 br_new
    let list:List(Entry) map:Map(str Entry) reader in
      defer map smap_free reader br_free end
      reader foreach trim let line:str in
        line.len 0 == if continue end
        map list pool arena line entry-for let e:Entry in 1 e.count+! end
      end end
      list report
    end
  end
end

word main
  halloc_count let before in
    tally
    halloc_count before - "heap blocks left: %d\n" printf
  end
  0
end
```

```bash
l2 run examples/tutorials/tally.sl < examples/tutorials/tally.stdin
```

```text
   3  apple
   2  Banana
   2  cherry
   1  date
heap blocks left: 0
```

## Finding leaks

`--leak-check` runs the program inside the compiler, traces its system calls,
and reports every mapping and file descriptor still open at the end, with the
words that made it. Here is `tally` without its line `arena arena_free`:

```bash
grep -v 'arena arena_free' examples/tutorials/tally.sl > leaky.sl
l2s --leak-check leaky.sl < examples/tutorials/tally.stdin; echo "exit $?"
```

<!-- varies: bytes at 0x -->

```text
   3  apple
   2  Banana
   2  cherry
   1  date
heap blocks left: 0
[ctvm] mmap leak check failed: leaked_regions=1 leaked_bytes=65536 mmap_calls=12 munmap_calls=11 mremap_calls=0 anomalies=0
[ctvm]   65536 bytes at 0x7fab8ff30000 still mapped, mapped in mmap <- try_alloc <- arena.sl:__arena_chunk <- arena.sl:__arena_new <- arena_new <- tally
[ctvm] fd leak check passed: leaked_fds=0 opened=0 closed=0 anomalies=0
exit 1
```

`--leak-check` writes no executable.

It sees mappings, not heap blocks: the heap's first megabyte is a static
region, so a forgotten `str_free` makes no system call to notice. That is what
`halloc_count` is for.

## Overruns and use after free

A write past the end of a block, or into a block that is already free, often seems to work.
The program breaks later, somewhere else. This one has both mistakes, and
runs without a complaint:

<!-- file: over.sl -->

```l2
import stdlib.sl
import hma.sl

# Stores 0, 1, ... in n cells.
[*, a:ptr | n:int] -> [*]
word fill let a n in n 1 + for i in i a i 8 * + swap ! end end end

word main
    4 cells halloc 4 cells halloc let a b in
        a 4 fill                    # writes 5 cells
        a hfree
        b 4 cells memzero
        b hfree
        b @ puti cr                 # reads a free block
    end
    0
end
```

`--check-memory` builds the program with guard bytes around every block, and fills a block
that is freed:

```bash
l2s over.sl --check-memory -o over
./over; echo "exit $?"
```

```text
warning[warning-memory]: the memory `halloc` makes (line 9) is used after it was freed on line 13
  --> /home/you/over.sl:14:11
     |
  14 |         b @ puti cr                 # reads a free block
     |           ^

1 warning(s) emitted
[info] built over
memcheck: overrun: a block of 32 bytes from halloc written past its end, at bytes 32 to 39
  allocated by halloc in main
  found when freed by hfree in main
-144680345676153347
memcheck: 1 error
exit 1
```

The compiler sees the read of the free block already, and warns. The write past the end it
cannot see. The first line of a report says what happened, the others which words allocated
and freed the block. An overrun is found when the block is freed, or at the end. A read of a
free block is not reported here, but it gives a strange number instead of the old value.
`--check-memory=full` looks at every read and write as it happens. The program is then much
slower:

```bash
l2s over.sl --check-memory=full -o over
./over; echo "exit $?"
```

```text
warning[warning-memory]: the memory `halloc` makes (line 9) is used after it was freed on line 13
  --> /home/you/over.sl:14:11
     |
  14 |         b @ puti cr                 # reads a free block
     |           ^

1 warning(s) emitted
[info] built over
memcheck: overrun: a write of 8 bytes to a block of 32 bytes from halloc, at bytes 32 to 39
  written by ! in fill <- main
  allocated by halloc in main
memcheck: use after free: a read of 8 bytes from a block of 32 bytes from halloc, freed, at bytes 0 to 7
  read by @ in main
  allocated by halloc in main
  freed by hfree in main
-144680345676153347
memcheck: 2 errors
exit 1
```

A text that is printed after its free is found too, although no `@` reads it: the memory
that a system call or `memcpy` uses is looked at first (`a read of 5 bytes by the system call
write`).

The check covers the heap, pools, arenas and C's `malloc`, not `alloc`: past the end of such
a mapping the processor itself often stops the program. Test with `--check-memory`, and
release without it: a normal build has nothing of it.

### Try it: one cell too many

<!-- exercise: fence --check-memory -->

This word adds up the squares from 0 to n - 1. The sums are right, and yet it writes past
the end of its block. The exercise is built with `--check-memory`, so the tests fail and
say where. Mend it.

```l2 start
import stdlib.sl
import hma.sl

[* | n:int] -> [* | sum:int]
word square-sum
  let n in
    n 8 * halloc
    let buf in
      n 1 + for i in buf i 8 * + i i * ! end
      0 n for i in buf i 8 * + @ + end
      buf hfree
    end
  end
end
```

```l2 tests
import test.sl

test "0 + 1 + 4 is 5"
  3 square-sum 5 assert=
end

test "nothing gives 0"
  0 square-sum 0 assert=
end
```

<details>
<summary>Hints</summary>

1. For n = 3 the block has the cells 0, 1 and 2. Which ones does the first loop write?
2. `n for i in` counts from 0 to n - 1. That is all of them, and no `1 +` is needed.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import hma.sl

[* | n:int] -> [* | sum:int]
word square-sum
  let n in
    n 8 * halloc
    let buf in
      n for i in buf i 8 * + i i * ! end
      0 n for i in buf i 8 * + @ + end
      buf hfree
    end
  end
end
```

Worth keeping: a right result does not mean that the memory is used rightly. Test with
`--check-memory`.

</details>

## When memory runs out

When `alloc`, `realloc`, `halloc` or `hrealloc` cannot get memory, they call the
out-of-memory handler, if one is set. A handler is a word `[*] -> [*]`, set with
`&WORD oom_handler!`. It can free a spare block, and the allocation is tried once
more. If that fails too, the program prints `out of memory: N bytes in WORD` and
exits with status 1.

Code that wants to handle the failure itself uses `try_alloc` and `try_halloc`.
They leave 0 instead of ending the program. Their effects say so, `ptr|0`, so the compiler
warns when the address is used before it was tested:

```l2
import stdlib.sl
import hma.sl

word main
  1 50 shl try_alloc          # a petabyte
  let block in
    block if block 1 50 shl free else "try_alloc failed" puts end
  end
  64 try_halloc
  let block in
    block if "try_halloc worked" puts block hfree else "try_halloc failed" puts end
  end
  0
end
```

```output
try_alloc failed
try_halloc worked
```

A handler that frees a spare block:

<!-- file: oom.sl -->

```l2
import stdlib.sl
import lang/gvars.sl

global spare

# Frees the spare block, so the retry may work.
[*] -> [*]
word give-back
  "low on memory: freeing the spare block" puts
  spare@ dup if 1048576 free 0 spare! else drop end
end

word main
  1048576 alloc spare!
  &give-back oom_handler!
  1 50 shl alloc ignore        # fails, calls give-back, fails again
  "not reached" puts
  0
end
```

```bash
l2 run oom.sl; echo "exit $?"
```

```text
low on memory: freeing the spare block
out of memory: 1125899906842624 bytes in alloc
exit 1
```

### Try it: too much to ask for

<!-- exercise: buffer -->

`buffer` shall leave a block of n bytes and 1, or two zeros when there is not enough
memory. `alloc` would end the program then.

```l2 start
import stdlib.sl

[* | n:int] -> [*, addr:ptr | ok:bool]
word buffer
  # your code goes here
end
```

```l2 tests
import test.sl

test "a small one"
  4096 buffer 1 assert=
  dup 0 assert!=
  4096 free
end

test "a petabyte is too much"
  1 50 shl buffer 0 assert=
  0 assert=
end
```

<details>
<summary>Hints</summary>

1. `try_alloc` does not end the program. It leaves 0 when it fails.
2. 0 is false, and an address is true. So look at a copy of the result with `dup if`, and
   leave a 1 on top of the address. In the other branch the 0 is there already: put one
   more on it.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl

[* | n:int] -> [*, addr:ptr | ok:bool]
word buffer
  try_alloc
  dup if 1
  else 0
  end
end
```

Worth keeping: `alloc` is right when the program cannot go on without the memory,
`try_alloc` when it can.

</details>

## Exercises

1. `tally` prints the lines in the order first seen. Print them sorted by
   count, highest first. `list q( CODE ) da_sort_by` sorts a list. The code between `q(` and
   `)` is called with two elements, `a` and `b`, and leaves a number: negative when `a` goes
   first, positive when `b` goes first. Equal ones keep their order.
2. Write `words-in` (`[* | text:str] -> [* | n:int]`): the number of words in a
   text, using `split_ws` (it returns a string list; free it with
   `strlist_free`). Check with `halloc_count` that it leaks nothing.

### Solutions

1. Before `list report`:

```l2
# docs:skip-check (an addition to examples/tutorials/tally.sl)
list q( Entry.count@ swap Entry.count@ - ) da_sort_by drop
```

The code leaves `b.count - a.count`: negative when `a` has the larger count, so larger counts
come first.

2.:

```l2
import stdlib.sl
import str.sl

[* | text:str] -> [* | n:int]
word words-in
  split_ws
  let sl in
    sl strlist_len
    sl strlist_free
  end
end

word main
  halloc_count let before in
    "the quick  brown fox" words-in puti cr
    halloc_count before - puti " blocks leaked" puts
  end
  0
end
```

```output
4
0 blocks leaked
```

## Next steps

- [structs.md](structs.md): data with named parts.
- [containers.md](containers.md): arrays, maps, queues and sets.
- [debugging.md](debugging.md): the run-time checks and the crash report.
