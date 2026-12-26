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

# ── The file ──────────────────────────────────────────────────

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

# ── The journal ───────────────────────────────────────────────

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

# ── Commands ──────────────────────────────────────────────────

#set_command [*, s:Store, line:ptr, len:int, key:ptr | key_len:int] -> [*]
word set_command
    let s line:str key:str in
        key.len 0 == if "usage: set KEY VALUE" puts
        elif key '=' index_of_byte 0 >= if "a key has no =" puts
        else s line change drop
        end
    end
end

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
