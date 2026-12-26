# A word renamed or cloned by compile-time code, and a new word of the old
# name that calls it: the calls of the new name run the old code, with -O3's
# register entry of an :asm word too, and a clone keeps its original.
import stdlib/stdlib.sl
import stdlib/gvars.sl

global on

:asm renamed [*] -> [* | value:int:rax] {
    sub rsp, 16
    mov rax, 39            ; getpid: the body is too long to be copied
    syscall
    mov [rsp], rax
    mov rax, [rsp]
    test rax, rax
    mov rax, 9
    add rsp, 16
}
;

:asm cloned [* | n:int:rdi] -> [* | value:int:rax] {
    sub rsp, 16
    mov [rsp], rdi
    mov rax, 39
    syscall
    mov rax, [rsp]
    imul rax, rax, 10
    add rax, 1
    add rax, 1
    add rsp, 16
}
;

word counted
    0 begin dup 7 >= if break end 1 + again
end

word plain-one
    0 begin dup 5 >= if break end 1 + again
end

word wrap-them
    "renamed" "_old_renamed" ct-definition-rename-by-name static-assert
    "cloned" "_old_cloned" ct-definition-clone-by-name static-assert drop
    "counted" "_old_counted" ct-definition-clone-by-name static-assert drop
    "plain-one" "_old_plain" ct-definition-rename-by-name static-assert
end
compile-only
compile-time wrap-them

word renamed on @ if 5 else _old_renamed end end
#cloned [* | n:int] -> [* | value:int]
word cloned _old_cloned 1000 + end
word counted _old_counted 100 + end
word plain-one _old_plain 200 + end

word main
    renamed puti cr
    4 cloned puti cr
    counted puti cr
    plain-one puti cr
    on 1 !
    renamed 3 + puti cr
    0
end
