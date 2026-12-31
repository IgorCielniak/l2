# Enums, bit sets and variants, written as compile-time code.
#
#   import enum.sl
#   enum Color red green 5 blue end
#
# defines the constants Color.red (0), Color.green (5) and Color.blue (6): a
# number after a name sets that name's value, and the names after it count on
# from there.  Also Color.count (the number of names, 3) and Color.name
# [* | c:Color] -> [* | s:str], the name of a value (a static string; "" for a
# value that is no name's).  A `match` whose first clause names a Color
# warns, at its end, about the names no clause has when it has no [_] clause.
#
#   bits Perm read write exec end
#
# defines Perm.read (1), Perm.write (2) and Perm.exec (4): a number after a
# name sets its bit, and the names after it take the next bits.  Also
# Perm.all (7), Perm.count, Perm.bit [* | i:int] -> [*, bit:any, addr:ptr | len:int] (the
# i-th name's bit and name) and Perm.name [* | p:Perm] -> [* | s:str], the
# names of p's bits joined with `|` ("read|exec"), any other bits as a hex
# number, "0" for 0, in a buffer of Perm's that the next call overwrites.
#
#   variant Shape case circle r:int case rect w:int h:int end
#
# defines a type whose value is the address of a record, [tag, fields ...]:
# Shape.rect [*, w:any | h:any] -> [* | s:any] (on the heap), Shape.rect.at
# [*, w:any, h:any | ptr] -> [* | ptr] (at ptr), Shape.rect.w@ and Shape.rect.w!,
# Shape.rect.tag, Shape.rect.size, Shape.tag [* | s:any] -> [* | tag:any],
# Shape.size (the largest record's bytes), Shape.count and Shape.free.  A
# `match` whose first clause names a Shape goes by the tag, and a clause's
# names ([Shape.rect w h] =>) are the case's fields, as let locals.
#
# Every form records itself in ct_store.sl's store, for tools and the kinds:
#   "enum.types"          the type names, in the order they were declared
#   "enum.type:NAME"      a map: form ("enum", "bits" or "variant"), name,
#                         members (a list of maps: name, the full name,
#                         value; a variant's cases, the value the tag, also
#                         fields: maps of name and kind); a bits type's also
#                         has ops, the words that take two of it and give
#                         one (bor band bxor)
#   "enum.case:FULLNAME"  the type a member belongs to (Color.red -> Color)
# Each name is also a kind (c:Color in an effect or a let): an enum's
# and a bits type's of its own over int, a variant's of a pointer.

import ../stdlib.sl
import ct_store.sl
import gvars.sl
import ../hma.sl
import short_circuit.sl

# ---------------------------------------------------------------------------
#  Shared helpers
# ---------------------------------------------------------------------------

# Stops the compile with message, at the token.
[*, message:any | token:any] -> [*]
word __en-err
    dup token-line swap token-column ct-parser-error-at
end
compile-only

# An identifier (letters, digits and `_`, not a digit first), as const takes.
[* | text:any] -> [* | bool]
word __en-name?
    identifier?
end
compile-only

# A name as the source has it: a private one is UNIT:NAME in the text the
# compiler reads, and in the store.
[* | name:a] -> [* | name:a]
word __en-shown
    ":" string-split list-last
end
compile-only

# A type's name: an identifier, after what the compiler puts before the
# names of a private block (UNIT:) and of an import with `as` (ALIAS.).
[* | text:any] -> [* | bool]
word __en-type-name?
    __en-shown "." string-split
    let parts in
        parts list-length for k in
            parts k list-get string-length 0 == if 0 ret end
        end
        parts list-last __en-name?
    end
end
compile-only

# The type's name (its token) in a message.
[* | t:any] -> [* | name:any]
word __en-shown-type
    token-lexeme __en-shown
end
compile-only

# The text's tokens, each made from the template token, so what they define
# is located at the declaration.
[*, template:any | text:any] -> [* | syntax:any]
word __en-syntax
    "<enum.sl>" ct-tokenizer-run list-new
    let t toks out in
        toks list-length for k in
            out t toks k list-get token-lexeme token-with-lexeme list-append drop
        end
        out list>syntax
    end
end
compile-only

# text as a string literal (names are identifiers: no quote or backslash).
[* | text:any] -> [* | literal:any]
word __en-str
    "\"" swap string-append "\"" string-append
end
compile-only

# Whether a type may be defined once more: in a text for a program that was
# built with --live, which gets its files again when they change.
ifdef L2_LIVE_SESSION
[*] -> [* | bool]
word __en-again? 1 end
elsedef
[*] -> [* | bool]
word __en-again? 0 end
endif
compile-only

# The type's name after enum, variant or bits: an identifier no form has
# taken yet.
[* | form:any] -> [* | token:any]
word __en-type
    let form in
        ct-parser-eof? if form " needs a name" string-append ct-parser-error end
        ct-parser-consume
        let t in
            t token-lexeme
            let n in
                n __en-type-name? not n "end" string-equal? or if
                    form " needs a name, an identifier: '" string-append n __en-shown string-append
                    "' is not one" string-append t __en-err
                end
                "enum.type:" n string-append ct-store-has? __en-again? not and if
                    form " " string-append n __en-shown string-append
                    ": the name is already an enum, variant or bits type" string-append t __en-err
                end
            end
            t
        end
    end
