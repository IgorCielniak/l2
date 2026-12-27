# Stepping through compile-time code (--ct-control IN,OUT).  tools/l2db_ct.sl
# is the debugger people use (l2 db --ct, lev's :debug --ct): it starts l2s
# with this option and speaks to it on two descriptors.  Here is only what it
# cannot do itself: stop, tell where, and go on.
#
# A line each way.  To l2s:
#   go run|start|step|next|finish|stepi   go on: to a breakpoint, the first
#                                   line the source file named runs, the next line,
#                                   the next line not in a word called, until
#                                   the word returns, the next token
#   break N NAME                    a breakpoint: the word or macro NAME
#   break N FILE:LINE               ... or compile-time code at the line
#   delete N
#   errors 0|1                      stop where an error is raised (1 at first)
#   eval FRAME EXPR                 what EXPR leaves, in the frame FRAME
#   pause                           stop where it is (while it runs)
# From l2s, JSON:
#   {"stop": STATE}                 after a go; STATE: see cd-state
#   {"value": TEXT} {"error": TEXT} after an eval
# l2s waits for a first go before it compiles.  A closed descriptor ends it.
#
# The code it runs is operations (ct-run-ops).  Without the option they are
# as they always are and nothing here runs.  With it each token of a body is
# noted as it is compiled (a CdPoint) and, the body done, its first operation
# replaced by one that calls cd-at (43); what stood there is after the body's
# code, with a jump back.  So the operations keep their places, and the loop
# that runs them has nothing to ask.
#
# A macro of text runs no code: the parser reads its expansion.  It is
# stepped through token by token as it is read (cd-expanded, cd-token), its
# lines those of its definition.

# A token of a body: where it is, what the code after it sees.
struct CdPoint
    field op ptr            # its first operation, as the body was compiled
    field owner CtBody*     # the body
    field to int            # where that operation is now
    field file File*
    field line int
    field from int          # its breakpoints are those from this line to its own
    field col int
    field first int         # it starts its line in the body (1), the body (2)
    field last int          # it returns
    field scope CdScope*    # the names it sees
end

# The names at a token: locals (CtLocal, then their flags), loops (CtLoop).
struct CdScope
    field locals int
    field loops int
    field depth int         # the with blocks open
    field nst int           # let-nst
    field rows CtLocal 1
end

# Where a compile-time word running is, by its place in ct-cstack.
struct CdFrame
    field entry Entry*
    field point CdPoint*
    field fp ptr            # its locals, and the return stack
    field rp ptr
end

struct CdBreak
    field num int           # 0: deleted
    field name ptr          # the word, or the file
    field name_len int
    field line int          # 0: a word
end

global cd-on        # --ct-control: what the debugger wants, else 0
global cd-in        # the descriptors
global cd-out
global cd-pid       # l2s's process (a child of it does not stop)
global cd-ibuf      # what came on IN, not yet a line taken
global cd-ibuf-n
global cd-points    # CdPoint records
global cd-npoints
global cd-frames    # CdFrame records, by the depth of ct-cstack
global cd-breaks    # CdBreak records
global cd-nbreaks
global cd-mode      # how it goes on: 0 run, 1 step, 2 next, 3 finish, 4 stepi, 5 to pause, 6 start
global cd-depth     # the words running at the last stop (0: in a text macro)
global cd-macro     # the expansion being read there, when it was in one (InputFrame)
global cd-hook      # ... or in a token hook
global cd-at-end    # ... or whether the outermost word was about to return
global cd-errors    # it stops at errors
global cd-ticks     # points passed since IN was looked at
global cd-scope-last
global cd-xm-line   # the line of the text macro's token read last, and the
global cd-xm-depth  # expansions it is in
global cd-xm-tok    # its first token was told already

const CD_LINE 16384
const CD_VALUE 400          # a value's text is cut there
const CD_TEXT 8000          # and the text emitted and read next

# ---- The option

#cd-option [*, addr:ptr | n:int] -> [* | ok:flag]
# --ct-control's value, "IN,OUT".
word cd-option
    let a n in
        0 0 0
        let i c v in
            while i n < do
                a i + u8@
                let ch in
                    ch ',' == c 0 == and if v cd-in! 0 v! 1 c!
                    elif ch '0' >= ch '9' <= and if v 10 * ch '0' - + v!
                    else 0 ret end
                end
                i 1 + i!
            end
            c 0 == if 0 ret end
            v cd-out!
        end
    end
    CD_LINE halloc cd-ibuf! 0 cd-ibuf-n!
    "cd-points" grow-table cd-points!
    "cd-frames" grow-table cd-frames!
    "cd-breaks" grow-table cd-breaks!
    # (compile-time code's own processes do not get them)
    cd-in @ 2 1 syscall.fcntl drop cd-out @ 2 1 syscall.fcntl drop
    syscall.getpid cd-pid!
    1 cd-errors! 1 cd-on!
    1
end

# ---- What it says and is told

#cd-send [* | start] -> [*]
# The line of JSON made in the text buffer from start.
word cd-send
    let s in
        '\n' tb-byte
        s tb-take str-text
        let a n in
            while n 0 > do
                cd-out @ a n syscall.write
                let k in
                    k 0 <= if 1 l2s-quit end
                    a k + a! n k - n!
                end
            end
        end
    end
end

#cd-read [*] -> [*]
# More of IN (its end: the debugger is gone).
word cd-read
    cd-ibuf-n @ CD_LINE >= if 1 l2s-quit end
    cd-in @ cd-ibuf @ cd-ibuf-n @ + CD_LINE cd-ibuf-n @ - syscall.read
    dup -4 == if drop ret end
    dup 0 <= if drop 1 l2s-quit end
    cd-ibuf-n @ + cd-ibuf-n!
