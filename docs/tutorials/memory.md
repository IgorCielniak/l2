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
| `mem.sl` | `alloc` `[* \| size] -> [* \| addr]` | `free` `[*, addr \| size] -> [*]` | large blocks, a few at a time |
| `hma.sl`, the heap | `halloc` `[* \| size] -> [* \| addr]` | `hfree` `[* \| addr] -> [*]` | many objects of mixed sizes |
| `pool.sl` | `pool_alloc` `[* \| pool] -> [* \| addr]` | `pool_release` `[*, pool \| addr] -> [*]` | many objects of one size |
| `arena.sl` | `arena_alloc` `[*, arena \| size] -> [* \| addr]` | `arena_free`, all at once | everything that dies together |

`stdlib.sl` imports `mem.sl`; the others are imported by name.

`alloc` maps fresh pages from the kernel. The memory is zeroed. `free` needs
the size you asked for, because the kernel unmaps by size:

```l2
import stdlib.sl

word main
  100 alloc
  let buf in
    buf 42 !            # the first cell
    buf @ puti cr
    buf 100 free
  end
  0
end
```

```output
42
```

Each `alloc` is a system call and takes at least a page (4096 bytes). That is
fine for a buffer, and slow for a million small objects.

## The heap

`halloc` takes memory from `hma.sl`'s heap, a general allocator. `hfree` needs
only the address. Most of the stdlib uses the heap: a string from `str_copy`,
`str_cat`, `to_lower` or `int>str`'s callers is a heap block, and you free it
with `str_free` (`[*, addr | len] -> [*]`).

`halloc_count` (`[*] -> [* | n]`) is the number of heap blocks in use. It is a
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

## Many objects of one size: a pool

`tally` keeps one entry per distinct line. An entry is a struct:

```l2
# docs:skip-check (a part of examples/tutorials/tally.sl)
struct Entry
  field text ptr        # the first spelling (in the arena)
  field len u32
  field count u32
end
```

`Entry.size` is 16. `Entry.count@` reads 4 bytes and `Entry.count!` writes 4
bytes. All entries have the same size, so a pool is the right allocator. A pool
hands out objects in O(1), takes them back in O(1), and `pool_free` unmaps all
of them at once:

```l2
import stdlib.sl
import pool.sl

struct Entry
  field text ptr
  field len u32
  field count u32
end

word main
  Entry.size pool_new
  let pool in
    pool pool_alloc
    pool pool_alloc
    let a b in
      a 3 Entry.count!
      b 4 Entry.count!
      a Entry.count@ b Entry.count@ + puti cr
      pool pool_len puti " in use" puts
      pool b pool_release
      pool pool_len puti " in use" puts
    end
    pool pool_free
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

## Memory that dies together: arenas

An arena hands out memory by moving a pointer. Nothing is freed one by one:
`arena_free` gives back everything at once. That suits data with one lifetime,
such as the text of all entries, which lives until the report is printed.
`arena_strdup` (`[*, arena, addr | len] -> [*, addr | len]`) copies a string
into an arena:

```l2
import stdlib.sl
import arena.sl

word main
  4096 arena_new                # chunks of 4 KiB
  let arena in
    arena "apple" arena_strdup
    arena "pear" arena_strdup
    puts puts
    arena arena_free            # both strings at once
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
#entry-for [*, map, list, pool, arena, addr | len] -> [* | entry]
# The line's entry: the one of its lower-case key, or a new one.
word entry-for
  let map list pool arena line:str in
    arena-scope
      arena_current line arena_strdup to_lower!
      let key:str in
        map key smap_get if nip ret end
        2drop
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

`to_lower!` changes the copy in place. The `ret` leaves the scope early, and the
scratch arena is freed anyway. `smap_set` copies the key into the map's own
memory, so the map does not care that the scratch copy goes away.

Scopes nest, and a word called inside a scope sees it as `arena_current`.

## Containers in an allocator

The containers (`dyn_arr.sl`, `hashmap.sl`, `pq.sl`, `deque.sl`, `strbuf.sl`)
take their memory from the heap by default. Each has a `_new_in` word that
takes an allocator instead. An allocator is a record of three quotations:
alloc, free and realloc. `arena_allocator` (`[* | arena] -> [* | A]`) makes one
from an arena:

```l2
import stdlib.sl
import arena.sl
import blk.sl
import dyn_arr.sl

word main
  halloc_count
  65536 arena_new
  let before arena in
    arena arena_allocator
    let A in
      4 A da_new_in              # a dyn_arr whose memory is the arena's
      100 for i in i da_push end
      dup da_len puti " cells" puts
      da_free                    # frees nothing: the arena owns the memory
      A allocator_free
    end
    arena arena_free
    halloc_count before - puti " heap blocks left" puts
  end
  0
end
```

```output
100 cells
0 heap blocks left
```

The other allocators are `allocator_hma` (the default), `pool_allocator` and
`slab_allocator`. Free an allocator with `allocator_free` after the containers
that use it.

## The whole program

`main` makes the pool and the arena, then the list and the map, reads the lines,
prints the report, and frees everything in reverse order. At the end it prints
how many heap blocks are still in use:

