# Of l2s.sl, the compiler: the lints (-W NAME), the checks of the calls of C functions and
# of the words a definition names.

# ---- Lints ------------------------------------------------------------------
#
# Off by default (-W NAME, -W all, --lint): the definitions of the program's
# own files (not the stdlib's) are checked by their ops (LogOp), logged while
# they compile.  The table of definitions (lw-rec) holds a Def of each
# dictionary entry.

# -W NAME (-W no-NAME turns it off).
[*, addr:ptr | n:int] -> [*]
word warn-option
    let a n in
        n 3 > and-if a 3 "no-" s= end if
            a 3 + n 3 - 0 warn-group-set
            a 3 + n 3 - warn-option-off ret
        end
        a n 1 warn-group-set
        a n "implicit-compile-only" s= if ico-off 0 ! ret end
        a n "effect-missing" s= if 1 ef-miss! end
        # (each `ptr` too only when it is named)
        a n "bare-types" s= if 1 ef-bare! end
        a n "kinds" s= a n "typed-effects" s= or a n "all" s= or if kd-off 0 ! end
        a n "redefine" s= a n "all" s= or if warn-redef 1 ! end
        # (memory: what is never freed only when it is named)
        a n "memory" s= if mz-on @ 1 bor mz-on! end
        a n "memory=all" s= if mz-on @ 3 bor mz-on! end
        a n "memory=marks" s= if mz-on @ 4 bor mz-on! end
        a n "maybe" s= if mz-on @ 8 bor mz-on! may-on @ 1 bor may-on! end
        a n "maybe=all" s= if mz-on @ 8 bor mz-on! may-on @ 3 bor may-on! end
        a n "maybe=count" s= if mz-on @ 8 bor mz-on! may-on @ 7 bor may-on! end
        a n "all" s= if
            lint-on 2047 ! lint-ask-all
        elif a n lint-bit if
            lint-on lint-on @ a n lint-bit bor !
        elif a n warn-name? not if
            a n lint-ask
        end
    end
end

# -W no-NAME: the warning or lint off (no-all: every one).
[*, addr:ptr | n:int] -> [*]
word warn-option-off
    let a n in
        a n "implicit-compile-only" s= a n "all" s= or if ico-off 1 ! end
        a n "effect-missing" s= a n "all" s= or if 2 ef-miss! end
        a n "bare-types" s= a n "all" s= or if 0 ef-bare! end
        a n "kinds" s= a n "typed-effects" s= or a n "all" s= or if kd-off 1 ! end
        a n "redefine" s= a n "all" s= or if warn-redef 0 ! end
        a n "memory" s= a n "all" s= or if mz-on @ 8 band mz-on! end
        a n "maybe" s= a n "all" s= or if mz-on @ 23 band mz-on! 0 may-on! end
        a n "all" s= if
            lint-on 0 ! lint-want 0 !
        else
            lint-on lint-on @ a n lint-bit -1 bxor band !
            a n lint-drop
        end
    end
end

# ---- The call-site checks ----------------------------------------------------
# After the stack effect check: underflowing calls in the runtime words main
# reaches (a string literal is two cells), from main's empty stack or the
# inputs an effect lists, with each callee's effect from the stack built-ins,
# a declared effect, the effect the check found from its code alone, or its
# effect; and C functions given too few arguments.  A declared effect's
# outputs are checked at the end.  Warnings on stderr
# (warning-stack-check, warning-extern-type-check).

# A text stands right after the word on its line, as `puts "hi"` has it, or a number that is
# not the last thing there (`drop 0 end` leaves the exit code).
[*, op:LogOp | end:LogOp] -> [* | bool]
word values-after?
    swap dup LogOp.line@ swap LogOp.size + let end_:LogOp line o:LogOp in
        o end_ < and-if o.line@ line == end and-if o.kind@ 2 == o.kind@ is? [1 | 16] o LogOp.size + end_ < and or end
    end
end

# A finding in that word: in main, which begins with an empty stack, the call fails whenever it
# is reached, so there it is an error.
[*, code:ptr, code-n:int, text:ptr, text-n:int, file:File, line:int, column:int | entry:Entry] -> [*]
word cs-tell
    dup Entry.name@ swap Entry.name_len@ "main" s= and-if fx-evals? not end
    opt-werror @ let sure was in
        sure if opt-werror 1 ! end
        chk-notice
        opt-werror was !
    end
end

# Whether a C function is declared.
[*] -> [* | bool]
word any-extern-c?
    nwords @ for i in
        dict i Entry.[] let e:Entry in e.kind@ 7 == and-if e extern-c? end if 1 ret end end
    end
    0
