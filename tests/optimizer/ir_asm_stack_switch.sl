import stdlib.sl
import lang/gvars.sl
import hma.sl

# A coroutine of the program's own, its switch an :asm word that writes
# rsp: the other side runs code of its own before the switch back, so at
# -O3 the caller keeps no value in a register across the call, whichever
# registers the body names.

# rsp swapped with the cell at slot (the other side's saved rsp); the ret
# goes on where that side stopped.
[* | slot:a] -> [* | slot:a]
:asm co_switch {
    mov rax, [r12]
    mov rcx, [rax]
    mov [rax], rsp
    test rcx, rcx
    jne .go
    xor rax, rax
.go:
    mov rsp, rcx
} ;

global sink
global slot

# (registers used for values of its own)
word busy
    argc 3 * argc 5 * argc 7 * argc 11 * argc 13 * argc 17 *
    + + + + + sink swap !
end

# (entered with the slot on the stack, as each switch back leaves it)
word coentry
    begin busy co_switch again
end

[* | n:int] -> [* | v:int]
word run
    dup 100 * over 7 * rot 3 +
    slot co_switch drop
    + +
end noinline

word main
    65536 halloc 65536 + -16 band 8 -
    dup &coentry !
    slot swap !
    argc 1 + run puti cr
    0
end
