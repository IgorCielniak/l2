# Of l2s.sl, the compiler: what it does without a program to build: --clean, --watch, --docs,
# --explain, --check-integrity.

# ---- --clean: the temp directory removed -----------------------------------

# A directory (not followed through a link).
[* | path:ptr] -> [* | bool]
word lstat-dir?
    Stat.size ct-alloc
    let p st:Stat in
        p st syscall.newlstat 0 < if 0 ret end
        st.mode@ 0xf000 band 0x4000 ==
    end
end

# What the directory holds removed, then it.
[* | path:ptr] -> [*]
word rm-tree
    let p in
        p dir-names
        let l in
            l @ for
                l l @ r@ - list-text p rot rot path-in
                let q in
                    q lstat-dir? if q rm-tree else
                        q syscall.unlink dup 0 < if q swap clean-fail end drop
                    end
                end
            end
        end
        p syscall.rmdir dup 0 < if p swap clean-fail end drop
    end
end

# --clean [SOURCE] (source: a C string, 0 for none): the files compiles wrote
# in the temp directory removed (SOURCE's only, when given), nothing else.
[* | source:ptr] -> [*]
word clean-temp
    opt-tmp @ dup 0 == if drop "build" else dup strlen end
    let src d dn in
        src if in-path src ! input-stem else "" end
        let st stn in d dn st stn clean_temp exit end
    end
end

# ---- --watch: build again each time a followed file changes ---------------

# --watch: the build (l2s again, without --watch), then again each time
# a followed file changes, until interrupted.
[*] -> [*]
word watch-run
    strlist_new l2s-exe dup strlen strlist_push
    argc 1 - for i in
        argv i 1 + 8 * + @ dup strlen
        let args:List(str) a n in args a n "--watch" streq not if a n strlist_push end end
    end
    in-path @ dup strlen
    strlist_new
    nincs @ 2 - 0 max for i in i 2 + incs entry text-of strlist_push end
    watch_build
end

# ---- --docs: the stdlib's documented words listed --------------------------

# The .sl files under the directory (paths) added.
[*, dir:ptr | list:CtList] -> [*]
word sl-files
    let d l in
        d dir-names
        let names in
            names @ for
                names names @ r@ - list-text
                let a n in
                    d a n path-in
                    let q in
                        q lstat-dir? if
                            q l sl-files
                        elif n 3 >= and-if a n + 3 - 3 ".sl" s= end if
                            l 1 q dup strlen ct-str list-push
                        end
                    end
                end
            end
        end
    end
end

# The state of --docs as it reads a file.
struct Docs
    field effect ptr        # the effect above the word
    field effect_len int    # (0: none)
    field doc int           # where the comment's lines start in ct-tb
    field above int         # an effect's lines have begun
    field open int          # its brackets not closed yet
    field shown int         # the entries shown
    field path ptr          # the file's
    field line int
    field query ptr
    field query_len int
end

# The line, its indent gone, cannot go on with an effect: it is empty, a
# comment or a definition (a [ before it was no effect's: a list's or a '[').
[*, row-addr:ptr | row-n:int] -> [* | bool]
word docs-no-effect?
    let a n in
        n 0 == if 1 ret end
        a u8@ '#' == a n "word " starts_with? or a n ":asm " starts_with? or
        a n "inline " starts_with? or a n "macro " starts_with? or a n "end" s= or
    end
end

# The line is one of an effect above a word.
[*, state:Docs, row-addr:ptr | row-n:int] -> [* | bool]
word docs-effect?
    let st:Docs a n in
        0
        let i in
            while i n < and-if a i + u8@ c-space? end do 1 i+! end
            st.open@ and-if a i + n i - docs-no-effect? end if 0 st.open! 0 st.above! 0 st.effect_len! 0 ret end
            st.open@ 0 == if
                i n < and-if a i + u8@ '[' == end
                # (a line that goes on, and one for the return stack's)
                st.above@ i 1 + n < and if a i + 2 "->" s= a i + 2 "||" s= or a i + 2 "R:" s= or or end
                not if 0 ret end
                st.above@ 0 == if a i + st.effect! 1 st.above! end
            end
            while i n < and-if a i + u8@ '#' != end do
                a i + u8@ dup '[' == swap ']' == - st.open+!
                1 i+!
            end
            a n + st.effect@ - st.effect_len!
            1
        end
    end
end

# A line of a file read for --docs.
[*, row-addr:ptr, row-n:int | state:Docs] -> [*]
word docs-line
    let ra rn st:Docs in
        rn 0 > and-if ra u8@ '#' == end if
            st.open@ if 0 st.open! 0 st.above! 0 st.effect_len! end
            ra rn tb-append '\n' tb-byte
            ret
        end
        st ra rn docs-effect? if ret end
        # (a definition: inline word, inline :asm, word or :asm, then its name)
        ra rn
        while dup 0 > and-if over u8@ is? [32 | 9] end do 1 - swap 1 + swap end
        0 0
        let t tl ka kn in
            t tl "inline word " starts_with? if t 12 + ka! tl 12 - kn!
            elif t tl "inline :asm " starts_with? if t 12 + ka! tl 12 - kn!
            elif t tl "word " starts_with? if t 5 + ka! tl 5 - kn!
            elif t tl ":asm " starts_with? if t 5 + ka! tl 5 - kn! end
            ka if
                while kn 0 > and-if ka u8@ isc-space? end do 1 ka+! -1 kn+! end
                0
                while dup kn < and-if ka over + u8@ isc-space? not end do 1 + end
                kn!
            end
            kn 0 > st.effect_len@ 0 > and if
                st.query_len@ 0 ==
                ka kn st.query@ st.query_len@ has-text? or
                ct-tb st.doc@ + ct-tb-n @ st.doc@ - st.query@ st.query_len@ has-text? or
                # (a file's private words, __NAME, left out but for a query
                # starting with __)
                ka kn "__" starts_with? not
                st.query@ st.query_len@ "__" starts_with? or and
                if
                    ct-tb-n @
                    let s in
                        ka kn tb-append
                        24 kn - 0 max for ' ' tb-byte end
                        ' ' tb-byte st.effect@ st.effect_len@ ef-one-line tb-append
                        "  [" tb-append st.path@ dup strlen tb-append ':' tb-byte
                        st.line@ tb-dec "]\n" tb-append
                        1 ct-tb s + ct-tb-n @ s - write-all
                        ct-tb-n s !
                    end
                    1 st.shown+!
                end
            end
        end
        # (anything else ends the comment)
        0 st.effect_len! 0 st.above! 0 st.open! ct-tb-n st.doc@ !
    end
end

# The stdlib's .sl files (paths).
[*] -> [* | list:CtList]
word stdlib-files
    1 incs entry text-of
    list-make
    let da dn files in
        # (the directory without its / for its files' paths)
        dn ct-alloc
        let p in
            da p dn 1 - copy-bytes
            p dn + 1 - 0 u8!
            p files sl-files
        end
        files
    end
end

# A regular file (a link followed).
[* | path:ptr] -> [* | bool]
word reg-file?
    Stat.size ct-alloc
    let p st:Stat in
        p st syscall.newstat 0 < if 0 ret end
        st.mode@ 0xf000 band 0x8000 ==
    end
end

# DIR/NAME (NAME when dir_n is 0), a string.
[*, dir:ptr, dir_n:int, name:ptr | name_n:int] -> [* | str:StrRec]
word import-cand
    ct-tb-n @
    let da dn na nn s in
        dn if da dn tb-append '/' tb-byte end
        na nn tb-append
        ct-tb s + ct-tb-n @ s - ct-str
        ct-tb-n s !
    end
end

# A line of a file --docs FILE reads: an `import NAME` line's file (and
# what it imports) added to the files, NAME looked for in the importing file's
# directory, ., ./stdlib, the -I directories, the compiler's root and its
# stdlib.
[*, addr:ptr, n:int, files:CtList, includes:CtList, dir:ptr | dir_n:int] -> [*]
word docs-import-line
    let a n l il da dn in
        0 while dup n < and-if a over + u8@ is? [32 | 9] end do 1 + end
        let i in
            n i - 7 <= if ret end
            a i + 6 "import" s= not if ret end
            a i + 6 + u8@ is? [32 | 9] not if ret end
            6 i+!
            while i n < and-if a i + u8@ is? [32 | 9] end do 1 i+! end
            i while dup n < and-if a over + u8@ 32 > end do 1 + end
            a i + swap i -
        end
        list-make
        let na nn cl in
            nn 0 == if ret end
            na u8@ '/' == if
                cl 1 0 0 na nn import-cand list-push
            else
                cl 1 da dn na nn import-cand list-push
                cl 1 0 0 na nn import-cand list-push
                cl 1 "stdlib" na nn import-cand list-push
                0
                let k in
                    while k il @ < do
                        cl 1 il k list-text na nn import-cand list-push
                        1 k+!
                    end
                end
                cl 1 0 incs entry text-of na nn import-cand list-push
                cl 1 1 incs entry text-of na nn import-cand list-push
            end
            0 0
            let k found in
                while k cl @ < found not and do
                    cl k list-text drop
                    dup reg-file? if l il rot docs-imports 1 found! else drop end
                    1 k+!
                end
            end
        end
    end
