# wordfreq: which words come most often?

You build `wordfreq`. It reads a text and prints its most frequent words:

```bash
l2 run examples/wordfreq.sl 3 < examples/wordfreq.stdin
```

```text
186 words, 86 distinct

the            18
of             16
was            12
```

There are seven steps, and after each one the program can do more. You need the tutorials
[Strings](../tutorials/strings.md) and [Containers](../tutorials/containers.md), and from
[Structs](../tutorials/structs.md) the beginning.

`l2 learn wordfreq` opens the steps in the editor. Each one goes on with the program you wrote in
the one before.

## Step 1: find the words

A line of text is a row of bytes. Some belong to words, the others lie between them. So the
program needs one answer again and again: a word begins here, where does it end?

`main` goes through a sentence with it. It holds a place in the line, `at`. When a word begins
there, it prints the bytes up to its end and goes on behind it. When none does, it goes one byte
further.

`is_alpha?` says whether a byte is a letter. In "don't" the apostrophe is part of the word, so
inside a word it counts too. `word_byte?` says that, and is there already.

### To do

<!-- exercise: words -->

`word_end` gets a line and a place in it. It shall leave the place right after the word that begins
there, or the same place when no letter is there. `"to be" 0 word_end` is 2, and
`"to be" 2 word_end` is 2 again: a space is there. The place may also be the end of the line.

```l2 start
import stdlib.sl
import str.sl

#word_byte? [* | c:int] -> [* | flag:flag]
# A word goes on with a letter or an apostrophe.
word word_byte? dup is_alpha? swap '\'' == or end

#word_end [*, line:ptr, len:int | at:int] -> [* | stop:int]
# Where the word ends that begins at AT: AT itself when no letter is there.
word word_end
    let line:str at in
        at
    end
end

word main
    "It was the best of times, don't you think?" 0
    let line:str at in
        while at line.len < do
            line at word_end
            let stop in
                stop at > if
                    line.ptr at + stop at - puts
                    stop at!
                else
                    at 1 + at!
                end
            end
        end
    end
    0
end
```

```l2 tests
import test.sl

test-each "where a word ends"
    ( "to be" 0 2 ) ( "to be" 2 2 ) ( "to be" 3 5 ) ( "don't go" 0 5 ) ( "'tis" 0 0 ) ( "x" 0 1 )
    let line:str at stop in line at word_end stop assert= end
end

test "at the end of the line"
    "to" 2 word_end 2 assert=
    "" 0 word_end 0 assert=
end
```

<details>
<summary>Hints</summary>

1. Two questions. Is a letter at `at`? If not, the answer is `at`. If so, how far does the word go?
2. A `while` moves `at` on as long as `line.ptr at + u8@ word_byte?` is true.
3. Look at the line only when `at` is below `line.len`. An `if` in the condition does that:

   ```
   while at line.len < if line.ptr at + u8@ word_byte? else 0 end do at 1 + at! end
   ```

</details>

<details>
<summary>Solution</summary>

```l2 solution
#word_end [*, line:ptr, len:int | at:int] -> [* | stop:int]
# Where the word ends that begins at AT: AT itself when no letter is there.
word word_end
    let line:str at in
        at line.len < if line.ptr at + u8@ is_alpha? else 0 end not if at ret end
        while at line.len < if line.ptr at + u8@ word_byte? else 0 end do at 1 + at! end
        at
    end
end
```

Worth keeping: ask `at line.len <` before you read the byte at `at`. `and` looks at both sides,
`if ... else 0 end` stops at the first no.

</details>

## Step 2: count one word

The program has to remember each word it saw, and how often it came. A map from strings to numbers
could do it. Here we give each word a small number instead. `intern` does that: the first new word
gets 0, the next one 1, and a word it knows gets the number it had. Then the counts are a plain
array: place 0 belongs to word 0. That is quick, and later a number is easy to sort.

The struct `Freq` holds both, and the number of all words. `freq_new` and `freq_free` are there.

"The" and "the" are the same word, so it is put in lower case first.

### To do

<!-- exercise: count -->

`f "the" count_word` shall count the word once more, whatever its case. A new word needs a place at
the end of the array first. Also count it in `f.total`.

