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

# The numbers of a session, a window, a pane: they stay the same as long as it
# is there.
kind Session int
kind Window int
kind Pane int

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
global __file                   # where the file's own code is: a str
global __file_len
global __line
global __whole                  # the last line that began with an empty stack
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
            s.len for i in s.ptr i + u8@ let ch in ch '\'' == if sb "'\\''" strbuf_append else sb ch strbuf_append_char end sb! end end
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
# What the mouse does has a name too, for bind-root: MouseDown, MouseUp, each
# with the button 1 to 3, WheelUp or WheelDown, then Pane, Status or Border:
# `"MouseDown3Pane"`; this-pane is then the one that the mouse is on.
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

#type-text [*, p:Pane | text:str] -> [*]
# The text for the program in the pane: `this-pane "make\r" type-text`.
word type-text let p s:str in MuxWire.type __begin let sb at in sb p as int mux_wire_int s mux_wire_str at end __ask __must end end

#run [* | command:str] -> [*]
# A command of the shell in a new pane.
word run let s:str in s mux-quoted let q:str in "split-window " q str_cat q str_free end mux end end

#on [*, event:str | q:Quot] -> [*]
# Runs it whenever that happens; nothing waits for it.  this-session,
# this-window and this-pane say where (one that was closed has only its number
# left), cmd-arg has the name or the text:
#   session-created session-closed session-renamed
#   window-created window-closed window-renamed window-selected
#   pane-created (cmd-arg: its command) pane-closed pane-selected
#   client-attached client-detached client-resized
#   activity (a program wrote something: once a second for a pane) bell
#   copied (cmd-arg: the text)
word on let name:str q in MuxWire.on __begin let sb at in sb name mux_wire_str q __keep mux_wire_int at end __ask __must end end

#status-part [*, name:str, ms:int | q:Quot] -> [*]
# A part of the status line, `#{name}` in status-left, status-right and every
# other format: what q [*] -> [* | text:str] gives, now and every so many milliseconds.
# The text can have styles, `#[fg=red]`; a `#` of its own is `##`.
word status-part
    let name:str ms q in
        name str_copy let name:str in
            q( name q | name q @ __part ) let one in
                one qcall
                ms one every
            end
        end
    end
end

#__part [*, name:str | q:Quot] -> [*]
word __part
    let name:str q in
        q qcall let text:str in
            MuxWire.part __begin let sb at in sb name mux_wire_str text mux_wire_str at end __ask __must
        end
    end
end

# ---------------------------------------------------------------------------
#  Sessions, windows and panes
# ---------------------------------------------------------------------------

#__number [* | s:str] -> [* | n:int]
# Of `$1`, `@2`, `%3`; -1 for none.
word __number let s:str in s rtrim s! s.len 2 < if -1 else s.ptr 1 + s.len 1 - parse_int not if drop -1 end end end end

#__ask_number [*, now:int | name:str] -> [* | n:int]
# The number of the call's, or of what the user looks at.
word __ask_number
    let now name:str in
        __call @ if now ret end
        "display-message -p " name str_cat let q:str in
            q mux-out let s:str in s __number s str_free end
            q str_free
        end
    end
end

#this-session [*] -> [* | s:Session]
# Where the key was pressed, the command given, or what the event is about;
# else what the user looked at last.  -1: an event that is about none.
word this-session __session @ "#{session_id}" __ask_number as Session end

#this-window [*] -> [* | w:Window]
word this-window __window @ "#{window_id}" __ask_number as Window end

#this-pane [*] -> [* | p:Pane]
word this-pane __pane @ "#{pane_id}" __ask_number as Pane end

#__numbers [* | command:str] -> [* | l:ptr]
# The numbers that the lines of an answer are.
word __numbers
    let q:str in
        q mux-out let s:str in
            8 da_new s lines let l one in
                one strlist_len for i in l one i strlist_get __number da_push l! end
                one strlist_free s str_free q str_free
                l
            end
        end
    end
end

#sessions [*] -> [* | l:ptr]
# All of them, in a dyn_arr: `sessions let l in l da_len for i in l i da_get ... end end`.
word sessions "list-sessions -F #{session_id}" str_copy __numbers end

#windows [* | s:Session] -> [* | l:ptr]
word windows as int "list-windows -t $%d -F #{window_id}" sprintf __numbers end

#panes [* | w:Window] -> [* | l:ptr]
word panes as int "list-panes -t @%d -F #{pane_id}" sprintf __numbers end

#__told_of [*, kind:str, n:int | what:str] -> [* | s:str]
word __told_of
    let kind:str n what:str in
        what mux-quoted let q:str in
            kind n q "display-message -p -t %s%d %s" sprintf let line:str in
                line mux-out let s:str in
                    s rtrim str_copy s str_free
                end
                line str_free
            end
            q str_free
        end
    end
end

#session-format [*, s:Session | what:str] -> [* | text:str]
# A text about it, as in the status line: `this-session "#S has #{session_windows}" session-format`
# (a new string).
word session-format let s what:str in "$" s as int what __told_of end end

#window-format [*, w:Window | what:str] -> [* | text:str]
# The same of a window: `"#W"`, `"#{window_index}"`.
word window-format let w what:str in "@" w as int what __told_of end end

