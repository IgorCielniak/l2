# kvstore: nothing gets lost

You build `kvstore`, a small database. It keeps values under names, in memory and in a file:

```
> set name Ada Lovelace
> get name
Ada Lovelace
> save
saved 1 keys (18 bytes)
```

Here you learn how a program keeps its data so that nothing gets lost, not even when it is killed
in the middle of its work: with a file that is always whole, and a *journal* of the changes. Real
databases do the same. There are seven steps. You need the tutorials
[Containers](../tutorials/containers.md), [Memory](../tutorials/memory.md) and
[Files, directories and other programs](../tutorials/files.md).

## Step 1: whose string is it?

The store is a map from strings to values, `smap.sl`. It makes its own copy of each key. Its value
is one cell, but a string is two: address and length. So the value is the address of a small
record, `Value`, which holds the string.

That string must be a copy, too. The text that comes in is a line of the input, and the next line
is read into the same place. So the store owns the copies, and has to free them: when a key is
removed, and when it gets a new value.

### To do

<!-- exercise: map -->

`store_del` shall remove a key with all that belongs to it, and leave whether it was there.
`store_set` shall store a copy of the value under the key. An old value is freed. `smap_get` leaves
the map, the value and a flag.

```l2 start
import stdlib.sl
import fs.sl
import smap.sl
import str.sl
import strbuf.sl

struct Value
    field text str          # a copy
end

struct Store
    field map ptr           # an smap: key -> its Value
    field path str          # the file (a copy)
    field log str           # and the journal (another)
end

#value_new [*, text:ptr | len:int] -> [* | v:Value]
word value_new
    str_copy Value.size halloc
    let text:str v:Value in text v.text! v end
end

#value_free [* | v:Value] -> [*]
word value_free let v:Value in v.text@ str_free v hfree end end

#store_new [*, path:ptr | len:int] -> [* | s:Store]
# An empty store for the file (nothing is read yet).
word store_new
    Store.size halloc
    let path:str s:Store in
        16 smap_new s.map!
        path str_copy s.path!
        path ".log" str_cat s.log!
        s
    end
end

#store_len [* | s:Store] -> [* | n:int]
word store_len Store.map@ smap_len end

#store_get [*, s:Store, key:ptr | len:int] -> [*, value:ptr, value_len:int | found:flag]
# The key's value (a view: it is gone at the next change).
word store_get
    let s:Store key:str in
        s.map@ key smap_get
        let v:Value found in
            drop
            found if v.text@ 1 else "" 0 end
        end
    end
end

#store_del [*, s:Store, key:ptr | len:int] -> [* | found:flag]
# Removes the key; 0 when it was not there.
word store_del
    let s:Store key:str in
        0
    end
end

#store_set [*, s:Store, key:ptr, key_len:int, value:ptr | len:int] -> [*]
word store_set
    let s:Store key:str value:str in
    end
end

#store_clear [* | s:Store] -> [*]
word store_clear
    let s:Store in
        s.map@ q( value_free 2drop ) smap_each
        s.map@ smap_clear drop
    end
end

#store_free [* | s:Store] -> [*]
word store_free
    let s:Store in
        s store_clear
        s.map@ smap_free s.path@ str_free s.log@ str_free
        s hfree
    end
end

word main 0 end
```

```l2 tests
import test.sl

#holds [*, s:Store, key:ptr, key_len:int, want:ptr | len:int] -> [*]
word holds
    let s key:str want:str in
        s key store_get let value:str found in found assert-true value want assert-str= end
    end
end

test "stored, found, removed"
    "t.kv" store_new let s in
        s "name" "Ada" store_set s "year" "1843" store_set
        s store_len 2 assert= s "name" "Ada" holds s "year" "1843" holds
        s "name" store_del 1 assert= s "name" store_del 0 assert=
        s "name" store_get assert-false 2drop s store_len 1 assert=
        s store_free
    end
end

test "a new value for a key, and a copy of the text"
    "t.kv" store_new "Ada" str_copy let s text:str in
        s "name" "Bo" store_set s "name" text store_set
        text.ptr 'X' c! s "name" "Ada" holds
        s store_len 1 assert=
        text str_free s store_free
    end
end

test "all memory is given back"
    halloc_count
    "t.kv" store_new let s in
        s "a" "1" store_set s "a" "2" store_set s "b" "3" store_set s "b" store_del drop
        # (a value made of the old one)
        s "a" s "a" store_get drop store_set s "a" "2" holds
        s store_free
    end
    halloc_count assert=
end
```

