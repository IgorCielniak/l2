# Of l2s.sl, the compiler, which imports this file in its place: code: loops, defer,
# blocks, lists, match.

# ---- Code ------------------------------------------------------------------

[*] -> [* | any]
word new-label labels @ dup 1 + labels swap ! end

[* | int] -> [*]
word put-label
    rc-lname
    # (an inline word's copy: its labels its own)
    rc-sfx @ 0 > if "__inl" put rc-sfx @ 1 - put-dec end
end

[*] -> [* | p:ptr:rax]
inline :asm if-pend { lea rax, [rel l2s_vars + 0x2350] } ;    # the elif chains' if ends not placed (PendingIf),
[*] -> [* | p:ptr:rax]
inline :asm if-pendn { lea rax, [rel l2s_vars + 0x2358] } ;   # how many, and the room
[*] -> [* | p:ptr:rax]
inline :asm if-pendcap { lea rax, [rel l2s_vars + 0x2360] } ;
[*] -> [* | p:ptr:rax]
inline :asm c-cbs { lea rax, [rel l2s_vars + 0x2368] } ;    # the program declares a callback
[*] -> [* | p:ptr:rax]
inline :asm flt-tab { lea rax, [rel l2s_vars + 0x2370] } ;  # the float literals of a plain build's code (their bits, flt_N
[*] -> [* | p:ptr:rax]
inline :asm flt-n { lea rax, [rel l2s_vars + 0x2378] } ;    # in the data), how many, the room
[*] -> [* | p:ptr:rax]
inline :asm flt-cap { lea rax, [rel l2s_vars + 0x2380] } ;

# ---- Loop indexes -----------------------------------------------------------
#
# `N for NAME in ... end` names a for loop: NAME pushes its index, 0 up to
# N - 1 (N less its counter, which counts N down to 1, as r@ reads it);
# `K loop-index` (K a literal) pushes the index of the for loop K out
# from the innermost (0).  Any for loop of the definition around the read
# can be read: through let blocks, >r cells, match, try, if and other
# loops.  A loop whose index is read keeps N in the cell over its counter
# ([r13 + 8] where its body starts); any other is as it was.
#
# A read is two loads at fixed offsets from r13.  The parse follows the
# return stack's depth through a loop's body (li-rd): each loop's counter,
# each let frame, each word called by its R: effect or its :asm body's
# moves of r13, and the ways that meet at a label, a block's end or a
# loop's exit.  A read's op (28) is resolved where its definition ends
# (li-resolve): each loop between it and its own that keeps N adds a cell.
# Where the depth is not known (a word whose R: effect varies, ways that
# meet at different depths) a read across that place is an error.  A
# named range (`lo hi range NAME in`, see arr.sl) pushes hi with >r before
# its loop (__for_kept): its index is that cell less the counter.

[*] -> [* | p:ptr:rax]
inline :asm li-stk { lea rax, [rel l2s_vars + 0x45c0] } ;    # the open for loops (Loop), how many, the room
[*] -> [* | p:ptr:rax]
inline :asm li-n { lea rax, [rel l2s_vars + 0x45c8] } ;
[*] -> [* | p:ptr:rax]
inline :asm li-cap { lea rax, [rel l2s_vars + 0x45d0] } ;
[*] -> [* | p:ptr:rax]
inline :asm li-floor { lea rax, [rel l2s_vars + 0x45d8] } ;  # the first record the body being read sees (a definition's, an inline word's copy's)
[*] -> [* | p:ptr:rax]
inline :asm li-dflr { lea rax, [rel l2s_vars + 0x45e0] } ;   # the definition's first record
[*] -> [* | p:ptr:rax]
inline :asm li-rd { lea rax, [rel l2s_vars + 0x45e8] } ;     # the return stack's depth in cells, as the parse follows it in a loop
[*] -> [* | p:ptr:rax]
inline :asm li-unk { lea rax, [rel l2s_vars + 0x45f0] } ;    # how many times the depth was lost (see li-lost)
[*] -> [* | p:ptr:rax]
inline :asm li-dead { lea rax, [rel l2s_vars + 0x45f8] } ;   # no way reaches the code being read (after a ret, a jump, ...)
[*] -> [* | p:ptr:rax]
inline :asm li-used { lea rax, [rel l2s_vars + 0x4600] } ;   # the definition reads a loop's index
[*] -> [* | p:ptr:rax]
inline :asm li-marks { lea rax, [rel l2s_vars + 0x4608] } ;  # a byte for each label: its loop keeps N beside its counter; the room
[*] -> [* | p:ptr:rax]
inline :asm li-mcap { lea rax, [rel l2s_vars + 0x4610] } ;
[*] -> [* | p:ptr:rax]
inline :asm li-rfx { lea rax, [rel l2s_vars + 0x4618] } ;    # each word's effect on the return stack (RstackMove, by entry), the room
[*] -> [* | p:ptr:rax]
inline :asm li-rcap { lea rax, [rel l2s_vars + 0x4620] } ;
[*] -> [* | p:ptr:rax]
inline :asm li-uname { lea rax, [rel l2s_vars + 0x4628] } ;  # where the depth was lost last: a word's name (address, length), the line, 1 a word or 2 ways that meet
[*] -> [* | p:ptr:rax]
inline :asm li-ulen { lea rax, [rel l2s_vars + 0x4630] } ;
[*] -> [* | p:ptr:rax]
inline :asm li-uline { lea rax, [rel l2s_vars + 0x4638] } ;
[*] -> [* | p:ptr:rax]
inline :asm li-ukind { lea rax, [rel l2s_vars + 0x4640] } ;
[*] -> [* | p:ptr:rax]
inline :asm li-labs { lea rax, [rel l2s_vars + 0x4648] } ;   # the labels ways go to (LoopLabel), how many, the room, the definition's first
[*] -> [* | p:ptr:rax]
inline :asm li-nlab { lea rax, [rel l2s_vars + 0x4650] } ;
[*] -> [* | p:ptr:rax]
inline :asm li-lcap { lea rax, [rel l2s_vars + 0x4658] } ;
[*] -> [* | p:ptr:rax]
inline :asm li-lflr { lea rax, [rel l2s_vars + 0x4660] } ;
[*] -> [* | p:ptr:rax]
inline :asm li-wst { lea rax, [rel l2s_vars + 0x4668] } ;    # the depth before each let frame open (by its depth), the room
[*] -> [* | p:ptr:rax]
inline :asm li-wcap { lea rax, [rel l2s_vars + 0x4670] } ;
[*] -> [* | p:ptr:rax]
inline :asm li-lit-tc { lea rax, [rel l2s_vars + 0x4678] } ; # the token count at the last integer literal compiled (loop-index takes it back)
[*] -> [* | p:ptr:rax]
inline :asm li-sv { lea rax, [rel l2s_vars + 0x4680] } ;     # the states of the definitions others are read inside (LoopState), how many
[*] -> [* | p:ptr:rax]
inline :asm li-svn { lea rax, [rel l2s_vars + 0x4688] } ;
[*] -> [* | p:ptr:rax]
inline :asm li-kept { lea rax, [rel l2s_vars + 0x4690] } ;   # the next for loop's index is its counter's distance to the cell over it (__for_kept)
[*] -> [* | p:ptr:rax]
inline :asm cli-stk { lea rax, [rel l2s_vars + 0x4698] } ;   # compile-time code's for loops (32 bytes: name, its length, kept, the let depth), how many, the room, the first the body sees
[*] -> [* | p:ptr:rax]
inline :asm cli-n { lea rax, [rel l2s_vars + 0x46a0] } ;
[*] -> [* | p:ptr:rax]
inline :asm cli-cap { lea rax, [rel l2s_vars + 0x46a8] } ;
[*] -> [* | p:ptr:rax]
inline :asm cli-floor { lea rax, [rel l2s_vars + 0x46b0] } ;
[*] -> [* | p:ptr:rax]
inline :asm cli-lit-at { lea rax, [rel l2s_vars + 0x46b8] } ; # cg-n after compile-time code's last integer literal, and the token count there
[*] -> [* | p:ptr:rax]
inline :asm cli-lit-tc { lea rax, [rel l2s_vars + 0x46c0] } ;
[*] -> [* | p:ptr:rax]
inline :asm cli-kept { lea rax, [rel l2s_vars + 0x46c8] } ;  # compile-time code's next for loop is kept (__for_kept)

# The open for loop i.
[* | i:int] -> [* | r:Loop]
word li-rec li-stk @ swap Loop.[] end

# A for loop opened, its counter pushed (counted in li-rd already).
[*, label:int, addr:ptr | n:int] -> [*]
word li-push
    let l a n in
        li-n @ li-cap @ >= if
            li-cap li-cap @ 2 * 16 max !
            li-stk @ 0 == if li-cap @ Loop.size * halloc else li-stk @ li-cap @ Loop.size * hrealloc end
            li-stk swap !
        end
        li-n @ li-rec
        let r:Loop in
            l r.label! a r.name! n r.name_len! li-rd @ r.depth! li-unk @ r.lost!
            wdepth @ r.withs! li-kept @ r.kept! tok-line @ r.line!
        end
        li-kept 0 !
        li-n li-n @ 1 + !
    end
end

# The innermost for loop's body ends: the loop's exit, its counter
# popped (a body that leaves the depth changed loses it).
[*] -> [*]
word li-close
    li-n @ li-floor @ > not if ret end
    li-n @ 1 - li-rec Loop.depth@
    let d in
        li-dead @ not li-rd @ d != and if 0 0 2 li-lost end
        li-rd d 1 - !
    end
    li-n li-n @ 1 - !
    li-dead 0 !
end

# The depth is not known from here (kind 1: a word's effect, its name
# given; 2: ways meet at different depths).
[*, addr:ptr, n:int | kind:int] -> [*]
word li-lost
    let a n k in
        li-n @ 0 == if ret end
        li-uname a ! li-ulen n ! li-uline tok-line @ ! li-ukind k !
        li-unk li-unk @ 1 + !
    end
end

# The word's net effect on the return stack (-1000000000: not known): its
# R: effect, else its :asm body's moves of r13, else none.
[* | entry:Entry] -> [* | cells:int]
word li-rfx-find
    let e:Entry in
        e fx-rdecl
        fx-rok @ if
            fx-rkn @ fx-rbt @ or if fx-rout @ fx-rin @ - else -1000000000 end
            ret
        end
        e.flags@ 16 band 0 == if 0 ret end
        e.asmtext@ dup 0 == if drop 0 ret end
        str-text rs-asm-effect drop
    end
end

# li-rfx-find's, found once for each word.
[* | entry:Entry] -> [* | cells:int]
word li-rfx-of
    dup dict - Entry.size /
    let e:Entry i in
        i li-rcap @ >= if
            i 1024 + li-rcap @ 2 * max
            let c in
                li-rfx @ 0 == if c RstackMove.size * halloc else li-rfx @ c RstackMove.size * hrealloc end
                li-rfx swap !
                li-rfx @ li-rcap @ RstackMove.[] c li-rcap @ - RstackMove.size * 0 fill-bytes
                li-rcap c !
            end
        end
        li-rfx @ i RstackMove.[]
        let s:RstackMove in
            s.name@ e.name@ == s.cells@ 0 != and if s.cells@ 0x100000000 - ret end
            e li-rfx-find
            e.name@ s.name! dup 0x100000000 + s.cells!
        end
    end
end

# A word of code called (not a macro, a constant or an inline word whose
# body is read here), in a loop: the depth moved by its effect on the
# return stack; after one that does not return no way goes on.
[* | entry:Entry] -> [*]
word li-call
    let e:Entry in
        li-n @ 0 == if ret end
        e.flags@ 0x800000000 band if li-dead 1 ! ret end
        e li-rfx-of
        let c in
            c -1000000000 == if e.name@ e.name_len@ 1 li-lost ret end
            li-rd li-rd @ c + !
        end
    end
end

# A call of a name no word has (a stack word the optimizer takes, without
# the stdlib): >r, r> and rdrop move the depth.
[*, addr:ptr | n:int] -> [*]
word li-bare
    let a n in
        li-n @ 0 == if ret end
        a n ">r" s= if li-rd li-rd @ 1 + ! ret end
        a n "r>" s= a n "rdrop" s= or if li-rd li-rd @ 1 - ! end
    end
end

# A let frame of n cells opened (at wdepth, not counted yet).
[* | n:int] -> [*]
word li-with
    let n in
        wdepth @ li-wcap @ >= if
            wdepth @ 64 + li-wcap @ 2 * max
            let c in
                li-wst @ 0 == if c 8 * halloc else li-wst @ c 8 * hrealloc end
                li-wst swap !
                li-wcap c !
            end
        end
        li-wst @ wdepth @ 8 * + li-rd @ !
        li-rd li-rd @ n + 1 + !
    end
end

# n let frames left (the innermost of wdepth): the depth before the
# outermost of them.
[* | n:int] -> [*]
word li-unwind
    let n in
        n 0 > wdepth @ n >= and wdepth @ li-wcap @ <= and if
            li-rd li-wst @ wdepth @ n - 8 * + @ !
        end
    end
end

# The label in the definition's table, put there when it is not in it.
[* | label:int] -> [* | r:LoopLabel]
word li-lab
    let l in
        li-lflr @
        let i in
            while i li-nlab @ < do
                li-labs @ i LoopLabel.[] dup LoopLabel.label@ l == if ret end drop
                1 i+!
            end
        end
        li-nlab @ li-lcap @ >= if
            li-lcap li-lcap @ 2 * 32 max !
            li-labs @ 0 == if li-lcap @ LoopLabel.size * halloc else li-labs @ li-lcap @ LoopLabel.size * hrealloc end
            li-labs swap !
        end
        li-labs @ li-nlab @ LoopLabel.[]
        let r:LoopLabel in l r.label! 0 r.depth! 0 r.known! r end
        li-nlab li-nlab @ 1 + !
    end
end

# A way to the label at that depth.
[*, label:int | depth:int] -> [*]
word li-goto-at
    let l d in
        l li-lab
        let r:LoopLabel in
            r.known@ if
                r.depth@ d != if 0 0 2 li-lost end
                ret
            end
            d r.depth! 1 r.known!
        end
    end
end

# A way from here to the label (a jump or a branch, in a loop).
[* | label:int] -> [*]
word li-goto
    li-n @ 0 == li-dead @ or if drop ret end
    li-rd @ li-goto-at
end

# A jump from here to the label: no way goes on.
[* | label:int] -> [*]
word li-jump li-goto li-dead 1 ! end

# The label placed: the ways to it join the one into it.
[* | label:int] -> [*]
word li-label
    li-n @ 0 == if drop li-dead 0 ! ret end
    li-lab
    let r:LoopLabel in
        r.known@ if
            li-dead @ if
                li-rd r.depth@ !
            else
                r.depth@ li-rd @ != if 0 0 2 li-lost end
            end
        else
            # (a way back to it later is checked against this one; one only
            # a way not followed reaches keeps the depth the code has)
            li-rd @ r.depth! 1 r.known!
        end
        li-dead 0 !
    end
end

# The label placed takes the ways to the else-chains' if ends not placed
# (if-pend).
[* | label:int] -> [*]
word li-pend-join
    let l in
        li-n @ 0 == if ret end
        if-pendn @ for
            if-pend @ r@ 1 - PendingIf.[] PendingIf.label@ li-lab
            let r:LoopLabel in
                r.known@ if l r.depth@ li-goto-at end
            end
        end
    end
end

# A label known by its name (compile-time code's, a user's in a build
# whose labels are text): a key no label number is.
[*, addr:ptr | n:int] -> [* | key:int]
word li-hkey
    let a n in
        0xcbf29ce484222325
        n for
            a n + r@ - u8@ bxor 0x100000001b3 *
        end
        0x3fffffffffffffff band 0x4000000000000000 bor
    end
end
wrapping

global inl-on       # an inline word's body is read in place of its call
global inl-end      # the label past the copy its ret goes to (0: no ret read yet)
global inl-wd       # the let frames open around the copy
global inl-dep      # how many copies are open, one in the other
const INL_MAX 10000 # the most

# Nothing open (the parse starts again after an error).
[*] -> [*]
word li-reset
    li-n 0 ! li-floor 0 ! li-dflr 0 ! li-svn 0 ! li-nlab 0 ! li-lflr 0 ! li-rd 0 ! li-unk 0 !
    li-dead 0 ! li-used 0 ! li-kept 0 ! 0 inl-on! 0 inl-dep! cli-n 0 ! cli-floor 0 ! cli-kept 0 !
end

# A definition's body begins: its loops, labels and depth its own (the
# state of one it is read inside kept).
[*] -> [*]
word li-enter
    cur-def @ 0 == if li-reset end
    li-sv @ 0 == if "li-sv" grow-table li-sv swap ! end
    li-sv @ li-svn @ LoopState.[]
    let s:LoopState in
        li-floor @ s.floor! li-rd @ s.rd! li-unk @ s.unk! li-dead @ s.dead!
        li-used @ s.used! li-lflr @ s.lflr! li-n @ s.n! li-dflr @ s.dflr!
        li-nlab @ s.nlab! inl-on @ s.inlining!
    end
    li-svn li-svn @ 1 + !
    li-floor li-n @ ! li-dflr li-n @ ! li-lflr li-nlab @ !
    li-used 0 ! li-dead 0 ! li-kept 0 ! li-unk 0 ! li-rd 0 ! 0 inl-on!
end

# The definition's body ends: its reads resolved (its ops still
# rc-ops), the state of the one it was read inside back.
[*] -> [*]
word li-leave
    rc? if li-resolve end
    li-svn @ 0 == if ret end
    li-svn li-svn @ 1 - !
    li-sv @ li-svn @ LoopState.[]
    let s:LoopState in
        li-floor s.floor@ ! li-rd s.rd@ ! li-unk s.unk@ ! li-dead s.dead@ !
        li-used s.used@ ! li-lflr s.lflr@ ! li-n s.n@ ! li-dflr s.dflr@ !
        li-nlab s.nlab@ ! s.inlining@ inl-on!
    end
end

# The loop of that label keeps N beside its counter.
[* | label:int] -> [* | bool]
word li-marked?
    dup 0 < if drop 0 ret end
    dup li-mcap @ < if li-marks @ + u8@ else drop 0 end
end

# The loop of that label keeps N beside its counter.
[* | label:int] -> [*]
word li-mark
    let l in
        l li-mcap @ >= if
            l 4096 + li-mcap @ 2 * max
            let c in
                li-marks @ 0 == if c halloc else li-marks @ c hrealloc end
                li-marks swap !
                li-marks @ li-mcap @ + c li-mcap @ - 0 fill-bytes
                li-mcap c !
            end
        end
        li-marks @ l + 1 u8!
    end
end

# Appends why the return stack's depth is not known (the last time it was
# lost) to the text buffer.
[*] -> [*]
word li-lost-why
    li-ukind @ 1 == if
        "'" tb-append li-uname @ li-ulen @ tb-append "' (line " tb-append li-uline @ tb-dec
        ") moves it by an amount not known (its R: effect varies, or its :asm code sets r13)" tb-append
    else
        "ways that meet at line " tb-append li-uline @ tb-dec " leave it at different depths" tb-append
    end
end

# (fails) a read of the loop's index where the depth from it is not known.
[* | r:Loop] -> [*]
word li-lost-error
    let r:Loop in
        ct-tb-n @
        let s in
            "[parser-loop-index-invalid] the return stack's depth from the for loop at line " tb-append
            r.line@ tb-dec " to this read of its index is not known: " tb-append
            li-lost-why
            s tb-take str-text fail-tok
        end
    end
end

# The index of loop record i pushed: an op the definition's end
# resolves (see li-resolve), logged as a cell a name pushes.
[* | i:int] -> [*]
word li-read
    dup li-rec
    let i r:Loop in
        r.label@ -2 == if
            ct-tb-n @
            let s in
                "[parser-loop-index-invalid] the for loop at line " tb-append r.line@ tb-dec
                " is one compile-time code made (control.sl's for): its index cannot be read" tb-append
                s tb-take str-text fail-tok
            end
        end
        r.label@ 0 < rc? not or if
            "[parser-loop-index-invalid] a for loop's index can be read only in a definition's code" fail-tok
        end
        r.lost@ li-unk @ != if r li-lost-error end
        r.kept@ not if r.label@ li-mark end
        li-used 1 !
        ct-tb-n @ "__loop_index_" tb-append li-n @ 1 - i - tb-dec tb-take pv-pend-set
        3 "__wl_idx" lg-op
        28 li-rd @ r.depth@ - r.label@ rc-put
    end
end

# The innermost loop the body sees named as the token (-1: none).
[*] -> [* | i:int]
word li-find
    li-n @
    let i in
        begin
            i li-floor @ <= if -1 ret end
            -1 i+!
            i li-rec
            let r:Loop in
                r.name_len@ tok-len @ == if
                    r.name@ r.name_len@ tok @ tok-len @ s= if i ret end
                end
            end
        again
    end
end

# The innermost loop named as the token, no let block's cell of that name
# inside it (-1: none).
[*] -> [* | i:int]
word li-seen
    li-find
    let i in
        i 0 < if -1 ret end
        find-local
        let l in
            l -1 != if
                l locals entry Local.depth@ i li-rec Loop.withs@ > if -1 ret end
            end
        end
        i
    end
end

# The token names a loop: its index pushed.
[*] -> [* | bool]
word li-name-read
    li-seen dup 0 < if drop 0 ret end
    li-read 1
end

# What the token names in the definition's code: 0 no local, 2 a let
# block's, 3 a let block's of two cells (a str), 4 a for loop's index.
[*] -> [* | kind:int]
word rt-local-kind
    li-n @ li-floor @ > if li-seen 0 >= if 4 ret end end
    find-local dup 0 < if drop 0 ret end
    locals entry Local.flags@ 3 band 1 +
end

# A for loop's name (`for NAME in`), its two tokens read; 0 0 when the
# loop has none (nothing read).
[*] -> [*, addr:ptr | n:int]
word for-name
    lex-keep
    let st in
        token
        tok-len @ 0 > and-if '_' name? local-reserved? not and end tok @ tok-len @
        let ok na nn in
            nn 0 > if
                token
                "in" tok= if
                    ok not if
                        tok na ! tok-len nn !
                        ct-tb-n @
                        let s in
                            "[parser-loop-index-invalid] invalid loop name '" tb-append na nn tb-append "'" tb-append
                            s tb-take str-text fail-here
                        end
                    end
                    st lex-drop
                    na nn ret
                end
            end
        end
        st lex-back
        0 0
    end
end

# The for just read has a name (`for NAME in`); nothing is read.
[*] -> [* | bool]
word for-named?
    lex-keep
    let st in
        token
        tok-len @ 0 >
        if token "in" tok= else 0 end
        st lex-back
    end
end

global li-lit-at        # the token of that literal

# The token before this one is an integer.  (The count alone does not tell: the
# body of a word that is copied in, as cr's `10 putc`, has tokens too.)
[*] -> [* | bool]
word lit-before?
    li-lit-tc @ 1 + tok-count @ == not if 0 ret end
    tok-count @ 2 - let before in
        before tok-logged? if before log-at ReadToken.at@ li-lit-at @ == else 1 end
    end
end

# `K loop-index`: the literal just compiled taken back, the index of the
# for loop K out pushed.
[*] -> [*]
word compile-loop-index
    lit-before? and-if lit-taken? end not if
        "[parser-loop-index-invalid] 'loop-index' takes the loop's number, a literal right before it: K loop-index (0 the innermost for loop)" fail-tok
    end
    lg-untake-lit
    lit-val @ li-n @ li-floor @ - 0 max li-k-check
    li-n @ 1 - swap - li-read
end

# The literal logged last taken out of the log (loop-index takes it).
[*] -> [*]
word lg-untake-lit
    lg-on @ lg-mute @ 0 == and not if ret end
    lg-n @ LogOp.size < if ret end
    lg-buf lg-n @ + LogOp.size - as LogOp
    let r:LogOp in
        r lg-start @ < if ret end
        r.kind@ 1 == if lg-n lg-n @ LogOp.size - ! kd-notes-cut end
    end
end

# The for loops from record floor on outside the word's let blocks (those
# in one go with its frame): how many, and their cells (a named range's
# two, its >r cell over its counter).  An inline word's copy counts the
# frames from those around it.
[* | floor:int] -> [*, k:int | cells:int]
word li-ret-cells
    0 0
    let f k c in
        li-n @ f - 0 max
        for
            li-n @ r@ - li-rec
            let q:Loop in
                q.withs@ inl-on @ if inl-wd @ else 0 end == if 1 k+! 1 q.kept@ + c+! end
            end
        end
        k c
    end
