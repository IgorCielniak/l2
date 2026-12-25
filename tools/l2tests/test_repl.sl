# The REPL of the compiler under test (support.sl's compiler-path) on a
# terminal: line editing (the cursor keys, Backspace, Ctrl-A/E/U/W), the
# history (Up, and the file it is kept in), Tab completion (one candidate
# put in, several listed), Ctrl-C dropping a definition being typed,
# Ctrl-D ending the session, output without a newline kept before the next
# prompt.  The REPL runs on a pseudo-terminal this test
# opens (/dev/ptmx), in the scratch directory; a key is sent, then the
# output read until it has been quiet a while.
#
#   selfhost/l2s tools/l2tests/test_repl.sl -o build/l2tests/test_repl
#   build/l2tests/test_repl

import ./tools_support.sl
import time.sl

# A session: (at 0) the terminal's master side, 8 the REPL's pid, 16 its
# output so far (a strbuf).

#pty-wait-quiet [*, pty | quiet_ms] -> [*]
# The REPL's output read until none comes for quiet_ms (20 s at most).
word pty-wait-quiet
    8 alloc
    let p q pfd in
        monotonic_ns 20000000000 +
        let deadline in
            begin
                monotonic_ns deadline > if break end
                pfd p @ u32!
                pfd 4 + 1 u16!
                pfd 1 q 3 7 syscall
                dup 0 <= if drop break end
                drop
                4096 alloc
                let buf in
                    p @ buf 4096 3 0 syscall
                    dup 0 <= if drop buf 4096 free break end
                    let n in p 16 + @ buf n strbuf_append p 16 + swap ! end
                    buf 4096 free
                end
            again
        end
        pfd 8 free
    end
end

#pty-start [*, args | args_len] -> [* | pty]
# The compiler under test run with the arguments (split at spaces) on a
# new terminal, in the scratch directory, with NO_COLOR=1; its first
# prompt waited for.
word pty-start
    let a an in
        24 alloc
        let p in
            p 16 + 4096 strbuf_new !
            "/dev/ptmx" drop 0x102 0 3 2 syscall
            dup 0 < if "cannot open /dev/ptmx" fail-test end
            p swap !
            8 alloc
            let v in
                v 0 !
                p @ 0x40045431 v 3 16 syscall drop
                p @ 0x80045430 v 3 16 syscall drop
                "/dev/pts/" v u32@ int>s str_cat
                let sa sn in
                    # (the argument vector: the compiler, then the arguments)
                    a an ' ' split_char
                    let parts in
                        parts strlist_len 2 + 8 * alloc
                        let av in
                            av compiler-path drop !
                            0
                            with k in
                                parts strlist_len for
                                    parts parts strlist_len r@ - strlist_get
                                    let xa xn in
                                        xn if av k @ 1 + 8 * + xa xn str_copy drop ! k k @ 1 + ! end
                                    end
                                end
                                av k @ 1 + 8 * + 0 !
                            end
                            # (the environment: this one's, NO_COLOR=1 added)
                            0 envp
                            with n e in
                                while e @ n @ 8 * + @ do n n @ 1 + ! end
                                n @ 2 + 8 * alloc
                                let env in
                                    env e @ n @ 8 * memmove
                                    env n @ 8 * + "NO_COLOR=1" drop !
                                    env n @ 1 + 8 * + 0 !
                                    scratch str_copy drop
                                    let dir in
                                        0 57 syscall
                                        dup 0 == if
                                            drop
                                            0 112 syscall drop
                                            sa sn str_copy drop 2 0 3 2 syscall
                                            let s in
                                                s 0x540e 0 3 16 syscall drop
                                                s 0 2 33 syscall drop
                                                s 1 2 33 syscall drop
                                                s 2 2 33 syscall drop
                                            end
                                            dir 1 80 syscall drop
                                            av @ av env 3 59 syscall drop
                                            127 exit
                                        end
                                        p 8 + swap !
                                    end
                                end
                            end
                        end
                    end
                end
                v 8 free
            end
            p 1000 pty-wait-quiet
            p
        end
    end
end

#pty-send [*, pty, keys | keys_len] -> [*]
# The keys typed, then the output read until it has been quiet 400 ms.
word pty-send
    let p a n in
        p @ a n 3 1 syscall drop
        p 400 pty-wait-quiet
    end
end

