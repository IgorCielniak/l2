# A property test of constant folding: random arithmetic expressions over
# the stdlib's foldable words give the same results folded (the default
# build computes them while compiling), unfolded (--no-folding: at run
# time), unoptimized (-O0) and at compile time (main run by a
# `compile-time main` directive: l2c's VM, l2s's own code), and those results are what x86-64 gives (each word is
# modelled here); the folded build leaves no arithmetic instruction in the
# expressions' words.  The compiler is the one under test (support.sl's
# l2c-path: L2C, L2_TARGET).  Divisors are never 0 or -1 (those trap, as
# in C).
#
# The expressions are tools/test_fold_property.py's: made from Python's
# random.Random(seed) (mt.sl, pyrandom.sl).  The default seed is fixed, so
# a run is repeatable; another explores other expressions:
#
#   tools/l2tests/run.sh tools/l2tests/test_fold_property.sl
#   L2_FOLD_SEED=7 L2_FOLD_COUNT=500 L2_FOLD_VERBOSE=1 tools/l2tests/run.sh tools/l2tests/test_fold_property.sl
#
# (test_fold_property.py's --seed, --count, --depth (L2_FOLD_DEPTH) and -v:
# every wrong expression shown, not the first 10.)  Each build is a test of
# its own; they run at once.

import ./fuzz_support.sl

# ---------------------------------------------------------------------------
#  The model of x86-64's words
# ---------------------------------------------------------------------------

const INT64_MIN -9223372036854775808

#ult [*, a | b] -> [* | flag]
# a < b as unsigned (both moved by 2^63 and compared signed).
word ult INT64_MIN bxor swap INT64_MIN bxor swap < end

#udivmod [*, n | d] -> [*, q | r]
# n / d and its remainder as unsigned (d not 0), by long division a bit at
# a time.
word udivmod
    0 0
    with n d q r in
        64 for
            r@ 1 -
            with i in
                # (a remainder of 2^63 or more doubled is past d)
                r @ 63 shr
                r @ 1 shl n @ i @ shr 1 band bor r swap !
                r @ d @ ult not or if
                    r @ d @ - r swap !
                    q @ 1 i @ shl bor q swap !
                end
            end
        end
        q @ r @
    end
end

#mabs [* | a] -> [* | b]
# |a|, wrapping (the least number stays itself).
word mabs dup 0 < if 0 swap - end end

#tdiv [*, a | b] -> [* | q]
# a / b rounded toward zero (trunc_div): the magnitudes' quotient, signed.
word tdiv
    2dup 0 < swap 0 < != >r
    mabs swap mabs swap udivmod drop
    r> if 0 swap - end
end

#rotl [*, a | c] -> [* | b]
# a rotated left by c (63 band).
word rotl
    63 band
    dup 0 == if drop ret end
    2dup shl -rot 64 swap - shr bor
end

#model-unary [*, a | k] -> [* | b]
# The k-th of the unary words (sorted: abs bitnot bnot dec inc neg not).
word model-unary
    with a k in
        k @ 0 == if a @ mabs
        else k @ 1 == if a @ 1 bxor
        else k @ 2 == if a @ -1 bxor
        else k @ 3 == if a @ 1 -
        else k @ 4 == if a @ 1 +
        else k @ 5 == if 0 a @ -
        else a @ 0 == end
    end
end

#model-division [*, a, b | k] -> [* | c]
# The k-th of the divisions (sorted: % / u% u/).
word model-division
    with a b k in
        k @ 0 == if a @ a @ b @ tdiv b @ * -
        else k @ 1 == if a @ b @ tdiv
        else k @ 2 == if a @ b @ udivmod nip
        else a @ b @ udivmod drop end
    end
end

