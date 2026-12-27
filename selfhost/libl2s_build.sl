# The library's command line (l2_cli) and its builds (l2_build_*, stdlib's
# l2build.sl): what a library made with -D L2S_CLI has besides the compiler
# (libl2s.sl imports it then: build/libl2s.so, build/libl2s-full.a).
#
# Both run l2s's main in a child of the host, on variables of its own: what
# the host evaluated is not seen there, and a crash, an exit or an endless
# loop of the compile (its compile-time code is the program's) is the
# child's.  The child is no child to the host's own code: it is made without
# a signal of its end, so a SIGCHLD handler or a wait for any child does not
# meet it.
#
# A build's sources given as text are found under their names, by the
# compile and by its imports, before the files: l2s asks (live-open) for
# each file it opens.

# (of the library, not of a context's)
global lb-now           # the build the child compiles (0: l2_cli's)
global lb-p             # where a diagnostic's line is read,
global lb-w             # and its strings are written

# A build.  Its memory is alloc's: no context's heap.
struct LibBuild
    field args 8        # the options: strings with their NULs, one after the other,
    field argsn 8       # their bytes, the room, how many
    field argscap 8
    field nargs 8
    field srcs 8        # the sources (LibSource), how many, the room in bytes
    field nsrcs 8
    field srcscap 8
    field limit 8       # milliseconds a run may take (0: any)
    field diags 8       # the diagnostics (LibDiag), how many, the room in bytes
    field ndiags 8
    field diagscap 8
    field text 8        # their strings, the room
    field textcap 8
    field out 8         # the other lines written, a NUL after them; bytes, room
    field outn 8
    field outcap 8
end

struct LibSource
    field name 8        # a C string
    field text 8        # 0: the file of that name
    field textn 8
    field fd 8          # in the child: the descriptor holding it + 1 (0: none yet)
    field path 8        # in the child: the name made absolute (a str)
end

# (libs/l2.h's l2_diagnostic)
struct LibDiag
    field severity 8
    field code 8
    field message 8
    field path 8
    field json 8
    field line 8
    field column 8
    field length 8
end

# ---- The child that runs l2s's main ----------------------------------------

#cli-argv [*, argc | argv] -> [* | arr]
# A copy of the arguments with the environment after them, as a program's:
# l2s reads it there.  Its memory is the child's to use; its bytes (and a
# cell to spare) are cli-argv-size's.
word cli-argv
    cli-env
    let n av env in
        n cli-argv-size alloc
        let arr in
            n for i in arr i 8 * + av i 8 * + @ ! end
            arr n 8 * + 0 !
            0
            let k in
                while env if env k 8 * + @ else 0 end do
                    arr n 1 + k + 8 * + env k 8 * + @ !
                    k 1 + k!
                end
                arr n 1 + k + 8 * + 0 !
            end
            arr
        end
    end
end

#cli-env [*] -> [* | env]
# The host's environment (0: none).
word cli-env "environ" drop c-dlsym dup if @ end end

#cli-argv-size [* | argc] -> [* | bytes]
word cli-argv-size
    cli-env
    let n env in
        0
        let k in
            while env if env k 8 * + @ else 0 end do k 1 + k! end
            n k + 3 + 8 *
        end
    end
end

#cli-fork [*] -> [* | pid]
# A child (0 in it) whose end sends the host no signal.
word cli-fork 0 0 0 0 0 syscall.clone end

#cli-status [* | pid] -> [* | status]
# The child waited for: its exit status, 128 and the signal that ended it,
# or -1.
word cli-status
    16 alloc
    let pid st in
        begin
            # (__WALL: a child of no signal)
            pid st 0x40000000 0 syscall.wait4
            dup -4 == if drop continue end
            break
        again
        0 < if -1 else
            st u32@ dup 0x7f band dup 0 == if drop 8 shr 0xff band else nip 128 + end
        end
        st 16 free
    end
end

#cli-fresh [*] -> [*]
# In the child: l2s's variables as a program's are when it starts, not a
# session's (none was made: they are).
word cli-fresh
    lib-unguard
    l2s-base @ if ctx-block-new ctx-restore asm-need-clear end
