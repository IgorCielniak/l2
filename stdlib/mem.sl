import stdlib.sl

# The out-of-memory handler: a global holding a word pointer ([*] -> [*]) or 0.  When alloc,
# realloc, halloc or hrealloc cannot get memory, the word is called first (to free something,
# say); if it returns, the allocation is tried once more, and on a second failure the program
# ends.  Set it with `&word oom_handler!`.
word __oom_data "align 8\noom_handler_global: dq 0" ct-output-append-data end
immediate compile-only
__oom_data

#oom_handler [*] -> [* | addr]
# The handler's cell.
:asm oom_handler {
    lea rax, [rel oom_handler_global]
    sub r12, 8
    mov [r12], rax
}
;

#oom_handler! [* | handler] -> [*]
# Sets the handler (a word pointer, or 0 for none).
:asm oom_handler! {
    mov rax, [r12]
    add r12, 8
    mov [rel oom_handler_global], rax
}
;

#_oom_die [*, size, name | len] -> [*]
# Prints "out of memory: SIZE bytes in NAME" to standard error and ends the process with status 1.
:asm _oom_die {
    mov rcx, [r12]         ; name length
    mov rsi, [r12 + 8]     ; name
    mov r8, [r12 + 16]     ; size
    add r12, 24
    sub rsp, 192
    mov rdi, rsp
    mov rax, 0x6d20666f2074756f
    mov [rdi], rax
    mov rax, 0x203a79726f6d656d
    mov [rdi + 7], rax
    add rdi, 15
    lea r9, [rsp + 160]    ; the digits go backward from here
    mov r10, r9
    mov r11, r8
    test r11, r11
    jns .pos
    neg r11
.pos:
    mov rbx, 10
.dig:
    mov rax, r11
    xor edx, edx
    div rbx
    mov r11, rax
    add dl, 48
    dec r9
    mov [r9], dl
    test r11, r11
    jnz .dig
    test r8, r8
    jns .unsigned
    mov byte [rdi], 45
    inc rdi
.unsigned:
    mov rdx, rsi           ; the name
    mov rsi, r9
    mov rax, rcx           ; name length, kept
    mov rcx, r10
    sub rcx, r9
    rep movsb
    mov rcx, rax
    mov rax, 0x6920736574796220
    mov [rdi], rax
    mov word [rdi + 8], 0x206e
    add rdi, 10
    cmp rcx, 24
    jbe .name
    mov rcx, 24
.name:
    mov rsi, rdx
    rep movsb
    mov byte [rdi], 10
    inc rdi
    mov rsi, rsp
    sub rdi, rsp
    mov rdx, rdi
    mov rax, 1             ; syscall: write
    mov rdi, 2
    syscall
    mov rax, 231           ; syscall: exit_group
    mov rdi, 1
    syscall
}
;
noreturn

#try_alloc [* | size] -> [* | addr]
# size bytes of fresh zeroed memory (an anonymous mapping), or -errno; never ends the program.
word try_alloc
    0      # addr hint (NULL)
    swap   # size
    3      # prot (PROT_READ | PROT_WRITE)
    34     # flags (MAP_PRIVATE | MAP_ANON)
    -1     # fd
    0      # offset
    mmap
end

#_oom_call [*] -> [*]
# Calls the out-of-memory handler, when one is set.
word _oom_call
    oom_handler @ dup if call else drop end
end

#__alloc_failed [*, size | result] -> [* | addr]
word __alloc_failed
    over 0 <= if nip ret end       # no bytes asked: the error, as before
    drop
    _oom_call
    dup try_alloc
    dup 0 < if drop "alloc" _oom_die else nip end
end

#map_alloc [* | size] -> [* | addr]
# size bytes of fresh zeroed memory (an anonymous mapping); free them with size map_free.  When
# none can be had the out-of-memory handler is called, if one is set, and the mapping tried
# again; then the program ends with a message on standard error (try_alloc returns -errno
# instead).
word map_alloc
    dup
    0      # addr hint (NULL)
    swap   # size
    3      # prot (PROT_READ | PROT_WRITE)
    34     # flags (MAP_PRIVATE | MAP_ANON)
    -1     # fd
    0      # offset
    mmap
    dup 0 < if __alloc_failed else nip end
end

#map_free [*, addr | size] -> [*]
# Releases memory map_alloc gave (the same size).
word map_free
    munmap drop
end

