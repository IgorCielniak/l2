# ===========================================================================
#  printf's %v
# ===========================================================================
#
# A word marked takes-format (fmt.sl's) reads a printf format, its last
# input.  When the call comes right after a literal with a %v, the kind of
# each %v's value picks how it is printed: a letter of printf's own for a
# number, an address or a string, else the kind's word K.show (derive.sl
# makes one), whose address goes after the value (fmt.sl's %v takes both).
#
# The code calls a word of its own between the literal and the call,
# _fmt_call_N, which is no op of the log: the checks see the call as it is
# written.  It is made when the text is read (fv-define), as the kinds are
# known then; it puts the words' addresses in and gives the format printf
# reads.  A program without %v has only the calls' records.

# A call with a literal format.
struct FormatCall
    field at ptr            # its token
    field lit ptr           # the literal's
    field lit_len int
    field pos int           # its op's place in the log (the offset; -1: none)
    field own Entry*        # the definition it is in
    field cells int         # the cells the placeholders take (a string's %v
                            # two, once it is known to be one)
    field shown int         # how many %v
    field args ptr          # with a %v: the arguments' letters (`*` too), a
    field count int         # byte each, and their count
    field kinds ptr         # each argument's kind (-1: not seen)
end

global fv-lit           # the string literal read last, its length, and the
global fv-litn          # tokens read with it (tok-count)
global fv-litc
global fv-tab
global fv-n
global fv-c
global fv-nv            # those with a %v
global fv-done          # those before it have their words
global fv-seeing        # the definitions are followed for the values' kinds
global fv-outs          # a call's outputs, as kf-side reads them
global fv-blind         # the definition last told not to be followed
global fv-lost          # an unknown word that is why
global fv-now           # the record whose word is being made

inline word fv-rec FormatCall.size * fv-tab @ + end

# ---- The format

#fv-after [*, a, n | i] -> [* | i']
# Past the flags and digits at i.
word fv-after
    let a n i in
        while i n < if a i + c@ match [48..57 | '-' | '+' | ' ' | '#'] => 1 [_] => 0 end else 0 end do i 1 + i! end
        i
    end
end

#fv-next [*, a, n | i] -> [*, stars, at | next]
# The placeholder after the % before i: how many `*`, where its letter is
# (the end: none), and what follows it.
word fv-next
    0 let a n i stars in
        a n i fv-after i!
        i n < if a i + c@ '*' == else 0 end if i 1 + i! stars 1 + stars! end
        i n < if a i + c@ '.' == else 0 end if
            i 1 + i!
            i n < if a i + c@ '*' == else 0 end if i 1 + i! stars 1 + stars! else a n i fv-after i! end
        end
        while i n < if a i + c@ match ['h' | 'l' | 'L' | 'q' | 'j' | 'z' | 't'] => 1 [_] => 0 end else 0 end do i 1 + i! end
        stars i i 1 + n min
    end
end

#fv-takes [* | letter] -> [* | cells]
# The cells a letter takes.
word fv-takes
    match
        ['s'] => 2
        ['d' | 'i' | 'u' | 'x' | 'X' | 'o' | 'b' | 'p' | 'c' | 'f' | 'e' | 'g' | 'F' | 'E' | 'G' | 'v'] => 1
        [_] => 0
    end
end

#fv-scan [*, a, n | to] -> [*, cells, shown | count]
# The arguments of a literal's text: their cells, how many are a %v's, and
# their count; their letters at to, when it is not 0.
word fv-scan
    0 0 0 0
    let a n to i cells shown count in
        while i n < do
            a i + c@ '%' == if
                a n i 1 + fv-next
                let stars at next in
                    stars for
                        to if to count + '*' c! end
                        count 1 + count! cells 1 + cells!
                    end
                    at n < if a at + c@ else 0 end
                    let letter in
                        letter fv-takes dup if
                            to if to count + letter c! end
                            count 1 + count!
                            letter 'v' == if shown 1 + shown! end
                        end
                        cells + cells!
                    end
                    next i!
                end
            else
                i 1 + i!
            end
        end
        cells shown count
    end
end

# ---- A call read

#fv-literal? [*] -> [* | flag]
# The token before was a string literal.
word fv-literal? fv-litc @ 1 + tok-count @ == fv-lit @ 0 != and end

#fv-find [*] -> [* | rec:FormatCall]
# The record of the call the token is (0: none), the last made first.
word fv-find
    fv-n @ let i in
        while i do
            i 1 - i!
            i fv-rec FormatCall.at@ tok @ == if i fv-rec ret end
        end
        0
    end
