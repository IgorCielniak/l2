# User-defined modifiers

Modifiers of your own, such as `inline` and `must-use` are. (Part of the [language
reference](README.md).)

- [Modifiers without code](#modifiers-without-code)
- [What the checks are told: `allocator`, `known-as`](#what-the-checks-are-told-allocator-known-as)
- [`lang/modifiers.sl`](#langmodifierssl)
- [Promises: `lang/never.sl`](#promises-langneversl)
- [Promises about the stacks: `lang/max_stack.sl`](#promises-about-the-stacks-langmax_stacksl)
- [Data that belongs to a lock: `lang/lock_guards.sl`](#data-that-belongs-to-a-lock-langlock_guardssl)
- [A start that is already finished: `lang/prepared.sl`](#a-start-that-is-already-finished-langpreparedsl)
- [Worked examples](#worked-examples)

The language's own modifiers are listed in [Definitions](definitions.md#modifiers). This page
has those the library adds, and how to make one.

A modifier of your own is a name written next to a definition, as `inline` or
`noinline` are, whose handler runs at compile time with the definition's handle.
`ct-modifier-define [*, name, handler, place | kinds]` makes one: `handler` names
a compile-only word `[* | handle:any] -> [*]`; `place` is `"prefix"` (written before
`word` or `:asm`, as `inline` is), `"suffix"` (after the definition's `end` or
`;`, as `noinline` is) or `"both"`; `kinds` is a list of `"word"` and `":asm"`,
or nil for both. A modifier name at the top level is the modifier; anywhere else
it is an ordinary call of whatever has that name (and so is one that is only a
suffix, not on the line of a definition's end, when a word has its name). Its arguments, if any, follow
it, and its handler reads them with the parser words (`next-token`, ...).

A suffix handler runs when it is read, the definition just before it complete. A
prefix handler runs before its definition is read: what it changes is applied
when the definition is complete, and the handle cannot be read before then; a
word it names with `ct-modifier-later` runs with the handle once it is. Modifiers
run in the order they are written. A modifier that is not followed by (prefix) or
does not follow (suffix) a definition is `definition-modifier-invalid`, as is one
used on a kind it does not take.

A suffix changes the word or `:asm` right before it. After an `extern`, `const`,
`global`, `struct`, `enum`, `bits`, `variant`, `callback`, `macro` or `import` the
built-in ones are `definition-modifier-invalid`, except those that say something of
an `extern`'s C function: `pure`, `must-use`, `noreturn`, `returns-twice` and
`takes-format`.

What the handler can do with the handle:

| Word | Effect |
|---|---|
| `ct-def-name`, `ct-def-kind` | its name; `"word"` or `":asm"` |
| `ct-def-place` | where it is: a source origin (`source-origin-start-line`, ...) |
| `ct-def-tokens` | a word's body (a Syntax value without `word NAME` and `end`); nil for `:asm`. In a file imported `as` a name, its names with that name before them |
| `ct-def-effect` | `[* \| h:any] -> [*, in:any \| out:any]`: its stack effect's counts, nil nil when it has none |
| `ct-def-priority`, `ct-def-flag?` | its priority; whether a flag (`inline`, `preserve`, `noinline`, `noreturn`, `returns-twice`, `must-use`, `pure`, `wrapping`, `takes-format`, `throws`, `immediate`, `compile-only`, `runtime-only`) is set |
| `ct-def-set-flag` | `[*, h:any, bool \| on:any] -> [*]`: sets or clears a flag |
| `ct-def-set-priority`, `ct-def-rename` | `[*, h \| n]`, `[*, h \| name]` |
| `ct-def-set-effect` | `[*, h:any, in:any \| out:any] -> [*]`: the effect the stack check takes for it |
| `ct-def-set-body` | `[*, h:any \| body:any] -> [*]`: a new body (a string or Syntax) |
| `ct-def-wrap` | `[*, h:any, before:any \| after:any] -> [*]`: `before` runs first, `after` wherever the body is left (its end, `ret`, `?ret`, `break`, a throw), as a `defer` (so it leaves the stack as it found it) |
| `ct-def-tag`, `ct-tags-of` | `[*, h:any, tag:any \| value:any] -> [*]` tags it; a map of its tags |
| `ct-defs-tagged` | `[* \| tag:any] -> [* \| list:any]`: the handles of the definitions with the tag, in order |
| `ct-modifier-error`, `ct-modifier-warning` | an error or a warning (`warning-modifier`) at the modifier |
| `ct-modifier-name`, `ct-modifier-place` | the running modifier's name, and `"prefix"` or `"suffix"` |

A handler can also define words (`ct-def-register-source`, `emit`: read after
the definition's last modifier) and subscribe to compiler events (`ct-event-subscribe`). A program with no modifier of its
own pays nothing for them.

```l2
import stdlib.sl

# "> NAME" printed when the word starts, "< NAME" wherever it is left.
[* | h:any] -> [*]
word traced-h
  dup ct-def-name
  let h name in
    h "\"> " name string-append "\" puts" string-append
    "\"< " name string-append "\" puts" string-append ct-def-wrap
  end
end
compile-only
# A warning when the word's body has more than 3 tokens.
[* | h:any] -> [*]
word leaf-do
  ct-def-tokens syntax-length 3 > if "not a leaf: too long" ct-modifier-warning end
end
compile-only
# leaf-do run once the definition is read (at once after it, later before it).
[* | h:any] -> [*]
word leaf-h "leaf-do" ct-modifier-later end
compile-only
[*] -> [*]
word defs
  "traced" "traced-h" "suffix" nil ct-modifier-define
  "leaf" "leaf-h" "both" list-new "word" list-append ct-modifier-define
end
compile-only
compile-time defs

[* | n:int] -> [* | int]
word half 2 / end leaf traced
[* | n:int] -> [* | int]
leaf
word first dup 0 < if drop 0 ret end 1 + end traced

word main
  10 half puti cr
  -5 first puti cr
  0
end
```

```output
> half
< half
5
> first
< first
0
```

`first` is left at its `ret`, and the wrap's `after` runs there too. `leaf` is
written as a suffix (on the line of `half`'s `end`) and as a prefix (on a line of
its own before `first`, under the effect); the second warns, `warning[warning-modifier]: not a leaf:
too long`, at the modifier. Its handler reads the body in `leaf-do`, which
`ct-modifier-later` runs at once after a definition and once the definition is
read before one.

## Modifiers without code

A modifier that only sets flags is one line. The language's own (`inline`, `preserve`,
`priority`, `noinline`, `noreturn`, `returns-twice`, `must-use`, `pure`, `wrapping`,
`takes-format`, `throws`, `immediate`, `compile-only`, `runtime-only`, `runtime`) are made so in
`stdlib/core/marks.sl`, which the compiler reads before a program:

```l2
import stdlib.sl
import core/control.sl

# The one place that writes to the disk: not copied, and its result is looked at.
modifier-word door after sets noinline must-use ;

[* | n:int] -> [* | written:int]
word store 2 * end door

word main 21 store puti cr 0 end
```

```output
42
```

`modifier-word NAME [before [WORD...] | after] sets FLAG... ;`: written `before` a
definition (one of the WORDs has to follow, when they are given), `after` its end, or
either way when none is said. The flags are those of `ct-def-set-flag`.
`modifier-word NAME after name allocator ;` (or `name known-as`) makes one that a name
follows, for the two below.

## What the checks are told: `allocator`, `known-as`

The compiler follows memory, overflow and a null address through your words by reading
their code, that of `:asm` words included. What no code can show is said with a mark:

- `end allocator NAME`: what is [`own`](definitions.md#who-frees-it-own-and-tmp) in the
  word's effect is memory of NAME's. An `own` output is made by it, an `own` input is given
  back to it, and memory given to a word of another allocator is a warning. The library's
  are `heap` (`halloc`, `hfree`), `pages` (`alloc`, `free`), `small` (`salloc`, `sfree`)
  and `blocks` (`blk_alloc`, `blk_free`); `any` says that the code does not show which.
- `end known-as WORD`: the word does what the library's WORD does with the same cells, and
  the compiler takes it for that one: `known-as +` is checked by `--check-overflow`, and
  its types are those of `+`. WORD has to be a word of the library that the program
  imports, with as many inputs and outputs.

```l2
import stdlib.sl
import hma.sl

# A pool of your own (here it only passes on what the heap gives).
[* | size:int] -> [* | own ptr]
word pool-take halloc end allocator pool

[* | own ptr] -> [*]
word pool-give hfree end allocator pool

[*, a:int:rax | b:int:rcx] -> [* | int:rax]
:asm plus { add rax, rcx }
; known-as +

word main
    24 pool-take let p:ptr in
        p 20 22 plus !
        p @ puti cr
        p pool-give
    end
    0
end
```

```output
42
```

With `p hfree` in its place the compiler says

```
warning[warning-memory]: the memory `pool-take` makes (line 18) is given to another allocator: it is freed with `pool-give`
```

`l2s --emit-touches FILE` shows what the compiler reads off the `:asm` words a program
calls, a line each: for each input, the lowest first, whether what it points to is read
(`r`) or written (`w`), whether the input is kept in memory (`k`), `!` where that is
sure to happen, `-` when it is none of them; after `->` for each output the inputs it is made of
(`=` when it is that input, unchanged), `m` for something loaded, `p` for a place in the program or on the stack, `c` for a number; `other` when it goes to
memory that no input leads to (1 reads, 2 writes, 4 a system call). `not known` is an
`:asm` word that is not followed: nothing is taken for granted about it.

```
u8! w! k ->
strlen r! -> 0m
```

## `lang/modifiers.sl`

`import lang/modifiers.sl` gives modifiers made with the API, and words that make more
(each written before a definition or after its end):

| Modifier or word | Effect |
|---|---|
| `tag KEY VALUE` | tags the definition (`ct-tags-of`, `ct-defs-tagged`); VALUE is a string's text, an integer or a word |
| `hot` | inline at every call |
| `traced`, `timed` | `> NAME` and `< NAME` on stderr where the word starts and is left; `NAME: N ns` on stderr each time it is left |
| `leaf`, `nosys` | an error (`definition-modifier-error`) when the word calls a word that is not inline or `:asm`; when a chain of its calls reaches a `syscall` |
| `wrap-modifier [*, name, before \| after]` | a modifier wrapping words in the two texts (strings or nil; `{name}` is the word's name) |
| `check-modifier [*, name \| checker]` | a modifier running the word `checker [* \| handle:any] -> [*]` on the definition once it is read; it reports with `ct-modifier-error` or `ct-modifier-warning` |

## Promises: `lang/never.sl`

`import lang/never.sl` gives modifiers that promise what a word does not do, at any depth of
its calls. A broken promise is a compile error.

| Written | Promise |
|---|---|
| `no-alloc` | the word takes no memory |
| `never WORD` | it does not call WORD (a word, not a macro), nor take its address |
| `never syscall` | it makes no system call |
| `trust NAME PROMISE ...` | a line outside the words: NAME (a word or a C function) keeps these promises, on your word; it is not looked into |

They stand before a definition or after its end, several on one, next to `inline`,
`pure` or `must-use`:

```l2
import stdlib.sl
import math.sl
import lang/never.sl

extern long labs(long n)
trust labs no-alloc
trust each_sample no-alloc

[* | int] -> [* | int]
no-alloc inline word clamp16 -32768 max 32767 min end

# Calls f on each.
[*, buf:ptr, n:int | f:ptr(sample:a -> sample:a)] -> [*]
word each_sample
  let buf n f in
    n for i in buf i 8 * + dup @ f call ! end
  end
end

[* | int] -> [* | int]
word loud 20000 * clamp16 end no-alloc never syscall
[* | int] -> [* | int]
word level labs end must-use no-alloc
[*] -> [* | int]
word render { 1 -2 3 } 8 + dup 3 &loud each_sample @ level end no-alloc

word main render puti cr 0 end
```

```output
20000
```

A broken promise is told at the promise, with the shortest way to the call and the place
of the last call:

```text
error[promise-broken]: 'mix_audio' is no-alloc, but takes memory: mix_audio -> push_sample
-> da_push -> da_reserve -> a_realloc (called at stdlib/dyn_arr.sl:99)
```

(For `no-alloc` the way ends at the first word known to be an allocator.) A word that
makes the same promise itself is not looked into from outside: its own promise is.
One error is told in a compile, with the number of the others.

**What counts.** The source is read, not the program: every branch counts, also one that
never runs, and `-O0` and `-O3` say the same. The program is the same, byte for byte,
with the promises and without them.

**What takes memory.** The system calls `mmap`, `mremap`, `brk` (not `0 syscall.brk`, which
only asks) and `shmat`, a list literal `[ ... ]`, and the allocators of C (`malloc`, `strdup`,
...). `halloc`, `alloc`, arenas, pools and slabs are found by the system call they
come to, so an arena's `arena_alloc` counts: it maps a chunk when one is full. If yours never
fills, say `trust arena_alloc no-alloc`. Giving memory back (`hfree`, `free`) is no
allocation. The list is at the top of `stdlib/lang/never.sl`.

**Errors and `throw`.** A branch that handles an error is a branch: an allocation there
breaks the promise. `throw` of a code takes no memory; `throw_msg` and `err_new` make a record with
`halloc`, so they do. When you accept that, put the failing part in a word of its own (`word no-room "no room" throw_msg end`) and write `trust no-room no-alloc`.
`try` keeps `no-alloc`, with one exception it does not see: with more than 256 tries open at
once in a thread (as in hundreds of tasks), the next one takes a page of memory. It does not
keep `never syscall`: an error that nothing catches prints a message.

**Clocks.** `monotonic_ns`, `time` and the others keep `no-alloc`. They do not keep
`never syscall`: they read the clock without a system call where the kernel offers that, and
with one where it does not. When you know the machine, write `trust clock_read never syscall`.

**What cannot be followed** is an error too, `promise-unproved`, which names each such
word and what to write to vouch for it:

- a call of an address (`call`, `qcall`). An address counts as a call where it is taken:
  `&f call`, `&f quot da_map` and `q( ... )` are looked into, so `trust da_map no-alloc` does not
  hide what `da_map` is given there. An address that comes from elsewhere is yours to know.
- a C function;
- an `:asm` body that calls or jumps to an address. Its calls of words, by name or as
  `w_NAME`, are followed;
- for `no-alloc`, a system call whose number is not written right before it.

`trust` cannot be said of `call` itself, nor of a word that makes the same promise: give
the call a word of its own, and trust that.

**What a promise does not say.** It is about calls. A signal handler or another thread
runs beside the word, the kernel gives a page when it is first written, and bytes an `:asm`
body has with `db` are not read. What an option adds is not looked at either (the checks of
`--check-memory`, `--check-overflow`, `--profile`, ...), so a promise holds or breaks the
same with every option.

An eval looks at its text's promises when the whole text is read, before any of it runs; the
REPL does so after each input, and a program built with `--live` for each text sent to it
(only the promises in that text). What a word calls, and what a `trust` line names, may come
later in the same text, but not in a later one. With `--no-events` a promise is looked at
when its definition is read, so all of that must stand before it.

## Promises about the stacks: `lang/max_stack.sl`

`import lang/max_stack.sl` gives the modifier `max-stack N`: the word, with all it calls, takes at
most N bytes (a number, or a const that is one) of each of the three stacks. When it can take more, the compile fails. So a
thread or a task can have small stacks, and never runs over one.

| Written | Meaning |
|---|---|
| `max-stack 2048` | at most 2048 bytes of the data stack, as many of the return stack, as many of the native stack |
| `max-stack data 256 native 1024` | the stacks named (`data`, `return`, `native`), the others as they come |
| `stack-need WORD` | in a word's body: pushes `[*, data, return \| native]`, the bytes a thread that runs WORD needs, for `thread_spawn_sized` |
| `trust NAME max-stack N` | a line outside the words: NAME (a word or a C function) takes at most N bytes of each stack (or all three by name), on your word; it is not looked into |
| `trust NAME max-nested N` | at most N calls of NAME, a word that calls itself, are open at once |

```l2
import stdlib.sl
import threads.sl
import lang/max_stack.sl

# (fib calls itself with a smaller number: at most 25 deep from 25)
trust fib max-nested 25

[* | n:int] -> [* | int]
word fib dup 2 < if ret end dup 1 - fib swap 2 - fib + end
[* | n:int] -> [* | int]
word work fib end max-stack 4096

word main
  &work 25 stack-need work thread_spawn_sized if "no thread" die end
  dup thread_join puti cr thread_free
  0
end
```

```output
75025
```

The error is at the promise, with the way that goes deepest and what each word on it adds:

```text
error[max-stack-broken]: 'handler' promises max-stack 40, but can take 80 bytes of the native stack:
  handler 8 -> deep 8 -> puti 64
```

`l2 stack-depth FILE` prints the same for a whole program (see [the tools](../tools.md#how-deep-the-stacks-go)).

**What is counted.** How far each stack goes below where it was when the word was called:
a cell of the data stack is 8 bytes, a local (`let`) and a `for` are on the return stack,
return addresses and what `:asm` code pushes on the native stack (the word's own return address too). The
code the optimizer left is read, so a number is that of the build: `-O0` often takes more of the data
stack, `-O3` more of the native one. Each build checks its own. Every branch counts, also
one that never runs. The promise adds nothing to the program, but the word is not inlined.

**What cannot be followed** is an error too, `max-stack-unproved`, which names the way to it
and what to write:

- a word that calls itself: `trust NAME max-nested N`;
- a call of an address that is not known. One given as `&f` where the word is called is followed; a
  quotation `q( ... )` only where the optimizer put it in place of the call (`-O2`, `-O3`), so trust the word
  that calls it. A trusted word that calls an address needs its effect, for how many cells it
  leaves;
- a C function (the kernel's clock, which `clock_read` calls, counts as 4096 bytes): `trust cbrt max-stack 16384`. Be generous: the first call of one goes through the
  dynamic linker, which takes about 2 KB itself;
- a loop that leaves more on a stack in each round;
- `:asm` code that sets a stack's pointer to something else.

**Threads and tasks.** `stack-need` gives a little more than the word takes, for the thread's start; it is an
error when the need cannot be proved. `thread_spawn_sized` rounds up to pages. The stacks of
a task (async.sl) have a fixed size, which `max-stack data 16384 return 16384 native 131072` covers.

**What is not counted.** A signal handler that runs on the same stack, and the defers of the words outside of the promise
that a `throw` runs. Nothing is looked at with `--check` or `--no-events`, in an eval and in the REPL,
nor with `--check-memory`, `--check-threads`, `--leak-check`, `--heap-profile` and `--live`, which add
code of their own (`stack-need` gives 256 KB more there). In an eval and in the REPL `stack-need` gives
1 MB, 1 MB and 8 MB, more than a program's own stacks have; with `--no-events` it is an error. The other checks (`--check-rstack`,
`--check-overflow`, `--debug`) are counted.

## Data that belongs to a lock: `lang/lock_guards.sl`

`import lang/lock_guards.sl` lets the program say once which lock protects which data. A use of
the data where the lock is not held is a warning when the program is compiled.

| Written | Meaning |
|---|---|
| `lock-guards LOCK DATA ...` | a line outside the words: the globals, or the fields `S.field` of one struct, are used with LOCK held. LOCK is a global or a field too, and is the lock itself or holds its address |
| `needs-lock LOCK` | before a definition or after its end: who calls the word holds LOCK. In the word it counts as held, and a call without it is a warning |
| `trust NAME lock-guards` | a line outside the words: the uses in NAME are right, on your word |

```l2
import stdlib.sl
import lang/gvars.sl
import hma.sl
import threads.sl
import lang/lock_guards.sl

struct Queue
  field lock int
  field sum int
  field count int
end
lock-guards Queue.lock Queue.sum Queue.count

global stats_lock
global jobs_done
lock-guards stats_lock jobs_done

[*, q:Queue | n:int] -> [*]
word put-job
  let q:Queue n in
    n q.sum+!
    1 q.count+!
  end
end needs-lock Queue.lock

[* | q:Queue] -> [*]
word worker
  let q:Queue in
    q.lock.addr mutex_lock
    q 5 put-job
    q.lock.addr mutex_unlock
  end
  stats_lock mutex_lock 1 jobs_done+! stats_lock mutex_unlock
end

word main
  Queue.size halloc as Queue let q:Queue in
    0 q.lock! 0 q.sum! 0 q.count!          # no other thread knows it yet
    2 for &worker q thread_spawn if "no thread" die end end
    2 for thread_free end
    q.sum@ puti 32 putc jobs_done@ puti cr   # none is left
    q hfree
  end
  0
end
```

```output
10 2
```

Without the two words around `put-job`:

```text
warning[warning-lock-guards]: `put-job` needs the lock `Queue.lock`, which is not held here
```

**When a lock is held**: from `mutex_lock`, `rw_read_lock` or `rw_write_lock` to its unlock, on every
way through the word: `if`, loops, `match`, `ret`, `break`, and `defer` are followed. After
`mutex_trylock` it is held where the answer is not 0. With only `rw_read_lock` the data may
be read, not changed. For a field it has to be the lock of the same struct: `a.lock` does not help
`b.count`. A word that takes or gives back a lock for its caller is looked into.

**A word called with the lock held** needs no mark: when all its callers hold the lock,
its uses are right. If one does not, the warning says who. `needs-lock` puts the
warning at the call instead, and says it to the reader.

**What is not told**, as it is right without the lock:

- memory made in the word, or handed to it by callers that just made it, until it is stored somewhere;
- a word that frees the struct it was given;
- what runs before the first thread is started, and after a `thread_join`, `thread_free` or `wg_wait`;
- the atomic words (`atomic_load`, ...);
- a program that starts no thread.

**What it cannot see.** Where it is not known which lock is held, nothing is told, so no
warning does not mean no race. It does not see a use by address arithmetic (`q 8 + @`), one in
`:asm`, one of an address that was put in memory and read again, nor a lock made of atomics.
After one `thread_join` it takes all threads for ended. [`--check-threads`](../compiler.md#data-races-and-the-order-of-locks)
sees all of these while the program runs, but only on the ways it takes.

A read without the lock that is meant (a value that may be old) is for `atomic_load`, or for a word of its
own with `trust`. `-W no-lock-guards` turns the warning off. Files of the stdlib are not
looked at; `-D LOCK_GUARDS_ALL` looks at them too and names the words that could not be followed. The program is the
same, byte for byte, with the declarations and without them.

## A start that is already finished: `lang/prepared.sl`

What a word marked `prepared` does is done while the program is compiled, and the memory it
changed is saved in the executable:

```l2
import stdlib.sl
import hma.sl
import lang/prepared.sl

global squares                  # the address of a table

[*] -> [*]
word make-squares
    8000 halloc let t:ptr in
        1000 for i in t i 8 * + i i * ! end
        t squares!
    end
end prepared

word main squares @ 30 8 * + @ puti cr 0 end
```

```output
900
```

`make-squares` never runs in the finished program: `squares` leads to the table from the
first instruction on. That goes for globals and tables, and for memory taken with
`halloc`, `alloc`, an arena or `mmap`, so for maps, arrays and strings of the library too. It
is the program's own memory: it can be changed, grown and freed. What of it is not used is not
read from the disk. A map of 200000 names takes 90 ms to make at each start, and 0.4 ms to
have (with `--pie` 27 ms, as each address in it is put right then); the executable is as
much larger as the map (42 MB).

The words take and leave nothing, `[*] -> [*]`. There may be any number: they run in the order
they are written, before `main`. What they print is seen while compiling. The program is written
by each build, also when no source changed: a file they read may have.

What cannot be saved is an error at the word, which says what it was:

```
error[prepared]: what this word does cannot be saved: it asks for the time (system call 228)
```

So are a file left open, other processes and threads, random numbers, signal handlers, writing files,
the environment and the program's arguments. Files may be read: the program has what was in them
when it was compiled. With `--pie` a program is elsewhere each time it runs, and a number that
was worked out from an address (a hash of one) is an error as well.

The compiler runs the program twice for this, up to the end of those words, and compares the
two. C functions that remember something in their library (`malloc` does) cannot be used there.
A program that is run without being written (`--ct-run-main`) runs the words at its start.
`prepared` needs an executable: a library has no start.

## Worked examples

Each is a whole program. `test` tags words, and compile-time code after them
defines a word calling each:

```l2
import stdlib.sl

# test: the word ([*] -> [* | bool]) is one of the tests run-tests runs.
[* | h:any] -> [*]
word test-h "test" 1 ct-def-tag end
compile-only
[*] -> [*]
word defs "test" "test-h" "suffix" list-new "word" list-append ct-modifier-define end
compile-only
compile-time defs

[*] -> [* | bool]
word adds 1 2 + 3 == end test
[*] -> [* | bool]
word subtracts 5 3 - 3 == end test

# Defines run-tests: each test's name with "ok" or "FAIL".
[*] -> [*]
word gen-run-tests
  "test" ct-defs-tagged "word run-tests\n"
  let tests src in
    tests list-length for i in
      tests i list-get ct-def-name
      let n in
        src n string-append " if \"" string-append n string-append " ok\" else \"" string-append
        n string-append " FAIL\" end puts\n" string-append src!
      end
    end
    src "end\n" string-append ct-def-register-source drop
  end
end
compile-only
compile-time gen-run-tests

word main run-tests 0 end
```

```output
adds ok
subtracts FAIL
```

`export "CNAME"` names the word CNAME too, kept even when nothing calls it; with
`--artifact shared --c-abi`, the library's header has `l2_CNAME`:

```l2
import stdlib.sl

# The next token, a string literal: its text.
[*] -> [* | text:any]
word string-arg
  ct-parser-consume dup token-lexeme string-length 1 - 1 swap token-slice token-lexeme
end
compile-only

# export "CNAME": the word is also CNAME, kept in a program or library
# even when nothing calls it (--c-abi gives it the C function l2_CNAME).
[* | h:any] -> [*]
word export-h
  string-arg
  let h c in
    "preserve word " c string-append " " string-append h ct-def-name string-append " end\n" string-append
    ct-def-register-source drop
  end
end
compile-only
[*] -> [*]
word defs "export" "export-h" "suffix" list-new "word" list-append ct-modifier-define end
compile-only
compile-time defs

[*, any | any] -> [* | any]
word add-two + end export "sum2"

word main 2 3 sum2 puti cr 0 end
```

```output
5
```

`command "NAME"` collects words under names, and `dispatch` runs one:

```l2
import stdlib.sl

# command "NAME": the word runs when dispatch is given NAME.
[* | h:any] -> [*]
word command-h
  ct-parser-consume token-lexeme "command" swap ct-def-tag
end
compile-only
[*] -> [*]
word defs "command" "command-h" "suffix" list-new "word" list-append ct-modifier-define end
compile-only
compile-time defs

[*] -> [*]
word greet "hello" puts end command "hi"
[*] -> [*]
word leave "bye" puts end command "bye"

# Defines dispatch [*, addr:ptr | len:int] -> [*]: the command's word run, or
# "unknown command" printed.
[*] -> [*]
word gen-dispatch
  "command" ct-defs-tagged "word dispatch\n"
  let cmds src in
    cmds list-length for i in
      cmds i list-get
      let h in
        src "  2dup " string-append h ct-tags-of "command" map-get drop string-append
        " streq if 2drop " string-append h ct-def-name string-append " ret end\n" string-append src!
      end
    end
    src "  2drop \"unknown command\" puts\nend\n" string-append ct-def-register-source drop
  end
end
compile-only
compile-time gen-dispatch

word main
  "hi" dispatch
  "bye" dispatch
  "help" dispatch
  0
end
```

```output
hello
bye
unknown command
```

`memoize` renames the word and defines one of its name that looks a table up
first. The raw word's own calls of `fib` are calls of the new one (a call is of
the name's definition when the program is written out), so `fib` runs 41 times
for `40 fib`:

```l2
import stdlib.sl
import lang/gvars.sl

# memoize: a word [* | n:int] -> [* | r:any] keeps its results for n 0..1023 in a
# table; the word is renamed NAME-raw, and NAME looks the table up first.
[* | h:any] -> [*]
word memoize-h
  dup ct-def-name
  let h n in
    h n "-raw" string-append ct-def-rename
    "sized_global " n string-append "-memo 8192\n" string-append
    "word " string-append n string-append "\n" string-append
    "  dup 0 >= over 1024 < and if\n" string-append
    "    dup 8 * " string-append n string-append "-memo + @ dup if nip 1 - ret end drop\n" string-append
    "    dup " string-append n string-append "-raw tuck 1 + swap 8 * " string-append n string-append "-memo + swap !\n" string-append
    "    ret\n  end\n  " string-append n string-append "-raw\nend\n" string-append
    "(memoize)" ct-tokenizer-run ct-parser-inject
  end
end
compile-only
[*] -> [*]
word defs "memoize" "memoize-h" "suffix" list-new "word" list-append ct-modifier-define end
compile-only
compile-time defs

global calls

[* | n:int] -> [* | any]
word fib 1 calls+! dup 2 < if ret end dup 1 - fib swap 2 - fib + end memoize

word main
  40 fib puti cr
  calls @ puti cr
  0
end
```

```output
102334155
41
```

`traced` here is made by `wrap-modifier`, printing on stdout (lang/modifiers.sl's
prints on stderr); defining a modifier's name again replaces it:

```l2
import stdlib.sl
import lang/modifiers.sl

[*] -> [*]
word defs
  "traced" "\"> {name}\" puts" "\"< {name}\" puts" wrap-modifier
end
compile-only
compile-time defs

[* | n:int] -> [* | m:any]
word clamp dup 9 > if drop 9 ret end end traced

word main
  12 clamp puti cr
  3 clamp puti cr
  0
end
```

```output
> clamp
< clamp
9
> clamp
< clamp
3
```

`deprecated "TEXT"` renames the word and defines an immediate word of its name
that warns at each use (`ct-parser-warning`, at the parser's input) and compiles
a call of the renamed one: here `warning[ct-warning-raised]: old-add is
deprecated: use +` at `old-add` in `main`:

```l2
import stdlib.sl

# deprecated "TEXT": each use of the word warns "NAME is deprecated: TEXT".
[* | h:any] -> [*]
word deprecated-h
  ct-parser-consume token-lexeme
  let h text in
    h ct-def-name
    let n in
      h n "-old" string-append ct-def-rename
      "word " n string-append " \"" string-append n string-append " is deprecated: \" " string-append
      text string-append " string-append ct-parser-warning `" string-append n string-append
      "-old` emit end\nimmediate compile-only\n" string-append
      ct-def-register-source drop
    end
  end
end
compile-only
[*] -> [*]
word defs "deprecated" "deprecated-h" "suffix" list-new "word" list-append ct-modifier-define end
compile-only
compile-time defs

[*, int | int] -> [* | int]
word old-add + end deprecated "use +"

word main 2 3 old-add puti cr 0 end
```

```output
5
```
