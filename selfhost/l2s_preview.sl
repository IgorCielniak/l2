# Of l2s.sl, the compiler: --preview: the compile-time code the parse ran and the source
# it left, noted while the source is read.

# A definition the preview shows, in the order of the forms (pv-fm).
struct ShownDef
    field entry Entry*
    field kind int          # 1 an :asm word, above 1 the text of a compile-time
                            # body's ops, else a word
end

# A part of a text.
struct Span
    field at ptr
    field end ptr
end

# ---- --preview: the compile-time code the parse ran and the source it left
#
# A trace of each `compile-time WORD` and immediate word the parse ran (the
# tokens it read, the compile-time stack before and after, the ops it added),
# then the root file's definitions as their ops, on stdout after the compile. 
# The ops are those the lints read (see Lints), with the text of an op whose
# record lacks it (a string or float literal, a { } list, a let block's cell)
# kept beside the log, and the labels shown as L_PREFIX_N, N counted in the
# order the parser takes labels (pv-lab; ct-label-new's too), not by their
# names in the code: the tests' recorded output has these.

var pv-tr                       # the trace: its text (halloc'd), length
var pv-trn                      # and capacity
var pv-trc
var pv-ev                       # the trace's events
var pv-lab                      # the count of the shown labels
var pv-lm                       # the shown name of each label (prefix
var pv-lmc                      # << 32 | count; 0: none), its cells
var pv-side                     # the text of each op logged (a string
var pv-sidec                    # record; 0: the op's own), its cells
var pv-pend                     # the text of the next op logged (0: none)
var pv-fm                       # the definitions shown (ShownDef),
var pv-fmc                      # its cells and
var pv-fmn                      # their number
var pv-snap                     # set: ct-invoke keeps the compile-time
var pv-after                    # stack its word leaves (its text)
var pv-fo                       # the names the root file defines
var pv-foc                      # (Text), its cells and
var pv-fon                      # their number (-1: none, all shown)
var pv-indef                    # compile-time WORD is in a definition

# The array of cells at var (halloc'd) holds cell i, its new
# cells 0.
[*, var:ptr, cap:ptr | i:int] -> [*]
word pv-ensure
    let v c i in
        i c @ >= if
            c @ 2 * i 1 + max 4096 max
            let nc in
                v @ 0 == if nc 8 * halloc else v @ nc 8 * hrealloc end
                v swap !
                v @ c @ 8 * + nc c @ - 8 * 0 fill-bytes
                c nc !
            end
        end
    end
end

# Text added to the trace.
[*, addr:ptr | n:int] -> [*]
word pv-tr-add
    let a n in
        pv-trn @ n + pv-trc @ > if
            pv-trc @ 2 * pv-trn @ n + max 65536 max
            let nc in
                pv-tr @ 0 == if nc halloc else pv-tr @ nc hrealloc end
                pv-tr swap !
                pv-trc nc !
            end
        end
        a pv-tr @ pv-trn @ + n copy-bytes
        pv-trn pv-trn @ n + !
    end
end

# The prefix of the shown labels of that kind.
[* | id:int] -> [*, addr:ptr | n:int]
word pv-prefix
    match
        [1] => "if_false" [2] => "if_end" [3] => "for_loop" [4] => "for_end"
        [5] => "begin" [6] => "end" [7] => "again_end" [8] => "match_end"
        [9] => "match_clause" [10] => "for_break" [11] => "for_continue"
        [_] => "list"
    end
end

# The kind of a plain build's label (its name's).
[*, label:int | id:int] -> [*]
word rc-name-label
    let l p in
        rc-st? lg-mute @ 0 == and l 0 >= and if
            pv-lm pv-lmc l pv-ensure
            pv-lm @ l 8 * + p 32 shl !
        end
    end
end

# A label the parser takes now (its count goes on; not for a body read again),
# which names the code's label (-1: none).
[*, label:int | id:int] -> [*]
word pv-name
    let l p in
        lg-mute @ 0 == if
            l 0 >= if
                pv-lm pv-lmc l pv-ensure
                pv-lm @ l 8 * + p 32 shl pv-lab @ bor !
            end
            pv-lab pv-lab @ 1 + !
        end
    end
end

# The op lg-at logs now (at lg-n) has the text pv-pend holds.
[*] -> [*]
word pv-side-set
    lg-n @ 48 /
    let i in
        pv-side pv-sidec i pv-ensure
        pv-side @ i 8 * + pv-pend @ !
    end
end

# The text of the op logged next.
[* | rec:StrRec] -> [*]
word pv-pend-set
    pv-pend swap !
end

# A definition (kind 1: an :asm one, above 1: the text of
# a compile-time body's ops) ends, a form.
[*, entry:Entry | kind:int] -> [*]
word pv-form
    opt-prev @ if
        let e k in
            pv-fm pv-fmc pv-fmn @ 2 * 1 + pv-ensure
            pv-fm @ pv-fmn @ ShownDef.[]
            let f:ShownDef in e f.entry! k f.kind! end
            pv-fmn pv-fmn @ 1 + !
        end
    else
        drop drop
    end
end

# A byte of a literal's text, as the preview escapes it.
[* | c:int] -> [*]
word pv-esc-byte
    let c in
        c '\\' == if "\\\\" tb-append ret end
        c '"' == if "\\\"" tb-append ret end
        c '\n' == if "\\n" tb-append ret end
        c tb-byte
    end
end

# A text escaped so, up to a NUL (the text shown ends there).
[*, addr:ptr | n:int] -> [*]
word pv-esc-text
    let a n in
        0
        let i in
            while i n < and-if a i + u8@ 0 != end do
                a i + u8@ pv-esc-byte
                1 i+!
            end
        end
    end
end

# A string literal's token (quotes and escapes) as the preview writes its
# value, quoted (a \0 is shown as 0xff; for --emit-ir a 0xff byte is followed
# by 1 for a \0 and 2 for itself, see tb-ir-escaped).
[*, addr:ptr | n:int] -> [*]
word tb-pv-string
    let a n in
        '"' tb-byte
        a 1 + n 2 - 0
        let p k stop in
            while k 0 > stop not and do
                p u8@ 2
                over '\\' == k 1 > and if
                    2drop 1 p+! -1 k+!
                    p k read-escape
                    let v e wide in
                        # (its last byte is stepped over below)
                        e 1 - p+! k e - 1 + k!
                        wide v 0x80 >= and if
                            pool-free @ v pool-code-point pool-free @ over -
                            let u un in
                                un 1 - for i in u i + u8@ tb-byte end
                                u un + 1 - u8@ 2
                                pool-free u !
                            end
                        else v 2 end
                    end
                    over 0 == if 2drop 0xff 1 end
                end
                over 0 == if
                    2drop 1 stop!
                else
                    over 0xff == opt-ir @ and if swap pv-esc-byte tb-byte else drop pv-esc-byte end
                end
                1 p+! -1 k+!
            end
        end
        '"' tb-byte
    end