end

# --docs FILE: the file (a C string) and what it imports added to the
# files, each once, as their real paths.
[*, files:CtList, includes:CtList | path:ptr] -> [*]
word docs-imports
    let l il p in
        p dup strlen real-path-of
        let ra rn in
            rn 0 == if ret end
            l ra rn list-index-text 0 >= if ret end
            ra rn ct-str
        end
        let rec in
            l 1 rec list-push
            rec str-text
            let ra rn in
                rn while dup 0 > and-if ra over + 1 - u8@ '/' != end do 1 - end
                1 - 0 max ra swap
                let da dn in
                    ra file-read 0
                    let ta tn i in
                        while i tn < do
                            i
                            while dup tn < and-if ta over + u8@ '\n' != end do 1 + end
                            let e in
                                ta i + e i - l il da dn docs-import-line
                                e 1 + i!
                            end
                        end
                    end
                end
            end
        end
    end
end

# --docs: each word of the files with an effect above it, whose name or
# comment holds the query: its name, effect and place; then their count; exit.
[*, q-addr:ptr, q-n:int | files:CtList] -> [*]
word docs-list
    Docs.size ct-alloc
    let qa qn files st:Docs in
        st Docs.size 0 fill-bytes
        qa st.query! qn st.query_len!
        0 0
        let da dn in
            files sort-strings
            files @ for
                files files @ r@ - list-text drop
                let path in
                    # (the words of the lints are their own)
                    path dup strlen "/plugins/lint/" has-text? if continue end
                    path st.path! 0 st.line!
                    0 st.effect_len! 0 st.above! 0 st.open! ct-tb-n @ st.doc!
                    path file-read 0
                    let ta tn i in
                        while i tn < do
                            i
                            while dup tn < and-if ta over + u8@ '\n' != end do 1 + end
                            let e in
                                1 st.line+!
                                ta i + e i - st docs-line
                                e 1 + i!
                            end
                        end
                    end
                    ct-tb-n st.doc@ !
                end
            end
        end
        ct-tb-n @
        let s in
            "[info] docs entries: " tb-append st.shown@ tb-dec '\n' tb-byte
            2 ct-tb s + ct-tb-n @ s - write-all
        end
        0 exit
    end
end

# --docs, with the query --docs-query gives (the last, before or after
# --docs).
[*] -> [*]
word docs-option
    0 0 1
    let qa qn i in
        while i argc < do
            argv i 8 * + @ dup strlen
            let xa xn in
                xa xn "--docs-query" s= i 1 + argc < and if
                    1 i+!
                    argv i 8 * + @ dup strlen qn! qa!
                end
                xa xn "--docs-query=" starts_with? if xa 13 + qa! xn 13 - qn! end
            end
            1 i+!
        end
        qa qn stdlib-files docs-list
    end
end

