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
# A record of dw-tab, 96 bytes: the expansion's region (see xr-add), the
# expansion it was called in (an id, 0: none), the macro's name (address,
# length), the path (as %line has it: address, length) and line of the
# macro, those of the call, the macro's function (an id, 0: not made) and
# whether code of it was written.

global dw-ptr           # the records (a buffer: address, bytes used, room)
global dw-len
global dw-cap
global dw-now           # the expansion of the last %line (0: none)
global dw-at            # the frame pass: the expansion the code is of,
global dw-last          # that of the last row,
global dw-rows          # and each row's, with how many words' code started
global dw-rows-len      # before it (a buffer, 16 bytes a row)
global dw-rows-cap
global dw-out-file      # the line program's file and line (0: at its start)
global dw-out-line
global dw-fns           # how many macros' functions there are
global dw-line-a        # that line: its path (an address) and number
global dw-line-l
global dw-line-on       # and where the code after it starts in the output
global dw-paths         # the files' paths, as %line has them (a buffer): file, address, length
global dw-paths-len
global dw-paths-cap
global dw-path-at       # the last one asked for

#dw-rec [* | id:int] -> [* | record]
word dw-rec 1 - 96 * dw-ptr @ + end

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
                dw-paths 24 oa-room
                dw-paths @ dw-paths-len @ +
                dup f ! dup 8 + out ! 16 + k !
                24 dw-paths-len+!
            end
        end
    end
end

#dw-path [* | file:File] -> [*, addr:ptr | n:int]
# The file's path as %line has it (always the same address).
word dw-path
    let f in
        dw-path-at @ dw-paths-len @ < if dw-paths @ dw-path-at @ + @ f != else 1 end if
            0
            while dup dw-paths-len @ < if dup dw-paths @ + @ f != else 0 end do 24 + end
            dup dw-path-at!
            dw-paths-len @ >= if f dw-path-make end
        end
        dw-paths @ dw-path-at @ + dup 8 + @ swap 16 + @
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
        let q in
            q 88 + @ if ret end
            q 88 + 1 !
            q 8 + @ dw-enter
            q 56 + @ 0 == if ret end
            # (the line has code already)
            q 72 + @ dw-line-l @ == q 56 + @ dw-line-a @ == and on @ dw-line-on @ != and if ret end
            q 56 + @ q 64 + @ q 72 + @ q 8 + @ dw-line-of
            "    nop" say
        end
    end
end

#dw-in? [*, addr:ptr | region] -> [* | flag:flag]
word dw-in? let a r in a r @ >= a r 8 + @ < and end end

#dw-given? [*, addr:ptr | region] -> [* | flag:flag]
# The byte an expansion's token was made from is after the call's name in
# the same text: the macro read it there.
word dw-given?
    let a r in
        r 48 + @
        let t in
            a t <= if 0 ret end
            a addr-file
            let f in f if t addr-file f == ret end end
            a xr-find dup 0 == if drop 0 ret end
            t xr-find ==
        end
    end
end

#dw-made-from [*, addr:ptr | region] -> [* | addr:ptr]
# What the region's token at the address was made from (0: no text).
word dw-made-from
    let a r in
        r 72 + @
        dup -1 == if drop a ao-template ret end
        dup -2 == if drop r 88 + @ a r @ - + end
    end
end

#dw-rewrite? [* | region] -> [* | flag:flag]
# The region is no macro's: a rewrite's or a token hook's.
word dw-rewrite? 64 + @ 0 == end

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
            let r in
                r 0 == if
                    any not if 0 0 ret end
                    a ao-template
                    let t in
                        t 0 == t a == or if 0 0 ret end
                        t a!
                    end
                # (a macro that makes the definition itself is not called in it)
                elif dw-def-at r dw-in? if a 0 ret
                elif r dw-rewrite? if r 48 + @ a! 1 any!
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