#pty-key [*, pty | byte] -> [*]
# One key (a control character) typed.
word pty-key
    with p b in
        p @ b 1 pty-send
    end
end

#pty-text [* | pty] -> [*, addr | len]
# The output so far, without its escape sequences (ESC [ ... letter) and
# carriage returns.
word pty-text
    16 + @ dup strbuf_data swap strbuf_len
    let a n in
        n 1 + strbuf_new
        with sb in
            0
            with i in
                while i @ n < do
                    a i @ + c@
                    let c in
                        c 27 == if
                            i i @ 2 + !
                            while i @ n < if a i @ + c@ dup 'A' >= over 'Z' <= and swap dup 'a' >= swap 'z' <= and or not else 0 end do
                                i i @ 1 + !
                            end
                        else
                            c 13 != c 7 != and if sb @ c strbuf_append_char sb swap ! end
                        end
                    end
                    i i @ 1 + !
                end
            end
            sb @ dup strbuf_data swap strbuf_len
        end
    end
end

#pty-end [* | pty] -> [* | code]
# Ctrl-D typed, the REPL's end waited for: its exit code (-1: killed).
word pty-end
    let p in
        p 4 pty-key
        p 8 + @ monotonic_ns 20000000000 + _sup_wait
        dup 0x7f band 0 == if 8 shr 255 band else drop -1 end
        p @ 1 3 syscall drop
    end
end

test "editing a line and the history"
    "--repl" pty-start
    let p in
        p "2 3 +\r" pty-send
        # (Up twice brings back "2 3 +"; the 3 replaced by a 4)
        p "\e[A\e[D\e[D" pty-send
        p 127 pty-key
        p "4\r" pty-send
        p ":stack\r" pty-send
        p pty-text "<2> 5 6\n" assert-contains
        # (Ctrl-A goes to the start, Ctrl-E to the end, Ctrl-U deletes to
        # the start, Ctrl-W the word before the cursor)
        p "10 20" pty-send p 1 pty-key p "7 " pty-send p 5 pty-key p " +\r" pty-send
        p ":stack\r" pty-send
        p pty-text "<4> 5 6 7 30\n" assert-contains
        p "junk" pty-send p 21 pty-key p "1 2 junk" pty-send p 23 pty-key p "+\r" pty-send
        p ":stack\r" pty-send
        p pty-text "<5> 5 6 7 30 3\n" assert-contains
        p pty-end 0 assert=
    end
    "build/repl_history" scratch-path exists? assert-true
    "build/repl_history" read-scratch "2 3 +\n2 4 +\n:stack\n" assert-contains
end

test "output without a newline stays before the next prompt"
    # (`2 puti` leaves the cursor after the 2: the prompt's line editor
    # redraws its line from its start, so it first writes a line of spaces
    # (the terminal's width, 80 when it gives none) and a carriage return,
    # which wrap past the 2 to a line of their own)
    "--repl" pty-start
    let p in
        p "1 1 + puti\r" pty-send
        p 16 + @ dup strbuf_data swap strbuf_len
        "2" "                                                                                \r" str_cat
        assert-contains
        p "\"hi\" puts\r" pty-send
        p pty-text "hi\n" assert-contains
        p pty-end 0 assert=
    end
end

test "the stack after each line (:autostack)"
    "--repl" pty-start
    let p in
        p ":autostack\r" pty-send
        p pty-text "the stack after each line: on" assert-contains
        p "2 3\r" pty-send
        p pty-text "<2> 2 3\n" assert-contains
        p "word sq dup * end\r" pty-send
        p "+ sq\r" pty-send
        p pty-text "<1> 25\n" assert-contains
        p ":autostack off\r" pty-send
        p pty-text "the stack after each line: off" assert-contains
        p pty-end 0 assert=
    end
end

test "a let block over lines"
    "--repl" pty-start
    let p in
        p "3 4 let a b in\r" pty-send
        p "a b * puti\r" pty-send
        p "end\r" pty-send
        p pty-text "12" assert-contains
        p "word lsq let n in n n * end end 6 lsq puti\r" pty-send
        p pty-text "36" assert-contains
        p pty-end 0 assert=
    end
end

test "the history kept between sessions"
    "--repl" pty-start
    let p in
        p "40 2 +\r" pty-send
        p pty-end 0 assert=
    end
    "--repl" pty-start
    let p in
        p "\e[A\r" pty-send
        p ":stack\r" pty-send
        p pty-text "<1> 42\n" assert-contains
        p pty-end 0 assert=
    end
