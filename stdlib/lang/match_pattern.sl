# lang/match_pattern - patterns of your own for match
#
#   match-pattern re str str regex_matches?
#
#   match
#       ["quit" | "exit"] => leave
#       [starts "GET "] => get
#       [re "[0-9]+" | re "0x[0-9a-f]+"] => number
#       [_] => other
#   end
#
# `match-pattern NAME VALUE ARG... WORD` (on one line): in a clause `[NAME ARG...]` fits when
# WORD, given the value and the arguments, leaves a flag that is not 0.  VALUE and the ARGs are
# types: VALUE is `str` for a match on strings, else that of a cell; an argument is a literal
# or a constant.  Such a pattern can be an alternative beside others and have a guard, and
# with match_name.sl a name after it.
#
# Here already: starts, ends and contains with a text, for strings; above and below with a
# number.
#
# A clause with one is compiled as `[*] when ... =>`, the test written out in the guard, so it
# costs what that guard would; a match without one stays as it is.  A match of compile-time
# code, which tests tokens, has none of this.
import ../stdlib.sl
import ct_store.sl
import short_circuit.sl
import ../str.sl
import match_clauses.sl

# Compile time: a pattern of the name, see above.
[*] -> [*]
word match-pattern
    ct-parser-current token-line list-new let line l in
        begin
            0 ct-parser-peek dup nil? if drop break end
            token-line line != if break end
            l ct-parser-consume token-lexeme list-append drop
        again
        l list-length 3 < if "match-pattern takes a name, the value's type, the arguments' types and a word" ct-parser-error end
        list-new l 1 list-get "str" string-equal? if 2 else 1 end list-append
        l list-length 3 - list-append l l list-length 1 - list-get list-append
        "match.pattern:" l 0 list-get string-append swap ct-store-set
    end
end
immediate
compile-only

# The pattern's alternatives, each a list of tokens.
[* | pat:any] -> [* | alts:any]
word __mp-alts
    list-new list-new let pat alts one in
        pat list-length for i in
            pat i _mc-lexeme "|" string-equal? if alts one list-append drop list-new one!
            else one pat i list-get list-append drop end
        end
        alts one list-append
    end
end
compile-only

# Whether an alternative of the pattern is a named one.
[* | pat:any] -> [* | bool]
word __mp-any?
    __mp-alts let alts in
        alts list-length for i in alts i list-get 0 _mc-lexeme _mc-pattern nil? not if 1 ret end end
        0
    end
end
compile-only

# The value's cells in the match: a string's 2 when a pattern says so.
[* | clauses:any] -> [* | cells:int]
word __mp-cells
    let cs in
        cs list-length for k in
            cs k list-get 0 list-get __mp-alts let alts in
                alts list-length for i in
                    alts i list-get 0 _mc-lexeme let lx in
                        lx _mc-pattern dup nil? if drop else 0 list-get ret end
                        lx "\"" string-starts-with? if 2 ret end
                        "* _" " " string-split lx list-contains? not if 1 ret end
                    end
                end
            end
        end
        1
    end
end
compile-only

# An alternative that is a named pattern has as many arguments as it takes.
[*, alt:any, p:any, cells:int | tok:any] -> [*]
word __mp-check
    let alt p cells tok in
        "" alt list-length 1 - p 1 list-get != if
            drop "the pattern '" tok token-lexeme string-append "' takes " string-append p 1 list-get int>string string-append
            p 1 list-get 1 == if " argument, not " else " arguments, not " end string-append alt list-length 1 - int>string string-append
        elif p 0 list-get cells != if
            drop "the pattern '" tok token-lexeme string-append "' is for " string-append
            cells 1 == if "strings: the match is on numbers" else "numbers: the match is on strings" end string-append
        end
        dup string-length 0 == if drop ret end
        tok dup token-line swap token-column ct-parser-error-at
    end
end
compile-only