end

#cli-main [*, argc | arr] -> [*]
# In the child: l2s run on the arguments.
word cli-main set-argv set-argc main exit end

#libcli [*, argc | argv] -> [* | status]
# l2_cli's: l2s's command line run on the arguments (argv[0] the
# program's name), in a child process, as the l2s program would; its exit
# status (128 and the signal: killed by one).
word libcli
    let n av in
        n 1 < av 0 == or if 1 ret end
        n av cli-argv
        let arr in
            # (the host's buffered output written first)
            "fflush" drop c-dlsym dup if 0 swap c-call1 end drop
            cli-fork
            let pid in
                pid 0 == if cli-fresh n arr cli-main end
                pid 0 < if 1 elif pid cli-status dup 0 < if drop 1 end
            end
            arr n cli-argv-size free
        end
    end
end

# ---- A build: what it is made of -------------------------------------------

#lb-room [*, addr, cap | need] -> [*, addr' | cap']
# The buffer (0 0: none yet) with room for need bytes.
word lb-room
    let a cap need in
        need cap <= if a cap ret end
        cap 2 * 4096 max need max
        let c in
            a if a cap c realloc else c alloc end c
        end
    end
end

#lb-length [*, str | n] -> [* | n']
# The string's length, counted when it is given as -1 (C's).
word lb-length dup 0 < if drop dup if strlen end else nip end end

#lb-option [*, b, str | n] -> [*]
word lb-option
    over swap lb-length
    let b a n in
        b LibBuild.args@ b LibBuild.argscap@ b LibBuild.argsn@ n + 1 + lb-room
        b swap LibBuild.argscap! b swap LibBuild.args!
        b LibBuild.args@ b LibBuild.argsn@ +
        let to in to a n copy-to to n + 0 u8! end
        b b LibBuild.argsn@ n + 1 + LibBuild.argsn!
        b b LibBuild.nargs@ 1 + LibBuild.nargs!
    end
end

#copy-to [*, to, from | n] -> [*]
word copy-to memcpy 2drop end

#lb-copy [*, addr | n] -> [* | addr']
# A copy with a NUL after it (n + 1 bytes of alloc's).
word lb-copy
    let a n in n 1 + alloc let to in to a n copy-to to n + 0 u8! to end end
end

#lb-source [*, b, name, name_n, text | text_n] -> [*]
# (text 0: the file of that name)
word lb-source
    let b na nn ta tn in
        na nn lb-length nn!
        ta tn lb-length tn!
        b LibBuild.srcs@ b LibBuild.srcscap@ b LibBuild.nsrcs@ 1 + LibSource.size * lb-room
        b swap LibBuild.srcscap! b swap LibBuild.srcs!
        b LibBuild.srcs@ b LibBuild.nsrcs@ LibSource.size * +
        let s in
            s na nn lb-copy LibSource.name!
            s ta if ta tn lb-copy else 0 end LibSource.text!
            s ta if tn else 0 end LibSource.textn!
            s 0 LibSource.fd! s 0 LibSource.path!
        end
        b b LibBuild.nsrcs@ 1 + LibBuild.nsrcs!
    end
end

#lb-forget [* | b] -> [*]
# The last run's results let go of.
word lb-forget
    let b in
        b LibBuild.diags@ dup if b LibBuild.diagscap@ free else drop end
        b LibBuild.text@ dup if b LibBuild.textcap@ free else drop end
        b LibBuild.out@ dup if b LibBuild.outcap@ free else drop end
        b 0 LibBuild.diags! b 0 LibBuild.ndiags! b 0 LibBuild.diagscap!
        b 0 LibBuild.text! b 0 LibBuild.textcap!
        b 0 LibBuild.out! b 0 LibBuild.outn! b 0 LibBuild.outcap!
    end
end

