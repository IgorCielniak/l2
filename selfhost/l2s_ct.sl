# Of l2s.sl: the values compile-time code works on.

# ---- Compile-time code ------------------------------------------------------
#
# The words marked immediate or compile-only and the macros whose bodies
# are code run in the compiler, in its compile-time VM.  A body is compiled to
# operations the first time it runs (two cells each: the operation and its
# argument, see ct-run), and they are run here.  A value is two cells too, its
# kind and its payload:
#
#   0 an integer
#   1 a string: the address of its record (length, bytes, a NUL)
#   2 a list: length, capacity, the address of its values
#   3 a token: its lexeme's record, its line, its file
#   4 Syntax: the record of its text (emit reads it as the text of a macro
#     expansion is read)
#   5 a source cursor: its text's record, position (in code points), the
#     byte there, its path's record
#   6 the address of a local's value
#   7 nil
#
# A word's place in the source, for code run at compile time, is its
# entry's ct (CtBody).

var ct-free                     # compile-time memory's next byte
var ct-sp                       # the data stack (its next value),
var ct-floor                    # the bottom the code running sees,
var ct-rp                       # the return stack and the locals'
var ct-lp                       # frames
var cg-base                     # the body being compiled: its
var cg-n                        # operations and their number,
var cg-nloc                     # its locals' names and the first of
var cg-locfloor                 # them it sees, the cells of its
var cg-slots                    # frame and the ones taken, a
var cg-slot                     # macro's parameters (0: none),
var cg-params
var cg-nsegs                    # a quotation's parts
var ct-args                     # the running macro's arguments
var ct-eb-n                     # the text emitted, not read yet,
var ct-tb-n                     # text being made, and the lines
var ct-data-n                   # for the output's data and bss
var ct-bss-n
var ct-gensym                   # gensym's count
var ct-eb-base                  # where the running word's emitted
                                # text starts

table ct-heap 0x80000000        # values (256 MiB)
table ct-stack 0x4000000
table ct-rstack 0x4000000
table ct-lstack 0x4000000
table cg-tmp 0x4000000          # bodies being compiled
table cg-locs 0x4000000         # locals: name, length, cell
table cg-segs 0x4000000         # quotations' parts: kind, value
table ct-eb 0x8000000
table ct-tb 0x8000000
table ct-data 0x8000000
table ct-bss 0x8000000

[*] -> [*]
word ct-init
    ct-free ct-heap !
    ct-sp ct-stack ! ct-floor ct-stack !
    ct-rp ct-rstack ! ct-lp ct-lstack !
    # (held: the VM runs; see ct-native-stub)
    ctx-lock-cell 1 ! ctx-entry-fn &ctx-enter !
    cg-base cg-tmp !
end

# (not inlined: a call on one way of its `if` makes the SSA form build
# each word inlining it again for each copy, l2s 25% slower to compile)
# n bytes of compile-time memory (kept).
[* | n:int] -> [* | addr:ptr]
word ct-alloc
    ct-free @ swap
    7 + -8 band ct-free @ + ct-free swap !
    ct-mend @ if ct-free @ ct-mend @ > if ct-memory-hit end end
end noinline

# (not inlined: a call on one way of its `if` makes the SSA form build
# each word inlining it again for each copy, l2s 25% slower to compile)
[*, addr:ptr, n:int | byte:int] -> [*]
word fill-bytes
    # (rep stosb, through the stdlib's memset_bytes; no count, no bytes)
    over 0 > if memset_bytes else drop 2drop end
end noinline

# The compile-time memory from addr on free again, zeros as before (records
# made in it later leave out what is 0).
[* | addr:ptr] -> [*]
word ct-give-back
    dup dup ct-free @ swap - 0 fill-bytes
    ct-free swap !
end

# n bytes copied from src to dst (rep movsb, through the stdlib's memmove).
[*, src:ptr, dst:ptr | n:int] -> [*]
word copy-bytes >r swap r> memmove end

# A string's record.
[*, addr:ptr | n:int] -> [* | rec:StrRec]
word ct-str
    let a n in
        n 9 + ct-alloc
        dup n !
        a over StrRec.size + n copy-bytes
        dup StrRec.size + n + 0 u8!
    end
end

[* | rec:StrRec] -> [*, addr:ptr | n:int]
word str-text dup StrRec.size + swap StrRec.len@ end

[* | value:Value] -> [*, kind:int | payload:any]
inline word val@ dup Value.kind@ swap Value.payload@ end

[*, value:Value, kind:int | payload:any] -> [*]
word val-put
    let a:Value k v in
        k a.kind!
        v a.payload!
    end
end

# ---- Compile-time values

# (not inlined: a call on one way of its `if` makes the SSA form build
# each word inlining it again for each copy, l2s 25% slower to compile)
[*, kind:int | payload:any] -> [*]
word cpush
    ct-sp @ ct-rstack >= if
        "compile-time stack overflow" fail-tok
    end
    ct-sp @ rot rot val-put
    ct-sp ct-sp @ Value.size + !
end noinline

[*] -> [*, kind:int | payload:any]
word cpop
    ct-sp @ 16 -
    dup ct-floor @ < if
        # (in a word native code called: the native stack goes on below)
        1 ct-reach if drop ct-sp @ 16 - else underflow end
    end
    ct-sp over !
    val@