end

#cd-line [*] -> [*, addr:ptr, n:int | found:flag]
# The next whole line (a new string).
word cd-line
    0
    let k in
        while k cd-ibuf-n @ < if cd-ibuf @ k + u8@ '\n' != else 0 end do k 1 + k! end
        k cd-ibuf-n @ >= if 0 0 0 ret end
        k 1 + halloc
        let a in
            a cd-ibuf @ k memmove
            cd-ibuf @ cd-ibuf @ k + 1 + cd-ibuf-n @ k - 1 - memmove
            cd-ibuf-n @ k - 1 - cd-ibuf-n!
            a k 1
        end
    end
end

#cd-number [*, addr:ptr | n:int] -> [*, addr':ptr, n':int | v:int]
# A number and the space after it.
word cd-number
    0
    let a n v in
        while n 0 > if a u8@ '0' >= a u8@ '9' <= and else 0 end do
            v 10 * a u8@ '0' - + v! a 1 + a! n 1 - n!
        end
        n 0 > if a 1 + a! n 1 - n! end
        a n v
    end
end

#cd-break-add [*, addr:ptr | n:int] -> [*]
# break's "N NAME" or "N FILE:LINE".
word cd-break-add
    cd-number
    let a n num in
        # (kept: the line is given back)
        n 1 + halloc dup a n memmove a!
        n
        let c in
            while c 0 > if a c + 1 - u8@ dup '0' >= swap '9' <= and else 0 end do c 1 - c! end
            cd-breaks @ cd-nbreaks @ CdBreak.[]
            let b:CdBreak in
                num b.num!
                # (NAME:3 is a line of the file NAME)
                c 1 > c n < and if a c + 1 - u8@ ':' == else 0 end if
                    a b.name! c 1 - b.name_len!
                    a c + n c - cd-number b.line! 2drop
                else
                    a b.name! n b.name_len! 0 b.line!
                end
            end
            cd-nbreaks 1 +!
        end
    end
end

#cd-mode-of [*, addr:ptr | n:int] -> [* | mode:int]
word cd-mode-of
    let a n in
        a n "step" s= if 1 ret end
        a n "next" s= if 2 ret end
        a n "finish" s= if 3 ret end
        a n "stepi" s= if 4 ret end
        a n "start" s= if 6 ret end
        0
    end
end

#cd-command [*, addr:ptr, n:int | stopped:flag] -> [* | go:flag]
# A line: whether the compile goes on.
word cd-command
    0
    let a n stopped k in
        while k n < if a k + u8@ ' ' != else 0 end do k 1 + k! end
        a k 1 + + n k - 1 - 0 max
        let b m in
            a k "go" s= if
                stopped if
                    b m cd-mode-of
                    # (at the end already: the next compile-time code)
                    dup 3 == cd-at-end @ and if drop 2 end cd-mode!
                end
                1 ret
            end
            a k "break" s= if b m cd-break-add 0 ret end
            a k "delete" s= if
                b m cd-number nip nip
                let num in
                    cd-nbreaks @ for i in
                        cd-breaks @ i CdBreak.[] let r:CdBreak in r.num@ num == if 0 r.num! end end
                    end
                end
                0 ret
            end
            a k "errors" s= if b m cd-number cd-errors! 2drop 0 ret end
            a k "eval" s= stopped and if b m cd-number cd-eval 0 ret end
            a k "pause" s= stopped not and if 5 cd-mode! end
            0
        end
    end
end

#cd-wait [*] -> [*]
# The commands until a go.
word cd-wait
    begin
        cd-line if
            over >r 1 cd-command r> hfree if ret end
        else 2drop cd-read end
    again
end

#cd-look [*] -> [*]
# The commands that came while it runs.
word cd-look
    8 halloc
    let p in
        begin
            # (first those that came with the go)
            begin cd-line not if 2drop break end over >r 0 cd-command drop r> hfree again
            p cd-in @ 1 32 shl bor !
            p 1 0 syscall.poll 0 <= if break end
            cd-read
        again
        p hfree
    end
end

# ---- Bodies

#cd-scope [*] -> [* | scope:CdScope]
# The names seen at the token being compiled (the record made last, when
# they are the same).
word cd-scope
    cg-nloc @ cg-locfloor @ - cli-n @ cli-floor @ -
    let nl nf in
        CdScope.rows.offset nl CtLocal.size 8 + * + nf CtLoop.size * + halloc
        let s:CdScope in
            nl s.locals! nf s.loops! cg-wdepth @ s.depth! let-nst @ s.nst!
            s.rows.addr
            let p in
                p cg-locs cg-locfloor @ CtLocal.[] nl CtLocal.size * memmove
                p nl CtLocal.size * + p!
                p cg-lflags cg-locfloor @ 8 * + nl 8 * memmove
                p nl 8 * + p!
                nf if p cli-stk @ cli-floor @ CtLoop.[] nf CtLoop.size * memmove end
                p nf CtLoop.size * +
                s -
                let n in
                    cd-scope-last @
                    let o:CdScope in
                        o if o.locals@ nl == o.loops@ nf == and else 0 end if
                            o n s n s= if s hfree o ret end
                        end
                    end
                end
            end
            s dup cd-scope-last!
        end
    end
end

#cd-place [*, tok:ptr, file:File | line:int] -> [*, file:File, line:int | col:int]
# Where the text at tok was written: through the expansions it came from
# (else the file and line given).
word cd-place
    let t f:File ln in
        f if t f.start@ >= t f.end@ < and else 0 end not if
            t addr-place
            let g:File p in g if g g p file-line-of p col-of ret end end
        end
        f ln t col-of
    end
