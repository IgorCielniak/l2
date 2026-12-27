# A randomized check of the -O3 SSA form: random words of plain stack code
# (shuffles, arithmetic, comparisons, constant shifts and divisions (some
# where branches tell the dividend's sign, or that of the value a loop
# passes round; the same on two ways of three), pick, memory (a global's
# cell, a block's cells and bytes at offsets known and not), the return
# stack (rswap too), `with` locals, if/else (tests inside tests of the same
# value), for, while and begin loops, small words inlined into them, for
# loops whose last values have a closed form, fills of the block's cells
# and bytes and copies within it) print the same and exit the same built
# with -O3 as without any optimization (--no-peephole), and most of them
# do go through the SSA form (--ir-report), checked by the compiler as
# built and after its passes (L2_IR_VERIFY).  Some helpers are not
# inlined: the words call them with the stacks written back to memory, or
# in registers; every program also has words that take the top cell of
# their caller's return stack (one pushed for them, a value left in its
# place), an :asm word that is a call (it changes rbx and r14), one put in
# place that changes registers without naming them, two put in place that
# keep to their cells (their arguments written, the values below them kept
# in registers), three put in place on registers (their arguments loaded
# first, their results written last), a C function (labs) and a word
# calling it, words that recurse, and one of two values in and two out.
# Words call a word through its address (`call`: its effect not known to
# the SSA form), pick and rpick at a depth it does not know, call a
# variadic C function (snprintf), shift by counts not known, run loops
# that leave a cell each round, jump to a word (`jmp`), leave a cell on the
# return stack for their caller and take one of their caller's, match on
# strings (one longer than 256 bytes) and with guards of control flow, and
# pass a local's address to a word or store a byte of a local.
#
# Program i is tools/test_ir.py's: made from Python's
# random.Random(seed * 100003 + i) (mt.sl, pyrandom.sl).  The compiler is
# the one under test (support.sl's compiler-path: L2C).
#
#   tools/l2tests/run.sh tools/l2tests/test_ir.sl                  # 150 programs, seed 1
#   L2_IR_N=1000 L2_IR_SEED=7 tools/l2tests/run.sh tools/l2tests/test_ir.sl
#
# (test_ir.py's -n and --seed; a failing program is always shown.)  The
# programs are split between 10 tests (those whose index leaves the row's
# remainder), which run at once.

import ./fuzz_support.sl

#consts [*] -> [*, addr | len]
# Python's CONSTANTS, as words.
word consts "0 1 2 3 7 -1 -5 13 100 2147483648 -8589934592 255 4611686018427387904" end
#consts8 [*] -> [*, addr | len]
# CONSTANTS[:8].
word consts8 "0 1 2 3 7 -1 -5 13" end
#consts9 [*] -> [*, addr | len]
# CONSTANTS[:9].
word consts9 "0 1 2 3 7 -1 -5 13 100" end
#compares [*] -> [*, addr | len]
# Python's COMPARE.
word compares "< > <= >= == != u< u> u<= u>=" end

# making pr's own code (which does not call pr)
global in-pr

#match-str [* | i] -> [*, addr | len]
# The i-th string of the runtime matches: "ab", "xyz", "q",
# "a longer string!", "exactly8", or 300 L's.
word match-str
    dup 5 == if drop "L" 300 str_repeat ret end
    >r "ab,xyz,q,a longer string!,exactly8" 44 r> item-at
end

#guard [* | i] -> [*, addr | len]
# The i-th pattern of the runtime match on the top cell.
word guard
    >r "[0],[1 | 2],[3..9],[-5..-1],[100],[*] when 7 >,[*] when dup 0 < if drop 1 else 3 band 2 == end,[*] when 0 swap 3 for over + end nip 20 >"
    44 r> item-at
end

#cmp-text [* | sb] -> [* | sb]
# c(): one of the first 9 constants and a comparison, appended.
word cmp-text consts9 g-pick +s " " +s compares g-pick +s end

