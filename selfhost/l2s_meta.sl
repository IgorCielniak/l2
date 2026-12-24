# l2s_meta - programs that watch and change their own compilation: the
# program.* events (the phases of a compile), the source their handlers
# add, the program model they read (and --emit-model writes).
#
#   event             published
#   program.parsed    the input is read; its handlers may add source, and
#                     then it is published again (a round)
#   program.checked   the stack effects are checked
#   program.emitted   the program's code is made
#   program.built     the artifact is written
#
# Without a subscriber (and without --events-stream) each is one look at
# the subscriptions.

global pg-phase     # the phase whose event is published (0: none, 1 parsed, 2 checked, 3 emitted, 4 built)
global pg-srcs      # the source added in this round (a list of pg-src records; 0: none)
global pg-late      # the last record added (the round limit's place)
global pg-file-rec  # compile-text's text is this added source's (0: another text)

# A source added: its text (a string), the handler that added it (a
# string), the file and line of the call, and the file record it is read
# as (0 until then).

#pg-phase-name [* | phase] -> [*, addr | n]
word pg-phase-name
    match
        [1] => "program.parsed" [2] => "program.checked" [3] => "program.emitted" [_] => "program.built"
    end
end

#pg-added [* | file] -> [* | record]
# The record of the source a program.parsed handler added that is read as
# the file (0: another file).
word pg-added
    dup if dup 16 + @ 0 == if 24 + @ else drop 0 end end
end

#pg-file-named [*, addr | n] -> [* | file]
# The file of the added source shown by that name (0: none).
word pg-file-named
    let a n in
        n 10 > if a 10 "<added by " s= else 0 end not if 0 ret end
        nfiles @ for
            nfiles @ r@ - files entry
            let f in
                f pg-added if f @ f 8 + @ a n s= else 0 end if f ret end
            end
        end
        0
    end
end

#pg-source-line [*, file | line] -> [*, addr, n | flag]
# The line of the added source's text.
word pg-source-line
    swap dup 40 + @ swap 32 + @
    with ln p e in
        ln @ 1 - for
            while p @ e @ < if p @ c@ '\n' != else 0 end do p p @ 1 + ! end
            p @ e @ >= if 0 0 0 ret end
            p p @ 1 + !
        end
        0
        with k in
            while p @ k @ + e @ < if p @ k @ + c@ '\n' != else 0 end do k k @ 1 + ! end
            p @ k @ 1
        end
    end
end

#pg-place [*, file | line] -> [*]
# "FILE:LINE" into ct-tb.
word pg-place
    swap file-abs-path str-text tb-append ':' tb-byte tb-dec
end

#pg-notes [* | file] -> [*]
# The notes of an error: in a handler of a program.* event, its name and
# place; in a source a handler added, the call that added it.
word pg-notes
    pg-added
    let r in
        r if
            ct-tb-n @
            let s in
                "added by ct-program-add-source at " tb-append r 16 + @ r 24 + @ pg-place
                s tb-take str-text note+
            end
        end
    end
    ev-sb @ 0 == pg-phase @ 0 == or if ret end
    ev-cnn @ 8 > if ev-cna @ 8 "program." s= else 0 end not if ret end
    ev-sb @ 16 + @ str-text find-name ct-tb-n @
    let h s in
        "event handler '" tb-append ev-sb @ 16 + @ str-text fx-source-name tb-append "'" tb-append
        h if h lw-rec 8 + @ else 0 end if
            " (" tb-append h lw-rec 8 + @ h lw-rec 32 + @ pg-place ")" tb-append
        end
        " failed in " tb-append ev-cna @ ev-cnn @ tb-append
        s tb-take str-text note+
    end
end

#b-program-add-source [*] -> [*]
# ct-program-add-source [* | text] -> [*]: a program.parsed handler's
# source, read once the round's handlers have run.  A Syntax is read as
# what emit gives (its tokens keep their places).
word b-program-add-source
    pg-phase @ 1 != if
        "[ct-argument-invalid] ct-program-add-source: source can be added only in a program.parsed handler" fail-tok
    end
    cpop
    with k v in
        k @ 4 == if k @ v @ cpush b-emit ret end
        k @ 1 != if
            k @ v @ "[ct-argument-type] ct-program-add-source expects a string or a Syntax" 0 type-fail
        end
        40 ct-alloc
        let r in
            r v @ !
            r 8 + ev-sb @ 16 + @ !
            r 16 + 0 ! r 24 + 0 ! r 32 + 0 !
            ct-op-loc @ if
                ct-op-loc @ 40 * ct-locs +
                let l in r 16 + l @ ! r 24 + l 8 + @ ! end
            end
            pg-srcs @ 0 == if pg-srcs list-make ! end
            pg-srcs @ 0 r list-push
            pg-late r !
        end
    end
end

#pg-read [* | record] -> [*]
# The added source read as the file "<added by HANDLER>" (then
# "<added by HANDLER #2>" and so on).
word pg-read
    ct-tb-n @ 1
    with r s k in
        begin
            ct-tb-n s @ !
            "<added by " tb-append r @ 8 + @ str-text fx-source-name tb-append
            k @ 1 > if " #" tb-append k @ tb-dec end
            ">" tb-append
            ct-tb s @ + ct-tb-n @ s @ - pg-file-named 0 == if break end
            k k @ 1 + !
        again
        s @ tb-take
        r @ 32 + nfiles @ files entry !
        pg-file-rec r @ !
        at-end 0 !
        r @ @ str-text rot str-text compile-text
        pg-file-rec 0 !
    end
end

#pg-emitted [* | from] -> [*]
# What a handler emitted (ct-eb from from on), read as the input's.
word pg-emitted
    let s in
        ct-eb-n @ s <= if ret end
        ct-eb s + ct-eb-n @ s - ct-str
        s ct-eb-n @ 2 pick 8 + eo-read
        ct-eb-n s !
        str-text compile-late
    end
end