<details>
<summary>Hints</summary>

1. `store_del`: get the value first. If it is there, `value_free` it, and then `smap_remove` the key.
   The map frees its copy of the key.
2. `store_set` can use `store_del`: remove the old one, if any, and put the new one in.
3. Make the new value before you remove the old one. Someone may store a value that came from
   `store_get`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#store_del [*, s:Store, key:ptr | len:int] -> [* | found:flag]
# Removes the key; 0 when it was not there.
word store_del
    let s:Store key:str in
        s.map@ key smap_get
        let v found in
            drop
            found if v value_free s.map@ key smap_remove 2drop end
            found
        end
    end
end

#store_set [*, s:Store, key:ptr, key_len:int, value:ptr | len:int] -> [*]
word store_set
    let s:Store key:str value:str in
        value value_new                          # (first: the value may be the old one's text)
        let v in
            s key store_del drop
            s.map@ key v smap_set s.map!
        end
    end
end
```

Worth keeping: one word makes a thing, one frees it, and every way out of the map goes through the second.

</details>

## Step 2: in order

A map has no order: its entries lie where the hash of the key puts them. For a list that people
read, the keys are sorted when it is made. `smap_each` calls a quotation with each entry, the key
and the value on top of what was on the stack. So the list of keys can lie below, and grow.

### To do

<!-- exercise: list -->

`store_keys` shall leave a string list of all keys in the order of the alphabet. `store_list` shall
print a line for each entry: the key in 8 columns, a space, the value.

```l2 start
import fmt.sl

#store_keys [* | s:Store] -> [* | keys:ptr]
# The keys in the order of the alphabet (a strlist of views; free the list).
word store_keys drop strlist_new end

#store_list [* | s:Store] -> [*]
# A line for each entry.
word store_list drop end
```

```l2 tests
import test.sl

word cities
    "t.kv" store_new let s in
        s "name" "Ada" store_set s "city" "London" store_set s "a" "" store_set s "language" "L2" store_set
        s store_list
        s store_free
    end
end

test "the list"
    "a        \ncity     London\nlanguage L2\nname     Ada\n" assert-stdout ( cities )
end

test "nothing in it"
    "t.kv" store_new let s in
        s store_keys let keys in keys strlist_len 0 assert= keys strlist_free end
        s store_free
    end
end
```

<details>
<summary>Hints</summary>

1. In the quotation the key and the value are on top, the list below them: `q( drop strlist_push )`.
2. `strlist_new s.map@ q( ... ) smap_each` leaves the list. `strlist_sort` sorts it.
3. `keys strlist_foreach` runs its body with each string, and `"%-8s %s\n" printf` prints a line.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#store_keys [* | s:Store] -> [* | keys:ptr]
# The keys in the order of the alphabet (a strlist of views; free the list).
word store_keys strlist_new swap Store.map@ q( drop strlist_push ) smap_each strlist_sort end

#store_list [* | s:Store] -> [*]
# A line for each entry.
word store_list
    let s in
        s store_keys
        let keys in
            keys strlist_foreach
                let key:str in key s key store_get drop "%-8s %s\n" printf end
            end
            keys strlist_free
        end
    end
end
```

Worth keeping: keep data in the way that finds it fast, and sort when somebody looks.

</details>

## Step 3: a command that changes something

`set name Ada Lovelace` is a line of text. Its first word says what to do, the second is the key,
all the rest is the value. `split_word` takes the first word off a text and leaves it and the rest,
so it is used twice.

