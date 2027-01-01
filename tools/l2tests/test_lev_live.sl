# test_lev_live - results as you type (tools/lev/live_code.sl: gl, :live), on a
# pseudo-terminal.

import ./lev_screen.sl
import fmt.sl

const PROG "import stdlib.sl
import str.sl
import test.sl

[*, a:any, b:any | c:any] -> [* | n:int]
word add3 + + end

word seven 3 4 + end

word greet
    \"hello\" puts \"x\" puts
    \"bob\" 1.5 -3
end

word bad 0 @ end

word spin begin again end

test \"adds\"
    1 2 3 add3 7 assert=
end

test \"good [x]\" 1 1 assert= end

# 10 20 add3x
word main greet 2drop 2drop 4 end
"

[*, source:ptr, source_len:int, rows:int | cols:int] -> [*]
word opened
    let s sn rows cols in
        "p.sl" s sn write-scratch 2drop
        "p.sl" rows cols lev-start
        "p.sl" wait-screen
    end
end

test "a word's, a test's and an expression's result, and again as the text changes"
    PROG 34 100 opened
    "8Ggl" keys "word seven 3 4 + end  => 7" wait-screen
    # (typed: the old result until the pause, then the new one)
    "f4r9" keys "word seven 3 9 + end  => 12" wait-screen
    "11Ggl" keys "word greet  => \"bob\" 1.5 -3  prints hello ..." wait-screen
    "19Ggl" keys "=> expected: 7, actual: 6" wait-screen
    "f\"" keys "20G" keys "f7r6" keys "test \"adds\"  => passed" wait-screen
    "23Ggl" keys "assert= end  => passed" wait-screen
    # (main: under another name in the program built)
    "26Ggl" keys "4 end  => 4  prints hello ..." wait-screen
    # what is typed over its runs is undone at once
    "8GA 1 +" keys settle 400 sleep_ms " 2 +" keys "\e" keys "3 9 + end 1 + 2 +" wait-screen
    "u" keys "word seven 3 9 + end  => 12" wait-screen
    # the text above moves the marks
    "ggOone\e" keys "!! line 1: " wait-screen
    "u" keys "word seven 3 9 + end  => 12" wait-screen
    # nothing any more
    "word greet  => " wait-screen "8Ggl" keys "=> 12" wait-gone
    ":live list\r" keys "p.sl:10:1: \"bob\" 1.5 -3" wait-screen
    ":cclose\r:live off\r" keys "=>" wait-gone
    lev-quit
end

test "a test-each: all its rows passed, or the first that did not"
    "import test.sl\n\ntest-each \"twice\" ( 1 2 ) ( 3 5 ) ( 4 9 ) swap 2 * swap assert= end\n" 20 120 opened
    "3Ggl" keys "assert= end  => (3 5) expected: 5, actual: 6" wait-screen
    ":s/5/6/|s/9/8/\r" keys "assert= end  => passed" wait-screen
    lev-quit
end

test "an expression selected, one given, a word that takes values, two on a line"
    PROG 34 100 opened
    "25Gwv2egl" keys "# 10 20 add3x  => 10 20" wait-screen
    # (typed inside it; the line after it is not of it)
    "25G2wi5\eo# 77\e" keys "# 10 520 add3x  => 10 520" wait-screen
    "uu" keys "=> 10 20" wait-screen
    # one that takes values: the command line asks for them
    "6Ggl" keys ":live  add3" wait-screen
    "1 2 3\r" keys "word add3 + + end  => 6" wait-screen
    ":live 4 5 *\r" keys "word add3 + + end  => 6  => 20" wait-screen
    ":live 1 2 +\r:live + +\r" keys "takes " wait-screen
    ":live off\r1G" keys
    ":live \"a\" zork\r" keys "!! unknown word 'zork'" wait-screen
    # (one with an error does not stop the others)
    "8Ggl" keys "word seven 3 4 + end  => 7" wait-screen
    screen "!! unknown word 'zork'" assert-contains
    # its text gone: the mark too
    ":live off\r25Gwv2egl" keys "=> 10 20" wait-screen
    "25GD" keys "=>" wait-gone
    ":live list\r" keys "nothing is marked" wait-screen
    lev-quit
end

test "a fault, a run that does not end, the limits, a file that does not build"
    PROG 34 100 opened
    "15Ggl" keys "word bad 0 @ end  !! segmentation fault" wait-screen
    ":live limit 200 256\r" keys "live: 200 ms, 256 MB" wait-screen
    "17Ggl" keys "!! stopped after 200 ms" wait-screen
    ":live limit 2000\r:live 1000000000 alloc\r" keys "!! out of memory" wait-screen
    ":live off\r8Ggl" keys "=> 7" wait-screen
    # typing goes on while a run does not end
    ":live limit 60000\r17Ggl" keys settle
    "Goword more 1 end\e" keys "word more 1 end" wait-screen
    ":live off\r" keys settle
    "8Ggl" keys "word seven 3 4 + end  => 7" wait-screen
    "2GA zork\e" keys "!! " wait-screen
    ":q!\r" keys lev-quit
end

test "nothing runs unmarked, nothing is left, a session keeps no marks, another file written"
    "import stdlib.sl
