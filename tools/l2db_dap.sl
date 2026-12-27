# l2db_dap - l2db for editors: the Debug Adapter Protocol (a part of tools/l2db.sl).
#
#   l2db --dap [L2]        requests come on stdin, answers and events go to stdout
#
# (microsoft.github.io/debug-adapter-protocol; VS Code, nvim-dap, dape and
# others speak it.)  L2 is the l2 command, which builds a FILE.sl to debug.
#
# launch takes: program (a FILE.sl, which is built first, a built program or a
# project's directory), args, cwd, env, buildArgs (options for the compiler),
# stopOnEntry, record (true: it can be gone back in from its start), noDebug,
# console: internalConsole (its output comes as events, its input is empty),
# integratedTerminal or externalTerminal (the client starts it in one).
# attach takes: pid, or core (a core file) and program; stopOnEntry.
#
# It is --control in another language: g_ctl is on, and while the program runs
# the requests are taken by dap-while in l2db.sl's ctl-while's place: some are
# answered at once, those that set breakpoints wait until the program is
# stopped for them (dap-later), the others are told that it runs.
#
# A frame's id is its thread's number * 256 and which of where's lines it is.
# What can be opened (a scope, a struct, a list) has a number in g_dap_refs;
# they are gone when the program goes on.  Breakpoints are kept here (Dbp),
# each with the number of l2db's own; how often one was come to, and the texts
# of log points, are seen to when l2db asks whether it stops there (dap-stops?).

import stdlib.sl
import json.sl
import encoding.sl
import ../libs/lsp.sl

# What a breakpoint is for
const DB_LINE 0
const DB_WORD 1
const DB_INSN 2
const DB_ERROR 3

struct Dbp
    field id 8
    field kind 8
    field num 8                 # l2db's number (0: there is no code for it)
    field at 8                  # the file, the word, the address or the filter (a string)
    field atn 8
    field line 8                # the line asked for
    field cond 8                # its condition, how many hits, its text (strings; 0 bytes: none)
    field condn 8
    field hit 8
    field hitn 8
    field log 8
    field logn 8
    field hits 8                # how often it was come to
    field seen 8                # g_moves when it was last asked, and what was said
    field stops 8
    field kept 8                # (while the client's list is gone through)
end

# What can be opened, and its two cells
const DV_LOCALS 1
const DV_DSTACK 2
const DV_RSTACK 3
const DV_REGS 4
const DV_STRUCT 5               # its address, its type
const DV_ARRAY 6

const DREF_CELLS 6              # the kind, the two cells, the frame's id, and its name as
                                # an expression (a string; 0 bytes: none)

const DAP_REGS "rip rsp rbp rax rbx rcx rdx rsi rdi r8 r9 r10 r11 r12 r13"

global g_dap                    # it is on
global g_dap_seq                # the last message's number
global g_dap_l2                 # the l2 command
global g_dap_l2n
global g_dap_held               # messages read and not yet looked at (a dyn_arr of nodes)
global g_dap_wait               # requests that wait for the program to stop
global g_dap_launch             # the launch or attach request (kept)
global g_dap_attach             # it is attach
global g_dap_quiet              # noDebug: no breakpoints
global g_dap_line0              # the client counts lines (columns) from 0
global g_dap_col0
global g_dap_terms              # it can start the program in a terminal
global g_dap_term               # so it is
global g_dap_bps                # Dbp records
global g_dap_last               # the last one's id
global g_dap_refs
global g_dap_tid                # the thread that stopped, and g_hide there
global g_dap_hide
global g_dap_exc                # what stopped it: a Dbp of errors, 1: a signal, 0: no error
global g_dap_fds                # the ends of the pipes its output comes from (2 cells),
global g_dap_ends               # those it writes to,
global g_dap_part               # and a character begun at the end of what came (2 strbufs)
global g_dap_from               # the program debugged is known: launch and attach come once
global g_dap_bad                # g_moves when a condition was last said to have no value
global g_dap_recs               # stepBack is offered

# ---------------------------------------------------------------------------
#  Messages
# ---------------------------------------------------------------------------

#dap-text [*, addr | len] -> [* | node]
# A string for JSON: bytes that are no UTF-8 become U+FFFD.
word dap-text
    let a n in
        a n utf8_valid? if a n json_new_str ret end
        n 16 + strbuf_new 8 alloc
        let sb b in
            while n do
                a n utf8_decode let c k in
                    sb b b c utf8_encode strbuf_append sb!
                    a k + a! n k - n!
                end
            end
            b 8 free
            sb strbuf_str json_new_str sb strbuf_free
        end
    end
end

#j-str [*, object, key, key_len, addr | len] -> [* | object]
word j-str let o k kn a n in o k kn a n dap-text json_set end end

#j-int [*, object, key, key_len | x] -> [* | object]
word j-int json_new_int json_set end

#j-bool [*, object, key, key_len | flag] -> [* | object]
word j-bool json_new_bool json_set end

#j-sb [*, object, key, key_len | sb] -> [* | object]
# The strbuf's text (freed).
word j-sb let sb in sb strbuf_str j-str sb strbuf_free end end

#dap-send [* | node] -> [*]
# A message with its number, written.
word dap-send
    1 g_dap_seq+!
    "seq" g_dap_seq @ j-int lsp_frame
    let a n in
        g_out @ a n write_all a n str_free
        n != if ctl-gone end
    end
end

#dap-event [*, body, name | name_len] -> [*]
# body: a node, or 0.
word dap-event
    let body a n in
        json_new_object "type" "event" j-str "event" a n j-str
        body if "body" body json_set end
        dap-send
    end
end

#dap-answer [*, request | success] -> [* | node]
word dap-answer
    let m ok in
        json_new_object "type" "response" j-str
        "request_seq" m "seq" json_get json_int j-int
        "success" ok j-bool
        "command" m "command" json_get json_str j-str
    end
end

#dap-reply [*, request | body] -> [*]
# It was done; body: a node, or 0.
word dap-reply
    let m body in
        m 1 dap-answer body if "body" body json_set end dap-send
    end
end

#dap-reply-list [*, list, request, name | name_len] -> [*]
# The answer is a list of that name.
word dap-reply-list let l m a n in m json_new_object a n l json_set dap-reply end end

#dap-fail [*, request, addr | len] -> [*]
# It was not: why.
word dap-fail
    trim
    let m a n in
        # (a name in braces is a variable's in format)
        m 0 dap-answer "message" a n j-str
        "body" json_new_object "error" json_new_object
        "id" 1 j-int "format" a n "{" contains? if "{text}" else a n end j-str
        "variables" json_new_object "text" a n j-str json_set
        # (what is asked for all the time, by the mouse's way, says nothing in a window)
        "showUser" "launch attach stepBack reverseContinue setVariable setExpression" m "command" json_get json_str word-index 0 >= j-bool
        json_set json_set dap-send
    end
end

#dap-said [* | request] -> [*]
# It failed with what l2db said.
word dap-said g_text @ strbuf_str dup 0 == if 2drop "it cannot be done" end dap-fail end

#dap-arg [*, request, name | name_len] -> [* | node]
# An argument, or 0.
word dap-arg let m a n in m "arguments" json_get dup if a n json_get end end end

#dap-conf [*, name | name_len] -> [* | node]
# An argument of launch or attach, or 0.
word dap-conf let a n in g_dap_launch @ a n dap-arg end end

#dap-console [*, addr | len] -> [*]
# A text for the client's console, from l2db.
word dap-console "console" dap-out end

#dap-console-line [*, addr | len] -> [*]
# The same, with a newline.
word dap-console-line "\n" str_cat 2dup dap-console str_free end

#dap-out [*, addr, len, category | category_len] -> [*]
word dap-out
    let a n ca cn in
        n 0 == if ret end
        json_new_object "category" ca cn j-str "output" a n j-str "output" dap-event
    end
end

#dap-tell [*] -> [*]
# What l2db said, for the console.
word dap-tell g_text @ strbuf_str dap-console g_text @ strbuf_reset drop end

#dap-take [*] -> [* | node]
# The next whole message of the input read, or 0.
word dap-take
    begin
        g_inbuf @ strbuf_str
        let a n in
            a n lsp_frame_find
            let start size in
                start 0 < if 0 ret end
                size 0 max size!
                start size + n > if 0 ret end
                a start + size json_parse
                g_inbuf @ a start size + + n start size + - str_copy
                let node sb ra rn in
                    sb strbuf_reset ra rn strbuf_append g_inbuf! ra rn str_free
                    node if node ret end
                end
            end
        end
        "l2db: a message that is no JSON was left out\n" dap-console
    again
end

#dap-next [*] -> [* | node]
# The next message, or 0: none has come whole yet.
word dap-next
    g_dap_held @ da_len if g_dap_held @ 0 da_remove nip ret end
    dap-take
end

#dap-is? [*, node, command | command_len] -> [* | flag]
word dap-is? let m a n in m "command" json_get json_str a n streq end end

# ---------------------------------------------------------------------------
#  What the program writes
# ---------------------------------------------------------------------------

#dap-pipes [*] -> [*]
# New pipes for its output.
word dap-pipes
    2 for k in
        open_pipe let r w in
            r F_SETFL O_NONBLOCK syscall.fcntl drop r cloexec
            g_dap_fds @ k 8 * + r ! g_dap_ends @ k 8 * + w !
            g_poll @ r POLLIN k 4 + poller_add ignore
        end
    end
end

#dap-child [*] -> [*]
# The process that is to be the program has them as its output; its input
# is empty.
word dap-child
    "/dev/null" O_RDONLY 0 open_file dup 0 syscall.dup2 drop 2 > drop
    2 for k in
        g_dap_ends @ k 8 * + @ let w in w k 1 + syscall.dup2 drop w 2 > if w close ignore end end
    end
end

#dap-parent [*] -> [*]
# It has them: l2db reads only.
word dap-parent
    2 for k in g_dap_ends @ k 8 * + let p in p @ if p @ close ignore p 0 ! end end end
end

#dap-whole [*, addr | len] -> [* | n]
# How many of the bytes are whole characters: one begun at the end is not.
word dap-whole
    let a n in
        n 3 min for i in
            a n + i - 1 - c@
            let c in
                c 128 < if n ret end
                c 0xc0 >= if
                    c 0xe0 < if 2 elif c 0xf0 < if 3 else 4 end i 1 + > if n i - 1 - else n end ret
                end
            end
        end
        n
    end
