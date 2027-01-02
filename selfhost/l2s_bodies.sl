# Of l2s.sl, the compiler: a runtime definition's body as a list of operations, which the
# code is written from once the whole program is read.

# A definition whose reading another interrupted (rc-stk): the ops made.
struct OpenCode
    field ops CodeOp*
    field count int
    field cap int
    field entry Entry*
    field places ptr        # its ops' places in the source (rc-ln)
end

var rc-ops:CodeOp               # the ops being made: their address,
var rc-n                        # count and capacity
var rc-cap
var rc-mark                     # where the text not in an op yet starts
var rc-cur                      # the definition being read (0: none)
var rc-defs:CodeOps             # the definitions' ops, and the table's
var rc-dcap                     # capacity (entries)
var rc-slots:CodeSlot           # the slots: their address, count and
var rc-ns                       # capacity
var rc-scap
var rc-stk:OpenCode             # the definitions whose reading another
var rc-sp                       # interrupted (OpenCode), how many
var rc-start                    # the top-level definition's text's start
var rc-off                      # the ops are not made (code written)
var rc-st                       # ops 7 to 15 made (a plain build)
var rc-mute                     # no ops made (an inline word's text read again)
var rc-sfx                      # the inline copy being written, plus 1 (0: none)
var slot-no                     # the number of the word whose code is written: its labels have it
var rc-inl                      # inline copies written so far in it
var rc-istk                     # the inline words being copied (64 at most),
var rc-isp                      # how many
var rc-ep:CodeOp                # the body being written: its ops,
var rc-en                       # their count,
var rc-ei                       # the op being written
var rc-dep                      # inline copies around it
var rc-info                     # what each :asm word's body is (by entry
var rc-icap                     # number, 8 bytes each), and the table's capacity

# A definition's text is being made into ops.
[*] -> [* | bool]
word rc? rc-cur @ 0 != and-if obuf @ code == end end

# Ops 7 to 15 are made.
[*] -> [* | bool]
word rc-st? rc? if rc-st @ else 0 end end

# A plain build (its words' code written from their ops).
[*] -> [* | bool]
word rc-plain?
    # (4, ct-program-call-lines', is taken from the ops' places here too)
    opt-debug @ opt-annot @ 3 band opt-rs @ or opt-ds @ or ssa-plain? not and or not
end

# In decimal, signed.
[* | n:int] -> [*]
word put-sdec
    dup 0 < if
        dup 0x8000000000000000 == if drop "-9223372036854775808" put ret end
        "-" put neg
    end
    put-dec
end

# An :asm body's line starts with a label (name:).
[*, addr:ptr | n:int] -> [* | bool]
word rc-label-line?
    trim-blanks
    let a n in
        0
        let i in
            while i n < and-if
                a i + u8@
                let c in c is_alnum? c '_' == or c '.' == or c '$' == or c '@' == or end
            end do
                1 i+!
            end
            i 0 > i n < and and-if a i + u8@ ':' == end
        end
    end
end

# Its :asm body is copied into its callers when small (no ret before its end,
# no label, nothing of rsp, no jump (out of the body: a tail jump's target
# would return past the caller), up to 8 lines but ret).
[* | entry:Entry] -> [* | bool]
word rc-asm-small?
    dup Entry.asmtext@ 0 == if drop 0 ret end
    Entry.asmtext@ str-text
    let a n in
        a n asm-returns-early? if 0 ret end
        a n + a 0
        let e p count in
            while p e < do
                p e line-end
                let q in
                    p q trim-span
                    let s t in
                        t s > and-if s t ret-line? not end if
                            s t s - rc-label-line? if 0 ret end
                            s u8@ is? ['j' | 'J'] if 0 ret end
                            s t has-rsp? if 0 ret end
                            1 count+!
                            count 8 > if 0 ret end
                        end
                    end
                    q 1 + p!
                end
            end
        end
        1
    end
end

# A call of the word (of its name once the program is read; of
# this one when that is compile-time code).
[* | entry:Entry] -> [*]
word rc-word
    let e:Entry in
        7 e.name@ e.name_len@ rc-put
        rc-mute @ not if rc-ops@ rc-n @ 1 - CodeOp.[] e CodeOp.z! end
    end
end

