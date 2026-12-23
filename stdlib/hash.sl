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
#   32 alloc with digest in
#       "abc" digest @ sha256           # the 32-byte digest at digest
#       digest @ 32 64 alloc hex_encode write_buf cr ...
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

const FNV1A64_INIT 0xcbf29ce484222325
const SHA256_CTX_SIZE 112
const SHA256_DIGEST_SIZE 32

#__hash_emit_data [*] -> [*]
# Static data of this module: the SHA-256 round constants, and room for the
# CRC-32 table (filled on first use) and the one-shot SHA-256 context.
word __hash_emit_data
    "align 16" ct-output-append-data
    # the label and all its values on one line, the form the compile-time
    # JIT of build/l2c (--script) can resolve
    "l2_sha256_k: dd 0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da, 0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070, 0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3, 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2" ct-output-append-data
    "align 16" ct-output-append-data
    "l2_crc32_table: times 256 dd 0" ct-output-append-data
end
immediate compile-only

__hash_emit_data

# ── Hex ───────────────────────────────────────────────────────

# ── FNV-1a ────────────────────────────────────────────────────

#fnv1a64_update [*, hash, addr | len] -> [* | hash]
# Feeds len more bytes into an FNV-1a hash (start from FNV1A64_INIT).
:asm fnv1a64_update {
    mov rcx, [r12]         ; len
    mov rsi, [r12 + 8]     ; addr
    mov rax, [r12 + 16]    ; hash
    mov rdx, 0x100000001b3 ; the FNV prime
    test rcx, rcx
    jz .done
.loop:
    movzx ebx, byte [rsi]
    xor rax, rbx
    imul rax, rdx
    inc rsi
    dec rcx
    jnz .loop
.done:
    add r12, 16
    mov [r12], rax
}
;

#fnv1a64 [*, addr | len] -> [* | hash]
# The 64-bit FNV-1a hash of len bytes.
word fnv1a64
    FNV1A64_INIT -rot fnv1a64_update
end

# ── CRC-32 ────────────────────────────────────────────────────

#crc32_update [*, crc, addr | len] -> [* | crc]
# Feeds len more bytes into a CRC-32 (IEEE 802.3, as zlib's crc32): start
# from 0, and the result of each call goes into the next.
:asm crc32_update {
    lea rdi, [rel l2_crc32_table]
    mov eax, [rdi + 4]     ; entry 1 is nonzero once the table is built
    test eax, eax
    jnz .ready
    ; (from entry 255 down: entry 1, which says it is built, is written
    ; last, so another thread reading it sees the rest; two threads building
    ; it at once write the same values)
    mov ecx, 255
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
    dec ecx
    jns .build
.ready:
    mov rcx, [r12]         ; len
    mov rsi, [r12 + 8]     ; addr
    mov eax, [r12 + 16]    ; crc
    not eax
    test rcx, rcx
    jz .done
.loop:
    movzx edx, byte [rsi]
    xor dl, al
    shr eax, 8
    xor eax, [rdi + rdx*4]
    inc rsi
    dec rcx
    jnz .loop
.done:
    not eax
    add r12, 16
    mov [r12], rax
}
;

#crc32 [*, addr | len] -> [* | crc]
# The CRC-32 of len bytes, 0 .. 2^32-1.
word crc32
    0 -rot crc32_update
end

# ── SipHash-2-4 ───────────────────────────────────────────────

#siphash24 [*, k0, k1, addr | len] -> [* | hash]
# SipHash-2-4 of len bytes with the 128-bit key k0 k1 (k0 holds key bytes
# 0..7 little-endian, k1 bytes 8..15).
:asm siphash24 {
    push r14
    mov rdi, [r12]         ; len
    mov rsi, [r12 + 8]     ; addr
    mov r9, [r12 + 16]     ; k1
    mov r8, [r12 + 24]     ; k0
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
    add r12, 24
    mov [r12], rax
    pop r14
}
;

# ── SHA-256 ───────────────────────────────────────────────────

