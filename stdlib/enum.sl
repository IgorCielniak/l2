# Enums, written as compile-time code.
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
# Every form records itself in ct_store.sl's store, for tools and the kinds:
#   "enum.types"          the type names, in the order they were declared
#   "enum.type:NAME"      a map: form ("enum"), name, members (a list of maps:
#                         name, the full name, value)
#   "enum.case:FULLNAME"  the type a member belongs to (Color.red -> Color)
# Color is to be a kind of its own, distinct from int, once kinds exist.

import stdlib.sl
import ct_store.sl

# ---------------------------------------------------------------------------
#  Shared helpers
# ---------------------------------------------------------------------------

#__en-err [*, message | token] -> [*]
# Stops the compile with message, at the token.
word __en-err
    dup token-line swap token-column ct-parser-error-at
end
compile-only

#__en-name? [* | text] -> [* | flag]
# An identifier (letters, digits and `_`, not a digit first), as const takes.
word __en-name?
    identifier?
end
compile-only

#__en-syntax [*, template | text] -> [* | syntax]
# The text's tokens, each made from the template token, so what they define
# is located at the declaration.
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

#__en-str [* | text] -> [* | literal]
# text as a string literal (names are identifiers: no quote or backslash).
word __en-str
    "\"" swap string-append "\"" string-append
end
compile-only

#__en-type [* | form] -> [* | token]
# The type's name after enum, variant or bits: an identifier no form has
# taken yet.
word __en-type
    let form in
        ct-parser-eof? if form " needs a name" string-append ct-parser-error end
        ct-parser-consume
        let t in
            t token-lexeme
            let n in
                n __en-name? not n "end" string-equal? or if
                    form " needs a name, an identifier: '" string-append n string-append
                    "' is not one" string-append t __en-err
                end
                "enum.type:" n string-append ct-store-has? if
                    form " " string-append n string-append
                    ": the name is already an enum, variant or bits type" string-append t __en-err
                end
            end
            t
        end
    end
end
compile-only

#__en-body [*, form | t] -> [* | tokens]
# The tokens after the type's name up to its end (consumed); a word that
# starts a definition or form before it is an error.
word __en-body
    let form t in
        "end" ct-parser-collect-until
        let toks found in
            toks list-length for k in
                toks k list-get
                let tok in
                    "word :asm macro const struct cstruct cunion enum variant bits import global sized_global"
                    " " string-split tok token-lexeme list-contains? if
                        form " " string-append t token-lexeme string-append " has no end before '" string-append
                        tok token-lexeme string-append "'" string-append tok __en-err
                    end
                end
            end
            found not if
                form " " string-append t token-lexeme string-append " has no end" string-append t __en-err
            end
            toks
        end
    end
end
compile-only

# ---------------------------------------------------------------------------
#  Checking a match on an enum
# ---------------------------------------------------------------------------
# A token hook (pack "enum", on once a type is declared) looks at each
# `match`: when its first clause names a member, a state for the match is
# pushed on the store's "enum.matches" list and a second hook (pack
# "enum-match", on only while a state is open) reads the clauses' patterns at
# the match's depth and checks them at its end.

#__en-scan [* | off] -> [*, names | kind]
# The pattern of a clause from the token at offset off on (just after its
# `[`): the names in it (without `|`), and 1 for a clause (`] =>` after
# it), 2 for a guarded one (`] when`), 0 when it is not a clause.
word __en-scan
    list-new
    let off names in
        while off ct-parser-peek dup nil? if drop names 0 ret end
            token-lexeme dup "]" string-equal? not do
            dup "|" string-equal? if drop else names swap list-append drop end
            off 1 + off!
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

#__en-states [*] -> [* | list]
word __en-states
    "enum.matches" list-new ct-store-get-or
end
compile-only

#__en-push-state [* | state] -> [*]
word __en-push-state
    __en-states swap list-append "enum.matches" swap ct-store-set
    "enum-match" ct-lang-activate drop
end
compile-only

#__en-pop-state [*] -> [*]
word __en-pop-state
    __en-states list-pop 2drop
    dup list-empty? if "enum-match" ct-lang-deactivate drop end
    "enum.matches" swap ct-store-set
end
compile-only

#__en-set-state [* | state] -> [*]
# Replaces the innermost state.
word __en-set-state
    __en-states list-pop 2drop swap list-append "enum.matches" swap ct-store-set
end
compile-only

#__en-seen [*, state, names | kind] -> [*]
# Records an enum clause's pattern in the state (a guarded clause covers
# nothing).
word __en-seen
    let st names kind in
        kind 1 == if
            names list-length for k in
                names k list-get
                dup "_" string-equal? if drop st "default" 1 map-set drop
                else st "seen" map-get drop swap list-append drop end
            end
        end
    end
end
compile-only

#__en-missing [* | state] -> [* | names]
# The members of the state's type no clause has, as one text ("" for
# none, or when there is a [_] clause).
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

#__en-check-end [* | state] -> [*]
# Warns about the members a finished match has no clause for.
word __en-check-end
    let st in
        st __en-missing
        let miss in
            miss string-length 0 > if
                "match on " st "type" map-get drop string-append
                " (line " string-append st "line" map-get drop int>string string-append
                ") has no clause for " string-append miss string-append
                " and no [_] clause" string-append ct-parser-warning
            end
        end
    end
