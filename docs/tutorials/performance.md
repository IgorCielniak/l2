# Performance: measure, change, measure

This tutorial takes a program that works and makes it more than twice as fast. `stations` reads
lines such as `Oslo;-12.3`, and prints the least, the mean and the greatest temperature of each
place. You will find out where its time goes, change one thing at a time, and look at what the
compiler makes of your words.

The fast program is
[examples/tutorials/stations.sl](../../examples/tutorials/stations.sl). Read
[containers.md](containers.md), [memory.md](memory.md) and [structs.md](structs.md) first.

**The numbers.** All times here were measured on one machine: an Intel Core i5-8600T (6 cores,
2.3 GHz) with Linux 7.0. Each is the CPU time of the best of 7 runs. On your machine they will be
different. The proportions will be similar, but do not trust that: measure.

## Something to measure

First, input. This program makes any number of lines, the same ones each time:

<!-- file: gen.sl -->

```l2
import stdlib.sl
import str.sl
import strbuf.sl
import rand.sl
import lang/gvars.sl

# gen N: N lines "STATION;TEMPERATURE", the same ones each time.

sized_global rng 32

[* | i:int] -> [* | name:str]
word station
  match
    [0] => "Oslo" [1] => "Lima" [2] => "Hamburg" [3] => "Nairobi" [4] => "Reykjavik"
    [5] => "Palermo" [6] => "Perth" [7] => "Quebec City" [8] => "Sapporo" [_] => "Tunis"
  end
end

word main
  rng 1 xs64_init drop
  argc 1 > if 1 arg parse_int drop else 10 end
  65536 strbuf_new let n sb in
    n for
      sb rng 10 rng_below station strbuf_append ";" strbuf_append
      rng 601 rng_below 200 - 1 strbuf_append_fixed "\n" strbuf_append sb!
      sb strbuf_len 60000 > if sb strbuf_str write_buf sb strbuf_reset sb! end
    end
    sb strbuf_str write_buf sb strbuf_free
  end
  0
end
```

And this is the first version of `stations`, written without a thought about speed. `lines` cuts the
text into a list of lines, `split_char` cuts a line into a list of two parts, and `str>float`
reads the number:

<!-- file: stations1.sl -->

```l2
import stdlib.sl
import str.sl
import smap.sl
import float.sl
import fmt.sl
import fs.sl

struct Station
  field min float
  field max float
  field sum float
  field count int
end

# The station's record, made when the name is new.
[*, map:Map(str Station) | name:str] -> [* | s:Station]
word station-of
  let map name:str in
    map name smap_find not if
      drop
      Station.size alloc as Station let s in
        1000.0 s.min!  -1000.0 s.max!  0.0 s.sum!  0 s.count!
        map name s smap_set drop
        s
      end
    end
  end
end

[*, map:Map(str Station) | line:str] -> [*]
word add-line
  ';' split_char let map parts in
    map parts 0 strlist_get station-of
    parts 1 strlist_get str>float drop
    let s t:float in
      t s.min@ fmin s.min!
      t s.max@ fmax s.max!
      t s.sum+!
      1 s.count+!
    end
    parts strlist_free
  end
end

[*, map:Map(str Station) | name:str] -> [*]
word print-station
  let map name:str in
    map name station-of let s in
      name s.min@ s.sum@ s.count@ int>float / s.max@ "%-12s %6.1f %6.1f %6.1f\n" printf
    end
  end
end

word main
  read_stdin if 2drop "cannot read" eputs 2 ret end
  16 smap_new as Map(str Station) let text:str map in
    text lines let all in
      all foreach let line:str in map line add-line end end
      all strlist_free
    end
    strlist_new map foreach drop strlist_push end strlist_sort let names in
      names foreach let name:str in map name print-station end end
      names strlist_free
    end
    map foreach nip nip Station.size free end map smap_free
    text str_free
  end
  0
end
```

It works, and that comes first. Keep its output. Each faster version must print the same:

```bash
l2s gen.sl -o gen
./gen 100000 > small.txt
l2s stations1.sl -o stations1
./stations1 < small.txt > right.txt
cat right.txt
```

```text
[info] built gen
[info] built stations1
Hamburg       -20.0   10.2   40.0
Lima          -20.0   10.0   40.0
Nairobi       -20.0   10.4   40.0
Oslo          -20.0   10.3   40.0
Palermo       -20.0   10.1   40.0
Perth         -20.0    9.7   40.0
Quebec City   -20.0   10.3   40.0
Reykjavik     -20.0   10.1   40.0
Sapporo       -20.0   10.1   40.0
Tunis         -20.0    9.8   40.0
```

## How long does it take?

Use an input that takes about a second. With 2 million lines the shell's `time` says:

<!-- not run: it takes seconds, and the times are another machine's -->

```bash
./gen 2000000 > big.txt
time ./stations1 < big.txt > /dev/null
```

`real` is the time on the clock, and `user` is the time the CPU worked for the program. Look at
`user`, run it a few times, and take the *least*: other programs can only make a run slower.

