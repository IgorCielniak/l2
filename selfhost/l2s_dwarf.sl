# l2s's debug information of macros: with --debug the code of a macro's
# expansion has the lines of the macro's body, in a function of the macro's
# name inlined where it was called (DWARF's inlined subroutines), so that a
# debugger shows the macro as a frame and steps into it or over it.
#
# While the code is written, a %line of an expansion's token is followed by
# `;%l2at N`, N the expansion the code is of (an id into dw-tab, from 1);
# the frame pass (frame-table) gives N to the rows of lines, and dw-subs
# writes the functions they make.
#
# A token a macro was given (an argument, or what the macro read after its
# name) is the caller's: its lines and its frames are those of the text it
# was written in, so an expansion may be in several pieces, each an inlined
# function of its own.
#
# Where a macro is called on a line with no code of its own before it, a nop
# is the call's: a breakpoint at the line has a place, and a debugger comes
# to the call before it goes into the macro.
#
# The locals (with, let and a named for's index) are variables: a %line is
# followed by `;%l2at N SET` too, SET what the code after it sees (dw-see,
# an id into dw-sets).  Where that changes a span starts, and each span is a
# block of the word's (dw-children) with its locals, each one's place found
# from rbp's chain of frames or r13.  The frames open there also give the
# caller's rbp and r13 (dw-cfa-frames), so its locals are known in a callee.

# A macro's expansion.
struct DwExp
    field region Region*
    field up int            # the expansion it was called in (an id, 0: none)
    field name ptr          # the macro's name
    field len int
    field path ptr          # its path (as %line has it)
    field path_len int
    field line int
    field cpath ptr         # the call's
    field cpath_len int
    field cline int
    field fn int            # the macro's function (an id, 0: not made)
    field used int          # code of it was written
end

# A file's path, as %line has it.
struct DwPath
    field file File*
    field path ptr
    field len int
end

# A row of lines.
struct DwRow
    field id int            # its expansion
    field sub int           # how many words' code started before it
    field spans int         # how many spans did, and whether the last one
    field span int          # starts where the row does
end

# A local the code at a place sees (DwSet).
struct DwVar
    field name ptr          # its name (a copy)
    field len int
    field kind int          # 0 a cell, 1 a str's two cells, 2 a for loop's index
    field out int           # the frames between the code and its own (a loop's:
                            # the cells between r13 and its counter)
    field cell int          # its cell of the frame
    field type int          # its type (see dw-type-label)
end

# The types of locals and of structs' fields.
const DW_T_CELL 0       # a number
const DW_T_WITH 1       # a with block's cell: a number (its name reads as its address)
const DW_T_STR 2
const DW_T_PTR 3
const DW_T_FLOAT 4
const DW_T_CHARS 5      # an address of characters
const DW_T_CHAR 6
const DW_T_SMALL 7      # and on: u8 i8 u16 i16 u32 i32 f32
const DW_T_BYTE 14      # one of bytes without a type
const DW_T_STRUCT 16    # and 2 for each struct: it, and an address of it
const DW_T_KIND 0x40000000      # and the kind's id: an enum, or a set of bits

# What the code at a place sees: its locals, the innermost first.
struct DwSet
    field first int         # the first one (in dw-vars), and how many
    field count int
    field frames int        # the frames the word has open there, or the cells
end                         # its loops have on the return stack * 65536

# Where what the code sees changes.
struct DwSpan
    field set int           # what it sees from here on (an id into dw-sets, 0: nothing)
    field sub int           # how many words' code started before it
end

global dw-row-at        # the output's first row not written
global dw-vars          # the locals (a buffer of DwVar)
global dw-vars-len
global dw-vars-cap
global dw-sets          # the sets of them (a buffer of DwSet)
global dw-sets-len
global dw-sets-cap
global dw-set           # the last %line's (an id, from 1; 0: none)
global dw-spans         # the frame pass: the spans (a buffer of DwSpan),
global dw-spans-len
global dw-spans-cap
global dw-see-at        # the set the code is in, and the last span's
global dw-see-last
global dw-span          # the output's first span not written
sized_global dw-cfas 96  # two frames of the CFI (PfCfa)
global dw-span-new      # a span starts at the code read
global dw-ptr           # the expansions (a buffer of DwExp)
global dw-len
global dw-cap
global dw-now           # the expansion of the last %line (0: none)
global dw-at            # the frame pass: the expansion the code is of,
global dw-last          # that of the last row,
global dw-rows          # and each row's (a buffer of DwRow)
global dw-rows-len
global dw-rows-cap
global dw-out-file      # the line program's file and line (0: at its start)
global dw-out-line
global dw-fns           # how many macros' functions there are
global dw-line-a        # that line: its path (an address) and number
global dw-line-l
global dw-line-on       # and where the code after it starts in the output
global dw-paths         # the files' paths, as %line has them (a buffer of DwPath)
global dw-paths-len
global dw-paths-cap
global dw-path-at       # the last one asked for

#dw-rec [* | id:int] -> [* | q:DwExp]
word dw-rec 1 - dw-ptr @ as DwExp swap DwExp.[] end

#dw-path-make [* | file:File] -> [*]
# The file's path added to dw-paths, its \ and " escaped.
word dw-path-make
    let f in
        f file-abs-path norm-path str-text
        let a n in
            n 2 * 8 + ct-alloc 0
            let out k in
                n for i in
                    a i + u8@
                    dup '\\' == over '"' == or if '\\' out k + swap u8! k 1 + k! end
                    out k + swap u8! k 1 + k!
                end
                dw-paths DwPath.size oa-room
                dw-paths @ dw-paths-len @ +
                let p:DwPath in f p.file! out p.path! k p.len! end
                DwPath.size dw-paths-len+!
            end
        end
    end
end

#dw-path [* | file:File] -> [*, addr:ptr | n:int]
# The file's path as %line has it (always the same address).
word dw-path
    let f in
        dw-path-at @ dw-paths-len @ < if dw-paths @ dw-path-at @ + DwPath.file@ f != else 1 end if
            0
            while dup dw-paths-len @ < if dup dw-paths @ + DwPath.file@ f != else 0 end do DwPath.size + end
            dup dw-path-at!
            dw-paths-len @ >= if f dw-path-make end
        end
        dw-paths @ dw-path-at @ + dup DwPath.path@ swap DwPath.len@
    end