end

[* | any] -> [*]
word cpush-int 0 swap cpush end

# The value popped is not of the kind k (an integer popped, else "WORD expects
# ..., got KIND").
[*, kind:int, payload:any | k:int] -> [*]
word ct-kind-error
    ct-tb-n @
    let gk gv k s in
        k 0 == if
            # (the message has the value's type and repr, by Python's names)
            "[ct-argument-type] expected integer on compile-time stack, got " tb-append gk py-type tb-append
            ": " tb-append gk gv py-repr
        elif k 5 == if
            "[source-cursor-invalid-argument] " tb-append tb-top-frame ": expected a source cursor, got " tb-append
            gk kind-text tb-append
        else
            k 11 == if "[definition-argument-type] " else "[ct-argument-type] " end tb-append
            tb-top-frame " expects " tb-append
            k match
                [1] => "a string" [2] => "a list" [3] => "a token" [4] => "Syntax" [5] => "a source cursor"
                [8] => "a map" [9] => "a RewriteHandle" [10] => "a TokenHookHandle"
                [11] => "a DefinitionHandle"
                [_] => "another kind of value"
            end
            tb-append ", got " tb-append gk kind-text tb-append
        end
        s tb-take str-text fail
    end
end

# The top value, of kind k.
[* | k:int] -> [* | payload:any]
word cpop-kind
    let k in
        cpop
        let gk gv in
            gk k != if
                gk gv k ct-kind-error
            end
            gv
        end
    end
end

[*] -> [* | any]
word cpop-int 0 cpop-kind end

# An integer popped; another value an error: the text, then ", got "
# and the value's kind (repr: the value as Python's repr shows it).
[*, text-addr:ptr, text-n:int | repr:int] -> [* | value:any]
word cpop-int-as
    let ta tn rp in
        cpop
        let k v in
            k 0 != if
                k v ta tn rp type-fail
            end
            v
        end
    end
end

# The error of a value of the wrong kind: the text, then ", got " and the
# value's kind (repr: the value as Python's repr shows it).
[*, kind:int, payload:any, text-addr:ptr, text-n:int | repr:int] -> [*]
word type-fail
    ct-tb-n @
    let k v ta tn rp s in
        ta tn tb-append ", got " tb-append
        rp if k v py-repr else k kind-text tb-append end
        s tb-take str-text fail-tok
    end
end

# A string popped; another value an error: the text, then ", got " and
# its kind.
[*, text-addr:ptr | text-n:int] -> [* | str:any]
word cpop-str-as
    let ta tn in
        cpop
        let k v in
            k 1 != if
                k v ta tn 0 type-fail
            end
            v
        end
    end
end

# The top value as a condition (nil false, other values true).
[*] -> [* | bool]
word cpop-flag
    cpop swap
    let v k in
        k 0 == if
            v 0 != ret
        end
        k 7 !=
    end
end

# The top value as a branch's condition: an integer (another value an error,
# at the branch's place: loc, 0 none).
[* | loc:int] -> [* | bool]
word cpop-cond
    cpop swap
    let loc v k in
        k 0 != if
            loc if ct-op-loc loc ! end
            "[ct-control-flow-invalid] branch expects integer or boolean condition" fail
        end
        v 0 !=
    end
end

# The value i places below the top (0: the top).
[* | i:int] -> [* | addr:ptr]
word cslot
    dup 1 + Value.size * ct-sp @ swap -
    dup ct-floor @ < if
        # (in a word native code called: the native stack goes on below)
        over 1 + ct-reach if drop 1 + Value.size * ct-sp @ swap - ret end
        underflow
    end
    nip
end

# Compile-time code popped more than the stack holds (the message: a stack
# built-in's or an :asm word's need, else the compile-time stack's underflow).
[*] -> [*]
word underflow
    ct-tb-n @
    let s in
        "stack underflow in '" tb-append tb-top-frame "': " tb-append
        cs-n @ 0 > and-if cs-n @ 1 - 8 * ct-cstack + @ 0x4000000000000000 band end if
            cs-n @ 1 - 8 * ct-cstack + @ 0x3fffffffffffffff band ct-locs swap CtPlace.[] dup CtPlace.tok@ swap CtPlace.tok_len@
            let a n in
                a n stack-need
                # (a word the stdlib gives as :asm: the cells its body reads,
                # checked before it runs)
                dup 0 < if
                    drop a n find-name
                    dup if dup Entry.asmtext@ if asm-need else drop 0 end end
                    dup bi-depth @ <= if drop -1 end
                end
                dup 0 >= if
                    "needs " tb-append tb-dec " value(s), has " tb-append bi-depth @ tb-dec
                    s tb-take str-text fail
                end
                drop
            end
        end
        ct-tb-n s !
        "[ct-stack-underflow] compile-time stack underflow" fail
    end
end

