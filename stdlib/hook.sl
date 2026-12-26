# hook - words whose meaning is set while the program runs (Forth's DEFER)
#
#   import hook.sl
#
#   #on-error [*, code:int, msg:ptr | len:int] -> [*]
#   # Called for each request that fails.
#   hook on-error
#
#   #log_error [*, code:int, msg:ptr | len:int] -> [*]
#   word log_error eputs drop end
#
#   &log_error is on-error          # from here on on-error calls log_error
#   -2 "no such file" on-error
#
# `hook NAME` defines NAME, a word that calls its handler, the word set last.
# It needs its effect: the comment above it, or written after the name:
#
#   hook on-error [*, code:int, msg:ptr | len:int] -> [*]
#   hook on-error [*, code:int, msg:ptr | len:int] -> [*] &log_error
#
# or above it, `[code:int msg:str -> ]`.
#   hook on-error &log_error        # (the effect in the comment above)
#
# `&WORD` at the end of the line is the handler it has at first.  Without one
# a call before the first `is` ends the program with status 1 and the line
# "error: the hook on-error is called and has no handler (&WORD is on-error)"
# on stderr.
#
# `HANDLER is NAME`, in a word, sets the handler, a word's address.  What is
# known of it is checked against NAME's effect, as the code given to any word
# is (docs/reference/kinds.md): another number of cells is
# warning-stack-effect, a kind that does not fit warning-kinds.
#
# Each hook has these words too:
#   NAME.handler@ [*] -> [* | handler:WordAddr]    its handler now
#   NAME.handler! [* | handler:WordAddr] -> [*]    what `is` compiles to
#   NAME.default  (NAME's effect)             its first handler
# so another handler for a while, and none any more, are
#
#   on-error.handler@ let old in &quiet is on-error  work  old is on-error end
#   &on-error.default is on-error
#
# A call costs one load and a jump through the register.
#
# The handler is one cell for the whole program: every thread calls the same,
# and one that sets it sets it for all (a load or a store of the cell is
# whole, so a call finds the old handler or the new one).

import stdlib.sl
import gvars.sl
import ct_store.sl

#__hk-fail [*, code, message | token] -> [*]
# An error at the token.
word __hk-fail
    let code msg tok in
        "error" code "ct_diagnostic" nil msg tok token-origin list-new diagnostic-new ct-diagnostic-raise
    end
end
compile-only

#__hk-join [*, nil, parts ... | last] -> [* | text]
# The strings from the nil on, joined.
word __hk-join
    begin
        swap dup nil? if drop break end
        swap string-append
    again
end
compile-only

#__hk-shown [* | name] -> [* | name]
# A name as its file has it: the compiler puts FILE: before a private one.
word __hk-shown ":" string-split list-last end
compile-only

#__hk-side? [* | text] -> [* | flag]
# One side of an effect, `[*, a:int | b]`, with a fixed number of cells.
word __hk-side?
    string-strip let s in
        # (one written above a word is a pair of brackets around both sides)
        s "[" string-starts-with? s "]" string-ends-with? or
        s "..." string-contains? s "||" string-contains? or not and
    end
end
compile-only

#__hk-effect? [* | text] -> [* | flag]
# An effect with a fixed number of cells.
word __hk-effect?
    "R:" string-split 0 list-get "->" string-split let ps in
        ps list-length 2 == if ps 0 list-get __hk-side? ps 1 list-get __hk-side? and else 0 end
    end
end
compile-only

#__hk-line [*, token | want] -> [* | token]
# The next token when it is on the token's line and starts with want, else nil.
word __hk-line
    let tok want in
        0 ct-parser-peek let t in
            t nil? if nil ret end
            t token-line tok token-line == t token-lexeme want string-starts-with? and if t else nil end
        end
    end
end
compile-only

#__hk-written [* | name] -> [* | text]
# The effect after the name on its line (nil: there is none).
word __hk-written
    let name in
        name "[" __hk-line nil? if nil ret end
        "" let text in
            begin
                ct-parser-eof? if "hook-invalid" nil "hook " name token-lexeme ": its effect has no end" __hk-join name __hk-fail end
                ct-parser-consume token-lexeme let s in
                    nil text " " s __hk-join text!
                    # (`[A] -> [B]` or `[A -> B]`: the ] after the arrow is the last)
                    s "]" string-equal? if text "->" string-contains? else 0 end
                end
                if break end
            again
            text " ," "," string-replace "[ " "[" string-replace " ]" "]" string-replace string-strip
        end
    end
end
compile-only

#__hk-about? [*, line | name] -> [* | flag]
# The line of a comment is `#NAME [...`, NAME as its file has it: without the
# prefix the compiler puts before it (ALIAS. or FILE:).
word __hk-about?
    let line name in
        line "#" string-starts-with? line " [" string-contains? and not if 0 ret end
        line 1 line string-length string-slice " " string-split 0 list-get let s in
            name s string-equal? name "." s string-append string-ends-with? or name ":" s string-append string-ends-with? or
            line nil "#" s " [" __hk-join string-starts-with? and
        end
    end
end
compile-only

#__hk-comment [*, token | name] -> [*, effect | doc]
# The effect the comment above the token gives the name (nil: none), and the
# comment's other lines.
word __hk-comment
    let tok name in
        nil list-new let effect doc in
            tok token-comment dup nil? if drop "" end "\n" string-split let lines in
                lines list-length for i in
                    lines i list-get let line in
                        effect nil? if line name __hk-about? else 0 end if
                            line dup " " string-split 0 list-get string-length line string-length string-slice string-strip effect!
                        else
                            doc line "# " string-starts-with? if 2 else 1 end line string-length min line swap line string-length string-slice list-append drop
                        end
                    end
                end
            end
            effect doc "\n" string-join
        end
    end
