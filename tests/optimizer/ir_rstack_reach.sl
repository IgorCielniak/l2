import stdlib.sl
import quot.sl

# -O3 passes a word's arguments in registers when what it calls keeps off the
# caller's return stack cells: a word that does not return ends a path (its
# cells left there reach nobody), r13 pushed and popped whole reads no cell, a
# jump through a cell runs a word; a body that reads [r13] does reach them.

#stop [* | n] -> [*]
word stop "stopped at " write_buf puti cr 0 exit end noreturn noinline

#checked [*, a | b] -> [* | q]
# The return stack is one cell deeper on the path that ends in stop.
word checked
    dup >r
    dup 0 == if drop r> + stop end
    /
    rdrop
end noinline

#kept [* | x] -> [* | y]
:asm kept {
    push r13
    mov rax, [r12]
    mov r13, rsp
    lea rax, [rax * 2 + 1]
    pop r13
    mov [r12], rax
} ;

#via [*, x | cell] -> [* | y]
:asm via {
    mov rax, [r12]
    add r12, 8
    jmp [rax]
} ;

#caller-cell [*] -> [* | x]
:asm caller-cell {
    mov rax, [r13]
    sub r12, 8
    mov [r12], rax
} ;

word twice dup + end
global hook

#reach-in [* | x] -> [* | y]
# Reads its caller's cell.
word reach-in caller-cell + end noinline

#through [* | x] -> [* | y]
word through dup 7 + >r reach-in r> drop end noinline

#use-kept [*, a, b | c] -> [* | r]
word use-kept rot kept rot kept rot kept + * end noinline

#use-via [*, a | b] -> [* | r]
word use-via hook via swap hook via 3 * - end noinline

#use-quot [*, a | b] -> [* | r]
word use-quot q( 5 + ) qcall swap q( 1 - ) qcall * end noinline

word main
    hook &twice !
    0 1000 for r@ 7 + r@ checked + end puti cr
    0 100 for r@ r@ 3 * r@ 1 bxor use-kept + end puti cr
    0 100 for r@ r@ 5 bxor use-via + end puti cr
    0 100 for r@ r@ 5 bxor use-quot + end puti cr
    0 100 for r@ through + end puti cr
    41 0 checked puti cr
    0
end
