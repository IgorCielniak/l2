# law.sl in the compiler under test: `law LEFT => RIGHT` is used in the
# program's own words, only where the code is really side by side, and tested
# by `l2 fuzz --laws` and `l2 test`; what cannot be tested is not used.
#
#   tools/l2tests/run.sh tools/l2tests/test_law.sl

import ./support.sl
import fs.sl

global g_fuzz

const HEAD "import stdlib.sl
import str.sl
import law.sl
struct Point field x int field y int end
#sq [* | n:int] -> [* | n:int]
word sq dup * end
"

#write-file [*, name:str | text:str] -> [*]
word write-file
    let n nn t tn in
        n nn scratch-path path_dir mkdir_p ignore
        n nn t tn write-scratch 2drop
    end
end

#exe [* | name:str] -> [* | cmd]
word exe scratch-path cmd_new 60000 cmd_timeout end

#ok [*] -> [*]
word ok code 0 != if out+err ewrite_buf end code 0 assert= end

#program [* | text:str] -> [*]
word program HEAD 2swap str_cat "p.sl" 2swap write-file end

#compile [* | options:str] -> [*]
word compile let a n in scratch l2s-in a n args "p.sl" cmd_arg "--no-cache" cmd_arg run end end

#uses [*, text:str, out:str | uses:int] -> [*]
# The program prints out with and without its laws, which are used in so many
# places.
word uses
    let t tn o on k in
        t tn program
        "-p law=off -o off" compile ok
        "./off" exe run ok out o on assert-str=
        "-p law=show -o on" compile ok
        out+err "note[law-used]" count_of k assert=
        "./on" exe run ok out o on assert-str=
    end
end

#says [*, laws:str | message:str] -> [*]
# Compiling a program with the laws gives the message.
word says
    let t tn m mn in
        t tn "\nword main 0 end\n" str_cat program
        "--check" compile out+err m mn assert-contains
    end
end

#laws [* | options:str] -> [*]
# `l2 fuzz --laws` on the program.
word laws
    let a n in
        scratch g_fuzz "l2fuzz" _sup_tool dup strlen _sup_command
        "--laws" cmd_arg "p.sl" cmd_arg a n args "--compiler" cmd_arg compiler-path cmd_arg
        60000 cmd_timeout run
    end
end

suite "law"

test "a law is used in the program's own words"
    "law swap swap =>
law $x 0 + => $x
law dup * => sq
word main 1 2 swap swap puti puti 5 0 + puti let-free 4 dup * puti cr 0 end
word let-free 3 let a in a 0 + puti end end
" "215316\n" 4 uses
end

test "one law's right side may be another one's left"
    "law to_upper to_upper => to_upper
law 2 * => dup +
law twice => 2 *
#twice [* | n:int] -> [* | n:int]
word twice 2 * end
word main 4 twice puti \"ab\" to_upper to_upper to_upper puts 0 end
" "8AB\n" 5 uses
end

test "holes: a literal, a constant, an address, a local of one cell"
    "const K 7
const T \"abc\"
law $x $x - => 0
law $s:string 2drop =>
law $f:float drop =>
law $n:int 1 + => $n inc
law $x drop =>
word main
    3 let a in a a - puti a 1 - puti a drop end
    5 5 - puti 5 6 - puti K K - puti &sq &sq - puti 3 1 + puti
    \"x\" 2drop 2.5 drop K drop T 2drop
    \"yo\" let s:str in s s nip puti 2drop end
    2 for i in i i - puti end 9 let p in &p &p - puti end cr
    0
end
" "020-10042000\n" 11 uses
end

test "not across a branch, an end, a macro's tokens or a local's name"
    "import arr.sl
law swap swap =>
law dup * => sq
macro two (a) `$a swap` emit ;
word main
    1 2 swap 1 if swap end swap puti puti
    1 2 1 if swap else swap end swap puti puti
    1 2 begin swap 1 if break end again swap puti puti
    1 2 two 3 swap drop puti puti
    3 let sq in sq dup * puti end
    4 for sq in sq dup * puti end
    cr 0
end
" "1221212190149\n" 0 uses
end

test "not in a word the right side gets to"
    "law dup * => sq
law 5 + => five
law [* | n:int] neg neg => two
#five [* | n:int] -> [* | n:int]
word five 4 + 1 + helper end
#helper [* | n:int] -> [* | n:int]
word helper neg neg end
#two [* | n:int] -> [* | n:int]
word two 5 + -5 + end
word main 5 dup * puti 3 5 + puti 7 neg neg puti cr 0 end
" "2587\n" 4 uses
end

