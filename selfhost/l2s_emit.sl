# Of l2s.sl, the compiler, which imports this file in its place: --preview, --emit-ir,
# --emit-tokens, custom frontends.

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

[*] -> [* | p:ptr:rax]
inline :asm opt-prev { lea rax, [rel l2s_vars + 0x1800] } ;     # --preview
[*] -> [* | p:ptr:rax]
inline :asm pv-tr { lea rax, [rel l2s_vars + 0x1808] } ;        # the trace: its text (halloc'd), length
[*] -> [* | p:ptr:rax]
inline :asm pv-trn { lea rax, [rel l2s_vars + 0x1810] } ;       # and capacity
[*] -> [* | p:ptr:rax]
inline :asm pv-trc { lea rax, [rel l2s_vars + 0x1818] } ;
[*] -> [* | p:ptr:rax]
inline :asm pv-ev { lea rax, [rel l2s_vars + 0x1820] } ;        # the trace's events
[*] -> [* | p:ptr:rax]
inline :asm pv-lab { lea rax, [rel l2s_vars + 0x1828] } ;       # the count of the shown labels
[*] -> [* | p:ptr:rax]
inline :asm pv-lm { lea rax, [rel l2s_vars + 0x1830] } ;        # the shown name of each label (prefix
[*] -> [* | p:ptr:rax]
inline :asm pv-lmc { lea rax, [rel l2s_vars + 0x1838] } ;       # << 32 | count; 0: none), its cells
[*] -> [* | p:ptr:rax]
inline :asm pv-side { lea rax, [rel l2s_vars + 0x1840] } ;      # the text of each op logged (a string
[*] -> [* | p:ptr:rax]
inline :asm pv-sidec { lea rax, [rel l2s_vars + 0x1848] } ;     # record; 0: the op's own), its cells
[*] -> [* | p:ptr:rax]
inline :asm pv-pend { lea rax, [rel l2s_vars + 0x1850] } ;      # the text of the next op logged (0: none)
[*] -> [* | p:ptr:rax]
inline :asm pv-fm { lea rax, [rel l2s_vars + 0x1858] } ;        # the definitions shown (ShownDef),
[*] -> [* | p:ptr:rax]
inline :asm pv-fmc { lea rax, [rel l2s_vars + 0x1860] } ;       # its cells and
[*] -> [* | p:ptr:rax]
inline :asm pv-fmn { lea rax, [rel l2s_vars + 0x1868] } ;       # their number
[*] -> [* | p:ptr:rax]
inline :asm pv-snap { lea rax, [rel l2s_vars + 0x1870] } ;      # set: ct-invoke keeps the compile-time
[*] -> [* | p:ptr:rax]
inline :asm pv-after { lea rax, [rel l2s_vars + 0x1878] } ;     # stack its word leaves (its text)
[*] -> [* | p:ptr:rax]
inline :asm pv-fo { lea rax, [rel l2s_vars + 0x1880] } ;        # the names the root file defines
[*] -> [* | p:ptr:rax]
inline :asm pv-foc { lea rax, [rel l2s_vars + 0x1888] } ;       # (Text), its cells and
[*] -> [* | p:ptr:rax]
inline :asm pv-fon { lea rax, [rel l2s_vars + 0x1890] } ;       # their number (-1: none, all shown)
[*] -> [* | p:ptr:rax]
inline :asm pv-indef { lea rax, [rel l2s_vars + 0x1898] } ;     # compile-time WORD is in a definition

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

# The if_end label of an if of an else-chain split into blocks
# (the innermost closes first: the last of those reserved), else the next.
[* | label:int] -> [*]
word pv-chain-name
    pv-res @ 0xffff band
    let l k in
        k 0 > if
            pv-lm pv-lmc l pv-ensure
            pv-lm @ l 8 * + 2 32 shl pv-res @ 16 shr k + 1 - bor !
            pv-res pv-res @ 1 - !
        else
            l 2 pv-name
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
# (__wl_D_K: D frames out, cell K).
[* | i:int] -> [*]
word pv-local-text
    locals entry
    let e:Local in
        ct-tb-n @ "__wl_" tb-append wdepth @ e.depth@ - tb-dec '_' tb-byte e.cell@ tb-dec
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

[*] -> [* | p:ptr:rax]
inline :asm pv-dgb { lea rax, [rel l2s_vars + 0x18a0] } ;       # the digits (halloc'd, 128 bytes)

[*] -> [* | p:ptr:rax]
inline :asm pv-ctx { lea rax, [rel l2s_vars + 0x18a8] } ;       # the body is read for its ops (a
                                        # compile-time word's or a macro's, at its
                                        # definition): its labels counted, its ops' text kept
[*] -> [* | p:ptr:rax]
inline :asm pv-cop { lea rax, [rel l2s_vars + 0x18b0] } ;       # that text (halloc'd), its length and
[*] -> [* | p:ptr:rax]
inline :asm pv-copn { lea rax, [rel l2s_vars + 0x18b8] } ;      # capacity
[*] -> [* | p:ptr:rax]
inline :asm pv-copc { lea rax, [rel l2s_vars + 0x18c0] } ;
[*] -> [* | p:ptr:rax]
inline :asm pv-cchain { lea rax, [rel l2s_vars + 0x18c8] } ;    # the else being read: its chain's end label (+1)
[*] -> [* | p:ptr:rax]
inline :asm pv-cb { lea rax, [rel l2s_vars + 0x18d0] } ;        # the innermost loop of the body: its first and
[*] -> [* | p:ptr:rax]
inline :asm pv-ce { lea rax, [rel l2s_vars + 0x18d8] } ;        # end labels, its kind (1 while, 2 begin, 3 for,
[*] -> [* | p:ptr:rax]
inline :asm pv-ck { lea rax, [rel l2s_vars + 0x18e0] } ;        # 0 none) and the let blocks open around it
[*] -> [* | p:ptr:rax]
inline :asm pv-cfb { lea rax, [rel l2s_vars + 0x18e8] } ;       # (above 8 bits), a for's break and continue
[*] -> [* | p:ptr:rax]
inline :asm pv-cfc { lea rax, [rel l2s_vars + 0x18f0] } ;       # labels (-1: none yet)
[*] -> [* | p:ptr:rax]
inline :asm pv-res { lea rax, [rel l2s_vars + 0x18f8] } ;       # the if_end labels taken for an else-chain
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

[*] -> [* | p:ptr:rax]
inline :asm pv-lg { lea rax, [rel l2s_vars + 0x1ef8] } ;    # the ops of a compile-time word's body logged
       # (its stack effects checked as a definition's)

# pv-eager, the body's ops logged as the definition being read's (not
# with --preview: its own text of them).
[* | rec:CtBody] -> [* | text:StrRec]
word ct-eager-logged
    # (logged with --preview and --emit-ir too: ct-definition-body reads it)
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
        # (the line beside its record: ct-definition-body reads a value's,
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

# As many __with_leave ops.
[* | n:int] -> [*]
word pv-cop-leaves
    dup 0 > if for "__with_leave" pv-cop-add end else drop end
end

# A loop of the body starts (the outer loop's state saved), its labels
# taken (a for's break and continue at the first).
[* | kind:int] -> [*, cb:int, ce:int, ck:int, cfb:int | cfc:int]
word pv-cloop-enter
    let k in
        pv-cb @ pv-ce @ pv-ck @ pv-cfb @ pv-cfc @
        pv-ck cg-wdepth @ 8 shl k bor ! pv-cfb -1 ! pv-cfc -1 !
        pv-c? if pv-cb pv-clab ! pv-ce pv-clab ! else pv-cb -1 ! pv-ce -1 ! end
    end
end

# The loop ends (the outer loop's state, saved by pv-cloop-enter, put back).
[*, cb:int, ce:int, ck:int, cfb:int | cfc:int] -> [*]
word pv-cloop-leave
    pv-cfc swap ! pv-cfb swap ! pv-ck swap ! pv-ce swap ! pv-cb swap !
end

# A break or continue of the body's innermost loop: its ops
# (the let blocks and matches it leaves, and the jump).
[* | break?:bool] -> [*]
word pv-cop-exit
    let b in
        pv-c? pv-ck @ 255 band 0 != and if
            cg-wdepth @ pv-ck @ 8 shr - pv-cop-leaves
            cg-mdepth @ cg-loopm @ - dup 0 > if for "match_leave" pv-cop-add end else drop end
            pv-ck @ 255 band
            let k in
                k 3 == if
                    b if
                        "for_drop" pv-cop-add
                        pv-cfb @ 0 < if pv-cfb pv-clab ! end
                        "jump" 10 pv-cfb @ pv-cop-lab
                    else
                        pv-cfc @ 0 < if pv-cfc pv-clab ! end
                        "jump" 11 pv-cfc @ pv-cop-lab
                    end
                else
                    b if
                        "jump" k 1 == if 6 else 7 end pv-ce @ pv-cop-lab
                    else
                        "jump" 5 pv-cb @ pv-cop-lab
                    end
                end
            end
        else
            # (the labels counted still)
            pv-c? pv-ck @ 255 band 3 == and if
                b if
                    pv-cfb @ 0 < if pv-cfb pv-clab ! end
                else
                    pv-cfc @ 0 < if pv-cfc pv-clab ! end
                end
            end
        end
    end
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

# ct-definition-predeclare-all, an immediate word: run, and with --preview its
# event.
[*] -> [*]
word pv-predeclare
    opt-prev @ lg-mute @ 0 == and not if predeclare-now ret end
    pv-stack tok-place
    let before l c f in
        predeclare-now
        ct-tb-n @
        let s in
            "immediate" "ct-definition-predeclare-all" f l c tb-pv-head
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

# ---- --emit-ir: the definitions' ops ---------------------------------------
#
# The definitions' ops are printed once the program is read, before the passes
# and the emission, and nothing is built.  They are the ops logged for
# --preview (with its names of labels and let frames' words).

[*] -> [* | p:ptr:rax]
inline :asm opt-ir { lea rax, [rel l2s_vars + 0x22e8] } ;       # --emit-ir

