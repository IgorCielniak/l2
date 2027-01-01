# Words of l2s that a program may replace, in an l2s built with -D L2S_FULL_EVAL:
#
#   word ir_inline_limit ... end replaceable
#
# and in the program  "ir_inline_limit" "my-limit" l2s-replace.  Each is an interface: its name,
# what it takes and what it leaves stay as they are (docs/reference/compile_time_api.md has the
# list).  Any other word of l2s may change at any time.
#
# The word is renamed NAME-own, and NAME runs the program's word when there is one; while that
# runs NAME is l2s's own again, so it can call it.  In the l2s built without the define the mark
# does nothing.

ifdef L2S_FULL_EVAL

# "WORD " for each of n, n ... 1 or 1 ... n.
[*, before:any, after:any, n:any | down:any] -> [* | text:any]
word __rp-each
    let before after n down in
        "" n for i in before string-append down if n i - else i 1 + end int>string string-append after string-append end
    end
end
compile-only

# n cells in an effect: [*], [* | X1:any], [*, X1:any | X2:any].
[*, name:any | n:any] -> [* | text:any]
word __rp-side
    let name n in
        "[*" n for i in
            i 1 + n == if " | " else ", " end string-append name string-append i 1 + int>string string-append ":any" string-append
        end
        "]" string-append
    end
end
compile-only

[* | h:any] -> [*]
word _rp-mark
    dup ct-def-name over ct-def-effect let h name in_ out_ in
        h name "-own" string-append ct-def-rename
        "global " name string-append "-other\n[* | e:Entry] -> [*]\nword " string-append name string-append "-replace-by " string-append
        name string-append "-other! end\n" string-append
        "a" in_ __rp-side string-append " -> " string-append "r" out_ __rp-side string-append "\n" string-append
        "word " string-append name string-append "\n    " string-append name string-append "-other @ dup 0 == if drop " string-append
        name string-append "-own ret end\n    0 " string-append name string-append "-other!\n    ct-sp @ let " string-append
        "a" " " in_ 0 __rp-each string-append "e depth in\n        " string-append
        "0 a" " cpush " in_ 0 __rp-each string-append "e ct-call\n        e " string-append name string-append "-other!\n        e depth " string-append
        out_ int>string string-append " rpl-check\n        " string-append
        "" "cpop-int " out_ 0 __rp-each
        out_ 0 > if drop "" out_ for drop_ in "cpop-int " string-append end "let " string-append "r" " " out_ 1 __rp-each string-append "in " string-append "r" " " out_ 0 __rp-each string-append "end" string-append end
        string-append "\n    end\nend\n" string-append
        "(replaceable)" ct-tokenizer-run ct-parser-inject
    end
end
compile-only

[*] -> [*]
word __rp-define "replaceable" "_rp-mark" "suffix" list-new "word" list-append ct-modifier-define end
compile-only
compile-time __rp-define

# The program's word left as many values as l2s's.
[*, entry:Entry, depth:int | outs:int] -> [*]
word rpl-check
    let e:Entry depth outs in
        ct-sp @ depth outs Value.size * + == if ret end
        ct-tb-n @ let s in
            "[ct-argument-invalid] '" tb-append e.name@ e.name_len@ tb-append "' stands for a word of l2s's that leaves " tb-append outs tb-dec
            outs 1 == if " value" else " values" end tb-append ", and leaves " tb-append ct-sp @ depth - Value.size / tb-dec
            s tb-take str-text fail-tok
        end
    end
end

# l2s-replace [*, name:str | word:str] -> [*]: l2s's word of that name is the program's from now
# on; an empty name for the word: l2s's own again.
[*] -> [*]
word fe-replace
    "l2s-replace" cpop-string-for str-text "l2s-replace" cpop-string-for str-text let w wn a n in
        ct-tb-n @ let s in a n tb-append "-replace-by" tb-append s tb-take str-text fe-find end let code in
            code 0 == if
                ct-tb-n @ let s in
                    "[ct-argument-invalid] '" tb-append a n tb-append "' is no word of l2s's that can be replaced; those are" tb-append
                    fe-table let t:OwnWords in
                        t.count@ for i in
                            t.items.addr i OwnWord.[] let r:OwnWord in
                                r.name@ r.name_len@ "-replace-by" ends_with? if " " tb-append r.name@ r.name_len@ 11 - tb-append end
                            end
                        end
                    end
                    s tb-take str-text fail-tok
                end
            end
            wn 0 == if 0 else w wn find-name dup if "l2s-replace" 2 pick md-word-check else drop w wn rpl-no-word end end
            code call
        end
    end
end

[*, addr:ptr | n:int] -> [* | e:any]
word rpl-no-word
    let a n in
        ct-tb-n @ let s in "[ct-argument-invalid] l2s-replace: no word '" tb-append a n tb-append "'" tb-append s tb-take str-text fail-tok end
        0
    end
end

elsedef

[* | h:any] -> [*]
word _rp-mark drop end
compile-only
[*] -> [*]
word __rp-define "replaceable" "_rp-mark" "suffix" list-new "word" list-append ct-modifier-define end
compile-only
compile-time __rp-define

endif