end

# The op of a const's token, not a number (a float, else a word), its
# text.
[*] -> [*]
word pv-const-text
    parse-float nip if
        tok @ tok-len @ pv-float-text
    else
        ct-tb-n @ tok @ tok-len @ tb-append tb-take
    end
    pv-pend-set
end

# The op of a let block's cell a name pushes (local i), its text
# (__local_D_K: D frames out, cell K).
[* | i:int] -> [*]
word pv-local-text
    locals entry
    let e:Local in
        ct-tb-n @ "__local_" tb-append wdepth @ e.depth@ - tb-dec '_' tb-byte e.cell@ tb-dec
        tb-take pv-pend-set
    end
end

# The name the op of a let block's cell a name pushes (local i) has.
[* | i:int] -> [*, addr:ptr | n:int]
word local-wl
    locals entry dup Local.depth@ wdepth @ swap - swap Local.cell@ wl-name
end

# The op of `here` (its text at start, up to a NUL), its text.
[* | start:ptr] -> [*]
word pv-here-text
    dup strlen
    let a n in
        ct-tb-n @ '"' tb-byte a n pv-esc-text '"' tb-byte tb-take pv-pend-set
    end
end

# A { } list, with --preview its op's text ({ V ... }, then :SIZE when that is
# not the count).
[*] -> [*]
word pv-bss-list
    tok-line @ tok-column ct-tb-n @
    let l c s in
        '{' tb-byte
        compile-bss-list
        s tb-take pv-pend-set
        16 0 0 l c lg-at
    end
end

# The op of a string literal's token, its text.
[*, addr:ptr | n:int] -> [* | rec:StrRec]
word pv-string-text
    ct-tb-n @
    let a n s in
        embed-lit dup if "<embed " tb-append Embed.path@ str-text tb-append ">" tb-append else drop a n tb-pv-string end
        s tb-take
    end
end

# The text of a float literal: printf's %g with the fewest digits (1 to 17)
# that read back as the same double, and ".0" after it when it has no point or
# exponent.  The digits are the token's, rounded.

var pv-dgb                      # the digits (halloc'd, 128 bytes)

var pv-ctx                      # the body is read for its ops (a
                                # compile-time word's or a macro's, at its
                                # definition): its labels counted, its ops' text kept
var pv-cop                      # that text (halloc'd), its length and
var pv-copn                     # capacity
var pv-copc
var pv-res                      # the if_end labels taken for an else-chain
                                # split into blocks (the first's number, above 16
                                # bits, and how many are left)

# The body being compiled is the parse whose ops are logged.
[*] -> [* | bool]
word pv-c?
    pv-ctx @ dup 0 != swap ct-cur-rec @ == and
end

# A compile-time body read (ct-eager), the text of its ops (0 without
# --preview).
[* | rec:CtBody] -> [* | text:StrRec]
word pv-eager
    opt-prev @ pv-lg @ or not if ct-eager 0 ret end
    pv-ctx @ pv-copn @
    let r octx on in
        pv-ctx r !
        r ct-eager
        opt-prev @ if pv-cop @ on + pv-copn @ on - ct-str else 0 end
        pv-copn on ! pv-ctx octx !
    end
end

var pv-lg                       # the ops of a compile-time word's body logged
                                # (its stack effects checked as a definition's)

# pv-eager, the body's ops logged as the definition being read's (not
# with --preview: its own text of them).
[* | rec:CtBody] -> [* | text:StrRec]
word ct-eager-logged
    # (logged with --preview and --emit-ir too: ct-def-body reads it)
    pv-lg @ last-entry @ last-entry @ lg-begin
    let r opl e sv in
        pv-lg 1 !
        r pv-eager
        e sv lg-end
        pv-lg opl !
    end
end

# A line of a body's ops, logged at the token (an op of that text: a value one
# cell, a word, a branch, a label).
[*, addr:ptr | n:int] -> [*]
word pv-line-log
    let a n in
        n 0 == if ret end
        # (the line beside its record: ct-def-body reads a value's,
        # a for's end label, a match op's name)
        n 2 > and-if a 1 + u8@ 2 == a u8@ '[' == a u8@ ']' == or and end if
            # (a list's `[` or `]`: a word's record, its label beside it)
            pv-pend a 2 + n 2 - ct-str ! pv-side-set pv-pend 0 !
            3 a 1 lg-put-text ret
        end
        pv-pend a n ct-str ! pv-side-set pv-pend 0 !
        # (a $( )'s start and end in a quotation keep their text: the stack
        # check skips the code between them)
        a u8@ 1 == if
            a n unquote-mark if 0 a n lg-put-text else 0 0 0 lg-put end
            ret
        end
        # (a string: one value, marked by its n)
        a u8@ '"' == a u8@ '\'' == or if 1 0 1 lg-put ret end
        # (an integer's value in the record, as the parse logs it: the
        # stack checks read a constant branch's and a syscall's count)
        a n num-line? if
            tok @ tok-len @
            let ta tn in
                tok a ! tok-len n !
                parse-number?
                tok ta ! tok-len tn !
            end
            if 1 swap 0 else drop 2 ft-ev! 16 1 0 end lg-put ret
        end
        a n "syntax" s= a n "CT" s= or if 1 0 0 lg-put ret end
        # (&NAME: a word's address, as the parse logs it)
        a u8@ '&' == n 1 > and if 12 a 1 + n 1 - lg-put-text ret end
        n 7 > and-if a 7 "binding" s= a 7 + u8@ 2 == and end if 1 0 0 lg-put ret end
        a n "ret" s= if 9 0 0 lg-put ret end
        a n "for_drop" s= if 15 0 0 lg-put ret end
        a n "err_ret" s= if 17 0 0 lg-put ret end
        a n "match_select" s= a n "match_leave" s= or if 0 0 0 lg-put ret end
        n 12 > and-if a 12 "branch_zero " s= end if 4 a 12 + n 12 - lg-put-text ret end
        n 5 > and-if a 5 "jump " s= end if 5 a 5 + n 5 - lg-put-text ret end
        n 6 > and-if a 6 "label " s= end if 6 a 6 + n 6 - lg-put-text ret end
        n 10 > and-if a 10 "for_begin " s= a 8 "for_end " s= or end if
            # (its loop label: 'loop' in its text)
            a 9 "for_begin" s= if 7 else 8 end
            a n "'loop': '" text-find
            let k p in
                p 0 < if k 0 0 lg-put ret end
                a p + 9 + 0
                let b m in
                    while b m + a n + < and-if b m + u8@ '\'' != end do 1 m+! end
                    k b m lg-put-text
                end
            end
            ret
        end
        3 a n lg-put-text
    end
