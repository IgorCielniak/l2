# l2s's own variables and tables, by name.
#
#   var NAME                   a cell
#   var NAME:TYPE              a cell that holds a TYPE: NAME@, NAME! and NAME+!
#                              as of gvars.sl's `global NAME:TYPE`
#   var NAME TYPE              a struct (`var oa-db OaBuf`)
#   var NAME BYTES             a block
#   table NAME BYTES [TYPE]    a table of the region (see "Memory" in
#                              l2s_base.sl)
#   table-at NAME START BYTES  one at a fixed place, after the others
#
# The word gives the variable's address, a table's word where the table
# starts.  In an :asm body the variable is [rel v_NAME], with a _ for each
# - of its name: `[rel v_ct_sp]` (a table's: the cell with its address).
#
# They lie one after another in the bss, from l2s_vars to l2s_vars_end
# (vars-end), which libl2s keeps for each of its contexts: a variable of a
# session is a var, or a global between l2s-globals and l2s-globals-end.

import lang/ct_store.sl
import lang/gvars.sl

[*] -> [*]
word vars-start "alignb 16\nl2s_vars:" ct-output-append-bss end
compile-only
[*] -> [*]
word vars-end "l2s_vars_end:" ct-output-append-bss end
compile-only

[* | name:any] -> [* | label:any]
word var-label "v_" swap "-" "_" string-replace string-append end
compile-only

# The room of a variable in the bss.
[*, label:any | bytes:any] -> [*]
word var-room
    dup 8 % 0 != if "a variable's size is a multiple of 8 bytes" ct-parser-error end
    ": resb " swap int>string string-append string-append ct-output-append-bss
end
compile-only

# The next token when it is on tok's line, taken; else nil.
[* | tok:any] -> [* | lexeme:any]
word var-rest
    0 ct-parser-peek
    let tok next in
        next nil? if nil ret end
        next token-line tok token-line != if nil ret end
        ct-parser-consume token-lexeme
    end
end
compile-only

[*] -> [*]
word var
    ct-parser-consume dup token-lexeme ":" string-contains? if
        gvars-typed-name over token-lexeme var-label
        dup 8 var-room gvars-accessor ret
    end
    dup var-rest
    let name type in
        name token-lexeme var-label
        let label in
            type nil? if 8 "ptr" type!
            elif type try-string>int if "ptr" type!
            else drop nil end
            let bytes in
                bytes nil? if
                    # (the size of a struct: known to code compiled here)
                    label "-room" string-append
                    let room in
                        `word $( room ) $( "\"" label string-append "\"" string-append ) $( type ".size" string-append ) var-room end
                        compile-only
                        compile-time $( room )` emit
                    end
                else
                    label bytes var-room
                end
                `[*] -> [* | p:$( type ):rax] inline :asm $( name ) { lea rax, [rel $( label )] } ;` emit
            end
        end
    end
end
immediate
compile-only

# The tables so far (each a list of its name, its label, where it starts in
# the region and its size) and the bytes they take.
[*] -> [* | tables:any]
word tables-list "tables" ct-store-get not if drop list-new end end
compile-only
[*] -> [* | bytes:any]
word tables-bytes "tables-bytes" ct-store-get not if drop 0 end end
compile-only

[*, name:any, start:any, bytes:any | type:any] -> [*]
word table-add
    let name start bytes type in
        name token-lexeme var-label
        let label in
            label 8 var-room
            "tables" tables-list
            list-new name token-lexeme list-append label list-append start list-append bytes list-append
            list-append ct-store-set
            `[*] -> [* | p:$( type ):rax] inline :asm $( name ) { mov rax, [rel $( label )] } ;` emit
        end
    end
end
compile-only

[*] -> [* | n:any]
word table-number
    ct-parser-consume token-lexeme try-string>int not if "a number of bytes is expected" ct-parser-error end
end
compile-only

[*] -> [*]
word table
    ct-parser-consume table-number over var-rest dup nil? if drop "ptr" end
    let name bytes type in
        name tables-bytes bytes type table-add
        "tables-bytes" tables-bytes bytes + ct-store-set
    end
end
immediate
compile-only

[*] -> [*]
word table-at ct-parser-consume table-number table-number "ptr" table-add end
immediate
compile-only

# The words that need every table: tables-place sets each table's cell to
# its slot in the region (l2s-base's), tables-guard makes the next to last
# page of each slot unusable, and guard-table tells the table whose guard
# page is at an offset.  room: the bytes the region has for the tables.
[* | room:any] -> [*]
word tables-laid
    tables-bytes over > if "the tables' slots take more than the region has for them" ct-parser-error end
    drop
    "" "" ""
    let place guard which in
        tables-list list-length for
            tables-list tables-list list-length r@ - list-get
            let t in
                t 0 list-get t 1 list-get t 2 list-get t 3 list-get
            end
            let name label at bytes in
                at bytes + 8192 - int>string at bytes + 4096 - int>string
                let page after in
                    place "    mov rcx, " string-append at int>string string-append
                        "\n    add rcx, rax\n    mov [rel " string-append label string-append "], rcx\n" string-append place!
                    guard "    l2s-base @ " string-append page string-append
                        " + 4096 0 syscall.mprotect drop\n" string-append guard!
                    which "    dup " string-append page string-append " >= over " string-append after string-append
                        " < and if drop \"" string-append name string-append "\" ret end\n" string-append which!
                end
            end
        end
        "[*] -> [*]\n:asm tables-place {\n    mov rax, [rel v_l2s_base]\n" place string-append "} ;\n" string-append
        "[*] -> [*]\nword tables-guard\n" string-append guard string-append "end\n" string-append
        "[* | off:int] -> [*, addr:ptr | n:int]\nword guard-table\n" string-append which string-append "    drop 0 0\nend\n" string-append
        "l2s_vars.sl" ct-tokenizer-run ct-parser-inject
    end
end
compile-only