end
compile-only

# The tokens after the type's name up to its end (consumed); a word that
# starts a definition or form before it is an error.
[*, form:any | t:any] -> [* | tokens:any]
word __en-body
    let form t in
        "end" ct-parser-collect-until
        let toks found in
            toks list-length for k in
                toks k list-get
                let tok in
                    "word :asm macro const struct cstruct cunion enum variant bits import global sized_global"
                    " " string-split tok token-lexeme list-contains? if
                        form " " string-append t __en-shown-type string-append " has no end before '" string-append
                        tok token-lexeme string-append "'" string-append tok __en-err
                    end
                end
            end
            found not if
                form " " string-append t __en-shown-type string-append " has no end" string-append t __en-err
            end
            toks
        end
    end
end
compile-only

# ---------------------------------------------------------------------------
#  Checking a match on an enum
# ---------------------------------------------------------------------------
# (Members are covered by their names, and by the numbers, characters and
# ranges that fit their values.)  A token hook (the pack "enum", on from the first type declared: one that
# came and went with each match would keep the inline words defined between
# from being read) looks at each `match`, `[` and `end`.  A match whose
# first clause names a member pushes a state on the store's "enum.matches"
# list; while one is there, the hook reads the clauses' patterns at the
# match's depth and checks them at its end.

# The pattern of a clause from the token at offset off on (just after its
# `[`): the names in it (without `|`), and 1 for a clause (`] =>` after
# it), 2 for a guarded one (`] when`), 0 when it is not a clause.
[* | off:any] -> [*, names:any | kind:any]
word __en-scan
    list-new
    let off names in
        while off ct-parser-peek dup nil? if drop names 0 ret end
            token-lexeme dup "]" string-equal? not do
            dup "|" string-equal? if drop else names swap list-append drop end
            1 off+!
        end
        drop
        off 1 + ct-parser-peek dup nil? if drop names 0 ret end
        token-lexeme
        let after in
            names
            after "=>" string-equal? if 1 ret end
            after "when" string-equal? if 2 ret end
            0
        end
    end
end
compile-only

[*] -> [* | list:any]
word __en-states
    "enum.matches" list-new ct-store-get-or
end
compile-only

[* | state:any] -> [*]
word __en-push-state
    __en-states swap list-append "enum.matches" swap ct-store-set
end
compile-only

[*] -> [*]
word __en-pop-state
    __en-states list-pop 2drop "enum.matches" swap ct-store-set
end
compile-only

# Replaces the innermost state.
[* | state:any] -> [*]
word __en-set-state
    __en-states list-pop 2drop swap list-append "enum.matches" swap ct-store-set
end
compile-only

# An integer's or an ASCII character literal's value.
[* | text:any] -> [*, value:any | ok:bool]
word __en-end
    dup try-string>int if nip 1 ret end drop
    dup string-length 3 == over "'" string-starts-with? and not if drop 0 0 ret end
    1 2 string-slice
    " !\"#$%&'()*+,-./0123456789:;<=>?@ABCDEFGHIJKLMNOPQRSTUVWXYZ[\\]^_`abcdefghijklmnopqrstuvwxyz{|}~"
    let c table in
        table string-length for k in
            table k k 1 + string-slice c string-equal? if k 32 + 1 ret end
        end
    end
    0 0
end
compile-only

# Records the members a clause's number, character or range (lo..hi) fits.
[*, state:any | text:any] -> [*]
word __en-covered
    dup dup
    let st text lo hi in
        # (a character's quote is no place for the "..")
        text string-length 3 - 0 max for k in
            text k 1 + k 3 + string-slice ".." string-equal? if
                text 0 k 1 + string-slice lo! text k 3 + text string-length string-slice hi! break
            end
        end
        lo __en-end hi __en-end rot and not if 2drop ret end
        "enum.type:" st "type" map-get drop string-append ct-store-get drop "members" map-get drop
        let a b ms in
            ms list-length for k in
                ms k list-get dup "value" map-get drop dup a >= swap b <= and if
                    st "seen" map-get drop swap "full" map-get drop list-append drop
                else drop end
            end
        end
    end
end
compile-only

# Records an enum clause's pattern in the state (a guarded clause covers
# nothing).
[*, state:any, names:any | kind:any] -> [*]
word __en-seen
    let st names kind in
        kind 1 == if
            ""
            let text in
                names list-length for k in
                    # (a range with a character at an end is several tokens)
                    text names k list-get
                    over ".." string-ends-with? over ".." string-starts-with? or if string-append else nip end
                    text!
                    text "_" string-equal? if st "default" 1 map-set drop
                    else st "seen" map-get drop text list-append drop st text __en-covered end
                end
            end
        end
    end
end
compile-only

# The members of the state's type no clause has, as one text ("" for
# none, or when there is a [_] clause).
[* | state:any] -> [* | names:any]
word __en-missing
    let st in
        st "default" map-get drop if "" ret end
        "enum.type:" st "type" map-get drop string-append ct-store-get drop
        "members" map-get drop list-new
        let ms out in
            ms list-length for k in
                ms k list-get
                let m in
                    st "seen" map-get drop m "full" map-get drop list-contains? not if
                        out m "name" map-get drop list-append drop
                    end
                end
            end
            out ", " string-join
        end
    end