Three commands change the store: `set`, `del` and `clear`. They get a word of their own, `apply`.
Step 6 will show why.

### To do

<!-- exercise: apply -->

`split_word` shall leave the first word of the text, and the rest without the spaces before it. Spaces
before the first word do not count. `apply` shall run a line with one of the three commands, and
leave 1. It leaves 0 when it is another command, or `del` finds no such key.

```l2 start
#split_word [*, text:ptr | len:int] -> [*, word:ptr, word_len:int, rest:ptr | rest_len:int]
# The first word, and what comes after it and its spaces.
word split_word "" end

#apply [*, s:Store, line:ptr | len:int] -> [* | done:flag]
# A command that changes the store: `set KEY VALUE`, `del KEY` or `clear`; 0
# when it is none of them, or the key is not there.
word apply
    split_word
    let s name:str rest:str in
        0
    end
end
```

```l2 tests
import test.sl

test-each "the first word and the rest"
    ( "set a b c" "set" "a b c" ) ( "  list  " "list" "" ) ( "a   b " "a" "b " ) ( "" "" "" ) ( "x" "x" "" )
    let text:str first:str after:str in
        text split_word let w:str rest:str in w first assert-str= rest after assert-str= end
    end
end

#holds [*, s:Store, key:ptr, key_len:int, want:ptr | len:int] -> [*]
word holds
    let s key:str want:str in
        s key store_get let value:str found in found assert-true value want assert-str= end
    end
end

test "the commands"
    "t.kv" store_new let s in
        s "set name Ada Lovelace " apply 1 assert= s "name" "Ada Lovelace" holds
        s "set  empty" apply 1 assert= s "empty" "" holds
        s "del empty" apply 1 assert= s "del empty" apply 0 assert= s store_len 1 assert=
        s "list" apply 0 assert= s "" apply 0 assert= s store_len 1 assert=
        s "clear" apply 1 assert= s store_len 0 assert=
        s store_free
    end
end
```

<details>
<summary>Hints</summary>

1. `ltrim` takes the spaces before a text away. `' ' str_cut` splits at the first one and leaves a
   flag, too.
2. `apply`: `rest split_word` leaves the key and the value. Then a `match` on `name`: it compares
   strings as well.
3. `["set"] => s key value rtrim store_set 1`, and `[_] => 0` at the end.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#split_word [*, text:ptr | len:int] -> [*, word:ptr, word_len:int, rest:ptr | rest_len:int]
# The first word, and what comes after it and its spaces.
word split_word
    ltrim ' ' str_cut drop ltrim
end

#apply [*, s:Store, line:ptr | len:int] -> [* | done:flag]
# A command that changes the store: `set KEY VALUE`, `del KEY` or `clear`; 0
# when it is none of them, or the key is not there.
word apply
    split_word
    let s name:str rest:str in
        rest split_word
        let key:str value:str in
            name
            match
                ["set"] => s key value rtrim store_set 1
                ["del"] => s key store_del
                ["clear"] => s store_clear 1
                [_] => 0
            end
        end
    end
end
```

Worth keeping: a `match` on strings is a table of commands.

</details>

## Step 4: a program

Now lines come from the standard input, and each is run. The commands that only look, such as
`get`, are done by `command` itself. `set` first asks whether the line is right. A key without a
name is a mistake, and one with a `=` in it, too: in the file of the next step the `=` ends the key.

### To do

<!-- exercise: commands -->

Write `set_command` and `command`. An empty line does nothing. `run_commands` is there. `main` shall
make a store, run the commands and free it. With this input:

```l2 start
import bufio.sl

#set_command [*, s:Store, line:ptr, len:int, key:ptr | key_len:int] -> [*]
word set_command
    let s line:str key:str in
    end
end

#command [*, s:Store, line:ptr | len:int] -> [*]
# Runs one line.
word command
    let s line:str in
        "> " write_buf line puts
    end
end

