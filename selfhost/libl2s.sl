# libl2s: l2s as a library.  eval is compiled, not interpreted: the text
# is read by l2s's own parser and code generator, the assembly they give
# is encoded into memory by its own assembler (oa-flat), and the code runs
# on the caller's stack.  Definitions persist between evals (the session:
# l2s's dictionary, kept), eval'd code calls the program's words and the
# program calls eval'd ones.  An error in an eval returns to its entry,
# what it had made undone.
#
# L2 programs reach it natively (stdlib/eval.sl: l2s_eval and the rest,
# called with r12 and r13 as any word); C and Python hosts through the C
# API of bindings/l2.h (eval_env, l2_eval, l2_compile, l2_ctx_*, ...), entry
# points that set up an L2 stack and call the same words.
#
# Built with: l2s selfhost/libl2s.sl --artifact static (or shared), the
# directory of the L2 tree (whose stdlib eval'd code imports) given by
# l2s_root.sl (tools/scripts/build_libl2s.sh writes it) or L2_ROOT.

# The library's errors: l2s's paths that end the process (l2s-die, fail,
# dg-finish: 1 exit) end the eval instead when one is being read (lib-try);
# chosen over the stdlib's exit by its priority.  It does not return to
# its caller either way.
[* | code:int] -> [*]
priority 100
:asm exit {
    cmp qword [rel lib_vars + 0], 0
    jz .real
    ; (an error in a thread the text's compile-time code started ends that
    ; thread: the eval fails once its own thread goes on)
    mov eax, 186
    syscall
    cmp rax, [rel lib_vars + 64]
    jne .thread
    mov rsp, [rel lib_vars + 0]
    mov r12, [rel lib_vars + 8]
    mov r13, [rel lib_vars + 16]
    jmp [rel lib_vars + 24]
.thread:
    ; (no context in the VM, and its lock let go, as when the thread's word
    ; returns: see ct-native-stub)
    mov qword [rel v_ctx_vacant], 1
    mov qword [rel v_ctx_cur], 0
    xor eax, eax
    xchg rax, [rel v_ctx_lock_cell]
    cmp rax, 2
    jne .real
    lea rdi, [rel v_ctx_lock_cell]
    mov esi, 129
    mov edx, 1
    mov eax, 202
    syscall
.real:
    mov rdi, [r12]
    mov rax, 60
    syscall
}
;
noreturn

define L2S_LIBRARY
import l2s.sl
import l2s_root.sl
import lang/short_circuit.sl

# The library's own cells (its bss): 0 the guard's rsp (0: none), 8 its
# r12, 16 its r13, 24 where it resumes; 32 the running eval's rsp (0:
# none) and 40 where its exit resumes; 48 the evals entered; 56 whether
# the last failed; 64 the lock's owner (a thread id) and 72 its count; 80
# the context in force (0: the default) and 88 the default's cells kept
# while another is in force; 96 program mode; 104 the library's stack
# where the running eval's code was started (an eval inside it works
# below); 112 libc's fflush; 136 the signal that ended the running eval's
# code (0: none), 144 the address it faulted at and 152 its rsp then; 160 the evals
# guarded (lib-guard) and 168 the thread they run on; 176 the host's
# alternate signal stack; 256 the host's actions for the signals guarded
# (64 bytes past the stack's top before the guard page: compiled code loads the cell at r12
# ahead, an empty stack's too)
[*] -> [*]
word lib-vars-decl
    "alignb 16\nlib_vars: resb 512\nlib_stk_guard: resb 8192\nalignb 16\nlib_stk: resb 4194304\nlib_stk_top: resb 64\nlib_rstk_guard: resb 8192\nlib_rstk: resb 1048576\nlib_rstk_top:\nlib_sigstk: resb 65536"
    ct-output-append-bss
end
compile-only
compile-time lib-vars-decl

# A page under each of the library's stacks, the data stack's and the
# return stack's: one that is full faults there, not writing over what is
# under it.
[*] -> [*, d:any:rax | r:any:rcx]
:asm lib-stk-guards {
    lea rax, [rel lib_stk_guard + 4095]
    and rax, -4096
    lea rcx, [rel lib_rstk_guard + 4095]
    and rcx, -4096
}
;

# The program's symbols the library reads when they are there (weak: 0
# when not): libc's dlsym, and the program's l2_word_table, l2_source_embed
# and l2_source_catalog (--word-table, --source-embed); in .data, so that
# the shared library's text has no relocations
[*] -> [*]
word lib-ext-decl
    "align 8\nlib_ext: dq dlsym, l2_word_table, l2_source_embed, l2_source_embed_len, l2_source_catalog"
    ct-output-append-data
end
compile-only
compile-time lib-ext-decl

[*] -> [*]
preserve :asm lib-ext-externs {
    extern dlsym:weak
    extern l2_word_table:weak
    extern l2_source_embed:weak
    extern l2_source_embed_len:weak
    extern l2_source_catalog:weak
}
;

[*] -> [* | p:any:rax]
inline :asm ev-depth { lea rax, [rel lib_vars + 48] } ;
[*] -> [* | p:any:rax]
inline :asm ev-failed { lea rax, [rel lib_vars + 56] } ;
[*] -> [* | p:any:rax]
inline :asm cur-ctx { lea rax, [rel lib_vars + 80] } ;
[*] -> [* | p:any:rax]
inline :asm dflt-ctx { lea rax, [rel lib_vars + 88] } ;
[*] -> [* | p:any:rax]
inline :asm prog-mode { lea rax, [rel lib_vars + 96] } ;
[*] -> [* | p:any:rax]
inline :asm fflush-fn { lea rax, [rel lib_vars + 112] } ;      # libc's fflush (0: not looked for yet, -1: none)
[*] -> [* | p:any:rax]
inline :asm ev-asm-out { lea rax, [rel lib_vars + 120] } ;      # L2S_EVAL_ASM set when the session was made
[*] -> [* | p:any:rax]
inline :asm ev-plain { lea rax, [rel lib_vars + 128] } ;      # the session's own text read: its code written as
                                        # it is read, not optimized

# The session's cells (l2s's variables: a context has its own)
# what there was before the text: undone when it fails

# ---- Errors that return ----------------------------------------------------

# The word run, the top it leaves and 1 (anything else
# it leaves dropped); or 0 0 when an error ended it (exit while it ran),
# rsp, rbp (its locals' frame), r12 and r13 as they were before it (the
# stack below xt).
[* | xt:any] -> [*, result:any | bool]
:asm lib-try {
    mov rax, [r12]
    add r12, 8
    push qword [rel lib_vars + 0]
    push qword [rel lib_vars + 8]
    push qword [rel lib_vars + 16]
    push qword [rel lib_vars + 24]
    push rbp
    mov [rel lib_vars + 8], r12
    mov [rel lib_vars + 16], r13
    lea rcx, [rel .fail]
    mov [rel lib_vars + 24], rcx
    mov [rel lib_vars + 0], rsp
    call rax
    mov rax, [r12]
    mov r12, [rel lib_vars + 8]
    pop rbp
    pop qword [rel lib_vars + 24]
    pop qword [rel lib_vars + 16]
    pop qword [rel lib_vars + 8]
    pop qword [rel lib_vars + 0]
    sub r12, 16
    mov [r12 + 8], rax
    mov qword [r12], 1
    ret
.fail:
    pop rbp
    pop qword [rel lib_vars + 24]
    pop qword [rel lib_vars + 16]
    pop qword [rel lib_vars + 8]
    pop qword [rel lib_vars + 0]
    sub r12, 16
    mov qword [r12 + 8], 0
    mov qword [r12], 0
}
;

