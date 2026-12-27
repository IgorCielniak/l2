# The types of a word's cells found in its code (--emit-types): of an input by
# what it is given to, of an output by what is left there.  The kind check
# (l2s_kinds.sl) is made in rounds, each with the kinds the one before found.
#
# While it runs (kx-on) an input whose kind is not known is a value of its own
# in the kind check: no kind (its low 32 bits 0), the input's number from 1 in
# the bits from 32 on; with bit 48 a sum it is in, a second input of the sum in
# the bits from 40 on.

global kx-on            # the rounds are made
global kx-tab           # by word: what the round found (0: nothing)
global kx-level         # how sure a kind must be to be used by the next round
sized_global kx-name 208
global kx-now           # what is found of the word gone through now (0: nothing)
global kx-zero          # the output joined may be a literal 0

# What was found of a cell.
struct Found
    field kind int          # -1: more kinds than one; of an output its value
    field sure int          # 3: given to a word that asks for it, 2: an address
                            # read or compared with one of it, 1: arithmetic; 0: nothing
    field zero int          # an output: 0 on some way
    field sum int           # a number is added to it
    field given int         # what the callers give it (-1: more than one kind)
    field guess int         # its kind is arithmetic's: the callers know better
end

#kx-table [* | entry:Entry] -> [* | founds:ptr]
# What is found of the word's cells: the inputs, then the outputs (0: its
# effect is not known, or varies).
word kx-table
    dup kf-of swap entry-no 8 * kx-tab @ +
    let s:Sig at in
        s 100 < if 0 ret end
        s.ins@ SIG-TAIL band if 0 ret end
        at @ 0 == if
            s.ins@ 0xffffffff band s.outs@ + 1 + Found.size *
            let n in at n halloc dup n 0 fill-bytes ! end
        end
        at @
    end
end

#kx-arg? [* | c] -> [* | flag]
# The value is an input of no kind known, or a sum with one.
word kx-arg? let c in c 0xffffffff band 0 == c 0 != and end end

#kx-first [* | c] -> [* | i]
word kx-first 32 shr 255 band end
#kx-second [* | c] -> [* | i]
word kx-second 40 shr 255 band end
#kx-sum? [* | c] -> [* | flag]
word kx-sum? 48 shr 1 band end
#kx-value [* | i] -> [* | c]
word kx-value 32 shl end

#kx-address? [* | id] -> [* | flag]
word kx-address? 0xffff band kd-form dup 2 == swap 5 == or end

#kx-both [*, a | b] -> [* | id]
# The kind of a cell found to be of both (-1: they have nothing in common).
word kx-both
    let a b in
        a b == if a ret end
        a -1 == b -1 == or if -1 ret end
        # (a text's address and its length are more than an address and a number)
        a 0xffff band K-STR == if b 0xffff band K-STR == not if a ret end end
        b 0xffff band K-STR == if b ret end
        a b kd-under? if a ret end
        b a kd-under? if b ret end
        a kd-form 1 == b kd-form 1 == and if K-INT ret end
        a kx-address? b kx-address? and if
            a K-PTR == if b elif b K-PTR == if a else K-PTR end ret
        end
        # (an int's literal kinds: an enum given to a word that takes an int)
        a kd-form 1 == if b kd-form dup 4 == swap 7 >= or if b ret end end
        b kd-form 1 == if a kd-form dup 4 == swap 7 >= or if a ret end end
        -1
    end
end

#kx-note [*, i, kind | sure] -> [*]
# Input i (from 1) is of the kind.
word kx-note
    let i k sure in
        i 0 == kx-now @ 0 == or if ret end
        kx-now @ i 1 - Found.[]
        let f:Found in
            sure f.sure@ < if ret end
            sure f.sure@ > if
                # (what was seen before only makes it closer)
                f.sure@ 0 != f.kind@ k kx-both k != and f.kind@ -1 != and if f.kind@ k kx-both dup -1 == if drop k end else k end
                f.kind! sure f.sure! ret
            end
            f.kind@ k kx-both f.kind!
        end
    end