#pg-limit [*, name-addr, name-n | rounds] -> (does not return)
# A phase's handlers go on changing the program.
word pg-limit
    ct-tb-n @
    let a n k s in
        "[program-rounds-exceeded] " tb-append a n tb-append " handlers still add source after " tb-append
        k tb-dec " rounds" tb-append
        pg-late @ if ": '" tb-append pg-late @ 8 + @ str-text fx-source-name tb-append "'" tb-append end
        s tb-take str-text
        pg-late @ if
            pg-late @ 16 + @ pg-late @ 24 + @
            let f l in dg-noctx 1 ! 0 0 f l fail-at end
        end
        fail
    end
end

#pg-publish [*, phase | payload] -> [*]
# The phase's event.
word pg-publish
    let p pl in
        pg-phase p ! pm-drop
        p pg-phase-name pl ev-publish
        pg-phase 0 !
    end
end

#pg-new-defs [* | top] -> [* | list]
# The handles of the definitions from the entry numbered top on that
# their names select.
word pg-new-defs
    list-make
    with i l in
        while i @ nwords @ < do
            i @ 128 * dict +
            let e in e pg-def? if l @ 11 e list-push end end
            i i @ 1 + !
        end
        l @
    end
end

#pg-def? [* | entry] -> [* | flag]
# A definition of the program: the one its name selects, not one of l2s's
# own words of top-level code nor a copy of a word (see qs-define).
word pg-def?
    let e in
        e @ e 8 + @ "__l2s_top_" starts? if 0 ret end
        e 112 + @ 0x400000000000 band if 0 ret end
        e @ e 8 + @ find-name e ==
    end
end

#program-parsed [*] -> [*]
# program.parsed {round, added}, after the input's end: what its handlers
# add is read and it is published again, until none adds anything (100
# rounds at most).
word program-parsed
    dg-errs @ 0 > prio-set @ or if ret end
    "program.parsed" ev-wanted? not if ret end
    # (the input's last token kept, as compile-tail does)
    ltok @ ltok-len @ ltok-line @ ltok-file @
    1 nwords @
    with round top in
        begin
            map-make
            let pl in
                pl "round" 0 round @ map-sput
                pl "added" 2 top @ pg-new-defs map-sput
                top nwords @ !
                ct-eb-n @
                let s in
                    1 pl pg-publish
                    pg-srcs @ 0 == ct-eb-n @ s == and tail-n @ 0 == and if break end
                    round @ 100 >= if "program.parsed" 100 pg-limit end
                    s pg-emitted
                end
            end
            pg-srcs @ pg-srcs 0 !
            let l in
                l if
                    0
                    with i in
                        while i @ l @ < do l i @ list-at 8 + @ pg-read i i @ 1 + ! end
                    end
                end
            end
            compile-tail
            dg-errs @ 0 > if break end
            round round @ 1 + !
        again
    end
    ltok-file swap ! ltok-line swap ! ltok-len swap ! ltok swap !
end

#pg-phase-run [*, phase | payload] -> [*]
# An event of a phase after the parse: its handlers' time and memory
# limited as the parse's code is; source they emit is an error (nothing
# reads it).
word pg-phase-run
    ct-eb-n @ tail-n @
    let p pl s t in
        ct-limits-begin
        p pl pg-publish
        ct-limits-end
        ct-eb-n @ s != tail-n @ t != or if
            ct-tb-n @
            let b in
                "[ct-argument-invalid] a " tb-append p pg-phase-name tb-append
                " handler emitted source, which nothing reads: source can be added only in a program.parsed handler" tb-append
                b tb-take str-text 0 0 0 0 fail-at
            end
        end
    end
end

#program-checked [*] -> [*]
# program.checked {round, warnings, last}, after the stack checks; last: no other
# phase follows (as the later ones').
word program-checked
    dg-errs @ 0 > if ret end
    "program.checked" ev-wanted? not if ret end
    map-make
    let pl in
        pl "round" 0 1 map-sput
        pl "warnings" 0 dg-warns @ map-sput
        pl "last" 0 "--check" given? opt-ir @ or opt-eff @ or 0 != map-sput
        2 pl pg-phase-run
    end
end

#program-emitted [*] -> [*]
# program.emitted {words, bytes, last}, once the code nothing reaches is
# dropped: the words written and the assembly's length.  Not for --check.
word program-emitted
    dg-errs @ 0 > if ret end
    "program.emitted" ev-wanted? not if ret end
    "--check" given? if ret end
    map-make 0
    with pl n in
        nwords @ for
            nwords @ r@ - 128 * dict +
            dup pg-def? if 88 + @ 0 >= if n n @ 1 + ! end else drop end
        end
        pl @ "words" 0 n @ map-sput
        pl @ "bytes" 0 on @ map-sput
        pl @ "last" 0 opt-noart @ opt-asm @ or 0 != map-sput
        3 pl @ pg-phase-run
    end
end

#program-built [*] -> [*]
# program.built {artifact, kind, last}, the artifact written (its absolute path;
# exe, shared, static, obj or module).
word program-built
    opt-asm @ if ret end
    "program.built" ev-wanted? not if ret end
    map-make
    let pl in
        pl "artifact" 1 out-path @ dup strlen abs-path-str map-sput
        pl "kind" 1 art-text ct-str map-sput
        pl "last" 0 1 map-sput
        4 pl pg-phase-run
    end
    # (what its handlers told)
    dg-warns @ dg-errs @ or dg-n @ 0 > or if
        obuf @ on @ dg-finish on swap ! obuf swap !
    end
end

# ---- The program model -------------------------------------------------------
#
# What the program is made of, for the handlers of program.* events and for
# --emit-model: its definitions (as the handles ct-definition-get gives),
# types, imports and files, and which definition calls which.  The indexes
# are made when first asked for.

global pm-calls     # how many calls (cl-tab) and definitions the
global pm-words     # call index was made of (it is made again when they change)
global pm-to        # each call's callee: a definition's number, -1 none
global pm-coff      # the calls by caller: pm-cidx's cells of definition i
global pm-cidx      # from pm-coff's cell i to its cell i + 1
global pm-boff      # and by callee
global pm-bidx
global pm-mark      # the last walk (pm-walk) that saw each definition
global pm-walk
global pm-rch       # the definitions the program reaches, a byte each (0: not known)
global pm-tys       # the structs read: records of 4 cells (see pm-struct)
global pm-tyn
global pm-tycap
global pm-mk        # what made the definitions not written in a file as they
global pm-mkn       # are: records of 6 cells (see pm-note-made)
global pm-mkcap
global pm-mkof      # each definition's record (its number from 1; 0: none), and
global pm-mkw       # (pm-mkof made of that many definitions)
global pm-lns       # its line in its file (pm-place)
global pm-path      # --emit-model's file (0: none)

