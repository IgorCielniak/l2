import stdlib.sl
import gvars.sl
import debug.sl

# sma - small/slow/shit memory allocator

# [ blocks_count blocks_ptr blocks_cap ]
# The table at blocks_ptr holds blocks_cap entries of [ ptr size ]; the first blocks_count are
# live.  It doubles when full and halves when a quarter full, so a salloc or sfree reallocates
# it only now and then.
sized_global blocks 24
# (its lock, once threads run: core.sl's _tls_lock)
global __sma_lock

#__sma_entry [* | i] -> [* | addr]
# The address of table entry i.
word __sma_entry 16 * blocks 8 + @ + end

#__sma_resize [* | cap] -> [*]
# The table with cap entries (it holds the live ones, cap at least 1 and the count).
word __sma_resize
    blocks 16 + @ 0 == if
        dup 16 * alloc blocks 8 + swap !
    else
        blocks 8 + @ blocks 16 + @ 16 * 3 pick 16 * realloc blocks 8 + swap !
    end
    blocks 16 + swap !
end

#__salloc_locked [* | size] -> [* | ptr]
word __salloc_locked __sma_lock _tls_lock __salloc __sma_lock _tls_unlock end noinline

# salloc [* | size] -> [* | ptr]
# (a test and a jump: the locked call a word of its own, so that a
# caller's code holds no copy of it)
word salloc
    _threads_on? if __salloc_locked else __salloc end
end noinline

#__salloc [* | size] -> [* | ptr]
# salloc without the lock.
word __salloc
    blocks @ blocks 16 + @ >= if
        blocks 16 + @ 2 * 16 max __sma_resize
    end
    dup alloc
    with size p in
        blocks @ __sma_entry
        dup p @ !
        8 + size @ !
        blocks @ 1 + blocks swap !
        p @
    end
end

#__sfree_locked [* | ptr] -> [*]
word __sfree_locked __sma_lock _tls_lock __sfree __sma_lock _tls_unlock end noinline

# sfree [* | ptr] -> [*]
word sfree
    _threads_on? if __sfree_locked else __sfree end
end noinline

#__sma_find [* | ptr] -> [* | index]
# The index of ptr's entry, or -1.
word __sma_find
    blocks @
    while dup 0 > do
        1 -
        dup __sma_entry @ 2 pick == if nip ret end
    end
    2drop -1
end

#__sfree [* | ptr] -> [*]
# sfree without the lock.
word __sfree
    __sma_find
    dup 0 < if drop ret end          # not a block of ours
    with i in
        i @ __sma_entry dup @ swap 8 + @ free
        blocks @ 1 - blocks swap !
        # the last entry takes its place
        blocks @ __sma_entry i @ __sma_entry 16 memcpy 2drop
        blocks @ 0 == if
            blocks 8 + @ blocks 16 + @ 16 * free
            blocks 8 + 0 !
            blocks 16 + 0 !
        elif blocks @ 4 * blocks 16 + @ <= blocks 16 + @ 32 > and if
            blocks 16 + @ 2 / __sma_resize
        end
    end
end

# srealloc [*, ptr | new_size] -> [* | new_ptr]
# 0 when ptr is not a block of ours.
word srealloc
    _threads_on? if __srealloc_locked else __srealloc end
end noinline

#__srealloc_locked [*, ptr | new_size] -> [* | new_ptr]
word __srealloc_locked __sma_lock _tls_lock __srealloc __sma_lock _tls_unlock end noinline

#__srealloc [*, ptr | new_size] -> [* | new_ptr]
# srealloc without the lock.
word __srealloc
    swap __sma_find
    dup 0 < if 2drop 0 ret end
    __sma_entry
    with new e in
        e @ @ e @ 8 + @ new @ realloc
        e @ over !
        new @ e @ 8 + swap !
    end
end

# salloc_dump [*] -> [*]
word salloc_dump
    blocks @ "blocks count: " write_buf puti cr cr
    blocks 8 + @ dup "blocks buffer ptr: " write_buf puti cr cr
    "blocks pairs: " puts
    blocks @ 2 * memdump drop
end