end

#dw-place [* | addr:ptr] -> [*, path:ptr, path-n:int | line:int]
# Where the byte's text was written (0 0 0: nowhere).
word dw-place
    addr-place
    let f a in
        f 0 == if 0 0 0 ret end
        f dw-path f a file-line-of
    end
end

# ---- The locals the code sees

#dw-var [* | i:int] -> [* | v:DwVar]
word dw-var dw-vars @ as DwVar swap DwVar.[] end

#dw-set-rec [* | id:int] -> [* | s:DwSet]
word dw-set-rec 1 - dw-sets @ as DwSet swap DwSet.[] end

#dw-set-has? [*, id:int, name:ptr | n:int] -> [* | v:DwVar]
# The set's local of that name (0: none).
word dw-set-has?
    let id a n in
        id 0 == if 0 ret end
        id dw-set-rec
        let q:DwSet in
            q.count@ for i in
                q.first@ i + dw-var
                let v:DwVar in v.name@ v.len@ a n s= if v ret end end
            end
        end
        0
    end
end

#dw-see [*, first:int, name:ptr, n:int, kind:int, type:int, out:int | cell:int] -> [*]
# A local added to the set begun (its first in dw-vars), but one of a name
# seen already (it is hidden).
word dw-see
    let first a n k t d c in
        dw-vars-len @ DwVar.size / first - for i in
            first i + dw-var
            let v:DwVar in v.name@ v.len@ a n s= if ret end end
        end
        # (the last set's copy of the name)
        dw-set @ a n dw-set-has?
        let old:DwVar in
            dw-vars DwVar.size oa-room
            dw-vars @ dw-vars-len @ +
            let v:DwVar in
                old if old.name@ else n halloc dup a n memmove end v.name!
                n v.len! k v.kind! d v.out! c v.cell! t v.type!
            end
        end
        DwVar.size dw-vars-len+!
    end
end

#dw-see-loop [*, first:int | i:int] -> [*]
# The index of the open for loop i (none for one with no name, or one whose
# counter's place is not known).
word dw-see-loop
    let first i in
        i li-rec
        let r:Loop in
            r.name_len@ 0 == r.label@ 0 < or r.lost@ li-unk @ != or if ret end
            r.kept@ r.label@ li-marked? or not if ret end
            li-rd @ r.depth@ -
            li-n @ i 1 + - for j in i 1 + j + li-rec Loop.label@ li-marked? if 1 + end end
            let off in first r.name@ r.name_len@ 2 DW_T_CELL off 0 dw-see end
        end
    end
end

#dw-members [*, name:ptr | n:int] -> [* | members:List]
# The members of enum.sl's type of that name: maps {name value ...} (0: none).
word dw-members
    ct-tb-n @
    let a n b in
        "enum.type:" tb-append a n tb-append b tb-take str-text
        let ka kn in
            pm-store ka kn pm-get
            let m in m if m "members" pm-get else 0 end end
        end
    end
end

#dw-named-members [* | kind:int] -> [* | members:List]
# An enum's or bits type's.
word dw-named-members kd-name dw-members end

#dw-kind-type [* | kind:int] -> [* | type:int]
# The type of a cell of the kind (-1: none).
word dw-kind-type
    let k in
        k 0 < if DW_T_CELL ret end
        while k kd-form dup 4 == swap 9 == or if k kd-base k != else 0 end do k kd-base k! end
        k kd-form
        let f in
            f 3 == if DW_T_FLOAT ret end
            f 5 == if
                k kd-ent Kind.struct@
                let s in s if s 1 - 2 * DW_T_STRUCT + 1 + else DW_T_PTR end ret end
            end
            f 7 == f 8 == or if k dw-named-members if k DW_T_KIND + else DW_T_CELL end ret end
            f 2 == if DW_T_PTR else DW_T_CELL end
        end
    end
end

#dw-see-local [*, first:int | i:int] -> [*]
# The local i of a with or let block (a str's parts, NAME.ptr and NAME.len,
# are its own cells).
word dw-see-local
    let first i in
        i locals entry
        let e:Local in
            # (hidden: a defer's body does not see it, dfr-hide)
            e.name_len@ 0x4000000000000000 band if ret end
            e.name@ e.name_len@ '.' oa-chr 0 >= if ret end
            first e.name@ e.name_len@ e.flags@ 2 band 0 !=
            e.flags@ 2 band if DW_T_STR elif e.flags@ 1 band if e.kind_id@ dw-kind-type else DW_T_WITH end
            wdepth @ e.depth@ - e.cell@ dw-see
        end
    end
end

#dw-same? [*, a:DwSet | b:DwSet] -> [* | flag:flag]
word dw-same?
    let a:DwSet b:DwSet in
        a.count@ b.count@ != a.frames@ b.frames@ != or if 0 ret end
        a.count@ for i in
            a.first@ i + dw-var b.first@ i + dw-var
            let v:DwVar w:DwVar in
                v.name@ w.name@ != v.kind@ w.kind@ != or v.out@ w.out@ != or v.cell@ w.cell@ != or v.type@ w.type@ != or if 0 ret end
            end
        end
        1
    end
end

#dw-open-frames [*] -> [* | n:int]
# The frames open in the word, or with none the cells of its loops (as
# DwSet has them; what the word put there before its first loop is not
# known).
word dw-open-frames
    wdepth @ if wdepth @ ret end
    li-n @ li-floor @ > not if 0 ret end
    li-floor @ li-rec
    let r:Loop in
        r.lost@ li-unk @ != if 0 ret end
        li-rd @ r.depth@ - 1 + r.kept@ +
        li-n @ li-floor @ - for i in li-floor @ i + li-rec Loop.label@ li-marked? if 1 + end end
        0 max 0xffff min 16 shl
    end
end