#pm-entry [* | i] -> [* | entry]
inline word pm-entry 128 * dict + end
#pm-num [* | entry] -> [* | i]
inline word pm-num dict - 128 / end
#pm-cell [*, i | cells-var] -> [* | addr]
inline word pm-cell @ swap 8 * + end

#pm-grow [*, addr, n, cap-var | size] -> [* | addr']
# The table of n records with room for one more: moved to a larger one,
# its room counted in cap-var, when it is full.
word pm-grow
    let a n cv size in
        n cv @ < if a ret end
        cv n 2 * 64 max !
        cv @ size * halloc
        let t in
            n if t a n size * memmove a hfree end
            t
        end
    end
end

#pm-frame [*, entry | token] -> [*]
# The text just pushed (push-input) is the expansion of the macro named at
# the token.
word pm-frame
    mdepth @ 0x7fffffffffff band
    with e t f in
        f @ 56 + e @ ! f @ 64 + t @ !
    end
end

#pm-frame-macro [*] -> [*, entry | token]
# The outermost macro whose expansion is being read (0 0: none).
word pm-frame-macro
    0 0 mdepth @
    with e t m in
        while m @ 47 shr 0 > do
            m @ 0x7fffffffffff band
            let f in
                f 56 + @ if e f 56 + @ ! t f 64 + @ ! end
                m f 24 + @ !
            end
        end
        e @ t @
    end
end

#pm-note-made [* | lw-rec] -> [*]
# What makes the definition being read, which no file has as it is: the
# word compile-time code ran it from, the struct or the macro, by its name
# (address, length) and place in a file (the file, line and column).
word pm-note-made
    lw-tab - 64 / pm-entry tok-emitter
    let e w0 in
        w0
        dup 0 == if drop tok @ rs-region if rs-src @ else 0 end end
        let w in
            w if e w pm-note-word ret end
        end
        gen-at @ if tok @ gen-at 24 + @ >= tok @ gen-at 32 + @ < and else 0 end if
            gen-at @ in-cimp? if ret end
            # (struct, cstruct or cunion: the word before the name)
            gen-at @ 1 -
            with q in
                while q @ c@ c-space? do q q @ 1 - ! end
                q @ 1 +
                let qe in
                    while q @ 1 - c@ dup 0 != swap c-space? not and do q q @ 1 - ! end
                    e q @ qe q @ - gen-at 8 + @ gen-at 16 + @ q @ col-of pm-note-add
                end
            end
            ret
        end
        pm-frame-macro
        let m t in
            m if
                t addr-place
                let f a in
                    f if e m @ m 8 + @ f f a file-line-of a col-of pm-note-add end
                end
            end
        end
    end
end

#pm-note-word [*, entry | rec] -> [*]
# Made by an immediate word's run (its emit-rec): the outermost one's, the
# word that is in a file.
word pm-note-word
    while dup 40 + @ do 40 + @ end
    let e w in w @ let d in e d @ d 8 + @ w 8 + @ w 16 + @ w 24 + @ pm-note-add end end
end

#pm-note-add [*, entry, name, name-n, file, line | column] -> [*]
word pm-note-add
    pm-mk pm-mk @ pm-mkn @ pm-mkcap 48 pm-grow !
    pm-mkn @ 48 * pm-mk @ +
    pm-mkn 1 +!
    let e a n f l c r in
        r e ! r 8 + a ! r 16 + n ! r 24 + f ! r 32 + l ! r 40 + c !
    end
end

#pm-group [*, keys, n, groups, off-var | idx-var] -> [*]
# The rows 0 to n - 1 by their key (keys: a cell each, 0 to groups - 1, or
# -1: in no group), in order in each: idx-var's cells of group g from
# off-var's cell g to its cell g + 1.
word pm-group
    let keys n groups ov iv in
        ov @ if ov @ hfree iv @ hfree end
        groups 2 + 8 * halloc dup groups 2 + 8 * 0 memset_bytes ov swap !
        n 1 max 8 * halloc iv swap !
        # (each group's count at g + 1, summed, then moved as its rows are
        # placed)
        n for i in
            keys i 8 * + @
            let k in k 0 >= if k 2 + groups 1 + min ov pm-cell 1 +! end end
        end
        groups for i in
            i 1 + ov pm-cell i ov pm-cell @ +!
        end
        n for i in
            keys i 8 * + @
            let k in
                k 0 >= if
                    k 1 + ov pm-cell
                    let c in c @ iv pm-cell i ! c 1 +! end
                end
            end
        end
    end
end

#pm-index [*] -> [*]
# The call index, made when it is not or the program changed since.
word pm-index
    pm-to @ 0 != pm-calls @ ncalls @ == and pm-words @ nwords @ == and if ret end
    pm-to @ if pm-to @ hfree pm-mark @ hfree end
    pm-calls ncalls @ ! pm-words nwords @ !
    ncalls @ 1 max 8 * halloc
    let from in
        pm-to ncalls @ 1 max 8 * halloc !
        pm-mark nwords @ 1 + 8 * halloc ! pm-mark @ nwords @ 1 + 8 * 0 memset_bytes pm-walk 0 !
        ncalls @ for i in
            i 24 * cl-tab +
            let c in
                from i 8 * + c @ -2 band pm-num !
                i pm-to pm-cell c 8 + @ c 16 + @ find-name dup if pm-num else drop -1 end !
            end
        end
        from ncalls @ nwords @ pm-coff pm-cidx pm-group
        pm-to @ ncalls @ nwords @ pm-boff pm-bidx pm-group
        from hfree
    end
end

