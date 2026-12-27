# threadcheck - what --check-threads puts into a program
#
#   l2s app.sl --check-threads -o app && ./app
#
# It finds two mistakes of programs with threads, on standard error, as they
# happen; the program goes on, and ends with 1 in place of a status of 0:
#
#   - a data race: two threads access the same bytes, one of them writes,
#     and nothing makes one wait for the other;
#   - locks: two threads take two mutexes in different orders (each may one
#     day wait for the other for ever, though it went well this time), a
#     thread locks a mutex it holds, or unlocks one it does not hold.
#
# How.  Each thread has a clock, and knows of each other thread how far that
# one had come when it last heard of it (a vector clock).  It hears of it
# through what orders threads: a mutex unlocked and then locked, an atomic
# word, a semaphore, a channel, the start and the end of a thread.  For each
# 8 bytes of memory the last accesses are kept (4 at most: who, when, which
# bytes, read or write, where in the source).  An access that finds one of
# another thread's that it has not heard of is a race with it.  So a race is
# reported even when the two accesses were far apart in this run, and an
# order the program really has is never reported.
#
# The compiler does the rest (selfhost/l2s_threads.sl): in every word of the
# program but this file's and the allocators', a call of a word W for which
# there is a _tcb_W here gets that word before it, with the number of the
# place on top of W's inputs; one for which there is a _tca_W gets that after
# it, the place on top of W's outputs; and one for which there is a _tci_W is
# a call of that instead.  So a word that reads or writes memory, or orders threads,
# is taught here, with no change to it.
#
# Nothing is checked before the first thread starts; only the allocations
# are noted, for the names in the reports.
#
# The memory kept for 8 bytes (64 bytes): four accesses of two cells,
#   0  the bytes (a bit each), 256 a write, 512 atomic, the thread's number
#      from bit 10 (14 bits), its clock from bit 24
#   8  the place (24 bits), the place the program's own code called the
#      stdlib at (24 bits), the set of locks held (16 bits)

import stdlib.sl
import gvars.sl
import hma.sl
import sma.sl
import slab.sl
import threads.sl

const __TIDS 16384
const __HELD 32
const __CELL 49440              # the thread's record, in its block (core.sl's tls)

struct __Thread
    field epoch i64             # its number << 10, its clock << 24
    field tag i64               # the place it called the stdlib at << 24, its locks << 48
    field busy i64              # in this file's code
    field vc ptr                # what it knows of each thread
    field turn i64              # which access is dropped next when 4 are kept
    field inside flag           # in an allocator: what it does to its memory is its own
    field hard ptr              # the same, but not through mutexes (for their order)
    field tid i64
    field clock i64
    field name i64              # 0 the main thread, 1 the first one started, ...
    field start i64             # the place it was started at
    field fn ptr
    field arg i64
    field handle ptr
    field size i64              # of its stacks
    field over flag
    field next __Thread*        # all of them
    field buf ptr               # what a system call running reads to
    field nr i64                # and its number
    field nheld i64
    field held 768              # the locks held: three cells each, the lock, the place, 1 for reading
end

struct __Sync                   # a mutex, an atomic cell, a semaphore, ...
    field addr ptr
    field next __Sync*          # in its bucket
    field vc ptr
    field vcap i64
    field hard ptr
    field hcap i64
    field owner __Thread*       # the thread holding it
    field place i64             # where it took it
    field readers i64
    field cond flag             # a condition variable was signalled with it held
    field thread __Thread*      # (a thread's handle)
    field edges ptr             # the locks taken while this one was held
    field named ptr             # what it was called when it was freed: a string's address
    field named_len i64
end

struct __Edge                   # `to` was taken while `from` was held
    field next __Edge*
    field from __Sync*
    field to __Sync*
    field tid i64
    field name i64
    field clock i64
    field locks i64
    field from_place i64
    field to_place i64
    field from_reads flag
    field to_reads flag
    field hard ptr
    field held_n i64            # its cells
    field start i64
end

struct __Block
    field at ptr
    field size i64
    field place i64
    field name i64              # the thread that allocated it
end

global _tc_on                   # the checks run
global _tc_l1                   # by address >> 24: the memory kept for those 16 MiB
global __lock
global __buckets                # the syncs, by address
global __threads                # the list of threads
global __count                  # the threads made
global __tids                   # the thread numbers used
global __slab                   # room for this file's own data
global __slab_left
global __blocks                 # the blocks allocated
global __blocks_cap
global __blocks_n
global __io                     # what system calls order threads by
global __fence
global __locksets               # by number: a set's locks (a count, then each)
global __locksets_n
global __ls_hash
global __pairs                  # the pairs of places reported
global __pairs_n
global __races                  # the races reported, and the other reports
global __others
global __fine                   # the memory marked by thread_note_races
global __line_n
global __ended
global _tc_from                   # before the first thread: the place the stdlib was called at
sized_global __vfree 256        # free clock arrays by the log of their size
sized_global __line 8192

#__tc_reserve [*] -> [*]
word __tc_reserve
    "alignb 64" ct-output-append-bss
    "__l2_tc_locks: resd 4096" ct-output-append-bss
    "__l2_tc_pages: resb 65536" ct-output-append-bss
end
immediate compile-only
__tc_reserve

# ---- The check of an access

#_tc_acc [*] -> [*]
# (Asm: rdi the address, rcx the bytes, edx 0 or 256 for a write, plus 512
# when atomic, rsi the place.)  Done at once when the thread made this very
# access since its clock last moved.
:asm _tc_acc {
    cmp qword [rel _tc_on_global], 0
    je .done
    mov r8, [gs:8]
    mov r8, [r8 + 49440]
    test r8, r8
    jz .slow
    mov r9, rdi
    shr r9, 24
    cmp r9, 0x800000
    jae .done
    mov eax, edi
    and eax, 7
    lea r11, [rax + rcx]
    cmp r11, 8
    ja .slow
    mov r10, rcx
    mov r11d, 1
    shl r11d, cl
    dec r11d
    mov ecx, eax
    shl r11d, cl
    mov rcx, r10
    or r11, rdx
    or r11, [r8]
    mov rax, [rel _tc_l1_global]
    mov r9, [rax + r9 * 8]
    test r9, r9
    jz .slow
    mov eax, edi
    and eax, 0xfffff8
    lea r9, [r9 + rax * 8]
    cmp r11, [r9]
    je .done
    cmp r11, [r9 + 16]
    je .done
    cmp r11, [r9 + 32]
    je .done
    cmp r11, [r9 + 48]
    je .done
.slow:
    call w__tc_slow
.done:
}
;

