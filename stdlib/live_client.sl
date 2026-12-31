# live_client - sends new definitions to a program built with --live, which
# takes them in while it runs (see live.sl)
#
#   pid "app.sl" 12 "word step 2 * end\n" live_send
#                         # reply reply_len 0: `live: replaced 'step'`
#
# The path is the file of the program's that the text is a part of (its
# private names and its imports are the text's), absolute; the line is the
# text's first in it, which errors are told by.  A path that starts with <
# ("<repl>") is no file: such a text is a part of the program's main file.
#
# `l2 live`, the REPL's :attach and lev's :live are made of these words.

import stdlib.sl
import core/linux.sl
import lang/short_circuit.sl

# The text sent to the program: a descriptor to read its answer from, to the
# end (a line `ok` or `error`, then what there is to say), or a negative
# errno (-ECONNREFUSED and -ENOENT: no such program runs).
[*, pid:int, path:ptr, path_len:int, line:int, text:ptr | text_len:int] -> [* | fd:any]
word live_connect
    112 alloc
    let pid path pn line text tn sa in
        pid path pn line text tn sa __live_connect
        sa 112 free
    end
end
must-use

[*, pid:int, path:ptr, path_len:int, line:int, text:ptr, text_len:int | sa:ptr] -> [* | fd:any]
word __live_connect
    0
    let pid path pn line text tn sa n in
        "XDG_RUNTIME_DIR" getenv not if 2drop -2 ret end
        dup 80 > if 2drop -36 ret end
        n!
        sa 2 + swap n memcpy 2drop
        sa AF_UNIX u16!
        sa 2 + n + "/l2-live-" memcpy 2drop
        sa 2 + n 9 + + pid __live_digits
        let e in
            AF_UNIX SOCK_STREAM O_CLOEXEC bor 0 syscall.socket
            let fd in
                fd 0 < if fd ret end
                fd sa e sa - 1 + syscall.connect
                dup 0 < if fd syscall.close drop ret end drop
                # (the request's first line, where the path was)
                sa "L2LIVE 1 " memcpy 2drop
                sa 9 + pn __live_digits dup ' ' u8! 1 +
                line __live_digits dup ' ' u8! 1 +
                tn __live_digits dup '\n' u8! 1 +
                fd sa rot sa - __live_put_all
                fd path pn __live_put_all and
                fd text tn __live_put_all and
                # (one that answers early, to refuse it, is still read)
                drop
                fd
            end
        end
    end
end

# The number written there, in decimal; the place after it.
[*, addr:ptr | n:int] -> [* | end:any]
word __live_digits
    let a n in
        n 9 > if a n 10 / __live_digits a! end
        a n 10 % '0' + u8!
        a 1 +
    end
end

[*, fd:any, addr:ptr | n:int] -> [* | ok:bool]
word __live_put_all
    let fd a n in
        while n 0 > do
            # (MSG_NOSIGNAL)
            fd a n 0x4000 0 0 syscall.sendto
            dup -4 == if drop continue end
            dup 0 <= if drop 0 ret end
            dup a+! n swap - n!
        end
    end
    1
end

# An answer read to its end taken apart (the reply is a part of it): status
# 0 when the definitions are in force, 1 when they were refused.
[*, answer:ptr | n:int] -> [*, reply:ptr, reply_len:int | status:int]
word live_answer
    let a n in
        n 3 >= and-if a 3 "ok\n" streq end if a 3 + n 3 - 0 ret end
        n 6 >= and-if a 6 "error\n" streq end if a 6 + n 6 - 1 ret end
        "live: the program ended before it answered\n" 1
    end
end

# The text sent and the answer waited for: status 0 when the definitions are
# in force, 1 when they were refused (the reply, a string of alloc's, says
# which or why), a negative errno when the program cannot be reached (the
# reply is empty).
[*, pid:int, path:ptr, path_len:int, line:int, text:ptr | text_len:int] -> [*, own reply:ptr|0, reply_len:int | status:any]
word live_send
    live_connect
    let fd in
        fd 0 < if 0 0 fd ret end
        4096 dup alloc 0
        let cap b n in
            begin
                n cap == if b cap cap 2 * realloc b! cap 2 * cap! end
                fd b n + cap n - syscall.read
                dup -4 == if drop continue end
                dup 0 <= if drop break end
                n+!
            again
            fd syscall.close drop
            b n live_answer
            let r rn status in
                # (a string of its own, as long as it says)
                rn if rn alloc dup r rn memcpy 2drop rn else 0 0 end
                b cap free
                status
            end
        end
    end
end
must-use
