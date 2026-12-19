import stdlib.sl

# A word run at compile time, then optimized (its constant `0 if` folded
# away: a new body), then run again in the program (main, built from the
# new body; under --script too): the compile-time run's label positions of
# the old body are not reused.
word __t_reserve
    "t_buf: resb 64" ct-output-append-bss
end
immediate compile-only
__t_reserve

:asm tb {
    lea rax, [rel t_buf]
    sub r12, 8
    mov [r12], rax
}
;

word countdown
    begin
        tb @ dup 0 == if drop ret end
        1 - 0 if drop ret end
        tb 8 + dup @ 1 + !
        tb swap !
    again
end

word ct-run tb 2 ! countdown end
compile-time ct-run

word main tb 8 + 0 ! tb 3 ! countdown tb 8 + @ puti cr 7 puti cr 0 end
