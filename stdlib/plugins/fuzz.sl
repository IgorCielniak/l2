# fuzz - makes the program one that fuzzes a word: the plugin of `l2 fuzz`
#
#   l2s -p fuzz=parse_port app.sl --check-memory --check-dstack -o fz && ./fz
#   l2s -p fuzz=OLD,NEW app.sl ... -o fz        # both must do the same
#   l2s -p fuzz=@laws app.sl ... -o fz          # the program's laws (law.sl)
#   l2s -p fuzz=@grow:WORD app.sl -O3 -o gr     # how its time grows (fuzz_grow.sl)
#   l2s -p fuzz=@program:WORD app.sl -O3 -o cm  # another program must do the same (fuzz_program.sl)
#
# The word's effect says what it takes and leaves; the program's
# main becomes program-main, and a new one describes the values
# (values.sl) and runs the word (fuzz.sl).  The places of the code that are
# counted are every line's start and every branch.

# (Read before the points are asked for, so without any: they would only make
# the checks slow.)
ifdef __L2_CHECK_MEMORY
import ../memcheck.sl
endif

# What was given after `fuzz=`.
[*] -> [* | text:any]
word _fuzz-arg ct-plugin-arg dup nil? if drop "" end end
compile-only

# A counter at each place.  (Before the other imports: the stdlib's words get
# theirs too, whoever imports them first.)
[*] -> [*]
word _fuzz-points
    # (what measures the time runs the code as it is)
    _fuzz-arg "@grow:" string-starts-with? if ret end
    # (no push: the crash handler's and memcheck.sl's table of the frames
    # would have two rows more for each point, and they look in it often)
    "mov [rel _fz_rax_global], rax\n    movzx eax, byte [rel __l2_points + %]\n    lea eax, [rax + 1]\n    mov [rel __l2_points + %], al\n    mov rax, [rel _fz_rax_global]" 1 ct-program-point-code
    ct-program-point-blocks
end
compile-only
compile-time _fuzz-points

import ../fuzz.sl
import ../fuzz_grow.sl
import ../fuzz_program.sl
import ../lang/ct_store.sl
import ../lang/law.sl
import ../lang/short_circuit.sl

# The cells of the program's own globals are between two labels: what is imported so far is
# the fuzzer's, what comes from here on is the program's.
[*] -> [*]
word _fuzz-mark
    "align 64\n_fz_data_start: dq 0" ct-output-append-data
    "alignb 64\n_fz_bss_start: resq 1" ct-output-append-bss
end
compile-only
compile-time _fuzz-mark

# How many bytes a sized_global has, from its line in the source (0: not found).
[* | def:any] -> [* | n:int]
word _fuzz-global-size
    let d in
        d ct-def-made-by "name" _vals-get "global" string-equal? if 8 ret end
        d ct-def-made-by dup "column" _vals-get 12 + 0 let by at words in
            # (`sized_global`, the name, the number)
            60 for
                by map-clone "column" at map-set ct-source-token let t in
                    t nil? if 1 at+! continue end
                    words 1 == if t try-string>int if ret end drop 0 ret end
                    1 words+! t string-length at+!
                end
            end
        end
        0
    end
end
compile-only

# What tells fuzz_state.sl where the program's globals are, and their names.
[*] -> [* | source:any]
word _fuzz-globals
    "align 8\n_fz_data_end: dq 0" ct-output-append-data
    "alignb 8\n_fz_bss_end: resq 1" ct-output-append-bss
    list-new "[*] -> [*, at:ptr:rax | end:ptr:rdx]\n:asm _fuzz_data {\n    lea rax, [rel _fz_data_start]\n    lea rdx, [rel _fz_data_end]\n}\n;\n[*] -> [*, at:ptr:rax | end:ptr:rdx]\n:asm _fuzz_bss {\n    lea rax, [rel _fz_bss_start]\n    lea rdx, [rel _fz_bss_end]\n}\n;\nword _fuzz_globals\n    _fuzz_data _fuzz_bss fuzz_cells" list-append
    ct-program-defs let out defs in
        defs list-length for i in
            defs i list-get dup ct-def-made-by let d by in
                by nil? if continue end
                by "name" _vals-get nil? if continue end
                by "named?" _vals-get 1 == by "name" _vals-get dup "global" string-equal? swap "sized_global" string-equal? or and not if continue end
                d ct-def-name let n in
                    n "_fz" string-starts-with? n "_fs" string-starts-with? or n "_mc_" string-starts-with? or n "hma.sl:" string-contains? or if continue end
                    out "    " n _vals-quote string-append " " string-append n string-append " " string-append d _fuzz-global-size int>string string-append " fuzz_cell" string-append list-append drop
                end
            end
        end
        out "end\n" list-append drop
        out "\n" string-join
    end