#ir-block [*, depth, size, nest, cells | helpers] -> [*, addr | len]
# test_ir.py's gen_block: SIZE random steps of words that leave the stack
# DEPTH deep, as they find it (a new string).
word ir-block
    let depth size nest cells helpers in
        64 strbuf_new depth 0
        with sb d x in
            size for
                g-rnd x swap !
                x @ 0.08 f< d @ 2 >= and if
                    g-rnd
                    let r in
                        r 0.15 f< if
                            # a call through a word's address (its effect not known to the SSA form)
                            sb @ part "&dsub call" +s drop d -1 +!
                        elif r 0.3 f< if
                            # pick at a depth the SSA form does not know
                            sb @ part "zero @ " +s d @ 6 min g-below +n " + pick" +s drop d 1 +!
                        elif r 0.42 f< if
                            # a variadic C function: the length snprintf would write
                            sb @ part "0 0 \"%ld:%ld\" drop 4 pick 4 pick 2 snprintf nip nip" +s drop d -1 +!
                        elif r 0.56 f< if
                            # a shift by a count not known
                            sb @ part "over 63 band " +s "shl shr sar" g-pick +s drop
                        elif r 0.68 f< in-pr @ not and if
                            # a loop that leaves a cell each round (depths that differ where it joins)
                            0 3 g-int
                            let n in
                                sb @ part "0 " +s n +n " for r@ 3 * end" +s n for " +" +s end drop
                            end
                            d 1 +!
                        elif r 0.78 f< if
                            # a word ending in a jump to another
                            sb @ part "tj" +s drop d -1 +!
                        elif r 0.9 f< if
                            # rpick at a depth not known
                            sb @ part ">r >r zero @ 1 + rpick r> r>" +s drop d 1 +!
                        else
                            # a word leaving a cell on the return stack, one taking it back
                            sb @ part consts8 g-pick +s " rl rt +" +s drop
                        end
                    end
                elif x @ 0.07 f< d @ 1 >= and nest 2 < and if
                    # a runtime match on a string
                    _py_rng @ 6 2 py-sample
                    let smp in
                        smp @ match-str smp 8 + @ match-str
                        smp 16 free
                    end
                    d @ 1 3 g-int nest 1 + cells helpers ir-block
                    d @ 1 3 g-int nest 1 + cells helpers ir-block
                    d @ 1 3 g-int nest 1 + cells helpers ir-block
                    let s1 s1n s2 s2n a0 a0n a1 a1n a2 a2n in
                        sb @ part "dup 1 band if \"" +s s1 s1n +s "\" else \"" +s s2 s2n +s
                        "\" end match [\"" +s s1 s1n +s "\"] => " +s a0 a0n +t
                        " [\"" +s s2 s2n +s "\" | \"zz\"] => " +s a1 a1n +t
                        " [_] => " +s a2 a2n +t " end" +s drop
                    end
                else
                    sb @ d @ nest cells helpers ir-step d swap ! drop
                end
            end
            while d @ depth > do
                # (two cells for the binary words: none below the block's own)
                sb @ part d @ 2 >= if "+ bxor drop nip -" g-pick else "drop" end +s drop
                d -1 +!
            end
            while d @ depth < do
                sb @ part "42" +s drop
                d 1 +!
            end
            sb @ strbuf_detach
        end
    end
end

