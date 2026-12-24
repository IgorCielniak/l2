# The compiler's own linker (--linker own, the default) against ld, cc and
# ar (--linker ld): a program with C functions and a C archive, as an
# executable, a PIE and with --libc, a shared library and an archive of
# --c-abi wrappers, built by both, run the same, and their ELF files have
# the same dynamic section's libraries, dynamic symbols and dynamic
# relocations (readelf's, apart from what cc's start files add); the
# archives have the same index (nm -s).  Then: the own linker needs no tool
# on PATH, --linker own refuses what only ld links, and --linker's and
# L2_LINKER's values are checked.
#
#   selfhost/l2s tools/l2tests/test_own_linker.sl -o build/l2tests/test_own_linker
#   build/l2tests/test_own_linker

import ./tools_support.sl

#need-tools [*] -> [*]
# The test is skipped without ld, cc, ar or readelf (ld links what the own
# linker's output is compared with).
word need-tools
    "ld" have? "cc" have? and "ar" have? and "readelf" have? and "nm" have? and not if
        "ld, cc, ar, readelf and nm are needed" skip-test
    end
end

#c-source [*] -> [*, addr | len]
# The C archive's code: C data (environ, stdout: copied into the program),
# a function pointer of libc's, printf's buffer flushed.
word c-source
    "#include <stdio.h>
