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
import lang/short_circuit.sl
struct FormatCall
    field at ptr            # its token
    field lit ptr           # the literal's
    field lit_len int
    field pos int           # its op's place in the log (the offset; -1: none)
    field own Entry*        # the definition it is in
    field cells int         # the cells the placeholders take (a string's %v
                            # two, once it is known to be one)
    field shown int         # how many %v
    field args ptr          # the arguments' letters (`*` too), a byte each,
    field count int         # and their count
    field kinds ptr         # with a %v: each argument's kind (-1: not seen)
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

[* | int] -> [* | FormatCall]
inline word fv-rec FormatCall.size * fv-tab @ + as FormatCall end

# ---- The format

# Past the flags and digits at i.
[*, a:ptr, n:int | i:int] -> [* | i:any]
word fv-after
    let a n i in
        while i n < and-if a i + u8@ match [48..57 | '-' | '+' | ' ' | '#'] => 1 [_] => 0 end end do 1 i+! end
        i
    end
end

# The placeholder after the % before i: how many `*`, where its letter is
# (the end: none), and what follows it.
[*, a:ptr, n:int | i:int] -> [*, stars:any, at:any | next:int]
word fv-next
    0 let a n i stars in
        a n i fv-after i!
        i n < and-if a i + u8@ '*' == end if 1 i+! 1 stars+! end
        i n < and-if a i + u8@ '.' == end if
            1 i+!
            i n < and-if a i + u8@ '*' == end if 1 i+! 1 stars+! else a n i fv-after i! end
        end
        while i n < and-if a i + u8@ match ['h' | 'l' | 'L' | 'q' | 'j' | 'z' | 't'] => 1 [_] => 0 end end do 1 i+! end
        stars i i 1 + n min
    end
end

# The cells a letter takes.
[* | letter:int] -> [* | cells:int]
word fv-takes
    match
        ['s'] => 2
        ['d' | 'i' | 'u' | 'x' | 'X' | 'o' | 'b' | 'p' | 'c' | 'f' | 'e' | 'g' | 'F' | 'E' | 'G' | 'v'] => 1
        [_] => 0
    end
end

# The arguments of a literal's text: their cells, how many are a %v's, and
# their count; their letters at to, when it is not 0.
[*, a:ptr, n:int | to:ptr] -> [*, cells:any, shown:any | count:int]
word fv-scan
    0 0 0 0
    let a n to i cells shown count in
        while i n < do
            a i + u8@ '%' == if
                a n i 1 + fv-next
                let stars at next in
                    stars for
                        to if to count + '*' u8! end
                        1 count+! 1 cells+!
                    end
                    at n < if a at + u8@ else 0 end
                    let letter in
                        letter fv-takes dup if
                            to if to count + letter u8! end
                            1 count+!
                            letter 'v' == if 1 shown+! end
                        end
                        cells+!
                    end
                    next i!
                end
            else
                1 i+!
            end
        end
        cells shown count
    end
end

# ---- A call read

# The token before was a string literal.
[*] -> [* | bool]
word fv-literal? fv-litc @ 1 + tok-count @ == fv-lit @ 0 != and end

# The record of the call the token is (0: none), the last made first.
[*] -> [* | rec:FormatCall]
word fv-find
    fv-n @ let i in
        while i do
            -1 i+!
            i fv-rec FormatCall.at@ tok @ == if i fv-rec ret end
        end
        0
    end
end

# Its word's name (in ct-tb's text, kept).
[* | rec:FormatCall] -> [*, addr:ptr | n:int]
word fv-name
    ct-tb-n @
    let r s in
        "_fmt_call_" tb-append r fv-tab @ - FormatCall.size / tb-dec
        s tb-take str-text
    end
end

# A call of a word that takes a format, being compiled.
[* | entry:Entry] -> [*]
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
                count if
                    count halloc r.args!
                    r.lit@ 1 + r.lit_len@ 2 - r.args@ fv-scan 2drop drop
                end
                shown if
                    count 8 * halloc r.kinds!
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
            "    call " put tok @ tok-len @ put-name nl
        end
        tok-len swap ! tok swap !
    end
end

# One in code the compile-time machine reads: in the REPL the program's.
[* | entry:Entry] -> [* | entry:Entry]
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

global fv-hint          # the record fv-op found last

