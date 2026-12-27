import ../../stdlib/stdlib.sl
import ../../stdlib/hma.sl

# --check-memory: a freed block is not given out again at once: it waits
# in the quarantine, filled with 0xfd, until 32768 blocks freed after it
# (or 8 MiB of them) push it out; then its memory is used again.  Nothing
# is reported.  (The freed block is read by peek, which
# --check-memory=full does not check as it happens: nothing is reported
# there either.)

#peek [* | addr] -> [* | byte]
# The byte at addr, as u8@ reads it without the checks.
:asm peek {
    mov rax, [r12]
    movzx eax, byte [rax]
    mov [r12], rax
}
;

word main
    64 halloc dup hfree
    64 halloc
    2dup == puti cr                      # 0: not the freed block
    over 5 + peek puti cr                # 253: the freed block's fill
    hfree
    let p in
        0 0
        let first n in
            40000 for
                n 1 + n!
                64 halloc
                dup p == first 0 == and if n first! end
                hfree
            end
            first puti cr                # 32768: when the quarantine let it go
        end
    end
    halloc_count puti cr                 # 0
    0
end
