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
# Its tries, defers and arena-scopes are its own: while it is suspended a
# throw in the code that runs it leaves them alone, and arena_current is
# that code's.  A throw in it that no try of its own catches runs its defers
# and goes on from the gen_next that ran it, as if gen_next had thrown; the
# generator is then done.
#
# gen_free of a generator suspended in a gen_yield first ends what it has
# open there, the innermost first and on its own stacks: its defers, its
# finally parts and its arena-scopes (a file it opened is closed).  Nothing
# else of it runs: its catch parts are passed over.  An error one of those
# throws takes its usual way: the rest still run, a catch part around it in
# the generator is given it (the generator then goes on from there to its
# end), and one that nothing catches is thrown by gen_free, the generator
# freed by then.  A gen_yield before the end is an error that ends the
# program ("gen_free: ...").  A generator that is done, or never ran, has
# nothing to end; one that is running cannot be freed.
#
# Generator layout (344 bytes):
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
#   [gen + 144]  try          its innermost try (except.sl's), and
#   [gen + 152]  arena        its innermost arena-scope (arena.sl's), while it
#                             does not run
#   [gen + 160]  defers       its chain of scopes with defers, the same way
#   [gen + 168]  the outermost of that chain, a frame as the compiler's
#                (except.sl): a mask (0), the code a throw calls when it
#                leaves the generator (_gen_left), the caller's chain; the
#                frame's address is gen + 192
#   [gen + 192]  the caller's innermost try and [gen + 200] arena-scope at
#                the last gen_next: what its own outermost ones link to
#   [gen + 208]  its pending errors (except.sl's finally parts) while it does
#                not run, the caller's while it runs
#   [gen + 216]  where a throw that leaves the generator goes on: 0 for
#                throw itself, in gen_free __gen_closed
#   [gen + 224]  gen_free's try, a record as except.sl's (120 bytes)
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

#__gen_guard [* | addr:ptr] -> [*]
# Makes the page at addr inaccessible (mprotect PROT_NONE).
word __gen_guard GEN_GUARD_SIZE 0 syscall.mprotect drop end

const GEN_NEW 0
const GEN_RUNNING 1
const GEN_SUSPENDED 2
const GEN_DONE 3

# The generator's record's size.
const GEN_SIZE 344

# What gen_free throws in a generator that has not finished, to run its
# finally parts (except.sl's _caught, which knows the number, gives it to no
# catch part).
const __GEN_CLOSING -0x67656e636c6f7365

