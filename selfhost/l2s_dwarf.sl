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
# The locals (let and a named for's index) are variables: a %line is
# followed by `;%l2at N SET` too, SET what the code after it sees (dw-see,
# an id into dw-sets).  Where that changes a span starts, and each span is a
# block of the word's (dw-children) with its locals, each one's place found
# from rbp's chain of frames or r13.  The frames open there also give the
# caller's rbp and r13 (dw-cfa-frames), so its locals are known in a callee.

# A macro's expansion.
import lang/short_circuit.sl

# ---- The frame pass

# A line `;%l2at N` or `;%l2at N SET`: the code after it is of that
# expansion and sees the set's locals.
[*, p:ptr | end:ptr] -> [*]
word dw-at-line
    dw-len @ dw-sets-len @ or 0 == if 2drop ret end
    over - dup 7 > and-if over 7 ";%l2at " s= end not if 2drop ret end
    drop 7 + dup 20 pf-dw-num
    let p id k in
        id dw-at!
        p k + u8@ ' ' == if p k + 1 + 20 pf-dw-num drop else 0 end dw-see-at!
    end
end

# The code here sees other locals than the code before it.
[*] -> [* | bool]
word dw-span? pf-dw @ and-if dw-see-at @ dw-see-last @ != end end

# A span starts here: its label, and what it sees.
[*] -> [*]
word dw-span-here
    "..@l2see_" put dw-spans-len @ DwSpan.size / put-dec ":" say
    dw-spans DwSpan.size oa-room
    dw-spans @ dw-spans-len @ +
    let p:DwSpan in dw-see-at @ p.set! pf-subs OaBuf.n@ PfSub.size / p.sub! end
    DwSpan.size dw-spans-len+!
    dw-see-at @ dw-see-last!
end

[*] -> [* | n:int]
word dw-nspans dw-spans-len @ DwSpan.size / end

[* | i:int] -> [* | p:DwSpan]
word dw-span-rec dw-spans @ as DwSpan swap DwSpan.[] end

# The word (the sub-th, from 1, those before it written) has locals.
[* | sub:int] -> [* | bool]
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

# The frame n out from rbp's, or with it the register's cell read n times
# (DW_OP_breg6 0, DW_OP_deref ...).
[* | n:int] -> [*]
word dw-deref 0x76 pf-cfi-byte 0 pf-cfi-byte for 6 pf-cfi-byte end end

# Where a local is, a DWARF expression.
[* | v:DwVar] -> [*]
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

# dw-var-ops, its length before it.
[* | v:DwVar] -> [*]
word dw-var-at
    let v:DwVar in
        pf-cfi-size @ pf-cfi-out 0 !
        v dw-var-ops
        pf-cfi-size @ over - pf-cfi-size rot ! pf-cfi-out 1 !
        pf-cfi-uleb v dw-var-ops
    end
end

# The frames the word has open at the code read (as DwSet has them).
[*] -> [* | n:int]
word dw-frames dw-see-at @ dup if dw-set-rec DwSet.frames@ end end

# The caller's rbp and r13, when the frames open change.  The word's first
# frame has rbp (DW_CFA_expression r6) and ends where r13 was
# (DW_CFA_val_expression r13); with none rbp is the caller's
# (DW_CFA_same_value) and the loops' cells are under what r13 was.
[*, from:int | to:int] -> [*]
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

# The struct's type is to be written.
[* | struct:int] -> [*]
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

# The enum's or bits type's type is to be written.
[* | kind:int] -> [*]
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

[* | type:int] -> [*]
word dw-type-label
    "..@l2dw_" put
    let t in
        t DW_T_STRUCT < if "t" put t put-dec ret end
        t DW_T_KIND >= if "k" put t DW_T_KIND - dup dw-kind-named put-dec ret end
        t DW_T_STRUCT - 1 band if "p" else "s" end put
        t DW_T_STRUCT - 2 / dup dw-struct-named put-dec
    end
end

[* | type:int] -> [*]
word dw-type-ref "    dd " put dw-type-label " - ..@l2dw_info" say end

# A type of no struct.
[* | type:int] -> [*]
word dw-type-out
    match
        [0] => "    db 10, 'int', 0, 5, 8" say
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

# The type of a field, or of an array's element.
[* | field:FieldRec] -> [* | type:int]
word dw-field-type
    let f:FieldRec in
        f.struct@ if f.struct@ 1 - 2 * DW_T_STRUCT + ret end
        f.access@ 1 > if f.access@ 2 - DW_T_SMALL + ret end
        f sf-kind dw-kind-type
        dup DW_T_CELL == f.type@ f.type_len@ "f64" s= and if drop DW_T_FLOAT end
        dup DW_T_PTR == f.type@ f.type_len@ "char*" s= and if drop DW_T_CHARS end
    end
end

# A name, NUL-ended.
[*, a:ptr | n:int] -> [*]
word dw-name-out let a n in n for k in a k + u8@ pf-cfi-byte end 0 pf-cfi-byte end end

# The end of an entry's children.
[*] -> [*]
word dw-list-end 0 pf-cfi-byte pf-cfi-flush end