# The code run with r12 at sp, the stack it leaves; exit in
# it ends it there (the eval's exit: its stack kept).
[*, sp:any | run:any] -> [* | sp:any]
:asm lib-run {
    mov rax, [r12]
    mov rcx, [r12 + 8]
    add r12, 16
    push r12
    push r13
    push qword [rel lib_vars + 32]
    push qword [rel lib_vars + 40]
    push qword [rel lib_vars + 104]
    mov [rel lib_vars + 104], r12
    ; (the stack's top and bottom the code sees: see ev-depth-base; the
    ; bottom the library's own stack's when the code runs on it, else the
    ; program's)
    mov rdx, [rel v_ev_base]
    test rdx, rdx
    jz .nobase
    push qword [rdx]
    push qword [rdx + 8]
    mov [rdx], rcx
    lea r8, [rel lib_stk]
    cmp rcx, r8
    jb .prog
    lea r9, [rel lib_stk_top]
    cmp rcx, r9
    jbe .bottom
.prog:
    mov r8, [rel v_ev_prog_stack]
.bottom:
    mov [rdx + 8], r8
    jmp .based
.nobase:
    push 0
    push 0
.based:
    push rbp
    lea rdx, [rel .back]
    mov [rel lib_vars + 40], rdx
    mov [rel lib_vars + 32], rsp
    ; (a try record of the host's, armed by lib-run-caught: a throw to it
    ; comes back here, as an exit does, the stack as it was)
    mov rdx, [rel lib_vars + 384]
    test rdx, rdx
    jz .norec
    mov qword [rel lib_vars + 384], 0
    mov [rdx], rbx
    mov [rdx + 8], rbp
    mov [rdx + 16], rcx
    mov [rdx + 24], r13
    mov [rdx + 32], r14
    mov [rdx + 40], r15
    mov [rdx + 48], rsp
    lea r8, [rel .thrown]
    mov [rdx + 56], r8
.norec:
    mov r12, rcx
    call rax
    jmp .back
.thrown:
    add r12, 8
    mov qword [rel lib_vars + 136], -1
.back:
    mov rcx, r12
    pop rbp
    pop r8
    pop rdx
    mov rax, [rel v_ev_base]
    test rax, rax
    jz .nobase2
    mov [rax], rdx
    mov [rax + 8], r8
.nobase2:
    pop qword [rel lib_vars + 104]
    pop qword [rel lib_vars + 40]
    pop qword [rel lib_vars + 32]
    pop r13
    pop r12
    sub r12, 8
    mov [r12], rcx
}
;

# A fault in eval'd code (SIGSEGV, SIGBUS, SIGFPE, SIGILL) ends the eval
# running it, not the host: on (1) before the code runs, off (0) after;
# the host's handlers are back when the outermost eval ends.  One while a
# text is compiled (lib-compiling), its compile-time code's, ends that eval
# with l2s's error (compilefault).  A fault of another thread goes to the
# host's handler.
[* | on:any:rax] -> [*]
:asm lib-guard {
    test rax, rax
    jz .off
    inc qword [rel lib_vars + 160]
    cmp qword [rel lib_vars + 160], 1
    jne .done
    mov eax, 186
    syscall
    mov [rel lib_vars + 168], rax
    ; (an alternate stack: a fault of a stack overflow runs on it)
    sub rsp, 32
    lea rax, [rel lib_sigstk]
    mov [rsp], rax
    mov qword [rsp + 8], 0
    mov qword [rsp + 16], 65536
    mov rdi, rsp
    lea rsi, [rel lib_vars + 176]
    mov eax, 131
    syscall
    ; SA_SIGINFO | SA_ONSTACK | SA_RESTORER, every signal blocked
    lea rax, [rel .fault]
    mov [rsp], rax
    mov qword [rsp + 8], 0x0C000004
    lea rax, [rel .sigret]
    mov [rsp + 16], rax
    mov qword [rsp + 24], -1
    mov edi, 4
    lea rdx, [rel lib_vars + 256]
    call .set
    mov edi, 7
    lea rdx, [rel lib_vars + 288]
    call .set
    mov edi, 8
    lea rdx, [rel lib_vars + 320]
    call .set
    mov edi, 11
    lea rdx, [rel lib_vars + 352]
    call .set
    add rsp, 32
    jmp .done
.set:
    lea rsi, [rsp + 8]
    mov r10d, 8
    mov eax, 13
    syscall
    ret
.off:
    dec qword [rel lib_vars + 160]
    jnz .done
    mov edi, 4
    lea rsi, [rel lib_vars + 256]
    call .back
    mov edi, 7
    lea rsi, [rel lib_vars + 288]
    call .back
    mov edi, 8
    lea rsi, [rel lib_vars + 320]
    call .back
    mov edi, 11
    lea rsi, [rel lib_vars + 352]
    call .back
    lea rdi, [rel lib_vars + 176]
    xor esi, esi
    mov eax, 131
    syscall
    jmp .done
.back:
    xor edx, edx
    mov r10d, 8
    mov eax, 13
    syscall
    ret
    ; the handler (signal, siginfo, ucontext): the eval's code ended
    ; where its exit ends it (lib-run), the signal and address kept
.fault:
    mov r8, rdi
    mov r9, rsi
    mov r10, rdx
    mov eax, 186
    syscall
    cmp rax, [rel lib_vars + 168]
    jne .notours
    cmp qword [rel lib_vars + 448], 0
    jne .compiling
    mov rax, [rel lib_vars + 32]
    test rax, rax
    jz .notours
    mov [rel lib_vars + 136], r8
    mov rcx, [r9 + 16]
    mov [rel lib_vars + 144], rcx
    mov rcx, [r10 + 160]
    mov [rel lib_vars + 152], rcx
    mov [r10 + 160], rax
    mov rcx, [rel lib_vars + 40]
    mov [r10 + 168], rcx
    ret
.compiling:
    ; (compilefault runs on the stacks as they were at lib-try; a fault of
    ; its own is the host's)
    mov qword [rel lib_vars + 448], 0
    mov [rel lib_vars + 136], r8
    mov rcx, [r9 + 16]
    mov [rel lib_vars + 144], rcx
    mov [rel v_fault_addr], rcx
    mov rcx, [r10 + 160]
    mov [rel lib_vars + 152], rcx
    lea rcx, [rel .report]
    mov [r10 + 168], rcx
    mov rcx, [rel lib_vars + 0]
    and rcx, -16
    mov [r10 + 160], rcx
    mov rcx, [rel lib_vars + 8]
    mov [r10 + 72], rcx
    mov rcx, [rel lib_vars + 16]
    mov [r10 + 80], rcx
    ret
.report:
    call w_compilefault
    ud2
.notours:
    ; (the host's action back: the fault comes again, to it)
    mov rdi, r8
    lea rsi, [rel lib_vars + 256]
    cmp r8, 4
    je .old
    lea rsi, [rel lib_vars + 288]
    cmp r8, 7
    je .old
    lea rsi, [rel lib_vars + 320]
    cmp r8, 8
    je .old
    lea rsi, [rel lib_vars + 352]
.old:
    xor edx, edx
    mov r10d, 8
    mov eax, 13
    syscall
    ret
.sigret:
    mov eax, 15
    syscall
.done:
}
;

# What ended the eval's code (lib-guard).
struct Fault
    field sig int           # the signal (-1: a throw; 0: none)
    field addr int          # the address, and the native stack's then
    field sp int
end

[*] -> [* | p:Fault:rax]
inline :asm lib-fault { lea rax, [rel lib_vars + 136] } ;

# whether a text is being compiled: a fault is its compile-time code's
[*] -> [* | p:any:rax]
inline :asm lib-compiling { lea rax, [rel lib_vars + 448] } ;

# The host's words for exceptions.
struct HostExc
    field depth ptr         # exc_depth
    field push ptr          # _try_push
    field pop ptr           # _try_pop
    field caught ptr        # _caught
    field msg ptr           # err_msg
    field free ptr          # err_free
end

[*] -> [* | p:HostExc:rax]
inline :asm host-exc { lea rax, [rel lib_vars + 392] } ;
[*] -> [* | p:any:rax]
inline :asm host-exc-state { lea rax, [rel lib_vars + 440] } ;      # 0: not looked for, 1: the host has them, -1: not

# The record lib-run fills (the host's try record around the code).
[* | rec:any:rax] -> [*]
:asm lib-arm { mov [rel lib_vars + 384], rax }
;

# A name and its address: a word of the program's (l2_word_table), an entry
# of the library's (lib_own), a label placed (st-tab).
struct NameAt
    field name ptr
    field name_len int
    field at ptr
end

# The program's word of that name (its l2_word_table), or 0.
[*, a:any | n:int] -> [* | addr:ptr]
word host-word
    word-table dup 0 == if nip nip ret end
    dup @ swap 8 + swap 0
    let a n w k i in
        while i k < do
            w i NameAt.[]
            let r:NameAt in r.name@ r.name_len@ a n s= if r.at@ ret end end
            1 i+!
        end
        0
    end
end

# The host's exception words found: what its eval_guard (eval.sl's hook,
# an exception library's: except.sl's) gives, all of them nonzero.
[*] -> [* | bool]
word host-exc-find
    host-exc-state @ dup if 0 > ret end
    drop
    "eval_guard" host-word
    dup 0 == if drop host-exc-state -1 ! 0 ret end
    call
    host-exc
    let d pu po c m f h:HostExc in
        d h.depth! pu h.push! po h.pop! c h.caught! m h.msg! f h.free!
        d 0 != pu 0 != and po 0 != and c 0 != and m 0 != and f 0 != and
    end
    dup if 1 else -1 end host-exc-state swap !
end

# lib-run inside a try of the host's (except.sl in the program): a throw
# the eval's code does not catch ends the eval (lib-fault -1, the stack as
# it was), not the host; the tries the code left (an exit in one) undone.
[*, sp:any | run:any] -> [* | sp:any]
word lib-run-caught
    host-exc-find not if lib-run ret end
    host-exc HostExc.depth@ call
    let d0 in
        host-exc HostExc.push@ call lib-arm
        lib-run
        lib-fault Fault.sig@ -1 != if
            while host-exc HostExc.depth@ call d0 > do host-exc HostExc.pop@ call end
        end
    end
end

# The error a throw ended the eval with, told; ev-failed set.
[*] -> [*]
word lib-thrown-report
    ct-tb-n @
    let s in
        "[error] eval: uncaught error: " tb-append
        host-exc HostExc.caught@ call
        dup host-exc HostExc.msg@ call tb-append
        host-exc HostExc.free@ call
        "\n" tb-append
        2 ct-tb s + ct-tb-n @ s - write-all
        ct-tb-n s !
    end
    lib-fault 0 Fault.sig!
    ev-failed 1 !
end

# Which of the library's stacks the guard page the address is in belongs
# to ("data", "return"; "": none).
[* | addr:int] -> [*, name:ptr | n:int]
word lib-own-stack
    -4096 band lib-stk-guards
    let page d r in
        page d == if "data" elif page r == if "return" else "" end
    end
end

# The error of eval'd code ended by a fault (lib-guard), on stderr.
[*] -> [*]
word lib-fault-report
    lib-fault Fault.sig@ -1 == if lib-thrown-report ret end
    # (an error it did not catch, told by its __uncaught)
    lib-fault Fault.sig@ -2 == if lib-fault 0 Fault.sig! ev-failed 1 ! ret end
    ct-tb-n @
    let s in
        lib-fault Fault.sig@
        dup 8 == if
            "[error] eval: division by zero or overflow (SIGFPE)" tb-append
        elif dup 4 == if
            "[error] eval: illegal instruction (SIGILL)" tb-append
        elif lib-fault Fault.addr@ lib-fault Fault.sp@ - abs 65536 < if
            # (at the native stack's end: calls too deep)
            "[error] eval: stack overflow (calls too deep)" tb-append
        elif lib-fault Fault.addr@ lib-own-stack dup if
            # (at the guard page of one of the library's stacks)
            "[error] eval: " tb-append tb-append " stack overflow (calls too deep)" tb-append
        else
            2drop
            "[error] eval: bad memory access at 0x" tb-append
            lib-fault Fault.addr@ tb-hex
            dup 7 == if " (SIGBUS)" else " (SIGSEGV)" end tb-append
        end
        drop
        "\n" tb-append
        2 ct-tb s + ct-tb-n @ s - write-all
        ct-tb-n s !
    end
    lib-fault 0 Fault.sig!
    ev-failed 1 !
end

# A fault while a text was compiled (lib-guard): its error, l2s's for a bad
# address, and the compile's end.
[*] -> [*]
word compilefault
    lib-fault Fault.sig@ dup 8 == swap 4 == or if lib-fault-report 2 exit end
    lib-fault 0 Fault.sig!
    on-fault
end

# Where eval'd code's exit goes (its code left on the stack): the
# end of the eval running, else the process's end; in a thread the eval's
# code started (not the one holding the library's lock), that thread's
# end, as natively.
[*] -> [* | addr:ptr]
:asm exit-entry {
    lea rax, [rel .go]
    sub r12, 8
    mov [r12], rax
    ret
.go:
    mov rax, [rel lib_vars + 32]
    test rax, rax
    jz .real
    mov eax, 186
    syscall
    cmp rax, [rel lib_vars + 64]
    jne .real
    mov rsp, [rel lib_vars + 32]
    jmp [rel lib_vars + 40]
.real:
    mov rdi, [r12]
    mov rax, 60
    syscall
}
;

# Where the exit of an error eval'd code did not catch goes (except.sl's
# _exit_uncaught): exit-entry, the eval failed (lib-fault -2).
[*] -> [* | addr:ptr]
:asm uncaught-entry {
    lea rax, [rel .go]
    sub r12, 8
    mov [r12], rax
    ret
.go:
    mov rax, [rel lib_vars + 32]
    test rax, rax
    jz .real
    mov eax, 186
    syscall
    cmp rax, [rel lib_vars + 64]
    jne .real
    mov qword [rel lib_vars + 136], -2
    mov rsp, [rel lib_vars + 32]
    jmp [rel lib_vars + 40]
.real:
    mov rdi, [r12]
    mov rax, 60
    syscall
}
;

# ---- The labels earlier evals placed (a hash table) ------------------------

# FNV-1a, its high bits folded in (names that differ in their
# last digit far apart in the table).
[*, a:any | n:int] -> [* | h:any]
word st-hash
    0xcbf29ce484222325 -rot fnv-bytes
    dup 32 shr bxor 0x9e3779b97f4a7c15 * dup 29 shr bxor
end

# The name's slot (a free one: its name 0).
[*, a:any | n:int] -> [* | slot:NameAt]
word st-slot
    0
    let a n i in
        a n st-hash st-cap @ 1 - band i!
        begin
            st-tab @ i NameAt.[]
            dup NameAt.name@ 0 == if ret end
            dup NameAt.name@ over NameAt.name_len@ a n s= if ret end
            drop
            i 1 + st-cap @ 1 - band i!
        again
    end
end

# The name's address (the name copied when copy is set).
[*, a:any, n:int, v:any | copy:any] -> [*]
word st-put
    let a n v cp in
        st-n @ 4 * st-cap @ 3 * >= if st-grow end
        a n st-slot
        let s:NameAt in
            s.name@ 0 == if
                cp if a n ct-str str-text drop else a end s.name!
                n s.name_len!
                st-n st-n @ 1 + !
            else
                # (a word defined again: the one before it is the word when
                # the eval fails)
                s.at.addr ev-keep-cell
            end
            v s.at!
        end
    end
end

[*, a:any | n:int] -> [*, v:any | bool]
word st-find
    st-cap @ 0 == if 2drop 0 0 ret end
    st-slot dup NameAt.name@ 0 == if drop 0 0 else NameAt.at@ 1 end
end

# The table twice as large (65536 slots at first).
[*] -> [*]
word st-grow
    st-tab @ st-cap @
    let ot oc in
        oc 2 * 65536 max st-cap swap !
        0 st-cap @ NameAt.size * 3 0x22 -1 0 syscall.mmap st-tab swap !
        st-n 0 !
        oc for
            ot oc r@ - NameAt.[]
            let s:NameAt in
                s.name@ 0 != if s.name@ s.name_len@ s.at@ 0 st-put end
            end
        end
        ot 0 != if ot oc NameAt.size * syscall.munmap drop end
    end
end

# The labels the text just assembled placed (not the local ones, nor
# the L_ labels of blocks or the eval's own run and top-level words, which
# no later eval names).
[*] -> [*]
word st-harvest
    oa-syms OaBuf.n@ OaSym.size /
    let cnt in
        0
        let i in
            while i cnt < do
                i oa-sym@
                let e:OaSym in
                    e.flags@ 9 band 1 == e.sect@ 4 != and if
                        e.name@ oa-names OaBuf.a@ + e.len@
                        let a n in
                            a n "." has-text? not
                            n 2 > if a 2 "L_" s= not else 1 end and
                            a n ev-own-label? not and if
                                i oa-addr dup -1 != if a n rot 1 st-put else drop end
                            end
                        end
                    end
                end
                1 i+!
            end
        end
    end
end

# An eval's run label or a top-level word's (__l2s_run_N,
# w___l2s_top_N).
[*, a:any | n:int] -> [* | bool]
word ev-own-label?
    let a n in
        n 10 > if a 10 "__l2s_run_" s= if 1 ret end end
        n 12 > if a 12 "w___l2s_top_" s= if 1 ret end end
        0
    end
end

# A word an earlier eval placed has a new name: its address is that label's
# too (a later word of the old name takes the old one).
[*, old:any, old-n:any, new:any | new-n:any] -> [*]
word st-rename
    let oa on_ na nn in
        on @
        let o in
            oa on_ put-name
            obuf @ o + on @ o - st-find
            on o !
            if
                let at in
                    na nn put-name
                    obuf @ o + on @ o - at 1 st-put
                    on o !
                end
            else drop end
        end
    end
end

# ---- Code in memory --------------------------------------------------------

# n bytes of the code region (rwx, l2s's: compile-time :asm
# code's too), 16-aligned.
[* | n:int] -> [* | addr:ptr]
word code-take
    code-next @ swap
    over + 15 + -16 band
    dup code-end > if
        "[error] eval: the code region is full" l2s-die
    end
    code-next swap !
end

# The end of the code region's part for code (thunks after it,
# taken from code-limit down: the word pointers' stubs are above it, the
# region's guard page above them).
[*] -> [* | addr:ptr]
word code-end
    thunk-lo @ dup 0 == if drop code-limit end
end

# Code in reach of eval'd code that jumps to addr (mov r11,
# addr; jmp r11: rax, which a variadic C call counts its vector arguments
# in, kept); not where code is being assembled.
[* | addr:ptr] -> [* | thunk:any]
word thunk
    code-end 16 -
    dup code-next @ < if "[error] eval: the code region is full" l2s-die end
    dup thunk-lo swap !
    let a t in
        t 0x49 u8! t 1 + 0xbb u8! t 2 + a !
        t 10 + 0x41 u8! t 11 + 0xff u8! t 12 + 0xe3 u8!
        t
    end
end


# The runtime's data stack the library links (a program's, linked
# statically).
[*] -> [* | addr:ptr:rax]
:asm own-dstack { lea rax, [rel dstack] }
;

# The runtime's list_capture_stack the library links.
[*] -> [* | addr:ptr:rax]
:asm own-lcs { lea rax, [rel list_capture_stack] }
;

# The cells l2s_evbase, l2s_ds and l2s_list_cap_stack name for eval'd
# code (the stack's top where the running eval's code started, its bottom,
# the program's list_capture_stack: see ev-depth-base): in reach of the
# code, taken from the room for thunks once.
[*] -> [* | addr:ptr]
word ev-base-cell
    ev-base @ dup if ret end drop
    code-end 32 -
    dup code-next @ < if "[error] eval: the code region is full" l2s-die end
    dup thunk-lo swap !
    dup 0 ! dup 8 + 0 ! dup 16 + "list_capture_stack" c-sym dup 0 == if drop own-lcs end !
    dup ev-base swap !
end

# The C symbol of the name (dlsym; 0: none, or no libc).
[*, addr:ptr | n:int] -> [* | address:any]
word c-sym
    ct-tb-n @
    let a n s in
        a n tb-append 0 tb-byte
        ct-tb s + c-dlsym
        ct-tb-n s !
    end
end

# Eval'd code's argc and argv the process's: compile-time memory's
# sys_argc and sys_argv (the labels the code reads) set from the
# program's, as libl2's eval reads the program's (a C host has none: no
# arguments, and its environment).
[*] -> [*]
word ev-args
    "dstack" c-sym dup 0 == if drop own-dstack end ev-prog-stack swap !
    "sys_argc" sym-find "sys_argv" sym-find
    let ca va in
        ca 0 == va 0 == or if ret end
        "sys_argc" c-sym "sys_argv" c-sym
        let hc hv in
            hc ca == if ret end
            hc 0 != hv 0 != and and-if hv @ end if
                ca hc @ ! va hv @ !
            else
                # (the host's environment as it is now)
                ct-env-init
            end
        end
    end
end

# The C function's address (dlsym; 0: none, or no libc).
[* | cstr:any] -> [* | addr:ptr]
:asm c-dlsym {
    mov rsi, [r12]
    mov rax, [rel lib_ext]
    test rax, rax
    jz .none
    push rbp
    mov rbp, rsp
    and rsp, -16
    xor edi, edi
    call rax
    mov rsp, rbp
    pop rbp
    mov [r12], rax
    ret
.none:
    mov qword [r12], 0
}
;

# The library's L2 entries by name (lib_own).
[*] -> [* | table:any:rax]
:asm lib-own { lea rax, [rel lib_own] }
;

# The library's C entries by name (lib_own_c, in lib-c-api).
[*] -> [* | p:any:rax]
:asm lib-own-c { lea rax, [rel lib_own_c] }
;

# l2_cli's own table (lib-c-cli), in a library that has it.
ifdef L2S_CLI
[*] -> [* | p:any:rax]
:asm lib-own-cli { lea rax, [rel lib_own_cli] }
;
endif

# The entry named a n in a table of lib_own's form (0: none).
[*, a:any, n:int | table:NameAt] -> [* | addr:ptr]
word lib-own-in
    let a n e:NameAt in
        e 0 == if 0 ret end
        while e.name@ 0 != do
            e.name_len@ n == if
                e.name@ a n memeq if e.at@ ret end
            end
            e NameAt.size + e!
        end
    end
    0
end

# addr, or 0: one of the library's entries, L2 or C (a program linked
# statically exports none for dlsym).
[*, a:any | n:int] -> [* | addr:ptr]
word lib-own-find
    let a n in
        a n lib-own lib-own-in
        dup if ret end
        drop a n lib-own-c lib-own-in
ifdef L2S_CLI
        dup if ret end
        drop a n lib-own-cli lib-own-in
endif
    end
end

# A label eval'd code names and does not define: an
# earlier eval's, compile-time memory's (the runtime's: print_buf,
# persistent, ...), or a C function's (through a thunk, kept).
[*, a:any | n:int] -> [*, address:any | bool]
word lib-resolve
    let a n in
        a n "l2s_evbase" s= if ev-base-cell 1 ret end
        a n "l2s_ds" s= if ev-base-cell 8 + 1 ret end
        a n "l2s_list_cap_stack" s= if ev-base-cell 16 + 1 ret end
        a n st-find if 1 ret end drop
        a n sym-find dup if 1 ret end drop
        a n lib-own-find
        dup 0 == if
            drop
            ct-tb-n @
            let s in
                a n tb-append 0 tb-byte
                ct-tb s + c-dlsym
                ct-tb-n s !
            end
        end
        dup 0 == if 0 ret end
        # (its name stays when an eval that fails gives its memory back)
        n halloc dup a n memmove a!
        thunk dup a n rot 0 st-put
        1
    end
end

# ---- The session -----------------------------------------------------------

global heap-hint        # where the next region is mapped (0: anywhere)

# No room for the region (a limit of the address space): no buffer of
# l2s's to write in yet, and lib-init? says so.
[*] -> [*]
word lib-no-map 2 "[error] eval: cannot map memory\n" write-all 1 exit end
noreturn

# The address range of a context: l2s's tables, stacks, code and data, and room for what compile-time
# code maps: 4 GiB (l2s itself has 16 there) where nothing else was asked for with cth-room.  It costs
# nothing until it is used.
[* | room:int] -> [* | bytes:int]
inline word lib-region 0x39f800000 + end

# l2s's region mapped (private: no helper shares it).
[*] -> [*]
word lib-heap-init
    cth-room @ 0 == if cth-room 0x100000000 ! end
    heap-hint @ dup 0 == if drop 0x20000000 end cth-room @ lib-region 0 0x4022 -1 0 syscall.mmap
    dup 0 < if lib-no-map end
    let r in
        l2s-base r !
        tables-place
        bk-mask 2047 !
        r 0x34f800000 3 0x4032 -1 0 syscall.mmap r ==
        r 0x34f800000 + 0x10000000 7 0x4032 -1 0 syscall.mmap r 0x34f800000 + == and
        r 0x35f800000 + 0x40000000 3 0x4032 -1 0 syscall.mmap r 0x35f800000 + == and
        r 0x39f800000 + cth-room @ 3 0x4032 -1 0 syscall.mmap r 0x39f800000 + == and
        not if r cth-room @ lib-region syscall.munmap drop lib-no-map end
        mem-fd -1 !
        helper-hook &lib-helper !
        tables-guard
    end
end

# A request of compile-time code's C calls (l2s's helper-ask) answered
# here, in the process the library is in, with its C functions: 1 a
# function's address (dlsym), 2 code calling one run on the stacks at y
# and z (the data stack's top it leaves), the VM's lock let go while it
# runs, as for a native call (a callback C calls runs the word: its stub
# takes the lock).
[*, op:any, any, y:any | z:any] -> [* | reply:any]
word lib-helper
    let op x y z in
        op 1 == if x c-dlsym ret end
        op 2 == if x y z ctx-native-call ret end
        -1
    end
end

# A C function of one argument called.
[*, arg:any:rdi | fn:any:rax] -> [* | ret:any:rax]
:asm c-call1 {
    push rbp
    mov rbp, rsp
    and rsp, -16
    call rax
    mov rsp, rbp
    pop rbp
}
;

# The environment's value of the name (a C string; 0: none):
# the program's environment, else (a C host's) getenv's.
[*, a:any | n:int] -> [* | value:any]
word lib-getenv
    argv if oa-getenv ret end
    "getenv" drop c-dlsym dup 0 == if drop 2drop 0 ret end
    let a n f in
        a n c-string drop f c-call1
    end
end

# l2s's own (L2_OPT_DISABLE, the cache's place) as
# lib-getenv's, chosen over l2s's by its priority.
[*, a:any | n:int] -> [* | value:any]
priority 1
word env-value lib-getenv end

# The environment commands l2s runs are given (cc -E for cimport, the
# build cache's): the program's, else (a C host's) libc's environ,
# chosen over l2s's by its priority.
[*] -> [* | addr:ptr]
priority 1
word envp
    argv if argv argc 1 + 8 * + ret end
    "environ" c-sym dup if @ end
end

# The directories imports are looked for in: the L2 tree's (L2_ROOT,
# else the one the library was built from) and its stdlib/.
[*] -> [*]
word lib-dirs
    "L2_ROOT" lib-getenv dup if dup strlen else drop l2s-root-dir end
    pool-free @
    let a n start in
        a n pool-append
        n 0 > if a n + 1 - u8@ '/' != if "/" pool-str end end
        pool-free @ start -
        let dn in
            0 incs entry dup start Text.at! dn Text.len!
            start dn pool-append "stdlib/" pool-str
            1 incs entry dup start dn + Text.at! dn 7 + Text.len!
        end
        nincs 2 !
    end
end

# l2s's executable in a host (l2_cli's child: /proc/self/exe is the
# host's): the tree's selfhost/l2s (L2_ROOT's, else the library's), chosen
# over l2s's by its priority.
[*] -> [* | path:any]
priority 1
word l2s-exe
    "L2_ROOT" lib-getenv dup if dup strlen else drop l2s-root-dir end
    let a n in
        ct-tb-n @
        let s in
            a n tb-append
            n 0 > if a n + 1 - u8@ '/' != if '/' tb-byte end end
            "selfhost/l2s" tb-append 0 tb-byte
            s tb-take str-text drop
        end
    end
end

# l2s's main's (l2_cli's child): the library's tree, as lib-dirs's, in
# place of the one up from the executable (the C host's), chosen over
# l2s's by its priority.
[*] -> [*]
priority 1
word add-own-dirs lib-dirs end

# The session made (once): l2s's state as its main sets it up, the
# labels of compile-time memory placed, the session's exit and the
# program's words (l2_word_table) defined, the program's text
# (l2_source_embed) read for its definitions.  0: no room for it (the next
# call tries again).
[*] -> [* | ok:bool]
word lib-init?
    lib-ready @ if 1 ret end
    &lib-heap-init lib-try nip not if 0 ret end
    lib-begin
    lib-prelude
    1
end

# The session's state, no text read yet (its region is mapped: lib-heap-init).
[*] -> [*]
word lib-begin
    lib-ready 1 !
    &st-rename placed-renamed!
    lib-stk-guards 4096 0 syscall.mprotect drop 4096 0 syscall.mprotect drop
    lg-log-init
    # (the words of every eval stay for the evals after it: none left out)
    no-dce 1 !
    out-fd 1 !
    &ad-wr-body wr-body-word!
    rec-limit 8 !
    nseps -1 !
    ct-init
    obuf code !
    src-free srcbuf !
    pool-free pool !
    "syscall" tok-len swap ! tok swap !
    add-word
    dup syscall-body ct-str Entry.asmtext!
    dup syscall-entry swap !
    publish
    lib-dirs
    ev-asm-out "L2S_EVAL_ASM" lib-getenv 0 != !
    file 0 !
    "top-list" grow-table top-list swap !
    st-grow
    asm-init
    bw-load
    ndefs @ base-ndefs swap !
end

# table, or 0: the program's l2_word_table (none: 0).
[*] -> [* | table:any:rax]
:asm word-table { mov rax, [rel lib_ext + 8] }
;

# The program's text (l2_source_embed; n 0: none).
[*] -> [*, addr:ptr | n:int]
:asm source-embed {
    mov rax, [rel lib_ext + 16]
    sub r12, 8
    mov [r12], rax
    test rax, rax
    jz .none
    mov rax, [rel lib_ext + 24]
    mov rax, [rax]
    sub r12, 8
    mov [r12], rax
    ret
.none:
    sub r12, 8
    mov qword [r12], 0
}
;

# What the session starts with: exit as an eval's (its code left on the
# stack, the eval ended), that of an error nothing caught, the stdlib (an eval has its words without an
# import), the program's text read for its definitions (stderr quiet, and
# dropped when it fails), and the program's own words as native code
# (l2_word_table: a call of each the session does not have).
[*] -> [*]
word lib-prelude
    # (the session's own text is not a sandboxed eval's, and its code is
    # written as it is read, without the optimizer's passes: they would make
    # the first eval half as long again)
    sandbox @ sandbox 0 !
    ev-plain 1 !
    lib-prelude-text
    ev-plain 0 !
    sandbox swap !
end

[*] -> [*]
word lib-prelude-text
    ct-tb-n @
    let s in
        "priority 100 :asm exit {\n    mov rax, " tb-append exit-entry tb-dec
        "\n    jmp rax\n} ;\npriority 100 :asm _exit_uncaught {\n    mov rax, " tb-append uncaught-entry tb-dec
        "\n    jmp rax\n} ;\nnoreturn\nimport stdlib.sl\n" tb-append
        # (quiet: the stdlib's exit under the session's is no news)
        tail-quiet 1 !
        ct-tb s + ct-tb-n @ s - "<eval>" lib-compile 2drop
        tail-quiet 0 !
        ct-tb-n s !
    end
    source-embed dup 0 > if
        2 syscall.dup
        "/dev/null" drop 1 0 syscall.open
        let ea en saved null in
            null 0 >= if null 2 syscall.dup2 drop null syscall.close drop end
            # (with the optimizer's passes, as an eval's text: a loop's index
            # is read by an op, so its code is not written as it is read)
            ev-plain 0 !
            ea en "<host>" lib-compile 2drop
            ev-plain 1 !
            saved 0 >= if saved 2 syscall.dup2 drop saved syscall.close drop end
        end
    else
        2drop
    end
    word-table dup if
        dup @ swap 8 + swap
        ct-tb-n @
        let w k s in
            k for
                w k r@ - NameAt.[]
                let r:NameAt in
                    # (a name the session has, the stdlib's, is the same
                    # word: the table gives the program's other words, as
                    # libl2 takes it for the names it does not know)
                    r.name@ r.name_len@ find-name 0 == if
                        ":asm " tb-append r.name@ r.name_len@ tb-append " {\n    mov rax, " tb-append
                        r.at@ tb-dec "\n    call rax\n} ;\n" tb-append
                    end
                end
            end
            nwords @
            ct-tb s + ct-tb-n @ s - "<host>" lib-compile 2drop
            ct-tb-n s !
            # (and one an eval defines again, an import of the file the
            # program had it from, replaces it without a notice)
            let first in
                nwords @ first - for
                    dict first r@ + 1 - Entry.[] quiet-def
                end
            end
        end
    else
        drop
    end
    ev-failed 0 !
end

# ---- What eval'd code has open ---------------------------------------------
#
# A failed eval, and one that ended by exit, leaves its tries, finally parts,
# defers, arena-scopes and the generator it was in open: a throw of the next
# eval would go on in the ended one's code.  The cells of the session's thread
# block that hold them (core.sl's header; except.sl's block at TLS_EXC) are
# kept before an eval and put back after it.

const EXC_BLOCK 12288       # TLS_EXC
const EXC_FINALLY 12312     # TLS_EXC + 24
const EXC_RECS_END 43040    # past the last record
const DSTACK_BOUNDS 49408   # TLS_DSTACK

struct OpenMarks
    field tries ptr
    field defers ptr
    field arena ptr
    field gen ptr
    field finally ptr
    field low ptr           # the data stack's bounds
    field top ptr
end

[* | marks:OpenMarks] -> [*]
word open-marks
    ct-tries-at
    let m:OpenMarks t in
        t 0 == if m OpenMarks.size 0 memset_bytes ret end
        t 16 + @ m.tries! t 24 + @ m.defers! t 32 + @ m.arena! t 56 + @ m.gen!
        t EXC_FINALLY + @ m.finally!
        t DSTACK_BOUNDS + dup @ m.low! 8 + @ m.top!
    end
end

# The list of except.sl's records in the cell cut back to the one at to, the
# others put on the free list.
[*, t:any, cell:any | to:any] -> [*]
word recs-back
    let t cell to in
        while
            cell @
            dup to != if
                dup t EXC_BLOCK + > swap t EXC_RECS_END + < and
            else
                drop 0
            end
        do
            cell @
            dup 64 + @ cell swap !
            dup 64 + t EXC_BLOCK + @ !
            t EXC_BLOCK + swap !
        end
        cell to !
    end
end

[* | marks:OpenMarks] -> [*]
word open-back
    ct-tries-at
    let m:OpenMarks t in
        t 0 == if ret end
        t t 16 + m.tries@ recs-back
        t t EXC_FINALLY + m.finally@ recs-back
        t 24 + m.defers@ ! t 32 + m.arena@ ! t 56 + m.gen@ !
        t DSTACK_BOUNDS + dup m.low@ ! 8 + m.top@ !
    end
end

# What compile-time code running keeps count of (an error leaves it in the
# middle: the words running, their arguments, bindings and handlers); put
# back when a compile fails.
struct CtMarks
    field calls int
    field frames int
    field floor int
    field binds int
    field saves int
    field args int
    field emitted int
    field direct int
    field handlers int
    field left_out int
    field caught int
    field off int
    field event ptr
end

[* | marks:CtMarks] -> [*]
word ct-marks
    let m:CtMarks in
        ct-calls @ m.calls! cs-n @ m.frames! ct-cfloor @ m.floor!
        ct-bind-n @ m.binds! ct-save-n @ m.saves! ct-args @ m.args!
        ct-eb-base @ m.emitted! emit-direct @ m.direct!
        ev-run-n @ m.handlers! ev-excl-n @ m.left_out! ev-jb-on @ m.caught!
        events-off @ m.off! ev-map @ m.event!
    end
end

[* | marks:CtMarks] -> [*]
word ct-back
    let m:CtMarks in
        ct-calls m.calls@ ! cs-n m.frames@ ! ct-cfloor m.floor@ !
        ct-bind-n m.binds@ ! ct-save-n m.saves@ ! ct-args m.args@ !
        ct-eb-base m.emitted@ ! emit-direct m.direct@ !
        ev-run-n m.handlers@ ! ev-excl-n m.left_out@ ! ev-jb-on m.caught@ !
        events-off m.off@ ! m.event@ ev-map!
    end
end

# The parser's state: what an error leaves in the middle (the blocks, scopes,
# loops and locals open, the definition read, the text), and how many rows
# the tables of what was read have; put back when an eval fails.

const PARSE_CELLS 158       # room for parse-cells' cells

# The cell kept at buf, or put back from it.
[*, buf:ptr, cell:any | keep:a] -> [*, buf:ptr | keep:a]
word parse-cell
    let buf cell keep in
        keep if buf cell @ ! else cell buf @ ! end
        buf 8 + keep
    end
end

# Each cell of the state kept in buf (keep 1), or put back from it (0).
[*, buf:ptr | keep:any] -> [*]
word parse-cells
    # (where it reads)
    cur swap parse-cell src-end swap parse-cell lineno swap parse-cell file swap parse-cell
    tok swap parse-cell tok-len swap parse-cell tok-line swap parse-cell tok-pc swap parse-cell
    mdepth swap parse-cell mfloor swap parse-cell lexscan swap parse-cell
    # (the definition and its locals, labels and macros)
    cur-def swap parse-cell in-rword swap parse-cell defining swap parse-cell cur-mac-n swap parse-cell
    mb-live swap parse-cell nlocals swap parse-cell floor swap parse-cell lab-n swap parse-cell
    lab-floor swap parse-cell lab-x swap parse-cell lst-n swap parse-cell tail-n swap parse-cell
    prio swap parse-cell prio-set swap parse-cell last-entry swap parse-cell pres swap parse-cell
    # (its blocks, loops and scopes)
    ctl-n swap parse-cell ctl-base swap parse-cell blk-type swap parse-cell wdepth swap parse-cell
    bw-n swap parse-cell dfr-n swap parse-cell dsc-n swap parse-cell dsc-word swap parse-cell
    dfb-n swap parse-cell dfr-rep swap parse-cell dfr-end swap parse-cell dfr-ctl swap parse-cell top-ctl swap parse-cell
    top-eval swap parse-cell top-cnt swap parse-cell
    # (its loops as the code's reader knows them, and the copies of inline
    # words)
    li-n swap parse-cell li-floor swap parse-cell li-dflr swap parse-cell li-svn swap parse-cell
    li-nlab swap parse-cell li-lflr swap parse-cell li-rd swap parse-cell li-unk swap parse-cell
    li-dead swap parse-cell li-used swap parse-cell li-kept swap parse-cell inl-on swap parse-cell
    inl-end swap parse-cell inl-wd swap parse-cell inl-dep swap parse-cell cli-n swap parse-cell
    cli-floor swap parse-cell cli-kept swap parse-cell
    # (compile-time code being compiled, macros running, a word read again)
    ct-target swap parse-cell cgf-n swap parse-cell cgf-floor swap parse-cell
    cg-labfloor swap parse-cell cg-lfixfloor swap parse-cell cg-nlab swap parse-cell cg-nlfix swap parse-cell
    ct-cur-rec swap parse-cell ct-reread swap parse-cell ct-plain swap parse-cell ct-rtstr swap parse-cell
    rw-off swap parse-cell rw-freezing swap parse-cell opt-mprev swap parse-cell pg-reading swap parse-cell
    lg-mute swap parse-cell lg-start swap parse-cell lg-npend swap parse-cell lg-lim swap parse-cell
    lg-gn swap parse-cell nctx swap parse-cell xa-n swap parse-cell ctb-n swap parse-cell
    xp-n swap parse-cell cx-n swap parse-cell eo-n swap parse-cell xm-on swap parse-cell
    emit-src swap parse-cell ad-cur swap parse-cell xm-tkn swap parse-cell
    ns-on swap parse-cell alias swap parse-cell alias-len swap parse-cell md-pend-n swap parse-cell
    md-q-n swap parse-cell md-inl swap parse-cell
    # (rows by entry, which the next definitions take, by name or by place
    # in the text: a word of one literal, a const's or an :asm word's text,
    # a word's old name, a word without its body, what made it, its tags;
    # modifiers, imports and their modules, what a macro's text was made of)
    # (and the names a match tests that are defined later)
    mlate-n swap parse-cell bss-set swap parse-cell
    # (how far the words made when they are used were looked for)
    sw-from swap parse-cell sw-askn swap parse-cell sw-askd swap parse-cell
    mlit-n swap parse-cell ds-n swap parse-cell na-n swap parse-cell sbo-n swap parse-cell
    pm-mkn swap parse-cell md-tags-n swap parse-cell md-n swap parse-cell nedges swap parse-cell
    ns-nunits swap parse-cell ns-nskip swap parse-cell embeds swap parse-cell embeds-n swap parse-cell
    cimp-n swap parse-cell cel-n swap parse-cell
    # (stack effects given, handlers of events, control words overridden)
    neffs swap parse-cell nsubs swap parse-cell ovr-pend swap parse-cell
    ty-last swap parse-cell ty-last-n swap parse-cell ty-last-f swap parse-cell
    md-bodies-n swap parse-cell md-redef-n swap parse-cell
    md-tags swap parse-cell md-tags-cap swap parse-cell
    # (texts registered as source, and the words of them)
    rs-nregs swap parse-cell rg-n swap parse-cell
    rwp-n swap parse-cell xm-n swap parse-cell xr-n swap parse-cell ft-expn swap parse-cell
    2drop
end

# ---- An eval ---------------------------------------------------------------

# The text compiled into memory, run its
# code (its top-level runs, in order); flag 0 when an error ended it (run
# 0), what it had made undone.
[*, a:any, n:int, name-a:any | name-n:any] -> [*, run:any | bool]
word lib-compile
    ev-flen swap ! ev-fname swap ! ev-n swap ! ev-a swap !
    ev-mark
    ev-plain @ rc-off swap !
    OpenMarks.size halloc CtMarks.size halloc ev-before ev-snap let m cm b s in
        m open-marks cm ct-marks
        lib-compiling @
        lib-compiling 1 !
        1 lib-guard
        &lib-compile-body lib-try
        0 lib-guard
        rot lib-compiling swap !
        dup if
            ev-failed 0 !
        else
            m open-back
            ev-rollback
            b ev-before-back
            cm ct-back
            s 0 ev-release
            ev-failed 1 !
        end
        m hfree cm hfree b hfree s hfree
    end
end

global m-nfiles         # what there was before the text: files,
global m-nstructs       # structs and their fields,
global m-nfields
global m-npacks         # language packs
global m-nfmt           # calls with a literal format (l2s_fmt.sl)
global m-nexits         # returns with an error (err-exits)
global m-njit           # the :asm words assembled for compile-time code,
global m-ct-failed      # the bodies whose compile failed
global m-rc-cur         # and the definition being read

# What there is before the text, kept.
[*] -> [*]
word ev-mark
    text-floor nwords @ ! m-nstrings nstrings @ ! m-nbss nbss @ ! m-on on @ !
    m-nflt flt-n @ !
    m-ctdata ct-data-n @ ! m-ctbss ct-bss-n @ ! m-ctpre ct-pre-n @ !
    ct-pre-n @ out-pre-floor! ct-data-n @ out-data-floor! ct-bss-n @ out-bss-floor! njit @ out-jit-floor!
    m-nrefs nrefs @ ! m-ncalls ncalls @ ! m-nalias nalias @ !
    rc-cur @ m-rc-cur!
    nfiles @ m-nfiles! sr-n @ m-nstructs! sf-n @ m-nfields! lp-n @ m-npacks! fv-n @ m-nfmt! err-exits-n @ m-nexits!
    njit @ m-njit! ct-failed-n @ m-ct-failed!
    ev-rules @ ev-rules-free 1 ev-rules! 0 ev-cells! 0 ev-names! ct-free @ ev-ct-from!
end

# A copy of the rules (rw-keep's; 0 and 1: none) let go of.
[* | rules:any] -> [*]
word ev-rules-free dup 1 > if hfree else drop end end

# The parser's state and the tables' rows now (halloc'd): how many kinds and
# effects given to names, whether compile-time code's memory is made and how
# many labels are placed in it, the block openers named and
# the copies of the rules, then parse-cells'.
[*] -> [* | before:ptr]
word ev-before
    # (its kinds, and what rules begin with, are not a text's)
    kd-init rw-init
    PARSE_CELLS 6 + 8 * halloc
    let b in
        b kd-n @ ! b 8 + ks-n @ ! b 16 + asm-ready @ ! b 24 + nsyms @ ! b 32 + bo-count ! b 40 + rw-copies @ !
        b 48 + 1 parse-cells
        b
    end
end

# As they were.
[* | before:ptr] -> [*]
word ev-before-back
    let b in
        b @ kd-cut b 8 + @ ks-cut
        # (the labels placed: the runtime's own stay)
        b 16 + @ if nsyms b 24 + @ ! end
        b 32 + @ bo-cut b 40 + @ rw-copies-cut
        nsubs @
        b 48 + 0 parse-cells
        # (a `priority` that no definition followed is not the next text's)
        prio 0 ! prio-set 0 !
        # (what is known of the events the handlers want)
        nsubs @ != if 1 sub-gen+! end
        # (a definition read among another's modifiers has tables of its own)
        md-pend0 @ if md-pend md-pend0 @ ! md-q md-q0 @ ! end
    end
end

# The cells of the list as they were (the latest change first).
[* | cells:CtList] -> [*]
word ev-cells-back
    let l:CtList in
        l 0 == if ret end
        l.count@ 2 / for
            l r@ 1 - 2 * 1 + list-at Value.payload@ l r@ 1 - 2 * list-at Value.payload@ swap !
        end
    end
end

# The returns with an error from n on are no more (a text that failed).
[* | n:int] -> [*]
word err-exits-cut
    err-exits-n @ min let n in err-exits-n n ! err-exits-ok @ n > if n err-exits-ok! end end
end

# The files the failed eval imported (a later import reads them again), its
# structs, token hooks, rewrite rules, language packs and the macros' metadata
# (ct_store.sl's entries) undone.
[*] -> [*]
word ev-tables-rollback
    while sr-n @ m-nstructs @ > do
        sr-n sr-n @ 1 - ! late-gen 1 +!
        sr-n @ sr-ent dup StructRec.name@ over StructRec.name_len@ sr-bucket swap StructRec.prev@ !
    end
    sf-n m-nfields @ !
    # (where their importers went on, in memory given back)
    imp-conts @ if
        m-nfiles @ imp-conts 8 + @ min nfiles @ imp-conts 8 + @ min
        let from to in imp-conts @ from cells + to from - cells 0 fill-bytes end
    end
    nfiles m-nfiles @ !
    # (the error may have come in a body read with the rules of its definition)
    0 rw-in
    ev-rules @ 1 > if ev-rules @ rw-back end
    ev-rules @ ev-rules-free 0 ev-rules!
    ev-cells @ ev-cells-back 0 ev-cells!
    lp-n m-npacks @ !
    m-nfmt @ fv-cut
    m-nexits @ err-exits-cut
end

# The text compiled (an error ends it: exit).
[*] -> [* | run:any]
word lib-compile-body
    top-cnt 0 !
    ndefs base-ndefs @ !
    pushed -1 !
    # (the text's definitions' ops, made as it is read, are its code once
    # it is read: the optimizer's passes over them, as over a program's)
    rc-ns 0 ! rc-from nwords @ !
    "default rel" say
    "section .text" say
    top-eval 1 !
    fv-done fv-n @ !
    ev-a @ ev-n @ ev-fname @ ev-flen @ compile-text
    top-eval 0 !
    compile-tail
    fv-nv @ if fv-define end
    dg-errs @ 0 > if dg-finish end
    # (the values of its matches' names defined after them)
    match-late-check
    eval-read
    # (checked before the code is written: a word an error's handler
    # defines (ct-recovery-resume) is written with the others)
    ev-reach
    dup ev-check-refs
    ev-check-taints
    err-exits-ready
    m-on @ rc-assemble-at rc-off 0 !
    # (what the checks of the words' ops told: a pure word that is not)
    dg-errs @ 0 > if dg-finish end
    # (each text is assembled on its own: its labels are no other's)
    m-on @ il-alias il-nn 0 ! il-vn 0 !
    text-floor @ rename-labels-from
    put-err-exits
    ev-epilogue
    ev-assemble
    ev-commit
end

# The words the text named and nothing defined: errors.
[* | all:any] -> [*]
word ev-check-refs
    nrefs @ m-nrefs @ - for
        nrefs @ r@ - refs entry
        let e:Ref in
            e.why@ 3 >= if 0 else e.name@ e.name_len@ find-name
            dup 0 != if
                Entry.kind@ dup 1 == swap 5 == or e.why@ 1 == or
            else
                drop 1
            end
            end
            if e ref-unknown end
        end
    end
    # (a pointer to a compile-only word in a word the top-level code
    # reaches, as l2s's check-refs for the words main reaches; in the
    # text's words, which have no code to point at, any)
    if 0 else m-nrefs @ end
    let i in
        while i nrefs @ < do
            i refs entry
            let e:Ref in
                e.why@ 2 == e.by@ 0 != and if
                    reached e.by@ entry-no + u8@ i m-nrefs @ >= or if
                        dg-emit e.by@ !
                        dg-col e.col@ ! dg-len 1 ! dg-line e.line@ !
                        ct-tb-n @
                        let s in
                            "[emission-compile-only-word] word '" tb-append e.name@ e.name_len@ tb-append
                            "' is compile-time only and cannot be used at runtime" tb-append
                            s tb-take str-text 0 0 e.file@ e.line@ fail-at
                        end
                    end
                end
            end
            1 i+!
        end
    end
end

# The words the text's top-level code reaches, marked in reached: the
# text's; all the session's (all: 1) when an earlier text's word uses a
# compile-only word (libl2's eval finds that when the word runs).
[*] -> [* | all:any]
word ev-reach
    text-floor @
    text-floor @ for
        taints text-floor @ r@ - Taint.[] Taint.has@ if drop 0 end
    end
    dup if
        m-nrefs @ for
            m-nrefs @ r@ - refs entry dup Ref.why@ 2 == swap Ref.by@ 0 != and if drop 0 end
        end
    end
    dup if m-ncalls @ else 0 end
    let base cbase in
        reached base + nwords @ base - 0 memset_bytes
        top-cnt @ for
            top-list @ top-cnt @ r@ - 8 * + @ entry-no reached + 1 u8!
        end
        1
        let more in
            while more do
                0 more!
                cbase
                let i in
                    while i ncalls @ < do
                        cl-tab i CallSite.[]
                        let s:CallSite in
                            s.by@ as Entry entry-no dup base >= if reached + u8@ else drop 0 end if
                                s.name@ s.name_len@ find-name
                                let t in
                                    # (an immediate word ran as the text was read: no
                                    # call, but its address, as in reach-call)
                                    t 0 != and-if t entry-no base >= t Entry.flags@ 0x1000001 band 1 != and end if
                                        reached t entry-no + u8@ not if
                                            reached t entry-no + 1 u8! 1 more!
                                        end
                                    end
                                end
                            end
                        end
                        1 i+!
                    end
                end
            end
        end
        base 0 ==
    end
end

# The words the top-level code reaches (ev-reach) that use a compile-only
# word: errors, as l2s's for the words main reaches.
[* | all:any] -> [*]
word ev-check-taints
    if 0 else text-floor @ end
    let i in
        while i nwords @ < do
            taints i Taint.[]
            let t:Taint in
                t.has@ and-if reached i + u8@ end if
                    t.name@ t.name_len@ find-name
                    let c in
                        c 0 == or-if taints c entry-no Taint.[] Taint.has@ not end if
                            dict i Entry.[] taint-pre-refs
                            ct-tb-n @
                            let s in
                                dg-emit dict i Entry.[] !
                                dg-col t.col@ ! dg-len 1 ! dg-line t.line@ !
                                t.via@ if dg-len t.via@ WordRun.len@ ! t t.via@ via-note end
                                "[emission-compile-only-word] word '" tb-append t.name@ t.name_len@ tb-append
                                "' is compile-time only and cannot be used at runtime" tb-append
                                s tb-take str-text 0 0 t.file@ t.line@ fail-at
                            end
                        end
                    end
                end
            end
            1 i+!
        end
    end
end

# The text's string and float literals, for .data.
[*] -> [*]
word ev-put-literals
    nstrings @ m-nstrings @ - for
        nstrings @ r@ -
        let k in
            "S" put k put-dec ": db " put
            k strings entry dup Text.at@ swap Text.len@
            let a n in
                n for
                    a n + r@ - u8@ put-dec "," put
                end
            end
            "0" say
        end
    end
    # (the text's float literals: those of earlier texts are assembled)
    flt-n @ m-nflt @ - for
        flt-n @ r@ -
        let i in
            "flt_" put i put-dec ": dq " put flt-tab @ i 8 * + @ put-hex nl
        end
    end
end

# The labels of the externs whose address (&NAME) the text takes: one an
# earlier text wrote is written again.
[*] -> [*]
word ev-extern-labels
    nwords @ for i in
        dict i Entry.[]
        let e:Entry in
            e extern-label? e.flags@ 0x1000000 band and if
                e.name@ e.name_len@ put-name ":" say
                pushed -1 !
                e put-extern-call
                "    ret" say
                e.flags@ 0x1000000 bnot band e.flags!
            end
        end
    end
end

# After the text's words: the syscall word (the first time), the run
# label (a call of each top-level run), the text's strings, data and bss.
[*] -> [*]
word ev-epilogue
    prog-mode @ not if asm-place end
    "section .text" say
    syscall-put @ not if put-syscall syscall-put 1 ! end
    ev-seq ev-seq @ 1 + !
    "__l2s_run_" put ev-seq @ put-dec ":" say
    top-cnt @ for
        top-list @ top-cnt @ r@ - 8 * + @
        "    call " put dup Entry.name@ swap Entry.name_len@ put-name nl
    end
    "    ret" say
    # (the text's aliases, clones' and renamed words' names: of entries it
    # wrote; a jump to the entry's label, the in-memory assembler's equ
    # being a number's)
    nalias @ m-nalias @ - for
        aliases nalias @ r@ - LabelAlias.[]
        dup LabelAlias.entry@ Entry.label@ m-on @ < if drop else
        let al:LabelAlias in
            al.name@ str-text put-name ":" say "    jmp " put
            obuf @ al.entry@ Entry.label@ +
            let p in
                while p u8@ ':' != do
                    p u8@ emit 1 p+!
                end
            end
            nl
        end
        end
    end
    ext-ptr if 0 ext-ptr! ev-extern-labels end
    "section .data" say
    ev-put-literals
    # (the text's matches' names defined after them: the values; their
    # numbers are not given again, so an earlier text's labels stay apart)
    mlate-n @ mlate-from @ - for
        mlate-n @ r@ -
        let i in
            "__l2s_mv" put i put-dec ": dq " put mlate @ i LateName.[] LateName.value@ put-hex nl
        end
    end
    mlate-from mlate-n @ !
    # (compile-time code's data and bss: those in compile-time memory, which
    # the code shares; a program's own copy in program mode)
    prog-mode @ if ct-data m-ctdata @ + ct-data-n @ m-ctdata @ - put end
    "section .bss" say
    nbss @ m-nbss @ - for
        nbss @ r@ -
        "alignb 16" say
        "bss_list_" put dup put-dec ": resq " put bss entry @ 1 + put-dec nl
    end
    # (the runtime's sizes, for code that names them: a %define makes the
    # assembler read each line for it)
    ct-pre-n @ m-ctpre @ > obuf @ m-on @ + on @ m-on @ - "_BYTES" has-text? or
    prog-mode @ if ct-bss m-ctbss @ + ct-bss-n @ m-ctbss @ - "_BYTES" has-text? or end if
        "%define DSTK_BYTES 8388608" say
        "%define RSTK_BYTES 8388608" say
        "%define PRINT_BUF_BYTES 128" say
    end
    ct-pre-n @ m-ctpre @ > if
        "section .text" say
        ct-pre m-ctpre @ + ct-pre-n @ m-ctpre @ - put
        "section .bss" say
    end
    prog-mode @ if ct-bss m-ctbss @ + ct-bss-n @ m-ctbss @ - put end
end

# The text's data stack the one its code runs on, its top where the
# eval's code started (the caller's values under it not counted), as
# libl2's eval's code sees its VM's stack: depth counts from there.  Each
# lea of dstack_top or dstack is a mov from a cell in reach of the code
# (ev-base-cell), l2s_evbase or l2s_ds, which lib-run sets; of
# list_capture_stack (the brk heap's floor) from l2s_list_cap_stack, the
# program's.
[*, a:any | n:int] -> [*]
word ev-depth-base
    let ta tn in
        ta tn + 12 - ta
        let last p in
            while p last <= do
                p "[rel dstack]" drop 12 memeq if
                    p ta "l2s_ds" ev-stack-ref
                else
                    p 16 + ta tn + <= and-if p "[rel dstack_top]" drop 16 memeq end if
                        p ta "l2s_evbase" ev-stack-ref
                    end
                    p 24 + ta tn + <= and-if p "[rel list_capture_stack]" drop 24 memeq end if
                        p ta "l2s_list_cap_stack" ev-stack-ref
                    end
                end
                1 p+!
            end
        end
    end
end

# The operand at at ([rel dstack...]) the cell's name, its lea a mov
# (the names as long as those they replace).
[*, at:any, start:any, name:any | n:int] -> [*]
word ev-stack-ref
    let at start na nn in
        at
        while dup start > and-if dup 1 - u8@ '\n' != end do 1 - end
        while dup at < and-if dup u8@ 33 < end do 1 + end
        let q in
            q "lea " drop 4 memeq not if ret end
            q "mov" drop 3 memmove
        end
        at 5 + na nn memmove
    end
end

# The eval's text assembled into the code region, its labels kept.
[*] -> [* | run:any]
word ev-assemble
    obuf @ m-on @ + on @ m-on @ - ev-depth-base
    ev-place
end

[*] -> [* | run:any]
word ev-place
    obuf @ m-on @ + on @ m-on @ -
    code-next @ code-end code-next @ -
    oa-resolver @
    let ta tn org room ores in
        oa-resolver &lib-resolve !
        # (L2S_EVAL_ASM set: the assembly written to stderr)
        ev-asm-out @ if 2 ta tn write-all end
        ta tn org org room oa-flat
        oa-resolver ores !
        dup 0 == if
            drop
            oa-free
            ct-tb-n @
            let s in
                "[error] eval: the code cannot be assembled: " tb-append
                oa-why @ dup strlen tb-append
                s tb-take str-text l2s-die
            end
        end
        st-harvest
        # (where its data start: after its code)
        oa-tend @ ev-code-end!
        ct-tb-n @
        let len s in
            "__l2s_run_" tb-append ev-seq @ tb-dec
            0 0 ct-tb s + ct-tb-n @ s - 0 oa-sym-look
            ct-tb-n s !
            dup 0 < if drop 0 else oa-addr end
            # (the assembler's buffers kept for the next eval)
            len code-take drop
        end
    end
end

# The eval's words placed: their labels are no longer in the output
# (it starts again where the eval's did; -2: written once, see ct-code-of).
[*] -> [*]
word ev-commit
    nwords @ text-floor @ - for
        dict nwords @ r@ - Entry.[] -2 Entry.label!
    end
    on m-on @ !
    pushed -1 !
    top-cnt 0 !
end

# A definition the failed eval made taken out of its hash chain,
# its name's definition chosen again.
[* | entry:Entry] -> [*]
word ev-unlink
    dup Entry.name@ over Entry.name_len@ bucket
    let e:Entry b in
        b @ e == if
            b e.next@ !
        else
            b @
            let p:Entry in
                while p 0 != do
                    p.next@ e == if
                        e.next@ p.next!
                        0 p!
                    else
                        p.next@ p!
                    end
                end
            end
        end
        e.name@ e.name_len@ reselect
    end
end

# The table's records of that size from one number to another, zeros.
[*, table:any, from:any, to:any | size:any] -> [*]
word rows-clear
    let t a b size in a size * t + b a - size * 0 fill-bytes end
end

# The entries of those numbers cleared, with what the tables by entry keep
# of them: the next words take their places (one left selected would be
# found as its own earlier definition).
[*, from:int | to:int] -> [*]
word entries-clear
    let lo hi in
        dict lo hi Entry.size rows-clear
        taints lo hi Taint.size rows-clear
        irecs lo hi SelfCall.size rows-clear
        lw-tab lo hi Def.size rows-clear
        fx-tab lo hi FxRec.size rows-clear
        own-tab lo hi 8 rows-clear
        lo reached + hi lo - 0 fill-bytes
        # (a const's kind, what its calls move the return stack by, its
        # inputs' and outputs' kinds)
        kc-tab @ lo hi kc-tabc @ min lo max 8 rows-clear
        li-rfx @ lo hi li-rcap @ min lo max RstackMove.size rows-clear
        hi ft-tabc @ min lo - 0 max for i in ft-tab @ lo i + FloatSig.[] FloatSig.sig@ sig-free end
        ft-tab @ lo hi ft-tabc @ min lo max FloatSig.size rows-clear
        # (what an :asm word declares)
        ad-tab @ lo hi ad-cap @ min lo max 8 rows-clear
        at-tab @ lo hi at-cap @ min lo max 8 rows-clear
        at-warmed @ lo 1 + > if lo 1 + at-warmed! end
    end
end

# The calls with a literal format from the n-th on are gone.
[* | n:int] -> [*]
word fv-cut
    let n in
        while fv-n @ n > do
            fv-n fv-n @ 1 - !
            fv-n @ fv-rec let r:FormatCall in
                r.shown@ if fv-nv fv-nv @ 1 - ! end
                r.args@ dup if hfree else drop end r.kinds@ dup if hfree else drop end
                0 r.args! 0 r.kinds! 0 r.own!
            end
        end
        fv-done @ n > if fv-done n ! end
    end
end

# The references from the n-th on are gone, with the data op-unsupported-ref
# kept for theirs.
[* | n:int] -> [*]
word refs-cut
    let n in
        while nrefs @ n > do
            nrefs nrefs @ 1 - !
            nrefs @ refs entry let e:Ref in e.why@ 3 == if e.data@ hfree 0 e.data! end end
        end
        nrefs n !
    end
end

# What the failed eval made undone, the parser's state as before it.
[*] -> [*]
word ev-rollback
    nwords @ text-floor @ - for
        dict text-floor @ r@ + 1 - Entry.[] ev-unlink
    end
    text-floor @ nwords @ entries-clear
    nwords text-floor @ !
    ev-names @ names-back 0 ev-names!
    nstrings m-nstrings @ ! nbss m-nbss @ ! on m-on @ !
    flt-n m-nflt @ !
    ct-data-n m-ctdata @ ! ct-bss-n m-ctbss @ ! ct-pre-n m-ctpre @ !
    data-done @ m-ctdata @ > if data-done m-ctdata @ ! end
    bss-done @ m-ctbss @ > if bss-done m-ctbss @ ! end
    m-nrefs @ refs-cut ncalls m-ncalls @ ! nalias m-nalias @ !
    ev-tables-rollback
    # (known by their entries and bodies, whose places the next eval's take)
    njit m-njit @ ! ct-failed-n m-ct-failed @ !
    ev-rc-rollback
    dg-errs 0 ! dg-warns 0 ! dg-n 0 !
    mdepth 0 ! mfloor 0 ! ctl-n 0 ! ctl-base 0 ! 0 dfr-ctl!
    cur-def 0 ! in-rword 0 ! wdepth 0 ! lst-n 0 ! tail-n 0 !
    top-ctl 0 ! top-eval 0 ! top-cnt 0 !
    prio 0 ! prio-set 0 ! last-entry 0 ! pres 0 !
    pushed -1 !
    ct-sp ct-stack ! ct-floor ct-stack !
    ct-rp ct-rstack ! ct-lp ct-lstack !
    file 0 !
end

# The ops of the definitions the failed eval made dropped (their
# entries are the next eval's), the definition being read none.
[*] -> [*]
word ev-rc-rollback
    # (the ops of the definition the error came in, and of those it is in,
    # when none was being read before the text)
    m-rc-cur @ 0 == rc-cur @ 0 != and if
        rc-ops @ hfree
        rc-sp @ for rc-stk @ r@ 1 - OpenCode.[] OpenCode.ops@ hfree end
    end
    rc-off 0 ! rc-ns 0 ! rc-cur 0 ! rc-sp 0 ! rc-mute 0 ! 0 ic-n! obuf code !
    rc-isp 0 ! rc-sfx 0 ! rc-dep 0 !
    text-floor @
    let i in
        while i rc-dcap @ < do
            rc-defs @ i CodeOps.[]
            dup CodeOps.at@ dup if hfree else drop end
            dup 0 CodeOps.at! 0 CodeOps.count!
            1 i+!
        end
        rc-info @ if
            text-floor @ i!
            while i rc-icap @ < do
                rc-info @ i 8 * + 0 !
                1 i+!
            end
        end
    end
end

# ---- An eval's top-level code given back -----------------------------------
#
# An eval's top-level code is a word of its own (__l2s_top_N): its entry,
# its ops' records and its code stayed after it ran, about 1 KB an eval.
# When the text read nothing that may outlive it (kept-n: no definition,
# declaration, import, directive or compile-time call; no string, data,
# float, alias, symbol or macro expansion) and nothing was added after it
# by the time its code returned (a nested eval keeping what it made: the
# tables are given back from their ends), its top-level words, their
# records, its text and its code are given back: the next eval's take
# their places.  Nothing else can point into them: the code is the top
# level's, which only its own run called, and its words have no names a
# text can use.

# The tables' sizes.
struct Snap
    # (the ones ev-reclaim gives back first)
    field nwords int
    field lg_n int
    field ncalls int
    field nrefs int
    field code_next ptr
    field nfiles int
    field src_free ptr
    field ct_free ptr
    # (the ones that tell whether it can)
    field kept_n int
    field nstrings int
    field nbss int
    field nalias int
    field flt_n int
    field ct_data_n int
    field ct_bss_n int
    field ct_pre_n int
    field st_n int
    field syscall_put int
    field mt_n int
    field ds_n int
    field ndefs int
    field data_next ptr
    field top_n int         # the top-level words read
    # (the tokens' positions and the texts injected at them, given back too)
    field tok_count int
    field ptop_n int
    # (what ev-undo-run needs only)
    field nstructs int
    field nfields int
    field npacks int
    field nfmt int
    field nexits int
    field njit int
    field nfailed int       # ct-failed-n
    # (what ev-release needs only)
    field pool_free ptr
    field lg_mtn int
    field ct_nlocs int
    field ains_n int
    field ao_n int
    field ao_lo ptr
    field ao_hi ptr
    field so_used int
    field labels int
    field pv_lab int
    field ssa_next int
    field ready int         # asm-ready
    field ran int           # ct-ran-n, ct-asm-n and ct-held-n
    field ran_asm int
    field held int
    field rules ptr         # ev-rules and ev-cells once the text is read
    field cells ptr
    field names ptr         # ev-names then
    field code_end ptr      # ev-code-end then
    field heap_next ptr     # where the memory that compile-time code maps goes on (cth-next)
end

# Those now (halloc'd).
[*] -> [* | snap:Snap]
word ev-snap
    Snap.size halloc
    let b:Snap in
        nwords @ b.nwords! lg-n @ b.lg_n! ncalls @ b.ncalls! nrefs @ b.nrefs!
        code-next @ b.code_next! nfiles @ b.nfiles! src-free @ b.src_free! ct-free @ b.ct_free!
        kept-n @ b.kept_n! nstrings @ b.nstrings! nbss @ b.nbss! nalias @ b.nalias! flt-n @ b.flt_n!
        ct-data-n @ b.ct_data_n! ct-bss-n @ b.ct_bss_n! ct-pre-n @ b.ct_pre_n!
        st-n @ b.st_n! syscall-put @ b.syscall_put! mt-n @ b.mt_n! ds-n @ b.ds_n! ndefs @ b.ndefs!
        data-next @ b.data_next! top-n @ b.top_n!
        tok-count @ b.tok_count! ptop-n @ b.ptop_n!
        sr-n @ b.nstructs! sf-n @ b.nfields! lp-n @ b.npacks! fv-n @ b.nfmt! err-exits-n @ b.nexits! njit @ b.njit! ct-failed-n @ b.nfailed!
        pool-free @ b.pool_free! lg-mtn @ b.lg_mtn! ct-nlocs @ b.ct_nlocs! ains-n @ b.ains_n!
        ao-n @ b.ao_n! ao-lo @ b.ao_lo! ao-hi @ b.ao_hi! so-used @ b.so_used! labels @ b.labels! pv-lab @ b.pv_lab! ssa-next @ b.ssa_next!
        cth-next @ b.heap_next!
        asm-ready @ b.ready! ct-ran-n @ b.ran! ct-asm-n @ b.ran_asm! ct-held-n @ b.held! 0 b.rules! 0 b.cells! 0 b.names!
        b
    end
end

# The cells from a to end are those from b on.
[*, a:any, b:any | end:any] -> [* | bool]
word snap-same?
    let a b e in
        while a e < do
            a @ b @ != if 0 ret end
            8 a+! 8 b+!
        end
        1
    end
end

# The words of struct fields that compile-time code ran (sw-lates), made since its memory
# ended at that address, gone: their names
# and bodies are in what is given back.
[* | from:ptr] -> [*]
word sw-lates-cut
    sw-lates @ 0 == if drop ret end
    let from in
        256 for i in
            sw-lates @ i 8 * +
            let at:ptr in
                begin
                    at @ as Entry let e:Entry in
                        e not if break end
                        e.name@ from >= if at e.next@ ! e hfree else e.next.addr at! end
                    end
                again
            end
        end
        late-gen 1 +!
    end
end

# The eval's top-level words and what they took given back, when its
# text read nothing else (before: the snapshot from before it, read: from
# after it was read).
[*, before:Snap | read:Snap] -> [*]
word ev-reclaim
    let a:Snap b:Snap in
        # (not in compile-time code: the compile of another text is going on)
        ct-calls @ 0 != if ret end
        # (top-n counts its top-level words)
        a.kept_n.addr b.kept_n.addr a.top_n.addr snap-same? not if ret end
        # (its words are its top-level code's)
        b.nwords@ a.nwords@ - b.top_n@ a.top_n@ - != if ret end
        ev-snap
        let c in
            b c b.tok_count.addr snap-same? c hfree not if ret end
        end
        a.nwords@ b.nwords@
        let lo hi in
            hi lo - for dict lo r@ + 1 - Entry.[] ev-unlink end
            lo hi entries-clear
            # (the optimizer's ops of them)
            lo
            let i in
                while i hi < do
                    i rc-dcap @ < if
                        rc-defs @ i CodeOps.[]
                        dup CodeOps.at@ dup if hfree else drop end
                        dup 0 CodeOps.at! 0 CodeOps.count!
                    end
                    rc-info @ if i rc-icap @ < if rc-info @ i 8 * + 0 ! end end
                    rc-dl @ if i rc-dlcap @ < if
                        rc-dl @ i 8 * +
                        dup @ dup if hfree else drop end
                        0 !
                    end end
                    1 i+!
                end
            end
        end
        nwords a.nwords@ ! lg-n a.lg_n@ ! kd-notes-cut ncalls a.ncalls@ ! a.nrefs@ refs-cut
        ct-ran-n @ a.ran@ != if a.ct_free@ sw-lates-cut end
        code-next a.code_next@ ! nfiles a.nfiles@ ! src-free a.src_free@ ! a.ct_free@ ct-give-back
        # (the literal read last and the reader's record were the eval's)
        a.ptop_n@ ptop-drop
        a.nfmt@ fv-cut
        a.nexits@ err-exits-cut
        tok-count a.tok_count@ ! li-lit-tc -2 ! cli-lit-tc -2 ! pl-fr 0 !
    end
end

# ---- A failed eval's memory given back --------------------------------------
#
# What an eval that failed made is undone: its text, tokens, ops, compile-time
# values, code and data are the next one's to write over, from where they
# started.  Something made before it may point there only when compile-time
# code ran: it is looked for then (ev-pointed?), and everything stays when
# there is one, or when the code did what is seen nowhere (ct-held-n).  The
# code and data of an eval that ran stay when the host may have an address
# in them (ev-shows-code?, ev-strings-stay).

# The value is an address in what the eval made (from ev-from); not in its
# code, whose place compile-time code does not know.
[* | value:any] -> [* | bool]
word ev-between?
    ev-from @ let v b:Snap in
        # (not where its text starts, which is where one before it ends)
        v b.src_free@ > v src-free @ < and v b.pool_free@ >= v pool-free @ < and or
        v b.ct_free@ >= v ct-free @ < and or v b.data_next@ >= v data-next @ < and or
    end
end
global ev-from

# The first cell from there on whose value is from lo to before hi; to:
# none is.
[*, from:ptr:rdi, to:ptr:rsi, lo:int:rdx | hi:int:rcx] -> [* | at:ptr:rdi]
:asm cell-within {
    sub rcx, rdx
.next:
    cmp rdi, rsi
    jae .none
    mov rax, [rdi]
    sub rax, rdx
    cmp rax, rcx
    jb .found
    add rdi, 8
    jmp .next
.none:
    mov rdi, rsi
.found:
}
;

# A cell from there on holds such an address.
[*, from:ptr | to:ptr] -> [* | bool]
word cells-point?
    let p e in
        begin
            p e l2s-base @ dup 0x800000000 + cell-within p!
            p e >= if 0 ret end
            p @ ev-between? if 1 ret end
            8 p+!
        again
    end
end

# Where the memory starts that compile-time code maps.
[*] -> [* | at:ptr]
inline word cth-start l2s-base @ 0x39f800000 + end

# Where what stays of that memory ends when the eval is undone: where it ended
# before it, or where it ends now when something from before the eval points at
# what its compile-time code mapped.
[* | before:Snap] -> [* | at:ptr]
word ev-heap-end
    let b:Snap in
        b.heap_next@ dup 0 == if drop cth-start end cth-next @ let from to in
            to from <= if to ret end
            ct-heap b.ct_free@ from as int to as int cell-within b.ct_free@ < if to ret end
            asm-data-base 1056968 + b.data_next@ from as int to as int cell-within b.data_next@ < if to ret end
            # (looked at when it is little, as in ev-pointed?)
            from cth-start - 0x1000000 > if to ret end
            cth-start from from as int to as int cell-within from < if to else from end
        end
    end
end

# Something compile-time code had before the eval (its values, its
# variables, what it mapped up to there) points at something of the eval's.
[*, before:Snap | heap-end:ptr] -> [* | bool]
word ev-pointed?
    let b:Snap he in
        b ev-from!
        ct-heap b.ct_free@ cells-point? if 1 ret end
        # (from after the stacks of its :asm words, nothing of which is live)
        asm-data-base 1056968 + b.data_next@ cells-point? if 1 ret end
        cth-block @ if
            # (what it mapped: looked at when it is little)
            he cth-start - 0x1000000 > if 1 ret end
            cth-start he cells-point? ret
        end
        0
    end
end

# The text took an address in its code (&NAME, a quotation, an :asm body).
[* | before:Snap] -> [* | bool]
word ev-shows-code?
    let b:Snap in
        lg-full @ if 1 ret end
        nwords @ b.nwords@ - for i in
            dict b.nwords@ i + Entry.[] Entry.flags@ 16 band if 1 ret end
        end
        lg-buf b.lg_n@ +
        let o:LogOp in
            while o lg-buf lg-n @ + < do
                o.kind@ 12 == if 1 ret end
                LogOp.size o+!
            end
        end
        0
    end
end

# A number of the text's code (or a const it defines) may be an address of
# compile-time memory, which its compile-time code gave it: :asm code can.
[* | before:Snap] -> [* | bool]
word ev-told?
    let b:Snap in
        b ev-from!
        lg-full @ if 1 ret end
        nwords @ b.nwords@ - for i in
            dict b.nwords@ i + Entry.[] Entry.kind@ dup 1 == swap 4 == or if 1 ret end
        end
        lg-buf b.lg_n@ +
        let o:LogOp in
            while o lg-buf lg-n @ + < do
                o.kind@ 1 == if o.a@ dup ev-between? swap dup b.heap_next@ >= swap cth-next @ < and or if 1 ret end end
                LogOp.size o+!
            end
        end
        0
    end
end

# The place of the i-th literal of the kind ("S", "flt_"; 0: it is not
# placed).
[*, kind-addr:any, kind-n:any | i:int] -> [* | addr:ptr]
word literal-place
    ct-tb-n @
    let a n i s in
        a n tb-append i tb-dec
        ct-tb s + ct-tb-n @ s -
        ct-tb-n s !
        st-find not if drop 0 end
    end
end

# The literals of an eval that ran stay (the host may have a string's
# address), once each: the next text with one of them takes it.  The
# strings' text is read from there; ok 0: one is not placed.
[*, before:Snap, nstrings:any | nfloats:any] -> [* | ok:bool]
word ev-strings-stay
    let b:Snap ns nf in
        ns b.nstrings@ - for i in
            "S" b.nstrings@ i + literal-place
            let at in
                at 0 == if 0 ret end
                b.nstrings@ i + strings entry at Text.at!
            end
        end
        nf b.flt_n@ - for i in "flt_" b.flt_n@ i + literal-place 0 == if 0 ret end end
        ns b.nstrings! nf b.flt_n!
        1
    end
end

# The labels whose names are at mark and after it in compile-time memory
# gone (none before them was put past one), but those of what is at data and
# after it (0: none), which stay with names of their own.
[*, mark:ptr | data:any] -> [* | kept:bool]
word st-cut
    0
    let mark data kept in
        st-cap @ for i in
            st-tab @ i NameAt.[]
            let s:NameAt in
                s.name@ mark >= s.name@ ct-free @ < and if
                    data and-if s.at@ data >= s.at@ code-next @ < and end if
                        s.name_len@ halloc dup s.name@ s.name_len@ memmove s.name!
                        1 kept!
                    else
                        0 s.name! 0 s.name_len! 0 s.at! st-n st-n @ 1 - !
                    end
                end
            end
        end
        kept
    end
end

# What an eval that failed took given back (before: the snapshot from before
# it; ran?: its code ran, or some of it), when it is undone.
[*, before:Snap | ran?:any] -> [*]
word ev-release
    let b:Snap ran in
        # (not in compile-time code: the compile of another text is going on)
        # (nor with what compile-time code runs on, made once)
        ct-calls @ 0 != ct-held-n @ b.held@ != or asm-ready @ b.ready@ != or if ret end
        ran syscall-put @ b.syscall_put@ != and if ret end
        ct-ran-n @ b.ran@ != if
            cth-block @ if b ev-heap-end else 0 end let he in
                b he ev-pointed? if ret end
                # (what its compile-time code mapped, unless the host may have an address there)
                he if he cth-next @ < and-if ran not or-if b ev-told? not end end if he as int cth-next @ he - cth-give end end
            end
        end
        ran if
            # (its variables and literals stay, the next text with one of a
            # name or value takes it; its code when an address in it was
            # taken.  An eval this one ran in keeps them too)
            st-n @ b.st_n@ != and-if b.ct_free@ b.code_end@ st-cut end ev-code-stays @ or
            if ct-held-n 1 +! else code-next b.code_next@ ! end
            # (what its compile-time code has in memory, unless a number of its
            # code is an address there)
            data-next @ b.data_next@ != if
                b ev-told? if
                    ct-held-n 1 +!
                else
                    b.data_next@ data-next @ b.data_next@ - 0 fill-bytes data-next b.data_next@ !
                end
            end
        else
            b.data_next@ data-next @ b.data_next@ - 0 fill-bytes data-next b.data_next@ !
            code-next b.code_next@ ! syscall-put b.syscall_put@ !
        end
        # (the text's places and tokens)
        b.ao_n@ ao-cut ao-lo b.ao_lo@ ! ao-hi b.ao_hi@ !
        so-used @ b.so_used@ != if b.ct_free@ so-cut end
        b.ptop_n@ ptop-drop tok-count b.tok_count@ !
        lg-n b.lg_n@ ! kd-notes-cut ft-nt kd-ntn @ ! lg-mtn b.lg_mtn@ ! ct-nlocs b.ct_nlocs@ ! ains-n b.ains_n@ !
        # (its labels' numbers, with what is known of them)
        labels @ b.labels@ - for i in
            b.labels@ i +
            let l in
                l pv-lmc @ < if pv-lm @ l 8 * + 0 ! end
                l li-mcap @ < if li-marks @ l + 0 u8! end
            end
        end
        labels b.labels@ ! pv-lab b.pv_lab@ !
        # (the C calls written)
        while ssa-next @ b.ssa_next@ > do
            ssa-next ssa-next @ 1 - !
            ssa-ext @ ssa-next @ ExtCall.[] ExtCall.text@ ca-free
        end
        # (its names and values)
        ran not st-n @ b.st_n@ != and if b.ct_free@ 0 st-cut drop end
        ct-ran-n @ b.ran@ != if b.ct_free@ sw-lates-cut end
        src-free b.src_free@ ! pool-free b.pool_free@ ! b.ct_free@ ct-give-back
        texts-forget
    end
end
global ev-code-end      # where the code of the text placed last ends, its data after it
global ev-code-stays    # the host may have an address in the code of the eval that ran

# What is remembered of a text by its address or a token's number, for the
# next look: another is there now.
[*] -> [*]
word texts-forget
    li-lit-tc -2 ! cli-lit-tc -2 ! fv-litc -2 ! fv-lit 0 ! pl-fr 0 ! kw-addr 0 ! mn-cur 0 ! ltok 0 !
    npoints 0 ! rec-diag 0 !
    dfr-clear 0 ! dfr-clear-to 0 ! dfr-clear-in 0 !
    dfr-tab8 @ if dfr-tab8 @ DeferText.size 8 * 0 fill-bytes end
    ow-tab @ if 64 for i in ow-tab @ i OriginWalk.[] 0 OriginWalk.text! end end
end

# What an eval made undone when its code ended in an error (a fault, a
# throw it did not catch, underflow), as when its text fails to compile:
# the marks are the snapshot's from before it (the evals its code ran
# took their own since; what they made goes too).
[*, before:Snap | state:ptr] -> [*]
word ev-undo-run
    # (not in compile-time code: the compile of another text is going on)
    ct-calls @ 0 != if 2drop ret end
    over ev-shows-code? ev-code-stays!
    over Snap.ran_asm@ ct-asm-n @ != if over ev-told? if ct-held-n 1 +! end end
    let b:Snap state in
        b nstrings @ flt-n @ ev-strings-stay drop
        text-floor b.nwords@ ! m-ncalls b.ncalls@ ! m-nrefs b.nrefs@ !
        m-nstrings b.nstrings@ ! m-nbss b.nbss@ ! m-nalias b.nalias@ !
        m-nflt b.flt_n@ ! m-ctdata b.ct_data_n@ ! m-ctbss b.ct_bss_n@ !
        m-ctpre b.ct_pre_n@ ! m-on on @ !
        b.nfiles@ m-nfiles! b.nstructs@ m-nstructs! b.nfields@ m-nfields! b.npacks@ m-npacks! b.nfmt@ m-nfmt! b.nexits@ m-nexits!
        b.njit@ m-njit! b.nfailed@ m-ct-failed!
        ev-rules @ ev-rules-free b.rules@ ev-rules! 0 b.rules! b.cells@ ev-cells! b.names@ ev-names!
        ev-rollback
        state ev-before-back
        b 1 ev-release
    end
end

# An eval of the text on the stack at target (mode
# 0 eval: its results added; 1 eval_env: the stack it sees, its results
# left; 2 eval_file: the text is a file's path); the stack after it (target
# when it fails).
[*, a:any, n:int, target:any | mode:any] -> [* | sp:any]
word ceval
    "<eval>"
    let a n t m pa pn in
        lib-init? not if ev-failed 1 ! t ret end
        # (a modifier names a definition of this text, not one an earlier
        # eval or the prelude made)
        last-def 0 ! last-entry 0 !
        # (the tables as they were, and after the text was read: its
        # top-level code given back after it ran, see ev-reclaim)
        ev-snap ev-before
        let before state in
            m 2 == if
                a pa! n pn!
                a n read-eval-file
                dup 0 < if 2drop before hfree state hfree ev-failed 1 ! t ret end
                n! a!
            end
            prog-mode @ if 1 syscall.dup 2 1 syscall.dup2 drop else -1 end
            a n pa pn lib-compile
            # (kept for ev-undo-run: an eval its code runs takes its own)
            before ev-rules @ Snap.rules! 0 ev-rules! before ev-cells @ Snap.cells!
            before ev-names @ Snap.names!
            before ev-code-end @ Snap.code_end!
            ev-snap
            let saved run ok read in
                saved 0 >= if saved 1 syscall.dup2 drop saved syscall.close drop end
                ok if
                    lib-flush
                    ev-args
                    OpenMarks.size halloc let m in
                        m open-marks
                        lib-compiling @ lib-compiling 0 !
                        1 lib-guard
                        t run lib-run-caught
                        0 lib-guard
                        swap lib-compiling swap !
                        m open-back
                        m hfree
                    end
                    lib-fault Fault.sig@ if
                        drop t lib-fault-report
                        before state ev-undo-run
                    elif dup t > t lib-stk-top == and if
                        # (more taken than the C host's empty stack had)
                        drop t
                        "[error] eval: stack underflow\n" 2 -rot write-all
                        ev-failed 1 !
                        before state ev-undo-run
                    else
                        # (ended: an eval its code ran that failed is not this one)
                        ev-failed 0 !
                        before read ev-reclaim
                        # (what stays is in the way of an eval it ran in)
                        code-next @ before Snap.code_next@ != if ct-held-n 1 +! end
                    end
                else
                    # (a file's text, read before the snapshot of its compile)
                    m 2 == if before 0 ev-release end
                    t
                end
                before Snap.rules@ ev-rules-free before hfree read hfree state hfree
            end
        end
    end
end

# The host's C streams flushed before eval'd code writes (its output
# comes after what the host printed before the eval).
[*] -> [*]
word lib-flush
    fflush-fn @ 0 == if
        "fflush" drop c-dlsym dup 0 == if drop -1 end fflush-fn swap !
    end
    fflush-fn @ -1 != if 0 fflush-fn @ c-call1 drop end
end

# The file's text (n -1: it cannot be read; an error told, as libl2's).
[*, path:any | n:int] -> [*, a:any | n:int]
word read-eval-file
    2dup c-string drop 0 0 syscall.open
    dup 0 < if
        neg
        ct-tb-n @
        let pa pn er s in
            "[error] eval_file: cannot read " tb-append pa pn tb-append ": " tb-append
            er errno-text tb-append "\n" tb-append
            2 ct-tb s + ct-tb-n @ s - write-all
            ct-tb-n s !
        end
        -1 -1 ret
    end
    nip nip
    src-free @
    let fd start in
        begin
            fd src-free @ 1048576 syscall.read
            dup 0 > if src-free @ + src-free swap ! else drop break end
        again
        fd syscall.close drop
        start src-free @ start -
    end
end

# The word q run in the default context: what l2_compile and
# l2_jit_from_asm make there stays when an l2_ctx used before is freed.
[*, a:any, n:int | q:any] -> [* | fnptr:any]
word in-default
    cur-ctx @ let q c in
        0 ctx-switch
        q call
        c ctx-switch
    end
end

# l2_compile's: the text compiled, its code's address (0:
# an error); the code runs on the stack of the one who calls it.
[*, a:any | n:int] -> [* | fnptr:any]
word libcompilefn &compile-fn in-default end
[*, a:ptr | n:int] -> [* | fnptr:ptr]
word compile-fn
    lib-init? not if 2drop 0 ret end
    "<eval>" lib-compile
    # (the host has its address)
    if ct-held-n 1 +! else drop 0 end
end

# l2_jit_from_asm's: the assembly placed in the code region
# (0: it cannot be assembled).
[*, a:any | n:int] -> [* | fnptr:any]
word libjit &jit-asm in-default end
[*, a:ptr | n:int] -> [* | fnptr:ptr]
word jit-asm
    lib-init? not if 2drop 0 ret end
    code-next @ code-end code-next @ -
    oa-resolver @
    let a n org room ores in
        oa-resolver &lib-resolve !
        a n org org room oa-flat
        oa-resolver ores !
        dup 0 == if
            drop
            ct-tb-n @
            let s in
                # (no reason: the text has no instructions)
                "[error] l2_jit_from_asm: " tb-append
                oa-why @ dup if dup strlen else drop "no instructions" end tb-append '\n' tb-byte
                2 ct-tb s + ct-tb-n @ s - write-all
                ct-tb-n s !
            end
            oa-free 0 ret
        end
        oa-free
        ct-held-n 1 +!
        code-take
    end
end

# l2_ks_assemble's, with l2s's own assembler: the text (a C
# string) assembled at address 0, its bytes in a buffer from the host's
# malloc, which the caller frees with free() (status 0; -1: it cannot be
# assembled, or there is no libc, the reason on stderr).
[*, src:ptr, out-buf:any | out-len:any] -> [* | status:any]
word libksasm
    let src ob ol in
        src 0 == ob 0 == or ol 0 == or if -1 ret end
        ob 0 ! ol 0 !
        lib-init? not if -1 ret end
        "malloc" c-sym
        dup 0 == if
            drop 2 "[error] l2_ks_assemble: no malloc (the host has no libc)\n" write-all -1 ret
        end
        src dup strlen dup 16 * 65536 + 0 0
        let mal a n room dest len in
            # (the bytes at most room: assembled again into twice the room
            # while there is not enough)
            begin
                room halloc dest!
                dest room 0 fill-bytes
                a n 0 dest room oa-flat len!
                len if break end
                dest hfree
                # (no bytes and no reason: a text of no instructions, an
                # error)
                oa-why @ dup if dup strlen else drop "no instructions" end
                2dup "out of room for the code" s= room 0x40000000 < and not if
                    ct-tb-n @
                    let wa wn s in
                        "[error] l2_ks_assemble: " tb-append wa wn tb-append '\n' tb-byte
                        2 ct-tb s + ct-tb-n @ s - write-all
                        ct-tb-n s !
                    end
                    oa-free -1 ret
                end
                2drop
                oa-free
                room 2 * room!
            again
            # (the text's bytes alone when there is no data or bss; else
            # the three, the padding between them zeros)
            oa-db OaBuf.n@ oa-bssn @ or 0 == if oa-tend @ len! end
            len mal c-call1
            dup 0 == if drop dest hfree oa-free -1 ret end
            dup dest len memcpy 2drop
            ob swap ! ol len !
            dest hfree oa-free 0
        end
    end
end

# The argument array argv gives.
[* | addr:ptr] -> [*]
:asm set-argv {
    extern sys_argv
    mov rax, [r12]
    add r12, 8
    mov [rel sys_argv], rax
}
;

# In a child that runs l2s's main: no eval running, so that exit ends it.
[*] -> [*]
:asm lib-unguard {
    mov qword [rel lib_vars + 0], 0
    mov qword [rel lib_vars + 32], 0
    mov qword [rel lib_vars + 48], 0
}
;

# The word run at compile time, on a stack of its own: the value it left on
# top (0: none).
[* | entry:any] -> [* | status:any]
word lib-ct-main
    ct-floor ct-stack !
    ct-sp ct-stack !
    ct-args 0 ! emit-direct 0 !
    ct-eb-base ct-eb-n @ !
    ct-call
    ct-sp @ ct-stack > if ct-sp @ 8 - @ else 0 end
end

# In a child process (eval_program's): the lock its parent's thread held
# (an eval_program in eval'd code) the child's own, as its only thread.
[*] -> [*]
:asm lock-adopt {
    mov eax, 186
    syscall
    cmp qword [rel lib_vars + 64], 0
    je .free
    mov [rel lib_vars + 64], rax
.free:
}
;

# In a child about to be a program of its own: the signals the host (or an
# eval running) has handlers for do what they do in a program just started.
[*] -> [*]
word signals-default
    32 ct-alloc
    let act in
        64 for i in
            i 1 +
            let sig in
                sig 0 act 8 syscall.rt_sigaction 0 == and-if act @ 1 > end if
                    act 32 0 fill-bytes
                    sig act 0 8 syscall.rt_sigaction drop
                end
            end
        end
    end
end

# eval_program's: the text a program, run in a child
# process (its main, on stacks of its own).  The status a shell gives for
# the program l2s builds from it: the value main left on top (0: none) or
# exit's, a byte of it; 70 after an error nothing caught; 128 and the
# signal's number when one ended it; 1 when it cannot be built
# (a and n left below it: the C entry takes the top).
[*, a | n:int] -> [*, a, n:int | status:any]
word libprogram
    lib-init? not if 1 ret end
    syscall.fork
    dup 0 == if
        drop
        lock-adopt
        # (the program's main: not one an earlier eval defined, which an
        # eval_program in eval'd code has)
        "w_main" st-find not if drop 0 end
        let old in
            "<program>" lib-compile
            not if drop 1 exit end
            drop
            "w_main" st-find dup if over old == if 2drop 0 0 end end
        end
        if
            # (a page no code may touch above the stack's top: taking a
            # value from it empty fails, and does not read the memory above)
            lib-stk-top -4096 band
            dup 4096 0 syscall.mprotect drop
            ev-args
            signals-default lib-fault 0 Fault.sig!
            dup rot lib-run
            # (an error nothing caught: as the program built by l2s ends)
            lib-fault Fault.sig@ -2 == if 70 exit end
            2dup == if 0 else dup @ end exit
        end
        drop
        # (a main that uses compile-time words has no native code: it runs
        # at compile time)
        "main" find-name
        dup 0 == if drop "[error] eval_program: missing 'main' definition\n" 2 -rot write-all 1 exit end
        signals-default
        &lib-ct-main lib-try not if 1 exit end
        exit
    end
    dup 0 < if drop 1 ret end
    ct-free @ 16 ct-alloc
    let pid mark st in
        st 0 !
        # (again when a signal of the host's interrupts it; the status is
        # unknown, 1, when the host ignores SIGCHLD)
        0 while drop pid st 0 0 syscall.wait4 dup -4 == do end
        0 < if 256 else st @ end
        mark ct-give-back
    end
    let st in
        st 0x7f band
        let sig in
            sig 11 == if
                "error: eval_program: main ended on a fault (a stack underflow, or a bad address)\n" 2 -rot write-all
            end
            sig if 128 sig + ret end
        end
        st 8 shr 255 band
    end
end

# A stack of its own for code a C host runs.
[*] -> [* | addr:ptr:rax]
:asm lib-stk-top {
    lea rax, [rel lib_stk_top]
    sub rax, 2097152
}
;

# ---- Contexts --------------------------------------------------------------
#
# A context is a session of its own: l2s's variables (its dictionary, its
# tables' places, ...: all of l2s_vars, and the globals of its files) and
# hma.sl's heap kept in a block of its own while another is in force, its
# region its own.  The default context (eval, eval_env, l2_compile, ...) is
# 0.  A block (a mapping, as no context's heap may hold it): a LibCtx, the
# variables, then the globals, then the heap's state.

struct LibCtx
    field held int          # it holds the variables
    field sandbox int       # sandboxed (l2_ctx_set_sandbox)
end

# The bytes of l2s's variables (see l2s_vars.sl).
[*] -> [* | n:int:rax]
:asm l2s-vars-size {
    lea rax, [rel l2s_vars_end]
    lea rcx, [rel l2s_vars]
    sub rax, rcx
}
;

const HEAP_STATE _H_STATE_SIZE    # h_state's bytes
const HEAP_STATIC 40        # its flag that the static region is taken

[*] -> [* | n:int]
word l2s-globals-size l2s-globals-end l2s-globals - end

# A block's bytes.
[*] -> [* | n:int]
word lib-ctx-size LibCtx.size l2s-vars-size + l2s-globals-size + HEAP_STATE + end

# Where the block keeps the heap's state.
[* | block:any] -> [* | addr:ptr]
word ctx-heap lib-ctx-size + HEAP_STATE - end

# asm-need's and rt-syms's results forgotten (libl2s: another context's,
# whose records may be at the same places).
[*] -> [*]
word asm-need-clear
    asm-need-tab @ dup if 1024 BodyFacts.size * 0 fill-bytes else drop end
    imp-conts 0 ! imp-conts 8 + 0 !
    stack-syms -1 StackSyms.gen!
end

# A context's block, holding no variables yet.
[*] -> [* | block:any]
word ctx-block-new
    0 lib-ctx-size 3 0x22 -1 0 syscall.mmap
    dup 0 < if "[error] eval: cannot map memory" l2s-die end
end

# The variables, the globals and the heap in force into the block.
[* | block:LibCtx] -> [*]
word ctx-keep
    let b:LibCtx in
        l2s-vars b LibCtx.size + l2s-vars-size copy-bytes
        l2s-globals b LibCtx.size + l2s-vars-size + l2s-globals-size copy-bytes
        h_state b ctx-heap HEAP_STATE copy-bytes
        1 b.held!
    end
end

# The block's in force; one that holds none yet: all zeros, and a heap with
# nothing in it (the static region is the default context's).
[* | block:LibCtx] -> [*]
word ctx-restore
    let b:LibCtx in
        b.held@ if
            b LibCtx.size + l2s-vars l2s-vars-size copy-bytes
            b LibCtx.size + l2s-vars-size + l2s-globals l2s-globals-size copy-bytes
            b ctx-heap h_state HEAP_STATE copy-bytes
        else
            l2s-vars l2s-vars-size 0 memset_bytes
            l2s-globals l2s-globals-size 0 memset_bytes
            h_state HEAP_STATE 0 memset_bytes
            h_state HEAP_STATIC + 1 !
            # (no large mapping for its heap, as try_alloc makes one: given back in pieces, it has
            # gaps that another thread's memory may be in by the time the context goes)
            1 heap-end!
        end
    end
end

# The context's block (the default's made when first kept).
[* | ctx:any] -> [* | block:any]
word ctx-block
    dup 0 == if
        drop dflt-ctx @
        dup 0 == if
            drop ctx-block-new dup dflt-ctx swap !
        end
    end
end

# The context in force (its cells l2s's; the one in force before
# kept in its block).
[* | ctx:any] -> [*]
word ctx-switch
    let c in
        cur-ctx @ c == if ret end
        cur-ctx @ ctx-block ctx-keep
        c ctx-block ctx-restore
        asm-need-clear
        cur-ctx c !
    end
end

[*] -> [* | p:any:rax]
:asm l2s-vars { lea rax, [rel l2s_vars] }
;

# A new context (made when it is first used).
[*] -> [* | ctx:any]
word ctxnew ctx-block-new end

# The cell of l2s's variable (its address) in a context's block.
[*, ctx:any | var:any] -> [* | value:any]
word ctx-cell l2s-vars - + LibCtx.size + @ end

# The context's mappings let go of: its heap's, its region, the log of ops
# with the texts beside it (lg-map-try's), its labels and its tables
# (zero-pages').
[* | ctx:any] -> [*]
word ctx-unmap
    HEAP_STATE alloc
    let c own in
        h_state own HEAP_STATE copy-bytes
        c ctx-heap h_state HEAP_STATE copy-bytes
        hshutdown
        own h_state HEAP_STATE copy-bytes
        own HEAP_STATE free
        c l2s-base ctx-cell 0 == if ret end
        c zp-last ctx-cell
        while dup 0 != do dup Mapping.prev@ swap dup Mapping.bytes@ syscall.munmap drop end
        drop
        c lg-guard-page ctx-cell dup if
            4096 + c lg-buf-cell ctx-cell -
            let n in
                c lg-buf-cell ctx-cell n syscall.munmap drop
                # (the heap's cells when they were not mapped with it)
                c pv-sidec ctx-cell n 48 / == if c pv-side ctx-cell n 6 / syscall.munmap drop end
            end
        else
            drop
        end
        c st-tab ctx-cell dup if c st-cap ctx-cell NameAt.size * syscall.munmap end drop
        c l2s-base ctx-cell c cth-room ctx-cell lib-region syscall.munmap drop
    end
end

# The context gone (its mappings too).
[* | ctx:any] -> [*]
word ctxfree
    let c in
        c 0 == if ret end
        cur-ctx @ c == if 0 ctx-switch end
        c LibCtx.held@ if c ctx-unmap end
        c lib-ctx-size syscall.munmap drop
    end
end

# l2_ctx_eval's: the text in the context, on an
# empty stack of its own; its top (0: none) and 0, or 0 and 1 when it fails.
[*, a:any, n:int | ctx:any] -> [*, value:any | status:any]
word ctx-eval
    let a n c in
        c ctx-switch
        c LibCtx.sandbox@ sandbox swap !
        a n lib-stk-top 0 ceval
        sandbox 0 !
        ev-failed @ if drop 0 1 ret end
        dup lib-stk-top == if drop 0 else @ end
        0
    end
end

# For l2_words_mark: the definitions so far.
[*, any | y:any] -> [* | mark:any]
word wordsmarkc 2drop 0 ctx-switch nwords @ end

# For l2_words_forget: the definitions made between two marks taken away,
# so that later evals do not see them, and the ones they hid seen again
# (unless taken away too).  Code compiled to call them keeps calling
# them.  How many there were.
[*, from:any | to:any] -> [* | n:int]
word wordsforgetc
    0 ctx-switch
    nwords @ min 0
    let lo hi cnt in
        lo 0 max
        while dup hi < do
            dup dict swap Entry.[]
            let e:Entry in
                e.name_len@ 0 > if
                    1 cnt+!
                    e.name@ e.name_len@ e.seen@
                    # (nameless: not found again, not seen again)
                    0 e.seen! 0 e.name_len!
                    if
                        2dup find-name 0 == if 2dup words-reveal end
                    end
                    2drop
                end
            end
            1 +
        end
        drop
        cnt
    end
end

# The newest definition of the name (one not taken away) seen.
[*, a:any | n:int] -> [*]
word words-reveal
    over over bucket @
    let a n e:Entry in
        while e 0 != do
            e.name@ e.name_len@ a n s= if 1 e.seen! ret end
            e.next@ e!
        end
    end
end

# ---- The entry points ------------------------------------------------------
#
# l2s_eval and the others are the L2 words stdlib/eval.sl names: called
# with the program's own stacks.  The C functions take the lock (one eval
# at a time, from any thread; again by the thread holding it), set up
# stacks of the library's own unless an eval is running (a nested one runs
# on the stacks it is called on), and call the L2 words.  They are the
# library's roots (preserve): built with --library-dce, it has the words
# they reach, not l2s's command line.

# From C: the lock taken, depth counted.
[*, a:any, n:int, target:any | mode:any] -> [* | sp:any]
word cevalc
    ev-depth ev-depth @ 1 + !
    0 ctx-switch
    ceval
    ev-depth ev-depth @ 1 - !
end

[*, a:ptr, n:int | ctx:ptr] -> [*, value:any | status:int]
word ctxevalc
    ev-depth ev-depth @ 1 + !
    ctx-eval
    ev-depth ev-depth @ 1 - !
end


[*] -> [*]
preserve :asm lib-c-entries {
    ret

; the lock: recursive, by thread id (rax, rcx and r11 changed)
l2s_lock:
    ; (rcx kept: syscall's, and an entry's third argument)
    push rcx
    push rdx
    mov eax, 186
    syscall
    mov edx, eax
.try:
    mov rax, [rel lib_vars + 64]
    cmp rax, rdx
    je .mine
    xor eax, eax
    lock cmpxchg [rel lib_vars + 64], rdx
    je .mine
    push rdi
    push rsi
    mov eax, 24
    syscall
    pop rsi
    pop rdi
    jmp .try
.mine:
    inc qword [rel lib_vars + 72]
    pop rdx
    pop rcx
    ret

l2s_unlock:
    dec qword [rel lib_vars + 72]
    jnz .held
    mov qword [rel lib_vars + 64], 0
.held:
    ret

; rdi a, rsi n, rdx target, rcx mode -> rax the stack after, rdx 1 when
; the eval failed (the L2 word cevalc on stacks of the library's own)
l2s_centry:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    push rcx
    call l2s_lock
    pop rcx
    mov rax, [rel lib_vars + 48]
    test rax, rax
    jnz .nested
    lea r12, [rel lib_stk_top]
    lea r13, [rel lib_rstk_top]
    jmp .keep
.nested:
    ; (an eval inside eval'd code: the library's stack below the one
    ; the running eval left, not the code's, which its results are on)
    mov rax, [rel lib_vars + 104]
    test rax, rax
    jz .keep
    lea r12, [rax - 64]
.keep:
    sub r12, 32
    mov [r12 + 24], rdi
    mov [r12 + 16], rsi
    mov [r12 + 8], rdx
    mov [r12], rcx
    call w_cevalc
    mov rax, [r12]
    mov rdx, [rel lib_vars + 56]
    push rax
    call l2s_unlock
    pop rax
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

; rdi the word, rsi and rdx its two cells -> rax its top: an L2 word of
; the library from C, as l2s_centry calls cevalc (lock, stacks)
l2s_lcall:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    push rdx
    push rsi
    push rdi
    call l2s_lock
    pop rdi
    pop rsi
    pop rdx
    mov rax, [rel lib_vars + 48]
    test rax, rax
    jnz .nested
    lea r12, [rel lib_stk_top]
    lea r13, [rel lib_rstk_top]
    jmp .keep
.nested:
    mov rax, [rel lib_vars + 104]
    test rax, rax
    jz .keep
    lea r12, [rax - 64]
.keep:
    sub r12, 16
    mov [r12 + 8], rsi
    mov [r12], rdx
    call rdi
    mov rax, [r12]
    push rax
    call l2s_unlock
    pop rax
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

; long l2_words_mark (void): a mark of the definitions so far
global l2_words_mark:function
l2_words_mark:
    lea rdi, [rel w_wordsmarkc]
    xor esi, esi
    xor edx, edx
    jmp l2s_lcall

; long l2_words_forget (long from, long to): the definitions made between
; two marks taken away (later evals see the ones they hid); how many
global l2_words_forget:function
l2_words_forget:
    mov rdx, rsi
    mov rsi, rdi
    lea rdi, [rel w_wordsforgetc]
    jmp l2s_lcall

; l2s_eval: eval's L2 word (stdlib/eval.sl): ( a n -- results... flag )
global l2s_eval:function
l2s_eval:
    mov rdi, [r12 + 8]
    mov rsi, [r12]
    lea rdx, [r12 + 16]
    mov ecx, 0
    call l2s_centry
    mov r12, rax
    xor eax, eax
    test rdx, rdx
    sete al
    sub r12, 8
    mov [r12], rax
    ret

; l2s_eval_file: ( path n -- results... flag )
global l2s_eval_file:function
l2s_eval_file:
    mov rdi, [r12 + 8]
    mov rsi, [r12]
    lea rdx, [r12 + 16]
    mov ecx, 2
    call l2s_centry
    mov r12, rax
    xor eax, eax
    test rdx, rdx
    sete al
    sub r12, 8
    mov [r12], rax
    ret

; l2s_compile_word: ( a n -- fnptr ), l2s_jit_asm: ( a n -- fnptr )
global l2s_compile_word:function
l2s_compile_word:
    call l2s_lock
    inc qword [rel lib_vars + 48]
    call w_libcompilefn
    dec qword [rel lib_vars + 48]
    jmp l2s_unlock

global l2s_jit_asm:function
l2s_jit_asm:
    call l2s_lock
    inc qword [rel lib_vars + 48]
    call w_libjit
    dec qword [rel lib_vars + 48]
    jmp l2s_unlock

; l2s_eval_ok: ( -- flag ) whether the last eval succeeded
global l2s_eval_ok:function
l2s_eval_ok:
    xor eax, eax
    cmp qword [rel lib_vars + 56], 0
    sete al
    sub r12, 8
    mov [r12], rax
    ret

; the L2 entries by name, for eval'd code's externs (a static program
; exports none of them): (name, its length, the entry) and a 0; the C
; entries' are lib_own_c (lib-c-api)
section .data
lib_own:
    dq lib_own_l2s_eval, 8, l2s_eval
    dq lib_own_l2s_eval_file, 13, l2s_eval_file
    dq lib_own_l2s_compile_word, 16, l2s_compile_word
    dq lib_own_l2s_jit_asm, 11, l2s_jit_asm
    dq lib_own_l2s_eval_ok, 11, l2s_eval_ok
    dq 0
lib_own_l2s_eval: db "l2s_eval"
lib_own_l2s_eval_file: db "l2s_eval_file"
lib_own_l2s_compile_word: db "l2s_compile_word"
lib_own_l2s_jit_asm: db "l2s_jit_asm"
lib_own_l2s_eval_ok: db "l2s_eval_ok"
section .text
}
;

# The C API of bindings/l2.h: entry points with the SysV calling convention that
# set up stacks of the library's own and call the L2 words (l2_cli's is
# lib-c-cli).
[*] -> [*]
preserve :asm lib-c-api {
    ret

; rdi the L2 word, r8 its cells (0 to 3: rsi, rdx, rcx, the last on
; top) -> rax the top it leaves
l2s_cword:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    call l2s_lock
    mov rax, [rel lib_vars + 48]
    test rax, rax
    jnz .nested
    lea r12, [rel lib_stk_top]
    lea r13, [rel lib_rstk_top]
    jmp .keep
.nested:
    ; (an eval inside eval'd code: the library's stack below the one
    ; the running eval left, not the code's, which its results are on)
    mov rax, [rel lib_vars + 104]
    test rax, rax
    jz .keep
    lea r12, [rax - 64]
.keep:
    cmp r8, 1
    jb .call
    sub r12, 8
    mov [r12], rsi
    cmp r8, 2
    jb .call
    sub r12, 8
    mov [r12], rdx
    cmp r8, 3
    jb .call
    sub r12, 8
    mov [r12], rcx
.call:
    inc qword [rel lib_vars + 48]
    call rdi
    dec qword [rel lib_vars + 48]
    mov rax, [r12]
    push rax
    call l2s_unlock
    pop rax
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

global eval_env:function
eval_env:
    lea rdx, [rdx + 16]
    mov ecx, 1
    call l2s_centry
    mov r12, rax
    ret

global eval:function
eval:
    mov rdx, r12
    xor ecx, ecx
    call l2s_centry
    mov r12, rax
    ret

global eval_file:function
eval_file:
    mov rdx, r12
    mov ecx, 2
    call l2s_centry
    mov r12, rax
    ret

global l2_eval_last_failed:function
l2_eval_last_failed:
    mov rax, [rel lib_vars + 56]
    ret

global l2_eval_program_mode:function
l2_eval_program_mode:
    xor eax, eax
    test rdi, rdi
    setnz al
    mov [rel lib_vars + 96], rax
    ret

; int eval_scalar / l2_eval (source, len): the top it leaves (0: none,
; -1: an error)
global eval_scalar:function
global l2_eval:function
global l2_eval_inline:function
eval_scalar:
l2_eval:
l2_eval_inline:
    ; (no text, or a length below 0: -1)
    test rdi, rdi
    jz .bad
    test rsi, rsi
    js .bad
    push rbx
    lea rdx, [rel lib_stk_top]
    sub rdx, 2097152
    mov rbx, rdx
    xor ecx, ecx
    call l2s_centry
    cmp qword [rel lib_vars + 56], 0
    jne .err
    cmp rax, rbx
    je .none
    mov rax, [rax]
    pop rbx
    ret
.none:
    xor eax, eax
    pop rbx
    ret
.err:
    mov rax, -1
    pop rbx
    ret
.bad:
    mov rax, -1
    ret

global eval_cstr:function
global l2_eval_cstr:function
global l2_eval_inline_cstr:function
eval_cstr:
l2_eval_cstr:
l2_eval_inline_cstr:
    call l2s_cstrlen
    jmp l2_eval

; rdi a C string -> rsi its length (rdi kept; -1 for NULL, which the
; entries refuse)
l2s_cstrlen:
    mov rsi, -1
    test rdi, rdi
    jz .d
    xor esi, esi
.l:
    cmp byte [rdi + rsi], 0
    je .d
    inc rsi
    jmp .l
.d:
    ret

; l2_eval_ex (source, len, int64_t *out): status 0, the top at *out
global l2_eval_ex:function
l2_eval_ex:
    ; (no text, a length below 0 or no out: an error)
    test rdi, rdi
    jz .bad
    test rsi, rsi
    js .bad
    test rdx, rdx
    jnz .text
.bad:
    mov eax, 1
    ret
.text:
    push rbx
    mov rbx, rdx
    call l2_eval
    cmp qword [rel lib_vars + 56], 0
    jne .err
    mov [rbx], rax
    xor eax, eax
    pop rbx
    ret
.err:
    mov eax, 1
    pop rbx
    ret

global eval_program:function
global l2_eval_program:function
eval_program:
l2_eval_program:
    test rdi, rdi
    jz .bad
    test rsi, rsi
    js .bad
    mov rdx, rsi
    mov rsi, rdi
    lea rdi, [rel w_libprogram]
    mov r8d, 2
    jmp l2s_cword
.bad:
    mov rax, -1
    ret

global eval_program_cstr:function
eval_program_cstr:
    call l2s_cstrlen
    jmp eval_program

global l2_compile:function
l2_compile:
    test rdi, rdi
    jz .bad
    test rsi, rsi
    js .bad
    mov rdx, rsi
    mov rsi, rdi
    lea rdi, [rel w_libcompilefn]
    mov r8d, 2
    jmp l2s_cword
.bad:
    mov edi, 2
    lea rsi, [rel lib_compile_bad]
    mov edx, 43
    mov eax, 1
    syscall
    xor eax, eax
    ret

global l2_compile_cstr:function
l2_compile_cstr:
    call l2s_cstrlen
    jmp l2_compile

global l2_jit_from_asm:function
l2_jit_from_asm:
    xor eax, eax
    test rdi, rdi
    jz .bad
    test rsi, rsi
    js .bad
    mov rdx, rsi
    mov rsi, rdi
    lea rdi, [rel w_libjit]
    mov r8d, 2
    jmp l2s_cword
.bad:
    ret

global l2_jit_from_asm_cstr:function
l2_jit_from_asm_cstr:
    call l2s_cstrlen
    jmp l2_jit_from_asm

; code is never freed: a definition may still point at it
global l2_release:function
global l2_jit_release:function
l2_release:
l2_jit_release:
    ret

; l2_invoke_trampoline (fn, r12): the code run with r12 at r12 -> r12 after
global l2_invoke_trampoline:function
l2_invoke_trampoline:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    mov r12, rsi
    lea r13, [rel lib_rstk_top]
    cmp qword [rel lib_vars + 48], 0
    je .go
    mov r13, [rsp + 16]
.go:
    call rdi
    mov rax, r12
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

; (the own assembler's, always there)
global l2_ks_available:function
l2_ks_available:
    mov eax, 1
    ret

; l2_ks_assemble (src, uint8_t **out_buf, size_t *out_len): 0, or -1
global l2_ks_assemble:function
l2_ks_assemble:
    mov rcx, rdx
    mov rdx, rsi
    mov rsi, rdi
    lea rdi, [rel w_libksasm]
    mov r8d, 3
    call l2s_cword
    movsxd rax, eax
    ret

global l2_ctx_new:function
l2_ctx_new:
    lea rdi, [rel w_ctxnew]
    xor r8d, r8d
    jmp l2s_cword

global l2_ctx_free:function
l2_ctx_free:
    mov rsi, rdi
    lea rdi, [rel w_ctxfree]
    mov r8d, 1
    jmp l2s_cword

global l2_ctx_set_sandbox:function
l2_ctx_set_sandbox:
    test rdi, rdi
    jz .no
    xor eax, eax
    test esi, esi
    setnz al
    mov [rdi + 8], rax
.no:
    ret

; l2_ctx_eval (ctx, source, len, int64_t *out) -> status
global l2_ctx_eval:function
l2_ctx_eval:
    ; (no context, no text, a length below 0 or no out: an error; *out
    ; is written only by an eval that worked)
    test rdi, rdi
    jz .bad
    test rsi, rsi
    jz .bad
    test rdx, rdx
    js .bad
    test rcx, rcx
    jz .bad
    push rbx
    mov rbx, rcx
    mov rax, rdi
    mov rdi, rsi
    mov rsi, rdx
    mov rdx, rax
    call l2s_ctxentry
    test rax, rax
    jnz .failed
    mov [rbx], rdx
.failed:
    pop rbx
    ret
.bad:
    mov eax, 1
    ret

; rdi a, rsi n, rdx ctx -> rax status, rdx value
l2s_ctxentry:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    call l2s_lock
    lea r12, [rel lib_stk_top]
    lea r13, [rel lib_rstk_top]
    cmp qword [rel lib_vars + 48], 0
    je .go
    mov r12, [rsp + 24]
    mov r13, [rsp + 16]
.go:
    sub r12, 24
    mov [r12 + 16], rdi
    mov [r12 + 8], rsi
    mov [r12], rdx
    call w_ctxevalc
    mov rax, [r12]
    mov rdx, [r12 + 8]
    push rax
    push rdx
    call l2s_unlock
    pop rdx
    pop rax
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

; l2_source_catalog_lookup (name, len, long *out_len): a definition's
; source from the program's catalog (--source-embed), 0 when none
global l2_source_catalog_lookup:function
l2_source_catalog_lookup:
    mov r8, [rel lib_ext + 32]
    test r8, r8
    jz .none
    mov rcx, [r8]
    lea r9, [r8 + 8]
.next:
    test rcx, rcx
    jz .none
    cmp [r9 + 8], rsi
    jne .skip
    mov r10, [r9]
    xor eax, eax
.cmp:
    cmp rax, rsi
    je .found
    mov r11b, [rdi + rax]
    cmp r11b, [r10 + rax]
    jne .skip
    inc rax
    jmp .cmp
.found:
    test rdx, rdx
    jz .src
    mov rax, [r9 + 24]
    mov [rdx], rax
.src:
    mov rax, [r9 + 16]
    ret
.skip:
    add r9, 32
    dec rcx
    jmp .next
.none:
    test rdx, rdx
    jz .zero
    mov qword [rdx], 0
.zero:
    xor eax, eax
    ret

; the C entries by name, for eval'd code's externs (as lib_own)
section .data
lib_own_c:
    dq lib_own_eval_env, 8, eval_env
    dq lib_own_eval, 4, eval
    dq lib_own_eval_file, 9, eval_file
    dq lib_own_l2_eval_last_failed, 19, l2_eval_last_failed
    dq lib_own_l2_eval_program_mode, 20, l2_eval_program_mode
    dq lib_own_eval_scalar, 11, eval_scalar
    dq lib_own_l2_eval, 7, l2_eval
    dq lib_own_l2_eval_inline, 14, l2_eval_inline
    dq lib_own_eval_cstr, 9, eval_cstr
    dq lib_own_l2_eval_cstr, 12, l2_eval_cstr
    dq lib_own_l2_eval_inline_cstr, 19, l2_eval_inline_cstr
    dq lib_own_l2_eval_ex, 10, l2_eval_ex
    dq lib_own_eval_program, 12, eval_program
    dq lib_own_l2_eval_program, 15, l2_eval_program
    dq lib_own_eval_program_cstr, 17, eval_program_cstr
    dq lib_own_l2_compile, 10, l2_compile
    dq lib_own_l2_compile_cstr, 15, l2_compile_cstr
    dq lib_own_l2_jit_from_asm, 15, l2_jit_from_asm
    dq lib_own_l2_jit_from_asm_cstr, 20, l2_jit_from_asm_cstr
    dq lib_own_l2_release, 10, l2_release
    dq lib_own_l2_jit_release, 14, l2_jit_release
    dq lib_own_l2_invoke_trampoline, 20, l2_invoke_trampoline
    dq lib_own_l2_ks_available, 15, l2_ks_available
    dq lib_own_l2_ks_assemble, 14, l2_ks_assemble
    dq lib_own_l2_ctx_new, 10, l2_ctx_new
    dq lib_own_l2_ctx_free, 11, l2_ctx_free
    dq lib_own_l2_ctx_set_sandbox, 18, l2_ctx_set_sandbox
    dq lib_own_l2_ctx_eval, 11, l2_ctx_eval
    dq lib_own_l2_source_catalog_lookup, 24, l2_source_catalog_lookup
    dq 0
lib_own_eval_env: db "eval_env"
lib_own_eval: db "eval"
lib_own_eval_file: db "eval_file"
lib_own_l2_eval_last_failed: db "l2_eval_last_failed"
lib_own_l2_eval_program_mode: db "l2_eval_program_mode"
lib_own_eval_scalar: db "eval_scalar"
lib_own_l2_eval: db "l2_eval"
lib_own_l2_eval_inline: db "l2_eval_inline"
lib_own_eval_cstr: db "eval_cstr"
lib_own_l2_eval_cstr: db "l2_eval_cstr"
lib_own_l2_eval_inline_cstr: db "l2_eval_inline_cstr"
lib_own_l2_eval_ex: db "l2_eval_ex"
lib_own_eval_program: db "eval_program"
lib_own_l2_eval_program: db "l2_eval_program"
lib_own_eval_program_cstr: db "eval_program_cstr"
lib_own_l2_compile: db "l2_compile"
lib_own_l2_compile_cstr: db "l2_compile_cstr"
lib_own_l2_jit_from_asm: db "l2_jit_from_asm"
lib_own_l2_jit_from_asm_cstr: db "l2_jit_from_asm_cstr"
lib_own_l2_release: db "l2_release"
lib_own_l2_jit_release: db "l2_jit_release"
lib_own_l2_invoke_trampoline: db "l2_invoke_trampoline"
lib_own_l2_ks_available: db "l2_ks_available"
lib_own_l2_ks_assemble: db "l2_ks_assemble"
lib_own_l2_ctx_new: db "l2_ctx_new"
lib_own_l2_ctx_free: db "l2_ctx_free"
lib_own_l2_ctx_set_sandbox: db "l2_ctx_set_sandbox"
lib_own_l2_ctx_eval: db "l2_ctx_eval"
lib_compile_bad: db "[error] l2_compile received invalid source", 10
lib_own_l2_source_catalog_lookup: db "l2_source_catalog_lookup"
section .text
}
;

# l2_cli, which runs l2s's whole command line, and the builds that run it on
# sources in memory (libl2s_build.sl): only in a library that is
# asked for it (-D L2S_CLI: build/libl2s.so and libl2s-full.a), as
# --library-dce keeps what the entries reach and this one reaches all of
# l2s.  Without it (build/libl2s.a, linked into every program with an eval)
# the library is the compiler alone.
ifdef L2S_CLI
import libl2s_build.sl
endif