end
compile-only

# Warns about the members a finished match has no clause for, once for a
# match (an inline word's is read again at each use).
[* | state:any] -> [*]
word __en-check-end
    "enum.warned" list-new ct-store-get-or
    let st warned in
        st __en-missing
        let miss in
            miss string-length 0 > and-if warned st "at" map-get drop list-contains? not end if
                "enum.warned" warned st "at" map-get drop list-append ct-store-set
                "match on " st "type" map-get drop __en-shown string-append
                " (line " string-append st "line" map-get drop int>string string-append
                ") has no clause for " string-append miss string-append
                " and no [_] clause" string-append ct-parser-warning
            end
        end
    end
end
compile-only

# A state for a match on type, at its `match` (tok) and the current depth.
[*, form:any, type:any | tok:any] -> [* | state:any]
word __en-new-state
    let form type tok in
        map-new
        "type" type map-set
        "form" form map-set
        "seen" list-new map-set
        "default" 0 map-set
        "line" tok token-line map-set
        "path" tok token-origin source-origin-path map-set
        "at" tok token-origin dup source-origin-path swap source-origin-start int>string
        ":" swap string-append string-append map-set
        "base" ct-control-depth map-set
    end
end
compile-only

# A match on an enum starts: its state, with the first clause seen.
[*, tok:any | type:any] -> [*]
word __en-enum-open
    "enum" swap rot __en-new-state
    dup "base" map-get drop 1 + "depth" swap map-set
    dup 1 __en-scan __en-seen
    __en-push-state
end
compile-only

# ---------------------------------------------------------------------------
#  Compiling a match on a variant
# ---------------------------------------------------------------------------
# match [Shape.circle r] => A [Shape.rect w h] => B end is compiled as
#   let M in M @ match
#     [Shape.circle.tag] => M Shape.circle.r@ let r in A end
#     [Shape.rect.tag] => M Shape.rect.w@ M Shape.rect.h@ let w h in B end
#   end end
# (M a fresh name): the `match` hook writes the first clause, the clause
# hook each next one at the match's depth (closing the clause's let first)
# and the end.  A clause that binds no field has no let.

# The case of the state's variant whose full name is lexeme, or nil.
[*, st:any | lexeme:any] -> [* | case:any]
word __en-case
    let st lx in
        "enum.type:" st "type" map-get drop string-append ct-store-get drop "members" map-get drop
        let ms in
            ms list-length for k in
                ms k list-get dup "full" map-get drop lx string-equal? if ret end drop
            end
        end
        nil
    end
end
compile-only

# A clause of cases without fields' names, `[C1 | C2 ...]`: `[C1.tag | C2.tag ...]`.
[*, st:any | pat:any] -> [* | text:any]
word __en-vcases
    "["
    let st pat out in
        pat list-length for k in
            pat k list-get
            let tok in
                k 2 % 1 == if
                    tok token-lexeme "|" string-equal? not if
                        "a clause of a match on a variant with alternatives names only cases: '"
                        tok token-lexeme string-append "' is not |" string-append tok __en-err
                    end
                    out " | " string-append out!
                else
                    st tok token-lexeme __en-case
                    dup nil? if
                        drop st "type" map-get drop __en-shown " has no case '" string-append tok __en-shown-type string-append
                        "'" string-append tok __en-err
                    end
                    let c in
                        st "seen" map-get drop c "full" map-get drop list-append drop
                        out c "full" map-get drop string-append ".tag" string-append out!
                    end
                end
            end
        end
        out "] =>" string-append
    end
end
compile-only

# A clause of one case and the names of all its fields or none: `[C.tag] =>`,
# then the fields read into a let of those names (`_` skips one).
[*, st:any, ct:any, c:any | pat:any] -> [* | text:any]
word __en-vbind
    "" "" list-new
    let st ct c pat pro names used in
        st "seen" map-get drop c "full" map-get drop list-append drop
        c "fields" map-get drop
        let fs in
            pat list-length 1 - dup 0 > swap fs list-length != and if
                c "full" map-get drop __en-shown " has " string-append fs list-length int>string string-append
                " field(s)" string-append
                fs list-length for k in
                    k 0 == if ": " else " " end string-append fs k list-get "name" map-get drop string-append
                end
                "; a clause names all of them or none" string-append ct __en-err
            end
            pat list-length 1 - for k in
                pat k 1 + list-get
                let b in
                    b token-lexeme
                    let s in
                        s "_" string-equal? not if
                            s identifier? not if
                                "a clause names a field with an identifier or _, not '" s string-append
                                "'" string-append b __en-err
                            end
                            used s list-contains? if "the name '" s string-append "' is in the clause twice" string-append b __en-err end
                            used s list-append drop
                            fs k list-get
                            let f in
                                pro st "local" map-get drop string-append " " string-append
                                c "full" map-get drop string-append "." string-append
                                f "name" map-get drop string-append "@ " string-append pro!
                                names " " string-append s string-append
                                f "kind" map-get drop
                                dup string-length 0 > if ":" swap string-append string-append else drop end
                                names!
                            end
                        end
                    end
                end
            end
        end
        "[" c "full" map-get drop string-append ".tag] =>" string-append
        names string-length 0 > if
            st "let" 1 map-set drop
            " " string-append pro string-append "let" string-append names string-append " in" string-append
        end
    end