#pm-callees [* | entry] -> [* | list]
# The definitions it calls, each once, in the order of its first calls.
word pm-callees
    pm-index
    pm-walk 1 +!
    pm-num list-make
    let e l in
        e 1 + pm-coff pm-cell @ e pm-coff pm-cell @
        let to from in
            to from - for i in
                from i + pm-cidx pm-cell @ pm-to pm-cell @
                let c in
                    c 0 >= if c pm-mark pm-cell @ pm-walk @ != else 0 end if
                        c pm-mark pm-cell pm-walk @ !
                        l 11 c pm-entry list-push
                    end
                end
            end
        end
        l
    end
end

#pm-callers [* | entry] -> [* | list]
# The program's definitions that call it, in the order they were made.
word pm-callers
    pm-index
    pm-walk 1 +!
    pm-num list-make
    let e l in
        e 1 + pm-boff pm-cell @ e pm-boff pm-cell @
        let to from in
            to from - for i in
                from i + pm-bidx pm-cell @ 24 * cl-tab + @ -2 band
                let c in
                    c pg-def? if c pm-num pm-mark pm-cell @ pm-walk @ != else 0 end if
                        c pm-num pm-mark pm-cell pm-walk @ !
                        l 11 c list-push
                    end
                end
            end
        end
        l
    end
end

#pm-reached? [* | entry] -> [* | flag]
# The program reaches it from main (or a word kept whole): by the calls as
# they were read, or, once the code is made, by those the optimizer left.
word pm-reached?
    pm-rch @ 0 == if
        pm-rch nwords @ 1 max halloc !
        # (reached is the compile's own again after it)
        nwords @ 1 max halloc
        let kept in
            kept reached nwords @ memmove
            rch-raw pg-phase @ 3 < ! mark-reached rch-raw 0 !
            pm-rch @ reached nwords @ memmove
            reached kept nwords @ memmove
            kept hfree
        end
    end
    pm-num pm-rch @ + c@
end

#pg-handled? [*] -> [* | flag]
# Something handles an event published after the parse (the stream alone
# does not).
word pg-handled? "program.checked" ev-handled? "program.emitted" ev-handled? or "program.built" ev-handled? or end

#pm-drop [*] -> [*]
# The indexes made again when next asked for (another phase, or the
# program changed).
word pm-drop
    pm-calls -1 ! pm-mkw -1 !
    pm-rch @ if pm-rch @ hfree pm-rch 0 ! end
end

#pm-file-num [* | file] -> [* | i]
inline word pm-file-num files - 64 / end

#pm-made [* | entry] -> [* | record]
# What made it (pm-note-made's record; 0: it is written in a file).
word pm-made pm-num pm-mkof pm-cell @ dup if 1 - 48 * pm-mk @ + end end

#pm-place [* | entry] -> [*, file | line]
# Where it is: the file and line of what made it, or its keyword's, or its
# name's (an extern's); file 0: nowhere.
word pm-place
    let e in
        e pm-made dup if dup 24 + @ swap 32 + @ ret end
        drop
        e lw-rec 8 + @ dup if e lw-rec 32 + @ ret end
        drop
        e extern? if
            e def-name-at addr-place
            let f a in f if f f a file-line-of ret end end
        end
        # (read by ct-definition-register-source: at the word that ran it)
        e def-name-at rs-region if rs-src @ else 0 end
        let w in
            w 0 == if 0 0 ret end
            e w pm-note-word
            e pm-num pm-mkof pm-cell pm-mkn @ !
            e pm-made
            let r in r 24 + @ r 32 + @ end
        end
    end
end

#pm-made-place [* | entry] -> [*, file | line]
# pm-place, the records of what made the definitions looked up first.
word pm-made-place pm-makers pm-place end

#pm-line< [*, i | j] -> [* | flag]
# Definition i's line is before j's.
word pm-line< pm-lns pm-cell @ swap pm-lns pm-cell @ > end

#pm-makers [*] -> [*]
# pm-mkof made, when it is not or the program changed since.
word pm-makers
    pm-mkof @ 0 != pm-mkw @ nwords @ == and if ret end
    pm-mkof @ if pm-mkof @ hfree pm-lns @ hfree end
    pm-mkw nwords @ !
    nwords @ 8 * 8 +
    let size in
        pm-mkof size halloc dup size 0 memset_bytes !
        pm-lns size halloc !
    end
    pm-mkn @ for i in
        i 48 * pm-mk @ +
        let r in r @ pm-num pm-mkof pm-cell i 1 + ! end
    end
end

#pm-defs [*] -> [* | list]
# The program's definitions: by file, in the order the files were read,
# then by line.
word pm-defs
    pm-makers
    0 0 list-make
    with off idx l in
        nwords @ 1 max 8 * halloc
        let keys in
            nwords @ for i in
                keys i 8 * +
                i pm-entry dup pg-def? if
                    pm-place i pm-lns pm-cell swap !
                    dup if pm-file-num else drop -1 end
                else drop -1 end
                !
            end
            keys nwords @ nfiles @ off idx pm-group
            keys hfree
        end
        nfiles @ for f in
            f off pm-cell @ f 1 + off pm-cell @
            let a b in
                # (in the order they were made they are nearly in the order of
                # their lines)
                b a - for k in
                    a k + idx pm-cell @ a k +
                    with x j in
                        while j @ a > if x @ j @ 1 - idx pm-cell @ pm-line< else 0 end do
                            j @ idx pm-cell j @ 1 - idx pm-cell @ !
                            j j @ 1 - !
                        end
                        j @ idx pm-cell x @ !
                    end
                end
            end
        end
        nfiles @ off pm-cell @ for i in l @ 11 i idx pm-cell @ pm-entry list-push end
        off @ hfree idx @ hfree
        l @
    end
end

#pm-made? [* | file] -> [* | flag]
# A text the compiler made, no file of its own (a frontend's tokens, a
# definition written again, added source).
word pm-made? dup 16 + @ swap 24 + @ over 0 == if drop drop 1 else drop drop 0 end end

#pm-files [*] -> [* | list]
# The paths of the files read, each once: the program's own first, then
# the stdlib's, in the order they were read.
word pm-files
    list-make map-make
    let l seen in
        2 for own in
            nfiles @ for i in
                i files entry
                let f in
                    f pm-made? if 0 else f own-file? 0 != own 0 == == end if
                        f file-abs-path
                        let p in
                            seen 1 p map-find 0 < if
                                seen 1 p 0 1 map-put
                                l 1 p list-push
                            end
                        end
                    end
                end
            end
        end
        l
    end
