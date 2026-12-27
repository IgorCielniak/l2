# -W memory: memory that is never freed, freed twice or used after it was freed.
#
# Each definition's ops are followed on all their paths (after the kinds, with
# what the stack check says of each op).  A value is a number, the address of a
# local, or a SITE's memory: made by a call here, an input's, or what a cell of
# one of those holds.  What a word does with its inputs and where its results come from is
# its fact, found before the words that call it; `own` in its effect comment
# says it too.  Told is only what is certain: memory that was stored somewhere
# or given to a word that keeps it is nobody's here any more.

global mz-on                # -W memory: 1, =all: 2, =marks: 4 (the marks in the comments checked)

# What a value is: the tag in its low 3 bits (3 of its uses in bit 3), a site or a
# local's frame in bits 8 to 31, an offset, a slot or a number above.
const MV_NONE 0
const MV_NUM 1              # a number (from bit 8 on); MV_NUM alone is 0
const MV_SOME 2             # a number not known
const MV_LOCAL 3            # a local's address
const MV_MEM 4              # an address in a site's memory
const MV_NONZERO 5          # a flag: the site's memory is there (bit 3: is not there)
const MV_ERR 6              # an error: negative when the site's memory is not there
const MV_WORDS 7            # an address in a word's own buffer (tmp), the call's op + 1 above
const MV_NO_OFF -2147483648 # an offset not known
const MV_TEXT 17592186044416 # (from this number on: a string literal, its op + this)

# The states a site can be in, one bit each: on the paths that meet here.
const MS_LIVE 1
const MS_FREED 2
const MS_GIVEN 4            # stored, given away, or never this word's
const MS_NONE 8             # there is no memory (0)

# What a word does with an input, the strongest of it.
const MU_NONE 0
const MU_READ 1
const MU_WRITE 2
const MU_KEEP 3
const MU_FREE 4

# Where a site's memory comes from.
const MB_MADE 1             # a: the op, b: the call's output
const MB_INPUT 2            # a: the input
const MB_HELD 3             # a: the site, b: the offset of the cell that has it

struct MemSite
    field kind int
    field a int
    field b int
    field freed int         # the line it is freed on (0: nowhere)
end

# What a word leaves.
const MO_NONE 0
const MO_SOME 1             # a number
const MO_NEW 2              # new memory
const MO_INPUT 3            # input i, at offset off (or MV_NO_OFF)
const MO_HELD 4             # what the cell at offset off of input i has, + plus
const MO_NUM 5              # (a return's only: the number i)
const MO_FLAG 6             # (a return's only: output i is there)
const MO_ERR 7              # (a return's only: negative when output i is not)
const MO_WORDS 8            # a word's own buffer

struct MemOut
    field kind int
    field i int
    field off int
    field plus int          # (a return's MO_NEW: not 0 when it may be nothing)
end

struct MemFact
    field known flag
    field nin int
    field nout int
    field ins ptr           # a cell each (MU_...)
    field outs MemOut*
    field held ptr          # the cells of inputs freed with it: input and offset
    field nheld int
    field tells ptr         # flags and errors that tell of a result: three cells (the
    field ntells int        # output, the result's, MV_NONZERO or MV_ERR)
    field code int          # a word the walk knows (MC_...)
    field ends flag         # it does not return
    field walked flag
    field own_in int        # what its effect says (mz-read-effect), bit i for cell i:
    field own_out int       # own at an input or output, tmp at an output,
    field tmp_out int
    field flag_out int      # a flag that says that it worked, an error;
    field err_out int
    field back int*         # each output's input whose memory it is again (-1: none), or 0
    field got_new int       # what its code shows: the outputs that are new memory, and
    field got_old int       # those that are an input's; the inputs that are freed, and
    field got_free int      # those that are only used
    field got_used int
    field callers MemCall*
    field addressed flag    # its address is taken
    field why int           # it was not followed (MZ_BIG ...), or 0
    field why_at LogOp*     # (MZ_PLACE: at this op)
    field noted flag        # its calls were noted (mz-note-calls)
    field few int           # 1: it runs a limited number of times, 2: it does not, 3: being asked
end

struct MemCall
    field by Entry*
    field loops int         # from in a loop: its rounds (see mz-loop)
    field next MemCall*
end

# The state before an op.
struct MemState
    field nstk int
    field nrs int
    field nfr int
    field ncells int        # the locals' cells
    field cells ptr         # the stack, the return stack, the locals, the frames' starts
    field sites ptr         # a byte each
    field nsites int
    field room int
end

# A message to be.
struct MemPlace
    field entry Entry*
    field what int
    field at LogOp*         # where it is told
    field op LogOp*         # the other op of the message (0: none)
    field freed int
    field whats int         # what was found, a bit each (MW_...)
    field held flag         # memory that op's held
    field rounds int        # how often that op runs (see mz-loop)
end

const MW_USE 1
const MW_TWICE 2
const MW_BACK 3             # freed memory is returned
const MW_ANEW 4             # a local set anew
const MW_ROUND 5
const MW_LEAK 6
const MW_WORDS 7            # a word's own buffer or a literal is freed (its site: the value)

const MZ_FEW 16             # so many rounds of a loop are not few
const MZ_MANY 255           # (a number that is not known)

const MZ_CELLS 4096         # the most of each a word may have
const MZ_SITES 8192

global mz-only              # kd-walk is for the check alone (a definition with a match: see fx-follow-ops)
global mz-tab               # a MemFact of each entry
global mz-tabn
global mz-none              # that of a word there is no definition of
global mz-roots             # the facts of the words that all others are made of (a smap)
global mz-stk               # the state being changed
global mz-nstk
global mz-rs
global mz-nrs
global mz-fr
global mz-ncells
global mz-fs                # where each frame starts
global mz-nfr
global mz-st                # each site's state (a byte)
global mz-site              # the sites
global mz-nsites
global mz-nosite            # one with nothing in it
global mz-args
global mz-res
global mz-mode              # what is done with each input
global mz-inst              # each op's MemState
global mz-exit              # the same, of its return
global mz-pend              # a byte an op: to be gone through
global mz-low               # the lowest that is
global mz-n                 # the ops
global mz-ops
global mz-pc
global mz-nin
global mz-bad               # the definition can't be followed
global mz-e
global mz-seen
global mz-tgt
global mz-sdep
global mz-end              # the depth at the definition's end
global mz-loop              # a byte an op: the rounds of the loops it is in (0: in none, MZ_MANY at the most)
global mz-rep               # the word's reports: what, site and op, three cells each
global mz-repn
global mz-repcap
global mz-pl
global mz-pln
global mz-plcap

# ---- Values

#mv-tag [* | v] -> [* | tag]
inline word mv-tag 7 band end

#mv-site [* | v] -> [* | site]
inline word mv-site 8 shr 0xffffff band end

#mv-off [* | v] -> [* | off]
inline word mv-off 32 sar end

#mv-mem? [* | v] -> [* | flag]
inline word mv-mem? 7 band MV_MEM == end

#mv-num [* | n] -> [* | v]
word mv-num
    let n in n 48 sar dup 0 == swap -1 == or if n 8 shl MV_NUM bor else MV_SOME end end
end

#mv-mem [*, site | off] -> [* | v]
word mv-mem
    let s off in
        off -1000000000 < off 1000000000 > or if MV_NO_OFF off! end
        off 32 shl s 8 shl bor MV_MEM bor
    end
end

#mv-flag [*, site | when-none:flag] -> [* | v]
# A flag that says whether the site's memory is there.
word mv-flag if 8 else 0 end swap 8 shl bor MV_NONZERO bor end

#mv-moved [*, v | by] -> [* | v]
# The address v, by bytes on.
word mv-moved
    let v by in
        v mv-off MV_NO_OFF == by MV_NO_OFF == or if v mv-site MV_NO_OFF else v mv-site v mv-off by + end mv-mem
    end
end

#mv-number? [* | v] -> [* | flag]
inline word mv-number? 7 band dup MV_NUM == swap MV_SOME == or end

# ---- The state

# Why a word is not followed (mz-why-text).
const MZ_BIG 1
const MZ_DEPTH 2
const MZ_PATHS 3
const MZ_FRAME 4
const MZ_RSTACK 5
const MZ_NEW 6
const MZ_OP 7
const MZ_ROUNDS 8
const MZ_PLACE 9            # (these three: the stack check says no depths, see mz-not-walked)
const MZ_UNEVEN 10
const MZ_WRONG 11

#mz-fail [* | why:int] -> [*]
word mz-fail mz-bad @ if drop else mz-bad! end end

#mz-push [* | v] -> [*]
word mz-push
    mz-nstk @ MZ_CELLS >= if drop MZ_BIG mz-fail ret end
    let v in mz-stk @ mz-nstk @ 8 * + v ! end
    mz-nstk 1 +!
end

#mz-pop [*] -> [* | v]
word mz-pop
    mz-nstk @ 0 == if MZ_DEPTH mz-fail 0 ret end
    mz-nstk -1 +!
    mz-stk @ mz-nstk @ 8 * + @
end

#mz-top [* | i] -> [* | v]
# The value i below the top (0: there is none).
word mz-top
    let i in
        i mz-nstk @ >= if 0 ret end
        mz-stk @ mz-nstk @ 1 - i - 8 * + @
    end
end

#mz-state [* | site] -> [* | bits]
word mz-state
    let s in
        mz-st @ s + u8@ dup if ret end drop
        mz-site @ s MemSite.[] MemSite.kind@ MB_HELD == if MS_GIVEN else MS_NONE end
    end
end

#mz-state! [*, site | bits] -> [*]
word mz-state! let s bits in mz-st @ s + bits u8! end end

#mz-state+ [*, site | bits] -> [*]
word mz-state+ let s bits in s s mz-state bits bor mz-state! end end

#mz-site-of [*, kind, a | b] -> [* | site]
# The site's number.
word mz-site-of
    let k a b in
        mz-nsites @ for i in
            mz-site @ i MemSite.[] let s:MemSite in
                s.a@ a == if s.kind@ k == s.b@ b == and if i ret end end
            end
        end
        mz-nsites @ MZ_SITES >= if MZ_BIG mz-fail 0 ret end
        mz-site @ mz-nsites @ MemSite.[] let s:MemSite in k s.kind! a s.a! b s.b! 0 s.freed! end
        mz-st @ mz-nsites @ + 0 u8!
        mz-nsites @ mz-nsites 1 +!
    end
end

#mz-kind [* | site] -> [* | kind]
word mz-kind mz-site @ swap MemSite.[] MemSite.kind@ end

