# A for loop's index read from its body, and the early returns:
# `N for NAME in ... end` (NAME pushing the index, 0 up to N - 1),
# `K loop-index` (the index of the loop K out from the innermost), arr.sl's
# range, read from any depth of let blocks, >r cells,
# match, try, if and else and other loops; what is an error; r@ still the
# counter; a loop whose index nothing reads compiled as before; `?ret` and
# `?fail`.
#
#   selfhost/l2s tools/l2tests/test_loop_index.sl -o build/l2tests/test_loop_index
#   build/l2tests/test_loop_index

import ./support.sl


# Writes the source to NAME.sl in the scratch directory and compiles it
# there to NAME with the arguments (split at spaces) and --no-cache: code,
# out and err are the compiler's.
[*, name:ptr, name_len:int, src:ptr, src_len:int, args:ptr | args_len:int] -> [*]
word build
    let n nn s sn a an in
        n nn ".sl" str_cat s sn write-scratch
        let p pn in
            scratch l2s-in p pn cmd_arg "-o" cmd_arg n nn cmd_arg
            a an args "--no-cache" cmd_arg run
        end
    end
end

# Runs the program NAME of the scratch directory: code, out and err are
# its.
[*, name:ptr | name_len:int] -> [*]
word exe
    scratch-path scratch 2swap _sup_command run
end

# Builds the source with the arguments and runs it (--script as an
# argument runs it in the compiler: no program): code, out and err are the
# program's.
[*, src:ptr, src_len:int, args:ptr | args_len:int] -> [*]
word runs
    let s sn a an in
        "prog" s sn a an build
        a an "--script" contains? not if
            code 0 == if "prog" exe end
        end
    end
end

# The builds a program is checked in: the default, each -O level, --debug,
# --check-rstack and at compile time (--script).
[*] -> [* | sl:List(str)]
word modes
    strlist_new "" strlist_push "-O0" strlist_push "-O1" strlist_push "-O2" strlist_push
    "-O3" strlist_push "--debug" strlist_push "--check-rstack" strlist_push
    "--script" strlist_push
end

# The source prints the text, and exits with 0, in every build of modes.
[*, src:ptr, src_len:int, want:ptr | want_len:int] -> [*]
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

# Compiling the source fails with the text in its messages.
[*, src:ptr, src_len:int, text:ptr | text_len:int] -> [*]
word fails-with
    let s sn t tn in
        "bad" s sn "" build
        code 1 assert=
        err t tn assert-contains
    end
end


# ---------------------------------------------------------------------------
#  Programs nesting loops and other blocks, against locals counting
# ---------------------------------------------------------------------------
#
# A case is a nesting of up to five blocks, each one of: a named for (0),
# an unnamed one (1), a let block (2), a cell moved to the return stack
# (3), a match clause (4), a try body (5), an if (6), an else (7), a named
# range from 0 (8) and one from 1 (9).  After each block opens, and again after
# each one inside it closes, the body prints every loop's index around it
# (by name when it has one, and by its position), r@ after a loop opens,
# and each local's value.  The same program with every index kept in
# a local of its own, counted by hand, prints what it must.

global g_seed

# A number from 0 to n - 1 (a linear congruential generator's).
[* | n:int] -> [* | r:int]
word rnd
    g_seed @ 6364136223846793005 * 1442695040888963407 + dup g_seed!
    33 shr swap %
end
wrapping

# Whether the block kind is a loop.
[* | k:int] -> [* | bool]
word loop-kind? dup 0 == over 1 == or over 8 == or swap 9 == or end

# Whether the block kind is a loop with a name.
[* | k:int] -> [* | bool]
word named-kind? dup 0 == over 8 == or swap 9 == or end

# Appends the text and a space.
[*, sb:ptr, addr:ptr | len:int] -> [* | sb:ptr]
word app strbuf_append " " strbuf_append end

# Appends PREFIX followed by n (i3, w0) and a space.
[*, sb:ptr, prefix:ptr, prefix_len:int | n:int] -> [* | sb:ptr]
word app-name
    let sb p pn n in sb p pn strbuf_append n strbuf_append_int " " strbuf_append end
end

# Appends the number and a space.
[*, sb:ptr | n:int] -> [* | sb:ptr]
word app-num strbuf_append_int " " strbuf_append end

# The kind of the case's block at the level.
[*, ks:ptr | level:int] -> [* | k:int]
word kind-at + u8@ end

