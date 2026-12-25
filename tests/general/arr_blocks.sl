import stdlib.sl
import gvars.sl
import arr.sl
import dyn_arr.sl
import pq.sl
import math.sl

# Searches, reversals and sorts by a comparator of arrays of many lengths,
# and a priority queue, against plain ones.

global seed
global bad
global A          # 400 cells
global B
global slots      # a queue's entries as plain records: priority, number, value

#rnd [* | n:int] -> [* | x:int]
word rnd
    seed @ 6364136223846793005 * 1442695040888963407 + dup seed!
    33 shr swap %
end
wrapping

#fail [*, n:int, name:ptr | len:int] -> [*]
word fail
    bad @ 9 < if write_buf " " write_buf puti cr else 2drop drop end
    bad 1 +!
end

#searches [* | n:int] -> [*]
# Cells that share a half with the one looked for are not it.
word searches
    let n in
        n upto A @ over cells + 3 rnd 32 shl 3 rnd bor ! drop end
        3 upto let hi in 3 upto let lo in
            hi 32 shl lo bor let x in
                -1 n upto let i in dup 0 < A @ i cell@ x == and if drop i end end end
                A @ n x _index_of_cell != if n "_index_of_cell" fail end
            end
        end end end end
        n upto let i in B @ i A @ i cell@ cell! end end
        A @ n _reverse_cells
        n upto let i in A @ i cell@ B @ n 1 - i - cell@ != if n "_reverse_cells" fail end end end
    end
end

#by-key [*, a:int | b:int] -> [* | order:int]
# The order by all but the last 12 bits.
word by-key 12 shr swap 12 shr swap - end

#in-order [*, addr:ptr, n:int, name:ptr | len:int] -> [*]
# Sorted by the key, those of one key by their number (the last 12 bits):
# the cells ascending then.
word in-order
    let a n name:str in
        n 1 - 0 max upto let i in
            a i cell@ a i 1 + cell@ >= if n name fail end
        end end
    end
end

#sorts [*, n:int | keys:int] -> [*]
word sorts
    let n keys in
        # random keys, ascending ones, descending ones, two runs
        4 upto let way in
            0
            n upto let i in
                way match
                    [0] => keys rnd
                    [1] => i keys * n 1 max /
                    [2] => n i - keys * n 1 max /
                    [_] => i 2 * n % keys * n 1 max /
                end
                dup 12 shl i bor A @ i cells + swap !
                +
            end end
            A @ n q( by-key ) sort_by
            A @ n "sort_by" in-order
            n upto A @ swap cell@ 12 shr - end
            if n "sort_by's cells" fail end
        end end
    end
end

#first-of [* | n:int] -> [* | rec:ptr]
# The record of the n that comes out first.
word first-of
    let n in
        slots @
        n upto slots @ swap 24 * + let r in
            r @ over @ < if drop r elif r @ over @ == r 8 + @ 2 pick 8 + @ < and if drop r end
        end end
    end
end

#queue [* | steps:int] -> [*]
# Pushes and pops of a queue, each pop the first of the plain records.
word queue
    pq_new 0 0
    with q n number in
        for
            n @ 0 == n @ 300 < 9 rnd 4 > and or if
                12 rnd 6 - let p in
                    q q @ p number @ 7 * pq_push !
                    slots @ n @ 24 * + dup p ! dup 8 + number @ ! 16 + number @ 7 * !
                end
                n 1 +! number 1 +!
            else
                n @ first-of let r in
                    q @ pq_pop let p v in
                        drop
                        p r @ != v r 16 + @ != or if n @ "pq_pop" fail end
                    end
                    n -1 +!
                    r slots @ n @ 24 * + 24 memcpy 2drop
                end
            end
            q @ pq_len n @ != if n @ "pq_len" fail end
        end
        q @ pq_free
    end
end

word main
    400 cells alloc A! 400 cells alloc B! 301 24 * alloc slots!
    5 seed!
    40 upto 4 for dup searches end drop end
    [ 0 1 2 3 15 16 17 31 32 33 47 48 49 64 65 100 127 128 129 255 256 257 300 400 ]
    dup foreach let n in n 1 sorts n 5 sorts n 1000 sorts end end
    arr_free
    [ 7 8 9 8 7 ] let l in
        l 8 arr_find puti l 7 arr_find puti l 1 arr_find puti
        l 9 arr_contains? puti l 6 arr_contains? puti cr
        l arr_free
    end
    3000 queue
    # the queue's own order (pq_each's), after pushes and a pop
    pq_new 12 upto dup 5 * 7 % swap pq_push end pq_pop 2drop
    dup q( let p v in p puti ":" write_buf v puti " " write_buf end ) pq_each cr
    pq_free
    bad @ 0 == if "ok" puts end
    A @ 400 cells free B @ 400 cells free slots @ 301 24 * free
    0
end