end

# ---- `defer` -----------------------------------------------------------------
#
# `defer BODY end` runs BODY where the scope it is in is left: the
# definition's body, a let block's, one run of a loop's body (the
# scope opened last around it).  Its tokens are read again at each way out
# of the scope (its end, ret, ?ret, break, continue), the latest `defer`
# first.  A scope whose defers may not all have run where it is left (one
# inside an if or a match of it), or with a `defer` and a call that may
# throw (see dfr-throws?), has a frame of its own, three cells: the scope
# before it on the thread's chain (the thread block's cell 24), the code
# running its defers for a throw (except.sl's throw calls it, [* | frame:any] -> [*]), and a mask of the defers that ran (a bit each).  Its defers' code
# for a throw is out of the way of the scope's own, after its end.
# Whether a call may throw does not hang on what is defined yet: a call
# of a pointer or a quotation may, a word not yet defined may, and a word
# may when it calls one that may (so the link is kept wherever a throw
# could pass, except.sl imported or not).

global dfr-tab      # the open scopes' defers (Defer)
global dfr-cap
global dfr-n
global dsc-tab      # the open scopes (Scope)
global dsc-n
global dsc-word     # the definition's scope (ret leaves it and those in it)
global loop-dsc     # the scopes from it on are the innermost loop's
global dfr-tab8     # the 8 texts dfr-ahead? read last (DeferText)
global dfr-rr       # the one taken next
global dfr-names    # the scan's names of let blocks (Text)
global dfr-nn
global dfr-clear    # the last scan from a scope outside any found no defer from
global dfr-clear-to # here to here, in the text
global dfr-clear-in # that ends here
global dfr-sstk     # the scan's blocks, a byte each: 1 a scope
global dfr-force    # the next scope has a defer whatever its text: 1 an arena-scope's, 2 compile-time code's
global dfb-tab      # the defers' bodies to check (DeferBody)
global dfb-n
global dfb-cap
global dfr-rep      # the text read is ct-scope-on-exit's tokens
global dfr-end      # the end of the text the defer's body read now is in
global dfr-how      # the way out it is read for (ct-scope-exit): 0 none, 1 the scope's
                    # end, 2 ret, 3 ?ret, 4 break, 5 continue, 6 a throw

# Where the word `defer` (white space around it) is first from..to-1 in
# the source that ends at end, 0 for nowhere.
[*, from:ptr, to:ptr | end:ptr] -> [* | at:ptr]
word dfr-find
    let c t e in
        # (a match starts before to)
        t 4 + e min
        let last in
            c
            begin
                dup last over - "defer" text-find
                dup 0 < if 2drop 0 ret end
                +
                dup c > if dup 1 - u8@ 33 < else 1 end
                over 5 + e < if over 5 + u8@ 33 < else 1 end and
                if ret end
                1 +
            again
        end
    end
end

# The text the next token is in, where it is read: past the ends of the
# expansions that have nothing left.
[*] -> [*, cur:ptr | end:ptr]
word dfr-text
    cur @ src-end @ mdepth @
    let c e d in
        while d 47 shr 0 > do
            while c e < and-if c u8@ 33 < end do 1 c+! end
            c e < if break end
            d 0x7fffffffffff band as LexState
            let m:LexState in m.cur@ c! m.end@ e! m.depth@ d! end
        end
        c e
    end
end

# The word `defer` is somewhere from the token on, in what is left of the
# expansions it is in or in the source (a scope's scan is needed).
[*] -> [* | bool]
word dfr-ahead?
    src-end @ dfr-clear-in @ == mdepth @ 0 == and if
        cur @ dup dfr-clear @ >= swap dfr-clear-to @ <= and if 0 ret end
    end
    cur @ src-end @ mdepth @
    let c e d in
        while d 47 shr 0 > do
            # (an expansion's text: not kept, its place used again)
            e sb-pe @ == if c e dfr-kept-ahead? else c e e dfr-find 0 != end
            if 1 ret end
            d 0x7fffffffffff band as LexState
            let m:LexState in m.cur@ c! m.end@ e! m.depth@ d! end
        end
        c e dfr-kept-ahead?
    end
end

# The word `defer` is from cur on in a text that is kept.  For each of 8
# texts read last (by their end): the first such from a place on (0:
# none); a scan reads only what that does not cover.
[*, cur:ptr | end:ptr] -> [* | bool]
word dfr-kept-ahead?
    dfr-tab8 @ 0 == if DeferText.size 8 * halloc dup DeferText.size 8 * 0 fill-bytes dfr-tab8! end
    # (a short one, an inline word's body: read each time, or many of them
    # would take the place of the long ones)
    2dup swap - 1024 < if over swap dup dfr-find 0 != nip ret end
    -1
    let c e k in
        8 for dfr-tab8 @ r@ 1 - DeferText.[] DeferText.end@ e == if r@ 1 - k! end end
        k 0 < if
            dfr-rr @ 1 + 7 band dfr-rr! dfr-rr @ k!
            dfr-tab8 @ k DeferText.[]
            let t:DeferText in c t.from! e t.end! c e e dfr-find t.defer! t.defer@ 0 != ret end
        end
        dfr-tab8 @ k DeferText.[]
        let t:DeferText in
            c t.from@ < if
                c t.from@ e dfr-find
                dup if t.defer! else drop end
                c t.from!
                t.defer@ 0 != ret
            end
            t.defer@ 0 != t.defer@ c < and if
                c t.from! c e e dfr-find t.defer!
            end
            t.defer@ 0 !=
        end
    end
end

# gen.sl's gen_next or gen_yield.
[*, addr:ptr | n:int] -> [* | bool]
word gen-switch? 2dup "gen_next" s= rot rot "gen_yield" s= or end

# A call at the token may throw: throw itself, a word that calls one that
# may (0x80000000000 of its flags), the definition being read, a macro, a
# call of a pointer or quotation, gen.sl's gen_next (which runs one) and
# gen_yield (gen_free ends the generator there), async.sl's yield (task_free).
[*] -> [* | bool]
word dfr-throws?
    "call" tok= "qcall" tok= or "jmp" tok= or "?fail" tok= or if 1 ret end
    tok @ tok-len @ find-name
    dup 0 == if drop dfr-unknown-call? ret end
    dup cur-def @ == if drop 1 ret end
    dup Entry.kind@ 5 == if drop 1 ret end
    dup Entry.name_len@ 5 == if dup Entry.name@ 5 "throw" s= over Entry.name@ 5 "yield" s= or if drop 1 ret end end
    dup Entry.name_len@ is? [8 | 9] if dup Entry.name@ over Entry.name_len@ gen-switch? if drop 1 ret end end
    Entry.flags@ 0x80000000000 band 0 !=
end

# The length of the token's name part: before a '.' or ':' after its
# first byte, or a last '!' (s.ptr, p:Point, x!).
[*] -> [* | n:int]
word dfr-base
    1
    let i in
        while i tok-len @ < do
            tok @ i + u8@ is? ['.' | ':'] if i ret end
            1 i+!
        end
    end
    tok-len @ 1 > tok @ tok-len @ + 1 - u8@ '!' == and if tok-len @ 1 - ret end
    tok-len @
end

# The token's first n bytes are a local's name, or one of a let
# block the scan read.
[* | n:int] -> [* | bool]
word dfr-name?
    let n in
        tok @ n locals nlocals @ find-in floor @ >= if 1 ret end
        dfr-nn @ for
            dfr-names @ r@ 1 - Text.[]
            let e:Text in e.at@ e.len@ tok @ n s= if 1 ret end end
        end
        0
    end
end

# The token, no word's name, may be a call of a word not yet defined: not
# a literal, a pattern's or a block's word, or a local's name.
[*] -> [* | bool]
word dfr-unknown-call?
    tok @ u8@
    is? ['"' | 39 | '&' | '[' | '#'] if 0 ret end
    tok @ tok-len @ + 1 - u8@ ']' == if 0 ret end
    tok @ u8@ '0' >= tok @ u8@ '9' <= and if 0 ret end
    tok @ u8@ '-' == tok-len @ 1 > and if tok @ 1 + u8@ is? ['0'..'9'] if 0 ret end end
    parse-number? nip if 0 ret end
    "in" tok= "do" tok= or "else" tok= or "=>" tok= or "when" tok= or "|" tok= or "_" tok= or
    "catch" tok= or "finally" tok= or "(" tok= or ")" tok= or "{" tok= or "}" tok= or if 0 ret end
    dfr-base dfr-name? local-add? if tok-len @ 2 - dfr-name? or end if 0 else tok @ tok-len @ sw-read 0 == end
end

# A let block's names read (to its in) and kept for dfr-name?.
[*] -> [*]
word dfr-scan-names
    dfr-names @ 0 == if "dfr-names" grow-table dfr-names! end
    begin
        token
        tok-len @ 0 == if ret end
        "in" tok= if ret end
        dfr-names @ dfr-nn @ Text.[]
        let e:Text in tok @ e.at! dfr-base e.len! end
        1 dfr-nn+!
    again
end

# A call of the word: the definition being read may throw when it may.
[* | entry:Entry] -> [*]
word dfr-taint
    let e:Entry in
        cur-def @ 0 == if ret end
        e.flags@ 0x80000000000 band 0 ==
        if
            e.name_len@
            dup 5 == if drop e.name@ 5 "throw" s= e.name@ 5 "qcall" s= or e.name@ 5 "yield" s= or
            elif dup is? [8 | 9] if drop e.name@ e.name_len@ gen-switch?
            elif dup 4 == if drop e.name@ 4 "call" s=
            else drop 0 end
            not if ret end
        end
        cur-def @ Entry.flags.addr dup @ 0x80000000000 bor !
    end
end

# Reads the scope's tokens ahead (to its end, put back after): whether a
# `defer` is in it (not in a scope inside it), one of them inside an if or
# a match of it, and whether a call in it may throw.
[*] -> [*, has:any, cond:any | throws:any]
word dfr-scan
    dfr-sstk @ 0 == if "dfr-sstk" grow-table dfr-sstk! end
    0 dfr-nn!
    cur @ src-end @ mdepth @ 0
    lex-keep
    0 0 0 0 0 -1
    let c0 e0 d0 any st depth sd has cond thr elm in
        begin
            token
            tok-len @ 0 == if break end
            scan-word? not if
                thr 0 == if dfr-throws? if 1 thr! end end
                continue
            end
            "elif" tok= if depth elm! continue end
            "if" tok= if
                elm depth == if -1 elm! continue end
                dfr-sstk @ depth + 0 u8! 1 depth+!
                continue
            end
            "while" tok= "for" tok= or "begin" tok= or "let" tok= or
            if
                dfr-sstk @ depth + 1 u8! 1 depth+! 1 sd+!
                "let" tok= if dfr-scan-names end
                continue
            end
            "defer" tok= if
                1 any!
                sd 0 == if 1 has! depth 0 > if 1 cond! end end
                dfr-sstk @ depth + 0 u8! 1 depth+!
                continue
            end
            "match" tok= "try" tok= or if
                dfr-sstk @ depth + 0 u8! 1 depth+!
                continue
            end
            "end" tok= "again" tok= or if
                depth 0 == if break end
                -1 depth+!
                dfr-sstk @ depth + u8@ if -1 sd+! end
                continue
            end
            block-opener? if
                dfr-sstk @ depth + 1 u8! 1 depth+! 1 sd+!
                continue
            end
            thr 0 == if dfr-throws? if 1 thr! end end
        again
        # (nor is one in the scopes in it: they are not scanned)
        any d0 mdepth @ bor bor 0 == src-end @ e0 == and if
            c0 dfr-clear! cur @ dfr-clear-to! e0 dfr-clear-in!
        end
        st lex-back
        has cond thr
    end
end

[* | i:int] -> [* | s:Scope]
word dsc-rec dsc-tab @ swap Scope.[] end

[* | i:int] -> [* | r:Defer]
word dfr-rec dfr-tab @ swap Defer.[] end

# The address of cell k of the scope's frame (0 the chain's cell, 1 its
# code, 2 its mask) pushed.
[*, scope:Scope | k:int] -> [*]
word dfr-cell
    let s:Scope k in
        wdepth @ s.withs@ -
        let dd in
            ct-tb-n @ "__wl_" tb-append dd tb-dec '_' tb-byte k tb-dec tb-take pv-pend-set
            3 dd k wl-name lg-op
            rc-st? if 17 dd k rc-put ret end
            dd 0 == if
                "    lea rax, [rbp - " put
            else
                "    mov rax, rbp" say
                dd for "    mov rax, [rax]" say end
                "    lea rax, [rax - " put
            end
            k 1 + 8 * put-dec "]" say
            push-rax
        end
    end
end

# A call of the word (the stdlib's: core.sl's, except.sl's) compiled.
[*, addr:ptr | len:int] -> [*]
word dfr-call
    let a n in
        a n find-name
        dup 0 == if
            drop ct-tb-n @
            let sb in
                "[parser-defer-invalid] 'defer' needs the stdlib's " tb-append a n tb-append sb tb-take str-text fail-tok
            end
        end
        3 a n lg-op
        call-entry
    end
end

# The literal compiled.
[* | n:int] -> [*]
word dfr-lit dup 1 swap 0 lg-op push-value end

[*] -> [* | p:ptr:rax]
inline :asm gs-st { lea rax, [rel l2s_vars + 0x4af8] } ;    # 1: a program may use GS from its start, 2: code does

# The code being written may find the thread's block through GS with no
# test: the program is built by the command line into an executable of its
# own, whose start makes GS the main thread's (put-gs-start), so not a
# library's code (its host's threads), nor code run in the compiler; nor
# when it has a _start read before it.  (--no-gs: off.)
[*] -> [* | bool]
word gs-main?
    gs-st @ 1 band 0 != opt-lib @ opt-rtx @ or opt-ctmain @ or opt-leak @ or own-start @ or 0 == and
end

# The thread's chain of defers' scopes (the block's cell 24) in rax.
[*] -> [*]
word dfr-chain-rax
    gs-main? if
        gs-st gs-st @ 2 bor !
        "    mov rax, [gs:152]" say
    else
        dfr-tls-rcx
        "    mov rax, [rcx + 24]" say
    end
end

# The register (its name) stored as the chain.
[*, reg:ptr | n:int] -> [*]
word dfr-chain!
    gs-main? if
        gs-st gs-st @ 2 bor !
        "    mov [gs:152], " put put nl
    else
        dfr-tls-rcx
        "    mov [rcx + 24], " put put nl
    end
end

# The thread's block in rcx (as core.sl's tls finds it).
[*] -> [*]
word dfr-tls-rcx
    new-label
    let lb in
        "    lea rcx, [rel __tls_main]" say
        "    cmp qword [rel l2_tls_on], 0" say
        "    je " put lb put-label nl
        "    mov rcx, [gs:8]" say
        lg-mute lg-mute @ 1 + !
        lb def-label
        lg-mute lg-mute @ 1 - !
    end
end

# dfr-frame's linked frame as a definition's ops: the frame, its mask 0,
# its code and the link on the thread's chain written out (the log has
# core.sl's _dfr_link's ops, which they are).
[* | scope:Scope] -> [*]
word dfr-frame-linked
    let s:Scope in
        "_dfr_link" find-name 0 == if "[parser-defer-invalid] 'defer' needs core.sl's _dfr_link" fail-tok end
        1 0 0 lg-op 1 0 0 lg-op 1 0 0 lg-op
        3 "__with_enter_3" lg-op
        3 for
            ct-tb-n @ "__wl_0_" tb-append r@ 1 - tb-dec tb-take pv-pend-set
            3 0 r@ 1 - wl-name lg-op 3 "swap" lg-op 3 "!" lg-op
        end
        3 li-with
        wdepth wdepth @ 1 + !
        wdepth @ s.withs!
        new-label
        let lb in
            1 s.linked! lb s.landing!
            1 0 0 lg-op 3 "_dfr_link" lg-op
            rc-flush
            "    sub r13, 32" say
            "    mov [r13 + 24], rbp" say
            "    lea rbp, [r13 + 24]" say
            "    mov qword [rbp - 24], 0" say
            "    lea rax, [rel " put lb put-label "]" say
            "    mov [rbp - 16], rax" say
            dfr-chain-rax
            "    mov [rbp - 8], rax" say
            # (the block still in rcx, without GS)
            gs-main? if "    mov [gs:152], rbp" else "    mov [rcx + 24], rbp" end say
            rc-flush
        end
    end
end

# The scope's frame entered: three cells 0, and when it is linked the
# frame put on the thread's chain with its code (except.sl's _dfr_link).
[*, scope:Scope | linked:bool] -> [*]
word dfr-frame
    let s:Scope lk in
        lk rc-st? and if s dfr-frame-linked ret end
        0 dfr-lit 0 dfr-lit 0 dfr-lit
        3 "__with_enter_3" lg-op
        3 for
            ct-tb-n @ "__wl_0_" tb-append r@ 1 - tb-dec tb-take pv-pend-set
            3 0 r@ 1 - wl-name lg-op 3 "swap" lg-op 3 "!" lg-op
        end
        3 li-with
        rc-st? if
            18 3 0 rc-put
            3 for 17 0 r@ 1 - rc-put 7 "swap" rc-put 7 "!" rc-put end
        else
            "    sub r13, 8" say
            "    mov [r13], rbp" say
            "    mov rbp, r13" say
            "    sub r13, 24" say
            3 for pop-rax "    mov [rbp - " put r@ 8 * put-dec "], rax" say end
        end
        wdepth wdepth @ 1 + !
        wdepth @ s.withs!
        lk if
            new-label
            let lb in
                1 s.linked! lb s.landing!
                1 0 0 lg-op
                rc? if rc-flush end
                "    lea rax, [rel " put lb put-label "]" say
                push-rax
                "_dfr_link" dfr-call
            end
        end
    end
end

# A scope (0 a definition's body, 1 a let block's, 2 a loop's
# body) begins.
[* | kind:int] -> [*]
word dfr-scope-open
    let kind in
        dsc-tab @ 0 == if 65536 Scope.size * halloc dsc-tab! end
        dsc-n @ 65536 >= if "[parser-defer-invalid] blocks nested too deep (65536 at most)" fail-tok end
        dsc-n @ dsc-rec
        let s:Scope in
            dfr-n @ s.defers! ctl-n @ s.block! 0 s.withs! 0 s.linked! 0 s.count! 0 s.landing! 0 s.has!
            dsc-word @ s.outer! dfr-text s.end.addr over ! 2drop
            # (a definition or an inline word read in a defer's body is not of it)
            dfr-how @ s.how!
            kind 0 == if dsc-n @ dsc-word! 0 dfr-how! end
            1 dsc-n+!
            dsc-n @ 1 == if 0 dfr-clear-in! end
            dfr-force @ dup if
                0 dfr-force!
                dfr-scan
                let has cond thr in
                    thr cond or if s thr dfr-frame end
                end
                1 s.has!
                # (an arena-scope's: its arena opened, closed as by a defer)
                1 == if "arena_scope_open" dfr-call s 1 dfr-add end
            else
                drop
                dfr-ahead? if
                    dfr-scan
                    let has cond thr in
                        has s.has!
                        has thr and cond or if s has thr and dfr-frame end
                    end
                end
            end
        end
    end
end

# The token is in the text a set body gave (kept: read again as a file's).
[*] -> [* | bool]
word sb-text?
    sb-pa @ and-if tok @ sb-pa @ >= tok @ sb-pe @ < and end
end

# The token is in the source, or in the expansion the scope's code is in:
# read by the scope's scan, and there as long as the scope is open; or in
# the text of a defer's body, read again where another expansion leaves.
[* | scope:Scope] -> [* | bool]
word dfr-seen?
    mdepth @ 0 == sb-text? or if drop 1 ret end
    Scope.end@ src-end @ == src-end @ dfr-end @ == or
end

# `defer BODY end` read: its body's place kept for the scope (its tokens
# passed over), its bit set in the scope's mask when it has one.
[*] -> [*]
word dfr-site
    "defer" dfr-place-check
    "defer" dfr-scope-check
    dsc-n @ 1 - dsc-rec 0 dfr-add
    dfr-skip
end

# The error "'NAME' MSG" at the token, an immediate word's at its use.
[*, name-addr:ptr, name-n:int, msg-addr:ptr | msg-n:int] -> [*]
word dfr-fail
    ct-tb-n @
    let na nn ma mn sb in
        "[parser-defer-invalid] '" tb-append na nn tb-append "' " tb-append ma mn tb-append
        sb tb-take str-text
        emit-src @ dsp-file @ and if
            raised-note
            dsp @ addr-file if dg-col dsp @ col-of ! dg-len dsp @ dsp-len @ cp-count ! dg-line dsp-line @ ! else ct-op-loc 0 ! end
            0 0 dsp-file @ dsp-line @ fail-at
        end
        fail-tok
    end
end noreturn

# An error where the form NAME cannot be: outside a definition, in a
# macro's expansion.
[*, name-addr:ptr | name-n:int] -> [*]
word dfr-place-check
    dsc-n @ 0 == if "outside a definition" dfr-fail end
    dsc-n @ 1 - dsc-rec dfr-seen? not if "in a macro's expansion: write it in the source" dfr-fail end
    2drop
end

# An error for the form NAME in a block that may not run, of a scope
# without a mask.
[*, name-addr:ptr | name-n:int] -> [*]
word dfr-scope-check
    dsc-n @ 1 - dsc-rec
    let s:Scope in
        ctl-n @ s.block@ > s.withs@ 0 == and if
            "inside a block its scope's scan ahead did not see (a block compile-time code made): put it in a let block there" dfr-fail
        end
    end
    2drop
end

# The name of the immediate word running.
[*] -> [*, addr:ptr | n:int]
word emit-src-word emit-src @ dup if WordRun.entry@ dup Entry.name@ swap Entry.name_len@ else drop "ct-scope-on-exit" end end

# ct-scope-on-exit: the tokens (a list, kept) a defer's body of the
# innermost scope, the defer at the immediate word running.
[* | tokens:CtList] -> [*]
word dfr-on-exit
    ct-target @ if emit-src-word "in compile-time code: write the cleanup out where the code leaves" dfr-fail end
    emit-src-word dfr-place-check
    dsc-n @ 1 - dsc-rec Scope.has@ 0 == if
        emit-src-word "in a scope with no 'defer' in its text: open a block with \"exits\" set for it" dfr-fail
    end
    emit-src-word dfr-scope-check
    dsc-n @ 1 - dsc-rec swap dfr-add
end

# A defer of the scope recorded here: the one being read (close 0), an
# arena-scope's arena_scope_close (1), or tokens (a list); its bit set in
# the scope's mask when it has one.
[*, scope:Scope | close:any] -> [*]
word dfr-add
    let s:Scope cl in
        s.count@ 64 >= if "[parser-defer-invalid] more than 64 defers in one scope" fail-tok end
        dfr-tab @ 0 == if 64 dfr-cap! 64 Defer.size * halloc dfr-tab! end
        dfr-n @ dfr-cap @ >= if dfr-cap @ 2 * dfr-cap! dfr-tab @ dfr-cap @ Defer.size * hrealloc dfr-tab! end
        dfr-n @ dfr-rec
        let r:Defer in
            cl not if r.at.addr lex-save end
            tok-count @ r.tokens!
            ctl-n @ s.block@ > r.in_block!
            s.count@ r.bit!
            nlocals @ r.locals! li-n @ r.loops!
            cl r.close!
            cl 1 == if 0 else dfb-new end r.body!
            # (compile-time code's: at its word)
            cl 1 > emit-src @ and if
                emit-src @ dfb-tab @ dfb-n @ 1 - DeferBody.[]
                let o:WordRun b:DeferBody in
                    o.file@ b.file! o.line@ b.line! o.col@ b.col! o.len@ b.len!
                end
            end
            1 s.count+!
            1 dfr-n+!
            # (its bit: the defers of a scope with a frame that ran)
            s.withs@ if
                rc-st? wdepth @ s.withs@ == and r.bit@ 31 < and if
                    # (one instruction; the log has the ops it is)
                    ct-tb-n @ "__wl_0_2" tb-append tb-take pv-pend-set
                    3 0 2 wl-name lg-op 3 "dup" lg-op 3 "@" lg-op 1 1 r.bit@ shl 0 lg-op 3 "bor" lg-op 3 "!" lg-op
                    rc-flush
                    "    or qword [rbp - 24], " put 1 r.bit@ shl put-dec nl
                else
                    s 2 dfr-cell "dup" dfr-call "@" dfr-call 1 r.bit@ shl dfr-lit "bor" dfr-call "!" dfr-call
                end
            end
        end
    end
end

