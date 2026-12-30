# elif: `c1 if A elif c2 if B else C end`, one end closing the chain
# (docs/reference/control.md, "if, elif and else"): chains, blocks in a condition,
# nested chains, compile-time code and macros, a chain in a block
# stdlib/arr.sl reads (range) to its end, an if after an else nested (an end
# short: did you mean elif?), and the errors of an elif before no if or
# outside an if's block.  Each test works in its scratch directory.
#
#   tools/l2tests/run.sh tools/l2tests/test_elif.sl

import ./tools_support.sl

# The text as p.sl, built and run: its stdout (the build must succeed).
[*, text:ptr | text_len:int] -> [*, addr:ptr | len:int]
word run-p
    "p.sl" 2swap write-scratch 2drop
    "p.sl --no-cache -o p" comp ok
    "p" exe-out
end

# The text as p.sl, its main run at compile time (--script): its stdout.
[*, text:ptr | text_len:int] -> [*, addr:ptr | len:int]
word script-p
    "p.sl" 2swap write-scratch 2drop
    "p.sl --no-cache --script" comp ok
    out
end

# The text as p.sl, checked (--check), which must fail: its stderr.
[*, text:ptr | text_len:int] -> [*, addr:ptr | len:int]
word err-p
    "p.sl" 2swap write-scratch 2drop
    "p.sl --no-cache --check" comp
    code 0 == if "the check succeeded:\n" report str_cat fail-test end
    err
end

# A program of chains: one line per branch, a chain with no else, ret in a
# branch, a condition written over lines.
[*] -> [*, addr:ptr | len:int]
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
    chains run-p "negative\nzero\nsmall\nlarge\none\ntwo\nother\n" assert-str=
end

test "an elif chain runs the same at compile time (--script)"
    chains script-p "negative\nzero\nsmall\nlarge\none\ntwo\nother\n" assert-str=
end

# Conditions holding whole blocks (a for, a let, a match, a while; their
# own ifs and else-chains their own), one written over several lines.
[*] -> [*, addr:ptr | len:int]
word blocks
"import stdlib.sl
word choose
    let x in
        x 1 == if \"one\"
        elif 0 3 for 1 + end x == if \"three\"
        elif x let y in y 1 if 4 else 0 end + end 9 == if \"five\"
        elif x match [7] => 1 [_] => 0 end if \"seven\"
        elif
            0 x while dup 0 > do 1 - swap 1 + swap end drop
            9 ==
        if \"nine\"
        elif x let z in z 10 == if 1 elif 0 if 0 else 0 end end if \"ten\"
        else \"other\"
        end
    end
end
word main
    1 choose puts 3 choose puts 5 choose puts 7 choose puts 9 choose puts 10 choose puts 2 choose puts
    0
end
"
end

test "an elif's condition may hold whole blocks, their ifs their own"
    blocks run-p "one\nthree\nfive\nseven\nnine\nten\nother\n" assert-str=
    blocks script-p "one\nthree\nfive\nseven\nnine\nten\nother\n" assert-str=
end

# Chains in a chain's branches and in a condition's block.
[*] -> [*, addr:ptr | len:int]
word nested
"import stdlib.sl
word two
    let a b in
        a 0 == if
            b 0 == if \"00\" elif b 1 == if \"01\" else \"0?\" end
        elif a 1 == if
            b 0 == if \"10\"
            elif b 1 == if \"11\"
            else \"1?\"
            end
        elif b let c in c 0 == if 0 elif c 1 == if 1 else 2 end end drop a 2 == if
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
    nested run-p "00\n01\n0?\n10\n11\n1?\n2x\n??\n" assert-str=
    nested script-p "00\n01\n0?\n10\n11\n1?\n2x\n??\n" assert-str=
end

test "an elif chain in the body of a block arr.sl reads (range, foreach): one end"
"import stdlib.sl
import arr.sl
word main
    0 4 range j in
        j dup 0 == if drop \"zero\" puts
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
"import stdlib.sl
word ctsign
    dup 0 < if drop `-1`
    elif dup 0 == if drop `0`
    elif let q in q end 100 > if `2`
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

test "an if after an else is a block of its own, with its own end"
"import stdlib.sl
word f
    dup 0 < if drop 1
    else dup 0 == if drop 2 else drop 3 end
    end
end
word main -5 f puti 0 f puti 5 f puti cr 0 end
" run-p "123\n" assert-str=
end

test "an else's if an end short: did you mean elif?"
    "word f\n    1 if 2\n    else 3 if 4\n    else 5\n    end\nend\nword main 0 end\n" err-p
    2dup "error[parser-nested-definition]: 'word' inside the definition of 'f'" assert-contains
    "help: did you mean `elif`? the `if` at 3:12 after an `else` is a block of its own, which needs its own `end`; `elif` continues the chain" assert-contains
    "word f\n    1 if 2\n    else 3 if 4\n    else 5\n    end\nend\n" err-p
    2dup "error[parser-definition-unclosed]: unclosed definition at EOF" assert-contains
    "help: did you mean `elif`? the `if` at 3:12" assert-contains
end

test "an elif followed by no if is an error at the token that ends its branch"
    "word f 1 if 2 elif 3 end end\nword main 0 end\n" err-p
    2dup "error[parser-control-mismatch]: 'elif' at 1:15 has no 'if' before this 'end': write 'elif <condition> if <body>'" assert-contains
    "p.sl:1:22" assert-contains
    "word f 1 if 2 elif 3 else 4 end end\nword main 0 end\n" err-p
    "'elif' at 1:15 has no 'if' before this 'else'" assert-contains
    "word f 1 if 2 elif 3 4 while 1 do end end\nword main 0 end\n" err-p
    "'elif' at 1:15 has no 'if' before this 'end'" assert-contains
end

test "an elif outside an if's block is an error"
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
    "word f 1 if 2 elif 3 if 4 do end end\nword main 0 end\n" err-p
    "'do' needs an open 'while', but the innermost open block is 'if' (opened at 1:22)" assert-contains
    "word f 1 if 2 elif 3 4 do 5 if 6 end end\nword main 0 end\n" err-p
    "'elif' at 1:15 has no 'if' before this 'do': write 'elif <condition> if <body>'" assert-contains
end

test "elif is a reserved word"
    "import stdlib.sl\nword f 1 let elif in 2 end end\nword main 0 end\n" err-p
    "error[parser-let-invalid]: invalid variable name in 'let'" assert-contains
    "word elif 1 end\nword main elif 0 end\n" err-p
    "error[parser-control-underflow]: 'elif' without a matching 'if'" assert-contains
    "macro m (elif) 1 ;\nword main 0 end\n" err-p
    "'elif' is a reserved word and cannot be a parameter of macro 'm'" assert-contains
end