end

#dap-output [* | k] -> [*]
# What came from its stdout (0) or stderr (1).
word dap-output
    g_dap_fds @ over 8 * + @ g_dap_part @ 2 pick 8 * +
    let k fd part in
        fd 0 == if ret end
        # (one that writes without an end does not keep the client from being heard)
        64 for i in
            part @ 65536 strbuf_reserve part swap !
            part @
            let sb in
                fd sb strbuf_data sb strbuf_len + 65536 syscall.read
                let n in
                    n 0 > if sb 8 + n +! end
                    sb strbuf_str 2dup dap-whole n 0 == if drop dup end
                    let a len whole in
                        a whole k if "stderr" else "stdout" end dap-out
                        a whole + len whole - str_copy
                        let ra rn in sb strbuf_reset ra rn strbuf_append part swap ! ra rn str_free end
                    end
                    n 0 == if
                        g_poll @ fd poller_remove ignore fd close ignore
                        g_dap_fds @ k 8 * + 0 ! ret
                    end
                    n 0 < if ret end
                end
            end
        end
    end
end

#dap-drain [*] -> [*]
# All it wrote so far: before a stop or its end is told.
word dap-drain
    2 for k in
        begin
            g_dap_fds @ k 8 * + @ let fd in fd if fd POLLIN 0 wait_fd 0 > else 0 end end not if break end
            k dap-output
        again
    end
end

# ---------------------------------------------------------------------------
#  In a terminal of the client's
# ---------------------------------------------------------------------------
# The client is asked to run `l2db --dap-run PID,OUT,IN PROGRAM ARGS` there: it
# opens l2db's pipes through /proc/PID/fd, lets l2db trace it, says its number,
# and becomes the program once l2db does.

#dap-run-here [*] -> [* | code]
word dap-run-here
    argc 4 < if usage eputs 2 ret end
    2 arg 44 split_char
    let f in
        f strlist_len 3 < if usage eputs 2 ret end
        f 0 strlist_get parse_int drop as Pid
        let pid in
            # (PR_SET_PTRACER: where only an ancestor may trace)
            0x59616d61 pid 0 0 0 syscall.prctl drop
            pid "fd/" f 1 strlist_get str_cat proc-path O_WRONLY O_CLOEXEC bor 0 open_file
            pid "fd/" f 2 strlist_get str_cat proc-path O_RDONLY O_CLOEXEC bor 0 open_file
            let to from in
                to 0 < from 0 < or if "l2db: the debugger that started this is gone" eputs 1 ret end
                to getpid as int int>str "\n" str_cat write_all ignore
                8 alloc from over 1 read 1 != if drop 1 ret end drop
            end
        end
    end
    3 arg cmd_new
    argc 4 - for i in i 4 + arg cmd_arg end
    cmd_exec ignore
    "l2db: cannot run the program" eputs 127
end

#cloexec [* | fd] -> [*]
word cloexec F_SETFD FD_CLOEXEC syscall.fcntl drop end

#dap-terminal [*] -> [*, w | pid]
# forked's work in a terminal of the client's.
word dap-terminal
    open_pipe open_pipe
    let r1 w1 r2 w2 in
        r1 cloexec w1 cloexec r2 cloexec w2 cloexec
        1 g_dap_seq+! g_dap_seq @
        let seq in
            json_new_object "seq" seq j-int "type" "request" j-str "command" "runInTerminal" j-str
            "arguments" json_new_object
            "kind" "console" dap-conf json_str "externalTerminal" streq if "external" else "integrated" end j-str
            "title" "program" dap-conf json_str path_base j-str
            "cwd" "cwd" dap-conf json_str dup 0 == if 2drop getcwd end j-str
            "args" json_new_array
            "/proc/self/exe" realpath ignore dap-text json_push "--dap-run" json_new_str json_push
            getpid as int int>str "," str_cat w1 as int int>str str_cat "," str_cat r2 as int int>str str_cat json_new_str json_push
            g_dap_argv @ json_len for i in g_dap_argv @ i json_at json_str dap-text json_push end
            json_set
            "env" dap-conf let e in e json_len if "env" e json_to_str json_parse json_set end end
            json_set lsp_frame
            let a n in g_out @ a n write_all ignore a n str_free end
            r1 seq dap-helper
        end
        let pid in
            r1 close ignore w1 close ignore r2 close ignore
            w2 pid
        end
    end
end

global g_dap_argv               # the program and its arguments (a JSON array)

#dap-helper [*, fd | seq] -> [* | pid]
# The number of the process in the terminal, or -1, said why.
word dap-helper
    let fd seq in
        monotonic_ns 0 32 alloc
        let t0 answered b in
            begin
                fd POLLIN 20 wait_fd 0 > if
                    fd b 32 syscall.read let n in b n 0 max trim parse_int not if drop -1 end end ret
                end
                g_in @ POLLIN 0 wait_fd 0 > if ctl-read end
                begin
                    dap-take
                    let m in
                        m 0 == if break end
                        m "type" json_get json_str "response" streq m "request_seq" json_get json_int seq == and if
                            m "success" json_get json_bool not if
                                "the editor could not start the program in a terminal: " put m "message" json_get json_str say m json_free -1 ret
                            end
                            1 answered! m json_free
                        else m "command" json_get json_str "disconnect" streq if m dap-disconnect end g_dap_held @ m da_push g_dap_held! end
                    end
                again
                monotonic_ns t0 - 30000000000 > if "the editor's terminal did not start the program (in 30 seconds)" say -1 ret end
            again
        end
    end
end

# ---------------------------------------------------------------------------
#  Breakpoints
# ---------------------------------------------------------------------------

#dap-bp-of [* | number] -> [* | dbp]
# The one that has l2db's breakpoint of that number, or 0.
word dap-bp-of
    let n in
        g_dap_bps @ da_len for i in g_dap_bps @ i da_get let b:Dbp in b.num@ n == if b ret end end end
        0
    end
end

#dap-file-of [*, path | path_len] -> [* | file]
# The line table's file that is this one, or 0.
word dap-file-of
    let a n in
        g_lines @ not if 0 ret end
        g_lines @ elf_line_files for i in i 1 + file-name a n streq if i 1 + ret end end
        # (by another way: a link, a relative path)
        a n realpath not if str_free 0 ret end
        let ra rn in
            0
            g_lines @ elf_line_files for i in
                i 1 + file-name 2dup path_base ra rn path_base streq if
                    realpath let fa fn ok in ok fa fn ra rn streq and fa fn str_free end if drop i 1 + break end
                else 2drop end
            end
            ra rn str_free
        end
    end
end

#dap-throwers [*, filter | filter_len] -> [*]
# The places where the errors of a filter are come to, in g_places.
word dap-throwers
    match
        ["uncaught"] =>
            g_syms @ da_len for k in
                g_names @ k strlist_get ":__uncaught" ends_with? if g_elf @ g_syms @ k da_get elf_sym_value 0 place-add end
            end
        ["throw"] => "throw" find-word dup 0 >= if 0 place-add else drop end
        ["check"] =>
            "__l2_dstack_fail __rstack_fail __l2_ov_fail" split_ws
            let l in
                l strlist_len for i in
                    g_elf @ l i strlist_get elf_sym_find if 0 place-add else drop end
                end
                l strlist_free
            end
        [_] =>
    end
end

#dap-places [* | dbp] -> [*]
# Where it goes, in g_places.
word dap-places
    let b:Dbp in
        g_places @ da_clear g_places!
        g_elf @ not if ret end
        b.at@ b.atn@ b.kind@
        match
            [DB_LINE] =>
                2dup dap-file-of let f in f if f file-name b.line@ find-line end 2drop end
            [DB_WORD] =>
                2dup find-word dup 0 < if drop find-macro else dup inl-starts place-add 2drop end
            [DB_INSN] => parse_int if 0 place-add else drop end
            [_] => dap-throwers
        end
    end
end

#dap-bp-same? [*, dbp, kind, at, at_len, line, cond, cond_len, hit, hit_len, log | log_len] -> [* | flag]
word dap-bp-same?
    let b:Dbp kind a n line ca cn ha hn la ln in
        b.kind@ kind == b.line@ line == and b.at@ b.atn@ a n streq and
        b.cond@ b.condn@ ca cn streq and b.hit@ b.hitn@ ha hn streq and b.log@ b.logn@ la ln streq and
    end
end

#dap-bp [*, kind, at, at_len, line | node] -> [* | dbp]
# The client's breakpoint (node: its condition, hitCondition and logMessage; 0:
# none): the one there is, or a new one.
word dap-bp
    let kind a n line node in
        node "condition" json_get json_str trim node "hitCondition" json_get json_str trim node "logMessage" json_get json_str
        let ca cn ha hn la ln in
            g_dap_bps @ da_len for i in
                g_dap_bps @ i da_get
                let b:Dbp in
                    b.kept@ not b kind a n line ca cn ha hn la ln dap-bp-same? and if 1 b.kept! b ret end
                end
            end
            Dbp.size alloc
            let b:Dbp in
                b 0 Dbp.size memset_bytes
                1 g_dap_last+! g_dap_last @ b.id!
                kind b.kind! line b.line! 1 b.kept!
                a n str_copy b.atn! b.at! ca cn str_copy b.condn! b.cond!
                ha hn str_copy b.hitn! b.hit! la ln str_copy b.logn! b.log!
                g_dap_quiet @ not if
                    b dap-places
                    g_places @ da_len if ca cn bps-make b.num! end
                end
                g_dap_bps @ b da_push g_dap_bps!
                b
            end
        end
    end
end

#dap-bps-start [*] -> [*]
word dap-bps-start g_dap_bps @ da_len for i in g_dap_bps @ i da_get let b:Dbp in 0 b.kept! end end end

