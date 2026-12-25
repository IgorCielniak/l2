# defer and arena-scope in the loops the stdlib makes of its macros and
# immediate words, and in a scope a macro of the program's opens: the defers
# run at the end of each run of the body, at break, continue and ret, and
# when a throw leaves it.
import stdlib.sl
import arr.sl
import dyn_arr.sl
import except.sl
import arena.sl
import gen.sl

macro thrice () `3 for` emit ;
macro five () `5 let v in` emit ;
macro told (n body) `$n let told in defer told puti end $body end` emit ;

#two [*] -> [*]
word two 1 gen_yield 2 gen_yield end

#leaves [* | n] -> [* | r]
# A ret out of an upto in a range.
word leaves
    let n in
        2 4 range i in
            defer "i" write_buf i puti end
            3 upto j in
                j n == if defer "last" write_buf end end
                defer "j" write_buf j puti end
                j n == if i j + ret end
            end
        end
        -1
    end
end

#clears [*] -> [*]
# The defer's arena-scope read again at the ret, in the range's own macro.
word clears
    told 0 `
        defer arena-scope arena_current 0 != puti end end
        2 9 range i in i puti i 3 == if ret end end
    `
end

word main
    3 upto i in defer i puti end i 1 == if continue end "-" write_buf end cr
    { 4 5 6 } foreach defer "," write_buf end dup 5 == if drop break end puti end cr
    2 da_new 7 da_push 8 da_push
    dup da_foreach let x in defer x puti end "x" write_buf end end cr
    da_free
    1 leaves puti cr
    9 leaves puti cr
    # thrown out of
    try
        &two gen_new let g in
            defer g gen_free end
            g foreach_gen drop defer "gen" puts end 5 throw end drop
        end
    catch puti cr end
    try 2 upto drop defer "upto" puts end 6 throw end catch puti cr end
    try thrice defer "macro" puts end 7 throw end catch puti cr end
    try five defer v puti cr end 8 throw end catch puti cr end
    2 upto i in
        arena-scope arena_current 0 != puti i 1 == if break end end
    end
    arena_current puti cr
    clears arena_current puti cr
    0
end