# BEGIN DIAGNOSTIC EXPLAIN
# --explain's text of each code, after a line "~~~ CODE".
[*] -> [*, addr:ptr | n:int]
word dg-explain
    "~~~ c-header-effect\nc-header-effect\ncategory: compilation_error, phase: compile\n\nWith `--emit-header` a word's effect gives its C function's parameters and result, and the stack check found that the word takes or leaves other cells than the comment says. Correct the comment, or the word.\n~~~ c-header-name\nc-header-name\ncategory: compilation_error, phase: compile\n\n`--emit-header` gives a word's C function the word's own name, and this one is C's: a keyword, a function or type of the C library, a C function the program calls, or a name the assembly uses. A library with a function of such a name would take the place of C's own. Rename the word (or the struct, enum or kind), or give `--emit-header-prefix P`, which is put before every name.\n~~~ cimport-unreadable\ncimport-unreadable\ncategory: import_error, phase: import\n\nAn `import` or `cimport` could not be resolved or read. Imports are searched relative to the importing file, then in the include paths (-I, `.`, `./stdlib` and the compiler's stdlib).\n~~~ compilation-aborted\ncompilation-aborted\ncategory: compilation_error, phase: compile\n\nThe compilation stopped (too many errors, or a failure without a more precise code).\n~~~ compilation-failed\ncompilation-failed\ncategory: compilation_error, phase: compile\n\nThe compilation stopped (too many errors, or a failure without a more precise code).\n~~~ ct-argument-invalid\nct-argument-invalid\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-argument-type\nct-argument-type\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-asm-failed\nct-asm-failed\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-collection-empty\nct-collection-empty\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-control-flow-invalid\nct-control-flow-invalid\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-diagnostic-raised\nct-diagnostic-raised\ncategory: ct_diagnostic, phase: ct-diagnostic\n\nCompile-time code raised this error on purpose (ct-parser-error and friends).\n~~~ ct-event-handler-invalid\nct-event-handler-invalid\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-extern-unavailable\nct-extern-unavailable\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-index-out-of-range\nct-index-out-of-range\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-jit-failed\nct-jit-failed\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-loop-index-unavailable\nct-loop-index-unavailable\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n\nnote: `i` is only valid while executing an active `for ... end` loop body\nhelp: move `i` into the body of a `for ... end` loop\nhelp: if you need a manual counter, track it in a variable\n~~~ ct-map-immutable\nct-map-immutable\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-map-key-invalid\nct-map-key-invalid\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-memory-fault\nct-memory-fault\ncategory: ct_execution_error, phase: ct-execution\n\nCompile-time code read or wrote memory it may not use: a bad address (a number used as a pointer, memory already freed) or a native stack overflow (deep recursion in :asm code). It is reported at the op of compile-time code that faulted, with the compile-time words running.\n~~~ ct-memory-limit\nct-memory-limit\ncategory: ct_execution_error, phase: ct-execution\n\nParsing and the compile-time code it runs needed more memory than --ct-memory-limit allows (8192 MB by default), or compile-time code could not map the memory it asked for.\n~~~ ct-note-raised\nct-note-raised\nkind: warning\n\n~~~ ct-parser-error-raised\nct-parser-error-raised\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ ct-recursion-limit\nct-recursion-limit\ncategory: ct_execution_error, phase: ct-execution\n\nCompile-time code called itself, directly or not, more deeply than --ct-max-depth allows (1000 nested calls by default): usually a recursive word or macro without a base case.\n~~~ ct-rstack-unbalanced\nct-rstack-unbalanced\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-runtime-call-invalid\nct-runtime-call-invalid\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-runtime-only-target\nct-runtime-only-target\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-stack-overflow\nct-stack-overflow\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-stack-underflow\nct-stack-underflow\ncategory: ct_execution_error, phase: ct-execution\n\nA word run at compile time took more values than the compile-time stack held.\n\nnote: a compile-time word popped more values than were available\nhelp: check the stack effect of preceding words\nhelp: add missing literals/values before this operation\n~~~ ct-time-limit\nct-time-limit\ncategory: ct_execution_error, phase: ct-execution\n\nCompile-time code took more CPU time than --ct-time-limit allows (60 s unless given): usually a compile-time loop that does not end.  It is reported at the op of compile-time code that ran at the limit, with the compile-time words running.\n~~~ ct-uncaught-throw\nct-uncaught-throw\ncategory: ct_execution_error, phase: ct-execution\n\nCompile-time code threw an error (except.sl's `throw`) that no `try` around it catches.  It is reported at the call that threw it, with the error's message and code.\n~~~ ct-warning-raised\nct-warning-raised\nkind: warning\n\n~~~ ct-word-failed\nct-word-failed\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-word-unavailable\nct-word-unavailable\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ definition-argument-invalid\ndefinition-argument-invalid\ncategory: definition_error, phase: definition\n\nA definition or a compile-time change to one is invalid: conflicting modifiers, a bad argument to a ct-def-* word, or a definition owned by someone else.\n~~~ definition-argument-type\ndefinition-argument-type\ncategory: definition_error, phase: definition\n\nA definition or a compile-time change to one is invalid: conflicting modifiers, a bad argument to a ct-def-* word, or a definition owned by someone else.\n~~~ definition-const-invalid\ndefinition-const-invalid\ncategory: definition_error, phase: definition\n\nA definition or a compile-time change to one is invalid: conflicting modifiers, a bad argument to a ct-def-* word, or a definition owned by someone else.\n~~~ definition-flags-conflict\ndefinition-flags-conflict\ncategory: definition_error, phase: definition\n\nA definition or a compile-time change to one is invalid: conflicting modifiers, a bad argument to a ct-def-* word, or a definition owned by someone else.\n~~~ definition-kind-invalid\ndefinition-kind-invalid\ncategory: definition_error, phase: definition\n\nA definition or a compile-time change to one is invalid: conflicting modifiers, a bad argument to a ct-def-* word, or a definition owned by someone else.\n~~~ definition-modifier-error\ndefinition-modifier-error\ncategory: definition_error, phase: definition\n\nA modifier defined with ct-modifier-define refused the definition it was written with: its handler called ct-modifier-error. The message is the handler's, and the error is at the modifier:\n\n    word leaf-h drop \"leaf words call no other word\" ct-modifier-error end\n    compile-only\n\nSee the reference's user-defined modifiers.\n~~~ definition-modifier-invalid\ndefinition-modifier-invalid\ncategory: definition_error, phase: definition\n\nA definition or a compile-time change to one is invalid: conflicting modifiers, a bad argument to a ct-def-* word, or a definition owned by someone else.\n~~~ definition-owned\ndefinition-owned\ncategory: definition_error, phase: definition\n\nA definition or a compile-time change to one is invalid: conflicting modifiers, a bad argument to a ct-def-* word, or a definition owned by someone else.\n~~~ definition-pure-error\ndefinition-pure-error\ncategory: definition_error, phase: definition\n\nA word marked pure does something a pure word may not: it reads or writes memory other than its own locals' cells (`@`, `!` on an address it was given), makes a list, or calls a word that is not marked pure (I/O, syscalls, allocation). The error is at that op and names it:\n\n    [* | addr:ptr] -> [* | any]\n    word peek @ end\n    pure                 # 'peek' is pure, but it reads memory with '@'\n\nThe stdlib's integer and stack words are pure. An :asm word marked pure is looked at too, where what it does can be followed: it may not store outside its own stack or make a system call. Remove pure, or the op.\n~~~ definition-source-invalid\ndefinition-source-invalid\ncategory: definition_error, phase: definition\n\nA definition or a compile-time change to one is invalid: conflicting modifiers, a bad argument to a ct-def-* word, or a definition owned by someone else.\n~~~ definition-unknown\ndefinition-unknown\ncategory: definition_error, phase: definition\n\nA ct-def-* word was given the name of a definition that does not exist (yet). `ct-def-find` gives nil for one.\n~~~ effect-invalid\neffect-invalid\ncategory: definition_error, phase: definition\n\nWhat stands in the brackets above a word is no effect. It has the types of the cells the word takes, `->`, and the types of those it leaves: `[*, int | int] -> [* | int]`. A name goes before its type (`n:int`), code is `(int -> int)`, the return stack's effect comes behind it as `R:[* | int] -> [*]`. An effect stands above a word, not above an import, a const or a struct.\n~~~ effect-wrong\neffect-wrong\ncategory: definition_error, phase: definition\n\nThe word takes or leaves another number of cells than the effect above it says, or a cell of another type, or the effect names a type there is none of. Correct the effect, or the word.  A word that leaves as many cells as a loop has rounds says so with `...`: `[* | n:int] -> [*, ...]`.\n~~~ embed-unresolved\nembed-unresolved\ncategory: import_error, phase: import\n\nThe file of an `embed NAME \"path\"` was not found or cannot be read. Its path is searched as an import's: relative to the file with the `embed`, then in the include paths (-I, `.`, `./stdlib` and the compiler's stdlib).\n~~~ emission-bss-list-invalid\nemission-bss-list-invalid\ncategory: emission_error, phase: emit\n\nCode generation failed: the program uses a word that does not exist, a compile-time-only word, a construct only compile time supports, or an extern call it cannot lower.\n~~~ emission-compile-only-word\nemission-compile-only-word\ncategory: emission_error, phase: emit\n\nCode generation failed: the program uses a word that does not exist, a compile-time-only word, a construct only compile time supports, or an extern call it cannot lower.\n\nnote: compile-time-only words cannot be emitted into runtime code\nhelp: replace with a runtime word, or run the caller at compile time\nhelp: remove `compile-only` if runtime use is intended\n~~~ emission-early-return-depth\nemission-early-return-depth\ncategory: emission_error, phase: emit\n\nA return with an error (`?ret`, `fail-ret`) in a word that says nothing of one. The word leaves zeros for its other results and the error on top, whatever the stack holds there: so its effect has to have the error last, and how deep the stack is there has to be known.\n\n    [* | path:str] -> [*, n:int | err:Err]\n    word text-length file_read ?ret let text:str in text.len text str_free end 0 end\n\nIn a word without an effect the stack has to be as deep as at its other returns. After a `call` or `qcall` the depth is known when the type says what the code does: `what:ptr(int -> int)`. `main` has an exit code last: end it with a message there, `?fail \"cannot read it\"` (except.sl).\n~~~ emission-entry-mode-invalid\nemission-entry-mode-invalid\ncategory: emission_error, phase: emit\n\nCode generation failed: the program uses a word that does not exist, a compile-time-only word, a construct only compile time supports, or an extern call it cannot lower.\n~~~ emission-extern-signature\nemission-extern-signature\ncategory: emission_error, phase: emit\n\nCode generation failed: the program uses a word that does not exist, a compile-time-only word, a construct only compile time supports, or an extern call it cannot lower.\n\nnote: extern signature metadata does not match declared stack arity\nhelp: align extern type list length with declared input count\n~~~ emission-extern-variadic-count\nemission-extern-variadic-count\ncategory: emission_error, phase: emit\n\nCode generation failed: the program uses a word that does not exist, a compile-time-only word, a construct only compile time supports, or an extern call it cannot lower.\n\nnote: variadic extern lowering requires an explicit literal variadic arg count\nhelp: push a literal count before the variadic extern word\nhelp: example: `2 printf` means two extra variadic arguments\n~~~ emission-inline-invalid\nemission-inline-invalid\ncategory: emission_error, phase: emit\n\nCode generation failed: the program uses a word that does not exist, a compile-time-only word, a construct only compile time supports, or an extern call it cannot lower.\n~~~ emission-main-missing\nemission-main-missing\ncategory: emission_error, phase: emit\n\nA program (the default `--artifact exe`) needs a word named `main`.\n~~~ emission-op-unsupported\nemission-op-unsupported\ncategory: emission_error, phase: emit\n\nCode generation failed: the program uses a word that does not exist, a compile-time-only word, a construct only compile time supports, or an extern call it cannot lower.\n~~~ emission-symbol-collision\nemission-symbol-collision\ncategory: emission_error, phase: emit\n\nCode generation failed: the program uses a word that does not exist, a compile-time-only word, a construct only compile time supports, or an extern call it cannot lower.\n~~~ emission-top-level-form\nemission-top-level-form\ncategory: emission_error, phase: emit\n\nCode generation failed: the program uses a word that does not exist, a compile-time-only word, a construct only compile time supports, or an extern call it cannot lower.\n~~~ emission-unknown-word\nemission-unknown-word\ncategory: emission_error, phase: emit\n\nA definition that is compiled into the program uses a word that is not defined. A close name is suggested when there is one. Words are resolved when a definition is emitted, so a forward reference to a word defined later works.\n\nhelp: check spelling and ensure the word is defined/imported before use\nhelp: if this word is compile-time only, avoid calling it from runtime code\n~~~ emit-no-input\nemit-no-input\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ eval-sandboxed\neval-sandboxed\ncategory: ct_execution_error, phase: ct-execution\n\nA sandboxed eval (libl2's l2_ctx_set_sandbox) refused code outside the stdlib that would reach past L2: an :asm definition, extern or cimport, a call of a C function, or syscall, call or jmp.  The stdlib's own words still work.\n~~~ event-bus-disabled\nevent-bus-disabled\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ event-handler-failed\nevent-handler-failed\ncategory: recovery_error, phase: recovery\n\nAn error handler (ct-recovery-*) misused the recovery API.\n~~~ event-stream-output-failed\nevent-stream-output-failed\ncategory: event_stream_error, phase: event-stream\n\nThe --events-stream output could not be written.\n~~~ extern-type-invalid\nextern-type-invalid\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ format-kind-unknown\nformat-kind-unknown\ncategory: compilation_error, phase: compile\n\nA %v in a literal format (`x \"%v\\n\" printf`) prints its value by the value's\nkind, and here the kind is not known: the value came from memory or from a\nword whose effect does not say it, the definition's stack cannot be\nfollowed to the call (a runtime `match`, a varying effect), or the code runs\nat compile time, where values have no kinds.\n\nSay it with `as KIND` after the value, with a let name's or an input's kind\n(`let p:Point in`, `#f [* | p:Point] -> [*]`), put the call in a word of its\nown, or use the letter that fits (%d, %s, %p, %f).\n~~~ format-show-missing\nformat-show-missing\ncategory: compilation_error, phase: compile\n\nA %v's value is of a type that has no word to print it.  `derive show` after\nthe type (derive.sl), or `derive show for NAME` on a line of its own, makes\nNAME.show; or write it:\n\n  [*, sb:ptr | p:Point] -> [* | sb:ptr]\n  word Point.show let p:Point in p.x@ p.y@ \"(%d, %d)\" strbuf_printf end end\n~~~ frontend-entry-failed\nfrontend-entry-failed\ncategory: frontend_error, phase: frontend-entry\n\nA custom frontend (a `frontend` header naming an implementation and an entry word) could not be loaded or did not return a token list.\n~~~ frontend-entry-unavailable\nfrontend-entry-unavailable\ncategory: frontend_error, phase: frontend-entry\n\nA custom frontend (a `frontend` header naming an implementation and an entry word) could not be loaded or did not return a token list.\n~~~ frontend-header-invalid\nfrontend-header-invalid\ncategory: frontend_error, phase: frontend-header\n\nA custom frontend (a `frontend` header naming an implementation and an entry word) could not be loaded or did not return a token list.\n~~~ frontend-implementation-unavailable\nfrontend-implementation-unavailable\ncategory: frontend_error, phase: frontend-load\n\nA custom frontend (a `frontend` header naming an implementation and an entry word) could not be loaded or did not return a token list.\n~~~ frontend-invalid-result\nfrontend-invalid-result\ncategory: frontend_error, phase: frontend-entry\n\nA custom frontend (a `frontend` header naming an implementation and an entry word) could not be loaded or did not return a token list.\n~~~ import-malformed\nimport-malformed\ncategory: import_error, phase: import\n\nAn `import` or `cimport` could not be resolved or read. Imports are searched relative to the importing file, then in the include paths (-I, `.`, `./stdlib` and the compiler's stdlib).\n~~~ import-unreadable\nimport-unreadable\ncategory: import_error, phase: import\n\nAn `import` or `cimport` could not be resolved or read. Imports are searched relative to the importing file, then in the include paths (-I, `.`, `./stdlib` and the compiler's stdlib).\n~~~ import-unresolved\nimport-unresolved\ncategory: import_error, phase: import\n\nAn `import` or `cimport` could not be resolved or read. Imports are searched relative to the importing file, then in the include paths (-I, `.`, `./stdlib` and the compiler's stdlib).\n~~~ integrity-check-failed\nintegrity-check-failed\ncategory: tooling_error, phase: tooling\n\nA tool the compiler needs (nasm, a linker, a C compiler) is missing, or --check-integrity found a problem.\n~~~ internal-ct-exception\ninternal-ct-exception\ncategory: internal_error, phase: internal\n\nThe compiler hit a state it should never reach. This is a compiler bug: please report it with a minimal program that shows it.\n\nnote: unexpected exception while executing compile-time code\nhelp: re-run with a reduced repro and report this as a compiler bug\n~~~ internal-ct-vm\ninternal-ct-vm\ncategory: internal_error, phase: internal\n\nThe compiler hit a state it should never reach. This is a compiler bug: please report it with a minimal program that shows it.\n~~~ internal-emitter\ninternal-emitter\ncategory: internal_error, phase: internal\n\nThe compiler hit a state it should never reach. This is a compiler bug: please report it with a minimal program that shows it.\n\nnote: the emitter encountered an IR node it cannot lower\nhelp: check preceding macro/rewrite output for malformed ops\n~~~ internal-frontend-marker\ninternal-frontend-marker\ncategory: internal_error, phase: internal\n\nThe compiler hit a state it should never reach. This is a compiler bug: please report it with a minimal program that shows it.\n~~~ internal-import-directive\ninternal-import-directive\ncategory: internal_error, phase: internal\n\nThe compiler hit a state it should never reach. This is a compiler bug: please report it with a minimal program that shows it.\n~~~ internal-no-preloaded-source\ninternal-no-preloaded-source\ncategory: internal_error, phase: internal\n\nThe compiler hit a state it should never reach. This is a compiler bug: please report it with a minimal program that shows it.\n~~~ internal-optimizer\ninternal-optimizer\ncategory: internal_error, phase: internal\n\nThe compiler hit a state it should never reach. This is a compiler bug: please report it with a minimal program that shows it.\n~~~ internal-parser\ninternal-parser\ncategory: internal_error, phase: internal\n\nThe compiler hit a state it should never reach. This is a compiler bug: please report it with a minimal program that shows it.\n\nnote: the parser raised an unexpected internal exception\nhelp: re-run with a minimal reproduction and report this as a compiler bug\n~~~ kind-float-late\nkind-float-late\ncategory: compilation_error, phase: compile\n\n`+`, `-`, `*`, `/` or a comparison was compiled as the integer operator, and the stack check found that both of its sides are floats. The float word (`f+`) is chosen where the operator is read, from what is known there: a literal, a `let` name's or an input's kind, a word defined before. Write the float word, or say the kind before the operator:\n\n    word main area 2.0 * fputln 0 end    # area is defined after it\n    [*] -> [* | a:float]\n    word area 1.5 end\n~~~ kind-float-word\nkind-float-word\ncategory: compilation_error, phase: compile\n\nAn operator on two floats is the float word of its name (`f+` for `+`), which float.sl defines: `import float.sl`.\n~~~ language-pack-handle-invalid\nlanguage-pack-handle-invalid\ncategory: language_pack_error, phase: language-pack\n\nA language pack could not be registered, found or used.\n~~~ language-pack-invalid\nlanguage-pack-invalid\ncategory: language_pack_error, phase: language-pack\n\nA language pack could not be registered, found or used.\n~~~ language-pack-metadata-invalid\nlanguage-pack-metadata-invalid\ncategory: language_pack_error, phase: language-pack-metadata\n\nA language pack could not be registered, found or used.\n~~~ language-pack-unknown\nlanguage-pack-unknown\ncategory: language_pack_error, phase: language-pack\n\nA language pack could not be registered, found or used.\n~~~ let-field-unknown\nlet-field-unknown\ncategory: parser_error, phase: parse\n\nThe name after a dot of a `let` name with a struct's kind (`let p:Point in ... p.x@`) is no word of the struct: it has no such field, or the field has not that form (an array's elements are `p.tags@[]`, a struct in a struct has `p.pos.x@`).\n~~~ lexer-integer-out-of-range\nlexer-integer-out-of-range\ncategory: lexer_error, phase: parse\n\nAn integer literal does not fit 64 bits. Literals from -2^63 to 2^64-1 are accepted; 2^63 and above wrap to negative values (0xffffffffffffffff is -1).\n~~~ lexer-invalid-char-literal\nlexer-invalid-char-literal\ncategory: lexer_error, phase: tokenize\n\nThe source could not be split into tokens: a string, character or number is malformed.\n~~~ lexer-invalid-escape\nlexer-invalid-escape\ncategory: lexer_error, phase: tokenize\n\nA backslash in a string or character literal is followed by something that is no escape. They are \\n \\t \\r \\0 \\e \\a \\b \\f \\v \\\\ \\\" (\\' in a character literal), \\xHH, the byte of two hexadecimal digits, and \\u{H...}, the character of one to six. A backslash itself is written \\\\, as in the regex \"\\\\d+\".\n~~~ lexer-unterminated-char\nlexer-unterminated-char\ncategory: lexer_error, phase: tokenize\n\nThe source could not be split into tokens: a string, character or number is malformed.\n~~~ lexer-unterminated-string\nlexer-unterminated-string\ncategory: lexer_error, phase: tokenize\n\nThe source could not be split into tokens: a string, character or number is malformed.\n\nnote: string literal started but was never closed\nhelp: add a closing double quote (\")\nhelp: escape embedded quotes inside strings\n~~~ macro-body-invalid\nmacro-body-invalid\ncategory: macro_error, phase: macro-definition\n\nA macro could not be expanded: too few arguments, an expansion that does not end, or an invalid macro body or match pattern.\n~~~ macro-context-unavailable\nmacro-context-unavailable\ncategory: macro_error, phase: macro-definition\n\nA macro could not be expanded: too few arguments, an expansion that does not end, or an invalid macro body or match pattern.\n~~~ macro-expansion-limit\nmacro-expansion-limit\ncategory: macro_error, phase: macro-expansion\n\nMacro expansion did not end: a macro expands, directly or not, into itself (the nesting limit, --macro-expansion-limit), or a compile did more expansions than its budget allows (--max-expansions, a million by default), as a macro that expands into two copies of another, and so on, does.\n~~~ macro-insufficient-arguments\nmacro-insufficient-arguments\ncategory: macro_error, phase: macro-arguments\n\nA macro could not be expanded: too few arguments, an expansion that does not end, or an invalid macro body or match pattern.\n~~~ macro-signature-invalid\nmacro-signature-invalid\ncategory: macro_error, phase: macro-expansion\n\nA macro could not be expanded: too few arguments, an expansion that does not end, or an invalid macro body or match pattern.\n~~~ match-duplicate-pattern\nmatch-duplicate-pattern\nkind: warning\n\n~~~ match-no-clause\nmatch-no-clause\ncategory: macro_error, phase: match\n\nA macro could not be expanded: too few arguments, an expansion that does not end, or an invalid macro body or match pattern.\n~~~ match-pattern-invalid\nmatch-pattern-invalid\ncategory: macro_error, phase: match\n\nA macro could not be expanded: too few arguments, an expansion that does not end, or an invalid macro body or match pattern.\n~~~ match-runtime\nmatch-runtime\ncategory: emission_error, phase: emit\n\nCode generation failed: the program uses a word that does not exist, a compile-time-only word, a construct only compile time supports, or an extern call it cannot lower.\n~~~ parser-asm-invalid\nparser-asm-invalid\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ parser-asm-operand-clash\nparser-asm-operand-clash\ncategory: parser_error, phase: parse\n\nTwo operands of an `:asm` word that declares its operands are in one register: two inputs, or two outputs that the compiler stores (one value left twice, as `dup`'s, is not a clash), or two inputs of one name. Give each its own register; an output that is an input's value unchanged is written by the input's name alone, without a register (the body must then leave the input's register alone: `NAME:REG` is the register's value after the body):\n\n    [*, a:rax | b:rcx] -> [*, a, b | a]\n    :asm over2 { } ;\n~~~ parser-asm-operand-count\nparser-asm-operand-count\ncategory: parser_error, phase: parse\n\nAn `:asm` word declares its operands, `:asm NAME [*, a:REG | b:REG] -> [* | c:REG] { ... } ;`, and the effect above it takes or leaves another number of cells, or the declaration has more than 16 inputs or outputs. Make the two agree, or drop one of them: the registers may stand in the effect above the word.\n~~~ parser-asm-operand-register\nparser-asm-operand-register\ncategory: parser_error, phase: parse\n\nAn operand of an `:asm` word that declares its operands names a register that is not one, or one the compiler keeps (rsp the native stack, rbp the frames of `let`, r12 the data stack, r13 the return stack), or an output has no register: one that is not an input's value left in its cell is written `name:REG`. The registers are rax rbx rcx rdx rsi rdi r8 r9 r10 r11 r14 r15 and xmm0-xmm15:\n\n    [*, a:any:xmm1 | b:any:xmm0] -> [* | c:any:xmm1]\n    :asm f+ { addsd xmm1, xmm0 } ;\n~~~ parser-bss-list-invalid\nparser-bss-list-invalid\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ parser-control-frame-invalid\nparser-control-frame-invalid\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ parser-control-mismatch\nparser-control-mismatch\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n\nnote: a control keyword tried to close a different control frame\nhelp: verify proper control flow order: `while ... do ... end`, `if ... else ... end`, `for ... end`\nhelp: check source location notes for where the block was opened\n~~~ parser-control-unclosed\nparser-control-unclosed\ncategory: parser_error, phase: parse\n\nThe file ended with an `if`, `for`, `while`, `begin` or `let` block still open.\n\nnote: control-flow blocks must be explicitly closed\nhelp: add missing `end` tokens for open `if`/`else`/`for`/`while`/`begin` blocks\n~~~ parser-control-underflow\nparser-control-underflow\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n\nnote: a control keyword appeared without a matching opener\nhelp: ensure `else` follows an `if`, and `do` follows `while`\nhelp: check that every control block starts before it is closed\n~~~ parser-defer-effect\nparser-defer-effect\ncategory: parser_error, phase: parse\n\nA `defer BODY end`'s body changes the data stack, or takes values from below it: it runs where its scope is left, with whatever is on the stack there, so it must be `[*] -> [*]` (leave the stack as it found it). Keep what it needs in a `let` local of the scope and drop what it makes.\n~~~ parser-defer-invalid\nparser-defer-invalid\ncategory: parser_error, phase: parse\n\nA `defer BODY end` is malformed or misplaced: its body has no `ret`, `?ret`, `?fail`, `break`, `continue` or `defer` (it runs where its scope is left) and closes with `end`; it is inside a definition (not in compile-time code, not in a macro's expansion); a scope has 64 defers at most. An `arena-scope BODY end` is too inside a definition and needs arena.sl imported.\n~~~ parser-definition-name-missing\nparser-definition-name-missing\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ parser-definition-name-reserved\nparser-definition-name-reserved\ncategory: parser_error, phase: parse\n\nA word is given the name of a keyword (if, for, again, end, ...). Where it is called the keyword would be read instead: give it another name.\n~~~ parser-definition-scan-failed\nparser-definition-scan-failed\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ parser-definition-terminator\nparser-definition-terminator\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ parser-definition-unclosed\nparser-definition-unclosed\ncategory: parser_error, phase: parse\n\nThe file ended inside a definition: an `end` (or `;` for `:asm`) is missing.\n\nnote: a definition was opened but not closed before end-of-file\nhelp: add a matching `end` for the current definition\n~~~ parser-directive-invalid\nparser-directive-invalid\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ parser-early-return-invalid\nparser-early-return-invalid\ncategory: parser_error, phase: parse\n\n`?fail` takes its message, a string literal after it: `?fail \"cannot save\"`.\n~~~ parser-effect-clause-invalid\nparser-effect-clause-invalid\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ parser-extern-invalid\nparser-extern-invalid\ncategory: parser_error, phase: parse\n\nThe declaration of a C function is not in one of the forms `extern RET NAME(TYPE name, ...)`, `extern NAME INPUTS OUTPUTS` and `extern RET (*NAME)(TYPE name, ...)`, or that of a callback not in the form `callback RET NAME(TYPE name, ...)`. The third form is a function pointer's: the word NAME takes the arguments and, on top of them, the address of the C function to call. A parameter that is itself a function pointer is written `void*`.\n~~~ parser-kind-invalid\nparser-kind-invalid\ncategory: parser_error, phase: parse\n\nA `kind` is not one of its two forms, `type NAME BASE` and `type NAME (K1 K2 ...)`, names a kind already defined as another, or a kind's name after `as`, in `let NAME:KIND` or in a `kind` is not defined there. The kinds are int, ptr, flag, float, byte, str, any, the structs' names and those `kind` defines, each before its use.\n~~~ parser-label-invalid\nparser-label-invalid\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ parser-let-invalid\nparser-let-invalid\ncategory: parser_error, phase: parse\n\nA `let a b in ... end` block is malformed: its names end at `in`, each an identifier, none twice, a name's kind after a `:` (`n:int`, `s:str`) not missing; the block closes with `end`.\n~~~ parser-literal-invalid\nparser-literal-invalid\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ parser-loop-control-outside-loop\nparser-loop-control-outside-loop\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ parser-loop-index-invalid\nparser-loop-index-invalid\ncategory: parser_error, phase: parse\n\nA for loop's index cannot be read: `K loop-index` takes K, a literal right before it, smaller than the number of the definition's for loops around it (0 the innermost); a loop's name (`N for NAME in`) is an identifier; and a read needs the return stack's depth from its loop known (no word between with an R: effect that varies, or :asm code that sets r13).\n~~~ parser-macro-unterminated\nparser-macro-unterminated\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n\nnote: macro declarations must end with ';'\nhelp: add ';' at the end of the macro body\n~~~ parser-nested-definition\nparser-nested-definition\ncategory: parser_error, phase: parse\n\nA definition starts inside another one. Definitions cannot nest; usually the `end` of the previous definition is missing.\n~~~ parser-priority-invalid\nparser-priority-invalid\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n\nnote: priority directives must be immediately followed by a definition\nhelp: place `word`, `:asm`, `:py`, or `extern` right after `priority`\n~~~ parser-py-invalid\nparser-py-invalid\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ parser-struct-invalid\nparser-struct-invalid\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ parser-unexpected-end\nparser-unexpected-end\ncategory: parser_error, phase: parse\n\nAn `end` closes nothing: there is no open definition or block.\n\nnote: `end` must close an active definition or control block\nhelp: remove this `end` or add its matching opener earlier\nhelp: check nesting around `if`/`else`/`for`/`while`/`begin`/`word`\n~~~ parser-unexpected-eof\nparser-unexpected-eof\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n\nnote: the parser reached end-of-file before closing the current construct\nhelp: add the missing closing token such as `end`, `;`, `}`, `)`, or `]`\n~~~ parser-fill-unavailable\nparser-fill-unavailable\ncategory: parser_error, phase: parse\n\nA struct set as a whole, `T{ FIELD: VALUE ... }`, its fields as locals, `let { FIELD ... }:T in`, and a `const` of a struct or a list are words of a library: `import lang/fill.sl`.\n~~~ struct-fill-invalid\nstruct-fill-invalid\ncategory: ct_execution_error, phase: ct-execution\n\nWhat is between the { and } of `T{ FIELD: VALUE ... }`, or the value of a `const` of a struct or a list, is not right: a field is missing, unknown or given twice, its value is of another type, an array has another number of elements, or fixed data would hold an address in the memory of the compiler. Or among the names of a `let` `{ FIELD ... }:T` is not right: no such field, no type after the }, a name there twice, or a value that is no T's address. A field that has `= VALUE` in the declaration may be left out.\n\n    struct Point field x int = 0 field y int end\n    const A Point{ y: 2 }\n    const DAYS [ 31 28 31 ]\n\nSee \"A whole struct at once\" in docs/reference/types.md.\n~~~ parser-form-removed\nparser-form-removed\ncategory: parser_error, phase: parse\n\nThe form is of an older L2, another took its place.\n- `with a b in ... end` is `let a b in ... end`: `a` is the value (`a @` before), `V a!` sets it (`a V !` before), and `&a` is its address.\n- `N upto NAME in ... end` is `N for NAME in ... end`; `N upto ... end` is `N for i in i ... end`.\n- `LIST foreachwith x ... end` is `LIST foreach let x in ... end end`.\n\n`l2 migrate --write FILES` rewrites files.\n~~~ parser-word-pointer-invalid\nparser-word-pointer-invalid\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ plugin-invalid\nplugin-invalid\ncategory: preprocessor_error, phase: import\n\nA plugin (`-p NAME[=ARG]`) cannot be loaded as asked: it has no name, two plugins have the same name, or `-p` stands in a `flags` line (a plugin is loaded before the files are read: give it on the command line).\n~~~ plugin-not-found\nplugin-not-found\ncategory: import_error, phase: import\n\nNo file of the plugin named by `-p NAME[=ARG]` was found. A NAME with a `/` or ending in `.sl` is a path; another is `plugins/NAME.sl`, looked for next to where l2s runs, in `./stdlib`, in the include directories (-I) and in the compiler's stdlib.\n~~~ preprocessor-directive-invalid\npreprocessor-directive-invalid\ncategory: preprocessor_error, phase: preprocess\n\nA preprocessor directive (`#if`, `#ifdef`, `#else`, `#endif`, `flags`) is malformed or a conditional is not closed.\n~~~ preprocessor-flags-invalid\npreprocessor-flags-invalid\ncategory: preprocessor_error, phase: preprocess\n\nA preprocessor directive (`#if`, `#ifdef`, `#else`, `#endif`, `flags`) is malformed or a conditional is not closed.\n~~~ preprocessor-unterminated-conditional\npreprocessor-unterminated-conditional\ncategory: preprocessor_error, phase: preprocess\n\nA preprocessor directive (`#if`, `#ifdef`, `#else`, `#endif`, `flags`) is malformed or a conditional is not closed.\n~~~ program-rounds-exceeded\nprogram-rounds-exceeded\ncategory: compilation_error, phase: compile\n\nThe handlers of a program event still change the program after the most rounds it is published for (100 of program.parsed, 20 of program.checked): a handler runs again after each round that added source or replaced a body, so it must do that once (test `ct-def-exists?`, or look at the event's `round` or `added`; give a word a new body only when it differs).\n~~~ py-definition-failed\npy-definition-failed\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ recovery-module-removed\nrecovery-module-removed\ncategory: recovery_error, phase: recovery\n\nAn error handler (ct-recovery-*) misused the recovery API.\n~~~ recovery-operation-unavailable\nrecovery-operation-unavailable\ncategory: recovery_error, phase: recovery\n\nAn error handler (ct-recovery-*) misused the recovery API.\n~~~ recovery-restore-point-invalid\nrecovery-restore-point-invalid\ncategory: recovery_error, phase: recovery\n\nAn error handler (ct-recovery-*) misused the recovery API.\n~~~ recovery-retry-limit-exceeded\nrecovery-retry-limit-exceeded\ncategory: recovery_error, phase: recovery\n\nAn error handler (ct-recovery-*) misused the recovery API.\n~~~ reference-unknown\nreference-unknown\ncategory: reference_error, phase: lint\n\n--check-references found a call or `&name` of a word that does not exist, in a definition or macro body. Without the flag this is reported only if the definition is emitted or run.\n~~~ rewrite-control-invalid\nrewrite-control-invalid\ncategory: rewrite_error, phase: rewrite-control\n\nA rewrite rule (ct-rewrite-*) is invalid or failed while it ran.\n~~~ rewrite-expansion-limit\nrewrite-expansion-limit\ncategory: rewrite_error, phase: rewrite-application\n\nA rewrite rule (ct-rewrite-*) is invalid or failed while it ran.\n~~~ rewrite-guard-failed\nrewrite-guard-failed\ncategory: rewrite_error, phase: rewrite-guard\n\nA rewrite rule (ct-rewrite-*) is invalid or failed while it ran.\n~~~ rewrite-handle-invalid\nrewrite-handle-invalid\ncategory: rewrite_error, phase: rewrite-mutation\n\nA rewrite rule (ct-rewrite-*) is invalid or failed while it ran.\n~~~ rewrite-input-invalid\nrewrite-input-invalid\ncategory: rewrite_error, phase: rewrite-input\n\nA rewrite rule (ct-rewrite-*) is invalid or failed while it ran.\n~~~ rewrite-loop-detected\nrewrite-loop-detected\ncategory: rewrite_error, phase: rewrite-loop\n\nA rewrite rule (ct-rewrite-*) is invalid or failed while it ran.\n~~~ rewrite-max-steps\nrewrite-max-steps\ncategory: rewrite_error, phase: rewrite-max-steps\n\nA rewrite rule (ct-rewrite-*) is invalid or failed while it ran.\n~~~ rewrite-mutation-invalid\nrewrite-mutation-invalid\ncategory: rewrite_error, phase: rewrite-mutation\n\nA rewrite rule (ct-rewrite-*) is invalid or failed while it ran.\n~~~ rewrite-name-invalid\nrewrite-name-invalid\ncategory: rewrite_error, phase: rewrite-registration\n\nA rewrite rule (ct-rewrite-*) is invalid or failed while it ran.\n~~~ rewrite-pattern-invalid\nrewrite-pattern-invalid\ncategory: rewrite_error, phase: rewrite-registration\n\nA rewrite rule (ct-rewrite-*) is invalid or failed while it ran.\n~~~ rewrite-query-ambiguous\nrewrite-query-ambiguous\ncategory: rewrite_error, phase: rewrite-query\n\nA rewrite rule (ct-rewrite-*) is invalid or failed while it ran.\n~~~ rewrite-query-invalid\nrewrite-query-invalid\ncategory: rewrite_error, phase: rewrite-query\n\nA rewrite rule (ct-rewrite-*) is invalid or failed while it ran.\n~~~ source-cursor-eof\nsource-cursor-eof\ncategory: reader_error, phase: frontend-source\n\nA frontend read past the end of its source cursor.\n~~~ source-cursor-invalid-argument\nsource-cursor-invalid-argument\ncategory: frontend_error, phase: frontend-source\n\nA custom frontend (a `frontend` header naming an implementation and an entry word) could not be loaded or did not return a token list.\n~~~ static-assertion-failed\nstatic-assertion-failed\ncategory: ct_execution_error, phase: ct-execution\n\nA compile-time check's condition is false: `static-assert CODE \"message\" end` at the top level (the message is the error's), or `condition static-assert` in compile-time code.\n~~~ syntax-binding-unbound\nsyntax-binding-unbound\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ syntax-escape-invalid\nsyntax-escape-invalid\ncategory: lexer_error, phase: quotation\n\nThe source could not be split into tokens: a string, character or number is malformed.\n~~~ syntax-quotation-runtime\nsyntax-quotation-runtime\ncategory: emission_error, phase: emit\n\nCode generation failed: the program uses a word that does not exist, a compile-time-only word, a construct only compile time supports, or an extern call it cannot lower.\n~~~ syntax-splice-invalid\nsyntax-splice-invalid\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ syntax-unterminated-quotation\nsyntax-unterminated-quotation\ncategory: lexer_error, phase: quotation\n\nThe source could not be split into tokens: a string, character or number is malformed.\n~~~ syntax-unterminated-text\nsyntax-unterminated-text\ncategory: lexer_error, phase: quotation\n\nThe source could not be split into tokens: a string, character or number is malformed.\n~~~ token-hook-failed\ntoken-hook-failed\ncategory: lexer_error, phase: token-hook\n\nThe source could not be split into tokens: a string, character or number is malformed.\n~~~ token-hook-handler-invalid\ntoken-hook-handler-invalid\ncategory: lexer_error, phase: token-hook\n\nThe source could not be split into tokens: a string, character or number is malformed.\n~~~ tokenizer-config-invalid\ntokenizer-config-invalid\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ tool-unavailable\ntool-unavailable\ncategory: tooling_error, phase: tooling\n\nA tool the compiler needs (nasm, a linker, a C compiler) is missing, or --check-integrity found a problem.\n~~~ warning-address-zero\nwarning-address-zero\nkind: warning, on by default (off with -W no-kinds, --no-stack-check); an error under --check\n\nA word reads or writes at the address 0, where nothing is: the program stops there with a segmentation fault. The 0 is a literal, a const or a local that nothing else is stored in, and the word one that surely goes there: `@`, `!`, `u8@`, `u8!` and the like, `+!`, `cell@`, `memcpy`, `memset`, a struct's field:\n\n    0 @                          # the address is 0\n    0 let p:Point in p.x@ end    # so it is here\n\nA 0 that is only passed on is not told: `0 free`, `p 0 ==`, a pointer that may be none. Where the address 0 is meant (a machine without an operating system), `0 as ptr @` is not checked.\n\n`!` takes [addr value]. When the value is an address and the address a number, the two are swapped, which is told as warning-kinds, with what to write: `0 total !` is `total 0 !` or `0 total!`.\n~~~ warning-bare-types\nwarning-bare-types\nkind: warning, on by default for a List or Map that does not say of what (-W no-bare-types turns it off); each other ptr with -W bare-types, which -W all does not turn on\n\nTypes in the effects of a file do not say what they hold or point to: `List`, `Map` or `ptr` without a type in brackets. One warning for the file, with their number and the first. What is put in and taken out is not checked there. Write `List(Person)`, `Map(str int)`, `ptr(float)`; `List(any)` and `ptr(any)` say that nothing more is known.\n~~~ warning-divide-by-zero\nwarning-divide-by-zero\nkind: warning, on by default (off with -W no-kinds, --no-stack-check); an error under --check\n\n`/`, `%`, `u/`, `u%` or `*/` divides by a 0 that is a literal, a const or a local that nothing else is stored in: the program stops there with an arithmetic fault. Floats are left out: `f/` by 0.0 is an infinity. Where it is meant, `0 as int /` is not checked.\n~~~ warning-effect-missing\nwarning-effect-missing\nkind: warning, on by default (off with --no-effects, -W no-effect-missing)\n\nWords of a file of the program have no effect above them; one warning for the file, with their number and the first. Write it: `[*, int | int] -> [* | int]` on the line above the word, `[*] -> [*]` for a word that takes and leaves nothing. `main` needs none. --no-effects, or the line `no-effects` in the file, turns the warning off.\n~~~ warning-elif-condition\nwarning-elif-condition\nkind: lint, off by default (-W elif-condition, -W all or --lint)\n\nAn `if` that was meant to be in an elif's condition (-W elif-condition).  The first `if` after an `elif` is the elif's own:\n\n    n 7 == if 1\n    elif n 0 > if a u8@ '#' == else 0 end if 2      # wrong\n    else 3 end\n\nHere `n 0 >` is the elif's whole condition, the `end` closes the chain, and `if 2` tests what the chain left.  Give the condition a word of its own:\n\n    [*, a:ptr | n:int] -> [* | bool]\n    word starts-hash? 0 > if u8@ '#' == else drop 0 end end\n\n    n 7 == if 1\n    elif a n starts-hash? if 2\n    else 3 end\n\nor, where both sides may always run, join them with `and`.\n\nAlso told is a chain that ends with an elif's empty `if end`: everything after the `elif` is its condition then, the body too.\n~~~ warning-exit-code\nwarning-exit-code\nkind: lint, off by default (-W exit-code, -W all or --lint)\n\nThe program exits with a constant outside 0..255 (-W exit-code). The kernel keeps only the low 8 bits of an exit status, so `300` exits with 44 and `256` with 0.\n~~~ warning-extern-type-check\nwarning-extern-type-check\nkind: warning\n\nA call of an extern C function has fewer values on the stack than the function's arguments. --no-extern-type-check turns it off.\n~~~ warning-global-code\nwarning-global-code\nkind: warning, on by default (off with -W no-kinds, --no-stack-check); an error under --check\n\n`&NAME` is the address of a word's code. Of a global that is not where its value is: the global's name alone puts that address, so a read or a store at `&NAME` goes to the code of the word:\n\n    global total\n    &total @           # what the word's code begins with\n    total @            # the global's value\n    total 5 !          # or 5 total!\n\nTold where a word surely reads or writes there: `@`, `!`, `u8@`, `u8!` and the like, `+!`, `cell@`, `strlen`.\n~~~ warning-idiom\nwarning-idiom\nkind: lint, off by default (-W idiom, -W all or --lint)\n\nA sequence that does nothing or never changes (-W idiom): `0 if` (the body never runs), `1 if` or `while 1 do` (always true; an endless loop is `begin ... again`), `dup drop`, `swap swap`, and a `for` loop with an empty body.\n~~~ warning-implicit-compile-only\nwarning-implicit-compile-only\nkind: warning, on by default (-W no-implicit-compile-only turns it off)\n\nA word is compile-only only because it calls a compile-only word (a word marked `compile-only`, one made compile-only so, or a compile-time built-in such as `list-new`), and it is not marked `compile-only` or `immediate` itself. The program does not reach it (where it does, the call is the error emission-compile-only-word), so nothing else says the word cannot run in the program. The warning is at the call; mark the word `compile-only`, or remove the call:\n\n    word ctw 1 end\n    compile-only\n    word twice-ctw ctw 2 * end    # compile-only only because of ctw\n\nUsing an immediate word does not count: it runs while the word is read, and only the code it emits is the word's. A call of a compile-only word that an immediate word emits is reported at the immediate word, with a note naming it.\n~~~ warning-kinds\nwarning-kinds\nkind: an error where a word is given what it cannot take, else a warning (an error under --check); off with -W no-kinds, --no-stack-check\n\nA value of one kind is where another is asked. Kinds come from effects (`fd:Fd`), `let` names (`let p:Point in`), `as`, struct fields and literals; a value whose kind is not known fits everywhere, and kinds make no code:\n\n    type Fd int\n    [* | fd:Fd] -> [*]\n    word fd_close close drop end\n    word f let n:int in n fd_close end end    # an int where an Fd is asked\n\nA number literal fits any kind made over an integer, `ptr` and a struct's pointer fit each other, and the literal 0 fits a pointer. `n as Fd` says that the value is one. The arithmetic of integers warns on a float (`f+` adds floats) and on two addresses, and `if` on a float.\n\nThe effect of a word that takes a quotation or a word's address says what it calls it with, `cmp:(int int -> int)`: the kinds in the code given are checked against that. See `kind` in docs/reference/kinds.md.\n~~~ warning-local-address\nwarning-local-address\nkind: warning, on by default (off with -W no-kinds, --no-stack-check); an error under --check\n\nThe address of a local (`&x` of a `let` name) is still on the stack where its block ends or the word returns. The local's cell is then free for the next block or call, so a read through the address gives something else:\n\n    word f 1 let x in &x end @ puti cr end    # x's cell is gone at `end`\n\nUse the address inside the block, or return the value. For memory that lives longer, use `alloc` or a global.\n~~~ warning-local-hides-word\nwarning-local-hides-word\nkind: warning, on by default (-W no-local-hides-word turns it off)\n\nIn a `let` block NAME! sets the local NAME and NAME+! adds to it, also where a word of that name exists, of a library, of the program or of a global NAME. The local is what is meant most of the time, but not always, and the word is out of reach there:\n\n    [* | n:int] -> [*]\n    word tally! ... end\n    word f let tally in 1 tally! end end    # sets the local, tally! is not called\n\nGive the local another name. The word can then be called, and a reader sees which of the two it is. A library's locals are not reported for the words of the program.\n~~~ warning-main-effect\nwarning-main-effect\nkind: lint, off by default (-W main-effect, -W all or --lint)\n\n`main`'s effect says it leaves something other than one item (-W main-effect). The program's exit code is the top cell `main` leaves, and 0 when it leaves nothing.\n~~~ warning-maybe\nwarning-maybe\nkind: warning, on by default (-W no-maybe turns it off)\n\nA result that may be 0 (nothing found) or an error (a negative number), as the word's effect says with `T|0` or `T|Err`, is used before anything asked which it is: as an address, in arithmetic, or given to a word that wants what is there.\n\n    [* | int] -> [* | ptr|0]\n    word find-price 3 == if price else 0 end end\n\n    word show 3 find-price @ puti end              # reads address 0 when there is none\n    word show 3 find-price dup if @ puti else drop end end\n\nA comparison with a number, an `if`, `while`, `not`, `match`, `is?`, `and-if` and an `assert-...` are tests. A word that returns the value says so itself: `[* | int] -> [* | ptr|0]`. Where you know that it is there, write `as`: `3 find-price as ptr @`. -W maybe=all looks at the library's words too. The check is silent where it is not certain: see \"A result that may be missing\" in docs/reference/compilation.md.\n~~~ warning-memory\nwarning-memory\nkind: warning, on by default for memory freed twice or used after (-W no-memory turns it off); the rest with -W memory, which -W all does not turn on\n\nMemory that is used after it was freed, freed twice, or never freed: on one way through a word that frees it on another, or in each round of a loop (-W memory). Also a string literal that is freed, or a word's own buffer: the result of a word with `tmp` in its effect, such as int>str. With -W memory=all also memory that a word makes, does not return, store or give away, and never frees. What a called word does with its inputs is found from its code, or said by `own` in its effect. What a word leaves that runs a limited number of times (main, and what only main calls) is not told, as the memory goes with the program, but what is lost in each round of a loop is, unless a number in the code says that there are fewer than 16. -W memory=all ends with how many words could not be followed (with -v: which, and why):\n\n    word greet\n        let n in\n            n int>str \" times\" str_cat let a k in\n                n 0 < if ret end             # a is not freed here\n                a k puts a k str_free\n            end\n        end\n    end\n\nFree it on each way (`defer a k str_free end` does), or return it with `own` in the effect.\n~~~ warning-memory-marks\nwarning-memory-marks\nkind: warning, off by default (-W memory=marks)\n\nAn effect without `own` where the word returns new memory or frees an input, or with it where it does not. See \"Who frees it\" in docs/reference/definitions.md.\n~~~ warning-modifier\nwarning-modifier\nkind: warning\n\nA modifier defined with ct-modifier-define warned about the definition it was written with (its handler called ct-modifier-warning). The message is the handler's, and the warning is at the modifier. --Werror makes it an error.\n~~~ warning-must-use\nwarning-must-use\nkind: warning, on by default (-W no-must-use turns it off; an error under --check)\n\nThe result of a word marked must-use (one that allocates what it returns, for example), or of a word whose effect says that it can fail (its last result is an `Err`), is dropped right after the call. Handle the result, or drop it on purpose with `ignore`, which is `drop` with no warning:\n\n    \"out.txt\" O_RDONLY 0 open_file ?ret # the descriptor; an error goes to the caller\n    close ignore                         # the close's error not wanted\n\nThe warning is at the drop. --check makes it an error.\n~~~ warning-null-read\nwarning-null-read\nkind: warning, on by default (-W no-null-read turns it off)\n\nOne side of an `and` or `or` tests whether a pointer is 0 and the other reads through it. Both sides always run, so it is read when it is 0 too:\n\n    n 0 != n.value@ 2 == and                 # crashes when n is 0\n    n 0 != and-if n.value@ 2 == end          # reads n only when it is not 0\n    n 0 == or-if n.value@ 2 == end           # the same for an `or`\n\n`and-if` and `or-if` are of short_circuit.sl.\n~~~ warning-redefine\nwarning-redefine\nkind: warning, off by default (-W redefine or -W all)\n\nA word is defined again (-W redefine). The later definition replaces the earlier one for code compiled after it, unless the earlier one has a higher `priority`.\n~~~ warning-return-stack\nwarning-return-stack\nkind: warning\n\n--check-rstack's static check: a word's paths leave the return stack unbalanced (a >r without its r>).\n~~~ warning-self-recursion\nwarning-self-recursion\nkind: lint, off by default (-W self-recursion, -W all or --lint)\n\nA word calls itself before any branch or `ret` (-W self-recursion). The call is compiled as a tail jump, so the word loops forever instead of overflowing the return stack:\n\n    word f f end\n\nGuard the recursive call with a condition.\n~~~ warning-skipped-else\nwarning-skipped-else\nkind: warning, on by default (-W no-skipped-else turns it off)\n\nAn `else` stands alone on a line of the text an `ifdef` or `ifndef` leaves out, and belongs to no `if`. The other branch of an ifdef begins with `elsedef`; an `else` is a part of the text left out, so neither branch is compiled:\n\n    ifdef FAST\n    word step 8 end\n    elsedef\n    word step 1 end\n    endif\n~~~ warning-stack-check\nwarning-stack-check\nkind: warning\n\nA call takes more values than the calling word has on its stack at that point (main starts empty, a word with an effect with its inputs), or a word with a declared effect leaves another number of values. --no-stack-check turns it off.\n~~~ warning-stack-checkpoint\nwarning-stack-checkpoint\nkind: warning, on by default (off with --no-stack-check); an error under --check\n\nThe stack is not what a checkpoint says. A comment `#: [*, a | b:KIND]` in a word lists the word's own cells at that place (its inputs too), the top one last; an item with a kind is checked against the cell's and gives it to a cell whose kind is not known:\n\n    [*, w:int | h:int] -> [* | a:int]\n    word area\n        over over    #: [*, w, h, w | h]\n        * nip nip    #: [* | a:int]\n    end\n\nAfter `...` only the cells on top are listed (`#: [*, ... | s:str]`). A word the stack check does not follow (one with a runtime `match`, one whose effect varies) has no checkpoints: the depth is not known there.\n~~~ warning-suspicious\nwarning-suspicious\nkind: warning, on by default (-W no-suspicious turns it off)\n\nThe types fit, and yet this cannot be meant. The compiler follows each value of a word and tells:\n\n- a test that is always true or always false: a byte compared with 256, `n 1 == n 2 == and`, `n 1 != n 2 != or`, or one that a test before it has settled (`n 3 == if ... elif n 3 == if`)\n- both sides of an operator the same value (`a a ==`), both sides of an `if` the same code\n- `and` or `or` with a number that is not 0 or 1: they take yes or no, the bits are `band` and `bor`\n- a shift by more than 63, a number that does not fit where it is stored (`p 300 u8!`), a result thrown away at once (`+ drop`)\n- a local that is set and never read, set again before anything read it, or stored in itself\n- an `if` with nothing in it (a comment inside says that it is meant)\n- code right after a `ret`, `break`, `continue` or the `again` of a loop that nothing leaves\n- a loop whose test looks at nothing that the loop changes\n- a `for` whose last round reads or writes past the end of a block, or that stores 8 bytes at every byte (`p i + i !`)\n- a read or write past the end of a block whose size is known, a read of memory from `halloc` that nothing was written to, an `alloc` freed with another size\n- two arguments in each other's places: locals `stop start` given to a word that takes `start stop`\n\nIt is told only where it is certain.\n~~~ warning-stack-effect\nwarning-stack-effect\nkind: warning\n\nThe stack-effect check: a word's paths leave different depths, its net effect is not what the effect above it (or a declared one) says, or it reaches deeper than the inputs it lists. A loop whose body takes or leaves cells, a number of times nobody knows, is told too, when the effect gives fixed numbers or a round takes the caller's cells; a word that takes or leaves as many cells as a count says has `...` in its effect.\n\nCode given to a word (`q( ... )`, `&WORD`) is told when it takes or leaves another number of cells than the word's effect says it is called with, `cmp:(int int -> int)`, or the type of a struct's field, `field done ptr(int -> )`. --no-stack-check turns the check off.\n~~~ warning-unreachable\nwarning-unreachable\nkind: lint, off by default (-W unreachable, -W all or --lint)\n\nCode follows `ret`, or a call of `exit`, `die`, `abort` or `abort_msg`, in the same block (-W unreachable). It never runs:\n\n    word f 1 ret 2 end\n~~~ warning-unused\nwarning-unused\nkind: lint, off by default (-W unused, -W all or --lint)\n\nA word defined in the program's own files is never used (-W unused): no definition calls it and its name appears nowhere else in those files.  Words that a macro or compile-time code made and named are left out (a struct is named as one), and so are words tagged \"used\" (ct-def-tag), as those with test.sl's `test` after their end.\n~~~ warning-unused-import\nwarning-unused-import\nkind: lint, off by default (-W unused-import, -W all or --lint)\n\nNo word, macro or constant defined by an imported file (or the files it imports) is named in the file that imports it (-W unused-import).\n"
