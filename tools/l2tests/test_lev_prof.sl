# test_lev_prof - what a run cost beside the text (tools/lev/profile.sl:
# :profile, :coverage, :heap), on a pseudo-terminal.

import ./lev_screen.sl

const PROG "import stdlib.sl

word hot
    let n in
        0
        n for i in
            i 7 % +
        end
    end
end

word cold
    dup 0 < if
        1 +
        2 *
    end
end

word unused
    1 +
end

word main
    40000000 hot cold drop
    \"done\" puts
    0
end
"

[*, source:ptr, source_len:int, rows:int | cols:int] -> [*]
word measured
    let s sn rows cols in
        "p.sl" s sn write-scratch 2drop
        "p.sl" rows cols lev-start
        "p.sl" wait-screen
    end
end

test "a profile: the hot line and word, the list, gone with the word's text, back with u, :profile off"
    PROG 44 110 measured
    ":profile\r" keys
    "profile: " wait-screen
    " in hot" wait-screen
    screen "word hot  word " assert-contains
    screen "▌ 7             i 7 % +  " assert-contains
    screen "word main  word 100.0% with its calls" assert-contains
    screen "done" assert-contains
    "l2prof.out" scratch-path exists? assert-false
    # another word's text changes, lines come before it
    "Oone\eGo#\e" keys
    "▌ 8             i 7 % +  " wait-screen
    "8G$a 1 +\e" keys "▌" wait-gone
    screen "word hot  word" assert-not-contains
    "u" keys "▌ 8             i 7 % +  " wait-screen
    # the list: Enter goes there
    "gg" keys ":profile list\r" keys "^Wj^Wj" ctl keys "/ hot\r\r" keys "4:1 " wait-screen
    # (the list is no file's: the program's text is not written over)
    "^Wj^Wj" ctl keys ":w! p.sl\r" keys "p.sl is open here" wait-screen
    ":wq!\r" keys "not a file's buffer" wait-screen
    "p.sl" read-scratch "word hot" assert-contains
    ":profile off\r" keys "▌" wait-gone
    ":profile list\r" keys "nothing measured" wait-screen
    lev-quit
end

test "coverage: the lines not run marked, the words on the list"
    PROG 44 110 measured
    # (no changes lost: written first)
    ":set nonu\r" keys
    ":%s/unused/unusual/\r:coverage\r" keys
    "lines ran (" wait-screen
    screen "✗         1 +" assert-contains
    screen "word cold  2 of 4 lines ran" assert-contains
    screen "word unusual  never ran" assert-contains
    screen "2 of 4 lines did not run  cold" assert-contains
    screen "never ran  unusual" assert-contains
    "l2cov.out" scratch-path exists? assert-false
    ":coverage off\r" keys "✗" wait-gone
    lev-quit
end

test "the heap: what each line allocated and did not free, the lists"
    "import stdlib.sl
import hma.sl

word keeps
    dup 100 halloc
    swap drop drop
    drop
end

word churns
    300 halloc hfree
end

word main
    3 for i in i keeps end
    20 for churns end
    0
end
" 44 120 measured
    ":heap leaks\r" keys "nothing measured: :heap runs the program" wait-screen
    ":heap\r" keys
    "heap: 6.1 KB in 23 blocks, " wait-screen
    screen "▌ 5     dup 100 halloc  4.8%  300 B in 3 blocks, 300 B in 3 never freed" assert-contains
    screen "word keeps  word 4.8%  300 B, 300 B never freed" assert-contains
    screen "▌11     300 halloc hfree  95.2%  5.8 KB in 20 blocks" assert-contains
    screen "95.2%  5.8 KB in 20 blocks  churns" assert-contains
    "l2heap.out" scratch-path exists? assert-false
    ":heap leaks\r" keys "never freed  keeps" wait-screen
    "blocks  churns" wait-gone
    ":heap off\r" keys "▌" wait-gone
    lev-quit
end

test "a file of tests, a library measured with the program before, a build error, no samples"
    "import test.sl
import ./lib.sl
test \"spins\"
    30000000 spin 0 assert>
end
" 40 110 measured
    "lib.sl" "word spin
    let n in
        0
        n for i in i 7 % + end
    end