#model-binary [*, a, b | k] -> [* | c]
# The k-th of the binary words, sorted: != * + - < <= == > >= and band bor
# bxor max min or rol ror sal sar shl shr u< u<= u> u>= umax umin.
word model-binary
    with a b k in
        k @ match
            [0] => a @ b @ == not
            [1] => a @ b @ *
            [2] => a @ b @ +
            [3] => a @ b @ -
            [4] => a @ b @ <
            [5] => a @ b @ > not
            [6] => a @ b @ ==
            [7] => a @ b @ >
            [8] => a @ b @ < not
            [9] => a @ 0 != b @ 0 != band
            [10] => a @ b @ band
            [11] => a @ b @ bor
            [12] => a @ b @ bxor
            [13] => a @ b @ < if b @ else a @ end
            [14] => a @ b @ < if a @ else b @ end
            [15] => a @ 0 != b @ 0 != bor
            [16] => a @ b @ rotl
            [17] => a @ 64 b @ 63 band - rotl
            [18] => a @ b @ 63 band shl
            [19] => a @ b @ 63 band sar
            [20] => a @ b @ 63 band shl
            [21] => a @ b @ 63 band shr
            [22] => a @ b @ ult
            [23] => b @ a @ ult not
            [24] => b @ a @ ult
            [25] => a @ b @ ult not
            [26] => a @ b @ ult if b @ else a @ end
            [_] => a @ b @ ult if a @ else b @ end
        end
    end
end

# ---------------------------------------------------------------------------
#  The generator (test_fold_property.py's Generator)
# ---------------------------------------------------------------------------

#unary-names [*] -> [*, addr | len]
# sorted(UNARY).
word unary-names "abs bitnot bnot dec inc neg not" end
#division-names [*] -> [*, addr | len]
# sorted(DIVISION).
word division-names "% / u% u/" end
#binary-names [*] -> [*, addr | len]
# sorted(BINARY).
word binary-names "!= * + - < <= == > >= and band bor bxor max min or rol ror sal sar shl shr u< u<= u> u>= umax umin" end

#fold-literal [*] -> [*, addr, len | value]
# literal(): one of the special values, -1000..1000, or 64 random bits.
word fold-literal
    g-rnd
    with r in
        r @ 0.5 f< if
            { 0 1 -1 2 3 7 -2 31 32 33 63 64 65 127 255 -64 4294967296 -4294967296
              9223372036854775807 -9223372036854775808 9223372036854775806 -9223372036854775807 }
            g-pick-cell
        else r @ 0.8 f< if
            -1000 1000 g-int
        else
            __py_rng @ 64 mt_getrandbits
        end
        dup int>s rot
    end
end

#fold-divisor [*, depth | unsigned] -> [*, addr, len | value]
# divisor(): never 0 (nor -1, signed): a literal, or an expression folded
# into 1..16 (2..17 signed).
word fold-divisor
    with depth uns in
        0.5 g-chance if
            uns @ if
                { 2 3 5 7 10 16 1000 -2 -3 -7 -1000 9223372036854775807 -9223372036854775808 1 -1 }
            else
                { 2 3 5 7 10 16 1000 -2 -3 -7 -1000 9223372036854775807 -9223372036854775808 }
            end
            g-pick-cell dup int>s rot
        else
            depth @ 1 - fold-expr
            uns @ if 1 else 2 end
            with t tn v low in
                64 strbuf_new t @ tn @ +t " 15 band " +s low @ +n " +" +s strbuf_detach
                v @ 15 band low @ +
            end
        end
    end
end

#fold-expr [* | depth] -> [*, addr, len | value]
# expr(): a random expression of the foldable words, DEPTH deep at most:
# its text (a new string) and its value as x86-64 computes it.
word fold-expr
    with depth in
        depth @ 0 <= if 1 else 0.2 g-chance end
        if fold-literal ret end
        g-rnd
        with kind in
            kind @ 0.2 f< if
                7 g-below depth @ 1 - fold-expr
                with k t tn v in
                    64 strbuf_new t @ tn @ +t " " +s unary-names 32 k @ item-at +s strbuf_detach
                    v @ k @ model-unary
                end
            else kind @ 0.3 f< if
                4 g-below
                with k in
                    depth @ 1 - fold-expr
                    depth @ k @ 2 >= fold-divisor
                    with at atn a bt btn b in
                        64 strbuf_new at @ atn @ +t " " +s bt @ btn @ +t " " +s division-names 32 k @ item-at +s
                        strbuf_detach
                        a @ b @ k @ model-division
                    end
                end
            else kind @ 0.35 f< if
                depth @ 1 - fold-expr depth @ 1 - fold-expr depth @ 1 - fold-expr
                with xt xtn x lt ltn lo ht htn hi in
                    64 strbuf_new xt @ xtn @ +t " " +s lt @ ltn @ +t " " +s ht @ htn @ +t " clamp" +s strbuf_detach
                    x @ lo @ < if lo @ else x @ end
                    dup hi @ > if drop hi @ end
                end
            else
                28 g-below
                with k in
                    depth @ 1 - fold-expr depth @ 1 - fold-expr
                    with at atn a bt btn b in
                        64 strbuf_new at @ atn @ +t " " +s bt @ btn @ +t " " +s binary-names 32 k @ item-at +s
                        strbuf_detach
                        a @ b @ k @ model-binary
                    end
                end
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  The builds
# ---------------------------------------------------------------------------