To measure a part of a program from the inside, `time.sl` has a clock:

```l2
import stdlib.sl
import time.sl

word main
  monotonic_ns let start in
    0 1000000 for i in i bxor end
    start elapsed_ns 0 > if "took some time" puts end
    drop
  end
  0
end
```

```output
took some time
```

`start elapsed_ns` is the number of nanoseconds since `start`. And `end timed`, with
`lang/modifiers.sl`, prints it for each call of a word: see
[modifiers_and_plugins.md](modifiers_and_plugins.md).

One number hides much. A word may be fast 98 times and slow twice, and the sum looks fine.
`metrics.sl` counts how often each time came, and `chart.sl` draws it:

```l2
import stdlib.sl
import chart.sl
import metrics.sl

global g_took

# Every 50th question takes much longer.
[* | n:int] -> [* | n:int]
word answer
    dup 50 % 0 == if 20000 else 200 end 0 swap for i in i bxor end bxor
end

word main
    "answer_seconds" "Time for an answer." METRIC_NS histogram_new g_took!
    1000 for i in i g_took@ q( answer drop ) timed end
    g_took@ histogram_count puti cr
    g_took@ 99.0 histogram_percentile g_took@ 50.0 histogram_percentile 10 * > if "the slow ones are more than ten times as slow" puts end
    chart_new q( metrics_report ) chart_print
    metrics_free
    0
end
```

```text
1000
the slow ones are more than ten times as slow
answer_seconds  Time for an answer.
        count       50%       90%       99%      most
         1000     94 ns     94 ns   6.53 us   6.53 us  #_____________
```