end

#cd-point [*] -> [*]
# A token of the body being compiled is read: the operation to come is its
# first.
word cd-point
    tok @ file @ tok-line @ cd-place cd-scope
    let f ln c sc in
        cd-points @ cd-npoints @ CdPoint.[]
        let p:CdPoint in
            cg-base @ cg-n @ CgOp.[] p.op! ct-cur-rec @ p.owner!
            f p.file! ln p.line! c p.col! 0 p.first! 0 p.last! 0 p.to! sc p.scope!
        end
        cd-npoints 1 +!
    end
end

#cd-points-of [*, rec:CtBody, base:ptr, from:int | count:int] -> [* | room:int]
# The points of the body compiled last (those from from on whose owner it
# is): each one's operation as its number (to), what replacing them takes.
# One that no operation came of is dropped (its owner 0).
word cd-points-of
    0 0 0
    let r b from count room prev:CdPoint line:CdPoint in
        cd-npoints @ from - for i in
            cd-points @ from i + CdPoint.[]
            let p:CdPoint in
                p.owner@ r == if
                    p.op@ b - CgOp.size / p.to!
                    p.to@ count >= if 0 p.owner! else
                        prev if prev.to@ p.to@ == else 0 end if
                            0 prev.owner!
                            # (the line starts here then)
                            prev line == if 0 line! end
                        end
                        p prev!
                    end
                end
            end
        end
        0 prev!
        cd-npoints @ from - for i in
            cd-points @ from i + CdPoint.[]
            let p:CdPoint in
                p.owner@ r == if
                    p.line@ p.from!
                    # (a line with nothing to stop at: the next one that has)
                    prev 0 == if
                        3 p.first!
                        r CtBody.file@ p.file@ == if r CtBody.line@ p.line@ min p.from! end
                    elif prev.line@ p.line@ != prev.file@ p.file@ != or if
                        1 p.first!
                        prev.file@ p.file@ == if prev.line@ 1 + p.line@ min p.from! end
                    end
                    p prev!
                    b p.to@ CgOp.[]
                    let o:CgOp in
                        o.op@ 7 == if 1 p.last! end
                        room o.op@ 11 == if o.arg@ 2 + else 3 end + room!
                    end
                end
            end
        end
        room
    end
end

#cd-compile [* | rec:CtBody] -> [* | code]
# ct-compile, the body's code with the points in it.
word cd-compile
    cg-base @ cg-n @ CgOp.[] cd-npoints @
    let r b from in
        r ct-compile
        dup CgCode.count@
        let c:CgCode n in
            r c.ops.addr drop b from n cd-points-of
            n + CgOp.size * CgCode.ops.offset + ct-alloc
            let d:CgCode in
                c.cells@ d.cells! n d.count!
                c.ops.addr d.ops.addr n CgOp.size * copy-bytes
                n
                let to in
                    cd-npoints @ from - for i in
                        cd-points @ from i + CdPoint.[]
                        let p:CdPoint in
                            p.owner@ r == if c d p from i + to cd-replace to! end
                        end
                    end
                end
                d
            end
        end
    end
end

#cd-replace [*, code:CgCode, new:CgCode, point:CdPoint, index:int | to:int] -> [* | to':int]
# The point's operation at to in the new code, a jump back after it, and
# the point in its place.
word cd-replace
    let c:CgCode d:CgCode p:CdPoint i to in
        p.to@
        let k in
            1
            let n in
                # (a quotation has its parts after it; a match in the REPL
                # looks at the operation after it)
                k c.ops[] CgOp.op@
                dup 11 == if k c.ops[] CgOp.arg@ 1 + n! end
                37 == if k 1 + c.ops[] CgOp.op@ 38 == if 2 n! end end
                n for j in
                    k j + c.ops[] to j + d.ops[] CgOp.size copy-bytes
                end
                to n + d.ops[] let o:CgOp in 5 o.op! k n + o.arg! end
                k d.ops[] let o:CgOp in 43 o.op! i o.arg! end
                to p.to!
                to n + 1 +
            end
        end
    end
end

# ---- Where it stops

#cd-frame [* | depth:int] -> [* | frame:CdFrame]
word cd-frame cd-frames @ swap CdFrame.[] end

#cd-text-end? [*, addr:ptr, n:int, tail | tail_n] -> [* | flag:flag]
# The path ends with the one given, a whole name.
word cd-text-end?
    let a n b m in
        n m < if 0 ret end
        a n m - + m b m s= not if 0 ret end
        n m == if 1 ret end
        a n m - 1 - + u8@ '/' ==
    end
end

#cd-break-at [*, file:File, from:int, line:int, name:ptr | name_len:int] -> [* | num:int]
# The breakpoint on the word or on a line from from to line (0: none):
# line 0, none of lines; name_len 0, none of words.
word cd-break-at
    let f from ln a n in
        cd-nbreaks @ for i in
            cd-breaks @ i CdBreak.[]
            let b:CdBreak in
                b.num@ if
                    b.line@ if
                        b.line@ ln <= b.line@ from >= and if
                            f file-abs-path str-text b.name@ b.name_len@ cd-text-end? if b.num@ ret end
                        end
                    elif n if
                        a n b.name@ b.name_len@ s= if b.num@ ret end
                    end
                end
            end
        end
        0
    end
end

