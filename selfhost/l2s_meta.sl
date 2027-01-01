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

import lang/short_circuit.sl
global pg-comes     # program-parsed is to run at the input's end
global pg-phase     # the phase whose event is published (0: none, 1 parsed, 2 checked, 3 emitted, 4 built)
global pg-srcs      # the source added in this round (a list of AddedSources; 0: none)
global pg-late      # the last record added (the round limit's place)
global pg-file-rec  # compile-text's text is this added source's (0: another text)

# A source added.
struct AddedSource
    field text StrRec*
    field handler StrRec*   # what added it
    field file File*        # the place of the call
    field line int
    field read File*        # the file it is read as (0 until then)
end

[* | phase:int] -> [*, addr:ptr | n:int]
word pg-phase-name
    match
        [1] => "program.parsed" [2] => "program.checked" [3] => "program.emitted" [5] => "lint" [_] => "program.built"
    end
end

# The record of the source a program.parsed handler added that is read as
# the file (0: another file).
[* | file:File] -> [* | record:AddedSource]
word pg-added
    dup if dup File.dev@ 0 == if File.ino@ as AddedSource else drop 0 end end
end

# The file of the added source shown by that name (0: none).
[*, addr:ptr | n:int] -> [* | file:File]
word pg-file-named
    let a n in
        n 10 > and-if a 10 "<added by " s= end not if 0 ret end
        nfiles @ for
            nfiles @ r@ - files entry
            let f:File in
                f pg-added and-if f.path@ f.path_len@ a n s= end if f ret end
            end
        end
        0
    end
end

# The line of the added source's text.
[*, file:File | line:int] -> [*, addr:ptr|0, n:int | bool]
word pg-source-line
    swap dup File.start@ swap File.end@
    let ln p e in
        ln 1 - for
            while p e < and-if p u8@ '\n' != end do 1 p+! end
            p e >= if 0 0 0 ret end
            1 p+!
        end
        0
        let k in
            while p k + e < and-if p k + u8@ '\n' != end do 1 k+! end
            p k 1
        end
    end
end

# "FILE:LINE" into ct-tb.
[*, file:File | line:int] -> [*]
word pg-place
    swap file-abs-path str-text tb-append ':' tb-byte tb-dec
end

# The notes of an error: in a handler of a program.* event, its name and
# place; in a source a handler added, the call that added it.
[* | file:File] -> [*]
word pg-notes
    pg-added
    let r:AddedSource in
        r if
            ct-tb-n @
            let s in
                "added by ct-program-add-source at " tb-append r.file@ r.line@ pg-place
                s tb-take str-text note+
            end
        end
    end
    pg-reading @ if
        ct-tb-n @
        let s in
            "reading the bodies program.checked handlers gave" tb-append pg-rep-names
            s tb-take str-text note+
        end
    end
    ev-sb @ 0 == pg-phase @ 0 == or if ret end
    ev-cnn @ 8 > and-if ev-cna @ 8 "program." s= end not if ret end
    ev-sb @ Subscription.handler@ str-text find-name ct-tb-n @
    let h s in
        "event handler '" tb-append ev-sb @ Subscription.handler@ str-text fx-source-name tb-append "'" tb-append
        h and-if h lw-rec Def.file@ end if
            " (" tb-append h lw-rec Def.file@ h lw-rec Def.line@ pg-place ")" tb-append
        end
        " failed in " tb-append ev-cna @ ev-cnn @ tb-append
        s tb-take str-text note+
    end
end

# ct-program-add-source [* | text:any] -> [*]: a program.parsed handler's
# source, read once the round's handlers have run.  A Syntax is read as
# what emit gives (its tokens keep their places).
[*] -> [*]
word b-program-add-source
    pg-phase @ 1 != if
        "[ct-argument-invalid] ct-program-add-source: source can be added only in a program.parsed handler" fail-tok
    end
    cpop
    let k v in
        k 4 == if k v cpush b-emit ret end
        k 1 != if
            k v "[ct-argument-type] ct-program-add-source expects a string or a Syntax" 0 type-fail
        end
        AddedSource.size ct-alloc
        let r:AddedSource in
            v r.text! ev-sb @ Subscription.handler@ r.handler! 0 r.file! 0 r.line! 0 r.read!
            ct-op-loc @ if
                ct-locs ct-op-loc @ CtPlace.[]
                let l:CtPlace in l.file@ r.file! l.line@ r.line! end
            end
            pg-srcs @ 0 == if pg-srcs list-make ! end
            pg-srcs @ 0 r list-push
            pg-late r !
        end
    end
end

# The added source read as the file "<added by HANDLER>" (then
# "<added by HANDLER #2>" and so on).
[* | record:AddedSource] -> [*]
word pg-read
    ct-tb-n @ 1
    let r s k in
        begin
            ct-tb-n s !
            "<added by " tb-append r AddedSource.handler@ str-text fx-source-name tb-append
            k 1 > if " #" tb-append k tb-dec end
            ">" tb-append
            ct-tb s + ct-tb-n @ s - pg-file-named 0 == if break end
            1 k+!
        again
        s tb-take
        r nfiles @ files entry AddedSource.read!
        pg-file-rec r !
        at-end 0 !
        r AddedSource.text@ str-text rot str-text compile-text
        pg-file-rec 0 !
    end
end

# What a handler emitted (ct-eb from from on), read as the input's.
[* | from:int] -> [*]
word pg-emitted
    let s in
        ct-eb-n @ s <= if ret end
        ct-eb s + ct-eb-n @ s - ct-str
        s ct-eb-n @ 2 pick 8 + eo-read
        ct-eb-n s !
        str-text compile-late
    end
end

# A phase's handlers go on changing the program.
[*, name-addr:ptr, name-n:int | rounds:int] -> [*]
word pg-limit
    ct-tb-n @
    let a n k s in
        "[program-rounds-exceeded] " tb-append a n tb-append " handlers still add source after " tb-append
        k tb-dec " rounds" tb-append
        pg-late @ if ": '" tb-append pg-late @ AddedSource.handler@ str-text fx-source-name tb-append "'" tb-append end
        s tb-take str-text
        pg-late @ if
            pg-late @ AddedSource.file@ pg-late @ AddedSource.line@
            let f l in dg-noctx 1 ! 0 0 f l fail-at end
        end
        fail
    end
end noreturn

# The phase's event.
[*, phase:int | payload:CtMap] -> [*]
word pg-publish
    let p pl in
        pg-phase p ! pm-drop
        p pg-phase-name pl ev-publish
        pg-phase 0 !
    end
end

# The event eval.checked: an eval's text or an input of the REPL is read, and
# its code has not run.
[*] -> [*]
word eval-read
    "eval.checked" ev-handled? if "eval.checked" map-make ev-publish end
end

# The handles of the definitions from the entry numbered top on that
# their names select.
[* | top:int] -> [* | list:CtList]
word pg-new-defs
    list-make
    let i l in
        while i nwords @ < do
            dict i Entry.[]
            let e:Entry in e pg-def? if l 11 e list-push end end
            1 i+!
        end
        l
    end
end

# A definition of the program: the one its name selects, not one of l2s's
# own words of top-level code nor a copy of a word (see qs-define).
[* | entry:Entry] -> [* | bool]
word pg-def?
    let e:Entry in
        e.name@ e.name_len@ "__l2s_top_" starts? if 0 ret end
        fv-nv @ if e.name@ e.name_len@ "_fmt_call_" starts? if 0 ret end end
        e.flags@ 0x20000000000000 band if 0 ret end
        e.name@ e.name_len@ find-name e ==
    end
end

# program.parsed {round, added}, after the input's end: what its handlers
# add, and the bodies they give words, are read and it is published again,
# until none does (100 rounds at most).
[*] -> [*]
word program-parsed
    dg-errs @ 0 > prio-set @ or if ret end
    "program.parsed" ev-wanted? not if ret end
    # (the input's last token kept, as compile-tail does)
    ltok @ ltok-len @ ltok-line @ ltok-file @
    1 nwords @
    let round top in
        begin
            map-make
            let pl in
                pl "round" 0 round map-sput
                pl "added" 2 top pg-new-defs map-sput
                nwords @ top!
                ct-eb-n @
                let s in
                    1 pl pg-publish
                    pg-srcs @ 0 == ct-eb-n @ s == and tail-n @ 0 == and ct-pend-n @ 0 == and if break end
                    round 100 >= if "program.parsed" 100 pg-limit end
                    s pg-emitted
                end
            end
            pg-srcs @ pg-srcs 0 !
            let l:CtList in
                l if
                    0
                    let i in
                        while i l.count@ < do l i list-at Value.payload@ pg-read 1 i+! end
                    end
                end
            end
            # (the bodies its handlers gave words)
            ct-pend-n @ if "" compile-late end
            compile-tail
            dg-errs @ 0 > if break end
            1 round+!
        again
    end
    ltok-file swap ! ltok-line swap ! ltok-len swap ! ltok swap !
end

# An event of a phase after the parse: its handlers' time and memory
# limited as the parse's code is; source they emit is an error (nothing
# reads it).
[*, phase:int | payload:CtMap] -> [*]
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
        p 2 > ct-pend-n @ 0 != and if
            ct-tb-n @
            let b in
                "[ct-argument-invalid] a " tb-append p pg-phase-name tb-append
                " handler changed a definition, whose code is made: it can be in a program.parsed or program.checked handler" tb-append
                b tb-take str-text 0 0 0 0 fail-at
            end
        end
    end
end

global pg-reps      # the bodies a round's program.checked handlers replaced: handle, handler by twos (0: none)
global pg-reading   # the bodies are being read
global pg-marks     # what the stack checks told: two Tolds, before them and after

struct Told
    field cap int           # ecap-buf's bytes
    field buf int           # dg-buf's
    field warns int
    field errs int
    field checks int        # chk-errs
end

# How much has been told so far.
[* | told:Told] -> [*]
word check-mark
    let c:Told in
        ecap-n @ c.cap! dg-n @ c.buf! dg-warns @ c.warns! dg-errs @ c.errs! chk-errs @ c.checks!
    end
end

# What the stack checks told, taken back: they run again.
[*] -> [*]
word check-untell
    pg-marks @ dup Told.size +
    let a:Told b:Told in
        ecap-buf @ ecap-n a.cap@ b.cap@ cut-bytes
        dg-buf dg-n a.buf@ b.buf@ cut-bytes
        dg-warns dg-warns @ b.warns@ a.warns@ - - !
        dg-errs dg-errs @ b.errs@ a.errs@ - - !
        chk-errs chk-errs @ b.checks@ a.checks@ - - !
    end
end

# The bytes from from to to taken out.
[*, buffer:ptr, count-addr:ptr, from:int | to:int] -> [*]
word cut-bytes
    let p c a b in
        b a > if
            p a + p b + c @ b - memmove
            c c @ b a - - !
        end
    end
end

# The checks of the definitions selected that need no code, made
# before any is written: their errors come before the emission's.
[*] -> [*]
word stack-checks
    pg-marks @ if pg-marks @ check-mark end
    1 ef-later! 0 ef-errors!
    "checks" tr-in
    "label clashes" tr-in label-clash-check tr-out
    "return stack" tr-in rstack-check tr-out
    "stack effects" tr-in
    rc-st @ rc-off @ not and opt-nopass @ 1 band 0 == and if rc-rs-pre rc-rsd 1 ! end
    0 ef-left-of!
    fx-analyse
    # (--no-kinds, --no-type-check)
    -1 begin ef-errors-after dup 0 == if break end dup ef-tell-of again drop
    0 ef-later! 0 ef-errors!
    tr-out tr-out
    pg-marks @ if pg-marks @ Told.size + check-mark end
end

# The stack checks, then program.checked {round, warnings, last}: the
# bodies its handlers give words (ct-def-replace) are read, the checks run
# again and the event is published again, until none is given (20 rounds at
# most).  last: no other phase follows (as the later ones').
[*] -> [*]
word program-checks
    dg-errs @ 0 > "program.checked" ev-wanted? not or if stack-checks ret end
    pg-marks 80 ct-alloc !
    stack-checks
    dg-errs @ 0 > if ret end
    1
    let round in
        begin
            pg-reps 0 !
            map-make
            let pl in
                pl "round" 0 round map-sput
                pl "warnings" 0 dg-warns @ map-sput
                pl "last" 0 "--check" given? opt-ir @ or opt-eff @ or 0 != map-sput
                2 pl pg-phase-run
            end
            ct-pend-n @ 0 == dg-errs @ 0 > or if break end
            round 20 >= if pg-body-limit end
            pg-reread
            dg-errs @ 0 > if dg-finish end
            check-untell stack-checks
            1 round+!
        again
    end
end

# The definitions given a new body read, as the input's.
[*] -> [*]
word pg-reread
    ltok @ ltok-len @ ltok-line @ ltok-file @
    parse-done 0 !
    ct-limits-begin pg-reading 1 !
    "" compile-late compile-tail
    fv-nv @ if fv-define end
    pg-reading 0 !
    ct-limits-end
    parse-done 1 !
    ltok-file swap ! ltok-line swap ! ltok-len swap ! ltok swap !
end

