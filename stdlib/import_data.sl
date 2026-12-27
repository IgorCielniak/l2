# import_data - struct types made from a data file (JSON, CSV, INI), and the
# words that read such a file into them and write it back
#
#   import import_data.sl
#
#   import-json "config.json" as Config         # {"name": "x", "server": {"port": 80},
#                                               #  "users": [{"id": 1}, {"id": 2, "mail": "a@b"}]}
#   word main
#       "config.json" Config.load exit_if_error # config.json:3:13: server.port: expected an int, got "80"
#       let c:Config in
#           c.name@ puts
#           c.server.port@ puti cr
#           c.users.count@ for i in
#               i c.users[] let u:Config.Users in
#                   u.id@ puti cr
#                   u.mail?@ if u.mail@ puts end
#               end
#           end
#           8080 c.server.port!
#           c "config.json" Config.save drop
#           c Config.free
#       end
#       0
#   end
#
# `import-json "FILE" as NAME` reads FILE when the program is compiled (it is
# looked for as an import is, and the program is built again when it changes)
# and makes the struct NAME from it; import-csv and import-ini do the same for
# the other formats.  A misspelt field is then an error of the compiler.
#
# FILE is a sample, not a schema.  What is made of its values:
#   true, false         flag
#   12                  int, when all of them are
#   1.5, 1e3            float, also when only some of them are
#   "text"              str
#   {...}               a struct inside the struct, its type NAME.Server for
#                       the field `server`
#   [...]               an array: IntList, FloatList, FlagList, StrList or, of
#                       objects, NAME.Users.List of NAME.Users, whose fields
#                       are those of all its elements
#   several of these, only null, {} and []'s elements
#                       JsonNode, a json.sl node (0: none)
# A field that some of the objects do not have, or that is null in one, may be
# missing: beside `mail` the struct has the flag `mail?`.  A file whose value
# is an array, and an array in an array, is a struct with one field, `items`.
# A name no field can have is written with _ for what is wrong in it
# ("max size": max_size, "2nd": _2nd).
#
# CSV: the header has the fields' names; NAME has one field, the array `items`
# of NAME.Items.  A column is int, float (as JSON writes them: 007 is a str) or
# flag when all its fields are, or are empty (then it may be missing); else str.
# INI: a section is a struct, the keys before the first section are NAME's own.
#
# What the sample cannot say is said after it:
#   import-json "config.json" as Config with
#       server.port u16         # another type: i8 ... u64, f32, an enum (by its
#                               # names), a kind, JsonNode
#       server.host ?           # may be missing
#       users.mail str          # must be there
#       +server.timeout int?    # a field the sample does not have
#       strict                  # a field the type does not have is an error
#       show                    # prints the structs when compiled
#   end
# (In a CSV file a field is a column's name alone: `id u8`; in a JSON array of
# objects items.id.)
# `show`, or -D IMPORT_DATA_SHOW for all, prints source that can be put in the
# program in place of the import: the structs, and `data-words NAME json`, which
# makes the same words for a struct written by hand:
#   data-words NAME json|csv|ini [with OPTION ... end], an OPTION one of
#       strict              as above
#       key S.F "text"      the field F of the struct S is "text" in the file
#       null S.F            when it is missing it is written as null
#       array S             S is written as an array, that of its one field
#
# The words of NAME:
#   NAME.load    [*, path | len] -> [*, v:NAME, err | err_len]
#   NAME.parse   [*, text | len] -> [*, v:NAME, err | err_len]
#                err is empty and v the struct, or v is 0 and err (a new string)
#                says what is wrong and where; exit_if_error prints it and ends
#                the program
#   NAME.free    [* | v:NAME] -> [*]        with all its strings and arrays
#   NAME.save    [*, v:NAME, path | len] -> [* | res]   0 or a negative errno
#   NAME.text    [*, sb:ptr | v:NAME] -> [* | sb:ptr]   appended to a strbuf.sl
#   NAME.sample  [*] -> [*, addr | len]     FILE's text, in the program only when
#                it is used: values to begin with
#   S.F[], S.F@[] [*, v:S | i] -> [* | e]   the element i's address, its value
#                (not of structs); `i v.users[]` on a `let v:S`.  No index is
#                checked.
# The strings and the arrays are v's: they are there until NAME.free.  A field
# may be set to a string or an array of the program's own.

import stdlib.sl
import ct_store.sl
import data_load.sl

# ---------------------------------------------------------------------------
#  Helpers
# ---------------------------------------------------------------------------

#__id-fail [*, message | token] -> [*]
# An error at the token.
word __id-fail
    let msg tok in
        "error" "import-data-invalid" "ct_diagnostic" nil msg tok token-origin list-new
        diagnostic-new ct-diagnostic-raise
    end
end
compile-only

#__id-get [*, map | key] -> [* | value]
word __id-get map-get drop end
compile-only

#__id-join [*, nil, parts ... | last] -> [* | text]
# The strings from the nil on, joined.
word __id-join
    begin
        swap dup nil? if drop break end
        swap string-append
    again
end
compile-only

#__id-shown [* | name] -> [* | name]
# A name as the source has it: a private one is UNIT:NAME.
word __id-shown ":" string-split list-last end
compile-only

#__id-cells [* | text] -> [*, addr:ptr | len:int]
# A compile-time string's bytes, for the words of a program.
word __id-cells
    8 halloc let s p in
        p s !
        p @ s string-utf8-length
        p hfree
    end
end
compile-only

#__id-syntax [*, text | token] -> [* | syntax]
# The text's tokens, placed at the token.
word __id-syntax
    list-new let text t out in
        text "<import_data.sl>" ct-tokenizer-run let toks in
            toks list-length for k in
                out t toks k list-get token-lexeme token-with-lexeme list-append drop
            end
        end
        out list>syntax
    end
end
compile-only

#__id-emit [*, text | token] -> [*]
# The text read as source, placed at the token.
word __id-emit __id-syntax emit end
compile-only

#__id-next [*] -> [* | token]
# The next token, nil at the end.
word __id-next 0 ct-parser-peek dup nil? not if drop ct-parser-consume end end
compile-only

#__id-options [* | at] -> [* | tokens]
# The tokens of a `with ... end` that follows, else an empty list.
word __id-options
    list-new let at out in
        0 ct-parser-peek dup nil? if drop 0 else token-lexeme "with" string-equal? end not if out ret end
        ct-parser-consume drop
        begin
            __id-next dup nil? if drop "a `with` here has no `end`" at __id-fail end
            let t in
                t token-lexeme "end" string-equal? if break end
                out t list-append drop
            end
        again
        out
    end