#_gen_left [* | frame:ptr] -> [*]
# A throw's walk of the defers' scopes comes to the generator's outermost
# frame: no try of the generator's catches it.  The generator is done, and
# the error is thrown again in the caller, from its gen_next (throw's
# address is in the record of the try it goes to: a cell except.sl's throw
# sets).
:asm _gen_left {
    mov rax, [r12]
    sub rax, 192                ; gen
    lea rcx, [rel __tls_main]
    cmp qword [rel l2_tls_on], 0
    je .tls1
    mov rcx, [gs:8]
.tls1:
    mov qword [rax], 3          ; done
    mov rdx, [rax + 112]
    mov [rcx + 56], rdx
    mov rdx, [rax + 128]        ; the caller's data stack bounds,
    mov [rcx + 49408], rdx
    mov rdx, [rax + 136]
    mov [rcx + 49416], rdx
    mov rdx, [rax + 200]        ; arena-scope,
    mov [rcx + 32], rdx
    mov rdx, [rax + 184]        ; defers' scopes,
    mov [rcx + 24], rdx
    mov rdx, [rcx + 12312]      ; pending errors (gen_free frees its own)
    mov rsi, [rax + 208]
    mov [rcx + 12312], rsi
    mov [rax + 208], rdx
    mov rdx, [rax + 192]        ; and try back
    mov [rcx + 16], rdx
    mov [rax + 144], rdx        ; (it has none left)
    mov r12, [rax + 56]
    mov r13, [rax + 88]
    mov rbp, [rax + 96]
    mov rsp, [rax + 64]
    mov rsi, [rdx + 112]        ; the error (the try's)
    sub r12, 8
    mov [r12], rsi
    mov rsi, [rax + 216]
    test rsi, rsi
    jnz .closed
    mov rsi, [rdx + 88]
.closed:
    jmp rsi
}
;
noreturn

#gen_new [* | fn_ptr:WordAddr] -> [* | own gen:ptr]
# A generator that will run the word at fn_ptr.
word gen_new
    GEN_SIZE map_alloc GEN_BLOCK_SIZE map_alloc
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
        # (two empty cells above it, where a walk through the callers ends)
        gen @ 72 + base @ GEN_BLOCK_SIZE + 16 - !
        gen @ 176 + &_gen_left !
        gen @ 160 + gen @ 192 + !
        gen @
    end
end
must-use

#gen_push_arg [*, gen:ptr | value] -> [*]
# Pushes a value onto a new generator's data stack (an argument of its word).
word gen_push_arg
    over 8 + @ 8 -
    dup >r swap !
    r> swap 8 + swap !
end

#gen_new_arg [*, fn_ptr:WordAddr | arg] -> [* | own gen:ptr]
# A generator whose word starts with arg on its stack.
word gen_new_arg
    swap gen_new
    dup rot gen_push_arg
end
must-use

#gen_done? [* | gen:ptr] -> [* | flag:flag]
# 1 when the generator's word has returned.
word gen_done? @ GEN_DONE == end

#_gen_recs_free [*, rec:ptr | end:ptr] -> [*]
# Puts except.sl's records from rec to the one before end on its free list
# (those of this thread's block and of its pages: the others are a
# generator's or a task's own).
word _gen_recs_free
    while 2dup != do
        over 64 + @ rot
        dup tls - TLS_SIZE u< over -4096 band @ 0x7365697274324c == or if
            dup 64 + tls TLS_EXC + @ !
            tls TLS_EXC + over !
        end
        drop swap
    end
    2drop
end

#gen_next [* | gen:ptr] -> [*, value | 1] || [*, 0 | 0]  R: [*] -> [*]
# Runs the generator until it yields (its value, then 1) or returns (0 0;
# also for one that had finished).  Throws what the generator's word throws
# and does not catch.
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
    mov rdx, [rcx + 24]         ; the defers' scopes: its in, the caller's
    mov rsi, [rax + 160]        ; after its outermost
    mov [rcx + 24], rsi
    mov [rax + 184], rdx
    mov rdx, [rcx + 12312]      ; the pending errors
    mov rsi, [rax + 208]
    mov [rcx + 12312], rsi
    mov [rax + 208], rdx
    mov rdx, [rcx + 16]         ; the innermost try: its own, the outermost
    mov rsi, [rax + 192]        ; of them linked to the caller's
    cmp rdx, rsi
    jne .try
.try_in:
    mov rdx, [rax + 144]
    mov [rcx + 16], rdx
    mov rdx, [rcx + 32]         ; the innermost arena-scope, the same way
    mov rsi, [rax + 200]
    cmp rdx, rsi
    jne .arena
.arena_in:
    mov rdx, [rax + 152]
    mov [rcx + 32], rdx
    mov rsi, [rax + 16]
    mov qword [rax], 1          ; running
    test rsi, rsi
    jz .first_run
    mov r12, [rax + 8]          ; resume after its gen_yield
    mov r13, [rax + 48]
    mov rbp, [rax + 80]
    mov rsp, rsi
    pop rdx                     ; (a ret would be predicted to go back to the
    jmp rdx                     ; caller: some 15 cycles lost at each switch)
.first_run:
    mov r12, [rax + 8]
    mov r13, [rax + 48]
    xor ebp, ebp
    mov rsp, [rax + 72]
    mov rdi, [rax + 40]
    jmp .call
.try:                           ; another try around than the last time
    mov [rax + 192], rdx
    lea rdi, [rax + 144]
.try_next:
    cmp [rdi], rsi
    je .try_link
    mov rdi, [rdi]
    add rdi, 64
    jmp .try_next
.try_link:
    mov [rdi], rdx
    jmp .try_in
.arena:
    mov [rax + 200], rdx
    lea rdi, [rax + 152]
.arena_next:
    cmp [rdi], rsi
    je .arena_link
    mov rdi, [rdi]
    jmp .arena_next
.arena_link:
    mov [rdi], rdx
    jmp .arena_in
.call:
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
    mov rdx, [rax + 184]        ; its defers' scopes, pending errors, try
    mov [rcx + 24], rdx
    mov rdx, [rax + 208]
    mov [rcx + 12312], rdx
    mov qword [rax + 208], 0
    mov rdx, [rax + 192]
    mov [rcx + 16], rdx
    mov rdx, [rax + 200]        ; and arena-scope
    mov [rcx + 32], rdx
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

#gen_yield [* | value] -> [*]  R: [*] -> [*]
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
    mov rdx, [rcx + 24]         ; the defers' scopes, the pending errors,
    mov rsi, [rax + 184]        ; the innermost try and arena-scope: the
    mov [rcx + 24], rsi         ; caller's in, its out
    mov [rax + 160], rdx
    mov rdx, [rcx + 12312]
    mov rsi, [rax + 208]
    mov [rcx + 12312], rsi
    mov [rax + 208], rdx
    mov rdx, [rcx + 16]
    mov rsi, [rax + 192]
    mov [rcx + 16], rsi
    mov [rax + 144], rdx
    mov rdx, [rcx + 32]
    mov rsi, [rax + 200]
    mov [rcx + 32], rsi
    mov [rax + 152], rdx
    mov r12, [rax + 56]         ; back on the caller's stacks
    mov r13, [rax + 88]
    mov rbp, [rax + 96]
    mov rsp, [rax + 64]
    mov rdx, [rax + 104]
    sub r12, 16
    mov [r12 + 8], rdx
    mov qword [r12], 1
    pop rdx                     ; out of gen_next (no ret, as there)
    jmp rdx
} ;