#dap-bps-end [*, kind, at | at_len] -> [*]
# Those of the kind (and of the file, for lines) that the client's list has
# no more are gone.
word dap-bps-end
    let kind a n in
        g_dap_bps @ da_len
        while dup 0 > do
            1 - dup g_dap_bps @ swap da_get
            let b:Dbp in
                b.kind@ kind == b.kept@ not and kind DB_LINE != b.at@ b.atn@ a n streq or and if
                    b.num@ if b.num@ bps-drop drop end
                    dup g_dap_bps @ swap da_remove 2drop
                    b.at@ b.atn@ str_free b.cond@ b.condn@ str_free b.hit@ b.hitn@ str_free b.log@ b.logn@ str_free
                    b Dbp.size free
                end
            end
        end
        drop
    end
end

#dap-hit-form [*, addr | len] -> [*, op, n | ok]
# ">= 5", "% 2", "3": the operator's place in ">= <= == > < %" and the number; a
# number alone is >= (the hits before are left out).
word dap-hit-form
    let a n in
        6 for i in
            ">= <= == > < %" split_ws let l in l i strlist_get l strlist_free end
            let oa on in
                a n oa on starts_with? if a on + n on - trim parse_int let k ok in i k ok k 0 > and ret end end
            end
        end
        0 a n parse_int over 0 > and
    end
end

#dap-stops? [* | i] -> [* | flag]
# l2db is at breakpoint i, whose condition holds: does it stop?  Asked more
# than once at a place: counted and told once.  In the past nothing is counted
# or told: it was when it happened.
word dap-stops?
    let i in
        i bp-num dap-bp-of
        let b:Dbp in
            b 0 == if 1 ret end
            b.seen@ g_moves @ == if b.stops@ ret end
            g_moves @ b.seen!
            g_rc_past @ g_rc_saved @ or if b.logn@ 0 == dup b.stops! ret end
            b.hits@ 1 + b.hits!
            1
            b.hitn@ if
                b.hit@ b.hitn@ dap-hit-form
                let op n ok in
                    ok if
                        drop b.hits@ n op match [0] => >= [1] => <= [2] => == [3] => > [4] => < [_] => % 0 == end
                    end
                end
            end
            let yes in
                yes b.logn@ and if i b dap-log 0 yes! end
                yes b.stops! yes
            end
        end
    end
end

#dap-bad-condition [*] -> [*]
# (once at a place)
word dap-bad-condition
    g_dap_bad @ g_moves @ == if ret end g_moves @ g_dap_bad!
    "A breakpoint's condition has no value: " g_why_not @ strbuf_str str_cat "\n" str_cat 2dup dap-console str_free
end

#dap-log [*, i | dbp] -> [*]
# A log point's text, {EXPR} in it computed.
word dap-log
    let i b:Dbp in
        i bp-hide g_hide! frames-old
        64 strbuf_new b.log@ b.logn@
        let sb a n in
            while n do
                a n '{' index_of_byte a n '}' index_of_byte
                let o c in
                    o 0 < c o < or if sb a n strbuf_append sb! break end
                    sb a o strbuf_append sb!
                    64 strbuf_new a o + 1 + c o - 1 - eval-to
                    let v ok in
                        ok if sb v strbuf_str strbuf_append sb!
                        else sb "<" strbuf_append g_why_not @ strbuf_str strbuf_append ">" strbuf_append sb! end
                        v strbuf_free
                    end
                    a c + 1 + a! n c - 1 - n!
                end
            end
            json_new_object "category" "console" j-str "output" sb 10 strbuf_append_char j-sb
            i bp-addr i bp-hide dap-place-set
            dap-drain "output" dap-event
        end
    end
end

#dap-source [* | file] -> [* | node]
word dap-source
    file-name let a n in json_new_object "name" a n path_base j-str "path" a n j-str end
end

#dap-line [* | line] -> [* | line]
# As the client counts.
word dap-line g_dap_line0 @ if 1 - end end

#dap-place-set [*, object, address | hide] -> [* | object]
# source and line, when there is a line.
word dap-place-set
    frame-line let o f l in o l if "source" f dap-source json_set "line" l dap-line j-int end end
end

#dap-bp-node [* | dbp] -> [* | node]
# A Breakpoint.
word dap-bp-node
    let b:Dbp in
        json_new_object "id" b.id@ j-int "verified" b.num@ 0 != j-bool
        b.num@ if
            bp-count for i in
                i bp-num b.num@ == if
                    i bp-addr i bp-hide dap-place-set
                    "instructionReference" 32 strbuf_new i bp-addr hex-to j-sb break
                end
            end
            b.hitn@ if b.hit@ b.hitn@ dap-hit-form nip nip not if "message" "the hit count is not a number, >= N, > N, == N, < N, <= N or % N: it stops each time" j-str end end
        else
            b.kind@ DB_LINE == if "line" b.line@ dap-line j-int end
            "message"
            g_dap_quiet @ if "the program runs without the debugger"
            elif b.kind@ DB_LINE == if
                g_lines @ not if "the program has no line table: build it with --debug"
                elif b.at@ b.atn@ dap-file-of if "there is no code on this line or after it"
                else "the program has no code from this file" end
            elif b.kind@ DB_WORD == if "the program has no word or macro of this name (or it is not used)"
            elif b.kind@ DB_INSN == if "not an address"
            else "the program has no code that does this" end
            j-str
        end
    end
end

#dap-bps-reply [*, request | list] -> [*]
word dap-bps-reply let m l in m json_new_object "breakpoints" l json_set dap-reply end end

#dap-set-lines [* | request] -> [*]
word dap-set-lines
    let m in
        m "source" dap-arg "path" json_get json_str
        let a n in
            dap-bps-start
            json_new_array
            m "breakpoints" dap-arg json_len for i in
                m "breakpoints" dap-arg i json_at
                let node in DB_LINE a n node "line" json_get json_int g_dap_line0 @ if 1 + end node dap-bp dap-bp-node json_push end
            end
            DB_LINE a n dap-bps-end
            m swap dap-bps-reply
        end
    end
end

#dap-set-words [* | request] -> [*]
word dap-set-words
    let m in
        dap-bps-start
        json_new_array
        m "breakpoints" dap-arg json_len for i in
            m "breakpoints" dap-arg i json_at
            let node in DB_WORD node "name" json_get json_str trim 0 node dap-bp dap-bp-node json_push end
        end
        DB_WORD "" dap-bps-end
        m swap dap-bps-reply
    end
end

#dap-set-insns [* | request] -> [*]
word dap-set-insns
    let m in
        dap-bps-start
        json_new_array
        m "breakpoints" dap-arg json_len for i in
            m "breakpoints" dap-arg i json_at
            let node in
                node "instructionReference" json_get json_str parse_int drop node "offset" json_get json_int +
                32 strbuf_new swap hex-to strbuf_detach
                let a n in DB_INSN a n 0 node dap-bp dap-bp-node json_push a n str_free end
            end
        end
        DB_INSN "" dap-bps-end
        m swap dap-bps-reply
    end
end

#dap-set-errors [* | request] -> [*]
word dap-set-errors
    let m in
        dap-bps-start
        json_new_array
        m "filters" dap-arg json_len for i in
            DB_ERROR m "filters" dap-arg i json_at json_str 0 0 dap-bp dap-bp-node json_push
        end
        m "filterOptions" dap-arg json_len for i in
            m "filterOptions" dap-arg i json_at
            let node in DB_ERROR node "filterId" json_get json_str 0 node dap-bp dap-bp-node json_push end
        end
        DB_ERROR "" dap-bps-end
        m swap dap-bps-reply
    end
end

# ---------------------------------------------------------------------------
#  Threads and frames
# ---------------------------------------------------------------------------

#dap-thread-event [*, reason, reason_len | number] -> [*]
word dap-thread-event
    let a n num in json_new_object "reason" a n j-str "threadId" num j-int "thread" dap-event end
end

#dap-threads [* | request] -> [*]
word dap-threads
    let m in
        json_new_array
        thr-count for i in
            i thr-at
            let t:Thr in
                t.run@ 2 != if
                    json_new_object "id" t.num@ j-int
                    "name" t.num@ 1 == if "main" else "thread " t.num@ int>str str_cat end j-str json_push
                end
            end
        end
        m "threads" dap-reply-list
    end
end

#dap-thread-of [* | number] -> [* | thr]
# The thread of that number (0, or one there is not: the one that stopped).
word dap-thread-of
    let n in
        thr-count for i in i thr-at let t:Thr in t.num@ n == t.run@ 2 != and if t ret end end end
        g_dap_tid @ thr-find
    end
end

#dap-look [* | frame] -> [* | ok]
# The frame of that id is looked at (0: where the program stopped).
word dap-look
    let id in
        g_pid @ not if 0 ret end
        id 256 / dap-thread-of
        let t:Thr in
            t 0 == if 0 ret end
            t.tid@ g_tid @ != if t look-at frames-old end
            t.tid@ g_dap_tid @ == if g_dap_hide @ else 0 end
            let h in h g_hide @ != if h g_hide! frames-old end end
            frames-find
            id 256 % dup frame-count < if g_frame! 1 else drop 0 end
        end
    end
end

#dap-frame-node [*, number | i] -> [* | node]
# A StackFrame: the i-th of the thread looked at.
word dap-frame-node
    let num i in
        i frame-addr i frame-hide
        let a h in
            a h frame-name a h frame-line
            let na nn f l in
                json_new_object "id" num 256 * i + j-int "name" na nn j-str
                "line" l if l dap-line else 0 end j-int
                "column" l g_dap_col0 @ not and if 1 else 0 end j-int
                "instructionPointerReference" 32 strbuf_new a hex-to j-sb
                l if "source" f dap-source json_set end
                # (where an error is raised is not where it was made)
                na nn ":__uncaught" ends_with? na nn "throw" streq or na nn "rethrow" streq or na nn "throw_msg" streq or if
                    "presentationHint" "subtle" j-str
                end
            end
        end
    end
end

#dap-stack [* | request] -> [*]
word dap-stack
    let m in
        m "threadId" dap-arg json_int dup 256 * dap-look not if drop m "no such thread" dap-fail ret end
        m "startFrame" dap-arg json_int 0 max m "levels" dap-arg json_int
        let num from count in
            count 0 <= if 1000 count! end
            json_new_array
            frame-count from - count min 0 max for i in num from i + dap-frame-node json_push end
            let l in m json_new_object "stackFrames" l json_set "totalFrames" frame-count j-int dap-reply end
        end
    end
end

# ---------------------------------------------------------------------------
#  Values
# ---------------------------------------------------------------------------

