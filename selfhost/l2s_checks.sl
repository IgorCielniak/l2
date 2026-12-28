# Of l2s.sl, the compiler, which imports this file in its place: the run-time checks,
# libraries, --leak-check.

# ---- The run-time checks (--check-rstack, --check-dstack, --stack-guard,
# --crash-handler): its routines

# The program can name the word an address is in (--debug, whose crash
# handler has the table): L2_DEBUG_NAMES is defined then, for except.sl.
[*] -> [* | bool]
word debug-names? opt-debug @ opt-lib @ opt-repl @ or opt-ctmain @ or not and and-if opt-ch @ 0 != end end

# With those names, a call of a word that does not return stays a call
# where a jump would do: the word it is in is on the stack, for a throw's
# report and a backtrace.
[* | entry:Entry] -> [* | bool]
word rc-kept-call?
    debug-names? if Entry.flags@ 0x800000000 band 0 != else drop 0 end
end

# The program's start installs __l2_fault: --crash-handler reports more,
# and an :asm _start sets nothing up.
[*] -> [* | bool]
word fault-line? opt-sg @ opt-ch @ not and opt-lib @ not and own-start @ not and end

[*] -> [*]
word rt-guard-page
    "__l2_guard_page:\n    add rdi, 4095\n    and rdi, -4096\n    mov rsi, 4096\n    xor edx, edx\n    mov rax, 10\n    syscall\n    ret\n" put
end

# Which stack a SIGSEGV is the overflow of: the siginfo in rsi and the
# interrupted state in rdx give 1 in eax (the data stack's), 2 (the return
# stack's), 3 (the native stack's), 4 (the data stack's underflow) or 0
# (another fault).  The nearest of the three stack pointers to the address,
# at most 64 KiB away: so it is right on threads and in coroutines too,
# whose guard pages nothing else knows.  In a C function r12 and r13 are
# C's: they count only when r12 is at the running code's data stack
# (core.sl's TLS_DSTACK, else the thread's header, else the main stack).
[*] -> [*]
word rt-fault-kind
    "__l2_fault_kind:
    xor eax, eax
    cmp dword [rsi + 8], 0
    jle .none
    mov r8, [rsi + 16]
    lea rcx, [rel __tls_main]
    cmp qword [rel l2_tls_on], 0
    je .block
    mov rcx, [gs:8]
.block:
    mov r10, [rcx + 49408]
    mov r11, [rcx + 49416]
    test r11, r11
    jnz .bounds
    lea r10, [rel dstack]
    lea r11, [rel dstack_top]
    cmp qword [rel l2_tls_on], 0
    je .bounds
    mov r10, [gs:32]
    mov r11, [gs:24]
.bounds:
    mov r9, r8
    sub r9, [rdx + 160]
    mov rcx, r9
    neg rcx
    cmovns r9, rcx
    mov eax, 3
    mov rcx, [rdx + 72]
    lea rdi, [r10 - 65536]
    cmp rcx, rdi
    jb .nearest
    lea rdi, [r11 + 65536]
    cmp rcx, rdi
    ja .nearest
    mov rdi, r8
    sub rdi, rcx
    mov rcx, rdi
    neg rcx
    cmovns rdi, rcx
    cmp rdi, r9
    jae .return
    mov r9, rdi
    mov eax, 1
    cmp r8, r11
    jb .return
    mov eax, 4
.return:
    mov rdi, r8
    sub rdi, [rdx + 80]
    mov rcx, rdi
    neg rcx
    cmovns rdi, rcx
    cmp rdi, r9
    jae .nearest
    mov r9, rdi
    mov eax, 2
.nearest:
    xor ecx, ecx
    cmp r9, 65536
    cmovae eax, ecx
.none:
    ret" say
end

# __l2_fault_text's case of the kind: its line (`error: `, the stack's
# overflow, the hint).
[*, stack:ptr, sn:int, hint:ptr, hn:int | kind:int] -> [*]
word fault-case
    let s sn h hn k in
        "    cmp eax, " put k put-dec "\n    jne .not" put k put-dec
        "\n    lea rsi, [rel .text" put k put-dec "]\n    mov edx, " put sn put-dec
        "\n    mov ecx, " put sn hn + 8 + put-dec
        "\n    ret\n.text" put k put-dec ": db \"error: " put s sn put h hn put "\", 10\n.not" put k put-dec ":" say
    end
end

# The line for the kind in eax: at rsi, ecx bytes long (0: none), what
# overflowed 7 bytes in and edx bytes long.
[*] -> [*]
word rt-fault-text
    "__l2_fault_text:" say
    "data stack overflow"
    opt-ch @ if " (a recursion without an end? --stack-size makes the stack larger)" else " (a recursion without an end? --stack-size makes the stack larger, --crash-handler names the words)" end 1 fault-case
    "return stack overflow"
    opt-ch @ if " (a recursion without an end? --rstack-size makes the stack larger)" else " (a recursion without an end? --rstack-size makes the stack larger, --crash-handler names the words)" end 2 fault-case
    "native stack overflow"
    opt-ch @ if " (a recursion without an end? ulimit -s makes the stack larger)" else " (a recursion without an end? ulimit -s makes the stack larger, --crash-handler names the words)" end 3 fault-case
    "data stack underflow"
    " (more taken than there was: --check-dstack names the word)" 4 fault-case
    "    xor edx, edx\n    xor ecx, ecx\n    ret" say
end

# Without --crash-handler (whose own is l2s_crash.sl's): a SIGSEGV that is a
# stack's overflow (the guard pages) gets a line on stderr.  Then, and for any other, the signal again
# with its default action (SA_RESETHAND), from where it was: the process
# ends as it would have, its core as it was.  A C library that has a
# handler of its own by now (--libc) keeps it.
[*] -> [*]
word rt-fault-handler
    "__l2_fault_install:
    sub rsp, 72
    lea rax, [rel __l2_fault]
    mov [rsp], rax
    mov eax, 0x8C000004
    mov [rsp + 8], rax
    lea rax, [rel __l2_fault_restorer]
    mov [rsp + 16], rax
    mov qword [rsp + 24], 0
    mov edi, 11
    mov rsi, rsp
    lea rdx, [rsp + 32]
    mov r10d, 8
    mov eax, 13
    syscall
    cmp qword [rsp + 32], 0
    je .stack
    lea rsi, [rsp + 32]
    xor edx, edx
    mov eax, 13
    syscall
    jmp .done
.stack:
    lea rax, [rel __l2_fault_stack]
    mov [rsp], rax
    mov qword [rsp + 8], 0
    mov qword [rsp + 16], 16384
    mov rdi, rsp
    xor esi, esi
    mov eax, 131
    syscall
.done:
    add rsp, 72
    ret
__l2_fault:
    call __l2_fault_kind
    call __l2_fault_text
    test ecx, ecx
    jz .again
    mov edx, ecx
    mov edi, 2
    mov eax, 1
    syscall
.again:
    mov eax, 39
    syscall
    mov r8, rax
    mov eax, 186
    syscall
    mov rdi, r8
    mov rsi, rax
    mov edx, 11
    mov eax, 234
    syscall
    ret
__l2_fault_restorer:
    mov eax, 15
    syscall" say
end

[*] -> [*]
word rt-dstack-fail
    "__l2_dstack_fail:\n    mov rax, 1\n    mov rdi, 2\n    lea rsi, [rel __l2_dstack_msg]\n    mov rdx, 37\n    syscall\n    pop rsi\n    mov rdx, rsi\n.scan:\n    cmp byte [rdx], 10\n    je .found\n    inc rdx\n    jmp .scan\n.found:\n    sub rdx, rsi\n    inc rdx\n    mov rax, 1\n    mov rdi, 2\n    syscall\n    mov rax, 231\n    mov rdi, 134\n    syscall\n__l2_dstack_msg:\n    db 101, 114, 114, 111, 114, 58, 32, 100, 97, 116, 97, 32, 115, 116, 97, 99, 107, 32, 117, 110, 100, 101, 114, 102, 108, 111, 119, 32, 105, 110, 32, 119, 111, 114, 100, 58, 32\n" put
end

[*] -> [*]
word rt-rstack-fail
    "__rstack_fail:\n    mov rax, 1\n    mov rdi, 2\n    lea rsi, [rel __l2_rstack_msg]\n    mov rdx, 37\n    syscall\n    pop rsi\n    mov rdx, rsi\n.scan:\n    cmp byte [rdx], 10\n    je .found\n    inc rdx\n    jmp .scan\n.found:\n    sub rdx, rsi\n    inc rdx\n    mov rax, 1\n    mov rdi, 2\n    syscall\n    mov rax, 231\n    mov rdi, 134\n    syscall\n__l2_rstack_msg:\n    db 101,114,114,111,114,58,32,114,101,116,117,114,110,32,115,116,97,99,107,32,99,104,97,110,103,101,100,32,98,121,32,119,111,114,100,58,32\n" put
end

# ---- The options for checks at run time and for eval -----------------------

# An option whose value is the next argument (a C string) only when that
# looks like one: --dump-cfg's and --macro-profile's (not an option),
# --ct-profile's (nor a .sl file), -v's (a number).
[*, addr:ptr, n:int | next:ptr] -> [* | bool]
word optional-value?
    let a n nx in
        a n "--dump-cfg" s= a n "--macro-profile" s= or if nx u8@ '-' != ret end
        a n "--ct-profile" s= a n "--time-report" s= or if nx u8@ '-' != nx dup strlen ".sl" has-text? not and ret end
        a n "-v" s= a n "--verbose" s= or if nx dup strlen num-text? ret end
        0
    end
end

# The options that print something and exit win over the rest of the
# command line (whose options are not checked), in this order: --help,
# --version, --explain, --check-integrity, --docs (and --docs-query),
# --clean; found before the others are read, the options' values skipped, the
# first other argument the input.
[*] -> [*]
word print-options
    0 0 0 0 0 0 0 0 0 0 list-make 1
    let help about vers integ docs clean expl query temp input il i in
        while i argc < do
            argv i 8 * + @ dup strlen
            let a n in
                a n "--" s= if
                    argc 1 - i!
                elif a u8@ '-' != n 2 < or if
                    input 0 == if a input! end
                elif a n "-h" s= a n "--help" s= or if
                    # (--help --help: --help's own help)
                    help about 0 == and if a about! end
                    1 help!
                else
                    about 0 == if a about! end
                    a n option-name-len 0
                    let nl v in
                        nl n < a 1 + u8@ '-' == and if a nl + 1 + v! end
                        v 0 == nl n == and if
                            a nl value-option-c? if
                                i 1 + argc < if 1 i+! argv i 8 * + @ v! end
                            elif i 1 + argc < if
                                a nl argv i 1 + 8 * + @ optional-value? if 1 i+! argv i 8 * + @ v! end
                            end
                        end
                        v 0 == nl n < and a 1 + u8@ '-' != and if a 2 + v! end
                        a nl "--version" s= if 1 vers! end
                        a nl "--check-integrity" s= if 1 integ! end
                        a nl "--docs" s= if 1 docs! end
                        a nl "--clean" s= if 1 clean! end
                        v if
                            a nl "--explain" s= if v expl! end
                            a nl "--docs-query" s= if 1 docs! v query! end
                            a nl "--temp-dir" s= if v temp! end
                            a nl "--include" s= a 1 + u8@ 'I' == or if il 1 v dup strlen ct-str list-push end
                        end
                    end
                end
            end
            1 i+!
        end
        help if about if about option-help end usage end
        vers if print-version 0 exit end
        expl if expl dup strlen explain end
        integ if check-integrity end
        docs if
            query dup if dup strlen else 0 end
            input if
                list-make
                dup il input docs-imports
                dup CtList.count@ 0 == if
                    ct-tb-n @
                    let s in
                        "[error] --docs: cannot read " tb-append input dup strlen tb-append '\n' tb-byte
                        2 ct-tb s + ct-tb-n @ s - write-all
                    end
                    1 exit
                end
            else
                stdlib-files
            end
            docs-list
        end
        clean if
            temp if opt-tmp temp ! end
            input clean-temp
        end
    end
end

# An option given on the command line, kept by name: a value after = left out,
# and -oFILE, -IDIR, -DNAME, -lLIB, -LDIR, -vN and -WNAME as -o, -I, -D, -l,
# -L, -v and -W, -Wl,... as -Wl,.
[*, addr:ptr | n:int] -> [*]
word note-option
    opt-given @ 0 == if list-make opt-given swap ! end
    over swap option-name-len
    let a n in opt-given @ 1 a n ct-str list-push end
end

# The length of the option's name (note-option's).
[*, addr:ptr | n:int] -> [* | n:int]
word option-name-len
    let a n in
        a 1 + u8@ '-' == if
            0 while dup n < and-if a over + u8@ '=' != end do 1 + end
            ret
        end
        a n "-Wl," starts_with? if 4 ret end
        n 2 > if "oIDlLvWp" a 1 + u8@ has-byte? if 2 ret end end
        n
    end
end

# Whether the text has the byte.
[*, addr:ptr, n:int | byte:int] -> [* | bool]
word has-byte?
    let a n b in
        0 n for a n r@ - + u8@ b == or end
    end
end

# Whether the option was given (note-option's name).
[*, addr:ptr | n:int] -> [* | bool]
word given?
    let a n in
        opt-given @ 0 == if 0 ret end
        0 opt-given @ CtList.count@ for opt-given @ opt-given @ CtList.count@ r@ - list-text a n s= or end
    end
end

# The artifact asked for, as --artifact names it.
[*] -> [*, addr:ptr | n:int]
word art-text
    art-kind @ 0 == if "exe" ret end
    art-kind @ 1 == if "shared" ret end
    art-kind @ 2 == if "static" ret end
    mod-on @ if "module" else "obj" end
end

# Two options that cannot be given together: the error, exit status 2.
[*, a:ptr, an:int, b:ptr, bn:int, reason:ptr | reason_n:int] -> [*]
word conflict
    let a an b bn r rn in
        2 "[error] " write-all 2 a an write-all 2 " cannot be used with " write-all
        2 b bn write-all 2 ": " write-all 2 r rn write-all 2 "\n" write-all
        2 exit
    end
end

# An option that means nothing with the artifact asked for.
[*, a:ptr, an:int, reason:ptr | reason_n:int] -> [*]
word art-conflict
    ct-tb-n @
    let a an r rn s in
        "--artifact " tb-append art-text tb-append
        a an ct-tb s + ct-tb-n @ s - r rn conflict
    end
end

# --run or --dbg, the first given (0 0 for neither).
[*] -> [*, addr:ptr | n:int]
word run-given
    "--run" given? if "--run" ret end
    "--dbg" given? if "--dbg" ret end
    0 0
end

# --strip or --small, the first given (0 0 for neither).
[*] -> [*, addr:ptr | n:int]
word strip-given
    "--strip" given? if "--strip" ret end
    "--small" given? if "--small" ret end
    0 0
end

[*] -> [* | bool]
word ct-run-given? "--ct-run-main" given? "--script" given? or end