# Record i is of the call at the log's byte pos, in the entry's definition.
[*, i:int, entry:Entry | pos:int] -> [* | bool]
word fv-is?
    let i e pos in
        i fv-n @ < and-if i fv-rec let r:FormatCall in r.own@ e == r.pos@ pos == and end end
    end
end

# The record of the op, a call with a literal format (else 0).
[*, op:LogOp | entry:Entry] -> [* | rec:FormatCall]
word fv-op
    let o:LogOp e in
        o.a@ o.n@ fx-entry dup if Entry.flags@ 0x1000000000000 band end 0 == if 0 ret end
        o lg-buf - let pos in
            # (the definitions are gone through in turn: it is the one last asked
            # for, or the next)
            2 for i in fv-hint @ i + e pos fv-is? if fv-hint @ i + dup fv-hint! fv-rec ret end end
            fv-n @ for i in
                fv-n @ 1 - i - dup e pos fv-is? if dup fv-hint! fv-rec ret end drop
            end
        end
        0
    end
end

# The cells the call takes and leaves: those its word's comment has besides
# the `...`, and the format's arguments.
[*, rec:FormatCall, addr:ptr | n:int] -> [*, in:int | out:int]
word fv-effect
    fx-entry fx-read
    let r:FormatCall in
        r.cells@ 0
        let takes st in
            fx-inn @ 1 + for i in
                i fx-inn @ == or-if fx-ina @ i + u8@ dup ',' == swap '|' == or end if
                    fx-ina @ st + i st - fx-trim
                    let a n in
                        n 0 == a n "*" s= or a n "..." has-text? or not if a n kd-item-cells takes+! end
                    end
                    i 1 + st!
                end
            end
            takes fx-out @ 0 max
        end
    end
end

# Tells of arguments whose kinds are none their placeholders print, the depth
# being d.  (Two in the wrong order are one of these most of the time, and the
# program would read a number as an address.)
[*, op:LogOp, rec:FormatCall | d:int] -> [*]
word fv-fits
    let o r:FormatCall d in
        -2 d+!
        r.count@ let k in
            while k do
                -1 k+!
                r.args@ k + u8@ let c in
                    d c 's' == if 2 else 1 end - d!
                    d kw@ let v in
                        c match
                            ['s'] => v K-PTR kc-fits? and-if d 1 + kw@ K-INT kc-fits? end
                            ['f' | 'e' | 'g' | 'F' | 'E' | 'G'] => v K-FLOAT kc-fits?
                            # (an address may be printed as a number of any base)
                            ['x' | 'X' | 'o' | 'b' | 'p'] => v kc-part-id K-FLOAT !=
                            ['v'] => 1
                            # (a Pid is a number too)
                            [_] => v K-INT kc-fits? or-if v kc-part-id kc-root dup K-FLOAT != swap kd-form is? [2 | 5 | 6] not and end
                        end not if
                            o 40 c 's' == if v K-PTR kc-fits? if d 1 + kw@ else v end else v end c k 1 + kw-warn
                        end
                    end
                end
            end
        end
    end
end

# The kinds after such a call: what is below its cells stays, what it
# leaves has its comment's.
[*, rec:FormatCall, addr:ptr, n:int, d:int, nd:int | op:LogOp] -> [*]
word fv-called
    let r a n d nd o in
        o r d fv-fits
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

# The kinds of a call's values, the depth being d.
[*, i:int | d:int] -> [*]
word fv-see
    swap fv-rec
    let d r:FormatCall in
        -2 d+!
        r.count@
        let k in
            while k do
                -1 k+!
                r.args@ k + u8@
                let c in
                    c 's' == if
                        -2 d+!
                    elif c 'v' != if
                        -1 d+!
                    else
                        d 1 - kw@
                        let v in
                            v kc-id
                            let id in
                                id and-if id kd-form 6 == end if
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

# The kind of an argument, a %v's (-1: not seen, 0: not known).
[*, rec:FormatCall | k:int] -> [* | id:any]
inline word fv-seen 8 * swap FormatCall.kinds@ + @ end

# The cells its arguments take, by the kinds seen.
[* | rec:FormatCall] -> [* | cells:any]
word fv-cells
    let r:FormatCall in
        0
        r.count@ for k in
            r.args@ k + u8@
            let c in
                c '*' == if 1
                elif c 'v' == if r k fv-seen dup 0 > if kd-cells else drop 1 end
                else c fv-takes end
            end
            +
        end
    end
end