end

#fv-name [* | rec:FormatCall] -> [*, addr | n]
# Its word's name (in ct-tb's text, kept).
word fv-name
    ct-tb-n @
    let r s in
        "_fmt_call_" tb-append r fv-tab @ - FormatCall.size / tb-dec
        s tb-take str-text
    end
end

#fv-call [* | entry] -> [*]
# A call of a word that takes a format, being compiled.
word fv-call
    drop
    fv-literal? not if ret end
    lg-mute @ lg-on @ 0 == or if
        # (an inline word's copy: the call it copies)
        fv-find
    else
        fv-lit @ 1 + fv-litn @ 2 - 0 max 0 fv-scan
        let cells shown count in
            fv-tab fv-n fv-c FormatCall.size sr-room
            fv-n @ fv-rec
            let r:FormatCall in
                tok @ r.at! fv-lit @ r.lit! fv-litn @ r.lit_len!
                # (the op is logged already)
                lg-n @ LogOp.size - r.pos! kd-own @ r.own! cells r.cells! shown r.shown!
                0 r.args! count r.count! 0 r.kinds!
                shown if
                    count halloc r.args!
                    count 8 * halloc r.kinds!
                    r.lit@ 1 + r.lit_len@ 2 - r.args@ fv-scan 2drop drop
                    fv-nv fv-nv @ 1 + !
                    # (in a match's guard: no op of the log)
                    r.pos@ lg-guards >= if
                        kd-nt kd-ntn kd-ntc KindNote.size sr-room
                        kd-nt @ kd-ntn @ KindNote.[]
                        let t:KindNote in
                            r.pos@ t.pos! kd-own @ as int 4 * 3 + t.what! fv-n @ t.kind!
                            0 t.cell! 0 t.name! 0 t.name_len!
                        end
                        kd-ntn kd-ntn @ 1 + !
                    end
                end
                fv-n fv-n @ 1 + !
                r
            end
        end
    end
    let r:FormatCall in
        r 0 == if ret end
        r.shown@ 0 == if ret end
        tok @ tok-len @ r fv-name tok-len swap ! tok swap !
        add-ref
        rc-st? if
            7 tok @ tok-len @ rc-name rc-put
        else
            "    call " type tok @ tok-len @ put-name nl
        end
        tok-len swap ! tok swap !
    end
end

#fv-ct [* | entry] -> [* | entry]
# One in code the compile-time machine reads: in the REPL the program's.
word fv-ct
    fv-literal? not if ret end
    fv-lit @ 1 + fv-litn @ 2 - 0 max 0 fv-scan drop nip 0 == if ret end
    ct-plain @ if fv-find else 0 end
    let r in
        r if r fv-name find-name else 0 end
        let e in
            e if 3 e dict - cg-op ret end
        end
    end
    "[format-kind-unknown] %v in compile-time code: its values have no kinds there; name a letter (%d, %s), or make the text with repr" fail-tok
end

# ---- Its effect and its values' kinds

#fv-op [*, op:LogOp | entry:Entry] -> [* | rec:FormatCall]
# The record of the op, a call with a literal format in a definition with
# a %v (else 0).
word fv-op 0 fv-op-any end

#fv-op-any [*, op:LogOp, entry:Entry | any:flag] -> [* | rec:FormatCall]
# The same, any: also in a definition without a %v.
word fv-op-any
    let o:LogOp e any in
        o.a@ o.n@ fx-entry dup if Entry.flags@ 0x1000000000000 band end 0 == if 0 ret end
        fv-n @
        let i in
            while i do
                i 1 - i!
                i fv-rec
                let r:FormatCall in
                    r.own@ e == r.pos@ o lg-buf - == and if
                        any if r ret end
                        i for j in
                            i j - 1 - fv-rec let q:FormatCall in q.own@ e != if break end q.shown@ if r ret end end
                        end
                        fv-n @ i - for j in
                            i j + fv-rec let q:FormatCall in q.own@ e != if break end q.shown@ if r ret end end
                        end
                        0 ret
                    end
                end
            end
        end
        0
    end
end

