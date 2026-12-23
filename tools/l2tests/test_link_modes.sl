# --pie (a position-independent executable) and --libc (the C library
# starts the program: C stdio buffers are flushed at exit, as in C) in the
# compiler under test (support.sl's l2c-path), with the nasm and native
# backends; a program declaring C functions is linked with libc as l2c
# always did.  Each case builds and runs a program in its scratch
# directory and checks its exit status, its output and its ELF type.
#
#   selfhost/l2s tools/l2tests/test_link_modes.sl -o build/l2tests/test_link_modes
#   build/l2tests/test_link_modes

import ./tools_support.sl

#source [* | which] -> [*, addr | len]
# The program of a case: 0 prints argc and "pie"; 1 prints with C's
# printf (buffered: flushed only when the C library ends the program),
# then 5, and exits with 7.
word source
    if
        "import stdlib.sl
extern int printf(const char *fmt, ...)
word main \"hi from %s\\n\" drop \"libc\" drop 1 printf drop 5 puti cr 7 end
"
    else
        "import stdlib.sl\nword main argc puti cr \"pie\" puts 0 end\n"
    end
end

#elf-type [*, addr | len] -> [* | type]
# The e_type of the ELF file's contents: 2 for an executable, 3 for a
# shared object (a PIE); -1 when it is too short.
word elf-type
    18 < if drop -1 ret end
    dup 16 + c@ swap 17 + c@ 8 shl bor
end

# ( backend, program, flags, exit status, output, ELF type )
test-each "link modes"
    ( "nasm" 0 "--pie" 0 "1\npie\n" 3 )
    ( "nasm" 0 "" 0 "1\npie\n" 2 )
    ( "nasm" 1 "" 7 "5\n" 0 )
    ( "nasm" 1 "--libc" 7 "5\nhi from libc\n" 2 )
    ( "nasm" 1 "--libc --pie" 7 "5\nhi from libc\n" 3 )
    ( "native" 0 "--pie" 0 "1\npie\n" 3 )
    ( "native" 0 "" 0 "1\npie\n" 2 )
    ( "native" 1 "" 7 "5\n" 0 )
    ( "native" 1 "--libc" 7 "5\nhi from libc\n" 2 )
    ( "native" 1 "--libc --pie" 7 "5\nhi from libc\n" 3 )
    with b bn which f fn status o on type in
        "p.sl" which @ source write-scratch
        with src srcn in
            l2s src @ srcn @ cmd_arg "-o" cmd_arg "p" scratch-path cmd_arg "--no-cache --backend" args
            b @ bn @ cmd_arg f @ fn @ args run ok
        end
        "p" exe-out o @ on @ assert-str=
        rc status @ assert=
        # (without --libc the C library's buffer is never flushed; the
        # type is not checked there)
        type @ if "p" read-scratch elf-type type @ assert= end
    end
end