# The values a stack built-in takes (-1: not one).
[*, addr:ptr | n:int] -> [* | in:int]
word stack-need
    let a n in
        a n "dup" s= a n "drop" s= or a n "not" s= or a n "neg" s= or
        a n "@" s= or a n "@8" s= or a n "@16" s= or a n "@32" s= or if
            1 ret
        end
        a n "rot" s= a n "-rot" s= or if
            3 ret
        end
        a n "swap" s= a n "over" s= or a n "nip" s= or a n "tuck" s= or
        a n "2dup" s= or a n "2drop" s= or
        a n "+" s= or a n "-" s= or a n "*" s= or a n "/" s= or a n "mod" s= or
        a n "=" s= or a n "!=" s= or a n "<" s= or a n ">" s= or a n "<=" s= or
        a n ">=" s= or a n "and" s= or a n "or" s= or a n "xor" s= or a n "shl" s= or
        a n "shr" s= or a n "!" s= or a n "!8" s= or a n "!16" s= or a n "!32" s= or if
            2 ret
        end
        -1
    end
end

# The value as Python's repr shows it (for messages).
[*, kind:int | payload:any] -> [*]
word py-repr
    let k v in
        k 7 == if "None" tb-append ret end
        k 0 == if v tb-dec ret end
        k 1 == if
            v str-text tb-py-str ret
        end
        k 2 == if
            "[" tb-append
            0
            let i in
                while i v @ < do
                    i 0 > if ", " tb-append end
                    v CtList.items@ i Value.[] val@ py-repr
                    1 i+!
                end
            end
            "]" tb-append ret
        end
        k 3 == if
            "Token(" tb-append v TokenValue.text@ str-text tb-py-str '@' tb-byte v TokenValue.line@ tb-dec
            ':' tb-byte v TokenValue.col@ 1 - tb-dec ')' tb-byte ret
        end
        k 4 == if
            '`' tb-byte
            v syntax-tokens 0
            let l i in
                while i l @ < do
                    i 0 > if 32 tb-byte end
                    l i list-at val@ lexeme-of tb-append
                    1 i+!
                end
            end
            '`' tb-byte ret
        end
        k 9 == if "<RewriteHandle " tb-append v tb-dec '>' tb-byte ret end
        k 10 == if "<TokenHookHandle " tb-append v tb-dec '>' tb-byte ret end
        k 11 == if "<DefinitionHandle " tb-append v def-handle-id tb-dec '>' tb-byte ret end
        k 8 == if
            "{" tb-append
            0
            let i in
                while i v @ @ < do
                    i 0 > if ", " tb-append end
                    v @ i list-at val@ py-repr ": " tb-append
                    v CtMap.vals@ i list-at val@ py-repr
                    1 i+!
                end
            end
            "}" tb-append ret
        end
        k kind-text tb-append
    end
end

# The kind's Python type name (type(value).__name__), which messages use.
[* | kind:int] -> [*, addr:ptr | n:int]
word py-type
    match
        [0] => "int" [1] => "str" [2] => "list" [3] => "Token" [4] => "Syntax" [7] => "NoneType"
        [8] => "dict" [9] => "RewriteHandle" [10] => "TokenHookHandle" [11] => "DefinitionHandle"
        [_] => "object"
    end
end

# The name of the innermost word or built-in running at compile time.
[*] -> [*]
word tb-top-frame
    cs-n @ 0 == if
        "?" tb-append ret
    end
    cs-n @ 1 - 8 * ct-cstack + @
    dup 0x4000000000000000 band if
        0x3fffffffffffffff band dup if
            ct-locs swap CtPlace.[] dup CtPlace.tok@ swap CtPlace.tok_len@ tb-append
        else
            drop "?" tb-append
        end
    else
        dup Entry.name@ swap Entry.name_len@ tb-append
    end
end

[*, kind:int | payload:any] -> [*]
word rpush
    ct-rp @ rot rot val-put
    ct-rp @ for-count 0 !
    ct-rp ct-rp @ Value.size + !
end

# Beside the return stack's cell at addr: the count a compile-time for began
# with (plus 1; 0: another cell).  1 MiB above the stack, a cell for each two
# of its: every context has its own.
[* | addr:ptr] -> [* | addr:ptr]
word for-count
    ct-rstack - 2 /
    dup 0x50000 >= if
        "the compile-time return stack is too deep" fail-tok
    end
    ct-rstack + 0x100000 +
end

# (fails) the return stack is empty: the word would take a cell from
# under it (the error names the return stack pointer past its top).
[*, word-addr:ptr | word-n:int] -> [*]
word rstack-need
    ct-rp @ ct-rstack <= if
        ct-tb-n @
        let wa wn s in
            "[ct-asm-failed] compile-time asm '" tb-append wa wn tb-append
            "' corrupted return stack pointer" tb-append
            s tb-take str-text fail-tok
        end
    else
        drop drop
    end
end

[*] -> [*, int | any]
word rpop
    ct-rp ct-rp @ 16 - !
    ct-rp @ val@
end

# ---- Text being made (ct-tb, as a stack: a part starts where the text is)

[* | int] -> [*]
word tb-byte
    ct-tb ct-tb-n @ + swap u8!
    ct-tb-n ct-tb-n @ 1 + !
end

[*, addr:ptr | n:int] -> [*]
word tb-append
    let a n in
        a ct-tb ct-tb-n @ + n copy-bytes
        ct-tb-n ct-tb-n @ n + !
    end