# ": 'WORD' (by 'HANDLER'), ..." of the bodies replaced last, into ct-tb.
[*] -> [*]
word pg-rep-names
    pg-reps @ 0 == if ret end
    pg-reps @
    let l in
        l @ 2 / 5 min for
            l @ 2 / 5 min r@ - 2 *
            let i in
                i if ", '" else ": '" end tb-append
                l i list-at Value.payload@ dup @ swap 8 + @ fx-source-name tb-append "' (by '" tb-append
                l i 1 + list-text fx-source-name tb-append "')" tb-append
            end
        end
    end
end

# program.checked's handlers go on replacing bodies.
[*] -> [*]
word pg-body-limit
    ct-tb-n @
    let s in
        "[program-rounds-exceeded] program.checked handlers still replace bodies after 20 rounds" tb-append
        pg-rep-names
        s tb-take str-text 0 0 0 0 fail-at
    end
end noreturn

# program.emitted {words, bytes, last}, once the code nothing reaches is
# dropped: the words written and the assembly's length.  Not for --check.
[*] -> [*]
word program-emitted
    dg-errs @ 0 > if ret end
    "program.emitted" ev-wanted? not if ret end
    "--check" given? if ret end
    map-make 0
    let pl n in
        nwords @ for
            dict nwords @ r@ - Entry.[]
            dup pg-def? if Entry.label@ 0 >= if 1 n+! end else drop end
        end
        pl "words" 0 n map-sput
        pl "bytes" 0 on @ map-sput
        pl "last" 0 opt-noart @ opt-asm @ or 0 != map-sput
        # (what is written next, for a handler that writes a file by it)
        opt-noart @ not opt-asm @ or opt-leak @ not and out-path @ and if
            pl "artifact" 1 out-path @ dup strlen abs-path-str map-sput
            "program.emitted" ev-handled? if out-path @ oa-mkdirs end
        end
        3 pl pg-phase-run
    end
end

# program.built {artifact, kind, last}, the artifact written (its absolute path;
# exe, shared, static, obj or module).
[*] -> [*]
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
# --emit-model: its definitions (as the handles ct-def-candidates gives),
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
global pm-mk        # what made the definitions not written in a file as they
global pm-mkn       # are (MadeBy)
global pm-mkcap
global pm-mkof      # each definition's record (its number from 1; 0: none), and
global pm-mkw       # (pm-mkof made of that many definitions)
global pm-lns       # its line in its file (pm-place)
global pm-path      # --emit-model's file (0: none)

[* | i:int] -> [* | entry:Entry]
inline word pm-entry Entry.size * dict + end
[* | entry:Entry] -> [* | i:int]
inline word pm-num entry-no end
[*, i:int | cells-var:ptr] -> [* | addr:ptr]
inline word pm-cell @ swap 8 * + end

# The table of n records with room for one more: moved to a larger one,
# its room counted in cap-var, when it is full.
[*, addr:ptr, n:int, cap-var:ptr | size:int] -> [* | addr:ptr]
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

# The text just pushed (push-input) is the expansion of the macro named at
# the token.
[*, entry:Entry | token:ptr] -> [*]
word pm-frame
    mdepth @ 0x7fffffffffff band
    let e t f in
        f e InputFrame.macro! f t InputFrame.mactok!
    end
end

# The outermost macro whose expansion is being read (0 0: none).
[*] -> [*, entry:Entry | token:ptr]
word pm-frame-macro
    0 0 mdepth @
    let e t m in
        while m 47 shr 0 > do
            m 0x7fffffffffff band
            let f:InputFrame in
                f.macro@ if f.macro@ e! f.mactok@ t! end
                f.depth@ m!
            end
        end
        e t
    end
end

# What makes the definition being read, which no file has as it is (a MadeBy).
[* | rec:Def] -> [*]
word pm-note-made
    lw-tab - Def.size / pm-entry tok-emitter
    let e w0 in
        w0
        dup 0 == if drop tok @ rs-region if rs-src @ else 0 end end
        let w in
            w if e w pm-note-word ret end
        end
        gen-at GenAt.at@ and-if tok @ gen-at GenAt.start@ >= tok @ gen-at GenAt.end@ < and end if
            gen-at GenAt.at@ in-cimp? if ret end
            # (struct, cstruct or cunion: the word before the name)
            gen-at GenAt.at@ 1 -
            let q in
                while q u8@ c-space? do -1 q+! end
                q 1 +
                let qe in
                    while q 1 - u8@ dup 0 != swap c-space? not and do -1 q+! end
                    e q qe q - gen-at GenAt.file@ gen-at GenAt.line@ q col-of pm-note-add
                end
            end
            ret
        end
        pm-frame-macro
        let m:Entry t in
            m if
                t addr-place
                let f a in
                    f if e m.name@ m.name_len@ f f a file-line-of a col-of pm-note-add end
                end
            end
        end
    end
end

# Made by an immediate word's run (its emit-rec): the outermost one's, the
# word that is in a file.
[*, entry:Entry | rec:WordRun] -> [*]
word pm-note-word
    while dup WordRun.by@ do WordRun.by@ end
    let e w:WordRun in w.entry@ let d:Entry in e d.name@ d.name_len@ w.file@ w.line@ w.col@ pm-note-add end end
end

[*, entry:Entry, name:ptr, name-n:int, file:File, line:int | column:int] -> [*]
word pm-note-add
    pm-mk pm-mk @ pm-mkn @ pm-mkcap MadeBy.size pm-grow !
    pm-mk @ pm-mkn @ MadeBy.[]
    pm-mkn 1 +!
    let e a n f l c r:MadeBy in
        e r.entry! a r.name! n r.name_len! f r.file! l r.line! c r.col!
    end
end

# The rows 0 to n - 1 by their key (keys: a cell each, 0 to groups - 1, or
# -1: in no group), in order in each: idx-var's cells of group g from
# off-var's cell g to its cell g + 1.
[*, keys:ptr, n:int, groups:int, off-var:ptr | idx-var:ptr] -> [*]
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

# The call index, made when it is not or the program changed since.
[*] -> [*]
word pm-index
    pm-to @ 0 != pm-calls @ ncalls @ == and pm-words @ nwords @ == and if ret end
    pm-to @ if pm-to @ hfree pm-mark @ hfree end
    pm-calls ncalls @ ! pm-words nwords @ !
    ncalls @ 1 max 8 * halloc
    let from in
        pm-to ncalls @ 1 max 8 * halloc !
        pm-mark nwords @ 1 + 8 * halloc ! pm-mark @ nwords @ 1 + 8 * 0 memset_bytes pm-walk 0 !
        ncalls @ for i in
            cl-tab i CallSite.[]
            let c:CallSite in
                from i 8 * + c.by@ -2 band as Entry pm-num !
                i pm-to pm-cell c.name@ c.name_len@ find-name dup if pm-num else drop -1 end !
            end
        end
        # (a name looked up may define a struct's words, whose calls are more)
        pm-calls @ ncalls @ != pm-words @ nwords @ != or if from hfree pm-index ret end
        from ncalls @ nwords @ pm-coff pm-cidx pm-group
        pm-to @ ncalls @ nwords @ pm-boff pm-bidx pm-group
        from hfree
    end
end

# The definitions it calls, each once, in the order of its first calls.
[* | entry:Entry] -> [* | list:CtList]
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
                    c 0 >= and-if c pm-mark pm-cell @ pm-walk @ != end if
                        c pm-mark pm-cell pm-walk @ !
                        l 11 c pm-entry list-push
                    end
                end
            end
        end
        l
    end
end

# The program's definitions that call it, in the order they were made.
[* | entry:Entry] -> [* | list:CtList]
word pm-callers
    pm-index
    pm-walk 1 +!
    pm-num list-make
    let e l in
        e 1 + pm-boff pm-cell @ e pm-boff pm-cell @
        let to from in
            to from - for i in
                cl-tab from i + pm-bidx pm-cell @ CallSite.[] CallSite.by@ -2 band as Entry
                let c:Entry in
                    c pg-def? and-if c pm-num pm-mark pm-cell @ pm-walk @ != end if
                        c pm-num pm-mark pm-cell pm-walk @ !
                        l 11 c list-push
                    end
                end
            end
        end
        l
    end
end

# The program reaches it from main (or a word kept whole): by the calls as
# they were read, or, once the code is made, by those the optimizer left.
[* | entry:Entry] -> [* | flag:int]
word pm-reached?
    pm-rch @ 0 == if
        pm-rch nwords @ 1 max halloc !
        # (reached is the compile's own again after it)
        nwords @ 1 max halloc
        let kept in
            kept reached nwords @ memmove
            # (--no-dce keeps the others in the program: not reached all the same)
            no-dce @ no-dce 0 !
            rch-raw pg-phase @ 3 < ! mark-reached rch-raw 0 !
            no-dce swap !
            pm-rch @ reached nwords @ memmove
            reached kept nwords @ memmove
            kept hfree
        end
    end
    pm-num pm-rch @ + u8@
end

# Something handles an event published after the parse (the stream alone
# does not).
[*] -> [* | bool]
word pg-handled? "program.checked" ev-handled? "program.emitted" ev-handled? or "program.built" ev-handled? or end

# The indexes made again when next asked for (another phase, or the
# program changed).
[*] -> [*]
word pm-drop
    pm-calls -1 ! pm-mkw -1 !
    pm-rch @ if pm-rch @ hfree pm-rch 0 ! end
end

[* | file:File] -> [* | i:int]
inline word pm-file-num files - File.size / end

# What made it (pm-note-made's record; 0: it is written in a file).
[* | entry:Entry] -> [* | record:MadeBy]
word pm-made pm-num pm-mkof pm-cell @ dup if 1 - pm-mk @ swap MadeBy.[] end end

# Where it is: the file and line of what made it, or its keyword's, or its
# name's (an extern's); file 0: nowhere.
[* | entry:Entry] -> [*, file:File|0 | line:int]
word pm-place
    let e in
        e pm-made dup if dup MadeBy.file@ swap MadeBy.line@ ret end
        drop
        e lw-rec Def.file@ dup if e lw-rec Def.line@ ret end
        drop
        e extern? if
            e def-name-at addr-place
            let f a in f if f f a file-line-of ret end end
        end
        # (read by ct-def-register-source: at the word that ran it)
        e def-name-at rs-region if rs-src @ else 0 end
        let w in
            w 0 == if 0 0 ret end
            e w pm-note-word
            e pm-num pm-mkof pm-cell pm-mkn @ !
            e pm-made
            let r:MadeBy in r.file@ r.line@ end
        end
    end
end

# pm-place, the records of what made the definitions looked up first.
[* | entry:Entry] -> [*, file:File | line:int]
word pm-made-place pm-makers pm-place end

# Definition i's line is before j's.
[*, i:int | j:int] -> [* | bool]
word pm-line< pm-lns pm-cell @ swap pm-lns pm-cell @ > end

# pm-mkof made, when it is not or the program changed since.
[*] -> [*]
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
        pm-mk @ i MadeBy.[]
        let r:MadeBy in r.entry@ pm-num pm-mkof pm-cell i 1 + ! end
    end
end

# The program's definitions: by file, in the order the files were read,
# then by line.
[*] -> [* | list:CtList]
word pm-defs
    pm-makers
    0 0 list-make
    let off idx l in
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
            keys nwords @ nfiles @ &off &idx pm-group
            keys hfree
        end
        nfiles @ for f in
            f &off pm-cell @ f 1 + &off pm-cell @
            let a b in
                # (in the order they were made they are nearly in the order of
                # their lines)
                b a - for k in
                    a k + &idx pm-cell @ a k +
                    let x j in
                        while j a > and-if x j 1 - &idx pm-cell @ pm-line< end do
                            j &idx pm-cell j 1 - &idx pm-cell @ !
                            -1 j+!
                        end
                        j &idx pm-cell x !
                    end
                end
            end
        end
        nfiles @ &off pm-cell @ for i in l 11 i &idx pm-cell @ pm-entry list-push end
        off hfree idx hfree
        l
    end
end

# A text the compiler made, no file of its own (a frontend's tokens, a
# definition written again, added source).
[* | file:File] -> [* | bool]
word pm-made? dup File.dev@ swap File.ino@ over 0 == if drop drop 1 else drop drop 0 end end

# The paths of the files read, each once: the program's own first, then
# the stdlib's, in the order they were read.
[*] -> [* | list:CtList]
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

# The imports read: maps {path resolved file line own?}.
[*] -> [* | list:CtList]
word pm-imports
    list-make
    let l in
        nedges @ for i in
            edges i ImportEdge.[]
            let g:ImportEdge in
                g.file@ if
                    map-make
                    let m in
                        m "path" 1 g.path@ g.path_len@ ct-str map-sput
                        g.to@ if
                            m "resolved" 1 g.to@ file-abs-path map-sput
                        else
                            m "resolved" 7 0 map-sput
                        end
                        m "file" 1 g.file@ file-abs-path map-sput
                        m "line" 0 g.line@ map-sput
                        m "column" 0 g.col@ map-sput
                        m "own?" 0 g.file@ own-file? 0 != map-sput
                        l 8 m list-push
                    end
                end
            end
        end
        l
    end
end

# The types: the structs, cstructs and cunions read (see l2s_structs.sl),
# and enum.sl's, which it keeps in ct_store.sl's store.

