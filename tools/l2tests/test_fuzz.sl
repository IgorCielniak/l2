# `l2 fuzz` in the compiler under test: bugs of every kind planted in small
# words are found within seconds and made as small as they get; what cannot
# be fuzzed is refused with what to write instead; --same, --save, --seed and
# the other options.
#
#   tools/l2tests/run.sh tools/l2tests/test_fuzz.sl

import ./support.sl

global g_fuzz           # the fuzzer this suite built, or 0

# Runs tools/l2fuzz.sl on that file, in the scratch directory: `WORD OPTIONS`.
[*, file:str | options:str] -> [*]
word fuzz-file
    let file:str a n in
        scratch g_fuzz "l2fuzz" _sup_tool dup strlen _sup_command
        file cmd_arg a n args "--compiler" cmd_arg compiler-path cmd_arg
        60000 cmd_timeout run
    end
end

[* | options:str] -> [*]
word fuzz "bugs.sl" 2swap fuzz-file end

# The run finds a failure, said so, and prints that call.
[*, options:str, what:str | call:str] -> [*]
word finds
    let o on w wn c cn in
        o on " --time 60" str_cat fuzz
        code 1 == if else o on " finds nothing:\n" str_cat out+err str_cat fail-test end
        out w wn assert-contains
        out "\n    " c cn str_cat "\n" str_cat assert-contains
    end
end

# The program with the planted bugs.
[*] -> [*]
word bugs
    "bugs.sl" "import stdlib.sl
import str.sl
import strbuf.sl
import hma.sl
import except.sl
import lang/enum.sl
import fs.sl
import dyn_arr.sl
import process.sl
struct Point field x i32 field y i32 field name ptr field name_len i64 end
enum Color red green blue end

[* | s:str] -> [*, port:int | ok:bool]
word port
    let a n in
        a n \":\" starts_with? not if 0 0 ret end
        a 1 + n 1 - parse_int not if 0 ret end
        dup 8080 == if 0 @ drop end 1
    end
end

[* | s:str] -> [* | b:int]
word last_plus let a n in n 3 > if a n + u8@ else 0 end end end

[*, buf:ptr | len:int] -> [*]
word fill let a n in n 9 == if a n + 0 u8! end end end

[* | s:str] -> [* | n:int]
word before let a n in n 4 == if a 1 - 65 u8! end n end end

[* | s:str] -> [* | n:int]
word heap_over let a n in n 1 + halloc let p in p a n memcpy 2drop n 7 == if p n 1 + + 1 u8! end p hfree n end end end

[* | n:int] -> [* | n:int]
word after_free let n in 16 halloc let p in p n ! n 42 == if p hfree p @ else p @ p hfree end end end end

[* | n:int] -> [* | n:int]
word effect dup 1000000007 == if &one-more call end end
# (by its address: the compiler does not see it)
[* | n:int] -> [*, n:int | n:int]
word one-more dup end

[* | n:int] -> [* | n:int]
word below dup 77 == if &less call drop 5 end end
[*, a:any | b:any] -> [*]
word less 2drop end

[* | n:int] -> [* | n:int]
word rstack dup 7 == if dup >r end end

[* | s:str] -> [* | n:int]
word hang let a n in 0 let i in while i n < do a i + u8@ '%' != if 1 i+! end end i end end end

[* | n:int] -> [* | n:int]
word slow dup 0 max for i in i 1000000 * for end end end

[* | c:Color] -> [* | n:int]
word quits Color.blue == if \"bad colour\" eputs 3 exit end 1 end

[* | p:Point] -> [* | n:int]
word deep let p:Point in p.x@ 100 > p.y@ -5 == and p.name_len@ 2 == and if 0 @ else p.x@ end end end

[* | n:int] -> [* | n:int]
word throws dup 0 < if \"negative\" throw_msg end end

[* | s:str] -> [* | n:int]
word leaks let a n in n 5 > if 10 halloc ignore end n end end

