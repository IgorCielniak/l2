# template - words and types written once for every type (generics)
#
#   import template.sl
#
#   template Stack(T)
#       struct Stack field len i64 field data ptr end
#
#       #Stack.push [*, s:Stack | v:T] -> [*]
#       # Puts v on top.
#       word Stack.push ... end
#   end
#
#   make Points Stack(Point)        # Points.push, ..., and the kind Points
#   make Fds    Stack(Fd)
#
# `template NAME(PARAM ...) [needs PARAM.WORD ...] DEFINITIONS end` keeps the
# definitions; they are compiled by `make NEW NAME(ARGUMENT ...)`, with
#
#   - the template's name replaced by the new one: Stack, Stack.push,
#     &Stack.push, s:Stack, s:Stack*
#   - each parameter by its argument: T, v:T, T.size, &T.eq, T*
#
# in the code and in the effect comments (the comment above a word is that of
# the word made), not in strings.  Everything a template defines has its name:
# NAME or NAME.WORD.  Other words it uses are those of the file it is in, its
# private ones (__x) too.
#
# An argument is the name of a kind of one cell (a struct's is its address), or
# a number, for a parameter that is no kind in the template (Ring(T SIZE)).
#
# `needs K.hash K.eq` names words of the arguments the template calls.  One an
# argument lacks is an error at the make; a kind, enum or bits type without a
# word of its own takes that of what it is over: int.eq, int.hash, int.less
# (any number), ptr.eq, ptr.hash (the same address), below, and any BASE.WORD a
# program defines.
#
# The same make again (NEW, NAME and ARGUMENTs) is accepted, in another module
# too.  A template can hold makes (`make Stack.Items Vec(T)`).

import stdlib.sl
import ct_store.sl
import short_circuit.sl

# ---------------------------------------------------------------------------
#  The words of the kinds without their own
# ---------------------------------------------------------------------------

#int.eq [*, a:any | b:any] -> [* | flag:flag]
word int.eq == end

#int.less [*, a:any | b:any] -> [* | flag:flag]
# a is less than b, as signed numbers.
word int.less < end

#int.hash [* | v:any] -> [* | hash:int]
# The same for the same number, not negative; its low bits depend on all of v's.
word int.hash
    dup 32 shr bxor 0x9e3779b97f4a7c15 * dup 32 shr bxor 0x7fffffffffffffff band
end
wrapping

#ptr.eq [*, a:ptr | b:ptr] -> [* | flag:flag]
# The same address.
word ptr.eq == end

#ptr.hash [* | v:ptr] -> [* | hash:int]
word ptr.hash int.hash end

# ---------------------------------------------------------------------------
#  Shared helpers
# ---------------------------------------------------------------------------
# A template is a map in ct_store.sl's store, at "template:NAME":
#   name, written (as the source has it), label, params (names), needs
#   ("K.hash"), where (its token)
#   body   its tokens
#   made   its words, each a list of its tokens
# and from its first make on
#   kinds  a flag a parameter: it is used as a kind
#   holes  [i, pieces, i, pieces ...]: the tokens that change
#   words  [name pieces, effect pieces, doc pieces ...], from the comments
# Pieces are a text cut at the names in it: strings, and for a name its
# number (0 the template's, then the parameters, then the needs).

#__tp-fail [*, message | token] -> [*]
# An error at the token.
word __tp-fail
    let msg tok in
        "error" "template-invalid" "ct_diagnostic" nil msg tok token-origin list-new
        diagnostic-new ct-diagnostic-raise
    end
end
compile-only

#__tp-get [*, map | key] -> [* | value]
word __tp-get map-get drop end
compile-only

#__tp-shown [* | name] -> [* | name]
# A name as the source has it: the compiler puts UNIT: before a private one.
word __tp-shown ":" string-split list-last end
compile-only

#__tp-name? [* | text] -> [* | flag]
# Identifiers with a dot between them (ALIAS.NAME, Stack.Items).
word __tp-name?
    dup "end" string-equal? if drop 0 ret end
    __tp-shown "." string-split
    let parts in
        parts list-length for i in parts i list-get identifier? not if 0 ret end end
    end
    1
end
compile-only

#__tp-next [* | message] -> [* | token]
# The next token; the message when the input ends.
word __tp-next
    ct-parser-eof? if ct-parser-current __tp-fail nil ret end
    drop ct-parser-consume