#cd-at [*, fp:ptr | point:int] -> [* | ip:int]
# Compile-time code is at a point of its body: the operation that goes on.
word cd-at
    cd-points @ swap CdPoint.[] cs-n @ cd-frame
    let fp p:CdPoint r:CdFrame in
        cs-n @ if cs-n @ 1 - 8 * ct-cstack + @ else 0 end r.entry!
        p r.point! fp r.fp! ct-rp @ r.rp!
        cd-on @ if
            cd-ticks 1 +! cd-ticks @ 1023 band 0 == if cd-look end
            cd-nbreaks @ p.first@ 0 != and if
                r.entry@
                let e:Entry in
                    p.file@ p.from@ p.line@
                    p.first@ 2 band e 0 != and if e.name@ e.name_len@ fx-source-name else 0 0 end
                    cd-break-at
                end
            else 0 end
            let num in
                num if "breakpoint" num cd-stop
                elif cd-mode @ if
                    cd-mode @ 5 == if "pause" 0 cd-stop
                    elif p cd-steps? if "step" 0 cd-stop end
                end
            end
        end
        p.to@
    end
end

#cd-steps? [* | point:CdPoint] -> [* | flag:flag]
# The step asked for ends at the point.
word cd-steps?
    # (a token hook runs for every token the parser reads: stepped through
    # only from a stop in one, as a breakpoint's)
    hk-name @ 0 != cd-hook @ 0 == and cd-mode @ 5 != and if drop 0 ret end
    let p:CdPoint in
        cs-n @ cd-depth @
        let n d in
            cd-mode @ match
                [1] => p.first@ 0 !=
                [2] => cd-macro @ if 0 else n d == p.first@ 0 != and end
                    # (the outermost: where it returns)
                [3] => cd-macro @ if 0 else n d == p.last@ and n cd-outer == and end
                [6] => p.first@ 0 != if cd-main? else 0 end ret
                [_] => 1
            end
            cd-left? or
        end
    end
end

#cd-main? [*] -> [* | flag:flag]
# What runs was started from the source file named.
word cd-main?
    0 cd-user-token dup if addr-file end dup 0 != swap main-file @ == and
end

#cd-left? [*] -> [* | flag:flag]
# The word or the expansion stopped in last is done.
word cd-left?
    cd-macro @ 0 == if cs-n @ cd-depth @ < ret end
    mdepth @
    let m in
        while m 47 shr 0 > do
            m 0x7fffffffffff band
            let f:InputFrame in
                f cd-macro @ == if 0 ret end
                f.depth@ m!
            end
        end
    end
    1
end

#cd-outer [*] -> [* | depth:int]
# The depth of the outermost compile-time word running.
word cd-outer
    1
    let k in
        while k cs-n @ < if k cd-frame CdFrame.entry@ k 1 - 8 * ct-cstack + @ != else 0 end do k 1 + k! end
        k
    end
end

#cd-expansions [*] -> [*, macros:int | inner:InputFrame]
# How many expansions the parser is reading, and the innermost.
word cd-expansions
    mdepth @ 0 0
    let m n in0 in
        while m 47 shr 0 > do
            m 0x7fffffffffff band
            let f:InputFrame in
                f.macro@ if n 0 == if f in0! end n 1 + n! end
                f.depth@ m!
            end
        end
        n in0
    end
end

#cd-expanded [* | entry:Entry] -> [*]
# A macro of text was expanded: its text is what the parser reads next.
word cd-expanded
    cd-expansions drop
    let e:Entry n in
        e.body@ dup cd-blanks-at + 0 1 cd-place drop
        let f ln in
            ln cd-xm-line! n cd-xm-depth! cur @ cd-xm-tok!
            f if f e.body@ 0 1 cd-place drop nip ln else 0 0 0 end e.name@ e.name_len@ fx-source-name cd-break-at
            let num in
                num if "breakpoint" num cd-stop-text ret end
                cd-mode @ match [2] => cd-left? [3] => cd-left? [6] => cd-main? [_] => cd-mode @ end if "step" 0 cd-stop-text end
            end
        end
    end
end

#cd-token [*] -> [*]
# The parser compiles a token: one of a text macro's expansion?
word cd-token
    mdepth @ 47 shr 0 == if ret end
    cd-mode @ cd-nbreaks @ or 0 == if ret end
    cd-expansions
    let n f:InputFrame in
        f 0 == if ret end
        f.macro@ Entry.kind@ 5 != if ret end
        f.macro@ tok @ cd-macro-at 0 0 cd-place drop
        let g ln in
            ln cd-xm-line @ != n cd-xm-depth @ != or
            # (its first token: stopped at as it was expanded)
            cd-xm-tok @ dup 0 != swap tok @ xr-find dup if Region.start@ else drop 0 end == and
            # (its breakpoints: from the line after the last token's)
            n cd-xm-depth @ == ln cd-xm-line @ > and if cd-xm-line @ 1 + else ln end
            let new told from in
                ln cd-xm-line! n cd-xm-depth! 0 cd-xm-tok!
                told if ret end
                new if g from ln 0 0 cd-break-at else 0 end
                let num in
                    num if "breakpoint" num cd-stop-text ret end
                end
                cd-mode @ match
                    [0] => 0
                    [1] => new
                    [2] => cd-left? f cd-macro @ == new and or
                    [3] => cd-left?
                    [6] => 0
                    [_] => 1
                end
                if cd-mode @ 5 == if "pause" else "step" end 0 cd-stop-text end
            end
        end
    end
end

