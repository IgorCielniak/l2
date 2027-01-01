# Match, in compile-time code and in programs.

# ---- match in compile-time code
#
# A match tests the input that follows: the first clause whose pattern
# fits the next values (a token, or a quotation as Syntax) takes them, and
# its $NAME bindings are in force in its body.  A pattern is its elements
# (MatchElem), a clause its alternatives (ClausePat).

var ct-bind-n                   # the bindings in force,
var ct-save-n                   # the clauses entered,
var mi-n                        # the values the match read and
var mi-done                     # whether the input ended there,
var mt-floor                    # the first binding the pattern sees,
var cg-mdepth                   # the matches the body being
var cg-mtop                     # loop), whether a [ may start a
var cg-npat                     # clause, a pattern's tokens
var in-rword                    # a word's body is compiled into
var ct-taint                    # the program; it uses a
var taint-name                  # compile-only word (the first:
var taint-len                   # its name, file and line)
var taint-file
var taint-line
var taint-col
var lexscan
var qerr
var tl-op
var cimp-a                      # the last cimport's declarations: their
var cimp-e                      # text (start, end), its line's start in
var cimp-ls                     # its file, and the file
var cimp-f
var cimp-tab                    # each cimport's (CImport)
var cimp-n
var ains-tab                    # the prefixes an import's alias put in its
var ains-n                      # text (Text)        # the top-level form is compile-time code's op
var mb-live                     # a macro's body being read: its depth + 1         # the error is a quotation's (the parse goes on)      # the file read ahead for its strings
table ct-cstack 0x4000000       # the compile-time words running (entries)
var rec-term                    # the retry limit a recovery reached (0: none)
table ct-locs 0x4000000         # places of built-ins' calls in compiled
                                # compile-time code (CtPlace)
var ct-nlocs
var ct-op-loc                   # the built-in running: its place (0: none)
var ct-cfloor                   # the words of ct-cstack the stack note shows
                                # from (handlers run on their own)
var pend-n                      # an error being dispatched to handlers,
var pend-term                   # as printed (pend-buf), and whether
table pend-buf 0x4000000        # the dispatch is terminal
var cs-n                        # frames in ct-cstack: a word's entry, or a
                                # built-in's place (with bit 62)
var rec-done                    # the error was dispatched to handlers
var bi-depth                    # the stack's depth as the built-in running began
var dg-nostack                  # no compile-time stack note for the next error
var dg-xa                       # a note after the context's for the next error (text, length)
var dg-xn
var pr-tok                      # the last priority directive (token, length, line, file)
var pr-len
var pr-line
var pr-file
var dg-fa                       # the block note for the next error, when no block
var dg-fn                       # the parser has open is its (text, length)
var dg-pa                       # the next error's place is in this text, not
var dg-pn                       # a file: its name (alone, without notes)
var rec-f                       # and its place (file, line; 0: the
var rec-ln                      # token's)
table irecs 0x4000000           # each word's first recursive inline call (as a taint)
table lstp 0x4000000            # each list literal open: its line and column
table taints 0x4000000 Taint    # each word's first compile-only word
var ct-pend-n                   # definitions compile-time code made,
table ct-pend 0x4000000         # read at the next top-level form

table ct-binds 0x4000000        # (Binding)
table ct-saves 0x4000000        # (ClauseSave)
table ct-mi 0x4000000           # (MatchInput)
table cg-pat 0x5000000          # address, length

# The input's state (7 cells).
[* | state:LexState] -> [*]
word lex-save
    let m:LexState in
        cur @ m.cur! src-end @ m.end! lineno @ m.line! mdepth @ m.depth!
        tok @ m.tok! tok-len @ m.tok_len! tok-line @ m.tok_line!
    end
end

[* | LexState] -> [*]
word lex-load
    pi-look
    let m:LexState in
        cur m.cur@ ! src-end m.end@ ! lineno m.line@ ! mdepth m.depth@ !
        tok m.tok@ ! tok-len m.tok_len@ ! tok-line m.tok_line@ !
    end
end

global lx-free:LexKept  # the records lex-back gave back, the first 8 bytes of each the next

# The input's state in a record of its own, for one lex-back or lex-drop:
# all a look ahead, or a text read on its own, changes of it.
[*] -> [* | st:LexKept]
word lex-keep
    lx-free@ dup if lx-free over @ ! else drop 80 halloc end
    let m:LexKept in
        m.state.addr lex-save
        tok-count @ m.tokens! mfloor @ m.mfloor! file @ m.file!
        m
    end
end

# The state put back (the tokens read since then are read again), the
# record given back.
[* | st:LexKept] -> [*]
word lex-back
    let m:LexKept in
        tok-count m.tokens@ !
        m lex-back-counted
    end
end

# The same, the tokens read since then counted as read.
[* | st:LexKept] -> [*]
word lex-back-counted
    let m:LexKept in
        m.state.addr lex-load
        mfloor m.mfloor@ ! file m.file@ !
        m lex-drop
    end
end

# The record given back, the input as it is.
[* | st:LexKept] -> [*]
word lex-drop
    let m:LexKept in lx-free@ m.state.cur! m lx-free! end
end

# A clause entered.
[*] -> [* | save:ClauseSave]
word save-push
    ct-saves ct-save-n @ ClauseSave.[]
    ct-save-n ct-save-n @ 1 + !
end

[*] -> [* | ClauseSave]
word save-top ct-saves ct-save-n @ 1 - ClauseSave.[] end

# The innermost clause left, its bindings gone.
[*] -> [*]
word m-leave
    ct-save-n @ 0 > if
        ct-bind-n save-top @ !
        ct-save-n ct-save-n @ 1 - !
    end
end