#dw-seen [*] -> [* | id:int]
# The set of the locals the code written here sees (0: none).
word dw-seen
    nlocals @ floor @ - wdepth @ or li-n @ li-floor @ - or 0 == if 0 ret end
    dw-vars-len @ DwVar.size /
    let first in
        nlocals @ 1 - li-n @ 1 -
        # (the innermost first, the loops between the blocks)
        let i j in
            begin
                # (the names of a block not entered yet)
                while i floor @ >= if i locals entry Local.depth@ wdepth @ > else 0 end do i 1 - i! end
                i floor @ < j li-floor @ < and if break end
                j li-floor @ < if 0 elif i floor @ < if 1 else
                    j li-rec Loop.withs@ i locals entry Local.depth@ >=
                end
                if first j dw-see-loop j 1 - j! else first i dw-see-local i 1 - i! end
            again
        end
        dw-sets DwSet.size oa-room
        dw-sets @ dw-sets-len @ +
        let q:DwSet in
            first q.first! dw-vars-len @ DwVar.size / first - q.count! dw-open-frames q.frames!
            q.count@ q.frames@ or 0 == if 0 ret end
            dw-set @ if q dw-set @ dw-set-rec dw-same? else 0 end if
                first DwVar.size * dw-vars-len! dw-set @ ret
            end
        end
        DwSet.size dw-sets-len+!
        dw-sets-len @ DwSet.size /
    end
end

#dw-loop-named [* | r:Loop] -> [*]
# A named loop keeps what its index is read from, read or not.
word dw-loop-named
    let r:Loop in
        opt-debug @ r.name_len@ 0 != and r.label@ 0 >= and r.kept@ not and if
            r.label@ li-mark li-used 1 !
        end
    end
end

# ---- The lines

#dw-line [*, path:ptr, path-n:int, line:int, id:int | set:int] -> [*]
# A %line: the code after it is that line's, of the expansion (0: of no
# macro's), and sees the set's locals.
word dw-line
    ct-tb-n @
    let a n l id set s in
        "%line " tb-append l tb-dec "+0 \"" tb-append a n tb-append '"' tb-byte
        ct-tb s + ct-tb-n @ s - say
        s ct-tb-n swap !
        a dw-line-a! l dw-line-l! id dw-now! set dw-set!
        id set or if
            ";%l2at " tb-append id tb-dec
            set if ' ' tb-byte set tb-dec end
            ct-tb s + ct-tb-n @ s - say
            s ct-tb-n swap !
        end
        on @ dw-line-on!
    end
end

#dw-line-of [*, path:ptr, path-n:int, line:int | id:int] -> [*]
# A %line of the expansion's code (0: of no macro's), but one the code is
# at already.
word dw-line-of
    let a n l id in
        dw-set @ dw-seen
        let old set in
            id id dw-now @ == and l dw-line-l @ == and a dw-line-a @ == and old set == and if ret end
            a n l id set dw-line
        end
    end
end

#dw-enter [* | id:int] -> [*]
# Before the first code of the expansion (and of those it is in): its
# call's place.
word dw-enter
    let id in
        id 0 == if ret end
        id dw-rec
        let q:DwExp in
            q.used@ if ret end
            1 q.used!
            q.up@ dw-enter
            q.cpath@ 0 == if ret end
            # (the line has code already)
            q.cline@ dw-line-l @ == q.cpath@ dw-line-a @ == and on @ dw-line-on @ != and if ret end
            q.cpath@ q.cpath_len@ q.cline@ q.up@ dw-line-of
            "    nop" say
        end
    end
end

#dw-in? [*, addr:ptr | region:Region] -> [* | flag:flag]
word dw-in? let a r:Region in a r.start@ >= a r.end@ < and end end

#dw-given? [*, addr:ptr | region:Region] -> [* | flag:flag]
# The byte an expansion's token was made from is after the call's name in
# the same text: the macro read it there.
word dw-given?
    let a r:Region in
        r.trig@
        let t in
            a t <= if 0 ret end
            a addr-file
            let f in f if t addr-file f == ret end end
            a xr-find dup 0 == if drop 0 ret end
            t xr-find ==
        end
    end
end

#dw-made-from [*, addr:ptr | region:Region] -> [* | addr:ptr]
# What the region's token at the address was made from (0: no text).
word dw-made-from
    let a r:Region in
        r.template@
        dup -1 == if drop a ao-template ret end
        dup -2 == if drop r.copied@ a r.start@ - + end
    end
end

#dw-rewrite? [* | region:Region] -> [* | flag:flag]
# The region is no macro's: a rewrite's or a token hook's.
word dw-rewrite? Region.entry@ 0 == end

#dw-def-at [*] -> [* | addr:ptr]
# Where the name of the definition being compiled was written.
word dw-def-at cur-def @ dup if def-name-at else drop kw-addr @ end end

#dw-of [*, addr:ptr | any:flag] -> [*, addr':ptr | id:int]
# The text the token at the address has its line from (0: it has none) and
# the expansion it is of.  A token compile-time code made outside of macros
# has no line of its own; with any, that of what it was made from.
word dw-of
    let a any in
        64 for
            a addr-file if a 0 ret end
            a xr-find
            let r:Region in
                r 0 == if
                    any not if 0 0 ret end
                    a ao-template
                    let t in
                        t 0 == t a == or if 0 0 ret end
                        t a!
                    end
                # (an expansion whose tokens keep the lines they were written at)
                elif r.lines@ if
                    a ao-template
                    let t in
                        t 0 == t a == or if 0 0 ret end
                        t a! 1 any!
                    end
                # (a macro that makes the definition itself is not called in it)
                elif dw-def-at r dw-in? if a 0 ret
                elif r dw-rewrite? if r.trig@ a! 1 any!
                else
                    a r dw-made-from
                    let t in
                        t 0 != if t r dw-given? else 0 end
                        if t a! else a r dw-id ret end
                    end
                end
            end
        end
        0 0
    end
end

