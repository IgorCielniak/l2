# memcheck - the checking allocator of --check-memory
#
#   l2s app.sl --check-memory -o app && ./app
#   l2s app.sl --check-memory=full -o app && ./app
#
# --check-memory defines __L2_CHECK_MEMORY (and =full __L2_CHECK_MEMORY_FULL
# too); then halloc, salloc, blk_alloc's mappings and arena_alloc give their
# blocks through this file, C's malloc and the like in a program that calls C, and a build without it has none of it.  Each
# block has guard bytes around it:
#
#   [raw .. user)           the guard before (16 bytes, 0xfa)
#   [user .. user + size)   the block
#   [user + size .. end)    the guard after (16 bytes or more, 0xfa)
#
# A freed block is filled with 0xfd and kept, still its allocator's, in a
# quarantine (the 32768 last freed, 8 MiB at most) before the allocator gets
# it back, so that it is not given out again at once.  The checks:
#
#   - at a free: the guards (an overrun, an underrun), and whether the
#     address is a block's (a double free, a free of no block, a block
#     freed by another allocator's free, or by free as alloc's mapping);
#   - when a block leaves the quarantine, and at exit: its 0xfd bytes and
#     guards (a write after its free); at exit, every live block's guards;
#   - with =full, every @, !, u8@, u8! and +! through a heap block's guard or
#     a freed block (a read or write out of bounds or after the free), and
#     the memory a system call reads or fills (see _mc_sys_look).
#
# Each report names the call chains of the block's allocation and free (the
# words, the innermost first, as --leak-check's), on standard error; a
# program that had one exits with 1 in place of a status of 0.  An arena's
# blocks are checked when it is reset, released or freed, and they are not
# quarantined.  The chains need --check-memory's frame table, which the
# define alone does not give.
#
# Block records (280 bytes): the block's address, its size, the raw block
# and its size, its kind (1 halloc, 2 salloc, 3 blk_alloc's mapping, 4
# arena_alloc, 5 C's malloc), its state (1 live, 2 freed), the word that gives the raw
# block back ([*, raw:any | rawsize:any] -> [*]), the allocation's chain (a count
# and 7 call sites), the free's, the next record in the quarantine or the
# arena, the arena, flags (1: reported), the guard's size before the block,
# the arena chunk, the records made before and after it, the names of the
# words that allocated and freed it (as strings), and with =full the newest of
# its nodes (see _mc_mark).  They are in a
# hash table by the block's address, and in a list in the order made.

import stdlib.sl
import lang/gvars.sl
import lang/short_circuit.sl

ifdef __L2_CHECK_MEMORY_FULL
# @ and ! without =full's check, for this file's own cells.
[* | addr:ptr] -> [* | any]
inline :asm __@ {
    mov rax, [r12]
    mov rax, [rax]
    mov [r12], rax
}
;
[*, addr:ptr | x:any] -> [*]
inline :asm __! {
    mov rax, [r12 + 8]
    mov rcx, [r12]
    add r12, 16
    mov [rax], rcx
}
;
elsedef
[* | addr:ptr] -> [* | any]
inline word __@ @ end
[*, addr:ptr | x:any] -> [*]
inline word __! ! end
endif

const _MC_GUARD 250
const _MC_POISON 253
const _MC_QBYTES 8388608
const _MC_QMAX 32768
const _MC_REC 280

# 0 the table, 8 its slots, 24
# the records; 32 the quarantine's oldest, 40 its newest, 48 its bytes, 56
# its blocks; 64 the errors reported; 72 the free records, 80 the record
# slab, 88 its bytes left; 96 the live halloc blocks; 104 the page table
# (=full), 112 the free page nodes, 120 their slab, 128 its bytes left; 136
# the hook set (=full); 144 at exit; 152 the report's length; 160 the
# record slabs, 168 the node slabs (lists: each slab's next, then its size);
# 176 the oldest record, 184 the newest; 192 the word running (a string:
# the allocator's word that called this file); 208 the free page entries, 216
# their slab, 224 its bytes left, 232 the free bitmaps, 240 their slab, 248 its
# bytes left
sized_global _mc_st 256
sized_global _mc_out 4096
sized_global _mc_cur 64
global _mc_indexes              # how many indexes outside of their lists were told
sized_global _mc_frames 16384     # (_mc_chain's: 1024 of an address and its word's frame)
global _mc_lock
global _mc_on

# The C library's malloc, free, calloc and realloc (kind 5): the program
# that calls C functions has its own (the compiler defines them, so the
# libraries' calls reach them too), each a jump to _mc_c_entry.  _mc_c_on
# is 0 before the program's start (the C library's own do it all then), 1
# from it, 2 after the checks at exit.  The blocks freed by a thread that is
# not in a C call (an hfree that found the quarantine full: only a thread
# with C's thread-local storage may call C) wait on _mc_c_pending.
const _MC_C_STACK 65536
const _MC_C_ENDED 0x4c414e454d434d32
global _mc_c_on
global _mc_c_do_xt
global _mc_c_lock
global _mc_c_tab
global _mc_c_rsp
global _mc_c_r14
global _mc_c_pending
# The thread that has the lock (its block), for free called by an allocator under it.
global _mc_owner
# =full's checks of system calls: 1 at the number of each that is looked at; the
# word that looks (_mc_sys), the registers of the call being looked at, its name;
# and where _mc_chain starts, when that is not at its caller.
sized_global _mc_sys_nrs 512
sized_global _mc_sys_seen 32      # (mincore's answer)
global _mc_sys_xt
global _mc_sys_regs
global _mc_sys_name
global _mc_sys_len
global _mc_from
[*] -> [*]
word __mc_c_reserve
    "alignb 64" ct-output-append-bss
    "__l2_mc_c_stack: resb 65536" ct-output-append-bss
end
immediate compile-only
__mc_c_reserve

# Whether the checks run: in the program, from its start (_mc_start); not
# in code run at compile time, whose blocks are the allocators' plain ones.
[*] -> [* | bool]
inline word _mc_on? _mc_on __@ end

# The word that core/mem.sl's free asks.
[* | word:ptr:rax] -> [*]
ifdef __L2_CHECK_MEMORY
:asm _mc_free_hook! { mov [rel __l2_mc_free_hook], rax }
;
elsedef
:asm _mc_free_hook! { }
;
endif

# The program's start calls it.
[*] -> [*]
preserve word _mc_start &_mc_free_ok? _mc_free_hook! &_mc_c_do _mc_c_do_xt! 1 _mc_c_on! _mc_on 1 __! end

# Whether the code running is a C call's of malloc and the like: on
# _mc_c_entry's data stack.
[*] -> [* | bool]
:asm _mc_c? {
    lea rax, [rel __l2_mc_c_stack]
    mov rcx, r12
    sub rcx, rax
    xor eax, eax
    cmp rcx, 65536
    setb al
    sub r12, 8
    mov [r12], rax
}
;

# Takes _mc_lock (core.sl's _tls_lock, but before threads.sl's threads run
# too: C's threads take it).
[*] -> [*]
:asm _mc_take {
    lea rdi, [rel _mc_lock_global]
    mov ecx, 1
    xor eax, eax
    lock cmpxchg [rdi], ecx
    jz .done
.wait:
    mov ecx, 2
    xchg [rdi], ecx
    test ecx, ecx
    jz .done
    mov esi, 128                ; FUTEX_WAIT_PRIVATE
    mov edx, 2
    xor r10d, r10d
    mov eax, 202
    syscall
    jmp .wait
.done:
}
;

# Releases it.
[*] -> [*]
:asm _mc_drop {
    lea rdi, [rel _mc_lock_global]
    xor ecx, ecx
    xchg [rdi], ecx
    cmp ecx, 2
    jne .done
    mov esi, 129                ; FUTEX_WAKE_PRIVATE
    mov edx, 1
    mov eax, 202
    syscall
.done:
}
;

# ---- Machine words

# n bytes at addr set to byte.
[*, addr:ptr:rdi, n:int:rcx | byte:int:rax] -> [*]
:asm _mc_fill {
    cmp rcx, 16
    jl .few
    cmp rcx, 256
    ja .many
    movzx eax, al
    mov rdx, 0x0101010101010101
    imul rax, rdx
    movq xmm0, rax
    punpcklqdq xmm0, xmm0
    lea rdx, [rdi + rcx - 16]
.loop:
    movdqu [rdi], xmm0
    add rdi, 16
    cmp rdi, rdx
    jb .loop
    movdqu [rdx], xmm0
    jmp .done
.few:
    test rcx, rcx
    jle .done
.many:
    rep stosb
.done:
}
;

# The index of the first of the n bytes at addr that is not byte, or -1.
[*, addr:ptr:rdi, n:int:rcx | byte:int:rax] -> [* | index:int:rdx]
:asm _mc_diff {
    mov rsi, rdi                ; (where the next are)
    cmp rcx, 16
    jl .few
    movzx eax, al
    mov rdx, 0x0101010101010101
    imul rax, rdx
    movq xmm0, rax
    punpcklqdq xmm0, xmm0
    lea rcx, [rdi + rcx - 16]   ; (where the last 16 are)
.far:
    lea rdx, [rsi + 48]
    cmp rdx, rcx
    ja .loop
    movdqu xmm1, [rsi]
    movdqu xmm2, [rsi + 16]
    movdqu xmm3, [rsi + 32]
    movdqu xmm4, [rsi + 48]
    pcmpeqb xmm1, xmm0
    pcmpeqb xmm2, xmm0
    pcmpeqb xmm3, xmm0
    pcmpeqb xmm4, xmm0
    pand xmm1, xmm2
    pand xmm3, xmm4
    pand xmm1, xmm3
    pmovmskb edx, xmm1
    cmp edx, 0xffff
    jne .loop
    add rsi, 64
    jmp .far
.loop:
    cmp rsi, rcx
    jae .last
    movdqu xmm1, [rsi]
    pcmpeqb xmm1, xmm0
    pmovmskb edx, xmm1
    xor edx, 0xffff
    jnz .found
    add rsi, 16
    jmp .loop
.last:
    mov rsi, rcx
    movdqu xmm1, [rsi]
    pcmpeqb xmm1, xmm0
    pmovmskb edx, xmm1
    xor edx, 0xffff
    jz .none
.found:
    bsf edx, edx
    add rdx, rsi
    sub rdx, rdi
    jmp .done
.few:
    test rcx, rcx
    jle .none
    cmp [rsi], al
    jne .here
    inc rsi
    dec rcx
    jmp .few
.here:
    mov rdx, rsi
    sub rdx, rdi
    jmp .done
.none:
    mov rdx, -1
.done:
}
;