end
compile-only

#__en-new-state [*, form | type] -> [* | state]
# A state for a match on type, at the current depth.
word __en-new-state
    map-new
    "type" rot map-set
    "form" rot map-set
    "seen" list-new map-set
    "default" 0 map-set
    "line" ct-parser-current token-line map-set
    "base" ct-control-depth map-set
end
compile-only

#__en-enum-open [* | type] -> [*]
# A match on an enum starts: its state, with the first clause seen.
word __en-enum-open
    "enum" swap __en-new-state
    dup "base" map-get drop 1 + "depth" swap map-set
    dup 1 __en-scan __en-seen
    __en-push-state
end
compile-only

#_enum-match-hook [* | token] -> [* | handled]
# At `match`: a match whose first clause names a member of a type is
# checked (an enum's) or compiled (a variant's).
word _enum-match-hook
    token-lexeme "match" string-equal? not if 0 ret end
    0 ct-parser-peek dup nil? if drop 0 ret end
    token-lexeme "[" string-equal? not if 0 ret end
    1 ct-parser-peek dup nil? if drop 0 ret end
    "enum.case:" swap token-lexeme string-append ct-store-get not if drop 0 ret end
    dup "enum.type:" swap string-append ct-store-get drop "form" map-get drop
    let type form in
        form "enum" string-equal? if type __en-enum-open 0 ret end
    end
    0
end
compile-only

#_enum-clause-hook [* | token] -> [* | handled]
# Inside a checked match: a clause's `[` and the match's `end` at its depth.
word _enum-clause-hook
    token-lexeme
    let lx in
        lx "[" string-equal? lx "end" string-equal? or not if 0 ret end
        __en-states list-last
        let st in
            st "depth" map-get drop ct-control-depth == not if 0 ret end
            lx "end" string-equal? if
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

#__en-hooks-on [*] -> [*]
word __en-hooks-on
    "enum" ct-lang-exists? not if
        "enum" ct-lang-create drop
        "enum" "_enum-match-hook" ct-lang-add-token-hook drop
        "enum-match" ct-lang-create drop
        "enum-match" "_enum-clause-hook" ct-lang-add-token-hook drop
        "enum" ct-lang-activate drop
    end
end
compile-only

# ---------------------------------------------------------------------------
#  enum
# ---------------------------------------------------------------------------

#__en-record [*, name | record] -> [*]
# Stores the type's record and its members' "enum.case:" keys, and turns
# the match checks on.
word __en-record
    let name rec in
        "enum.type:" name string-append rec ct-store-set
        "enum.types" list-new ct-store-get-or name list-append
        "enum.types" swap ct-store-set
        rec "members" map-get drop
        let ms in
            ms list-length for k in
                "enum.case:" ms k list-get "full" map-get drop string-append name ct-store-set
            end
        end
    end
    __en-hooks-on
end
compile-only

#__en-members [*, form, t | tokens] -> [* | members]
# The names and values of an enum's body: a list of maps (name, full name,
# value, token).  An integer after a name sets its value; the next name's
# is one more.
word __en-members
    list-new 0 0
    let form t toks out next named in
        toks list-length for k in
            toks k list-get
            let tok in
                tok token-lexeme
                let s in
                    s try-string>int if
                        named not if
                            form " " string-append t token-lexeme string-append
                            ": a value comes after a name, but '" string-append s string-append
                            "' follows " string-append
                            k 0 == if "the type's name" else "a value" end string-append tok __en-err
                        end
                        out list-last "value" 2 pick map-set drop
                        1 + next! 0 named!
                    else
                        drop
                        s __en-name? not s "case" string-equal? or if
                            form " " string-append t token-lexeme string-append ": '" string-append
                            s string-append "' is not a name (an identifier) or an integer value" string-append
                            tok __en-err
                        end
                        out list-length for j in
                            out j list-get "name" map-get drop s string-equal? if
                                form " " string-append t token-lexeme string-append ": the name '" string-append
                                s string-append "' is there twice" string-append tok __en-err
                            end
                        end
                        map-new "name" s map-set
                        "full" t token-lexeme "." string-append s string-append map-set
                        "value" next map-set "token" tok map-set
                        out swap list-append drop
                        next 1 + next! 1 named!
                    end
                end
            end
        end
        out list-empty? if form " " string-append t token-lexeme string-append " has no names" string-append t __en-err end
        out
    end
end
compile-only

#__en-distinct [*, form, t | members] -> [*]
# An error when two members have the same value.
word __en-distinct
    let form t ms in
        ms list-length for k in
            k for j in
                ms j list-get "value" map-get drop ms k list-get "value" map-get drop == if
                    form " " string-append t token-lexeme string-append ": " string-append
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

#__en-plain [* | members] -> [* | members]
# The members without their tokens, as the store keeps them.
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

#__en-consts [*, type | members] -> [* | text]
# `const TYPE.NAME VALUE` for each member.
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

#enum [*] -> [*]
# enum NAME MEMBER [VALUE] ... end: the constants NAME.MEMBER, NAME.count
# and NAME.name.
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