Half of the answers took 94 ns at most. But 1 % took 6.5 µs or more, and an average would not show
you those. `timed` itself takes about 60 ns, so the metrics can stay in a program that serves
others. Counters and gauges, and a page for Prometheus, are in
[the reference](../reference/stdlib.md#metrics-metricssl). `chart.sl` also draws
[bars, lines and histograms](../reference/stdlib.md#charts-in-the-terminal-chartsl) of your own
numbers.

## The first step is free: -O3

The compiler has a default and four levels. This is the first version at each of them:

| Build | Time |
|---|---|
| `--fast-build` | 2976 ms |
| `-O0` | 1277 ms |
| `-O1` | 379 ms |
| no `-O`, the default | 222 ms |
| `-O2` | 215 ms |
| `-O3` | 211 ms |

- `--fast-build` optimizes nothing. It is for the shortest compile.
- `-O0` puts small `:asm` words in the place of their calls, and checks the stack effects.
- `-O1` keeps values in registers inside a piece of a word, computes constants, and puts other small
  words in the place of their calls.
- The default is `-O1`, but the words with loops, and those they call there, are compiled as at
  `-O3`: a program spends its time in them, and few words are of this kind.
- `-O2` is the default with larger words put in the place of their calls, and more words with loops
  compiled as at `-O3`.
- `-O3` looks at every word as a whole. Values stay in registers through its loops, and are handed
  over in registers from word to word. The compile takes longer.

`l2 build --release` and `l2 run --release` build with `-O3`.

Do not use `--debug` to measure: it switches the optimizer off. `--coverage`, `--check-dstack` and
`--check-rstack` slow the program too.

## Where does the time go?

Do not guess. `--profile` builds a program that notes, a thousand times in a second of CPU time,
where it is. `l2 prof` builds with it, runs the program and prints the counts:

<!-- run -->

```bash
l2 prof stations1.sl < small.txt
```

With the 2 million lines it said this (the two tables are cut here):

```text
541 samples (541 ms of CPU time); 100.0% with their whole call chain
     %  samples  word                 total%
 15.71       85  da_push               21.81
  8.87       48  float.sl:__fp_scan    10.35
  6.28       34  index_of_byte          6.28
  5.36       29  da_get                 7.39
  5.18       28  float.sl:__fp_near     7.02
  4.07       22  da_data                4.07
...

total%  samples  word (in it or its callees)
100.00      541  _start
100.00      541  main
 77.26      418  add-line
 41.59      225  split_char
 21.81      118  da_push
 19.04      103  str>float
 14.97       81  strlist_push
 12.01       65  lines
```

The first table counts a word's own code. Its right column, and the second table, count the words it
called as well. Read the second table from the top. `add-line` is 77% of the time. In it:

- `split_char` is 42%. It makes a list with two parts for each line, with `halloc`, and we free it
  at once.
- `str>float` is 19%.

`lines`, which `main` calls, is 12% more. Printing does not even show up. So no work on
`print-station` could make this program faster.

The program left its samples in `l2prof.out`, and `l2prof` reads them again for another view.
For that, build the program yourself. `--tree` shows who called whom:

<!-- not run: it takes seconds, and the times are another machine's -->

```bash
l2s --profile stations1.sl -o stations1p
./stations1p < big.txt > /dev/null
l2prof stations1p --tree --min 8
```

```text
total%  samples  call tree (at least 8%)
100.00      548  _start
100.00      548    main
 79.01      433      add-line
 29.56      162        split_char
 10.04       55          da_new
 18.07       99        str>float
  9.67       53          float.sl:__fp_scan
  8.94       49        station-of
  8.21       45          smap_find
 11.31       62      lines
 11.31       62        split_char
```

(The second `split_char` is the one that `lines` calls.)

- `--callers halloc` prints who called one word, `--callees add-line` what a word called.
- `--lines` prints the source lines. Build with `--debug` too for this one.
- `--collapsed FILE` writes the stacks for a flame graph tool.

### What happens with more input: `l2 prof --grow`

A profile tells about the input you had. A word that is fast with 1,000 names can take
minutes with a million, when its time goes with the square. `l2 prof --grow WORD FILE` measures that:

```sl
import stdlib.sl
import str.sl

# The words that were there before.
[* | s:str] -> [* | n:int]
word repeated
    " " split let words in
        0 words strlist_len for i in
            words i strlist_get let a n in
                i for j in
                    words j strlist_get a n streq if 1 + break end
                end
            end
        end
        words strlist_free
    end
end

[*] -> [*]
word main "a b a c a" repeated puti end
```

<!-- not run: the times are another machine's -->

```console
$ l2 prof --grow repeated repeated.sl
repeated: the square: twice the input takes four times as long

          size        time  times the one before
           256      846 ns  2.5
           512     2.92 µs  3.5
         1,024     10.3 µs  3.5
         2,048     45.1 µs  4.4
         4,096      156 µs  3.5
         8,192      581 µs  3.7
        16,384     2.23 ms  3.8
        32,768     9.30 ms  4.2
        65,536     37.6 ms  4.0
       131,072      146 ms  3.9
       262,144      551 ms  3.8

  s: "vgapbbmb dwuhgf jd iazqk" ... "yanii "
```

Each word is compared with all before it. (A set, `sset.sl`, knows at once whether a word was
there.) Nobody had to make the input: the types in the word's effect say what it takes, as for
[`l2 fuzz`](../reference/fuzz.md). Texts of many kinds are tried, those the word itself looks for
among them, and the one with which the time grows the fastest is told, in the last lines. A list (`xs:List(int)`) gets more
elements, in order, backwards, mixed, all the same. With
several inputs it also says how the time grows with each of them alone. An integer counts as its own
size.

A word that takes something else (a list, a struct with addresses) needs a small one around it that
takes `n:int`, makes an input of that size and calls it. The word runs locked in, as with `l2 fuzz`:
it can change no files.

## Step one: do not allocate in the loop

A line's parts are already there, in the text. We need only their addresses and lengths. `str_cut`
gives the two sides of a byte, and copies nothing:

```l2
# docs:skip-check (from the version between the two)
word add-line
  ';' str_cut drop let map name:str number:str in
    map name station-of
    number str>float drop
```

The list of all lines goes too. `main` keeps the rest of the text, and cuts one line after the
other from it:

```l2
# docs:skip-check (a part of examples/tutorials/stations.sl)
    text let rest:str in
      while rest.len do
        rest '\n' str_cut drop rest!
        let line:str in map line add-line end
      end
    end
```

| | default | `-O3` |
|---|---|---|
| first version | 222 ms | 211 ms |
| no lists | 138 ms | 130 ms |

This is the most common gain in L2 programs, and in most others: the fastest allocation is the
one you do not make. `smap_find` takes the name as a view too. Only a new station's name is
copied, once.

You can let the compiler watch over it. With `import lang/never.sl`, `no-alloc` after the `end`
of a word is a promise: neither the word nor anything it calls takes memory. When somebody
breaks it later, the program does not compile, and the message shows the way to the call
([more of these promises](modifiers_and_plugins.md#never-a-promise-about-what-is-called)).

### Try it: a part of the line

<!-- exercise: temperature -->

For "Oslo;12" `temperature` shall leave 12. It does, but it makes a list and two strings for
each line. `no-alloc` promises that it takes no memory, and the compiler finds that it does. Do
it without a list.

```l2 start
import stdlib.sl
import str.sl
import lang/never.sl

[* | line:str] -> [* | n:int]
word temperature
  ';' split_char let parts in
    parts 1 strlist_get parse_int drop
    parts strlist_free
  end
end no-alloc
```

```l2 tests
import test.sl

test-each "temperature" ( "Oslo;12" 12 ) ( "Rome;-3" -3 ) ( ";7" 7 )
  let line:str want in line temperature want assert= end
end
```

<details>
<summary>Hints</summary>

1. `str_cut` leaves both sides of a byte, and a flag. They are views into the line.
2. `';' str_cut drop let name:str number:str in ... end`, or keep only the number on the stack.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import str.sl
import lang/never.sl

[* | line:str] -> [* | n:int]
word temperature
  ';' str_cut drop let name:str number:str in
    number parse_int drop
  end
end no-alloc
```

Worth keeping: the fastest allocation is the one you do not make. A view is only an address and a
length.

</details>

## Step two: use what you know

Now `str>float` is the largest part, more than a third of the time. It can read `6.02e23` and rounds correctly. Our numbers have
one digit after the point, always. As whole tenths they are integers:

```l2
# docs:skip-check (a part of examples/tutorials/stations.sl)
# "-12.3" as -123.
[* | s:str] -> [* | n:int]
word tenths
  let s:str in
    0 s.len for i in
      s.ptr i + u8@ let c in
        c '0' >= c '9' <= and if 10 * c '0' - + end
      end
    end
    s.ptr u8@ '-' == if neg end
  end
end
```

The record's fields are `int` now, and `print-station` divides by ten at the end. There is a second
gain: a sum of integers has no rounding error.

| | default | `-O3` |
|---|---|---|
| first version | 222 ms | 211 ms |
| no lists | 138 ms | 130 ms |
| whole tenths | 100 ms | 93 ms |

That is 93 ms for 2 million lines, a twentieth of a microsecond for a line. Is it still right?

```bash
l2s -O3 examples/tutorials/stations.sl -o stations
./stations < small.txt | cmp - right.txt && echo same
```

```text
[info] built stations
same
```

At the top is now `index_of_byte`, which looks for the `;` and the end of the line, and it takes
only some 15% of the time. Each byte must be looked at, so here we stop. Knowing when to stop is a part of the work.

### Try it: read just what is there

<!-- exercise: cents -->

Prices such as "12.50" always have two digits after the point. `cents` shall leave them as
whole cents, 1250, without a float. There is only the effect yet. Write the whole word.

```l2 start
import stdlib.sl

[* | price:str] -> [* | n:int]
```

```l2 tests
import test.sl

test-each "cents" ( "12.50" 1250 ) ( "0.05" 5 ) ( "100.00" 10000 ) ( "7.99" 799 )
  let price:str want in price cents want assert= end
end
```

<details>
<summary>Hints</summary>

1. Go over the bytes with a sum that begins with 0. For each digit, the sum becomes ten times
   itself and the digit more. The point is left out.
2. A digit's value is its byte less '0':

   ```
   price.ptr i + u8@ let c in
     c '.' != if 10 * c '0' - + end
   end
   ```

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl

[* | price:str] -> [* | n:int]
word cents
  let price:str in
    0 price.len for i in
      price.ptr i + u8@ let c in
        c '.' != if 10 * c '0' - + end
      end
    end
  end
end
```

Worth keeping: money and measured values with a fixed number of digits are whole numbers of the
smallest unit: faster, and nothing is rounded.

</details>

## Memory: arenas

`stations` got rid of its allocations. When you do need many small records, and they die
together, take them from an arena ([memory.md](memory.md)). This program makes and drops lists
of 100,000 nodes, 20 times:

<!-- file: nodes.sl -->

```l2
import stdlib.sl
import hma.sl
import arena.sl

struct Node
  field next ptr
  field value int
end

[* | n:int] -> [* | sum:int]
word with-heap
  0 0 let n head sum in
    n for i in
      Node.size halloc as Node let x:Node in head x.next! i x.value! x head! end
    end
    while head do
      head as Node let x:Node in x.value@ sum+! x.next@ head! x hfree end
    end
    sum
  end
end

[* | n:int] -> [* | sum:int]
word with-arena
  65536 arena_new 0 0 let n a head sum in
    n for i in
      a Node.size arena_alloc as Node let x:Node in head x.next! i x.value! x head! end
    end
    while head do
      head as Node let x:Node in x.value@ sum+! x.next@ head! end
    end
    a arena_free
    sum
  end
end

# With any argument the arena is used.
word main
  0 20 for 100000 argc 1 > if with-arena else with-heap end + end puti cr
  0
end
```

```output
99999000000
```

| | default | `-O3` |
|---|---|---|
| `halloc` and `hfree` for each node | 49 ms | 47 ms |
| an arena | 26 ms | 27 ms |

An arena only moves a pointer, and gives everything back at once. For a buffer that is used
again and again, `strbuf_reset`, `da_clear` and `smap_clear` empty it and keep its memory.

Reuse helps with the input too. `stations` reads the whole text first, 25 MB. With a reader of
`bufio.sl` ([files.md](files.md)) it reuses one buffer of 64 KB, and takes some 8% less
time.

## Floats

A float lives in an `xmm` register while the CPU computes with it, but on the stack it is a cell
like any other. `-O1` moves it to and fro. The default build, in a word with a loop, and `-O3`,
in every word, keep it in the register through the whole loop:

<!-- file: floats.sl -->

```l2
import stdlib.sl
import float.sl

[*, float | y:float] -> [* | r:float]
word dist2 let x y in x x * y y * + end end

word main
  0.0 let sum in
    argc 50000 * for i in i int>float 0.5 dist2 sum+! end
    sum fputln
  end
  0
end
```

```output
41665416687500.000000
```

With 50 million rounds in the place of 50,000: 390 ms at `-O1`, and 62 ms by default and at `-O3`.
The kinds must be known (`x:float` in the effect),
or `*` would be the one of integers: see [kinds.md](kinds.md).

(`argc` is 1 here, but the compiler cannot know that. With a plain `50000`, it might do a part
of the work itself, and you would measure nothing.)

## Several numbers at once

The CPU's `xmm` registers have room for 16 bytes: two cells, four numbers of 32 bits, or 16 single
bytes. One instruction adds or compares all of them. The compiler uses this for simple loops over
arrays, by default in words with a loop, and at `-O3`. `--opt-notes` says for each line what was
done, and what not:

<!-- file: sum.sl -->

```l2
import stdlib.sl

[*, a:ptr | n:int] -> [* | found:int]
word blanks
  0 let a n found in
    n for i in a i + u8@ ' ' == if 1 found+! end end
    found
  end
end

[*, a:ptr | n:int] -> [* | s:int]
word total
  0 let a n s in
    n for i in s a i 8 * + @ + s! end
    s
  end
end

word main
  "one two three" blanks puti cr
  8000 alloc let a in
    1000 for i in a i 8 * + i ! end
    a 1000 total puti cr
    a 8000 free
  end
  0
end
```

```output
2
499500
```

```bash
l2s -O3 --opt-notes sum.sl -o sum
```

```text
sum.sl:6: vectors: 16 rounds at once, in vectors
sum.sl:6: vectors: one round after the other: too few rounds
sum.sl:14: vectors: 4 rounds at once, in vectors
sum.sl:20: copied: `blanks` is copied in here
sum.sl:22: vectors: 4 rounds at once, in vectors
sum.sl:23: copied: `total` is copied in here
[info] built sum
```

(Line 6 has two notes: 13 bytes are too few for the loop where it was copied to.) A division or a
call in the loop prevents it, and the note says so. It is worth a look at the loops where your
program spends its time.

### Vectors by hand

One thing the compiler never does by itself is to add up floats in another order, because the sum's
last digits may then differ. When you may accept that, `simd.sl` has the words for it. A `v4f`
is a value of four floats: `v4f@` loads four that lie one after the other, `v4f*` and `v4f+` work on
each of the four *lanes*, and `v4f_sum` adds the lanes up at the end.

<!-- file: vectors.sl -->

```l2
import stdlib.sl
import float.sl
import simd.sl

const COUNT 4000

[*, a:ptr, b:ptr | n:int] -> [* | s:float]
word dot-1
  0.0 0 let a b n s i in
    while i n < do
      s a i 4 * + f32@ b i 4 * + f32@ f* f+ s!
      1 i+!
    end
    s
  end
end

# n is a multiple of 4.
[*, a:ptr, b:ptr | n:int] -> [* | s:float]
word dot-4
  v4f_zero 0 let a b n s:v4f i in
    while i n < do
      s a i 4 * + v4f@ b i 4 * + v4f@ v4f* v4f+ s!
      4 i+!
    end
    s v4f_sum
  end
end

# The largest of n floats (n is a multiple of 4).
[*, a:ptr | n:int] -> [* | m:float]
word largest
  over v4f@ 0 let a n m:v4f i in
    while i n < do
      a i 4 * + v4f@ let v:v4f in
        v m v4f> v m v4f_select m!
      end
      4 i+!
    end
    m v4f_0 m v4f_1 fmax m v4f_2 m v4f_3 fmax fmax
  end
end

word main
  COUNT 4 * alloc COUNT 4 * alloc let a b in
    COUNT for r@ 1 - let i in
      a i 4 * + i 100 % int>float f32!
      b i 4 * + 0.5 f32!
    end end
    argc 100 * for
      a b COUNT dot-1 drop
    end
    a b COUNT dot-1 fputln
    a b COUNT dot-4 fputln
    a COUNT largest fputln
    a COUNT 4 * free b COUNT 4 * free
  end
  0
end
```

```output
99000.000000
99000.000000
99.000000
```

`largest` has no `if` in its loop: `v4f>` leaves a mask, all bits 1 in the lanes where it holds, and
`v4f_select` takes each lane from the one or the other by the mask. (`v4f_max` does the same in one
instruction.)

With `argc 200000 *` rounds, 800 million products:

| | `-O1` | default, and `-O3` |
|---|---|---|
| `dot-1` | 4.5 s | 1.0 s |
| `dot-4` | 1.9 s | 0.24 s |

By default in a word with a loop, and at `-O3` everywhere, a vector stays in its register, as a
float does, and the code is that of a C compiler given the same operations:
`tools/bench/runtime/simd_*.sl` and `tools/bench/c` have five programs in both languages to
compare.

Two things to know:

- Write the value that is updated first: `s x v4f+ s!`, not `x s v4f+ s!`. The instruction
  overwrites its first operand, and the other order costs a copy.
- The loop takes four at a time. When the count may be no multiple of 4, do the last ones with the
  plain loop.

The other kinds are `v2f` (two doubles), `v4i` and `v2i` (integers of 32 and 64 bits) and `v16b`
(bytes: `tools/bench/runtime/simd_find.sl` searches a text 16 bytes at a time). The head of
`stdlib/simd.sl` lists the words.

### Try it: four at a time

<!-- exercise: scale --Werror -->

`scale` shall multiply n floats of 32 bits, which lie one after the other at `a`, by the same
number. n is a multiple of 4. The loop takes four at a time, and only its body is missing:
load four, multiply, store four.

```l2 start
import stdlib.sl
import float.sl
import simd.sl

[*, a:ptr, n:int | by:float] -> [*]
word scale
  v4f_splat 0 let a n by:v4f i in
    while i n < do
      # your code goes here
      4 i+!
    end
  end
end
```

```l2 tests
import test.sl

test "eight floats, three times as much"
  32 alloc let a in
    8 for i in a i 4 * + i int>float f32! end
    a 8 3.0 scale
    a f32@ 0.0 0.001 assert-float~
    a 4 + f32@ 3.0 0.001 assert-float~
    a 28 + f32@ 21.0 0.001 assert-float~
    a 32 free
  end
end
```

<details>
<summary>Hints</summary>

1. Float number i is at `a i 4 * +`: 4 bytes each. `v4f@` loads four from there, and `v4f*`
   multiplies them by the four in `by`.
2. `v4f!` takes the address first: `a i 4 * + dup v4f@ by v4f* v4f!`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import float.sl
import simd.sl

[*, a:ptr, n:int | by:float] -> [*]
word scale
  v4f_splat 0 let a n by:v4f i in
    while i n < do
      a i 4 * + dup v4f@ by v4f* v4f!
      4 i+!
    end
  end
end
```

Worth keeping: one instruction for four numbers. The loop goes in steps of 4, and the addresses
in steps of 16 bytes.

</details>

## Many structs: a column for each field

The CPU does not read one cell from memory but 64 bytes at once. A loop over a million structs
of 64 bytes that adds up one field throws away most of what it has read. `soa.sl` keeps the
structs in another way: first all the values of the first field, then all of the second, and so
on. `make Bodies Soa(Body)` makes such a type and its words:

<!-- file: bodies.sl -->

```l2
import stdlib.sl
import float.sl
import simd.sl
import soa.sl

struct Body
  field x f32
  field y f32
  field mass f32
end

make Bodies Soa(Body)

[* | all:Bodies] -> [* | m:float]
word total-mass
  let all:Bodies in
    0.0 all Bodies.len for i in i all.mass@ + end
  end
end

# The same, four at a time.
[* | all:Bodies] -> [* | m:float]
word total-mass-4
  v4f_zero 0 let all:Bodies s:v4f i in
    all.mass.column let a n in
      while i n < do s a i 4 * + v4f@ v4f+ s! 4 i+! end
    end
    s v4f_sum
  end
end

word main
  1000 Bodies.new Body.size alloc as Body let all:Bodies b:Body in
    1000 for i in
      i int>float b.x!  0.0 b.y!  0.5 b.mass!
      all b Bodies.push all!
    end
    all total-mass fputln
    all total-mass-4 fputln
    all Bodies.free  b Body.size free
  end
  0
end
```

```output
500.000000
500.000000
```

`i all.mass@` reads one value and `v i all.mass!` writes one, as with a single struct.
`all.mass.column` leaves the address of the column and its length. That is what vectors need. After
the last value there is room up to a multiple of 64 bytes, so the loop need not care about a rest.

The sum of one field over a million structs of 128 bytes takes 5.4 ns for each as structs in a row,
0.6 as a `Soa`, and 0.5 with vectors. With a thousand structs, which fit in the cache, there is
little to gain. And a program that uses most fields of one struct at a time, or picks them in no
order, is *slower* with columns. [The reference](../reference/stdlib.md#structs-of-arrays-soasl)
has the measurements.

### Try it: one column

<!-- exercise: lift --Werror -->

A game has many `Bird`s in a `Soa`. `lift` shall add dy to the height of each. Only the body of
the loop is missing.

```l2 start
import stdlib.sl
import float.sl
import soa.sl

struct Bird
  field x f32
  field height f32
  field name i64
end

make Birds Soa(Bird)

[*, all:Birds | dy:float] -> [*]
word lift
  let all:Birds dy:float in
    all Birds.len for i in
      # your code goes here
    end
  end
end
```

```l2 tests
import test.sl

test "three birds"
  3 Birds.new Bird.size alloc as Bird let all:Birds b:Bird in
    3 for i in
      0.0 b.x! i int>float b.height! i b.name!
      all b Birds.push all!
    end
    all 2.5 lift
    all 0 Birds.height@ 2.5 0.001 assert-float~
    all 2 Birds.height@ 4.5 0.001 assert-float~
    all 2 Birds.name@ 2 assert=
    all 2 Birds.x@ 0.0 0.001 assert-float~
    all Birds.free b Bird.size free
  end
end
```

<details>
<summary>Hints</summary>

1. `i all.height@` reads the height of bird number i.
2. `v i all.height!` writes it: the new value first, then the number.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import float.sl
import soa.sl

struct Bird
  field x f32
  field height f32
  field name i64
end

make Birds Soa(Bird)

[*, all:Birds | dy:float] -> [*]
word lift
  let all:Birds dy:float in
    all Birds.len for i in
      i all.height@ dy + i all.height!
    end
  end
end
```

Worth keeping: structs in columns pay when a loop goes over all of them and uses one or two fields.

</details>

## Division

A division is the slowest thing an integer can do. By a number in the source it is not one: the
compiler makes a multiplication of it. By a number that comes from elsewhere it must divide:

| 5 million digit sums at `-O3` | |
|---|---|
| `n 10 %`, `n 10 /` | 48 ms |
| `n d %`, `n d /`, with `d` an input that is 10 | 591 ms |

So a `const` is better than a global that never changes.

## Work that is done before the start

A table that is the same in each run need not be made in each run. A word marked `prepared` runs
while the program is compiled, and what it left in memory is saved in the executable:

<!-- file: primes.sl -->

```l2
import stdlib.sl
import lang/gvars.sl
import lang/prepared.sl

const LIMIT 1000000
global composite                # one byte for each number below LIMIT: 1 when it is no prime

[*] -> [*]
word find-primes
  LIMIT alloc composite!
  composite@ LIMIT memzero
  2 while dup dup * LIMIT < do
    let p in
      p p * while dup LIMIT < do composite@ over + 1 u8! p + end drop
      p 1 +
    end
  end drop
end prepared

[* | n:int] -> [* | yes:bool]
word prime? composite@ + u8@ not end

word main
  999983 prime? puti cr
  999984 prime? puti cr
  0
end
```

```output
1
0
```

Without `prepared` this takes 8 ms, nearly all of it for the table. With it, less than the clock
can see, and the executable is 1 MB larger. What cannot be saved, such as an open file, the time or
the program's arguments, is an error.

A loop that takes long and whose rounds do not need each other can also run on
[all cores](threads.md#a-loop-on-all-cores-parallel): the CPU works as much, but you wait less.

## inline and pure

`inline word` copies a word to each of its calls. l2s does this by itself for small words. With
`inline` before `tenths`, `stations` takes 94 ms at `-O3`, as without it. It is worth a try for
a small word in a hot loop, but keep it only when the numbers say so. Copies make the program
larger.

`pure` is for a word that computes the same result from the same inputs, always. With numbers
from the source the compiler makes the call itself
([modifiers_and_plugins.md](modifiers_and_plugins.md)), and at `-O3` two calls with the same
arguments become one.

## Looking at what the compiler made

At some point you want to know, not to guess. `--dump-ir` prints how `-O3` sees each word: a list of
simple steps, each with a value's name, `v0`, `v1` and so on:

<!-- file: look.sl -->

```l2
import stdlib.sl

[*, a:int | b:int] -> [* | r:int]
word twice let a b in a b * 1 + a b * 2 + * end end noinline

[*, a:int, b:int | n:int] -> [* | r:int]
word scaled let a b n in 0 n for i in a b * i bxor + end end end noinline

[*, sum:ptr | n:int] -> [*]
word add-to let sum n in n for i in sum @ i bxor sum swap ! end end end noinline

[*, sum:ptr | n:int] -> [*]
word add-local
  let sum n in
    sum @ let s in
      n for i in s i bxor s! end
      sum s !
    end
  end
end
noinline

word main
  argc 2 twice puti cr
  argc 2 10 scaled puti cr
  8 alloc let cell in
    cell 0 !
    cell argc 5 + add-to cell argc 5 + add-local
    cell @ puti cr
    cell 8 free
  end
  0
end
```

```output
12
49
0
```

```bash
l2s -O3 --dump-ir look.sl -o look 2> ir.txt
sed -n '/^\[ir\] word twice/,/ret/p' ir.txt
```

```text
[info] built look
[ir] word twice
  b0():
    v2 = mul v1 v0    ; rsi
    v4 = add v2 1    ; rax
    v5 = const
    v7 = add v2 2    ; rsi
    v8 = mul v4 v7    ; rax
    ret base 2 [v8]
```

`a b *` stands twice in the source, and once here: `v2`. Behind each `;` stands the register the
value got. The locals `a` and `b` are gone: they are `v1` and `v0`, the two arguments.

The optimizer also takes work out of a loop when its result is the same each time. In `scaled`,
`a b *` is computed once, before the loop. `add-to` cannot win in this way. It reads and
writes the memory at `sum` in each round:

| 100 million rounds at `-O3` | |
|---|---|
| `add-to`: the sum in memory | 169 ms |
| `add-local`: the sum in a local | 33 ms |

The rule from this: **read a cell into a `let` name before the loop, and write it back after
it.** The compiler does not do it for you, because another address in the loop might be the same
cell.

`--annotate-asm` goes to the bottom. It writes the assembly, with your source lines in it:

```bash
l2s -O3 --emit-asm --annotate-asm -o look.asm look.sl
sed -n '/^wr_twice:/,/ret/p' look.asm
```

<!-- varies: L_ir -->

```text
[info] wrote look.asm
wr_twice:
L_ir5_0:
    ; look.sl:4  word twice let a b in a b * 1 + a b * 2 + * end end noinline
    imul rsi, rdi
    lea rax, [rsi + 1]
    add rsi, 2
    imul rax, rsi
    ret
```

## What the optimizer does, and what it does not

It does this for you, at `-O3`:

- the same calculation is made once, and moved out of a loop when it can be;
- small words are put in place of their calls;
- `let` names, stack words and arguments cost nothing: `swap` and `dup` only say which value is
  meant;
- a division by a number in the source is a multiplication;
- [several rounds](#several-numbers-at-once) of a simple loop over an array are done at once.

It does not do this:

- It does not change your algorithm, your data structure or your allocations. Step one and two
  above were ours to make.
- It does not keep a memory cell in a register across a loop that writes to memory.
- It does not see through a call of an address (`call`, `qcall`) that only the running program
  knows.
- It does not change the order in which floats are added. For that,
  [write it with vectors](#vectors-by-hand).
- It must compile some words as at `-O2`. `--o3-fallbacks` lists them, with the reason.

<!-- file: raw.sl -->

```l2
import stdlib.sl

# A system call with its number given at run time.
[*, fd:int, addr:ptr, len:int | nr:int] -> [* | result:any]
word raw-write 3 swap syscall end

word main
  1 "hi\n" 1 raw-write drop
  0
end
```

```output
hi
```

```bash
l2s -O3 --o3-fallbacks raw.sl -o raw
```

```text
raw.sl:5: 'raw-write' is compiled as at -O2: a syscall whose number or count is not known
[info] -O3: 1 of 2 words compiled as at -O2
[info] built raw
```

`raw-write` still works, it is only slower. `--ir-report` prints a line for every word: whether
it takes its arguments in registers, and how many values had to go to memory ("spilled").

## Comparing two builds

- Check first that they print the same. A faster program with another output has a bug.
- Keep the inputs unknown to the compiler, as with `argc` above.
- Take the best of several runs, and run the two in turn, not one after the other.
- A difference below a few percent is noise.

The compiler's own benchmarks do it this way. `./build.sh bench_runtime` makes a tool that
builds the programs in `tools/bench/runtime/` and compares two sets of options,
`--flags=-O3 --vs-flags=-O1`, or two checkouts, `--ab ../other`.

## When the compile is slow

That is another program to measure, the compiler. `--time-report` prints where its time went: the
phases, each imported file, the words that took the longest, and your compile-time words.

<!-- not run: the times are another machine's -->

```bash
l2s stations1.sl --time-report --no-artifact
```

A macro that takes long shows up there. `--time-report-stacks PATH` writes the same as stacks for a
flame graph tool.

## The order of work

1. Make it right, and keep an output to compare with.
2. Take an input like the real one, large enough for a second.
3. Build with `-O3`. Perhaps you are done.
4. Profile. Change the *one* thing at the top.
5. Measure again, and compare the output. No gain? Take the change back: simple code is worth
   more.

For a program that will run for years there is one more switch. `-O3 --profile-use l2prof.out`
lets the compiler read the profile. For `stations` it made no difference worth the name: 92 ms
and 93. It inlines more in the words the program was found in, and unrolls their short loops.
Our hot words have little left to inline. Try it last, and measure.

## Exercises

1. Profile the fast version. Which word is at the top now?
2. `print-station` looks each name up in the map again. Does it matter? How would you find out?
3. Change `stations1.sl` so that it uses one `strbuf` or list again and again, with no other change.
   Do you come near step one?

### Solutions

1. `index_of_byte`, with some 15% of the samples, just above the hash of the name:

<!-- run -->

```bash
l2s -O3 --profile examples/tutorials/stations.sl -o stations
./stations < small.txt > /dev/null
```

`l2prof stations` then prints the tables.

2. No. There are as many lookups as stations, here ten, and two million lines. The profile says so:
   `print-station` is not in it.

3. `split_char` makes a new list each time, so you must write the split yourself, and then `str_cut`
   is the shorter way. That is a good sign: the fast version is not always the ugly one.

## Next steps

- [debugging.md](debugging.md): more of the profiler, and the checks to switch on when a fast
  program is wrong.
- [memory.md](memory.md): arenas and pools.
- [modifiers_and_plugins.md](modifiers_and_plugins.md): `inline`, `pure`, `timed`.
- [Compiling](../reference/compilation.md): every option.