#dw-id [* | region] -> [* | id:int]
# The macro's expansion's record.
word dw-id
    let r in
        dw-len @ 96 /
        while dup 0 > do
            dup dw-rec @ r == if ret end
            1 -
        end
        drop
        r 80 + @
        let p in
            p if p dw-id else r 48 + @ 1 dw-of nip end
        end
        r 64 + @ def-name-at dw-place r 48 + @ dw-place
        let up da dn dl ca cn cl in
            dw-ptr 96 oa-room
            dw-ptr @ dw-len @ +
            let q in
                q r ! q 8 + up ! q 16 + r 32 + @ ! q 24 + r 40 + @ !
                q 32 + da ! q 40 + dn ! q 48 + dl !
                q 56 + ca ! q 64 + cn ! q 72 + cl ! q 80 + 0 ! q 88 + 0 !
            end
            96 dw-len+!
        end
        dw-len @ 96 /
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
                let q in q 32 + @ pa! q 40 + @ pn! q 48 + @ l! end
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
    while dup dw-rec 8 + @ do dw-rec 8 + @ end
    0 dw-now!
    dw-rec dup 56 + @ 0 == if drop ret end
    dup 56 + @ swap dup 64 + @ swap 72 + @ dw-line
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
    dw-rows 16 oa-room
    dw-rows @ dw-rows-len @ +
    dup dw-at @ ! 8 + pf-subs 8 + @ 24 / !
    16 dw-rows-len+!
    dw-at @ dw-last!
end

#dw-nrows [*] -> [* | n:int]
word dw-nrows dw-rows-len @ 16 / end

#dw-row-id [* | row:int] -> [* | id:int]
word dw-row-id 16 * dw-rows @ + @ end

#dw-row-sub [* | row:int] -> [* | n:int]
# How many words' code started before the row.
word dw-row-sub 16 * dw-rows @ + 8 + @ end

#dw-inside? [*, id:int | outer:int] -> [* | flag:flag]
# The expansion is the outer one or was called in it (0: the word).
word dw-inside?
    let id outer in
        while id outer != do
            id 0 == if 0 ret end
            id dw-rec 8 + @ id!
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
    let q in
        q 80 + @ if q 80 + @ ret end
        dw-len @ 96 / for i in
            i 1 + dw-rec
            let o in
                o 80 + @ 0 != o 48 + @ q 48 + @ == and if
                    o 16 + @ o 24 + @ q 16 + @ q 24 + @ s=
                    o 32 + @ o 40 + @ q 32 + @ q 40 + @ s= and
                    if q 80 + o 80 + @ ! q 80 + @ ret end
                end
            end
        end
        1 dw-fns+!
        q 80 + dw-fns @ !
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
        id dw-rec 8 + @ outer row dw-open
        # (to the first row that is not of it)
        row 1 +
        while dup dw-nrows < if dup dw-row-id id dw-inside? else 0 end do 1 + end
        let stop in
            "    db 7" say
            "    dd ..@l2dw_m" type id dw-fn put-dec " - ..@l2dw_info" say
            "    dq " type row dw-label ", " type stop dw-label " - " type row dw-label nl
        end
        id dw-rec
        let q in q 56 + @ q 64 + @ q 72 + @ dw-place-out end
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
                            open dw-rec 8 + @ open!
                        end
                        id open i dw-open
                        id open!
                    end
                end
            end
            while open do "    db 0" say open dw-rec 8 + @ open! end
        end
        "    db 0" say
    end
end

#dw-functions [*] -> [*]
# The macros' functions, which the inlined ones are instances of.
word dw-functions
    dw-fns @ for f in
        dw-len @ 96 / for i in
            i 1 + dw-rec
            let q in
                q 80 + @ f 1 + == if
                    "..@l2dw_m" type f 1 + put-dec ":" say
                    pf-cfi-out 1 ! pf-cfi-pend 0 !
                    4 pf-cfi-byte
                    q 24 + @ for k in q 16 + @ k + c@ pf-cfi-byte end
                    0 pf-cfi-byte 1 pf-cfi-byte
                    pf-cfi-flush pf-cfi-out 0 !
                    q 32 + @ q 40 + @ q 48 + @ dw-place-out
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
