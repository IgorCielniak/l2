import stdlib.sl
import except.sl

# User-defined modifiers (ct-modifier-define): each operation on the
# handle a handler is given, written after a definition's end and before
# a definition.  What handlers read is reported as warnings at the
# modifier.

#cat [*, a | b] -> [* | ab]
word cat string-append end
compile-only

#show-do [* | h] -> [*]
# Warns with what the handle reads.
word show-do
    let h in
        ct-modifier-name ": " cat h ct-def-name cat
        " kind=" cat h ct-def-kind cat
        " place=" cat ct-modifier-place cat
        " prio=" cat h ct-def-priority int>string cat
        " tokens=" cat h ct-def-tokens dup nil? if drop "nil" else syntax>list list-length int>string end cat
        " noinline=" cat h "noinline" ct-def-flag? int>string cat
        " inline=" cat h "inline" ct-def-flag? int>string cat
        " line=" cat h ct-def-place source-origin-start-line int>string cat
        h ct-def-effect
        let i o in
            " effect=" cat i dup nil? if drop "?" else int>string end cat "->" cat
            o dup nil? if drop "?" else int>string end cat
        end
        ct-modifier-warning
    end
end
compile-only

#show-h [* | h] -> [*]
word show-h "show-do" ct-modifier-later end
compile-only

#note-h [* | h] -> [*]
# Reads its argument (a string) and tags the definition with it.
word note-h
    ct-parser-consume token-lexeme
    "note" swap ct-def-tag
end
compile-only

#notes-h [* | h] -> [*]
# Every definition tagged "note", with its value.
word notes-h
    drop
    "note" ct-defs-tagged ""
    with l acc in
        l @ list-length for
            l @ l @ list-length r@ - list-get
            let h in
                acc @ " " cat h ct-def-name cat "=" cat h ct-tags-of "note" map-get drop cat acc swap !
            end
        end
        "notes:" acc @ cat ct-modifier-warning
    end
end
compile-only

#flags-h [* | h] -> [*]
word flags-h
    dup "noinline" 1 ct-def-set-flag
    "preserve" 1 ct-def-set-flag
end
compile-only

#prio-h [* | h] -> [*]
# Reads its argument (a number): the definition's priority.
word prio-h
    ct-parser-consume token-lexeme try-string>int drop
    ct-def-set-priority
end
compile-only

#rename-h [* | h] -> [*]
word rename-h
    ct-parser-consume token-lexeme ct-def-rename
end
compile-only

#effect-h [* | h] -> [*]
word effect-h 1 1 ct-def-set-effect end
compile-only

#twice-h [* | h] -> [*]
# The body, then 2 *.
word twice-h
    dup ct-def-tokens `2 *` syntax-concat ct-def-set-body
end
compile-only

#traced-do [* | h] -> [*]
word traced-do
    dup ct-def-name
    let h n in
        h
        "\"> " n cat "\" puts" cat
        "\"< " n cat "\" puts" cat
        ct-def-wrap
    end
end
compile-only

#traced-h [* | h] -> [*]
word traced-h "traced-do" ct-modifier-later end
compile-only

#getter-do [* | h] -> [*]
# A new definition: NAME.get, the definition's value plus 100.
word getter-do
    ct-def-name
    let n in
        "word " n cat ".get " cat n cat " 100 + end" cat
        ct-definition-register-source drop
    end
end
compile-only

#getter-h [* | h] -> [*]
word getter-h "getter-do" ct-modifier-later end
compile-only

#seen-ev [* | event] -> [*]
word seen-ev
    "name" event-payload-get drop
    "compiled after watch: " swap cat ct-diagnostic-note
end
compile-only

#watch-h [* | h] -> [*]
# Subscribes to the words compiled after it, for as long as the
# definition lives.
word watch-h
    "word.compile.begin" "seen-ev" rot ct-event-subscribe drop
end
compile-only

word defs
    "show" "show-h" "both" nil ct-modifier-define
    "note" "note-h" "both" nil ct-modifier-define
    "notes" "notes-h" "suffix" nil ct-modifier-define
    "pinned" "flags-h" "suffix" nil ct-modifier-define
    "prio" "prio-h" "prefix" nil ct-modifier-define
    "rename-to" "rename-h" "suffix" nil ct-modifier-define
    "effect" "effect-h" "suffix" list-new "word" list-append ct-modifier-define
    "twice" "twice-h" "suffix" list-new "word" list-append ct-modifier-define
    "traced" "traced-h" "both" list-new "word" list-append ct-modifier-define
    "getter" "getter-h" "suffix" nil ct-modifier-define
    "watch" "watch-h" "suffix" nil ct-modifier-define
end
compile-only
compile-time defs

# After the end, and before a definition.
#sq [* | x] -> [* | y]
word sq dup * end show note "square"
show note "cube"
word cube dup dup * * end
:asm one { mov qword [r12 - 8], 1
    sub r12, 8 } ; show

# Flags, the priority, the name, the effect.
word plain 1 + end pinned show
word pick-me 1 end
prio 5 word pick-me 2 end
word old-name 7 end rename-to new-name
word eff 1 + end effect show

# The body replaced, and wrapped: its after code runs at each way out.
word six 3 end twice
word five 2 end twice

#early [* | x] -> [* | x]
word early
    dup 0 < if ret end
    1 +
end traced

#errs [* | x] -> [* | x]
traced word errs ?ret 10 + end

#loops [*] -> [* | n]
word loops
    0 10 for i in
        i 3 == if break end
        1 +
    end
end traced

#raiser [* | x] -> [* | x]
word raiser dup 0 < if throw end end traced

# A definition made from it, and an event subscribed to.
word base 5 end getter
word watched 1 end watch
word after-watch 2 end
word last-one 3 end notes

word main
    3 sq puti cr
    2 cube puti cr
    one puti cr
    pick-me puti cr
    new-name puti cr
    six puti cr
    five puti cr
    -1 early puti cr
    1 early puti cr
    -5 errs puti cr
    5 errs puti cr
    loops puti cr
    try -7 raiser drop catch "caught " puts puti cr end
    3 raiser puti cr
    base.get puti cr
    0
end
