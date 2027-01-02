# hash - hashes and checksums over bytes: FNV-1a 64, CRC-32, CRC-32C,
# xxHash64, SHA-256, SHA-512, SHA-1, SipHash-2-4
#
#   "hello" fnv1a64 putu cr             # a fast 64-bit hash (not for adversarial keys)
#   "123456789" crc32 putu cr           # 3421780262 (0xcbf43926), as zlib's crc32
#   k0 k1 "key" siphash24               # a keyed 64-bit hash, safe against flooding
#   "123456789" crc32c putu cr          # 3808858755 (0xe3069283), Castagnoli's CRC
#   "hello" xxh64 putu cr               # xxHash64: fast, not cryptographic (xxh64_seed: with a seed)
#   "abc" buf sha512                    # the 64-byte digest (sha512_hex: 128 hex digits; the
#                                       # streaming words as SHA-256's, SHA512_CTX_SIZE)
#
#   32 alloc let digest in
#       "abc" digest sha256             # the 32-byte digest at digest
#       digest 32 64 alloc hex_encode write_buf cr ...
#   end
#
#   "abc" buf sha256_hex puts           # the 64 hex digits, written to buf (64 bytes)
#   "abc" buf sha1_hex puts             # SHA-1's 40 (sha1, sha1_init, ... as for SHA-256)
#
# Streaming: every hash can be fed in pieces.
#
#   FNV1A64_INIT "hello " fnv1a64_update "world" fnv1a64_update    # = "hello world" fnv1a64
#   0 "1234" crc32_update "56789" crc32_update                      # = "123456789" crc32
#
#   SHA256_CTX_SIZE alloc sha256_init
#   "ab" sha256_update "c" sha256_update
#   digest sha256_final                 # the digest of "abc"
#
# A SHA-256 context (SHA256_CTX_SIZE = 112 bytes, caller allocated):
#   [ctx + 0]   the state: eight 32-bit words
#   [ctx + 32]  bytes hashed so far
#   [ctx + 40]  bytes waiting in the block buffer
#   [ctx + 48]  the block buffer (64 bytes)
#
# The byte-order helpers (be16@ be32@ be64@ and their stores) are in
# mem.sl.

import stdlib.sl
import encoding.sl
import arr.sl
import secret.sl

const FNV1A64_INIT 0xcbf29ce484222325
const SHA256_CTX_SIZE 112
const SHA256_DIGEST_SIZE 32

# Static data of this module: the SHA-256 round constants, and room for the
# CRC-32 tables (filled on first use).
[*] -> [*]
word __hash_emit_data
    "align 16" ct-output-append-data
    # the label and all its values on one line
    "l2_sha256_k: dd 0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da, 0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070, 0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3, 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2" ct-output-append-data
    # the CRC-32 tables and the mark that they are filled
    "alignb 16" ct-output-append-bss
    # ... and what the processor can: 0 not asked yet, 1 the tables, 2 pclmulqdq
    "l2_crc32_table: resb 8200" ct-output-append-bss
    "align 16" ct-output-append-data
    "l2_crc32_folds: dq 0x154442bd4, 0x1c6e41596, 0x1751997d0, 0x0ccaa009e, 0x163cd6124, 0, 0x1db710641, 0x1f7011641, 0x00000000ffffffff, 0x00000000ffffffff" ct-output-append-data
end
immediate compile-only

__hash_emit_data

# ── Hex ───────────────────────────────────────────────────────

# ── FNV-1a ────────────────────────────────────────────────────

# Feeds len more bytes into an FNV-1a hash (start from FNV1A64_INIT).
[*, hash:int:rax, addr:ptr:rsi | len:int:rcx] -> [* | hash2:int:rax]
:asm fnv1a64_update {
    mov rdx, 0x100000001b3 ; the FNV prime
    test rcx, rcx
    jz .done
.loop:
    movzx edi, byte [rsi]
    xor rax, rdi
    imul rax, rdx
    inc rsi
    dec rcx
    jnz .loop
.done:
}
;

# The 64-bit FNV-1a hash of len bytes.
[*, addr:ptr | len:int] -> [* | hash:int]
word fnv1a64
    FNV1A64_INIT -rot fnv1a64_update
end

# ── CRC-32 ────────────────────────────────────────────────────

# Feeds len more bytes into a CRC-32 (IEEE 802.3, as zlib's crc32): start
# from 0, and the result of each call goes into the next.
#
# From 64 bytes on by pclmulqdq, where the processor has it: 64 bytes a turn are folded
# onto the next 64 (Gopal and others, "Fast CRC Computation for Generic Polynomials Using
# PCLMULQDQ Instruction", Intel 2009).
[*, crc:int:r9, addr:ptr:rsi | len:int:r8] -> [* | crc2:int:rax]
:asm crc32_update {
    lea rdi, [rel l2_crc32_table]
    cmp dword [rdi + 8192], 0
    jne .ready
    ; the tables, eight of 256 words: what a byte does to the CRC with 0 to
    ; 7 bytes after it (the mark that they are built is written last, so
    ; another thread that sees it sees them; two threads building them at
    ; once write the same values)
    xor ecx, ecx
.build:
    mov eax, ecx
    mov edx, 8
.bit:
    shr eax, 1
    jnc .no_xor
    xor eax, 0xEDB88320
.no_xor:
    dec edx
    jnz .bit
    mov [rdi + rcx*4], eax
    inc ecx
    cmp ecx, 256
    jb .build
.further:
    mov eax, [rdi + rcx*4 - 1024]
    movzx edx, al
    shr eax, 8
    xor eax, [rdi + rdx*4]
    mov [rdi + rcx*4], eax
    inc ecx
    cmp ecx, 2048
    jb .further
    mov dword [rdi + 8192], 1
.ready:
    mov eax, r9d
    mov r9, rdi
    not eax
    cmp r8, 64
    jl .tables
    cmp dword [r9 + 8196], 1
    je .tables
    ja .fold
    ; (cpuid is slow in a virtual machine: asked once)
    push rbx
    push rax
    mov eax, 1
    xor ecx, ecx
    cpuid
    pop rax
    pop rbx
    mov edx, 1
    and ecx, 0x80002
    cmp ecx, 0x80002
    jne .asked
    mov edx, 2
.asked:
    mov [r9 + 8196], edx
    cmp edx, 1
    je .tables
.fold:
    lea rdi, [rel l2_crc32_folds]
    movd xmm0, eax
    movdqu xmm1, [rsi]
    movdqu xmm2, [rsi + 16]
    movdqu xmm3, [rsi + 32]
    movdqu xmm4, [rsi + 48]
    pxor xmm1, xmm0
    movdqa xmm0, [rdi]
    add rsi, 64
    sub r8, 128
    jl .folded
.turn:
    movdqa xmm5, xmm1
    movdqa xmm6, xmm2
    movdqa xmm7, xmm3
    movdqa xmm8, xmm4
    pclmulqdq xmm1, xmm0, 0
    pclmulqdq xmm2, xmm0, 0
    pclmulqdq xmm3, xmm0, 0
    pclmulqdq xmm4, xmm0, 0
    pclmulqdq xmm5, xmm0, 17
    pclmulqdq xmm6, xmm0, 17
    pclmulqdq xmm7, xmm0, 17
    pclmulqdq xmm8, xmm0, 17
    pxor xmm1, xmm5
    pxor xmm2, xmm6
    pxor xmm3, xmm7
    pxor xmm4, xmm8
    movdqu xmm5, [rsi]
    movdqu xmm6, [rsi + 16]
    movdqu xmm7, [rsi + 32]
    movdqu xmm8, [rsi + 48]
    pxor xmm1, xmm5
    pxor xmm2, xmm6
    pxor xmm3, xmm7
    pxor xmm4, xmm8
    add rsi, 64
    sub r8, 64
    jge .turn
.folded:
    ; the four become one, then 16 bytes a turn
    movdqa xmm0, [rdi + 16]
    movdqa xmm5, xmm1
    pclmulqdq xmm1, xmm0, 0
    pclmulqdq xmm5, xmm0, 17
    pxor xmm1, xmm5
    pxor xmm1, xmm2
    movdqa xmm5, xmm1
    pclmulqdq xmm1, xmm0, 0
    pclmulqdq xmm5, xmm0, 17
    pxor xmm1, xmm5
    pxor xmm1, xmm3
    movdqa xmm5, xmm1
    pclmulqdq xmm1, xmm0, 0
    pclmulqdq xmm5, xmm0, 17
    pxor xmm1, xmm5
    pxor xmm1, xmm4
    add r8, 48
    jl .one
.sixteen:
    movdqa xmm5, xmm1
    pclmulqdq xmm1, xmm0, 0
    pclmulqdq xmm5, xmm0, 17
    pxor xmm1, xmm5
    movdqu xmm5, [rsi]
    pxor xmm1, xmm5
    add rsi, 16
    sub r8, 16
    jge .sixteen
.one:
    ; 128 bits to 64, and those to 32
    movdqa xmm3, [rdi + 64]
    movdqa xmm2, xmm1
    pclmulqdq xmm2, xmm0, 16
    psrldq xmm1, 8
    pxor xmm1, xmm2
    movdqa xmm0, [rdi + 32]
    movdqa xmm2, xmm1
    psrldq xmm2, 4
    pand xmm1, xmm3
    pclmulqdq xmm1, xmm0, 0
    pxor xmm1, xmm2
    movdqa xmm0, [rdi + 48]
    movdqa xmm2, xmm1
    pand xmm2, xmm3
    pclmulqdq xmm2, xmm0, 16
    pand xmm2, xmm3
    pclmulqdq xmm2, xmm0, 0
    pxor xmm1, xmm2
    pextrd eax, xmm1, 1
    add r8, 16
.tables:
    sub r8, 8
    jl .rest
.words:
    ; 8 bytes a turn
    mov ecx, [rsi + 4]
    xor eax, [rsi]
    movzx edx, al
    movzx edi, ah
    mov r10d, [r9 + rdx*4 + 7168]
    shr eax, 16
    xor r10d, [r9 + rdi*4 + 6144]
    movzx edx, al
    movzx edi, ah
    xor r10d, [r9 + rdx*4 + 5120]
    movzx edx, cl
    xor r10d, [r9 + rdi*4 + 4096]
    movzx edi, ch
    xor r10d, [r9 + rdx*4 + 3072]
    shr ecx, 16
    xor r10d, [r9 + rdi*4 + 2048]
    movzx edx, cl
    movzx edi, ch
    xor r10d, [r9 + rdx*4 + 1024]
    mov eax, r10d
    xor eax, [r9 + rdi*4]
    add rsi, 8
    sub r8, 8
    jge .words
.rest:
    add r8, 8
    jle .done
.byte:
    movzx edx, byte [rsi]
    xor dl, al
    shr eax, 8
    xor eax, [r9 + rdx*4]
    inc rsi
    dec r8
    jnz .byte
.done:
    not eax
}
;

