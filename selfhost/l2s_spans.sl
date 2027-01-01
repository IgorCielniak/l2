# Of l2s.sl, the compiler: with --debug, the expansions of macros and the locals that the
# code of each place is in, noted as it is made (l2s_dwarf.sl writes them).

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

[* | id:int] -> [* | q:DwExp]
word dw-rec 1 - dw-ptr @ as DwExp swap DwExp.[] end

# The file's path added to dw-paths, its \ and " escaped.
[* | file:File] -> [*]
word dw-path-make
    let f in
        f file-abs-path norm-path str-text
        let a n in
            n 2 * 8 + ct-alloc 0
            let out k in
                n for i in
                    a i + u8@
                    dup '\\' == over '"' == or if '\\' out k + swap u8! 1 k+! end
                    out k + swap u8! 1 k+!
                end
                dw-paths DwPath.size oa-room
                dw-paths @ dw-paths-len @ +
                let p:DwPath in f p.file! out p.path! k p.len! end
                DwPath.size dw-paths-len+!
            end
        end
    end
end

# The file's path as %line has it (always the same address).
[* | file:File] -> [*, addr:ptr | n:int]
word dw-path
    let f in
        dw-path-at @ dw-paths-len @ < if dw-paths @ dw-path-at @ + DwPath.file@ f != else 1 end if
            0
            while dup dw-paths-len @ < and-if dup dw-paths @ + DwPath.file@ f != end do DwPath.size + end
            dup dw-path-at!
            dw-paths-len @ >= if f dw-path-make end
        end
        dw-paths @ dw-path-at @ + dup DwPath.path@ swap DwPath.len@
    end
end

# Where the byte's text was written (0 0 0: nowhere).
[* | addr:ptr] -> [*, path:ptr, path-n:int | line:int]
word dw-place
    addr-place
    let f a in
        f 0 == if 0 0 0 ret end
        f dw-path f a file-line-of
    end
end

# ---- The locals the code sees

[* | i:int] -> [* | v:DwVar]
word dw-var dw-vars @ as DwVar swap DwVar.[] end

[* | id:int] -> [* | s:DwSet]
word dw-set-rec 1 - dw-sets @ as DwSet swap DwSet.[] end

# The set's local of that name (0: none).
[*, id:int, name:ptr | n:int] -> [* | v:DwVar]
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

# A local added to the set begun (its first in dw-vars), but one of a name
# seen already (it is hidden).
[*, first:int, name:ptr, n:int, kind:int, type:int, out:int | cell:int] -> [*]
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

# The index of the open for loop i (none for one with no name, or one whose
# counter's place is not known).
[*, first:int | i:int] -> [*]
word dw-see-loop
    let first i in
        i li-rec
        let r:Loop in
            r.name_len@ 0 == r.name_len@ 0xffffffff > or r.label@ 0 < or r.lost@ li-unk @ != or if ret end
            r.kept@ r.label@ li-marked? or not if ret end
            li-rd @ r.depth@ -
            li-n @ i 1 + - for j in i 1 + j + li-rec Loop.label@ li-marked? if 1 + end end
            let off in first r.name@ r.name_len@ 2 DW_T_CELL off 0 dw-see end
        end
    end
end

# The members of enum.sl's type of that name: maps {name value ...} (0: none).
[*, name:ptr | n:int] -> [* | members:CtList]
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

# An enum's or bits type's.
[* | kind:int] -> [* | members:CtList]
word dw-named-members kd-name dw-members end

# The type of a cell of the kind (-1: none).
[* | kind:int] -> [* | type:int]
word dw-kind-type
    let k in
        k 0 < if DW_T_CELL ret end
        while k kd-form dup 4 == swap 9 == or and-if k kd-base k != end do k kd-base k! end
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

# The local i of a let block (a str's parts, NAME.ptr and NAME.len,
# are its own cells).
[*, first:int | i:int] -> [*]
word dw-see-local
    let first i in
        i locals entry
        let e:Local in
            # (hidden: a defer's body does not see it, dfr-hide)
            e.name_len@ 0x4000000000000000 band if ret end
            e.name@ e.name_len@ '.' oa-chr 0 >= if ret end
            first e.name@ e.name_len@ e.flags@ 2 band 0 !=
            e.flags@ 2 band if DW_T_STR else e.kind_id@ dup -1 < if -2 swap - end dw-kind-type end
            wdepth @ e.depth@ - e.cell@ dw-see
        end
    end