#run_commands [* | s:Store] -> [*]
# A command for each line of the standard input.
word run_commands
    0 4096 br_new
    let s reader in
        while reader br_line do s -rot command end
        2drop
        reader br_free
    end
end
```

```input
set name Ada Lovelace
set lang L2
get name
del lang
get lang
del lang
list
set
set a=b c
clear
count
jump
```

```output
> set name Ada Lovelace
> set lang L2
> get name
Ada Lovelace
> del lang
> get lang
lang: not set
> del lang
lang: not set
> list
name     Ada Lovelace
> set
usage: set KEY VALUE
> set a=b c
a key has no =
> clear
> count
0
> jump
unknown command: jump
```

<details>
<summary>Hints</summary>

1. `line split_word` leaves the name and the rest, `rest split_word 2drop` the key.
2. `match` on the name, with a line for `""`, `set`, `get`, `del`, `list`, `count`, `clear`, and
   `[_]`.
3. `s line apply` does the work of `del` and `clear`. For `del` its result says whether the key was
   there.
4. `key '=' index_of_byte` is 0 or more when there is one.
5. `main`: `"store.kv" store_new let s in s run_commands s store_free end 0`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#set_command [*, s:Store, line:ptr, len:int, key:ptr | key_len:int] -> [*]
word set_command
    let s line:str key:str in
        key.len 0 == if "usage: set KEY VALUE" puts
        elif key '=' index_of_byte 0 >= if "a key has no =" puts
        else s line apply drop
        end
    end
end

#command [*, s:Store, line:ptr | len:int] -> [*]
# Runs one line.
word command
    let s line:str in
        "> " write_buf line puts
        line split_word
        let name:str rest:str in
            rest split_word 2drop
            let key:str in
                name
                match
                    [""] =>
                    ["set"] => s line key set_command
                    ["get"] =>
                        s key store_get
                        let value:str found in
                            found if value puts else key "%s: not set\n" printf end
                        end
                    ["del"] => s line apply not if key "%s: not set\n" printf end
                    ["list"] => s store_list
                    ["count"] => s store_len puti cr
                    ["clear"] => s line apply drop
                    [_] => name "unknown command: %s\n" printf
                end
            end
        end
    end
end

word main
    "store.kv" store_new
    let s in s run_commands s store_free end
    0
end
```

Worth keeping: check what comes from outside at the door. Behind it nobody has to ask again.

</details>

## Step 5: a file that is always whole

The file has a line for each entry, `name=Ada Lovelace`. People can read it, and so can other
programs.

To write a file is to empty it first. When the program is killed just then, or the disk is full,
the old data is gone and the new is not there. `file_write_atomic` does it in another way: it
writes a second file, and when that is complete, it takes the first one's name. The system does
that in one go. So at any moment there is a whole file, the old one or the new.

### To do

<!-- exercise: file -->

`store_text` shall leave the text of the file, sorted, as a new string. `store_read` shall add the
entries of such a text. `store_save` shall write the file, and `store_load` put its entries in
place of those in the store. (The journal, `s.log`, belongs to the next step: a save removes it.)

```l2 start
#store_text [* | s:Store] -> [*, text:ptr | len:int]
# The file's text: a line KEY=VALUE for each entry (a new string).
word store_text drop "" str_copy end

#store_read [*, s:Store, text:ptr | len:int] -> [*]
# The entries of such a text added.  A line without a key is left out.
word store_read 2drop drop end

#store_save [* | s:Store] -> [* | res:int]
# Writes the file and empties the journal: 0, or a negative errno.
word store_save drop -1 end

#store_load [* | s:Store] -> [* | ok:flag]
# The store as the file has it; 0, and nothing is changed, when it cannot be
# read.
word store_load drop 0 end
```