#cd-error [*, msg:ptr, msg_len:int, extra:ptr, extra_len:int, file:File | line:int] -> [*]
# An error raised, nothing unwound yet: a stop when compile-time code runs.
word cd-error
    let a n xa xn f ln in
        cd-errors @ cs-n @ 0 != and ct-target @ 0 == and not if ret end
        syscall.getpid cd-pid @ != if ret end
        ct-tb-n @
        let s in
            "{\"stop\":{\"reason\":\"error\",\"error\":{\"text\":" tb-append
            ct-tb-n @
            let t in
                a n tb-append xn 0 > if ": " tb-append xa xn tb-append end
                t tb-json-made
            end
            f if ",\"file\":" tb-append f file-abs-path str-text tb-json ",\"line\":" tb-append ln tb-dec end
            "}" tb-append
            s 0 cd-stopped
        end
    end
end

#cd-macro-at [*, entry:Entry | tok:ptr] -> [* | addr:ptr]
# Where in the text macro's definition the token of its expansion comes
# from: an argument's, the $NAME that gave it.
word cd-macro-at
    dup xr-find dup if Region.start@ else drop dup end
    let e:Entry t start in
        t
        let p in
            while p start >= do
                p xm-step if
                    let q in
                        q e.body@ >= q e.body@ e.body_n@ + < and if
                            p t == if q ret end
                            q 1 + dup cd-blanks-at + ret
                        end
                    end
                else drop end
                p 1 - p!
            end
        end
        e.body@ dup cd-blanks-at +
    end
end

#cd-stop [*, reason:ptr, len:int | num:int] -> [*]
# Stopped at a point, for the breakpoint num (or 0).
word cd-stop 0 cd-stop-in end

#cd-stop-text [*, reason:ptr, len:int | num:int] -> [*]
# Stopped in a text macro's expansion.
word cd-stop-text 1 cd-stop-in end

word cd-stop-in
    let a n num text in
        syscall.getpid cd-pid @ != if ret end
        ct-tb-n @
        let s in
            "{\"stop\":{\"reason\":" tb-append a n tb-json
            num if ",\"breakpoint\":" tb-append num tb-dec end
            text if 0 else cs-n @ cd-frame CdFrame.point@ CdPoint.last@ cs-n @ cd-outer == and end cd-at-end!
            s text cd-stopped
        end
    end
end

#cd-stopped [*, start:int | text:flag] -> [*]
# The state after what says why, sent; then the commands until a go.
word cd-stopped
    let s text in
        hk-name @ cd-hook!
        text if 0 cd-expansions nip else cs-n @ 0 end cd-macro! cd-depth!
        text cd-state "}}" tb-append
        s cd-send
        cd-wait
    end
end

# ---- What it shows

#cd-cut? [*, start:int | room:int] -> [* | flag:flag]
# The text made from start is as long as it may be (then "..." ends it).
word cd-cut? let s room in ct-tb-n @ s - room > end end

#cd-quoted [*, addr:ptr, n:int | quote:int] -> [*]
# The text on a line, in quotes.
word cd-quoted
    let a n q in
        q tb-byte
        n CD_VALUE min for i in
            a i + u8@
            let c in
                c '\n' == if "\\n" tb-append
                elif c '\t' == if "\\t" tb-append
                elif c 32 < if "\\x" tb-append "0123456789abcdef" drop dup c 4 shr + u8@ tb-byte c 15 band + u8@ tb-byte
                elif c q == c '\\' == or q '`' != and if '\\' tb-byte c tb-byte
                else c tb-byte end
            end
        end
        n CD_VALUE > if "..." tb-append end
        q tb-byte
    end
end

#cd-value [*, kind:int, payload:any, start:int | depth:int] -> [*]
# A value as it reads in the source: 5, "text", [1, 2], {"a": 1},
# token NAME, `syntax`, nil; the text cut past CD_VALUE from start.
word cd-value
    let k v s d in
        k 0 == if v tb-dec ret end
        k 1 == if v str-text '"' cd-quoted ret end
        k 2 == if
            '[' tb-byte
            v List.count@ for i in
                i if ", " tb-append end
                s CD_VALUE cd-cut? d 6 > or if "..." tb-append break end
                v List.items@ i Value.[] val@ s d 1 + cd-value
            end
            ']' tb-byte ret
        end
        k 3 == if
            "token " tb-append v TokenValue.text@ str-text '`' cd-quoted
            v TokenValue.line@ 0 > d 0 == and if
                " at " tb-append
                v TokenValue.file@ dup if file-abs-path str-text cd-base tb-append ':' tb-byte else drop end
                v TokenValue.line@ tb-dec
            end
            ret
        end
        k 4 == if v str-text '`' cd-quoted ret end
        k 5 == if "a source cursor" tb-append ret end
        k 6 == if "-> " tb-append v val@ s d 1 + d 6 > if 2drop 2drop "..." tb-append else cd-value end ret end
        k 7 == if "nil" tb-append ret end
        k 8 == if
            '{' tb-byte
            v Map.keys@ List.count@ for i in
                i if ", " tb-append end
                s CD_VALUE cd-cut? d 6 > or if "..." tb-append break end
                v Map.keys@ i list-at val@ s d 1 + cd-value ": " tb-append
                v Map.vals@ i list-at val@ s d 1 + cd-value
            end
            '}' tb-byte ret
        end
        k 11 == if "definition " tb-append v Entry.name@ v Entry.name_len@ fx-source-name tb-append ret end
        k 9 == if "a rewrite's handle " tb-append v tb-dec ret end
        k 10 == if "a token hook's handle " tb-append v tb-dec ret end
        k kind-text tb-append
    end
end

#cd-base [*, path:ptr | n:int] -> [*, name:ptr | len:int]
word cd-base
    let a n in
        n
        let k in
            while k 0 > if a k + 1 - u8@ '/' != else 0 end do k 1 - k! end
            a k + n k -
        end
    end
