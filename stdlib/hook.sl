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
#   hook on-error &log_error        # (the effect in the comment above)
#
# `&WORD` at the end of the line is the handler it has at first.  Without one
# a call before the first `is` ends the program with status 1 and the line
# "error: the hook on-error is called and has no handler (&WORD is on-error)"
# on stderr.
#
# `HANDLER is NAME`, in a word, sets the handler, a word's address.  `&WORD is
# NAME` is checked against NAME's effect when WORD has an effect comment:
# another number of cells is an error (hook-effect), a kind that does not fit a
# warning (hook-kinds).  An address from elsewhere (a local, an `if`) is not.
#
# Each hook has these words too:
#   NAME.handler@ [*] -> [* | handler:ptr]    its handler now
#   NAME.handler! [* | handler:ptr] -> [*]    what `is` compiles to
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

#__hk-side [* | text] -> [* | items]
# The items of one side of an effect, `[*, a:int | b]`, each [name, kind]
# (kind nil: none), one a cell; nil when it has none or a varying number.
word __hk-side
    string-strip let s in
        s "[" string-starts-with? s "]" string-ends-with? and not if nil ret end
        s "..." string-contains? s "||" string-contains? or if nil ret end
        s 1 -1 string-slice "|" "," string-replace "," string-split list-new let parts out in
            parts list-length for i in
                parts i list-get string-strip ":" string-split let p in
                    p 0 list-get string-strip let name in
                        name "" string-equal? name "*" string-equal? or not if
                            p list-length 1 > if p 1 list-get string-strip else nil end let kind in
                                kind nil? if nil else kind ct-kind-info end let info in
                                    info nil? if 0 else info "cells" map-get drop 1 > end if
                                        # (a tuple stands for its cells)
                                        info "parts" map-get drop let ks in
                                            ks list-length for k in out list-new nil list-append ks k list-get list-append list-append drop end
                                        end
                                    else
                                        out list-new name list-append kind list-append list-append drop
                                    end
                                end
                            end
                        end
                    end
                end
            end
            out
        end
    end
end
compile-only

#__hk-effect [* | text] -> [* | sides]
# An effect's inputs and outputs, a list of the two; nil when it is not known.
# An output with an input's name has its kind.
word __hk-effect
    dup nil? if ret end
    "R:" string-split 0 list-get "->" string-split let ps in
        ps list-length 2 == not if nil ret end
        ps 0 list-get __hk-side ps 1 list-get __hk-side let ins outs in
            ins nil? outs nil? or if nil ret end
            outs list-length for i in
                outs i list-get let o in
                    o 1 list-get nil? if
                        ins list-length for k in
                            ins k list-get let x in
                                o 0 list-get x 0 list-get dup nil? if 2drop 0 else over nil? if 2drop 0 else string-equal? end end
                                if outs i list-new x 0 list-get list-append x 1 list-get list-append list-set drop end
                            end
                        end
                    end
                end
            end
            list-new ins list-append outs list-append
        end
    end
end
compile-only

#__hk-form [* | info] -> [* | form]
# What a kind is at heart: "int", "ptr", "float", "own" (one over another), or "any".
word __hk-form
    let k in
        k "form" map-get drop let f in
            f "pointer" string-equal? if "ptr" ret end
            f "distinct" string-equal? f "enum" string-equal? or f "bits" string-equal? or if "own" ret end
            f
        end
    end
end
compile-only

#__hk-fits? [*, given | wanted] -> [* | flag]
# A cell of the kind given fits where the other is asked for (the table of
# docs/reference/kinds.md); a kind that is not known fits.
word __hk-fits?
    let g w in
        g nil? w nil? or if 1 ret end
        g ct-kind-info w ct-kind-info let gi wi in
            gi nil? wi nil? or if 1 ret end
            gi "name" map-get drop wi "name" map-get drop let gn wn in
                gn wn string-equal? if 1 ret end
                gi __hk-form wi __hk-form let gf wf in
                    gf "any" string-equal? wf "any" string-equal? or if 1 ret end
                    gf "own" string-equal? if
                        # (made over the one asked for, through any number of steps)
                        wf "own" string-equal? not wn "ptr" string-equal? not and if 0 ret end
                        gi "base" map-get if wn string-equal? not if gi "base" map-get drop w __hk-fits? ret end 1 ret end
                        drop 0 ret
                    end
                    gf wf string-equal? not if 0 ret end
                    # (of two structs' addresses neither fits the other's)
                    gf "ptr" string-equal? if gn "ptr" string-equal? wn "ptr" string-equal? or ret end
                    1
                end
            end
        end
    end
end
compile-only

#__hk-cells [* | n] -> [* | text]
word __hk-cells dup int>string swap 1 == if " cell" else " cells" end string-append end
compile-only

#__hk-kinds [*, given, wanted, before, after | token] -> [*]
# Warns at the token of each cell given that does not fit the one wanted.
word __hk-kinds
    let given wanted before after tok in
        given list-length for i in
            given i list-get 1 list-get wanted i list-get 1 list-get let g w in
                g w __hk-fits? not if
                    nil before g after w __hk-join
                    let msg in
                        "warning" "hook-kinds" "kinds" nil msg tok token-origin list-new diagnostic-new ct-diagnostic-warning
                    end
                end
            end
        end
    end