# entry, or 0: the word an op 7 calls.
[* | op:CodeOp] -> [* | entry:Entry]
word rc-callee
    # (most of the time: the entry it has is still the one seen of its name)
    dup CodeOp.z@ as Entry dup if
        dup Entry.seen@ if 2dup Entry.name@ swap CodeOp.x@ == if nip ret end end
    end
    drop
    dup CodeOp.x@ over CodeOp.y@ find-name
    let o:CodeOp e in
        e if
            e Entry.flags@ 4 band e Entry.kind@ is? [1 | 4 | 5 | 6] or
            o.z@ 0 != and if o.z@ else e end
        else
            o.z@
        end
    end
end

# A copy of the name, kept (compile-time memory: a failed eval gives it back).
[*, addr:ptr | n:int] -> [*, addr:ptr | n:int]
word rc-name
    let a n in
        n 1 max ct-alloc dup a n memmove n
    end
end

# An op at the end of the list.
[*, kind:int, a:any | b:any] -> [*]
word rc-add
    rc-mute @ if drop drop drop ret end
    rc-n @ rc-cap @ >= if
        rc-cap rc-cap @ 2 * !
        rc-ops rc-ops@ rc-cap @ CodeOp.size * hrealloc !
        opt-cfg @ if rc-ln rc-ln @ rc-cap @ 8 * hrealloc ! end
    end
    opt-cfg @ if rc-ln @ rc-n @ 8 * + opt-ov @ tc-checks? or opt-annot @ 12 band or if ov-place else cfg-place end cfg-mark @ bor ! end
    rc-ops@ rc-n @ CodeOp.[]
    let k a b p:CodeOp in
        k p.kind! a p.x! b p.y! 0 p.z!
    end
    rc-n rc-n @ 1 + !
end

# The text written since the last op, an op of its own.
[*] -> [*]
word rc-flush
    rc-mute @ if rc-mark on @ ! ret end
    on @ rc-mark @ < if rc-mark on @ ! end
    on @ rc-mark @ > if
        0 rc-mark @ on @ rc-mark @ - rc-add
        rc-mark on @ !
    end
end

# An op after the text before it.
[*, kind:int, a:any | b:any] -> [*]
word rc-put
    let k a b in
        rc-flush
        k a b rc-add
        # (a call in a match's guard: no pattern of the peephole's takes it: a
        # guard is its match's, not the definition's ops)
        k 7 == rc-fence @ 0 != and if 0 on @ 0 rc-add end
    end
end

var rc-fence                    # a match's guard being read (see rc-put)

# op, or 0: the last op, when no text follows it.
[*] -> [* | op:CodeOp]
word rc-last
    rc-flush
    rc-n @ 0 == if 0 ret end
    rc-ops@ rc-n @ 1 - CodeOp.[]
end

# With those names, a call of a word that does not return stays a call
# where a jump would do: the word it is in is on the stack, for a throw's
# report and a backtrace.
[* | entry:Entry] -> [* | bool]
word rc-kept-call?
    debug-names? if Entry.flags@ 0x800000000 band 0 != else drop 0 end
end

global ov-in            # the inline word whose body is read in the caller (0: none)
global ov-own           # by entry number, the definition a q( ... )'s word is written in

# The definition the q( ... )'s word is written in (0: no such word).
[* | entry:Entry] -> [* | entry:Entry]
word ov-outer
    ov-own @ 0 == if drop 0 ret end
    entry-no 8 * ov-own @ + @
end

# Which of the words checked the entry is (0: none): the stdlib's.
[* | entry:Entry] -> [* | k:int]
word ov-word
    let e:Entry in
        e 0 == if 0 ret end
        e.flags@ 16 band 0 == if 0 ret end
        e known-name
        match
            ["+"] => 1 ["-"] => 2 ["*"] => 3 ["neg"] => 4 ["abs"] => 5
            ["inc"] => 6 ["dec"] => 7 ["shl"] => 8 ["sal"] => 9 ["+!"] => 10
            [_] => 0
        end
    end
end

# The definition is marked `wrapping`, or is a quotation in one that is.
[* | entry:Entry] -> [* | bool]
word ov-wraps?
    begin
        dup 0 == if drop 0 ret end
        # (the modifier's flag)
        dup Entry.flags@ 0x2000000000000 band if drop 1 ret end
        ov-outer
    again
end

