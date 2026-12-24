# commands - a small language for the commands of a program
#
#   commands up up show
#
# `commands SET NAME : HELP ... end` makes SET.run, which calls do-NAME for
# a name, and SET.help, which prints a line for each.  The program of
# docs/tutorials/ct_dsl.md.

import stdlib.sl
import str.sl
import gvars.sl

# ---------------------------------------------------------------------------
#  The language
# ---------------------------------------------------------------------------

#next-token [*] -> [* | token]
word next-token
    ct-parser-eof? if "commands: missing end" ct-parser-error end
    ct-parser-consume
end
compile-only

#rest-of-line [* | line] -> [* | text]
# The tokens left on that line, with spaces between them.
word rest-of-line
    list-new let line words in
        while ct-parser-eof? not do
            0 ct-parser-peek token-line line == not if break end
            words ct-parser-consume token-lexeme list-append words!
        end
        words " " string-join
    end
end
compile-only

#fail-at [*, message | token] -> [*]
# Ends the compile with the message at the token's place.
word fail-at let token in token token-line token token-column ct-parser-error-at end end
compile-only

#command-names [*] -> [*, names | helps]
# Reads "NAME : HELP" lines up to the end.
word command-names
    list-new list-new let names helps in
        begin
            next-token let name in
                name token-lexeme "end" string-equal? if break end
                names name token-lexeme list-contains? if
                    "commands: this command is there twice" name fail-at
                end
                next-token let colon in
                    colon token-lexeme ":" string-equal? not if
                        "commands: write NAME : HELP" colon fail-at
                    end
                end
                names name token-lexeme list-append names!
                helps name token-line rest-of-line list-append helps!
            end
        again
        names helps
    end
end
compile-only

#text-literal [*, text | token] -> [* | token]
# The text as a string literal, at the token's place in the source.
word text-literal swap "\"" swap string-append "\"" string-append token-with-lexeme end
compile-only

#emit-run [*, set | names] -> [*]
# SET.run [* | name:str] -> [* | found:flag]: runs the command do-NAME.
word emit-run
    let set names in
        `word $( set token-lexeme ).run let name:str in` emit
        names list-length for i in
            names i list-get let name in
                `name $( name set text-literal ) streq if do-$( name ) 1 ret end` emit
            end
        end
        `0 end end` emit
    end
end
compile-only

#emit-help [*, set, names | helps] -> [*]
# SET.help [*] -> [*]: prints a line for each command.
word emit-help
    let set names helps in
        `word $( set token-lexeme ).help` emit
        names list-length for i in
            "  " names i list-get string-append ": " string-append
            helps i list-get string-append let line in
                `$( line set text-literal ) puts` emit
            end
        end
        `end` emit
    end
end
compile-only

# commands SET NAME : HELP ... end
word commands
    next-token command-names let set names helps in
        set names emit-run
        set names helps emit-help
    end
end
immediate compile-only

# ---------------------------------------------------------------------------
#  The program
# ---------------------------------------------------------------------------

global number

word do-show number @ puti cr end
word do-up 1 number+! end
word do-reset 0 number! end

commands counter
    show  : print the number
    up    : add one
    reset : start again at 0
end

word main
    argc 1 - for i in
        i 1 + arg let name:str in
            name counter.run not if
                "unknown command: " write_buf name puts
                counter.help
                1 ret
            end
        end
    end
    0
end