end
compile-only

#__tp-is? [*, token | text] -> [* | flag]
word __tp-is? swap token-lexeme string-equal? end
compile-only

#__tp-list [* | what] -> [* | tokens]
# The tokens between ( and ), read; WHAT is before the ( in a message.
word __tp-list
    list-new let what out in
        what " needs its names in ( ) after it" string-append __tp-next
        let t in
            t "(" __tp-is? not if what " needs ( after it, not '" string-append t token-lexeme string-append "'" string-append t __tp-fail end
            begin
                what " has no ) after its (" string-append __tp-next let u in
                    u ")" __tp-is? if break end
                    u "," __tp-is? if what ": a space goes between the names in ( ), not a comma" string-append u __tp-fail end
                    u "(" __tp-is? if
                        what ": an argument is one name; give an inner one a name first (make Rows Vec(int), then make Table Vec(Rows))" string-append u __tp-fail
                    end
                    out u list-append drop
                end
            again
        end
        out
    end
end
compile-only

#__tp-lexemes [* | tokens] -> [* | strings]
word __tp-lexemes
    list-new let l out in
        l list-length for i in out l i list-get token-lexeme list-append drop end
        out
    end
end
compile-only

#__tp-place [* | token] -> [* | text]
# "FILE:LINE" of the token, the file without its directory.
word __tp-place
    token-origin dup source-origin-path "/" string-split list-last ":" string-append
    swap source-origin-start-line int>string string-append
end
compile-only

#__tp-top [* | what] -> [*]
# An error at the word running when it is in a definition.
word __tp-top
    ct-parser-definition let what d in
        d nil? if ret end
        what " stands at the top level, not in the definition of '" string-append d __tp-shown string-append "'" string-append
        ct-parser-current __tp-fail
    end
end
compile-only

# ---------------------------------------------------------------------------
#  Texts cut at the names
# ---------------------------------------------------------------------------

#__tp-end? [*, text, last | chars] -> [* | flag]
# The text's last (or first) character is one of chars (nil: any that can be
# in no name), or it is empty.
word __tp-end?
    let s last chars in
        s "" string-equal? if 1 ret end
        s last if -1 else 0 end last if s string-length else 1 end string-slice
        let c in
            chars nil? if "a" c string-append identifier? not else chars c string-contains? end
        end
    end
end
compile-only

#__tp-split [*, text, name, index, comment? | out] -> [*]
# The text's pieces, cut at NAME where it stands alone, added to out: a
# string, then the index and a string for each NAME.
word __tp-split
    let s name n comment out in
        s name string-contains? not if out s list-append drop ret end
        s name string-split "" let parts run in
            parts list-length for i in
                parts i list-get let p in
                    i 0 == if p run! else
                        run 1 comment if nil else "&:" end __tp-end?
                        # (`.` and `*` after it; `:` between two of an :asm's NAME:KIND:REG)
                        p 0 comment if nil elif run ":" string-ends-with? if ".*:" else ".*" end __tp-end? and
                        p "" string-equal? i 1 + parts list-length < and not and if
                            out run list-append n list-append drop p run!
                        else
                            run name string-append p string-append run!
                        end
                    end
                end
            end
            out run list-append drop
        end
    end
end
compile-only

#__tp-cut [*, text, names | comment?] -> [* | pieces]
# The text cut at the names (the last ones first), nil when none is in it.
word __tp-cut
    let s names comment in
        0 names list-length for i in s names i list-get string-contains? or end not if nil ret end
        list-new s list-append let ps in
            names list-length for i in
                names list-length 1 - i - list-new let n out in
                    ps list-length for k in
                        ps k list-get k 2 % if out swap list-append drop
                        else names n list-get n comment out __tp-split end
                    end
                    out ps!
                end
            end
            ps list-length 1 == if nil else ps end
        end
    end
end
compile-only

#__tp-cut-code [*, text | names] -> [* | pieces]
# A quotation's text (`...`) cut at the names, but for those in its strings.
word __tp-cut-code
    swap "\"" string-split list-new "" list-append 0 let names parts out any in
        parts list-length for i in
            parts i list-get let s in
                i 0 > if "\"" s string-append s! end
                i 2 % if nil else s names 1 __tp-cut end dup nil? if drop list-new s list-append else 1 any! end
                let ps in
                    out dup list-last ps 0 list-get string-append -1 swap list-set drop
                    out ps 1 ps list-length list-slice list-extend drop
                end
            end
        end
        any if out else nil end
    end