# The ops' places kept, as for --dump-cfg (1), when what is written with
# the code needs them.
[*] -> [*]
word ops-places
    crl-begin
    opt-cov @ opt-annot @ opt-pgo @ or rc-plain? and or opt-ov @ or tc-checks? or opt-cfg @ 0 == and if opt-cfg 2 ! end
end

# Options that contradict each other, or that mean nothing with the
# artifact asked for: an error (exit status 2) for the first one found, in
# the order of the checks here.
[*] -> [*]
word check-option-combinations
    art-kind @ 0 == art-kind @ 2 <
    let isexe islinked in
        "--repl" given? if
            # (the last pushed is checked first)
            "--leak-check" "--script" "--ct-run-main" "--no-artifact" "--check" "--watch" "--artifact" "--dbg"
            "--run" "--emit-tokens" "--emit-ir" "--emit-asm" "-o"
            13 for
                2dup given? if "--repl" 2swap "--repl builds no program" conflict end
                2drop
            end
        end
        "--build" given? if
            "--check" "--leak-check" "--script" "--ct-run-main" "--no-artifact" "--watch" "--artifact"
            "--dbg" "--run" "--emit-tokens" "--emit-ir" "--emit-asm" "-o"
            13 for
                2dup given? if "--build" 2swap "--build builds the script into the cache and runs it" conflict end
                2drop
            end
        end
        strip-given
        let sa sn in
            sn 0 > "--debug" given? and if
                ct-tb-n @
                let s in
                    sa sn tb-append " drops the debug information --debug adds" tb-append
                    sa sn "--debug" ct-tb s + ct-tb-n @ s - conflict
                end
            end
        end
        "--dbg" given? "--run" given? and if "--dbg" "--run" "--dbg runs the program itself, under gdb" conflict end
        run-given
        let ra rn in
            rn 0 > if
                "--emit-asm" given? if ra rn "--emit-asm" "--emit-asm writes the assembly instead of a program" conflict end
                "--emit-ir" given? if ra rn "--emit-ir" "--emit-ir prints the IR instead of building a program" conflict end
                "--emit-tokens" given? if
                    ra rn "--emit-tokens" "--emit-tokens prints the tokens instead of building a program" conflict
                end
                "--leak-check" given? if ra rn "--leak-check" "--leak-check runs the program itself, traced" conflict end
                isexe not if "--run/--dbg are only available when --artifact exe is selected" die-opt end
                "--no-artifact" given? "--check" given? or "--script" given? or if
                    "--run/--dbg are not available with --no-artifact" die-opt
                end
            end
        end
        "--check" given? if
            # (the last pushed is checked first)
            "--watch" "--leak-check" "--script" "--ct-run-main" "--emit-tokens" "--emit-ir" "--emit-asm" "-o"
            8 for
                2dup given? if "--check" 2swap "--check builds and runs nothing" conflict end
                2drop
            end
            "--no-stack-check" given? if
                "--check" "--no-stack-check" "--no-stack-check turns off the stack-effect checks" conflict
            end
            "--no-extern-type-check" given? if
                "--check" "--no-extern-type-check" "--no-extern-type-check turns off the C argument checks" conflict
            end
            "--fast-build" given? if "--check" "--fast-build" "--fast-build turns the checks off" conflict end
        end
        "--libc" given? "--leak-check" given? ct-run-given? or and if
            "--libc cannot be combined with --leak-check or --ct-run-main (they run the program from its own entry point)" die-opt
        end
        ct-run-given? isexe not and if "--ct-run-main requires --artifact exe" die-opt end
        "--coverage" given? isexe not and if
            "--coverage requires --artifact exe (a program's start maps the counters to l2cov.out)" die-opt
        end
        "--profile" given? isexe not and if "--profile" "only a program (--artifact exe) is profiled" art-conflict end
        "--heap-profile" given? if
            isexe not if "--heap-profile" "only a program (--artifact exe) is profiled" art-conflict end
            "--profile" given? if "--heap-profile" "--profile" "each needs the program to itself: build it once with each" conflict end
            mc-on? if "--heap-profile" "--check-memory" "each has the allocators to itself: build it once with each" conflict end
            "--leak-check" given? if "--heap-profile" "--leak-check" "the profile's own memory would be its leak (l2prof --heap --leaks reports what was not freed)" conflict end
        end
        "--leak-check" given? if
            "--profile" given? if "--profile" "--leak-check" "l2prof.out, open while the program runs, would be its leak: build it once with each" conflict end
            "--coverage" given? if "--coverage" "--leak-check" "the counters mapped to l2cov.out would be the program's leak: build it once with each" conflict end
        end
        "--pie" given? isexe not and if
            "--pie" "only a program (--artifact exe) is linked position-independent by it" art-conflict
        end
        islinked not if
            strip-given dup 0 > if "an object or a static library is not linked" art-conflict end 2drop
            "-Wl," "-L" "-l"
            3 for
                2dup given? if "an object or a static library is not linked" art-conflict end
                2drop
            end
            opt-linkf @ if opt-linkf @ dup strlen "an object or a static library is not linked" art-conflict end
        end
        "--ct-argv" given? ct-run-given? not and "--leak-check" given? not and if
            "--ct-argv needs --ct-run-main, --script or --leak-check (the arguments of a program --run runs go after --)" die-opt
        end
        "--c-abi" given? "--sysv-wrappers" given? or isexe and if
            "--c-abi requires --artifact shared, static, obj or module" die-opt
        end
        hd-check-options
        isexe if
            "--extern-runtime" given? if "--extern-runtime" "it is for a library (--artifact shared, static, obj or module)" art-conflict end
            "--library-dce" given? if "--library-dce" "it is for a library (--artifact shared, static, obj or module)" art-conflict end
        end
        "--fast-build" given? opt-olev @ 2 >= and if
            ct-tb-n @
            let s in
                "-O" tb-append opt-olev @ 1 - tb-dec
                "--fast-build" ct-tb s + ct-tb-n @ s - "--fast-build compiles without optimizations" conflict
            end
        end
        "--hot-words" given? if
            "--fast-build" given? if "--hot-words" "--fast-build" "--fast-build does no inlining" conflict end
            opt-olev @ 1 == if "--hot-words" "-O0" "-O0 does no inlining" conflict end
            "--no-auto-inline" given? if
                "--hot-words" "--no-auto-inline" "--no-auto-inline turns inlining off" conflict
            end
        end
        "--o3-fallbacks" given? opt-o3 @ 0 == and if
            "--o3-fallbacks needs -O3, whose words it lists" die-opt
        end
        "--profile-use" given? opt-o3 @ 0 == and if
            "--profile-use needs -O3, whose code it steers" die-opt
        end
        "--profile-layout" given? if
            opt-pgo @ 0 == if "--profile-layout needs --profile-use, whose profile it goes by" die-opt end
            opt-pgo @ 1 PgoFile.layout!
        end
        "--events-stream" given? "--no-events" given? and if
            "--events-stream cannot be combined with --no-events" die-opt
        end
        "--events-stream" given? "--no-events-json" given? and if
            "--events-stream cannot be combined with --no-events-json" die-opt
        end
        "--events-filter" given? "--events-stream" given? not and if "--events-filter needs --events-stream" die-opt end
    end
end

# Not one of the options (L2_COMMAND: the l2 command they were given to).
[*, addr:ptr | n:int] -> [*]
word unknown-option
    "L2_COMMAND" env-value ct-tb-n @
    let a n cmd s in
        cmd if "l2 " tb-append cmd dup strlen tb-append ": " tb-append end
        "unknown option: " tb-append a n tb-append
        a n option-near let b m in
            m if " (did you mean " tb-append b m tb-append "?)" tb-append
            else cmd if " (l2 help options lists them)" else " (l2s --help lists them)" end tb-append end
        end
        ct-tb s + ct-tb-n @ s - die-opt
    end
end

# An option starting with --.
[*, addr:ptr | n:int] -> [*]
word long-option
    let a n in
        a n long-option? not if
            a n unknown-option
        end
    end
end

# An option taking a value (the next argument).
[*, addr:ptr | n:int] -> [* | bool]
word value-option?
    let a n in
        a n "--error-limit" s= a n "--ct-max-depth" s= or
        a n "--macro-expansion-limit" s= or
        a n "--stack-size" s= or a n "--rstack-size" s= or
        a n "--verbose" s= or a n "--temp-dir" s= or a n "--docs-query" s= or
        a n "--ct-break" s= or a n "--ct-control" s= or a n "--hot-words" s= or a n "--backend" s= or
        a n "--profile-use" s= or
        a n "--ct-time-limit" s= or a n "--ct-memory-limit" s= or
        a n "--max-expansions" s= or a n "--explain" s= or a n "--ct-argv" s= or
        a n "--diagnostics-format" s= or
        a n "--events-stream" s= or a n "--events-filter" s= or
        a n "--macro-profile" s= or a n "--linker" s= or
        a n "--time-report-format" s= or a n "--time-report-stacks" s= or
        a n "--emit-model" s= or a n "--emit-header-prefix" s= or
        a n "-p" s= or a n "--plugin" s= or a n "--metaprogram" s= or
    end
end

# An option's count (min 0 or 1), else an error, exit 2.
[*, opt-addr:ptr, opt-n:int, value-addr:ptr, value-n:int | min:int] -> [* | value:int]
word option-count-cli
    tok @ tok-len @
    let oa on va vn lo ot otn in
        tok va ! tok-len vn !
        parse-number
        tok ot ! tok-len otn !
        over lo >= and not if
            drop
            2 "[error] argument " write-all 2 oa on write-all
            lo if 2 ": expected a positive count, got '" write-all
            else 2 ": expected a count of 0 or more, got '" write-all end
            2 va vn write-all 2 "'\n" write-all
            2 exit
        end
    end
end

# Whether the text is one v or more (-vv's after its -).
[*, addr:ptr | n:int] -> [* | bool]
word all-v?
    let a n in
        n 0 > n for a n r@ - + u8@ 'v' == and end
    end
end

# Whether the argument after argv[i] is a number (-v's level).
[* | i:int] -> [* | bool]
word verbose-value?
    1 + dup argc >= if drop 0 ret end
    argv swap 8 * + @ dup strlen num-text?
end

# --profile-use's file (opt-pgo).
struct PgoFile
    field bytes ptr
    field len int
    field layout int        # --profile-layout
end

# An option's value taken.
[*, opt-addr:ptr, opt-n:int, value-addr:ptr | value-n:int] -> [*]
word long-value
    let oa on va vn in
        oa on "--explain" s= if va vn explain end
        oa on "-W" s= if va vn warn-option ret end
        oa on "--diagnostics-format" s= if
            va vn "text" s= if opt-dfmt 0 ! ret end
            va vn "json" s= if opt-dfmt 1 ! ret end
            va vn "sarif" s= if opt-dfmt 2 ! ret end
            2 "[error] argument --diagnostics-format: invalid choice: '" write-all 2 va vn write-all
            2 "' (choose from 'text', 'json', 'sarif')\n" write-all
            2 exit
        end
        oa on "--error-limit" s= if oa on va vn 1 option-count-cli dg-max swap ! ret end
        oa on "--events-stream" s= if evs-pa va ! ret end
        oa on "--emit-model" s= if va pm-path! ret end
        oa on "--emit-header-prefix" s= if va vn hd-set-prefix ret end
        oa on "-p" s= oa on "--plugin" s= or if va vn plg-add ret end
        oa on "--temp-dir" s= if opt-tmp va ! ret end
        oa on "--linker" s= if va vn lk-option ret end
        # (the assembler: nasm, or the own one, oa-step)
        oa on "--backend" s= if
            va vn "nasm" s= if opt-backend 1 ! ret end
            va vn "native" s= if opt-backend 3 ! ret end
            2 "[error] argument --backend: invalid choice: '" write-all 2 va vn write-all
            2 "' (choose from 'nasm', 'native')\n" write-all
            2 exit
        end
        # (-v N: the compile's report on stderr from 1 on; an integer) (-vv,
        # -vvv, -vvvv: the levels 2 to 4)
        oa on "-v" s= oa on "--verbose" s= or if
            va vn all-v? if
                vn 1 +
            else
                tok @ tok-len @
                let ot on2 in
                    tok va ! tok-len vn !
                    parse-number
                    tok ot ! tok-len on2 !
                    not if
                        drop
                        2 "[error] argument -v/--verbose: invalid int value: '" write-all 2 va vn write-all
                        2 "'\n" write-all 2 exit
                    end
                end
            end
            dup 0 < over 4 > or if
                ct-tb-n @
                let lv s in
                    "[error] -v takes a level from 0 to 4 (got " tb-append lv tb-idec ")\n" tb-append
                    2 ct-tb s + ct-tb-n @ s - write-all 2 exit
                end
            end
            opt-verbose swap !
            ret
        end
        # (--docs-query alone: --docs too)
        oa on "--docs-query" s= if docs-option end
        # (the words it lists inlined at their calls when up to 32 ops)
        oa on "--hot-words" s= if
            va file-read over 0 == if
                2 "[error] --hot-words: cannot read " write-all 2 va vn write-all 2 "\n" write-all
                1 exit
            end
            hot-read
            ret
        end
        # (what -O3's build is steered by: see pgo-load)
        oa on "--profile-use" s= if
            va file-read over 0 == if
                2 "[error] --profile-use: cannot read " write-all 2 va vn write-all 2 "\n" write-all
                1 exit
            end
            2dup pgo-header? not if
                2 "[error] --profile-use: " write-all 2 va vn write-all
                2 " is no profile of a program built with -O3 --profile\n" write-all
                1 exit
            end
            PgoFile.size halloc
            let h:PgoFile in 0 h.layout! h.len! h.bytes! opt-pgo h ! end
            ret
        end
        oa on "--ct-break" s= if
            ct-breaks @ 0 == if list-make ct-breaks swap ! end
            ct-breaks @ 1 va vn ct-str list-push ret
        end
        oa on "--ct-control" s= if
            va vn cd-option not if
                2 "[error] argument --ct-control: expected IN,OUT (two descriptors), got '" write-all
                2 va vn write-all 2 "'\n" write-all
                2 exit
            end
            ret
        end
        oa on "--macro-profile" s= if mprof-to va ! mprof-ton vn ! ret end
        oa on "--time-report-format" s= if
            va vn "text" s= if 1 tr-init tr @ 0 TimeState.json! ret end
            va vn "json" s= if 1 tr-init tr @ 1 TimeState.json! ret end
            2 "[error] argument --time-report-format: invalid choice: '" write-all 2 va vn write-all
            2 "' (choose from 'text', 'json')\n" write-all
            2 exit
        end
        oa on "--time-report-stacks" s= if 1 tr-init tr @ va TimeState.stacks_path! ret end
        oa on "--events-filter" s= if evs-fa va ! evs-fn vn ! ret end
        oa on "--ct-max-depth" s= if oa on va vn 1 option-count-cli opt-ctdepth swap ! ret end
        oa on "--max-expansions" s= if oa on va vn 1 option-count-cli exp-budget swap ! ret end
        oa on "--ct-time-limit" s= if oa on va vn 0 option-count-cli 1 + ct-tlim swap ! ret end
        oa on "--ct-memory-limit" s= if oa on va vn 0 option-count-cli 1 + ct-mlim swap ! ret end
        # (checked)
        oa on "--macro-expansion-limit" s= if
            tok @ tok-len @
            let ot on2 in
                tok va ! tok-len vn !
                parse-number
                tok ot ! tok-len on2 !
                not if
                    drop
                    2 "[error] argument --macro-expansion-limit: invalid int value: '" write-all
                    2 va vn write-all 2 "'\n" write-all 2 exit
                end
                dup 1 < if "--macro-expansion-limit must be >= 1" die-opt end
                exp-limit swap !
            end
            ret
        end
        # (checked)
        oa on "--stack-size" s= oa on "--rstack-size" s= or if
            tok @ tok-len @
            let ot on2 in
                tok va ! tok-len vn !
                parse-number
                tok ot ! tok-len on2 !
                not if
                    drop
                    2 "[error] argument " write-all 2 oa on write-all 2 ": invalid int value: '" write-all
                    2 va vn write-all 2 "'\n" write-all 2 exit
                end
                dup 4096 < over 15 band 0 != or if
                    ct-tb-n @
                    let sz s in
                        "[error] a stack size must be a multiple of 16 of at least 4096 (got " tb-append
                        sz tb-idec ")\n" tb-append
                        2 ct-tb s + ct-tb-n @ s - write-all 2 exit
                    end
                end
                oa on "--stack-size" s= if opt-dsz else opt-rsz end swap !
            end
            ret
        end
        # (--verbose and --temp-dir: taken and ignored)
    end
