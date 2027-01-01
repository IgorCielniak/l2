# Of l2s.sl, the compiler, which imports this file in its place: the build cache,
# modules, nasm in parts, --build, --time-report.

import ../tools/shared/cache.sl only cache_use cache_clean_sometimes

# ---- The build cache and the incremental build -----------------------------
# The whole assembly of a compile is kept in <temp>/.l2cache/l2s
# ($L2_CACHE_DIR/l2s when that is set), found by the source and the
# options: it is used again while the options (and l2s itself) are the
# same, every file the compile read is unchanged (its identity, else its
# content), every import candidate it did not find still does not
# exist and every variable of the environment its compile-time code asked
# getenv for is as it was.  What the compile told (warnings) is told again.  Not for a
# compile whose compile-time code had effects, nor for the modes whose by-products a cached assembly
# cannot give.  The .asm in the temp directory is rewritten only when its
# text changes, nasm runs only when it did (or the object is older), and
# the linker only when its inputs changed.

# FNV-1a over the bytes from h and from h2 (63 bits each), in one loop:
# the two chains of multiplies run side by side.
[*, addr:ptr:rsi, n:int:rcx, h:int:r8 | h2:a:r9] -> [*, h:int:r8 | h2:a:r9]
:asm bc-fnv2 {
    mov rdx, 1099511628211
    test rcx, rcx
    jle .done
.loop:
    movzx eax, byte [rsi]
    xor r8, rax
    imul r8, rdx
    xor r9, rax
    imul r9, rdx
    inc rsi
    dec rcx
    jnz .loop
.done:
    mov rax, 0x7fffffffffffffff
    and r8, rax
    and r9, rax
}
;

# Compile-time code looks a key of a map up: an event's times are an input
# (the compile is not cached).
[*, key:ptr | n:int] -> [*]
word bc-time-key
    2dup "timestamp_ns" s= rot rot "duration_ns" s= or if bc-fx 1 ! end
end

# It takes all of a map's values.
[* | m:CtMap] -> [*]
word bc-map-times
    let m:CtMap in
        bc-on @ 0 == if ret end
        m.keys@ CtList.count@ for i in
            m.keys@ i list-at val@
            let k v in k 1 == if v str-text bc-time-key end end
        end
    end
end

# The bytes' hash, in hex.
[*, addr:ptr | n:int] -> [*]
word tb-hash
    let a n in
        a n 0x4bf29ce484222325 0x1234567890abcdef n + bc-fnv2
        swap tb-hex 'x' tb-byte tb-hex
    end
end

# The text from start on, as a C string of the pool (the text taken back).
[* | start:int] -> [* | path:ptr]
word tb-cstr
    let s in
        pool-free @
        ct-tb s + ct-tb-n @ s - pool-append 0 pool-byte
        ct-tb-n s !
    end
end

# The file's identity (its times, size and inode; flag: it is there).
[* | path:ptr] -> [* | bool]
word tb-identity
    statbuf syscall.newstat 0 < if 0 ret end
    statbuf Stat.mtime@ tb-dec '.' tb-byte statbuf Stat.mtime_ns@ tb-dec ':' tb-byte
    statbuf Stat.size@ tb-dec ':' tb-byte
    statbuf Stat.ctime@ tb-dec '.' tb-byte statbuf Stat.ctime_ns@ tb-dec ':' tb-byte
    statbuf Stat.ino@ tb-dec
    1
end

# The file's bytes, in a buffer of the heap (0 0: it cannot be read; the
# caller frees the buffer).
[* | path:ptr] -> [*, addr:ptr | n:int]
word bc-read
    0 0 syscall.open
    dup 0 < if drop 0 0 ret end
    dup statbuf syscall.fstat drop
    statbuf Stat.size@ dup 1 + halloc 0
    let fd size buf got in
        while got size < do
            fd buf got + size got - syscall.read
            dup 1 < if drop got size! else got+! end
        end
        fd syscall.close drop
        buf got
    end
end

# The file's content's hash (flag: it could be read, and is a file whose size
# is that of its content: not a directory, a device, or one the kernel makes
# as it is read).
[* | path:ptr] -> [* | bool]
word tb-file-hash
    let p in
        p statbuf syscall.newstat 0 < if 0 ret end
        statbuf Stat.mode@ 0xf000 band 0x8000 == not if 0 ret end
        statbuf Stat.size@ p bc-read
        let size b n in
            b 0 == if 0 ret end
            n size == n 0 == if p bc-more? not else 1 end and
            dup if b n tb-hash end
            b hfree
        end
    end
end

# A file of size 0 gives something all the same.
[* | path:ptr] -> [* | bool]
word bc-more?
    0 0 syscall.open
    dup 0 < if drop 0 ret end
    dup statbuf 1 syscall.read 0 >
    swap syscall.close drop
end

# The bytes written to the file.
[*, path:ptr, addr:ptr | n:int] -> [*]
word bc-write
    let p a n in
        p 0x241 420 syscall.open
        dup 0 < if drop ret end
        dup a n write-all
        syscall.close drop
    end
end

# The file holds exactly the bytes.
[*, path:ptr, addr:ptr | n:int] -> [* | bool]
word bc-same?
    let p a n in
        p statbuf syscall.newstat 0 < if 0 ret end
        statbuf Stat.size@ n != if 0 ret end
        p bc-read
        let b bn in
            b 0 == if 0 ret end
            bn n == and-if b a n memeq end
            b hfree
        end
    end
end

# File a's modification time is before b's (or either is not there).
[*, a:ptr | b:ptr] -> [* | bool]
word mtime-before?
    let a b in
        a statbuf syscall.newstat 0 < if 1 ret end
        statbuf Stat.mtime@ statbuf Stat.mtime_ns@
        b statbuf syscall.newstat 0 < if 2drop 1 ret end
        let as an in
            as statbuf Stat.mtime@ != if as statbuf Stat.mtime@ < ret end
            an statbuf Stat.mtime_ns@ <
        end
    end
end

[* | path:ptr] -> [* | bool]
word file-there? 0 syscall.access 0 == end

# What the compile read ('f' a file) or looked for and did not find
# ('a'), recorded (its absolute path, once) while the cache is used.
[*, kind:int, addr:ptr | n:int] -> [*]
word bc-note
    bc-on @ 0 == if drop 2drop ret end
    let k a n in
        n 0 == if ret end
        a u8@ '<' == if ret end
        ct-tb-n @
        let s in
            k tb-byte
            a u8@ '/' != if bc-cwd @ dup strlen tb-append '/' tb-byte end
            a n tb-append
            ct-tb s + ct-tb-n @ s -
            let t tn in
                t tn "\n" has-text? if
                    # (a name that is no line's: not cached)
                    bc-fx 1 !
                else
                    t tn bc-dep if t u8@ 'f' == if t 1 + tn 1 - else "" end bc-dep-id end
                end
            end
            ct-tb-n s !
        end
    end
end

global bc-ids           # for each of bc-deps a file's identity as it was read (else "")

# The identity of a file just read (none for the empty path) kept for
# bc-save.  One written a moment ago may be written again without a change of
# its times: its content's hash instead, after a "-".
[*, path:ptr | n:int] -> [*]
word bc-dep-id
    bc-ids @ 0 == if list-make bc-ids! end
    let a n in
        n 0 == if bc-ids @ 1 "" ct-str list-push ret end
        pool-free @ a n pool-append 0 pool-byte ct-tb-n @
        let p s in
            p tb-identity if
                now-ns statbuf Stat.ctime@ 1000000000 * statbuf Stat.ctime_ns@ + - 20000000 < if
                    ct-tb-n s ! '-' tb-byte p tb-file-hash not if ct-tb-n s ! end
                end
            end
            bc-ids @ 1 s tb-take list-push
            pool-free p !
        end
    end
end

# What the compile depends on, its kind first, recorded once.
[*, addr:ptr | n:int] -> [* | new:bool]
word bc-dep
    bc-deps @ 0 == if bc-deps list-make ! end
    0
    let t tn i in
        while i bc-deps @ CtList.count@ < do
            bc-deps @ i list-text t tn s= if 0 ret end
            1 i+!
        end
        bc-deps @ 1 t tn ct-str list-push
        1
    end
end

# A variable of the environment compile-time code asked for ('e'), recorded.
[*, addr:ptr | n:int] -> [*]
word bc-note-env
    let a n in
        bc-on @ 0 == if ret end
        # (a name that is no line's: not cached)
        a n "\n" has-text? if bc-fx 1 ! ret end
        ct-tb-n @
        let s in
            'e' tb-byte a n tb-append
            ct-tb s + ct-tb-n @ s - bc-dep if "" bc-dep-id end
            ct-tb-n s !
        end
    end
end

# The variable's value as the cache keeps it: its hash, - when it is not set.
[*, addr:ptr | n:int] -> [*]
word tb-env oa-getenv dup if dup strlen tb-hash else drop '-' tb-byte end end

# bc-note of a C string.
[*, kind:int | path:ptr] -> [*]
word bc-note-c dup strlen bc-note end

# The files of a make rule (cc -MF's): what the rule's target needs.
[* | path:ptr] -> [*]
word bc-note-deps
    bc-read
    let b n in
        b 0 == if ret end
        b 0 0
        let p first k in
            while p b n + < do
                while p b n + < and-if p u8@ 33 < end do 1 p+! end
                0 k!
                while p k + b n + < and-if p k + u8@ 32 > end do 1 k+! end
                k 0 > if
                    first 0 == if
                        1 first!
                    else
                        p k "\\" s= not if 'f' p k bc-note end
                    end
                end
                k p+!
            end
        end
        b hfree
    end
end

# After "mov ": rax or eax, a comma and a number (its value).
[*, addr:ptr | n:int] -> [*, value:int | bool]
word asm-mov-rax
    let a n in
        while n 0 > and-if a u8@ is? [32 | 9] end do 1 a+! -1 n+! end
        n 3 < if 0 0 ret end
        a 3 "rax" s= a 3 "eax" s= or not if 0 0 ret end
        3 a+! -3 n+!
        while n 0 > and-if a u8@ is? [32 | 9] end do 1 a+! -1 n+! end
        n 0 == if 0 0 ret end
        a u8@ ',' != if 0 0 ret end
        1 a+! -1 n+!
        while n 0 > and-if a u8@ is? [32 | 9] end do 1 a+! -1 n+! end
        n 0 == if 0 0 ret end
        a u8@ '0' < a u8@ '9' > or if 0 0 ret end
        0 10
        let v base in
            n 2 > if a 2 "0x" s= if 16 base! 2 a+! -2 n+! end end
            begin
                n 0 == if v 1 ret end
                a u8@
                let c in
                    c is? ['0'..'9'] if c '0' -
                    elif c is? ['a'..'f'] base 16 == and if c 'a' - 10 +
                    elif c is? ['A'..'F'] base 16 == and if c 'A' - 10 +
                    else -1 end
                    dup 0 < if
                        drop
                        c is_alnum? c '_' == or if 0 0 ret end
                        v 1 ret
                    end
                    v base * + v!
                end
                1 a+! -1 n+!
            again
        end
    end
end

# The line's first word is one of the list's.
[*, start:ptr, end:ptr, list-addr:ptr | list-n:int] -> [* | bool]
word asm-first?
    let s e l ln in
        0
        let k in
            while s k + e < and-if s k + u8@ dup 32 > swap ',' != and end do 1 k+! end
            k and-if s k l ln word-listed? end
        end
    end
end

# What an :asm body run at compile time reads or changes outside of what the
# cache knows: 1 it may (the compile is not cached), 0 nothing, 2 nothing but
# the file its mmap may map (the descriptor is a cell of the word's).
# A system call is one without effects outside the process and without an
# input (munmap, brk, mremap, exit, exit_group, mmap of no file) only when the
# lines before it, back to the last label, set rax to its number and nothing
# else touches rax after that.
[*, addr:ptr | n:int] -> [* | k:int]
word asm-volatile?
    # (nr: the number in rax, -1 not known; anon: r8 is -1)
    -1 0 0
    let a n nr anon k in
        a n +
        let end_ in
            while a end_ < do
                a end_ line-end
                let q in
                    a
                    let c in
                        while c q < and-if c u8@ ';' != end do 1 c+! end
                        a c trim-span
                    end
                    let s e in
                        # (a label: come to from elsewhere)
                        s
                        let c in
                            while c e < and-if c u8@ is_alnum? c u8@ '_' == or c u8@ '.' == or c u8@ '$' == or c u8@ '?' == or end do 1 c+! end
                            c e < c s > and and-if c u8@ ':' == end if
                                -1 nr! 0 anon!
                                c 1 + e trim-span e! s!
                            end
                        end
                        e s > if
                            s e "syscall " asm-first? if
                                nr is? [11 | 12 | 25 | 60 | 231] not if
                                    nr 9 == not if 1 ret end
                                    anon not if 2 k! end
                                end
                                -1 nr!
                            elif s e "sysenter int rdtsc rdtscp rdrand rdseed rdpmc rdpid cpuid xgetbv in out insb outsb db dw dd dq incbin times rep.syscall " asm-first? if
                                1 ret
                            elif s u8@ '%' == if
                                1 ret
                            else s e "mov " asm-first? if s 4 + e over - asm-mov-rax else 0 0 end if
                                nr!
                            else
                                drop
                                s e over - "r8" has-text? if s e over - "-1" has-text? s e "mov " asm-first? and anon! end
                                s e over - "rax" has-text? s e over - "eax" has-text? or s e over - "ax" has-text? or
                                s e over - "al" has-text? or s e over - "ah" has-text? or if -1 nr! end
                                s e "mul imul div idiv cqo cdq lodsb lodsd lodsq xlatb cmpxchg " asm-first? if -1 nr! end
                            end end
                        end
                    end
                    q 1 + a!
                end
            end
        end
        k
    end
end

global bc-mmap          # the standard library's mmap, run at compile time

# An :asm word about to be assembled for compile-time code: what it may read
# or change noted.
[* | entry:Entry] -> [*]
word bc-asm-note
    let e:Entry in
        bc-on @ 0 == e.asmtext@ 0 == or if ret end
        e.asmtext@ str-text asm-volatile?
        dup 2 == if
            # (mmap's own word: its descriptor is looked at each time it runs,
            # this one too)
            drop e "mmap" std-word? if bc-mmap e ! bc-mmap-note ret end
            1
        end
        if bc-fx 1 ! end
    end
end

# mmap about to run at compile time: one of a file is an input.
[*] -> [*]
word bc-mmap-note
    bc-on @ 0 == if ret end
    ct-sp @ ct-floor @ - Value.size / 2 >= if
        ct-sp @ 2 Value.size * - val@ -1 == swap 0 == and if ret end
    end
    bc-fx 1 !