#fv-effect [*, rec:FormatCall, addr | n] -> [*, in | out]
# The cells the call takes and leaves: those its word's comment has besides
# the `...`, and the format's arguments.
word fv-effect
    fx-entry fx-read
    let r:FormatCall in
        r.cells@ 0
        let takes st in
            fx-inn @ 1 + for i in
                i fx-inn @ == if 1 else fx-ina @ i + c@ dup ',' == swap '|' == or end if
                    fx-ina @ st + i st - fx-trim
                    let a n in
                        n 0 == a n "*" s= or a n "..." has-text? or not if a n kd-item-cells takes + takes! end
                    end
                    i 1 + st!
                end
            end
            takes fx-out @ 0 max
        end
    end
end

#fv-called [*, rec:FormatCall, addr, n, d | nd] -> [*]
# The kinds after such a call: what is below its cells stays, what it
# leaves has its comment's.
word fv-called
    let r a n d nd in
        r a n fv-effect
        let takes gives in
            d takes - d nd kw-forget
            a n fx-entry
            let e in
                fv-outs @ 0 == if fv-outs 32 SigCell.size * halloc ! end
                gives 32 > fx-outa @ 0 == or nd d - gives takes - != or if ret end
                fv-outs @ fx-outa @ fx-outn @ e 1 kf-side
                gives for i in nd gives - i + fv-outs @ i SigCell.[] SigCell.kind@ kw! end
            end
        end
    end
end

#fv-see [*, i | d] -> [*]
# The kinds of a call's values, the depth being d.
word fv-see
    swap fv-rec
    let d r:FormatCall in
        d 2 - d!
        r.count@
        let k in
            while k do
                k 1 - k!
                r.args@ k + c@
                let c in
                    c 's' == if
                        d 2 - d!
                    elif c 'v' != if
                        d 1 - d!
                    else
                        d 1 - kw@
                        let v in
                            v kc-id
                            let id in
                                id if id kd-form 6 == else 0 end if
                                    # (its last cell on top: the whole value, else a cell of one)
                                    v 16 shr 255 band 1 + id kd-cells != if v kc-part-id id! end
                                elif v KC-CELL band if
                                    K-PTR id!
                                elif id 0 == v KC-LIT KC-ZERO bor band 0 != and if
                                    K-INT id!
                                end
                                r.kinds@ k 8 * + id !
                                id if id kd-cells else 1 end d swap - d!
                            end
                        end
                    end
                end
            end
        end
    end
end

#fv-seen [*, rec:FormatCall | k] -> [* | id]
# The kind of an argument, a %v's (-1: not seen, 0: not known).
inline word fv-seen 8 * swap FormatCall.kinds@ + @ end

#fv-cells [* | rec:FormatCall] -> [* | cells]
# The cells its arguments take, by the kinds seen.
word fv-cells
    let r:FormatCall in
        0
        r.count@ for k in
            r.args@ k + c@
            let c in
                c '*' == if 1
                elif c 'v' == if r k fv-seen dup 0 > if kd-cells else drop 1 end
                else c fv-takes end
            end
            +
        end
    end
end

#fv-dead? [* | entry:Entry] -> [* | flag]
# Not code of the program: compile-time code, or a definition another one
# replaced.
word fv-dead? dup ct-def? if drop 1 ret end dup Entry.name@ over Entry.name_len@ find-name != end

#fv-follow [*] -> [*]
# The definitions with a %v whose word is not made followed for the
# values' kinds, again while an argument has other cells than was thought.
word fv-follow
    fv-seeing 1 !
    8 for
        kw-begin
        fx-sp fx-scr ! fx-td 0 !
        fx-tab nwords @ FxRec.size * 0 fill-bytes
        fv-n @ fv-done @ - for i in
            fv-done @ i + fv-rec
            let r:FormatCall in
                r.shown@ if r.count@ for k in r.kinds@ k 8 * + -1 ! end end
            end
        end
        fv-n @ fv-done @ - for i in
            fv-done @ i + fv-rec
            let r:FormatCall in
                r.shown@ if r.own@ fv-dead? not else 0 end if
                    r.own@ Entry.name@ r.own@ Entry.name_len@ fx-effect-of 2drop 2drop
                end
            end
        end
        0
        let more in
            fv-n @ fv-done @ - for i in
                fv-done @ i + fv-rec
                let r:FormatCall in
                    r.shown@ if
                        r fv-cells
                        let cells in cells r.cells@ != if cells r.cells! 1 more! end end
                    end
                end
            end
            more not if break end
        end
    end
    kw-wn 0 !
    fv-seeing 0 !
end

