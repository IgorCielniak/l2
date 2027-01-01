# The help under an unknown word that a file of the standard library defines
# (selfhost/l2s_hints.sl): which import to add.  No list is kept, so the names
# are taken from the files here too.
import stdlib.sl
import ./support.sl
import fs.sl

# A program compiled (its first import given): it does not.
[* | text:str] -> [*]
word compile
    let t n in
        "p.sl" "import stdlib.sl\n" t n str_cat write-scratch 2drop
        scratch l2s-in "p.sl --no-cache -o p" args run
    end
end

# The program's error has the help.
[*, text:str | help:str] -> [*]
word says let t n h m in t n compile out+err h m assert-contains end end

# The program's error names no import.
[* | text:str] -> [*]
word silent compile code 0 assert!= out+err "add `import" assert-not-contains end

[* | code:str] -> [* | text:str]
word in-main "word main " 2swap str_cat " 0 end\n" str_cat end

test "a word, a name with a parenthesis, a pointer"
    "5 halloc drop" in-main "help: 'halloc' is defined in hma.sl: add `import hma.sl`" says
    "5 q( 1 + ) qcall drop" in-main "'q' is defined in lang/quot.sl: add `import lang/quot.sl`" says
    "&halloc drop" in-main "'halloc' is defined in hma.sl: add `import hma.sl`" says
end

test "what libraries make definitions with"
    "global x\nword main 0 end\n" "'global' is defined in lang/gvars.sl: add `import lang/gvars.sl`" says
    "make Ps Soa(P)\nword main 0 end\n" "'make' is defined in lang/template.sl: add `import lang/template.sl`" says
    "[* | n:int] -> [*]\nhook h\nword main 0 end\n" "'hook' is defined in lang/hook.sl: add `import lang/hook.sl`" says
    "law $x 0 + => $x\nword main 0 end\n" "'law' is defined in lang/law.sl: add `import lang/law.sl`" says
    "type-info\nword main 0 end\n" "'type-info' is defined in lang/typeinfo.sl: add `import lang/typeinfo.sl`" says
end

test "modifiers"
    "never alloc word main 0 end\n" "'never' is defined in lang/never.sl: add `import lang/never.sl`" says
    "word f 1 drop end max-stack 100\nword main 0 end\n" "'max-stack' is defined in lang/max_stack.sl: add `import lang/max_stack.sl`" says
end

test "a block nothing opened: the error is its end's"
    "format R big\n    field n u8\nend\nword main 0 end\n" "'format' is defined in format.sl: add `import format.sl`" says
    "enum Color red green end\nword main 0 end\n" "'enum' is defined in lang/enum.sl: add `import lang/enum.sl`" says
    "try 1 catch drop end" in-main "'try' is defined in except.sl: add `import except.sl`" says
    "task-group end" in-main "'task-group' is defined in taskgroup.sl: add `import taskgroup.sl`" says
    "word main 0 end end\n" silent
    # (a definition not ended, with the next import and block in it)
    "word f 1 drop\n\nimport lang/enum.sl\nenum A x end\nenum B x end\nword main 0 end\n" "'f' has no `end`: the `import` at line 4 is in it" says
end

test "kinds and types"
    "let d:Dec in d drop end" in-main "'Dec' is defined in decimal.sl: add `import decimal.sl`" says
    "struct A field d Dec end\nword main 0 end\n" "'Dec' is defined in decimal.sl: add `import decimal.sl`" says
    "[* | d:Dec] -> [*]\nword f drop end\nword main 0 end\n" compile
    out+err "error[effect-wrong]: 'Dec' is no type" assert-contains
    out+err "'Dec' is defined in decimal.sl: add `import decimal.sl`" assert-contains
end

test "code run by the compiler"
    "word f 5 halloc drop end\ncompile-only immediate\nword main f 0 end\n" "'halloc' is defined in hma.sl: add `import hma.sl`" says
end

test "the larger libraries: a name of theirs, one of the stdlib first, an import without its directory"
    "resp_html" in-main "'resp_html' is defined in web/routes.sl: add `import web/routes.sl`" says
    "let x:HttpExchange in x drop end" in-main "'HttpExchange' is defined in web/server.sl: add `import web/server.sl`" says
    "5 halloc drop" in-main compile out+err "import web/" assert-not-contains
    # (one nearly right is not told)
    "resp_htm" in-main compile out+err "import web/" assert-not-contains
    "import web/routes.sl as w\nword main 0 resp_html drop 0 end\n" "'resp_html' is 'w.resp_html' here: web/routes.sl is imported as w" says
    "import html.sl\nword main 0 end\n" "did you mean 'web/html.sl'?" says
    "import is.sl\nword main 0 end\n" "did you mean 'lang/is.sl'?" says
    "import nosuchthing.sl\nword main 0 end\n" compile out+err "did you mean" assert-not-contains
end

