# trace - keeps words whole for `l2 trace`, and writes into the program what it
# asks for (`l2 trace` gives the option itself)
#
#   l2s -p trace=parse,read-line app.sl       these words
#   l2s -p "trace=str_*" app.sl               each word whose name fits (* is any text)
#   l2 trace parse --attach $(pgrep app)      later, while the program runs
#
# A word named is called wherever it is used: none of its calls are put in place,
# whether it is marked inline, or the optimizer would.  (A short :asm word, dup or +,
# is still copied where it is used.)  The program has a text at
# l2_trace_info (nothing at run time reads it): a line for each of the words,
# `w NAME IN OUT EFFECT` with a tab between, and for each kind in its effect that is
# made over another one, `k NAME FORM BASE CELLS PARTS`.  With --debug the structs,
# enums and variants in those effects are in the debug information, also those
# that no local has.

import ../core/core.sl
import ../lang/ct_store.sl
import ../lang/short_circuit.sl

# The name is the pattern, a * in it being any text.
[*, name:any | pattern:any] -> [* | bool]
word _trace-fits?
    let name p in
        p "*" string-split let parts in
            parts list-length let n in
                n 1 == if name p string-equal? ret end
                name parts 0 list-get string-starts-with? not if 0 ret end
                name parts 0 list-get string-length name string-length string-slice name!
                n 2 - for i in
                    parts i 1 + list-get let part in
                        part "" string-equal? if continue end
                        name part string-split let pieces in
                            pieces list-length 1 == if 0 ret end
                            name pieces 0 list-get string-length part string-length + name string-length string-slice name!
                        end
                    end
                end
                name parts n 1 - list-get string-ends-with?
            end
        end
    end
end
compile-only

# A private word is FILE.sl:NAME here.
[* | name:a] -> [* | name:a]
word _trace-own-name
    let name in
        name ".sl:" string-split let parts in
            parts list-length 2 == if parts 1 list-get dup "" string-equal? if drop name end else name end
        end
    end
end
compile-only

# The word was named (a private one with or without its file).
[* | name:any] -> [* | bool]
word _trace-named?
    "trace:words" ct-store-get drop "," string-split let name patterns in
        patterns list-length for k in
            name patterns k list-get _trace-fits? if 1 ret end
            name _trace-own-name patterns k list-get _trace-fits? if 1 ret end
        end
        0
    end
end
compile-only

# A word named is read: marked inline, its calls after this are calls all the same.
[* | event:any] -> [*]
word _trace-read
    event-payload "name" map-get let name found in
        found and-if name _trace-named? end if
            name ct-definition-get-by-name if
                "handle" map-get drop dup "inline" ct-def-flag? if "inline" 0 ct-def-set-flag else drop end
            else drop end
        end
    end
end
compile-only

# The handles of the program's words that were named.
[*] -> [* | list:any]
word _trace-words
    list-new ct-program-defs let found defs in
        defs list-length for i in
            defs i list-get let h in
                h "compile-only" ct-def-flag? h "immediate" ct-def-flag? or if continue end
                h ct-def-name _trace-named? if found h list-append drop end
            end
        end
        found
    end
end
compile-only

# The kinds in the words' effects, each once.
[* | list:any] -> [* | names:any]
word _trace-kinds
    list-new let words names in
        words list-length for i in
            words i list-get ct-def-name ct-definition-kinds dup nil? if drop continue end
            let text in
                "[],|*()->" string-length for c in text "[],|*()->" c c 1 + string-slice " " string-replace text! end
                text " " string-split let items in
                    items list-length for k in
                        items k list-get ":" string-split let parts in
                            parts list-last let kind in
                                kind string-length 1 <= if continue end
                                names kind list-contains? not kind ct-kind-info nil? not and if names kind list-append drop end
                            end
                        end
                    end
                end
            end
        end
        names
    end
end
compile-only

# The optimizer puts none of them in place of a call, and a word that has a local of
# each type in their effects makes the debug information know them.
[* | event:any] -> [*]
word _trace-parsed
    drop
    # (its second round: the word this one adds is read)
    "_trace_types" ct-definition-exists? if
        "trace:started" ct-store-get nip not if "trace:started" 1 ct-store-set "_trace_types" ct-program-at-start end
        ret
    end
    _trace-words let words in
        words list-length for i in
            words i list-get dup ct-def-kind "word" string-equal? if "noinline" 1 ct-def-set-flag else drop end
        end
        words _trace-kinds let kinds in
            "word _trace_types\n" let text in
                kinds list-length for i in
                    kinds i list-get let kind in
                        kind ct-kind-info "form" map-get drop let form in
                            form "pointer" string-equal? form "enum" string-equal? or form "bits" string-equal? or if
                                text "0 as " string-append kind string-append " let x:" string-append kind string-append " in end\n" string-append text!
                            end
                        end
                    end
                end
                text "end\n" string-append ct-program-add-source
            end
        end
    end
end
compile-only

# A line of the text: its fields with tabs between.
[*, sort:any | fields:any] -> [*]
word _trace-line
    let sort fields in
        "    db \"" sort string-append
        fields list-length for i in "\", 9, \"" string-append fields i list-get string-append end
        "\", 10\n" string-append
        "trace:text" "" ct-store-get-or swap string-append "trace:text" swap ct-store-set
    end
end
compile-only

# How many cells the word takes and leaves by its code (nil nil: not known).
[* | handle:any] -> [*, in:any | out:any]
word _trace-counts
    let h in
        h ct-def-kind "word" string-equal? not if nil nil ret end
        h ct-def-tree dup nil? if nil ret end
        let tree in
            tree list-length 0 == if 0 0 ret end
            h tree 0 list-get tree list-last ct-def-tokens-effect
        end
    end
end
compile-only

# The word's effect with its types ("": nobody knows it).
[* | handle:any] -> [* | effect:any]
word _trace-effect ct-def-name ct-definition-kinds dup nil? if drop "" end end
compile-only

# The text of l2_trace_info, once.
[* | event:any] -> [*]
word _trace-checked
    drop
    "trace:text" ct-store-get nip if ret end
    "trace:text" "l2_trace_info:\n" ct-store-set
    _trace-words let words in
        words list-length for i in
            words i list-get let h in
                h _trace-counts
                h _trace-effect
                let in_ out effect in
                    list-new h ct-def-name list-append
                    in_ nil? if "?" else in_ int>string end list-append
                    out nil? if "?" else out int>string end list-append
                    effect list-append
                    "w" swap _trace-line
                end
            end
        end
        words _trace-kinds let kinds in
            kinds list-length for i in
                kinds i list-get ct-kind-info let k in
                    "k" list-new kinds i list-get list-append
                    k "form" map-get drop list-append
                    k "base" map-get drop dup nil? if drop "" end list-append
                    k "cells" map-get drop int>string list-append
                    k "parts" map-get drop dup nil? if drop "" else "," string-join end list-append
                    _trace-line
                end
            end
        end
    end
    "trace:text" ct-store-get drop "    db 0\n" string-append ct-output-append-data
end
compile-only

[*] -> [*]
word plugin-init
    ct-plugin-arg dup nil? if drop "trace: which words? -p trace=WORD,WORD" ct-diagnostic-error end
    "trace:words" swap ct-store-set
    "word.compile.end" "_trace-read" nil ct-event-subscribe drop
    "program.parsed" "_trace-parsed" nil ct-event-subscribe drop
    "program.checked" "_trace-checked" nil ct-event-subscribe drop
end
compile-only