```l2 tests
import test.sl

#text_is [*, s:Store, want:ptr | len:int] -> [*]
word text_is
    let s want:str in s store_text let text:str in text want assert-str= text str_free end end
end

test "the text"
    "t.kv" store_new let s in
        s "" text_is
        s "name" "Ada" store_set s "city" "a = b" store_set
        s "city=a = b\nname=Ada\n" text_is
        s store_free
    end
end

test "and back"
    "t.kv" store_new let s in
        s "name" "Bo" store_set
        s "city=a = b\nno line\n\n=x\nname=Ada\nlast=" store_read
        s "city=a = b\nlast=\nname=Ada\n" text_is
        s store_free
    end
end

test "saved and loaded"
    "learn-kv-" mkdtemp drop let dir:str in
        dir "/t.kv" str_cat let path:str in
            path store_new let s in
                s "name" "Ada" store_set
                s store_load 0 assert= s store_len 1 assert=
                s store_save 0 assert=
                s "other" "x" store_set
                s store_load 1 assert= s "name=Ada\n" text_is
                s store_free
            end
            path unlink 0 assert= path str_free
        end
        dir rmdir 0 assert= dir str_free
    end
end
```

<details>
<summary>Hints</summary>

1. `store_text`: a `strbuf`, and `strbuf_append` for each key, `=`, value and `\n`.
   `strbuf_detach` leaves the string.
2. `store_read`: take line after line with `text 10 str_cut drop`, and split each with
   `line '=' str_cut`. Only the first `=` counts. The flag says whether there was one.
3. `store_save`: `s.path@ text file_write_atomic` leaves 0, or a negative number that says what went
   wrong. After a success, `s.log@ unlink ignore`.
4. `store_load`: read the file first. Empty the store only when that worked.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#store_text [* | s:Store] -> [*, text:ptr | len:int]
# The file's text: a line KEY=VALUE for each entry (a new string).
word store_text
    256 strbuf_new
    let s sb in
        s store_keys
        let keys in
            keys strlist_foreach
                let key:str in
                    sb key strbuf_append "=" strbuf_append
                    s key store_get drop strbuf_append "\n" strbuf_append sb!
                end
            end
            keys strlist_free
        end
        sb strbuf_detach
    end
end

#store_read [*, s:Store, text:ptr | len:int] -> [*]
# The entries of such a text added.  A line without a key is left out.
word store_read
    let s text:str in
        while text.len do
            text 10 str_cut drop
            let line:str rest:str in
                line '=' str_cut
                let key:str value:str found in
                    found key.len and if s key value store_set end
                end
                rest text.len! text.ptr!
            end
        end
    end
end

#store_save [* | s:Store] -> [* | res:int]
# Writes the file and empties the journal: 0, or a negative errno.
word store_save
    let s:Store in
        s store_text
        let text:str in
            s.path@ text file_write_atomic
            text str_free
        end
        dup 0 < if ret end
        s.log@ unlink ignore                     # (there may be none)
    end
end

#store_load [* | s:Store] -> [* | ok:flag]
# The store as the file has it; 0, and nothing is changed, when it cannot be
# read.
word store_load
    let s:Store in
        s.path@ file_read
        let text:str ok in
            ok if
                s store_clear
                s text store_read
                s.log@ unlink ignore             # (what it had changed is gone)
            end
            text str_free
            ok
        end
    end
end
```

Worth keeping: write the new file beside the old one, then rename it. A file that is half written has no name yet.

</details>

## Step 6: the journal

Between two saves the changes are in memory only. Saving after each of them would write the whole
file for one key. A journal is cheaper: each change is a line that is added at the end of a second
file. What is a good form for such a line? The command itself. To read the journal is then to run
its commands again, with the same `apply`.

So the store opens like this: read the file, run the journal, save. After that the journal is empty
again.

The program can be killed in the middle of a line, too. A last line without its newline was not
finished, and does not count.

### To do

<!-- exercise: journal -->

`change` shall `apply` a line, and when that did something, add it to the journal. `replay` shall
apply each whole line of a journal's text. `store_open` shall leave the store of a file as it was
when the last program ended, however it ended. Then let `command` and `set_command` use `change` in
place of `apply`, and know `save` and `load`.

```l2 start
#change [*, s:Store, line:ptr | len:int] -> [* | done:flag]
# The command applied, and written to the journal.
word change apply end