[*, name-rec:any, kind:int | payload:any] -> [*]
word bind-push
    ct-binds ct-bind-n @ Binding.[]
    let r k v e:Binding in
        r e.name!
        e.value.addr k v val-put
    end
    ct-bind-n ct-bind-n @ 1 + !
end

# The newest binding of the name from floor on (0:
# none).
[*, addr:ptr, n:int | floor:int] -> [* | binding:Binding]
word bind-find
    let a n fl in
        ct-bind-n @
        begin
            1 -
            dup fl < if
                drop 0 ret
            end
            dup ct-binds swap Binding.[]
            dup Binding.name@ str-text a n s= if
                nip ret
            end
            drop
        again
    end
end

# $NAME in code: the name and its macro parameter (-1: none).
[*, addr:ptr | n:int] -> [* | rec:NameUse]
word bind-ref
    NameUse.size ct-alloc
    let a n r:NameUse in
        a n ct-str r.name!
        a n ct-find-param r.param!
        r
    end
end

# The binding's value, else the macro's argument.
[* | rec:any] -> [*, kind:int | payload:any]
word bind-value
    let r:NameUse in
        r.name@ str-text 0 bind-find
        dup 0 != if
            Binding.value.addr val@ ret
        end
        drop
        r.param@ dup 0 >= if
            ct-args @ swap Value.[] val@ ret
        end
        drop
        "compile-time code: an unbound name" r.name@ str-text file @ tok-line @ fail-at
    end
end

# A quotation's text, \` \\ \$ read as the character.
[*, addr:ptr | n:int] -> [* | rec:StrRec]
word quote-text
    ct-tb-n @
    let a n s in
        while n 0 > do
            a u8@ is? ['"' | '\'' | '#'] if
                a n lit-len
                let k in
                    a u8@ '#' != if a k tb-append end
                    k a+! n k - n!
                end
                continue
            end
            a u8@ '\\' == n 1 > and if
                a 1 + u8@
                is? ['`' | '\\' | '$'] if
                    1 a+! -1 n+!
                end
            end
            a u8@ tb-byte
            1 a+! -1 n+!
        end
        s tb-take
    end
end

# The next input value read.
[*] -> [*]
word mi-read
    token
    tok-len @ 0 == if
        mi-done 1 ! ret
    end
    ct-mi mi-n @ MatchInput.[]
    let m:MatchInput in
        tok @ u8@ '`' == and-if bq-tok? end if
            m.value.addr 4 tok @ 1 + tok-len @ 2 - quote-text val-put
        else
            m.value.addr 3 tok-value val-put
        end
        m.after.addr lex-save
    end
    mi-n mi-n @ 1 + !
end

# Input value i.
[* | i:int] -> [*, kind:int, payload:any | bool]
word mi-get
    let i in
        while i mi-n @ >= mi-done @ not and do
            mi-read
        end
        i mi-n @ < if
            ct-mi i MatchInput.[] MatchInput.value.addr val@ 1
        else
            0 0 0
        end
    end
end

# The text as an integer literal.
[*, addr:ptr | n:int] -> [*, value:int | bool]
word text-int
    tok @ tok-len @
    let a n ot otl in
        tok a ! tok-len n !
        parse-number
        tok ot ! tok-len otl !
    end
end

[*, ptr | int] -> [*, float | bool]
word text-float
    tok @ tok-len @
    let a n ot otl in
        tok a ! tok-len n !
        parse-float
        tok ot ! tok-len otl !
    end
end

[*, addr:ptr | n:int] -> [* | bool]
word ident-text?
    let a n in
        n 0 == if
            0 ret
        end
        a u8@ digit-value 10 < if
            0 ret
        end
        n for
            a n + r@ - u8@
            let c in
                c is_alnum? c '_' == or c 0x80 >= or not if
                    0 ret
                end
            end
        end
        1
    end
end

# The text is an integer as a match's constraints read one: a sign, 0x 0b 0o,
# digits with single _ between them, in 64 bits (a text, not a token: nothing
# out of range is an error).
[*, addr:ptr | n:int] -> [* | bool]
word int-lexeme?
    0 0 10 0 1
    let a n i neg base v und in
        n 0 == if 0 ret end
        a u8@ '+' == a u8@ '-' == or if
            a u8@ '-' == neg! 1 i!
        end
        n i - 2 >= and-if a i + u8@ '0' == end if
            a i + 1 + u8@ 32 bor
            dup 'x' == if 16 base! end
            dup 'b' == if 2 base! end
            'o' == if 8 base! end
            base 10 != if 2 i+! end
        end
        i n >= if 0 ret end
        while i n < do
            a i + u8@
            let c in
                c '_' == if
                    und if 0 ret end
                    1 und!
                else
                    c digit-value
                    let d in
                        d base >= if 0 ret end
                        # (past 2**63: no integer)
                        1 62 shl base 2 / / v u-below if 0 ret end
                        v base * d + v!
                        1 63 shl v u-below if 0 ret end
                    end
                    0 und!
                end
            end
            1 i+!
        end
        und if 0 ret end
        neg not v 1 63 shl == and if 0 ret end
        1
    end
end

# [+-]?(D+.D*|.D+)([eE][+-]?D+)?, as a match's constraints read a float.
[*, addr:ptr | n:int] -> [* | bool]
word float-lexeme?
    0
    let a n i in
        n 0 > and-if a u8@ '+' == a u8@ '-' == or end if 1 i! end
        i
        let st in
            while i n < and-if a i + u8@ c-digit? end do 1 i+! end
            i st -
            i n < and-if a i + u8@ '.' == end not if drop 0 ret end
            1 i+!
            i
            let before st2 in
                while i n < and-if a i + u8@ c-digit? end do 1 i+! end
                before 0 == i st2 == and if 0 ret end
            end
        end
        i n < and-if a i + u8@ 32 bor 'e' == end if
            1 i+!
            i n < and-if a i + u8@ is? ['+' | '-'] end if 1 i+! end
            i n < and-if a i + u8@ c-digit? end not if 0 ret end
            while i n < and-if a i + u8@ c-digit? end do 1 i+! end
        end
        i n ==
    end