end

#kx-used [*, c, kind | sure] -> [*]
# The value is given where one of the kind is asked.
word kx-used
    let c k sure in
        c kx-arg? k 0xffff band 0 != and not if ret end
        c kx-sum? not if c kx-first k sure kx-note ret end
        k kx-address? if
            # (with a number known added to it, it is the address)
            c kx-first K-PTR c kx-second if 1 else 2 end kx-note c kx-second K-INT 1 kx-note
        elif k kd-form 1 == if
            c kx-first K-INT 1 kx-note c kx-second K-INT 1 kx-note
        end
    end
end

#kx-summed [* | c] -> [*]
# A number is added to the value.
word kx-summed
    let c in
        kx-now @ c kx-sum? not and if kx-now @ c kx-first 1 - Found.[] 1 Found.sum! end
    end
end

#kx-given [*, i:int | c] -> [*]
# The word called (kw-callee) gets the value as its input i, of no kind known.
word kx-given
    dup KC-ZERO band if drop 0
    # (a global's name, a word's address)
    elif dup KC-WORD band 0 != over kc-one kc-id 0 == and if drop K-PTR
    else kc-one kc-id end
    let i k in
        k 0 == if ret end
        kw-callee @ kx-table
        let fs in
            fs 0 == if ret end
            fs i Found.[]
            let f:Found in f.given@ if f.given@ k kx-both else k end f.given! end
        end
    end
end

#kx-guess? [* | i:int] -> [* | flag]
# The kind of input i of the word called is a guess.
word kx-guess?
    kw-callee @ kx-table
    let i fs in fs if fs i Found.[] Found.guess@ else 0 end end
end

#kx-text [*, c1, c2 | kind] -> [*]
# Two values given where a kind of two cells is asked.
word kx-text
    let a b k in
        k K-STR == a kx-arg? and b kx-arg? and if
            a kx-sum? b kx-sum? or if a K-PTR 3 kx-used b K-INT 3 kx-used ret end
            b kx-first a kx-first 1 + == if
                a k 3 kx-used b k 1 16 shl bor 3 kx-used
            else a K-PTR 3 kx-used b K-INT 3 kx-used end
        elif k K-STR == if a K-PTR 3 kx-used b K-INT 3 kx-used end
    end
end

#kx-op [*, op:LogOp, a | b] -> [* | c]
# What an operator leaves when a kind of its two values is not known.
word kx-op
    let o:LogOp a b in
        o.a@ o.n@
        match
            ["+"] =>
                a kx-arg? b kx-arg? and if
                    a kx-sum? b kx-sum? or if 0 ret end
                    a b kx-first 40 shl bor 1 48 shl bor ret
                end
                a kx-arg? if a b else b a end
                let v w in
                    v kx-arg? not if 0 ret end
                    w kx-address? if v K-INT 1 kx-used K-PTR ret end
                    w kc-id kd-form 1 == if v kx-summed v 1 48 shl bor ret end
                    0
                end
            ["-"] =>
                a kx-arg? b kc-id kd-form 1 == b kc-id 0 != and and if a kx-summed a 1 48 shl bor ret end
                b kx-arg? if
                    a kc-id kd-form 1 == a kc-id 0 != and if b K-INT 1 kx-used K-INT ret end
                    a kx-address? a kc-id 0 != and if 0 ret end
                end
                0
            ["min" | "max"] =>
                a kc-id 0 != if b a kc-id 2 kx-used a kc-id ret end
                b kc-id 0 != if a b kc-id 2 kx-used b kc-id ret end
                0
            [_] =>
                a K-INT 1 kx-used b K-INT 1 kx-used
                a kc-id b kc-id bor 0 != kx-level @ 0 <= or if K-INT else 0 end
        end
    end
end

