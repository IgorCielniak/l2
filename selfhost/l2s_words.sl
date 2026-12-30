# Of l2s.sl, the compiler, which imports this file in its place: the tables, the words
# and what is recorded of each.

# ---- Tables ----------------------------------------------------------------

# The last entry of that name, or -1.
[*, name-addr:ptr, name-len:int, table:ptr | count:int] -> [* | i:int]
word find-in
    let a n table i in
        i table entry let t:Text in
            begin
                -1 i+! t 64 - t!
                i 0 < if
                    -1 ret
                end
                t.len@ n == if t.at@ n a n s= if i ret end end
            again
        end
    end
end

[*] -> [* | int]
word find-local
    tok @ tok-len @ locals nlocals @ find-in
    dup floor @ < if
        drop -1
    end
end

# main runs at compile time: --ct-run-main (--script) or --leak-check.
[*] -> [* | bool]
word ct-main? opt-ctmain @ opt-leak @ or end

# A call at the token, with --ct-run-main: an error where main reaches it
# when the word is runtime-only at the end ([ct-runtime-only-target]).
[*] -> [*]
word runtime-only-ref
    tok-place nrefs @ refs entry
    let l c f e:Ref in
        tok @ e.name!
        tok-len @ e.name_len!
        f e.file!
        l e.line!
        c 1 + e.col!
        cur-def @ e.by!
        4 e.why!
    end
    nrefs nrefs @ 1 + !
end

# The word the call names (the definition seen at the end) is runtime-only.
[* | ref:Ref] -> [* | bool]
word ref-runtime-only?
    dup Ref.name@ swap Ref.name_len@ find-name
    dup if Entry.flags@ 2048 band 0 != else drop 0 end
end

# An op of that name the definition holds that no code is made of: an
# error where the program emits it ([emission-op-unsupported]; its data as
# Python's repr shows it kept for the message).
[*, addr:ptr, n:int, kind:int | payload:any] -> [*]
word op-unsupported-ref
    ct-tb-n @
    let dk dv s in
        # (kept past compile-time code's memory: its length, then its text)
        dk dv py-repr
        ct-tb-n @ s - dup 8 + halloc
        let n p in
            p n !
            ct-tb s + p 8 + n copy-bytes
            ct-tb-n s !
            p
        end
    end
    >r
    tok-place nrefs @ refs entry
    r> over swap Ref.data!
    let a n l c f e:Ref in
        a n ct-str str-text
        e.name_len! e.name!
        f e.file!
        l e.line!
        c 1 + e.col!
        cur-def @ e.by!
        3 e.why!
    end
    nrefs nrefs @ 1 + !
end

# The token as a word used before its definition, which may throw (see
# dfr-throws?).
[*] -> [*]
word add-ref
    add-ref-plain
    cur-def @ if cur-def @ Entry.flags.addr dup @ 0x80000000000 bor ! end
end

# The token as a word used before its definition.
# (its place where its text came from)
[*] -> [*]
word add-ref-plain
    tok-place nrefs @ refs entry
    let l c f e:Ref in
        tok @ e.name!
        tok-len @ e.name_len!
        f e.file!
        l e.line!
        c 1 + e.col!
        cur-def @ e.by!
        0 e.why! 0 e.data!
    end
    nrefs nrefs @ 1 + !
    tok @ tok-len @ call-add
end

# Call i (cl-tab) is an op 7 of the definition's ops: its caller's
# entry with bit 0 set (mark-reached follows the ops, which the optimizer
# may change, for it).
[* | i:int] -> [*]
word op-call-mark
    dup ncalls @ >= rc-mute @ or rc-cur @ cur-def @ != or if drop ret end
    cl-tab swap CallSite.[] dup CallSite.by@ 1 bor CallSite.by!
end

# A call of the name by the definition being parsed (its
# caller's entry, bit 0 set when the call is an op: see op-call-mark).
[*, addr:ptr | n:int] -> [*]
word call-add
    # (top-level code's entry is none of the dictionary's; it is an error, told
    # at the end)
    cur-def @ 0 == cur-def @ top-entry @ == or if
        2drop ret
    end
    # (past 2^21 calls, which its first table has room for (inline words
    # copied into each other deeply: each copy's calls are its caller's), a
    # table of the heap's, twice as big each time it is full)
    ncalls @ 2097152 >= if ncalls @ dup 1 - band 0 == if
        ncalls @ 2 * CallSite.size * halloc
        dup cl-tab ncalls @ CallSite.size * memmove
        ncalls @ 2097152 > if cl-tab hfree end
        cl-tab!
    end end
    cl-tab ncalls @ CallSite.[]
    let a n c:CallSite in
        cur-def @ as int c.by!
        a c.name!
        n c.name_len!
    end
    ncalls ncalls @ 1 + !
end

[*] -> [* | p:ptr:rax]
inline :asm osa-rows { mov rax, [rel l2s_vars + 0x3350] } ;
# The optimal-string-alignment distance of the
# two (a swap of neighbours counts 1), limit + 1 once it is known to be
# more.
[*, a:ptr, n:int, b:ptr, m:int | limit:int] -> [* | distance:any]
word osa
    let a n b m lim in
        n m - dup 0 < if 0 swap - end lim > if
            lim 1 + ret
        end
        osa-rows osa-rows 0x8000 + osa-rows 0x10000 + -1
        let p2 p cr res in
            m 1 + for
                m 1 + r@ -
                let j in
                    p j 8 * + j !
                end
            end
            1
            let i in
                while i n <= res 0 < and do
                    cr i !
                    i
                    let best in
                        1
                        let j in
                            while j m <= do
                                a i + 1 - u8@ b j + 1 - u8@ == if 0 else 1 end
                                let cost in
                                    p j 8 * + @ 1 +
                                    cr j 1 - 8 * + @ 1 + min
                                    p j 1 - 8 * + @ cost + min
                                    i 1 > j 1 > and if
                                        a i + 1 - u8@ b j + 2 - u8@ ==
                                        a i + 2 - u8@ b j + 1 - u8@ == and if
                                            p2 j 2 - 8 * + @ 1 + min
                                        end
                                    end
                                    dup cr j 8 * + swap !
                                    best min best!
                                end
                                1 j+!
                            end
                        end
                        best lim > if
                            lim 1 + res!
                        end
                    end
                    p2 p cr
                    let t0 t1 t2 in
                        t1 p2! t2 p! t0 cr!
                    end
                    1 i+!
                end
            end
            res 0 < if
                p m 8 * + @
            else
                res
            end
        end
    end
end

# "did you mean 'NAME'?", of the runtime word closest to the
# name (up to a third of its length away, 1 to 3 edits and fewer than its
# length, the first in byte order of the closest); before it, the file of the
# standard library that defines the name, or one nearer to it.
[*, addr:ptr | n:int] -> [*]
word did-you-mean
    2dup std-hint if 2drop ret end
    let a n in
        n 3 / 1 max 3 min 0 0
        0
        let lim best bn ties in
            lim 1 +
            let bd in
                0
                let i in
                    while i nwords @ < do
                        dict i Entry.[]
                        let e in
                            # (any word seen but a compile-only one; one only
                            # calling compile-time code is not)
                            e Entry.seen@ and-if
                                e Entry.flags@ 4 band if taints i Taint.[] Taint.has@ else 1 end
                            end
                            and-if e Entry.name@ e Entry.name_len@ a n s= not end
                            and-if e Entry.name_len@ 2 >= if e Entry.name@ u8@ '_' == e Entry.name@ 1 + u8@ '_' == and not else 1 end end
                            and-if e Entry.name@ e Entry.name_len@ " " has-text? not end if
                                a n e Entry.name@ e Entry.name_len@ lim osa
                                let d in
                                    d bd < if 0 ties! 1 else
                                        d bd == bn 0 > and and-if
                                            1 ties!
                                            e Entry.name@ e Entry.name_len@ best bn strcmp 0 <
                                        end
                                    end
                                    d n < and if
                                        e Entry.name@ best! e Entry.name_len@ bn! d bd!
                                    end
                                end
                            end
                        end
                        1 i+!
                    end
                end
                a n bd lim 1 + min 1 - std-near if ret end
                bd lim <= if
                    bd 1 == n 4 >= and ties not and near-sure!
                    ct-tb-n @
                    let s in
                        "did you mean '" tb-append best bn tb-append "'?" tb-append
                        s tb-take str-text help+
                    end
                end
            end
        end
    end
end

# The words used and never defined: an error.
# The words main reaches that use a compile-only word: an error (the
# emission's)
# An inline word calls itself (the token) in the word being defined:
# an error if the program runs that word (it is found when that word is
# emitted).
[*] -> [*]
word irec-add
    cur-def @ 0 == if
        ret
    end
    irecs cur-def @ entry-no SelfCall.[]
    let t:SelfCall in
        t.has@ not if
            tok @ t.name! tok-len @ t.name_len! file @ t.file!
            tok-line @ t.line! tok-column t.col! 1 t.has!
        end
    end
end

[*] -> [*]
word check-irecs
    0
    let i in
        while i nwords @ < do
            irecs i SelfCall.[]
            let t:SelfCall in
                t.has@ and-if reached i + u8@ end if
                    ct-tb-n @
                    let s in
                        # (while emitting the inline word: a note)
                        dg-emit dict i Entry.[] !
                        dg-col t.col@ ! dg-len 1 ! dg-line t.line@ !
                        "[emission-inline-invalid] recursive inline word '" tb-append t.name@ t.name_len@ tb-append
                        "'" tb-append
                        s tb-take str-text 0 0 t.file@ t.line@ fail-at
                    end
                end
            end
            1 i+!
        end
    end
end

