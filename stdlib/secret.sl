# secret - comparing and wiping passwords, tokens and keys
#
#   import secret.sl
#
#   given given_len token token_len secret_eq? not if refuse end
#   buf 32 secret_wipe  buf hfree
#
# streq stops at the first byte that differs, so how long it takes tells
# someone who sends guesses how much of one is right.  secret_eq? takes the same
# time wherever they differ, and secret_wipe is never left out, as a compiler
# may leave out a store that nothing reads.
#
# What they can not do: a secret's length shows in the time (compare digests,
# hash.sl's hmac_sha256 or sha256, when it must not), and a wipe reaches only
# the memory it is given.  Copies made before stay: those of str_cat and other
# words that make strings, of a strbuf that grew, of a file's or socket's
# buffer, what the kernel wrote to swap, and a number that was a value on the
# stack or in a register.

import stdlib.sl

# Whether two byte strings are equal.  Of two of the same length every byte is
# read, whatever the bytes are: the time depends on the length alone.  Of two
# lengths it is 0 at once, so whether the lengths are equal shows.
[*, a_addr:ptr:rsi, a_len:int:rdx, b_addr:ptr:rdi | b_len:int:rcx] -> [* | bool:rax]
:asm secret_eq? {
    xor eax, eax
    cmp rdx, rcx
    jne .done
    xor r8d, r8d                   ; the bits in which they differ
    test rcx, rcx
    jle .read
.byte:
    movzx edx, byte [rsi]
    xor dl, [rdi]
    or r8d, edx
    inc rsi
    inc rdi
    dec rcx
    jnz .byte
.read:
    ; (no jump on the result)
    cmp r8d, 1
    adc eax, 0
.done:
}
;
noinline

# Sets len bytes at addr to 0 (none for a len of 0 or less), at every
# optimization level, also when the memory is freed or left right after.
[*, addr:ptr:rdi | len:int:rcx] -> [*]
:asm secret_wipe {
    test rcx, rcx
    jle .done
    xor eax, eax
    rep stosb
.done:
}
;
noinline
