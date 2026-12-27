# intern - string interning: equal strings get the same id and address
#
#   intern_new
#   "foo" intern puti cr            # 0: ids count up from 0
#   "bar" intern puti cr            # 1
#   "foo" intern puti cr            # 0 again
#   dup 1 intern_str puts           # bar
#   "foo" intern_canon              # the table's copy of "foo": the same
#                                   # address for every equal string
#   dup "baz" intern_id puti cr     # -1: never interned (and not added)
#   intern_free
#
# Interned strings compare by id (or by address) instead of by bytes.  The
# table keeps one NUL-terminated copy of each string; the copies stay
# where they are until intern_free, so their addresses can be kept.
#
# Layout (32 bytes, hma.sl):
#   [tbl + 0]   string set (set.sl) of the copies, each slot's value its id
#   [tbl + 8]   id table: for each id, its copy's address and length
#   [tbl + 16]  number of ids
#   [tbl + 24]  id table capacity (entries)

import stdlib.sl
import hma.sl
import set.sl

#intern_new [*] -> [* | own tbl:ptr]
# An empty table (room for 16 ids, growing as needed); free it with
# intern_free.
word intern_new
    32 halloc
    dup 16 sset_new !
    dup 8 + 16 16 * halloc !
    dup 16 + 0 !
    dup 24 + 16 !
end
must-use

#intern_free [* | tbl:ptr] -> [*]
# Frees the table and its copies.
word intern_free
    dup @ sset_free
    dup 8 + @ hfree
    hfree
end

#intern_len [* | tbl:ptr] -> [* | n:int]
# The number of distinct strings interned.
word intern_len 16 + @ end

#__intern_add [*, addr:ptr, len:int | tbl:ptr] -> [*]
# Gives the copy at addr the next id.
word __intern_add
    let a n t in
        t 16 + @ t 24 + @ == if
            t 24 + @ 2 * dup t 24 + swap !
            t 8 + dup @ rot 16 * hrealloc !
        end
        t 8 + @ t 16 + @ 16 * +
        dup a !
        8 + n !
        t 16 + dup @ 1 + !
    end
end

#intern [*, tbl:ptr, addr:ptr | len:int] -> [*, tbl:ptr | id:int]
# The id of the string, adding it when it is new.
word intern
    let t p n in
        t @ p n sset_insert
        if
            dup t 16 + @ sset_value!
            sset_slot_str t __intern_add
            drop t 16 + @ 1 -
        else
            sset_value nip
        end
        t swap
    end
end

#intern_id [*, tbl:ptr, addr:ptr | len:int] -> [* | id:int]
# The id of the string, or -1 when it was never interned.
word intern_id
    let t p n in
        t @ p n sset_slot
        dup 0 == if drop -1 else sset_value end
    end
end

ifndef L2_NO_OLD_NAMES
#intern_find [*, tbl:ptr, addr:ptr | len:int] -> [*, tbl:ptr | id:int]
# intern_id, by its older name and with the table left under its result.
word intern_find 2 pick -rot intern_id end
endif

#intern_str [*, tbl:ptr | id:int] -> [*, addr:ptr | len:int]
# The table's copy of the string with that id.
word intern_str
    16 * swap 8 + @ + dup @ swap 8 + @
end

#intern_canon [*, tbl:ptr, addr:ptr | len:int] -> [*, tbl:ptr, addr:ptr | len:int]
# Interns the string and leaves the table's copy of it.
word intern_canon
    intern over swap intern_str
end