```l2 start
import dyn_arr.sl
import intern.sl

# The words seen so far and how often each came.
struct Freq
    field words ptr         # an intern table: each word has a number, from 0
    field counts ptr        # a dyn_arr: how often the word of that number came
    field total int         # all words, repeats included
end

#freq_new [*] -> [* | f:Freq]
word freq_new
    Freq.size halloc
    let f:Freq in
        intern_new f.words!
        8 da_new f.counts!
        0 f.total!
        f
    end
end

#freq_free [* | f:Freq] -> [*]
word freq_free
    let f:Freq in
        f.words@ intern_free
        f.counts@ da_free
        f hfree
    end
end

#count_word [*, f:Freq, name:ptr | len:int] -> [*]
# The word came once more, in whatever case.
word count_word
    let f:Freq name:str in
    end
end
```

```l2 tests
import test.sl

#times_of [*, f:Freq, name:ptr | len:int] -> [* | n:int]
word times_of
    let f:Freq name:str in
        f.words@ name intern_find nip
        let id in id 0 < if 0 else f.counts@ id da_get end end
    end
end

test "a word that comes twice, and another one"
    freq_new let f:Freq in
        f "the" count_word f "best" count_word f "the" count_word
        f "the" times_of 2 assert=
        f "best" times_of 1 assert=
        f "worst" times_of 0 assert=
        f.total@ 3 assert=
        f.counts@ da_len 2 assert=
        f freq_free
    end
end

test "the case makes no difference"
    freq_new let f:Freq in
        f "The" count_word f "THE" count_word f "the" count_word
        f "the" times_of 3 assert=
        f freq_free
    end
end

test "it gives back what it takes"
    freq_new let f:Freq in
        f "the" count_word
        halloc_count f "THE" count_word halloc_count assert=
        f freq_free
    end
end
```

<details>
<summary>Hints</summary>

1. `f.words@ name intern` leaves the table and the word's number. `nip` drops the table.
2. The number of a new word is the length of the array: `id f.counts@ da_len ==`. Then push a 0:
   `f.counts@ 0 da_push f.counts!`. The array may move, so the address is stored again.
3. `f.counts@ id over id da_get 1 + da_set_at` adds one at the place `id`.
4. `to_lower` leaves a new string. Free it at the end; `intern` has made its own copy.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#count_word [*, f:Freq, name:ptr | len:int] -> [*]
# The word came once more, in whatever case.
word count_word
    to_lower
    let f:Freq name:str in
        f.words@ name intern nip
        let id in
            id f.counts@ da_len == if f.counts@ 0 da_push f.counts! end
            f.counts@ id over id da_get 1 + da_set_at
        end
        f.total@ 1 + f.total!
        name str_free
    end
end
```

Worth keeping: give names small numbers, and everything you know about them fits into arrays.

</details>

## Step 3: count a line

Step 1 finds words, step 2 counts one. Together they count a line. `main` already goes through a
line; the new word does the same, and counts where `main` prints.

### To do

<!-- exercise: line -->

`f "to be or not to be" count_line` shall count the six words.

```l2 start
#count_line [*, f:Freq, line:ptr | len:int] -> [*]
# Counts each word of the line.
word count_line
    0
    let f:Freq line:str at in
    end
end
```

```l2 tests
import test.sl

#times_of [*, f:Freq, name:ptr | len:int] -> [* | n:int]
word times_of
    let f:Freq name:str in
        f.words@ name intern_find nip
        let id in id 0 < if 0 else f.counts@ id da_get end end
    end
end

test "to be or not to be"
    freq_new let f:Freq in
        f "to be or not to be" count_line
        f.total@ 6 assert=
        f "to" times_of 2 assert=
        f "be" times_of 2 assert=
        f "not" times_of 1 assert=
        f freq_free
    end
end

test "what is no word, and two lines"
    freq_new let f:Freq in
        f "" count_line
        f " -- 1984, 'quoted' --" count_line
        f "Don't, don't!" count_line
        f.total@ 3 assert=
        f "quoted'" times_of 1 assert=
        f "don't" times_of 2 assert=
        f freq_free
    end
end
```

<details>
<summary>Hints</summary>

1. Take the loop of `main` and change one line of it.
2. `f line.ptr at + stop at - count_word` counts the word from `at` to `stop`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#count_line [*, f:Freq, line:ptr | len:int] -> [*]
# Counts each word of the line.
word count_line
    0
    let f:Freq line:str at in
        while at line.len < do
            line at word_end
            let stop in
                stop at > if
                    f line.ptr at + stop at - count_word
                    stop at!
                else
                    at 1 + at!
                end
            end
        end
    end
end
```

Worth keeping: `line.ptr at + stop at -` is a part of a string: an address and a length, and nothing
is copied.

</details>