# The value of the word named by the two texts, one that is a number.
[*, addr:ptr, n:int, suffix:ptr | suffix-n:int] -> [*, value:int | bool]
word pm-const
    ct-tb-n @
    let a n b bn s in
        a n tb-append b bn tb-append
        ct-tb s + ct-tb-n @ s - find-name
        ct-tb-n s !
        let e:Entry in
            e 0 == if 0 0 ret end
            e.kind@ 1 == if e.body@ e.body_n@ text-value ret end
            e lw-rec dup Def.ops@ swap Def.ops_end@
            let o:LogOp oe in
                oe o - 48 == and-if o.kind@ 1 == end if o.a@ 1 else 0 0 end
            end
        end
    end
end

# The map's key: the value of the word named by the texts, or nil.
[*, map:CtMap, key:ptr, key-n:int, addr:ptr, n:int, suffix:ptr | suffix-n:int] -> [*]
word pm-put-const
    pm-const
    let m k kn v ok in m k kn ok if 0 v else 7 0 end map-sput end
end

# A struct's field {name offset size count type array? open? signed? holds kind value?},
# count 1 when it is no array (array? 0), 0 when its length is open (size: one element's); holds what it, or an element, is:
# "value" (it is read and written, signed? or not), "struct" or "bytes"; kind the
# value's kind or the struct's name (nil: none), value what it is when none is given,
# as it is written (not there: nothing).
[* | field:FieldRec] -> [* | map:CtMap]
word pm-field
    map-make
    let f:FieldRec m in
        f.access@ match
            [2 | 4 | 6] => 0
            [1] => f.type@ let a in a u8@ 'u' == a 6 "size_t" s= f.type_len@ 6 == and or not end
            [_] => 1
        end
        let sg in m "signed?" 0 sg map-sput end
        m "array?" 0 f.count@ 0 >= map-sput
        m "open?" 0 f.open@ map-sput
        f.access@ dup 9 == if drop 0 end if "value" elif f.struct@ if "struct" else "bytes" end
        let ha hn in m "holds" 1 ha hn ct-str map-sput end
        f sf-kind
        let k in m "kind" k 0 > if 1 k kd-name ct-str else 7 0 end map-sput end
        m "name" 1 f.name@ f.name_len@ ct-str map-sput
        m "offset" 0 f.off@ map-sput
        m "size" 0 f.open@ if f.bytes@ else f sf-size end map-sput
        m "count" 0 f.count@ dup 0 < if drop 1 end map-sput
        m "type" 1 f.type@ f.type_len@ ct-str map-sput
        f.value_len@ if m "value" 1 f.value@ f.value_len@ ct-str map-sput end
        m
    end
end

# A struct's map.
[* | struct:int] -> [* | map:CtMap]
word pm-struct-map
    sr-ent map-make list-make
    let s:StructRec m l in
        m "name" 1 s.name@ s.name_len@ ct-str map-sput
        s.form@ sr-form-name let fa fn in m "form" 1 fa fn ct-str map-sput end
        m "size" 0 s.bytes@ map-sput
        m "align" 0 s.align@ map-sput
        m "file" s.file@ if 1 s.file@ file-abs-path else 7 0 end map-sput
        m "line" 0 s.line@ map-sput
        m "own?" 0 s.file@ own-file? 0 != map-sput
        s.count@ for i in l 8 s.first@ i + sf-ent pm-field list-push end
        m "fields" 2 l map-sput
        m
    end
end

# ct_store.sl's store (an empty map: not used).
[*] -> [* | map:ptr]
word pm-store
    # (its entry in the chain of its name: after the parse a macro never
    # expanded is unregistered)
    "_ct-store-anchor" bucket @
    let e:Entry in
        while e do
            e.name@ e.name_len@ "_ct-store-anchor" s= if e.asmtext@ if e.asmtext@ ret end end
            e.next@ e!
        end
    end
    map-make
end

# The map's value at the key (0: none).
[*, map:CtMap, key:ptr | key-n:int] -> [* | payload:any]
word pm-get map-lookup if nip else 2drop 0 end end

# enum.sl's record of a type as a type's map.
[* | record:CtMap] -> [* | map:CtMap]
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
            m "file" 7 0 map-sput m "line" 7 0 map-sput m "own?" 0 0 map-sput
            ms if
                ms @ for i in
                    ms i list-at Value.payload@ map-make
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
                                    f if m "file" 1 f file-abs-path map-sput m "line" 0 ln map-sput m "own?" 0 f own-file? 0 != map-sput end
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

# The record is of one of enum.sl's variants.
[* | struct:int] -> [* | bool]
word pm-variant?
    sr-ent
    let s:StructRec in
        s.form@ 3 != if 0 ret end
        ct-tb-n @
        let b in
            "enum.type:" tb-append s.name@ s.name_len@ tb-append
            b tb-take str-text
        end
        let ka kn in pm-store ka kn pm-get 0 != end
    end
end

# The program's types: maps {name form size align file line own? fields}, the
# structs, then enum.sl's.
[*] -> [* | list:CtList]
word pm-types
    list-make
    let l in
        # (a variant's record is listed with enum.sl's)
        sr-n @ for i in i pm-variant? not if l 8 i pm-struct-map list-push end end
        pm-store
        let st in
            st "enum.types" pm-get
            let ts in
                ts if
                    ts @ for i in
                        ct-tb-n @
                        let s in
                            "enum.type:" tb-append ts i list-at Value.payload@ str-text tb-append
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

# ct-program-type [* | name:any] -> [* | type:any]: the type of that name as
# ct-program-types has it, made alone (nil: there is none).
[*] -> [*]
word b-program-type
    "ct-program-type" cpop-string-for str-text let a n in
        a n sr-find let id in id 0 < not and-if id pm-variant? not end if 8 id pm-struct-map cpush ret end end
        ct-tb-n @ let s in "enum.type:" tb-append a n tb-append s tb-take str-text end let ka kn in
            pm-store ka kn pm-get dup if 8 swap pm-enum-map cpush else drop 7 0 cpush end
        end
    end
end

[* | op:int] -> [*, addr:ptr | n:int]
word pm-word-name
    match
        [0] => "ct-program-defs" [1] => "ct-program-types" [2] => "ct-program-imports" [3] => "ct-program-files"
        [4] => "ct-def-callees" [5] => "ct-def-callers" [6] => "ct-def-reached?" [_] => "ct-def-own?"
    end
end

# The words reading the program: ct-program-defs (0), ct-program-types (1),
# ct-program-imports (2), ct-program-files (3), ct-def-callees (4),
# ct-def-callers (5), ct-def-reached? (6), ct-def-own? (7).
[* | op:int] -> [*]
word b-program-model
    let op in
        # (the types read so far)
        pg-phase @ 0 == op 1 != and if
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

# {name file line column}: what made a definition (pm-note-made's record).
[* | record:MadeBy] -> [* | map:CtMap]
word pm-made-by
    map-make
    let r:MadeBy m in
        m "name" 1 r.name@ r.name_len@ fx-source-name ct-str map-sput
        m "file" 1 r.file@ file-abs-path map-sput
        m "line" 0 r.line@ map-sput
        m "column" 0 r.col@ map-sput
        m
    end
end

# The cells it takes and leaves (-1: not known), of a word without an
# effect.
[* | entry:Entry] -> [*, cells:any | left:any]
word pm-found
    let e:Entry in
        e.kind@ 1 == if 0 1 ret end
        e extern? if e.name@ e.name_len@ fx-effect-of drop let k net needs in k if needs dup net + else -1 -1 end end ret end
        e fx-found
    end
end

# A count of cells, or nil (-1).
[* | n:int] -> [*, kind:int | payload:any]
word pm-cells dup 0 < if drop 7 0 else 0 swap end end

# {file line column}: where a word ct-parser-inject-as put in the input is
# written (0: it is no such word).
[* | entry:Entry] -> [* | map:CtMap|0]
word pm-written
    let e in
        e def-name-at dup xi-outer if addr-place else drop 0 0 end
        let f a in
            f 0 == if 0 ret end
            map-make let m in
                m "file" 1 f file-abs-path map-sput
                m "line" 0 f a file-line-of map-sput
                m "column" 0 a col-of map-sput
                m
            end
        end
    end
end

# A definition's map in the model: {name kind file line own? in out effect
# doc written made_by}, in and out the cells it takes and leaves (declared, its
# effect's or those the stack check found; null: not known, out also of a
# word that does not return), effect the one above it, doc what
# ct-def-set-doc gave it.  (leaves is added after: ko-leaves.)
[* | entry:Entry] -> [* | map:CtMap]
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
        # (as it is written above the word)
        e lw-rec Def.effect@ dup if
            m swap let ef:Effect in "effect" 1 ef.text@ ef.text_len@ ef-one-line ct-str map-sput end
        else
            drop e Entry.name@ e Entry.name_len@ ks-find
            let g:GivenEffect in
                g if m "effect" 1 g.written@ g.written_len@ ct-str map-sput
                elif fx-ok @ if m "effect" 1 fx-txa @ fx-txn @ ct-str map-sput end
            end
        end
        e dc-find let da dn in dn if m "doc" 1 da dn ct-str map-sput end end
        e pm-written let w in w if m "written" 8 w map-sput end end
        e pm-made
        let mk in mk if m "made_by" 8 mk pm-made-by map-sput end end
        m
    end
end

# "KEY": [values], a value a line, into ct-tb.
[*, key:ptr, key-n:int | list:CtList] -> [*]
word pm-write-list
    let ka kn l:CtList in
        ka kn tb-json ":[" tb-append
        l.count@ for i in
            i if "," tb-append end
            "\n" tb-append
            l i list-at val@ repr-value
        end
        "]" tb-append
    end
end

# The text written as the file (its directories made).
[*, path:ptr, addr:ptr | n:int] -> [*]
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

# --emit-model's file: {"defs":[...],"types":[...],"imports":[...]}.
[*] -> [*]
word pm-emit
    pm-path @ 0 == if ret end
    pg-phase @ pg-phase 2 !
    ct-tb-n @ pm-defs list-make
    let ph s ds l in
        ds @ for i in l 8 ds i list-at Value.payload@ pm-def-map list-push end
        ds l ko-leaves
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
global plg-lint     # 1: a lint is
global plg-on       # 1: the plugins are being loaded
global plg-own      # 1: it is looked for in the compiler's own stdlib only

# The directory, in an import's, of what is looked for.
[*] -> [*, addr:ptr | n:int]
word plg-dir plg-meta @ if "meta/" elif plg-lint @ if "plugins/lint/" else "plugins/" end end

# An option -p's value; ":NAME" for a plugin of the compiler's own, which an
# option stands for.
[*, addr:ptr | n:int] -> [*]
word plg-add
    plg-list @ 0 == if plg-list list-make ! end
    let a n in plg-list @ 1 a n ct-str list-push end
end

# The input's file record.
[*] -> [* | rec:ptr]
word input-file plg-files @ files entry end

# ct-plugin-arg [*] -> [* | arg:any]: the argument given to the plugin whose
# plugin-init runs, nil when none.
[*] -> [*]
word b-plugin-arg plg-arg @ if 1 plg-arg @ else 7 0 end cpush end

# NAME is a path: it has a / or ends in .sl.
[*, addr:ptr | n:int] -> [* | bool]
word plg-is-path?
    let a n in
        a n '/' index_of_byte 0 >= if 1 ret end
        n 3 > and-if a n + 3 - 3 ".sl" s= end
    end
end

# The name of a plugin's words: the file's, without .sl.
[*, addr:ptr | n:int] -> [*, addr:ptr | n:int]
word plg-stem
    let a n in
        a n dir-length
        let d in
            a d + n d -
            let b m in b m 3 > and-if b m + 3 - 3 ".sl" s= end if m 3 - else m end end
        end
    end
end

# The directories plugins are looked for in, as an import's: each a word
# [*, addr:ptr | n:int] -> [* | stop?:any] runs on, until one gives 1.
[* | quotation:ptr] -> [*]
word plg-dirs
    let w in
        plg-own @ not if
            "" w call if ret end
            "stdlib/" w call if ret end
            nincs @ 2 - 0 max for
                nincs @ r@ - incs entry dup Text.at@ swap Text.len@ w call if ret end
            end
        end
        nincs @ 2 min for
            nincs @ 2 min r@ - incs entry dup Text.at@ swap Text.len@ w call if ret end
        end
    end
end

global plg-found    # plg-find's: the path found (a string, 0: none)
global plg-real     # and the file it is
global plg-best     # plg-near's: the nearest name yet, and its distance
global plg-bestd

# The file (the token) looked for in the directory.
[*, dir:ptr | dir-len:int] -> [* | found?:int]
word plg-try
    let a n in
        # (a directory without its /)
        n 0 > and-if a n + 1 - u8@ '/' != end if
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

# "\n  - PATH", for the error.
[*, dir:ptr | dir-len:int] -> [* | int]
word plg-tried tried+ 0 end

# The plugins in the directory compared with the name (plg-tok).
[*, dir:any | dir-len:any] -> [* | int]
word plg-see
    ct-tb-n @
    let s in
        dup 0 == if drop drop "./" end tb-append
        '/' tb-byte plg-dir 1 - tb-append
        s tb-cstr
    end
    let p in
        p 0x10000 0 syscall.open dup 0 < if drop 0 ret end syscall.close drop
        p dir-names
        let l in
            l @ for
                l @ r@ - l swap list-at Value.payload@ str-text
                let a n in
                    n 3 > and-if a n + 3 - 3 ".sl" s= end if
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

[* | name:StrRec] -> [*]
word plg-unfound
    ct-tb-n @
    let nm s in
        plg-meta @ if "[error] --metaprogram: '" elif plg-lint @ if "[plugin-not-found] -W: lint '" else "[plugin-not-found] plugin '" end tb-append
        nm str-text tb-append "' not found" tb-append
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
end noreturn