#lb-free [* | b] -> [*]
word lb-free
    let b in
        b lb-forget
        b LibBuild.nsrcs@ for i in
            b LibBuild.srcs@ i LibSource.size * +
            let s in
                s LibSource.name@ dup strlen 1 + free
                s LibSource.text@ dup if s LibSource.textn@ 1 + free else drop end
            end
        end
        b LibBuild.srcs@ dup if b LibBuild.srcscap@ free else drop end
        b LibBuild.args@ dup if b LibBuild.argscap@ free else drop end
        b LibBuild.size free
    end
end

# ---- A build: its run ------------------------------------------------------

#lb-open [*, path | n] -> [* | fd]
# In the child, for l2s's files (live-open): the source given as text under
# that name, opened (-1: none).
word lb-open
    live-path str-text
    let a n in
        lb-now @ LibBuild.nsrcs@ for i in
            lb-now @ LibBuild.srcs@ i LibSource.size * +
            let s in
                s LibSource.text@ if
                    s LibSource.path@ 0 == if s s LibSource.name@ dup strlen live-path LibSource.path! end
                    s LibSource.path@ str-text a n s= if s lb-source-fd ret end
                end
            end
        end
    end
    -1
end

#lb-source-fd [* | source] -> [* | fd]
# The text's file, opened from its start: one file however often it is
# asked for, as an import read twice is told by its inode.
word lb-source-fd
    let s in
        s LibSource.fd@ 0 == if
            "l2-source" drop 1 syscall.memfd_create
            dup 0 < if ret end
            dup s LibSource.text@ s LibSource.textn@ write-all
            s swap 1 + LibSource.fd!
        end
        ct-tb-n @
        let at in
            "/proc/self/fd/" tb-append s LibSource.fd@ 1 - tb-dec
            at tb-cstr 0 0 syscall.open
        end
    end
end

#lb-argv [* | b] -> [*, argc | argv]
# The command line: the first source, the options.  (Text is not in the
# build cache's sight: a build that has any is not looked up there.)
word lb-argv
    0
    let b texts in
        b LibBuild.nsrcs@ for i in b LibBuild.srcs@ i LibSource.size * + LibSource.text@ if 1 texts! end end
        b LibBuild.nargs@ 5 + 8 * alloc 0
        let av k in
            av "l2s" drop ! 1 k!
            b LibBuild.nsrcs@ if av k 8 * + b LibBuild.srcs@ LibSource.name@ ! k 1 + k! end
            av k 8 * + "--diagnostics-format" drop ! av k 1 + 8 * + "json" drop ! k 2 + k!
            texts if av k 8 * + "--no-cache" drop ! k 1 + k! end
            b LibBuild.args@
            let p in
                b LibBuild.nargs@ for i in
                    av k 8 * + p ! k 1 + k!
                    p p strlen + 1 + p!
                end
            end
            k av
        end
    end
end

#lb-child [*, b, argc, arr, out | err] -> [*]
# The compile, in the child: it ends when the host's thread does, reads
# nothing, and is a process group, so that what it starts ends with it.
word lb-child
    let b n arr out err in
        # (PR_SET_PDEATHSIG, SIGKILL)
        1 9 0 0 0 syscall.prctl drop
        0 0 syscall.setpgid drop
        "/dev/null" drop 0 0 syscall.open 0 syscall.dup2 drop
        out 1 syscall.dup2 drop err 2 syscall.dup2 drop
        cli-fresh
        lb-now b ! live-open &lb-open !
        n arr cli-main
    end
end

#lb-wait [*, pid | ms] -> [* | ended]
# Waits until the child ends, or ms milliseconds (0: any time).
word lb-wait
    let pid ms in
        ms 0 <= if 1 ret end
        pid 0 syscall.pidfd_open
        let fd in
            # (no pidfd: a kernel before 5.3, no limit)
            fd 0 < if 1 ret end
            16 alloc
            let pfd in
                pfd fd 0xffffffff band 1 32 shl bor !
                begin pfd 1 ms syscall.poll dup -4 == if drop continue end break again
                0 !=
                pfd 16 free
            end
            fd syscall.close drop
        end
    end
end