# Past a defer's body (its end read), which has no ret, ?ret, break,
# continue or defer.
[*] -> [*]
word dfr-skip
    0 -1
    let depth elm in
        begin
            token
            tok-len @ 0 == if "[parser-defer-invalid] 'defer' without 'end'" fail end
            "ret" tok= "?ret" tok= or "break" tok= or "continue" tok= or "defer" tok= or "?fail" tok= or if
                ct-tb-n @
                let sb in
                    "[parser-defer-invalid] '" tb-append tok @ tok-len @ tb-append "' in a defer's body (it runs where its scope is left)" tb-append
                    sb tb-take str-text fail-tok
                end
            end
            depth elm blk-step elm! dup depth! 0 < if break end
        again
    end
end

# A block's token passed: the blocks open in it (-1: the token is the
# block's own end), and the depth an elif waits for its if at (-1: none).
[*, depth:int | elm:int] -> [*, depth:int | elm:int]
word blk-step
    let depth elm in
        "elif" tok= if depth dup ret end
        "if" tok= if elm depth == if depth -1 else depth 1 + elm end ret end
        "while" tok= "for" tok= or "begin" tok= or "match" tok= or block-opener? or if
            depth 1 + elm ret
        end
        "end" tok= "again" tok= or if depth 1 - elm ret end
        depth elm
    end
end

# The locals from..to-1 not found by name (a defer's body sees the names
# of its place), or found again (unhide: dfr-show).
[*, from:int | to:int] -> [*]
word dfr-hide
    let a b in
        a b < if b a - for a r@ 1 - + locals entry Local.name_len.addr dup @ 0x4000000000000000 bor ! end end
    end
end
[*, a:int | b:int] -> [*]
word dfr-show
    let a b in
        a b < if b a - for a r@ 1 - + locals entry Local.name_len.addr dup @ 0x3fffffffffffffff band ! end end
    end
end

# The same for the names of the for loops from..to-1 (hidden or found again).
[*, from:int, to:int | hide:bool] -> [*]
word dfr-loops
    let a b hide in
        b a - 0 max for i in
            a i + li-rec Loop.name_len.addr dup @ hide if 0x4000000000000000 bor else 0x3fffffffffffffff band end !
        end
    end
end

# The defer at the token's body to check (dfr-check-bodies), its number + 1.
[*] -> [* | n:int]
word dfb-new
    dfb-tab @ 0 == if 64 dfb-cap! 64 DeferBody.size * halloc dfb-tab! end
    dfb-n @ dfb-cap @ >= if dfb-cap @ 2 * dfb-cap! dfb-tab @ dfb-cap @ DeferBody.size * hrealloc dfb-tab! end
    dfb-tab @ dfb-n @ DeferBody.[]
    let b:DeferBody in
        -1 b.first! -1 b.end! file @ b.file! tok-at b.col! b.line! 5 b.len!
    end
    1 dfb-n+!
    dfb-n @
end

# Each defer's body, as logged at its first place, `[*] -> [*]`: an error
# at the defer when its effect is known and another.
[*] -> [*]
word dfr-check-bodies
    dfb-n @ for
        dfb-tab @ dfb-n @ r@ - DeferBody.[]
        let b:DeferBody in
            b.first@ 0 >= b.end@ b.first@ > and if
                0 lg-buf b.first@ + b.end@ b.first@ - LogOp.size / fx-follow-ops
                let k net needs in
                    k 1 == net 0 != needs 0 > or and if
                        ct-tb-n @
                        let sb in
                            "[parser-defer-effect] a defer's body must leave the stack as it found it ([*] -> [*]): this one " tb-append
                            needs 0 > if "takes " tb-append needs tb-dec needs 1 == if " value" else " values" end tb-append " from below it" tb-append
                            else "changes it by " tb-append net tb-sdec end
                            dg-col b.col@ ! dg-len b.len@ ! dg-line b.line@ !
                            sb tb-take str-text 0 0 b.file@ b.line@ fail-at
                        end
                    end
                end
            end
        end
    end
    0 dfb-n!
end

# Defer i's body compiled here (its tokens read again).
[* | i:int] -> [*]
word dfr-expand
    dfr-rec
    dup Defer.close@ 1 == if drop "arena_scope_close" dfr-call ret end
    LexState.size halloc tok-count @ blk-type @ nlocals @ sb-pa @ sb-pe @ dfr-rep @ dfr-end @
    let r:Defer sv otc obt onl opa ope orp oen in
        sv lex-save
        r.close@ if
            # (read as the source's text: a scope in it is scanned as one)
            2 r.close@ cpush b-inject
            sb-pa cur @ ! sb-pe src-end @ ! 1 dfr-rep!
        else
            r.at.addr lex-load
        end
        src-end @ dfr-end!
        tok-count r.tokens@ !
        # (an `as` before it is none of this code's, whose tokens are counted from there again)
        0 kd-as-at!
        r.locals@ onl dfr-hide
        li-n @ let oli in
        r.loops@ oli 1 dfr-loops
        blk-type 8 !
        # (its first place with ops logged: they are checked as [*] -> [*])
        r.body@ dup if 1 - dfb-tab @ swap DeferBody.[] end
        let b:DeferBody in
            b if b.first@ 0 < b.first@ b.end@ == or lg-on @ and lg-mute @ 0 == and lg-full @ 0 == and not if 0 b! end end
            b if lg-n @ b.first! end
            -1 2 0 block-body expect-end
            b if lg-n @ b.end! end
        end
        r.locals@ onl dfr-show
        r.loops@ oli 0 dfr-loops
        end
        # (what its immediate words injected is not there the next time)
        r.tokens@ tok-count @ pl-forget
        sv lex-load sv hfree
        sb-pa opa ! sb-pe ope ! orp dfr-rep! oen dfr-end!
        tok-count otc ! blk-type obt ! 0 kd-as-at!
    end
end

# The scope's defers so far compiled, the latest first: those that may
# not have run (all: each) tested with the mask.  A linked scope is on the
# chain until its last defer is to run, each one's bit cleared before it:
# when one throws, the throw runs those left.
[*, scope:Scope | all:int] -> [*]
word dfr-run
    let s:Scope all in
        s dsc-tab @ - Scope.size / 1 + dup dsc-n @ < if dsc-rec Scope.defers@ else drop dfr-n @ end
        s.defers@
        let hi lo in
            hi lo > not if all not if s dfr-unlink end end
            hi lo - for
                lo r@ 1 - +
                dup dfr-rec
                let i r:Defer in
                    i lo == hi lo 1 + > all not or and if s dfr-unlink end
                    all r.in_block@ or s.withs@ 0 != and if
                        new-label
                        let no in
                            s 2 dfr-cell "@" dfr-call 1 r.bit@ shl dfr-lit "band" dfr-call
                            no 1 pv-name 4 no lg-lab no branch
                            i lo > if s r dfr-ran end
                            i dfr-expand
                            6 no lg-lab no def-label
                        end
                    else
                        i lo > if s r dfr-ran end
                        i dfr-expand
                    end
                end
            end
        end
    end
end

# The defer's bit cleared in a linked scope's mask.
[*, scope:Scope | defer:Defer] -> [*]
word dfr-ran
    let s:Scope r:Defer in
        s.linked@ not if ret end
        s 2 dfr-cell "dup" dfr-call "@" dfr-call 1 r.bit@ shl bnot dfr-lit "band" dfr-call "!" dfr-call
    end
end

# A linked scope off the thread's chain (core.sl's _dfr_head!, written out
# in a definition's ops: the log has its ops).
[* | scope:Scope] -> [*]
word dfr-unlink
    dup Scope.linked@ not if drop ret end
    rc-st? not if 0 dfr-cell "@" dfr-call "_dfr_head!" dfr-call ret end
    wdepth @ over Scope.withs@ -
    let s dd in
        ct-tb-n @ "__wl_" tb-append dd tb-dec "_0" tb-append tb-take pv-pend-set
        3 dd 0 wl-name lg-op 3 "@" lg-op 3 "_dfr_head!" lg-op
        rc-flush
        dd 0 == if
            "    mov rax, [rbp - 8]" say
        else
            "    mov rax, rbp" say
            dd for "    mov rax, [rax]" say end
            "    mov rax, [rax - 8]" say
        end
        "rax" dfr-chain!
        rc-flush
    end
end

# The scopes from the innermost to scope `to` left (how: dfr-how's ret,
# ?ret, break, continue): their defers run.
[*, to:int | how:int] -> [*]
word dfr-leave
    dfr-how @ swap dfr-how!
    dsc-n @ rot tuck - 0 max
    let was to k in
        k for
            to r@ 1 - + dsc-rec
            let s in
                s 0 dfr-run
            end
        end
        was dfr-how!
    end
end

# The scope's end: its defers run, its code for a throw after it, its
# frame left.
[* | ending:int] -> [* | ending:int]
word dfr-scope-close
    dsc-n @ 1 - dsc-rec
    let s:Scope in
        1 dfr-how!
        s 0 dfr-run
        s.linked@ if
            new-label
            let skip in
                lg-mute lg-mute @ 1 + !
                skip jump
                s.landing@ def-label
                rc? if rc-flush end
                # (called with the frame on the data stack, as `call` does)
                "    push rbp" say
                "    mov rbp, [r12]" say
                "    add r12, 8" say
                "    push r13" say
                "    lea r13, [rbp - 24]" say
                dfr-n @ s.defers@ - 1 > if
                    # (on the chain again until the last defer: see dfr-run)
                    "rbp" dfr-chain!
                end
                6 dfr-how!
                s 1 dfr-run
                "    pop r13" say
                "    pop rbp" say
                "    ret" say
                skip def-label
                lg-mute lg-mute @ 1 - !
            end
        end
        s.withs@ if
            3 "__with_leave" lg-op
            1 unwind
            wdepth wdepth @ 1 - !
        end
        s.how@ dfr-how!
        s.defers@ dfr-n!
        s.outer@ dsc-word!
        -1 dsc-n+!
    end
end

# `arena-scope BODY end`: BODY a scope (as a let block's) with an arena
# of its own, arena.sl's arena_scope_open at its start, its
# arena_scope_close run as a defer's body is.
[*] -> [*]
word compile-arena-scope
    dsc-n @ 0 == if "[parser-defer-invalid] 'arena-scope' outside a definition" fail-tok end
    dsc-n @ 1 - dsc-rec dfr-seen? not if "[parser-defer-invalid] 'arena-scope' in a macro's expansion: write it in the source" fail-tok end
    "arena_scope_open" find-name 0 == if "[parser-defer-invalid] 'arena-scope' needs arena.sl: import arena.sl" fail-tok end
    1 dfr-force!
    blk-type 9 !
    -1 2 0 block-body expect-end
end

# The scope a block's body is (see dfr-scope-open), -1 for none.
[*, blk-type:int | kind:int] -> [* | scope:int]
word dfr-kind
    let bt k in
        k 0 == if 0 ret end
        bt is? [4 | 7 | 9] if 1 ret end
        bt is? [1 | 2 | 3] if 2 ret end
        -1
    end
end

# A return from an inline word read in place of its call: the scopes, with
# frames and for loops it opened left as compile-ret leaves the
# definition's, then past the copy.
[* | how:int] -> [*]
word inline-ret
    dsc-n @ if dsc-word @ swap dfr-leave else drop end
    li-floor @ li-ret-cells
    let k c in
        wdepth @ inl-wd @ - unwind
        k if
            rc? if
                29 k c rc-put
            else
                "    add r13, " put c 8 * put-dec nl
            end
            li-rd li-rd @ c - !
        end
    end
    inl-end @ 0 == if new-label inl-end! end
    inl-end @ jump
    li-dead 1 !
end

# A return from the word: its let frames left, and the counters of its
# for loops outside them dropped (a for_drop each in the log; cells >r
# moved stay); early (?ret's), its ret the checker's ?ret path.  The
# defers of the scopes left run first.
[* | early:int] -> [*]
word compile-ret
    inl-on @ if if 3 else 2 end inline-ret ret end
    let early in
        dsc-n @ if dsc-word @ early if 3 else 2 end dfr-leave end
        wdepth @ lg-leaves
        li-dflr @ li-ret-cells
        let k c in
            c for 15 lg-op0 end
            early if 9 1 0 lg-op else 9 lg-op0 end
            wdepth @ unwind
            k if
                rc? if
                    29 k c rc-put
                else
                    "    add r13, " put c 8 * put-dec nl
                end
            end
        end
        li-dead 1 !
        rc-st? if 14 0 0 rc-put ret end
        checks-ret
        "    ret" say
    end
end

# A call ?ret or ?fail is made of, logged as the word's name.
[* | entry:Entry] -> [*]
word qx-call
    dup Entry.name@ over Entry.name_len@ 3 rot rot lg-op
    call-entry
end

# ?ret's and ?fail's test, `dup 0 < if`: the label past their code.
[*] -> [* | label:int]
word qx-test
    "dup" find-name "<" find-name
    let d lt in
        d 0 == lt 0 == or if
            "[parser-early-return-invalid] '?ret' and '?fail' test the value on top with the stdlib's dup and <: import stdlib/core.sl" fail-tok
        end
        d qx-call
        1 0 0 lg-op 0 push-value
        lt qx-call
        new-label
        let no in
            no 1 pv-name
            4 no lg-lab
            no branch
            no
        end
    end
end

# Past ?ret's or ?fail's code.
[* | label:int] -> [*]
word qx-end
    let no in
        6 no lg-lab
        no def-label
        cov-here
    end
end

# `?ret`, [* | r] -> [* | r]: the word returns r at once when it is
# negative (`dup 0 < if ret end`, its for loops' counters dropped).
[*] -> [*]
word compile-qret
    qx-test li-rd @ 1 compile-ret li-rd swap ! qx-end
end

# `?fail "msg"`, [* | r] -> [* | r]: an error record of r and the
# message thrown when r is negative (`dup 0 < if "msg" err_new throw
# end`, except.sl's).
[*] -> [*]
word compile-qfail
    token
    tok-len @ 0 > and-if tok @ u8@ '"' == end not if
        "[parser-early-return-invalid] '?fail' takes its message, a string literal after it: ?fail \"message\"" fail-tok
    end
    "err_new" find-name "throw" find-name
    let en th in
        en 0 == th 0 == or if
            "[parser-early-return-invalid] '?fail' throws with except.sl's err_new and throw: import stdlib/except.sl" fail-tok
        end
        qx-test
        let no in
            tok @ tok-len @ pv-string-text pv-pend-set
            2 lg-op0 push-string
            en qx-call th qx-call
            no qx-end
        end
    end
end

# An elif chain's if (m) whose end closes the chain's block too:
# its end label is not placed, its jumps going to the chain's next label
# placed (the chain has one end label, its first if's).
[* | m:int] -> [* | bool]
word if-chain-skip?
    and-if last-merged @ or-if peek-token "end" s= end end
end

# An if's end not placed, its jumps (from op first on)
# going to the next label placed.
[*, label:int | first:int] -> [*]
word if-pend-add
    if-pendn @ if-pendcap @ >= if
        if-pendcap if-pendcap @ 2 * 16 max !
        if-pend @ 0 == if if-pendcap @ PendingIf.size * halloc else if-pend @ if-pendcap @ PendingIf.size * hrealloc end
        if-pend swap !
    end
    if-pend @ if-pendn @ PendingIf.[]
    let l s p:PendingIf in
        l p.label! s p.first!
    end
    if-pendn if-pendn @ 1 + !
end

# The jumps to the if ends not placed made jumps to label.
[* | label:int] -> [* | label:int]
word if-pend-resolve
    if-pendn @ for
        if-pend @ r@ 1 - PendingIf.[]
        let to p:PendingIf in
            p.first@
            while dup rc-n @ < do
                rc-ops @ over CodeOp.[]
                dup CodeOp.kind@ 9 == over CodeOp.x@ p.label@ == and if to CodeOp.x! else drop end
                1 +
            end
            drop
            to
        end
    end
    if-pendn 0 !
end

[* | int] -> [*]
word def-label
    pt-blocks @ pt-block!
    rc-st? if if-pendn @ if dup li-pend-join if-pend-resolve end dup li-label 10 swap 0 rc-put ret end
    dup li-label
    put-label ":" say
end

[* | int] -> [*]
word jump
    dup li-jump
    rc-st? if 9 swap 0 rc-put ret end
    "    jmp " put put-label nl
end

# A push of rax right before is taken back instead (rax holds the value).
[*] -> [*]
word pop-rax
    rc? if 2 0 0 rc-put ret end
    on @ pushed @ == if
        unpush
    else
        "    mov rax, [r12]" say
        "    add r12, 8" say
    end
end

[*] -> [*]
word push-rax
    rc? if 1 0 0 rc-put ret end
    push-at on @ !
    "    sub r12, 8" say
    "    mov [r12], rax" say
    pushed on @ !
end

# Pop, and to the label when it was 0.
[* | label:int] -> [*]
word branch
    pt-blocks @ pt-block!
    dup li-goto
    rc-st? if 8 swap 0 rc-put ret end
    pop-rax
    "    test rax, rax" say
    "    jz " put put-label nl
end

# The token can name a local or a const: a letter or _, then
# letters, digits, _ and the extra byte (any byte of a UTF-8 sequence
# counting as a letter).
[* | extra:int] -> [* | bool]
word name?
    tok @ u8@ dup is_alnum? swap '_' == or tok @ u8@ 0x7f > or
    tok @ u8@ digit-value 10 < not and
    swap
    let extra in
        tok-len @ for
            tok @ tok-len @ + r@ - u8@
            let c in
                c is_alnum? c '_' == or c 0x7f > or c extra == or and
            end
        end
    end
end

# The token is a name (name?) after the ALIAS. of its file's import, which may
# have other characters (a plugin's, `lint-NAME.`).
[*] -> [* | bool]
word aliased-name?
    file @ dup if File.alias_len@ end tok @ tok-len @
    let k a n in
        k 0 == k 1 + n >= or if 0 ret end
        a k file @ File.alias@ k s= a k + u8@ '.' == and not if 0 ret end
        tok a k + 1 + ! tok-len n k - 1 - !
        0 name?
        tok a ! tok-len n !
    end
end

# A word's label, w_ and its name: letters, digits and _ as they
# are, any other byte as _ and its two hex digits (two names one label:
# label-clash-check's error).
[*, addr:ptr | n:int] -> [*]
word put-name "w_" put put-mangled end

# The name in a label: letters, digits and _ as they are, another byte as _
# and its two hex digits, _ before a digit that starts it, a for no name.
[*, addr:ptr | n:int] -> [*]
word put-mangled
    let a n in
        n 0 == if
            "a" put ret
        end
        a u8@ is? ['0'..'9'] if
            "_" put
        end
        n for
            a n + r@ - u8@
            let c in
                c is_alnum? c '_' == or if
                    c emit
                else
                    '_' emit c 4 shr hex_char emit c 15 band hex_char emit
                end
            end
        end
    end
end

[* | value:any] -> [*]
word push-value
    rc? if
        lit-val over ! lit-at on @ !
        3 swap 0 rc-put
        lit-end on @ !
        ret
    end
    lit-val over !
    lit-at on @ !
    "    mov rax, " put put-hex nl
    push-rax
    lit-end on @ !
end

[*] -> [*]
word push-string decode-string push-bytes end

# A string of those bytes (a NUL after them).
[*, addr:ptr | n:int] -> [*]
word push-bytes
    over over string-index
    rc-st? if rot drop 16 swap rot rc-put ret end
    "    lea rax, [rel S" put put-dec "]" say
    push-rax
    push-value drop
end

# The string's label number, S<k> (its bytes, a NUL after
# them, are written once; with --no-string-dedup each literal has its own).
[*, addr:ptr | n:int] -> [* | k:int]
word string-index
    let a n in
        embeds @ if
            a embed-of as Embed
            let r:Embed in
                r if
                    r.label@ 0 == if a n string-add 1 + r.label! end
                    r.label@ 1 - ret
                end
            end
        end
        opt-nodedup @ if a n string-add ret end
        sl-used @ 2 * sl-cap @ >= if sl-grow end
        a n sl-find
        let i in
            sl-tab @ i 8 * + @ dup if 1 - ret end drop
            sl-tab @ i 8 * + nstrings @ 1 + !
            sl-used sl-used @ 1 + !
            a n string-add
        end
    end
end

# A new literal's number.
[*, addr:ptr | n:int] -> [* | k:int]
word string-add
    nstrings @ strings entry
    let a n e:Text in
        a e.at! n e.len!
    end
    nstrings @ nstrings nstrings @ 1 + !
end

# The slot of the literal with these bytes, or the empty one where it
# goes (a slot of a number past the literals there are passed over).
[*, addr:ptr | n:int] -> [* | slot:int]
word sl-find
    let a n in
        0xcbf29ce484222325 a n fnv-bytes sl-cap @ 1 - band
        let i in
            begin
                sl-tab @ i 8 * + @
                dup 0 == if drop i ret end
                1 -
                dup nstrings @ < if
                    strings entry text-of a n s= if i ret end
                else
                    drop
                end
                i 1 + sl-cap @ 1 - band i!
            again
        end
    end
end

# The hash of the literals twice as large (4096 slots at first; as large
# as it is when most of the slots taken are of literals undone since), the
# literals there are placed in it again.
[*] -> [*]
word sl-grow
    sl-tab @ if sl-tab @ hfree end
    sl-cap @ nstrings @ 4 * over < if else 2 * end 4096 max
    dup sl-cap swap !
    8 * dup halloc dup rot 0 fill-bytes sl-tab swap !
    sl-used nstrings @ !
    nstrings @ for
        nstrings @ r@ -
        let k in
            # (an embedded file is no literal's text)
            embeds @ and-if k strings entry Text.at@ embed-of end not if
                k strings entry text-of sl-find
                8 * sl-tab @ + k 1 + !
            end
        end
    end
end

# Leave n let frames.
[* | n:int] -> [*]
word unwind
    dup li-unwind
    rc-st? if for 19 0 0 rc-put end ret end
    for
        "    mov r13, rbp" say
        "    mov rbp, [r13]" say
        "    add r13, 8" say
    end
end

# The address of local i.
[* | i:int] -> [*]
word push-local
    locals entry
    let e:Local in
        rc-st? if 17 wdepth @ e.depth@ - e.cell@ rc-put ret end
        wdepth @ e.depth@ -
        dup 0 == if
            drop
            "    lea rax, [rbp - " put
        else
            "    mov rax, rbp" say
            for
                "    mov rax, [rax]" say
            end
            "    lea rax, [rax - " put
        end
        e.cell@ 1 + 8 * put-dec "]" say
        push-rax
    end
end

# The end of the line at addr (its newline, or end).
[*, addr:ptr:rsi | end:ptr:rdi] -> [* | eol:ptr:rsi]
:asm line-end {
    mov edx, 0x0a0a0a0a
    movd xmm1, edx
    pshufd xmm1, xmm1, 0
.block:                     ; 16 bytes at a time while there are as many
    lea rdx, [rsi + 16]
    cmp rdx, rdi
    ja .bytes
    movdqu xmm0, [rsi]
    pcmpeqb xmm0, xmm1
    pmovmskb eax, xmm0
    test eax, eax
    jnz .found
    mov rsi, rdx
    jmp .block
.found:
    bsf eax, eax
    add rsi, rax
    jmp .done
.bytes:
    cmp rsi, rdi
    jae .done
    cmp byte [rsi], 10
    je .done
    inc rsi
    jmp .bytes
.done:
}
;

# Without the white space around.
[*, start:ptr | end:ptr] -> [*, start:ptr | end:ptr]
word trim-span
    let s e in
        while s e < and-if s u8@ 33 < end do
            1 s+!
        end
        while e s > and-if e 1 - u8@ 33 < end do
            -1 e+!
        end
        s e
    end
end

# (for a trimmed line).
[*, start:ptr | end:ptr] -> [* | bool]
word ret-line? over - "ret" s= end

[*, s:ptr | e:ptr] -> [* | bool]
word has-rsp?
    let s e in
        0
        while s 3 + e <= do
            s "rsp" drop 3 memeq or
            1 s+!
        end
    end
end

# The line starts with a label.
[*, start:ptr | end:ptr] -> [* | bool]
word label?
    let s e in
        while s e < and-if s u8@ 32 > end do
            s u8@ ':' == if
                1 ret
            end
            1 s+!
        end
        0
    end
end