#mz-base [* | site] -> [* | site]
# The site whose cell holds it, or it itself.
word mz-base
    let s in mz-site @ s MemSite.[] let r:MemSite in r.kind@ MB_HELD == if r.a@ else s end end end
end

#mz-of? [*, site | of] -> [* | flag]
# The site is `of`, or held in it.
word mz-of? let s of in s of == s mz-base of == or end end

#mz-forget-in [*, cells, n, site | mode] -> [*]
word mz-forget-in
    let p n s m in
        n for i in
            p i 8 * + let q in
                q @ mv-mem? if q @ mv-site s m mz-gone? if q 0 ! end end
            end
        end
    end
end

#mz-gone? [*, site, of | off] -> [* | flag]
# The site is one that a change of the memory `of` at off makes not known (off
# MV_NO_OFF: anywhere in it; 1 << 40: and it itself).
word mz-gone?
    let s of off in
        mz-site @ s MemSite.[] let r:MemSite in
            r.kind@ MB_HELD == r.a@ of == and if off MV_NO_OFF == off 0x10000000000 == or r.b@ off == or ret end
            s of == off 0x10000000000 == and
        end
    end
end

#mz-forget [*, site | off] -> [*]
# What is held in the site at off is not known any more (see mz-gone?).
word mz-forget
    let s off in
        mz-stk @ mz-nstk @ s off mz-forget-in
        mz-rs @ mz-nrs @ s off mz-forget-in
        mz-fr @ mz-ncells @ s off mz-forget-in
        mz-nsites @ for i in i s off mz-gone? if i 0 mz-state! end end
    end
end

#mz-reached-in? [*, cells, n | site] -> [* | flag]
word mz-reached-in?
    let p n s in
        n for i in p i 8 * + @ dup mv-mem? if mv-site s mz-of? if 1 ret end else drop end end
        0
    end
end

#mz-reached? [* | site] -> [* | flag]
# A value of the state is in the site's memory, or what that holds.
word mz-reached?
    let s in
        mz-stk @ mz-nstk @ s mz-reached-in? mz-rs @ mz-nrs @ s mz-reached-in? or mz-fr @ mz-ncells @ s mz-reached-in? or
    end
end

#mz-report [*, what | site] -> [*]
word mz-report
    let w s in
        mz-repn @ for i in
            mz-rep @ i 24 * + let p in p @ w == p 8 + @ s == and p 16 + @ mz-pc @ == and if ret end end
        end
        mz-rep mz-repn mz-repcap 24 sr-room
        mz-rep @ mz-repn @ 24 * + let p in p w ! p 8 + s ! p 16 + mz-pc @ ! end
        mz-repn 1 +!
    end
end

#mz-does [*, site | what] -> [*]
# The input's memory is read, written, kept.
word mz-does
    let s what in
        mz-site @ s MemSite.[] let r:MemSite in
            r.kind@ MB_INPUT == if
                mz-mode @ r.a@ 8 * + let p in p @ what < if p what ! end end
            end
        end
    end
end

#mz-cell [* | v] -> [* | cell]
# Where the local at the address v is kept (0: not in its frame).
word mz-cell
    let v in
        v mv-site let f in
            f mz-nfr @ >= if 0 ret end
            mz-fs @ f 8 * + @ v mv-off +
            f 1 + mz-nfr @ < if mz-fs @ f 1 + 8 * + @ else mz-ncells @ end
            let at end_ in at end_ >= v mv-off 0 < or if 0 else mz-fr @ at 8 * + end end
        end
    end
end

#mz-given [*, v | into] -> [*]
# The value is stored or given away (into: the site whose memory gets it, -1:
# another's).
word mz-given
    let v into in
        v mv-mem? if
            v mv-site let s in s into != if s MS_GIVEN mz-state+ s MU_KEEP mz-does end end
        elif v mv-tag MV_LOCAL == if
            # (who has a local's address may read and set it)
            v mz-cell let p in
                p if
                    p @ mv-mem? if p @ mv-site let s in s MS_GIVEN mz-state+ s MU_KEEP mz-does end end
                    p 0 !
                end
            end
        end
    end
end

#mz-used [*, v | how] -> [*]
word mz-used
    let v how in
        v mv-mem? not if ret end
        v mv-site let s in
            how MU_READ == how MU_WRITE == or if s how mz-does end
            s mz-base s != if s mz-base MU_READ mz-does end
            mz-st @ s + u8@ MS_FREED == if how MU_FREE == if MW_TWICE else MW_USE end s mz-report end
        end
    end
end

#mz-made-of [* | v] -> [* | pc]
# The op of the call whose own buffer it is, or of the literal (-1: neither).
word mz-made-of
    let v in
        v mv-tag MV_WORDS == if v 8 sar 1 - ret end
        v mv-tag MV_NUM == if v 8 sar MV_TEXT - let pc in
            pc 0 >= pc mz-n @ < and if mz-ops @ pc LogOp.[] LogOp.kind@ 2 == if pc ret end end
        end end
        -1
    end
end

#mz-freed [*, v, fact:MemFact | i] -> [*]
# The memory is freed by a call: its input i.
word mz-freed
    let v f:MemFact i in
        v mz-made-of 0 >= if MW_WORDS v mz-report ret end
        v mv-mem? not if ret end
        v mv-off if v -1 mz-given ret end
        v mv-site let s in
            s MS_FREED mz-state!
            mz-site @ s MemSite.[] let r:MemSite in
                r.freed@ 0 == if mz-ops @ mz-pc @ LogOp.[] LogOp.line@ r.freed! end
            end
            s f i mz-freed-in
        end
    end
end

#mz-freed-in [*, site, fact:MemFact | i] -> [*]
# What is freed with input i, held in the site.
word mz-freed-in
    let s f:MemFact i in
        s mz-kind MB_HELD == if ret end
        f.nheld@ for j in
            f.held@ j 16 * + let p in
                p @ i == if
                    MB_HELD s p 8 + @ mz-site-of let h in
                        h MS_FREED mz-state!
                        mz-site @ h MemSite.[] let r:MemSite in
                            r.freed@ 0 == if mz-ops @ mz-pc @ LogOp.[] LogOp.line@ r.freed! end
                        end
                    end
                end
            end
        end
    end
end

# ---- From op to op

#mz-take [* | n] -> [* | addr]
# n bytes for as long as the word is followed.
word mz-take 7 + -8 band dup fx-room dup rot + fx-room-to end

#mz-keep [* | s:MemState] -> [*]
# The state being changed, kept in s.
word mz-keep
    let s:MemState in
        mz-nstk @ s.nstk! mz-nrs @ s.nrs! mz-nfr @ s.nfr! mz-ncells @ s.ncells!
        mz-nstk @ mz-nrs @ + mz-ncells @ + mz-nfr @ + 1 + 8 * mz-take let p in
            p s.cells!
            mz-stk @ p mz-nstk @ 8 * copy-bytes p mz-nstk @ 8 * + p!
            mz-rs @ p mz-nrs @ 8 * copy-bytes p mz-nrs @ 8 * + p!
            mz-fr @ p mz-ncells @ 8 * copy-bytes p mz-ncells @ 8 * + p!
            mz-fs @ p mz-nfr @ 8 * copy-bytes
        end
        mz-nsites @ 2 * 16 + s.room! s.room@ mz-take s.sites!
        s.sites@ s.room@ 0 fill-bytes
        mz-nsites @ s.nsites! mz-st @ s.sites@ mz-nsites @ copy-bytes
    end
end

#mz-load [* | s:MemState] -> [*]
# The other way.
word mz-load
    let s:MemState in
        s.nstk@ mz-nstk! s.nrs@ mz-nrs! s.nfr@ mz-nfr! s.ncells@ mz-ncells!
        s.cells@ let p in
            p mz-stk @ s.nstk@ 8 * copy-bytes p s.nstk@ 8 * + p!
            p mz-rs @ s.nrs@ 8 * copy-bytes p s.nrs@ 8 * + p!
            p mz-fr @ s.ncells@ 8 * copy-bytes p s.ncells@ 8 * + p!
            p mz-fs @ s.nfr@ 8 * copy-bytes
        end
        mz-st @ mz-nsites @ 0 fill-bytes
        s.sites@ mz-st @ s.nsites@ copy-bytes
    end
end

global mz-add               # what the values add to each site's state where two paths meet
global mz-was               # the states of the path that was there

#mz-was-of [* | site] -> [* | bits]
word mz-was-of
    let s in
        s mz-was @ MemState.nsites@ < if mz-was @ MemState.sites@ s + u8@ else 0 end
        dup 0 == if drop s mz-kind MB_HELD == if MS_GIVEN else MS_NONE end end
    end
end

#mz-add+ [*, v | bits] -> [*]
word mz-add+ let v bits in mz-add @ v mv-site + dup u8@ bits bor u8! end end

#mz-met [*, x | y] -> [* | v]
# What a cell is that is x on the path that was there and y on the one that
# comes to it.
word mz-met
    let x y in
        x y == if x ret end
        # (a flag that says there is memory, and 0 where there is none)
        x 15 band MV_NONZERO == y MV_NUM == and if x mv-site mz-state MS_NONE == if x ret end end
        y 15 band MV_NONZERO == x MV_NUM == and if y mv-site mz-was-of MS_NONE == if y ret end end
        # (one that says there is none, and another number there)
        x 15 band MV_NONZERO 8 bor == y mv-tag MV_NUM == y MV_NUM != and and if x mv-site mz-state MS_NONE == if x ret end end
        y 15 band MV_NONZERO 8 bor == x mv-tag MV_NUM == x MV_NUM != and and if y mv-site mz-was-of MS_NONE == if y ret end end
        x mv-mem? y MV_NUM == and if x MS_NONE mz-add+ x ret end
        y mv-mem? x MV_NUM == and if y MS_NONE mz-add+ y ret end
        x mv-mem? y mv-mem? and if x mv-site y mv-site == if x mv-site MV_NO_OFF mv-mem ret end end
        x mv-mem? if x MS_GIVEN mz-add+ end
        y mv-mem? if y MS_GIVEN mz-add+ end
        x mv-number? y mv-number? and if MV_SOME else 0 end
    end
end

#mz-meet-cells [*, p, q | n] -> [* | changed]
word mz-meet-cells
    0 let p q n ch in
        n for i in
            p i 8 * + let at in
                at @ q i 8 * + @ mz-met let v in v at @ != if at v ! 1 ch! end end
            end
        end
        ch
    end
end