# alloc, free and realloc are map_alloc's, map_free's and map_realloc's, but in an
# arena-scope whose arena takes them (arena.sl's arena_redirect): the thread block's
# cell 32 is the innermost arena-scope's record, whose cells 16, 24 and 32 are then the
# words that do (0: not taken).

#alloc [* | size] -> [* | addr]
# size bytes of zeroed memory, freed with size free: map_alloc's, or the current arena's in
# an arena-scope that takes alloc (then 8-byte aligned, and gone at the scope's end).
word alloc
    tls 32 + @ dup if 16 + @ dup if call ret end end drop
    dup
    0      # addr hint (NULL)
    swap   # size
    3      # prot (PROT_READ | PROT_WRITE)
    34     # flags (MAP_PRIVATE | MAP_ANON)
    -1     # fd
    0      # offset
    mmap
    dup 0 < if __alloc_failed else nip end
end

#free [*, addr | size] -> [*]
# Releases memory alloc gave (the same size): nothing for memory of an arena-scope's arena.
word free
    tls 32 + @ dup if 24 + @ dup if call ret end end drop
    munmap drop
end

#memcpy [*, dst_addr, src_addr | len] -> [*, dst_addr | len]
# Copies len bytes from src to dst (none for a len of 0 or less).  The
# regions must not overlap; use memmove when they may.
:asm memcpy {
    mov rcx, [r12]         ; len
    mov rsi, [r12 + 8]     ; src
    mov rdi, [r12 + 16]    ; dst
    mov [r12 + 8], rcx     ; len over src: dst stays below it
    add r12, 8
    test rcx, rcx          ; a length of 0 or less: nothing
    jle .done
    ; under 64 bytes: cells, the last one ending at the end (under 8:
    ; two overlapping words, or bytes), not rep movsb, slow to start
    cmp rcx, 64
    jae .rep
    cmp rcx, 8
    jb .under8
    mov r9, [rsi + rcx - 8]
    lea r8, [rcx - 8]
    xor edx, edx
.cells:
    mov rax, [rsi + rdx]
    mov [rdi + rdx], rax
    add rdx, 8
    cmp rdx, r8
    jb .cells
    mov [rdi + rcx - 8], r9
    jmp .done
.under8:
    cmp rcx, 4
    jb .under4
    mov eax, [rsi]
    mov edx, [rsi + rcx - 4]
    mov [rdi], eax
    mov [rdi + rcx - 4], edx
    jmp .done
.under4:
    test rcx, rcx
    jz .done
    movzx eax, byte [rsi]
    movzx edx, byte [rsi + rcx - 1]
    cmp rcx, 2
    jb .one
    movzx r8d, word [rsi]
    mov [rdi], r8w
    mov [rdi + rcx - 1], dl
    jmp .done
.one:
    mov [rdi], al
    jmp .done
.rep:
    rep movsb
.done:
}
;

#memmove [*, dst_addr, src_addr | len] -> [*]
# Copies len bytes from src to dst; the regions may overlap (a len of 0 or
# less copies nothing).
:asm memmove {
    mov rcx, [r12]         ; len
    mov rsi, [r12 + 8]     ; src
    mov rdi, [r12 + 16]    ; dst
    add r12, 24
    test rcx, rcx          ; a length of 0 or less: nothing
    jle .done
    ; up to 32 bytes: every word read before one is written (so the
    ; regions may overlap), not rep movsb, slow to start
    cmp rcx, 32
    ja .long
    cmp rcx, 16
    jb .under16
    mov rax, [rsi]
    mov rdx, [rsi + 8]
    mov r8, [rsi + rcx - 16]
    mov r9, [rsi + rcx - 8]
    mov [rdi], rax
    mov [rdi + 8], rdx
    mov [rdi + rcx - 16], r8
    mov [rdi + rcx - 8], r9
    jmp .done
.under16:
    cmp rcx, 8
    jb .under8
    mov rax, [rsi]
    mov rdx, [rsi + rcx - 8]
    mov [rdi], rax
    mov [rdi + rcx - 8], rdx
    jmp .done
.under8:
    cmp rcx, 4
    jb .under4
    mov eax, [rsi]
    mov edx, [rsi + rcx - 4]
    mov [rdi], eax
    mov [rdi + rcx - 4], edx
    jmp .done
.under4:
    test rcx, rcx
    jz .done
    movzx eax, byte [rsi]
    movzx edx, byte [rsi + rcx - 1]
    cmp rcx, 2
    jb .one
    movzx r8d, word [rsi]
    mov [rdi], r8w
    mov [rdi + rcx - 1], dl
    jmp .done
.one:
    mov [rdi], al
    jmp .done
.long:
    ; under 64 bytes a forward copy may make (dst - src, unsigned, at least
    ; len: below src or past the source), cells: the last one read first
    ; (from 64 rep movsb is as fast)
    cmp rcx, 64
    jae .rep
    mov rax, rdi
    sub rax, rsi
    cmp rax, rcx
    jb .rep
    mov r9, [rsi + rcx - 8]
    lea r8, [rcx - 8]
    xor edx, edx
.cells:
    mov rax, [rsi + rdx]
    mov [rdi + rdx], rax
    add rdx, 8
    cmp rdx, r8
    jb .cells
    mov [rdi + rcx - 8], r9
    jmp .done
.rep:
    cmp rdi, rsi
    jbe .forward           ; dst at or below src: a forward copy is safe
    lea rax, [rsi + rcx]
    cmp rdi, rax
    jae .forward           ; no overlap
    lea rsi, [rsi + rcx - 1]
    lea rdi, [rdi + rcx - 1]
    std                    ; copy from the last byte down
    rep movsb
    cld
    jmp .done
.forward:
    rep movsb
.done:
}
;