end

#cd-value-json [*, kind:int | payload:any] -> [*]
# A value's text as a JSON string.
word cd-value-json
    ct-tb-n @
    let k v s in k v s 0 cd-value s tb-json-made end
end

#cd-cells [*, low:ptr | high:ptr] -> [*]
# A stack of values: how many, and the first 64 from the top.
word cd-cells
    let lo hi in
        hi lo - Value.size / 0 max
        let n in
            "{\"count\":" tb-append n tb-dec ",\"top\":[" tb-append
            n 64 min for i in
                i if ',' tb-byte end
                hi i 1 + Value.size * - val@ cd-value-json
            end
            "]}" tb-append
        end
    end
end

#cd-where [*, file:File, line:int | col:int] -> [*]
# ,"file":F,"line":L,"col":C
word cd-where
    let f ln c in
        f 0 == if ret end
        ",\"file\":" tb-append f file-abs-path str-text tb-json
        ",\"line\":" tb-append ln tb-dec ",\"col\":" tb-append c tb-dec
    end
end

#cd-at-json [* | addr:ptr] -> [*]
# cd-where of the place the text at addr came from.
word cd-at-json
    addr-place
    let f p in f if f f p file-line-of p col-of cd-where end end
end

#cd-local [*, name:ptr, len:int, kind:int, payload:any | many:flag] -> [* | 1]
# A local's {name, value}.
word cd-local
    let a n k v many in
        many if ',' tb-byte end
        "{\"name\":" tb-append a n tb-json ",\"value\":" tb-append k v cd-value-json '}' tb-byte
        1
    end
end

#cd-locals [* | frame:CdFrame] -> [*]
# The names the frame's code sees, the outermost block's first.
word cd-locals
    0
    let r:CdFrame many in
        r.point@ CdPoint.scope@ dup CdScope.rows.addr
        let s:CdScope rows in
            rows s.locals@ CtLocal.size 8 + * +
            let loops in
                s.loops@ for i in
                    loops i CtLoop.[]
                    let l:CtLoop in
                        l.name_len@ if
                            l.name@ l.name_len@ 0 r s.loops@ 1 - i - 2 * l.kept@ bor cd-loop-index many cd-local many!
                        end
                    end
                end
            end
            0 let skip in s.locals@ for i in
                rows i CtLocal.[] rows s.locals@ CtLocal.size * + i 8 * + @
                let l:CtLocal f in
                    # (a str's parts, the two after it, are in the str)
                    i skip >= if
                        f 2 band if i 3 + skip! end
                        many if ',' tb-byte end 1 many!
                        "{\"name\":" tb-append l.name@ l.name_len@ tb-json ",\"value\":" tb-append
                        r.fp@ l.slot@ Value.[]
                        let c in
                            f 2 band if c cd-str-json else c val@ cd-value-json end
                        end
                        '}' tb-byte
                    end
                end
            end end
        end
        r.entry@ many cd-args
    end
end

#cd-args [*, entry:Entry | many:flag] -> [*]
# A macro's arguments ($NAME), and the parts its match took.
word cd-args
    let e:Entry many in
        e 0 == if ret end
        e.flags@ 2 band ct-args @ 0 != and e.body_x@ 0 != and if
            e.body_x@ Names.count@ for i in
                e.body_x@ i Names.name[] dup Text.at@ swap Text.len@
                let a n in
                    ct-tb-n @
                    let s in '$' tb-byte a n tb-append s tb-take str-text end
                    ct-args @ i Value.[] val@ many cd-local many!
                end
            end
        end
    end
end

#cd-loop-index [*, frame:CdFrame | which:int] -> [* | index:int]
# A loop's index (which: op 32's argument), its frame's return stack put back
# for it.
word cd-loop-index
    ct-rp @
    let r:CdFrame w rp in
        ct-rp r.rp@ !
        w ct-loop-index-at cpop nip
        ct-rp rp !
    end
end

#cd-str-json [* | cell:ptr] -> [*]
# A str local (its address, then its length) as its text: read through the
# kernel, as the address may be none.
word cd-str-json
    dup val@ rot Value.size + val@
    let ka a kn n in
        ka 0 == kn 0 == and n 0 >= and if
            n CD_VALUE 1 + min 0 max
            let m in
                m 1 + halloc 32 halloc
                let b v in
                    v b ! v 8 + m ! v 16 + a ! v 24 + m !
                    syscall.getpid v 1 v 16 + 1 0 syscall.process_vm_readv m == m 0 == or if
                        ct-tb-n @
                        let s in b m '"' cd-quoted s tb-json-made end
                        b hfree v hfree ret
                    end
                    b hfree v hfree
                end
            end
        end
        ct-tb-n @
        let s in
            ka a s 0 cd-value ' ' tb-byte kn n s 0 cd-value
            s tb-json-made
        end
    end
end