# An op's place (cfg-place), for an expansion's the line of its call: that
# of the first text under it which is a file's (the options that read the
# places too keep theirs).  (ct-program-call-lines' places are these.)
[*] -> [* | place:any]
word ov-place
    cfg-at @ opt-cov @ or opt-annot @ 3 band or opt-pgo @ or opt-irrep @ 4 band or if cfg-place ret end
    tok @ addr-file if cfg-place ret end
    mdepth @ 0x7fffffffffff band as InputFrame
    let m:InputFrame in
        while m do
            m.cur@ addr-file
            let f in
                f if m.line@ 47 shl f bor ret end
            end
            m.depth@ 0x7fffffffffff band as InputFrame m!
        end
    end
    cfg-place
end

# The line of :asm text jumps to a site's report.
[*, start:ptr | end:ptr] -> [* | bool]
word ov-jump? over - "L2OV_" has-text? end

# The program checks itself (--check-threads).
[*] -> [* | bool]
word tc-checks? opt-tc @ 1 == end

# Where --debug, --check-rstack, --check-dstack and --annotate-asm copied an
# inline word as its call was read.  A plain build copies it once the program is
# read, so a definition of the name that comes later, or one of a higher
# priority, is the one copied; these copies are put right then (ic-apply).
struct InlineCopy
    field host ptr              # the definition it is in (0: done with)
    field word ptr              # the word copied
    field from int              # its first op, and where in the parse's output
    field from_at int           # its text starts (an op's text may start before)
    field to int                # the op after it, and where its text ends
    field to_at int
end

global ic-tab:InlineCopy
global ic-n
global ic-op:CodeOp     # ic-final's op

# A copy of the word was just made, from op `from` and the output's `at` on.
[*, entry:Entry, from:int | at:int] -> [*]
word ic-note
    ic-tab@ 0 == if "ic-tab" grow-table ic-tab! end
    ic-tab@ ic-n @ InlineCopy.[]
    let e from at c:InlineCopy in
        rc-cur @ c.host!  e c.word!  from c.from!  at c.from_at!  rc-n @ c.to!  on @ c.to_at!
    end
    1 ic-n+!
end

# The definition's ops begin, with its label.
[* | entry:Entry] -> [*]
word rc-begin
    let e in
        rc-cur @ if
            rc-flush
            5 e 0 rc-add
            rc-stk@ 0 == if rc-stk 64 OpenCode.size * halloc ! end
            rc-sp @ 64 >= if "definitions read inside definitions nested too deep" die end
            rc-stk@ rc-sp @ OpenCode.[]
            let s:OpenCode in
                rc-ops@ s.ops! rc-n @ s.count! rc-cap @ s.cap! rc-cur @ s.entry! rc-ln @ s.places!
            end
            rc-sp rc-sp @ 1 + !
        else
            rc-start on @ !
            rc-st rc-plain? !
        end
        rc-ops 256 CodeOp.size * halloc ! rc-n 0 ! rc-cap 256 !
        opt-cfg @ if rc-ln 256 8 * halloc ! end
        rc-cur e !
        rc-mark on @ !
        4 e 0 rc-add
    end
end

# Where the definition's ops are kept.
[* | entry:Entry] -> [* | rec:CodeOps]
word rc-rec
    dict - Entry.size /
    let i in
        i rc-dcap @ >= if
            i 1024 + rc-dcap @ 2 * max
            let c in
                rc-defs rc-defs@ c CodeOps.size * hrealloc !
                rc-defs@ rc-dcap @ CodeOps.[] c rc-dcap @ - CodeOps.size * 0 fill-bytes
                rc-dcap c !
            end
        end
        rc-defs@ i CodeOps.[]
    end
end

# The definition's ops end (its text written).
[*] -> [*]
word rc-end
    rc? not if ret end
    rc-flush
    # (as many as there are: most definitions have few)
    rc-n @ rc-cap @ < if rc-ops rc-ops@ rc-n @ CodeOp.size * hrealloc ! end
    rc-cur @ rc-rec
    let r:CodeOps in
        r.at@ if r.at@ hfree end
        rc-ops@ r.at! rc-n @ r.count!
    end
    opt-cfg @ if rc-cur @ rc-dl-slot rc-ln @ ! end
    rc-sp @ if
        rc-sp rc-sp @ 1 - !
        rc-stk@ rc-sp @ OpenCode.[]
        let s:OpenCode in
            rc-ops s.ops@ ! rc-n s.count@ ! rc-cap s.cap@ ! rc-cur s.entry@ ! rc-ln s.places@ !
        end
        rc-mark on @ !
    else
        rc-ns @ rc-scap @ >= if
            rc-scap rc-scap @ 2 * 256 max !
            rc-slots rc-slots@ rc-scap @ CodeSlot.size * hrealloc !
        end
        rc-slots@ rc-ns @ CodeSlot.[]
        let s:CodeSlot in
            rc-start @ s.start! on @ s.end! rc-cur @ s.entry!
        end
        rc-ns rc-ns @ 1 + !
        rc-cur 0 !
    end