#memcmp [*, a_addr, b_addr | len] -> [* | n]
# Compares len bytes (as unsigned bytes): 0 when they are equal, else the
# difference of the first bytes that differ (negative when a sorts first).
# (a cell at a time, the last one ending at the end; under 8 bytes, bytes)
:asm memcmp {
    mov rcx, [r12]         ; len
    mov rdi, [r12 + 8]     ; b
    mov rsi, [r12 + 16]    ; a
    add r12, 16
    xor eax, eax
    test rcx, rcx          ; (a length of 0 or less: equal)
    jle .done
    cmp rcx, 8
    jb .bytes
    lea rdx, [rcx - 8]     ; the last cell's offset
    xor r8d, r8d
.cells:
    mov rax, [rsi + r8]
    mov r9, [rdi + r8]
    cmp rax, r9
    jne .cell_differs
    add r8, 8
    cmp r8, rdx
    jb .cells
    mov r8, rdx
    mov rax, [rsi + r8]
    mov r9, [rdi + r8]
    cmp rax, r9
    jne .cell_differs
    xor eax, eax
    jmp .done
.cell_differs:
    xor r9, rax
    bsf r9, r9
    shr r9, 3
    add r8, r9
    movzx eax, byte [rsi + r8]
    movzx edx, byte [rdi + r8]
    sub rax, rdx
    jmp .done
.bytes:
    test rcx, rcx
    jz .done
.byte:
    movzx eax, byte [rsi]
    movzx edx, byte [rdi]
    sub rax, rdx
    jne .done
    inc rsi
    inc rdi
    dec rcx
    jnz .byte
.done:
    mov [r12], rax
}
;

#memeq [*, a_addr, b_addr | len] -> [* | flag]
# 1 when the len bytes at a and b are the same.
# (a cell at a time, the last one ending at the end; under 8 bytes, bytes)
:asm memeq {
    mov rcx, [r12]         ; len
    mov rdi, [r12 + 8]     ; b
    mov rsi, [r12 + 16]    ; a
    add r12, 16
    test rcx, rcx          ; (a length of 0 or less: equal)
    jle .same
    cmp rcx, 8
    jb .bytes
    lea rdx, [rcx - 8]     ; the last cell's offset
    xor r8d, r8d
.cells:
    mov rax, [rsi + r8]
    cmp rax, [rdi + r8]
    jne .differ
    add r8, 8
    cmp r8, rdx
    jb .cells
    mov rax, [rsi + rdx]
    cmp rax, [rdi + rdx]
    jne .differ
    jmp .same
.bytes:
    test rcx, rcx
    jz .same
.byte:
    movzx eax, byte [rsi]
    cmp al, [rdi]
    jne .differ
    inc rsi
    inc rdi
    dec rcx
    jnz .byte
.same:
    mov qword [r12], 1
    jmp .done
.differ:
    mov qword [r12], 0
.done:
}
;


