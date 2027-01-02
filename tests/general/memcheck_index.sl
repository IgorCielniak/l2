# --check-memory: an index outside of a list is told, with the word that used it; the
# program goes on, and its exit status is 1
import stdlib.sl
import dyn_arr.sl
import str.sl
import deque.sl

[* | xs:List(int)] -> [*]
word past let xs in xs 7 da_get drop xs -1 da_get drop xs 0 da_get puti cr end end noinline

[*] -> [* | int]
word main
    4 da_new 1 da_push let xs in
        xs past
        xs 1 5 da_set_at
        xs da_free
    end
    strlist_new "one" strlist_push let sl in
        sl 0 strlist_get puts
        sl 1 strlist_get 2drop
        sl strlist_free
    end
    [ 1 2 3 ] let a in
        a 2 arr_get puti cr
        a 3 arr_get drop
        a -1 3 arr_set_at
        a arr_free
    end
    4 dq_new 7 dq_push_back let q in
        q dq_front puti cr
        q dq_pop_front 2drop
        q dq_back drop
        q 0 dq_get drop
        q dq_free
    end
    0
end
