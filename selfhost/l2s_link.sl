# Of l2s.sl, the compiler, which imports this file in its place: what a program is linked
# with, and the assembly written.

# A file the linker takes (.o, .a, or a .so).
[*, addr:ptr | n:int] -> [* | bool]
word link-file?
    let a n in
        n 2 > if
            a n + 2 - 2 ".o" s= a n + 2 - 2 ".a" s= or if
                1 ret
            end
        end
        a n ".so" has-text?
    end
end

# In single quotes for sh.
[*, addr:ptr | n:int] -> [*]
word tb-quote
    let a n in
        "'" tb-append
        n for
            a n + r@ - u8@
            dup '\'' == if
                drop "'\\''" tb-append
            else
                tb-byte
            end
        end
        "'" tb-append
    end
end

# In single quotes for sh, a space before it.
[*, addr:ptr | n:int] -> [*]
word tb-quoted " " tb-append tb-quote end

# The file is in the directory.
[*, dir:ptr, dn:int, file:ptr | fn:int] -> [* | bool]
word lib-there?
    pool-free @
    let d dn f fn start in
        d dn pool-append "/" pool-append f fn pool-append 0 pool-byte
        start file-there?
        pool-free start !
    end
end

# -l's file (libNAME.so for a plain name) is in an -L directory or one of
# the system's library directories.
[*, addr:ptr | n:int] -> [* | bool]
word lib-installed?
    let a n in
        a n "/" has-text? if
            pool-free @ a n c-string drop file-there? swap pool-free swap ! ret
        end
        a n ".so" has-text? a n ".a" has-text? or not
        # (:FILE: the file itself)
        a u8@ ':' == if drop 0 1 a+! -1 n+! end
        pool-free @
        let plain start in
            plain if "lib" pool-append a n pool-append ".so" pool-append else a n pool-append end
            start pool-free @ start -
            let f fn in
                0 1
                let hit i in
                    while i argc < hit 0 == and do
                        argv i 8 * + @ dup strlen
                        let b bn in
                            b bn "-L" s= i 1 + argc < and if
                                argv i 1 + 8 * + @ dup strlen f fn lib-there? hit!
                            elif b bn "-L" starts_with? bn 2 > and if
                                b 2 + bn 2 - f fn lib-there? hit!
                            end
                        end
                        1 i+!
                    end
                    hit 0 == if "/lib64" f fn lib-there? hit! end
                    hit 0 == if "/usr/lib64" f fn lib-there? hit! end
                    hit 0 == if "/lib" f fn lib-there? hit! end
                    hit 0 == if "/usr/lib" f fn lib-there? hit! end
                    hit 0 == if "/usr/local/lib" f fn lib-there? hit! end
                    hit 0 == if "/lib/x86_64-linux-gnu" f fn lib-there? hit! end
                    hit 0 == if "/usr/lib/x86_64-linux-gnu" f fn lib-there? hit! end
                    pool-free start !
                    hit
                end
            end
        end
    end
end

# -l with alternatives, NAME|NAME2|... (a library whose file name differs
# by version, as OpenSSL's libssl.so.3 and libssl.so.4): the first one
# installed, else the first.
[*, addr:ptr | n:int] -> [*, addr:ptr | n:int]
word lib-choose
    let a n in
        a n '|' oa-chr dup 0 < if drop a n ret end
        a swap a n
        let fa fk p m in
            begin
                p m '|' oa-chr dup 0 < if drop m end
                let k in
                    p k lib-installed? if p k ret end
                    k m >= if fa fk ret end
                    k 1 + p+! m k - 1 - m!
                end
            again
        end
    end
end

# -l's argument, as ld gets it (alternatives: the first installed; :FILE, as
# FILE with .so or .a in it: the file of that name).
[*, addr:ptr | n:int] -> [*]
word tb-lib
    lib-choose
    let a n in
        # (:FILE, the exact file name, as ld's)
        a u8@ ':' == if
            " -l:" tb-append a 1 + n 1 - tb-quote ret
        end
        a n "/" has-text? if
            a n tb-quoted ret
        end
        a n ".so" has-text? a n ".a" has-text? or if
            " -l:" tb-append a n tb-quote ret
        end
        " -l" tb-append a n tb-quote
    end
end

# The arguments for the linker (-l, -L, -Wl, and the files it takes).
[*] -> [*]
word tb-link-args
    tb-prag-links
    1 0
    let i skip in
        while i run-from @ if run-from @ 1 - else argc end < do
            argv i 8 * + @ dup strlen
            let a n in
                skip if
                    0 skip!
                elif a n "-l" s= if
                    1 i+!
                    i argc < if
                        argv i 8 * + @ dup strlen tb-lib
                    end
                elif a n "-L" s= if
                    1 i+!
                    i argc < if
                        " -L" tb-append argv i 8 * + @ dup strlen tb-quote
                    end
                elif a n "-l" starts_with? if
                    a 2 + n 2 - tb-lib
                elif a n "-L" starts_with? if
                    a n tb-quoted
                elif a n "-Wl," starts_with? if
                    a n lk-tb-wl
                elif a n "-I" s= a n "-D" s= or a n "-o" s= or a n "--artifact" s= or if
                    1 skip!
                elif a u8@ '-' != a n link-file? and if
                    a n tb-quoted
                end
            end
            1 i+!
        end
    end
