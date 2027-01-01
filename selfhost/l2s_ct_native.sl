# Compile-time code run by the machine: its stacks, its memory, its system
# calls.

# ---- Native code that switches stacks, at compile time ----------------------
#
# In the compile-time VM an :asm word compile-time code runs is native code,
# and a word pointer compile-time code makes (&name) is the address of a stub
# that runs the word in the VM when native code calls it.  Native code may
# switch stacks, as a coroutine does (gen.sl's generators, async.sl's tasks, a
# program's own): so that compile-time execution follows it as it would run
# natively, a word native code calls runs in a context of its own, a mapping
# (ctx-block-size; one finished is kept for the next) with
#   - its native stack, l2s's data and return stacks (where the VM's calls
#     nest: the native stack a coroutine library makes is small);
#   - the VM's state (the compile-time data, return and loop stacks, the
#     call stack: ctx-save's cells; not ct-locs, the places compiled
#     code names, one table for them all), its arrays in
#     the order of the VM's own (so their checks hold);
#   - the native stacks it was called with: its data stack goes on from
#     the native one (a value below its own is taken from there, its
#     result is left there), and the :asm words it runs get those stacks.
# A native call that comes back to a context other than the one last
# running (a coroutine resumed or suspended) puts that context's state in
# the VM.  Native code may start threads that call such words: the VM runs
# one context at a time, under a lock every native call lets go of.

var ctx-cur                     # the context whose state is the VM's (0: the outermost)
var ctx-outer                   # the outermost's record (its state while another's is in)
var ctx-vacant                  # the VM holds no context's state (one finished)
var ctx-entry-fn                # &ctx-enter, for ct-native-stub

# A context's mapping: its native stack (32 MiB), l2s's data and return
# stacks (1 MiB each), a guard page under each of the three, the compile-time data, return and loop
# stacks (2 MiB each), the call stack and its calls' places (32 MiB each,
# as ct-cstack: room for ct-max-depth), its record, asm-run's scratch
# (512 KiB).
[*] -> [* | int]
inline word ctx-block-size 0x6884000 end
[*] -> [* | int]
inline word ctx-arrays 0x2203000 end
[*] -> [* | int]
inline word ctx-rec-at 0x6803000 end

# The VM's state into the record.
[* | rec:Ctx:rdi] -> [*]
:asm ctx-save {
    mov rax, [rel v_ct_sp]
    mov [rdi + 16], rax
    mov rax, [rel v_ct_floor]
    mov [rdi + 24], rax
    mov rax, [rel v_ct_rp]
    mov [rdi + 32], rax
    mov rax, [rel v_ct_lp]
    mov [rdi + 40], rax
    mov rax, [rel v_cs_n]
    mov [rdi + 48], rax
    mov rax, [rel v_ct_op_loc]
    mov [rdi + 64], rax
    mov rax, [rel v_ct_cfloor]
    mov [rdi + 72], rax
    mov rax, [rel v_bi_depth]
    mov [rdi + 80], rax
    mov rax, [rel v_ct_tail]
    mov [rdi + 88], rax
    mov rax, [rel v_ct_calls]
    mov [rdi + 96], rax
    mov rax, [rel v_ct_stack]
    mov [rdi + 104], rax
    mov rax, [rel v_ct_rstack]
    mov [rdi + 112], rax
    mov rax, [rel v_ct_lstack]
    mov [rdi + 120], rax
    mov rax, [rel v_ct_cstack]
    mov [rdi + 128], rax
} ;

# The record's state into the VM.
[* | rec:any:rdi] -> [*]
:asm ctx-load {
    mov rax, [rdi + 16]
    mov [rel v_ct_sp], rax
    mov rax, [rdi + 24]
    mov [rel v_ct_floor], rax
    mov rax, [rdi + 32]
    mov [rel v_ct_rp], rax
    mov rax, [rdi + 40]
    mov [rel v_ct_lp], rax
    mov rax, [rdi + 48]
    mov [rel v_cs_n], rax
    mov rax, [rdi + 64]
    mov [rel v_ct_op_loc], rax
    mov rax, [rdi + 72]
    mov [rel v_ct_cfloor], rax
    mov rax, [rdi + 80]
    mov [rel v_bi_depth], rax
    mov rax, [rdi + 88]
    mov [rel v_ct_tail], rax
    mov rax, [rdi + 96]
    mov [rel v_ct_calls], rax
    mov rax, [rdi + 104]
    mov [rel v_ct_stack], rax
    mov rax, [rdi + 112]
    mov [rel v_ct_rstack], rax
    mov rax, [rdi + 120]
    mov [rel v_ct_lstack], rax
    mov rax, [rdi + 128]
    mov [rel v_ct_cstack], rax
} ;

# The outermost context's record (made at the first need), asm-run's
# scratch 0x1000 after it, as in a context's mapping.
[*] -> [* | rec:any]
word ctx-outer-rec
    ctx-outer @ dup 0 == if
        drop 0x81000 zero-pages dup ctx-outer swap !
    end
end

# The context's state put in the VM (0: the outermost's), the state there
# kept in its own.
[* | ctx:ptr] -> [*]
word ctx-install
    let c in
        ctx-vacant @ 0 == ctx-cur @ c == and if ret end
        ctx-vacant @ 0 == if
            ctx-cur @ dup 0 == if drop ctx-outer-rec end ctx-save
        end
        c dup 0 == if drop ctx-outer-rec end ctx-load
        ctx-cur c ! ctx-vacant 0 !
    end