#dap-refs-clear [*] -> [*]
word dap-refs-clear
    g_dap_refs @ da_len DREF_CELLS / for i in g_dap_refs @ i DREF_CELLS * 4 + da_get g_dap_refs @ i DREF_CELLS * 5 + da_get str_free end
    g_dap_refs @ da_clear g_dap_refs!
end

#dap-ref [*, kind, a, b, frame, name | name_len] -> [* | ref]
word dap-ref
    let kind a b fr na nn in
        na nn str_copy let ca cn in
            g_dap_refs @ kind da_push a da_push b da_push fr da_push ca da_push cn da_push dup g_dap_refs! da_len DREF_CELLS /
        end
    end
end

#dap-ref-cell [*, ref | k] -> [* | x]
word dap-ref-cell swap 1 - DREF_CELLS * + g_dap_refs @ swap da_get end

#dap-frame-now [*] -> [* | id]
word dap-frame-now g_tid @ thr-find Thr.num@ 256 * g_frame @ + end

#dap-val-ref [*, x, type, name | name_len] -> [* | ref]
# For a value of the type a pointer is to (x: the address): a struct or a
# variant's case can be opened; else 0.
word dap-val-ref
    ElfType.size alloc
    let x ty na nn t:ElfType in
        defer t ElfType.size free end
        x 0 == ty 0 == or if 0 ret end
        x 8 mem-load let tag ok in
            ok not if 0 ret end
            g_inl @ t ty elf_type not if 0 ret end
            t.kind@ ELF_T_VARIANT == if
                # (the case's struct: its fields' places are the variant's)
                t.first@ let at in
                    begin
                        g_inl @ t at elf_field at!
                        at 0 == if 0 ret end
                        t.offset@ tag == if break end
                    again
                end
                t.of@ dup if case-of end dup 0 == if ret end
                ty! "" nn! na!
            elif t.kind@ ELF_T_STRUCT != if 0 ret end
            DV_STRUCT x ty dap-frame-now na nn dap-ref
        end
    end
end

#dap-at-ref [*, address, type, name | name_len] -> [* | ref]
# For what is at the address: 0 when it cannot be opened.
word dap-at-ref
    ElfType.size alloc
    let a ty na nn t:ElfType in
        defer t ElfType.size free end
        g_inl @ t ty elf_type not if 0 ret end
        t.kind@ match
            [ELF_T_STRUCT] =>
                t.name@ t.name_len@ "str" streq if 0 ret end
                DV_STRUCT a ty dap-frame-now na nn dap-ref
            [ELF_T_ARRAY] =>
                t.count@ let n in
                    g_inl @ t t.of@ elf_type drop
                    n 0 <= t.name@ t.name_len@ "byte" streq or if 0 ret end
                end
                DV_ARRAY a ty dap-frame-now na nn dap-ref
            [ELF_T_PTR] => a 8 mem-load not if drop 0 ret end t.of@ na nn dap-val-ref
            [_] => 0
        end
    end
end

#dap-type-to [*, sb | type] -> [* | sb]
# A type's name: Point, int, u8[4].
word dap-type-to
    ElfType.size alloc
    let sb ty t:ElfType in
        defer t ElfType.size free end
        g_inl @ t ty elf_type not if sb ret end
        t.kind@ ELF_T_ARRAY == if t.count@ let n in sb t.of@ dap-type-to "[" strbuf_append n strbuf_append_int "]" strbuf_append end ret end
        t.kind@ ELF_T_PTR == if
            t.of@ let of in
                g_inl @ t of elf_type not if sb "ptr" strbuf_append ret end
                sb of dap-type-to
                # (a struct is had by its address)
                t.kind@ ELF_T_STRUCT == t.kind@ ELF_T_VARIANT == or not if "*" strbuf_append end ret
            end
        end
        sb t.name@ t.name_len@ strbuf_append
    end
end

#dap-var [*, name, name_len | sb] -> [* | node]
# A Variable of the name with the value's text (sb freed); nothing to open.
word dap-var
    let na nn sb in json_new_object "name" na nn j-str "value" sb j-sb "variablesReference" 0 j-int end
end

#dap-var-type [*, node | type] -> [* | node]
word dap-var-type
    let o ty in
        32 strbuf_new ty dap-type-to let sb in
            sb strbuf_len if o "type" sb j-sb else sb strbuf_free o end
        end
    end
end

#dap-var-ref [*, node | ref] -> [* | node]
# What the ref opens (freed when it is 0: the node has one already).
word dap-var-ref
    let o r in
        r 0 == if o ret end
        o "variablesReference" r j-int
        r 0 dap-ref-cell DV_ARRAY == if
            ElfType.size alloc let t:ElfType in
                g_inl @ t r 2 dap-ref-cell elf_type drop "indexedVariables" t.count@ j-int
                t ElfType.size free
            end
        end
        "memoryReference" 32 strbuf_new r 1 dap-ref-cell hex-to j-sb
    end
end

#dap-locals [*] -> [* | list]
word dap-locals
    json_new_array frame-locals
    let l first n in
        n for i in
            g_inl @ first i + elf_local_name
            let na nn in
                # (one of the same name nearer hides it)
                na nn local-named first i + != if continue end
                na nn 64 strbuf_new first i + local-to dap-var
                g_inl @ first i + elf_local_type first i + local-place
                let o ty x k in
                    o ty dap-var-type "evaluateName" na nn j-str
                    k 1 == if x ty na nn dap-at-ref dap-var-ref end
                    l swap json_push l!
                end
            end
        end
        l
    end
end

#dap-item-name [* | i] -> [*, own addr | len]
# "[i]"
word dap-item-name 16 strbuf_new "[" strbuf_append swap strbuf_append_int "]" strbuf_append strbuf_detach end

#dap-cells [*, top, base | texts] -> [* | list]
# A stack's cells, the top first (256 of them); texts: an address with its
# length over it is shown with the text.
word dap-cells
    let t b texts in
        json_new_array
        b t - 8 / 0 max 256 min for i in
            t i 8 * + peek
            let x in
                64 strbuf_new x strbuf_append_int
                texts i 0 > and x 0xffff > and if
                    t i 1 - 8 * + peek let n in
                        n 0 > n 0x100000 < and if x n text-there? if " " strbuf_append x n text-at-to end end
                    end
                end
                let sb in i dap-item-name let ia in_ in ia in_ sb dap-var ia in_ str_free end end json_push
            end
        end
    end
end

#dap-regs [*] -> [* | list]
word dap-regs
    json_new_array DAP_REGS split_ws
    let l in
        l strlist_len for i in
            l i strlist_get 2dup 32 strbuf_new -rot reg-place reg hex-to dap-var json_push
        end
        l strlist_free
    end
end

#reg-place [*, name | name_len] -> [* | offset]
# Where g_regs has the register.
word reg-place
    let a n in
        DAP_REGS a n word-index
        match
            [0] => R_RIP [1] => R_RSP [2] => R_RBP [3] => R_RAX [4] => R_RBX [5] => R_RCX [6] => R_RDX [7] => R_RSI
            [8] => R_RDI [9] => R_R8 [10] => R_R9 [11] => R_R10 [12] => R_R11 [13] => R_R12 [14] => R_R13 [_] => -1
        end
    end
end

#dap-fields [* | type] -> [* | fields]
# A struct's fields: 4 cells each, the name, the offset, the type.
word dap-fields
    ElfType.size alloc
    let ty t:ElfType in
        g_inl @ t ty elf_type drop
        16 da_new t.first@
        let l at in
            begin
                g_inl @ t at elf_field at!
                at 0 == if break end
                l t.name@ da_push t.name_len@ da_push t.offset@ da_push t.of@ da_push l!
            again
            t ElfType.size free
            l
        end
    end
end

#field-text [*, sb, address, fields | i] -> [*, sb | done]
# A field that has a text's address, the one beside it its length: the text.
word field-text
    let sb a l i in
        2 for k in
            i k if 1 - else 1 + end let j in
                j 0 < j 4 * l da_len >= or if continue end
                l i 4 * da_get l i 4 * 1 + da_get l j 4 * da_get l j 4 * 1 + da_get text-names? not if continue end
                a l i 4 * 2 + da_get + 8 mem-load a l j 4 * 2 + da_get + 8 mem-load
                let x kx n kn in kx kn and if x n text-there? else 0 end if sb x n text-at-to 1 ret end end
            end
        end
        sb 0
    end
end

#dap-members [* | ref] -> [* | list]
# A struct's fields with their values.
word dap-members
    let r in
        json_new_array r 1 dap-ref-cell r 2 dap-ref-cell dap-fields r 4 dap-ref-cell r 5 dap-ref-cell
        let out a l pa pn in
            l da_len 4 / for i in
                l i 4 * da_get l i 4 * 1 + da_get a l i 4 * 2 + da_get + l i 4 * 3 + da_get
                let na nn at ty in
                    64 strbuf_new a l i field-text not if at ty field-to end
                    let sb in na nn sb dap-var ty dap-var-type end
                    pn if pa pn "." str_cat 2dup na nn str_cat 2swap str_free else "" str_copy end
                    let o ea en in
                        # (what a pointer has cannot be written as p.a.b)
                        o at ty ea en ty pointer? if drop 0 end dap-at-ref dap-var-ref
                        en if ea en "@" str_cat let xa xn in "evaluateName" xa xn j-str xa xn str_free end end
                        out swap json_push out!
                        ea en str_free
                    end
                end
            end
            l da_free out
        end
    end
end

#pointer? [* | type] -> [* | flag]
word pointer?
    ElfType.size alloc let ty t:ElfType in g_inl @ t ty elf_type drop t.kind@ ELF_T_PTR == t ElfType.size free end
end

#dap-elements [*, ref, start | count] -> [* | list]
word dap-elements
    ElfType.size alloc
    let r from count t:ElfType in
        g_inl @ t r 2 dap-ref-cell elf_type drop
        t.count@ t.of@ g_inl @ t t.of@ elf_type drop t.size@ r 1 dap-ref-cell r 4 dap-ref-cell r 5 dap-ref-cell
        let n of size a pa pn in
            t ElfType.size free
            from 0 max from!
            json_new_array
            n from - count 0 > if count else 1000 end min 0 max for i in
                from i + let k in
                    64 strbuf_new a k size * + of field-to let sb in
                        k dap-item-name let ia in_ in ia in_ sb dap-var ia in_ str_free end
                    end
                    of dap-var-type
                    a k size * + of "" dap-at-ref dap-var-ref
                    pn if
                        32 strbuf_new k strbuf_append_int " " strbuf_append pa pn strbuf_append "@[]" strbuf_append let sb in
                            "evaluateName" sb j-sb
                        end
                    end
                    json_push
                end
            end
        end
    end