end
compile-only

#__tp-fill [*, pieces | values] -> [* | text]
word __tp-fill
    "" let ps values out in
        ps list-length for k in
            out ps k list-get k 2 % if values swap list-get end string-append out!
        end
        out
    end
end
compile-only

# ---------------------------------------------------------------------------
#  template
# ---------------------------------------------------------------------------

#__tp-names [* | t] -> [* | names]
# What the template's text is cut at: its name, its parameters and the needs.
word __tp-names
    let t in list-new t "name" __tp-get list-append t "params" __tp-get list-extend t "needs" __tp-get list-extend end
end
compile-only

#__tp-params [* | what] -> [* | names]
word __tp-params
    let what in
        what __tp-list let ts in
            ts list-length 0 == if what " has no parameters" string-append ct-parser-current __tp-fail end
            ts list-length for i in
                ts i list-get let p in
                    p identifier? not if
                        what ": a parameter is a name, not '" string-append p token-lexeme string-append "'" string-append p __tp-fail
                    end
                    i for k in
                        ts k list-get p token-lexeme __tp-is? if
                            what ": the parameter '" string-append p token-lexeme string-append "' is there twice" string-append p __tp-fail
                        end
                    end
                end
            end
            ts __tp-lexemes
        end
    end
end
compile-only

#__tp-needs [*, what | params] -> [* | needs]
# The words after `needs` on its line, PARAM.WORD each.
word __tp-needs
    list-new let what params out in
        0 ct-parser-peek dup nil? if drop out ret end
        "needs" __tp-is? not if out ret end
        ct-parser-consume let at in
            begin
                0 ct-parser-peek let t in
                    t nil? or-if t token-line at token-line != end if break end
                    # (a body on the same line)
                    t token-lexeme "." string-contains? not out list-length 0 > and if break end
                    ct-parser-consume drop
                    t token-lexeme "." string-split let parts in
                        parts list-length 2 == and-if params parts 0 list-get list-contains? parts 1 list-get "" string-equal? not and end
                        not if
                            what ": `needs` takes words of the parameters, as " string-append params 0 list-get string-append ".hash, not '" string-append
                            t token-lexeme string-append "'" string-append t __tp-fail
                        end
                    end
                    out t token-lexeme list-append drop
                end
            again
            out list-length 0 == if what ": `needs` names no word" string-append at __tp-fail end
        end
        out
    end
end
compile-only

#__tp-kind [*, t | kind] -> [* | kind]
# The full name of a kind NAME:KIND, `NAME*` or a comment has as it is written:
# the compiler puts ALIAS. and UNIT: before the other names only, and where the
# template is made the name may mean another kind.
word __tp-kind
    let t k in
        k t "written" __tp-get string-equal? if t "name" __tp-get ret end
        t "params" __tp-get k list-contains? if k ret end
        k ct-kind-info dup nil? if drop k else "name" __tp-get end
    end
end
compile-only

#__tp-full [*, t | lexeme] -> [* | lexeme]
# The token's text with its kind's full name.
word __tp-full
    let t s in
        s "*" string-ends-with? if
            s 0 -1 string-slice dup identifier? if t swap __tp-kind "*" string-append ret end drop s ret
        end
        s ":" string-contains? not if s ret end
        s ":" string-split let ps in
            ps list-length 1 > and-if ps 0 list-get identifier? ps 1 list-get identifier? and end if
                ps 1 t ps 1 list-get __tp-kind list-set ":" string-join
            else s end
        end
    end
end
compile-only

#__tp-full-effect [*, t | text] -> [* | text]
# An effect with its kinds' full names.
word __tp-full-effect
    ":" string-split let t ps in
        ps list-length for i in
            i 0 > if
                ps i list-get let p in
                    p " " string-split 0 list-get "," string-split 0 list-get "]" string-split 0 list-get "|" string-split 0 list-get let k in
                        k identifier? if
                            t "written" __tp-get k string-equal? not if
                                ps i t k __tp-kind p k string-length p string-length string-slice string-append list-set drop
                            end
                        end
                    end
                end
            end
        end
        ps ":" string-join
    end
end
compile-only