end

# The VM runs a word native code called.
[*] -> [* | bool]
word ctx-native?
    ctx-vacant @ 0 == ctx-cur @ 0 != and
end

# In a word native code called, the values below its own taken from the
# native stack it was called with (as many as it takes to have n): 1 when
# it has them.  (Only at the bottom of its stack: not in a macro's frame.)
[* | n:int] -> [* | bool]
word ct-reach
    let n in
        ctx-native? not if 0 ret end
        ct-floor @ ct-stack != if 0 ret end
        ctx-cur @ n ct-sp @ ct-floor @ - Value.size / -
        let c:Ctx k in
            k 0 <= if 1 ret end
            # the values there moved up k places, the new ones under them
            ct-sp @ ct-floor @ - Value.size /
            let len in
                len for
                    ct-floor @ r@ 1 - Value.[] val@
                    ct-floor @ r@ 1 - k + Value.[] rot rot val-put
                end
            end
            k for
                ct-floor @ k r@ - Value.[]
                0 c.nsp@ 8 r@ 1 - * + @ val-put
            end
            ct-sp ct-sp @ k Value.[] !
            k 8 * c.nsp+!
            1
        end
    end
end

# The compile-time stack's values as native cells ending at top (as
# asm-run passes them, the bottom one highest): the stack pointer.
[* | top:ptr] -> [* | sp:ptr]
word ctx-cells-out
    let top in
        top 0
        let sp i in
            while ct-floor @ i Value.[] ct-sp @ < do
                ct-floor @ i Value.[] val@
                let k v in
                    k 1 == if
                        -16 sp+!
                        v str-text sp swap ! sp 8 + swap !
                    else
                        -8 sp+!
                        k 0 == if
                            sp v !
                        else
                            k 7 == if
                                sp 0 !
                            else
                                k 6 == if
                                    sp v StrRec.size + !
                                else
                                    sp 0x4c32 48 shl k 32 shl bor v l2s-base @ - 3 shr bor !
                                end
                            end
                        end
                    end
                end
                1 i+!
            end
            sp
        end
    end
end

# The VM's lock: 0 free, 1 held, 2 held with threads waiting (futex).
var ctx-lock-cell

# Set by a thread that has waited 5 ms for it: a loop of compile-time code,
# which may never end, gives way then (ctx-give-way).
var ctx-want

[*] -> [*]
:asm ct-vm-lock {
    xor eax, eax
    mov ecx, 1
    lock cmpxchg [rel v_ctx_lock_cell], rcx
    jz .done
.wait:
    mov eax, 2
    xchg rax, [rel v_ctx_lock_cell]
    test rax, rax
    jz .done
    lea rdi, [rel v_ctx_lock_cell]
    mov esi, 128
    mov edx, 2
    push 5000000
    push 0
    mov r10, rsp
    mov eax, 202
    syscall
    add rsp, 16
    cmp rax, -110
    jne .wait
    mov qword [rel v_ctx_want], 1
    jmp .wait
.done:
} ;

[*] -> [*]
:asm ct-vm-unlock {
    xor eax, eax
    xchg rax, [rel v_ctx_lock_cell]
    cmp rax, 2
    jne .done
    lea rdi, [rel v_ctx_lock_cell]
    mov esi, 129
    mov edx, 1
    mov eax, 202
    syscall
.done:
} ;

# The lock let go for 0.1 ms, for the thread that waits.
[*] -> [*]
:asm ct-vm-pass {
    mov qword [rel v_ctx_want], 0
    xor eax, eax
    xchg rax, [rel v_ctx_lock_cell]
    lea rdi, [rel v_ctx_lock_cell]
    mov esi, 129
    mov edx, 1
    mov eax, 202
    syscall
    push 100000
    push 0
    mov rdi, rsp
    xor esi, esi
    mov eax, 35
    syscall
    add rsp, 16
} ;

# Where a word pointer's stub goes (rdi the word's entry), called by
# native code (r12 its data stack, r13 its return stack): the lock taken,
# a context's mapping made, ctx-enter run on its stacks, then the mapping
# gone, the lock let go; r12 the data stack after, rbp and r13 kept.
[*] -> [*]
:asm ct-native-stub {
    push rbp
    push rbx
    push r13
    push r14
    push r15
    mov r14, rdi
    xor eax, eax
    mov ecx, 1
    lock cmpxchg [rel v_ctx_lock_cell], rcx
    jz .locked
.wait:
    mov eax, 2
    xchg rax, [rel v_ctx_lock_cell]
    test rax, rax
    jz .locked
    lea rdi, [rel v_ctx_lock_cell]
    mov esi, 128
    mov edx, 2
    push 5000000
    push 0
    mov r10, rsp
    mov eax, 202
    syscall
    add rsp, 16
    cmp rax, -110
    jne .wait
    mov qword [rel v_ctx_want], 1
    jmp .wait
.locked:
    push r12
    xor eax, eax
    xchg rax, [rel ctx_2dspare_global]
    test rax, rax
    jnz .kept
    xor edi, edi
    mov rsi, 0x6884000
    mov edx, 3
    mov r10d, 0x24022
    mov r8, -1
    xor r9d, r9d
    mov eax, 9
    syscall
    mov r15, rax
    ; (the guard pages: under the native stack, l2s's data stack and its
    ; return stack, whichever a deep recursion fills first)
    mov rdi, rax
    call .guard
    lea rdi, [r15 + 0x2001000]
    call .guard
    lea rdi, [r15 + 0x2102000]
    call .guard
    mov rax, r15
.kept:
    mov r15, rax
    pop rdx
    mov rbx, rsp
    mov rcx, r13
    lea rsp, [r15 + 0x2001000]
    lea r13, [r15 + 0x2203000]
    ; (the cells above an empty data stack may be read)
    lea r12, [r15 + 0x2102000 - 64]
    sub r12, 32
    mov [r12 + 24], r15
    mov [r12 + 16], r14
    mov [r12 + 8], rdx
    mov [r12], rcx
    xor ebp, ebp
    push rbx
    push r15
    call [rel v_ctx_entry_fn]
    mov rax, [r12]
    pop r15
    pop rbx
    mov rsp, rbx
    push rax
    mov rdi, r15
    xchg rdi, [rel ctx_2dspare_global]
    test rdi, rdi
    jz .unlock
    mov rsi, 0x6884000
    mov eax, 11
    syscall
.unlock:
    xor eax, eax
    xchg rax, [rel v_ctx_lock_cell]
    cmp rax, 2
    jne .unlocked
    lea rdi, [rel v_ctx_lock_cell]
    mov esi, 129
    mov edx, 1
    mov eax, 202
    syscall
.unlocked:
    pop r12
    pop r15
    pop r14
    pop r13
    pop rbx
    pop rbp
    ret
.guard:
    mov esi, 4096
    xor edx, edx
    mov eax, 10
    syscall
    ret
} ;