end
compile-only

# Reads the pattern of a clause of a match on a variant after its `[`
# (tok), and the `=>`: the text of the clause of the match on the tag
# that stands for it.  The state records the cases, a [_] clause and
# whether the clause opens a let.
[*, st:any | tok:any] -> [* | text:any]
word __en-vclause
    let st tok in
        st "default" map-get drop if "a match's [_] clause must be its last" tok __en-err end
        "]" ct-parser-collect-until not if drop "a clause's pattern has no ]" tok __en-err end
        ct-parser-eof? if drop "a clause's pattern has no => after it" tok __en-err end
        ct-parser-consume
        let pat arrow in
            arrow token-lexeme "=>" string-equal? not if
                arrow token-lexeme "when" string-equal? if
                    "a clause of a match on a variant takes no when guard" arrow __en-err
                end
                "expected => after a clause's pattern, not '" arrow token-lexeme string-append "'" string-append
                arrow __en-err
            end
            pat list-empty? if "a clause's pattern is empty" tok __en-err end
            st "let" 0 map-set drop
            pat 0 list-get
            let ct in
                ct token-lexeme "_" string-equal? if
                    pat list-length 1 > if "a [_] clause has nothing after its _" ct __en-err end
                    st "default" 1 map-set drop
                    "[*] =>" ret
                end
                pat list-length 1 > and-if pat 1 list-get token-lexeme "|" string-equal? end if
                    st pat __en-vcases ret
                end
                st ct token-lexeme __en-case
                dup nil? if
                    drop st "type" map-get drop __en-shown " has no case '" string-append ct __en-shown-type string-append
                    "'" string-append ct __en-err
                end
                st ct rot pat __en-vbind
            end
        end
    end
end
compile-only

# The depth of the clause's body: the match's, its let and the match on
# the tag, and the clause's let.
[* | st:a] -> [* | st:a]
word __en-vdepth
    dup "base" map-get drop 2 + over "let" map-get drop + "depth" swap map-set
end
compile-only

# A match on a variant starts at its `match` (tok, consumed): the first
# clause read and its text written.
[*, tok:any | type:any] -> [*]
word __en-variant-open
    over "variant" -rot __en-new-state
    "local" "variant_match" gensym map-set
    "skip" 0 map-set "skip[" 0 map-set
    ct-parser-consume
    let tok st br in
        st br __en-vclause
        st __en-vdepth __en-push-state
        "let " st "local" map-get drop string-append " in " string-append
        st "local" map-get drop string-append " @ match " string-append swap string-append
        tok swap __en-syntax emit
    end
end
compile-only

# The clause hook in a match on a variant: a clause's `[` (the next
# clause written, after the end of the last one's let) or the match's end.
# The `end` and `[` it writes come back to it first: "skip" and "skip["
# count them.
[*, st:any | tok:any] -> [* | handled:any]
word __en-variant-step
    let st tok in
        tok token-lexeme "end" string-equal? if
            st "skip" map-get drop 0 > if
                st "skip" st "skip" map-get drop 1 - map-set __en-set-state 0 ret
            end
            st "depth" map-get drop ct-control-depth == not if 0 ret end
            st __en-check-end __en-pop-state
            st "let" map-get drop if "end end end" else "end end" end
            tok swap __en-syntax emit 1 ret
        end
        st "skip[" map-get drop 0 > if
            st "skip[" st "skip[" map-get drop 1 - map-set __en-set-state 0 ret
        end
        st "depth" map-get drop ct-control-depth == not if 0 ret end
        0 __en-scan nip 0 == if 0 ret end
        st "let" map-get drop
        let open in
            st tok __en-vclause
            open if "end " swap string-append st "skip" 1 map-set drop end
            st "skip[" 1 map-set drop
            st __en-vdepth __en-set-state
            tok swap __en-syntax emit
        end
        1
    end
end
compile-only

# At `match`: a match whose first clause names a member of a type is
# checked (an enum's) or compiled (a variant's).
[* | token:any] -> [* | handled:any]
word _en-at-match
    0 ct-parser-peek dup nil? if 2drop 0 ret end
    token-lexeme "[" string-equal? not if drop 0 ret end
    1 ct-parser-peek dup nil? if 2drop 0 ret end
    "enum.case:" swap token-lexeme string-append ct-store-get not if 2drop 0 ret end
    dup "enum.type:" swap string-append ct-store-get drop "form" map-get drop
    let tok type form in
        form "enum" string-equal? if tok type __en-enum-open 0 ret end
        form "variant" string-equal? if tok type __en-variant-open 1 ret end
    end
    0
end
compile-only

# Whether the token is not the match's: of the body of an inline word used
# in a clause, read where that word is written (in another file, or on a
# line before the match) with its blocks' depths counted from its start.
[*, state:any | tok:any] -> [* | bool]
word __en-elsewhere?
    let st tok in
        tok token-origin source-origin-path st "path" map-get drop string-equal? not if 1 ret end
        # (lines only: a macro's tokens have the line of its use, and
        # columns of their own)
        tok token-line st "line" map-get drop <
    end
end
compile-only