#pane-format [*, p:Pane | what:str] -> [* | text:str]
# The same of a pane: `"#{pane_current_path}"`, `"#{pane_current_command}"`,
# `"#{pane_title}"`, `"#{pane_width}"`.
word pane-format let p what:str in "%" p as int what __told_of end end

#pane-text [* | p:Pane] -> [* | text:str]
# What is on its screen, without the empty lines at the end (a new string).
word pane-text as int "capture-pane -p -t %%%d" sprintf __trimmed end

#pane-history [* | p:Pane] -> [* | text:str]
# The same with all the lines that went off its top.
word pane-history as int "capture-pane -p -S - -t %%%d" sprintf __trimmed end

#__trimmed [* | command:str] -> [* | text:str]
# (frees the command)
word __trimmed
    let q:str in q mux-out let s:str in s rtrim str_copy s str_free end q str_free end
end

#__made [* | line:str] -> [* | n:int]
# Runs the command (freed), which answers with a number.
word __made let q:str in q mux-out let s:str in s __number s str_free end q str_free end end

#new-session [*, name:str | dir:str] -> [* | s:Session]
# A session with one window, in that directory; nobody is shown it yet.
word new-session
    let name:str dir:str in
        name mux-quoted dir mux-quoted let n:str d:str in
            n d "new-session -d -P -F #{session_id} -s %s -c %s" sprintf __made as Session
            n str_free d str_free
        end
    end
end

#__options [* | how:str] -> [* | how:str]
# As they are: a name alone would be taken for the command.
word __options
    let how:str in
        how trim let t:str in t.len 0 != if t.ptr u8@ '-' != if how "%s: options are wanted here, -n gives a window its name" sprintf throw_msg end end end
        how
    end
end

#new-window [*, s:Session, how:str | command:str] -> [* | w:Window]
# Another window of it, with the shell or that command; it is not shown yet.
# how are the options of the command new-window, `"-n logs -c /var/log"`.
word new-window
    let s how:str command:str in
        command.len if command mux-quoted else "" str_copy end let c_:str in
            s as int how __options c_ "new-window -d -P -F #{window_id} -t $%d: %s %s" sprintf __made as Window
            c_ str_free
        end
    end
end

#new-pane [*, beside:Pane, how:str | command:str] -> [* | p:Pane]
# The pane split: how are the options of split-window, `"-h -l 30%"` (beside
# it, that wide), `"-d"` (the other one stays the active one), `"-c /tmp"`.
word new-pane
    let beside how:str command:str in
        command.len if command mux-quoted else "" str_copy end let c_:str in
            beside as int how __options c_ "split-window -P -F #{pane_id} -t %%%d %s %s" sprintf __made as Pane
            c_ str_free
        end
    end
end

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
# it wrote to stdout and its exit code: `"date" q( let out:str code in ... end ) run-out`.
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

#_mux_at [*, file:str | line:int] -> [*]
# Before each line of the file's own code: where it is.
word _mux_at
    __line! __file_len! __file!
    depth __bottom @ == if __line @ __whole! end
end

#_mux_piece [*] -> [*]
# After it: it has taken nothing that is not there.
word _mux_piece
    depth __bottom @ < if "a word gets less than it takes" throw_msg end
end

#mux-failed [* | err] -> [*]
# An error in the file's own code.
word mux-failed
    err_msg let why:str in
        "L2MUX_ONCE" getenv nip nip if why eputs else __file @ __file_len @ __line @ why "%s:%d: %s\n" eprintf end
    end
    1 exit
end

#mux-check [*] -> [*]
# When the file's own code is over: nothing is left of it.
word mux-check
    depth __bottom @ - let n in
        n 0 > "L2MUX_ONCE" getenv nip nip and if
            # (`l2 CODE` shows what it leaves)
            n for i in n 1 - i - pick puti i 1 + n < if " " write_buf end end "" puts
            n for drop end 0 n!
        end
        # (from the last line on that began with nothing left)
        n if __whole @ __line! "this leaves something that nobody takes" throw_msg end
    end
end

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

#__mux_place [* | name] -> [* | text]
# Where the code is: the file and the line, two literals; "" when it is in no
# file (this word's own call).
word __mux_place
    ct-definition-candidates 0 list-get "source-origin" map-get drop let o in
        o nil? if "" ret end
        o source-origin-path "/" string-split list-last repr " " string-append o source-origin-start-line int>string string-append
    end
end
compile-only

#_mux_main [*] -> [*]
# At the end of the program: main, made of the code outside of its words.
word _mux_main
    "main" ct-definition-get-by-name if
        "error" "script-main" "parser_error" nil "what imports mux_api.sl is a script of l2 mux and has no main: its code outside of words is what runs"
        5 pick "source-origin" map-get drop list-new diagnostic-new ct-diagnostic-raise
    end drop
    list-new ct-parser-current let l at in
        l at "word main mux-begin try" __mux_tokens
        ct-parser-top-code dup list-length for i in
            dup i list-get let name in
                name __mux_place let place in
                    place "" string-equal? not if l at place " _mux_at " string-append name string-append " _mux_piece" string-append __mux_tokens drop end
                end
            end
        end drop
        at "mux-check catch mux-failed end mux-end 0 end" __mux_tokens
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