[*] -> [*]
word check-taints
    0
    let i in
        while i nwords @ < do
            taints i Taint.[]
            let t:Taint in
                # (one its own `compile-only` keeps out of the program is not emitted: who calls it is told)
                t.has@ and-if reached i + u8@ end and-if dict i Entry.[] Entry.flags@ 0x8000004 band 4 != end if
                    t.name@ t.name_len@ find-name
                    let c in
                        c 0 == or-if taints c entry-no Taint.[] Taint.has@ not end if
                            dict i Entry.[] taint-pre-refs
                            ct-tb-n @
                            let s in
                                dg-emit dict i Entry.[] !
                                dg-col t.col@ ! dg-len 1 ! dg-line t.line@ !
                                t.via@ if dg-len t.via@ WordRun.len@ ! t t.via@ via-note end
                                "[emission-compile-only-word] word '" tb-append t.name@ t.name_len@ tb-append
                                "' is compile-time only and cannot be used at runtime" tb-append
                                t.name@ t.name_len@ hab-word t.line@ t.col@ t.name_len@ hab-tell drop
                                s tb-take str-text 0 0 t.file@ t.line@ fail-at
                            end
                        end
                    end
                end
            end
            1 i+!
        end
    end
end

# The note of a compile-only word's use an immediate word emitted (rec,
# see emit-rec): the word, and each that emitted the text it ran in.
[*, taint:Taint | rec:WordRun] -> [*]
word via-note
    ct-tb-n @
    let t:Taint r:WordRun s in
        "the call of '" tb-append t.name@ t.name_len@ tb-append "' is emitted by the immediate word '" tb-append
        r.entry@ dup Entry.name@ swap Entry.name_len@ tb-append "'" tb-append
        r.by@
        let o:WordRun in
            while o do
                ", which the immediate word '" tb-append o.entry@ dup Entry.name@ swap Entry.name_len@ tb-append "' emitted" tb-append
                o.by@ o!
            end
        end
        s tb-take str-text note+
    end
end

# -W implicit-compile-only, on by default: each definition seen that is
# compile-only only because of a compile-only word it calls (not marked
# compile-only, immediate or runtime-only; a word immediate words run at
# its parse do not count, what they emit does), reported at that call;
# not one the program reaches, whose use of the word is an error
# (check-taints).
[*] -> [*]
word ico-warnings
    ico-off @ if ret end
    0
    let i in
        while i nwords @ < do
            dict i Entry.[] taints i Taint.[]
            let e t:Taint in
                t.has@ 1 == e Entry.flags@ 0x8000804 band 0x8000004 == and e Entry.seen@ 0 != and
                reached i + u8@ 0 == and if
                    e t ico-warn
                end
            end
            1 i+!
        end
    end
end

# The warning of the definition made compile-only by the use the taint
# record keeps.
[*, entry:Entry | taint:Taint] -> [*]
word ico-warn
    ct-tb-n @
    let e:Entry t:Taint s in
        t.via@ if t t.via@ via-note end
        "mark '" tb-append e.name@ e.name_len@ tb-append "' compile-only, or remove the call" tb-append
        s tb-take str-text help+
        lint-s ct-tb-n @ !
        "word '" tb-append e.name@ e.name_len@ tb-append "' is compile-only only because it calls '" tb-append
        t.name@ t.name_len@ tb-append "', which is compile-time only" tb-append
        "implicit-compile-only" lint-s @ tb-take str-text
        t.file@ t.line@ t.col@
        t.via@ if t.via@ WordRun.len@ else t.name_len@ end
        lint-report
    end
end

# A definition that became compile-only: its refs kept apart, the calls
# before the first compile-only word it used for the report of that word
# (kind 5), the others 6 (its emission fails at that word).
[*] -> [*]
word taint-keep-refs
    taint-nrefs @ last-nrefs @ max nrefs @ min
    let k in
        last-nrefs @
        let i in
            while i nrefs @ < do
                i refs entry Ref.why.addr
                dup @ 0 == i k < and if 5 else 6 end !
                1 i+!
            end
        end
    end
end

# The call (or pointer) names a compile-only word: an error, at it.
[* | ref:Ref] -> [*]
word ref-ct-only
    let e:Ref in
        dg-emit e.by@ !
        dg-col e.col@ ! dg-len 1 ! dg-line e.line@ !
        ct-tb-n @
        let s in
            "[emission-compile-only-word] word '" tb-append e.name@ e.name_len@ tb-append
            "' is compile-time only and cannot be used at runtime" tb-append
            e.name@ e.name_len@ hab-word e.line@ e.col@ e.name_len@ hab-tell drop
            s tb-take str-text 0 0 e.file@ e.line@ fail-at
        end
    end
end

# A name without a definition the program's code uses: a compile-only
# word's error when it is a compile-time built-in (a stack word, without the
# stdlib), else an unknown word's.
[* | ref:Ref] -> [*]
word ref-fails
    let e:Ref in
        e.name@ e.name_len@ find-name 0 == if
            e.name@ e.name_len@ ct-only-builtin? if e ref-ct-only ret end
        end
        e ref-unknown
    end
end

# Before the report of the compile-only word a definition used: the error
# of a name it used before that word (kept by taint-keep-refs): the
# definition's code meets it first.
[* | entry:Entry] -> [*]
word taint-pre-refs
    let d in
        0
        let i in
            while i nrefs @ < do
                i refs entry
                let e:Ref in
                    e.why@ 5 == e.by@ d == and if
                        e.name@ e.name_len@ find-name
                        dup 0 != if Entry.kind@ is? [1 | 5] else drop 1 end
                        if
                            e.name@ u8@ '`' == if
                                dg-emit d !
                                dg-col e.col@ ! dg-len 1 ! dg-line e.line@ !
                                "[syntax-quotation-runtime] a quotation is a compile-time value and cannot be compiled into runtime code; mark the word compile-only or keep it out of runtime code"
                                0 0 e.file@ e.line@ fail-at
                            end
                            e ref-fails
                        end
                    end
                end
                1 i+!
            end
        end
    end
end

# A runtime definition of the name came before e (and c).
[*, c:Entry, e:Entry, addr:ptr | n:int] -> [* | bool]
word runtime-before?
    let c e a n in
        a n bucket @
        let p:Entry in
            while p 0 != do
                p e < p.name@ p.name_len@ a n s= and if
                    p.kind@ dup 6 != swap 5 != and p own-of @ -1 != and if 1 ret end
                end
                p.next@ p!
            end
            0
        end
    end
end

# A call the program makes of a name a compile-only definition took over
# after the call was read: calls go to the definition of the name seen at the
# end, which cannot be emitted.
[*] -> [*]
word check-late-ct
    0
    let i in
        while i ncalls @ < do
            cl-tab i CallSite.[]
            let q:CallSite in
                q.by@ -2 band as Entry
                let e:Entry in
                    e.kind@ dup 6 != swap 5 != and e.seen@ 0 != and
                    reached e entry-no + u8@ 0 != and if
                        q.name@ q.name_len@ find-name
                        let c in
                            # (the call read before the compile-only one came,
                            # a runtime definition of the name then)
                            c e > and-if
                                c Entry.kind@ 6 == c Entry.flags@ 5 band 4 == and
                                c Entry.flags@ 0x4000000 band 0 == and
                                taints c entry-no Taint.[] Taint.has@ 1 != and
                                c e q.name@ q.name_len@ runtime-before? and
                            end
                            if
                                dg-emit e !
                                ct-tb-n @
                                let s in
                                    "[emission-compile-only-word] word '" tb-append q.name@ q.name_len@ tb-append
                                    "' is compile-time only and cannot be used at runtime" tb-append
                                    e.ct@ dup if dup CtBody.file@ swap CtBody.line@ else drop 0 0 end
                                    let f ln in
                                        s tb-take str-text 0 0 f ln fail-at
                                    end
                                end
                            end
                        end
                    end
                end
            end
            1 i+!
        end
    end
end

# A call of a name no definition gives (an operator, a stack word without
# the stdlib) that the optimizer took (the folding, the peephole, code
# after a jump): its definition's ops have it no more (the emission does not
# meet it).
[* | ref:Ref] -> [* | bool]
word ref-folded?
    let r:Ref in
        r.why@ 0 != if 0 ret end
        r.by@ 0 == if 0 ret end
        # (a pointer: no call)
        r.data@ if 0 ret end
        # (calls written as code, no ops: none folded)
        rc-plain? not if 0 ret end
        r.name@ r.name_len@ find-name if 0 ret end
        r.by@ rc-rec dup CodeOps.at@ swap CodeOps.count@
        let p n in
            n 0 == if 0 ret end
            0
            let i in
                while i n < do
                    p i CodeOp.[]
                    let o:CodeOp in
                        o.kind@ 7 == if
                            o.x@ o.y@ r.name@ r.name_len@ s= if 0 ret end
                        end
                    end
                    1 i+!
                end
            end
            1
        end
    end
end