# The body without its comments (from a ; outside
# quotes to the line's end) and blank lines: the lines copied where it is
# called.
[*, addr:ptr | n:int] -> [*, addr:ptr | n:int]
word asm-uncomment
    over + ct-tb-n @
    let p e sb in
        while p e < do
            p e line-end
            let q in
                p 0
                let r qc in
                    while r q < and-if r u8@ ';' != qc or end do
                        r u8@
                        let c in
                            qc 0 == if
                                c is? ['"' | 39] if c qc! end
                            else
                                c qc == if 0 qc! end
                            end
                        end
                        1 r+!
                    end
                    while r p > and-if r 1 - u8@ 33 < end do -1 r+! end
                    r p > if
                        p r p - tb-append "\n" tb-append
                    end
                end
                q 1 + p!
            end
        end
        sb tb-take str-text
    end
end

# An :asm body copied where it is called: up to 8 lines of code, without
# labels, rsp, a jump (out of the body) or a ret before its end.
[*, addr:ptr | n:int] -> [* | bool]
word inlinable?
    over + 0 0
    let p e count rets in
        while p e < do
            p e line-end
            let q in
                p q trim-span
                let s t in
                    t s > if
                        s t ret-line? if
                            1 rets+!
                        else
                            rets 0 > if
                                0 ret
                            end
                            s t label? s t has-rsp? or if
                                0 ret
                            end
                            s u8@ is? ['j' | 'J'] if
                                0 ret
                            end
                            1 count+!
                            count 8 > if
                                0 ret
                            end
                        end
                    end
                end
                q 1 + p!
            end
        end
        1
    end
end

# The first line from p on that is not blank, trimmed,
# and where the line after it starts (s = t = next = e when there is none).
[*, p:ptr | e:ptr] -> [*, s:ptr, t:ptr | next:ptr]
word code-line
    let p e in
        begin
            p e >= if
                e e e ret
            end
            p p e line-end
            let q in
                q trim-span
                over over < if
                    q e < if
                        q 1 +
                    else
                        e
                    end
                    ret
                end
                drop drop
                q 1 + p!
            end
        again
    end
end

# Whether the body's first two lines pop the top
# into rax (addr' n': the rest of it, when they do).
[*, addr:ptr | n:int] -> [*, addr:ptr, n:int | bool]
word pops-first?
    over +
    let a e in
        a e code-line
        let s t q in
            s t over - "mov rax, [r12]" s= if
                q e code-line
                let s2 t2 q2 in
                    s2 t2 over - "add r12, 8" s= if
                        q2 e over - 1 ret
                    end
                end
            end
        end
        a e over - 0
    end
end

# The push just emitted taken back.
[*] -> [*]
word unpush
    on push-at @ !
    pushed -1 !
end

global il-names     # the labels the :asm bodies copied so far define (Text)
global il-nn        # how many
global il-ncap
global il-copy      # the number of the last copy whose labels got names of their own
global il-defs      # the labels of the body being copied, the same way
global il-dn
global il-dcap
global il-vars      # the names taken by copies (CopyName): a name code elsewhere can
                    # write (LABEL, LABEL.LOCAL), the copy's for it
global il-vn
global il-vcap

# A character of a name of the assembler's.
[* | c:int] -> [* | bool]
word il-char?
    let c in
        c is_alnum? c '_' == or c '.' == or c '$' == or c '@' == or c '#' == or c '~' == or c '?' ==  or
    end
end

# The end of the name at p.
[*, p:ptr | e:ptr] -> [* | q:ptr]
word il-name-end
    let p e in while p e < and-if p u8@ il-char? end do 1 p+! end p end
end

# Whether the body may define a label: it has a `:`, or a word of a data
# directive (`NAME dq 1`).
[*, a:ptr:rsi | n:int:rcx] -> [* | bool:rax]
:asm il-may-label? {
    xor eax, eax
    test rcx, rcx
    jle .none
.next:
    movzx edx, byte [rsi]
    cmp edx, 58
    je .may
    cmp edx, 32
    ja .on
    cmp rcx, 4
    jb .on
    mov edx, [rsi + 1]
    or edx, 0x20202020
    and edx, 0xffffff
    cmp edx, 0x757165
    je .may
    cmp edx, 0x736572
    je .may
    cmp dl, 100
    jne .on
    shr edx, 16
    cmp edx, 32
    je .may
    cmp edx, 41
    je .may
.on:
    inc rsi
    dec rcx
    jnz .next
    jmp .none
.may:
    mov eax, 1
.none:
}
;

[*, c:int, a:ptr | n:int] -> [* | bool]
word il-in? let c a n in n for i in a i + u8@ c == if 1 ret end end 0 end end

# The word makes a name before it a label without a `:`.
[*, a:ptr | n:int] -> [* | bool]
word il-directive?
    let a n in
        n 2 == if a u8@ 32 bor 'd' == if a 1 + u8@ 32 bor "bwdqtoyz" il-in? ret end 0 ret end
        n 3 == if a u8@ 32 bor 'e' == a 1 + u8@ 32 bor 'q' == and a 2 + u8@ 32 bor 'u' == and ret end
        n 4 == if a u8@ 32 bor 'r' == a 1 + u8@ 32 bor 'e' == and a 2 + u8@ 32 bor 's' == and ret end
        0
    end
end

# The name is in the table.
[*, tab:Text, count:int, a:ptr | n:int] -> [* | bool]
word il-find
    let t c a n in
        c for i in t i Text.[] text-of a n s= if 1 ret end end
        0
    end
end

# The name put in a table (its cells).
[*, a:ptr, n:int, tab:ptr, count:ptr | cap:ptr] -> [*]
word il-add
    let a n t c cap in
        c @ cap @ >= if
            cap cap @ 2 * 16 max !
            t t @ if t @ cap @ Text.size * hrealloc else cap @ Text.size * halloc end !
        end
        t @ c @ Text.[] dup a Text.at! n Text.len!
        c c @ 1 + !
    end
end

# The labels the body defines into il-defs (a $ before a name left out).
[*, addr:ptr | n:int] -> [*]
word il-labels
    over + 0 il-dn!
    let p e in
        while p e < do
            p e line-end
            let q in
                begin
                    while p q < and-if p u8@ 32 <= end do 1 p+! end
                    p q < and-if p u8@ il-char? p u8@ is_digit? not and end not if break end
                    p q il-name-end
                    let t in
                        t while dup q < and-if dup u8@ 32 <= end do 1 + end
                        let u in
                            p u8@ '$' == t p - 1 > and if p 1 + else p end
                            let nm in
                                u q < and-if u u8@ ':' == end if
                                    nm t nm - il-defs il-dn il-dcap il-add
                                    u 1 + p!
                                else
                                    u t > and-if u u q il-name-end over - il-directive? end if
                                        nm t nm - il-defs il-dn il-dcap il-add
                                    end
                                    break
                                end
                            end
                        end
                    end
                again
                q 1 + p!
            end
        end
    end
end

# The labels of il-defs noted as in the program.
[*] -> [*]
word il-note
    il-dn @ for i in
        il-defs @ i Text.[] text-of
        # (copied: the body's text may go)
        let a n in n halloc let m in a m n copy-bytes m n il-names il-nn il-ncap il-add end end
    end
end

# The names of the body's labels in this copy noted, but those of the
# labels local to a label outside it.
[*] -> [*]
word il-note-vars
    ct-tb-n @ 0 0
    let s ga gn in
        il-dn @ for i in
            il-defs @ i Text.[] text-of
            let a n in
                a u8@ '.' != if a ga! n gn! end
                gn if
                    il-vn @ il-vcap @ >= if
                        il-vcap @ 2 * 16 max il-vcap!
                        il-vars @ if il-vars @ il-vcap @ CopyName.size * hrealloc else il-vcap @ CopyName.size * halloc end il-vars!
                    end
                    2 for k in
                        ga gn tb-append
                        k if "@" tb-append il-copy @ tb-dec end
                        a ga != if a n tb-append k if "@" tb-append il-copy @ tb-dec end end
                        s tb-take str-text
                        let ta tn in
                            tn halloc let m in
                                ta m tn copy-bytes
                                il-vars @ il-vn @ CopyName.[] CopyName.name.addr k Text.[] dup m Text.at! tn Text.len!
                            end
                        end
                    end
                    1 il-vn+!
                end
            end
        end
    end
end

# The text of an inline :asm word's own body, as a copy's: its labels that
# are not local to the word are the program's too.
[*, addr:ptr | n:int] -> [*, addr:ptr | n:int]
word il-own
    2dup il-may-label? not if ret end
    2dup il-labels
    0 il-dn @ for i in il-defs @ i Text.[] Text.at@ u8@ '.' != or end
    if il-fresh end
end

# The program's code (from start on) is written, its unused words gone: a
# name whose copy went with them is a name of another copy's label.
[* | start:ptr] -> [*]
word il-alias
    il-vn @ 0 == if drop ret end
    obuf @ + obuf @ on @ + over - il-labels
    0
    let sel in
        il-vn @ for i in
            il-vars @ i CopyName.[]
            let v:CopyName in
                v.name.addr text-of
                let a n in
                    1 while dup n < and-if a over + u8@ '.' != end do 1 + end
                    n == if
                        il-defs @ il-dn @ a n il-find not
                        and-if il-defs @ il-dn @ v.copy.addr text-of il-find end sel!
                        sel if a n il-defs il-dn il-dcap il-add end
                    end
                    sel if a n put " equ " put v.copy.addr text-of say end
                end
            end
        end
    end
end

# A name of the body put in ct-tb: one the body defines with the copy's
# number after it, and each part of LABEL.LOCAL so.
[*, a:ptr | n:int] -> [*]
word il-put-name
    let a n in
        a u8@ '$' == n 1 > and if a 1 tb-append 1 a+! -1 n+! end
        il-defs @ il-dn @ a n il-find if a n tb-append "@" tb-append il-copy @ tb-dec ret end
        # (a dot past the first character)
        1 while dup n < and-if a over + u8@ '.' != end do 1 + end
        let k in
            k n < and-if il-defs @ il-dn @ a k il-find end if
                a k il-put-name a k + n k - il-put-name
            else a n tb-append end
        end
    end
end

# The text of an :asm body about to be copied: the same when it is the
# first copy with labels of these names (code outside may refer to them),
# else with names of its own for them (NAME@K).  Strings, comments and
# names it does not define stay.
[*, addr:ptr | n:int] -> [*, addr:ptr | n:int]
word il-fresh
    2dup il-may-label? not if ret end
    2dup il-labels
    il-dn @ 0 == if ret end
    0 il-dn @ for i in
        il-names @ il-nn @ il-defs @ i Text.[] text-of il-find bor
    end
    not if
        il-note
        ret
    end
    1 il-copy+!
    il-note-vars
    ct-tb-n @
    let a n s in
        a n + let e in
            while a e < do
                a u8@ let c in
                    c ';' == if
                        a e line-end let q in a q a - tb-append q a! end
                    elif c is? ['"' | '\'' | '`'] if
                        a 1 + while dup e < and-if dup u8@ dup c != swap '\n' != and end do 1 + end
                        dup e < if 1 + end
                        let q in a q a - tb-append q a! end
                    elif c il-char? if
                        a e il-name-end let q in
                            c is_digit? if a q a - tb-append else a q a - il-put-name end
                            q a!
                        end
                    else a 1 tb-append 1 a+! end
                end
            end
        end
        s tb-take str-text
    end
end

# The body's lines, but blank ones and ret.
[*, addr:ptr | n:int] -> [*]
word inline-body
    rc? if 6 rot rot rc-put ret end
    il-fresh
    on @ pushed @ == if
        pops-first? if
            unpush
        end
    end
    over +
    let p e in
        while p e < do
            p e line-end
            let q in
                p q trim-span
                over over < if
                    over over ret-line? not if
                        p q p - say
                    end
                end
                drop drop
                q 1 + p!
            end
        end
    end
end

# Where the text its body is in ends, cur being at it and file its file: a
# generated word's is in the pool, a new body's (ct-def-replace) in neither.
[* | entry:Entry] -> [* | addr:ptr]
word inline-end
    cur @ pool >= cur @ pool-free @ < and if drop pool-free @ ret end
    Entry.ct@ dup if
        cur @ file @ File.start@ >= cur @ file @ File.end@ < and not if
            dup CtBody.start@ cur @ <= over CtBody.end@ cur @ > and if CtBody.end@ ret end
        end
    end
    drop file @ File.end@
end

# An inline word's body compiled here, where its definition is
# (the caller's locals and loops hidden from it).
[* | e:Entry] -> [*]
word expand-inline-read
    let e:Entry in
        e.kind@ 3 == if
            irec-add ret
        end
        3 e.kind!
        # (--dump-cfg: the graph shows a call of it, not its ops)
        opt-cfg @ 1 == rc-st? and rc-mute @ 0 == and if rc-flush rc-n @ else -1 end
        cur @ src-end @ lineno @ file @ brk @ floor @ mfloor @ ctl-base @
        rw-off @ lab-x @ lab-n @ lab-floor @
        # (its tokens are not the input's: the word's ops are copied)
        tok-count @
        # (all in the frame: a cell more on the data stack for each copy open
        # is one that a long chain of inline words has no room for)
        li-floor @ inl-on @ inl-end @ inl-wd @ rw-snap @
        let cix oc oe ol of ob ofl omf ocb orw olx oln olf otc olif oion oie oiw osn in
            1 inl-dep+!
            inl-dep @ INL_MAX > if
                "[emission-inline-invalid] inline words use one another more than 10000 deep: make one of them a plain word" fail-tok
            end
            e.ct@ dup if rw-for-record else drop end
            lab-x new-label 1 + ! lab-floor lab-n @ !
            mfloor mdepth @ !
            ctl-base ctl-n @ !
            cur e.body@ !
            lineno e.body_n@ !
            file e.body_x@ !
            # (a generated word's text is in the pool, not in its file's)
            src-end e inline-end !
            brk -1 !
            floor nlocals @ !
            li-floor li-n @ !
            1 inl-on! 0 inl-end! wdepth @ inl-wd!
            -1 0 0 block-body expect-end
            inl-end @ if inl-end @ def-label end
            oiw inl-wd! oie inl-end! oion inl-on! li-floor olif !
            -1 inl-dep+!
            cur oc ! src-end oe ! lineno ol ! file of ! brk ob ! floor ofl ! mfloor omf !
            e lab-check
            ctl-base ocb ! rw-off orw ! osn rw-in
            lab-x olx ! lab-n oln ! lab-floor olf !
            tok-count otc !
            cix 0 >= if
                rc-flush
                cix
                let i in
                    while i rc-n @ < do
                        rc-ln @ i 8 * + i cix == if e 4 bor else dup @ -8 band 1 bor end !
                        1 i+!
                    end
                end
            end
        end
        2 e.kind!
    end
end

# (a text read on its own: none of its tokens is a place the parser
# can be put at)
[* | entry:Entry] -> [*]
word expand-inline
    pl-off @ pl-off 1 ! >r ov-in @ over ov-in! >r
    expand-inline-read
    r> ov-in! r> pl-off swap !
end

# The word's return stack check prologue (at rs-at) made a comment: the
# push and the adjustment after it.
[*] -> [*]
word rs-unprologue
    obuf @ rs-at @ +
    let a in
        a u8@ 32 == if a ';' u8! end
        a 13 + 5 "    s" s= a 13 + 5 "    a" s= or if a 13 + ';' u8! end
    end
end

# The return-stack checks of the word's returns so far made comments
# (its prologue is one: they would pop what it did not push).
[*] -> [*]
word rs-unret
    rs-at @
    let p in
        while p on @ < do
            obuf @ p +
            let a in
                on @ p - 18 >= and-if a 18 "    cmp r13, [rsp]" s= end if
                    # (the cmp, the jne and the lea after it)
                    3 for
                        obuf @ p + ';' u8!
                        while p on @ < and-if obuf @ p + u8@ '\n' != end do 1 p+! end
                        1 p+!
                    end
                else
                    while p on @ < and-if obuf @ p + u8@ '\n' != end do 1 p+! end
                    1 p+!
                end
            end
        end
    end
end

# A call of the word (or what stands for it).
[* | entry:Entry] -> [*]
word call-entry
    dup Entry.flags@ 0x1000000000000 band if dup fv-call end
    ncalls @ swap
    let ci e:Entry in
        e.name@ e.name_len@ call-add
        e dfr-taint
        lg-mute @ ft-ev @ 2 == or not if e ft-called end
        # (--ct-run-main runs main at compile time: a runtime-only word it
        # reaches is an error, see check-refs; the flag is the one at the
        # end, which compile-time code may set later)
        ct-main? if runtime-only-ref end
        # (a word with a jump is unchecked: its prologue made a comment, as it
        # may jump back past it)
        rs-on @ 1 == if
            e rq-word? if
                rs-unprologue
                rs-unret
                # (2: the checks before it still have their label)
                rs-on 2 !
            end
        end
        # (a pack's word: the program needs it seen at the end; a macro or
        # constant is expanded here)
        e own-of @ if
            e.kind@ dup 1 != swap 5 != and if
                add-ref
            end
        end
        # (an inline word compile-time code's flags made a word: called)
        e.kind@ dup 2 == e.flags@ 0x10000000000 band 0 != and if drop 0 end
        let kind in
            kind 0 == if e li-call end
            kind 4 == if
                # (expanded until the depth limit)
                ct-tb-n @
                let s in
                    exp-limit @ dup 0 == if drop 256 end
                    let lim in
                        "[macro-expansion-limit] expansion depth limit (" tb-append lim tb-dec
                        ") exceeded while expanding '" tb-append
                        e.name@ e.name_len@ tb-append "'" tb-append
                        s tb-take str-text
                        ct-tb-n @
                        let s2 in
                            "during macro expansion depth " tb-append lim tb-dec
                            s2 tb-take str-text dg-xn swap ! dg-xa swap !
                        end
                    end
                    dg-col e.body@ col-of ! dg-len 1 ! dg-line e.body_x@ 47 shr !
                    0 0 e.body_x@ 0x7fffffffffff band dg-line @ fail-at
                end
            end
            kind 1 == if
                # (a constant counts as a macro: an expansion)
                e exp-spend
                e const-announce
                # (expanded, as a macro: kept after the parse)
                e.flags@ 0x80000 bor e.flags!
                xm-want? if
                    e tok @ tok-len @ e.body@ dup e.body_n@ + now-ns macro-event
                end
                4 e.kind!
                tok e.body@ !
                tok-len e.body_n@ !
                e const-log
                e lg-const
                lg-mute lg-mute @ 1 + !
                # (its ops placed where the const is defined)
                cfg-at @ e.body_x@ cfg-at swap !
                tr @ if tr-tsc compile-token e tr-tsc rot - tr-macro-time else compile-token end
                cfg-at swap !
                lg-mute lg-mute @ 1 - !
                1 e.kind!
                ret
            end
            kind 5 == if
                e expand-macro ret
            end
            kind 6 == if
                e ct-use ret
            end
            kind 7 == if
                lg-mute @ ft-ev @ 2 == or not if e ft-called end
                # (its text noted for -O3's SSA form: the call it is)
                rc-st? if on @ e put-extern-call e ssa-ext-note 23 0 0 rc-put ret end
                e put-extern-call ret
            end
            kind 2 >= if
                # (copied where the program is written, from its ops)
                kind 2 == and-if rc-st? and-if e rc-inline-ok? end end if
                    e rc-word ci op-call-mark
                    rc-mute rc-mute @ 1 + !
                    lg-mute lg-mute @ 1 + !
                    e expand-inline
                    lg-mute lg-mute @ 1 - !
                    rc-mute rc-mute @ 1 - !
                    rc-mark on @ !
                    ret
                end
                lg-mute lg-mute @ 1 + !
                rc? rc-mute @ 0 == and if
                    rc-n @ on @ let from at in e expand-inline e from at ic-note end
                else e expand-inline end
                lg-mute lg-mute @ 1 - !
                ret
            end
        end
        rc-st? if e rc-word ci op-call-mark ret end
        # (the builtin syscall in place, as in a plain build: --debug's,
        # --annotate-asm's, --leak-check's ... code too)
        e dict == rc? and if e rc-word ret end
        # (--check-overflow: the calls it checks, see ov-apply)
        opt-ov @ rc? and if e ov-word 0 != ov-in @ ov-wraps? not and if e rc-word ret end end
        # (--check-threads: for tc-apply to find)
        opt-tc @ rc? and if e rc-word ret end
        e.asm@ 0 != if
            e.asm@ e.asm_len@ inline-body
            # (its word: another may have the name in the end, see ic-apply)
            rc? rc-mute @ 0 == and if rc-ops @ rc-n @ 1 - CodeOp.[] e CodeOp.z! end
            ret
        end
        opt-leak @ and-if e.flags@ 16 band e.label@ 0 >= and end if
            "    call LA" put e dict - Entry.size / put-dec nl ret
        end
        "    call " put e.name@ e.name_len@ put-name nl
        # (no tail position, see tail-jumps)
        e rc-kept-call? if "    nop" say end
    end
end

# here: the token's place, as "file:line:column" (the file's name without
# its directory, the column from 0)
[*] -> [*]
word put-here
    # (where the token's text came from: a macro's text, not where it was
    # expanded)
    pool-free @ tok-place
    let start l c f:File in
        f.path@ f.path_len@ over over dir-length
        let a n d in
            a d + n d - pool-append
        end
        ':' pool-byte
        l pool-dec
        ':' pool-byte
        c 0 max pool-dec
        0 pool-byte
        start pool-free @ start - 1 - push-bytes
    end
end

# In decimal, into the pool.
[* | n:int] -> [*]
word pool-dec
    dup 9 > if
        dup 10 / pool-dec
    end
    10 % '0' + pool-byte
end

# The pointer (the token, after its &) an error where main reaches
# it (1 an unknown word, 2 a compile-only one).
[* | bool] -> [*]
word ptr-ref
    add-ref
    nrefs @ 1 - refs entry
    let f e:Ref in
        -1 e.col+!
        f e.why!
    end
end

# (whether the address of an extern was taken, for an eval's text)
global ext-ptr

[*] -> [*]
word word-pointer
    tok tok @ 1 + !
    tok-len tok-len @ 1 - !
    find-word
    dup 0 == if
        drop add-ref
        # (at the &; a pointer, no call the optimizer may take)
        nrefs @ 1 - refs entry
        let r:Ref in -1 r.col+! 1 r.data! end
    else
        dup Entry.name@ over Entry.name_len@ call-add
        # (an inline word whose address is taken: it is emitted)
        dup Entry.flags.addr dup @ 0x1000000 bor !
        dup extern? if 1 ext-ptr! end
        dup Entry.kind@
        let e:Entry k in
            # (a const's or macro's address is an unknown word, a compile-only
            # word's an error, where the program would take it)
            k is? [1 | 4 | 5] if
                1 ptr-ref
            else
                k 6 == if
                    # (an immediate word is a runtime word too: read again as
                    # one after the input, see lib-reread)
                    e.flags@ 5 band 1 == if
                        e.flags.addr dup @ 0x400000000 bor !
                        ptr-reread 1 !
                    else
                        taints e dict - Entry.size / Taint.[] Taint.has@ not if
                            2 ptr-ref
                        end
                    end
                end
            end
        end
    end
    # (the push of a label; in a plain build one op, of the ops between 22 and
    # 23, the 22 noting it for the call-site checks)
    rc-st? if 22 1 tok @ tok-len @ ct-str rc-put end
    "    ; push " put tok @ tok-len @ put-name nl
    "    sub r12, 8" say
    "    lea rax, [rel " put tok @ tok-len @ put-name "]" say
    "    mov [r12], rax" say
    rc-st? if 23 0 0 rc-put end
end

# ---- Blocks ----------------------------------------------------------------
#
# compile-body compiles tokens up to the one that ends them and gives which
# it was: 0 end, 1 else, 2 do, 3 again, 4 the file's end, 5 the [ of a
# match clause, 6 =>.

# `elif` closes a branch as `else` does (compile-body's 1) and makes the
# next if of its block's level (blocks in the condition between them
# passed over) continue the chain, which one end closes (an if after an
# else is a block of its own, with its own end).  The parsers and their
# scans mark an elif's level with -2.
global elif-read    # the token that ended the block just read was an elif

# An if's or else's block by its frame's line: -1 an if's, -2 an elif's.
[* | line:int] -> [*, addr:ptr | n:int]
word if-block-name
    dup -1 == if drop "if" ret end
    -2 == if "elif" ret end
    "else"
end

# The block of the elif open ended before an if continued its chain.
[*] -> [*]
word elif-no-if
    ctl-fr ctl-n @ 1 - BlockFrame.[] ct-tb-n @
    let f:BlockFrame s in
        "[parser-control-mismatch] 'elif' at " tb-append f.line@ tb-dec ":" tb-append f.col@ tb-dec
        " has no 'if' before this '" tb-append tok @ tok-len @ tb-append
        "': write 'elif <condition> if <body>'" tb-append
        s tb-take str-text fail-tok
    end