# The CRC-32 of len bytes, 0 .. 2^32-1.
[*, addr:ptr | len:int] -> [* | crc:int]
word crc32
    0 -rot crc32_update
end

# ── SipHash-2-4 ───────────────────────────────────────────────

# SipHash-2-4 of len bytes with the 128-bit key k0 k1 (k0 holds key bytes
# 0..7 little-endian, k1 bytes 8..15).
[*, k0:int:r8, k1:int:r9, addr:ptr:rsi | len:int:rdi] -> [* | hash:int:rax]
:asm siphash24 {
    push r14
    mov r11, r9
    mov r10, r8
    mov rax, 0x736f6d6570736575
    xor r8, rax            ; v0
    mov rax, 0x646f72616e646f6d
    xor r9, rax            ; v1
    mov rax, 0x6c7967656e657261
    xor r10, rax           ; v2
    mov rax, 0x7465646279746573
    xor r11, rax           ; v3
    mov rcx, rdi
    shr rcx, 3             ; whole 8-byte words
    xor ebx, ebx           ; 0: words, 1: the last word, 2: finalization
.next:
    test rcx, rcx
    jz .tail
    mov rax, [rsi]
    add rsi, 8
    dec rcx
    jmp .absorb
.tail:
    mov rax, rdi
    shl rax, 56            ; the length's low byte in the top byte
    mov rdx, rdi
    and rdx, 7             ; bytes left
.tail_byte:
    test rdx, rdx
    jz .tail_done
    dec rdx
    movzx r14, byte [rsi + rdx]
    lea rcx, [rdx*8]
    shl r14, cl
    or rax, r14
    jmp .tail_byte
.tail_done:
    mov ebx, 1
.absorb:
    xor r11, rax
    mov edx, 2
.round:
    add r8, r9
    rol r9, 13
    xor r9, r8
    rol r8, 32
    add r10, r11
    rol r11, 16
    xor r11, r10
    add r8, r11
    rol r11, 21
    xor r11, r8
    add r10, r9
    rol r9, 17
    xor r9, r10
    rol r10, 32
    dec edx
    jnz .round
    cmp ebx, 2
    je .final
    xor r8, rax
    test ebx, ebx
    jz .next
    xor r10, 0xff
    mov ebx, 2
    mov edx, 4
    jmp .round
.final:
    mov rax, r8
    xor rax, r9
    xor rax, r10
    xor rax, r11
    pop r14
}
;

# ── SHA-256 ───────────────────────────────────────────────────

# Starts a new hash in the context.
[* | ctx:ptr:rdi] -> [* | ctx:ptr]
:asm sha256_init {
    mov dword [rdi], 0x6a09e667
    mov dword [rdi + 4], 0xbb67ae85
    mov dword [rdi + 8], 0x3c6ef372
    mov dword [rdi + 12], 0xa54ff53a
    mov dword [rdi + 16], 0x510e527f
    mov dword [rdi + 20], 0x9b05688c
    mov dword [rdi + 24], 0x1f83d9ab
    mov dword [rdi + 28], 0x5be0cd19
    mov qword [rdi + 32], 0
    mov qword [rdi + 40], 0
}
;

