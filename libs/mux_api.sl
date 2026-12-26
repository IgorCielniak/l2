# mux_api - the language of `l2 mux`'s configuration and scripts
#
#   # ~/.config/l2/mux.sl
#   import libs/mux_api.sl
#
#   "prefix" "C-a" set
#   "|" q( "split-window -h" mux ) bind
#   "M-Left" q( "select-pane -L" mux ) bind-root
#   "hello" q( "hello " cmd-arg str_cat message ) command    # :hello YOU
#   "~/.tmux.conf" source-tmux
#
# Such a file is a program: what is written outside of its words runs from
# top to bottom when the server starts (or reads it again), then the program
# waits, and what was given to a key, a command or a clock runs when it is
# time.  A file that only sets things ends at once; what it set stays.
#
# It is a process of its own that talks to the server (mux_wire.sl): the
# shells never wait for it, and when it crashes or does not come back the
# server ends it, takes back what it made and says so.  Each piece has 5
# seconds; what takes longer is for run-out, which does not wait.
#
# An error that is thrown (except.sl) in a key's or a command's code is shown
# as a message, and the script goes on.  One in the file's own code ends it,
# and all it had done is taken back.

import stdlib.sl
import linux.sl
import str.sl
import strbuf.sl
import fmt.sl
import hma.sl
import io.sl
import fs.sl
import dyn_arr.sl
import quot.sl
import except.sl
import fault.sl
import process.sl
import time.sl
import evloop.sl
import mux_wire.sl

const MUX_SCRIPT_S 5            # so long a piece of it may run

global __fd                     # the socket
global __loop
global __quots                  # what keys, commands and clocks run: a dyn_arr, by number
global __waiting                # calls that came while an answer was awaited: their messages
global __in                     # strbufs: what came and is no whole message yet,
global __out                    # and the message that is made
global __call                   # the server's number of the call that runs, 0: none
global __session                # what it is about: numbers, -1: nothing
global __window
global __pane
global __text                   # its text (a str's cells)
global __text_len
global __bottom                 # how deep the stack is where the file begins
global __clocks                 # how many timers and programs there are to wait for
global __depth                  # a handler runs

# ---------------------------------------------------------------------------
#  The server
# ---------------------------------------------------------------------------

#__lost [*] -> [*]
# The server is gone, and so is what this was for.
word __lost 0 exit end

#__send [* | sb:ptr] -> [*]
word __send
    strbuf_str let s:str in
        while s.len do
            __fd @ s.ptr s.len 0x4000 0 0 syscall.sendto let n in
                n EINTR neg == if continue end
                n 0 <= if __lost end
                s.ptr n + s.len n - s!
            end
        end
    end
end

#__begin [* | kind:MuxWire] -> [*, sb:ptr | at:int]
word __begin let kind in __out @ strbuf_reset kind mux_wire_begin let sb at in sb __call @ mux_wire_int at end end end

#__receive [*] -> [*]
# Waits for more of what the server says.
word __receive
    4096 halloc let b in
        begin __fd @ b 4096 syscall.read let n in n EINTR neg == if continue end n 0 <= if __lost end __in @ b n strbuf_append __in! break end again
        b hfree
    end
end

#__next [*] -> [*, kind:int, body:str | some:flag]
# The next whole message, taken out (a new string).
word __next
    __in @ strbuf_str let all:str in
        all mux_wire_next let kind body:str whole in
            whole 0 < if __lost end
            whole 0 == if 0 "" 0 ret end
            body str_copy all.ptr whole + all.len whole - str_copy let mine:str rest:str in
                __in @ strbuf_reset rest strbuf_append __in! rest str_free
                kind mine 1
            end
        end
    end
end

#__ask [*, sb:ptr | at:int] -> [*, answer:str | ok:flag]
# Sends the message and waits for the answer (a new string); calls that come
# meanwhile wait.
word __ask
    mux_wire_end __send
    begin
        __next let kind body:str some in
            some not if __receive continue end
            kind as MuxWire MuxWire.answer == if
                body mux_wire_take_int mux_wire_take_str 2drop let ok text:str in
                    text str_copy ok
                end
                body str_free ret
            end
            # (a call: kept until this one is over)
            __waiting @ body.ptr da_push body.len da_push __waiting!
        end
    again
end

#__must [*, answer:str | ok:flag] -> [*]
# The answer is only of interest when it is an error, which is thrown.
word __must let s:str ok in ok not if s rtrim throw_msg end s str_free end end

#mux [* | command:str] -> [*]
# Runs a command of the multiplexer, as at `:`; an error of it is thrown.
word mux let s:str in MuxWire.command __begin let sb at in sb s mux_wire_str at end __ask __must end end