end
compile-only

# An error at the word (nil: at no place).
[*, message:any | def:any] -> [*]
word _fuzz-die
    let m d in
        "fuzz.words" ct-store-get drop "@grow:" string-starts-with? if m "l2 fuzz: " "l2 prof: " string-replace m! end
        "fuzz.words" ct-store-get drop "@program:" string-starts-with? if m "l2 fuzz: " "l2 compare: " string-replace m! end
        d nil? if m ct-parser-error end
        "error" "fuzz-refused" "ct_diagnostic" nil m d ct-def-place list-new diagnostic-new ct-diagnostic-raise
    end
end
compile-only

# The word's effect, with all the ways it may end (nil: nobody knows).
[*, name:any | def:any] -> [* | effect:any]
word _fuzz-effect drop ct-def-kinds end
compile-only

# The word's definition, or an error.
[* | name:any] -> [* | def:any]
word _fuzz-def
    let name in
        name ct-def-find let d in
            d nil? if "l2 fuzz: the program has no word `" name string-append "`" string-append nil _fuzz-die nil ret end
            d "immediate" ct-def-flag? d "compile-only" ct-def-flag? or if "l2 fuzz: `" name string-append "` runs at compile time only" string-append d _fuzz-die end
            d
        end
    end
end
compile-only

# The word and those it calls, name -> def (not what checks the memory).
[*, d:any | seen:a] -> [* | seen:a]
word _fuzz-words
    let d seen in
        list-new d list-append 0 let todo i in
            seen d ct-def-name d map-set seen!
            while i todo list-length < i 2000 < and do
                todo i list-get ct-def-callees let names in
                    names nil? not if names list-length for k in
                        names k list-get let c in
                            c ct-def-place dup nil? if drop "" else "path" map-get drop end "memcheck.sl" string-ends-with? not seen c ct-def-name map-has? not and if
                                seen c ct-def-name c map-set seen!
                                todo c list-append todo!
                            end
                        end
                    end end
                end
                1 i+!
            end
        end
        seen
    end
end
compile-only

# The numbers and texts the words' code has, to try (at most room each).
[*, words:any | room:any] -> [* | source:any]
word _fuzz-literals
    let words room in
        words map-keys map-new list-new 0 0 let names seen out ints texts in
            names list-length for i in
                words names i list-get map-get drop dup "word" swap ct-def-kind string-equal? if ct-def-ops else drop nil end let ops in
                    ops nil? not if ops list-length for k in
                        ops k list-get let op in
                            op "op" map-get drop "literal" string-equal? if op "data" map-get drop else nil end let v in
                                v repr "\"" string-starts-with? if
                                    "s" v string-append let key in
                                        texts room < v string-length 0 > and v string-length 200 < and seen key map-has? not and if
                                            seen key 1 map-set seen! 1 texts+!
                                            out v _vals-quote " vals_try_text" string-append list-append out!
                                        end
                                    end
                                elif v nil? not if
                                    "i" v int>string string-append let key in
                                        ints room < seen key map-has? not and if
                                            seen key 1 map-set seen! 1 ints+!
                                            out v int>string " vals_try_number" string-append list-append out!
                                        end
                                    end
                                end
                            end
                        end
                    end end
                end
            end
            out "\n    " string-join
        end
    end
end
compile-only

# What makes values of the items, or an error at the word.
[*, items:any, name:any, d:any | lenient:any] -> [* | source:any]
word _fuzz-side
    let items name d lenient in
        items name lenient _vals-describe let c in
            c "error" _vals-get let e in e nil? not if "l2 fuzz: " e string-append d _fuzz-die end end
            c "text" _vals-get
            c "notes" _vals-get let ns in lenient not if ns list-length for i in ns i list-get _vals-quote string-append " fuzz_note " string-append end end end
        end
    end
end
compile-only

[* | items:any] -> [* | n:int]
word _fuzz-cells
    # (a `s:str` is two)
    let items in
        0 let n in
            items list-length for i in
                items i list-get 1 list-get dup nil? if drop 1 elif "str" string-equal? if 2 else 1 end n+!
            end
            n
        end
    end
end
compile-only

