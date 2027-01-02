import ../stdlib.sl

# The out-of-memory handler: a global holding a word pointer ([*] -> [*]) or 0.  When alloc,
# realloc, halloc or hrealloc cannot get memory, the word is called first (to free something,
# say); if it returns, the allocation is tried once more, and on a second failure the program
# ends.  Set it with `&word oom_handler!`.
[*] -> [*]
word __oom_data "align 8\noom_handler_global: dq 0" ct-output-append-data end
immediate compile-only
__oom_data

# The handler's cell.
[*] -> [* | addr:ptr:rax]
:asm oom_handler { lea rax, [rel oom_handler_global] }
;

# Sets the handler (a word pointer, or 0 for none).
[* | handler:ptr:rax] -> [*]
:asm oom_handler! { mov [rel oom_handler_global], rax }
;

# Prints "out of memory: SIZE bytes in NAME" to standard error and ends the process with status 1.
[*, size:int:r8, name:any:rsi | len:int:rcx] -> [*]
:asm _oom_die {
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
# (--heap-profile: the allocators tell plugins/heap.sl of each block; the hook
# is 0 before the program's start, and in code run at compile time)
[*] -> [*]
word __hp_reserve "alignb 8\n__l2_hp_hook: resq 1\n__l2_hp_lock: resq 1" ct-output-append-bss end
immediate compile-only
__hp_reserve

[*] -> [* | hook:ptr:rax]
:asm __hp_hook { mov rax, [rel __l2_hp_hook] }
;

# Whether a thread is in the hook.
[*] -> [* | bool:rax]
:asm _hp_busy? { mov eax, [rel __l2_hp_lock] }
;

[*, a:any, b:any, c:any, what:any | hook:ptr] -> [*]
word __hp_call call end noinline

[*, a:any, b:any, c:any | what:int] -> [*]
word _hp_tell __hp_hook dup if __hp_call else drop 2drop 2drop end end noinline

# A block allocated: 1 the heap's, 2 a mapping (none for an addr of 0 or below).
[*, addr:ptr, size:int | kind:int] -> [*]
word _hp_new 1 _hp_tell end noinline

# The block about to be freed, or the first size bytes of a mapping (0: all).
[*, addr:ptr | size:int] -> [*]
word _hp_gone 0 2 _hp_tell end noinline

# A piece handed out: 3 an arena's, 4 a pool's, 5 slab's.
[*, size:int | kind:int] -> [*]
word _hp_count 0 -rot 3 _hp_tell end noinline

# Every block of the heap is freed.
[*] -> [*]
word _hp_clear 0 0 0 4 _hp_tell end noinline

# size bytes of fresh zeroed memory (an anonymous mapping), or 0 when there is none; never
# ends the program.
[* | size:int] -> [* | own addr:ptr|0]
word try_alloc
    dup _try_map
    dup rot 2 _hp_new
end noinline allocator pages
must-use

# try_alloc, not told of.
[* | size:int] -> [* | addr:ptr|0]
word _try_map
elsedef
# size bytes of fresh zeroed memory (an anonymous mapping), or 0 when there is none; never
# ends the program.
[* | size:int] -> [* | own addr:ptr|0]
word try_alloc
endif
    0      # addr hint (NULL)
    swap   # size
    3      # prot (PROT_READ | PROT_WRITE)
    34     # flags (MAP_PRIVATE | MAP_ANON)
    -1     # fd
    0      # offset
    mmap
    dup 0 < if drop 0 as ptr end
end allocator pages
must-use

# Calls the out-of-memory handler, when one is set.
# (noinline: the words that use it keep to registers at -O3 around its call of an address)
[*] -> [*]
word _oom_call
    oom_handler @ dup if call else drop end
end noinline

# (no bytes asked: there is no such memory, 0)
[*, size:int | result:any] -> [* | addr:ptr]
word __alloc_failed
    drop
    dup 0 <= if drop 0 as ptr ret end
    _oom_call
    dup try_alloc
    dup 0 == if drop "alloc" _oom_die else nip end
end

# size bytes of fresh zeroed memory (an anonymous mapping); free them with size map_free.  When
# none can be had the out-of-memory handler is called, if one is set, and the mapping tried
# again; then the program ends with a message on standard error (try_alloc returns 0
# instead).
[* | size:int] -> [* | own addr:ptr]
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
    dup 0 <= if __alloc_failed else nip end
end allocator pages
must-use

# Releases memory map_alloc gave (the same size).
[*, own addr:ptr | size:int] -> [*]
word map_free
ifdef __L2_HEAP_PROFILE
    2dup _hp_gone
endif
    munmap ignore
end allocator pages

# alloc, free and realloc are map_alloc's, map_free's and map_realloc's, but in an
# arena-scope whose arena takes them (arena.sl's arena_redirect): the thread block's
# cell 32 is the innermost arena-scope's record, whose cells 16, 24 and 32 are then the
# words that do (0: not taken).

# An arena-scope's word called (each a word of its own, not inlined: alloc, free and realloc
# keep to registers at -O3, which a call of an address inside them would not let them).
[*, size:int | w:ptr(... -> ...)] -> [* | addr:ptr]
word __redirect_alloc call end noinline
[*, addr:ptr, size:int | w:ptr(... -> ...)] -> [*]
word __redirect_free call end noinline
[*, addr:ptr, old_len:int, new_len:int | w:ptr(... -> ...)] -> [* | new_addr:ptr]
word __redirect_realloc call end noinline

# size bytes of zeroed memory, freed with size free: map_alloc's, or the current arena's in
# an arena-scope that takes alloc (then 8-byte aligned, and gone at the scope's end).
[* | size:int] -> [* | own addr:ptr]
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
    dup 0 <= if __alloc_failed else nip end
end allocator pages
must-use

ifdef __L2_CHECK_MEMORY
# (--check-memory: free asks memcheck.sl whether the address is a mapping's; the hook
# is 0 before the program's start, and in code run at compile time)
[*] -> [*]
word __mc_free_reserve "alignb 8\n__l2_mc_free_hook: resq 1" ct-output-append-bss end
immediate compile-only
__mc_free_reserve

[*] -> [* | hook:ptr:rax]
:asm __mc_free_hook { mov rax, [rel __l2_mc_free_hook] }
;

[*, addr:ptr | hook:ptr] -> [* | ok:bool]
word __mc_free_call call end noinline
endif

# Releases memory alloc gave (the same size): nothing for memory of an arena-scope's arena.
[*, own addr:ptr | size:int] -> [*]
word free
    tls 32 + @ dup if 24 + @ dup if __redirect_free ret end end drop
ifdef __L2_HEAP_PROFILE
    2dup _hp_gone
endif
ifdef __L2_CHECK_MEMORY
    over __mc_free_hook dup if __mc_free_call else 2drop 1 end not if 2drop ret end
endif
    munmap ignore
end allocator pages

# Copies len bytes from src to dst (none for a len of 0 or less).  The
# regions must not overlap; use memmove when they may.
[*, dst:ptr:rdi, src:ptr:rsi | len:int:rcx] -> [*, dst:ptr | len2:int:r10]
:asm memcpy {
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

# Copies len bytes from src to dst; the regions may overlap (a len of 0 or
# less copies nothing).
[*, dst:ptr:rdi, src:ptr:rsi | len:int:rcx] -> [*]
:asm memmove {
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

# Compares len bytes (as unsigned bytes): 0 when they are equal, else the
# difference of the first bytes that differ (negative when a sorts first).
# (a cell at a time, the last one ending at the end; under 8 bytes, bytes)
[*, a_addr:ptr:rsi, b_addr:ptr:rdi | len:int:rcx] -> [* | n:int:rax]
:asm memcmp {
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

# 1 when the len bytes at a and b are the same.
# (a cell at a time, the last one ending at the end; under 8 bytes, bytes)
[*, a:ptr:rsi, b:ptr:rdi | len:int:rcx] -> [* | same:bool:rax]
:asm memeq {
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


# Sets len bytes at addr to the low byte of value (none for a len of 0 or
# less).
[*, addr:ptr:rdi, len:int:rcx | value:int:rax] -> [*]
:asm memset_bytes {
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

# Sets len bytes at addr to the low byte of value (the same as
# memset_bytes; unlike C's memset it takes addr, len, value in that order and
# gives nothing back).
[*, addr:ptr, len:int | value:int] -> [*]
word memset memset_bytes end

# Sets len bytes at addr to 0.
[*, addr:ptr | len:int] -> [*]
word memzero 0 memset_bytes end

# Prints the len cells at addr in decimal, one per line; leaves the address
# after them.  (For single bytes see memdump_bytes.)
[*, addr:ptr | len:int] -> [* | addr:ptr]
word memdump
    for
        dup @ puti cr 8 +
    end
end

# Prints the len bytes at addr in decimal, one per line; leaves addr + len.
[*, addr:ptr | len:int] -> [* | addr:ptr]
word memdump_bytes
    for
        dup u8@ puti cr 1 +
    end
end

# The mremap system call (no fixed address): the mapping's address, or an error.
[*, addr:ptr:rdi, old_len:int:rsi, new_len:int:rdx | flags:int:r10] -> [* | new_addr:ptr:rax]
:asm _mremap {
    xor r8, r8
    mov rax, 25            ; syscall: mremap
    syscall
}
;

# realloc's mremap failed: the out-of-memory handler, one more try, then the end.
[*, addr:ptr, old_len:int | new_len:int] -> [* | new_addr:ptr]
word __realloc_failed
    _oom_call
    let addr old new in
        addr old new 1 _mremap
        dup 0 < if drop new "realloc" _oom_die end
    end
end

# A block of new_len bytes holding the old one's first bytes (as many as both have; old_len
# bytes at addr, from map_alloc: the mapping is resized with mremap, moved when it must be, and
# its new bytes are 0); the old block is gone.  Memory that cannot be had is as in map_alloc.
[*, own addr:ptr, old_len:int | new_len:int] -> [* | own new_addr:ptr]
word map_realloc
    let addr old new in
        addr 0 > old 0 > and new 0 > and if
ifdef __L2_HEAP_PROFILE
            addr 0 _hp_gone
endif
            addr old new 1 _mremap           # MREMAP_MAYMOVE
            dup 0 < if drop addr old new __realloc_failed end
ifdef __L2_HEAP_PROFILE
            dup new 2 _hp_new
endif
            # a shrink keeps the rest of its last page: zeroed, for a later growth
            new old < if dup new + new neg 4095 band memzero end
        else
            new map_alloc
            dup addr old new min memcpy 2drop
            addr old map_free
        end
    end
end allocator pages
must-use

# map_realloc for alloc's memory; in an arena-scope that takes alloc, a block of the arena
# (the old one's bytes copied, the new ones 0) when the old one is the arena's or new.
[*, own addr:ptr, old_len:int | new_len:int] -> [* | own new_addr:ptr]
word realloc
    tls 32 + @ dup if 32 + @ dup if __redirect_realloc ret end end drop
ifdef __L2_HEAP_PROFILE
    map_realloc
elsedef
    let addr old new in
        addr 0 > old 0 > and new 0 > and if
            addr old new 1 _mremap           # MREMAP_MAYMOVE
            dup 0 < if drop addr old new __realloc_failed end
            # a shrink keeps the rest of its last page: zeroed, for a later growth
            new old < if dup new + new neg 4095 band memzero end
        else
            new alloc
            dup addr old new min memcpy 2drop
            addr old free
        end
    end
endif
end allocator pages
must-use

# The data stack pointer (r12) as it was before this push (eval_env's argument).
[*] -> [* | r12:ptr]
:asm get_stack_top {
    mov rax, r12
    sub r12, 8
    mov [r12], rax
}
;

# The native (C) stack pointer, rsp.
[*] -> [* | rsp:ptr:rax]
:asm native_stack_pointer { mov rax, rsp }
;

# The program break (brk(0)).
[*] -> [* | brk:ptr:rax]
:asm brk_current {
    xor rdi, rdi
    mov rax, 12
    syscall
}
;

# The data stack's capacity (dstack..dstack_top; a thread's own).
[*] -> [* | bytes:int:rax]
:asm stack_soft_limit_bytes {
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

# The soft limit of the native stack's size (getrlimit RLIMIT_STACK): -1 for no limit
# (RLIM_INFINITY), 0 when it cannot be read.
[*] -> [* | bytes:int:rax]
:asm native_stack_soft_limit_bytes {
    sub rsp, 16
    mov rax, 97             ; getrlimit
    mov rdi, 3              ; RLIMIT_STACK
    mov rsi, rsp
    syscall
    test rax, rax
    mov eax, 0
    jnz .rlim_fail
    mov rax, [rsp]
.rlim_fail:
    add rsp, 16
}
;

# The lowest address and the top of the data stack the code runs on: the
# thread's own (dstack .. dstack_top, a thread's from threads.sl), or the
# ones stack_bounds_set gave (a coroutine's stack).  depth and
# is_stack_addr? measure the same stack.
[*] -> [*, low:ptr:rcx | high:ptr:rdx]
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
}
;

# The data stack the code runs on from now on, for depth, stack_bounds
# and is_stack_addr?: a library that runs code on a data stack of its own
# (a coroutine's, a generator's, a task's) sets it when it switches to that
# stack and sets back what stack_bounds gave before when it switches back;
# 0 0 is the thread's own.  The bounds are the thread's (in its block,
# core.sl's tls, at TLS_DSTACK).
[*, low:ptr | high:ptr] -> [*]
word stack_bounds_set
    tls TLS_DSTACK + let b in b 8 + swap ! b swap ! end
end

# An estimate of the native stack's range: rsp minus its soft limit (0 when unlimited) and rsp; 0 0 when
# the limit cannot be read.
[*] -> [*, low:ptr:rax | high:ptr:rdx]
:asm native_stack_bounds_estimate {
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

# Exact check against the running thread's data stack (its end included:
# the stack pointer of an empty stack).
[* | addr:ptr:rax] -> [* | bool:rax]
:asm is_stack_addr? {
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

# The end of the native stack's mapping: the page boundary after the last of the strings the
# kernel put above the initial stack pointer (the arguments, the environment, the program's
# path).
[*] -> [* | addr:ptr:rax]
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
}
;

# 1 if addr is on the native stack: from the stack pointer (no limit, RLIM_INFINITY) or
# the top minus the RLIMIT_STACK soft limit, up to the end of the stack's mapping; so the
# frames of the callers and the argument and environment strings count.  Best-effort: the
# lower bound is an estimate.
[* | addr:ptr] -> [* | bool]
word is_native_stack_addr?
    let addr in
        _native_stack_top
        native_stack_soft_limit_bytes
        dup -1 == if drop native_stack_pointer
        elif dup 0 < if 2drop 0 ret
        else over swap - end
        let top low in
            addr low >= addr top < and
        end
    end
end

# 1 if addr is in the brk heap (from the program's end to the current break), else 0.
[* | addr:ptr:r8] -> [* | bool:rax]
:asm is_brk_heap_addr? {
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

# 1 if addr is above the program break and on neither stack (mapped memory), else 0.
[* | addr:ptr] -> [* | bool]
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

# The length of the NUL-terminated string at addr.
[* | addr:ptr:rsi] -> [* | len:int:rax]
:asm strlen {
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

# 1 when both strings have the same length and bytes.
[*, addr:ptr, len:int, addr:ptr | len:int] -> [* | bool]
word streq
    dup 3 pick != if 2drop 2drop 0 ret end
    >r nip r> memeq
end

# Compares two strings byte by byte (as unsigned bytes), like C's strcmp:
# negative when the first sorts before the second, 0 when they are equal,
# positive otherwise.  A string sorts before a longer one it is a prefix of.
[*, addr:ptr, len:int, addr:ptr | len:int] -> [* | n:int]
word strcmp
    let a alen b blen in
        a b alen blen min memcmp
        dup 0 == if drop alen blen - end
    end
end

# A hash of the bytes for the library's own tables, eight bytes a step, each
# multiplied to 128 bits whose halves are put together.  (Not one to write to
# a file, as it may change: hash.sl has those.)
[*, addr:ptr:rsi | len:int:rcx] -> [* | hash:int:rax]
:asm _bytes_hash {
    mov r9, 0x9E3779B97F4A7C15
    mov rax, rcx
    imul rax, r9
    cmp rcx, 8
    jb .short
    lea r8, [rsi + rcx - 8]     ; the last eight (some of them seen before)
.loop:
    cmp rsi, r8
    jae .last
    xor rax, [rsi]
    mul r9
    xor rax, rdx
    add rsi, 8
    jmp .loop
.last:
    xor rax, [r8]
    jmp .mix
.short:
    test rcx, rcx
    jz .mix
    mov edi, esi
    lea ecx, [rcx * 8]
    neg ecx                     ; (a shift by 64 less the string's bits)
    and edi, 4095
    cmp edi, 4088
    ja .edge
    mov rdx, [rsi]              ; (what is after the string is shifted out)
    shl rdx, cl
    xor rax, rdx
    jmp .mix
.edge:
    neg ecx                     ; the page's end: the eight before its end
    shr ecx, 3
    mov rdx, [rsi + rcx - 8]
    lea ecx, [rcx * 8]
    neg ecx
    shr rdx, cl
    shl rdx, cl
    xor rax, rdx
.mix:
    mul r9
    xor rax, rdx
}
;

# The index of the first occurrence of the byte in the string, or -1 (also
# for a value that is not a byte, 0 to 255).
[*, addr:ptr:rdi, len:int:rcx | byte:int:rax] -> [* | index:int:rax]
:asm index_of_byte {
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
    cmp rcx, 192
    jb .blocks
    lea rcx, [rcx - 64]    ; (long, and not near: sixty-four at a time)
.near:
    movdqu xmm0, [rdi + rsi]
    pcmpeqb xmm0, xmm1
    pmovmskb eax, xmm0
    test eax, eax
    jnz .found
    add rsi, 16
    cmp rsi, 64
    jb .near
.four:
    movdqu xmm0, [rdi + rsi]
    movdqu xmm2, [rdi + rsi + 16]
    movdqu xmm3, [rdi + rsi + 32]
    movdqu xmm4, [rdi + rsi + 48]
    pcmpeqb xmm0, xmm1
    pcmpeqb xmm2, xmm1
    pcmpeqb xmm3, xmm1
    pcmpeqb xmm4, xmm1
    por xmm2, xmm0
    por xmm4, xmm3
    por xmm4, xmm2
    pmovmskb eax, xmm4
    test eax, eax
    jnz .blocks            ; it is among these
    add rsi, 64
    cmp rsi, rcx
    jbe .four
    cmp rsi, rdx
    jae .last
.blocks:
    movdqu xmm0, [rdi + rsi]
    pcmpeqb xmm0, xmm1
    pmovmskb eax, xmm0
    test eax, eax
    jnz .found
    add rsi, 16
    cmp rsi, rdx
    jb .blocks
.last:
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

# The index of the last occurrence of the byte in the string, or -1.
[*, addr:ptr:rdi, len:int:rcx | byte:int:rax] -> [* | index:int:rcx]
:asm last_index_of_byte {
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

# Swaps the cells at addresses p and q.
[*, p:ptr:rdx | q:ptr:rax] -> [*]
:asm cells_swap {
    mov rcx, [rax]
    mov rsi, [rdx]
    mov [rax], rsi
    mov [rdx], rcx
}
;

# The big-endian 16-bit value at addr (zero-extended).
[* | addr:ptr] -> [* | int]
word be16@ dup u8@ 8 shl swap 1 + u8@ bor end

# Stores the low 16 bits of x at addr, big-endian.
[*, addr:ptr | x:int] -> [*]
word be16! 2dup 8 shr u8! swap 1 + swap u8! end

# The big-endian 32-bit value at addr (zero-extended).
[* | addr:ptr:rax] -> [* | int:rax]
:asm be32@ {
    mov eax, [rax]
    bswap eax
}
;

# Stores the low 32 bits of x at addr, big-endian.
[*, addr:ptr:rdi | x:any:rax] -> [*]
:asm be32! {
    bswap eax
    mov [rdi], eax
}
;

# The big-endian 64-bit value at addr.
[* | addr:ptr:rax] -> [* | any:rax]
:asm be64@ {
    mov rax, [rax]
    bswap rax
}
;

# Stores x at addr, big-endian.
[*, addr:ptr:rdi | x:any:rax] -> [*]
:asm be64! {
    bswap rax
    mov [rdi], rax
}
;

# ---------------------------------------------------------------------------
#  Sized loads and stores (little-endian, as the machine)
# ---------------------------------------------------------------------------

# The 16-bit value at addr, zero-extended.
[* | addr:ptr:rax] -> [* | int:rax]
:asm u16@ { movzx eax, word [rax] }
;

# The 16-bit value at addr, sign-extended.
[* | addr:ptr:rax] -> [* | int:rax]
:asm i16@ { movsx rax, word [rax] }
;

# The 32-bit value at addr, zero-extended.
[* | addr:ptr:rax] -> [* | any:rax]
:asm u32@ { mov eax, dword [rax] }
;

# The 32-bit value at addr, sign-extended.
[* | addr:ptr:rax] -> [* | any:rax]
:asm i32@ { movsxd rax, dword [rax] }
;

# The byte at addr, sign-extended (u8@ zero-extends).
[* | addr:ptr:rax] -> [* | int:rax]
:asm i8@ { movsx rax, byte [rax] }
;

# Stores the low 16 bits of x at addr.
[*, addr:ptr:rdx | x:any:rax] -> [*]
:asm u16! { mov [rdx], ax }
;

# Stores the low 32 bits of x at addr.
[*, addr:ptr:rdx | x:any:rax] -> [*]
:asm u32! { mov [rdx], eax }
;

# The 32-bit float at addr, as a double (L2's floats are doubles).
[* | addr:ptr:rax] -> [* | float:xmm0]
:asm f32@ {
    movss xmm0, dword [rax]     ; (cvtss2sd from memory waits for what xmm0 held)
    cvtss2sd xmm0, xmm0
}
;

# Stores the double x at addr as a 32-bit float (rounded to nearest).
[*, addr:ptr:rdx | x:float:xmm0] -> [*]
:asm f32! {
    cvtsd2ss xmm0, xmm0
    movd dword [rdx], xmm0
}
;

# The low 8 bits of x, sign-extended.
[* | n:int:rax] -> [* | m:int:rax]
:asm sext8 { movsx rax, al }
;

# The low 16 bits of x, sign-extended.
[* | n:int:rax] -> [* | m:int:rax]
:asm sext16 { movsx rax, ax }
;

# The low 32 bits of x, sign-extended.
[* | n:int:rax] -> [* | m:int:rax]
:asm sext32 { movsxd rax, eax }
;

# The low 32 bits of x, zero-extended (x & 0xffffffff).
[* | n:int:rax] -> [* | m:int:rax]
:asm zext32 { mov eax, eax }
;

# ---------------------------------------------------------------------------
#  Digits
# ---------------------------------------------------------------------------

# The lowercase hexadecimal digit of 0 .. 15 (and the letters on to z for
# 16 .. 35).
[* | value:int] -> [* | byte:int]
word hex_char dup 10 < if 48 + else 87 + end end

# The value of a hexadecimal digit (0-9, a-f, A-F), or -1 for any other
# byte.
[* | byte:int] -> [* | value:int]
word hex_digit_value
    dup 48 - dup 10 u< if nip ret end
    drop 32 bor 97 - dup 6 u< if 10 + else drop -1 end
end

# Writes the unsigned n in base (2 to 36, lowercase letters) at buf, with
# zeros before it up to width digits (64 at most), and gives the address
# after the last digit.
[*, buf:ptr:rdi, n:int:rax, base:int:rcx | width:int:r8] -> [* | end:ptr:rax]
:asm uint>buf {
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

# How many digits the unsigned n has in the base (2 to 36; 0 has one).
[*, n:int:rax | base:int:rsi] -> [* | digits:int:rcx]
:asm _digits_len {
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