end

# The check.
[*] -> [*]
word call-sites
    opt-nofx @ opt-noext @ and if ret end
    vb @ if vb @ 0 Verbose.issues! end
    mark-reached
    ct-tb-n @ 0
    let sx nx in
        # (the extern issues first: their text from sx, the stack's after)
        any-extern-c? not
        let pass in
            while pass 2 < do
                0
                let i in
                    while i nwords @ < do
                        dict i Entry.[]
                        let e in
                            e Entry.name@ e Entry.name_len@ find-name e ==
                            # (a word made compile-only by a compile-only word in
                            # it is checked: a runtime word)
                            and-if e lw-rec Def.logged@ e Entry.flags@ 4 band 0 == taints i Taint.[] Taint.has@ 1 == or e Entry.flags@ 0x4000000 band 0 != or and reached i + u8@ 0 != and end
                            if e pass call-sites-of end
                        end
                        1 i+!
                    end
                end
                1 pass+!
            end
        end
        ct-tb-n @ sx > if
            2 ct-tb sx + ct-tb-n @ sx - write-all
        else
            vb-level 1 >= and-if vb @ Verbose.issues@ 0 == end if "[v1] type-check: no issues found\n" tb-append sx vb-say end
        end
        ct-tb-n sx !
    end
    opt-nofx @ not if ct-call-sites end
end

# The compile-time words' calls taking more values than their stack
# holds, from the depth their effect gives (a string one value): up to a call
# whose effect is not known (a stack built-in's, a compile-time built-in's or
# a compile-time word's comment).
[*] -> [*]
word ct-call-sites
    ct-tb-n @
    let sx in
        0
        let i in
            while i nwords @ < do
                dict i Entry.[]
                let e in
                    e Entry.name@ e Entry.name_len@ find-name e ==
                    and-if e ct-def? e lw-rec Def.logged@ 0 != and end
                    if e ct-call-sites-of end
                end
                1 i+!
            end
        end
        ct-tb-n @ sx > if
            2 ct-tb sx + ct-tb-n @ sx - write-all
        end
        ct-tb-n sx !
    end
end

# The effect a compile-time word's call is checked with.
[*, addr:ptr | n:int] -> [*, in:any, out:any | bool]
word ct-call-effect
    let a n in
        a n builtin-effect dup if ret end drop drop drop
        a n find-name
        let ce in
            ce 0 == if a n ct-effect ret end
            ce ct-def? ce lw-rec Def.logged@ 0 != and if
                ce fx-decl
                fd-hi @ fd-ho @ and if fd-in @ fd-out @ 1 ret end
            end
            0 0 0
        end
    end
end

# What call-sites-of and ct-call-sites-of keep at a list literal's start
# (in fx-scr).
struct ListOpen
    field known int         # the depth was known
    field depth int
end

# One compile-time word's (its issues appended to ct-tb).
[* | entry:Entry] -> [*]
word ct-call-sites-of
    dup fx-decl
    let e:Entry in
        fd-hi @ not if ret end
        e lw-rec dup Def.ops@ swap Def.ops_end@
        fx-scr fd-in @ 1
        let p:LogOp q lst:ListOpen d dk in
            while p q < dk and do
                p.kind@
                let k in
                    k 13 == if
                        dk lst.known! d lst.depth! ListOpen.size lst+!
                    elif k 14 == if
                        lst fx-scr > if
                            lst ListOpen.size - lst!
                            lst.known@ dk! lst.depth@ 1 + d!
                        else
                            0 dk!
                        end
                    elif k is? [1 | 12 | 16] if
                        1 d+!
                    elif k 3 == if
                        p.a@ p.n@
                        let a n in
                            a n ct-call-effect
                            let ci co ok in
                                ok not if
                                    0 dk!
                                elif d ci < if
                                    ct-tb-n @
                                    "warning: in '" tb-append e.name@ e.name_len@ tb-append
                                    "': '" tb-append a n tb-append "' needs " tb-append ci tb-dec
                                    " value" tb-append ci plural-s tb-append ", but only " tb-append
                                    d tb-dec " on the stack" tb-append e xi-def-tb "\n" tb-append
                                    let s in
                                        "warning-stack-check" ct-tb s + ct-tb-n @ s -
                                        p.file@ p.line@ p.col@ chk-notice
                                        ct-tb-n s !
                                    end
                                    0 dk!
                                else
                                    d co + ci - d!
                                end
                            end
                        end
                    else
                        0 dk!
                    end
                end
                LogOp.size p+!
            end
        end
    end
end

