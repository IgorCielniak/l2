# except - try ... catch ... end, throw, and error values
#
#   import except.sl
#
#   word load-config
#       try
#           "cfg.json" file_read dup 0 < if throw end
#           parse-config
#       catch                       # [* | err]: the stacks as at try, plus the error
#           dup ENOENT neg == if drop default-config else rethrow end
#       end
#   end
#
#   try "boom" throw_msg catch err_msg eputs ecr end
#   try risky end                   # an error thrown in risky is dropped
#   try work finally cleanup end    # cleanup runs either way; an error goes on after it
#
# `throw [* | err]` ends the innermost running try's body: the data stack,
# the return stack (`for` counters, `with` locals, `>r` cells) and the
# native stack are put back as they were at its `try`, the defers of the
# scopes left on the way run (the latest first, see below), and its
# `catch` part runs with the error on top.  A body that ends normally skips
# the catch part.  Both ways meet at `end`, so the catch part leaves the
# stack as deep as the body does, counting the error it is given (the
# stack effect check sees the two ways as an if and its else).  A thrown
# error with no try around it is printed to stderr ("uncaught error: ...")
# and the program exits 70.
#
# An error is a cell: a small integer code (the stdlib's convention is a
# negative errno: `ENOENT neg throw`), or an error record (err_new,
# throw_msg) holding a code and a message.  err_code and err_msg read
# either kind; a code's message is its strerror.  Codes are kept between
# -65535 and 65535: a value above that is taken for a record's address.
#
# `try ... finally ... end` runs the finally part after the body whether
# it ended normally or by a throw; after a throw the error goes on (it is
# thrown again) at `end`.  The finally part runs with the stack as the
# body left it, or as it was at try, so a body there leaves the stack as
# deep as it found it.  To catch and clean up both, nest a try ... catch
# in a try ... finally.
#
# Leave a try only by its end (or a throw): a `ret`, `exit` or `break`
# out of a try's body leaves its handler in place.  At most 256 tries can
# be open in each other.  async.sl's tasks each have their own innermost
# try, and so does each OS thread; a throw that leaves a generator (gen.sl)
# goes on from the gen_next that ran it.
#
# l2s's eval (eval.sl, l2 repl) runs tries as a program does.
#
# Compile-time code throws and catches the same way (it has no defers).  An
# error it does not catch stops the compilation (ct-uncaught-throw), at the
# call that threw it.  A throw does not leave an event handler, a hook or an
# immediate word for a try around the code that made the compiler run it.  (A
# code's err_msg is "Unknown error" there: strerror uses match.)
#
# Under -O3 a word holding a try is compiled with its stacks in memory
# across the try (its _try_save returns twice, as C's setjmp), or as at
# -O2 when the code after the try reads a value made before it or the try
# is inside a `with` block or a `for` loop, or over cells `>r` moved; every level keeps the registers a caller
# relies on across a call (rbx, r14, r15) as they were at try.

import stdlib.sl
import errno.sl
import hma.sl

# The innermost try's record (0: none) is the thread block's cell 16,
# which async.sl keeps per task, as cell 24: the chain of the scopes with
# defers left on a throw (the compiler links a scope with a defer and a call
# that may throw: a frame of three cells, the scope before it, the code
# running its defers and the mask of those that ran; the cell holds its
# rbp).  The rest is in a block of its own
# (__exc_mem):
#   +0   the free records' list
#   +8   the error being caught
#   +16  how many of its 256 records were ever taken
#   +24  the innermost finally part running (0: none; async.sl and gen.sl
#        keep it per task and generator): a record, its first cell the
#        pending error (__EXC_NONE: none), at +64 the
#        finally part around it
#   +32  the records, 120 bytes each:
#         rbx, rbp, r12, r13, r14, r15, rsp, the address to go on at,
#         the record around it, the chain of defers' scopes, the finally
#         part running, throw's address (for gen.sl), at +96 the data
#         stack's bounds (core.sl's TLS_DSTACK) and at +112 the error thrown to it (a defer run on the way may catch
#         errors of its own, or let other code run and throw)
#   +30864  pages of more records, linked: for tasks and generators that each
#         have a try open when all of those are taken
#   +30872  __rec_pages_free once there are any: sched_free calls it
const __EXC_RECORDS 32
const __EXC_PAGES 30864
const __EXC_MAX 256
const __EXC_REC_SIZE 120
# (such a page: this, the next page, a cell free, then the records; gen.sl
# knows it too)
const __EXC_PAGE_MARK 0x7365697274324c
const __EXC_PAGE_RECORDS 33
# (what gen.sl's gen_free throws in a generator that has not finished: its
# __GEN_CLOSING)
const __GEN_CLOSING -0x67656e636c6f7365
# (no pending error: not a code, not an address)
const __EXC_NONE -9223372036854775808


