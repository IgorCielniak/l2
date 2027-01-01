# Of l2s.sl, the compiler: what follows the parse, in its order: the checks of the whole
# program, and the event of each phase for the program's own handlers.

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

# The words that reach their caller's return stack found, for the optimizer.
[*] -> [*]
word rstack-known rc-st @ rc-off @ not and opt-nopass @ 1 band 0 == and if rc-rs-pre rc-rsd 1 ! end end

# What the code needs of the stack checks, when another process makes them (see
# l2s_split.sl).
[*] -> [*]
word checks-left-out
    rstack-known
    # (an effect may be asked for later: ir_found_effect)
    opt-nofx @ not if fx-begin end
    err-exits-ready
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
    rstack-known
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