end

#dap-scopes [* | request] -> [*]
word dap-scopes
    let m in
        m "frameId" dap-arg json_int dup dap-look not if drop m "no such frame" dap-fail ret end
        let id in
            json_new_array
            json_new_object "name" "Locals" j-str "presentationHint" "locals" j-str
            "variablesReference" DV_LOCALS 0 0 id "" dap-ref j-int "expensive" 0 j-bool json_push
            json_new_object "name" "Data stack" j-str
            "variablesReference" DV_DSTACK 0 0 id "" dap-ref j-int "expensive" 0 j-bool json_push
            json_new_object "name" "Return stack" j-str
            "variablesReference" DV_RSTACK 0 0 id "" dap-ref j-int "expensive" 1 j-bool json_push
            json_new_object "name" "Registers" j-str "presentationHint" "registers" j-str
            "variablesReference" DV_REGS 0 0 id "" dap-ref j-int "expensive" 1 j-bool json_push
            m "scopes" dap-reply-list
        end
    end
end

#dap-ref-ok? [* | ref] -> [* | flag]
# There is such a ref, and its frame is looked at.
word dap-ref-ok?
    let r in
        r 1 < r g_dap_refs @ da_len DREF_CELLS / > or if 0 ret end
        r 3 dap-ref-cell dap-look
    end
end

#dap-variables [* | request] -> [*]
word dap-variables
    let m in
        m "variablesReference" dap-arg json_int
        let r in
            r dap-ref-ok? not if m "no such variable (the program went on since)" dap-fail ret end
            r 0 dap-ref-cell match
                [DV_LOCALS] => dap-locals
                [DV_DSTACK] => R_R12 reg g_dtop @ 1 dap-cells
                [DV_RSTACK] => R_R13 reg g_rtop @ 0 dap-cells
                [DV_REGS] => dap-regs
                [DV_STRUCT] => r dap-members
                [_] => r m "start" dap-arg json_int m "count" dap-arg json_int dap-elements
            end
            m "variables" dap-reply-list
        end
    end
end

# ---------------------------------------------------------------------------
#  Values changed
# ---------------------------------------------------------------------------

#dap-fixed? [*] -> [* | flag]
# The program cannot be changed: said why.
word dap-fixed?
    g_why_not @ strbuf_reset drop
    g_core @ if "a core file is what was left of a program: it cannot be changed" cannot 1 ret end
    g_rc @ if "the program is recorded: what it has cannot be changed (`record off` gives the recording up)" cannot 1 ret end
    0
end

#mem-store [*, address, size | x] -> [* | ok]
# The size bytes there (8 at most) written.
word mem-store
    let a n x in
        # (one at the end of a page: in the cell it ends in)
        a 4095 band 4088 > n 8 < and if a n + 8 - else a end
        let c in
            c cell-at let old ok in
                ok not if 0 ret end
                n 8 < if
                    1 n 8 * shl 1 - a c - 8 * shl
                    let mask in old mask -1 bxor band x a c - 8 * shl mask band bor x! end
                end
                PT_POKEDATA g_tid @ c x pt 0 ==
            end
        end
    end
end

#enum-value [*, type:ElfType, addr | len] -> [*, x | found]
# An enum's name (Color.red, red) as its number.
word enum-value
    ElfType.size alloc
    let t:ElfType a n f:ElfType in
        defer f ElfType.size free end
        a n "." last_index_of 1 + let k in a k + a! n k - n! end
        t.first@ let at in
            begin
                g_inl @ f at elf_field at!
                at 0 == if 0 0 ret end
                f.name@ f.name_len@ a n streq if f.offset@ 1 ret end
            again
        end
    end
end

#dap-store [*, address, type, size, expression | len] -> [* | ok]
# The expression's value written there, as the type has it (type 0: a cell);
# 0: why not is in g_why_not.
word dap-store
    ElfType.size alloc
    let a ty size ea en t:ElfType in
        defer t ElfType.size free end
        dap-fixed? if 0 ret end
        ty 0 > if g_inl @ t ty elf_type drop else t ElfType.size 0 memset_bytes end
        t.kind@ ELF_T_STRUCT == t.kind@ ELF_T_ARRAY == or if "its parts can be set, not the whole" cannot 0 ret end
        ea en trim t.kind@ ELF_T_ENUM == if 2dup t -rot enum-value else 0 0 end
        let xa xn x named in
            named not if
                xa xn eval-cell not if drop 0 ret end x!
                g_ev_type @ -2 == if "a text has no place there: set its address and its length" cannot 0 ret end
                t.kind@ ELF_T_FLOAT == ty -1 == or if
                    g_ev_type @ -1 != if x int>float x! end
                    size 4 == if g_cell @ x f32! g_cell @ u32@ x! end
                elif g_ev_type @ -1 == if "a float has no place there" cannot 0 ret end
            end
            a size x mem-store dup not if "it cannot be written there" cannot end
        end
    end
end

#dap-index [*, name | name_len] -> [* | i]
# The number in "[N]" (-1: none).
word dap-index
    let a n in
        n 3 < if -1 ret end
        a 1 + n 2 - parse_int not if drop -1 end
    end
end

#dap-size-of [* | type] -> [* | bytes]
word dap-size-of
    ElfType.size alloc let ty t:ElfType in g_inl @ t ty elf_type if t.size@ else 8 end 1 max 8 min t ElfType.size free end
end

#dap-changed [*, request, node | ref] -> [*]
# setVariable's and setExpression's answer: the new value.
word dap-changed
    let m o r in
        r if o r dap-var-ref o! end
        m o "name" json_remove drop dap-reply
    end
end

#dap-set-variable [* | request] -> [*]
word dap-set-variable
    let m in
        m "variablesReference" dap-arg json_int m "name" dap-arg json_str m "value" dap-arg json_str
        let r na nn va vn in
            r dap-ref-ok? not if m "no such variable (the program went on since)" dap-fail ret end
            # (its place, type and size)
            r 1 dap-ref-cell -2 8
            let a ty size in
                r 0 dap-ref-cell match
                    [DV_LOCALS] =>
                        na nn local-named let i in
                            i 0 < if m "no such local" dap-fail ret end
                            i local-place let x k in
                                k 1 != if m "it has no place in the memory (a loop's index, or computed)" dap-fail ret end
                                x a! g_inl @ i elf_local_type ty! ty dap-size-of size!
                            end
                        end
                    [DV_STRUCT] =>
                        r 2 dap-ref-cell dap-fields let l in
                            l da_len 4 / for i in
                                l i 4 * da_get l i 4 * 1 + da_get na nn streq if
                                    a l i 4 * 2 + da_get + a! l i 4 * 3 + da_get ty! ty dap-size-of size! break
                                end
                            end
                            l da_free
                        end
                        ty -2 == if m "no such field" dap-fail ret end
                    [DV_ARRAY] =>
                        ElfType.size alloc let t:ElfType in
                            g_inl @ t r 2 dap-ref-cell elf_type drop
                            na nn dap-index let i in
                                i 0 < i t.count@ >= or if t ElfType.size free m "no such element" dap-fail ret end
                                t.of@ ty! g_inl @ t ty elf_type drop a i t.size@ * + a! t.size@ 1 max 8 min size!
                            end
                            t ElfType.size free
                        end
                    [DV_REGS] =>
                        dap-fixed? if m g_why_not @ strbuf_str dap-fail ret end
                        va vn eval-cell let x ok in
                            ok na nn reg-place 0 >= and not if m g_why_not @ strbuf_str dap-fail ret end
                            na nn reg-place x reg! frames-old
                            m na nn 32 strbuf_new x hex-to dap-var 0 dap-changed ret
                        end
                    [_] =>
                        r 0 dap-ref-cell DV_DSTACK == if R_R12 reg g_dtop @ else R_R13 reg g_rtop @ end
                        na nn dap-index let t b i in
                            i 0 < i b t - 8 / >= or if m "no such cell" dap-fail ret end
                            t i 8 * + a!
                        end
                end
                a ty -2 == if 0 else ty end size va vn dap-store not if m g_why_not @ strbuf_str dap-fail ret end
                m na nn 64 strbuf_new
                ty -2 == if a peek strbuf_append_int else a ty field-to end
                dap-var
                ty -2 == if 0 else a ty "" dap-at-ref end
                dap-changed
            end
        end
    end
end

#dap-set-expression [* | request] -> [*]
# An expression that is a place (a local, p.x, 0x... @) gets a value.
word dap-set-expression
    let m in
        m "frameId" dap-arg json_int dap-look not if m "the program is not stopped" dap-fail ret end
        m "expression" dap-arg json_str trim m "value" dap-arg json_str
        let ea en va vn in
            ea en eval-cell let x ok in ok not if m g_why_not @ strbuf_str dap-fail ret end end
            g_at @ g_atn @ g_ev_type @
            let a n ty in
                n 0 == n 8 > or if m "it has no place in the memory (a loop's index, or computed)" dap-fail ret end
                a ty n va vn dap-store not if m g_why_not @ strbuf_str dap-fail ret end
                m ea en 64 strbuf_new ea en eval-to drop dap-var 0 dap-changed
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  evaluate
# ---------------------------------------------------------------------------

#dap-named? [*, expression | len] -> [* | flag]
# What the mouse is over is a value's name, not a word (dup): a local, p.x, a
# global.
word dap-named?
    let a n in
        a n 32 index_of_byte 0 >= if 0 ret end
        a n 46 index_of_byte let d in d 0 > if a d local-named 0 >= if 1 ret end end end
        a n local-named 0 >= if 1 ret end
        a n parse_int nip if 0 ret end
        a n global-named nip
    end
end

