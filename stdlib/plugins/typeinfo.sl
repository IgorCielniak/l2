# typeinfo - the program's types as data in it: what `type-info` and
# `type-of` of typeinfo.sl make, and the plugin of --type-info
#
#   l2s app.sl --type-info -o app        (or -p typeinfo)
#
# puts every type of the program's own files in the table; without it the
# table has the types the program names with `type-info`.  typetable.sl has
# the table's format; its label is l2_type_info, a symbol of the program.
#
# The types are read when the whole program is (program.checked), so that
# those a library's code makes are among them.

import ../core.sl
import ../ct_store.sl
import short_circuit.sl

#__ti-get [*, map | key] -> [* | value]
word __ti-get map-get drop end
compile-only

#__ti-shown [* | name] -> [* | name]
# A name as the source has it: a private one is UNIT:NAME.
word __ti-shown ":" string-split list-last end
compile-only

#_ti-fail [*, message | token] -> [*]
# An error at the token.
word _ti-fail
    let msg tok in
        "error" "type-info-invalid" "ct_diagnostic" nil msg tok token-origin list-new
        diagnostic-new ct-diagnostic-raise
    end
end
compile-only

#__ti-types [*] -> [* | map]
# The program's types by name.
word __ti-types
    map-new let m in
        ct-program-types let l in
            l list-length for i in l i list-get let t in m t "name" __ti-get t map-set drop end end
        end
        m
    end
end
compile-only

#__ti-type? [*, types | name] -> [* | flag]
word __ti-type? dup nil? if 2drop 0 else map-has? end end
compile-only

# ---------------------------------------------------------------------------
#  A field
# ---------------------------------------------------------------------------

#__ti-root [* | kind] -> [* | form]
# The form of what a kind is made over in the end ("" for none).
word __ti-root
    let k in
        begin
            k nil? if "" ret end
            k ct-kind-info let i in
                i nil? if "" ret end
                i "form" __ti-get dup "distinct" string-equal? not if ret end drop
                i "base" __ti-get dup k string-equal? if drop "" ret end k!
            end
        again
    end
end
compile-only

#__ti-named [*, types | kind] -> [* | name]
# The type a kind names, or is made over; nil when it is none.
word __ti-named
    let types k in
        begin
            types k __ti-type? if k ret end
            k nil? if nil ret end
            k ct-kind-info dup nil? if ret end
            let i in
                i "form" __ti-get "distinct" string-equal? not if nil ret end
                i "base" __ti-get dup k string-equal? if drop nil ret end k!
            end
        again
    end
end
compile-only

#__ti-field [*, types | field] -> [* | field]
# The field with "what", TM_ (typetable.sl), and "of", its type's name or nil.
word __ti-field
    map-clone
    let types f in
        f "kind" __ti-get dup nil? not if dup "" string-equal? if drop "int" end end
        f "type" map-get not if drop dup end
        f "holds" map-get not if drop "value" end
        let kind written holds in
            f "written" written map-set drop
            types kind __ti-named
            let of in
                holds "bytes" string-equal? if 7 nil "" f "written" rot map-set drop
                elif holds "struct" string-equal? if 6 of
                elif written string-strip "*" string-ends-with? if 4 of
                elif of nil? not if 5 of
                else
                    kind __ti-root
                    dup "float" string-equal? if drop 3
                    elif dup "ptr" string-equal? swap "pointer" string-equal? or if 4
                    else f "signed?" map-get not if drop 1 end if 1 else 2 end end
                    nil
                end
                let what of in f "what" what map-set "of" of map-set end
            end
        end
    end
end
compile-only

# ---------------------------------------------------------------------------
#  Which types
# ---------------------------------------------------------------------------

#__ti-fields-of [*, types | type] -> [* | fields]
# The fields of a type, or of all cases of a variant, by __ti-field.
word __ti-fields-of
    list-new let types t out in
        t "form" __ti-get let form in
            form "enum" string-equal? form "bits" string-equal? or if out ret end
            form "variant" string-equal? not if
                t "fields" __ti-get let fs in fs list-length for i in out types fs i list-get __ti-field list-append drop end end
                out ret
            end
        end
        t "fields" __ti-get let cs in
            cs list-length for i in
                cs i list-get "fields" map-get if
                    let fs in fs list-length for k in out types fs k list-get __ti-field list-append drop end end
                else drop end
            end
        end
        out
    end