end

# The definition's ops made final for its reads of loop indexes (see
# li-read): a read's offset (op 28's fourth cell: the cells from r13 to its
# loop's counter) its depth from the loop and a cell for each loop
# between that keeps N; a break out of a loop that keeps N drops both
# cells (op 27); a drop of the outer loops' counters (op 29) their cells.
[*] -> [*]
word li-resolve
    li-used @ not if ret end
    rc-n @ 1 max 8 * halloc 0
    let stk sp in
        0
        let i in
            while i rc-n @ < do
                rc-ops@ i CodeOp.[]
                let o:CodeOp in
                    o.kind@
                    let k in
                        k is? [11 | 30] if stk sp 8 * + o.x@ ! 1 sp+! end
                        k is? [12 | 31] sp 0 > and if -1 sp+! end
                        k 13 == sp 0 > and if
                            stk sp 1 - 8 * + @ li-marked? if 27 o.kind! end
                        end
                        k 28 == if o stk sp li-resolve-read end
                        k 29 == if
                            o.x@ sp min 0
                            let nk c in
                                nk for stk r@ 1 - 8 * + @ li-marked? if 1 c+! end end
                                c o.y+!
                            end
                        end
                    end
                end
                1 i+!
            end
        end
        stk hfree
    end
end

# A read's offset: its depth from its loop's counter, and a cell for each
# loop that keeps N between (the loops open at it on stk, sp of them).
[*, op:CodeOp, stk:ptr | sp:int] -> [*]
word li-resolve-read
    let o:CodeOp stk sp in
        o.x@ sp
        let off j in
            begin
                j 0 == if break end
                -1 j+!
                stk j 8 * + @ o.y@ == if break end
                stk j 8 * + @ li-marked? if 1 off+! end
            again
            off o.z!
        end
    end
end

# The definition taken back (its text dropped from the output):
# not in the program's code.
[* | entry:Entry] -> [*]
word rc-drop
    let e in
        rc-cur @ if
            rc-last dup and-if dup CodeOp.kind@ 5 == over CodeOp.x@ e == and end if
                drop rc-n rc-n @ 1 - !
            else
                drop
            end
            rc-mark @ on @ > if rc-mark on @ ! end
        else
            rc-ns @ 0 > if
                rc-slots@ rc-ns @ 1 - CodeSlot.[] CodeSlot.entry@ e == if rc-ns rc-ns @ 1 - ! end
            end
        end
    end
end

# Its ops' text is an earlier eval's (libl2s): the code buffer holds
# another text there now, so it is not copied.
[* | entry:Entry] -> [* | bool]
word rc-stale-text?
    dup dict - Entry.size / text-floor @ >= if drop 0 ret end
    rc-rec dup CodeOps.at@ swap CodeOps.count@
    let p n in
        n for
            p r@ 1 - CodeOp.[]
            let o:CodeOp in
                o.kind@ 0 == o.y@ 0 > and if 1 ret end
            end
        end
        0
    end
end

# An inline word copied from its ops: they are made, and
# have no text naming a label (which a copy would repeat).
[* | entry:Entry] -> [* | bool]
word rc-inline-ok?
    dup Entry.kind@ 2 != if drop 0 ret end
    dup rc-stale-text? if drop 0 ret end
    rc-rec dup CodeOps.at@ swap CodeOps.count@
    let p n in
        n 0 == if 0 ret end
        n for
            p r@ 1 - CodeOp.[]
            let o:CodeOp in
                o.kind@ 5 == if 0 ret end
                o.kind@ 0 == if
                    code o.x@ + o.y@ "L_" has-text? if 0 ret end
                end
            end
        end
        1
    end
end

# The op made last is a construct's own label, jump or branch (a
# list's, a match guard's), not one the stack cache models.
[*] -> [*]
word rc-internal
    rc-st? rc-mute @ not and if rc-ops@ rc-n @ 1 - CodeOp.[] 1 CodeOp.z! end
end