#ir-step [*, sb, d, nest, cells | helpers] -> [*, sb | d]
# One step of ir-block past the call-like words and string matches: its
# words appended, the new depth.
word ir-step
    with sb d nest cells helpers in
        g-rnd
        let c in
            c 0.16 f< d @ 1 < or if
                sb @ part consts g-pick +s drop d 1 +!
            elif c 0.34 f< d @ 2 >= and if
                sb @ part "+ - * band bor bxor == != < > <= >= min max" g-pick +s drop d -1 +!
            elif c 0.40 f< if
                sb @ part "neg bnot inc dec not abs" g-pick +s drop
            elif c 0.44 f< d @ 1 >= and if
                sb @ part 0 70 g-int +n " " +s "shl shr sar" g-pick +s drop
            elif c 0.48 f< d @ 1 >= and if
                # (by -1, of a value halved: the least number's quotient traps)
                "3 -7 1 10 8 -16 1000000007 -1 2 64" g-pick
                let k kn in
                    sb @ part k kn "-1" streq if "1 sar " +s end k kn +s " " +s "/ %" g-pick +s drop
                end
            elif c 0.52 f< d @ 1 >= and if
                sb @ part d @ 6 min g-below +n " pick" +s drop d 1 +!
            elif c 0.64 f< if
                sb @ d @ +shuffle d swap ! drop
            elif c 0.72 f< cells @ 0 != and if
                sb @ d @ nest @ cells @ ir-local d swap ! drop
            elif c 0.75 f< if
                sb @ d @ ir-mem d swap ! drop
            elif c 0.78 f< d @ 1 >= and if
                # (the two cells swapped through the return stack, at times)
                g-rnd
                let r in
                    d @ 2 >= r 0.3 f< and if
                        sb @ part ">r >r rswap r> r>" +s drop
                    elif r 0.45 f< if
                        # a word called that swaps the value with the one pushed here
                        sb @ part ">r " +s consts8 g-pick +s " " +s "pu pu2" g-pick +s " r> +" +s drop
                    else
                        sb @ part ">r r@ r> +" +s drop
                    end
                end
            elif c 0.82 f< d @ 2 >= and if
                sb @ d @ helpers @ ir-helper d swap ! drop
            elif c 0.83 f< d @ 1 >= and if
                # recursion (bounded), or an :asm word put in place: one value in and out
                sb @ part "rec trec clob clob cab labs" g-pick +s drop
            elif c 0.835 f< d @ 1 >= and if
                # :asm put in place that keeps to its cells: one value in, two out
                sb @ part "cdup2" +s drop d 1 +!
            elif c 0.85 f< nest @ 2 < and d @ 1 >= and if
                sb @ ir-div drop
            elif c 0.87 f< nest @ 2 < and d @ 1 >= and if
                d @ 1 - 1 6 g-int nest @ 1 + cells @ helpers @ ir-block
                let ia ian in
                    0.3 g-chance if
                        sb @ part "if " +s ia ian +t " end" +s drop
                    else
                        d @ 1 - 1 6 g-int nest @ 1 + cells @ helpers @ ir-block
                        let ob obn in
                            sb @ part "if " +s ia ian +t " else " +s ob obn +t " end" +s drop
                        end
                    end
                end
                d -1 +!
            elif c 0.91 f< nest @ 2 < and d @ 1 >= and if
                d @ 1 6 g-int nest @ 1 + cells @ helpers @ ir-block
                let b bn in
                    sb @ part 0 4 g-int +n " for " +s b bn +t " r@ + end" +s drop
                end
            elif c 0.95 f< nest @ 2 < and if
                sb @ d @ 1 5 g-int nest @ 1 + cells @ helpers @ ir-block ir-loop drop
            else
                d @ 1 >= nest @ 2 < and
                let ok in
                    ok if 0.12 g-chance else 0 end
                    if
                        sb @ d @ ir-closed drop
                    else
                        ok if 0.4 g-chance else 0 end
                        if
                            sb @ d @ nest @ cells @ helpers @ ir-nested drop
                        else
                            ok if 0.5 g-chance else 0 end
                            if
                                sb @ ir-flags drop
                            else
                                ok if
                                    sb @ d @ nest @ cells @ helpers @ ir-match drop
                                    d -1 +!
                                end
                            end
                        end
                    end
                end
            end
        end
        sb @ d @
    end
end

#ir-local [*, sb, d, nest | cells] -> [*, sb | d]
# A step on a local v0..: read, its address kept across a test or a loop,
# passed to a word or a byte of it stored, or written.
word ir-local
    with sb d nest cells in
        cells @ g-below g-rnd
        let cell r in
            r 0.4 f< if
                sb @ part "v" +s cell +n " @" +s drop d 1 +!
            elif r 0.6 f< d @ 1 >= and nest @ 2 < and if
                # a local's address kept on the stack across a test or a loop
                0.5 g-chance if
                    sb @ part "v" +s cell +n " over 0 " +s "< > <= >=" g-pick +s " if 7 else v" +s cell +n
                    " @ 1 + end !" +s drop
                else
                    sb @ part "v" +s cell +n " 0 " +s 0 3 g-int +n " for r@ + end !" +s drop
                end
            elif r 0.68 f< if
                # a local's address used as a value: passed to a word, a byte of it stored
                0.5 g-chance if
                    sb @ part "v" +s cell +n " bumpp v" +s cell +n " @" +s drop
                else
                    sb @ part "v" +s cell +n " " +s consts8 g-pick +s " u8! v" +s cell +n " @" +s drop
                end
                d 1 +!
            elif d @ 1 >= if
                sb @ part "v" +s cell +n " swap !" +s drop d -1 +!
            end
        end
        sb @ d @
    end
end

#pick3 [*, a, b, c | k] -> [* | x]
# a, b or c for k = 0, 1 or 2.
word pick3
    let a b c k in
        k 0 == if a elif k 1 == if b else c end
    end
end