end

# A line of a number's op (an integer's or a float's digits, not a word
# such as 2dup).
[*, addr:ptr | n:int] -> [* | bool]
word num-line?
    let a n in
        a u8@ '-' == n 1 > and if 1 a+! -1 n+! end
        a u8@ '0' < a u8@ '9' > or if 0 ret end
        0
        let i in
            while i n < do
                a i + u8@
                let c in
                    c is? ['0'..'9' | '.' | 'e' | 'E' | '+' | '-'] not if 0 ret end
                end
                1 i+!
            end
        end
        1
    end
end

# An op of a text (kept: the line's is not), logged at the token.
[*, kind:int, addr:ptr | n:int] -> [*]
word lg-put-text
    let k a n in
        lg-on @ lg-mute @ 0 == and if
            k a n ct-str str-text lg-put
        end
    end
end

# An op logged at the token (as lg-at, the preview's text of it aside).
[*, kind:int, a:any | n:int] -> [*]
word lg-put
    tok-line @ tok-column
    let k a n l c in
        lg-on @ lg-mute @ 0 == and lg-n @ lg-lim @ >= and if lg-full 1 ! end
        lg-on @ lg-mute @ 0 == and lg-n @ lg-lim @ < and if
            lg-buf lg-n @ +
            let r:LogOp in
                k r.kind! a r.a! n r.n! l r.line! c r.col! file @ r.file!
            end
            lg-n lg-n @ LogOp.size + !
        end
    end
end

# A label the parser takes in such a body (its number).
[*] -> [* | n:int]
word pv-clab
    pv-lab @ dup 1 + pv-lab swap !
end

# A binding's line of the body's ops (with --preview): "binding", then
# after a byte 2 its name (--emit-ir's; the preview's line ends before it).
[*] -> [*]
word pv-cop-binding
    pv-c? if
        ct-tb-n @ "binding" tb-append 2 tb-byte tok @ 1 + tok-len @ 1 - tb-append pv-cop-made
    end
end

# A line of a body's ops as the preview shows it (up to
# a byte 2).
[*, addr:ptr | n:int] -> [*, addr:ptr | n:int]
word pv-visible
    0
    let a n i in
        while i n < and-if a i + u8@ 2 != end do 1 i+! end
        a i
    end
end

# A line of the body's ops (with --preview).
[*, addr:ptr | n:int] -> [*]
word pv-cop-add
    let a n in
        pv-c? if
            # (a list's `[` and `]`: its label after a byte 2)
            n 1 == and-if a u8@ '[' == a u8@ ']' == or end if
                a u8@ pv-list-line ret
            end
            pv-copn @ n + 1 + pv-copc @ > if
                pv-copc @ 2 * pv-copn @ n + 1 + max 4096 max
                let nc in
                    pv-cop @ 0 == if nc halloc else pv-cop @ nc hrealloc end
                    pv-cop swap !
                    pv-copc nc !
                end
            end
            a pv-cop @ pv-copn @ + n copy-bytes
            pv-cop @ pv-copn @ + n + '\n' u8!
            pv-copn pv-copn @ n + 1 + !
            pv-lg @ if a n pv-line-log end
        end
    end
end

# A list's `[` (c) or `]` line of the body's ops, its label (taken for the
# `[`) after a byte 2 (the preview's line ends before it).
[* | c:int] -> [*]
word pv-list-line
    ct-tb-n @
    let c s in
        c tb-byte 2 tb-byte
        c '[' == if
            "L_list_" tb-append pv-lab @ 1 - tb-dec
        else
            pv-list-close-label tb-append
        end
        ct-tb s + ct-tb-n @ s - pv-cop-add
        ct-tb-n s !
    end
end

# The label of the list a `]` ends: its `[` line's, the innermost open
# one before it in the body's ops.
[*] -> [*, addr:ptr | n:int]
word pv-list-close-label
    pv-copn @ 0
    let p depth in
        while p 0 > do
            p 1 -
            let e in
                e
                while dup 0 > and-if pv-cop @ over + 1 - u8@ '\n' != end do 1 - end
                let st in
                    e st - 2 > and-if pv-cop @ st + 1 + u8@ 2 == end if
                        pv-cop @ st + u8@ ']' == if 1 depth+! end
                        pv-cop @ st + u8@ '[' == if
                            depth 0 == if pv-cop @ st + 2 + e st - 2 - ret end
                            -1 depth+!
                        end
                    end
                    st p!
                end
            end
        end
        "L_list_0"
    end
end

# The text made from start on, a line of the body's ops.
[* | start:int] -> [*]
word pv-cop-made
    let s in
        ct-tb s + ct-tb-n @ s - pv-cop-add
        ct-tb-n s !
    end
end

# An op going to a label or placing it (OP
# L_PREFIX_N), a line of the body's ops.
[*, op-addr:ptr, op-n:int, id:int | n:int] -> [*]
word pv-cop-lab
    let oa on id n in
        pv-c? if
            ct-tb-n @
            oa on tb-append 32 tb-byte "L_" tb-append id pv-prefix tb-append '_' tb-byte n tb-dec
            pv-cop-made
        end
    end
end

# A for loop's op (its labels L_for_loop_N and
# L_for_end_N+1).
[*, op-addr:ptr, op-n:int | n:int] -> [*]
word pv-cop-for
    let oa on n in
        pv-c? if
            ct-tb-n @
            oa on tb-append " {'loop': 'L_for_loop_" tb-append n tb-dec
            "', 'end': 'L_for_end_" tb-append n 1 + tb-dec "'}" tb-append
            pv-cop-made
        end
    end
end

# A $( )'s start or end in a quotation, its op (the op's name, a byte 1 before
# it).
[* | end?:bool] -> [*]
word pv-cop-unquote
    let e in
        pv-c? if
            ct-tb-n @ 1 tb-byte e if "unquote-end" else "unquote-begin" end tb-append pv-cop-made
        end
    end
end

# As many __let_leave ops.
[* | n:int] -> [*]
word pv-cop-leaves
    dup 0 > if for "__let_leave" pv-cop-add end else drop end