end

#pm-imports [*] -> [* | list]
# The imports read: maps {path resolved file line own?}.
word pm-imports
    list-make
    let l in
        nedges @ for i in
            i 48 * edges +
            let g in
                g @ if
                    map-make
                    let m in
                        m "path" 1 g 24 + @ g 32 + @ ct-str map-sput
                        g 40 + @ if
                            m "resolved" 1 g 40 + @ file-abs-path map-sput
                        else
                            m "resolved" 7 0 map-sput
                        end
                        m "file" 1 g @ file-abs-path map-sput
                        m "line" 0 g 8 + @ map-sput
                        m "own?" 0 g @ own-file? 0 != map-sput
                        l 8 m list-push
                    end
                end
            end
        end
        l
    end
end

# The types: the structs, cstructs and cunions as they are read (pm-struct),
# and enum.sl's, which it keeps in ct_store.sl's store.

#pm-struct [*, addr | n] -> [*]
# A struct, cstruct or cunion being read (its name): its record, the name
# (a string), where the name stands, its file and its line.
word pm-struct
    let a n in
        pm-tys pm-tys @ pm-tyn @ pm-tycap 32 pm-grow !
        pm-tyn @ 32 * pm-tys @ +
        let r in
            r a n ct-str ! r 8 + a !
            r 16 + gen-at 8 + @ ! r 24 + gen-at 16 + @ !
        end
        pm-tyn 1 +!
    end
end

#pm-const [*, addr, n, suffix | suffix-n] -> [*, value | flag]
# The value of the word named by the two texts, one that is a number.
word pm-const
    ct-tb-n @
    let a n b bn s in
        a n tb-append b bn tb-append
        ct-tb s + ct-tb-n @ s - find-name
        ct-tb-n s !
        let e in
            e 0 == if 0 0 ret end
            e 32 + @ 1 == if e 40 + @ e 48 + @ text-value ret end
            e lw-rec dup 16 + @ swap 24 + @
            let o oe in
                oe o - 48 == if o @ 1 == else 0 end if o 8 + @ 1 else 0 0 end
            end
        end
    end
end

#pm-token [* | at] -> [*, addr | n]
# The text's next token from at on (comments passed over; n 0: its end).
word pm-token
    with p in
        begin
            while p @ c@ c-space? if p @ c@ 0 != else 0 end do p p @ 1 + ! end
            p @ c@ '#' != if break end
            while p @ c@ '\n' != p @ c@ 0 != and do p p @ 1 + ! end
        again
        p @
        while p @ c@ c-space? not if p @ c@ 0 != else 0 end do p p @ 1 + ! end
        p @ over -
    end
end

#pm-put-const [*, map, key, key-n, addr, n, suffix | suffix-n] -> [*]
# The map's key: the value of the word named by the texts, or nil.
word pm-put-const
    pm-const
    let m k kn v ok in m k kn ok if 0 v else 7 0 end map-sput end
end

#pm-field [*, name, name-n, field, field-n, type, type-n | elem] -> [* | map]
# A struct's field {name offset size count type}; elem: the size of one of
# its count elements (0: it is one).
word pm-field
    map-make ct-tb-n @
    let na nn fa fn ta tn elem m s in
        na nn tb-append "." tb-append fa fn tb-append
        s tb-take str-text
        let qa qn in
            m "name" 1 fa fn ct-str map-sput
            m "offset" qa qn ".offset" pm-put-const
            m "size" qa qn ".size" pm-put-const
            m "count" 0 elem map-sput
            m "type" 1 ta tn ct-str map-sput
        end
        m
    end
end

#pm-struct-map [* | record] -> [* | map]
# A struct's map, its fields read from its text.
word pm-struct-map
    map-make list-make
    let r m l in
        r @ str-text
        let na nn in
            m "name" 1 r @ map-sput
            # (the word before the name)
            r 8 + @ 1 -
            with q in
                while q @ c@ c-space? do q q @ 1 - ! end
                q @ 1 + 6 - 6 "cunion" s= if "cunion" else q @ 1 + 7 - 7 "cstruct" s= if "cstruct" else "struct" end end
                let fa fn in m "form" 1 fa fn ct-str map-sput end
            end
            m "size" na nn ".size" pm-put-const
            na nn ".align" pm-const
            let al ok in m "align" 0 ok if al else 1 end map-sput end
            m "file" r 16 + @ if 1 r 16 + @ file-abs-path else 7 0 end map-sput
            m "line" 0 r 24 + @ map-sput
            # (field NAME TYPE... and cfield NAME TYPE...)
            r 8 + @ nn +
            with p in
                begin
                    p @ pm-token
                    let ka kn in
                        kn 0 == if break end
                        ka kn "end" s= if break end
                        ka kn + pm-token
                        let fa fn in
                            fa fn + pm-token drop
                            let ta in
                                # (to the next field's word or the end)
                                ta p swap !
                                ta
                                with te in
                                    begin
                                        p @ pm-token
                                        let xa xn in
                                            xn 0 == xa xn ka kn s= or xa xn "end" s= or if break end
                                            te xa xn + ! p xa xn + !
                                        end
                                    again
                                    ta te @ ta - pm-elems
                                    let ty tyn cnt in l 8 na nn fa fn ty tyn cnt pm-field list-push end
                                end
                            end
                        end
                    end
                again
            end
        end
        m "fields" 2 l map-sput
        m
    end
end

#pm-elems [*, type | type-n] -> [*, type, type-n' | count]
# A field's type without its count (int 4: int, 4), one when it has none.
word pm-elems
    let a n in
        n
        with k in
            while k @ 0 > if a k @ 1 - + c@ digit-value 10 < else 0 end do k k @ 1 - ! end
            k @ 0 == k @ n == or if 1 else a k @ 1 - + c@ c-space? not end if a n 1 ret end
            0
            n k @ - for i in 10 * a k @ i + + c@ '0' - + end
            let c in
                while a k @ 1 - + c@ c-space? do k k @ 1 - ! end
                a k @ c
            end
        end
    end