[*] -> [*]
word check-refs
    mark-reached
    check-late-ct
    0
    let i in
        while i nrefs @ < do
            i refs entry
            let e:Ref in
                e.by@ dup 0 == if drop 1 else entry-no reached + u8@ end
                let rch in
                    # (one of a definition that became compile-only: taint-pre-refs's)
                    e.why@ 5 >= if
                        1 i+! continue
                    end
                    e.why@ 3 == if
                        rch if
                            dg-emit e.by@ !
                            dg-col e.col@ ! dg-len 1 ! dg-line e.line@ !
                            ct-tb-n @
                            let s in
                                "[emission-op-unsupported] unsupported operation '" tb-append e.name@ e.name_len@ tb-append
                                "' (data " tb-append e.data@ str-text tb-append ")" tb-append
                                s tb-take str-text 0 0 e.file@ e.line@ fail-at
                            end
                        end
                        1 i+! continue
                    end
                    e.why@ 4 == if
                        rch and-if e ref-runtime-only? end if
                            dg-emit e.by@ !
                            dg-col e.col@ ! dg-len 1 ! dg-line e.line@ !
                            ct-tb-n @
                            let s in
                                "[ct-runtime-only-target] word '" tb-append e.name@ e.name_len@ tb-append
                                "' is runtime-only and cannot be executed at compile time" tb-append
                                s tb-take str-text 0 0 e.file@ e.line@ fail-at
                            end
                        end
                        1 i+! continue
                    end
                    e.why@ 2 == rch and if e ref-ct-only end
                    # (a const or macro named before its definition, or by
                    # a pointer: an unknown word)
                    e.name@ e.name_len@ find-name
                    dup 0 != if
                        # (looking it up registers a const: not a pointer's,
                        # which only looks)
                        dup Entry.kind@ 1 == rch and e.why@ 1 != and if dup const-announce end
                        Entry.kind@ is? [1 | 5] e.why@ 1 == or
                    else
                        drop 1
                    end
                    rch and if
                        # (a quotation in runtime code: its op is an error
                        # where it is emitted)
                        e.name@ u8@ '`' == if
                            dg-emit e.by@ !
                            dg-col e.col@ ! dg-len 1 ! dg-line e.line@ !
                            "[syntax-quotation-runtime] a quotation is a compile-time value and cannot be compiled into runtime code; mark the word compile-only or keep it out of runtime code"
                            0 0 e.file@ e.line@ fail-at
                        end
                        e ref-folded? not if e ref-fails end
                    end
                end
            end
            1 i+!
        end
    end
end

# ---- Words -----------------------------------------------------------------
#
# The dictionary (dict, a table of Entry).  A definition is seen from its end
# on (its own body sees the name's earlier meaning), and of the definitions of
# a name the one of the highest priority is seen, the newest of them on a tie.
# Calls name the word's label, and at the end the labels of the definitions
# not seen are renamed: every call goes to the one seen, known when the whole
# program is read.

# ---- The records of the code generator --------------------------------------

# A definition registered while another was read (rg-tab).
struct Registered
    field entry Entry*
    field by Entry*         # the other
end

# A file import.begin was told of (isc-tab).
struct FileId
    field dev int
    field ino int
end

# An if's end not placed (if-pend).
struct PendingIf
    field label int
    field first int         # the first op that may jump to it
end

# An open for loop (li-stk).
struct Loop
    field label int         # -1: its code is text, not ops; -2: compile-time
                            # code made it
    field name ptr          # length 0: none
    field name_len int
    field depth int         # li-rd, its counter pushed
    field lost int          # li-unk at its start
    field withs int         # wdepth at its start
    field kept int          # 1: the cell over its counter is the >r cell of a
                            # named range
    field line int
end

# A label ways go to in a loop (li-labs).
struct LoopLabel
    field label int
    field depth int         # li-rd there
    field known int         # whether it is known
end

# A word's effect on the return stack, once found (li-rfx, by entry).
struct RstackMove
    field name ptr          # the entry's (another: not found)
    field cells int         # its cells + 0x100000000
end

# The loops' state of a definition another is read inside (li-sv): the
# cells li-NAME, and inl-on.
struct LoopState
    field floor int
    field rd int
    field unk int
    field dead int
    field used int
    field lflr int
    field n int
    field dflr int
    field nlab int
    field inlining int
end

# An open scope (dsc-tab).
struct Scope
    field defers int        # dfr-n at its start
    field block int         # ctl-n at its start
    field withs int         # its frame's wdepth (0: none)
    field linked int        # the frame is on the thread's chain
    field count int         # its defers so far
    field landing int       # the label of its code for a throw
    field has int           # a defer is in its text
    field outer int         # dsc-word before it
    field end ptr           # where the text it is in ends
    field how int           # dfr-how before it
end

# A defer of an open scope (dfr-tab).
struct Defer
    field at LexState       # where its body starts
    field tokens int        # tok-count there
    field in_block int      # it is in a block of the scope: it may not have run
    field bit int           # its bit in the scope's mask
    field locals int        # nlocals there
    field loops int         # and the for loops around it
    field close             # 0: the body read there, 1: a call of `word`, else
                            # a list of tokens
    field body int          # its DeferBody's number + 1 (0: none)
    field word StrRec*
end

# A defer's body to check (dfb-tab; see dfr-check-bodies).
struct DeferBody
    field first int         # its ops in the log (-1: not logged)
    field end int
    field file File*        # its place
    field line int
    field col int
    field len int
end

# A text dfr-ahead? read (dfr-tab8).
struct DeferText
    field from ptr
    field end ptr
    field defer ptr         # the first `defer` in it (0: none)
end

# A label of an inline :asm word's copy, and what it is there (il-vars).
struct CopyName
    field name Text
    field copy Text
end

# A match as -O3's SSA form reads it (mn-cur): an op of kind 24 names it.
struct MatchNote
    field done int          # its end's label
    field cells int         # tested: 1, or 2 for a string
    field count int         # of its clauses
    field spare int
    field unfit int         # the form cannot take it
    field jump int          # its ops can become a jump table
    field room int          # for clauses
    field clauses ptr       # ClauseNotes
end

# A clause of a MatchNote.
struct ClauseNote
    field hit int           # the label its tests go to
    field next int          # the label of the next clause's tests
    field count int         # of its tests
    field tests ptr         # TestNotes (room for 16, then for the next power of 2)
    field guarded int
    field first int         # its first op, or -O3's MatchClause
end

# A test of a clause.
struct TestNote
    field kind int          # 0 a value, 1 a range, 2 a string, 3 anything,
                            # 4 the default's _
    field a int
    field b int
    field str int           # the string's index and length
    field len int
end

# A value of a match's jump table and its clause.
struct CaseValue
    field value int
    field clause int
end

# A word whose body is one literal (mlit).
struct LitWord
    field entry Entry*
    field value int
end

# An open block or list of a macro's body (mb-blocks, from 1 on).
struct MacroBlock
    field line int
    field col int
    field kind int          # its low byte (see mb-note); bit 40: an elif waits
                            # for its if
end

# An embedded file (embeds, the last first).
struct Embed
    field at ptr
    field len int
    field path StrRec*
    field number int
    field label int         # its label's number + 1 (0: none yet)
    field used int          # the code names it
    field prev Embed*
end

# Names, their count before them: a macro's parameters, bo-names.
struct Names
    field count int
    field name Text 1       # and the others after it
end

# A row of --macro-profile (mprof-tab).
struct MacroRow
    field name ptr
    field name_len int
    field calls int
    field tokens int
    field time int          # in ns
    field longest int
end

# A run of the pool's bytes copied from elsewhere (xm-tab).
struct CopiedRun
    field at ptr
    field len int
    field from ptr
end

# A token of an expansion told (xm-tk) and its chain.
struct ChainText
    field at ptr
    field len int
    field chain CtList*
end

# A token's expansion frames (xm-ch).
struct TokenFrame
    field token TokenValue*
    field frames CtList*
end

# A macro's expansion under way (xa-tab).
struct Expanding
    field entry Entry*
    field at ptr            # the token that called it
    field len int
end

# A cstruct or cunion as C passes it (ctypes, by entry's 64 bytes).
struct CType
    field name ptr
    field name_len int
    field size int
    field align int
    field nclasses int      # its eightbytes in registers (-1: in memory)
    field class int 2       # of each: 0 none yet, 1 INTEGER, 2 SSE
end

# The name of a C type an extern's signature has, looked up at the call
# (kept with the sources, as the pool is reused).
struct CTypeName
    field len int
    field tagged int        # `struct NAME`
    field name u8 1         # and the bytes after it
end

# Where an argument of a C call goes (xargs).
struct ArgPlace
    field at int            # its register's number or its offset
    field how int           # see put-extern-call
end

[*] -> [* | p:ptr:rax]
inline :asm bk-mask { lea rax, [rel l2s_vars + 0x4b08] } ;    # the hash chains of the dictionary in use, less 1

# The address of the name's hash chain.
[*, addr:ptr:rsi | n:int:rcx] -> [* | chain:any:rax]
:asm bucket {
    xor eax, eax
    test rcx, rcx
    jle .hashed
.byte:
    imul eax, eax, 31
    movzx edx, byte [rsi]
    add eax, edx
    inc rsi
    dec rcx
    jnz .byte
.hashed:
    and rax, [rel l2s_vars + 0x4b08]    ; bk-mask
    shl rax, 3
    add rax, [rel l2s_vars + 0x3058]    ; buckets
}
;

# Eight times the hash chains (of the 65536 there is room for: few at
# first, so that a small program touches few pages of them), each entry in
# its new chain, in the order it had.
[*] -> [*]
word buckets-grow
    bk-mask @ 1 +
    let n in
        bk-mask n 8 * 65536 min 1 - !
        n for
            buckets r@ 1 - 8 * +
            let b in
                # (the chain, last first, then put back at the heads)
                b @ 0
                let e:Entry prev in
                    b 0 !
                    while e 0 != do e.next@ prev e.next! e prev! e! end
                    prev e!
                    while e 0 != do
                        e.next@
                        e.name@ e.name_len@ bucket
                        let h in h @ e.next! h e ! end
                        e!
                    end
                end
            end
        end
    end
end

