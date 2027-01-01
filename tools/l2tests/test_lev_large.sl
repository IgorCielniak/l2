# test_lev_large - files of any size in lev (tools/lev/large.sl): sparse
# files larger than the memory, and small ones opened as large ones, which
# have to show and save the same as when they are opened as others.

import ./lev_screen.sl
import text.sl
import core/linux.sl

# What a script gives lev: files of so many bytes on are large ones, so many
# bytes of them are counted at once; :l2 anon shows the kilobytes of memory that
# are lev's own, cut makes a file shorter and overwrite changes its first bytes.
const INIT "large-reconsider
[*] -> [*]
word anon
    \"/proc/self/status\" file_read ignore let a n in
        a n \"RssAnon:\" index_of let i in a i + 8 + n i - 8 - dup 10 min nip \" anon\" write_buf write_buf end
    end
end
[*, name:ptr, name_len:int | size:int] -> [*]
word cut let n in 0 _fs_cpath ignore n syscall.truncate drop end end
[*, name:ptr | name_len:int] -> [*]
word overwrite O_WRONLY 0 open_file ignore let fd in fd \"NEW\" write_all ignore fd close ignore end end
"

global g_first                  # g_large_first for the next runs
global g_min                    # g_large_min
global g_kb                     # the most data memory lev may have (kilobytes, no init script then;
                                # 0: any)

# The editor run on the file with the keys; `out` is the screen.
[*, name:ptr, name_len:int, keys:ptr, keys_len:int, size:ptr | size_len:int] -> [*]
word large-run
    let na nn ka kn sa sn in
        "init.sl" 64 strbuf_new g_min @ strbuf_append_int " g_large_min! " strbuf_append
        g_first @ strbuf_append_int " g_large_first! " strbuf_append INIT strbuf_append strbuf_detach write-scratch 2drop
        "sh" cmd_new 120000 cmd_timeout cmd_tied "-c" cmd_arg
        64 strbuf_new g_kb @ if "ulimit -d " strbuf_append g_kb @ strbuf_append_int " && " strbuf_append end
        "exec \"$0\" \"$@\"" strbuf_append strbuf_detach cmd_arg
        g_lev_tool "lev" _sup_tool dup strlen cmd_arg
        "--screen" cmd_arg sa sn cmd_arg "-u" cmd_arg g_kb @ if "NONE" else "init.sl" end cmd_arg "--keys" cmd_arg ka kn cmd_arg na nn cmd_arg
        "L2_ROOT" root cmd_env "LEV_CLIPBOARD" "internal" cmd_env "XDG_STATE_HOME" "state" scratch-path cmd_env
        scratch cmd_cwd run ok
    end
end

# The file opened as a large one, whatever its size.
[*, name:ptr, name_len:int, keys:ptr, keys_len:int, size:ptr | size_len:int] -> [*]
word on-large 0 g_min! large-run end

# A sparse file of so many bytes: lines "first N" at its start, "middle N" in
# its middle and "last N" at its end.
[*, name:ptr, name_len:int | size:int] -> [*]
word sparse
    let na nn size in
        na nn "" write-scratch 2dup O_RDWR 0 open_file 0 assert=
        let pa pn fd in
            fd size syscall.ftruncate drop
            3 for i in
                64 strbuf_new
                1000 for k in
                    i 0 == if "first " elif i 1 == if "middle " else "last " end strbuf_append
                    k 1 + strbuf_append_int 10 strbuf_append_char
                end
                strbuf_detach let t tn in
                    fd i 0 == if 0 elif i 1 == if size 2 / else size tn - end 0 syscall.lseek drop
                    fd t tn write_all ignore t tn str_free
                end
            end
            fd close ignore pa pn str_free
        end
    end
end

const GB 1073741824

test "a file larger than the memory opens at once, with little memory"
    -1 g_min! 16777216 g_first! 0 g_kb!
    400000 g_kb!
    "huge" 60 GB * sparse
    "huge" "" "8x40" large-run
    out "   1 first 1\n" assert-contains out "1:1  Top" assert-contains
    # (the end at once: its lines were not counted)
    "huge" "G" "8x40" large-run
    out " ? last 1000\n huge" assert-contains out "?:1  Bot" assert-contains
    "huge" "G\x07" "8x60" large-run
    out "64424509440 bytes, at byte 644245" assert-contains
    "huge" "50%jj" "8x40" large-run
    out " ? middle 2\n" assert-contains out "?:1  49%" assert-contains
    "huge" "Ggg3j" "8x40" large-run out "4:1  Top" assert-contains
    "huge" "500G" "8x40" large-run out " 500 first 500\n" assert-contains
    # (keys that move, changes and undo)
    0 g_kb!
    "huge" "50%jjkkkw}{(b%Hzt\x06\x02\x04\x15dd5xu.ihello \x1bu\x12yiwpGk0Ofoo\x1b:l2 anon\r" "8x40" large-run
    out " anon" index_of let i in
        i 0 >= assert-true
        out drop i + 5 + 12 trim 32 split_char 0 strlist_get parse_int assert-true 60000 < assert-true
    end