#__tp-comment [*, t | part] -> [*]
# The effect and the documentation of the word a part defines, from the
# comment above it, added to the template's words.
word __tp-comment
    dup 0 list-get token-comment let t part text in
        text nil? if ret end
        t __tp-names part 1 list-get token-lexeme nil list-new let names w effect doc in
            t "words" __tp-get w names 0 __tp-cut list-append
            # (a comment has the template's name as it is written)
            names 0 t "written" __tp-get list-set drop
            "#" t "written" __tp-get string-append w t "name" __tp-get string-length w string-length string-slice string-append " " string-append
            w!
            text "\n" string-split let lines in
                lines list-length for i in
                    lines i list-get let line in
                        effect nil? line w string-starts-with? and line "->" string-contains? and if
                            line w string-length line string-length string-slice string-strip effect!
                        else
                            doc line "# " string-starts-with? if 2 else 1 end line swap line string-length string-slice list-append drop
                        end
                    end
                end
            end
            effect nil? if nil else t effect __tp-full-effect names 1 __tp-pieces end list-append
            doc list-length 0 == if nil else doc "\n" string-join names 1 __tp-pieces end list-append
            drop
        end
    end
end
compile-only

#__tp-pieces [*, text, names | comment?] -> [* | pieces]
# __tp-cut, a text without a name one piece.
word __tp-pieces
    2 pick let names comment s in
        drop s names comment __tp-cut dup nil? if drop list-new s list-append end
    end
end
compile-only

#__tp-own [*, t | part] -> [*]
# An error when the part defines a word that has not the template's name.
word __tp-own
    let t part in
        part 0 list-get token-lexeme part 1 list-get token-lexeme let kw name in
            name t "name" __tp-get string-equal? name t "name" __tp-get "." string-append string-starts-with? or not if
                t "label" __tp-get ": '" string-append name __tp-shown string-append
                "' has not the template's name, so every make would define it again: call it " string-append
                t "name" __tp-get __tp-shown string-append "." string-append name __tp-shown "." string-split list-last string-append
                ", or define it outside" string-append part 1 list-get __tp-fail
            end
        end
    end
end
compile-only

#__tp-body [*, t | parts] -> [*]
# The template's body, from its definitions, whose names are checked.
word __tp-body
    list-new let t parts body in
        parts list-length for i in
            parts i list-get let part in
                part 0 list-get token-lexeme let kw in
                    "private template import" " " string-split kw list-contains? if
                        t "label" __tp-get " has '" string-append kw string-append "' in it: only definitions can be there" string-append
                        part 0 list-get __tp-fail
                    end
                    "word :asm macro struct cstruct cunion enum bits variant" " " string-split kw list-contains? if
                        t part __tp-own
                        kw "word" string-equal? kw ":asm" string-equal? or if t "made" __tp-get part list-append drop end
                    end
                    # (these define the name after them, a part of its own)
                    "const global sized_global kind make embed" " " string-split kw list-contains? i 1 + parts list-length < and if
                        t part list-clone parts i 1 + list-get list-extend __tp-own
                    end
                end
                body part list-extend drop
            end
        end
        t "body" body map-set drop
    end
end
compile-only

#__tp-kind-at [*, t | pieces] -> [*]
# Notes the parameters the pieces use as a kind: `x:T`, `T.size`, `T*`.
word __tp-kind-at
    let t ps in
        ps list-length 2 / for k in
            ps k 2 * 1 + list-get let n in
                n 0 > n t "kinds" __tp-get list-length <= and if
                    ps k 2 * list-get ":" string-ends-with? ps k 2 * 2 + list-get "" string-equal? not or if
                        t "kinds" __tp-get n 1 - 1 list-set drop
                    end
                end
            end
        end
    end
end
compile-only

#__tp-seen [*, t, lexeme | names] -> [*, lexeme | pieces]
# The token's text with its kind's full name, and that cut at the names (nil:
# none is in it).
word __tp-seen
    -rot __tp-full swap let s names in
        s
        # (a string is as it is)
        s "\"" string-starts-with? s "'" string-starts-with? or if nil
        elif s "`" string-starts-with? if s names __tp-cut-code
        else s names 0 __tp-cut end
    end
end
compile-only