#kx-compare [*, op:LogOp, a:int | b] -> [*]
# A comparison with a value whose kind is not known.
word kx-compare
    let o:LogOp a b in
        a kx-arg? not if a b a! b! end
        a kx-arg? b kc-id 0 != and not if ret end
        b KC-LIT band if
            o.a@ u8@ dup '<' == swap '>' == or if a K-INT 1 kx-used end
        else a b kc-id 2 kx-used end
    end
end

#kx-round-start [*] -> [*]
# What the callers give is found anew: before, it may have been a guess.
word kx-round-start
    nwords @ for i in
        i 8 * kx-tab @ + @ i 8 * kf-tab @ + @
        let fs s:Sig in
            fs s 100 >= and if s.ins@ 0xffffffff band for k in fs k Found.[] 0 Found.given! end end
        end
    end
end

#kx-start [*] -> [*]
# Before the ops of a word are gone through once (kx-now is made anew).
word kx-start
    kw-e @ kx-table kw-e @ kf-of
    let at s:Sig in
        at kx-now!
        at 0 == if ret end
        s.ins@ 0xffffffff band s.outs@
        let nin nout in
            nin nout + for i in kx-now @ i Found.[] let f:Found in 0 f.kind! 0 f.sure! 0 f.zero! 0 f.sum! end end
            nin for i in
                s i kf-cell SigCell.kind@ kc-id 0 == i 200 < and if i nin - i 1 + kx-value kw! end
            end
        end
    end
end

#kx-returns [*, sig:Sig | d] -> [*]
# A return at that depth: what the outputs are.
word kx-returns
    let s:Sig d in
        kx-now @ 0 == if ret end
        s.ins@ 0xffffffff band s.outs@
        let nin nout in
            nout for i in
                kx-now @ nin i + Found.[] d nout - i + kw@
                let f:Found v in
                    v KC-CELL band if v kc-one v! end
                    v KC-ZERO band if
                        1 f.zero!
                    elif f.sure@ 0 == if
                        v f.kind! 1 f.sure!
                    elif f.kind@ v != if
                        f.kind@ kx-arg? v kx-arg? or if 0 else f.kind@ v kc-join end f.kind!
                    end
                end
            end
        end
    end
end

#kx-blank-sig [*, ins | outs] -> [* | sig:Sig]
# A signature of cells of which nothing is known.
word kx-blank-sig
    let i o in
        i o + sig-size halloc dup i o + sig-size 0 fill-bytes
        let s:Sig in
            i s.ins! o s.outs!
            i o + for k in s k kf-cell let c:SigCell in -1 c.like! 1 c.code! "x" c.item_len! c.item! end end
            s
        end
    end
end

#kx-selected? [* | entry:Entry] -> [* | flag]
# One of the definitions the check goes through.
word kx-selected?
    let e:Entry in
        e.before@ 0 == if e.name@ e.name_len@ find-name e == else 0 end
        if e lw-rec Def.logged@ e.flags@ 16 band or 0 != else 0 end
    end
end

#kx-sigs [*] -> [*]
# A signature for each word that has none with a kind: its cells are counted.
word kx-sigs
    nwords @ for i in
        dict i Entry.[]
        let e:Entry in
            e kx-selected? e.kind@ 7 != and if
                e kf-of 1 == if
                    kf-quiet 1 !
                    e kf-build
                    kf-quiet 0 !
                    dup 0 == if
                        drop e fx-found
                        let n m in
                            n 0 >= m 0 >= and n 60 < and m 60 < and e fx-read fx-ok @ not and if n m kx-blank-sig else 1 end
                        end
                    end
                    # (a global's name)
                    dup 100 >= if dup Sig.ins@ 0 == over Sig.outs@ 1 == and else 0 end if e.name@ e.name_len@ gv-global? if dup 0 kf-cell K-PTR SigCell.kind! end end
                    i 8 * kf-tab @ + swap !
                end
            end
        end
    end
end

