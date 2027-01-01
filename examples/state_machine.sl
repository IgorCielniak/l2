# state_machine - a compile-time DSL: state machines compiled to tables
#
#   l2 run examples/state_machine.sl
#
# `machine NAME ... end` describes a finite state machine over bytes:
#
#   machine number
#       class digit "0-9"             # a set of bytes: characters, a-z ranges
#       class sign "+-"
#       state start  sign -> signed  digit -> int
#       state signed digit -> int
#       state int    digit -> int  accept "integer"
#   end
#
# The first state is the initial one; `accept "LABEL"` marks a state in
# which the input may end.  The compiler runs the word `machine` while it
# parses the file (it is `immediate`): it reads the description token by
# token, works out the transition table (a byte per state and input byte,
# 255 for "no transition") and writes it into the program's data section.
# What it leaves in the program is only that table and these words:
#
#   NAME            [* | text:str] -> [* | label:str]               "" when it is rejected
#   NAME.run        [* | text:str] -> [* | state:int]               the last state, -1 when stuck
#   NAME.step       [*, state:int | byte:int] -> [* | state:int]    one transition
#   NAME.label      [* | state:int] -> [* | label:str]              "" when it may not end there
#   NAME.state-name [* | state:int] -> [* | name:str]
#   NAME.table      [*] -> [* | table:ptr]
#
# The table is computed while compiling, so running a machine costs one
# load per input byte.  Mistakes in a description (an unknown class or
# state) stop the compile with an error at the place they are made.
#
# docs/projects/state_machine.md builds the same two machines without it, with
# enums, `match` and a table made when the program starts.

import stdlib.sl
import lang/ct_store.sl
import fmt.sl
import lang/short_circuit.sl

# ── The DSL: words the compiler runs ──────────────────────────
# Compile-time code works on values: strings, lists and maps are one value
# each here, and an effect counts values.

# The code points of a string, as a list of integers.
[* | text:any] -> [* | list:any]
word fsm-codepoints
    "" source-cursor-new list-new swap
    begin
        dup source-cursor-eof? if drop break end
        source-cursor-read rot swap list-append swap
    again
end
compile-only

# The bytes of a class: a string literal's lexeme (with its quotes), each
# character a member, and `a-z` a range; as a map byte -> 1.
[* | lexeme:any] -> [* | map:any]
word fsm-class
    fsm-codepoints 1 -1 list-slice              # without the quotes
    map-new 0
    let cps set i in
        while i cps list-length < do
            cps i list-get                       # the first byte
            i 2 + cps list-length < and-if
                cps i 1 + list-get 45 ==         # c-d: a range
            end
            if
                cps i 2 + list-get               # first last
                over - 1 + for
                    set over 1 map-set drop 1 +
                end drop
                3 i+!
            else
                set swap 1 map-set drop
                1 i+!
            end
        end
        set
    end
end
compile-only

# The next token's text; the end of the file is an error.
[*] -> [* | lexeme:any]
word fsm-next
    ct-parser-eof? if "machine: missing `end`" ct-parser-error end
    ct-parser-consume token-lexeme
end
compile-only

# The state being described: the last one in the list.
[* | states:any] -> [* | state:any]
word fsm-state
    dup list-empty? if "machine: a transition before the first `state`" ct-parser-error end
    list-last
end
compile-only

# Stops the compile with the message, at the token.
[*, message:any | token:any] -> [*]
word fsm-error-at
    dup token-line swap token-column ct-parser-error-at
end
compile-only

# Reads the description up to `end` and stores the states as "fsm.states":
# a list of maps (name, its token, accept, and transitions, each a list
# [byte set, target token]).  The classes (name -> byte set) are needed
# only while reading.
[*] -> [*]
word fsm-read
    map-new list-new
    let classes states in
        begin
            ct-parser-eof? if "machine: missing `end`" ct-parser-error end
            ct-parser-consume
            dup token-lexeme "end" string-equal? if drop break end
            dup token-lexeme "class" string-equal? if      # class NAME "BYTES"
                drop
                classes fsm-next fsm-next fsm-class map-set drop
                continue
            end
            dup token-lexeme "state" string-equal? if      # state NAME
                drop
                ct-parser-consume
                map-new "name" 2 pick token-lexeme map-set
                "token" rot map-set
                "accept" nil map-set
                "transitions" list-new map-set
                states swap list-append drop
                continue
            end
            dup token-lexeme "accept" string-equal? if     # accept "LABEL"
                drop
                states fsm-state "accept" ct-parser-consume map-set drop
                continue
            end
            # CLASS -> TARGET
            classes over token-lexeme map-get
            not if drop "machine: unknown class" swap fsm-error-at end
            fsm-next "->" string-equal? not if
                "machine: expected `->` after the class" ct-parser-error
            end
            list-new swap list-append ct-parser-consume list-append
            states fsm-state "transitions" map-get drop swap list-append drop
            drop
        again
        "fsm.states" states ct-store-set
    end
end
compile-only

# The number of the state the token names: its place in the list.
[*, states:any | name_token:any] -> [* | index:int]
word fsm-index
    let states tok in
        -1
        states list-length for i in
            states i list-get "name" map-get drop
            tok token-lexeme string-equal? if drop i break end
        end
        dup 0 < if "machine: unknown state" tok fsm-error-at end
    end
end
compile-only