# The prints of the reads at the level.
[*, sb:ptr, ks:ptr, level:int | oracle:int] -> [* | sb:ptr]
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
                                k named-kind? if sb "i" j app-name "puti" app drop end
                                sb "i" j app-name "puti" app drop
                            else
                                k named-kind? if sb "i" j app-name "puti" app drop end
                                sb pos app-num "loop-index puti" app drop
                            end
                        end
                    end
                    k 2 == if sb "w" j app-name "puti" app drop end
                end
            end
        end
        sb "32 putc" app
    end
end

# Opens the block.
[*, sb:ptr, k:int, level:int | oracle:int] -> [* | sb:ptr]
word app-open
    let sb k lv o in
        k loop-kind? if
            o if
                sb k 9 == if "1" else "0" end app "let" app "i" lv app-name "in 2 for" app drop
            else
                k 0 == if sb "2 for" app "i" lv app-name "in" app drop end
                k 1 == if sb "2 for" app drop end
                k 8 == if sb "0 2 range" app "i" lv app-name "in" app drop end
                k 9 == if sb "1 3 range" app "i" lv app-name "in" app drop end
            end
            sb "r@ puti" app drop
        end
        k 2 == if sb lv 10 + app-num "let" app "w" lv app-name "in" app drop end
        k 3 == if sb lv 20 + app-num ">r" app drop end
        k 4 == if sb lv app-num "match [" strbuf_append lv strbuf_append_int "] =>" app drop end
        k 5 == if sb "try" app drop end
        k 6 == if sb "1 if" app drop end
        k 7 == if sb "0 if 98 puti else" app drop end
        sb
    end
end

# Closes the block.
[*, sb:ptr, k:int, level:int | oracle:int] -> [* | sb:ptr]
word app-close
    let sb k lv o in
        k loop-kind? if
            o if sb "i" lv app-name "1 + i" strbuf_append lv strbuf_append_int "! end" app drop end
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

# The case's word, tN.
[*, sb:ptr, ks:ptr, depth:int, n:int | oracle:int] -> [* | sb:ptr]
word app-case
    let sb ks d n o in
        sb "#t" strbuf_append n strbuf_append_int " [*] -> [*]\nword t" strbuf_append
        n strbuf_append_int "\n" strbuf_append drop
        0
        let lv in
            while lv d < do
                sb ks lv kind-at lv o app-open
                ks lv o app-reads "\n" strbuf_append drop
                1 lv+!
            end
            while lv 0 > do
                -1 lv+!
                sb ks lv kind-at lv o app-close drop
                lv 0 > if sb ks lv 1 - o app-reads drop end
                sb "\n" strbuf_append drop
            end
        end
        sb "cr\nend\n" strbuf_append
    end
end

# A program of count cases (the same ones for both forms): the one reading
# indexes, or (oracle) the one counting them in locals.
[*, count:int | oracle:int] -> [*, addr:ptr | len:int]
word cases-source
    let cnt o in
        12345 g_seed!
        4096 strbuf_new
        "import stdlib.sl\nimport except.sl\nimport arr.sl\n\n" strbuf_append
        8 alloc
        let sb ks in
            0
            let n in
                while n cnt < do
                    n 5 % 1 +
                    let d in
                        0
                        d for
                            10 rnd dup ks d r@ - + swap u8!
                            loop-kind? or
                        end
                        # a case has a loop
                        not if ks 0 u8! end
                        sb ks d n o app-case drop
                    end
                    1 n+!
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
[*] -> [* | code:any]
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
[*] -> [* | code:any]
word main
    3 for r@ puti 0 loop-index puti end cr
    2 for 2 for 1 loop-index puti 0 loop-index puti 32 putc end end cr
    0
end
" "302112\n00 01 10 11 \n" same-in-modes
end

test "a read reaches over let frames, cells on the return stack and calls"
    "import stdlib.sl
[* | a] -> [* | a]  R: [*] -> [*]
word keep end
[*] -> [* | code:any]
word main
    3 for i in
        7 8 let a b in
            i puti a puti
            9 >r
            2 for j in i puti j puti 1 loop-index puti r@ puti b puti 32 putc end
            r> puti
        end
        i keep puti
        cr
    end
    0
end
" "0700028 01018 90\n1710128 11118 91\n2720228 21218 92\n" same-in-modes
end

test "a let local hides an outer loop's name; a loop's name an outer local's"
    "import stdlib.sl
[*] -> [* | code:any]
word main
    2 for i in 5 let i in i puti end i puti end cr
    7 let i in 2 for i in i puti end i puti end cr
    0
end
" "5051\n017\n" same-in-modes
end

test "arr.sl's range with a name"
    "import stdlib.sl