# A word (kind 0), or an inline word compile-time code's flags made one.
[* | entry:Entry] -> [* | bool]
word rc-word-kind?
    dup Entry.kind@ dup 0 == if 2drop 1 ret end
    2 == swap Entry.flags@ 0x10000000000 band 0 != and
end

# The integer pushed last is the code written last: taken back (a
# variadic C function's count of extra arguments).
[*] -> [* | bool]
word lit-taken?
    rc? rc-mute @ and if 1 ret end
    rc? if
        rc-last dup and-if dup CodeOp.kind@ 3 == end if
            drop rc-n rc-n @ 1 - ! 1
            ret
        end
        # (--debug's or --annotate-asm's text since: kept, in its place)
        dup if
            dup CodeOp.kind@ 0 == rc-n @ 2 >= and if
                dup 32 - @ 3 == if
                    dup CodeOp.x@ obuf @ + over CodeOp.y@ marks-only? if
                        dup 32 - over 32 memmove
                        opt-cfg @ if rc-ln @ rc-n @ 1 - 8 * + dup 8 - swap @ ! end
                        drop rc-n rc-n @ 1 - ! 1 ret
                    end
                end
            end
        end
        drop 0
        ret
    end
    on @ lit-end @ != if
        # (--debug's, --annotate-asm's or coverage's lines since: kept,
        # in its place)
        lit-end @ 0 > on @ lit-end @ > and and-if obuf @ lit-end @ + on @ lit-end @ - marks-only? end if
            obuf @ lit-at @ + obuf @ lit-end @ + on @ lit-end @ - memmove
            on lit-at @ on @ lit-end @ - + !
            1 ret
        end
        0 ret
    end
    on lit-at @ !
    1
end

# The text there starts with a line of the points' code (up to its %).
[*, addr:ptr | n:int] -> [* | bool]
word point-line?
    pt-code @ str-text
    let a n p m in
        while m 0 > do
            4 p+! -4 m+!
            0 while dup p + u8@ dup '%' != swap '\n' != and do 1 + end
            let k in n k >= if a k p k s= if 1 ret end end end
            p m '\n' index_of_byte 1 + let k in k p+! m k - m! end
        end
    end
    0
end

# The lines are --debug's %line, comments or coverage's marks, no code.
[*, addr:ptr | n:int] -> [* | bool]
word marks-only?
    let a n in
        while n 0 > do
            # (a line, its leading spaces skipped)
            while n 0 > and-if a u8@ 32 == end do 1 a+! -1 n+! end
            n 0 > if
                a u8@ '\n' == a u8@ ';' == or
                n 5 >= and-if a 5 "%line" s= end or
                pt-code @ and-if a n point-line? end or
                not if 0 ret end
            end
            while n 0 > and-if a u8@ '\n' != end do 1 a+! -1 n+! end
            n 0 > if 1 a+! -1 n+! end
        end
        1
    end
end

# Where the places of the definition's ops are kept.
[* | entry:Entry] -> [* | addr:ptr]
word rc-dl-slot
    dict - Entry.size /
    let i in
        i rc-dlcap @ >= if
            i 1024 + rc-dlcap @ 2 * max
            let c in
                rc-dl rc-dl @ c 8 * hrealloc !
                rc-dl @ rc-dlcap @ 8 * + c rc-dlcap @ - 8 * 0 fill-bytes
                rc-dlcap c !
            end
        end
        rc-dl @ i 8 * +
    end
end

# The ops made from now on are that in the graph (the text so far an op of its
# own).
[* | mark:any] -> [*]
word cfg-mark!
    opt-cfg @ rc-st? and rc-mute @ 0 == and if rc-flush cfg-mark swap ! else drop end
end

# The place of the token read (an expansion's: its origin's).
[*] -> [* | place:any]
word cfg-place
    cfg-at @ dup if ret end drop
    tok-place
    let l c f in l 47 shl f bor end
end

var rc-ln
var rc-wl
var rc-ol
var rc-lln                      # past the op a pass copied last (its ops made: that op's place)
var rc-dl
var rc-dlcap
var rc-cpl                      # the place of the op rc-out copies (-1: none)
var cfg-at                      # the place the ops made now have (0: the token's)
var cfg-mark                    # what the ops made now are in the graph (a place's low 3 bits):
                                # 0 themselves, 1 nothing (a match's tests and guards), 2 a
                                # match_select, 3 a match_leave, then the op