# The index of the last of the n bytes at addr that is not byte, or -1.
[*, addr:ptr:rdi, n:int:rcx | byte:int:rax] -> [* | index:int:rdx]
:asm _mc_rdiff {
    mov rdx, -1
.loop:
    test rcx, rcx
    jle .done
    dec rcx
    cmp [rdi + rcx], al
    je .loop
    mov rdx, rcx
.done:
}
;

# The bytes to standard error.
[*, addr:ptr:rsi | n:int:rdx] -> [*]
:asm _mc_write {
    mov edi, 2
    mov eax, 1
    syscall
}
;

# The call sites the code running was reached through, read with the
# frame table (as the crash handler's walk): buf's first cell their count
# (7 at most), then their addresses, the innermost first (the caller's).
# In a C call of malloc and the like, the innermost is the word that called
# C: the first address of a word's code from the call's stack pointer up
# (256 cells); its frame is the table's before the call's alignment of the
# stack, from where r14 says (an extern's call keeps the stack pointer
# there), or from one of the distances the alignment leaves.  (With -O3's
# --check-rstack a word that left with a jump has its check's code as the
# return address: the word's own is past the r13 kept above it.)
[* | buf:ptr] -> [*]
:asm _mc_chain {
    mov rdi, [r12]
    add r12, 8
    xor ebx, ebx
    lea rax, [rel __l2_mc_c_stack]
    mov rdx, r12
    sub rdx, rax
    cmp rdx, 65536
    jb .from_c
    mov r11, [rel _mc_from_global]
    test r11, r11
    cmovz r11, rsp
    push rbp
    mov rbp, r11
    and rbp, -4096
    call .return
.walk:
    test r8, r8                 ; (0 - 1: above a task's outermost word)
    js .done
    mov [rdi + rbx * 8 + 8], r8
    inc rbx
    cmp rbx, 7
    jae .done
    ; (the frame's size of a place asked for before is kept)
    lea rdx, [r8 + 1]
    mov esi, edx
    and esi, 1023
    shl esi, 4
    lea rax, [rel _mc_frames_global]
    add rsi, rax
    mov rax, [rsi + 8]
    cmp [rsi], rdx
    je .known
    call __l2_crash_frame
    lea rdx, [r8 + 1]
    mov [rsi], rdx
    mov [rsi + 8], rax
.known:
    test rax, rax
    js .done
    add r11, rax
    call .return
    jmp .walk
.return:
    call .there
    jne .nothing
    mov r8, [r11]
    add r11, 8
    lea rax, [rel __l2_text_end]
    cmp r8, rax
    jb .returned
    lea rax, [rel __l2_checks_end]
    cmp r8, rax
    jae .returned
    add r11, 8
    jmp .return
.returned:
    dec r8
    ret
.nothing:
    or r8, -1
    ret
; Whether r11 can be read (equal): a guess may lead past the end of the stack.  A page
; other than rbp's is asked for: the kernel reads the set before it looks at the first
; argument, which is wrong.
.there:
    mov rax, r11
    and rax, -4096
    cmp rax, rbp
    je .is
    push rdi
    push rsi
    push rdx
    push r10
    push r8
    push r11
    push rax
    mov rsi, r11
    mov rdi, -1
    xor edx, edx
    mov r10d, 8
    mov eax, 14                 ; (rt_sigprocmask)
    syscall
    cmp rax, -14                ; (EFAULT)
    pop rax
    pop r11
    pop r8
    pop r10
    pop rdx
    pop rsi
    pop rdi
    je .gone
    mov rbp, rax
    cmp eax, eax
.is:
    ret
.gone:
    test rsp, rsp
    ret
.from_c:
    push rbp
    mov r11, [rel _mc_c_rsp_global]
    mov rbp, r11
    and rbp, -4096
    lea r14, [r11 + 2048]
.scan:
    cmp r11, r14
    jae .done
    call .there
    jne .done
    mov r8, [r11]
    add r11, 8
    dec r8
    call __l2_crash_word
    test rdx, rdx
    jz .scan
    mov [rdi + 8], r8
    inc rbx
    mov edx, 256
.frame:
    call __l2_crash_frame
    test eax, 0x80000007        ; (the alignment itself: no whole cells)
    jz .framed
    dec r8
    dec edx
    jnz .frame
    jmp .done
.framed:
    mov r15, rax
    mov r14, [rel _mc_c_r14_global]
    mov rax, r14
    sub rax, r11
    cmp rax, 512
    jae .guess
    call .caller
    jnz .walk
.guess:
    lea r14, [r11 + 16]
    call .caller
    jnz .walk
    lea r14, [r11 + 24]
    call .caller
    jnz .walk
    mov r14, r11
    call .caller
    jnz .walk
    lea r14, [r11 + 8]
    call .caller
    jnz .walk
    jmp .done
.caller:
    push r11
    lea r11, [r14 + r15]
    call .return
    call __l2_crash_word
    test rdx, rdx
    jz .no
    add rsp, 8
    test rdx, rdx
    ret
.no:
    pop r11
    ret
.done:
    pop rbp
    mov [rdi], rbx
}
;

# The name of the word a call site is in ("" when it has none).
[* | site:any] -> [*, addr:ptr | n:int]
:asm _mc_name {
    mov r8, [r12]
    xor esi, esi
    call __l2_crash_word
    mov [r12], rsi
    sub r12, 8
    mov [r12], rdx
}
;

# ---- The report

# Appends the string to the report.
[*, addr:ptr | n:int] -> [*]
word _mc_s
    let a n in
        _mc_st 152 + __@
        dup n + 4000 > if drop ret end
        _mc_out + a n memcpy 2drop
        _mc_st 152 + dup __@ n + __!
    end
end

# Appends n in decimal.
[* | n:int] -> [*]
word _mc_n
    dup 0 < if "-" _mc_s neg end
    dup 9 > if dup 10 / _mc_n end
    10 % '0' + _mc_out _mc_st 152 + __@ + swap u8!
    _mc_st 152 + dup __@ 1 + __!
end

# Writes the report out.
[*] -> [*]
word _mc_flush
    _mc_out _mc_st 152 + __@ _mc_write
    _mc_st 152 + 0 __!
end

# A kind of block, said.
[* | kind:int] -> [*, addr:ptr | n:int]
word _mc_kind
    dup 1 == if drop "an hma block" ret end
    dup 2 == if drop "an sma block" ret end
    dup 3 == if drop "a blk mapping" ret end
    dup 5 == if drop "a malloc block" ret end
    dup 6 == if drop "a mapping of alloc's" ret end
    drop "an arena block"
end

# Appends "N byte" or "N bytes".
[* | n:int] -> [*]
word _mc_bytes
    dup _mc_n 1 == if " byte" else " bytes" end _mc_s
end

# Appends "a block of N bytes from WORD" (the word that allocated it).
[* | rec:ptr] -> [*]
word _mc_what
    "a block of " _mc_s dup 8 + __@ _mc_bytes " from " _mc_s dup 240 + __@ swap 248 + __@ _mc_s
end

# Appends "at byte N" or "at bytes N to M" (from the block's start).
[*, lo:int | hi:int] -> [*]
word _mc_at
    over over == if drop "at byte " _mc_s _mc_n ret end
    swap "at bytes " _mc_s _mc_n " to " _mc_s _mc_n
end

# A name chains leave out where they start: this file's words (_mc_...)
# and the files' private ones (FILE:__NAME), the allocators' insides.
[*, addr:ptr | n:int] -> [* | bool]
word _mc_own?
    let a n in
        n 4 >= if a 4 "_mc_" streq if 1 ret end end
        0
        let i in
            while i 2 + n < do
                a i + u8@ ':' == a i + 1 + u8@ '_' == and a i + 2 + u8@ '_' == and if 1 ret end
                1 i+!
            end
        end
        0
    end
end

# "  LABEL by NAME in CALLER <- ... <- main", a newline after it: the
# allocator's word that was called (NAME; none: the chain's first word),
# then the chain's words (chain: a count and the call sites) from the
# first that is not this file's, private or NAME (a word that calls the
# next in a tail call, a jump, is not in it), to main.
[*, label:ptr, n:int, chain:ptr, name:ptr | nn:int] -> [*]
word _mc_line
    let la ln ch na nn in
        "  " _mc_s la ln _mc_s
        nn if " by " _mc_s na nn _mc_s end
        0 nn 0 > 1
        let i k lead in
            while i ch __@ < k 7 < and do
                ch 8 + i 8 * + __@ _mc_name
                let a n in
                    n 0 > if
                        lead and-if a n _mc_own? nn if a n na nn streq or end end if
                        else
                            0 lead!
                            k 0 == if " by " elif k 1 == if " in " else " <- " end _mc_s
                            a n _mc_s
                            1 k+!
                            a n "main" streq if 7 k! end
                        end
                    end
                end
                1 i+!
            end
        end
        "\n" _mc_s
    end
end

# The line of the block's allocation.
[* | rec:ptr] -> [*]
word _mc_aline
    let r in "allocated" r 56 + r 240 + __@ r 248 + __@ _mc_line end
end

# The line of the block's free.
[* | rec:ptr] -> [*]
word _mc_fline
    let r in "freed" r 120 + r 256 + __@ r 264 + __@ _mc_line end
end

# The line of the call running (_mc_cur's chain).
[*, label:ptr | n:int] -> [*]
word _mc_cline _mc_cur _mc_st 192 + __@ _mc_st 200 + __@ _mc_line end

# The word running, its chain in _mc_cur (under the lock).
[*, name:ptr | n:int] -> [*]
word _mc_called
    _mc_st 200 + swap __! _mc_st 192 + swap __!
end

# A report finished: counted and written out, the block marked reported
# (0: no block).
[* | rec:ptr] -> [*]
word _mc_error
    dup if 200 + dup __@ 1 bor __! else drop end
    _mc_st 64 + dup __@ 1 + __!
    _mc_flush
end

# ---- The records

# A mapping of size bytes put first on the list (a cell): its bytes after
# the list's two cells.
[*, size:int | list:ptr] -> [* | addr:ptr]
word _mc_slab
    let n l in
        n map_alloc
        dup l __@ __!
        dup 8 + n __!
        l over __!
        16 +
    end
end

# The list's mappings unmapped.
[* | list:ptr] -> [*]
word _mc_unslab
    dup __@ swap 0 __!
    while dup do
        dup __@ swap dup 8 + __@ map_free
    end
    drop
end

# A record, zeroed.
[*] -> [* | rec:ptr]
word _mc_rec_new
    _mc_st 72 + __@
    dup if
        dup 184 + __@ _mc_st 72 + swap __!
    else
        drop
        _mc_st 88 + __@ _MC_REC < if
            _MC_REC 4096 * 16 + _mc_st 160 + _mc_slab _mc_st 80 + swap __!
            _mc_st 88 + _MC_REC 4096 * __!
        end
        _mc_st 80 + __@
        dup _MC_REC + _mc_st 80 + swap __!
        _mc_st 88 + dup __@ _MC_REC - __!
    end
    dup _MC_REC memzero
end

# Out of the list.
[* | rec:ptr] -> [*]
word _mc_rec_unlink
    let r in
        r 224 + __@ dup if 232 + r 232 + __@ __! else drop _mc_st 176 + r 232 + __@ __! end
        r 232 + __@ dup if 224 + r 224 + __@ __! else drop _mc_st 184 + r 224 + __@ __! end
        r 232 + 0 __!
    end
end

# Out of the list, and free.
[* | rec:ptr] -> [*]
word _mc_rec_free
    let r in
        r _mc_rec_unlink
        r 184 + _mc_st 72 + __@ __!
        _mc_st 72 + r __!
    end
end

# The newest on the list.
[* | rec:ptr] -> [*]
word _mc_rec_link
    let r in
        r 224 + _mc_st 184 + __@ __!
        _mc_st 184 + __@ dup if 232 + r __! else drop _mc_st 176 + r __! end
        _mc_st 184 + r __!
    end
end

# The table's slots are 16 bytes, a block's address and its record (0 0: free).  At most
# half are used; a slot given up takes the ones after it that belong further up, so that no
# search goes past a free one.

# The record of the block at user (live or freed), or 0.
[* | user:ptr:rdi] -> [* | rec:ptr:rax]
:asm _mc_find {
    lea r8, [rel _mc_st_global]
    xor eax, eax
    mov rcx, [r8 + 8]
    test rcx, rcx
    jz .done
    dec rcx
    mov r8, [r8]
    mov rdx, rdi
    shr rdx, 4
    mov rax, 0x9E3779B97F4A7C15
    imul rdx, rax
    shr rdx, 32
.look:
    and rdx, rcx
    mov rsi, rdx
    shl rsi, 4
    mov rax, [r8 + rsi]
    test rax, rax
    jz .done
    inc rdx
    cmp rax, rdi
    jne .look
    mov rax, [r8 + rsi + 8]
.done:
}
;

# Into the table, which has room.
[* | rec:ptr:rdi] -> [*]
:asm _mc_put_raw {
    lea r8, [rel _mc_st_global]
    inc qword [r8 + 24]
    mov rcx, [r8 + 8]
    dec rcx
    mov r8, [r8]
    mov r9, [rdi]
    mov rdx, r9
    shr rdx, 4
    mov rax, 0x9E3779B97F4A7C15
    imul rdx, rax
    shr rdx, 32
.look:
    and rdx, rcx
    mov rsi, rdx
    shl rsi, 4
    inc rdx
    cmp qword [r8 + rsi], 0
    jne .look
    mov [r8 + rsi], r9
    mov [r8 + rsi + 8], rdi
}
;

# Into the table, made again, twice as large, when half of its slots are used.
[* | rec:ptr] -> [*]
word _mc_put
    _mc_st 24 + __@ 1 + 2 * _mc_st 8 + __@ > if
        _mc_st __@ _mc_st 8 + __@
        let old ocap in
            ocap 2 * 1024 max
            let cap in
                cap 16 * map_alloc _mc_st swap __!
                _mc_st 8 + cap __!
                _mc_st 24 + 0 __!
                ocap for
                    old ocap r@ - 16 * + 8 + __@ dup if _mc_put_raw else drop end
                end
                old if old ocap 16 * map_free end
            end
        end
    end
    _mc_put_raw
end

# The block's record out of the table.
[* | user:ptr:rdi] -> [*]
:asm _mc_del {
    lea r8, [rel _mc_st_global]
    mov rcx, [r8 + 8]
    test rcx, rcx
    jz .done
    dec rcx
    mov r9, r8
    mov r8, [r8]
    mov r10, 0x9E3779B97F4A7C15
    mov rdx, rdi
    shr rdx, 4
    imul rdx, r10
    shr rdx, 32
.look:
    and rdx, rcx
    mov rsi, rdx
    shl rsi, 4
    mov rax, [r8 + rsi]
    test rax, rax
    jz .done
    inc rdx
    cmp rax, rdi
    jne .look
    dec qword [r9 + 24]
    lea r9, [rdx - 1]           ; the free slot
    mov rdi, r9                 ; the one looked at
.next:
    inc rdi
    and rdi, rcx
    mov rsi, rdi
    shl rsi, 4
    mov rax, [r8 + rsi]
    test rax, rax
    jz .free
    mov rdx, rax
    shr rdx, 4
    imul rdx, r10
    shr rdx, 32
    mov r11, rdi
    sub r11, rdx
    and r11, rcx                ; how far it is from where its search starts
    mov rdx, rdi
    sub rdx, r9
    and rdx, rcx                ; and from the free slot
    cmp r11, rdx
    jb .next
    mov rdx, [r8 + rsi + 8]
    shl r9, 4
    mov [r8 + r9], rax
    mov [r8 + r9 + 8], rdx
    mov r9, rdi
    jmp .next
.free:
    shl r9, 4
    mov [r8 + r9], rax
    mov [r8 + r9 + 8], rax
.done:
}
;

# ---- The pages of the guards and the freed blocks (=full)

ifdef __L2_CHECK_MEMORY_FULL

# The thread's memcheck code running (1) or not: =full's checks skip its
# own accesses.  A cell of the thread's block (core.sl's TLS_DSTACK + 16).
# (In a C call no access is checked: _mc_c_entry's doing.)
[* | bool] -> [*]
word _mc_busy _mc_c? if drop ret end tls 49424 + swap __! end

# The word core.sl's @ and ! call on an access to a marked page.
[* | xt:ptr:rax] -> [*]
:asm _mc_hook! { mov [rel __l2_mc_hook], rax }
;

# A page that guards or freed blocks reach into has an entry (32 bytes: its number, the
# next one of its bucket, its newest node, its bitmap) in the page table, and is counted in
# core.sl's map (by its number's low 16 bits, 255 for good): an access to a page with a
# count is looked up.  The bitmap (520 bytes) has a bit for each byte of the page that is
# not to be accessed; 1 in its place: the whole page, 0: none.  A node (40 bytes: the
# entry, the record, the page's next, where the address of this one is, the record's next)
# says that a block has such bytes there: with it a report finds the block.

# The bytes [lo, hi) of the record's block marked in their pages, up to the first page there
# is no room for (see _mc_room): where that is, or hi.
[*, rec:ptr:rdi, lo:ptr:rsi | hi:ptr:rdx] -> [* | lo:ptr:rax]
:asm _mc_mark {
    push rbx
    push rbp
    lea r8, [rel _mc_st_global]
.page:
    cmp rsi, rdx
    jae .done
    mov r9, rsi
    shr r9, 12
    mov rcx, 0x9E3779B97F4A7C15
    imul rcx, r9
    shr rcx, 48
    mov rax, [r8 + 104]
    lea r10, [rax + rcx * 8]    ; its bucket
    mov rax, [r10]
.entry:
    test rax, rax
    jz .new
    cmp [rax], r9
    je .has
    mov rax, [rax + 8]
    jmp .entry
.new:
    mov rax, [r8 + 208]
    test rax, rax
    jz .more_entries
    mov rcx, [rax + 8]
    mov [r8 + 208], rcx
    jmp .made
.more_entries:
    cmp qword [r8 + 224], 32
    jb .done
    mov rax, [r8 + 216]
    add qword [r8 + 216], 32
    sub qword [r8 + 224], 32
.made:
    mov [rax], r9
    mov rcx, [r10]
    mov [rax + 8], rcx
    mov [r10], rax
    xor ecx, ecx
    mov [rax + 16], rcx
    mov [rax + 24], rcx
    movzx ecx, r9w
    lea r11, [rel __l2_mc_map]
    cmp byte [r11 + rcx], 255
    je .has
    inc byte [r11 + rcx]
.has:
    mov rbx, [rdi + 272]        ; (the guards before and after are mostly in one page)
    test rbx, rbx
    jz .node
    cmp [rbx], rax
    je .noded
.node:
    mov rbx, [r8 + 112]
    test rbx, rbx
    jz .more_nodes
    mov rcx, [rbx + 16]
    mov [r8 + 112], rcx
    jmp .link
.more_nodes:
    cmp qword [r8 + 128], 40
    jb .done
    mov rbx, [r8 + 120]
    add qword [r8 + 120], 40
    sub qword [r8 + 128], 40
.link:
    mov [rbx], rax
    mov [rbx + 8], rdi
    mov rcx, [rax + 16]
    mov [rbx + 16], rcx
    test rcx, rcx
    jz .first
    lea r11, [rbx + 16]
    mov [rcx + 24], r11
.first:
    lea r11, [rax + 16]
    mov [rbx + 24], r11
    mov [rax + 16], rbx
    mov rcx, [rdi + 272]
    mov [rbx + 32], rcx
    mov [rdi + 272], rbx
.noded:
    mov r10, rsi
    and r10d, 4095              ; the first byte
    lea rbp, [r9 + 1]
    shl rbp, 12
    cmp rdx, rbp
    cmovb rbp, rdx
    lea r11, [rbp - 1]
    and r11d, 4095              ; the last one
    mov rbx, [rax + 24]
    cmp rbx, 1
    je .next
    ja .bits
    mov ecx, r11d
    sub ecx, r10d
    cmp ecx, 4095
    jne .bitmap
    mov qword [rax + 24], 1
    jmp .next
.bitmap:
    mov rbx, [r8 + 232]
    test rbx, rbx
    jz .more_bitmaps
    mov rcx, [rbx]
    mov [r8 + 232], rcx
    jmp .clear
.more_bitmaps:
    cmp qword [r8 + 248], 520
    jb .done
    mov rbx, [r8 + 240]
    add qword [r8 + 240], 520
    sub qword [r8 + 248], 520
.clear:
    mov [rax + 24], rbx
    push rdi
    mov rdi, rbx
    xor eax, eax
    mov ecx, 65
    rep stosq
    pop rdi
.bits:
    mov ecx, r10d
    mov rax, -1
    shl rax, cl
    mov ecx, r11d
    not ecx
    mov r9, -1
    shr r9, cl
    shr r10d, 6
    shr r11d, 6
    cmp r10d, r11d
    je .one
    or [rbx + r10 * 8], rax
.cells:
    inc r10d
    cmp r10d, r11d
    je .last
    mov qword [rbx + r10 * 8], -1
    jmp .cells
.one:
    and r9, rax
.last:
    or [rbx + r11 * 8], r9
.next:
    mov rsi, rbp
    jmp .page
.done:
    mov rax, rsi
    pop rbp
    pop rbx
}
;

# The block's bytes not marked any more, its nodes and the entries without one free.
[* | rec:ptr:rdi] -> [*]
:asm _mc_unmark {
    push rbx
    push rbp
    lea r8, [rel _mc_st_global]
    mov rdx, [rdi + 16]
    mov rsi, [rdi + 24]
    add rsi, rdx
.node:
    mov rbx, [rdi + 272]
    test rbx, rbx
    jz .done
    mov rcx, [rbx + 32]
    mov [rdi + 272], rcx
    mov rax, [rbx]
    mov rcx, [rbx + 16]
    mov r11, [rbx + 24]
    mov [r11], rcx
    test rcx, rcx
    jz .alone
    mov [rcx + 24], r11
.alone:
    mov rcx, [r8 + 112]
    mov [rbx + 16], rcx
    mov [r8 + 112], rbx
    mov rbp, [rax + 24]
    test rbp, rbp
    jz .cleared
    mov r9, [rax]
    shl r9, 12
    mov r10, rdx
    sub r10, r9
    mov ecx, 0
    cmovb r10, rcx              ; the block's first byte in the page
    mov r11, rsi
    sub r11, r9
    dec r11
    mov ecx, 4095
    cmp r11, rcx
    cmova r11, rcx              ; its last one
    cmp rbp, 1
    jne .bits
    mov ecx, r11d
    sub ecx, r10d
    cmp ecx, 4095
    jne .cleared
    mov qword [rax + 24], 0
    jmp .cleared
.bits:
    mov ecx, r10d
    mov rbx, -1
    shl rbx, cl
    not rbx
    mov ecx, r11d
    not ecx
    mov r9, -1
    shr r9, cl
    not r9
    shr r10d, 6
    shr r11d, 6
    cmp r10d, r11d
    je .one
    and [rbp + r10 * 8], rbx
.cells:
    inc r10d
    cmp r10d, r11d
    je .last
    mov qword [rbp + r10 * 8], 0
    jmp .cells
.one:
    or r9, rbx
.last:
    and [rbp + r11 * 8], r9
.cleared:
    cmp qword [rax + 16], 0
    jne .node
    mov rbp, [rax + 24]
    cmp rbp, 1
    jbe .bare
    mov rcx, [r8 + 232]
    mov [rbp], rcx
    mov [r8 + 232], rbp
.bare:
    mov r9, [rax]
    mov rcx, 0x9E3779B97F4A7C15
    imul rcx, r9
    shr rcx, 48
    mov r10, [r8 + 104]
    lea r10, [r10 + rcx * 8]
.before:
    cmp [r10], rax
    je .out
    mov r10, [r10]
    add r10, 8
    jmp .before
.out:
    mov rcx, [rax + 8]
    mov [r10], rcx
    mov rcx, [r8 + 208]
    mov [rax + 8], rcx
    mov [r8 + 208], rax
    movzx ecx, r9w
    lea r11, [rel __l2_mc_map]
    cmp byte [r11 + rcx], 255
    je .node
    dec byte [r11 + rcx]
    jmp .node
.done:
    pop rbp
    pop rbx
}
;

# Room for an entry, a node and a bitmap: a slab more of those that have none.
[*] -> [*]
word _mc_room
    _mc_st 208 + __@ 0 == _mc_st 224 + __@ 32 < and if
        524288 16 + _mc_st 168 + _mc_slab _mc_st 216 + swap __! _mc_st 224 + 524288 __!
    end
    _mc_st 112 + __@ 0 == _mc_st 128 + __@ 40 < and if
        1048576 16 + _mc_st 168 + _mc_slab _mc_st 120 + swap __! _mc_st 128 + 1048576 __!
    end
    _mc_st 232 + __@ 0 == _mc_st 248 + __@ 520 < and if
        1048576 16 + _mc_st 168 + _mc_slab _mc_st 240 + swap __! _mc_st 248 + 1048576 __!
    end
end

# The bytes [lo, hi) of the block marked.
[*, rec:ptr, lo:ptr | hi:ptr] -> [*]
word _mc_span
    let r lo hi in
        begin
            r lo hi _mc_mark lo!
            lo hi u< not if break end
            _mc_room
        again
    end
end

# A live block's guards marked.
[* | rec:ptr] -> [*]
word _mc_pages_live
    let r in
        r r 16 + __@ r __@ _mc_span
        r r __@ r 8 + __@ + r 16 + __@ r 24 + __@ + _mc_span
    end
end

# A freed block's bytes: all of them.
[* | rec:ptr] -> [*]
word _mc_pages_freed
    let r in
        # (one page: its node stays)
        r 16 + __@ dup r 24 + __@ + 1 - bxor 12 shr if r _mc_unmark end
        r r 16 + __@ dup r 24 + __@ + _mc_span
    end
end

# None of them, the record going away.
[* | rec:ptr] -> [*]
word _mc_pages_del _mc_unmark end

elsedef

ifdef __L2_CHECK_THREADS
# (threadcheck.sl does not look at what is done under this file's lock.)
[* | bool] -> [*]
word _mc_busy _mc_c? if drop ret end tls 49424 + swap __! end
elsedef
[* | bool] -> [*]
word _mc_busy drop end
endif
[* | rec:ptr] -> [*]
word _mc_pages_live drop end
[* | rec:ptr] -> [*]
word _mc_pages_freed drop end
[* | rec:ptr] -> [*]
word _mc_pages_del drop end

endif

# The lock taken, the thread's accesses not checked.
[*] -> [*]
word _mc_enter 1 _mc_busy _mc_take _mc_owner tls __! end

# The same when the lock comes free soon: whether it did (see _hma_hold).
[*] -> [* | taken:bool]
word _mc_enter_soon _mc_lock _lock_soon dup if 1 _mc_busy _mc_owner tls __! end end

[*] -> [*]
word _mc_leave _mc_owner 0 __! _mc_drop 0 _mc_busy end

# ---- The checks

# The block's guard after it.
[* | rec:ptr] -> [*, addr:ptr | n:int]
word _mc_tail
    dup __@ over 8 + __@ +
    swap dup 16 + __@ swap 24 + __@ + over -
end

# The block's guards checked: an overrun or underrun reported, with where
# it was found (the label, and the call running), once.
[*, rec:ptr, label:ptr | n:int] -> [*]
word _mc_guards
    let r la ln in
        r 200 + __@ 1 band if ret end
        r 16 + __@ r 208 + __@ _MC_GUARD _mc_diff
        r _mc_tail _MC_GUARD _mc_diff
        let b a in
            b 0 < a 0 < and if ret end
            a 0 >= if
                "memcheck: overrun: " _mc_s r _mc_what " written past its end, " _mc_s
                r 8 + __@ a + r 8 + __@ r _mc_tail _MC_GUARD _mc_rdiff + _mc_at "\n" _mc_s
            end
            b 0 >= if
                "memcheck: underrun: " _mc_s r _mc_what " written before its start, " _mc_s
                b r 208 + __@ - r 16 + __@ r 208 + __@ _MC_GUARD _mc_rdiff r 208 + __@ - _mc_at "\n" _mc_s
            end
            r _mc_aline
            r 40 + __@ 2 == if r _mc_fline end
            la ln _mc_cline
            r _mc_error
        end
    end
end

# A freed block's bytes and guards checked: a write after its free
# reported, with where it was found, once.
[*, rec:ptr, label:ptr | n:int] -> [*]
word _mc_poisoned
    let r la ln in
        r 200 + __@ 1 band if ret end
        r __@ r 8 + __@ _MC_POISON _mc_diff
        dup 0 < if drop r la ln _mc_guards ret end
        r __@ r 8 + __@ _MC_POISON _mc_rdiff
        let lo hi in
            "memcheck: use after free: " _mc_s r _mc_what " written after its free, " _mc_s
            lo hi _mc_at "\n" _mc_s
            r _mc_aline
            r _mc_fline
            la ln _mc_cline
            r _mc_error
        end
    end
end

# Whether a free (or realloc) of the block at user by kind's free may go
# on: 0 after a report (a double free, a block of another allocator's, no
# block: salloc's sfree takes that, as sma.sl says).  _mc_cur holds the
# chain of the free.
[*, rec:ptr, user:ptr | kind:int] -> [* | ok:bool]
word _mc_bad_free
    let r u kd in
        r 0 == if
            kd 2 == if 0 ret end
            "memcheck: invalid free: " _mc_s _mc_st 192 + __@ _mc_st 200 + __@ _mc_s " of an address that is no " _mc_s kd 6 == if "mapping" else "block" end _mc_s "'s start\n" _mc_s
            "freed" _mc_cline
            0 _mc_error
            0 ret
        end
        r 40 + __@ 2 == if
            "memcheck: double free: " _mc_s r _mc_what " freed again\n" _mc_s
            r _mc_aline
            r _mc_fline
            "freed again" _mc_cline
            0 _mc_error
            0 ret
        end
        r 32 + __@ kd != if
            "memcheck: mismatched free: " _mc_s r _mc_what ", " _mc_s r 32 + __@ _mc_kind _mc_s ", freed as " _mc_s kd _mc_kind _mc_s "\n" _mc_s
            r _mc_aline
            "freed" _mc_cline
            0 _mc_error
            0 ret
        end
        1
    end
end

# ---- The quarantine

[* | rec:ptr] -> [*]
word _mc_q_push
    let r in
        r 184 + 0 __!
        _mc_st 40 + __@ dup if 184 + r __! else drop _mc_st 32 + r __! end
        _mc_st 40 + r __!
        _mc_st 48 + dup __@ r 24 + __@ + __!
        _mc_st 56 + dup __@ 1 + __!
    end
end

# The oldest block of the quarantine, taken out.
[*] -> [* | rec:ptr]
word _mc_q_pop
    _mc_st 32 + __@
    dup 184 + __@ _mc_st 32 + swap __!
    _mc_st 32 + __@ 0 == if _mc_st 40 + 0 __! end
    _mc_st 48 + dup __@ 2 pick 24 + __@ - __!
    _mc_st 56 + dup __@ 1 - __!
end

# A block out of the quarantine given back to its allocator.
[* | rec:ptr] -> [*]
word _mc_give
    let r in
        r __@ _mc_del
        r _mc_pages_del
        r 32 + __@ 5 == and-if _mc_c? not end if
            r 16 + __@ dup _mc_c_pending __@ __! _mc_c_pending!
        else
            r 16 + __@ r 24 + __@ r 48 + __@ call
        end
        r _mc_rec_free
    end
end

# A block out of the quarantine checked and given back to its allocator.
[* | rec:ptr] -> [*]
word _mc_release
    dup "found at a later free" _mc_poisoned
    _mc_give
end

# The oldest blocks given back while the quarantine is over its size.
[*] -> [*]
word _mc_q_trim
    while _mc_st 56 + __@ 1 > and-if _mc_st 48 + __@ _MC_QBYTES > _mc_st 56 + __@ _MC_QMAX > or end do
        _mc_q_pop _mc_release
    end
end

# ---- The allocators' words

ifdef __L2_CHECK_MEMORY_FULL
# core.sl's @, !, u8@, u8! and +! on a marked page: info the access's size,
# plus 256 for a write (512: a system call's).  (They mark the thread busy while
# it runs.)
[*, addr:ptr | info:any] -> [*]
word _mc_access
    let a info in
        _mc_take
        a a info 255 band + 1 -
        let lo hi in
            lo hi _mc_look
            dup and-if dup 200 + __@ 1 band not end if
                _mc_cur _mc_chain
                0 0 _mc_called
                lo hi info _mc_hit
            else
                drop
            end
        end
        _mc_drop
    end
end

# What the hook calls: done when the access's bytes are in one page and none of them is
# marked, as most are; else _mc_access.  (Without the lock, so not when threads run.)
[*, addr:ptr | info:any] -> [*]
:asm _mc_accessed {
    cmp qword [rel l2_tls_on], 0
    jne .look
    mov rdi, [r12 + 8]
    movzx esi, byte [r12]
    cmp esi, 16
    ja .look
    mov ecx, edi
    and ecx, 4095
    lea edx, [rcx + rsi]
    cmp edx, 4096
    ja .look
    shr rdi, 12
    mov rdx, 0x9E3779B97F4A7C15
    imul rdx, rdi
    shr rdx, 48
    lea r8, [rel _mc_st_global]
    mov r8, [r8 + 104]
    mov r8, [r8 + rdx * 8]
.entry:
    test r8, r8
    jz .fine
    cmp [r8], rdi
    je .has
    mov r8, [r8 + 8]
    jmp .entry
.has:
    mov r8, [r8 + 24]
    cmp r8, 1
    jb .fine
    je .look
    mov edx, ecx
    shr edx, 3
    mov edx, [r8 + rdx]
    and ecx, 7
    shr edx, cl                 ; (the bytes' bits, 25 or more)
    mov ecx, esi
    mov esi, 1
    shl esi, cl
    dec esi
    test edx, esi
    jnz .look
.fine:
    add r12, 16
    jmp .done
.look:
    call w__mc_access
.done:
}
;

# The block whose guards an access of the bytes [lo, hi] reaches, or the freed block it
# does (0: none): the one with the first byte of them that is marked.
[*, lo:ptr:rdi | hi:ptr:rsi] -> [* | rec:ptr:rax]
:asm _mc_look {
    push rbx
    mov r9, rdi
    shr r9, 12                  ; the page
.page:
    mov rcx, 0x9E3779B97F4A7C15
    imul rcx, r9
    shr rcx, 48
    lea r8, [rel _mc_st_global]
    mov r8, [r8 + 104]
    mov r8, [r8 + rcx * 8]
.entry:
    test r8, r8
    jz .next
    cmp [r8], r9
    je .has
    mov r8, [r8 + 8]
    jmp .entry
.has:
    mov rcx, r9
    shl rcx, 12
    xor eax, eax
    mov r10, rdi
    sub r10, rcx
    cmovb r10, rax              ; the first byte in the page
    mov r11, rsi
    sub r11, rcx
    mov eax, 4095
    cmp r11, rax
    cmova r11, rax              ; the last one
    mov rbx, [r8 + 24]
    cmp rbx, 1
    jb .next
    je .marked
    mov ecx, r10d
    mov rax, -1
    shl rax, cl
    mov ecx, r11d
    not ecx
    mov rdx, -1
    shr rdx, cl
    shr r10d, 6
    shr r11d, 6
    cmp r10d, r11d
    je .one
    and rax, [rbx + r10 * 8]
    jnz .bit
.cells:
    inc r10d
    cmp r10d, r11d
    je .last
    mov rax, [rbx + r10 * 8]
    test rax, rax
    jnz .bit
    jmp .cells
.one:
    and rdx, rax
.last:
    mov rax, [rbx + r11 * 8]
    and rax, rdx
    jz .next
.bit:
    bsf rax, rax
    shl r10d, 6
    add r10, rax
.marked:
    mov rcx, r9
    shl rcx, 12
    add r10, rcx                ; the first marked byte
    mov rcx, [r8 + 16]
.node:
    test rcx, rcx
    jz .next
    mov rax, [rcx + 8]
    mov rdx, r10
    sub rdx, [rax + 16]
    cmp rdx, [rax + 24]
    jae .skip                   ; not in the raw block
    cmp qword [rax + 40], 2
    je .done
    mov rdx, r10
    sub rdx, [rax]
    cmp rdx, [rax + 8]
    jae .done                   ; in a guard
.skip:
    mov rcx, [rcx + 16]
    jmp .node
.next:
    inc r9
    mov rax, rsi
    shr rax, 12
    cmp r9, rax
    jbe .page
    xor eax, eax
.done:
    pop rbx
}
;

# That access reported, once a block.
[*, rec:ptr, lo:any, hi:any | info:any] -> [*]
word _mc_hit
    let r lo hi info in
        r 200 + __@ 1 band if ret end
        "memcheck: " _mc_s
        r 40 + __@ 2 == if "use after free: " elif lo r __@ u< if "underrun: " else "overrun: " end _mc_s
        info 256 band if "a write of " else "a read of " end _mc_s hi lo - 1 + _mc_bytes
        info 512 band if _mc_sys_regs __@ 120 + __@ 480 < if " by the system call " else " by " end _mc_s _mc_sys_name __@ _mc_sys_len __@ _mc_s end
        info 256 band if " to " else " from " end _mc_s r _mc_what r 40 + __@ 2 == if ", freed, " else ", " end _mc_s
        lo r __@ - hi r __@ - _mc_at "\n" _mc_s
        info 256 band if "written" else "read" end _mc_cline
        r _mc_aline
        r 40 + __@ 2 == if r _mc_fline end
        r _mc_error
    end
end

# ---- The memory of system calls (=full)
#
# The compiler writes a call of __l2_mc_sys before each syscall instruction of the
# program (its :asm words' and the built-in word's), which comes to
# _mc_sys_entry.  What the kernel is asked to do later (io_uring's entries, asynchronous
# I/O) is not seen, nor what ioctl, fcntl and the like take.

# Before a system call, with its registers as they are; all are kept.  A call whose
# number _mc_sys_nrs does not have goes on at once: a new thread makes some before
# its block is there.
[*] -> [*]
preserve :asm _mc_sys_entry {
    pushfq
    cmp rax, 512
    jae .out
    push rbx
    lea rbx, [rel _mc_sys_nrs_global]
    cmp byte [rbx + rax], 0
    pop rbx
    je .out
    push rax
    push rcx
    push rbx
    push rbp
    push r11
    push r12
    push r13
    push r14
    push r15
    push r9
    push r8
    push r10
    push rdx
    push rsi
    push rdi
    lea rdx, [rel __tls_main]
    cmp qword [rel l2_tls_on], 0
    je .block
    mov rdx, [gs:8]
.block:
    push rdx
    cmp qword [rdx + 49424], 0
    jne .back
    mov qword [rdx + 49424], 1
    mov rbp, rsp
    push rbp
    sub rsp, 528
    and rsp, -16
    fxsave [rsp]
    mov [rsp + 512], rbp
    sub r12, 264                ; (what an :asm body may have below it)
    and r12, -8
    mov [r12], rbp
    cld
    call [rel _mc_sys_xt_global]
    fxrstor [rsp]
    mov rsp, [rsp + 512]
    mov rdx, [rsp]
    mov qword [rdx + 49424], 0
.back:
    add rsp, 8
    pop rdi
    pop rsi
    pop rdx
    pop r10
    pop r8
    pop r9
    pop r15
    pop r14
    pop r13
    pop r12
    pop r11
    pop rbp
    pop rbx
    pop rcx
    pop rax
.out:
    popfq
}
;

[*] -> [*]
word __mc_sys_reserve
    "alignb 8" ct-output-append-bss
    "__l2_mc_sys_hook: resq 1" ct-output-append-bss
end
immediate compile-only
__mc_sys_reserve

# Where __l2_mc_sys goes.
[* | entry:ptr:rax] -> [*]
:asm _mc_sys_hook! { mov [rel __l2_mc_sys_hook], rax }
;

# The system call's argument i, from 0.
[* | i:int] -> [* | any]
word _mc_arg 1 + 8 * _mc_sys_regs __@ + __@ end

[*, name:ptr | n:int] -> [*]
word _mc_sys_is _mc_sys_len! _mc_sys_name! end

# The bytes a system call reads (512) or writes (768), looked at.
[*, addr:ptr, n:int | info:int] -> [*]
word _mc_bytes_of
    let a n info in
        a 0 == n 0 <= or if ret end
        # (the kernel moves no more at once)
        a a n 0x7ffff000 min + 1 - let lo hi in
            lo hi _mc_look
            dup if
                _mc_from _mc_sys_regs __@ 136 + __!
                _mc_cur _mc_chain
                _mc_from 0 __!
                0 0 _mc_called
                lo hi info _mc_hit
            else
                drop
            end
        end
    end
end

# Whether the program may look there itself: the kernel gives an error for an
# address that is none, and so must the program with the checks.
[*, addr:ptr | n:int] -> [* | bool]
word _mc_mapped?
    let a n in
        a 4096 u< n 0x10000 > or if 0 ret end
        a -4096 band let page in page a n + page - _mc_sys_seen 3 27 syscall 0 == end
    end
end

# The same as _mc_reads, of a search that may end before: only a block that was
# freed is told.
[*, i:int | k:int] -> [*]
word _mc_reads_freed
    let i k in
        i _mc_arg let a in
            a if a a _mc_look dup if 40 + __@ 2 == end if i k _mc_reads end end
        end
    end
end

# Argument i is the address of as many bytes as argument k says, which are read.
[*, i:int | k:int] -> [*]
word _mc_reads _mc_arg swap _mc_arg swap 512 _mc_bytes_of end

# The same, which are written.
[*, i:int | k:int] -> [*]
word _mc_fills _mc_arg swap _mc_arg swap 768 _mc_bytes_of end

# Argument i is the address of n bytes, which are read (0: none).
[*, i:int | n:int] -> [*]
word _mc_reads_n swap _mc_arg swap 512 _mc_bytes_of end

[*, i:int | n:int] -> [*]
word _mc_fills_n swap _mc_arg swap 768 _mc_bytes_of end

# Argument i is the address of as many records of size bytes as argument k says.
[*, i:int, k:int | size:int] -> [*]
word _mc_fills_each
    let i k size in k _mc_arg 0xffffffff band let n in i _mc_arg n 0x100000 min size * 768 _mc_bytes_of end end
end

# Argument i is the address of a buffer whose size is in 4 bytes at argument k.
[*, i:int | k:int] -> [*]
word _mc_fills_upto
    let i k in
        k _mc_arg let p in
            p 4 _mc_mapped? if
                p 4 768 _mc_bytes_of
                i _mc_arg p __@ 0xffffffff band 768 _mc_bytes_of
            end
        end
    end
end

# A text that ends with a 0, which is read (128 KiB at most).
[* | addr:ptr] -> [*]
word _mc_text_at
    let a in
        0
        while dup 0x20000 < do
            # (a page at a time: the next one may be none)
            a over + let p in
                p 1 _mc_mapped? not if break end
                p -4096 band 4096 + p - let n in
                    p n 0 index_of_byte let at in
                        at 0 >= if at + 1 + break end
                        n +
                    end
                end
            end
        end
        a swap 512 _mc_bytes_of
    end
end

# Argument i is the address of a text.
[* | i:int] -> [*]
word _mc_text _mc_arg _mc_text_at end

# Argument i is the address of addresses of texts, the last one 0.
[* | i:int] -> [*]
word _mc_texts
    _mc_arg let p in
        0
        while dup 0x4000 < and-if p over 8 * + dup 8 _mc_mapped? if __@ else drop 0 end end do
            p over 8 * + dup 8 512 _mc_bytes_of __@ _mc_text_at
            1 +
        end
        drop
    end
end

# n pairs of an address and a length, which are read; their bytes are read (info
# 512) or written (768).
[*, addr:ptr, n:int | info:int] -> [*]
word _mc_vec
    let a n info in
        n 0 <= n 1024 > or if ret end
        a n 16 * 512 _mc_bytes_of
        a n 16 * _mc_mapped? if
            0
            while dup n < do
                a over 16 * + let p in p __@ p 8 + __@ info _mc_bytes_of end
                1 +
            end
            drop
        end
    end
end

[*, i:int | k:int] -> [*]
word _mc_reads_vec _mc_arg swap _mc_arg swap 512 _mc_vec end

[*, i:int | k:int] -> [*]
word _mc_fills_vec _mc_arg swap _mc_arg swap 768 _mc_vec end

# Argument i is the address of a msghdr: a name, the pairs and what goes with
# them.
[*, i:int | info:int] -> [*]
word _mc_msg
    let i info in
        i _mc_arg let m in
            m 56 512 _mc_bytes_of
            m 56 _mc_mapped? if
                m __@ m 8 + __@ 0xffffffff band info _mc_bytes_of
                m 16 + __@ m 24 + __@ info _mc_vec
                m 32 + __@ m 40 + __@ info _mc_bytes_of
            end
        end
    end
end

[* | i:int] -> [*]
word _mc_reads_msg 512 _mc_msg end

[* | i:int] -> [*]
word _mc_fills_msg 768 _mc_msg end

# A system call looked at: its registers as _mc_sys_entry has them (from the second
# cell: the arguments; the sixteenth: the number).
[* | regs:ptr] -> [*]
word _mc_sys
    let regs in
        _mc_take
        _mc_sys_regs regs __!
        regs 120 + __@ _mc_sys_look
        _mc_drop
    end
end

# What of the memory the system call takes and fills: `ADDRESS SIZE` are numbers
# of arguments, ..._n's size is in bytes.
[* | nr:int] -> [*]
word _mc_sys_look
    match
        [0] => "read" _mc_sys_is 1 2 _mc_fills
        [1] => "write" _mc_sys_is 1 2 _mc_reads
        [17] => "pread64" _mc_sys_is 1 2 _mc_fills
        [18] => "pwrite64" _mc_sys_is 1 2 _mc_reads
        [19] => "readv" _mc_sys_is 1 2 _mc_fills_vec
        [20] => "writev" _mc_sys_is 1 2 _mc_reads_vec
        [295] => "preadv" _mc_sys_is 1 2 _mc_fills_vec
        [296] => "pwritev" _mc_sys_is 1 2 _mc_reads_vec
        [327] => "preadv2" _mc_sys_is 1 2 _mc_fills_vec
        [328] => "pwritev2" _mc_sys_is 1 2 _mc_reads_vec
        [2] => "open" _mc_sys_is 0 _mc_text
        [257] => "openat" _mc_sys_is 1 _mc_text
        [437] => "openat2" _mc_sys_is 1 _mc_text 2 3 _mc_reads
        [85] => "creat" _mc_sys_is 0 _mc_text
        [4] => "stat" _mc_sys_is 0 _mc_text 1 144 _mc_fills_n
        [5] => "fstat" _mc_sys_is 1 144 _mc_fills_n
        [6] => "lstat" _mc_sys_is 0 _mc_text 1 144 _mc_fills_n
        [262] => "newfstatat" _mc_sys_is 1 _mc_text 2 144 _mc_fills_n
        [332] => "statx" _mc_sys_is 1 _mc_text 4 256 _mc_fills_n
        [21] => "access" _mc_sys_is 0 _mc_text
        [269] => "faccessat" _mc_sys_is 1 _mc_text
        [439] => "faccessat2" _mc_sys_is 1 _mc_text
        [59] => "execve" _mc_sys_is 0 _mc_text 1 _mc_texts 2 _mc_texts
        [322] => "execveat" _mc_sys_is 1 _mc_text 2 _mc_texts 3 _mc_texts
        [76] => "truncate" _mc_sys_is 0 _mc_text
        [78] => "getdents" _mc_sys_is 1 2 _mc_fills
        [217] => "getdents64" _mc_sys_is 1 2 _mc_fills
        [79] => "getcwd" _mc_sys_is 0 1 _mc_fills
        [80] => "chdir" _mc_sys_is 0 _mc_text
        [82] => "rename" _mc_sys_is 0 _mc_text 1 _mc_text
        [264] => "renameat" _mc_sys_is 1 _mc_text 3 _mc_text
        [316] => "renameat2" _mc_sys_is 1 _mc_text 3 _mc_text
        [83] => "mkdir" _mc_sys_is 0 _mc_text
        [258] => "mkdirat" _mc_sys_is 1 _mc_text
        [84] => "rmdir" _mc_sys_is 0 _mc_text
        [86] => "link" _mc_sys_is 0 _mc_text 1 _mc_text
        [265] => "linkat" _mc_sys_is 1 _mc_text 3 _mc_text
        [87] => "unlink" _mc_sys_is 0 _mc_text
        [263] => "unlinkat" _mc_sys_is 1 _mc_text
        [88] => "symlink" _mc_sys_is 0 _mc_text 1 _mc_text
        [266] => "symlinkat" _mc_sys_is 0 _mc_text 2 _mc_text
        [89] => "readlink" _mc_sys_is 0 _mc_text 1 2 _mc_fills
        [267] => "readlinkat" _mc_sys_is 1 _mc_text 2 3 _mc_fills
        [90] => "chmod" _mc_sys_is 0 _mc_text
        [268] => "fchmodat" _mc_sys_is 1 _mc_text
        [92] => "chown" _mc_sys_is 0 _mc_text
        [94] => "lchown" _mc_sys_is 0 _mc_text
        [260] => "fchownat" _mc_sys_is 1 _mc_text
        [132] => "utime" _mc_sys_is 0 _mc_text
        [235] => "utimes" _mc_sys_is 0 _mc_text
        [280] => "utimensat" _mc_sys_is 1 _mc_text 2 32 _mc_reads_n
        [133] => "mknod" _mc_sys_is 0 _mc_text
        [161] => "chroot" _mc_sys_is 0 _mc_text
        [44] => "sendto" _mc_sys_is 1 2 _mc_reads 4 5 _mc_reads
        [45] => "recvfrom" _mc_sys_is 1 2 _mc_fills 4 5 _mc_fills_upto
        [46] => "sendmsg" _mc_sys_is 1 _mc_reads_msg
        [47] => "recvmsg" _mc_sys_is 1 _mc_fills_msg
        [42] => "connect" _mc_sys_is 1 2 _mc_reads
        [49] => "bind" _mc_sys_is 1 2 _mc_reads
        [43] => "accept" _mc_sys_is 1 2 _mc_fills_upto
        [288] => "accept4" _mc_sys_is 1 2 _mc_fills_upto
        [51] => "getsockname" _mc_sys_is 1 2 _mc_fills_upto
        [52] => "getpeername" _mc_sys_is 1 2 _mc_fills_upto
        [53] => "socketpair" _mc_sys_is 3 8 _mc_fills_n
        [54] => "setsockopt" _mc_sys_is 3 4 _mc_reads
        [55] => "getsockopt" _mc_sys_is 3 4 _mc_fills_upto
        [7] => "poll" _mc_sys_is 0 1 8 _mc_fills_each
        [271] => "ppoll" _mc_sys_is 0 1 8 _mc_fills_each
        [232] => "epoll_wait" _mc_sys_is 1 2 12 _mc_fills_each
        [281] => "epoll_pwait" _mc_sys_is 1 2 12 _mc_fills_each
        [233] => "epoll_ctl" _mc_sys_is 3 12 _mc_reads_n
        [22] => "pipe" _mc_sys_is 0 8 _mc_fills_n
        [293] => "pipe2" _mc_sys_is 0 8 _mc_fills_n
        [35] => "nanosleep" _mc_sys_is 0 16 _mc_reads_n 1 16 _mc_fills_n
        [230] => "clock_nanosleep" _mc_sys_is 2 16 _mc_reads_n 3 16 _mc_fills_n
        [228] => "clock_gettime" _mc_sys_is 1 16 _mc_fills_n
        [96] => "gettimeofday" _mc_sys_is 0 16 _mc_fills_n
        [201] => "time" _mc_sys_is 0 8 _mc_fills_n
        [40] => "sendfile" _mc_sys_is 2 8 _mc_fills_n
        [326] => "copy_file_range" _mc_sys_is 1 8 _mc_fills_n 3 8 _mc_fills_n
        [318] => "getrandom" _mc_sys_is 0 1 _mc_fills
        [319] => "memfd_create" _mc_sys_is 0 _mc_text
        [254] => "inotify_add_watch" _mc_sys_is 1 _mc_text
        [61] => "wait4" _mc_sys_is 1 4 _mc_fills_n 3 144 _mc_fills_n
        [63] => "uname" _mc_sys_is 0 390 _mc_fills_n
        [99] => "sysinfo" _mc_sys_is 0 112 _mc_fills_n
        [97] => "getrlimit" _mc_sys_is 1 16 _mc_fills_n
        [98] => "getrusage" _mc_sys_is 1 144 _mc_fills_n
        [160] => "setrlimit" _mc_sys_is 1 16 _mc_reads_n
        [302] => "prlimit64" _mc_sys_is 2 16 _mc_reads_n 3 16 _mc_fills_n
        [310] => "process_vm_readv" _mc_sys_is 1 2 _mc_fills_vec
        [311] => "process_vm_writev" _mc_sys_is 1 2 _mc_reads_vec
        # (no system calls: the words of mem.sl with a line `;checked N`; 13 is rcx)
        [480] => "memcpy" _mc_sys_is 0 13 _mc_fills 1 13 _mc_reads
        [481] => "memmove" _mc_sys_is 0 13 _mc_fills 1 13 _mc_reads
        [482] => "memcmp" _mc_sys_is 1 13 _mc_reads 0 13 _mc_reads
        [483] => "memeq" _mc_sys_is 1 13 _mc_reads 0 13 _mc_reads
        [484] => "memset_bytes" _mc_sys_is 0 13 _mc_fills
        [485] => "strlen" _mc_sys_is 1 _mc_text
        [486] => "index_of_byte" _mc_sys_is 0 13 _mc_reads_freed
        [_] =>
    end
end

[*] -> [*]
word _mc_sys_init
    [ 0 1 17 18 19 20 295 296 327 328 2 257 437 85 4 5 6 262 332 21 269 439 59 322 76
      78 217 79 80 82 264 316 83 258 84 86 265 87 263 88 266 89 267 90 268 92 94 260
      132 235 280 133 161 44 45 46 47 42 49 43 288 51 52 53 54 55 7 271 232 281 233 22
      293 35 230 228 96 201 40 326 318 319 254 61 63 99 97 98 160 302 310 311 480 481 482 483 484 485 486 ]
    let l in
        l __@ 0
        while 2dup > do
            l over 1 + 8 * + __@ _mc_sys_nrs + 1 u8!
            1 +
        end
        2drop
        l dup __@ 1 + 8 * munmap drop
    end
    _mc_sys_xt &_mc_sys __!
    &_mc_sys_entry _mc_sys_hook!
end

# No access checked while C's malloc and the like run (another thread's
# are not either then).
[*] -> [*]
word _mc_c_unhook 0 _mc_hook! end

# Checked again (the first block's _mc_init sets the hook).
[*] -> [*]
word _mc_c_rehook
    _mc_c_on __@ 1 == if _mc_st 136 + __@ if &_mc_accessed _mc_hook! end end
end

# No more checks of the accesses (at exit).
[*] -> [*]
word _mc_unhook 0 _mc_hook! end

# The page table, and the hook core.sl's accesses call (the first block; one that
# C's malloc makes: _mc_c_rehook sets it, after the lock is given back).
[*] -> [*]
word _mc_init
    _mc_st 136 + __@ if ret end
    _mc_st 136 + 1 __!
    65536 8 * map_alloc _mc_st 104 + swap __!
    _mc_sys_init
    _mc_c? not if &_mc_accessed _mc_hook! end
end
elsedef
[*] -> [*]
word _mc_init end
[*] -> [*]
word _mc_unhook end
[*] -> [*]
word _mc_c_unhook end
[*] -> [*]
word _mc_c_rehook end
endif

# A raw block of the allocator made a checked one: its guards filled, its
# record made (kind's, given back by putter; an arena's, put on its list:
# the arena's cell 32, its chunk the arena's cell 0; name: the allocator's
# word).  The block's address.
[*, raw:ptr, rawsize:int, before:int, size:int, kind:int, putter:ptr, arena:ptr, name:ptr | n:int] -> [* | user:ptr]
word _mc_track
    let raw rs bf sz kd pt ar na nn in
        _mc_enter
        _mc_init
        _mc_rec_new
        let r in
            r raw bf + __!
            r 8 + sz __!
            r 16 + raw __!
            r 24 + rs __!
            r 32 + kd __!
            r 40 + 1 __!
            r 48 + pt __!
            r 208 + bf __!
            r 240 + na __!
            r 248 + nn __!
            r _mc_rec_link
            r 56 + _mc_chain
            raw bf _MC_GUARD _mc_fill
            raw bf + sz + raw rs + over - _MC_GUARD _mc_fill
            ar if
                r 192 + ar __!
                r 216 + ar __@ __!
                r 184 + ar 32 + __@ __!
                ar 32 + r __!
            end
            r _mc_put
            kd 1 == if _mc_st 96 + dup __@ 1 + __! end
            r _mc_pages_live
            _mc_leave
            raw bf +
        end
    end
end noinline

# The raw block a block of size bytes takes.
[* | size:int] -> [* | rawsize:int]
word _mc_raw_size 7 + -8 band 32 + end

# A checked block of size bytes from the allocator: getter ([* | rawsize:any] -> [* | raw:any], 0 or below 0 when it has none) gives its raw block, putter
# ([*, raw:any | rawsize:any] -> [*]) takes it back; name is the allocator's word
# called.  0 when there is none, or for a size below 1 (malloc's: below 0)
# or over 2^62.
[*, size:int, kind:int, getter:ptr, putter:ptr, name:ptr | n:int] -> [* | user:ptr]
word _mc_alloc
    let sz kd gt pt na nn in
        sz kd 5 == if 0 else 1 end < sz 4611686018427387904 > or if 0 ret end
        sz _mc_raw_size
        let rs in
            # (the allocator's own accesses not checked: one of its words
            # holding its lock must not wait for this file's)
            1 _mc_busy rs gt call 0 _mc_busy
            dup 0 <= if drop 0 ret end
            rs 16 sz kd pt 0 na nn _mc_track
        end
    end
end noinline

# The block freed by kind's free (0: nothing): its guards checked, then
# filled with 0xfd and kept in the quarantine (1); or the error reported
# (0).  (The allocators' words use the flag, so that their call of this is
# no tail call, which would leave them out of the chain.)
[*, user:ptr, kind:int, name:ptr | n:int] -> [* | freed:bool]
word _mc_free
    let u kd na nn in
        u 0 == if 0 ret end
        _mc_enter
        _mc_cur _mc_chain
        na nn _mc_called
        u _mc_find
        let r in
            r u kd _mc_bad_free dup if
                r 120 + _mc_cur 64 memcpy 2drop
                r 256 + na __!
                r 264 + nn __!
                r "found when freed" _mc_guards
                r _mc_pages_freed
                r 40 + 2 __!
                u r 8 + __@ _MC_POISON _mc_fill
                kd 1 == if _mc_st 96 + dup __@ 1 - __! end
                r _mc_q_push
                _mc_q_trim
            end
        end
        _mc_leave
    end
end noinline

# Whether free may unmap what is at user: 0 after a report, for a block of another
# allocator's (it would take the whole page away, with all that is in it, or be
# refused by the system) and for an address inside a page.
[* | user:ptr] -> [* | ok:bool]
word _mc_free_ok?
    let u in
        # (none, or an error's number; or an allocator gives its own memory back)
        u 1 < _mc_owner __@ tls == or if 1 ret end
        _mc_enter
        _mc_cur _mc_chain
        "free" _mc_called
        u _mc_find let r in
            r if r u 6 _mc_bad_free
            elif u 4095 band if 0 u 6 _mc_bad_free
            else 1 end
        end
        _mc_leave
    end
end noinline

# The size of the live block at user, or -1 after a report (as a free's):
# the realloc words' check.
[*, user:ptr, kind:int, name:ptr | n:int] -> [* | size:int]
word _mc_size
    let u kd na nn in
        _mc_enter
        _mc_cur _mc_chain
        na nn _mc_called
        u _mc_find
        let r in
            r u kd _mc_bad_free if r 8 + __@ else -1 end
        end
        _mc_leave
    end
end noinline

# An index of a list's word (name) that is not below its length, told: the word goes on
# with what is there.  (Twenty of them: a loop has no end of them else.)
[*, i:int, len:int, name:ptr | n:int] -> [*]
word _mc_index
    let i len na nn in
        _mc_on? not if ret end
        _mc_enter
        _mc_indexes __@ 1 + let k in
            _mc_indexes k __!
            k 20 > if
                _mc_st 64 + dup __@ 1 + __!
            else
                _mc_cur _mc_chain
                na nn _mc_called
                "memcheck: bad index: " _mc_s i _mc_n ", but the list has " _mc_s len _mc_n len 1 == if " element\n" else " elements\n" end _mc_s
                "used" _mc_cline
                k 20 == if "  (the next ones are only counted)\n" _mc_s end
                0 _mc_error
            end
        end
        _mc_leave
    end
end noinline

# A new checked block of size bytes holding the old one's first bytes, the
# old one freed (as _mc_free), and 1; 0 1 when there is no memory (the old
# one kept); 0 0 when the old one is no live block of kind's (reported).
# A user of 0 is an allocation.
[*, user:ptr, size:int, kind:int, getter:ptr, putter:ptr, name:ptr | n:int] -> [*, user:ptr | ok:bool]
word _mc_realloc
    let u sz kd gt pt na nn in
        u 0 == if sz kd gt pt na nn _mc_alloc 1 ret end
        u kd na nn _mc_size
        let old in
            old 0 < if 0 0 ret end
            sz kd gt pt na nn _mc_alloc
            dup 0 == if 1 ret end
            dup u old sz min memcpy 2drop
            u kd na nn _mc_free drop
            1
        end
    end
end noinline

# The live blocks from halloc (hma.sl's halloc_count).
[*] -> [* | n:int]
word _mc_live _mc_st 96 + __@ end

# Every record of a kind's blocks dropped, unchecked (hma.sl's hshutdown:
# the memory is gone).
[* | kind:int] -> [*]
word _mc_forget_kind
    let kd in
        _mc_enter
        # (the quarantine without them)
        _mc_st 32 + __@
        _mc_st 32 + 0 __! _mc_st 40 + 0 __! _mc_st 48 + 0 __! _mc_st 56 + 0 __!
        while dup do
            dup 184 + __@ swap
            dup 32 + __@ kd != if _mc_q_push else drop end
        end
        drop
        _mc_st 176 + __@
        while dup do
            dup 232 + __@ swap
            dup 32 + __@ kd == if
                dup __@ _mc_del dup _mc_pages_del _mc_rec_free
            else
                drop
            end
        end
        drop
        kd 1 == if _mc_st 96 + 0 __! end
        _mc_leave
    end
end

# A checked block of an arena's: its raw block, its size, the word called.
[*, arena:ptr, raw:ptr, rawsize:int, size:int, name:ptr | n:int] -> [* | user:ptr]
word _mc_arena_track
    let ar raw rs sz na nn in
        raw rs 16 sz 4 0 ar na nn _mc_track
    end
end

# The record of the arena's newest block (0: none).
[* | arena:ptr] -> [* | rec:ptr]
word _mc_arena_newest 32 + __@ end

[* | rec:ptr] -> [* | user:ptr]
word _mc_rec_user __@ end

# The chunk the block was allocated in.
[* | rec:ptr] -> [* | chunk:ptr]
word _mc_rec_chunk 216 + __@ end

# The arena's newest block checked (label: where, as "found when the arena
# was reset"; name: the arena's word called), and forgotten.
[*, arena:ptr, label:ptr, n:int, name:ptr | nn:int] -> [*]
word _mc_arena_forget
    let ar la ln na nn in
        _mc_enter
        _mc_cur _mc_chain
        na nn _mc_called
        ar 32 + __@
        let r in
            ar 32 + r 184 + __@ __!
            r la ln _mc_guards
            r __@ _mc_del
            r _mc_pages_del
            r _mc_rec_free
        end
        _mc_leave
    end
end

# ---- C's malloc, free, calloc and realloc

# Where the program's malloc (r10 0), free (1), calloc (2) and realloc (3)
# jump, C's arguments in rdi and rsi and the C library's four in the table
# at rax: _mc_c_do run on a data stack of its own, one call at a time (the
# program's stacks may be anywhere in C code, and its threads have none),
# its accesses not checked (=full).
[*] -> [*]
preserve :asm _mc_c_entry {
    cmp qword [rel _mc_c_on_global], 0
    jne .on
    jmp [rax + r10 * 8]
.on:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi
    mov rbp, rsi
    mov r15, rax
.take:
    mov eax, 1
    xchg [rel _mc_c_lock_global], rax
    test rax, rax
    jz .taken
    mov eax, 24                 ; sched_yield
    syscall
    jmp .take
.taken:
    lea rax, [rsp + 48]
    mov [rel _mc_c_rsp_global], rax
    mov [rel _mc_c_r14_global], r14
    mov [rel _mc_c_tab_global], r15
    lea r12, [rel __l2_mc_c_stack]
    lea r13, [r12 + 16384]
    add r12, 65000
    mov [r12 + 16], rbx
    mov [r12 + 8], rbp
    mov [r12], r10
    sub rsp, 8
    cld
    call [rel _mc_c_do_xt_global]
    add rsp, 8
    mov rbx, [r12]
    xor eax, eax
    xchg [rel _mc_c_lock_global], rax
    mov rax, rbx
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
}
;

# The C library's own malloc and the like (k as _mc_c_entry's r10).
[*, a:any:rdi, b:any:rsi | k:any:rcx] -> [* | result:any:rax]
:asm _mc_c_real {
    mov rax, [rel _mc_c_tab_global]
    push rbp
    mov rbp, rsp
    and rsp, -16
    call [rax + rcx * 8]
    mov rsp, rbp
    pop rbp
}
;

[* | rawsize:int] -> [* | raw:ptr]
word _mc_c_get 0 0 _mc_c_real end

[*, raw:ptr | rawsize:int] -> [*]
word _mc_c_put drop 0 1 _mc_c_real drop end

# Whether the block is one with a record (a live one, or freed: free and
# realloc report it); another is the C library's own (malloc's before the
# program's start, aligned_alloc's).
[* | user:ptr] -> [* | bool]
word _mc_c_ours? _mc_enter _mc_find 0 != _mc_leave end

[*, size:int, name:ptr | n:int] -> [* | user:ptr]
word _mc_c_alloc
    let sz na nn in sz 5 &_mc_c_get &_mc_c_put na nn _mc_alloc end
end noinline

[*, n:int | size:int] -> [* | user:ptr]
word _mc_c_calloc
    let n sz in
        n 0 < sz 0 < or if 0 ret end
        sz if n 4611686018427387904 sz / > if 0 ret end end
        n sz * "calloc" _mc_c_alloc
        dup if dup n sz * memzero end
    end
end noinline

[* | user:ptr] -> [*]
word _mc_c_free
    dup 0 == if drop ret end
    dup _mc_c_ours? if 5 "free" _mc_free else 0 1 _mc_c_real end
    drop
end noinline

[*, user:ptr | size:int] -> [* | user:ptr]
word _mc_c_realloc
    let u sz in
        u 0 == if sz "realloc" _mc_c_alloc ret end
        u _mc_c_ours? not if u sz 3 _mc_c_real ret end
        sz 0 == if u 5 "realloc" _mc_free drop 0 ret end
        u sz 5 &_mc_c_get &_mc_c_put "realloc" _mc_realloc drop
    end
end noinline

# The same after the checks at exit, whose records are gone: the C
# library's, but for the blocks that were live then (_mc_c_end marked
# them), which are not freed.
[*, a:ptr, b:any | k:any] -> [* | result:any]
word _mc_c_ended
    let a b k in
        k 1 == k 3 == a 0 != and or a 0 != and if
            a 16 - __@ _MC_C_ENDED == if
                k 1 == b 0 == or if 0 ret end
                b 0 0 _mc_c_real
                dup if dup a a 8 - __@ b min memcpy 2drop end
                ret
            end
        end
        a b k _mc_c_real
    end
end

# C's call of malloc and the like, k as _mc_c_entry's r10.
[*, a:any, b:int | k:any] -> [* | result:any]
word _mc_c_do
    _mc_c_on __@ 2 == if _mc_c_ended ret end
    _mc_c_unhook
    _mc_c_pending __@ if
        _mc_enter _mc_c_pending __@ 0 _mc_c_pending! _mc_leave
        while dup do dup __@ swap 0 1 _mc_c_real drop end
        drop
    end
    let a b k in
        k 0 == if a "malloc" _mc_c_alloc
        elif k 1 == if a _mc_c_free 0
        elif k 2 == if a b _mc_c_calloc
        else a b _mc_c_realloc end
    end
    _mc_c_rehook
end noinline

# At exit: a live block of malloc's marked for _mc_c_ended in its guard,
# with its size.
[* | rec:ptr] -> [*]
word _mc_c_end
    let r in
        r 32 + __@ 5 == r 40 + __@ 1 == and if
            r __@ 16 - _MC_C_ENDED __!
            r __@ 8 - r 8 + __@ __!
        end
    end
end

# ---- For a program that runs a word many times (fuzz.sl)

global _mc_run_mark         # a record of no block: those after it are the run's

# A run starts: the blocks made from here on are its.
[*] -> [*]
word _mc_run_begin
    _mc_enter _mc_init
    _mc_run_mark __@ dup if
        dup _mc_rec_unlink
    else
        # (as one reported: nothing checks it)
        drop _mc_rec_new dup 200 + 1 __! dup _mc_run_mark!
    end
    _mc_rec_link
    _mc_leave
end

# The run's blocks checked: the live ones' guards, the freed ones' bytes;
# the errors reported since the program's start.
[*] -> [* | errors:int]
word _mc_run_end
    _mc_enter
    _mc_cur 0 __!
    0 0 _mc_called
    _mc_st 184 + __@
    while dup _mc_run_mark __@ != do
        dup dup 40 + __@ 2 == if "found after the word" _mc_poisoned else "found after the word" _mc_guards end
        224 + __@
    end
    drop
    _mc_leave
    _mc_st 64 + __@
end

# The record of the block the address is in, live or freed, or 0.  (One inside it, not at
# its start, is looked for among the last 4096 made.)
[* | addr:ptr] -> [* | rec:ptr]
word _mc_block
    let a in
        _mc_enter
        a _mc_find dup not if
            drop _mc_st 184 + __@ 0 let r i in
                while r 0 != i 4096 < and do
                    r _mc_run_mark __@ != a r __@ >= and a r __@ r 8 + __@ + < and if r _mc_leave ret end
                    r 224 + __@ r! 1 i+!
                end
            end
            0
        end
        _mc_leave
    end
end

# Whether one of the n cells at p is an address in the block.
[*, rec:ptr, p:ptr | n:int] -> [* | bool]
word _mc_run_held?
    let r p n in
        r __@ r 8 + __@ + r __@
        let hi lo in
            n for i in p i 8 * + __@ dup lo >= swap hi < and if 1 ret end end
        end
        0
    end
end

# The run's live blocks that neither the n cells at p nor a block they lead
# to has an address of: each reported, and how many.
[*, p:ptr | n:int] -> [* | leaks:int]
word _mc_run_leaks
    let p n in
        _mc_enter
        # (bit 2 of the flags: led to)
        begin
            0
            _mc_st 184 + __@
            while dup _mc_run_mark __@ != do
                let r in
                    r 40 + __@ 1 == r 200 + __@ 4 band 0 == and if
                        r p n _mc_run_held?
                        _mc_st 184 + __@
                        while over if 0 else dup _mc_run_mark __@ != end do
                            let q in
                                q 40 + __@ 1 == q 200 + __@ 4 band and if drop r q __@ q 8 + __@ 8 / _mc_run_held? end
                                q 224 + __@
                            end
                        end
                        drop
                        if r 200 + dup __@ 4 bor __! 1 + end
                    end
                    r 224 + __@
                end
            end
            drop
            0 == if break end
        again
        0
        _mc_st 184 + __@
        while dup _mc_run_mark __@ != do
            let r in
                r 40 + __@ 1 == if
                    r 200 + __@ 4 band 0 == if
                        1 +
                        "memcheck: leak: " _mc_s r _mc_what " is not freed, and nothing the word leaves leads to it\n" _mc_s
                        r _mc_aline _mc_flush
                    end
                    r 200 + dup __@ -5 band __!
                end
                r 224 + __@
            end
        end
        drop
        _mc_leave
    end
end

# ---- At exit

# Every block checked (the live ones' guards, the freed ones' bytes), the
# count of the errors reported, if any, and then a status of 0 made 1.
# The program's exits call it (--check-memory's __l2_mc_exit), once.
[* | status:int] -> [* | status:int]
preserve word _mc_at_exit
    _mc_on? not if ret end
    _mc_st 144 + __@ if ret end
    _mc_st 144 + 1 __!
    _mc_enter
    _mc_cur 0 __!
    0 0 _mc_called
    _mc_st 176 + __@
    while dup do
        dup dup 40 + __@ 2 == if
            "found at exit" _mc_poisoned
        else
            dup "found at exit" _mc_guards _mc_c_end
        end
        232 + __@
    end
    drop
    _mc_st 64 + __@
    dup if
        "memcheck: " _mc_s dup _mc_n dup 1 == if " error\n" else " errors\n" end _mc_s _mc_flush
    end
    # (everything given back, the quarantine's blocks and this file's
    # memory: a run under --leak-check reports what it would without it)
    while _mc_st 32 + __@ do _mc_q_pop _mc_give end
    _mc_c_on __@ if 2 _mc_c_on! end
    _mc_unhook
    _mc_st __@ if _mc_st __@ _mc_st 8 + __@ 16 * map_free end
    _mc_st 0 __! _mc_st 8 + 0 __!
    _mc_st 160 + _mc_unslab
    _mc_st 168 + _mc_unslab
    _mc_st 104 + __@ if _mc_st 104 + __@ 65536 8 * map_free end
    _mc_leave
    if dup 0 == if drop 1 end end
end