#lb-run [* | b] -> [* | status]
# The build compiled: l2s's exit status (128 and a signal: it crashed), -1
# when it could not be started, -2 when the time was up.
word lb-run
    dup lb-forget
    dup lb-argv
    "l2-out" drop 1 syscall.memfd_create "l2-err" drop 1 syscall.memfd_create
    let b n av out err in
        n av cli-argv
        let arr in
            out 0 < err 0 < or if -1 else cli-fork end
            let pid in
                pid 0 == if b n arr out err lb-child end
                pid 0 < if -1 else
                    pid pid syscall.setpgid drop
                    pid b LibBuild.limit@ lb-wait
                    let ended in
                        ended not if pid neg 9 syscall.kill drop end
                        pid cli-status ended not if drop -2 end
                    end
                    b out err lb-take
                end
            end
            arr n cli-argv-size free
            av b LibBuild.nargs@ 5 + 8 * free
        end
        out 0 >= if out syscall.close drop end
        err 0 >= if err syscall.close drop end
    end
end

# ---- What a run said -------------------------------------------------------

#lb-map [* | fd] -> [*, addr | n]
# The file's bytes (0 0: none), mapped.
word lb-map
    let fd in
        fd 0 2 syscall.lseek
        let n in
            n 0 <= if 0 0 ret end
            0 n 1 2 fd 0 syscall.mmap dup 0 < if drop 0 0 else n end
        end
    end
end

#lb-take [*, b, out | err] -> [*]
# The compiler's stdout, then its stderr: a line of JSON is a diagnostic,
# the others are the output's.
word lb-take
    lb-map rot lb-map
    let b ea en oa on in
        b on en + 2 + LibBuild.outcap!
        b b LibBuild.outcap@ alloc LibBuild.out!
        # (each string at most as long as its JSON, and the line itself)
        b en 2 * 64 + LibBuild.textcap!
        b b LibBuild.textcap@ alloc LibBuild.text!
        lb-w b LibBuild.text@ !
        b oa on lb-say
        0
        let i in
            while i en < do
                i
                let e in
                    while e en < if ea e + u8@ '\n' != else 0 end do e 1 + e! end
                    ea i + e i -
                    let la ln in
                        ln 13 > if la 13 "{\"severity\":\"" s= else 0 end if b la ln lb-diagnostic
                        else b la ln e en < if 1 + end lb-say end
                    end
                    e 1 + i!
                end
            end
        end
        oa if oa on syscall.munmap drop end
        ea if ea en syscall.munmap drop end
    end
end

#lb-say [*, b, addr | n] -> [*]
# Text added to the output.
word lb-say
    let b a n in
        b LibBuild.out@ b LibBuild.outn@ + a n copy-to
        b b LibBuild.outn@ n + LibBuild.outn!
        b LibBuild.out@ b LibBuild.outn@ + 0 u8!
    end
end

#lb-diagnostic [*, b, line | n] -> [*]
# A line of JSON as l2s writes it, its keys in their order.
word lb-diagnostic
    let b la ln in
        b LibBuild.diags@ b LibBuild.diagscap@ b LibBuild.ndiags@ 1 + LibDiag.size * lb-room
        b swap LibBuild.diagscap! b swap LibBuild.diags!
        b LibBuild.diags@ b LibBuild.ndiags@ LibDiag.size * +
        let d in
            d lb-w @ LibDiag.json!
            lb-w @ la ln copy-to lb-w @ ln + 0 u8!
            # (read from the copy: a NUL ends it)
            lb-p lb-w @ ! lb-w lb-w @ ln + 1 + !
            d lb-string LibDiag.severity! d lb-string LibDiag.code!
            d lb-string LibDiag.message! d lb-string LibDiag.path!
            d lb-number LibDiag.line! d lb-number LibDiag.column! d lb-number LibDiag.length!
        end
        b b LibBuild.ndiags@ 1 + LibBuild.ndiags!
    end
end

#lb-value [*] -> [* | p]
# Past the next key: its value's first byte.
word lb-value
    lb-p @
    let p in
        while p u8@ dup 0 != swap ':' != and do p 1 + p! end
        p u8@ if p 1 + p! end
        lb-p p !
        p
    end
end