[* | s:str] -> [* | n:int]
word magic let a n in a n \"GET /\" starts_with? if a n \" HTTP/1.\" contains? if a n + 1 - u8@ '1' == if 0 @ drop end end end n end end

[* | float] -> [* | n:int]
word real dup dup f== if 0 else 0 @ end swap drop end

[* | s:str] -> [* | t:str]
word bad_text let a n in n 4 == if a n 5000 + else a n end end end

[* | fd:Fd] -> [* | n:int]
word from let fd in 64 halloc let b in fd b 64 read ignore let n in n 3 == if b u8@ 'a' > if 0 @ drop end end n end b hfree end end end

[* | s:str] -> [* | n:int]
word removes let a n in n 3 == if \"keep.txt\" unlink as int else 0 end end end

[* | s:str] -> [* | n:int]
word writes let a n in n 3 == if \"keep.txt\" \"gone\" file_write as int else 0 end end end

[* | s:str] -> [* | n:int]
word names let a n in n 3 == if 0 0 syscall.pivot_root else 0 end end end

[* | s:str] -> [* | n:int]
word starts let a n in n 3 == if \"rm keep.txt\" run_shell else 0 end end end

[* | s:str] -> [* | n:int]
word reads 2drop \"keep.txt\" file_read ignore nip end

[*, s:str | n:int] -> [* | m:ptr]
word fine nip + end

[*, a:int | b:int] -> [* | v:int] || [*]
word either let a b in a b > if a end end end

[* | p:ptr] -> [* | n:int]
word blind @ end

[*, n:int | fn:ptr(... -> ...)] -> [*]
word each_of 2drop end

[*, buf:any | n:int] -> [* | n:int]
word untyped nip end

[*, args ... | n:int] -> [*]
word varies drop end

word bare drop end

[* | n:int] -> [* | n:int]
word __hidden dup 7 == if 0 @ drop end end

[* | n:int] -> [*]
word room halloc hfree end

[* | s:str] -> [* | n:int]
word spaces let a n in 0 n for i in a i + u8@ ' ' == if 1 + end end end end

[* | s:str] -> [* | n:int]
word blanks let a n in 0 n for i in a i + u8@ dup ' ' == swap 9 == or if 1 + end end end end

[* | s:str] -> [* | n:int]
word spaces2 let a n in 0 n 0 > if n for i in a i + u8@ ' ' - 0 == if 1 + end end end end end

[*, p:Point | dx:int] -> [*]
word move let p:Point dx in dx p.x+! end end

[*, p:Point | dx:int] -> [*]
word move2 let p:Point dx in dx p.x+! dx 1000 > if 1 p.y+! end end end

[* | n:int] -> [* | n:int]
word five dup 5 == if \"five\" throw_msg end end

[* | n:int] -> [* | n:int]
word cinque dup 5 == if \"cinque\" throw_msg end end

[* | xs:List(int)] -> [* | int]
word list_end let xs:List(int) in 0 xs da_len 1 + for i in xs da_data i 8 * + @ + end end end

[* | xs:List(int)] -> [* | xs:List(int)]
word in_order da_sort end

[* | xs:List(int)] -> [* | xs:List(int)]
word nearly let xs:List(int) in xs da_sort xs! xs da_len 2 > if xs 1 99 da_set_at end xs end end

[* | l:List(str)] -> [* | c:int]
word texts let l in 0 l strlist_len 1 + for i in l i strlist_get nip + end end end

word main 0 end
" write-scratch 2drop
    "keep.txt" "kept" write-scratch 2drop
end

test "a compiler that is not there is said"
    bugs
    scratch g_fuzz "l2fuzz" _sup_tool dup strlen _sup_command
    "bugs.sl" cmd_arg "port --compiler /nowhere/l2s" args run
    code 2 assert= err "l2 fuzz: cannot run the compiler /nowhere/l2s: --compiler names it\n" assert-str=
end