end

# The call of fopen or open about to be made only reads: its mode is "r" or
# "rb", its flags 0.
[* | entry:Entry] -> [* | bool]
word bc-reads?
    Entry.body@
    let sig:ExternSig in sig.bare@ sig.variadic@ or if 0 else sig.count@ end end
    let argc in
        argc 2 < ct-sp @ ct-floor @ - Value.size / argc < or if 0 ret end
        ct-sp @ argc 1 - Value.size * - val@
        let k v in
            k 0 == v 0 == and if 1 ret end
            k 1 == if v str-text elif k 0 == v 4096 > and if v dup strlen else 0 ret end
            2dup "r" s= if 2drop 1 ret end
            "rb" s=
        end
    end
end

# A C function called at compile time: one without effects is
# not noted; any other has them (the compile not cached).
[* | entry:Entry] -> [*]
word bc-extern-note
    bc-on @ 0 == if drop ret end
    dup Entry.name@ over Entry.name_len@
    let e:Entry a n in
        # (C's pure functions, and those reading a file opened by one below,
        # an input already)
        a n "strlen strcmp strncmp strchr strrchr strstr memcmp memcpy memmove memset malloc calloc realloc free abs labs llabs atoi atol strtol strtod sqrt sin cos tan atan atan2 exp log log10 pow floor ceil fabs fmod round trunc toupper tolower isalpha isdigit isspace isalnum fclose fread fgets fgetc getc feof ferror fseek ftell rewind closedir readdir "
        word-listed? if ret end
        # (one opening a file to read it: the file an input, or its
        # absence; what the others tell of a file, its times, its rights or
        # a directory's names, is not kept)
        a n "fopen open " word-listed? and-if e bc-reads? end if
            e.body@
            let sig:ExternSig in sig.bare@ if 0 else sig.count@ end end
            let argc in
                argc 0 > ct-sp @ ct-floor @ - 16 / argc >= and if
                    ct-sp @ argc Value.size * - val@
                    let k v in
                        k 1 == if v str-text drop elif k 3 == if v TokenValue.text@ str-text drop else
                        k 0 == v 4096 > and if v else 0 end end
                    end
                    dup and-if dup u8@ 0 != end if
                        dup file-there? if 'f' else 'a' end swap bc-note-c ret
                    end
                    drop
                end
            end
        end
        bc-fx 1 !
    end
end

# The word is one of the list's (each followed by a space).
[*, addr:ptr, n:int, list-addr:ptr | list-n:int] -> [* | bool]
word word-listed?
    let a n l ln in
        0
        let i in
            while i ln < do
                0
                let k in
                    while l i + k + u8@ 32 != do 1 k+! end
                    l i + k a n s= if 1 ret end
                    k 1 + i+!
                end
            end
        end
        0
    end
end

# The cache's directory: $L2_CACHE_DIR/l2s, else <temp>/.l2cache/l2s.
[*] -> [*]
word tb-cache-dir
    "L2_CACHE_DIR" oa-getenv
    dup and-if dup u8@ 0 != end if
        dup strlen tb-append "/l2s" tb-append ret
    end
    drop
    opt-tmp @ dup 0 == if drop "build" c-string drop end
    dup strlen tb-append "/.l2cache/l2s" tb-append
end

# The directory and those it is in made.
[* | path:ptr] -> [*]
word bc-mkdirs
    dup strlen pool-free @
    let pa pn start in
        pn for
            pa pn r@ - + u8@ '/' == pn r@ - 0 > and if
                pa pn r@ - pool-append 0 pool-byte
                start 0x1ed syscall.mkdir drop
                pool-free start !
            end
        end
        pa 0x1ed syscall.mkdir drop
    end
end

# An option of the build only, not of the assembly: 1 alone, 2 with
# the next argument, 3 with the next when it is a number (0: another).
[*, addr:ptr | n:int] -> [* | k:int]
word bc-driver-option?
    let a n in
        a n "-o" s= a n "--temp-dir" s= or if 2 ret end
        # (-v's level, when it is a number, skipped as the next argument)
        a n "-v" s= a n "--verbose" s= or if 3 ret end
        a n "-v" starts_with? a n "--verbose=" starts_with? or if 1 ret end
        a n "--force" s= a n "--run" s= or a n "--build" s= or a n "--dbg" s= or a n "--no-cache" s= or if 1 ret end
        n 2 > if a 2 "-o" s= if 1 ret end end
        0
    end
end

# A variable of l2s's own, in the key.
[*, addr:ptr | n:int] -> [*]
word tb-key-env
    let a n in
        '\n' tb-byte a n tb-append '=' tb-byte
        a n env-value dup if dup strlen tb-append else drop end
    end
end

# What the assembly depends on besides the files: l2s itself, the
# working directory, the options and the environment's settings.
[*] -> [*]
word tb-cache-key
    "l2s=" tb-append l2s-exe tb-identity drop
    "\ncwd=" tb-append bc-cwd @ dup strlen tb-append
    "\nL2_CHECK_RSTACK=" tb-append "L2_CHECK_RSTACK" env-value dup if dup strlen tb-append else drop end
    "\nL2_OPT_DISABLE=" tb-append "L2_OPT_DISABLE" env-value dup if dup strlen tb-append else drop end
    "L2_IR_JT_MIN" tb-key-env "L2_IR_SKIP" tb-key-env "L2_IR_OFF" tb-key-env "L2_IR_REGS" tb-key-env
    "L2_IR_NO_REGISTER_CALLS" tb-key-env "L2_LOOP_WORDS" tb-key-env
    # (the install's directories imports are looked for in last, $L2_ROOT's
    # or l2s's own: the files there are what another root would hide)
    "\nroot=" tb-append
    nincs @ 2 min for
        nincs @ 2 min r@ - incs entry as Text text-of tb-append ':' tb-byte
    end
    # (--hot-words: the words its file lists, read before the compile)
    "\nhot=" tb-append
    hot-n @ for
        hot-ws @ as Text hot-n @ r@ - Text.[] text-of tb-append ',' tb-byte
    end
    1 0
    let i skip in
        while i run-from @ if run-from @ 1 - else argc end < do
            argv i 8 * + @ dup strlen
            let a n in
                skip if
                    0 skip!
                else
                    a n bc-driver-option?
                    dup 2 == if 1 skip! end
                    dup 3 == if i verbose-value? skip! end
                    0 == if "\narg=" tb-append a n tb-append end
                end
            end
            1 i+!
        end
    end
end

# The cache is used for this compile: a build of a file, not a run
# (--script, --ct-run-main, --leak-check), nor a compile whose by-products
# (events, previews, profiles, reports, a C header,
# --emit-model's file)
# a cached assembly cannot give.
[*] -> [* | bool]
word bc-wanted?
    bc-off @ pi-out @ or if 0 ret end
    in-path @ 0 == if 0 ret end
    opt-leak @ opt-ctmain @ or opt-script @ or evs-pa @ 0 != or opt-mprev @ or opt-prev @ or opt-prev-asked @ or
    mprof-to @ 0 != or opt-se @ or opt-cfg @ 0 != or ct-breaks @ 0 != or cd-on @ or
    opt-cabi @ or opt-ir @ or opt-irrep @ or opt-pgo @ 0 != or opt-irdump @ or ctp-on @ or opt-dfmt @ 2 == or opt-eff @ or pm-path @ 0 != or not
end

# Before the compile: the cached assembly when it is valid (then the
# build finishes from it, and l2s exits), else what the compile reads
# recorded.
[*] -> [*]
word bc-begin
    # (--watch's build reads its sources: it tells the files they embed)
    bc-wanted? watch-fd 0 < and not if ret end
    4096 halloc dup 4096 syscall.getcwd 0 < if drop ret end
    bc-cwd swap !
    ct-tb-n @
    let s in
        tb-cache-dir s tb-cstr bc-dir swap !
        # (the options' text, as its hash)
        tb-cache-key
        ct-tb s + ct-tb-n @ s -
        let ka kn in
            ct-tb-n @
            let s2 in
                ka kn tb-hash s2 tb-take bc-key swap !
            end
        end
        ct-tb-n s !
        # (an entry for each source and option set)
        in-path @ u8@ '/' != if bc-cwd @ dup strlen tb-append '/' tb-byte end
        in-path @ dup strlen tb-append '\n' tb-byte bc-key @ str-text tb-append
        ct-tb s + ct-tb-n @ s -
        let ka kn in
            ct-tb-n @
            let s2 in
                bc-dir @ dup strlen tb-append '/' tb-byte ka kn tb-hash ".manifest" tb-append
                s2 tb-cstr
            end
        end
        ct-tb-n s !
        bc-man swap !
    end
    bc-load if
        opt-verbose @ 1 >= if
            ct-tb-n @
            let s in
                 "[v1] cache hit for " tb-append in-path @ dup strlen tb-append '\n' tb-byte
                1 ct-tb s + ct-tb-n @ s - write-all
                ct-tb-n s !
            end
        end
        bc-finish
    end
    bc-on 1 !
    'f' in-path @ bc-note-c
end

# The manifest's entry valid (not with --force): its assembly read into
# the output.
[*] -> [* | bool]
word bc-load
    opt-force @ if 0 ret end
    bc-man @ bc-read
    0 0 0
    let b n aa an size in
        b 0 == if 0 ret end
        b 0 1
        let p ln first in
            while p b n + < do
                0 ln!
                while p ln + b n + < and-if p ln + u8@ '\n' != end do 1 ln+! end
                first if
                    p ln "l2s-build-cache 3" s=
                    0 first!
                else
                    p ln bc-line-ok?
                    dup 2 == if
                        # (asm HASH SIZE)
                        drop p 4 + aa!
                        while an 4 + ln < and-if aa an + u8@ ' ' != end do 1 an+! end
                        0 an 1 + while dup 4 + ln < do
                            aa over + u8@ '0' - rot 10 * + swap 1 +
                        end
                        drop size! 1
                    end
                end
                0 == if b hfree 0 ret end
                ln 1 + p+!
            end
        end
        an 0 == if b hfree 0 ret end
        ct-tb-n @
        let s in
            bc-dir @ dup strlen tb-append '/' tb-byte aa an tb-append ".asm" tb-append
            s tb-cstr
        end
        let ap in
            ap 0 0 syscall.open
            dup 0 < if drop b hfree 0 ret end
            # (one that was not written to its end, as on a full disk: compiled
            # again)
            dup statbuf syscall.fstat drop
            statbuf Stat.size@ size != if syscall.close drop b hfree 0 ret end
            b n bc-pragmas
            b n bc-tell
            b hfree
            0
            let fd got in
                while got size < do
                    fd code got + size got - syscall.read
                    dup 1 < if drop got size! else got+! end
                end
                fd syscall.close drop
                obuf code ! on got !
            end
            # (used now: the least recently used entries go first)
            -100 ap 0 0 syscall.utimensat drop
            -100 bc-man @ 0 0 syscall.utimensat drop
        end
        1
    end
end

# What the compile told, a line of the manifest each: "told TEXT", and "tole TEXT"
# for one without a newline at its end.
[*] -> [*]
word tb-told
    told @ told-n @
    let a n in
        while n 0 > do
            a n '\n' index_of_byte dup 0 < if drop "tole " n else "told " rot end
            let k in
                tb-append a k tb-append '\n' tb-byte
                k 1 + a+! n k 1 + - n!
            end
        end
    end
end

# A valid manifest's told lines told.
[*, addr:ptr | n:int] -> [*]
word bc-tell
    ct-tb-n @
    let b n s in
        while n 0 > do
            b n '\n' index_of_byte dup 0 < if drop n end
            let k in
                k 5 >= if
                    b 4 "told" s= if b 5 + k 5 - tb-append '\n' tb-byte
                    elif b 4 "tole" s= if b 5 + k 5 - tb-append end
                end
                k 1 + b+! n k 1 + - n!
            end
        end
        ct-tb s + ct-tb-n @ s - told-out
        ct-tb-n s !
    end
end

# A valid manifest's flags pragmas' words for the linker and output (a hit
# does not read the source; a stale entry's are not taken: the compile's
# own pragmas give them).
[*, addr:ptr | n:int] -> [*]
word bc-pragmas
    let b n in
        b
        let p in
            while p b n + < do
                0
                let ln in
                    while p ln + b n + < and-if p ln + u8@ '\n' != end do 1 ln+! end
                    ln 8 > and-if p 7 "pragma " s= end if
                        p 7 + u8@ p 8 + ln 8 -
                        let k pa pn in
                            k 'o' == if pa pn prag-out else k pa pn prag-link end
                        end
                    end
                    ln 1 + p+!
                end
            end
        end
    end
end

# A line of a manifest holds: 1, 2 the assembly's line, 0 not.
[*, addr:ptr | n:int] -> [* | k:int]
word bc-line-ok?
    let a n in
        n 4 > and-if a 4 "key " s= end if
            a 4 + n 4 - bc-key @ str-text s= ret
        end
        n 4 > and-if a 4 "asm " s= end if 2 ret end
        # (a flags pragma's word for the linker, or its output: taken by
        # bc-pragmas once the whole entry holds)
        n 8 > and-if a 7 "pragma " s= end if 1 ret end
        n 7 > and-if a 7 "absent " s= end if
            ct-tb-n @
            let s in
                a 7 + n 7 - tb-append s tb-cstr
            end
            file-there? not ret
        end
        # (env HASH NAME)
        n 4 > and-if a 4 "env " s= end if
            a 4 + n 4 - 0
            let p m k in
                while k m < and-if p k + u8@ 32 != end do 1 k+! end
                k m >= if 0 ret end
                ct-tb-n @
                let s in
                    p k + 1 + m k - 1 - tb-env
                    ct-tb s + ct-tb-n @ s - p k s=
                    ct-tb-n s !
                end
            end
            ret
        end
        n 5 > and-if a 5 "file " s= end if
            # (file IDENTITY HASH PATH)
            a 5 + n 5 -
            let p m in
                0
                let k in
                    while k m < and-if p k + u8@ 32 != end do 1 k+! end
                    k m >= if 0 ret end
                    p k + 1 + m k - 1 -
                    0
                    let h hm j in
                        while j hm < and-if h j + u8@ 32 != end do 1 j+! end
                        j hm >= if 0 ret end
                        ct-tb-n @
                        let s in
                            h j + 1 + hm j - 1 - tb-append s tb-cstr
                            let path in
                                ct-tb-n @
                                let s2 in
                                    path tb-identity not if ct-tb-n s2 ! 0 ret end
                                    ct-tb s2 + ct-tb-n @ s2 - p k s=
                                    ct-tb-n s2 !
                                    if 1 ret end
                                    path tb-file-hash not if ct-tb-n s2 ! 0 ret end
                                    ct-tb s2 + ct-tb-n @ s2 - h j s=
                                    ct-tb-n s2 !
                                end
                            end
                        end
                    end
                end
            end
            ret
        end
        n 5 >= and-if a 5 "told " s= a 5 "tole " s= or end if 1 ret end
        # (for the images of the source's start, see pi-choose)
        n 6 > and-if a 6 "start " s= end if 1 ret end
        n 0 == if 1 ret end
        0
    end
