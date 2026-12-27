# libs/l2extract.sl: a part of a word made a word of its own (lev's gx, the
# language server's refactor.extract).  Each case is a program with the
# selection between « and »; its result is compared, compiled, and must
# print what the program before printed.  The last test does it at random in
# the words of the standard library, and runs programs of the corpus with
# the library that leaves.
#
#   tools/l2tests/run.sh tools/l2tests/test_extract.sl
#   L2_EXTRACT_SEED=7 L2_EXTRACT_ROUNDS=5 tools/l2tests/run.sh tools/l2tests/test_extract.sl

import ./tools_support.sl
import ./fuzz_support.sl
import ../../libs/l2extract.sl

global seed             # the random numbers' state

#rnd [* | n] -> [* | x]
# A random number from 0 up to, not including, n.
word rnd
    seed @ dup 13 shl bxor dup 7 shr bxor dup 17 shl bxor dup seed!
    1 shr swap %
end

#unmarked [*, addr | len] -> [*, text, text_len, from | to]
# The text without « and », and where they were.
word unmarked
    let a n in
        a n "«" index_of a n "»" index_of
        let i j in
            i 0 < j i < or if "no selection in the case" fail-test end
            n strbuf_new a i strbuf_append a i + 2 + j i - 2 - strbuf_append a j + 2 + n j - 2 - strbuf_append strbuf_detach
            i j 2 -
        end
    end
end

#edited [*, plan | all] -> [*, addr | len]
# The document with the plan's edits made.
word edited
    lx_edits
    let edits in
        ll_doc_text @ ll_doc_n @ str_copy
        let a n in
            edits da_len for i in
                edits i da_get
                let s:LxSpot in
                    n s.calln@ + strbuf_new a s.from@ strbuf_append s.call@ s.calln@ strbuf_append
                    a s.to@ + n s.to@ - strbuf_append strbuf_detach n! a!
                end
            end
            edits da_free
            a n
        end
    end
end

#planned [*, marked, marked_len, name | name_len] -> [* | plan]
# The plan for the marked program, which is the scratch file m.sl.
word planned
    let na nn in
        unmarked
        let ta tn from to in
            "m.sl" ta tn write-scratch ta tn ll_analyse
            from to na nn lx_plan
        end
    end
end

#printed [*, name | name_len] -> [*, addr | len]
# What the program in the scratch file prints.
word printed str_copy let n nn in n nn " --no-cache -o p" str_cat comp ok "p" exe-out end end

#program [*, words | words_len] -> [*, addr | len]
word program "import stdlib.sl\nimport str.sl\n\n" 2swap str_cat end

#becomes [*, marked, marked_len, expected | expected_len] -> [*]
# The selection extracted as `part`: the text it leaves; both programs
# print the same.
word becomes
    let ma mn ea en in
        ma mn program "part" planned
        let p:LxPlan in
            p.why@ if "refused: " p.why@ p.whyn@ str_cat fail-test end
            p 0 edited 2dup ea en program assert-str=
            "after.sl" 2swap write-scratch 2drop
            p lx_free
        end
        "after.sl" printed "m.sl" printed assert-str=
        # (and no warning)
        "after.sl --check" comp ok err "warning" assert-not-contains
    end
end

#refuses [*, marked, marked_len, why | why_len] -> [*]
# The selection cannot be a word, and the reason has the text.
word refuses
    let ma mn wa wn in
        ma mn program "part" planned
        let p:LxPlan in
            p.why@ 0 == if "it was taken: " p.def@ p.defn@ str_cat fail-test end
            p.why@ p.whyn@ wa wn assert-contains
            p lx_free
        end
    end
end

test "what the stack has: names and kinds from what is known"
    "#area [*, w:int | h:int] -> [* | a:int]
word area
    « * dup»  +
end
word main 3 4 area puti cr 0 end
" "[*, w:int | h:int] -> [*, a:int | b:int]
word part * dup end

#area [*, w:int | h:int] -> [* | a:int]
word area
     part  +
end
word main 3 4 area puti cr 0 end
" becomes
end