test-each "finds a planted bug"
    ( "port" "\n  called from port at bugs.sl:18\n" "\":8080\" port" )
    ( "last_plus" "it reads 1 byte past the end of s" "\"aaaa\" edge_copy last_plus" )
    ( "fill" "it writes 1 byte past the end of buf" "\"aaaaaaaaa\" edge_copy fill" )
    ( "before" "before: writes just before the start of s\n" "\"aaaa\" before" )
    ( "heap_over" "heap_over: overrun: a write of 1 byte to a block of 8 bytes from halloc, at byte 8\n" "\"aaaaaaa\" heap_over" )
    ( "heap_over --fast" "heap_over: overrun: a block of 8 bytes from halloc written past its end, at byte 8\n" "\"aaaaaaa\" heap_over" )
    ( "after_free" "after_free: use after free: a read of 8 bytes from a block of 16 bytes from halloc, freed, at bytes 0 to 7\n" "42 after_free" )
    ( "effect" "effect: leaves 2 cells, and its effect says 1\n" "1000000007 effect" )
    ( "below" "below: takes 1 cell more than its inputs\n" "77 below" )
    ( "rstack" "rstack: leaves 1 cell on the return stack\n" "7 rstack" )
    ( "hang --limit 200" "hang: still runs after 200 ms\n  in " "\"%\" hang" )
    ( "quits" "quits: ends the program (exit 3)\n  bad colour\n" "Color.blue quits" )
    ( "throws --throws-fail" "throws: throws: negative\n" "-1 throws" )
    ( "leaks --leaks" "leaks: leak: a block of 10 bytes from halloc is not freed" "\"aaaaaa\" leaks" )
    ( "magic" "magic: segmentation fault" "\"GET / HTTP/1.1\" magic" )
    ( "real" "real: segmentation fault" "0x7ff8000000000000 real" )
    ( "real --seed 6409893" "real: segmentation fault" "0x7ff8000000000000 real" )
    ( "list_end" "it reads 1 byte past the end of xs" "[ 0 ] arr>da list_end" )
    ( "--same in_order nearly" "nearly: xs = [0, 99, 0]" "[ 0 0 0 ] arr>da nearly" )
    ( "texts" "texts: bad index: 0, but the list has 0 elements\n" "strlist_new texts" )
    ( "bad_text" "bad_text: leaves a text that cannot be read\n" "\"aaaa\" bad_text" )
    bugs finds
end

test "a struct is made smaller field by field"
    bugs "deep --time 60" fuzz
    code 1 assert=
    out "    Point.size alloc as Point let p in
        p 101 Point.x!
        p -5 Point.y!
        p \"aa\" let _s:str in p _s.ptr Point.name! p _s.len Point.name_len! end
        p deep
    end
" assert-contains
end

test "a run that takes too long, but ends"
    # (the input told is one that takes longer than the limit)
    bugs "slow --limit 300" fuzz
    code 1 assert=
    out "slow: still runs after 300 ms\n" assert-contains
end

test "a descriptor is a pipe"
    bugs "from" fuzz
    code 1 assert=
    out "aa\" vals_pipe from\n" assert-contains
end

test-each "nothing is found where nothing is" ( "fine" ) ( "either" ) ( "throws" ) ( "leaks" ) ( "reads" ) ( "spaces2" )
    let w wn in
        bugs w wn " --runs 2000 --time 20" str_cat fuzz
        code 0 assert=
        out w wn ": nothing found\n  2000 runs in " str_cat assert-contains
    end
end

# (the fuzzer uses that file too: its words are defined twice, and called by address)
test "a word of the library that the fuzzer needs itself"
    "stdlib/fs.sl" path_abs let file:str in
        file "file_size --runs 200 --time 20" fuzz-file
        file str_free
    end
    code 0 assert=
    out "file_size: nothing found" assert-contains
end

# The word is stopped before it does anything outside the process.
test-each "a word that would change files or start programs"
    ( "removes" "unlink" ) ( "writes" "open, for writing" ) ( "starts" "" ) ( "names" "number 155" )
    let w wn c cn in
        bugs w wn fuzz
        code 1 assert=
        out w wn ": makes a system call that is not allowed here: " str_cat c cn str_cat assert-contains
        "keep.txt" read-scratch "kept" assert-str=
    end