end noreturn

# An error at the token, one of a body compile-time code gave: where that
# is placed (an error at another place stays there).
[*, file:File | line:int] -> [*, file:File | line:int]
word body-fail-place
    let f l in
        tok @ bd-read-a @ >= tok @ bd-read-e @ <= and f file @ == and l tok-line @ == and if
            tok @ body-place
            let p g in
                g if
                    dg-col p col-of ! dg-len 1 ! dg-line g p file-line-of !
                    g dg-line @ ret
                end
            end
        end
        f l
    end
end

# The last token, one of a body compile-time code gave: where that body's
# last token that has a place is.
[*] -> [*]
word eof-placed
    bd-read-e @ 0 == if ret end
    dsp @ ltok @
    let a l in
        a bd-read-a @ >= a bd-read-e @ <= and if
            a body-place let p f in
                f if dsp p ! dsp-file f ! dsp-line f p file-line-of ! dsp-len 1 ! end
            end
        end
        l bd-read-a @ >= l bd-read-e @ <= and if
            l body-place let p f in
                f if ltok p ! ltok-file f ! ltok-line f p file-line-of ! ltok-len 1 ! end
            end
        end
    end
end

[* | addr:ptr] -> [*, addr:ptr | file:File]
word body-place
    let a in
        while a bd-read-a @ > and-if a ao-find 0 == end do -1 a+! end
        a addr-place swap
    end
end

# The file ended in a definition: what is reported (the definition, and any blocks open in it, at the last
# token).
[*] -> [*]
word eof-errors
    hab-end-fail
    eof-placed
    ltok-file @ 0 == if
        "unclosed definition at EOF" fail
    end
    # (published to compiler.error's handlers, as terminal: one failing is
    # reported after it)
    eof-at rec-ln swap ! rec-f swap ! 2drop
    dg-n @
    "unclosed definition at EOF" ct-str 1 "parser-definition-unclosed" "parser_error" rec-terminal
    rec-f 0 !
    dg-n @
    elif-help
    "unclosed definition at EOF" eof-at dg-error 2drop
    dg-first
    # (a private block open: its error next)
    ns-eof-check
    ctl-n @ ctl-base @ 1 + > lst-n @ 0 > or if
        eof-at rec-ln swap ! rec-f swap ! 2drop
        dg-n @
        "unclosed control structure at EOF" ct-str 1 "parser-control-unclosed" "parser_error" rec-terminal
        rec-f 0 !
        dg-n @
        frame-note
        "[parser-control-unclosed] unclosed control structure at EOF" eof-at dg-error 2drop
        dg-first
    end
    dg-finish
end

# The definition read has an if on an else's line, a block of its own:
# the help of an error of an end too few, for code written when such an if
# continued the else's chain.
[*] -> [*]
word elif-help
    elif-hint @ 0 == if ret end
    ct-tb-n @
    let s in
        "did you mean `elif`? the `if` at " tb-append elif-hint @ tb-dec ":" tb-append elif-hint-col @ tb-dec
        " after an `else` is a block of its own, which needs its own `end`; `elif` continues the chain" tb-append
        s tb-take str-text help+
    end
end

# The error reported last (from end on) before what was reported since
# start (its compiler.error handlers' notes): an error published as terminal
# is reported when it is found, before they run.
[*, start:int | end:int] -> [*]
word dg-first
    let sn mn in
        mn sn > if
            dg-buf sn + dg-buf 0x800000 + mn sn - copy-bytes
            dg-buf mn + dg-buf sn + dg-n @ mn - copy-bytes
            dg-buf 0x800000 + dg-buf sn + dg-n @ mn - + mn sn - copy-bytes
        end
    end
end

# Where the errors at the input's end are: the last token the parser
# dispatched (not one a form read past it, as a definition's name), else the
# last read.
[*] -> [*, ptr|0, int, file:any | line:int]
word eof-at
    dsp-file @ 0 == dsp-len @ 0 == or if ltok-at ret end
    dg-col dsp @ col-of ! dg-len dsp-len @ ! dg-line dsp-line @ ! dg-noctx 1 !
    0 0 dsp-file @ dsp-line @
end

# The ending a block wanted (its frame, just closed, at
# ctl-n).
[*, ending:int | wanted:int] -> [*]
word expect
    let ending wanted in
        ending wanted == if
            ret
        end
        ctl-n ctl-n @ 1 + !
        ending 4 == if
            eof-errors
        end
        ending 0 == if
            hab-end-fail
            wanted 2 == if
                "[parser-control-mismatch] 'while' loop has no 'do': write 'while <condition> do <body> end'" fail-tok
            end
            wanted 3 == if
                "[parser-control-mismatch] 'begin' loops close with 'again', not 'end'" fail-tok
            end
            wanted 6 == if
                "[match-pattern-invalid] a match guard ('when') has no '=>'" fail-tok
            end
        end
        ending 1 == if
            "'if'" control-error
        end
        ending 2 == if
            "'while'" control-error
        end
        ending 3 == if
            "'begin'" control-error
        end
        "unexpected" fail-tok
    end
end

# The token, a keyword continuing a block, is not
# in a block of its kind: the innermost open.
[*, wanted-addr:ptr | wanted-n:int] -> [*]
word control-error
    ctl-n @ 1 - ct-tb-n @
    let wa wn i s in
        i 0 < or-if ctl i Block.[] @ 0 == end if
            "[parser-control-underflow] '" tb-append tok @ tok-len @ tb-append "' without a matching " tb-append
            wa wn tb-append
            "do" tok= if "`do` follows a `while`; a loop that counts is `N for i in ... end`" help+ end
            s tb-take str-text fail-tok
        end
        "[parser-control-mismatch] '" tb-append tok @ tok-len @ tb-append "' needs an open " tb-append
        wa wn tb-append ", but the innermost open block is '" tb-append
        # (one compile-time code opened: its type)
        ctl-fr i BlockFrame.[] @ if
            ctl-fr i BlockFrame.[] @ frame-type
        else
        ctl-fr i BlockFrame.[] BlockFrame.type@
        match
            [1] => "do" [6] => "while" [2] => "for" [3] => "begin" [5] => "match" [7] => "let" [8] => "defer" [9] => "arena-scope"
            [_] =>
                ctl i Block.[] Block.merged@ drop
                ctl-fr i BlockFrame.[] BlockFrame.given@ if-block-name
        end
        end
        tb-append "' (opened at " tb-append
        ctl-fr i BlockFrame.[] BlockFrame.line@ tb-dec ":" tb-append ctl-fr i BlockFrame.[] BlockFrame.col@ tb-dec ")" tb-append
        s tb-take str-text fail-tok
    end
end

[* | int] -> [*]
word expect-end 0 expect end

# A loop's body, break and continue
# going to the labels.
[*, continue-label:int, break-label:int | ending:int] -> [*]
word loop-body
    cont @ brk @ loop-depth @ loop-ctl @ loop-dsc @
    let c b ending oc ob od olc ods in
        cont c ! brk b ! loop-depth wdepth @ ! loop-ctl ctl-n @ ! dsc-n @ loop-dsc!
        -1 ending 3 == if 3 else 2 end 0 block-body ending expect
        cont oc ! brk ob ! loop-depth od ! loop-ctl olc ! ods loop-dsc!
    end
end

# An if, merged into an elif chain or not.
[* | merged:int] -> [*]
word compile-if
    new-label rc-n @
    let merged no first in
        no 1 pv-name
        4 no lg-lab
        no branch
        -1 1 merged block-body
        dup 1 == if
            drop
            new-label
            let done in
                # (the chain ends at its first if's end label)
                merged not if done 2 pv-name end
                5 done lg-lab 6 no lg-lab
                # (coverage: the else's line at its jump; an end's after
                # its label, which a jump reaches)
                cov-here
                done jump
                no def-label
                elif-read @ if -2 else tok-line @ end 1 merged block-body expect-end
                merged if-chain-skip? rc-st? and
                done merged lg-if-end
                if done first if-pend-add else done def-label cov-here end
            end
        else
            expect-end
            6 no lg-lab
            no def-label
            cov-here
        end
    end
end

[*] -> [*]
word compile-while
    new-label new-label
    lg-fo @
    let top done ofo in
        top 5 pv-name done 6 pv-name
        6 top lg-lab
        top def-label
        blk-type 6 !
        -1 2 0 block-body 2 expect
        4 done lg-lab
        done branch
        blk-type 1 !
        # (its body opens at the do)
        tok-at open-col swap ! open-line swap !
        lg-fo -1 !
        top done 0 loop-body
        lg-fo ofo !
        5 top lg-lab 6 done lg-lab
        top jump
        done def-label
    end
end

# The count on the return stack, from N down to 1 (`for NAME in`: the
# loop named, see li-read).
[*] -> [*]
word compile-for
    for-name
    new-label new-label new-label new-label
    lg-fo @ lg-fb @ lg-fc @
    let na nn top next out done ofo ofb ofc in
        top 3 pv-name -1 4 pv-name
        7 top lg-lab
        lg-fo out ! lg-fb 0 ! lg-fc 0 !
        rc-st? if
            # (its end label, taken with its loop label)
            done 4 rc-name-label
            11 top done rc-put
            li-rd li-rd @ 1 + ! top na nn li-push
            blk-type 2 !
            next out 0 loop-body
            lg-fc @ if 6 next lg-lab next def-label end
            8 top lg-lab
            li-close
            12 top done rc-put
            lg-fb @ if 6 out lg-lab out def-label end
            lg-fo ofo ! lg-fb ofb ! lg-fc ofc !
            ret
        end
        pop-rax
        "    cmp rax, 0" say
        "    jle " put done put-label nl
        done li-goto
        li-rd li-rd @ 1 + !
        # (as ops in a definition's code: a loop whose index is read
        # keeps N beside its counter)
        rc? if
            30 top 0 rc-put
            top
        else
            "    sub r13, 8" say
            "    mov [r13], rax" say
            -1
        end
        na nn li-push
        li-n @ 1 - li-rec dw-loop-named
        opt-align @ if "    align 16" say end
        top def-label
        blk-type 2 !
        next out 0 loop-body
        lg-fc @ if 6 next lg-lab end
        8 top lg-lab
        lg-fb @ if 6 out lg-lab end
        lg-fo ofo ! lg-fb ofb ! lg-fc ofc !
        next def-label
        "    dec qword [r13]" say
        "    jg " put top put-label nl
        out def-label
        li-close
        rc? if 31 top 0 rc-put else "    add r13, 8" say end
        done def-label
    end
end

[*] -> [*]
word compile-begin
    new-label new-label
    lg-fo @
    let top done ofo in
        top 5 pv-name done 7 pv-name
        6 top lg-lab
        top def-label
        blk-type 3 !
        lg-fo -1 !
        top done 3 loop-body
        lg-fo ofo !
        5 top lg-lab 6 done lg-lab
        top jump
        done def-label
    end
end

# To a loop's label, leaving the let frames opened inside it.
[* | label:int] -> [*]
word loop-jump
    brk @ 0 < if
        ct-tb-n @
        let s in
            "[parser-loop-control-outside-loop] '" tb-append tok @ tok-len @ tb-append "' outside a loop at " tb-append
            tb-tok-at s tb-take str-text fail
        end
    end
    wdepth @ loop-depth @ - unwind
    jump
end

# The token opens one of the blocks an end closes that the scans ahead
# for an end must count beside if, for, ...: let, defer (each is in
# scan-word? too).
[*] -> [* | bool]
word lang-block? "let" tok= "defer" tok= or "arena-scope" tok= or end

# The token is a name let does not take.
[*] -> [* | bool]
word local-reserved?
    tok @ tok-len @
    let a n in
        a n "end" s= a n "if" s= or a n "else" s= or a n "do" s= or
        a n "elif" s= or
        a n "while" s= or a n "for" s= or a n "begin" s= or a n "again" s= or
        a n "match" s= or a n "word" s= or a n "struct" s= or
        a n "cstruct" s= or a n "cunion" s= or a n "ret" s= or a n "jmp" s= or
        a n "break" s= or a n "continue" s= or
        a n "let" s= or a n "defer" s= or a n "arena-scope" s= or
    end
end

[*] -> [* | p:ptr:rax]
inline :asm wtop-use { lea rax, [rel l2s_vars + 0xf80] } ;     # 1: the restore point is
                                        # a struct's `word` at its name

# A let's frame entered: its cells from the stack, the last from the top.
[* | cells:int] -> [*]
word frame-enter
    let n in
        ct-tb-n @
        let s in
            "__with_enter_" tb-append n tb-dec 3 s tb-take str-text lg-op
        end
        n for
            # (the cells as --emit-ir names them, the last name's first:
            # __wl_0_K)
            ct-tb-n @ "__wl_0_" tb-append r@ 1 - tb-dec tb-take pv-pend-set
            3 0 r@ 1 - wl-name lg-op 3 "swap" lg-op 3 "!" lg-op
        end
        n li-with
        rc-st? if
            18 n 0 rc-put
            n for
                17 0 r@ 1 - rc-put 7 "swap" rc-put 7 "!" rc-put
            end
        else
            "    sub r13, 8" say
            "    mov [r13], rbp" say
            "    mov rbp, r13" say
            "    sub r13, " put n 8 * put-dec nl
            n for
                pop-rax
                "    mov [rbp - " put r@ 8 * put-dec "], rax" say
            end
        end
        wdepth wdepth @ 1 + !
    end
end

# The innermost let's frame left.
[*] -> [*]
word frame-leave
    3 "__with_leave" lg-op
    1 unwind
    wdepth wdepth @ 1 - !
end

# The address of cell k of the let frame `out` frames out.
[*, out:int | k:int] -> [*]
word push-cell
    let d k in
        rc-st? if 17 d k rc-put ret end
        d 0 == if
            "    lea rax, [rbp - " put
        else
            "    mov rax, rbp" say
            d for
                "    mov rax, [rax]" say
            end
            "    lea rax, [rax - " put
        end
        k 1 + 8 * put-dec "]" say
        push-rax
    end
end

global wl-tab           # the names __wl_D_K, 16 bytes each

# The name an op of a frame's cell is logged by, __wl_D_K (D frames out,
# cell K; __wl_far from 16 frames or 64 cells on).
[*, out:int | k:int] -> [*, addr:ptr | n:int]
word wl-name
    let d k in
        d 15 > k 63 > or if "__wl_far" ret end
        wl-tab @ not if
            16 64 * 16 * halloc wl-tab!
            1024 for i in
                wl-tab @ i 16 * +
                let p in
                    p "__wl_" memmove
                    i 64 / dup 9 > if p 5 + '1' u8! p 6 + swap 10 - '0' + u8! p 7 + else p 5 + swap '0' + u8! p 6 + end
                    let q in
                        q '_' u8!
                        i 64 %
                        dup 9 > if q 1 + over 10 / '0' + u8! q 2 + swap 10 % '0' + u8! else q 1 + swap '0' + u8! end
                    end
                end
            end
        end
        wl-tab @ d 64 * k + 16 * + 8 d 9 > if 1 + end k 9 > if 1 + end
    end
end

# The op of a frame's cell (__wl_D_K: D frames out, cell K), its text.
[*, out:int | k:int] -> [*]
word pv-cell-text
    let d k in
        ct-tb-n @ "__wl_" tb-append d tb-dec '_' tb-byte k tb-dec
        tb-take pv-pend-set
    end
end

# A call of the core word of that name (@, ! or swap), as the code
# naming it compiles it.
[*, addr:ptr | n:int] -> [*]
word let-call
    let a n in
        a n find-name
        dup 0 == if drop "[parser-let-invalid] 'let' needs the stdlib's @, !, + and swap" fail-tok end
        3 a n lg-op
        call-entry
    end
end

# Cell k of the frame `out` frames out read (its value pushed), or set
# from the top of the stack.
[*, out:int, k:int | store:int] -> [*]
word let-cell
    let d k st in
        d k pv-cell-text 3 d k wl-name lg-op
        d k push-cell
        st if "swap" let-call "!" let-call else "@" let-call end
    end
end

# Local i, a let block's, read or set (a str's two cells: the pointer
# then the length; set from the top, the length first).
[*, i:int | store:int] -> [*]
word let-access
    let i st in
        i locals entry
        let e:Local in
            wdepth @ e.depth@ - e.cell@
            let d k in
                e.flags@ 2 band if
                    st if
                        d k 1 + 1 let-cell d k 1 let-cell
                    else
                        d k 0 let-cell d k 1 + 0 let-cell
                    end
                else
                    d k st let-cell
                end
            end
        end
    end
end

# The first place in each file of each NAME! that set a local and named no word
# (yet).
struct HidesPlace
    field file File*
    field line int
    field column int
    field name_len int      # (the name follows)
    field next HidesPlace*
    field older HidesPlace* # the same name's in another file
end

global hw-seen      # NAME! -> its last HidesPlace (a smap, 0: none)
global hw-first     # the places in the order of the source
global hw-last

# The file could mean the word: its own, a library's, for a file of the
# program also another file's. (A library does not know the program's.)
[*, file:File | entry:Entry] -> [* | bool]
word hides-word?
    let f e in
        e lw-rec Def.file@ dup f == if drop 1 ret end
        dup 0 == if drop 1 ret end
        file-stdlib? or-if f file-stdlib? not end
    end
end

# Where the file read has the token, 0 when it is none of its text: what a macro
# makes and a body read again as a text of its own are not, but the tokens of
# the file that a defer written with ct-scope-on-exit gave are.
[*] -> [* | addr:ptr|0]
word hides-word-at
    file @ dup 0 == if ret end
    let f:File in
        tok @ f.start@ >= tok @ f.end@ < and if tok @ ret end
        dfr-how @ 0 == if 0 ret end
        tok @ ao-find dup 0 == if ret end
        let r:Origin in r.kind@ 0 == if r.from@ TokenValue.at@ else 0 end end
        let a in a f.start@ >= a f.end@ < and if a else 0 end end
    end
end

# -W local-hides-word, on by default: the token NAME!, NAME+! or NAME-! sets a local. A
# word of that name is reported, one its file defines later by hides-word-late.
# (That of a local c is also the byte store's older name, a word everywhere.)
[*] -> [*]
word hides-word-check
    ct-reread @ if ret end
    hides-word-at dup 0 == if drop ret end
    dup tok @ == if drop tok-line @ tok-column tok @ else dup file @ over file-line-of swap col-of rot end
    let line column at in
        tok-len @ 2 == tok @ u8@ 'c' == and if ret end
        tok @ tok-len @ find-name dup if file @ swap hides-word? end if
            at tok-len @ file @ line column hides-word-warn ret
        end
        hw-seen @ 0 == if 64 smap_new_borrowed hw-seen! 0 hw-first! 0 hw-last! end
        hw-seen @ dup tok @ tok-len @ smap_find not if drop 0 end
        dup let q:HidesPlace in while q do q.file@ file @ == if 2drop ret end q.older@ q! end end
        HidesPlace.size tok-len @ + halloc
        let sm older p:HidesPlace in
            older p.older!
            file @ p.file! line p.line! column p.column! tok-len @ p.name_len! 0 p.next!
            tok @ p HidesPlace.size + tok-len @ copy-bytes
            sm p HidesPlace.size + tok-len @ p smap_set drop
            hw-last @ if hw-last @ p HidesPlace.next! else p hw-first! end
            p hw-last!
        end
    end
end

global hw-told      # 1: hides-word-check has told of the token

# The token sets a let local (NAME!: 1) or adds to it (NAME+!, NAME-!: 2): what is told
# of it now, or kept for a warning that the stack does not add up.
[* | end-len:int] -> [*]
word let-store-notes
    0 hw-told!
    hides-word-check
    hw-told @ if drop else tok-len @ swap - hs-note end
end

global hw-said      # the tokens hides-word-warn told of (by their addresses)

# The token was told of: one in a defer's body is read at each way out.
[* | name:ptr] -> [* | bool]
word hides-word-said?
    hw-said @ 0 == if 64 smap_new_borrowed hw-said! end
    8 halloc let key:ptr in
        key swap !
        hw-said @ key 8 smap_contains? if 1 ret end
        hw-said @ key 8 1 smap_set drop 0
    end
end

[*, name:ptr, name-n:int, file:File, line:int | column:int] -> [*]
word hides-word-warn
    "local-hides-word" 0 0 warn-off? if 2drop 2drop drop ret end
    1 hw-told!
    let a n f l c in
        a hides-word-said? if ret end
        lint-s ct-tb-n @ !
        n 2 > and-if a n + 2 - u8@ is? ['+' | '-'] end let adds in
            "`" tb-append a n tb-append
            adds if a n + 2 - u8@ '-' == if "` subtracts from the local `" else "` adds to the local `" end else "` sets the local `" end tb-append
            a n 1 - adds - tb-append "` here; name it otherwise if the word is meant" tb-append
            "local-hides-word" lint-s @ tb-take str-text f l c n lint-report
        end
    end
end

# The words of such names that the same file defines after the local was set.
[*] -> [*]
word hides-word-late
    # (a later text may stand where this one was)
    hw-said @ if hw-said @ smap_free 0 hw-said! end
    hw-seen @ 0 == if ret end
    hw-seen @ smap_free 0 hw-seen!
    hw-first @
    let p:HidesPlace in
        while p do
            p HidesPlace.size + p.name_len@
            let a n in
                a n find-name dup if lw-rec Def.file@ p.file@ == end if a n p.file@ p.line@ p.column@ hides-word-warn end
            end
            p.next@ p hfree p!
        end
    end
end

# The let local the token, NAME!, sets (-1: none).
[*] -> [* | i:int]
word let-store-find
    tok-len @ 1 > and-if tok @ tok-len @ + 1 - u8@ '!' == end not if -1 ret end
    tok @ tok-len @ 1 - locals nlocals @ find-in
    dup floor @ < if drop -1 end
end

# The token ends as NAME+! or NAME-! does.
[*] -> [* | bool]
word local-add?
    tok-len @ 2 > and-if tok @ tok-len @ + 2 - dup u8@ is? ['+' | '-'] swap 1 + u8@ '!' == and end
end

# The word that such a token adds or subtracts with.
[*] -> [* | name:str]
word local-add-op tok @ tok-len @ + 2 - u8@ '-' == if "-" else "+" end end

# The let local the token, NAME+! or NAME-!, adds to or subtracts from (-1: none).
[*] -> [* | i:int]
word let-add-find
    local-add? not if -1 ret end
    tok @ tok-len @ 2 - locals nlocals @ find-in
    dup floor @ < if drop -1 end
end

# V NAME+! as NAME V + NAME! is, V NAME-! as NAME V - NAME!.
[* | i:int] -> [*]
word let-add-access
    let i in
        i locals entry Local.flags@ 2 band if let-add-refused end
        let-add-lit let v taken in
            i 0 let-access
            taken if v let-add-lit-put else let-under end
            let-plus i 1 let-access
        end
    end
end

# NAME+! or NAME-! of a local of two cells: an error.
[*] -> [*]
word let-add-refused
    ct-tb-n @
    let s in
        local-add-op let op opn in
            "[parser-let-invalid] a local of two cells takes no '" tb-append op opn tb-append
            "!': " tb-append op u8@ '-' == if "subtract from" else "add to" end tb-append " its cells, '" tb-append
            tok @ tok-len @ 2 - tb-append ".ptr" tb-append op opn tb-append "!' and '" tb-append
            tok @ tok-len @ 2 - tb-append ".len" tb-append op opn tb-append "!'" tb-append
        end
        s tb-take str-text fail-tok
    end
end

# The integer right before NAME+!, taken back: it is put after the name is read,
# so `3 n+!` is the code of `n 3 + n!` (an add of a number, where the number
# stands last).
[*] -> [*, v:int | taken:bool]
word let-add-lit
    lit-before? and-if lit-taken? end if lg-untake-lit lit-val @ 1 else 0 0 end
end

[* | v:int] -> [*]
word let-add-lit-put dup 1 swap 0 lg-op push-value end

# NAME-! of a value that is on the stack before NAME: NAME is what it is subtracted from.
[*] -> [*]
word let-under local-add-op drop u8@ '-' == if "swap" let-call end end

# NAME+!'s add: + (of two floats f+, as where + is written), NAME-!'s -.
[*] -> [*]
word let-plus
    lg-on @ lg-mute @ 0 == and local-add-op ft-pick-of
    let e:Entry in
        e if 3 e.name@ e.name_len@ lg-op e call-entry else local-add-op let-call end
    end
end

# Where the first ':' of the text is (-1: none).
[*, addr:ptr | n:int] -> [* | i:int]
word let-colon
    let a n in
        0
        while dup n < and-if a over + u8@ ':' != end do 1 + end
        dup n >= if drop -1 end
    end