# An enum's or a bits type's type: its names and their values.
[* | kind:int] -> [*]
word dw-enum-out
    let k in
        k DW_T_KIND + dw-type-label ":" say
        pf-cfi-out 1 ! pf-cfi-pend 0 !
        k kd-form 8 == if 20 else 19 end pf-cfi-byte k kd-name dw-name-out 8 pf-cfi-byte
        k dw-named-members let ms:CtList in
            ms.count@ for i in
                ms i list-at Value.payload@ let m in
                    21 pf-cfi-byte m "name" pm-get str-text dw-name-out m "value" pm-get pf-dw-sleb
                end
            end
        end
        dw-list-end pf-cfi-out 0 !
    end
end

[*, struct:int | case:int] -> [*]
word dw-case-label "..@l2dw_c" put swap put-dec "_" put put-dec end

# A variant's type: a struct for each case with fields, then the record, its
# parts by the tag in the first cell.
[*, struct:int | cases:CtList] -> [*]
word dw-variant-out
    let i cs:CtList in
        cs.count@ for c in
            cs c list-at Value.payload@ let m in
                i c dw-case-label ":" say
                m "fields" pm-get let fs:CtList in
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
            "..@l2dw_d" put i put-dec ":" say
            18 pf-cfi-byte "tag" dw-name-out pf-cfi-flush DW_T_CELL dw-type-ref
            0 pf-cfi-uleb 23 pf-cfi-byte pf-cfi-flush
            "    dd ..@l2dw_d" put i put-dec " - ..@l2dw_info" say
            cs.count@ for c in
                cs c list-at Value.payload@ let m in
                    24 pf-cfi-byte m "value" pm-get pf-dw-sleb
                    18 pf-cfi-byte m "name" pm-get str-text dw-name-out pf-cfi-flush
                    "    dd " put i c dw-case-label " - ..@l2dw_info" say
                    0 pf-cfi-uleb 0 pf-cfi-byte
                end
            end
            0 pf-cfi-byte dw-list-end pf-cfi-out 0 !
        end
    end
end

# How many bytes without a type the field is (0: it has one).
[* | field:FieldRec] -> [* | n:int]
word dw-field-bytes
    let f:FieldRec in
        f.struct@ f.access@ 0 != f.access@ 9 != and or if 0 else f.bytes@ f.count@ 1 max * end
    end
end

# A struct's type, its arrays' types before it, and an address of it.
[* | struct:int] -> [*]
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
                        "..@l2dw_a" put r.first@ k + put-dec ":" say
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
                        "    dd ..@l2dw_a" put r.first@ k + put-dec " - ..@l2dw_info" say
                    else f dw-field-type dw-type-ref end
                    f.off@ pf-cfi-uleb pf-cfi-flush
                end
            end
            0 pf-cfi-byte pf-cfi-flush pf-cfi-out 0 !
            i dw-address-out
        end
    end
end

# The type of an address of the struct.
[* | struct:int] -> [*]
word dw-address-out
    let i in
        i 2 * DW_T_STRUCT + 1 + dw-type-label ":" say
        "    db 13, 8" say
        i 2 * DW_T_STRUCT + dw-type-ref
    end
end

# A local's entry: its name, type and place.
[* | v:DwVar] -> [*]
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

# A place's label: a row's (its number twice), a span's (that and 1) or the
# code's end (one past the last span).
[* | m:int] -> [*]
word dw-mark
    dup 1 band if
        1 shr dup dw-nspans < if "..@l2see_" put put-dec else drop "..@l2pf_end" put end
    else
        "..@l2ln_" put 1 shr put-dec
    end
end

# The block of a span's code between the places: how many frames are open
# in it, and its locals.
[*, set:int, from:int | to:int] -> [*]
word dw-block
    let set from to_ in
        set 0 == if ret end
        set dw-set-rec
        let q:DwSet in
            "    db 8" say
            "    dq " put from dw-mark ", " put to_ dw-mark " - " put from dw-mark nl
            pf-cfi-out 1 ! pf-cfi-pend 0 ! q.frames@ pf-cfi-uleb pf-cfi-flush pf-cfi-out 0 !
            q.count@ for i in q.first@ i + dw-var dw-var-out end
            "    db 0" say
        end
    end
end

# A row of lines is made: its expansion.
[*] -> [*]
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

[*] -> [* | n:int]
word dw-nrows dw-rows-len @ DwRow.size / end

[* | row:int] -> [* | id:int]
word dw-row-id dw-rows @ as DwRow swap DwRow.[] DwRow.id@ end

# How many words' code started before the row.
[* | row:int] -> [* | n:int]
word dw-row-sub dw-rows @ as DwRow swap DwRow.[] DwRow.sub@ end

# The expansion is the outer one or was called in it (0: the word).
[*, id:int | outer:int] -> [* | bool]
word dw-inside?
    let id outer in
        while id outer != do
            id 0 == if 0 ret end
            id dw-rec DwExp.up@ id!
        end
        1
    end
end

# The file's number in the line table (0: no file).
[*, path:ptr | path-n:int] -> [* | n:int]
word dw-file-no
    dup 0 == if 2drop 0 ret end
    pf-file-no 1 +