import arr.sl
[*] -> [* | code:any]
word main
    3 7 range j in j puti end cr
    3 6 range i in i puti 2 for j in i puti j puti 0 loop-index puti end 32 putc end cr
    -2 1 range i in 0 loop-index puti end cr
    0 0 range i in 1 puti end 5 2 range i in 1 puti end
    0 5 range i in i 3 == if break end i puti end cr
    0
end
" "3456\n3300311 4400411 5500511 \n-2-10\n012\n" same-in-modes
end

test "a read after a block whose last way leaves the loop or the word"
    "import stdlib.sl
[*, how:any | any] -> [* | s:any]
word leaving
    0 let how x s in
        4 for i in
            0 let j in
                while j 3 < do
                    1 j+!
                    x j + match
                        [1] => 1 s+!
                        [2] => i s+!
                        [_] => how 1 == if s 1000 + ret end how 2 == if break end how 3 == if continue end
                    end
                    j x > if 100 s+! else how 4 == if s ret end end
                    i s+!
                end
                2 for k in
                    k 0 == if i s+! else break end
                    s k + i + s!
                end
                i s+!
            end
        end
        s
    end
end
[* | any] -> [* | s:any]
word last
    0 let x s in
        3 for i in
            1 let j in x i + match [1] => 1 s+! [_] => s ret end s i + 10 * s! end
            2 for k in x match [1] => 1 s+! [_] => break end s i + k + s! end
            1 let j in x match [0] => 1 s+! [_] => continue end i s+! end
        end
        s
    end
end
[*] -> [* | code:any]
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
[*] -> [*]
inline word show 2 for k in k puti 0 loop-index puti end end
[*] -> [* | code:any]
word main
    3 for i in i puti show 32 putc end cr
    0
end
" "00011 10011 20011 \n" same-in-modes
end

test "a read in compile-time code"
    "ct" "import stdlib.sl
[*] -> [*]
word ct-show
    3 for i in 2 for j in i puti j puti 1 loop-index puti 0 loop-index puti 32 putc end end cr
end
compile-time ct-show
[*] -> [* | code:any]
word main 0 end
" "" build
    code 0 assert=
    out "0000 0101 1010 1111 2020 2121 \n" assert-contains
end

test "a loop whose index nothing reads compiles as an unnamed loop"
    "a" "import stdlib.sl
[*] -> [* | code:any]
word main 5 for 2 for r@ puti end end 0 end
" "--emit-asm" build
    code 0 assert=
    "a" read-scratch str_copy
    let plain plainn in
        "b" "import stdlib.sl
[*] -> [* | code:any]
word main 5 for i in 2 for j in r@ puti end end 0 end
" "--emit-asm" build
        code 0 assert=
        "b" read-scratch plain plainn assert-str=
        # a read keeps the count beside the counter
        "c" "import stdlib.sl
[*] -> [* | code:any]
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
[*] -> [* | code:any]
word main 0 loop-index drop 0 end
" "error[parser-loop-control-outside-loop]: 'loop-index' outside a loop" fails-with
end

test "loop-index outside a loop in compile-time code"
    "import stdlib.sl
[*] -> [*]
word ct-bad 0 loop-index drop end
compile-time ct-bad
[*] -> [* | code:any]
word main 0 end
" "error[parser-loop-control-outside-loop]: 'loop-index' outside a loop" fails-with
end

test "loop-index past the loops around it"
    "import stdlib.sl
[*] -> [* | code:any]
word main 2 for 2 for 2 loop-index drop end end 0 end
" "error[parser-loop-index-invalid]: '2 loop-index' reaches past the 2 for loops around it" fails-with
end

test "loop-index after no literal"
    "import stdlib.sl
[*] -> [* | code:any]
word main 2 for 1 0 + loop-index drop end 0 end
" "error[parser-loop-index-invalid]: 'loop-index' takes the loop's number, a literal right before it" fails-with
end

test "a read across a word moving return stack cells it does not say"
    "import stdlib.sl
[*] -> [*]  R: [*] -> [*, ...]
word odd end
[*] -> [* | code:any]
word main 2 for i in odd i drop end 0 end
" "error[parser-loop-index-invalid]" fails-with
    err "'odd' (line 5) moves it by an amount not known" assert-contains
end

test "a read across an asm word moving the return stack"
    "import stdlib.sl
:asm odd { mov r13, rax } ;
[*] -> [* | code:any]
word main 2 for i in odd i drop end 0 end
" "error[parser-loop-index-invalid]" fails-with
end

test "a read where if and else leave the return stack unlike"
    "import stdlib.sl