#dw-id [* | region:Region] -> [* | id:int]
# The macro's expansion's record.
word dw-id
    let r:Region in
        dw-len @ DwExp.size /
        while dup 0 > do
            dup dw-rec DwExp.region@ r == if ret end
            1 -
        end
        drop
        r.parent@
        let p in
            p if p dw-id else r.trig@ 1 dw-of nip end
        end
        r.entry@ def-name-at dw-place r.trig@ dw-place
        let up da dn dl ca cn cl in
            dw-ptr DwExp.size oa-room
            dw-ptr @ dw-len @ +
            let q:DwExp in
                r q.region! up q.up! r.name@ q.name! r.name_len@ q.len!
                da q.path! dn q.path_len! dl q.line!
                ca q.cpath! cn q.cpath_len! cl q.cline! 0 q.fn! 0 q.used!
            end
            DwExp.size dw-len+!
        end
        dw-len @ DwExp.size /
    end
end

#dw-token [*] -> [*]
# The %line of the token, one of an expansion's text (none for a text with
# no lines: the code goes on in those before it).
word dw-token
    tok @ dfr-rep @ dw-of
    let a id in
        a 0 == if ret end
        a dw-place
        let pa pn l in
            pa 0 == if
                # (text the macro made of strings: the macro's own line)
                id 0 == if ret end
                id dw-rec
                let q:DwExp in q.path@ pa! q.path_len@ pn! q.line@ l! end
                pa 0 == if ret end
            end
            id dw-enter
            pa pn l id dw-line-of
        end
    end
end

#dw-start [*] -> [*]
# The %line of the code a word starts with, the token its first.
word dw-start
    0 dw-now! 0 dw-set!
    tok @ addr-file not if
        # (a word a macro makes)
        tok @ 0 dw-of drop
        dup if
            dw-place
            let pa pn l in pa if pa pn l 0 0 dw-line ret end end
        else drop end
        # (a word of text the compiler made, a struct's: no line)
        "%line 1+1 \"<generated>\"" say 0 dw-line-a! ret
    end
    file @ dw-path tok-line @ 0 0 dw-line
end

#dw-leave [*] -> [*]
# The definition's end: what follows is no macro's (its line the call's).
word dw-leave
    dw-now @ dup 0 == if drop ret end
    while dup dw-rec DwExp.up@ do dw-rec DwExp.up@ end
    dw-rec
    let q:DwExp in
        0 dw-now!
        q.cpath@ 0 == if ret end
        q.cpath@ q.cpath_len@ q.cline@ 0 0 dw-line
    end
end

# ---- The frame pass

#dw-at-line [*, p:ptr | end:ptr] -> [*]
# A line `;%l2at N` or `;%l2at N SET`: the code after it is of that
# expansion and sees the set's locals.
word dw-at-line
    dw-len @ dw-sets-len @ or 0 == if 2drop ret end
    over - dup 7 > if over 7 ";%l2at " s= else 0 end not if 2drop ret end
    drop 7 + dup 20 pf-dw-num
    let p id k in
        id dw-at!
        p k + u8@ ' ' == if p k + 1 + 20 pf-dw-num drop else 0 end dw-see-at!
    end
end

#dw-span? [*] -> [* | flag:flag]
# The code here sees other locals than the code before it.
word dw-span? pf-dw @ if dw-see-at @ dw-see-last @ != else 0 end end

#dw-span-here [*] -> [*]
# A span starts here: its label, and what it sees.
word dw-span-here
    "..@l2see_" type dw-spans-len @ DwSpan.size / put-dec ":" say
    dw-spans DwSpan.size oa-room
    dw-spans @ dw-spans-len @ +
    let p:DwSpan in dw-see-at @ p.set! pf-subs OaBuf.n@ PfSub.size / p.sub! end
    DwSpan.size dw-spans-len+!
    dw-see-at @ dw-see-last!
end

#dw-nspans [*] -> [* | n:int]
word dw-nspans dw-spans-len @ DwSpan.size / end

#dw-span-rec [* | i:int] -> [* | p:DwSpan]
word dw-span-rec dw-spans @ as DwSpan swap DwSpan.[] end

#dw-sees? [* | sub:int] -> [* | flag:flag]
# The word (the sub-th, from 1, those before it written) has locals.
word dw-sees?
    let s in
        begin
            dw-span @ dw-nspans >= if 0 ret end
            dw-span @ dw-span-rec
            let p:DwSpan in
                p.sub@ s > if 0 ret end
                p.sub@ s == p.set@ 0 != and if 1 ret end
            end
            1 dw-span+!
        again
    end
end

#dw-deref [* | n:int] -> [*]
# The frame n out from rbp's, or with it the register's cell read n times
# (DW_OP_breg6 0, DW_OP_deref ...).
word dw-deref 0x76 pf-cfi-byte 0 pf-cfi-byte for 6 pf-cfi-byte end end

#dw-var-ops [* | v:DwVar] -> [*]
# Where a local is, a DWARF expression.
word dw-var-ops
    let v:DwVar in
        v.kind@ 2 == if
            # (the cell over the counter less the counter: DW_OP_breg13 and
            # DW_OP_deref twice, DW_OP_minus, DW_OP_stack_value)
            0x7d pf-cfi-byte v.out@ 1 + 8 * pf-dw-sleb 6 pf-cfi-byte
            0x7d pf-cfi-byte v.out@ 8 * pf-dw-sleb 6 pf-cfi-byte
            0x1c pf-cfi-byte 0x9f pf-cfi-byte ret
        end
        # (a str's length is in the cell under its address's)
        v.cell@ 1 + v.kind@ + -8 *
        let at in
            v.out@ 0 == if 0x76 pf-cfi-byte at pf-dw-sleb ret end
            v.out@ dw-deref
            # (DW_OP_consts, DW_OP_plus)
            0x11 pf-cfi-byte at pf-dw-sleb 0x22 pf-cfi-byte
        end
    end
end

#dw-var-at [* | v:DwVar] -> [*]
# dw-var-ops, its length before it.
word dw-var-at
    let v:DwVar in
        pf-cfi-size @ pf-cfi-out 0 !
        v dw-var-ops
        pf-cfi-size @ over - pf-cfi-size rot ! pf-cfi-out 1 !
        pf-cfi-uleb v dw-var-ops
    end
end