end

# The input's name without its directory and suffix ("a" for
# stdin).
[*] -> [*, addr:ptr | n:int]
word input-stem
    in-path @ 0 == if
        "a" ret
    end
    in-path @ dup strlen
    let a n in
        n 0
        let e b in
            n
            let j in
                while j 0 > do
                    a j 1 - + u8@ '/' == if
                        j b! 0 j!
                    else
                        -1 j+!
                    end
                end
            end
            n
            let j in
                while j b 1 + > do
                    a j 1 - + u8@ '.' == if
                        j 1 - e! b j!
                    else
                        -1 j+!
                    end
                end
            end
            a b + e b -
        end
    end
end

# out-path set to the output's default when -o is not given.
[*] -> [*]
word default-output
    out-path @ if
        ret
    end
    pool-free @
    opt-asm @ if
        input-stem pool-str ".asm" pool-str
    elif art-kind @ 1 == if
        "lib" pool-str input-stem pool-str ".so" pool-str
    elif art-kind @ 2 == if
        "lib" pool-str input-stem pool-str ".a" pool-str
    elif art-kind @ 3 == if
        input-stem pool-str ".o" pool-str
    else
        "a.out" pool-str
    end
    0 pool-byte
    out-path swap !
end

# The assembly written to the file (a C string).
[* | path:ptr] -> [*]
word write-code
    0x241 420 syscall.open
    dup 0 < if
        "cannot write the output" l2s-die
    end
    dup code on @ write-all
    syscall.close drop
end

# The program calls C functions (then libc is linked).
[*] -> [* | bool]
word uses-c?
    code on @ "\nextern " has-text?
end

# The program uses l2s's library (stdlib/eval.sl's words).
[*] -> [* | bool]
word uses-eval?
    code on @ "\nextern l2s_" has-text?
end

# The library's file (--live: the one that takes definitions too; for
# l2build.sl's words: the shared one, which has the command line).
[*] -> [*, addr:ptr | n:int]
word eval-lib-file
    opt-live @ if "build/libl2s-live.a"
    elif code on @ "\nextern l2s_build" has-text? if "build/libl2s.so"
    else "build/libl2s.a" end
end

# l2s's library for the link, quoted: L2S_LIB's path, else build/libl2s.a
# under the root l2s reads its stdlib from (tools/scripts/build_libl2s.sh makes it).
[*] -> [*]
word tb-eval-lib
    # (L2S_LIB's has no words for --live)
    opt-live @ if 0 else "L2S_LIB" oa-getenv end
    dup and-if dup u8@ 0 != end if
        dup strlen tb-quoted ret
    end
    drop
    " '" tb-append 0 incs entry as Text text-of tb-append eval-lib-file tb-append "'" tb-append
end

# The assembly also written to <temp-dir>/<stem>.asm (the directory
# made as needed), for every build; changed: its text is new.
[*] -> [* | changed:int]
word write-temp-asm
    opt-tmp @ dup 0 == if drop "build" c-string drop end
    dup strlen
    pool-free @
    let ta tn start in
        # (each directory of the path made)
        tn for
            ta tn r@ - + u8@ '/' == tn r@ - 0 > and if
                ta tn r@ - pool-append 0 pool-byte
                start 0x1ed syscall.mkdir drop
                pool-free start !
            end
        end
        ta 0x1ed syscall.mkdir drop
        # (<stem>.lock there held to the end: builds of sources of one name in
        # one directory wait for each other, not write over each other's
        # files)
        stem-lock @ 0 == if
            ta tn pool-append "/" pool-str input-stem pool-str ".lock" pool-str 0 pool-byte
            start 0x80042 420 syscall.open
            dup 0 >= if
                dup 2 syscall.flock 0 == if stem-lock 1 ! drop else syscall.close drop end
            else
                drop
            end
            pool-free start !
        end
        ta tn pool-append "/" pool-str input-stem pool-str ".asm" pool-str 0 pool-byte
        # (rewritten only when its text changes, unless --force)
        opt-force @ not if start code on @ bc-same? if 0 ret end end
        start 0x241 420 syscall.open
        dup 0 >= if
            dup code on @ write-all
            syscall.close drop
        else
            drop
        end
        1
    end
end

# "[info] " a n a2 n2 on a line of stdout.
[*, a:ptr, n:int, a2:ptr | n2:int] -> [*]
word info-line
    # (--build's output is the script's own)
    opt-build @ if 2drop 2drop ret end
    ct-tb-n @
    let a n a2 n2 s in
        "[info] " tb-append a n tb-append a2 n2 tb-append '\n' tb-byte
        1 ct-tb s + ct-tb-n @ s - write-all
        ct-tb-n s !
    end
end