#kx-stored [* | entry:Entry] -> [* | kind]
# What is put into the variable or the field whose value the word reads: the
# kind NAME! is given, of a word NAME or NAME@ (0: not known).
word kx-stored
    let e:Entry in
        e.name_len@
        let n in
            n 0 == n 200 > or if 0 ret end
            e.name@ kx-name n copy-bytes
            e.name@ n 1 - + u8@ '@' == if n 1 - n! end
            kx-name n + '!' u8!
            kx-name n 1 + find-name
            let w:Entry in
                w if w kf-of else 0 end
                let s:Sig in
                    s 100 < if 0 ret end
                    s.outs@ 0 != s.ins@ 1 < or s.ins@ 2 > or if 0 ret end
                    # (u32!, u16!: a library's word stores what anyone has)
                    s.ins@ 2 == if w lw-rec Def.file@ file-stdlib? else 0 end if 0 ret end
                    s s.ins@ 1 - kf-cell SigCell.kind@ kc-id
                    dup 0 == if drop w kx-table s.ins@ 1 - Found.[] Found.given@ 0 max end
                end
            end
        end
    end
end

#kx-program? [*] -> [* | flag]
# There is a word main.
word kx-program?
    nwords @ for i in
        dict i Entry.[] let e:Entry in e.name@ e.name_len@ "main" s= if 1 ret end end
    end
    0
end

#kx-with-given [*, kind, sure | given] -> [* | kind]
# The kind found of an input, when the callers give the kind (-1: more than
# one). Arithmetic is made with a float's bits, an address and an enum's
# values too, and a word for one struct can be for all of them: the callers
# know better there.
word kx-with-given
    let k sure g in
        g 0 == g k == or g -1 != g 0xffff band K-STR == and or if k ret end
        # (a kind over int, a descriptor: with arithmetic it is a number)
        k K-INT == sure 1 == and if g -1 == if 0 elif g kd-form 4 == g kc-root K-INT == and if k else g end ret end
        # (nor is a sum of two an address where a number is given)
        k kx-address? sure 1 == and if g -1 == if 0 ret end g kd-form 1 == if g ret end end
        k kx-address? k kc-id K-PTR != and if
            g -1 == if K-PTR ret end
            g kx-address? g k kd-under? not and k g kd-under? not and if K-PTR ret end
        end
        k
    end
end

#kx-apply [*] -> [*]
# The kinds found put into the signatures.
word kx-apply
    kx-program? let whole in
    nwords @ for i in
        i 8 * kf-tab @ + @
        let s:Sig in
            s 100 >= if s.outs@ 1 == s.ins@ 1 <= and else 0 end if
                s s.ins@ kf-cell
                let c:SigCell in
                    c.kind@ 0 == if dict i Entry.[] dup kx-selected? if kx-stored c.kind! else drop end end
                end
            end
        end
    end
    nwords @ for i in
        # (a library's word may be given anything else by another program)
        # (nor is a file without a main all there is)
        kx-level @ 0 < whole and if dict i Entry.[] lw-rec Def.file@ file-stdlib? not else 0 end
        i 8 * kx-tab @ + @ i 8 * kf-tab @ + @
        let own fs s:Sig in
            fs s 100 >= and if
                s.ins@ 0xffffffff band s.outs@
                let nin nout in
                    nin for k in
                        s k kf-cell fs k Found.[]
                        let c:SigCell f:Found in
                            c.kind@ kc-id 0 == f.sure@ kx-level @ >= and f.kind@ 0 > and if
                                f.kind@
                                # (a text's cells only both)
                                dup 0xffff band K-STR == if
                                    drop
                                    f.kind@ K-STR == if
                                        k 1 + nin < if fs k 1 + Found.[] Found.kind@ K-STR 1 16 shl bor == s k 1 + kf-cell SigCell.kind@ 0 == and else 0 end
                                        if
                                            s k 1 + kf-cell K-STR 1 16 shl bor SigCell.kind! K-STR
                                        else K-PTR end
                                    else K-INT end
                                end
                                f.sure@ f.given@ kx-with-given
                                c.kind!
                                f.sure@ 1 == if 1 f.guess! end
                            # (what the callers give is known by now)
                            elif f.guess@ f.given@ 0 != and if
                                c.kind@ 1 f.given@ kx-with-given c.kind!
                            end
                            # (a number is added to it: one too, or an address if
                            # that is what it is given)
                            kx-level @ 0 <= f.sum@ 0 != and c.kind@ 0 == and f.sure@ 0 == and if
                                f.given@ kx-address? f.given@ 0 > and if K-PTR elif f.given@ -1 != if K-INT else 0 end
                                c.kind!
                                1 f.guess!
                            end
                            # (an :asm word that only moves it takes anything)
                            own c.kind@ 0 == and f.sure@ 0 == and dict i Entry.[] Entry.flags@ 16 band 0 == and f.given@ 0 > and if f.given@ c.kind! end
                        end
                    end
                    nout for k in
                        s nin k + kf-cell fs nin k + Found.[]
                        let c:SigCell f:Found in
                            c.kind@ kc-id 0 == if
                                f.sure@ if
                                    f.kind@ kx-arg? if
                                        f.kind@ kx-sum? not if
                                            c.like@ 0 < if f.kind@ kx-first 1 - c.like! end
                                        end
                                    elif f.kind@ kc-id kd-cells 1 == if f.kind@ kc-id c.kind!
                                    # (one cell of a text)
                                    else f.kind@ kc-one kc-id c.kind! end
                                elif f.zero@ if K-INT c.kind! end
                            end
                        end
                    end
                end
            end
        end
    end
    end