end

# END DIAGNOSTIC EXPLAIN

# --explain CODE: the code's text printed (exit 0), or an error
# naming the closest code (exit 2).
[*, addr:ptr | n:int] -> [*]
word explain
    dg-explain 0 0 99
    let ca cn ta tn best bn bd in
        cn 3 / 1 max 3 min
        let lim in
            0
            let i in
                while i tn < do
                    # (a line "~~~ CODE", the text up to the next)
                    ta i + 4 + 0
                    let na nl in
                        while na nl + u8@ '\n' != do 1 nl+! end
                        na nl + 1 + 0
                        let xa xl in
                            while xa xl + ta tn + < and-if xa xl + 3 "~~~" s= not end do
                                1 xl+!
                            end
                            na nl ca cn s= if
                                1 xa xl write-all 0 exit
                            end
                            ca cn na nl lim osa
                            let d in
                                d bd < or-if
                                    d bd == bn 0 > and and-if na nl best bn strcmp 0 < end
                                end
                                if na best! nl bn! d bd! end
                            end
                            xa xl + ta - i!
                        end
                    end
                end
            end
            ct-tb-n @
            let s in
                "error: unknown diagnostic code '" tb-append ca cn tb-append "'" tb-append
                bd lim <= if
                    "; did you mean '" tb-append best bn tb-append "'?" tb-append
                end
                "\n" tb-append
                2 ct-tb s + ct-tb-n @ s - write-all
            end
            2 exit
        end
    end