# A string literal's text as --preview has it (\\, \" and \n
# escaped already), in double quotes, escaped.
[*, addr:ptr | n:int] -> [*]
word tb-ir-escaped
    let a n in
        '"' tb-byte
        0
        let i in
            while i n < do
                a i + u8@
                let c in
                    c '\\' == i 1 + n < and if
                        c tb-byte a i + 1 + u8@ tb-byte 1 i+!
                    elif c '\t' == if "\\t" tb-append else
                    c '\r' == if "\\r" tb-append else
                    c 0xff == if
                        # (a \0, tagged 1, or a 0xff byte, tagged 2)
                        i 1 + n < if a i + 1 + u8@ else 0 end
                        let g in
                            g 2 == if c tb-byte else "\\x00" tb-append end
                            g is? [1 | 2] if 1 i+! end
                        end
                    else
                    c 32 < c 127 == or if
                        "\\x" tb-append
                        c 4 shr "0123456789abcdef" drop + u8@ tb-byte
                        c 15 band "0123456789abcdef" drop + u8@ tb-byte
                    else
                        c tb-byte
                    end end end end
                end
                1 i+!
            end
        end
        '"' tb-byte
    end
end

# A string literal's text (as --preview has it: in double quotes),
# escaped.
[* | text:StrRec] -> [*]
word tb-ir-string
    dup if
        str-text
        let sa sn in
            sn 2 >= and-if sa u8@ '"' == end
            if sa 1 + sn 2 - tb-ir-escaped else sa sn tb-append end
        end
    else
        drop "\"\"" tb-append
    end
end

# A float literal's op, or a list's of the bss.
[* | text:StrRec] -> [*]
word tb-ir-literal
    dup if
        str-text
        over u8@ '{' == if 2drop "bss_list_literal" tb-append ret end
        "literal " tb-append tb-append
    else
        drop "literal" tb-append
    end
end

# The label number the list_begin before this list_end took (its definition's
# ops from start).
[*, rec:LogOp | start:LogOp] -> [* | l:int]
word ir-list-label
    let r start in
        0
        let depth in
            r LogOp.size -
            let p:LogOp in
                while p start >= do
                    p.kind@ 14 == if 1 depth+! end
                    p.kind@ 13 == if
                        depth 0 == if p.a@ ret end
                        -1 depth+!
                    end
                    p LogOp.size - p!
                end
            end
        end
        -1
    end
end

# An op logged, as --emit-ir writes it.
[*, rec:LogOp | start:LogOp] -> [*]
word tb-ir-op
    over lg-buf - LogOp.size /
    let r:LogOp start i in
        i pv-sidec @ < if pv-side @ i 8 * + @ else 0 end
        r.a@ r.n@
        let side a n in
            r @
            match
                [1] => "literal " tb-append a tb-dec
                [2] => "literal " tb-append side tb-ir-string
                [3] => a u8@ '`' == if
                           # (a quotation: its $( )s' code, then syntax)
                           side if
                               ct-tb-n ct-tb-n @ 2 - !
                               side tb-ir-ct-text
                               ct-tb-n ct-tb-n @ 1 - !
                           else
                               "syntax" tb-append
                           end
                       else
                           "word " tb-append side if side str-text else a n end tb-append
                       end
                [4] => "branch_zero " tb-append a n tb-pv-target
                [5] => "jump " tb-append a n tb-pv-target
                [6] => "label " tb-append a n tb-pv-target
                [7] => "for_begin " tb-append a n side tb-ir-loop-side
                [8] => "for_end " tb-append a n side tb-ir-loop-side
                [9] => "ret" tb-append
                [10] => "match_select" tb-append
                [11] => "match_leave" tb-append
                [12] => "word_ptr " tb-append a n tb-append
                [13] => "list_begin L_list_" tb-append a tb-dec
                [14] => "list_end L_list_" tb-append r start ir-list-label tb-dec
                [15] => "for_drop" tb-append
                [16] => side tb-ir-literal
                [_] => "other" tb-append
            end
        end
    end
end

# A for loop's labels as --emit-ir writes them; the end label in the op's text
# (side) when compile-time code gave it.
[*, addr:ptr, n:int | side:StrRec] -> [*]
word tb-ir-loop-side
    dup 0 == if drop tb-ir-loop ret end
    str-text
    let a n sa sn in
        0
        let i in
            while i 8 + sn <= and-if sa i + 8 "'end': '" s= not end do 1 i+! end
            i 8 + sn > if a n tb-ir-loop ret end
            a n tb-append ' ' tb-byte
            sa i + 8 +
            let p in
                while p u8@ '\'' != p sa sn + < and do p u8@ tb-byte 1 p+! end
            end
        end
    end
end

# A for loop's labels as --emit-ir writes them (its end label taken right
# after its loop label).
[*, addr:ptr | n:int] -> [*]
word tb-ir-loop
    let a n in
        n if
            a n tb-append ' ' tb-byte a n tb-append
        else
            a as int tb-pv-label ' ' tb-byte
            a as int 0 >= a as int pv-lmc @ < and if pv-lm @ a as int 8 * + @ else 0 end
            let v in
                v if "L_for_end_" tb-append v 0xffffffff band 1 + tb-dec else "L_?" tb-append end
            end
        end
    end
end

[*] -> [* | p:ptr:rax]
inline :asm ir-keys { lea rax, [rel l2s_vars + 0x1cd8] } ;      # each definition's place for --emit-ir's order (by its index)

# A definition's place (its line, then its column): where the text the
# compiler made it from is (a struct's fields' words: the struct's name), else
# its keyword; a cimport's declarations are on the cimport's line, at their
# columns in their own lines.  Lines, not places in the text: a file imported
# twice under a prefix is a text of its own, its names longer.
[* | rec:Def] -> [* | key:int]
word ir-key
    dup Def.shown@ over Def.at@ over if drop else nip end
    over Def.line@ rot Def.file@
    let a l f:File in
        a 0 == if 0 ret end
        a in-cimp? if
            a
            let q in
                while q cimp-a @ > and-if q 1 - u8@ '\n' != end do -1 q+! end
                l 0 == if cimp-f @ cimp-ls @ file-line-of l! end
                l 12 shl a q - 1 + 4095 min bor
            end
            ret
        end
        l 0 == f 0 != and if
            a f.start@ >= a f.end@ < and if f a file-line-of l! end
        end
        l 12 shl a col-of 4095 min bor
    end
end

[*] -> [* | p:ptr:rax]
inline :asm ir-cts { lea rax, [rel l2s_vars + 0x1ce0] } ;      # the text of the ops of each word run in the compiler (by index)
[*] -> [* | p:ptr:rax]
inline :asm opt-prev-asked { lea rax, [rel l2s_vars + 0x1ce8] } ;      # --preview given (--emit-ir takes the preview's records too)

# The text starts with the prefix.
[*, addr:ptr, n:int, prefix-addr:ptr | prefix-n:int] -> [* | bool]
word ir-starts?
    let a n pa pn in
        n pn < if 0 ret end
        a pn pa pn s=
    end
end

# A number's text (an integer's or a float's), not a word's
# that starts with a digit (2dup).
[*, addr:ptr | n:int] -> [* | bool]
word ir-number-text?
    let a n in
        a u8@ c-digit? a u8@ '-' == n 1 > and and-if a 1 + u8@ c-digit? end or not if 0 ret end
        0
        let i in
            while i n < do
                a i + u8@
                let c in
                    c c-digit? c '.' == or c 'e' == or c 'E' == or c '-' == or c '+' == or
                    not if 0 ret end
                end
                1 i+!
            end
        end
        1
    end
end

# A line of the ops --preview took of a compile-time body, as
# --emit-ir writes the op.
[*, addr:ptr | n:int] -> [*]
word tb-ir-ct-line
    let a n in
        while n 0 > and-if a u8@ 32 == end do 1 a+! -1 n+! end
        n 0 == if ret end
        # (an internal marker: <name>)
        a u8@ 1 == if
            "  word <" tb-append a 1 + n 1 - tb-append ">\n" tb-append ret
        end
        a n ir-number-text? if
            "  literal " tb-append a n tb-append '\n' tb-byte ret
        end
        a u8@ '"' == if
            "  literal " tb-append a n ct-str tb-ir-string '\n' tb-byte ret
        end
        n 2 > and-if a 1 + u8@ 2 == end if
            a u8@ '[' == if "  list_begin " tb-append a 2 + n 2 - tb-append '\n' tb-byte ret end
            a u8@ ']' == if "  list_end " tb-append a 2 + n 2 - tb-append '\n' tb-byte ret end
        end
        a u8@ '&' == n 1 > and if
            "  word_ptr " tb-append a 1 + n 1 - tb-append '\n' tb-byte ret
        end
        a n "for_begin {'loop': '" ir-starts? a n "for_end {'loop': '" ir-starts? or if
            # (for_begin {'loop': 'A', 'end': 'B'}: for_begin A B)
            a u8@ 'f' == a 4 + u8@ 'b' == and if 20 else 18 end
            let k in
                "  " tb-append a k 11 - tb-append ' ' tb-byte
                a k +
                let p in
                    while p u8@ '\'' != do p u8@ tb-byte 1 p+! end
                    ' ' tb-byte
                    11 p+!
                    while p u8@ '\'' != do p u8@ tb-byte 1 p+! end
                end
            end
            '\n' tb-byte ret
        end
        a n "branch_zero " ir-starts? a n "jump " ir-starts? or a n "label " ir-starts? or
        a n "ret" s= or a n "match_select" s= or a n "match_leave" s= or a n "for_drop" s= or
        a n "syntax" s= or a n "binding" s= or if
            "  " tb-append a n tb-append '\n' tb-byte ret
        end
        a n "binding" ir-starts? n 8 > and and-if a 7 + u8@ 2 == end if
            "  binding " tb-append a 8 + n 8 - tb-append '\n' tb-byte ret
        end
        a n "[" s= if "  list_begin\n" tb-append ret end
        a n "]" s= if "  list_end\n" tb-append ret end
        "  word " tb-append a n tb-append '\n' tb-byte
    end