test "a file that is imported, under another name or without the word"
    "import hma.sl as h\nword main 5 halloc drop 0 end\n" "'halloc' is 'h.halloc' here: hma.sl is imported as h" says
end

test "without stdlib.sl"
    "p.sl" "word main 5 puti 0 end\n" write-scratch 2drop
    scratch l2s-in "p.sl --no-cache -o p" args run
    out+err "'puti' comes with stdlib.sl: add `import stdlib.sl`" assert-contains
end

test "a name nearly right: of an import only when nothing here is as near"
    "hallok" in-main "did you mean 'halloc'? It is defined in hma.sl: add `import hma.sl`" says
    "putti" in-main compile out+err "did you mean 'puti'?" assert-contains out+err "add `import" assert-not-contains
    "foobarbaz" in-main silent
    # (near to several: the ones found first move for a nearer one)
    "1 2 bitset_get" in-main "did you mean 'bitset_" says out+err "in bitset.sl: add `import bitset.sl`" assert-contains
    # (what is a file's own is not told)
    "_type_table" in-main silent
end

test "the fix of the diagnostic: the import after the others"
    "p.sl" "# a program\nimport stdlib.sl\n\nword main 5 halloc drop 0 end\n" write-scratch 2drop
    scratch l2s-in "p.sl --no-cache -o p --diagnostics-format json" args run
    out+err "\"fixes\":[{\"line\":3,\"column\":1,\"length\":0,\"replacement\":\"import hma.sl\\n\",\"certain\":true}]" assert-contains
    scratch l2s-in "p.sl --no-cache -o p --diagnostics-format sarif" args run
    out+err "insert 'import hma.sl'" assert-contains
    # (after the last of several)
    "p.sl" "import stdlib.sl\n# the numbers\nimport float.sl\nword main 5 halloc drop 0 end\n" write-scratch 2drop
    scratch l2s-in "p.sl --no-cache -o p --diagnostics-format json" args run
    out+err "\"fixes\":[{\"line\":4,\"column\":1,\"length\":0,\"replacement\":\"import hma.sl\\n\",\"certain\":true}]" assert-contains
    # (no import yet: before the first line of the program)
    "p.sl" "# a program\n\nword main 5 halloc drop 0 end\n" write-scratch 2drop
    scratch l2s-in "p.sl --no-cache -o p --diagnostics-format json" args run
    out+err "\"fixes\":[{\"line\":3,\"column\":1,\"length\":0,\"replacement\":\"import hma.sl\\n\",\"certain\":true}]" assert-contains
end

test "the REPL"
    scratch l2s-in "--repl" args "5 halloc\nword f task-group end end\n" cmd_stdin run
    out+err "'halloc' is defined in hma.sl: add `import hma.sl`" assert-contains
    out+err "'task-group' is defined in taskgroup.sl: add `import taskgroup.sl`" assert-contains
end

test "eval"
    "e.sl" "import stdlib.sl\nimport eval.sl\nword main \"5 halloc\" eval drop \"let d:Dec in end\" eval drop 0 end\n" write-scratch 2drop
    scratch l2s-in "e.sl --no-cache -o e" args run code 0 assert=
    "./e" scratch-path cmd_new run
    out+err "'halloc' is defined in hma.sl: add `import hma.sl`" assert-contains
    out+err "'Dec' is defined in decimal.sl: add `import decimal.sl`" assert-contains
end

# The first public word a file defines at the start of a line ("" for none).
[* | text:str] -> [* | name:str]
word first-word
    let t n in
        n 0 while 2dup > do
            t over + n 2 pick - "\nword " index_of let k in
                k 0 < if 2drop "" ret end
                k 6 + +
            end
            dup t + dup while dup u8@ 32 > do 1 + end over - let a m in
                a u8@ '_' != a u8@ '$' != and a m "main" streq not and if 2drop a m ret end
            end
        end
        2drop ""
    end
end

test "each file of stdlib/: its first word names it"
    0
    library-files let count names in
        names strlist_len for j in
            names j strlist_get let f fn in
                f fn ".sl" ends_with? if
                    "stdlib/" f fn str_cat root-path file_read ignore first-word let w wn in
                        wn 0 > if
                            "p.sl" "word main " w wn str_cat " 0 end\n" str_cat write-scratch 2drop
                            scratch l2s-in "p.sl --no-cache -o p" args run
                            out+err "unknown word" contains? if
                                "'" w wn str_cat "' " str_cat let q qn in
                                    out+err q qn "is defined in " str_cat f fn str_cat ": add `import " str_cat contains?
                                    out+err q qn "comes with stdlib.sl: add" str_cat contains? or not if
                                        f fn ewrite_buf " " ewrite_buf w wn ewrite_buf "\n" ewrite_buf
                                        out+err "the import" assert-contains
                                    end
                                end
                                1 count+!
                            end
                        end
                    end
                end
            end
        end
        count 100 > 1 assert=
    end
end