#__gen_closed [* | err] -> [*, err | 2]
# A throw left a generator gen_free ends: its gen_next gives the error.
word __gen_closed 2 end

#_gen_unwind [* | err] -> (does not return)
# On the stacks of a generator that ends: what is open there ends with the
# error.  With a try of its own by except.sl's throw (whose address its
# record has; gen_free's own record has none until something is thrown), else
# the defers one by one; both come to its outermost frame, _gen_left.
word _gen_unwind
    tls 16 + @ 88 + @ dup if call end
    2drop
    begin
        tls 24 + @ dup 8 - @ tls 24 + swap ! dup 16 - @ call
    again
end
noreturn

#__gen_unwind_start [*] -> (does not return)
# _gen_close's, on the generator's stacks as if its gen_yield had called it.
word __gen_unwind_start
    tls 56 + dup @ 104 + @ !
    __GEN_CLOSING _gen_unwind
end
noreturn

#_gen_close [*, gen:ptr | inner:ptr] -> [* | err]
# Ends what a suspended generator has open: the error that left it, or
# __GEN_CLOSING.  inner is the generator running where it stopped: itself
# (async.sl ends its tasks here too, as generators, inner a task's own or 0).
word _gen_close
    let gen inner in
        gen 104 + inner !
        # the try around it is gen_free's: what is thrown comes back here
        gen 224 + 64 + tls 16 + @ !
        gen 224 + 112 + __GEN_CLOSING !
        gen 216 + &__gen_closed !
        tls 16 + gen 224 + !
        # it goes on in __gen_unwind_start, its gen_yield's place the return address
        gen 16 + dup @ 8 - !
        gen 16 + @ &__gen_unwind_start !
        gen gen_next
        tls 16 + gen 224 + 64 + @ !
        dup 1 == if "gen_free: the generator yields in a defer or finally part, or after a catch part, while it is freed" die end
        0 == if drop __GEN_CLOSING end
    end
end
noinline

#gen_free [* | gen:ptr] -> [*]
# Frees a generator and its stacks.  One that has not finished ends first:
# its open defers, finally parts and arena-scopes run (see the top of the
# file); an error of theirs that nothing in it catches is thrown when it is
# freed.
word gen_free
    dup @ GEN_RUNNING == if "gen_free: the generator is running" die end
    __GEN_CLOSING
    let gen err in
        gen @ GEN_SUSPENDED == if
            gen 160 + @ gen 192 + != gen 144 + @ gen 192 + @ != or if gen gen _gen_close err! end
        end
        gen 208 + @ 0 _gen_recs_free
        gen 224 + 88 + @
        gen 24 + @ GEN_BLOCK_SIZE map_free
        gen GEN_SIZE map_free
        err __GEN_CLOSING == if drop else err swap call drop end
    end
end

#gen_pull [* | gen:ptr] -> [*, value | 1] || [* | 0]
# gen_next for loops: when the generator is done, only 0.
word gen_pull gen_next dup 0 == if nip end end

#gen_each [*, gen:ptr | fn_ptr:Quot] -> [*]
# Calls the quotation fn_ptr [*, ... | value] -> [*, ...] with each value the
# generator yields, then frees the generator.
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

#_gen-register [*] -> [*]
# Compile time: foreach_gen opens a block, for the scans ahead for an `end`
# (a defer's body, a loop around it).
word _gen-register "foreach_gen" ct-parser-register-block-opener end
compile-only
compile-time _gen-register