end

# The ops --preview took of a compile-time body (its lines), as
# --emit-ir writes them.
[* | rec:StrRec] -> [*]
word tb-ir-ct-text
    str-text
    let a n in
        0 0
        let i st in
            while i n < do
                a i + u8@ '\n' == if
                    a st + i st - tb-ir-ct-line
                    i 1 + st!
                end
                1 i+!
            end
            a st + n st - tb-ir-ct-line
        end
    end
end

# A definition whose place is in the program's own files: one in a file's
# text, or made from a place in one; one compile-time code emitted or
# registered is placed at its keyword's origin (the stdlib's quotation that
# emitted it, or no file for a text ct-definition-register-source read).
[* | entry:Entry] -> [* | bool]
word ir-own-def?
    dup lw-rec dup Def.intext@ swap Def.shown@ or if drop 1 ret end
    def-origin
    let k m in
        k 8 != if 1 ret end
        m "path" map-lookup
        let vk vp found in
            found not vk 0 == or if 1 ret end
            vp str-text
            let a n in
                n 0 > and-if a u8@ '<' == end if 0 ret end
                a n "/stdlib/" has-text? not
            end
        end
    end
end

# A definition's place (ir-key); one compile-time code emitted
# (not in a file's text, nor made from a place in one) at its keyword's
# origin.
[* | entry:Entry] -> [* | key:int]
word ir-def-key
    dup lw-rec dup Def.intext@ swap Def.shown@ or if lw-rec ir-key ret end
    dup def-origin
    let e k m in
        k 8 != if e lw-rec ir-key ret end
        m "start_line" map-lookup
        let lk lv lf in
            m "start_column" map-lookup
            let ck cv cf in
                lf cf and not if e lw-rec ir-key ret end
                lv 12 shl cv 4095 min bor
            end
        end
    end
end

# Its place (ir-keys).
[* | entry:Entry] -> [* | key:int]
word ir-place dict - Entry.size / 8 * ir-keys @ + @ end

# The two records' files have one path.
[*, r1:Def | r2:Def] -> [* | bool]
word ir-same-path?
    Def.file@ swap Def.file@
    let f2 f1 in
        f1 0 == f2 0 == or if 0 ret end
        f1 file-abs-path str-text f2 file-abs-path str-text s=
    end
end

# e1's definition comes before e2's (its file's path, then
# its place in the file, then its name).
[*, e1:Entry | e2:Entry] -> [* | bool]
word ir-before?
    over over ir-pe lw-rec swap ir-pe lw-rec
    let e1:Entry e2:Entry r2:Def r1:Def in
        # (one file, or one file's path imported twice)
        r1.file@ r2.file@ == r1 r2 ir-same-path? or if
            e1 ir-place e2 ir-place != if e1 ir-place e2 ir-place < ret end
            # (one place: by name)
            e1.name@ e1.name_len@ e2.name@ e2.name_len@
            let a1 n1 a2 n2 in
                0
                let i in
                    while i n1 < i n2 < and do
                        a1 i + u8@ a2 i + u8@ != if a1 i + u8@ a2 i + u8@ < ret end
                        1 i+!
                    end
                end
                n1 n2 < ret
            end
        end
        r1.file@ dup if file-abs-path str-text else drop 0 0 end
        r2.file@ dup if file-abs-path str-text else drop 0 0 end
        let a1 n1 a2 n2 in
            0
            let i in
                while i n1 < i n2 < and do
                    a1 i + u8@ a2 i + u8@ != if a1 i + u8@ a2 i + u8@ < ret end
                    1 i+!
                end
            end
            n1 n2 <
        end
    end
end

[*] -> [* | p:ptr:rax]
inline :asm ir-text { lea rax, [rel l2s_vars + 0x1cc8] } ;      # --emit-ir's text (address, length), printed once the
         # program's emission checks pass

[*] -> [* | p:ptr:rax]
inline :asm ir-alt { lea rax, [rel l2s_vars + 0x4250] } ;       # each definition's entry its place is taken from (by its index)

# The entry whose place a definition is listed at: the C function that
# took over its name: the extern's place is kept, or its own.
[* | entry:Entry] -> [* | entry:Entry]
word ir-pe-of
    dup Entry.name@ over Entry.name_len@ find-name
    let e c in
        c 0 != c e != and and-if c Entry.kind@ 7 == end if c else e end
    end
end

# Its ir-pe-of, kept at ir-alt.
[* | entry:Entry] -> [* | entry:Entry]
word ir-pe dict - Entry.size / 8 * ir-alt @ + @ end

# The words of the program's own files (the definition of each name
# that is seen, its ops logged), in the order of their places, their ops as
# --emit-ir prints them, kept at ir-text.
[*] -> [*]
word ir-print
    nwords @ 8 * 8 + halloc ir-keys swap !
    nwords @ 8 * 8 + halloc ir-cts swap !
    nwords @ 8 * 8 + halloc ir-alt swap !
    pv-fmn @ 8 * 8 + halloc 0
    let es ne in
        0
        let i in
            while i pv-fmn @ < do
                pv-fm @ i ShownDef.[] ShownDef.entry@
                let e:Entry in
                    # (a word made compile-only by a compile-only word in it
                    # is a regular word in the list)
                    e.kind@ is? [0 | 2]
                    e.kind@ 6 == if
                        taints e dict - Entry.size / Taint.[] Taint.has@ 1 == or
                        e.flags@ 0x4000000 band 0 != or
                        pv-fm @ i ShownDef.[] ShownDef.kind@ 0 != or
                    end
                    e.flags@ 16 band 0 == and
                    and-if e ir-pe-of lw-rec Def.file@ own-file? e ir-pe-of ir-own-def? and end
                    # (the selected definition of its name; a C function
                    # that took over its name leaves it the name's)
                    and-if e.name@ e.name_len@ find-name dup e == swap dup if Entry.kind@ 7 == else drop 0 end or end
                    # (a word run in the compiler: the ops --preview took of
                    # its body as it was read)
                    and-if e lw-rec Def.logged@ e.kind@ 6 == pv-fm @ i ShownDef.[] ShownDef.kind@ 0 != and or end
                    if
                        e.kind@ 6 == if pv-fm @ i ShownDef.[] ShownDef.kind@ else 0 end
                        e dict - Entry.size / 8 * ir-cts @ + swap !
                        e ir-pe-of e dict - Entry.size / 8 * ir-alt @ + over !
                        ir-def-key e dict - Entry.size / 8 * ir-keys @ + swap !
                        # (in order: an insertion)
                        ne
                        let j in
                            while j 0 > and-if e es j 1 - 8 * + @ ir-before? end do
                                es j 8 * + es j 1 - 8 * + @ !
                                -1 j+!
                            end
                            es j 8 * + e !
                        end
                        1 ne+!
                    end
                end
                1 i+!
            end
        end
        ct-tb-n @
        let s in
            0
            let i in
                while i ne < do
                    es i 8 * + @
                    dup lw-rec
                    let e:Entry r:Def in
                        "word " tb-append e.name@ e.name_len@ tb-append '\n' tb-byte
                        e dict - Entry.size / 8 * ir-cts @ + @ dup if
                            tb-ir-ct-text
                        else
                            drop
                            r.ops@
                            let p in
                                while p r.ops_end@ < do
                                    "  " tb-append p r.ops@ tb-ir-op '\n' tb-byte
                                    LogOp.size p+!
                                end
                            end
                        end
                        "end\n" tb-append
                    end
                    1 i+!
                end
            end
            ct-tb-n @ s - dup 1 max halloc
            let n b in
                b ct-tb s + n memmove
                ir-text b ! ir-text 8 + n !
            end
            ct-tb-n s !
        end
        es hfree
        ir-keys @ hfree
        ir-cts @ hfree
        ir-alt @ hfree
    end
end

# ---- --emit-tokens: the source file's tokens

[*] -> [* | p:ptr:rax]
inline :asm et-line { lea rax, [rel l2s_vars + 0xa38] } ;      # the line of the place being read
[*] -> [* | p:ptr:rax]
inline :asm et-start { lea rax, [rel l2s_vars + 0xa40] } ;     # and the text's start

# Each token of the text printed (LINE:COLUMN, a tab, the
# token: in double quotes, escaped, when it has control characters), and
# exit; an :asm or :py body is one token.
[*, start:ptr | end:ptr] -> [*]
word emit-tokens
    obuf errbuf ! on 0 ! et-line 1 !
    over et-start swap !
    0 0 0
    let p e st py inq in
        begin
            # (an :asm or :py body: from its first non-space to its `}`)
            st 4 == if
                0 st!
                p e py if et-py-end else et-asm-end end
                dup 0 != if
                    let c in
                        while p c < and-if p u8@ c-space? end do
                            p et-step 1 p+!
                        end
                        p c < if
                            p c p - et-put
                            while p c < do p et-step 1 p+! end
                        end
                    end
                else
                    drop
                end
            end
            # (in a quotation, an :asm body's `;` comment is one token)
            st 5 == if
                p
                let i in
                    while i e < and-if i u8@ c-space? end do i et-step 1 i+! end
                    i e < and-if i u8@ ';' == end if
                        i
                        let j in
                            while j e < and-if j u8@ '\n' != end do 1 j+! end
                            i j i - et-put
                            j p!
                        end
                    else
                        i p!
                    end
                end
            end
            p e et-next
            dup 0 == if
                2drop break
            end
            let a n in
                a n et-put
                n for a n + r@ - et-step end
                # (written as the buffer fills)
                on @ 0xc0000 > if
                    1 errbuf on @ write-all on 0 !
                end
                a n "`" s= if
                    inq not inq! st 5 == if 0 st! end
                elif st 5 == if
                    a n "}" s= if 0 st! end
                else
                    a n ":asm" s= a n ":py" s= or
                    let hd in
                        st 0 == if
                            hd if 1 st! a 1 + u8@ 'p' == py! end
                        elif st 1 == if
                            2 st!
                        elif st 2 == if
                            a n "(" s= py not and if
                                3 st!
                            elif a n "[" s= py not and if
                                6 st!
                            elif hd if
                                1 st! a 1 + u8@ 'p' == py!
                            else
                                0 st!
                                a n "{" s= if
                                    inq if py not if 5 st! end else 4 st! end
                                end
                            end
                        elif st 6 == if
                            # (an :asm word's declaration of its operands)
                            a n "(" s= if 3 st! end
                            a n "{" s= if
                                0 st!
                                inq if py not if 5 st! end else 4 st! end
                            end
                        else
                            a n ")" s= if 2 st! end
                        end
                    end
                end
                a n + p!
            end
        again
    end
    1 errbuf on @ write-all
    0 exit