end

# An option starting with -- set, if l2s takes it.
[*, addr:ptr | n:int] -> [* | bool]
word long-option?
    let a n in
        # (--NAME=VALUE: an option taking a value)
        0
        let i in
            while i n < and-if a i + u8@ '=' != end do 1 i+! end
            i n < if
                a i value-option? if
                    a i a i + 1 + n i - 1 - long-value 1 ret
                end
            end
        end
        a n "--version" s= if
            print-version 0 exit
        end
        a n "--check" s= if opt-noart 1 ! lint-on lint-on @ 256 bor ! mu-err 1 ! 1 ret end
        # (--time-report=PATH)
        a n "--time-report=" starts_with? if
            1 tr-init a 14 + u8@ if tr @ a 14 + TimeState.path! end 1 ret
        end
        # (--dump-cfg=FILE; empty: the default path)
        a n "--dump-cfg=" starts_with? if
            opt-cfg 1 ! a 11 + u8@ if cfg-path a 11 + ! end 1 ret
        end
        a n "--emit-header" s= if 1 opt-hdr! 1 ret end
        a n "--emit-header=" starts_with? if
            1 opt-hdr! a 14 + u8@ if a 14 + hd-file! end 1 ret
        end
        a n "--clean" s= if opt-clean 1 ! 1 ret end
        a n "--annotate-asm" s= if opt-annot 1 ! 1 ret end
        a n "--pie" s= if opt-pie 1 ! 1 ret end
        # (and the runtime checks)
        a n "--debug" s= if
            opt-debug 1 ! opt-sg 1 ! opt-ch 1 ! opt-ds 1 ! "__L2_CHECK_DSTACK" add-define 1 ret
        end
        a n "--coverage" s= if ":coverage" plg-add 1 ret end
        # (memcheck.sl's allocators, by the define: see l2s-main)
        a n "--check-memory" s= if "__L2_CHECK_MEMORY" add-define 1 ret end
        a n "--check-memory=full" s= if
            "__L2_CHECK_MEMORY" add-define "__L2_CHECK_MEMORY_FULL" add-define 1 ret
        end
        # (threads.sl's words with threadcheck.sl's checks: see tc-apply)
        a n "--check-threads" s= if tc-options-off "__L2_CHECK_THREADS" add-define 1 opt-tc! 1 ret end
        # (with threadorder.sl's places to change threads instead)
        a n "--check-threads=order" s= if tc-options-off "__L2_ORDER_THREADS" add-define 2 opt-tc! 1 ret end
        a n "--profile" s= if ":profile" plg-add 1 ret end
        # (the define: the allocators' calls of the plugin's hook)
        a n "--heap-profile" s= if "__L2_HEAP_PROFILE" add-define ":heap" plg-add 1 ret end
        a n "--type-info" s= if ":typeinfo" plg-add 1 ret end
        a n "--watch" s= if opt-watch 1 ! 1 ret end
        a n "--repl" s= if opt-repl 1 ! 1 ret end
        a n "--dbg" s= if opt-dbg 1 ! 1 ret end
        a n "--docs" s= if docs-option end
        a n "--libc" s= if opt-libc 1 ! 1 ret end
        a n "--check-integrity" s= if check-integrity end
        a n "--lint" s= if warn-redef 1 ! lint-on 1023 ! lint-ask-all 1 ret end
        a n "--check-references" s= if opt-chkref 1 ! 1 ret end
        a n "--Werror" s= if opt-werror 1 ! 1 ret end
        a n "--no-effects" s= if 2 ef-miss! 1 ret end
        a n "--script" s= if opt-noart 1 ! opt-ctmain 1 ! opt-script 1 ! 1 ret end
        a n "--emit-tokens" s= if opt-tokens 1 ! 1 ret end
        a n "--no-events" s= if events-off 2 ! 1 ret end
        a n "--no-events-json" s= if noev-json 1 ! 1 ret end
        a n "--macro-preview" s= if opt-mprev 1 ! 1 ret end
        a n "--preview" s= if opt-prev 1 ! opt-prev-asked 1 ! 1 ret end
        # (after --small: still --small)
        a n "--strip" s= if opt-strip @ 0 == if opt-strip 1 ! end 1 ret end
        # (--small: --strip, and .data in the file right after the code,
        # the headers in the code's page, as ld -z noseparate-code does)
        a n "--small" s= if opt-strip 2 ! 1 ret end
        a n "--check-rstack" s= if opt-rs 1 ! 1 ret end
        a n "--check-dstack" s= if opt-ds 1 ! "__L2_CHECK_DSTACK" add-define 1 ret end
        a n "--check-overflow" s= if 1 opt-ov! 1 ret end
        a n "--stack-guard" s= if opt-sg 1 ! 1 ret end
        a n "--crash-handler" s= if opt-ch 1 ! 1 ret end
        a n "--source-embed" s= if opt-se 1 ! 1 ret end
        a n "--word-table" s= if opt-wt 1 ! 1 ret end
        a n "--c-abi" s= a n "--sysv-wrappers" s= or if opt-cabi 1 ! 1 ret end
        a n "--no-artifact" s= if opt-noart 1 ! 1 ret end
        a n "--ct-run-main" s= if opt-ctmain 1 ! 1 ret end
        a n "--leak-check" s= if "__L2_LEAK_CHECK" add-define opt-leak 1 ! 1 ret end
        a n "--emit-asm" s= if opt-asm 1 ! 1 ret end
        a n "--run" s= if opt-run 1 ! 1 ret end
        a n "--build" s= if opt-build 1 ! opt-run 1 ! 1 ret end
        a n "--help" s= if usage end
        a n "--no-dce" s= if no-dce 1 ! 1 ret end
        a n "--live" s= if 1 opt-live! 1 ret end
        a n "--library-dce" s= if opt-libdce 1 ! 1 ret end
        a n "--extern-runtime" s= if opt-rtx 1 ! 1 ret end
        a n "--no-cache" s= if
            bc-off 1 ! 1 ret
        end
        a n "--no-auto-inline" s= if opt-noai 1 ! 1 ret end
        # (the peephole stays off too: measured, its smaller code does not
        # pay for its time, the build is no faster with it)
        a n "--fast-build" s= if
            opt-nofx 1 ! opt-noext 1 ! opt-nopass 7 ! opt-o0 1 ! opt-noai 1 ! 1 ret
        end
        a n "--no-loop-unroll" s= if opt-nopass dup @ 1 bor ! 1 ret end
        a n "--no-peephole" s= if opt-nopass dup @ 2 bor ! 1 ret end
        a n "--no-folding" s= if opt-nopass dup @ 4 bor ! 1 ret end
        a n "--no-asm-opt" s= if opt-noasm 1 ! 1 ret end
        a n "--emit-ir" s= if opt-ir 1 ! opt-prev 1 ! 1 ret end
        a n "--emit-effects" s= if opt-eff 1 ! 1 ret end
        a n "--emit-kinds" s= if opt-eff 2 ! 1 ret end
        a n "--emit-types" s= if opt-eff 4 ! 1 ret end
        a n "--emit-structs" s= if opt-eff 3 ! 1 ret end
        a n "--ir-report" s= if opt-irrep dup @ 1 bor ! 1 ret end
        a n "--o3-fallbacks" s= if opt-irrep dup @ 2 bor ! 1 ret end
        # (read by the checks of the options together)
        a n "--profile-layout" s= if 1 ret end
        a n "--dump-ir" s= if opt-irdump 1 ! 1 ret end
        a n "--no-string-dedup" s= if opt-nodedup 1 ! 1 ret end
        # (and no build cache)
        a n "--force" s= if
            opt-force 1 ! bc-off 1 ! 1 ret
        end
        a n "--align" s= if opt-align 1 ! 1 ret end
        a n "--no-gs" s= if gs-st 0 ! 1 ret end
        a n "--no-stack-check" s= if opt-nofx 1 ! 1 ret end
        a n "--no-extern-type-check" s= if opt-noext 1 ! 1 ret end
        0
    end
end

# The text starts with p.
[*, addr:ptr, n:int, p-addr:ptr | p-n:int] -> [* | bool]
word text-starts?
    let a n pa pn in
        pn n > if
            0 ret
        end
        a pn pa pn s=
    end
end

# The checks at a word's start and its returns.

# A word's checks on entry (its label written; kw-addr is where
# its name is in the source).
[* | entry:Entry] -> [*]
word checks-enter
    let e:Entry in
        e.name@ e.name_len@ "_start" s= if
            ret
        end
        # (-O3's: written with its code, see ssa-chk-enter)
        ssa-chk? rc? and if ret end
        # (--debug: the checks belong to the body's first line: a debugger's
        # breakpoint on the word stops in its source)
        opt-debug @ opt-rs @ opt-ds @ or and obuf @ code == and file @ 0 != and if
            lex-keep
            let st in
                token
                dw-start
                st lex-back
            end
        end
        opt-rs @ if
            # (an R: effect written with `...`: not known, not checked)
            e fx-rdecl
            fx-rok @ fx-rkn @ not and not if
                rs-net fx-rok @ if fx-rout @ fx-rin @ - else 0 end !
                rs-at on @ !
                "    push r13" put
                # (what its R: effect leaves, or takes, the return stack
                # expected at its returns: r13 is lower by what it leaves;
                # without one, room for an R: effect declared after the
                # code, see rsw-patch)
                rs-net @ 0 > if nl "    sub qword [rsp], " put rs-net @ 8 * put-dec end
                rs-net @ 0 < if nl "    add qword [rsp], " put 0 rs-net @ - 8 * put-dec end
                rs-net @ 0 == if " ;" put 27 for 32 emit end end
                nl
                rs-on 1 !
                rs-lab new-label !
            end
        end
        opt-ds @ if
            last-entry @ lw-rec Def.effect@ ef-ready dup if Effect.needs@ end
            dup 0 > if
                "    lea rax, [r12 + " put 8 * 1 - put-dec "]" say
            else
                drop "    lea rax, [r12 - 1]" say
            end
            "    lea rcx, [rel dstack_top]" say
            "    sub rax, rcx" say
            # (the program's data stack's size, defined after the code;
            # compile-time code's its own)
            "    cmp rax, " put
            obuf @ code == if opt-dsz @ dup 0 == if drop 65536 end else 8388608 end put-dec nl
            ds-lab new-label !
            "    jb L2DS" put ds-lab @ put-dec nl
            ds-on 1 !
        end
    end
end

# The end of the output's line at pos: its newline, or the text's end.
[* | pos:int] -> [* | end:int]
word tl-eol
    begin
        dup on @ >= if ret end
        obuf @ over + u8@ '\n' == if ret end
        1 +
    again
end

# Past the blanks at pos, on its line.
[* | pos:int] -> [* | pos:int]
word tl-skip
    begin
        dup on @ >= if ret end
        obuf @ over + u8@ is? [' ' | 9] not if ret end
        1 +
    again
end

# Where the output's text from from has the line `NAME:` (the name at
# addr): the start of the line after it, or -1.
[*, from:int, addr:ptr | n:int] -> [* | pos:int]
word tl-label
    let from a n in
        from
        begin
            dup on @ >= if drop -1 ret end
            dup tl-skip over tl-eol
            let p e in
                e p - n 1 + == if
                    obuf @ p + n a n s= obuf @ p + n + u8@ ':' == and if
                        drop e 1 + ret
                    end
                end
                drop e 1 +
            end
        again
    end
end

# Whether the word's code from pos (a line's start; the word's text from
# from) returns before it does anything: labels, %line lines and comments,
# then its end or a ret, through jumps to its labels (a call right before it
# is in tail position).
[*, from:int | pos:int] -> [* | bool]
word tl-tail?
    0 let from pos hops in
        begin
            pos on @ >= if 1 ret end
            pos tl-skip pos tl-eol
            let p e in
                e p - obuf @ p +
                let n a in
                    n 3 == if a 3 "ret" s= if 1 ret end end
                    n 4 > and-if a 4 "jmp " s= end if
                        hops 64 > if 0 ret end
                        1 hops+!
                        from a 4 + n 4 - tl-label
                        dup 0 < if drop 0 ret end
                        pos!
                    else
                        n 0 == or-if a u8@ is? ['%' | ';'] end
                        n 0 > if a n + 1 - u8@ ':' == or end
                        not if 0 ret end
                        e 1 + pos!
                    end
                end
            end
        again
    end
end

# A word's code in a build not plain (its text in the output from from,
# written from its ops): a call of a word in tail position a jump (a return
# that checks the return stack is no tail position; not under --leak-check,
# whose report names the words on the way, nor --annot, nor with
# ct-program-call-lines).
[* | from:int] -> [*]
word tail-jumps
    opt-leak @ opt-annot @ 7 band or opt-prof @ 2 band or if drop ret end
    let from in
        from
        let pos in
            while pos on @ < do
                pos tl-eol pos tl-skip
                let e p in
                    e p - 7 > and-if obuf @ p + 7 "call w_" s= end if
                        from e 1 + tl-tail? if
                            "jmp " drop obuf @ p + 4 copy-bytes
                        end
                    end
                    e 1 + pos!
                end
            end
        end
    end
end