test "the right side's words are the ones that run"
    "global calls
law $x slow => $x fast
#slow [* | n:int] -> [* | n:int]
word slow calls @ 1 + calls! 2 * end
#fast [* | n:int] -> [* | n:int]
word fast 2 * end
word main 3 slow puti calls @ puti cr 0 end
" program
    "-p law=off -o off" compile ok "./off" exe run ok out "61\n" assert-str=
    "-o on" compile ok "./on" exe run ok out "60\n" assert-str=
end

test "in a file imported as a name, with a private word"
    "lib.sl" "import core.sl
import law.sl
law twice twice => __four
#twice [* | n:int] -> [* | n:int]
word twice 2 * end
#__four [* | n:int] -> [* | n:int]
word __four 4 * end
#eight [* | n:int] -> [* | n:int]
word eight twice twice twice end
" write-file
    "import ./lib.sl as lib
#twice [* | n:int] -> [* | n:int]
word twice 3 * end
word main 1 twice twice puti 1 lib.twice lib.twice puti 1 lib.eight puti cr 0 end
" "948\n" 2 uses
end

test "laws that never end are told and not used"
    "law swap over => over swap
law over swap => swap over
law $a $b + => $b $a +
law nip => swap drop
word main 1 2 swap over puti puti puti 3 4 + puti 1 2 nip puti cr 0 end
" program
    "-p law=show -o on" compile ok
    out+err "the law and `over swap => swap over` make each other's left side" assert-contains
    out+err "the law makes its own left side again: it would be used for ever in `main`" assert-contains
    out+err "note[law-used]" count_of 1 assert=
    "./on" exe run ok out "21272\n" assert-str=
end

test "every option of the compiler"
    "law swap swap =>
law $x 0 + => $x
word main 1 2 swap swap puti 0 + puti 3 let a in a 0 + puti end cr 0 end
" program
    "-O3 -o p" compile ok "./p" exe run ok out "213\n" assert-str=
    "--debug -o p" compile ok "./p" exe run ok out "213\n" assert-str=
    "--no-dce --check-rstack --Werror -o p" compile ok "./p" exe run ok out "213\n" assert-str=
    "-W all --check" compile ok out+err "warning-idiom" assert-not-contains
    "-p law=cost --check" compile ok out+err "laws: 2 places in 1 word" assert-contains
    "-p law=no --check" compile code 1 assert= out+err "-p law=show, -p law=cost or -p law=off" assert-contains
end

test-each "a law that is none"
    ( "law" "expected: law LEFT => RIGHT" )
    ( "law dup drop" "expected: law LEFT => RIGHT, on one line" )
    ( "law => dup" "the left side has no code" )
    ( "law dup => dup" "both sides are the same" )
    ( "law $$b drop =>" "`$$b`: a law has no holes for code" )
    ( "law $x! =>" "`$x!`: a hole of a law is a value of its own" )
    ( "law $x:foo drop =>" "`$x:foo`: a hole of a law is $x, or $x:int" )
    ( "law $x dup => $y" "`$y` is not in the left side" )
    ( "law if => dup" "`if`: a law is code without branches and blocks" )
    ( "word w law $x 0 + => $x 5 0 + end" "a law stands at the top level, not in the definition of 'w'" )
    ( "law if dup end =>" "`if`: a law is code without branches" )
    ( "law $x => 0" "the left side needs a word" )
    ( "law nosuch =>" "unknown word 'nosuch'" )
    ( "law dup => " "the left side leaves 2 cells, the right one 1" )
    ( "law [* | s:str dup =>" "the inputs `[` have no `]` on this line" )
    ( "law [* | n:int] swap drop => nip" "it takes more values than its inputs say" )
    says
end

test "code outside a word beside a law is told, not a fault of the compiler"
    "import taskgroup.sl\nimport format.sl\nlaw $x 0 + => $x\nformat Rec field name str8 end\nword f let n in n 0 + end end not-there alloc\nword main task-group end 0 end" program
    "--check" compile code 1 assert= out+err "unknown word 'not-there' outside a definition" assert-contains
    out+err "ct-memory-fault" assert-not-contains
end