end

# The lexeme is of constraint c (2 to 8).
[*, addr:ptr, n:int | c:int] -> [* | bool]
word lexeme-kind?
    let a n c in
        c 2 == if
            a n ident-text? ret
        end
        a n int-lexeme?
        a n float-lexeme? over not and
        n 2 >= and-if
            a u8@ '"' == a n + 1 - u8@ '"' == and
        end
        n 3 >= and-if
            a u8@ '\'' == a n + 1 - u8@ '\'' == and
        end
        let int flt str chr in
            c
            match
                [3] => int
                [4] => flt
                [5] => int flt or
                [6] => str
                [7] => chr
                [_] => int flt or str or chr or
            end
        end
    end
end

[*, kind:int, payload:any | c:int] -> [* | bool]
word fits-constraint?
    let k v c in
        c 2 < if
            1 ret
        end
        c 9 == if
            k 4 == ret
        end
        k 3 != if
            0 ret
        end
        v @ str-text c lexeme-kind?
    end
end

# An integer in the range, a character in one of characters.
[*, addr:ptr, n:int | el:MatchElem] -> [* | bool]
word range-fits?
    let a n el:MatchElem in
        el.constraint@ 7 == if
            a u8@ '\'' == if a n text-value else 0 0 end not if drop 0 ret end
            dup el.lo@ >= swap el.hi@ <= and ret
        end
        a n text-int not if
            drop 0 ret
        end
        dup el.lo@ >= swap el.hi@ <= and
    end
end

# The value fits a token, * or a range.
[*, kind:int, payload:any | el:MatchElem] -> [* | bool]
word elem-fits?
    let k v el:MatchElem in
        el.kind@ 1 == if
            1 ret
        end
        k 3 != if
            0 ret
        end
        el.kind@ 0 == if
            v @ str-text el.text@ str-text s= ret
        end
        v @ str-text el range-fits?
    end
end

[* | alt:ClauseAlt] -> [*, elems:MatchElem | n:int]
inline word alt@ dup ClauseAlt.elems@ swap ClauseAlt.count@ end

# Elements ei on fit the input from value vi;
# their bindings are pushed (none when they do not fit).
[*, elems:MatchElem, n:int, ei:int | vi:int] -> [*, end:int | bool]
word match-seq
    let es n ei vi in
        ei n == if
            vi 1 ret
        end
        es ei MatchElem.[]
        let el:MatchElem in
            el.kind@ 3 == if
                es n ei vi el match-group ret
            end
            vi mi-get
            let vk vp ok in
                ok not if
                    0 0 ret
                end
                el.kind@ 2 == if
                    es n ei vi el vk vp match-capture ret
                end
                vk vp el elem-fits? not if
                    0 0 ret
                end
                es n ei 1 + vi 1 + match-seq
            end
        end
    end
end

[*, es:MatchElem, n:int, ei:int, vi:int, el:MatchElem, vk:int | vp:ptr] -> [*, int | bool]
word match-capture
    let es n ei vi el:MatchElem vk vp in
        vk vp el.constraint@ fits-constraint? not if
            0 0 ret
        end
        el.text@ str-text mt-floor @ bind-find
        dup 0 != if
            Binding.value.addr val@ vk vp val-eq? not if
                0 0 ret
            end
            es n ei 1 + vi 1 + match-seq ret
        end
        drop
        ct-bind-n @
        let obn in
            el.text@ vk vp bind-push
            es n ei 1 + vi 1 + match-seq
            dup not if
                ct-bind-n obn !
            end
        end
    end
end

# One turn of a group (after its separator when
# sep?), its bindings pushed, seeing none before; no values is no turn.
[*, el:MatchElem, start:int | sep?:bool] -> [*, end:int | bool]
word group-turn
    let el:MatchElem start sep in
        sep el.sep@ 0 != and if
            start mi-get
            let sk sp ok in
                ok sk 3 == and not if
                    0 0 ret
                end
                sp @ str-text el.sep@ str-text s= not if
                    0 0 ret
                end
            end
            1 start+!
        end
        mt-floor @
        let of in
            mt-floor ct-bind-n @ !
            el.lo@ el.hi@ 0 start match-seq
            mt-floor of !
            let iend ok in
                iend ok iend start != and
            end
        end
    end
end

# The bindings from obn on: their number, then each.
[* | obn:int] -> [* | block:Bindings]
word binds-block
    let obn in
        ct-bind-n @ obn -
        dup Binding.size * Bindings.items.offset + ct-alloc
        let k b:Bindings in
            k b.count!
            ct-binds obn Binding.[] b.items.addr k Binding.size * copy-bytes
            b
        end
    end
end

# The names the elements bind, once each.
[*, list:CtList, elems:MatchElem | n:int] -> [*]
word names-into
    0
    let l es n i in
        while i n < do
            es i MatchElem.[]
            let el:MatchElem in
                el.kind@ 2 == if
                    l 1 el.text@ list-index 0 < if
                        l 1 el.text@ list-push
                    end
                end
                el.kind@ 3 == if
                    l el.lo@ el.hi@ names-into
                end
            end
            1 i+!
        end
    end
end

# One of them is bound already.
[* | names:CtList] -> [* | bool]
word names-clash?
    0
    let l i in
        while i l @ < do
            l i list-at Value.payload@ str-text mt-floor @ bind-find if
                1 ret
            end
            1 i+!
        end
        0
    end
end

# The name's value in a group's turn (nil:
# none).
[*, block:Bindings | name-rec:StrRec] -> [*, kind:int | payload:any]
word block-find
    let b:Bindings nm in
        b.count@ for
            b.count@ r@ - b.items[]
            dup Binding.name@ str-text nm str-text s= if
                Binding.value.addr val@ ret
            end
            drop
        end
        7 0
    end
