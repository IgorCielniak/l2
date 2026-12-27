# mapped_dict: a file that is a data structure

You build a dictionary of 100000 words that lies in a file, and is ready the moment the file is
opened:

```
$ mapped_dict time
build it                 337808 us
save it                    1758 us
100000
open it                      19 us
find one word                26 us
...
read it from text        517880 us
```

Most programs read a file, take it apart, and build something from it in memory. Here you learn the
other way: the file is a picture of the memory. For that the pointers in it have to be *relative*.
There are six steps. You need the tutorials [Memory](../tutorials/memory.md),
[Containers](../tutorials/containers.md) and [Files](../tutorials/files.md).

## Step 1: which comes first?

A *search tree* finds a word without looking at all of them. Each entry has a word, and two others
below it: to the left all words that come before it, to the right all that come after. To find one,
start at the top, compare, and go left or right. In a flat tree of 100000 words that takes some 20
to 40 steps.

So all depends on one question: which of two words comes first? Compare the bytes that both have. If
these are the same, the shorter word is first.

### To do

<!-- exercise: compare -->

`text_cmp` shall leave a number below 0 when `a` comes before `b`, 0 when they are the same, and one
above 0 when `a` comes after `b`. `memcmp` (`[*, p, q | n]`) says this for `n` bytes.

```l2 start
import stdlib.sl

#text_cmp [*, a:str, b:str] -> [* | n:int]
# Below 0, 0 or above 0, as a comes before b, is b or comes after it.
word text_cmp 2drop 2drop 0 end

word main 0 end
```

```l2 tests
import test.sl

test-each "before" ( "ant" "bee" ) ( "ant" "ants" ) ( "" "a" ) ( "Z" "a" ) ( "10" "9" ) ( "a" "é" )
    let a:str b:str in a b text_cmp 0 assert< b a text_cmp 0 assert> end
end

test-each "the same" ( "ant" "ant" ) ( "" "" )
    text_cmp 0 assert=
end
```

<details>
<summary>Hints</summary>

1. `a.ptr b.ptr a.len b.len min memcmp` compares what both have.
2. Is that 0, then `a.len b.len -` decides.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#text_cmp [*, a:str, b:str] -> [* | n:int]
# Below 0, 0 or above 0, as a comes before b, is b or comes after it.
word text_cmp
    let a:str b:str in
        a.ptr b.ptr a.len b.len min memcmp dup 0 == if drop a.len b.len - end
    end
end
```

Worth keeping: a word that says before, same or after is all a tree has to know about its keys.

</details>

## Step 2: pointers that are distances

A pointer is an address in the memory of this program, now. In a file it would be worthless: the
next time everything lies somewhere else. But suppose an entry says "my left one lies 480 bytes
further". Then the whole may lie anywhere, as long as it stays together.

`relptr.sl` makes such pointers. In a `relative struct` the type `rel Entry` is one, and `rel str`
is a string. Nothing changes for the one who uses them: `e.left@` leaves an address, 0 for none, and
`e.left!` stores one.

All of it has to lie in one *block*. `rel_new` makes one, `Entry.new_in` takes an entry from it, and
`rel_str` puts a copy of a string into it. `entry_new` does both.

### To do

<!-- exercise: find -->

`dict_find` shall leave the entry of a word, or 0.

```l2 start
import relptr.sl

relative struct Entry
    field text rel str
    field value i64
    field left rel Entry    # the words before this one
    field right rel Entry   # those after it
end

relative struct Dict
    field count i64
    field top rel Entry
end

#entry_new [*, b:RelBlock, w:str | value:int] -> [* | e:Entry]
# An entry in the block, with a copy of the word.
word entry_new
    let b w:str value in
        b Entry.new_in let e:Entry in b w rel_str e.text! value e.value! e end
    end
end

#dict_find [*, d:Dict, w:str] -> [* | e:Entry]
# The word's entry, 0 when the dictionary has none.
word dict_find 2drop drop 0 end
```

```l2 tests
import test.sl