#__exc_mem [*] -> [* | addr:ptr]
# The state's block.
:asm __exc_mem [*] -> [* | addr:ptr:rax] {
    lea rax, [rel __tls_main]
    cmp qword [rel l2_tls_on], 0
    je .tls1
    mov rax, [gs:8]
.tls1:
    add rax, 12288
}
;

#exc_depth [*] -> [* | n:int]
# How many tries are running (their bodies, not their catch parts).
word exc_depth
    0 tls 16 + @
    while dup 0 != do swap 1 + swap 64 + @ end
    drop
end

#__rec_paged? [* | rec:ptr] -> [* | flag:flag]
# The record is one of a page's.
word __rec_paged? -4096 band @ __EXC_PAGE_MARK == end

#__rec_pages_free [*] -> [*]
# Unmaps the pages when all their records are free.
word __rec_pages_free
    __exc_mem 0
    let mem open in
        mem __EXC_PAGES + @
        while dup do open __EXC_PAGE_RECORDS + open! 8 + @ end
        drop
        mem @
        while dup do dup __rec_paged? if open 1 - open! end 64 + @ end
        drop
        open if ret end
        # (off the free list, then unmapped)
        mem
        while dup @ do
            dup @ dup __rec_paged? if 64 + @ over swap ! else nip 64 + end
        end
        drop
        mem __EXC_PAGES + @
        while dup do dup 8 + @ swap 4096 map_free end
        drop
        mem __EXC_PAGES + 0 !
        mem __EXC_PAGES + 8 + 0 !
    end
end

#__rec_page [*] -> [* | rec:ptr]
# A page of records: the last one, the others on the free list.
word __rec_page
    exc_depth __EXC_MAX >= if "try: more than 256 tries are open in each other" die end
    4096 map_alloc __exc_mem __EXC_PAGES +
    let page pages in
        page __EXC_PAGE_MARK !
        page 8 + pages @ !
        pages page !
        pages 8 + &__rec_pages_free !
        page 24 +
        __EXC_PAGE_RECORDS 1 - for
            dup 88 + &throw !
            dup __rec_free
            __EXC_REC_SIZE +
        end
        dup 88 + &throw !
    end
end
noinline

#__rec_fresh [*] -> [* | rec:ptr]
# A record never taken before (the free list has none).
word __rec_fresh
    __exc_mem 16 + @ dup __EXC_MAX >= if drop __rec_page ret end
    dup 1 + __exc_mem 16 + swap !
    __EXC_REC_SIZE * __exc_mem __EXC_RECORDS + +
    # (it stays there: gen_free throws by it)
    dup 88 + &throw !
end
noinline

#_try_push [*] -> [* | rec:ptr]
# A record for a try being entered, made the innermost.  (Not inlined, so
# that a try's own code stays short.)
word _try_push
    tls 0 let t rec in
        t TLS_EXC + @ rec!
        rec if t TLS_EXC + rec 64 + @ ! else __rec_fresh rec! end
        rec 64 + t 16 + @ !
        rec 72 + t 24 + @ !
        rec 80 + t TLS_EXC 24 + + @ !
        rec 96 + t TLS_DSTACK + @ !
        rec 104 + t TLS_DSTACK 8 + + @ !
        t 16 + rec !
        rec
    end
end
noinline