end

# Each name bound to the list of its values in the
# first count turns.
[*, names:CtList, turns:CtList | count:int] -> [*]
word bind-lists
    0
    let names:CtList its count k in
        while k names.count@ < do
            names k list-at Value.payload@ list-make 0
            let nm l it in
                while it count < do
                    l its it list-at Value.payload@ nm block-find list-push
                    1 it+!
                end
                nm 2 l bind-push
            end
            1 k+!
        end
    end
end

# A repetition group, as many turns as fit,
# then fewer while the rest of the pattern does not fit.
[*, elems:MatchElem, n:int, ei:int, vi:int | el:MatchElem] -> [*, end:int | bool]
word match-group
    let es n ei vi el:MatchElem in
        list-make vi
        let its:CtList pos in
            begin
                ct-bind-n @
                let obn in
                    el pos its.count@ 0 > group-turn
                    let iend ok in
                        ok if
                            its iend obn binds-block list-push
                            iend pos!
                        end
                        ct-bind-n obn !
                        ok
                    end
                end
                not if
                    break
                end
            again
            list-make dup el.lo@ el.hi@ names-into
            its.count@
            let names count in
                begin
                    count el.least@ < if
                        0 0 ret
                    end
                    names names-clash? if
                        0 0 ret
                    end
                    ct-bind-n @
                    let obn in
                        names its count bind-lists
                        count 0 == if
                            vi
                        else
                            its count 1 - list-at Value.kind@
                        end
                        let after in
                            es n ei 1 + after match-seq
                            let e2 ok2 in
                                ok2 if
                                    e2 1 ret
                                end
                            end
                        end
                        ct-bind-n obn !
                    end
                    -1 count+!
                again
            end
        end
    end
end

# A clause's pattern tried on the input, which stays where it
# is; when it fits, the clause is entered: its bindings pushed, the input's
# state after its values kept.
[* | rec:any] -> [* | bool]
word m-try
    flush-direct
    ct-bind-n @ mt-floor @ 0 0 0 ct-saves ct-save-n @ ClauseSave.[]
    let r:ClausePat obn of ok fin i slot:ClauseSave in
        slot.after.addr lex-save
        mi-n 0 ! mi-done 0 !
        while ok not i r.count@ < and do
            ct-bind-n obn ! mt-floor obn !
            r.alts@ i ClauseAlt.[] alt@ 0 0 match-seq
            ok! fin!
            1 i+!
        end
        mt-floor of !
        slot.after.addr lex-load
        ok not if
            ct-bind-n obn !
            0 ret
        end
        obn slot.nbinds!
        fin 0 > if
            ct-mi fin 1 - MatchInput.[] MatchInput.after.addr slot.after.addr LexState.size copy-bytes
        end
        ct-save-n ct-save-n @ 1 + !
        1
    end
end

# [_]'s clause entered.
[*] -> [*]
word m-default
    save-push
    dup ct-bind-n @ ClauseSave.nbinds!
    ClauseSave.after.addr lex-save
end

[*] -> [*]
word m-fail
    flush-direct
    ct-tb-n @ 0 64 ct-alloc
    let s k ls in
        # (the input read is put back: recovery goes on from where it was)
        ls lex-save
        "[match-no-clause] no match clause fits the input (" tb-append
        while k 4 < do
            token
            tok-len @ 0 == if
                break
            end
            k if " " tb-append end
            tok @ u8@ '`' == if "`...`" else tok @ tok-len @ end tb-append
            1 k+!
        end
        k 0 == if "end of input" tb-append end
        ") and there is no '[_]' default" tb-append
        ls lex-load
        s tb-take str-text fail
    end
end

# ---- Compiling a match

# The token into the pattern's tokens.
[* | i:int] -> [*]
word pat-put
    cg-pat swap Text.[]
    dup tok @ Text.at!
    tok-len @ Text.len!
end

[* | i:int] -> [*, addr:ptr | n:int]
word pat-tok cg-pat swap Text.[] dup Text.at@ swap Text.len@ end

# Token j starts where token i ends.
[*, i:int | j:int] -> [* | bool]
word adjacent?
    swap pat-tok + swap pat-tok drop ==
end

# * 0, + 1, else -1.
[*, addr:ptr | n:int] -> [* | min:int]
word star-plus?
    let a n in
        a n "*" s= if
            0 ret
        end
        a n "+" s= if
            1 ret
        end
        -1
    end
end

# (0: unknown).
[*, addr:ptr | n:int] -> [* | id:int]
word constraint-id
    let a n in
        a n "any" s= if 1 ret end
        a n "ident" s= if 2 ret end
        a n "int" s= if 3 ret end
        a n "float" s= if 4 ret end
        a n "number" s= if 5 ret end
        a n "string" s= if 6 ret end
        a n "char" s= if 7 ret end
        a n "literal" s= if 8 ret end
        a n "syntax" s= if 9 ret end
        0
    end
end

[*, el:MatchElem, kind:int | text-rec:StrRec] -> [*]
word elem-set
    let el:MatchElem k r in
        k el.kind!
        r el.text!
        0 el.constraint!
        0 el.sep!
    end
end

# One end of lo..hi (a character, hex with 0x, else decimal); flag 2 when it does not
# fit in 64 bits (as an integer literal's range).
[*, addr:ptr | n:int] -> [*, value:int | bool]
word range-end
    2dup range-char? if text-value ret end
    0 0 10 0
    let a n neg v base big in
        n 0 > if
            a u8@ '-' == if
                1 neg! 1 a+! -1 n+!
            end
        end
        n 2 > if
            a u8@ '0' == a 1 + u8@ 32 bor 'x' == and if
                16 base! 2 a+! -2 n+!
            end
        end
        n 0 == if
            0 0 ret
        end
        n for
            a u8@ digit-value
            dup base >= if
                drop 0 0 ret
            end
            dup v base fits? not if 1 big! end
            v base * + v!
            1 a+!
        end
        neg if
            v 0 < v 1 63 shl != and if 1 big! end
            0 v -
        else
            v
        end
        big if 2 else 1 end
    end