# A word native code called through its pointer, run in a context of its
# own (block its mapping, nsp and nr13 the stacks it was called with): the
# native data stack after it.
[*, block:ptr, entry:Entry, nsp:ptr | nr13:ptr] -> [* | nsp:ptr]
word ctx-enter
    let b e nsp nr13 in
        b ctx-rec-at +
        let c:Ctx in
            nsp c.nsp! nr13 c.nrsp!
            ctx-vacant @ 0 == if
                ctx-cur @ dup 0 == if drop ctx-outer-rec end ctx-save
            end
            # (its state: arrays of its own, empty; the calls running counted
            # as they were, the place of the code that called it)
            ct-calls @ ct-op-loc @
            let calls loc in
                c ctx-save
                b ctx-arrays +
                let a in
                    a c.sp! a c.floor!
                    a 0x200000 + c.rp! a 0x400000 + c.lp!
                    0 c.frames! loc c.loc! 0 c.cfloor!
                    0 c.depth! 0 c.tail! calls c.calls!
                    a c.stack! a 0x200000 + c.rstack! a 0x400000 + c.lstack!
                    a 0x600000 + c.cstack!
                end
            end
            c ctx-load ctx-cur c ! ctx-vacant 0 !
            e ct-call
            c.nsp@ ctx-cells-out
            ctx-vacant 1 ! ctx-cur 0 !
        end
    end
end

# native-run, the lock let go for its time, and this context's state put
# back in the VM after it (the call may come back after others ran).
[*, code:any, sp:ptr | rp:ptr] -> [* | sp:any]
word ctx-native-call
    ctx-cur @ ctx-vacant @
    let code sp rp me vac in
        ct-vm-unlock
        tw-rec @ if
            code sp rp tw-rec @ tw-rec 0 ! tw-run
        else
            code sp rp native-run
        end
        ct-vm-lock
        me ctx-install
    end
end

# Another thread's compile-time code runs, then this context's goes on.
[*] -> [*]
word ctx-give-way
    ctx-cur @
    let me in
        ct-vm-pass
        ct-vm-lock
        me ctx-install
    end
end
noinline

var cb-body-at OutKept          # the output's obuf, on and a buffer for a callback's entry text

# The text written from here goes to a buffer of its own (see cb-text-end).
[*] -> [*]
word cb-text-begin
    cb-body-at
    let k:OutKept in
        k.own@ 0 == if 65536 halloc k.own! end
        obuf @ k.buf! on @ k.len!
        obuf k.own@ ! on 0 !
    end
end

# The text written since cb-text-begin: the entry's :asm body, and written
# to the output as it would have been.
[* | entry:Entry] -> [*]
word cb-text-end
    obuf @ on @
    obuf cb-body-at OutKept.buf@ ! on cb-body-at OutKept.len@ !
    let e:Entry a n in
        a n ct-str e.asmtext!
        a n put
    end
end
# The cell of the next word pointer's stub (0: none made yet), in the
# region (libl2s's contexts have one each).
[*] -> [* | addr:ptr]
word ctx-stub-next code-limit 0x3f8 + end

# The end of the code region's room for code: the 1 MiB above it, below
# the region's guard page (tables-guard), has the dispatch of word
# pointers (ctx-dispatch), the trap of system calls (cth-trap) and the
# stubs of word pointers.
[*] -> [* | addr:ptr]
word code-limit asm-code-base asm-code-size + 0x102000 - end

# The cell the helper's pid is kept in (shared memory: both read it).
[* | dispatch:ptr] -> [* | addr:ptr]
word ctx-helper-pid-at 0x100 + end