#fv-pending? [* | entry] -> [* | flag]
# The definition has a %v whose word is not made (or what it leaves is asked
# for: l2s_show.sl).
word fv-pending?
    let e in
        e ko-asked? if 1 ret end
        fv-n @ fv-done @ - for i in
            fv-done @ i + fv-rec
            let r:FormatCall in r.own@ e == if r.shown@ if 1 ret end end end
        end
        0
    end
end

# ---- The words made

#fv-word [*, a, n, b | m] -> [* | text]
# The name a b (a string), when a word has it, else 0.
word fv-word
    ct-tb-n @
    let a n b m s in
        a n tb-append b m tb-append
        s tb-take dup str-text find-name 0 == if drop 0 end
    end
end

#fv-helper [*, a | n] -> [* | text]
# fmt.sl's word of the name, which an `import ... as` may have put a prefix
# on.
word fv-helper
    let a n in
        a n find-name if a n ct-str ret end
        nwords @ for i in
            dict i Entry.[]
            let e:Entry in
                e.name_len@ n > if e.name@ e.name_len@ + n - n a n s= if e.name@ e.name_len@ n - 1 - + c@ '.' == else 0 end else 0 end if
                    e.name@ e.name_len@ ct-str ret
                end
            end
        end
        a n ct-str
    end
end

#fv-how [* | id] -> [*, letter | word]
# How a value of the kind is printed: the letter, and for a `v` the word's
# name (0 0: nothing prints it).
word fv-how
    let id in
        begin
            id K-STR > if
                id kd-name ".show" fv-word dup if 'v' swap ret end drop
                id kd-form 7 == id kd-form 8 == or if
                    id kd-name ".name" fv-word dup if
                        ct-tb-n @
                        let name s in
                            "_fmt_kind_" tb-append id kd-name tb-append s tb-take
                            let w in
                                w str-text find-name 0 == if
                                    "word " tb-append w str-text tb-append " dup " tb-append name str-text tb-append " " tb-append
                                    "_fmt_show_name" fv-helper str-text tb-append " end\n" tb-append
                                    s tb-take str-text fv-compile
                                end
                                'v' w ret
                            end
                        end
                    end
                    drop 'd' 0 ret
                end
            end
            id K-STR == if 's' 0 ret end
            id kd-form
            match
                [1] => 'd' 0 ret
                [2] => 'p' 0 ret
                [3] => 'v' "_fmt_show_float" fv-helper ret
                [4 | 9] => id kd-base id!
                # (a pointer: not a struct's, nor a variant's)
                [5] =>
                    id kd-ent Kind.struct@ if 0 0 ret end
                    id kd-base id!
                # (a tuple's own, or another one's by a new name)
                [6] => id kd-base dup id == if drop 0 0 ret end id!
                [_] => 0 0 ret
            end
        again
    end
end

#fv-compile [*, a | n] -> [*]
# A definition's text compiled, as at the literal's place.
word fv-compile
    fv-now @
    let a n r:FormatCall in
        r.lit@ addr-place
        let f at in
            gen-at r.lit@ GenAt.at! gen-at f GenAt.file!
            gen-at f if f at file-line-of else 0 end GenAt.line!
        end
        gen-at a GenAt.start! gen-at a n + GenAt.end!
        opt-repl @ if at-end 0 ! a n "<format>" compile-text else a n compile-late end
    end
end

#fv-place [*, rec:FormatCall | k] -> [*, from | at]
# An argument's placeholder in the literal: past its %, and its letter.
word fv-place
    swap
    let k r:FormatCall in
        r.lit@ 1 + r.lit_len@ 2 - 0
        let a n i in
            while i n < do
                a i + c@ '%' == if
                    a n i 1 + fv-next
                    let stars at next in
                        k stars - k!
                        at n < if a at + c@ fv-takes else 0 end if
                            k 0 <= if a i + 1 + a at + ret end
                            k 1 - k!
                        end
                        next i!
                    end
                else
                    i 1 + i!
                end
            end
            a dup
        end
    end
end

#fv-fail [*, k, msg | n] -> [*]
# An error at a %v of the literal.
word fv-fail
    fv-now @
    let k ma mn r:FormatCall in
        r k fv-place swap 1 -
        let at from in
            from addr-place
            let f p in
                f if
                    dg-col p col-of ! dg-len at from - 1 + ! f p file-line-of
                else
                    r.own@ lw-rec
                    let d:Def in d.file@ f! dg-col d lw-col ! dg-len 4 ! d.line@ end
                end
                let line in
                    dg-line line !
                    ma mn 0 0 f line dg-error 2drop
                end
                dg-col 0 ! dg-len 0 !
            end
        end
    end