end

# et-line past the byte at addr.
[* | addr:ptr] -> [*]
word et-step
    u8@ '\n' == if et-line et-line @ 1 + ! end
end

# A token printed, at its place.
[*, addr:ptr | n:int] -> [*]
word et-put
    let a n in
        et-line @ put-dec ":" put
        # (the column in code points, from the line's start)
        a 0
        let b c in
            while b et-start @ > and-if b 1 - u8@ dup '\n' != swap '\r' != and end do -1 b+! end
            while b a < do
                b u8@ 0xc0 band 0x80 != if 1 c+! end
                1 b+!
            end
            c 1 + put-dec
        end
        "\t" put
        0
        let k in
            n for
                a n + r@ - u8@ dup 32 < swap 127 == or if 1 k! end
            end
            k if
                '"' emit
                n for
                    a n + r@ - u8@
                    let c in
                        c is? ['\\' | '"'] if '\\' emit c emit
                        elif c '\n' == if "\\n" put
                        elif c '\t' == if "\\t" put
                        elif c '\r' == if "\\r" put
                        elif c 32 < c 127 == or if
                            "\\x" put c 4 shr et-hex emit c 15 band et-hex emit
                        else
                            c emit
                        end
                    end
                end
                '"' emit
            else
                a n put
            end
        end
        nl
    end
end

# A hex digit (lowercase).
[* | n:int] -> [* | c:int]
word et-hex
    dup 10 < if '0' + else 'a' + 10 - end
end

# The `}` ending an :asm body (0: none); `;` comments
# and quotes cannot end it.
[*, start:ptr | end:ptr] -> [* | close:ptr]
word et-asm-end
    let i e in
        while i e < do
            i u8@
            let c in
                c '}' == if i ret end
                c ';' == if
                    while i e < and-if i u8@ '\n' != end do 1 i+! end
                elif c is? ['\'' | '"' | '`'] if
                    i 1 +
                    let j in
                        while j e < and-if j u8@ dup '\n' != swap c != and end do 1 j+! end
                        j e < and-if j u8@ c == end if j 1 + else j end
                        i!
                    end
                else
                    1 i+!
                end
            end
        end
        0
    end
end

# The `}` ending a :py body (0: none): raw Python, its
# comments, strings (triple-quoted too) and braces.
[*, start:ptr | end:ptr] -> [* | close:ptr]
word et-py-end
    0
    let i e d in
        while i e < do
            i u8@
            let c in
                c '}' == if
                    d 0 == if i ret end
                    -1 d+! 1 i+!
                elif c '{' == if
                    1 d+! 1 i+!
                elif c '#' == if
                    while i e < and-if i u8@ '\n' != end do 1 i+! end
                elif c is? ['\'' | '"'] if
                    i 2 + e < and-if i 1 + u8@ c == i 2 + u8@ c == and end if
                        i 3 + 0
                        let from found in
                            from
                            let k in
                                while k 2 + e < found not and do
                                    k u8@ c == k 1 + u8@ c == and k 2 + u8@ c == and
                                    k from odd-backslashes? not and if
                                        1 found!
                                    else
                                        1 k+!
                                    end
                                end
                                found if k 3 + else e end i!
                            end
                        end
                    else
                        i 1 +
                        let j in
                            while j e < and-if j u8@ dup c != swap '\n' != and end do
                                j u8@ '\\' == if 2 j+! else 1 j+! end
                            end
                            j e < and-if j u8@ c == end if j 1 + else j end
                            i!
                        end
                    end
                else
                    1 i+!
                end
            end
        end
        0
    end
end

# An odd run of backslashes before addr (from floor on).
[*, addr:ptr | floor:ptr] -> [* | bool]
word odd-backslashes?
    0
    let a f k in
        while a f > and-if a 1 - u8@ '\\' == end do
            1 k+! -1 a+!
        end
        k 1 band
    end
end

# One of the reader's tokens of one character.
[* | c:int] -> [* | bool]
word et-single?
    is? ['(' | ')' | '{' | '}' | ';' | ',' | '[' | ']']
end

# The next token (0 0 at the end), et-line its line.
[*, p:ptr | end:ptr] -> [*, addr:ptr | n:int]
word et-next
    let p e in
        while p e < do
            p u8@
            let c in
                c '"' == if
                    p 1 + 0
                    let i esc in
                        while i e < do
                            i u8@
                            let d in
                                esc if
                                    0 esc!
                                elif d '\\' == if
                                    1 esc!
                                elif d '"' == if
                                    p i 1 + p - ret
                                end
                            end
                            1 i+!
                        end
                        2 "[error] unterminated string literal\n" syscall.write drop 1 exit
                    end
                end
                c '\'' == if
                    p 1 + 0
                    let j closed in
                        while j e < closed not and do
                            j u8@ '\\' == j 1 + e < and if
                                2 j+!
                            else
                                j u8@ '\'' == if 1 closed! end
                                1 j+!
                            end
                        end
                        closed not if
                            2 "[error] [lexer-unterminated-char] unterminated character literal\n" syscall.write drop 1 exit
                        end
                        p j p - ret
                    end
                end
                c '#' == if
                    while p e < and-if p u8@ dup '\n' != swap '\r' != and end do 1 p+! end
                    continue
                end
                c '`' == if p 1 ret end
                c '\\' == p 1 + e < and and-if p 1 + u8@ '`' == end if p 2 ret end
                c et-single? if p 1 ret end
                c c-space? if
                    p et-step 1 p+!
                    continue
                end
                p
                let i in
                    while i e < and-if i et-sep? not end do
                        1 i+!
                    end
                    i 1 + e < and-if i u8@ '[' == end if i 1 + u8@ ']' == if 2 i+! end end
                    p i p - ret
                end
            end
        end
        0 0
    end
end

# A word ends before the byte at addr.
[* | addr:ptr] -> [* | bool]
word et-sep?
    dup u8@
    let a c in
        c c-space? c '"' == or c '\'' == or c '#' == or c '`' == or
        c et-single? or
        c '\\' == and-if a 1 + u8@ '`' == end or
    end
end

# ---- Custom frontends ------------------------------------------------------
#
# A file whose first nonblank line is `frontend "impl.sl" [entry]` is read by
# the entry word (frontend-parse by default) of the implementation file, [*, text:any | path:any] -> [* | tokens:any], run at compile time; the tokens it gives are
# read as they are (no reader rewrites or token hooks).  The implementation is
# read once, as an import.  In a frontend's tokens, `import "path"` reads a
# file with the same frontend, unless it names its own.  l2s reads the tokens
# as a text of its own (a file of the file's path): each token at its line and
# column (when that is past the last one), so their places are the file's.

[*] -> [* | p:ptr:rax]
inline :asm fe-unit { lea rax, [rel l2s_vars + 0x3520] } ;     # the unit whose tokens are read (0: none)
[*] -> [* | p:ptr:rax]
inline :asm fe-force { lea rax, [rel l2s_vars + 0x3528] } ;    # the unit the next file read is, without a header of its own
[*] -> [* | p:ptr:rax]
inline :asm fe-calling { lea rax, [rel l2s_vars + 0x3530] } ;  # the unit whose entry runs
[*] -> [* | p:ptr:rax]
inline :asm fe-raw { lea rax, [rel l2s_vars + 0x3538] } ;      # the input is a frontend's tokens
[*] -> [* | p:ptr:rax]
inline :asm fe-ia { lea rax, [rel l2s_vars + 0x3540] } ;       # a header's implementation path,
[*] -> [* | p:ptr:rax]
inline :asm fe-in { lea rax, [rel l2s_vars + 0x3548] } ;
[*] -> [* | p:ptr:rax]
inline :asm fe-ea { lea rax, [rel l2s_vars + 0x3550] } ;       # its entry,
[*] -> [* | p:ptr:rax]
inline :asm fe-en { lea rax, [rel l2s_vars + 0x3558] } ;
[*] -> [* | p:ptr:rax]
inline :asm fe-hl { lea rax, [rel l2s_vars + 0x3560] } ;       # its line and its width
[*] -> [* | p:ptr:rax]
inline :asm fe-hw { lea rax, [rel l2s_vars + 0x3568] } ;

# An error the compilation ends at, a frontend's: at the place (none: line 0).
[*, msg-a:ptr, msg-n:int, file:File, line:int, column:int | width:int] -> [*]
word fe-die
    let ma mn f l c w in
        dg-nostack 1 ! dg-noctx 1 ! dg-xn 0 ! nt-n 0 !
        l 0 > if dg-col c ! dg-len w ! dg-line l ! end
        file f !
        ma mn 0 0 f l dg-error 2drop
        dg-finish
        1 exit
    end
end noreturn

# At the place the unit's frontend was selected.
[*, msg-a:ptr, msg-n:int | unit:FrontUnit] -> [*]
word fe-die-unit
    let u:FrontUnit in
        u.by@ u.line@ u.col@ u.width@ fe-die
    end
end noreturn

# The path, absolute.
[*, addr:ptr | n:int] -> [*]
word tb-abs-path
    let a n in
        a u8@ '/' != if
            ct-tb-n @
            let s in
                s ct-tb + 4096 syscall.getcwd 0 > if
                    0
                    let m in
                        while s ct-tb + m + u8@ 0 != do 1 m+! end
                        ct-tb-n s m + !
                        '/' tb-byte
                    end
                end
            end
        end
        a n tb-append
    end