# Where the stubs go (rdi the word's entry), at the start of the stubs'
# area, made the first time: in l2s, ct-native-stub; in the helper (a C
# function there called a word back: its pid is the one kept at
# ctx-helper-pid-at), a request to l2s, which runs the word and answers
# with the r12 it leaves (see helper-ask).
[*] -> [* | addr:ptr]
word ctx-dispatch
    code-limit
    dup @ 0 != if ret end
    let d in
        ct-tb-n @
        let s in
            "    push rdi\n    mov eax, 39\n    syscall\n    pop rdi\n    mov rcx, " tb-append d ctx-helper-pid-at tb-dec
            "\n    cmp rax, [rcx]\n    je .helper\n    mov rax, " tb-append &ct-native-stub tb-dec
            "\n    jmp rax\n.helper:\n    sub rsp, 40\n    mov qword [rsp], 4\n    mov [rsp + 8], rdi\n" tb-append
            "    mov [rsp + 16], r12\n    mov [rsp + 24], r13\n    mov edi, 5\n    mov rsi, rsp\n    mov edx, 32\n" tb-append
            "    mov eax, 1\n    syscall\n    mov edi, 4\n    mov rsi, rsp\n    mov edx, 8\n    xor eax, eax\n" tb-append
            "    syscall\n    mov r12, [rsp]\n    add rsp, 40\n    ret\n" tb-append
            oa-resolver @ 0 oa-resolver swap !
            let ores in
                ct-tb s + ct-tb-n @ s - d as int d 0x100 oa-flat
                oa-resolver ores !
            end
            oa-free
            ct-tb-n s !
            0 == if "cannot make the dispatch of word pointers at compile time" fail-tok end
        end
        d
    end
end

# ---- The memory compile-time code maps ---------------------------------------
#
# C functions read and write what compile-time code mapped (`alloc` and
# qsort).  C runs in the helper, which sees l2s's memfd only: an anonymous
# private mmap compile-time code makes (no address asked, no MAP_FIXED) is
# served from the memfd's last 16 GiB (the heap, mapped by both), its munmap
# and mremap too; other system calls are made as they are.  The code's syscall
# instructions are calls of the trap (cth-trap, written by batch-text-ct),
# which hands those three to cth-syscall on a stack of its own, one at a time.

var cth-vars HeapVars           # (HeapVars)
var cth-pid                     # the process the heap is served in
var cth-room                    # the heap's size where it is another than 16 GiB (libl2s's contexts)
var cth-tmp 24                  # cth-fork's and cth-private's

[*] -> [* | ptr]
inline word cth-lock cth-vars end
[*] -> [* | ptr]
inline word cth-block cth-vars HeapVars.block.addr end
[*] -> [* | ptr]
inline word cth-next cth-vars HeapVars.next.addr end
[*] -> [* | ptr]
inline word cth-end cth-vars HeapVars.end.addr end
[*] -> [* | ptr]
inline word cth-free cth-vars HeapVars.free.addr end
[*] -> [* | ptr]
inline word cth-nfree cth-vars HeapVars.nfree.addr end

[* | addr:int] -> [* | bool]
word cth-ours?
    dup l2s-base @ 0x39f800000 + >= swap cth-end @ < and
end

# The free range i out of the list.
[* | i:int] -> [*]
word cth-free-del
    let i in
        cth-free @ i 1 + HeapRange.[] cth-free @ i HeapRange.[] cth-nfree @ i - 1 - HeapRange.size * copy-bytes
        cth-nfree cth-nfree @ 1 - !
    end
end

# n bytes (whole pages) of the heap: the first free range that has them,
# else from its next address (0: none).
[* | n:int] -> [* | addr:ptr]
word cth-take
    let n in
        0
        let i in
            while i cth-nfree @ < do
                cth-free @ i HeapRange.[]
                let f:HeapRange in
                    f.len@ n >= if
                        f.at@
                        f.len@ n == if
                            i cth-free-del
                        else
                            f dup HeapRange.at@ n + HeapRange.at! f.len@ n - f.len!
                        end
                        ret
                    end
                end
                1 i+!
            end
        end
        cth-next @ n + cth-end @ > if 0 ret end
        cth-next @ dup n + cth-next swap !
    end
end

# A range of the heap given back: its pages dropped (zeros when taken
# again), merged with the free ranges it touches, the heap's next address
# lowered when it ends there.
[*, addr:int | n:int] -> [*]
word cth-give
    let a n in
        n 0 <= if ret end
        a n 3 syscall.mprotect drop
        # (its pages dropped: MADV_DONTNEED, of a memfd MADV_REMOVE)
        a n mem-fd @ 0 < if 4 else 9 end syscall.madvise drop
        a a n +
        let lo hi in
            # (the ranges it touches or overlaps, merged into it)
            0
            let i in
                while i cth-nfree @ < do
                    cth-free @ i HeapRange.[]
                    let f:HeapRange in
                        f.at@ hi <= f.at@ f.len@ + lo >= and if
                            f.at@ lo < if f.at@ lo! end
                            f.at@ f.len@ + hi > if f.at@ f.len@ + hi! end
                            i cth-free-del
                        else
                            1 i+!
                        end
                    end
                end
            end
            hi cth-next @ >= if
                cth-next lo !
                ret
            end
            # (kept by address)
            0
            let i in
                while i cth-nfree @ < and-if cth-free @ i HeapRange.[] HeapRange.at@ lo < end do
                    1 i+!
                end
                cth-free @ i HeapRange.[] dup HeapRange.size + cth-nfree @ i - HeapRange.size * copy-bytes
                cth-free @ i HeapRange.[] dup lo HeapRange.at! hi lo - HeapRange.len!
                cth-nfree cth-nfree @ 1 + !
            end
        end
    end
end

