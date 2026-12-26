# `for NAME in` after control.sl: a for with a name is the compiler's own, in
# the program, in compile-time code and in the libraries read after it, whose
# handlers and generators use it.  A for without a name is control.sl's.
import stdlib/stdlib.sl
import stdlib/control.sl
import stdlib/never.sl
import stdlib/template.sl
import stdlib/derive.sl

struct Pt field x i32 field y i32 end
derive show

template Twice(T)
    #Twice.of [* | v:T] -> [* | v:T]
    word Twice.of 0 swap 2 for i in tuck + swap end drop end
end
make TwiceInt Twice(int)

#sum-odd [*] -> [*]
# Compile time: the sum of the odd numbers below 6, as a literal.
word sum-odd
    0 6 for i in i 2 % if i + end end
    "literal" swap ct-op-emit
end
immediate compile-only

#add [*, a:int | b:int] -> [* | c:int]
word add + end no-alloc

#grid [*] -> [*]
word grid
    2 for y in
        3 for x in
            x y == if continue end
            0 2 for 5 + end y add x add puti cr
        end
    end
end

word main
    grid
    21 TwiceInt.of puti cr
    sum-odd puti cr
    Pt.size halloc let p:Pt in
        3 p.x! 4 p.y!
        0 strbuf_new p Pt.show dup strbuf_str puts strbuf_free
        p hfree
    end
    0
end