#replay [*, s:Store, text:ptr | len:int] -> [*]
# The commands of a journal applied again.  A last line without its newline was
# not finished, and does not count.
word replay 2drop drop end

#store_open [*, path:ptr | len:int] -> [* | s:Store]
# The store of the file, with the changes that were not saved.
word store_open store_new end

#save_command [* | s:Store] -> [*]
word save_command
    let s:Store in
        s store_save
        let res in
            res 0 < if res "save: cannot write the file (%d)\n" printf ret end
            s store_len s.path@ file_size "saved %d keys (%d bytes)\n" printf
        end
    end
end
```

```l2 tests
import test.sl

#text_is [*, s:Store, want:ptr | len:int] -> [*]
word text_is
    let s want:str in s store_text let text:str in text want assert-str= text str_free end end
end

test "a journal's text"
    "t.kv" store_new let s in
        s "set a 1\nset b 2\ndel a\nset c 3\nset b 4" replay
        s "b=2\nc=3\n" text_is
        s store_free
    end
end

test "a program that ended without a save"
    "learn-kv-" mkdtemp drop let dir:str in
        dir "/t.kv" str_cat let path:str in
            path store_open let s:Store in
                s "set a 1" change 1 assert= s "set b 2" change 1 assert=
                s "del x" change 0 assert= s "del a" change 1 assert=
                s.log@ file_read assert-true let log:str in
                    log "set a 1\nset b 2\ndel a\n" assert-str= log str_free
                end
                path exists? assert-false
                s store_free
            end
            path store_open let s:Store in
                s "b=2\n" text_is path exists? assert-true s.log@ exists? assert-false
                s "clear" change 1 assert=
                s store_free
            end
            path store_open let s in s "" text_is s store_free end
            path unlink 0 assert= path str_free
        end
        dir rmdir 0 assert= dir str_free
    end
end
```

<details>
<summary>Hints</summary>

1. `change`: `s line apply dup if ... end` keeps the result. `line "\n" str_cat` is a new string, and
   `file_append` adds it to the file.
2. `replay`: go on while the text still has a newline: `text 10 index_of_byte 0 >=`.
3. `store_open`: `store_new`, then `file_read` of `s.path@` and, if it is there, `store_read`. Then
   the same with `s.log@` and `replay`, and a `store_save`.
4. `file_read` leaves a string to free also when it could not read.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#change [*, s:Store, line:ptr | len:int] -> [* | done:flag]
# The command applied, and written to the journal.
word change
    let s:Store line:str in
        s line apply dup if
            line "\n" str_cat
            let entry:str in
                s.log@ entry file_append 0 < if "cannot write the journal" eputs end
                entry str_free
            end
        end
    end
end

#replay [*, s:Store, text:ptr | len:int] -> [*]
# The commands of a journal applied again.  A last line without its newline was
# not finished, and does not count.
word replay
    let s text:str in
        while text 10 index_of_byte 0 >= do
            text 10 str_cut drop
            let line:str rest:str in
                s line apply drop
                rest text.len! text.ptr!
            end
        end
    end
end

#store_open [*, path:ptr | len:int] -> [* | s:Store]
# The store of the file, with the changes that were not saved.
word store_open
    store_new
    let s:Store in
        s.path@ file_read
        let text:str ok in ok if s text store_read end text str_free end
        s.log@ file_read
        let text:str ok in
            ok if
                s text replay
                s store_save 0 < if "cannot save the store" eputs end
            end
            text str_free
        end
        s
    end
end

#set_command [*, s:Store, line:ptr, len:int, key:ptr | key_len:int] -> [*]
word set_command
    let s line:str key:str in
        key.len 0 == if "usage: set KEY VALUE" puts
        elif key '=' index_of_byte 0 >= if "a key has no =" puts
        else s line change drop
        end
    end
end

#command [*, s:Store, line:ptr | len:int] -> [*]
# Runs one line.
word command
    let s line:str in
        "> " write_buf line puts
        line split_word
        let name:str rest:str in
            rest split_word 2drop
            let key:str in
                name
                match
                    [""] =>
                    ["set"] => s line key set_command
                    ["get"] =>
                        s key store_get
                        let value:str found in
                            found if value puts else key "%s: not set\n" printf end
                        end
                    ["del"] => s line change not if key "%s: not set\n" printf end
                    ["list"] => s store_list
                    ["count"] => s store_len puti cr
                    ["save"] => s save_command
                    ["load"] =>
                        s store_load if s store_len "loaded %d keys\n" printf
                        else "load: cannot read the file" puts
                        end
                    ["clear"] => s line change drop
                    [_] => name "unknown command: %s\n" printf
                end
            end
        end
    end
end
```