end

#fv-unknown [* | entry] -> [* | ref:Ref]
# A word the definition names and there is none of (0: none): that is the
# error.
word fv-unknown
    let e in
        nrefs @ for i in
            i refs entry
            let q:Ref in
                q.by@ e == if q.name@ q.name_len@ find-name 0 == q.name@ q.name_len@ "_fmt_call_" starts? not and if q ret end end
            end
        end
        0
    end
end

#fv-tell [*, k | id] -> [*]
# Why the argument's kind (or its lack) prints nothing.
word fv-tell
    ct-tb-n @
    let k id s in
        id 0 == if
            "[format-kind-unknown] the kind of %v's value is not known here; say it with 'as KIND'" tb-append
        elif id 0 < if
            # (once a definition)
            fv-now @ FormatCall.own@ let e in e fv-blind @ == if ret end fv-blind e ! fv-lost e fv-unknown ! fv-lost @ if ret end end
            "[format-kind-unknown] the kind of %v's value is not known: the stack of '" tb-append
            fv-now @ FormatCall.own@ dup Entry.name@ swap Entry.name_len@ fx-source-name tb-append
            "' could not be followed to it; put the call in a word of its own, its inputs' kinds in its comment" tb-append
        else
            id kd-name fx-source-name
            let a n in
                "[format-show-missing] %v's value is a '" tb-append a n tb-append "', which has no " tb-append a n tb-append
                ".show (derive show for " tb-append a n tb-append ", or write it)" tb-append
            end
        end
        k s tb-take str-text fv-fail
    end
end

#fv-make [* | rec:FormatCall] -> [*]
# The call's word: the addresses of the values' words put after them, and
# the format printf reads.
word fv-make
    0 0
    let r:FormatCall words bad in
        fv-now r ! fv-lost 0 !
        r.own@ fv-dead? if 1 bad!
        else
            r.count@ for k in
                r.args@ k + c@ 'v' == if
                    r k fv-seen
                    let id in
                        id 0 > if id fv-how else 0 0 end
                        let letter w in
                            letter 0 == if k id fv-tell 1 bad! end
                            # (a float with a precision: its digits)
                            w id 0 > and if id kc-root K-FLOAT == else 0 end if
                                r k fv-place over - "." has-text? if 'f' letter! 0 w! end
                            end
                            r.args@ k + letter c!
                            r.kinds@ k 8 * + w !
                            w if 1 words! end
                        end
                    end
                end
            end
        end
        ct-tb-n @
        let s in
            "word " tb-append r fv-name tb-append
            bad not if
                " 2drop " tb-append
                words if r fv-shuffle end
                ct-tb-n @
                let q in
                    r.lit@ r.lit_len@ tb-append
                    r.count@ for k in
                        r.args@ k + c@ dup '*' == if drop else
                            r k fv-place nip r.lit@ - q + ct-tb swap + swap c!
                        end
                    end
                end
                words if " end" tb-append end
            elif fv-lost @ if
                # (its error is the program's)
                " " tb-append fv-lost @ Ref.name@ fv-lost @ Ref.name_len@ tb-append
            end
            " end\n" tb-append
            s tb-take str-text fv-compile
        end
    end
end

#fv-shuffle [* | rec:FormatCall] -> [*]
# The text that puts the words' addresses after their values.
word fv-shuffle
    let r:FormatCall in
        "let" tb-append
        r.cells@ for i in " x" tb-append i tb-dec end
        " in" tb-append
        0
        let c in
            r.count@ for k in
                r.args@ k + c@ dup '*' == if drop 1 else fv-takes end
                for " x" tb-append c tb-dec c 1 + c! end
                r.args@ k + c@ 'v' == if " &" tb-append r.kinds@ k 8 * + @ str-text tb-append end
            end
        end
        " " tb-append
    end
end

#fv-define [*] -> [*]
# The words of the calls read since the last time.
word fv-define
    0
    fv-n @ fv-done @ - for i in fv-done @ i + fv-rec FormatCall.shown@ if 1 + end end
    0 == if fv-done fv-n @ ! ret end
    fv-follow
    fv-blind 0 !
    fv-done @ fv-n @
    let from to in
        fv-done to !
        to from - for i in
            from i + fv-rec
            let r:FormatCall in r.shown@ if r fv-make end end
        end
    end
    opt-repl @ not if compile-tail end
end