end

# The digits' buffer: the token's (40 at most), then at 64 the
# digits rounded.
[*] -> [* | addr:ptr]
word pv-dg
    pv-dgb @ 0 == if 128 halloc pv-dgb swap ! end
    pv-dgb @
end

# The double a literal's text reads as.
[*, addr:ptr | n:int] -> [* | bits:int]
word pv-float-bits
    tok @ tok-len @
    let a n ot on in
        tok a ! tok-len n !
        parse-float drop as int
        tok ot ! tok-len on !
    end
end

# A float literal's token, as the preview writes its value: the fewest of the
# double's own digits that read back as it (rounded from its exact value, as
# vb-round rounds; the literal's digits may round to another text of the same
# double).
[*, addr:ptr | n:int] -> [*]
word tb-pv-float
    over over pv-float-bits
    let a n bits in
        # (out of range: inf, or 0.0, as the double read is)
        bits 0x7fffffffffffffff band
        let mag in
            mag is? [0x7ff0000000000000 | 0] if
                bits 0 < if '-' tb-byte end
                mag 0 == if "0.0" else "inf" end tb-append ret
            end
            bits 0 < if '-' tb-byte end
            mag vb-digits
            let d dn dp in
                1
                let p in
                    begin
                        d dn dp p vb-round
                        let rd rn rp in
                            # (read back: D.DDDeX)
                            ct-tb-n @
                            let s in
                                rd u8@ tb-byte
                                rn 1 > if '.' tb-byte rd 1 + rn 1 - tb-append end
                                'e' tb-byte rp 1 - tb-dec
                                ct-tb s + ct-tb-n @ s - pv-float-bits mag ==
                                ct-tb-n s !
                            end
                            p 17 >= or if
                                # (the digits' values at pv-dg + 64, for tb-pv-g;
                                # --emit-ir: as Python's repr, positional up
                                # to 1e16)
                                rn for rd r@ 1 - + u8@ '0' - pv-dg 64 + r@ 1 - + swap u8! end
                                rn rp 1 - opt-ir @ if 16 else p end tb-pv-g
                                rd hfree d hfree ret
                            end
                            rd hfree
                        end
                        1 p+!
                    again
                end
            end
        end
    end
end

# The digits (pv-dg + 64) as %g writes them with that
# precision (count digits, trailing zeros taken off already), ".0" after
# them when they have no point or exponent.
[*, count:int, exp:int | prec:int] -> [*]
word tb-pv-g
    let cnt exp prec in
        exp -4 < exp prec >= or if
            pv-dg 64 + u8@ '0' + tb-byte
            cnt 1 > if
                '.' tb-byte
                1
                let j in
                    while j cnt < do pv-dg 64 + j + u8@ '0' + tb-byte 1 j+! end
                end
            end
            'e' tb-byte exp 0 < if '-' tb-byte else '+' tb-byte end
            exp abs
            dup 10 < if '0' tb-byte end
            tb-dec
            ret
        end
        exp 0 < if
            "0." tb-append
            0 exp - 1 - for '0' tb-byte end
            0
            let j in
                while j cnt < do pv-dg 64 + j + u8@ '0' + tb-byte 1 j+! end
            end
            ret
        end
        0
        let j in
            while j exp <= do
                j cnt < if pv-dg 64 + j + u8@ '0' + else '0' end tb-byte
                1 j+!
            end
            cnt exp 1 + > if
                '.' tb-byte
                while j cnt < do pv-dg 64 + j + u8@ '0' + tb-byte 1 j+! end
            else
                ".0" tb-append
            end
        end
    end
end

# The op of a float literal's token, its text.
[*, addr:ptr | n:int] -> [* | rec:StrRec]
word pv-float-text
    ct-tb-n @
    let a n s in
        a n tb-pv-float
        s tb-take
    end
end

# The name a label is shown by.
[* | label:int] -> [*]
word tb-pv-label
    let l in
        l 0 >= l pv-lmc @ < and if pv-lm @ l 8 * + @ else 0 end
        dup 0 == if
            drop "L_?" tb-append l tb-dec ret
        end
        let v in
            "L_" tb-append v 32 shr pv-prefix tb-append '_' tb-byte v 0xffffffff band tb-dec
        end
    end
end

# A label's text (n 0: l2s's label addr, named).
[*, addr:ptr | n:int] -> [*]
word tb-pv-target
    dup if tb-append else drop as int tb-pv-label end
end

# An op logged, as the preview writes it.
[* | rec:LogOp] -> [*]
word tb-pv-op
    dup lg-buf - LogOp.size /
    let r:LogOp i in
        i pv-sidec @ < if pv-side @ i 8 * + @ else 0 end
        dup if str-text tb-append ret end
        drop
        r.a@ r.n@
        let a n in
            r @
            match
                [1] => a tb-dec
                [2] => "\"\"" tb-append
                [3] => a n tb-append
                [4] => "branch_zero " tb-append a n tb-pv-target
                [5] => "jump " tb-append a n tb-pv-target
                [6] => "label " tb-append a n tb-pv-target
                [7] => "for_begin " tb-append a n tb-pv-loop
                [8] => "for_end " tb-append a n tb-pv-loop
                [9] => "ret" tb-append
                [17] => "err_ret" tb-append
                [10] => "match_select" tb-append
                [11] => "match_leave" tb-append
                [12] => '&' tb-byte a n tb-append
                [13] => '[' tb-byte
                [14] => ']' tb-byte
                [15] => "for_drop" tb-append
                [_] => "other" tb-append
            end
        end
    end
end

# A for loop's labels as its op shows them ({'loop': L, 'end': E}; the parser
# takes its end label right after its loop label).
[*, addr:ptr | n:int] -> [*]
word tb-pv-loop
    let a n in
        "{'loop': '" tb-append
        n if
            a n tb-append "', 'end': '" tb-append a n tb-append
        else
            a as int tb-pv-label "', 'end': '" tb-append
            a as int 0 >= a as int pv-lmc @ < and if pv-lm @ a as int 8 * + @ else 0 end
            let v in
                v if
                    "L_for_end_" tb-append v 0xffffffff band 1 + tb-dec
                else
                    "L_?" tb-append
                end
            end
        end
        "'}" tb-append
    end
end

# An op of a literal (its text cut at 80).
[* | rec:LogOp] -> [* | bool]
word pv-literal-op?
    dup LogOp.kind@
    let r k in
        k is? [1 | 2] if 1 ret end
        k 16 == if
            r lg-buf - LogOp.size /
            let i in
                i pv-sidec @ < if pv-side @ i 8 * + @ else 0 end
                dup if str-text drop u8@ '{' != else drop 0 end
            end
            ret
        end
        0
    end
