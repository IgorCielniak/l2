# Of l2s.sl, the compiler: the command line's options read.

# An option whose value is the next argument (a C string) only when that
# looks like one: --dump-cfg's and --macro-profile's (not an option),
# --ct-profile's (nor a .sl file), -v's (a number).
[*, addr:ptr, n:int | next:ptr] -> [* | bool]
word optional-value?
    let a n nx in
        a n value-option-c? if 0 ret end
        a n nx dup strlen option_takes_next?
    end
end

# --completion SHELL: the script, exit 0.
[*, shell:ptr | n:int] -> [*]
word completion-option
    let a n in
        a n "bash" s= not if
            2 "[error] argument --completion: invalid choice: '" write-all 2 a n write-all 2 "' (choose from 'bash')\n" write-all
            2 exit
        end
        8192 strbuf_new "l2s" options_completion strbuf_str write_buf
        0 exit
    end
end

# The options that print something and exit win over the rest of the
# command line (whose options are not checked), in this order: --help,
# --version, --completion, --explain, --check-integrity, --docs (and --docs-query),
# --clean; found before the others are read, the options' values skipped, the
# first other argument the input.
[*] -> [*]
word print-options
    0 0 0 0 0 0 0 0 0 0 0 list-make 1
    let help about vers comp integ docs clean expl query temp input il i in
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
                elif a n "--help-all" s= help 0 == and if
                    2 help!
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
                            a nl "--completion" s= if v comp! end
                            a nl "--docs-query" s= if 1 docs! v query! end
                            a nl "--temp-dir" s= if v temp! end
                            a nl "--include" s= a 1 + u8@ 'I' == or if il 1 v dup strlen ct-str list-push end
                        end
                    end
                end
            end
            1 i+!
        end
        help if about if about option-help end help 2 == usage end
        vers if print-version 0 exit end
        comp if comp dup strlen completion-option end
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

# Options that contradict each other, or that mean nothing with the
# artifact asked for: an error (exit status 2), by the rules of the table
# (stdlib/meta/compiler_options.sl).
[*] -> [*]
word check-option-combinations
    opt-given @ 0 == if ret end
    strlist_new
    opt-given @ CtList.count@ for i in opt-given @ i list-text strlist_push end
    art-text options_refused
    let a n in n if a n die-opt end a n str_free end
    # (a file for the linker is no option)
    art-kind @ 2 >= opt-linkf @ and if
        opt-linkf @ dup strlen "an object or a static library is not linked" art-conflict
    end
    "--profile-layout" given? if opt-pgo @ 1 PgoFile.layout! end
    opt-hdr @ if c-cbs 1 ! end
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
            else cmd if " (l2 help options lists them)" else " (l2s --help-all lists them)" end tb-append end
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
        # (read by themselves: -o, -D, -W, -I, -l, -L and these two)
        a n "--artifact" s= a n "--include" s= or if 0 ret end
        a n "-p" s= if 1 ret end
        n 2 > if a n option_takes is? [OPT_VALUE | OPT_NUMBER] else 0 end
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
        a n "--help" s= if 0 usage end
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
        a n "--emit-touches" s= if opt-eff 5 ! 1 ret end
        a n "--ir-report" s= if opt-irrep dup @ 1 bor ! 1 ret end
        a n "--o3-fallbacks" s= if opt-irrep dup @ 2 bor ! 1 ret end
        a n "--opt-notes" s= if opt-irrep dup @ 4 bor ! 1 ret end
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