#memset_bytes [*, addr, len | value] -> [*]
# Sets len bytes at addr to the low byte of value (none for a len of 0 or
# less).
:asm memset_bytes {
    mov rax, [r12]         ; value
    mov rcx, [r12 + 8]     ; len
    mov rdi, [r12 + 16]    ; addr
    add r12, 24
    test rcx, rcx          ; a length of 0 or less: nothing
    jle .done
    ; under 256 bytes: cells of the byte repeated (rep stosb is slow to
    ; start), four at a time from 32, the last ones ending at the end;
    ; fewer than 8: bytes
    cmp rcx, 256
    jae .rep
    cmp rcx, 8
    jb .under8
    movzx eax, al
    mov rdx, 0x0101010101010101
    imul rax, rdx
    cmp rcx, 32
    jb .small
    lea rdx, [rdi + rcx - 32]
.blocks:
    mov [rdi], rax
    mov [rdi + 8], rax
    mov [rdi + 16], rax
    mov [rdi + 24], rax
    add rdi, 32
    cmp rdi, rdx
    jb .blocks
    mov [rdx], rax
    mov [rdx + 8], rax
    mov [rdx + 16], rax
    mov [rdx + 24], rax
    jmp .done
.small:
    lea rdx, [rdi + rcx - 8]
.cells:
    mov [rdi], rax
    add rdi, 8
    cmp rdi, rdx
    jb .cells
    mov [rdx], rax
    jmp .done
.under8:
    test rcx, rcx
    jz .done
.bytes:
    mov [rdi], al
    inc rdi
    dec rcx
    jnz .bytes
    jmp .done
.rep:
    rep stosb
.done:
}
;

#memset [*, addr, len | value] -> [*]
# Sets len bytes at addr to the low byte of value (the same as
# memset_bytes; unlike C's memset it takes addr, len, value in that order and
# gives nothing back).
word memset memset_bytes end

#memzero [*, addr | len] -> [*]
# Sets len bytes at addr to 0.
word memzero 0 memset_bytes end

# for qword values, for byte by byte dumping see memdump_bytes
#memdump [*, addr | len] -> [* | addr]
word memdump
    for
        dup @ puti cr 8 +
    end
end

#memdump_bytes [*, addr | len] -> [* | addr]
# Prints the len bytes at addr in decimal, one per line; leaves addr + len.
word memdump_bytes
    for
        dup c@ puti cr 1 +
    end
end

#_mremap [*, addr, old_len, new_len | flags] -> [* | new_addr]
# The mremap system call (no fixed address): the mapping's address, or a negative errno.
:asm _mremap {
    mov r10, [r12]         ; flags
    mov rdx, [r12 + 8]     ; new_len
    mov rsi, [r12 + 16]    ; old_len
    mov rdi, [r12 + 24]    ; addr
    add r12, 24
    xor r8, r8
    mov rax, 25            ; syscall: mremap
    syscall
    mov [r12], rax
}
;

#__realloc_failed [*, addr, old_len | new_len] -> [* | new_addr]
# realloc's mremap failed: the out-of-memory handler, one more try, then the end.
word __realloc_failed
    _oom_call
    with addr old new in
        addr @ old @ new @ 1 _mremap
        dup 0 < if drop new @ "realloc" _oom_die end
    end
end

#map_realloc [*, addr, old_len | new_len] -> [* | new_addr]
# A block of new_len bytes holding the old one's first bytes (as many as both have; old_len
# bytes at addr, from map_alloc: the mapping is resized with mremap, moved when it must be, and
# its new bytes are 0); the old block is gone.  Memory that cannot be had is as in map_alloc.
word map_realloc
    with addr old new in
        addr @ 0 > old @ 0 > and new @ 0 > and if
            addr @ old @ new @ 1 _mremap     # MREMAP_MAYMOVE
            dup 0 < if drop addr @ old @ new @ __realloc_failed end
            # a shrink keeps the rest of its last page: zeroed, for a later growth
            new @ old @ < if dup new @ + new @ neg 4095 band memzero end
        else
            new @ map_alloc
            dup addr @ old @ new @ min memcpy 2drop
            addr @ old @ map_free
        end
    end
end

#realloc [*, addr, old_len | new_len] -> [* | new_addr]
# map_realloc for alloc's memory; in an arena-scope that takes alloc, a block of the arena
# (the old one's bytes copied, the new ones 0) when the old one is the arena's or new.
word realloc
    tls 32 + @ dup if 32 + @ dup if call ret end end drop
    with addr old new in
        addr @ 0 > old @ 0 > and new @ 0 > and if
            addr @ old @ new @ 1 _mremap     # MREMAP_MAYMOVE
            dup 0 < if drop addr @ old @ new @ __realloc_failed end
            # a shrink keeps the rest of its last page: zeroed, for a later growth
            new @ old @ < if dup new @ + new @ neg 4095 band memzero end
        else
            new @ alloc
            dup addr @ old @ new @ min memcpy 2drop
            addr @ old @ free
        end
    end