end

# The ops logged between (offsets in the log), as the trace
# lists the ops an event added (12 of them).
[*, from:int | to:int] -> [*]
word tb-pv-emitted
    let from to in
        to from > if
            "   emitted:\n" tb-append
            to from - LogOp.size /
            let n in
                0
                let i in
                    while i n < i 12 < and do
                        "     - " tb-append
                        lg-buf from + i LogOp.[]
                        ct-tb-n @
                        let r:LogOp t in
                            r tb-pv-op
                            ct-tb-n @ t - 80 > r pv-literal-op? and if
                                ct-tb-n t 77 + ! "..." tb-append
                            end
                        end
                        '\n' tb-byte
                        1 i+!
                    end
                end
                n 12 > if
                    "     - ... (" tb-append n 12 - tb-dec " more)\n" tb-append
                end
            end
        end
    end
end

# A compile-time value as the trace shows it (at most 120
# characters).
[*, kind:int | payload:any] -> [*]
word tb-pv-value
    ct-tb-n @
    let k v s in
        k
        match
            [0] => v tb-dec
            [7] => "None" tb-append
            [1] => '"' tb-byte v str-text pv-esc-text '"' tb-byte
            [3] =>
                "Token(" tb-append v TokenValue.text@ str-text tb-append '@' tb-byte v TokenValue.line@ tb-dec
                ':' tb-byte v TokenValue.col@ 1 - tb-dec ')' tb-byte
            [2] => "list(len=" tb-append v CtList.count@ tb-dec ')' tb-byte
            [8] => "map(len=" tb-append v @ @ tb-dec ')' tb-byte
            [4] => "Syntax(len=" tb-append v syntax-tokens CtList.count@ tb-dec ')' tb-byte
            [9] => "RewriteHandle(" tb-append v tb-dec ')' tb-byte
            [10] => "TokenHookHandle(" tb-append v tb-dec ')' tb-byte
            [11] => "DefinitionHandle(" tb-append v def-handle-id tb-dec ')' tb-byte
            [_] => "<unprintable>" tb-append
        end
        ct-tb-n @ s - 120 > if
            ct-tb-n s 117 + ! "..." tb-append
        end
    end
end

# The compile-time stack as the trace shows it (its top 8 values,
# " | " between them; "(empty)").
[*] -> [* | rec:StrRec]
word pv-stack
    ct-tb-n @
    ct-sp @ ct-stack - 16 /
    let s n in
        n 0 == if
            "(empty)" tb-append
        else
            n 8 > if n 8 - else 0 end
            let first in
                n 8 > if "... (" tb-append n 8 - tb-dec " more)" tb-append end
                first
                let i in
                    while i n < do
                        i first > n 8 > or if " | " tb-append end
                        ct-stack i Value.[] val@ tb-pv-value
                        1 i+!
                    end
                end
            end
        end
        s tb-take
    end
end

# An event's first
# line ("N. KIND WORD @PATH:LINE:COLUMN").
[*, kind-addr:ptr, kind-n:int, word-addr:ptr, word-n:int, file:File, line:int | column:int] -> [*]
word tb-pv-head
    let ka kn wa wn f l c in
        pv-ev pv-ev @ 1 + !
        pv-ev @ tb-dec ". " tb-append ka kn tb-append 32 tb-byte wa wn tb-append
        " @" tb-append
        f if
            f file-abs-path norm-path str-text tb-append ':' tb-byte
        end
        l tb-dec ':' tb-byte c tb-dec '\n' tb-byte
    end
end

# An event's stacks.
[*, before:ptr | after:ptr] -> [*]
word tb-pv-stacks
    let b a in
        "   stack-before: " tb-append b str-text tb-append '\n' tb-byte
        "   stack-after:  " tb-append a str-text tb-append '\n' tb-byte
    end
end

# The event made from start on goes to the trace.
[* | start:int] -> [*]
word pv-event-done
    let s in
        ct-tb s + ct-tb-n @ s - pv-tr-add
        ct-tb-n s !
    end
end

# The tokens of the text between, as the parser reads them,
# each " LEXEME".
[*, ptr | ptr] -> [*]
word tb-pv-tokens-read
    lex-state ltok @ ltok-len @ ltok-line @ ltok-file @ tok-count @
    let st en c e l d mf t n tl lt ll lln lf tc in
        cur st ! src-end en ! mfloor mdepth @ !
        begin
            token
            tok-len @ 0 == if break end
            32 tb-byte tok @ tok-len @ tb-append
        again
        c e l d mf t n tl lex-leave
        ltok lt ! ltok-len ll ! ltok-line lln ! ltok-file lf ! tok-count tc !
    end
end

# (a text read on its own: none of its tokens is a place the parser
# can be put at)
[*, start:ptr | end:ptr] -> [*]
word tb-pv-tokens
    pl-off @ pl-off 1 ! >r tb-pv-tokens-read r> pl-off swap !
end

# A compile-time word run for
# `compile-time WORD`; with --preview, its event.
[*, entry:Entry, name-addr:ptr, name-n:int | line:int] -> [*]
word pv-ct-run
    opt-prev @ lg-mute @ 0 == and not if drop drop drop 0 ct-invoke ret end
    pv-stack
    let e a n l before in
        pv-snap 1 ! e 0 ct-invoke pv-snap 0 !
        ct-tb-n @
        let s in
            "compile-time" a n file @ l a col-of 1 - tb-pv-head
            "   consumed: " tb-append a n tb-append '\n' tb-byte
            before pv-after @ tb-pv-stacks
            pv-indef @ if "   emitted:\n     - " tb-append a n tb-append '\n' tb-byte end
            s pv-event-done
        end
    end
end

# The run of the immediate word whose run emitted the text the token is
# in (see emit-rec; 0: the token is in a file, or in text no immediate
# word's run emitted).
[*] -> [* | rec:WordRun]
word tok-emitter
    file @ and-if tok @ file @ File.start@ >= tok @ file @ File.end@ < and end if 0 ret end
    mdepth @
    let m in
        while m 47 shr 0 > do
            m 0x7fffffffffff band
            let f:InputFrame in
                f.emitter@ if f.emitter@ ret end
                f.depth@ m!
            end
        end
        0
    end
end