# The ops of the definition the call-site checks read, those logged as it was
# read (an optimization can take a call away, `0 +` leaving no `+` to
# underflow, or merge calls into one the source does not have).
[* | entry:Entry] -> [*, start:ptr | end:ptr]
word cs-ops lw-rec dup Def.ops@ swap Def.ops_end@ end

# Where a call the call-site check reports is in the source: its op's
# place, else the definition's.
[*, entry:Entry | record:LogOp] -> [*, file:File, line:int | column:int]
word cs-place
    let e p:LogOp in
        p.line@ 0 > if p.file@ p.line@ p.col@ ret end
        e def-place
    end
end

# -v 3's note of a call to a C function the check cannot follow (the
# stack's depth unknown before it).
[*, entry:Entry | record:LogOp] -> [*]
word cs-skipped
    let e:Entry p:LogOp in
        p.a@ p.n@ find-name
        let ce in
            ce and-if ce Entry.kind@ 7 == end and-if ce extern-c? end if
                ct-tb-n @
                let s in
                    "[v3] type-check: '" tb-append e.name@ e.name_len@ tb-append "' -> extern '" tb-append
                    ce Entry.name@ ce Entry.name_len@ tb-append "' skipped (unknown depth)\n" tb-append
                    s vb-say
                end
            end
        end
    end
end

# The issues of one definition (pass 0 its extern calls',
# 1 the stack's), appended to ct-tb.
[*, entry:Entry | pass:any] -> [*]
word call-sites-of
    over fx-decl
    let e:Entry pass in
        fd-hi @ if fd-in @ elif e.name@ e.name_len@ "main" s= if 0 else -1 end
        fd-x @ fd-ho @ and fd-out @
    let known declared dout in
        e cs-ops
        fx-scr 1 known 0 max
        let p:LogOp q lst:ListOpen dk d in
            while p q < do
                p.kind@
                let k in
                    dk 0 == k 3 == and pass 0 == and vb-level 3 >= and if e p cs-skipped end
                    k 13 == if
                        dk lst.known! d lst.depth! ListOpen.size lst+!
                    elif k 14 == if
                        lst fx-scr > if
                            lst ListOpen.size - lst!
                            lst.known@ dk and if lst.depth@ 1 + d! else 0 dk! end
                        else
                            0 dk!
                        end
                    elif dk if
                        k is? [1 | 12 | 16] if 1 d+! end
                        k 2 == if 2 d+! end
                        k is? [10 | 4 | 5 | 6 | 7 | 8] if 0 dk! end
                        k 3 == if
                            p.a@ p.n@
                            let a n in
                                a u8@ '`' == if
                                    1 d+!
                                else
                                    a n find-name
                                    let ce in
                                        # (a compile-time built-in of a stack
                                        # word, without the stdlib: its effect
                                        # is known)
                                        ce 0 == and-if a n ct-builtin-id 0 == end if
                                            0 dk!
                                        elif ce and-if ce Entry.kind@ 7 == end and-if ce extern-c? end if
                                            ce Entry.body@
                                            let sig:ExternSig in
                                                sig.count@ sig.result@ 0 != if 1 else 0 end
                                                let ci co in
                                                    known 0 >= d ci < and pass 0 == and opt-noext @ not and if
                                                        ct-tb-n @
                                                        "warning: in '" tb-append e.name@ e.name_len@ tb-append
                                                        "': extern '" tb-append a n tb-append "' expects " tb-append
                                                        ci tb-dec " argument" tb-append ci plural-s tb-append
                                                        ", but only " tb-append d tb-dec " value" tb-append d plural-s tb-append
                                                        " on the stack\n" tb-append
                                                        let s in
                                                            "warning-extern-type-check" ct-tb s + ct-tb-n @ s -
                                                            e p cs-place e cs-tell
                                                            ct-tb-n s !
                                                        end
                                                    end
                                                    d co + ci - d!
                                                end
                                            end
                                        else
                                            ce if ce callee-effect else a n builtin-effect end
                                            let ci co ok in
                                                ok if
                                                    known 0 >= d ci < and if
                                                        pass 1 == opt-nofx @ not and if
                                                            ct-tb-n @
                                                            "warning: in '" tb-append e.name@ e.name_len@ tb-append
                                                            "': '" tb-append a n tb-append "' needs " tb-append ci tb-dec
                                                            " value" tb-append ci plural-s tb-append ", but only " tb-append
                                                            d tb-dec " on the stack" tb-append d 0 == and-if p q values-after? end if ": values stand before the word that takes them" tb-append end
                                                            d 1 == and-if ci 2 == end and-if a n hab-writes-text? end if ": a text is two, its address and its length; `puti` writes a number" tb-append end e xi-def-tb "\n" tb-append
                                                            let s in
                                                                "warning-stack-check" ct-tb s + ct-tb-n @ s -
                                                                e p cs-place e cs-tell
                                                                ct-tb-n s !
                                                            end
                                                        end
                                                        0 dk!
                                                    else
                                                        d co + ci - d!
                                                    end
                                                else
                                                    0 dk!
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
                LogOp.size p+!
            end
            # (an effect above the word that is wrong is told at it)
            pass 1 == opt-nofx @ not and declared and dk and known 0 >= and d dout != and e lw-rec Def.effect@ 0 == and if
                ct-tb-n @
                "warning: '" tb-append e.name@ e.name_len@ tb-append "' declares " tb-append dout tb-dec
                " output" tb-append dout plural-s tb-append " but leaves " tb-append d tb-dec e xi-def-tb "\n" tb-append
                let s in
                    "warning-stack-check" ct-tb s + ct-tb-n @ s - e def-place chk-notice
                    ct-tb-n s !
                end
            end
        end
    end
    end