end
compile-only

# ---------------------------------------------------------------------------
#  A type's table
# ---------------------------------------------------------------------------
# The table of a type being made is a map:
#   cells   its cells so far
#   at      the cell where each struct's part begins, by the struct's name
#   bytes   the names' bytes, after the cells; the cells that are places in
#           them are listed in `texts`
#   types   the program's types by name
#   token   where an error is
#   format  "json", "csv" or "ini"
#   keys, nulls, arrays   data-words' options, by S.F and S
#   structs the names of the structs, as they were met

#__id-types [*] -> [* | map]
# The program's types by name.
word __id-types
    map-new let m in
        ct-program-types let l in
            l list-length for i in l i list-get let t in m t "name" __id-get t map-set drop end end
        end
        m
    end
end
compile-only

#__id-put [*, table, i | value] -> [*]
# A cell of the table set.
word __id-put let m i v in m "cells" __id-get i v list-set drop end end
compile-only

#__id-room [*, table | n] -> [* | at]
# n cells more, 0: the number of the first.
word __id-room
    swap "cells" __id-get let n l in
        l list-length
        n for l 0 list-append drop end
    end
end
compile-only

#__id-put-text [*, table, i | text] -> [*]
# A name put in the table, its place and its length in the cells i and i + 1.
word __id-put-text
    let m i s in
        s __id-cells m "bytes" __id-get let a n bytes in
            m i bytes list-length __id-put
            m i 1 + n __id-put
            m "texts" __id-get i list-append drop
            n for k in bytes a k + u8@ list-append drop end
        end
    end
end
compile-only

#__id-base [* | kind] -> [* | name]
# The built-in kind a kind of the program's own is over.
word __id-base
    let k in
        begin
            k ct-kind-info dup nil? if drop break end
            dup "form" __id-get "distinct" string-equal? not if drop break end
            "base" __id-get k!
        again
        k
    end
end
compile-only

#__id-int-range [* | type] -> [*, low, high | width]
# The range of an int type; width 0: it is none.
word __id-int-range
    let t in
        t "i8" string-equal? if -128 127 1 ret end
        t "u8" string-equal? t "byte" string-equal? or if 0 255 1 ret end
        t "i16" string-equal? if -32768 32767 2 ret end
        t "u16" string-equal? if 0 65535 2 ret end
        t "i32" string-equal? if -2147483648 2147483647 4 ret end
        t "u32" string-equal? if 0 4294967295 4 ret end
        t "int" string-equal? t "i64" string-equal? or t "8" string-equal? or if
            1 63 shl 0x7fffffffffffffff 8 ret
        end
        0 0 0
    end
end
compile-only

#__id-list-of [* | type] -> [* | element]
# What an array's struct (data, count) holds: "int", "float", "flag", "str",
# "JsonNode" or a struct's name; nil for another struct.
word __id-list-of
    let t in
        t "name" __id-get let n in
            n "IntList" string-equal? if "int" ret end
            n "FloatList" string-equal? if "float" ret end
            n "FlagList" string-equal? if "flag" ret end
            n "StrList" string-equal? if "str" ret end
            n "JsonList" string-equal? if "JsonNode" ret end
        end
        t "fields" __id-get let fs in
            fs list-length 2 == not if nil ret end
            fs 0 list-get "name" __id-get "data" string-equal? fs 1 list-get "name" __id-get "count" string-equal? and not if nil ret end
            fs 0 list-get "type" __id-get let d in
                d "*" string-ends-with? if d 0 -1 string-slice else nil end
            end
        end
    end
end
compile-only

#__id-field-at [*, fields | name] -> [* | field]
# The field of that name, nil: none.
word __id-field-at
    let fs n in
        fs list-length for i in fs i list-get dup "name" __id-get n string-equal? if ret end drop end
        nil
    end
end
compile-only

#__id-cannot [*, table, what | why] -> [*]
word __id-cannot
    let m what why in
        nil "data-words: " what __id-shown ": " why __id-join m "token" __id-get __id-fail
    end
end
compile-only

# The cells of a DataTable and of a DataRow.
const __ID_HEAD 3
const __ID_ROW 9

#__id-row [*, table, row, what | type] -> [*]
# What a field of the type (its name in the source) holds, put in the row's
# cells: its tag, a, b and width.  what: the field, for an error.
word __id-row
    let m row what type in
        m "types" __id-get type map-get let t found in
            found if
                t "form" __id-get let form in
                    form "enum" string-equal? if
                        m row 3 + DATA_TAG_ENUM __id-put
                        m row 8 + 8 __id-put
                        t "fields" __id-get let ms in
                            m ms list-length 3 * 1 + __id-room let at in
                                m row 4 + at 8 * __id-put
                                m at ms list-length __id-put
                                ms list-length for i in
                                    ms i list-get at 1 + i 3 * + let e cell in
                                        m cell e "value" __id-get __id-put
                                        m cell 1 + e "name" __id-get __id-put-text
                                    end
                                end
                            end
                        end
                        ret
                    end
                    form "struct" string-equal? form "cstruct" string-equal? or not if
                        m what nil "a " form " cannot be read from a file" __id-join __id-cannot
                    end
                    t __id-list-of let e in
                        e nil? if
                            m row 3 + DATA_TAG_STRUCT __id-put
                            m row 4 + m t __id-table 8 * __id-put
                        else
                            m row 3 + DATA_TAG_LIST __id-put
                            m __ID_ROW __id-room let el in
                                m row 4 + el 8 * __id-put
                                m el 6 + -1 __id-put
                                m el what e __id-row
                                m row 5 + e "str" string-equal? if 16 else m "types" __id-get e map-get if "size" __id-get else drop 8 end end __id-put
                            end
                        end
                    end
                end
                ret
            end
        end
        type "JsonNode" string-equal? if m row 3 + DATA_TAG_NODE __id-put ret end
        type __id-base let base in
            base "str" string-equal? if m row 3 + DATA_TAG_STR __id-put ret end
            base "flag" string-equal? if m row 3 + DATA_TAG_FLAG __id-put ret end
            base "u64" string-equal? if m row 3 + DATA_TAG_U64 __id-put m row 8 + 8 __id-put ret end
            base "float" string-equal? base "f64" string-equal? or base "f32" string-equal? or if
                m row 3 + DATA_TAG_FLOAT __id-put
                m row 8 + base "f32" string-equal? if 4 else 8 end __id-put
                ret
            end
            base __id-int-range let low high width in
                width 0 == if
                    m what nil "a field of the type '" type "' cannot be read from a file" __id-join __id-cannot
                end
                m row 3 + DATA_TAG_INT __id-put
                m row 4 + low __id-put
                m row 5 + high __id-put
                m row 8 + width __id-put
            end
        end
    end
