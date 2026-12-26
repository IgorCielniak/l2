# Uses of the three stacks: cells left under a call, locals, with frames,
# loops, defers, lists, a sort, an error thrown and caught, a string built.
# How deep it takes them is known without running it (stackdepth.sl), and
# tools/l2tests/test_max_stack.sl compares that with what a run takes.
import stdlib.sl
import arr.sl
import dyn_arr.sl
import strbuf.sl
import hma.sl
import except.sl

word six 1 2 3 4 5 6 end

#frames [* | n] -> [* | sum]
word frames
    let n in
        0 n for k in
            n k + 3 * k 2 + let a b in
                a b with p q in p p @ q @ + ! p @ q @ + end +
            end
        end
    end
end

#cleaned [* | n] -> [* | m]
word cleaned
    defer "cleaned" puts end
    let n in
        n 3 > if n 2 * ret end
        n 1 +
    end
end

word risky dup 4 > if drop 7 throw end 10 * end

word caught
    let n in
        try n risky puti cr catch "caught " write_buf puti cr end
    end
end

word in_order
    [5 3 9 1 7 2] dup dup @ swap 8 + let l n a in
        a n sort
        0 while dup n < do dup 8 * a + @ puti 1 + end drop cr
        l arr_free
    end
end

word text
    16 strbuf_new 40 for i in i strbuf_append_int ',' strbuf_append_char end
    dup strbuf_len puti cr strbuf_free
end

word main
    six + + + + + puti cr
    5 frames puti cr
    2 cleaned puti cr 9 cleaned puti cr
    3 caught 8 caught
    in_order text
    0
end