#ir-mem [*, sb | d] -> [*, sb | d]
# A step on memory: buf's cell, mem's block at offsets known and not, a
# for loop walking the block.
word ir-mem
    with sb d in
        g-rnd
        let r in
            r 0.25 f< if
                # a cell of the buffer the caller passes on the return stack's side
                sb @ part "buf @ 1 + buf swap !" +s drop
            elif r 0.62 f< if
                # the block's address kept: a cell read, another cell or a byte written (the same
                # one at times), the first read again
                8 g-below 8 *
                let o1 in
                    o1 o1 8 g-below + 8 g-below 8 * 3 g-below pick3
                    let o2 in
                        o2 8 % 0 == if "! ! u8!" g-pick else "u8!" end
                        let st stn in
                            sb @ part "mem @ dup " +s o1 +n " + @ over " +s o2 +n " + " +s "300 -2 7" g-pick +s
                            " " +s st stn +s " swap " +s o1 +n " + @ +" +s drop
                        end
                    end
                end
                d 1 +!
            elif r 0.68 f< d @ 1 >= and if
                # a for loop walking the block's cells (or bytes) by its count: summed, or written
                0 8 g-int
                let n in
                    0.5 g-chance if
                        0.7 g-chance if
                            sb @ part n +n " for mem @ r@ 1 - 8 * + @ + end" +s drop
                        else
                            sb @ part n +n " for mem @ r@ 1 - + u8@ + end" +s drop
                        end
                    else
                        0.7 g-chance if
                            sb @ part n +n " for mem @ r@ 1 - 8 * + over ! end" +s drop
                        else
                            sb @ part n +n " for mem @ r@ 1 - + over u8! end" +s drop
                        end
                    end
                end
            elif r 0.75 f< if
                # a cell or a byte of the block main allocates: at a fixed offset or one from the stack
                0.7 g-chance d @ 1 < or if
                    0.75 g-chance if
                        sb @ part "mem @ " +s 8 g-below 8 * +n " + @" +s drop
                    else
                        sb @ part "mem @ " +s 64 g-below +n " + u8@" +s drop
                    end
                    d 1 +!
                else
                    sb @ part "7 band 8 * mem @ + @" +s drop
                end
            elif d @ 1 >= if
                0.7 g-chance if
                    0.75 g-chance if
                        sb @ part "mem @ " +s 8 g-below 8 * +n " + swap !" +s drop
                    else
                        sb @ part "mem @ " +s 64 g-below +n " + swap u8!" +s drop
                    end
                    d -1 +!
                else
                    d @ 2 >= if
                        sb @ part "7 band 8 * mem @ + swap !" +s drop
                        d -2 +!
                    end
                end
            end
        end
        sb @ d @
    end
end

#ir-helper [*, sb, d | helpers] -> [*, sb | d]
# A helper, the :asm words (on the stack, or put in place), or pr (two
# values in and out).
word ir-helper
    with sb d helpers in
        helpers @ in-pr @ if 1 else 2 end + g-below
        let pk in
            pk helpers @ 1 + == if
                sb @ part "pr" +s drop
            elif 0.2 g-chance if
                # calls of pure words with the same arguments, in a line and
                # in loops (made each round, in some rounds, after a store)
                sb @ part "2dup pl >r pl r> bxor 5 +,2dup pl >r pl r> 3 * +,2dup pm - >r pm + r> -,0 4 for 2 pick 2 pick pl + end + bxor,0 5 for r@ 2 == if 2 pick 2 pick pl + end end + bxor,0 3 for 2 pick 2 pick pm - + r@ buf swap ! end + bxor,0 zero @ 2 + for 1 pick 7 pl r@ + + end + bxor,0 3 for 2 pick 2 pick pl 2 for 3 pick 3 pick pl + end + end + bxor"
                44 g-pick-by +s drop d -1 +!
            elif 0.3 g-chance if
                # :asm put in place that keeps to its cells: two values in, one out
                sb @ part "csub" +s drop d -1 +!
            elif 0.3 g-chance if
                # :asm put in place on registers: its arguments loaded first, its results written last
                g-rnd
                let r in
                    r 0.4 f< d @ 3 >= and if
                        sb @ part "rmix" +s drop d -1 +!
                    elif r 0.8 f< if
                        sb @ part "rret" +s drop
                    else
                        sb @ part "rnone" +s drop d -2 +!
                    end
                end
            else
                pk helpers @ == if
                    sb @ part "stk" +s drop
                else
                    sb @ part "h" +s pk +n drop
                end
                d -1 +!
            end
        end
        sb @ d @
    end
end