#mux-out [* | command:str] -> [* | out:str]
# The same, and what the command answers (a new string).
word mux-out
    let s:str in
        MuxWire.command __begin let sb at in sb s mux_wire_str at end __ask let out:str ok in
            ok not if out rtrim throw_msg end
            out
        end
    end
end

#set [*, option:str | value:str] -> [*]
# Gives an option its value, for all sessions and windows.  (For one of them:
# `"set -t work status off" mux`.)
word set
    let name:str value:str in
        value mux-quoted let q:str in "set -g -- " name str_cat " " str_cat q str_cat q str_free end mux
    end
end

#mux-quoted [* | word:str] -> [* | quoted:str]
# One word of a command, whatever is in it (a new string).
word mux-quoted
    let s:str in
        s.len 2 + strbuf_new '\'' strbuf_append_char let sb in
            s.len for i in s.ptr i + c@ let ch in ch '\'' == if sb "'\\''" strbuf_append else sb ch strbuf_append_char end sb! end end
            sb '\'' strbuf_append_char strbuf_detach
        end
    end
end

#source-tmux [* | path:str] -> [*]
# Reads a file of tmux's commands, such as a tmux.conf.  What is wrong in it
# is shown, and the rest counts.
word source-tmux
    let path:str in
        path mux-quoted let q:str in
            MuxWire.command __begin let sb at in sb "source-file " q str_cat mux_wire_str at end __ask let out:str ok in
                ok not if out rtrim error end
                out str_free
            end
            q str_free
        end
    end
end

# ---------------------------------------------------------------------------
#  Keys and commands
# ---------------------------------------------------------------------------

#__keep [* | q:Quot] -> [* | id:int]
word __keep let q in __quots @ da_len __quots @ q da_push __quots! end end

#__bind [*, table:str, repeat:flag, key:str | q:Quot] -> [*]
word __bind
    let table:str repeat key:str q in
        MuxWire.bind __begin let sb at in sb table mux_wire_str key mux_wire_str repeat mux_wire_int q __keep mux_wire_int at end __ask __must
    end
end

#bind [*, key:str | q:Quot] -> [*]
# The key after the prefix: `"|" q( "split-window -h" mux ) bind`.  Its name
# is as in list-keys: a character, `C-x`, `M-x`, `S-Left`, `F5`, `Space`.
word bind let key:str q in "prefix" 0 key q __bind end end

#bind-repeat [*, key:str | q:Quot] -> [*]
# The same for a key that may come again without the prefix, for a while.
word bind-repeat let key:str q in "prefix" 1 key q __bind end end

#bind-root [*, key:str | q:Quot] -> [*]
# The key without the prefix: the programs do not get it any more.
word bind-root let key:str q in "root" 0 key q __bind end end

#bind-copy [*, key:str | q:Quot] -> [*]
# The key while a pane looks back, with vi's keys and with Emacs's.
word bind-copy let key:str q in "copy-mode-vi" 0 key q __bind "copy-mode" 0 key q __bind end end

#command [*, name:str | q:Quot] -> [*]
# Defines a command: `:NAME ARG` and, in a shell, `l2 mux NAME ARG` (cmd-arg
# is what follows the name).  What it prints is its answer.
word command
    let name:str q in MuxWire.define __begin let sb at in sb name mux_wire_str q __keep mux_wire_int at end __ask __must end
end

#cmd-arg [*] -> [* | text:str]
# What followed the name of the command that runs.
word cmd-arg __text @ __text_len @ end

#__doc [*, table:str, name:str | text:str] -> [*]
word __doc
    let table:str name:str text:str in
        MuxWire.doc __begin let sb at in sb table mux_wire_str name mux_wire_str text mux_wire_str at end __ask __must
    end
end

#key-doc [*, key:str | text:str] -> [*]
# What list-keys says of a key that the script binds.
word key-doc let key:str text:str in "key" key text __doc end end

#command-doc [*, name:str | text:str] -> [*]
# What list-commands says of a command of the script's.
word command-doc let name:str text:str in "command" name text __doc end end

# ---------------------------------------------------------------------------
#  What the user sees, and what programs get
# ---------------------------------------------------------------------------

#__say [*, text:str | how:MuxSaid] -> [*]
word __say
    let text:str how in MuxWire.say __begin let sb at in sb how as int mux_wire_int text mux_wire_str at end __ask __must end
end

#message [* | text:str] -> [*]
# Shows the text in the status line for a while.
word message MuxSaid.message __say end