# The SHA-256 compression function: mixes one 64-byte block into the eight
# 32-bit words of state.
[*, state:ptr:rdi | block:ptr:rsi] -> [*]
:asm sha256_compress {
    push rbx
    push rbp
    push r14
    push r15
    push rdi
    sub rsp, 256            ; the message schedule, the constants added to it
    lea r15, [rel l2_sha256_k]
    ; the block's words, the bytes of each turned round
    movdqu xmm0, [rsi + 0]
    movdqa xmm4, xmm0
    psrlw xmm0, 8
    psllw xmm4, 8
    por xmm0, xmm4
    pshuflw xmm0, xmm0, 0xb1
    pshufhw xmm0, xmm0, 0xb1
    movdqu xmm4, [r15 + 0]
    paddd xmm4, xmm0
    movdqu [rsp + 0], xmm4
    movdqu xmm1, [rsi + 16]
    movdqa xmm4, xmm1
    psrlw xmm1, 8
    psllw xmm4, 8
    por xmm1, xmm4
    pshuflw xmm1, xmm1, 0xb1
    pshufhw xmm1, xmm1, 0xb1
    movdqu xmm4, [r15 + 16]
    paddd xmm4, xmm1
    movdqu [rsp + 16], xmm4
    movdqu xmm2, [rsi + 32]
    movdqa xmm4, xmm2
    psrlw xmm2, 8
    psllw xmm4, 8
    por xmm2, xmm4
    pshuflw xmm2, xmm2, 0xb1
    pshufhw xmm2, xmm2, 0xb1
    movdqu xmm4, [r15 + 32]
    paddd xmm4, xmm2
    movdqu [rsp + 32], xmm4
    movdqu xmm3, [rsi + 48]
    movdqa xmm4, xmm3
    psrlw xmm3, 8
    psllw xmm4, 8
    por xmm3, xmm4
    pshuflw xmm3, xmm3, 0xb1
    pshufhw xmm3, xmm3, 0xb1
    movdqu xmm4, [r15 + 48]
    paddd xmm4, xmm3
    movdqu [rsp + 48], xmm4
    mov rdi, [rsp + 256]     ; the state
    mov eax, [rdi]
    mov ebx, [rdi + 4]
    mov ecx, [rdi + 8]
    mov edx, [rdi + 12]
    mov r8d, [rdi + 16]
    mov r9d, [rdi + 20]
    mov r10d, [rdi + 24]
    mov r11d, [rdi + 28]
    xor esi, esi
    mov ebp, ebx             ; b ^ c, then each round's a ^ b
    xor ebp, ecx
.rounds:                   ; eight rounds, the registers' roles moved on by one after each
    cmp esi, 192
    jae .mix
    ; the eight words after the next eight
    movdqa xmm4, xmm0         ; t-15 to t-12
    movss xmm4, xmm1
    pshufd xmm4, xmm4, 0x39
    movdqa xmm5, xmm2         ; t-7 to t-4
    movss xmm5, xmm3
    pshufd xmm5, xmm5, 0x39
    paddd xmm0, xmm5
    movdqa xmm5, xmm4         ; ror 7 ^ ror 18 ^ shr 3
    movdqa xmm6, xmm4
    psrld xmm4, 3
    psrld xmm5, 7
    pslld xmm6, 14
    pxor xmm4, xmm5
    psrld xmm5, 11
    pxor xmm4, xmm6
    pslld xmm6, 11
    pxor xmm4, xmm5
    pxor xmm4, xmm6
    paddd xmm0, xmm4
    pshufd xmm4, xmm3, 0xfa   ; t-2 and t-1: ror 17 ^ ror 19 ^ shr 10
    movdqa xmm5, xmm4
    psrld xmm4, 10
    psrlq xmm5, 17
    pxor xmm4, xmm5
    psrlq xmm5, 2
    pxor xmm4, xmm5
    pshufd xmm4, xmm4, 0x80
    psrldq xmm4, 8
    paddd xmm0, xmm4
    pshufd xmm4, xmm0, 0x50   ; the same of the two just made
    movdqa xmm5, xmm4
    psrld xmm4, 10
    psrlq xmm5, 17
    pxor xmm4, xmm5
    psrlq xmm5, 2
    pxor xmm4, xmm5
    pshufd xmm4, xmm4, 0x08
    pslldq xmm4, 8
    paddd xmm0, xmm4
    movdqu xmm5, [r15 + rsi + 64]
    paddd xmm5, xmm0
    movdqu [rsp + rsi + 64], xmm5
    movdqa xmm4, xmm1         ; t-15 to t-12
    movss xmm4, xmm2
    pshufd xmm4, xmm4, 0x39
    movdqa xmm5, xmm3         ; t-7 to t-4
    movss xmm5, xmm0
    pshufd xmm5, xmm5, 0x39
    paddd xmm1, xmm5
    movdqa xmm5, xmm4         ; ror 7 ^ ror 18 ^ shr 3
    movdqa xmm6, xmm4
    psrld xmm4, 3
    psrld xmm5, 7
    pslld xmm6, 14
    pxor xmm4, xmm5
    psrld xmm5, 11
    pxor xmm4, xmm6
    pslld xmm6, 11
    pxor xmm4, xmm5
    pxor xmm4, xmm6
    paddd xmm1, xmm4
    pshufd xmm4, xmm0, 0xfa   ; t-2 and t-1: ror 17 ^ ror 19 ^ shr 10
    movdqa xmm5, xmm4
    psrld xmm4, 10
    psrlq xmm5, 17
    pxor xmm4, xmm5
    psrlq xmm5, 2
    pxor xmm4, xmm5
    pshufd xmm4, xmm4, 0x80
    psrldq xmm4, 8
    paddd xmm1, xmm4
    pshufd xmm4, xmm1, 0x50   ; the same of the two just made
    movdqa xmm5, xmm4
    psrld xmm4, 10
    psrlq xmm5, 17
    pxor xmm4, xmm5
    psrlq xmm5, 2
    pxor xmm4, xmm5
    pshufd xmm4, xmm4, 0x08
    pslldq xmm4, 8
    paddd xmm1, xmm4
    movdqu xmm5, [r15 + rsi + 80]
    paddd xmm5, xmm1
    movdqu [rsp + rsi + 80], xmm5
    movdqa xmm4, xmm0         ; (the four in their order again)
    movdqa xmm0, xmm2
    movdqa xmm2, xmm4
    movdqa xmm4, xmm1
    movdqa xmm1, xmm3
    movdqa xmm3, xmm4
.mix:
    mov edi, r8d
    mov r14d, r9d
    ror edi, 14
    xor r14d, r10d
    xor edi, r8d
    and r14d, r8d
    ror edi, 5
    xor r14d, r10d
    xor edi, r8d
    add r11d, r14d
    ror edi, 6
    add r11d, [rsp + rsi]
    add r11d, edi
    mov edi, eax
    mov r14d, eax
    ror edi, 9
    xor r14d, ebx
    xor edi, eax
    and ebp, r14d
    ror edi, 11
    xor ebp, ebx
    xor edi, eax
    add edx, r11d
    ror edi, 2
    add r11d, ebp
    mov ebp, r14d
    add r11d, edi
    mov edi, edx
    mov r14d, r8d
    ror edi, 14
    xor r14d, r9d
    xor edi, edx
    and r14d, edx
    ror edi, 5
    xor r14d, r9d
    xor edi, edx
    add r10d, r14d
    ror edi, 6
    add r10d, [rsp + rsi + 4]
    add r10d, edi
    mov edi, r11d
    mov r14d, r11d
    ror edi, 9
    xor r14d, eax
    xor edi, r11d
    and ebp, r14d
    ror edi, 11
    xor ebp, eax
    xor edi, r11d
    add ecx, r10d
    ror edi, 2
    add r10d, ebp
    mov ebp, r14d
    add r10d, edi
    mov edi, ecx
    mov r14d, edx
    ror edi, 14
    xor r14d, r8d
    xor edi, ecx
    and r14d, ecx
    ror edi, 5
    xor r14d, r8d
    xor edi, ecx
    add r9d, r14d
    ror edi, 6
    add r9d, [rsp + rsi + 8]
    add r9d, edi
    mov edi, r10d
    mov r14d, r10d
    ror edi, 9
    xor r14d, r11d
    xor edi, r10d
    and ebp, r14d
    ror edi, 11
    xor ebp, r11d
    xor edi, r10d
    add ebx, r9d
    ror edi, 2
    add r9d, ebp
    mov ebp, r14d
    add r9d, edi
    mov edi, ebx
    mov r14d, ecx
    ror edi, 14
    xor r14d, edx
    xor edi, ebx
    and r14d, ebx
    ror edi, 5
    xor r14d, edx
    xor edi, ebx
    add r8d, r14d
    ror edi, 6
    add r8d, [rsp + rsi + 12]
    add r8d, edi
    mov edi, r9d
    mov r14d, r9d
    ror edi, 9
    xor r14d, r10d
    xor edi, r9d
    and ebp, r14d
    ror edi, 11
    xor ebp, r10d
    xor edi, r9d
    add eax, r8d
    ror edi, 2
    add r8d, ebp
    mov ebp, r14d
    add r8d, edi
    mov edi, eax
    mov r14d, ebx
    ror edi, 14
    xor r14d, ecx
    xor edi, eax
    and r14d, eax
    ror edi, 5
    xor r14d, ecx
    xor edi, eax
    add edx, r14d
    ror edi, 6
    add edx, [rsp + rsi + 16]
    add edx, edi
    mov edi, r8d
    mov r14d, r8d
    ror edi, 9
    xor r14d, r9d
    xor edi, r8d
    and ebp, r14d
    ror edi, 11
    xor ebp, r9d
    xor edi, r8d
    add r11d, edx
    ror edi, 2
    add edx, ebp
    mov ebp, r14d
    add edx, edi
    mov edi, r11d
    mov r14d, eax
    ror edi, 14
    xor r14d, ebx
    xor edi, r11d
    and r14d, r11d
    ror edi, 5
    xor r14d, ebx
    xor edi, r11d
    add ecx, r14d
    ror edi, 6
    add ecx, [rsp + rsi + 20]
    add ecx, edi
    mov edi, edx
    mov r14d, edx
    ror edi, 9
    xor r14d, r8d
    xor edi, edx
    and ebp, r14d
    ror edi, 11
    xor ebp, r8d
    xor edi, edx
    add r10d, ecx
    ror edi, 2
    add ecx, ebp
    mov ebp, r14d
    add ecx, edi
    mov edi, r10d
    mov r14d, r11d
    ror edi, 14
    xor r14d, eax
    xor edi, r10d
    and r14d, r10d
    ror edi, 5
    xor r14d, eax
    xor edi, r10d
    add ebx, r14d
    ror edi, 6
    add ebx, [rsp + rsi + 24]
    add ebx, edi
    mov edi, ecx
    mov r14d, ecx
    ror edi, 9
    xor r14d, edx
    xor edi, ecx
    and ebp, r14d
    ror edi, 11
    xor ebp, edx
    xor edi, ecx
    add r9d, ebx
    ror edi, 2
    add ebx, ebp
    mov ebp, r14d
    add ebx, edi
    mov edi, r9d
    mov r14d, r10d
    ror edi, 14
    xor r14d, r11d
    xor edi, r9d
    and r14d, r9d
    ror edi, 5
    xor r14d, r11d
    xor edi, r9d
    add eax, r14d
    ror edi, 6
    add eax, [rsp + rsi + 28]
    add eax, edi
    mov edi, ebx
    mov r14d, ebx
    ror edi, 9
    xor r14d, ecx
    xor edi, ebx
    and ebp, r14d
    ror edi, 11
    xor ebp, ecx
    xor edi, ebx
    add r8d, eax
    ror edi, 2
    add eax, ebp
    mov ebp, r14d
    add eax, edi
    add esi, 32
    cmp esi, 256
    jb .rounds
    mov rdi, [rsp + 256]
    add [rdi], eax
    add [rdi + 4], ebx
    add [rdi + 8], ecx
    add [rdi + 12], edx
    add [rdi + 16], r8d
    add [rdi + 20], r9d
    add [rdi + 24], r10d
    add [rdi + 28], r11d
    add rsp, 264
    pop r15
    pop r14
    pop rbp
    pop rbx
}
;

# Feeds len more bytes into the hash.
[*, ctx:ptr, addr:ptr | len:int] -> [* | ctx:ptr]
word sha256_update
    let ctx p n in
        ctx 32 + dup @ n + !
        while n 0 > do
            ctx 40 + @ 0 == n 64 >= and if
                # a whole block straight from the input
                ctx p sha256_compress
                64 p+!
                -64 n+!
            else
                64 ctx 40 + @ - n min let take in
                    ctx 48 + ctx 40 + @ + p take memcpy 2drop
                    ctx 40 + dup @ take + !
                    take p+!
                    n take - n!
                end
                ctx 40 + @ 64 == if
                    ctx dup 48 + sha256_compress
                    ctx 40 + 0 !
                end
            end
        end
        ctx
    end