end

# The file's number and the line, as ULEB128.
[*, path:ptr, path-n:int | line:int] -> [*]
word dw-place-out
    let a n l in
        pf-cfi-out 1 ! pf-cfi-pend 0 !
        a n dw-file-no pf-cfi-uleb l pf-cfi-uleb
        pf-cfi-flush pf-cfi-out 0 !
    end
end

# The number of the function of the expansion's macro (one for all of its
# expansions).
[* | id:int] -> [* | fn:int]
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

# The label of the row, or the code's end after the last one.
[* | row:int] -> [*]
word dw-label
    dup dw-nrows < if "..@l2ln_" put put-dec else drop "..@l2pf_end" put end
end

# The inlined functions from the expansion called in outer to the
# expansion id, whose code starts at the row.
[*, id:int, outer:int | row:int] -> [*]
word dw-open
    let id outer row in
        id outer == if ret end
        id dw-rec DwExp.up@ outer row dw-open
        # (to the first row that is not of it)
        row 1 +
        while dup dw-nrows < and-if dup dw-row-id id dw-inside? end do 1 + end
        let stop in
            "    db 7" say
            "    dd ..@l2dw_m" put id dw-fn put-dec " - ..@l2dw_info" say
            "    dq " put row dw-label ", " put stop dw-label " - " put row dw-label nl
        end
        id dw-rec
        let q:DwExp in q.cpath@ q.cpath_len@ q.cline@ dw-place-out end
    end
end

# The word (the sub-th, from 1, those before it written) has code of
# expansions.
[* | sub:int] -> [* | bool]
word dw-inlines?
    let s in
        while dw-row-at @ dw-nrows < and-if dw-row-at @ dw-row-sub s < end do 1 dw-row-at+! end
        dw-row-at @
        while dup dw-nrows < and-if dup dw-row-sub s == end do
            dup dw-row-id if drop 1 ret end
            1 +
        end
        drop 0
    end
end

# What the word (the sub-th, from 1) has: the functions inlined in it and
# the blocks of its spans, one ended where an inlined function starts or
# ends; and the end of the list.
[* | sub:int] -> [*]
word dw-children
    let s in
        # (the inlined function the list is in; the open span's set and where
        # its block starts)
        0 0 0 dw-row-at @ dw-span @
        let open set from r p in
            begin
                r dw-nrows < and-if r dw-row-sub s == end
                p dw-nspans < and-if p dw-span-rec DwSpan.sub@ s == end
                let inrow inspan in
                    inrow inspan or not if break end
                    inrow inspan and if
                        # (the spans up to the row's first)
                        p dw-rows @ as DwRow r DwRow.[] DwRow.spans@ <
                    else inspan end
                    if
                        set from p 2 * 1 + dw-block
                        p dw-span-rec DwSpan.set@ set! p 2 * 1 + from!
                        1 p+!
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
                        1 r+!
                    end
                end
            again
            set from p 2 * 1 + dw-block
            while open do "    db 0" say open dw-rec DwExp.up@ open! end
        end
        "    db 0" say
    end
end

# The macros' functions, which the inlined ones are instances of.
[*] -> [*]
word dw-functions
    dw-fns @ for f in
        dw-len @ DwExp.size / for i in
            i 1 + dw-rec
            let q:DwExp in
                q.fn@ f 1 + == if
                    "..@l2dw_m" put f 1 + put-dec ":" say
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

# The types the locals use.
[*] -> [*]
word dw-types
    dw-nspans 0 == if ret end
    # (1 is none)
    DW_T_STRUCT for i in i 1 != if i dw-type-label ":" say i dw-type-out end end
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

# A row of the line program where it is: its file and line
# (DW_LNS_set_file, DW_LNS_advance_line) if not those of the row before,
# DW_LNS_copy.
[*, file:int | line:int] -> [*]
word dw-advance
    let f l in
        dw-out-file @ 0 == if 1 dw-out-file! 1 dw-out-line! end
        pf-cfi-out 1 ! pf-cfi-pend 0 !
        f dw-out-file @ != if 4 pf-cfi-byte f pf-cfi-uleb f dw-out-file! end
        l dw-out-line @ != if 3 pf-cfi-byte l dw-out-line @ - pf-dw-sleb l dw-out-line! end
        1 pf-cfi-byte pf-cfi-flush pf-cfi-out 0 !
    end
end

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
[*] -> [*]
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

[*] -> [*]
word dw-done
    dw-ptr oa-unbuf dw-rows oa-unbuf
    dw-vars oa-unbuf dw-sets oa-unbuf dw-spans oa-unbuf
    dw-structs @ if dw-structs @ hfree end 0 dw-structs! 0 dw-structs-n!
    dw-kinds @ if dw-kinds @ hfree end 0 dw-kinds! 0 dw-kinds-n!
    0 dw-set! 0 dw-see-at! 0 dw-see-last! 0 dw-span! 0 dw-span-new! 0 dw-row-at!
    0 dw-now! 0 dw-at! 0 dw-last! 0 dw-fns! dw-paths oa-unbuf 0 dw-path-at!
end