#sha256_init [* | ctx] -> [* | ctx]
# Starts a new hash in the context.
:asm sha256_init {
    mov rdi, [r12]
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

#sha256_compress [*, state | block] -> [*]
# The SHA-256 compression function: mixes one 64-byte block into the eight
# 32-bit words of state.
:asm sha256_compress {
    push rbp
    push r14
    push r15
    sub rsp, 256           ; the message schedule W[0..63]
    mov rdx, [r12]         ; block
    xor esi, esi
.load:
    mov eax, [rdx + rsi*4]
    bswap eax
    mov [rsp + rsi*4], eax
    inc esi
    cmp esi, 16
    jb .load
.extend:
    mov eax, [rsp + rsi*4 - 60]    ; W[i-15]
    mov ecx, eax
    ror ecx, 7
    mov edx, eax
    ror edx, 18
    xor ecx, edx
    shr eax, 3
    xor ecx, eax                   ; s0
    mov eax, [rsp + rsi*4 - 8]     ; W[i-2]
    mov edx, eax
    ror edx, 17
    mov edi, eax
    ror edi, 19
    xor edx, edi
    shr eax, 10
    xor edx, eax                   ; s1
    add ecx, edx
    add ecx, [rsp + rsi*4 - 64]    ; W[i-16]
    add ecx, [rsp + rsi*4 - 28]    ; W[i-7]
    mov [rsp + rsi*4], ecx
    inc esi
    cmp esi, 64
    jb .extend
    mov rdi, [r12 + 8]     ; state
    mov r8d, [rdi]         ; a
    mov r9d, [rdi + 4]     ; b
    mov r10d, [rdi + 8]    ; c
    mov r11d, [rdi + 12]   ; d
    mov r14d, [rdi + 16]   ; e
    mov r15d, [rdi + 20]   ; f
    mov ebx, [rdi + 24]    ; g
    mov ebp, [rdi + 28]    ; h
    lea rdi, [rel l2_sha256_k]
    xor esi, esi
.round:
    mov ecx, r8d
    ror ecx, 2
    mov edx, r8d
    ror edx, 13
    xor ecx, edx
    mov edx, r8d
    ror edx, 22
    xor ecx, edx           ; S0(a)
    mov edx, r8d
    xor edx, r9d
    mov eax, r9d
    xor eax, r10d
    and edx, eax
    xor edx, r9d           ; maj(a, b, c) = b ^ ((a ^ b) & (b ^ c))
    add ecx, edx           ; T2
    mov eax, r14d
    ror eax, 6
    mov edx, r14d
    ror edx, 11
    xor eax, edx
    mov edx, r14d
    ror edx, 25
    xor eax, edx           ; S1(e)
    mov edx, r15d
    xor edx, ebx
    and edx, r14d
    xor edx, ebx           ; ch(e, f, g) = g ^ (e & (f ^ g))
    add eax, edx
    add eax, ebp
    add eax, [rdi + rsi*4] ; K[i]
    add eax, [rsp + rsi*4] ; W[i]: eax = T1
    mov ebp, ebx           ; h = g
    mov ebx, r15d          ; g = f
    mov r15d, r14d         ; f = e
    lea r14d, [r11 + rax]  ; e = d + T1
    mov r11d, r10d         ; d = c
    mov r10d, r9d          ; c = b
    mov r9d, r8d           ; b = a
    lea r8d, [rax + rcx]   ; a = T1 + T2
    inc esi
    cmp esi, 64
    jb .round
    mov rdi, [r12 + 8]
    add [rdi], r8d
    add [rdi + 4], r9d
    add [rdi + 8], r10d
    add [rdi + 12], r11d
    add [rdi + 16], r14d
    add [rdi + 20], r15d
    add [rdi + 24], ebx
    add [rdi + 28], ebp
    add rsp, 256
    pop r15
    pop r14
    pop rbp
    add r12, 16
}
;

#sha256_update [*, ctx, addr | len] -> [* | ctx]
# Feeds len more bytes into the hash.
word sha256_update
    with ctx p n in
        ctx @ 32 + dup @ n @ + !
        while n @ 0 > do
            ctx @ 40 + @ 0 == n @ 64 >= and if
                # a whole block straight from the input
                ctx @ p @ sha256_compress
                p p @ 64 + !
                n n @ 64 - !
            else
                64 ctx @ 40 + @ - n @ min with take in
                    ctx @ 48 + ctx @ 40 + @ + p @ take @ memcpy 2drop
                    ctx @ 40 + dup @ take @ + !
                    p p @ take @ + !
                    n n @ take @ - !
                end
                ctx @ 40 + @ 64 == if
                    ctx @ dup 48 + sha256_compress
                    ctx @ 40 + 0 !
                end
            end
        end
        ctx @
    end
end

#__sha256_digest [*, ctx | out] -> [*]
# Writes the state as the 32-byte big-endian digest.
:asm __sha256_digest {
    mov rdi, [r12]         ; out
    mov rsi, [r12 + 8]     ; ctx
    add r12, 16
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

#sha256_final [*, ctx | out] -> [*]
# Finishes the hash and writes the 32-byte digest at out.  The context can
# be started again with sha256_init.
word sha256_final
    with ctx out in
        ctx @ 40 + @ with used in
            # the 1 bit after the message, then zeros up to the length field
            ctx @ 48 + used @ + 0x80 c!
            used used @ 1 + !
            used @ 56 > if
                ctx @ 48 + used @ + 64 used @ - memzero
                ctx @ dup 48 + sha256_compress
                used 0 !
            end
            ctx @ 48 + used @ + 56 used @ - memzero
            ctx @ 104 + ctx @ 32 + @ 8 * be64!
            ctx @ dup 48 + sha256_compress
        end
        ctx @ out @ __sha256_digest
    end
end

#__sha256_tmp [*] -> [* | addr]
# The context used by sha256 and sha256_hex, followed by 32 bytes for a digest.
:asm __sha256_tmp {
    lea rax, [rel __tls_main]
    cmp qword [rel l2_tls_on], 0
    je .tls1
    mov rax, [gs:8]
.tls1:
    add rax, 416
    sub r12, 8
    mov [r12], rax
}
;

#sha256 [*, addr, len | out] -> [*]
# Writes the 32-byte SHA-256 digest of len bytes at out.
word sha256
    >r __sha256_tmp sha256_init -rot sha256_update r> sha256_final
end

#sha256_hex [*, addr, len | out] -> [*, out | hex_len]
# Writes the SHA-256 digest of len bytes at out as 64 lowercase hex digits,
# and leaves that string.
word sha256_hex
    >r __sha256_tmp SHA256_CTX_SIZE + sha256
    __sha256_tmp SHA256_CTX_SIZE + SHA256_DIGEST_SIZE r> hex_encode
end

# ── SHA-1 ─────────────────────────────────────────────────────
# Not for security (collisions are known): for names and checks that other
# tools compute with SHA-1, such as git's object ids.  A SHA-1 context has
# the layout of a SHA-256 one (SHA1_CTX_SIZE = 112 bytes), its state the
# first five words.

#sha1_init [* | ctx] -> [* | ctx]
# Starts a new SHA-1 hash in the context.
:asm sha1_init {
    mov rdi, [r12]
    mov dword [rdi], 0x67452301
    mov dword [rdi + 4], 0xefcdab89
    mov dword [rdi + 8], 0x98badcfe
    mov dword [rdi + 12], 0x10325476
    mov dword [rdi + 16], 0xc3d2e1f0
    mov qword [rdi + 32], 0
    mov qword [rdi + 40], 0
}
;

#sha1_compress [*, state | block] -> [*]
# The SHA-1 compression function: mixes one 64-byte block into the five
# 32-bit words of state.
:asm sha1_compress {
    push rbx
    mov rsi, [r12]          ; block
    mov rdi, [r12 + 8]      ; state
    add r12, 16
    sub rsp, 320            ; the message schedule, 80 words
    xor ecx, ecx
.load:
    mov eax, [rsi + rcx*4]
    bswap eax
    mov [rsp + rcx*4], eax
    inc ecx
    cmp ecx, 16
    jb .load
.expand:
    mov eax, [rsp + rcx*4 - 12]
    xor eax, [rsp + rcx*4 - 32]
    xor eax, [rsp + rcx*4 - 56]
    xor eax, [rsp + rcx*4 - 64]
    rol eax, 1
    mov [rsp + rcx*4], eax
    inc ecx
    cmp ecx, 80
    jb .expand
    mov r8d, [rdi]          ; a
    mov r9d, [rdi + 4]      ; b
    mov r10d, [rdi + 8]     ; c
    mov r11d, [rdi + 12]    ; d
    mov ebx, [rdi + 16]     ; e
    xor ecx, ecx
.round:
    cmp ecx, 20
    jb .choose
    cmp ecx, 40
    jb .parity
    cmp ecx, 60
    jb .majority
    mov eax, r9d
    xor eax, r10d
    xor eax, r11d
    mov edx, 0xca62c1d6
    jmp .mix
.choose:
    mov eax, r9d
    and eax, r10d
    mov edx, r9d
    not edx
    and edx, r11d
    or eax, edx
    mov edx, 0x5a827999
    jmp .mix
.parity:
    mov eax, r9d
    xor eax, r10d
    xor eax, r11d
    mov edx, 0x6ed9eba1
    jmp .mix
.majority:
    mov eax, r9d
    and eax, r10d
    mov edx, r9d
    and edx, r11d
    or eax, edx
    mov edx, r10d
    and edx, r11d
    or eax, edx
    mov edx, 0x8f1bbcdc
.mix:
    add eax, edx
    add eax, ebx
    add eax, [rsp + rcx*4]
    mov edx, r8d
    rol edx, 5
    add eax, edx
    mov ebx, r11d
    mov r11d, r10d
    mov r10d, r9d
    rol r10d, 30
    mov r9d, r8d
    mov r8d, eax
    inc ecx
    cmp ecx, 80
    jb .round
    add [rdi], r8d
    add [rdi + 4], r9d
    add [rdi + 8], r10d
    add [rdi + 12], r11d
    add [rdi + 16], ebx
    add rsp, 320
    pop rbx
}
;

const SHA1_CTX_SIZE 112
const SHA1_DIGEST_SIZE 20

#sha1_update [*, ctx, addr | len] -> [* | ctx]
# Feeds len more bytes into the SHA-1 hash.
word sha1_update
    with ctx p n in
        ctx @ 32 + dup @ n @ + !
        while n @ 0 > do
            ctx @ 40 + @ 0 == n @ 64 >= and if
                ctx @ p @ sha1_compress
                p p @ 64 + !
                n n @ 64 - !
            else
                64 ctx @ 40 + @ - n @ min with take in
                    ctx @ 48 + ctx @ 40 + @ + p @ take @ memcpy 2drop
                    ctx @ 40 + dup @ take @ + !
                    p p @ take @ + !
                    n n @ take @ - !
                end
                ctx @ 40 + @ 64 == if
                    ctx @ dup 48 + sha1_compress
                    ctx @ 40 + 0 !
                end
            end
        end
        ctx @
    end
end

#__sha1_digest [*, ctx | out] -> [*]
# Writes the state as the 20-byte big-endian digest.
:asm __sha1_digest {
    mov rdi, [r12]         ; out
    mov rsi, [r12 + 8]     ; ctx
    add r12, 16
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

#sha1_final [*, ctx | out] -> [*]
# Finishes the SHA-1 hash and writes the 20-byte digest at out.
word sha1_final
    with ctx out in
        ctx @ 40 + @ with used in
            ctx @ 48 + used @ + 0x80 c!
            used used @ 1 + !
            used @ 56 > if
                ctx @ 48 + used @ + 64 used @ - memzero
                ctx @ dup 48 + sha1_compress
                used 0 !
            end
            ctx @ 48 + used @ + 56 used @ - memzero
            ctx @ 104 + ctx @ 32 + @ 8 * be64!
            ctx @ dup 48 + sha1_compress
        end
        ctx @ out @ __sha1_digest
    end
end

#sha1 [*, addr, len | out] -> [*]
# Writes the 20-byte SHA-1 digest of len bytes at out.
word sha1
    >r __sha256_tmp sha1_init -rot sha1_update r> sha1_final
end

#sha1_hex [*, addr, len | out] -> [*, out | hex_len]
# Writes the SHA-1 digest of len bytes at out as 40 lowercase hex digits,
# and leaves that string.
word sha1_hex
    >r __sha256_tmp SHA1_CTX_SIZE + sha1
    __sha256_tmp SHA1_CTX_SIZE + SHA1_DIGEST_SIZE r> hex_encode
end

#hmac_sha256 [*, key_addr, key_len, msg_addr, msg_len | out] -> [*]
# Writes the 32-byte HMAC-SHA-256 of the message under the key at out
# (RFC 2104; a key longer than 64 bytes is hashed first).
word hmac_sha256
    with ka kn ma mn out in
        256 alloc
        with buf in
            # buf: the context (112 bytes), the padded key (64), the inner
            # digest (32)
            buf @ 112 + 64 memzero
            kn @ 64 > if
                ka @ kn @ buf @ 112 + sha256
            else
                buf @ 112 + ka @ kn @ memcpy 2drop
            end
            64 upto buf @ 112 + + dup c@ 0x36 bxor c! end
            buf @ sha256_init buf @ 112 + 64 sha256_update ma @ mn @ sha256_update
            buf @ 176 + sha256_final
            64 upto buf @ 112 + + dup c@ 0x6a bxor c! end
            buf @ sha256_init buf @ 112 + 64 sha256_update buf @ 176 + 32 sha256_update
            out @ sha256_final
            buf @ 256 free
        end
    end
end

#adler32_update [*, adler, addr | len] -> [* | adler]
# Adds the bytes to an Adler-32 checksum (start from 1).
word adler32_update
    with adler a n in
        adler @ 65535 band adler @ 16 shr 65535 band
        with s1 s2 in
            0
            while dup n @ < do
                # 5552 bytes at most between two reductions keep s2 in 64 bits
                dup 5552 + n @ min
                with e in
                    while dup e @ < do
                        a @ over + c@ s1 swap +!
                        s2 s1 @ +!
                        1 +
                    end
                    s1 s1 @ 65521 % ! s2 s2 @ 65521 % !
                end
            end
            drop
            s2 @ 16 shl s1 @ bor
        end
    end
end

#adler32 [*, addr | len] -> [* | adler]
# The Adler-32 checksum of the bytes (as zlib's).
word adler32 1 -rot adler32_update end

# ── CRC-32C ───────────────────────────────────────────────────

#crc32c_update [*, crc, addr | len] -> [* | crc]
# Feeds len more bytes into a CRC-32C (Castagnoli, the iSCSI and ext4
# checksum; the SSE4.2 crc32 instruction): start from 0, and the result of
# each call goes into the next.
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

#crc32c [*, addr | len] -> [* | crc]
# The CRC-32C of len bytes, 0 .. 2^32-1 ("123456789" gives 0xe3069283).
word crc32c
    0 -rot crc32c_update
end

# ── xxHash64 ──────────────────────────────────────────────────

#xxh64_seed [*, seed, addr | len] -> [* | hash]
# xxHash64 of len bytes with a seed: a fast 64-bit hash for tables and
# checksums (not cryptographic, not for adversarial keys; siphash24 is).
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

#xxh64 [*, addr | len] -> [* | hash]
# xxHash64 of len bytes (seed 0).
word xxh64
    0 -rot xxh64_seed
end

# ── SHA-512 ───────────────────────────────────────────────────

const SHA512_CTX_SIZE 208
const SHA512_DIGEST_SIZE 64

#sha512_init [* | ctx] -> [* | ctx]
# Starts a new hash in the context.
word sha512_init
    with ctx in
        ctx @ 0 + 0x6a09e667f3bcc908 !
        ctx @ 8 + 0xbb67ae8584caa73b !
        ctx @ 16 + 0x3c6ef372fe94f82b !
        ctx @ 24 + 0xa54ff53a5f1d36f1 !
        ctx @ 32 + 0x510e527fade682d1 !
        ctx @ 40 + 0x9b05688c2b3e6c1f !
        ctx @ 48 + 0x1f83d9abfb41bd6b !
        ctx @ 56 + 0x5be0cd19137e2179 !
        ctx @ 64 + 0 !
        ctx @ 72 + 0 !
        ctx @
    end
end

#sha512_compress [*, state | block] -> [*]
# The SHA-512 compression function: mixes one 128-byte block into the
# eight 64-bit words of state.
:asm sha512_compress {
    push rbx
    push rbp
    sub rsp, 656           ; W[0..79] and the round counter
    mov rdx, [r12]
    xor ecx, ecx
.load:
    mov rax, [rdx + rcx*8]
    bswap rax
    mov [rsp + rcx*8], rax
    inc ecx
    cmp ecx, 16
    jb .load
.sched:
    mov rax, [rsp + rcx*8 - 16]
    mov rdx, rax
    ror rdx, 19
    mov rsi, rax
    ror rsi, 61
    xor rdx, rsi
    shr rax, 6
    xor rax, rdx
    add rax, [rsp + rcx*8 - 56]
    mov rdx, [rsp + rcx*8 - 120]
    mov rsi, rdx
    ror rsi, 1
    mov rdi, rdx
    ror rdi, 8
    xor rsi, rdi
    shr rdx, 7
    xor rdx, rsi
    add rax, rdx
    add rax, [rsp + rcx*8 - 128]
    mov [rsp + rcx*8], rax
    inc ecx
    cmp ecx, 80
    jb .sched
    mov rdx, [r12 + 8]
    mov r8, [rdx]
    mov r9, [rdx + 8]
    mov r10, [rdx + 16]
    mov r11, [rdx + 24]
    mov rbx, [rdx + 32]
    mov rbp, [rdx + 40]
    mov rsi, [rdx + 48]
    mov rdi, [rdx + 56]
    mov qword [rsp + 640], 0
.round:
    mov rax, rbx
    ror rax, 14
    mov rcx, rbx
    ror rcx, 18
    xor rax, rcx
    mov rcx, rbx
    ror rcx, 41
    xor rax, rcx
    add rax, rdi
    mov rcx, rbx
    and rcx, rbp
    mov rdx, rbx
    not rdx
    and rdx, rsi
    xor rcx, rdx
    add rax, rcx
    mov rdx, [rsp + 640]
    add rax, [rsp + rdx*8]
    lea rcx, [rel .k]
    add rax, [rcx + rdx*8]
    mov rcx, r8
    ror rcx, 28
    mov rdx, r8
    ror rdx, 34
    xor rcx, rdx
    mov rdx, r8
    ror rdx, 39
    xor rcx, rdx
    push rcx
    mov rdx, r8
    and rdx, r9
    mov rcx, r8
    or rcx, r9
    and rcx, r10
    or rdx, rcx
    pop rcx
    add rcx, rdx
    mov rdi, rsi
    mov rsi, rbp
    mov rbp, rbx
    lea rbx, [r11 + rax]
    mov r11, r10
    mov r10, r9
    mov r9, r8
    lea r8, [rax + rcx]
    inc qword [rsp + 640]
    cmp qword [rsp + 640], 80
    jb .round
    mov rdx, [r12 + 8]
    add [rdx], r8
    add [rdx + 8], r9
    add [rdx + 16], r10
    add [rdx + 24], r11
    add [rdx + 32], rbx
    add [rdx + 40], rbp
    add [rdx + 48], rsi
    add [rdx + 56], rdi
    add rsp, 656
    pop rbp
    pop rbx
    add r12, 16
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

#sha512_update [*, ctx, addr | len] -> [* | ctx]
# Feeds len more bytes into the hash.
word sha512_update
    with ctx p n in
        ctx @ 64 + dup @ n @ + !
        while n @ 0 > do
            ctx @ 72 + @ 0 == n @ 128 >= and if
                ctx @ p @ sha512_compress
                p p @ 128 + !
                n n @ 128 - !
            else
                128 ctx @ 72 + @ - n @ min with take in
                    ctx @ 80 + ctx @ 72 + @ + p @ take @ memcpy 2drop
                    ctx @ 72 + dup @ take @ + !
                    p p @ take @ + !
                    n n @ take @ - !
                end
                ctx @ 72 + @ 128 == if
                    ctx @ dup 80 + sha512_compress
                    ctx @ 72 + 0 !
                end
            end
        end
        ctx @
    end
end

#sha512_final [*, ctx | out] -> [*]
# Finishes the hash and writes the 64-byte digest at out.  The context can
# be started again with sha512_init.
word sha512_final
    with ctx out in
        ctx @ 72 + @ with used in
            ctx @ 80 + used @ + 0x80 c!
            used used @ 1 + !
            used @ 112 > if
                ctx @ 80 + used @ + 128 used @ - memzero
                ctx @ dup 80 + sha512_compress
                used 0 !
            end
            ctx @ 80 + used @ + 120 used @ - memzero
            ctx @ 200 + ctx @ 64 + @ 8 * be64!
            ctx @ dup 80 + sha512_compress
        end
        8 for
            out @ 8 r@ - 8 * + ctx @ 8 r@ - 8 * + @ be64!
        end
    end
end

#sha512 [*, addr, len | out] -> [*]
# Writes the 64-byte SHA-512 digest of len bytes at out.
word sha512
    with p n out in
        SHA512_CTX_SIZE alloc
        with ctx in
            ctx @ sha512_init drop
            ctx @ p @ n @ sha512_update drop
            ctx @ out @ sha512_final
            ctx @ SHA512_CTX_SIZE free
        end
    end
end

#sha512_hex [*, addr, len | out] -> [*, out | hex_len]
# Writes the SHA-512 digest of len bytes at out as 128 lowercase hex
# digits, and leaves that string.
word sha512_hex
    with p n out in
        64 alloc
        with dg in
            p @ n @ dg @ sha512
            dg @ SHA512_DIGEST_SIZE out @ hex_encode
            dg @ 64 free
        end
    end
end