end

# --check-integrity: l2s's own tables hold what its code relies on
# (each diagnostic code registered once, --explain knows each).
[*] -> [*]
word check-integrity
    0 dg-cats
    let bad ta tn in
        begin
            tn 0 <= if break end
            0
            let k in
                while k tn < and-if ta k + u8@ '\n' != end do 1 k+! end
                ta k 0 tab-field
                let ca cn in
                    # (registered again further on?)
                    ta k + tn k -
                    let ra rn in
                        while rn 0 > do
                            1 ra+! -1 rn+!
                            0
                            let j in
                                while j rn < and-if ra j + u8@ '\n' != end do 1 j+! end
                                ra j 0 tab-field ca cn s= if
                                    ct-tb-n @
                                    let s in
                                        "[integrity] code '" tb-append ca cn tb-append "' is registered twice\n" tb-append
                                        2 ct-tb s + ct-tb-n @ s - write-all ct-tb-n s !
                                    end
                                    1 bad+!
                                end
                                j ra+! rn j - rn!
                            end
                        end
                    end
                    ct-tb-n @
                    let s in
                        "~~~ " tb-append ca cn tb-append '\n' tb-byte
                        dg-explain ct-tb s + ct-tb-n @ s - has-text? not if
                            ct-tb-n s !
                            "[integrity] --explain does not know '" tb-append ca cn tb-append "'\n" tb-append
                            2 ct-tb s + ct-tb-n @ s - write-all
                            1 bad+!
                        end
                        ct-tb-n s !
                    end
                end
                k 1 + ta+! tn k - 1 - tn!
            end
        again
        bad if 1 exit end
        1 "ok\n" syscall.write drop 0 exit
    end
end