# The plugin's file (plg-meta: the metaprogram's), an error when there is
# none.
[* | name:StrRec] -> [* | path:any]
word plg-find
    let nm in
        plg-found 0 !
        nm str-text plg-is-path? if
            nm str-text tok-len swap ! tok swap !
            "" plg-try drop
        else
            ct-tb-n @
            let s in
                plg-dir tb-append nm str-text tb-append ".sl" tb-append
                s tb-take str-text tok-len swap ! tok swap !
            end
            &plg-try plg-dirs
        end
        plg-found @ dup 0 == if drop nm plg-unfound end
    end
end

# The text put into ct-tb from there on read as <plugins>.
[* | from:int] -> [*]
word plg-text
    tb-take
    at-end 0 !
    str-text "<plugins>" compile-text
end

# The plugin's file read as that name, and its plugin-init run.
[*, path:StrRec, addr:ptr | n:int] -> [*]
word plg-read
    let path na nn in
        # (read once, its plugin-init run for each -p)
        plg-paths @ @ 3 / for
            plg-paths @ @ 3 / r@ - 3 *
            let i in
                plg-paths @ i list-at Value.payload@ str-text na nn s= if
                    plg-paths @ i 2 + list-at Value.payload@ str-text plg-real @ str-text s= not if
                        ct-tb-n @
                        let s in
                            "[plugin-invalid] two plugins are named '" tb-append na nn tb-append "': " tb-append
                            plg-paths @ i 1 + list-at Value.payload@ str-text tb-append " and " tb-append path str-text tb-append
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

# The plugin NAME[=ARG] loaded.
[*, addr:ptr | n:int] -> [*]
word plg-one
    let a n in
        n 1 > and-if a u8@ ':' == end if 1 a+! -1 n+! plg-own 1 ! end
        a n '=' index_of_byte
        let k in
            plg-arg k 0 < if 0 else a k + 1 + n k - 1 - ct-str end !
            k 0 < if n else k end
        end
        let m in
            m 0 == if "[plugin-invalid] -p: a plugin's name is expected (-p NAME[=ARG])" fail end
            a m ct-str plg-find plg-own 0 ! a m plg-stem plg-read
        end
        plg-arg 0 !
    end
end

# ---- What a plugin puts in the program's code -------------------------------
#
# --profile and --coverage are plugins (stdlib/plugins/profile.sl and
# coverage.sl) made of what is here, so others can be written the same way: a
# word run at the program's start, the table of the code's frames, and points:
# code of the plugin's at each source line, placed by the compiler as it
# writes the optimized code.  (Not by the plugin in the words' source:
# what it adds there is read and optimized as code, and reading the bodies
# of tools/lev/main.sl back alone took the compile from 1.1 s to 4.6.)
#
# --leak-check is no plugin: it puts nothing in the program, which it runs
# under ptrace and whose system calls it reads.

global start-list   # the words ct-program-at-start was given (names; 0: none)

# fn run with each of them.
[* | fn:ptr(entry:any -> )] -> [*]
word each-start
    let fn in
        start-list @ not if ret end
        start-list @ @ for i in start-list @ i list-at 8 + @ str-text find-name fn call end
    end
end

# An error unless a program is built whose code is not made yet.
[*, name-addr:ptr | name-n:int] -> [*]
word code-hook-check
    ct-tb-n @
    let a n s in
        opt-lib @ pg-phase @ 2 > or not if ret end
        "[ct-argument-invalid] " tb-append a n tb-append
        opt-lib @ if ": only a program (--artifact exe) has a start" else ": the program's code is made (it can be called up to program.checked)" end tb-append
        s tb-take str-text fail-tok
    end
end

# ct-program-at-start [* | name:any] -> [*]: the word is called at the program's
# start, before main, in the order given.
[*] -> [*]
word b-program-at-start
    "ct-program-at-start" code-hook-check
    "ct-program-at-start" cpop-string-for own-ct-name
    let w in
        w str-text find-name ct-tb-n @
        let e s in
            "[ct-argument-invalid] ct-program-at-start: '" tb-append w str-text tb-append
            e 0 == if "' is not defined" tb-append s tb-take str-text fail-tok end
            # (a macro, an inline or a compile-only word has no code to call)
            e rc-word-kind? not e 112 + @ 7 band or if
                "' is not a word of the program with code of its own" tb-append s tb-take str-text fail-tok
            end
            e callee-effect if or else 2drop 0 end if
                "' does not have the effect [*] -> [*]" tb-append s tb-take str-text fail-tok
            end
            ct-tb-n s !
        end
        start-list @ 0 == if start-list list-make ! end
        start-list @ 1 w list-push
    end
end

# ct-program-frame-table [*] -> [*]: the program has the tables __l2_frames
# (frame-table) and __l2_prof_lines (of no lines unless a plugin asked, at
# -O3), and __l2_text_end after its code.
[*] -> [*]
word b-program-frame-table "ct-program-frame-table" code-hook-check opt-prof 1 ! end

# ct-program-call-lines [*] -> [*]: ct-program-frame-table, and a return
# address tells the word and the line of its call: the program has its
# code's lines (.debug_line), no word is copied into its callers, and no
# last call is a jump.
[*] -> [*]
word b-program-call-lines
    "ct-program-call-lines" code-hook-check
    plg-on @ not if
        "[ct-argument-invalid] ct-program-call-lines: the program is being read: it is for a plugin's plugin-init" fail-tok
    end
    opt-prof 3 !
    # (--debug has the lines)
    opt-debug @ not if opt-annot dup @ 4 bor ! end
end

global pt-code      # the points' code (ct-program-point-code): lines of four spaces
                    # and an instruction, % the point's number (a string; 0: none)
global pt-numbered  # 1: the points have their numbers (cov-number)
global pt-size      # the bytes of room each has at __l2_points
global pt-blocks    # 1: a point at each block's start too (ct-program-point-blocks)
global pt-block     # a block starts here: the next place gets a point of its own

# ct-program-point-code [*, code:any | size:any] -> [*]: the code is written at each
# line of the program's words, with size bytes for each point.
[*] -> [*]
word b-program-point-code
    "ct-program-point-code" code-hook-check
    cpop "ct-program-point-code" cpop-string-for ct-tb-n @
    let k size code s in
        k 0 != or-if size 0 < size 4096 > or end if
            "[ct-argument-invalid] ct-program-point-code: the room of a point is 0 to 4096 bytes" fail-tok
        end
        plg-on @ not if
            "[ct-argument-invalid] ct-program-point-code: the program is being read: it is for a plugin's plugin-init" fail-tok
        end
        pt-code @ if
            "[ct-argument-invalid] ct-program-point-code: the points have code already (another plugin's, or --coverage's)" fail-tok
        end
        code str-text
        let a n in
            while n 0 > do
                a n '\n' index_of_byte dup 0 < if drop n end
                let m in
                    0 while dup m < and-if dup a + u8@ 32 == end do 1 + end
                    let sp in sp m < if "    " tb-append a sp + m sp - tb-append '\n' tb-byte end end
                    m 1 + a+! n m - 1 - n!
                end
            end
        end
        ct-tb-n @ s == if "[ct-argument-invalid] ct-program-point-code: no code" fail-tok end
        pt-code s tb-take ! pt-size size ! opt-cov 1 !
    end
end

# ct-program-point-blocks [*] -> [*]: the points are also at the start of
# each block: after a branch, and where one goes to.
[*] -> [*]
word b-program-point-blocks "ct-program-point-blocks" code-hook-check 1 pt-blocks! end

# ct-program-points [*] -> [* | text:any]: the points of the words the program
# reaches, by number: "PATH\tLINE\tWORD\n" each.
[*] -> [*]
word b-program-points
    opt-cov @ and-if pg-phase @ 2 > end not if
        "[ct-argument-invalid] ct-program-points: the points are known in a program.emitted or program.built handler, with ct-program-point-code" fail-tok
    end
    cov-number
    ct-tb-n @
    let s in
        cv-n @ for
            cv-tab @ cv-ord @ cv-n @ r@ - 8 * + @ 32 * +
            let t in
                t 24 + @ 0 >= if
                    t @ str-text tb-append '\t' tb-byte t 8 + @ tb-dec '\t' tb-byte
                    t 16 + @ dup @ swap 8 + @ tb-append '\n' tb-byte
                end
            end
        end
        1 s tb-take cpush
    end
end

# ct-file-write [*, path:any | text:any] -> [* | errno:any]: the file made of the text;
# 0, or the negative errno.
[*] -> [*]
word b-file-write
    # (the build cache: a compile that writes files is made again)
    bc-fx 1 !
    "ct-file-write" cpop-string-for "ct-file-write" cpop-string-for
    let text path in
        path 8 + 0x241 438 syscall.open
        let fd in
            fd 0 < if fd cpush-int ret end
            text str-text 0
            let a n r in
                while n 0 > do
                    fd a n syscall.write r!
                    r 0 <= if r 0 == if -5 r! end break end
                    r a+! n r - n!
                end
                fd syscall.close drop
                r 0 min cpush-int
            end
        end
    end
end

# The plugins of the command line, in their order, then the lints asked for.
[*] -> [*]
word plg-load
    plg-paths list-make ! plg-on 1 !
    plg-list @ if
        plg-list @ @ for
            plg-list @ plg-list @ @ r@ - list-at Value.payload@ str-text plg-one
            dg-errs @ 0 > if dg-finish end
        end
    end
    lint-load
    plg-files nfiles @ ! plg-on 0 !
    last-def 0 ! last-entry 0 !
end

# ---- --metaprogram FILE ----------------------------------------------------
# FILE is a program, compiled into the cache as --build's script is, and run
# with the command line's other arguments in place of the compiler, whose
# status is its own: it decides what is compiled (stdlib/build.sl's
# compilations, run with $L2S).

global opt-meta     # the source is a metaprogram

# The --metaprogram before `--`: its index in argv, and its value (C
# strings; 0 0: none, or no value after it).
[*] -> [*, value:any | i:int]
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
                a n value-option-c? if 1 i+! end
            end
            1 i+!
        end
        0 0
    end
end

# With --metaprogram, its file as the input, the arguments after it left
# for it and none read as l2s's own (i: argc); else 0 1.
[*] -> [*, input:any | i:int]
word meta-begin
    meta-given
    let v i in
        i 0 == if 0 1 ret end
        argv i 8 * + @ strlen 13 > if 1 else 2 end
        let k in
            while i k + argc < do
                argv i 8 * + argv i k + 8 * + @ !
                1 i+!
            end
            argc k - keep-args
        end
        opt-meta 1 ! opt-build 1 ! opt-run 1 ! run-from 1 !
        v argc
    end
end

# The metaprogram's file: a path, or meta/NAME.sl where imports are.
[* | name:ptr] -> [* | path:ptr]
word meta-path
    plg-meta 1 !
    dup strlen ct-str plg-find
    plg-meta 0 !
    str-text c-copy
end

# Held until the program compiled into the directory runs: others that
# want it at the same time wait, and find it up to date.
[* | dir:ptr] -> [*]
word build-lock
    ct-tb-n @
    let s in
        dup strlen tb-append "/lock" tb-append
        s tb-take str-text c-copy dup oa-mkdirs
        # (O_CREAT | O_RDWR | O_CLOEXEC; LOCK_EX)
        0x80042 420 syscall.open
        dup 0 >= if 2 syscall.flock drop else drop end
    end
end

# ---- A definition's body as a tree -------------------------------------------
#
# ct-def-tree gives a word's body as nodes, maps that hold its tokens: each
# token of the body is in one node, so the tree written back (bn-write) is
# the body.  A node has op (what it is), token, line and column, and where
# they apply:
#   name, def   a call's, an address's, a macro's: the word and its handle
#   value       an integer's or a constant's
#   names       the tokens a block has before its body: `a b in`, a
#               match clause's `[1] =>`
#   children    the nodes in it (a while's: its condition)
#   parts       more bodies of it, nodes: an if's elif, if and else, a
#               while's do, a match's clauses
#   end         the token that closes it

global bn-l         # the body's tokens (a list), and the next one's index
global bn-i
global bn-sc        # the names of the let blocks around the node

# The tokens of the definition's body, read where the parser read them (0:
# its text is not known); of a body given in this round, that one's.
[* | entry:Entry] -> [* | list:any]
word bn-tokens
    dup lw-rec Def.logged@ 0 == if
        dup def-has-code? over Entry.flags@ 0x200010 band 0 == and if md-body-of else drop 0 end
        dup if syntax-tokens end ret
    end
    list-make
    let l:CtList in
        l &bn-kept bn-each-token not if 0 ret end
        # (from after `word NAME` to before `end`)
        0
        while dup l.count@ < and-if l over bn-text "word" s= not end do 1 + end
        2 + l.count@ 1 - 0 max l bn-slice
    end
end

# The token read, added to the list.
[* | list:CtList] -> [*]
word bn-kept 3 tok-value list-push end