end

# lo..hi, el made of it (its constraint 7: of characters).
[*, addr:ptr, n:int, el:MatchElem | i:int] -> [* | bool]
word parse-range
    0 -1
    let a n el:MatchElem ti i d in
        while i 1 + n < do
            a i + u8@ '.' == a i + 1 + u8@ '.' == and if
                d 0 >= if
                    0 ret
                end
                i d!
                1 i+!
            end
            1 i+!
        end
        d 0 <= if
            0 ret
        end
        d 2 + n >= if
            0 ret
        end
        a n d range-ends
        let la ln ha hn in
            la ln range-end dup not if
                drop drop 0 ret
            end
            ha hn range-end dup not if
                drop drop drop drop 0 ret
            end
            la ln range-char? ha hn range-char? or
        end
        let lo lf hi hf ch in
            lf 2 == hf 2 == or if
                ct-tb-n @
                let s in
                    "the range '" tb-append a n tb-append
                    "' does not fit in 64 bits (the range is -9223372036854775808 .. 18446744073709551615)" tb-append
                    ti s tb-take str-text pat-fail
                end
            end
            lo hi > if
                ct-tb-n @
                let s in
                    "empty range '" tb-append a n tb-append "' (its start is past its end)" tb-append
                    ti s tb-take str-text pat-fail
                end
            end
            el 4 0 elem-set
            # (it fits characters)
            ch if 7 el.constraint! end
            lo el.lo!
            hi el.hi!
            1
        end
    end
end

# $NAME or $NAME:CONSTRAINT (without the $).
[*, el:MatchElem, addr:ptr, n:int | i:int] -> [*]
word parse-capture
    0
    let el:MatchElem a n ti c in
        n for
            a n + r@ - u8@ ':' == c 0 == and if
                a n + r@ - c!
            end
        end
        c 0 == if
            el 2 a n ct-str elem-set
        else
            el 2 a c a - ct-str elem-set
            c 1 + a n + c - 1 - constraint-id
            dup 0 == if
                ct-tb-n @
                let s in
                    "unknown constraint '" tb-append c 1 + a n + c - 1 - tb-append
                    "'; use one of any, char, float, ident, int, literal, number, string, syntax" tb-append
                    ti s tb-take str-text pat-fail
                end
            end
            el.constraint!
        end
        el.text@ StrRec.len@ 0 == if
            "[match-pattern-invalid] expected the name of a binding" fail-got
        end
    end
end

# A group's elements.
[*, first:int, last:int | el:MatchElem] -> [*]
word group-inner
    let first last el:MatchElem in
        first last parse-elems
        el.hi!
        el.lo!
    end
end

# (0: not a group): $( ... )* or $( ... )+, a separator
# between the ) and the * or +.
[*, i:int, last:int | el:MatchElem] -> [* | i:int]
word parse-group
    let i last el:MatchElem in
        i 1 + 0
        let c depth in
            while c last < do
                c pat-tok "(" s= if
                    1 depth+!
                end
                c pat-tok ")" s= if
                    -1 depth+!
                    depth 0 == if
                        break
                    end
                end
                1 c+!
            end
            c 1 + last >= if
                0 ret
            end
            c c 1 + adjacent? not if
                0 ret
            end
            c 1 + pat-tok star-plus? dup 0 >= if
                el 3 0 elem-set
                el.least!
                i 2 + c el group-inner
                c 2 + ret
            end
            drop
            c 2 + last < if
                c 1 + c 2 + adjacent? if
                    c 2 + pat-tok star-plus? dup 0 >= if
                        el 3 0 elem-set
                        el.least!
                        c 1 + pat-tok ct-str el.sep!
                        i 2 + c el group-inner
                        c 3 + ret
                    end
                    drop
                end
            end
            0
        end
    end
end

# A pattern's error ([match-pattern-invalid] text at L:C), at its token i.
[*, i:int, addr:ptr | n:int] -> [*]
word pat-fail
    let i ma mn in
        i pat-tok tok-len swap ! tok swap !
        tok @ addr-place
        let f p in
            f if tok-line f p file-line-of ! end
        end
        ctb-note
        ct-tb-n @
        let s in
            "[match-pattern-invalid] " tb-append ma mn tb-append " at " tb-append
            tb-tok-at
            s tb-take str-text fail-here
        end
    end
end

