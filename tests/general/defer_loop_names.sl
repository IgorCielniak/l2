# A defer's code sees the names of its own place where it runs, also inside a
# for loop with an index of the same name; and foreach knows its list's type in
# code that is never reached.
import stdlib.sl
import arr.sl
import dyn_arr.sl

[*] -> [*]
word say-space 32 putc end

[* | n:int] -> [* | r:int]
word by-ret let b in defer b puti say-space end 3 for b in b 1 == if b ret end end 9 end end

[* | n:int] -> [* | r:int]
word by-address let b in defer &b @ puti say-space end 3 for b in b 2 == if b ret end end 9 end end

# (the loop's own index, from a defer in it, with a loop in the defer)
[*] -> [* | r:int]
word in-loop 3 for i in defer i puti 2 for i in i puti end say-space end 4 for i in i 1 == if break end end end 5 end

[*] -> [*]
word after-break
    [ 7 8 ] let L in
        L foreach let x in
            defer [ 1 2 ] let M in M foreach puti end M arr_free end end
            x puti break
        end end
        L arr_free
    end
end

# (an `as` after a defer says nothing of the defer's own code; it did when just as many
# words were between them as here)
type Num int
[* | n:int] -> [*]
word after-as let a in defer [ 1 2 ] let L in L foreach puti end L foreach puti end L arr_free end end 0 drop 0 drop 0 drop 0 drop 0 drop 0 drop 0 drop 1 2 2drop &a @ as Num drop end end

[* | xs:List(int)] -> [*]
word after-ret let xs:List(int) in xs da_len 1 > if ret xs foreach puti end end xs foreach puti end end end

word main
    70 by-ret puti cr
    80 by-address puti cr
    in-loop puti cr
    after-break cr
    5 after-as cr
    4 da_new 6 da_push dup after-ret cr
    7 da_push dup after-ret da_free
    0
end