# The definition of that name that is seen (0: none).  (In assembly: most
# of what the compiler looks up is looked up here.  The offsets are
# Entry's: name 0, name_len 8, next 64, seen 80.)
[*, addr:ptr:rsi | n:int:rcx] -> [* | entry:Entry:rax]
:asm find-name {
    xor eax, eax
    mov r8, rsi
    mov rdx, rcx
    sub rdx, 4
    jl .bytes
.four:                      ; ((h * 31 + a) * 31 + b) * 31 ...: two halves
    movzx r9d, byte [r8]
    movzx r10d, byte [r8 + 1]
    imul eax, eax, 923521
    imul r9d, r9d, 29791
    imul r10d, r10d, 961
    add eax, r9d
    movzx r9d, byte [r8 + 2]
    movzx r11d, byte [r8 + 3]
    add r10d, r11d
    imul r9d, r9d, 31
    add r10d, r9d
    add eax, r10d
    add r8, 4
    sub rdx, 4
    jge .four
.bytes:
    add rdx, 4
    jle .hashed
.byte:
    imul eax, eax, 31
    movzx r9d, byte [r8]
    add eax, r9d
    inc r8
    dec rdx
    jnz .byte
.hashed:
    and rax, [rel l2s_vars + 0x4b08]    ; bk-mask
    mov rdx, [rel l2s_vars + 0x3058]    ; buckets
    mov rax, [rdx + rax * 8]
.entry:
    test rax, rax
    jz .done
    cmp [rax + 8], rcx
    jne .next
    cmp qword [rax + 80], 0
    je .next
    mov rdi, [rax]
    mov rdx, rcx
.cell:
    cmp rdx, 8
    jb .rest
    mov r8, [rsi + rdx - 8]
    cmp r8, [rdi + rdx - 8]
    jne .next
    sub rdx, 8
    jmp .cell
.rest:
    test rdx, rdx
    jz .done
    movzx r8d, byte [rsi + rdx - 1]
    cmp r8b, [rdi + rdx - 1]
    jne .next
    dec rdx
    jmp .rest
.next:
    mov rax, [rax + 64]
    jmp .entry
.done:
}
;

# The token's definition that is seen (0: none).
[*] -> [* | entry:Entry]
word find-word tok @ tok-len @ find-name end

# The token as a new definition, not seen yet.
[*] -> [* | entry:Entry]
word add-word
    nwords @ bk-mask @ > if bk-mask @ 65535 < if buckets-grow end end
    dict nwords @ Entry.[]
    tok @ tok-len @ bucket
    let e:Entry b in
        tok @ e.name!
        tok-len @ e.name_len!
        b @ e.next!
        b e !
        prio @ e.prio!
        prio 0 ! prio-set 0 !
        -1 e.label!
        0 e.next@
        let count p:Entry in
            while p 0 != do
                p.name@ p.name_len@ tok @ tok-len @ s= if
                    1 count+!
                end
                p.next@ p!
            end
            count e.before!
        end
        nwords nwords @ 1 + !
        e lw-note
        e
    end
end

# An extern's (flag 0x20000).
[* | entry:Entry] -> [* | bool]
word extern?
    dup Entry.kind@ 7 == swap Entry.flags@ 0x20000 band 0 != or
end

# A definition compile-time code made: the next of its name
# replaces it without a notice (flag 0x10000).
[* | entry:Entry] -> [*]
word quiet-def
    Entry.flags.addr dup @ 0x10000 bor !
end

# A notice ("[warn] TEXT" or "[note] TEXT", a newline after) on
# stderr, or as a record.
[*, addr:ptr | n:int] -> [*]
word notice-out
    let a n in
        opt-dfmt @ if
            a 7 "[warn] " s= if "warning" else "note" end
            a 7 + n 8 - notice-record
        else
            2 a n write-all
        end
    end
end

[*] -> [* | p:ptr:rax]
inline :asm rp { lea rax, [rel l2s_vars + 0x39e0] } ;           # --repl's session (see repl-run; 0: none)

# The two externs' signatures are the same: their results, parameters,
# whether they are variadic or bare calls (one without a signature, an
# extern under a word's name: the same).
[*, entry:Entry | entry:Entry] -> [* | bool]
word same-signature?
    let a:Entry b:Entry in
        a.kind@ 7 == b.kind@ 7 == and not if 1 ret end
        a.body@ b.body@
        let sa:ExternSig sb:ExternSig in
            sa 0 == sb 0 == or if 1 ret end
            sa.count@ sb.count@ != if 0 ret end
            # (a type named, as long or size_t, is a record of its name,
            # one for each declaration: the names compared; every cell of
            # the signature, the types after its fields)
            sa.count@ ExternSig.size 8 / +
            let k in
                k for
                    sa k r@ - 8 * + @ sb k r@ - 8 * + @
                    let x y in
                        x y != if
                            x 0 < y 0 < and not if 0 ret end
                            0 x - 0 y -
                            let rx:CTypeName ry:CTypeName in
                                rx.tagged@ ry.tagged@ != if 0 ret end
                                rx.name.addr rx.len@ ry.name.addr ry.len@ s= not if 0 ret end
                            end
                        end
                    end
                end
            end
            1
        end
    end
end

# A definition of a name defined before, told.
[*, old:Entry | new:Entry] -> [*]
word shadow-notice
    # (none for a definition taking the built-in syscall's place: that is no
    # candidate of the name)
    over syscall-entry @ == if
        drop drop ret
    end
    ct-tb-n @
    let old:Entry e:Entry s in
        e.prio@ old.prio@
        let now before in
            # (none for a definition compile-time code made or gave a body,
            # a cimport'd extern under a word, an extern declared again)
            # (nor in the REPL)
            old.flags@ e.flags@ bor 0x10000 band tail-quiet @ or rp @ 0 != or if
                ret
            end
            now before < if e elif now before > if old else 0 end
            let lo:Entry in
                lo if
                    lo extern? lo.prio@ 0 < and if
                        ret
                    end
                else
                    # (an extern declared again with the same signature:
                    # another one is a redefinition)
                    old extern? e extern? and if
                        old e same-signature? if ret end
                    end
                end
            end
            now before > if
                "[note] word " tb-append e.name@ e.name_len@ tb-append ": using priority " tb-append
                now tb-dec " over " tb-append before tb-dec
            elif now before < if
                "[note] word " tb-append e.name@ e.name_len@ tb-append ": priority " tb-append
                now tb-dec " is below the selected priority " tb-append before tb-dec
                "; retained as a shadowed candidate" tb-append
            elif warn-redef @ opt-werror @ or if
                # (-W redefine, --Werror: a diagnostic at the definition's
                # end, the token)
                "redefining word " tb-append e.name@ e.name_len@ tb-append " (priority " tb-append
                now tb-dec ")" tb-append
                s tb-take str-text
                rd-tok @ if rd-line @ rd-tok @ col-of rd-len @ else tok-line @ tok-column tok-len @ end
                # (the file the token is in: the reader may have gone on to
                # an importer's text, after an import's read again)
                rd-tok @ if rd-tok @ else tok @ end
                let ta in
                    file @ if ta file @ File.start@ >= ta file @ File.end@ < and else 1 end if
                        file @
                    else
                        ta addr-file dup 0 == if drop file @ end
                    end
                end
                let ma mn l c n f in
                    "redefine" ma mn f l c n lint-report
                end
                rd-tok 0 !
                ret
            else
                "[warn] redefining word " tb-append e.name@ e.name_len@ tb-append " (priority " tb-append
                now tb-dec ")" tb-append
            end
            '\n' tb-byte
            ct-tb s + ct-tb-n @ s - notice-out
            ct-tb-n s !
        end
    end
end

[*] -> [* | p:ptr:rax]
inline :asm wce-a { lea rax, [rel l2s_vars + 0xc38] } ;        # the kind of the definition ending
[*] -> [* | p:ptr:rax]
inline :asm wce-n { lea rax, [rel l2s_vars + 0xc40] } ;        # (word.compile.end; 0: none)
[*] -> [* | p:ptr:rax]
inline :asm wce-k { lea rax, [rel l2s_vars + 0xc60] } ;        # (a word's end being published)
[*] -> [* | p:ptr:rax]
inline :asm pub-quiet { lea rax, [rel l2s_vars + 0xc48] } ;    # the next publish tells no one (a const)

# The definition seen from now on, unless one of a higher
# priority is, and its events published (word.compile.end for a word or an
# :asm word ending, then definition.candidates.changed and
# definition.selection.changed when what the name selects changed).
[* | entry:Entry] -> [*]
word publish
    ev-quiet? pub-quiet @ or over rs-again? or if wce-a 0 ! pub-quiet 0 ! publish-sel ret end
    let e:Entry in
        e.name@ e.name_len@ find-name
        e publish-sel
        e.name@ e.name_len@ find-name
        e rot rot publish-events
    end
end

[*] -> [* | p:ptr:rax]
inline :asm opt-nopass { lea rax, [rel l2s_vars + 0xc50] } ;   # the optimization passes turned off
[*] -> [* | p:ptr:rax]
inline :asm ltok-depth { lea rax, [rel l2s_vars + 0xc58] } ;   # the expansions the last token read came from (mdepth's)
                                        # (1 loop-unroll, 2 peephole, 4 constant-fold)

# A path made absolute (the working directory before it)
# and without its . and .. parts, as realpath gives it (links not followed).
[*, addr:ptr | n:int] -> [* | str:StrRec]
word abs-path-str
    Text.size ct-alloc
    let a n r:Text in
        a r.at! n r.len!
        # (a File's first two fields)
        r as File file-abs-path
    end
end