Worth keeping: write down what you do before you forget it: first the journal, the big file when there is time.

</details>

## Step 7: the program

`kvstore notes.kv` keeps its store in that file. Without an argument it is there to try things out,
so it uses a new directory under /tmp and removes it at the end. `mkdtemp` makes one with a name
that nobody else has.

### To do

<!-- exercise: program -->

`run_file` shall open the store of the file, run the commands, and free it. `run_temporary` shall do
that in a new directory and leave nothing behind, no file and no journal. `main` chooses: with an
argument that file, without one the directory. The tests have no input, so no commands are run.
Then start it yourself: `l2 run FILE notes.kv`.

```l2 start
#run_file [*, path:ptr | len:int] -> [*]
# The commands on the store in the file.
word run_file 2drop end

#run_temporary [*] -> [*]
# The commands on a store in a new directory, removed after them.
word run_temporary end
```

```l2 tests
import test.sl

test "a file, and what was not saved"
    "learn-kv-" mkdtemp drop let dir:str in
        dir "/t.kv" str_cat let path:str in
            path "a=1\n" file_write ignore
            path ".log" str_cat let log:str in
                log "set b 2\n" file_write ignore
                path run_file
                log exists? assert-false log str_free
            end
            path file_read assert-true let text:str in text "a=1\nb=2\n" assert-str= text str_free end
            path unlink ignore path str_free
        end
        dir rmdir 0 assert= dir str_free
    end
end

test "a store in a new directory, and its memory given back"
    halloc_count run_temporary halloc_count assert=
end
```

<details>
<summary>Hints</summary>

1. `run_file` is `store_open`, `run_commands` and `store_free`.
2. `"l2-kvstore-" mkdtemp` leaves the path and 0 when it worked. `dir "store.kv" path_join` is the
   file.
3. `rmdir` removes only an empty directory. So `unlink` the file and the journal first. One of them
   may not be there: `ignore`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#run_file [*, path:ptr | len:int] -> [*]
# The commands on the store in the file.
word run_file
    store_open
    let s in s run_commands s store_free end
end

#run_temporary [*] -> [*]
# The commands on a store in a new directory, removed after them.
word run_temporary
    "l2-kvstore-" mkdtemp 0 < if "cannot make a directory" die end
    let dir:str in
        dir "store.kv" path_join
        let path:str in
            path run_file
            path unlink ignore
            path ".log" str_cat let log:str in log unlink ignore log str_free end
            path str_free
        end
        dir rmdir ignore
        dir str_free
    end
end

word main
    argc 1 > if 1 arg run_file else run_temporary end
    0
end
```

Worth keeping: what a program makes for itself, it takes away at the end.

</details>

## The program is done

[examples/kvstore.sl](../../examples/kvstore.sl) is the same program. Compare it with yours. Give it a
file, set a few keys, kill it with Ctrl-C, and start it again.

What you could add:

- `get na*`: all keys that begin with `na`. The sorted keys make that easy.
- A line that says when a value was set, and a value that is gone after some time.
- When the machine itself loses power, the last lines of the journal may be lost: the system writes
  them later. `fsync` waits until they are on the disk.
- Let other programs ask, over a socket: the project `http_server` shows how.