# A return from the word (with --check-rstack, its return stack checked).
[*] -> [*]
word checks-ret
    rs-on @ 1 == if
        "    cmp r13, [rsp]" say
        "    jne L2RS" put rs-lab @ put-dec nl
        "    lea rsp, [rsp + 8]" say
    end
end

# The code of a word with a return stack check (rsw-tab).
struct RstackCode
    field entry Entry*      # (0: its checks are comments)
    field buf ptr           # the output it is in
    field at int            # its start and end there
    field end int
end

# The word's code (from rs-at to here) noted as one with a return stack
# check.
[* | entry:Entry] -> [*]
word rsw-add
    rsw-n @ rsw-cap @ >= if
        rsw-cap @ 2 * 64 max
        let c in rsw-tab rsw-tab @ c RstackCode.size * hrealloc ! rsw-cap c ! end
    end
    rsw-tab @ rsw-n @ RstackCode.[]
    let e r:RstackCode in
        e r.entry! obuf @ r.buf! rs-at @ r.at! on @ r.end!
        rsw-n rsw-n @ 1 + !
    end
end

# An R: effect declared after the word's code was written (l2s writes as it
# reads): the adjustment it makes written in the room its prologue has; one
# that is not known makes the prologue and the checks at its returns
# comments.
[*, entry:Entry, net:int | known:bool] -> [*]
word rsw-patch
    let e net known in
        rsw-n @ for
            rsw-tab @ rsw-n @ r@ - RstackCode.[]
            let r:RstackCode in
                r.entry@ e == if
                    r.buf@ r.at@ r.end@
                    let b p stop in
                        # (the room written again: an effect declared again
                        # replaces the one before)
                        known if
                            obuf @ on @
                            let ob o in
                                obuf b ! on p 12 + !
                                net 0 > if "\n    sub qword [rsp], " put net 8 * put-dec end
                                net 0 < if "\n    add qword [rsp], " put 0 net - 8 * put-dec end
                                net 0 == if " ;" put end
                                while on @ p 41 + < do 32 emit end
                                obuf ob ! on o !
                            end
                        else
                            # ("    push r13")
                            b p + u8@ 32 == if b p + ';' u8! end
                            while p stop < do
                                stop p - 18 >= and-if b p + 18 "    cmp r13, [rsp]" s= end if
                                    # (the cmp, the jne and the lea after it)
                                    3 for
                                        b p + ';' u8!
                                        while p stop < and-if b p + u8@ '\n' != end do 1 p+! end
                                        1 p+!
                                    end
                                else
                                    while p stop < and-if b p + u8@ '\n' != end do 1 p+! end
                                    1 p+!
                                end
                            end
                        end
                    end
                    known not if 0 r.entry! end
                end
            end
        end
    end
end

# After the word: where its failed checks go.
[* | entry:Entry] -> [*]
word checks-leave
    let e in
        rs-on @ 1 == rs-net @ 0 == and obuf @ code == and if e rsw-add end
        rs-on @ if
            "L2RS" put rs-lab @ put-dec ":" say
            "    call __rstack_fail" say
            e put-name-db
            rs-on 0 ! rs-used 1 !
        end
        ds-on @ if
            "L2DS" put ds-lab @ put-dec ":" say
            "    call __l2_dstack_fail" say
            e put-name-db
            ds-on 0 !
        end
    end
end

# "db" the name's bytes and 10.
[* | entry:Entry] -> [*]
word put-name-db
    "    db " put
    dup Entry.name@ swap Entry.name_len@
    let a n in
        n for
            a n + r@ - u8@ put-dec "," put
        end
    end
    "10" say
end

# The routines of the checks, in the program's text.
[*] -> [*]
word put-check-routines
    ov-reports
    tc-tables
    rs-used @ if
        rt-rstack-fail
    end
    mc-on? tc-checks? or opt-lib @ not and if put-mc-exit end
    mc-on? opt-lib @ not and if put-mc-c end
    opt-cov @ if cov-places end
    # (a library's words check their stacks too; the rest is a program's)
    opt-lib @ if
        opt-ds @ if
            rt-dstack-fail
        end
        ssa-chk-stubs
        ret
    end
    opt-sg @ if
        rt-guard-page
    end
    opt-ds @ if
        rt-dstack-fail
    end
    fault-line? if rt-fault-handler end
    opt-ch @ if rt-crash-install rt-crash-handler end
    fault-line? opt-ch @ or if rt-fault-kind rt-fault-text end
    opt-sg @ opt-ch @ or opt-ds @ or opt-prof @ or if
        "__l2_text_end:" say
    end
    ssa-chk-stubs
    # (what --check-memory's walk goes past: stdlib/memcheck.sl's _mc_chain)
    mc-on? if "__l2_checks_end:" say end
end

[* | entry:Entry] -> [*]
word put-start-call "    call " put dup Entry.name@ swap Entry.name_len@ put-name nl end

# At the start: the guard pages and the crash handler installed.
[*] -> [*]
word put-start-checks
    opt-sg @ if
        "    lea rdi, [rel dstack_guard]" say
        "    call __l2_guard_page" say
        "    lea rdi, [rel rstack_guard]" say
        "    call __l2_guard_page" say
    end
    opt-ch @ if "    call __l2_install_crash_handler" say end
    fault-line? if "    call __l2_fault_install" say end
    &put-start-call each-start
    mc-on? if
        "_mc_start" find-name
        let e in
            e if "    call " put e Entry.name@ e Entry.name_len@ put-name nl end
        end
    end
end

# The bytes of the points' room (whole pages; one point more for those of
# the words main does not reach).
[*] -> [* | n:int]
word cov-size cv-kept @ 1 + pt-size @ * 4095 + 4096 / 1 max 4096 * end

# Each point's number: in order, those of the words main reaches (the
# others, which ct-program-points leaves out, share the number after them).
[*] -> [*]
word cov-number
    pt-numbered @ if ret end
    pt-numbered 1 !
    mark-reached
    # (the points in their keys' order: an insertion sort, as only a
    # match's guards are out of it)
    cv-n @ 1 max 8 * ct-alloc cv-ord swap !
    0
    let i in
        while i cv-n @ < do
            i
            let j in
                while j 0 > and-if
                    cv-tab @ cv-ord @ j 1 - 8 * + @ CoverPoint.[] CoverPoint.key@
                    cv-tab @ i CoverPoint.[] CoverPoint.key@ >
                end do
                    cv-ord @ j 8 * + cv-ord @ j 1 - 8 * + @ !
                    -1 j+!
                end
                cv-ord @ j 8 * + i !
            end
            1 i+!
        end
    end
    0
    let k in
        cv-n @ for
            cv-tab @ cv-ord @ cv-n @ r@ - 8 * + @ CoverPoint.[]
            let t:CoverPoint in
                t.entry@ dict - Entry.size / reached + u8@ if
                    k t.key! 1 k+!
                else
                    -1 t.key!
                end
            end
        end
        cv-kept k !
    end
end

# The points' numbers in the program's text.
[*] -> [*]
word cov-places
    cov-number
    cv-n @ for
        cv-n @ r@ -
        let i in
            "__l2_cv" put i put-dec " equ " put
            cv-tab @ i CoverPoint.[] CoverPoint.key@ dup 0 < if drop cv-kept @ end put-dec nl
        end
    end
    "__l2_points_size equ " put cov-size put-dec nl
end

# The text of the label written for the definition.
[* | entry:Entry] -> [*, addr:ptr | n:int]
word label-text
    obuf @ swap Entry.label@ +
    0
    let p n in
        while p n + u8@ ':' != do
            1 n+!
        end
        p n
    end
end

# The entries with code (their labels written), in the order of
# their code.
[*] -> [*, arr:ptr | n:int]
word coded-entries
    nwords @ 8 * ct-alloc 0
    let arr n in
        nwords @ for
            dict nwords @ r@ - Entry.[]
            dup Entry.label@ 0 >= if
                arr n 8 * + swap !
                1 n+!
            else
                drop
            end
        end
        # (their code's order is their labels' order in the output)
        1
        let i in
            while i n < do
                i
                let j in
                    while j 0 > and-if arr j 1 - 8 * + @ Entry.label@ arr j 8 * + @ Entry.label@ > end do
                        arr j 1 - 8 * + @ arr j 8 * + @
                        arr j 1 - 8 * + swap ! arr j 8 * + swap !
                        -1 j+!
                    end
                end
                1 i+!
            end
        end
        arr n
    end
end

[*] -> [* | p:ptr:rax]
inline :asm crash-rpos { lea rax, [rel l2s_vars + 0x40d8] } ;      # where each definition's -O3 register body's
                                        # label (wr_) is (-1: none; by
                                        # entry; 0: none recorded)
[*] -> [* | p:ptr:rax]
inline :asm crash-rcap { lea rax, [rel l2s_vars + 0x40e0] } ;      # its cells
[*] -> [* | p:ptr:rax]
inline :asm lbl-ren { lea rax, [rel l2s_vars + 0x40e8] } ;        # l2s's label ids written with a suffix
[*] -> [* | p:ptr:rax]
inline :asm lbl-ren-n { lea rax, [rel l2s_vars + 0x40f0] } ;      # (label-renamed?): how many, the room
[*] -> [* | p:ptr:rax]
inline :asm lbl-ren-c { lea rax, [rel l2s_vars + 0x40f8] } ;

# The definition's register body's label at pos (--crash-handler: the
# crash handler names the words it runs in by their labels, wr_ too).
[*, entry:Entry | pos:int] -> [*]
word crash-rpos!
    opt-ch @ not if 2drop ret end
    swap dict - Entry.size /
    let pos i in
        i crash-rcap @ >= if
            i 1 + nwords @ 1 + max 2 *
            let cap in
                crash-rpos @ if crash-rpos @ cap 8 * hrealloc else cap 8 * halloc end
                crash-rpos swap !
                crash-rpos @ crash-rcap @ 8 * + cap crash-rcap @ - 8 * 255 memset_bytes
                crash-rcap cap !
            end
        end
        crash-rpos @ i 8 * + pos !
    end
end

# None recorded (a build begins).
[*] -> [*]
word crash-rpos-reset
    crash-rpos @ if crash-rpos @ hfree end
    crash-rpos 0 ! crash-rcap 0 !
end

# The label at pos in the output.
[* | pos:int] -> [*, a:any | n:int]
word pos-label-text
    obuf @ swap +
    0
    let p n in
        while p n + u8@ ':' != do
            1 n+!
        end
        p n
    end
end

# A row of the crash handler's table: a place of code.
struct CrashRow
    field at int            # the label's place in the output
    field entry Entry*
    field body int          # it is a register body's (wr_)
end

# The crash handler's messages and its table of the words' code
# (their labels, in order, and names).
[*] -> [*]
word put-crash-data
    rt-crash-messages
    coded-entries
    0
    let arr n0 n in
        # (the rows: a label's place, its entry, 1 a register body's (wr_);
        # _start is last, its own)
        n0 crash-rcap @ + 1 + CrashRow.size * halloc
        let rows:CrashRow in
            n0 for
                arr n0 r@ - 8 * + @
                let e:Entry in
                    e.name@ e.name_len@ "_start" s= not if
                        rows n CrashRow.[] let r:CrashRow in e.label@ r.at! e r.entry! 0 r.body! end
                        1 n+!
                    end
                end
            end
            0
            let i in
                while i crash-rcap @ < do
                    crash-rpos @ i 8 * + @ dup 0 >= if
                        rows n CrashRow.[] let r:CrashRow in r.at! dict i Entry.[] r.entry! 1 r.body! end
                        1 n+!
                    else
                        drop
                    end
                    1 i+!
                end
            end
            # (in their code's order)
            1
            let i in
                while i n < do
                    i
                    let j in
                        while j 0 > and-if rows j 1 - CrashRow.[] CrashRow.at@ rows j CrashRow.[] CrashRow.at@ > end do
                            rows j 1 - CrashRow.[]
                            let x in
                                0
                                let k in
                                    while k CrashRow.size < do
                                        x k + @ x k + CrashRow.size + @
                                        let u v in
                                            x k + v !
                                            x k + CrashRow.size + u !
                                        end
                                        8 k+!
                                    end
                                end
                            end
                            -1 j+!
                        end
                    end
                    1 i+!
                end
            end
            "align 8\n__l2_crash_words:" say
            # (--libc: libc's start, none of the program's; a library has none
            # either)
            "    dq " put n opt-libc @ opt-lib @ or not + put-dec nl
            n crl-defs-begin
            n for
                n r@ -
                let i in
                    rows i CrashRow.[]
                    let r:CrashRow in
                        i r.entry@ crl-def
                        "    dq " put
                        r.body@ if r.at@ pos-label-text else r.entry@ label-text end put
                        ", __l2_crash_n" put i put-dec
                        ", " put r.entry@ Entry.name_len@ put-dec nl
                    end
                end
            end
            opt-libc @ opt-lib @ or not if "    dq _start, __l2_crash_n" put n put-dec ", 6" say end
            n for
                n r@ -
                let i in
                    "__l2_crash_n" put i put-dec ": " put
                    rows i CrashRow.[] CrashRow.entry@ dup Entry.name@ swap Entry.name_len@ put-db-bytes
                end
            end
            opt-libc @ opt-lib @ or not if "__l2_crash_n" put n put-dec ": " put "_start" put-db-bytes end
            rows hfree
        end
    end
    crash-rpos-reset
end

# Compile-time code's bss text.  --stack-guard with a layout it replaced:
# the guard regions below the standard stacks it holds, and on their own
# when it has neither those stacks nor guards of its own (the code names
# them).
[*] -> [*]
word put-ct-bss
    ct-bss ct-bss-n @
    let a n in
        bss-set @ opt-sg @ and opt-lib @ not and not if a n 1 put-data ret end
        0 0 0 0
        let dg rg pass p in
            2 for
                a p!
                while p a n + < do
                    p a n + p - bss-line-len
                    let k in
                        pass 0 == if
                            p k trim-blanks
                            let t tn in
                                tn 13 >= if
                                    t 13 "dstack_guard:" s= if 1 dg! end
                                    t 13 "rstack_guard:" s= if 1 rg! end
                                end
                            end
                        else
                            dg 0 == p k "dstack: resb DSTK_BYTES" s= and if
                                "dstack_guard: resb 8192" say 1 dg!
                            end
                            rg 0 == p k "rstack: resb RSTK_BYTES" s= and if
                                "resb 4096\nrstack_guard: resb 8192" say 1 rg!
                            end
                            p k put
                            p k + a n + < if nl end
                        end
                        k 1 + p+!
                    end
                end
                1 pass!
            end
            dg 0 == if "dstack_guard: resb 8192" say end
            rg 0 == if "rstack_guard: resb 8192" say end
        end
    end
end

# The bytes before the first newline (or all n).
[*, addr:ptr | n:int] -> [* | k:int]
word bss-line-len
    0
    let a n k in
        while k n < and-if a k + u8@ '\n' != end do 1 k+! end
        k
    end
end