end

test "Tab completion"
    "--repl" pty-start
    let p in
        p "word zzalpha 1 end\r" pty-send
        p "word zzbeta 2 end\r" pty-send
        # (two candidates: listed; then one: put in, a space after it)
        p "zz\t" pty-send
        p pty-text "zzalpha  zzbeta" assert-contains
        p "b\t\r" pty-send
        p ":sta\t\r" pty-send
        p pty-text "<1> 2\n" assert-contains
        p pty-end 0 assert=
    end
end

test "Ctrl-C drops what is being typed"
    "--repl" pty-start
    let p in
        p "word half\r" pty-send
        p "  2 /\r" pty-send
        p 3 pty-key
        p "7\r" pty-send
        p ":stack\r" pty-send
        p pty-text "^C\n" assert-contains
        p pty-text "<1> 7\n" assert-contains
        p ":words half\r" pty-send
        p pty-text "no matching words" assert-contains
        p pty-end 0 assert=
    end
end

test "a line's code after its definitions, compile-time lines, '#' and :type and :effect"
    "--repl" pty-start
    let p in
        # (the code after a definition on its line runs, as a line of code)
        p "word sq dup * end 3 sq\r" pty-send
        p "word five 5 end five five +\r" pty-send
        p ":stack\r" pty-send
        p pty-text "<2> 9 10\n" assert-contains
        # (a compile-time line; :effect then shows the effect it declared)
        p "word decl \"sq\" 1 1 ct-definition-set-effect drop end\r" pty-send
        p "compile-time decl\r" pty-send
        p ":effect sq\r" pty-send
        p pty-text "1 in -> 1 out\n" assert-contains
        # ('#' and '"' are characters, not a comment or a string: the
        # definition ends on its line)
        p "word hash '#' '\"' + end\r" pty-send
        p "hash\r" pty-send
        p ":stack\r" pty-send
        p pty-text "<3> 9 10 69\n" assert-contains
        # (nor a # after an escaped quote in a string)
        p "word qq \"a\\\"#\" 2drop 1 end qq\r" pty-send
        p ":stack\r" pty-send
        p pty-text "<4> 9 10 69 1\n" assert-contains
        p ":type ct-definition-set-effect\r" pty-send
        p pty-text "ct-definition-set-effect  builtin\n" assert-contains
        p "extern long (*lp)(long a, const char *b)\r" pty-send
        p ":effect lp\r" pty-send
        p pty-text "[long a, const char *b] -> [long]  (C function)\n" assert-contains
        p ":type syscall\r" pty-send
        p pty-text "syscall  asm\n" assert-contains
        p pty-end 0 assert=
    end
end

test "an error at the input's own line; :doc and :effect of a built-in"
    "--repl" pty-start
    let p in
        # (a location, where the compiler gives one, is the input's line 1,
        # nothing put before it)
        p "7 drop\r" pty-send
        p "0 0 /\r" pty-send
        p pty-text "division by zero" assert-contains
        p pty-text "<repl>:2:" assert-not-contains
        p pty-text "<repl>:" contains? if p pty-text "<repl>:1:5" assert-contains end
        p ":doc ct-definition-set-effect\r" pty-send
        p pty-text "no documentation comment for 'ct-definition-set-effect'" assert-contains
        p ":effect ct-definition-set-effect\r" pty-send
        p pty-text "no effect comment for 'ct-definition-set-effect'" assert-contains
        p pty-end 0 assert=
    end
end

test "an error names no word the compiler made for the input's code"
    "--repl" pty-start
    let p in
        # (l2s runs a line's code as a word of its own, __l2s_top_N: not a
        # definition of the user's, nor a word of the compile-time stack)
        p "nosuchword 1 +\r" pty-send
        p "word hh nosuchword end immediate\r" pty-send
        p "hh\r" pty-send
        p "1 drop\r" pty-send
        p pty-text "unknown word 'nosuchword'" assert-contains
        p pty-text "__l2s_top_" assert-not-contains
        p pty-text "_repl_" assert-not-contains
        p pty-end 0 assert=
    end
end