#ir-div [* | sb] -> [* | sb]
# Divisions by constants where branches tell the dividend's sign, or where
# they tell that of the value passed round a loop (the next one, not this).
word ir-div
    let sb in
        16 strbuf_new "2 4 8 3 10 -4 7" g-pick +s " " +s "/ %" g-pick +s strbuf_detach
        16 strbuf_new "-3 -1 0 1 4 10" g-pick +s " " +s compares g-pick +s strbuf_detach
        g-rnd
        let dv dvn t tn r in
            r 0.15 f< if
                # the same division on two ways of three (by -1 too: the least
                # number taking the third, where none is made)
                16 strbuf_new "-1 -1 3 10 -4" g-pick +s " " +s "/ %" g-pick +s strbuf_detach
                # (a value the passes do not know: labs of the least number is itself)
                "-9223372036854775807 1 - labs,-9223372036854775807 1 - labs,5 labs,-3" 44 g-pick-by
                let v vn x xn in
                    sb part x xn +s " dup 0 > if dup " +s v vn +s " + else dup -5 > if dup " +s
                    v vn +s " - end end +" +s drop
                    v vn str_free
                end
            elif r 0.3 f< if
                # a remainder, then the quotient of the same operands (here, on
                # a way below, or in a loop)
                "3 7 10 1000000007 -7 6" g-pick g-rnd
                let k kn r2 in
                    r2 0.4 f< if
                        sb part "dup " +s k kn +s " % swap " +s k kn +s " / +" +s drop
                    elif r2 0.7 f< if
                        sb part "dup " +s k kn +s " % over " +s t tn +s " if swap " +s k kn +s
                        " / bxor else nip end" +s drop
                    else
                        sb part "0 swap " +s 0 4 g-int +n " for dup " +s k kn +s " % rot + swap " +s
                        k kn +s " / end +" +s drop
                    end
                end
            elif r 0.55 f< if
                sb part "dup " +s t tn +s " if dup " +s dv dvn +s " + else dup " +s dv dvn +s
                " - end" +s drop
            else
                "neg,3 -,1 +,-3 *,2 /,5 swap -" 44 g-pick-by
                let st stn in
                    sb part "-9 -1 0 1 7 22" g-pick +s " " +s 0 5 g-int +n " for dup " +s st stn +s
                    " dup " +s t tn +s " if over " +s dv dvn +s " >r rot r> + rot rot end nip end drop" +s
                    drop
                end
            end
            dv dvn str_free t tn str_free
        end
        sb
    end
end

#ir-loop [*, sb, body | body_len] -> [* | sb]
# A loop around the body: while, begin with a break, with a continue at
# the head again, one that runs while a flag is set, or a for loop whose
# index is read (by name or by number), with a break or a continue.
word ir-loop
    let sb b bn in
        6 g-below
        let shape in
            shape 0 == if
                sb part "0 while dup " +s 0 3 g-int +n " < do >r " +s b bn +s " r> 1 + end drop" +s drop
            elif shape 1 == if
                sb part "0 begin 1 + dup " +s 1 3 g-int +n " > if break end >r " +s b bn +s
                " r> again drop" +s drop
            elif shape 2 == if
                # continue: the test at the head again, on a value made there
                sb part "0 begin 1 + dup " +s 1 4 g-int +n " > if break end dup " +s "2 %,3 band,1 shr" 44 g-pick-by +s
                " if continue end >r " +s b bn +s " r> again drop" +s drop
            elif shape 4 >= if
                # a for loop's index, read around the body
                sb part "0 " +s shape 4 == if 0 5 g-int +n else "buf @ 7 band" +s end " for i in i + " +s
                ",i 2 == if break end ,i 1 band if i - continue end ,i 3 for j in i j * + 1 loop-index - end + " 44 g-pick-by +s
                ">r " +s b bn +s " r> " +s "i,0 loop-index,r@ i +" 44 g-pick-by +s " 3 * bxor end buf @ + buf swap !" +s drop
            else
                # a loop that runs while a flag is set (some ways clear it)
                sb part "1 0 begin over 0 == if break end 1 + dup " +s 1 3 g-int +n " > if nip 0 swap end >r >r " +s
                b bn +s " r> r> again 2drop" +s drop
            end
        end
        b bn str_free
        sb
    end
end