#__tp-holes [*, t | body] -> [*]
# Finds the tokens that change, and the parameters that are kinds.
word __tp-holes
    list-new map-new let t body holes seen in
        t __tp-names let names in
            body list-length for i in
                body i list-get token-lexeme let raw in
                    # (most tokens are there many times)
                    seen raw map-get not if
                        drop list-new t raw names __tp-seen let s ps in s list-append ps list-append end
                        seen raw 2 pick map-set drop
                    end
                    dup 0 list-get swap 1 list-get let s ps in
                        raw s string-equal? not if body i body i list-get s token-with-lexeme list-set drop end
                        # (the template a make in this one names is as it is)
                        ps nil? or-if i 1 > and-if body i 2 - list-get "make" __tp-is? end end not if
                            holes i list-append ps list-append drop
                            t ps __tp-kind-at
                            # (`as T`)
                            ps list-length 3 == i 0 > and if
                                ps 1 list-get let n in
                                    n 0 > n t "kinds" __tp-get list-length <= and if
                                        body i 1 - list-get "as" __tp-is? if t "kinds" __tp-get n 1 - 1 list-set drop end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
        t "holes" holes map-set drop
        t "words" __tp-get let ws in
            ws list-length for i in
                i 3 % 1 == if ws i list-get dup nil? if drop else t swap __tp-kind-at end end
            end
        end
    end
end
compile-only

#__tp-ready [*, key | t] -> [* | t]
# The template with its words, holes and kinds, found at its first make.
word __tp-ready
    let key t in
        t "holes" map-has? not if
            t "made" __tp-get let parts in parts list-length for i in t parts i list-get __tp-comment end end
            t t "body" __tp-get __tp-holes
            key t ct-store-set
        end
        t
    end
end
compile-only

#template [*] -> [*]
# template NAME(PARAM ...) [needs PARAM.WORD ...] DEFINITIONS end: see the top.
word template
    ct-parser-current "template" __tp-top
    "template needs a name after it" __tp-next let at name in
        name token-lexeme __tp-name? not if
            "template needs a name after it, not '" name token-lexeme string-append "'" string-append name __tp-fail
        end
        "template:" name token-lexeme string-append "template " name token-lexeme __tp-shown string-append let key label in
            key ct-store-get if
                "where" __tp-get let w in
                    label " is there already (" string-append w __tp-place string-append ")" string-append name __tp-fail
                end
            else drop end
            label __tp-params map-new let params t in
                t "name" name token-lexeme map-set "label" label map-set "where" name map-set
                "written" name token-lexeme __tp-shown "." string-split list-last map-set
                "params" params map-set "needs" label params __tp-needs map-set "words" list-new map-set "made" list-new map-set
                "kinds" list-new params list-length for 0 list-append end map-set drop
                ct-parser-collect-definitions not if label " has no end" string-append at __tp-fail end
                t swap __tp-body
                key t ct-store-set
            end
        end
    end
end
immediate
compile-only

# ---------------------------------------------------------------------------
#  make
# ---------------------------------------------------------------------------

#__tp-argument [*, t, i | token] -> [*]
# An error when the token cannot be the template's i-th argument.
word __tp-argument
    let t i tok in
        tok token-lexeme "'" over __tp-shown string-append "'" string-append
        t "label" __tp-get ": " string-append t "params" __tp-get i list-get string-append
        let name shown what in
            t "kinds" __tp-get i list-get let kind in
                name try-string>int nip if
                    kind if what " is a kind there, and " string-append shown string-append " is a number" string-append tok __tp-fail end
                    ret
                end
                name ct-kind-info let k in
                    k nil? if
                        # (a const, for a parameter that is no kind)
                        kind not name ct-definition-exists? and if ret end
                        shown " is no kind (a struct, enum, variant or `kind` before the make, int, ptr ...)" string-append
                        kind not if " and no number" string-append end tok __tp-fail
                    end
                    k "cells" __tp-get 1 == not if
                        shown " is " string-append k "cells" __tp-get int>string string-append
                        " cells, and an argument is a kind of one" string-append
                        name "str" string-equal? if " (a string's address is a ptr)" string-append end tok __tp-fail
                    end
                end
            end
        end
    end
end
compile-only