end

# must-use: the next op a drop or 2drop of the result of the op's call of
# a word marked so, or of one whose result may be an error.
[*, op:LogOp | next:LogOp] -> [*]
word lint-must-use
    let o:LogOp x:LogOp in
        x.kind@ 3 != if ret end
        x.a@ x.n@
        let da dn in
            da dn "drop" s= da dn "2drop" s= or not if ret end
            o.a@ o.n@ find-name let e:Entry in
                e 0 == if ret end
                e.flags@ 0x100000000000 band 0 == if
                    e da u8@ '2' == error-out? not if ret end
                end
            end
            ct-tb-n @ lint-s swap !
            "the result of '" tb-append o.a@ o.n@ tb-append
            "' is dropped: handle it, or drop it with `ignore`" tb-append
            opt-werror @ mu-err @ if opt-werror 1 ! end
            "must-use" x dn lint-at-op
            opt-werror swap !
        end
    end
end

# The same for `X let err in ... end`: the next op is the start of a let, whose last local
# takes what may be an error, and nothing in it reads that local.
[*, op:LogOp, next:LogOp | last:LogOp] -> [*]
word lint-named-error
    let o:LogOp x:LogOp last:LogOp in
        x.n@ 12 > and-if x.a@ 12 "__let_enter_" s= end not if ret end
        o.kind@ 3 == and-if o.a@ o.n@ find-name end let e:Entry in
            e 0 == if ret end
            e 0 error-out? not if ret end
        end
        x.a@ 12 + x.n@ 12 - kw-number nip nip 1 - 0 0 let cell depth less in
            # (past the store into the local)
            x LogOp.size 4 * + let p:LogOp in
                while p last <= do
                    p.kind@ 3 == and-if p.n@ 5 > end if
                        p.a@ p.n@ let a n in
                            a n "__let_leave" s= if
                                # (those before a ret are not the let's end.  Those before a
                                # jump may be: a `break`'s, or the last let's of a loop)
                                p let q:LogOp in
                                    while q last <= and-if q "__let_leave" kw-named? end do LogOp.size q+! end
                                    q last > or-if q.kind@ is? [5 | 9] not end if 1 depth-!
                                    elif q.kind@ 5 == if 1 less+! end
                                end
                                depth 0 < if break end
                            elif n 12 > and-if a 12 "__let_enter_" s= end if 1 depth+!
                            elif n 8 > and-if a 8 "__local_" s= end and-if a 8 + u8@ is_digit? end if
                                a 8 + n 8 - kw-number let q m d in
                                    q 1 + m 1 - kw-number nip nip cell == d depth <= and d depth less - >= and if
                                        # (`swap !` after it sets the local)
                                        p LogOp.size + "swap" kw-named? p LogOp.size 2 * + "!" kw-named? and not if ret end
                                    end
                                end
                            end
                        end
                    end
                    LogOp.size p+!
                end
            end
        end
        ct-tb-n @ lint-s swap !
        "the error of '" tb-append o.a@ o.n@ tb-append
        "' is given a name and never looked at: handle it, or drop it with `ignore`" tb-append
        opt-werror @ mu-err @ if opt-werror 1 ! end
        "must-use" o o.n@ lint-at-op
        opt-werror swap !
    end
end