#ir-closed [*, sb | d] -> [* | sb]
# For loops whose last values have a closed form (sums of the count, of
# invariants, of steps), the count from the stack (0 or more, 1 or more,
# at least 3) or a constant; or a fill of the block's cells or bytes, or a
# copy within it.
word ir-closed
    let sb d in
        "1 2 5 1000 100003" g-pick 5 g-below
        let k5 k5n ck in
            ck 4 < if "dup 7 band,dup 7 band 1 +,dup 3 max 9 min,dup 15 band 1 +" 44 ck item-at else k5 k5n end
        end
        let cnt cntn in
            0.25 g-chance if
                # (the block is 8 cells)
                1 8 g-int int>s 4 g-below
                let ni nin nk in
                    nk 3 < if "dup 7 band,dup 7 band 1 +,dup 3 max 8 min" 44 nk item-at else ni nin end
                end
                g-rnd
                let n nn r in
                    r 0.2 f< if
                        0.7 g-chance if
                            sb part n nn +s " for mem @ r@ 1 - 8 * + over ! end" +s drop
                        else
                            sb part n nn +s " for mem @ r@ 1 - + over u8! end" +s drop
                        end
                    elif r 0.35 f< if
                        # (the block's address read once, not again after each store)
                        0.7 g-chance if
                            sb part "mem @ " +s n nn +s " for dup r@ 1 - 8 * + 2 pick ! end drop" +s drop
                        else
                            sb part "mem @ " +s n nn +s " for dup r@ 1 - + 2 pick u8! end drop" +s drop
                        end
                    elif r 0.6 f< if
                        # a copy within the block going up (the ways overlapping too)
                        0.6 g-chance if
                            0 4 g-int 8 * 0 4 g-int 8 *
                            let src dst in
                                sb part "dup 3 band mem @ swap dup for over " +s dst +n " + over r@ - 8 * + 2 pick " +s
                                src +n " + 2 pick r@ - 8 * + @ ! end 2drop" +s drop
                            end
                        else
                            0 48 g-int 0 48 g-int
                            let src dst in
                                sb part "dup 15 band mem @ swap dup for over " +s dst +n " + over r@ - + 2 pick " +s
                                src +n " + 2 pick r@ - + u8@ u8! end 2drop" +s drop
                            end
                        end
                    else
                        0.7 g-chance if
                            sb part n nn +s " for mem @ 64 + r@ 8 * - over ! end" +s drop
                        else
                            sb part n nn +s " for mem @ r@ + 7 + over u8! end" +s drop
                        end
                    end
                end
            else
                "r@ +,r@ 3 * +,r@ -,7 +,r@ 2 shl -,r@ 1 - +,r@ -5 * + 3 -,r@ r@ + -"
                with steps stepsn in
                    0.4 g-chance if
                        # two values carried round: the second a running sum of the count
                        sb part cnt cntn +s " 0 swap for " +s steps @ stepsn @ 44 g-pick-by +s
                        " swap r@ + swap end +" +s drop
                    else
                        d 2 >= if
                            "r@ +,r@ 3 * +,r@ -,7 +,r@ 2 shl -,r@ 1 - +,r@ -5 * + 3 -,r@ r@ + -,over +,over r@ * +,over -"
                            stepsn swap ! steps swap !
                        end
                        sb part cnt cntn +s " for " +s steps @ stepsn @ 44 g-pick-by +s " end" +s drop
                    end
                end
            end
        end
        sb
    end
end

#ir-nested [*, sb, d, nest, cells | helpers] -> [* | sb]
# Tests of the top cell inside tests of it (some settled by the outer
# ones).
word ir-nested
    let sb d nest cells helpers in
        { -1 0 1 5 9 10 24 -9223372036854775808 } g-pick-cell
        let outer in
            # near: one of [outer, outer, max(outer - 1, the least), outer + 1, one of -1 0 7 24]
            outer outer
            outer -9223372036854775808 == if outer else outer 1 - end
            outer 1 +
            { -1 0 7 24 } g-pick-cell
            5 g-below
            let n0 n1 n2 n3 n4 k in
                k 3 < if n0 n1 n2 k pick3 elif k 3 == if n3 else n4 end
            end
            let near in
                64 strbuf_new "dup " +s near +n " " +s compares g-pick +s " if " +s
                d 1 3 g-int nest 1 + cells helpers ir-block +t " end" +s strbuf_detach
            end
            d 1 3 g-int nest 1 + cells helpers ir-block
            let ia ian ob obn in
                sb part "dup " +s outer +n " " +s
                0.5 g-chance
                # (the comparison drawn after that choice, as Python's f-string after the line before)
                swap compares g-pick +s " if " +s ia ian +s
                swap if " " +s ob obn +s end
                " else " +s ob obn +s " end" +s drop
                ia ian str_free ob obn str_free
            end
        end
        sb
    end
end

#ir-flags [* | sb] -> [* | sb]
# A flag of `c1 if c2 else 0 end`, or of tests and-ed and or-ed, branched
# on at once.
word ir-flags
    let sb in
        g-rnd
        let r in
            r 0.25 f< if
                sb part "dup 0 > if dup 50 < else 0 end if 1 + else 2 - end" +s drop
            elif r 0.5 f< if
                sb part "dup " +s cmp-text " over " +s cmp-text " " +s "and or" g-pick +s " if 1 + else 2 - end" +s drop
            elif r 0.75 f< if
                sb part "dup " +s cmp-text " over " +s cmp-text " " +s "and or" g-pick +s " over " +s cmp-text
                " " +s "and or" g-pick +s " " +s "not ,0 == ," 44 g-pick-by +s "if 3 * else 5 - end" +s drop
            else
                # (a bound on the count either way: at most 100 rounds)
                sb part "0 while dup 4 < over " +s "0 1 2 3 7 13 100" g-pick +s " " +s "< <=" g-pick +s " " +s
                "and or" g-pick +s " do 1 + end +" +s drop
            end
        end
        sb
    end