test "a list is one cell, and what is in it is taken with it"
    "word main 3 let n in «[ n 4 5 ]» let a in a @ a 16 + @ + puti cr end end 0 end
" "[* | n:int] -> [* | list:ptr]
word part
    let n in
        [ n 4 5 ]
    end
end

word main 3 let n in n part let a in a @ a 16 + @ + puti cr end end 0 end
" becomes
end

test "locals read once each, in the order they are needed, stay before the call"
    "#sum [*, p:ptr | n:int] -> [* | s:int]
word sum
    let p n in
        0
        n for i in
            «p i 8 * + @    # the cell
            dup *»
            +
        end
    end
end
word main 2 cells alloc let a in a 3 ! a 8 + 4 ! a 2 sum puti cr end 0 end
" "[*, p:ptr | i:int] -> [* | x:any]
word part
    8 * + @    # the cell
    dup *
end

#sum [*, p:ptr | n:int] -> [* | s:int]
word sum
    let p n in
        0
        n for i in
            p i part
            +
        end
    end
end
word main 2 cells alloc let a in a 3 ! a 8 + 4 ! a 2 sum puti cr end 0 end
" becomes
end

test "else they are bound again, with their comments and lines"
    "#clamp-sum [*, a:int, b:int | top:int] -> [* | s:int]
word clamp-sum
    let a b top in
        «# at most top
        a b +
        dup top > if
            drop top
        end»
        1 +
    end
end
word main 3 4 5 clamp-sum puti cr 1 2 5 clamp-sum puti cr 0 end
" "[*, a:int, b:int | top:int] -> [* | top2:int]
word part
    let a b top in
        # at most top
        a b +
        dup top > if
            drop top
        end
    end
end

#clamp-sum [*, a:int, b:int | top:int] -> [* | s:int]
word clamp-sum
    let a b top in
        a b top part
        1 +
    end
end
word main 3 4 5 clamp-sum puti cr 1 2 5 clamp-sum puti cr 0 end
" becomes
end

test "a local set and read later comes back"
    "#count [* | n:int] -> [* | m:int]
word count
    0 let n m in
        while n 0 > do
            «n 2 / n!
            m 1 + m!»
        end
        m
    end
end
word main 100 count puti cr 0 end
" "[*, n:int | m:any] -> [*, x:any | n:int]
word part
    let n m in
        n 2 / n!
        m 1 +
        n
    end
end

#count [* | n:int] -> [* | m:int]
word count
    0 let n m in
        while n 0 > do
            n m part n! m!
        end
        m
    end
end
word main 100 count puti cr 0 end
" becomes
end

test "a store at the end stays with the caller"
    "word squares
    0 let n s in
        n for i in «i i * s +» s! end
        s
    end
end
word squares2
    0 let n s in
        n for i in i i * s + s! end
        s
    end
end
word main 4 squares puti cr 4 squares2 puti cr 0 end
" "[*, s:any | i:int] -> [* | x:any]
word part
    let s i in
        i i * s +
    end
end

word squares
    0 let n s in
        n for i in s i part s! end
        s
    end
end
word squares2
    0 let n s in
        n for i in i i * s + s! end
        s
    end
end
word main 4 squares puti cr 4 squares2 puti cr 0 end
" becomes
    "word squares
    0 let n s in
        n for i in i i * s + s! end
        s
    end
end
word squares2
    0 let n s in
        n for i in «i i * s + s!» end
        s
    end
end
word main 4 squares puti cr 4 squares2 puti cr 0 end
" "word squares
    0 let n s in
        n for i in i i * s + s! end
        s
    end
end
[*, s:any | i:int] -> [* | x:any]
word part
    let s i in
        i i * s +
    end
end

word squares2
    0 let n s in
        n for i in s i part s! end
        s
    end
end
word main 4 squares puti cr 4 squares2 puti cr 0 end
" becomes
end

test "a with local: by its value when it is only read, by its address when it is set"
    "word show
    with a n in
        «a @ n @ trim puts»
    end
end
word more
    with n in
        n n @ 1 + !
        n @ puti cr
        n @
    end
end
word main \"  hi \" show 5 more puti cr 0 end
" "[*, a:ptr | n:int] -> [*]
word part trim puts end