# The kinds of what the word takes: "str, int" (nil: not known).
[*, name:any | d:any] -> [* | text:any]
word _fuzz-takes
    _fuzz-effect dup nil? if ret end
    _vals-sides dup nil? if ret end
    0 list-get _vals-side dup nil? if ret end
    let items in
        list-new let out in
            0 let i in
                while i items list-length < do
                    items i list-get let it in
                        i 1 + items list-length < and-if it items i 1 + list-get _vals-pair? end if
                            1 i+! "str"
                        else
                            it 1 list-get dup nil? if drop "int" end
                        end
                        out swap list-append out!
                    end
                    1 i+!
                end
            end
            out ", " string-join
        end
    end
end
compile-only

# --same: both words must take the same.
[* | names:any] -> [*]
word _fuzz-same
    let names in
        names 0 list-get dup _fuzz-def _fuzz-takes names 1 list-get dup _fuzz-def dup let d in _fuzz-takes let a b in
            a nil? b nil? or if ret end
            a b string-equal? not if
                "l2 fuzz: `" names 0 list-get string-append "` takes " string-append a string-append ", and `" string-append names 1 list-get string-append "` takes " string-append b string-append
                ": they must take the same" string-append d _fuzz-die
            end
        end end
    end
end
compile-only

# What makes the inputs of the effect and says what the results are; words are
# those whose numbers and texts are tried.
[*, effect:any, name:any | words:any] -> [* | source:any]
word _fuzz-values
    let effect name words in
        name "" string-equal? if nil else name _fuzz-def end let d in
            "    fuzz_max_text vals_new " effect _vals-sides let text sides in
                text sides 0 list-get _vals-side name d 0 _fuzz-side string-append "\n    " string-append words 1000 _fuzz-literals string-append " fuzz_inputs\n" string-append text!
                1 sides list-length range i in
                    sides i list-get _vals-side let items in
                        items nil? not if
                            text "    1 vals_new " string-append items name d 1 _fuzz-side string-append items _fuzz-cells int>string string-append " fuzz_result\n" string-append text!
                        end
                    end
                end
                text
            end
        end
    end
end
compile-only

# The start of the new main.
[*] -> [* | source:any]
word _fuzz-main
    "[*] -> [*, map:ptr:rax | n:int:rdx]\n:asm _fuzz_places {\n    lea rax, [rel __l2_points]\n    mov edx, __l2_points_size\n}\n;\n[*] -> [* | status:int]\nword main\n"
end
compile-only

# A side as code that takes its holes' values from the stack.
[*, tokens:any | holes:any] -> [* | source:any]
word _fuzz-law-code
    let nodes holes in
        list-new let out in
            holes list-length 0 > if
                out "let" list-append drop
                holes list-length for i in
                    holes i list-get let h in out h 0 list-get h 1 list-get "string" string-equal? if ":str" string-append end list-append drop end
                end
                out "in" list-append drop
            end
            nodes list-length for i in out nodes i list-get "token" _vals-get token-lexeme list-append drop end
            holes list-length 0 > if out "end" list-append drop end
            out list-empty? if "" else out " " string-join end
        end
    end
end
compile-only

# program.parsed: main tests the laws of the program's own files, or all
# there are when those have none.
[*] -> [*]
word _fuzz-laws
    _law-all let laws in
        "" "" 0 let words main own in
            # (a file of the stdlib that is tested by itself has none "of its own")
            laws list-length for i in own laws i list-get "ldef" _vals-get ct-def-own? or own! end
            laws list-length for i in
                laws i list-get let w in
                    own w "ldef" _vals-get ct-def-own? not and if continue end
                    w "at" _vals-get let at in
                        w "text" _vals-get _vals-quote " " string-append
                        at token-origin source-origin-path "/" string-split list-last ":" string-append at token-line int>string string-append
                        w "narrow" map-has? w "trusted" _vals-get not and if ", not used: its words take more than those inputs" string-append end
                        _vals-quote string-append
                    end
                    w "in" map-get not if drop nil end let who in_ in
                        # (a trusted one is tested when it can be)
                        nil let why in
                            w "why" map-has? w "narrow" map-has? not and if w "why" _vals-get why!
                            else
                                in_ _vals-side "the law" 0 _vals-describe "error" _vals-get why!
                            end
                            why nil? not if
                                main "    " string-append who string-append " " string-append why _vals-quote string-append w "trusted" _vals-get if " 1" else " 0" end string-append " fuzz_law_untested\n" string-append main!
                                continue
                            end
                        end
                        "_fuzz_law_" w "n" _vals-get int>string string-append let name in
                            words "word " string-append name string-append "\n" string-append
                            in_ " -> " string-append w "out" _vals-get string-append ""
                            w "ldef" _vals-get map-new _fuzz-words w "rdef" _vals-get swap _fuzz-words
                            _fuzz-values string-append
                            w "left" _vals-get w "holes" _vals-get _fuzz-law-code _vals-quote string-append " &" string-append w "ldef" _vals-get ct-def-name string-append " fuzz_side\n" string-append
                            w "right" _vals-get w "holes" _vals-get _fuzz-law-code _vals-quote string-append " &" string-append w "rdef" _vals-get ct-def-name string-append " fuzz_side\nend\n" string-append
                            words!
                            main "    " string-append who string-append " &" string-append name string-append " fuzz_law\n" string-append main!
                        end
                    end
                end
            end
            main "" string-equal? if "l2 fuzz: the program has no laws (`law LEFT => RIGHT`, law.sl)" nil _fuzz-die end
            "main" ct-def-exists? if "main" "program-main" ct-def-rename end
            _fuzz-globals words string-append _fuzz-main string-append "    _fuzz_globals _fuzz_places fuzz_laws_start\n" string-append main string-append "    fuzz_laws_end\nend\n" string-append ct-program-add-source
        end
    end