#_try_save [* | rec:ptr] -> [* | flag:flag]
# Saves the registers in rec and pushes 1; a throw to rec comes back
# here, as from this call, with 0 pushed instead (and the stacks as they
# were before rec was pushed).
:asm _try_save {
    mov rax, [r12]
    mov [rax], rbx
    mov [rax + 8], rbp
    mov rcx, r12
    add rcx, 8
    mov [rax + 16], rcx
    mov [rax + 24], r13
    mov [rax + 32], r14
    mov [rax + 40], r15
    lea rcx, [rsp + 8]
    mov [rax + 48], rcx
    mov rcx, [rsp]
    mov [rax + 56], rcx
    mov qword [r12], 1
}
;
returns-twice

#__try_resume [* | rec:ptr] -> [*]
# Puts back the registers saved in rec and goes on after its _try_save,
# with 0 pushed.
:asm __try_resume {
    mov rax, [r12]
    mov rbx, [rax]
    mov rbp, [rax + 8]
    mov r12, [rax + 16]
    mov r13, [rax + 24]
    mov r14, [rax + 32]
    mov r15, [rax + 40]
    mov rsp, [rax + 48]
    mov rcx, [rax + 56]
    sub r12, 8
    mov qword [r12], 0
    jmp rcx
}
;
noreturn

#__rec_free [* | rec:ptr] -> [*]
# Puts the record on the free list.
word __rec_free
    dup 64 + __exc_mem @ !
    __exc_mem swap !
end

#_try_pop [*] -> [*]
# The innermost try's body ended normally: its record goes.
word _try_pop
    tls dup 16 + @ let t rec in
        t 16 + rec 64 + @ !
        # (on the free list)
        rec 64 + t TLS_EXC + @ !
        t TLS_EXC + rec !
    end
end

# A try's record in memory of the caller's own, not one of the 256
# (taskgroup.sl: one per task and group): _try_enter, then _try_save, and on
# either way out _try_leave or _try_thrown.

#_try_enter [* | rec:ptr] -> [*]
# rec (120 bytes) made the innermost try's record, its error none.
word _try_enter
    tls let rec t in
        rec 64 + t 16 + @ !
        rec 72 + t 24 + @ !
        rec 80 + t TLS_EXC 24 + + @ !
        rec 88 + &throw !
        rec 96 + t TLS_DSTACK + @ !
        rec 104 + t TLS_DSTACK 8 + + @ !
        rec 112 + __EXC_NONE !
        t 16 + rec !
    end
end

#_try_leave [* | rec:ptr] -> [*]
# The body ended normally.
word _try_leave 64 + @ tls 16 + swap ! end

#_try_threw? [* | rec:ptr] -> [* | flag:flag]
# An error was thrown to rec: this code (a defer's, say) runs on its way.
word _try_threw? 112 + @ __EXC_NONE != end

#_try_thrown [* | rec:ptr] -> [* | err]
# First after a throw to rec: the error (also gen_free's end of a generator,
# __GEN_CLOSING), rec off the free list again.
word _try_thrown
    64 + @ tls TLS_EXC + swap !
    __exc_mem 8 + @
end

#_caught [*] -> [* | err]
# The error a catch part was given.  (gen_free's end of a generator, which
# is no error, goes on: only its defers and finally parts run.)
word _caught
    __exc_mem 8 + @
    dup __GEN_CLOSING == if throw end
end
noinline

#err? [* | x:any] -> [* | flag:flag]
# x is an error record (not a code).
word err?
    dup 65535 > if
        @ 0x5252454c32 ==
    else
        drop 0
    end
end

#__err_fill [*, code:int, addr:ptr, len:int | err:ptr] -> [* | err:ptr]
# The record's cells.  (An :asm word: compile-time code's string is one
# value there, which :asm code is given as its two cells.)
:asm __err_fill {
    mov rax, [r12]
    mov rcx, 0x5252454c32
    mov [rax], rcx
    mov rcx, [r12 + 8]
    mov [rax + 24], rcx
    mov rcx, [r12 + 16]
    mov [rax + 16], rcx
    mov rcx, [r12 + 24]
    mov [rax + 8], rcx
    add r12, 24
    mov [r12], rax
}
;

