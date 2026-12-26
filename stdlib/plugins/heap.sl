# heap - records what the program allocates into l2heap.out: the plugin of
# --heap-profile
#
#   l2s app.sl --heap-profile -o app
#   ./app && build/l2prof --heap app
#
# The allocators (mem.sl, hma.sl, and arena.sl, pool.sl and slab.sl for what
# they hand out) call __l2_hp_entry for each block (mem.sl's _hp_new,
# _hp_gone, _hp_count and _hp_clear; only a --heap-profile build has them).
# It adds the block to the record of the calls that led there, read through
# the frame table the compiler makes for it (ct-program-call-lines).
#
# l2heap.out is these records themselves, mapped at the program's start: it
# is whole however the program ends (a signal, kill -9), and can be read
# while it runs.  A child made with fork gets a file of its own at its first
# allocation, l2heap.out.PID, which starts with the blocks it was born with.
#
# The file (cells; libs/l2heap.sl reads it):
#
#   0    "L2HEAP\0\1"          56   the most bytes there were in use at once
#   8    where __l2_hp_entry   64   how often that grew (the peak's number)
#        was loaded            72   the bytes allocated in all
#   16   where the records end 80   the blocks allocated in all
#   24   the process's id      88   1: some paths had no room for a record
#   32   when it started (ns)  96   the process it was forked from (0: none)
#                              104   the end of its code there (tells its build from another)
#   40   the bytes in use      256  the records
#   48   the blocks in use
#
# A record is 64 bytes and its path:
#
#   0    the path's hash       32   the blocks freed
#   8    the path's length     40   the bytes freed
#        + the kind << 32      48   the bytes in use at the peak of the
#        + why it ends << 40   56   number before this one
#   16   the blocks allocated  64   the return addresses, the innermost
#   24   the bytes allocated        first (64 at most)
#
# The kinds: 1 a block of the heap (halloc), 2 a mapping (alloc), 3 a piece
# of an arena, 4 of a pool, 5 of slab.  Pieces are only counted (their
# chunks are blocks and mappings).  A path ends at the program's start (0),
# where the caller is not known (1) or after 64 calls (2).  The bytes in use
# at the last peak are cell 48's when cell 56 is the header's cell 64, else
# those in use now: a record that has not changed since has them still.