end
compile-only

#__id-table [*, table | type] -> [* | at]
# The part of the struct in the table: the number of its first cell.
word __id-table
    let m t in
        t "name" __id-get t "fields" __id-get let n fs in
            m "at" __id-get n map-get if ret end drop
            # (`F?`, a flag after F, is no field of the file)
            list-new let own in
                fs list-length for i in
                    fs i list-get let f in
                        f "name" __id-get let fname in
                            fname "?" string-ends-with? if fs fname 0 -1 string-slice __id-field-at nil? else 1 end if own f list-append drop end
                        end
                    end
                end
                m own list-length __ID_ROW * __ID_HEAD + __id-room let at in
                    m "at" __id-get n at map-set drop
                    m "structs" __id-get n list-append drop
                    m at own list-length __id-put
                    m at 1 + t "size" __id-get __id-put
                    m "arrays" __id-get n map-has? if
                        m at 2 + 1 __id-put
                        own list-length 1 == if fs 0 list-get "holds" __id-get "struct" string-equal? else 0 end not if
                            m n "`array` is for a struct with one field, an array" __id-cannot
                        end
                    end
                    own list-length for i in
                        own i list-get at __ID_HEAD + i __ID_ROW * + let f row in
                            f "name" __id-get let fname in
                                nil n "." fname __id-join let full in
                                    m row m "keys" __id-get full map-get not if drop fname end __id-put-text
                                    m row 2 + f "offset" __id-get __id-put
                                    fs fname "?" string-append __id-field-at let there in
                                        m row 6 + there nil? if -1 else there "offset" __id-get end __id-put
                                    end
                                    m "nulls" __id-get full map-has? if m row 7 + 1 __id-put end
                                    f "array?" map-get if else drop 0 end if
                                        m full "an array of a fixed COUNT cannot be read from a file: use a list" __id-cannot
                                    end
                                    m row full f "type" __id-get __id-row
                                end
                            end
                        end
                    end
                    at
                end
            end
        end
    end
end
compile-only

#__id-check-flat [*, table, type | sections?] -> [*]
# A CSV row's struct, or an INI file's (sections?: its structs are looked at
# too), has only fields a text can be.
word __id-check-flat
    let m t sections in
        t "fields" __id-get let fs in
            fs list-length for i in
                fs i list-get let f in
                    m "types" __id-get f "type" __id-get map-get let ft found in
                        found if ft "form" __id-get "enum" string-equal? not else f "type" __id-get "JsonNode" string-equal? end if
                            found sections and if ft __id-list-of nil? else 0 end if m ft 0 __id-check-flat
                            else
                                m nil t "name" __id-get "." f "name" __id-get __id-join
                                nil "a " m "format" __id-get " file has no such value" __id-join __id-cannot
                            end
                        end
                    end
                end
            end
        end
    end
end
compile-only

#__id-asm [* | table] -> [* | text]
# The body of the word that gives the table: its cells, then the names' bytes.
word __id-asm
    let m in
        m "cells" __id-get m "bytes" __id-get m "texts" __id-get let cells bytes texts in
            texts list-length for i in
                texts i list-get let k in m k cells k list-get cells list-length 8 * + __id-put end
            end
            list-new let out in
                out "    lea rax, [rel .t]\n    sub r12, 8\n    mov [r12], rax\n    ret\n    align 8\n.t:" list-append drop
                cells list-length for i in
                    out i 16 % if ", " else "\n    dq " end list-append drop
                    out cells i list-get int>string list-append drop
                end
                bytes list-length for i in
                    out i 32 % if ", " else "\n    db " end list-append drop
                    out bytes i list-get int>string list-append drop
                end
                out "\n" list-append drop
                out "" string-join
            end
        end
    end
end
compile-only

#__id-effect [*, name | effect] -> [*]
word __id-effect ct-definition-set-kinds drop end
compile-only

#__id-lists [*, table, struct, path, type | out] -> [*]
# The words for the arrays of the struct (its name), those of the structs in
# it too: path is where the type (a map) lies in it, "" or "server.".
word __id-lists
    let m s path t out in
        t "fields" __id-get let fs in
            fs list-length for i in
                fs i list-get let f in
                    m "types" __id-get f "type" __id-get map-get if
                        dup "form" __id-get "struct" string-equal? not if drop nil end
                    else drop nil end
                    let ft in
                        ft nil? not if
                            nil s "." path f "name" __id-get __id-join ft __id-list-of let full e in
                                e nil? if m s nil path f "name" __id-get "." __id-join ft out __id-lists
                                else
                                    m "types" __id-get e map-has? let recs in
                                        out nil "inline word " full "[] swap " full ".data@ swap "
                                        recs if e ".[]" string-append else e "str" string-equal? if "16 * +" else "8 * +" end end
                                        " end\n" __id-join list-append drop
                                        full "[]" string-append nil "[*, v:" s " | i:int] -> [* | " recs if "e:" e string-append else "at:ptr" end "]" __id-join __id-effect
                                        recs not if
                                            out nil "inline word " full "@[] " full "[] " e "str" string-equal? if "str@" else "@" end " end\n" __id-join list-append drop
                                            full "@[]" string-append nil "[*, v:" s " | i:int] -> [* | e:" e "]" __id-join __id-effect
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
compile-only