end

# The number in decimal, as unsigned below 2^63.
[* | n:int] -> [*]
word tb-udec
    dup 9 > if
        dup 10 / tb-udec
    end
    10 % '0' + tb-byte
end

# The number in decimal, appended.
[* | n:any] -> [*]
word tb-dec
    # (the most negative number has no positive one)
    dup 1 63 shl == if
        drop "-9223372036854775808" tb-append ret
    end
    dup 0 < if
        '-' tb-byte 0 swap -
    end
    tb-udec
end

# The text from start on, as a string record (the text is
# taken back).
[* | start:int] -> [* | rec:StrRec]
word tb-take
    let s in
        ct-tb s + ct-tb-n @ s - ct-str
        ct-tb-n s !
    end
end

# The value's text: an integer in decimal, a string as
# it is, a token's lexeme, Syntax's text, a list's values with spaces.
[*, kind:int | payload:any] -> [*]
word ct-render
    let k v in
        k v ro-note
        k 0 == if
            v tb-dec ret
        end
        k is? [1 | 4] if
            v str-text tb-append ret
        end
        k 3 == if
            v TokenValue.text@ str-text
            # (one that was an escape's, or would not be read back)
            2dup half-quoted? if 1 elif v TokenValue.at@ dup if esc-place end
            if tb-esc else tb-append end
            ret
        end
        k 2 == if
            v CtList.count@ for
                v CtList.count@ r@ - v CtList.items@ swap Value.[] val@ ct-render
                r@ 1 > if
                    32 tb-byte
                end
            end
            ret
        end
        k 7 == if
            ret
        end
        ct-tb-n @
        let s in
            "cannot unquote a " tb-append k kind-text tb-append
            "; use a token, syntax, string, integer, or a list of them" tb-append
            s tb-take str-text fail
        end
    end
end

# ---- Origins of the tokens compile-time code emits
#
# A Syntax is text, not tokens.  The origins of a Syntax's tokens are kept
# beside it (so-get: Origins, by their offset in its text), then of the text
# emitted (eo: offsets in ct-eb) and of the text the parser reads (ao:
# addresses): the place of a definition read from it is its keyword's origin.

var so-tab                      # Syntax -> its records (OriginSlot)
var so-ob                       # records being made (a table that grows, as eo-tab, ao-tab and tr-tab)
var so-obn
var eo-tab                      # records of the text emitted
var eo-n
var ao-tab                      # records of the text read (by address)
var ao-n
var ao-lo                       # the addresses the records of the text read
var ao-hi                       # cover, from the lowest to past the highest
var lh-seen                     # sc-heads-begin's labels seen: each label's
var lh-cap                      # number of the scan that saw it last (cells,
var lh-gen                      # how many), the scan's number
var sl-tab                      # the string literals by their bytes' hash: each
var sl-cap                      # slot a literal's number plus 1 (0: empty); the
var sl-used                     # slots, how many are taken
var wp-tab                      # the entries compile-time code's &name pushed
var wp-n                        # (call and jmp run them), how
var wp-cap                      # many, the room
var opt-given                   # the options given, by name (a list; see note-option)
var opt-linkf                   # the first link file given (FILE.o, .a, .so), 0 for none
var opt-olev                    # the last -O given, plus 1 (0: none)
var ct-rtstr                    # a string literal pushes its address and length,
                                # as a program's (the REPL's input)
var ct-tail                     # a jmp ran its word: the word that jumped ends
var fx-rok                      # the effect read has an R: effect (fx-read, fx-rdecl)
var fx-rkn                      # that R: effect is known (not written with ...)
var fx-rin                      # its inputs: the caller's return stack cells it reaches
var fx-rout                     # its outputs
var rs-net                      # the word being emitted's R: effect's net, which its returns' check allows
var rsw-tab                     # the words emitted with a return stack check: entry, buffer, start, end (32 bytes each)
var rsw-n                       # how many
var rsw-cap                     # and room for how many
var fx-rbt                      # the R: effect counted by the top input (fx-rin, fx-rout the rest)
var fx-rq                       # the R: effect is `R: ?`: its callers are not checked past it
var fx-tna                      # the name of the data stack's top input
var fx-tnn                      # (its length)
var ro-on                       # ct-render records origins: where the text
var ro-tb                       # being made starts, and where it goes in ct-eb
var ro-eb

# The tables made.
[*] -> [*]
word o-init
    so-tab @ if ret end
    so-tab 65536 OriginSlot.size * zero-pages !
    "so-ob" grow-table so-ob swap !
    "eo-tab" grow-table eo-tab swap !
    "ao-tab" grow-table ao-tab swap !
end

var so-cap                      # the slots of so-tab (0: 65536)
var so-used                     # and how many are taken

# The hash slot of a Syntax (the table grown when half of it is taken).
[* | rec:ptr] -> [* | slot:OriginSlot]
word so-slot
    so-cap @ 0 == if so-cap 65536 ! end
    so-used @ 2 * so-cap @ >= if so-grow end
    so-used so-used @ 1 + !
    3 shr so-cap @ 1 - band
    let h in
        begin
            so-tab @ h OriginSlot.[]
            let sl:OriginSlot in
                sl.key@ 0 == if sl ret end
            end
            h 1 + so-cap @ 1 - band h!
        again
    end