# An absolute path without its . and .. parts and doubled /.
[* | str:StrRec] -> [* | str:StrRec]
word norm-path
    str-text ct-tb-n @
    let a n s in
        0
        let i in
            while i n < do
                # (a part: from i to the next /)
                while i n < and-if a i + u8@ '/' == end do 1 i+! end
                i
                while i n < and-if a i + u8@ '/' != end do 1 i+! end
                i over -
                let ps pn in
                    pn 0 == a ps + pn "." s= or if
                    elif a ps + pn ".." s= if
                        # (back to the / before the last part)
                        while ct-tb-n @ s > and-if ct-tb ct-tb-n @ + 1 - u8@ '/' != end do
                            ct-tb-n ct-tb-n @ 1 - !
                        end
                        ct-tb-n @ s > if ct-tb-n ct-tb-n @ 1 - ! end
                    else
                        '/' tb-byte a ps + pn tb-append
                    end
                end
            end
        end
        ct-tb-n @ s == if '/' tb-byte end
        s tb-take
    end
end

# An optimization pass's event.
[*, name-addr:ptr, name-n:int, pass-addr:ptr | pass-n:int] -> [*]
word pass-event
    map-make
    let a n pa pn pl in
        pl "pass" 1 pa pn ct-str map-sput
        a n pl ev-publish-own
    end
end

# The events as the emission begins: its optimization passes', then
# dce.eliminate for each runtime definition main does not reach.
[*] -> [*]
word emission-events
    emission-pass-events
    emit-word-events
end

# The passes' events and dce.eliminate (see emission-events).
[*] -> [*]
word emission-pass-events
    ev-quiet? if ret end
    emission-opt-events
    dce-on? not if ret end
    # (a definition reading CT keeps the calls of both its branches: CT is not
    # a constant to the optimizer)
    rch-raw 1 ! mark-reached rch-raw 0 !
    emission-dce-events
    mark-reached
end

# The optimization passes' begin and end, told where the emission starts.
[*] -> [*]
word emission-opt-events
    opt-nopass @ 1 band 0 == if
        "optimization.begin" "loop-unroll" pass-event "optimization.end" "loop-unroll" pass-event
    end
    opt-nopass @ 2 band 0 == if
        "optimization.begin" "peephole" pass-event "optimization.end" "peephole" pass-event
    end
    opt-nopass @ 4 band 0 == if
        "optimization.begin" "constant-fold" pass-event "optimization.end" "constant-fold" pass-event
    end
end

# dce.eliminate for each runtime definition main does not reach.
[*] -> [*]
word emission-dce-events
    # (from 1: not the built-in syscall)
    1
    let i in
        while i nwords @ < do
            dict i Entry.[]
            let e:Entry in
                e.kind@
                let k in
                    # (a word compile-only only by the compile-time words
                    # it uses counts as a runtime word)
                    k 1 != k 4 != and k 5 != and k 6 != and k 7 != and
                    e.flags@ 0x20004 band 0 == and
                    taints i Taint.[] Taint.has@ 1 == k 6 == and or
                    # (and an immediate word counts as one)
                    k 6 == e.flags@ 0x20005 band 1 == and or
                    e.flags@ 0x4000000 band 0 != or
                    e.seen@ 0 != and reached i + u8@ 0 == and
                    e.name@ e.name_len@ "main" s= not and if
                        map-make
                        let pl in
                            pl "name" 1 e.name@ e.name_len@ ct-str map-sput
                            pl "reason" 1 "unreachable" ct-str map-sput
                            "dce.eliminate" pl ev-publish-own
                        end
                    end
                end
            end
            1 i+!
        end
    end
end

# For each definition the program keeps (in the order of their definitions):
# emit.section {section, word, bytes_appended} (the size of l2s's assembly of
# it) and word.compile.end {name, kind, duration_ns, size_bytes}.
[*] -> [*]
word emit-word-events
    ev-quiet? if ret end
    "emit.section" ev-wanted? "word.compile.end" ev-wanted? or not if ret end
    emit-word-walk
end

# emit-words-of each definition the program keeps, in the order of
# their definitions (see emit-word-events).
[*] -> [*]
word emit-word-walk
    mark-reached
    0
    let i in
        while i nwords @ < do
            dict i Entry.[] Entry.flags.addr dup @ -33554433 band !
            1 i+!
        end
    end
    1
    let i in
        while i nwords @ < do
            dict i Entry.[]
            let e:Entry in
                e rg-emit-before
                # (the emission stops at a word it cannot emit: its error)
                reached i + u8@ and-if e word-fails? end if
                    # (-v's count goes on; its v3 lines stop at it)
                    vb @ and-if vb @ Verbose.emitting@ end not if ret end
                    vb @ Verbose.failed@ 0 == if vb @ vb @ Verbose.ndefs@ 1 + Verbose.failed! end
                end
                e.flags@ 0x2000000 band if
                    e.flags.addr dup @ -33554433 band !
                else
                    # (a definition compile-time code registered, compiled
                    # after the input: at its place)
                    e.seen@ 0 == e.flags@ 0x10000 band 0 != and if
                        e.name@ e.name_len@ find-name
                        let s:Entry in
                            s e > and-if s.flags@ 0x2000000 band 0 == end if
                                s emit-word-event
                                s.flags.addr dup @ 0x2000000 bor !
                            else
                                # (its code not compiled yet: an error stops
                                # the compile before it is)
                                s e == reached i + u8@ 0 != and e.kind@ 0 == and if
                                    e 0 emit-events-of
                                end
                            end
                        end
                    else
                        e emit-word-event
                    end
                end
            end
            1 i+!
        end
    end
end

# The reference is an error where the program runs it (see
# check-refs).
[* | ref:Ref] -> [* | bool]
word ref-bad?
    let e:Ref in
        # (one kept for the report of a compile-only word: taint-pre-refs's)
        e.why@ 5 >= if 0 ret end
        e.why@ 4 == if e ref-runtime-only? ret end
        e.why@ is? [2 | 3] if 1 ret end
        e.name@ e.name_len@ find-name
        dup 0 != if Entry.kind@ is? [1 | 5] e.why@ 1 == or else drop 1 end
        # (a call the optimizer took: none)
        dup if drop e ref-folded? not end
    end
end

# Emitting the word is an error (an unknown or compile-only
# word it uses: see check-refs and check-taints).
[* | entry:Entry] -> [* | bool]
word word-fails?
    0
    let w i in
        while i nrefs @ < do
            i refs entry
            let r:Ref in
                r.by@ w == if r ref-bad? if 1 ret end end
            end
            1 i+!
        end
        taints w dict - Entry.size / Taint.[]
        let t:Taint in
            t.has@ and-if
                t.name@ t.name_len@ find-name
                let c in
                    c 0 == or-if taints c dict - Entry.size / Taint.[] Taint.has@ not end
                end
            end
        end
    end
end

# While -v counts the definitions emitted: one compile-only by what it
# calls alone (a runtime word).
[* | entry:Entry] -> [* | bool]
word vb-rt?
    vb @ and-if vb @ Verbose.emitting@ end if Entry.flags@ 0x8020000 band 0x8000000 == else drop 0 end
end

# Its events (see emit-word-events), when the program keeps it.
[* | entry:Entry] -> [*]
word emit-word-event
    let e:Entry in
        # (-v counting: one compile-only by its callees alone is a runtime
        # word, which the emission fails at)
        e.kind@ is? [0 | 2] e vb-rt? or
        e.flags@ 0x20004 band 0 == e vb-rt? or
        and e.seen@ 0 != and reached e dict - Entry.size / + u8@ 0 != and
        # (an inline word is in its callers, but main, and a
        # struct's, which are regular words)
        e.kind@ 2 == e.flags@ 0x800000 band 0 == and e.flags@ 128 band 0 != or
        e.name@ e.name_len@ "main" s= not and
        # (and one kept whole or whose address is taken)
        e.flags@ 0x1000200 band 0 == and not and if
            e.label@ e dict - Entry.size / 1 +
            let at j in
                # (its size: to the next definition's label)
                on @
                while j nwords @ < do
                    dict j Entry.[] Entry.label@ dup at > if nip nwords @ j! else drop 1 j+! end
                end
                at 0 < if drop 0 else at - end
                e swap emit-events-of
            end
        end
    end
end

# A definition compile-time code registered while another was
# being read: it is before that one (a definition is registered at its end).
[* | entry:Entry] -> [*]
word rg-note
    let r in
        cur-def @ if
            rg-tab @ 0 == if "rg-tab" grow-table rg-tab swap ! end
            rg-tab @ rg-n @ Registered.[]
            let q:Registered in r q.entry! cur-def @ q.by! end
            rg-n rg-n @ 1 + !
        end
    end
end

# A registered definition registered again after it.
[* | entry:Entry] -> [* | bool]
word rg-superseded?
    dup dict - Entry.size / 1 +
    let r:Entry j in
        while j nwords @ < do
            dict j Entry.[]
            let x:Entry in
                x.seen@ 0 == x.flags@ 0x10000 band 0 != and
                x.name@ x.name_len@ r.name@ r.name_len@ s= and if 1 ret end
            end
            1 j+!
        end
        0
    end
end

# The events of the definitions registered while it was read
# (see rg-note), before its own.
[* | entry:Entry] -> [*]
word rg-emit-before
    0
    let e i in
        while i rg-n @ < do
            rg-tab @ i Registered.[]
            let q:Registered in
                q.by@ e == and-if q.entry@ rg-superseded? not end if
                    q.entry@ dup Entry.name@ swap Entry.name_len@ find-name q.entry@
                    let s:Entry r:Entry in
                        s if reached s dict - Entry.size / + u8@ else 0 end
                        s.flags@ 0x2000000 band 0 == and if
                            s r > if
                                s emit-word-event
                            else
                                r.kind@ 0 == if r 0 emit-events-of end
                            end
                            s.flags.addr dup @ 0x2000000 bor !
                        end
                    end
                end
            end
            1 i+!
        end
    end
end

# A definition the emission publishes word.compile.end of, noted for -v
# (see vb-emitting).
[* | entry:Entry] -> [*]
word vb-note
    vb @ Verbose.defs@ vb @ Verbose.ndefs@ 8 * + swap !
    vb @ Verbose.ndefs.addr dup @ 1 + !