# An anonymous private mapping with no address asked, from the heap
# (zeros: a range given back had its pages dropped).
[*, addr:any, len:int, prot:int | flags:int] -> [*, result:any | handled:int]
word cth-mmap
    let addr len prot flags in
        addr 0 != if 0 0 ret end
        flags 0x0f band 2 != flags 0x20 band 0 == or if 0 0 ret end
        # (MAP_FIXED, MAP_32BIT, MAP_GROWSDOWN, MAP_HUGETLB, MAP_SYNC,
        # MAP_FIXED_NOREPLACE: made as they are)
        flags 0x1C0150 band if 0 0 ret end
        len 0 <= if -22 1 ret end
        len 4095 + -4096 band
        let n in
            n cth-take
            # (a small heap that is full: the kernel's then)
            dup 0 == if drop cth-room @ if 0 0 else -12 1 end ret end
            prot 3 != if dup n prot syscall.mprotect drop end
            1
        end
    end
end

[*, addr:int | len:int] -> [*, result:int | handled:int]
word cth-munmap
    let a len in
        a cth-ours? not if 0 0 ret end
        a 4095 band 0 != len 0 <= or if -22 1 ret end
        a len 4095 + -4096 band cth-end @ a - min cth-give
        0 1
    end
end

# A mapping of the heap grown (in place when it ends at the heap's next
# address, else moved: MREMAP_MAYMOVE) or shrunk.
[*, old:int, oldlen:int, newlen:int | flags:int] -> [*, result:any | handled:int]
word cth-mremap
    let old ol nl flags in
        old cth-ours? not if 0 0 ret end
        old 4095 band 0 != nl 0 <= or flags 2 band 0 != or if -22 1 ret end
        ol 4095 + -4096 band nl 4095 + -4096 band
        let o n in
            n o <= if
                old n + o n - cth-give
                old 1 ret
            end
            old o + cth-next @ == old n + cth-end @ <= and if
                cth-next old n + !
                old 1 ret
            end
            flags 1 band 0 == if -12 1 ret end
            n cth-take
            dup 0 == if drop -12 1 ret end
            let new in
                old as ptr new o copy-bytes
                old o cth-give
                new 1
            end
        end
    end
end

# The trap asks with it for shared memory alone: no system call's number.
const CTH_SHARE 1000000

# mmap, munmap or mremap compile-time code makes, served by the heap
# (handled 1, the call's result) when it is one of its (else 0: made as
# it is).
[*, nr:int, a0:int, a1:int, a2:int, a3:int, a4:int | a5:int] -> [*, result:any | handled:any]
word cth-syscall
    let nr a0 a1 a2 a3 a4 a5 in
        # (a process of its own: fork, a clone without CLONE_VM)
        nr 57 == nr 56 == and-if a0 0x100 band 0 == end or
        nr 435 == and-if a0 as ptr @ 0x100 band 0 == end or let forks in
            mem-fd @ -2 == if
                # (l2s's memory is private: a fork's copy is one.  A thread and a mapping
                # that not every read or write reaches have it shared before)
                forks if a0 a1 a2 a3 a4 a5 6 nr syscall dup 0 == if syscall.getpid cth-pid swap ! end 1 ret end
                nr CTH_SHARE == nr 10 == or nr 9 == a2 3 != and or if mem-share end
            end
            nr CTH_SHARE == if 0 1 ret end
            nr 10 == mem-fd @ -1 == cth-room @ 0 == and or cth-block @ 0 == or if 0 0 ret end
            # (a process compile-time code forked maps memory of its own: the
            # heap's list is this process's)
            syscall.getpid cth-pid @ != if 0 0 ret end
            nr 9 == if a0 a1 a2 a3 cth-mmap ret end
            nr 11 == if a0 a1 cth-munmap ret end
            nr 25 == if a0 a1 a2 a3 cth-mremap ret end
            forks if nr a0 a1 a2 a3 a4 a5 cth-fork ret end
            0 0
        end
    end
end

# A process of its own made (the call given): the region (tables,
# stacks, code, data, heap) is a shared memfd's, so the child copies it
# into one of its own and maps that (cth-private) while the parent waits
# (a pipe), as fork's copy is the parent's memory when it forked.
[*, nr:int, a0:int, a1:int, a2:int, a3:int, a4:int | a5:int] -> [*, result:any | handled:any]
word cth-fork
    let nr a0 a1 a2 a3 a4 a5 in
        cth-tmp
        let pb in
            pb 0x80000 syscall.pipe2 0 < if
                a0 a1 a2 a3 a4 a5 6 nr syscall 1 ret
            end
            pb @ 0xffffffff band pb @ 32 shr
            let rfd wfd in
                a0 a1 a2 a3 a4 a5 6 nr syscall
                dup 0 == if
                    rfd syscall.close drop
                    cth-private
                    wfd pb 1 syscall.write drop
                    wfd syscall.close drop
                    1 ret
                end
                wfd syscall.close drop
                dup 0 > if rfd pb 1 syscall.read drop end
                rfd syscall.close drop
                1
            end
        end
    end
end

