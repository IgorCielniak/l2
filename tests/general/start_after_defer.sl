import stdlib.sl
import except.sl

# A program's own :asm _start read after code with a linked scope (which
# finds the chain of scopes through GS, set at _start's beginning).

#fall [* | n] -> [*]
word fall 0 < if 7 throw end end noinline

#scope [* | n] -> [*]
word scope
    let n in
        defer "left" puts end
        n fall
        "end" puts
    end
end
noinline

:asm _start {
    mov rdi, [rsp]
    lea rsi, [rsp + 8]
    mov [rel sys_argc], rdi
    mov [rel sys_argv], rsi
    lea r12, [rel dstack_top]
    lea r13, [rel rstack_top]
    call main
    mov rdi, [r12]
    mov eax, 60
    syscall
};

#more [* | n] -> [*]
# One after it.
word more let n in defer "more" puts end n fall end end noinline

word main
    1 scope
    try -1 scope catch puti cr end
    try -1 more catch puti cr end
    argc 1 == if 0 else 1 end
end