end

# One of the reader's separators, a token of its own.
[* | c:int] -> [* | bool]
word fe-sep?
    let c in
        c is? ['(' | ')' | '{' | '}' | ';' | ',' | '[' | ']']
    end
end

# The text's first nonblank line is a frontend header (well formed or not).
[*, start:ptr | end:ptr] -> [* | bool]
word fe-header?
    let s e in
        1
        let more in
            while more do
                s
                while dup e < and-if dup u8@ dup '\n' != swap 33 < and end do 1 + end
                dup e < and-if dup u8@ '\n' == end if
                    1 + s!
                else
                    drop 0 more!
                end
            end
        end
        s
        while dup e < and-if dup u8@ dup '\n' != swap 33 < and end do 1 + end
        let p in
            e p - 8 < if 0 ret end
            p 8 "frontend" s= not if 0 ret end
            p 8 + e < if
                p 8 + u8@ dup is? ['"' | '#'] swap 33 < or not if 0 ret end
            end
            1
        end
    end
end

# The text starts with a frontend header (its implementation, entry, line
# and width at fe-ia ...); a malformed one is an error.
[*, file:File, start:ptr | end:ptr] -> [* | bool]
word fe-header
    1
    let f s e line in
        # (blank lines before it)
        1
        let more in
            while more do
                s
                while dup e < and-if dup u8@ dup '\n' != swap 33 < and end do 1 + end
                dup e < and-if dup u8@ '\n' == end if
                    1 + s! 1 line+!
                else
                    drop 0 more!
                end
            end
        end
        s
        while dup e < and-if dup u8@ dup '\n' != swap 33 < and end do 1 + end
        let p in
            e p - 8 < if 0 ret end
            p 8 "frontend" s= not if 0 ret end
            p 8 + e < if
                p 8 + u8@ dup is? ['"' | '#'] swap 33 < or not if 0 ret end
            end
            s
            while dup e < and-if dup u8@ '\n' != end do 1 + end
            while dup s > and-if dup 1 - u8@ 13 == end do 1 - end
            let stop in
                fe-hw s stop s - cp-count !
                fe-hl line !
                0 0 0 0 0 p 1
                let k a1 n1 a2 n2 q go in
                    while go do
                        while q stop < and-if q u8@ 33 < end do 1 q+! end
                        q stop >= or-if q u8@ '#' == end if
                            0 go!
                        else
                            q
                            let s0 in
                                q u8@ '"' == if
                                    1 q+!
                                    while q stop < and-if q u8@ '"' != end do
                                        q u8@ '\\' == q 1 + stop < and if 1 q+! end
                                        1 q+!
                                    end
                                    q stop >= if
                                        "[frontend-header-invalid] malformed frontend header (unterminated string literal)"
                                        f fe-hl @ 1 fe-hw @ fe-die
                                    end
                                    1 q+!
                                elif q u8@ fe-sep? if
                                    1 q+!
                                else
                                    while q stop < and-if
                                        q u8@ dup 33 >= over fe-sep? not and swap '"' != and
                                    end do
                                        1 q+!
                                    end
                                end
                                k 1 == if s0 a1! q s0 - n1! end
                                k 2 == if s0 a2! q s0 - n2! end
                                1 k+!
                            end
                        end
                    end
                    k 2 < k 3 > or if
                        "[frontend-header-invalid] expected: frontend \"path\" [entry]" f fe-hl @ 1 fe-hw @ fe-die
                    end
                    n1 3 < or-if a1 u8@ '"' != end if
                        ct-tb-n @
                        let s in
                            "[frontend-header-invalid] frontend path must be a non-empty string literal, got " tb-append
                            a1 n1 tb-append
                            s tb-take str-text f fe-hl @ 1 fe-hw @ fe-die
                        end
                    end
                    fe-ia a1 1 + ! fe-in n1 2 - !
                    k 3 == if
                        a2 u8@
                        let c in
                            c is? ['a'..'z' | 'A'..'Z' | '_'] c 0x80 >= or
                        end
                        not if
                            ct-tb-n @
                            let s in
                                "[frontend-header-invalid] frontend entry must be an identifier, got " tb-append
                                1 a2 n2 ct-str py-repr
                                s tb-take str-text f fe-hl @ 1 fe-hw @ fe-die
                            end
                        end
                        fe-ea a2 ! fe-en n2 !
                    else
                        "frontend-parse" fe-en swap ! fe-ea swap !
                    end
                end
            end
        end
        1
    end
end

# "\ntried:" and the places an import (the token) was looked for, from the
# file.
[*] -> [*]
word tb-tried
    "\ntried:" tb-append
    tok @ u8@ '/' == if
        "\n  - " tb-append tok @ tok-len @ tb-append
    else
        file @ File.path@ file @ File.path@ file @ File.path_len@ dir-length tried+
        "" tried+ "stdlib/" tried+
        2
        let i in
            while i nincs @ < do
                i incs entry dup Text.at@ swap Text.len@ tried+
                1 i+!
            end
        end
        0 incs entry dup Text.at@ swap Text.len@ tried+
        1 incs entry dup Text.at@ swap Text.len@ tried+
    end
end

# The implementation the header names (fe-ia, from the file's directory),
# read unless it was (a string: its path as found).
[*, file:File | from-tokens:bool] -> [* | impl:StrRec]
word fe-load
    file @ tok @ tok-len @ alias @ alias-len @
    let f ft of ot on oa on2 in
        file f ! tok fe-ia @ ! tok-len fe-in @ !
        find-import 0
        let a n fd imp in
            fd 0 < if
                ct-tb-n @
                let s in
                    ft if
                        "[frontend-implementation-unavailable] frontend implementation '" tb-append
                        fe-ia @ fe-in @ tb-append "' not found for " tb-append
                        f file-abs-path str-text tb-append ":" tb-append fe-hl @ tb-dec
                    else
                        "[frontend-implementation-unavailable] frontend implementation " tb-append
                        1 fe-ia @ fe-in @ ct-str py-repr " not found for " tb-append
                        f file-abs-path str-text tb-append ":" tb-append fe-hl @ tb-dec ":1" tb-append
                        "\ncannot import '" tb-append fe-ia @ fe-in @ tb-append "' from " tb-append
                        f file-abs-path str-text tb-append
                        tb-tried
                    end
                    s tb-take str-text 0 0 0 0 fe-die
                end
            end
            # (nothing kept on the data stack while a file is read)
            a n ct-str imp!
            fd imported? if
                fd syscall.close drop
            else
                # (its imports walked, one level in: import.begin and
                # import.end of each not walked yet)
                isc-tab @ if
                    "import.begin" evs-takes? "import.end" evs-takes? or if
                        isc-depth 1 ! isc-stop 0 !
                        a 0 0 syscall.open
                        dup 0 >= if a n rot isc-file else drop end
                    end
                end
                alias-len 0 !
                fe-force 0 !
                a n fd compile-file
            end
            file of ! tok ot ! tok-len on ! alias oa ! alias-len on2 !
            imp
        end
    end
end

# The unit the file is (0: none): its header's, or the one an import in a
# frontend's tokens gave it.
[*, file:File, start:ptr, end:ptr | forced:FrontUnit] -> [* | unit:FrontUnit]
word fe-unit-of
    let f:File s e fc:FrontUnit in
        f s e fe-header if
            FrontUnit.size ct-alloc
            let u:FrontUnit in
                fe-ea @ fe-en @ ct-str u.entry!
                f u.by! fe-hl @ u.line! 1 u.col! fe-hw @ u.width!
                # (the header's text: its frontend frames' call site)
                s 1
                let p l in
                    while l fe-hl @ < and-if p e < end do
                        p u8@ '\n' == if 1 l+! end
                        1 p+!
                    end
                    while p e < and-if p u8@ ws? end do 1 p+! end
                    p u.site!
                end
                fc 0 != u.imported!
                fc if fc.depth@ else 0 end u.depth!
                # (the implementation read last: its files may have headers)
                f fc 0 != fe-load u.impl!
                u
            end
        elif fc if
            FrontUnit.size ct-alloc
            let u:FrontUnit in
                fc u FrontUnit.size copy-bytes
                u
            end
        else
            0 ret
        end
        let u:FrontUnit in
            f.path@ f.path_len@ ct-str u.path!
            f u.file!
            s e s - ct-str u.text!
            u
        end
    end
end

# An error while the unit's entry ran: the frontend's.
[*, msg-a:ptr | msg-n:int] -> [*]
word fe-entry-failed
    fe-calling @ fe-calling 0 !
    let ma mn u:FrontUnit in
        ct-tb-n @
        let s in
            "[frontend-entry-failed] frontend entry point '" tb-append u.entry@ str-text tb-append
            "' failed on " tb-append u.file@ file-abs-path str-text tb-append ": " tb-append
            ma mn tb-append
            s tb-take str-text u fe-die-unit
        end
    end
end noreturn

# The tokens the unit's entry gives for its text.
[* | unit:FrontUnit] -> [* | list:CtList]
word fe-tokens
    let u:FrontUnit in
        u.entry@ str-text find-name
        let e in
            e 0 == or-if e Entry.flags@ 2048 band 0 != end if
                ct-tb-n @
                let s in
                    "[frontend-entry-unavailable] frontend entry point '" tb-append u.entry@ str-text tb-append
                    "' " tb-append e 0 == if "is not defined" else "is runtime-only" end tb-append
                    " (implementation " tb-append u.impl@ str-text tb-abs-path ", selected at " tb-append
                    u.by@ file-abs-path str-text tb-append ":" tb-append u.line@ tb-dec ":" tb-append
                    u.col@ tb-dec ")" tb-append
                    s tb-take str-text u fe-die-unit
                end
            end
            ct-sp @
            let base:Value in
                1 u.text@ cpush
                1 u.path@ cpush
                fe-calling u !
                e ct-call
                fe-calling 0 !
                ct-sp @ base - Value.size /
                let left in
                    left 1 != or-if base.kind@ 2 != end if
                        ct-tb-n @
                        let s in
                            "[frontend-invalid-result] frontend entry point '" tb-append u.entry@ str-text tb-append
                            "' must leave exactly one token list for " tb-append
                            u.file@ file-abs-path str-text tb-append ", left " tb-append left tb-dec
                            " value(s)" tb-append
                            s tb-take str-text u fe-die-unit
                        end
                    end
                end
                base.payload@
                ct-sp base !
                let l:CtList in
                    0
                    let i in
                        while i l.count@ < do
                            l i list-at val@ drop
                            dup 3 != if
                                ct-tb-n @
                                let k s in
                                    "[frontend-invalid-result] frontend entry point '" tb-append
                                    u.entry@ str-text tb-append "' returned a " tb-append k kind-text tb-append
                                    " at index " tb-append i tb-dec " for " tb-append
                                    u.file@ file-abs-path str-text tb-append "; expected tokens" tb-append
                                    s tb-take str-text u fe-die-unit
                                end
                            end
                            drop
                            1 i+!
                        end
                    end
                    l
                end
            end
        end
    end