end

test "a search goes through all of it, both ways, and Ctrl-G counts"
    -1 g_min! 16777216 g_first! 0 g_kb!
    400000 g_kb!
    "two" GB 4 / sparse
    "two" "/middle 7\r" "8x40" large-run out "?:1  50%" assert-contains
    "two" "/last 1000\r:=\r" "8x40" large-run out "3000" assert-contains
    "two" "G?first 999\r" "8x40" large-run out "999:1  0%" assert-contains
    "two" "?last 9\r" "8x40" large-run out "last 999" assert-contains out "search hit TOP" assert-contains
    "two" "/nothing\r" "8x40" large-run out "pattern not found: nothing" assert-contains
    "two" "G:2990\r" "8x40" large-run out "2990:1" assert-contains out "last 990\n" assert-contains
    # (once all was counted the numbers are the true ones)
    "two" ":3000\r" "8x40" large-run out "3000 last 1000\n" assert-contains out "3000:1  Bot" assert-contains
    0 g_kb!
end

test "a match and a character over the border of two parts"
    -1 g_min! 16777216 g_first! 0 g_kb!
    # (searches look at 64 KB, then 256 KB; the index has blocks of 256 KB)
    400000 strbuf_new
    while dup strbuf_len 65530 < do "x\n" strbuf_append end "needle żółć needle\n" strbuf_append
    while dup strbuf_len 262136 < do "x\n" strbuf_append end "nęędle one\ntwo\n" strbuf_append
    while dup strbuf_len 327672 < do "x\n" strbuf_append end "needles three\n" strbuf_append
    strbuf_detach let t tn in "border" t tn write-scratch 2drop t tn str_free end
    0 g_first!
    "border" "/needle ż\r" "6x40" on-large out "needle żółć needle\n" assert-contains out ":1  " assert-contains
    "border" "/nęędle\r" "6x40" on-large out "nęędle one\n" assert-contains
    "border" "/one\\ntwo\r" "6x40" on-large out ":8  " assert-contains
    "border" "/needles\r" "6x40" on-large out "needles three\n" assert-contains
    "border" "G?nęędle one\\n\r" "6x40" on-large out "nęędle one\n" assert-contains
    "border" "G?żółć\r" "6x40" on-large out ":8  " assert-contains
    16777216 g_first!
end

test "a line without an end shows as several, and does not take the memory"
    -1 g_min! 16777216 g_first! 0 g_kb!
    400000 g_kb!
    "one" 10 GB * sparse
    "one" "1001Gj" "6x40" large-run out "1001:byte " assert-contains
    # (a real one of 3 MB)
    0 g_kb!
    "long" "0123456789żó" 214000 str_repeat 2dup >r >r write-scratch 2drop r> r> str_free
    "long" "" "6x40" on-large out " 1 0123456789żó0123456789żó" assert-contains out "\n   23456789żó" assert-contains
    "long" "j" "6x40" on-large out "1:byte 65" assert-contains
    "long" "G$" "6x40" on-large out "1:byte 2995998" assert-contains
    "long" "$ix\x1b:w\r\x07" "6x60" on-large out "1 lines, 2996002 bytes" assert-contains
end

# The same keys on the text as a large file and as another: the same screen
# and the same file after.
[*, text:ptr, text_len:int, keys:ptr | keys_len:int] -> [*]
word both-ways
    let t tn k kn in
        "a.txt" t tn write-scratch 2drop 1 50 shl g_min! "a.txt" k kn "14x60" large-run out str_copy
        "a.txt" read-scratch
        "a.txt" t tn write-scratch 2drop "a.txt" k kn "14x60" on-large
        "a.txt" read-scratch
        let sa sn fa fn ga gn in
            out sa sn assert-str= ga gn fa fn assert-str=
            sa sn str_free fa fn str_free ga gn str_free
        end
    end
end

# Lines of several kinds.
[*] -> [*, text:ptr | len:int]
word some-text
    4096 strbuf_new
    120 for i in
        i 7 % 0 == if elif i 5 % 0 == if "    foo(bar, [1]) { \"quoted text\" }\ttab" strbuf_append
        elif i 11 % 0 == if "żółć日本 " strbuf_append i strbuf_append_int else "line " strbuf_append i strbuf_append_int " of the text, ab ab" strbuf_append end
        10 strbuf_append_char
    end
    strbuf_detach
end