#error [* | text:str] -> [*]
# The same for what went wrong.
word error MuxSaid.error __say end

#keys [* | names:str] -> [*]
# The keys, as if the user typed them: `"C-b %" keys`.
word keys let s:str in MuxWire.keys __begin let sb at in sb s mux_wire_str at end __ask __must end end

#type [* | text:str] -> [*]
# The text for the program in the pane: `"make\r" type`.
word type let s:str in MuxWire.type __begin let sb at in sb 0 mux_wire_int s mux_wire_str at end __ask __must end end

#run [* | command:str] -> [*]
# A command of the shell in a new pane.
word run let s:str in s mux-quoted let q:str in "split-window " q str_cat q str_free end mux end end

# ---------------------------------------------------------------------------
#  Later
# ---------------------------------------------------------------------------

#__clock_ends [*] -> [*]
word __clock_ends -1 __clocks+! end

#after [*, ms:int | q:Quot] -> [*]
# Runs it once, so many milliseconds from now.
word after
    let ms q in
        1 __clocks+!
        __loop @ ms 0 q( q | drop __clock_ends 0 "" q @ __handle ) ev_timer drop
    end
end

#every [*, ms:int | q:Quot] -> [*]
# Runs it again and again, the first time after as long.
word every
    let ms q in
        1 __clocks+!
        __loop @ ms 1 max ms 1 max q( q | drop 0 "" q @ __handle ) ev_timer drop
    end
end

#run-out [*, command:str | q:Quot] -> [*]
# Runs a command of the shell and, when it has ended, the quotation with what
# it wrote and its exit code: `"date" q( let out:str code in ... end ) run-out`.
# Nothing waits for it.
word run-out
    let line:str q in
        "l2mux" drop 1 syscall.memfd_create as Fd let out in
            "/bin/sh" cmd_new "-c" cmd_arg line cmd_arg cmd_tied let cmd in
                "/dev/null" O_RDWR O_CLOEXEC bor 0 open_file let null in
                    cmd null out null cmd_spawn_fds null close ignore
                end
                cmd cmd_free
            end let pid in
                pid 0 < if out close ignore pid throw end
                1 __clocks+!
                __loop @ pid q( q out | q @ out @ as Fd __ran ) ev_child drop
            end
        end
    end
end

#__ran [*, code:int, q:Quot | out:Fd] -> [*]
word __ran
    let code q out in
        __clock_ends
        out 0 0 syscall.lseek drop
        out fd_read_all ignore let text:str in
            out close ignore
            0 "" q( text code q | text code @ q @ qcall ) let all in all __handle all qfree end
            text str_free
        end
    end
end

# ---------------------------------------------------------------------------
#  Running what was given
# ---------------------------------------------------------------------------

#_mux_fault [* | sig:int] -> [*]
# A fault in a handler's code ends that code, as an error does.
word _mux_fault
    let sig in
        sig sig_unblock drop
        hlock_reset
        "it faulted: " fault_stack let s:str in s.len if s " overflow" str_cat else sig signal_name end end str_cat let t:str in
            __depth @ if t throw_msg end
            t eputs 1 exit
        end
    end
end
callback void _mux_fault(int sig)

#__handle [*, call:int, text:str | q:Quot] -> [*]
# Runs it for a call of the server's (0: none), and then those that came
# meanwhile.  An error is shown.
word __handle
    let call text:str q in
        call __call! text __text_len! __text! 1 __depth!
        call 0 == if -1 __session! -1 __window! -1 __pane! end
        MUX_SCRIPT_S syscall.alarm drop
        "" 1 let why:str ok in
            depth let d in
                try q qcall catch err_msg str_copy why! 0 ok! end
                while depth d > do drop end
            end
            0 __depth!
            0 syscall.alarm drop
            # (the one who asked is told what went wrong, else the user)
            call if MuxWire.done __begin let sb at in sb ok mux_wire_int why mux_wire_str at mux_wire_end __send end
            elif ok not if try why error catch drop end end
            ok not if why str_free end
        end
        0 __call! "" __text_len! __text!
    end
end

#__called [* | body:str] -> [*]
# CALL.
word __called
    let body:str in
        body mux_wire_take_int let call r1:str in r1 mux_wire_take_int let id r2:str in
            r2 mux_wire_take_int r2! __session! r2 mux_wire_take_int r2! __window! r2 mux_wire_take_int r2! __pane!
            r2 mux_wire_take_str 2drop let text:str in
                id __quots @ da_len u< if call text __quots @ id da_get __handle end
            end
        end end
        body str_free
    end
end