end
compile-only

#__ti-add [*, types, chosen | name] -> [*]
# The type and those its fields hold (not those they point to) among the
# chosen, a map of their names, each once and in this order.
word __ti-add
    let types chosen n in
        chosen n map-has? if ret end
        chosen n chosen map-length map-set drop
        types types n __ti-get __ti-fields-of let fs in
            fs list-length for i in
                fs i list-get let f in
                    f "what" __ti-get 5 >= f "of" __ti-get nil? not and if types chosen f "of" __ti-get __ti-add end
                end
            end
        end
    end
end
compile-only

#__ti-chosen [* | types] -> [* | map]
# The types of the table, a map of their names and numbers.
word __ti-chosen
    map-new let types chosen in
        "typeinfo.all" ct-store-has? if
            ct-program-types let l in
                l list-length for i in
                    l i list-get let t in t "own?" __ti-get if types chosen t "name" __ti-get __ti-add end end
                end
            end
        end
        "typeinfo.asked" list-new ct-store-get-or let asked in
            asked list-length for i in
                asked i list-get dup token-lexeme let tok n in
                    types n __ti-type? if types chosen n __ti-add
                    else
                        "type-info: '" n __ti-shown string-append "' is no struct, enum, bits type or variant"
                        string-append tok _ti-fail
                    end
                end
            end
        end
        chosen
    end
end
compile-only

# ---------------------------------------------------------------------------
#  The table's text
# ---------------------------------------------------------------------------
# A table being made is a map: "out" the lines of the records, "names" the
# texts' labels by text, "label" what its labels start with, "types" and
# "chosen" as above, "cases" [label, case, fields] of the cases to be written.

#__ti-line [*, table | text] -> [*]
word __ti-line let t text in t "out" __ti-get text list-append drop end end
compile-only

#__ti-n [* | n] -> [* | text]
word __ti-n int>string end
compile-only

#__ti-name [*, table, text | from] -> [* | text]
# "LABEL - FROM" of the text, "0" for "".
word __ti-name
    let t text from in
        text "" string-equal? if "0" ret end
        t "names" __ti-get let names in
            names text map-has? not if names text names map-length map-set drop end
            t "label" __ti-get "n" string-append names text __ti-get __ti-n string-append " - " string-append from string-append
        end
    end
end
compile-only

#__ti-record [*, table, label, form, name, size, align | count] -> [*]
# A type's record, the members to follow.
word __ti-record
    let t label form name size align count in
        t label ":" string-append __ti-line
        t "    dd " form __ti-n string-append ", " string-append t name __ti-shown label __ti-name string-append ", " string-append
        size __ti-n string-append ", " string-append align __ti-n string-append ", " string-append count __ti-n string-append
        ", 0" string-append __ti-line
    end
end
compile-only

#__ti-type-label [*, table | name] -> [* | label]
word __ti-type-label
    let t n in t "label" __ti-get "t" string-append t "chosen" __ti-get n __ti-get __ti-n string-append end
end
compile-only

#__ti-member [*, table, label, name, kind, to, what, count, size | value] -> [*]
# A member's record; to: its type's label ("" for none).
word __ti-member
    let t label name kind to what count size value in
        t label ":" string-append __ti-line
        t "    dd " t name label __ti-name string-append ", " string-append t kind label __ti-name string-append ", " string-append
        to "" string-equal? if "0" else to " - " string-append label string-append end string-append ", " string-append
        what __ti-n string-append ", " string-append count __ti-n string-append ", " string-append size __ti-n string-append __ti-line
        t "    dq " value __ti-n string-append __ti-line
    end
end
compile-only

