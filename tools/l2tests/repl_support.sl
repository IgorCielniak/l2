# What the suites that type sessions into the REPL share.

import ./tools_support.sl
import time.sl

#piped [*, input | input_len] -> [*]
# A REPL that reads the input from a pipe (its output is `out`).
word piped
    let s sn in l2s "--repl" cmd_arg s sn cmd_stdin "NO_COLOR" "1" cmd_env 120000 cmd_timeout run end
    code 0 assert=
end

#out-after [*, mark | mark_len] -> [*, addr | len]
# The output after the first such text in it.
word out-after
    let m mn in
        out
        let a n in
            a n m mn index_of let at in at 0 < if 0 0 else a at + mn + n at - mn - end end
        end
    end
end

global rand-state

#rand-of [* | n] -> [* | k]
# A number from 1 to n.
word rand-of rand-state @ 6364136223846793005 * 1442695040888963407 + dup rand-state! 33 shr swap % 1 + end

#rand-line [*] -> [*, addr | len]
# An input of a random session: a definition of one of a few names, code that
# uses them (or fails, when they are not there), a global written.
word rand-line
    6 rand-of 6 rand-of 9 rand-of
    let a b n in
        17 rand-of match
            [1] => "word w" a int>s str_cat " " str_cat n int>s str_cat " end" str_cat
            [2] => "word w" a int>s str_cat " w" str_cat b int>s str_cat " 1 + end" str_cat
            [3] => "word w" a int>s str_cat " 3 match [3] => " str_cat n int>s str_cat " [_] => 1 end end" str_cat
            [4] => "const w" a int>s str_cat " " str_cat n int>s str_cat
            [5] => "w" b int>s str_cat " g +!" str_cat
            [6] => "w" b int>s str_cat
            [7] => "&w" b int>s str_cat " h !" str_cat
            [8] => "h @ if h @ call end"
            [9] => n int>s " g @ + g !" str_cat
            [10] => "drop"
            [11] => "struct S field a" n int>s str_cat " int field b int end S.size" str_cat
            [12] => "macro w" a int>s str_cat " " str_cat n int>s str_cat " " str_cat n int>s str_cat " + ;" str_cat
            [13] => "import enum.sl"
            [14] => "enum E e" n int>s str_cat " f end E.f" str_cat
            [15] => "word rule list-new \"zz\" list-append list-new \"" n int>s str_cat "\" list-append ct-rewrite-add-grammar drop end compile-time rule" str_cat
            [16] => "zz"
            [_] => "word w" a int>s str_cat " nosuch end w" str_cat a int>s str_cat
        end
    end
end

# ---- On a terminal ----------------------------------------------------------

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

#pty-until [*, pty, text | text_len] -> [*]
# The output read until it has the text (20 s at most) and is quiet.
word pty-until
    let p a n in
        monotonic_ns 20000000000 +
        let deadline in
            while p pty-text a n index_of 0 < monotonic_ns deadline < and do p 100 pty-wait-quiet end
        end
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
                    a i @ + u8@
                    let c in
                        c 27 == if
                            i i @ 2 + !
                            while i @ n < if a i @ + u8@ dup 'A' >= over 'Z' <= and swap dup 'a' >= swap 'z' <= and or not else 0 end do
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
