import stdlib.sl
import float.sl

# A program that sets how doubles are rounded (ldmxcsr): the same operation
# before and after it is made twice, not once (-O3).

#mxcsr! [* | x] -> [*]
:asm mxcsr! [* | n:rax] -> [*] {
    push rax
    ldmxcsr [rsp]
    pop rax
} ;

#thirds [*, a:float | b:float] -> [*, down:float | up:float]
word thirds
    let a b in
        0x3f80 mxcsr! a b f/
        0x5f80 mxcsr! a b f/
        0x1f80 mxcsr!
    end
end noinline

word main
    1.0 3.0 thirds swap as int puti cr as int puti cr
    1.0 3.0 thirds f== puti cr
    0
end