end

# The table twice as big, its entries put in again.
[*] -> [*]
word so-grow
    so-tab @ so-cap @
    let old oc in
        so-cap oc 2 * !
        so-tab so-cap @ OriginSlot.size * zero-pages !
        0
        let i in
            while i oc < do
                old i OriginSlot.[]
                let e:OriginSlot in
                    e.key@ if
                        e.key@ 3 shr so-cap @ 1 - band
                        let h in
                            begin
                                so-tab @ h OriginSlot.[] OriginSlot.key@ 0 == if break end
                                h 1 + so-cap @ 1 - band h!
                            again
                            so-tab @ h OriginSlot.[] dup e.key@ OriginSlot.key! e.origins@ OriginSlot.origins!
                        end
                    end
                end
                1 i+!
            end
        end
        old oc OriginSlot.size * syscall.munmap drop
    end
end

ifdef L2S_LIBRARY
# The records of what is at mark and after it in compile-time memory, given
# back (no record made before them was passed over for one).
[* | mark:ptr] -> [*]
word so-cut
    let mark in
        so-tab @ 0 == if ret end
        so-cap @ for i in
            so-tab @ i OriginSlot.[]
            let e:OriginSlot in
                e.key@ mark >= if 0 e.key! 0 e.origins! so-used so-used @ 1 - ! end
            end
        end
    end
end
endif

# Kept by so-get (keys: a Syntax, a callback's entry).
[*, key:Entry | value:ptr] -> [*]
word so-put
    let k v in
        k so-slot
        let sl:OriginSlot in
            k sl.key! v sl.origins!
        end
    end
end

# records, or 0: a Syntax's origins (records: count, then the records).
[* | rec:ptr] -> [* | records:Origins]
word so-get
    so-tab @ 0 == if drop 0 ret end
    so-cap @ 0 == if so-cap 65536 ! end
    dup 3 shr so-cap @ 1 - band
    let r h in
        begin
            so-tab @ h OriginSlot.[]
            let sl:OriginSlot in
                sl.key@ 0 == if 0 ret end
                sl.key@ r == if sl.origins@ ret end
            end
            h 1 + so-cap @ 1 - band h!
        again
    end
end

# A record made.
[*, off:int, type:int, val:ptr | len:int] -> [*]
word ob-add
    let off ty v ln in
        so-ob @ so-obn @ Origin.[]
        let q:Origin in
            off q.at! ty q.kind! v q.from! ln q.len!
        end
        so-obn so-obn @ 1 + !
    end
end

# The records made from base on, the Syntax's.
[*, rec:StrRec | base:int] -> [*]
word ob-take
    let r b in
        so-obn @ b > if
            so-obn @ b - Origin.size * Origins.items.offset + ct-alloc
            let a:Origins in
                so-obn @ b - a.count!
                so-ob @ b Origin.[] a.items.addr so-obn @ b - Origin.size * copy-bytes
                r so-slot
                let sl:OriginSlot in
                    r sl.key! a sl.origins!
                end
            end
        end
        so-obn b !
    end
end

# A Syntax's records made again, shift bytes on.
[*, records:Origins | shift:int] -> [*]
word ob-copy
    let a:Origins d in
        a if
            a.count@ for
                a.count@ r@ - a.items[]
                let q:Origin in
                    q.at@ d + q.kind@ q.from@ q.len@ ob-add
                end
            end
        end
    end
end

# A record of the text emitted (records past it, of
# text not read, gone).
[*, off:int, type:int, val:ptr | len:int] -> [*]
word eo-add
    let off ty v ln in
        while eo-n @ 0 > and-if eo-tab @ eo-n @ 1 - Origin.[] Origin.at@ off >= end do
            eo-n eo-n @ 1 - !
        end
        eo-tab @ eo-n @ Origin.[]
        let q:Origin in
            off q.at! ty q.kind! v q.from! ln q.len!
        end
        eo-n eo-n @ 1 + !
    end
end

# ct-eb's bytes s to n are read from text: their records by
# address, and those from s on gone (they are in the order of their
# offsets).
[*, s:int, n:int | text:ptr] -> [*]
word eo-read
    let s n text in
        eo-n @
        let i in
            while i 0 > and-if eo-tab @ i 1 - Origin.[] Origin.at@ s >= end do -1 i+! end
            eo-n @ eo-n i !
            let end_ in
                while i end_ < do
                    eo-tab @ i Origin.[]
                    let q:Origin in
                        q.at@ n < if text q.at@ s - + q.kind@ q.from@ q.len@ ao-add end
                    end
                    1 i+!
                end
            end
        end
    end
end

# The records of the text read are found by a hash of the 64 bytes (the
# number of them from 0) an address is in: each bucket is a chain of nodes,
# the newest first.

global ax-heads     # the buckets: each the number of its newest node (0: none)
global ax-cap       # how many, a power of two
global ax-nodes     # the nodes (a table that grows): a record's number, the next node
global ax-n         # the number of the last node