#lb-number [*] -> [* | n]
word lb-number
    lb-value 0
    let p v in
        while p u8@ dup '0' >= swap '9' <= and do v 10 * p u8@ + '0' - v! p 1 + p! end
        lb-p p !
        v
    end
end

#lb-put [* | byte] -> [*]
word lb-put lb-w @ swap u8! lb-w lb-w @ 1 + ! end

#lb-put-char [* | code] -> [*]
# The character in UTF-8.
word lb-put-char
    let c in
        c 0x80 < if c lb-put ret end
        c 0x800 < if c 6 shr 0xc0 bor lb-put
        else
            c 0x10000 < if c 12 shr 0xe0 bor lb-put
            else c 18 shr 0xf0 bor lb-put c 12 shr 63 band 0x80 bor lb-put end
            c 6 shr 63 band 0x80 bor lb-put
        end
        c 63 band 0x80 bor lb-put
    end
end

#lb-hex4 [* | p] -> [* | code]
word lb-hex4
    0
    let p v in
        4 for i in
            p i + u8@
            let c in
                v 4 shl
                c '9' <= if c '0' - elif c 'F' <= if c 'A' - 10 + else c 'a' - 10 + end
                + v!
            end
        end
        v
    end
end

#lb-escape [* | p] -> [* | p']
# What is after a backslash.
word lb-escape
    let p in
        p u8@
        let c in
            c 'u' == if
                p 1 + lb-hex4 p 5 + p!
                let v in
                    # (a pair of surrogates: one character)
                    v 0xd800 >= v 0xdc00 < and if
                        p 2 + lb-hex4 0xdc00 - v 0xd800 - 10 shl + 0x10000 + v! p 6 + p!
                    end
                    v lb-put-char
                end
                p ret
            end
            c 'n' == if '\n' elif c 't' == if '\t' elif c 'r' == if '\r' elif c 'b' == if 8 elif c 'f' == if 12 else c end
            lb-put
        end
        p 1 +
    end
end

#lb-string [*] -> [* | str]
# The next key's string, a C string (0: null).
word lb-string
    lb-value lb-w @
    let p at in
        p u8@ '"' != if 0 ret end
        p 1 + p!
        while p u8@ dup 0 != swap '"' != and do
            p u8@ '\\' == if p 1 + lb-escape p! else p u8@ lb-put p 1 + p! end
        end
        p u8@ if p 1 + p! end
        0 lb-put
        lb-p p !
        at
    end
end

# ---- The entry -------------------------------------------------------------

#lb-diag [*, b, i | to] -> [* | d]
# The diagnostic of that number (0: none), copied to an address when one is
# given.
word lb-diag
    let b i to in
        i 0 < i b LibBuild.ndiags@ >= or if 0 ret end
        b LibBuild.diags@ i LibDiag.size * +
        to if to over LibDiag.size copy-to end
    end
end

#lb-output [*, b | len] -> [* | str]
# The output, a C string; its bytes at an address when one is given.
word lb-output
    let b len in
        len if len b LibBuild.outn@ ! end
        b LibBuild.out@ dup 0 == if drop "" drop end
    end
end

#libbuild [*, op | args] -> [* | result]
# l2s_build's and the l2_build_ functions': args the address of the last
# argument, those before it in the cells after, the build the first.
word libbuild
    let op a in
        op 0 == if LibBuild.size alloc dup LibBuild.size 0 memset_bytes ret end
        op 1 == if a 16 + @ if a 16 + @ a 8 + @ a @ lb-option 0 else -1 end ret end
        op 2 == if a 32 + @ if a 32 + @ a 24 + @ a 16 + @ a 8 + @ a @ lb-source 0 else -1 end ret end
        op 3 == if a 8 + @ if a 8 + @ a @ LibBuild.limit! end 0 ret end
        op 4 == if a @ if a @ lb-run else -1 end ret end
        op 5 == if a @ if a @ LibBuild.ndiags@ else 0 end ret end
        op 6 == if a 16 + @ if a 16 + @ a 8 + @ a @ lb-diag else 0 end ret end
        op 7 == if a 8 + @ if a 8 + @ a @ lb-output else "" drop end ret end
        a @ if a @ lb-free end
        0
    end
