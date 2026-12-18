# foreach and foreachwith keep their state in a with frame: `continue` goes
# on with the next element, `break` leaves the loop, `ret` returns with
# nothing to drop (the return stack checked), and the body sees the
# caller's stack under the element.
import stdlib.sl
import arr.sl

#find3 [*] -> [* | x]
word find3
    [ 1 2 3 4 ] dup foreach 3 == if arr_free 3 ret end end arr_free -1
end

#sum [*] -> [* | n]
word sum
    [ 1 2 3 ] dup 0 swap foreach + end swap arr_free
end

word main
    [ 1 2 3 4 ] dup foreach dup 2 == if drop continue end puti space end cr arr_free
    [ 5 6 7 ] dup foreach dup 6 == if drop break end puti space end cr arr_free
    [ [ 1 2 ] [ 3 4 5 ] ] dup foreach dup foreach puti space end arr_free end cr arr_free
    [ 10 20 30 ] dup foreachwith x x @ 20 == if continue end x @ puti space end cr arr_free
    [ ] dup foreach puti end arr_free
    find3 puti space sum puti cr
    0
end
