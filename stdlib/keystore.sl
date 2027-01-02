# keystore - where smap.sl and set.sl keep the copies of their keys
#
# A copy is NUL-terminated and stays where it is until it is dropped.  The copies of up
# to 247 bytes are cut from a few chunks (hma.sl), all freed at once with the table; the
# place of a dropped one is taken by the next of about its length.  A longer one is a
# block of its own, which the table frees.
#
# A store (40 bytes in the table's own record; all 0: an empty one):
#   [ks +  0]  the newest chunk (its first cell: the one before)
#   [ks +  8]  the next free byte in it
#   [ks + 16]  its end
#   [ks + 24]  0, or the dropped places by their size: 31 cells, for 8, 16, ... 248
#              bytes, each the first of a list linked through its places' first cells
#   [ks + 32]  how many copies have a block of their own

import stdlib.sl
import hma.sl

const _KS_SIZE 40

# The bytes a copy of a string of len takes: its NUL too, a multiple of 8.
[* | len:int] -> [* | size:int]
inline word __ks_room 8 + -8 band end

# A chunk with room for a copy of size bytes: half as large again as the last one, 64 KiB at
# most; the first one is small, as many tables have few keys.
[*, ks:ptr | size:int] -> [*]
word __ks_grow
    8 + let ks size in
        ks @ dup if ks 16 + @ swap - dup 1 shr + 15 + -16 band 65536 min else drop 64 end size max size!
        size halloc let chunk in
            chunk ks @ !
            ks chunk !
            ks 8 + chunk 8 + !
            ks 16 + chunk size + !
        end
    end
end noinline

# A copy of the string.
[*, ks:ptr, addr:ptr | len:int] -> [* | copy:ptr]
word _ks_add
    dup __ks_room 0
    let ks a n size to in
        size 248 > if
            size halloc to!
            ks 32 + 1 +!
        else
            ks 24 + @ dup if
                size + 8 - dup @ to!
                to if to @ ! else drop end
            else
                drop
            end
            to not if
                ks 8 + @ size + ks 16 + @ u> if ks size __ks_grow end
                ks 8 + @ to!
                ks 8 + size +!
            end
        end
        to a n memcpy + 0 u8!
        to
    end
end

# Lets go of the copy of a string of len.
[*, ks:ptr, copy:ptr | len:int] -> [*]
word _ks_drop
    __ks_room
    let ks p size in
        size 248 > if
            p hfree
            ks 32 + -1 +!
        else
            ks 24 + @ 0 == if 248 halloc dup 248 memzero ks 24 + swap ! end
            ks 24 + @ size + 8 - let list in
                p list @ !
                list p !
            end
        end
    end
end

# 1 when the copy of a string of len has a block of its own.
[* | len:int] -> [* | bool]
inline word _ks_own_block? 247 > end

# Frees every copy but those with a block of their own; the store is empty then.
[* | ks:ptr] -> [*]
word _ks_free
    dup @
    while dup do dup @ swap hfree end
    drop
    dup 24 + @ dup if hfree else drop end
    _KS_SIZE memzero
end