# The state's 256 table entries, as the operands of a `db` line: for each
# byte, the first transition whose class holds it, else 255.
[*, states:any | state:any] -> [* | text:any]
word fsm-row
    "transitions" map-get drop
    let states trans in
        list-new                                 # the targets' numbers
        trans list-length for i in
            states trans i list-get 1 list-get fsm-index list-append
        end
        let targets in
            list-new
            256 for i in
                i 255                            # text byte target
                trans list-length for i in
                    trans i list-get 0 list-get 2 pick map-has? if
                        drop targets i list-get break
                    end
                end
                nip int>string list-append
            end
            "," string-join
        end
    end
end
compile-only

[*] -> [* | name:any]
word fsm-name "fsm.name" ct-store-get drop end
compile-only

# The table in the data section, a `db` line of 256 bytes per state one
# after the other, and NAME.table, an :asm word that pushes its address.
[*] -> [*]
word fsm-emit-table
    "fsm_" fsm-name string-append "_table" string-append
    "fsm.states" ct-store-get drop
    let lbl states in
        list-new
        states list-length for i in
            states dup i list-get fsm-row list-append
        end
        "," string-join
        lbl ": db " string-append swap string-append ct-output-append-data
        ":asm " fsm-name string-append ".table {\n" string-append
        "    lea rax, [rel " string-append lbl string-append "]\n" string-append
        "    sub r12, 8\n    mov [r12], rax\n} ;\n" string-append
        ct-def-register-source drop
        fsm-name ".table" string-append 0 1 ct-def-set-effect
    end
end
compile-only

# NAME.step, NAME.label, NAME.state-name, NAME.run and NAME.
[*] -> [*]
word fsm-emit-words
    "fsm.states" ct-store-get drop
    let states in
        `[*, state:int | byte:int] -> [* | state:int]
        word $(fsm-name).step
            swap 256 * + $(fsm-name).table + u8@
            dup 255 == if drop -1 end
        end` emit

        `[* | state:int] -> [* | label:str]
        word $(fsm-name).label match` emit
        states list-length for i in
            states i list-get "accept" map-get drop
            dup nil? if drop else `[ $(i) ] => $( )` emit end
        end
        `[_] => "" end end` emit

        `[* | state:int] -> [* | name:str]
        word $(fsm-name).state-name match` emit
        states list-length for i in
            # the name as a string literal: a token with the quotes
            states i list-get "token" map-get drop
            dup token-lexeme "\"" swap string-append "\"" string-append
            token-with-lexeme
            `[ $(i) ] => $( )` emit
        end
        `[_] => "stuck" end end` emit

        `[* | text:str] -> [* | state:int]
        word $(fsm-name).run $(fsm-name).table fsm-run end
        [* | text:str] -> [* | label:str]
        word $(fsm-name) $(fsm-name).run $(fsm-name).label end` emit
        states list-length `const $(fsm-name).states $( )` emit
    end
end
compile-only

# machine NAME ... end: see the top of the file.
[*] -> [*]
word machine
    "fsm.name" fsm-next ct-store-set
    fsm-read
    fsm-emit-table
    fsm-emit-words
end
immediate compile-only

# ── The runtime part ──────────────────────────────────────────

# Runs a machine's table over the text from state 0: the last state, or -1 when
# a byte had no transition.
[*, s:str | table:ptr] -> [* | state:int]
word fsm-run
    0 let s:str table state in
        s.len for i in
            table state 256 * + s.ptr i + u8@ + u8@ state!
            state 255 == if -1 ret end
        end
        state
    end
end

# ── Two machines ──────────────────────────────────────────────

# Numbers as many languages write them: 42, -7, 3.25, .5, 6.02e23, 1e-9
machine number
    class digit "0-9"
    class sign "+-"
    class dot "."
    class exp "eE"
    state start    sign -> signed   digit -> int   dot -> point
    state signed   digit -> int     dot -> point
    state int      digit -> int     dot -> frac    exp -> exp-start   accept "integer"
    state point    digit -> frac
    state frac     digit -> frac    exp -> exp-start                  accept "decimal"
    state exp-start  sign -> exp-sign   digit -> exp
    state exp-sign   digit -> exp
    state exp      digit -> exp                                       accept "scientific"
end

# A time of day on a 24-hour clock: 0:00 to 23:59, the hour with one or two
# digits
machine clock
    class 0-1 "01"
    class 2 "2"
    class 0-3 "0-3"
    class 0-5 "0-5"
    class 0-9 "0-9"
    class colon ":"
    state start   0-1 -> h01   2 -> h2   0-9 -> h1
    state h01     0-9 -> h1   colon -> m
    state h2      0-3 -> h1   colon -> m
    state h1      colon -> m
    state m       0-5 -> m1
    state m1      0-9 -> m2
    state m2      accept "time"
end

# ── Using them ────────────────────────────────────────────────

# The input and what it is: a number or a time, or neither.
[* | s:str] -> [*]
word classify
    let s:str in
        s "%-9s" printf
        s number s clock let kind:str time:str in
            kind.len if "number: " write_buf kind puts
            elif time.len if "clock: " write_buf time puts
            else "rejected" puts
            end
        end
    end
end

# The states the number machine goes through on the input.
[* | s:str] -> [*]
word trace
    0 let s:str state in
        s write_buf ": " write_buf state number.state-name write_buf
        s.len for i in
            state s.ptr i + u8@ number.step state!
            " -> " write_buf state number.state-name write_buf
            state 0 < if break end
        end
        cr
    end
end

word main
    "42" classify "-7" classify "3.25" classify ".5" classify
    "6.02e23" classify "1e-9" classify "1e" classify "+." classify
    "0:00" classify "7:45" classify "23:59" classify "24:00" classify "12:60" classify
    cr
    "-1.5e3" trace
    "12x" trace
    number.states clock.states
    over 256 * over 256 *
    "tables: number %d states, clock %d states (%d and %d bytes)\n" printf
    0
end