```l2
# docs:skip-check (a part of examples/tutorials/tally.sl)
word main
  halloc_count
  Entry.size pool_new
  65536 arena_new
  let before pool arena in
    arena arena_allocator
    let A in
      16 A da_new_in
      64 smap_new
      let list map in
        0 4096 br_new
        let reader in
          while reader br_line do
            trim
            let line:str in
              line.len 0 == if continue end
              map list pool arena line entry-for
              dup Entry.count@ 1 + Entry.count!
            end
          end
          2drop
          reader br_free
        end
        list report
        map smap_free
        list da_free
      end
      A allocator_free
    end
    arena arena_free
    pool pool_free
    halloc_count before - "heap blocks left: " write_buf puti cr
  end
  0
end
```

Local names are identifiers: letters, digits and `_`. A `-` is not allowed in a
`let` name, which is why the count is called `before`.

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
[ctvm] mmap leak check failed: leaked_regions=1 leaked_bytes=65536 mmap_calls=14 munmap_calls=13 mremap_calls=0 anomalies=0
[ctvm]   65536 bytes at 0x7fab8ff30000 still mapped, mapped in mmap <- try_alloc <- arena.sl:__arena_chunk <- arena.sl:__arena_new <- arena_new <- main
[ctvm] fd leak check passed: leaked_fds=0 opened=0 closed=0 anomalies=0
exit 1
```

`--leak-check` writes no executable.

It sees mappings, not heap blocks: the heap's first megabyte is a static
region, so a forgotten `str_free` makes no system call to notice. That is what
`halloc_count` is for. [debugging.md](debugging.md#leaks-memory-and-file-descriptors)
has more.

## Overruns and use after free

A write past the end of a block, or into a block that is already free, often seems to work.
The program breaks later, somewhere else. This one has both mistakes, and
runs without a complaint:

<!-- file: over.sl -->

```l2
import stdlib.sl
import hma.sl

#fill [*, a | n] -> [*]
# Stores 0, 1, ... in n cells.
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
[info] built over
memcheck: overrun: a block of 32 bytes from halloc written past its end, at bytes 32 to 39
  allocated by halloc in main
  found when freed by hfree in main
-144680345676153347
memcheck: 1 error
exit 1
```

The first line of a report says what happened, the others which words allocated and freed the
block. An overrun is found when the block is freed, or at the end. A read of a free block
is not reported here, but it gives a strange number instead of the old value.
`--check-memory=full` looks at every read and write as it happens. The program is then much
slower:

```bash
l2s over.sl --check-memory=full -o over
./over; echo "exit $?"
```

```text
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

The check covers the heap, pools, arenas and C's `malloc`, not `alloc`: past the end of such
a mapping the processor itself often stops the program. Test with `--check-memory`, and
release without it: a normal build has nothing of it.

## When memory runs out

When `alloc`, `realloc`, `halloc` or `hrealloc` cannot get memory, they call the
out-of-memory handler, if one is set. A handler is a word `[*] -> [*]`, set with
`&WORD oom_handler!`. It can free a spare block, and the allocation is tried once
more. If that fails too, the program prints `out of memory: N bytes in WORD` and
exits with status 1.

Code that wants to handle the failure itself uses `try_alloc` and `try_halloc`.
They return a negative errno (-12, `ENOMEM`) instead of ending the program:

```l2
import stdlib.sl
import hma.sl

word main
  1 50 shl try_alloc          # a petabyte
  dup 0 < if "try_alloc failed: " write_buf puti cr else drop end
  1 50 shl try_halloc
  dup 0 < if "try_halloc failed: " write_buf puti cr else hfree end
  0
end
```

```output
try_alloc failed: -12
try_halloc failed: -12
```

A handler that frees a spare block:

<!-- file: oom.sl -->

```l2
import stdlib.sl
import gvars.sl

global spare

#give-back [*] -> [*]
# Frees the spare block, so the retry may work.
word give-back
  "low on memory: freeing the spare block" puts
  spare @ dup if 1048576 free 0 spare! else drop end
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

## Exercises

1. `tally` prints the lines in the order first seen. Print them sorted by
   count, highest first. `da_sort_by` (`[*, arr | cmp] -> [* | arr]`) takes a
   comparison quotation `[*, a | b] -> [* | n]`: negative when `a` goes first,
   positive when `b` goes first. The sort is stable.
2. Write `words-in` (`[*, addr | len] -> [* | n]`): the number of words in a
   text, using `split_ws` (it returns a string list; free it with
   `strlist_free`). Check with `halloc_count` that it leaks nothing.

### Solutions

1. Before `list report`:

```l2
# docs:skip-check (an addition to examples/tutorials/tally.sl)
list q( Entry.count@ swap Entry.count@ - ) da_sort_by drop
```

The quotation gets two entries, `a` and `b`, and returns `b.count - a.count`:
negative when `a` has the larger count, so larger counts come first. Lines
with the same count keep their order.

2.:

```l2
import stdlib.sl
import str.sl

#words-in [*, addr | len] -> [* | n]
word words-in
  split_ws
  let sl in
    sl strlist_len
    sl strlist_free
  end
end

word main
  halloc_count
  "the quick  brown fox" words-in puti cr
  halloc_count swap - puti " blocks leaked" puts
  0
end
```

```output
4
0 blocks leaked
```

## Next steps

- [strings.md](strings.md): building and taking apart text.
- [containers.md](containers.md): arrays, maps, queues and sets.
- [debugging.md](debugging.md): the run-time checks and the crash report.