end

# Writes the state as the 32-byte big-endian digest.
[*, ctx:ptr:rsi | out:ptr:rdi] -> [*]
:asm __sha256_digest {
    xor ecx, ecx
.loop:
    mov eax, [rsi + rcx*4]
    bswap eax
    mov [rdi + rcx*4], eax
    inc ecx
    cmp ecx, 8
    jb .loop
}
;

# Finishes the hash and writes the 32-byte digest at out.  The context can
# be started again with sha256_init.
[*, ctx:ptr | out:ptr] -> [*]
word sha256_final
    let ctx out in
        ctx 40 + @ let used in
            # the 1 bit after the message, then zeros up to the length field
            ctx 48 + used + 0x80 u8!
            1 used+!
            used 56 > if
                ctx 48 + used + 64 used - memzero
                ctx dup 48 + sha256_compress
                0 used!
            end
            ctx 48 + used + 56 used - memzero
            ctx 104 + ctx 32 + @ 8 * be64!
            ctx dup 48 + sha256_compress
        end
        ctx out __sha256_digest
    end
end

# The context used by sha256 and sha256_hex, followed by 32 bytes for a digest.
[*] -> [* | addr:ptr:rax]
:asm __sha256_tmp {
    lea rax, [rel __tls_main]
    cmp qword [rel l2_tls_on], 0
    je .tls1
    mov rax, [gs:8]
.tls1:
    add rax, 416
}
;

# Writes the 32-byte SHA-256 digest of len bytes at out.
[*, addr:ptr, len:int | out:ptr] -> [*]
word sha256
    >r __sha256_tmp sha256_init -rot sha256_update r> sha256_final
end

# Writes the SHA-256 digest of len bytes at out as 64 lowercase hex digits,
# and leaves that string.
[*, addr:ptr, len:int | out:ptr] -> [*, out:ptr | hex_len:int]
word sha256_hex
    >r __sha256_tmp SHA256_CTX_SIZE + sha256
    __sha256_tmp SHA256_CTX_SIZE + SHA256_DIGEST_SIZE r> hex_encode
end

# ── SHA-1 ─────────────────────────────────────────────────────
# Not for security (collisions are known): for names and checks that other
# tools compute with SHA-1, such as git's object ids.  A SHA-1 context has
# the layout of a SHA-256 one (SHA1_CTX_SIZE = 112 bytes), its state the
# first five words.

# Starts a new SHA-1 hash in the context.
[* | ctx:ptr:rdi] -> [* | ctx:ptr]
:asm sha1_init {
    mov dword [rdi], 0x67452301
    mov dword [rdi + 4], 0xefcdab89
    mov dword [rdi + 8], 0x98badcfe
    mov dword [rdi + 12], 0x10325476
    mov dword [rdi + 16], 0xc3d2e1f0
    mov qword [rdi + 32], 0
    mov qword [rdi + 40], 0
}
;

