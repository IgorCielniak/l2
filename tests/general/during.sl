# A cell with another value while a block runs (lang/during.sl): the old one is back
# however the block is left.
import stdlib.sl
import arr.sl
import except.sl
import lang/gvars.sl
import lang/during.sl

global base
global level

[*] -> [*]
word show base @ puti " " write_buf end

[* | n:int] -> [* | n:int]
word early let n in 2 base during show n 3 > if n ret end end n 10 * end end

[*] -> [*, n:int | err:Err]
word fails 5 base during show 7 -2 ?ret end 0 end

[*] -> [*]
word throws 8 base during show "no" err_msg throw end end

[* | n:int] -> [* | n:int]
word deep let n in
    level @ 1 + level during
        n 0 == if level @ else n 1 - deep end
    end
end end

word main
    10 base!
    show 16 base during show end show cr
    # (what lies on the stack is the body's)
    1 2 16 base during + base @ + end puti " " write_buf show cr
    16 base during 8 base during show end show end show cr
    3 for i in i base during i 1 == if continue end show i 2 == if break end end end show cr
    5 early puti " " write_buf show 2 early puti " " write_buf show cr
    fails as int puti " " write_buf puti " " write_buf show cr
    try throws catch drop "caught " write_buf end show cr
    4 deep puti " " write_buf level @ puti cr
    1 let x in 2 &x during x puti end x puti cr end
    0
end