# The pattern token i not a form only rewrites take ($*NAME, !X, a
# quantifier after it), and a binding's name an identifier, not a word
# the language reserves.
[*, i:int | last:int] -> [*]
word pat-forms-check
    drop dup pat-tok
    let i a n in
        a u8@ '\\' == if ret end
        n 2 >= and-if a 2 "$*" s= end if
            ct-tb-n @
            let s in
                "'" tb-append a n tb-append "' is a rewrite-only form; write '\\" tb-append
                a n tb-append "' for the literal" tb-append
                i s tb-take str-text pat-fail
            end
        end
        a u8@ '!' == n 1 > and if
            ct-tb-n @
            let s in
                "'" tb-append a n tb-append "' (negation) is a rewrite-only form; write '\\" tb-append
                a n tb-append "' for the literal" tb-append
                i s tb-take str-text pat-fail
            end
        end
        n 1 > and-if a n + 1 - u8@ is? ['?' | '*' | '+'] end if
            ct-tb-n @
            let s in
                "'" tb-append a n tb-append "' ends with the rewrite quantifier '" tb-append
                a n + 1 - u8@ tb-byte "'; write '\\" tb-append
                a n tb-append "' for the literal" tb-append
                i s tb-take str-text pat-fail
            end
        end
        a u8@ '$' == n 1 > and if
            # (the name: to a ':')
            1
            let k in
                while k n < and-if a k + u8@ ':' != end do 1 k+! end
                1 1
                let j ok in
                    k 1 == if 0 ok! end
                    while j k < do
                        a j + u8@
                        let c in
                            c is? ['_' | 'a'..'z' | 'A'..'Z']
                            c 0x80 >= or j 1 > c '0' >= and c '9' <= and or
                            not if 0 ok! end
                        end
                        1 j+!
                    end
                    ok not if
                        ct-tb-n @
                        let s in
                            "invalid binding '" tb-append a n tb-append "'" tb-append
                            i s tb-take str-text pat-fail
                        end
                    end
                end
                a 1 + k 1 -
                let na nn in
                    "if else for while do word with begin end again continue break exit get_addr"
                    let ra rn in
                        0
                        let st in
                            while st rn < do
                                st
                                let en in
                                    while en rn < and-if ra en + u8@ ' ' != end do 1 en+! end
                                    ra st + en st - na nn s= if
                                        ct-tb-n @
                                        let s in
                                            "'" tb-append na nn tb-append
                                            "' is a reserved word and cannot be a binding name" tb-append
                                            i s tb-take str-text pat-fail
                                        end
                                    end
                                    en 1 + st!
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

# The range with a character at an end that starts at token i, as one text,
# and the token after it (n 0: none starts there).
[*, i:int | last:int] -> [*, addr:ptr, n:int | i:int]
word range-tokens
    let i last in
        i 1 + last >= if 0 0 i ret end
        i pat-tok i 1 + pat-tok
        let a n b m in
            a u8@ '\'' == if
                b m range-dots? not if 0 0 i ret end
                m 2 > i 2 + last >= or if 0 else i 2 + pat-tok "," s= not end
            else
                n 2 > and-if a n + 2 - 2 range-dots? b u8@ '\'' == and end not if 0 0 i ret end
                0
            end
            let more in
                ct-tb-n @ let s in
                    a n tb-append b m tb-append more if i 2 + pat-tok tb-append end
                    s tb-take str-text i 2 + more +
                end
            end
        end
    end
end

# The element at token i.
[*, i:int, last:int | el:MatchElem] -> [* | i:int]
word parse-elem
    let i last el in
        i 1 + last < if
            i pat-tok "$" s= i 1 + pat-tok "(" s= and if
                i i 1 + adjacent? if
                    i last el parse-group dup 0 > if
                        ret
                    end
                    drop
                end
            end
        end
        i pat-tok
        let a n in
            a n "\\" s= if
                i 1 + last >= if
                    "[match-pattern-invalid] a `\\` at the end escapes nothing" fail-here
                end
                el 0 i 1 + pat-tok ct-str elem-set
                i 2 + ret
            end
            a u8@ '\\' == if
                el 0 a 1 + n 1 - ct-str elem-set
                i 1 + ret
            end
            a n "*" s= if
                el 1 0 elem-set
                i 1 + ret
            end
            i last pat-forms-check
            i last range-tokens let ra rn next in
                rn if
                    ra rn el i parse-range if next ret end
                    ct-tb-n @ let s in
                        "'" tb-append ra rn tb-append
                        "' is no range: each end of lo..hi is an integer or a character, not a name" tb-append
                        i s tb-take str-text pat-fail
                    end
                end
            end
            a n el i parse-range if
                i 1 + ret
            end
            a u8@ '$' == n 1 > and if
                el a 1 + n 1 - i parse-capture
                i 1 + ret
            end
            el 0 a n ct-str elem-set
            i 1 +
        end
    end
end

# The elements of tokens first .. last-1, separated
# by commas.
[*, first:int | last:int] -> [*, elems:MatchElem | n:int]
word parse-elems
    0 0 1
    let i last es:MatchElem cnt expect in
        last i - 1 + MatchElem.size * ct-alloc es!
        while i last < do
            expect not if
                i pat-tok "," s= not if
                    ct-tb-n @
                    let s in
                        "expected ',' between pattern elements, got '" tb-append i pat-tok tb-append "'" tb-append
                        i s tb-take str-text pat-fail
                    end
                end
                1 expect!
                1 i+!
                continue
            end
            i pat-tok "," s= if
                i "empty pattern element" pat-fail
            end
            i last es cnt MatchElem.[] parse-elem i!
            1 cnt+!
            0 expect!
        end
        cnt 0 == if
            "[match-pattern-invalid] a pattern must match at least one value" fail-here
        end
        expect if
            last 1 - "trailing ',' in pattern" pat-fail
        end
        es cnt
    end
end

# An alternative ends at token i.
[*, i:int, k:int | depth:int] -> [* | bool]
word alt-end?
    let i k depth in
        i k == if
            1 ret
        end
        i pat-tok "|" s= depth 0 == and
    end
end

# A clause of the pattern's k tokens: its alternatives.
[* | k:int] -> [* | rec:ClausePat]
word pattern-alts
    24 ct-alloc over 1 + ClauseAlt.size * ct-alloc 0 0 0
    let k r:ClausePat alts start depth i in
        0 r.count!
        alts r.alts!
        -1 r.fail!
        while i k <= do
            i 1 + k < if
                i pat-tok "\\" s= if
                    2 i+!
                    continue
                end
                i pat-tok "$" s= i 1 + pat-tok "(" s= and if
                    i i 1 + adjacent? if
                        1 depth+!
                    end
                end
            end
            i k < if
                i pat-tok drop u8@ ')' == depth 0 > and if
                    -1 depth+!
                end
            end
            i k depth alt-end? if
                i start == if
                    i k < if i else k 1 - 0 max end "empty alternative in pattern" pat-fail
                end
                alts r.count@ ClauseAlt.[] let alt:ClauseAlt in start i parse-elems alt.count! alt.elems! end
                1 r.count+!
                i 1 + start!
            end
            1 i+!
        end
        r
    end