#__serve_calls [*] -> [*]
# All that has come.
word __serve_calls
    begin
        __waiting @ da_len if
            __waiting @ 0 da_get __waiting @ 1 da_get let s:str in
                __waiting @ 0 da_remove drop 0 da_remove drop __waiting!
                s __called
            end
        else
            __next let kind body:str some in
                some not if break end
                kind as MuxWire MuxWire.call == if body __called else body str_free end
            end
        end
    again
end

#mux-begin [*] -> [*]
# What the program does before the file's own code.
word mux-begin
    "L2MUX_SCRIPT" getenv let id:str given in
        given not if "this is a script of l2 mux: `l2 mux source-file FILE` reads it, and ~/.config/l2/mux.sl is read by itself" eputs 2 exit end
        # (its programs are not to have it)
        id parse_int drop dup __fd! F_SETFD FD_CLOEXEC syscall.fcntl 0 < if "the server is not there" eputs 2 exit end
    end
    ev_new __loop! 16 da_new __quots! 8 da_new __waiting! 256 strbuf_new __in! 256 strbuf_new __out!
    stack_guard ignore
    4 7 8 11 4 for _mux_fault.cb signal_handle_fault ignore end                 # ILL BUS FPE SEGV
    MUX_SCRIPT_S syscall.alarm drop
    depth __bottom!
end

#_mux_piece [*, ... | text:str] -> [*]
# After each piece of the file's own code, which begins like this: it takes
# nothing that is not there, and leaves nothing.
word _mux_piece
    let text:str in
        depth __bottom @ - let n in
            n 0 == if ret end
            n 0 < if "something here takes more than there is: " else "something here leaves what nobody takes: " end text str_cat throw_msg
        end
    end
end

#mux-failed [* | err] -> [*]
# An error in the file's own code.
word mux-failed err_msg eputs 1 exit end

#mux-end [*] -> [*]
# After it: the calls and clocks, for as long as there may be any.
word mux-end
    0 syscall.alarm drop
    __quots @ da_len __clocks @ bor 0 != let stays in
        MuxWire.ready __begin let sb at in sb stays mux_wire_int at end mux_wire_end __send
        stays not if ret end
    end
    __loop @ __fd @ as Fd EPOLLIN q( drop __receive __serve_calls ) ev_on_fd drop
    # (some may have come already)
    __serve_calls
    begin
        __loop @ -1 ev_run_once drop
        __waiting @ da_len if __serve_calls end
    again
end

# ---------------------------------------------------------------------------
#  The file's own code
# ---------------------------------------------------------------------------

#__mux_tokens [*, list, at | text] -> [* | list]
# The words of a text at the list's end, all where the token is.
word __mux_tokens
    let l at text in
        l text at token-origin source-origin-path ct-tokenizer-run dup list-length for i in dup i list-get token-lexeme let w in l at w token-with-lexeme list-append drop end end drop
    end
end
compile-only

#__mux_said [* | name] -> [* | text]
# How the code begins, as a literal.
word __mux_said
    ct-definition-source-by-name if string-strip "\n" string-split 0 list-get string-strip else drop "" end repr
end
compile-only

#_mux_main [*] -> [*]
# At the end of the program: main, made of the code outside of its words.
word _mux_main
    "main" ct-definition-get-by-name if
        "error" "script-main" "parser_error" nil "a script of l2 mux has no main: its code outside of words is what runs"
        5 pick "source-origin" map-get drop list-new diagnostic-new ct-diagnostic-raise
    end drop
    list-new ct-parser-current let l at in
        l at "word main mux-begin try" __mux_tokens
        ct-parser-top-code dup list-length for i in
            dup i list-get let name in
                l at name " " string-append name __mux_said string-append " _mux_piece" string-append __mux_tokens drop
            end
        end drop
        at "catch mux-failed end mux-end 0 end" __mux_tokens
        ct-parser-inject
    end
end
immediate
compile-only

#_mux_files [* | event] -> [*]
# The files it is made of, for the server to see when one has changed.
word _mux_files
    drop
    "L2MUX_FILES" getenv if cells>string else 2drop "" end let path in
        path "" string-equal? not if
            "" ct-program-files dup list-length for i in dup i list-get rot swap string-append "\n" string-append swap end drop
            path swap ct-file-write drop
        end
    end
end
compile-only

#__mux_on [*] -> [*]
word __mux_on
    ct-parser-top-code drop
    list-new ct-parser-current "_mux_main" token-with-lexeme list-append ct-parser-inject-end
    ct-program-events? if "program.checked" "_mux_files" nil ct-event-subscribe drop end
end
compile-only
compile-time __mux_on
