# secret - comparing and wiping passwords, tokens and keys
#
#   import secret.sl
#
#   given given_len token token_len secret_eq? not if refuse end
#   buf 32 secret_wipe  buf hfree
#   26 secret_text let key:str in ... end       # 26 random letters and digits (130 bits)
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
import hma.sl

# Whether two byte strings are equal.  Of two of the same length every byte is
# read, whatever the bytes are: the time depends on the length alone.  Of two
# lengths it is 0 at once, so whether the lengths are equal shows.
[*, a_addr:ptr:rsi, a_len:int:rdx, b_addr:ptr:rdi | b_len:int:rcx] -> [* | bool:rax]
:asm secret_eq? {
    xor eax, eax
    cmp rdx, rcx
    jne .done
    xor r8d, r8d                   ; the bits in which they differ
    sub rcx, 8
    jl .few
.cell:
    mov rdx, [rsi]
    xor rdx, [rdi]
    or r8, rdx
    add rsi, 8
    add rdi, 8
    sub rcx, 8
    jge .cell
.few:
    add rcx, 8
    jle .read
.byte:
    movzx edx, byte [rsi]
    xor dl, [rdi]
    movzx edx, dl
    or r8, rdx
    inc rsi
    inc rdi
    dec rcx
    jnz .byte
.read:
    ; (no jump on the result)
    cmp r8, 1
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

# Up to 256 random bytes of the kernel's at addr (getrandom): how many.
[*, addr:ptr:rdi | len:int:rsi] -> [* | got:int|Err:rax]
:asm __random_bytes {
    mov eax, 318
    xor edx, edx
    syscall
}
;

# Fills the memory with random bytes nobody can guess.  Without the kernel's the
# program ends: a key that can be guessed is worse than none.
[*, addr:ptr | len:int] -> [*]
word secret_bytes
    let p n in
        while n 0 > do
            p n 256 min __random_bytes let got in
                got -4 == if continue end
                got 0 <= if "secret.sl: the kernel gives no random bytes" die end
                got p+! got neg n+!
            end
        end
    end
end

# n random characters of a to z and 2 to 7, 5 bits each: a key, a token, a
# name nobody can guess.  A new string.
[* | n:int] -> [* | own s:str]
word secret_text
    0 max dup 1 + halloc let n p in
        p n secret_bytes
        n for i in
            p i + u8@ 31 band let v in p i + v 26 < if v 'a' + else v 24 + end u8! end
        end
        p n + 0 u8!
        p n
    end
end
must-use