#__ti-fields [*, table, label, fields | incase] -> [*]
# The records of the fields of the type at the label.
word __ti-fields
    let t label fs incase in
        fs list-length for i in
            t "types" __ti-get fs i list-get __ti-field let f in
                f "array?" map-get if else drop 0 end if f "count" __ti-get else -1 end
                incase if 8 else f "size" __ti-get end
                f "of" __ti-get
                let count size of in
                    count 0 > if size count / size! end
                    t label "m" string-append i __ti-n string-append f "name" __ti-get f "written" __ti-get __ti-shown
                    of nil? if "" elif t "chosen" __ti-get of map-has? not if "" else t of __ti-type-label end
                    f "what" __ti-get count size incase if i 1 + 8 * else f "offset" __ti-get end __ti-member
                end
            end
        end
    end
end
compile-only

#__ti-form [* | form] -> [* | n]
# TF_ (typetable.sl).
word __ti-form
    let f in
        "struct cstruct cunion enum bits variant" " " string-split let fs in
            fs list-length for i in fs i list-get f string-equal? if i 1 + ret end end
        end
        0
    end
end
compile-only

#__ti-type [*, table | type] -> [*]
# A type's records.
word __ti-type
    let t ty in
        t ty "name" __ti-get __ti-type-label ty "form" __ti-get ty "fields" __ti-get
        let label form fs in
            t label form __ti-form ty "name" __ti-get ty "size" __ti-get ty "align" __ti-get fs list-length __ti-record
            form __ti-form dup 3 <= if drop t label fs 0 __ti-fields ret end
            6 == let variant in
                fs list-length for i in
                    fs i list-get label "m" string-append i __ti-n string-append let m at in
                        t at m "name" __ti-get "" variant if at "c" string-append else "" end 0 -1 0 m "value" __ti-get __ti-member
                    end
                end
                variant if
                    fs list-length for i in
                        fs i list-get label "m" string-append i __ti-n string-append "c" string-append let c at in
                            c "fields" map-get not if drop list-new end let cf in
                                t at 7 c "name" __ti-get cf list-length 1 + 8 * 8 cf list-length __ti-record
                                t at cf 1 __ti-fields
                            end
                        end
                    end
                end
            end
        end
    end
end
compile-only

#__ti-text [*, types, chosen, label | marks] -> [* | text]
# The table, as assembly, at LABEL; marks: more labels of types, a map by
# their names.
word __ti-text
    map-new let types chosen label marks t in
        t "out" list-new map-set "names" map-new map-set "types" types map-set "chosen" chosen map-set
        "label" "..@" label string-append "_" string-append map-set drop
        t label ":" string-append __ti-line
        t "    dd 0x4954324c, 1, " t "label" __ti-get string-append "end - " string-append label string-append ", " string-append
        chosen map-length __ti-n string-append ", " string-append t "label" __ti-get string-append "list - " string-append label string-append __ti-line
        chosen map-keys let names in
            names list-length for i in
                marks names i list-get map-get if ":" string-append t swap __ti-line else drop end
                t types names i list-get __ti-get __ti-type
            end
        end
        t "names" __ti-get dup map-keys let names keys in
            keys list-length for k in
                t "label" __ti-get "n" string-append names keys k list-get __ti-get __ti-n string-append let l in
                    t "    dw " l string-append "e - " string-append l string-append __ti-line
                    t l ": db \"" string-append keys k list-get string-append "\"" string-append __ti-line
                    t l "e: db 0" string-append __ti-line
                end
            end
        end
        t "    align 4" __ti-line
        t t "label" __ti-get "list:" string-append __ti-line
        chosen map-length for i in
            t "    dd " t "label" __ti-get string-append "t" string-append i __ti-n string-append " - " string-append label string-append __ti-line
        end
        t t "label" __ti-get "end:" string-append __ti-line
        t "out" __ti-get "\n" string-join
    end
end
compile-only

# ---------------------------------------------------------------------------
#  In a program: made when it is read
# ---------------------------------------------------------------------------

#__ti-wanted? [*] -> [* | flag]
# The program asked for the table.
word __ti-wanted? "typeinfo.all" ct-store-has? "typeinfo.asked" ct-store-has? or end
compile-only

