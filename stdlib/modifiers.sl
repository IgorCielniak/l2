# Modifiers of your own, made with ct-modifier-define (see the reference's
# "User-defined modifiers"), and the words that make the common kinds.
#
#   import modifiers.sl
#   word sq dup * end hot                 # inline at every call
#   word fetch ... end traced             # "> fetch" and "< fetch" on stderr
#   word step ... end timed               # "step: N ns" on stderr each call
#   word add + end leaf                   # an error if it calls a word
#   word pure-ish ... end nosys           # an error if it can reach a syscall
#   word w ... end tag owner "net"        # w's tags: owner -> "net"
#
# Making more (at compile time):
#   "fast" "inline preserve" flags-modifier
#   "logged" "\"enter {name}\" eputs" "\"leave {name}\" eputs" wrap-modifier
#   "small" "small-check" check-modifier   # small-check: [* | handle] -> [*]
#
# Each is written before a definition or after its end (or ;).  A wrap's
# texts may name the word with {name}.

import stdlib.sl
import str.sl
import time.sl
import ct_store.sl
import short_circuit.sl

#_md-value [* | token] -> [* | value]
# A modifier's argument: a string literal's text, an integer, else the
# token's text.
word _md-value
    dup token-lexeme
    let t s in
        s "\"" string-starts-with? s string-length 2 >= and if
            t 1 s string-length 1 - token-slice token-lexeme ret
        end
        s try-string>int if ret end
        drop s
    end
end
compile-only

#_md-tag-h [* | h] -> [*]
# tag KEY VALUE: the definition tagged KEY, with the value.
word _md-tag-h
    ct-parser-consume token-lexeme
    ct-parser-consume _md-value
    ct-def-tag
end
compile-only

#_md-stored [* | kind] -> [* | value]
# What the running modifier was made with (flags-modifier's and
# wrap-modifier's), stored under KIND:NAME.
word _md-stored
    ":" string-append ct-modifier-name string-append ct-store-get drop
end
compile-only

#_md-flags-h [* | h] -> [*]
# A flags-modifier's: its flags set.
word _md-flags-h
    "flags" _md-stored
    let h fl in
        fl list-length for
            h fl fl list-length r@ - list-get 1 ct-def-set-flag
        end
    end
end
compile-only

#flags-modifier [*, name | flags] -> [*]
# A modifier NAME that sets the flags (space-separated: inline, preserve,
# noinline, noreturn, returns-twice, immediate, compile-only,
# runtime-only).
word flags-modifier
    let name flags in
        "flags:" name string-append flags " " string-split ct-store-set
        name "_md-flags-h" "both" nil ct-modifier-define
    end
end
compile-only

#_md-text [*, value | name] -> [* | value]
# A wrap's text with {name} replaced by the word's name; nil as is.
word _md-text
    let v n in
        v nil? if nil ret end
        v "{name}" n string-replace
    end
end
compile-only

#_md-wrap-h [* | h] -> [*]
# A wrap-modifier's: the word wrapped once it is read (it names the word).
word _md-wrap-h
    "_md-wrap-do" ct-modifier-later
end
compile-only

#_md-wrap-do [* | h] -> [*]
# The word wrapped in the wrap-modifier's texts.
word _md-wrap-do
    "wrap" _md-stored
    let h w in
        h
        w 0 list-get h ct-def-name _md-text
        w 1 list-get h ct-def-name _md-text
        ct-def-wrap
    end
end
compile-only

#wrap-modifier [*, name, before | after] -> [*]
# A modifier NAME that runs BEFORE when the word starts and AFTER wherever
# it is left (strings or nil; {name} in them is the word's name).
# AFTER leaves the stack as it found it, as a defer's body does.
word wrap-modifier
    let name before after in
        "wrap:" name string-append list-new before list-append after list-append ct-store-set
        name "_md-wrap-h" "both" list-new "word" list-append ct-modifier-define
    end
end
compile-only

#check-modifier [*, name | checker] -> [*]
# A modifier NAME that runs the word CHECKER [* | handle] -> [*] on the
# definition once it is read; CHECKER reports with ct-modifier-error or
# ct-modifier-warning (at the modifier).
word check-modifier
    let name checker in
        "check:" name string-append checker ct-store-set
        name "_md-check-h" "both" list-new "word" list-append ct-modifier-define
    end
end
compile-only

#_md-check-h [* | h] -> [*]
word _md-check-h
    "check" _md-stored ct-modifier-later