end

# IDENTITY HASH of a file the compile read (flag: it is still as it was then,
# id: see bc-dep-id).  A file whose content's hash is the id: - for the
# identity, so that its content is always compared.
[*, path:ptr, id:ptr | n:int] -> [* | bool]
word tb-same-file
    let p a n in
        n 0 == if 0 ret end
        ct-tb-n @
        let s in
            a u8@ '-' == if
                '-' tb-byte ' ' tb-byte
                p tb-file-hash not if 0 ret end
                ct-tb s + 2 + ct-tb-n @ s - 2 - a 1 + n 1 - s= ret
            end
            p tb-identity not if 0 ret end
            ct-tb s + ct-tb-n @ s - a n s= not if 0 ret end
            ' ' tb-byte
            p tb-file-hash
        end
    end
end

# What the compile read so far, a line each (see bc-line-ok?), but for the first
# from; 0: a file of it is not as it was read.
[* | from:int] -> [* | bool]
word tb-dep-lines
    bc-deps @ 0 == if drop 1 ret end
    let i in
        while i bc-deps @ CtList.count@ < do
            bc-deps @ i list-text
            let a n in
                a u8@ 'a' == if
                    "absent " tb-append a 1 + n 1 - tb-append '\n' tb-byte
                elif a u8@ 'e' == if
                    "env " tb-append a 1 + n 1 - tb-env ' ' tb-byte a 1 + n 1 - tb-append '\n' tb-byte
                else
                    pool-free @ a 1 + n 1 - pool-append 0 pool-byte
                    let path in
                        "file " tb-append
                        path bc-ids @ i list-text tb-same-file not if 0 ret end
                        ' ' tb-byte a 1 + n 1 - tb-append '\n' tb-byte
                    end
                end
            end
            1 i+!
        end
    end
    1
end

# After a compile the cache takes (its compile-time code had no
# effects): its assembly, what it told and what it read kept.
[*] -> [*]
word bc-save
    bc-on @ 0 == if ret end
    # (nor one whose program.built handlers a cached build would not run)
    "program.built" ev-wanted? if ret end
    # (nor what a plugin asked for that bc-wanted? refuses as an option)
    opt-cfg @ if ret end
    bc-fx @ bc-notes @ or dg-warns @ or dg-errs @ or dg-n @ 0 > or ecap-n @ 0 > or if ret end
    bc-dir @ bc-mkdirs
    # (a folder that cannot be made: nothing is kept)
    bc-dir @ 0 syscall.access 0 < if ret end
    ct-tb-n @
    let s in
        "l2s-build-cache 3\nkey " tb-append bc-key @ str-text tb-append
        "\nasm " tb-append
        ct-tb-n @
        let ah in
            code on @ tb-hash
            # (the assembly, under its hash)
            ct-tb-n @
            let s2 in
                bc-dir @ dup strlen tb-append '/' tb-byte ct-tb ah + s2 ah - tb-append ".asm" tb-append
                ct-tb s2 + ct-tb-n @ s2 - pool-free @ rot rot pool-append 0 pool-byte
                ct-tb-n s2 !
                let ap in
                    ap code on @ bc-same? not if ap code on @ bc-write end
                end
            end
        end
        ' ' tb-byte on @ tb-dec '\n' tb-byte
        # (the flags pragmas' words for the linker and output)
        prag-list @ if
            0
            let i in
                while i prag-list @ CtList.count@ < do
                    "pragma " tb-append prag-list @ i list-text tb-append '\n' tb-byte
                    1 i+!
                end
            end
        end
        tb-told
        tb-start-line
        0 tb-dep-lines not if ct-tb-n s ! ret end
        ct-tb s + ct-tb-n @ s -
        let ma mn in
            bc-man @ ma mn bc-same? not if bc-man @ ma mn bc-write end
        end
        ct-tb-n s !
    end
    bc-prune
end

# A file of the cache.
struct BcFile
    field path ptr
    field mtime int
end

# How many MB the cache may hold: $L2_CACHE_MAX_MB, else 512 (0: any).
[*] -> [* | n:int]
word bc-max-mb
    512
    "L2_CACHE_MAX_MB" oa-getenv
    dup and-if dup u8@ 0 != end if
        nip 0 swap
        while dup u8@ is? ['0'..'9'] do
            dup u8@ '0' - rot 10 * + swap 1 +
        end
        drop
    else
        drop
    end
end

# L2_CACHE_MAX_MB (512 when not set; 0: no limit): when the cache holds
# more, its least recently used files go until it holds 80% of it.
[*] -> [*]
word bc-prune
    bc-max-mb
    dup 0 <= if drop ret end
    1024 * 1024 *
    bc-dir @ dir-names 0 0
    let limit l total n in
        l CtList.count@ 1 max BcFile.size * halloc
        let t:BcFile in
            0
            let i in
                while i l CtList.count@ < do
                    l i list-text bc-dir @ rot rot path-in
                    let p in
                        p statbuf syscall.newlstat 0 == if
                            statbuf Stat.mode@ 0xf000 band 0x8000 == if
                                t n BcFile.[]
                                let f:BcFile in
                                    p f.path!
                                    statbuf Stat.mtime@ 1000000000 * statbuf Stat.mtime_ns@ + f.mtime!
                                end
                                statbuf Stat.size@ total+!
                                1 n+!
                            end
                        end
                    end
                    1 i+!
                end
            end
            total limit > if
                # (the oldest first)
                1
                let i in
                    while i n < do
                        i
                        let j in
                            while j 0 > and-if t j BcFile.[] BcFile.mtime@ t j 1 - BcFile.[] BcFile.mtime@ < end do
                                t j BcFile.[] t j 1 - BcFile.[]
                                let x:BcFile y:BcFile in
                                    x.path@ x.mtime@ y.path@ y.mtime@
                                    x.mtime! x.path! y.mtime! y.path!
                                end
                                -1 j+!
                            end
                        end
                        1 i+!
                    end
                end
                0
                let i in
                    while i n < total limit 4 * 5 / > and do
                        t i BcFile.[] BcFile.path@
                        let p in
                            p statbuf syscall.newlstat 0 == if
                                statbuf Stat.size@
                                p syscall.unlink 0 == if total swap - total! else drop end
                            end
                        end
                        1 i+!
                    end
                end
            end
            t hfree
        end
    end
end

# A build from the cached assembly; l2s exits.
[*] -> [*]
word bc-finish
    opt-asm @ if opt-noart 0 ! end
    opt-noart @ if info-skipped 0 exit end
    write-output
    opt-run @ opt-dbg @ or art-kind @ 0 == and opt-asm @ not and if
        run-built
        opt-run @ not if drop 0 end
        exit
    end
    0 exit
end

# ---- Compiled modules (--artifact module) ----------------------------------
# A library's object whose runtime data is the program's (extern, as
# --extern-runtime has it) and whose only globals are the module's own
# words, exported as l2m_<module>_<label>; and NAME.l2i, the L2 source a
# program imports to call them (each a call into the object) and link it.

# The text's first token (the blanks before it skipped) and the rest.
[*, addr:ptr | n:int] -> [*, rest-addr:any, rest-n:any, tok-addr:ptr | tok-n:any]
word mod-tok
    let a n in
        while n 0 > and-if a u8@ 32 <= end do 1 a+! -1 n+! end
        0
        let k in
            while k n < and-if a k + u8@ 32 > end do 1 k+! end
            a k + n k - a k
        end
    end
end

# The name a line defines (word or :asm, after inline, preserve or
# priority N); 0 0 when none.
[*, addr:ptr | n:int] -> [*, name-addr:ptr | name-n:int]
word mod-def-name
    begin
        mod-tok
        let ra rn ta tn in
            tn 0 == if 0 0 ret end
            ta tn "inline" s= ta tn "preserve" s= or if
                ra rn
            elif ta tn "priority" s= if
                ra rn mod-tok 2drop
            elif ta tn "word" s= ta tn ":asm" s= or if
                ra rn mod-tok 2swap 2drop ret
            else
                0 0 ret
            end
        end
    again
end

# The words and :asm words the module's own file defines, each with the
# comment just before it when its first word is the name ("" else): a
# list of name, comment.
[*] -> [* | list:CtList]
word module-words
    list-make
    in-path @ file-read
    0 0 0
    let l b n p ca cn in
        b 0 == if l ret end
        while p n < do
            p
            let st in
                while p n < and-if b p + u8@ '\n' != end do 1 p+! end
                b st + p st - trim-blanks
                let la ln in
                    ln 0 == if
                        0 cn!
                    elif la u8@ '#' == if
                        la ca! ln cn!
                    else
                        la ln mod-def-name
                        let na nn in
                            nn 0 > if
                                l 1 na nn ct-str list-push
                                cn 1 > and-if ca 1 + cn 1 - mod-tok 2swap 2drop na nn s= end
                                if l 1 ca cn ct-str list-push else l 1 "" ct-str list-push end
                            end
                        end
                        0 cn!
                    end
                end
            end
            1 p+!
        end
        l
    end
end

# The word's label (put-name's) into the text buffer.
[*, addr:ptr | n:int] -> [*]
word tb-label
    "w_" tb-append
    let a n in
        n 0 == if "a" tb-append ret end
        a u8@ is? ['0'..'9'] if '_' tb-byte end
        n for
            a n + r@ - u8@
            let c in
                c is_alnum? c '_' == or if
                    c tb-byte
                else
                    '_' tb-byte c 4 shr hex_char tb-byte c 15 band hex_char tb-byte
                end
            end
        end
    end
end

# The module's name in its labels: the source's stem, a byte other than
# a letter, digit or _ as _.
[*] -> [*]
word tb-mod-tag
    input-stem
    let a n in
        n for
            a n + r@ - u8@
            dup is_alnum? over '_' == or not if drop '_' end
            tb-byte
        end
    end
end

# Bytes after the module's assembly being made.
[*, addr:ptr | n:int] -> [*]
word mb-add
    let a n in
        mb-buf @ mb-n @ + a n memmove
        mb-n mb-n @ n + !
    end
end

# A word of the module, as its object has it (mod-tab).
struct ModWord
    field label ptr
    field len int
    field code int          # it has code
end

# The i-th word's.
[* | i:int] -> [* | w:ModWord]
inline word mod-word mod-tab @ as ModWord swap ModWord.[] end

# The module word (its index, from 0) whose label the line defines first;
# -1 for none.
[*, addr:ptr | n:int] -> [* | j:any]
word mod-label-at
    let a n in
        n 2 < if -1 ret end
        a n + 1 - u8@ ':' != if -1 ret end
        a u8@ is? [32 | 9 | '.' | ';'] if -1 ret end
        0
        let j in
            while j mod-k @ < do
                j mod-word
                let t:ModWord in
                    t.label@ t.len@ a n 1 - s= if j ret end
                end
                1 j+!
            end
        end
        -1
    end
end

# The output's assembly made a module's: its globals the module's words'
# (those with code, once each), under l2m_<module>_<label> too.
[*] -> [*]
word module-asm
    module-words
    let l in
        mod-list l !
        mod-k l CtList.count@ 2 / !
        mod-tab mod-k @ 1 max ModWord.size * halloc !
        0
        let i in
            while i mod-k @ < do
                i mod-word
                let t:ModWord in
                    ct-tb-n @
                    let s in
                        l i 2 * list-text tb-label
                        s tb-take str-text
                        let la ln in
                            la t.label! ln t.len!
                        end
                    end
                    0 t.code!
                end
                1 i+!
            end
        end
        # (which have code: the first word of a label, once)
        0
        let p in
            while p on @ < do
                p 0
                let st k in
                    while st k + on @ < and-if code st + k + u8@ '\n' != end do 1 k+! end
                    code st + k mod-label-at
                    dup 0 >= if mod-word 1 ModWord.code! else drop end
                    st k + 1 + p!
                end
            end
        end
        # (room for each exported word's global line and second label:
        # twice its label and the module's name)
        on @ 4096 +
        input-stem nip
        let room tagn in
            mod-k @ for
                mod-k @ r@ - mod-word ModWord.len@ tagn + 2 * 32 + room+!
            end
            mb-buf room halloc !
        end
        mb-n 0 !
        0
        let i in
            while i mod-k @ < do
                i mod-word
                let t:ModWord in
                    t.code@ if
                        ct-tb-n @
                        let s in
                            "global l2m_" tb-append tb-mod-tag '_' tb-byte t.label@ t.len@ tb-append '\n' tb-byte
                            ct-tb s + ct-tb-n @ s - mb-add
                            ct-tb-n s !
                        end
                    end
                end
                1 i+!
            end
        end
        0
        let p in
            while p on @ < do
                p 0
                let st k in
                    while st k + on @ < and-if code st + k + u8@ '\n' != end do 1 k+! end
                    code st + k
                    let a n in
                        n 7 >= and-if a 7 "global " s= end not if
                            a n mod-label-at
                            dup 0 >= if
                                mod-word
                                let t:ModWord in
                                    t.code@ if
                                        ct-tb-n @
                                        let s in
                                            "l2m_" tb-append tb-mod-tag '_' tb-byte t.label@ t.len@ tb-append ":\n" tb-append
                                            ct-tb s + ct-tb-n @ s - mb-add
                                            ct-tb-n s !
                                        end
                                    end
                                end
                            else
                                drop
                            end
                            a n mb-add
                            st k + on @ < if "\n" mb-add end
                        end
                    end
                    st k + 1 + p!
                end
            end
        end
        code mb-buf @ mb-n @ memmove
        on mb-n @ !
        mb-buf @ hfree
    end
end

