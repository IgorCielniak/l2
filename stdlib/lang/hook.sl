# lang/hook - words whose meaning is set while the program runs (Forth's DEFER)
#
#   import hook.sl
#
#   # Called for each request that fails.
#   [*, code:int | msg:str] -> [*]
#   hook on-error
#
#   [*, code:int | msg:str] -> [*]
#   word log_error eputs drop end
#
#   &log_error is on-error          # from here on on-error calls log_error
#   -2 "no such file" on-error
#
# `hook NAME` defines NAME, a word that calls its handler, the word set last.
# It needs its effect above it.
#
#   hook on-error &log_error
#
# `&WORD` at the end of the line is the handler it has at first.  Without one
# a call before the first `is` ends the program with status 1 and the line
# "error: the hook on-error is called and has no handler (&WORD is on-error)"
# on stderr.
#
# `HANDLER is NAME`, in a word, sets the handler, a word's address.  What is
# known of it is checked against NAME's effect, as the code given to any word
# is (docs/reference/kinds.md): another number of cells is
# warning-stack-effect, a type that does not fit warning-kinds.
#
# Each hook has these words too:
#   NAME.handler@   its handler now, a word's address with NAME's effect
#   NAME.handler!   what `is` compiles to
#   NAME.default    its first handler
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

import ../stdlib.sl
import gvars.sl
import ct_store.sl

# An error at the token.
[*, code:any, message:any | token:any] -> [*]
word __hk-fail
    let code msg tok in
        "error" code "ct_diagnostic" nil msg tok token-origin list-new diagnostic-new ct-diagnostic-raise
    end
end
compile-only

# The strings from the nil on, joined.
[*, nil:any, parts ... | last:any] -> [* | text:any]
word __hk-join
    begin
        swap dup nil? if drop break end
        swap string-append
    again
end
compile-only

# A name as its file has it: the compiler puts FILE: before a private one.
[* | name:a] -> [* | name:a]
word __hk-shown ":" string-split list-last end
compile-only

# An effect with a fixed number of cells.
[* | text:any] -> [* | bool]
word __hk-effect? dup "->" string-contains? swap dup "..." string-contains? swap "||" string-contains? or not and end
compile-only

# The effect as that of code in an effect: `[*, a:int | b:int] -> [*]` is `a:int b:int -> `.
[* | effect:any] -> [* | text:any]
word __hk-code
    "R:" string-split 0 list-get string-strip
    "[*]" "" string-replace "[*, " "" string-replace "[* | " "" string-replace "]" "" string-replace ", " " " string-replace " | " " " string-replace
end
compile-only

# The next token when it is on the token's line and starts with want, else nil.
[*, token:a | want:any] -> [* | token:a]
word __hk-line
    let tok want in
        0 ct-parser-peek let t in
            t nil? if nil ret end
            t token-line tok token-line == t token-lexeme want string-starts-with? and if t else nil end
        end
    end
end
compile-only

# The comment above the token.
[* | token:any] -> [* | doc:any]
word __hk-doc
    token-comment dup nil? if drop "" end "\n" string-split let lines in
        list-new lines list-length for i in
            lines i list-get let line in
                line line "# " string-starts-with? if 2 else 1 end line string-length min line string-length string-slice list-append
            end
        end
        "\n" string-join
    end
end
compile-only

# The effect and the description of the hook's word NAME SUFFIX.
[*, name:a, suffix:any, effect:any | doc:any] -> [* | name:a]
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

# The WORD of a token `&WORD`.
[* | token:a] -> [* | token:a]
word __hk-named
    dup token-lexeme 1 over string-length string-slice token-with-lexeme
end
compile-only

# The hook's words, in place of `hook NAME ...`; first is the token of `&WORD`
# (nil: none).
[*, name:any, effect:any, doc:any | first:any] -> [*]
word __hk-define
    let name effect doc first in
        name token-lexeme let n in
            n "" effect doc __hk-word drop
            n ".default" effect nil "The handler " n " has at first." __hk-join __hk-word
            # (the compiler checks what is given against it)
            nil "[* | handler:ptr(" effect __hk-code ")]" __hk-join let code in
                n ".handler@" "[*] -> " code string-append
                    nil "The handler of " n " now." __hk-join __hk-word
                n ".handler!" code " -> [*]" string-append nil "Makes the word at the address the handler of " n "." __hk-join __hk-word
            end
            let default get set in
                n gvars-label 0 -7 string-slice "_hook" string-append let label in
                    # (a word's label is w_ and its name, written as gvars-label does)
                    nil "align 8\n" label ": dq w_" default gvars-label 0 -7 string-slice "\n" __hk-join ct-output-append-data
                    name label token-with-lexeme name get token-with-lexeme name set token-with-lexeme let cell getter setter in
                        `word $(name) $(getter) jmp end
                        [*] -> [* | handler:ptr:rax] :asm $(getter) { mov rax, [rel $(cell)] } ;
                        [* | handler:ptr:rax] -> [*] :asm $(setter) { mov [rel $(cell)], rax } ;`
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

# hook NAME [&WORD]: see the top.
[*] -> [*]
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
                at token-effect let effect in
                    effect nil? if
                        "hook-invalid" nil "hook " n " needs its effect above it: `[* | code:int] -> [*]`" __hk-join name __hk-fail
                    end
                    effect __hk-effect? not if
                        "hook-invalid" nil "hook " n ": this is no effect with a fixed number of cells: " effect __hk-join name __hk-fail
                    end
                    "hook:" n string-append effect ct-store-set
                    name effect at __hk-doc at "&" __hk-line dup nil? not if drop ct-parser-consume end __hk-define
                end
            end
        end
    end
end
immediate
compile-only

# `HANDLER is NAME`: makes the word at the address the handler of the hook
# (see the top).
[*] -> [*]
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

# `hook` defines the name after it.
[*] -> [*]
word __hk-forms "hook NAME" ct-parser-register-definition-form end
compile-only
compile-time __hk-forms