end

#ir-match [*, sb, d, nest, cells | helpers] -> [* | sb]
# A runtime match on the top cell: values, a range, a guard, a default.
word ir-match
    let sb d nest cells helpers in
        _py_rng @ 8 3 py-sample
        let smp in
            sb part "match" +s drop
            3 for
                smp 3 r@ - 8 * + @
                sb " " +s swap guard +s " => " +s
                d 1 - 1 4 g-int nest 1 + cells helpers ir-block +t drop
            end
            smp 24 free
        end
        sb " [_] => " +s drop
        0.7 g-chance if 1 4 g-int else 1 end
        let size in
            sb d 1 - size nest 1 + cells helpers ir-block +t " end" +s drop
        end
        sb
    end
end

#fixed [*] -> [*, addr | len]
# The words every program has: an :asm word that is a call (it returns in
# the middle) and changes rbx and r14, one put in place that changes
# registers it names and some it does not (syscall: rcx; a one-operand
# imul, cqo: rdx), a C function and a word that calls it, words that
# recurse (one through a tail call), and a word of two values in and two
# out.
word fixed
    "#pl [*, a | b] -> [* | c]
word pl 7 band 3 + for dup 1 shr bxor r@ + end end pure

#pm [*, a | b] -> [*, c | d]
word pm 2dup bxor 3 band for swap r@ + end end pure noinline

#stk [*, a | b] -> [* | c]
:asm stk {
    mov rax, [r12]
    add r12, 8
    sub [r12], rax
    mov rbx, 7
    mov r14, 9
    ret
    mov qword [r12], 0
} ;

#clob [* | a] -> [* | b]
:asm clob {
    mov rax, 39
    syscall
    mov rax, [r12]
    mov rsi, rax
    xor rsi, 85
    imul rsi
    cqo
    mov [r12], rax
} ;

#csub [*, a | b] -> [* | c]
:asm csub {
    mov rax, [r12]
    add r12, 8
    sub [r12], rax
} ;

#cdup2 [* | a] -> [*, b | c]
:asm cdup2 {
    mov rax, [r12]
    lea rcx, [rax + 3]
    sub r12, 8
    mov [r12], rcx
} ;

#rmix [*, a, b | c] -> [*, x | y]
:asm rmix {
    mov rcx, [r12]
    mov rdx, [r12 + 8]
    mov rsi, [r12 + 16]
    mov [r12 + 16], rdx
    add r12, 8
    imul rcx, rdx
    sub rcx, rsi
    mov [r12], rcx
} ;

#rret [*, a | b] -> [*, c | d]
:asm rret {
    mov rax, [r12]
    mov rdx, [r12 + 8]
    cmp rax, rdx
    setl al
    movzx eax, al
    mov [r12], rax
} ;

#rnone [*, a | b] -> [*]
:asm rnone {
    mov rax, [r12]
    mov rcx, [r12 + 8]
    add r12, 16
    xor rax, rcx
} ;

extern long labs(long x)
extern int snprintf(char* buf, long size, const char* fmt, ...)

#dsub [*, a | b] -> [* | c]
word dsub - 3 + end noinline

#bumpp [* | p] -> [*]
word bumpp dup @ 5 + ! end noinline

#tj [*, a | b] -> [* | c]
word tj &dsub jmp end noinline

# a cell left on the return stack, and taken back
#rl [* | x] -> [*]
word rl >r end noinline

#rt [*] -> [* | x]
word rt r> end noinline

#cab [* | a] -> [* | b]
word cab labs 3 + end noinline

#rec [* | n] -> [* | m]
word rec 255 band dup 0 > if 1 - rec 3 + else drop 7 end end

#trec [* | n] -> [* | m]
word trec 255 band dup 0 > if 1 - trec else drop 5 end end

# the caller's top return stack cell taken, the value left there in its
# place (not one the SSA form builds: called on the stack), and a word
# calling it
#pu [* | x] -> [* | y]
word pu r> swap >r end noinline

#pu2 [* | x] -> [* | y]
word pu2 pu 1 + end noinline
" end