end
compile-only

# program.parsed: main starts with one word and ends with another, and has the word's inputs
# described in between.
[*, name:any, start:any | run:any] -> [*]
word _fuzz-other
    let name start run in
        name _fuzz-def let d in
            name d _fuzz-takes-checked name map-new d swap _fuzz-words _fuzz-values let text in
                "main" ct-def-exists? if "main" "program-main" ct-def-rename end
                start "grow_start" string-equal? if "[*] -> [* | status:int]\nword main\n" else _fuzz-main end
                "    " string-append start string-append "\n" string-append text string-append
                "    " string-append name _vals-quote string-append " &" string-append name string-append " fuzz_word\n    " string-append run string-append "\nend\n" string-append ct-program-add-source
            end
        end
    end
end
compile-only

# The word's effect, which says what it takes; an error when nothing does.
[*, name:any | d:any] -> [* | effect:any]
word _fuzz-takes-checked
    let name d in
        name d _fuzz-effect let effect in
            effect nil? if "l2 fuzz: `" name string-append "` has no effect, so nothing tells what it takes: write `[* | s:str] -> [* | n:int]` (its types) above it" string-append d _fuzz-die end
            effect _vals-sides let sides in
                sides nil? or-if sides 0 list-get _vals-side nil? end if "l2 fuzz: `" name string-append "` takes no fixed number of values: " string-append effect string-append d _fuzz-die end
            end
            effect
        end
    end
end
compile-only

# program.parsed: main fuzzes the word (the program's own is program-main
# then).
[* | event:any] -> [*]
word _fuzz-run
    "round" event-payload-get drop 1 == not if ret end
    "fuzz.words" ct-store-get drop "@laws" string-equal? if _fuzz-laws ret end
    "fuzz.words" ct-store-get drop dup "@grow:" string-starts-with? if "@grow:" "" string-replace "grow_start" "grow_main" _fuzz-other ret end drop
    "fuzz.words" ct-store-get drop dup "@program:" string-starts-with? if "@program:" "" string-replace "_fuzz_places fuzz_start" "program_main" _fuzz-other ret end drop
    "fuzz.words" ct-store-get drop "," string-split let names in
        names 0 list-get "" string-equal? names list-length 2 > or if "-p fuzz=WORD, or -p fuzz=OLD,NEW" nil _fuzz-die end
        names list-length 2 == if names _fuzz-same end
        names 0 list-get dup _fuzz-def let name d in
            name d _fuzz-takes-checked let effect in
                map-new names list-length for i in names i list-get _fuzz-def swap _fuzz-words end
                effect name rot _fuzz-values let text in
                    names list-length for i in
                        names i list-get let n in
                            text "    " string-append n _vals-quote string-append " &" string-append n string-append " fuzz_word\n" string-append text!
                        end
                    end
                    "main" ct-def-exists? if text "    fuzz_has_main\n" string-append text! end
                    "main" ct-def-exists? if "main" "program-main" ct-def-rename end
                    names list-length 2 == if _fuzz-globals _fuzz-main string-append "    _fuzz_globals" string-append else _fuzz-main end
                    "    _fuzz_places fuzz_start\n" string-append text string-append "    fuzz_main\nend\n" string-append ct-program-add-source
                end
            end
        end
    end
end
compile-only

[*] -> [*]
word plugin-init
    "fuzz.words" ct-plugin-arg dup nil? if drop "" end ct-store-set
    # (the program as it is written: laws are tested, not used)
    "law.mode" "check" ct-store-set
    "program.parsed" "_fuzz-run" nil ct-event-subscribe drop
end
compile-only