# The module's NAME.l2i next to its object (the output with .l2i for its
# suffix): its flags line names the object (its absolute path).
[*] -> [*]
word write-interface
    ct-tb-n @
    let s in
        "# Interface of the compiled module " tb-append input-stem tb-append
        " (--artifact module): import it to\n# call the module's words; the flags line links the module's object.\nflags \"" tb-append
        out-path @ 0 0 syscall.open
        dup 0 >= if
            let fd in
                ct-tb-n @
                let s2 in
                    "/proc/self/fd/" tb-append fd tb-dec s2 tb-cstr
                end
                ct-tb ct-tb-n @ + 4096 syscall.readlink
                dup 0 > if ct-tb-n ct-tb-n @ rot + ! else drop out-path @ dup strlen tb-append end
                fd syscall.close drop
            end
        else
            drop out-path @ dup strlen tb-append
        end
        "\"\n" tb-append
        0
        let i in
            while i mod-k @ < do
                i mod-word
                let t:ModWord in
                    t.code@ if
                        '\n' tb-byte
                        mod-list @ i 2 * 1 + list-text
                        let ca cn in
                            cn if ca cn tb-append '\n' tb-byte
                            else
                                mod-list @ i 2 * list-text find-name dup if lw-rec Def.effect@ end
                                dup if ef-tb-outside '\n' tb-byte else drop end
                            end
                        end
                        ":asm " tb-append mod-list @ i 2 * list-text tb-append " {\n    extern l2m_" tb-append
                        tb-mod-tag '_' tb-byte t.label@ t.len@ tb-append "\n    call l2m_" tb-append
                        tb-mod-tag '_' tb-byte t.label@ t.len@ tb-append "\n}\n;\n" tb-append
                    end
                end
                1 i+!
            end
        end
        # (the output's name, its suffix .l2i)
        ct-tb-n @
        let s2 in
            out-path @ dup strlen
            let a n in
                n 0
                let k d in
                    while k 0 > and-if a k + 1 - u8@ '/' != end do
                        a k + 1 - u8@ '.' == d 0 == and if k 1 - d! end
                        -1 k+!
                    end
                    # (a dot that starts the name is not a suffix's)
                    d k > if a d else a n end tb-append ".l2i" tb-append
                end
            end
            s2 tb-cstr
        end
        let ip in
            ct-tb s + ct-tb-n @ s -
            let ia iz in
                ip ia iz bc-same? not if ip ia iz bc-write end
            end
            ct-tb-n s !
            "wrote " ip dup strlen info-line
        end
    end
end

# <temp>/<stem> and the suffix, a C string.
[*, addr:ptr | n:int] -> [* | path:ptr]
word temp-path
    let a n in
        ct-tb-n @
        let s in
            opt-tmp @ dup 0 == if drop "build" c-string drop end dup strlen tb-append
            '/' tb-byte input-stem tb-append a n tb-append
            s tb-cstr
        end
    end
end

# <temp>/<output's name>.link_src: what the output was linked from.
[*] -> [* | path:ptr]
word stamp-path
    ct-tb-n @
    let s in
        opt-tmp @ dup 0 == if drop "build" c-string drop end dup strlen tb-append
        '/' tb-byte
        out-path @ dup strlen
        let a n in
            n
            let k in
                while k 0 > and-if a k + 1 - u8@ '/' != end do -1 k+! end
                a k + n k - tb-append
            end
        end
        ".link_src" tb-append
        s tb-cstr
    end
end

# l2s's library's path (see tb-eval-lib), a C string.
[*] -> [* | path:ptr]
word eval-lib-path
    opt-live @ if 0 else "L2S_LIB" oa-getenv end
    dup and-if dup u8@ 0 != end if ret end
    drop
    ct-tb-n @
    let s in
        0 incs entry as Text text-of tb-append eval-lib-file tb-append
        s tb-cstr
    end
end

# The identities of the files the -l's of the link's arguments may stand
# for: a library changed, or one made that hides it, links again.
[*, args:ptr | n:int] -> [*]
word tb-lib-ids
    lk-init lk-lib-files
    let files in
        files vec-n for i in
            files i vec-text over
            let a n p in "\nlib=" tb-append a n tb-append ':' tb-byte p tb-identity drop end
        end
        files vec-drop
    end
    lk-done
end

# What the output depends on besides the assembly: the link's settings
# and arguments, the backend, and the identities of the files it links
# (l2s's library, those on the command line).
[*] -> [*]
word tb-fingerprint
    "artifact=" tb-append art-kind @ tb-dec
    " debug=" tb-append opt-debug @ tb-dec
    " pie=" tb-append opt-pie @ tb-dec
    " libc=" tb-append opt-libc @ tb-dec
    " strip=" tb-append opt-strip @ tb-dec
    " c=" tb-append uses-c? tb-dec
    " backend=" tb-append "L2_BACKEND" oa-getenv dup if dup strlen tb-append else drop end
    "\nlink=" tb-append
    ct-tb-n @
    let s in
        tb-link-args
        ct-tb s + ct-tb-n @ s -
        # (a copy: the text moves when it grows)
        2dup "-l" has-text? if c-string tb-lib-ids else 2drop end
    end
    uses-eval? if
        "\neval=" tb-append eval-lib-path dup dup strlen tb-append ':' tb-byte tb-identity drop
    end
    # (the files flags pragmas link: an imported module's object among them)
    prag-list @ if
        0
        let i in
            while i prag-list @ CtList.count@ < do
                prag-list @ i list-text
                let a n in
                    # (and a library -l names by its path: build/libl2.a)
                    a u8@ 'q' == a u8@ 'l' == and-if a 1 + n 1 - "/" has-text? end or if
                        "\nfile=" tb-append a 1 + n 1 - tb-append ':' tb-byte
                        pool-free @ a 1 + n 1 - pool-append 0 pool-byte tb-identity drop
                    end
                end
                1 i+!
            end
        end
    end
    1
    let i in
        while i run-from @ if run-from @ 1 - else argc end < do
            argv i 8 * + @ dup strlen
            let a n in
                a n link-file? a n out-path @ dup strlen s= not and if
                    "\nfile=" tb-append a n tb-append ':' tb-byte
                    pool-free @ a n pool-append 0 pool-byte tb-identity drop
                end
            end
            1 i+!
        end
    end
end

# ---- nasm in parallel parts -------------------------------------------------
#
# nasm is single- threaded, and on a large file each pass only lengthens the
# jumps the pass before moved out of reach (a chain of jumps over each other
# takes a pass per link: l2s.sl's code needs some 500 passes).  A large
# executable is split into parts assembled by concurrent nasm processes, then
# joined with ld -r into the one object the link expects.  Part 0 keeps all
# but whole word definitions (w_NAME: blocks) that can move: the header, data,
# bss, _start, and any block that is exported, uses nasm's preprocessor, data
# or alignment directives, quotes or externs, or that could fall through into
# its neighbour.  A label used across parts gets a hidden alias at the same
# address (__l2_part_NAME); the part using it maps the name to the alias with
# %define, so no original name becomes global.  If a part fails or prints
# anything, the whole file is assembled the normal way, so errors and warnings
# are nasm's own.  L2_NASM_PARALLEL=0 turns it off; =force splits a file of
# any size.

# Python's whitespace (str.split's), in ASCII.
[* | c:int] -> [* | bool]
word np-sp?
    dup is? [32 | 9..13]
    swap is? [0x1c..0x1f] or
end

[* | c:int] -> [* | bool]
word np-alpha? dup is? ['a'..'z'] swap is? ['A'..'Z'] or end

[* | c:int] -> [* | bool]
word np-digit? is? ['0'..'9'] end

# A name's character: [A-Za-z0-9_.$@#~?].
[* | c:int] -> [* | bool]
word np-idc?
    dup np-alpha? over np-digit? or over '_' == or over '.' == or over '$' == or
    over '@' == or over '#' == or over '~' == or swap '?' == or
end

# A name's first character: [A-Za-z_.?@].
[* | c:int] -> [* | bool]
word np-id0? dup np-alpha? over '_' == or over '.' == or over '?' == or swap '@' == or end

# A defined symbol's first character: [A-Za-z_?].
[* | c:int] -> [* | bool]
word np-sym0? dup np-alpha? over '_' == or swap '?' == or end

# A regex word character (\w, a byte past ASCII one).
[* | c:int] -> [* | bool]
word np-wch? dup np-alpha? over np-digit? or over '_' == or swap 0x80 >= or end

[* | c:int] -> [* | bool]
word np-hex? dup np-digit? over 'a' >= 2 pick 'f' <= and or swap is? ['A'..'F'] or end

[* | c:int] -> [* | c:int]
word np-lc dup is? ['A'..'Z'] if 32 + end end

# The two the same but for the case of ASCII letters.
[*, a:ptr, n:int, b:ptr | m:int] -> [* | bool]
word np-ieq?
    let a n b m in
        n m != if 0 ret end
        0
        let i in
            while i n < do
                a i + u8@ np-lc b i + u8@ np-lc != if 0 ret end
                1 i+!
            end
        end
        1
    end
end

# The next newline from at on (n: none).
[*, t:ptr, at:int | n:int] -> [* | pos:int]
word np-eol
    let t at n in
        at
        while dup n < and-if t over + u8@ '\n' != end do 1 + end
    end
end

# t[s, e) less its comment and the whitespace around it (in place).
[*, t:ptr, s:int | e:int] -> [*, a:ptr | n:int]
word np-code
    let t s e in
        s
        while dup e < and-if t over + u8@ ';' != end do 1 + end
        e!
        while s e < and-if t s + u8@ np-sp? end do 1 s+! end
        while e s > and-if t e + 1 - u8@ np-sp? end do -1 e+! end
        t s + e s -
    end
end

# The keyword at t[at] (any case), and when boundary no word character
# after it.
[*, t:ptr, at:int, n:int, kw:ptr, kwn:int | boundary:int] -> [* | bool]
word np-kw?
    let t at n ka kn bd in
        at kn + n > if 0 ret end
        t at + kn ka kn np-ieq? not if 0 ret end
        bd not if 1 ret end
        at kn + n == if 1 ret end
        t at kn + + u8@ np-wch? not
    end
end

# Past the spaces and tabs at t[at].
[*, t:ptr, at:int | n:int] -> [* | pos:int]
word np-skip-blank
    let t at n in
        at
        while dup n < and-if t over + u8@ is? [32 | 9] end do 1 + end
    end
end

# A w_ block that can move.
struct NpBlock
    field start int     # where it is in the text
    field end int
    field lines int
end

# The plan being made.
struct NpPlan
    field a ptr         # the text (a newline put first, for the scan)
    field n int
    field globals ptr   # the names of the globals, and the externs (sets)
    field externs ptr
    field equs ptr      # NAME equ NUMBER's values (a map of Text)
    field owners ptr    # who defines each label (its part + 1; a map)
    field defines NpBuf*    # the header's %defines (Text)
    field note_a ptr    # the .note.GNU-stack section's line
    field note_n int
    field blocks NpBuf* # the blocks that can move (NpBlock)
    field lines int     # the code's lines,
    field moving int    # the blocks'
    field parts int     # the parts at most
    field part ptr      # each block's part
    field used ptr      # the parts used
    field nused int
    field bodies ptr    # each part's text (NpBuf)
    field reads ptr     # the names each part reads (sets)
    field imports ptr   # the labels it takes from another (NpImports)
    field aliased ptr   # the labels aliased (a set)
    field first int     # where the first w_ block is
end

# The labels a part takes from others.
struct NpImports
    field names Text*
    field count int
end

# A text being written.
struct NpBuf
    field a ptr
    field n int
    field room int
    field lined int     # a line was put (np-ln: a newline before each but the first)
end

[*] -> [* | b:NpBuf]
word np-buf
    NpBuf.size halloc
    let b:NpBuf in
        256 halloc b.a! 0 b.n! 256 b.room! 0 b.lined!
        b
    end
end

[*, b:NpBuf, a:ptr | n:int] -> [*]
word np-put
    let b:NpBuf a n in
        b.n@ n + b.room@ > if
            b.room@ 2 * b.n@ n + max
            dup halloc
            dup b.a@ b.n@ memcpy 2drop
            b.a@ hfree
            b.a!
            b.room!
        end
        b.a@ b.n@ + a n memcpy 2drop
        n b.n+!
    end
end

[*, b:NpBuf | c:int] -> [*]
word np-putc let b c in b &c 1 np-put end end

[*, b:NpBuf | v:any] -> [*]
word np-cell let b v in b &v 8 np-put end end

# A line: a newline before it, but for the buffer's first.
[*, b:NpBuf, a:ptr | n:int] -> [*]
word np-ln
    let b:NpBuf a n in
        b.lined@ if b '\n' np-putc end
        1 b.lined!
        b a n np-put
    end
end

[* | b:NpBuf] -> [*, a:ptr | n:int]
word np-text dup NpBuf.a@ swap NpBuf.n@ end

# t[s, e) without its comments (; to the line's end), in a new buffer.
[*, t:ptr, s:int | e:int] -> [* | b:NpBuf]
word np-uncomment
    np-buf
    let t s e b in
        while s e < do
            s
            while dup e < and-if t over + u8@ ';' != end do 1 + end
            let semi in
                b t s + semi s - np-put
                semi e < if t semi e np-eol else e end s!
            end
        end
        b
    end
end

# The names t reads (each [A-Za-z_.?@][A-Za-z0-9_.$@#~?]*) in the set,
# borrowed from t.
[*, t:ptr, n:int | set:ptr] -> [*]
word np-idents
    0
    let t n set i in
        while i n < do
            t i + u8@ np-id0? not if
                1 i+!
            else
                i
                let s in
                    1 i+!
                    while i n < and-if t i + u8@ np-idc? end do 1 i+! end
                    set t s + i s - 1 smap_set drop
                end
            end
        end
    end
end

# The mnemonic the last code line of t[s, e) starts with (after any
# label), lower or upper case; ":" for a line that is only a label, ""
# for none.
[*, t:ptr, s:int | e:int] -> [*, a:any | n:int]
word np-last
    let t s e in
        begin
            e
            let st in
                while st s > and-if t st + 1 - u8@ '\n' != end do -1 st+! end
                t st e np-code
                let ca cn in
                    cn if
                        0
                        let k in
                            while k cn < and-if ca k + u8@ np-sp? not end do 1 k+! end
                            k and-if ca k + 1 - u8@ ':' == end if
                                k
                                while dup cn < and-if ca over + u8@ np-sp? end do 1 + end
                                dup
                                while dup cn < and-if ca over + u8@ np-sp? not end do 1 + end
                                let r q in
                                    q r > if ca r + q r - else ":" end
                                end
                            else
                                ca k
                            end
                        end
                        ret
                    end
                end
                st s <= if "" ret end
                st 1 - e!
            end
        again
    end
end

# ret or jmp.
[*, a:ptr | n:int] -> [* | bool]
word np-exit? 2dup "ret" np-ieq? -rot "jmp" np-ieq? or end