end

# A local of the let block being read: its name, its frame's cell and
# flags (1 a value, 2 a str's two cells), its kind's name (0 0: none).
[*, addr:ptr, n:int, cell:int, flags:int, kind-addr:ptr | kind-n:int] -> [*]
word let-local-add
    let a n k f ka kn in
        nlocals @ locals entry
        let e:Local in
            a e.name! n e.name_len! wdepth @ 1 + e.depth! k e.cell!
            f e.flags! ka e.kind! kn e.kind_len! ka if kd-last @ else -1 end e.kind_id!
        end
        nlocals nlocals @ 1 + !
    end
end

# A str local's part (NAME.ptr or NAME.len), a local of its own.
[*, addr:ptr, n:int, cell:int, suffix-addr:ptr | suffix-n:int] -> [*]
word let-part-add
    let a n k sa sn in
        # (compile-time memory: a failed eval gives it back)
        n sn + ct-alloc
        let p in
            p a n memmove p n + sa sn memmove
            p n sn + k 1 0 0 let-local-add
        end
    end
end

# The token, a let block's name (NAME or NAME:KIND), made its local(s)
# from that cell on (first: the block's first local); the cells it takes
# (2 for a str or another kind of two cells, else 1).
[*, cell:int | first:int] -> [* | cells:int]
word let-name
    tok @ tok-len @ let-colon dup 0 >= if 1 + kd-token-brackets else drop end
    tok @ tok-len @ 2dup let-colon
    let k first a n c in
        c 0 >= if c else n end
        let bn in
            c 0 >= and-if c n 1 - == end if
                1 lit-place "[parser-let-invalid] a 'let' name's kind is missing after its ':' (write NAME:KIND)" fail-tok
            end
            tok-len bn !
            '_' name? not local-reserved? or bn 0 == or
            tok-len n !
            if
                1 lit-place "[parser-let-invalid] invalid variable name in 'let'" fail-tok
            end
            nlocals @ first - for
                nlocals @ r@ - locals entry
                dup Local.name@ swap Local.name_len@ a bn s= if
                    1 lit-place "[parser-let-invalid] duplicate variable name in 'let'" fail-tok
                end
            end
            c 0 >= if a c + 1 + n c - 1 - else 0 0 end
            let ka kn in
                ka kn kd-local 2 ==
                let str in
                    a bn k str if 2 else 1 end ka kn let-local-add
                    ka if kd-last @ lf-kind end
                    str if
                        a bn k ".ptr" let-part-add
                        a bn k 1 + ".len" let-part-add
                        2
                    else
                        1
                    end
                end
            end
        end
    end
end

# The kinds of the let block's names (its locals from first on) noted for
# the stack check.
[* | first:int] -> [*]
word let-kind-notes
    let first in
        nlocals @ first - for i in
            first i + locals entry
            let e:Local in
                e.kind_id@ 0 >= if 1 e.kind_id@ e.cell@ e.name@ e.name_len@ kd-note end
            end
        end
    end
end

# `let a b in ... end`: a frame on the return stack (the last name taking
# the top of the stack), each name pushing its cell's value and NAME!
# setting it; NAME:KIND records a kind, and a str takes two cells (NAME
# pushes both, NAME.ptr and NAME.len the parts).
[*] -> [*]
word compile-let
    "swap" call-add "!" call-add "@" call-add
    0 0 nlocals @ let-nst @
    let n cells first nst in
        begin
            token
            tok-len @ 0 == if
                "[parser-let-invalid] 'let' without 'in': write 'let a b in ... end'" fail
            end
            "in" tok= if
                break
            end
            cells first let-name cells+!
            1 n+!
        again
        n 0 == if
            "[parser-let-invalid] 'let' without names: write 'let a b in ... end'" fail-tok
        end
        cells frame-enter
        first let-kind-notes
        blk-type 7 !
        -1 2 0 block-body expect-end
        frame-leave
        nlocals first !
        nst let-nst!
    end
end

# &NAME of a local without a cell of its own: a for loop's index (4), and a
# str (3), whose two cells lie the other way round than str@ reads them.
[* | kind:int] -> [*]
word address-of-refused
    4 == if
        "[parser-loop-index-invalid] a for loop's index has no address: copy it, `i let x in ... &x ... end`" fail-tok
    end
    ct-tb-n @
    let s in
        "[parser-let-invalid] a local of two cells has no address of its own: " tb-append
        tok @ tok-len @ tb-append ".ptr and " tb-append tok @ tok-len @ tb-append ".len are its cells'" tb-append
        s tb-take str-text fail-tok
    end
end

# The token is &NAME of a local: its cell's address pushed (else 0, nothing
# done).
[*] -> [* | bool]
word local-address
    tok @ tok-len @ let a n in
        tok a 1 + ! tok-len n 1 - !
        rt-local-kind let k in
            k 3 >= if tok a ! tok-len n ! k address-of-refused end
            k if find-local dup pv-local-text dup local-wl tok a ! tok-len n ! 3 -rot lg-op push-local
            else tok a ! tok-len n ! end
            k 0 !=
        end
    end
end

# A word defined with the name of a form (if, for, ...) is called where
# it is seen.
# The token is a number (one past 64 bits or with a leading zero too: an
# error of its own) or a word pointer.
[*] -> [* | bool]
word literal-tok?
    tok @ u8@
    let c in
        c '&' == if tok-len @ 1 > ret end
        c is_digit? c '-' == or c '+' == or c '.' == or not if 0 ret end
    end
    int-literal or nip if 1 ret end
    leading-zero? if 1 ret end
    parse-float nip
end

# The token is a control word (no definition takes its name).
[*] -> [* | bool]
word control-word?
    tok @ u8@ is? ['i' | 'w' | 'f' | 'b' | 'm' | 'c' | 'r' | '?' | 'l' | 'd' | 'a'] not if 0 ret end
    "if" tok= "while" tok= or "for" tok= or "begin" tok= or "match" tok= or
    "break" tok= or "continue" tok= or "ret" tok= or
    # (the others: their first characters tested first, this runs for each
    # name read)
    tok @ u8@ is? ['?' | 'l' | 'd' | 'a'] if
        "?ret" tok= or "?fail" tok= or "loop-index" tok= or "let" tok= or "defer" tok= or "arena-scope" tok= or
    end
end

[*] -> [*]
word compile-break
    # (out of a loop that compile-time code opened inside this one)
    1 asm-frame-exit if ret end
    brk @ 0 >= if loop-dsc @ 4 dfr-leave end
    brk @ 0 >= if
        wdepth @ loop-depth @ - lg-leaves
        brk @ lg-fo @ == if lg-fb @ not if brk @ 10 pv-name end 15 lg-op0 lg-fb 1 ! end
        5 brk @ lg-lab
    end
    # (out of a for loop: its counter dropped, then the jump past
    # its end)
    rc-st? and-if brk @ 0 >= and-if brk @ lg-fo @ == end end if
        wdepth @ loop-depth @ - unwind 13 0 0 rc-put li-rd li-rd @ 1 - ! brk @ jump
    else
        brk @ loop-jump
    end
end

[*] -> [*]
word compile-continue
    # (out of a loop that compile-time code opened inside this one)
    0 asm-frame-exit if ret end
    brk @ 0 >= if loop-dsc @ 5 dfr-leave end
    brk @ 0 >= if
        wdepth @ loop-depth @ - lg-leaves
        brk @ lg-fo @ == if lg-fc @ not if cont @ 11 pv-name end lg-fc 1 ! end
        5 cont @ lg-lab
    end
    cont @ loop-jump
end

# The token ends as it started, with c (a rewrite's or compile-time code's
# may not: such a one is a word).
[* | c:int] -> [* | bool]
word closed?
    tok-len @ 1 > if tok @ tok-len @ + 1 - u8@ == else drop 0 end
end

[*] -> [*]
word compile-token
    opt-annot @ opt-debug @ or opt-cov @ or if annotate-here end
    cd-on @ if cd-token end
    tok @ u8@ '"' == and-if '"' closed? end if
        tok @ tok-len @ pv-string-text pv-pend-set
        fv-lit tok @ ! fv-litn tok-len @ ! fv-litc tok-count @ !
        2 tok-len @ 2 == 0 lg-op push-string ret
    end
    tok @ u8@ '\'' == and-if '\'' closed? end if char-value dup 1 swap 0 lg-op push-value ret end
    quote-tok? if tok @ tok-len @ pv-quote-text pv-pend-set end
    # (a const: its error comes before a local of its name is looked up)
    "const" tok= if const-in-def end
    # (`q(`: the quotation, whatever else q names, a local too)
    q-open? if "_q-open" find-name dup if dup lg-call call-entry ret end drop end
    li-n @ li-floor @ > if li-name-read if ret end end
    find-local dup -1 != if
        0 let-access ret
    end
    drop
    let-store-find dup -1 != if 1 let-store-notes dup 1 let-access let-told-check ret end
    drop
    let-add-find dup -1 != if 2 let-store-notes let-add-access ret end
    drop
    let-nst @ if let-field if ret end end
    tok @ u8@ '&' == tok-len @ 1 > and if local-address if ret end end
    body-form? if ret end
    # (a control word is one whatever is defined of its name; a literal too:
    # literals are read before a name is looked up)
    control-word? literal-tok? or not if
        lg-on @ lg-mute @ 0 == and
        dup ft-pick dup if
            swap if 3 over dup Entry.name@ swap Entry.name_len@ lg-op end
            call-entry ret
        end
        2drop
        find-word dup 0 != if dup lg-call call-entry ret end
        drop
    end
    "if" tok= if
        # (an if on an else's line: a block of its own, which the error of
        # an end too few names)
        tok-line @ chain-line @ == elif-hint @ 0 == and if
            elif-hint tok-line @ ! elif-hint-col tok-column !
        end
        # (in an elif's condition, but not in a block of compile-time code's there)
        chain-line @ -2 == ctl-top-frame 0 == and if
            chain-line -1 !
            1 compile-if
            chain-close 1 !
        else
            0 compile-if
        end
        ret
    end
    "while" tok= if compile-while ret end
    "for" tok= if compile-for ret end
    "begin" tok= if compile-begin ret end
    "let" tok= if compile-let ret end
    "defer" tok= if dfr-site ret end
    "arena-scope" tok= if compile-arena-scope ret end
    "match" tok= if compile-match ret end
    # (what is written after a break, a continue or a ret is at the depth
    # before it)
    "break" tok= if li-rd @ compile-break li-rd swap ! ret end
    "continue" tok= if li-rd @ compile-continue li-rd swap ! ret end
    "ret" tok= if li-rd @ 0 compile-ret li-rd swap ! ret end
    "?ret" tok= if compile-qret ret end
    "?fail" tok= if compile-qfail ret end
    "loop-index" tok= if compile-loop-index ret end
    # (a named range's loop: see li-push)
    "__for_kept" tok= if li-kept 1 ! ret end
    "label" tok= if
        token 6 tok @ tok-len @ lg-op 0 lab-note
        rc-st? if user-label-num dup li-label 10 swap 0 rc-put ret end
        tok @ tok-len @ li-hkey li-label
        put-user-label ":" say
        ret
    end
    "goto" tok= if
        token 5 tok @ tok-len @ lg-op 1 lab-note
        rc-st? if user-label-num dup li-jump 9 swap 0 rc-put ret end
        tok @ tok-len @ li-hkey li-jump
        "    jmp " put put-user-label nl
        ret
    end
    "here" tok= if pool-free @ put-here pv-here-text 2 lg-op0 ret end
    "as" tok= if 2 kd-as 0 tok @ 0 kd-note ret end
    "[" tok= if 13 pv-lab @ 0 lg-op -1 12 pv-name put-list-begin ret end
    "]" tok= if 14 lg-op0 put-list-end ret end
    "{" tok= if
        pv-bss-list
        ret
    end
    "CT" tok= if
        cur-def @ dup if Entry.flags.addr dup @ 0x400000 bor ! else drop end
        # (1 in the program main runs at compile time: --ct-run-main,
        # --script, --leak-check)
        3 tok @ tok-len @ lg-op ct-main? if 1 else 0 end push-value
        # (--dump-cfg: the word CT)
        opt-cfg @ rc-st? and if rc-last dup "CT" ct-str CodeOp.y! 3 CodeOp.z! end
        ret
    end
    "compile-time" tok= if
        1 compile-time-now
        # (the word's op, after it ran)
        opt-prev @ if 3 tok @ tok-len @ lg-op end
        dup Entry.kind@ 6 != if
            call-entry
        else
            drop
        end
        ret
    end
    parse-number if dup 1 swap 0 lg-op li-lit-tc tok-count @ ! tok @ li-lit-at! push-value ret end
    drop
    leading-zero? if
        ct-tb-n @
        let s in
            "[parser-literal-invalid] integer literal '" tb-append tok @ tok-len @ tb-append
            "' has a leading zero; write it without the zeros, or use 0o for octal" tb-append
            s tb-take str-text fail-tok
        end
    end
    parse-float if
        tok @ tok-len @ pv-float-text pv-pend-set
        16 1 0 lg-op 2 ft-ev!
        # (a float: not an integer the optimizer takes)
        rc-st? if
            # (--dump-cfg: its text in the graph)
            3 swap opt-cfg @ if tok @ tok-len @ pv-float-text else 0 end rc-put
            rc-mute @ not if rc-ops @ rc-n @ 1 - CodeOp.[] 2 CodeOp.z! end ret
        end
        push-value ret
    end
    drop
    tok @ u8@ '&' == tok-len @ 1 > and if 12 tok @ 1 + tok-len @ 1 - lg-op word-pointer ret end
    tok @ u8@ '&' == tok-len @ 1 == and if
        "" "band" tok-line @ tok-column 1 hab-tell drop
        ct-tb-n @
        let s in
            "[parser-word-pointer-invalid] missing word name after '&' at " tb-append
            tb-tok-at
            s tb-take str-text fail-here
        end
    end
    defining @ 0 != if
        defining @ dup Entry.name@ swap Entry.name_len@ tok @ tok-len @ s= if
            3 tok @ tok-len @ lg-op irec-add ret
        end
    end
    # (a compile-time built-in makes the word compile-only, as a
    # compile-only word does)
    # (ct-definition-predeclare-all is immediate: it runs as the parser reads
    # it)
    tok @ tok-len @ "ct-definition-predeclare-all" s= if
        pv-predeclare ret
    end
    # (an operator's built-in stands for the program's definition of it:
    # without one, a call the folding may take, else unknown; so does a stack
    # word's the peephole may take, else compile-only)
    in-rword @ if
        tok @ tok-len @ ct-builtin-id 0 != tok @ tok-len @ bare-operator? not and
        tok @ tok-len @ builtin-call? not and if
            3 tok @ tok-len @ lg-op
            taint-here
            ret
        end
    end
    3 tok @ tok-len @ lg-op
    # (a struct's word, made at the input's end)
    tok @ tok-len @ sw-read if ft-struct add-ref-plain else hab-read add-ref end
    tok @ tok-len @ li-bare
    # (--check-threads wants to know a global's NAME@, made at the end, in a
    # --debug build too)
    rc-st? tc-checks? rc? and or if 7 tok @ tok-len @ rc-name rc-put ret end
    "    call " put tok @ tok-len @ put-name nl
end

# The token (else, do, again, =>) continues a block of that
# kind, opened outside a list literal still open: an error.
[*, addr:ptr | n:int] -> [*]
word in-list-check
    lst-n @ if
        lst-n @ 1 - 8 * lsts + @ ctl-n @ == if
            ct-tb-n @
            let a n s in
                "[parser-control-mismatch] '" tb-append tok @ tok-len @ tb-append "' needs an open '" tb-append
                a n tb-append "', but the innermost open block is '[' (opened at " tb-append
                lstp lst-n @ 1 - Place.[] dup Place.line@ tb-dec ":" tb-append Place.col@ tb-dec ")" tb-append
                s tb-take str-text fail-tok
            end
        end
    end
    drop drop
end

# A priority not followed by a definition (the token) is an error.
[*] -> [*]
word prio-check
    prio-set @ tok-len @ 0 > and if
        "word" tok= ":asm" tok= or ":py" tok= or "extern" tok= or "inline" tok= or "preserve" tok= or
        "priority" tok= or "macro" tok= or "const" tok= or
        md-n @ if md-def? or end not if
            prio-set 0 !
            ct-tb-n @
            let s in
                "[parser-priority-invalid] priority " tb-append prio @ tb-dec
                " must be followed by definition/extern" tb-append
                # (not the next definition's)
                prio 0 !
                s tb-take str-text fail
            end
        end
    end
end

# The innermost block open is a match's.
[*] -> [* | bool]
word in-match-block?
    ctl-n @ ctl-base @ > and-if
        ctl-fr ctl-n @ 1 - BlockFrame.[] BlockFrame.type@ 5 ==
    end
end

# Top-level code read by the library's eval (top-eval set): each run of it
# a word of its own (run words, named __l2s_top_N), its body read up to
# the next form or the input's end; the run words of the text are kept in
# order (top-list, top-cnt), for the eval to call once the text is read
# (2: the REPL's, whose imported files are read as files; 3: a program's,
# whose compile-time code asked for it, b-top-code)
[*] -> [* | p:ptr:rax]
inline :asm top-eval { lea rax, [rel l2s_vars + 0x2810] } ;

# The top-level code read here is made run words (top-eval's text: the
# REPL's own, not the files it imports).
[*] -> [* | bool]
word top-code?
    top-eval @ dup 2 == if drop file @ File.path@ u8@ '<' == end
end
[*] -> [* | p:ptr:rax]
inline :asm top-ctl { lea rax, [rel l2s_vars + 0x2818] } ;       # the control depth a run word's body is read at (0: none)
[*] -> [* | p:ptr:rax]
inline :asm top-n { lea rax, [rel l2s_vars + 0x2820] } ;         # the run words made so far
[*] -> [* | p:ptr:rax]
inline :asm top-list { lea rax, [rel l2s_vars + 0x2828] } ;
[*] -> [* | p:ptr:rax]
inline :asm top-cnt { lea rax, [rel l2s_vars + 0x2830] } ;

[*] -> [* | p:ptr:rax]
inline :asm opt-rtx { lea rax, [rel l2s_vars + 0x2900] } ;       # --extern-runtime

[*] -> [* | p:ptr:rax]
inline :asm sandbox { lea rax, [rel l2s_vars + 0x2838] } ;       # a sandboxed eval (l2_ctx_set_sandbox)

[*] -> [* | p:ptr:rax]
inline :asm raw-bq { lea rax, [rel l2s_vars + 0x2908] } ;       # a backtick read as a token of its own (ct-parser-consume)

# In a sandboxed eval, what is refused (unless the
# stdlib's own text has it): an error that ends the eval.
[*, what-a:ptr | what-n:int] -> [*]
word sandbox-check
    let wa wn in
        sandbox @ 0 == if ret end
        file @ dup if dup File.path@ swap File.path_len@ "stdlib/" has-text? else drop 0 end if ret end
        ct-tb-n @
        let s in
            "[error] [eval-sandboxed] " tb-append wa wn tb-append
            " is not allowed in a sandboxed eval\n" tb-append
            2 ct-tb s + ct-tb-n @ s - write-all
            ct-tb-n s !
        end
        1 exit
    end
end

# The token in a sandboxed eval: syscall, call, jmp and C functions
# refused.
[*] -> [*]
word sandbox-token
    "syscall" tok= "call" tok= or "jmp" tok= or
    find-word dup if extern? else drop 0 end or if
        ct-tb-n @
        let s in
            "'" tb-append tok @ tok-len @ tb-append "'" tb-append
            s tb-take str-text sandbox-check
        end
    end
end

# The token opens a `[ ... ]` that stands before a definition: no code, but
# what is said of that definition.
[*] -> [* | bool]
word effect-ahead?
    "[" tok= not if 0 ret end
    lex-keep
    let st in
        1 let depth in
            while depth 0 > do
                token
                tok-len @ 0 == if break end
                "[" tok= if 1 depth+! elif "]" tok= if -1 depth+! end
            end
            token
            depth 0 == "word" tok= "inline" tok= or ":asm" tok= or "preserve" tok= or "extern" tok= or "priority" tok= or and
        end
        st lex-back
    end
end

[*] -> [* | p:ptr:rax]
inline :asm top-line { lea rax, [rel l2s_vars + 0x4b88] } ;      # the line a run word began on

# `type NAME BASE` starts here: a program's own word of that name stays one.
# (`kind`, its name of before, is told of by compile-kind.)
[*] -> [* | bool]
word type-keyword? "type" tok= "kind" tok= or and-if find-word 0 == end end

# The token ends a run word's body: a form (macros and immediate
# words run in the run word).
[*] -> [* | bool]
word top-stop?
    "word" tok= ":asm" tok= or ":py" tok= or "import" tok= or "const" tok= or
    "extern" tok= or "flags" tok= tok @ first-on-line? and or "callback" tok= or "cimport" tok= or
    "struct" tok= or "cstruct" tok= or "cunion" tok= or "immediate" tok= or
    "compile-only" tok= or "on-event" tok= or "emit-event" tok= or
    "compile-time" tok= or "noinline" tok= or "noreturn" tok= or "returns-twice" tok= or "preserve" tok= or
    "runtime-only" tok= or "runtime" tok= or "macro" tok= or "inline" tok= or "must-use" tok= or "pure" tok= or
    "wrapping" tok= or "takes-format" tok= or "priority" tok= or
    "embed" tok= and-if find-word 0 == end or
    type-keyword? or
    # (the effect of a definition after it, no list)
    "[" tok= if tok @ first-on-line? and-if ef-starts? end else ef-token? end or
    top-eval @ 3 == if
        "private" tok= tok @ first-on-line? and or
        cur-def @ top-entry @ != if
            effect-ahead? or
            # (each line is a word of its own, with the blocks that it opens)
            tok-line @ top-line @ != lst-n @ 0 == and mdepth @ mfloor @ > not and if tok @ first-on-line? or end
        end
    end
    # (in --repl's code `cond static-assert` is the built-in's call)
    top-eval @ 2 != "static-assert" tok= and or
    md-n @ if md-here 0 != or end
end

[*] -> [* | ending:int]
word compile-body
    begin
        # (a block compile-time code took off ended: the word that ended
        # it ends this block)
        ctl-pend @ if ctl-pend @ 1 - ctl-pend 0 ! ret end
        # (each token the parser reads is a mark: a chain a handler resumed in
        # place succeeds at the next)
        rec-endp @ ct-target @ 0 == and if rec-mark end
        token
        # (the input's end is no token dispatched: the last one stays, for
        # eof-errors)
        tok-len @ 0 > if disp-set end
        prio-check
        ":py" tok= if
            body-form? drop
        end
        tok-len @ 0 == if 4 ret end
        top-ctl @ ctl-n @ == top-ctl @ 0 != and if
            top-stop? if cur tok @ ! lineno tok-line @ ! tok-count tok-pc @ ! 4 ret end
        end
        rewrite? if continue end
        control-override? if continue end
        "end" tok= if
            lst-n @ if
                lst-n @ 1 - 8 * lsts + @ ctl-n @ == if
                    "[parser-control-mismatch] 'end' inside an unclosed '[' list literal (missing ']')" fail
                end
            end
            # (the code that closes a block is its end's line; a word's
            # return is not given one)
            # (coverage: an if's after its label, in compile-if)
            opt-annot @ opt-debug @ or opt-cov @ or ctl ctl-n @ 1 - Block.[] Block.kind@ 0 != and if
                opt-cov @
                let oc in
                    ctl ctl-n @ 1 - Block.[] Block.kind@ 1 == if opt-cov 0 ! end
                    annotate-here
                    opt-cov oc !
                end
            elif opt-debug @ if dw-leave end
            ctl-top-frame if
                close-ctl-frame
                continue
            end
            0 ret
        end
        "else" tok= if "if" in-list-check 0 elif-read! 1 ret end
        "elif" tok= if "if" in-list-check 1 elif-read! 1 ret end
        "do" tok= if "while" in-list-check 2 ret end
        "again" tok= if "begin" in-list-check 3 ret end
        # (a clause's `[pattern] =>` only in the match's own block: in a block
        # inside it, a list literal and a word)
        in-match-block? if
            "=>" tok= if "match" in-list-check 6 ret end
            "[" tok= if
                header-ahead? if 5 ret end
            end
        end
        sandbox @ if sandbox-token end
        compile-token
        chain-close @ if
            chain-close 0 !
            0 ret
        end
    again
end