end

#get_stack_top [*] -> [* | r12]
# The data stack pointer (r12) as it was before this push (eval_env's argument).
:asm get_stack_top {
    mov rax, r12
    sub r12, 8
    mov [r12], rax
}
;

#native_stack_pointer [*] -> [* | rsp]
# The native (C) stack pointer, rsp.
:asm native_stack_pointer {
    mov rax, rsp
    sub r12, 8
    mov [r12], rax
}
;

#brk_current [*] -> [* | brk]
# The program break (brk(0)).
:asm brk_current {
    xor rdi, rdi
    mov rax, 12
    syscall
    sub r12, 8
    mov [r12], rax
}
;

#stack_soft_limit_bytes [*] -> [* | bytes]
# The data stack's capacity (dstack..dstack_top; a thread's own).
:asm stack_soft_limit_bytes {
    lea rbx, [rel dstack]
    lea rax, [rel dstack_top]
    cmp qword [rel l2_tls_on], 0
    je .main
    mov rbx, [gs:32]            ; the thread's
    mov rax, [gs:24]
.main:
    sub rax, rbx
    sub r12, 8
    mov [r12], rax
}
;

#native_stack_soft_limit_bytes [*] -> [* | bytes] || [* | neg_errno]
# The soft limit of the native stack's size (getrlimit RLIMIT_STACK): -1 for no limit
# (RLIM_INFINITY, not an error: getrlimit has no EPERM), or a negative errno below -1.
:asm native_stack_soft_limit_bytes {
    sub rsp, 16
    mov rax, 97             ; getrlimit
    mov rdi, 3              ; RLIMIT_STACK
    mov rsi, rsp
    syscall
    cmp rax, 0
    jl .rlim_fail
    mov rax, [rsp]
    add rsp, 16
    sub r12, 8
    mov [r12], rax
    ret
.rlim_fail:
    add rsp, 16
    sub r12, 8
    mov [r12], rax
}
;

#stack_bounds [*] -> [*, low | high]
# The lowest address and the top of the data stack the code runs on: the
# thread's own (dstack .. dstack_top, a thread's from threads.sl), or the
# ones stack_bounds_set gave (a coroutine's stack).  depth and
# is_stack_addr? measure the same stack.
:asm stack_bounds {
    lea rsi, [rel __tls_main]
    cmp qword [rel l2_tls_on], 0
    je .blk
    mov rsi, [gs:8]
.blk:
    mov rcx, [rsi + 49408]      ; a stack of a coroutine's (TLS_DSTACK)
    mov rdx, [rsi + 49416]
    test rdx, rdx
    jnz .have
    lea rcx, [rel dstack]       ; else the thread's
    lea rdx, [rel dstack_top]
    cmp qword [rel l2_tls_on], 0
    je .have
    mov rcx, [gs:32]
    mov rdx, [gs:24]
.have:
    sub r12, 16
    mov [r12 + 8], rcx
    mov [r12], rdx
}
;

#stack_bounds_set [*, low | high] -> [*]
# The data stack the code runs on from now on, for depth, stack_bounds
# and is_stack_addr?: a library that runs code on a data stack of its own
# (a coroutine's, a generator's, a task's) sets it when it switches to that
# stack and sets back what stack_bounds gave before when it switches back;
# 0 0 is the thread's own.  The bounds are the thread's (in its block,
# core.sl's tls, at TLS_DSTACK).
word stack_bounds_set
    tls TLS_DSTACK + with b in b @ 8 + swap ! b @ swap ! end
end

#native_stack_bounds_estimate [*] -> [*, low | high]
# An estimate of the native stack's range: rsp minus its soft limit (0 when unlimited) and rsp; 0 0 when
# the limit cannot be read.
:asm native_stack_bounds_estimate {
    mov r15, rsp
    sub rsp, 16
    mov rax, 97
    mov rdi, 3
    mov rsi, rsp
    syscall
    cmp rax, 0
    jl .fail

    mov rcx, [rsp]          ; soft stack limit
    add rsp, 16
    mov rdx, r15            ; high
    cmp rcx, -1             ; RLIM_INFINITY => unknown low bound
    je .infinite
    mov rax, rdx
    sub rax, rcx            ; low estimate = high - soft_limit
    jmp .push

.infinite:
    xor rax, rax
    jmp .push

.fail:
    add rsp, 16
    xor rax, rax
    xor rdx, rdx

.push:
    sub r12, 8
    mov [r12], rax
    sub r12, 8
    mov [r12], rdx
}
;