end

# emit.section and word.compile.end of the word emitted.
[*, entry:Entry | size:int] -> [*]
word emit-events-of
    let e:Entry sz in
        # (-v counting the definitions emitted: noted, no events)
        vb @ and-if vb @ Verbose.emitting@ end if e vb-note ret end
        map-make
        let pl in
            pl "section" 1 "text" ct-str map-sput
            pl "word" 1 e.name@ e.name_len@ ct-str map-sput
            pl "bytes_appended" 0 sz map-sput
            "emit.section" pl ev-publish-own
        end
        map-make
        let pl in
            pl "name" 1 e.name@ e.name_len@ ct-str map-sput
            pl "kind" 1 e.flags@ 0x200010 band if "asm" else "regular" end ct-str map-sput
            pl "duration_ns" 0 0 map-sput
            pl "size_bytes" 0 0 map-sput
            "word.compile.end" pl ev-publish-own
        end
    end
end

# compile.end, the program emitted (its source, the stem of its name
# and the assembly's size).
[*] -> [*]
word compile-end-event
    ev-quiet? dg-errs @ 0 > or if ret end
    map-make
    let pl in
        in-path @ 0 == if
            pl "source" 1 "<stdin>" ct-str map-sput
            pl "output_artifact" 1 "<stdin>" ct-str map-sput
        else
            in-path @ dup strlen
            let a n in
                pl "source" 1 a n abs-path-str map-sput
                a n
                let b bn in
                    n for
                        a r@ 1 - + u8@ '/' == b a == and if
                            a r@ + b! n r@ - bn!
                        end
                    end
                    bn
                    let m in
                        bn for
                            b r@ 1 - + u8@ '.' == m bn == and r@ 1 > and if r@ 1 - m! end
                        end
                        pl "output_artifact" 1 b m ct-str map-sput
                    end
                end
            end
        end
        pl "size_bytes" 0 on @ map-sput
        "compile.end" pl ev-publish
    end
end

# A cimport line's size in
# the root file's text as the events count it (the header's declarations, then
# what follows on the line); -1 when the header is not found.
[*, path-addr:ptr, path-len:int, arg-addr:ptr | arg-len:int] -> [* | size:int]
word root-cimport-size
    tok @ tok-len @ pool-free @ src-free @ 0 0 0 ains-n @
    let ra rn a n otok otn opool osrc hp hn i oains in
        n 0 > and-if a u8@ '"' == end if
            1 i!
            while i n < and-if a i + u8@ '"' != end do 1 i+! end
            i n >= if -1 ret end
            a 1 + hp! i 1 - hn! 1 i+!
        else
            while i n < and-if a i + u8@ 32 > end do 1 i+! end
            a hp! i hn!
        end
        hn 0 == if -1 ret end
        # (found as an import is)
        tok hp ! tok-len hn !
        hp u8@ '/' == if
            "" open-at
        else
            ra ra rn dir-length open-at
            dup 0 < if drop drop drop "" open-at end
            dup 0 < if drop drop drop "stdlib/" open-at end
            nincs @ 2 - for
                dup 0 < if
                    drop drop drop
                    nincs @ r@ - incs entry text-of open-at
                end
            end
            2 for
                dup 0 < if
                    drop drop drop
                    2 r@ - incs entry text-of open-at
                end
            end
        end
        tok otok ! tok-len otn !
        dup 0 < if drop drop drop pool-free opool ! -1 ret end
        cs-free cs-base ! co-free co-base !
        let pa pn f in
            cs-free @
            begin
                f cs-free @ 1048576 syscall.read
                dup 0 <= if drop break end
                cs-free @ + cs-free swap !
            again
            f syscall.close drop
            cs-done
            let ca cn in
                pa pn ca cn c-preprocess
                let ta tn in
                    ta tn c-externs
                    ta tn c-structs
                    ca cn ta tn c-consts
                    '\n' co-byte
                end
            end
        end
        # (the externs of priority -1)
        co-base
        let q in
            while q co-free @ < do
                co-base co-free @ co-base - q co-base - '\n' find-byte
                dup 0 < if drop co-free @ else co-base + 1 + end
                let e in
                    q e q - "extern " starts? if "priority -1 " src-append end
                    q e q - src-append
                    e q!
                end
            end
        end
        # (as P: the names renamed)
        osrc src-free @
        i
        let p in
            while p n < and-if a p + u8@ is? [32 | 9] end do 1 p+! end
            p 2 + n < and-if a p + 2 "as" s= a p + 2 + u8@ is? [32 | 9] and end if
                2 p+!
                while p n < and-if a p + u8@ is? [32 | 9] end do 1 p+! end
                p
                let s0 in
                    while p n < and-if a p + u8@ dup name-byte? swap '-' == or end do 1 p+! end
                    alias a s0 + ! alias-len p s0 - !
                    alias-rename
                    alias-len 0 !
                end
                p i!
            end
        end
        let ds de in
            de ds -
            de ds > if de 1 - u8@ '\n' == if 1 - end end
        end
        # (what follows on the line)
        while i n < and-if a i + u8@ 33 < end do 1 i+! end
        n
        let e in
            while e i > and-if a e + 1 - u8@ 33 < end do -1 e+! end
            e i > if e i - 1 + + end
        end
        src-free osrc ! pool-free opool ! ains-n oains !
    end
end

# The size of the root file's text as the events count it: its lines, each
# ending in one newline, but a flags line's and the preprocessor's lines'
# text, and the lines an ifdef leaves out.
[*, path-addr:ptr, path-len:int, addr:ptr | n:int] -> [* | size:int]
word root-text-size
    # (the ifdef levels' states: an ifdef has a line of its own)
    ndefs @ over 6 / 1 + 8 * ct-alloc 0 0 0 0 0 0 0 0 0 0 0
    let pth pln a n nd0 cond size inactive nc p le w wl ar al sl dir in
        a p!
        while p a n + < do
            p le!
            while le a n + < and-if le u8@ '\n' != le u8@ 13 != and end do 1 le+! end
            p w!
            while w le < and-if w u8@ 32 == w u8@ 9 == or end do 1 w+! end
            0 wl!
            while w wl + le < and-if w wl + u8@ 32 > end do 1 wl+! end
            w wl + ar!
            while ar le < and-if ar u8@ 32 == ar u8@ 9 == or end do 1 ar+! end
            0 al!
            while ar al + le < and-if ar al + u8@ dup 32 > swap '#' != and end do 1 al+! end
            le w - sl!
            while sl 0 > and-if w sl + 1 - u8@ 33 < end do -1 sl+! end
            # (an import with no target: an error of the walk over the
            # imports)
            inactive 0 == sl 6 == and if w 6 "import" s= if pp-empty 1 ! end end
            1 dir!
            sl 6 >= and-if w 6 "ifdef " s= end sl 5 == and-if w 5 "ifdef" s= end or
            sl 7 >= and-if w 7 "ifndef " s= end or sl 6 == and-if w 6 "ifndef" s= end or
            let open in
                open not wl 5 == and-if w 5 "ifdef" s= end wl 6 == and-if w 6 "ifndef" s= end or and if
                    0 dir!
                else
                wl 7 == and-if w 7 "elsedef" s= sl 7 != and end
                wl 5 == and-if w 5 "endif" s= sl 5 != and end or
                wl 6 == and-if w 6 "define" s= sl 6 > and w 6 + u8@ 32 != and end or if
                    0 dir!
                else
                open if
                    # (its name: the rest of the line)
                    w 2 + u8@ 'n' == if 6 else 5 end
                    let k in
                        while k sl < and-if w k + u8@ 33 < end do 1 k+! end
                        w k + sl k - defined?
                        w 2 + u8@ 'n' == if not end inactive 0 == and
                        let act in
                            cond nc 8 * + act ! 1 nc+!
                            act not if 1 inactive+! end
                        end
                    end
                else
                wl 7 == and-if w 7 "elsedef" s= end if
                    nc if
                        cond nc 1 - 8 * + @
                        let was in
                            inactive was if 0 else 1 end == if
                                cond nc 1 - 8 * + was not !
                                was if 1 inactive+! else -1 inactive+! end
                            end
                        end
                    end
                else
                wl 5 == and-if w 5 "endif" s= end if
                    nc if
                        -1 nc+!
                        cond nc 8 * + @ not if -1 inactive+! end
                    end
                else
                inactive 0 == wl 6 == and and-if w 6 "define" s= end if
                    al if ar al add-define end
                else
                wl 5 == and-if w 5 "flags" s= al 0 > and end
                and-if ar u8@ '"' == ar u8@ '-' == or end if
                    # (a flags pragma: read, not kept)
                else
                inactive 0 == wl 7 == and and-if w 7 "cimport" s= end if
                    # (the header's declarations in its place)
                    pth pln ar le ar - root-cimport-size
                    dup 0 < if drop 0 dir! else size+! end
                else
                    0 dir!
                end end end end end end end end
            end
            dir not inactive 0 == and if le p - size+! end
            1 size+!
            le p!
            p a n + < if
                p u8@ 13 == p 1 + a n + < and and-if p 1 + u8@ '\n' == end if
                    2 p+!
                else
                    1 p+!
                end
            end
        end
        ndefs nd0 !
        size
    end
end

# compile.begin, as the root file's parse begins (its path, and its
# size without the preprocessor's lines).
[*, addr:ptr, n:int | fd:int] -> [*]
word compile-begin-event
    let a n fd in
        ev-quiet? if ret end
        map-make
        let pl in
            pl "source" 1 a n abs-path-str map-sput
            fd statbuf syscall.fstat drop
            statbuf Stat.size@
            dup 1 + ct-alloc
            let sz buf in
                fd buf sz read-full drop
                fd 0 0 syscall.lseek drop
                pl "bytes" 0 a n buf sz root-text-size map-sput
            end
            pp-empty @ not if "compile.begin" pl ev-publish end
        end
    end