# Not code of the program: compile-time code, or a definition another one
# replaced.
[* | entry:Entry] -> [* | bool]
word fv-dead? dup ct-def? if drop 1 ret end dup Entry.name@ over Entry.name_len@ find-name != end

# The definitions with a %v whose word is not made followed for the
# values' kinds, again while an argument has other cells than was thought.
[*] -> [*]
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
                r.shown@ and-if r.own@ fv-dead? not end if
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

# The definition has a %v whose word is not made (or what it leaves is asked
# for: l2s_show.sl).
[* | entry:Entry] -> [* | bool]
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

# The name a b (a string), when a word has it, else 0.
[*, a:ptr, n:int, b:ptr | m:int] -> [* | text:StrRec]
word fv-word
    ct-tb-n @
    let a n b m s in
        a n tb-append b m tb-append
        s tb-take dup str-text find-name 0 == if drop 0 end
    end
end

# fmt.sl's word of the name, which an `import ... as` may have put a prefix
# on.
[*, a:ptr | n:int] -> [* | text:StrRec]
word fv-helper
    let a n in
        a n find-name if a n ct-str ret end
        nwords @ for i in
            dict i Entry.[]
            let e:Entry in
                e.name_len@ n > and-if e.name@ e.name_len@ + n - n a n s= and-if e.name@ e.name_len@ n - 1 - + u8@ '.' == end end if
                    e.name@ e.name_len@ ct-str ret
                end
            end
        end
        a n ct-str
    end
end

# How a value of the kind is printed: the letter, and for a `v` the word's
# name (0 0: nothing prints it).
[* | id:int] -> [*, letter:int | word:StrRec|0]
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

# A definition's text compiled, as at the literal's place.
[*, a:ptr | n:int] -> [*]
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

# An argument's placeholder in the literal: past its %, and its letter.
[*, rec:FormatCall | k:int] -> [*, from:ptr | at:any]
word fv-place
    swap
    let k r:FormatCall in
        r.lit@ 1 + r.lit_len@ 2 - 0
        let a n i in
            while i n < do
                a i + u8@ '%' == if
                    a n i 1 + fv-next
                    let stars at next in
                        k stars - k!
                        at n < and-if a at + u8@ fv-takes end if
                            k 0 <= if a i + 1 + a at + ret end
                            -1 k+!
                        end
                        next i!
                    end
                else
                    1 i+!
                end
            end
            a dup
        end
    end
end

# An error at a %v of the literal.
[*, k:int, msg:ptr | n:int] -> [*]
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

# A word the definition names and there is none of (0: none): that is the
# error.
[* | entry:Entry] -> [* | ref:Ref]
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

# Why the argument's kind (or its lack) prints nothing.
[*, k:int | id:int] -> [*]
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
            "' could not be followed to it; put the call in a word of its own, its inputs' types in its effect" tb-append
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

# The call's word: the addresses of the values' words put after them, and
# the format printf reads.
[* | rec:FormatCall] -> [*]
word fv-make
    0 0
    let r:FormatCall words bad in
        fv-now r ! fv-lost 0 !
        r.own@ fv-dead? if 1 bad!
        else
            r.count@ for k in
                r.args@ k + u8@ 'v' == if
                    r k fv-seen
                    let id in
                        id 0 > if id fv-how else 0 0 end
                        let letter w in
                            letter 0 == if k id fv-tell 1 bad! end
                            # (a float with a precision: its digits)
                            w id 0 > and and-if id kc-root K-FLOAT == end if
                                r k fv-place over - "." has-text? if 'f' letter! 0 w! end
                            end
                            r.args@ k + letter u8!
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
                        r.args@ k + u8@ dup '*' == if drop else
                            r k fv-place nip r.lit@ - q + ct-tb swap + swap u8!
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

# The text that puts the words' addresses after their values.
[* | rec:FormatCall] -> [*]
word fv-shuffle
    let r:FormatCall in
        "let" tb-append
        r.cells@ for i in " x" tb-append i tb-dec end
        " in" tb-append
        0
        let c in
            r.count@ for k in
                r.args@ k + u8@ dup '*' == if drop 1 else fv-takes end
                for " x" tb-append c tb-dec 1 c+! end
                r.args@ k + u8@ 'v' == if " &" tb-append r.kinds@ k 8 * + @ str-text tb-append end
            end
        end
        " " tb-append
    end
end

# The words of the calls read since the last time.
[*] -> [*]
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