test "immediate words at a line's top level run once, their strings as values"
    l2s "--repl" cmd_arg "word h \"a\" \"b\" string-append puts end immediate compile-only\nh\nh 7 puti cr\nimport enum.sl\nenum C x y end\nC.y puti cr\n" cmd_stdin run
    out "l2> l2> ab\nl2> ab\n7\nl2> l2> l2> 1\nl2> " assert-contains
    err "error" assert-not-contains
end

test "a body read later has its definition's token hook"
    "word hk dup token-lexeme \"zz\" string-equal? if drop \"literal\" 5 ct-op-emit 1 else drop 0 end end compile-only
word hk9 dup token-lexeme \"zz\" string-equal? if drop \"literal\" 9 ct-op-emit 1 else drop 0 end end compile-only
word on \"hk\" ct-parser-set-token-hook end compile-only
word on9 \"hk9\" ct-parser-set-token-hook end compile-only
word off ct-parser-clear-token-hook end compile-only
compile-time on
inline word f zz 1 + end
word g zz 2 + end
compile-time on9
f puti cr
g puti cr
inline word f9 zz f + end
compile-time off
f puti cr
f9 puti cr
"
    let s sn in l2s "--repl" cmd_arg s sn cmd_stdin run end
    err "error" assert-not-contains
    out "l2> 6\nl2> 7\nl2> l2> l2> 6\nl2> 15\nl2> " assert-contains
end

#proc-tree [* | pid] -> [* | n]
# The process and those below it, counted.
word proc-tree
    1
    let pid n in
        "/proc/" pid int>s str_cat "/task/" str_cat pid int>s str_cat "/children" str_cat file_read not if 2drop 1 ret end
        ' ' split_char
        let kids in
            kids strlist_len for i in
                kids i strlist_get parse_int if dup 0 > if proc-tree n + n! else drop end else drop end
            end
        end
        n
    end
end

test "a long session keeps no process for each input, and an error leaves the state before it"
    "--repl" pty-start
    let p in
        "word n0 0 end\r"
        20 for i in
            "word n" str_cat i 1 + int>s str_cat " n" str_cat i int>s str_cat " 1 + end\r" str_cat
        end
        let keys nkeys in p keys nkeys pty-send end
        p 8 + @ proc-tree 3 <= assert-true
        p "word n20 0 0 / end nosuchword\r" pty-send
        p "n20 1000 + puti cr\r" pty-send
        p pty-text "\n1020\n" assert-contains
        p "0 0 /\r" pty-send
        p "n19 2000 + puti cr\r" pty-send
        p pty-text "\n2019\n" assert-contains
        p 8 + @ proc-tree 3 <= assert-true
        p pty-end 0 assert=
    end
end

test "the stack has structs, enums, bits, variants, floats and texts by their kinds"
    "import enum.sl
import float.sl
enum Color red green 5 blue end
bits Perm r w x end
struct Vec field x f64 field y f32 end
variant Shape case dot case rect w:int c:Color v:Vec end
struct Thing field name ptr field name_len int field c Color field tags u8 3 field sh Shape field pay 5 end
Color.green 7 1.5 \"a\\n\" Perm.r Perm.x bor as Perm
:stack
2drop 2drop drop drop
Thing.size alloc as Thing dup Thing.size memzero
dup \"bob\" let t a n in t a Thing.name! t n Thing.name_len! end
2 Color.red Vec.size alloc as Vec dup 0.5 Vec.x! Shape.rect over swap Thing.sh!
:stack
drop 0 as Thing 16 as Vec 9 as Color
:stack
swap drop
:stack
word pick if Color.blue else Color.red end end
word picks dup pick swap not pick end
drop drop 1 picks 3
:stack
"
    let s sn in l2s "--repl" cmd_arg s sn cmd_stdin run end
    err "" assert-str=
    out "<6> Color.green 7 1.5 \"a\\n\" Perm.r|Perm.x\n" assert-contains
    out "<1> Thing(name: \"bob\", name_len: 3, c: Color.red, tags: [0, 0, 0], sh: Shape.rect(w: 2, c: Color.red, v: Vec(x: 0.5, y: 0.0)), pay: <5 bytes>)\n" assert-contains
    out "<3> Thing(nil) Vec(<cannot read 0x10>) Color(9)\n" assert-contains
    out "<2> Thing(nil) Color(9)\n" assert-contains
    out "<3> Color.blue Color.red 3\n" assert-contains
end