import fs.sl
import ./lib.sl
word touch \"ran\" \"x\" file_write ignore end
word lib two end
" 30 100 opened
    "lib.sl" "word two 2 end\n" write-scratch 2drop
    "GoX\e:w\r" keys settle "u:w\r" keys settle
    "ran" scratch-path exists? assert-false
    "4Ggl" keys "=> done" wait-screen
    "ran" scratch-path exists? assert-true
    ":live off\r5Ggl" keys "word lib two end  => 2" wait-screen
    ":mksession\r" keys "session written" wait-screen
    "Session.sl" read-scratch "live" assert-not-contains
    # the file it imports, written: run again
    ":sp lib.sl\r" keys ":s/2/22/\r:w\r" keys "word lib two end  => 22" wait-screen
    ":q\r:e! \r" keys settle
    "5Go1\e" keys settle
    "u" keys "word lib two end  => 22" wait-screen
    ":e t.txt\rgl" keys "live: not an L2 file" wait-screen
    lev-quit
    "ls -A" sh out ".lev-" assert-not-contains
end

test "two windows on one file, a program that reads, a narrow screen, the file read again"
    "import stdlib.sl
import fs.sl

word seven 3 4 + end

word asks read_stdin ignore nip end

word main 0 end
" 24 80 opened
    "4Ggl" keys "word seven 3 4 + end  => 7" wait-screen
    # (what reads finds the end of its input, not the keys)
    "6Ggl" keys "nip end  => 0" wait-screen
    ":sp\r" keys settle
    screen "end  => 7" count_of 2 assert=
    "4Gf4r5" keys "3 5 + end  => 8" wait-screen
    screen "end  => 8" count_of 2 assert=
    # one window closed: the marks stay; the file read again too
    ":q\r:e!\r" keys "word seven 3 4 + end  => 7" wait-screen
    # the buffer gone, its marks with it
    ":e other.sl\r:bd! p.sl\r:live list\r" keys "nothing is marked" wait-screen
    lev-quit
end

test "a narrow screen"
    "import stdlib.sl\nword seven 3 4 + end\nword main 0 end\n" 8 24 opened
    "2Ggl" keys "seven 3 4 + end" wait-screen settle
    screen "main 0 end" assert-contains
    ":live 100 for 1 end\r" keys settle
    screen "main 0 end" assert-contains
    lev-quit
end

test "structs, enums, bits and variants by their types"
    "import stdlib.sl
import lang/enum.sl
import float.sl
enum Color red green blue end
bits Perm r w end
struct Vec field x f64 field y f32 end
variant Shape case dot case rect w:int v:Vec end
struct Thing field id u8 field name ptr field name_len int field q char* field sh Shape field v Vec end
[*] -> [* | t:Thing]
word thing Thing.size alloc as Thing let t:Thing in t Thing.size memzero 7 t.id! \"bob\" t.name_len! t.name! 0.5 t.v.x! 2 t.v.addr Shape.rect t.sh! t end end
word main 0 end
" 34 200 opened
    ":3\r:live Color.green 5 Perm.r Perm.w bor as Perm\r" keys "import float.sl  => Color.green 5 Perm.r|Perm.w" wait-screen
    ":1\r:live thing\r" keys
    "=> Thing(id: 7, name: \"bob\", name_len: 3, q: 0x0, sh: Shape.rect(w: 2, v: Vec(x: 0.5, y: 0.0)), v: Vec(x: 0.5, y: 0.0))" wait-screen
    ":2\r:live 0 as Thing 16 as Vec 2.0 \"abc\" Shape.dot\r" keys
    "=> Thing(nil) Vec(<cannot read 0x10>) 2.0 \"abc\" Shape.dot" wait-screen
    lev-quit
end

const WAITS "import stdlib.sl
import test.sl
import process.sl

[* | ms:any] -> [*]
word work let ms in while getpid process_cpu_ns ms 1000000 * < do end end end

word naps 500 sleep_ms 5 end

word waits begin 20 sleep_ms again end

@timeout 1000
test \"works\"
    300 work
end

test \"works too long\"
    300 work
end
"

test "what a run works counts, not what it waits, and a test's @timeout"
    WAITS 30 120 opened
    ":live limit 200 256\r" keys "live: 200 ms, 256 MB" wait-screen
    "8Ggl" keys "5 end  => 5" wait-screen
    "10Ggl" keys "!! it had not ended after 1000 ms, most of them spent waiting" wait-screen
    "13Ggl" keys "\"works\"  => passed" wait-screen
    "17Ggl" keys "past its time limit of 200 ms" wait-screen
    lev-quit
end

test "a slow compiler: a mark says that it still compiles"
    # (it goes on when the file `go` is there, once the mark was seen; after
    # two minutes in any case)
    "slow.sh" compiler-path "#!/bin/sh\ni=0\nuntil [ -e go ] || [ $i -ge 600 ]; do sleep 0.2; i=$((i+1)); done\nexec '%s' \"$@\"\n" sprintf write-scratch 2drop
    "chmod +x slow.sh" sh-ok
    "p.sl" PROG write-scratch 2drop
    "p.sl --compiler ./slow.sh" 34 100 lev-start "p.sl" wait-screen
    "8Ggl" keys "word seven 3 4 + end  .. still compiling ..." wait-screen
    "go" "" write-scratch 2drop
    "word seven 3 4 + end  => 7" wait-screen
    lev-quit
end
