import stdlib.sl

# A page-aligned buffer in .bss (alignb 4096 after a smaller one): nasm
# raises the section's alignment to it and ld starts .bss at a page, so
# the own assembler's ELF writer does too (it started .bss 16-aligned:
# the same alignment within it, other addresses than nasm's and ld's).

#__bss_page_reserve [*] -> [*]
word __bss_page_reserve
    "bss_page_small: resb 24" ct-output-append-bss
    "alignb 4096" ct-output-append-bss
    "bss_page_buf: resb 64" ct-output-append-bss
end
immediate compile-only
__bss_page_reserve

#bss_page_addr [*] -> [* | addr]
:asm bss_page_addr {
    lea rax, [rel bss_page_buf]
    sub r12, 8
    mov [r12], rax
}
;

word main
    bss_page_addr 4096 % puti cr
    bss_page_addr dup 7 u8! u8@ puti cr
    0
end
