# lru - a cache with a size limit: what was not used for the longest time goes first
#
#   100 q( json_free ) lru_new let parsed:Lru(ptr) in       # at most 100 of size 1
#       parsed "a.json" "[1, 2]" json_parse 1 lru_put drop
#       parsed "a.json" lru_find if json_len puti cr else drop end    # 2
#       parsed lru_free                                     # frees what is left
#   end
#
# Keys are strings (copied), values cells.  Each value is put with its size, in whatever the limit
# counts: bytes, or 1 for each to have at most so many.  When the sizes together are above the limit,
# those go whose key was asked for (lru_find) or put the longest time ago.
#
# The cache owns its values: the quotation given to lru_new gets each one that goes, for whatever
# reason (no room, lru_remove, another value for its key, lru_free), and frees it; `q( drop )` for values
# with nothing to free.  So a value that lru_find gave is good until the next word that changes the cache.
# The quotation must not use the cache itself, and it is not freed by lru_free.
#
# One thread at a time: a cache that several use needs a lock around each word and around the
# use of what lru_find gave.

import stdlib.sl
import hma.sl
import smap.sl
import lang/quot.sl

type Lru(v) ptr

struct __LruEntry
    field key ptr               # (the bytes after the entry)
    field key_len int
    field value any
    field size int
    field newer ptr             # the one used after it, 0 for the newest
    field older ptr             # the one used before it, 0 for the oldest
end

struct __Lru
    field map ptr               # key -> entry (the keys are the entries')
    field newest ptr
    field oldest ptr
    field used int              # the sizes together
    field limit int
    field gone ptr              # the quotation that gets a value that goes
    field hits int
    field misses int
end

# The cache as the struct it is.
[* | c:ptr] -> [* | c:__Lru]
inline word __lru end

# An empty cache for values of limit together; gone gets each value that goes. Free it
# with lru_free.
[*, limit:int | gone:(v:any -> )] -> [* | own c:Lru(v)]
word lru_new
    __Lru.size halloc dup __lru let limit gone all c:__Lru in
        16 smap_new_borrowed c.map!
        0 c.newest! 0 c.oldest! 0 c.used!
        limit c.limit! gone c.gone!
        0 c.hits! 0 c.misses!
        all
    end
end
must-use

# The entry out of the order of use.
[*, c:ptr | e:ptr] -> [*]
word __lru_unlink
    let c:__Lru e:__LruEntry in
        e.newer@ let n:__LruEntry in n if e.older@ n.older! else e.older@ c.newest! end end
        e.older@ let o:__LruEntry in o if e.newer@ o.newer! else e.newer@ c.oldest! end end
    end
end

# The entry as the one used last.
[*, c:ptr | e:ptr] -> [*]
word __lru_first
    let c:__Lru e:__LruEntry in
        0 e.newer!
        c.newest@ e.older!
        c.newest@ let n:__LruEntry in n if e n.newer! else e c.oldest! end end
        e c.newest!
    end
end

# The entry with its value gone.
[*, c:ptr | e:ptr] -> [*]
word __lru_drop
    let c:__Lru e:__LruEntry in
        c e __lru_unlink
        c.map@ e.key@ e.key_len@ smap_remove 2drop
        c.used@ e.size@ - c.used!
        e.value@ let value in
            e hfree
            value c.gone@ qcall
        end
    end
end

# Puts the value for the key, as the one used last; the key's value from before goes, and so do the
# oldest ones until there is room.  A value larger than the limit is not kept: it goes at once.
[*, c:Lru(v), key:str, own value:v | size:int] -> [* | c:Lru(v)]
word lru_put
    let all key kn value size in all __lru let c:__Lru in
        size 0 max size!
        c.map@ key kn smap_find if c swap __lru_drop else drop end
        size c.limit@ > if value c.gone@ qcall all ret end
        while c.used@ size + c.limit@ > do c c.oldest@ __lru_drop end
        __LruEntry.size kn + halloc let e:__LruEntry in
            e __LruEntry.size + key kn memcpy drop e.key! kn e.key_len!
            value e.value! size e.size!
            c e __lru_first
            c.map@ e.key@ kn e smap_set drop
            c.used@ size + c.used!
        end
        all
    end end
end

# The key's value and 1, now the one used last; 0 0 when it is not there.
[*, c:Lru(v) | key:str] -> [*, value:v in c | found:bool]
word lru_find
    rot __lru let key kn c:__Lru in
        c.map@ key kn smap_find not if drop c.misses@ 1 + c.misses! 0 0 ret end
        let e:__LruEntry in
            c.hits@ 1 + c.hits!
            e.newer@ if c e __lru_unlink c e __lru_first end
            e.value@ 1
        end
    end
end

# 1 when the key is there; it does not count as used.
[*, c:Lru(v) | key:str] -> [* | bool]
word lru_contains? rot __lru let key kn c:__Lru in c.map@ key kn smap_contains? end end

# The key's value goes: 1, or 0 when it was not there.
[*, c:Lru(v) | key:str] -> [*, c:Lru(v) | bool]
word lru_remove
    2 pick __lru let key kn c:__Lru in
        c.map@ key kn smap_find if c swap __lru_drop 1 else drop 0 end
    end
end

# All values go.
[* | c:Lru(v)] -> [* | c:Lru(v)]
word lru_clear dup __lru let c:__Lru in while c.oldest@ do c c.oldest@ __lru_drop end end end

# How many values there are.
[* | c:Lru(v)] -> [* | n:int]
word lru_len __lru let c:__Lru in c.map@ smap_len end end

# The sizes of the values together.
[* | c:Lru(v)] -> [* | size:int]
word lru_used __lru let c:__Lru in c.used@ end end

# How often lru_find found the key, and how often not.
[* | c:Lru(v)] -> [*, hits:int | misses:int]
word lru_hits __lru let c:__Lru in c.hits@ c.misses@ end end

# The cache and its values.
[* | own c:Lru(any)] -> [*]
word lru_free lru_clear __lru let c:__Lru in c.map@ smap_free c hfree end end

# The next entry, the one used last first, for `c foreach let key:str value in ... end end`. The
# loop does not count as use; its body may remove the key it is at.
[*, c:Lru(v) | at:int] -> [*, key:str, value:v, at:int | more:bool] || [* | more:bool]
word _lru_next
    swap __lru let at c:__Lru in
        at 0 == if c.newest@ elif at 0 < if 0 else at end let e:__LruEntry in
            e 0 == if 0 ret end
            e.key@ e.key_len@ e.value@
            e.older@ dup 0 == if drop -1 end
            1
        end
    end
end

each-with Lru(any) by _lru_next