var rc-lcap                     # and the copy (by label, CopyLabel), capacity
var rc-lsfx:CopyLabel           # a label of an unrolled copy: the label it copies

# A label's name.
[* | n:int] -> [*]
word rc-lname
    dup rc-lcap @ < if
        rc-lsfx@ over CopyLabel.[] dup CopyLabel.of@ if
            let n r:CopyLabel in
                r.of@ 1 - rc-lname "__unr" put r.loop@ put-dec "_" put r.copy@ put-dec
            end
            ret
        end
        drop
    end
    # (a plain build's labels named: L_KIND_N; ct-op-emit's as given)
    rc-st @ cel-n @ 0 > and if
        dup 0 cl-name dup if rot drop put ret end drop drop
    end
    rc-st @ if
        dup pv-lmc @ < if
            # (a list's copy loop: L_list_N_copy_loop and _copy_done)
            dup 8 * pv-lm @ + @
            dup 32 shr 13 - 2 u< if
                nip
                "L_list_" put dup 0xffffffff band put-dec
                32 shr 13 == if "_copy_loop" else "_copy_done" end put
                ret
            end
            32 shr
            dup if "L_" put pv-prefix put "_" put dup put-dec label-renamed? if "_b" put end ret end
            drop
        end
    end
    "L_" put put-dec
end

# The names: an id each, from 1.
[*] -> [*, ptr | int]
word rc-names
    "dup drop swap over nip 2dup 2drop 2swap rot -rot inc dec neg bitnot bnot abs tuck + * == != band bor bxor and or min max - / % shl shr not sar >r r> r@ rdrop rswap rpick 2>r 2r> 2rdrop rover jmp call ret < <= > >= "
end

global rc-nameh     # the names by rc-name-hash: 256 cells, the id of the first of
                    # each (0: none), then by id its text and the next one's id

# Of a name of 1 byte or more.
[*, addr:ptr | n:int] -> [* | h:int]
word rc-name-hash
    let a n in a u8@ 5 * a n 1 - + u8@ 3 * + a n 1 shr + u8@ + n 7 * + 255 band end
end

# rc-nameh made.
[*] -> [*]
word rc-names-index
    256 32 * zero-pages
    rc-names 1
    let t:ptr s l id in
        while l 0 > do
            0
            let k in
                while s k + u8@ ' ' != do 1 k+! end
                t 2048 + id 24 * +
                let r in
                    r s ! r 8 + k !
                    # (the first of a name given twice is its id)
                    s k rc-name-hash 8 * t +
                    let c in
                        begin
                            c @ 0 == if c id ! break end
                            t 2048 + c @ 24 * + 16 + c!
                        again
                    end
                end
                k 1 + s+! l k - 1 - l! 1 id+!
            end
        end
        t rc-nameh!
    end
end

# id, or 0.
[*, addr:ptr | n:int] -> [* | id:int]
word rc-name-id
    rc-nameh @ 0 == if rc-names-index end
    let a n in
        n 0 <= if 0 ret end
        rc-nameh @ a n rc-name-hash 8 * + @
        while dup do
            dup 24 * 2048 + rc-nameh @ +
            let r in
                r @ r 8 + @ a n s= if ret end
                drop r 16 + @
            end
        end
    end
end

# ---- The checks a word's code starts and ends with (--check-rstack, --check-dstack) -

# The checks at a word's start and its returns.

