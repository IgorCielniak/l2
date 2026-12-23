# Generators — producers that yield values one at a time
#
# A generator runs a word on stacks of its own (data, return and native, as
# an async task does) and stops each time it calls `gen_yield`; `gen_next`
# runs it until it yields the next value or returns.  Generators need no
# scheduler, and one may drive another.
#
# Usage:
#   word count_to            # [* | n] -> [*]: yields 1 .. n
#       1 swap for dup gen_yield 1 + end drop
#   end
#
#   &count_to 3 gen_new_arg     # a generator that will run `3 count_to`
#   dup gen_next                # -> 1 1   (a value, and 1: there was one)
#   ...
#   dup gen_next                # -> 0 0   (finished: 0, and 0)
#   gen_free
#
#   &count_to 3 gen_new_arg
#   foreach_gen puti cr end     # each value on top, in the loop body
#   gen_free
#
# The generator's word gets the arguments gen_new_arg gave it and should
# leave its stack as it found it; what it leaves when it returns is dropped
# with its stacks.  `with` locals live on the generator's own return stack.
#
# Generator layout (144 bytes):
#   [gen +   0]  status       0=new, 1=running, 2=suspended, 3=done
#   [gen +   8]  data_sp      saved data stack pointer (r12)
#   [gen +  16]  native_sp    saved native stack pointer (0 until it first runs)
#   [gen +  24]  stack_base   base of its stack block
#   [gen +  40]  entry_fn     the word it runs
#   [gen +  48]  rstack_sp    saved return stack pointer (r13)
#   [gen +  56]  caller r12   [gen + 64]  caller rsp
#   [gen +  72]  native_top   top of its native stack
#   [gen +  80]  frame        saved `with` frame pointer (rbp)
#   [gen +  88]  caller r13   [gen + 96]  caller rbp
#   [gen + 104]  value        the value yielded last
#   [gen + 112]  previous     the generator running when this one was resumed
#   [gen + 128]  its data stack's lowest address and top (stack_bounds_set)
#                while it does not run, its caller's while it runs
#
# The generator running now is kept in a cell of the thread's block
# (core.sl's tls, + 56).

import mem.sl
import quot.sl

# Per-generator stack sizes: data stack, return stack, native stack.
const GEN_STACK_SIZE 8192
const GEN_RSTACK_SIZE 4096
const GEN_NATIVE_STACK_SIZE 32768
# The three in one allocation per generator, a page no access is allowed to
# before each (so going past a stack's end faults, not writes into the
# next): guard, data stack, guard, return stack, guard, native stack.
const GEN_GUARD_SIZE 4096
const GEN_BLOCK_SIZE 57344

#__gen_guard [* | addr] -> [*]
# Makes the page at addr inaccessible (mprotect PROT_NONE).
word __gen_guard GEN_GUARD_SIZE 0 3 10 syscall drop end

const GEN_NEW 0
const GEN_RUNNING 1
const GEN_SUSPENDED 2
const GEN_DONE 3

#gen_new [* | fn_ptr] -> [* | gen]
# A generator that will run the word at fn_ptr.
word gen_new
    144 alloc GEN_BLOCK_SIZE alloc
    with fn gen base in
        base @ __gen_guard
        base @ GEN_GUARD_SIZE + GEN_STACK_SIZE + __gen_guard
        base @ GEN_GUARD_SIZE 2 * + GEN_STACK_SIZE + GEN_RSTACK_SIZE + __gen_guard
        gen @ 0 + GEN_NEW !
        gen @ 16 + 0 !
        gen @ 24 + base @ !
        gen @ 40 + fn @ !
        # (64 bytes kept free above the stack: -O3 code may read a cell or
        # two past an empty one)
        gen @ 8 + base @ GEN_GUARD_SIZE + GEN_STACK_SIZE + 64 - !
        gen @ 128 + base @ GEN_GUARD_SIZE + !
        gen @ 136 + gen @ 8 + @ !
        gen @ 48 + base @ GEN_GUARD_SIZE 2 * + GEN_STACK_SIZE + GEN_RSTACK_SIZE + !
        gen @ 72 + base @ GEN_BLOCK_SIZE + !
        gen @
    end
