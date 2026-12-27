# A for loop's index read from its body, and the early returns:
# `N for NAME in ... end` (NAME pushing the index, 0 up to N - 1),
# `K loop-index` (the index of the loop K out from the innermost), arr.sl's
# named upto and range, read from any depth of with blocks, >r cells,
# match, try, if and else and other loops; what is an error; r@ still the
# counter; a loop whose index nothing reads compiled as before; `?ret` and
# `?fail`.
#
#   selfhost/l2s tools/l2tests/test_loop_index.sl -o build/l2tests/test_loop_index
#   build/l2tests/test_loop_index

import ./support.sl


#build [*, name, name_len, src, src_len, args | args_len] -> [*]
# Writes the source to NAME.sl in the scratch directory and compiles it
# there to NAME with the arguments (split at spaces) and --no-cache: code,
# out and err are the compiler's.
word build
    let n nn s sn a an in
        n nn ".sl" str_cat s sn write-scratch
        let p pn in
            scratch l2s-in p pn cmd_arg "-o" cmd_arg n nn cmd_arg
            a an args "--no-cache" cmd_arg run
        end
    end
end

#exe [*, name | name_len] -> [*]
# Runs the program NAME of the scratch directory: code, out and err are
# its.
word exe
    scratch-path scratch 2swap _sup_command run
end

#runs [*, src, src_len, args | args_len] -> [*]
# Builds the source with the arguments and runs it (--script as an
# argument runs it in the compiler: no program): code, out and err are the
# program's.
word runs
    let s sn a an in
        "prog" s sn a an build
        a an "--script" contains? not if
            code 0 == if "prog" exe end
        end
    end
end

#modes [*] -> [* | sl]
# The builds a program is checked in: the default, each -O level, --debug,
# --check-rstack and at compile time (--script).
word modes
    strlist_new "" strlist_push "-O0" strlist_push "-O1" strlist_push "-O2" strlist_push
    "-O3" strlist_push "--debug" strlist_push "--check-rstack" strlist_push
    "--script" strlist_push
end

#same-in-modes [*, src, src_len, want | want_len] -> [*]
# The source prints the text, and exits with 0, in every build of modes.
word same-in-modes
    let s sn w wn in
        modes
        let ml in
            ml strlist_len for
                ml ml strlist_len r@ - strlist_get
                let m mn in
                    s sn m mn runs
                    code 0 == not if "the build '" m mn str_cat "' failed:\n" str_cat err str_cat fail-test end
                    out w wn streq not if
                        "the build '" m mn str_cat "' printed:\n" str_cat out str_cat fail-test
                    end
                end
            end
        end
    end
end

#fails-with [*, src, src_len, text | text_len] -> [*]
# Compiling the source fails with the text in its messages.
word fails-with
    let s sn t tn in
        "bad" s sn "" build
        code 1 assert=
        err t tn assert-contains
    end
end


# ---------------------------------------------------------------------------
#  Programs nesting loops and other blocks, against with locals counting
# ---------------------------------------------------------------------------
#
# A case is a nesting of up to five blocks, each one of: a named for (0),
# an unnamed one (1), a with block (2), a cell moved to the return stack
# (3), a match clause (4), a try body (5), an if (6), an else (7), a named
# upto (8) and a named range (9).  After each block opens, and again after
# each one inside it closes, the body prints every loop's index around it
# (by name when it has one, and by its position), r@ after a loop opens,
# and each with local's value.  The same program with every index kept in
# a with local of its own, counted by hand, prints what it must.

global g_seed

#rnd [* | n] -> [* | r]
# A number from 0 to n - 1 (a linear congruential generator's).
word rnd
    g_seed @ 6364136223846793005 * 1442695040888963407 + dup g_seed!
    33 shr swap %
end
wrapping

#loop-kind? [* | k] -> [* | flag]
# Whether the block kind is a loop.
word loop-kind? dup 0 == over 1 == or over 8 == or swap 9 == or end