# The run of the immediate word at the token: in text an immediate word
# emitted, the place is that one's, a file's.
[* | entry:Entry] -> [* | rec:WordRun]
word emit-rec
    tok-emitter WordRun.size ct-alloc
    let e o:WordRun r:WordRun in
        e r.entry! o r.by!
        o if
            o.file@ r.file! o.line@ r.line! o.col@ r.col! o.len@ r.len!
        else
            tok-place
            r.file! 1 + r.col! r.line! tok-len @ r.len!
        end
        r
    end
end

# An immediate word run where the parser meets it (see imm-run-body); the
# text it emits knows it (emit-src).
[* | entry:Entry] -> [*]
word imm-run
    emit-src @ over emit-rec emit-src swap !
    let o in
        own-enter >r
        imm-run-body
        r> own-leave
        emit-src o !
    end
end

# An immediate word run where the parser meets it; with
# --preview, its event (the tokens it read, the stack, the ops it added).
[* | entry:Entry] -> [*]
word imm-run-body
    opt-prev @ lg-mute @ 0 == and not if 0 ct-invoke ret end
    pv-stack cur @ mdepth @ 47 shr lg-n @ lg-on @ tok-place pv-copn @ 16 Span.size * halloc
    let e:Entry before c0 d0 n0 lo l c f cn lv:Span in
        # (the inputs it may read, its own and up to 15 under it: where
        # each is, where it ends)
        c0 lv.at! src-end @ lv.end!
        1
        let i in
            while i 16 < and-if i d0 <= end do
                d0 i - 1 + in-frame
                let m:InputFrame in
                    lv i Span.[] dup m.cur@ Span.at! m.end@ Span.end!
                end
                1 i+!
            end
        end
        pv-snap 1 ! e 0 ct-invoke pv-snap 0 !
        ct-tb-n @
        let s in
            "immediate" e.name@ e.name_len@ f l c tb-pv-head
            # (the tokens it read: each input from where it was to where it
            # is (or was when the text it emitted was put before it), going
            # on to the input under it when it read one to its end; to the
            # end of one that is another's now)
            ct-tb-n @ "   consumed:" tb-append ct-tb-n @
            let m0 m1 in
                0
                let i in
                    while i 16 < and-if i d0 <= end do
                        d0 i -
                        lv i Span.[] dup Span.at@ swap Span.end@
                        let k st en in
                            mdepth @ 47 shr k > if
                                k 1 + in-frame InputFrame.cur@
                            else
                                mdepth @ 47 shr k == if cur @ else en end
                            end
                            dup st < over en > or if drop en end
                            let p in
                                p st > if st p tb-pv-tokens end
                                p en < if 16 i! else 1 i+! end
                            end
                        end
                    end
                end
                ct-tb-n @ m1 == if ct-tb-n m0 ! else '\n' tb-byte end
            end
            lv hfree
            before pv-after @ tb-pv-stacks
            lo if n0 lg-n @ tb-pv-emitted end
            pv-c? if cn pv-copn @ tb-pv-emitted-text end
            s pv-event-done
        end
    end
end

# addr', or 0: the address in a file's text of the token a rewrite's or a
# macro's text at addr stands for (the first one it replaced).
[* | addr:ptr] -> [* | addr:ptr]
word xr-origin
    # (each one back to an earlier text: as many as expansions nest)
    1 20 shl
    let a k in
        while k 0 > do
            -1 k+!
            a addr-file if a ret end
            a xr-find
            dup 0 == if ret end
            Region.trig@ a!
        end
        0
    end
end

# The token's place (of one compile-time code injected, a macro expanded or
# the compiler made: where its text came from).
[*] -> [*, line:int, col:int | file:File]
word tok-place
    file @ and-if tok @ file @ File.start@ >= tok @ file @ File.end@ < and end if
        tok-line @ tok-column 1 - file @ ret
    end
    tok @ addr-place
    let pf pa in
        pf if pf pa file-line-of pa col-of 1 - pf ret end
    end
    tok @ xr-origin
    dup if
        dup addr-file
        let pa pf in pf pa file-line-of pa col-of 1 - pf ret end
    end
    drop
    tok-line @ tok-column 1 - file @
end

# ct-def-predeclare-all, an immediate word: run, and with --preview its
# event.
[*] -> [*]
word pv-predeclare
    opt-prev @ lg-mute @ 0 == and not if predeclare-now ret end
    pv-stack tok-place
    let before l c f in
        predeclare-now
        ct-tb-n @
        let s in
            "immediate" "ct-def-predeclare-all" f l c tb-pv-head
            before pv-stack tb-pv-stacks
            s pv-event-done
        end
    end
end

# The ops a compile-time body's text gained (pv-cop from from
# to to), as the trace lists them.
[*, from:int | to:int] -> [*]
word tb-pv-emitted-text
    let from to in
        to from > if
            "   emitted:\n" tb-append
            0 from
            let i p in
                while p to < do
                    p
                    while pv-cop @ p + u8@ '\n' != do 1 p+! end
                    let st in
                        i 12 < if
                            "     - " tb-append
                            pv-cop @ st + p st - pv-visible
                            let a n in
                                a u8@
                                let c in
                                    n 80 > c is? ['"' | '-' | '0'..'9'] and if
                                        a 77 tb-append "..." tb-append
                                    else
                                        a n tb-append
                                    end
                                end
                            end
                            '\n' tb-byte
                        end
                    end
                    1 p+! 1 i+!
                end
                i 12 > if
                    "     - ... (" tb-append i 12 - tb-dec " more)\n" tb-append
                end
            end
        end
    end
end

# The text of an op compile-time code emits, as
# the preview writes it.
[*, rec:StrRec, kind:int | payload:any] -> [* | rec:StrRec]
word pv-ct-op-text
    ct-tb-n @
    let r k v s in
        r str-text
        let a n in
            a n "for_begin" s= a n "for_end" s= or if
                k v loop-labels
                let la ln ea en in
                    a n tb-append " {'loop': '" tb-append la ln tb-append
                    "', 'end': '" tb-append ea en tb-append "'}" tb-append
                end
            elif a n "literal" s= if
                k 0 == if v tb-dec else
                k 1 == if '"' tb-byte v str-text pv-esc-text '"' tb-byte else
                    a n tb-append
                end end
            elif a n "word_ptr" s= k 1 == and if
                '&' tb-byte v str-text tb-append
            elif a n "word" s= k 1 == and if
                v str-text tb-append
            elif a n "label" s= a n "jump" s= or a n "branch_zero" s= or k 1 == and if
                a n tb-append 32 tb-byte v str-text tb-append
            elif a n "list_begin" s= if
                '[' tb-byte
            elif a n "list_end" s= if
                ']' tb-byte
            else
                a n tb-append
            end
        end
        s tb-take
    end
