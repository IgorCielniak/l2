# registry - a table of commands made from the words themselves: a plugin
# (l2s -p registry), or a file the program imports
#
#   import plugins/registry.sl
#
#   #cmd-build [* | args] -> [* | code]
#   word cmd-build ... end command "build" "compile a program"
#   word cmd-remove ... end command "remove" command "rm"
#
#   word main
#     1 arg command-find if call else ... "unknown command" ... end
#   end
#
# command "NAME" ["DOC"], after a definition's end (on its line), names it;
# a word may have several names.  Once the program is read the table is
# made, in the order of the definitions:
#
#   command-find  [*, name | len] -> [*, fn | found]   the word's address
#   command-count [*] -> [* | n]
#   command-name  [* | i] -> [*, addr | len]           the i-th name, from 0
#   command-help   [* | i] -> [*, addr | len]           its DOC ("" when none)
#   command-fn    [* | i] -> [* | fn]                  its word's address
#
# A name given twice is an error.

import stdlib.sl
import ../ct_store.sl

#_command-text [* | token] -> [* | text]
# A string literal's token, as it is written (else an error).
word _command-text
    dup token-lexeme "\"" string-starts-with? not if
        "command: a string is expected after it: command \"NAME\" [\"DOC\"]" ct-parser-error
    end
    token-lexeme
end
compile-only

#_command-h [* | h] -> [*]
# The modifier's handler: the name, and the text after it, kept with the
# word's name.
word _command-h
    let h in
        ct-parser-eof? if "command: a name is expected: command \"NAME\" [\"DOC\"]" ct-modifier-error end
        ct-parser-consume dup token-line
        let t line in
            t _command-text
            "commands.names" map-new ct-store-get-or
            let name names in
                names name map-get
                let old found in
                    found if
                        "the command " name string-append " is already the word '" string-append old string-append "'" string-append
                        ct-modifier-error
                    end
                end
                "commands.names" names name h ct-def-name map-set ct-store-set
                "\"\""
                let doc in
                    ct-parser-eof? not if
                        0 ct-parser-peek dup token-line line == swap token-lexeme "\"" string-starts-with? and if
                            ct-parser-consume token-lexeme doc!
                        end
                    end
                    "commands.list" dup list-new ct-store-get-or
                    list-new name list-append doc list-append h ct-def-name list-append
                    list-append ct-store-set
                end
            end
        end
    end
end
compile-only

#_command-table [*, head, field, prefix | default] -> [* | source]
# A word that gives a field of the i-th command: a match on i.
word _command-table
    let field pre default in
        " match " string-append 0
        "commands.list" list-new ct-store-get-or
        let src i cmds in
            cmds list-length for
                src "[" string-append i int>string string-append "] => " string-append
                pre string-append cmds i list-get field list-get string-append "\n" string-append src!
                i 1 + i!
            end
            src "[_] => " string-append default string-append " end end\n" string-append
        end
    end
end
compile-only

#_command-find-text [*] -> [* | source]
# command-find: a match on the name.
word _command-find-text
    "word command-find match " 0
    "commands.list" list-new ct-store-get-or
    let src i cmds in
        cmds list-length for
            cmds i list-get
            let c in
                src "[" string-append c 0 list-get string-append "] => &" string-append
                c 2 list-get string-append " 1\n" string-append src!
            end
            i 1 + i!
        end
        src "[_] => 0 0 end end\n" string-append
    end
end
compile-only

#_command-tables [* | event] -> [*]
# program.parsed: the words above, once.
word _command-tables
    drop
    "commands.made" ct-store-has? if ret end
    "commands.made" 1 ct-store-set
    _command-find-text
    "word command-count " "commands.list" list-new ct-store-get-or list-length int>string string-append " end\n" string-append string-append
    "word command-name" 0 "" "\"\"" _command-table string-append
    "word command-help" 1 "" "\"\"" _command-table string-append
    "word command-fn" 2 "&" "0" _command-table string-append
    ct-program-add-source
end
compile-only

#_command-init [*] -> [*]
word _command-init
    "command" "_command-h" "suffix" nil ct-modifier-define
    "program.parsed" "_command-tables" nil ct-event-subscribe drop
end
compile-only
compile-time _command-init
