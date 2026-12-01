import stdlib.sl
import pool.sl

# The fixed-size object pool: sizes rounded to 8, released objects handed
# out again first (last released, first reused), objects that keep their
# contents, growth into new chunks, and pool_free unmapping all of it.

#sp [*] -> [*]
word sp 32 putc end

word main
    20 pool_new
    dup pool_object_size puti sp                # 24
    dup pool_count puti cr                      # 0
    dup pool_alloc over pool_alloc 2 pick pool_alloc
    with p a b c in
        b @ a @ - puti sp c @ b @ - puti sp     # 24 24
        p @ pool_count puti cr                  # 3
        p @ b @ pool_release
        p @ a @ pool_release
        p @ pool_count puti sp                  # 1
        p @ pool_alloc a @ == puti sp           # 1: the last released comes back first
        p @ pool_alloc b @ == puti sp           # 1
        p @ pool_alloc c @ 24 + == puti cr      # 1: then a new one
        p @
    end
    # 1000 objects of 3 cells, each holding its number
    8000 alloc with p objs in
        0 while dup 1000 < do
            p @ pool_alloc
            dup 2 pick !  dup 8 + 2 pick 2 * !  dup 16 + 2 pick 3 * !
            objs @ 2 pick 8 * + swap !
            1 +
        end drop
        p @ pool_count puti sp                  # 1004
        0 0 while dup 1000 < do
            objs @ over 8 * + @ dup @ swap dup 8 + @ swap 16 + @ + + rot + swap 1 +
        end drop puti cr                        # 6 * 499500 = 2997000
        # release the odd ones, allocate 500 again: no new chunk needed
        0 while dup 1000 < do p @ objs @ 2 pick 8 * + @ pool_release 2 + end drop
        p @ pool_count puti sp                  # 504
        0 while dup 500 < do p @ pool_alloc drop 1 + end drop
        p @ pool_count puti cr                  # 1004
        objs @ 8000 free
        p @ pool_free
    end
    # objects of one cell
    1 pool_new
    dup pool_object_size puti sp                # 8
    dup pool_alloc over pool_alloc swap - puti cr   # 8
    pool_free
    0
end