# A word's checks on entry (its label written; kw-addr is where
# its name is in the source).
[* | entry:Entry] -> [*]
word checks-enter
    let e:Entry in
        e.name@ e.name_len@ "_start" s= if
            ret
        end
        # (-O3's: written with its code, see ssa-chk-enter)
        ssa-chk? rc? and if ret end
        # (--debug: the checks belong to the body's first line: a debugger's
        # breakpoint on the word stops in its source)
        opt-debug @ opt-rs @ opt-ds @ or and obuf @ code == and file@ 0 != and if
            lex-keep
            let st in
                token
                dw-start
                st lex-back
            end
        end
        opt-rs @ if
            # (an R: effect written with `...`: not known, not checked)
            e fx-rdecl
            fx-rok @ fx-rkn @ not and not if
                rs-net fx-rok @ if fx-rout @ fx-rin @ - else 0 end !
                rs-at on @ !
                "    push r13" put
                # (what its R: effect leaves, or takes, the return stack
                # expected at its returns: r13 is lower by what it leaves;
                # without one, room for an R: effect declared after the
                # code, see rsw-patch)
                rs-net @ 0 > if nl "    sub qword [rsp], " put rs-net @ 8 * put-dec end
                rs-net @ 0 < if nl "    add qword [rsp], " put 0 rs-net @ - 8 * put-dec end
                rs-net @ 0 == if " ;" put 27 for 32 emit end end
                nl
                rs-on 1 !
                rs-lab new-label !
            end
        end
        opt-ds @ if
            last-entry@ lw-rec Def.effect@ ef-ready dup if Effect.needs@ end
            dup 0 > if
                "    lea rax, [r12 + " put 8 * 1 - put-dec "]" say
            else
                drop "    lea rax, [r12 - 1]" say
            end
            "    lea rcx, [rel dstack_top]" say
            "    sub rax, rcx" say
            # (the program's data stack's size, defined after the code;
            # compile-time code's its own)
            "    cmp rax, " put
            obuf @ code == if opt-dsz @ dup 0 == if drop 65536 end else 8388608 end put-dec nl
            ds-lab new-label !
            "    jb L2DS" put ds-lab @ put-dec nl
            ds-on 1 !
        end
    end
end

# The end of the output's line at pos: its newline, or the text's end.
[* | pos:int] -> [* | end:int]
word tl-eol
    begin
        dup on @ >= if ret end
        obuf @ over + u8@ '\n' == if ret end
        1 +
    again
end

# Past the blanks at pos, on its line.
[* | pos:int] -> [* | pos:int]
word tl-skip
    begin
        dup on @ >= if ret end
        obuf @ over + u8@ is? [' ' | 9] not if ret end
        1 +
    again
end

# Where the output's text from from has the line `NAME:` (the name at
# addr): the start of the line after it, or -1.
[*, from:int, addr:ptr | n:int] -> [* | pos:int]
word tl-label
    let from a n in
        from
        begin
            dup on @ >= if drop -1 ret end
            dup tl-skip over tl-eol
            let p e in
                e p - n 1 + == if
                    obuf @ p + n a n s= obuf @ p + n + u8@ ':' == and if
                        drop e 1 + ret
                    end
                end
                drop e 1 +
            end
        again
    end
end

# Whether the word's code from pos (a line's start; the word's text from
# from) returns before it does anything: labels, %line lines and comments,
# then its end or a ret, through jumps to its labels (a call right before it
# is in tail position).
[*, from:int | pos:int] -> [* | bool]
word tl-tail?
    0 let from pos hops in
        begin
            pos on @ >= if 1 ret end
            pos tl-skip pos tl-eol
            let p e in
                e p - obuf @ p +
                let n a in
                    n 3 == if a 3 "ret" s= if 1 ret end end
                    n 4 > and-if a 4 "jmp " s= end if
                        hops 64 > if 0 ret end
                        1 hops+!
                        from a 4 + n 4 - tl-label
                        dup 0 < if drop 0 ret end
                        pos!
                    else
                        n 0 == or-if a u8@ is? ['%' | ';'] end
                        n 0 > if a n + 1 - u8@ ':' == or end
                        not if 0 ret end
                        e 1 + pos!
                    end
                end
            end
        again
    end
end

# A word's code in a build not plain (its text in the output from from,
# written from its ops): a call of a word in tail position a jump (a return
# that checks the return stack is no tail position; not under --leak-check,
# whose report names the words on the way, nor --annot, nor with
# ct-program-call-lines).
[* | from:int] -> [*]
word tail-jumps
    opt-leak @ opt-annot @ 7 band or opt-prof @ 2 band or if drop ret end
    let from in
        from
        let pos in
            while pos on @ < do
                pos tl-eol pos tl-skip
                let e p in
                    e p - 7 > and-if obuf @ p + 7 "call w_" s= end if
                        from e 1 + tl-tail? if
                            "jmp " drop obuf @ p + 4 copy-bytes
                        end
                    end
                    e 1 + pos!
                end
            end
        end
    end
end

# A return from the word (with --check-rstack, its return stack checked).
[*] -> [*]
word checks-ret
    rs-on @ 1 == if
        "    cmp r13, [rsp]" say
        "    jne L2RS" put rs-lab @ put-dec nl
        "    lea rsp, [rsp + 8]" say
    end
end

# The code of a word with a return stack check (rsw-tab).
struct RstackCode
    field entry Entry*      # (0: its checks are comments)
    field buf ptr           # the output it is in
    field at int            # its start and end there
    field end int