end
compile-only

#_md-timed-h [* | h] -> [*]
# timed: "NAME: N ns" on stderr each time the word is left.
word _md-timed-h
    "_md-timed-do" ct-modifier-later
end
compile-only

#_md-syntax-text [* | syntax] -> [* | text]
# Its tokens' texts, joined by spaces (none in `q(`, which reads as another
# word than `q (`).
word _md-syntax-text
    syntax>list ""
    let toks out in
        toks list-length for i in
            toks i list-get
            let t in
                i 0 > if
                    t token-lexeme "(" string-equal? and-if
                        toks i 1 - list-get
                        dup token-lexeme "q" string-equal?
                        over token-line t token-line == and
                        swap token-column 1 + t token-column == and
                    end
                    not if out " " string-append out! end
                end
                out t token-lexeme string-append out!
            end
        end
        out
    end
end
compile-only

#_md-timed-do [* | h] -> [*]
word _md-timed-do
    dup ct-def-name
    let h n in
        h
        "monotonic_ns let _md_t0 in defer monotonic_ns _md_t0 - \"" n string-append
        ": \" ewrite_buf int>str ewrite_buf \" ns\" eputs end " string-append
        h ct-def-tokens _md-syntax-text string-append " end" string-append
        ct-def-set-body
    end
end
compile-only

#_md-calls [* | h] -> [* | list]
# The definitions the word's body names (records of
# ct-definition-get-by-name), each once, in order.
word _md-calls
    ct-def-tokens
    list-new map-new
    let toks out seen in
        toks nil? not if
            toks syntax-length for
                toks toks syntax-length r@ - syntax-get token-lexeme
                let s in
                    seen s map-has? not if
                        seen s 1 map-set drop
                        s ct-definition-get-by-name if out swap list-append drop else drop end
                    end
                end
            end
        end
        out
    end
end
compile-only

#_md-leaf-do [* | h] -> [*]
# leaf: an error naming the first word (not inline, not :asm) it calls.
word _md-leaf-do
    _md-calls
    let calls in
        calls list-length for
            calls calls list-length r@ - list-get
            let rec in
                rec "kind" map-get drop "l2" string-equal?
                rec "inline?" map-get drop not and if
                    "[definition-modifier-error] a leaf word calls no other word; this one calls '"
                    rec "name" map-get drop string-append "'" string-append ct-modifier-error
                end
            end
        end
    end
end
compile-only

#_md-sys-word? [* | name] -> [* | flag]
word _md-sys-word?
    dup "syscall" string-equal? swap "syscall" string-starts-with? or
end
compile-only

#_md-sys-path [*, h | seen] -> [* | path]
# The calls from the word that reach a syscall ("a -> b -> syscall"), or
# nil when none does.
word _md-sys-path
    let h seen in
        h _md-calls
        let calls in
            calls list-length for
                calls calls list-length r@ - list-get
                let rec in
                    rec "name" map-get drop
                    let n in
                        n _md-sys-word? if n ret end
                        seen n map-has? not if
                            seen n 1 map-set drop
                            rec "kind" map-get drop "assembly" string-equal? if
                                rec "handle" map-get drop ct-definition-asm if
                                    "syscall" string-contains? if n ret end
                                else drop end
                            elif rec "kind" map-get drop "l2" string-equal? if
                                rec "handle" map-get drop seen _md-sys-path
                                dup nil? not if n " -> " string-append swap string-append ret end
                                drop
                            end
                        end
                    end
                end
            end
        end
        nil
    end
end
compile-only

#_md-nosys-do [* | h] -> [*]
# nosys: an error naming a chain of calls that reaches a syscall.
word _md-nosys-do
    map-new _md-sys-path
    dup nil? if drop ret end
    "[definition-modifier-error] a nosys word reaches no syscall; this one does: " swap string-append
    ct-modifier-error
end
compile-only

#_md-defs [*] -> [*]
word _md-defs
    "tag" "_md-tag-h" "both" nil ct-modifier-define
    "hot" "inline" flags-modifier
    "traced" "\"> {name}\" eputs" "\"< {name}\" eputs" wrap-modifier
    "timed" "_md-timed-h" "both" list-new "word" list-append ct-modifier-define
    "leaf" "_md-leaf-do" check-modifier
    "nosys" "_md-nosys-do" check-modifier
end
compile-only
compile-time _md-defs