#named-kind? [* | k] -> [* | flag]
# Whether the block kind is a loop with a name.
word named-kind? dup 0 == over 8 == or swap 9 == or end

#app [*, sb, addr | len] -> [* | sb]
# Appends the text and a space.
word app strbuf_append " " strbuf_append end

#app-name [*, sb, prefix, prefix_len | n] -> [* | sb]
# Appends PREFIX followed by n (i3, w0) and a space.
word app-name
    let sb p pn n in sb p pn strbuf_append n strbuf_append_int " " strbuf_append end
end

#app-num [*, sb | n] -> [* | sb]
# Appends the number and a space.
word app-num strbuf_append_int " " strbuf_append end

#kind-at [*, ks | level] -> [* | k]
# The kind of the case's block at the level.
word kind-at + u8@ end

#app-reads [*, sb, ks, level | oracle] -> [* | sb]
# The prints of the reads at the level.
word app-reads
    let sb ks lv o in
        lv 1 + for
            lv 1 + r@ -
            let j in
                ks j kind-at
                let k in
                    k loop-kind? if
                        # its position: the loops inside it, to the level
                        0 lv j - for
                            ks lv r@ - 1 + kind-at loop-kind? if 1 + end
                        end
                        let pos in
                            o if
                                k named-kind? if sb "i" j app-name "@ puti" app drop end
                                sb "i" j app-name "@ puti" app drop
                            else
                                k named-kind? if sb "i" j app-name "puti" app drop end
                                sb pos app-num "loop-index puti" app drop
                            end
                        end
                    end
                    k 2 == if sb "w" j app-name "@ puti" app drop end
                end
            end
        end
        sb "32 putc" app
    end
end

#app-open [*, sb, k, level | oracle] -> [* | sb]
# Opens the block.
word app-open
    let sb k lv o in
        k loop-kind? if
            o if
                sb k 9 == if "1" else "0" end app "with" app "i" lv app-name "in 2 for" app drop
            else
                k 0 == if sb "2 for" app "i" lv app-name "in" app drop end
                k 1 == if sb "2 for" app drop end
                k 8 == if sb "2 upto" app "i" lv app-name "in" app drop end
                k 9 == if sb "1 3 range" app "i" lv app-name "in" app drop end
            end
            sb "r@ puti" app drop
        end
        k 2 == if sb lv 10 + app-num "with" app "w" lv app-name "in" app drop end
        k 3 == if sb lv 20 + app-num ">r" app drop end
        k 4 == if sb lv app-num "match [" strbuf_append lv strbuf_append_int "] =>" app drop end
        k 5 == if sb "try" app drop end
        k 6 == if sb "1 if" app drop end
        k 7 == if sb "0 if 98 puti else" app drop end
        sb
    end
end

#app-close [*, sb, k, level | oracle] -> [* | sb]
# Closes the block.
word app-close
    let sb k lv o in
        k loop-kind? if
            o if sb "i" lv app-name "i" lv app-name "@ 1 + ! end" app drop end
            sb "end" app drop
        end
        k 2 == if sb "end" app drop end
        k 3 == if sb "r> puti" app drop end
        k 4 == if sb "[_] => 99 puti end" app drop end
        k 5 == if sb "catch drop end" app drop end
        k 6 == k 7 == or if sb "end" app drop end
        sb
    end
end

#app-case [*, sb, ks, depth, n | oracle] -> [* | sb]
# The case's word, tN.
word app-case
    let sb ks d n o in
        sb "#t" strbuf_append n strbuf_append_int " [*] -> [*]\nword t" strbuf_append
        n strbuf_append_int "\n" strbuf_append drop
        0
        with lv in
            while lv @ d < do
                sb ks lv @ kind-at lv @ o app-open
                ks lv @ o app-reads "\n" strbuf_append drop
                lv @ 1 + lv swap !
            end
            while lv @ 0 > do
                lv @ 1 - lv swap !
                sb ks lv @ kind-at lv @ o app-close drop
                lv @ 0 > if sb ks lv @ 1 - o app-reads drop end
                sb "\n" strbuf_append drop
            end
        end
        sb "cr\nend\n" strbuf_append
    end
