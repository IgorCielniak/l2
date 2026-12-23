import stdlib/stdlib.sl
import stdlib/io.sl

:asm big-size {
    lea rax, [rel big_buf_end]
    lea rbx, [rel big_buf]
    sub rax, rbx
    sub r12, 8
    mov [r12], rax
}
;

word ss
    # Full replacement of the runtime BSS buffer (ct-output-set-bss), with
    # a buffer of its own.  A replacement must itself provide every
    # runtime symbol: dstack/dstack_top, rstack/rstack_top, the
    # list_capture_* storage, l2_tls_on and __tls_main.  (To add storage while keeping
    # the standard layout, use ct-output-append-bss instead.)
    list-new
    "align 16" list-append
    "dstack: resb DSTK_BYTES" list-append
    "dstack_top:" list-append
    "align 16" list-append
    "rstack: resb RSTK_BYTES" list-append
    "rstack_top:" list-append
    "align 16" list-append
    "big_buf: resb 256" list-append
    "big_buf_end:" list-append
    "align 16" list-append
    "list_capture_sp: resq 1" list-append
    "list_capture_stack: resq 1024" list-append
    "l2_tls_on: resq 1" list-append
    "alignb 64" list-append
    "__tls_main: resb 65536" list-append
    ct-output-set-bss
end compile-only

word main
    big-size
    puti cr
end
compile-time ss