#__id-make [*, name, format | options] -> [*]
# The words of the type (its token) for the format (its name): see the top.
# options is a map: strict, keys, nulls, arrays.
word __id-make
    let name format options in
        map-new "cells" list-new map-set "at" map-new map-set "bytes" list-new map-set "texts" list-new map-set
        "types" __id-types map-set "token" name map-set "format" format map-set "structs" list-new map-set
        "keys" options "keys" __id-get map-set "nulls" options "nulls" __id-get map-set "arrays" options "arrays" __id-get map-set
        name token-lexeme let m n in
            m "types" __id-get n map-get let t found in
                found if t "form" __id-get "struct" string-equal? else 0 end not if
                    nil "data-words: '" n __id-shown "' is no struct" __id-join name __id-fail
                end
                ct-program-events? if n ".load" string-append ct-definition-exists? else 0 end if
                    nil "data-words: '" n __id-shown "' has these words already, for one format" __id-join name __id-fail
                end
                format "csv" string-equal? if
                    t "fields" __id-get let fs in
                        fs list-length 1 == if m "types" __id-get fs 0 list-get "type" __id-get map-get if __id-list-of else drop nil end else nil end
                        let e in
                            e nil? if 0 else m "types" __id-get e map-has? end not if
                                m n "a CSV file's struct has one field, an array of structs" __id-cannot
                            end
                            m m "types" __id-get e __id-get 0 __id-check-flat
                        end
                    end
                end
                format "ini" string-equal? if m t 1 __id-check-flat end
                m t __id-table drop
                "keys" options m __id-known
                "nulls" options m __id-known
                name n ".table" string-append token-with-lexeme name m __id-asm token-with-lexeme
                let table body in `:asm $(table) { $(body) } ;` emit end
                n ".table" string-append "[*] -> [* | table:ptr]" __id-effect
                format "json" string-equal? if " DATA_JSON " elif format "csv" string-equal? if " DATA_CSV " else " DATA_INI " end
                options "strict" map-has? if "1 " else "0 " end list-new
                let fmt strict out in
                    out nil "word " n ".parse \"\" " n ".table" fmt strict "_data_parse end\n" __id-join list-append drop
                    out nil "word " n ".load " n ".table" fmt strict "_data_load end\n" __id-join list-append drop
                    out nil "word " n ".free _data_free end\n" __id-join list-append drop
                    out nil "word " n ".text " n ".table" fmt "_data_text end\n" __id-join list-append drop
                    out nil "word " n ".save " n ".table" fmt "_data_save end\n" __id-join list-append drop
                    n ".parse" string-append nil "[* | text:str] -> [*, v:" n " | err:str]" __id-join __id-effect
                    n ".load" string-append nil "[* | path:str] -> [*, v:" n " | err:str]" __id-join __id-effect
                    n ".free" string-append nil "[* | v:" n "] -> [*]" __id-join __id-effect
                    n ".text" string-append nil "[*, sb:ptr | v:" n "] -> [* | sb:ptr]" __id-join __id-effect
                    n ".save" string-append nil "[*, v:" n " | path:str] -> [* | res:int]" __id-join __id-effect
                    m "structs" __id-get let ss in
                        ss list-length for i in
                            ss i list-get let s in m s "" m "types" __id-get s __id-get out __id-lists end
                        end
                    end
                    out "" string-join name __id-emit
                end
            end
        end
    end
end
compile-only

#__id-known [*, option, options | table] -> [*]
# Each S.F the option names is a field of a struct of the type.
word __id-known
    let what options m in
        options what __id-get map-keys let ks in
            ks list-length for i in
                ks i list-get let k in
                    k "." string-split let parts in
                        nil parts 0 parts list-length 1 - list-slice "." string-join __id-join let s in
                            m "at" __id-get s map-has? if m "types" __id-get s __id-get "fields" __id-get parts list-last __id-field-at nil? else 1 end if
                                nil "data-words: no struct of '" m "token" __id-get token-lexeme __id-shown "' has the field '" k __id-shown "' (as in `key Config.Server.port \"port\"`)" __id-join
                                options "tokens" __id-get k __id-get __id-fail
                            end
                        end
                    end
                end
            end
        end
    end
end
compile-only

#__id-top [* | at] -> [*]
# An error at the token unless it stands at the top level.
word __id-top
    let at in
        ct-parser-definition nil? not if
            nil at token-lexeme " stands at the top level, not in the definition of '" ct-parser-definition __id-shown "'" __id-join at __id-fail
        end
    end
end
compile-only

#__id-string? [* | token] -> [* | flag]
word __id-string? token-lexeme "\"" string-starts-with? end
compile-only

#data-words [*] -> [*]
# data-words NAME FORMAT [with OPTION ... end]: see the top.
word data-words
    ct-parser-current dup __id-top let at in
        2 for i in i ct-parser-peek nil? if "data-words needs a struct and a format: data-words Config json" at __id-fail end end
        ct-parser-consume ct-parser-consume at __id-options let name format opts in
            __id-on
            format token-lexeme let f in
                f "json" string-equal? f "csv" string-equal? or f "ini" string-equal? or not if
                    nil "data-words: the format is json, csv or ini, not '" f "'" __id-join format __id-fail
                end
                map-new "keys" map-new map-set "nulls" map-new map-set "arrays" map-new map-set "tokens" map-new map-set 0
                let o i in
                    begin
                        i opts list-length >= if break end
                        opts i list-get dup token-lexeme let t w in
                            i 1 + i!
                            w "strict" string-equal? if o "strict" 1 map-set drop
                            elif w "key" string-equal? w "null" string-equal? or w "array" string-equal? or if
                                i opts list-length >= if nil "data-words: `" w "` needs a name" __id-join t __id-fail end
                                opts i list-get let s in
                                    i 1 + i!
                                    o "tokens" __id-get s token-lexeme s map-set drop
                                    w "array" string-equal? if o "arrays" __id-get s token-lexeme 1 map-set drop
                                    elif w "null" string-equal? if o "nulls" __id-get s token-lexeme 1 map-set drop
                                    else
                                        i opts list-length >= if 1 else opts i list-get __id-string? not end if
                                            "data-words: `key` needs a field and its name in the file: key Config.max_size \"max size\"" t __id-fail
                                        end
                                        o "keys" __id-get s token-lexeme opts i list-get __id-unquote map-set drop
                                        i 1 + i!
                                    end
                                end
                            else
                                nil "data-words: '" w "' is not strict, key, null or array" __id-join t __id-fail
                            end
                        end
                    again
                    name f o __id-make
                end
            end
        end
    end
end
immediate
compile-only

#__id-unquote [* | token] -> [* | text]
# A string literal's text (its escapes: \\" and \\\\).
word __id-unquote
    token-lexeme 1 -1 string-slice "\\\"" "\"" string-replace "\\\\" "\\" string-replace
end
compile-only