# The SHA-1 compression function: mixes one 64-byte block into the five
# 32-bit words of state.
[*, state:ptr:rdi | block:ptr:rsi] -> [*]
:asm sha1_compress {
    push rbx
    push rbp
    sub rsp, 640            ; the message schedule, 80 words: with the constants, and without
    mov eax, 0x5a827999
    movd xmm7, eax
    pshufd xmm7, xmm7, 0
    ; the block's words, the bytes of each turned round
    movdqu xmm0, [rsi + 0]
    movdqa xmm4, xmm0
    psrlw xmm0, 8
    psllw xmm4, 8
    por xmm0, xmm4
    pshuflw xmm0, xmm0, 0xb1
    pshufhw xmm0, xmm0, 0xb1
    movdqu [rsp + 320], xmm0
    movdqa xmm4, xmm0
    paddd xmm4, xmm7
    movdqu [rsp + 0], xmm4
    movdqu xmm1, [rsi + 16]
    movdqa xmm4, xmm1
    psrlw xmm1, 8
    psllw xmm4, 8
    por xmm1, xmm4
    pshuflw xmm1, xmm1, 0xb1
    pshufhw xmm1, xmm1, 0xb1
    movdqu [rsp + 336], xmm1
    movdqa xmm4, xmm1
    paddd xmm4, xmm7
    movdqu [rsp + 16], xmm4
    movdqu xmm2, [rsi + 32]
    movdqa xmm4, xmm2
    psrlw xmm2, 8
    psllw xmm4, 8
    por xmm2, xmm4
    pshuflw xmm2, xmm2, 0xb1
    pshufhw xmm2, xmm2, 0xb1
    movdqu [rsp + 352], xmm2
    movdqa xmm4, xmm2
    paddd xmm4, xmm7
    movdqu [rsp + 32], xmm4
    movdqu xmm3, [rsi + 48]
    movdqa xmm4, xmm3
    psrlw xmm3, 8
    psllw xmm4, 8
    por xmm3, xmm4
    pshuflw xmm3, xmm3, 0xb1
    pshufhw xmm3, xmm3, 0xb1
    movdqu [rsp + 368], xmm3
    movdqa xmm4, xmm3
    paddd xmm4, xmm7
    movdqu [rsp + 48], xmm4
    ; four words, the last of which needs the first
    movdqa xmm4, xmm0
    shufpd xmm4, xmm1, 1      ; t-14
    pxor xmm0, xmm2         ; t-16, t-8
    movdqa xmm5, xmm3
    psrldq xmm5, 4            ; t-3
    pxor xmm0, xmm4
    pxor xmm0, xmm5
    movdqa xmm4, xmm0
    movdqa xmm5, xmm0
    pslldq xmm4, 12
    psrld xmm5, 31
    paddd xmm0, xmm0
    por xmm0, xmm5
    movdqa xmm5, xmm4
    psrld xmm4, 30
    pslld xmm5, 2
    pxor xmm0, xmm4
    pxor xmm0, xmm5
    movdqu [rsp + 384], xmm0
    movdqa xmm4, xmm0
    paddd xmm4, xmm7
    movdqu [rsp + 64], xmm4
    mov eax, 0x6ed9eba1
    movd xmm7, eax
    pshufd xmm7, xmm7, 0
    movdqa xmm4, xmm1
    shufpd xmm4, xmm2, 1      ; t-14
    pxor xmm1, xmm3         ; t-16, t-8
    movdqa xmm5, xmm0
    psrldq xmm5, 4            ; t-3
    pxor xmm1, xmm4
    pxor xmm1, xmm5
    movdqa xmm4, xmm1
    movdqa xmm5, xmm1
    pslldq xmm4, 12
    psrld xmm5, 31
    paddd xmm1, xmm1
    por xmm1, xmm5
    movdqa xmm5, xmm4
    psrld xmm4, 30
    pslld xmm5, 2
    pxor xmm1, xmm4
    pxor xmm1, xmm5
    movdqu [rsp + 400], xmm1
    movdqa xmm4, xmm1
    paddd xmm4, xmm7
    movdqu [rsp + 80], xmm4
    movdqa xmm4, xmm2
    shufpd xmm4, xmm3, 1      ; t-14
    pxor xmm2, xmm0         ; t-16, t-8
    movdqa xmm5, xmm1
    psrldq xmm5, 4            ; t-3
    pxor xmm2, xmm4
    pxor xmm2, xmm5
    movdqa xmm4, xmm2
    movdqa xmm5, xmm2
    pslldq xmm4, 12
    psrld xmm5, 31
    paddd xmm2, xmm2
    por xmm2, xmm5
    movdqa xmm5, xmm4
    psrld xmm4, 30
    pslld xmm5, 2
    pxor xmm2, xmm4
    pxor xmm2, xmm5
    movdqu [rsp + 416], xmm2
    movdqa xmm4, xmm2
    paddd xmm4, xmm7
    movdqu [rsp + 96], xmm4
    movdqa xmm4, xmm3
    shufpd xmm4, xmm0, 1      ; t-14
    pxor xmm3, xmm1         ; t-16, t-8
    movdqa xmm5, xmm2
    psrldq xmm5, 4            ; t-3
    pxor xmm3, xmm4
    pxor xmm3, xmm5
    movdqa xmm4, xmm3
    movdqa xmm5, xmm3
    pslldq xmm4, 12
    psrld xmm5, 31
    paddd xmm3, xmm3
    por xmm3, xmm5
    movdqa xmm5, xmm4
    psrld xmm4, 30
    pslld xmm5, 2
    pxor xmm3, xmm4
    pxor xmm3, xmm5
    movdqu [rsp + 432], xmm3
    movdqa xmm4, xmm3
    paddd xmm4, xmm7
    movdqu [rsp + 112], xmm4
    mov ecx, 128              ; from the 33rd word on: rol(t-6 ^ t-16 ^ t-28 ^ t-32, 2)
.expand1:
    shufpd xmm2, xmm3, 1
    movdqu xmm4, [rsp + rcx + 256]
    movdqu xmm5, [rsp + rcx + 208]
    movdqu xmm6, [rsp + rcx + 192]
    pxor xmm2, xmm4
    pxor xmm5, xmm6
    pxor xmm2, xmm5
    movdqa xmm4, xmm2
    psrld xmm2, 30
    pslld xmm4, 2
    por xmm4, xmm2
    movdqu [rsp + rcx + 320], xmm4
    movdqa xmm2, xmm3
    movdqa xmm3, xmm4
    paddd xmm4, xmm7
    movdqu [rsp + rcx], xmm4
    add ecx, 16
    cmp ecx, 160
    jb .expand1
    mov eax, 0x8f1bbcdc
    movd xmm7, eax
    pshufd xmm7, xmm7, 0
.expand2:
    shufpd xmm2, xmm3, 1
    movdqu xmm4, [rsp + rcx + 256]
    movdqu xmm5, [rsp + rcx + 208]
    movdqu xmm6, [rsp + rcx + 192]
    pxor xmm2, xmm4
    pxor xmm5, xmm6
    pxor xmm2, xmm5
    movdqa xmm4, xmm2
    psrld xmm2, 30
    pslld xmm4, 2
    por xmm4, xmm2
    movdqu [rsp + rcx + 320], xmm4
    movdqa xmm2, xmm3
    movdqa xmm3, xmm4
    paddd xmm4, xmm7
    movdqu [rsp + rcx], xmm4
    add ecx, 16
    cmp ecx, 240
    jb .expand2
    mov eax, 0xca62c1d6
    movd xmm7, eax
    pshufd xmm7, xmm7, 0
.expand3:
    shufpd xmm2, xmm3, 1
    movdqu xmm4, [rsp + rcx + 256]
    movdqu xmm5, [rsp + rcx + 208]
    movdqu xmm6, [rsp + rcx + 192]
    pxor xmm2, xmm4
    pxor xmm5, xmm6
    pxor xmm2, xmm5
    movdqa xmm4, xmm2
    psrld xmm2, 30
    pslld xmm4, 2
    por xmm4, xmm2
    movdqu [rsp + rcx + 320], xmm4
    movdqa xmm2, xmm3
    movdqa xmm3, xmm4
    paddd xmm4, xmm7
    movdqu [rsp + rcx], xmm4
    add ecx, 16
    cmp ecx, 320
    jb .expand3
    mov eax, [rdi]          ; a, b, c, d, e
    mov ebx, [rdi + 4]
    mov ecx, [rdi + 8]
    mov edx, [rdi + 12]
    mov ebp, [rdi + 16]
    xor esi, esi
.choose:                   ; five rounds with d ^ (b & (c ^ d))
    add ebp, [rsp + rsi]
    mov r8d, ecx
    xor r8d, edx
    and r8d, ebx
    mov r9d, eax
    xor r8d, edx
    rol r9d, 5
    add ebp, r8d
    ror ebx, 2
    add ebp, r9d
    add edx, [rsp + rsi + 4]
    mov r8d, ebx
    xor r8d, ecx
    and r8d, eax
    mov r9d, ebp
    xor r8d, ecx
    rol r9d, 5
    add edx, r8d
    ror eax, 2
    add edx, r9d
    add ecx, [rsp + rsi + 8]
    mov r8d, eax
    xor r8d, ebx
    and r8d, ebp
    mov r9d, edx
    xor r8d, ebx
    rol r9d, 5
    add ecx, r8d
    ror ebp, 2
    add ecx, r9d
    add ebx, [rsp + rsi + 12]
    mov r8d, ebp
    xor r8d, eax
    and r8d, edx
    mov r9d, ecx
    xor r8d, eax
    rol r9d, 5
    add ebx, r8d
    ror edx, 2
    add ebx, r9d
    add eax, [rsp + rsi + 16]
    mov r8d, edx
    xor r8d, ebp
    and r8d, ecx
    mov r9d, ebx
    xor r8d, ebp
    rol r9d, 5
    add eax, r8d
    ror ecx, 2
    add eax, r9d
    add esi, 20
    cmp esi, 80
    jb .choose
.parity:                   ; five rounds with b ^ c ^ d
    add ebp, [rsp + rsi]
    mov r8d, ecx
    xor r8d, edx
    mov r9d, eax
    xor r8d, ebx
    rol r9d, 5
    add ebp, r8d
    ror ebx, 2
    add ebp, r9d
    add edx, [rsp + rsi + 4]
    mov r8d, ebx
    xor r8d, ecx
    mov r9d, ebp
    xor r8d, eax
    rol r9d, 5
    add edx, r8d
    ror eax, 2
    add edx, r9d
    add ecx, [rsp + rsi + 8]
    mov r8d, eax
    xor r8d, ebx
    mov r9d, edx
    xor r8d, ebp
    rol r9d, 5
    add ecx, r8d
    ror ebp, 2
    add ecx, r9d
    add ebx, [rsp + rsi + 12]
    mov r8d, ebp
    xor r8d, eax
    mov r9d, ecx
    xor r8d, edx
    rol r9d, 5
    add ebx, r8d
    ror edx, 2
    add ebx, r9d
    add eax, [rsp + rsi + 16]
    mov r8d, edx
    xor r8d, ebp
    mov r9d, ebx
    xor r8d, ecx
    rol r9d, 5
    add eax, r8d
    ror ecx, 2
    add eax, r9d
    add esi, 20
    cmp esi, 160
    jb .parity
.majority:                 ; five rounds with (b & c) + ((b ^ c) & d)
    add ebp, [rsp + rsi]
    mov r8d, ecx
    mov r10d, ecx
    xor r8d, ebx
    and r10d, ebx
    and r8d, edx
    mov r9d, eax
    add ebp, r10d
    rol r9d, 5
    add ebp, r8d
    ror ebx, 2
    add ebp, r9d
    add edx, [rsp + rsi + 4]
    mov r8d, ebx
    mov r10d, ebx
    xor r8d, eax
    and r10d, eax
    and r8d, ecx
    mov r9d, ebp
    add edx, r10d
    rol r9d, 5
    add edx, r8d
    ror eax, 2
    add edx, r9d
    add ecx, [rsp + rsi + 8]
    mov r8d, eax
    mov r10d, eax
    xor r8d, ebp
    and r10d, ebp
    and r8d, ebx
    mov r9d, edx
    add ecx, r10d
    rol r9d, 5
    add ecx, r8d
    ror ebp, 2
    add ecx, r9d
    add ebx, [rsp + rsi + 12]
    mov r8d, ebp
    mov r10d, ebp
    xor r8d, edx
    and r10d, edx
    and r8d, eax
    mov r9d, ecx
    add ebx, r10d
    rol r9d, 5
    add ebx, r8d
    ror edx, 2
    add ebx, r9d
    add eax, [rsp + rsi + 16]
    mov r8d, edx
    mov r10d, edx
    xor r8d, ecx
    and r10d, ecx
    and r8d, ebp
    mov r9d, ebx
    add eax, r10d
    rol r9d, 5
    add eax, r8d
    ror ecx, 2
    add eax, r9d
    add esi, 20
    cmp esi, 240
    jb .majority
.last:                     ; five rounds with b ^ c ^ d
    add ebp, [rsp + rsi]
    mov r8d, ecx
    xor r8d, edx
    mov r9d, eax
    xor r8d, ebx
    rol r9d, 5
    add ebp, r8d
    ror ebx, 2
    add ebp, r9d
    add edx, [rsp + rsi + 4]
    mov r8d, ebx
    xor r8d, ecx
    mov r9d, ebp
    xor r8d, eax
    rol r9d, 5
    add edx, r8d
    ror eax, 2
    add edx, r9d
    add ecx, [rsp + rsi + 8]
    mov r8d, eax
    xor r8d, ebx
    mov r9d, edx
    xor r8d, ebp
    rol r9d, 5
    add ecx, r8d
    ror ebp, 2
    add ecx, r9d
    add ebx, [rsp + rsi + 12]
    mov r8d, ebp
    xor r8d, eax
    mov r9d, ecx
    xor r8d, edx
    rol r9d, 5
    add ebx, r8d
    ror edx, 2
    add ebx, r9d
    add eax, [rsp + rsi + 16]
    mov r8d, edx
    xor r8d, ebp
    mov r9d, ebx
    xor r8d, ecx
    rol r9d, 5
    add eax, r8d
    ror ecx, 2
    add eax, r9d
    add esi, 20
    cmp esi, 320
    jb .last
    add [rdi], eax
    add [rdi + 4], ebx
    add [rdi + 8], ecx
    add [rdi + 12], edx
    add [rdi + 16], ebp
    add rsp, 640
    pop rbp
    pop rbx
}
;

const SHA1_CTX_SIZE 112
const SHA1_DIGEST_SIZE 20

