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

# ---------------------------------------------------------------------------
#  The words of the kinds without their own
# ---------------------------------------------------------------------------

#int.eq [*, a | b] -> [* | flag:flag]
word int.eq == end

#int.less [*, a | b] -> [* | flag:flag]
# a is less than b, as signed numbers.
word int.less < end

#int.hash [* | v] -> [* | hash:int]
# The same for the same number, not negative; its low bits depend on all of v's.
word int.hash
    dup 32 shr bxor 0x9e3779b97f4a7c15 * dup 32 shr bxor 0x7fffffffffffffff band
end
wrapping

#ptr.eq [*, a | b] -> [* | flag:flag]
# The same address.
word ptr.eq == end

#ptr.hash [* | v] -> [* | hash:int]
word ptr.hash int.hash end

# ---------------------------------------------------------------------------
#  Shared helpers
# ---------------------------------------------------------------------------
# A template is a map in ct_store.sl's store, at "template:NAME":
#   name, shown (as the source has it), params (names), needs ("K.hash"),
#   kinds (a flag a parameter: it is used as a kind), where (its token)
#   body   its tokens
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
                        p 0 comment if nil else run ":" string-ends-with? if ".*:" else ".*" end end __tp-end? and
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
                    t nil? if 1 else t token-line at token-line != end if break end
                    ct-parser-consume drop
                    t token-lexeme "." string-split let parts in
                        parts list-length 2 == if params parts 0 list-get list-contains? parts 1 list-get "" string-equal? not and else 0 end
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

#__tp-comment [*, t | part] -> [*]
# The effect and the documentation of the word a part defines, from the
# comment above it, added to the template's words.
word __tp-comment
    dup 0 list-get token-comment let t part text in
        text nil? if ret end
        t __tp-names part 1 list-get token-lexeme nil list-new let names word effect doc in
            t "words" __tp-get word names 0 __tp-cut list-append
            # (a comment has the template's name as it is written)
            names 0 t "written" __tp-get list-set drop
            "#" t "written" __tp-get string-append word t "name" __tp-get string-length word string-length string-slice string-append " " string-append
            word!
            text "\n" string-split let lines in
                lines list-length for i in
                    lines i list-get let line in
                        effect nil? line word string-starts-with? and line "->" string-contains? and if
                            line word string-length line string-length string-slice string-strip effect!
                        else
                            doc line "# " string-starts-with? if 2 else 1 end line swap line string-length string-slice list-append drop
                        end
                    end
                end
            end
            effect nil? if nil else effect names 1 __tp-pieces end list-append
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
# The template's body, words, holes and kinds, from its definitions.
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
                        kw "word" string-equal? kw ":asm" string-equal? or if t part __tp-comment end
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
        t body __tp-holes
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

#__tp-holes [*, t | body] -> [*]
# Finds the tokens that change, and the parameters that are kinds.
word __tp-holes
    list-new over drop let t body holes in
        t __tp-names "" let names before in
            body list-length for i in
                body i list-get token-lexeme let s in
                    s "\"" string-starts-with? s "'" string-starts-with? or if nil else s names 0 __tp-cut end
                    let ps in
                        ps nil? not if
                            holes i list-append ps list-append drop
                            t ps __tp-kind-at
                            # (`as T`)
                            before "as" string-equal? ps list-length 3 == and if
                                ps 1 list-get let n in
                                    n 0 > n t "kinds" __tp-get list-length <= and if t "kinds" __tp-get n 1 - 1 list-set drop end
                                end
                            end
                        end
                    end
                    s before!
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

#template [*] -> [*]
# template NAME(PARAM ...) [needs PARAM.WORD ...] DEFINITIONS end: see the top.
word template
    ct-parser-current "a template" __tp-top
    "template needs a name after it" __tp-next let at name in
        name token-lexeme __tp-name? not if
            "template needs a name after it, not '" name token-lexeme string-append "'" string-append name __tp-fail
        end
        "template:" name token-lexeme string-append "template " name token-lexeme __tp-shown string-append let key label in
            key ct-store-get if
                "where" __tp-get let w in
                    label " is there already (" string-append w token-place string-append ")" string-append name __tp-fail
                end
            else drop end
            label __tp-params map-new let params t in
                t "name" name token-lexeme map-set "label" label map-set "where" name map-set
                "written" name token-lexeme __tp-shown "." string-split list-last map-set
                "params" params map-set "needs" label params __tp-needs map-set "words" list-new map-set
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