# A map (smap), and a slot of it.
struct NpMap
    field count int
    field nslots int
    field slots ptr
end
struct NpSlot
    field hash int      # 2 or more for an entry
    field a ptr         # the key
    field n int
    field val
end

# The map's slots.
[* | sm:NpMap] -> [*, slots:NpSlot | n:int]
word np-slots dup NpMap.slots@ swap NpMap.nslots@ end

# The map's keys (Text), sorted (byte order).
[* | sm:NpMap] -> [*, recs:Text | n:int]
word np-keys
    np-slots
    let sl:NpSlot n in
        n 1 max Text.size * halloc 0
        let recs:Text k in
            0
            let i in
                while i n < do
                    sl i NpSlot.[]
                    dup NpSlot.hash@ 2 >= if
                        recs k Text.[]
                        let e:NpSlot r:Text in e.a@ r.at! e.n@ r.len! end
                        1 k+!
                    else drop end
                    1 i+!
                end
            end
            recs k Text.size &np-str<= np-msort
            recs k
        end
    end
end

# The record x's string before y's or the same (byte order).
[*, Text | y:Text] -> [* | bool]
word np-str<=
    let x:Text y:Text in x.at@ x.len@ y.at@ y.len@ strcmp 0 <= end
end

[*, ptr | y:ptr] -> [* | bool]
word np-cell<= swap @ swap @ <= end

# A Text put.
[*, buf:NpBuf, a:ptr | n:int] -> [*]
word np-rec
    let b a n in b a np-cell b n np-cell end
end

# A global's or extern's names (NAME[:kind], ...) in the set.
[*, set:ptr, a:ptr | n:int] -> [*]
word np-names-into
    let set a n in
        0
        let i in
            begin
                i
                while dup n < and-if a over + u8@ ',' != end do 1 + end
                let e in
                    i
                    while dup e < and-if a over + u8@ ':' != end do 1 + end
                    let c in
                        while i c < and-if a i + u8@ np-sp? end do 1 i+! end
                        while c i > and-if a c + 1 - u8@ np-sp? end do -1 c+! end
                        set a i + c i - 1 smap_set drop
                    end
                    e n >= if ret end
                    e 1 + i!
                end
            again
        end
    end
end

# The directive at t[q] (1 section, 2 segment, 3 global, 4 extern, 5
# default, 6 bits, 7 cpu, 8 absolute, 9 org; 0 none).
[*, t:ptr, q:int | n:int] -> [* | k:int]
word np-kw-index
    let t q n in
        t q n "section" 1 np-kw? if 1 ret end
        t q n "segment" 1 np-kw? if 2 ret end
        t q n "global" 1 np-kw? if 3 ret end
        t q n "extern" 1 np-kw? if 4 ret end
        t q n "default" 1 np-kw? if 5 ret end
        t q n "bits" 1 np-kw? if 6 ret end
        t q n "cpu" 1 np-kw? if 7 ret end
        t q n "absolute" 1 np-kw? if 8 ret end
        t q n "org" 1 np-kw? if 9 ret end
        0
    end
end

# The header's %defines, the sections, globals and externs; 0 for
# anything else (a [directive], another %, an unknown section, default,
# bits, cpu, absolute, org): the file is assembled whole.
[* | cx:NpPlan] -> [* | ok:bool]
word np-directives
    let cx:NpPlan in
        cx.a@ cx.n@
        let t n in
            0
            let p in
                while p n < do
                    t p 1 + n np-skip-blank
                    let q in
                        q n < if
                            t q + u8@
                            let c in
                                c is? ['%' | '['] if c 0 else 0 t q n np-kw-index end
                                let kind kw in
                                    kind kw or if
                                        t p t p 1 + n np-eol np-code
                                        let la ln in
                                            kind '[' == if 0 ret end
                                            kind '%' == if
                                                ln 8 >= and-if la 8 "%define " np-ieq? end
                                                p cx.first@ < and not if 0 ret end
                                                cx.defines@ la ln np-rec
                                            else
                                                kw 5 >= if 0 ret end
                                                0
                                                while dup ln < and-if la over + u8@ np-sp? not end do 1 + end
                                                while dup ln < and-if la over + u8@ np-sp? end do 1 + end
                                                let b in
                                                    kw 3 < if
                                                        b
                                                        while dup ln < and-if la over + u8@ np-sp? not end do 1 + end
                                                        la b + swap b -
                                                        let na nn in
                                                            na nn ".note.GNU-stack" s=
                                                            let note in
                                                                note na nn ".text" s= or na nn ".data" s= or
                                                                na nn ".bss" s= or na nn ".rodata" s= or not if 0 ret end
                                                                note if la cx.note_a! ln cx.note_n! end
                                                            end
                                                        end
                                                    else
                                                        b ln >= if 0 ret end
                                                        kw 3 == if cx.globals@ else cx.externs@ end
                                                        la b + ln b - np-names-into
                                                    end
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                    t p 1 + n np-eol p!
                end
            end
        end
        1
    end
end

# A space or a tab at t[q].
[*, t:ptr, q:int | n:int] -> [* | bool]
word np-blank? let t q n in q n < and-if t q + u8@ is? [32 | 9] end end end

# Each NAME equ NUMBER (put in the parts that read NAME; the last one's).
[* | cx:NpPlan] -> [*]
word np-equs
    let cx:NpPlan in
        cx.a@ cx.n@
        let t n in
            0
            let p in
                while p n < do
                    t p 1 + n np-skip-blank
                    let q in
                        q n < and-if t q + u8@ np-sym0? end if
                            q
                            let s in
                                1 q+!
                                while q n < and-if t q + u8@ np-idc? end do 1 q+! end
                                q
                                let ne in
                                    t q n np-blank? if
                                        t q n np-skip-blank q!
                                        t q n "equ" 0 np-kw? if
                                            3 q+!
                                            t q n np-blank? if
                                                t q n np-skip-blank q!
                                                q
                                                let vs in
                                                    q n < and-if t q + u8@ '-' == end if 1 q+! end
                                                    q
                                                    let ds in
                                                        q 2 + n < and-if
                                                            t q + u8@ '0' == t q + 1 + u8@ 'x' == and t q + 2 + u8@ np-hex? and
                                                        end
                                                        if
                                                            2 q+!
                                                            while q n < and-if t q + u8@ np-hex? end do 1 q+! end
                                                            1
                                                        else
                                                            while q n < and-if t q + u8@ np-digit? end do 1 q+! end
                                                            q ds !=
                                                        end
                                                        if
                                                            q
                                                            let ve in
                                                                t q n np-skip-blank q!
                                                                q n < and-if t q + u8@ ';' == end if t q n np-eol q! end
                                                                q n < if t q + u8@ '\n' == else 1 end if
                                                                    cx.equs@ t s + ne s -
                                                                    Text.size halloc
                                                                    let v:Text in t vs + v.at! ve vs - v.len! v end
                                                                    smap_set drop
                                                                end
                                                            end
                                                        end
                                                    end
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                    t p 1 + n np-eol p!
                end
            end
        end
    end
end

# Whether the line after t[p] begins a segment: 1 a w_NAME: block (its
# name), 2 _start, 3 a section (its name); 0 none.
[*, t:ptr, p:int | n:int] -> [*, kind:int, a:ptr|0 | len:int]
word np-boundary
    let t p n in
        p 1 +
        let q in
            q 1 + n < and-if t q + u8@ 'w' == t q + 1 + u8@ '_' == and end if
                q 2 +
                while dup n < and-if t over + u8@ np-idc? end do 1 + end
                let r in
                    r n < and-if t r + u8@ ':' == end if 1 t q + r q - ret end
                end
            end
            q 7 + n <= and-if t q + 7 "_start:" s= end if 2 0 0 ret end
            t q n np-skip-blank
            let r in
                t r n "section" 0 np-kw? t r n "segment" 0 np-kw? or if
                    r 7 +
                    let sp in
                        t sp n np-skip-blank
                        let ns in
                            ns
                            while dup n < and-if t over + u8@ np-sp? not end do 1 + end
                            let re in
                                re sp > ns sp > and re ns > and if 3 t ns + re ns - ret end
                            end
                        end
                    end
                end
            end
        end
        0 0 0
    end
end

# A directive a block that moves cannot have (any case).
[*, a:ptr | n:int] -> [* | bool]
word np-unmovable?
    "align alignb times section segment global extern common default bits cpu struc endstruc istruc iend at incbin org absolute static required use16 use32 use64 equ warning db dw dd dq dt do dy dz resb resw resd resq rest reso resy resz"
    0
    let a n la ln i in
        while i ln < do
            i
            while dup ln < and-if la over + u8@ 32 != end do 1 + end
            let e in
                a n la i + e i - np-ieq? if 1 ret end
                e 1 + i!
            end
        end
        0
    end
end

# The block t[s, e) can move: without $$, quotes, a directive of
# np-unmovable?'s, a global's label, or an extern's name.
[*, cx:NpPlan, s:int | e:int] -> [* | bool]
word np-movable?
    let cx:NpPlan s e in
        cx.a@ s e np-uncomment
        let b in
            b np-text
            let ca cn in
                ca cn "$$" contains? ca cn "\"" contains? or
                ca cn "'" contains? or ca cn "`" contains? or if 0 ret end
                0
                let i in
                    begin
                        while i cn < and-if ca i + u8@ dup np-sp? swap ',' == or end do 1 i+! end
                        i
                        while dup cn < and-if ca over + u8@ dup np-sp? swap ',' == or not end do 1 + end
                        let e2 in
                            e2 i == if break end
                            ca i + e2 i - np-unmovable? if 0 ret end
                            e2 i!
                        end
                    again
                end
                cx.globals@ np-slots
                let sl:NpSlot k in
                    0
                    let j in
                        while j k < do
                            sl j NpSlot.[]
                            dup NpSlot.hash@ 2 >= if
                                dup NpSlot.a@ swap NpSlot.n@
                                let na nn in
                                    np-buf
                                    let nb in
                                        nb na nn np-put nb ':' np-putc
                                        ca cn nb np-text contains?
                                        nb NpBuf.a@ hfree nb hfree
                                        if 0 ret end
                                    end
                                end
                            else drop end
                            1 j+!
                        end
                    end
                end
                cx.externs@ smap_len if
                    64 smap_new_borrowed
                    let seen in
                        ca cn seen np-idents
                        seen as NpMap np-slots
                        let sl:NpSlot k in
                            0
                            let j in
                                while j k < do
                                    sl j NpSlot.[]
                                    dup NpSlot.hash@ 2 >= if
                                        dup NpSlot.a@ swap NpSlot.n@
                                        cx.externs@ -rot smap_contains? if 0 ret end
                                    else drop end
                                    1 j+!
                                end
                            end
                        end
                    end
                end
                1
            end
        end
    end
end

# The text's segments between boundaries (w_NAME, _start:, a section)
# counted; the w_ blocks of the text section that may move noted (nothing
# runs into them: the code before ends in ret or jmp; and they do not run
# out, ending in one too).
[* | cx:NpPlan] -> [*]
word np-segments
    let cx:NpPlan in
        cx.a@ cx.n@
        1 0 0 0 0 0
        let t n term seca secn prev pna pnn in
            0
            let p in
                begin
                    p n >=
                    let atend in
                        atend if 0 0 0 else t p n np-boundary end
                        let bk ba bn in
                            bk 0 != atend or if
                                prev atend if n else p end
                                let ss se in
                                    0 ss
                                    let lines i in
                                        while i se < do
                                            t i + u8@ '\n' == if 1 lines+! end
                                            1 i+!
                                        end
                                        lines cx.lines+!
                                        t ss se np-last
                                        let la ln in
                                            pnn if
                                                la ln np-exit?
                                                let ex in
                                                    term ex and and-if cx.globals@ pna pnn smap_contains? not end if
                                                        cx ss se np-movable? if
                                                            cx.blocks@ ss np-cell
                                                            cx.blocks@ se np-cell
                                                            cx.blocks@ lines np-cell
                                                            lines cx.moving+!
                                                        end
                                                    end
                                                    ex term!
                                                end
                                            else
                                                ln and-if la ln "section" np-ieq? la ln "segment" np-ieq? or not end if
                                                    la ln np-exit? term!
                                                end
                                            end
                                        end
                                    end
                                end
                                0 pnn!
                                atend if ret end
                                p prev!
                                bk 3 == if ba seca! bn secn! end
                                bk 1 == if seca secn ".text" s= if ba pna! bn pnn! end end
                            end
                        end
                    end
                    t p 1 + n np-eol p!
                again
            end
        end
    end
end

# Each block in a part: the largest first, each to the part with the
# fewest lines so far (part 0 starts with all that stays); 0 when one
# part has them all.
[* | cx:NpPlan] -> [* | ok:bool]
word np-balance
    let cx:NpPlan in
        cx.blocks@ np-text NpBlock.size / cx.parts@
        let blocks nb np in
            np 8 * halloc nb 1 max 8 * halloc nb 1 max 8 * halloc np 8 * halloc
            let loads order asg inuse in
                loads np 8 * 0 fill-bytes
                inuse np 8 * 0 fill-bytes
                loads cx.lines@ cx.moving@ - !
                # (more lines first, then the earlier)
                0
                let i in
                    while i nb < do
                        order i 8 * + 0x7fffffff blocks as NpBlock i NpBlock.[] NpBlock.lines@ - 32 shl i bor !
                        1 i+!
                    end
                end
                order nb 8 &np-cell<= np-msort
                0
                let i in
                    while i nb < do
                        order i 8 * + @ 0xffffffff band 0 1
                        let idx part c in
                            while c np < do
                                loads c 8 * + @ loads part 8 * + @ < if c part! end
                                1 c+!
                            end
                            asg idx 8 * + part !
                            loads part 8 * + dup @ blocks as NpBlock idx NpBlock.[] NpBlock.lines@ + !
                            inuse part 8 * + 1 !
                        end
                        1 i+!
                    end
                end
                np 1 + 8 * halloc 1 1
                let used k c in
                    used 0 !
                    while c np < do
                        inuse c 8 * + @ if used k 8 * + c ! 1 k+! end
                        1 c+!
                    end
                    asg cx.part!
                    used cx.used!
                    k cx.nused!
                    loads hfree order hfree inuse hfree
                    k 2 >=
                end
            end
        end
    end
end

