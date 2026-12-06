# intern - string interning: equal strings get the same id and address
#
#   intern_new
#   "foo" intern puti cr            # 0: ids count up from 0
#   "bar" intern puti cr            # 1
#   "foo" intern puti cr            # 0 again
#   dup 1 intern_str puts           # bar
#   "foo" intern_canon              # the table's copy of "foo": the same
#                                   # address for every equal string
#   "baz" intern_find puti cr       # -1: never interned (and not added)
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

#intern_new [*] -> [* | tbl]
# An empty table (room for 16 ids, growing as needed); free it with
# intern_free.
word intern_new
    32 halloc
    dup 16 sset_new !
    dup 8 + 16 16 * halloc !
    dup 16 + 0 !
    dup 24 + 16 !
end

#intern_free [* | tbl] -> [*]
# Frees the table and its copies.
word intern_free
    dup @ sset_free
    dup 8 + @ hfree
    hfree
end

#intern_count [* | tbl] -> [* | n]
# The number of distinct strings interned.
word intern_count 16 + @ end

#__intern_add [*, addr, len | tbl] -> [*]
# Gives the copy at addr the next id.
word __intern_add
    with a n t in
        t @ 16 + @ t @ 24 + @ == if
            t @ 24 + @ 2 * dup t @ 24 + swap !
            t @ 8 + dup @ rot 16 * hrealloc !
        end
        t @ 8 + @ t @ 16 + @ 16 * +
        dup a @ !
        8 + n @ !
        t @ 16 + dup @ 1 + !
    end
end

#intern [*, tbl, addr | len] -> [*, tbl | id]
# The id of the string, adding it when it is new.
word intern
    with t p n in
        t @ @ p @ n @ sset_insert
        if
            dup t @ 16 + @ sset_value!
            sset_slot_str t @ __intern_add
            drop t @ 16 + @ 1 -
        else
            sset_value@ nip
        end
        t @ swap
    end
end

#intern_find [*, tbl, addr | len] -> [*, tbl | id]
# The id of the string, or -1 when it was never interned.
word intern_find
    with t p n in
        t @ @ p @ n @ sset_find nip
        dup 0 == if drop -1 else sset_value@ end
        t @ swap
    end
end

#intern_str [*, tbl | id] -> [*, addr | len]
# The table's copy of the string with that id.
word intern_str
    16 * swap 8 + @ + dup @ swap 8 + @
end

#intern_canon [*, tbl, addr | len] -> [*, tbl, addr | len]
# Interns the string and leaves the table's copy of it.
word intern_canon
    intern over swap intern_str
end