end

# The tokens as a text (after a newline, at the free source space): each
# at its line and column when that is past the text so far, else after a
# space.
[* | list:CtList] -> [*, start:ptr | end:ptr]
word fe-render
    o-init
    src-free @ dup '\n' u8! 1 +
    let l:CtList p0 in
        p0 1 1 0
        let p rl rc i in
            while i l.count@ < do
                l i list-at val@ nip
                let t:TokenValue in
                    t.line@ t.col@
                    let tl tc in
                        tl rl > if
                            while rl tl < do p '\n' u8! 1 p+! 1 rl+! end
                            1 rc!
                        elif rc 1 > tc rc <= and if
                            p 32 u8! 1 p+! 1 rc+!
                        end
                        while rc tc < do p 32 u8! 1 p+! 1 rc+! end
                        t.text@ str-text
                        let la ln in
                            la p ln copy-bytes
                            # (its place: the token's, as the tokens compile-time
                            # code injects keep theirs)
                            p 0 t ln ao-add
                            ln p+!
                            la ln cp-count rc+!
                        end
                    end
                end
                1 i+!
            end
            p '\n' u8! 1 p+!
            src-free p !
            p0 p
        end
    end
end

# An import in a frontend's tokens (at the token): the file, read with the
# frontend (unless it names its own), once.
[*] -> [*]
word fe-import
    tok-line @ tok-column tok-len @ file @
    let il ic iw f in
        token
        tok-len @ 0 == tok-len @ 3 < or-if tok @ u8@ '"' != end or if
            ct-tb-n @
            let s in
                "[import-malformed] 'import' must be followed by a " tb-append
                tok-len @ if "non-empty " tb-append end
                "string literal path at " tb-append f file-abs-path str-text tb-append ":" tb-append
                il tb-dec ":" tb-append ic tb-dec
                tok-len @ if ", got '" tb-append tok @ tok-len @ tb-append "'" tb-append end
                # (at the import)
                s tb-take str-text f il ic iw fe-die
            end
        end
        tok tok @ 1 + ! tok-len tok-len @ 2 - !
        find-import
        let a n fd in
            fd 0 < if
                ct-tb-n @
                let s in
                    "[import-unresolved] cannot import '" tb-append tok @ tok-len @ tb-append "' from " tb-append
                    fe-unit @ FrontUnit.path@ str-text tb-append
                    s tb-take str-text 0 0 0 0 fe-die
                end
            end
            fd imported? if
                fd syscall.close drop ret
            end
            FrontUnit.size ct-alloc
            let u:FrontUnit in
                fe-unit @ u FrontUnit.size copy-bytes
                f u.by! il u.line! ic u.col! iw u.width! 1 u.imported!
                fe-unit @ FrontUnit.depth@ 1 + u.depth!
                fe-force u !
                # (import.begin and import.end as it is read)
                map-make
                let pl in
                    a n u.depth@ pl isc-payload
                    "import.begin" pl ev-publish
                end
                map-make
                let pl in
                    a n u.depth@ pl isc-payload
                    pl "resolved_path" 1 a n abs-path-str map-sput
                    "import.end" pl ev-publish
                end
            end
            alias-len 0 !
            a n fd compile-file
        end
    end
end

# The file's text (from start to the free source space, the reader there),
# compiled: its frontend's tokens when it has one.
[*, file:File | start:ptr] -> [*]
word compile-source
    rem-forget
    fe-unit @ fe-raw @ fe-force @
    let f:File start ou oraw forced in
        fe-force 0 !
        f start src-end @ forced fe-unit-of
        dup if
            # (a frontend's: its tokens read, as text after the file's)
            dup fe-tokens fe-render
            let u ra re in
                # (a file of its own, of the file's path: its places are the
                # tokens')
                nfiles @ files entry
                let g:File in
                    f.path@ g.path! f.path_len@ g.path_len! 0 g.dev! 0 g.ino! 0 g.alias! 0 g.alias_len!
                    re g.end! ra g.start!
                    nfiles nfiles @ 1 + !
                    file g !
                end
                cur ra ! src-end re ! lineno 1 !
                fe-unit u ! fe-raw 1 !
                # (its text's tokens have the frontend's frame)
                fe-rg @ 0 == if "fe-rg" grow-table fe-rg swap ! end
                fe-rg @ fe-rgn @ FrontText.[]
                dup ra FrontText.start! dup re FrontText.end! u FrontText.unit!
                fe-rgn fe-rgn @ 1 + !
            end
        else
            drop
            fe-unit 0 ! fe-raw 0 !
            start src-end @ preprocess
        end
        src-plain? not if lex-prescan end
        # (the position is the text's start, then the input's after it)
        f pi-source? if pi-parsed end
        pi-on @ not if pl-base end
        0 wa-text-end!
        compile-top
        # (a text read later may be where this one was)
        0 wa-text-end!
        fe-unit ou ! fe-raw oraw !
    end
end

# The cell of the importer's state after the file's import (0: none).
[* | file:File] -> [* | cell:ptr]
word imp-cont-at
    files - File.size /
    let i in
        i imp-conts 8 + @ >= if
            i 1 + 256 max imp-conts 8 + @ 2 * max
            let c in
                c 8 * halloc
                dup c 8 * 0 fill-bytes
                imp-conts @ if
                    imp-conts @ over imp-conts 8 + @ 8 * copy-bytes
                    imp-conts @ hfree
                end
                imp-conts swap ! imp-conts 8 + c !
            end
        end
        imp-conts @ i 8 * +
    end
end

# The reader, put back in an import's text the parse has finished
# (ct-parser-set-pos), made to go on in its importer after it when the
# text ends, and so on up: an import's tokens are among its importer's.
[*] -> [*]
word import-resume
    cur @ src-end @ lineno @ file @
    let pc pe pl pf in
        pf imp-cont-at @
        let k:ReaderPlace in
            cur k.cur@ ! src-end k.end@ ! lineno k.line@ ! file k.file@ !
            mdepth k.depth@ ! mfloor k.floor@ !
            # (the importer an import's too)
            mdepth @ mfloor @ == file @ 0 != and if
                file @ imp-cont-at @ if import-resume end
            end
            pc pe push-input
            mdepth @ 0x7fffffffffff band as InputFrame file @ InputFrame.file!
            file pf ! lineno pl !
        end
    end
end

# compile-source; when compile-time code compiles the text, its parse is
# not the code's time (--ct-time-limit counts the compile-time code it
# runs).
[*, file:File | start:ptr] -> [*]
word compile-source-nested
    ct-tbase @ >r ct-tbase ct-calls @ !
    compile-source
    r> ct-tbase swap !
end

# The file's text read and compiled.
[*, path-addr:ptr, path-len:int | fd:int] -> [*]
word compile-file
    let a n fd in
        a n tr-in
        fd statbuf syscall.fstat drop
        nfiles @ files entry
        dup a File.path!
        dup n File.path_len!
        dup statbuf Stat.dev@ File.dev!
        dup statbuf Stat.ino@ File.ino!
        0 ku-file!
        dup alias @ File.alias!
        dup alias-len @ File.alias_len!
        nfiles nfiles @ 1 + !
        fd swap file-text
        tr-out
    end
end

# The file's text read, and compiled.
[*, fd:int | file:File] -> [*]
word file-text
    src-free @ 0
    let fd rec:File start stop in
        begin
            fd src-free @ 1048576 syscall.read
            # (a file that cannot be read, a directory, is an empty
            # text)
            dup 0 > if
                src-free @ + src-free swap !
            else
                drop break
            end
        again
        fd syscall.close drop
        src-free @ stop!
        stop rec.end!
        start rec.start!
        rec pi-source? if start stop pi-read end
        alias-len @ 0 > if
            rec start stop fe-header if
                ct-tb-n @
                let s in
                    "[import-malformed] import ... as " tb-append alias @ alias-len @ tb-append ": " tb-append
                    rec.path@ rec.path_len@ tb-append " has a custom frontend" tb-append
                    s tb-take str-text 0 0 0 0 fe-die
                end
            end
        end
        cur @ src-end @ lineno @ file @ mfloor @
        let oc oe ol of omf in
            # (--emit-tokens: the file's own tokens, before its names
            # are renamed)
            opt-tokens @ of 0 == and if
                start stop emit-tokens
            end
            # (its private names, an alias's, an only's: see ns-names)
            file rec !
            rec start stop fe-header not if
                start stop ns-rename-file
                stop! start!
            else
                1 pi-lines!
            end
            alias-len 0 !
            rec pi-source? if start stop pi-named end
            stop rec.end!
            start rec.start!
            cur start ! src-end stop ! lineno 1 ! file rec ! mfloor mdepth @ !
            start ow-forget
            rec start compile-source-nested
            cur oc ! src-end oe ! lineno ol ! file of ! mfloor omf !
            # (the import's end is not the input's, see b-inject-end)
            at-end 0 !
            # (the importer's state after it: where a reader put back
            # in its text goes on, see import-resume)
            48 ct-alloc
            let k:ReaderPlace in
                cur @ k.cur! src-end @ k.end! lineno @ k.line! file @ k.file!
                mdepth @ k.depth! mfloor @ k.floor!
                rec imp-cont-at k !
            end
            pl-base
        end
    end