# A record of the text read, the addresses the records cover widened to
# its.
[*, addr:ptr, type:int, val:ptr | len:int] -> [*]
word ao-add
    let at ty v n in
        ao-tab @ ao-n @ Origin.[]
        let q:Origin in at q.at! ty q.kind! v q.from! n q.len! end
        ao-lo @ 0 == at ao-lo @ < or if ao-lo at ! end
        at n 1 max + ao-hi @ > if ao-hi at n 1 max + ! end
    end
    ao-n @ ao-index
    ao-n ao-n @ 1 + !
    ax-n @ ax-cap @ > if ao-reindex end
end

# A node for each 64 bytes the record is in (a token's: where it starts).
[* | i:int] -> [*]
word ao-index
    ax-heads @ 0 == if
        "ax-nodes" grow-table ax-nodes swap !
        4096 ao-buckets
    end
    ao-tab @ over Origin.[]
    let i q:Origin in
        q.at@ 6 shr
        q.kind@ if q.at@ q.len@ 1 max + 1 - 6 shr else dup end
        let c last in
            while c last <= do
                ax-n ax-n @ 1 + !
                c ax-cap @ 1 - band 8 * ax-heads @ +
                ax-nodes @ ax-n @ OriginNode.[]
                let head node:OriginNode in
                    i node.origin! head @ node.next! head ax-n @ !
                end
                1 c+!
            end
        end
    end
end

ifdef L2S_LIBRARY
# The records from the n-th on gone, the newest first: each node of theirs
# is its bucket's first.
[* | n:int] -> [*]
word ao-cut
    let n in
        while ao-n @ n > do
            ao-n ao-n @ 1 - !
            ao-tab @ ao-n @ Origin.[]
            let q:Origin in
                q.at@ 6 shr
                q.kind@ if q.at@ q.len@ 1 max + 1 - 6 shr else dup end
                let first c in
                    while c first >= do
                        c ax-cap @ 1 - band 8 * ax-heads @ + ax-nodes @ ax-n @ OriginNode.[] OriginNode.next@ !
                        ax-n ax-n @ 1 - !
                        -1 c+!
                    end
                end
            end
        end
    end
end
endif

# n empty buckets, no nodes.
[* | n:int] -> [*]
word ao-buckets
    ax-heads @ if ax-heads @ hfree end
    ax-cap swap !
    ax-cap @ 8 * halloc dup ax-cap @ 8 * 0 fill-bytes ax-heads swap !
    ax-n 0 !
end

# Four times the buckets, each record's nodes made again.
[*] -> [*]
word ao-reindex
    ax-cap @ 4 * ao-buckets
    0
    let i in
        while i ao-n @ < do i ao-index 1 i+! end
    end
end

# record, or 0: the record of the text compile-time code emitted that
# the parser reads at that address (a token's at its start, a source's
# text's in it), the newest.
[* | addr:ptr] -> [* | record:Origin|0]
word ao-find
    ao-tab @ 0 == if drop 0 ret end
    # (an address no record covers: none, without a look at any)
    dup ao-lo @ < over ao-hi @ >= or if drop 0 ret end
    dup 6 shr ax-cap @ 1 - band 8 * ax-heads @ + @
    let at node in
        while node do
            ax-nodes @ node OriginNode.[]
            let nd:OriginNode in
                ao-tab @ nd.origin@ Origin.[]
                let q:Origin in
                    q.kind@ if at q.at@ - q.len@ u< else at q.at@ == end if q ret end
                end
                nd.next@ node!
            end
        end
        0
    end
end

# A record ct-render makes (ro-on 1: of the text
# emitted, 2: of a Syntax being made).
[*, off:int, type:int, val:ptr | len:int] -> [*]
word ro-add
    ro-on @ 1 == if eo-add else ob-add end
end

# ct-render's records of a value's tokens.
[*, kind:int | payload:any] -> [*]
word ro-note
    ro-on @ not if 2drop ret end
    ct-tb-n @ ro-tb @ - ro-eb @ +
    let k v at in
        k 3 == if at 0 v 0 ro-add ret end
        k 4 == if
            v so-get
            let a:Origins in
                a if
                    a.count@ for
                        a.count@ r@ - a.items[]
                        let q:Origin in
                            q.at@ at + q.kind@ q.from@ q.len@ ro-add
                        end
                    end
                end
            end
        end
    end
end

# ro-on, ro-tb and ro-eb kept.
[*] -> [*, on:any, tb:any | eb:any]
word ro-save
    ro-on @ ro-tb @ ro-eb @
end

[*, any, any | any] -> [*]
word ro-restore
    ro-eb swap ! ro-tb swap ! ro-on swap !
end

# The value's text, on the text being made (the
# caller takes it back).
[*, kind:int | payload:any] -> [*, addr:ptr | n:int]
word ct-text
    ct-tb-n @
    let k v s in
        k v ct-render
        ct-tb s + ct-tb-n @ s -
    end
end

# ---- Lists

# An empty list with room for that many values.
[* | room:int] -> [* | list:CtList]
word list-sized
    CtList.size ct-alloc
    let n l:CtList in
        0 l.count! n l.room! n Value.size * ct-alloc l.items!
        l
    end
end