end
" write-scratch 2drop
    ":profile\r" keys " in spin" wait-screen
    # (100.0%, less when the machine is busy)
    screen "test \"spins\"  test " assert-contains
    screen "% with its calls" assert-contains
    # (the library: the tests again)
    ":e lib.sl\r" keys "word spin  word " wait-screen
    ":%s/7/9/\r" keys "word spin  word " wait-gone
    ":profile\r" keys "profile: building" wait-screen
    "word spin  word " wait-screen
    screen "i 9 %" assert-contains
    # an error: what was measured before stays
    ":%s/9/zork/\r:profile\r" keys "the build failed: see the program's window" wait-screen
    ":e! q.sl\riimport stdlib.sl\rword main 0 end\e:w\r:profile\r" keys "profile: no samples" wait-screen
    ":e r.sl\r:profile\r" keys settle
    lev-quit
end

test "what the optimizer did at each line, the list, gone with the word's text, :optimizer off"
    "import stdlib.sl
[* | n:int] -> [* | r:int]
word sq let n in n n * end end
[*, a:ptr | n:int] -> [* | s:int]
word sum
    0 let a n s in
        n for i in a i 8 * + @ sq s + s! end
        n for i in a i 8 * + @ i 1 + / s + s! end
        s
    end
end
word main
    80 alloc let a in a 10 sum puti a 80 free end
    0
end
" 44 160 measured
    ":optimizer\r" keys "optimizer: " wait-screen
    "one round after the other: a division" wait-screen
    screen "copied in: sq; one round after the other: there is no instruction" assert-contains
    screen "a 10 sum puti a 80 free end  copied in: sum" assert-contains
    "8G$a 1 +\e" keys "a division" wait-gone
    "u" keys "a division" wait-screen
    ":optimizer list\r" keys "p.sl:7:1" wait-screen
    screen "(line 3)" assert-contains
    ":cclose\r:optimizer off\r" keys "copied in" wait-gone
    ":optimizer list\r" keys "no notes: " wait-screen
    ":%s/sq s/zork s/\r:optimizer\r" keys "optimizer: error" wait-screen
    lev-quit
end

test "a program that reads, one that runs on, a file that is none"
    "import stdlib.sl no-effects
import fs.sl
word spin
    0 100000000 for i in i 7 % + end drop
    \"spun\" \"\" file_write ignore
end
word main
    16 alloc let b in 0 b 16 syscall.read drop end
    begin spin again
end
" 40 110 measured
    # (a file of that name of one's own stays)
    "l2prof.out" "mine" write-scratch 2drop
    ":profile\r" keys "[info] built" wait-screen
    ":profile stop\r" keys "no samples" wait-screen
    ":profile\r" keys "[info] built" wait-screen settle
    "^Wji\r\e" ctl keys
    "spun" wait-file
    ":profile\r" keys "a program is measured already" wait-screen
    "^Wk" ctl keys ":profile stop\r" keys " in spin" wait-screen
    "l2prof.out" scratch-path exists? assert-true
    ":e t.txt\r:profile\r" keys "profile: not an L2 file" wait-screen
    ":profile stop\r" keys "no program is measured now" wait-screen
    # (its window closed while it runs)
    ":e lib.sl\riword a end\e:w\r" keys settle
    ":cclose\r:b p.sl\r:profile\r" keys "profile: building" wait-screen "[info] built" wait-screen
    "^Wj" ctl keys ":q!\r" keys settle
    ":profile stop\r" keys "no program is measured now" wait-screen
    lev-quit
end

test "git's signs in a long file: right while text is typed far apart, and after the pause"
    200000 strbuf_new 30000 for i in "line " strbuf_append i strbuf_append_int 10 strbuf_append_char end strbuf_detach
    let a n in "p.txt" a n write-scratch 2drop a n str_free end
    "git init -q . && git add p.txt" sh ok
    "p.txt" 20 80 lev-start
    " line 0" wait-screen
    "AX\e" keys "~    1 line 0X" wait-screen
    "25000G" keys "AY" keys "~25000 line 24999Y" wait-screen
    "\rnew\rmore" keys "+25001 new" wait-screen
    "+25002 more" wait-screen
    400 sleep_ms
    "\ezz" keys " 25003 line 25000" wait-screen
    screen "~25000 line 24999Y" assert-contains
    "kdd" keys "+25001 more" wait-screen
    # undone (all that was typed at once): the sign is gone after the pause
    "u" keys "+25002 more" wait-screen
    "u" keys " 25000 line 24999\n" wait-screen
    screen " 25001 line 25000\n" assert-contains
    lev-quit
end