#mz-meet [* | s:MemState] -> [* | changed]
# The state being changed comes to an op that a path came to before.
word mz-meet
    let s:MemState in
        s.nstk@ mz-nstk @ == s.nrs@ mz-nrs @ == and s.nfr@ mz-nfr @ == and s.ncells@ mz-ncells @ == and not if MZ_PATHS mz-fail 0 ret end
        s mz-was!
        mz-add @ mz-nsites @ 0 fill-bytes
        s.cells@ let p in
            p mz-stk @ s.nstk@ mz-meet-cells p s.nstk@ 8 * + p!
            p mz-rs @ s.nrs@ mz-meet-cells or p s.nrs@ 8 * + p!
            p mz-fr @ s.ncells@ mz-meet-cells or
        end
        let ch in
            mz-nsites @ s.room@ > if
                mz-nsites @ 2 * mz-take let p in
                    p mz-nsites @ 2 * 0 fill-bytes
                    s.sites@ p s.nsites@ copy-bytes
                    p s.sites! mz-nsites @ 2 * s.room!
                end
            end
            mz-nsites @ for i in
                i s.nsites@ < if s.sites@ i + u8@ else 0 end mz-st @ i + u8@ mz-add @ i + u8@
                let was new add in
                    was new bor add bor if
                        was if was elif i mz-kind MB_HELD == if MS_GIVEN else MS_NONE end
                        i mz-state bor add bor
                        let st in st was != if s.sites@ i + st u8! 1 ch! end end
                    end
                end
            end
            mz-nsites @ s.nsites!
            ch
        end
    end
end

#mz-go [* | pc] -> [*]
# The path goes on at op pc.
word mz-go
    let pc in
        mz-bad @ if ret end
        pc mz-n @ >= if mz-n @ mz-leave ret end
        mz-inst @ pc 8 * + let at in
            at @ if at @ mz-meet else
                MemState.size mz-take let s in s mz-keep at s ! end 1
            end
            if mz-pend @ pc + 1 u8! pc mz-low @ < if pc mz-low! end end
        end
    end
end

#mz-leave [* | pc] -> [*]
# It returns at op pc.
word mz-leave
    8 * mz-exit @ + MemState.size mz-take let at s in s mz-keep at s ! end
end

# ---- The words that all others are made of

const MC_FETCH 1
const MC_STORE 2
const MC_DUP 3
const MC_DROP 4
const MC_SWAP 5
const MC_OVER 6
const MC_ROT 7
const MC_MROT 8
const MC_NIP 9
const MC_TUCK 10
const MC_2DUP 11
const MC_2DROP 12
const MC_2SWAP 13
const MC_2OVER 14
const MC_NOOP 15
const MC_PICK 16
const MC_TO_R 17
const MC_R_FROM 18
const MC_R_FETCH 19
const MC_RDROP 20
const MC_PLUS 21
const MC_MINUS 22
const MC_NOT 23
const MC_EQ 24
const MC_NE 25
const MC_LT 26
const MC_GE 27
const MC_GT 28
const MC_LE 29

#mz-root [*, names, names-n, ins, ins-n, outs | outs-n] -> [*]
# Words of the library: what they do with each input (`-` nothing, r reads, w writes, k
# keeps, x frees) and what they leave (`n` new memory, `c` a number, a digit: that input).
word mz-root
    let a n ia ni oa no in
        MemFact.size halloc let f:MemFact in
            f MemFact.size 0 fill-bytes
            1 f.known! 1 f.walked! ni f.nin! no f.nout!
            ni 8 * 8 + halloc f.ins! no MemOut.size * 8 + halloc f.outs!
            ni for i in
                ia i + u8@ match ['r'] => MU_READ ['w'] => MU_WRITE ['k'] => MU_KEEP ['x'] => MU_FREE [_] => MU_NONE end
                f.ins@ i 8 * + swap !
            end
            no for i in
                f.outs@ i MemOut.[] let o:MemOut in
                    o MemOut.size 0 fill-bytes
                    oa i + u8@ match ['n'] => MO_NEW o.kind! ['c'] => MO_SOME o.kind! [_] => MO_INPUT o.kind! oa i + u8@ '0' - o.i! end
                end
            end
            while n 0 > do
                a n ' ' index_of_byte dup 0 < if drop n end let k in
                    k if mz-roots @ a k f smap_set drop end
                    k 1 + n min dup a + a! n swap - n!
                end
            end
        end
    end
end

#mz-codes [* | first, names | names-n] -> [*]
# The words the walk itself knows, MC_... from first on.
word mz-codes
    let code a n in
        while n 0 > do
            a n ' ' index_of_byte dup 0 < if drop n end let k in
                a k "--" "" mz-root
                mz-roots @ a k smap_get drop nip let f:MemFact in code f.code! 0 f.known! end
                code 1 + code!
                k 1 + n min dup a + a! n swap - n!
            end
        end
    end
end

#mz-roots-make [*] -> [*]
word mz-roots-make
    mz-roots @ if ret end
    256 smap_new mz-roots!
    MC_FETCH "@ ! dup drop swap over rot -rot nip tuck 2dup 2drop 2swap 2over noop pick >r r> r@ rdrop + - not == != < >= > <=" mz-codes
    "alloc map_alloc try_alloc halloc hzalloc try_halloc blk_alloc blk_alloc0" "-" "n" mz-root
    "free map_free blk_free" "x-" "" mz-root
    "hfree" "x" "" mz-root
    "str_free" "x-" "" mz-root
    "a_free" "-x-" "" mz-root
    "hrealloc" "x-" "n" mz-root
    "realloc map_realloc blk_realloc" "x--" "n" mz-root
    "c@ w@ d@ u8@ u16@ u32@ i8@ i16@ i32@ b@ h@ f@ f32@ be32@ be64@ atomic_load strlen" "r" "c" mz-root
    "c! w! d! u8! u16! u32! b! h! f! f32! +! atomic_store be32! be64!" "wk" "" mz-root
    "memcpy" "wr-" "02" mz-root
    "memmove" "wr-" "" mz-root
    "memset memset_bytes" "w--" "" mz-root
    "memzero" "w-" "" mz-root
    "* / % band bor bxor shl shr sar u/ u% min max and or u< u> u<= u>=" "--" "c" mz-root
    "is_null neg bnot abs cells" "-" "c" mz-root
    "streq" "r-r-" "c" mz-root
    "memeq memcmp" "rr-" "c" mz-root
    "write_buf ewrite_buf puts eputs" "r-" "" mz-root
    "puti" "-" "" mz-root
    # (drop's other name, and what blk.sl's words do in :asm)
    "ignore" "-" "" mz-root
end

# ---- What is known of a word

# ---- What a word's effect says

# (The form of the effect is known to this part only.)

#mz-marks [*, text, text-n | mark | mark-n] -> [* | bits]
# The cells of an effect's side whose item starts with the mark, a bit each.
word mz-marks
    0 0 0 let a n ma mn st at bits in
        n 1 + for i in
            i n == if 1 else a i + u8@ dup ',' == swap '|' == or end if
                a st + i st - fx-trim let xa xn in
                    i 1 + st!
                    xn 0 > xa xn "*" s= not and if
                        at 60 < xn mn > and if xa mn ma mn s= if 1 at shl bits bor bits! end end
                        at xa xn fx-bare kd-item-cells + at!
                    end
                end
            end
        end
        bits
    end
end

#mz-read [* | entry:Entry] -> [*]
# fx-read with the text of the effect also for an :asm word that names registers.
word mz-read
    let e:Entry in
        e ad-rec if
            e lw-rec Def.effect@ if e ef-read else e fx-read-comment end
            fx-ok @ if ret end
        end
        e fx-read
    end
end

#mz-no-register [*, item | n] -> [*, item | n]
# An item without the register an :asm word names for it, `p:ptr:rax`.
word mz-no-register
    let a n in
        n while dup 0 > if a over + 1 - u8@ ':' != else 0 end do 1 - end
        let k in k 1 > if a k + n k - ad-reg -1 != if k 1 - n! end end end
        a n
    end
end

#mz-item [*, text, text-n | cell] -> [*, addr | n]
# The item of an effect's side that the cell is in, without its mark (0 0: none).
word mz-item
    0 0 let a n want st at in
        n 1 + for i in
            i n == if 1 else a i + u8@ dup ',' == swap '|' == or end if
                a st + i st - fx-trim let xa xn in
                    i 1 + st!
                    xn 0 > xa xn "*" s= not and if
                        at xa xn fx-bare kd-item-cells + at!
                        at want > if xa xn fx-bare mz-no-register ret end
                    end
                end
            end
        end
        0 0
    end
end

#mz-item-name [*, text, text-n | cell] -> [*, addr | n]
# Its name, without the kind.
word mz-item-name mz-item 2dup ':' index_of_byte dup 0 < if drop else nip end end

#mz-back [*, fact:MemFact | out] -> [* | in]
# The input that is `own` and that this output is again: it has its name, as `arr` of
# da_push, or its type where one of the two has no name (-1: none).
word mz-back
    let f:MemFact i in
        fx-outa @ fx-outn @ i mz-item fx-outa @ fx-outn @ i mz-item-name let t tn a n in
            f.nin@ 60 min for j in
                f.own_in@ j shr 1 band if
                    fx-ina @ fx-inn @ j mz-item fx-ina @ fx-inn @ j mz-item-name let u un b bn in
                        n if bn else 0 end if a n b bn s=
                        else t n + tn n - u bn + un bn - s= tn n > and end
                        if j ret end
                    end
                end
            end
        end
        -1
    end
end

#mz-read-effect [*, fact:MemFact, in | out] -> [*]
# The marks, and what the outputs are, from the effect fx-read has just read.
word mz-read-effect
    let f:MemFact ni no in
        ni f.nin!
        fx-ina @ fx-inn @ "own " mz-marks f.own_in!
        fx-outa @ fx-outn @ "own " mz-marks f.own_out!
        fx-outa @ fx-outn @ "tmp " mz-marks f.tmp_out!
        f.own_out@ 0 == if ret end
        f.own_in@ if
            no 60 min 8 * 8 + halloc f.back!
            no 60 min for i in f.back@ i 8 * + f.own_out@ i shr 1 band if f i mz-back else -1 end ! end
        end
        no 60 min for i in
            fx-outa @ fx-outn @ i mz-item-name let xa xn in
                fx-outa @ fx-outn @ i mz-item ":flag" ends_with? xa xn "ok" s= or xa xn "flag" s= or if
                    f.flag_out@ 1 i shl bor f.flag_out!
                elif fx-outa @ fx-outn @ i mz-item ":Errno" ends_with? xa xn "err" s= or xa xn "error" s= or xa xn "res" s= or if
                    f.err_out@ 1 i shl bor f.err_out!
                end
            end
        end
    end