# "db" the bytes.
[*, addr:ptr | n:int] -> [*]
word put-db-bytes
    "db " put
    let a n in
        n for
            a n + r@ - u8@ put-dec
            r@ 1 > if
                ", " put
            end
        end
    end
    nl
end

[*] -> [* | p:ptr:rax]
inline :asm le-start { lea rax, [rel l2s_vars + 0x1e38] } ;    # live-entries takes _start too (--source-embed's catalog)

# The name of the entry at x before that of the one at y or the same.
[*, x:ptr | y:ptr] -> [* | bool]
word entry-name<=
    @ dup Entry.name@ swap Entry.name_len@ rot @ dup Entry.name@ swap Entry.name_len@ text< not
end

# The definitions in force (one of each name, not _start unless
# le-start), by name.
[*] -> [*, arr:ptr | n:int]
word live-entries
    nwords @ 8 * ct-alloc 0
    let arr n in
        nwords @ for
            dict nwords @ r@ - Entry.[]
            let e in
                e Entry.seen@ e Entry.name@ e Entry.name_len@ "_start" s= not le-start @ or and if
                    arr n 8 * + e !
                    1 n+!
                end
            end
        end
        arr n 8 &entry-name<= np-msort
        # (one of each name)
        0 0
        let i k in
            while i n < do
                k 0 == or-if
                    arr k 1 - 8 * + @ dup Entry.name@ swap Entry.name_len@ arr i 8 * + @ dup Entry.name@ swap Entry.name_len@ s= not
                end
                if
                    arr k 8 * + arr i 8 * + @ !
                    1 k+!
                end
                1 i+!
            end
            arr k
        end
    end
end

# Those of them with code (not the copies of a word for one quotation or
# word, "NAME[quot_N]" and "NAME[&WORD]": no program can name them).
[*] -> [*, arr:ptr | n:int]
word coded-live
    live-entries
    0
    let arr n k in
        n for
            arr n r@ - 8 * + @
            let e:Entry in
                e.label@ 0 >= e.flags@ 0x20000000000000 band 0 == and if
                    arr k 8 * + e !
                    1 k+!
                end
            end
        end
        arr k
    end
end

# l2_word_table: the count, then (name, its length, its code) by name.
[*] -> [*]
word put-word-table
    coded-live
    let arr n in
        "global l2_word_table:data" say
        "align 8" say
        "l2_word_table:" say
        "    dq " put n put-dec nl
        n for
            n r@ -
            let i in
                "    dq l2_wtab_name_" put i put-dec ", " put arr i 8 * + @ Entry.name_len@ put-dec
                # (--live: the word's cell, not its code as it is now)
                ", " put arr i 8 * + @ dup label-text drop u8@ 'v' == if
                    "w_" put label-text 2 - swap 2 + swap
                else label-text end put nl
            end
        end
        n for
            n r@ -
            let i in
                "l2_wtab_name_" put i put-dec ": " put
                arr i 8 * + @ dup Entry.name@ swap Entry.name_len@ put-db-bytes0
            end
        end
    end
end

# "db" the bytes and 0.
[*, addr:ptr | n:int] -> [*]
word put-db-bytes0
    "db " put
    let a n in
        n for
            a n + r@ - u8@ put-dec ", " put
        end
    end
    "0" say
end

# The catalog's source of a definition: of l2s's own syscall (the first
# entry, which has none), a cimport's syscall kept under it.
[* | entry:Entry] -> [* | str:StrRec]
word cat-source
    dup def-source dup if nip ret end
    drop
    dict != if 0 ret end
    1
    let i in
        while i nwords @ < do
            dict i Entry.[]
            let e in
                e Entry.name@ e Entry.name_len@ "syscall" s= if
                    e def-source dup if ret end drop
                end
            end
            1 i+!
        end
        0
    end
end

# --source-embed: the input's text (l2_source_embed) and the catalog of
# the definitions' sources (l2_source_catalog).
[*] -> [*]
word put-source-embed
    "section .data" say
    "global l2_source_embed:data" say
    "global l2_source_embed_len:data" say
    "align 8" say
    "l2_source_embed:" say
    input-file
    dup File.start@ swap File.end@ over -
    let a n in
        0
        let i in
            while i n <= do
                "    db " put
                i
                let k in
                    while k i 16 + < k n <= and do
                        k i > if ", " put end
                        "0x" put
                        k n < if a k + u8@ else 0 end
                        dup 4 shr hex_char emit 15 band hex_char emit
                        1 k+!
                    end
                end
                nl
                16 i+!
            end
        end
        "align 8" say
        "l2_source_embed_len:" say
        "    dq " put n put-dec nl
    end
    le-start 1 ! live-entries le-start 0 !
    let arr n in
        n 8 * ct-alloc 0
        let srcs k in
            n for
                arr n r@ - 8 * + @
                # (a const never used is not registered: no word)
                dup Entry.kind@ 1 == over Entry.flags@ 0x40000 band 0 == and if 0 else dup cat-source end
                dup if
                    srcs k 8 * + swap !
                    arr k 8 * + swap !
                    1 k+!
                else
                    drop drop
                end
            end
            "global l2_source_catalog:data" say
            "align 8" say
            "l2_source_catalog:" say
            "    dq " put k put-dec nl
            k for
                k r@ -
                let i in
                    "    dq l2_srccat_name_" put i put-dec ", " put arr i 8 * + @ Entry.name_len@ put-dec
                    ", l2_srccat_src_" put i put-dec ", " put srcs i 8 * + @ @ put-dec nl
                end
            end
            k for
                k r@ -
                let i in
                    "l2_srccat_name_" put i put-dec ":" say
                    arr i 8 * + @ dup Entry.name@ swap Entry.name_len@ put-db32
                    "l2_srccat_src_" put i put-dec ":" say
                    srcs i 8 * + @ str-text put-db32
                end
            end
        end
    end
end

# The bytes and 0, 32 to a "db" line.
[*, addr:ptr | n:int] -> [*]
word put-db32
    let a n in
        0
        let i in
            while i n <= do
                "    db " put
                i
                let k in
                    while k i 32 + < k n <= and do
                        k i > if ", " put end
                        k n < if a k + u8@ else 0 end put-dec
                        1 k+!
                    end
                end
                nl
                32 i+!
            end
        end
    end
end

# ---- Libraries (--artifact other than exe, --c-abi) ----------------------

# --artifact's kind (a library unless exe).
[*, addr:ptr | n:int] -> [*]
word set-artifact
    let a n in
        a n "exe" s= if
            opt-lib 0 ! art-kind 0 ! ret
        end
        a n "shared" s= if
            opt-lib 1 ! art-kind 1 ! ret
        end
        a n "static" s= if
            opt-lib 1 ! art-kind 2 ! ret
        end
        a n "obj" s= if
            opt-lib 1 ! art-kind 3 ! ret
        end
        # (a module: an object whose runtime data is the program's)
        a n "module" s= if
            opt-lib 1 ! art-kind 3 ! mod-on 1 ! opt-rtx 1 ! ret
        end
        # (a usage error: the value given, exit status 2)
        2 "[error] --artifact must be exe, shared, static, obj or module (got '" write-all
        2 a n write-all 2 "')\n" write-all
        2 exit
    end
end

# The name as C takes it (a character it does not take
# as _, and _ before a leading digit), in the pool.
[*, addr:ptr | n:int] -> [*, addr:ptr | n:int]
word c-abi-name
    pool-free @
    let a n start in
        n 0 > and-if a u8@ is? ['0'..'9'] end if
            '_' pool-byte
        end
        n for
            a n + r@ - u8@
            dup c-ident-char? not if
                drop '_'
            end
            pool-byte
        end
        start pool-free @ start -
    end
end

[* | c:int] -> [* | bool]
word c-ident-char?
    is? ['a'..'z' | 'A'..'Z' | '0'..'9' | '_']
end

# The words a library exports, in the order of their code: the
# definitions in force with code (an inline one only if preserved), not
# immediate.
[*] -> [*, arr:ptr | n:int]
word exported-entries
    coded-entries
    0
    let arr n0 n in
        n0 for
            arr n0 r@ - 8 * + @
            let e:Entry in
                e.seen@
                e.flags@ 1 band not and
                e.kind@ 2 != e.flags@ 128 band not and e.flags@ 512 band or and
                e.kind@ 6 != and
                # (an immediate word read again as a runtime word: it gets no
                # wrapper)
                dup if e imm-reread? not and end
                if
                    arr n 8 * + e !
                    1 n+!
                end
            end
        end
        arr n
    end
end

# The definition is an immediate word's, read again for a library
# (lib-reread): an immediate definition of its name is there too.
[* | entry:Entry] -> [* | bool]
word imm-reread?
    dup Entry.name@ over Entry.name_len@ bucket @
    let e:Entry o:Entry in
        while o 0 != do
            o e != o.name@ o.name_len@ e.name@ e.name_len@ s= and
            o.flags@ 1 band 0 != and o.kind@ 6 == and if
                1 ret
            end
            o.next@ o!
        end
        0
    end
end

# The SysV wrapper of each exported word, l2_NAME(argc, ...), and their C
# declarations (for the header).
[*] -> [*]
word put-sysv-wrappers
    exported-entries
    let arr n in
        n 0 == if
            ret
        end
        # (each name as C takes it)
        n Text.size * ct-alloc
        let base:Text in
            n for
                n r@ -
                let i in
                    arr i 8 * + @ dup Entry.name@ swap Entry.name_len@ c-abi-name
                    base i Text.[] swap Text.len! base i Text.[] swap Text.at!
                end
            end
            n Text.size * ct-alloc 0 hdr-n 0 !
            let names:Text nn in
                "" say
                "; -----------------------------------------------------------------------------" say
                "; SysV C ABI Wrappers" say
                "; -----------------------------------------------------------------------------" say
                0
                let i in
                    while i n < do
                        base i Text.[] dup Text.at@ swap Text.len@
                        0
                        let ba bn same in
                            n for
                                base n r@ - Text.[] dup Text.at@ swap Text.len@ ba bn s= if
                                    1 same+!
                                end
                            end
                            same 1 > if
                                # (the name with its word's bytes in hex)
                                pool-free @
                                ba bn pool-append "__" pool-str
                                arr i 8 * + @ dup Entry.name@ swap Entry.name_len@
                                let wa wn in
                                    wn for
                                        wa wn + r@ - u8@
                                        dup 4 shr hex_char pool-byte 15 band hex_char pool-byte
                                    end
                                end
                                pool-free @ over -
                                let ca cn in
                                    while
                                        ca cn names nn name-in?
                                        ca cn base n name-in? or
                                    do
                                        '_' pool-byte 1 cn+!
                                    end
                                    ca cn
                                end
                            else
                                ba bn names nn name-in? if
                                    "a SysV wrapper's name collides with another's" l2s-die
                                end
                                ba bn
                            end
                        end
                        let ca cn in
                            names nn Text.[] ca Text.at! names nn Text.[] cn Text.len!
                            1 nn+!
                            arr i 8 * + @ ca cn put-sysv-wrapper
                        end
                        1 i+!
                    end
                end
                hdr-names names !
                hdr-n nn !
            end
        end
    end
end

# The name is one of the k (address, length) pairs.
[*, addr:ptr, n:int, arr:Text | k:int] -> [* | bool]
word name-in?
    let a n arr k in
        k for
            arr k r@ - Text.[] dup Text.at@ swap Text.len@ a n s= if
                1 ret
            end
        end
        0
    end
end

# l2_NAME: the arguments pushed, the word called, its top
# returned.
[*, entry:Entry, addr:ptr | n:int] -> [*]
word put-sysv-wrapper
    let e ca cn in
        "global l2_" put ca cn put ":function" say
        "l2_" put ca cn put ":" say
        "    push rbp" say
        "    mov rbp, rsp" say
        "    push rbx" say
        "    push r12" say
        "    push r13" say
        "    sub rsp, 72" say
        "    mov [rbp - 96], r14" say
        "    mov [rbp - 88], r15" say
        "    mov [rbp - 80], rdi" say
        "    mov [rbp - 72], rsi" say
        "    mov [rbp - 64], rdx" say
        "    mov [rbp - 56], rcx" say
        "    mov [rbp - 48], r8" say
        "    mov [rbp - 40], r9" say
        "    lea r12, [rel dstack_top]" say
        "    lea r13, [rel rstack_top]" say
        "    xor ecx, ecx" say
        ".l2_" put ca cn put "_args_loop:" say
        "    cmp rcx, [rbp - 80]" say
        "    jae .l2_" put ca cn put "_args_done" say
        "    cmp rcx, 5" say
        "    jae .l2_" put ca cn put "_stack_arg" say
        "    mov rax, [rbp + rcx * 8 - 72]" say
        "    jmp .l2_" put ca cn put "_push_arg" say
        ".l2_" put ca cn put "_stack_arg:" say
        "    mov rax, [rbp + rcx * 8 - 24]" say
        ".l2_" put ca cn put "_push_arg:" say
        "    sub r12, 8" say
        "    mov [r12], rax" say
        "    inc rcx" say
        "    jmp .l2_" put ca cn put "_args_loop" say
        ".l2_" put ca cn put "_args_done:" say
        "    call " put e label-text put nl
        "    mov rax, [r12]" say
        "    add r12, 8" say
        "    mov r14, [rbp - 96]" say
        "    mov r15, [rbp - 88]" say
        "    add rsp, 72" say
        "    pop r13" say
        "    pop r12" say
        "    pop rbx" say
        "    pop rbp" say
        "    ret" say
        "" say
    end
end

# The C header of the wrappers, next to the output (its suffix .h).
[*] -> [*]
word write-c-header
    c-header-path
    let path in
        path c-header-begin
        let mark in
            hdr-n @ for
                hdr-names @ hdr-n @ r@ - Text.[]
                "int64_t l2_" put dup Text.at@ swap Text.len@ put "(size_t argc, ...);" say
            end
            path mark c-header-end
        end
    end
end

# The output's path with the suffix .h (in the pool).
[*] -> [* | cstr:any]
word c-header-path
    out-path @ dup strlen
    let pa pn in
        pn
        let k in
            # (the suffix after the last / goes)
            pn
            let j in
                while j 0 > and-if pa j 1 - + u8@ '/' != end do
                    j 1 - pa + u8@ '.' == if
                        # (a name's leading dot is not its suffix's)
                        j 1 > and-if pa j 2 - + u8@ '/' != end if j 1 - k! end
                        0 j!
                    else
                        -1 j+!
                    end
                end
            end
            pool-free @
            pa k pool-append ".h" pool-str 0 pool-byte
        end
    end
end

# A header's text begun, in the output's buffer from mark on.
[* | path:ptr] -> [* | mark:any]
word c-header-begin
    drop on @
    "/* Auto-generated by L2 compiler with " put opt-hdr @ if "--emit-header" else "--c-abi" end put ". Do not edit. */" say
    "#ifndef L2_WRAPPERS_" put put-guard "_H" say
    "#define L2_WRAPPERS_" put put-guard "_H" say
    "" say
    "#include <stdint.h>" say
    "" say
    "#include <stddef.h>" say
    "" say
    "#ifdef __cplusplus" say
    "extern \"C\" {" say
    "#endif" say
    "" say