end

[*, a:DwSet | b:DwSet] -> [* | bool]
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

# The frames open in the word, or with none the cells of its loops (as
# DwSet has them; what the word put there before its first loop is not
# known).
[*] -> [* | n:int]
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

# The set of the locals the code written here sees (0: none).
[*] -> [* | id:int]
word dw-seen
    nlocals @ floor @ - wdepth @ or li-n @ li-floor @ - or 0 == if 0 ret end
    dw-vars-len @ DwVar.size /
    let first in
        nlocals @ 1 - li-n @ 1 -
        # (the innermost first, the loops between the blocks)
        let i j in
            begin
                # (the names of a block not entered yet)
                while i floor @ >= and-if i locals entry Local.depth@ wdepth @ > end do -1 i+! end
                i floor @ < j li-floor @ < and if break end
                j li-floor @ < if 0 elif i floor @ < if 1 else
                    j li-rec Loop.withs@ i locals entry Local.depth@ >=
                end
                if first j dw-see-loop -1 j+! else first i dw-see-local -1 i+! end
            again
        end
        dw-sets DwSet.size oa-room
        dw-sets @ dw-sets-len @ +
        let q:DwSet in
            first q.first! dw-vars-len @ DwVar.size / first - q.count! dw-open-frames q.frames!
            q.count@ q.frames@ or 0 == if 0 ret end
            dw-set @ and-if q dw-set @ dw-set-rec dw-same? end if
                first DwVar.size * dw-vars-len! dw-set @ ret
            end
        end
        DwSet.size dw-sets-len+!
        dw-sets-len @ DwSet.size /
    end
end

# A named loop keeps what its index is read from, read or not.
[* | r:Loop] -> [*]
word dw-loop-named
    let r:Loop in
        opt-debug @ r.name_len@ 0 != and r.label@ 0 >= and r.kept@ not and if
            r.label@ li-mark li-used 1 !
        end
    end
end

# ---- The lines

# A %line: the code after it is that line's, of the expansion (0: of no
# macro's), and sees the set's locals.
[*, path:ptr, path-n:int, line:int, id:int | set:int] -> [*]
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

# A %line of the expansion's code (0: of no macro's), but one the code is
# at already.
[*, path:ptr, path-n:int, line:int | id:int] -> [*]
word dw-line-of
    let a n l id in
        dw-set @ dw-seen
        let old set in
            id id dw-now @ == and l dw-line-l @ == and a dw-line-a @ == and old set == and if ret end
            a n l id set dw-line
        end
    end
end

# Before the first code of the expansion (and of those it is in): its
# call's place.
[* | id:int] -> [*]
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

[*, addr:ptr | region:Region] -> [* | bool]
word dw-in? let a r:Region in a r.start@ >= a r.end@ < and end end

# The byte an expansion's token was made from is after the call's name in
# the same text: the macro read it there.
[*, addr:ptr | region:Region] -> [* | bool]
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

# What the region's token at the address was made from (0: no text).
[*, addr:ptr | region:Region] -> [* | addr:ptr]
word dw-made-from
    let a r:Region in
        r.template@
        dup -1 == if drop a ao-template ret end
        dup -2 == if drop r.copied@ a r.start@ - + end
    end
end

# The region is no macro's: a rewrite's or a token hook's.
[* | region:Region] -> [* | bool]
word dw-rewrite? Region.entry@ 0 == end

# Where the name of the definition being compiled was written.
[*] -> [* | addr:ptr]
word dw-def-at cur-def @ dup if def-name-at else drop kw-addr @ end end

# The text the token at the address has its line from (0: it has none) and
# the expansion it is of.  A token compile-time code made outside of macros
# has no line of its own; with any, that of what it was made from.
[*, addr:ptr | any:bool] -> [*, addr:ptr | id:int]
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
                        t 0 != and-if t r dw-given? end
                        if t a! else a r dw-id ret end
                    end
                end
            end
        end
        0 0
    end
end

# The macro's expansion's record.
[* | region:Region] -> [* | id:int]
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

# The %line of the token, one of an expansion's text (none for a text with
# no lines: the code goes on in those before it).
[*] -> [*]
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

# The %line of the code a word starts with, the token its first.
[*] -> [*]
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

# The definition's end: what follows is no macro's (its line the call's).
[*] -> [*]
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