end

#mz-item-said [*, out:flag | cell] -> [*, addr | n]
# How the effect fx-read has just read writes the cell, for a message.
word mz-item-said swap if fx-outa @ fx-outn @ else fx-ina @ fx-inn @ end rot mz-item end

#mz-fact [* | entry:Entry] -> [* | fact:MemFact]
# What is known of the word (0: nothing; its record is made the first time).
word mz-fact
    let e in
        e entry-no let k in
            k mz-tabn @ >= if 0 ret end
            mz-tab @ k 8 * + @ dup if ret end drop
            # (a word of the library that others are made of)
            0 let f:MemFact in
                e lw-rec Def.file@ own-file? not if
                    mz-roots @ e Entry.name@ e Entry.name_len@ fx-source-name smap_get rot drop if f! else drop end
                end
                f 0 == if
                    MemFact.size halloc f! f MemFact.size 0 fill-bytes
                else
                    # (its own: who calls it is noted there)
                    MemFact.size halloc let g in f g MemFact.size copy-bytes g f! end
                end
                mz-tab @ k 8 * + f !
                f.walked@ if f ret end
                -1 f.nin!
                e mz-read
                fx-ok @ if fx-in @ f.nin! end
                fx-ok @ fx-in @ 0 >= and fx-out @ 0 >= and if
                    f fx-in @ fx-out @ mz-read-effect
                    # (until it is followed, if it is: what its comment says)
                    f fx-in @ fx-out @ mz-room 1 f.known!
                    e f mz-fact-marks
                end
                f
            end
        end
    end
end

#mz-room [*, fact:MemFact, nin | nout] -> [*]
# Room for its inputs (all kept) and outputs (nothing known).
word mz-room
    let f:MemFact nin nout in
        nin f.nin! nout f.nout!
        nin 8 * 8 + halloc f.ins! nout MemOut.size * 8 + halloc f.outs!
        nin for i in f.ins@ i 8 * + MU_KEEP ! end
        f.outs@ nout MemOut.size * 0 fill-bytes
    end
end

#mz-tell+ [*, fact:MemFact, out, of | kind] -> [*]
# Output `out` tells of the result `of`.
word mz-tell+
    let f:MemFact i j k in
        f.ntells@ for q in f.tells@ q 24 * + let p in p @ i == p 8 + @ j == and if ret end end end
        f.tells@ 0 == if 32 24 * halloc f.tells! end
        f.ntells@ 32 >= if ret end
        f.tells@ f.ntells@ 24 * + let p in p i ! p 8 + j ! p 16 + k ! end
        f.ntells@ 1 + f.ntells!
    end
end

#mz-given-back [*, fact:MemFact | out] -> [* | in]
word mz-given-back let f:MemFact i in f.back@ if f.back@ i 8 * + @ else -1 end end end

#mz-fact-marks [*, entry:Entry | fact:MemFact] -> [*]
# What the names and the effect say, over what the code shows.
word mz-fact-marks
    let e f:MemFact in
        f.nout@ 60 min for i in
            f.own_out@ i shr 1 band if
                f.outs@ i MemOut.[] f i mz-given-back let o:MemOut same in
                    same 0 >= if
                        # (given and given back, wherever it is then: the same memory)
                        o MemOut.size 0 fill-bytes MO_INPUT o.kind! same o.i!
                    elif o.kind@ MO_NEW != if
                        # (what an input's memory became is the output's)
                        o MemOut.size 0 fill-bytes MO_NEW o.kind!
                        f.nout@ for j in
                            j i != if f.flag_out@ j shr 1 band if f j i MV_NONZERO mz-tell+ elif f.err_out@ j shr 1 band if f j i MV_ERR mz-tell+ end end
                        end
                    end
                end
            end
        end
        f.nout@ 60 min for i in
            f.tmp_out@ i shr 1 band if
                f.outs@ i MemOut.[] let o:MemOut in o.kind@ MO_SOME <= if o MemOut.size 0 fill-bytes MO_WORDS o.kind! end end
            end
        end
        f.nin@ 60 min for i in
            f.own_in@ i shr 1 band if f.ins@ i 8 * + let p in p @ MU_FREE != if p MU_KEEP ! end end end
        end
        f.nout@ 60 min for i in
            f.own_out@ i shr 1 band if
                f i mz-given-back let same in same 0 >= if f.ins@ same 8 * + MU_WRITE ! end end
            end
        end
        # (X_free frees, by whatever way)
        f.nin@ 1 == if
            e Entry.name@ e Entry.name_len@ let a n in
                a n "_free" ends_with? a n "-free" ends_with? or f.ins@ @ MU_KEEP == and if f.ins@ MU_FREE ! end
            end
        end
    end
end

# ---- An op

global mz-alive             # the path goes on after the op

#mz-two [*] -> [*, x | y]
word mz-two mz-pop mz-pop swap end

#mz-digits [*, addr | n] -> [*, value | used]
word mz-digits
    0 0 let a n v i in
        while i n < if a i + u8@ dup '0' >= swap '9' <= and else 0 end do v 10 * a i + u8@ + '0' - v! i 1 + i! end
        v i
    end
end

#mz-frame-op? [* | op:LogOp] -> [* | flag]
# A with's or let's: its frame made or left, or a local's address.
word mz-frame-op?
    let o:LogOp in
        o.a@ o.n@ let a n in
            n 5 < if 0 ret end
            a n "__with_enter_" starts_with? if
                a 13 + n 13 - mz-digits drop let k in
                    mz-ncells @ k + MZ_CELLS >= if MZ_BIG mz-fail 1 ret end
                    mz-fs @ mz-nfr @ 8 * + mz-ncells @ ! mz-nfr 1 +!
                    mz-fr @ mz-ncells @ 8 * + k 8 * 0 fill-bytes
                    mz-ncells k +!
                end
                1 ret
            end
            a n "__with_leave" s= if
                mz-nfr @ 0 == if MZ_FRAME mz-fail 1 ret end
                mz-nfr -1 +! mz-fs @ mz-nfr @ 8 * + @ mz-ncells!
                1 ret
            end
            a n "__wl_" starts_with? if
                # (a loop's index)
                a n "__wl_idx" s= if MV_SOME mz-push 1 ret end
                a 5 + n 5 - mz-digits let d used in
                    a 5 + used 1 + + n 5 - used - 1 - 0 max mz-digits drop let k in
                        mz-nfr @ 1 - d - dup 0 < if drop MZ_FRAME mz-fail 1 ret end
                        8 shl k 32 shl bor MV_LOCAL bor mz-push
                    end
                end
                1 ret
            end
            a u8@ '`' == if 1 mv-num mz-push 1 ret end
        end
        0
    end
end

#mz-fetch [*] -> [*]
word mz-fetch
    mz-pop let v in
        v mv-tag MV_LOCAL == if v mz-cell dup if @ end mz-push ret end
        v mv-mem? not if 0 mz-push ret end
        v MU_READ mz-used
        v mv-off MV_NO_OFF == v mv-site mz-kind MB_HELD == or if 0 mz-push ret end
        MB_HELD v mv-site v mv-off mz-site-of let s in
            mz-st @ s + u8@ 0 == if s MS_GIVEN mz-state! end
            s 0 mv-mem mz-push
        end
    end
end

#mz-store [*] -> [*]
word mz-store
    mz-two let v x in
        v mv-tag MV_LOCAL == if
            v mz-cell let p in
                p 0 == if MZ_FRAME mz-fail ret end
                p @ p x ! let old in
                    # (the local had the last address of memory made here)
                    old mv-mem? old x != and if
                        old mv-site let s in
                            mz-st @ s + u8@ MS_LIVE == s mz-kind MB_MADE == and if s mz-reached? not if MW_ANEW s mz-report end end
                        end
                    end
                end
            end
            ret
        end
        v MU_WRITE mz-used
        v mv-mem? if
            v mv-site let s in
                s mz-kind MB_HELD != if s v mv-off mz-forget end
                x s mz-given
            end
        else x -1 mz-given end
    end
end

#mz-plus [* | code] -> [*]
word mz-plus
    mz-two let code x y in
        code MC_MINUS == let less in
            x mv-mem? y mv-mem? not and if
                x y mv-tag MV_NUM == if y 8 sar less if neg end else MV_NO_OFF end mv-moved
            elif y mv-mem? x mv-mem? not and less not and if
                y x mv-tag MV_NUM == if x 8 sar else MV_NO_OFF end mv-moved
            elif x mv-tag MV_NUM == y mv-tag MV_NUM == and if
                x 8 sar y 8 sar less if - else + end mv-num
            elif x mv-number? y mv-number? and x mv-mem? y mv-mem? and less and or if MV_SOME
            else 0 end
            mz-push
        end
    end
end

#mz-compare [* | code] -> [*]
# A comparison: with 0 it says whether there is memory.
word mz-compare
    mz-two let code x y in
        x mv-tag MV_NUM == y mv-tag MV_NUM == and if
            x 8 sar y 8 sar let a b in
                code match [MC_EQ] => a b == [MC_NE] => a b != [MC_LT] => a b < [MC_GE] => a b >= [MC_GT] => a b > [_] => a b <= end
                mv-num mz-push ret
            end
        end
        MV_SOME
        y MV_NUM == if
            x mv-mem? if x mv-off 0 == if
                drop x mv-site code MC_EQ == code MC_LT == or code MC_LE == or mv-flag
            end elif x mv-tag MV_ERR == if
                drop code MC_GT == code MC_LE == or if 0 else x mv-site code MC_NE == code MC_LT == or mv-flag end
            end
        end
        mz-push
    end
end

#mz-not [*] -> [*]
word mz-not
    mz-pop let v in
        v mv-tag match
            [4] => v mv-off if MV_SOME else v mv-site 1 mv-flag end
            [5] => v 8 bxor
            [6] => v mv-site 0 mv-flag
            [1] => v MV_NUM == mv-num
            [_] => MV_SOME
        end
        mz-push
    end
end