[*] -> [* | list:CtList]
word list-make 8 list-sized end

[*, list:CtList, kind:int | payload:any] -> [*]
word list-push
    let l:CtList k v in
        l.count@ l.room@ == if
            l.room@ 2 * Value.size * ct-alloc
            let nb in
                l.items@ nb l.count@ Value.size * copy-bytes
                nb l.items!
                l.room@ 2 * l.room!
            end
        end
        l.items@ l.count@ Value.[] k v val-put
        1 l.count+!
    end
end

# An index from the end when it is negative.
[*, list:CtList | i:int] -> [* | i:int]
word list-norm
    let l:CtList i in
        i 0 < if
            i l.count@ +
        else
            i
        end
    end
end

# Value i's cells (i from the end when it is negative).
[*, list:CtList | i:int] -> [* | value:Value]
word list-at
    let l:CtList i in
        l i list-norm i!
        i 0 < i l.count@ >= or if
            "compile-time code: a list index out of range" fail-tok
        end
        l.items@ i Value.[]
    end
end

# ---- Tokens and Syntax

# The parser's token as a token value: its lexeme's record,
# line, file and column, where its text is and its length (0: none), and
# its origin (0: from its text).
[*] -> [* | token:TokenValue]
word tok-value
    TokenValue.size ct-alloc
    let t:TokenValue in
        tok @ t.place!
        tok @ tok-len @ ct-str t.text!
        tok-line @ t.line!
        file @ t.file!
        tok-column t.col!
        tok @ t.at!
        tok-len @ t.len!
        # (a token compile-time code emitted: its line, file and column those of
        # the token it was)
        ao-tab @ if tok @ ao-find else 0 end
        let o:Origin in
            o 0 == if t ret end
            o.kind@ 0 == if
                o.from@ as TokenValue
                let v:TokenValue in
                    v if
                        v.line@ t.line! v.file@ t.file! v.col@ t.col!
                        v.at@ t.at! v.len@ t.len! v.origin@ t.origin!
                    end
                end
                t ret
            end
            # (emitted from a source's text: where it is there)
            o.from@ tok @ o.at@ - +
        end
        dup addr-file
        let p f in
            f if
                f p file-line-of t.line! f t.file! p col-of t.col!
                p t.at!
            end
        end
        t
    end
end

# The token's column, in code points from 1.
[*] -> [* | n:int]
word tok-column tok @ col-of end

# Of the byte at addr on its line, as in its file: in a text with names
# given prefixes (a private block's, an alias's), not counting the
# prefixes before it on the line.
[* | addr:ptr] -> [* | column:int]
word col-of
    ains-n @ 0 == if col-raw nip ret end
    dup col-raw
    let a p c in
        # (the line's start, or 4096 bytes before)
        p a 4096 - max ains-index
        let i in
            while i ains-at a u< do
                ains-tab @ i Text.[] dup Text.at@ swap Text.len@
                let s k in
                    k for
                        s r@ 1 - + u8@ 0xc0 band 0x80 != if -1 c+! end
                    end
                end
                1 i+!
            end
        end
        c
    end
end