#_begin [*] -> [*]
# l2heap.out made anew (an old one may be mapped by a program that runs) and
# mapped, then the allocators' hook set.
:asm _begin [*] -> [*] {
    push rbx
    push rbp
    push r14
    lea rdi, [rel __l2_hp_path]
    mov esi, 4080
    mov eax, 79                 ; getcwd
    syscall
    test rax, rax
    jle .no
    lea rdi, [rel __l2_hp_path]
    lea rdi, [rdi + rax - 1]
    cmp rax, 2                  ; the directory /
    jbe .slashed
    mov byte [rdi], 47
    inc rdi
.slashed:
    mov dword [rdi], 0x6568326c
    mov dword [rdi + 4], 0x6f2e7061
    mov dword [rdi + 8], 0x7475
    lea rdi, [rel __l2_hp_path]
    mov eax, 87                 ; unlink
    syscall
    xor edi, edi
    mov esi, 0x10000000
    call __l2_hp_file
    test rax, rax
    js .no
    mov qword [rel __l2_hp_end], 320
    ; the cells that a fork leaves 0
    xor edi, edi
    mov esi, 4096
    mov edx, 3
    mov r10d, 34
    mov r8, -1
    xor r9d, r9d
    mov eax, 9
    syscall
    cmp rax, -4096
    ja .no
    mov [rel __l2_hp_mine], rax
    mov qword [rax], 1
    mov rdi, rax
    mov esi, 4096
    mov edx, 18                 ; MADV_WIPEONFORK
    mov eax, 28
    syscall
    mov edi, 4096
    call __l2_hp_table
    mov [rel __l2_hp_live], rax
    mov qword [rel __l2_hp_live_mask], 4095
    mov edi, 4096
    call __l2_hp_table
    mov [rel __l2_hp_index], rax
    mov qword [rel __l2_hp_index_mask], 4095
    cmp qword [rel __l2_hp_live], 0
    je .no
    test rax, rax
    jz .no
    xor edi, edi
    call __l2_hp_header
    lea rax, [rel __l2_hp_entry]
    mov [rel __l2_hp_hook], rax
    jmp .done
.no:
    mov edi, 2
    lea rsi, [rel __l2_hp_no]
    mov edx, 72
    mov eax, 1
    syscall
.done:
    pop r14
    pop rbp
    pop rbx
    ret

; The file at __l2_hp_path made and mapped: at rdi, or anywhere (0), rsi
; bytes of addresses.  rax: below 0 when it cannot be.
__l2_hp_file:
    push rbx
    push rbp
    push r14
    sub rsp, 144
    mov rbp, rdi
    mov r14, rsi
.make:
    lea rdi, [rel __l2_hp_path]
    mov esi, 0x800c2            ; O_RDWR | O_CREAT | O_EXCL | O_CLOEXEC
    mov edx, 420
    mov eax, 2
    syscall
    cmp rax, -17                ; (another program started here made one since: again)
    jne .opened
    lea rdi, [rel __l2_hp_path]
    mov eax, 87
    syscall
    jmp .make
.opened:
    mov rbx, rax
    test rax, rax
    js .out
    mov rdi, rbx
    mov rsi, rsp
    mov eax, 5                  ; fstat: which file it is
    syscall
    mov rax, [rsp]
    mov [rel __l2_hp_dev], rax
    mov rax, [rsp + 8]
    mov [rel __l2_hp_ino], rax
    mov rdi, rbx
    mov rsi, [rel __l2_hp_size]
    test rsi, rsi
    jnz .sized
    mov esi, 262144
    mov [rel __l2_hp_size], rsi
.sized:
    call __l2_hp_room
    test rax, rax
    js .close
    mov rdi, rbp
    mov rsi, r14
    mov edx, 3
    mov r10d, 1                 ; MAP_SHARED
    test rbp, rbp
    jz .anywhere
    mov r10d, 17                ; at the address
.anywhere:
    mov r8, rbx
    xor r9d, r9d
    mov eax, 9
    syscall
    cmp rax, -4096
    ja .close
    mov [rel __l2_hp_base], rax
.close:
    mov rbp, rax
    mov rdi, rbx
    mov eax, 3
    syscall
    mov rax, rbp
.out:
    add rsp, 144
    pop r14
    pop rbp
    pop rbx
    ret

; The file rdi made rsi bytes long, on the disk too when that can be asked
; (a full disk then stops the profile here, not the program at a write).
__l2_hp_room:
    push rdi
    push rsi
    mov rdx, 0
    mov r10, rsi
    xor esi, esi
    mov eax, 285                ; fallocate
    syscall
    pop rsi
    pop rdi
    cmp rax, -95                ; EOPNOTSUPP
    je .cut
    cmp rax, -38
    je .cut
    ret
.cut:
    mov eax, 77                 ; ftruncate
    syscall
    ret

; Room for a table of rdi entries (24 bytes each), or 0.
__l2_hp_table:
    lea rsi, [rdi + rdi * 2]
    shl rsi, 3
    xor edi, edi
    mov edx, 3
    mov r10d, 34
    mov r8, -1
    xor r9d, r9d
    mov eax, 9
    syscall
    cmp rax, -4096
    jbe .ok
    xor eax, eax
.ok:
    ret

; The header (rdi: the process it was forked from), and the record of the
; paths that have none.
__l2_hp_header:
    push rbx
    mov rbx, [rel __l2_hp_base]
    mov [rbx + 96], rdi
    lea rax, [rel __l2_hp_entry]
    mov [rbx + 8], rax
    lea rax, [rel __l2_text_end]
    mov [rbx + 104], rax
    mov rax, [rel __l2_hp_end]
    mov [rbx + 16], rax
    mov eax, 39                 ; getpid
    syscall
    mov [rbx + 24], rax
    sub rsp, 16
    xor edi, edi
    mov rsi, rsp
    mov eax, 228                ; clock_gettime
    syscall
    mov rax, [rsp]
    imul rax, rax, 1000000000
    add rax, [rsp + 8]
    mov [rbx + 32], rax
    add rsp, 16
    mov rax, 0x100000000
    mov [rbx + 264], rax
    mov rax, 0x010050414548324c
    mov [rbx], rax
    pop rbx
    ret

; The hook: [*, a, b, c | what] -> [*].  what: 1 a block at a of b bytes,
; kind c; 2 the block at a gone (b: of a mapping, the bytes that are); 3 a
; piece of b bytes counted, kind c; 4 all blocks of the heap gone.
__l2_hp_entry:
    push rax
    push rcx
    push rdx
    push rbx
    push rbp
    push rsi
    push rdi
    push r8
    push r9
    push r10
    push r11
    push r14
    push r15
    mov rbp, rsp
    mov rax, [rel __l2_hp_mine]
    cmp qword [rax], 0
    je .forked
.lock:
    lea rdi, [rel __l2_hp_lock]
    mov ecx, 1
    xor eax, eax
    lock cmpxchg [rdi], ecx
    jz .locked
.wait:
    mov ecx, 2
    xchg [rdi], ecx
    test ecx, ecx
    jz .locked
    mov esi, 128                ; FUTEX_WAIT_PRIVATE
    mov edx, 2
    xor r10d, r10d
    mov eax, 202
    syscall
    lea rdi, [rel __l2_hp_lock]
    jmp .wait
.locked:
    mov rbx, [rel __l2_hp_base]
    mov rax, [r12]
    cmp rax, 1
    je .new
    cmp rax, 2
    je .gone
    cmp rax, 3
    je .count
    call __l2_hp_clear
    jmp .unlock
.new:
    mov rax, [r12 + 24]
    test rax, rax
    jle .unlock
    cmp qword [r12 + 16], 0
    jle .unlock
    call __l2_hp_walk
    call __l2_hp_record
    mov rdi, [r12 + 24]
    mov rsi, [r12 + 16]
    mov rdx, rax
    call __l2_hp_alloc
    call __l2_hp_put
    jmp .unlock
.count:
    cmp qword [r12 + 16], 0
    jle .unlock
    call __l2_hp_walk
    call __l2_hp_record
    mov rcx, [r12 + 16]
    add [rax + 24], rcx
    inc qword [rax + 16]
    jmp .unlock
.gone:
    mov rdi, [r12 + 24]
    mov rsi, [r12 + 16]
    call __l2_hp_free
.unlock:
    mov rsp, rbp
    lea rdi, [rel __l2_hp_lock]
    xor ecx, ecx
    xchg [rdi], ecx
    cmp ecx, 2
    jne .out
    mov esi, 129                ; FUTEX_WAKE_PRIVATE
    mov edx, 1
    mov eax, 202
    syscall
.out:
    pop r15
    pop r14
    pop r11
    pop r10
    pop r9
    pop r8
    pop rdi
    pop rsi
    pop rbp
    pop rbx
    pop rdx
    pop rcx
    pop rax
    add r12, 32
    ret
.forked:
    ; (a fork while another thread was in here: its tables may be half done)
    cmp dword [rel __l2_hp_lock], 0
    jne .off
    call __l2_hp_child
    test rax, rax
    jns .lock
.off:
    mov qword [rel __l2_hp_hook], 0
    mov dword [rel __l2_hp_lock], 0
    jmp .out

; The calls that led to the hook, to __l2_hp_chain (r15 of them, r14 why
; they end), and their hash (r11).
__l2_hp_walk:
    lea r9, [rbp + 112]
    mov r10, [rbp + 104]
    dec r10
    xor r15d, r15d
    mov r14d, 1
    mov r11, [r12 + 8]
    mov rdi, 0x9E3779B97F4A7C15
.frame:
    ; (how far the return address is: from the last places asked for)
    mov rcx, r10
    imul rcx, rdi
    shr rcx, 52
    shl rcx, 4
    lea rax, [rel __l2_hp_cache]
    add rcx, rax
    cmp [rcx], r10
    jne .search
    mov rax, [rcx + 8]
.known:
    test rax, rax
    js .stop
    add r9, rax
    mov rax, [r9]
    add r9, 8
    cmp r15, 64
    je .deep
    lea rdx, [rel __l2_hp_chain]
    mov [rdx + r15 * 8], rax
    inc r15
    lea r10, [rax - 1]
    xor r11, rax
    imul r11, rdi
    mov rax, r11
    shr rax, 32
    xor r11, rax
    jmp .frame
.deep:
    mov r14d, 2
    jmp .hashed
.stop:
    cmp rax, -2
    jne .hashed
    xor r14d, r14d
.hashed:
    add r11, r14
    test r11, r11
    jnz .done
    inc r11
.done:
    ret
.search:
    ; (the last place of __l2_frames at or before it)
    mov rax, -1
    lea rdx, [rel __l2_text_end]
    cmp r10, rdx
    jae .found
    lea rsi, [rel __l2_frames]
    mov rdx, [rsi]
    add rsi, 8
    test rdx, rdx
    jz .found
    cmp r10, [rsi]
    jb .found
    xor eax, eax
.half:
    mov r8, rdx
    sub r8, rax
    cmp r8, 1
    jbe .at
    lea r8, [rax + rdx]
    shr r8, 1
    push r8
    shl r8, 4
    cmp r10, [rsi + r8]
    pop r8
    jb .below
    mov rax, r8
    jmp .half
.below:
    mov rdx, r8
    jmp .half
.at:
    shl rax, 4
    mov rax, [rsi + rax + 8]
.found:
    mov [rcx], r10
    mov [rcx + 8], rax
    jmp .known

; The record of the path (rax), made when there is none.
__l2_hp_record:
    mov rsi, [rel __l2_hp_index]
    mov r8, [rel __l2_hp_index_mask]
    mov rcx, r11
    and rcx, r8
.probe:
    mov rax, [rsi + rcx * 8]
    test rax, rax
    jz .none
    add rax, rbx
    cmp [rax], r11
    je .found
    inc rcx
    and rcx, r8
    jmp .probe
.found:
    ret
.none:
    mov rdx, [rel __l2_hp_index_n]
    inc rdx
    cmp rdx, r8
    jae .no_room
    lea rdx, [r15 * 8 + 64]
    mov rdi, [rel __l2_hp_end]
    add rdi, rdx
    cmp rdi, [rel __l2_hp_size]
    ja .grow
.room:
    mov rax, [rel __l2_hp_end]
    mov [rsi + rcx * 8], rax
    add rax, rbx
    mov [rel __l2_hp_end], rdi
    mov [rax], r11
    mov rcx, r14
    shl rcx, 8
    or rcx, [r12 + 8]
    shl rcx, 32
    or rcx, r15
    mov [rax + 8], rcx
    xor ecx, ecx
    lea rdx, [rel __l2_hp_chain]
.copy:
    cmp rcx, r15
    jae .copied
    mov r8, [rdx + rcx * 8]
    mov [rax + rcx * 8 + 64], r8
    inc rcx
    jmp .copy
.copied:
    ; (a reader of the file sees it only now)
    mov [rbx + 16], rdi
    inc qword [rel __l2_hp_index_n]
    mov rdx, [rel __l2_hp_index_n]
    lea rdx, [rdx + rdx - 1]
    cmp rdx, [rel __l2_hp_index_mask]
    jb .found
    push rax
    call __l2_hp_reindex
    pop rax
    ret
.grow:
    ; the file twice as long, when it is still there
    push rcx
    push rdi
    push r11
    push rsi
    mov rsi, [rel __l2_hp_size]
    cmp rsi, 0x8000000
    ja .full
    lea rdi, [rel __l2_hp_path]
    mov esi, 0x80002
    xor edx, edx
    mov eax, 2
    syscall
    test rax, rax
    js .full
    mov r8, rax
    sub rsp, 144
    mov rdi, r8
    mov rsi, rsp
    mov eax, 5
    syscall
    mov rax, [rsp]
    xor rax, [rel __l2_hp_dev]
    mov rdx, [rsp + 8]
    xor rdx, [rel __l2_hp_ino]
    or rax, rdx
    add rsp, 144
    test rax, rax
    jnz .other
    push r8
    mov rdi, r8
    mov rsi, [rel __l2_hp_size]
    add rsi, rsi
    call __l2_hp_room
    pop r8
    test rax, rax
    js .other
    shl qword [rel __l2_hp_size], 1
    mov rdi, r8
    mov eax, 3
    syscall
    pop rsi
    pop r11
    pop rdi
    pop rcx
    jmp .room
.other:
    mov rdi, r8
    mov eax, 3
    syscall
.full:
    pop rsi
    pop r11
    pop rdi
    pop rcx
.no_room:
    mov qword [rbx + 88], 1
    lea rax, [rbx + 256]
    ret

; The index twice as large, from the records.
__l2_hp_reindex:
    mov rdi, [rel __l2_hp_index_mask]
    inc rdi
    add rdi, rdi
    push rdi
    call __l2_hp_table          ; (24 bytes an entry: room to spare)
    pop rdx
    test rax, rax
    jz .done
    push rax
    push rdx
    mov rdi, [rel __l2_hp_index]
    mov rsi, [rel __l2_hp_index_mask]
    inc rsi
    lea rsi, [rsi + rsi * 2]
    shl rsi, 3
    mov eax, 11
    syscall
    pop rdx
    pop rax
    mov [rel __l2_hp_index], rax
    dec rdx
    mov [rel __l2_hp_index_mask], rdx
    mov ecx, 320
.record:
    cmp rcx, [rel __l2_hp_end]
    jae .done
    mov rdi, [rbx + rcx]
    and rdi, rdx
.probe:
    cmp qword [rax + rdi * 8], 0
    je .free
    inc rdi
    and rdi, rdx
    jmp .probe
.free:
    mov [rax + rdi * 8], rcx
    mov edi, [rbx + rcx + 8]
    lea rcx, [rcx + rdi * 8 + 64]
    jmp .record
.done:
    ret

; rsi bytes more in use for the record rdx (its bytes at the last peak
; noted first), counted as allocated.
__l2_hp_alloc:
    mov rax, [rbx + 64]
    cmp [rdx + 56], rax
    je .noted
    mov [rdx + 56], rax
    mov rcx, [rdx + 24]
    sub rcx, [rdx + 40]
    mov [rdx + 48], rcx
.noted:
    inc qword [rdx + 16]
    add [rdx + 24], rsi
    inc qword [rbx + 80]
    add [rbx + 72], rsi
    inc qword [rbx + 48]
    add [rbx + 40], rsi
    mov rcx, [rbx + 40]
    cmp rcx, [rbx + 56]
    jbe .done
    mov [rbx + 56], rcx
    inc rax
    mov [rbx + 64], rax
.done:
    ret

; The block at rdi of rsi bytes and the record rdx put in the table.
__l2_hp_put:
    mov rax, [rel __l2_hp_live_n]
    lea rax, [rax + rax + 2]
    cmp rax, [rel __l2_hp_live_mask]
    jb .room
    push rdi
    push rsi
    push rdx
    mov rdi, [rel __l2_hp_live_mask]
    inc rdi
    add rdi, rdi
    xor r8d, r8d
    call __l2_hp_retable
    pop rdx
    pop rsi
    pop rdi
.room:
    mov rax, [rel __l2_hp_live_n]
    inc rax
    cmp rax, [rel __l2_hp_live_mask]
    jae .full
    mov r9, [rel __l2_hp_live]
    mov r10, [rel __l2_hp_live_mask]
    jmp __l2_hp_put_in
.full:
    ; (no memory for a larger table: the block stays counted as in use)
    mov qword [rbx + 88], 1
    ret
__l2_hp_put_in:
    mov rcx, 0x9E3779B97F4A7C15
    imul rcx, rdi
    shr rcx, 32
    and rcx, r10
.probe:
    lea rax, [rcx + rcx * 2]
    lea rax, [r9 + rax * 8]
    cmp qword [rax], 0
    je .free
    cmp [rax], rdi
    je .same
    inc rcx
    and rcx, r10
    jmp .probe
.free:
    inc qword [rel __l2_hp_live_n]
.same:
    mov [rax], rdi
    mov [rax + 8], rsi
    sub rdx, rbx
    mov [rax + 16], rdx
    ret

; The table of blocks made one of rdi entries (r8 1: without the heap's
; blocks, which are freed).
__l2_hp_retable:
    push rdi
    push r8
    call __l2_hp_table
    pop r8
    pop rdi
    test rax, rax
    jz .done
    push r14
    push r15
    push rdi
    push rax
    mov r14, [rel __l2_hp_live]
    mov r15, [rel __l2_hp_live_mask]
    inc r15
    mov [rel __l2_hp_live], rax
    dec rdi
    mov [rel __l2_hp_live_mask], rdi
    mov qword [rel __l2_hp_live_n], 0
    lea rcx, [r15 + r15 * 2]
    push r14
    push rcx
.entry:
    mov rdi, [r14]
    test rdi, rdi
    jz .next
    mov rsi, [r14 + 8]
    mov rdx, [r14 + 16]
    add rdx, rbx
    test r8, r8
    jz .keep
    cmp byte [rdx + 12], 1
    jne .keep
    call __l2_hp_freed
    jmp .next
.keep:
    mov r9, [rel __l2_hp_live]
    mov r10, [rel __l2_hp_live_mask]
    call __l2_hp_put_in
.next:
    add r14, 24
    dec r15
    jnz .entry
    pop rsi
    shl rsi, 3
    pop rdi
    mov eax, 11
    syscall
    pop rax
    pop rdi
    pop r15
    pop r14
.done:
    ret

; All blocks of the heap freed.
__l2_hp_clear:
    mov rdi, [rel __l2_hp_live_mask]
    inc rdi
    mov r8d, 1
    jmp __l2_hp_retable

; rsi bytes of the record rdx not in use any more, a block's.
__l2_hp_freed:
    inc qword [rdx + 32]
    dec qword [rbx + 48]
__l2_hp_less:
    mov rax, [rbx + 64]
    cmp [rdx + 56], rax
    je .noted
    mov [rdx + 56], rax
    mov rcx, [rdx + 24]
    sub rcx, [rdx + 40]
    mov [rdx + 48], rcx
.noted:
    add [rdx + 40], rsi
    sub [rbx + 40], rsi
    ret

; The block at rdi freed, or the first rsi bytes of a mapping (0: all).
__l2_hp_free:
    mov r9, [rel __l2_hp_live]
    mov r10, [rel __l2_hp_live_mask]
    mov rcx, 0x9E3779B97F4A7C15
    mov r11, rcx
    imul rcx, rdi
    shr rcx, 32
    and rcx, r10
.probe:
    lea rax, [rcx + rcx * 2]
    lea rax, [r9 + rax * 8]
    mov rdx, [rax]
    test rdx, rdx
    jz .none
    cmp rdx, rdi
    je .found
    inc rcx
    and rcx, r10
    jmp .probe
.none:
    ret
.found:
    mov r8, [rax + 8]
    mov rdx, [rax + 16]
    add rdx, rbx
    test rsi, rsi
    jz .whole
    add rsi, 4095
    and rsi, -4096
    cmp rsi, r8
    jae .whole
    ; a part of a mapping: the rest is a block still
    push rdx
    push rax
    push rcx
    call __l2_hp_less
    pop rcx
    pop rax
    call .out
    add rdi, rsi
    sub r8, rsi
    mov rsi, r8
    pop rdx
    jmp __l2_hp_put
.whole:
    mov rsi, r8
    push rcx
    push rax
    call __l2_hp_freed
    pop rax
    pop rcx
    ; the entry at rcx (rax) taken out: those after it that it kept from
    ; their places move up
.out:
    dec qword [rel __l2_hp_live_n]
    mov rdx, rcx
.shift:
    inc rdx
    and rdx, r10
    lea r15, [rdx + rdx * 2]
    lea r15, [r9 + r15 * 8]
    mov r14, [r15]
    test r14, r14
    jz .last
    imul r14, r11
    shr r14, 32
    and r14, r10
    ; (it may move when its place is not after the hole)
    push rdx
    sub rdx, r14
    and rdx, r10
    mov r14, [rsp]
    sub r14, rcx
    and r14, r10
    cmp rdx, r14
    pop rdx
    jb .shift
    mov r14, [r15]
    mov [rax], r14
    mov r14, [r15 + 8]
    mov [rax + 8], r14
    mov r14, [r15 + 16]
    mov [rax + 16], r14
    mov rax, r15
    mov rcx, rdx
    jmp .shift
.last:
    mov qword [rax], 0
    ret

; In a child that a fork made: a file of its own, the records copied with
; only the blocks it has.  rax: below 0 when it cannot be.
__l2_hp_child:
    push rbx
    push r14
    push r15
    mov rbx, [rel __l2_hp_base]
    ; (the parent goes on in its file: the paths are read from there)
    lea rdi, [rel __l2_hp_path]
.end:
    cmp byte [rdi], 0
    je .dot
    inc rdi
    jmp .end
.dot:
    mov byte [rdi], 46
    inc rdi
    push rdi
    mov eax, 39
    syscall
    pop rdi
    mov ecx, 1000000000
.lead:
    xor edx, edx
    push rax
    div rcx
    test eax, eax
    pop rax
    jnz .digits
    push rax
    mov eax, ecx
    xor edx, edx
    mov ecx, 10
    div ecx
    mov ecx, eax
    pop rax
    jmp .lead
.digits:
    xor edx, edx
    div rcx
    add al, 48
    mov [rdi], al
    inc rdi
    push rdx
    mov eax, ecx
    xor edx, edx
    mov ecx, 10
    div ecx
    mov ecx, eax
    pop rax
    test ecx, ecx
    jnz .digits
    mov byte [rdi], 0
    lea rdi, [rel __l2_hp_path]
    mov eax, 87
    syscall
    xor edi, edi
    mov rsi, 0x10000000
    call __l2_hp_file
    test rax, rax
    js .done
    mov r14, rax                ; the new file; rbx: the parent's
    mov ecx, 256
.copy:
    mov rax, [rbx + rcx]
    mov [r14 + rcx], rax
    add rcx, 8
    cmp rcx, [rel __l2_hp_end]
    jb .copy
    mov rdi, rbx
    mov esi, 0x10000000
    mov eax, 11
    syscall
    mov rbx, r14
    ; nothing allocated yet but the blocks it has
    mov ecx, 256
.clear:
    lea rdi, [rbx + rcx + 16]
    push rcx
    mov ecx, 6
    xor eax, eax
    cld
    rep stosq
    pop rcx
    mov eax, [rbx + rcx + 8]
    lea rcx, [rcx + rax * 8 + 64]
    cmp rcx, [rel __l2_hp_end]
    jb .clear
    mov r14, [rel __l2_hp_live]
    mov r15, [rel __l2_hp_live_mask]
    inc r15
.block:
    cmp qword [r14], 0
    je .next
    mov rsi, [r14 + 8]
    mov rdx, [r14 + 16]
    add rdx, rbx
    call __l2_hp_alloc
.next:
    add r14, 24
    dec r15
    jnz .block
    mov eax, 110                ; getppid
    syscall
    mov rdi, rax
    call __l2_hp_header
    mov rax, [rel __l2_hp_mine]
    mov qword [rax], 1
    xor eax, eax
.done:
    pop r15
    pop r14
    pop rbx
    ret

__l2_hp_no:
    db "l2heap.out cannot be written here: the program runs without its profile", 10
section .bss
alignb 16
__l2_hp_cache: resb 65536       ; a place in the code and how far its frame's return address is
__l2_hp_chain: resq 64
__l2_hp_path: resb 4200
alignb 8
__l2_hp_dev: resq 1             ; the file: its device and inode,
__l2_hp_ino: resq 1
__l2_hp_base: resq 1            ; where it is mapped,
__l2_hp_size: resq 1            ; its length
__l2_hp_end: resq 1             ; and where its records end
__l2_hp_mine: resq 1            ; a cell that is 0 in a child after a fork
__l2_hp_index: resq 1           ; the records by their hash (where each is in the file)
__l2_hp_index_mask: resq 1
__l2_hp_index_n: resq 1
__l2_hp_live: resq 1            ; the blocks in use by their address (address, bytes, record)
__l2_hp_live_mask: resq 1
__l2_hp_live_n: resq 1
section .text
}
;

#_hook-cells [* | event] -> [*]
# program.parsed: the hook's cells, in a program without mem.sl (whose own
# they are).
word _hook-cells
    drop
    # (without `not`, which such a program may not have)
    "_hp_new" ct-definition-exists? if else
        "alignb 8\n__l2_hp_hook: resq 1\n__l2_hp_lock: resq 1" ct-output-append-bss
    end
end
compile-only

#plugin-init [*] -> [*]
word plugin-init
    ct-program-call-lines
    "_begin" ct-program-at-start
    "program.parsed" "_hook-cells" nil ct-event-subscribe drop
end
compile-only