# must-use and null-read, on the word's operations.
[* | entry:Entry] -> [*]
word lint-word
    lw-rec dup Def.ops@ swap Def.ops_end@ 48 - lint-on @ 256 band lint-on @ 512 band
    let first last mu nr in
        first let p:LogOp in
            while p last <= do
                p.kind@ 3 == if
                    mu p last < and if
                        p p LogOp.size + lint-must-use
                        p LogOp.size + LogOp.kind@ 3 == if p p LogOp.size + last lint-named-error end
                    end
                    nr if
                        p.n@ is? [2 | 3] if
                            p "and" kw-named? p "or" kw-named? or if first p last nr-check end
                        end
                    end
                end
                LogOp.size p+!
            end
        end
    end
end

# --check-references: the words named in the definitions (each, run or
# not) that are not defined are errors (the diagnostics before them dropped
# when there are any; kept otherwise).
[*] -> [*]
word check-references
    opt-chkref @ not if ret end
    dg-n @ dg-warns @ dg-errs @
    let n0 w0 e0 in
        check-references-of
        dg-errs @ e0 > if
            dg-buf n0 + dg-buf dg-n @ n0 - copy-bytes
            dg-n dg-n @ n0 - !
            dg-warns dg-warns @ w0 - !
            dg-finish
        end
    end
end

# The unknown words of the definitions and macros of code, reported.
[*] -> [*]
word check-references-of
    0
    let i in
        while i nwords @ < do
            dict i Entry.[]
            let e in
                # (a macro of code: its body is compiled when it is defined)
                e Entry.flags@ 2 band e Entry.ct@ 0 != and if
                    e macro-refs-of
                elif e Entry.before@ 0 == if
                    e Entry.name@ e Entry.name_len@ find-name
                    let s in
                        s and-if s lw-rec Def.logged@ end if s refs-of end
                    end
                end
            end
            1 i+!
        end
    end
end

# The bits of the cells that are a local's address (the top's 1) after a
# stack word of that name; -1 when it is none.
[*, mask:int, addr:ptr | n:int] -> [* | mask:int]
word pure-mask
    let m a n in
        a n "dup" s= if m 1 shl m 1 band bor ret end
        a n "drop" s= if m 1 shr ret end
        a n "swap" s= if m -4 band m 1 band 1 shl bor m 1 shr 1 band bor ret end
        a n "over" s= if m 1 shl m 1 shr 1 band bor ret end
        a n "nip" s= if m 2 shr 1 shl m 1 band bor ret end
        a n "tuck" s= if
            m 2 shr 3 shl m 1 band 2 shl bor m 1 shr 1 band 1 shl bor m 1 band bor ret
        end
        a n "2dup" s= if m 2 shl m 3 band bor ret end
        a n "2drop" s= if m 2 shr ret end
        a n "rot" s= if
            m 3 shr 3 shl m 2 shr 1 band bor m 1 band 1 shl bor m 1 shr 1 band 2 shl bor ret
        end
        a n "-rot" s= if
            m 3 shr 3 shl m 1 shr 1 band bor m 2 shr 1 band 1 shl bor m 1 band 2 shl bor ret
        end
        -1
    end
end

# A pure-check message's start, into ct-tb (from lint-s on).
[* | entry:Entry] -> [*]
word pure-head
    ct-tb-n @ lint-s swap !
    "'" tb-append dup Entry.name@ swap Entry.name_len@ tb-append "' is pure, but it " tb-append
end

# The message ct-tb holds from lint-s on, an error at the op.
[*, op:LogOp | length:int] -> [*]
word pure-report
    let o:LogOp n in
        lint-s @ tb-take str-text
        o.file@ file-abs-path str-text
        let ma mn pa pn in
            "error" "definition-pure-error" ma mn pa pn o.line@ o.col@ n 1 max dg-render
        end
        dg-errs dg-errs @ 1 + !
    end
end

