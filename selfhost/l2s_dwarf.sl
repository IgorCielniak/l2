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
end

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
                    a i + c@
                    dup '\\' == over '"' == or if '\\' out k + swap c! k 1 + k! end
                    out k + swap c! k 1 + k!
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

#dw-line [*, path:ptr, path-n:int | line:int] -> [*]
# A %line: the code after it is that line's.
word dw-line
    ct-tb-n @
    let a n l s in
        "%line " tb-append l tb-dec "+0 \"" tb-append a n tb-append '"' tb-byte
        ct-tb s + ct-tb-n @ s - say
        s ct-tb-n swap !
        a dw-line-a! l dw-line-l! on @ dw-line-on!
    end
end

#dw-line-of [*, path:ptr, path-n:int, line:int | id:int] -> [*]
# A %line of the expansion's code (0: of no macro's), but one the code is
# at already.
word dw-line-of
    let a n l id in
        id id dw-now @ == and l dw-line-l @ == and a dw-line-a @ == and if ret end
        a n l dw-line
        id dw-now!
        id 0 == if ret end
        ct-tb-n @
        let s in
            ";%l2at " tb-append id tb-dec
            ct-tb s + ct-tb-n @ s - say
            s ct-tb-n swap !
            on @ dw-line-on!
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
    0 dw-now!
    tok @ addr-file not if
        # (a word a macro makes)
        tok @ 0 dw-of drop
        dup if
            dw-place
            let pa pn l in pa if pa pn l dw-line ret end end
        else drop end
    end
    file @ dw-path tok-line @ dw-line
end

#dw-leave [*] -> [*]
# The definition's end: what follows is no macro's (its line the call's).
word dw-leave
    dw-now @ dup 0 == if drop ret end
    while dup dw-rec DwExp.up@ do dw-rec DwExp.up@ end
    0 dw-now!
    dw-rec
    let q:DwExp in
        q.cpath@ 0 == if ret end
        q.cpath@ q.cpath_len@ q.cline@ dw-line
    end
end

# ---- The frame pass

#dw-at-line [*, p:ptr | end:ptr] -> [*]
# A line `;%l2at N`: the code after it is of that expansion.
word dw-at-line
    dw-len @ 0 == if 2drop ret end
    over - dup 7 > if over 7 ";%l2at " s= else 0 end not if 2drop ret end
    drop 7 + 20 pf-dw-num drop dw-at!
end

#dw-row [*] -> [*]
# A row of lines is made: its expansion.
word dw-row
    dw-rows DwRow.size oa-room
    dw-rows @ dw-rows-len @ +
    let r:DwRow in dw-at @ r.id! pf-subs OaBuf.n@ PfSub.size / r.sub! end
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
# The word (the sub-th, from 1) has code of expansions.
word dw-inlines?
    let s in
        dw-nrows for i in
            i dw-row-sub s == if i dw-row-id if 1 ret end end
        end
        0
    end
end

#dw-inlined [* | sub:int] -> [*]
# The functions inlined in the word (the sub-th, from 1), and the end of
# its children.
word dw-inlined
    let s in
        0
        let open in
            dw-nrows for i in
                i dw-row-sub s == if
                    i dw-row-id
                    let id in
                        while id open dw-inside? not do
                            "    db 0" say
                            open dw-rec DwExp.up@ open!
                        end
                        id open i dw-open
                        id open!
                    end
                end
            end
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
                    q.len@ for k in q.name@ k + c@ pf-cfi-byte end
                    0 pf-cfi-byte 1 pf-cfi-byte
                    pf-cfi-flush pf-cfi-out 0 !
                    q.path@ q.path_len@ q.line@ dw-place-out
                    break
                end
            end
        end
    end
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
# decl_line), 6 a word's with inlined ones (as 3, with children), 7 an
# inlined one (abstract_origin, low_pc, high_pc, call_file, call_line; with
# children).
word dw-abbrevs
    dw-fns @ 0 == if ret end
    "    db 4, 46, 0, 3, 8, 32, 11, 58, 15, 59, 15, 0, 0" say
    "    db 6, 46, 1, 3, 8, 17, 1, 18, 7, 63, 25, 0, 0" say
    "    db 7, 29, 1, 49, 19, 17, 1, 18, 7, 88, 15, 89, 15, 0, 0" say
end

#dw-done [*] -> [*]
word dw-done
    dw-ptr oa-unbuf dw-rows oa-unbuf
    0 dw-now! 0 dw-at! 0 dw-last! 0 dw-fns! dw-paths oa-unbuf 0 dw-path-at!
end