test "moves: the same as in another file"
    -1 g_min! 16777216 g_first! 0 g_kb!
    some-text let t tn in
        t tn "5jwwbe}}{ge$%0f(%F(\x06\x02\x04\x15HML" both-ways
        t tn "30G5k40ggzt/ab\rnnNN#*:set nohls\r" both-ways
        t tn "33%" both-ways t tn "90%zz" both-ways t tn "Gk\x19\x19\x05" both-ways
        t tn "10Gma20G'a:marks\r" both-ways t tn "10G20G\x0f\x0f:jumps\r" both-ways
        t tn "8G?foo\r?^$\r:=\r" both-ways t tn ":sp\r20G\x17jG:vs\r5G" both-ways
        t tn ":set nonu list hls\r/ab\r" both-ways
        t tn str_free
    end
end

test "changes, ranges, undo and saving: the same as in another file"
    -1 g_min! 16777216 g_first! 0 g_kb!
    some-text let t tn in
        t tn "ddp5Gyyjp3xu\x12:w\r" both-ways
        t tn "6Gciwnew\x1bj.:5,20s/ab/AB/g\r:g/line 3/d\r:w\r" both-ways
        t tn "Gonew line\x1b:%s/e/E/g\r:w\rggdd:w\ruu:w\r" both-ways
        t tn "10Gvjjd12GVjjp15G\x16jjlly20GP:w\r" both-ways
        t tn ":10,20m0\r:30,32t$\r:5,40sort\r:50,60j\r:w\r" both-ways
        t tn "20Gyi(yaw}dap>>G\"_dgg:w\r" both-ways
        t tn "qaA!\x1bjq5@a:w\rx:e!\r" both-ways
        t tn str_free
    end
end

test "lines that end in CR LF: the same as in another file"
    -1 g_min! 16777216 g_first! 0 g_kb!
    some-text let t0 tn0 in t0 tn0 "\n" "\r\n" replace t0 tn0 str_free end
    let t tn in
        t tn "/ab$\rJ5GJJ:10,14j\rG{gewwbbe" both-ways
        t tn "8Gdiwyiwdawjdwp$x0A!\x1b:20,30j!\r" both-ways
        t tn "ohello\rworld\x1b\x04GONE\x1bdd\x12" both-ways
        t tn str_free
    end
end

test "parts of it go to other files; lines that end in CR LF stay so"
    -1 g_min! 16777216 g_first! 0 g_kb!
    "crlf" "one\r\ntwo\r\nthree\r\n" write-scratch 2drop
    "crlf" "" "6x40" on-large out "2 two\n" assert-contains out "crlf [dos]" assert-contains
    "crlf" "jA!\x1boand\x1byyGp:2,3w part\r:w\r" "6x60" on-large
    "crlf" read-scratch 2dup "one\r\ntwo!\r\nand\r\nthree\r\nand\r\n" assert-str= str_free
    "part" read-scratch 2dup "two!\r\nand" starts_with? assert-true str_free
    "crlf" "/two!$\r" "6x40" on-large out "2:1" assert-contains
    "crlf" "ggiX\x1b:w copy\r" "6x40" on-large
    "copy" read-scratch 2dup "Xone\r\ntwo!" starts_with? assert-true str_free
    "crlf" ":2,2w >> part\r" "6x40" on-large out "1L, 6B appended" assert-contains
end

test "saving keeps the file's mode and its holes, and says how much it wrote"
    -1 g_min! 16777216 g_first! 0 g_kb!
    "holes" 3 GB * sparse
    "holes" scratch-path 2dup 384 chmod ignore
    "holes" "ggOtop\x1b:w\r" "6x60" large-run out "B written" assert-contains out "3221225476" assert-contains
    2dup file_mode 0 assert= 511 band 384 assert=
    2dup file_size 0 assert= 3221225476 assert=
    2dup disk-blocks 2000 < assert-true
    str_free
    "holes" ":1002\r" "6x40" large-run out "1002" assert-contains
end

# The 512-byte blocks the file has on the disk.
[*, addr:ptr | len:int] -> [* | n:int]
word disk-blocks file_mode ignore drop _fs_stat_buf 64 + @ end

test "what needs the whole text says so and does nothing"
    -1 g_min! 16777216 g_first! 0 g_kb!
    "small" some-text 2dup >r >r write-scratch 2drop r> r> str_free
    "small" ":fmt\r" "6x60" on-large out "not in a large file: :fmt" assert-contains
    "small" "zfj" "6x60" on-large out "no folds in a large file" assert-contains
    -1 g_min!
    "big" 1 GB * sparse
    "big" ":%s/a/b/\r" "6x70" large-run out "too much at once in a large file: give a range" assert-contains
    "big" ":g/first/d\r" "6x70" large-run out "too much at once" assert-contains
    "big" ":sort\r" "6x70" large-run out "too much at once" assert-contains
    "big" "yG" "6x70" large-run out "too much at once (64 MB at most)" assert-contains
    "big" "dG" "6x70" large-run out "too much for a register" assert-contains
    "big" "vGJ" "6x70" large-run out "too much at once" assert-contains
    # (deleted without a register: any amount)
    "big" "3G\"_dG:w\r" "6x70" large-run out "2L, 16B written" assert-contains
    "big" read-scratch 2dup "first 1\nfirst 2\n" assert-str= str_free