test "a small tree"
    1 20 shl rel_new let b in
        b Dict.new_in let d:Dict in
            d "x" dict_find 0 assert=
            #      m
            #   d     t
            #     f
            b "m" 1 entry_new let m:Entry in
                m d.top!
                b "d" 2 entry_new m.left! b "t" 3 entry_new m.right!
                b "f" 4 entry_new m.left@ let e:Entry in e.right! end
            end
            d "m" dict_find Entry.value@ 1 assert= d "d" dict_find Entry.value@ 2 assert=
            d "t" dict_find Entry.value@ 3 assert= d "f" dict_find Entry.value@ 4 assert=
            d "f" dict_find Entry.text@ "f" assert-str=
            d "a" dict_find 0 assert= d "g" dict_find 0 assert= d "z" dict_find 0 assert= d "" dict_find 0 assert=
        end
        b rel_free
    end
end
```

<details>
<summary>Hints</summary>

1. Begin with `d.top@ let e:Entry in`, and go on `while e do`.
2. `w e.text@ text_cmp let c in`: with 0 it is found, `break`. Below 0 go to `e.left@`, else to
   `e.right@`.
3. After the loop `e` is the entry or 0: both are the answer.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#dict_find [*, d:Dict, w:str] -> [* | e:Entry]
# The word's entry, 0 when the dictionary has none.
word dict_find
    let d:Dict w:str in
        d.top@
        let e:Entry in
            while e do
                w e.text@ text_cmp
                let c in
                    c 0 == if break end
                    c 0 < if e.left@ else e.right@ end e!
                end
            end
            e
        end
    end
end
```

Worth keeping: "480 bytes further" stays true when both move. "At 7f3a…" does not.

</details>

## Step 3: put a word in

Where does a new word belong? Look for it. The place where the way ends is the place where it
belongs. An empty dictionary is a case of its own: there the new entry becomes the top.

What if the word is there already? Then it gets the new value, and there is still one entry.

### To do

<!-- exercise: add -->

Write `dict_add`. It counts the entries in `d.count`.

```l2 start
#dict_add [*, b:RelBlock, d:Dict, w:str | value:int] -> [*]
# The word has the value from now on; it gets an entry when it has none.
word dict_add drop 2drop 2drop end
```

```l2 tests
import test.sl

test "put in, and found"
    1 20 shl rel_new let b in
        b Dict.new_in let d:Dict in
            b d "m" 1 dict_add d.count@ 1 assert=
            b d "d" 2 dict_add b d "t" 3 dict_add b d "f" 4 dict_add b d "a" 5 dict_add
            d.count@ 5 assert=
            d "m" dict_find Entry.value@ 1 assert= d "d" dict_find Entry.value@ 2 assert= d "t" dict_find Entry.value@ 3 assert=
            d "f" dict_find Entry.value@ 4 assert= d "a" dict_find Entry.value@ 5 assert= d "b" dict_find 0 assert=
            # (at its place)
            d.top@ Entry.left@ Entry.right@ Entry.text@ "f" assert-str=
        end
        b rel_free
    end
end

test "put in twice"
    1 20 shl rel_new let b in
        b Dict.new_in let d:Dict in
            b d "a" 1 dict_add b d "b" 2 dict_add b d "b" 7 dict_add b d "a" 8 dict_add
            d.count@ 2 assert= d "b" dict_find Entry.value@ 7 assert= d "a" dict_find Entry.value@ 8 assert=
        end
        b rel_free
    end
end
```

<details>
<summary>Hints</summary>

1. The loop is that of `dict_find`, but it has to stop one entry earlier, where the next one would
   be 0: `c 0 < if e.left@ else e.right@ end let next:Entry in`.