#_ti-parsed [* | event] -> [*]
# program.parsed: the words that give the table's address and those of the
# types type-of names.
word _ti-parsed
    drop
    "typeinfo.words" ct-store-has? not "typeinfo.used" ct-store-has? and if
        "typeinfo.words" 1 ct-store-set
        ":asm _type_table [*] -> [* | t:TypeTable:rax] { lea rax, [rel l2_type_info] }\n;" ct-program-add-source
    end
    "typeinfo.marks" map-new ct-store-get-or map-keys let ns in
        ns list-length for i in
            "_type_of_" i __ti-n string-append let w in
                w ct-definition-exists? not if
                    ":asm " w string-append " [*] -> [* | T:TypeInfo:rax] { lea rax, [rel ..@l2_type_info_u" string-append i __ti-n string-append
                    "] }\n;" string-append ct-program-add-source
                end
            end
        end
    end
end
compile-only

#__ti-unasked [*, types, chosen | marks] -> [*]
# An error at the first `type-of NAME` of a type the table has not.
word __ti-unasked
    let types chosen marks in
        marks map-keys let ns in
            ns list-length for i in
                marks ns i list-get __ti-get 1 list-get dup token-lexeme let tok n in
                    chosen n map-has? not if
                        types n __ti-type? if
                            "type-of: '" n __ti-shown string-append "' has no type info: write `type-info " string-append n __ti-shown string-append
                            "` after it, or compile with --type-info" string-append
                        else "type-of: '" n __ti-shown string-append "' is no struct, enum, bits type or variant" string-append end
                        tok _ti-fail
                    end
                end
            end
        end
    end
end
compile-only

#__ti-unmade [*] -> [*]
# An error where the program reads a table it did not ask for.
word __ti-unmade
    ct-program-defs let defs in
        defs list-length for i in
            defs i list-get let d in
                d ct-def-own? and-if d ct-def-reached? end if
                    d ct-def-tokens dup nil? if drop list-new else syntax>list end let toks in
                        toks list-length for k in
                            toks k list-get dup token-lexeme dup "." string-split list-last let tok w last in
                                "type_find type_count type_at" " " string-split last list-contains? if
                                    w ": no type has type info: write `type-info NAME` after a type, or compile with --type-info" string-append
                                    tok _ti-fail
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end
compile-only

#__ti-reads? [*, code:ptr | len:int] -> [* | flag]
# The assembly names l2_type_info.
word __ti-reads?
    let a n in
        # ("l2_type_" and "ype_info", 8 bytes at once)
        n 11 - 0 max for i in
            a i + @ 0x5f657079745f326c == if a i + 4 + @ 0x6f666e695f657079 == if 1 ret end end
        end
        0
    end
end
compile-only

#_ti-emitted [* | event] -> [*]
# program.emitted, of a program that asked for no type info: a table of no
# types when a word that reads it is kept, as a library's and --no-dce's are,
# else nothing.
word _ti-emitted
    drop __ti-wanted? not if
        ct-program-code __ti-reads? if
            "align 4\n" map-new map-new "l2_type_info" map-new __ti-text string-append ct-output-append-data
        end
    end
end
compile-only

#_ti-checked [* | event] -> [*]
# program.checked: the table, in the program's data.
word _ti-checked
    drop
    "typeinfo.marks" map-new ct-store-get-or __ti-types let marks types in
        types __ti-chosen let chosen in
            types chosen marks __ti-unasked
            __ti-wanted? not if __ti-unmade ret end
            marks map-clone let labels in
                marks map-keys let ns in
                    ns list-length for i in
                        labels ns i list-get "..@l2_type_info_u" marks ns i list-get __ti-get 0 list-get __ti-n string-append map-set drop
                    end
                end
                "align 4\n" types chosen "l2_type_info" labels __ti-text string-append ct-output-append-data
            end
        end
    end
end
compile-only

#_ti-on [*] -> [*]
# The three handlers, once (a program may import what --type-info loads too).
word _ti-on
    "typeinfo.on" ct-store-has? if ret end
    "typeinfo.on" 1 ct-store-set
    "program.parsed" "_ti-parsed" nil ct-event-subscribe drop
    "program.checked" "_ti-checked" nil ct-event-subscribe drop
    "program.emitted" "_ti-emitted" nil ct-event-subscribe drop
end
compile-only