# Each part's text: the blocks given it, part 0's all the rest.
[* | cx:NpPlan] -> [*]
word np-bodies
    let cx:NpPlan in
        cx.a@ cx.n@ cx.blocks@ np-text NpBlock.size / cx.part@ cx.parts@
        let t n blocks nb asg np in
            np 8 * halloc
            let bodies in
                bodies np 8 * 0 fill-bytes
                0
                let u in
                    while u cx.nused@ < do
                        bodies cx.used@ u 8 * + @ 8 * + np-buf !
                        1 u+!
                    end
                end
                0 0
                let pos i in
                    while i nb < do
                        asg i 8 * + @ blocks as NpBlock i NpBlock.[]
                        let part bl:NpBlock in
                            part if
                                bodies @ t pos + bl.start@ pos - np-put
                                bodies part 8 * + @ t bl.start@ + bl.end@ bl.start@ - np-put
                                bl.end@ pos!
                            end
                        end
                        1 i+!
                    end
                    bodies @ t pos + n pos - np-put
                end
                # (less the newline put first for the scan)
                bodies @
                let b0:NpBuf in
                    b0.a@ dup 1 + b0.n@ 1 - memmove
                    -1 b0.n+!
                end
                bodies cx.bodies!
            end
        end
    end
end

# Which part defines each label (0: one is defined twice, the file is
# assembled whole).
[* | cx:NpPlan] -> [* | ok:bool]
word np-owners
    let cx:NpPlan in
        0
        let u in
            while u cx.nused@ < do
                cx.used@ u 8 * + @
                let part in
                    cx.bodies@ part 8 * + @ np-text 0
                    let b len p in
                        while p len < do
                            b p len np-skip-blank
                            let q in
                                q len < and-if b q + u8@ np-sym0? end if
                                    q
                                    let s in
                                        1 q+!
                                        while q len < and-if b q + u8@ np-idc? end do 1 q+! end
                                        q len < and-if b q + u8@ ':' == end if
                                            cx.owners@ b s + q s - smap_contains? if 0 ret end
                                            cx.owners@ b s + q s - part 1 + smap_set drop
                                        end
                                    end
                                end
                            end
                            b p len np-eol 1 + p!
                        end
                    end
                end
                1 u+!
            end
        end
        1
    end
end

# The names each part reads, and those of them another part defines (its
# imports, sorted; aliased).
[* | cx:NpPlan] -> [*]
word np-imports
    let cx:NpPlan in
        cx.parts@ 8 * halloc cx.parts@ NpImports.size * halloc
        let ment imps:NpImports in
            0
            let u in
                while u cx.nused@ < do
                    cx.used@ u 8 * + @ 256 smap_new_borrowed
                    let part set in
                        ment part 8 * + set !
                        # (the uncommented text kept: the names are its)
                        cx.bodies@ part 8 * + @ np-text 0 swap np-uncomment
                        let bare:NpBuf in bare np-text set np-idents bare hfree end
                        set as NpMap np-keys
                        let recs:Text k in
                            k 1 max Text.size * halloc 0 0
                            let out:Text m i in
                                while i k < do
                                    recs i Text.[]
                                    let r:Text in
                                        cx.owners@ r text-of smap_find
                                        let own found in
                                            found and-if own 1 - part != end if
                                                out m Text.[] r.at@ Text.at!
                                                out m Text.[] r.len@ Text.len!
                                                1 m+!
                                                cx.aliased@ r text-of 1 smap_set drop
                                            end
                                        end
                                    end
                                    1 i+!
                                end
                                imps part NpImports.[]
                                let im:NpImports in out im.names! m im.count! end
                            end
                            recs hfree
                        end
                    end
                    1 u+!
                end
            end
            ment cx.reads!
            imps cx.imports!
        end
    end
end

# Who defines the label (0: none).
[*, cx:NpPlan, a:ptr | n:int] -> [* | any]
word np-owner let cx:NpPlan a n in cx.owners@ a n smap_find drop end end

# The parts' texts (a buffer each, in the order of the parts used): part
# 0's the header's, the others' the header's %defines, the equs they
# read and a text section; the imports' externs and %defines, the
# aliases' globals, the text, and the aliases' equs.
[* | cx:NpPlan] -> [* | parts:ptr]
word np-texts
    let cx:NpPlan in
        cx.aliased@ np-keys
        cx.nused@ 8 * halloc
        let al:Text aln res in
            0
            let u in
                while u cx.nused@ < do
                    cx.used@ u 8 * + @ np-buf
                    let part out:NpBuf in
                        part if
                            cx.defines@ np-text Text.size / 0
                            let hd hn i in
                                while i hn < do
                                    out hd as Text i Text.[] text-of np-ln
                                    1 i+!
                                end
                            end
                            cx.reads@ part 8 * + @ np-keys 0
                            let recs:Text k i in
                                while i k < do
                                    recs i Text.[]
                                    let r:Text in
                                        cx.equs@ r text-of smap_find
                                        let v found in
                                            found if
                                                out r text-of np-ln
                                                out " equ " np-put
                                                out v as Text text-of np-put
                                            end
                                        end
                                    end
                                    1 i+!
                                end
                                recs hfree
                            end
                        end
                        cx.imports@ as NpImports part NpImports.[] dup NpImports.names@ swap NpImports.count@ 0
                        let ir:Text ik i in
                            while i ik < do
                                ir i Text.[] text-of
                                let na nn in
                                    out "extern __l2_part_" np-ln out na nn np-put
                                    out "%define " np-ln out na nn np-put
                                    out " __l2_part_" np-put out na nn np-put
                                end
                                1 i+!
                            end
                        end
                        0
                        let i in
                            while i aln < do
                                al i Text.[] text-of
                                let na nn in
                                    cx na nn np-owner part 1 + == if
                                        out "global __l2_part_" np-ln out na nn np-put out ":hidden" np-put
                                    end
                                end
                                1 i+!
                            end
                        end
                        part if out "section .text" np-ln end
                        out.lined@ if out '\n' np-putc end
                        1 out.lined!
                        out cx.bodies@ part 8 * + @ np-text np-put
                        part cx.note_n@ 0 != and if out cx.note_a@ cx.note_n@ np-ln end
                        0
                        let i in
                            while i aln < do
                                al i Text.[] text-of
                                let na nn in
                                    cx na nn np-owner part 1 + == if
                                        out "__l2_part_" np-ln out na nn np-put
                                        out " equ " np-put out na nn np-put
                                    end
                                end
                                1 i+!
                            end
                        end
                        out '\n' np-putc
                        res u 8 * + out !
                    end
                    1 u+!
                end
            end
            res
        end
    end
end

# The assembly split into at most parts texts (buffers), their count; 0
# 0 when it is assembled whole (small, or not safely split; force: of
# any size).
[*, a:ptr, n:int, parts:int | force:bool] -> [*, texts:ptr|0 | count:int]
word np-plan
    let a n np force in
        n 2 + halloc NpPlan.size halloc
        let t cx:NpPlan in
            t '\n' u8!
            t 1 + a n memcpy 2drop
            cx NpPlan.size 0 fill-bytes
            t cx.a!
            n 1 + cx.n!
            64 smap_new_borrowed cx.globals!
            64 smap_new_borrowed cx.externs!
            64 smap_new_borrowed cx.equs!
            4096 smap_new_borrowed cx.owners!
            np-buf cx.defines!
            np-buf cx.blocks!
            np cx.parts!
            256 smap_new_borrowed cx.aliased!
            t n 1 + "\nw_" index_of dup 0 < if drop 0x7fffffffffffffff end cx.first!
            cx np-directives not if 0 0 ret end
            cx np-equs
            cx np-segments
            cx.moving@ 0 == if 0 0 ret end
            force not cx.moving@ 1500 < and if 0 0 ret end
            cx np-balance not if 0 0 ret end
            cx np-bodies
            cx np-owners not if 0 0 ret end
            cx np-imports
            cx np-texts cx.nused@
        end
    end
end

# The processors the process may run on (sched_getaffinity; 1: unknown).
[*] -> [* | n:int]
word np-cpus
    128 halloc
    let m in
        m 128 0 fill-bytes
        0 128 m syscall.sched_getaffinity
        dup 1 < if drop m hfree 1 ret end
        0 0
        let nb c i in
            while i nb < do
                m i + u8@
                while dup do dup 1 band c+! 1 shr end drop
                1 i+!
            end
            m hfree
            c 1 max
        end
    end
end

# The assembly (code, on) assembled in parallel parts into the object
# (TEMP/STEM.o): 1; 0 when it is not split, or anything about the parts
# differs from a clean assembly (nasm is then run on the whole file).
# Not with the frame table (--profile, --crash-handler): it lists the
# code in the order written, which the parts' join would change.
[* | obj:ptr] -> [* | joined:bool]
word np-run
    let op in
        opt-prof @ opt-ch @ or if 0 ret end
        "L2_NASM_PARALLEL" oa-getenv dup if dup strlen 0 swap np-code else 0 end
        let ma mn in
            ma if ma mn "0" np-ieq? if 0 ret end end
            ma and-if ma mn "force" np-ieq? end
        end
        np-cpus 4 min
        let force np in
            np 2 < if 0 ret end
            code on @ np force np-plan
            let texts count in
                count 0 == if 0 ret end
                opt-tmp @ dup 0 == if drop "build" c-string drop end dup strlen
                input-stem
                ct-tb-n @
                let da dn sa sn s in
                    # (each part's text in TEMP/STEM.partI.asm)
                    0
                    let i in
                        while i count < do
                            ct-tb-n @
                            let s2 in
                                da dn tb-append "/" tb-append sa sn tb-append ".part" tb-append i tb-dec
                                ".asm" tb-append 0 tb-byte
                                ct-tb s2 + 0x241 0x1a4 syscall.open
                                ct-tb-n s2 !
                                dup 0 < if drop ct-tb-n s ! 0 ret end
                                let fd in
                                    fd texts i 8 * + @ np-text write-all
                                    fd syscall.close drop
                                end
                            end
                            1 i+!
                        end
                    end
                    # (the parts' nasm at once, in TEMP with their bare names,
                    # as the whole file's; any status or output but a clean
                    # one, or the join's, and the whole file is assembled)
                    "cd" tb-append da dn tb-quoted " || exit 1\n" tb-append
                    0
                    let i in
                        while i count < do
                            "nasm -f elf64 --before '%use smartalign' --before 'alignmode p6' -o" tb-append
                            sa sn i ".o" np-tb-part
                            sa sn i ".asm" np-tb-part
                            " >" tb-append sa sn i ".out" np-tb-part " 2>&1 & p" tb-append i tb-dec "=$!\n" tb-append
                            1 i+!
                        end
                    end
                    "s=0\n" tb-append
                    0
                    let i in
                        while i count < do
                            "wait $p" tb-append i tb-dec " || s=1\n" tb-append
                            "test -s" tb-append sa sn i ".out" np-tb-part " && s=1\n" tb-append
                            1 i+!
                        end
                    end
                    "if test $s = 0; then\n  L=$(command -v ld.lld || command -v ld) && \"$L\" -r -o" tb-append
                    sa sn ".o.tmp" np-tb-cat
                    0
                    let i in
                        while i count < do sa sn i ".o" np-tb-part 1 i+! end
                    end
                    " >" tb-append sa sn 0 ".out" np-tb-part " 2>&1 && test ! -s" tb-append sa sn 0 ".out" np-tb-part
                    " && mv" tb-append sa sn ".o.tmp" np-tb-cat sa sn ".o" np-tb-cat
                    "\n  r=$?\nelse\n  r=1\nfi\nrm -f" tb-append sa sn ".o.tmp" np-tb-cat
                    0
                    let i in
                        while i count < do
                            sa sn i ".asm" np-tb-part sa sn i ".o" np-tb-part sa sn i ".out" np-tb-part
                            1 i+!
                        end
                    end
                    "\nexit $r" tb-append
                    ct-tb s + ct-tb-n @ s - sh-run
                    ct-tb-n s !
                    0 ==
                end
            end
        end
    end
end

# The labels that are no word's out of nasm's object, when there is an
# objcopy, as the own assembler leaves them out of the symbol table
# (oa-plain-label?): those with a dot (not the parts' aliases,
# __l2_part_NAME, which relocations name), and without --debug the blocks'
# (objcopy would take a global one's too: a program that has one keeps
# them all).
[*, object:ptr | n:int] -> [*]
word nm-drop
    ct-tb-n @
    let o on2 s in
        "test ! -x /usr/bin/objcopy || /usr/bin/objcopy --wildcard '--strip-symbol=..@*' '--strip-symbol=[!_.]*.*'" tb-append
        " '--strip-symbol=_[!_]*.*' '--strip-symbol=__l2_[!p]*.*'" tb-append
        opt-debug @ not code on @ "global L" has-text? not and if
            " '--strip-symbol=L_*[0-9]*' '--strip-symbol=L2D[KS][0-9]*' '--strip-symbol=L2R[CS][0-9]*' '--strip-symbol=qcall_[0-9]*' '--strip-symbol=syscall_[0-9]*'" tb-append
        end
        o on2 tb-quoted " >&2" tb-append
        ct-tb s + ct-tb-n @ s - sh-run drop
        ct-tb-n s !
    end
end

# The text for inside sh's single quotes (each ' as '\'').
[*, a:ptr | n:int] -> [*]
word np-tb-esc
    let a n in
        0
        let i in
            while i n < do
                a i + u8@ dup 39 == if drop "'\\''" tb-append else tb-byte end
                1 i+!
            end
        end
    end
end

# STEM and the suffix, quoted for sh (a space before it).
[*, stem:ptr, n:int, suffix:ptr | suffix-n:int] -> [*]
word np-tb-cat
    let sa sn xa xn in " '" tb-append sa sn np-tb-esc xa xn np-tb-esc "'" tb-append end
end

# STEM.partI and the suffix, quoted for sh (a space before it).
[*, stem:ptr, n:int, i:int, suffix:ptr | suffix-n:int] -> [*]
word np-tb-part
    let sa sn i xa xn in
        " '" tb-append sa sn np-tb-esc ".part" tb-append i tb-dec xa xn np-tb-esc "'" tb-append
    end
end

# The two texts together, in single quotes for sh, a space before them.
[*, addr:ptr, n:int, addr2:ptr | n2:int] -> [*]
word tb-quoted2
    let a n a2 n2 in
        " '" tb-append a n tb-append a2 n2 tb-append "'" tb-append
    end
end