word show
    with a n in
        a @ n @ part
    end
end
word more
    with n in
        n n @ 1 + !
        n @ puti cr
        n @
    end
end
word main \"  hi \" show 5 more puti cr 0 end
" becomes
    "word show
    with a n in
        a @ n @ trim puts
    end
end
word more
    with n in
        «n n @ 1 + !
        n @ puti cr»
        n @
    end
end
word main \"  hi \" show 5 more puti cr 0 end
" "word show
    with a n in
        a @ n @ trim puts
    end
end
[* | n:ptr] -> [*]
word part
    let n in
        n n @ 1 + !
        n @ puti cr
    end
end

word more
    with n in
        n part
        n @
    end
end
word main \"  hi \" show 5 more puti cr 0 end
" becomes
end

test "a with local that has the name of the byte store"
    "word fill
    with p u8 in
        «p @ u8 @ u8!
        p @ 1 + u8 @ u8!»
        p @ u8@ u8 @ + puti cr
    end
end
word main 8 alloc 'a' fill 0 end
" "[*, p:any | u8:any] -> [*]
word part
    with p u8 in
        p @ u8 @ u8!
        p @ 1 + u8 @ u8!
    end
end

word fill
    with p u8 in
        p @ u8 @ part
        p @ u8@ u8 @ + puti cr
    end
end
word main 8 alloc 'a' fill 0 end
" becomes
end

test "ret where nothing follows, and a piece that does not come back"
    "#sign [* | n:int] -> [* | s:int]
word sign
    «dup 0 < if drop -1 ret end
    0 > if 1 else 0 end»
end
word check
    dup 9 > if drop \"too big\" puts 1 exit end
    puti cr
end
word main -4 sign puti cr 3 check 12 check 0 end
" "[* | n:int] -> [* | x:int]
word part
    dup 0 < if drop -1 ret end
    0 > if 1 else 0 end
end

#sign [* | n:int] -> [* | s:int]
word sign
    part
end
word check
    dup 9 > if drop \"too big\" puts 1 exit end
    puti cr
end
word main -4 sign puti cr 3 check 12 check 0 end
" becomes
    "#sign [* | n:int] -> [* | s:int]
word sign
    dup 0 < if drop -1 ret end
    0 > if 1 else 0 end
end
word check
    dup 9 > if «drop \"too big\" puts 1 exit» end
    puti cr
end
word main -4 sign puti cr 3 check 12 check 0 end
" "#sign [* | n:int] -> [* | s:int]
word sign
    dup 0 < if drop -1 ret end
    0 > if 1 else 0 end
end
[* | a:any] -> [*]
word part drop \"too big\" puts 1 exit end
noreturn

word check
    dup 9 > if part end
    puti cr
end
word main -4 sign puti cr 3 check 12 check 0 end
" becomes
end

test "the word's modifiers go along"
    "word twice
    «dup +» 1 +
end
inline
word main 4 twice puti cr 0 end
" "[* | a:any] -> [* | x:any]
inline word part dup + end

word twice
    part 1 +
end
inline
word main 4 twice puti cr 0 end
" becomes
end

test "a word that starts within a word, blanks and comments around"
    "word f
    1 «2 + # two
»    trap 3 +
end
word trap 10 + end
word main f puti cr 0 end
" "[* | n:any] -> [* | x:int]
word part
    2 + # two
end

word f
    1 part
    trap 3 +
end
word trap 10 + end
word main f puti cr 0 end
" becomes
    "word f
    1 2 + # two
    tr«ap» 3 +
end
word trap 10 + end
word main f puti cr 0 end
" "[* | a:int] -> [* | x:any]
word part trap end

word f
    1 2 + # two
    part 3 +
end
word trap 10 + end
word main f puti cr 0 end
" becomes
end

test "a list of values is one cell, its address"
    "word firsts
    «[7 8] @ puti» cr
end
word main firsts 0 end
" "[*] -> [*]
word part [7 8] @ puti end

word firsts
    part cr
end
word main firsts 0 end
" becomes
end