end

# The built-in syscall: [*, args ..., count:int | number:any] -> [* | result:any]
# The syscall word's body (the arguments, their count and the
# call's number on the data stack).
[*] -> [*, addr:ptr | n:int]
word syscall-body
    "    mov rax, [r12]\n    mov rcx, [r12 + 8]\n    add r12, 16\n    cmp rcx, 6\n    jle .args\n    mov rcx, 6\n.args:\n    cmp rcx, 6\n    jl .a5\n    mov r9, [r12]\n    add r12, 8\n.a5:\n    cmp rcx, 5\n    jl .a4\n    mov r8, [r12]\n    add r12, 8\n.a4:\n    cmp rcx, 4\n    jl .a3\n    mov r10, [r12]\n    add r12, 8\n.a3:\n    cmp rcx, 3\n    jl .a2\n    mov rdx, [r12]\n    add r12, 8\n.a2:\n    cmp rcx, 2\n    jl .a1\n    mov rsi, [r12]\n    add r12, 8\n.a1:\n    cmp rcx, 1\n    jl .call\n    mov rdi, [r12]\n    add r12, 8\n.call:\n    syscall\n    sub r12, 8\n    mov [r12], rax"
end

[*] -> [*]
word put-syscall
    "w_syscall:" say
    syscall-body say-asm-lines
    "    ret" say
end

# A program that declares callbacks runs with thread headers on from its
# start (l2_threads_init: the main thread's is before __tls_main, its C calls'
# record l2_c_stacks), so that a callback C calls on a thread the program
# did not start (pthread_create's, a C library's) finds whether it is one:
# the header's last cell is the thread pointer ([fs:0]) of the thread it
# belongs to.  Such a thread gets a header, a block of the stdlib's state,
# a capture block and stacks of its own at its first callback
# (put-cb-attach, kept until the program ends).  Without a C library (no
# thread pointer) there is no such thread and the headers stay off.  The
# header's cells are core.sl's TLS_HDR_.
[*] -> [*]
word put-threads-init
    "l2_threads_init:\n    lea rsi, [rel __tls_main - 128]\n    mov [rsi], rsi\n    lea rax, [rel __tls_main]\n" put
    "    mov [rsi + 8], rax\n    lea rax, [rel list_capture_sp]\n    mov [rsi + 16], rax\n" put
    "    lea rax, [rel dstack_top]\n    mov [rsi + 24], rax\n    lea rax, [rel dstack]\n    mov [rsi + 32], rax\n" put
    "    lea rax, [rel l2_c_stacks]\n    mov [rsi + 40], rax\n    mov edi, 0x1003\n    add rsi, 64\n" put
    "    mov eax, 158\n    syscall\n    sub rsi, 64\n    test rax, rax\n    jnz .off\n    mov rax, [rsi + 64]\n" put
    "    test rax, rax\n    jz .off\n    mov edi, 0x1001\n    mov eax, 158\n    syscall\n    test rax, rax\n" put
    "    jnz .off\n    mov qword [rel l2_tls_on], 1\n" put
    ".off:\n    ret" say
end

# --check-memory (its define): the program's exits go through
# __l2_mc_exit, memcheck.sl's last checks.
[*] -> [* | bool]
word mc-on? "__L2_CHECK_MEMORY" defined? end

# --check-memory, on the command line or in a flags pragma: a program's,
# whose exits run the last checks; its chains need the crash handler's
# tables.  For another artifact it does nothing.  =full: as -O0 too, where
# every @ and ! is core.sl's :asm, its check.
[*] -> [*]
word mc-options
    mc-on? not if ret end
    art-kind @ 0 == if
        opt-ch 1 !
    else
        "__L2_CHECK_MEMORY" undefine "__L2_CHECK_MEMORY_FULL" undefine
    end
    "__L2_CHECK_MEMORY_FULL" defined? if opt-nopass dup @ 7 bor ! opt-o0 1 ! opt-o2 0 ! opt-o3 0 ! end
end

# --check-memory=full: the memory a system call takes or fills is checked before
# it, by a call of __l2_mc_sys (all registers and the flags are kept).
[*] -> [* | bool]
word mc-sys? "__L2_CHECK_MEMORY_FULL" defined? end

# A line of an :asm body written, that call before its syscall instruction.  A line
# `;checked N` is the call too, with the number N: memcheck.sl's _mc_sys_look
# has what memory the word is about to use.  The 128 bytes below the stack pointer are the
# word's (it may have its buffer there): the call's return address goes below them, as lea
# leaves the flags alone.
[*, addr:ptr | n:int] -> [*]
word mc-sys-line
    2dup ";checked " text-find
    let a n k in
        k 0 >= if
            "    push rax\n    mov eax, " put a k + 9 + n k - 9 - say
            "    call __l2_mc_sys\n    pop rax" say ret
        end
        ct-tb-n @
        let s in a n "lea rsp, [rsp - 128]\n    call __l2_mc_sys\n    lea rsp, [rsp + 128]\n    syscall" syscall-as s tb-take str-text say end
    end
end

# That call's code: to memcheck.sl's check, when the program has one.
[*] -> [*]
word put-mc-sys
    "_mc_sys" find-name 0 == if "__l2_mc_sys:\n    ret" say ret end
    "__l2_mc_sys:\n    pushfq\n    cmp qword [rel __l2_mc_hook], 0\n    je .none\n    popfq" say
    "    jmp [rel __l2_mc_sys_hook]\n.none:\n    popfq\n    ret" say
end

# A call of memcheck.sl's _mc_at_exit ([* | status:int] -> [* | status:int]) with
# the status in the register (reg: its name), when the program has it.
[*, reg:ptr | n:int] -> [*]
word put-mc-call
    tc-checks? if 2dup "_tc_at_exit" put-exit-call end
    "_mc_at_exit" put-exit-call
end

[*, reg:ptr, n:int, word:ptr | wn:int] -> [*]
word put-exit-call
    find-name
    let ra rn e in
        e if
            "    sub r12, 8\n    mov [r12], " put ra rn put nl
            "    call " put e Entry.name@ e Entry.name_len@ put-name nl
            "    mov " put ra rn put ", [r12]\n    add r12, 8" say
        end
    end
end

# --check-memory's exit (rdi: the status): the last checks, then exit.
[*] -> [*]
word put-mc-exit
    "__l2_mc_exit:" say
    "rdi" put-mc-call
    "    mov eax, 60\n    syscall" say
    mc-sys? if put-mc-sys end
end

# The program's own of C's word (malloc and the like, k its number): a
# jump to memcheck.sl's entry; without it (entry 0) the extern that
# extern-entry left a comment.
[*, entry:Entry, k:int, name:ptr | n:int] -> [*]
word put-mc-c-name
    let e:Entry k a n in
        e if
            "global " put a n put ":function\n" put
            a n put ":\n    lea rax, [rel __l2_mc_c]\n    mov r10d, " put k put-dec
            "\n    jmp " put e.name@ e.name_len@ put-name nl
        else
            "extern " put a n put nl
        end
    end
end

# --check-memory of a program that calls C functions: its malloc, free,
# calloc and realloc, which the C libraries' calls reach too, and the
# table of the C library's own.
[*] -> [*]
word put-mc-c
    code on @ "\nextern " has-text? code on @ "\n;extern " has-text? or not if ret end
    "_mc_c_entry" find-name
    dup 0 "malloc" put-mc-c-name dup 1 "free" put-mc-c-name
    dup 2 "calloc" put-mc-c-name dup 3 "realloc" put-mc-c-name
    if
        "extern __libc_malloc\nextern __libc_free\nextern __libc_calloc\nextern __libc_realloc" say
        "section .data\nalign 8\n__l2_mc_c: dq __libc_malloc, __libc_free, __libc_calloc, __libc_realloc\nsection .text" say
    end
end

# The program's code finds the main thread's block through GS.
[*] -> [* | bool]
word gs-used?
    gs-st @ 2 band 0 == if 0 ret end
    own-start @ if 1 ret end
    code on @ "[gs:152]" has-text?
end

# l2_gs_start: GS made the main thread's header (128 bytes before its
# block; its cells are filled in once threads start, see core.sl's tls)
# before any of the program's code runs; the registers are kept.
[*] -> [*]
word put-gs-start
    gs-used? opt-lib @ not and not if ret end
    "l2_gs_start:\n    push rax\n    push rcx\n    push rsi\n    push rdi\n    push r11\n" put
    "    lea rsi, [rel __tls_main - 128]\n    mov edi, 0x1001\n    mov eax, 158\n    syscall\n" put
    "    test rax, rax\n    jnz .refused\n    pop r11\n    pop rdi\n    pop rsi\n    pop rcx\n    pop rax\n    ret\n" put
    ".refused:\n    mov edi, 2\n    lea rsi, [rel l2_gs_text]\n    mov edx, 69\n    mov eax, 1\n    syscall\n" put
    "    mov edi, 70\n    mov eax, 231\n    syscall" say
    "l2_gs_text: db \"error: the system refuses to set GS (arch_prctl): build with --no-gs\", 10" say
end

# The default start: argc and argv kept, the stacks set, main called, the
# value it leaves the exit code.
[*] -> [*]
word put-start
    "global _start" say
    "_start:" say
    "    mov rdi, [rsp]" say
    "    lea rsi, [rsp + 8]" say
    "    mov [rel sys_argc], rdi" say
    "    mov [rel sys_argv], rsi" say
    "    lea r12, [rel dstack_top]" say
    "    lea r13, [rel rstack_top]" say
    gs-used? if "    call l2_gs_start" say end
    c-cbs @ if "    call l2_threads_init" say end
    put-start-checks
    opt-live @ if "    call w_live_2dstart" say end
    "    call w_main" say
    "    xor edi, edi" say
    "    lea rcx, [rel dstack_top]" say
    "    cmp r12, rcx" say
    "    je .exit" say
    "    mov rdi, [r12]" say
    ".exit:" say
    opt-live @ if "    push rdi\n    call w_live_2dstop\n    pop rdi" say end
    mc-on? tc-checks? or if "    jmp __l2_mc_exit" say ret end
    # (--live: its thread ends with the program)
    opt-live @ if "    mov eax, 231" else "    mov eax, 60" end say
    "    syscall" say