#__err_msg_fill [*, addr:ptr, len:int | err:ptr] -> [* | err:ptr]
# __err_fill with code 1.
:asm __err_msg_fill {
    mov rax, [r12]
    mov rcx, 0x5252454c32
    mov [rax], rcx
    mov qword [rax + 8], 1
    mov rcx, [r12 + 8]
    mov [rax + 24], rcx
    mov rcx, [r12 + 16]
    mov [rax + 16], rcx
    add r12, 16
    mov [r12], rax
}
;

#err_new [*, code:int, addr:ptr | len:int] -> [* | own err:ptr]
# An error record with the code and the message (the text is kept, not
# copied: a literal, or memory that outlives the error).
word err_new 32 halloc __err_fill end
must-use

#err_copy [*, code:int, addr:ptr | len:int] -> [* | own err:ptr]
# An error record with the code and a copy of the message, which err_free
# frees with it.
word err_copy
    dup 32 + halloc let code addr len err in
        err 32 + addr len memcpy 2drop
        code err 32 + len err __err_fill
    end
end
must-use

#err_free [* | err:any] -> [*]
# Frees an error record (a code: nothing).
word err_free
    dup err? if dup 0 ! hfree else drop end
end

#err_code [* | err:any] -> [* | code:int]
# The code of an error: a record's, or the code itself.
word err_code
    dup err? if 8 + @ end
end

#err_msg [* | err:any] -> [*, addr:ptr | len:int]
# The message of an error: a record's, or the code's strerror.
word err_msg
    dup err? if
        dup 16 + @ swap 24 + @
    else
        strerror
    end
end

#eval_guard [*] -> [*, depth, push, pop, caught, msg | free]
# eval.sl's hook: eval runs eval'd code inside a try, so a throw the code
# does not catch ends that eval, not the program.
word eval_guard &exc_depth &_try_push &_try_pop &_caught &err_msg &err_free end

#err_is? [*, err:any | code:int] -> [*, err:any | flag:flag]
# The error (kept) has that code.
word err_is? over err_code == end

ifdef L2_DEBUG_NAMES
# With --debug the report names the word that threw.  Cells of the state's
# block after the records:
#   +30752  1 when the error the next throw is given was thrown before
#           (rethrow's, a finally part's, a generator's): the first throw's
#           place is kept
#   +30760  the native stack's 12 cells at the last throw, from the return
#           address into throw on (0s past the stack's end)

#__exc_note [*] -> [*]
# At throw's start: keeps the place it was called from.
:asm __exc_note {
    lea rax, [rel __tls_main]
    cmp qword [rel l2_tls_on], 0
    je .tls1
    mov rax, [gs:8]
.tls1:
    add rax, 43040              ; TLS_EXC + 30752
    xor ecx, ecx
    xchg rcx, [rax]
    test rcx, rcx
    jnz .kept
.copy:
    lea rsi, [rsp + rcx * 8]
    test esi, 4095
    jnz .read
    ; (a page the stack may end at: rt_sigprocmask of no known "how" only
    ; tells whether the cell can be read, -EFAULT)
    push rax
    push rcx
    mov eax, 14
    mov edi, -1
    xor edx, edx
    mov r10d, 8
    syscall
    mov rdi, rax
    pop rcx
    pop rax
    xor edx, edx
    cmp rdi, -14
    je .end
.read:
    mov rdx, [rsp + rcx * 8]
    mov [rax + rcx * 8 + 8], rdx
    inc rcx
    cmp rcx, 12
    jb .copy
    jmp .kept
.end:
    mov [rax + rcx * 8 + 8], rdx
    inc rcx
    cmp rcx, 12
    jb .end
.kept:
}
;

#__exc_again [*] -> [*]
# The next throw's error was thrown before.
word __exc_again __exc_mem 30752 + 1 ! end

