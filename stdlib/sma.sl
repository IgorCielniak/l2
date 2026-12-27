import stdlib.sl
import gvars.sl
import debug.sl
ifdef __L2_CHECK_MEMORY
import memcheck.sl
endif

# sma - small/slow/shit memory allocator

# [ blocks_count blocks_ptr blocks_cap ]
# The table at blocks_ptr holds blocks_cap entries of [ ptr size ]; the first blocks_count are
# live.  It doubles when full and halves when a quarter full, so a salloc or sfree reallocates
# it only now and then.
sized_global __sma_blocks 24
# (its lock, once threads run: core.sl's _tls_lock)
global __sma_lock

# [ slots slot_count used ]
# A hash table of open addressing from a block's address to its entry's index plus 1 (0: a free
# slot, -1: one a block was freed from), so that sfree and srealloc find a block at once.  Used
# counts the slots not free; the table is made again when 3/4 of its slots are, and with each
# resizing of the entries.
sized_global __sma_hash 24

#__sma_hhome [* | ptr:ptr] -> [* | slot:int]
# The slot a block's probe starts at.
word __sma_hhome 4 shr 0x9E3779B97F4A7C15 * 32 shr __sma_hash 8 + @ 1 - band end wrapping

#__sma_hprobe [* | ptr:ptr] -> [* | slot:int]
# The slot of ptr's entry, or -1.
word __sma_hprobe
    __sma_hash 8 + @ 0 == if drop -1 ret end
    dup __sma_hhome
    with p s in
        begin
            __sma_hash @ s @ 8 * + @
            dup 0 == if drop -1 ret end
            dup 0 > if
                1 - __sma_entry @ p @ == if s @ ret end
            else
                drop
            end
            s s @ 1 + __sma_hash 8 + @ 1 - band !
        again
    end
end

#__sma_hfind [* | ptr:ptr] -> [* | index:int]
# The index of ptr's entry, or -1.
word __sma_hfind
    __sma_hprobe ?ret
    8 * __sma_hash @ + @ 1 -
end

#__sma_hput [*, ptr:ptr | index:int] -> [*]
# Records ptr's entry in the first slot of its probe that is not taken.
word __sma_hput
    let p idx in
        p __sma_hhome
        with s in
            while __sma_hash @ s @ 8 * + @ 0 > do
                s s @ 1 + __sma_hash 8 + @ 1 - band !
            end
            __sma_hash @ s @ 8 * + dup @ 0 == if __sma_hash 16 + dup @ 1 + ! end
            idx 1 + !
        end
    end
end

#__sma_hdel [* | ptr:ptr] -> [*]
# Takes ptr out of the table.
word __sma_hdel
    __sma_hprobe dup 0 < if drop ret end
    8 * __sma_hash @ + -1 !
end

#__sma_hfree [*] -> [*]
word __sma_hfree
    __sma_hash @ if __sma_hash @ __sma_hash 8 + @ 8 * free end
    0 __sma_hash! __sma_hash 8 + 0 ! __sma_hash 16 + 0 !
end

#__sma_hrebuild [*] -> [*]
# The table made again from the live entries, with 4 slots for each entry of the table.
word __sma_hrebuild
    __sma_hfree
    __sma_blocks 16 + @ 4 * 32 max
    dup 8 * alloc dup 2 pick 8 * memzero
    __sma_hash! __sma_hash 8 + swap !
    0 while dup __sma_blocks @ < do
        dup __sma_entry @ over __sma_hput
        1 +
    end drop
end

#__sma_hcheck [*] -> [*]
# Makes the table again when it is 3/4 full (a probe needs a free slot to end).
word __sma_hcheck
    __sma_hash 16 + @ 4 * __sma_hash 8 + @ 3 * > if __sma_hrebuild end
end

#__sma_entry [* | i:int] -> [* | addr:ptr]
# The address of table entry i.
word __sma_entry 16 * __sma_blocks 8 + @ + end

#__sma_resize [* | cap:int] -> [*]
# The table with cap entries (it holds the live ones, cap at least 1 and the count).
word __sma_resize
    __sma_blocks 16 + @ 0 == if
        dup 16 * alloc __sma_blocks 8 + swap !
    else
        __sma_blocks 8 + @ __sma_blocks 16 + @ 16 * 2 pick 16 * realloc __sma_blocks 8 + swap !
    end
    __sma_blocks 16 + swap !
    __sma_hrebuild
end

#__salloc_locked [* | size:int] -> [* | ptr:ptr]
word __salloc_locked __sma_lock _tls_lock __salloc __sma_lock _tls_unlock end noinline

ifndef __L2_CHECK_MEMORY
# (a test and a jump: the locked call a word of its own, so that a
# caller's code holds no copy of it)
#salloc [* | size:int] -> [* | own ptr:ptr]
word salloc
    _threads_on? if __salloc_locked else __salloc end
