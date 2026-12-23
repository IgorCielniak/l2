import stdlib/stdlib.sl
import stdlib/gvars.sl

# Compile-time code can use a program's globals and argc: asm that refers to
# a data label (`global`, `sized_global`) or to sys_argc gets the VM's own
# memory for it.  The compiled program starts with its own, fresh values.
global runs
sized_global block 16

word bump
    runs runs @ 1 + !
    block 8 + 5 !
end

word check
    runs @ 2 == static-assert
    block 8 + @ 5 == static-assert
    argc 0 >= static-assert
end compile-only

compile-time bump
compile-time bump
compile-time check

word main
    runs @ puti cr
    block 8 + @ puti cr
    0
end