end

#pm-store [*] -> [* | map]
# ct_store.sl's store (an empty map: not used).
word pm-store
    # (its entry in the chain of its name: after the parse a macro never
    # expanded is unregistered)
    "_ct-store-anchor" bucket @
    with e in
        while e @ do
            e @ @ e @ 8 + @ "_ct-store-anchor" s= if e @ 120 + @ if e @ 120 + @ ret end end
            e e @ 64 + @ !
        end
    end
    map-make
end

#pm-get [*, map, key | key-n] -> [* | payload]
# The map's value at the key (0: none).
word pm-get map-lookup if nip else 2drop 0 end end

#pm-enum-map [* | record] -> [* | map]
# enum.sl's record of a type as a type's map.
word pm-enum-map
    map-make list-make
    let r m l in
        r "name" pm-get str-text r "form" pm-get r "members" pm-get
        let na nn form ms in
            m "name" 1 na nn ct-str map-sput
            m "form" 1 form map-sput
            form str-text "variant" s= if
                m "size" na nn ".size" pm-put-const
            else
                m "size" 0 8 map-sput
            end
            m "align" 0 8 map-sput
            m "file" 7 0 map-sput m "line" 7 0 map-sput
            ms if
                ms @ for i in
                    ms i list-at 8 + @ map-make
                    let c x in
                        x "name" 1 c "name" pm-get map-sput
                        x "value" 0 c "value" pm-get map-sput
                        c "fields" pm-get
                        let cf in cf if x "fields" 2 cf map-sput end end
                        l 8 x list-push
                        # (where its first member's word is made from)
                        i 0 == if
                            c "full" pm-get dup if str-text find-name end
                            dup if
                                pm-made-place
                                let f ln in
                                    f if m "file" 1 f file-abs-path map-sput m "line" 0 ln map-sput end
                                end
                            else drop end
                        end
                    end
                end
            end
        end
        m "fields" 2 l map-sput
        m
    end
end

#pm-types [*] -> [* | list]
# The program's types: maps {name form size align file line fields}, the
# structs, then enum.sl's.
word pm-types
    list-make
    let l in
        pm-tyn @ for i in l 8 i 32 * pm-tys @ + pm-struct-map list-push end
        pm-store
        let st in
            st "enum.types" pm-get
            let ts in
                ts if
                    ts @ for i in
                        ct-tb-n @
                        let s in
                            "enum.type:" tb-append ts i list-at 8 + @ str-text tb-append
                            s tb-take str-text
                        end
                        let ka kn in st ka kn pm-get end
                        dup if l 8 rot pm-enum-map list-push else drop end
                    end
                end
            end
        end
        l
    end
end

#pm-word-name [* | op] -> [*, addr | n]
word pm-word-name
    match
        [0] => "ct-program-defs" [1] => "ct-program-types" [2] => "ct-program-imports" [3] => "ct-program-files"
        [4] => "ct-def-callees" [5] => "ct-def-callers" [6] => "ct-def-reached?" [_] => "ct-def-own?"
    end
end

#b-program-model [* | op] -> [*]
# The words reading the program: ct-program-defs (0), ct-program-types (1),
# ct-program-imports (2), ct-program-files (3), ct-def-callees (4),
# ct-def-callers (5), ct-def-reached? (6), ct-def-own? (7).
word b-program-model
    let op in
        pg-phase @ 0 == if
            ct-tb-n @
            let s in
                "[ct-argument-invalid] " tb-append op pm-word-name tb-append
                ": the program is still being read (use it in a program.* handler)" tb-append
                s tb-take str-text fail-tok
            end
        end
        op match
            [0] => 2 pm-defs cpush
            [1] => 2 pm-types cpush
            [2] => 2 pm-imports cpush
            [3] => 2 pm-files cpush
            [4] => op pm-word-name md-reader pm-callees 2 swap cpush
            [5] => op pm-word-name md-reader pm-callers 2 swap cpush
            [6] => op pm-word-name md-reader pm-reached? 0 != cpush-int
            [_] => op pm-word-name md-reader pm-made-place drop dup if own-file? 0 != end cpush-int
        end
    end
end

# ---- --emit-model ------------------------------------------------------------

#pm-made-by [* | record] -> [* | map]
# {name file line column}: what made a definition (pm-note-made's record).
word pm-made-by
    map-make
    let r m in
        m "name" 1 r 8 + @ r 16 + @ fx-source-name ct-str map-sput
        m "file" 1 r 24 + @ file-abs-path map-sput
        m "line" 0 r 32 + @ map-sput
        m "column" 0 r 40 + @ map-sput
        m
    end
end

#pm-found [* | entry] -> [*, cells | left]
# The cells it takes and leaves (-1: not known), of a word without an
# effect comment.
word pm-found
    let e in
        e 32 + @ 1 == if 0 1 ret end
        e extern? if e @ e 8 + @ fx-effect-of drop let k net needs in k if needs dup net + else -1 -1 end end ret end
        e fx-found
    end
end

#pm-cells [* | n] -> [*, kind | payload]
# A count of cells, or nil (-1).
word pm-cells dup 0 < if drop 7 0 else 0 swap end end

#pm-def-map [* | entry] -> [* | map]
# A definition's map in the model: {name kind file line own? in out effect
# made_by}, in and out the cells it takes and leaves (declared, its
# comment's or those the stack check found; null: not known, out also of a
# word that does not return), effect its comment's.
word pm-def-map
    map-make
    let e m in
        m "name" 1 e @ e 8 + @ fx-source-name ct-str map-sput
        m "kind" 1 e md-kind-text ct-str map-sput
        e pm-place
        let f l in
            m "file" 1 f file-abs-path map-sput
            m "line" 0 l map-sput
            m "own?" 0 f own-file? 0 != map-sput
        end
        e md-effect-push
        cpop cpop
        let ok op ik ip in
            ok 7 == ik 7 == and if
                e pm-found
                let ti to in m "in" ti pm-cells map-sput m "out" to pm-cells map-sput end
            else
                m "in" ik ip map-sput m "out" ok op map-sput
            end
        end
        e fx-read
        fx-ok @ if m "effect" 1 fx-txa @ fx-txn @ ct-str map-sput end
        e pm-made
        let mk in mk if m "made_by" 8 mk pm-made-by map-sput end end
        m
    end
