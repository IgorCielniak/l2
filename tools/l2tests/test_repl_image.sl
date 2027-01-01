# The REPL's session in a file (selfhost/l2s_image.sl): :save, :open, l2s
# --repl FILE, and :build, which makes a program of it.
#
#   tools/l2tests/run.sh tools/l2tests/test_repl_image.sl

import ./tools_support.sl
import ./repl_support.sl

# A REPL in the scratch directory that reads the input from a pipe.
[*, input:ptr | input_len:int] -> [*]
word typed
    let s sn in
        scratch compiler-path _sup_command "--repl" cmd_arg s sn cmd_stdin "NO_COLOR" "1" cmd_env 120000 cmd_timeout run
    end
    code 0 assert=
end

# l2s --repl FILE, which reads the input from a pipe.
[*, file:ptr, file_len:int, input:ptr | input_len:int] -> [*]
word opened
    let f fn s sn in
        # (a session is opened with the options it was saved with: none)
        scratch compiler-path _sup_command "--repl" cmd_arg f fn cmd_arg s sn cmd_stdin "NO_COLOR" "1" cmd_env 120000 cmd_timeout run
    end
end

test "a session goes on where it was saved: words, values, the stack, imports, kinds"
    "import lang/gvars.sl
global g
global text
word sq dup * end
word twice sq 2 * end
5 g!
\"some text\" drop text!
import lang/enum.sl
enum C x y end
type Meter int
64 alloc dup 8 + 77 !
&twice 3 as Meter
:save s.l2i
99 g!
" typed
    out "[repl] saved to s.l2i (" assert-contains
    out " on the stack\n" assert-contains
    out "not in the file" index_of 0 < assert-true
    "s.l2i" "g @ puti cr
text @ 9 puts cr
drop swap 8 + @ puti cr
4 swap call puti cr
:words twice
C.y puti cr
word sq 1 end
4 twice puti cr
:save t.l2i
:show
" opened
    code 0 assert=
    out "[repl] the saved session goes on: " assert-contains
    out "l2> 5\nl2> some text\n\nl2> 77\nl2> 32\n" assert-contains
    out "l2> 1\nl2> l2> 2\n" assert-contains
    out "\nword twice sq 2 * end\nenum C x y end\ntype Meter int\nword sq 1 end\n" assert-contains
    "t.l2i" "word more sq end more puti cr
g @ puti cr
:reset
sq
:stack
:open s.l2i
g @ puti cr
4 sq puti cr
:reset
:stack
" opened
    out "l2> 1\nl2> 5\nl2> [repl] session reset" assert-contains
    out "l2> <empty stack>\nl2> [repl] the saved session goes on: " assert-contains
    out "l2> 5\nl2> 16\nl2> [repl] session reset — fresh VM and dictionary\nl2> <empty stack>\n" assert-contains
    err "unknown word 'sq'" assert-contains
end

@timeout 600000
test "random sessions saved and opened twice are those never interrupted"
    8 for seed in
        seed 1 + rand-state!
        "import lang/gvars.sl\nglobal g\nglobal h\n" str_copy "" str_copy "" str_copy
        let a an b bn c cn in
            20 for rand-line let l ln in a an l ln str_cat "\n" str_cat an! a! end end
            20 for rand-line let l ln in b bn l ln str_cat "\n" str_cat bn! b! end end
            20 for rand-line let l ln in c cn l ln str_cat "\n" str_cat cn! c! end end
            c cn "\"@@\" puts cr\n:stack\ng @ puti cr\nh @ 0 != puti cr\nw1 puti cr\nw2 puti cr\nw3 puti cr\nw4 puti cr\nw5 puti cr\nw6 puti cr\nzz puti cr\nh @ if h @ call puti cr end\nE.f puti cr\nS.size puti cr\nword w1 5 end\nw1 w2 + puti cr\n:stack\n:show\n:words w\n" str_cat cn! c!
            a an b bn str_cat c cn str_cat typed
            "@@\n" out-after str_copy
            let x xn in
                a an ":save a.l2i\n" str_cat typed
                "a.l2i" b bn ":save b.l2i\n" str_cat opened
                # (the second from a session that has something else)
                "word w1 77 end\n8 9\n:open b.l2i\n" c cn str_cat typed
                "@@\n" out-after
                let y yn in
                    xn 20 > assert-true
                    x xn y yn streq not if
                        "seed " seed 1 + int>s str_cat "\n--- in one\n" str_cat x xn str_cat "\n--- saved\n" str_cat y yn str_cat fail-test
                    end
                end
            end
        end
    end
end