# Inside a checked or compiled match: a clause's `[` and the match's
# `end` at its depth.
[* | token:any] -> [* | handled:any]
word _en-at-clause
    # (most are no match's: this comes first)
    __en-states dup list-empty? if 2drop 0 ret end
    let tok sts in
        sts list-last
        let st in
            st tok __en-elsewhere? if 0 ret end
            st "form" map-get drop "variant" string-equal? if st tok __en-variant-step ret end
            st "depth" map-get drop ct-control-depth == not if 0 ret end
            tok token-lexeme "end" string-equal? if
                st __en-check-end __en-pop-state 0 ret
            end
            st 0 __en-scan
            dup 0 == if 2drop drop 0 ret end
            __en-seen
            st __en-set-state
        end
    end
    0
end
compile-only

[*] -> [*]
word __en-hooks-on
    "enum" ct-lang-exists? not if
        "enum" ct-lang-create drop
        "enum" "_en-at-match" ct-lang-add-token-hook list-new "match" list-append ct-lang-set-token-hook-words drop
        "enum" "_en-at-clause" ct-lang-add-token-hook
        list-new "[" list-append "end" list-append ct-lang-set-token-hook-words drop
        "enum" ct-lang-activate drop
    end
end
compile-only

# ---------------------------------------------------------------------------
#  enum
# ---------------------------------------------------------------------------

# A side of an effect: "[*, a:int | b:ptr]".
[* | items:any] -> [* | text:any]
word __en-side
    "[*"
    let items out in
        items list-length for k in
            out k 1 + items list-length == if " | " else ", " end string-append items k list-get string-append out!
        end
        out "]" string-append
    end
end
compile-only

# Gives a generated word its effect, with kinds: the two lists' items are
# written NAME:KIND.
[*, word:any, inputs:any | outputs:any] -> [*]
word __en-kinds
    >r __en-side " -> " string-append r> __en-side string-append ct-definition-set-kinds drop
end
compile-only

# The effects of the words every type of the form has.
[*, name:any | form:any] -> [*]
word __en-words
    over ":" swap string-append
    let name form of in
        form "variant" string-equal? if
            name ".tag" string-append list-new "s" of string-append list-append list-new "tag:int" list-append __en-kinds
            name ".free" string-append list-new "s" of string-append list-append list-new __en-kinds
            ret
        end
        name ".name" string-append list-new "v" of string-append list-append list-new "s:str" list-append __en-kinds
        form "bits" string-equal? if
            name ".all" string-append list-new list-new "v" of string-append list-append __en-kinds
            name ".bit" string-append list-new "i:int" list-append
            list-new "bit" of string-append list-append "s:str" list-append __en-kinds
        end
    end
end
compile-only

# The effects of the words of a variant's case.
[*, name:any | case:any] -> [*]
word __en-case-words
    "s:" 2 pick string-append rot drop
    let c self in
        c "full" map-get drop c "fields" map-get drop list-new
        let full fs items in
            fs list-length for k in
                fs k list-get
                let f in
                    ":" f "kind" map-get drop dup "" string-equal? if drop "any" end string-append
                    let of in
                        items f "name" map-get drop of string-append list-append items!
                        full "." string-append f "name" map-get drop string-append
                        dup "@" string-append list-new self list-append list-new "x" of string-append list-append __en-kinds
                        "!" string-append list-new self list-append "x" of string-append list-append list-new __en-kinds
                    end
                end
            end
            full items list-new self list-append __en-kinds
            full ".at" string-append items "p:ptr" list-append list-new self list-append __en-kinds
        end
    end
end
compile-only

ifdef L2_LIVE_SESSION
# What a type is: its form and its members with their values and fields.
[* | record:any] -> [* | text:any]
word __en-text
    let rec in
        rec "form" map-get drop
        rec "members" map-get drop let ms in
            ms list-length for k in
                ms k list-get let m in
                    " " string-append m "full" map-get drop string-append "=" string-append m "value" map-get drop int>string string-append
                    m "fields" map-get if
                        let fs in
                            fs list-length for f in
                                " " string-append fs f list-get "name" map-get drop string-append
                                ":" string-append fs f list-get "kind" map-get drop string-append
                            end
                        end
                    else drop end
                end
            end
        end
    end
end
compile-only
endif

# Stores the type's record and its members' "enum.case:" keys, declares
# its kind, and turns the match checks on.
[*, name:any | record:any] -> [*]
word __en-record
    let name rec in
        # (a program built with --live gets its files again when they change)
        ifdef L2_LIVE_SESSION
        "enum.type:" name string-append ct-store-get if
            __en-text rec __en-text string-equal? not if
                "live: the type " name __en-shown string-append " has other members now: build the program again" string-append ct-parser-error
            end
        else drop end
        endif
        "enum.type:" name string-append rec ct-store-set
        "enum.types" list-new ct-store-get-or name list-append
        "enum.types" swap ct-store-set
        name rec "form" map-get drop
        dup "variant" string-equal? if drop "pointer" "ptr" else "int" end
        list-new swap list-append ct-kind-define
        rec "members" map-get drop
        let ms in
            ms list-length for k in
                "enum.case:" ms k list-get "full" map-get drop string-append name ct-store-set
                rec "form" map-get drop "variant" string-equal? if name ms k list-get __en-case-words else
                    ms k list-get "full" map-get drop list-new list-new "v:" name string-append list-append __en-kinds
                end
            end
        end
        name rec "form" map-get drop __en-words
    end
    __en-hooks-on
