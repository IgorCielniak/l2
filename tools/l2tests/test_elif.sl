# elif, l2s's: `c1 if A elif c2 if B else C end`, one end closing the
# chain (docs/reference.md, "if, elif and else"): chains, blocks in a
# condition, nested chains, compile-time code and macros, a chain in a
# block stdlib/arr.sl reads (upto) to its end, the code made
# (an else-chain's on one line, while that rule is there), and the errors
# of an elif before no if or outside an if's block.  Each test works in
# its scratch directory; without l2s each is skipped.
#
#   tools/l2tests/run.sh tools/l2tests/test_elif.sl     (L2_TARGET=l2s)

import ./tools_support.sl

#need-elif [*] -> [*]
# Skips the test unless the compiler under test is l2s (elif is l2s's).
word need-elif l2s? not if "elif is l2s's (l2c has none)" skip-test end end

#run-p [*, text | text_len] -> [*, addr | len]
# The text as p.sl, built and run: its stdout (the build must succeed).
word run-p
    "p.sl" 2swap write-scratch 2drop
    "p.sl --no-cache -o p" comp ok
    "p" exe-out
end

#script-p [*, text | text_len] -> [*, addr | len]
# The text as p.sl, its main run at compile time (--script): its stdout.
word script-p
    "p.sl" 2swap write-scratch 2drop
    "p.sl --no-cache --script" comp ok
    out
end

#err-p [*, text | text_len] -> [*, addr | len]
# The text as p.sl, checked (--check), which must fail: its stderr.
word err-p
    "p.sl" 2swap write-scratch 2drop
    "p.sl --no-cache --check" comp
    code 0 == if "the check succeeded:\n" report str_cat fail-test end
    err
end

#chains [*] -> [*, addr | len]
# A program of chains: one line per branch, a chain with no else, ret in a
# branch, a condition written over lines.
word chains
"import stdlib.sl
word classify
    dup 0 < if drop \"negative\"
    elif dup 0 == if drop \"zero\"
    elif dup 10 < if drop \"small\"
    else drop \"large\"
    end
end
word first2
    dup 1 == if drop \"one\" ret elif dup 2 == if drop \"two\" ret end
    drop \"other\"
end
word main
    -5 classify puts 0 classify puts 7 classify puts 70 classify puts
    1 first2 puts 2 first2 puts 3 first2 puts
    0
end
"
end

test "an elif chain runs the branch of the first condition that holds"
    need-elif
    chains run-p "negative\nzero\nsmall\nlarge\none\ntwo\nother\n" assert-str=
end

test "an elif chain runs the same at compile time (--script)"
    need-elif
    chains script-p "negative\nzero\nsmall\nlarge\none\ntwo\nother\n" assert-str=
end

#blocks [*] -> [*, addr | len]
# Conditions holding whole blocks (a for, a with, a match, a while; their
# own ifs and else-chains their own), one written over several lines.
word blocks
"import stdlib.sl
word pick
    with x in
        x @ 1 == if \"one\"
        elif 0 3 for 1 + end x @ == if \"three\"
        elif x @ with y in y @ 1 if 4 else 0 end + end 9 == if \"five\"
        elif x @ match [7] => 1 [_] => 0 end if \"seven\"
        elif
            0 x @ while dup 0 > do 1 - swap 1 + swap end drop
            9 ==
        if \"nine\"
        elif x @ with z in z @ 10 == if 1 elif 0 if 0 else 0 end end if \"ten\"
        else \"other\"
        end
    end
end
word main
    1 pick puts 3 pick puts 5 pick puts 7 pick puts 9 pick puts 10 pick puts 2 pick puts
    0
end
"
end

test "an elif's condition may hold whole blocks, their ifs their own"
    need-elif
    blocks run-p "one\nthree\nfive\nseven\nnine\nten\nother\n" assert-str=
    blocks script-p "one\nthree\nfive\nseven\nnine\nten\nother\n" assert-str=
end

#nested [*] -> [*, addr | len]
# Chains in a chain's branches and in a condition's block.
word nested
"import stdlib.sl
word two
    with a b in
        a @ 0 == if
            b @ 0 == if \"00\" elif b @ 1 == if \"01\" else \"0?\" end
        elif a @ 1 == if
            b @ 0 == if \"10\"
            elif b @ 1 == if \"11\"
            else \"1?\"
            end
        elif b @ with c in c @ 0 == if 0 elif c @ 1 == if 1 else 2 end end drop a @ 2 == if
            \"2x\"
        else \"??\"
        end
    end
end
word main
    0 0 two puts 0 1 two puts 0 5 two puts 1 0 two puts 1 1 two puts 1 5 two puts
    2 0 two puts 3 3 two puts
    0
end
"
end

test "elif chains nest in branches and in conditions"
    need-elif
    nested run-p "00\n01\n0?\n10\n11\n1?\n2x\n??\n" assert-str=
    nested script-p "00\n01\n0?\n10\n11\n1?\n2x\n??\n" assert-str=