test "a match, a string of two cells and a loop as a whole"
    "word name
    let n in
        «n match
            [1] => \"one\"
            [2] => \"two\"
            [_] => \"many\"
        end» puts
    end
end
word dots let n in n for i in \".\" write_buf end cr end end
word main 2 name 7 name 3 dots 0 end
" "[* | n:any] -> [*, a:ptr | b:int]
word part
    match
        [1] => \"one\"
        [2] => \"two\"
        [_] => \"many\"
    end
end

word name
    let n in
        n part puts
    end
end
word dots let n in n for i in \".\" write_buf end cr end end
word main 2 name 7 name 3 dots 0 end
" becomes
    "word name
    let n in
        n match
            [1] => \"one\"
            [2] => \"two\"
            [_] => \"many\"
        end puts
    end
end
word dots let n in «n for i in \".\" write_buf end» cr end end
word main 2 name 7 name 3 dots 0 end
" "word name
    let n in
        n match
            [1] => \"one\"
            [2] => \"two\"
            [_] => \"many\"
        end puts
    end
end
[* | n:int] -> [*]
word part for i in \".\" write_buf end end

word dots let n in n part cr end end
word main 2 name 7 name 3 dots 0 end
" becomes
end

test-each "what cannot be a word, and why"
    ( "word f let n in n 0 > if «1 end» 2 end end" "the 'end' on line 4 ends the 'if' on line 4, which the selection leaves out" )
    ( "word f let n in «n 0 > if 1» end 2 end end" "the selection has 'if', but not all of its block" )
    ( "word f let n in «n 0 < if 1 ret end» 2 end end" "'ret' leaves the word, and code follows the selection" )
    ( "word f 10 for i in «i 5 > if break end» i puti end end" "'break' leaves a loop that starts before the selection" )
    ( "word f 10 for i in «i 5 > if continue end» i puti end end" "'continue' leaves a loop that starts before the selection" )
    ( "word f 10 for «r@ 1 +» puti end end" "'r@' reads the return stack of the code around the selection" )
    ( "word f 1 2 «>r 3» r> end" "the selection does not leave the return stack as it found it" )
    ( "word f 1 2 >r «3 r>» end" "'r>' takes from the return stack what the selection did not put there" )
    ( "word f 16 alloc let p in «defer p hfree end» p puti end end" "a 'defer' runs when the word it is in ends" )
    ( "word f let «a b» in a b + end end" "the selection starts within the names" )
    ( "word f let a in q( a | «a 1 +» ) end end" "the selection starts within the names, the pattern or the quotation of 'q'" )
    ( "import is.sl\nword f let c in c is? ['a' | «'b'»] end end" "the selection starts within the names, the pattern or the quotation of 'is?'" )
    ( "import is.sl\nword f let c in c is? ['a' | «'b'] if 1 else 2 end» end end" "the selection starts within the names, the pattern or the quotation of 'is?'" )
    ( "import is.sl\nword f let c in «c is? ['a' |» 'b'] end end" "the selection ends within a block, a pattern or a quotation, at '|'" )
    ( "word f let a in «a zork» 1 end end" "'zork' is not a word that is known here" )
    ( "word f 1 # «only this»\n 2 end" "no code is selected" )
    ( "word f 1«  » 2 end" "no code is selected" )
    ( "word f «1 end\nword g 2» end" "the selection goes on after the word's end" )
    ( "«const A 1» word f 1 end" "the selection is not in a word's body" )
    ( "word f label a «goto a» end" "a jump ('goto') stays in its word" )
    ( "word f 1 «2 +»\nifdef X 3 + endif end" "" )
    ( "word f 1\nifdef X «3 +» endif end" "not every build has" )
    ( "import float.sl\nword f let x:float in x «0» < end end" "goes with a float by its bits" )
    let ma mn wa wn in wn if ma mn wa wn refuses else ma mn "part" planned LxPlan.why@ 0 assert= end end
end

test "names: free ones only"
    "import stdlib.sl\n#g [* | a] -> [* | b]\nword g dup + end\nglobal h\nword main 0 end\n" let ta tn in "m.sl" ta tn write-scratch ta tn ll_analyse end
    "part" lx_name_ok drop 0 assert=
    "g" lx_name_ok "there is a word 'g' already" assert-contains
    "dup" lx_name_ok "already, in " assert-contains
    "" lx_name_ok "needs a name" assert-contains
    "a b" lx_name_ok nip 0 assert!=
    "12" lx_name_ok nip 0 assert!=