end

#pm-write-list [*, key, key-n | list] -> [*]
# "KEY": [values], a value a line, into ct-tb.
word pm-write-list
    let ka kn l in
        ka kn tb-json ":[" tb-append
        l @ for i in
            i if "," tb-append end
            "\n" tb-append
            l i list-at val@ repr-value
        end
        "]" tb-append
    end
end

#pm-write [*, path, addr | n] -> [*]
# The text written as the file (its directories made).
word pm-write
    let path a n in
        path oa-mkdirs
        path 0x241 420 syscall.open
        let fd in
            fd 0 < if
                ct-tb-n @
                let s in
                    "cannot write " tb-append path dup strlen tb-append
                    ct-tb s + ct-tb-n @ s - l2s-die
                end
            end
            fd a n write-all
            fd syscall.close drop
        end
    end
end

#pm-emit [*] -> [*]
# --emit-model's file: {"defs":[...],"types":[...],"imports":[...]}.
word pm-emit
    pm-path @ 0 == if ret end
    pg-phase @ pg-phase 2 !
    ct-tb-n @ pm-defs list-make
    let ph s ds l in
        ds @ for i in l 8 ds i list-at 8 + @ pm-def-map list-push end
        "{" tb-append "defs" l pm-write-list
        ",\n" tb-append "types" pm-types pm-write-list
        ",\n" tb-append "imports" pm-imports pm-write-list
        "}\n" tb-append
        pm-path @ ct-tb s + ct-tb-n @ s - pm-write
        ct-tb-n s !
        pg-phase ph !
    end
end

# ---- Plugins (-p NAME[=ARG]) ------------------------------------------------
#
# Each is a file read before the input as `import PATH as NAME` in a file
# <plugins>, so its words are NAME.w; then its plugin-init runs, if it has
# one, ct-plugin-arg giving ARG.

global plg-list     # the options' values, strings (0: no -p)
global plg-paths    # the files read of them: NAME, path, real path (strings)
global plg-files    # how many file records they read: the input's is after them
global plg-arg      # the argument of the plugin whose plugin-init runs (0: none)
global plg-tok      # NAME, looked for
global plg-meta     # 1: a metaprogram is looked for, not a plugin

#plg-add [*, addr | n] -> [*]
# An option -p's value.
word plg-add
    plg-list @ 0 == if plg-list list-make ! end
    let a n in plg-list @ 1 a n ct-str list-push end
end

#input-file [*] -> [* | rec]
# The input's file record.
word input-file plg-files @ files entry end

#b-plugin-arg [*] -> [*]
# ct-plugin-arg [*] -> [* | arg]: the argument given to the plugin whose
# plugin-init runs, nil when none.
word b-plugin-arg plg-arg @ if 1 plg-arg @ else 7 0 end cpush end

#plg-is-path? [*, addr | n] -> [* | flag]
# NAME is a path: it has a / or ends in .sl.
word plg-is-path?
    let a n in
        a n '/' index_of_byte 0 >= if 1 ret end
        n 3 > if a n + 3 - 3 ".sl" s= else 0 end
    end
end

#plg-stem [*, addr | n] -> [*, addr | n]
# The name of a plugin's words: the file's, without .sl.
word plg-stem
    let a n in
        a n dir-length
        let d in
            a d + n d -
            let b m in b m 3 > if b m + 3 - 3 ".sl" s= else 0 end if m 3 - else m end end
        end
    end
end

#plg-dirs [*, quotation] -> [*]
# The directories plugins are looked for in, as an import's: each a word
# [*, addr | n] -> [* | stop?] runs on, until one gives 1.
word plg-dirs
    let w in
        "" w call if ret end
        "stdlib/" w call if ret end
        nincs @ 2 - 0 max for
            nincs @ r@ - incs entry dup @ swap 8 + @ w call if ret end
        end
        nincs @ 2 min for
            nincs @ 2 min r@ - incs entry dup @ swap 8 + @ w call if ret end
        end
    end
end

global plg-found    # plg-find's: the path found (a string, 0: none)
global plg-real     # and the file it is
global plg-best     # plg-near's: the nearest name yet, and its distance
global plg-bestd

#plg-try [*, dir | dir-len] -> [* | found?]
# The file (the token) looked for in the directory.
word plg-try
    let a n in
        # (a directory without its /)
        n 0 > if a n + 1 - c@ '/' != else 0 end if
            ct-tb-n @
            let s in a n tb-append '/' tb-byte s tb-take str-text end
        else a n end
        open-at
        let p pn fd in
            fd 0 < if 0 ret end
            plg-found p pn ct-str !
            ct-tb-n @ fd tb-real-path tb-take plg-real swap !
            fd syscall.close drop
            1
        end
    end
end

#plg-tried [*, dir | dir-len] -> [* | 0]
# "\n  - PATH", for the error.
word plg-tried tried+ 0 end

#plg-see [*, dir | dir-len] -> [* | 0]
# The plugins in the directory compared with the name (plg-tok).
word plg-see
    ct-tb-n @
    let s in
        dup 0 == if drop drop "./" end tb-append
        plg-meta @ if "/meta" else "/plugins" end tb-append
        s tb-cstr
    end
    let p in
        p 0x10000 0 syscall.open dup 0 < if drop 0 ret end syscall.close drop
        p dir-names
        let l in
            l @ for
                l @ r@ - l swap list-at 8 + @ str-text
                let a n in
                    n 3 > if a n + 3 - 3 ".sl" s= else 0 end if
                        plg-tok @ str-text a n 3 - plg-bestd @ 1 - osa
                        let d in
                            d plg-bestd @ < if plg-bestd d ! plg-best a n 3 - ct-str ! end
                        end
                    end
                end
            end
        end
        0
    end
end