#_tc_slow [*] -> [*]
# (Asm, as _tc_acc.)  Each 8 bytes of the access: compared with those kept,
# and kept.
:asm _tc_slow {
    mov r8, [gs:8]
    mov r8, [r8 + 49440]
    test r8, r8
    jnz .have
    push rdi
    push rcx
    push rdx
    push rsi
    call w__tc_adopt
    pop rsi
    pop rdx
    pop rcx
    pop rdi
    mov r8, [gs:8]
    mov r8, [r8 + 49440]
.have:
    cmp qword [r8 + 16], 0
    jne .out
    cmp qword [r8 + 40], 0      ; in an allocator
    jne .out
    mov r11, [gs:8]             ; (in memcheck.sl's code: its own lock)
    cmp qword [r11 + 49424], 0
    jne .out
    mov qword [r8 + 16], 1
    sub rsp, 120
    mov [rsp], rdi              ; the next byte
    add rcx, rdi
    mov [rsp + 8], rcx          ; the end
    mov [rsp + 16], rdx
    mov qword [rsp + 24], 0     ; the races found
    or rsi, [r8 + 8]
    mov [rsp + 96], rsi
.cell:
    mov rdi, [rsp]
    cmp rdi, [rsp + 8]
    jae .finish
    mov [rsp + 104], rdi
    mov rax, rdi
    shr rax, 24
    cmp rax, 0x800000
    jae .finish
    mov rcx, [rel _tc_l1_global]
    mov r9, [rcx + rax * 8]
    test r9, r9
    jnz .kept
    sub r12, 8
    mov [r12], rdi
    call w__tc_chunk
    mov r8, [gs:8]
    mov r8, [r8 + 49440]
    jmp .cell
.kept:
    mov eax, edi
    and eax, 0xfffff8
    lea r9, [r9 + rax * 8]
    mov edx, edi
    and edx, 7                  ; the first byte in the cell
    mov rax, rdi
    and rax, -8
    add rax, 8
    mov rcx, [rsp + 8]
    cmp rax, rcx
    cmova rax, rcx
    mov [rsp], rax
    sub rax, rdi
    mov ecx, eax
    mov r10d, 1
    shl r10d, cl
    dec r10d
    mov ecx, edx
    shl r10d, cl
    or r10, [rsp + 16]
    or r10, [r8]
    cmp r10, [r9]
    je .cell
    cmp r10, [r9 + 16]
    je .cell
    cmp r10, [r9 + 32]
    je .cell
    cmp r10, [r9 + 48]
    je .cell
    mov rdi, r9                 ; (a lock for each of 4096 groups of cells)
    shr rdi, 6
    and edi, 4095
    lea rcx, [rel __l2_tc_locks]
    lea rdi, [rcx + rdi * 4]
.take:
    mov eax, 1
    xchg [rdi], eax
    test eax, eax
    jz .taken
    mov ecx, 200
.spin:
    pause
    cmp dword [rdi], 0
    je .take
    dec ecx
    jnz .spin
    mov eax, 24                 ; sched_yield
    syscall
    jmp .take
.taken:
    mov r11, [rsp + 96]
    xor r15d, r15d              ; where it goes
    mov rbx, [r8 + 24]
    mov rsi, r9
    mov edx, 4
.slot:
    mov rax, [rsi]
    test rax, rax
    jnz .used
    test r15, r15
    cmovz r15, rsi
    jmp .next
.used:
    mov rcx, rax
    xor rcx, r10
    test ecx, 0xfffc00
    jz .ordered                 ; its own
    mov ecx, eax
    shr ecx, 10
    and ecx, 0x3fff
    mov r14, rax
    shr r14, 24
    cmp [rbx + rcx * 8], r14
    jae .ordered
    mov rcx, rax
    and rcx, r10
    test cl, cl
    jz .next                    ; other bytes
    test ecx, 0x200
    jnz .next                   ; both atomic
    mov rcx, rax
    or rcx, r10
    test ecx, 0x100
    jz .next                    ; both read
    mov rcx, [rsp + 24]
    inc qword [rsp + 24]
    shl ecx, 4
    mov [rsp + rcx + 32], rax
    mov rax, [rsi + 8]
    mov [rsp + rcx + 40], rax
    jmp .next
.ordered:
    ; dropped when whatever would race with it later races with this one
    mov ecx, r10d
    not ecx
    and ecx, eax
    test cl, cl
    jnz .next
    test ecx, 0x100
    jnz .next
    not eax
    and eax, r10d
    test eax, 0x200
    jnz .next
    mov qword [rsi], 0
    test r15, r15
    cmovz r15, rsi
.next:
    add rsi, 16
    dec edx
    jnz .slot
    test r15, r15
    jnz .store
    mov rax, [r8 + 32]
    inc qword [r8 + 32]
    and eax, 3
    shl eax, 4
    lea r15, [r9 + rax]
.store:
    mov [r15 + 8], r11
    mov [r15], r10
    mov dword [rdi], 0
    cmp qword [rsp + 24], 0
    je .cell
    mov [rsp + 112], r10
.race:
    mov rcx, [rsp + 24]
    dec rcx
    mov [rsp + 24], rcx
    shl ecx, 4
    sub r12, 40
    mov rax, [rsp + 104]
    mov [r12 + 32], rax
    mov rax, [rsp + 112]
    mov [r12 + 24], rax
    mov rax, [rsp + 96]
    mov [r12 + 16], rax
    mov rax, [rsp + rcx + 32]
    mov [r12 + 8], rax
    mov rax, [rsp + rcx + 40]
    mov [r12], rax
    call w__tc_race
    cmp qword [rsp + 24], 0
    jne .race
    mov r8, [gs:8]
    mov r8, [r8 + 49440]
    jmp .cell
.finish:
    mov qword [r8 + 16], 0
    add rsp, 120
.out:
}
;

#_tc_range [*, addr:ptr, n:int, kind | place] -> [*]
# n bytes at addr read (kind 0) or written (256).
:asm _tc_range {
    mov rsi, [r12]
    mov rdx, [r12 + 8]
    mov rcx, [r12 + 16]
    mov rdi, [r12 + 24]
    add r12, 32
    cmp qword [rel _tc_on_global], 0
    je .done
    test rcx, rcx
    jle .done
    call w__tc_slow
.done:
}
;

# ---- This file's own memory

#__map [* | size:int] -> [* | addr:ptr]
# Memory of the system's, taken when it is touched (MAP_NORESERVE).
word __map
    0 swap 3 16418 -1 0 mmap
    dup 0 < if drop "threadcheck: no memory left for its data\n" ewrite_buf 1 exit_process 0 end
end

#__mem [* | size:int] -> [* | addr:ptr]
# size bytes, zeroed, kept to the program's end.
word __mem
    7 + -8 band
    let n in
        n 65536 > if n __map ret end
        n __slab_left @ > if 1048576 __map __slab! 1048576 __slab_left! end
        __slab @ n __slab+! 0 n - __slab_left+!
    end
end

#_tc_chunk [* | addr:ptr] -> [*]
# Memory for the accesses to the 16 MiB addr is in.
word _tc_chunk
    __lock _tls_lock
    24 shr 8 * _tc_l1 @ +
    dup @ 0 == if 134217728 __map ! else drop end
    __lock _tls_unlock
end

#__log2 [* | n:int] -> [* | k:int]
# The least k with 2^k >= n.
word __log2 0 while over 1 2 pick shl > do 1 + end nip end

#__clocks [* | n:int] -> [* | at:ptr]
# An array of 2^k cells of 0, n of them or more.
word __clocks
    __log2 dup 8 * __vfree +
    let k f in
        f @ if
            f @ dup @ f swap !
            dup 8 k shl 0 memset_bytes
        else
            8 k shl __mem
        end
    end
end

#__clocks_free [*, at:ptr | n:int] -> [*]
word __clocks_free
    over 0 == if 2drop ret end
    __log2 8 * __vfree +
    let at f in at f @ ! f at ! end
end

#__join [*, to:ptr, from:ptr | n:int] -> [*]
# Each of the n cells the larger one.
:asm __join [*, to:ptr:rdi, from:ptr:rsi | n:int:rcx] -> [*] {
    jmp .check
.loop:
    mov rax, [rsi + rcx * 8]
    cmp rax, [rdi + rcx * 8]
    jbe .check
    mov [rdi + rcx * 8], rax
.check:
    dec rcx
    jns .loop
}
;

# ---- Threads and their clocks

#__thread [*] -> [* | t:ptr]
word __thread tls __CELL + @ end

#__stamp [* | t:__Thread] -> [*]
# Its clock where the checks read it.
word __stamp
    let t:__Thread in
        t.clock@ 24 shl t.tid@ 10 shl bor t.epoch!
        t.vc@ t.tid@ t.clock@ cell!
        t.hard@ t.tid@ t.clock@ cell!
    end
end

#__tick [* | t:__Thread] -> [*]
# What it does from here on is not known to those it told so far.
word __tick
    let t:__Thread in t.clock@ 1 + t.clock! t __stamp end
end

#__thread_new [* | by:__Thread] -> [* | t:__Thread]
# A thread's record, knowing what `by` knows (0: nothing).
word __thread_new
    0 0
    let by:__Thread t:__Thread tid in
        # the number of a thread that ended, when `by` has heard of its end
        by if
            __threads @
            let o:__Thread in
                while o do
                    o.over@ if by.vc@ o.tid@ cell@ o.clock@ >= __tids @ __TIDS 1 - >= or else 0 end
                    if o t! 0 o! else o.next@ o! end
                end
            end
        end
        t if
            # (its record too: only the end of it was of use)
            t.vc@ __tids @ 8 * 0 memset_bytes
            t.hard@ __tids @ 8 * 0 memset_bytes
            0 t.over! 0 t.nheld! 0 t.tag! 0 t.busy! 0 t.inside!
        else
            __tids @ __TIDS >= if "threadcheck: more than 16384 threads at once\n" ewrite_buf 1 exit_process end
            __Thread.size __mem t!
            __TIDS 8 * __map t.vc!
            __TIDS 8 * __map t.hard!
            __tids @ t.tid! 1 __tids+!
            __threads @ t.next! t __threads!
        end
        by if
            t.vc@ by.vc@ __tids @ __join
            t.hard@ by.hard@ __tids @ __join
        end
        t.clock@ 1 + t.clock!
        t __stamp
        __count @ t.name! 1 __count+!
        t __renamed
        t
    end
end

# Who a thread number was, by clock (numbers are used again).
global __names
struct __Name
    field next __Name*
    field tid i64
    field clock i64
    field name i64
    field start i64
end

#__renamed [* | t:__Thread] -> [*]
word __renamed
    let t:__Thread in
        __Name.size __mem
        let n:__Name in
            __names @ n.next! t.tid@ n.tid! t.clock@ n.clock! t.name@ n.name! t.start@ n.start!
            n __names!
        end
    end
end

#__name_of [* | key] -> [* | n:__Name]
# The thread of a kept access.
word __name_of
    dup 10 shr __TIDS 1 - band swap 24 shr
    __names @
    let tid clock n:__Name in
        while n if n.tid@ tid != n.clock@ clock > or else 0 end do n.next@ n! end
        n
    end
end

#_tc_adopt [*] -> [*]
# A record for the running thread, one this file did not see start: all
# that the others did so far was before it.
word _tc_adopt
    __lock _tls_lock
    0 __thread_new
    let t:__Thread in
        __threads @
        let o:__Thread in
            while o do
                t o != if
                    t.vc@ o.tid@ o.clock@ cell!
                    t.hard@ o.tid@ o.clock@ cell!
                    o.over@ not if 1 o.busy! o __tick 0 o.busy! end
                end
                o.next@ o!
            end
        end
        tls __CELL + t !
    end
    __lock _tls_unlock
end

#__start [*] -> [*]
# The first thread is about to start: the main thread's record, and memory
# for the table of what is kept.
word __start
    _tc_l1 @ if ret end
    67108864 __map _tc_l1!
    __bucket_room
    0 __thread_new
    # (called by the program's own code at: noted before there was a record)
    dup _tc_from @ 24 shl __Thread.tag!
    tls __CELL + swap !
end

#__in [*] -> [* | t:ptr]
# The running thread's record, the lock taken; 0 (and no lock) in a signal
# handler that came in the middle of this.
word __in
    __thread dup 0 == if drop _tc_on @ if _tc_adopt else __start end __thread end
    dup __Thread.busy@ if drop 0 ret end
    dup 1 __Thread.busy!
    __lock _tls_lock
end

#__out [* | t:ptr] -> [*]
word __out __lock _tls_unlock 0 __Thread.busy! end

# ---- What orders threads

#__bucket_room [*] -> [*]
word __bucket_room __buckets @ 0 == if 524288 __map __buckets! end end

#__bucket [* | addr:ptr] -> [* | cell:ptr]
word __bucket 2 shr 0x9E3779B97F4A7C15 * 48 shr 8 * __buckets @ + end wrapping

#__page_mark [* | addr:ptr] -> [* | cell:ptr]
# Not 0 for a page with a sync.
:asm __page_mark [* | addr:ptr:rax] -> [* | cell:ptr:rax] {
    shr rax, 12
    and eax, 65535
    lea rcx, [rel __l2_tc_pages]
    add rax, rcx
}
;

#__sync_find [* | addr:ptr] -> [* | s:__Sync]
# What is kept for the mutex, atomic cell, ... at addr, or 0.
word __sync_find
    dup __bucket @
    let a s:__Sync in
        while s if s.addr@ a != else 0 end do s.next@ s! end
        s
    end
end

#__sync [* | addr:ptr] -> [* | s:__Sync]
# The same, made when there is none.
word __sync
    dup __sync_find dup if nip ret end drop
    dup __bucket
    let a b in
        __Sync.size __mem
        let s:__Sync in
            a s.addr! b @ s.next! b s !
            a __page_mark 1 u8!
            s
        end
    end
end

#__tell [*, t:__Thread | s:__Sync] -> [*]
# What t knows goes to s (a mutex's: not for the order of locks).
word __tell_mutex
    let t:__Thread s:__Sync in
        s.vcap@ __tids @ < if
            __tids @ 8 max __clocks
            let n in
                s.vc@ if n s.vc@ s.vcap@ __join s.vc@ s.vcap@ __clocks_free end
                n s.vc! 1 __tids @ 8 max __log2 shl s.vcap!
            end
        end
        s.vc@ t.vc@ __tids @ __join
    end
end
word __tell
    2dup __tell_mutex
    let t:__Thread s:__Sync in
        s.hcap@ __tids @ < if
            __tids @ 8 max __clocks
            let n in
                s.hard@ if n s.hard@ s.hcap@ __join s.hard@ s.hcap@ __clocks_free end
                n s.hard! 1 __tids @ 8 max __log2 shl s.hcap!
            end
        end
        s.hard@ t.hard@ __tids @ __join
    end
end

#__hear [*, t:__Thread | s:__Sync] -> [*]
# t learns what was told to s (0: nothing).
word __hear
    let t:__Thread s:__Sync in
        s 0 == if ret end
        s.vc@ if t.vc@ s.vc@ s.vcap@ __tids @ min __join end
        s.hard@ if t.hard@ s.hard@ s.hcap@ __tids @ min __join end
    end
end

#_tc_tell [* | addr:ptr] -> [*]
# What this thread did is before what those do that _tc_hear addr later.
word _tc_tell
    __in
    let a t in
        t if t a __sync __tell t __tick t __out end
    end
end

#_tc_hear [* | addr:ptr] -> [*]
word _tc_hear
    __in
    let a t in
        t if t a __sync_find __hear t __out end
    end
end

# ---- The blocks allocated, for the names in the reports

#__slot [* | addr:ptr] -> [* | b:__Block]
# Its slot in the table, or the free one it goes to.
word __slot
    dup 3 shr 0x9E3779B97F4A7C15 * 20 shr
    let a i in
        while 1 do
            __blocks @ i __blocks_cap @ 1 - band __Block.size * +
            dup @ dup 0 == swap a == or if ret end drop
            i 1 + i!
        end
        0
    end
end wrapping

#__block_put [*, addr:ptr, size:int, place | name:int] -> [*]
word __block_put
    let a n p by in
        a __slot
        let b:__Block in
            b.at@ 0 == if 1 __blocks_n+! end
            a b.at! n b.size! p b.place! by b.name!
        end
    end
end

#__blocks_grow [*] -> [*]
# (Those freed, of size -1, left out.)
word __blocks_grow
    __blocks @ __blocks_cap @ 0
    let old cap live in
        cap for i in old i __Block.size * + __Block.size@ 0 >= if live 1 + live! end end
        live 4 * 4096 max __log2 1 swap shl
        let c in
            c __Block.size * __map __blocks! c __blocks_cap! 0 __blocks_n!
        end
        cap for i in
            old i __Block.size * +
            let b:__Block in
                b.at@ 0 != b.size@ 0 >= and if b.at@ b.size@ b.place@ b.name@ __block_put end
            end
        end
        old if old cap __Block.size * munmap drop end
    end
end

#__block_find [* | addr:ptr] -> [* | b:__Block]
# The block at addr, or 0.
word __block_find
    __blocks @ 0 == if drop 0 ret end
    __slot dup __Block.at@ over __Block.size@ 0 >= and 0 == if drop 0 end
end

#__tag [* | place] -> [* | place']
# The place with where the program's own code called the stdlib.
word __tag _tc_on @ if __thread dup if __Thread.tag@ bor else drop end else _tc_from @ 24 shl bor end end

#_tcb_from [* | place] -> [*]
# (The compiler writes it before a call of a stdlib word in the program's
# own code.)
:asm _tcb_from [* | place:rax] -> [*] {
    cmp qword [rel _tc_on_global], 0
    jne .on
    mov [rel _tc_from_global], rax
    jmp .done
.on:
    mov rcx, [gs:8]
    mov rcx, [rcx + 49440]
    test rcx, rcx
    jz .done
    mov [rcx + 11], al          ; bytes 3 to 5 of its tag
    mov [rcx + 12], ah
    shr eax, 16
    mov [rcx + 13], al
.done:
}
;

#__given [*, addr:ptr, size:int | place] -> [*]
# A block allocated: noted, and what was kept of its memory forgotten.
word __given
    __tag
    let a n p in
        __lock _tls_lock
        __blocks_n @ 4 * __blocks_cap @ 3 * >= if __blocks_grow end
        a n p _tc_on @ if __thread dup if __Thread.name@ end else 0 end __block_put
        a n __forget
        __lock _tls_unlock
    end
end

#__taken [*, addr:ptr | place] -> [*]
# A block is freed: as a write of all of it (what another thread does there
# at the same time is a race), and forgotten.
word __taken
    let a p in
        __lock _tls_lock
        a __block_find dup if __Block.size@ end
        let n in
            __lock _tls_unlock
            n 0 == if ret end
            _tc_on @ if a n 65536 min 256 p _tc_range end
            __lock _tls_lock
            a n __forget
            # (another thread may have moved the table since)
            a __block_find dup if -1 __Block.size! else drop end
            __lock _tls_unlock
        end
    end
end

#__forget [*, addr:ptr | n:int] -> [*]
# Nothing kept of these bytes any more (under the lock).
word __forget
    _tc_l1 @ 0 == if 2drop ret end
    over + 7 + -8 band swap -8 band swap
    let a e in
        a e __forget_syncs a e __forget_fine
        while a e < do
            a -16777216 band 16777216 + e min
            _tc_l1 @ a 24 shr cell@
            let m c in
                c if
                    c a as int 16777215 band 8 * + m a - 8 *
                    let s n in
                        n 65536 < if s n 0 memset_bytes else
                            s 4095 + -4096 band s n + -4096 band
                            let p q in
                                s p s - 0 memset_bytes
                                q s n + q - 0 memset_bytes
                                p q p - 4 syscall.madvise drop
                            end
                        end
                    end
                end
                m a!
            end
        end
    end
end

#__forget_syncs [*, addr:ptr | end:ptr] -> [*]
# The mutexes, atomic cells, ... there are gone.
word __forget_syncs
    let a e in
        e a - 16777216 > if
            65536 for i in __buckets @ i 8 * + a e __unlink end
            ret
        end
        a -4096 band
        let p in
            while p e < do
                p __page_mark u8@ if
                    p a max p 4096 + e min
                    let x y in
                        while x y < do
                            x __bucket dup @ if x x 8 + __unlink else drop end
                            x 4 + __bucket dup @ if x 4 + x 8 + __unlink else drop end
                            x 8 + x!
                        end
                    end
                end
                p 4096 + p!
            end
        end
    end
end

#__unlink [*, bucket:ptr, addr:ptr | end:ptr] -> [*]
# Those of the bucket at [addr, end) taken out of it.
word __unlink
    let l a e in
        while l @ do
            l @
            let s:__Sync in
                s.addr@ dup a u>= swap e u< and if
                    # (a lock of a report still to come is said by its name)
                    s.edges@ s.owner@ or if s __name_keep end
                    s.vc@ s.vcap@ __clocks_free s.hard@ s.hcap@ __clocks_free
                    0 s.vc! 0 s.vcap! 0 s.hard! 0 s.hcap! 0 s.owner!
                    l s.next@ !
                else
                    s.next.addr l!
                end
            end
        end
    end
end

# ---- Locks held, and their order

#__held [*, t:__Thread | i:int] -> [* | cell:ptr]
word __held 24 * swap __Thread.held.addr + end

#__lock_set [* | t:__Thread] -> [*]
# The number of the set of locks t holds, in its tag (65535: more sets than
# there are numbers for).
word __lock_set
    0 0
    let t:__Thread h id in
        t.nheld@ if
            __ls_hash @ 0 == if 524288 __map __ls_hash! 524288 __map __locksets! 1 __locksets_n! end
            t.nheld@ for i in h 31 * t i __held @ 4 shr + h! end
            h 0x9E3779B97F4A7C15 * 48 shr 8 * __ls_hash @ +
            let b in
                b @
                let r in
                    while r if t r __same_set? not else 0 end do r @ r! end
                    r 0 == if
                        __locksets_n @ 65535 >= if 65535 id! else
                            t.nheld@ 3 + 8 * __mem r!
                            r b @ ! b r !
                            r 8 + __locksets_n @ ! r 16 + t.nheld@ !
                            t.nheld@ for i in r 24 + i t i __held @ cell! end
                            __locksets @ __locksets_n @ r cell! 1 __locksets_n+!
                        end
                    end
                    r if r 8 + @ id! end
                end
            end
        end
        t.tag@ 0xffffffffffff band id 48 shl bor t.tag!
    end
end wrapping

#__same_set? [*, t:__Thread | r:ptr] -> [* | flag:flag]
word __same_set?
    let t:__Thread r in
        r 16 + @ t.nheld@ != if 0 ret end
        t.nheld@ for i in r 24 + i cell@ t i __held @ != if 0 ret end end
        1
    end
end

#__hold [*, t:__Thread, s:__Sync, place | reads:flag] -> [*]
# t has the lock.
word __hold
    let t:__Thread s:__Sync p r in
        r if s.readers@ 1 + s.readers! else t s.owner! p s.place! end
        t.nheld@ __HELD < if
            t t.nheld@ __held let h in h s ! h 8 + p ! h 16 + r ! end
            t.nheld@ 1 + t.nheld!
            t __lock_set
        end
    end
end

#__unhold [*, t:__Thread | s:__Sync] -> [* | held:flag]
# t gives it back.
word __unhold
    let t:__Thread s:__Sync in
        t.nheld@
        let i in
            while i 0 > do
                i 1 - i!
                t i __held @ s == if
                    t i __held t i 1 + __held t.nheld@ i - 1 - 24 * memmove
                    t.nheld@ 1 - t.nheld!
                    t __lock_set
                    1 ret
                end
            end
        end
        0
    end
end

#__order [*, t:__Thread, s:__Sync, place | reads:flag] -> [*]
# t is about to take the lock: after each that it holds.
word __order
    let t:__Thread s:__Sync p r in
        t.nheld@ for i in
            t i __held
            let h in h @ s != if t h s p r __edge end end
        end
    end
end

#__edge [*, t:__Thread, held:ptr, s:__Sync, place | reads:flag] -> [*]
# The lock of a held entry, then s: kept once for a thread and set of locks,
# and looked at: do others close a circle with it?
word __edge
    let t:__Thread h s:__Sync p r in
        h @
        let f:__Sync in
            f.edges@
            let e:__Edge in
                while e if
                    e.to@ s != e.name@ t.name@ != or e.locks@ t.tag@ 48 shr != or e.to_reads@ r != or
                else 0 end do e.next@ e! end
                e 0 == if
                    __Edge.size __mem e!
                    f.edges@ e.next! e f.edges!
                    f e.from! s e.to! t.name@ e.name! t.tid@ e.tid! t.start@ e.start!
                    t.tag@ 48 shr e.locks! h 16 + @ e.from_reads! r e.to_reads!
                elif e.clock@ t.clock@ == if ret end
                t.clock@ e.clock! h 8 + @ e.from_place! p e.to_place!
                # (what the thread knew then: whether two of these can be at once)
                e.hard@ if e.hard@ e.held_n@ __clocks_free end
                __tids @ e.held_n! __tids @ __clocks dup e.hard! t.hard@ __tids @ __join
                __path 8 + e ! __path 1 !
                0 __steps! s f 1 __circle drop
            end
        end
    end
end

sized_global __path 80          # the edges of a circle looked for (a count, then each)
global __steps

#__circle [*, at:__Sync, goal:__Sync | n:int] -> [* | found:flag]
# A way from the lock at to the lock goal by other threads' edges, each of
# which can be there at the same time as those before it (n of them).
word __circle
    let at:__Sync goal n in
        __steps @ 5000 > n 7 >= or if 0 ret end
        at.edges@
        let e:__Edge in
            while e do
                1 __steps+!
                e n __fits? if
                    __path n 1 + 8 * + e !
                    e.to@ goal == if
                        # (the first and the last too: both read, no wait)
                        __path 8 + @ __Edge.from_reads@ e.to_reads@ and not if n 1 + __circle_said 1 ret end
                    elif e.to@ goal n 1 + __circle if 1 ret end
                end
                e.next@ e!
            end
        end
        0
    end
end

#__fits? [*, e:__Edge | n:int] -> [* | flag:flag]
# The edge can close a circle with the n of the path: another thread's than
# each, no lock held around both, neither before the other, and the lock
# they meet at not taken for reading by both.
word __fits?
    let e:__Edge n in
        __path n 8 * + @ let l:__Edge in l.to_reads@ e.from_reads@ and if 0 ret end end
        n for i in
            __path i 1 + 8 * + @
            let o:__Edge in
                o.name@ e.name@ == if 0 ret end
                o.locks@ e.locks@ __sets_meet? if 0 ret end
                e.held_n@ o.tid@ > if e.hard@ o.tid@ cell@ o.clock@ >= if 0 ret end end
                o.held_n@ e.tid@ > if o.hard@ e.tid@ cell@ e.clock@ >= if 0 ret end end
            end
        end
        1
    end
end

#__sets_meet? [*, a:int | b:int] -> [* | flag:flag]
# A lock is in both sets (or one is not known).
word __sets_meet?
    let a b in
        a 65535 == b 65535 == or if 1 ret end
        a 0 == b 0 == or if 0 ret end
        __locksets @ a cell@ 16 + __locksets @ b cell@ 16 +
        let x y in
            x @ for i in
                y @ for k in x i 1 + cell@ y k 1 + cell@ == if 1 ret end end
            end
        end
        0
    end
end

# ---- What the compiler wrote: the places, the names, the globals

#__sites [*] -> [* | p:ptr]
# A count, then for each place two cells: the line, the file's number from
# bit 20 and the word's from bit 40; the number of the word called there.
:asm __sites [*] -> [* | p:ptr:rax] { lea rax, [rel __l2_tc_sites] }
;

#__texts [*] -> [* | p:ptr]
# By number: a name's address, and its length (plus 2^32 for the path of a
# file of the stdlib).
:asm __texts [*] -> [* | p:ptr:rax] { lea rax, [rel __l2_tc_texts] }
;

#__globals [*] -> [* | p:ptr]
# A count, then for each global its address, its size and its name's number.
:asm __globals [*] -> [* | p:ptr:rax] { lea rax, [rel __l2_tc_globals] }
;

#__text [* | k:int] -> [*, addr:ptr | n:int]
word __text 16 * __texts + dup @ swap 8 + @ 0xffffffff band end

#__site [* | place] -> [*, a | b]
# A place's two cells.
word __site 0xffffff band 16 * __sites + 8 + dup @ swap 8 + @ end

#__stdlib? [* | place] -> [* | flag:flag]
# The place is in a file of the stdlib.
word __stdlib? __site drop 20 shr 0xfffff band 16 * __texts + 8 + @ 32 shr end

# ---- The reports

#__s [*, addr:ptr | n:int] -> [*]
word __s
    let a n in
        __line_n @ n + 8000 > if ret end
        __line __line_n @ + a n memcpy 2drop
        n __line_n+!
    end
end

#__n [* | n:int] -> [*]
word __n
    dup 9 > if dup 10 / __n end
    10 % '0' + __line __line_n @ + swap u8! 1 __line_n+!
end

#__hex [* | n:int] -> [*]
word __hex
    dup 15 > if dup 4 shr __hex end
    15 band dup 10 < if '0' else 87 end + __line __line_n @ + swap u8! 1 __line_n+!
end

#__flush [*] -> [*]
word __flush __line __line_n @ ewrite_buf 0 __line_n! end

#__say_at [* | place] -> [*]
# "in WORD (FILE:LINE)".
word __say_at
    __site drop
    let a in
        "in " __s a 40 shr __text __s
        # (line 0: the word was called by what has its address)
        a 0xfffff band 0 == if " (called through its address)" __s ret end
        " (" __s a 20 shr 0xfffff band __text __s ":" __s a 0xfffff band __n ")" __s
    end
end

#__say_place [* | place] -> [*]
# The same; for a place in the stdlib with the program's own that called it.
word __say_place
    dup 0xffffff band 0 == if drop "at a place not known" __s ret end
    dup __stdlib? over 24 shr 0xffffff band 0 != and if
        dup 24 shr __say_at ", through " __s __site drop 40 shr __text __s
    else __say_at end
end

#__say_thread [*, name:int | start] -> [*]
word __say_thread
    over 0 == if 2drop "the main thread" __s ret end
    let n p in
        "thread " __s n __n
        p if " (started " __s p dup __stdlib? if 24 shr end __say_place ")" __s end
    end
end

#__global_of [* | addr:ptr] -> [*, g:ptr | flag:flag]
# The record of the global addr is in.
word __global_of
    __globals
    let a t in
        t @ for i in
            t 8 + i 24 * +
            let g in a g @ - dup 0 >= swap g 8 + @ < and if g 1 ret end end
        end
        0 0
    end
end

#__say_bytes [*, off:int, n:int | size:int] -> [*]
# ", byte K" or ", bytes K to L", when they are not all of it.
word __say_bytes
    let o n z in
        o 0 == n z == and if ret end
        n 1 == if ", byte " __s o __n ret end
        ", bytes " __s o __n " to " __s o n + 1 - __n
    end
end

#__block_of [* | addr:ptr] -> [* | b:__Block]
# The block addr is in (or was, last), the smallest, or 0.
word __block_of
    0 as __Block
    let a best:__Block in
        __blocks_cap @ for i in
            __blocks @ i __Block.size * +
            let b:__Block in
                b.at@ 0 != b.size@ 0 > and if
                    a b.at@ - dup 0 >= swap b.size@ < and if
                        best if b.size@ best.size@ < else 1 end if b best! end
                    end
                end
            end
        end
        best
    end
end

#__say_what [*, addr:ptr | n:int] -> [*]
# What the memory is: a global, a thread's stacks, a block.
word __say_what
    let a n in
        __threads @
        let t:__Thread in
            while t do
                t.handle@ if a t.handle@ - dup 0 >= swap t.size@ < and else 0 end if
                    "a local or a stack cell of " __s t.name@ 0 __say_thread ret
                end
                t.next@ t!
            end
        end
        a stack_bounds __within? a __main_stack? or if "a local or a stack cell of the main thread" __s ret end
        a __block_of
        let b:__Block in
            b if
                "a block of " __s b.size@ __n " bytes" __s
                a b.at@ - n b.size@ __say_bytes
                ", allocated " __s b.place@ __say_place
                ret
            end
        end
        a __global_of if
            let g in
                "the global '" __s g 16 + @ __text __s "'" __s
                a g @ - n g 8 + @ __say_bytes
            end
            ret
        end drop
        "the memory at 0x" __s a as int __hex
    end
end

#__within? [*, x, low | high] -> [* | flag:flag]
word __within? let x lo hi in x lo >= x hi < and end end

#__main_stack? [* | addr:ptr] -> [* | flag:flag]
:asm __main_stack? [* | addr:ptr:rax] -> [* | flag:flag:rcx] {
    xor ecx, ecx
    lea rdx, [rel rstack]
    cmp rax, rdx
    jb .done
    lea rdx, [rel rstack_top]
    cmp rax, rdx
    setb cl
.done:
}
;

#__say_lock [* | s:__Sync] -> [*]
word __say_lock
    let s:__Sync in
        s.named@ if s.named@ as ptr s.named_len@ __s ret end
        s.addr@ __global_of if
            let g in
                s.addr@ g @ == if "the lock '" __s g 16 + @ __text __s "'" __s ret end
            end
        else drop end
        s.addr@ __block_of
        let b:__Block in
            b if
                "the lock" __s s.addr@ b.at@ - dup if " at byte " __s __n " of the block" __s else drop end
                " allocated " __s b.place@ __say_place ret
            end
        end
        "the lock in " __s s.addr@ 4 __say_what
    end
end

#__name_keep [* | s:__Sync] -> [*]
# What the lock is said to be, kept: its memory is about to be another's.
word __name_keep
    let s:__Sync in
        s.named@ if ret end
        __line_n @
        let n in
            s __say_lock
            __line_n @ n -
            let len in
                len 0 > if
                    len __mem dup __line n + len memcpy 2drop s.named! len s.named_len!
                end
            end
            n __line_n!
        end
    end
end

#__say_locks [* | place] -> [*]
# ", holding ...": the set of locks of a kept access.
word __say_locks
    48 shr 65535 band
    let id in
        id 65535 == if ret end
        id 0 == if ", holding no lock" __s ret end
        ", holding " __s
        __locksets @ id cell@
        let r in
            r 16 + @ for i in
                i if " and " __s end
                r 24 + i cell@ __say_lock
            end
        end
    end
end

#__pair_new? [*, p:int | q:int] -> [* | flag:flag]
# The first report of these two places (none after the 200th).
word __pair_new?
    # (a line and its word: a line that reads and writes is one place)
    __site drop swap __site drop
    2dup min 0x9E3779B97F4A7C15 * -rot max bxor 1 bor
    let k in
        __pairs @ 0 == if 65536 __map __pairs! end
        __pairs_n @ 200 >= if 0 ret end
        k 0x9E3779B97F4A7C15 * 51 shr
        let i in
            while __pairs @ i cell@ dup do k == if 0 ret end i 1 + 8191 band i! end drop
            __pairs @ i k cell! 1 __pairs_n+!
            1
        end
    end
end wrapping

#__freeing? [* | place] -> [* | flag:flag]
# The access was the block's free.
word __freeing?
    __site nip __text
    match
        ["hfree" | "sfree" | "munmap" | "hrealloc" | "try_hrealloc" | "srealloc" | "_mremap" | "slab_free"] => 1
        [_] => 0
    end
end

#__say_access [*, key | place] -> [*]
# A line: who, what, where, under which locks.
word __say_access
    let k p in
        "  " __s
        k __name_of let n:__Name in n if n.name@ n.start@ __say_thread else "a thread" __s end end
        p __freeing? if " freed it " elif k 256 band if k 512 band if " changed it (atomic) " else " wrote it " end else k 512 band if " read it (atomic) " else " read it " end end __s
        p __say_place p __say_locks "\n" __s
    end
end

#_tc_race [*, cell:ptr, key, place, okey | oplace] -> [*]
# The access of this thread (key, place) and the one kept (okey, oplace)
# race.  (_tc_slow calls it; the bytes both touch are named.)
word _tc_race
    let a k p ok op in
        __lock _tls_lock
        -8 a band a!
        k ok band 255 band 0
        let m f in
            while m 1 band 0 == do m 1 shr m! f 1 + f! end
            0 while m do m 1 band + m 1 shr m! end
            let n in
                a f + n __fine_at? not if p op __pair_new? if
                    1 __races+!
                    "threadcheck: data race on " __s a f + n __say_what "\n" __s
                    ok op __say_access
                    k p __say_access
                    "  (nothing makes one of them wait for the other)\n" __s
                    __flush
                end end
            end
        end
        __lock _tls_unlock
    end
end

#__circle_said [* | n:int] -> [*]
# The circle of the path's n edges reported.
word __circle_said
    let n in
        __path 8 + @ __Edge.to_place@ __path 16 + @ __Edge.to_place@ __pair_new? not if ret end
        1 __others+!
        "threadcheck: locks taken in different orders: " __s n __n " threads can each wait for the next for ever\n" __s
        n for i in
            __path n i - 8 * + @
            let e:__Edge in
                "  " __s e.name@ e.start@ __say_thread
                " took " __s e.from@ __say_lock " " __s e.from_place@ __say_place
                ",\n    then " __s e.to@ __say_lock " " __s e.to_place@ __say_place "\n" __s
            end
        end
        __flush
    end
end

#__lock_error [*, s:__Sync, place, text:ptr | n:int] -> [*]
# "threadcheck: TEXT: the lock", with the thread running and the lock's holder.
word __lock_error
    let s:__Sync p ta tn in
        p s.place@ __pair_new? not if ret end
        1 __others+!
        "threadcheck: " __s ta tn __s ": " __s s __say_lock "\n  " __s
        __thread let t:__Thread in t.name@ t.start@ __say_thread end
        " " __s p __say_place "\n" __s
        s.owner@
        let o:__Thread in
            o if "  held by " __s o.name@ o.start@ __say_thread ", which took it " __s s.place@ __say_place "\n" __s end
        end
        __flush
    end
end

#_tc_at_exit [* | status:int] -> [* | status':int]
# The program's exits call it: how much was reported, and then a status of
# 0 made 1.
preserve word _tc_at_exit
    __races @ __others @ + 0 == __ended @ or if ret end
    1 __ended!
    __lock _tls_lock
    "threadcheck: " __s
    __races @ dup if dup __n 1 == if " data race" else " data races" end __s else drop end
    __others @ dup if __races @ if ", " __s end dup __n 1 == if " mistake with locks" else " mistakes with locks" end __s else drop end
    "\n" __s __flush
    __lock _tls_unlock
    dup 0 == if drop 1 end
end

# ---- Races on purpose

struct __Fine
    field next __Fine*
    field at ptr
    field end_ ptr
end

#__fine_at? [*, addr:ptr | n:int] -> [* | flag:flag]
word __fine_at?
    __fine @
    let a n f:__Fine in
        while f do
            a f.end_@ u< a n + f.at@ u> and if 1 ret end
            f.next@ f!
        end
        0
    end
end

#__forget_fine [*, addr:ptr | end:ptr] -> [*]
word __forget_fine
    __fine
    let a e l in
        while l @ do
            l @
            let f:__Fine in
                f.at@ e u< f.end_@ a u> and if l f.next@ ! else f.next.addr l! end
            end
        end
    end
end

# ---- The words that read and write memory

#_tcb_@ [*, addr:ptr | place] -> [* | addr:ptr]
:asm _tcb_@ {
    mov rsi, [r12]
    add r12, 8
    mov rdi, [r12]
    mov ecx, 8
    xor edx, edx
    call w__tc_acc
}
;
#_tcb_c@ [*, addr:ptr | place] -> [* | addr:ptr]
:asm _tcb_c@ {
    mov rsi, [r12]
    add r12, 8
    mov rdi, [r12]
    mov ecx, 1
    xor edx, edx
    call w__tc_acc
}
;
#_tcb_i8@ [*, addr:ptr | place] -> [* | addr:ptr]
:asm _tcb_i8@ {
    mov rsi, [r12]
    add r12, 8
    mov rdi, [r12]
    mov ecx, 1
    xor edx, edx
    call w__tc_acc
}
;
#_tcb_u16@ [*, addr:ptr | place] -> [* | addr:ptr]
:asm _tcb_u16@ {
    mov rsi, [r12]
    add r12, 8
    mov rdi, [r12]
    mov ecx, 2
    xor edx, edx
    call w__tc_acc
}
;
#_tcb_i16@ [*, addr:ptr | place] -> [* | addr:ptr]
:asm _tcb_i16@ {
    mov rsi, [r12]
    add r12, 8
    mov rdi, [r12]
    mov ecx, 2
    xor edx, edx
    call w__tc_acc
}
;
#_tcb_u32@ [*, addr:ptr | place] -> [* | addr:ptr]
:asm _tcb_u32@ {
    mov rsi, [r12]
    add r12, 8
    mov rdi, [r12]
    mov ecx, 4
    xor edx, edx
    call w__tc_acc
}
;
#_tcb_i32@ [*, addr:ptr | place] -> [* | addr:ptr]
:asm _tcb_i32@ {
    mov rsi, [r12]
    add r12, 8
    mov rdi, [r12]
    mov ecx, 4
    xor edx, edx
    call w__tc_acc
}
;
#_tcb_f32@ [*, addr:ptr | place] -> [* | addr:ptr]
:asm _tcb_f32@ {
    mov rsi, [r12]
    add r12, 8
    mov rdi, [r12]
    mov ecx, 4
    xor edx, edx
    call w__tc_acc
}
;
#_tcb_be32@ [*, addr:ptr | place] -> [* | addr:ptr]
:asm _tcb_be32@ {
    mov rsi, [r12]
    add r12, 8
    mov rdi, [r12]
    mov ecx, 4
    xor edx, edx
    call w__tc_acc
}
;
#_tcb_be64@ [*, addr:ptr | place] -> [* | addr:ptr]
:asm _tcb_be64@ {
    mov rsi, [r12]
    add r12, 8
    mov rdi, [r12]
    mov ecx, 8
    xor edx, edx
    call w__tc_acc
}
;
#_tcb_! [*, addr:ptr, x | place] -> [*, addr:ptr | x]
:asm _tcb_! {
    mov rsi, [r12]
    add r12, 8
    mov rdi, [r12 + 8]
    mov ecx, 8
    mov edx, 256
    call w__tc_acc
}
;
#_tcb_+! [*, addr:ptr, x | place] -> [*, addr:ptr | x]
:asm _tcb_+! {
    mov rsi, [r12]
    add r12, 8
    mov rdi, [r12 + 8]
    mov ecx, 8
    mov edx, 256
    call w__tc_acc
}
;
#_tcb_c! [*, addr:ptr, x | place] -> [*, addr:ptr | x]
:asm _tcb_c! {
    mov rsi, [r12]
    add r12, 8
    mov rdi, [r12 + 8]
    mov ecx, 1
    mov edx, 256
    call w__tc_acc
}
;
#_tcb_u16! [*, addr:ptr, x | place] -> [*, addr:ptr | x]
:asm _tcb_u16! {
    mov rsi, [r12]
    add r12, 8
    mov rdi, [r12 + 8]
    mov ecx, 2
    mov edx, 256
    call w__tc_acc
}
;
#_tcb_u32! [*, addr:ptr, x | place] -> [*, addr:ptr | x]
:asm _tcb_u32! {
    mov rsi, [r12]
    add r12, 8
    mov rdi, [r12 + 8]
    mov ecx, 4
    mov edx, 256
    call w__tc_acc
}
;
#_tcb_f32! [*, addr:ptr, x | place] -> [*, addr:ptr | x]
:asm _tcb_f32! {
    mov rsi, [r12]
    add r12, 8
    mov rdi, [r12 + 8]
    mov ecx, 4
    mov edx, 256
    call w__tc_acc
}
;
#_tcb_be32! [*, addr:ptr, x | place] -> [*, addr:ptr | x]
:asm _tcb_be32! {
    mov rsi, [r12]
    add r12, 8
    mov rdi, [r12 + 8]
    mov ecx, 4
    mov edx, 256
    call w__tc_acc
}
;
#_tcb_be64! [*, addr:ptr, x | place] -> [*, addr:ptr | x]
:asm _tcb_be64! {
    mov rsi, [r12]
    add r12, 8
    mov rdi, [r12 + 8]
    mov ecx, 8
    mov edx, 256
    call w__tc_acc
}
;
#_tcb_v2f@ [*, addr:ptr | place] -> [* | addr:ptr]
:asm _tcb_v2f@ {
    mov rsi, [r12]
    add r12, 8
    mov rdi, [r12]
    mov ecx, 16
    xor edx, edx
    call w__tc_acc
}
;
#_tcb_v2f! [*, addr:ptr, x | place] -> [*, addr:ptr | x]
:asm _tcb_v2f! {
    mov rsi, [r12]
    add r12, 8
    mov rdi, [r12 + 8]
    mov ecx, 16
    mov edx, 256
    call w__tc_acc
}
;
#_tcb_v2f_aligned@ [*, addr:ptr | place] -> [* | addr:ptr]
:asm _tcb_v2f_aligned@ {
    mov rsi, [r12]
    add r12, 8
    mov rdi, [r12]
    mov ecx, 16
    xor edx, edx
    call w__tc_acc
}
;
#_tcb_v2f_aligned! [*, addr:ptr, x | place] -> [*, addr:ptr | x]
:asm _tcb_v2f_aligned! {
    mov rsi, [r12]
    add r12, 8
    mov rdi, [r12 + 8]
    mov ecx, 16
    mov edx, 256
    call w__tc_acc
}
;
#_tcb_v4f@ [*, addr:ptr | place] -> [* | addr:ptr]
:asm _tcb_v4f@ {
    mov rsi, [r12]
    add r12, 8
    mov rdi, [r12]
    mov ecx, 16
    xor edx, edx
    call w__tc_acc
}
;
#_tcb_v4f! [*, addr:ptr, x | place] -> [*, addr:ptr | x]
:asm _tcb_v4f! {
    mov rsi, [r12]
    add r12, 8
    mov rdi, [r12 + 8]
    mov ecx, 16
    mov edx, 256
    call w__tc_acc
}
;
#_tcb_v4f_aligned@ [*, addr:ptr | place] -> [* | addr:ptr]
:asm _tcb_v4f_aligned@ {
    mov rsi, [r12]
    add r12, 8
    mov rdi, [r12]
    mov ecx, 16
    xor edx, edx
    call w__tc_acc
}
;
#_tcb_v4f_aligned! [*, addr:ptr, x | place] -> [*, addr:ptr | x]
:asm _tcb_v4f_aligned! {
    mov rsi, [r12]
    add r12, 8
    mov rdi, [r12 + 8]
    mov ecx, 16
    mov edx, 256
    call w__tc_acc
}
;
#_tcb_v4i@ [*, addr:ptr | place] -> [* | addr:ptr]
:asm _tcb_v4i@ {
    mov rsi, [r12]
    add r12, 8
    mov rdi, [r12]
    mov ecx, 16
    xor edx, edx
    call w__tc_acc
}
;
#_tcb_v4i! [*, addr:ptr, x | place] -> [*, addr:ptr | x]
:asm _tcb_v4i! {
    mov rsi, [r12]
    add r12, 8
    mov rdi, [r12 + 8]
    mov ecx, 16
    mov edx, 256
    call w__tc_acc
}
;
#_tcb_v4i_aligned@ [*, addr:ptr | place] -> [* | addr:ptr]
:asm _tcb_v4i_aligned@ {
    mov rsi, [r12]
    add r12, 8
    mov rdi, [r12]
    mov ecx, 16
    xor edx, edx
    call w__tc_acc
}
;
#_tcb_v4i_aligned! [*, addr:ptr, x | place] -> [*, addr:ptr | x]
:asm _tcb_v4i_aligned! {
    mov rsi, [r12]
    add r12, 8
    mov rdi, [r12 + 8]
    mov ecx, 16
    mov edx, 256
    call w__tc_acc
}
;
#_tcb_v2i@ [*, addr:ptr | place] -> [* | addr:ptr]
:asm _tcb_v2i@ {
    mov rsi, [r12]
    add r12, 8
    mov rdi, [r12]
    mov ecx, 16
    xor edx, edx
    call w__tc_acc
}
;
#_tcb_v2i! [*, addr:ptr, x | place] -> [*, addr:ptr | x]
:asm _tcb_v2i! {
    mov rsi, [r12]
    add r12, 8
    mov rdi, [r12 + 8]
    mov ecx, 16
    mov edx, 256
    call w__tc_acc
}
;
#_tcb_v2i_aligned@ [*, addr:ptr | place] -> [* | addr:ptr]
:asm _tcb_v2i_aligned@ {
    mov rsi, [r12]
    add r12, 8
    mov rdi, [r12]
    mov ecx, 16
    xor edx, edx
    call w__tc_acc
}
;
#_tcb_v2i_aligned! [*, addr:ptr, x | place] -> [*, addr:ptr | x]
:asm _tcb_v2i_aligned! {
    mov rsi, [r12]
    add r12, 8
    mov rdi, [r12 + 8]
    mov ecx, 16
    mov edx, 256
    call w__tc_acc
}
;
#_tcb_v16b@ [*, addr:ptr | place] -> [* | addr:ptr]
:asm _tcb_v16b@ {
    mov rsi, [r12]
    add r12, 8
    mov rdi, [r12]
    mov ecx, 16
    xor edx, edx
    call w__tc_acc
}
;
#_tcb_v16b! [*, addr:ptr, x | place] -> [*, addr:ptr | x]
:asm _tcb_v16b! {
    mov rsi, [r12]
    add r12, 8
    mov rdi, [r12 + 8]
    mov ecx, 16
    mov edx, 256
    call w__tc_acc
}
;
#_tcb_v16b_aligned@ [*, addr:ptr | place] -> [* | addr:ptr]
:asm _tcb_v16b_aligned@ {
    mov rsi, [r12]
    add r12, 8
    mov rdi, [r12]
    mov ecx, 16
    xor edx, edx
    call w__tc_acc
}
;
#_tcb_v16b_aligned! [*, addr:ptr, x | place] -> [*, addr:ptr | x]
:asm _tcb_v16b_aligned! {
    mov rsi, [r12]
    add r12, 8
    mov rdi, [r12 + 8]
    mov ecx, 16
    mov edx, 256
    call w__tc_acc
}
;
#_tcb_cell@ [*, addr:ptr, i:int | place] -> [*, addr:ptr | i:int]
:asm _tcb_cell@ {
    mov rsi, [r12]
    add r12, 8
    mov rdi, [r12 + 8]
    mov rax, [r12]
    lea rdi, [rdi + rax * 8]
    mov ecx, 8
    xor edx, edx
    call w__tc_acc
}
;
#_tcb_cell! [*, addr:ptr, i:int, x | place] -> [*, addr:ptr, i:int | x]
:asm _tcb_cell! {
    mov rsi, [r12]
    add r12, 8
    mov rdi, [r12 + 16]
    mov rax, [r12 + 8]
    lea rdi, [rdi + rax * 8]
    mov ecx, 8
    mov edx, 256
    call w__tc_acc
}
;
#_tc_store [*, addr:ptr | place] -> [*]
# (The compiler's, for a global's NAME! and NAME+!.)
:asm _tc_store {
    mov rsi, [r12]
    mov rdi, [r12 + 8]
    add r12, 16
    mov ecx, 8
    mov edx, 256
    call w__tc_acc
}
;

#_tcb_cells_swap [*, p:ptr, q:ptr | place] -> [*, p:ptr | q:ptr]
word _tcb_cells_swap let p q at in p 8 256 at _tc_range q 8 256 at _tc_range p q end end
#_tcb_memcpy [*, dst:ptr, src:ptr, len:int | place] -> [*, dst:ptr, src:ptr | len:int]
word _tcb_memcpy let d s n at in s n 0 at _tc_range d n 256 at _tc_range d s n end end
#_tcb_memmove [*, dst:ptr, src:ptr, len:int | place] -> [*, dst:ptr, src:ptr | len:int]
word _tcb_memmove let d s n at in s n 0 at _tc_range d n 256 at _tc_range d s n end end
#_tcb_memcmp [*, a:ptr, b:ptr, len:int | place] -> [*, a:ptr, b:ptr | len:int]
word _tcb_memcmp let d s n at in s n 0 at _tc_range d n 0 at _tc_range d s n end end
#_tcb_memeq [*, a:ptr, b:ptr, len:int | place] -> [*, a:ptr, b:ptr | len:int]
word _tcb_memeq let d s n at in s n 0 at _tc_range d n 0 at _tc_range d s n end end
#_tcb_memset_bytes [*, addr:ptr, len:int, value:int | place] -> [*, addr:ptr, len:int | value:int]
word _tcb_memset_bytes let a n v at in a n 256 at _tc_range a n v end end
#_tcb_strlen [*, addr:ptr | place] -> [* | addr:ptr]
word _tcb_strlen let a at in a a strlen 1 + 0 at _tc_range a end end
#_tcb_index_of_byte [*, addr:ptr, len:int, byte:byte | place] -> [*, addr:ptr, len:int | byte:byte]
word _tcb_index_of_byte let a n v at in a n 0 at _tc_range a n v end end
#_tcb_last_index_of_byte [*, addr:ptr, len:int, byte:byte | place] -> [*, addr:ptr, len:int | byte:byte]
word _tcb_last_index_of_byte let a n v at in a n 0 at _tc_range a n v end end
#_tcb_write_buf [*, addr:ptr, len:int | place] -> [*, addr:ptr | len:int]
word _tcb_write_buf let a n at in a n 0 at _tc_range a n end end
#_tcb_ewrite_buf [*, addr:ptr, len:int | place] -> [*, addr:ptr | len:int]
word _tcb_ewrite_buf let a n at in a n 0 at _tc_range a n end end
#_tcb_sort [*, addr:ptr, len:int | place] -> [*, addr:ptr | len:int]
word _tcb_sort let a n at in a n 8 * 256 at _tc_range a n end end

# ---- What the program says itself (threads.sl)

#_tci_thread_note_release [*, addr:ptr | place] -> [*]
word _tci_thread_note_release drop _tc_tell end
#_tci_thread_note_acquire [*, addr:ptr | place] -> [*]
word _tci_thread_note_acquire drop _tc_hear end
#_tci_thread_note_read [*, addr:ptr, len:int | place] -> [*]
word _tci_thread_note_read 0 swap _tc_range end
#_tci_thread_note_write [*, addr:ptr, len:int | place] -> [*]
word _tci_thread_note_write 256 swap _tc_range end
#_tci_thread_note_locked [*, lock:ptr | place] -> [*]
word _tci_thread_note_locked let m p in m p 0 __locking m p 0 __locked end end
#_tci_thread_note_unlocked [*, lock:ptr | place] -> [*]
word _tci_thread_note_unlocked 0 0 __unlocking end
#_tci_thread_note_races [*, addr:ptr, len:int, why:ptr, whylen:int | place] -> [*]
word _tci_thread_note_races
    2drop drop
    let a n in
        __lock _tls_lock
        __Fine.size __mem
        let f:__Fine in a f.at! a n + f.end_! __fine @ f.next! f __fine! end
        __lock _tls_unlock
    end
end

# ---- What is called in place of the words of threads.sl and the others

#__locked [*, m:ptr, place | reads:flag] -> [*]
# This thread took the lock at m.
word __locked
    let m p r in
        __in
        let t:__Thread in
            t 0 == if ret end
            m __sync
            let s:__Sync in t s __hear t s p t.tag@ bor r __hold end
            t __out
        end
    end
end

#__locking [*, m:ptr, place | reads:flag] -> [*]
# It is about to, and may wait: an error when it holds it itself.
word __locking
    let m p r in
        __in
        let t:__Thread in
            t 0 == if ret end
            p t.tag@ bor p!
            m __sync
            let s:__Sync in
                s.owner@ t == if
                    s p "a thread locks a mutex that it holds, and waits for ever" __lock_error
                    __lock _tls_unlock
                    1 exit_process
                end
                t s p r __order
            end
            t __out
        end
    end
end

#__unlocking [*, m:ptr, place, reads:flag | quiet:flag] -> [*]
# It is about to give the lock at m back.
word __unlocking
    let m p r q in
        __in
        let t:__Thread in
            t 0 == if ret end
            p t.tag@ bor p!
            m __sync
            let s:__Sync in
                r if
                    t s __unhold drop s.readers@ 1 - 0 max s.readers!
                else
                    s.owner@ t != q not and if
                        s p s.owner@ if "a thread unlocks a mutex that another one holds" else "a mutex is unlocked that is not locked" end __lock_error
                    end
                    s.owner@ dup if s __unhold drop else drop end
                    0 s.owner!
                end
                t s r s.cond@ or if __tell else __tell_mutex end
            end
            t __tick
            t __out
        end
    end
end

#_tci_mutex_lock [*, m:ptr | place] -> [*]
word _tci_mutex_lock let m p in m p 0 __locking m mutex_lock m p 0 __locked end end
#_tci_mutex_trylock [*, m:ptr | place] -> [* | flag:flag]
word _tci_mutex_trylock let m p in m mutex_trylock dup if m p 0 __locked end end end
#_tci_mutex_unlock [*, m:ptr | place] -> [*]
word _tci_mutex_unlock let m p in m p 0 0 __unlocking m mutex_unlock end end
#_tci_mutex_init [*, m:ptr | place] -> [*]
word _tci_mutex_init let m p in m __sync_gone m mutex_init end end
#_tci_cond_init [*, c:ptr | place] -> [*]
word _tci_cond_init let m p in m __sync_gone m cond_init end end

#__sync_gone [* | addr:ptr] -> [*]
# A new lock there: what was kept for one before it is forgotten.
word __sync_gone
    __in
    let a t in
        t if a __bucket_room __bucket a a 8 + __unlink t __out end
    end
end

#_tci__tls_lock [*, cell:ptr | place] -> [*]
# (The stdlib's own locks.)
word _tci__tls_lock let m p in m _tls_lock m p 0 __locked end end
#_tci__tls_unlock [*, cell:ptr | place] -> [*]
word _tci__tls_unlock let m p in m p 0 1 __unlocking m _tls_unlock end end

#__guards [*, t:__Thread | s:__Sync] -> [*]
# The mutex s is one that guards what a condition variable is about: who
# finds that true without waiting is after those that made it so all the
# same, in the order of locks too.
word __guards
    let t:__Thread s:__Sync in
        s.cond@ if ret end
        1 s.cond!
        t s __tell
        s.hard@ s.vc@ s.vcap@ s.hcap@ min __join
    end
end

#__signals [*, c:ptr | place] -> [* | c:ptr]
word __signals
    drop dup _tc_tell
    __in
    let t:__Thread in
        t 0 == if ret end
        t.nheld@ for i in t i __held let h in h 16 + @ 0 == if t h @ __guards end end end
        t __out
    end
end

#_tci_cond_wait [*, c:ptr, m:ptr | place] -> [*]
word _tci_cond_wait
    let c m p in
        m p 0 0 __unlocking c m cond_wait c _tc_hear m p 0 __locked
    end
end
#_tci_cond_wait_ms [*, c:ptr, m:ptr, ms:int | place] -> [* | flag:flag]
word _tci_cond_wait_ms
    let c m ms p in
        m p 0 0 __unlocking c m ms cond_wait_ms c _tc_hear m p 0 __locked
    end
end
#_tcb_cond_signal [*, c:ptr | place] -> [* | c:ptr]
word _tcb_cond_signal __signals end
#_tcb_cond_broadcast [*, c:ptr | place] -> [* | c:ptr]
word _tcb_cond_broadcast __signals end
#_tcb___cond_note [*, c:ptr | place] -> [* | c:ptr]
word _tcb___cond_note __signals end

#_tci_sem_init [*, s:ptr, count:int | place] -> [*]
word _tci_sem_init drop over __sync_gone sem_init end
#_tcb_sem_post [*, s:ptr | place] -> [* | s:ptr]
word _tcb_sem_post drop dup _tc_tell end
#_tci_sem_wait [*, s:ptr | place] -> [*]
word _tci_sem_wait drop dup sem_wait _tc_hear end
#_tci_sem_trywait [*, s:ptr | place] -> [* | flag:flag]
word _tci_sem_trywait drop dup sem_trywait swap over if _tc_hear else drop end end

#_tci_rw_read_lock [*, rw:ptr | place] -> [*]
word _tci_rw_read_lock let m p in m p 1 __locking m rw_read_lock m p 1 __locked end end
#_tci_rw_read_unlock [*, rw:ptr | place] -> [*]
word _tci_rw_read_unlock let m p in m p 1 1 __unlocking m rw_read_unlock end end
#_tci_rw_write_lock [*, rw:ptr | place] -> [*]
word _tci_rw_write_lock let m p in m p 0 __locking m rw_write_lock m p 0 __locked end end
#_tci_rw_write_unlock [*, rw:ptr | place] -> [*]
word _tci_rw_write_unlock let m p in m p 0 0 __unlocking m rw_write_unlock end end

# The atomics: each a read or write that races only with one that is not
# atomic, and tells what the thread did to those that access the cell later.

#__atomic [*, addr:ptr, kind | place] -> [* | t:ptr]
# Before one: __in's thread (0: nothing), and all it does told and heard.
word __atomic
    let a k p in
        a 8 k p _tc_range
        __in
        let t:__Thread in
            t if
                k 256 band if
                    a __sync let s in t s __hear t s __tell end
                    t __tick
                end
            end
            t
        end
    end
end

#_tci_atomic_load [*, addr:ptr | place] -> [* | x]
word _tci_atomic_load
    let a p in
        a 512 p __atomic
        let t in
            a atomic_load
            t if t a __sync_find __hear t __out end
        end
    end
end
#_tci_atomic_store [*, addr:ptr, x | place] -> [*]
word _tci_atomic_store let a x p in a 768 p __atomic let t in a x atomic_store t if t __out end end end end
#_tci_atomic_add [*, addr:ptr, n:int | place] -> [* | old:int]
word _tci_atomic_add let a x p in a 768 p __atomic let t in a x atomic_add t if t __out end end end end
#_tci_atomic_sub [*, addr:ptr, n:int | place] -> [* | old:int]
word _tci_atomic_sub let a x p in a 768 p __atomic let t in a x atomic_sub t if t __out end end end end
#_tci_atomic_xchg [*, addr:ptr, x | place] -> [* | old]
word _tci_atomic_xchg let a x p in a 768 p __atomic let t in a x atomic_xchg t if t __out end end end end
#_tci_atomic_cas [*, addr:ptr, expected, new | place] -> [* | flag:flag]
word _tci_atomic_cas let a x y p in a 768 p __atomic let t in a x y atomic_cas t if t __out end end end end
#_tci_atomic_cmpxchg [*, addr:ptr, expected, new | place] -> [* | old]
word _tci_atomic_cmpxchg let a x y p in a 768 p __atomic let t in a x y atomic_cmpxchg t if t __out end end end end
#_tci_atomic_fence [* | place] -> [*]
word _tci_atomic_fence drop __fence _tc_tell atomic_fence __fence _tc_hear end

# ---- Threads

#_tc_run [* | t:__Thread] -> [*]
# What a thread runs: its record made its own, then its word.
word _tc_run
    dup tls __CELL + swap !
    1 _tc_on!
    tls 20608 - _tc_hear
    dup __Thread.arg@ swap __Thread.fn@ call
    _tc_end
end

#_tcb___thread_clone [*, handle:ptr | place] -> [* | handle:ptr]
# (What the spawning thread wrote for it until then.)
word _tcb___thread_clone drop dup _tc_tell end

#_tc_end [*] -> [*]
# The thread is done.
word _tc_end
    __in
    let t:__Thread in
        t if t __tick 1 t.over! t __out end
    end
end

#_tci__thread_spawn_flags [*, fn:ptr, arg:any, ds:int, rs:int, ns:int, flags:int | place:ptr] -> [* | handle:any]
word _tci__thread_spawn_flags
    let fn arg ds rs ns fl p in
        __in
        let t:__Thread in
            t 0 == if fn arg ds rs ns fl _thread_spawn_flags ret end
            # (no thread yet: where the stdlib was called is noted elsewhere)
            _tc_on @ 0 == if t.tag@ 24 shr 24 shr 24 shl _tc_from @ bor 24 shl t.tag! end
            t __thread_new
            let c:__Thread in
                fn c.fn! arg c.arg! p as int t.tag@ 0xffffffffffff band bor c.start! 0 c.handle!
                __names @ c.start@ __Name.start!
                t __tick
                t __out
                &_tc_run c ds rs ns fl _thread_spawn_flags
                let r in
                    r 0 < if 1 c.over! r ret end
                    1 _tc_on!
                    __in drop
                    r __sync c __Sync.thread!
                    r c.handle! r 32 + @ c.size!
                    t __out
                    r
                end
            end
        end
    end
end

#__ended_here [* | handle:ptr] -> [*]
# The thread is known to have ended: all it did is before what follows.
word __ended_here
    __in
    let h t:__Thread in
        t 0 == if ret end
        h __sync_find
        let s:__Sync in
            s if
                s.thread@
                let c:__Thread in
                    c if
                        t.vc@ c.vc@ __tids @ __join t.hard@ c.hard@ __tids @ __join
                    end
                end
            end
        end
        t __out
    end
end

#_tci_thread_join [*, handle:ptr | place] -> [* | value]
word _tci_thread_join drop dup thread_join swap __ended_here end
#_tci_thread_done? [*, handle:ptr | place] -> [* | flag:flag]
word _tci_thread_done? drop dup thread_done? dup if swap __ended_here else nip end end
#_tci_thread_free [*, handle:ptr | place] -> [*]
word _tci_thread_free
    drop dup thread_join drop dup __ended_here
    dup __sync_find dup if __Sync.thread@ dup if 0 __Thread.handle! else drop end else drop end
    thread_free
end

#_tci_exit [*, code:int | place] -> [*]
word _tci_exit
    drop
    __thread dup if __Thread.name@ end if _tc_end else _tc_at_exit end
    exit
end
#_tci_exit_process [*, code:int | place] -> [*]
word _tci_exit_process drop _tc_at_exit exit_process end

# ---- A quotation

#_tci__quot_static [*, code:ptr, block:ptr | place] -> [* | q]
# (Every thread stores the same there.)
word _tci__quot_static drop tuck swap ! end

# ---- The allocators

#_tci_mmap [*, addr:ptr, len:int, prot:int, flags:int, fd, offset:int | place] -> [* | res]
word _tci_mmap
    let a n pr fl fd o p in
        a n pr fl fd o mmap
        let r in r 0 > if r n 4095 + -4096 band p __given end r end
    end
end
#__unkept [*, addr:ptr | len:int] -> [*]
# Nothing kept of the pages of a mapping any more.
word __unkept
    4095 + -4096 band
    # (no such addresses: the system call says so)
    2dup + 0x800000000000 u> 2 pick 0 < or over 0 <= or if 2drop ret end
    __lock _tls_lock __forget __lock _tls_unlock
end
#__unmapped [*, addr:ptr, len:int | place] -> [*]
# A mapping is about to go: before it does, as another thread may be given
# its address at once.
word __unmapped let a n p in a p __taken a n __unkept end end
#_tci_munmap [*, addr:ptr, len:int | place] -> [* | res:int]
word _tci_munmap
    let a n p in
        a n p __unmapped
        a n munmap
    end
end
#_tci__mremap [*, addr:ptr, old:int, new:int, flags:int | place] -> [* | addr']
word _tci__mremap
    let a o n fl p in
        a o p __unmapped
        a o n fl _mremap
        let r in r 0 > if r n 4095 + -4096 band p __given end r end
    end
end
# (An allocator orders the threads that use it, by locks of its own.  Those
# are not told of: a race of the program's would be hidden by any two
# allocations.  So neither is what it does to its tables and to the blocks
# meanwhile, through the words of mem.sl: only the block is noted.)

#__inside [*] -> [* | was:flag]
# From here to the __outside the running thread is in an allocator.
word __inside
    __thread
    let t:__Thread in t if t.inside@ 1 t.inside! else 0 end end
end
#__outside [* | was:flag] -> [*]
word __outside __thread dup if swap __Thread.inside! else 2drop end end
#_tcb_throw [* | place] -> [*]
# (Out of an allocator too, from an out-of-memory handler.)
word _tcb_throw drop 0 __outside end

#__new [*, was:flag, ptr, size:int | place] -> [* | ptr]
# An allocator's word has returned ptr.
word __new
    let a n p in __outside a 0 > if a n p __given end a end
end

#_tci_halloc [*, size:int | place] -> [* | ptr:ptr]
word _tci_halloc let n p in __inside n halloc n p __new end end
#_tci_try_halloc [*, size:int | place] -> [* | ptr]
word _tci_try_halloc let n p in __inside n try_halloc n p __new end end
#_tci_slab_alloc [*, size:int | place] -> [* | ptr:ptr]
word _tci_slab_alloc let n p in __inside n slab_alloc n p __new end end
#_tci_salloc [*, size:int | place] -> [* | ptr:ptr]
word _tci_salloc let n p in __inside n salloc n p __new end end
#_tci_hfree [*, ptr:ptr | place] -> [*]
word _tci_hfree over 0 == if 2drop ret end over swap __taken __inside swap hfree __outside end
#_tci_slab_free [*, ptr:ptr | place] -> [*]
word _tci_slab_free over 0 == if 2drop ret end over swap __taken __inside swap slab_free __outside end
#_tci_sfree [*, ptr:ptr | place] -> [*]
word _tci_sfree over 0 == if 2drop ret end over swap __taken __inside swap sfree __outside end
#_tci_hrealloc [*, ptr:ptr, size:int | place] -> [* | ptr':ptr]
word _tci_hrealloc
    let a n p in a if a p __taken end __inside a n hrealloc n p __new end
end
#_tci_try_hrealloc [*, ptr:ptr, size:int | place] -> [* | ptr']
word _tci_try_hrealloc
    let a n p in a if a p __taken end __inside a n try_hrealloc n p __new end
end
#_tci_srealloc [*, ptr:ptr, size:int | place] -> [* | ptr':ptr]
word _tci_srealloc
    let a n p in a if a p __taken end __inside a n srealloc n p __new end
end

# ---- System calls: one that writes tells, one that waits or reads hears
# (a pipe, a socket, an eventfd, a child's end): more order than there may
# be, never less

#_tcb_syscall [*, argc:int, nr:int | place] -> [*, argc:int | nr:int]
# (Its arguments are below argc, the last one nearest.)
word _tcb_syscall
    let n nr p in
        n nr
        __thread dup if nr __Thread.nr! else drop end
        _tc_on @ 0 == if ret end
        nr 1 == nr 3 == or nr 18 == or nr 20 == or nr 44 == or nr 46 == or nr 48 == or
        nr 62 == or nr 200 == or nr 234 == or if __io _tc_tell end
        nr 1 == nr 44 == or if n pick n pick 0 p _tc_range end
        nr 0 == nr 45 == or if n pick __thread dup if swap __Thread.buf! else 2drop end end
        nr 11 == nr 25 == or if n 1 + pick n 1 + pick p __unmapped end
        # (how long the new mapping is)
        nr 9 == if n pick else nr 25 == if n 1 - pick else ret end end
        __thread dup if swap __Thread.buf! else 2drop end
    end
end

#_tca_syscall [*, res:int | place] -> [* | res:int]
word _tca_syscall
    _tc_on @ 0 == if drop ret end
    __thread
    let r p t:__Thread in
        r
        t 0 == if ret end
        t.nr@ match
            [0 | 7 | 17 | 19 | 23 | 43 | 45 | 47 | 61 | 232 | 247 | 270 | 271 | 281 | 288 | 299 | 426] => __io _tc_hear
            [_] => 0 drop
        end
        t.nr@ 0 == t.nr@ 45 == or r 0 > and if t.buf@ r 256 p _tc_range end
        t.nr@ 9 == t.nr@ 25 == or r 0 > and if r as ptr t.buf@ as int __unkept end
        # (a child of fork: a program of one thread)
        t.nr@ 57 == r 0 == and if 0 _tc_on! end
    end
end

#_tca_sock_recvfrom [*, n:int | place] -> [* | n:int]
word _tca_sock_recvfrom drop __io _tc_hear end
#_tca_sock_wait [*, revents:int | place] -> [* | revents:int]
word _tca_sock_wait drop __io _tc_hear end
