# dyn_arr.sl: da_slice (clamped), da_map, da_filter and da_get_or.
import stdlib.sl
import dyn_arr.sl
import lambda.sl

#show [* | arr] -> [*]
# The length, then the elements; the array is freed.
word show
    dup da_len puti ':' putc
    dup da_len upto space over swap da_get puti end
    cr da_free
end

#odd? [* | n] -> [* | flag]
word odd? 2 % 0 != end

#square [* | n] -> [* | n]
word square dup * end

word main
    5 da_new 10 da_push 20 da_push 30 da_push 40 da_push 50 da_push
    with a in
        a @ 1 3 da_slice show            # 2: 20 30
        a @ 0 5 da_slice show            # all
        a @ -4 2 da_slice show           # from clamped to 0
        a @ 3 99 da_slice show           # to clamped to the length
        a @ 4 2 da_slice show            # to before from: empty
        a @ 5 5 da_slice show            # empty at the end
        a @ da_len puti cr               # a is unchanged: 5

        a @ &square da_map show
        a @ 3 0 da_set                   # 3 20 30 40 50
        a @ &odd? da_filter show         # 3
        a @ lambda( 25 > ) da_filter show
        a @ lambda( drop 0 ) da_filter show
        0 da_new dup &square da_map show da_free

        # da_map keeps the caller's stack below the element
        7 a @ lambda( over + ) da_map show puti cr

        a @ 0 -1 da_get_or puti cr       # 3
        a @ 4 -1 da_get_or puti cr       # 50
        a @ 5 -1 da_get_or puti cr       # -1
        a @ -1 -1 da_get_or puti cr      # -1
        a @ da_free
    end
    0
end