#cd-frames-json [* | text:flag] -> [*]
# The words being run, innermost first: compile-time words, then the macros
# whose expansions are being read.
word cd-frames-json
    0
    let text many in
        text not if
            cs-n @ for i in
                cs-n @ i -
                let k in
                    k 1 - 8 * ct-cstack + @
                    let e:Entry in
                        # (a built-in's: its place only)
                        e 1 62 shl band 0 == e 0 != and if
                            many if ',' tb-byte end 1 many!
                            "{\"word\":" tb-append e.name@ e.name_len@ fx-source-name tb-json
                            k cd-frame
                            let r:CdFrame in
                                r.entry@ e == r.point@ 0 != and if
                                    r.point@ let p:CdPoint in p.file@ p.line@ p.col@ cd-where end
                                    ",\"locals\":[" tb-append r cd-locals ']' tb-byte
                                end
                            end
                            '}' tb-byte
                        end
                    end
                end
            end
        end
        # (the place in each: its token read, or the macro named there)
        mdepth @ tok @
        # (a stop at the expansion itself: its first token is not read yet)
        text cd-xm-tok @ 0 != and if drop cur @ dup cd-blanks-at + end
        let m at in
            while m 47 shr 0 > do
                m 0x7fffffffffff band
                let f:InputFrame in
                    f.macro@ if
                        f.macro@
                        let e:Entry in
                            many if ',' tb-byte end 1 many!
                            "{\"word\":" tb-append e.name@ e.name_len@ fx-source-name tb-json
                            e.kind@ 5 == if e at cd-macro-at else at end cd-at-json
                            ",\"macro\":true}" tb-append
                        end
                        f.mactok@ at!
                    end
                    f.depth@ m!
                end
            end
        end
    end
end

#cd-blanks-at [* | addr:ptr] -> [* | n:int]
# How many blanks are there.
word cd-blanks-at
    0
    let a n in
        while a n + u8@ dup 0 != swap c-space? and do n 1 + n! end
        n
    end
end

#cd-user-token [* | text:flag] -> [* | addr:ptr]
# The token of a source file the parser is at: the one read, or the one whose
# expansion it is in (text: at a text macro's, the macro's name).
word cd-user-token
    not if tok @ dup if addr-file else drop 0 end if tok @ ret end end
    pm-frame-macro nip dup if ret end drop
    tok @ dup if dup addr-place drop if ret end drop else drop end
    dsp @
end

#cd-line-json [*, addr:ptr | n:int] -> [*]
# A token's text, cut.
word cd-line-json
    let a n in a 0 == if 0 n! end a n 0 max CD_VALUE min tb-json end
end

#cd-emitted [*] -> [*]
# ,"emitted": what the word emitted that the parser has not read (its end,
# when it is long).
word cd-emitted
    ct-eb-n @ ct-eb-base @ - 0 max
    let n in
        n if
            ",\"emitted\":" tb-append
            ct-eb ct-eb-n @ + n CD_TEXT min - n CD_TEXT min tb-json
        end
    end
end

#cd-next [*] -> [*]
# ,"input": the text pushed in front of the file's that is still to be
# read, the first first.
word cd-next
    mdepth @ 47 shr 0 == if ret end
    ct-tb-n @
    let s in
        cur @ src-end @ mdepth @
        let c e m in
            while m 47 shr 0 > do
                s CD_TEXT cd-cut? not if
                    c e over - CD_TEXT min tb-append
                    c e < if 32 tb-byte end
                end
                m 0x7fffffffffff band
                let f:InputFrame in f.cur@ c! f.end@ e! f.depth@ m! end
            end
        end
        s tb-take
        let r in ",\"input\":" tb-append r str-text tb-json end
    end
end

#cd-state [* | text:flag] -> [*]
# The rest of a stop, after its reason:
#   frames    [{word, file, line, col, locals: [{name, value}], macro}],
#             innermost first
#   stack     {count, top: [text...]}, rstack: the same
#   source    {token, file, line, col}: the user's token the parser is at
#   reading   {token, file, line, col}: the token read last, when it is
#             of an expansion or of text compile-time code emitted
#   event     the event whose handler runs
#   emitted   what the running word emitted so far, input: what is read next
#             before the file goes on
#   expansion {text, at}: a text macro's, and where its token is
word cd-state
    let text in
        ",\"frames\":[" tb-append text cd-frames-json
        "],\"stack\":" tb-append ct-floor @ ct-sp @ cd-cells
        ",\"rstack\":" tb-append ct-rstack ct-rp @ cd-cells
        text cd-user-token
        let u in
            ",\"source\":{\"token\":" tb-append
            u tok @ == if tok @ tok-len @ elif u if u u cd-word-len else 0 0 end cd-line-json
            u if u cd-at-json end '}' tb-byte
            u tok @ != tok @ 0 != and if
                ",\"reading\":{\"token\":" tb-append tok @ tok-len @ cd-line-json tok @ cd-at-json '}' tb-byte
            end
        end
        ev-sb @ ev-cnn @ 0 != and if ",\"event\":" tb-append ev-cna @ ev-cnn @ tb-json end
        cd-emitted
        text if cd-expansion else cd-next end
    end
end

#cd-word-len [* | addr:ptr] -> [* | n:int]
word cd-word-len
    0
    let a n in
        while a n + u8@ dup 0 != swap c-space? not and do n 1 + n! end
        n
    end
end

#cd-expansion [*] -> [*]
# ,"expansion": the whole text of the one being read.
word cd-expansion
    cd-xm-tok @ if cur @ else tok @ end
    dup xr-find
    let t r:Region in
        r 0 == if ret end
        ",\"expansion\":{\"text\":" tb-append r.start@ r.end@ over - CD_TEXT min tb-json
        ",\"at\":" tb-append t r.start@ - tb-dec ",\"len\":" tb-append
        cd-xm-tok @ if 0 else tok-len @ end tb-dec '}' tb-byte
    end
end

# ---- Expressions