2. When `next` is 0, make the entry and hang it to `e`, on the same side: `e.left!` or `e.right!`.
3. Else `next e!`, and once more.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#dict_add [*, b:RelBlock, d:Dict, w:str | value:int] -> [*]
# The word has the value from now on; it gets an entry when it has none.
word dict_add
    let b d:Dict w:str value in
        d.top@
        let e:Entry in
            e not if b w value entry_new d.top! d.count@ 1 + d.count! ret end
            begin
                w e.text@ text_cmp
                let c in
                    c 0 == if value e.value! ret end
                    c 0 < if e.left@ else e.right@ end
                    let next:Entry in
                        next not if
                            b w value entry_new c 0 < if e.left! else e.right! end
                            d.count@ 1 + d.count! ret
                        end
                        next e!
                    end
                end
            again
        end
    end
end
```

Worth keeping: looking for a thing and finding where it belongs is the same way.

</details>

## Step 4: a hundred thousand

If the words came in the order of the alphabet, each would go to the right of the last one. The tree
would be a long list. `nth_word` gives words in a mixed order. (They are numbers as text. That is
enough here.)

With so many words one checks not each, but the whole: look up all, and add up their values. What the
sum of 0 to 99999 is one can work out.

### To do

<!-- exercise: many -->

`build` shall make a dictionary in the block and put all `WORDS` words into it, word `i` with the
value `i`. `look_up` shall look up all of them and leave the sum. Then it shall look up 1000 more,
`i int>hex`, and add 1 for each that is there. A word such as `1f` is not, `10` can be.

```l2 start
const WORDS 100000

#nth_word [* | i:int] -> [* | w:str]
# The i-th word, in an order that keeps the tree flat (in a buffer that the
# next call uses again).
word nth_word 7368787 * 0xfffff band int>str end

#build [* | b:RelBlock] -> [* | d:Dict]
# The dictionary of WORDS words in the block, the i-th one with the value i.
word build Dict.new_in end

#look_up [* | d:Dict] -> [* | sum:int]
# The sum of all words' values, each looked up; and 1 for each of 1000 more,
# hexadecimal numbers, that is there (those with a letter are not).
word look_up drop 0 end
```

```l2 tests
import test.sl

test "all of them"
    1 28 shl rel_new let b in
        b build let d:Dict in
            d.count@ WORDS assert=
            d 0 nth_word dict_find Entry.value@ 0 assert= d 99999 nth_word dict_find Entry.value@ 99999 assert=
            d look_up 4999950038 assert=
        end
        b rel_free
    end
end
```

<details>
<summary>Hints</summary>

1. `build`: `dup Dict.new_in let b d in`, a loop with `b d i nth_word i dict_add`, and `d` at the
   end.
2. `look_up`: `d i nth_word dict_find Entry.value@ sum + sum!`.
3. The sum of 0 to 99999 is 4999950000. The test wants 38 more: so many of the 1000 are there.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#build [* | b:RelBlock] -> [* | d:Dict]
# The dictionary of WORDS words in the block, the i-th one with the value i.
word build
    dup Dict.new_in
    let b d in
        WORDS for i in b d i nth_word i dict_add end
        d
    end
end

#look_up [* | d:Dict] -> [* | sum:int]
# The sum of all words' values, each looked up; and 1 for each of 1000 more,
# hexadecimal numbers, that is there (those with a letter are not).
word look_up
    0
    let d sum in
        WORDS for i in d i nth_word dict_find Entry.value@ sum + sum! end
        1000 for i in d i int>hex dict_find if sum 1 + sum! end end
        sum
    end
end
```

Worth keeping: the order in which things come decides the shape of a simple tree.

</details>

## Step 5: into a file and out of it

Now the block goes into a file as it is: `b d VERSION path Dict.save`. It leaves 0 or the number of
an error, and `rel_error` has the words for that. `path VERSION Dict.open` *maps* the file: the
system lets its bytes appear in memory, and reads from the disk only what is looked at. What it
leaves is below 0 for an error. `m Dict.root` is the dictionary, and `dict_find` works on it, the
same as before.