# The word each `[* | to:any] -> [*]` called at every token of the definition's
# text, from its modifiers or `word` to its `end` (0: its text is not known).
[*, entry:Entry, to:any | each:ptr] -> [* | bool]
word bn-each-token
    let e to each in
        # (a replaced body's: that text, not its declaration's, def-places)
        e Entry.ct@ dup if CtBody.until@ end
        dup if e Entry.name@ def-keyword else 0 end swap
        let s n in
            s 0 == if 0 ret end
            cur @ src-end @ lineno @ mfloor @ tok @ tok-len @ tok-line @ file @ tok-count @
            let oc oe ol om ot otn otl of otc in
                cur s ! src-end n ! mfloor mdepth @ !
                s addr-file dup if
                    file over ! lineno swap s file-line-of !
                else
                    drop e Entry.ct@ let r:CtBody in lineno r.line@ ! file r.file@ ! end
                end
                raw-bq 1 !
                begin
                    token
                    tok-len @ 0 == if break end
                    to each call
                again
                raw-bq 0 !
                cur oc ! src-end oe ! lineno ol ! mfloor om !
                tok ot ! tok-len otn ! tok-line otl ! file of ! tok-count otc !
                1
            end
        end
    end
end

# A token's text, of a list of them.
[*, list:CtList | i:int] -> [*, addr:ptr | n:int]
word bn-text list-at Value.payload@ @ str-text end

[*, from:int, to:int | list:CtList] -> [* | list:CtList]
word bn-slice
    list-make
    let a b l r in
        while a b < do
            r l a list-at val@ list-push
            1 a+!
        end
        r
    end
end

# The text of the token k after the next (0 0: none).
[* | k:int] -> [*, addr:ptr | n:int]
word bn-peek bn-i @ + dup bn-l @ @ < if bn-l @ swap bn-text else drop 0 0 end end

[*, k:int, addr:ptr | n:int] -> [* | bool]
word bn-is?
    let k a n in k bn-peek a n s= end
end

# The next token, taken.
[*] -> [* | token:any]
word bn-next bn-l @ bn-i @ list-at Value.payload@ bn-i bn-i @ 1 + ! end

# The next tokens are a match clause's `[pattern] =>`.
[*] -> [* | bool]
word bn-clause?
    0 "[" bn-is? not if 0 ret end
    1
    let k in
        while k "]" bn-is? not bn-i @ k + bn-l @ @ < and do 1 k+! end
        k 1 + "=>" bn-is?
    end
end

# The next token ends a body.
[*] -> [* | bool]
word bn-closer?
    0 bn-peek role-of is? [ROLE_CLOSES | ROLE_CHAIN | ROLE_GOES_ON]
end

[*, token:ptr, op-addr:ptr | op-n:int] -> [* | node:CtMap]
word bn-new
    map-make
    let t a n m in
        m "op" 1 a n ct-str map-sput
        m "token" 3 t map-sput
        m "line" 0 t 8 + @ map-sput
        m "column" 0 t 24 + @ map-sput
        m
    end
end

# The nodes to the token that ends the body (left to be read): in a match
# (1) also to the next clause, in an elif's condition (2) to its if.
[* | where:int] -> [* | list:CtList]
word bn-seq
    list-make
    let c l in
        while bn-i @ bn-l @ @ < and-if
            bn-closer?
            c 1 == if bn-clause? or end
            c 2 == if 0 bn-peek role-of ROLE_CHAINIF == or end
            not
        end do
            l 8 bn-node list-push
        end
        l
    end
end

# A part of the block, the next token its first.
[*, node:CtMap, op-addr:ptr | op-n:int] -> [* | part:CtMap]
word bn-part
    bn-next -rot bn-new
    let m p in
        m "parts" map-lookup if
            nip
        else
            2drop list-make
            let l in m "parts" 2 l map-sput l end
        end
        8 p list-push
        p
    end
end

# The block's end, when it is there.
[* | node:CtMap] -> [*]
word bn-close
    let m in
        0 bn-peek role-of ROLE_CLOSES == if m "end" 3 bn-next map-sput end
    end
end

# The names of a let or for block: the tokens to `in`; they are in
# scope from there on.
[* | node:CtMap] -> [*]
word bn-names
    list-make
    let m l in
        while bn-i @ bn-l @ @ < and-if 0 "in" bn-is? not end do
            0 bn-peek
            let a n in
                # (not the braces and the type of `{ x: across }:Point`, nor a field's name there)
                a u8@ is? ['{' | '}' | ':'] a n + 1 - u8@ ':' == or not if
                    # (NAME:KIND)
                    n for a n r@ - + u8@ ':' == n r@ != and if n r@ - n! break end end
                    bn-sc @ 1 a n ct-str list-push
                end
            end
            l 3 bn-next list-push
        end
        bn-i @ bn-l @ @ < if l 3 bn-next list-push end
        m "names" 2 l map-sput
    end
end

[*, addr:ptr | n:int] -> [* | bool]
word bn-local?
    let a n in
        bn-sc @ @ for bn-sc @ bn-sc @ @ r@ - list-text a n s= if 1 ret end end
        0
    end
end

[* | node:CtMap] -> [*]
word bn-children "children" 2 0 bn-seq map-sput end

[* | node:CtMap] -> [*]
word bn-if
    let m in
        m bn-children
        while 0 "elif" bn-is? do
            m "elif" bn-part "children" 2 2 bn-seq map-sput
            0 "if" bn-is? if m "if" bn-part bn-children end
        end
        0 "else" bn-is? if m "else" bn-part bn-children end
        m bn-close
    end
end

[* | node:CtMap] -> [*]
word bn-match
    let m in
        m "children" 2 1 bn-seq map-sput
        while bn-clause? do
            m "clause" bn-part list-make
            let p l in
                while 0 "=>" bn-is? not do l 3 bn-next list-push end
                l 3 bn-next list-push
                p "names" 2 l map-sput
                p "children" 2 1 bn-seq map-sput
            end
        end
        m bn-close
    end
end

# let and `for i in`: names, then the body that sees them.
[* | node:CtMap] -> [*]
word bn-scoped
    bn-sc @ @
    let m k in
        m bn-names m bn-children m bn-close
        bn-sc @ k !
    end
end

# A list literal's or a quotation's tokens to the one that closes it.
[*, node:CtMap, addr:ptr | n:int] -> [*]
word bn-flat
    list-make
    let m a n l in
        while bn-i @ bn-l @ @ < and-if 0 a n bn-is? not end do
            a u8@ '`' == if l 8 bn-next "token" bn-new list-push else l 8 bn-node list-push end
        end
        m "children" 2 l map-sput
        bn-i @ bn-l @ @ < if m "end" 3 bn-next map-sput end
    end
end

# The next token's node, with what it opens.
[*] -> [* | node:CtMap]
word bn-node
    bn-next dup @ str-text
    let t a n in
        a n match
            ["if"] => t "if" bn-new dup bn-if ret
            ["while"] =>
                t "while" bn-new
                let m in
                    m bn-children
                    0 "do" bn-is? if m "do" bn-part bn-children end
                    m bn-close m ret
                end
            ["for"] => t "for" bn-new dup 1 "in" bn-is? if bn-scoped else dup bn-children bn-close end ret
            ["begin"] => t "begin" bn-new dup bn-children dup bn-close ret
            ["let"] => t "let" bn-new dup bn-scoped ret
            ["["] => t "list" bn-new dup "]" bn-flat ret
            ["{"] => t "list" bn-new dup "}" bn-flat ret
            ["`"] => t "quote" bn-new dup "`" bn-flat ret
            ["ret"] => t "ret" bn-new ret
            ["break"] => t "break" bn-new ret
            ["continue"] => t "continue" bn-new ret
            [_] =>
        end
        tok a ! tok-len n !
        clause-word? if t "match" bn-new dup bn-match ret end
        t a n bn-leaf
    end
end

# A token's node that is of no block of the language: a literal, a local,
# or a word, which may be a macro that opens a block.
[*, token:ptr, addr:ptr | n:int] -> [* | node:CtMap]
word bn-leaf
    let t a n in
        a u8@ '"' == if t "str" bn-new ret end
        a u8@ '\'' == n 2 > and if t "char" bn-new ret end
        tok a ! tok-len n !
        a n num-line? if
            parse-number if
                t "int" bn-new
                let v m in m "value" 0 v map-sput m ret end
            end
            drop
            tok a ! tok-len n !
            parse-float nip if t "float" bn-new ret end
        end
        a n bn-local? if t "local" bn-new dup "name" 1 a n ct-str map-sput ret end
        n 1 > and-if a n + 1 - u8@ '!' == a n 1 - bn-local? and end if
            t "local" bn-new dup "name" 1 a n 1 - ct-str map-sput dup "set" 0 1 map-sput ret
        end
        local-add? and-if a n 2 - bn-local? end if
            t "local" bn-new dup "name" 1 a n 2 - ct-str map-sput dup "set" 0 1 map-sput
            dup a n + 2 - u8@ '-' == if "subtract" else "add" end 0 1 map-sput ret
        end
        a u8@ '&' == n 1 > and if
            a 1 + n 1 - bn-local? if
                t "local" bn-new dup "name" 1 a 1 + n 1 - ct-str map-sput dup "address" 0 1 map-sput ret
            end
            t "addr" bn-new dup a 1 + n 1 - bn-word drop ret
        end
        t "call" bn-new dup a n bn-word
        let m e in
            tok a ! tok-len n !
            block-opener?
            e and-if e macro-entry? e Entry.flags@ 1 band or end
            let opens mac in
                mac opens or if
                    m "op" 1 opens if "block" else "macro" end ct-str map-sput
                end
                opens if
                    m bn-children
                    # (what goes on with a block of the program's own)
                    while 0 bn-peek role-of is? [ROLE_CHAIN | ROLE_GOES_ON] do
                        0 bn-peek role-of let role in
                            m 0 bn-peek bn-part role ROLE_CHAIN == if "children" 2 2 bn-seq map-sput else bn-children end
                            role ROLE_CHAIN == and-if 0 bn-peek role-of ROLE_CHAINIF == end if m 0 bn-peek bn-part bn-children end
                        end
                    end
                    m bn-close
                end
            end
            e and-if e 32 + @ 1 == end if m "op" 1 "const" ct-str map-sput end
            m
        end
    end
end

# The node's name and def: the word named (0: a built-in, or none).
[*, node:CtMap, addr:ptr | n:int] -> [* | entry:Entry]
word bn-word
    let m a n in
        m "name" 1 a n ct-str map-sput
        a n find-name
        let e in
            e if m "def" 11 e map-sput end
            e
        end
    end
end

# The body's nodes (0: its text is not known).
[* | entry:Entry] -> [* | list:any]
word bn-read
    let e in
        e bn-tokens dup 0 == if ret end
        bn-l swap !
        bn-i 0 ! bn-sc list-make ! list-make
        let l in
            begin
                0 bn-seq let s in s @ for l s s @ r@ - list-at val@ list-push end end
                bn-i @ bn-l @ @ == if break end
                # (the end of a block opened by a word not known to)
                l 8 bn-next "token" bn-new list-push
            again
            l
        end
    end
end

# The tokens of a tree, or of any value in it, added to the list: a node's,
# a token, a list's; a string's or a Syntax's are read from its text; an
# integer is its digits.
[*, list:CtList, kind:int | payload:any] -> [*]
word bn-write
    let l k v in
        k match
            [0] => l 3 v bn-number list-push
            [1] => v syntax-tokens let s in s @ for l s s @ r@ - list-at val@ list-push end end
            [4] => v syntax-tokens let s in s @ for l s s @ r@ - list-at val@ list-push end end
            [2] => v @ for l v v @ r@ - list-at val@ bn-write end
            [3] => l 3 v list-push
            [7] => 0 drop
            [8] =>
                l v "token" map-lookup drop bn-write
                l v "names" map-lookup drop bn-write
                l v "children" map-lookup drop bn-write
                l v "parts" map-lookup drop bn-write
                l v "end" map-lookup drop bn-write
            [_] => k v "[ct-argument-type] ct-def-replace: a tree holds nodes, tokens, strings, Syntax values and integers" 0 type-fail
        end
    end
end

[* | n:CtMap] -> [* | token:ptr]
word bn-number
    64 ct-alloc
    let v t in
        t ct-tb-n @ let s in v tb-dec s tb-take end !
        t
    end
end

# {op data line column file} of an op logged (more of them, at its place,
# for one that holds a quotation's), added to the list.
[*, list:CtList | op:LogOp] -> [*]
word bn-op
    over CtList.count@ over LogOp.file@ dup if file-abs-path end
    let l:CtList o:LogOp k f in
        l o body-log-op
        while k l.count@ < do
            l k list-at Value.payload@
            let m in
                m "line" 0 o.line@ map-sput
                m "column" 0 o.col@ map-sput
                f if m "file" 1 f map-sput end
                # (a number of a compile-time body is logged as text)
                o.kind@ 1 == if m "data" 0 o.a@ map-sput end
            end
            1 k+!
        end
    end
end

# The ops logged there, as ct-def-body gives them with their places.
[*, from:LogOp | to:LogOp] -> [* | list:CtList]
word bn-ops
    list-make
    let p q l in
        while p q < do l p bn-op LogOp.size p+! end
        l
    end
end

# The operation a const compiles to: its literal's, at its name.
[* | entry:Entry] -> [* | list:CtList]
word bn-const-ops
    let e:Entry in
        map-make list-make
        let m l in
            e.body@ e.body_n@ text-value
            let v int in
                m "op" 1 int if "int" else "literal" end ct-str map-sput
                m "data" int if 0 v else 1 e.body@ e.body_n@ ct-str end map-sput
            end
            m "line" 0 e lw-rec Def.line@ map-sput
            m "column" 0 e lw-rec lw-col map-sput
            e lw-rec Def.file@ let f in f if m "file" 1 f file-abs-path map-sput end end
            l 8 m list-push
            l
        end
    end