# s.l2i as the file NAME, the byte at `at` changed (not at -1), its first n
# bytes (0: all).
[*, name:ptr, name_len:int, at:int | n:int] -> [*]
word changed
    let name name_len at n in
        "s.l2i" read-scratch str_copy
        let a len in
            at 0 >= if a at + dup u8@ 32 bxor u8! end
            name name_len a n if n else len end write-scratch 2drop
        end
    end
end

test "a damaged file is refused, and the session stays"
    "word sq dup * end\n:save s.l2i\n" typed
    "s.l2i" read-scratch
    let a len in
        a 0 >= assert-true
        40 for i in
            # (over the header, the pages and the tables after them)
            i 12 < if i 8 * 8 + elif i 30 < if i 2654435761 * len 4096 - % 4096 + else len 1 - i 30 - 40 * - end
            let at in "d.l2i" at 0 changed end
            "d.l2i" "" opened
            code 1 assert=
            err "d.l2i: " assert-contains
            out "goes on" index_of 0 < assert-true
        end
    end
    "d.l2i" "s.l2i" read-scratch "12345678" str_cat write-scratch 2drop
    "d.l2i" "" opened
    err "d.l2i: it is damaged (cut short, or longer than it was)\n" assert-contains
    # (its first cell: any file)
    "d.l2i" 3 0 changed
    "d.l2i" ":stack\n" opened
    out "d.l2i is no L2 source\n" assert-contains
    "d.l2i" -1 5000 changed
    "d.l2i" "" opened
    err "d.l2i: it is damaged (cut short" assert-contains
    code 1 assert=
    "7 8\n:open d.l2i\n:open nofile\n:load s.l2i\n:open\n:save\n:stack\n" typed
    out "[repl] cannot open d.l2i: it is damaged (cut short, or longer than it was)\nl2> [repl] cannot open nofile: No such file or directory\n" assert-contains
    out "[repl] s.l2i is a saved session: :open goes on with it\n" assert-contains
    out "[repl] usage: :open <file>\nl2> [repl] usage: :save <file>\nl2> <2> 7:int 8:int\n" assert-contains
end

test "another build of l2s, options beside the file, files that are something else"
    "word sq dup * end\n:save s.l2i\n" typed
    "l2s2" compiler-path file_read ignore "x" str_cat write-scratch
    let p pn in
        p pn 493 chmod ignore
        p pn cmd_new "--repl" cmd_arg "s.l2i" scratch-path cmd_arg "" cmd_stdin 60000 cmd_timeout run
    end
    code 1 assert=
    err "s.l2i: another build of l2s wrote it (only the same one can open it)\n" assert-contains
    scratch l2s-in "--repl" cmd_arg "-I" cmd_arg "x" cmd_arg "s.l2i" cmd_arg "" cmd_stdin 60000 cmd_timeout run
    code 1 assert=
    err "a saved session has the options it was saved with" assert-contains
    "notes.txt" "keep me\n" write-scratch 2drop
    ":save notes.txt\n:save x.sl\n:save no/such/dir\n:open notes.txt\n:build x.sl\n:build p nosuch\n:build\n" typed
    out "[repl] cannot save notes.txt: it is there already and is no saved session\nl2> [repl] cannot save x.sl: a name ending in .sl is a source's\nl2> [repl] cannot save no/such/dir: No such file or directory\nl2> [repl] cannot open notes.txt: it is no saved session\nl2> [repl] cannot build x.sl: a name ending in .sl is a source's\nl2> word 'nosuch' not found\nl2> [repl] usage: :build <file> [word]\n" assert-contains
    "notes.txt" read-scratch "keep me\n" assert-str=
    # (nothing half written stays)
    "ls" cmd_new scratch cmd_arg run
    out "s.l2i" assert-contains
    out ".tmp" index_of 0 < assert-true
end

test "what is not in the file: marks, open files, programs"
    "f.txt" "hello" write-scratch 2drop
    "f.txt" scratch-path
    let f fn in
        "import lang/gvars.sl
global fd
:mark m
\"" f fn str_cat "\\0\" drop 0 0 syscall.open dup puti cr fd!
word sleeper syscall.fork dup 0 == if drop 24 alloc let v in v \"/bin/sleep\\0\" drop ! v 8 + \"5\\0\" drop ! \"/bin/sleep\\0\" drop v envp syscall.execve drop 1 exit end end drop end
sleeper
word nap 16 alloc let t in t 8 + 300000000 ! t 0 syscall.nanosleep drop end end
nap
:save s.l2i
fd @ syscall.close drop
" str_cat typed
    end
    out "[repl] not in the file: the marks, 1 running program, open files: 3 (" assert-contains
    out "f.txt)\n" assert-contains
    "s.l2i" ":marks\nfd @ 16 alloc 5 syscall.read puti cr\n\"/dev/null\\0\" drop 0 0 syscall.open fd @ != puti cr\n:save s.l2i\n" opened
    out "[repl] the files it had open are closed: reading or writing them fails\nl2> [repl] no marks (:mark sets one)\nl2> -9\nl2> 1\n" assert-contains