end

# The header ended, and written to the path.
[*, path:ptr | mark:int] -> [*]
word c-header-end
    let path mark in
        "" say
        "#ifdef __cplusplus" say
        "}" say
        "#endif" say
        "" say
        "#endif /* L2_WRAPPERS_" put put-guard "_H */" say
        path 0x241 420 syscall.open
        dup 0 < if
            "cannot write the C header" l2s-die
        end
        dup obuf @ mark + on @ mark - write-all
        syscall.close drop
        on mark !
        "wrote " path dup strlen info-line
    end
end

# The input's stem, as C takes it, in capitals.
[*] -> [*]
word put-guard
    input-file dup File.path@ swap File.path_len@
    let a n in
        n
        let j in
            while j 0 > and-if a j 1 - + u8@ '/' != end do
                -1 j+!
            end
            a j + n j -
        end
    end
    let a n in
        n
        let k in
            n
            let j in
                while j 0 > do
                    a j 1 - + u8@ '.' == if
                        j 1 - k! 0 j!
                    else
                        -1 j+!
                    end
                end
            end
            # (".x" keeps its dot: the stem is the whole name)
            k 0 == if n k! end
            a k c-abi-name
        end
    end
    let a n in
        n for
            a n + r@ - u8@
            dup is? ['a'..'z'] if 32 - end
            emit
        end
    end
end

# The program assembled and linked, as 1 asm-tmp (for --ct-run-main
# and --leak-check): with own, by l2s's own assembler when it can (the
# executable itself without a library to link, else the object ld links);
# else, and when it cannot, by nasm and ld.
[* | own:int] -> [*]
word build-program
    opt-debug @ not and if
        oa-user-libs? not opt-libc @ not and if
            code on @ 1 asm-tmp drop 0 oa-build-exe if oa-free ret end
        end
        oa-free
        # (its object: the executable's path and .o)
        1 asm-tmp dup 3 + halloc
        let pa pn ob in
            ob pa pn memcpy 2drop
            ob pn + ".o" memcpy 2drop ob pn + 2 + 0 u8!
            code on @ ob oa-build-obj
            ob hfree
        end
        oa-free
        if
            # (the own linker's, unless ld links it)
            lk-ct-link if ret end
            ct-tb-n @
            let s in
                "ld -z noexecstack --eh-frame-hdr -o '" tb-append 1 asm-tmp tb-append "' '" tb-append 1 asm-tmp tb-append
                ".o'" tb-append uses-eval? if tb-eval-lib end tb-link-args
                " -dynamic-linker /lib64/ld-linux-x86-64.so.2 -lc -lm >&2; s=$?; rm -f '" tb-append
                1 asm-tmp tb-append ".o'; exit $s" tb-append
                ct-tb s + ct-tb-n @ s - sh-run
                ct-tb-n s !
                0 != if
                    "the program to run cannot be built (ld)" l2s-die
                end
            end
            ret
        end
    end
    0 asm-tmp drop 0x241 0x180 syscall.open
    dup 0 < if
        "cannot write the program to run" l2s-die
    end
    dup code on @ write-all
    syscall.close drop
    ct-tb-n @
    let s in
        "nasm -f elf64 -o '" tb-append 1 asm-tmp tb-append ".o' '" tb-append 0 asm-tmp tb-append
        # (the own linker links the object after, unless ld does)
        lk-choice 2 < if
            "' >&2; s=$?; rm -f '" tb-append 0 asm-tmp tb-append "'; exit $s" tb-append
        else
            # (-z noexecstack: nasm's object has no .note.GNU-stack, and ld
            # warns of an executable stack when it links libraries with one)
            "' && ld -z noexecstack --eh-frame-hdr -o '" tb-append 1 asm-tmp tb-append "' '" tb-append 1 asm-tmp tb-append
            # (linked as the program is: its -l libraries, archives and objects)
            ".o'" tb-append uses-eval? if tb-eval-lib end tb-link-args
            " -dynamic-linker /lib64/ld-linux-x86-64.so.2 -lc -lm >&2; s=$?; rm -f '" tb-append
            1 asm-tmp tb-append ".o' '" tb-append 0 asm-tmp tb-append "'; exit $s" tb-append
        end
        ct-tb s + ct-tb-n @ s - sh-run
        ct-tb-n s !
        0 != if
            "the program to run cannot be built (nasm, ld)" l2s-die
        end
    end
    lk-choice 2 < if lk-ct-link drop end
end

# The program's argv[0] (a C string): the output's path (a.out when none was
# given), ./ before a relative one, and one under the working directory
# relative to it.
[*] -> [* | addr:ptr]
word run-argv0
    out-path @ dup 0 == if drop "a.out" c-string drop end
    dup strlen
    pool-free @
    let a n start in
        a u8@ '/' == if
            # (the working directory read past the pool's end, the name
            # made after it)
            start 0x1000 + 4096 syscall.getcwd drop
            start 0x1000 + dup strlen
            let ca cn in
                cn 0 > n cn 1 + > and and-if
                    a ca cn memeq a cn + u8@ '/' == and
                end
                if
                    "./" pool-str a cn + 1 + n cn - 1 - pool-append 0 pool-byte
                    start
                else
                    a
                end
            end
        elif a n "../" starts_with? a n "./" starts_with? or if
            a
        else
            "./" pool-str a n pool-append 0 pool-byte
            start
        end
    end
end

# The --ct-argv arguments (C strings) stored at dst, then the program's
# (after --), their count.
[* | dst:ptr] -> [* | n:int]
word ct-argv-list
    1 0
    let dst i k in
        while i run-from @ if run-from @ 1 - else argc end < do
            argv i 8 * + @ dup strlen
            let a n in
                a n "--ct-argv" s= i 1 + argc < and if
                    1 i+!
                    dst k 8 * + argv i 8 * + @ !
                    1 k+!
                elif a n "--ct-argv=" starts_with? if
                    dst k 8 * + a 10 + !
                    1 k+!
                end
            end
            1 i+!
        end
        # (then the arguments after --)
        run-from @ if
            run-from @ i!
            while i argc < do
                dst k 8 * + argv i 8 * + @ !
                1 k+!
                1 i+!
            end
        end
        k
    end
end

# The definition the program starts at (its own _start when it
# defines one, else main).
[*] -> [* | entry:Entry]
word run-entry
    "_start" tok-len swap ! tok swap !
    find-word dup 0 == if
        drop "main" tok-len swap ! tok swap ! find-word
    end
end

# The program built and run, its output to fd (argv[0], then the --ct-argv
# arguments); not run when a compile-time directive ran its start already.
[* | fd:int] -> [* | status:int]
word run-program
    let fd in
        run-entry dup 0 != swap ct-ran-entry @ == and if
            0 ret
        end
        1 build-program
        asm-cmd 0x80000 + 1 asm-tmp drop
        let av bin in
            av run-argv0 !
            av 8 + ct-argv-list
            av swap 1 + 8 * + 0 !
            # (main runs as the program: one ct.execute pair, runtime mode)
            cx-rt 1 !
            ct-exec-wanted? if "main" ct-exec-begin else -1 end
            syscall.fork
            dup 0 == if
                drop
                fd 1 != if fd 1 syscall.dup2 drop end
                bin av envp syscall.execve drop
                127 syscall.exit
            end
            let pid in
                0
                pid 0 >= if
                    drop av 0x7f8 + dup 0 !
                    pid swap 0 0 syscall.wait4 drop
                    av 0x7f8 + @
                    # (a signal's status as the shell reports it: 128 + its
                    # number)
                    dup 0x7f band if 0x7f band 128 + else 8 shr 255 band end
                end
            end
            swap dup 0 >= if ct-exec-end else drop end
            cx-rt 0 !
            bin syscall.unlink drop
        end
    end
end

# ---- --leak-check: the program run under ptrace ----------------------------
# The system calls the program's own code makes (not its C library's) that
# map memory or open descriptors are followed; at its end, the regions still
# mapped and the descriptors still open (past 2) are reported with the words
# that made them.

# The program's code: a loaded part of its file (lk-rng).
struct LeakRange
    field start int
    field end int
    field offset int        # in the file
end

# The registers of the program stopped (user_regs_struct, lk-regs).
struct LeakRegs
    field r15 int
    field r14 int
    field r13 int
    field r12 int
    field rbp int
    field rbx int
    field r11 int
    field r10 int
    field r9 int
    field r8 int
    field rax int
    field rcx int
    field rdx 8
    field rsi int
    field rdi int
    field nr int            # the system call
    field rip int
    field cs int
    field eflags int
    field rsp int
    field ss int
    field rest int 6
end

# A region mapped (lk-mreg).  A site is an array: its length, the place of
# the call, then the addresses of code on the stack.
struct LeakRegion
    field start int
    field len int
    field site ptr
end

# A call that went wrong: what is said of it (lk-man, lk-fan).
struct LeakAnomaly
    field text ptr
    field len int
    field site ptr
end

# A descriptor open (lk-fds).
struct LeakFd
    field fd int
    field how ptr           # the call that opened it
    field how_len int
    field site ptr
end

# How many calls were made, and descriptors opened and closed (lk-cnt).
struct LeakCounts
    field mmap int
    field munmap int
    field mremap int
    field opened int
    field closed int
end

# A function of the program (lk-fn, ascending).
struct LeakFn
    field at int
    field name ptr
    field name_len int
end

# The lines of a report with the same kind and call site (lk-grp).
struct LeakGroup
    field kind ptr
    field kind_len int
    field site ptr          # as text
    field site_len int
    field count int
    field bytes int
    field start int         # the first region, and its size
    field len int
    field fds ptr           # the descriptors: 9 at most, as the report names 8 and "..."
    field nfds int
end

# n bytes of zeros (ct-alloc's memory is fresh).
[* | n:int] -> [* | addr:ptr]
word lk-alloc ct-alloc end

# As hex.
[* | value:int] -> [*]
word tb-hex
    dup 15 > if
        dup 4 shr tb-hex
    end
    15 band hex_char tb-byte
end

# In the program's code (a range of lk-rng: start, end, file
# offset).
[* | addr:int] -> [* | bool]
word lk-own?
    let a in
        a lk-lib-lo @ >= a lk-lib-hi @ < and if 0 ret end
        lk-nrng @ for
            lk-rng @ lk-nrng @ r@ - LeakRange.[]
            dup LeakRange.start@ a <= swap LeakRange.end@ a >= and if
                1 ret
            end
        end
        0
    end
end

# The executable's code ranges, from its program headers, and its file
# in memory (lk-file).
[*] -> [*]
word lk-load-exe
    1 asm-tmp drop 0 0 syscall.open
    dup 0 < if
        "--leak-check: cannot read the program" l2s-die
    end
    statbuf
    let fd sb:Stat in
        fd sb syscall.fstat drop
        sb.size@
        let size in
            size 8 + lk-alloc lk-file swap !
            fd lk-file @ size read-full drop
            fd syscall.close drop
        end
    end
    lk-file @
    let f:ElfHdr in
        8 LeakRange.size * lk-alloc lk-rng swap ! lk-nrng 0 !
        f.phoff@ f.phentsize@ f.phnum@
        let phoff phsize phnum in
            phnum for
                f phoff + phnum r@ - phsize * +
                let ph:ElfPhdr in
                    ph.type@ 1 == ph.flags@ 1 band and lk-nrng @ 8 < and if
                        lk-rng @ lk-nrng @ LeakRange.[]
                        dup ph.vaddr@ LeakRange.start!
                        dup ph.vaddr@ ph.memsz@ + LeakRange.end!
                        ph.offset@ LeakRange.offset!
                        lk-nrng lk-nrng @ 1 + !
                    end
                end
            end
        end
    end
end

# The C string is the n bytes at addr.
[*, cstr:ptr, addr:ptr | n:int] -> [* | bool]
word lk-sym-is?
    let c a n in
        c n a n s= and-if c n + u8@ 0 == end
    end
end

# The eval library's code in the program (its labels l2s_lib_text_lo and
# _hi in the symbol table; none: lk-lib-lo and -hi 0).
[*] -> [*]
word lk-lib-range
    lk-lib-lo 0 ! lk-lib-hi 0 !
    lk-file @
    let f:ElfHdr in
        f.shoff@ f.shentsize@ f.shnum@
        let sho she shn in
            shn for
                f sho + shn r@ - she * +
                let sh:ElfShdr in
                    sh.type@ 2 == if
                        f sho + sh.link@ she * + ElfShdr.offset@ f +
                        f sh.offset@ +
                        sh.size@ ElfSym.size /
                        let str sy ns in
                            ns for
                                sy as ElfSym ns r@ - ElfSym.[]
                                let e:ElfSym in
                                    str e.name@ +
                                    dup "l2s_lib_text_lo" lk-sym-is? if lk-lib-lo e.value@ ! end
                                    "l2s_lib_text_hi" lk-sym-is? if lk-lib-hi e.value@ ! end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

# The bytes of the program's code at a run-time address,
# in lk-file.
[* | addr:int] -> [*, addr:ptr | bool]
word lk-code
    let a in
        lk-nrng @ for
            lk-rng @ lk-nrng @ r@ - LeakRange.[]
            let g:LeakRange in
                g.start@ a <= a 5 + g.end@ <= and if
                    lk-file @ g.offset@ + a g.start@ - + 1 ret
                end
            end
        end
        0 0
    end
end

# The call site of the system call stopped at: rip, then the
# values of the 1024 bytes above rsp that are addresses in the program's
# code (an array: its length, then them).
[*] -> [* | site:ptr]
word lk-site
    lk-regs @
    let rg:LeakRegs in
        lk-mem @ lk-scan @ 1024 rg.rsp@ syscall.pread64
        dup 0 < if drop 0 end 8 /
        let words in
            words 2 + 8 * lk-alloc
            let s in
                s 8 + rg.rip@ !
                1
                let k in
                    words for
                        lk-scan @ words r@ - 8 * + @
                        dup lk-own? if
                            s k 1 + 8 * + swap !
                            1 k+!
                        else
                            drop
                        end
                    end
                    s k !
                end
                s
            end
        end
    end
end

# ---- The ledger of regions

[*, start:int, len:int | site:ptr] -> [*]
word lk-add
    lk-mreg @ lk-nmreg @ LeakRegion.[]
    let st ln si r:LeakRegion in
        st r.start! ln r.len! si r.site!
    end
    lk-nmreg lk-nmreg @ 1 + !
end