[*] -> [* | code:any]
word main 2 for i in dup if 5 >r else end i drop end 0 end
" "error[parser-loop-index-invalid]" fails-with
end

test "a loop's name is a word's name"
    "import stdlib.sl
[*] -> [* | code:any]
word main 2 for if in end 0 end
" "error[parser-loop-index-invalid]" fails-with
end


# ---------------------------------------------------------------------------
#  ?ret and ?fail
# ---------------------------------------------------------------------------

test "?ret returns an error at once, with zeros, and goes on past none"
    "import stdlib.sl
[* | int] -> [* | err:Err]
word chk 3 == if -7 else 0 end as Err end
[* | n:int] -> [*, n:int | err:Err]
word first
    for i in i chk ?ret i puti 32 putc end 5 0 as Err
end
# (whatever lies under the error goes, a for's counter and a return stack's cell too)
[* | err:Err] -> [*, a:int, b:int | err:Err]
word framed
    let e in 2 for 9 >r 1 2 3 e ?ret 2drop drop r> drop end 5 6 0 as Err end
end
[*, x:int, y:int | err:Err] -> [* | err:Err]
word fewer ?ret 2drop 0 as Err end
[* | e:int] -> [*, n:int | err:Err]
word fails let e in 8 9 e 0 != if e fail-ret end drop 0 as Err end end

[*] -> [* | code:any]
word main
    2 first as int puti 32 putc puti cr
    6 first as int puti 32 putc puti cr
    3 for i in 5 first as int puti 32 putc puti 32 putc i puti cr end
    3 for -2 as Err framed as int puti puti puti 0 as Err framed as int puti puti puti r@ puti 32 putc end cr
    4 5 -6 as Err fewer as int puti 4 5 0 as Err fewer as int puti cr
    2 fails as int puti puti 0 fails as int puti puti -4 fails as int puti puti cr
    0
end
" "0 1 0 5\n0 1 2 -7 0\n0 1 2 -7 0 0\n0 1 2 -7 0 1\n0 1 2 -7 0 2\n-2000653 -2000652 -2000651 \n-60\n-2008-40\n" same-in-modes
end

test "where ?ret may not be"
    # (without an effect the stack has to be as at the word's other ways out)
    "import stdlib.sl
word f 1 swap ?ret drop end
[*] -> [* | code:any]
word main 2 as Err f drop 0 end
" "error[emission-early-return-depth]: the return with an error in 'f' returns with the stack at +1" fails-with
    "import stdlib.sl
[* | err:Err] -> [* | n:int]
word f ?ret 5 end
[*] -> [* | code:any]
word main 2 as Err f drop 0 end
" "error[emission-early-return-depth]: 'f' returns with an error here, but leaves n:int last" fails-with
    "import stdlib.sl
[* | err:Err] -> [*]
word f ?ret end
[*] -> [* | code:any]
word main 2 as Err f 0 end
" "error[emission-early-return-depth]: 'f' returns with an error here, but its effect says it leaves nothing" fails-with
    "import stdlib.sl
[*, p:ptr | err:Err] -> [* | err:Err]
word f swap call ?ret 0 as Err end
[*] -> [* | code:any]
word main 0 ret end
" "error[emission-early-return-depth]: 'f' returns with an error here, but how many cells lie under it is not known: the effect of `call`" fails-with
    # (a word that is not there: that is told, and not what follows from it)
    "import stdlib.sl
[* | n:int] -> [*, r:int | err:Err]
word f dup 2 % if drop EINVAL fail-ret end 2 / 0 end
[*] -> [* | code:any]
word main 4 f ignore end
" "error[emission-unknown-word]: unknown word 'EINVAL'" fails-with
    err "early-return-depth" contains? assert-false
    err "add `import errno.sl`" assert-contains
end

test "?fail throws an error record with the message and the error"
    "import stdlib.sl
import except.sl
[*, n:int | err:Err] -> [* | n:int]
word check ?fail \"too small\" end
[*] -> [* | code:any]
word main
    try 4 0 as Err check puti cr 5 -3 as Err check puti cr catch dup err_code puti 32 putc err_msg puts end
    0
end
" "4\n-3 too small\n" same-in-modes
end

test "?fail needs except.sl"
    "import stdlib.sl
[*] -> [* | code:any]
word main 1 as Err ?fail \"x\" 0 end
" "error[emission-unknown-word]: unknown word '?fail'" fails-with
end

test "?fail takes a string literal"
    "import stdlib.sl
import except.sl
[*] -> [* | code:any]
word main 1 as Err ?fail 5 0 end
" "error[parser-early-return-invalid]" fails-with
end
