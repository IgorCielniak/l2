# kvstore - a key-value store kept in a sorted map and saved to a file
#
#   ./build/l2c examples/kvstore.sl -o kvstore
#   ./kvstore < examples/kvstore.stdin
#   ./kvstore notes.kv              # keep the store in notes.kv
#
# Commands, one per line:
#   set KEY VALUE...   get KEY   del KEY   list   count
#   save               write the store to its file
#   load               replace the store with the file's contents
#   clear              empty the store (the file stays)
#
# The store is a sortedmap.sl skip list ordered by a comparison word of our
# own, so its keys can be strings: a key or value is a 16-byte record
# holding a string's address and length.  Each string is a copy (str_copy)
# owned by the store and freed when its entry goes.
#
# Without an argument the file is a fresh directory under /tmp, made with
# fs.sl's mkdir and removed (with the file) at the end.  The file has a
# line per entry, KEY=VALUE.

import stdlib.sl
import sortedmap.sl
import strbuf.sl
import str.sl
import fs.sl
import bufio.sl
import fmt.sl
import gvars.sl

global store                # the map: key record -> value record
global probe                # a record for lookups, pointing into the input
global path                 # the store's file: address ...
global path_len             # ... and length
global temp_dir             # the directory made for it (0: none)
global temp_dir_len

# ── String records ────────────────────────────────────────────

#rec_str [* | rec] -> [*, addr | len]
word rec_str dup @ swap 8 + @ end

#rec_new [*, addr | len] -> [* | rec]
# A record holding a copy of the string.
word rec_new
    str_copy 16 halloc
    with a n r in
        r @ a @ !
        r @ 8 + n @ !
        r @
    end
end

#rec_free [* | rec] -> [*]
word rec_free dup rec_str str_free hfree end

#by_key [*, rec_a | rec_b] -> [* | order]
# The store's order: the keys' bytes.
word by_key swap rec_str rot rec_str strcmp end

# ── The store ─────────────────────────────────────────────────

#kv_find [*, addr | len] -> [* | node]
# The entry with the key, or 0.
word kv_find
    probe @ 8 + swap ! probe @ swap !
    store @ probe @ sm_lower
    dup 0 == if ret end
    dup sm_node_key probe @ by_key 0 != if drop 0 end
end

#kv_set [*, key_addr, key_len, value_addr | value_len] -> [*]
word kv_set
    rec_new -rot                                 # value key_addr key_len
    2dup kv_find dup if
        nip nip
        dup sm_node_value rec_free               # the old value goes
        swap sm_node_value!
    else
        drop rec_new swap
        store @ -rot sm_set drop
    end
end

#kv_del [*, addr | len] -> [* | found]
word kv_del
    kv_find dup 0 == if ret end
    dup sm_node_key swap sm_node_value           # key value
    store @ 2 pick sm_remove 2drop
    rec_free rec_free 1
end

#kv_clear [*] -> [*]
word kv_clear
    store @ sm_first
    while dup do
        dup sm_node_key rec_free dup sm_node_value rec_free
        sm_node_next
    end drop
    store @ sm_clear drop
end

# ── Saving and loading ────────────────────────────────────────

#save [*] -> [*]
word save
    256 strbuf_new
    store @ sm_first
    while dup do
        swap over sm_node_key rec_str strbuf_append
        '=' strbuf_append_char
        over sm_node_value rec_str strbuf_append
        10 strbuf_append_char
        swap sm_node_next
    end drop
    path @ path_len @ 2 pick strbuf_str file_write
    dup 0 < if "save: cannot write the file (%d)\n" printf strbuf_free ret end
    drop strbuf_free
    store @ sm_len path @ path_len @ file_size
    "saved %d keys (%d bytes)\n" printf
end

#set_line [*, addr, len | k] -> [*]
# A KEY=VALUE line, with its '=' at k: sets the entry.
word set_line
    with a n k in
        a @ k @ a @ k @ + 1 + n @ k @ - 1 - kv_set
    end
end

#load [*] -> [*]
word load
    path @ path_len @ file_read not if
        nip "load: cannot read the file (%d)\n" printf ret
    end
    kv_clear
    2dup '\n' split_char                         # text len lines
    dup strlist_len for
        dup over strlist_len r@ - strlist_get  # a line
        2dup '=' index_of_byte dup 0 > if set_line else drop 2drop end
    end
    strlist_free str_free
    store @ sm_len "loaded %d keys\n" printf
end

# ── Commands ──────────────────────────────────────────────────

#word_at [*, addr | len] -> [*, rest_addr, rest_len, word_addr | word_len]
# Splits off the first word (up to a space) of the text.
word word_at
    ltrim 2dup 32 index_of_byte dup 0 < if
        drop 2dup + 0 2swap                      # rest is empty
    else
        with a n k in
            a @ k @ + 1 + n @ k @ - 1 - ltrim    # rest
            a @ k @                              # word
        end
    end
end

#command [*, addr | len] -> [*]
word command
    "> " write_buf 2dup puts
    word_at
    2dup "set" streq if
        2drop word_at 2swap rtrim                # key value
        2over nip 0 == if 2drop 2drop "usage: set KEY VALUE" puts ret end
        kv_set ret
    end
    2dup "get" streq if
        2drop word_at 2swap 2drop
        2dup kv_find dup if
            nip nip sm_node_value rec_str puts
        else
            drop "%s: not set\n" printf
        end
        ret
    end
    2dup "del" streq if
        2drop word_at 2swap 2drop
        2dup kv_del if 2drop else "%s: not set\n" printf end
        ret
    end
    2dup "list" streq if
        2drop 2drop
        store @ sm_first
        while dup do
            dup sm_node_key rec_str 2 pick sm_node_value rec_str
            "%-8s %s\n" printf
            sm_node_next
        end drop
        ret
    end
    2dup "count" streq if 2drop 2drop store @ sm_len puti cr ret end
    2dup "save" streq if 2drop 2drop save ret end
    2dup "load" streq if 2drop 2drop load ret end
    2dup "clear" streq if 2drop 2drop kv_clear ret end
    "unknown command: %s\n" printf 2drop
end

word main
    q( by_key ) sm_new_cmp store swap !
    16 halloc probe swap !
    active_argc 2 >= if
        1 active_arg path_len swap ! path swap !
    else
        "/tmp/l2-kvstore-" 64 strbuf_new -rot strbuf_append
        syscall.getpid strbuf_append_int strbuf_detach
        2dup mkdir 0 < if "cannot make the directory" die end
        2dup temp_dir_len swap ! temp_dir swap !
        "store.kv" path_join path_len swap ! path swap !
    end

    0 4096 br_new
    while dup br_line do
        dup 0 > if command else 2drop end
    end
    2drop br_free

    kv_clear store @ sm_free
    probe @ hfree
    temp_dir @ if
        path @ path_len @ unlink drop
        path @ path_len @ str_free
        temp_dir @ temp_dir_len @ rmdir drop
        temp_dir @ temp_dir_len @ str_free
    end
    0
end