#dap-value [*, request, expression | len] -> [* | ok]
# The expression's value answered; 0: it has none (nothing answered).
word dap-value
    let m a n in
        0 g_ev_type! 0 g_ev_mem! g_ev @ da_clear g_ev!
        64 strbuf_new a n eval-to
        let sb ok in
            ok not if sb strbuf_free 0 ret end
            json_new_object "result" sb j-sb
            g_ev_type @ 0 > g_ev @ da_len 0 > and if
                g_ev_type @ g_ev @ da_last
                let ty x in
                    ty dap-var-type
                    # (a struct's own name can go before its fields')
                    g_ev_mem @ if
                        x ty a n "@" strip_suffix drop
                        a n 32 index_of_byte 0 >= if drop 0 end dap-at-ref
                    else
                        ElfType.size alloc let t:ElfType in
                            g_inl @ t ty elf_type if t.kind@ ELF_T_PTR == else 0 end if
                                x t.of@ a n a n local-named 0 < if drop 0 end dap-val-ref
                            else 0 end
                            t ElfType.size free
                        end
                    end
                end
            else 0 end
            let o r in
                r if o r dap-var-ref else o "variablesReference" 0 j-int end
                m swap dap-reply 1
            end
        end
    end
end

#dap-evaluate [* | request] -> [*]
word dap-evaluate
    let m in
        m "expression" dap-arg json_str trim m "context" dap-arg json_str
        let a n ca cn in
            m "frameId" dap-arg json_int dap-look
            let there in
                ca cn "repl" streq not if
                    there not if m "notStopped" dap-fail ret end
                    ca cn "hover" streq if a n dap-named? not if m "not a value's name" dap-fail ret end end
                    m a n dap-value not if m g_why_not @ strbuf_str dap-fail end ret
                end
                n 0 == if m json_new_object "result" "" j-str "variablesReference" 0 j-int dap-reply ret end
                there if m a n dap-value if ret end end
                m a n dap-typed
            end
        end
    end
end

const DAP_RUNS "run continue step next finish stepi until rstep rnext rstepi rfinish rcontinue last-write goto kill"
const DAP_LOOKS "info where stack rstack regs x list locals print threads history record gcore break delete help"

#dap-typed [*, request, line | len] -> [*]
# A command of l2db's typed in the console (its long names: s is more
# likely a mistyped name than a step).
word dap-typed
    let m a n in
        a n 32 index_of_byte dup 0 < if drop n end
        let k in
            DAP_LOOKS a k word-index 0 >= if
                g_text @ strbuf_reset drop
                a n command drop
                m json_new_object "result" g_text @ strbuf_str trim j-str "variablesReference" 0 j-int dap-reply
                a k "record" streq if dap-offer-back end ret
            end
            DAP_RUNS a k word-index 0 >= if
                g_pid @ not if m "the program is not running" dap-fail ret end
                a k "run" streq g_attached @ or a k "kill" streq not and if m "the program is started by the editor" dap-fail ret end
                g_text @ strbuf_reset drop
                a k core-refuses? if m dap-said ret end
                m json_new_object "result" "" j-str "variablesReference" 0 j-int dap-reply
                a k "kill" streq not if json_new_object "threadId" g_tid @ thr-find Thr.num@ j-int "allThreadsContinued" 1 j-bool "continued" dap-event end
                a n str_copy let la ln in la ln 1 dap-go la ln str_free end ret
            end
            m
            g_why_not @ strbuf_len if g_why_not @ strbuf_str else "'" a k str_cat "' is neither a value nor a command (help lists the commands)" str_cat end
            dap-fail
        end
    end
end

# ---------------------------------------------------------------------------
#  Running
# ---------------------------------------------------------------------------

#dap-go [*, command, command_len | tells] -> [*]
# A command of l2db's that runs the program, and what came of it (tells: with
# all that l2db said of it).
word dap-go
    let a n tells in
        dap-refs-clear
        g_text @ strbuf_reset drop 0 g_ran! 0 g_hit! "" reason 0 g_dap_exc!
        a n command drop
        tells g_ran @ not or if dap-tell end
        dap-ran
    end
end

#dap-ran [*] -> [*]
# The program was made to run: it is stopped again, or it ended.
word dap-ran
    dap-drain
    g_pid @ not if dap-ended ret end
    g_tid @ g_dap_tid! g_hide @ g_dap_hide!
    # (a step that ends at a breakpoint: a log point there says its text, a hit is counted)
    g_why @ g_whyn @ "step" streq if rip bp-hit drop g_dap_hide @ g_hide! end
    frames-old
    json_new_object "threadId" g_tid @ thr-find Thr.num@ j-int "allThreadsStopped" 1 j-bool
    g_why @ g_whyn @
    let o a n in
        a n match
            ["breakpoint"] =>
                g_hit @ dap-bp-of let b:Dbp in
                    b 0 == if "breakpoint"
                    else
                        o "hitBreakpointIds" json_new_array b.id@ json_new_int json_push json_set o!
                        b.kind@ match
                            [DB_LINE] => "breakpoint" [DB_WORD] => "function breakpoint" [DB_INSN] => "instruction breakpoint"
                            [_] => b g_dap_exc! "exception"
                        end
                    end
                end
            ["signal"] => 1 g_dap_exc! "exception"
            ["pause"] => "pause"
            ["entry"] => "entry"
            ["written"] => "data breakpoint"
            ["record"] => o "description" dap-first-line j-str o! "pause"
            ["start"] => o "description" dap-first-line j-str o! "step"
            ["exec"] => o "description" dap-first-line j-str o! "pause"
            [_] => "step"
        end
        let ra rn in
            o "reason" ra rn j-str o!
            g_dap_exc @ if 128 strbuf_new dap-error-to nip nip let sb in o "text" sb j-sb o! end end
            o "stopped" dap-event
        end
    end
end

#dap-first-line [*] -> [*, addr | len]
# The first line l2db said.
word dap-first-line g_text @ strbuf_str 2dup 10 index_of_byte dup 0 >= if nip else drop end end

#dap-ended [*] -> [*]
# The program is gone.
word dap-ended
    g_end_sig @ if "[ended by " g_end_sig @ signal_name str_cat "]\n" str_cat dap-console end
    json_new_object "exitCode" g_end_sig @ if g_end_sig @ 128 + else g_end_code @ end j-int "exited" dap-event
    0 "terminated" dap-event
end

#dap-can-go? [*, request, command | command_len] -> [* | flag]
# It can be made to run (else the request is answered with why not); the
# request's thread is looked at.
word dap-can-go?
    let m a n in
        g_text @ strbuf_reset drop
        g_pid @ not if m "the program is not running" dap-fail 0 ret end
        a n core-refuses? if m dap-said 0 ret end
        m "threadId" dap-arg json_int let num in
            num 256 * dap-look drop 0 g_frame!
            g_tid @ g_dap_tid @ != if g_tid @ thr-find let t:Thr in rip t.at! t.sig@ g_sig! end end
        end
        1
    end
end

#dap-run-with [*, request, command | command_len] -> [*]
# A request that is a command.
word dap-run-with
    let m a n in
        m a n dap-can-go? not if ret end
        m 0 dap-reply a n 0 dap-go
    end
end

#dap-by-insn? [* | request] -> [* | flag]
# Steps are to be instructions: asked for, or there are no lines.
word dap-by-insn? "granularity" dap-arg json_str "instruction" streq g_lines @ not or end

#dap-next-insn [*] -> [*]
# One instruction, a call as a whole.
word dap-next-insn
    1 g_ran! "step" reason
    rip rsp
    let r0 s0 in
        step-insn Stop.trap == if r0 s0 call-taken? if rsp peek s0 run-until drop end end
    end
end

#dap-back [*, request, command | command_len] -> [*]
# A request to go back.
word dap-back
    let m a n in
        m a n dap-can-go? not if ret end
        g_rc @ not if
            m "nothing is recorded: \"record\": true in the launch configuration records the program from its start, `record` in the console from where it is" dap-fail ret
        end
        m 0 dap-reply a n 0 dap-go
    end
end

#dap-pause [* | request] -> [*]
# (when it is stopped already there is nothing to do)
word dap-pause 0 dap-reply end

#dap-offer-back [*] -> [*]
# The client is told whether the program can be gone back in.
word dap-offer-back
    g_rc @ 0 != let on in
        on g_dap_recs @ == if ret end
        on g_dap_recs!
        json_new_object "capabilities" json_new_object "supportsStepBack" on j-bool json_set "capabilities" dap-event
    end
end

# ---------------------------------------------------------------------------
#  Errors
# ---------------------------------------------------------------------------

#dap-error-to [* | sb] -> [*, id, id_len | sb]
# What stopped the program: a name for it, and in words.
word dap-error-to
    let sb in
        g_dap_exc @ 1 == if
            g_text @ strbuf_len let from in
                g_sig @ signal_name put
                128 alloc let info in
                    g_core @ if info core-siginfo else PT_GETSIGINFO g_tid @ 0 info pt 0 == end
                    if g_sig @ info signal-why end
                    info 128 free
                end
                sb g_text @ strbuf_str from - swap from + swap strbuf_append sb!
                g_text @ from strbuf_truncate drop
            end
            g_sig @ signal_name sb ret
        end
        g_dap_exc @
        let b:Dbp in
            b.at@ b.atn@ match
                ["check"] =>
                    rip word-label "__l2_dstack_fail" streq if sb "the data stack has fewer cells than the word takes" strbuf_append
                    elif rip word-label "__rstack_fail" streq if sb "the word left the return stack changed" strbuf_append
                    else sb "a result does not fit in 64 bits (--check-overflow)" strbuf_append end
                    "runtime check" rot
                [_] =>
                    R_R12 reg peek let x in
                        sb b.at@ b.atn@ "uncaught" streq if "uncaught error: " else "error thrown: " end strbuf_append x error-to
                    end
                    b.at@ b.atn@ "uncaught" streq if "uncaught error" else "error" end rot
            end
        end
    end
end

#word-label [* | address] -> [*, addr | len]
# The label the code at the address is after ("": none of the checks').
word word-label
    let a in
        "__l2_dstack_fail __rstack_fail __l2_ov_fail" split_ws let l in
            3 for i in g_elf @ l i strlist_get elf_sym_find swap a == and if l i strlist_get ret end end
        end
        ""
    end
end