end

var mk-last                     # the key of the pattern match-header read last

# The key of the pattern's k tokens (mk-duplicate's): '|' between its
# alternatives, a $NAME by the order its name first came in (and what
# follows a ':' in it), each other token as its text.
[* | k:int] -> [* | key:StrRec]
word mk-pat-key
    ct-tb-n @ let s in 2 tb-byte s tb-take end
    list-make 0
    let k key names:CtList i in
        while i k < do
            i pat-tok
            let a n in
                a n "|" s= if
                    key 2 mk-byte+ key!
                else
                    key 1 mk-byte+ key!
                    a n "\\" s= i 1 + k < and if
                        1 i+!
                        key "L" mk-key+ key!
                        key i pat-tok mk-key+ key!
                    elif n 1 > and-if a u8@ '$' == end if
                        a 1 + n 1 - 2dup ':' oa-chr
                        dup 0 < if drop else nip end
                        let na nn in
                            -1 0
                            let idx j in
                                while j names.count@ < do
                                    names j list-at val@ nip str-text na nn s= if j idx! end
                                    1 j+!
                                end
                                idx 0 < if
                                    names.count@ idx!
                                    names 1 na nn ct-str list-push
                                end
                                key "C" mk-key+ key!
                                ct-tb-n @
                                let s in idx tb-dec s tb-take str-text end
                                key -rot mk-key+ key!
                                key ":" mk-key+ key!
                                key a 1 + nn + n 1 - nn - mk-key+ key!
                            end
                        end
                    else
                        key "L" mk-key+ key!
                        key a n mk-key+ key!
                    end
                end
            end
            1 i+!
        end
        key
    end
end

# The pattern after a [, up to its ] (0: the default, [_]).
[*] -> [* | rec:ClausePat]
word match-header
    0 tok @ tok-len @ tok-line @
    let k ot on ol in
        begin
            token
            tok-len @ 0 == if
                "[match-pattern-invalid] the pattern does not end: `]` is missing" fail
            end
            "]" tok= if
                break
            end
            "\\" tok= if
                k pat-put
                1 k+!
                token
                tok-len @ 0 == if
                    "[match-pattern-invalid] the pattern does not end: `]` is missing" fail
                end
            end
            k pat-put
            1 k+!
        again
        k 0 == if
            tok ot ! tok-len on ! tok-line ol !
            ctb-note
            ct-tb-n @
            let s in
                "[match-pattern-invalid] empty alternative in pattern at " tb-append
                tb-tok-at
                s tb-take str-text fail-here
            end
        end
        k 1 == if
            0 pat-tok "_" s= if
                0 ret
            end
        end
        k mk-pat-key mk-last swap !
        k pattern-alts
        # (the alternatives bind the same names: at the [)
        dup ClausePat.count@ 1 > if
            dup
            list-make
            let r:ClausePat first:CtList in
                first r.alts@ alt@ names-into
                1
                let a in
                    while a r.count@ < do
                        list-make
                        let l:CtList in
                            l r.alts@ a ClauseAlt.[] alt@ names-into
                            l.count@ first.count@ == 0
                            let same i in
                                while same i l.count@ < and do
                                    first l i list-at val@ list-index 0 < if 0 same! end
                                    1 i+!
                                end
                                same not if
                                    tok ot ! tok-len on ! tok-line ol !
                                    ctb-note
                                    ct-tb-n @
                                    let s in
                                        "[match-pattern-invalid] the alternatives of a pattern must bind the same names at "
                                        tb-append tb-tok-at
                                        s tb-take str-text fail-here
                                    end
                                end
                            end
                        end
                        1 a+!
                    end
                end
            end
        end
    end
end

# The tokens after a [ are a clause's pattern (a ] that => or
# when follows).
[*] -> [* | bool]
word match-header?
    lex-keep 0
    let st r in
        begin
            token
            tok-len @ 0 == if
                break
            end
            "\\" tok= if
                token
                continue
            end
            "]" tok= if
                token
                "=>" tok= "when" tok= or r!
                break
            end
        again
        st lex-back
        r
    end
end