# [lo, lo + length in pages) taken out of the
# regions it overlaps (what is left of each kept); the bytes it covered,
# and the site of the lowest region.
[*, lo:int | length:int] -> [*, covered:any | site:ptr]
word lk-release
    over swap 4095 + 4096 / 4096 * +
    0 -1 0 0 lk-nmreg @
    let lo hi covered first fsite i initial in
        initial for
            i lk-nmreg @ < if
                lk-mreg @ i LeakRegion.[]
                dup LeakRegion.start@ over LeakRegion.len@ over + rot LeakRegion.site@
                let rs re rsite in
                    rs hi >= re lo <= or if
                        1 i+!
                    else
                        rs first < first -1 == or if
                            rs first! rsite fsite!
                        end
                        lk-mreg @ i LeakRegion.[] dup LeakRegion.size + swap lk-nmreg @ i - 1 - LeakRegion.size * copy-bytes
                        lk-nmreg lk-nmreg @ 1 - !
                        re hi min rs lo max - covered+!
                        rs lo < if
                            rs lo rs - rsite lk-add
                        end
                        re hi > if
                            hi re hi - rsite lk-add
                        end
                    end
                end
            end
        end
        covered fsite
    end
end

# An anomaly (its text, site).
[*, text-addr:ptr, text-n:int, site:ptr, list:LeakAnomaly | count-var:ptr] -> [*]
word lk-anomaly
    let ta tn si list cv in
        list cv @ LeakAnomaly.[]
        let a:LeakAnomaly in ta a.text! tn a.len! si a.site! end
        cv cv @ 1 + !
    end
end

# The text from start on (taken back).
[* | start:int] -> [*, addr:ptr | n:int]
word lk-text
    let s in
        ct-tb s + ct-tb-n @ s - ct-str str-text
        ct-tb-n s !
    end
end

[*, length:int, result:int | site:ptr] -> [*]
word lk-mmap
    lk-cnt @ dup LeakCounts.mmap@ 1 + LeakCounts.mmap!
    let ln res si in
        res 0 < ln 0 <= or if
            ret
        end
        res ln lk-release drop drop
        res ln si lk-add
    end
end

[*, addr:int, length:int, result:int | site:ptr] -> [*]
word lk-munmap
    lk-cnt @ dup LeakCounts.munmap@ 1 + LeakCounts.munmap!
    let ad ln res si in
        res 0 != ln 0 <= or if
            ret
        end
        ad ln lk-release drop 0 == if
            ct-tb-n @
            let s in
                "munmap of 0x" tb-append ad tb-hex " (" tb-append ln tb-dec
                " bytes), which the program did not map" tb-append
                s lk-text si lk-man @ lk-nman lk-anomaly
            end
        end
    end
end

[*, old:int, len:int, new-len:int, result:int | site:ptr] -> [*]
word lk-mremap
    lk-cnt @ dup LeakCounts.mremap@ 1 + LeakCounts.mremap!
    let old oln nln res si in
        res 0 < if
            ret
        end
        oln 0 <= nln 0 <= or if
            ct-tb-n @
            let s in
                "mremap of 0x" tb-append old tb-hex " from " tb-append oln tb-dec " to " tb-append
                nln tb-dec " bytes" tb-append
                s lk-text si lk-man @ lk-nman lk-anomaly
            end
            ret
        end
        old oln lk-release
        let covered at in
            covered oln < if
                ct-tb-n @
                let s in
                    "mremap of 0x" tb-append old tb-hex " (" tb-append oln tb-dec " bytes), which the program " tb-append
                    covered 0 == if "did not map" else "mapped only in part" end tb-append
                    s lk-text si lk-man @ lk-nman lk-anomaly
                end
            end
            res nln lk-release drop drop
            res nln at if at else si end lk-add
        end
    end
end

# ---- The ledger of descriptors, and those the program was started with
# (lk-inh)

[* | fd:int] -> [*]
word lk-inh-drop
    0
    let fd k in
        lk-ninh @ for
            lk-inh @ lk-ninh @ r@ - 8 * + @
            dup fd != if
                lk-inh @ k 8 * + swap !
                1 k+!
            else
                drop
            end
        end
        lk-ninh k !
    end
end

# In lk-fds (-1: not there).
[* | fd:int] -> [* | index:int]
word lk-fd-index
    let fd in
        lk-nfds @ for
            lk-nfds @ r@ -
            lk-fds @ over LeakFd.[] LeakFd.fd@ fd == if
                ret
            end
            drop
        end
        -1
    end
end

[* | index:int] -> [*]
word lk-fd-remove
    let i in
        lk-fds @ i LeakFd.[] dup LeakFd.size + swap lk-nfds @ i - 1 - LeakFd.size * copy-bytes
        lk-nfds lk-nfds @ 1 - !
    end
end

[*, fd:int, how-addr:ptr, how-n:int | site:ptr] -> [*]
word lk-fd-open
    let fd ha hn si in
        fd 0 < if
            ret
        end
        lk-cnt @ dup LeakCounts.opened@ 1 + LeakCounts.opened!
        fd lk-inh-drop
        fd lk-fd-index
        dup 0 >= if lk-fd-remove else drop end
        lk-fds @ lk-nfds @ LeakFd.[]
        let f:LeakFd in fd f.fd! ha f.how! hn f.how_len! si f.site! end
        lk-nfds lk-nfds @ 1 + !
    end
end

[*, fd:int, how-addr:ptr, how-n:int | site:ptr] -> [*]
word lk-fd-replace
    let fd ha hn si in
        fd 0 < if
            ret
        end
        fd lk-fd-index
        dup 0 >= if
            lk-cnt @ dup LeakCounts.closed@ 1 + LeakCounts.closed!
            lk-fd-remove
        else
            drop
        end
        fd ha hn si lk-fd-open
    end
end

[*, fd:int, result:int | site:ptr] -> [*]
word lk-fd-close
    let fd res si in
        res -9 == if
            ct-tb-n @
            let s in
                "close of fd " tb-append fd tb-dec ", which is not open (closed twice?)" tb-append
                s lk-text si lk-fan @ lk-nfan lk-anomaly
            end
            ret
        end
        fd lk-fd-index
        dup 0 >= if
            lk-cnt @ dup LeakCounts.closed@ 1 + LeakCounts.closed!
            lk-fd-remove
        else
            drop fd lk-inh-drop
        end
    end
end

[*, first:int, last:int | result:int] -> [*]
word lk-fd-close-range
    let first last res in
        res 0 != if
            ret
        end
        0
        let i in
            while i lk-nfds @ < do
                lk-fds @ i LeakFd.[] LeakFd.fd@
                dup first >= swap last <= and if
                    lk-cnt @ dup LeakCounts.closed@ 1 + LeakCounts.closed!
                    i lk-fd-remove
                else
                    1 i+!
                end
            end
        end
        0
        let k in
            lk-ninh @ for
                lk-inh @ lk-ninh @ r@ - 8 * + @
                dup first >= over last <= and not if
                    lk-inh @ k 8 * + swap !
                    1 k+!
                else
                    drop
                end
            end
            lk-ninh k !
        end
    end
end

# The name of a call that opens a descriptor (0 0: none).
[* | nr:int] -> [*, addr:ptr | n:int]
word lk-opener
    match
        [2] => "open" [257] => "openat" [437] => "openat2" [85] => "creat" [41] => "socket"
        [43] => "accept" [288] => "accept4" [32] => "dup" [213] => "epoll_create"
        [291] => "epoll_create1" [284] => "eventfd" [290] => "eventfd2" [283] => "timerfd_create"
        [282] => "signalfd" [289] => "signalfd4" [253] => "inotify_init" [294] => "inotify_init1"
        [319] => "memfd_create" [300] => "fanotify_init" [323] => "userfaultfd"
        [298] => "perf_event_open" [434] => "pidfd_open" [424] => "pidfd_getfd"
        [_] => 0 0
    end
end

[* | nr:int] -> [* | bool]
word lk-traced?
    dup is? [9 | 11 | 25 | 3 | 33 | 292 | 72 | 436 | 22 | 293 | 53]
    swap lk-opener drop 0 != or
end

# A call made, in the ledgers.
[*, nr:int, a0:int, a1:int, a2:int, a3:int, result:int | site:ptr] -> [*]
word lk-record
    let nr a0 a1 a2 a3 res si in
        nr 9 == if a1 res si lk-mmap ret end
        nr 11 == if a0 a1 res si lk-munmap ret end
        nr 25 == if a0 a1 a2 res si lk-mremap ret end
        nr 3 == if a0 0xffffffff band res si lk-fd-close ret end
        nr 33 == if res "dup2" si lk-fd-replace ret end
        nr 292 == if res "dup3" si lk-fd-replace ret end
        nr 72 == if
            a1 is? [0 | 1030] if
                res "fcntl F_DUPFD" si lk-fd-open
            end
            ret
        end
        nr 436 == if a0 a1 res lk-fd-close-range ret end
        nr is? [22 | 293 | 53] if
            res 0 == lk-mem @ 0 >= and if
                nr 53 == if a3 else a0 end
                let at in
                    lk-mem @ lk-scan @ 8 at syscall.pread64 8 == if
                        "socketpair"
                        nr 293 == if drop drop "pipe2" end
                        nr 22 == if drop drop "pipe" end
                        let ha hn in
                            lk-scan @ u32@ ha hn si lk-fd-open
                            lk-scan @ 4 + u32@ ha hn si lk-fd-open
                        end
                    end
                end
            end
            ret
        end
        nr lk-opener
        dup 0 != if
            let ha hn in
                res ha hn si lk-fd-open
            end
        else
            drop drop
        end
    end
end

# ---- Naming call sites: the program's functions (from nm), by address

# A word's name from its label (w_, or a renamed definition's ? and a letter,
# taken off; a _ before a digit too; _ and two lowercase hex digits of an
# ASCII byte not a letter, digit or _ undone; -O3's register body wr_ as w_);
# another label as it is.
[*, addr:ptr | n:int] -> [*, addr:ptr | n:int]
word lk-demangle
    let a n in
        n 3 > and-if a 3 "wr_" s= end if
            n 1 - lk-alloc
            let b in
                b 'w' u8!
                a 2 + b 1 + n 2 - copy-bytes
                b n 1 - lk-demangle
            end
            ret
        end
        n 2 > and-if a 2 "w_" s= end
        n 2 > and-if a u8@ '?' == a 1 + u8@ is_alpha? and end or
        not if
            a n ret
        end
        pool-free @ 2
        let start i in
            i 1 + n < and-if a i + u8@ '_' == a i 1 + + u8@ is? ['0'..'9'] and end if
                1 i+!
            end
            while i n < do
                i 2 + n < and-if
                    a i + u8@ '_' == a i 1 + + u8@ lower-hex? and a i 2 + + u8@ lower-hex? and
                end
                if
                    a i 1 + + u8@ hex_digit_value 4 shl a i 2 + + u8@ hex_digit_value bor
                    # (a byte from 0x80 up is a name's own _ and two letters:
                    # __h_region_add's _ad)
                    dup is_alnum? over '_' == or over 0x80 >= or if
                        drop a i + u8@ pool-byte 1 i+!
                    else
                        pool-byte 3 i+!
                    end
                else
                    a i + u8@ pool-byte 1 i+!
                end
            end
            start pool-free @ start -
            # (a label is ambiguous where its name has _ and two hex digits
            # (__l2t_defaults): the name of a word the program defines)
            over over find-name 0 == if
                a 2 + n 2 -
                over u8@ '_' == n 3 > and and-if over 1 + u8@ is? ['0'..'9'] end if
                    swap 1 + swap 1 -
                end
                over over find-name if
                    rot drop rot drop
                else
                    drop drop
                end
            end
        end
    end
end

# 0-9 or a-f.
[* | c:int] -> [* | bool]
word lower-hex?
    dup is? ['0'..'9'] swap is? ['a'..'f'] or
end

# lk-fn: the program's functions, ascending (address, name address,
# name length).
[*] -> [*]
word lk-load-names
    lk-fnn 0 !
    ct-tb-n @
    let s in
        "nm -n --defined-only '" tb-append 1 asm-tmp tb-append "' > '" tb-append 0 asm-tmp tb-append
        "' 2>/dev/null" tb-append
        ct-tb s + ct-tb-n @ s - sh-run drop
        ct-tb-n s !
    end
    0 asm-tmp drop 0 0 syscall.open
    dup 0 < if
        drop ret
    end
    statbuf
    let fd sb:Stat in
        fd sb syscall.fstat drop
        sb.size@
        let size in
            size 8 + lk-alloc
            let text in
                fd text size read-full drop
                fd syscall.close drop
                0 asm-tmp drop syscall.unlink drop
                # (a line each: "ADDRESS T NAME\n", 21 bytes at least)
                size 21 / 2 + LeakFn.size * lk-alloc lk-fn swap !
                text dup size +
                let p e in
                    while p e < do
                        p e line-end
                        let q in
                            p q p - lk-nm-line
                            q 1 + p!
                        end
                    end
                end
            end
        end
    end
end

# An nm line, "address type label": a function kept (t or T, not
# a local label of nasm's, one of l2s's branch labels or a callback's entry).
[*, addr:ptr | n:int] -> [*]
word lk-nm-line
    let a n in
        0 0
        let v i in
            while i n < and-if a i + u8@ 32 != end do
                v 4 shl a i + u8@ hex_digit_value bor v!
                1 i+!
            end
            1 i+!
            i n >= if
                ret
            end
            a i + u8@
            let ty in
                ty 't' != ty 'T' != and if
                    ret
                end
            end
            2 i+!
            i n >= if
                ret
            end
            a i + n i -
            let la ln in
                ln for
                    la ln + r@ - u8@ '.' == if
                        ret
                    end
                end
                la u8@ 'L' == if
                    ret
                end
                ln 5 >= and-if la 5 "l2cb_" s= end if
                    ret
                end
                # (a builtin syscall's labels, syscall_N_...: inside its word)
                ln 9 >= and-if la 8 "syscall_" s= la 8 + u8@ is_digit? and end if
                    ret
                end
                lk-fn @ lk-fnn @ LeakFn.[]
                let g:LeakFn in
                    v g.at!
                    la ln lk-demangle g.name_len! g.name!
                end
                lk-fnn lk-fnn @ 1 + !
            end
        end
    end
end

# The function at addr (-1: before the first).
[* | addr:int] -> [* | index:int]
word lk-function
    0 lk-fnn @
    let a lo hi in
        while lo hi < do
            lo hi + 2 /
            lk-fn @ over LeakFn.[] LeakFn.at@ a <= if
                1 + lo!
            else
                hi!
            end
        end
        lo 1 -
    end
end

[* | index:int] -> [*, addr:ptr | n:int]
word lk-fname lk-fn @ swap LeakFn.[] dup LeakFn.name@ swap LeakFn.name_len@ end