# A block's body (line: -1, or an else's line, -2 an elif's, whose
# block the next if of its level continues, the end of that if ending the
# block too).  The block is on the control stack while it is read: kind 0
# a definition's body, 1 an if's or an else's, 2 another block closed by
# end, 3 a begin's; merged when it is an if continuing an elif's chain.
[*, line:int, kind:int | merged:int] -> [* | ending:int]
word block-body
    chain-line @ blk-type @
    let line kind merged old bt in
        bt kind dfr-kind
        let sk in
        ctl ctl-n @ Block.[]
        dup kind Block.kind!
        merged Block.merged!
        ctl-fr ctl-n @ BlockFrame.[]
        dup 0 BlockFrame.frame!
        dup blk-type @ BlockFrame.type!
        dup line BlockFrame.given!
        dup wdepth @ BlockFrame.withs!
        open-line @ if open-line @ open-col @ else tok-at end
        let f:BlockFrame l c in l f.line! c f.col! end
        open-line 0 ! open-col 0 !
        blk-type 0 !
        popped-n 0 !
        ctl-n @
        ctl-n ctl-n @ 1 + !
        chain-line line !
        sk 0 >= if sk dfr-scope-open end
        compile-body
        sk 0 >= if dfr-scope-close end
        swap
        let my in
            # (its frame taken off by compile-time code: the word that
            # ended it ends the block it is in too)
            ctl-n @ my <= if
                chain-line old !
                popped-n 0 !
                ctl-pend over 1 + !
                last-merged ctl ctl-n @ Block.[] Block.merged@ !
                ret
            end
            ctl-top-frame if
                # (the word that ended the body continues a block of its
                # kind, not the one compile-time code opened)
                dup 1 == if "'if'" control-error end
                dup 2 == if "'while'" control-error end
                dup 3 == if "'begin'" control-error end
                dup 4 == if eof-errors end
                "a block compile-time code opened is not closed" fail-tok
            end
        end
        # (one ended by an end, else or elif: other words' errors are those of
        # the block they need)
        chain-line @ -2 == over 1 <= and if elif-no-if end
        chain-line old !
        ctl-n ctl-n @ 1 - !
        last-merged ctl ctl-n @ Block.[] Block.merged@ !
        end
    end
end

# ---- Lists -----------------------------------------------------------------
#
# [ ... ] runs the code between and captures the cells it leaves into a new
# mapping: their count, then the cells (kept on a capture stack).  { 1 2 3 }
# and { 1 2 }:5 store integer and character literals into a block of .bss of
# its own (the count, then the cells; :N cells, the missing ones 0).

[*] -> [*]
word put-list-begin
    lst-n @ 8 * lsts + ctl-n @ !
    tok-at lstp lst-n @ Place.[] let l c p:Place in l p.line! c p.col! end
    lst-n lst-n @ 1 + !
    # (its text an op of its own, marked: --dump-cfg's list_begin)
    opt-cfg @ rc-st? and if rc-flush end
    # The capture block: list_capture_sp's, or (threads running, l2_tls_on
    # set) the thread's, at [gs:16].  The db is a je over the 9-byte load:
    # a label-free form every assembler takes (and the IR's text match).
    "    ; list begin" say
    "    lea r11, [rel list_capture_sp]" say
    "    cmp qword [rel l2_tls_on], 0" say
    "    db 0x74, 0x09" say
    "    mov r11, [gs:16]" say
    "    mov rax, [r11]" say
    "    mov [r11 + rax*8 + 8], r12" say
    "    inc rax" say
    "    mov [r11], rax" say
    opt-cfg @ rc-st? and if rc-last 1 CodeOp.z! end
end

[*] -> [*]
word put-list-end
    # (no list open, or a block opened in it still open: the innermost block
    # is reported)
    lst-n @ 0 == or-if lst-n @ 1 - 8 * lsts + @ ctl-n @ != end if
        "'['" control-error
    end
    lst-n lst-n @ 1 - !
    new-label new-label
    let top done in
        top 13 rc-name-label done 14 rc-name-label
        rc-st? lg-mute @ 0 == and if
            pv-lm @ top 8 * + dup @ top bor !
            pv-lm @ done 8 * + dup @ top bor !
        end
        opt-cfg @ rc-st? and if rc-flush end
        "    ; list end" say
        "    lea r11, [rel list_capture_sp]" say
        "    cmp qword [rel l2_tls_on], 0" say
        "    db 0x74, 0x09" say
        "    mov r11, [gs:16]" say
        "    mov rax, [r11]" say
        "    dec rax" say
        "    mov [r11], rax" say
        "    mov rbx, [r11 + rax*8 + 8]" say
        "    mov rcx, rbx" say
        "    sub rcx, r12" say
        "    shr rcx, 3" say
        "    push rcx" say
        "    mov rsi, rcx" say
        "    inc rsi" say
        "    shl rsi, 3" say
        "    xor rdi, rdi" say
        "    mov rdx, 3" say
        "    mov r10, 34" say
        "    mov r8, -1" say
        "    xor r9, r9" say
        "    mov rax, 9" say
        "    syscall" say
        "    pop rdx" say
        "    mov [rax], rdx" say
        "    xor rcx, rcx" say
        # (marked: --dump-cfg's list_end, through the push after its loop)
        opt-cfg @ rc-st? and if rc-last 2 CodeOp.z! end
        top def-label rc-internal
        "    cmp rcx, rdx" say
        "    je " put done put-label nl
        "    mov r8, rdx" say
        "    dec r8" say
        "    sub r8, rcx" say
        "    shl r8, 3" say
        "    mov r9, [r12 + r8]" say
        "    mov [rax + 8 + rcx*8], r9" say
        "    inc rcx" say
        top jump rc-internal
        done def-label rc-internal
        "    mov r12, rbx" say
        push-rax
    end
end

[*] -> [* | p:ptr:rax]
inline :asm bl-buf { lea rax, [rel l2s_vars + 0x2390] } ;     # a { } list's values read, and the room
[*] -> [* | p:ptr:rax]
inline :asm bl-cap { lea rax, [rel l2s_vars + 0x2398] } ;

# A { } list's value i kept.
[*, value:int | i:int] -> [*]
word bl-put
    dup bl-cap @ >= if
        bl-cap over 1 + 2 * 16 max !
        bl-buf @ 0 == if bl-cap @ 8 * halloc else bl-buf @ bl-cap @ 8 * hrealloc end
        bl-buf swap !
    end
    8 * bl-buf @ + swap !
end

[*] -> [*]
word compile-bss-list
    nbss @ 0 tok-line @ tok-column
    let k count ol oc in
        begin
            token
            tok-len @ 0 == if
                ct-tb-n @
                let s in
                    "[parser-bss-list-invalid] " tb-append ol tb-dec ":" tb-append oc tb-dec
                    ": unterminated '{' list (missing '}')" tb-append
                    s tb-take str-text fail
                end
            end
            "}" tok= if
                break
            end
            tok @ u8@ '\'' == if
                char-value
            else
                parse-number not if
                    ct-tb-n @
                    let s in
                        "[parser-bss-list-invalid] only int/char literals are allowed in '{}' lists; got '" tb-append
                        tok @ tok-len @ tb-append "'" tb-append
                        s tb-take str-text fail
                    end
                end
            end
            # (--preview: the value in its op's text)
            32 tb-byte dup tb-dec
            count bl-put
            1 count+!
        again
        count
        # (a size :N after it, the token taken only when N is an integer)
        peek-token
        let pa pn in
            pn 1 > and-if pa u8@ ':' == end if
                tok @ tok-len @
                let ot on in
                    tok pa 1 + ! tok-len pn 1 - !
                    parse-number?
                    tok ot ! tok-len on !
                    if
                        token
                        nip
                        dup count < if
                            ct-tb-n @
                            let z s in
                                "[parser-bss-list-invalid] " tb-append ol tb-dec ":" tb-append oc tb-dec
                                ": '{}' list has more values than its size " tb-append z tb-idec
                                s tb-take str-text fail
                            end
                        end
                    else
                        drop
                    end
                end
            end
        end
        let size in
            " }" tb-append size count != if " :" tb-append size tb-dec end
            # (the size, the values, the cells past them 0)
            opt-cfg @ rc-st? and if rc-flush end
            "    ; bss list literal" say
            "    lea rax, [rel bss_list_" put k put-dec "]" say
            "    mov qword [rax], " put size put-dec nl
            0
            let i in
                while i count < do
                    bl-buf @ i 8 * + @
                    dup is? [-2147483648..2147483647] if
                        "    mov qword [rax + " put i 1 + 8 * put-dec "], " put put-sdec nl
                    else
                        "    mov r11, " put put-sdec nl
                        "    mov qword [rax + " put i 1 + 8 * put-dec "], r11" say
                    end
                    1 i+!
                end
            end
            size count - for
                "    mov qword [rax + " put size r@ - 1 + 8 * put-dec "], 0" say
            end
            nbss @ bss entry size !
            nbss nbss @ 1 + !
            "    sub r12, 8" say
            "    mov [r12], rax" say
            # (--dump-cfg's bss_list_literal: the op's text, marked by
            # the record of what the graph shows)
            opt-cfg @ rc-st? and if
                ct-tb-n @
                let s in
                    "bss_list_literal {" tb-append
                    count for bl-buf @ count r@ - 8 * + @ ' ' tb-byte tb-idec end
                    " }" tb-append size count != if " :" tb-append size tb-dec end
                    ct-tb s + ct-tb-n @ s - ct-str
                    ct-tb-n s !
                    rc-last swap CodeOp.z!
                end
            end
        end
    end
end

# ---- Match -----------------------------------------------------------------
#
# match [PATTERN] => BODY ... end, in runtime code: the value on top is tested
# against each clause's pattern in turn, dropped, and the body of the first
# that fits runs.  A pattern: an integer, a character, a const, a string, a
# range (10..20), alternatives (1 | 2), * (any value) or _ (the default); with
# `when GUARD`, the clause fits only if the guard, run on a copy of the value,
# leaves a nonzero cell.  A string match takes two cells.

# The [ read is a clause's header: [ ... ] followed by => or when
# (the input as it was).
[*] -> [* | bool]
word header-ahead?
    lex-keep
    let st in
        0
        begin
            token
            tok-len @ 0 == if
                break
            end
            "\\" tok= if
                token
                continue
            end
            "]" tok= if
                token
                "=>" tok= "when" tok= or or
                break
            end
        again
        st lex-back
    end
end

# ---- A match told to -O3's SSA form ---------------------------------------
#
# l2s writes a match's tests as text; for -O3's SSA form (l2s_ssa.sl's
# ssa-match-begin) each match keeps a MatchNote, named by an op of kind 24
# before its code.

[*] -> [* | p:ptr:rax]
inline :asm mn-cur { lea rax, [rel l2s_vars + 0x1db0] } ;      # the record of the match whose tests are read (0: none kept)

# A match's record begun (0: none is kept): with -O3's SSA form its op
# is made; in a plain build it is for the jump table alone (see
# mjt-finish).
[* | done:int] -> [* | r:MatchNote]
word mn-begin
    rc-st? rc-mute @ not and
    let d ok in
        ok if ssa-on? if 1 elif hot-build? if 3 else 0 end else 0 end
        dup 0 == if drop ok opt-cfg @ not crl-on? or and opt-cov @ not and if 2 else 0 end end
        let m in
            m 0 == if mn-cur 0 ! 0 ret end
            # (it stays, with its clauses and tests, in compile-time memory,
            # which a failed eval gives back)
            MatchNote.size ct-alloc
            let r:MatchNote in
                r MatchNote.size 0 fill-bytes
                d r.done!
                64 r.room!
                64 ClauseNote.size * ct-alloc r.clauses!
                mn-cur r !
                m 2 >= if 1 r.jump! end
                m 2 != if 24 r 0 rc-put end
                r
            end
        end
    end
end

# The n bytes in a place twice as large.
[*, addr:ptr | n:int] -> [* | addr:ptr]
word mn-twice
    let a n in n 2 * ct-alloc dup a n memmove end
end

# A match record's clause i.
[*, r:MatchNote | i:int] -> [* | c:ClauseNote]
word mn-clause-at swap MatchNote.clauses@ swap ClauseNote.[] end

# A clause of the match begun.
[*, hit:int | next:int] -> [*]
word mn-clause
    mn-cur @ dup 0 == if drop drop drop ret end
    let h nx r:MatchNote in
        # (room for twice as many when full)
        r.count@ r.room@ >= if
            r.clauses@ r.room@ ClauseNote.size * mn-twice r.clauses!
            r.room@ 2 * r.room!
        end
        r r.count@ mn-clause-at
        let c:ClauseNote in
            h c.hit! nx c.next! 0 c.count! 16 TestNote.size * ct-alloc c.tests! 0 c.guarded!
            # (for the jump table: where its tests' ops begin; else none, the
            # form's cell, which a default clause leaves as it is)
            r.jump@ if rc-flush rc-n @ else 0 end c.first!
        end
        1 r.count+!
    end
end

# A test of the clause begun.
[*, kind:int, a:int, b:int, str:int | len:int] -> [*]
word mn-test
    mn-cur @ dup 0 == if drop drop drop drop drop drop ret end
    let k a b s n r:MatchNote in
        r r.count@ 1 - mn-clause-at
        let c:ClauseNote in
            # (room for 16, then twice as many each time it is full: at a
            # power of 2)
            c.count@ dup 16 >= swap dup 1 - band 0 == and if
                c.tests@ c.count@ TestNote.size * mn-twice c.tests!
            end
            c.tests@ c.count@ TestNote.[]
            let t:TestNote in k t.kind! a t.a! b t.b! s t.str! n t.len! end
            1 c.count+!
        end
    end
end

# Past blanks and comments.
[*, p:ptr | e:ptr] -> [* | p:ptr]
word text-skip
    let p e in
        begin
            p e >= if p ret end
            p u8@ '#' == if
                while p e < and-if p u8@ '\n' != end do 1 p+! end
                continue
            end
            p u8@ is_space? not if p ret end
            1 p+!
        again
    end
end

# Where the token at p ends (a character literal at its closing quote's
# end).
[*, p:ptr | e:ptr] -> [* | q:ptr]
word text-token-end
    let p e in
        p u8@ '\'' == if
            p 1 +
            while dup e < and-if dup u8@ '\'' != end do
                dup u8@ '\\' == if 1 + end
                1 +
            end
            dup e < if 1 + end
            ret
        end
        p
        while dup e < and-if dup u8@ dup is_space? swap '#' == or not end do 1 + end
    end
end

# The text as a pattern's value: an integer or a character literal.
[*, addr:ptr | n:int] -> [*, value:int | ok:bool]
word text-value
    tok @ tok-len @
    let a n ot on in
        tok a ! tok-len n !
        n 2 >= and-if a u8@ '\'' == a n + 1 - u8@ '\'' == and end if
            char-literal-ok? if char-value 1 else 0 0 end
        else
            parse-number?
        end
        tok ot ! tok-len on !
    end
end

# The text of a word's body: one integer or character literal, then its end.
[*, start:ptr | end:ptr] -> [*, value:int | ok:bool]
word text-one-literal
    swap over text-skip
    let fe p in
        p fe >= if 0 0 ret end
        p fe text-token-end
        let q in
            q fe text-skip
            let r in
                r 3 + fe <= and-if r 3 "end" s= end
                r 3 + fe < if r 3 + u8@ dup is_space? swap '#' == or else 1 end and
                not if 0 0 ret end
            end
            p q over - text-value
        end
    end
end

# The word's body, read from start in the file to here, kept when it is
# one integer or character literal (a match takes the word for a constant): in
# mlit, the entry and the value.
[*, start:ptr, file:any | entry:Entry] -> [*]
word word-literal-note
    let s f e in
        f file @ != s cur @ > or if ret end
        s cur @ text-one-literal not if drop ret end
        mlit-n @
        let v i in
            # (room for 16, then twice as many each time it is full)
            i 0 == if mlit mlit @ 16 LitWord.size * hrealloc ! end
            i 16 >= i dup 1 - band 0 == and if mlit mlit @ i 2 * LitWord.size * hrealloc ! end
            mlit @ i LitWord.[] e LitWord.entry!
            mlit @ i LitWord.[] v LitWord.value!
            mlit-n i 1 + !
        end
    end
end

# The value of a word whose body is one integer or character literal,
# which a match takes for a constant.
[* | entry:Entry] -> [*, value:int | ok:bool]
word word-literal-value
    let e:Entry in
        e.kind@ 2 == if
            e.body_x@
            let f:File in
                f 0 == if 0 0 ret end
                e.body@ dup f.start@ < swap f.end@ >= or if 0 0 ret end
                e.body@ f.end@ text-one-literal
            end
            ret
        end
        0
        let i in
            while i mlit-n @ < do
                mlit @ i LitWord.[] LitWord.entry@ e == if mlit @ i LitWord.[] LitWord.value@ 1 ret end
                1 i+!
            end
        end
        0 0
    end
end

# Of a pattern's integer, character, const (its value one of those) or
# word whose body is one, the value a name in a match stands for.
[*] -> [*, value:int | ok:bool]
word pattern-value?
    tok @ tok-len @ text-value if 1 ret end
    drop
    find-word
    let e:Entry in
        e 0 == if 0 0 ret end
        e.kind@ 1 == if e.body@ e.body_n@ text-value ret end
        e word-literal-value
    end
end

# The token, a name not defined yet, tested by the match at line and
# column: its value is read after the whole program, so the test compares with
# __l2s_mvID, written at the end (put-late-matches), and an error then if it
# is no constant (match-late-check).
[*, line:int | column:int] -> [* | id:int]
word match-late
    let l clause in
        find-word 0 != if l clause pattern-fail end
        tok @ tok-len @ ".." has-text? if l clause pattern-fail end
        tok @ u8@
        let b in
            b is_alpha? b '_' == or b 128 >= or not if l clause pattern-fail end
        end
        mlate-n @
        let i in
            # (room for 16, then twice as many each time it is full)
            i 0 == if mlate 16 LateName.size * halloc ! end
            i 16 >= i dup 1 - band 0 == and if mlate mlate @ i 2 * LateName.size * hrealloc ! end
            mlate @ i LateName.[]
            let r:LateName in
                tok-len @ 1 + halloc
                let m in
                    tok-len @ for m r@ 1 - + tok @ r@ 1 - + u8@ u8! end
                    m r.name!
                end
                tok-len @ r.name_len! file @ r.file! l r.line! clause r.col!
                cur-def @ r.by! 0 r.value! 0 r.known!
            end
            mlate-n i 1 + !
            i
        end
    end
end

# The names of match-late read (the program is whole): of a definition
# written, an error when one is no constant.
[*] -> [*]
word match-late-check
    mlate-n @ 0 == if ret end
    tok @ tok-len @ file @ cur-def @
    let ot on of od in
        mlate-n @ mlate-from @ - for
            mlate @ mlate-n @ r@ - LateName.[]
            let r:LateName in
                tok r.name@ ! tok-len r.name_len@ ! file r.file@ !
                pattern-value? if
                    r.value! 1 r.known!
                else
                    drop
                    r.by@
                    let d:Entry in
                        d 0 == or-if d.label@ 0 >= end
                    end
                    if
                        cur-def r.by@ !
                        r.line@ r.col@ pattern-fail
                    end
                end
            end
        end
        tok ot ! tok-len on ! file of ! cur-def od !
    end
end

# The values of match-late's names (in .data).
[*] -> [*]
word put-late-matches
    mlate-n @ not if ret end
    "[rel __l2s_mv" mlate-n @ refs-used 1
    let used first in
        mlate-n @ for i in
            used if used i + u8@ else 1 end if
                first if "align 8" say 0 first! end
                "__l2s_mv" put i put-dec ": dq " put mlate @ i LateName.[] LateName.value@ put-hex nl
            end
        end
        used if used hfree end
    end
end

# The token is no value a match can test (an error at the match, a range's
# at the range).
[*, line:int | column:int] -> [*]
word pattern-fail
    ct-tb-n @
    let l c s in
        "[match-pattern-invalid] '" tb-append tok @ tok-len @ tb-append
        tok @ tok-len @ ".." has-text? if
            "' is no range a match can test: each end of lo..hi is an integer or a character, not a name" tb-append
            # (at its place, not the match's)
            s tok-line @ tok-column tok-len @ pattern-error-at
        else
            "' is not a value a match in runtime code can test: an integer, a character, a string, a range (lo..hi) or a constant" tb-append
        end
        s tb-take str-text l c match-emit-fail
    end
end noreturn

# The token is an integer that does not fit in 64 bits (an error at the
# match).
[*, line:int | column:int] -> [*]
word pattern-big-fail
    ct-tb-n @
    let l c s in
        "[match-pattern-invalid] '" tb-append tok @ tok-len @ tb-append
        "' does not fit in 64 bits (the range is -9223372036854775808 .. 18446744073709551615)" tb-append
        s tb-take str-text l c match-emit-fail
    end
end noreturn

# The text from start on in ct-tb, an error of a pattern with its own place in
# it ("... at L:C"), at that place.
[*, start:int, line:int, column:int | len:int] -> [*]
word pattern-error-at
    let s l c n in
        " at " tb-append l tb-dec ":" tb-append c tb-dec
        dg-col c ! dg-len n ! dg-line l !
        s tb-take str-text 0 0 file @ l fail-at
    end
end noreturn

# The token is none of the rewrite-only forms refused in a pattern: $*..., !X,
# or a text ending with ?, * or +.
[*] -> [*]
word pattern-form-check
    tok @ tok-len @
    let a n in
        n 1 > if
            ct-tb-n @
            let s in
                a u8@ '$' == a 1 + u8@ '*' == and if
                    "[match-pattern-invalid] '" tb-append a n tb-append
                    "' is a rewrite-only form; write '\\" tb-append a n tb-append "' for the literal" tb-append
                    s tok-line @ tok-column n pattern-error-at
                end
                a u8@ '!' == if
                    "[match-pattern-invalid] '" tb-append a n tb-append
                    "' (negation) is a rewrite-only form; write '\\" tb-append a n tb-append
                    "' for the literal" tb-append
                    s tok-line @ tok-column n pattern-error-at
                end
                a n + 1 - u8@
                let q in
                    q is? ['?' | '*' | '+'] if
                        "[match-pattern-invalid] '" tb-append a n tb-append
                        "' ends with the rewrite quantifier '" tb-append q tb-byte "'; write '\\" tb-append
                        a n tb-append "' for the literal" tb-append
                        s tok-line @ tok-column n pattern-error-at
                    end
                end
            end
        end
    end
end

# The token is the pattern's only one and _: the default clause, [_].
[*, alternatives:any | tokens:any] -> [* | bool]
word default-pattern?
    let na nt in
        "_" tok= not if 0 ret end
        na 0 != nt 1 != or if 0 ret end
        peek-token "]" s=
    end
end

# The token added to the text before it of the same range (start, len),
# which becomes the token: in its place in the source, else a new text.
[*, start:ptr | len:int] -> [*]
word range-more
    let a n in
        tok @ a n + - let gap in
            gap 0 >= gap 64 < and if gap for a n + r@ 1 - + u8@ is_space? not if -1 gap! end end else -1 gap! end
            gap 0 >= if tok-len n gap + tok-len @ + ! tok a ! ret end
        end
        ct-tb-n @ let s in a n tb-append tok @ tok-len @ tb-append s tb-take str-text end
        tok-len swap ! tok swap !
    end
end

# The text starts with "..".
[*, addr:ptr | n:int] -> [* | bool]
word range-dots? 1 > if dup u8@ '.' == swap 1 + u8@ '.' == and else drop 0 end end

# A range with a character at an end is more than one token (a quote ends
# a token): `'0'`, `..`, `'9'`, or `0..`, `' '`: they are made one, the token.
[*] -> [*]
word range-join
    tok @ tok-len @
    let a n in
        a u8@ '\'' == if
            peek-token range-dots? not if ret end
            token a n range-more
            tok @ a! tok-len @ n!
        end
        # (its other end)
        n 2 > a n range-dots? not and and-if a n + 2 - 2 range-dots? end not if ret end
        peek-token let b m in
            m 0 == b m "]" s= or b m "|" s= or b m "," s= or if ret end
            a u8@ '\'' == b u8@ '\'' == or not if ret end
        end
        token a n range-more
    end
end

# The end of a range is a character.
[*, addr:ptr | n:int] -> [* | bool]
word range-char? 2 > if u8@ '\'' == else drop 0 end end

# The two ends' texts of a range whose ".." is at k, without spaces.
[*, addr:ptr, n:int | k:int] -> [*, a:ptr, an:int, b:ptr | bn:int]
word range-ends
    let a n k in
        a k while dup 0 > and-if 2dup + 1 - u8@ is_space? end do 1 - end
        a k + 2 + n k - 2 - while dup 0 > and-if over u8@ is_space? end do 1 - swap 1 + swap end
    end