#fold-cases [*] -> [* | cases]
# The expressions of the seed (L2_FOLD_SEED, 20261201): L2_FOLD_COUNT (300)
# of depth L2_FOLD_DEPTH (4), as a dyn_arr of [text, text_len, value]
# blocks of 3 cells.
word fold-cases
    "L2_FOLD_SEED" 20261201 env-int mt_new dup py-use
    "L2_FOLD_COUNT" 300 env-int "L2_FOLD_DEPTH" 4 env-int
    with count depth in
        count @ da_new
        count @ for
            24 alloc depth @ fold-expr
            with c t tn v in
                c @ t @ ! c @ 8 + tn @ ! c @ 16 + v @ !
                c @ da_push
            end
        end
    end
    swap mt_free
end

#fold-source [* | cases] -> [*, addr | len]
# program(): a word e{i} per expression and a main printing each (a new
# string).
word fold-source
    with cs in
        4096 strbuf_new "import stdlib.sl\n\n" +s
        cs @ da_len upto
            with i in
                "word e" +s i @ +n " " +s cs @ i @ da_get dup @ swap 8 + @ +s " end\n" +s
            end
        end
        "\nword main\n" +s
        cs @ da_len upto
            with i in "    e" +s i @ +n " puti cr\n" +s end
        end
        "    0\nend\n" +s
        strbuf_detach
    end
end

#arith? [*, addr | len] -> [* | flag]
# Whether the line is an instruction of a folded operation (test_fold_
# property.py's _ARITHMETIC: indented, imul idiv div cmovCC setCC rol ror
# sar shr shl neg not, as a whole word).
word arith?
    with a n in
        n @ 0 == if 0 ret end
        a @ c@ is_space? not if 0 ret end
        a @ n @ ltrim
        # the mnemonic: letters, digits and _
        with b bn in
            0
            while dup bn @ < if b @ over + c@ dup is_alnum? swap 95 == or else 0 end do 1 + end
            b @ swap
            with m mn in
                m @ mn @ "imul idiv div rol ror sar shr shl neg not" 32 split_char
                with a2 n2 sl in
                    a2 @ n2 @ sl @ -rot strlist_has? sl @ strlist_free
                end
                m @ mn @ "cmov" starts_with? mn @ 4 > and or
                m @ mn @ "set" starts_with? mn @ 3 > and or
            end
        end
    end
end

#folded-left [*, asm, asm_len, src | src_len] -> [* | sl]
# The arithmetic instructions (arith?) left in the asm of the words the
# source defines (golden_asm.py's golden_word_asm: the blocks of their
# w_NAME labels, with the L_ and . labels inside them): their mnemonics.
word folded-left
    with a an s sn in
        # the words' labels: w_NAME of each `word NAME` (the names are e0.. and main)
        strlist_new
        s @ sn @ lines
        with sl in
            sl @ strlist_len upto
                sl @ swap strlist_get ltrim
                2dup "word " starts_with? if
                    5 - swap 5 + swap ltrim split_ws 0 strlist_get "w_" 2swap str_cat strlist_push
                else 2drop end
            end
        end
        strlist_new 0
        a @ an @ lines
        with wanted found keep al in
            al @ strlist_len upto
                al @ swap strlist_get
                with l ln in
                    ln @ 0 > if l @ c@ is_space? not else 0 end
                    if
                        l @ ln @ rtrim ":" ends_with? if
                            l @ ln @ 58 str_cut drop 2drop
                            2dup "w_" starts_with? if
                                wanted @ -rot strlist_has? keep swap !
                            else
                                2dup "L_" starts_with? -rot "." starts_with? or not if keep 0 ! end
                            end
                        else
                            keep 0 !
                        end
                    end
                    keep @ if
                        l @ ln @ rtrim arith? if
                            found @ l @ ln @ ltrim split_ws 0 strlist_get strlist_push found swap !
                        end
                    end
                end
            end
            found @
        end
    end