## Step 4: read the whole text

Now the text comes from outside. `br_new` makes a buffered reader for a descriptor; 0 is the
standard input. `br_line` leaves the next line and 1, or two cells of nothing and 0 at the end, just
as `while` wants it. No text is too long this way: only one line is in memory at a time.

From here on `main` is the real program. It makes a `Freq`, lets it count, and prints what came
out.

### To do

<!-- exercise: read -->

Write `count_all`, which counts all lines of a descriptor. Then write `main` anew: count the
standard input and print how many words there are and how many different ones, as below. An empty
line follows. The program is checked with this text:

```l2 start
import bufio.sl
import fmt.sl

#count_all [*, f:Freq | fd:Fd] -> [*]
# Counts the words of all lines there are to read.
word count_all 2drop end
```

```input
It was the best of times,
it was the worst of times.
```

It shall print:

```output
12 words, 7 distinct
```

<details>
<summary>Hints</summary>

1. `65536 br_new` makes the reader, `br_free` frees it. It stands below what `br_line` leaves.
2. The loop is `while reader br_line do ... end`. In it the line is on the stack, and
   `f -rot count_line` puts `f` below it.
3. After the loop two cells are left of the line that did not come: `2drop`.
4. In `main`: `f.total@ f.counts@ da_len "%d words, %d distinct\n\n" printf`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#count_all [*, f:Freq | fd:Fd] -> [*]
# Counts the words of all lines there are to read.
word count_all
    65536 br_new
    let f:Freq reader in
        while reader br_line do f -rot count_line end
        2drop
        reader br_free
    end
end

word main
    freq_new
    let f:Freq in
        f 0 count_all
        f.total@ f.counts@ da_len "%d words, %d distinct\n\n" printf
        f freq_free
    end
    0
end
```

Worth keeping: words that take a descriptor or a string are easy to test. `main` only says where the
text comes from.

</details>

## Step 5: which word is first?

The counts stand in the order in which the words came. They have to be sorted: the most frequent
first, and of two that came equally often the one that is first in the alphabet.

`da_sort_by` sorts an array with a quotation of yours. It gets two elements and leaves a number: below
0 when the first one comes first, above 0 when the second one does, and 0 when it makes no
difference. `ranked` is there. It sorts the *numbers* of the words, not the words, and leaves the
work to `before?`. That word needs `f` to look the counts up, so the quotation takes `f` along.

### To do

<!-- exercise: rank -->

`before?` gets the numbers of two words. It shall leave below 0 when the first word comes before the
second one. `strcmp` compares two strings in the same way.

```l2 start
#before? [*, a:int, b:int | f:Freq] -> [* | order:int]
# The ranking of two words by their numbers: below 0 when A comes first.  The
# more frequent one does, and of two alike the one first in the alphabet.
word before?
    let a b f:Freq in
        0
    end
end

#ranked [* | f:Freq] -> [* | ids:ptr]
# The numbers of all words, the best first (a dyn_arr; free it with da_free).
word ranked
    let f:Freq in
        f.counts@ da_len
        dup da_new
        let n ids in
            n for i in ids i da_push ids! end
            q( f | f @ before? )
            let order in ids order da_sort_by order qfree end
        end
    end
end
```

```l2 tests
import test.sl

#order_of [*, line:ptr | len:int] -> [*, words:ptr | words_len:int]
# The words of the line, ranked, with a space after each.
word order_of
    freq_new 64 strbuf_new
    let line:str f:Freq sb in
        f line count_line
        f ranked let ids in
            ids da_foreach let id in sb f.words@ id intern_str strbuf_append " " strbuf_append sb! end end
            ids da_free
        end
        f freq_free
        sb strbuf_detach
    end
end

test-each "the order"
    ( "a b b" "b a " ) ( "c a b" "a b c " ) ( "b a b a c" "a b c " ) ( "one two three two three three" "three two one " )
    ( "bee be" "be bee " ) ( "" "" )
    let line:str want:str in
        line order_of let got:str in got want assert-str= got str_free end
    end
end
```

<details>
<summary>Hints</summary>

1. `f.counts@ a da_get` is how often the first word came. The larger count shall come first, so
   take the second one less the first one.
2. When that is not 0, it is the answer: `dup 0 != if ret end drop`.
3. `f.words@ a intern_str` is the word itself. `strcmp` of both words is the answer for equal counts.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#before? [*, a:int, b:int | f:Freq] -> [* | order:int]
# The ranking of two words by their numbers: below 0 when A comes first.  The
# more frequent one does, and of two alike the one first in the alphabet.
word before?
    let a b f:Freq in
        f.counts@ b da_get f.counts@ a da_get -
        dup 0 != if ret end
        drop
        f.words@ a intern_str f.words@ b intern_str strcmp
    end
end
```