# "word <- caller <- ..." ("" when unknown).
[* | site:ptr] -> [*, addr:ptr | n:int]
word lk-resolve
    let si in
        si 0 == if "" ret end
        si @ 0 == if "" ret end
        lk-fnn @ -1 == if
            lk-load-names
        end
        lk-fnn @ 0 == if "" ret end
        si 8 + @ lk-function
        dup 0 < if
            drop "" ret
        end
        6 8 * lk-alloc 1
        let cur frames n in
            frames cur !
            1 1
            let i go in
                while go and-if i si @ < end do
                    n 6 >= if 0 go! end
                    go if
                        frames n 1 - 8 * + @ lk-fname
                        over over "main" s= rot rot "_start" s= or if 0 go! end
                    end
                    go if
                        si i 1 + 8 * + @
                        let rt in
                            rt 5 - lk-code
                            if
                                dup u8@ 0xe8 == if
                                    1 + u32@ dup 0x80000000 band if 0x100000000 - end rt +
                                    lk-function frames n 1 - 8 * + @ == if
                                        rt 1 - lk-function
                                        dup 0 < if
                                            drop 0 go!
                                        else
                                            frames n 8 * + swap !
                                            1 n+!
                                        end
                                    end
                                else
                                    drop
                                end
                            else
                                drop
                            end
                        end
                    end
                    1 i+!
                end
            end
            ct-tb-n @ 1
            let s first in
                n for
                    frames n r@ - 8 * + @ lk-fname
                    # (the built-in syscall's own: it counts as its caller's)
                    over over "_start" s= r@ n == n 1 > and if 2 pick 2 pick "syscall" s= or end if
                        drop drop
                    else
                        first not if " <- " tb-append end
                        tb-append
                        0 first!
                    end
                end
                s lk-text
            end
        end
    end
end

# ---- The report: lines grouped by (kind, call site), the biggest groups
# first

[*, kind-a:ptr, kind-n:int, site-a:ptr | site-n:int] -> [* | group:LeakGroup]
word lk-group
    let ka kn sa sn in
        lk-ngrp @ for
            lk-grp @ lk-ngrp @ r@ - LeakGroup.[]
            let g:LeakGroup in
                g.kind@ g.kind_len@ ka kn s= g.site@ g.site_len@ sa sn s= and if
                    g ret
                end
            end
        end
        lk-grp @ lk-ngrp @ LeakGroup.[]
        # (a new group: the fds report reuses the memory report's groups)
        let g:LeakGroup in
            g LeakGroup.size 0 fill-bytes
            ka g.kind! kn g.kind_len! sa g.site! sn g.site_len!
            9 8 * lk-alloc g.fds!
            lk-ngrp lk-ngrp @ 1 + !
            g
        end
    end
end

# The text written to fd.
[*, addr:ptr, n:int | fd:int] -> [*]
word lk-write
    rot rot write-all
end

# The groups' lines (fds: as descriptors), the 12 biggest.
[* | fd:int] -> [*]
word lk-print-details
    let fd in
        # (stable, by count, biggest first)
        1
        let i in
            while i lk-ngrp @ < do
                i
                let j in
                    while j 0 > and-if lk-grp @ j 1 - LeakGroup.[] LeakGroup.count@ lk-grp @ j LeakGroup.[] LeakGroup.count@ < end do
                        lk-grp @ j 1 - LeakGroup.[] lk-scan @ 80 copy-bytes
                        lk-grp @ j LeakGroup.[] lk-grp @ j 1 - LeakGroup.[] 80 copy-bytes
                        lk-scan @ lk-grp @ j LeakGroup.[] 80 copy-bytes
                        -1 j+!
                    end
                end
                1 i+!
            end
        end
        lk-ngrp @ 12 min for
            lk-grp @ lk-ngrp @ 12 min r@ - LeakGroup.[]
            ct-tb-n @
            let g:LeakGroup s in
                g.kind@ g.kind_len@
                let ka kn in
                    kn 8 >= and-if ka 8 "anomaly:" s= end if
                        "[ctvm]   " tb-append ka 8 + kn 8 - tb-append
                        g.count@ 1 > if " (x" tb-append g.count@ tb-dec ")" tb-append end
                        g.site_len@ if ", in " tb-append g.site@ g.site_len@ tb-append end
                    else
                        lk-fdmode @ not if
                            g.count@ 1 == if
                                "[ctvm]   " tb-append g.len@ tb-dec " bytes at 0x" tb-append g.start@ tb-hex
                                " still mapped" tb-append
                            else
                                "[ctvm]   " tb-append g.count@ tb-dec " regions, " tb-append g.bytes@ tb-dec
                                " bytes still mapped" tb-append
                            end
                            g.site_len@ if ", mapped in " tb-append g.site@ g.site_len@ tb-append end
                        else
                            g.count@ 1 == if
                                "[ctvm]   fd " tb-append g lk-fd-list " (" tb-append ka kn tb-append
                                ") still open" tb-append
                            else
                                "[ctvm]   " tb-append g.count@ tb-dec " fds (" tb-append ka kn tb-append
                                ": " tb-append g lk-fd-list ") still open" tb-append
                            end
                            g.site_len@ if ", opened in " tb-append g.site@ g.site_len@ tb-append end
                        end
                    end
                end
                "\n" tb-append
                s lk-text fd lk-write
            end
        end
        lk-ngrp @ 12 > if
            ct-tb-n @
            let s in
                "[ctvm]   ... and " tb-append lk-ngrp @ 12 - tb-dec " more call sites\n" tb-append
                s lk-text fd lk-write
            end
        end
    end
end

# Its descriptors, 8 at most, ", " between.
[* | group:LeakGroup] -> [*]
word lk-fd-list
    let g:LeakGroup in
        g.nfds@ 8 min for
            g.nfds@ 8 min r@ -
            dup 0 > if ", " tb-append end
            8 * g.fds@ + @ tb-dec
        end
        g.nfds@ 8 > if ", ..." tb-append end
    end
end

# The regions still mapped and the anomalies, reported (to stderr
# when there are, else to stdout).
[*] -> [* | bool]
word lk-report-maps
    0
    let bytes in
        lk-nmreg @ for
            lk-mreg @ lk-nmreg @ r@ - LeakRegion.[] LeakRegion.len@ bytes+!
        end
        lk-nmreg @ 0 > lk-nman @ 0 > or
        let issues in
            issues if 2 else out-fd @ end
            ct-tb-n @
            let fd s in
                "[ctvm] mmap leak check " tb-append issues if "failed" else "passed" end tb-append
                ": leaked_regions=" tb-append lk-nmreg @ tb-dec " leaked_bytes=" tb-append bytes tb-dec
                " mmap_calls=" tb-append lk-cnt @ LeakCounts.mmap@ tb-dec " munmap_calls=" tb-append lk-cnt @ LeakCounts.munmap@ tb-dec
                " mremap_calls=" tb-append lk-cnt @ LeakCounts.mremap@ tb-dec " anomalies=" tb-append lk-nman @ tb-dec
                "\n" tb-append
                s lk-text fd lk-write
                issues if
                    lk-ngrp 0 ! lk-fdmode 0 !
                    lk-nmreg @ for
                        lk-mreg @ lk-nmreg @ r@ - LeakRegion.[]
                        let r:LeakRegion in
                            "leak" r.site@ lk-resolve lk-group
                            let g:LeakGroup in
                                g.count@ 0 == if
                                    r.start@ g.start! r.len@ g.len!
                                end
                                1 g.count+!
                                r.len@ g.bytes+!
                            end
                        end
                    end
                    lk-nman @ lk-man @ lk-group-anomalies
                    fd lk-print-details
                end
            end
            issues
        end
    end
end

# Anomalies into groups, as "anomaly:" and their text.
[*, count:int | list:LeakAnomaly] -> [*]
word lk-group-anomalies
    let cnt list in
        cnt for
            list cnt r@ - LeakAnomaly.[]
            ct-tb-n @
            let an:LeakAnomaly s in
                "anomaly:" tb-append an.text@ an.len@ tb-append
                s lk-text an.site@ lk-resolve lk-group
                dup LeakGroup.count@ 1 + LeakGroup.count!
            end
        end
    end
end

# The descriptors still open (past 2) and the anomalies, reported.
[*] -> [* | bool]
word lk-report-fds
    0
    let leaked in
        lk-nfds @ for
            lk-fds @ lk-nfds @ r@ - LeakFd.[] LeakFd.fd@ 2 > if 1 leaked+! end
        end
        leaked 0 > lk-nfan @ 0 > or
        let issues in
            issues if 2 else out-fd @ end
            ct-tb-n @
            let fd s in
                "[ctvm] fd leak check " tb-append issues if "failed" else "passed" end tb-append
                ": leaked_fds=" tb-append leaked tb-dec " opened=" tb-append lk-cnt @ LeakCounts.opened@ tb-dec
                " closed=" tb-append lk-cnt @ LeakCounts.closed@ tb-dec " anomalies=" tb-append lk-nfan @ tb-dec
                "\n" tb-append
                s lk-text fd lk-write
                issues if
                    # (by descriptor number)
                    1
                    let i in
                        while i lk-nfds @ < do
                            i
                            let j in
                                while j 0 > and-if lk-fds @ j 1 - LeakFd.[] LeakFd.fd@ lk-fds @ j LeakFd.[] LeakFd.fd@ > end do
                                    lk-fds @ j 1 - LeakFd.[] lk-scan @ 32 copy-bytes
                                    lk-fds @ j LeakFd.[] lk-fds @ j 1 - LeakFd.[] 32 copy-bytes
                                    lk-scan @ lk-fds @ j LeakFd.[] 32 copy-bytes
                                    -1 j+!
                                end
                            end
                            1 i+!
                        end
                    end
                    lk-ngrp 0 ! lk-fdmode 1 !
                    lk-nfds @ for
                        lk-fds @ lk-nfds @ r@ - LeakFd.[]
                        let f:LeakFd in
                            f.fd@ 2 > if
                                f.how@ f.how_len@ f.site@ lk-resolve lk-group
                                let g:LeakGroup in
                                    1 g.count+!
                                    g.nfds@ 9 < if
                                        g.fds@ g.nfds@ 8 * + f.fd@ !
                                        1 g.nfds+!
                                    end
                                end
                            end
                        end
                    end
                    lk-nfan @ lk-fan @ lk-group-anomalies
                    fd lk-print-details
                end
            end
            issues
        end
    end
end

# Text from start (a string record's text, with a 0 after it).
[* | start:int] -> [* | addr:ptr]
word lk-cstr lk-text drop end

# The descriptors the program starts with (lk-inh), from /proc.
[* | pid:any] -> [*]
word lk-inherited
    ct-tb-n @
    let pid s in
        "/proc/" tb-append pid tb-dec "/fd" tb-append
        s lk-cstr 0x10000 0 syscall.open
    end
    dup 0 < if
        drop ret
    end
    4096 lk-alloc
    let fd buf in
        begin
            fd buf 4096 syscall.getdents64
            dup 0 <= if
                drop fd syscall.close drop ret
            end
            0
            let got at in
                while at got < do
                    buf at + 19 +
                    let nm in
                        nm u8@ is? ['0'..'9'] if
                            0
                            let v in
                                while nm u8@ is? ['0'..'9'] do
                                    v 10 * nm u8@ '0' - + v!
                                    1 nm+!
                                end
                                lk-inh @ lk-ninh @ 8 * + v !
                                lk-ninh lk-ninh @ 1 + !
                            end
                        end
                    end
                    buf at + 16 + u16@ at+!
                end
            end
        again
    end
end

# --leak-check: the program built and run traced (its own code's
# calls that map memory or open descriptors in the ledgers), then the
# report; the program's exit status, or 1 when something is reported.
[*] -> [* | status:int]
word lk-run
    1 build-program
    lk-load-exe
    lk-lib-range
    216 lk-alloc lk-regs swap !
    1024 lk-alloc lk-scan swap !
    "lk-mreg" grow-table lk-mreg swap ! lk-nmreg 0 !
    "lk-fds" grow-table lk-fds swap ! lk-nfds 0 !
    "lk-inh" grow-table lk-inh swap ! lk-ninh 0 !
    "lk-man" grow-table lk-man swap ! lk-nman 0 !
    "lk-fan" grow-table lk-fan swap ! lk-nfan 0 !
    48 lk-alloc lk-cnt swap !
    "lk-grp" grow-table lk-grp swap ! lk-ngrp 0 !
    lk-fnn -1 !
    lk-mem -1 !
    # (the program's path, and its argv: argv[0] alone)
    1 asm-tmp
    let pa pn in
        pn 1 + lk-alloc
        dup pa swap pn 1 + copy-bytes
    end
    24 lk-alloc 16 lk-alloc
    let path args st in
        args run-argv0 ! args 8 + 0 !
        syscall.fork
        dup 0 == if
            drop
            # (the program's stdout is l2s's)
            out-fd @ 1 != if
                out-fd @ 1 syscall.dup2 drop
            end
            0 0 0 0 syscall.ptrace drop
            path args envp syscall.execve drop
            127 syscall.exit
        end
        let pid in
            pid 0 < if
                "--leak-check: cannot trace the program here" l2s-die
            end
            pid st 0 0 syscall.wait4 drop
            st @ 0xff band 0x7f != if
                "--leak-check: cannot trace the program here" l2s-die
            end
            # (TRACESYSGOOD, EXITKILL and TRACEEXEC: an exec's stop is an
            # event, so a plain SIGTRAP is the program's own, an int3's)
            0x4200 pid 0 0x100011 syscall.ptrace drop
            pid lk-inherited
            ct-tb-n @
            let s in
                "/proc/" tb-append pid tb-dec "/mem" tb-append
                s lk-cstr 0 0 syscall.open lk-mem swap !
            end
            0 0 0 0 0 0 0 0 0 0 1
            let incall pending pnr pa0 pa1 pa2 pa3 psite deliver code go in
                while go do
                    24 pid 0 deliver syscall.ptrace drop
                    0 deliver!
                    pid st 0 0 syscall.wait4 0 < if
                        0 go!
                    else
                        st @ 0xffffffff band
                        let sv in
                            sv 0x7f band 0 == if
                                sv 8 shr 0xff band code! 0 go!
                            end
                            go and-if sv 0x7f band 0x7f != end if
                                sv 0x7f band 128 + code! 0 go!
                            end
                            go if
                                sv 8 shr 0xff band
                                let stop in
                                    stop 0x85 != if
                                        # (a signal for the program, not an event's stop)
                                        sv 16 shr 0 == if stop deliver! end
                                    else
                                        12 pid 0 lk-regs @ syscall.ptrace drop
                                        lk-regs @
                                        let rg:LeakRegs in
                                            incall not if
                                                1 incall!
                                                rg.nr@ lk-traced? rg.rip@ lk-own? and if
                                                    1 pending!
                                                    rg.nr@ pnr!
                                                    rg.rdi@ pa0! rg.rsi@ pa1!
                                                    rg.rdx@ pa2! rg.r10@ pa3!
                                                    lk-site psite!
                                                end
                                            else
                                                0 incall!
                                                pending if
                                                    0 pending!
                                                    pnr pa0 pa1 pa2 pa3 rg.rax@ psite lk-record
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
                lk-mem @ 0 >= if
                    lk-mem @ syscall.close drop
                end
                lk-report-maps lk-report-fds or
                dup lk-issues swap !
                1 asm-tmp drop syscall.unlink drop
                if 1 else code 0xff band end
            end
        end
    end
end