test-each "a law nothing can test is not used"
    ( "law nk => drop\n#nk [* | list] -> [*]\nword nk drop end" "the comment of `nk` gives no kind for `list`. Write its inputs" )
    ( "law nk =>\nword nk drop end" "nobody knows what `nk` takes" )
    ( "law [* | l:int] nk =>\nword nk drop end" "Write what it leaves too: `law [* | s:str] -> [* | n:int] ...`" )
    ( "law @ => @ dup drop" "`addr` is a plain ptr" )
    ( "law [* | b:byte] 255 band =>" "warning[law-narrow]" )
    says
end

test "a trusted law is used all the same"
    "trusted-law @ drop => drop
trusted-law [* | b:byte] 255 band =>
word main 5 let p in &p @ drop end 65 255 band puti cr 0 end
" "65\n" 2 uses
end

test "l2 fuzz --laws: right and wrong ones"
    "law px drop => drop
#px [* | p:Point] -> [* | n:int]
word px Point.x@ end
law [* | p:Point] dup Point.x@ over Point.y@ + nip => dup Point.y@ swap Point.x@ +
law puts puts => 2drop puts
law [* | p:Point] 0 over swap Point.x! drop => drop
law twice half =>
#twice [* | n:int] -> [* | n:int]
word twice 2 * end
#half [* | n:int] -> [* | n:int]
word half 2 / end
law str_copy =>
law str_copy => str_copy str_copy
law to_upper str_copy => to_upper
law 1000 < => 1001 <
global calls
law count => count count
#count [* | n:int] -> [* | n:int]
word count 1 calls+! end
trusted-law @ drop => drop
trusted-law [* | b:byte] 255 band =>
trusted-law [* | b:byte] 127 band =>
law $x $s:string 2drop => $x
word main 1 throw end
" program
    "--runs 4000 --time 10 --seed 3" laws
    code 1 assert=
    out "PASS law px drop => drop" assert-contains
    out "PASS law [* | p:Point] dup Point.x@ over" assert-contains
    out "FAIL law puts puts => 2drop puts" assert-contains
    out "writes \"\\n\\n\"" assert-contains
    out "FAIL law [* | p:Point] 0 over swap" assert-contains
    out "FAIL law twice half =>" assert-contains
    out "is a part of the input" assert-contains
    out "the right side: leak: a block of " assert-contains
    out "PASS law to_upper str_copy => to_upper" assert-contains
    out "\n      1000 1000 <\n" assert-contains
    out "FAIL law count => count count" assert-contains
    out "global calls = 2" assert-contains
    out "SKIP law @ drop => drop" assert-contains
    out "PASS law [* | b:byte] 255 band =>" assert-contains
    out "FAIL law [* | b:byte] 127 band =>" assert-contains
    out "PASS law $x $s:string 2drop => $x" assert-contains
end

test "l2 fuzz --laws: none, or not tested"
    "word main 0 end" program "" laws code 2 assert= err "the program has no laws" assert-contains
    "law nk =>\nword nk drop end\nword main 0 end" program "" laws code 1 assert= out "not tested: nobody knows what `nk` takes" assert-contains
    # (the variants of core.sl for --check-memory=full have their comments)
    "law u8@ => u8@ dup drop\nlaw u8! => 2dup u8! u8!\nword main 0 end" program "" laws code 1 assert=
    out "not tested: `addr` is a plain ptr" count_of 2 assert=
end

test "l2 test tests a project's laws"
    "pj/project.sl" "import src/main.sl\n" write-file
    "pj/src/main.sl" "import stdlib.sl\nimport law.sl\nlaw abs abs => abs\nlaw abs => \nword main 0 end\n" write-file
    "pj/tests/a.sl" "import stdlib.sl\nword main 0 end\n" write-file
    "build/l2" root-path cmd_new "pj" scratch-path cmd_cwd "test" cmd_arg "--compiler" cmd_arg compiler-path cmd_arg 60000 cmd_timeout run
    code 1 assert=
    out "PASS law abs abs => abs" assert-contains
    out "FAIL law abs =>" assert-contains
    out "1 passed, 1 failed" assert-contains
end

test "str_laws.sl holds"
    root g_fuzz "l2fuzz" _sup_tool dup strlen _sup_command
    "--laws stdlib/str_laws.sl --runs 1500 --time 20" args "--compiler" cmd_arg compiler-path cmd_arg 120000 cmd_timeout run
    code 0 assert=
    out "PASS law" count_of 15 assert>
    out "FAIL" assert-not-contains
end
