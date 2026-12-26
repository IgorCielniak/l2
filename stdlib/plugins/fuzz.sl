# fuzz - makes the program one that fuzzes a word: the plugin of `l2 fuzz`
#
#   l2s -p fuzz=parse_port app.sl --check-memory --check-dstack -o fz && ./fz
#   l2s -p fuzz=OLD,NEW app.sl ... -o fz        # both must do the same
#
# The word's effect comment says what it takes and leaves; the program's
# main becomes program-main, and a new one describes the values
# (values.sl) and runs the word (fuzz.sl).  The places of the code that are
# counted are every line's start and every branch.

# (Read before the points are asked for, so without any: they would only make
# the checks slow.)
ifdef __L2_CHECK_MEMORY
import ../memcheck.sl
endif

#_fuzz-points [*] -> [*]
# A counter at each place.  (Before the other imports: the stdlib's words get
# theirs too, whoever imports them first.)
word _fuzz-points
    # (no push: the crash handler's and memcheck.sl's table of the frames
    # would have two rows more for each point, and they look in it often)
    "mov [rel _fz_rax_global], rax\n    movzx eax, byte [rel __l2_points + %]\n    lea eax, [rax + 1]\n    mov [rel __l2_points + %], al\n    mov rax, [rel _fz_rax_global]" 1 ct-program-point-code
    ct-program-point-blocks
end
compile-only
compile-time _fuzz-points

import ../fuzz.sl
import ../ct_store.sl

#_fuzz-die [*, message | def] -> [*]
# An error at the word (nil: at no place).
word _fuzz-die
    let m d in
        d nil? if m ct-diagnostic-error end
        "error" "fuzz-refused" "ct_diagnostic" nil m d ct-def-place list-new diagnostic-new ct-diagnostic-raise
    end
end
compile-only

#_fuzz-effect [*, name | def] -> [* | effect]
# The effect as its comment has it, `|| ` alternatives and all; without a
# comment, what the compiler knows (nil: nothing).
word _fuzz-effect
    over let name d full in
        # (a private word is FILE.sl:NAME here, and #NAME in its comment)
        name ".sl:" string-split let parts in
            parts list-length 2 == if parts 1 list-get dup "" string-equal? if drop else name! end end
        end
        name d ct-def-place token-from-origin token-comment dup nil? if drop "" end "\n" string-split let lines in
            lines list-length for i in
                lines i list-get let line in
                    line "#" name string-append " [" string-append string-starts-with? if
                        line name string-length 2 + line string-length string-slice ret
                    end
                end
            end
        end
        full ct-definition-kinds
    end
end
compile-only

#_fuzz-def [* | name] -> [* | def]
# The word's definition, or an error.
word _fuzz-def
    let name in
        name ct-definition-get-by-name not if drop "l2 fuzz: the program has no word `" name string-append "`" string-append nil _fuzz-die nil ret end
        "handle" map-get drop let d in
            d "immediate" ct-def-flag? d "compile-only" ct-def-flag? or if "l2 fuzz: `" name string-append "` runs at compile time only" string-append d _fuzz-die end
            d
        end
    end
end
compile-only

#_fuzz-words [*, d | seen] -> [* | seen]
# The word and those it calls, name -> def (not what checks the memory).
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
                i 1 + i!
            end
        end
        seen
    end
end
compile-only

#_fuzz-literals [*, words | room] -> [* | source]
# The numbers and texts the words' code has, to try (at most room each).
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
                                            seen key 1 map-set seen! texts 1 + texts!
                                            out v _vals-quote " vals_try_text" string-append list-append out!
                                        end
                                    end
                                elif v nil? not if
                                    "i" v int>string string-append let key in
                                        ints room < seen key map-has? not and if
                                            seen key 1 map-set seen! ints 1 + ints!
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

#_fuzz-side [*, items, name, d | lenient] -> [* | source]
# What makes values of the items, or an error at the word.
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