end

# The op text of a quotation's token in a word's body: each $( )'s code
# between unquote-begin and unquote-end, then syntax (ops after the first on
# lines of their own).
[*, addr:ptr | n:int] -> [* | rec:StrRec]
word pv-quote-text
    ct-tb-n @
    let a n s in
        a n tb-pv-quote
        ct-tb s + 5 + ct-tb-n @ s - 5 - ct-str
        ct-tb-n s !
    end
end

# A quotation's ops, each after a newline and an indent.
[*, addr:ptr | n:int] -> [*]
word tb-pv-quote
    let a n in
        a 1 + n 2 -
        let p k in
            while k 0 > do
                p u8@ '\\' == k 1 > and if
                    2 p+! -2 k+!
                elif p u8@ '$' == k 1 > and and-if p 1 + u8@ '(' == end if
                    p 2 + k 2 - splice-length
                    let m in
                        "\n    " tb-append 1 tb-byte "unquote-begin" tb-append
                        p 2 + dup m + tb-pv-code
                        "\n    " tb-append 1 tb-byte "unquote-end" tb-append
                        m 3 + p+! k m - 3 - k!
                    end
                else
                    1 p+! -1 k+!
                end
            end
        end
        "\n    syntax" tb-append
    end
end

# The ops of a $( )'s code, each after a newline and an
# indent (its tokens read again: literals as their values, other tokens
# as themselves).
[*, ptr | ptr] -> [*]
word tb-pv-code-read
    lex-state ltok @ ltok-len @ ltok-line @ ltok-file @ tok-count @
    let st en c e l d mf t n tl lt ll lln lf tc in
        cur st ! src-end en ! mfloor mdepth @ !
        begin
            token
            tok-len @ 0 == if break end
            quote-tok? if
                tok @ tok-len @ tb-pv-quote
            else
                "\n    " tb-append
                tok @ u8@ '"' == if
                    tok @ tok-len @ tb-pv-string
                elif tok @ u8@ '\'' == if
                    char-value tb-dec
                elif parse-number if
                    tb-dec
                else
                    drop
                    parse-float nip if
                        tok @ tok-len @ tb-pv-float
                    else
                        tok @ tok-len @ tb-append
                    end
                end
            end
        again
        c e l d mf t n tl lex-leave
        ltok lt ! ltok-len ll ! ltok-line lln ! ltok-file lf ! tok-count tc !
    end
end

# (a text read on its own: none of its tokens is a place the parser
# can be put at)
[*, start:ptr | end:ptr] -> [*]
word tb-pv-code
    pl-off @ pl-off 1 ! >r tb-pv-code-read r> pl-off swap !
end

# An identifier's token? (a letter or _, then letters, digits
# and _: the root file's names are such).
[*, addr:ptr | n:int] -> [* | bool]
word pv-ident?
    let a n in
        n 0 == if 0 ret end
        a u8@ is? ['a'..'z' | 'A'..'Z'] a u8@ '_' == or not if 0 ret end
        n for
            a n + r@ - u8@
            let c in
                c is_alnum? c '_' == or not if 0 ret end
            end
        end
        1
    end
end

# The names the root file defines (pv-fo; pv-fon -1: none, and the preview
# shows every definition): in its tokens, the name after each of word, :asm,
# :py, macro, struct, cstruct and cunion, and the first identifier of the two
# after extern.
[*] -> [*]
word pv-focus
    pv-fon -1 !
    in-path @ 0 == if ret end
    in-path @ file-read
    let a n in
        a 0 == if ret end
        # (the tokens)
        0 0 a a n +
        let toks nt p e in
            0
            let cap in
                begin
                    p e et-next
                    dup 0 == if 2drop break end
                    let ta tn in
                        nt cap >= if
                            cap 2 * 2048 max
                            let nc in
                                toks 0 == if nc Text.size * halloc else toks nc Text.size * hrealloc end
                                toks! nc cap!
                            end
                        end
                        toks nt Text.[] dup ta Text.at! tn Text.len!
                        1 nt+!
                        ta tn + p!
                    end
                again
            end
            0 0
            let i any in
                while i nt < do
                    toks i Text.[] dup Text.at@ swap Text.len@
                    let la ln in
                        la ln "word" s= la ln ":asm" s= or la ln ":py" s= or
                        la ln "macro" s= or la ln "struct" s= or la ln "cstruct" s= or
                        la ln "cunion" s= or
                        let definer in
                            definer la ln "extern" s= or if
                                i 1 +
                                let k in
                                    while k nt < and-if k i definer if 1 else 2 end + <= end do
                                        toks k Text.[] dup Text.at@ swap Text.len@
                                        let ca cn in
                                            ca cn pv-ident? if
                                                pv-fo pv-foc any 2 * 1 + pv-ensure
                                                pv-fo @ any Text.[] dup ca Text.at! cn Text.len!
                                                1 any+!
                                                nt k!
                                            else
                                                definer if nt k! else 1 k+! end
                                            end
                                        end
                                    end
                                end
                                definer if 1 i+! end
                            end
                        end
                    end
                    1 i+!
                end
                any if pv-fon any ! end
            end
            toks if toks hfree end
        end
    end
end

# A name shown (one the root file defines, or every name).
[*, addr:ptr | n:int] -> [* | bool]
word pv-shown?
    let a n in
        pv-fon @ 0 < if 1 ret end
        pv-fon @ for
            pv-fo @ r@ 1 - Text.[] dup Text.at@ swap Text.len@ a n s= if 1 ret end
        end
        0
    end
end

# A definition read while the root file was: one its text does not name as
# pv-focus reads names (do-it), or one compile-time code made there (an
# immediate word's, a macro's).  Not a struct's own words, nor the ones the
# compiler reads for a check (__l2_...).
[* | entry:Entry] -> [* | bool]
word pv-made?
    let e:Entry in
        e.name_len@ 5 > if e.name@ 5 "__l2_" s= if 0 ret end end
        e.flags@ 0x800000 band 0 == e lw-rec Def.file@ main-file @ == and
    end
end

# A section of the output's lines
# compile-time code made (# TITLE, then "#   LINE" each).
[*, addr:ptr, n:int, title-addr:ptr, title-n:int | always:bool] -> [*]
word tb-pv-lines
    let a n ta tn always in
        n 0 > always or if
            ta tn tb-append '\n' tb-byte
            0
            let i in
                while i n < do
                    i
                    while i n < and-if a i + u8@ '\n' != end do 1 i+! end
                    let st in
                        "#   " tb-append a st + i st - tb-append '\n' tb-byte
                    end
                    1 i+!
                end
            end
            '\n' tb-byte
        end
    end