# Feeds len more bytes into the SHA-1 hash.
[*, ctx:ptr, addr:ptr | len:int] -> [* | ctx:ptr]
word sha1_update
    let ctx p n in
        ctx 32 + dup @ n + !
        while n 0 > do
            ctx 40 + @ 0 == n 64 >= and if
                ctx p sha1_compress
                64 p+!
                -64 n+!
            else
                64 ctx 40 + @ - n min let take in
                    ctx 48 + ctx 40 + @ + p take memcpy 2drop
                    ctx 40 + dup @ take + !
                    take p+!
                    n take - n!
                end
                ctx 40 + @ 64 == if
                    ctx dup 48 + sha1_compress
                    ctx 40 + 0 !
                end
            end
        end
        ctx
    end
end

# Writes the state as the 20-byte big-endian digest.
[*, ctx:ptr:rsi | out:ptr:rdi] -> [*]
:asm __sha1_digest {
    xor ecx, ecx
.loop:
    mov eax, [rsi + rcx*4]
    bswap eax
    mov [rdi + rcx*4], eax
    inc ecx
    cmp ecx, 5
    jb .loop
}
;

# Finishes the SHA-1 hash and writes the 20-byte digest at out.
[*, ctx:ptr | out:ptr] -> [*]
word sha1_final
    let ctx out in
        ctx 40 + @ let used in
            ctx 48 + used + 0x80 u8!
            1 used+!
            used 56 > if
                ctx 48 + used + 64 used - memzero
                ctx dup 48 + sha1_compress
                0 used!
            end
            ctx 48 + used + 56 used - memzero
            ctx 104 + ctx 32 + @ 8 * be64!
            ctx dup 48 + sha1_compress
        end
        ctx out __sha1_digest
    end
end

# Writes the 20-byte SHA-1 digest of len bytes at out.
[*, addr:ptr, len:int | out:ptr] -> [*]
word sha1
    >r __sha256_tmp sha1_init -rot sha1_update r> sha1_final
end

# Writes the SHA-1 digest of len bytes at out as 40 lowercase hex digits,
# and leaves that string.
[*, addr:ptr, len:int | out:ptr] -> [*, out:ptr | hex_len:int]
word sha1_hex
    >r __sha256_tmp SHA1_CTX_SIZE + sha1
    __sha256_tmp SHA1_CTX_SIZE + SHA1_DIGEST_SIZE r> hex_encode
end

# Writes the 32-byte HMAC-SHA-256 of the message under the key at out
# (RFC 2104; a key longer than 64 bytes is hashed first).
[*, key_addr:ptr, key_len:int, msg_addr:ptr, msg_len:int | out:ptr] -> [*]
word hmac_sha256
    let ka kn ma mn out in
        256 halloc
        let buf in
            # buf: the context (112 bytes), the padded key (64), the inner
            # digest (32)
            buf 112 + 64 memzero
            kn 64 > if
                ka kn buf 112 + sha256
            else
                buf 112 + ka kn memcpy 2drop
            end
            64 for j in j buf 112 + + dup u8@ 0x36 bxor u8! end
            buf sha256_init buf 112 + 64 sha256_update ma mn sha256_update
            buf 176 + sha256_final
            64 for j in j buf 112 + + dup u8@ 0x6a bxor u8! end
            buf sha256_init buf 112 + 64 sha256_update buf 176 + 32 sha256_update
            out sha256_final
            # (nothing of the key stays in the heap)
            buf 256 secret_wipe buf hfree
        end
    end
end

# Writes the 20-byte HMAC-SHA-1 of the message under the key at out
# (RFC 2104; a key longer than 64 bytes is hashed first): what old protocols ask
# for; for new ones take hmac_sha256.
[*, key_addr:ptr, key_len:int, msg_addr:ptr, msg_len:int | out:ptr] -> [*]
word hmac_sha1
    let ka kn ma mn out in
        256 halloc
        let buf in
            # buf: the context (112 bytes), the padded key (64), the inner
            # digest (20)
            buf 112 + 64 memzero
            kn 64 > if
                ka kn buf 112 + sha1
            else
                buf 112 + ka kn memcpy 2drop
            end
            64 for j in j buf 112 + + dup u8@ 0x36 bxor u8! end
            buf sha1_init buf 112 + 64 sha1_update ma mn sha1_update
            buf 176 + sha1_final
            64 for j in j buf 112 + + dup u8@ 0x6a bxor u8! end
            buf sha1_init buf 112 + 64 sha1_update buf 176 + 20 sha1_update
            out sha1_final
            # (nothing of the key stays in the heap)
            buf 256 secret_wipe buf hfree
        end
    end
end

# Adds the bytes to an Adler-32 checksum (start from 1).
[*, adler:int:rax, addr:ptr:rsi | len:int:rcx] -> [* | adler2:int:rax]
:asm adler32_update {
    movzx r8d, ax                  ; the sum of the bytes
    shr eax, 16
    mov r9d, eax                   ; the sum of those sums
    mov r11d, 65521
    pxor xmm7, xmm7
    mov rax, 0x000d000e000f0010    ; how often each of 16 bytes is in the
    movq xmm5, rax                 ; second sum: 16 times to once
    mov rax, 0x0009000a000b000c
    movq xmm4, rax
    punpcklqdq xmm5, xmm4
    mov rax, 0x0005000600070008
    movq xmm6, rax
    mov rax, 0x0001000200030004
    movq xmm4, rax
    punpcklqdq xmm6, xmm4
.piece:
    ; 5552 bytes at most between two divisions, for sums of 32 bits
    test rcx, rcx
    jle .done
    mov r10d, 5552
    cmp rcx, r10
    cmovl r10, rcx
    sub rcx, r10
    sub r10, 16
    jl .rest
    movd xmm0, r8d                 ; the first sum
    movd xmm1, r9d                 ; the second one
    pxor xmm2, xmm2                ; the first sums before each block
.block:
    movdqu xmm3, [rsi]
    paddd xmm2, xmm0
    movdqa xmm4, xmm3
    psadbw xmm4, xmm7
    paddd xmm0, xmm4
    movdqa xmm4, xmm3
    punpcklbw xmm3, xmm7
    punpckhbw xmm4, xmm7
    pmaddwd xmm3, xmm5
    pmaddwd xmm4, xmm6
    paddd xmm1, xmm3
    paddd xmm1, xmm4
    add rsi, 16
    sub r10, 16
    jge .block
    pslld xmm2, 4
    paddd xmm1, xmm2
    pshufd xmm3, xmm0, 0x4e
    paddd xmm0, xmm3
    movd r8d, xmm0
    pshufd xmm3, xmm1, 0x4e
    paddd xmm1, xmm3
    pshufd xmm3, xmm1, 0xb1
    paddd xmm1, xmm3
    movd r9d, xmm1
.rest:
    add r10, 16
    jz .reduce
.byte:
    movzx eax, byte [rsi]
    add r8d, eax
    add r9d, r8d
    inc rsi
    dec r10
    jnz .byte
.reduce:
    mov eax, r8d
    xor edx, edx
    div r11d
    mov r8d, edx
    mov eax, r9d
    xor edx, edx
    div r11d
    mov r9d, edx
    jmp .piece
.done:
    mov eax, r9d
    shl eax, 16
    or eax, r8d
}
;

# The Adler-32 checksum of the bytes (as zlib's).
[*, addr:ptr | len:int] -> [* | adler:int]
word adler32 1 -rot adler32_update end

# ── CRC-32C ───────────────────────────────────────────────────

# Feeds len more bytes into a CRC-32C (Castagnoli, the iSCSI and ext4
# checksum; the SSE4.2 crc32 instruction): start from 0, and the result of
# each call goes into the next.
[*, crc:int, addr:ptr | len:int] -> [* | crc:int]
:asm crc32c_update {
    mov rcx, [r12]         ; len
    mov rsi, [r12 + 8]     ; addr
    mov eax, [r12 + 16]    ; crc
    not eax
.words:
    cmp rcx, 8
    jb .bytes
    crc32 rax, qword [rsi]
    add rsi, 8
    sub rcx, 8
    jmp .words
.bytes:
    test rcx, rcx
    jz .done
    crc32 eax, byte [rsi]
    inc rsi
    dec rcx
    jmp .bytes
.done:
    not eax
    add r12, 16
    mov [r12], rax
}
;

# The CRC-32C of len bytes, 0 .. 2^32-1 ("123456789" gives 0xe3069283).
[*, addr:ptr | len:int] -> [* | crc:int]
word crc32c
    0 -rot crc32c_update
end

# ── xxHash64 ──────────────────────────────────────────────────