end

# ct-def-replace: a new body for the word, read once the handlers of the
# event have run.
[*, entry:Entry, kind:int | payload:any] -> [*]
word bn-replace
    let e k v in
        k 1 == k 4 == or if
            v
        else
            list-make dup k v bn-write tokens-syntax
        end
        e swap md-set-body
        pg-phase @ 2 == if
            pg-reps @ 0 == if pg-reps list-make ! end
            pg-reps @ 11 e list-push
            pg-reps @ 1 ev-sb @ Subscription.handler@ list-push
        end
    end
end

# ct-def-ops (0), ct-def-tree (1), ct-def-replace (2).
[* | op:int] -> [*]
word b-def-tree
    match
        [0] =>
            "ct-def-ops" md-reader
            let e:Entry in
                # (a const's: its literal)
                e.kind@ 1 == if 2 e bn-const-ops cpush ret end
                e lw-rec let r:Def in r.logged@ if 2 r.ops@ r.ops_end@ bn-ops else 7 0 end cpush end
            end
        [1] => "ct-def-tree" md-reader bn-read dup if 2 swap else drop 7 0 end cpush
        [_] =>
            cpop "ct-def-replace" md-reader
            let k v e in
                "ct-def-replace" e md-word-check
                e k v bn-replace
            end
    end
end

# ---- Lints as plugins (-W NAME) ----------------------------------------------
#
# A lint l2s does not have itself is stdlib/plugins/lint/NAME.sl (or
# plugins/lint/NAME.sl in an import directory), read before the input as a
# plugin is, as `lint-NAME`, when -W asks for it: without -W nothing is
# loaded.  Its plugin-init gives ct-lint-define a word that is run with the
# program's own definitions once its code is made; ct-lint-warn tells what it
# finds.  All warnings of the lints are told together, by their places.

global lint-want    # the lints asked for (a list of names; 0: none)
global lint-defs    # the words ct-lint-define was given, a lint's name before each (a list)
global lint-held    # the warnings told while the lints run: records of 9 cells (a list; 0: none runs)
global lint-now     # the lint running (its name)
global lint-span    # what the warning being told has besides its start (a LintSpan; 0: nothing)

# The lints of -W all that are plugins.
[*] -> [*, addr:ptr | n:int]
word lint-names "self-recursion unreachable idiom exit-code main-effect unused unused-import syscall-names stack-juggling else-if elif-condition" end

# -W NAME: the lint is loaded.
[*, addr:ptr | n:int] -> [*]
word lint-ask
    let a n in
        lint-want @ 0 == if lint-want list-make ! end
        lint-want @ a n list-index-text 0 < if lint-want @ 1 a n ct-str list-push end
    end
end

# -W no-NAME.
[*, addr:ptr | n:int] -> [*]
word lint-drop
    lint-want @ 0 == if 2drop ret end
    lint-want @ -rot list-index-text dup 0 >= if lint-want @ swap list-delete else drop end
end

[*] -> [*]
word lint-ask-all
    lint-names
    let a n in
        while n 0 > do
            a n ' ' index_of_byte dup 0 < if drop n end
            let k in
                a k lint-ask
                k 1 + a+! n k - 1 - n!
            end
        end
    end
end

# The lints asked for, read.
[*] -> [*]
word lint-load
    lint-want @ 0 == if ret end
    lint-want @ @ for i in
        lint-want @ i list-at Value.payload@
        let nm in
            plg-lint 1 !
            nm plg-find
            plg-lint 0 !
            let path in
                ct-tb-n @ let s in "lint-" tb-append nm str-text tb-append s tb-take end
                path swap str-text plg-read
            end
        end
        dg-errs @ 0 > if dg-finish end
    end
end

# ct-lint-define [*, name:any | word:any] -> [*]: the word [* | defs:any] -> [*] is the
# lint of that name.
[*] -> [*]
word b-lint-define
    "ct-lint-define" cpop-string-for own-ct-name
    "ct-lint-define" cpop-string-for
    let w nm in
        w str-text find-name 0 == if
            ct-tb-n @
            let s in
                "[ct-argument-invalid] ct-lint-define: '" tb-append w str-text tb-append "' is not defined" tb-append
                s tb-take str-text fail-tok
            end
        end
        lint-defs @ 0 == if lint-defs list-make ! end
        lint-defs @ 1 nm list-push lint-defs @ 1 w list-push
    end
end

# What a place given to ct-lint-warn has besides its start: where it ends (line
# 0: not said), and the other places of the warning.
struct LintSpan
    field end_line int
    field end_col int
    field related CtList*     # maps {file line column end_line end_column} (0: none)
end

# The integer under the key (0: none).
[*, map:CtMap, key:ptr | key-n:int] -> [* | n:int]
word map-int map-lookup drop swap if drop 0 end end

# (0: the place has neither an end nor others related to it)
[* | map:CtMap] -> [* | span:LintSpan]
word span-of
    let m:CtMap in
        m "related" map-lookup drop swap 2 != if drop 0 end
        m "end_line" map-int
        let l:CtList e in
            l 0 == e 0 == and if 0 ret end
            l if
                l.count@ for i in
                    l i list-at let v:Value in v.kind@ 8 == and-if v.payload@ "file" map-lookup 2drop 1 == end end
                    not if "[ct-argument-invalid] ct-lint-warn: a related place is a map with file, line and column" fail-tok end
                end
            end
            LintSpan.size ct-alloc
            let s:LintSpan in
                e s.end_line! m "end_column" map-int s.end_col! l s.related!
                s
            end
        end
    end
end

# The related places as a note, those of the file itself by line and column.
[*, span:LintSpan | file:File] -> [*]
word span-note
    ct-tb-n @
    let sp:LintSpan f s in
        sp.related@ let l:CtList in
            l and-if l.count@ end 0 == if ret end
            "also at " tb-append
            l.count@ for i in
                i if ", " tb-append end
                l i list-at Value.payload@
                let m in
                    m "file" map-lookup drop nip str-text let a n in
                        a n f file-abs-path str-text s= not if a n tb-append ':' tb-byte end
                    end
                    m "line" map-int tb-dec ':' tb-byte m "column" map-int tb-dec
                end
            end
        end
        s tb-take str-text note+
    end
end

# Its end and related places, more keys of --diagnostics-format json's record.
[* | span:LintSpan] -> [*]
word span-json
    let s:LintSpan in
        s.end_line@ if ",\"end_line\":" put s.end_line@ put-dec ",\"end_column\":" put s.end_col@ put-dec end
        s.related@ if
            ",\"related\":[" put
            s.related@ let l:CtList in
                l.count@ for i in
                    l i list-at Value.payload@
                    let m in
                        i if ',' emit end
                        "{\"path\":" put m "file" map-lookup drop nip str-text json-str
                        ",\"line\":" put m "line" map-int put-dec ",\"column\":" put m "column" map-int put-dec
                        ",\"end_line\":" put m "end_line" map-int put-dec
                        ",\"end_column\":" put m "end_column" map-int put-dec '}' emit
                    end
                end
            end
            ']' emit
        end
    end
end

# Its related places as SARIF's relatedLocations.
[* | span:LintSpan] -> [*]
word span-sarif
    LintSpan.related@ let l:CtList in
        l 0 == if ret end
        ",\"relatedLocations\":[" put
        l.count@ for i in
            l i list-at Value.payload@
            let m in
                i if ',' emit end
                "{\"physicalLocation\":{\"artifactLocation\":{\"uri\":" put m "file" map-lookup drop nip str-text json-str
                "},\"region\":{\"startLine\":" put m "line" map-int put-dec
                ",\"startColumn\":" put m "column" map-int put-dec
                m "end_line" map-int if
                    ",\"endLine\":" put m "end_line" map-int put-dec ",\"endColumn\":" put m "end_column" map-int put-dec
                end
                "}}}" put
            end
        end
        ']' emit
    end
end

# lint-report's arguments kept, and whether it is an error.
struct HeldLint
    field name ptr
    field name_len int
    field msg ptr
    field msg_len int
    field file File*
    field line int
    field col int
    field len int
    field error int
    field span LintSpan*    # (0: none)
    field fixes Fix*        # those given with it (fix+), and how many
    field nfixes int
end

# Kept while the lints run.
[*, name-addr:ptr, name-n:int, message-addr:ptr, message-n:int, file:File, line:int, column:int | length:int] -> [*]
word lint-hold
    let na nn ma mn f l c n in
        HeldLint.size ct-alloc
        let r:HeldLint in
            opt-werror @ r.error!
            na r.name! nn r.name_len! ma r.msg! mn r.msg_len! f r.file! l r.line! c r.col! n r.len!
            lint-span @ r.span!
            fg-n @ r.nfixes!
            fg-n @ if
                fg-n @ Fix.size * ct-alloc r.fixes!
                fg-buf @ r.fixes@ fg-n @ Fix.size * copy-bytes
                0 fg-n!
            end
            lint-held @ 0 r list-push
        end
    end
end

# The place of the warning a is before b's: by file, as they were read,
# line and column.
[*, a:HeldLint | b:HeldLint] -> [* | bool]
word lint-before?
    let a:HeldLint b:HeldLint in
        a.file@ b.file@ != if a.file@ b.file@ < ret end
        a.line@ b.line@ != if a.line@ b.line@ < ret end
        a.col@ b.col@ <
    end
end

# The warnings kept, told in the order of their places.
[* | list:CtList] -> [*]
word lint-tell
    let l in
        l @ for i in
            l i list-at Value.payload@ i
            let r j in
                while j 0 > and-if r l j 1 - list-at Value.payload@ lint-before? end do
                    l j list-at l j 1 - list-at Value.payload@ Value.payload!
                    -1 j+!
                end
                l j list-at r Value.payload!
            end
        end
        opt-werror @ l @ for i in
            l i list-at Value.payload@
            let r:HeldLint in
                opt-werror r.error@ !
                lint-span r.span@ !
                r.nfixes@ for k in
                    r.fixes@ k Fix.[] let x:Fix in
                        x.line@ x.col@ x.len@ x.text@ x.text_len@ x.certain@ fix-as+
                        x.text@ hfree
                    end
                end
                r.span@ and-if opt-dfmt @ 0 == end if r.span@ r.file@ span-note end
                r.name@ r.name_len@ r.msg@ r.msg_len@ r.file@ r.line@ r.col@ r.len@ lint-report
            end
        end
        lint-span 0 !
        opt-werror swap !
    end
end

# The definitions the lints look at: the ones of the program's own files
# (not a plugin's), written there, their names' in the order those were
# first defined.
[*] -> [* | list:CtList]
word lint-program-defs
    list-make
    let l in
        nwords @ for i in
            dict i Entry.[]
            let e:Entry in
                e.before@ 0 == if e.name@ e.name_len@ find-name else 0 end
                let s in
                    s and-if s lint-own? end and-if s lw-rec Def.file@ pm-file-num plg-files @ >= end if
                        l 11 s list-push
                    end
                end
            end
        end
        l
    end
end

# The lints that are plugins, run.
[*] -> [*]
word lint-plugins
    lint-defs @ 0 == if ret end
    ct-limits-begin
    lint-program-defs
    let defs in
        pg-phase 5 ! pm-drop
        lint-defs @ @ 2 / for i in
            lint-now lint-defs @ i 2 * list-at Value.payload@ !
            ct-sp @
            let sp in
                2 defs list-copy cpush
                lint-defs @ i 2 * 1 + list-at Value.payload@ str-text find-name ct-call
                ct-sp @ sp != if
                    ct-tb-n @
                    let s in
                        "[ct-argument-invalid] the lint '" tb-append lint-now @ str-text tb-append
                        "': its word must take the definitions and leave nothing" tb-append
                        s tb-take str-text fail
                    end
                end
            end
        end
        lint-now 0 ! pg-phase 0 !
    end
    ct-limits-end
end

# The file read of that path (a string; 0: none).
[* | path:StrRec] -> [* | file:File|0]
word lint-file
    let p in
        nfiles @ for i in
            i files entry
            let f:File in f.path@ if f file-abs-path str-text p str-text s= if f ret end end end
        end
        0
    end
end

# The token at the place in the source (0 bytes: there is none).
[*, file:File|0, line:int | column:int] -> [*, addr:ptr | n:int]
word place-token
    let f ln c in
        f file-abs-path str-text ln source-line not if ret end
        c 1 -
        let a n k in
            # (a column counts characters)
            while k 0 > n 0 > and do
                a utf8-len n min a over + a! n swap - n!
                -1 k+!
            end
            a
            n 0 == if 0 ret end
            a u8@ '"' == a u8@ '\'' == or if
                u8@
                let q in
                    a 1
                    let i in
                        while i n < and-if a i + u8@ q != end do a i + u8@ '\\' == if 2 else 1 end i+! end
                        i 1 + n min
                    end
                end
            else
                drop 0
                let i in
                    while i n < and-if a i + u8@ dup 33 < swap alias-sep? or not end do 1 i+! end
                    a i 1 max
                end
            end
        end
    end
end