#ir-program [*] -> [*, addr | len]
# gen_program: pr (two values in and out), 0 to 2 helpers h0.. (two in,
# one out; inlined, or noinline), body (in a `with` of 0 to 3 locals) and
# main, which gives body a block of 8 cells at mem and prints what it
# leaves (a new string).
word ir-program
    0 3 g-int 0 2 g-int
    let cells helpers in
        1024 strbuf_new
        "import stdlib.sl\nimport gvars.sl\n\nglobal buf\nglobal mem\nglobal zero\n\n" +s fixed +s "\n" +s
        1 in-pr!
        "#pr [*, a | b] -> [*, c | d]\nword pr " +s 2 2 8 g-int 1 0 0 ir-block +t " end noinline\n\n" +s
        0 in-pr!
        helpers for
            # two values in, one out: a small word the SSA form inlines, or
            # (noinline, its effect in a comment) calls; it may call the
            # helpers before it
            helpers r@ -
            let h in
                0.5 g-chance
                swap "#h" +s h +n " [*, a | b] -> [* | c]\nword h" +s h +n " " +s
                2 2 8 g-int 1 0 h ir-block +t " " +s "+ - bxor *" g-pick +s " end" +s
                swap if " noinline" +s end "\n\n" +s
            end
        end
        # body takes three values from main's stack, and `cells` more for its locals
        3 10 40 g-int 0 cells helpers ir-block
        let b bn in
            cells if
                "word body with" +s cells for " v" +s cells r@ - +n end " in " +s b bn +t " end end\n\n" +s
            else
                "word body " +s b bn +t " end\n\n" +s
            end
        end
        64 strbuf_new cells for part -9 9 g-int +n end strbuf_detach
        let is isn in
            "word main\n    mem 64 alloc !\n    0 8 for mem @ over 8 * + over 3 * 1 - ! 1 + end drop\n    11 22 33 " +s
            is isn +t " body\n    puti cr puti cr puti cr buf @ puti cr\n" +s
            "    0 8 for mem @ over 8 * + @ puti 32 putc 1 + end drop cr\n    0\nend\n" +s
        end
        strbuf_detach
    end
end

# ---------------------------------------------------------------------------
#  The test
# ---------------------------------------------------------------------------

#ir-build [*, name, name_len, exe, exe_len, flags | flags_len] -> [*, addr, len | report]
# Builds NAME of the scratch directory into EXE (-l libc.so.6, the flags,
# L2_IR_VERIFY=1: the SSA form checked as built and after each pass) and
# runs it: Python's repr of ("build failed", the last 2000 characters of
# stderr) or of what it did (repr-run), and whether the build's report says
# body went through the SSA form.
word ir-build
    with nm nmn e en f fn in
        l2s nm @ nmn @ scratch-path cmd_arg "-o" cmd_arg e @ en @ scratch-path cmd_arg "--no-cache" cmd_arg
        "-l" cmd_arg "libc.so.6" cmd_arg f @ fn @ args "L2_IR_VERIFY" "1" cmd_env run
        err "[ir] body: compiled" contains?
        code if 2000 build-failed rot ret end
        e @ en @ scratch-path run-exe rot
    end
end

#bad-run? [*, addr | len] -> [* | flag]
# Whether the repr is of a build that failed, a run past its time, or a
# program ended by a signal (a negative status): the generator writes
# valid programs.
word bad-run?
    2dup "('build failed'" starts_with? >r 2dup "('timeout'" starts_with? >r "(-" starts_with? r> or r> or
end

@timeout 300000
test-each "random words print the same at -O3 as unoptimized" ( 0 ) ( 1 ) ( 2 ) ( 3 ) ( 4 ) ( 5 ) ( 6 ) ( 7 ) ( 8 ) ( 9 )
    "L2_IR_N" 150 env-int "L2_IR_SEED" 1 env-int 0 0
    with shard count seed taken compiled in
        count @ for
            count @ r@ -
            dup 10 % shard @ == if
                let i in
                    seed @ 100003 * i + mt_new dup py-use
                    ir-program
                    let t tn in
                        "p" i int>s str_cat
                        let nm nmn in
                            nm nmn ".sl" str_cat t tn write-scratch 2drop
                            nm nmn ".sl" str_cat nm nmn "_plain" str_cat "--no-peephole" ir-build drop
                            nm nmn ".sl" str_cat nm nmn "_o3" str_cat "-O3 --ir-report" ir-build
                            compiled swap +! taken 1 +!
                            let pl pln fa fan in
                                pl pln fa fan streq not pl pln bad-run? or if
                                    fa fan pl pln
                                    "program " i int>s str_cat " (built with -O3 --ir-report, then with --no-peephole)" str_cat
                                    t tn _l2t_streq
                                    pl pln bad-run? if
                                        pl pln "" "program " i int>s str_cat ": the unoptimized build" str_cat
                                        "builds, runs in time and is not ended by a signal" _l2t_streq
                                    end
                                end
                            end
                        end
                        t tn str_free
                    end
                    mt_free
                end
            else drop end
        end
        # most bodies go through the SSA form (of this test's programs)
        compiled @ taken @ 3 * 4 / assert>
    end
end