#mz-moves? [* | code] -> [* | flag]
# A word that only moves values.
word mz-moves?
    let code in
        code MC_DUP < code MC_RDROP > or if 0 ret end
        # (how many it needs)
        code match [4 | 3 | 17] => 1 [5 | 6 | 9 | 10 | 11 | 12] => 2 [7 | 8] => 3 [13 | 14] => 4 [_] => 0 end
        mz-nstk @ > if MZ_DEPTH mz-fail 1 ret end
        code match
            [3] => 0 mz-top mz-push
            [4] => mz-pop drop
            [5] => mz-two mz-push mz-push
            [6] => 1 mz-top mz-push
            [7] => mz-pop mz-two let z x y in y mz-push z mz-push x mz-push end
            [8] => mz-pop mz-two let z x y in z mz-push x mz-push y mz-push end
            [9] => mz-two nip mz-push
            [10] => mz-two let x y in y mz-push x mz-push y mz-push end
            [11] => 1 mz-top mz-push 1 mz-top mz-push
            [12] => mz-two 2drop
            [13] => mz-two mz-two let y z w x in y mz-push z mz-push w mz-push x mz-push end
            [14] => 3 mz-top mz-push 3 mz-top mz-push
            [15] =>
            [16] =>
                0 mz-top let v in
                    v mv-tag MV_NUM == if v 8 sar else -1 end let k in
                        k 0 < k mz-nstk @ 1 - >= or if 0 ret end
                        mz-pop drop k mz-top mz-push
                    end
                end
            [17] => mz-nrs @ MZ_CELLS >= if MZ_BIG mz-fail else mz-rs @ mz-nrs @ 8 * + mz-pop ! mz-nrs 1 +! end
            [18] => mz-nrs @ 0 == if MZ_RSTACK mz-fail else mz-nrs -1 +! mz-rs @ mz-nrs @ 8 * + @ mz-push end
            [19] => mz-nrs @ if mz-rs @ mz-nrs @ 1 - 8 * + @ else 0 end mz-push
            [20] => mz-nrs @ if mz-nrs -1 +! end
        end
        1
    end
end

#mz-unknown-call [*, fact:MemFact, entry:Entry | after:int] -> [*]
# A word of which nothing is known: it keeps what it takes (after: the depth
# the stack check gives after it).
word mz-unknown-call
    let f:MemFact e left in
        mz-nstk @
        e if
            f.nin@ 0 >= if drop f.nin@
            elif e Entry.kind@ 1 == if drop 0
            else
                # (an :asm word that says nothing: what its code takes)
                e Entry.name@ e Entry.name_len@ fx-effect-of drop let k net needs in k 1 == needs 0 >= and if drop needs end end
            end
        end
        mz-nstk @ min
        let ci in
            left mz-nstk @ ci - < if mz-nstk @ left - ci! end
            ci for
                mz-pop let v in
                    v MU_KEEP mz-used v -1 mz-given
                    v mv-mem? if v mv-site MV_NO_OFF mz-forget end
                end
            end
            while mz-nstk @ left < mz-bad @ not and do 0 mz-push end
        end
    end
end

const MV_MADE 7             # (among a call's results: new memory)

#mz-result [* | out:MemOut] -> [* | v]
# What a result is, from the call's inputs as they were before it.
word mz-result
    let o:MemOut in
        o.kind@ MO_NEW == if MV_MADE ret end
        o.kind@ MO_WORDS == if mz-pc @ 1 + 8 shl MV_WORDS bor ret end
        o.kind@ MO_SOME == if MV_SOME ret end
        o.kind@ MO_INPUT == o.kind@ MO_HELD == or not if 0 ret end
        mz-args @ o.i@ 8 * + @ let v in
            o.kind@ MO_INPUT == if
                v mv-mem? if v o.off@ mv-moved elif o.off@ if 0 else v end ret
            end
            v mv-mem? not if 0 ret end
            v mv-off MV_NO_OFF == o.off@ MV_NO_OFF == or v mv-site mz-kind MB_HELD == or if 0 ret end
            MB_HELD v mv-site v mv-off o.off@ + mz-site-of o.plus@ mv-mem
        end
    end
end

#mz-made [* | out] -> [*]
# New memory pushed: the call's output out.
word mz-made
    MB_MADE swap mz-pc @ swap mz-site-of let s in
        mz-st @ s + u8@ let st in
            st MS_LIVE band if st MS_FREED MS_GIVEN bor band 0 == if MW_ROUND s mz-report end end
        end
        s 0x10000000000 mz-forget
        s MS_LIVE mz-state!
        s 0 mv-mem mz-push
    end
end

#mz-format-call [*, entry:Entry | after:int] -> [*]
# printf and the like: the arguments a literal format takes are only read (after: the
# depth after it).
word mz-format-call
    let e left in
        e fx-read
        fx-out @ 0 max let no in
            mz-nstk @ left - no + let n in
                n 0 < n mz-nstk @ > or if MZ_DEPTH mz-fail ret end
                mz-nstk @ n - mz-nstk!
                mz-stk @ mz-nstk @ 8 * + mz-args @ n 8 * copy-bytes
                n for i in mz-args @ i 8 * + @ MU_READ mz-used end
                fx-outa @ fx-outn @ "own " mz-marks let own in
                    no for j in
                        own j 60 min shr 1 band if j mz-made
                        # (the strbuf comes back)
                        elif n 0 > fx-outa @ fx-outn @ j mz-item-name fx-ina @ fx-inn @ 0 mz-item-name s= and if mz-args @ @ mz-push
                        else MV_SOME mz-push end
                    end
                end
            end
        end
    end
end

#mz-effect [* | entry:Entry] -> [*, known, in | out]
# What the check knows of a word the stack check does not: 1 and its cells, 2 when it
# does not return, or 0.
word mz-effect
    let e in
        e not if 0 0 0 ret end
        # (a callback's address)
        e Entry.name@ e Entry.name_len@ ".cb" ends_with? if 1 0 1 ret end
        e mz-fact let f:MemFact in
            f not if 0 0 0 ret end
            f.walked@ f.why@ 0 == and f.ends@ and if 2 0 0 ret end
            f.known@ f.nin@ 0 >= and if 1 f.nin@ f.nout@ else 0 0 0 end
        end
    end
end

#mz-call [* | fact:MemFact] -> [*]
# A word whose fact is known.
word mz-call
    let f:MemFact in
        f.nin@ let n in
            mz-nstk @ n - mz-nstk!
            mz-stk @ mz-nstk @ 8 * + mz-args @ n 8 * copy-bytes
            f.nout@ for j in mz-res @ j 8 * + f.outs@ j MemOut.[] mz-result ! end
            n for i in
                f.ins@ i 8 * + @ let how in how if mz-args @ i 8 * + @ how mz-used end end
            end
            n for i in
                mz-args @ i 8 * + @ f.ins@ i 8 * + @ let v how in
                    v mv-tag MV_LOCAL == how MU_READ > and if v -1 mz-given end
                    how MU_FREE == if v f i mz-freed
                    elif how MU_KEEP == if
                        v -1 mz-given
                        v mv-mem? if v mv-site MV_NO_OFF mz-forget end
                    elif how MU_WRITE == v mv-mem? and if v mv-site MV_NO_OFF mz-forget end
                    how MU_FREE != v mv-mem? and if v mv-off 0 == if v mv-site f i mz-freed-in end end
                end
            end
        end
        mz-nstk @ let base in
            f.nout@ for j in
                mz-res @ j 8 * + @ let v in
                    v MV_MADE == if j mz-made
                    else
                        v mv-mem? if v mv-site let s in
                            mz-st @ s + u8@ 0 == if s s mz-state mz-state! end
                        end end
                        v mz-push
                    end
                end
            end
            f.ntells@ for q in
                f.tells@ q 24 * + let p in
                    MB_MADE mz-pc @ p 8 + @ mz-site-of let s in
                        mz-st @ s + u8@ if
                            mz-stk @ base p @ + 8 * +
                            p 16 + @ MV_ERR == if s 8 shl MV_ERR bor else s 0 mv-flag end !
                        end
                    end
                end
            end
        end
    end
end

#mz-noted-call [*, entry:Entry, fact:MemFact | pc] -> [*]
# (for mz-few?: who calls the word, and in how many rounds of a loop)
word mz-noted-call
    let e f:MemFact pc in
        mz-loop @ pc + u8@ let l in
            f.callers@ let q:MemCall in
                q if q.by@ mz-e @ == if q.loops@ l max q.loops! ret end end
            end
            MemCall.size halloc let q:MemCall in
                mz-e @ q.by! l q.loops! f.callers@ q.next! q f.callers!
            end
        end
    end
end

#mz-word [* | op:LogOp] -> [*]
word mz-word
    let o:LogOp in
        o mz-frame-op? if ret end
        o.a@ o.n@ fx-entry let e in
            e if e mz-fact else mz-none @ end let f:MemFact in
                f 0 == if MZ_NEW mz-fail ret end
                f.code@ let code in
                    code if
                        code MC_FETCH == if mz-fetch ret end
                        code MC_STORE == if mz-store ret end
                        code mz-moves? if ret end
                        code MC_PLUS == code MC_MINUS == or if code mz-plus ret end
                        code MC_EQ >= if code mz-compare ret end
                        code MC_NOT == if mz-not ret end
                    end
                end
                mz-pc @ 1 + mz-n @ < if mz-sdep @ mz-pc @ 1 + 8 * + @ else mz-end @ end mz-nin @ + let left in
                    o.a@ o.n@ fx-noret? f.ends@ or
                    mz-pc @ 1 + mz-n @ < if mz-seen @ mz-pc @ 1 + + u8@ 0 == or end
                    if 0 mz-alive! ret end
                    e if e Entry.flags@ 0x1000000000000 band else 0 end if e left mz-format-call ret end
                    f.known@ mz-nstk @ f.nin@ >= and mz-nstk @ f.nin@ - f.nout@ + left == and if
                        f mz-call
                    else f e left mz-unknown-call end
                end
            end
        end
    end
end

#mz-branch [* | target] -> [*]
# A branch taken on 0 (target 0: not known).
word mz-branch
    mz-pop let t v in
        v mv-tag match
            [4] => v mv-off if MV_SOME else v mv-site 0 mv-flag end
            [6] => v mv-site 1 mv-flag
            [_] => v
        end
        v!
        v mv-tag MV_NUM == if
            v MV_NUM == if t if t 1 - mz-go end 0 mz-alive! end ret
        end
        t 0 == if ret end
        v mv-tag MV_NONZERO == if
            v mv-site let s in
                mz-st @ s + u8@ let st in
                    st 0 != st MS_LIVE MS_NONE bor -1 bxor band 0 == and if
                        s v 8 band if MS_LIVE else MS_NONE end mz-state!
                        t 1 - mz-go
                        s v 8 band if MS_NONE else MS_LIVE end mz-state!
                        ret
                    end
                end
            end
        end
        t 1 - mz-go
    end
end