end

test "--allow-system"
    bugs "removes --allow-system --runs 2000 --time 20" fuzz
    code 0 assert=
    "keep.txt" scratch-path exists? assert-false
end

test-each "what cannot be fuzzed"
    ( "blind" "cannot make values for `p` of blind: it is a plain ptr, and nobody knows how many bytes are there. Write `p:str` for a text or a buffer with its length, a struct's name (`p:Point`)" )
    ( "untyped" "cannot make values for `buf` of untyped: it is a cell without a kind that is named as an address" )
    ( "each_of" "cannot make values for `fn` of each_of: it is a word to call. Write a word that takes the rest, gives a word of yours for `fn` and calls this one" )
    ( "varies" "`varies` takes no fixed number of values: [*, args ... | n:int] -> [*]" )
    ( "bare" "`bare` has no effect, so nothing tells what it takes: write `[* | s:str] -> [* | n:int]` (its types) above it" )
    ( "nowhere" "the program has no word `nowhere`" )
    ( "--same spaces move" "`spaces` takes str, and `move` takes Point, int: they must take the same" )
    ( "fine --range m=1..2" "--range: no input is named m" )
    ( "fine --time soon" "--time needs a number" )
    ( "fine more" "more is one word too many" )
    let w wn m mn in
        bugs w wn fuzz
        code 2 assert=
        err m mn assert-contains
    end
end

test "a private word"
    bugs "__hidden" fuzz
    code 1 assert=
    out "bugs.sl:__hidden: segmentation fault" assert-contains
    out "\n    7 " assert-contains
    "__hidden --save" fuzz
    code 2 assert=
    err "__hidden is private to its file, so a test cannot call it" assert-contains
end

test "more memory than there may be"
    bugs "room --memory 30" fuzz
    code 1 assert=
    out "room: ends the program (exit 1)\n  out of memory: " assert-contains
    out "--range NAME=0..1000 keeps a number small" assert-contains
    "room --range n=0..1000 --runs 2000 --time 20" fuzz
    code 0 assert=
end

test "--same"
    bugs "--same spaces spaces2 --runs 2000 --time 20" fuzz
    code 0 assert=
    out "spaces and spaces2: no difference found\n" assert-contains
    "--same spaces blanks" fuzz
    code 1 assert=
    out "blanks: does not do what spaces does\n" assert-contains
    out "\n    \"\\t\" blanks\n" assert-contains
    "--same move move2" fuzz
    code 1 assert=
    out "p.y = 0" assert-contains
    out "p.y = 1" assert-contains
    out "        p 1001 move2\n" assert-contains
    "--same five cinque" fuzz
    code 1 assert=
    out "five: throws five\n" assert-contains
    out "cinque: throws cinque\n" assert-contains
end

# A program whose words keep things in globals.
[*] -> [*]
word states
    "bugs.sl" "import stdlib.sl
import str.sl
import time.sl
import bufio.sl
import ./cells.sl as c
global hits
global last
global last_n
global cache
global when
global f
sized_global tab 64
struct Node field next ptr field v int end

[* | n:int] -> [* | n:int]
word one 1 hits+! 2 * end
[* | n:int] -> [* | n:int]
word two 2 hits+! dup + end
# (as one, but in the sixth call: each run starts from the same state)
[* | n:int] -> [* | n:int]
word late 1 hits+! hits @ 5 > if drop 0 else 2 * end end

[* | s:str] -> [* | n:int]
word keep
    let a n in
        a n str_copy last_n! last! n tab 16 + swap ! \"abc\" drop cache! &one f! monotonic_ns when!
        last @ u8@ drop n
    end
end
# The same with other addresses.
[* | s:str] -> [* | n:int]
word keep2
    let a n in
        monotonic_ns when! 100 halloc hfree 24 halloc drop
        &one f! \"abc\" drop cache! n 1 + halloc dup a n memcpy 2drop dup n + 0 u8! last! n last_n! n tab 16 + swap ! n
    end