# A pure definition's ops: an error at each one that reads or writes
# memory other than its locals', makes a list or calls a word that is
# not pure.  The cells that hold a local's address are followed through
# literals and the stack words (bits of m), up to a branch or a label.
[* | entry:Entry] -> [*]
word pure-check-word
    dup lw-rec
    let e r:Def in
        r.ops@ r.ops_end@ 0
        let p:LogOp q m in
            while p q < do
                p.kind@
                let k in
                    k is? [1 | 16] if
                        m 1 shl m!
                    elif k 2 == if
                        # (a string, or here: two cells)
                        m 2 shl m!
                    elif k 13 == if
                        e pure-head "makes a list (a `[ ... ]` allocates)" tb-append
                        p 1 pure-report
                        0 m!
                    elif k 3 == if
                        p.a@ p.n@
                        let a n in
                            a n "__local_" starts? if
                                m 1 shl 1 bor m!
                            elif a n "__let_" starts? if
                                0 m!
                            elif a n "@" s= m 1 band 0 != and if
                                m -2 band m!
                            elif a n "!" s= m 2 band 0 != and if
                                m 2 shr m!
                            elif m a n pure-mask dup -1 != if
                                m!
                            else
                                drop
                                a n find-name
                                let c in
                                    c and-if c Entry.flags@ 0x200000000000 band 0 != end if
                                        c fx-decl
                                        fd-hi @ fd-ho @ and if m fd-in @ shr fd-out @ shl m! else 0 m! end
                                    else
                                        e pure-head
                                        a n "@" s= if
                                            "reads memory with '@' (only its locals' cells)" tb-append
                                        elif a n "!" s= if
                                            "writes memory with '!' (only its locals' cells)" tb-append
                                        else
                                            "calls '" tb-append a n tb-append "', which is not pure" tb-append
                                        end
                                        p n pure-report
                                        0 m!
                                    end
                                end
                            end
                        end
                    else
                        0 m!
                    end
                end
                LogOp.size p+!
            end
        end
    end
end

# Each pure word definition checked (pure-check-word; an eval's text's own), and what the
# other marks say (marks-check).
[*] -> [*]
word pure-check
    rc-from @
    let i in
        while i nwords @ < do
            dict i Entry.[]
            let e in
                e Entry.flags@ 0x200000000000 band 0 != e Entry.kind@ is? [0 | 2] and if
                    e Entry.name@ e Entry.name_len@ find-name e == if
                        e Entry.flags@ 16 band if e pure-check-asm else e pure-check-word end
                    end
                end
                known-marks @ if e known-as-check end
            end
            1 i+!
        end
    end
end

# The lints on the definitions of the program's files: l2s's own, then the
# plugins.
[*] -> [*]
word run-lints
    lint-on @ lint-defs @ or 0 == if ret end
    lint-held list-make !
    lint-on @ if own-lints end
    lint-plugins
    lint-held @ lint-held 0 ! lint-tell
end

# Whether the name is read as a number or a text wherever it stands.
[*, name:ptr | n:int] -> [* | bool]
word reads-as-literal?
    let a n in
        n 0 == if 0 ret end
        a u8@ let c in
            c '"' == n 1 > and if 1 ret end
            c '\'' == n 2 > and and-if a n + 1 - u8@ '\'' == end if 1 ret end
            c '-' == n 1 > and if a 1 + u8@ c! end
            c '0' < c '9' > or if 0 ret end
        end
        tok @ tok-len @ let ta tn in
            tok a ! tok-len n !
            parse-number? nip parse-float nip or
            tok ta ! tok-len tn !
        end
    end
end

# A word named so is never called.
[* | entry:Entry] -> [*]
word lint-literal-name
    dup lw-rec let e:Entry r:Def in
        e.name@ e.name_len@ reads-as-literal? not if ret end
        ct-tb-n @ let s in
            "'" tb-append e.name@ e.name_len@ tb-append "' is read as " tb-append
            e.name@ u8@ dup '"' == if drop "a text" else '\'' == if "a character" else "a number" end end tb-append
            " wherever it stands: nothing can use what is named so" tb-append
            "suspicious" s tb-take str-text r.file@ r.line@ r lw-col e.name_len@ lint-report
        end
    end
end

# The ones that are l2s's own.
[*] -> [*]
word own-lints
    0
    let i in
        while i nwords @ < do
            dict i Entry.[]
            let e in
                e Entry.before@ 0 == if
                    lint-on @ 1024 band and-if e lw-rec Def.file@ dup if own-file? end end if e lint-literal-name end
                    e Entry.name@ e Entry.name_len@ find-name
                    let s in
                        s and-if s lint-own? end if s lint-word end
                    end
                end
            end
            1 i+!
        end
    end
end

# ---- A pointer read beside its own test (null-read)
#
# `p 0 != p Node.next@ 0 != and` reads p when it is 0 too: `and` and `or` run
# both their sides.  Found in the operations of the program's definitions: the
# two sides are followed back from the `and`, each a run of operations without a
# branch that leaves one cell and takes none.

# The cells the operation takes and leaves (in -1: not known).
[* | op:LogOp] -> [*, in:int | out:int]
word nr-effect
    let o:LogOp in
        o.kind@
        match
            [1] => 0 1 [16] => 0 1 [12] => 0 1 [2] => 0 2
            [3] =>
                o.a@ o.n@ let a n in
                    a u8@ '_' == if n 8 > and-if a 8 "__local_" s= end if 0 1 else -1 0 end ret end
                    a u8@ '`' == if -1 0 ret end
                    a n fx-effect-of let k net needs taint in
                        k 1 == needs 0 >= and if needs needs net + else -1 0 end
                    end
                end
            [_] => -1 0
        end
    end