#dw-frames [*] -> [* | n:int]
# The frames the word has open at the code read (as DwSet has them).
word dw-frames dw-see-at @ dup if dw-set-rec DwSet.frames@ end end

#dw-cfa-frames [*, from:int | to:int] -> [*]
# The caller's rbp and r13, when the frames open change.  The word's first
# frame has rbp (DW_CFA_expression r6) and ends where r13 was
# (DW_CFA_val_expression r13); with none rbp is the caller's
# (DW_CFA_same_value) and the loops' cells are under what r13 was.
word dw-cfa-frames
    let from to_ in
        from to_ == if ret end
        to_ 0xffff band
        let n in
            n 0 == if
                from 0xffff band if 8 pf-cfi-byte 6 pf-cfi-byte end
                to_ 0 == if 8 pf-cfi-byte 13 pf-cfi-byte ret end
                pf-cfi-size @ pf-cfi-out @
                pf-cfi-out 0 ! to_ 16 shr 8 * pf-dw-sleb pf-cfi-out swap !
                pf-cfi-size @ over - pf-cfi-size rot !
                let k in
                    22 pf-cfi-byte 13 pf-cfi-byte k 1 + pf-cfi-uleb 0x7d pf-cfi-byte to_ 16 shr 8 * pf-dw-sleb
                end
                ret
            end
            16 pf-cfi-byte 6 pf-cfi-byte n 1 + pf-cfi-uleb n 1 - dw-deref
            # (DW_OP_plus_uconst 8)
            22 pf-cfi-byte 13 pf-cfi-byte n 3 + pf-cfi-uleb n 1 - dw-deref 0x23 pf-cfi-byte 8 pf-cfi-byte
        end
    end
end

global dw-structs       # a byte for each struct: 1 its type is named, 2 written
global dw-structs-n

#dw-struct-named [* | struct:int] -> [*]
# The struct's type is to be written.
word dw-struct-named
    let i in
        i dw-structs-n @ >= if
            sr-n @ i 1 + max
            let n in
                dw-structs @ 0 == if n halloc else dw-structs @ n hrealloc end dw-structs!
                dw-structs @ dw-structs-n @ + n dw-structs-n @ - 0 fill-bytes
                n dw-structs-n!
            end
        end
        dw-structs @ i + dup u8@ 0 == if 1 u8! else drop end
    end
end

global dw-kinds         # the same for each kind
global dw-kinds-n

#dw-kind-named [* | kind:int] -> [*]
# The enum's or bits type's type is to be written.
word dw-kind-named
    let i in
        i dw-kinds-n @ >= if
            i 64 +
            let n in
                dw-kinds @ 0 == if n halloc else dw-kinds @ n hrealloc end dw-kinds!
                dw-kinds @ dw-kinds-n @ + n dw-kinds-n @ - 0 fill-bytes
                n dw-kinds-n!
            end
        end
        dw-kinds @ i + dup u8@ 0 == if 1 u8! else drop end
    end
end

#dw-type-label [* | type:int] -> [*]
word dw-type-label
    "..@l2dw_" type
    let t in
        t DW_T_STRUCT < if "t" type t put-dec ret end
        t DW_T_KIND >= if "k" type t DW_T_KIND - dup dw-kind-named put-dec ret end
        t DW_T_STRUCT - 1 band if "p" else "s" end type
        t DW_T_STRUCT - 2 / dup dw-struct-named put-dec
    end
end

#dw-type-ref [* | type:int] -> [*]
word dw-type-ref "    dd " type dw-type-label " - ..@l2dw_info" say end

#dw-type-out [* | type:int] -> [*]
# A type of no struct.
word dw-type-out
    match
        [0] => "    db 10, 'int', 0, 5, 8" say
        [1] => "    db 10, 'cell', 0, 5, 8" say
        [2] =>
            "    db 11, 'str', 0, 16" say
            "    db 12, 'len', 0" say DW_T_CELL dw-type-ref
            "    db 0" say
            "    db 12, 'ptr', 0" say DW_T_CHARS dw-type-ref
            "    db 8, 0" say
        [3] => "    db 14, 8" say
        [4] => "    db 10, 'f64', 0, 4, 8" say
        [5] => "    db 13, 8" say DW_T_CHAR dw-type-ref
        [6] => "    db 10, 'char', 0, 6, 1" say
        [7] => "    db 10, 'u8', 0, 7, 1" say
        [8] => "    db 10, 'i8', 0, 5, 1" say
        [9] => "    db 10, 'u16', 0, 7, 2" say
        [10] => "    db 10, 'i16', 0, 5, 2" say
        [11] => "    db 10, 'u32', 0, 7, 4" say
        [12] => "    db 10, 'i32', 0, 5, 4" say
        [13] => "    db 10, 'f32', 0, 4, 4" say
        [14] => "    db 10, 'byte', 0, 8, 1" say
        [_] => "    db 14, 8" say
    end
end

#dw-field-type [* | field:FieldRec] -> [* | type:int]
# The type of a field, or of an array's element.
word dw-field-type
    let f:FieldRec in
        f.struct@ if f.struct@ 1 - 2 * DW_T_STRUCT + ret end
        f.access@ 1 > if f.access@ 2 - DW_T_SMALL + ret end
        f sf-kind dw-kind-type
        dup DW_T_CELL == f.type@ f.type_len@ "f64" s= and if drop DW_T_FLOAT end
        dup DW_T_PTR == f.type@ f.type_len@ "char*" s= and if drop DW_T_CHARS end
    end
end

#dw-name-out [*, a:ptr | n:int] -> [*]
# A name, NUL-ended.
word dw-name-out let a n in n for k in a k + u8@ pf-cfi-byte end 0 pf-cfi-byte end end

#dw-list-end [*] -> [*]
# The end of an entry's children.
word dw-list-end 0 pf-cfi-byte pf-cfi-flush end

#dw-enum-out [* | kind:int] -> [*]
# An enum's or a bits type's type: its names and their values.
word dw-enum-out
    let k in
        k DW_T_KIND + dw-type-label ":" say
        pf-cfi-out 1 ! pf-cfi-pend 0 !
        k kd-form 8 == if 20 else 19 end pf-cfi-byte k kd-name dw-name-out 8 pf-cfi-byte
        k dw-named-members let ms:List in
            ms.count@ for i in
                ms i list-at Value.payload@ let m in
                    21 pf-cfi-byte m "name" pm-get str-text dw-name-out m "value" pm-get pf-dw-sleb
                end
            end
        end
        dw-list-end pf-cfi-out 0 !
    end