end

test ":set largefile: from how many megabytes on, also in the init script"
    -1 g_min! 16777216 g_first! 0 g_kb!
    "small" some-text 2dup >r >r write-scratch 2drop r> r> str_free
    "small" ":set largefile?\r" "6x60" large-run out "largefile=64" assert-contains
    "small" "\x07" "6x60" large-run out "121 lines" assert-not-contains out "120 lines" assert-contains
    "mb" 3000000 sparse
    "mb" ":set lf=1\r\x07" "6x60" large-run out "3000000 bytes, at byte 0" assert-contains
    "mb" ":set lf=0\r:e\r\x07" "6x60" large-run out "bytes" assert-not-contains
    "mb" ":set lf=1\rx:set lf=0\r\x07" "6x60" large-run out "bytes" assert-contains
    "mb" ":set nocountlines\r:set cl?\r" "6x60" large-run out "nocountlines" assert-contains
end

test "the session has the places in a large file"
    -1 g_min! 16777216 g_first! 0 g_kb!
    "big" 1 GB * sparse
    "big" "50%jj:mks! s.sl\r" "8x40" large-run
    "big" ":source s.sl\r" "8x40" large-run out "middle 3" assert-contains
end

test "a file cut, longer or changed while it is open: said, and no crash"
    -1 g_min! 16777216 g_first! 0 g_kb!
    200000 strbuf_new while dup strbuf_len 199990 < do "some line\n" strbuf_append end strbuf_detach
    let t tn in
        "f" t tn write-scratch 2drop
        "f" "G:l2 \"f\" 100000 cut\r" "6x70" on-large
        out "10000 some line" assert-contains out "read again (it changed on disk)" assert-contains
        # (with changes: nothing is lost that is not lost already, and it is not written)
        "f" t tn write-scratch 2drop
        "f" "x:l2 \"f\" 100000 cut\rG:w!\r" "6x70" on-large out "not written: the file was cut" assert-contains
        "f" read-scratch 2dup nip 100000 assert= str_free
        "f" t tn write-scratch 2drop
        "f" "G:l2 \"f\" 0 cut\rggjj/some\r" "6x70" on-large out "pattern not found: some" assert-contains
        "f" t tn write-scratch 2drop
        "f" ":l2 \"f\" \"more\" file_append ignore\r" "6x70" on-large out "f changed on disk" assert-contains
        "f" ":l2 \"f\" \"more\" file_append ignore\r:e\rG" "6x70" on-large out "20000 more" assert-contains
        "f" t tn write-scratch 2drop
        "f" "x:l2 \"f\" overwrite\r:w\r" "6x70" on-large out "1 EWe line" assert-contains out "changed on disk since it was read" assert-contains
        "f" "x:l2 \"f\" overwrite\r:w!\r" "6x70" on-large out "written" assert-contains
        "f" read-scratch 2dup "EWe line\n" starts_with? assert-true str_free
        t tn str_free
    end
end

test "files too large to be read whole: :r refuses, :grep leaves them out"
    -1 g_min! 16777216 g_first! 0 g_kb!
    "huge" 60 GB * sparse
    "a.txt" "first 7\n" write-scratch 2drop
    "a.txt" ":r huge\r" "6x60" large-run out "too large to be read into a text: huge" assert-contains
    "a.txt" ":grep first huge a.txt\r" "8x60" large-run out "files over 1 GB, not searched: 1" assert-contains
end

test "* finds the next one at once in a large file"
    -1 g_min! 16777216 g_first! 0 g_kb!
    "a" "word one\nwordy sword\nthe word\nword\n" write-scratch 2drop
    "a" "*" "6x40" on-large out "3:5" assert-contains
    "a" "*nn" "6x40" on-large out "1:1" assert-contains
    "a" "#" "6x40" on-large out "4:1" assert-contains
end

test "a line taken from a file with CR LF has none in another file"
    -1 g_min! 16777216 g_first! 0 g_kb!
    "crlf" "one\r\ntwo\r\n" write-scratch 2drop "b.txt" "x\n" write-scratch 2drop
    "crlf" "Vjy:e b.txt\rp:w\r" "6x40" on-large
    "b.txt" read-scratch 2dup "x\none\ntwo\n" assert-str= str_free
end

test ":help large"
    -1 g_min! 16777216 g_first! 0 g_kb!
    "a" "x\n" write-scratch 2drop
    "a" ":help large\r" "20x90" large-run out "LARGE FILES" assert-contains
end