end

# One end of a pattern's lo..hi: a character, or decimal, or hex after 0x, after an
# optional '-'; ok 2 when it does not fit in 64 bits (as an integer literal's
# range).
[*, addr:ptr | n:int] -> [*, value:int | ok:bool]
word pattern-range-end
    2dup range-char? if text-value ret end
    0 0 0 0
    let a n i v hex big in
        n 0 > if
            a u8@ '-' == if 1 i! end
        end
        n i 2 + > if
            a i + u8@ '0' == if
                a i + 1 + u8@ is? ['x' | 'X'] if 1 hex! 2 i+! end
            end
        end
        i n >= if 0 0 ret end
        hex if 16 else 10 end
        let base in
            while i n < do
                a i + u8@ digit-value
                dup base >= if drop 0 0 ret end
                dup v base fits? not if 1 big! end
                v base * + v!
                1 i+!
            end
        end
        a u8@ '-' == if
            v 0 < v 1 63 shl != and if 1 big! end
            0 v -
        else v end
        big if 2 else 1 end
    end
end

# A match whose clauses so far test no value: the cells of its value, 2 a
# string's or 1 a number's, as the next clause that tests one has it, read
# ahead (the code of the first test needs it): a '[' at the match's depth, its
# first value before a ']' followed by => or when.
[*] -> [* | cells:int]
word match-cells-ahead
    lex-keep mdepth @
    let st d in
        # (the token may be the first clause's '[')
        0 "[" tok= 0 0 1 0
        let depth hdr hk cand cells elm in
            begin
                token
                tok-len @ 0 == mdepth @ d < or "word" tok= or if break end
                cand if
                    "=>" tok= "when" tok= or if cand cells! break end
                    0 cand!
                end
                hdr if
                    "]" tok= if 0 hdr! hk cand! continue end
                    hk 0 == if
                        "*" tok= "_" tok= or "|" tok= or "," tok= or not if
                            tok @ u8@ '"' == if 2 else 1 end hk!
                        end
                    end
                    continue
                end
                "[" tok= depth 0 == and if 1 hdr! 0 hk! continue end
                "elif" tok= if -2 depth - elm! continue end
                "if" tok= if
                    elm -2 depth - == if 0 elm! continue end
                    1 depth+!
                    continue
                end
                "while" tok= "for" tok= or "begin" tok= or "match" tok= or block-opener? or if
                    1 depth+!
                    continue
                end
                "end" tok= "again" tok= or if
                    depth 0 == if break end
                    -1 depth+!
                end
            again
            cells
        end
        st lex-back
    end
end

# rax compared with the value: an immediate when it fits in 32 bits.
[* | value:int] -> [*]
word put-cmp
    dup -2147483648 >= over 2147483648 < and if
        "    cmp rax, " put put-sdec nl ret
    end
    "    mov rbx, " put put-hex nl
    "    cmp rax, rbx" say
end

# The value tested into rax, when the flag says so: a clause's first test
# (its alternatives after it find it there).
[* | bool] -> [*]
word put-load if "    mov rax, [r12]" say end end

# The test of a number (or a range of them, lo..hi: else the text is a value),
# in the match at line and column; LOAD: the value is read into rax first.
[*, hit:int, line:int, column:int | load:bool] -> [*]
word number-test
    tok @ tok-len @ 0 0 0 0
    let ml mc ld a n k rlo rhi rbig in
        # (the first "..")
        0
        while dup n 1 - < and-if a over + dup u8@ '.' == swap 1 + u8@ '.' == and not end do 1 + end
        k!
        k n 1 - < if
            k 0 > k 2 + n < and and-if a k + 2 + n k - 2 - ".." has-text? not end
            and-if
                a n k range-ends let la ln ha hn in
                    la ln pattern-range-end dup 2 == if 1 rbig! end swap rlo!
                    and-if ha hn pattern-range-end dup 2 == if 1 rbig! end swap rhi! end
                end
            end
            not if n k! end
        end
        k n 1 - < if
            rlo rhi new-label
            let hit lo hi out in
                rbig if
                    ct-tb-n @
                    let s in
                        "[match-pattern-invalid] the range '" tb-append a n tb-append
                        "' does not fit in 64 bits (the range is -9223372036854775808 .. 18446744073709551615) at " tb-append
                        tb-tok-at
                        s tb-take str-text fail-here
                    end
                end
                lo hi > if
                    ct-tb-n @
                    let s in
                        "[match-pattern-invalid] empty range '" tb-append a n tb-append
                        "' (its start is past its end) at " tb-append tok-line @ tb-dec ":" tb-append
                        tok-column tb-dec
                        s tb-take str-text fail-here
                    end
                end
                1 lo hi 0 0 mn-test
                ld put-load
                lo put-cmp
                "    jl " put out put-label nl
                hi put-cmp
                "    jle " put hit put-label nl
                out def-label
            end
        else
            int-literal nip nip if ml mc pattern-big-fail end
            pattern-value? if
                ld put-load
                dup 0 swap 0 0 0 mn-test put-cmp
            else
                # (a name defined later: its value read at the end, the
                # match then no jump table nor SSA form's)
                drop ml mc match-late
                3 0 0 0 0 mn-test
                mn-cur @ if mn-cur @ 1 MatchNote.unfit! end
                ld put-load
                "    cmp rax, [rel __l2s_mv" put put-dec "]" say
            end
            "    je " put put-label nl
        end
    end
end

# The test of a string.
[* | hit:int] -> [*]
word string-test
    new-label decode-string over over string-index
    let hit out a n k in
        2 0 0 k n mn-test
        0 n for a r@ 1 - + u8@ 0 == or end if mn-cur @ if mn-cur @ 1 MatchNote.unfit! end end
        "    mov rcx, [r12]" say
        "    cmp rcx, " put n put-dec nl
        "    jne " put out put-label nl
        "    mov rsi, [r12 + 8]" say
        "    lea rdi, [rel S" put k put-dec "]" say
        "    repe cmpsb" say
        "    je " put hit put-label nl
        out def-label
    end
end

# A match clause's key (each alternative after a 2 byte, each element after a
# 1 byte) with the text after it.
[*, key:StrRec, addr:ptr | n:int] -> [* | key:StrRec]
word mk-key+
    ct-tb-n @
    let k a n s in
        k str-text tb-append a n tb-append s tb-take
    end
end

[*, key:StrRec | byte:int] -> [* | key:StrRec]
word mk-byte+
    ct-tb-n @
    let k b s in
        k str-text tb-append b tb-byte s tb-take
    end
end

# A clause's pattern (not the default's, [_]) checked against the
# unguarded clauses' before it: the
# same pattern again can never be selected (a warning, at its '['); the key
# kept when the clause has no guard (a guard may fail).
[*, keys:CtList, key:StrRec, line:int, column:int, file:File | guarded:any] -> [*]
word mk-duplicate
    let ks:CtList k l c f g in
        0
        ks.count@ for
            ks r@ 1 - list-at val@ nip str-text k str-text s= or
        end
        dup and-if f quiet-file? not end if
            "warning" "match-duplicate-pattern" "duplicate match pattern; this clause can never be selected"
            f file-abs-path str-text l c 1 + 1 dg-render
            dg-warns dg-warns @ 1 + !
        end
        g or not if ks 1 k list-push end
    end
end

# An error of a match found when its code is written: at its keyword, while
# emitting the definition.
[*, msg-addr:ptr, msg-len:int, line:int | column:int] -> [*]
word match-emit-fail
    let ma mn l c in
        dg-pemit cur-def @ !
        dg-col c ! dg-len 1 ! dg-line l !
        ma mn 0 0 file @ l fail-at
    end
end noreturn

# The match's block, opened at its keyword, is open while a pattern is read.
[*, line:int | column:int] -> [*]
word match-frame
    let l c in
        ctl ctl-n @ Block.[] dup 2 Block.kind! 0 Block.merged!
        ctl-fr ctl-n @ BlockFrame.[]
        dup 0 BlockFrame.frame! dup 5 BlockFrame.type! dup chain-line @ BlockFrame.given! dup l BlockFrame.line! dup wdepth @ BlockFrame.withs! c BlockFrame.col!
        ctl-n ctl-n @ 1 + !
    end
end

[*] -> [*]
word compile-match
    cv-gbase @ cv-gk @ cv-mbody @
    let ob ok obody in
        # (after the match's own point, the next one made)
        cv-gbase cv-n @ ! cv-gk 0 ! cv-mbody 0 !
        compile-match-clauses
        cv-gbase ob ! cv-gk ok ! cv-mbody obody !
    end
end

# ---- A dense match's jump table ---------------------------------------------
#
# A match whose clauses test integers alone, without guards (a last [_] its
# default), with at least 4 values spanning at most 4 times as many and 4096,
# picks its clause from a table of 32-bit offsets, indexed by the value less
# the lowest.  The clauses are compiled as any match's, their tests' ops noted
# (mn-clause); at its end those ops are taken out and the table's code put in
# their place: each clause's entry jumps to its code, which drops the value,
# the table's miss to the default's (or past the clauses, where the value is
# dropped).

# The value is among them.
[*, value:int, values:CaseValue | count:int] -> [* | bool]
word mjt-has?
    let v vs n in
        n for vs r@ 1 - CaseValue.[] CaseValue.value@ v == if 1 ret end end
        0
    end
end

# The match's distinct values, each with the first clause that tests it
# (CaseValues, on the heap), and its default clause (-1: none); flag 0 when it
# cannot have a table (a guard, a test of another kind).
[* | r:MatchNote] -> [*, default:any, values:ptr|0, count:int | bool]
word mjt-plan
    let r:MatchNote in
        -1 0 0 r.count@
        let def vals cnt nc in
            nc 0 == if def 0 0 0 ret end
            0
            nc for r r@ 1 - mn-clause-at ClauseNote.count@ + end
            CaseValue.size * 16 max halloc vals!
            0
            let c in
                while c nc < do
                    r c mn-clause-at
                    let cl:ClauseNote in
                        cl.guarded@ if vals hfree def 0 0 0 ret end
                        0
                        let t in
                            while t cl.count@ < do
                                cl.tests@ t TestNote.[]
                                let ts:TestNote in
                                    ts.kind@ 4 == cl.count@ 1 == and c nc 1 - == and if
                                        c def!
                                    else
                                        ts.kind@ 0 != if vals hfree def 0 0 0 ret end
                                        ts.a@ vals cnt mjt-has? not if
                                            vals cnt CaseValue.[] dup ts.a@ CaseValue.value! c CaseValue.clause!
                                            1 cnt+!
                                        end
                                    end
                                end
                                1 t+!
                            end
                        end
                    end
                    1 c+!
                end
            end
            def vals cnt 1
        end
    end
end

# The index of the label's op from start on (-1: none): a clause's tests
# end where its code's label is.
[*, start:int | label:int] -> [* | end:int]
word mjt-end-at
    let i l in
        while i rc-n @ < do
            rc-ops @ i CodeOp.[]
            dup CodeOp.kind@ 10 == swap CodeOp.x@ l == and if i ret end
            1 i+!
        end
        -1
    end
end

# The table's labels: L_mjt_N_ (N the match's).
[* | n:int] -> [*]
word mjt-name "L_mjt_" put put-dec "_" put end

# n things of an array moved.
[*, base:ptr, to:int, from:int, n:int | size:int] -> [*]
word mjt-move
    let b to from n size in
        b to size * + b from size * + n size * memmove
    end
end

# The n things at p put before those from s to p.
[*, base:ptr, s:int, p:int, n:int | size:int] -> [*]
word mjt-ops-first
    let b s p n size in
        n size * halloc
        let tmp in
            tmp b p size * + n size * memcpy 2drop
            b s n + s p s - size mjt-move
            b s size * + tmp n size * memcpy 2drop
            tmp hfree
        end
    end
end

# The match's tests replaced by its jump table, when it can have one.
[* | r:MatchNote] -> [*]
word mjt-finish
    dup 0 == if drop ret end
    dup MatchNote.jump@ 0 == if drop ret end
    dup MatchNote.cells@ 1 != if drop ret end
    dup mjt-plan
    let r:MatchNote def vals:CaseValue cnt ok in
        ok not if ret end
        cnt 4 < if vals hfree ret end
        vals.value@ vals.value@ r.count@
        let lo hi nc in
            cnt for vals r@ 1 - CaseValue.[] CaseValue.value@ dup lo min lo! hi max hi! end
            # (the span, unsigned: hi less lo is exact modulo 2^64)
            hi lo - dup 4096 u< swap 1 + cnt 4 * <= and not if vals hfree ret end
            # (where each clause's tests end: its code's label)
            nc 8 * halloc
            let ends in
                0
                let c in
                    while c nc < do
                        r c mn-clause-at
                        dup ClauseNote.first@ swap ClauseNote.hit@ mjt-end-at
                        dup 0 < if drop ends hfree vals hfree ret end
                        ends c 8 * + swap !
                        1 c+!
                    end
                end
                # (the tests' ops out, the last clause's first)
                nc for
                    r r@ 1 - mn-clause-at ClauseNote.first@ ends r@ 1 - 8 * + @
                    let st en in
                        rc-ops @ st en rc-n @ en - CodeOp.size mjt-move
                        opt-cfg @ if rc-ln @ st en rc-n @ en - 8 mjt-move end
                        rc-n rc-n @ en st - - !
                    end
                end
                ends hfree
            end
            hi lo - 1 +
            r 0 mn-clause-at ClauseNote.first@
            rc-flush rc-n @
            new-label
            let span s0 p0 tl in
                # (each value's clause, -1 none)
                span 8 * halloc
                let slots in
                    span for slots r@ 1 - 8 * + -1 ! end
                    cnt for
                        vals r@ 1 - CaseValue.[] dup CaseValue.value@ lo - 8 * slots + swap CaseValue.clause@ !
                    end
                    # (each entry the code of its clause, which drops the
                    # value; a miss the default's, else past the clauses,
                    # where the value is dropped)
                    def 0 >= if r def mn-clause-at ClauseNote.hit@ else r nc 1 - mn-clause-at ClauseNote.next@ end
                    let miss in
                        "    mov rax, [r12]" say
                        "    mov rcx, " put lo put-sdec nl
                        "    sub rax, rcx" say
                        "    cmp rax, " put span 1 - put-dec nl
                        "    ja " put miss put-label nl
                        "    lea rcx, [rel " put tl mjt-name "t]" say
                        "    movsxd rax, dword [rcx + rax*4]" say
                        "    add rax, rcx" say
                        "    jmp rax" say
                        "    align 4" say
                        tl mjt-name "t:" say
                        0
                        let k in
                            while k span < do
                                "    dd " put
                                k 8 + span min k
                                let stop j in
                                    while j stop < do
                                        j k > if ", " put end
                                        slots j 8 * + @
                                        dup 0 < if drop miss else r swap mn-clause-at ClauseNote.hit@ end put-label
                                        " - " put tl mjt-name "t" put
                                        1 j+!
                                    end
                                end
                                nl
                                8 k+!
                            end
                        end
                    end
                    slots hfree
                end
                rc-flush
                # (the table's ops before the clauses')
                rc-ops @ s0 p0 rc-n @ p0 - CodeOp.size mjt-ops-first
                opt-cfg @ if rc-ln @ s0 p0 rc-n @ p0 - 8 mjt-ops-first end
            end
        end
        vals hfree
    end
end

# The match's clauses and its end (see compile-match).
[*] -> [*]
word compile-match-clauses
    tok-line @ tok-column
    new-label 0
    lg-on @ lg-mute @ 0 == and if lg-mt lg-mtn @ MatchCells.[] else 0 end
    2 pick mn-begin
    opt-cfg @ rc-st? and rc-mute @ 0 == and if rc-flush cfg-place rc-n @ else 0 -1 end
    cfg-mark @ 0 2 0
    # (members: 1 when the first pattern is NAME.MEMBER, an enum's, 0 when not, 2 before it;
    # wild: 1 when the clause being read has the pattern *, 2 after one that has it and no guard)
    let ml mc done cells mrec:MatchCells sr:MatchNote mpl mix mold mop members wild in
        1 cfg-mark!
        done 8 pv-name
        mrec if
            0 mrec.cells! 0 mrec.first! 0 mrec.last! lg-mtn lg-mtn @ 3 + !
        end
        lg-buf lg-n @ + mop!
        10 mrec lg-lab
        token
        "end" tok= if
            "    add r12, 8" say
            mold cfg-mark!
            ret
        end
        "[" tok= not if
            # (the match block is open)
            ctl ctl-n @ Block.[] 2 Block.kind!
            ctl-fr ctl-n @ BlockFrame.[]
            dup 0 BlockFrame.frame! dup 5 BlockFrame.type! dsp-at let f:BlockFrame l c in l f.line! c f.col! end
            ctl-n ctl-n @ 1 + !
            ct-tb-n @
            let s in
                "[match-pattern-invalid] 'match' must be followed by a '[pattern] =>' clause at " tb-append
                tb-dsp-at s tb-take str-text fail
            end
        end
        list-make 0
        let keys hasdef in
        begin
            # (the clause's '[' and its pattern's key)
            tok-place
            ct-tb-n @ let s in 2 tb-byte s tb-take end
            new-label new-label
            let ol oc of key hit next in
                # (named now: its tests' text names it before it is taken)
                hit 9 rc-name-label
                mn-cur sr ! hit next mn-clause
                ml mc match-frame
                # (a pattern read: its tokens in the alternative, its
                # elements, a ',' or an element next, the alternatives before
                # it, a default [_], more than one element, the last token's
                # place)
                0 0 1 0 0 0 0 0
                let nt ne ex na isdef multi pl pc in
                begin
                    token
                    tok-len @ 0 == if
                        "unterminated pattern" fail
                    end
                    "]" tok= "|" tok= or if
                        nt 0 == if
                            ct-tb-n @ "[match-pattern-invalid] empty alternative in pattern" tb-append
                            "|" tok= if
                                tok-line @ tok-column 1 pattern-error-at
                            end
                            na if pl pc 1 pattern-error-at end
                            ol oc 1 + 1 pattern-error-at
                        end
                        ex if
                            ct-tb-n @ "[match-pattern-invalid] trailing ',' in pattern" tb-append
                            pl pc 1 pattern-error-at
                        end
                    end
                    "]" tok= if
                        ctl-n ctl-n @ 1 - !
                        break
                    end
                    tok-at pc! pl!
                    "|" tok= if
                        1 na+! 0 nt! 0 ne! 1 ex!
                        key 2 mk-byte+ key!
                        continue
                    end
                    1 nt+!
                    ex not if
                        "," tok= not if
                            ct-tb-n @ "[match-pattern-invalid] expected ',' between pattern elements, got '" tb-append
                            tok @ tok-len @ tb-append "'" tb-append
                            tok-line @ tok-column tok-len @ pattern-error-at
                        end
                        1 ex!
                        continue
                    end
                    "," tok= if
                        ct-tb-n @ "[match-pattern-invalid] empty pattern element" tb-append
                        tok-line @ tok-column 1 pattern-error-at
                    end
                    0 ex! 1 ne+!
                    # (an escaped token: its text after the '\')
                    "\\" tok= if
                        token
                    else
                        tok @ u8@ '\\' == if
                            tok tok @ 1 + ! tok-len tok-len @ 1 - !
                        else
                            pattern-form-check
                            range-join
                        end
                    end
                    # (one value an alternative in runtime code: an error when
                    # the match's code is written)
                    ne 1 > if 1 multi! continue end
                    tok @ u8@ '$' == tok-len @ 1 > and if
                        "[match-pattern-invalid] bindings ($name) in a match pattern are compile-time only"
                        ml mc match-emit-fail
                    end
                    key 1 mk-byte+ key!
                    na nt default-pattern? if
                        1 isdef!
                        4 0 0 0 0 mn-test
                        hit jump
                        continue
                    end
                    "*" tok= if
                        wild 1 max wild!
                        key "W" mk-key+ key!
                        3 0 0 0 0 mn-test
                        hit jump
                        continue
                    end
                    members 2 == if
                        tok @ u8@ '"' == tok @ u8@ '\'' == or tok @ tok-len @ ".." has-text? or tok @ tok-len @ '.' index_of_byte 0 <= or not members!
                    end
                    tok @ tok-len @ ".." has-text? tok @ u8@ '"' != and if
                        key "N" mk-key+ key!
                    else
                        key "L" mk-key+ key!
                    end
                    key tok @ tok-len @ mk-key+ key!
                    tok @ u8@ '"' == if
                        cells 1 == if
                            "[match-pattern-invalid] a match tests numbers or strings, not both"
                            ml mc match-emit-fail
                        end
                        2 cells!
                        hit string-test
                    else
                        cells 2 == if
                            "[match-pattern-invalid] a match tests numbers or strings, not both"
                            ml mc match-emit-fail
                        end
                        1 cells!
                        hit ml mc na 0 == number-test
                    end
                again
                cells 0 == if
                    match-cells-ahead cells!
                end
                next jump
                0 cfg-mark!
                hit def-label
                1 cfg-mark!
                token
                isdef "when" tok= and if
                    ml mc match-frame
                    ct-tb-n @ "[match-pattern-invalid] the default clause '[_]' takes no guard" tb-append
                    tok-line @ tok-column tok-len @ pattern-error-at
                end
                hasdef if
                    ml mc match-frame
                    ct-tb-n @ "[match-pattern-invalid] the default clause '[_]' must be the last clause" tb-append
                    ol oc 1 + 1 pattern-error-at
                end
                isdef if 1 hasdef! end
                multi if
                    "[match-pattern-invalid] a match pattern in runtime code is one value ([a | b] for alternatives)"
                    ml mc match-emit-fail
                end
                isdef not if keys key ol oc of "when" tok= mk-duplicate end
                end
                "when" tok= if
                    wild 1 == if 0 wild! end
                    sr if sr sr.count@ 1 - 0 max mn-clause-at 1 ClauseNote.guarded! end
                    cells 2 == if
                        "    mov rax, [r12 + 8]" say
                        push-rax
                        "    mov rax, [r12 + 8]" say
                    else
                        "    mov rax, [r12]" say
                    end
                    push-rax
                    blk-type 5 !
                    # (a guard's code is not in the definition's ops: they are
                    # the match's)
                    open-line ml ! open-col mc !
                    rc-fence rc-fence @ 1 + !
                    # (--coverage: its points among the match's tests; the
                    # clause's body is after the one before)
                    cv-def @ cv-file @ cv-line @ rc-st?
                    let gd gf gl grc in
                        cv-gmode cv-gmode @ 1 + !
                        opt-cov @ ct-target @ not and cur-def @ and if
                            # (recorded: a mark op, its point made with the
                            # ops'; -7 the first clause's)
                            grc if
                                rc-flush 0 cv-mbody @ if -8 else -7 end 0 rc-add
                            else
                                cov-mark-tok
                            end
                        end
                        mrec if
                            mrec lg-guard
                        else
                            lg-mute lg-mute @ 1 + !
                            -1 2 0 block-body 6 expect
                            lg-mute lg-mute @ 1 - !
                        end
                        cv-gmode cv-gmode @ 1 - !
                        cv-mbody @ grc not and if cv-def gd ! cv-file gf ! cv-line gl ! end
                    end
                    rc-fence rc-fence @ 1 - !
                    next branch rc-internal
                else
                    "=>" tok= not if
                        "expected => or when" fail-tok
                    end
                    wild if 2 wild! end
                end
                hit 9 pv-name
                mrec if cells mrec.cells! end
                6 hit lg-lab
                "    add r12, " put cells 8 * put-dec nl
                mold cfg-mark!
                blk-type 5 !
                open-line ml ! open-col mc !
                -1 2 0 block-body
                cv-mbody 1 !
                11 lg-op0 5 done lg-lab
                3 cfg-mark!
                done jump
                1 cfg-mark!
                next def-label
                dup 0 == if
                    drop break
                end
                5 expect
            end
        again
        hasdef
        end
        mrec if
            cells mrec.cells!
            # (no default: the way past every clause; 2 when an enum's members
            # are matched, as a rule all of them)
            dup wild 2 == or not if mop members 1 == if 2 else 1 end LogOp.n! end
        end
        sr if cells sr.cells! end
        6 done lg-lab
        # (the value dropped where every clause failed: not after a last
        # [_], which nothing gets past)
        not if "    add r12, " put cells 8 * put-dec nl end
        mold cfg-mark!
        done def-label
        # (its first op is match_select, at the match)
        mix 0 >= mix rc-n @ < and if rc-ln @ mix 8 * + mpl 2 bor ! end
        sr mjt-finish
    end
end