end

test ":build makes a program that starts at a word, with its own arguments"
    "lib.sl" "word from-file 40 + end # NOTE-IN-FILE\n" write-scratch 2drop
    "import lang/gvars.sl
import lib.sl
global g
word main argc puti cr argc 1 > if argv 8 + @ dup strlen puts else \"none\" puts end g @ from-file puti cr 7 end
word other \"other\" puts dup puti cr end
word bad 0 @ end
:asm double { mov rax, [r12]
 add rax, rax
 mov [r12], rax } ;
word asm-word 21 double puti cr end
2 g!
\"TYPED-LINE\" 2drop # TYPED-COMMENT
# ONLY-A-COMMENT
word failed nosuch-FAILED end failed
5
:build prog
:build prog2 other
:build prog3 bad
:build prog4 asm-word
g @ puti cr
" typed
    out "[repl] built prog (" assert-contains
    out " MB): it starts at main\nl2> [repl] built prog2 (" assert-contains
    out "l2> 2\n" assert-contains
    "prog" scratch-path cmd_new "a b" cmd_arg "c" cmd_arg run
    out "3\na b\n42\n" assert-str=
    code 7 assert=
    "prog" scratch-path cmd_new run
    out "1\nnone\n42\n" assert-str=
    "prog2" scratch-path cmd_new run
    out "other\n5\n" assert-str=
    code 0 assert=
    "prog3" scratch-path cmd_new run
    code 1 assert=
    err "error[ct-memory-fault]" assert-contains
    "prog4" scratch-path cmd_new run
    out "42\n" assert-str=
    # (what was typed is not in it, nor where it was made; a definition's text is)
    "prog" read-scratch
    let a n in
        a n "ONLY-A-COMMENT" index_of 0 < assert-true
        a n "TYPED-COMMENT" index_of 0 < assert-true
        a n "from-file" index_of 0 > assert-true
        a n scratch index_of 0 < assert-true
        a n root index_of 0 < assert-true
        a n ":build prog" index_of 0 < assert-true
    end
    # (a word that is missing is told as it is built)
    "word a 1 if b end 0 end
word b 2 zork end
:build none a
word b 2 puti cr end
:build none a
" typed
    out "l2> [repl] cannot build none: b calls 'zork', which is not defined\n" assert-contains
    out "l2> [repl] built none (" assert-contains
    "none" scratch-path cmd_new run
    out "2\n" assert-str=
    # (damaged: refused)
    "prog" read-scratch str_copy
    let a n in
        a n + 5000 - dup u8@ 1 bxor u8!
        "prog" a n write-scratch 2drop
    end
    "prog" scratch-path cmd_new run
    code 1 assert=
    err "l2s: this program cannot start: it is damaged (its checksum is wrong)\n" assert-str=
end

test "getenv and argc read l2s's environment and arguments"
    "\"HOME\" getenv puti cr drop
argc puti cr
" typed
    out "l2> 1\nl2> 1\n" assert-contains
end

test "threads and locks in an opened session and in a program made of one"
    "import threads.sl
import lang/gvars.sl
global m
mutex_new m!
word work m @ mutex_lock 1 + m @ mutex_unlock end
word main &work 6 thread_spawn ignore thread_join puti cr 0 end
main drop
:save t.l2i
:build threaded
:open t.l2i
main drop
" typed
    out "l2> 7\nl2> [repl] saved to t.l2i (" assert-contains
    out "imports\nl2> 7\n" assert-contains
    err "" assert-str=
    "threaded" scratch-path cmd_new run
    out "7\n" assert-str=
    code 0 assert=
end

test "on a terminal: the lines typed in a saved session are its history again"
    "--repl" pty-start
    let p in
        p "word sq dup * end\r" pty-send
        p "7 sq\r" pty-send
        p ":save s.l2i\r" pty-send
        p "1 value on the stack\n" pty-until
        p pty-text "[repl] saved to s.l2i (" assert-contains
        p pty-end 0 assert=
    end
    "rm" cmd_new "-f" cmd_arg "build/repl_history" scratch-path cmd_arg run
    "--repl s.l2i" pty-start
    let p in
        p "1 value on the stack\n" pty-until
        p pty-text "[repl] the saved session goes on: 1 definition, 1 value on the stack\n" assert-contains
        # (Up twice: :save, the line before it)
        p "\e[A\e[A puti cr\r" pty-send
        p pty-text "\n49\n" assert-contains
        p "3 sq puti cr\r" pty-send
        p pty-text "\n9\n" assert-contains
        p pty-end 0 assert=
    end
end
