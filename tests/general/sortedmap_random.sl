# A sorted map against itself: random sets, removals and searches in maps that grow and shrink, of numbers and
# of boxed keys in an order of their own (each freed once it is removed), and foreach in order; the results as a hash.
import stdlib.sl
import sortedmap.sl
import rand.sl
import lang/gvars.sl
import lang/short_circuit.sl
global R
global H
global FAIL
[* | x:any] -> [*]
word mix as int H @ bxor 1099511628211 * dup 29 shr bxor H! end
wrapping
# -- a linked list of boxed keys: a comparator over pointers, whose keys are freed when removed
[*, a:any | b:any] -> [* | n:int]
word boxcmp @ swap @ swap 2dup < if 2drop 1 else > neg end end
[* | n:ptr] -> [*]
word mixnode dup if dup sm_node_key mix sm_node_value mix else mix end end
[* | n:ptr] -> [*]
word mixbox dup if dup sm_node_key @ mix sm_node_value mix else mix end end
[*, sm:SortedMap(int), box:bool | k:int] -> [* | k:any]
word key let sm box k in box if 8 halloc dup k ! else k end end end
[*, sm:SortedMap(int), range:int | box:bool] -> [*]
word walk
    let sm range box in
        0 sm foreach let k v in box if k as ptr @ else k end mix v mix 1 + end end mix
        sm sm_len mix
        sm sm_first box if mixbox else mixnode end sm sm_last box if mixbox else mixnode end
    end
end
[*, rounds:int, range:int, grow:int | box:bool] -> [*]
word run
    let rounds range grow box in
        box if q( boxcmp ) sm_new_cmp else sm_new end as SortedMap(int) let sm in
            rounds for t in
                R @ range rng_below range 2 / - let k in
                    8 halloc let b in
                        b k !
                        box if b else k end let x in
                            R @ 100 rng_below let what in
                                # (grows for a while, then shrinks, and so on)
                                t grow / 1 band if 30 else 60 end let more in
                                    what more < if
                                        sm x sm_find nip if sm x t sm_set drop b hfree else sm x t sm_set drop box not if b hfree end end
                                    elif what 90 < if
                                        sm x sm_lower let n in
                                            n and-if sm x sm_contains? end if n sm_node_key else 0 end let old in
                                                sm x sm_remove mix drop
                                                # (the key gone: nothing may look at it again)
                                                box old and if old 0x7777 ! old hfree end
                                            end
                                        end
                                        b hfree
                                    else
                                        sm x sm_find mix mix
                                        sm x sm_lower box if mixbox else mixnode end
                                        sm x sm_upper box if mixbox else mixnode end
                                        sm x sm_floor box if mixbox else mixnode end
                                        b hfree
                                    end
                                end
                            end
                        end
                    end
                end
                t 1 + grow 2 / 1000 max % 0 == if sm range box walk end
            end
            sm range box walk
            # every other one out, in the loop
            0 sm foreach let k v in
                1 + dup 1 band if sm k sm_remove 2drop box if k as ptr 0x7777 ! k as ptr hfree end end
            end end drop
            sm range box walk
            box if sm foreach drop as ptr hfree end end
            sm sm_clear drop
            sm range box walk
            box not if sm 5 50 sm_set 3 30 sm_set 4 40 sm_set drop sm range box walk end
            sm sm_free
        end
        H @ putu cr
    end
end
word main
    RNG_SIZE alloc 5 xs64_init R!
    300 20 40 0 run 300 20 40 1 run
    6000 300 2000 0 run 6000 300 2000 1 run
    12000 20000 5000 0 run 12000 20000 5000 1 run
    # ascending and descending
    sm_new as SortedMap(int) let sm in
        5000 for i in sm i i 2 * sm_set drop sm -5 i - i sm_set drop end
        sm 1 0 walk
        3000 for i in sm i 7919 * 5000 % sm_remove mix drop end
        sm 1 0 walk H @ putu cr
        sm sm_free
    end
    halloc_count puti cr
    R @ RNG_SIZE free
    0
end
wrapping