end
compile-only

# The value after this one: one more in an enum, the next bit in bits.
[*, form:any | value:any] -> [* | next:any]
word __en-step
    swap "bits" string-equal? if 2 * else 1 + end
end
compile-only

# A bit a bits type can hold: a power of two from 1 to 2^62.
[* | value:any] -> [* | bool]
word __en-bit?
    dup 0 > over 4611686018427387904 <= and swap dup 1 - band 0 == and
end
compile-only

# The names and values of an enum's or bits' body: a list of maps (name,
# full name, value, token).  An integer after a name sets its value; the
# next name's is one more (an enum's) or the next bit (bits').
[*, form:any, t:any | tokens:any] -> [* | members:any]
word __en-members
    list-new 3 pick "bits" string-equal? if 1 else 0 end 0
    let form t toks out next named in
        toks list-length for k in
            toks k list-get
            let tok in
                tok token-lexeme
                let s in
                    s try-string>int if
                        named not if
                            form " " string-append t __en-shown-type string-append
                            ": a value comes after a name, but '" string-append s string-append
                            "' follows " string-append
                            k 0 == if "the type's name" else "a value" end string-append tok __en-err
                        end
                        form "bits" string-equal? if
                            dup __en-bit? not if
                                "bits " t __en-shown-type string-append ": " string-append s string-append
                                " is not a bit (a power of two from 1 to 2^62)" string-append tok __en-err
                            end
                        end
                        out list-last "value" 2 pick map-set drop
                        form swap __en-step next! 0 named!
                    else
                        drop
                        s __en-name? not s "case" string-equal? or if
                            form " " string-append t __en-shown-type string-append ": '" string-append
                            s string-append "' is not a name (an identifier) or an integer value" string-append
                            tok __en-err
                        end
                        out list-length for j in
                            out j list-get "name" map-get drop s string-equal? if
                                form " " string-append t __en-shown-type string-append ": the name '" string-append
                                s string-append "' is there twice" string-append tok __en-err
                            end
                        end
                        form "bits" string-equal? next __en-bit? not and if
                            "bits " t __en-shown-type string-append ": " string-append s string-append
                            " would be past bit 62, the last a bits type has" string-append tok __en-err
                        end
                        map-new "name" s map-set
                        "full" t token-lexeme "." string-append s string-append map-set
                        "value" next map-set "token" tok map-set
                        out swap list-append drop
                        form next __en-step next! 1 named!
                    end
                end
            end
        end
        out list-empty? if form " " string-append t __en-shown-type string-append " has no names" string-append t __en-err end
        out
    end
end
compile-only

# An error when two members have the same value.
[*, form:any, t:any | members:any] -> [*]
word __en-distinct
    let form t ms in
        ms list-length for k in
            k for j in
                ms j list-get "value" map-get drop ms k list-get "value" map-get drop == if
                    form " " string-append t __en-shown-type string-append ": " string-append
                    ms k list-get "name" map-get drop string-append "'s value " string-append
                    ms k list-get "value" map-get drop int>string string-append " is also " string-append
                    ms j list-get "name" map-get drop string-append "'s" string-append
                    ms k list-get "token" map-get drop __en-err
                end
            end
        end
    end
end
compile-only

# The members without their tokens, as the store keeps them.
[* | members:a] -> [* | members:a]
word __en-plain
    list-new
    let ms out in
        ms list-length for k in
            ms k list-get map-clone "token" map-delete drop out swap list-append drop
        end
        out
    end
end
compile-only

# `const TYPE.NAME VALUE` for each member.
[*, type:any | members:any] -> [* | text:any]
word __en-consts
    ""
    let type ms out in
        ms list-length for k in
            ms k list-get
            let m in
                out "const " string-append m "full" map-get drop string-append " " string-append
                m "value" map-get drop int>string string-append "\n" string-append out!
            end
        end
        out
    end
end
compile-only

# enum NAME MEMBER [VALUE] ... end: the constants NAME.MEMBER, NAME.count
# and NAME.name.
[*] -> [*]
word enum
    "enum" __en-type
    let t in
        t token-lexeme
        let name in
            "enum" t "enum" t __en-body __en-members
            let ms in
                "enum" t ms __en-distinct
                name ms __en-consts
                "const " string-append name string-append ".count " string-append
                ms list-length int>string string-append "\n" string-append
                "word " string-append name string-append ".name\n    match" string-append
                ms list-length for k in
                    ms k list-get
                    let m in
                        " [" string-append m "value" map-get drop int>string string-append "] => " string-append
                        m "name" map-get drop __en-str string-append
                    end
                end
                " [_] => \"\" end\nend\n" string-append
                t swap __en-syntax
                name map-new "form" "enum" map-set "name" name map-set "members" ms __en-plain map-set
                __en-record
                emit
            end
        end
    end
end
immediate
compile-only

# ---------------------------------------------------------------------------
#  bits
# ---------------------------------------------------------------------------