A file can be the wrong one. So it has a head with the shape of the structs and a version, and
`Dict.open` refuses what does not fit. When the meaning of the data changes, you change `VERSION`.
A file can also be damaged. `rel_sum_ok?` compares its checksum, and `Dict.verify` looks whether
every pointer stays inside. Both read all of the file, so that is not done each time.

### To do

<!-- exercise: file -->

`save_dict` shall build the dictionary, save it, and print the number of its words. `use_dict` shall
open the file and print `look_up`, `Dict.verify` and `rel_sum_ok?`. Then it shall try to open it
with the next version, and print the error. `main` does both with a file that `temp_file` makes, and
removes it.

```l2 start
import fs.sl
import str.sl

const VERSION 1             # of the program's data: files of another one are refused

#save_dict [*, path:str] -> [*]
# Builds the dictionary and saves it; prints how many words it has.
word save_dict 2drop end

#use_dict [*, path:str] -> [*]
# Opens the file and uses it as it lies there.
word use_dict 2drop end
```

```output
100000
4999950038
1
1
a file of another version
```

<details>
<summary>Hints</summary>

1. `save_dict`: `1 28 shl rel_new` is a block of up to 256 MB; only what is used takes memory. After
   the save it is not needed any more: `rel_free`.
2. `use_dict`: `path VERSION Dict.open let m in`, then `m 0 < if m as int rel_error eputs ret end`. At the
   end `m rel_close`.
3. `"/tmp/mapped_dict." temp_file` leaves the path and an open descriptor: `close ignore`. The path
   is a new string.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#save_dict [*, path:str] -> [*]
# Builds the dictionary and saves it; prints how many words it has.
word save_dict
    1 28 shl rel_new
    let path:str b in
        b build
        let d:Dict in
            b d VERSION path Dict.save
            let err in err if err rel_error eputs else d.count@ puti cr end end
        end
        b rel_free
    end
end

#use_dict [*, path:str] -> [*]
# Opens the file and uses it as it lies there.
word use_dict
    let path:str in
        path VERSION Dict.open
        let m in
            m 0 < if m as int rel_error eputs ret end
            m Dict.root look_up puti cr
            m Dict.verify puti cr
            m rel_sum_ok? puti cr
            m rel_close
        end
        # (after a change of the program's data, its files are refused)
        path VERSION 1 + Dict.open as int rel_error puts
    end
end

word main
    "/tmp/mapped_dict." temp_file close ignore
    let path:str in
        path save_dict
        path use_dict
        path unlink ignore path str_free
    end
    0
end
```

Worth keeping: a file that is mapped needs no loading, but a head that says what it is.

</details>

## Step 6: is it worth it?

Measure it, beside the usual way: a file of lines, a word and its value, that is read and built into
a tree. `to_text` makes such a text.

With an argument the program shall say how long each step took. `start` keeps the time, and `took`
prints what has passed since. Without an argument `took` prints nothing, so the output stays as it
was.

### To do

<!-- exercise: text -->

`from_text` shall make a dictionary of lines `word value`. Empty lines are passed over, and the last
line may have no line end. Then put `start` and `took` around the steps in `save_dict` and
`use_dict`, write `time_text`, and let `main` call it when there is an argument. Run it:
`l2 run FILE time`.

```l2 start
import fmt.sl
import gvars.sl
import strbuf.sl
import time.sl

#to_text [*] -> [* | text:ptr]
# The words as lines `word value`, in a strbuf.
word to_text
    2000000 strbuf_new
    let text in
        WORDS for i in text i nth_word strbuf_append " " strbuf_append i strbuf_append_int "\n" strbuf_append text! end
        text
    end
end

#from_text [*, b:RelBlock, text:str] -> [* | d:Dict]
# The dictionary from such lines; empty ones are passed over.
word from_text 2drop Dict.new_in end

global started              # when the step that is measured began

#start [*] -> [*]
word start monotonic_ns started! end

#took [*, what:str] -> [*]
# With an argument: how long it is since start.
word took
    monotonic_ns started @ - 1000 /
    let what:str us in
        argc 1 > if what us "%-22s %8d us\n" printf end
    end