#mz-list-start [* | pc] -> [* | depth]
# How deep the stack is where the list that ends at op pc starts (-1: nowhere).
word mz-list-start
    0 let pc open in
        while pc 0 > do
            pc 1 - pc!
            mz-ops @ pc LogOp.[] LogOp.kind@ match
                [14] => open 1 + open!
                [13] =>
                    open 0 == if mz-sdep @ pc 8 * + @ mz-nin @ + ret end
                    open 1 - open!
                [_] =>
            end
        end
        -1
    end
end

#mz-match [*, op:LogOp | pc] -> [*]
# A match: its value taken, then on to each clause.  What the clauses say of memory
# is not known (a flag or an error that tells of it, a pattern 0).
word mz-match
    let o:LogOp pc in
        o.a@ MatchCells.cells@ for
            mz-pop let v in
                v MU_READ mz-used
                v mv-tag dup MV_MEM == over MV_NONZERO == or swap MV_ERR == or if v mv-site MS_GIVEN mz-state+ end
            end
        end
        o fx-match-empty? if pc 1 + mz-go ret end
        pc 1 + let clause in
            begin
                clause mz-go
                mz-ops @ mz-n @ clause fx-clause-next let next last in next clause! last if break end end
            again
            # (past every clause: see fx-follow-ops)
            o.n@ 1 == if clause mz-go end
        end
    end
end

#mz-op [* | pc] -> [*]
# The op at pc gone through, with the state before it.
word mz-op
    let pc in
        pc mz-pc! 1 mz-alive!
        mz-inst @ pc 8 * + @ mz-load
        # (as deep as the stack check says)
        mz-nstk @ mz-nin @ mz-sdep @ pc 8 * + @ + != if MZ_DEPTH mz-fail ret end
        mz-ops @ pc LogOp.[] mz-tgt @ pc 8 * + @ let o:LogOp t in
            o.kind@ match
                [0 | 6] =>
                [1] => o.a@ mv-num mz-push
                # (an empty text: `s.len if s str_free end` does not free it)
                [2] => MV_TEXT pc + mv-num mz-push o.a@ if MV_NUM else MV_SOME end mz-push
                [3] => o mz-word
                [4] => t mz-branch
                [5] => t if t 1 - mz-go end 0 mz-alive!
                [7] =>
                    mz-pop drop
                    t if t mz-go end
                    mz-nrs @ MZ_CELLS >= if MZ_BIG mz-fail else mz-rs @ mz-nrs @ 8 * + MV_SOME ! mz-nrs 1 +! end
                [8] =>
                    t if t mz-go end
                    mz-nrs @ if mz-nrs -1 +! else MZ_RSTACK mz-fail end
                [9] => pc mz-leave 0 mz-alive!
                # ([ ... ]: its elements are in the list, whose address stays)
                [13] =>
                [14] =>
                    pc mz-list-start let base in
                        base 0 < if MZ_OP mz-fail ret end
                        while mz-nstk @ base > mz-bad @ not and do mz-pop -1 mz-given end
                        0 mz-push
                    end
                [10] => o pc mz-match 0 mz-alive!
                [11] =>
                # (out of a for by a break or a return: its counter dropped)
                [15] => mz-nrs @ if mz-nrs -1 +! else MZ_RSTACK mz-fail end
                [12 | 16] =>
                    o.kind@ 12 == if o.a@ o.n@ fx-entry dup if mz-fact dup if 1 MemFact.addressed! else drop end else drop end end
                    1 mv-num mz-push
                [_] => MZ_OP mz-fail
            end
        end
        mz-alive @ mz-bad @ not and if pc 1 + mz-go end
    end
end

# ---- A definition

#mz-loops [*] -> [*]
# How many rounds the loops each op is in have, multiplied (one goes back over
# them): a number a literal gives to a for, else MZ_MANY.
word mz-loops
    mz-loop @ mz-n @ 0 fill-bytes
    mz-n @ for i in
        mz-ops @ i LogOp.[] LogOp.kind@ mz-tgt @ i 8 * + @ let k t in
            k 8 != if t 1 - t! end
            k 4 == k 5 == or k 8 == or t 0 >= and t i <= and if
                MZ_MANY
                k 8 == if mz-ops @ t 1 - rounds-known if swap drop else drop end end
                let rounds in
                    i 1 + t - for j in
                        mz-loop @ t j + + let at in at u8@ 1 max rounds 0 max MZ_MANY min * MZ_MANY min at swap u8! end
                    end
                end
            end
        end
    end
end

#mz-note-calls [* | fact:MemFact] -> [*]
# Who the definition calls, also when it can't be followed (for mz-few?).
word mz-note-calls
    let f:MemFact in
        f.noted@ if ret end
        1 f.noted!
        mz-n @ for i in
            mz-ops @ i LogOp.[] let o:LogOp in
                o.kind@ 3 == if
                    o.a@ o.n@ fx-entry dup if dup mz-fact dup if i mz-noted-call else 2drop end else drop end
                end
            end
        end
    end
end

#mz-not-walked [*, entry:Entry, ops:LogOp, n, tgt, uneven:flag | gave-up:int] -> [*]
# A definition whose depths the stack check does not know (it gave up at the op
# gave-up - 1, or a loop changes them), or found wrong.
word mz-not-walked
    let e ops n tgt uneven at in
        e mz-fact let f:MemFact in
            f 0 == if ret end
            f.walked@ if ret end
            uneven if MZ_UNEVEN elif at 0 > if ops at 1 - LogOp.[] f.why_at! MZ_PLACE else MZ_WRONG end f.why!
            e mz-e! ops mz-ops! n mz-n! tgt mz-tgt!
            fx-sp @ fx-bsp @ let base big in
                n 1 + mz-take mz-loop! mz-loops
                f mz-note-calls
                fx-sp base ! big fx-big @ max fx-bsp!
            end
        end
    end
end

#mz-row [*, pc | outs:MemOut] -> [*]
# What a return leaves, from the state at it: into outs.
word mz-row
    let pc outs in
        mz-nstk @ for i in
            outs i MemOut.[] mz-stk @ i 8 * + @ let o:MemOut v in
                o MemOut.size 0 fill-bytes
                v mv-mem? if
                    v mv-site let s in
                        mz-site @ s MemSite.[] s mz-state let r:MemSite st in
                            r.kind@ MB_INPUT == if MO_INPUT o.kind! r.a@ o.i! v mv-off o.off!
                            elif r.kind@ MB_HELD == if
                                mz-site @ r.a@ MemSite.[] let b:MemSite in
                                    b.kind@ MB_INPUT == st MS_GIVEN == and if
                                        MO_HELD o.kind! b.a@ o.i! r.b@ o.off! v mv-off o.plus!
                                    end
                                end
                            elif v mv-off 0 == st MS_LIVE band 0 != and st MS_FREED MS_GIVEN bor band 0 == and if MO_NEW o.kind! st MS_NONE band o.plus!
                            elif st MS_NONE == if MO_NUM o.kind! end
                        end
                    end
                elif v mv-tag MV_WORDS == if MO_WORDS o.kind!
                elif v mv-tag MV_NUM == if MO_NUM o.kind! v 8 sar o.i!
                elif v mv-tag MV_SOME == if MO_SOME o.kind!
                elif v mv-tag MV_NONZERO == v mv-tag MV_ERR == or if
                    MO_SOME o.kind!
                    v 15 band MV_NONZERO == v mv-tag MV_ERR == or if
                        mz-nstk @ for j in
                            mz-stk @ j 8 * + @ v mv-site 0 mv-mem == if
                                v mv-tag MV_ERR == if MO_ERR else MO_FLAG end o.kind! j o.i! break
                            end
                        end
                    end
                end
            end
        end
    end
end

#mz-same-out? [*, a:MemOut | b:MemOut] -> [* | flag]
word mz-same-out?
    let a:MemOut b:MemOut in
        a.kind@ b.kind@ == a.i@ b.i@ == and a.off@ b.off@ == and a.plus@ b.plus@ == and
    end
end

global mz-rows              # the returns' MemOuts, one row after the other
global mz-nrows
global mz-w                 # the results of a row

#mz-at [*, row | column] -> [* | out:MemOut]
word mz-at let i j in mz-rows @ i mz-w @ * j + MemOut.[] end end

#mz-null-in? [*, row | column] -> [* | flag]
word mz-null-in? mz-at let o:MemOut in o.kind@ MO_NUM == o.i@ 0 == and end end

#mz-says? [*, column | of] -> [* | flag]
# The column is 0 exactly in the returns where the column `of` is a number.
word mz-says?
    let f j in
        f j == if 0 ret end
        mz-nrows @ for i in
            i j mz-at MemOut.kind@ MO_NUM == i f mz-null-in? != if 0 ret end
        end
        1
    end
end

#mz-says-err? [*, column | of] -> [* | flag]
# The column is 0 exactly in the returns where the column `of` is memory: an error.
word mz-says-err?
    let f j in
        f j == if 0 ret end
        mz-nrows @ for i in
            i j mz-at MemOut.kind@ MO_NUM == i f mz-null-in? == if 0 ret end
        end
        1
    end
end

#mz-column [*, fact:MemFact | column] -> [*]
# What the word leaves there, from all its returns.
word mz-column
    let f:MemFact j in
        0 j mz-at f.outs@ j MemOut.[] let v:MemOut o:MemOut in
            1 0 let same tells in
                mz-nrows @ for i in
                    i j mz-at let x:MemOut in
                        x v mz-same-out? not if 0 same! end
                        x.kind@ MO_FLAG == x.kind@ MO_ERR == or if 1 tells! end
                    end
                end
                v.kind@ MO_FLAG == v.kind@ MO_ERR == or if
                    1 let all in
                        mz-nrows @ for i in
                            i j mz-at let x:MemOut in
                                x v mz-same-out? not if
                                    x.kind@ MO_NUM == i v.i@ mz-at MemOut.kind@ let k in k 0 != k MO_NEW != and end and not if 0 all! end
                                end
                            end
                        end
                        all if f j v.i@ v.kind@ MO_FLAG == if MV_NONZERO else MV_ERR end mz-tell+ MO_SOME o.kind! ret end
                    end
                end
                tells if MO_SOME o.kind! ret end
                same if v.kind@ MO_NUM == if MO_SOME o.kind! else v o MemOut.size copy-bytes end ret end
            end
            # (new memory, or 0 where there is none)
            1 1 1 0 let fresh numbers oneinput nulls in
                mz-nrows @ for i in
                    i j mz-at let x:MemOut in
                        x.kind@ MO_NEW != x.kind@ MO_NUM != and if 0 fresh! end
                        x.kind@ MO_NUM != x.kind@ MO_SOME != and if 0 numbers! end
                        x.kind@ MO_INPUT != x.i@ v.i@ != or if 0 oneinput! end
                    end
                end
                numbers if MO_SOME o.kind! ret end
                oneinput if MO_INPUT o.kind! v.i@ o.i! MV_NO_OFF o.off! ret end
                fresh not if ret end
                # (a flag that says which, and as well a length that is 0 there)
                0 let said in
                    mz-w @ for k in
                        k j mz-says? if f k j MV_NONZERO mz-tell+ 1 said! end
                        k j mz-says-err? if f k j MV_ERR mz-tell+ 1 said! end
                    end
                    said if MO_NEW o.kind! ret end
                end
                1 let all0 in
                    mz-nrows @ for i in
                        i j mz-at MemOut.kind@ MO_NUM == i j mz-null-in? not and if 0 all0! end
                        mz-w @ for k in
                            i k mz-at let x:MemOut in x.kind@ MO_FLAG == x.i@ j == and if 1 nulls! end end
                        end
                    end
                    all0 nulls or if MO_NEW o.kind! end
                end
            end
        end
    end