#plugin-init [*] -> [*]
word plugin-init "typeinfo.all" 1 ct-store-set _ti-on end
compile-only

#_ti-mark [* | token] -> [* | word]
# type-of's name noted: the word that gives its type.
word _ti-mark
    let tok in
        "typeinfo.marks" map-new ct-store-get-or let marks in
            marks tok token-lexeme map-get if else
                drop list-new marks map-length list-append tok list-append
                "typeinfo.marks" marks tok token-lexeme 3 pick map-set ct-store-set
            end
            0 list-get let n in
                ct-program-events? not if tok n __ti-here-word end
                "_type_of_" n __ti-n string-append
            end
        end
    end
end
compile-only

# ---------------------------------------------------------------------------
#  In an eval or the REPL: made at once
# ---------------------------------------------------------------------------

#__ti-place [*, labels | expression] -> [* | n]
# "A - B", or a number.
word __ti-place
    " - " string-split let labels parts in
        parts list-length 2 == if
            labels parts 0 list-get __ti-get labels parts 1 list-get __ti-get -
        elif parts 0 list-get dup "0x4954324c" string-equal? if drop 0x4954324c else try-string>int drop end
    end
end
compile-only

#__ti-assemble [*, lines, labels | to] -> [* | bytes]
# The table's lines (__ti-text's), as bytes in memory from `to` on when that
# is not 0; the labels' places are noted.
word __ti-assemble
    0 let ls labels to at in
        ls list-length for i in
            ls i list-get let l in
                # (a text's: `LABEL: db "TEXT"`)
                l ": db \"" string-split let text in
                    text list-length 2 == if
                        labels text 0 list-get at map-set drop
                        text 1 list-get 0 -1 string-slice let t in
                            t __ti-bytes let a n in to if to at + a n memcpy 2drop end n at+! end
                        end
                    elif l ":" string-ends-with? if labels l 0 -1 string-slice at map-set drop
                    elif l "e: db 0" string-ends-with? if
                        labels l 0 -6 string-slice at map-set drop
                        to if to at + 0 u8! end 1 at+!
                    elif l string-strip "align 4" string-equal? if at 3 + 4 / 4 * at!
                    else
                        l string-strip dup 0 3 string-slice swap 3 over string-length string-slice ", " string-split
                        let op values in
                            op "dw " string-equal? if 2 elif op "dd " string-equal? if 4 else 8 end let size in
                                values list-length for k in
                                    to if
                                        to at + labels values k list-get __ti-place
                                        size 2 == if u16! elif size 4 == if u32! else ! end
                                    end
                                    size at+!
                                end
                            end
                        end
                    end
                end
            end
        end
        at
    end
end
compile-only

#_ti_swap [*, a | b] -> [*, b | a]
# A string of compile-time code comes out as its two cells.
:asm _ti_swap [*, a:rax | b:rdx] -> [*, b:rdx | a:rax] { }
;

#__ti-bytes [*, addr | len] -> [*, addr | len]
# A string as its two cells.
word __ti-bytes _ti_swap swap end
compile-only

#__ti-here-word [*, token | n] -> [*]
# The word of a `type-of`, as the table is now.
word __ti-here-word
    let tok n in
        __ti-types let types in
            types __ti-chosen let chosen in
                map-new tok token-lexeme list-new n list-append tok list-append map-set types chosen rot __ti-unasked
                "_type_of_" n __ti-n string-append let w in
                    w ct-definition-exists? not if
                        "word " w string-append " _type_table " string-append chosen tok token-lexeme __ti-get __ti-n string-append
                        " tt_at end" string-append ct-definition-register-source drop
                    end
                end
            end
        end
    end
end
compile-only

#_ti-here [*] -> [*]
# The table of what was asked for so far, in the place of the one before.
word _ti-here
    __ti-types let types in
        types types __ti-chosen "l2_type_info" map-new __ti-text "\n" string-split map-new
        let ls labels in
            ls labels 0 __ti-assemble halloc let to in
                ls labels to __ti-assemble drop
                "word _type_table " to int>string string-append " end" string-append ct-definition-register-source drop
            end
        end
    end
end
compile-only