Worth keeping: a comparison leaves a difference. To sort by two things, use the second only when the
first difference is 0.

</details>

## Step 6: print the best ones

What is left is to show it. `printf` puts the numbers under each other: `%-12s` is a text in 12
columns, filled up on its right, and `%4d` a number in 4, filled up on its left.

### To do

<!-- exercise: top -->

`f 10 print_top` shall print the ten best words with their counts, or all when there are fewer.
Call it in `main` after the line with the numbers. The program is checked with this text:

```l2 start
#print_top [*, f:Freq | n:int] -> [*]
# The N best words with their counts, a line each.
word print_top 2drop end
```

```input
It was the best of times, it was the worst of times,
it was the age of wisdom, it was the age of foolishness.
```

It shall print:

```output
24 words, 10 distinct

it              4
of              4
the             4
was             4
age             2
times           2
best            1
foolishness     1
wisdom          1
worst           1
```

<details>
<summary>Hints</summary>

1. `f ranked` leaves the numbers of the words in their order. Free the array when you are done.
2. `n ids da_len min` is how many there are to print.
3. For the number `id`: `f.words@ id intern_str` is the word, `f.counts@ id da_get` its count. Then
   `"%-12s %4d\n" printf`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#print_top [*, f:Freq | n:int] -> [*]
# The N best words with their counts, a line each.
word print_top
    let f:Freq n in
        f ranked
        let ids in
            n ids da_len min for i in
                ids i da_get
                let id in f.words@ id intern_str f.counts@ id da_get "%-12s %4d\n" printf end
            end
            ids da_free
        end
    end
end

word main
    freq_new
    let f:Freq in
        f 0 count_all
        f.total@ f.counts@ da_len "%d words, %d distinct\n\n" printf
        f 10 print_top
        f freq_free
    end
    0
end
```

Worth keeping: `A B min for i in` goes through at most A of B things.

</details>

## Step 7: how many? You say it

The last step lets the user choose: `wordfreq 25` prints 25 words. `argc` is the number of the
arguments, the program's name included, and `1 arg` the first one after it.

What if someone writes `wordfreq many`? `parse_int` leaves the number and whether it was one. Then
the program does as if nothing was said.

### To do

<!-- exercise: args -->

`top_n` shall leave the first argument as a number, and `DEFAULT_TOP` when there is none or it is no
number. Use it in `main` in place of the 10. The program is started with the argument `2`, and gets
this text:

```l2 start
const DEFAULT_TOP 10

#top_n [*] -> [* | n:int]
# How many words to print: the first argument, else DEFAULT_TOP.
word top_n DEFAULT_TOP end
```

<!-- args: 2 -->

```input
the cat and the dog and the bird
```

It shall print:

```output
8 words, 5 distinct

the             3
and             2
```

<details>
<summary>Hints</summary>

1. `argc 2 < if DEFAULT_TOP ret end` is for the case without an argument.
2. `1 arg parse_int` leaves a number and a flag. When the flag is 0, drop the number and leave
   `DEFAULT_TOP`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#top_n [*] -> [* | n:int]
# How many words to print: the first argument, else DEFAULT_TOP.
word top_n
    argc 2 < if DEFAULT_TOP ret end
    1 arg parse_int not if drop DEFAULT_TOP end
end

word main
    freq_new
    let f:Freq in
        f 0 count_all
        f.total@ f.counts@ da_len "%d words, %d distinct\n\n" printf
        f top_n print_top
        f freq_free
    end
    0
end
```

Worth keeping: `parse_int` leaves a flag, so a wrong number is a case you can see, and not a 0.

</details>

## The program is done

Your file is a whole program now. Copy it where you like, and give it a text of yours:

```text
l2 run ~/.local/share/l2-learn/wordfreq/args.sl 20 < some-text.txt
```

[examples/wordfreq.sl](../../examples/wordfreq.sl) is the same program. Compare it with yours.

What you could add:

- Leave out the words that say little: "the", "of", "a". `sset_new` from `set.sl` is a set of
  strings.
- Count pairs of words, "of the".
- Draw the counts as bars. [`chart.sl`](../reference/stdlib.md#charts-in-the-terminal-chartsl) does
  it.