end

#mz-doubt [*, fact:MemFact | column] -> [*]
# New memory that may be nothing, a number left next to it that may say so, and
# no way to see how: not known.
word mz-doubt
    let f:MemFact j in
        f.outs@ j MemOut.[] let o:MemOut in
            o.kind@ MO_NEW != if ret end
            f.ntells@ for q in f.tells@ q 24 * + 8 + @ j == if ret end end
            0 let null in
                mz-nrows @ for i in i j mz-at let x:MemOut in x.kind@ MO_NUM == x.plus@ or if 1 null! end end end
                null not if ret end
            end
            mz-w @ for k in k j != if f.outs@ k MemOut.[] MemOut.kind@ MO_SOME == if o MemOut.size 0 fill-bytes ret end end end
        end
    end
end

#mz-place [*, what, site | at:LogOp] -> [*]
# What was found, one message for each call that made memory.
word mz-place
    let what s at:LogOp in
        what MW_WORDS == if mz-nosite @ else mz-site @ s MemSite.[] end let r:MemSite in
            what MW_WORDS == if mz-ops @ s mz-made-of LogOp.[]
            else
                mz-site @ s mz-base MemSite.[] let b:MemSite in
                    b.kind@ MB_MADE == if mz-ops @ b.a@ LogOp.[] else 0 end
                end
            end let made:LogOp in
                what MW_BACK > what MW_WORDS < and if MW_LEAK else what end let sort in
                    mz-pln @ while dup 0 > do
                        1 - dup mz-pl @ swap MemPlace.[] let p:MemPlace in
                            p.entry@ mz-e @ != if break end
                            p.what@ sort == if
                                made if p.op@ made == else p.at@ LogOp.line@ at.line@ == end if
                                    1 what shl p.whats@ bor p.whats! drop ret
                                end
                            end
                        end
                    end
                    drop
                    mz-pl mz-pln mz-plcap MemPlace.size sr-room
                    mz-pl @ mz-pln @ MemPlace.[] let p:MemPlace in
                        mz-e @ p.entry! sort p.what! at p.at! made p.op! r.freed@ p.freed! 1 what shl p.whats! r.kind@ MB_HELD == p.held!
                        made if mz-loop @ made mz-ops @ - LogOp.size / + u8@ else 0 end p.rounds!
                    end
                    mz-pln 1 +!
                end
            end
        end
    end
end

#mz-finish [* | fact:MemFact] -> [*]
# What the returns say: the fact, and what is lost there.
word mz-finish
    0 0 0 let f:MemFact rows held first in
        mz-n @ 1 + for i in mz-exit @ i 8 * + @ if rows 1 + rows! end end
        rows 0 == if 1 f.ends! ret end
        -1 mz-w! 0 mz-nrows!
        # (what is held in an input's cells and freed by every return: how often)
        mz-nsites @ 8 * 8 + mz-take held! held mz-nsites @ 8 * 0 fill-bytes
        mz-nin @ 8 * 8 + mz-take let how in
            how mz-nin @ 8 * 0 fill-bytes
            mz-n @ 1 + for i in
                mz-exit @ i 8 * + @ dup if
                    mz-load
                    mz-w @ 0 < if mz-nstk @ mz-w! rows mz-w @ * MemOut.size * 8 + mz-take mz-rows! end
                    mz-w @ mz-nstk @ != if MZ_PATHS mz-fail ret end
                    i mz-nrows @ 0 mz-at mz-row
                    mz-nrows 1 +!
                    i mz-n @ 1 - min mz-pc!
                    mz-nsites @ for s in
                        mz-site @ s MemSite.[] mz-st @ s + u8@ let r:MemSite st in
                            r.kind@ MB_INPUT == if how r.a@ 8 * + dup @ s mz-state bor ! end
                            r.kind@ MB_HELD == st MS_FREED == and if held s 8 * + 1 +! end
                            r.kind@ MB_MADE == st MS_LIVE band 0 != and st MS_FREED MS_GIVEN bor band 0 == and if
                                mz-stk @ mz-nstk @ s mz-reached-in? mz-e @ mz-main? or not if MW_LEAK s mz-report end
                            end
                            # (what main leaves goes to nobody)
                            r.kind@ MB_HELD != st MS_FREED == and mz-e @ mz-main? not and if
                                mz-nstk @ for j in mz-stk @ j 8 * + @ let v in v mv-mem? v mv-site s == and if MW_BACK s mz-report break end end end
                            end
                        end
                    end
                else drop end
            end
            f mz-nin @ mz-w @ mz-room
            0 f.nheld! 0 f.ntells!
            mz-w @ for j in f j mz-column end
            mz-w @ for j in f j mz-doubt end
            mz-nin @ for i in
                how i 8 * + @ MS_NONE -1 bxor band let st in
                    st MS_FREED == if MU_FREE elif st MS_LIVE != st 0 != and if MU_KEEP else mz-mode @ i 8 * + @ MU_KEEP min end
                end
                f.ins@ i 8 * + swap !
            end
        end
        mz-nsites @ for s in
            held s 8 * + @ rows == if
                mz-site @ s MemSite.[] let r:MemSite in
                    mz-site @ r.a@ MemSite.[] let b:MemSite in
                        b.kind@ MB_INPUT == if
                            f.held@ 0 == if 32 16 * halloc f.held! end
                            f.nheld@ 32 < if
                                f.held@ f.nheld@ 16 * + let p in p b.a@ ! p 8 + r.b@ ! end
                                f.nheld@ 1 + f.nheld!
                            end
                        end
                    end
                end
            end
        end
    end
end

#mz-main? [* | entry:Entry] -> [* | flag]
word mz-main? let e:Entry in e.name@ e.name_len@ "main" s= end end

#mz-got [* | fact:MemFact] -> [*]
# What the code shows, a bit each, before the comment is asked.
word mz-got
    let f:MemFact in
        0 0 let new old in
            f.nout@ 60 min for i in
                f.outs@ i MemOut.[] MemOut.kind@ let k in
                    k MO_NEW == if 1 i shl new bor new! end
                    k MO_INPUT == k MO_HELD == or if 1 i shl old bor old! end
                end
            end
            new f.got_new! old f.got_old!
        end
        0 0 let freed used in
            f.nin@ 60 min for i in
                f.ins@ i 8 * + @ let k in
                    k MU_FREE == if 1 i shl freed bor freed! end
                    k MU_READ == k MU_WRITE == or if 1 i shl used bor used! end
                end
            end
            freed f.got_free! used f.got_used!
        end
    end
end

#mz-begin [*] -> [*]
# Before the definitions are gone through.
word mz-begin
    mz-on @ 0 == if ret end
    mz-roots-make
    mz-stk @ 0 == if
        MZ_CELLS 8 * let n in
            n halloc mz-stk! n halloc mz-rs! n halloc mz-fr! n halloc mz-fs!
            n halloc mz-args! n halloc mz-res! n halloc mz-mode!
        end
        MZ_SITES MemSite.size * halloc mz-site!
        MZ_SITES halloc mz-st! MZ_SITES halloc mz-add!
        MemSite.size halloc dup MemSite.size 0 fill-bytes mz-nosite!
        MemFact.size halloc dup MemFact.size 0 fill-bytes mz-none! mz-none @ -1 MemFact.nin!
    end
    mz-tab @ if mz-tab @ hfree end
    nwords @ 8 * halloc dup nwords @ 8 * 0 fill-bytes mz-tab! nwords @ mz-tabn!
    0 mz-pln!
end

#mz-walk [* | nin] -> [*]
# The definition kd-walk was given.
word mz-walk
    kw-e @ mz-fact let nin f:MemFact in
        f 0 == if ret end
        f.walked@ if ret end
        1 f.walked!
        kw-e @ mz-e! kw-ops @ mz-ops! kw-n @ mz-n! kw-seen @ mz-seen! kw-tgt @ mz-tgt! kw-sdep @ mz-sdep! kw-end @ mz-end!
        nin f.nin@ max mz-nin!
        0 f.why!
        mz-n @ 0 == if ret end
        mz-nin @ 60 > if MZ_BIG f.why! ret end
        0 mz-bad! 0 mz-nstk! 0 mz-nrs! 0 mz-nfr! 0 mz-ncells! 0 mz-nsites! 0 mz-repn!
        fx-sp @ fx-bsp @ let base big in
            mz-n @ 1 + mz-take mz-loop! mz-loops
            f mz-note-calls
            mz-n @ 1 + 8 * mz-take mz-inst! mz-inst @ mz-n @ 1 + 8 * 0 fill-bytes
            mz-n @ 1 + 8 * mz-take mz-exit! mz-exit @ mz-n @ 1 + 8 * 0 fill-bytes
            mz-n @ 1 + mz-take mz-pend! mz-pend @ mz-n @ 1 + 0 fill-bytes
            mz-nin @ for i in
                mz-mode @ i 8 * + 0 !
                MB_INPUT i 0 mz-site-of let s in s MS_LIVE mz-state! s 0 mv-mem mz-push end
            end
            mz-n @ mz-low!
            0 mz-go
            0 let steps in
                while mz-low @ mz-n @ < mz-bad @ not and do
                    mz-low @ let pc in
                        pc 1 + mz-low!
                        mz-pend @ pc + u8@ if
                            mz-pend @ pc + 0 u8!
                            pc mz-op
                            steps 1 + steps!
                            # (it does not settle)
                            steps mz-n @ 60 * > if MZ_ROUNDS mz-fail end
                        end
                    end
                end
            end
            mz-bad @ not if f mz-finish end
            mz-bad @ if
                mz-bad @ f.why!
                f.known@ if f f.nin@ f.nout@ mz-room else -1 f.nin! end
            else
                f.ends@ not if 1 f.known! f mz-got end
                mz-repn @ for i in
                    mz-rep @ i 24 * + let p in p @ p 8 + @ mz-ops @ p 16 + @ LogOp.[] mz-place end
                end
            end
            fx-sp base ! big fx-big @ max fx-bsp!
        end
        f.known@ if
            kw-e @ mz-read
            fx-ok @ fx-in @ f.nin@ == and fx-out @ f.nout@ == and if kw-e @ f mz-fact-marks end
        end
    end