# xxHash64 of len bytes with a seed: a fast 64-bit hash for tables and
# checksums (not cryptographic, not for adversarial keys; siphash24 is).
[*, seed:int, addr:ptr | len:int] -> [* | hash:int]
:asm xxh64_seed {
    push rbx
    push rbp
    mov rdx, [r12]         ; len
    mov rsi, [r12 + 8]     ; addr
    mov r8, [r12 + 16]     ; seed
    push rdx
    mov rbx, 0x9E3779B185EBCA87
    mov rbp, 0xC2B2AE3D27D4EB4F
    lea rdi, [rsi + rdx]
    cmp rdx, 32
    jb .small
    mov r9, r8
    add r9, rbp
    mov r10, r8
    mov r11, r8
    sub r11, rbx
    add r8, rbx
    add r8, rbp
    lea rcx, [rdi - 32]
.stripe:
    mov rax, [rsi]
    imul rax, rbp
    add r8, rax
    rol r8, 31
    imul r8, rbx
    mov rax, [rsi + 8]
    imul rax, rbp
    add r9, rax
    rol r9, 31
    imul r9, rbx
    mov rax, [rsi + 16]
    imul rax, rbp
    add r10, rax
    rol r10, 31
    imul r10, rbx
    mov rax, [rsi + 24]
    imul rax, rbp
    add r11, rax
    rol r11, 31
    imul r11, rbx
    add rsi, 32
    cmp rsi, rcx
    jbe .stripe
    mov rax, r8
    rol rax, 1
    mov rcx, r9
    rol rcx, 7
    add rax, rcx
    mov rcx, r10
    rol rcx, 12
    add rax, rcx
    mov rcx, r11
    rol rcx, 18
    add rax, rcx
    mov rcx, r8
    imul rcx, rbp
    rol rcx, 31
    imul rcx, rbx
    xor rax, rcx
    imul rax, rbx
    mov rcx, 0x85EBCA77C2B2AE63
    add rax, rcx
    mov rcx, r9
    imul rcx, rbp
    rol rcx, 31
    imul rcx, rbx
    xor rax, rcx
    imul rax, rbx
    mov rcx, 0x85EBCA77C2B2AE63
    add rax, rcx
    mov rcx, r10
    imul rcx, rbp
    rol rcx, 31
    imul rcx, rbx
    xor rax, rcx
    imul rax, rbx
    mov rcx, 0x85EBCA77C2B2AE63
    add rax, rcx
    mov rcx, r11
    imul rcx, rbp
    rol rcx, 31
    imul rcx, rbx
    xor rax, rcx
    imul rax, rbx
    mov rcx, 0x85EBCA77C2B2AE63
    add rax, rcx
    jmp .addlen
.small:
    mov rax, 0x27D4EB2F165667C5
    add rax, r8
.addlen:
    add rax, [rsp]
.t8:
    lea rcx, [rsi + 8]
    cmp rcx, rdi
    ja .t4
    mov rcx, [rsi]
    imul rcx, rbp
    rol rcx, 31
    imul rcx, rbx
    xor rax, rcx
    rol rax, 27
    imul rax, rbx
    mov rcx, 0x85EBCA77C2B2AE63
    add rax, rcx
    add rsi, 8
    jmp .t8
.t4:
    lea rcx, [rsi + 4]
    cmp rcx, rdi
    ja .t1
    mov ecx, [rsi]
    imul rcx, rbx
    xor rax, rcx
    rol rax, 23
    imul rax, rbp
    mov rcx, 0x165667B19E3779F9
    add rax, rcx
    add rsi, 4
.t1:
    cmp rsi, rdi
    jae .final
    movzx ecx, byte [rsi]
    mov rdx, 0x27D4EB2F165667C5
    imul rcx, rdx
    xor rax, rcx
    rol rax, 11
    imul rax, rbx
    inc rsi
    jmp .t1
.final:
    mov rcx, rax
    shr rcx, 33
    xor rax, rcx
    imul rax, rbp
    mov rcx, rax
    shr rcx, 29
    xor rax, rcx
    mov rcx, 0x165667B19E3779F9
    imul rax, rcx
    mov rcx, rax
    shr rcx, 32
    xor rax, rcx
    add rsp, 8
    pop rbp
    pop rbx
    add r12, 16
    mov [r12], rax
}
;

# xxHash64 of len bytes (seed 0).
[*, addr:ptr | len:int] -> [* | hash:int]
word xxh64
    0 -rot xxh64_seed
end

# ── SHA-512 ───────────────────────────────────────────────────

const SHA512_CTX_SIZE 208
const SHA512_DIGEST_SIZE 64

# Starts a new hash in the context.
[* | ctx:ptr] -> [* | ctx:ptr]
word sha512_init
    let ctx in
        ctx 0 + 0x6a09e667f3bcc908 !
        ctx 8 + 0xbb67ae8584caa73b !
        ctx 16 + 0x3c6ef372fe94f82b !
        ctx 24 + 0xa54ff53a5f1d36f1 !
        ctx 32 + 0x510e527fade682d1 !
        ctx 40 + 0x9b05688c2b3e6c1f !
        ctx 48 + 0x1f83d9abfb41bd6b !
        ctx 56 + 0x5be0cd19137e2179 !
        ctx 64 + 0 !
        ctx 72 + 0 !
        ctx
    end
end

