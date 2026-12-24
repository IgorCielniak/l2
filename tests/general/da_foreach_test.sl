import stdlib.sl
import dyn_arr.sl
import str.sl

word main
    4 da_new 10 da_push 20 da_push 30 da_push
    with a in
        a @ da_foreach 1 + puti space end cr
        a @ da_foreach i in i puti 58 putc puti space end cr
        7 a @ da_foreach + end puti cr
        # break, continue and ret as in a with block
        a @ da_foreach dup 20 == if drop continue end dup 30 == if drop break end puti space end cr
        # the body may push: the length is read at each turn
        0 a @ da_foreach swap 1 + swap dup 30 == if drop 99 a @ swap da_push drop else drop end end puti cr
        a @ da_len puti cr
        # nested loops
        a @ da_foreach drop a @ da_foreach i in drop i puti end 32 putc end cr
        # an empty array
        4 da_new
        with e in
            0 e @ da_foreach drop 1 + end puti cr
            e @ da_foreach i in drop 1 + end drop cr
            e @ da_free
        end
        # r@ of a for around the loop
        2 for a @ da_foreach drop end r@ puti space end cr
        a @ da_free
    end
    strlist_new "ab" strlist_push "cde" strlist_push "" strlist_push
    with sl in
        sl @ strlist_foreach 2dup write_buf 58 putc puti cr end
        sl @ strlist_foreach i in 2dup write_buf 61 putc i puti 32 putc 2drop end cr
        0 sl @ strlist_foreach 2drop 1 + end puti cr
        sl @ strlist_free
    end
    0
end