# ---------------------------------------------------------------------------
#  What a sample's values are
# ---------------------------------------------------------------------------
# These run in the compiler, on a copy of the file's bytes (see data_load.sl):
# no string literals and no match in them.

# The kinds of values seen in a place.
const __SEEN_FLAG 1
const __SEEN_INT 2
const __SEEN_FLOAT 4
const __SEEN_STR 8
const __SEEN_ARRAY 16
const __SEEN_OBJECT 32

# What was seen in one place of the file: a field, or the elements of an array.
struct Seen
    field key ptr           # its name (0: an element, the root)
    field key_len int
    field kinds int         # __SEEN_... of its values
    field times int         # how many values it had
    field nulls int         # how many of them were null (CSV, INI: empty)
    field objects int       # how many of them were objects
    field first Seen*       # the fields of these
    field last Seen*
    field next Seen*        # the next field of the object it is in
    field element Seen*     # what the elements of its arrays are (0: no array)
end

#__sn_new [*, key:ptr | len:int] -> [* | s:Seen]
word __sn_new
    let a n in
        Seen.size halloc as Seen let s:Seen in
            s Seen.size memzero
            a s.key! n s.key_len!
            s
        end
    end
end

#__sn_field [*, s:Seen, guess:Seen, key:ptr | len:int] -> [* | f:Seen]
# The field with the key, made when it is new; the guess is looked at first.
word __sn_field
    let s:Seen f:Seen a n in
        f if f.key_len@ n == if f.key@ n a n streq if f ret end end end
        s.first@ f!
        begin
            f 0 == if break end
            f.key_len@ n == if f.key@ n a n streq if f ret end end
            f.next@ f!
        again
        a n __sn_new let new:Seen in
            s.last@ if s.last@ new Seen.next! else new s.first! end
            new s.last!
            new
        end
    end
end

#__sn_note [*, s:Seen | kind:int] -> [*]
# A value of the kind (0: null) in the place.
word __sn_note
    let s:Seen k in
        s.times@ 1 + s.times!
        k 0 == if s.nulls@ 1 + s.nulls! else s.kinds@ k bor s.kinds! end
    end
end

#__sn_element [* | s:Seen] -> [* | e:Seen]
word __sn_element
    let s:Seen in
        s.element@ 0 == if 0 0 __sn_new s.element! end
        s.element@
    end
end

#__sn_json [*, d:DataText | s:Seen] -> [* | ok:flag]
# The value there noted in the place.
word __sn_json
    let d:DataText s:Seen in
        d _data_ws let c in
            c '{' == c '[' == or if
                d _data_deeper not if 0 ret end
                s c '{' == if __SEEN_OBJECT else __SEEN_ARRAY end __sn_note
                c '{' == if s.objects@ 1 + s.objects! else s __sn_element drop end
                d.p@ 1 + d.p!
                d _data_ws c 2 + == if d.p@ 1 + d.p! d.depth@ 1 - d.depth! 1 ret end
                s.first@ let f:Seen in
                    begin
                        c '{' == if
                            d _data_key let a n in
                                n 0 < if 0 ret end
                                s f a n __sn_field f!
                            end
                            d f __sn_json not if 0 ret end
                            f.next@ f!
                        else
                            d s.element@ __sn_json not if 0 ret end
                        end
                        d c 2 + c '{' == if DATA_ERR_OBJECT else DATA_ERR_ARRAY end _data_next let more in
                            more 0 < if 0 ret end
                            more 0 == if 1 ret end
                        end
                    again
                end
            end
            c '"' == if s __SEEN_STR __sn_note d _data_string nip 0 >= ret end
            c '-' == c '0' >= c '9' <= and or if
                d.p@ d.p@ d.end@ _data_number let from to whole in
                    to 0 == if d from DATA_ERR_NUMBER _data_err 0 ret end
                    whole if from to from - _data_int nip else 0 end
                    if __SEEN_INT else __SEEN_FLOAT end s swap __sn_note
                    to d.p!
                    1 ret
                end
            end
            c 0 < if d d.p@ DATA_ERR_END _data_err 0 ret end
            d _data_word let w in
                w 0 < if d d.p@ DATA_ERR_BYTE _data_err 0 ret end
                s w 2 == if 0 else __SEEN_FLAG end __sn_note
                1
            end
        end
    end
end

#__sn_text [*, s:Seen, addr:ptr | len:int] -> [*]
# A CSV field or an INI value noted in the place.
word __sn_text
    let s:Seen a n in
        n 0 == if s 0 __sn_note ret end
        a n _data_flag 0 >= if s __SEEN_FLAG __sn_note ret end
        a a n + _data_number let q whole in
            q a n + == if
                whole if a n _data_int nip if s __SEEN_INT __sn_note ret end
                else s __SEEN_FLOAT __sn_note ret end
            end
        end
        s __SEEN_STR __sn_note
    end
end

#__sn_object [* | s:Seen] -> [*]
# One more object in the place.
word __sn_object let s:Seen in s __SEEN_OBJECT __sn_note s.objects@ 1 + s.objects! end end

#__sn_csv [*, d:DataText | e:Seen] -> [* | ok:flag]
# The rows noted, e what a row is.
word __sn_csv
    let d:DataText e:Seen in
        1 d.line!
        # (the header: two names alike are one field)
        begin
            d _data_cell let a n more in
                more 0 < if 0 ret end
                a n __sn_new let f:Seen in
                    e.last@ if e.last@ f Seen.next! else f e.first! end
                    f e.last!
                end
                more 0 == if break end
            end
        again
        while d.p@ d.end@ < do
            d.line@ 1 + dup d.line!
            e.first@ 1 let line f:Seen more in
                d _data_cell more! let a n in
                    n more or e.first@ e.last@ == or if
                        more 0 < if 0 ret end
                        e __sn_object
                        f a n __sn_text
                        f.next@ f!
                        begin
                            more 0 == if break end
                            f 0 == if d d.p@ DATA_ERR_CELLS _data_err line d.line! 0 ret end
                            d _data_cell more! let b m in
                                more 0 < if 0 ret end
                                f b m __sn_text
                            end
                            f.next@ f!
                        again
                        while f do f 0 __sn_note f.next@ f! end
                    end
                end
            end
        end
        1
    end
end