#_fuzz-cells [* | items] -> [* | n]
word _fuzz-cells
    # (a `s:str` is two)
    let items in
        0 let n in
            items list-length for i in
                items i list-get 1 list-get dup nil? if drop 1 elif "str" string-equal? if 2 else 1 end n + n!
            end
            n
        end
    end
end
compile-only

#_fuzz-takes [*, name | d] -> [* | text]
# The kinds of what the word takes: "str, int" (nil: not known).
word _fuzz-takes
    _fuzz-effect dup nil? if ret end
    "->" string-split 0 list-get _vals-side dup nil? if ret end
    let items in
        list-new let out in
            0 let i in
                while i items list-length < do
                    items i list-get let it in
                        i 1 + items list-length < if it items i 1 + list-get _vals-pair? else 0 end if
                            i 1 + i! "str"
                        else
                            it 1 list-get dup nil? if drop "int" end
                        end
                        out swap list-append out!
                    end
                    i 1 + i!
                end
            end
            out ", " string-join
        end
    end
end
compile-only

#_fuzz-same [* | names] -> [*]
# --same: both words must take the same.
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

#_fuzz-run [* | event] -> [*]
# program.parsed: main fuzzes the word (the program's own is program-main
# then).
word _fuzz-run
    "round" event-payload-get drop 1 == not if ret end
    "fuzz.words" ct-store-get drop "," string-split let names in
        names 0 list-get "" string-equal? names list-length 2 > or if "-p fuzz=WORD, or -p fuzz=OLD,NEW" nil _fuzz-die end
        names list-length 2 == if names _fuzz-same end
        names 0 list-get dup _fuzz-def let name d in
            name d _fuzz-effect let effect in
                effect nil? if "l2 fuzz: `" name string-append "` has no effect comment, so nothing tells what it takes: #" string-append name string-append " [* | s:str] -> [* | n:int]" string-append d _fuzz-die end
                "    fuzz_max_text vals_new " map-new let text words in
                    effect "->" string-split let sides in
                        sides 0 list-get _vals-side let ins in
                            ins nil? sides list-length 2 < or if "l2 fuzz: `" name string-append "` takes no fixed number of values: " string-append effect string-append d _fuzz-die end
                            names list-length for i in
                                names i list-get dup _fuzz-def let n w in
                                    w words _fuzz-words words!
                                end
                            end
                            text ins name d 0 _fuzz-side string-append "\n    " string-append words 1000 _fuzz-literals string-append " fuzz_inputs\n" string-append text!
                        end
                        effect sides 0 list-get string-length 2 + effect string-length string-slice "||" string-split let outs in
                            outs list-length for i in
                                outs i list-get _vals-side let items in
                                    items nil? not if
                                        text "    1 vals_new " string-append items name d 1 _fuzz-side string-append items _fuzz-cells int>string string-append " fuzz_result\n" string-append text!
                                    end
                                end
                            end
                        end
                    end
                    names list-length for i in
                        names i list-get let n in
                            text "    " string-append n _vals-quote string-append " &" string-append n string-append " fuzz_word\n" string-append text!
                        end
                    end
                    "main" ct-definition-exists? if text "    fuzz_has_main\n" string-append text! end
                    "main" "program-main" ct-definition-rename-by-name drop
                    ":asm _fuzz_places [*] -> [*, map:ptr:rax | n:int:rdx] {\n    lea rax, [rel __l2_points]\n    mov edx, __l2_points_size\n}\n;\n#main [*] -> [* | status:int]\nword main\n    _fuzz_places fuzz_start\n"
                    text string-append "    fuzz_main\nend\n" string-append ct-program-add-source
                end
            end
        end
    end
end
compile-only

#plugin-init [*] -> [*]
word plugin-init
    "fuzz.words" ct-plugin-arg dup nil? if drop "" end ct-store-set
    "program.parsed" "_fuzz-run" nil ct-event-subscribe drop
end
compile-only