end

test "the same code in other places"
    "#f [*, p:ptr | i:int] -> [* | n:int]
word f let p i in «p i 8 * + @ dup *» 1 + end end
#g [*, p:ptr | i:int] -> [* | n:int]
word g let p i in p i 8 * + @ dup * 2 +  p i 8 * + @
    dup * + end end
# (other names: not the same)
word h let q i in q i 8 * + @ dup * end end
word main 0 end
" program "part" planned
    let p:LxPlan in
        p.why@ 0 assert=
        p lx_repeats 2 assert=
        p 1 edited
        2dup "word g let p i in p i part 2 +  p i part + end end" assert-contains
        2dup "word f let p i in p i part 1 + end end" assert-contains
        "word h let q i in q i 8 * + @ dup * end end" assert-contains
        p lx_free
    end
end

#shuffled [*, path | path_len] -> [* | n]
# The scratch directory's file with an extraction in each of its words where
# one of twenty random selections is taken; how many were.
word shuffled
    scratch-path realpath ignore
    let pa pn in
        pa pn file_read ignore
        let ta tn in
            pa pn ta tn ll_analyse
            tn 2 * strbuf_new 0 0
            let sb at n in
                0 _ll_ftoks
                let toks in
                    ll_ndefs for d in
                        d 3 ll_def 0 == d 2 ll_def LD_WORD == and if
                            d ll_body
                            let from to in
                                to from - 2 > if 20 else 0 end for t in
                                    to from - rnd from +
                                    let s0 in
                                        toks s0 0 ll_tok toks to s0 - 25 min 1 max rnd s0 + 1 ll_tok
                                        32 strbuf_new pa pn path_base 3 - strbuf_append "_part" strbuf_append n strbuf_append_int strbuf_detach
                                        lx_plan
                                    end
                                    let p:LxPlan in
                                        p.why@ p.at@ at < or 0 == if
                                            n 1 + n!
                                            p.spot@
                                            let s:LxSpot in
                                                sb ta at + p.at@ at - strbuf_append p.def@ p.defn@ strbuf_append
                                                ta p.at@ + s.from@ p.at@ - strbuf_append s.call@ s.calln@ strbuf_append drop
                                                s.to@ at!
                                            end
                                            p lx_free break
                                        end
                                        p lx_free
                                    end
                                end
                            end
                        end
                    end
                end
                sb ta at + tn at - strbuf_append strbuf_detach
                let a m in pa pn a m file_write 0 >= assert-true a m str_free end
                n
            end
        end
    end
end

test "random parts of the standard library's words: programs do what they did"
    "L2_EXTRACT_SEED" 20261226 env-int seed!
    "L2_EXTRACT_ROUNDS" 1 env-int for
        "rm -rf tree && mkdir -p tree/selfhost && cp -r " root str_cat "/stdlib tree/ && cp " str_cat compiler-path str_cat " tree/selfhost/l2s" str_cat sh-ok
        0
        "str strbuf arr dyn_arr bigint math json regex smap sort fmt fs io float csv time toml deque sortedmap" 32 split_char
        let n:int files in
            files strlist_len for i in
                "tree/stdlib/" files i strlist_get str_cat ".sl" str_cat
                let a m in a m scratch-path exists? if a m shuffled n + n! end end
            end
            n 400 > assert-true
        end
        "bigint_test math_test json_test regex_hard regex_chunks str_test strbuf_test sortedmap_test fmt_test" 32 split_char
        let tests in
            tests strlist_len for i in
                root "/tests/general/" str_cat tests i strlist_get str_cat
                let t tn in
                    "env -u L2_ROOT tree/selfhost/l2s " t tn str_cat ".sl --no-cache -o p && ./p > out" str_cat sh-ok
                    "out" read-scratch t tn ".expected" str_cat file_read drop assert-str=
                end
            end
        end
    end
end
