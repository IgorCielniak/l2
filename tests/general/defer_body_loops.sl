# break and continue of a loop that stands in a defer's body, at every way out of the scope.
import stdlib.sl
import core/control.sl
import arr.sl
import except.sl

[* | n:int] -> [*]
word show
    let n in
        defer
            10 for i in
                i 2 == if continue end
                i 5 == if break end
                i let k in k 4 == if break end k puti end
            end
            0 let c in while 1 do 1 c+! c 3 > if break end c puti end end
            0 begin 1 + dup 4 == if drop break end again
            1 6 range q in q 4 == if break end q puti end
            [ 7 8 9 ] let l in l foreach let e in e 9 == if break end e puti end end l arr_free end
            cr
        end
        5 for i in
            defer 3 for j in j 1 == if break end 45 putc end end
            i n == if break end
            i 1 == if continue end
            n 9 == if ret end
            i puti
        end
    end
end

# the same when a throw leaves the scope
[* | n:int] -> [*]
word thrown
    let n in
        defer 5 for i in i n == if break end i puti end cr end
        7 throw
    end
end

word main
    3 show
    9 show
    1 show
    try 2 thrown catch puti cr end
    0
end
