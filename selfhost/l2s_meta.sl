# l2s_meta - programs that watch and change their own compilation: the
# program.* events (the phases of a compile), the source their handlers
# add.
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

inline :asm pg-phase { lea rax, [rel l2s_vars + 0x4c00]
    sub r12, 8
    mov [r12], rax
} ;    # the phase whose event is published (0: none, 1 parsed, 2 checked,
#        3 emitted, 4 built)
inline :asm pg-srcs { lea rax, [rel l2s_vars + 0x4c08]
    sub r12, 8
    mov [r12], rax
} ;    # the source added in this round (a list of pg-src records; 0: none)
inline :asm pg-nadd { lea rax, [rel l2s_vars + 0x4c10]
    sub r12, 8
    mov [r12], rax
} ;    # the sources added so far
inline :asm pg-late { lea rax, [rel l2s_vars + 0x4c18]
    sub r12, 8
    mov [r12], rax
} ;    # the last record added (the round limit's place)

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
    pg-nadd pg-nadd @ 1 + !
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

inline :asm pg-file-rec { lea rax, [rel l2s_vars + 0x4c20]
    sub r12, 8
    mov [r12], rax
} ;    # compile-text's text is this added source's (0: another text)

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
        pg-phase p !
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
# own words of top-level code.
word pg-def?
    let e in
        e 96 + @ if 0 ret end
        e @ e 8 + @ "__l2s_top_" starts? if 0 ret end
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
# program.checked {round, warnings}, after the stack checks.
word program-checked
    dg-errs @ 0 > if ret end
    "program.checked" ev-wanted? not if ret end
    map-make
    let pl in
        pl "round" 0 1 map-sput
        pl "warnings" 0 dg-warns @ map-sput
        2 pl pg-phase-run
    end
end

#program-emitted [*] -> [*]
# program.emitted {words, bytes}, once the code nothing reaches is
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
        3 pl @ pg-phase-run
    end
end

#program-built [*] -> [*]
# program.built {artifact, kind}, the artifact written (its absolute path;
# exe, shared, static, obj or module).
word program-built
    opt-asm @ if ret end
    "program.built" ev-wanted? not if ret end
    map-make
    let pl in
        pl "artifact" 1 out-path @ dup strlen abs-path-str map-sput
        pl "kind" 1 art-text ct-str map-sput
        4 pl pg-phase-run
    end
    # (what its handlers told)
    dg-warns @ dg-errs @ or dg-n @ 0 > or if
        obuf @ on @ dg-finish on swap ! obuf swap !
    end
end
