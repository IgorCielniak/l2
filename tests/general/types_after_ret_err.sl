# The types of what is on the stack and in names are known after a `?ret`, as after a `ret`:
# a foreach over a list named before it, and `+` of two floats.
import stdlib.sl
import float.sl
import dyn_arr.sl
import except.sl

[* | err:Err] -> [*, sum:int | err:Err]
word total
    let err in
        4 da_new 3 da_push 4 da_push let xs:List(int) in
            defer xs da_free end
            0 let sum in
                err ?ret
                xs foreach let x in x sum+! end end
                sum
            end
        end
    end
    0
end

[* | err:Err] -> [*, twice:float | err:Err]
word twice
    let err in 1.5 let x in err ?ret x x + end end
    0
end

word main
    0 as Err total ?fail "no" puti cr
    -2 as Err total as int puti cr puti cr
    0 as Err twice ?fail "no" fputln
    0
end
