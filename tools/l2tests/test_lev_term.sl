# test_lev_term - lev on a pseudo-terminal: the terminal given back however
# it ends, a check of the text that a later one ends, the memory that typing
# takes.  Each step waits for what the one before does (the screen, a file),
# not for a time.

import ./lev_screen.sl

test "a file written, the terminal given back"
    "t.txt" 20 60 lev-start "t.txt" wait-screen
    g_lev_vt @ vt_alt? 1 assert=
    "ihello from a terminal" keys "hello from a terminal" wait-screen
    "\e:wq\r" keys
    lev-end 0 assert= "\e[?1049l" assert-contains
    "t.txt" read-scratch "hello from a terminal\n" assert-str=
end

test "lev killed: the terminal is given back"
    # (by tui_guard's process, once lev is gone)
    "t.txt" 20 60 lev-start "t.txt" wait-screen
    ":l2 getpid 9 kill drop\r" keys
    lev-end 137 assert= "\e[?1049l" assert-contains
end

test "a fault and a runaway script are stopped, and lev goes on"
    # (l2s's eval library, where a script's code is the editor's)
    "t.txt" 20 60 lev-start "t.txt" wait-screen
    ":l2 0 @\r" keys "script: it faulted: SIGSEGV" wait-screen
    # (Ctrl-C is a key until the script runs: sent when its file is there)
    ":l2 \"runs\" \"\" file_write ignore begin again\r" keys "runs" wait-file
    "^C" ctl keys "stopped (Ctrl-C)" wait-screen
    "ihi\e:wq\r" keys
    lev-end 0 assert= str_free
    "t.txt" read-scratch "hi\n" assert-str=
end

test "a script's every and run-out: nothing waits for them, and they go with the script"
    "s.sl" "global n