#__sn_ini [*, d:DataText | root:Seen] -> [* | ok:flag]
# The keys and the sections noted.
word __sn_ini
    let d:DataText root:Seen in
        root __sn_object
        root let s:Seen in
            begin
                d _data_line let a n indent in
                    indent 0 < if 1 ret end
                    d.line@ let line in
                        a u8@ '[' == if
                            a n + 1 - u8@ ']' != if d a DATA_ERR_SECTION _data_err 0 ret end
                            root 0 a 1 + a n + 1 - _data_trim __sn_field s!
                            s.objects@ 0 == if s __sn_object end
                        else
                            d a n _data_pair let k kn v vn in
                                kn 0 < if d a DATA_ERR_PAIR _data_err line d.line! 0 ret end
                                s 0 k kn __sn_field let f:Seen in
                                    # (a key set again: its last value is the one)
                                    0 f.kinds! 0 f.times! 0 f.nulls!
                                    f v vn __sn_text
                                end
                            end
                        end
                    end
                end
            again
        end
    end
end

#__sn_free [* | s:Seen] -> [*]
word __sn_free
    let s:Seen in
        s if
            s.element@ __sn_free
            s.first@ let f:Seen in
                while f do f.next@ f __sn_free f! end
            end
            s hfree
        end
    end
end

#__sn_line [* | d:DataText] -> [*, line:int | column:int]
# Where the text is wrong (column 0: only the line is known).
word __sn_line
    let d:DataText in
        d.line@ if d.line@ 0 ret end
        d.start@ 1 let p line in
            begin
                p d.at@ over - 10 index_of_byte let k in
                    k 0 < if break end
                    p k 1 + + p!
                    line 1 + line!
                end
            again
            line d.at@ p - 1 +
        end
    end
end

# ---------------------------------------------------------------------------
#  The structs' source
# ---------------------------------------------------------------------------
# What the source is made with is a map:
#   out     the source, a list of texts
#   opts    the corrections, by path: maps of kind, there ("?" or not), add?,
#           token; `used` is set when the path was found
#   words   data-words' options for it: texts
#   names   the names of the types made
#   sample  the file's text;  format  as data-words has it;  token

const __ID_ASCII " !\"#$%&'()*+,-./0123456789:;<=>?@ABCDEFGHIJKLMNOPQRSTUVWXYZ[\\]^_`abcdefghijklmnopqrstuvwxyz{|}~"

#__id-char [*, m, p:ptr | n:int] -> [*, text | bytes:int]
# The character at p as a string, and its bytes.  One that is not ASCII is
# taken from the file's text.
word __id-char
    let m p n in
        p u8@ let b in
            b 32 < b 127 == or if "import: a control character in a field's name" m "token" __id-get __id-fail end
            b 127 < if __ID_ASCII b 32 - b 31 - string-slice 1 ret end
            1 let k in
                while k n < if p k + u8@ 0xc0 band 0x80 == else 0 end do k 1 + k! end
                m "sample" __id-get dup __id-cells let text a len in
                    0 0 let i chars in
                        begin
                            i k + len > if
                                "import: write the characters of a field's name themselves, not as \\u escapes" m "token" __id-get __id-fail
                            end
                            a i + k p k streq if break end
                            a i + u8@ 0xc0 band 0x80 != if chars 1 + chars! end
                            i 1 + i!
                        again
                        text chars chars 1 + string-slice k
                    end
                end
            end
        end
    end
end
compile-only

#__id-names [*, m | s:Seen] -> [*, key | name]
# A field's name in the file, and as a struct's field: letters, digits, _ and -
# with a letter or _ first.
word __id-names
    let m s:Seen in
        "" "" 0 let key name i in
            while i s.key_len@ < do
                m s.key@ i + s.key_len@ i - __id-char let ch k in
                    key ch string-append key!
                    s.key@ i + u8@ let b in
                        b 32 bor dup 'a' >= swap 'z' <= and b '_' == or b 127 > or if name ch string-append
                        elif b '0' >= b '9' <= and b '-' == or if
                            i if name else "_" end ch string-append
                        else name "_" string-append end
                        name!
                    end
                    i k + i!
                end
            end
            key name dup "" string-equal? over "end" string-equal? or if "_" string-append end
        end
    end
end
compile-only

#__id-cap [* | name] -> [* | name]
# With a capital first.
word __id-cap dup 0 1 string-slice string-upper swap dup string-length 1 swap string-slice string-append end
compile-only

#__id-sub [*, m, type, names | name] -> [* | type]
# The name of the struct a field of the type holds: NAME.Field, with _ after
# it when a field of the type or a struct before has that.
word __id-sub
    let m type names name in
        name __id-cap name!
        begin
            name "List" string-equal? names name map-has? or m "names" __id-get nil type "." name __id-join map-has? or not if break end
            name "_" string-append name!
        again
        nil type "." name __id-join
        m "names" __id-get over 1 map-set drop
    end
end
compile-only

#__id-add [*, m | text] -> [*]
word __id-add swap "out" __id-get swap list-append drop end
compile-only

#__id-list-type [* | kind] -> [* | type]
# The list of the kind's values, nil: there is none.
word __id-list-type
    let k in
        k "int" string-equal? if "IntList" ret end
        k "float" string-equal? if "FloatList" ret end
        k "flag" string-equal? if "FlagList" ret end
        k "str" string-equal? if "StrList" ret end
        k "JsonNode" string-equal? if "JsonList" ret end
        nil
    end
end
compile-only

#__id-array [*, m, e:Seen, type | path] -> [* | type]
# The type of an array of what e is, type its elements' when they are structs.
word __id-array
    let m e:Seen type path in
        e.nulls@ if "JsonList" ret end
        e.kinds@ __SEEN_OBJECT == if e.first@ else 0 end if
            m e type path __id-struct
        elif e.kinds@ __SEEN_ARRAY == if
            # (an array in an array: a struct that is one)
            m "words" __id-get nil "array " type __id-join list-append drop
            m e.element@ type ".Items" string-append path __id-array let list in
                m nil "struct " type "\n    field items " list "\nend\n" __id-join __id-add
            end
        else
            m e __id-scalar __id-list-type ret
        end
        m nil "struct " type ".List\n    field data " type "*\n    field count int\nend\n" __id-join __id-add
        type ".List" string-append
    end
end
compile-only

#__id-scalar [*, m | s:Seen] -> [* | kind]
# The kind of a place that is no struct and no array.
word __id-scalar
    let m s:Seen in
        s.kinds@ let k in
            k __SEEN_FLAG == if "flag" ret end
            k __SEEN_INT == if "int" ret end
            k __SEEN_INT __SEEN_FLOAT bor bnot band 0 == k 0 != and if "float" ret end
            k __SEEN_STR == if "str" ret end
            m "format" __id-get "json" string-equal? if "JsonNode" else "str" end
        end
    end
