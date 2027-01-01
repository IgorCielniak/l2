# Repairing an error of the compiler: words that are made when they are used.
#
#   l2 run examples/icons.sl
#
# A table names many things (here ten signs for the terminal), and a program
# uses three of them.  `icon.heart` is defined nowhere.  When the
# compiler does not know the word, it tells the program's own handler before it
# gives up.  The handler looks in the table, defines the word and asks the
# compiler to try again.  Only the words that are used are in the program, and a
# name that is not in the table is the same error as ever, with a hint.

import stdlib.sl
import lang/short_circuit.sl

# ---- The table ---------------------------------------------------------------

# Compile time: name and text, in turn.
[*] -> [* | list:any]
word icon-table
    `heart "♥" star "★" note "♪" check "✓" cross "✗" sun "☀" snow "❄" left "←" right "→" dot "•"`
    syntax>list
end
compile-only

# Compile time: the text of the icon, in its quotes, or nil.
[* | name:any] -> [* | text:any]
word icon-text
    let name in
        icon-table let table in
            table list-length 2 / for i in
                table i 2 * list-get token-lexeme name string-equal? if
                    table i 2 * 1 + list-get token-lexeme ret
                end
            end
        end
        nil
    end
end
compile-only

# ---- The handler -------------------------------------------------------------

# Compile time: the word an error does not know, or nil for other errors.
[* | diagnostic:ptr] -> [* | word:any]
word unknown-word-of
    diagnostic-message "'" string-split let parts in
        parts list-length 3 == and-if parts 0 list-get "unknown word " string-equal? end if
            parts 1 list-get
        else nil end
    end
end
compile-only

# Runs at every error of the compiler, before it is told.
[* | event:any] -> [*]
word make-icon
    event-payload "diagnostic" map-get drop unknown-word-of
    let name in
        name nil? if ret end
        name "icon." string-starts-with? not if ret end
        name 5 name string-length string-slice icon-text
        let text in
            text nil? if
                "the icons are" icon-table let table in
                    table list-length 2 / for i in " " string-append table i 2 * list-get token-lexeme string-append end
                end
                ct-diagnostic-note
                ret
            end
            # (a word without an effect above it would be told)
            "[*] -> [* | text:str]\ninline word " name string-append " " string-append text string-append " end\n" string-append
            ct-def-register-source drop
            ct-recovery-resume drop
        end
    end
end on-event compiler.error

# ---- A program that uses some of them ----------------------------------------

[*, done:bool | name:str] -> [*]
word task
    let done name:str in
        done if icon.check else icon.cross end write_buf " " write_buf name puts
    end
end

[*] -> [* | int]
word main
    1 "write the handler" task
    1 "use a word nobody wrote" task
    0 "write a word for each icon" task
    "made with " write_buf icon.heart puts
    0
end
