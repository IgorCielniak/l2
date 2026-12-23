# fuzz_support - what the random program suites share (test_stack_cache,
# test_diff_fuzz, test_ir, test_fold_property): the stack cache's program
# generator (tools/test_stack_cache.py's, which test_diff_fuzz.py used
# too), text building, runs kept as Python's repr of their result, and
# the suites' options from the environment.
#
# The generators draw from pyrandom.sl's generator in use (an mt.sl
# generator, Python's random.Random for the seed), in the order
# the Python generators drew (an f-string's fields left to right, a
# call's arguments before its body), so a seed gives the programs Python
# gave.

import ./support.sl
import ./pyrandom.sl
import float.sl

# ---------------------------------------------------------------------------
#  Text
# ---------------------------------------------------------------------------

#part [* | sb] -> [* | sb]
# Starts the next of the words joined by spaces: a space unless the buffer
# is empty (Python's " ".join of parts that are never empty).
word part
    dup strbuf_len if 32 strbuf_append_char end
end

#+s [*, sb, addr | len] -> [* | sb]
# Appends the text.
word +s strbuf_append end

#+n [*, sb | n] -> [* | sb]
# Appends the number in decimal (Python's str of an int).
word +n strbuf_append_int end

#+t [*, sb, addr | len] -> [* | sb]
# Appends the text and frees it (a string a generator made).
word +t
    with a n in a @ n @ strbuf_append a @ n @ str_free end
end

#env-int [*, name, name_len | default] -> [* | n]
# The environment variable as a number, or the default when it is not set
# or not a number.
word env-int
    with n nn dflt in
        n @ nn @ getenv if
            parse_int not if drop dflt @ end
        else 2drop dflt @ end
    end
end

#env-str [*, name, name_len, default | default_len] -> [*, addr | len]
# The environment variable's value, or the default when it is not set.
word env-str
    2swap getenv if 2swap 2drop else 2drop end
end

#char-tail [*, addr, len | n] -> [*, addr | len]
# The last n characters (UTF-8 code points) of the text, as Python's
# s[-n:] of the decoded text: a part of it.
word char-tail
    with a an k in
        # back from the end over k starts of characters (bytes that are
        # not 10xxxxxx)
        an @
        while dup 0 > k @ 0 > and do
            1 -
            a @ over + c@ 192 band 128 != if k @ 1 - k swap ! end
        end
        a @ over + an @ rot -
    end
end

#__hex2 [*, sb | byte] -> [* | sb]
# Appends the byte as two lowercase hex digits.
word __hex2
    with sb b in
        sb @ b @ 4 shr 15 band hex_char strbuf_append_char
        b @ 15 band hex_char strbuf_append_char
    end
end

#repr-str [*, sb, addr | len] -> [* | sb]
# Appends Python's repr() of the text (decoded as UTF-8, a bad byte as
# U+FFFD): quoted with ' (or " when it holds ' and no "), with \\, \', \t,
# \n, \r and \xNN for the other control characters; characters past ASCII
# as they are (\xa0 and \xad, which Python does not print, escaped).
word repr-str
    with sb a n in
        39
        a @ n @ "'" contains? a @ n @ "\"" contains? not and if drop 34 end
        with q in
            sb @ q @ strbuf_append_char drop
            while n @ 0 > do
                a @ n @ utf8_decode
                with cp size in
                    cp @ q @ == cp @ 92 == or if
                        sb @ 92 strbuf_append_char cp @ strbuf_append_char drop
                    elif cp @ 9 == if
                        sb @ "\\t" strbuf_append drop
                    elif cp @ 10 == if
                        sb @ "\\n" strbuf_append drop
                    elif cp @ 13 == if
                        sb @ "\\r" strbuf_append drop
                    elif cp @ 32 < cp @ 127 >= cp @ 161 < and or cp @ 173 == or if
                        sb @ "\\x" strbuf_append cp @ __hex2 drop
                    else
                        sb @ cp @ strbuf_append_utf8 drop
                    end
                    a a @ size @ + ! n n @ size @ - !
                end
            end
            sb @ q @ strbuf_append_char
        end
    end
end

#repr-run [*] -> [*, addr | len]
# The last run as Python's repr of (returncode, stdout), or of
# ('timeout', '') when it ran past its time limit (a new string).
word repr-run
    code -110 == if "('timeout', '')" str_copy ret end
    64 strbuf_new "(" +s rc +n ", " +s out repr-str ")" +s strbuf_detach
end

#run-exe [*, exe | exe_len] -> [*, addr | len]
# Runs the program (20 seconds at most): repr-run of what it did.
word run-exe
    cmd_new 20000 cmd_timeout run repr-run
end

#build-failed [* | n] -> [*, addr | len]
# Python's repr of ("build failed", the last run's stderr[-n:]) (a new
# string).
word build-failed
    64 strbuf_new "('build failed', " +s swap err rot char-tail repr-str ")" +s strbuf_detach
end

# ---------------------------------------------------------------------------
#  The stack cache's generator (tools/test_stack_cache.py)
# ---------------------------------------------------------------------------

#+shuffle [*, sb | d] -> [*, sb | d]
# A shuffle chosen (Python's choice of SHUFFLE: its name, the cells it
# needs, the change of depth), appended when the stack (D deep) is deep
# enough and keeps a cell: the new depth.
word +shuffle
    with sb d in
        12 g-below
        with k in
            { 1 1 2 2 3 3 2 2 2 2 4 4 } k @ 1 + 8 * + @
            { 1 -1 0 1 0 0 -1 1 2 -2 0 2 } k @ 1 + 8 * + @
            with need delta in
                d @ need @ >= d @ delta @ + 1 >= and if
                    sb @ part "dup drop swap over rot -rot nip tuck 2dup 2drop 2swap 2over" 32 k @ item-at +s drop
                    d @ delta @ + d swap !
                end
            end
        end
        sb @ d @
    end