#error-to [*, sb | x] -> [* | sb]
# An error as throw has it (errno.sl): a record's message, or a number.
word error-to
    let sb x in
        x 65535 > if x peek 0x5252454c32 == else 0 end if
            sb x 16 + peek x 24 + peek
            let a n in a n text-there? if a n read-text let ta tn in ta tn strbuf_append ta tn str_free end else a n text-at-to end end
            x 8 + peek dup 1 != if swap " (" strbuf_append swap strbuf_append_int ")" strbuf_append else drop end ret
        end
        sb x strbuf_append_int
        x -4096 > x 4096 < and x 0 != and if
            x strerror let ta tn in ta tn "Unknown error" starts_with? not if " (" strbuf_append ta tn strbuf_append ")" strbuf_append end end
        end
    end
end

#dap-error-info [* | request] -> [*]
word dap-error-info
    let m in
        g_dap_exc @ 0 == g_pid @ 0 == or if m "no error stopped the program" dap-fail ret end
        g_dap_tid @ thr-find Thr.num@ 256 * dap-look drop
        128 strbuf_new dap-error-to
        let ia in_ sb in
            sb strbuf_str str_copy sb strbuf_free
            let ta tn in
                m json_new_object "exceptionId" ia in_ j-str "description" ta tn j-str
                "breakMode"
                g_dap_exc @ 1 == if "unhandled" else g_dap_exc @ let b:Dbp in b.at@ b.atn@ "throw" streq if "always" else "unhandled" end end end
                j-str
                "details" json_new_object "message" ta tn j-str "typeName" ia in_ j-str json_set
                dap-reply ta tn str_free
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Memory and instructions
# ---------------------------------------------------------------------------

#dap-address [* | request] -> [* | address]
word dap-address let m in m "memoryReference" dap-arg json_str parse_int drop m "offset" dap-arg json_int + end end

#dap-read-memory [* | request] -> [*]
word dap-read-memory
    let m in
        0 dap-look not if m "the program is not stopped" dap-fail ret end
        m dap-address m "count" dap-arg json_int 0 max 0x100000 min
        let a n in
            n strbuf_new 0
            let sb k in
                while k n < do
                    a k + 1 mem-load not if drop break end sb swap strbuf_append_char sb! k 1 + k!
                end
                sb strbuf_str base64_encode
                let ea en in
                    m json_new_object "address" 32 strbuf_new a hex-to j-sb
                    k n < if "unreadableBytes" n k - j-int end
                    "data" ea en j-str dap-reply ea en str_free sb strbuf_free
                end
            end
        end
    end
end

#dap-write-memory [* | request] -> [*]
word dap-write-memory
    let m in
        0 dap-look not if m "the program is not stopped" dap-fail ret end
        dap-fixed? if m g_why_not @ strbuf_str dap-fail ret end
        m dap-address m "data" dap-arg json_str base64_decode
        let a da dn ok in
            ok not if m "data is not base64" dap-fail ret end
            0 let k in
                while k dn < do a k + 1 da k + c@ mem-store not if break end k 1 + k! end
                k dn < m "allowPartial" dap-arg json_bool not and if m "the memory cannot be written there" dap-fail ret end
                m json_new_object "bytesWritten" k j-int dap-reply
            end
        end
    end
end

#dap-objdump [*, from | to] -> [* | lines]
# objdump's lines for the code from FROM to before TO (a strlist).
word dap-objdump
    let from to in
        "objdump" cmd_new "-d" cmd_arg "-w" cmd_arg "-M" cmd_arg "intel" cmd_arg
        "--start-address=0x" from g_bias @ - int>hex str_cat cmd_arg "--stop-address=0x" to g_bias @ - int>hex str_cat cmd_arg
        g_dap_argv @ json_len if g_dap_exe @ g_dap_exen @ else g_pid @ exe-of end cmd_arg
        dup cmd_output let c a n code in c cmd_free a n lines end
    end
end

global g_dap_exe                # the program's file
global g_dap_exen

#insn-line? [*, line | len] -> [*, address | ok]
# "  401000:<tab>48 89 e5 <tab>mov rbp,rsp"
word insn-line?
    let a n in
        a n 9 index_of_byte let k in
            k 2 < if 0 0 ret end
            a k 1 - + c@ ':' != if 0 0 ret end
            a k 1 - trim parse_hex
        end
    end
end

#dap-insn-node [*, line, line_len | address] -> [* | node]
word dap-insn-node
    let a n at in
        a n 9 split_char let f in
            json_new_object "address" 32 strbuf_new at hex-to j-sb
            "instructionBytes" f strlist_len 1 > if f 1 strlist_get trim else "" end j-str
            "instruction" f strlist_len 2 > if f 2 strlist_get trim else "(bad)" end j-str
            f strlist_free
        end
        at sym-find let k in
            k 0 >= if g_elf @ g_syms @ k da_get elf_sym_value at == if "symbol" g_names @ k strlist_get j-str end end
        end
        at row-start? if
            at line-of let f l in l if "location" f dap-source json_set "line" l dap-line j-int end end
        end
    end
end

#dap-disassemble [* | request] -> [*]
# From the start of a word before it on: only there it is known where an
# instruction starts.
word dap-disassemble
    let m in
        g_elf @ not if m "no program" dap-fail ret end
        m dap-address m "instructionOffset" dap-arg json_int m "instructionCount" dap-arg json_int 0 max 10000 min
        let base off count in
            base g_text_lo @ < base g_text_hi @ >= or if g_text_lo @ else base sym-find dup 0 < if drop g_text_lo @ else g_elf @ g_syms @ rot da_get elf_sym_value end end
            1
            let from back in
                # (enough words before it for those asked for)
                begin
                    0 off - 0 max 4 * from base swap - swap < from g_text_lo @ > and not if break end
                    from 1 - sym-find dup 0 < if drop break end
                    g_elf @ g_syms @ rot da_get elf_sym_value from!
                again
                from base off count + 0 max 15 * + 15 + g_text_hi @ min dap-objdump
                128 da_new 0
                let l at first in
                    l strlist_len for i in
                        l i strlist_get insn-line? let x ok in ok if at x g_bias @ + da_push i da_push at! end end
                    end
                    while first at da_len 2 / < if at first 2 * da_get base < else 0 end do first 1 + first! end
                    json_new_array
                    count for i in
                        first off + i + let k in
                            k 0 < k at da_len 2 / >= or if
                                json_new_object "address" 32 strbuf_new base off + i + 0 max hex-to j-sb "instruction" "" j-str "presentationHint" "invalid" j-str
                            else l at k 2 * 1 + da_get strlist_get at k 2 * da_get dap-insn-node end
                            json_push
                        end
                    end
                    l strlist_free at da_free
                    m "instructions" dap-reply-list
                end
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Starting
# ---------------------------------------------------------------------------

#dap-filter [*, list, name, name_len, label, label_len, text, text_len | on] -> [* | list]
word dap-filter
    let l na nn la ln ta tn on in
        l json_new_object "filter" na nn j-str "label" la ln j-str "description" ta tn j-str "default" on j-bool
        na nn "throw" streq if "supportsCondition" 1 j-bool "conditionDescription" "an expression; the error is on top: dup 2 ==" j-str end
        json_push
    end
end

#dap-initialize [* | request] -> [*]
word dap-initialize
    let m in
        m "linesStartAt1" dap-arg dup if json_bool not else drop 0 end g_dap_line0!
        m "columnsStartAt1" dap-arg dup if json_bool not else drop 0 end g_dap_col0!
        m "supportsRunInTerminalRequest" dap-arg json_bool g_dap_terms!
        "objdump" which nip nip
        let dis in
            m json_new_object
            "supportsConfigurationDoneRequest supportsFunctionBreakpoints supportsConditionalBreakpoints supportsHitConditionalBreakpoints supportsEvaluateForHovers supportsStepBack supportsSetVariable supportsSetExpression supportsExceptionInfoRequest supportTerminateDebuggee supportsLogPoints supportsReadMemoryRequest supportsWriteMemoryRequest supportsSteppingGranularity supportsInstructionBreakpoints supportsExceptionFilterOptions" split_ws
            let l in l strlist_len for i in l i strlist_get 1 j-bool end l strlist_free end
            "supportsDisassembleRequest" dis j-bool
            "exceptionBreakpointFilters" json_new_array
            "uncaught" "Uncaught errors" "Stops where an error is thrown that no try takes" 1 dap-filter
            "throw" "All errors thrown" "Stops at each throw" 0 dap-filter
            "check" "Failed checks" "Stops where a check of --debug fails: the data stack has no more cells, the return stack is not as it was, a result overflows" 1 dap-filter
            json_set dap-reply
            1 g_dap_recs!
        end
    end
end

#dap-abs [*, path | path_len] -> [*, addr | len]
# From the configuration's cwd.
word dap-abs
    let a n in
        n if a c@ 47 == if a n str_copy ret end end
        "cwd" dap-conf json_str dup 0 == if 2drop getcwd end a n path_join path_abs
    end
end

#dap-build [*, path | path_len] -> [*, addr, len | ok]
# A source file or a project built: the program's path (what the compiler said
# is for the console).
word dap-build
    let a n in
        g_dap_l2n @ if g_dap_l2 @ g_dap_l2n @ else "l2" end cmd_new "db" cmd_arg "--build" cmd_arg
        "buildArgs" dap-conf let l in l json_len for i in l i json_at json_str cmd_arg end end
        a n is_dir? if a n else a n cmd_arg "cwd" dap-conf json_str end
        let c da dn in
            dn if c da dn cmd_cwd c! end
            c cmd_capture
        end
        let oa on ea en code in
            ea en dap-console
            0 0 let pa pn in
                oa on lines let l in
                    l strlist_len for i in
                        l i strlist_get let la ln in
                            la ln "[l2 db] built " starts_with? if pn if pa pn str_free end la 14 + ln 14 - trim str_copy pn! pa!
                            elif ln if la ln dap-console-line end
                        end
                    end
                    l strlist_free
                end
                oa on str_free ea en str_free
                code 0 < if "cannot run the l2 command, which builds it: " put code strerror say
                elif pn 0 == if "it was not built: the console has the compiler's errors" say end
                pa pn code 0 == pn 0 > and
            end
        end
    end
end

