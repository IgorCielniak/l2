# The compiler's own linker (--linker own, the default) against ld, cc and
# ar (--linker ld): a program with C functions and a C archive, as an
# executable, a PIE and with --libc, a shared library and an archive of
# --c-abi wrappers, built by both, run the same, and their ELF files have
# the same dynamic section's libraries, dynamic symbols and dynamic
# relocations (readelf's, apart from what cc's start files add); the
# archives have the same index (nm -s).  The same for thread-local
# storage, symbol versions, DT_GNU_HASH and PT_GNU_RELRO (-z now, -z
# norelro), REL objects, text relocations, linker scripts and the ld
# options the own linker knows.  Then: the own linker needs no tool on
# PATH, --linker own refuses what only ld links, and --linker's and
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

#view-versions [*, path | path_len] -> [*, addr | len]
# The file's dynamic symbols with their versions (NAME@VERSION), the
# versions it needs (each library's), whether it has DT_GNU_HASH and
# PT_GNU_RELRO, and its DT_FLAGS and DT_FLAGS_1, sorted.
word view-versions
    "vv.sh" "f=$1
readelf --dyn-syms -W \"$f\" | awk 'NR > 3 && $8 != x {print $8}' | grep -v -e _ITM_ -e __cxa_finalize -e __gmon_start__ | sort
readelf -VW \"$f\" | awk '/File:/ {f = $5} /Name:/ {print f, $3}' | sort
readelf -dW \"$f\" | awk '/GNU_HASH/ {print $2} /FLAGS/ {$1 = x; print}'
readelf -lW \"$f\" | grep -c GNU_RELRO || true
" write-scratch 2drop
    "sh vv.sh " 2swap str_cat sh-ok out
end

#relro-source [*] -> [*, addr | len]
# C code that says whether the pages of a .got entry and of a .got.plt
# slot are writable once the program runs, and calls printf (a PLT
# entry).
word relro-source
    "#include <stdio.h>
