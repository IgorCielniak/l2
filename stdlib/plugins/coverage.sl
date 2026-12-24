# coverage - records the source lines a program runs: the plugin of --coverage
#
#   l2s app.sl --coverage -o app        (or -p coverage)
#   ./app && build/l2cov app
#
# Each point of the program's code (a source line's start) sets a byte of
# its own.  The bytes are l2cov.out itself, mapped at the program's start,
# so they are there however the program ends.  app.covmap has the points in
# the bytes' order, a line "PATH<tab>LINE<tab>WORD" each.
#
# The compiler places the points as it writes the optimized code; what they
# do is ct-program-point-code's text, so a plugin of one's own can count or
# trace lines the same way.

#_begin [*] -> [*]
# l2cov.out made the size of the points' bytes and mapped over them.
:asm _begin [*] -> [*] {
    lea rdi, [rel __l2_cov_path]
    mov rsi, 578
    mov rdx, 420
    mov rax, 2
    syscall
    test rax, rax
    js .done
    push rax
    mov rdi, rax
    mov rsi, __l2_points_size
    mov rax, 77
    syscall
    lea rdi, [rel __l2_points]
    mov rsi, __l2_points_size
    mov rdx, 3
    mov r10, 17
    mov r8, [rsp]
    xor r9d, r9d
    mov rax, 9
    syscall
    pop rdi
    mov rax, 3
    syscall
.done:
    ret
__l2_cov_path:
    db "l2cov.out", 0
}
;

#_map [* | event] -> [*]
# program.emitted: the points written to the artifact's .covmap.  (No word
# of the stdlib is used here: the program need not import it, nor see what a
# plugin does.)
word _map
    event-payload "artifact" map-get if
        ".covmap" string-append ct-program-points ct-file-write
        if "cannot write the coverage map" ct-diagnostic-error end
    else drop end
end
compile-only

#plugin-init [*] -> [*]
word plugin-init
    "mov byte [rel __l2_points + %], 1" 1 ct-program-point-code
    "_begin" ct-program-at-start
    "program.emitted" "_map" nil ct-event-subscribe drop
end
compile-only