#_exc_place [* | addr:ptr] -> [*]
# The place of the last throw copied to addr (96 bytes), to be put back by
# _exc_place_back when its error is thrown again after others.
word _exc_place __exc_mem 30760 + 96 memcpy 2drop end

#_exc_place_back [* | addr:ptr] -> [*]
word _exc_place_back __exc_mem 30760 + swap 96 memcpy 2drop end

#__exc_caller [*, addr | cell] -> [*, name, name_len, addr | cell]
# The word the address is in (--debug's table; a length of 0: none), and
# the return address of its caller among the cells kept (0: not known), its
# cell the last one read before.
:asm __exc_caller {
    mov r8, [r12 + 8]
    dec r8
    call __l2_crash_word
    push rsi
    push rdx
    call __l2_crash_frame
    pop rdx
    pop rsi
    mov rdi, [r12]
    sub r12, 16
    mov [r12 + 24], rsi
    mov [r12 + 16], rdx
    mov qword [r12 + 8], 0
    test rax, rax
    js .done
    shr rax, 3
    lea rdi, [rdi + rax + 1]
    mov [r12], rdi
    cmp rdi, 12
    jae .done
    lea rcx, [rel __tls_main]
    cmp qword [rel l2_tls_on], 0
    je .tls1
    mov rcx, [gs:8]
.tls1:
    mov rcx, [rcx + rdi * 8 + 43048]
    mov [r12 + 8], rcx
.done:
}
;

#__exc_thrower [*] -> [*, addr:ptr | len:int]
# The name of the word that threw the last error: the first on the way out
# of throw that is not one of throw's own (len 0: not known).
word __exc_thrower
    __exc_mem 30760 + @ 0
    let at cell_ in
        while at do
            at cell_ __exc_caller cell_! at!
            let a n in
                n 0 == if break end
                a n "throw" streq a n "throw_msg" streq or a n "rethrow" streq or not if a n ret end
            end
        end
        ""
    end
end
endif

#__uncaught [* | err:any] -> [*]
# No try runs: reports the error (with --debug, and the word that threw it)
# and exits 70.
word __uncaught
    "uncaught error: " ewrite_buf
    dup err_msg ewrite_buf
    dup err? not if
        " (" ewrite_buf dup 0 < if "-" ewrite_buf end dup abs uint>str ewrite_buf ")" ewrite_buf
    end
    drop ecr
ifdef L2_DEBUG_NAMES
    # (compile-time code has no such names)
    CT not if __exc_thrower else 0 0 end
    dup if "  thrown in word " ewrite_buf ewrite_buf ecr else 2drop end
endif
    70 _exit_uncaught
end
noreturn

#throw [* | err:any] -> [*]
# Ends the innermost try's body with the error (see the top of the file).
# The try stays the innermost while the defers run: one that throws goes on
# to its catch part with the new error, past the defers that ran.
word throw
ifdef L2_DEBUG_NAMES
    __exc_note
endif
    tls 16 + @ dup 0 == if drop __uncaught end
    dup 112 + rot !
ifdef L2_DEBUG_NAMES
    dup 88 + &rethrow !
elsedef
    dup 88 + &throw !
endif
    # (the defers of the scopes left, the innermost first)
    while tls 24 + @ over 72 + @ != do
        tls 24 + @ dup 8 - @ tls 24 + swap ! dup 16 - @ call
    end
    # (and the finally parts left)
    while __exc_mem 24 + @ over 80 + @ != do
        __exc_mem 24 + @ dup 64 + @ __exc_mem 24 + swap ! __rec_free
    end
    tls let rec t in
        t TLS_DSTACK + rec 96 + @ !
        t TLS_DSTACK 8 + + rec 104 + @ !
        t TLS_EXC 8 + + rec 112 + @ !
        t 16 + rec 64 + @ !
        # (on the free list)
        rec 64 + t TLS_EXC + @ !
        t TLS_EXC + rec !
        rec __try_resume
    end
end
noreturn

#rethrow [* | err:any] -> [*]
# Throws the error again (from a catch part, to the try around it).
word rethrow
ifdef L2_DEBUG_NAMES
    __exc_again
endif
    throw
end
noreturn