#dap-launch [* | request] -> [*]
word dap-launch
    let m in
        g_dap_from @ if m "a program is debugged already" dap-fail ret end
        m json_to_str json_parse g_dap_launch!
        "noDebug" dap-conf json_bool g_dap_quiet!
        "program" dap-conf json_str
        let a n in
            n 0 == if m "launch: \"program\" is missing (a FILE.sl, a built program, or a project's directory)" dap-fail ret end
            a n dap-abs n! a!
            a n exists? not if "there is no " put a n say m dap-said ret end
            a n ".sl" ends_with? a n is_dir? or if a n dap-build not if 2drop m dap-said ret end n! a! end
            a n load not if m dap-said ret end
            dap-tell
            a n g_dap_exen! g_dap_exe!
            json_new_array a n dap-text json_push "args" dap-conf let l in l json_len for i in l i json_at json_str dap-text json_push end end g_dap_argv!
            a n cmd_new
            "args" dap-conf let l in l json_len for i in l i json_at json_str cmd_arg end end
            "env" dap-conf let e in
                e json_len for i in
                    e i json_key_at e i json_at
                    let ka kn v in v json_type JSON_NULL == if ka kn cmd_unset_env else ka kn v json_str cmd_env end end
                end
            end
            "cwd" dap-conf json_str dup if cmd_cwd else 2drop end
            g_prog!
        end
        "console" dap-conf json_str let ca cn in
            ca cn "integratedTerminal" streq ca cn "externalTerminal" streq or g_dap_terms @ and g_dap_term!
        end
        1 g_dap_from! 0 "initialized" dap-event
        # (answered once the program is started: configurationDone)
        g_dap_first @ if g_dap_first @ json_free end m json_to_str json_parse g_dap_first!
    end
end

global g_dap_first              # launch's request, until it is answered

#dap-attach [* | request] -> [*]
word dap-attach
    let m in
        g_dap_from @ if m "a program is debugged already" dap-fail ret end
        m json_to_str json_parse g_dap_launch!
        1 g_dap_attach! "" reason 0 g_ran!
        "core" dap-conf json_str
        let ca cn in
            cn if
                ca cn dap-abs "program" dap-conf json_str dup if dap-abs end core-open not if m dap-said ret end
                g_pid @ exe-of g_dap_exen! g_dap_exe!
            else
                "pid" dap-conf dup 0 == if drop "processId" dap-conf end
                let p in p json_type JSON_INT == if p json_int int>str else p json_str end end
                dup 0 == if 2drop m "attach: \"pid\" (a process) or \"core\" (a core file) is missing" dap-fail ret end
                cmd-attach g_pid @ not if m dap-said ret end
                g_pid @ exe-of str_copy g_dap_exen! g_dap_exe!
            end
        end
        dap-notes
        g_tid @ g_dap_tid! g_hide @ g_dap_hide!
        1 g_dap_from! dap-started 0 "initialized" dap-event
        g_dap_first @ if g_dap_first @ json_free end m json_to_str json_parse g_dap_first!
    end
end

#dap-notes [*] -> [*]
# Of what l2db said of the program, the lines that are news: it was built
# again, a source is newer.
word dap-notes
    g_text @ strbuf_str lines let l in
        l strlist_len for i in
            l i strlist_get let a n in
                a n "since" contains? a n "is there no more" contains? or a n "no line table" contains? or if a n dap-console-line end
            end
        end
        l strlist_free
    end
    g_text @ strbuf_reset drop
end

#dap-started [*] -> [*]
word dap-started
    g_dap_exe @ g_dap_exen @ let a n in
        json_new_object "name" a n path_base j-str "systemProcessId" g_pid @ j-int "isLocalProcess" 1 j-bool
        "startMethod" g_dap_attach @ if "attach" else "launch" end j-str "pointerSize" 64 j-int "process" dap-event
    end
end

#dap-first-reply [*] -> [*]
# launch or attach is answered.
word dap-first-reply g_dap_first @ dup if dup 0 dap-reply json_free else drop end 0 g_dap_first! end

#dap-configured [* | request] -> [*]
# The client has said all: the program goes.
word dap-configured
    0 dap-reply
    g_dap_from @ not if ret end
    g_text @ strbuf_reset drop 0 g_hit! 0 g_dap_exc! "" reason
    g_core @ if
        dap-first-reply dap-offer-back
        g_dap_tid @ thr-find look-at
        g_sig @ 0 != if "signal" else "pause" end reason dap-ran ret
    end
    g_dap_attach @ if
        dap-first-reply dap-offer-back
        "stopOnEntry" dap-conf json_bool if "entry" reason dap-ran else "continue" 0 dap-go end ret
    end
    "record" dap-conf json_bool if 1 g_rc_run! end
    g_dap_term @ not if dap-pipes end
    start not if
        g_dap_first @ if g_dap_first @ dap-said g_dap_first @ json_free 0 g_dap_first! end
        0 "terminated" dap-event ret
    end
    dap-first-reply dap-offer-back
    "stopOnEntry" dap-conf json_bool g_dap_quiet @ not and if
        dap-refs-clear 1 g_ran! "main" cmd-until
        g_why @ g_whyn @ "until" streq if "entry" reason end dap-ran
    else "continue" 0 dap-go end
end

#dap-disconnect [* | request] -> [*]
# The end: the program with it, when it was launched (or as asked).
word dap-disconnect
    let m in
        m "terminateDebuggee" dap-arg dup if json_bool else drop g_attached @ not end
        let kills in
            g_pid @ if
                kills if rc-kill-now 0 g_attached! g_core @ not if g_pid @ 9 kill ignore end kill-it else leave-it end
            end
            dap-drain
            m 0 dap-reply
            0 exit
        end
    end
end

# ---------------------------------------------------------------------------
#  The requests
# ---------------------------------------------------------------------------

#dap-request [* | request] -> [*]
# One, with the program stopped (or none there).
word dap-request
    let m in
        m "command" json_get json_str
        match
            ["initialize"] => m dap-initialize
            ["launch"] => m dap-launch
            ["attach"] => m dap-attach
            ["configurationDone"] => m dap-configured
            ["setBreakpoints"] => m dap-set-lines
            ["setFunctionBreakpoints"] => m dap-set-words
            ["setInstructionBreakpoints"] => m dap-set-insns
            ["setExceptionBreakpoints"] => m dap-set-errors
            ["threads"] => m dap-threads
            ["stackTrace"] => m dap-stack
            ["scopes"] => m dap-scopes
            ["variables"] => m dap-variables
            ["setVariable"] => m dap-set-variable
            ["setExpression"] => m dap-set-expression
            ["evaluate"] => m dap-evaluate
            ["exceptionInfo"] => m dap-error-info
            ["continue"] =>
                m "continue" dap-can-go? if
                    m json_new_object "allThreadsContinued" 1 j-bool dap-reply "continue" 0 dap-go
                end
            ["next"] =>
                m dap-by-insn? if
                    m "next" dap-can-go? if
                        m 0 dap-reply dap-refs-clear g_text @ strbuf_reset drop 0 g_hit! 0 g_dap_exc! 0 g_ctl_pause!
                        dap-next-insn dap-ran
                    end
                else m "next" dap-run-with end
            ["stepIn"] => m m dap-by-insn? if "stepi" else "step" end dap-run-with
            ["stepOut"] => m "finish" dap-run-with
            ["stepBack"] => m m dap-by-insn? if "rstepi" else "rnext" end dap-back
            ["reverseContinue"] => m "rcontinue" dap-back
            ["pause"] => m dap-pause
            ["readMemory"] => m dap-read-memory
            ["writeMemory"] => m dap-write-memory
            ["disassemble"] => m dap-disassemble
            ["disconnect"] => m dap-disconnect
            [_] => m "l2db does not know the request " m "command" json_get json_str str_cat dap-fail
        end
    end
end

#dap-while [*] -> [*]
# The messages that came while the program runs.
word dap-while
    begin
        dap-next
        let m in
            m 0 == if ret end
            m "type" json_get json_str "request" streq not if m json_free continue end
            m "command" json_get json_str
            match
                ["pause"] => 1 g_ctl_pause! ctl-ask-stop m 0 dap-reply m json_free
                ["threads"] => m dap-threads m json_free
                ["disconnect"] => m dap-disconnect
                [_] =>
                    m "command" json_get json_str let a n in
                        a n "set" starts_with? a n "Breakpoints" ends_with? and if g_dap_wait @ m da_push g_dap_wait! ctl-ask-stop
                        else m "notStopped" dap-fail m json_free end
                    end
            end
        end
    again
end

#dap-later [*] -> [*]
# The requests that waited for the program to stop.
word dap-later
    begin
        g_dap_wait @ da_len 0 == if ret end
        g_dap_wait @ 0 da_remove nip
        g_text @ g_ran @ g_why @ g_whyn @ g_hit @
        let m text ran why whyn hit in
            256 strbuf_new g_text!
            m dap-request m json_free
            g_text @ strbuf_free text g_text! ran g_ran! why g_why! whyn g_whyn! hit g_hit!
        end
    again
end

#dap-main [*] -> [* | code]
# l2db --dap [L2]
word dap-main
    argc 2 > if 2 arg g_dap_l2n! g_dap_l2! end
    1 g_dap! 0 g_in! 1 g_out!
    8 da_new g_dap_held! 8 da_new g_dap_wait! 16 da_new g_dap_bps! 64 da_new g_dap_refs!
    16 alloc dup 0 ! dup 8 + 0 ! g_dap_fds! 16 alloc dup 0 ! dup 8 + 0 ! g_dap_ends!
    16 alloc dup 64 strbuf_new ! dup 8 + 64 strbuf_new ! g_dap_part!
    ctl-start
    begin
        dap-later
        dap-next
        let m in
            m if
                m "type" json_get json_str "request" streq if g_text @ strbuf_reset drop m dap-request end
                m json_free continue
            end
        end
        g_poll @ g_events @ 4 -1 poller_wait
        for i in
            g_events @ i poll_event nip match
                [0] => ctl-read
                [1] => begin g_sigfd @ signalfd_read 0 <= if break end again
                [4] => 0 dap-output
                [5] => 1 dap-output
                [_] => begin g_intfd @ signalfd_read 0 <= if break end again
            end
        end
    again
end
