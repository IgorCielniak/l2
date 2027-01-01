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
# written.  It is made when the text is read (fv-define, l2s_fmt_kinds.sl), as
# the kinds are known then; it puts the words' addresses in and gives the format printf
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
