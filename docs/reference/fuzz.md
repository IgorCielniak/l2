# Finding inputs that make a word fail (`l2 fuzz`)

(Part of the [language reference](README.md).)

- [An example](#an-example)
- [What the word is given](#what-the-word-is-given)
- [What is a failure](#what-is-a-failure)
- [How it searches](#how-it-searches)
- [Two words that must do the same](#two-words-that-must-do-the-same)
  - [The globals](#the-globals)
- [Another program that must do the same: `l2 compare`](#another-program-that-must-do-the-same-l2-compare)
- [Keeping a failure as a test](#keeping-a-failure-as-a-test)
- [Words that change files or start programs](#words-that-change-files-or-start-programs)
- [Options](#options)
- [Making values yourself (`lang/values.sl`)](#making-values-yourself-langvaluessl)

`l2 fuzz FILE.sl WORD` runs a word with many inputs and shows one that makes it fail,
made as small as possible. The word needs nothing but its effect.

## An example

```sl
# port.sl
import stdlib.sl
import str.sl

# The first letter after the colon.
[* | s:str] -> [* | c:int]
word port_name
    let a n in
        a n ":" index_of let i in
            i 0 < if 0 else a i + 1 + u8@ end
        end
    end
end
```

```console
$ l2 fuzz port.sl port_name
port_name: segmentation fault in word u8@ at stdlib/core/core.sl:236
  it reads 1 byte past the end of s
  called from port_name at port.sl:10

    ":" edge_copy port_name

  found after 41 runs, made smaller in 9 tries; --seed 1204409572 finds it again
  41 runs in 0.0 s, 322 places of the code reached, 9 inputs kept; seed 1204409572
```

The line in the middle is L2 code that repeats the failure. (`edge_copy`, of `lang/values.sl`,
gives a copy of the text that ends where the readable memory ends; with a plain literal
the word would read the byte that happens to follow.) The exit status is 0 when nothing
was found, 1 when something was, 2 when the word could not be tried.

## What the word is given

The kinds in the effect say it:

| In the effect | The values |
|---|---|
| `n:int`, `b:int`, `f:bool`, a kind over `int` | 0, 1, -1, the limits, numbers of every size, numbers the program compares with |
| `x:float` | the same, and NaN, the infinities, -0 and subnormals |
| `s:str` | empty, long, UTF-8, broken UTF-8, NULs, digits, the texts in the program, and texts made from those that reached new code |
| `addr:ptr, len:int` side by side | one text |
| an enum, a `bits` type | its values; any of its bits together |
| `p:Point` (a struct) | a real one, each field filled by its own kind, structs inside it and structs it points to as well |
| a variant | a record of one of its cases |
| `fd:Fd` | the reading end of a pipe with some bytes in it |
| `xs:List(int)`, `xs:Arr(int)`, also of `float`; `l:List(str)` | empty, long, in order, the same value again, mixed; a `List` can grow and be freed |
| no kind | integers, with a note |

An address and a length are one text when their names say so: `addr`/`len`,
`s_addr`/`s_len`, `s`/`s_len`, `a`/`alen`, or `buf`, `src`, `dst`, `data`, `text`,
`bytes`, `str`, `ptr`, `p` or `s` before `len`. The same holds for two fields of a
struct. Such a text can be written to: a word that fills a buffer gets one.

A plain `ptr` is refused, because nobody knows how many bytes are there:

```console
error[fuzz-refused]: l2 fuzz: cannot make values for `p` of blind: it is a plain ptr,
and nobody knows how many bytes are there. Write `p:str` for a text or a buffer with its
length, a struct's name (`p:Point`), or a word that takes those and calls this one
```

The last way is the one for a word that takes something another word makes (a parsed
document, a compiled regex): write a word that takes the text, makes the thing, uses it
and frees it, and fuzz that.

```sl
import json.sl

[* | s:str] -> [*]
word json_round
    json_parse dup if dup json_to_str str_free json_free else drop end
end
```

Each text and each struct is in memory of its own whose end is where the readable memory
ends, so one byte too far is a crash, not luck.

A private word (`__step`) of FILE can be fuzzed by its name; one of another file, or one in
a `private` block, as `FILE.sl:step`.

## What is a failure

- a crash (a signal), also from a stack that overflows;
- another number of cells left than the effect says (any of its `||` alternatives will
  do), cells below the inputs changed, something left on the return stack;
- a write before an input's start or past its end;
- memory of the allocators used wrongly: past a block's end, after its free, freed twice
  (the program is built with [`--check-memory=full`](machine.md));
- a text left that cannot be read. When the last cell left is a number of 0 or below, the
  word said no, and what is under it is not looked at;
- the program's end: `exit`, `die`, no memory left (a word that takes as much as a number
  says needs `--range` for that number);
- a run that takes longer than `--limit` (1000 ms);
- with `--leaks`, a block that is not freed and that nothing the word left, or was given,
  leads to. A block a word keeps for its next call is no leak: it is one only when more
  runs leave more blocks.

A word can check more: end the program when something that must hold does not
(`streq not if "it reads back otherwise" die end`), and that is a failure too.
`tools/l2tests/fuzz_stdlib.sl` has such words for the standard library.

A `throw` is how a word says no, so it is no failure; with `--throws-fail` it is.

The slowest run is shown when it took more than 20 ms: an input that keeps the program
busy may be a bug too.

## How it searches

The program is built with a counter at every branch of the code (the plugin
`plugins/fuzz.sl`), the standard library's code as well. An input that takes a new way
through the code, or goes round a loop another number of times than any before, is kept,
and most new inputs are kept ones with something changed. The numbers and texts in the
word and in everything it calls are tried too, so `dup 8080 ==` and `"GET /" starts_with?`
are found quickly.

One process makes thousands of runs a second; only a failure costs a new process. Nothing
else is reset between two runs, so a word that keeps something in a global is seen
as it is used in a program. A failure is always tried again in a fresh process, and
when it does not come again there, the report says so.

`--seed N` repeats a run exactly, with the same options and the same program.

## Two words that must do the same

`l2 fuzz --same OLD NEW FILE.sl` gives both words the same inputs. It is a finding when
they leave different values (the texts and the structs themselves are compared, not their
addresses), leave different bytes in the texts and structs they were given, write
different output, or when only one throws, or they throw different things:

```console
$ l2 fuzz --same spaces blanks count.sl
blanks: does not do what spaces does
spaces: n = 0
    inputs after it: s = "\t"
blanks: n = 1
    inputs after it: s = "\t"

    "\t" blanks
```

An address of a block the words made is compared as "an address" when its kind does not
say what is there.

A pair that must always do the same can be written into the source as a
[law](laws.md): `law OLD => NEW`. The compiler then uses it too, and
`l2 fuzz --laws FILE.sl` and `l2 test` test it.

### The globals

What the words leave in the program's globals (`global`, `sized_global`, the other data
and bss its files and modules reserve) is compared too, and what the program can read again
of its thread's cells: `rand`'s state, the last error of json.sl and regex.sl, `bw_stdout`'s
buffer. Every run of either word starts from the same state, the one the program has before
`main`.

```console
two: does not do what one does
one: n = 0
    global hits = 1
two: n = 0
    global hits = 2
```

A global with the address of a block from the heap is the same when the blocks are: as
big, and with the same bytes, addresses in them followed the same way. Two literals are
the same when their text is.

Some globals change by themselves: one that holds the time, say. When a global differs, both
words run three times more, and it counts only when the first word leaves the same each
time. Else it is left out from then on, and the end of the output says so:

```console
keep and keep2: no difference found
  globals written and compared: `last`, `last_n`, `tab`
  left out: `when` (not the same after two runs of the first word)
```

A global that leads to more than 1 MB of memory is `compared in part`. A global with the
address of memory from the kernel (`mmap`, `alloc`) is left out: its size is not known.

Not compared, and not told: other scratch memory of the standard library's words, data
in an `:asm` word's own section, the working directory, signal handlers, open files, and
how much memory is allocated (but a leak, with `--leaks`). `main` has not run: a word that
needs what it sets up fails with every input or does little, for both words.

## Another program that must do the same: `l2 compare`

Often another program already does what your word should do: one of the system's, a few lines of Python,
the version in C that you are replacing. `l2 compare FILE.sl WORD -- PROGRAM ARGS` gives both
the same inputs until they differ, and makes the input as small as it gets:

```console
$ l2 compare text.sl count_words -- wc -w
count_words and wc -w
do not do the same:

    "a\na" count_words

  the word:    1
  the program: 2

  found after 48 inputs, made smaller in 28 tries; --seed 2008584492 finds it again
```

- The program is started once for each input. It reads the values on its standard input, each on a
  line of its own; a single text is given as it is, without a line end after it.
- Where `{NAME}` stands in its arguments, the input with that name is put there, and is not on the
  standard input: `l2 compare calc.sl power -- python3 pow.py {base} {exponent}`.
- It must write what the word writes, and then the values the word leaves, each on a line. Spaces and
  line ends at the end do not count, and a float may be written in another way (`1e3`, `1000.0`).
- Where the word throws, the program must end with another exit status than 0.
- Texts are valid UTF-8, unless `--bytes` is given. Where a line end in a text would be taken for the end of
  the value (several values, arguments), it is a space.

Starting a program takes time: some 1,000 inputs a second for a small one, 150 for Python. With
`--lines` it is started for many at once. Each line of its input is one input then, its values with
tabs between them, and the same line of its output is the answer, `error` where the word throws:

```bash
l2 compare calc.sl floordiv --lines -- python3 -c '
import sys
for line in sys.stdin:
    a, b = map(int, line.split("\t"))
    print(a // b if b else "error")'
```

That makes some 30,000 a second. `--time`, `--runs`, `--seed`, `--range`, `--max-text`, `--memory` and
`--allow-system` are those of `l2 fuzz`, and so is the exit status: 0 when no difference was found, 1
when one was. A word that crashes is told of as `l2 fuzz` does.

## Keeping a failure as a test

With `--save` the failure is written to `tests/fuzz_WORD.sl` (beside the nearest
`project.sl`, or beside the file): a test in the form of [`test.sl`](../tutorials/testing.md)
that `l2 test` runs. It fails until the bug is gone.

## Words that change files or start programs

The word runs in a process that the kernel keeps from doing harm (a seccomp filter): it
may use memory, its own descriptors, the clocks, and open files for reading. Every other
system call (opening for writing, `unlink`, `mkdir`, `fork`, `execve`, sockets, `kill` of
another process, threads) is stopped before it happens, and is reported with the way to
it:

```console
save_all: makes a system call that is not allowed here: open, for writing
  in open_file at stdlib/fs.sl:313
  called from fs.sl:__fs_write at stdlib/fs.sl:376
  called from save_all at save.sl:4
```

So any word can be tried without looking at it first. What to do with such a word is up to
you: fuzz the part that computes, or give `--allow-system`, which lets it do everything,
in a directory where that is no harm. What a word writes to standard output is thrown
away.

## Options

| Option | |
|---|---|
| `--time S` | how long, in seconds (10) |
| `--runs N` | at most N runs |
| `--seed N` | the inputs of the run that printed N |
| `--save` | the failure as a test |
| `--laws` | instead of `WORD`: test the [laws](laws.md) of the file, `--time` seconds each (2) |
| `--all` | go on after a failure; each different one is told once |
| `--throws-fail` | a throw is a failure |
| `--leaks` | a leak is a failure |
| `--range NAME=LO..HI` | the numbers for one input (for a count that is multiplied, say) |
| `--max-text N` | the most bytes of a text (256) |
| `--limit MS` | the time a run may take (1000) |
| `--memory MB` | the memory the process may have (1024): past it an allocation fails |
| `--fast` | the memory is checked when it is freed and after each run, not at every access: about four times as fast, but a read of freed memory, or one past the end of a block of the heap, is not seen |
| `--allow-system` | no filter for system calls |
| `--compiler PATH` | the compiler |

Any other option goes to the compiler (`-I DIR`, `-D NAME`, `-O2`).

## Making values yourself (`lang/values.sl`)

`stdlib/lang/values.sl` is the part that makes the values, for other libraries and for tests of
your own:

```sl
import stdlib.sl
import lang/values.sl

struct Point field x i32 field y i32 end

sized_global seed 24

[*, n:int, s:str | p:Point] -> [*]
word my_word 2drop 2drop end

word main
    seed 5 xs64_init
    values ( n:0..100 s:str p:Point ) let vs:Vals in    # what the values are made from
        vs vals_case let c in                           # room for one value of each
            vs c seed vals_draw                         # random ones
            vs c vals_push                              # n s p on the stack, the Point a real one
            my_word
            vs vals_damage 0 >= if "written before an input" puts end
            64 strbuf_new vs c "my_word" vals_source    # the call as L2 code
            strbuf_str puts
        end
    end
    0
end
```

A case is only numbers and bytes, so it can be kept, copied (`vals_copy`), changed in a
few places (`vals_mutate`) and made smaller while a word of yours says it still fails
(`vals_shrink`). `vals_build` makes the memory, at the same addresses each time.
`vals_show` writes the values something left. `NAME:LO..HI` is an integer in that range.
A description can also be made at run time (`256 vals_new "n" 0 100 vals_int`).