end

#sc-block [*, depth, size, nest | cells] -> [*, addr | len]
# gen_block: SIZE random steps of words that leave the stack DEPTH deep, as
# they find it (stack shuffles, arithmetic, comparisons, the cells v0..,
# the return stack, if/else, for, while and begin loops, an :asm word that
# pops into a register); a new string.
word sc-block
    with depth size nest cells in
        64 strbuf_new depth @ 0
        with sb d c in
            size @ for
                g-rnd c swap !
                c @ 0.18 f< d @ 1 < or if
                    sb @ part "0 1 2 3 7 -1 -5 13 100 2147483648 -8589934592 255" g-pick +s drop
                    d @ 1 + d swap !
                elif c @ 0.38 f< d @ 2 >= and if
                    sb @ part "+ - * band bor bxor == != < > <= >= min max" g-pick +s drop
                    d @ 1 - d swap !
                elif c @ 0.46 f< if
                    sb @ part "neg bnot inc dec not abs" g-pick +s drop
                elif c @ 0.50 f< d @ 2 >= and if
                    # shifts by a constant, division by a nonzero constant
                    sb @ part 0 70 g-int +n " " +s "shl shr sar" g-pick +s drop
                elif c @ 0.54 f< if
                    sb @ part "3 -7 1 10 8 -16 1000000007 -1" g-pick +s " " +s "/ %" g-pick +s drop
                elif c @ 0.70 f< if
                    sb @ d @ +shuffle d swap ! drop
                elif c @ 0.76 f< cells @ 0 != and if
                    cells @ g-below
                    with cell in
                        0.5 g-chance if
                            sb @ part "v" +s cell @ +n " @" +s drop
                            d @ 1 + d swap !
                        else
                            d @ 1 >= if
                                sb @ part "v" +s cell @ +n " swap !" +s drop
                                d @ 1 - d swap !
                            end
                        end
                    end
                elif c @ 0.80 f< if
                    sb @ part ">r r@ r> +" +s drop
                elif c @ 0.86 f< nest @ 2 < and d @ 1 >= and if
                    d @ 1 - 1 6 g-int nest @ 1 + cells @ sc-block
                    d @ 1 - 1 6 g-int nest @ 1 + cells @ sc-block
                    with ia ian ob obn in
                        sb @ part "if " +s ia @ ian @ +t " else " +s ob @ obn @ +t " end" +s drop
                    end
                    d @ 1 - d swap !
                elif c @ 0.90 f< nest @ 2 < and if
                    d @ 1 6 g-int nest @ 1 + cells @ sc-block
                    with b bn in
                        sb @ part 0 4 g-int +n " for " +s b @ bn @ +t " r@ drop end" +s drop
                    end
                elif c @ 0.92 f< nest @ 2 < and if
                    # loops that jump back: while ... do ... end and begin ... again
                    # (the counter waits on the return stack while the body runs)
                    d @ 1 5 g-int nest @ 1 + cells @ sc-block
                    with b bn in
                        0.5 g-chance if
                            sb @ part "0 while dup " +s 0 3 g-int +n " < do >r " +s b @ bn @ +t " r> 1 + end drop" +s drop
                        else
                            sb @ part "0 begin 1 + dup " +s 1 3 g-int +n " > if break end >r " +s
                            b @ bn @ +t " r> again drop" +s drop
                        end
                    end
                else
                    # (the draw only when d >= 1, as Python's `and` makes it)
                    d @ 1 >= if 0.5 g-chance else 0 end
                    if
                        sb @ part "dup puti cr" +s drop
                    else
                        d @ 2 >= if
                            # an :asm word that pops into a register, after a shuffle
                            sb @ part
                            "swap dup 10 % 48 + putc 10 putc swap,over 7 band 65 + putc 10 putc,dup 9 % 49 + putc 10 putc"
                            44 g-pick-by +s drop
                        end
                    end
                end
            end
            # back to the starting depth
            while d @ depth @ > do
                sb @ part "+ bxor drop nip -" g-pick +s drop
                d @ 1 - d swap !
            end
            while d @ depth @ < do
                sb @ part "42" +s drop
                d @ 1 + d swap !
            end
            sb @ strbuf_detach
        end
    end
end

#sc-program [*] -> [*, addr | len]
# gen_program: a program whose body (in main, inside a `with` of 0 to 3
# cells v0.., or a word of its own when there are none) is an sc-block
# from 3 cells deep, printing them after (a new string).
word sc-program
    0 3 g-int
    with cells in
        3 10 40 g-int 0 cells @ sc-block
        # the cells' first values (drawn after the body), and their names
        64 strbuf_new cells @ for part -9 9 g-int +n end strbuf_detach
        64 strbuf_new cells @ for part "v" +s cells @ r@ - +n end strbuf_detach
        with b bn is isn nm nmn in
            256 strbuf_new
            cells @ if
                "import stdlib.sl\n\nword main\n    11 22 33\n    " +s is @ isn @ +s
                "\n    with " +s nm @ nmn @ +s " in\n        " +s b @ bn @ +s
                "\n    end\n    puti cr puti cr puti cr\n    0\nend\n" +s
            else
                "import stdlib.sl\n\nword body\n    " +s b @ bn @ +s
                "\nend\n\nword main\n    11 22 33\n    body\n    puti cr puti cr puti cr\n    0\nend\n" +s
            end
            b @ bn @ str_free is @ isn @ str_free nm @ nmn @ str_free
            strbuf_detach
        end
    end
end