end
compile-only

#__hk-word [*, name, suffix, effect | doc] -> [* | name]
# The effect and the description of the hook's word NAME SUFFIX.
word __hk-word
    let name suffix effect doc in
        name suffix string-append let w in
            w effect ct-definition-set-kinds drop
            w doc ct-definition-set-doc
            w
        end
    end
end
compile-only

#__hk-named [* | token] -> [* | token]
# The WORD of a token `&WORD`.
word __hk-named
    dup token-lexeme 1 over string-length string-slice token-with-lexeme
end
compile-only

#__hk-define [*, name, effect, doc | first] -> [*]
# The hook's words, in place of `hook NAME ...`; first is the token of `&WORD`
# (nil: none).
word __hk-define
    let name effect doc first in
        name token-lexeme let n in
            n "" effect doc __hk-word drop
            n ".default" effect nil "The handler " n " has at first." __hk-join __hk-word
            effect "[*" string-starts-with? not effect "]" string-ends-with? and
            # (written as `[int -> int]`; the compiler checks what is given against
            # it, or against the effect in the comment)
            if nil "handler:ptr(" effect 1 effect string-length 1 - string-slice ")" __hk-join else nil end let code in
                n ".handler@" code nil? if "[*] -> [* | handler:WordAddr]" else "[ -> " code string-append "]" string-append end
                    nil "The handler of " n " now." __hk-join __hk-word
                n ".handler!" code nil? if "[* | handler:WordAddr] -> [*]" else "[" code string-append " -> ]" string-append end
                    nil "Makes the word at the address the handler of " n
                    code nil? if ":\nhandler " effect "." else "." end __hk-join __hk-word
            end
            let default get set in
                n gvars-label 0 -7 string-slice "_hook" string-append let label in
                    # (a word's label is w_ and its name, written as gvars-label does)
                    nil "align 8\n" label ": dq w_" default gvars-label 0 -7 string-slice "\n" __hk-join ct-output-append-data
                    name label token-with-lexeme name get token-with-lexeme name set token-with-lexeme let cell getter setter in
                        `word $(name) $(getter) jmp end
                        :asm $(getter) [*] -> [* | handler:WordAddr:rax] { mov rax, [rel $(cell)] } ;
                        :asm $(setter) [* | handler:WordAddr:rax] -> [*] { mov [rel $(cell)], rax } ;`
                    end
                end
                name default token-with-lexeme name "&" default string-append token-with-lexeme let its_default its_addr in
                    first nil? if
                        nil "\"error: the hook " n __hk-shown " is called and has no handler (&WORD is " n __hk-shown ")\"" __hk-join let text in
                            `preserve word $(its_default) $(name text token-with-lexeme) eputs 1 exit end`
                        end
                    else
                        `preserve word $(its_default) $(first __hk-named) end`
                    end
                    syntax-concat
                    # (the cell compile-time code reads begins without the address)
                    name "__hook" gensym token-with-lexeme name set token-with-lexeme let first_set setter in
                        `word $(first_set) $(its_addr) $(setter) end compile-time $(first_set)`
                    end
                    syntax-concat emit
                end
            end
        end
    end
end
compile-only

#hook [*] -> [*]
# hook NAME [EFFECT] [&WORD]: see the top.
word hook
    ct-parser-current let at in
        ct-parser-definition nil? not if
            "hook-invalid" nil "hook stands at the top level, not in the definition of '" ct-parser-definition "'" __hk-join at __hk-fail
        end
        at "" __hk-line nil? if "hook-invalid" "hook needs a name after it" at __hk-fail end
        ct-parser-consume let name in
            name token-lexeme let n in
                "hook:" n string-append ct-store-has? ct-program-events? and if
                    # (the REPL may define one again)
                    "hook-invalid" nil "there is a hook " n " already" __hk-join name __hk-fail
                end
                at n __hk-comment let above doc in
                    at token-effect dup nil? if drop else above! end
                    name __hk-written dup nil? if drop above end let effect in
                        effect nil? if
                            "hook-invalid" nil "hook " n " needs its effect: a comment `#" n " [*, code:int] -> [*]` above it, or that after the name" __hk-join name __hk-fail
                        end
                        effect __hk-effect? not if
                            "hook-invalid" nil "hook " n ": this is no effect with a fixed number of cells: " effect __hk-join name __hk-fail
                        end
                        "hook:" n string-append effect ct-store-set
                        at "&" __hk-line dup nil? not if
                            drop ct-parser-consume
                        end
                        name swap effect swap doc swap __hk-define
                    end
                end
            end
        end
    end
end
immediate
compile-only

#is [*] -> [*]
# `HANDLER is NAME`: makes the word at the address the handler of the hook
# (see the top).
word is
    ct-parser-current let at in
        ct-parser-eof? if "hook-invalid" "`is` needs the name of a hook after it" at __hk-fail end
        ct-parser-get-pos 1 - let pos in pos 1 - 0 max pos ct-parser-slice list-last let before in
            ct-parser-consume let name in
                name token-lexeme let n in
                    "hook:" n string-append ct-store-has? not if
                        "hook-invalid" nil "there is no hook " n " (`hook " n " ...` defines one)" __hk-join name __hk-fail
                    end
                    before token-lexeme let b in
                        b "0" string-equal? if
                            "hook-invalid" nil "0 is no handler: `&" n ".default is " n "` gives the hook its first one" __hk-join before __hk-fail
                        end
                    end
                    list-new name n ".handler!" string-append token-with-lexeme list-append ct-parser-inject
                end
            end end
        end
    end
end
immediate
compile-only

#__hk-forms [*] -> [*]
# `hook` defines the name after it.
word __hk-forms "hook NAME" ct-parser-register-definition-form end
compile-only
compile-time __hk-forms