# The test of the alternatives added to out: it takes a copy of the value and leaves a flag.
# (The others are one match of their own, first: they cost the least.)
[*, out:any, alts:any, cells:int | tok:any] -> [*]
word __mp-test
    list-new list-new 0 let out alts cells tok plain named open in
        alts list-length for i in
            alts i list-get let alt in
                alt 0 _mc-lexeme _mc-pattern let p in
                    p nil? if
                        plain list-length if plain tok "|" token-with-lexeme list-append drop end
                        plain alt list-extend drop
                    else
                        alt p cells alt 0 list-get __mp-check
                        list-new alt list-append p list-append named swap list-append drop
                    end
                end
            end
        end
        plain list-length if
            out tok cells 2 == if "2dup match [" else "dup match [" end _mc-put
            out plain list-extend drop
            out tok "] => 1 [ _ ] => 0 end if" _mc-put
            out tok cells 2 == if "2drop 1 else" else "drop 1 else" end _mc-put
            1 open+!
        end
        named list-length for i in
            named i list-get 0 list-get named i list-get 1 list-get let alt p in
                i 1 + named list-length < let more in
                    more if out tok cells 2 == if "2dup" else "dup" end _mc-put end
                    out alt 1 alt list-length _mc-copy
                    out alt 0 list-get p 2 list-get _mc-put
                    more if out tok cells 2 == if "if 2drop 1 else" else "if drop 1 else" end _mc-put 1 open+! end
                end
            end
        end
        open for out tok "end" _mc-put end
    end
end
compile-only

# The clause up to its `=>` added to out, its pattern as a guard.
[*, out:any, toks:any, clause:any | cells:int] -> [*]
word __mp-head
    let out toks c cells in
        c 1 list-get c 2 list-get c 3 list-get let open close arrow in
            toks open list-get let tok in
                close 1 + arrow < let guard in
                    # (the "", never reached, says the match is on strings)
                    out tok cells 2 == if "[ * | \"\" ] when" else "[ * ] when" end _mc-put
                    guard if out tok cells 2 == if "2dup" else "dup" end _mc-put end
                    out c 0 list-get __mp-alts cells tok __mp-test
                    guard if
                        out tok "if" _mc-put
                        out toks close 2 + arrow _mc-copy
                        out tok cells 2 == if "else 2drop 0 end" else "else drop 0 end" end _mc-put
                    end
                    out toks arrow arrow 1 + _mc-copy
                end
            end
        end
    end
end
compile-only

# Whether a pattern of the tokens has a named one's name after its `[` or a `|`.
[* | toks:any] -> [* | bool]
word __mp-ahead?
    let toks in
        toks list-length for i in
            toks i list-get token-lexeme dup "[" string-equal? swap "|" string-equal? or and-if toks i 1 + _mc-lexeme _mc-pattern nil? not end if 1 ret end
        end
        0
    end
end
compile-only

# At `match` (consumed): one with a named pattern is written anew.
[* | tok:any] -> [* | handled:any]
word _mp-at-match
    0 ct-parser-peek dup nil? if 2drop 0 ret end
    token-lexeme "[" string-equal? not if drop 0 ret end
    ct-parser-checkpoint let tok back in
        ct-parser-collect-block let toks found in
            back ct-parser-restore drop
            found and-if toks __mp-ahead? end not if 0 ret end
            toks _mc-clauses let cs in
                0 let any in
                    cs list-length for k in cs k list-get 0 list-get __mp-any? any or any! end
                    any and-if _mc-ct? not end
                end
                back ct-parser-restore drop
                not if 0 ret end
                toks list-length 1 + for ct-parser-consume drop end
                cs __mp-cells list-new let cells out in
                    out tok list-append drop
                    cs list-length for k in
                        cs k list-get let c in
                            c 0 list-get __mp-any? if
                                out toks c cells __mp-head
                                out toks c 3 list-get 1 + toks cs k _mc-stop _mc-copy
                            else
                                out toks c 1 list-get toks cs k _mc-stop _mc-copy
                            end
                        end
                    end
                    out tok "end" _mc-put
                    out "the patterns of" "match" tok ct-parser-inject-as
                end
            end
        end
    end
    1
end
compile-only

# (after match_name.sl's hook, before enum.sl's)
[*] -> [*]
word __mp-hook-on
    "match-pattern" ct-lang-create if
        # (a token, not a text: it has the prefix of an `import ... as P`)
        "match-pattern" `_mp-at-match` 0 syntax-get token-lexeme ct-lang-add-token-hook
        let h in
            h list-new "match" list-append ct-lang-set-token-hook-words drop
            h 50 ct-lang-set-token-hook-priority drop
        end
        "match-pattern" ct-lang-activate drop
    end
end
compile-only
compile-time __mp-hook-on

# `match-pattern` defines the name after it.
[*] -> [*]
word __mp-forms "match-pattern NAME" ct-parser-register-definition-form end
compile-only
compile-time __mp-forms

match-pattern starts str str starts_with?
match-pattern ends str str ends_with?
match-pattern contains str str contains?
match-pattern above int int >
match-pattern below int int <