end

# --libc: the C library starts the program; its main runs the L2 main
# and returns the value it leaves
[*] -> [*]
word put-libc-main
    "global main" say
    "main:" say
    "    push rbx" say
    "    push rbp" say
    "    push r12" say
    "    push r13" say
    "    push r14" say
    "    push r15" say
    "    sub rsp, 8" say
    "    mov [rel sys_argc], rdi" say
    "    mov [rel sys_argv], rsi" say
    "    lea r12, [rel dstack_top]" say
    "    lea r13, [rel rstack_top]" say
    gs-used? if "    call l2_gs_start" say end
    c-cbs @ if "    call l2_threads_init" say end
    put-start-checks
    opt-live @ if "    call w_live_2dstart" say end
    "    call w_main" say
    "    mov rax, 0" say
    "    lea rcx, [rel dstack_top]" say
    "    cmp r12, rcx" say
    "    je .no_exit_value" say
    "    mov rax, [r12]" say
    ".no_exit_value:" say
    opt-live @ if "    push rax\n    push rax\n    call w_live_2dstop\n    pop rax\n    pop rax" say end
    mc-on? tc-checks? or if "rax" put-mc-call end
    "    add rsp, 8" say
    "    pop r15" say
    "    pop r14" say
    "    pop r13" say
    "    pop r12" say
    "    pop rbp" say
    "    pop rbx" say
    "    ret" say
end

# The runtime's labels other code reaches (first: an :asm body may name
# them extern, which nasm takes only after their definition); a library's
# weak, so that a program linking it (or two libraries) has one of each.
# The stacks' sizes before them: in the header, so that nasm in parallel parts
# (np-plan) repeats them in each.
[*] -> [*]
word put-runtime-globals
    "%define DSTK_BYTES " put opt-dsz @ dup 0 == if drop 65536 end put-dec nl
    "%define RSTK_BYTES " put opt-rsz @ dup 0 == if drop 65536 end put-dec nl
    "%define TLS_BYTES 65536" say
    opt-rtx @ if
        "extern sys_argc\nextern sys_argv\nextern dstack\nextern dstack_top\nextern rstack\nextern rstack_top" say
        # (the eval library's code between two labels: --leak-check traces
        # the program's own calls, not the library's)
        mod-on @ not if "l2s_lib_text_lo:" say end
        ret
    end
    "sys_argc" rt-data
    "sys_argv" rt-data
    # (libl2's eval reads the program's stack)
    "dstack" rt-data
    "dstack_top" rt-data
    "rstack" rt-data
    "rstack_top" rt-data
    "section .data\nalign 8" say
    "sys_argc: dq 0" say
    "sys_argv: dq 0" say
    "section .text" say
end

# A library's words, global (each the definition its name selects, written,
# not inline, compile-only or an extern; typed functions, so a host taking one
# gets no copy of its code).
[*] -> [*]
word put-lib-globals
    0
    let i in
        while i nwords @ < do
            dict i Entry.[]
            let e in
                e Entry.label@ 0 >= e Entry.flags@ 68 band 0 == and
                e Entry.flags@ 144 band 144 != and
                e Entry.kind@ 0 == and
                and-if e extern-label? not end
                and-if e Entry.name@ e Entry.name_len@ find-name e == end
                and-if e Entry.name@ e Entry.name_len@ "<top>" s= not end
                if
                    "global " put
                    obuf @ e Entry.label@ +
                    let p in
                        while p u8@ ':' != do
                            p u8@ emit 1 p+!
                        end
                    end
                    ":function" say
                end
            end
            1 i+!
        end
    end
end

# A runtime buffer global (:data), weak in a library; one with
# --emit-header has its own of those only the compiler's code names (nasm
# wants the others, which code declares extern, global).
[*, addr:ptr | n:int] -> [*]
word rt-data
    opt-hdr @ if 2dup " sys_argc sys_argv dstack dstack_top " hd-listed? not if 2drop ret end end
    "global " put put
    opt-lib @ if ":data weak" else ":data" end put nl
end

# After the program's words: syscall, the start (unless the program has its
# own), the strings, and the runtime's stacks and buffers.
[*] -> [*]
word epilogue
    # (--debug: code the compiler makes is <generated>: the source file's line
    # sequence ends with its words)
    opt-debug @ if "%line 1+1 \"<generated>\"" say end
    put-aliases
    put-extern-labels
    opt-live @ if live-stubs end
    dict dce-named? if put-syscall end
    opt-lib @ if
        # (--emit-header: C's functions alone)
        opt-hdr @ if hd-put-functions else
            put-lib-globals
            opt-cabi @ if
                put-sysv-wrappers
            end
        end
        # (a library's :asm _start calls main too)
        own-start @ "main" find-name 0 != and if
            "main:" say
            "    jmp w_main" say
        end
    else
        own-start @ if
            # (main by that name, for the :asm _start, which calls it)
            "main:" say
            "    jmp w_main" say
        elif opt-libc @ if
            put-libc-main
        else
            put-start
        end
    end
    put-check-routines
    c-cbs @ opt-lib @ not and own-start @ not and if put-threads-init end
    put-gs-start
    opt-rtx @ mod-on @ not and if "l2s_lib_text_hi:" say end
    # (the strings and floats: read-only)
    "section .rodata" say
    # (the strings the code kept names: none of the dropped words' only)
    str-used
    let used in
        nstrings @ for
            nstrings @ r@ -
            let k in
                used if used k + u8@ else 1 end
                # (an embedded file: put-embeds's)
                embeds @ if k strings entry @ embed-of not and end
                if
                    "S" put k put-dec ": db " put
                    k strings entry dup Text.at@ swap Text.len@
                    let a n in
                        # (", " between the bytes)
                        n for
                            a n + r@ - u8@ put-dec ", " put
                        end
                    end
                    "0" say
                end
            end
        end
        used if used hfree end
    end
    put-flts
    "section .data" say
    put-late-matches
    opt-se @ if
        # (meta.sl's `extern l2_source_catalog:weak` made a comment: the
        # catalog is defined below, and nasm 2.x does not take an extern of
        # a label the file defines)
        ct-data ct-data-n @
        let a n in
            0
            let i in
                while i 29 + n <= do
                    a i + u8@ 'e' == if
                        a i + 29 "extern l2_source_catalog:weak" s=
                        i 0 == or-if a i + 1 - u8@ is? ['\n' | ' ' | '\t'] end and
                        if a i + ';' u8! end
                    end
                    1 i+!
                end
            end
        end
    end
    ct-data ct-data-n @ 0 put-data
    # (a --debug library: the table names its words for its DWARF
    # information, frame-table's; its labels are its own)
    opt-ch @ opt-lib @ not opt-debug @ or and if
        put-crash-data
    end
    opt-wt @ if
        put-word-table
    end
    opt-live @ if
        put-live-info
    end
    opt-se @ if
        put-source-embed
    end
    embeds @ if str-used dup put-embeds dup if hfree else drop end end
    "section .bss" say
    nbss @ if "[rel bss_list_" nbss @ refs-used else 0 end
    let used in
        nbss @ for i in
            used if used i + u8@ else 1 end if
                "alignb 16" say
                "bss_list_" put i put-dec ": resq " put i bss entry @ 1 + put-dec nl
            end
        end
        used if used hfree end
    end
    ct-pre-n @ if
        "section .text" say
        ct-pre ct-pre-n @ put
        "section .bss" say
    end
    put-ct-bss
    opt-ch @ if rt-crash-bss end
    fault-line? if
        "alignb 16" say
        "__l2_fault_stack: resb 16384" say
    end
    opt-cov @ if
        "alignb 4096" say
        "__l2_points: resb " put cov-size put-dec nl
    end
    # (compile-time code's bss in place of the runtime's has its symbols)
    bss-set @ opt-rtx @ or if
        opt-rtx @ if
            "extern list_capture_sp\nextern list_capture_stack\nextern l2_tls_on\nextern __tls_main" say
        end
        "alignb 8" say
        "l2_c_stacks: resq 2" say
        ret
    end
    # (the stacks at 64-byte boundaries, so their tops are at one too
    # with the default sizes: where in a cache line the top cells sit
    # otherwise followed the program's data, and moved a hot loop's time
    # by some 7%)
    "alignb 64" say
    opt-sg @ if
        "dstack_guard: resb 8192" say
    end
    "dstack: resb " put opt-dsz @ dup 0 == if drop 65536 end put-dec nl
    "dstack_top:" say
    opt-hdr @ if "l2_ch_dtop:" say end
    # (some room between the top and the next guard page: -O1 code loads the
    # cell at r12 ahead, an empty stack's too, and `10 dump` shows cells past
    # the live ones)
    opt-sg @ if "resb 4096" say end
    "alignb 64" say
    opt-sg @ if
        "rstack_guard: resb 8192" say
    end
    "rstack: resb " put opt-rsz @ dup 0 == if drop 65536 end put-dec nl
    "rstack_top:" say
    opt-hdr @ if "l2_ch_rtop:" say end
    "list_capture_sp" rt-data
    "list_capture_stack" rt-data
    "l2_tls_on" rt-data
    "alignb 16" say
    "list_capture_sp: resq 1" say
    "list_capture_stack: resq 1024" say
    # (set while threads run: the code finds its thread's state through GS)
    "l2_tls_on: resq 1" say
    # (the main thread's block of the stdlib's state: core.sl's tls)
    "__tls_main" rt-data
    # (its header 128 bytes before it, as every thread's)
    "alignb 64" say
    "resb 128" say
    "__tls_main: resb 65536" say
    "l2_c_stacks: resq 2" say
end
