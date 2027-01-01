# kvstore - a key-value store kept in memory, with a file and a journal
#
#   l2 run examples/kvstore.sl < examples/kvstore.stdin
#   l2 run examples/kvstore.sl notes.kv           # keep the store in notes.kv
#
# Commands, one per line:
#   set KEY VALUE...   get KEY   del KEY   list   count
#   save               write the store to its file
#   load               replace the store with the file's contents
#   clear              empty the store
#
# The store is a map from strings (smap.sl) to records, each with a copy of the
# value.  Its file has a line per entry, KEY=VALUE, sorted (so a key has no
# `=`).
#
# Each change is written at once to the journal, FILE.log, as the command that
# made it.  A program that is ended before a `save` has lost nothing: the next
# one reads the file, runs the journal's commands again, and saves.  A save
# writes a second file and puts it in the first one's place, so there is a
# whole file at any moment.
#
# Without an argument the file is in a new directory under /tmp, which is
# removed at the end.
#
# docs/projects/kvstore.md builds this program step by step.

import stdlib.sl
import bufio.sl
import fmt.sl
import fs.sl
import smap.sl
import str.sl
import strbuf.sl

struct Store
    field map ptr           # an smap: key -> its Value
    field path str          # the file (a copy)
    field log str           # and the journal (another)
end

struct Value
    field text str          # a copy
end

# ── The map ───────────────────────────────────────────────────

[*, text:ptr | len:int] -> [* | v:Value]
word value_new
    str_copy Value.size halloc
    let text:str v:Value in text v.text! v end
end

[* | v:Value] -> [*]
word value_free let v:Value in v.text@ str_free v hfree end end

# An empty store for the file (nothing is read yet).
[*, path:ptr | len:int] -> [* | s:Store]
word store_new
    Store.size halloc
    let path:str s:Store in
        16 smap_new s.map!
        path str_copy s.path!
        path ".log" str_cat s.log!
        s
    end
end

[* | s:Store] -> [* | n:int]
word store_len Store.map@ smap_len end

# The key's value (a view: it is gone at the next change).
[*, s:Store, key:ptr | len:int] -> [*, value:ptr, value_len:int | found:bool]
word store_get
    let s:Store key:str in
        s.map@ key smap_find
        let v:Value found in
            found if v.text@ 1 else "" 0 end
        end
    end
end

# Removes the key; 0 when it was not there.
[*, s:Store, key:ptr | len:int] -> [* | found:bool]
word store_del
    let s:Store key:str in
        s.map@ key smap_find
        let v found in
            found if v value_free s.map@ key smap_remove 2drop end
            found
        end
    end
end

[*, s:Store, key:ptr, key_len:int, value:ptr | len:int] -> [*]
word store_set
    let s:Store key:str value:str in
        value value_new                          # (first: the value may be the old one's text)
        let v in
            s key store_del drop
            s.map@ key v smap_set s.map!
        end
    end
end

[* | s:Store] -> [*]
word store_clear
    let s:Store in
        s.map@ as Map(str Value) foreach value_free 2drop end
        s.map@ smap_clear drop
    end
end

[* | s:Store] -> [*]
word store_free
    let s:Store in
        s store_clear
        s.map@ smap_free s.path@ str_free s.log@ str_free
        s hfree
    end
end

# The keys in the order of the alphabet (a strlist of views; free the list).
[* | s:Store] -> [* | keys:ptr]
word store_keys strlist_new swap Store.map@ as Map(str Value) foreach drop strlist_push end strlist_sort end

# A line for each entry.
[* | s:Store] -> [*]
word store_list
    let s in
        s store_keys
        let keys:List(str) in
            keys foreach
                let key:str in key s key store_get drop "%-8s %s\n" printf end
            end
            keys strlist_free
        end
    end
end

# ── The file ──────────────────────────────────────────────────

# The file's text: a line KEY=VALUE for each entry (a new string).
[* | s:Store] -> [*, text:ptr | len:int]
word store_text
    256 strbuf_new
    let s sb in
        s store_keys
        let keys:List(str) in
            keys foreach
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

# The entries of such a text added.  A line without a key is left out.
[*, s:Store, text:ptr | len:int] -> [*]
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

# Writes the file and empties the journal.
[* | s:Store] -> [* | err:Err]
word store_save
    let s:Store in
        s store_text
        let text:str in
            defer text str_free end
            s.path@ text file_write_atomic ?ret
        end
        s.log@ unlink ignore                     # (there may be none)
        0
    end
end

# The store as the file has it; nothing is changed when it cannot be read.
[* | s:Store] -> [* | err:Err]
word store_load
    let s:Store in
        s.path@ file_read ?ret
        let text:str in
            s store_clear
            s text store_read
            s.log@ unlink ignore                 # (what it had changed is gone)
            text str_free
        end
        0
    end
end

# ── The journal ───────────────────────────────────────────────

# The first word, and what comes after it and its spaces.
[*, text:ptr | len:int] -> [*, word:ptr, word_len:int, rest:ptr | rest_len:int]
word split_word
    ltrim ' ' str_cut drop ltrim
end

# A command that changes the store: `set KEY VALUE`, `del KEY` or `clear`; 0
# when it is none of them, or the key is not there.
[*, s:Store, line:ptr | len:int] -> [* | done:bool]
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

# The command applied, and written to the journal.
[*, s:Store, line:ptr | len:int] -> [* | done:bool]
word change
    let s:Store line:str in
        s line apply dup if
            line "\n" str_cat
            let entry:str in
                s.log@ entry file_append if "cannot write the journal" eputs end
                entry str_free
            end
        end
    end
end

# The commands of a journal applied again.  A last line without its newline was
# not finished, and does not count.
[*, s:Store, text:ptr | len:int] -> [*]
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

# The store of the file, with the changes that were not saved.
[*, path:ptr | len:int] -> [* | s:Store]
word store_open
    store_new
    let s:Store in
        # (a new store has no file yet: an empty text)
        s.path@ file_read ignore
        let text:str in s text store_read text str_free end
        s.log@ file_read
        let text:str err in
            err 0 == if
                s text replay
                s store_save if "cannot save the store" eputs end
                text str_free
            end
        end
        s
    end
end

# ── Commands ──────────────────────────────────────────────────

[*, s:Store, line:ptr, len:int, key:ptr | key_len:int] -> [*]
word set_command
    let s line:str key:str in
        key.len 0 == if "usage: set KEY VALUE" puts
        elif key '=' index_of_byte 0 >= if "a key has no =" puts
        else s line change drop
        end
    end
end

[* | s:Store] -> [*]
word save_command
    let s:Store in
        s store_save
        let err in
            err if err as int "save: cannot write the file (%d)\n" printf ret end
            s store_len s.path@ file_size ignore "saved %d keys (%d bytes)\n" printf
        end
    end
end

# Runs one line.
[*, s:Store, line:ptr | len:int] -> [*]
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
                        s store_load 0 == if s store_len "loaded %d keys\n" printf
                        else "load: cannot read the file" puts
                        end
                    ["clear"] => s line change drop
                    [_] => name "unknown command: %s\n" printf
                end
            end
        end
    end
end

# A command for each line of the standard input.
[* | s:Store] -> [*]
word run_commands
    0 4096 br_new
    let s reader in
        while reader br_line do s -rot command end
        2drop
        reader br_free
    end
end

# The commands on the store in the file.
[*, path:ptr | len:int] -> [*]
word run_file
    store_open
    let s in s run_commands s store_free end
end

# The commands on a store in a new directory, removed after them.
[*] -> [*]
word run_temporary
    "l2-kvstore-" mkdtemp if "cannot make a directory" die end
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