# In a process compile-time code forked: the region copied into a memfd of
# its own (the parts the old one has data in) and mapped from it at the
# same places, the guard pages again, the parent's helper left (a C call
# starts one of its own), the heap its.
[*] -> [*]
word cth-private
    cth-tmp
    let pb in
        "l2s\0" drop 1 syscall.memfd_create
        dup 0 < if drop ret end
        mem-fd @
        let new old in
            new mem-sized? not if new syscall.close drop ret end
            0
            let off in
                begin
                    old off 3 syscall.lseek
                    dup 0 < if drop break end
                    old over 4 syscall.lseek
                    let d h in
                        pb d ! pb 8 + d !
                        while
                            pb @ h < and-if
                                old pb new pb 8 + h pb @ - 0 syscall.copy_file_range 0 >
                            end
                        do end
                        h off!
                    end
                again
            end
            l2s-base @
            let r in
                r 0x34f800000 3 0x11 new 0 syscall.mmap drop
                r 0x34f800000 + 0x10000000 7 0x11 new 0x34f800000 syscall.mmap drop
                r 0x35f800000 + 0x40000000 3 0x11 new 0x35f800000 syscall.mmap drop
                r 0x39f800000 + 0x400000000 3 0x11 new 0x39f800000 syscall.mmap drop
            end
            tables-guard
            old syscall.close drop
            mem-fd new !
            helper-in @ if
                helper-in @ syscall.close drop helper-out @ syscall.close drop
                helper-in 0 ! helper-out 0 !
            end
            syscall.getpid cth-pid swap !
        end
    end
end

# The trap: a system call (rax and its arguments as syscall's) made, or for
# mmap, munmap, mremap, fork and a clone with no stack of its own handed to
# cth-syscall first, the registers kept but rax, rcx and r11 (as syscall
# keeps them); a clone onto a stack of its own returns there.
[*] -> [* | addr:ptr]
word cth-trap
    code-limit 0x200 +
    dup @ 0 != if ret end
    let d in
        ct-tb-n @
        let s in
            "    cmp rax, 9\n    je .mm\n    cmp rax, 11\n    je .mm\n    cmp rax, 25\n    je .mm\n    cmp rax, 10\n    je .mm\n" tb-append
            "    cmp rax, 57\n    je .mm\n    cmp rax, 56\n    je .clone\n    cmp rax, 435\n    je .clone3\n" tb-append
            "    syscall\n    ret\n" tb-append
            # (a child on a stack of its own returns there: the return address in it
            # where systrap-line has it, the kernel given the stack 136 bytes lower)
            ".clone:\n    test rsi, rsi\n    jz .mm\n    call .share\n    mov rcx, [rsp]\n    mov [rsi - 136], rcx\n    sub rsi, 136\n" tb-append
            "    syscall\n    lea rsi, [rsi + 136]\n    ret\n" tb-append
            ".clone3:\n    mov rcx, [rdi + 40]\n    test rcx, rcx\n    jz .mm\n    call .share\n    add rcx, [rdi + 48]\n" tb-append
            "    mov r11, [rsp]\n    mov [rcx - 136], r11\n    sub qword [rdi + 48], 136\n    syscall\n" tb-append
            "    test rax, rax\n    jz .c3\n    add qword [rdi + 48], 136\n.c3:\n    ret\n" tb-append
            # (a thread made: the memory is shared before it runs)
            ".share:\n    push rax\n    mov rax, " tb-append CTH_SHARE tb-dec "\n    call .mm\n    pop rax\n    ret\n" tb-append
            ".mm:\n    pushfq\n    push rbx\n    push rcx\n    push rdx\n    push rsi\n" tb-append
            "    push rdi\n    push rbp\n    push r8\n    push r9\n    push r10\n    push r11\n    push r12\n" tb-append
            "    push r13\n    push r14\n    push r15\n    push rax\n    mov rbx, " tb-append cth-lock tb-dec
            "\n.spin:\n    mov ecx, 1\n    xchg rcx, [rbx]\n    test rcx, rcx\n    jz .got\n    pause\n    jmp .spin\n" tb-append
            ".got:\n    mov rbp, rsp\n    mov rcx, [rbx + 8]\n    lea rsp, [rcx + 0x40000]\n" tb-append
            "    lea r12, [rcx + 0x50000]\n    lea r13, [rcx + 0x60000]\n    sub r12, 56\n" tb-append
            "    mov rax, [rbp]\n    mov [r12 + 48], rax\n    mov rax, [rbp + 80]\n    mov [r12 + 40], rax\n" tb-append
            "    mov rax, [rbp + 88]\n    mov [r12 + 32], rax\n    mov rax, [rbp + 96]\n    mov [r12 + 24], rax\n" tb-append
            "    mov rax, [rbp + 48]\n    mov [r12 + 16], rax\n    mov rax, [rbp + 64]\n    mov [r12 + 8], rax\n" tb-append
            "    mov rax, [rbp + 56]\n    mov [r12], rax\n    mov rax, " tb-append &cth-syscall tb-dec
            "\n    call rax\n    mov rcx, [r12]\n    mov rax, [r12 + 8]\n    mov rsp, rbp\n    mov r11, " tb-append cth-lock tb-dec
            "\n    mov qword [r11], 0\n    test rcx, rcx\n    jz .raw\n    mov [rsp], rax\n    pop rax\n" tb-append
            "    pop r15\n    pop r14\n    pop r13\n    pop r12\n    pop r11\n    pop r10\n    pop r9\n    pop r8\n" tb-append
            "    pop rbp\n    pop rdi\n    pop rsi\n    pop rdx\n    pop rcx\n    pop rbx\n    popfq\n    ret\n" tb-append
            ".raw:\n    pop rax\n    pop r15\n    pop r14\n    pop r13\n    pop r12\n    pop r11\n    pop r10\n" tb-append
            "    pop r9\n    pop r8\n    pop rbp\n    pop rdi\n    pop rsi\n    pop rdx\n    pop rcx\n    pop rbx\n" tb-append
            "    popfq\n    syscall\n    ret\n" tb-append
            oa-resolver @ 0 oa-resolver swap !
            let ores in
                ct-tb s + ct-tb-n @ s - d as int d 0x1f8 oa-flat
                oa-resolver ores !
            end
            oa-free
            ct-tb-n s !
            0 == if "cannot make the trap of system calls at compile time" fail-tok end
        end
        d
    end