end

# A definition's flags, as the preview lists them.
[* | entry:Entry] -> [*]
word tb-pv-flags
    dup Entry.flags@
    # (compile-only only as declared: a word made so by a compile-only word
    # it uses is a word until it is emitted)
    taints 2 pick dict - Entry.size / Taint.[] Taint.has@ 1 == if -5 band end
    dup 0x4000000 band if -5 band end
    let e fl in
        fl 1 band fl 4 band or fl 2048 band or e pv-inline? or if
            "# flags:" tb-append
            fl 1 band if " immediate" tb-append end
            fl 4 band if " compile-only" tb-append end
            fl 2048 band if " runtime-only" tb-append end
            e pv-inline? if " inline" tb-append end
            '\n' tb-byte
        end
    end
end

# An inline definition (inline word or inline :asm; a
# struct's words count as words).
[* | entry:Entry] -> [* | bool]
word pv-inline?
    dup Entry.flags@
    let e:Entry fl in
        fl 0x800000 band if 0 ret end
        fl 16 band if fl 128 band 0 != ret end
        e.kind@ is? [2 | 3]
    end
end

# An :asm body's lines, each indented.
[*, addr:ptr | n:int] -> [*]
word tb-pv-body
    let a n in
        n 0 == if "    \n" tb-append end
        0
        let i in
            while i n < do
                i
                while i n < and-if a i + u8@ '\n' != end do 1 i+! end
                let st in
                    "    " tb-append a st + i st - tb-append '\n' tb-byte
                end
                1 i+!
            end
        end
    end
end

# An :asm definition, as the preview writes it.
[* | entry:any] -> [*]
word tb-pv-asm
    let e:Entry in
        ":asm " tb-append e.name@ e.name_len@ tb-append " {\n" tb-append
        e.asmtext@ dup if str-text else drop 0 0 end tb-pv-body
        "}\n;\n" tb-append
        e tb-pv-flags
        '\n' tb-byte
    end
end

# The built-in syscall's body as the preview shows it (the tests' recorded
# text; the one written takes the count in one load).
[*] -> [*, addr:ptr | n:int]
word pv-syscall-text
    "    mov rax, [r12]\n    add r12, 8\n    mov rcx, [r12]\n    add r12, 8\n    cmp rcx, 6\n    jle .sys_args\n    mov rcx, 6\n.sys_args:\n    cmp rcx, 6\n    jl .arg5\n    mov r9, [r12]\n    add r12, 8\n.arg5:\n    cmp rcx, 5\n    jl .arg4\n    mov r8, [r12]\n    add r12, 8\n.arg4:\n    cmp rcx, 4\n    jl .arg3\n    mov r10, [r12]\n    add r12, 8\n.arg3:\n    cmp rcx, 3\n    jl .arg2\n    mov rdx, [r12]\n    add r12, 8\n.arg2:\n    cmp rcx, 2\n    jl .arg1\n    mov rsi, [r12]\n    add r12, 8\n.arg1:\n    cmp rcx, 1\n    jl .do_syscall\n    mov rdi, [r12]\n    add r12, 8\n.do_syscall:\n    syscall\n    sub r12, 8\n    mov [r12], rax\n"
end

# A word's definition, its ops (the text of them for a
# compile-time body, else the ops logged), as the preview writes it.
[*, entry:Entry | text:StrRec] -> [*]
word tb-pv-word
    over lw-rec
    let e:Entry t r:Def in
        "word " tb-append e.name@ e.name_len@ tb-append '\n' tb-byte
        t if
            t str-text
            let a n in
                0
                let i in
                    while i n < do
                        i
                        while a i + u8@ '\n' != do 1 i+! end
                        let st in
                            "    " tb-append a st + i st - pv-visible tb-append '\n' tb-byte
                        end
                        1 i+!
                    end
                end
            end
        elif r.logged@ if
            r.ops@
            let p:LogOp in
                while p r.ops_end@ < do
                    "    " tb-append p tb-pv-op '\n' tb-byte
                    LogOp.size p+!
                end
            end
        end
        "end\n" tb-append
        e tb-pv-flags
        '\n' tb-byte
    end
end

# The transformed source (the sections of the output compile-time code
# made, the root file's definitions), its trailing blanks taken off.
[*] -> [*]
word tb-pv-source
    pv-focus
    ct-tb-n @
    let s in
        ct-pre ct-pre-n @ "# text preamble fragments" 0 tb-pv-lines
        ct-data ct-data-n @ "# data fragments" 0 tb-pv-lines
        bss-set @ if ct-bss ct-bss-n @ "# runtime bss buffer" 1 tb-pv-lines end
        # (the built-in syscall, the first form)
        "syscall" pv-shown? if
            ":asm syscall {\n" tb-append pv-syscall-text tb-pv-body
            "}\n;\n" tb-append dict tb-pv-flags '\n' tb-byte
        end
        0
        let i in
            while i pv-fmn @ < do
                pv-fm @ i ShownDef.[] dup ShownDef.entry@ swap ShownDef.kind@
                let e:Entry k in
                    e.name@ e.name_len@ pv-shown? or-if e pv-made? end if
                        k 1 == if e tb-pv-asm else e k as StrRec tb-pv-word end
                    end
                end
                1 i+!
            end
        end
        while ct-tb-n @ s > and-if ct-tb ct-tb-n @ + 1 - u8@ is? ['\n' | 32] end do
            ct-tb-n ct-tb-n @ 1 - !
        end
    end
end

# --preview's report, on stdout.
[*] -> [*]
word pv-print
    ct-tb-n @
    let s in
        "[preview] compile-time execution trace:\n" tb-append
        while pv-trn @ 0 > and-if pv-tr @ pv-trn @ + 1 - u8@ '\n' == end do pv-trn pv-trn @ 1 - ! end
        pv-trn @ if
            pv-tr @ pv-trn @ tb-append '\n' tb-byte
        else
            "# (no compile-time execution events)\n" tb-append
        end
        "[preview] transformed source (post-macro + post-compile-time):\n" tb-append
        ct-tb-n @
        let t in
            tb-pv-source
            ct-tb-n @ t == if "# (no transformed forms)" tb-append end
        end
        '\n' tb-byte
        "[preview] end\n" tb-append
        1 ct-tb s + ct-tb-n @ s - write-all
        ct-tb-n s !
    end
end
