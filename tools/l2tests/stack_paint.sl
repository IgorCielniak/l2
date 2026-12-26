# A plugin for measuring how deep a program takes its stacks: its start fills
# the three with a pattern and leaves where they are at PAINT_PAGE, which
# stack_measure.sl reads when the program ends.  With an argument the
# program's code (ct-program-code) goes to that file.
#
#   l2s -p tools/l2tests/stack_paint.sl=app.asm app.sl -o app
import stdlib.sl
import linux.sl
import ct_store.sl

#paint [*] -> [*]
:asm paint [*] -> [*] {
    push rbx
    mov rdi, 0x7e0000000000     ; PAINT_PAGE
    mov esi, 4096
    mov edx, 3
    mov r10d, 0x32              ; private, fixed, anonymous
    mov r8, -1
    xor r9d, r9d
    mov eax, 9
    syscall
    mov rbx, rax
    lea rax, [rsp + 16]         ; where rsp is when _start calls main
    mov [rbx + 8], r12
    mov [rbx + 16], r13
    mov [rbx + 24], rax
    lea rax, [rel dstack]
    mov [rbx + 32], rax
    lea rax, [rel rstack]
    mov [rbx + 40], rax
    lea rax, [rsp - 262144]
    mov [rbx + 48], rax
    mov rdx, 0xa5c35a3ca5c35a3c
    mov rax, r12
.data:
    sub rax, 8
    cmp rax, [rbx + 32]
    jb .return
    mov [rax], rdx
    jmp .data
.return:
    mov rax, r13
.return_next:
    sub rax, 8
    cmp rax, [rbx + 40]
    jb .native
    mov [rax], rdx
    jmp .return_next
.native:
    mov rax, rsp
.native_next:
    sub rax, 8
    cmp rax, [rbx + 48]
    jb .done
    mov [rax], rdx
    jmp .native_next
.done:
    mov rax, 0x544e494150       ; it is there
    mov [rbx], rax
    pop rbx
    pop rcx                     ; the two cells of this call as well
    mov [rsp - 8], rdx
    mov [rsp - 16], rdx
    jmp rcx
}
;

#create_file [*, path | len] -> [* | fd]
:asm create_file [*, path:ptr:rsi | len:int:rcx] -> [* | fd:int:rax] {
    push rbp
    mov rbp, rsp
    sub rsp, 4096
    mov rdi, rsp
    rep movsb
    mov byte [rdi], 0
    mov rdi, rsp
    mov esi, 0x241              ; to write, new or cut to nothing
    mov edx, 438
    mov eax, 2
    syscall
    leave
}
;

# The code written to the file asked for.  (No effect comment: a compile-time
# string is one value, and create_file takes two cells.)
word keep-code
    drop "paint-file" "/dev/null" ct-store-get-or
    create_file ct-program-code let fd a n in fd a n syscall.write drop fd syscall.close drop end
end
compile-only

word plugin-init
    ct-plugin-arg dup nil? if drop else "paint-file" swap ct-store-set end
    "paint" ct-program-at-start
    "program.emitted" "keep-code" nil ct-event-subscribe drop
end
compile-only