end

# The heap's bounds, its list of free ranges, the trap's stacks and the
# trap (at code-limit + 0x200).
[*] -> [*]
word cth-init
    cth-block @ 0 == if
        cth-block 0x60000 zero-pages !
        cth-free "cth-free" grow-table !
        cth-nfree 0 !
        l2s-base @ 0x39f800000 + dup cth-next swap ! cth-room @ dup 0 == if drop 0x400000000 end + cth-end swap !
        syscall.getpid cth-pid swap !
    end
    # (in each region: libl2s's contexts have one each, their labels too)
    "__l2s_systrap" cth-trap sym-add
end

# The lines of text from start to end but extern lines, with each syscall
# instruction a call of the trap (cth-trap: compile-time code's mappings
# are the heap's).
[*, start:ptr | end:ptr] -> [*]
word batch-text-ct
    let p e in
        while p e < do
            p
            let q in
                while q e < and-if q u8@ '\n' != end do
                    1 q+!
                end
                p q p - line-extern? not if
                    p q p - systrap-line '\n' tb-byte
                end
                q 1 + p!
            end
        end
    end
end

[* | c:int] -> [* | bool]
word asm-name-char?
    let c in
        c is? ['a'..'z' | 'A'..'Z' | '0'..'9' | '_' | '.' | '$' | '@' | '?']
    end
end

# A line of an :asm body, in the text buffer: a syscall instruction (after
# a label or not) as `call __l2s_systrap`, whose return address goes below the 128
# bytes under the stack pointer, which are the word's.
[*, addr:ptr | n:int] -> [*]
word systrap-line "lea rsp, [rsp - 128]\n    call __l2s_systrap\n    lea rsp, [rsp + 128]" syscall-as end

# A line of an :asm body, in the text buffer: a syscall instruction (after
# a label or not) as the text.
[*, addr:ptr, n:int, text:ptr | tn:int] -> [*]
word syscall-as
    let a n ta tn in
        0 0
        let i j in
            2 for
                while i n < and-if a i + u8@ is? [' ' | '\t'] end do 1 i+! end
                i j!
                while j n < and-if a j + u8@ asm-name-char? end do 1 j+! end
                # (a label: the instruction after it)
                j n < and-if a j + u8@ ':' == end r@ 2 == and if
                    j 1 + i!
                end
            end
            a i + j i - "syscall" lc-is?
            j n < if a j + u8@ is? [' ' | '\t' | ';'] else 1 end and if
                a i tb-append ta tn tb-append a j + n j - tb-append
            else
                a n tb-append
            end
        end
    end
end

# A word pointer's stub: `mov rdi, ENTRY; mov rax, ct-native-stub; jmp
# rax` (32 bytes), in the code region (rwx) above code-limit, so that
# compile-time asm reaches it with a call of 32 bits (`call NAME`, as its
# code is there), apart from the code being assembled.
[* | entry:Entry] -> [* | addr:ptr]
word ctx-stub
    ctx-stub-next @ 0 == if ctx-stub-next code-limit 0x400 + ! end
    ctx-stub-next @
    let p in
        p 32 + code-limit 0x100000 + > if "too many word pointers at compile time" fail-tok end
        ctx-stub-next p 32 + !
        p 0xBF48 u16!
        p 2 + over !
        drop
        p 10 + 0xB848 u16!
        p 12 + ctx-dispatch !
        p 20 + 0xE0FF u16!
        p
    end
end

# A word compile-time code runs or names is in the text put at the input's
# end (a q( ... )'s word or its block, made as the code around it was read),
# which is compiled now, where no definition is being read.
[*, addr:ptr | n:int] -> [* | bool]
word tail-late
    let a n in
        tail-n @ 0 == cur-def @ 0 != or wdepth @ 0 != or in-rword @ or if 0 ret end
        tail tail-n @ a n index_of 0 < if 0 ret end
        tail-n @ ct-alloc tail-n @
        let t tn in
            tail t tn copy-bytes
            tail t tn rs-moved
            tail-n 0 !
            lex-state tok-count @ file @ at-end @
            let c e l d mf t0 n0 tl otc of oa in
                ct-floor @ ct-args @ ct-eb-base @ emit-direct @ ct-rtstr @
                let ofl oargs oeb odir ort in
                    # (the stack below is the code's that runs)
                    ct-floor ct-sp @ ! ct-args 0 ! ct-eb-base ct-eb-n @ ! emit-direct 0 ! ct-rtstr 0 !
                    at-end 0 !
                    t tn "<quotations>" compile-text
                    ct-floor ofl ! ct-args oargs ! ct-eb-base oeb ! emit-direct odir ! ct-rtstr ort !
                end
                at-end oa !
                c e l d mf t0 n0 tl lex-leave
                tok-count otc ! file of !
            end
        end
        a n find-name 0 !=
    end
end