end
[* | s:str] -> [* | n:int]
word keep_upper let a n in a n keep drop a n to_upper last_n! last! n end end
[* | s:str] -> [* | n:int]
word keep_place let a n in a n keep drop n tab 24 + swap ! n end end
[* | s:str] -> [* | n:int]
word keep_word let a n in a n keep drop &two f! n end end

[*, n:int | v:int] -> [* | v:int]
word chain let n v in n for i in Node.size halloc as Node let x:Node in cache @ x.next! i x.v! x cache! end end v end end
[*, n:int | v:int] -> [* | v:int]
word chain2 let n v in n for i in Node.size halloc as Node let x:Node in cache @ x.next! i 3 == if 9 else i end x.v! x cache! end end v end end

[* | n:int] -> [* | n:int]
word inner c.bump end
[* | n:int] -> [* | n:int]
word inner2 c.bump c.bump end
[* | n:int] -> [* | n:int]
word dice rand hits! end
[* | n:int] -> [* | n:int]
word dice2 rand drop rand hits! end
[* | n:int] -> [* | n:int]
word out1 bw_stdout \"ab\" bw_write drop end
[* | n:int] -> [* | n:int]
word out2 bw_stdout \"ac\" bw_write drop end
[* | n:int] -> [* | n:int]
word file1 \"/dev/null\" O_RDONLY 0 open_file ignore as int hits! end
word main 0 end
" write-scratch 2drop
    "cells.sl" "import core/core.sl\nimport lang/gvars.sl\nglobal __priv\nword bump 1 __priv+! end\n" write-scratch 2drop
end

test-each "--same compares the globals"
    ( "one two" "two: does not do what one does" "global hits = 1" "global hits = 2" )
    ( "keep keep_upper" "keep_upper: does not do what" "global last = an address in a block of 2 bytes, its byte 0 = 97" "its byte 0 = 65" )
    ( "keep keep_place" "keep_place: does not do what" "global tab, byte 24 = 0" "global tab, byte 24 = 1" )
    ( "keep keep_word" "keep_word: does not do what" "global f = the word one" "global f = the word two" )
    ( "chain chain2 --range n=0..5" "chain2: does not do what" "global cache = an address in a block of 16 bytes, its byte 8 = 3" "its byte 8 = 9" )
    ( "inner inner2" "inner2: does not do what" "global c.cells.sl:__priv = 1" "global c.cells.sl:__priv = 2" )
    ( "dice dice2" "dice2: does not do what" "global rand's state = " "global hits = " )
    ( "out1 out2" "out2: does not do what" "global bw_stdout's buffer, byte 48 = " "global bw_stdout's buffer, byte 48 = " )
    let w wn a an b bn c cn in
        states "--same " w wn str_cat " --runs 20000 --time 20" str_cat fuzz
        code 1 assert=
        out a an assert-contains out b bn assert-contains out c cn assert-contains
    end
end

test-each "--same: the globals are the same after both"
    ( "one late" "globals written and compared: `hits`" )
    ( "keep keep2" "globals written and compared: `last`, `last_n`, `cache`, `f`, `tab`" )
    ( "chain chain --range n=0..5" "globals written and compared: `cache`" )
    ( "dice dice" "globals written and compared: `hits`, `rand's state`" )
    ( "file1 file1" "globals written and compared: `hits`" )
    let w wn a an in
        states "--same " w wn str_cat " --runs 4000 --time 20" str_cat fuzz
        code 0 assert=
        out ": no difference found\n" assert-contains out a an assert-contains
        out "of the runs failed" assert-not-contains
    end
end

test "--same says which globals it left out"
    states "--same keep keep2 --runs 1000 --time 20" fuzz
    out "left out: `when` (not the same after two runs of the first word)\n" assert-contains
    states "--same one one --runs 1000 --time 20" fuzz
    out "left out" assert-not-contains
end