#is_stack_addr? [* | addr] -> [* | flag]
# Exact check against the running thread's data stack (its end included:
# the stack pointer of an empty stack).
:asm is_stack_addr? {
    mov rbx, [r12]          ; addr
    add r12, 8

    lea rsi, [rel __tls_main]
    cmp qword [rel l2_tls_on], 0
    je .blk
    mov rsi, [gs:8]
.blk:
    mov rcx, [rsi + 49408]      ; a stack of a coroutine's (TLS_DSTACK)
    mov rdx, [rsi + 49416]
    test rdx, rdx
    jnz .have
    lea rcx, [rel dstack]       ; else the thread's
    lea rdx, [rel dstack_top]
    cmp qword [rel l2_tls_on], 0
    je .have
    mov rcx, [gs:32]
    mov rdx, [gs:24]
.have:

    cmp rbx, rcx
    jb .false
    cmp rbx, rdx            ; dstack_top too: an empty stack's pointer
    ja .false

    sub r12, 8
    mov qword [r12], 1
    ret

.false:
    sub r12, 8
    mov qword [r12], 0
}
;

#_native_stack_top [*] -> [* | addr]
# The end of the native stack's mapping: the page boundary after the last of the strings the
# kernel put above the initial stack pointer (the arguments, the environment, the program's
# path).
:asm _native_stack_top {
    extern sys_argv
    mov rdi, [rel sys_argv]
    xor r9, r9              ; 0: argv, 1: the environment, 2: auxv
    xor r8, r8              ; the highest end of a string
.next:
    mov rdx, [rdi]
    add rdi, 8
    test rdx, rdx
    jnz .scan
    inc r9
    cmp r9, 2
    jb .next
.aux:
    mov rax, [rdi]
    test rax, rax
    jz .done
    mov rdx, [rdi + 8]
    add rdi, 16
    cmp rax, 31             ; AT_EXECFN: the program's path
    jne .aux
.scan:
    cmp byte [rdx], 0
    je .end
    inc rdx
    jmp .scan
.end:
    inc rdx
    cmp rdx, r8
    jbe .more
    mov r8, rdx
.more:
    cmp r9, 2
    jae .aux
    jmp .next
.done:
    lea rax, [r8 + 4095]
    and rax, -4096
    sub r12, 8
    mov [r12], rax
}
;

#is_native_stack_addr? [* | addr] -> [* | flag]
# 1 if addr is on the native stack: from the stack pointer (no limit, RLIM_INFINITY) or
# the top minus the RLIMIT_STACK soft limit, up to the end of the stack's mapping; so the
# frames of the callers and the argument and environment strings count.  Best-effort: the
# lower bound is an estimate.
word is_native_stack_addr?
    with addr in
        _native_stack_top
        native_stack_soft_limit_bytes
        dup -1 == if drop native_stack_pointer
        elif dup 0 < if 2drop 0 ret
        else over swap - end
        with top low in
            addr @ low @ >= addr @ top @ < and
        end
    end
end

#is_brk_heap_addr? [* | addr] -> [* | flag]
# 1 if addr is in the brk heap (from the program's end to the current break), else 0.
:asm is_brk_heap_addr? {
    mov rbx, [r12]
    add r12, 8

    ; brk(0) -> current program break
    xor rdi, rdi
    mov rax, 12
    syscall
    mov r14, rax

    ; Place the floor above the runtime .bss area so data/return stacks and
    ; static buffers are not misclassified as brk-heap addresses.
    lea r15, [rel list_capture_stack]
    add r15, 8192             ; list_capture_stack: resq 1024

    cmp rbx, r15
    jb .false
    cmp rbx, r14
    jae .false

    sub r12, 8
    mov qword [r12], 1
    ret

.false:
    sub r12, 8
    mov qword [r12], 0
}
;

#is_mmap_addr? [* | addr] -> [* | flag]
# 1 if addr is above the program break and on neither stack (mapped memory), else 0.
word is_mmap_addr?
    dup is_stack_addr? if
        drop 0
    else
        dup is_native_stack_addr? if
            drop 0
        else
            dup is_brk_heap_addr? if
                drop 0
            else
                brk_current >=
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  C-style strings and bytes
# ---------------------------------------------------------------------------