[*, origin:CtMap, kind:int | path:StrRec] -> [*, file:File|0, line:any, column:any | length:any]
word origin-place
    nip let m p in
        p lint-file
        m "start_line" pm-get m "start_column" pm-get m "length" pm-get
        let f l c n in
            f l c n if n elif f if f l c place-token cp-count else 1 end
        end
    end
end

# A place popped: a token, a definition, or a map with file, line and
# column (a node's, an operation's), and length if it is not that of the
# token there.
[*, word-addr:ptr | word-n:int] -> [*, file:File|0, line:any, column:any | length:any]
word cpop-place
    cpop
    let wa wn k v in
        k 3 == if
            v let t:TokenValue in t.file@ if t.file@ t.line@ t.col@ t.len@ ret end end
        elif k 11 == if
            v lw-rec let r:Def in r.file@ r.line@ r lw-col 4 ret end
        elif k 8 == if
            # (an origin, as ct-def-place gives)
            v "start_line" map-lookup nip nip if v v "path" map-lookup drop origin-place ret end
            v "file" map-lookup drop
            let fk fp in
                # (a node's: its token's)
                fk 1 != if
                    v "token" map-lookup drop swap 3 == if
                        let t:TokenValue in t.file@ if t.file@ t.line@ t.col@ t.len@ ret end end
                    else drop end
                end
                fk 1 == if fp lint-file else 0 end
                let f in
                    f v "line" map-lookup drop swap 0 == and and if
                        v "line" map-lookup drop nip
                        v "column" map-lookup drop swap 0 == if 1 max else drop 1 end
                        let ln c in
                            f ln c
                            v "length" map-lookup drop swap 0 == if ret end drop
                            f ln c place-token cp-count ret
                        end
                    end
                end
            end
        end
        ct-tb-n @
        let s in
            "[ct-argument-invalid] " tb-append wa wn tb-append
            ": a place is a token, a definition, a node or an operation of a file of the program" tb-append
            s tb-take str-text fail-tok
        end
    end
end

# ct-lint-warn [*, name:any, text:any | place:any] -> [*]: the warning `warning-NAME` at
# the place.
[*] -> [*]
word b-lint-warn
    # (a map may say where the place ends and what is related)
    lint-span 0 !
    cpop 2dup cpush swap 8 == if span-of lint-span swap ! else drop end
    "ct-lint-warn" cpop-place
    "ct-lint-warn" cpop-string-for
    "ct-lint-warn" cpop-string-for
    let f ln c n m nm in
        nm str-text m str-text f ln c n lint-report
    end
    lint-span 0 !
end

# ct-source-token [* | place:any] -> [* | text:any]: the token there.
[*] -> [*]
word b-source-token
    "ct-source-token" cpop-place drop place-token ct-str 1 swap cpush
end

# ct-file-words [* | path:any] -> [* | map:any]: how many times each name is a
# token of the file: `&f` is f, `p:P` a P too, and a quotation's text is
# read; the names in an :asm body but in its comments and strings.
[*] -> [*]
word b-file-words
    "ct-file-words" cpop-string-for
    let p in
        p lint-file
        dup 0 == if
            ct-tb-n @
            let s in
                "[ct-argument-invalid] ct-file-words: '" tb-append p str-text tb-append "' is no file of the program" tb-append
                s tb-take str-text fail-tok
            end
        end
        map-make
        let f m in
            pl-off @ pl-off 1 !
            let po in f m file-words-read pl-off po ! end
            8 m cpush
        end
    end
end

[*, file:File | map:CtMap] -> [*]
word file-words-read
    lex-state tok-count @
    let f m c e l d mf t n tl otc in
        cur f File.start@ ! src-end f File.end@ ! lineno 1 ! mfloor mdepth @ !
        528 ct-alloc dup 0 !
        # (st: 1 after an :asm or :py, 2 from its name on, to its body)
        0 0
        let qs st py in
            begin
                qs lint-token
                tok-len @ 0 == if break end
                ":asm" tok= ":py" tok= or if
                    1 st! ":py" tok= py!
                elif st 1 == if
                    2 st!
                elif st 2 == "{" tok= and if
                    0 st!
                    cur @ py raw-skip
                    let from in py not if m from cur @ body-words-counted end end
                    continue
                end
                m tok @ tok-len @ token-words-counted
            again
        end
        c e l d mf t n tl lex-leave tok-count otc !
    end
end

# The names in a token's text.
[*, map:CtMap, addr:ptr | n:int] -> [*]
word token-words-counted
    let m:CtMap a k in
        a u8@ dup '"' == over '\'' == or swap '`' == or if ret end
        a u8@ '&' == k 1 > and if 1 a+! -1 k+! end
        m a k word-counted
        a 1 + k 1 - ':' index_of_byte
        let i in
            i 0 >= if i k 2 - < if m a i + 2 + k i - 2 - word-counted end end
        end
    end
end

# The names in an :asm body, but in its comments and strings.
[*, map:CtMap, start:ptr | end:ptr] -> [*]
word body-words-counted
    let m:CtMap p e in
        while p e < do
            p u8@
            let c in
                c ';' == if
                    while p e < and-if p u8@ '\n' != end do 1 p+! end
                elif c '\'' == c '"' == or c '`' == or if
                    1 p+!
                    while p e < and-if p u8@ c != p u8@ '\n' != and end do 1 p+! end
                    1 p+!
                elif c asm-gap? if
                    1 p+!
                else
                    p
                    let from in
                        while p e < and-if p u8@ asm-gap? not end do 1 p+! end
                        m from p from - word-counted
                    end
                end
            end
        end
    end
end

# Whether it is between two names of an :asm body.
[* | byte:int] -> [* | bool]
word asm-gap?
    let c in c 33 < c ',' == or c '[' == or c ']' == or c ';' == or end
end

# The name's count in the map, one more.
[*, map:CtMap, addr:ptr | n:int] -> [*]
word word-counted
    ct-free @
    let m:CtMap a n fr in
        a n ct-str
        let s in
            m 1 s map-find
            let i in
                i 0 < if m 1 s 0 1 map-put
                else
                    m.vals@ i list-at Value.payload.addr dup @ 1 + !
                    fr ct-give-back
                end
            end
        end
    end
end

# ---- ct-def-find-ops
#
# A pattern is a run of operations, separated by spaces, each a word called
# or, after a %, what the operation is; | separates the ones it may be:
# "%int exit", "dup|over drop".

# The operation (0: past the last) is what the pattern's name says.
[*, op:LogOp, addr:ptr | n:int] -> [* | bool]
word op-named?
    let o:LogOp a n in
        n 1 > and-if a u8@ '%' == end if a 1 + n 1 - op-kind-is? else -1 end
        dup 0 >= if o swap op-of? ret end drop
        o and-if o.kind@ 3 == end and-if o.a@ o.n@ a n s= end
    end
end

# The kinds of operations (a bit each) of a %NAME; 1 << 20 any, 1 << 21 the
# end, 1 << 22 what ends the word, 1 << 23 a call; -1: no such name.
[*, addr:ptr | n:int] -> [* | bits:int]
word op-kind-is?
    match
        ["int"] => 2 ["str"] => 4 ["literal"] => 0x10006 ["word"] => 0x800000 ["branch_zero"] => 16
        ["jump"] => 32 ["label"] => 64 ["for_begin"] => 128 ["for_end"] => 256 ["ret"] => 512
        ["match_select"] => 1024 ["match_leave"] => 2048 ["word_ptr"] => 4096 ["list_begin"] => 0x2000
        ["list_end"] => 0x4000 ["for_drop"] => 0x8000 ["err_ret"] => 0x20000
        ["any"] => 0x100000 ["end"] => 0x200000 ["exit"] => 0x400200
        [_] => -1
    end
end

[*, op:LogOp | bits:int] -> [* | bool]
word op-of?
    let o:LogOp b in
        o 0 == if b 0x200000 band 0 != ret end
        b 0x100000 band if 1 ret end
        o.kind@ 3 == if
            b 0x800000 band if 1 ret end
            b 0x400000 band if o.a@ o.n@ exit-word? ret end
            0 ret
        end
        o.kind@ 20 < and-if 1 o.kind@ shl b band 0 != end
    end
end

# The operation is one of the pattern's names, separated by |.
[*, op:LogOp, addr:ptr | n:int] -> [* | bool]
word op-one-of?
    let o a n in
        while n 0 > do
            a n '|' index_of_byte dup 0 <= if drop n end
            let k in
                o a k op-named? if 1 ret end
                k 1 + a+! n k - 1 - n!
            end
        end
        0
    end
end

# How many operations from the one on are the pattern's (0: they are not).
[*, op:LogOp, end:LogOp, addr:ptr | n:int] -> [* | count:int]
word ops-match?
    0
    let o e a n c in
        while n 0 > do
            a n ' ' index_of_byte dup 0 < if drop n end
            let k in
                k 0 > if
                    o e < if o else 0 end a k op-one-of? not if 0 ret end
                    o e < if 1 c+! end
                    LogOp.size o+!
                end
                k 1 + a+! n k - 1 - n!
            end
        end
        c
    end
end

# ct-def-find-ops [*, h:any | pattern:any] -> [* | list:any]: where the body's
# operations are the pattern's, each place a list of them (as
# ct-def-ops gives them, with their index).
[*] -> [*]
word b-find-ops
    "ct-def-find-ops" cpop-string-for str-text
    "ct-def-find-ops" md-reader lw-rec
    list-make
    let a n r:Def l in
        r.logged@ if
            r.ops@ r.ops_end@
            let p e in
                while p e < do
                    p e a n ops-match?
                    let c in
                        c if
                            list-make
                            let m:CtList in
                                c for i in
                                    m.count@
                                    let k in
                                        m p i LogOp.[] bn-op
                                        m k list-at Value.payload@ "index" 0 p r.ops@ - LogOp.size / i + map-sput
                                    end
                                end
                                l 2 m list-push
                            end
                        end
                    end
                    LogOp.size p+!
                end
            end
        end
        2 l cpush
    end
end

# ct-def-made-by [* | h:any] -> [* | map:any]: what made a definition that is not
# written in a file, {name file line column named?} (named?: its name is
# written in the program, an argument of the macro); else nil.
[*] -> [*]
word b-made-by
    "ct-def-made-by" md-reader pm-makers
    let e in
        e def-made? not if 7 0 cpush ret end
        e pm-made dup if pm-made-by else drop map-make end
        let m in
            m "named?" 0 e lint-named-by-hand? map-sput
            8 m cpush
        end
    end
end

# ct-type-last [*] -> [* | name:any]: the type read last in the file being read
# (nil: the last one is in another, or there is none).
[*] -> [*]
word b-type-last
    ty-last @ and-if ty-last-f @ file @ == end if 1 ty-last @ ty-last-n @ ct-str else 7 0 end cpush
end

# ct-program-events? [*] -> [* | bool]: program.* events are to come.
[*] -> [*]
word b-program-events? pg-comes @ events-off @ 0 == and cpush-int end

# ---- ct-program-code

# ct-program-code [*] -> [*, addr:ptr | len:int]: the assembly of the program's words
# as the optimizer left it, those it does not reach dropped; what the compiler
# puts around it (_start, the data) is not there yet.
[*] -> [*]
word b-program-code
    pg-phase @ 3 != if
        "[ct-argument-invalid] ct-program-code: the code is made: it can be read in a program.emitted handler" fail-tok
    end
    obuf @ cpush-int on @ cpush-int
end

# ---- ct-def-repeats
#
# Every run of n tokens in the bodies has a hash, made from the one before it;
# the places of each hash are linked.  Where a hash has several, the tokens
# after it are compared: as many as are the same at all places, then more of
# them for some of the places.  Of what is the same only the whole nodes count.

struct RepeatToken
    field hash int          # its text's (0: before the body, or its end)
    field place ptr
    field len int
    field line int
    field shape int         # what it does to the blocks (rpt-shape)
    field def Entry*
    field next int          # the next token from which the same n follow (0: none)
end

# A place of what is the same, and the hash its places are sorted by.
struct RepeatPlace
    field at int            # its first token
    field key int
end

# A block open around the token: where the whole nodes in it began (-1: its
# names are read) and where the last one ended.
struct RepeatLevel
    field from int
    field to int
    field shape int         # of the token that opened it; 6 after an elif, to its if
end

struct RepeatScan
    field tokens RepeatToken*
    field count int
    field body int          # where the body begins (-1: `word` is not read yet)
    field def Entry*        # whose tokens are read
    field n int
    field levels RepeatLevel*
    field depth int
    field runs ptr          # the whole nodes found: from and to of each
    field nruns int
    field out CtList*
end

# The token opens a block (1; 2: with names before its body), closes one (3),
# begins another body of it (4; 5: an elif) or does not (0); 6: an `in`, 7: a
# backtick.
[*] -> [* | shape:bool]
word rpt-shape
    tok @ tok-len @
    match
        ["]"] => 3 ["}"] => 3 ["["] => 1 ["{"] => 1 ["=>"] => 4 ["in"] => 6 ["`"] => 7
        [_] =>
            tok-role match
                [ROLE_NONE] => 0 [ROLE_CLOSES] => 3 [ROLE_GOES_ON] => 4 [ROLE_CHAIN] => 5
                [_] => bw-tok dup if BlockWord.binds@ end if 2 else 1 end
            end
    end
end

# Of a token's text, never 0.
[*, addr:ptr | n:int] -> [* | hash:int]
word rpt-hash
    0xcbf29ce484222325 -rot fnv-bytes dup 29 shr bxor 1 bor