end

# ---- import.begin and import.end --------------------------------------------
# Before the parse, the import graph is walked, the files read for their
# preprocessor lines (their ifdef, ifndef, elsedef, endif and define lines,
# comments and strings), each file once: import.begin as a file is entered and
# import.end as it is left, with its path and its depth.  Only the event
# stream takes them (no handler is subscribed yet).

[*] -> [* | p:ptr:rax]
inline :asm isc-n { lea rax, [rel l2s_vars + 0xc98] } ;        # the files walked: how many,
[*] -> [* | p:ptr:rax]
inline :asm isc-tab { lea rax, [rel l2s_vars + 0xca0] } ;      # which (FileId)
[*] -> [* | p:ptr:rax]
inline :asm isc-depth { lea rax, [rel l2s_vars + 0xca8] } ;    # the depth of the file being walked
[*] -> [* | p:ptr:rax]
inline :asm isc-stop { lea rax, [rel l2s_vars + 0xcb0] } ;     # an import line with no valid target
                                        # was met: the walk stops there
[*] -> [* | p:ptr:rax]
inline :asm isc-flags { lea rax, [rel l2s_vars + 0xcb8] } ;    # a flags line was met

# A character the preprocessor takes as a separator.
[* | c:int] -> [* | bool]
word isc-sep?
    let c in
        c is? ['(' | ')' | '{' | '}' | ';' | ',' | '[' | ']']
    end
end

[* | c:int] -> [* | bool]
word isc-space? is? [32 | 9 | 10 | 13 | 11 | 12] end

# An import's file found as
# find-import finds it (fd below 0: none).
[*, dir-addr:ptr, dir-n:int, path-addr:ptr | path-n:int] -> [*, addr:ptr, n:int | fd:int]
word isc-find
    tok @ tok-len @
    let da dn pa pn ot on in
        tok pa ! tok-len pn !
        da dn open-at not-program drop
        dup 0 < if drop drop drop "" open-at not-program drop end
        dup 0 < if drop drop drop "stdlib/" open-at end
        nincs @ 2 - for
            dup 0 < if
                drop drop drop
                nincs @ r@ - incs entry text-of open-at
            end
        end
        2 for
            dup 0 < if
                drop drop drop
                2 r@ - incs entry text-of open-at not-program drop
            end
        end
        tok ot ! tok-len on !
    end
end

# An import event's payload (its path, depth).
[*, addr:ptr, n:int, depth:int | payload:CtMap] -> [*]
word isc-payload
    let a n d pl in
        pl "path" 1 a n abs-path-str map-sput
        pl "depth" 0 d map-sput
    end
end

# The file walked (once), its events published.
[*, addr:ptr, n:int | fd:int] -> [*]
word isc-file
    let a n fd in
        fd statbuf syscall.fstat drop
        statbuf Stat.dev@ statbuf Stat.ino@ statbuf Stat.size@
        let dev ino size in
            isc-n @ for
                isc-tab @ r@ 1 - FileId.[]
                let t:FileId in
                    t.dev@ dev == t.ino@ ino == and if
                        fd syscall.close drop ret
                    end
                end
            end
            isc-tab @ isc-n @ FileId.[]
            let t:FileId in dev t.dev! ino t.ino! end
            isc-n isc-n @ 1 + !
            map-make
            let pl in
                a n isc-depth @ pl isc-payload
                "import.begin" pl ev-publish
            end
            size 1 + ct-alloc 0
            let buf got in
                while got size < do
                    fd buf got + size got - syscall.read
                    dup 1 < if drop got size! else got+! end
                end
                fd syscall.close drop
                isc-depth isc-depth @ 1 + !
                # (a file with a frontend: its text is its frontend's, not
                # walked)
                buf dup got + fe-header? not if buf got a n isc-text end
                isc-depth isc-depth @ 1 - !
            end
            isc-stop @ if ret end
            map-make
            let pl in
                a n isc-depth @ pl isc-payload
                pl "resolved_path" 1 a n abs-path-str map-sput
                "import.end" pl ev-publish
            end
        end
    end
end

# A file's text walked.
[*, text:ptr, n:int, path-addr:ptr | path-n:int] -> [*]
word isc-text
    # (the ifdef levels' states: an ifdef has a line of its own)
    2 pick 6 / 1 + 8 * ct-alloc
    let t n pa pn conds in
        0 1 0 0
        let i ls nc inactive in
            while i n < isc-stop @ 0 == and do
                t i + u8@
                let c in
                    c '\n' == if
                        1 i+! 1 ls!
                    elif c isc-space? inactive 0 == c isc-sep? and or if
                        1 i+!
                        ls c isc-space? and ls!
                    else
                        ls i 0 0
                        let first tk wd dirv in
                            0 ls!
                            first if
                                # (the line, stripped: a directive?)
                                tk
                                while dup n < and-if t over + u8@ '\n' != end do 1 + end
                                tk -
                                let len in
                                    while len 0 > and-if t tk + len + 1 - u8@ isc-space? end do -1 len+! end
                                    t tk +
                                    let d in
                                        len 6 >= and-if d 6 "ifdef " s= end len 5 == and-if d 5 "ifdef" s= end or if
                                            5 wd!
                                        elif len 7 >= and-if d 7 "ifndef " s= end len 6 == and-if d 6 "ifndef" s= end or if
                                            6 wd!
                                        elif len 7 == and-if d 7 "elsedef" s= end if
                                            7 wd!
                                        elif len 5 == and-if d 5 "endif" s= end if
                                            5 wd!
                                        elif inactive 0 == len 7 >= and-if d 7 "define " s= end len 6 == and-if d 6 "define" s= end or and if
                                            6 wd!
                                        end
                                        wd if
                                            1 dirv!
                                            wd
                                            while dup len < and-if d over + u8@ isc-space? end do 1 + end
                                            len over -
                                            let as al in
                                                d u8@ 'd' == if
                                                    0 al!
                                                    while as al + len < and-if d as al + + u8@ isc-space? not end do 1 al+! end
                                                end
                                                d u8@ 'i' == if
                                                    inactive 0 == if
                                                        d as + al defined?
                                                        d 2 + u8@ 'n' == if not end
                                                    else 0 end
                                                    let active in
                                                        conds nc 8 * + active !
                                                        1 nc+!
                                                        active not if 1 inactive+! end
                                                    end
                                                elif d u8@ 'd' == if
                                                    al if d as + al add-define end
                                                elif nc 0 > if
                                                    d 1 + u8@ 'l' == if
                                                        conds nc 1 - 8 * + @
                                                        let was in
                                                            inactive was if 0 else 1 end == if
                                                                conds nc 1 - 8 * + was not !
                                                                was if 1 inactive+! else -1 inactive+! end
                                                            end
                                                        end
                                                    else
                                                        d 1 + u8@ 'l' != if
                                                            -1 nc+!
                                                            conds nc 8 * + @ not if -1 inactive+! end
                                                        end
                                                    end
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                            dirv inactive or c '#' == or if
                                # (a directive, a line left out, a comment: to the line's end)
                                while i n < and-if t i + u8@ '\n' != end do 1 i+! end
                            elif c is? ['"' | '`' | '\''] if
                                1 i+!
                                while i n < and-if t i + u8@ c != end do
                                    t i + u8@ '\\' == i 1 + n < and if 1 i+! end
                                    1 i+!
                                end
                                1 i+!
                            else
                                while i n < and-if t i + u8@ dup isc-space? swap isc-sep? or not end do 1 i+! end
                                # (an import or cimport first on its line: its target on
                                # that line, else the walk stops)
                                first i tk - 6 == and-if t tk + 6 "import" s= end
                                i tk - 7 == and-if t tk + 7 "cimport" s= end or and if
                                    i
                                    while dup n < and-if t over + u8@ dup '\n' != swap isc-space? and end do 1 + end
                                    dup n >= if drop isc-stop 1 ! else
                                        t over + u8@ '\n' == if drop isc-stop 1 ! else
                                            t over + u8@ '"' == if
                                                1 +
                                                while dup n < and-if t over + u8@ dup '"' != swap '\n' != and end do 1 + end
                                                dup n >= if drop isc-stop 1 ! elif t swap + u8@ '\n' == if isc-stop 1 ! end
                                            else drop end
                                        end
                                    end
                                end
                                # (flags "OPTIONS" first on its line: its -I directories
                                # for the imports after it)
                                first i tk - 5 == and and-if t tk + 5 "flags" s= end if
                                    i
                                    while dup n < and-if t over + u8@ is? [32 | 9] end do 1 + end
                                    let fp in
                                        fp i > fp n < and if
                                            inc-rel pa ! inc-rel-n pn !
                                            t fp + u8@ '"' == if
                                                isc-flags 1 !
                                                t n fp isc-path drop flags-text
                                            elif t fp + u8@ '-' == if
                                                isc-flags 1 !
                                                fp
                                                while dup n < and-if t over + u8@ '\n' != end do 1 + end
                                                fp - t fp + swap flags-text
                                            end
                                            inc-rel 0 !
                                        end
                                    end
                                end
                                isc-stop @ 0 == i tk - 6 == and and-if t tk + 6 "import" s= end if
                                    first or-if
                                        # (inside a line: a quoted path only)
                                        i
                                        while dup n < and-if t over + u8@ isc-space? end do 1 + end
                                        dup
                                        while dup n < and-if t over + u8@ isc-space? not end do 1 + end
                                        let ps pe in
                                            ps n < and-if t ps + u8@ '"' == pe ps - 3 >= and t pe + 1 - u8@ '"' == and end
                                        end
                                    end
                                    if
                                        i
                                        while dup n < and-if t over + u8@ isc-space? end do 1 + end
                                        let p in
                                            t n p isc-path
                                            let ia in0 p2 in
                                                p2 0 >= if
                                                    p2 p!
                                                    pa pa pn dir-length ia in0 isc-find
                                                    let fa fn ffd in
                                                        ffd 0 >= if
                                                            # (as P: the alias)
                                                            p
                                                            while dup n < and-if t over + u8@ is? [32 |
                                                                9] end do 1 + end
                                                            dup 2 + n < and-if
                                                                t over + 2 "as" s= t over + 2 + u8@ is? [32 |
                                                                    9] and
                                                            end
                                                            if
                                                                2 +
                                                                while dup n < and-if t over + u8@ is? [32 |
                                                                    9] end do 1 + end
                                                                while dup n < and-if t over + u8@ dup isc-space? swap isc-sep? or not end do 1 + end
                                                                p!
                                                            else drop end
                                                            fa fn ffd isc-file
                                                        end
                                                    end
                                                end
                                            end
                                            p i!
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