end

#dw-case-label [*, struct:int | case:int] -> [*]
word dw-case-label "..@l2dw_c" type swap put-dec "_" type put-dec end

#dw-variant-out [*, struct:int | cases:List] -> [*]
# A variant's type: a struct for each case with fields, then the record, its
# parts by the tag in the first cell.
word dw-variant-out
    let i cs:List in
        cs.count@ for c in
            cs c list-at Value.payload@ let m in
                i c dw-case-label ":" say
                m "fields" pm-get let fs:List in
                    pf-cfi-out 1 ! pf-cfi-pend 0 !
                    17 pf-cfi-byte m "name" pm-get str-text dw-name-out
                    fs if fs.count@ else 0 end 1 + 8 * pf-cfi-uleb pf-cfi-flush
                    fs if
                        fs.count@ for k in
                            fs k list-at Value.payload@ let f in
                                18 pf-cfi-byte f "name" pm-get str-text dw-name-out pf-cfi-flush
                                f "kind" pm-get let kr in
                                    kr if kr str-text else "" end
                                    dup if kd-find-last-exact else 2drop -1 end
                                end
                                dw-kind-type dw-type-ref
                                k 1 + 8 * pf-cfi-uleb pf-cfi-flush
                            end
                        end
                    end
                    dw-list-end pf-cfi-out 0 !
                end
            end
        end
        i sr-ent let r:StructRec in
            i 2 * DW_T_STRUCT + dw-type-label ":" say
            pf-cfi-out 1 ! pf-cfi-pend 0 !
            22 pf-cfi-byte r.name@ r.name_len@ dw-name-out r.bytes@ pf-cfi-uleb pf-cfi-flush
            "..@l2dw_d" type i put-dec ":" say
            18 pf-cfi-byte "tag" dw-name-out pf-cfi-flush DW_T_CELL dw-type-ref
            0 pf-cfi-uleb 23 pf-cfi-byte pf-cfi-flush
            "    dd ..@l2dw_d" type i put-dec " - ..@l2dw_info" say
            cs.count@ for c in
                cs c list-at Value.payload@ let m in
                    24 pf-cfi-byte m "value" pm-get pf-dw-sleb
                    18 pf-cfi-byte m "name" pm-get str-text dw-name-out pf-cfi-flush
                    "    dd " type i c dw-case-label " - ..@l2dw_info" say
                    0 pf-cfi-uleb 0 pf-cfi-byte
                end
            end
            0 pf-cfi-byte dw-list-end pf-cfi-out 0 !
        end
    end
end

#dw-field-bytes [* | field:FieldRec] -> [* | n:int]
# How many bytes without a type the field is (0: it has one).
word dw-field-bytes
    let f:FieldRec in
        f.struct@ f.access@ 0 != f.access@ 9 != and or if 0 else f.bytes@ f.count@ 1 max * end
    end
end

#dw-struct-out [* | struct:int] -> [*]
# A struct's type, its arrays' types before it, and an address of it.
word dw-struct-out
    let i in
        i pm-variant? if
            i dup sr-ent dup StructRec.name@ swap StructRec.name_len@ dw-members dw-variant-out
            i dw-address-out ret
        end
        i sr-ent
        let r:StructRec in
            r.count@ for k in
                r.first@ k + sf-ent
                let f:FieldRec in
                    f.count@ 0 >= f dw-field-bytes or if
                        "..@l2dw_a" type r.first@ k + put-dec ":" say
                        "    db 15" say
                        f dw-field-bytes dup if DW_T_BYTE else drop f.count@ f dw-field-type end dw-type-ref
                        pf-cfi-out 1 ! pf-cfi-pend 0 !
                        16 pf-cfi-byte pf-cfi-uleb 0 pf-cfi-byte pf-cfi-flush pf-cfi-out 0 !
                    end
                end
            end
            i 2 * DW_T_STRUCT + dw-type-label ":" say
            pf-cfi-out 1 ! pf-cfi-pend 0 !
            17 pf-cfi-byte r.name@ r.name_len@ dw-name-out r.bytes@ pf-cfi-uleb pf-cfi-flush
            r.count@ for k in
                r.first@ k + sf-ent
                let f:FieldRec in
                    18 pf-cfi-byte f.name@ f.name_len@ dw-name-out pf-cfi-flush
                    f.count@ 0 >= f dw-field-bytes or if
                        "    dd ..@l2dw_a" type r.first@ k + put-dec " - ..@l2dw_info" say
                    else f dw-field-type dw-type-ref end
                    f.off@ pf-cfi-uleb pf-cfi-flush
                end
            end
            0 pf-cfi-byte pf-cfi-flush pf-cfi-out 0 !
            i dw-address-out
        end
    end
end

#dw-address-out [* | struct:int] -> [*]
# The type of an address of the struct.
word dw-address-out
    let i in
        i 2 * DW_T_STRUCT + 1 + dw-type-label ":" say
        "    db 13, 8" say
        i 2 * DW_T_STRUCT + dw-type-ref
    end
end

#dw-var-out [* | v:DwVar] -> [*]
# A local's entry: its name, type and place.
word dw-var-out
    let v:DwVar in
        pf-cfi-out 1 ! pf-cfi-pend 0 !
        9 pf-cfi-byte
        v.len@ for k in v.name@ k + u8@ pf-cfi-byte end
        0 pf-cfi-byte pf-cfi-flush
        v.type@ dw-type-ref
        v dw-var-at
        pf-cfi-flush pf-cfi-out 0 !
    end
end

#dw-mark [* | m:int] -> [*]
# A place's label: a row's (its number twice), a span's (that and 1) or the
# code's end (one past the last span).
word dw-mark
    dup 1 band if
        1 shr dup dw-nspans < if "..@l2see_" type put-dec else drop "..@l2pf_end" type end
    else
        "..@l2ln_" type 1 shr put-dec
    end