#__tp-derived? [*, kind | word] -> [* | flag]
# derive.sl makes KIND.WORD later (it was asked to).
word __tp-derived?
    let kind w in
        "derive.done" map-new ct-store-get-or kind "." string-append w string-append map-has? if 1 ret end
        "derive.requests" list-new ct-store-get-or let rs in
            rs list-length for i in
                rs i list-get let r in
                    r "type" __tp-get kind string-equal? if
                        r "names" __tp-get let ns in ns list-length for k in ns k list-get w __tp-is? if 1 ret end end end
                    end
                end
            end
        end
        0
    end
end
compile-only

#__tp-base [* | kind] -> [* | kind]
# What the kind is over, nil for one that is over nothing with words.
word __tp-base
    ct-kind-info let k in
        k nil? if nil ret end
        k "form" __tp-get let form in
            form "enum" string-equal? form "bits" string-equal? or if "int" ret end
            form "distinct" string-equal? if k "base" __tp-get ret end
            form k "name" __tp-get string-equal? if nil else form end
            # (a struct, a variant or a tuple is over nothing)
            dup nil? not if "int ptr float" " " string-split over list-contains? not if drop nil end end
        end
    end
end
compile-only

#__tp-need [*, need | argument] -> [*, word | own?]
# The word `K.hash` stands for: the argument's own, or that of the kind the
# argument is over (own? 0) when there is one.
word __tp-need
    let need arg in
        need "." string-split 1 list-get let w in
            arg "." string-append w string-append let own in
                own ct-definition-exists? arg w __tp-derived? or if own 1 ret end
                arg __tp-base let k in
                    begin
                        k nil? if break end
                        k "." string-append w string-append dup ct-definition-exists? if 0 ret end drop
                        k __tp-base k!
                    again
                end
                own 1
            end
        end
    end
end
compile-only

#__tp-no-need [*, t, need, argument | token] -> [*]
# The error for a word the template needs and the argument lacks.
word __tp-no-need
    let t need arg tok in
        need "." string-split 1 list-get arg __tp-shown let w shown in
            t "label" __tp-get " needs " string-append shown string-append "." string-append w string-append ", which is not defined: " string-append
            "show eq hash json" " " string-split w list-contains? arg "" string-equal? not and if
                "`derive " string-append w string-append " for " string-append shown string-append "` makes it (import derive.sl), or define it" string-append
            else "define it" string-append end
            "int." w string-append dup ct-definition-kinds dup nil? if 2drop else
                " " swap string-append string-append " (as " swap string-append string-append ")" string-append
            end
            tok __tp-fail
        end
    end
end
compile-only

#__tp-check [* | check] -> [*]
# A make's needs once the program is read: [template, needs, arguments, words,
# the make's token].
word __tp-check
    let c in
        c 0 list-get c 1 list-get c 2 list-get c 3 list-get c 4 list-get let t needs args words tok in
            needs list-length for i in
                needs i list-get args i list-get words i list-get let need arg w in
                    arg "." string-append need "." string-split 1 list-get string-append let own in
                        w ct-definition-exists? not if t need arg tok __tp-no-need end
                        w own string-equal? not own ct-definition-exists? and if
                            own __tp-shown " is defined after this make, which took " string-append w string-append
                            " in its place: define it before" string-append tok __tp-fail
                        end
                    end
                end
            end
        end
    end
end
compile-only

#_template-checked [* | event] -> [*]
word _template-checked
    drop
    "template.checks" list-new ct-store-get-or let cs in
        cs list-length 0 == if ret end
        "template.checks" list-new ct-store-set
        cs list-length for i in cs i list-get __tp-check end
    end
end
compile-only

#__tp-later [* | check] -> [*]
# __tp-check at the end of the program, or now where there is none (an eval).
word __tp-later
    ct-program-events? not if __tp-check ret end
    "template.checks" "template.checks" list-new ct-store-get-or let c key cs in
        "template.on" ct-store-has? not if
            "template.on" 1 ct-store-set
            "program.checked" "_template-checked" nil ct-event-subscribe drop
        end
        key cs c list-append ct-store-set
    end
end
compile-only

#__tp-values [*, t, args | at] -> [* | values]
# What stands for the template's names: the new name (put in later), the
# arguments and the needs' words.
word __tp-values
    list-new "" list-append let t args at out in
        out args list-extend drop
        t "needs" __tp-get let needs in
            needs list-length 0 == if out ret end
            list-new list-new let words of in
                needs list-length for i in
                    needs i list-get let need in
                        args t "params" __tp-get need "." string-split 0 list-get list-find drop list-get let arg in
                            of arg list-append drop
                            words need arg __tp-need drop list-append drop
                        end
                    end
                end
                map-new "label" t "label" __tp-get map-set let small in
                    list-new small list-append needs list-append of list-append words list-append at list-append __tp-later
                end
                out words list-extend
            end
        end
    end