# The import's path at p (a quoted one, its escapes
# read, or one up to whitespace), and where it ends (-1: none).
[*, text:ptr, n:int | p:int] -> [*, addr:ptr, n:int | p2:int]
word isc-path
    let t n p in
        p n >= if 0 0 -1 ret end
        t p + u8@ '"' == if
            n ct-alloc 0 p 1 +
            let buf k q in
                while q n < and-if t q + u8@ '"' != end do
                    t q + u8@ '\\' == q 1 + n < and if 1 q+! end
                    buf k + t q + u8@ u8!
                    1 k+! 1 q+!
                end
                q n >= if 0 0 -1 ret end
                buf k q 1 +
            end
        else
            p
            while dup n < and-if t over + u8@ isc-space? not end do 1 + end
            t p + over p - rot
        end
    end
end

# The import graph walked from the input (its path), when the
# event stream takes its events.
[*, addr:ptr | n:int] -> [*]
word import-events
    let a n in
        "import.begin" evs-takes? "import.end" evs-takes? or not if ret end
        isc-tab @ 0 == if "isc-tab" grow-table isc-tab swap ! end
        ndefs @ nincs @
        let nd ni in
            a 0 0 syscall.open
            dup 0 >= if a n rot isc-file else drop end
            # (with flags lines, walked again)
            isc-flags @ isc-stop @ not and if
                isc-n 0 !
                a 0 0 syscall.open
                dup 0 >= if a n rot isc-file else drop end
            end
            # (its define and flags lines are the parser's to read)
            ndefs nd ! nincs ni !
        end
    end
end

# After the parse: a macro (or a const registered) never expanded, the only
# definition of its name and of no pack, is unregistered (its events told).
[*] -> [*]
word drop-unused-macros
    # (the definitions --source-embed's catalog has)
    ev-quiet? opt-se @ not and opt-chkref @ or if ret end
    # (kept for the handlers that run after it, which may expand them)
    pg-handled? if ret end
    0
    let i in
        while i nwords @ < do
            dict i Entry.[]
            let e:Entry in
                e.kind@ 5 == e.kind@ 6 == e.flags@ 2 band 0 != and or
                # (a const registered: as a macro)
                e.kind@ 1 == e.flags@ 0x40000 band 0 != and or
                e.seen@ 0 != and e.flags@ 0x80000 band 0 == and
                e.before@ 0 == and e own-of @ 0 == and if
                    0
                    e.name@ e.name_len@ bucket @
                    let k p:Entry in
                        while p 0 != do
                            p.name@ p.name_len@ e.name@ e.name_len@ s= if 1 k+! end
                            p.next@ p!
                        end
                        k 1 == if
                            e def-record
                            let rec in
                                0 e.seen!
                                map-make
                                let pl in
                                    pl "operation" 1 "unregister" ct-str map-sput
                                    pl "candidate" 11 e map-sput
                                    pl "candidate-before" 8 rec map-sput
                                    pl "candidate-after" 7 0 map-sput
                                    pl "name" 1 e.name@ e.name_len@ ct-str map-sput
                                    pl "previous-selected" 11 e map-sput
                                    pl "selected" 7 0 map-sput
                                    "definition.candidates.changed" pl ev-publish-own
                                end
                                map-make
                                let pl in
                                    pl "name" 1 e.name@ e.name_len@ ct-str map-sput
                                    pl "previous-handle" 11 e map-sput
                                    pl "selected-handle" 7 0 map-sput
                                    pl "cause" 1 "unregister" ct-str map-sput
                                    "definition.selection.changed" pl ev-publish-own
                                end
                            end
                        end
                    end
                end
            end
            1 i+!
        end
    end
end

# A const used the first time: registered then (as a macro).
[* | entry:Entry] -> [*]
word const-announce
    let e:Entry in
        e.flags@ 0x40000 band if ret end
        e.flags@ 0x40000 bor e.flags!
        ev-quiet? if ret end
        e 0 e publish-events
    end
end

# The events of a definition registered, the name's
# selected definition before and after.
[*, entry:Entry, prev:Entry | cur:Entry] -> [*]
word publish-events
    let e:Entry prev:Entry cur in
        # (l2s's own syscall, the first entry, is a form of the parser: no
        # candidate here)
        prev dict == if 0 prev! end
        e.seen@
        cur dict == if e cur! 1 e.seen! end
        let sel0 in
        begin
            wce-k wce-a @ !
            wce-a @ if
                map-make
                let pl in
                    pl "duration_ns" 0 0 map-sput
                    pl "kind" 1 wce-a @ wce-n @ ct-str map-sput
                    pl "name" 1 e.name@ e.name_len@ ct-str map-sput
                    pl "size_bytes" 0 0 map-sput
                    wce-a 0 !
                    "word.compile.end" pl ev-publish-own
                end
            end
            # (a definition ct-definition-predeclare-all registered ahead
            # stands for this one: not registered again)
            prev 0 != prev e != and if
                prev.flags@ 0x100000 band e.flags@ 0x100000 band not and if
                    prev.flags@ -1048577 band prev.flags!
                    break
                end
            end
            "definition.candidates.changed" ev-taken? if
            map-make
            let pl in
                pl "operation" 1 "register" ct-str map-sput
                pl "candidate" 11 e map-sput
                pl "candidate-before" 7 0 map-sput
                # (a word's record as its end registers it: compile-only
                # only by a modifier after it)
                wce-k @ if
                    e.flags@
                    let fl in
                        fl -5 band e.flags!
                        pl "candidate-after" 8 e def-record map-sput
                        fl e.flags!
                    end
                else
                    pl "candidate-after" 8 e def-record map-sput
                end
                pl "name" 1 e.name@ e.name_len@ ct-str map-sput
                prev if pl "previous-selected" 11 prev map-sput else pl "previous-selected" 7 0 map-sput end
                cur if pl "selected" 11 cur map-sput else pl "selected" 7 0 map-sput end
                "definition.candidates.changed" pl ev-publish-own
            end
            end
            prev cur != and-if "definition.selection.changed" ev-taken? end if
                map-make
                let pl in
                    pl "name" 1 e.name@ e.name_len@ ct-str map-sput
                    prev if pl "previous-handle" 11 prev map-sput else pl "previous-handle" 7 0 map-sput end
                    cur if pl "selected-handle" 11 cur map-sput else pl "selected-handle" 7 0 map-sput end
                    pl "cause" 1 "register" ct-str map-sput
                    "definition.selection.changed" pl ev-publish-own
                end
            end
            break
        again
        sel0 e.seen!
        end
    end
end

[* | e:Entry] -> [*]
word publish-sel
    let e:Entry in
        e.name@ e.name_len@ find-name
        let old:Entry in
            old 0 != if
                old e shadow-notice
            end
            old 0 != if
                old.prio@ e.prio@ > if
                    ret
                end
                0 old.seen!
            end
            1 e.seen!
        end
    end
end

# The definition's label.
[* | entry:Entry] -> [*]
word put-def-label
    let e:Entry in
        # (while the program is read: its ops begin, the label the first)
        rc-off @ not obuf @ code == and if
            e rc-begin
            on @ e.label!
            ret
        end
        opt-align @ if "    align 16" say end
        on @ e.label!
        e.name@ e.name_len@ put-name ":" say
        e 0 ssa-chk-enter
    end
end

# The labels of the definitions not seen: w_ becomes ? and a letter for
# each earlier definition of the name (? first: never a register's or an
# instruction's name, as Rax and Ret were).
[*] -> [*]
word rename-labels 0 rename-labels-from end

# Those of the definitions from entry i on (the library's eval: the
# text's).
[* | i:int] -> [*]
word rename-labels-from
    nwords @ swap - 0 max for
        dict nwords @ r@ - Entry.[]
        let e:Entry in
            # (a definition renamed by compile-time code: its label too)
            e.label@ 0 >= e.seen@ not e.flags@ 64 band or and if
                e.before@
                let k in
                    k 52 >= if
                        "too many definitions of a name" l2s-die
                    end
                    obuf @ e.label@ +
                    dup '?' u8!
                    1 + k 26 < if
                        k 'a' +
                    else
                        k 'A' + 26 -
                    end
                    u8!
                    # (its register entry, wr_NAME: ?r and the letter; a
                    # renamed definition's has its new name)
                    e ad-rec dup 0 != e.flags@ 64 band 0 == and if AsmDecl.wrat@ else drop -1 end
                    dup 0 >= if
                        obuf @ + dup '?' u8!
                        2 + k 26 < if k 'a' + else k 'A' + 26 - end u8!
                    else drop end
                end
            end
        end
    end
end