end

#lib-c-cli [*] -> [*]
preserve :asm lib-c-cli {
    ret

; l2_cli (argc, argv): l2s's command line, its exit status
global l2_cli:function
l2_cli:
    mov rdx, rsi
    movsxd rsi, edi
    lea rdi, [rel w_libcli]
    mov r8d, 2
    call l2s_cword
    ret

; l2_build_*: libs/l2.h.  Each: its arguments pushed, the first first, and
; libbuild called with its number and the last one's address.
global l2_build_new:function
l2_build_new:
    xor esi, esi
    jmp l2b_call0
global l2_build_option:function
l2_build_option:
    test rsi, rsi
    jz l2b_bad
    push rdi
    push rsi
    push -1
    mov esi, 1
    jmp l2b_call3
global l2_build_source:function
l2_build_source:
    test rsi, rsi
    jz l2b_bad
    push rdi
    push rsi
    push -1
    push rdx
    push rcx
    mov esi, 2
    mov rdx, rsp
    call l2b_word
    add rsp, 40
    ret
global l2_build_set_timeout:function
l2_build_set_timeout:
    movsxd rsi, esi
    push rdi
    push rsi
    mov esi, 3
    jmp l2b_call2
global l2_build_run:function
l2_build_run:
    push rdi
    mov esi, 4
    jmp l2b_call1
global l2_build_diag_count:function
l2_build_diag_count:
    push rdi
    mov esi, 5
    jmp l2b_call1
global l2_build_diag:function
l2_build_diag:
    test rdx, rdx
    jz l2b_none
    movsxd rsi, esi
    push rdi
    push rsi
    push rdx
    mov esi, 6
    mov rdx, rsp
    call l2b_word
    add rsp, 24
    test rax, rax
    setne al
    movzx eax, al
    ret
global l2_build_output:function
l2_build_output:
    push rdi
    push rsi
    mov esi, 7
    jmp l2b_call2
global l2_build_free:function
l2_build_free:
    push rdi
    mov esi, 8
l2b_call1:
    mov rdx, rsp
    call l2b_word
    add rsp, 8
    ret
l2b_call2:
    mov rdx, rsp
    call l2b_word
    add rsp, 16
    ret
l2b_call3:
    mov rdx, rsp
    call l2b_word
    add rsp, 24
    ret
l2b_call0:
    xor edx, edx
l2b_word:
    lea rdi, [rel w_libbuild]
    mov r8d, 2
    jmp l2s_cword
l2b_bad:
    mov eax, -1
    ret
l2b_none:
    xor eax, eax
    ret

; l2s_build: ( args -- args ) rax the number, the result in rax
global l2s_build:function
l2s_build:
    mov rsi, rax
    mov rdx, r12
    lea rdi, [rel w_libbuild]
    jmp l2s_lcall

section .data
lib_own_cli:
    dq lib_own_l2_cli, 6, l2_cli
    dq lib_own_l2s_build, 9, l2s_build
    dq lib_own_b_new, 12, l2_build_new
    dq lib_own_b_option, 15, l2_build_option
    dq lib_own_b_source, 15, l2_build_source
    dq lib_own_b_timeout, 20, l2_build_set_timeout
    dq lib_own_b_run, 12, l2_build_run
    dq lib_own_b_count, 19, l2_build_diag_count
    dq lib_own_b_diag, 13, l2_build_diag
    dq lib_own_b_output, 15, l2_build_output
    dq lib_own_b_free, 13, l2_build_free
    dq 0
lib_own_l2_cli: db "l2_cli"
lib_own_l2s_build: db "l2s_build"
lib_own_b_new: db "l2_build_new"
lib_own_b_option: db "l2_build_option"
lib_own_b_source: db "l2_build_source"
lib_own_b_timeout: db "l2_build_set_timeout"
lib_own_b_run: db "l2_build_run"
lib_own_b_count: db "l2_build_diag_count"
lib_own_b_diag: db "l2_build_diag"
lib_own_b_output: db "l2_build_output"
lib_own_b_free: db "l2_build_free"
section .text
}
;