end

#cases-source [*, count | oracle] -> [*, addr | len]
# A program of count cases (the same ones for both forms): the one reading
# indexes, or (oracle) the one counting them in with locals.
word cases-source
    let cnt o in
        12345 g_seed!
        4096 strbuf_new
        "import stdlib.sl\nimport except.sl\nimport arr.sl\n\n" strbuf_append
        8 alloc
        let sb ks in
            0
            with n in
                while n @ cnt < do
                    n @ 5 % 1 +
                    let d in
                        0
                        d for
                            10 rnd dup ks d r@ - + swap u8!
                            loop-kind? or
                        end
                        # a case has a loop
                        not if ks 0 u8! end
                        sb ks d n @ o app-case drop
                    end
                    n @ 1 + n swap !
                end
                sb "word main\n" strbuf_append drop
                cnt for sb "t" cnt r@ - app-name drop end
                sb "0\nend\n" strbuf_append strbuf_detach
                ks 8 free
            end
        end
    end
end

@timeout 300000
test "indexes read across every kind of block, by name and by position"
    200 1 cases-source "" runs
    code 0 assert=
    out str_copy
    let want wantn in
        wantn 1000 assert>
        200 0 cases-source want wantn same-in-modes
    end
end

@timeout 300000
test "no return stack warnings in the cases"
    200 0 cases-source
    let src srcn in "prog" src srcn "--check-rstack --no-artifact" build end
    code 0 assert=
    out+err "warning" assert-not-contains
end


# ---------------------------------------------------------------------------
#  Loops with names
# ---------------------------------------------------------------------------

test "a named loop's index counts up from 0; r@ is the counter"
    "import stdlib.sl
#main [*] -> [* | code]
word main
    4 for i in i puti r@ puti 32 putc end cr
    3 for i in 2 for j in i puti j puti 1 loop-index puti 0 loop-index puti 32 putc end end cr
    0 for i in i puti end
    -3 for i in i puti end
    5 for i in i 2 == if continue end i 3 == if break end i puti end cr
    0
end
" "04 13 22 31 \n0000 0101 1010 1111 2020 2121 \n01\n" same-in-modes
end

test "a loop without a name keeps working; loop-index reads it"
    "import stdlib.sl
#main [*] -> [* | code]
word main
    3 for r@ puti 0 loop-index puti end cr
    2 for 2 for 1 loop-index puti 0 loop-index puti 32 putc end end cr
    0
end
" "302112\n00 01 10 11 \n" same-in-modes
end

test "a read reaches over with frames, cells on the return stack and calls"
    "import stdlib.sl
#keep [* | x] -> [* | x]  R: [*] -> [*]
word keep end
#main [*] -> [* | code]
word main
    3 for i in
        7 8 with a b in
            i puti a @ puti
            9 >r
            2 for j in i puti j puti 1 loop-index puti r@ puti b @ puti 32 putc end
            r> puti
        end
        i keep puti
        cr
    end
    0
end
" "0700028 01018 90\n1710128 11118 91\n2720228 21218 92\n" same-in-modes
end

test "a with local hides an outer loop's name; a loop's name an outer local's"
    "import stdlib.sl
#main [*] -> [* | code]
word main
    2 for i in 5 with i in i @ puti end i puti end cr
    7 with i in 2 for i in i puti end i @ puti end cr
    0
end
" "5051\n017\n" same-in-modes
end

test "arr.sl's upto and range with a name"
    "import stdlib.sl
import arr.sl
#main [*] -> [* | code]
word main
    4 upto puti end cr
    4 upto i in i puti end cr
    3 7 range puti end cr
    3 6 range i in i puti 2 upto j in i puti j puti 0 loop-index puti end 32 putc end cr
    -2 1 range i in 0 loop-index puti end cr
    0 0 range i in 1 puti end 5 2 range i in 1 puti end
    0 5 range i in i 3 == if break end i puti end cr
    0