#include <stdlib.h>
extern char **environ;
static long counter;
long fx_env(void) { return environ != 0; }
long fx_put(long x) { counter += x; fprintf(stdout, \"fx %ld\\n\", counter); fflush(stdout); return counter; }
long (*fx_ptr(void))(long) { return labs; }
"
end

#program [*] -> [*, addr | len]
# The program: the C archive's functions, libc's puts and labs.
word program
    "import stdlib.sl
extern long fx_env()
extern long fx_put(long x)
extern int puts(const char *s)
extern long labs(long x)
word main
    fx_env puti cr
    3 fx_put drop 4 fx_put puti cr
    \"hello\" drop puts drop
    -5 labs puti cr
    0
end
"
end

#library [*] -> [*, addr | len]
# The library of --c-abi words: one calls libc's labs, one puts.
word library
    "import stdlib.sl
extern int puts(const char *s)
extern long labs(long x)
word add2  # (a b -- c)
    + labs
end
word hello  # ( -- r)
    \"lib hi\" drop puts drop 0
end
"
end

#driver [*] -> [*, addr | len]
# The C program calling the library.
word driver
    "#include <stdio.h>
#include <stddef.h>
long l2_add2(size_t, ...); long l2_hello(size_t, ...);
int main(void) { printf(\"%ld\\n\", l2_add2(2, 3L, -9L)); fflush(stdout); l2_hello(0); return 0; }
"
end

#view-script [*] -> [*, addr | len]
# view.sh FILE: its libraries (DT_NEEDED, DT_SONAME, DT_RUNPATH), its
# dynamic symbols (name, type, binding, 1 when undefined) and its dynamic
# relocations but the relative ones (type, symbol), sorted, without the
# symbols cc's start files add.
word view-script
    "f=$1
readelf -dW \"$f\" | awk '/NEEDED|SONAME|RUNPATH|RPATH/ {print $2, $NF}'
readelf --dyn-syms -W \"$f\" | awk 'NR > 3 && $8 != x {n = $8; sub(/@.*/, x, n); print n, $4, $5, ($7 ~ /UND/)}' |
    grep -v -e _ITM_ -e __cxa_finalize -e __gmon_start__ | sort
readelf -rW \"$f\" | awk '/R_X86_64_/ && $3 !~ /RELATIVE/ {n = $5; sub(/@.*/, x, n); print $3, n}' |
    grep -v -e _ITM_ -e __cxa_finalize -e __gmon_start__ | sort
"
end

#view [*, path | path_len] -> [*, addr | len]
# view-script's report of the file in the scratch directory.
word view
    "view.sh" view-script write-scratch 2drop
    "sh view.sh " 2swap str_cat sh-ok out
end

#no-env [* | cmd] -> [* | cmd]
# The command without the runner's L2_LINKER: the default linker.
word no-env "L2_LINKER" "" cmd_env end

#build [*, args | args_len] -> [*]
# The compiler under test run in the scratch directory, which must succeed.
word build comp-cmd no-env run ok end

#c-archive [*] -> [*]
# libfx.a, from c-source, by cc and ar.
word c-archive
    "fx.c" c-source write-scratch 2drop
    "cc -O2 -c fx.c -o fx.o && ar rcs libfx.a fx.o" sh-ok
end

test-each "a program, by the own linker and by ld" ( "" ) ( "--pie" ) ( "--libc" ) ( "--libc --pie" )
    need-tools c-archive
    "p.sl" program write-scratch 2drop
    with f fn in
        "p.sl --no-cache libfx.a -o p-own --linker own " f @ fn @ str_cat build
        "p.sl --no-cache libfx.a -o p-ld --linker ld " f @ fn @ str_cat build
        "p-own" exe-out
        "p-ld" exe-out assert-str=
        # (puts's buffer flushed only when the C library ends the program)
        "p-own" exe-out "1\nfx 3\nfx 7\n7\n" assert-contains
        "p-own" view
        "p-ld" view assert-str=
    end
end

test "a shared library, by the own linker and by ld"
    need-tools
    "lib.sl" library write-scratch 2drop
    "driver.c" driver write-scratch 2drop
    "lib.sl --no-cache --artifact shared --c-abi -o libt-own.so --linker own" build
    "lib.sl --no-cache --artifact shared --c-abi -o libt-ld.so --linker ld" build
    "cc driver.c -o d-own ./libt-own.so && cc driver.c -o d-ld ./libt-ld.so" sh-ok
    "d-own" exe-out "6\nlib hi\n" assert-str=
    "d-ld" exe-out "6\nlib hi\n" assert-str=
    "libt-own.so" view
    "libt-ld.so" view assert-str=
end

test "an archive, by the own writer and by ar"
    need-tools
    "lib.sl" library write-scratch 2drop
    "driver.c" driver write-scratch 2drop
    "lib.sl --no-cache --artifact static --c-abi -o libt-own.a --linker own" build
    "lib.sl --no-cache --artifact static --c-abi -o libt-ld.a --linker ld" build
    "cc driver.c -o s-own libt-own.a" sh-ok
    "s-own" exe-out "6\nlib hi\n" assert-str=
    "nm -s libt-own.a" sh-ok out
    "nm -s libt-ld.a" sh-ok out assert-str=
    "ar t libt-own.a" sh-ok out "lib.o\n" assert-str=
end

# (no tool at all on PATH: l2s assembles and links itself)
test "no tool on PATH"
    "p.sl" "import stdlib.sl
extern int printf(const char *fmt, ...)
word main \"C %d\\n\" drop 42 1 printf drop 0 end
" write-scratch 2drop
    "empty" mkdir-scratch
    with d dn in
        "p.sl --no-cache -o p --libc" comp-cmd no-env "PATH" d @ dn @ cmd_env run ok
        "p.sl --no-cache -o q --libc --pie" comp-cmd no-env "PATH" d @ dn @ cmd_env run ok
        "p.sl --no-cache --artifact shared -o libq.so" comp-cmd no-env "PATH" d @ dn @ cmd_env run ok
        "p.sl --no-cache --artifact static -o libq.a" comp-cmd no-env "PATH" d @ dn @ cmd_env run ok
    end
    "p" exe-out "C 42\n" assert-str=
    "q" exe-out "C 42\n" assert-str=
end

# (thread-local C data: ld's alone; the own linker leaves it to ld unless
# it was asked for)
test "--linker own refuses what only ld links"
    need-tools
    "tl.c" "__thread long tl_v = 3;\nlong tl_get(void) { return tl_v; }\n" write-scratch 2drop
    "cc -O2 -c tl.c -o tl.o && ar rcs libtl.a tl.o" sh-ok
    "p.sl" "import stdlib.sl\nextern long tl_get()\nword main tl_get puti cr 0 end\n" write-scratch 2drop
    "p.sl --no-cache libtl.a -o p --linker own" comp-cmd no-env run
    rc 1 assert=
    err "[error] linker own: thread-local storage" assert-contains
    "p.sl --no-cache libtl.a -o p -v" build
    err "linker own: thread-local storage; using ld" assert-contains
    "p" exe-out "3\n" assert-str=
end

test "--linker and L2_LINKER's values"
    "p.sl" "import stdlib.sl\nextern long labs(long x)\nword main -3 labs drop 0 end\n" write-scratch 2drop
    "p.sl --no-cache -o p --linker gold" comp-cmd no-env run
    rc 2 assert=
    err "argument --linker: invalid choice: 'gold' (choose from 'own', 'ld', 'cc')" assert-contains
    "p.sl --no-cache -o p" comp-cmd no-env "L2_LINKER" "gold" cmd_env run
    rc 1 assert=
    err "unknown linker 'gold' in L2_LINKER (own, ld or cc)" assert-contains
    "p.sl --no-cache -o p --linker=own" build
end