end

#kx-tb-cell [*, sig:Sig, i, found:Found | last:flag] -> [*]
# A cell's type, `, ` or ` | ` before it: `+` for a text's second one, `=N` for the one of input N, `?`
# when it is not known (`?int`: its callers give it ints); `|0` behind it when it may be none.
word kx-tb-cell
    ef-tb-part
    let s i f:Found in
        s i kf-cell
        let c:SigCell in
            c.kind@ 16 shr 255 band if '+' tb-byte ret end
            c.kind@ kc-id if c.kind@ kc-id kd-name tb-append
            elif c.like@ 0 >= if '=' tb-byte c.like@ tb-dec
            else
                '?' tb-byte
                f if f.sure@ 0 == i s Sig.ins@ 0xffffffff band < and f.given@ 0 > and else 0 end
                if f.given@ kd-name tb-append end
            end
            i s Sig.ins@ 0xffffffff band >= f 0 != and if
                f.zero@ c.kind@ kc-id 0 != and if c.kind@ kx-address? if "|0" tb-append end end
            end
        end
    end
end

#kx-emit-one [*, entry:Entry | i] -> [*]
# A line of --emit-types: FILE:LINE, the name and the effect with the types it
# takes and those it leaves, tabs between.
word kx-emit-one
    ct-tb-n @
    let e:Entry i s in
        e lw-rec
        let r:Def in
            r.file@ if r.file@ file-abs-path str-text tb-append else '-' tb-byte end
            ':' tb-byte r.line@ tb-dec '\t' tb-byte
        end
        e.name@ e.name_len@ fx-source-name tb-append '\t' tb-byte
        i 8 * kf-tab @ + @ i 8 * kx-tab @ + @
        let sig:Sig fs in
            sig 100 < if '?' tb-byte
            else
                sig.ins@ 0xffffffff band sig.outs@
                let nin nout in
                    "[*" tb-append
                    nin for k in sig k fs if fs k Found.[] else 0 end k 1 + nin == kx-tb-cell end
                    "] -> [*" tb-append
                    nout for k in sig nin k + fs if fs nin k + Found.[] else 0 end k 1 + nout == kx-tb-cell end
                    ']' tb-byte
                end
            end
        end
        '\n' tb-byte
        1 ct-tb s + ct-tb-n @ s - write-all
        ct-tb-n s !
    end
end

#kx-emit [*] -> [*]
# --emit-types, the rounds made by fx-analyse.
word kx-emit
    nwords @ for i in
        dict i Entry.[] dup kx-selected? if i kx-emit-one else drop end
    end
end