end

#gen_push_arg [*, gen | value] -> [*]
# Pushes a value onto a new generator's data stack (an argument of its word).
word gen_push_arg
    over 8 + @ 8 -
    dup >r swap !
    r> swap 8 + swap !
end

#gen_new_arg [*, fn_ptr | arg] -> [* | gen]
# A generator whose word starts with arg on its stack.
word gen_new_arg
    swap gen_new
    dup rot gen_push_arg
end

#gen_done? [* | gen] -> [* | flag]
# 1 when the generator's word has returned.
word gen_done? @ GEN_DONE == end

#gen_free [* | gen] -> [*]
# Frees a generator and its stacks (it need not have finished).
word gen_free
    dup 24 + @ GEN_BLOCK_SIZE free
    144 free
end

#gen_next [* | gen] -> [*, value | 1] || [*, 0 | 0]
# Runs the generator until it yields (its value, then 1) or returns (0 0;
# also for one that had finished).
:asm gen_next {
    mov rax, [r12]              ; gen
    add r12, 8
    cmp qword [rax], 3
    je .finished
    mov [rax + 56], r12         ; the caller's stacks
    mov [rax + 88], r13
    mov [rax + 64], rsp         ; [rsp] = the caller's return address
    mov [rax + 96], rbp
    lea rcx, [rel __tls_main]
    cmp qword [rel l2_tls_on], 0
    je .tls1
    mov rcx, [gs:8]
.tls1:
    mov rdx, [rcx + 56]
    mov [rax + 112], rdx        ; the generator running before
    mov [rcx + 56], rax
    mov rdx, [rcx + 49408]      ; the data stack's bounds: its in, the
    mov rsi, [rax + 128]        ; caller's out (stack_bounds_set)
    mov [rcx + 49408], rsi
    mov [rax + 128], rdx
    mov rdx, [rcx + 49416]
    mov rsi, [rax + 136]
    mov [rcx + 49416], rsi
    mov [rax + 136], rdx
    mov rsi, [rax + 16]
    mov qword [rax], 1          ; running
    test rsi, rsi
    jz .first_run
    mov r12, [rax + 8]          ; resume after its gen_yield
    mov r13, [rax + 48]
    mov rbp, [rax + 80]
    mov rsp, rsi
    ret
.first_run:
    mov r12, [rax + 8]
    mov r13, [rax + 48]
    xor ebp, ebp
    mov rsp, [rax + 72]
    mov rdi, [rax + 40]
    call rdi
    ; Its word returned: it is done.
    lea rcx, [rel __tls_main]
    cmp qword [rel l2_tls_on], 0
    je .tls2
    mov rcx, [gs:8]
.tls2:
    mov rax, [rcx + 56]
    mov qword [rax], 3          ; done
    mov rdx, [rax + 112]
    mov [rcx + 56], rdx
    mov rdx, [rax + 128]        ; the caller's data stack bounds back
    mov [rcx + 49408], rdx
    mov rdx, [rax + 136]
    mov [rcx + 49416], rdx
    mov r12, [rax + 56]
    mov r13, [rax + 88]
    mov rbp, [rax + 96]
    mov rsp, [rax + 64]
.finished:
    sub r12, 16
    mov qword [r12 + 8], 0
    mov qword [r12], 0
    ret
} ;