# Writes v (not 0) at dst as 0x and its hexadecimal digits; their count
# with the 0x.
[*, dst:ptr | v:int] -> [* | len:int]
word _bits-hex
    0 over
    let dst v k t in
        while t do t 4 shr t! 1 k+! end
        dst '0' u8! dst 1 + 'x' u8!
        k for i in
            dst k 1 + i - + v i 4 * shr 15 band hex_char u8!
        end
        k 2 +
    end
end

# The text of the bit set v, written in buf: the names of its bits joined
# with `|` (fn, [* | i:int] -> [*, bit:any, addr:ptr | len:int], gives the i-th bit and its
# name, for i below count), then any other bits as one hexadecimal number;
# "0" for 0.
[*, v:any, buf:ptr, fn:any | count:int] -> [*, addr:ptr | len:int]
word _bits-name
    0
    let v buf fn count n in
        count for i in
            i fn call
            let bit a l in
                v bit band if
                    n if buf n + '|' u8! 1 n+! end
                    buf n + a l memcpy 2drop
                    l n+!
                    v bit bnot band v!
                end
            end
        end
        v if
            n if buf n + '|' u8! 1 n+! end
            buf n + v _bits-hex n+!
        end
        n 0 == if buf '0' u8! 1 n! end
        buf n
    end
end

# bits NAME MEMBER [BIT] ... end: the constants NAME.MEMBER (1, 2, 4, ...),
# NAME.all, NAME.count, NAME.bit and NAME.name.
[*] -> [*]
word bits
    "bits" __en-type
    let t in
        t token-lexeme
        let name in
            "bits" t "bits" t __en-body __en-members
            0 0
            let ms all room in
                "bits" t ms __en-distinct
                ms list-length for k in
                    ms k list-get
                    let m in
                        all m "value" map-get drop bor all!
                        room m "name" map-get drop string-utf8-length + 1 + room!
                    end
                end
                name ms __en-consts
                "const " string-append name string-append ".all " string-append all int>string string-append
                "\nconst " string-append name string-append ".count " string-append
                ms list-length int>string string-append
                "\nsized_global " string-append name string-append ".name.buf " string-append
                room 19 + int>string string-append
                "\nword " string-append name string-append ".bit\n    match" string-append
                ms list-length for k in
                    ms k list-get
                    let m in
                        " [" string-append k int>string string-append "] => " string-append
                        m "value" map-get drop int>string string-append " as " string-append name string-append
                        " " string-append m "name" map-get drop __en-str string-append
                    end
                end
                " [_] => 0 \"\" end\nend\nword " string-append name string-append ".name " string-append
                name string-append ".name.buf &" string-append name string-append ".bit " string-append
                ms list-length int>string string-append " _bits-name end\n" string-append
                t swap __en-syntax
                name map-new "form" "bits" map-set "name" name map-set "members" ms __en-plain map-set
                "ops" "bor band bxor" " " string-split map-set
                __en-record
                emit
            end
        end
    end
end
immediate
compile-only

# ---------------------------------------------------------------------------
#  variant
# ---------------------------------------------------------------------------

# Stops the compile with "variant T: message" at tok.
[*, t:any, message:any | tok:any] -> [*]
word __en-verr
    >r swap "variant " swap __en-shown-type string-append ": " string-append swap string-append r> __en-err
end
compile-only

# A field of case c: `name` or `name:kind` (a one-cell kind), a name the
# case's fields do not have yet.
[*, t:any, c:any, tok:any | fields:any] -> [* | field:any]
word __en-field
    let t c tok fs in
        tok token-lexeme ":" string-split
        let parts in
            parts list-length 2 > parts 0 list-get identifier? not or
            parts list-length 2 == if parts 1 list-get identifier? not or end
            if
                t "the field '" tok token-lexeme string-append "' of case " string-append c string-append
                " is not a name or name:kind" string-append tok __en-verr
            end
            parts list-length 2 == if parts 1 list-get else "" end
            let kind in
                kind "str" string-equal? if
                    t "a field is one cell, and a str takes two: make it a ptr field and an int field" tok __en-verr
                end
                " i8 u8 i16 u16 i32 u32 i64 u64 f32 f64 " " " kind string-append " " string-append string-contains?
                and-if kind ct-kind-info nil? end if
                    t "'" kind string-append "' is a type of a struct's field, not a kind; a variant's field is a cell: write " string-append
                    parts 0 list-get string-append kind "f" string-starts-with? if ":float" else ":int" end string-append tok __en-verr
                end
                fs list-length for k in
                    fs k list-get "name" map-get drop parts 0 list-get string-equal? if
                        t "case " c string-append " has the field '" string-append parts 0 list-get string-append
                        "' twice" string-append
                        # (`w int h int`, as a struct's fields are written)
                        " int ptr float bool char str " " " tok token-lexeme string-append " " string-append string-contains? if
                            " (a field's kind is written after a colon: " string-append fs fs list-length 1 - list-get "name" map-get drop string-append
                            ":" string-append tok token-lexeme string-append ")" string-append
                        end
                        tok __en-verr
                    end
                end
                map-new "name" parts 0 list-get map-set "kind" kind map-set
            end
        end
    end
end
compile-only