#strlen [* | addr] -> [* | len]
# The length of the NUL-terminated string at addr.
:asm strlen {
    mov rsi, [r12]
    mov rdi, rsi
.bytes:
    test dil, 7
    jz .words
    cmp byte [rdi], 0
    je .done
    inc rdi
    jmp .bytes
.words:                         ; eight bytes at a time, aligned (no page is crossed)
    mov rax, [rdi]
    mov rdx, rax
    mov rcx, 0x0101010101010101
    sub rdx, rcx
    not rax
    and rdx, rax
    mov rcx, 0x8080808080808080
    and rdx, rcx
    jnz .found
    add rdi, 8
    jmp .words
.found:
    bsf rdx, rdx
    shr edx, 3
    add rdi, rdx
.done:
    sub rdi, rsi
    mov [r12], rdi
}
;

#streq [*, addr, len, addr | len] -> [* | flag]
# 1 when both strings have the same length and bytes.
word streq
    dup 3 pick != if 2drop 2drop 0 ret end
    >r nip r> memeq
end

#strcmp [*, addr, len, addr | len] -> [* | n]
# Compares two strings byte by byte (as unsigned bytes), like C's strcmp:
# negative when the first sorts before the second, 0 when they are equal,
# positive otherwise.  A string sorts before a longer one it is a prefix of.
word strcmp
    with a alen b blen in
        a @ b @ alen @ blen @ min memcmp
        dup 0 == if drop alen @ blen @ - end
    end
end

#index_of_byte [*, addr, len | byte] -> [* | index]
# The index of the first occurrence of the byte in the string, or -1 (also
# for a value that is not a byte, 0 to 255).
:asm index_of_byte {
    mov rax, [r12]          ; byte
    mov rcx, [r12 + 8]      ; len
    mov rdi, [r12 + 16]     ; addr
    add r12, 16
    cmp rax, 255
    ja .none                ; not a byte value: never found
    test rcx, rcx
    jle .none
    mov rsi, rdi
    repne scasb             ; stops past the first match
    jne .none
    sub rdi, rsi
    dec rdi
    mov [r12], rdi
    jmp .done
.none:
    mov qword [r12], -1
.done:
}
;

#last_index_of_byte [*, addr, len | byte] -> [* | index]
# The index of the last occurrence of the byte in the string, or -1.
:asm last_index_of_byte {
    mov rax, [r12]          ; byte
    mov rcx, [r12 + 8]      ; len
    mov rdi, [r12 + 16]     ; addr
    add r12, 16
    cmp rax, 255
    ja .none
    test rcx, rcx
    jle .none
    lea rdi, [rdi + rcx - 1]
    std
    repne scasb             ; stops one before the match
    cld
    jne .none
    mov [r12], rcx          ; the count left is the match's index
    jmp .done
.none:
    mov qword [r12], -1
.done:
}
;

# ---------------------------------------------------------------------------
#  Cells and byte order
# ---------------------------------------------------------------------------

#cells_swap [*, p | q] -> [*]
# Swaps the cells at addresses p and q.
:asm cells_swap {
    mov rax, [r12]
    mov rdx, [r12 + 8]
    add r12, 16
    mov rcx, [rax]
    mov rsi, [rdx]
    mov [rax], rsi
    mov [rdx], rcx
}
;

#be16@ [* | addr] -> [* | x]
# The big-endian 16-bit value at addr (zero-extended).
word be16@ dup c@ 8 shl swap 1 + c@ bor end

#be16! [*, addr | x] -> [*]
# Stores the low 16 bits of x at addr, big-endian.
word be16! 2dup 8 shr c! swap 1 + swap c! end

#be32@ [* | addr] -> [* | x]
# The big-endian 32-bit value at addr (zero-extended).
:asm be32@ {
    mov rax, [r12]
    mov eax, [rax]
    bswap eax
    mov [r12], rax
}
;

#be32! [*, addr | x] -> [*]
# Stores the low 32 bits of x at addr, big-endian.
:asm be32! {
    mov rax, [r12]
    mov rdi, [r12 + 8]
    add r12, 16
    bswap eax
    mov [rdi], eax
}
;

#be64@ [* | addr] -> [* | x]
# The big-endian 64-bit value at addr.
:asm be64@ {
    mov rax, [r12]
    mov rax, [rax]
    bswap rax
    mov [r12], rax
}
;