end noinline
must-use
endif

#__salloc [* | size:int] -> [* | ptr:ptr]
# salloc without the lock.
word __salloc
    __sma_blocks @ __sma_blocks 16 + @ >= if
        __sma_blocks 16 + @ 2 * 16 max __sma_resize
    end
    __sma_hcheck
    dup alloc
    let size p in
        __sma_blocks @ __sma_entry
        dup p !
        8 + size !
        p __sma_blocks @ __sma_hput
        1 __sma_blocks+!
        p
    end
end

#__sfree_locked [* | ptr:ptr] -> [*]
word __sfree_locked __sma_lock _tls_lock __sfree __sma_lock _tls_unlock end noinline

ifndef __L2_CHECK_MEMORY
#sfree [* | ptr:ptr] -> [*]
word sfree
    _threads_on? if __sfree_locked else __sfree end
end noinline
endif

#__sfree [* | ptr:ptr] -> [*]
# sfree without the lock.
word __sfree
    __sma_hfind
    dup 0 < if drop ret end          # not a block of ours
    let i in
        i __sma_entry dup @ __sma_hdel dup @ swap 8 + @ free
        -1 __sma_blocks+!
        # the last entry takes its place
        i __sma_blocks @ != if
            __sma_blocks @ __sma_entry @ __sma_hprobe 8 * __sma_hash @ + i 1 + !
            i __sma_entry __sma_blocks @ __sma_entry 16 memcpy 2drop
        end
        __sma_blocks @ 0 == if
            __sma_hfree
            __sma_blocks 8 + @ __sma_blocks 16 + @ 16 * free
            __sma_blocks 8 + 0 !
            __sma_blocks 16 + 0 !
        elif __sma_blocks @ 4 * __sma_blocks 16 + @ <= __sma_blocks 16 + @ 32 > and if
            __sma_blocks 16 + @ 2 / __sma_resize
        end
    end
end

ifndef __L2_CHECK_MEMORY
# 0 when ptr is not a block of ours.
#srealloc [*, own ptr:ptr | new_size:int] -> [* | own new_ptr:ptr]
word srealloc
    _threads_on? if __srealloc_locked else __srealloc end
end noinline
must-use
endif

#__srealloc_locked [*, ptr:ptr | new_size:int] -> [* | new_ptr:ptr]
word __srealloc_locked __sma_lock _tls_lock __srealloc __sma_lock _tls_unlock end noinline

#__srealloc [*, ptr:ptr | new_size:int] -> [* | new_ptr:ptr]
# srealloc without the lock.
word __srealloc
    swap __sma_hfind
    dup 0 < if 2drop 0 ret end
    __sma_hcheck
    let new idx in
        idx __sma_entry
        let e in
            e @ __sma_hdel
            e @ e 8 + @ new realloc
            e over !
            new e 8 + swap !
            dup idx __sma_hput
        end
    end
end

ifdef __L2_CHECK_MEMORY
# (--check-memory: the blocks are memcheck.sl's, their raw blocks these;
# at compile time, where memcheck.sl is off, they are the plain ones)

#_mc_sma_get [* | rawsize:int] -> [* | raw:ptr]
word _mc_sma_get _threads_on? if __salloc_locked else __salloc end end

#_mc_sma_put [*, raw:ptr | rawsize:int] -> [*]
word _mc_sma_put drop _threads_on? if __sfree_locked else __sfree end end

#salloc [* | size:int] -> [* | own ptr:ptr]
word salloc
    _mc_on? not if _mc_sma_get ret end
    dup 2 &_mc_sma_get &_mc_sma_put "salloc" _mc_alloc
    dup 0 == if drop "salloc" _oom_die 0 ret end
    nip
end noinline
must-use

#sfree [* | ptr:ptr] -> [*]
word sfree _mc_on? not if 0 _mc_sma_put ret end 2 "sfree" _mc_free drop end noinline

# 0 when ptr is not a block of ours.
#srealloc [*, own ptr:ptr | new_size:int] -> [* | own new_ptr:ptr]
word srealloc
    _mc_on? not if _threads_on? if __srealloc_locked else __srealloc end ret end
    over 0 == if 2drop 0 ret end
    2 &_mc_sma_get &_mc_sma_put "srealloc" _mc_realloc drop
end noinline
must-use
endif

#salloc_dump [*] -> [*]
word salloc_dump
    __sma_blocks @ "blocks count: " write_buf puti cr cr
    __sma_blocks 8 + @ dup "blocks buffer ptr: " write_buf puti cr cr
    "blocks pairs: " puts
    __sma_blocks @ 2 * memdump drop
end