end
" "0123\n0123\n3456\n3300311 4400411 5500511 \n-2-10\n012\n" same-in-modes
end

test "a read after a block whose last way leaves the loop or the word"
    "import stdlib.sl
#leaving [*, how | x] -> [* | s]
word leaving
    0 let how x s in
        4 for i in
            0 let j in
                while j 3 < do
                    j 1 + j!
                    x j + match
                        [1] => s 1 + s!
                        [2] => s i + s!
                        [_] => how 1 == if s 1000 + ret end how 2 == if break end how 3 == if continue end
                    end
                    j x > if s 100 + s! else how 4 == if s ret end end
                    s i + s!
                end
                2 for k in
                    k 0 == if s i + s! else break end
                    s k + i + s!
                end
                s i + s!
            end
        end
        s
    end
end
#last [* | x] -> [* | s]
word last
    0 let x s in
        3 for i in
            1 let j in x i + match [1] => s 1 + s! [_] => s ret end s i + 10 * s! end
            2 for k in x match [1] => s 1 + s! [_] => break end s i + k + s! end
            1 let j in x match [0] => s 1 + s! [_] => continue end s i + s! end
        end
        s
    end
end
#main [*] -> [* | code]
word main
    5 for i in i 0 leaving puti 32 putc end cr
    2 for i in i last puti 32 putc end cr
    0
end
" "1246 1201 840 840 1246 \n0 13 \n" same-in-modes
end

test "loop-index takes a literal: no other token, after a word whose body has one"
    "li.sl" "import stdlib.sl\nword main 3 for cr 1.5 loop-index drop end 0 end\n" write-scratch 2drop
    scratch l2s-in "--check --no-cache li.sl" args run
    code 1 assert=
    err "'loop-index' takes the loop's number, a literal right before it" assert-contains
end

test "a read in an inline word reaches the word's own loops"
    "import stdlib.sl
#show [*] -> [*]
word show 2 for k in k puti 0 loop-index puti end end
inline
#main [*] -> [* | code]
word main
    3 for i in i puti show 32 putc end cr
    0
end
" "00011 10011 20011 \n" same-in-modes
end

test "a read in compile-time code"
    "ct" "import stdlib.sl
#ct-show [*] -> [*]
word ct-show
    3 for i in 2 for j in i puti j puti 1 loop-index puti 0 loop-index puti 32 putc end end cr
end
compile-time ct-show
#main [*] -> [* | code]
word main 0 end
" "" build
    code 0 assert=
    out "0000 0101 1010 1111 2020 2121 \n" assert-contains
end

test "a loop whose index nothing reads compiles as an unnamed loop"
    "a" "import stdlib.sl
#main [*] -> [* | code]
word main 5 for 2 for r@ puti end end 0 end
" "--emit-asm" build
    code 0 assert=
    "a" read-scratch str_copy
    let plain plainn in
        "b" "import stdlib.sl
#main [*] -> [* | code]
word main 5 for i in 2 for j in r@ puti end end 0 end
" "--emit-asm" build
        code 0 assert=
        "b" read-scratch plain plainn assert-str=
        # a read keeps the count beside the counter
        "c" "import stdlib.sl
#main [*] -> [* | code]
word main 5 for i in 2 for j in i puti end end 0 end
" "--emit-asm -O0" build
        code 0 assert=
        "c" read-scratch "mov [r13 + 8], rax" assert-contains
    end
end


# ---------------------------------------------------------------------------
#  Errors
# ---------------------------------------------------------------------------

test "loop-index outside a loop"
    "import stdlib.sl
#main [*] -> [* | code]
word main 0 loop-index drop 0 end
" "error[parser-loop-control-outside-loop]: 'loop-index' outside a loop" fails-with
end

test "loop-index outside a loop in compile-time code"
    "import stdlib.sl