# A match: per clause, its pattern tried (18, to the next clause when it
# does not fit), its guard (19), the input taken (20), its body, the
# clause left (21) and on to the end; [_] entered (23); no clause fitting
# is an error (22)
[*] -> [*]
word ct-match
    ctb-push
    cg-mdepth cg-mdepth @ 1 + !
    loc-add
    token
    # (a [ that starts a clause: its pattern ends in ] and => or when)
    "[" tok= and-if match-header? end not if
        ctb-note
        ctb-top ct-tb-n @
        let b:CtBlock s in
            "in a `match`, a clause is `[1] => CODE`, and `[_] => CODE` is for the rest" help+
            "[match-pattern-invalid] 'match' must be followed by a '[pattern] =>' clause at " tb-append
            b.line@ tb-dec ":" tb-append b.col@ tb-dec
            dg-col b.col@ ! dg-len 5 ! dg-line b.line@ !
            s tb-take str-text fail
        end
    end
    # (the match's end label, then one per clause after its guard; the guard
    # is not among the ops)
    pv-c? if pv-clab else -1 end
    "match_select" pv-cop-add
    # (of a word of the program: see rm-try)
    0 -1 0 list-make ct-plain @ if match-cells-ahead 48 shl else 0 end
    let ml pe prev:ClausePat chain dflt keys vm in
        begin
            dflt if
                ctb-note
                ct-tb-n @
                let s in
                    "[match-pattern-invalid] the default clause '[_]' must be the last clause at " tb-append
                    tb-tok-at
                    s tb-take str-text fail-here
                end
            end
            # (the clause's '[': where a duplicate pattern is told)
            tok-place
            match-header
            let ol oc of r in
                token
                r if keys mk-last @ ol oc of "when" tok= mk-duplicate end
                prev if
                    cg-n @ prev.fail!
                end
                r prev!
                r 0 == if
                    "when" tok= if
                        ctb-note
                        ct-tb-n @
                        let s in
                            "[match-pattern-invalid] the default clause '[_]' takes no guard at " tb-append
                            tb-tok-at
                            s tb-take str-text fail-here
                        end
                    end
                    "=>" tok= not if
                        "[match-pattern-invalid] expected `=>` after `[_]`" fail-got
                    end
                    1 dflt!
                    # (a body of _ alone: what it was once, an error)
                    lex-keep
                    let st in
                        token
                        "_" tok= if
                            tok @ tok-len @ tok-line @
                            let ua un ul in
                                token
                                "end" tok= if
                                    tok ua ! tok-len un ! tok-line ul !
                                    ct-tb-n @
                                    let s in
                                        "[match-pattern-invalid] '[_] => _' was removed; an empty default body passes input through at "
                                        tb-append tb-tok-at
                                        s tb-take str-text fail-here
                                    end
                                end
                            end
                        end
                        st lex-back
                    end
                    23 vm rm-op
                else
                    "=>" tok= "when" tok= or not if
                        "[match-pattern-invalid] expected `=>` or `when` after the pattern" fail-got
                    end
                    18 r as int vm bor rm-op
                    "when" tok= if
                        pv-copn @
                        let gn in
                            ct-seq 9 ct-expect
                            pv-c? if pv-copn gn ! end
                        end
                        19 r as int vm bor rm-op
                    end
                    20 vm rm-op
                end
            end
            "label" 9 pv-c? if pv-clab else -1 end pv-cop-lab
            cg-mtop 1 !
            ct-seq
            "match_leave" pv-cop-add "jump" 8 pe pv-cop-lab
            21 vm rm-op
            cg-n @ 5 chain cg-op chain!
            dup 8 == if
                drop continue
            end
            0 ct-expect
            break
        again
        dflt not if
            cg-n @ prev.fail!
            22 ml vm bor rm-op
        end
        chain
        begin
            dup -1 == if
                drop break
            end
            dup cg-base @ swap CgOp.[] CgOp.arg@
            swap cg-n @ cg-patch
        again
        "label" 8 pe pv-cop-lab
    end
    cg-mdepth cg-mdepth @ 1 - !
    ctb-pop
end

# ---- A program's match at compile time
#
# The match of a word of the program tests the value on the stack, also when
# the compile-time machine runs the word (compile-time code that calls it, and
# the REPL): its operations (37 to 42 for 18 to 23) have the cells the match
# tests above their argument's 48 bits.  The match of compile-time code reads
# the input's tokens.

global ct-plain         # the body being compiled is a word of the program

# A match's operation, its argument with the match's cells (0: of
# compile-time code) above its 48 bits.
[*, op:int | arg:int] -> [*]
word rm-op dup 48 shr if swap 19 + swap end cg-op end

# The argument without the cells.
[* | arg:int] -> [* | arg:int]
inline word rm-arg 0xffffffffffff band end

# A word of the program: its matches test the value, at compile time as when
# the program runs (one that is compile-only for what it calls: the input).
[* | entry:Entry] -> [* | bool]
word rm-plain?
    let e:Entry in
        # (the REPL's input's own code)
        opt-repl @ if e.name@ e.name_len@ "__l2s_top_" starts? if 1 ret end end
        e.kind@ is? [0 | 2] e.flags@ 15 band 0 == and
        and-if taints e entry-no Taint.[] Taint.has@ 0 == end
    end
end

# The value tested dropped.
[* | arg:int] -> [*]
word rm-drop rm-cells for cpop 2drop end end

# The values the match tests: a string may be one (compile-time code's), or
# its address and length as in the program.
[* | arg:int] -> [* | cells:int]
word rm-cells
    48 shr
    dup 2 == ct-sp @ ct-floor @ > and if ct-sp @ Value.size - val@ drop 1 == if drop 1 end end
end

# Whether the clause's pattern fits the value; one with a guard after it
# gets a copy of the value.
[*, arg:int | next-op:int] -> [* | bool]
word rm-try
    let arg next in
        arg rm-cells
        let cells in
            ct-sp @ cells Value.size * - ct-floor @ < if cpop 2drop end
            arg rm-arg as ClausePat 0
            let rec:ClausePat fit in
                rec.count@ for i in
                    fit not if rec.alts@ i ClauseAlt.[] alt@ cells rm-fits? fit! end
                end
                fit next 39 != and if
                    cells for ct-sp @ cells Value.size * - val@ cpush end
                end
                fit
            end
        end
    end
end

# Whether an alternative fits the value.
[*, elems:MatchElem, count:int | cells:int] -> [* | bool]
word rm-fits?
    let el:MatchElem n cells in
        n 1 != if 0 ret end
        el.kind@ 1 == if 1 ret end
        ct-sp @ Value.size - val@
        let k v in
            el.kind@ 4 == if v el.lo@ >= v el.hi@ <= and ret end
            tok @ tok-len @ el.text@ str-text tok-len swap ! tok swap !
            tok @ u8@ '"' == if
                cells 2 == if ct-sp @ 2 Value.size * - val@ nip v decode-string s=
                elif k 1 == if v str-text decode-string s=
                else 0 end
            else
                pattern-value? if v == k 1 != and else drop 0 end
            end
            -rot tok-len swap ! tok swap !
        end
    end
end