end

#dw-block [*, set:int, from:int | to:int] -> [*]
# The block of a span's code between the places: how many frames are open
# in it, and its locals.
word dw-block
    let set from to_ in
        set 0 == if ret end
        set dw-set-rec
        let q:DwSet in
            "    db 8" say
            "    dq " type from dw-mark ", " type to_ dw-mark " - " type from dw-mark nl
            pf-cfi-out 1 ! pf-cfi-pend 0 ! q.frames@ pf-cfi-uleb pf-cfi-flush pf-cfi-out 0 !
            q.count@ for i in q.first@ i + dw-var dw-var-out end
            "    db 0" say
        end
    end
end

#dw-row [*] -> [*]
# A row of lines is made: its expansion.
word dw-row
    dw-rows DwRow.size oa-room
    dw-rows @ dw-rows-len @ +
    let r:DwRow in
        dw-at @ r.id! pf-subs OaBuf.n@ PfSub.size / r.sub!
        dw-spans-len @ DwSpan.size / r.spans! dw-span-new @ r.span!
    end
    DwRow.size dw-rows-len+!
    dw-at @ dw-last!
end

#dw-nrows [*] -> [* | n:int]
word dw-nrows dw-rows-len @ DwRow.size / end

#dw-row-id [* | row:int] -> [* | id:int]
word dw-row-id dw-rows @ as DwRow swap DwRow.[] DwRow.id@ end

#dw-row-sub [* | row:int] -> [* | n:int]
# How many words' code started before the row.
word dw-row-sub dw-rows @ as DwRow swap DwRow.[] DwRow.sub@ end

#dw-inside? [*, id:int | outer:int] -> [* | flag:flag]
# The expansion is the outer one or was called in it (0: the word).
word dw-inside?
    let id outer in
        while id outer != do
            id 0 == if 0 ret end
            id dw-rec DwExp.up@ id!
        end
        1
    end
end

#dw-file-no [*, path:ptr | path-n:int] -> [* | n:int]
# The file's number in the line table (0: no file).
word dw-file-no
    dup 0 == if 2drop 0 ret end
    pf-file-no 1 +
end

#dw-place-out [*, path:ptr, path-n:int | line:int] -> [*]
# The file's number and the line, as ULEB128.
word dw-place-out
    let a n l in
        pf-cfi-out 1 ! pf-cfi-pend 0 !
        a n dw-file-no pf-cfi-uleb l pf-cfi-uleb
        pf-cfi-flush pf-cfi-out 0 !
    end
end

#dw-fn [* | id:int] -> [* | fn:int]
# The number of the function of the expansion's macro (one for all of its
# expansions).
word dw-fn
    dw-rec
    let q:DwExp in
        q.fn@ if q.fn@ ret end
        dw-len @ DwExp.size / for i in
            i 1 + dw-rec
            let o:DwExp in
                o.fn@ 0 != o.line@ q.line@ == and if
                    o.name@ o.len@ q.name@ q.len@ s=
                    o.path@ o.path_len@ q.path@ q.path_len@ s= and
                    if o.fn@ q.fn! q.fn@ ret end
                end
            end
        end
        1 dw-fns+!
        dw-fns @ q.fn!
        dw-fns @
    end
end

#dw-label [* | row:int] -> [*]
# The label of the row, or the code's end after the last one.
word dw-label
    dup dw-nrows < if "..@l2ln_" type put-dec else drop "..@l2pf_end" type end
end

#dw-open [*, id:int, outer:int | row:int] -> [*]
# The inlined functions from the expansion called in outer to the
# expansion id, whose code starts at the row.
word dw-open
    let id outer row in
        id outer == if ret end
        id dw-rec DwExp.up@ outer row dw-open
        # (to the first row that is not of it)
        row 1 +
        while dup dw-nrows < if dup dw-row-id id dw-inside? else 0 end do 1 + end
        let stop in
            "    db 7" say
            "    dd ..@l2dw_m" type id dw-fn put-dec " - ..@l2dw_info" say
            "    dq " type row dw-label ", " type stop dw-label " - " type row dw-label nl
        end
        id dw-rec
        let q:DwExp in q.cpath@ q.cpath_len@ q.cline@ dw-place-out end
    end
end

#dw-inlines? [* | sub:int] -> [* | flag:flag]
# The word (the sub-th, from 1, those before it written) has code of
# expansions.
word dw-inlines?
    let s in
        while dw-row-at @ dw-nrows < if dw-row-at @ dw-row-sub s < else 0 end do 1 dw-row-at+! end
        dw-row-at @
        while dup dw-nrows < if dup dw-row-sub s == else 0 end do
            dup dw-row-id if drop 1 ret end
            1 +
        end
        drop 0
    end
end

#dw-children [* | sub:int] -> [*]
# What the word (the sub-th, from 1) has: the functions inlined in it and
# the blocks of its spans, one ended where an inlined function starts or
# ends; and the end of the list.
word dw-children
    let s in
        # (the inlined function the list is in; the open span's set and where
        # its block starts)
        0 0 0 dw-row-at @ dw-span @
        let open set from r p in
            begin
                r dw-nrows < if r dw-row-sub s == else 0 end
                p dw-nspans < if p dw-span-rec DwSpan.sub@ s == else 0 end
                let inrow inspan in
                    inrow inspan or not if break end
                    inrow inspan and if
                        # (the spans up to the row's first)
                        p dw-rows @ as DwRow r DwRow.[] DwRow.spans@ <
                    else inspan end
                    if
                        set from p 2 * 1 + dw-block
                        p dw-span-rec DwSpan.set@ set! p 2 * 1 + from!
                        p 1 + p!
                    else
                        r dw-row-id
                        let id in
                            id open != if
                                dw-rows @ as DwRow r DwRow.[]
                                let q:DwRow in
                                    # (a span that starts there: in the list to come)
                                    q.span@ from q.spans@ 1 - 2 * 1 + == and not if
                                        set from r 2 * dw-block r 2 * from!
                                    end
                                end
                                while id open dw-inside? not do
                                    "    db 0" say
                                    open dw-rec DwExp.up@ open!
                                end
                                id open r dw-open
                                id open!
                            end
                        end
                        r 1 + r!
                    end
                end
            again
            set from p 2 * 1 + dw-block
            while open do "    db 0" say open dw-rec DwExp.up@ open! end
        end
        "    db 0" say
    end