#be64! [*, addr | x] -> [*]
# Stores x at addr, big-endian.
:asm be64! {
    mov rax, [r12]
    mov rdi, [r12 + 8]
    add r12, 16
    bswap rax
    mov [rdi], rax
}
;

# ---------------------------------------------------------------------------
#  Sized loads and stores (little-endian, as the machine)
# ---------------------------------------------------------------------------

#u16@ [* | addr] -> [* | x]
# The 16-bit value at addr, zero-extended.
:asm u16@ {
    mov rax, [r12]
    movzx eax, word [rax]
    mov [r12], rax
}
;

#i16@ [* | addr] -> [* | x]
# The 16-bit value at addr, sign-extended.
:asm i16@ {
    mov rax, [r12]
    movsx rax, word [rax]
    mov [r12], rax
}
;

#u32@ [* | addr] -> [* | x]
# The 32-bit value at addr, zero-extended.
:asm u32@ {
    mov rax, [r12]
    mov eax, dword [rax]
    mov [r12], rax
}
;

#i32@ [* | addr] -> [* | x]
# The 32-bit value at addr, sign-extended.
:asm i32@ {
    mov rax, [r12]
    movsxd rax, dword [rax]
    mov [r12], rax
}
;

#i8@ [* | addr] -> [* | x]
# The byte at addr, sign-extended (c@ zero-extends).
:asm i8@ {
    mov rax, [r12]
    movsx rax, byte [rax]
    mov [r12], rax
}
;

#u16! [*, addr | x] -> [*]
# Stores the low 16 bits of x at addr.
:asm u16! {
    mov rax, [r12]
    mov rdx, [r12 + 8]
    add r12, 16
    mov [rdx], ax
}
;

#u32! [*, addr | x] -> [*]
# Stores the low 32 bits of x at addr.
:asm u32! {
    mov rax, [r12]
    mov rdx, [r12 + 8]
    add r12, 16
    mov [rdx], eax
}
;

#f32@ [* | addr] -> [* | x]
# The 32-bit float at addr, as a double (L2's floats are doubles).
:asm f32@ {
    mov rax, [r12]
    cvtss2sd xmm0, dword [rax]
    movq [r12], xmm0
}
;

#f32! [*, addr | x] -> [*]
# Stores the double x at addr as a 32-bit float (rounded to nearest).
:asm f32! {
    mov rdx, [r12 + 8]
    cvtsd2ss xmm0, qword [r12]
    add r12, 16
    movd dword [rdx], xmm0
}
;

#sext8 [* | x] -> [* | y]
# The low 8 bits of x, sign-extended.
:asm sext8 {
    movsx rax, byte [r12]
    mov [r12], rax
}
;

#sext16 [* | x] -> [* | y]
# The low 16 bits of x, sign-extended.
:asm sext16 {
    movsx rax, word [r12]
    mov [r12], rax
}
;

#sext32 [* | x] -> [* | y]
# The low 32 bits of x, sign-extended.
:asm sext32 {
    movsxd rax, dword [r12]
    mov [r12], rax
}
;

#zext32 [* | x] -> [* | y]
# The low 32 bits of x, zero-extended (x & 0xffffffff).
:asm zext32 {
    mov eax, dword [r12]
    mov [r12], rax
}
;

# ---------------------------------------------------------------------------
#  Digits
# ---------------------------------------------------------------------------

#hex_char [* | value] -> [* | byte]
# The lowercase hexadecimal digit of 0 .. 15 (and the letters on to z for
# 16 .. 35).
word hex_char dup 10 < if 48 + else 87 + end end

#hex_digit_value [* | byte] -> [* | value]
# The value of a hexadecimal digit (0-9, a-f, A-F), or -1 for any other
# byte.
word hex_digit_value
    dup 48 - dup 10 u< if nip ret end
    drop 32 bor 97 - dup 6 u< if 10 + else drop -1 end
end

#uint>buf [*, buf, n, base | width] -> [* | end]
# Writes the unsigned n in base (2 to 36, lowercase letters) at buf, with
# zeros before it up to width digits (64 at most), and gives the address
# after the last digit.
word uint>buf
    with buf n base width in
        1 n @ while dup base @ u>= do base @ u/ swap 1 + swap end drop
        width @ 64 min max
        with count in
            buf @ count @ + n @
            count @ for
                swap 1 - swap
                dup base @ u% dup 10 < if 48 + else 87 + end
                2 pick swap c!
                base @ u/
            end
            2drop
            buf @ count @ +
        end
    end
end