end

# The first operation of the side that ends with last (0: it is no such run);
# it may begin with a `dup` (or, with copy, an `over`) of a cell it leaves alone.
[*, lo:LogOp, last:LogOp | copy:bool] -> [* | first:LogOp]
word nr-start
    let lo last copy in
        last 1 let o need in
            while o lo >= do
                need 1 == if
                    copy if o "over" kw-named? else o "dup" kw-named? end if o ret end
                end
                o nr-effect let in_ out in
                    in_ 0 < out need > or if 0 ret end
                    need out - in_ + need!
                end
                need 0 == if o ret end
                o LogOp.size - o!
            end
        end
        0
    end
end

# The word is a global of gvars.sl (see sw-global).
[*, addr:ptr | n:int] -> [* | bool]
word nr-global?
    2dup find-name dup if Entry.flags@ 16 band end if "+!" sf-word? 0 != else 2drop 0 end
end

# The variable read there: a let name or a global (its name in the operations,
# 0 0 0: it is none), in how many operations.  A copy of the cell below both
# sides is the variable "".
[*, op:LogOp | hi:LogOp] -> [*, name:ptr, name_n:int | ops:int]
word nr-value
    let o:LogOp hi in
        o.kind@ 3 != if 0 0 0 ret end
        o "dup" kw-named? o "over" kw-named? or if "" 1 ret end
        o.a@ o.n@ let a n in
            n 8 > and-if a 8 "__local_" s= end
            or-if a n nr-global? end if
                o hi < if o LogOp.size + "@" kw-named? if a n 2 ret end end
                0 0 0 ret
            end
            n 1 > if a n sw-global if a n 1 - 1 ret end end
        end
        0 0 0
    end
end

# The side tests the variable: it is `v`, `v 0 !=` (for an `or`: `v 0 ==`,
# `v not`), or several with the same `and` or `or`.
[*, lo:LogOp, hi:LogOp, a:ptr, n:int | or:bool] -> [* | bool]
word nr-tests?
    let lo hi a n isor in
        hi isor if "or" else "and" end kw-named? if
            lo hi LogOp.size - 0 nr-start let b in
                b lo <= if 0 ret end
                b hi LogOp.size - a n isor nr-tests? if 1 ret end
                lo b LogOp.size - 0 nr-start let c in
                    c 0 == if 0 ret end
                    c b LogOp.size - a n isor nr-tests? ret
                end
            end
        end
        lo hi nr-value let va vn k in
            k 0 == if 0 ret end
            va vn a n s= not if 0 ret end
            lo k LogOp.size * + let o:LogOp in
                hi o - LogOp.size / 1 + match
                    [0] => isor not
                    [1] => isor and-if o "not" kw-named? end
                    [2] =>
                        o.kind@ 1 == o.a@ 0 == and and-if hi isor if "==" else "!=" end kw-named? end
                    [_] => 0
                end
            end
        end
    end
end

# The operations read memory at the address before them: a field or `@` and the
# like, also some bytes after it (`8 + @`).
[*, op:LogOp | hi:LogOp] -> [* | bool]
word nr-reads?
    let o:LogOp hi in
        while o hi <= do
            o.kind@ 1 == if
                o hi < and-if o LogOp.size + "+" kw-named? end not if 0 ret end
                LogOp.size 2 * o+!
            elif o.kind@ 3 == if
                o.a@ o.n@ let a n in
                    a n match
                        ["@" | "u8@" | "i8@" | "u16@" | "i16@" | "u32@" | "i32@" | "f32@"] => 1 ret
                        [_] =>
                    end
                    a n sw-read dup SW-GET == over SW-ELEM-GET == or if drop 1 ret end
                    # (a field's address: what follows may read there)
                    SW-ADDR == not if 0 ret end
                    LogOp.size o+!
                end
            else 0 ret end
        end
        0
    end
end

# The first operation of one side (r) that has a variable the other (t) tests,
# and is read through (0: none).
[*, tlo:LogOp, thi:LogOp, rlo:LogOp, rhi:LogOp | or:bool] -> [* | op:LogOp]
word nr-pair
    let tlo thi rlo rhi isor in
        rlo let o:LogOp in
            while o rhi <= do
                o rhi nr-value let a n k in
                    k if
                        o k LogOp.size * + rhi nr-reads? if tlo thi a n isor nr-tests? if o ret end end
                    end
                end
                LogOp.size o+!
            end
        end
        0
    end
