# A coroutine library of the program's own (fibers that switch to each
# other, handing over a value), at compile time as natively: the compiler
# knows nothing of it, and its :asm switch runs as native code with the
# compile-time VM following the stacks it moves to.  SQUARES-AT-CT runs it
# while the program compiles; under --ct-run-main, --script and
# --leak-check all of main runs at compile time.
import stdlib.sl
import gvars.sl

# Fiber layout (64 bytes; a fiber made by fiber_new has its stacks after):
#   [+0] r12   [+8] r13   [+16] rsp   [+24] rbp   (saved when it switched away)
#   [+32] its word   [+40] 1 once it has run
const FIBER_BLOCK 28736

#fiber_main [*] -> [* | fiber]
# The running code as a fiber (the stacks it is on).
word fiber_main 64 alloc dup 40 + 1 ! end

#fiber_new [* | fn] -> [* | fiber]
# A fiber that runs the word at fn (taking the value of the first switch
# to it) on stacks of its own: data 4096 bytes, return 4096, native 20480.
word fiber_new
    FIBER_BLOCK alloc
    with fn f in
        f @ f @ 64 + 4096 + !
        f @ 8 + f @ 8192 + 64 + !
        f @ 16 + f @ FIBER_BLOCK + 64 - !
        f @ 32 + fn @ !
        f @ 40 + 0 !
        f @
    end
end

#fiber_switch [*, value, from | to] -> [* | value']
# Saves the running code's stacks in from and goes on in to, which gets
# value: its first switch calls its word with it, a later one returns it
# from to's own fiber_switch.  value' is what the switch back here hands.
:asm fiber_switch {
    mov rdx, [r12]
    mov rcx, [r12 + 8]
    mov rax, [r12 + 16]
    add r12, 24
    mov [rcx], r12
    mov [rcx + 8], r13
    mov [rcx + 16], rsp
    mov [rcx + 24], rbp
    cmp qword [rdx + 40], 0
    jne .resume
    mov qword [rdx + 40], 1
    mov r12, [rdx]
    mov r13, [rdx + 8]
    mov rsp, [rdx + 16]
    xor ebp, ebp
    sub r12, 8
    mov [r12], rax
    mov rdi, [rdx + 32]
    call rdi
    ud2
.resume:
    mov r12, [rdx]
    mov r13, [rdx + 8]
    mov rsp, [rdx + 16]
    mov rbp, [rdx + 24]
    sub r12, 8
    mov [r12], rax
    ret
} ;

global MAIN
global PROD

#squares [* | first] -> never
# Hands 1, 4, 9, ... to MAIN, one per switch to it (with locals and a loop
# across the switches).
word squares
    drop 1
    with n in
        begin
            n @ dup * PROD @ MAIN @ fiber_switch drop
            n 1 +!
        again
    end
end

#first-squares [*, show | k] -> [* | sum]
# The sum of the first k squares (each printed when show is 1).
word first-squares
    fiber_main MAIN swap !
    &squares fiber_new PROD swap !
    swap 0 rot for
        0 MAIN @ PROD @ fiber_switch
        2 pick if dup puti " " write_buf end
        +
    end
    nip
    PROD @ FIBER_BLOCK free
    MAIN @ 64 free
end

#SQUARES-AT-CT [*] -> [*]
# first-squares 4, run at compile time: the sum put in the program as a
# literal.
word SQUARES-AT-CT
    ct-parser-current 0 4 first-squares int>string token-with-lexeme
    list-new swap list-append ct-parser-inject
end
immediate compile-only

word main
    SQUARES-AT-CT puti cr
    1 5 first-squares cr puti cr
    0
end