extern char **environ;
extern char _GLOBAL_OFFSET_TABLE_[];
static long w(void *a) {
    FILE *f = fopen(\"/proc/self/maps\", \"r\"); char l[512]; unsigned long lo, hi; char pm[8]; long r = -1;
    while (fgets(l, sizeof l, f))
        if (sscanf(l, \"%lx-%lx %7s\", &lo, &hi, pm) == 3 && (unsigned long)a >= lo && (unsigned long)a < hi) { r = pm[1] == 'w'; break; }
    fclose(f); return r;
}
long rw_got(void) { void *p; __asm__(\"lea environ@GOTPCREL(%%rip), %0\" : \"=r\"(p)); return w(p); }
long rw_gotplt(void) { printf(\"%d\\n\", environ != 0); fflush(stdout); return w(_GLOBAL_OFFSET_TABLE_ + 24); }
"
end

# (PT_GNU_RELRO: the GOT read-only once the program is relocated, .got.plt
# too with -z now; the versions libc's symbols are bound to, as ld records
# them)
test-each "versions, DT_GNU_HASH and RELRO, by the own linker and by ld" ( "" "0\n1\n" ) ( "--pie" "0\n1\n" ) ( "--libc" "0\n1\n" ) ( "-Wl,-z,now" "0\n0\n" ) ( "--pie -Wl,-z,now" "0\n0\n" ) ( "-Wl,-z,norelro" "1\n1\n" ) ( "--libc -Wl,-z,norelro,-z,now" "1\n1\n" )
    need-tools
    let f fn x xn in
        "rr.c" relro-source write-scratch 2drop
        "cc -O2 -c rr.c -o rr.o && rm -f librr.a && ar rcs librr.a rr.o" sh-ok
        "p.sl" "import stdlib.sl
extern long rw_got()
extern long rw_gotplt()
word main rw_gotplt rw_got puti cr puti cr 0 end
" write-scratch 2drop
        "p.sl --no-cache librr.a -o p-own --linker own " f fn str_cat build
        "p.sl --no-cache librr.a -o p-ld --linker ld " f fn str_cat build
        "p-own" exe-out "1\n" x xn str_cat assert-str=
        "p-ld" exe-out "1\n" x xn str_cat assert-str=
        "p-own" view-versions
        "p-ld" view-versions assert-str=
        "p-own" view
        "p-ld" view assert-str=
    end
end

test "versions and DT_GNU_HASH in a shared library, by the own linker and by ld"
    need-tools
    "lib.sl" library write-scratch 2drop
    "driver.c" driver write-scratch 2drop
    "lib.sl --no-cache --artifact shared --c-abi -o libt-own.so --linker own" build
    "lib.sl --no-cache --artifact shared --c-abi -o libt-ld.so --linker ld" build
    "cc driver.c -o d-own ./libt-own.so" sh-ok
    "d-own" exe-out "6\nlib hi\n" assert-str=
    "libt-own.so" view-versions
    "libt-ld.so" view-versions assert-str=
end

#view-tls [*, path | path_len] -> [*, addr | len]
# view's report without __tls_get_addr and the dynamic loader's library:
# ld keeps a PLT entry for the call it relaxes away in an executable, and
# in a shared library leaves the symbol unbound (the own linker binds it,
# the loader's library needed).
word view-tls
    "view.sh" view-script write-scratch 2drop
    "sh view.sh " 2swap str_cat " | grep -v -e __tls_get_addr -e ld-linux-x86-64" str_cat sh-ok out
end

#tls-source [*] -> [*, addr | len]
# Thread-local C data: initialized and zeroed, static and global, one in
# another object, one aligned to 32; set and read on a thread of its own.
word tls-source
    "#include <pthread.h>
__thread long tl_v = 3;
__thread long tl_z;
static __thread long tl_s = 5;
static __thread long tl_s2;
extern __thread long tl_ext;
extern __thread char tl_al[3];
long tl_get(void) { return tl_v + tl_z + tl_s + tl_ext + tl_s2 + tl_al[1]; }
void tl_set(long x) { tl_z = x; tl_ext += x; tl_s2 = 2 * x; tl_al[1] = 1; }
static void *th(void *a) { tl_set(1000); return (void *)tl_get(); }
long tl_thread(void) { pthread_t t; void *r; pthread_create(&t, 0, th, 0); pthread_join(t, &r); return (long)r; }
"
end

#tls-archive [*, cflags | cflags_len] -> [*]
# libtl.a: tls-source and the other object's data, compiled with the
# flags.
word tls-archive
    let f fn in
        "tl.c" tls-source write-scratch 2drop
        "tl2.c" "__thread long tl_ext = 100;\n__thread char tl_al[3] __attribute__((aligned(32)));\n" write-scratch 2drop
        "cc -O2 " f fn str_cat " -c tl.c -o tl.o && cc -O2 " str_cat f fn str_cat
        " -c tl2.c -o tl2.o && rm -f libtl.a && ar rcs libtl.a tl.o tl2.o" str_cat sh-ok
    end
end

# (an executable's general and local dynamic code, and its TLS
# descriptors, relaxed as ld relaxes them)
test-each "thread-local storage in a program, by the own linker and by ld" ( "" "" ) ( "" "--pie" ) ( "-fPIC" "" ) ( "-fPIC" "--pie" ) ( "-fPIC -mtls-dialect=gnu2" "" ) ( "-fPIC -mtls-dialect=gnu2" "--libc --pie" )
    need-tools
    let c cn f fn in
        c cn tls-archive
        "p.sl" "import stdlib.sl
extern long tl_get()
extern void tl_set(long x)
extern long tl_thread()
word main
    tl_get puti cr
    7 tl_set tl_get puti cr
    tl_thread puti cr
    tl_get puti cr
    0
end
" write-scratch 2drop
        "p.sl --no-cache libtl.a -o p-own --linker own " f fn str_cat build
        "p.sl --no-cache libtl.a -o p-ld --linker ld " f fn str_cat build
        "p-own" exe-out "108\n137\n4109\n137\n" assert-str=
        "p-ld" exe-out "108\n137\n4109\n137\n" assert-str=
        "p-own" view-tls
        "p-ld" view-tls assert-str=
        "readelf -lW p-own | awk '$1 == \"TLS\" {print $5, $6, $7}'" sh-ok out
        "readelf -lW p-ld | awk '$1 == \"TLS\" {print $5, $6, $7}'" sh-ok out assert-str=
    end
end

test-each "thread-local storage in a shared library, by the own linker and by ld" ( "-fPIC" ) ( "-fPIC -ftls-model=initial-exec" ) ( "-fPIC -mtls-dialect=gnu2" )
    need-tools
    let c cn in
        c cn tls-archive
        "lib.sl" "import stdlib.sl
extern long tl_get()
extern void tl_set(long x)
extern long tl_thread()
word get  # ( -- r)
    tl_get
end
word set  # (x -- r)
    tl_set 0
end
word thr  # ( -- r)
    tl_thread
end
" write-scratch 2drop
        "d.c" "#include <stdio.h>
#include <stddef.h>
long l2_get(size_t, ...); long l2_set(size_t, ...); long l2_thr(size_t, ...);
int main(void) { printf(\"%ld \", l2_get(0)); l2_set(1, 7L); printf(\"%ld %ld %ld\\n\", l2_get(0), l2_thr(0), l2_get(0)); return 0; }
" write-scratch 2drop
        "lib.sl --no-cache --artifact shared --c-abi libtl.a -o libt-own.so --linker own" build
        "lib.sl --no-cache --artifact shared --c-abi libtl.a -o libt-ld.so --linker ld" build
        "cc d.c -o d-own ./libt-own.so && cc d.c -o d-ld ./libt-ld.so" sh-ok
        "d-own" exe-out "108 137 4109 137\n" assert-str=
        "d-ld" exe-out "108 137 4109 137\n" assert-str=
        "libt-own.so" view-tls
        "libt-ld.so" view-tls assert-str=
        "readelf -dW libt-own.so | grep FLAGS" sh out
        "readelf -dW libt-ld.so | grep FLAGS" sh out assert-str=
    end
end

test-each "a shared library's thread-local data in a program, by the own linker and by ld" ( "" "" ) ( "" "--pie" ) ( "-fPIC" "" ) ( "-fPIC -mtls-dialect=gnu2" "--pie" )
    need-tools
    let c cn f fn in
        "tv.c" "__thread long tv = 7;\n__thread long tv2;\nlong tv_get2(void) { return tv2; }\n" write-scratch 2drop
        "te.c" "extern __thread long tv;\nextern __thread long tv2;\nlong te_get(void) { tv2 += 2; return tv * 10 + tv2; }\n" write-scratch 2drop
        "cc -O2 -fPIC -shared tv.c -o libtv.so && cc -O2 " c cn str_cat " -c te.c -o te.o && rm -f libte.a && ar rcs libte.a te.o" str_cat sh-ok
        "p.sl" "import stdlib.sl
extern long te_get()
extern long tv_get2()
word main te_get puti cr te_get puti cr tv_get2 puti cr 0 end
" write-scratch 2drop
        "p.sl --no-cache libte.a ./libtv.so -o p-own --linker own " f fn str_cat build
        "p.sl --no-cache libte.a ./libtv.so -o p-ld --linker ld " f fn str_cat build
        "p-own" exe-out "72\n74\n4\n" assert-str=
        "p-ld" exe-out "72\n74\n4\n" assert-str=
        "p-own" view-tls
        "p-ld" view-tls assert-str=
    end
end

#rel-width [* | type] -> [* | n]
# How many bytes a relocation of the type writes (0: none).
word rel-width
    dup 0 == over 35 == or if drop 0 ret end
    dup 1 == over 24 == or over 25 == or over 29 == or over 33 == or
    over 16 >= rot 18 <= and or if 8 else 4 end
end

#rela>rel [*, name | name_len] -> [*]
# The scratch directory's object rewritten with REL relocations, as an
# assembler that writes them would: each addend in the bytes it
# relocates, each entry 16 bytes.
word rela>rel
    scratch-path
    let p pn in
        p pn file_read not if "cannot read the object" fail-test end
        let a n in
            a 40 + @ a + a 60 + u16@
            let sh shn in
                0
                with k in
                    while k @ shn < do
                        sh k @ 64 * +
                        with h in
                            h @ 4 + u32@ 4 == if
                                a sh h @ 44 + u32@ 64 * + 24 + @ + a h @ 24 + @ + h @ 32 + @ 24 /
                                with d e cnt in
                                    0
                                    with j in
                                        while j @ cnt @ < do
                                            e @ j @ 24 * + dup @ over 8 + @ rot 16 + @
                                            with off info add in
                                                info @ 0xffffffff band rel-width
                                                dup 8 == if drop d @ off @ + add @ !
                                                elif 4 == if d @ off @ + add @ u32! end
                                                e @ j @ 16 * + dup off @ ! 8 + info @ !
                                            end
                                            j j @ 1 + !
                                        end
                                    end
                                    h @ 4 + 9 u32! h @ 32 + cnt @ 16 * ! h @ 56 + 16 !
                                end
                            end
                        end
                        k k @ 1 + !
                    end
                end
            end
            p pn a n file_write n != if "cannot write the object" fail-test end
        end
    end
end

# (REL relocations, as the i386's assemblers write them: their addends
# in the bytes; ld's x86-64 linker reads no addend there, so its link of
# the RELA object is what the own linker's of the REL one is compared
# with)
test-each "REL objects, by the own linker, and the RELA ones by ld" ( "" "" ) ( "" "--pie" ) ( "" "--libc" ) ( "-fPIC" "--artifact shared --c-abi" )
    need-tools
    let c cn f fn in
        "fx.c" c-source write-scratch 2drop
        "cc -O2 -g " c cn str_cat " -c fx.c -o fx.o && cp fx.o fxr.o" str_cat sh-ok
        "fxr.o" rela>rel
        "readelf -SW fxr.o | grep -c ' REL '" sh-ok out "0\n" assert-str!=
        "rm -f libfx.a libfxr.a && ar rcs libfx.a fx.o && ar rcs libfxr.a fxr.o" sh-ok
        "p.sl" program write-scratch 2drop
        "p.sl --no-cache libfxr.a -o p-own --linker own " f fn str_cat build
        "p.sl --no-cache libfx.a -o p-ld --linker ld " f fn str_cat build
        cn 0 == if
            "p-own" exe-out "1\nfx 3\nfx 7\n7\n" assert-contains
            "p-own" exe-out
            "p-ld" exe-out assert-str=
        else
            # (the library's functions called from C)
            "d.c" "#include <stdio.h>\n#include <stddef.h>\nlong l2_main(size_t, ...);\nint main(void) { return (int)l2_main(0); }\n" write-scratch 2drop
            "cc d.c -o d-own ./p-own && cc d.c -o d-ld ./p-ld" sh-ok
            "d-own" exe-out "1\nfx 3\nfx 7\n7\n" assert-contains
        end
        "p-own" view
        "p-ld" view assert-str=
    end
end

#textrel-source [*] -> [*, addr | len]
# Code whose read-only data holds addresses: of a global symbol (in a
# shared library, a symbolic relocation) and of a local one (relative).
word textrel-source
    ".text
.globl tx_get
tx_get:
    mov tref(%rip), %rax
    mov (%rax), %rax
    add tref+8(%rip), %rax
    ret
.section .rodata
.p2align 3
tref: .quad tv
    .quad 7
.data
.globl tv
tv: .quad 42
"
end

# (ld writes them too, with a warning; -z text makes them an error)
test "text relocations, by the own linker and by ld"
    need-tools
    "tx.s" textrel-source write-scratch 2drop
    "cc -c tx.s -o tx.o && rm -f libtx.a && ar rcs libtx.a tx.o" sh-ok
    "lib.sl" "import stdlib.sl\nextern long tx_get()\nword get  # ( -- r)\n    tx_get\nend\n" write-scratch 2drop
    "d.c" "#include <stdio.h>\n#include <stddef.h>\nlong l2_get(size_t, ...);\nint main(void) { printf(\"%ld\\n\", l2_get(0)); return 0; }\n" write-scratch 2drop
    "lib.sl --no-cache --artifact shared --c-abi libtx.a -o libt-own.so --linker own" build
    err "[warn] link: creating DT_TEXTREL in a shared object" assert-contains
    "lib.sl --no-cache --artifact shared --c-abi libtx.a -o libt-ld.so --linker ld" build
    "cc d.c -o d-own ./libt-own.so && cc d.c -o d-ld ./libt-ld.so" sh-ok
    "d-own" exe-out "49\n" assert-str=
    "d-ld" exe-out "49\n" assert-str=
    "libt-own.so" view
    "libt-ld.so" view assert-str=
    "readelf -dW libt-own.so | awk '/TEXTREL/ {$1 = x; print}'" sh-ok out
    "readelf -dW libt-ld.so | awk '/TEXTREL/ {$1 = x; print}'" sh-ok out assert-str=
    # (a PIE's: relative relocations)
    "p.sl" "import stdlib.sl\nextern long tx_get()\nword main tx_get puti cr 0 end\n" write-scratch 2drop
    "p.sl --no-cache libtx.a -o p-own --pie --linker own" build
    "p.sl --no-cache libtx.a -o p-ld --pie --linker ld" build
    "p-own" exe-out "49\n" assert-str=
    "p-ld" exe-out "49\n" assert-str=
    "readelf -dW p-own | grep -c TEXTREL" sh-ok out "2\n" assert-str=
    "lib.sl --no-cache --force --artifact shared --c-abi libtx.a -o libt-own.so --linker own -Wl,-z,text" comp-cmd no-env run
    rc 1 assert=
    err "R_X86_64_64 against `tv' in a read-only section, with -z text" assert-contains
end

# (libc.so's and libm.so's forms: comments, OUTPUT_FORMAT, GROUP,
# AS_NEEDED, INPUT; a name the current directory does not have found in
# the library directories)
test "linker scripts, by the own linker and by ld"
    need-tools c-archive
    "sub" mkdir-scratch 2drop
    "cc -O2 -c fx.c -o sub/fx2.o && rm -f sub/libfx2.a && ar rcs sub/libfx2.a sub/fx2.o" sh-ok
    "libsc.so" "/* GNU ld script */\nOUTPUT_FORMAT(elf64-x86-64)\nGROUP ( libfx.a AS_NEEDED ( -lm ) )\nINPUT(-lc)\n" write-scratch 2drop
    "sub/libsd.so" "OUTPUT_FORMAT(elf64-x86-64, elf64-x86-64, elf64-x86-64)\nOUTPUT_ARCH(i386:x86-64)\nINPUT(libfx2.a)\n" write-scratch 2drop
    "p.sl" program write-scratch 2drop
    "p.sl --no-cache -L. -lsc -o p-own --linker own" build
    "p.sl --no-cache -L. -lsc -o p-ld --linker ld" build
    "p-own" exe-out
    "p-ld" exe-out assert-str=
    "p-own" view
    "p-ld" view assert-str=
    "p.sl --no-cache -Lsub -lsd -o q-own --linker own" build
    "q-own" exe-out "1\nfx 3\nfx 7\n7\n" assert-contains
    # (any other command: ld's)
    "libse.so" "ENTRY(_start)\nINPUT(libfx.a)\n" write-scratch 2drop
    "p.sl --no-cache -L. -lse -o r --linker own" comp-cmd no-env run
    rc 1 assert=
    err "[error] linker own: the linker script command ENTRY" assert-contains
    "p.sl --no-cache -L. -lse -o r -v" build
    err "linker own: the linker script command ENTRY; using ld" assert-contains
    "r" exe-out "1\nfx 3\nfx 7\n7\n" assert-contains
end

# (-Wl's options for ld that the own linker knows: given to ld itself as
# its options)
test-each "ld options for a shared library, by the own linker and by ld" ( "-Wl,-rpath,/opt/x:/opt/y,-soname,libt.so.1" ) ( "-Wl,--disable-new-dtags,-rpath=/opt/z" ) ( "-Wl,-z,now,-z,relro,--hash-style=sysv" ) ( "-Wl,--as-needed -lm" ) ( "-Wl,--hash-style=gnu,-z,nodelete,-z,origin" ) ( "-Wl,--no-undefined,-z,defs,--start-group,--end-group" )
    need-tools
    let f fn in
        "lib.sl" library write-scratch 2drop
        "driver.c" driver write-scratch 2drop
        "lib.sl --no-cache --artifact shared --c-abi -o libt-own.so --linker own " f fn str_cat build
        "lib.sl --no-cache --artifact shared --c-abi -o libt-ld.so --linker ld " f fn str_cat build
        "cc driver.c -o d-own ./libt-own.so && ln -sf libt-own.so libt.so.1 && LD_LIBRARY_PATH=. ./d-own" sh-ok out "6\nlib hi\n" assert-str=
        "libt-own.so" view
        "libt-ld.so" view assert-str=
        "libt-own.so" view-versions
        "libt-ld.so" view-versions assert-str=
        "readelf -dW libt-own.so | awk '/ HASH|FLAGS/ {print $2, $3, $4, $5}'" sh-ok out
        "readelf -dW libt-ld.so | awk '/ HASH|FLAGS/ {print $2, $3, $4, $5}'" sh-ok out assert-str=
    end
end

test-each "ld options for a program, by the own linker and by ld" ( "-Wl,--export-dynamic" ) ( "-Wl,-E,-z,now" ) ( "--pie -Wl,-rpath,/opt/q" ) ( "-Wl,-L,sub,-l,fx2 -Wl,-Bstatic -lfx3 -Wl,-Bdynamic" )
    need-tools c-archive
    let f fn in
        # (libfx3's archive and shared library: -Bstatic takes the archive)
        "sub" mkdir-scratch 2drop
        "x.c" "long fx_x(void) { return 1; }\n" write-scratch 2drop
        "cc -O2 -c x.c -o sub/x.o && rm -f sub/libfx2.a sub/libfx3.a && ar rcs sub/libfx2.a sub/x.o && ar rcs sub/libfx3.a sub/x.o && cc -shared -fPIC x.c -o sub/libfx3.so" sh-ok
        "p.sl" program write-scratch 2drop
        "p.sl --no-cache libfx.a -o p-own --linker own " f fn str_cat build
        "p.sl --no-cache libfx.a -o p-ld --linker ld " f fn str_cat build
        "p-own" exe-out
        "p-ld" exe-out assert-str=
        "p-own" view
        "p-ld" view assert-str=
    end
end

test "--no-undefined, by the own linker and by ld"
    need-tools
    "lib.sl" "import stdlib.sl\nextern long nothere(long x)\nword get  # ( -- r)\n    3 nothere\nend\n" write-scratch 2drop
    "lib.sl --no-cache --artifact shared --c-abi -o libt-own.so --linker own" build
    "lib.sl --no-cache --artifact shared --c-abi -o libt-ld.so --linker ld" build
    "lib.sl --no-cache --force --artifact shared --c-abi -o libt-own.so --linker own -Wl,--no-undefined" comp-cmd no-env run
    rc 1 assert=
    err "[error] link: undefined reference to `nothere'" assert-contains
    "lib.sl --no-cache --force --artifact shared --c-abi -o libt-ld.so --linker ld -Wl,--no-undefined" comp-cmd no-env run
    rc 1 assert=
    err "undefined reference to `nothere'" assert-contains
end

# (an ld option the own linker does not know: ld's, given its options)
test "an unknown ld option"
    need-tools
    "p.sl" "import stdlib.sl\nextern long labs(long x)\nword main -3 labs puti cr 0 end\n" write-scratch 2drop
    "p.sl --no-cache -o p --linker own -Wl,-Map,p.map" comp-cmd no-env run
    rc 1 assert=
    err "[error] linker own: the ld option -Map" assert-contains
    "p.sl --no-cache -o p -v -Wl,-Map,p.map" build
    err "linker own: the ld option -Map; using ld" assert-contains
    "p" exe-out "3\n" assert-str=
    "test -s p.map" sh-ok
    "p.sl --no-cache -o p --linker own -Wl,--hash-style=mips" comp-cmd no-env run
    rc 1 assert=
    err "[error] linker own: the ld option --hash-style=mips" assert-contains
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

# (a thin archive: ld's alone; the own linker leaves it to ld unless it
# was asked for)
test "--linker own refuses what only ld links"
    need-tools
    "tl.c" "long tl_get(void) { return 3; }\n" write-scratch 2drop
    "cc -O2 -c tl.c -o tl.o && rm -f libtl.a && ar rcsT libtl.a tl.o" sh-ok
    "p.sl" "import stdlib.sl\nextern long tl_get()\nword main tl_get puti cr 0 end\n" write-scratch 2drop
    "p.sl --no-cache libtl.a -o p --linker own" comp-cmd no-env run
    rc 1 assert=
    err "[error] linker own: a thin archive" assert-contains
    "p.sl --no-cache libtl.a -o p -v" build
    err "linker own: a thin archive; using ld" assert-contains
    "p" exe-out "3\n" assert-str=
end

# (an IFUNC's callers need the address its resolver returns: ld's, the
# own linker called the resolver itself)
test "--linker own refuses an IFUNC"
    need-tools
    "fi.c" "static long impl(void) { return 11; }\nstatic long (*pick(void))(void) { return impl; }\nlong fi_get(void) __attribute__((ifunc(\"pick\")));\n" write-scratch 2drop
    "cc -O2 -c fi.c -o fi.o && rm -f libfi.a && ar rcs libfi.a fi.o" sh-ok
    "p.sl" "import stdlib.sl\nextern long fi_get()\nword main fi_get puti cr 0 end\n" write-scratch 2drop
    "p.sl --no-cache libfi.a -o p --linker own" comp-cmd no-env run
    rc 1 assert=
    err "[error] linker own: an IFUNC symbol (STT_GNU_IFUNC), fi_get" assert-contains
    "p.sl --no-cache libfi.a -o p -v" build
    err "; using ld" assert-contains
    "p" exe-out "11\n" assert-str=
end

# The C++ of the unwinding tests: an exception thrown through frames of
# other functions (inline ones of both objects: one of each is left out),
# caught here.
word cxx-source
    "#include <stdexcept>
#include <cstdio>
template <class T> __attribute__((noinline)) long cx_twice(T x) { if (x > 90) throw std::runtime_error(\"big\"); return x * 2; }
long cx_deep(long x);
extern \"C\" long CXNAME(long x) {
    try { std::string s(\"a string that is on the heap, freed on the way\"); return cx_twice(cx_deep(x)) + s.size(); }
    catch (const std::runtime_error &e) { printf(\"caught %s\\n\", e.what()); fflush(stdout); return -1; }
}
#ifdef CXDEEP
long cx_deep(long x) { std::string s(\"another string that is on the heap, freed\"); if (x < 0) throw std::runtime_error(\"negative\"); return cx_twice(x) - x + (s.size() == 0); }
#endif
"
end

#cxx-exe [*, flags | len] -> [*]
# The program of the C++ code linked by the own linker with the flags.
word cxx-exe
    with f fn in
        "p.sl --no-cache --force libcx.a -L . -l stdc++ -l libgcc_s.so.1 -o p --linker own" f @ fn @ str_cat build
    end
    "p" exe-out "48\ncaught negative\n-1\ncaught big\n-1\n" assert-str=
    "readelf -lW p | grep -q GNU_EH_FRAME" sh-ok
end

#cxx-shared [*, linker | len] -> [*]
# The library of the C++ code linked by the linker, called from C.
word cxx-shared
    with l ln in
        "lib.sl --no-cache --force --artifact shared --c-abi libcx.a -L . -l stdc++ -l libgcc_s.so.1 -o lib.so --linker " l @ ln @ str_cat build
    end
    "cc m.c -o m ./lib.so" sh-ok
    "m" exe-out "caught negative\n" assert-str=
end

# (.eh_frame_hdr, its sorted table and PT_GNU_EH_FRAME: without them an
# exception ended the program; ld wrote none in a shared library)
test "C++ exceptions caught in linked code"
    need-tools
    "g++" have? not if "g++ is needed" skip-test end
    "cx.cc" cxx-source write-scratch 2drop
    "g++ -O2 -fPIC -DCXNAME=cx_one -c cx.cc -o cx1.o && g++ -O2 -fPIC -DCXNAME=cx_two -DCXDEEP -c cx.cc -o cx2.o && rm -f libcx.a && ar rcs libcx.a cx1.o cx2.o && ln -sf \"$(g++ -print-file-name=libstdc++.so)\" libstdc++.so" sh-ok
    "p.sl" "import stdlib.sl\nextern long cx_one(long x)\nextern long cx_two(long x)\nword main 1 cx_one puti cr -5 cx_one puti cr 99 cx_two puti cr 0 end\n" write-scratch 2drop
    "" cxx-exe " --pie" cxx-exe " --libc" cxx-exe " --libc --pie" cxx-exe
    " --libc --strip" cxx-exe " --libc --small" cxx-exe
    "lib.sl" "import stdlib.sl\nextern long cx_one(long x)\nword one  # (x -- r)\n    cx_one\nend\n" write-scratch 2drop
    "m.c" "#include \"lib.h\"\nint main(void) { return l2_one(1, -7L) == -1 ? 0 : 1; }\n" write-scratch 2drop
    "own" cxx-shared "ld" cxx-shared
    # (an object without unwinding information: no table)
    "p.sl" "import stdlib.sl\nword main 0 end\n" write-scratch 2drop
    "p.sl --no-cache --force -o p --linker own" build
    "! readelf -lW p | grep -q GNU_EH_FRAME" sh-ok
end

# (.init_array.N and .fini_array.N: they were in the inputs' order)
test "constructors and destructors run by priority, by the own linker and by ld"
    need-tools
    "c1.c" "#include <stdio.h>
#define C(p) __attribute__((constructor(p))) static void c##p(void) { puts(\"c\" #p); }
#define D(p) __attribute__((destructor(p))) static void d##p(void) { puts(\"d\" #p); }
__attribute__((constructor)) static void c(void) { puts(\"c\"); }
__attribute__((destructor)) static void d(void) { puts(\"d\"); fflush(stdout); }
C(300) C(101) D(101) D(300)
long one(void) { return 1; }
" write-scratch 2drop
    "c2.c" "#include <stdio.h>
__attribute__((constructor(200))) static void c(void) { puts(\"c200\"); }
__attribute__((destructor(200))) static void d(void) { puts(\"d200\"); }
__attribute__((constructor)) static void e(void) { puts(\"e\"); }
long two(void) { return 2; }
" write-scratch 2drop
    "cc -O2 -fPIC -c c1.c && cc -O2 -fPIC -c c2.c" sh-ok
    "p.sl" "import stdlib.sl\nextern long one()\nextern long two()\nextern int puts(const char *s)\nword main one two + 3 == if \"main\" drop puts drop end 0 end\n" write-scratch 2drop
    "p.sl --no-cache --libc c1.o c2.o -o p --linker own" build
    "p" exe-out "c101\nc200\nc300\nc\ne\nmain\nd\nd300\nd200\nd101\n" assert-str=
    "p.sl --no-cache --force --libc c1.o c2.o -o p --linker ld" build
    "p" exe-out "c101\nc200\nc300\nc\ne\nmain\nd\nd300\nd200\nd101\n" assert-str=
end

#start-stop [*, linker | len] -> [*]
# The program, a PIE and a library of p.sl linked by the linker.
word start-stop
    with l ln in
        "p.sl --no-cache --force s1.o s2.o -o p --linker " l @ ln @ str_cat build
        "p" exe-out "963\n" assert-str=
        "p.sl --no-cache --force s1.o s2.o --pie -o p --linker " l @ ln @ str_cat build
        "p" exe-out "963\n" assert-str=
        "p.sl --no-cache --force s1.o s2.o --artifact shared --c-abi -o p.so --linker " l @ ln @ str_cat build
    end
    "cc m.c -o m ./p.so" sh-ok
    "m" exe-out "963\n" assert-str=
end

# (a section named as a C identifier: its start and end, all the objects'
# parts of it together; the names were undefined, and 0 when weak)
test "__start_NAME and __stop_NAME, by the own linker and by ld"
    need-tools
    "s.c" "#define REG(x) static const long __attribute__((section(\"regs\"), used)) v##x = x;
#ifdef TWO
REG(40) REG(50)
long two(void) { return 2; }
#else
REG(1) REG(2) REG(3)
static long w __attribute__((section(\"rwregs\"), used)) = 5;
extern const long __start_regs[], __stop_regs[];
extern long __start_rwregs[] __attribute__((weak)), __stop_rwregs[] __attribute__((weak)), __start_none[] __attribute__((weak));
long sum(void) { long s = 0; for (const long *p = __start_regs; p < __stop_regs; p++) s += *p; return s * 10 + (__stop_rwregs - __start_rwregs) + (__start_none != 0) * 5; }
#endif
" write-scratch 2drop
    "cc -O2 -fPIC -c s.c -o s1.o && cc -O2 -fPIC -DTWO -c s.c -o s2.o" sh-ok
    "p.sl" "import stdlib.sl\nextern long sum()\nextern long two()\nword get  # ( -- r)\n    sum two +\nend\nword main get puti cr 0 end\n" write-scratch 2drop
    "m.c" "#include <stdio.h>\n#include \"p.h\"\nint main(void) { printf(\"%ld\\n\", (long)l2_get(0)); return 0; }\n" write-scratch 2drop
    "own" start-stop "ld" start-stop
end

#exact-lib [*, linker | len] -> [*]
# libex.so.1 (which -lex does not find) named exactly, as :FILE and
# FILE, linked by the linker.
word exact-lib
    with l ln in
        "p.sl --no-cache --force -L . -l :libex.so.1 -Wl,-rpath,. -o p --linker " l @ ln @ str_cat build
        "p" exe-out "7\n" assert-str=
        "p.sl --no-cache --force -L. -l:libex.so.1 -Wl,-rpath,. -o p --linker " l @ ln @ str_cat build
        "p" exe-out "7\n" assert-str=
        "p.sl --no-cache --force -L . -l libex.so.1 -Wl,-rpath,. -o p --linker " l @ ln @ str_cat build
        "p" exe-out "7\n" assert-str=
        "p.sl --no-cache --force -L . -l :arch.o -o p --linker " l @ ln @ str_cat build
        "p" exe-out "7\n" assert-str=
        "p.sl --no-cache --force -L . -l :nosuch.so.1|:libex.so.1 -Wl,-rpath,. -o p --linker " l @ ln @ str_cat build
        "p" exe-out "7\n" assert-str=
    end
end

# (-l :FILE was passed on as -l::FILE)
test "-l :FILE, the exact file name, by the own linker, ld and cc"
    need-tools
    "ex.c" "long ex_get(void) { return 7; }\n" write-scratch 2drop
    "cc -O2 -shared -fPIC -Wl,-soname,libex.so.1 ex.c -o libex.so.1 && cc -O2 -c ex.c -o arch.o" sh-ok
    "p.sl" "import stdlib.sl\nextern long ex_get()\nword main ex_get puti cr 0 end\n" write-scratch 2drop
    "own" exact-lib "ld" exact-lib "cc" exact-lib
end

# (cc has directories and libraries of its own: gcc's, with libstdc++.so
# and libgcc)
test "--libc: what only cc finds is left to it"
    need-tools
    "g++" have? not if "g++ is needed" skip-test end
    "cx.cc" cxx-source write-scratch 2drop
    "g++ -O2 -DCXNAME=cx_one -DCXDEEP -c cx.cc -o cx.o" sh-ok
    "p.sl" "import stdlib.sl\nextern long cx_one(long x)\nword main -5 cx_one puti cr 0 end\n" write-scratch 2drop
    "p.sl --no-cache --libc cx.o -l stdc++ -o p" build
    "p" exe-out "caught negative\n-1\n" assert-str=
    "p.sl --no-cache --force --libc cx.o -l nosuchlib -o p --linker own" comp-cmd no-env run
    rc 1 assert=
    err "[error] linker own: cannot find -lnosuchlib" assert-contains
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