#plg-unfound [* | name] -> (does not return)
word plg-unfound
    ct-tb-n @
    let nm s in
        plg-meta @ if "[error] --metaprogram: '" else "[plugin-not-found] plugin '" end tb-append nm str-text tb-append "' not found" tb-append
        plg-best 0 ! plg-bestd nm @ 3 / 1 + 3 min 1 + ! plg-tok nm !
        nm str-text plg-is-path? not if
            &plg-see plg-dirs
            plg-best @ if "; did you mean '" tb-append plg-best @ str-text tb-append "'?" tb-append end
        end
        "\ntried:" tb-append
        nm str-text plg-is-path? if "" tried+ else &plg-tried plg-dirs end
        plg-meta @ if '\n' tb-byte 2 ct-tb s + ct-tb-n @ s - write-all 1 exit end
        s tb-take str-text fail
    end
end

#plg-find [* | name] -> [* | path]
# The plugin's file (plg-meta: the metaprogram's), an error when there is
# none.
word plg-find
    let nm in
        plg-found 0 !
        nm str-text plg-is-path? if
            nm str-text tok-len swap ! tok swap !
            "" plg-try drop
        else
            ct-tb-n @
            let s in
                plg-meta @ if "meta/" else "plugins/" end tb-append nm str-text tb-append ".sl" tb-append
                s tb-take str-text tok-len swap ! tok swap !
            end
            &plg-try plg-dirs
        end
        plg-found @ dup 0 == if drop nm plg-unfound end
    end
end

#plg-text [* | from] -> [*]
# The text put into ct-tb from there on read as <plugins>.
word plg-text
    tb-take
    at-end 0 !
    str-text "<plugins>" compile-text
end

#plg-one [*, addr | n] -> [*]
# The plugin NAME[=ARG] loaded.
word plg-one
    let a n in
        a n '=' index_of_byte
        let k in
            plg-arg k 0 < if 0 else a k + 1 + n k - 1 - ct-str end !
            k 0 < if n else k end
        end
        let m in
            m 0 == if "[plugin-invalid] -p: a plugin's name is expected (-p NAME[=ARG])" fail end
            a m ct-str plg-find
            let path in
                a m plg-stem
                let na nn in
                    # (read once, its plugin-init run for each -p)
                    plg-paths @ @ 3 / for
                        plg-paths @ @ 3 / r@ - 3 *
                        let i in
                            plg-paths @ i list-at 8 + @ str-text na nn s= if
                                plg-paths @ i 2 + list-at 8 + @ str-text plg-real @ str-text s= not if
                                    ct-tb-n @
                                    let s in
                                        "[plugin-invalid] two plugins are named '" tb-append na nn tb-append "': " tb-append
                                        plg-paths @ i 1 + list-at 8 + @ str-text tb-append " and " tb-append path str-text tb-append
                                        s tb-take str-text fail
                                    end
                                end
                            end
                        end
                    end
                    plg-paths @ 1 na nn ct-str list-push plg-paths @ 1 path list-push plg-paths @ 1 plg-real @ list-push
                    ct-tb-n @
                    let s in
                        "import \"" tb-append path str-text tb-append "\" as " tb-append na nn tb-append "\n" tb-append
                        s plg-text
                    end
                    ct-tb-n @
                    let s in
                        na nn tb-append ".plugin-init" tb-append
                        ct-tb s + ct-tb-n @ s - find-name if
                            ct-tb-n s !
                            "compile-time " tb-append na nn tb-append ".plugin-init\n" tb-append
                            s plg-text
                        else ct-tb-n s ! end
                    end
                end
            end
        end
        plg-arg 0 !
    end
end

#plg-load [*] -> [*]
# The plugins of the command line, in their order.
word plg-load
    plg-paths list-make !
    plg-list @ @ for
        plg-list @ plg-list @ @ r@ - list-at 8 + @ str-text plg-one
        dg-errs @ 0 > if dg-finish end
    end
    plg-files nfiles @ !
    last-def 0 ! last-entry 0 !
end

# ---- --metaprogram FILE ----------------------------------------------------
# FILE is a program, compiled into the cache as --build's script is, and run
# with the command line's other arguments in place of the compiler, whose
# status is its own: it decides what is compiled (stdlib/build.sl's
# compilations, run with $L2S).

global opt-meta     # the source is a metaprogram

#meta-given [*] -> [*, value | i]
# The --metaprogram before `--`: its index in argv, and its value (C
# strings; 0 0: none, or no value after it).
word meta-given
    1
    let i in
        while i argc < do
            argv i 8 * + @ dup strlen
            let a n in
                a n "--" s= if 0 0 ret end
                a n "--metaprogram=" starts_with? if a 14 + i ret end
                a n "--metaprogram" s= if
                    i 1 + argc < if argv i 1 + 8 * + @ i else 0 0 end ret
                end
                a n value-option-c? if i 1 + i! end
            end
            i 1 + i!
        end
        0 0
    end
end

#meta-begin [*] -> [*, input | i]
# With --metaprogram, its file as the input, the arguments after it left
# for it and none read as l2s's own (i: argc); else 0 1.
word meta-begin
    meta-given
    let v i in
        i 0 == if 0 1 ret end
        argv i 8 * + @ strlen 13 > if 1 else 2 end
        let k in
            while i k + argc < do
                argv i 8 * + argv i k + 8 * + @ !
                i 1 + i!
            end
            argc k - keep-args
        end
        opt-meta 1 ! opt-build 1 ! opt-run 1 ! run-from 1 !
        v argc
    end
end

#meta-path [* | name] -> [* | path]
# The metaprogram's file: a path, or meta/NAME.sl where imports are.
word meta-path
    plg-meta 1 !
    dup strlen ct-str plg-find
    plg-meta 0 !
    str-text c-copy
end

#build-lock [* | dir] -> [*]
# Held until the program compiled into the directory runs: others that
# want it at the same time wait, and find it up to date.
word build-lock
    ct-tb-n @
    let s in
        dup strlen tb-append "/lock" tb-append
        s tb-take str-text c-copy dup oa-mkdirs
        # (O_CREAT | O_RDWR | O_CLOEXEC; LOCK_EX)
        0x80042 420 syscall.open
        dup 0 >= if 2 2 73 syscall drop else drop end
    end
end