end

# Its token in the source.
[* | op:LogOp] -> [*, addr:ptr | n:int]
word nr-token
    let o:LogOp in o.file@ o.line@ o.col@ place-token end
end

# a stands before b in the source, in the same file.
[*, a:LogOp | b:LogOp] -> [* | bool]
word nr-before?
    let a:LogOp b:LogOp in
        a.file@ b.file@ != if 0 ret end
        a.line@ b.line@ != if a.line@ b.line@ < ret end
        a.col@ b.col@ <
    end
end

# The fix: `A B and` as `A and-if B end`.  Certain when B's cell is a flag or
# is only tested: `and` makes a 1 of any other.
[*, lo:LogOp, a-last:LogOp, b-first:LogOp, op:LogOp, end:LogOp | or:bool] -> [*]
word nr-fix
    let lo al:LogOp bf o:LogOp last isor in
        # (what the operations are not written as: a macro's text)
        al bf nr-before? bf o nr-before? and not if ret end
        o nr-token isor if "or" else "and" end s= not if ret end
        al nr-token let ta tn in
            tn 0 == if ret end
            al.kind@ 3 == if
                al.n@ tn == and-if ta tn al.a@ tn s= end
                # (a let name's `@`, a field's by its name)
                al "@" kw-named? al.n@ 1 > and-if al.a@ al.n@ + 1 - u8@ '@' == end or or
                not if ret end
            end
            al.line@ al.col@ ta tn cp-count + 0 isor if " or-if" else " and-if" end fix+
            o LogOp.size - nr-flag? o last < and-if o LogOp.size + dup LogOp.kind@ 4 == swap nr-flag-in? or end or
            let sure in
                sure not if fix-guess! end
                o.line@ o.col@ isor if 2 else 3 end "end" sure fix-as+
                "and-if" fx-entry 0 == if
                    o.file@ file-abs-path str-text import-place 1 0 "import lang/short_circuit.sl\n" sure fix-as+
                end
            end
        end
    end
end

# It leaves 0 or 1.
[* | op:LogOp] -> [* | bool]
word nr-flag?
    let o:LogOp in
        o.kind@ 3 != if 0 ret end
        o.a@ o.n@ match
            ["=="] => 1 ["!="] => 1 ["<"] => 1 [">"] => 1 ["<="] => 1 [">="] => 1
            ["and"] => 1 ["or"] => 1 ["not"] => 1 [_] => 0
        end
    end
end

# It takes any cell but 0 as a 1.
[* | op:LogOp] -> [* | bool]
word nr-flag-in?
    let o in o "not" kw-named? o "and" kw-named? or o "or" kw-named? or end
end

# The `and` or `or` at op, of a definition whose operations are lo to last.
[*, lo:LogOp, op:LogOp | last:LogOp] -> [*]
word nr-check
    let lo o:LogOp last in
        o.n@ 2 == let isor in
            o LogOp.size - let bl in
                # (the least a read takes: two operations)
                bl lo <= if ret end
                lo bl 1 nr-start let bf in
                    bf 0 == bf lo <= or if ret end
                    bf LogOp.size - let al in
                        lo al 0 nr-start let af in
                            af 0 == if ret end
                            af al bf bl isor nr-pair let r:LogOp in
                                r if
                                    r "over" kw-named? not if lo al bf o last isor nr-fix end
                                    0
                                else
                                    # (the other way round: read first, tested then)
                                    af "dup" kw-named? if ret end
                                    bf bl af al isor nr-pair r!
                                    r 0 == if ret end
                                    1
                                end
                                let late in r isor late nr-tell end
                            end
                        end
                    end
                end
            end
        end
    end
end

[*, read:LogOp, or:bool | late:bool] -> [*]
word nr-tell
    let r isor late in
        r nr-token let ta tn in
            ct-tb-n @ lint-s swap !
            r "over" kw-named? r "dup" kw-named? or if "the pointer" tb-append
            else
                # (the variable of `p.next@`, of `head@`)
                0 let k in
                    while k tn < and-if ta k + u8@ dup '.' != swap '@' != and end do 1 k+! end
                    '`' tb-byte ta k tb-append '`' tb-byte
                end
            end
            " is read here also when it is 0: `" tb-append
            isor if "or" else "and" end tb-append "` runs both its sides. " tb-append
            late if "Test it first: " tb-append end
            isor if "`A or-if B end` runs B only when A is 0" else "`A and-if B end` runs B only when A is not 0" end tb-append
            " (short_circuit.sl)" tb-append
            "null-read" r ta tn cp-count lint-at-op
        end
    end
end