end

#time_text [*] -> [*]
# How long the same takes from text.
word time_text end
```

```l2 tests
import test.sl

test-each "lines"
    ( "ant 1\nbee 22\ncow -3\n" 3 ) ( "ant 1\nbee 22\ncow -3" 3 ) ( "\nbee 22\n\n\ncow -3\nant 1\n\n" 3 ) ( "cow 5\nant 1\nbee 22\ncow -3" 3 )
    1 20 shl rel_new let text:str n b in
        b text from_text let d:Dict in
            d.count@ n assert=
            d "ant" dict_find Entry.value@ 1 assert= d "bee" dict_find Entry.value@ 22 assert= d "cow" dict_find Entry.value@ -3 assert=
        end
        b rel_free
    end
end

test "nothing"
    1 20 shl rel_new let b in b "" from_text Dict.count@ 0 assert= b rel_free end
end

test "all of them"
    to_text 1 28 shl rel_new let text b in
        b text strbuf_str from_text look_up 4999950038 assert=
        b rel_free text strbuf_free
    end
end
```

<details>
<summary>Hints</summary>

1. `while text.len do text '\n' str_cut drop let line:str rest:str in` takes one line after the other.
   `rest text.len! text.ptr!` goes on.
2. A line is cut again, at the blank: `line ' ' str_cut drop let name:str value:str in`.
3. A step that is measured: `start path VERSION Dict.open let m in "open it" took`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#from_text [*, b:RelBlock, text:str] -> [* | d:Dict]
# The dictionary from such lines; empty ones are passed over.
word from_text
    2 pick Dict.new_in
    let b text:str d in
        while text.len do
            text '\n' str_cut drop
            let line:str rest:str in
                line.len if
                    line ' ' str_cut drop
                    let name:str value:str in b d name value parse_int drop dict_add end
                end
                rest text.len! text.ptr!
            end
        end
        d
    end
end

#save_dict [*, path:str] -> [*]
# Builds the dictionary and saves it; prints how many words it has.
word save_dict
    1 28 shl rel_new
    let path:str b in
        start b build
        let d:Dict in
            "build it" took
            start b d VERSION path Dict.save
            let err in
                "save it" took
                err if err rel_error eputs else d.count@ puti cr end
            end
        end
        b rel_free
    end
end

#use_dict [*, path:str] -> [*]
# Opens the file and uses it as it lies there.
word use_dict
    let path:str in
        start path VERSION Dict.open
        let m in
            "open it" took
            m 0 < if m as int rel_error eputs ret end
            start m Dict.root "7368" dict_find drop "find one word" took
            start m Dict.root look_up "find all, 1000 more" took puti cr
            start m Dict.verify "check every pointer" took puti cr
            start m rel_sum_ok? "check the checksum" took puti cr
            m rel_close
        end
        # (after a change of the program's data, its files are refused)
        path VERSION 1 + Dict.open as int rel_error puts
    end
end

#time_text [*] -> [*]
# How long the same takes from text.
word time_text
    to_text 1 28 shl rel_new
    let text b in
        start b text strbuf_str from_text drop "read it from text" took
        b rel_free text strbuf_free
    end
end

word main
    "/tmp/mapped_dict." temp_file close ignore
    let path:str in
        path save_dict
        path use_dict
        argc 1 > if time_text end
        path unlink ignore path str_free
    end
    0
end
```

Worth keeping: measure the way you leave, too. Only then a number says something.

</details>

## The program is done

[examples/mapped_dict.sl](../../examples/mapped_dict.sl) is the same program. Compare it with yours.

What you could add:

- A word list of your own: read it once, and save it. The next start needs only `Dict.open`.
- `dict_each`, which calls a quotation for all words in the order of the alphabet: first the left
  side, then the entry, then the right side.
- A tree that stays flat in any order. Or an array of entries that is sorted, and halved at each
  step.
- Two programs that have the same file open. The system keeps one copy in memory for both.