# The assembly written (--emit-asm), or the artifact built from it by
# the own assembler, nasm and ld (or ar): the assembly kept in
# <temp>/<stem>.asm (rewritten when its text changes), the object in
# <temp>/<stem>.o (nasm runs when the assembly changed or is newer), the
# output made again when what it is made from changed.
[*] -> [*]
word write-output
    default-output
    mod-on @ if module-asm end
    v1-emitted
    opt-hdr @ if
        asm-out @ not hd-file @ or if hd-write end
    elif opt-cabi @ asm-out @ not and if
        write-c-header
    end
    asm-out @ if
        out-fd @ code on @ write-all ret
    end
    write-temp-asm
    opt-asm @ if
        drop
        out-path @ write-code
        # (--ct-run-main: told after the program's output)
        opt-ctmain @ if info-built 2 ! ret end
        "wrote " out-path @ dup strlen info-line ret
    end
    ".asm" temp-path ".o" temp-path stamp-path
    ct-tb-n @
    let changed ap op tp fs in
        tb-fingerprint
        # (and what it is linked from: the temporary files are named after the
        # input, so another input built to the same output is new)
        "\nobj=" tb-append op dup strlen tb-abs-path
        # (the stamp is named after the output's name only: an output of
        # that name elsewhere is another)
        "\nout=" tb-append out-path @ dup strlen tb-abs-path
        ct-tb fs + ct-tb-n @ fs -
        let fa fn in
            # (nothing it is made from changed: the output as it is)
            opt-force @ changed or not out-path @ file-there? and and-if
                tp fa fn bc-same? out-path @ ap mtime-before? not and
            end
            if
                ct-tb-n fs !
                out-path @ dup strlen " is up to date" info-line
                mod-on @ if write-interface end
                ret
            end
            # (the output's directory made for every artifact and backend:
            # ld, ar and cp do not make it)
            out-path @ oa-mkdirs
            # (the own assembler, --backend native: the executable, or the
            # object nasm would write)
            op oa-step
            dup 2 == if
                drop
                tp fa fn bc-write
                ct-tb-n fs !
                opt-ctmain @ if info-built 1 ! else info-built-line end
                ret
            end
            out-path @ dup strlen
            ct-tb-n @
            let own oa on2 s in
                # (the tools on PATH, or the one missing reported)
                own not if "nasm" tool-check end
                lk-tools
                # (nasm when the object is older than the assembly, an align
                # in code padded with long nops: without --debug in the
                # assembly's directory with its bare name, so that the
                # object's file symbol is the same whatever the build
                # directory; written beside the object and renamed)
                own not and-if
                    opt-force @ changed or op file-there? not or op ap mtime-before? or
                end
                if
                    vb-t0 now-ns ! "assemble (nasm)" tr-in
                    # (an executable without --debug: in parallel parts when
                    # it is large)
                    opt-debug @ not art-kind @ 0 == and and-if op np-run end
                    not if
                        opt-debug @ and-if asm-dwarf? not end if
                            "nasm -f elf64 --before '%use smartalign' --before 'alignmode p6' -g -F dwarf -o" tb-append
                            op dup strlen ".tmp" tb-quoted2 ap dup strlen tb-quoted
                        else
                            "(cd" tb-append
                            opt-tmp @ dup 0 == if drop "build" c-string drop end dup strlen tb-quoted
                            " && nasm -f elf64 --before '%use smartalign' --before 'alignmode p6' -o" tb-append
                            input-stem ".o.tmp" tb-quoted2 input-stem ".asm" tb-quoted2 ")" tb-append
                        end
                        " >&2 && mv" tb-append op dup strlen ".tmp" tb-quoted2 op dup strlen tb-quoted
                        ct-tb s + ct-tb-n @ s - sh-run
                        ct-tb-n s !
                        0 != if
                            # (the tool's own message said, then l2s's)
                            2 "[error] command failed\n" write-all 1 exit
                        end
                    end
                    op dup strlen nm-drop
                    tr-out "assemble (nasm)" now-ns vb-t0 @ - v1-line
                end
                # (the own linker, l2s_elf.sl's, unless ld, cc or ar link it)
                op lk-link if
                art-kind @ 3 == if
                    # (-o naming the object itself, as TEMP_DIR/STEM.o:
                    # nothing to copy)
                    "{ test" tb-append op dup strlen tb-quoted " -ef" tb-append oa on2 tb-quoted
                    " || cp" tb-append op dup strlen tb-quoted oa on2 tb-quoted "; }" tb-append
                end
                art-kind @ 2 == if
                    "rm -f" tb-append oa on2 tb-quoted " && ar rcs" tb-append oa on2 tb-quoted
                    op dup strlen tb-quoted
                end
                art-kind @ 1 == if
                    # (-z noexecstack: nasm's object has no .note.GNU-stack,
                    # and ld warns of an executable stack without it)
                    "rm -f" tb-append oa on2 tb-quoted " && ld -z noexecstack --eh-frame-hdr -shared" tb-append
                    opt-debug @ if " --build-id" tb-append end
                    " -o" tb-append oa on2 tb-quoted
                    op dup strlen tb-quoted
                    uses-eval? if tb-eval-lib end
                    uses-c? if
                        " -lc -lm" tb-append
                    end
                    tb-link-args
                end
                # (an executable: the old one removed first, not "text file
                # busy" while it runs)
                art-kind @ 0 == if "rm -f" tb-append oa on2 tb-quoted " && " tb-append end
                art-kind @ 0 == opt-libc @ and if
                    # (--libc: the C compiler links it, with libc's start)
                    "cc -Wl,-z,noexecstack" tb-append opt-debug @ if " -Wl,--build-id" tb-append end
                    " -o" tb-append oa on2 tb-quoted op dup strlen tb-quoted
                    opt-pie @ if " -pie" else " -no-pie" end tb-append
                    opt-strip @ if " -s" tb-append end
                    opt-strip @ 2 == if " -Wl,-z,noseparate-code" tb-append end
                    uses-eval? if tb-eval-lib end
                    tb-link-args
                    " -lm" tb-append
                elif art-kind @ 0 == if
                    "ld -z noexecstack --eh-frame-hdr" tb-append opt-debug @ if " --build-id" tb-append end
                    " -o" tb-append oa on2 tb-quoted op dup strlen tb-quoted
                    opt-strip @ if " -s" tb-append end
                    opt-strip @ 2 == if " -z noseparate-code" tb-append end
                    opt-pie @ if " -pie" tb-append end
                    ct-tb-n @
                    uses-eval? if tb-eval-lib end
                    tb-link-args
                    let m in
                        uses-c? ct-tb-n @ m > or opt-pie @ or if
                            " -dynamic-linker /lib64/ld-linux-x86-64.so.2" tb-append
                        end
                        uses-c? if
                            " -lc -lm" tb-append
                        end
                    end
                end
                " >&2" tb-append
                vb-t0 now-ns ! "link" tr-in
                ct-tb s + ct-tb-n @ s - sh-run
                ct-tb-n s !
                0 != if
                    # (the tool's own message said, then l2s's)
                    2 "[error] command failed\n" write-all 1 exit
                end
                end
                tr-out "link" now-ns vb-t0 @ - v1-line
            end
            tp fa fn bc-write
        end
        ct-tb-n fs !
    end
    opt-ctmain @ if info-built 1 ! else info-built-line end
    mod-on @ if write-interface end
end

# The tool is a file that can run in a directory of PATH; else an error, and
# exit 1.
[*, addr:ptr | n:int] -> [*]
word tool-check
    let a n in
        a n tool-on-path? if ret end
        ct-tb-n @
        let s in
            "[error] failed to exec " tb-append a n tb-append ": No such file or directory\n" tb-append
            "[error] command failed\n" tb-append
            2 ct-tb s + ct-tb-n @ s - write-all
            1 exit
        end
    end
end

# The file's absolute path, links and . and .. resolved (as realpath);
# the path as given when it cannot be opened.
[* | cpath:ptr] -> [*, addr:ptr | n:int]
word real-path
    dup 0x200000 0 syscall.open
    dup 0 < if drop dup strlen ret end
    4096 ct-alloc
    let p fd buf in
        ct-tb-n @
        let s in
            "/proc/self/fd/" tb-append fd tb-dec 0 tb-byte
            ct-tb s + buf 4095 syscall.readlink
            ct-tb-n s !
        end
        fd syscall.close drop
        dup 0 > if buf swap ret end
        drop p dup strlen
    end
end

# ---- --build: a build script compiled into the cache and run ------------

# An error of --build itself, exit 1.
[*, addr:ptr | n:int] -> [*]
word build-fail
    2 "[error] " write-all 2 -rot write-all 2 "\n" write-all
    1 exit
end

# The script --build's argument names (C strings; 0: none given): a
# directory's build.sl, the file itself, else ./build.sl.
[* | path:ptr] -> [* | path:any]
word build-script-path
    let p in
        p 0 == if
            "build.sl" c-copy p!
            p file-there? not if
                "--build: no build.sl in this directory (l2s --build DIR or l2s --build FILE)" build-fail
            end
            p ret
        end
        # (O_PATH | O_DIRECTORY)
        p 0x210000 0 syscall.open
        dup 0 < if drop p ret end
        syscall.close drop
        ct-tb-n @
        let s in
            p dup strlen tb-append
            ct-tb ct-tb-n @ + 1 - u8@ '/' != if '/' tb-byte end
            "build.sl" tb-append
            s tb-take str-text c-copy
            dup file-there? not if
                drop "--build: " tb-append p dup strlen tb-append " has no build.sl" tb-append
                ct-tb s + ct-tb-n @ s - build-fail
            end
        end
    end
end

# --build: the script to compile, its program and temporary files in a
# directory of the cache named by a hash of the script's real path
# (--temp-dir's when it is given, as when there is no home directory).
[* | path:ptr] -> [* | path:any]
word build-begin
    opt-meta @ if meta-path else build-script-path end
    let p in
        opt-tmp @ 0 == if
            ct-tb-n @
            let s in
                "XDG_CACHE_HOME" env-value dup if dup u8@ 0 == if drop 0 end end
                dup if dup strlen tb-append else
                    drop "HOME" env-value dup if dup strlen tb-append "/.cache" tb-append else drop end
                end
                ct-tb-n @ s > if
                    "/l2s/build-" tb-append
                    0xcbf29ce484222325 p real-path fnv-bytes
                    let h in
                        h 48 shr tb-hex4 h 32 shr tb-hex4 h 16 shr tb-hex4 h tb-hex4
                    end
                    opt-tmp s tb-take str-text c-copy !
                    # (held until the program compiled into it runs)
                    opt-tmp @ dup strlen cache_use ignore drop
                    cache_clean_sometimes
                end
            end
        end
        opt-tmp @ if opt-tmp @ build-lock end
        ct-tb-n @
        let s in
            opt-tmp @ dup if dup strlen else drop "build" end tb-append
            "/build-script" tb-append
            out-path s tb-take str-text c-copy !
        end
        p
    end
end

# The environment with L2S this compiler's path.
[*] -> [* | env:ptr]
word build-env
    0 while dup 8 * envp + @ do 1 + end
    let n in
        n 2 + 8 * ct-alloc 0 ct-tb-n @
        let env k s in
            n for i in
                envp i 8 * + @
                dup dup strlen "L2S=" starts_with? if drop else env k 8 * + swap ! 1 k+! end
            end
            "L2S=" tb-append l2s-exe real-path tb-append
            env k 8 * + s tb-take str-text c-copy !
            env k 1 + 8 * + 0 !
            env
        end
    end
end

# The script's program run in the script's directory, in place of the
# compiler (a metaprogram where the compiler runs); a status only when it
# cannot be started.
[*] -> [* | status:int]
word build-run-script
    run-from @ if argc run-from @ - 0 max else 0 end
    let n in
        n 2 + 8 * ct-alloc
        let av in
            av out-path @ real-path c-copy !
            n for i in av i 1 + 8 * + argv run-from @ i + 8 * + @ ! end
            av n 1 + 8 * + 0 !
            build-env
            in-path @ dup strlen
            while dup 0 > and-if 2dup + 1 - u8@ '/' != end do 1 - end
            let env a len in
                len opt-meta @ not and if a len c-copy syscall.chdir drop end
                av @ av env syscall.execve
            end
            drop
            2 "[error] cannot run the program " write-all
            2 av @ dup strlen write-all 2 "\n" write-all
            1
        end
    end
end

# --run: the program built run with the arguments after --, its
# exit status.
[*] -> [* | status:int]
word run-built
    # (a build found in the cache comes here with the timer still running,
    # which would end the script)
    ct-limits-end
    opt-build @ if build-run-script ret end
    ct-tb-n @
    let s in
        opt-dbg @ if "gdb --args" tb-append end
        # (its argv[0] the output's real path)
        out-path @ real-path
        let a n in
            a n "/" has-text? if
                a n tb-quoted
            else
                " './" tb-append a n tb-append "'" tb-append
            end
        end
        run-from @ if
            run-from @
            let i in
                while i argc < do
                    argv i 8 * + @ dup strlen tb-quoted
                    1 i+!
                end
            end
        end
        ct-tb s + ct-tb-n @ s - sh-run
        ct-tb-n s !
        8 shr 255 band
    end
end

# ---- --time-report's report

# The ticks as milliseconds with two decimals, right-aligned in width.
[*, ticks:int | width:int] -> [*]
word tr-tb-ms
    swap tr-ns 10000 /
    let w c in
        c 100 / dec-len 3 + w tb-pad
        c 100 / tb-dec '.' tb-byte c 100 % dup 10 < if '0' tb-byte end tb-dec
    end
end

# The ticks' share of the compile's (TimeState.total), as a percentage with one
# decimal, right-aligned in width.
[*, ticks:int | width:int] -> [*]
word tr-tb-share
    let k w in
        k 1000 * tr @ TimeState.total@ 1 max /
        let p in
            p 10 / dec-len 3 + w tb-pad
            p 10 / tb-dec '.' tb-byte p 10 % tb-dec '%' tb-byte
        end
    end
end

# The ticks as milliseconds, a JSON number with three decimals.
[* | ticks:int] -> [*]
word tr-js-ms
    tr-ns 1000 /
    dup 1000 / tb-dec '.' tb-byte 1000 %
    dup 100 < if '0' tb-byte end dup 10 < if '0' tb-byte end tb-dec
end

# The phase's children's time and its lexing's, compile-time code's and
# macros'.
[* | node:TimeNode] -> [* | ticks:int]
word tr-kids
    dup TimeNode.lexing@ over TimeNode.ct@ + over TimeNode.macros@ +
    swap TimeNode.child@
    let k c:TimeNode in
        while c do c.ticks@ k+! c.next@ c! end
        k
    end
end