end

# ---- What is told

#mz-few? [* | entry:Entry] -> [* | flag]
# The word runs a limited number of times: it is main, or called only by such
# words, and not in a loop of MZ_FEW rounds or more.
word mz-few?
    let e in
        e mz-main? if 1 ret end
        e mz-fact let f:MemFact in
            f 0 == if 0 ret end
            f.few@ if f.few@ 1 == ret end
            f.addressed@ f.callers@ 0 == or if 2 f.few! 0 ret end
            3 f.few!
            1 let r in
                f.callers@ let q:MemCall in
                    while q r and do
                        q.loops@ MZ_FEW >= if 0 r! elif q.by@ mz-few? not if 0 r! end
                        q.next@ q!
                    end
                end
                r if 1 else 2 end f.few!
                r
            end
        end
    end
end

#mz-tb-made [*, op:LogOp | held:flag] -> [*]
# "the memory `halloc` makes", "memory held by what `strbuf_new` makes".
word mz-tb-made
    let o:LogOp held in
        o not if "the memory" tb-append ret end
        held if "memory held by what `" else "the memory `" end tb-append o.a@ o.n@ fx-source-name tb-append "` makes" tb-append
    end
end

#mz-tell [* | place:MemPlace] -> [*]
word mz-tell
    let p:MemPlace in
        p.entry@ mz-own? not if ret end
        p.what@ MW_LEAK == p.freed@ 0 == and if
            p.whats@ 1 MW_ROUND shl band 0 != let round in
                # (what a program makes once or a few times is given back when it ends)
                round p.rounds@ MZ_FEW >= and not if p.entry@ mz-few? if ret end end
            end
            p.whats@ 1 MW_ROUND shl band 0 == mz-on @ 2 band 0 == and if ret end
        end
        # (made anew where a flag may say that it is the first time)
        p.what@ MW_LEAK == p.freed@ and p.whats@ 1 MW_LEAK shl band 0 == and mz-on @ 2 band 0 == and if ret end
        p.what@ MW_LEAK == if p.op@ else p.at@ end let o:LogOp in
            ct-tb-n @ let s in
                p.what@ match
                    [1] =>
                        p.op@ p.held@ mz-tb-made p.op@ if " (line " tb-append p.op@ LogOp.line@ tb-dec ")" tb-append end
                        " is used after it was freed on line " tb-append p.freed@ tb-dec
                    [2] =>
                        p.op@ p.held@ mz-tb-made p.op@ if " (line " tb-append p.op@ LogOp.line@ tb-dec ")" tb-append end
                        " is freed twice: it was freed on line " tb-append p.freed@ tb-dec
                    [3] =>
                        "the word returns " tb-append p.op@ p.held@ mz-tb-made " after freeing it on line " tb-append p.freed@ tb-dec
                    [7] =>
                        p.op@ LogOp.kind@ 2 == if "a string literal (line " tb-append p.op@ LogOp.line@ tb-dec ") is freed: it is a part of the program" tb-append
                        else
                            "the result of `" tb-append p.op@ LogOp.a@ p.op@ LogOp.n@ fx-source-name tb-append "` (line " tb-append p.op@ LogOp.line@ tb-dec
                            ") is freed: it is the word's own buffer, which a later call overwrites" tb-append
                        end
                    [_] =>
                        p.freed@ if
                            p.op@ p.held@ mz-tb-made " is freed on line " tb-append p.freed@ tb-dec
                            p.whats@ 1 MW_LEAK shl band if ", but not on the way that ends on line " tb-append p.at@ LogOp.line@ tb-dec
                            else ", but not on each way: line " tb-append p.at@ LogOp.line@ tb-dec " makes it anew" tb-append end
                        elif p.whats@ 1 MW_ROUND shl band if
                            p.op@ p.held@ mz-tb-made " in each round of the loop is never freed" tb-append
                        else
                            p.op@ p.held@ mz-tb-made " is never freed" tb-append
                        end
                end
                "memory" s tb-take str-text o.file@ o.line@ o.col@ o.kind@ 3 == if o kw-op-length else 1 end lint-report
            end
        end
    end
end

#mz-report-all [*] -> [*]
# The messages, in the order of the definitions.
word mz-report-all
    mz-on @ 0 == if ret end
    mz-on @ 3 band if
        -1 let last in
            begin
                0 let next in
                    mz-pln @ for i in
                        mz-pl @ i MemPlace.[] MemPlace.entry@ let e in e last > next 0 == e next < or and if e next! end end
                    end
                    next 0 == if break end
                    mz-pln @ for i in mz-pl @ i MemPlace.[] let p:MemPlace in p.entry@ next == if p mz-tell end end end
                    next last!
                end
            again
        end
    end
    mz-on @ 2 band if mz-tell-unfollowed end
    mz-on @ 4 band if mz-check-marks end
end

#mz-own? [* | entry:Entry] -> [* | flag]
# A word of the program, not of the library.
word mz-own? lw-rec Def.file@ dup own-file? swap main-file @ == or end

#mz-tb-why [* | fact:MemFact] -> [*]
# Why the word was not followed.
word mz-tb-why
    let f:MemFact in
        f.why@ mz-why-text tb-append
        f.why_at@ let o:LogOp in
            o if
                " (line " tb-append o.line@ tb-dec
                o.kind@ 3 == if ": `" tb-append o.a@ o.n@ fx-source-name tb-append "`" tb-append end
                ")" tb-append
            end
        end
    end
end

#mz-why-text [* | why] -> [*, addr | n]
word mz-why-text
    match
        [1] => "it is too big"
        [3] => "ways that meet have different locals or return stacks"
        [4] => "a local's place is not known"
        [5] => "the return stack is not known"
        [7] => "an instruction the check does not know"
        [8] => "its loops do not settle"
        [9] => "it runs code whose effect is not known"
        [10] => "a loop leaves or takes cells in each round"
        [11] => "its returns leave different depths"
        [_] => "its stack is not known"
    end
end

#mz-tell-unfollowed [*] -> [*]
# How many of the program's words the check says nothing of (-v: which, and why).
word mz-tell-unfollowed
    0 0 let left all in
        mz-tabn @ for i in
            mz-tab @ i 8 * + @ dict i Entry.[] let f:MemFact e:Entry in
                f if f.walked@ f.why@ or else 0 end if
                    e mz-own? if
                        all 1 + all!
                        f.why@ if
                            left 1 + left!
                            opt-verbose @ 1 >= if
                                ct-tb-n @ let s in
                                    "[note] not followed: '" tb-append e.name@ e.name_len@ fx-source-name tb-append
                                    "' (" tb-append e lw-rec let r:Def in r.file@ file-abs-path str-text tb-append ":" tb-append r.line@ tb-dec end
                                    "): " tb-append f mz-tb-why "\n" tb-append
                                    s tb-take str-text notice-out
                                end
                            end
                        end
                    end
                end
            end
        end
        left if
            ct-tb-n @ let s in
                "[note] -W memory: " tb-append left tb-dec " of " tb-append all tb-dec " words were not followed" tb-append
                opt-verbose @ 1 < if " (names with -v)" tb-append end "\n" tb-append
                s tb-take str-text notice-out
            end
        end
    end
end

#mz-mark-told [*, entry:Entry, out:flag, cell, text | text-n] -> [*]
# A mark that is missing or wrong: "WORD: NAME text".
word mz-mark-told
    let e out k ta tn in
        ct-tb-n @ let s in
            "'" tb-append e Entry.name@ e Entry.name_len@ fx-source-name tb-append "': `" tb-append
            out k mz-item-said tb-append
            "` " tb-append ta tn tb-append
            "memory-marks" s tb-take str-text e lw-rec let r:Def in r.file@ r.line@ r lw-col 4 end lint-report
        end
    end
end

#mz-check-marks [*] -> [*]
# The effect comments' own and tmp against what the words' code shows (for the
# words other files may use).
word mz-check-marks
    mz-tabn @ for i in
        mz-tab @ i 8 * + @ dict i Entry.[] let f:MemFact e:Entry in
            f if f.got_new@ f.got_old@ or f.got_free@ or f.got_used@ or else 0 end if
                e.name@ e.name_len@ fx-source-name drop u8@ '_' != e lw-rec Def.line@ 0 > and if
                    e mz-read
                    fx-ok @ fx-in @ f.nin@ == and fx-out @ f.nout@ == and if e f mz-check-word end
                end
            end
        end
    end
end

#mz-check-word [*, entry:Entry | fact:MemFact] -> [*]
word mz-check-word
    let e f:MemFact in
        f.nout@ 60 min for i in
            1 i shl let b in
                f.got_new@ b band f.own_out@ b band 0 == and if
                    e 1 i f.tmp_out@ b band if "is new memory that the caller has to free: `own`, not `tmp`" else "is new memory that the caller has to free: mark it `own`" end mz-mark-told
                end
                # (an input that is given and comes back is the caller's again)
                f.got_old@ b band f.own_out@ b band and if
                    f.outs@ i MemOut.[] drop
                    f.own_in@ 0 == if e 1 i "is a part of an input: no `own`" mz-mark-told end
                end
            end
        end
        f.nin@ 60 min for i in
            1 i shl let b in
                f.got_free@ b band f.own_in@ b band 0 == and e Entry.name@ e Entry.name_len@ mz-freer? not and if
                    e 0 i "is freed by the word: mark it `own`" mz-mark-told
                end
                f.got_used@ b band f.own_in@ b band and f.own_out@ 0 == and if
                    e 0 i "is only used, and still the caller's: no `own`" mz-mark-told
                end
            end
        end
    end
end

#mz-freer? [*, name | name-len] -> [* | flag]
# A word whose name says that it frees.
word mz-freer?
    fx-source-name let a n in
        a n "free" ends_with? a n "free" s= or a n "realloc" ends_with? or a n "_close" ends_with? or
    end
end
