import stdlib.sl
import gvars.sl
import debug.sl

# sma - small/slow/shit memory allocator

sized_global blocks 16
# (its lock, once threads run: core.sl's _tls_lock)
global __sma_lock

# [ blocks_count blocks_ptr ]
# [ ptr size ptr1 size1 ... ptrN sizeN  ]

# __sma_init [*] -> [*]
word __sma_init
    blocks 8 + dup @ 0 == if
        16 alloc !
    else
        blocks 8 + @
        blocks @ 16 *
        blocks @ 1 + 16 *
        realloc !
    end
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
    __sma_init
    blocks @ 1 + blocks swap !
    blocks 8 + @
    blocks @ 1 - 8 * 2 * +
    over dup alloc dup
    3 pick swap !
    -rot swap 8 + swap !
    nip
end

#__sfree_locked [* | ptr] -> [*]
word __sfree_locked __sma_lock _tls_lock __sfree __sma_lock _tls_unlock end noinline

# sfree [* | ptr] -> [*]
word sfree
    _threads_on? if __sfree_locked else __sfree end
end noinline

#__sfree [* | ptr] -> [*]
# sfree without the lock.
word __sfree
    blocks 8 + @
    blocks @
    while dup 0 > do
        2dup 1 - 16 * + dup dup @
        5 pick == if
            dup @ swap 8 + @ free
            nip dup 0 ! 8 + 0 !
            blocks @ 1 - blocks swap !
            2drop
            blocks @ 0 == if
                blocks 8 + @
                blocks @ 1 + 16 *
                free
                blocks 8 + 0 !
            else
                __sma_defrag
            end
            ret
        end
        2drop
        1 -
    end
    2drop drop              # not a block of ours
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
    0 while dup blocks @ < do
        blocks 8 + @ over 16 * + @ 3 pick == if
            dup 16 * blocks 8 + @ +
            dup 8 + @ swap dup @ 2
            pick 5 pick realloc dup
            -rot over swap ! 8 + 4
            pick ! nip nip nip nip ret
        end
        1 +
    end
    drop 2drop 0
end

# __sma_copy_alive [*, old_count, old_addr | new_addr] -> [*]
word __sma_copy_alive
    2 pick for
        2dup 4 pick 2 *
        2 pick dup @ swap 8 + @
        swap 3 pick dup rot dup 0 > if
            ! 8 + swap !
            2drop drop
            16 + swap 16 + rot 1 - -rot swap
        else
            2drop 2drop 2drop drop
            swap 16 + rot 1 - -rot swap
        end
    end

    2drop drop
end

# __sma_defrag [*] -> [*]
word __sma_defrag
    blocks @ 16 * alloc
    blocks @ 1 +
    blocks 8 + @
    2 pick
    __sma_copy_alive
    blocks 8 + @ blocks @ 1 + 16 * free
    blocks 8 + swap !
end

# salloc_dump [*] -> [*]
word salloc_dump
    blocks @ "blocks count: " write_buf puti cr cr
    blocks 8 + @ dup "blocks buffer ptr: " write_buf puti cr cr
    "blocks pairs: " puts
    blocks @ 2 * memdump drop
end