end

# The word's code (from rs-at to here) noted as one with a return stack
# check.
[* | entry:Entry] -> [*]
word rsw-add
    rsw-n @ rsw-cap @ >= if
        rsw-cap @ 2 * 64 max
        let c in rsw-tab rsw-tab@ c RstackCode.size * hrealloc ! rsw-cap c ! end
    end
    rsw-tab@ rsw-n @ RstackCode.[]
    let e r:RstackCode in
        e r.entry! obuf @ r.buf! rs-at @ r.at! on @ r.end!
        rsw-n rsw-n @ 1 + !
    end
end

# After the word: where its failed checks go.
[* | entry:Entry] -> [*]
word checks-leave
    let e in
        rs-on @ 1 == rs-net @ 0 == and obuf @ code == and if e rsw-add end
        rs-on @ if
            "L2RS" put rs-lab @ put-dec ":" say
            "    call __rstack_fail" say
            e put-name-db
            rs-on 0 ! rs-used 1 !
        end
        ds-on @ if
            "L2DS" put ds-lab @ put-dec ":" say
            "    call __l2_dstack_fail" say
            e put-name-db
            ds-on 0 !
        end
    end
end

# An R: effect declared after the word's code was written (l2s writes as it
# reads): the adjustment it makes written in the room its prologue has; one
# that is not known makes the prologue and the checks at its returns
# comments.
[*, entry:Entry, net:int | known:bool] -> [*]
word rsw-patch
    let e net known in
        rsw-n @ for
            rsw-tab@ rsw-n @ r@ - RstackCode.[]
            let r:RstackCode in
                r.entry@ e == if
                    r.buf@ r.at@ r.end@
                    let b p stop in
                        # (the room written again: an effect declared again
                        # replaces the one before)
                        known if
                            obuf @ on @
                            let ob o in
                                obuf b ! on p 12 + !
                                net 0 > if "\n    sub qword [rsp], " put net 8 * put-dec end
                                net 0 < if "\n    add qword [rsp], " put 0 net - 8 * put-dec end
                                net 0 == if " ;" put end
                                while on @ p 41 + < do 32 emit end
                                obuf ob ! on o !
                            end
                        else
                            # ("    push r13")
                            b p + u8@ 32 == if b p + ';' u8! end
                            while p stop < do
                                stop p - 18 >= and-if b p + 18 "    cmp r13, [rsp]" s= end if
                                    # (the cmp, the jne and the lea after it)
                                    3 for
                                        b p + ';' u8!
                                        while p stop < and-if b p + u8@ '\n' != end do 1 p+! end
                                        1 p+!
                                    end
                                else
                                    while p stop < and-if b p + u8@ '\n' != end do 1 p+! end
                                    1 p+!
                                end
                            end
                        end
                    end
                    known not if 0 r.entry! end
                end
            end
        end
    end
end

# "db" the name's bytes and 10.
[* | entry:Entry] -> [*]
word put-name-db
    "    db " put
    dup Entry.name@ swap Entry.name_len@
    let a n in
        n for
            a n + r@ - u8@ put-dec "," put
        end
    end
    "10" say
end

# The SSA form writes definitions' code: at -O3 of an optimized plain
# build (not -O0, --no-peephole, --no-auto-inline or the debug build)
# each, without an -O and at -O2 those hot-plan chose.
[*] -> [* | bool]
word ssa-on?
    opt-o3 @ not if hot-tab @ 0 != ret end
    opt-o0 @ opt-noai @ or if 0 ret end
    opt-nopass @ 2 band if 0 ret end
    opt-debug @ if 0 ret end
    rc-plain?
end

# The default level (no -O given) or -O2 of a program's plain build: not with an
# option that checks, traces or measures the words as they are written, nor
# the library's eval.
[*] -> [* | bool]
word hot-build?
    opt-o2 @ not if opt-olev @ hot-off @ or if 0 ret end end
    opt-o3 @ opt-nopass @ or opt-noai @ or opt-debug @ or if 0 ret end
    opt-cov @ opt-prof @ or opt-leak @ or opt-annot @ or opt-rs @ or opt-ds @ or if 0 ret end
    opt-ch @ opt-ov @ or opt-nofx @ or opt-ir @ or opt-cfg @ or if 0 ret end
    rc-from @ text-floor @ or if 0 ret end
    rc-plain?
end