test "--seed repeats a run, --range and --max-text keep the values in"
    bugs "magic --seed 5" fuzz
    code 1 assert=
    out str_copy let a n in
        "magic --seed 5" fuzz
        # (all but the time it took)
        out a n let b bn c cn in
            b b bn " runs in " index_of c c cn " runs in " index_of assert-str=
        end
        a n " finds it again" assert-not-contains
    end
    "after_free --range n=43..1000 --runs 3000 --time 20" fuzz
    code 0 assert=
    "heap_over --max-text 6 --runs 3000 --time 20" fuzz
    code 0 assert=
end

test "--save writes a test that fails until the bug is gone"
    bugs "after_free --save" fuzz
    code 1 assert=
    "tests/fuzz_after_free.sl" read-scratch "# What `l2 fuzz` found: after_free: use after free: a read of 8 bytes from a block of 16 bytes from halloc, freed, at bytes 0 to 7
flags \"--check-memory=full\"

import test.sl
import lang/values.sl
import ../bugs.sl

test \"after_free: an input l2 fuzz found\"
    42 after_free drop
end

# (in place of the program's)
word main run-tests end
" assert-str=
    "after_free --save" fuzz
    "tests/fuzz_after_free_2.sl" scratch-path exists? assert-true
    scratch l2s-in "tests/fuzz_after_free.sl --no-cache -o t" args run
    code 0 assert=
    "t" scratch-path cmd_new 60000 cmd_timeout run
    code 1 assert=
    "bugs.sl" "import stdlib.sl\n[* | n:int] -> [* | n:int]\nword after_free 1 + end\nword main 0 end\n" write-scratch 2drop
    scratch l2s-in "tests/fuzz_after_free.sl --no-cache -o t" args run
    code 0 assert=
    "t" scratch-path cmd_new 60000 cmd_timeout run
    code 0 assert=
end

# ---------------------------------------------------------------------------
#  How the time grows (`l2 prof --grow`), and another program (`l2 compare`)
# ---------------------------------------------------------------------------

[*] -> [*]
word measured
    "grow.sl" "import stdlib.sl
import dyn_arr.sl
import arr.sl
import float.sl
import str.sl
import except.sl
[* | s:str] -> [* | n:int]
word spaces 0 let a n k in n for i in a i + u8@ ' ' == if 1 k+! end end k end end
# (the square only where the same letter comes again and again)
[* | s:str] -> [* | n:int]
word runs let a n in 0 n for i in i let j in while j n < and-if a j + u8@ 'q' == end do 1 + 1 j+! end end end end end
[* | s:str] -> [* | c:int]
word head let a n in n if a u8@ else 0 end end end
[* | n:int] -> [* | r:int]
word calls dup 2 < if ret end dup 1 - calls swap 2 - calls + end
[*, a:str | b:str] -> [* | n:int]
word pairs let a n b m in 0 n for i in m for j in a i + u8@ b j + u8@ == + end end end end
[* | b:bool] -> [* | r:int]
word no_size if 1 else 2 end end
[*, a:int | b:int] -> [* | r:int]
word divided dup 0 == if \"by nothing\" throw_msg end let a b in a b % 0 < if a b / 1 - else a b / end end end
[* | s:str] -> [*]
word said let a n in n for i in a i + 1 write_buf end end end
[*, x:float | y:float] -> [* | z:float]
word added f+ end
[* | s:str] -> [* | c:int]
word past let a n in a n + u8@ end end
[* | xs:List(int)] -> [* | xs:List(int)]
word ordered da_sort end
[* | xs:List(int)] -> [* | bool]
word twice? let xs:List(int) in xs da_len for i in i for k in xs i da_get xs k da_get == if 1 ret end end end 0 end end
[* | xs:Arr(float)] -> [* | float]
word summed let xs in 0.0 xs arr_len for i in xs i arr_get as float f+ end end end
[* | l:List(str)] -> [* | n:int]
word longest let l in 0 l strlist_len for i in l i strlist_get nip max end end end
word main 0 end
" write-scratch 2drop
end