#cd-eval [*, expr:ptr, n:int | frame:int] -> [*]
# What the expression leaves in the frame (counted as in frames), told.  It
# runs in a copy of l2s: nothing it does is seen here.  It has 10 seconds.
word cd-eval
    8 halloc
    let a n k fds in
        fds 0x80000 syscall.pipe2 0 < if "no pipe" 0 cd-answer ret end
        fds @ 0xffffffff band fds @ 32 shr
        let r w in
            syscall.fork
            let pid in
                pid 0 == if
                    # (its end if it has none: SIGALRM)
                    10 syscall.alarm drop
                    # (compile-time code that mapped memory or called C made l2s's
                    # memory one a fork shares: what it does here is its own)
                    mem-fd @ 0 >= if cth-private end
                    w 2 syscall.dup2 drop
                    "/dev/null" drop 1 0 syscall.open 1 syscall.dup2 drop
                    a n k w cd-eval-child
                end
                w syscall.close drop fds hfree
                pid 0 < if r syscall.close drop "no process" 0 cd-answer ret end
                ct-tb-n @
                let s in
                    begin
                        r ct-tb ct-tb-n @ + 4096 syscall.read
                        dup 0 <= if drop break end
                        ct-tb-n @ + ct-tb-n swap !
                    again
                    r syscall.close drop
                    8 halloc
                    let st in
                        pid st 0 0 syscall.wait4 drop
                        s tb-take str-text
                        st @ 127 band 14 == if 2drop "it did not end in 10 seconds" end
                        st @ 0xffff band 0 == cd-answer
                        st hfree
                    end
                end
            end
        end
    end
end

#cd-answer [*, text:ptr, n:int | ok:flag] -> [*]
word cd-answer
    ct-tb-n @
    let a n ok s in
        ok if "{\"value\":" else "{\"error\":" end tb-append a n tb-json '}' tb-byte
        s cd-send
    end
end

#cd-frame-at [* | k:int] -> [* | frame:CdFrame]
# The frame k of frames (0: it runs no code).
word cd-frame-at
    let k in
        cd-depth @ 0 == if 0 ret end
        cs-n @ for i in
            cs-n @ i -
            let c in
                c 1 - 8 * ct-cstack + @
                let e in
                    e 1 62 shl band 0 == e 0 != and if
                        k 0 == if c cd-frame dup CdFrame.entry@ e == if ret end drop 0 ret end
                        k 1 - k!
                    end
                end
            end
        end
        0
    end
end

#cd-eval-child [*, expr:ptr, n:int, frame:int | fd:int] -> [*]
# In the copy: the expression compiled with the frame's names in sight, run,
# its values written; an error ends it with a status not 0.
word cd-eval-child
    0 cd-on!
    jb-on 0 ! dg-errs 0 ! dg-n 0 ! ev-sb 0 ! pend-n 0 ! rec-done 1 !
    dg-nostack 1 ! dg-noctx 1 ! ct-reread 1 !
    let a n k fd in
        k cd-frame-at ct-lp @ ct-sp @
        let r:CdFrame lp sp0 in
            cg-base cg-base @ cg-n @ CgOp.[] ! cg-n 0 !
            cg-locfloor cg-nloc @ ! cli-floor cli-n @ ! cg-params 0 !
            cg-else -1 ! cg-loop 0 ! cg-mdepth 0 ! cg-loopm 0 ! cg-mtop 0 ! ctb-floor ctb-n @ !
            ct-target 1 ! cgf-floor cgf-n @ ! cg-loopf cgf-n @ ! cg-labfloor cg-nlab @ ! cg-lfixfloor cg-nlfix @ !
            ct-cur-rec 0 !
            r if
                r.point@ CdPoint.scope@ cd-scope-in
                r.entry@ dup if Entry.ct@ dup if CtBody.params@ end end cg-params swap !
                ct-rp r.rp@ !
                lp r.fp@ - Value.size / else 0
            end
            cg-slot over ! cg-slots swap !
            lineno 1 !
            a n ct-compile-text
            7 0 cg-op
            cg-n @ CgOp.size * CgCode.ops.offset + ct-alloc
            let d:CgCode in
                cg-slots @ d.cells! cg-n @ d.count!
                cg-base @ d.ops.addr cg-n @ CgOp.size * copy-bytes
                cg-base cg-base @ cg-n @ CgOp.[] ! cg-n 0 !
                ct-target 0 !
                r if r.fp@ else lp end
                let fp in
                    ct-lp fp cg-slots @ Value.size * + !
                    d fp 0 ct-run
                end
            end
            ct-tb-n @
            let s in
                # (what it left; it took from the stack: the top)
                ct-sp @ sp0 > if sp0 else ct-sp @ Value.size - ct-floor @ max end
                let p in
                    while p ct-sp @ < do
                        p val@ over 6 == if nip val@ end ct-tb-n @ 0 cd-value
                        p Value.size + p!
                        p ct-sp @ < if ' ' tb-byte end
                    end
                end
                s tb-take str-text
                let t m in fd t m syscall.write drop end
            end
        end
    end
    0 l2s-quit
end noreturn

#cd-scope-in [* | scope:CdScope] -> [*]
# Its names those of the code being compiled.
word cd-scope-in
    dup CdScope.rows.addr
    let s:CdScope p in
        cg-locs cg-nloc @ CtLocal.[] p s.locals@ CtLocal.size * memmove
        p s.locals@ CtLocal.size * + p!
        cg-lflags cg-nloc @ 8 * + p s.locals@ 8 * memmove
        p s.locals@ 8 * + p!
        cg-nloc cg-nloc @ s.locals@ + !
        s.loops@ for i in
            p i CtLoop.[]
            let l:CtLoop in
                l.name@ l.name_len@ ct-li-push
                cli-stk @ cli-n @ 1 - CtLoop.[] l CtLoop.size memmove
            end
        end
        cg-wdepth s.depth@ ! s.nst@ let-nst!
    end
end