end
compile-only

#__hk-check [* | check] -> [*]
# A handler against its hook: [hook, handler (its name), token].
word __hk-check
    dup 0 list-get over 1 list-get rot 2 list-get let hook who tok in
        "hook:" hook string-append ct-store-get drop who ct-definition-kinds let he we in
            he __hk-effect we __hk-effect let h w in
                h nil? w nil? or if ret end
                h 0 list-get h 1 list-get w 0 list-get w 1 list-get let hin hout win wout in
                    nil "the hook " hook ", " he ", cannot call " who ", " we ": it " __hk-join let head in
                        hin list-length win list-length == not if
                            "hook-effect" nil head "takes " win list-length __hk-cells ", not " hin list-length int>string __hk-join tok __hk-fail
                        end
                        hout list-length wout list-length == not if
                            "hook-effect" nil head "leaves " wout list-length __hk-cells ", not " hout list-length int>string __hk-join tok __hk-fail
                        end
                    end
                    hin win nil "the hook " hook " gives " __hk-join nil " where " who " takes " __hk-join tok __hk-kinds
                    wout hout nil who " leaves " __hk-join nil " where the hook " hook " leaves " __hk-join tok __hk-kinds
                end
            end
        end
    end
end
compile-only

#_hook-checked [* | event] -> [*]
# The handlers checked once the program is read (one may be defined after its `is`).
word _hook-checked
    drop
    "hook.checks" list-new ct-store-get-or let cs in
        cs list-length 0 == if ret end
        "hook.checks" list-new ct-store-set
        cs list-length for i in cs i list-get __hk-check end
    end
end
compile-only

#__hk-later [* | check] -> [*]
# __hk-check at the end of the program, or now where there is none (an eval).
word __hk-later
    ct-program-events? not if __hk-check ret end
    let c in
        "hook.on" ct-store-has? not if
            "hook.on" 1 ct-store-set
            "program.checked" "_hook-checked" nil ct-event-subscribe drop
        end
        "hook.checks" dup list-new ct-store-get-or c list-append ct-store-set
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
        "" 0 let text sides in
            begin
                ct-parser-eof? if "hook-invalid" nil "hook " name token-lexeme ": its effect has no end" __hk-join name __hk-fail end
                ct-parser-consume token-lexeme let s in
                    nil text " " s __hk-join text!
                    s "]" string-equal? if sides 1 + sides! end
                end
                sides 2 == if break end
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
            n ".handler@" "[*] -> [* | handler:ptr]" nil "The handler of " n " now." __hk-join __hk-word
            n ".handler!" "[* | handler:ptr] -> [*]" nil "Makes the word at the address the handler of " n "." __hk-join __hk-word
            let default get set in
                n gvars-label 0 -7 string-slice "_hook" string-append let label in
                    # (a word's label is w_ and its name, written as gvars-label does)
                    nil "align 8\n" label ": dq w_" default gvars-label 0 -7 string-slice "\n" __hk-join ct-output-append-data
                    name label token-with-lexeme name get token-with-lexeme name set token-with-lexeme let cell getter setter in
                        `word $(name) $(getter) jmp end
                        :asm $(getter) [*] -> [* | handler:ptr:rax] { mov rax, [rel $(cell)] } ;
                        :asm $(setter) [* | handler:ptr:rax] -> [*] { mov [rel $(cell)], rax } ;`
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
                    name __hk-written dup nil? if drop above end let effect in
                        effect nil? if
                            "hook-invalid" nil "hook " n " needs its effect: a comment `#" n " [*, code:int] -> [*]` above it, or that after the name" __hk-join name __hk-fail
                        end
                        effect __hk-effect nil? if
                            "hook-invalid" nil "hook " n ": this is no effect with a fixed number of cells: " effect __hk-join name __hk-fail
                        end
                        "hook:" n string-append effect ct-store-set
                        at "&" __hk-line dup nil? not if
                            drop ct-parser-consume let first in
                                list-new n list-append first __hk-named token-lexeme list-append first list-append __hk-later
                                first
                            end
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

#__hk-quotation? [* | tokens] -> [* | flag]
# The tokens end with code that leaves a quotation of quot.sl's.
word __hk-quotation?
    dup list-length 1 - 0 let ts i depth in
        "curry compose quot _quot_put" " " string-split ts i list-get token-lexeme list-contains? if 1 ret end
        begin
            i 1 < if 0 ret end
            ts i list-get token-lexeme let s in
                s ")" string-equal? if depth 1 + depth! end
                s "(" string-equal? if depth 1 - depth! end
            end
            depth 1 < if break end
            i 1 - i!
        again
        "q _q-open" " " string-split ts i 1 - list-get token-lexeme list-contains?
    end
end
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
                        pos 2000 - 0 max pos ct-parser-slice __hk-quotation? if
                            "hook-invalid" "a handler is a word's address, &WORD, not a quotation" before __hk-fail
                        end
                        b "&" string-starts-with? b string-length 1 > and if
                            list-new n list-append before __hk-named token-lexeme list-append before list-append __hk-later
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
