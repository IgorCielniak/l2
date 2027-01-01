# Tokens of your own: times of day and lengths of time, with a language pack.
#
#   l2 run examples/timetable.sl
#
# `9:30` and `45min` are no words and no numbers of L2.  A word can not add
# them, since there is one for every time.  A token hook can: the compiler
# shows it each token of the program first, and the hook gives other tokens in
# its place.  The hook, a macro and a rewrite rule are put in one pack here, so
# that they come and go together.  The times are plain numbers when the program
# is built: nothing of this is left at run time.

import stdlib.sl
import lang/short_circuit.sl
import fmt.sl

# ---- 1. The hook -------------------------------------------------------------

# Compile time: the number in the text (`05` too), or nil.
[* | text:any] -> [* | n:any]
word number-of
    dup string-length 2 == and-if dup "0" string-starts-with? end if 1 2 string-slice end
    try-string>int not if drop nil end
end
compile-only

# Compile time: the minutes a token means (`9:30`, `45min`, `2h`), or nil.
[* | text:any] -> [* | minutes:any]
word minutes-of
    let text in
        text ":" string-split let parts in
            parts list-length 2 == if
                parts 0 list-get number-of parts 1 list-get number-of
                let h m in
                    h nil? m nil? or if nil ret end
                    h 23 > m 59 > or if
                        "'" text string-append "' is no time of day" string-append ct-parser-error
                    end
                    h 60 * m + ret
                end
            end
        end
        text "min" string-ends-with? if text 0 -3 string-slice number-of ret end
        text "h" string-ends-with? if text 0 -1 string-slice number-of dup nil? not if 60 * end ret end
        nil
    end
end
compile-only

# The hook: 1 when it took the token, 0 to leave it to the others.
[* | token:any] -> [* | took:bool]
word time-token
    let token in
        token token-lexeme minutes-of
        dup nil? if drop 0 ret end
        # (the number in the token's place, as if it had been written there)
        int>string token swap token-with-lexeme list-new swap list-append ct-parser-inject
        1
    end
end
compile-only

# ---- 2. A macro and a rule for the pack --------------------------------------

# Whether it is a time before noon.
macro morning? () `12:00 <` emit ;

[*] -> [*]
word make-times
    "times" ct-lang-create drop
    "times" "time-token" ct-lang-add-token-hook drop
    "times" "morning?" ct-lang-register-macro drop
    # `A until B`: the minutes from A to B
    "times"
    list-new "$a:int" list-append "until" list-append "$b" list-append
    list-new "$b" list-append "$a" list-append "-" list-append
    "grammar" "until" ct-lang-add-rewrite drop
end
compile-only
compile-time make-times

# On and off, where the program says so.
word times-on "times" ct-lang-activate drop end immediate compile-only
word times-off "times" ct-lang-deactivate drop end immediate compile-only

# ---- 3. A program that uses it -----------------------------------------------

times-on

# The time of day, as 09:30.
[* | minutes:int] -> [*]
word put_time
    let t in t 60 / t 60 % "%02d:%02d" printf end
end

[*, start:int, length:int | name:str] -> [*]
word lesson
    let start length name:str in
        start put_time " - " write_buf start length + put_time "  " write_buf name write_buf
        start morning? if " (morning)" write_buf end
        cr
    end
end

[*] -> [*]
word day
    9:30 45min "Latin" lesson
    10:20 1h "Geometry" lesson
    13:05 90min "Drawing" lesson
    "a day of " write_buf 9:30 until 14:35 puti " minutes" puts
end

times-off

# The pack is off: `2h` is a name like any other again.
[*] -> [*]
word 2h "two h, a word of the program" puts end

[*] -> [* | int]
word main
    day
    2h
    0
end