end
compile-only

#__id-missing? [*, m, parent:Seen, s:Seen | kind] -> [* | flag]
# The field may be missing: an object does not have it, or it is null there.
word __id-missing?
    let m parent:Seen s:Seen kind in
        kind "JsonNode" string-equal? if s.times@ parent.objects@ < ret end
        m "format" __id-get "json" string-equal? not if kind "str" string-equal? if 0 ret end end
        s.times@ parent.objects@ < s.nulls@ 0 > or
    end
end
compile-only

#__id-struct [*, m, s:Seen, type | path] -> [*]
# The source of the struct for the objects of a place, after that of those in
# it.  path: "" or where it is, "server.", for the corrections.
word __id-struct
    let m s:Seen type path in
        # each field's name first: the types' names look at them all
        map-new list-new s.first@ let names fields f:Seen in
            while f do
                m f __id-names let key name in
                    while names name map-has? do name "_" string-append name! end
                    names name 1 map-set drop
                    fields map-new "key" key map-set "name" name map-set list-append drop
                end
                f.next@ f!
            end
            s.first@ f!
            list-new let lines in
                fields list-length for i in
                    fields i list-get "name" __id-get path over string-append m "opts" __id-get over map-get let name full o found in
                        found if o "used" 1 map-set drop o "add" map-has? if "import: the file has this field already" o "token" __id-get __id-fail end end
                        found if o "kind" __id-get else nil end let kind in
                            f.kinds@ let k in
                                kind nil? if
                                    k __SEEN_OBJECT == if f.first@ else 0 end if
                                        m type names name __id-sub dup let sub in m f sub full "." string-append __id-struct end
                                    elif k __SEEN_ARRAY == if
                                        m f.element@ m type names name __id-sub full "." string-append __id-array
                                    else m f __id-scalar end
                                else
                                    # (a kind given to an array is its elements')
                                    k __SEEN_ARRAY == kind "JsonNode" string-equal? not and if
                                        kind __id-list-type dup nil? if
                                            drop "import: an array's elements are int, float, flag, str or JsonNode; `JsonNode` for the whole of it" o "token" __id-get __id-fail
                                        end
                                    else kind end
                                end
                            end
                            let written in
                                lines nil "    field " name " " written "\n" __id-join list-append drop
                                found if
                                    # (a kind alone: it must be there)
                                    o "there" __id-get kind nil? not or if o "there" __id-get else m s f written __id-missing? end
                                else m s f written __id-missing? end if
                                    lines nil "    field " name "? flag\n" __id-join list-append drop
                                    f.nulls@ m "format" __id-get "json" string-equal? and if m "words" __id-get nil "null " type "." name __id-join list-append drop end
                                end
                            end
                        end
                        fields i list-get "key" __id-get let key in
                            key name string-equal? not if
                                m "words" __id-get nil "key " type "." name " \"" key "\\" "\\\\" string-replace "\"" "\\\"" string-replace "\"" __id-join list-append drop
                            end
                        end
                    end
                    f.next@ f!
                end
                # the fields the author adds
                m "opts" __id-get map-keys let ps in
                    ps list-length for i in
                        ps i list-get m "opts" __id-get over __id-get let p o in
                            o "add" map-has? o "used" map-has? not and if
                                path "" string-equal? if p "." string-contains? not else p path string-starts-with? if
                                    p path string-length p string-length string-slice "." string-contains? not
                                else 0 end end if
                                    o "used" 1 map-set drop
                                    p "." string-split list-last let name in
                                        lines nil "    field " name " " o "kind" __id-get "\n" __id-join list-append drop
                                        o "there" __id-get if lines nil "    field " name "? flag\n" __id-join list-append drop end
                                    end
                                end
                            end
                        end
                    end
                end
                m nil "struct " type "\n" lines "" string-join "end\n" __id-join __id-add
            end
        end
    end
end
compile-only

#__id-correct [*, opts | tokens] -> [*, strict? | show?]
# The corrections after an import, read into the map opts.
word __id-correct
    0 0 0 let opts toks strict show i in
        while i toks list-length < do
            toks i list-get dup token-lexeme let t w in
                i 1 + i!
                w "strict" string-equal? if 1 strict!
                elif w "show" string-equal? if 1 show!
                else
                    i toks list-length >= if nil "import: `" w "` needs a type after it, or ? when it may be missing" __id-join t __id-fail end
                    toks i list-get dup token-lexeme let kt k in
                        i 1 + i!
                        map-new "token" kt map-set let o in
                            k "?" string-ends-with? if 1 k 0 -1 string-slice k! else 0 end o "there" 2 pick map-set drop drop
                            k "" string-equal? if o "kind" nil map-set drop
                            else
                                k __id-type? not if nil "import: '" k "' is no type: an int's (int, i8 ... u64), float, f32, flag, str, JsonNode, or a kind or an enum defined before" __id-join kt __id-fail end
                                o "kind" k map-set drop
                            end
                            w "+" string-starts-with? if
                                w 1 w string-length string-slice w!
                                o "add" 1 map-set drop
                                k "" string-equal? if "import: a field that is added needs a type" kt __id-fail end
                            end
                            o "path" t map-set drop
                            opts w o map-set drop
                        end
                    end
                end
            end
        end
        strict show
    end
end
compile-only

#__id-type? [* | name] -> [* | flag]
# A field of the type can be read from a file.
word __id-type?
    let k in
        k "JsonNode" string-equal? k "f32" string-equal? or k "f64" string-equal? or k "u64" string-equal? or if 1 ret end
        k __id-int-range nip nip if 1 ret end
        __id-types k map-get if "form" __id-get "enum" string-equal? ret end drop
        k __id-base let b in
            b "int" string-equal? b "float" string-equal? or b "flag" string-equal? or b "str" string-equal? or
        end
    end
end
compile-only

#__id-show? [*] -> [* | flag]
word __id-show?
ifdef IMPORT_DATA_SHOW
    1
elsedef
    0
endif
end
compile-only