#gen_yield [* | value] -> [*]
# Inside a generator's word: hands value to the gen_next that runs it, and
# goes on from here at the next gen_next.
:asm gen_yield {
    lea rcx, [rel __tls_main]
    cmp qword [rel l2_tls_on], 0
    je .tls3
    mov rcx, [gs:8]
.tls3:
    mov rax, [rcx + 56]         ; the generator running
    mov rdx, [r12]
    add r12, 8
    mov [rax + 104], rdx
    mov [rax + 8], r12
    mov [rax + 48], r13
    mov [rax + 16], rsp         ; [rsp] = where it goes on
    mov [rax + 80], rbp
    mov qword [rax], 2          ; suspended
    mov rdx, [rax + 112]
    mov [rcx + 56], rdx
    mov rdx, [rcx + 49408]      ; the data stack's bounds: the caller's
    mov rsi, [rax + 128]        ; in, its out (stack_bounds_set)
    mov [rcx + 49408], rsi
    mov [rax + 128], rdx
    mov rdx, [rcx + 49416]
    mov rsi, [rax + 136]
    mov [rcx + 49416], rsi
    mov [rax + 136], rdx
    mov r12, [rax + 56]         ; back on the caller's stacks
    mov r13, [rax + 88]
    mov rbp, [rax + 96]
    mov rsp, [rax + 64]
    mov rdx, [rax + 104]
    sub r12, 16
    mov [r12 + 8], rdx
    mov qword [r12], 1
    ret                         ; out of gen_next
} ;

#gen_pull [* | gen] -> [*, value | 1] || [* | 0]
# gen_next for loops: when the generator is done, only 0.
:asm gen_pull {
    mov rax, [r12]              ; gen
    add r12, 8
    cmp qword [rax], 3
    je .finished
    mov [rax + 56], r12         ; the caller's stacks
    mov [rax + 88], r13
    mov [rax + 64], rsp         ; [rsp] = the caller's return address
    mov [rax + 96], rbp
    lea rcx, [rel __tls_main]
    cmp qword [rel l2_tls_on], 0
    je .tls4
    mov rcx, [gs:8]
.tls4:
    mov rdx, [rcx + 56]
    mov [rax + 112], rdx        ; the generator running before
    mov [rcx + 56], rax
    mov rdx, [rcx + 49408]      ; the data stack's bounds: its in, the
    mov rsi, [rax + 128]        ; caller's out (stack_bounds_set)
    mov [rcx + 49408], rsi
    mov [rax + 128], rdx
    mov rdx, [rcx + 49416]
    mov rsi, [rax + 136]
    mov [rcx + 49416], rsi
    mov [rax + 136], rdx
    mov rsi, [rax + 16]
    mov qword [rax], 1          ; running
    test rsi, rsi
    jz .first_run
    mov r12, [rax + 8]          ; resume after its gen_yield
    mov r13, [rax + 48]
    mov rbp, [rax + 80]
    mov rsp, rsi
    ret
.first_run:
    mov r12, [rax + 8]
    mov r13, [rax + 48]
    xor ebp, ebp
    mov rsp, [rax + 72]
    mov rdi, [rax + 40]
    call rdi
    ; Its word returned: it is done.
    lea rcx, [rel __tls_main]
    cmp qword [rel l2_tls_on], 0
    je .tls5
    mov rcx, [gs:8]
.tls5:
    mov rax, [rcx + 56]
    mov qword [rax], 3          ; done
    mov rdx, [rax + 112]
    mov [rcx + 56], rdx
    mov rdx, [rax + 128]        ; the caller's data stack bounds back
    mov [rcx + 49408], rdx
    mov rdx, [rax + 136]
    mov [rcx + 49416], rdx
    mov r12, [rax + 56]
    mov r13, [rax + 88]
    mov rbp, [rax + 96]
    mov rsp, [rax + 64]
.finished:
    sub r12, 8
    mov qword [r12], 0
    ret
} ;

#gen_each [*, gen | fn_ptr] -> [*]
# Calls the quotation fn_ptr with each value the generator yields, then frees
# the generator.
word gen_each
    with fn in
        while dup gen_pull do fn @ qcall end
    end
    gen_free
end

# foreach_gen ... end: the loop body runs with each value on top (the
# generator stays below it); the body takes the value.
#   gen foreach_gen puti cr end
macro foreach_gen () `while dup gen_pull do` emit ;
