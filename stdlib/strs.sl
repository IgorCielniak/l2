# strs - a list of strings that owns them
#
#   strs_new
#   "one" strs_push_copy                  # a copy of the string
#   "a" "b" str_cat strs_push_own         # a new string: the list's from now on
#   dup strlist_foreach puts end
#   strs_free                             # the list and every string in it
#
# A string list (str.sl) only points at strings of others, so a list of strings
# that were made for it needs a loop to free them.  Here the list does that:
# strs_free, strs_reset, strs_remove_at and the strs_set words free the strings that
# go.  It is a string list with other rules for who frees: whatever reads one
# reads this (strlist_len, strlist_get, strlist_foreach, strlist_each,
# strlist_contains?, strlist_index_of, strlist_sort, join).  Adding is for the words
# here, which say what becomes of the string: _copy copies it, _own takes it
# over.
#
#   text lines strs_own                   # a list that does not need text any more
#
# With an allocator (strs_new_in: an arena's) the strings are taken from it as
# the list is; a string given to an _own word must come from it too.

import stdlib.sl
import str.sl
import dyn_arr.sl
import blk.sl

# As strs_new, the memory of the list and its copies from the allocator A
# (blk.sl; 0 is strs_new's own).
[* | A:ptr] -> [* | own sl:ptr]
word strs_new_in 16 swap da_new_in end
must-use

# An empty list of strings of its own.
[*] -> [* | own sl:ptr]
word strs_new strlist_new end
must-use

[*, sl:ptr | s:str] -> [* | copy:str]
word __strs_copy
    let sl s:str in
        sl da_allocator 0 == if s str_copy ret end
        sl da_allocator s.len 1 + a_alloc let p in
            p s memcpy 2drop  p s.len + 0 u8!
            p s.len
        end
    end
end

# Frees a string of the list's.
[*, sl:ptr | s:str] -> [*]
word __strs_drop
    let sl s:str in
        sl da_allocator if sl da_allocator s.ptr s.len 1 + a_free else s str_free end
    end
end

# Adds a copy of the string at the end (the list may move: use the one returned).
[*, own sl:ptr | s:str] -> [* | own sl:ptr]
word strs_push_copy let sl s:str in sl sl s __strs_copy strlist_push end end

# Adds the string itself, one that str_free would free: the list frees it from
# now on (the list may move: use the one returned).
[*, own sl:ptr | own s:str] -> [* | own sl:ptr]
word strs_push_own strlist_push end

# Makes a string list the owner of its strings: each is replaced by a copy.  For
# the lists whose strings lie in a text: split, lines, split_ws.
[* | sl:ptr] -> [* | sl:ptr]
word strs_own
    let sl in
        sl strlist_len for i in
            sl sl i strlist_get __strs_copy let s:str in
                sl i 2 * s.ptr da_set_at  sl i 2 * 1 + s.len da_set_at
            end
        end
        sl
    end
end

# A list with copies of the strings of a string list (of either sort).
[* | sl:ptr] -> [* | own copy:ptr]
word strs_copy
    let sl in
        strs_new sl strlist_len for i in sl i strlist_get strs_push_copy end
    end
end
must-use

# Frees the strings; the list is empty and can be used again.
[* | sl:ptr] -> [* | sl:ptr]
word strs_reset
    let sl in
        sl strlist_len for i in sl sl i strlist_get __strs_drop end
        sl da_clear
    end
end

# Frees the strings and the list.
[* | sl:ptr] -> [*]
word strs_free strs_reset strlist_free end

# Takes string i out of the list without freeing it: the caller's from now on.
# Outside the list: "", which must not be freed (its address is 0).
[*, sl:ptr | i:int] -> [*, sl:ptr | own s:str]
word strs_take_at
    let sl i in
        sl
        i sl strlist_len u< not if 0 as ptr 0 ret end
        sl i strlist_get
        sl i 2 * da_remove 2drop  sl i 2 * da_remove 2drop
    end
end

# Takes string i out of the list and frees it (nothing outside the list).
[*, sl:ptr | i:int] -> [* | sl:ptr]
word strs_remove_at
    let sl i in
        i sl strlist_len u< if sl sl i strs_take_at rot drop __strs_drop end
        sl
    end
end

ifndef L2_NO_OLD_NAMES
# strs_reset, by its older name and with the list taken.
[* | sl:ptr] -> [*]
word strs_clear strs_reset drop end

# strs_take_at, by its older name and with the list taken.
[*, sl:ptr | i:int] -> [* | own s:str]
word strs_take strs_take_at rot drop end

# strs_remove_at, by its older name and with the list taken.
[*, sl:ptr | i:int] -> [*]
word strs_remove strs_remove_at drop end
endif

# Replaces string i, which is freed, by the string itself (see strs_push_own);
# i must be in the list.
[*, sl:ptr, i:int | own s:str] -> [*]
word strs_set_own
    let sl i s:str in
        sl sl i strlist_get let old:str in
            sl i 2 * s.ptr da_set_at  sl i 2 * 1 + s.len da_set_at
            old __strs_drop
        end
    end
end

# Replaces string i, which is freed, by a copy (s may be the old one).
[*, sl:ptr, i:int | s:str] -> [*]
word strs_set_copy let sl i s:str in sl i sl s __strs_copy strs_set_own end end
