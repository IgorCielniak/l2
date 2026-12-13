# rand - pseudo-random number generators: xorshift64* and PCG32
#
#   RNG_SIZE alloc 42 xs64_init       # an xorshift64* generator seeded with 42
#   dup rng_next putu cr              # 64 random bits
#   dup 6 rng_below puti cr           # 0 .. 5, every value equally likely
#   dup 1 6 rng_range puti cr         # 1 .. 6
#   dup array 10 rng_shuffle          # shuffles 10 cells at `array`
#   RNG_SIZE free
#
#   RNG_SIZE alloc 42 54 pcg32_init   # PCG32 (O'Neill's pcg32_srandom_r), stream 54
#   RNG_SIZE alloc rng_entropy xs64_init    # seeded from getrandom (or the clock)
#
# Both generators are fast and statistically good, and neither is
# cryptographic.  The core `rand` word is a separate, older LCG.
#
# xs64_next and pcg32_next are the raw generators (64 and 32 bits); the
# rng_ words work on either kind.  rng_below and rng_range draw without
# modulo bias (Lemire's multiply-and-reject method).
#
# Generator layout (RNG_SIZE = 24 bytes, caller allocated):
#   [rng + 0]   kind: 0 = xorshift64*, 1 = PCG32
#   [rng + 8]   state
#   [rng + 16]  stream increment (PCG32, always odd)

import stdlib.sl

const RNG_SIZE 24
const RNG_XS64 0
const RNG_PCG32 1

#__rng_splitmix [* | x] -> [* | y]
# The SplitMix64 output for state x: spreads a seed over all 64 bits.
word __rng_splitmix
    0x9e3779b97f4a7c15 +
    dup 30 shr bxor 0xbf58476d1ce4e5b9 *
    dup 27 shr bxor 0x94d049bb133111eb *
    dup 31 shr bxor
end

#xs64_init [*, rng | seed] -> [* | rng]
# An xorshift64* generator.  Any seed works (also 0): the state is the
# SplitMix64 output for it.
word xs64_init
    __rng_splitmix dup 0 == if drop 1 end
    over 8 + swap !
    dup RNG_XS64 !
    dup 16 + 0 !
end

#xs64_next [* | rng] -> [* | x]
# The next 64-bit output of an xorshift64* generator.
:asm xs64_next {
    mov rdi, [r12]
    mov rax, [rdi + 8]
    mov rdx, rax
    shr rdx, 12
    xor rax, rdx
    mov rdx, rax
    shl rdx, 25
    xor rax, rdx
    mov rdx, rax
    shr rdx, 27
    xor rax, rdx
    mov [rdi + 8], rax
    mov rdx, 0x2545F4914F6CDD1D
    imul rax, rdx
    mov [r12], rax
}
;

#pcg32_next [* | rng] -> [* | x]
# The next 32-bit output (0 .. 2^32-1) of a PCG32 generator (XSH RR).
:asm pcg32_next {
    mov rdi, [r12]
    mov rax, [rdi + 8]     ; the old state
    mov rdx, 6364136223846793005
    mov rcx, rax
    imul rcx, rdx
    add rcx, [rdi + 16]
    mov [rdi + 8], rcx     ; state * multiplier + increment
    mov rdx, rax
    shr rdx, 18
    xor rdx, rax
    shr rdx, 27            ; xorshifted, in the low 32 bits
    mov rcx, rax
    shr rcx, 59            ; the rotation
    ror edx, cl
    mov eax, edx
    mov [r12], rax
}
;

#pcg32_init [*, rng, seed | seq] -> [* | rng]
# A PCG32 generator on stream seq (as pcg32_srandom_r(seed, seq)): the
# same seed on different streams gives unrelated sequences.
word pcg32_init
    with rng seed seq in
        rng @ RNG_PCG32 !
        rng @ 8 + 0 !
        rng @ 16 + seq @ 1 shl 1 bor !
        rng @ pcg32_next drop
        rng @ 8 + dup @ seed @ + !
        rng @ pcg32_next drop
        rng @
    end
end

#rng_next [* | rng] -> [* | x]
# 64 random bits (a PCG32 generator runs twice, the first output high).
word rng_next
    dup @ RNG_PCG32 == if
        dup pcg32_next 32 shl swap pcg32_next bor
    else
        xs64_next
    end
end

#rng_below [*, rng | n] -> [* | x]
# A random x with 0 <= x < n, n taken as unsigned, without modulo bias.
# n = 0 stands for 2^64: x is then any cell.
word rng_below
    with rng n in
        n @ 0 == if
            rng @ rng_next
        else
            rng @ rng_next n @ um*
            # The high cell of x * n is uniform once the low cells below
            # 2^64 mod n are rejected.
            over n @ u< if
                n @ neg n @ u% with t in
                    while over t @ u< do
                        2drop rng @ rng_next n @ um*
                    end
                end
            end
            nip
        end
    end
end

#rng_range [*, rng, lo | hi] -> [* | x]
# A random x with lo <= x <= hi (signed), every value equally likely (the
# bounds given the other way round are swapped).
word rng_range
    2dup > if swap end
    with rng lo hi in
        rng @ hi @ lo @ - 1 + rng_below lo @ +
    end
end

#__rng_swap_cells [*, p | q] -> [*]
# Swaps the cells at p and q.
:asm __rng_swap_cells {
    mov rax, [r12]
    mov rdx, [r12 + 8]
    add r12, 16
    mov rcx, [rax]
    mov rsi, [rdx]
    mov [rax], rsi
    mov [rdx], rcx
}
;

#rng_shuffle [*, rng, addr | n] -> [*]
# Shuffles the n cells at addr in place (Fisher-Yates): every order is
# equally likely.
word rng_shuffle
    with rng a n in
        n @ 1 -
        while dup 0 > do
            a @ over 8 * +
            a @ rng @ 3 pick 1 + rng_below 8 * +
            __rng_swap_cells
            1 -
        end
        drop
    end
end

#rng_bytes [*, rng, addr | len] -> [*]
# Fills len bytes at addr with random bytes.
word rng_bytes
    with rng p n in
        while n @ 8 >= do
            p @ rng @ rng_next !
            p p @ 8 + !
            n n @ 8 - !
        end
        n @ 0 > if
            rng @ rng_next
            n @ for
                p @ over c!
                8 shr
                p p @ 1 + !
            end
            drop
        end
    end
end

#rng_entropy [*] -> [* | seed]
# 64 bits from the kernel (getrandom), or, when that fails, from the
# real-time clock in nanoseconds.  For seeding the generators.
:asm rng_entropy {
    sub rsp, 16
    mov rax, 318           ; getrandom
    mov rdi, rsp
    mov rsi, 8
    xor edx, edx
    syscall
    cmp rax, 8
    je .done
    mov rax, 228           ; clock_gettime
    xor edi, edi           ; CLOCK_REALTIME
    mov rsi, rsp
    syscall
    mov rax, [rsp]
    imul rax, rax, 1000000000
    add rax, [rsp + 8]
    mov [rsp], rax
.done:
    mov rax, [rsp]
    add rsp, 16
    sub r12, 8
    mov [r12], rax
}
;