# Of the byte at addr on its line (from 1, in code points; 4097 at
# most): the bytes back to the line's start that do not continue a UTF-8
# character, counted.
[* | addr:ptr:rsi] -> [*, start:ptr:rsi | column:int:rcx]
:asm col-raw {
    xor ecx, ecx
    mov eax, 0x0a0a0a0a
    movd xmm3, eax
    pshufd xmm3, xmm3, 0
    mov eax, 0xc0c0c0c0
    movd xmm4, eax
    pshufd xmm4, xmm4, 0
    pxor xmm5, xmm5
.back:
    cmp rcx, 4080
    ja .byte
    ; (16 bytes at a time, of one page: before a text's first page none is)
    mov eax, esi
    and eax, 4095
    cmp eax, 16
    jb .byte
    movdqu xmm0, [rsi - 16]
    movdqa xmm1, xmm4
    pcmpgtb xmm1, xmm0
    pmovmskb edx, xmm1
    test edx, edx
    jnz .byte
    movdqa xmm1, xmm0
    pcmpeqb xmm0, xmm3
    pcmpeqb xmm1, xmm5
    por xmm0, xmm1
    pmovmskb eax, xmm0
    test eax, eax
    jnz .line
    sub rsi, 16
    add rcx, 16
    jmp .back
.line:
    bsr eax, eax
    mov edx, 15
    sub edx, eax
    add rcx, rdx
    sub rsi, rdx
    jmp .done
.byte:
    cmp rcx, 4096
    jae .done
    movzx eax, byte [rsi - 1]
    test al, al
    jz .done
    cmp al, 10
    je .done
    dec rsi
    and al, 0xc0
    cmp al, 0x80
    je .back
    inc rcx
    jmp .back
.done:
    inc rcx
} ;

# A backtick token, where the parser's token is.
[*] -> [* | payload:TokenValue]
word bt-value
    tok-value
    dup "`" ct-str TokenValue.text!
    dup 1 TokenValue.len!
end

# addr', or 0: where the byte of a Syntax's text at addr came
# from (its records: the source's text, or a token's).
[*, rec:ptr | addr:ptr] -> [* | addr:ptr]
word syn-map
    over StrRec.size + -
    swap so-get
    let o a:Origins in
        a 0 == if 0 ret end
        a.count@ for
            a.count@ r@ - a.items[]
            let q:Origin in
                q.kind@ 1 == if
                    o q.at@ >= o q.at@ q.len@ + < and if
                        q.from@ o q.at@ - + ret
                    end
                end
                q.kind@ 0 == q.at@ o == and if
                    q.from@ TokenValue.at@ ret
                end
            end
        end
        0
    end
end

# The token read from a Syntax's text at the place its
# bytes came from.
[*, payload:TokenValue | rec:ptr] -> [*]
word syn-place
    over TokenValue.at@ over over syn-map
    let v:TokenValue r ta a in
        a 0 == if ret end
        # (its length there: an escape's character is at its escape)
        r ta v.len@ + 1 - syn-map
        dup if dup u8@ '\\' == if 1 + end end
        dup a >= if a - 1 + v.len! else drop end
        a addr-place
        let f p in
            f 0 == if ret end
            f v.file! p v.at!
            f p file-line-of v.line!
            p col-of v.col!
        end
    end
end

# A Syntax of the text there (a part of the Syntax's
# text), its records those of the part.
[*, rec:ptr, addr:ptr | n:int] -> [* | rec2:StrRec]
word syn-sub
    over over ct-str
    let r a n r2 in
        r so-get
        let recs:Origins in
            recs if
                a r StrRec.size + - o-init so-obn @
                let o b in
                    recs.count@ for
                        recs.count@ r@ - recs.items[]
                        let q:Origin in
                            # (a run: the part of it inside)
                            q.kind@ 1 == if
                                q.at@ o max q.at@ q.len@ + o n + min
                                let s e in
                                    s e < if
                                        s o - 1 q.from@ s q.at@ - + e s - ob-add
                                    end
                                end
                            end
                            # (a token inside)
                            q.kind@ 0 == if
                                q.at@ o >= q.at@ o n + < and if
                                    q.at@ o - 0 q.from@ q.len@ ob-add
                                end
                            end
                        end
                    end
                    r2 b ob-take
                end
            end
        end
        r2
    end
end

# Syntax's tokens (its text read as the source is).
[* | ptr] -> [* | CtList]
word syntax-tokens-read
    lex-keep list-make
    let r st l in
        cur r StrRec.size + ! src-end r str-text + ! mfloor mdepth @ !
        begin
            token
            tok-len @ 0 == if
                break
            end
            # (a quotation is its backticks and its tokens)
            quote-tok? if
                l 3 bt-value dup r syn-place list-push
                r tok @ 1 + tok-len @ 2 - syn-sub syntax-tokens
                0
                let inner i in
                    while i inner @ < do
                        l inner i list-at val@ list-push
                        1 i+!
                    end
                end
                l 3 bt-value
                # (the closing backtick's place)
                dup tok @ tok-len @ + 1 - TokenValue.at! dup r syn-place
                list-push
                continue
            end
            l 3 tok-value dup r syn-place list-push
        again
        # (a Syntax's text read: not the parser's tokens)
        st lex-back
        l
    end
end

# (a text read on its own: none of its tokens is a place the parser
# can be put at)
[* | rec:ptr] -> [* | list:CtList]
word syntax-tokens
    pl-off @ pl-off 1 ! >r syntax-tokens-read r> pl-off swap !
end

# ---- Source cursors

# The length of the UTF-8 character there.
[* | addr:ptr] -> [* | n:int]
word utf8-len
    u8@
    let c in
        c 0xc0 < if
            1 ret
        end
        c 0xe0 < if
            2 ret
        end
        c 0xf0 < if
            3 ret
        end
        4
    end
end

# The code points.
[*, addr:ptr | n:int] -> [* | count:int]
word cp-count
    0
    let a n c in
        while n 0 > do
            a utf8-len n min
            let k in
                k a+!
                n k - n!
                1 c+!
            end
        end
        c
    end
end

# Where code point i starts.
[*, addr:ptr, n:int | i:int] -> [* | offset:int]
word cp-offset
    0
    let a n i off in
        i for
            off n < if
                a off + utf8-len off+!
            end
        end
        off n min
    end
end

[* | cursor:Cursor] -> [* | bool]
word cursor-eof?
    dup Cursor.byte@ swap Cursor.text@ StrRec.len@ >=
end

# The code point at the cursor.
[* | cursor:Cursor] -> [* | cp:int]
word cursor-cp
    dup cursor-eof? if
        # (the word, then the place in the text)
        ct-tb-n @
        let c:Cursor s in
            c.text@ str-text
            let a n in
                a c.name@ a n c.at@ cp-offset dup text-origin
            end
            let m in
                tb-top-frame ": at end of source (" tb-append c.name@ str-text tb-append
                ":" tb-append m "start_line" map-lookup drop nip tb-dec
                ":" tb-append m "start_column" map-lookup drop nip tb-dec ")" tb-append
            end
            s tb-take str-text fail
        end
    end
    dup Cursor.text@ StrRec.size + swap Cursor.byte@ + utf8-value
end