#throw_msg [*, addr:ptr | len:int] -> [*]
# Throws a new error record with the message (code 1).
word throw_msg 32 halloc __err_msg_fill throw end
noreturn

#__fin_push [* | err:any] -> [*]
# A finally part's pending error is kept.
word __fin_push
    __exc_mem @ dup if dup 64 + @ __exc_mem swap ! else drop __rec_fresh end
    tuck swap !
    dup 64 + __exc_mem 24 + @ !
    __exc_mem 24 + swap !
end
noinline

#_fin_none [*] -> [*]
# The body before a finally part ended normally: no error is pending (the
# try's record is the finally part's).
word _fin_none
    tls 16 + @
    dup 64 + @ tls 16 + swap !
    dup __EXC_NONE !
    dup 64 + __exc_mem 24 + @ !
    __exc_mem 24 + swap !
end

#_fin_caught [*] -> [*]
# The body before a finally part threw: its error is pending.
word _fin_caught __exc_mem 8 + @ __fin_push end

#_fin_end [*] -> [*]
# The end of a finally part: a pending error is thrown again.
word _fin_end
    __exc_mem 24 + @
    dup 64 + @ __exc_mem 24 + swap !
    dup @ swap __rec_free
ifdef L2_DEBUG_NAMES
    dup __EXC_NONE != if __exc_again end
endif
    dup __EXC_NONE == if drop else throw end
end

#try [*] -> [*]
# Compile time: opens a try's body (see the top of the file).
word try
    "try_catch" ct-label-new
    "try_end" ct-label-new
    "word" "_try_push" ct-op-emit
    "word" "_try_save" ct-op-emit
    over "branch_zero" swap ct-op-emit
    "try" ct-control-frame-new
    swap "end" swap ct-control-set
    swap "catch" swap ct-control-set
    # (no catch part: an error is dropped)
    "word" "_try_pop" ct-control-add-close-op
    dup "end" ct-control-get? "jump" swap ct-control-add-close-op
    dup "catch" ct-control-get? "label" swap ct-control-add-close-op
    "word" "_caught" ct-control-add-close-op
    "word" "drop" ct-control-add-close-op
    dup "end" ct-control-get? "label" swap ct-control-add-close-op
    ct-control-push
end
immediate compile-only

#__try-frame [*] -> [* | frame:ptr]
# Compile time: the try frame a catch or finally closes.
word __try-frame
    ct-control-depth 0 == if "'catch' or 'finally' outside a try" ct-parser-error end
    ct-control-pop
    dup "type" ct-control-get? "try" string-equal? not if
        "'catch' or 'finally' outside a try" ct-parser-error
    end
end
compile-only

#catch [*] -> [*]
# Compile time: ends a try's body; the catch part runs after a throw.
word catch
    __try-frame >r
    "word" "_try_pop" ct-op-emit
    r@ "end" ct-control-get? "jump" swap ct-op-emit
    r@ "catch" ct-control-get? "label" swap ct-op-emit
    "word" "_caught" ct-op-emit
    "catch" ct-control-frame-new
    r@ "end" ct-control-get? "end" swap ct-control-set
    dup "end" ct-control-get? "label" swap ct-control-add-close-op
    ct-control-push
    r> drop
end
immediate compile-only

#finally [*] -> [*]
# Compile time: ends a try's body; the finally part runs after it either way.
word finally
    __try-frame >r
    "word" "_fin_none" ct-op-emit
    r@ "end" ct-control-get? "jump" swap ct-op-emit
    r@ "catch" ct-control-get? "label" swap ct-op-emit
    "word" "_fin_caught" ct-op-emit
    r@ "end" ct-control-get? "label" swap ct-op-emit
    "finally" ct-control-frame-new
    "word" "_fin_end" ct-control-add-close-op
    ct-control-push
    r> drop
end
immediate compile-only

#__exc_register [*] -> [*]
# Compile time: try opens a block that end closes (for the compiler's
# scans ahead for an end).
word __exc_register
    "try" ct-parser-register-block-opener
end
immediate compile-only
__exc_register