end

test "an elif chain in the body of a block arr.sl reads (upto, foreach): one end"
    need-elif
"import stdlib.sl
import arr.sl
word main
    4 upto
        dup 0 == if drop \"zero\" puts
        elif dup 1 == if drop \"one\" puts
        elif 0 1 for
            drop dup 2 ==
        end if drop \"two\" puts
        else puti cr
        end
    end
    \"done\" puts
    0
end
" run-p "zero\none\ntwo\n3\ndone\n" assert-str=
end

test "elif in a compile-time word and in a macro's compile-time body"
    need-elif
"import stdlib.sl
word ctsign
    dup 0 < if drop `-1`
    elif dup 0 == if drop `0`
    elif with q in q @ end 100 > if `2`
    else `1`
    end
end
macro s1 () -5 ctsign emit ;
macro s2 () 0 ctsign emit ;
macro s3 () 5 ctsign emit ;
macro s4 () 500 ctsign emit ;
macro s5 () 5 dup 0 < if drop `-1` elif 0 0 for end dup 0 == if drop `0` else drop `1` end emit ;
macro t1 (x) `$x 0 < if \"neg\" elif $x 0 == if \"zero\" else \"pos\" end` emit ;
word main
    s1 puti s2 puti s3 puti s4 puti s5 puti cr
    t1 -3 puts t1 0 puts t1 3 puts
    0
end
" run-p "-10120\nneg\nzero\npos\n" assert-str=
end

test "an elif chain's code is the one-line else-chain's"
    need-elif
    "a.sl" "import stdlib.sl
word f
    dup 0 < if drop 1
    elif dup 0 == if drop 2
    elif with q in q @ end 9 > if 3
    else drop 4
    end
end
word main 5 f puti 0 end
" write-scratch 2drop
    "b.sl" "import stdlib.sl
word f
    dup 0 < if drop 1
    else dup 0 == if drop 2
    else with q in q @ end 9 > if 3
    else drop 4
    end
end
word main 5 f puti 0 end
" write-scratch 2drop
    "a.sl --no-cache --emit-asm -o a.asm" comp ok
    "b.sl --no-cache --emit-asm -o b.asm" comp ok
    "a.asm" read-scratch "b.asm" read-scratch assert-str=
end

test "an elif followed by no if is an error at the token that ends its branch"
    need-elif
    "word f 1 if 2 elif 3 end end\nword main 0 end\n" err-p
    2dup "error[parser-control-mismatch]: 'elif' at 1:15 has no 'if' before this 'end': write 'elif <condition> if <body>'" assert-contains
    "p.sl:1:22" assert-contains
    "word f 1 if 2 elif 3 else 4 end end\nword main 0 end\n" err-p
    "'elif' at 1:15 has no 'if' before this 'else'" assert-contains
    "word f 1 if 2 elif 3 4 while 1 do end end\nword main 0 end\n" err-p
    "'elif' at 1:15 has no 'if' before this 'end'" assert-contains
end

test "an elif outside an if's block is an error"
    need-elif
    "word f elif 1 if 2 end end\nword main 0 end\n" err-p
    "error[parser-control-underflow]: 'elif' without a matching 'if'" assert-contains
    "word f 1 if 2 else 3 elif 4 if 5 end end\nword main 0 end\n" err-p
    "error[parser-control-mismatch]: 'elif' needs an open 'if', but the innermost open block is 'else' (opened at 1:15)" assert-contains
    "word f begin 1 while elif do end again end\nword main 0 end\n" err-p
    "'elif' needs an open 'if', but the innermost open block is 'while'" assert-contains
    "word f 0 for elif 1 if end end end\nword main 0 end\n" err-p
    "'elif' needs an open 'if', but the innermost open block is 'for'" assert-contains
end

test "an error inside an elif's branch names the elif's block"
    need-elif
    "word f 1 if 2 elif 3 if 4 do end end\nword main 0 end\n" err-p
    "'do' needs an open 'while', but the innermost open block is 'if' (opened at 1:22)" assert-contains
    "word f 1 if 2 elif 3 4 do 5 if 6 end end\nword main 0 end\n" err-p
    "innermost open block is 'elif' (opened at 1:15)" assert-contains
end

test "elif is a reserved word"
    need-elif
    "import stdlib.sl\nword f 1 with elif in 2 end end\nword main 0 end\n" err-p
    "error[parser-with-invalid]: invalid variable name in 'with'" assert-contains
    "word elif 1 end\nword main elif 0 end\n" err-p
    "error[parser-control-underflow]: 'elif' without a matching 'if'" assert-contains
    "macro m (elif) 1 ;\nword main 0 end\n" err-p
    "'elif' is a reserved word and cannot be a parameter of macro 'm'" assert-contains
end