# The SHA-512 compression function: mixes one 128-byte block into the
# eight 64-bit words of state.
[*, state:ptr:rdi | block:ptr:rsi] -> [*]
:asm sha512_compress {
    push rbx
    push rbp
    push r14
    push r15
    push rdi
    sub rsp, 640            ; the message schedule
    xor edx, edx
.load:
    mov rax, [rsi + rdx*8]
    bswap rax
    mov [rsp + rdx*8], rax
    inc edx
    cmp edx, 16
    jb .load
.extend:
    mov rax, [rsp + rdx*8 - 120]
    mov rdi, rax
    mov rbp, rax
    ror rdi, 7
    shr rbp, 7
    xor rdi, rax
    ror rdi, 1
    xor rdi, rbp
    mov rcx, [rsp + rdx*8 - 16]
    add rdi, [rsp + rdx*8 - 128]
    mov rax, rcx
    mov rbp, rcx
    ror rax, 42
    shr rbp, 6
    xor rax, rcx
    ror rax, 19
    xor rax, rbp
    add rdi, [rsp + rdx*8 - 56]
    add rax, rdi
    mov [rsp + rdx*8], rax
    inc edx
    cmp edx, 80
    jb .extend
    mov rdi, [rsp + 640]     ; the state
    mov rax, [rdi]
    mov rbx, [rdi + 8]
    mov rcx, [rdi + 16]
    mov rdx, [rdi + 24]
    mov r8, [rdi + 32]
    mov r9, [rdi + 40]
    mov r10, [rdi + 48]
    mov r11, [rdi + 56]
    lea r15, [rel .k]
    xor esi, esi
    mov rbp, rbx             ; b ^ c, then each round's a ^ b
    xor rbp, rcx
.rounds:                   ; eight rounds, the registers' roles moved on by one after each
    mov rdi, r8
    mov r14, r9
    ror rdi, 23
    xor r14, r10
    xor rdi, r8
    and r14, r8
    ror rdi, 4
    xor r14, r10
    xor rdi, r8
    add r11, r14
    ror rdi, 14
    add r11, [rsp + rsi]
    add r11, [r15 + rsi]
    add r11, rdi
    mov rdi, rax
    mov r14, rax
    ror rdi, 5
    xor r14, rbx
    xor rdi, rax
    and rbp, r14
    ror rdi, 6
    xor rbp, rbx
    xor rdi, rax
    add rdx, r11
    ror rdi, 28
    add r11, rbp
    mov rbp, r14
    add r11, rdi
    mov rdi, rdx
    mov r14, r8
    ror rdi, 23
    xor r14, r9
    xor rdi, rdx
    and r14, rdx
    ror rdi, 4
    xor r14, r9
    xor rdi, rdx
    add r10, r14
    ror rdi, 14
    add r10, [rsp + rsi + 8]
    add r10, [r15 + rsi + 8]
    add r10, rdi
    mov rdi, r11
    mov r14, r11
    ror rdi, 5
    xor r14, rax
    xor rdi, r11
    and rbp, r14
    ror rdi, 6
    xor rbp, rax
    xor rdi, r11
    add rcx, r10
    ror rdi, 28
    add r10, rbp
    mov rbp, r14
    add r10, rdi
    mov rdi, rcx
    mov r14, rdx
    ror rdi, 23
    xor r14, r8
    xor rdi, rcx
    and r14, rcx
    ror rdi, 4
    xor r14, r8
    xor rdi, rcx
    add r9, r14
    ror rdi, 14
    add r9, [rsp + rsi + 16]
    add r9, [r15 + rsi + 16]
    add r9, rdi
    mov rdi, r10
    mov r14, r10
    ror rdi, 5
    xor r14, r11
    xor rdi, r10
    and rbp, r14
    ror rdi, 6
    xor rbp, r11
    xor rdi, r10
    add rbx, r9
    ror rdi, 28
    add r9, rbp
    mov rbp, r14
    add r9, rdi
    mov rdi, rbx
    mov r14, rcx
    ror rdi, 23
    xor r14, rdx
    xor rdi, rbx
    and r14, rbx
    ror rdi, 4
    xor r14, rdx
    xor rdi, rbx
    add r8, r14
    ror rdi, 14
    add r8, [rsp + rsi + 24]
    add r8, [r15 + rsi + 24]
    add r8, rdi
    mov rdi, r9
    mov r14, r9
    ror rdi, 5
    xor r14, r10
    xor rdi, r9
    and rbp, r14
    ror rdi, 6
    xor rbp, r10
    xor rdi, r9
    add rax, r8
    ror rdi, 28
    add r8, rbp
    mov rbp, r14
    add r8, rdi
    mov rdi, rax
    mov r14, rbx
    ror rdi, 23
    xor r14, rcx
    xor rdi, rax
    and r14, rax
    ror rdi, 4
    xor r14, rcx
    xor rdi, rax
    add rdx, r14
    ror rdi, 14
    add rdx, [rsp + rsi + 32]
    add rdx, [r15 + rsi + 32]
    add rdx, rdi
    mov rdi, r8
    mov r14, r8
    ror rdi, 5
    xor r14, r9
    xor rdi, r8
    and rbp, r14
    ror rdi, 6
    xor rbp, r9
    xor rdi, r8
    add r11, rdx
    ror rdi, 28
    add rdx, rbp
    mov rbp, r14
    add rdx, rdi
    mov rdi, r11
    mov r14, rax
    ror rdi, 23
    xor r14, rbx
    xor rdi, r11
    and r14, r11
    ror rdi, 4
    xor r14, rbx
    xor rdi, r11
    add rcx, r14
    ror rdi, 14
    add rcx, [rsp + rsi + 40]
    add rcx, [r15 + rsi + 40]
    add rcx, rdi
    mov rdi, rdx
    mov r14, rdx
    ror rdi, 5
    xor r14, r8
    xor rdi, rdx
    and rbp, r14
    ror rdi, 6
    xor rbp, r8
    xor rdi, rdx
    add r10, rcx
    ror rdi, 28
    add rcx, rbp
    mov rbp, r14
    add rcx, rdi
    mov rdi, r10
    mov r14, r11
    ror rdi, 23
    xor r14, rax
    xor rdi, r10
    and r14, r10
    ror rdi, 4
    xor r14, rax
    xor rdi, r10
    add rbx, r14
    ror rdi, 14
    add rbx, [rsp + rsi + 48]
    add rbx, [r15 + rsi + 48]
    add rbx, rdi
    mov rdi, rcx
    mov r14, rcx
    ror rdi, 5
    xor r14, rdx
    xor rdi, rcx
    and rbp, r14
    ror rdi, 6
    xor rbp, rdx
    xor rdi, rcx
    add r9, rbx
    ror rdi, 28
    add rbx, rbp
    mov rbp, r14
    add rbx, rdi
    mov rdi, r9
    mov r14, r10
    ror rdi, 23
    xor r14, r11
    xor rdi, r9
    and r14, r9
    ror rdi, 4
    xor r14, r11
    xor rdi, r9
    add rax, r14
    ror rdi, 14
    add rax, [rsp + rsi + 56]
    add rax, [r15 + rsi + 56]
    add rax, rdi
    mov rdi, rbx
    mov r14, rbx
    ror rdi, 5
    xor r14, rcx
    xor rdi, rbx
    and rbp, r14
    ror rdi, 6
    xor rbp, rcx
    xor rdi, rbx
    add r8, rax
    ror rdi, 28
    add rax, rbp
    mov rbp, r14
    add rax, rdi
    add esi, 64
    cmp esi, 640
    jb .rounds
    mov rdi, [rsp + 640]
    add [rdi], rax
    add [rdi + 8], rbx
    add [rdi + 16], rcx
    add [rdi + 24], rdx
    add [rdi + 32], r8
    add [rdi + 40], r9
    add [rdi + 48], r10
    add [rdi + 56], r11
    add rsp, 648
    pop r15
    pop r14
    pop rbp
    pop rbx
    jmp .end
.k:
    dq 0x428a2f98d728ae22, 0x7137449123ef65cd, 0xb5c0fbcfec4d3b2f, 0xe9b5dba58189dbbc
    dq 0x3956c25bf348b538, 0x59f111f1b605d019, 0x923f82a4af194f9b, 0xab1c5ed5da6d8118
    dq 0xd807aa98a3030242, 0x12835b0145706fbe, 0x243185be4ee4b28c, 0x550c7dc3d5ffb4e2
    dq 0x72be5d74f27b896f, 0x80deb1fe3b1696b1, 0x9bdc06a725c71235, 0xc19bf174cf692694
    dq 0xe49b69c19ef14ad2, 0xefbe4786384f25e3, 0x0fc19dc68b8cd5b5, 0x240ca1cc77ac9c65
    dq 0x2de92c6f592b0275, 0x4a7484aa6ea6e483, 0x5cb0a9dcbd41fbd4, 0x76f988da831153b5
    dq 0x983e5152ee66dfab, 0xa831c66d2db43210, 0xb00327c898fb213f, 0xbf597fc7beef0ee4
    dq 0xc6e00bf33da88fc2, 0xd5a79147930aa725, 0x06ca6351e003826f, 0x142929670a0e6e70
    dq 0x27b70a8546d22ffc, 0x2e1b21385c26c926, 0x4d2c6dfc5ac42aed, 0x53380d139d95b3df
    dq 0x650a73548baf63de, 0x766a0abb3c77b2a8, 0x81c2c92e47edaee6, 0x92722c851482353b
    dq 0xa2bfe8a14cf10364, 0xa81a664bbc423001, 0xc24b8b70d0f89791, 0xc76c51a30654be30
    dq 0xd192e819d6ef5218, 0xd69906245565a910, 0xf40e35855771202a, 0x106aa07032bbd1b8
    dq 0x19a4c116b8d2d0c8, 0x1e376c085141ab53, 0x2748774cdf8eeb99, 0x34b0bcb5e19b48a8
    dq 0x391c0cb3c5c95a63, 0x4ed8aa4ae3418acb, 0x5b9cca4f7763e373, 0x682e6ff3d6b2b8a3
    dq 0x748f82ee5defb2fc, 0x78a5636f43172f60, 0x84c87814a1f0ab72, 0x8cc702081a6439ec
    dq 0x90befffa23631e28, 0xa4506cebde82bde9, 0xbef9a3f7b2c67915, 0xc67178f2e372532b
    dq 0xca273eceea26619c, 0xd186b8c721c0c207, 0xeada7dd6cde0eb1e, 0xf57d4f7fee6ed178
    dq 0x06f067aa72176fba, 0x0a637dc5a2c898a6, 0x113f9804bef90dae, 0x1b710b35131c471b
    dq 0x28db77f523047d84, 0x32caab7b40c72493, 0x3c9ebe0a15c9bebc, 0x431d67c49c100d4c
    dq 0x4cc5d4becb3e42b6, 0x597f299cfc657e2a, 0x5fcb6fab3ad6faec, 0x6c44198c4a475817
.end:
}
;

# Feeds len more bytes into the hash.
[*, ctx:ptr, addr:ptr | len:int] -> [* | ctx:ptr]
word sha512_update
    let ctx p n in
        ctx 64 + dup @ n + !
        while n 0 > do
            ctx 72 + @ 0 == n 128 >= and if
                ctx p sha512_compress
                128 p+!
                -128 n+!
            else
                128 ctx 72 + @ - n min let take in
                    ctx 80 + ctx 72 + @ + p take memcpy 2drop
                    ctx 72 + dup @ take + !
                    take p+!
                    n take - n!
                end
                ctx 72 + @ 128 == if
                    ctx dup 80 + sha512_compress
                    ctx 72 + 0 !
                end
            end
        end
        ctx
    end
end

# Finishes the hash and writes the 64-byte digest at out.  The context can
# be started again with sha512_init.
[*, ctx:ptr | out:ptr] -> [*]
word sha512_final
    let ctx out in
        ctx 72 + @ let used in
            ctx 80 + used + 0x80 u8!
            1 used+!
            used 112 > if
                ctx 80 + used + 128 used - memzero
                ctx dup 80 + sha512_compress
                0 used!
            end
            ctx 80 + used + 120 used - memzero
            ctx 200 + ctx 64 + @ 8 * be64!
            ctx dup 80 + sha512_compress
        end
        8 for
            out 8 r@ - 8 * + ctx 8 r@ - 8 * + @ be64!
        end
    end
end

# Writes the 64-byte SHA-512 digest of len bytes at out.
[*, addr:ptr, len:int | out:ptr] -> [*]
word sha512
    let p n out in
        SHA512_CTX_SIZE halloc
        let ctx in
            ctx sha512_init drop
            ctx p n sha512_update drop
            ctx out sha512_final
            ctx SHA512_CTX_SIZE memzero ctx hfree
        end
    end
end

# Writes the SHA-512 digest of len bytes at out as 128 lowercase hex
# digits, and leaves that string.
[*, addr:ptr, len:int | out:ptr] -> [*, out:ptr | hex_len:int]
word sha512_hex
    let p n out in
        64 halloc
        let dg in
            p n dg sha512
            dg SHA512_DIGEST_SIZE out hex_encode
            dg hfree
        end
    end
end
