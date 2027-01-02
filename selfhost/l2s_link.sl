# Of l2s.sl, the compiler: what a program is linked with, the assembly's file written, and
# the own assembler's step of a build.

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

# The input's name without its directory and suffix ("a" when it
# has none).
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

# The own assembler's step of a build: 0 nasm assembles, 1 the object is at
# obj-path (the output for --artifact obj), 2 the executable is built.
[* | obj-path:ptr] -> [* | k:int]
word oa-step
    oa-backend
    let op bk in
        bk 1 == if 0 ret end
        0 0 1
        let ra rn try in
            opt-debug @ and-if asm-dwarf? not end if "--debug" rn! ra! 0 try! end
            try art-kind @ 0 == and oa-user-libs? not and opt-pie @ not and opt-libc @ not and if
                code on @ out-path @ opt-strip @ oa-build-exe if oa-times-line oa-done 2 ret end
                oa-why @ dup strlen "extern" oa-find not if
                    oa-why @ ra! oa-why @ strlen rn! 0 try!
                end
            end
            try if
                oa-free
                code on @ op oa-build-obj if
                    # (the assembly newer than it: nasm, asked for later,
                    # makes its own)
                    -100 ".asm" temp-path 0 0 syscall.utimensat drop
                    oa-times-line oa-done 1 ret
                end
                oa-why @ ra! oa-why @ strlen rn!
            end
            oa-done
            # (no nasm to fall back on: why the own assembler cannot build
            # it, not only that nasm is missing)
            "nasm" tool-on-path? not if
                ra rn own-asm-said
                ct-tb-n @
                let s in
                    "[error] backend native: " tb-append ra rn tb-append
                    "; nasm, which would build it instead, is not on PATH\n" tb-append
                    2 ct-tb s + ct-tb-n @ s - write-all
                    1 exit
                end
            end
            # (said when a backend was asked for; the default goes to nasm
            # quietly)
            bk 4 == if 0 ret end
            ct-tb-n @
            let s in
                "backend native: " tb-append ra rn tb-append "; using nasm" tb-append
                ct-tb s + ct-tb-n @ s - 0 0 info-line
                ct-tb-n s !
            end
            0
        end
    end
end

# Arguments for the linker (-l, -L, files) on the command line.
[*] -> [* | bool]
word oa-user-libs?
    ct-tb-n @
    let s in
        tb-link-args
        ct-tb-n @ s >
        ct-tb-n s !
    end
end
