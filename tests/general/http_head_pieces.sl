# client.sl: a request that comes in pieces of any size has its blank line when it is there
import stdlib.sl
import str.sl
import rand.sl
import fmt.sl
import web/client.sl

global wrong

# A text of \r, \n and x, put into req a few bytes at a time and looked at after each.
[*, req:ptr | rng:ptr] -> [*]
word one
    64 alloc let req rng s in
        64 for i in s i + rng 5 rng_below let k in k 2 < if 13 elif k 4 < if 10 else 'x' end end u8! end
        req http_request_reset 0 let at in
            while at 64 < do
                rng 5 rng_below 1 + 64 at - min let n in
                    req http_room drop s at + n memmove
                    req n http_add_read at n + at!
                end
                req http_headers_done? s at "\r\n\r\n" index_of 0 >= != if wrong 1 +! end
            end
        end
        s 64 free
    end
end

word main
    RNG_SIZE alloc 7 1 pcg32_init 100 http_request_new let rng req in
        20000 for req rng one end
        # (a request that is full, and one begun anew)
        req http_request_reset
        100 for req http_room drop 'x' u8! req 1 http_add_read wrong req http_headers_done? +! end
        wrong req http_wants_more? +!
        req http_request_reset wrong req http_wants_more? not +!
        req http_request_free rng RNG_SIZE free
    end
    wrong @ "wrong: %d\n" printf
    0
end