# &name in compile-time code: the word's entry, an integer that call and
# jmp run the word of.
[*, addr:ptr | n:int] -> [*]
word ct-word-ptr
    2dup find-name
    let a n e in
        e 0 == if a n sw-late e! end
        e 0 == if a n tail-late if a n find-name e! end end
        e 0 == if
            ct-tb-n @
            let s in
                "[ct-word-unavailable] unknown word '" tb-append a n tb-append
                "' referenced by pointer during compile-time execution" tb-append
                a n std-hint drop
                s tb-take str-text fail
            end
        end
        # (the value: its stub, native code's to call; see ctx-stub)
        e wp-stub cpush-int
    end
end

# ct-address-word [* | address:int] -> [*, name:any | label:any]: the word whose address (`&NAME`
# in compile-time code) it is, and its label in the program; nil and nil: none.
[*] -> [*]
word b-address-word
    "[ct-argument-type] ct-address-word: the address must be an integer" 0 cpop-int-as wp-entry
    let e:Entry in
        e 0 == if 7 0 cpush 7 0 cpush ret end
        1 e.name@ e.name_len@ ct-str cpush
        e.name_len@ 3 * 4 + halloc let to in
            1 to e.name@ e.name_len@ to mangle-at ct-str cpush
            to hfree
        end
    end
end

# The stub of the word's pointer (made at the first need, then kept).
[* | entry:Entry] -> [* | stub:ptr]
word wp-stub
    let e in
        e wp-value dup 0 == if
            drop
            wp-n @ wp-cap @ >= if
                wp-cap @ 2 * 16 max
                let cap in
                    cap WordStub.size * halloc
                    wp-tab @ if
                        wp-tab @ over wp-n @ WordStub.size * copy-bytes
                        wp-tab @ hfree
                    end
                    wp-tab swap ! wp-cap cap !
                end
            end
            e ctx-stub
            wp-tab @ wp-n @ WordStub.[] dup e WordStub.entry! WordStub.stub.addr over !
            wp-n wp-n @ 1 + !
        end
    end
end

# The entry of a value compile-time code's &name pushed (0: none).
[* | value:ptr] -> [* | entry:Entry]
word wp-entry
    0 0
    let v i hit in
        while i wp-n @ < hit 0 == and do
            wp-tab @ i WordStub.[] WordStub.stub@ v == if wp-tab @ i WordStub.[] WordStub.entry@ hit! end
            1 i+!
        end
        hit
    end
end

# The value &name pushes for an entry (0: none made yet).
[* | entry:Entry] -> [* | value:ptr]
word wp-value
    0 0
    let e i hit in
        while i wp-n @ < hit 0 == and do
            wp-tab @ i WordStub.[] WordStub.entry@ e == if wp-tab @ i WordStub.[] WordStub.stub@ hit! end
            1 i+!
        end
        hit
    end
end

# call or jmp given an entry &name pushed: the word run
# (after jmp's, the word that jumped ends).
[* | entry:Entry] -> [* | bool]
word ct-wp-call?
    let e:Entry in
        wp-n @ 0 == if 0 ret end
        e.name@ e.name_len@
        let a n in
            a n "call" s= a n "jmp" s= or not if 0 ret end
        end
        ct-sp @ Value.size - dup ct-floor @ < if drop 0 ret end
        dup Value.kind@ 0 != if drop 0 ret end
        Value.payload@ wp-entry dup 0 == if drop 0 ret end
        cpop drop drop
        ct-call
        e.name@ e.name_len@ "jmp" s= if ct-tail 1 ! end
        1
    end
end

# A word named in compile-time code.
[* | entry:Entry] -> [*]
word ct-word-ref
    dup Entry.flags@ 0x1000000000000 band if fv-ct end
    let e:Entry in
        e.kind@
        let kind in
            kind 1 == if
                # (registered and expanded as a macro, as in a body; the
                # definition being read ends after)
                e exp-spend
                wce-a @ wce-a 0 ! e const-announce wce-a swap !
                e.flags@ 0x80000 bor e.flags!
                # (its expansion's event when the body is compiled as it is
                # read)
                ct-cur-rec @ ct-reading @ == if
                    ct-target @ ct-target 0 !
                    "macro.expansion" ev-wanted? if
                        e tok @ tok-len @ e.body@ dup e.body_n@ + now-ns macro-event
                    end
                    ct-target swap !
                end
                tok e.body@ ! tok-len e.body_n@ !
                e const-log
                ct-token ret
            end
            kind 5 == if
                # (in a macro's body it runs when the body does, reading
                # its arguments from the input then and adding its text to
                # the body's output)
                cg-params @ 0 != if 29 e dict - cg-op ret end
                e expand-macro ret
            end
            # (the built-in of the name runs, unless the word's own
            # definition is preferred)
            e.name@ e.name_len@ ct-builtin-id dup 0 != if
                dup e prefer-def? not if
                    # (a definition of it may be preferred when it runs)
                    e.ct@ 0 != e.flags@ 3 band 0 == and over 115 != and if
                        dup tok @ tok-len @ ct-builtin-id == if
                            loc-add 16 shl bor
                        end
                        32 shl e dict - bor 25 swap cg-op ret
                    end
                    ct-builtin-op ret
                end
            end
            drop
            kind 6 == if
                e.flags@ 2 band if
                    # (a macro of code in a macro's body: run with it)
                    cg-params @ 0 != if 29 e dict - cg-op ret end
                    e ct-expand-macro ret
                end
                e.flags@ 1 band if
                    e imm-run ret
                end
            end
        end
        e tw-op e dict -
        e.name@ e.name_len@ tok @ tok-len @ s= if
            loc-add 32 shl bor
        end
        cg-op
    end
end