# A line of the phase tree: the name indented, the time, its share, the
# phase's own time (self: -1 for none) and how often it ran.
[*, addr:ptr, n:int, ticks:int, self:int, depth:int | count:int] -> [*]
word tr-tb-line
    let a n k sf d c in
        ct-tb-n @
        let s0 in
            d 2 * for ' ' tb-byte end
            a n tb-append
            ct-tb-n @ s0 - 46 tb-pad
            k 11 tr-tb-ms k 8 tr-tb-share
            sf 0 >= if sf 11 tr-tb-ms else 11 for ' ' tb-byte end end
            c 1 > if "  x" tb-append c tb-dec end
            '\n' tb-byte
        end
    end
end

# The phase's lines and its children's.
[*, node:TimeNode | depth:int] -> [*]
word tr-tb-node
    let nd:TimeNode d in
        nd.child@ nd.lexing@ or nd.ct@ or nd.macros@ or if
            nd.ticks@ nd tr-kids - 0 max
        else -1 end
        let sf in
            nd.name@ nd.name_len@ nd.ticks@ sf d nd.runs@ tr-tb-line
            nd.lexing@ if "lexing" nd.lexing@ -1 d 1 + 0 tr-tb-line end
            nd.ct@ if "compile-time code" nd.ct@ -1 d 1 + 0 tr-tb-line end
            nd.macros@ if "macros" nd.macros@ -1 d 1 + 0 tr-tb-line end
            nd.child@
            let c:TimeNode in
                while c do c d 1 + tr-tb-node c.next@ c! end
            end
        end
    end
end

# The ticks' share of the compile's, a JSON number with four decimals.
[* | ticks:int] -> [*]
word tr-js-share
    10000 * tr @ TimeState.total@ 1 max /
    dup 10000 / tb-dec '.' tb-byte 10000 %
    dup 1000 < if '0' tb-byte end dup 100 < if '0' tb-byte end dup 10 < if '0' tb-byte end tb-dec
end

# The phase as JSON: its name, time, share, own time, runs and children.
[* | node:TimeNode] -> [*]
word tr-js-node
    let nd:TimeNode in
        "{\"name\": " tb-append nd.name@ nd.name_len@ tb-json
        ", \"ms\": " tb-append nd.ticks@ tr-js-ms
        ", \"self_ms\": " tb-append nd.ticks@ nd tr-kids - 0 max tr-js-ms
        ", \"share\": " tb-append nd.ticks@ tr-js-share
        ", \"count\": " tb-append nd.runs@ tb-dec
        ", \"children\": [" tb-append
        0
        let any in
            nd.lexing@ if any if ", " tb-append end 1 any! "{\"name\": \"lexing\", \"ms\": " tb-append nd.lexing@ tr-js-ms '}' tb-byte end
            nd.ct@ if any if ", " tb-append end 1 any! "{\"name\": \"compile-time code\", \"ms\": " tb-append nd.ct@ tr-js-ms '}' tb-byte end
            nd.macros@ if any if ", " tb-append end 1 any! "{\"name\": \"macros\", \"ms\": " tb-append nd.macros@ tr-js-ms '}' tb-byte end
            nd.child@
            let c:TimeNode in
                while c do
                    any if ", " tb-append end 1 any!
                    c tr-js-node c.next@ c!
                end
            end
        end
        "]}" tb-append
    end
end

# The definition with the most time (parse and emission) not taken yet
# (taken: a byte by entry), -1 for none.
[* | taken:ptr] -> [* | i:int]
word tr-def-top
    -1 0
    let tk best bt in
        tr @ TimeState.defs_room@ nwords @ min
        let lim in
            0
            let i in
                while i lim < do
                    tk i + u8@ 0 == if
                        tr @ TimeState.defs@ as DefTime i DefTime.[] dup DefTime.parse@ swap DefTime.emit@ +
                        dup bt > if bt! i best! else drop end
                    end
                    1 i+!
                end
            end
        end
        best
    end
end

# The definition's file and line ("FILE:LINE").
[* | entry:Entry] -> [*]
word tr-tb-place
    lw-rec
    let r:Def in
        r.file@
        let f:File in
            f if f.path@ f.path_len@ tb-append ':' tb-byte r.line@ tb-dec end
        end
    end
end

# The definitions that took the most time to compile (TimeState.shown of them).
[* | json:int] -> [*]
word tr-defs
    nwords @ 1 + tr-zalloc 0
    let js tk k in
        js if ", \"definitions\": [" tb-append else
            "\ndefinitions that took the most time (parse and emission)\n" tb-append
            "      total ms    parse ms     emit ms  definition\n" tb-append
        end
        tr @ TimeState.defs@ if
            while k tr @ TimeState.shown@ < do
                tk tr-def-top
                dup 0 < if drop break end
                dup tk + 1 u8!
                dup dict swap Entry.[] swap tr @ TimeState.defs@ as DefTime swap DefTime.[]
                let e r:DefTime in
                    js if
                        k if ", " tb-append end
                        "{\"name\": " tb-append e Entry.name@ e Entry.name_len@ tb-json
                        ", \"place\": \"" tb-append e tr-tb-place
                        "\", \"ms\": " tb-append r.parse@ r.emit@ + tr-js-ms
                        ", \"parse_ms\": " tb-append r.parse@ tr-js-ms
                        ", \"emit_ms\": " tb-append r.emit@ tr-js-ms '}' tb-byte
                    else
                        r.parse@ r.emit@ + 14 tr-tb-ms r.parse@ 12 tr-tb-ms r.emit@ 12 tr-tb-ms
                        "  " tb-append e Entry.name@ e Entry.name_len@ tb-append "  " tb-append e tr-tb-place '\n' tb-byte
                    end
                end
                1 k+!
            end
        end
        js if ']' tb-byte end
        tk hfree
    end
end

# The callers of a word: how many calls each made (by: its entry, 0 for the
# source). A list has its count, room for a record for every word and the
# source, in the order met, then each word's record's number + 1 (4 bytes
# each, the source's first).
struct TrCaller
    field by Entry*
    field calls int
end
struct TrCallers
    field n int
end

# The i-th caller.
[*, list:TrCallers | i:int] -> [* | r:TrCaller]
word tr-caller swap TrCallers.size + as TrCaller swap TrCaller.[] end

# The calls of the word from each caller in the call tree under the node
# added to list.
[*, node:CallNode, entry:Entry | list:TrCallers] -> [*]
word tr-callers
    let nd:CallNode e l:TrCallers in
        nd.entry@ e == if
            # (a word of no dictionary, as in tr-agg-node, or a static-assert: the source)
            nd.parent@ CallNode.entry@ dup dict < over dict nwords @ Entry.[] >= or if drop 0 end
            let c:Entry in
                l nwords @ 1 + tr-caller c if c dict - Entry.size / 1 + 4 * + end
                let at:ptr in
                    at cu32@ 0 == if
                        l l.n@ tr-caller c TrCaller.by!
                        1 l.n+!
                        at l.n@ ci32!
                    end
                    l at cu32@ 1 - tr-caller dup TrCaller.calls@ nd.calls@ + TrCaller.calls!
                end
            end
        end
        nd.child@
        let c:CallNode in
            while c do c e l tr-callers c.next@ c! end
        end
    end
end

# The caller (see tr-callers) with the most calls left, 0 for none.
[* | list:TrCallers] -> [* | caller:TrCaller]
word tr-best-caller
    0 0 0
    let l:TrCallers best bc j in
        while j l.n@ < do
            l j tr-caller TrCaller.calls@ bc > if
                l j tr-caller best! l j tr-caller TrCaller.calls@ bc!
            end
            1 j+!
        end
        best
    end
end

# A compile-time word's line (or JSON object): calls, own time, all of it,
# and its callers (the 3 with the most calls).
[*, entry:Entry, row:WordTime, json:int | first:bool] -> [*]
word tr-ct-word
    nwords @ 1 + TrCaller.size 4 + * TrCallers.size + tr-zalloc
    let e:Entry r:WordTime js first l:TrCallers in
        tr @ TimeState.croot@ e l tr-callers
        js if
            first not if ", " tb-append end
            "{\"name\": " tb-append e.name@ e.name_len@ tb-json
            ", \"macro\": " tb-append e tr-macro? if "true" else "false" end tb-append
            ", \"calls\": " tb-append r.calls@ tb-dec
            ", \"self_ms\": " tb-append r.self@ tr-js-ms
            ", \"total_ms\": " tb-append r.all@ tr-js-ms
            ", \"callers\": [" tb-append
        else
            r.calls@ dup dec-len 10 tb-pad tb-dec r.self@ 12 tr-tb-ms r.all@ 12 tr-tb-ms
            "  " tb-append e.name@ e.name_len@ tb-append e tr-macro? if " (macro)" tb-append end
        end
        js if l.n@ else 3 end 0
        let lim k in
            while k lim < do
                l tr-best-caller
                dup 0 == if drop break end
                let c:TrCaller in
                    js if
                        k if ", " tb-append end
                        "{\"name\": " tb-append
                        c.by@ if c.by@ dup Entry.name@ swap Entry.name_len@ tb-json else "\"(source)\"" tb-append end
                        ", \"calls\": " tb-append c.calls@ tb-dec '}' tb-byte
                    else
                        k if ", " else "  <- " end tb-append
                        c.by@ if c.by@ dup Entry.name@ swap Entry.name_len@ tb-append else "(source)" tb-append end
                        " x" tb-append c.calls@ tb-dec
                    end
                    0 c.calls!
                end
                1 k+!
            end
        end
        js if "]}" tb-append else '\n' tb-byte end
        l hfree
    end
end

# The compile-time words that took the most time in their own code (20;
# 50 in JSON), with their callers.
[* | json:int] -> [*]
word tr-ct-section
    tr-agg 0 0
    let js tab:WordTime k any in
        js if ", \"compile_time\": [" tb-append else
            "\ncompile-time code by the time in its own code\n" tb-append
            "     calls     self ms    total ms  word <- its callers\n" tb-append
        end
        nwords @ 1 + tr-zalloc
        let tk in
            while k js if 50 else 20 end < do
                -1 0 0
                let best bs i in
                    while i nwords @ < do
                        tk i + u8@ 0 == tab i WordTime.[] WordTime.calls@ 0 > and if
                            tab i WordTime.[] WordTime.self@ bs > best 0 < or if
                                i best! tab i WordTime.[] WordTime.self@ bs!
                            end
                        end
                        1 i+!
                    end
                    best 0 < if break end
                    tk best + 1 u8!
                    dict best Entry.[] tab best WordTime.[] js any not tr-ct-word
                    1 any!
                end
                1 k+!
            end
            tk hfree
        end
        js if ']' tb-byte elif any not if "  (none)\n" tb-append end
        tab hfree
    end
end

# The text, as it is or (json) escaped for a JSON string.
[*, addr:ptr, n:int | json:any] -> [*]
word tr-tb-text
    let a n js in
        js not if a n tb-append ret end
        0
        let i in
            while i n < do a i + u8@ tb-json-byte 1 i+! end
        end
    end
end

# A call tree node's frame: its word's name, or its line (FILE:LINE).
[*, node:CallNode | json:int] -> [*]
word tr-tb-frame
    let nd:CallNode js in
        nd.entry@ if nd.entry@ dup Entry.name@ swap Entry.name_len@ js tr-tb-text ret end
        nd.file@
        let f:File in
            f if f.path@ f.path_len@ js tr-tb-text else "?" tb-append end
        end
        ':' tb-byte nd.line@ tb-dec
    end
end

# The collapsed stacks (FRAME;...;FRAME MICROSECONDS, the time in the last
# frame's own code) of the node and its children; n: the stacks written
# before (the count after).
[*, node:CallNode, depth:int, json:int, path:ptr | n:int] -> [* | n:int]
word tr-stack-node
    let nd:CallNode d js p n in
        p d 8 * + nd !
        d 0 > nd.self@ 0 > and if
            js if n if ", " tb-append end '"' tb-byte end
            1
            let i in
                while i d <= do
                    i 1 > if ';' tb-byte end
                    p i 8 * + @ js tr-tb-frame
                    1 i+!
                end
            end
            ' ' tb-byte nd.self@ tr-ns 1000 / tb-dec
            js if '"' tb-byte else '\n' tb-byte end
            1 n+!
        end
        nd.child@
        let c:CallNode in
            while c do
                c d 1 + js p n tr-stack-node n!
                c.next@ c!
            end
        end
        n
    end
end

# The call tree's collapsed stacks.
[* | json:int] -> [*]
word tr-stacks
    "nested calls of --ct-profile" grow-table
    let js p in tr @ TimeState.croot@ 0 js p 0 tr-stack-node drop end
end

# The text written to path (a C string; 0: stderr, -: stdout).
[*, addr:ptr, n:int | path:ptr] -> [*]
word tr-write
    let a n p in
        p 0 == if 2 a n write-all ret end
        p dup strlen "-" s= if 1 a n write-all ret end
        p oa-mkdirs
        p 0x241 420 syscall.open
        dup 0 < if
            drop 2 "[error] cannot write " write-all 2 p dup strlen write-all 2 "\n" write-all ret
        end
        dup a n write-all syscall.close drop
    end
end

# --time-report's report (once): the phase tree, the definitions that
# took the most time and the compile-time code's, as text or JSON, to its
# path or stderr; the collapsed stacks to --time-report-stacks' path.
[*] -> [*]
word tr-report
    tr @ dup 0 == if drop ret end
    TimeState.on@ 1 band 0 == if ret end
    tr @ dup TimeState.on@ -2 band TimeState.on!
    tr-calibrate
    tr @
    dup TimeState.nodes@
    let t:TimeState all:TimeNode in
        tr-tsc t.tsc0@ - all.ticks!
        1 all.runs!
        t.clock0@ t-start @ - 0 max t.rate@ * 1000 /
        all "startup" tr-node
        let early:TimeNode in
            1 early.runs!
            dup early.ticks!
        end
        all.ticks+!
        all.ticks@ t.total!
        ct-tb-n @
        let s in
            t.json@ if
                "{\"total_ms\": " tb-append t.total@ tr-js-ms
                ", \"phases\": " tb-append all tr-js-node
                1 tr-defs 1 tr-ct-section
                ", \"stacks\": [" tb-append 1 tr-stacks "]}\n" tb-append
            else
                "time report: " tb-append t.total@ 0 tr-tb-ms " ms in all\n" tb-append
                "phase" tb-append 41 for ' ' tb-byte end
                "         ms   share     self ms\n" tb-append
                all 0 tr-tb-node
                0 tr-defs 0 tr-ct-section
            end
            ct-tb s + ct-tb-n @ s - t.path@ tr-write
            ct-tb-n s !
        end
        t.stacks_path@ if
            ct-tb-n @
            let s in
                0 tr-stacks
                ct-tb s + ct-tb-n @ s - t.stacks_path@ tr-write
                ct-tb-n s !
            end
        end
    end
end