#ct-bad [*] -> [*]
word ct-bad 0 loop-index drop end
compile-time ct-bad
#main [*] -> [* | code]
word main 0 end
" "error[parser-loop-control-outside-loop]: 'loop-index' outside a loop" fails-with
end

test "loop-index past the loops around it"
    "import stdlib.sl
#main [*] -> [* | code]
word main 2 for 2 for 2 loop-index drop end end 0 end
" "error[parser-loop-index-invalid]: '2 loop-index' reaches past the 2 for loops around it" fails-with
end

test "loop-index after no literal"
    "import stdlib.sl
#main [*] -> [* | code]
word main 2 for 1 0 + loop-index drop end 0 end
" "error[parser-loop-index-invalid]: 'loop-index' takes the loop's number, a literal right before it" fails-with
end

test "a read across a word moving return stack cells it does not say"
    "import stdlib.sl
#odd [*] -> [*]  R: [*] -> [*, ...]
word odd end
#main [*] -> [* | code]
word main 2 for i in odd i drop end 0 end
" "error[parser-loop-index-invalid]" fails-with
    err "'odd' (line 5) moves it by an amount not known" assert-contains
end

test "a read across an asm word moving the return stack"
    "import stdlib.sl
:asm odd { mov r13, rax } ;
#main [*] -> [* | code]
word main 2 for i in odd i drop end 0 end
" "error[parser-loop-index-invalid]" fails-with
end

test "a read where if and else leave the return stack unlike"
    "import stdlib.sl
#main [*] -> [* | code]
word main 2 for i in dup if 5 >r else end i drop end 0 end
" "error[parser-loop-index-invalid]" fails-with
end

test "a loop's name is a word's name"
    "import stdlib.sl
#main [*] -> [* | code]
word main 2 for if in end 0 end
" "error[parser-loop-index-invalid]" fails-with
end


# ---------------------------------------------------------------------------
#  ?ret and ?fail
# ---------------------------------------------------------------------------

test "?ret returns a negative value at once, and goes on past others"
    "import stdlib.sl
#chk [* | x] -> [* | r]
word chk 3 == if -7 else 1 end end
#first [* | n] -> [* | r]
word first
    for i in i chk ?ret drop i puti 32 putc end 0
end
#framed [* | x] -> [* | r]
word framed
    5 with a in 2 for 9 >r ?ret r> drop end a @ + end
end

#main [*] -> [* | code]
word main
    2 first puti cr
    6 first puti cr
    3 for i in 5 first drop i puti cr end
    3 for -2 framed puti 4 framed puti r@ puti 32 putc end cr
    0
end
" "0 1 0\n0 1 2 -7\n0 1 2 0\n0 1 2 1\n0 1 2 2\n-293 -292 -291 \n" same-in-modes
end

test "?ret's stack must be the word's outputs"
    "import stdlib.sl
#f [* | x] -> [* | r]
word f 1 swap ?ret drop end
#main [*] -> [* | code]
word main 2 f drop 0 end
" "error[emission-early-return-depth]: '?ret' in 'f' returns with the stack at +1" fails-with
end

test "?fail throws an error record with the message and the value"
    "import stdlib.sl
import except.sl
#check [* | x] -> [* | x]
word check ?fail \"too small\" end
#main [*] -> [* | code]
word main
    try 4 check puti cr -3 check puti cr catch dup err_code puti 32 putc err_msg puts end
    0
end
" "4\n-3 too small\n" same-in-modes
end

test "?fail needs except.sl"
    "import stdlib.sl
#main [*] -> [* | code]
word main 1 ?fail \"x\" drop 0 end
" "error[parser-early-return-invalid]: '?fail' throws with except.sl's err_new and throw" fails-with
end

test "?fail takes a string literal"
    "import stdlib.sl
import except.sl
#main [*] -> [* | code]
word main 1 ?fail 5 drop 0 end
" "error[parser-early-return-invalid]" fails-with
end