end

#dw-functions [*] -> [*]
# The macros' functions, which the inlined ones are instances of.
word dw-functions
    dw-fns @ for f in
        dw-len @ DwExp.size / for i in
            i 1 + dw-rec
            let q:DwExp in
                q.fn@ f 1 + == if
                    "..@l2dw_m" type f 1 + put-dec ":" say
                    pf-cfi-out 1 ! pf-cfi-pend 0 !
                    4 pf-cfi-byte
                    q.len@ for k in q.name@ k + u8@ pf-cfi-byte end
                    0 pf-cfi-byte 1 pf-cfi-byte
                    pf-cfi-flush pf-cfi-out 0 !
                    q.path@ q.path_len@ q.line@ dw-place-out
                    break
                end
            end
        end
    end
end

#dw-types [*] -> [*]
# The types the locals use.
word dw-types
    dw-nspans 0 == if ret end
    DW_T_STRUCT for i in i dw-type-label ":" say i dw-type-out end
    # (the structs and enums named by the ones written too)
    begin
        0
        dw-kinds-n @ for i in
            dw-kinds @ i + u8@ 1 == if dw-kinds @ i + 2 u8! drop 1 i dw-enum-out end
        end
        dw-structs-n @ for i in
            dw-structs @ i + u8@ 1 == if
                dw-structs @ i + 2 u8! drop 1
                i dw-struct-out
            end
        end
        0 == if break end
    again
end

#dw-advance [*, file:int | line:int] -> [*]
# A row of the line program where it is: its file and line
# (DW_LNS_set_file, DW_LNS_advance_line) if not those of the row before,
# DW_LNS_copy.
word dw-advance
    let f l in
        dw-out-file @ 0 == if 1 dw-out-file! 1 dw-out-line! end
        pf-cfi-out 1 ! pf-cfi-pend 0 !
        f dw-out-file @ != if 4 pf-cfi-byte f pf-cfi-uleb f dw-out-file! end
        l dw-out-line @ != if 3 pf-cfi-byte l dw-out-line @ - pf-dw-sleb l dw-out-line! end
        1 pf-cfi-byte pf-cfi-flush pf-cfi-out 0 !
    end
end

#dw-abbrevs [*] -> [*]
# Their abbreviations: 4 a macro's function (name, inline, decl_file,
# decl_line), 6 a word's with children (as 3), 7 an inlined one
# (abstract_origin, low_pc, high_pc, call_file, call_line; with children),
# 8 a block (low_pc, high_pc, and as 0x2c32 DwSet's frames; with children), 9 a local (name, type, location); 10 a
# base type (name, encoding, byte_size), 11 a str (name, byte_size; with
# children), 12 its member (name, type, data_member_location), 13 a pointer
# (byte_size, type), 14 one to no type (byte_size), 15 an array (type; with
# children), 16 its length (count), 17 a struct (name, byte_size; with
# children), 18 its field (name, type, data_member_location), 19 an enum
# (name, byte_size; with children), 20 a set of bits, the same (and 0x2c33:
# l2s's), 21 a name of one (name, const_value), 22 a variant's record (as 17,
# and 0x2c33), 23 its cases (discr; with children), 24 a case (discr_value;
# with a field, a struct of the case's name).
word dw-abbrevs
    "    db 4, 46, 0, 3, 8, 32, 11, 58, 15, 59, 15, 0, 0" say
    "    db 6, 46, 1, 3, 8, 17, 1, 18, 7, 63, 25, 0, 0" say
    "    db 7, 29, 1, 49, 19, 17, 1, 18, 7, 88, 15, 89, 15, 0, 0" say
    "    db 8, 11, 1, 17, 1, 18, 7, 178, 88, 15, 0, 0" say
    "    db 9, 52, 0, 3, 8, 73, 19, 2, 24, 0, 0" say
    "    db 10, 36, 0, 3, 8, 62, 11, 11, 11, 0, 0" say
    "    db 11, 19, 1, 3, 8, 11, 11, 0, 0" say
    "    db 12, 13, 0, 3, 8, 73, 19, 56, 11, 0, 0" say
    "    db 13, 15, 0, 11, 11, 73, 19, 0, 0" say
    "    db 14, 15, 0, 11, 11, 0, 0" say
    "    db 15, 1, 1, 73, 19, 0, 0" say
    "    db 16, 33, 0, 55, 15, 0, 0" say
    "    db 17, 19, 1, 3, 8, 11, 15, 0, 0" say
    "    db 18, 13, 0, 3, 8, 73, 19, 56, 15, 0, 0" say
    "    db 19, 4, 1, 3, 8, 11, 11, 0, 0" say
    "    db 20, 4, 1, 3, 8, 11, 11, 179, 88, 25, 0, 0" say
    "    db 21, 40, 0, 3, 8, 28, 13, 0, 0" say
    "    db 22, 19, 1, 3, 8, 11, 15, 179, 88, 25, 0, 0" say
    "    db 23, 51, 1, 21, 19, 0, 0" say
    "    db 24, 25, 1, 22, 13, 0, 0" say
end

#dw-done [*] -> [*]
word dw-done
    dw-ptr oa-unbuf dw-rows oa-unbuf
    dw-vars oa-unbuf dw-sets oa-unbuf dw-spans oa-unbuf
    dw-structs @ if dw-structs @ hfree end 0 dw-structs! 0 dw-structs-n!
    dw-kinds @ if dw-kinds @ hfree end 0 dw-kinds! 0 dw-kinds-n!
    0 dw-set! 0 dw-see-at! 0 dw-see-last! 0 dw-span! 0 dw-span-new! 0 dw-row-at!
    0 dw-now! 0 dw-at! 0 dw-last! 0 dw-fns! dw-paths oa-unbuf 0 dw-path-at!
end