# The cases of a variant's body: a list of maps (name, full name, value:
# the tag, fields: maps of name and kind).
[*, t:any | tokens:any] -> [* | cases:any]
word __en-cases
    0 list-new
    let t toks i out in
        toks list-empty? if "variant " t __en-shown-type string-append " has no cases" string-append t __en-err end
        toks 0 list-get token-lexeme "case" string-equal? not if
            t "'" toks 0 list-get token-lexeme string-append "' comes before the first case" string-append
            toks 0 list-get __en-verr
        end
        while i toks list-length < do
            i 1 + toks list-length >= if t "a case needs a name" toks i list-get __en-verr end
            toks i 1 + list-get
            let nt in
                nt token-lexeme
                let s in
                    s identifier? not s "case" string-equal? or if
                        t "a case's name is an identifier, not '" s string-append "'" string-append nt __en-verr
                    end
                    out list-length for k in
                        out k list-get "name" map-get drop s string-equal? if
                            t "the case '" s string-append "' is there twice" string-append nt __en-verr
                        end
                    end
                    list-new
                    let fs in
                        2 i+!
                        while i toks list-length < and-if toks i list-get token-lexeme "case" string-equal? not end do
                            fs t s toks i list-get fs __en-field list-append drop
                            1 i+!
                        end
                        map-new "name" s map-set
                        "full" t token-lexeme "." string-append s string-append map-set
                        "value" out list-length map-set "fields" fs map-set
                        out swap list-append drop
                    end
                end
            end
        end
        out
    end
end
compile-only

# A case's words: its tag and size, NAME.CASE.at, NAME.CASE and the
# fields' @ and !.
[*, type:any | case:any] -> [* | text:any]
word __en-vcase-text
    ""
    let type c out in
        c "full" map-get drop c "value" map-get drop int>string c "fields" map-get drop
        let full tag fs in
            out "const " string-append full string-append ".tag " string-append tag string-append
            "\nconst " string-append full string-append ".size " string-append
            fs list-length 1 + 8 * int>string string-append
            "\nword " string-append full string-append ".at" string-append
            fs list-length 0 == if
                " dup " string-append tag string-append " ! end" string-append
            else
                " let" string-append
                fs list-length for k in " v" string-append k int>string string-append end
                " p in p " string-append tag string-append " !" string-append
                fs list-length for k in
                    " p " string-append k 1 + 8 * int>string string-append " + v" string-append
                    k int>string string-append " !" string-append
                end
                " p end end" string-append
            end
            "\nword " string-append full string-append " " string-append full string-append
            ".size halloc " string-append full string-append ".at end\n" string-append
            fs list-length for k in
                fs k list-get "name" map-get drop k 1 + 8 * int>string
                let fname off in
                    "word " string-append full string-append "." string-append fname string-append "@ " string-append
                    off string-append " + @ end\nword " string-append full string-append "." string-append
                    fname string-append "! swap " string-append off string-append " + swap ! end\n" string-append
                end
            end
        end
    end
end
compile-only

# The fields of a variant's record, for ct-struct-record: CASE.FIELD, a cell
# of the field's kind.
[* | cases:any] -> [* | fields:any]
word __en-vfields
    let cs in
        list-new
        cs list-length for i in
            cs i list-get dup "name" map-get drop swap "fields" map-get drop
            let cname fs in
                fs list-length for k in
                    fs k list-get dup "name" map-get drop swap "kind" map-get drop
                    let fname kind in
                        map-new "name" cname "." string-append fname string-append map-set
                        "offset" k 1 + 8 * map-set
                        "type" kind string-length 0 == if "i64" else
                            kind ct-kind-info dup nil? if drop kind else
                                "form" map-get drop "pointer" string-equal? if kind "*" string-append else kind end
                            end
                        end map-set
                        list-append
                    end
                end
            end
        end
    end
end
compile-only

# variant NAME case CASE FIELD ... case ... end: a pointer to a record of a
# tag and the case's fields; NAME.CASE (allocating), NAME.CASE.at,
# NAME.CASE.tag, NAME.CASE.size, NAME.tag, NAME.size, NAME.count,
# NAME.free and the fields' NAME.CASE.FIELD@ and NAME.CASE.FIELD!.
[*] -> [*]
word variant
    "variant" __en-type
    let t in
        t token-lexeme
        let name in
            t "variant" t __en-body __en-cases
            0
            let cs most in
                cs list-length for k in
                    cs k list-get "fields" map-get drop list-length most max most!
                end
                "const " name string-append ".count " string-append cs list-length int>string string-append
                "\nconst " string-append name string-append ".size " string-append
                most 1 + 8 * int>string string-append
                "\nword " string-append name string-append ".tag @ end\nword " string-append
                name string-append ".free hfree end\n" string-append
                cs list-length for k in name cs k list-get __en-vcase-text string-append end
                t swap __en-syntax
                name map-new "form" "variant" map-set "name" name map-set "members" cs map-set
                __en-record
                name most 1 + 8 * cs __en-vfields ct-struct-record
                emit
            end
        end
    end
end
immediate
compile-only

# They define the name after them, and ct-parser-collect-definitions takes them
# as they are.
[*] -> [*]
word __en-forms
    "enum NAME end" ct-parser-register-definition-form
    "bits NAME end" ct-parser-register-definition-form
    "variant NAME end" ct-parser-register-definition-form
end
compile-only
compile-time __en-forms