end
compile-only

#__tp-deep [* | at] -> [*]
# An error when the make is in too many others.
word __tp-deep
    dup token-expansion-chain 0 let at frames n in
        frames list-length for i in frames i list-get expansion-frame-kind "template" string-equal? if 1 n+! end end
        n 32 > if
            "make: the templates make one another without end (32 deep): "
            frames list-length 3 min for i in frames i list-get expansion-frame-name string-append " -> " string-append end
            "..." string-append at __tp-fail
        end
    end
end
compile-only

#__tp-again? [*, name, what | token] -> [* | flag]
# NEW is made of the same already; an error when it is anything else.
word __tp-again?
    let name what tok in
        "template.made" map-new ct-store-get-or let made in
            made name map-get let m found in
                found if
                    m 0 list-get what string-equal? if 1 ret end
                    "'" name __tp-shown string-append "' is " string-append m 0 list-get __tp-shown string-append " already (" string-append
                    m 1 list-get string-append ")" string-append tok __tp-fail
                end
            end
            name ct-kind-info nil? not name ct-definition-exists? or if
                "'" name __tp-shown string-append "' is taken: a kind, type or word has the name" string-append tok __tp-fail
            end
            "template.made" made name list-new what list-append tok __tp-place list-append map-set ct-store-set
        end
        0
    end
end
compile-only

#__tp-give [*, t | values] -> [*]
# The effects and the documentation of the words made.
word __tp-give
    swap "words" __tp-get let values ws in
        ws list-length 3 / for k in
            ws k 3 * list-get values __tp-fill let name in
                ws k 3 * 1 + list-get dup nil? if drop else name swap values __tp-fill ct-definition-set-kinds drop end
                ws k 3 * 2 + list-get dup nil? if drop else name swap values __tp-fill ct-definition-set-doc end
            end
        end
    end
end
compile-only

#__tp-tokens [*, t | values] -> [* | tokens]
# The body with the names put in.
word __tp-tokens
    over "holes" __tp-get 2 pick "body" __tp-get list-clone let t values holes out in
        holes list-length 2 / for k in
            holes k 2 * list-get let i in
                out i out i list-get holes k 2 * 1 + list-get values __tp-fill token-with-lexeme list-set drop
            end
        end
        out
    end
end
compile-only

#make [*] -> [*]
# make NEW NAME(ARGUMENT ...): the template's definitions for the arguments.
word make
    ct-parser-current "make" __tp-top
    "make needs a name and a template: make Points Stack(Point)" let at usage in
        usage __tp-next usage __tp-next let new of in
            new token-lexeme of token-lexeme let name tname in
                name __tp-name? not if
                    "make: '" name __tp-shown string-append "' is no name (" string-append usage string-append ")" string-append new __tp-fail
                end
                "template:" tname string-append ct-store-get not if
                    "make: there is no template '" tname __tp-shown string-append "' before it" string-append of __tp-fail
                end
                "template:" tname string-append swap __tp-ready
                "make: " tname __tp-shown string-append __tp-list let t toks in
                    toks list-length t "params" __tp-get list-length == not if
                        t "label" __tp-get " takes (" string-append t "params" __tp-get " " string-join string-append "), not " string-append
                        toks list-length int>string string-append " arguments" string-append of __tp-fail
                    end
                    toks list-length for i in t i toks i list-get __tp-argument end
                    toks __tp-lexemes let args in
                        name tname "(" string-append args " " string-join string-append ")" string-append new __tp-again? if ret end
                        at __tp-deep
                        t args at __tp-values 0 name list-set let values in
                            t values __tp-give
                            t values __tp-tokens "template" t "name" __tp-get __tp-shown at ct-parser-inject-as
                        end
                    end
                end
            end
        end
    end
end
immediate
compile-only

#__tp-forms [*] -> [*]
# Both define the name after them.
word __tp-forms
    "template NAME" ct-parser-register-definition-form
    "make NAME" ct-parser-register-definition-form
end
compile-only
compile-time __tp-forms
