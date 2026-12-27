import stdlib.sl

# The out-of-memory handler: a global holding a word pointer ([*] -> [*]) or 0.  When alloc,
# realloc, halloc or hrealloc cannot get memory, the word is called first (to free something,
# say); if it returns, the allocation is tried once more, and on a second failure the program
# ends.  Set it with `&word oom_handler!`.
word __oom_data "align 8\noom_handler_global: dq 0" ct-output-append-data end
immediate compile-only
__oom_data

#oom_handler [*] -> [* | addr:ptr]
# The handler's cell.
:asm oom_handler [*] -> [* | addr:ptr:rax] { lea rax, [rel oom_handler_global] }
;

#oom_handler! [* | handler:WordAddr] -> [*]
# Sets the handler (a word pointer, or 0 for none).
:asm oom_handler! [* | handler:ptr:rax] -> [*] { mov [rel oom_handler_global], rax }
;

#_oom_die [*, size:int, name | len:int] -> [*]
# Prints "out of memory: SIZE bytes in NAME" to standard error and ends the process with status 1.
:asm _oom_die [*, size:int:r8, name:rsi | len:int:rcx] -> [*] {
    sub rsp, 192
    mov rdi, rsp
    mov rax, 0x6d20666f2074756f
    mov [rdi], rax
    mov rax, 0x203a79726f6d656d
    mov [rdi + 7], rax
    add rdi, 15
    lea r9, [rsp + 160]    ; the digits go backward from here
    mov r11, r8
    test r11, r11
    jns .pos
    neg r11
.pos:
    ; the digits, from the last: rax / 10 with rdx left
    mov r10, 10
.dig:
    mov rax, r11
    xor edx, edx
    div r10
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
    lea rcx, [rsp + 160]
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

ifdef __L2_HEAP_PROFILE
#__hp_reserve [*] -> [*]
# (--heap-profile: the allocators tell plugins/heap.sl of each block; the hook
# is 0 before the program's start, and in code run at compile time)
word __hp_reserve "alignb 8\n__l2_hp_hook: resq 1\n__l2_hp_lock: resq 1" ct-output-append-bss end
immediate compile-only
__hp_reserve

#__hp_hook [*] -> [* | hook:ptr]
:asm __hp_hook [*] -> [* | hook:ptr:rax] { mov rax, [rel __l2_hp_hook] }
;

#_hp_busy? [*] -> [* | flag:flag]
# Whether a thread is in the hook.
:asm _hp_busy? [*] -> [* | flag:flag:rax] { mov eax, [rel __l2_hp_lock] }
;

#__hp_call [*, a, b, c, what | hook:ptr] -> [*]
word __hp_call call end noinline

#_hp_tell [*, a, b, c | what:int] -> [*]
word _hp_tell __hp_hook dup if __hp_call else drop 2drop 2drop end end noinline

#_hp_new [*, addr:ptr, size:int | kind:int] -> [*]
# A block allocated: 1 the heap's, 2 a mapping (none for an addr of 0 or below).
word _hp_new 1 _hp_tell end noinline

#_hp_gone [*, addr:ptr | size:int] -> [*]
# The block about to be freed, or the first size bytes of a mapping (0: all).
word _hp_gone 0 2 _hp_tell end noinline

#_hp_count [*, size:int | kind:int] -> [*]
# A piece handed out: 3 an arena's, 4 a pool's, 5 slab's.
word _hp_count 0 -rot 3 _hp_tell end noinline

#_hp_clear [*] -> [*]
# Every block of the heap is freed.
word _hp_clear 0 0 0 4 _hp_tell end noinline

#try_alloc [* | size:int] -> [* | own addr]
# size bytes of fresh zeroed memory (an anonymous mapping), or -errno; never ends the program.
word try_alloc
    dup _try_map
    dup rot 2 _hp_new
end noinline
must-use

#_try_map [* | size:int] -> [* | addr]
# try_alloc, not told of.
word _try_map
elsedef
#try_alloc [* | size:int] -> [* | own addr]
# size bytes of fresh zeroed memory (an anonymous mapping), or -errno; never ends the program.
word try_alloc
endif
    0      # addr hint (NULL)
    swap   # size
    3      # prot (PROT_READ | PROT_WRITE)
    34     # flags (MAP_PRIVATE | MAP_ANON)
    -1     # fd
    0      # offset
    mmap
end
must-use

#_oom_call [*] -> [*]
# Calls the out-of-memory handler, when one is set.
# (noinline: the words that use it keep to registers at -O3 around its call of an address)
word _oom_call
    oom_handler @ dup if call else drop end
end noinline

#__alloc_failed [*, size:int | result] -> [* | addr]
word __alloc_failed
    over 0 <= if nip ret end       # no bytes asked: the error, as before
    drop
    _oom_call
    dup try_alloc
    dup 0 < if drop "alloc" _oom_die else nip end
end

#map_alloc [* | size:int] -> [* | own addr:ptr]
# size bytes of fresh zeroed memory (an anonymous mapping); free them with size map_free.  When
# none can be had the out-of-memory handler is called, if one is set, and the mapping tried
# again; then the program ends with a message on standard error (try_alloc returns -errno
# instead).
word map_alloc
ifdef __L2_HEAP_PROFILE
    dup try_alloc
elsedef
    dup
    0      # addr hint (NULL)
    swap   # size
    3      # prot (PROT_READ | PROT_WRITE)
    34     # flags (MAP_PRIVATE | MAP_ANON)
    -1     # fd
    0      # offset
    mmap
endif
    dup 0 < if __alloc_failed else nip end
end
must-use

#map_free [*, addr:ptr | size:int] -> [*]
# Releases memory map_alloc gave (the same size).
word map_free
ifdef __L2_HEAP_PROFILE
    2dup _hp_gone
endif
    munmap drop
end

# alloc, free and realloc are map_alloc's, map_free's and map_realloc's, but in an
# arena-scope whose arena takes them (arena.sl's arena_redirect): the thread block's
# cell 32 is the innermost arena-scope's record, whose cells 16, 24 and 32 are then the
# words that do (0: not taken).

#__redirect_alloc [*, size:int | w:WordAddr] -> [* | addr:ptr]
# An arena-scope's word called (each a word of its own, not inlined: alloc, free and realloc
# keep to registers at -O3, which a call of an address inside them would not let them).
word __redirect_alloc call end noinline
#__redirect_free [*, addr:ptr, size:int | w:WordAddr] -> [*]
word __redirect_free call end noinline
#__redirect_realloc [*, addr:ptr, old_len:int, new_len:int | w:WordAddr] -> [* | new_addr:ptr]
word __redirect_realloc call end noinline

#alloc [* | size:int] -> [* | own addr:ptr]
# size bytes of zeroed memory, freed with size free: map_alloc's, or the current arena's in
# an arena-scope that takes alloc (then 8-byte aligned, and gone at the scope's end).
word alloc
    tls 32 + @ dup if 16 + @ dup if __redirect_alloc ret end end drop
ifdef __L2_HEAP_PROFILE
    dup try_alloc
elsedef
    dup
    0      # addr hint (NULL)
    swap   # size
    3      # prot (PROT_READ | PROT_WRITE)
    34     # flags (MAP_PRIVATE | MAP_ANON)
    -1     # fd
    0      # offset
    mmap
endif
    dup 0 < if __alloc_failed else nip end
end
must-use

#free [*, addr:ptr | size:int] -> [*]
# Releases memory alloc gave (the same size): nothing for memory of an arena-scope's arena.
word free
    tls 32 + @ dup if 24 + @ dup if __redirect_free ret end end drop
ifdef __L2_HEAP_PROFILE
    2dup _hp_gone
endif
    munmap drop
end

#memcpy [*, dst_addr:ptr, src_addr:ptr | len:int] -> [*, dst_addr:ptr | len:int]
# Copies len bytes from src to dst (none for a len of 0 or less).  The
# regions must not overlap; use memmove when they may.
:asm memcpy [*, dst:ptr:rdi, src:ptr:rsi | len:int:rcx] -> [*, dst:ptr | len2:int:r10] {
    ;checked 480
    mov r10, rcx
    test rcx, rcx          ; a length of 0 or less: nothing
    jle .done
    ; up to 64 bytes: everything is read before anything is written, with
    ; the last block ending at the end
    cmp rcx, 16
    ja .over16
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
.over16:
    cmp rcx, 32
    ja .over32
    movdqu xmm0, [rsi]
    movdqu xmm1, [rsi + rcx - 16]
    movdqu [rdi], xmm0
    movdqu [rdi + rcx - 16], xmm1
    jmp .done
.over32:
    cmp rcx, 64
    ja .long
    movdqu xmm0, [rsi]
    movdqu xmm1, [rsi + 16]
    movdqu xmm2, [rsi + rcx - 32]
    movdqu xmm3, [rsi + rcx - 16]
    movdqu [rdi], xmm0
    movdqu [rdi + 16], xmm1
    movdqu [rdi + rcx - 32], xmm2
    movdqu [rdi + rcx - 16], xmm3
    jmp .done
.long:
    ; 64 bytes a turn, the writes aligned; from 1024 bytes rep movsb is as
    ; fast.  The first 16 bytes and the last 64 are read before the loop and
    ; written after it
    cmp rcx, 1024
    jae .rep
    movdqu xmm8, [rsi]
    movdqu xmm4, [rsi + rcx - 64]
    movdqu xmm5, [rsi + rcx - 48]
    movdqu xmm6, [rsi + rcx - 32]
    movdqu xmm7, [rsi + rcx - 16]
    lea rdx, [rdi + rcx - 64]      ; where the last 64 bytes go
    mov r8, rdi
    lea rax, [rdi + 16]
    and rax, -16
    sub rax, rdi                   ; 1 to 16 bytes to the first aligned write
    add rsi, rax
    add rdi, rax
    cmp rdi, rdx
    jae .tail
.blocks:
    movdqu xmm0, [rsi]
    movdqu xmm1, [rsi + 16]
    movdqu xmm2, [rsi + 32]
    movdqu xmm3, [rsi + 48]
    movdqa [rdi], xmm0
    movdqa [rdi + 16], xmm1
    movdqa [rdi + 32], xmm2
    movdqa [rdi + 48], xmm3
    add rsi, 64
    add rdi, 64
    cmp rdi, rdx
    jb .blocks
.tail:
    movdqu [rdx], xmm4
    movdqu [rdx + 16], xmm5
    movdqu [rdx + 32], xmm6
    movdqu [rdx + 48], xmm7
    movdqu [r8], xmm8
    jmp .done
.rep:
    rep movsb
.done:
}
;

#memmove [*, dst_addr:ptr, src_addr:ptr | len:int] -> [*]
# Copies len bytes from src to dst; the regions may overlap (a len of 0 or
# less copies nothing).
:asm memmove [*, dst:ptr:rdi, src:ptr:rsi | len:int:rcx] -> [*] {
    ;checked 481
    test rcx, rcx          ; a length of 0 or less: nothing
    jle .done
    ; up to 64 bytes: everything is read before anything is written, with
    ; the last block ending at the end
    cmp rcx, 16
    ja .over16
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
.over16:
    cmp rcx, 32
    ja .over32
    movdqu xmm0, [rsi]
    movdqu xmm1, [rsi + rcx - 16]
    movdqu [rdi], xmm0
    movdqu [rdi + rcx - 16], xmm1
    jmp .done
.over32:
    cmp rcx, 64
    ja .long
    movdqu xmm0, [rsi]
    movdqu xmm1, [rsi + 16]
    movdqu xmm2, [rsi + rcx - 32]
    movdqu xmm3, [rsi + rcx - 16]
    movdqu [rdi], xmm0
    movdqu [rdi + 16], xmm1
    movdqu [rdi + rcx - 32], xmm2
    movdqu [rdi + rcx - 16], xmm3
    jmp .done
.long:
    ; a forward copy may be made when dst - src, unsigned, is at least len
    ; (dst below src or past the source)
    mov rax, rdi
    sub rax, rsi
    jz .done
    cmp rax, rcx
    jae .forward
    ; dst inside the source: from the end down, 64 bytes a turn, the
    ; writes aligned.  The last 16 bytes and the first 64 are read before
    ; the loop and written after it
    movdqu xmm8, [rsi + rcx - 16]
    movdqu xmm4, [rsi]
    movdqu xmm5, [rsi + 16]
    movdqu xmm6, [rsi + 32]
    movdqu xmm7, [rsi + 48]
    lea rdx, [rdi + 64]            ; the end of the first 64 bytes' place
    lea r8, [rdi + rcx - 16]
    lea r9, [rdi + rcx]
    add rsi, rcx
    lea rax, [r9 - 1]
    and rax, -16                   ; 1 to 16 bytes below the end
    sub r9, rax
    sub rsi, r9
    mov r9, rax
    cmp r9, rdx
    jbe .head
.down:
    movdqu xmm0, [rsi - 16]
    movdqu xmm1, [rsi - 32]
    movdqu xmm2, [rsi - 48]
    movdqu xmm3, [rsi - 64]
    movdqa [r9 - 16], xmm0
    movdqa [r9 - 32], xmm1
    movdqa [r9 - 48], xmm2
    movdqa [r9 - 64], xmm3
    sub rsi, 64
    sub r9, 64
    cmp r9, rdx
    ja .down
.head:
    movdqu [rdi], xmm4
    movdqu [rdi + 16], xmm5
    movdqu [rdi + 32], xmm6
    movdqu [rdi + 48], xmm7
    movdqu [r8], xmm8
    jmp .done
.forward:
    ; 64 bytes a turn, the writes aligned; from 1024 bytes rep movsb is as
    ; fast.  The first 16 bytes and the last 64 are read before the loop and
    ; written after it
    cmp rcx, 1024
    jae .rep
    movdqu xmm8, [rsi]
    movdqu xmm4, [rsi + rcx - 64]
    movdqu xmm5, [rsi + rcx - 48]
    movdqu xmm6, [rsi + rcx - 32]
    movdqu xmm7, [rsi + rcx - 16]
    lea rdx, [rdi + rcx - 64]      ; where the last 64 bytes go
    mov r8, rdi
    lea rax, [rdi + 16]
    and rax, -16
    sub rax, rdi                   ; 1 to 16 bytes to the first aligned write
    add rsi, rax
    add rdi, rax
    cmp rdi, rdx
    jae .tail
.blocks:
    movdqu xmm0, [rsi]
    movdqu xmm1, [rsi + 16]
    movdqu xmm2, [rsi + 32]
    movdqu xmm3, [rsi + 48]
    movdqa [rdi], xmm0
    movdqa [rdi + 16], xmm1
    movdqa [rdi + 32], xmm2
    movdqa [rdi + 48], xmm3
    add rsi, 64
    add rdi, 64
    cmp rdi, rdx
    jb .blocks
.tail:
    movdqu [rdx], xmm4
    movdqu [rdx + 16], xmm5
    movdqu [rdx + 32], xmm6
    movdqu [rdx + 48], xmm7
    movdqu [r8], xmm8
    jmp .done
.rep:
    rep movsb
.done:
}
;

#memcmp [*, a_addr:ptr, b_addr:ptr | len:int] -> [* | n:int]
# Compares len bytes (as unsigned bytes): 0 when they are equal, else the
# difference of the first bytes that differ (negative when a sorts first).
# (a cell at a time, the last one ending at the end; under 8 bytes, bytes)
:asm memcmp [*, a_addr:ptr:rsi, b_addr:ptr:rdi | len:int:rcx] -> [* | n:int:rax] {
    ;checked 482
    xor eax, eax
    test rcx, rcx          ; (a length of 0 or less: equal)
    jle .done
    xor r8d, r8d           ; the offset of the block compared
    cmp rcx, 16
    jb .under16
    lea rdx, [rcx - 16]    ; the last block's offset
.blocks:
    movdqu xmm0, [rsi + r8]
    movdqu xmm1, [rdi + r8]
    pcmpeqb xmm0, xmm1
    pmovmskb r9d, xmm0
    sub r9d, 0xffff
    jnz .block_differs
    add r8, 16
    cmp r8, rdx
    jb .blocks
    mov r8, rdx
    movdqu xmm0, [rsi + r8]
    movdqu xmm1, [rdi + r8]
    pcmpeqb xmm0, xmm1
    pmovmskb r9d, xmm0
    sub r9d, 0xffff
    jz .done
.block_differs:
    ; (the mask less 0xffff: its lowest bit set is the lowest one clear in
    ; the mask)
    bsf r9d, r9d
    add r8, r9
    jmp .byte
.under16:
    cmp rcx, 8
    jb .under8
    mov r9, [rsi]
    xor r9, [rdi]
    jnz .cell_differs
    lea r8, [rcx - 8]
    mov r9, [rsi + r8]
    xor r9, [rdi + r8]
    jz .done
.cell_differs:
    bsf r9, r9
    shr r9d, 3
    add r8, r9
.byte:
    movzx eax, byte [rsi + r8]
    movzx edx, byte [rdi + r8]
    sub rax, rdx
    jmp .done
.under8:
    cmp rcx, 4
    jb .under4
    mov r9d, [rsi]
    xor r9d, [rdi]
    jnz .cell_differs
    lea r8, [rcx - 4]
    mov r9d, [rsi + r8]
    xor r9d, [rdi + r8]
    jnz .cell_differs
    jmp .done
.under4:
    movzx eax, byte [rsi + r8]
    movzx edx, byte [rdi + r8]
    sub rax, rdx
    jne .done
    inc r8
    cmp r8, rcx
    jb .under4
.done:
}
;

#memeq [*, a_addr:ptr, b_addr:ptr | len:int] -> [* | flag:flag]
# 1 when the len bytes at a and b are the same.
# (a cell at a time, the last one ending at the end; under 8 bytes, bytes)
:asm memeq [*, a:ptr:rsi, b:ptr:rdi | len:int:rcx] -> [* | same:flag:rax] {
    ;checked 483
    ; 16 bytes at a time (r8 the offset), the last block over some of the one
    ; before it; under 16 two cells, two halves or single bytes
    cmp rcx, 16
    jl .under16
    lea rdx, [rcx - 16]    ; the last block's offset
    xor r8d, r8d
.blocks:
    movdqu xmm0, [rsi + r8]
    movdqu xmm1, [rdi + r8]
    pcmpeqb xmm0, xmm1
    pmovmskb eax, xmm0
    cmp eax, 0xffff
    jne .differ
    add r8, 16
    cmp r8, rdx
    jb .blocks
    movdqu xmm0, [rsi + rdx]
    movdqu xmm1, [rdi + rdx]
    pcmpeqb xmm0, xmm1
    pmovmskb eax, xmm0
    cmp eax, 0xffff
    jne .differ
.same:
    mov eax, 1
    jmp .done
.under16:
    cmp rcx, 8
    jl .under8
    mov rax, [rsi]
    cmp rax, [rdi]
    jne .differ
    mov rax, [rsi + rcx - 8]
    cmp rax, [rdi + rcx - 8]
    je .same
    jmp .differ
.under8:
    cmp rcx, 4
    jl .under4
    mov eax, [rsi]
    cmp eax, [rdi]
    jne .differ
    mov eax, [rsi + rcx - 4]
    cmp eax, [rdi + rcx - 4]
    je .same
    jmp .differ
.under4:
    test rcx, rcx          ; (a length of 0 or less: equal)
    jle .same
    movzx eax, byte [rsi + rcx - 1]
    cmp al, [rdi + rcx - 1]
    jne .differ
    dec rcx
    jmp .under4
.differ:
    xor eax, eax
.done:
}
;


#memset_bytes [*, addr:ptr, len:int | value:int] -> [*]
# Sets len bytes at addr to the low byte of value (none for a len of 0 or
# less).
:asm memset_bytes [*, addr:ptr:rdi, len:int:rcx | value:int:rax] -> [*] {
    ;checked 484
    test rcx, rcx          ; a length of 0 or less: nothing
    jle .done
    ; under 768 bytes: blocks of the byte repeated (rep stosb is slow to
    ; start), the last one ending at the end
    cmp rcx, 768
    jae .rep
    movzx eax, al
    mov rdx, 0x0101010101010101
    imul rax, rdx
    cmp rcx, 16
    jb .under16
    movq xmm0, rax
    punpcklqdq xmm0, xmm0
    lea rdx, [rdi + rcx - 16]      ; the last block
    cmp rcx, 64
    jbe .small
    lea r8, [rdi + rcx - 64]
.blocks:
    movdqu [rdi], xmm0
    movdqu [rdi + 16], xmm0
    movdqu [rdi + 32], xmm0
    movdqu [rdi + 48], xmm0
    add rdi, 64
    cmp rdi, r8
    jb .blocks
    movdqu [r8], xmm0
    movdqu [r8 + 16], xmm0
    movdqu [r8 + 32], xmm0
    movdqu [rdx], xmm0
    jmp .done
.small:
    movdqu [rdi], xmm0
    movdqu [rdx], xmm0
    cmp rcx, 32
    jbe .done
    movdqu [rdi + 16], xmm0
    movdqu [rdx - 16], xmm0
    jmp .done
.under16:
    cmp rcx, 8
    jb .under8
    mov [rdi], rax
    mov [rdi + rcx - 8], rax
    jmp .done
.under8:
    cmp rcx, 4
    jb .under4
    mov [rdi], eax
    mov [rdi + rcx - 4], eax
    jmp .done
.under4:
    mov [rdi], al
    mov [rdi + rcx - 1], al
    cmp rcx, 3
    jb .done
    mov [rdi + 1], al
    jmp .done
.rep:
    rep stosb
.done:
}
;

#memset [*, addr:ptr, len:int | value:int] -> [*]
# Sets len bytes at addr to the low byte of value (the same as
# memset_bytes; unlike C's memset it takes addr, len, value in that order and
# gives nothing back).
word memset memset_bytes end

#memzero [*, addr:ptr | len:int] -> [*]
# Sets len bytes at addr to 0.
word memzero 0 memset_bytes end

# for qword values, for byte by byte dumping see memdump_bytes
#memdump [*, addr:ptr | len:int] -> [* | addr:ptr]
word memdump
    for
        dup @ puti cr 8 +
    end
end

#memdump_bytes [*, addr:ptr | len:int] -> [* | addr:ptr]
# Prints the len bytes at addr in decimal, one per line; leaves addr + len.
word memdump_bytes
    for
        dup u8@ puti cr 1 +
    end
end

#_mremap [*, addr:ptr, old_len:int, new_len:int | flags:int] -> [* | new_addr]
# The mremap system call (no fixed address): the mapping's address, or a negative errno.
:asm _mremap [*, addr:ptr:rdi, old_len:int:rsi, new_len:int:rdx | flags:int:r10] -> [* | new_addr:rax] {
    xor r8, r8
    mov rax, 25            ; syscall: mremap
    syscall
}
;

#__realloc_failed [*, addr:ptr, old_len:int | new_len:int] -> [* | new_addr:ptr]
# realloc's mremap failed: the out-of-memory handler, one more try, then the end.
word __realloc_failed
    _oom_call
    with addr old new in
        addr @ old @ new @ 1 _mremap
        dup 0 < if drop new @ "realloc" _oom_die end
    end
end

#map_realloc [*, own addr:ptr, old_len:int | new_len:int] -> [* | own new_addr:ptr]
# A block of new_len bytes holding the old one's first bytes (as many as both have; old_len
# bytes at addr, from map_alloc: the mapping is resized with mremap, moved when it must be, and
# its new bytes are 0); the old block is gone.  Memory that cannot be had is as in map_alloc.
word map_realloc
    with addr old new in
        addr @ 0 > old @ 0 > and new @ 0 > and if
ifdef __L2_HEAP_PROFILE
            addr @ 0 _hp_gone
endif
            addr @ old @ new @ 1 _mremap     # MREMAP_MAYMOVE
            dup 0 < if drop addr @ old @ new @ __realloc_failed end
ifdef __L2_HEAP_PROFILE
            dup new @ 2 _hp_new
endif
            # a shrink keeps the rest of its last page: zeroed, for a later growth
            new @ old @ < if dup new @ + new @ neg 4095 band memzero end
        else
            new @ map_alloc
            dup addr @ old @ new @ min memcpy 2drop
            addr @ old @ map_free
        end
    end
end
must-use

#realloc [*, own addr:ptr, old_len:int | new_len:int] -> [* | own new_addr:ptr]
# map_realloc for alloc's memory; in an arena-scope that takes alloc, a block of the arena
# (the old one's bytes copied, the new ones 0) when the old one is the arena's or new.
word realloc
    tls 32 + @ dup if 32 + @ dup if __redirect_realloc ret end end drop
ifdef __L2_HEAP_PROFILE
    map_realloc
elsedef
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
endif
end
must-use

#get_stack_top [*] -> [* | r12:ptr]
# The data stack pointer (r12) as it was before this push (eval_env's argument).
:asm get_stack_top {
    mov rax, r12
    sub r12, 8
    mov [r12], rax
}
;

#native_stack_pointer [*] -> [* | rsp:ptr]
# The native (C) stack pointer, rsp.
:asm native_stack_pointer [*] -> [* | rsp:ptr:rax] { mov rax, rsp }
;

#brk_current [*] -> [* | brk:ptr]
# The program break (brk(0)).
:asm brk_current [*] -> [* | brk:ptr:rax] {
    xor rdi, rdi
    mov rax, 12
    syscall
}
;

#stack_soft_limit_bytes [*] -> [* | bytes:int]
# The data stack's capacity (dstack..dstack_top; a thread's own).
:asm stack_soft_limit_bytes [*] -> [* | bytes:int:rax] {
    lea rcx, [rel dstack]
    lea rax, [rel dstack_top]
    cmp qword [rel l2_tls_on], 0
    je .main
    mov rcx, [gs:32]            ; the thread's
    mov rax, [gs:24]
.main:
    sub rax, rcx
}
;

#native_stack_soft_limit_bytes [*] -> [* | bytes:int] || [* | neg_errno:int]
# The soft limit of the native stack's size (getrlimit RLIMIT_STACK): -1 for no limit
# (RLIM_INFINITY, not an error: getrlimit has no EPERM), or a negative errno below -1.
:asm native_stack_soft_limit_bytes [*] -> [* | bytes:int:rax] {
    sub rsp, 16
    mov rax, 97             ; getrlimit
    mov rdi, 3              ; RLIMIT_STACK
    mov rsi, rsp
    syscall
    cmp rax, 0
    jl .rlim_fail
    mov rax, [rsp]
.rlim_fail:
    add rsp, 16
}
;

#stack_bounds [*] -> [*, low:ptr | high:ptr]
# The lowest address and the top of the data stack the code runs on: the
# thread's own (dstack .. dstack_top, a thread's from threads.sl), or the
# ones stack_bounds_set gave (a coroutine's stack).  depth and
# is_stack_addr? measure the same stack.
:asm stack_bounds [*] -> [*, low:ptr:rcx | high:ptr:rdx] {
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
}
;

#stack_bounds_set [*, low:ptr | high:ptr] -> [*]
# The data stack the code runs on from now on, for depth, stack_bounds
# and is_stack_addr?: a library that runs code on a data stack of its own
# (a coroutine's, a generator's, a task's) sets it when it switches to that
# stack and sets back what stack_bounds gave before when it switches back;
# 0 0 is the thread's own.  The bounds are the thread's (in its block,
# core.sl's tls, at TLS_DSTACK).
word stack_bounds_set
    tls TLS_DSTACK + with b in b @ 8 + swap ! b @ swap ! end
end

#native_stack_bounds_estimate [*] -> [*, low:ptr | high:ptr]
# An estimate of the native stack's range: rsp minus its soft limit (0 when unlimited) and rsp; 0 0 when
# the limit cannot be read.
:asm native_stack_bounds_estimate [*] -> [*, low:ptr:rax | high:ptr:rdx] {
    mov r8, rsp
    sub rsp, 16
    mov rax, 97
    mov rdi, 3
    mov rsi, rsp
    syscall
    cmp rax, 0
    jl .fail
    mov rcx, [rsp]          ; soft stack limit
    add rsp, 16
    mov rdx, r8            ; high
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
}
;

#is_stack_addr? [* | addr:ptr] -> [* | flag:flag]
# Exact check against the running thread's data stack (its end included:
# the stack pointer of an empty stack).
:asm is_stack_addr? [* | addr:ptr:rax] -> [* | flag:flag:rax] {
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
    cmp rax, rcx
    jb .false
    cmp rax, rdx            ; dstack_top too: an empty stack's pointer
    ja .false
    mov eax, 1
    jmp .done
.false:
    xor eax, eax
.done:
}
;

#_native_stack_top [*] -> [* | addr:ptr]
# The end of the native stack's mapping: the page boundary after the last of the strings the
# kernel put above the initial stack pointer (the arguments, the environment, the program's
# path).
:asm _native_stack_top [*] -> [* | addr:ptr:rax] {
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
}
;

#is_native_stack_addr? [* | addr:ptr] -> [* | flag:flag]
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

#is_brk_heap_addr? [* | addr:ptr] -> [* | flag:flag]
# 1 if addr is in the brk heap (from the program's end to the current break), else 0.
:asm is_brk_heap_addr? [* | addr:ptr:r8] -> [* | flag:flag:rax] {
    ; brk(0) -> current program break
    xor rdi, rdi
    mov rax, 12
    syscall
    ; Place the floor above the runtime .bss area so data/return stacks and
    ; static buffers are not misclassified as brk-heap addresses.
    lea rdx, [rel list_capture_stack]
    add rdx, 8192             ; list_capture_stack: resq 1024
    cmp r8, rdx
    jb .false
    cmp r8, rax
    jae .false
    mov eax, 1
    jmp .done
.false:
    xor eax, eax
.done:
}
;

#is_mmap_addr? [* | addr:ptr] -> [* | flag:flag]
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

#strlen [* | addr:ptr] -> [* | len:int]
# The length of the NUL-terminated string at addr.
:asm strlen [* | addr:ptr:rsi] -> [* | len:int:rax] {
    ;checked 485
    ; sixteen bytes at a time, aligned (no page is crossed); of the first
    ; ones those before addr are left out
    pxor xmm1, xmm1
    mov rdi, rsi
    and rdi, -16
    mov ecx, esi
    and ecx, 15
    movdqa xmm0, [rdi]
    pcmpeqb xmm0, xmm1
    pmovmskb eax, xmm0
    shr eax, cl
    test eax, eax
    jnz .first
.blocks:
    add rdi, 16
    movdqa xmm0, [rdi]
    pcmpeqb xmm0, xmm1
    pmovmskb eax, xmm0
    test eax, eax
    jz .blocks
    bsf eax, eax
    add rax, rdi
    sub rax, rsi
    jmp .done
.first:
    bsf eax, eax
.done:
}
;

#streq [*, addr:ptr, len:int, addr:ptr | len:int] -> [* | flag:flag]
# 1 when both strings have the same length and bytes.
word streq
    dup 3 pick != if 2drop 2drop 0 ret end
    >r nip r> memeq
end

#strcmp [*, addr:ptr, len:int, addr:ptr | len:int] -> [* | n:int]
# Compares two strings byte by byte (as unsigned bytes), like C's strcmp:
# negative when the first sorts before the second, 0 when they are equal,
# positive otherwise.  A string sorts before a longer one it is a prefix of.
word strcmp
    with a alen b blen in
        a @ b @ alen @ blen @ min memcmp
        dup 0 == if drop alen @ blen @ - end
    end
end

#index_of_byte [*, addr:ptr, len:int | byte:byte] -> [* | index:int]
# The index of the first occurrence of the byte in the string, or -1 (also
# for a value that is not a byte, 0 to 255).
:asm index_of_byte [*, addr:ptr:rdi, len:int:rcx | byte:byte:rax] -> [* | index:int:rax] {
    ;checked 486
    cmp rax, 255
    ja .none               ; not a byte value: never found
    test rcx, rcx
    jle .none
    movd xmm1, eax         ; the byte, sixteen times
    punpcklbw xmm1, xmm1
    punpcklwd xmm1, xmm1
    pshufd xmm1, xmm1, 0
    cmp rcx, 16
    jb .short
    lea rdx, [rcx - 16]    ; the last block's offset
    xor esi, esi
.blocks:
    movdqu xmm0, [rdi + rsi]
    pcmpeqb xmm0, xmm1
    pmovmskb eax, xmm0
    test eax, eax
    jnz .found
    add rsi, 16
    cmp rsi, rdx
    jb .blocks
    mov rsi, rdx
    movdqu xmm0, [rdi + rsi]
    pcmpeqb xmm0, xmm1
    pmovmskb eax, xmm0
    test eax, eax
    jz .none
.found:
    bsf eax, eax
    add rax, rsi
    jmp .done
.short:
    ; fewer than sixteen: a block that starts at the string, or near the end
    ; of a page one that ends with it (so that no other page is read), and of
    ; the matches those in the string
    mov edx, edi
    and edx, 4095
    cmp edx, 4080
    ja .page_end
    movdqu xmm0, [rdi]
    pcmpeqb xmm0, xmm1
    pmovmskb eax, xmm0
    jmp .mask
.page_end:
    movdqu xmm0, [rdi + rcx - 16]
    pcmpeqb xmm0, xmm1
    pmovmskb eax, xmm0
    mov esi, ecx
    mov ecx, 16
    sub ecx, esi
    shr eax, cl
    mov ecx, esi
.mask:
    bts eax, ecx           ; a stop at the length
    bsf eax, eax
    cmp eax, ecx
    jb .done
.none:
    mov rax, -1
.done:
}
;

#last_index_of_byte [*, addr:ptr, len:int | byte:byte] -> [* | index:int]
# The index of the last occurrence of the byte in the string, or -1.
:asm last_index_of_byte [*, addr:ptr:rdi, len:int:rcx | byte:byte:rax] -> [* | index:int:rcx] {
    cmp rax, 255
    ja .none
    test rcx, rcx
    jle .none
    movd xmm1, eax         ; the byte, sixteen times
    punpcklbw xmm1, xmm1
    punpcklwd xmm1, xmm1
    pshufd xmm1, xmm1, 0
.blocks:
    sub rcx, 16            ; the block before the last one looked at
    jl .short
    movdqu xmm0, [rdi + rcx]
    pcmpeqb xmm0, xmm1
    pmovmskb eax, xmm0
    test eax, eax
    jz .blocks
    bsr eax, eax
    add rcx, rax
    jmp .done
.short:
    add rcx, 16            ; the bytes left at the start, one by one
.bytes:
    sub rcx, 1
    jl .none
    movzx edx, byte [rdi + rcx]
    movd eax, xmm1
    cmp al, dl
    jne .bytes
    jmp .done
.none:
    mov rcx, -1
.done:
}
;

# ---------------------------------------------------------------------------
#  Cells and byte order
# ---------------------------------------------------------------------------

#cells_swap [*, p:ptr | q:ptr] -> [*]
# Swaps the cells at addresses p and q.
:asm cells_swap [*, p:ptr:rdx | q:ptr:rax] -> [*] {
    mov rcx, [rax]
    mov rsi, [rdx]
    mov [rax], rsi
    mov [rdx], rcx
}
;

#be16@ [* | addr:ptr] -> [* | x:int]
# The big-endian 16-bit value at addr (zero-extended).
word be16@ dup u8@ 8 shl swap 1 + u8@ bor end

#be16! [*, addr:ptr | x] -> [*]
# Stores the low 16 bits of x at addr, big-endian.
word be16! 2dup 8 shr u8! swap 1 + swap u8! end

#be32@ [* | addr:ptr] -> [* | x:int]
# The big-endian 32-bit value at addr (zero-extended).
:asm be32@ [* | addr:ptr:rax] -> [* | x:int:rax] {
    mov eax, [rax]
    bswap eax
}
;

#be32! [*, addr:ptr | x] -> [*]
# Stores the low 32 bits of x at addr, big-endian.
:asm be32! [*, addr:ptr:rdi | x:rax] -> [*] {
    bswap eax
    mov [rdi], eax
}
;

#be64@ [* | addr:ptr] -> [* | x]
# The big-endian 64-bit value at addr.
:asm be64@ [* | addr:ptr:rax] -> [* | x:rax] {
    mov rax, [rax]
    bswap rax
}
;

#be64! [*, addr:ptr | x] -> [*]
# Stores x at addr, big-endian.
:asm be64! [*, addr:ptr:rdi | x:rax] -> [*] {
    bswap rax
    mov [rdi], rax
}
;

# ---------------------------------------------------------------------------
#  Sized loads and stores (little-endian, as the machine)
# ---------------------------------------------------------------------------

#u16@ [* | addr:ptr] -> [* | x:int]
# The 16-bit value at addr, zero-extended.
:asm u16@ [* | addr:ptr:rax] -> [* | x:int:rax] { movzx eax, word [rax] }
;

#i16@ [* | addr:ptr] -> [* | x:int]
# The 16-bit value at addr, sign-extended.
:asm i16@ [* | addr:ptr:rax] -> [* | x:int:rax] { movsx rax, word [rax] }
;

#u32@ [* | addr:ptr] -> [* | x]
# The 32-bit value at addr, zero-extended.
:asm u32@ [* | addr:ptr:rax] -> [* | x:rax] { mov eax, dword [rax] }
;

#i32@ [* | addr:ptr] -> [* | x]
# The 32-bit value at addr, sign-extended.
:asm i32@ [* | addr:ptr:rax] -> [* | x:rax] { movsxd rax, dword [rax] }
;

#i8@ [* | addr:ptr] -> [* | x:int]
# The byte at addr, sign-extended (u8@ zero-extends).
:asm i8@ [* | addr:ptr:rax] -> [* | x:int:rax] { movsx rax, byte [rax] }
;

#u16! [*, addr:ptr | x] -> [*]
# Stores the low 16 bits of x at addr.
:asm u16! [*, addr:ptr:rdx | x:rax] -> [*] { mov [rdx], ax }
;

#u32! [*, addr:ptr | x] -> [*]
# Stores the low 32 bits of x at addr.
:asm u32! [*, addr:ptr:rdx | x:rax] -> [*] { mov [rdx], eax }
;

#f32@ [* | addr:ptr] -> [* | x:float]
# The 32-bit float at addr, as a double (L2's floats are doubles).
:asm f32@ [* | addr:ptr:rax] -> [* | x:float:xmm0] {
    movss xmm0, dword [rax]     ; (cvtss2sd from memory waits for what xmm0 held)
    cvtss2sd xmm0, xmm0
}
;

#f32! [*, addr:ptr | x:float] -> [*]
# Stores the double x at addr as a 32-bit float (rounded to nearest).
:asm f32! [*, addr:ptr:rdx | x:float:xmm0] -> [*] {
    cvtsd2ss xmm0, xmm0
    movd dword [rdx], xmm0
}
;

#sext8 [* | x:int] -> [* | y:int]
# The low 8 bits of x, sign-extended.
:asm sext8 [* | n:int:rax] -> [* | m:int:rax] { movsx rax, al }
;

#sext16 [* | x:int] -> [* | y:int]
# The low 16 bits of x, sign-extended.
:asm sext16 [* | n:int:rax] -> [* | m:int:rax] { movsx rax, ax }
;

#sext32 [* | x:int] -> [* | y:int]
# The low 32 bits of x, sign-extended.
:asm sext32 [* | n:int:rax] -> [* | m:int:rax] { movsxd rax, eax }
;

#zext32 [* | x:int] -> [* | y:int]
# The low 32 bits of x, zero-extended (x & 0xffffffff).
:asm zext32 [* | n:int:rax] -> [* | m:int:rax] { mov eax, eax }
;

# ---------------------------------------------------------------------------
#  Digits
# ---------------------------------------------------------------------------

#hex_char [* | value:int] -> [* | byte:byte]
# The lowercase hexadecimal digit of 0 .. 15 (and the letters on to z for
# 16 .. 35).
word hex_char dup 10 < if 48 + else 87 + end end

#hex_digit_value [* | byte:byte] -> [* | value:int]
# The value of a hexadecimal digit (0-9, a-f, A-F), or -1 for any other
# byte.
word hex_digit_value
    dup 48 - dup 10 u< if nip ret end
    drop 32 bor 97 - dup 6 u< if 10 + else drop -1 end
end

#uint>buf [*, buf:ptr, n, base:int | width:int] -> [* | end:ptr]
# Writes the unsigned n in base (2 to 36, lowercase letters) at buf, with
# zeros before it up to width digits (64 at most), and gives the address
# after the last digit.
:asm uint>buf [*, buf:ptr:rdi, n:rax, base:int:rcx | width:int:r8] -> [* | end:ptr:rax] {
    ; the digits backward into 64 bytes of the native stack, then the zeros
    ; and the digits to buf
    sub rsp, 64
    lea r9, [rsp + 64]
    cmp rcx, 10
    je .decimal
    test rcx, rcx
    jz .divide             ; (no base: the division's fault)
    lea rdx, [rcx - 1]
    test rdx, rcx
    jnz .divide
    ; a power of 2: shifts by its bit
    mov r10, rdx
    bsf rcx, rcx
.shift:
    mov rdx, rax
    and edx, r10d
    lea esi, [rdx + 48]
    lea r11d, [rdx + 87]
    cmp edx, 10
    cmovae esi, r11d
    dec r9
    mov [r9], sil
    shr rax, cl
    jnz .shift
    jmp .copy
.divide:
    xor edx, edx
    div rcx
    lea esi, [rdx + 48]
    lea r11d, [rdx + 87]
    cmp edx, 10
    cmovae esi, r11d
    dec r9
    mov [r9], sil
    test rax, rax
    jnz .divide
    jmp .copy
.decimal:
    ; two digits a turn: n / 100 is the high half of (n >> 2) * r10 >> 2
    mov r11, rax
    mov r10, 0x28F5C28F5C28F5C3
.pair:
    cmp r11, 100
    jb .last
    mov rax, r11
    shr rax, 2
    mul r10
    shr rdx, 2
    imul rax, rdx, 100
    sub r11, rax           ; the two digits, 0 to 99
    imul eax, r11d, 103
    shr eax, 10            ; the first of them
    lea esi, [rax + rax*4]
    add esi, esi
    sub r11d, esi
    shl r11d, 8
    lea eax, [r11 + rax + 0x3030]
    sub r9, 2
    mov [r9], ax
    mov r11, rdx
    jmp .pair
.last:
    imul eax, r11d, 103
    shr eax, 10
    lea esi, [rax + rax*4]
    add esi, esi
    sub r11d, esi
    add r11d, 48
    dec r9
    mov [r9], r11b
    test eax, eax
    jz .copy
    add eax, 48
    dec r9
    mov [r9], al
.copy:
    lea rcx, [rsp + 64]
    sub rcx, r9            ; the number of digits
    cmp r8, 64
    jle .width
    mov r8d, 64
.width:
    sub r8, rcx
    jle .digits
.zero:
    mov byte [rdi], 48
    inc rdi
    dec r8
    jnz .zero
.digits:
    lea rax, [rdi + rcx]
    cmp rcx, 16
    jae .blocks
    cmp rcx, 8
    jb .under8
    mov rdx, [r9]
    mov rsi, [r9 + rcx - 8]
    mov [rdi], rdx
    mov [rdi + rcx - 8], rsi
    jmp .done
.under8:
    cmp rcx, 4
    jb .under4
    mov edx, [r9]
    mov esi, [r9 + rcx - 4]
    mov [rdi], edx
    mov [rdi + rcx - 4], esi
    jmp .done
.under4:
    movzx edx, byte [r9 + rcx - 1]
    cmp rcx, 2
    jb .one
    movzx esi, word [r9]
    mov [rdi], si
.one:
    mov [rdi + rcx - 1], dl
    jmp .done
.blocks:
    ; sixteen at a time, the last ones ending at the end
    movdqu xmm0, [r9 + rcx - 16]
    movdqu [rdi + rcx - 16], xmm0
    sub rcx, 16
.block:
    movdqu xmm0, [r9]
    movdqu [rdi], xmm0
    add r9, 16
    add rdi, 16
    sub rcx, 16
    ja .block
.done:
    add rsp, 64
}
;

#_digits_len [*, n | base:int] -> [* | digits:int]
# How many digits the unsigned n has in the base (2 to 36; 0 has one).
:asm _digits_len [*, n:rax | base:int:rsi] -> [* | digits:int:rcx] {
    mov ecx, 1
    cmp esi, 10
    je .ten
    cmp esi, 16
    jne .divide
    ; hexadecimal: by the highest bit
    or rax, 1
    bsr rcx, rax
    shr ecx, 2
    inc ecx
    jmp .done
.ten:
    mov edx, 10
.next:
    cmp rax, rdx
    jb .done
    inc ecx
    cmp ecx, 20            ; (10^20 is no cell)
    je .done
    lea rdx, [rdx + rdx*4]
    add rdx, rdx
    jmp .next
.divide:
    cmp rax, rsi
    jb .done
    xor edx, edx
    div rsi
    inc ecx
    jmp .divide
.done:
}
;