end

# The token read, added.
[* | scan:RepeatScan] -> [*]
word rpt-token
    let r:RepeatScan in
        r.body@ 0 < if "word" tok= if r.count@ 2 + r.body! end end
        r.tokens@ r.count@ RepeatToken.[]
        let t:RepeatToken in
            r.body@ 0 < r.count@ r.body@ < or if 0 else tok @ tok-len @ rpt-hash end t.hash!
            tok @ t.place! tok-len @ t.len! tok-line @ t.line! rpt-shape t.shape! r.def@ t.def!
        end
        1 r.count+!
    end
end

[*, scan:RepeatScan | i:int] -> [* | hash:int]
word rpt-at swap RepeatScan.tokens@ swap RepeatToken.[] RepeatToken.hash@ end

# Each run of n tokens linked to the next that is the same and does not
# overlap it.  The table: a hash, the last token it begins at and the number
# of the first (0: a free slot).
[*, scan:RepeatScan, table:ptr | mask:int] -> [*]
word rpt-link
    1 0 0
    let r:RepeatScan t mask top h run in
        # (what the token that leaves a run was multiplied by)
        r.n@ for top 0x5851f42d4c957f2d * top! end
        r.count@ for i in
            r i rpt-at
            let x in
                x 0 == if 0 h! 0 run! continue end
                h 0x5851f42d4c957f2d * x + h!
                run r.n@ >= if h r i r.n@ - rpt-at top * - h! end
                1 run+!
            end
            run r.n@ < if continue end
            i r.n@ - 1 +
            let at in
                h h 32 shr bxor mask band
                begin
                    let k in
                        t k 16 * +
                        let slot in
                            slot @ 0 == if slot at 1 + ! slot 8 + h ! break end
                            slot 8 + @ h == if
                                slot @ 1 - let last in
                                    last r.n@ + at <= if
                                        r.tokens@ last RepeatToken.[] at RepeatToken.next!
                                        slot at 1 + !
                                    end
                                end
                                break
                            end
                        end
                        k 1 + mask band
                    end
                again
            end
        end
    end
end

# What is the same from each set of places linked; places: room for them all.
[*, scan:RepeatScan | places:ptr] -> [*]
word rpt-groups
    let r:RepeatScan ps in
        r.count@ for i in
            r.tokens@ i RepeatToken.[] RepeatToken.next@
            let next in
                next 0 > if
                    # (the first of its places: the others are marked read)
                    ps i RepeatPlace.at! 1
                    let k in
                        while next 0 > do
                            ps k RepeatPlace.[] next RepeatPlace.at! 1 k+!
                            r.tokens@ next RepeatToken.[]
                            let t:RepeatToken in t.next@ next! -1 t.next! end
                        end
                        r ps k r.n@ 0 rpt-grow
                    end
                end
            end
        end
    end
end

# The hash of the token off after each place (0: not all the same).
[*, scan:RepeatScan, places:RepeatPlace, n:int | off:int] -> [* | hash:int]
word rpt-same-at
    let r:RepeatScan ps n off in
        ps RepeatPlace.at@ off + 0 max r swap rpt-at
        let h in
            n for i in ps i RepeatPlace.[] RepeatPlace.at@ off + r swap rpt-at h != if 0 ret end end
            h
        end
    end
end

# From the n places the same len tokens follow, of which the first told were
# gone through with more places.
[*, scan:RepeatScan, places:RepeatPlace, n:int, len:int | told:int] -> [*]
word rpt-grow
    let r:RepeatScan ps n len told in
        # (what is before them all too: found from there)
        ps RepeatPlace.at@ and-if r ps n -1 rpt-same-at end if ret end
        while r ps n len rpt-same-at do 1 len+! end
        ps n len rpt-apart n!
        n 2 < if ret end
        r ps n len told rpt-told
        n for i in ps i RepeatPlace.[] let p:RepeatPlace in r p.at@ len + rpt-at p.key! end end
        ps n RepeatPlace.size &rpt-key<= np-msort
        0
        let i in
            while i n < do
                ps i RepeatPlace.[] i 1 +
                let p:RepeatPlace j in
                    p.key@
                    let key in
                        while j n < and-if ps j RepeatPlace.[] RepeatPlace.key@ key == end do 1 j+! end
                        key j i - 1 > and if r p j i - len 1 + len rpt-grow end
                    end
                    j i!
                end
            end
        end
    end
end

[*, a:RepeatPlace | b:RepeatPlace] -> [* | bool]
word rpt-key<= RepeatPlace.key@ swap RepeatPlace.key@ swap u<= end

# Those that do not overlap the one kept before them.
[*, places:RepeatPlace, n:int | len:int] -> [* | n:any]
word rpt-apart
    0 0
    let ps n len kept stop in
        n for i in
            ps i RepeatPlace.[] RepeatPlace.at@
            let at in
                at stop >= if
                    ps kept RepeatPlace.[] at RepeatPlace.at!
                    1 kept+! at len + stop!
                end
            end
        end
        kept
    end
end

# The innermost block open.
[* | scan:RepeatScan] -> [* | level:RepeatLevel]
word rpt-level let r:RepeatScan in r.levels@ r.depth@ RepeatLevel.[] end end

# Whole nodes, kept when they are of n tokens or more.
[*, scan:RepeatScan, from:int | to:int] -> [*]
word rpt-run
    let r:RepeatScan a b in
        a 0 < b a - r.n@ < or if ret end
        r.runs@ r.nruns@ 16 * + let p in p a ! p 8 + b ! end
        1 r.nruns+!
    end
end

# The nodes of the block begin at the token i.
[*, scan:RepeatScan | i:int] -> [*]
word rpt-restart let i in rpt-level let v:RepeatLevel in i v.from! i v.to! end end end

# The token i, of those before end.
[*, scan:RepeatScan, i:int | end:int] -> [*]
word rpt-step
    let r:RepeatScan i stop in
        r.tokens@ i RepeatToken.[] RepeatToken.shape@ r rpt-level
        let k v:RepeatLevel in
            v.shape@ 7 == k 7 != and if ret end
            k 5 == if r v.from@ v.to@ rpt-run 6 v.shape! r i 1 + rpt-restart ret end
            # (an elif's if, and a `for NAME in`)
            k 1 == v.shape@ 6 == and if 1 v.shape! 4 k! end
            k 7 == v.shape@ 7 == and if 3 k! end
            k 1 == i 2 + stop < and if r.tokens@ i 2 + RepeatToken.[] RepeatToken.shape@ 6 == if 2 k! end end
            k match
                [0] => v.from@ 0 >= if i 1 + v.to! end
                [3] =>
                    r.depth@ 0 == if r v.from@ v.to@ rpt-run r i 1 + rpt-restart ret end
                    -1 r.depth+!
                    r rpt-level i 1 + RepeatLevel.to!
                [4] => r v.from@ v.to@ rpt-run r i 1 + rpt-restart
                [6] => r i 1 + rpt-restart
                [_] =>
                    1 r.depth+!
                    r rpt-level k RepeatLevel.shape!
                    r i 1 + rpt-restart
                    k 2 == if r rpt-level -1 RepeatLevel.from! end
            end
        end
    end
end

# The whole nodes in the len tokens, but those in the first told ones, which
# were told with more places.
[*, scan:RepeatScan, places:RepeatPlace, n:int, len:int | told:int] -> [*]
word rpt-told
    let r:RepeatScan ps n len told in
        ps RepeatPlace.at@
        let from in
            0 r.depth! 0 r.nruns!
            r rpt-level 0 RepeatLevel.shape!
            r from rpt-restart
            len for i in r from i + from len + rpt-step end
            # (the blocks left open)
            r.depth@ 1 + for i in r.levels@ i RepeatLevel.[] let v:RepeatLevel in r v.from@ v.to@ rpt-run end end
            r.nruns@ for i in
                r.runs@ i 16 * + dup @ swap 8 + @
                let a b in
                    b from - told > and-if r a b rpt-inside? not end if r ps n a from - b from - rpt-repeat end
                end
            end
        end
    end
end

# Another of the runs has it in it.
[*, scan:RepeatScan, from:int | to:int] -> [* | bool]
word rpt-inside?
    let r:RepeatScan a b in
        r.nruns@ for i in
            r.runs@ i 16 * + dup @ swap 8 + @
            let c d in c a <= d b >= and d c - b a - > and if 1 ret end end
        end
        0
    end
end

# {tokens places} of what is from the token from to before to at each place.
[*, scan:RepeatScan, places:RepeatPlace, n:int, from:int | to:int] -> [*]
word rpt-repeat
    map-make list-make
    let r:RepeatScan ps n a b m l in
        m "tokens" 0 b a - map-sput
        m "places" 2 l map-sput
        n for i in
            ps i RepeatPlace.[] RepeatPlace.at@ let at in l 8 r at a + at b + rpt-place list-push end
        end
        r.out@ 8 m list-push
    end
end

# {def line column end_line end_column whole?} of the tokens; whole?: they are
# all of the body.
[*, scan:RepeatScan, from:int | to:int] -> [* | map:CtMap]
word rpt-place
    map-make
    let r:RepeatScan a b m in
        r.tokens@ a RepeatToken.[] r.tokens@ b 1 - RepeatToken.[]
        let p:RepeatToken q:RepeatToken in
            m "def" 11 p.def@ map-sput
            m "line" 0 p.line@ map-sput
            m "column" 0 p.place@ col-of map-sput
            m "end_line" 0 q.line@ map-sput
            m "end_column" 0 q.place@ col-of q.place@ q.len@ cp-count + map-sput
        end
        m "whole?" 0 r a 1 - rpt-at r b rpt-at bor 0 == map-sput
        m
    end
end

# ct-def-repeats [*, defs:any | n:int] -> [* | list:any]: what the definitions' bodies
# have more than once: whole nodes (as in ct-def-tree) side by side, n tokens
# of them or more, as maps {tokens places}, a place {def line column end_line
# end_column whole?}.
[*] -> [*]
word b-def-repeats
    "[ct-argument-type] ct-def-repeats expects how many tokens" 0 cpop-int-as 2 max
    2 cpop-kind
    RepeatScan.size ct-alloc 64
    let n defs:CtList r:RepeatScan room in
        defs.count@ for i in
            defs i list-at Value.kind@ 11 != if "[ct-argument-type] ct-def-repeats expects a list of definitions" fail-tok end
            defs i list-at Value.payload@ Entry.ct@
            let c in
                # (a token has a byte at least)
                c if c CtBody.until@ defs i list-at Value.payload@ Entry.name@ - 0 max 64 + room+! end
            end
        end
        n r.n! 0 r.count! list-make r.out!
        room RepeatToken.size * zero-pages r.tokens!
        # (the first is none: a place before all)
        1 r.count!
        defs.count@ for i in
            defs i list-at Value.payload@ r.def! -1 r.body!
            r.def@ lw-rec Def.logged@ if r.def@ r &rpt-token bn-each-token drop end
            # (its `end`)
            r.tokens@ r.count@ 1 - RepeatToken.[] 0 RepeatToken.hash!
        end
        1024
        let slots in
            while slots r.count@ 2 * < do slots 2 * slots! end
            r slots 16 * zero-pages slots 1 - rpt-link
        end
        r.count@ 1 + RepeatLevel.size * zero-pages r.levels!
        r.count@ 1 + 16 * zero-pages r.runs!
        r r.count@ RepeatPlace.size * zero-pages rpt-groups
        2 r.out@ cpush
    end
end

# ---- ct-def-tokens-effect

# ct-def-tokens-effect [*, h:any, first:any | last:any] -> [*, in:any | out:any]: the cells that
# the code of the body from the place first to the token at last takes and
# leaves, as the stack check follows it; nil nil: it cannot tell.
[*] -> [*]
word b-tokens-effect
    "ct-def-tokens-effect" cpop-place drop
    let lf ll lc in
        "ct-def-tokens-effect" cpop-place drop
        let ff fl fc in
            "ct-def-tokens-effect" md-reader lw-rec
            let r:Def in
                r.logged@ ff lf == and if r fl fc ll lc ops-between else 0 0 end
                let p n in
                    n if 0 p n fx-follow-ops else 0 0 0 end
                    let k net needs in
                        k 1 != if 7 0 cpush 7 0 cpush ret end
                        needs 0 net - max 0 max
                        let takes in takes cpush-int takes net + cpush-int end
                    end
                end
            end
        end
    end
end

# The operations logged from the one place to the other, those of a macro's
# text after the one before them.
[*, rec:Def, line:int, column:int, last-line:int | last-column:int] -> [*, ops:LogOp | n:int]
word ops-between
    0 0
    let r:Def fl fc ll lc p q in
        r.ops@
        let o:LogOp in
            while o r.ops_end@ < do
                o.line@ fl > o.line@ fl == o.col@ fc >= and or
                o.line@ ll < o.line@ ll == o.col@ lc <= and or and if
                    p 0 == if o p! end
                    o LogOp.size + q!
                end
                LogOp.size o+!
            end
        end
        p q p - LogOp.size /
    end
end

[* | op:int] -> [*]
word b-lint
    match
        [0] => b-lint-define [1] => b-lint-warn [2] => b-find-ops [3] => b-file-words [4] => b-source-token [5] => b-made-by
        [6] => b-type-last [7] => b-program-events? [8] => b-def-repeats [9] => b-tokens-effect [_] => b-program-code
    end
end