100 q( 1 n+! n @ \"tick %d\" sprintf message ) every
\"slow\" q( \"sleep 0.5; echo out; exit 3\" q( let out:str code in out trim code \"<%s> %d;\" sprintf insert end ) run-out ) command
" write-scratch 2drop
    "t.txt" 20 60 lev-start "t.txt" wait-screen
    ":source s.sl\r" keys "tick 3" wait-screen
    ":slow\rityped \e" keys "typed" wait-screen "<out> 3;" wait-screen
    # (one that is on its way when the script goes is not heard of any more)
    "late.sl" "\"sleep 0.5; echo late\" q( let out:str code in out insert end ) run-out\n" write-scratch 2drop
    ":source late.sl\r:unload late.sl\r:unload s.sl\r" keys 900 sleep_ms
    ":l2 \"still \" n @ int>str str_cat message\r" keys "unknown word 'n'" wait-screen
    ":wq\r" keys lev-end 0 assert= str_free
    "t.txt" read-scratch "typed<out> 3; \n" assert-str=
end

# The recovery copy of t.txt (its first lines say where the file is).
[*] -> [*, text:ptr | text_len:int]
word recovered
    "cat state/lev/recover/*t.txt.lev" sh out
end

test "a crash, a hangup while a script runs without end: the changes are kept"
    "t.txt" "hi\n" write-scratch 2drop
    "t.txt" 20 60 lev-start "hi" wait-screen
    "ohi\e" keys "2 hi" wait-screen
    ":l2 0 g_script_depth! 0 @\r" keys
    lev-end 139 assert= "\e[?1049llev: crashed (SIGSEGV)\r\n  t.txt: its changes are in " assert-contains
    recovered "/t.txt\nhi\nhi\n" assert-ends-with
    "rm -r state" sh
    "t.txt" 20 60 lev-start "hi" wait-screen
    "ohi\e" keys "2 hi" wait-screen
    ":l2 \"runs\" \"\" file_write ignore begin again\r" keys "runs" wait-file
    g_lev_pid @ SIGHUP kill 0 assert=
    lev-end drop "\e[?1049l" assert-contains
    recovered "/t.txt\nhi\nhi\n" assert-ends-with
end

# Until the compiler's log is the text.
[*, text:ptr | text_len:int] -> [*]
word wait-log
    let a n in q( a n | "log" read-scratch a n streq ) "the log\n" a n str_cat wait-until end
end

test "a :w during the check of the text before ends that check"
    # (a compiler that never ends for a text with `slow` in it)
    "log" "" write-scratch 2drop
    "cc" "#!/bin/sh
grep -q slow $1 && slow=1
echo start ${1##*/} | sed 's/lev-[0-9]*/lev/' >> log
[ $slow ] && exec sleep 1000
echo '{\"severity\":\"warning\",\"code\":\"\",\"message\":\"quick\",\"path\":\"'$1'\",\"line\":1,\"column\":1,\"length\":1,\"notes\":[],\"helps\":[],\"fixes\":[]}'
echo done >> log
" write-scratch 0x1ed chmod ignore
    "a.sl" "word main 0 end\n" write-scratch 2drop
    "b.sl" "word main 0 end\n" write-scratch 2drop
    "a.sl --compiler ./cc" 20 60 lev-start "a.sl" wait-screen
    # (a.sl slow, then not: its second check begins at once)
    "O# slow\e:w\r" keys "start .lev-a.sl\n" wait-log
    "ccfast\e:w\r" keys "start .lev-a.sl\nstart .lev-a.sl\ndone\n" wait-log
    # (the warning, its place underlined)
    "0" keys "quick" wait-screen
    g_lev_vt @ 0 3 vt_cell vt_cell_attr VT_UNDERLINE band 0 assert!=
    # (slow again, b.sl written meanwhile, a.sl deleted: b.sl's turn)
    "cc# slow\e:w\r" keys "start .lev-a.sl\nstart .lev-a.sl\ndone\nstart .lev-a.sl\n" wait-log
    ":e b.sl\rO# b\e:w\r" keys "b.sl\" 2L" wait-screen
    ":bd a.sl\r" keys "start .lev-a.sl\nstart .lev-a.sl\ndone\nstart .lev-a.sl\nstart .lev-b.sl\ndone\n" wait-log
    # (the same text: no check; slow at the end)
    ":w\rcc# slow\e:w\r" keys
    "start .lev-a.sl\nstart .lev-a.sl\ndone\nstart .lev-a.sl\nstart .lev-b.sl\ndone\nstart .lev-b.sl\n" wait-log
    ":q\r" keys
    lev-end 0 assert= str_free
    # (no copy of a text left)
    "ls -A" sh out ".lev-" assert-not-contains
end

# The process's resident size without the pages of files, which come and go.
[* | pid:int] -> [* | kb:int]
word rss-kb
    "/proc/" rot int>s str_cat "/statm" str_cat file_read ignore 32 split_char let l:List(str) in l 1 strlist_get parse_int drop l 2 strlist_get parse_int drop - 4 * end
end

# The key sent n times, each once what the one before drew was read.
[*, key:ptr, key_len:int | n:int] -> [*]
word type-keys
    let ka kn n in n for ka kn keys 2000 lev-take drop end end
end

test "typing in a large L2 file keeps little more than the undo history"
    65536 strbuf_new "import stdlib.sl\n" strbuf_append
    900 for i in
        "\n#word" strbuf_append i strbuf_append_int " [* | n:int] -> [* | m:any]\n# A number, and some more of it, for the length of the text.\nword word"
        strbuf_append i strbuf_append_int "\n    dup 3 > if 1 + else 2 * end\nend\n" strbuf_append
    end
    "long.sl" rot strbuf_detach write-scratch 2drop
    "long.sl" 40 120 lev-start "word word0" wait-screen
    "7G4li" keys "INSERT" wait-screen
    "x" 150 type-keys settle
    g_lev_pid @ rss-kb
    "x" 600 type-keys settle
    # (a letter's undo is 160 bytes; the text is 120 KB)
    g_lev_pid @ rss-kb swap - 500 assert<
    "\e:wq\r" keys
    lev-end 0 assert= str_free
    "long.sl" read-scratch "x" 750 str_repeat assert-contains
end