#__id-err [* | code] -> [* | text]
word __id-err
    let c in
        list-new
        "?" list-append "the text ends in the middle of a value" list-append "expected a value" list-append
        "a string with no end" list-append "a control character in a string" list-append "a bad escape in a string" list-append
        "a malformed number" list-append "expected ':' after the key" list-append "expected ',' or '}'" list-append
        "expected ',' or ']'" list-append "expected a key in quotes" list-append "nested too deep" list-append
        "something after the end of the value" list-append "a quoted field with no end" list-append
        "more fields than the header names" list-append "a section with no ]" list-append "expected KEY = VALUE" list-append
        c list-get
    end
end
compile-only

#__id-guess [*, m, name, d:DataText | file] -> [* | root:Seen]
# The sample looked at; an error at the file's token when it is malformed.
word __id-guess
    let m name d:DataText file in
        m "format" __id-get let f in
            0 0 __sn_new let root:Seen in
                f "json" string-equal? if
                    d root __sn_json dup if d _data_ws 0 >= if drop d d.p@ DATA_ERR_MORE _data_err 0 end end
                elif f "csv" string-equal? if d root __sn_element __sn_csv root __SEEN_ARRAY __sn_note
                else d root __sn_ini end
                not if
                    d __sn_line let line col in
                        nil file token-lexeme 1 -1 string-slice ":" line int>string col if ":" col int>string string-append else "" end
                        ": " d.err@ __id-err __id-join file __id-fail
                    end
                end
                root
            end
        end
    end
end
compile-only

#_data-import [* | sample] -> [*]
# The structs and the words of the import noted last, from the file's text.
word _data-import
    "import_data.request" ct-store-get drop let sample r in
        r "name" __id-get r "format" __id-get r "file" __id-get let name format file in
            name token-lexeme map-new let type opts in
                opts r "options" __id-get __id-correct __id-show? or let strict show in
                    map-new "out" list-new map-set "opts" opts map-set "words" list-new map-set "names" map-new map-set
                    "sample" sample map-set "format" format map-set "token" file map-set
                    sample __id-cells DataText.size halloc let m a n d:DataText in
                        # (a copy: the strings are decoded where they stand)
                        n 1 + halloc let copy in
                            copy a n memcpy 2drop copy n + 0 u8!
                            d copy n _data_open
                            m name d file __id-guess let root:Seen in
                                root.kinds@ __SEEN_OBJECT == if root.first@ else 0 end if m root type "" __id-struct
                                elif root.kinds@ __SEEN_ARRAY == if
                                    m "words" __id-get nil "array " type __id-join list-append drop
                                    m root.element@ type ".Items" string-append "" __id-array let list in
                                        m nil "struct " type "\n    field items " list "\nend\n" __id-join __id-add
                                    end
                                else
                                    "import: the file is not an object with fields, or an array" file __id-fail
                                end
                                root __sn_free
                            end
                            copy hfree d hfree
                        end
                        opts map-keys let ps in
                            ps list-length for i in
                                opts ps i list-get __id-get let o in
                                    o "used" map-has? not if
                                        nil "import: the file has no field '" ps i list-get "'"
                                        o "add" map-has? if " to add this to" else "; +" ps i list-get string-append " TYPE? adds one" string-append end __id-join
                                        o "path" __id-get __id-fail
                                    end
                                end
                            end
                        end
                        # (a CSV file is an array anyway)
                        format "csv" string-equal? if m "words" list-new map-set drop end
                        strict if m "words" __id-get "strict" list-append drop end
                        m "out" __id-get "" string-join nil " " type " " format __id-join
                        m "words" __id-get list-empty? not if nil " with\n    " m "words" __id-get "\n    " string-join "\nend" __id-join string-append end
                        let source rest in
                            show if
                                nil "# " file token-lexeme ", read as:\n" source "data-words" rest "\n" __id-join type type __id-shown string-replace eputs
                            end
                            # (the word by the name it has here: this file may be imported as ALIAS)
                            source name __id-syntax `data-words` syntax-concat rest name __id-syntax syntax-concat emit
                        end
                    end
                end
            end
        end
    end
end
compile-only

#_data-embedded [*] -> [*]
# After the embed of the import noted last: its text read, when there is one
# (else the embed said why).
word _data-embedded
    "import_data.request" ct-store-get drop "name" __id-get let name in
        name token-lexeme ".sample" string-append let text in
            text ct-definition-exists? not if ret end
            name text token-with-lexeme name text "-read" string-append token-with-lexeme let sample read in
                `word $(read) $(sample) _data-import end immediate compile-only $(read)` emit
            end
        end
    end
end
immediate
compile-only

#__id-import [* | format] -> [*]
# FILE as NAME [with ... end], after an import word.
word __id-import
    ct-parser-current dup __id-top let format at in
        nil at token-lexeme " needs a file and a name: " at token-lexeme " \"data." format "\" as Data" __id-join let usage in
            3 for i in i ct-parser-peek nil? if usage at __id-fail end end
            ct-parser-consume ct-parser-consume ct-parser-consume let file as name in
                file __id-string? as token-lexeme "as" string-equal? and not if usage at __id-fail end
                at __id-options let options in
                    "import_data.request" map-new "name" name map-set "format" format map-set "file" file map-set "options" options map-set ct-store-set
                    __id-on
                    # (at the file's token, where one that is not found is an error)
                    nil "embed " name token-lexeme ".sample " file token-lexeme __id-join file __id-emit
                    `_data-embedded` emit
                end
            end
        end
    end
end
compile-only

#__id-on [*] -> [*]
# What the words that are made call, imported once by its own names.
word __id-on
    "import_data.on" ct-store-has? if ret end
    "import_data.on" 1 ct-store-set
    "import data_load.sl" ct-parser-current __id-emit
end
compile-only

#import-json [*] -> [*]
# import-json "FILE" as NAME [with ... end]: see the top.
word import-json "json" __id-import end
immediate
compile-only

#import-csv [*] -> [*]
# import-csv "FILE" as NAME [with ... end]: see the top.
word import-csv "csv" __id-import end
immediate
compile-only

#import-ini [*] -> [*]
# import-ini "FILE" as NAME [with ... end]: see the top.
word import-ini "ini" __id-import end
immediate
compile-only

#__id-forms [*] -> [*]
# Each defines the name after its `as`, and words of it.
word __id-forms
    "import-json FILE as NAME" ct-parser-register-definition-form
    "import-csv FILE as NAME" ct-parser-register-definition-form
    "import-ini FILE as NAME" ct-parser-register-definition-form
end
compile-only
compile-time __id-forms