end

#uniq [* | sl] -> [* | sl]
# The list's strings sorted, each once (a new list).
word uniq
    strlist_sort
    with sl in
        strlist_new
        sl @ strlist_len upto
            with i in
                i @ 0 == if 1 else sl @ i @ strlist_get sl @ i @ 1 - strlist_get streq not end
                if sl @ i @ strlist_get strlist_push end
            end
        end
    end
end

#fold-build [*, src, src_len, flags | flags_len] -> [*, out, out_len | sl]
# The source built with the flags and run: its output and the arithmetic
# left in its words (folded-left); with --no-artifact the output of main
# run at compile time (a `compile-time main` directive) and no list.  A build or run that fails fails
# the test.
word fold-build
    with s sn f fn in
        "l2c" f @ fn @ "-" "_" replace 32 split_char "" join str_cat
        with tag tagn in
            f @ fn @ "--no-artifact" contains?
            with ct in
                "fold_property.sl" s @ sn @ ct @ if "compile-time main\n" str_cat end write-scratch
            end
            with p pn in
                f @ fn @ "--no-artifact" contains? if
                    l2c p @ pn @ cmd_arg "--no-cache" cmd_arg "--temp-dir" cmd_arg "t" tag @ tagn @ str_cat scratch-path cmd_arg
                    f @ fn @ args run
                    code if "exited " code int>s str_cat "\n" str_cat err 2000 char-tail str_cat fail-test end
                    out str_copy 0 ret
                end
                # the program, then its asm
                tag @ tagn @ scratch-path tag @ tagn @ ".asm" str_cat scratch-path
                with e en asm asmn in
                    l2c p @ pn @ cmd_arg "--no-cache" cmd_arg "--temp-dir" cmd_arg "t" tag @ tagn @ str_cat scratch-path cmd_arg
                    f @ fn @ args "-o" cmd_arg e @ en @ cmd_arg run
                    code if "compile failed\n" err 2000 char-tail str_cat fail-test end
                    l2c p @ pn @ cmd_arg "--no-cache" cmd_arg "--temp-dir" cmd_arg "t" tag @ tagn @ str_cat scratch-path cmd_arg
                    f @ fn @ args "--emit-asm" cmd_arg "-o" cmd_arg asm @ asmn @ cmd_arg run
                    code if "compile failed (--emit-asm)\n" err 2000 char-tail str_cat fail-test end
                    e @ en @ cmd_new 60000 cmd_timeout run
                    code if "the program exited " rc int>s str_cat fail-test end
                    out str_copy
                    asm @ asmn @ file_read not if 2drop "" end s @ sn @ folded-left
                end
            end
        end
    end
end

@timeout 900000
test-each "expressions give the model's values" ( "" ) ( "--no-folding" ) ( "-O0" ) ( "--no-folding --no-artifact" )
    with f fn in
        fold-cases
        with cs in
            cs @ fold-source f @ fn @ fold-build
            with o on left in
                # the folded build computes every expression while compiling
                fn @ 0 == if
                    left @ strlist_len if
                        "not folded: " left @ strlist_len int>s str_cat " arithmetic instructions left (" str_cat
                        left @ uniq ", " join str_cat ")" str_cat ""
                        target-name " default" str_cat "the default build folds every expression" __l2t_streq
                    end
                end
                o @ on @ split_ws 0
                with got wrong in
                    cs @ da_len upto
                        with i in
                            cs @ i @ da_get
                            with c in
                                i @ got @ strlist_len < if got @ i @ strlist_get else "(nothing)" end
                                c @ 16 + @ int>s
                                with h hn w wn in
                                    h @ hn @ w @ wn @ streq not if
                                        wrong @ 10 < "L2_FOLD_VERBOSE" env-set? or if
                                            h @ hn @ w @ wn @
                                            target-name " " str_cat f @ fn @ dup 0 == if 2drop "default" end str_cat
                                            ": e" str_cat i @ int>s str_cat
                                            c @ @ c @ 8 + @
                                            __l2t_streq
                                        end
                                        wrong 1 +!
                                    end
                                end
                            end
                        end
                    end
                    # (the count wrong, of all)
                    wrong @ 0 assert=
                end
            end
        end
    end
end