test-each "how a word's time grows"
    ( "spaces" "spaces: linear, or n log n" )
    ( "runs" "runs: the square: twice the input takes four times as long" )
    ( "head" "head: the same for every size" )
    ( "calls" "calls: each one more takes 1." )
    ( "twice?" "twice?: the square" )
    ( "summed" "summed: linear, or n log n" )
    ( "longest" "longest: linear, or n log n" )
    ( "pairs" "`a` grows: linear, or n log n\n`b` grows: linear, or n log n\npairs: the square" )
    let w wn says sn in
        measured "grow.sl" "--grow " w wn str_cat fuzz-file
        code 0 assert=
        out says sn assert-contains
        out "times the one before" assert-contains
    end
end

test "what cannot be measured"
    measured "grow.sl" "--grow no_size" fuzz-file
    code 2 assert= err "nothing that `no_size` takes has a size" assert-contains
    "grow.sl" "--grow nowhere" fuzz-file
    code 2 assert= err "l2 prof: the program has no word `nowhere`" assert-contains
    "grow.sl" "--grow" fuzz-file
    code 2 assert= err "l2 prof: no WORD given" assert-contains
end

# `WORD OPTIONS` against the shell's command.
[*, options:str | command:str] -> [*]
word against
    let o on c cn in
        measured
        scratch g_fuzz "l2fuzz" _sup_tool dup strlen _sup_command
        "--program" cmd_arg "--compiler" cmd_arg compiler-path cmd_arg "grow.sl" cmd_arg o on args
        "--" cmd_arg "sh" cmd_arg "-c" cmd_arg c cn cmd_arg
        60000 cmd_timeout run
    end
end

test-each "another program does the same"
    ( "spaces" "tr -cd ' ' | wc -c" )
    ( "said --bytes" "cat" )
    ( "ordered --lines" "while read -r l; do echo $(printf '%s\n' $l | sort -n); done" )
    ( "longest --lines" "awk '{ m = 0; for (i = 1; i <= NF; i++) if (length($i) > m) m = length($i); print m }'" )
    ( "divided --range a=0..100000 --lines" "awk '{ if ($2 == 0) print \"error\"; else { q = int($1 / $2); if ($1 % $2 < 0) q = q - 1; print q } }'" )
    ( "divided --range a=0..1000 --range b=0..50" "read a; read b; test $b != 0 && echo $((a / b))" )
    let o on c cn in
        o on " --time 2" str_cat c cn against
        out ": no difference found\n" assert-contains
        code 0 assert=
    end
end

test-each "where they differ is told, made small"
    ( "spaces" "tr -cd ' ' | head -c 2 | wc -c" "\n    \"   \" spaces\n\n  the word:    3\n  the program: 2\n" )
    ( "added" "echo 1" "  the program: 1\n" )
    ( "divided --range a=0..1000 --range b=0..50" "read a; read b; echo $((a / (b + (b == 0))))" " 0 divided\n\n  the word:    throws by nothing\n  the program: " )
    ( "past" "echo 1" "past: segmentation fault in word past at " )
    let o on c cn what k in
        o on " --time 30" str_cat c cn against
        out what k assert-contains
        code 1 assert=
    end
end

test "the program has the input as an argument"
    measured
    scratch g_fuzz "l2fuzz" _sup_tool dup strlen _sup_command
    "--program --compiler" args compiler-path cmd_arg "grow.sl said --time 2 -- printf %s {s}" args 60000 cmd_timeout run
    out "said and printf %s {s}: no difference found" assert-contains
    code 0 assert=
end

test "a comparison that cannot be made"
    "spaces" "exit 3" against
    code 2 assert= out+err "the program fails with each input: exit status 3" assert-contains
    scratch g_fuzz "l2fuzz" _sup_tool dup strlen _sup_command
    "--program --compiler" args compiler-path cmd_arg "grow.sl spaces -- no-such-program" args run
    code 2 assert= err "there is no program `no-such-program`" assert-contains
    scratch g_fuzz "l2fuzz" _sup_tool dup strlen _sup_command
    "--program --compiler" args compiler-path cmd_arg "grow.sl spaces" args run
    code 2 assert= err "no program given" assert-contains
end
