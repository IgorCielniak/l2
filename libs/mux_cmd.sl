# mux_cmd - the commands of `l2 mux` and the keys they are bound to
#
#   m mux_commands                              # the keys as they are at first
#   m c_ "split-window -h" mux_run              # for a client: a message on errors
#   m c_ "\x02%" ... mux_input                  # bytes the client's terminal sent
#
# A command is what tmux's is, by its name or its short one: a line has
# several with `;` between them, words in '...' or "...", a comment after `#`.
# Keys, the prompt, the configuration and the shell (mux_net.sl) all go
# through here.
#
#   "kill-pane" "killp" "at:" "[-a] [-t pane]" 0 0 &__do_kill_pane mux_command
#
# adds one: its names, its options (a `:` after those that take a value), what
# the help says, how many words may follow, and the word that does it, called
# with a MuxCall.

import stdlib.sl
import hma.sl
import str.sl
import strs.sl
import strbuf.sl
import dyn_arr.sl
import enum.sl
import fs.sl
import errno.sl
import process.sl
import encoding.sl
import ./vt.sl
import ./tui.sl
import ./mux_layout.sl
import ./mux_keys.sl
import ./mux.sl
import ./mux_format.sl
import ./mux_copy.sl
import ./mux_draw.sl

# ---------------------------------------------------------------------------
#  A call of a command
# ---------------------------------------------------------------------------

struct MuxCall
    field m Mux*
    field c MuxClient*          # whose key it was, or the shell's (without a session); may be 0
    field s MuxSession*         # what it is about, unless -t says otherwise
    field w MuxWindow*
    field p MuxPane*
    field out ptr               # a strbuf: what the shell prints, or a message shows
    field errors ptr            # and one for what went wrong in a file
    field failed flag
    field words ptr             # a strlist: the command and what follows
    field first i64             # the first word that is no option
    field opts ptr 128          # an option's value (the address of its string), 1 for one without
    field command ptr
    field deep i64              # commands that run commands
    field attach MuxSession*     # the session the shell is to show from now on (mux_net.sl)
    field file flag             # a line of a file
    field shell flag            # from the shell or a file: no client to ask or to show things
    field cwd str               # where the shell is
    field env str               # and its environment, NAME=value, each ended by a 0
    field tty flag              # it is on a terminal, of that size
    field rows i64
    field cols i64
    field wait MuxWait*         # what it answers comes later (mux_wait), 0: no
end

# An answer that something else gives, later: a script.  It is over when all
# that hold it have said so (mux_wait_end).
struct MuxWait
    field m Mux*
    field holds i64
    field out ptr               # a strbuf
    field failed flag
    field client i64            # whom it is shown to, 0: nobody
    field done WordAddr         # or what gets it: [w:MuxWait] -> []
    field data ptr
end

#mux_wait [* | k:MuxCall] -> [* | w:MuxWait]
# The call is answered later: its MuxWait, held once more (and by the call,
# until mux_answer).
word mux_wait
    let k:MuxCall in
        k.wait@ 0 == if
            MuxWait.size halloc dup MuxWait.size memzero as MuxWait let w:MuxWait in
                k.m@ w.m! 1 w.holds! 64 strbuf_new w.out! k.c@ if k.c@ MuxClient.id@ else 0 end w.client!
                w k.wait!
            end
        end
        k.wait@ let w:MuxWait in w.holds@ 1 + w.holds! w end
    end
end

#mux_wait_end [*, w:MuxWait, text:str | failed:flag] -> [*]
# One of those that hold it is done, with this to say.
word mux_wait_end
    let w:MuxWait text:str failed in
        w.out@ text strbuf_append w.out! failed if 1 w.failed! end
        w.holds@ 1 - w.holds!
        w.holds@ if ret end
        w.done@ if w w.done@ call
        elif w.m@ w.client@ mux_client_of let c_:MuxClient in c_ if c_ w.out@ strbuf_str mux_show_answer 1 else 0 end end if
        elif w.client@ 0 == w.failed@ or if w.m@ w.out@ strbuf_str mux_tell end
        w.out@ strbuf_free w hfree
    end
end

#mux_client_of [*, m:Mux | id:int] -> [* | c:MuxClient]
# The client with the number, 0: gone, or 0 was given.
word mux_client_of
    let m:Mux id in
        id if m.clients@ da_len for i in m.clients@ i da_get as MuxClient let c_:MuxClient in c_.id@ id == if c_ ret end end end end
        0 as MuxClient
    end
end

#mux_last_client [* | m:Mux] -> [* | c:MuxClient]
# The one that was used last, 0: nobody looks.
word mux_last_client
    let m:Mux in
        0 as MuxClient let best:MuxClient in
            m.clients@ da_len for i in
                m.clients@ i da_get as MuxClient let c_:MuxClient in c_.s@ if best 0 == if c_ best! elif c_.used@ best.used@ > if c_ best! end end end
            end
            best
        end
    end
end

#mux_show_answer [*, c:MuxClient | text:str] -> [*]
# What a command said: a message, or a page when it has several lines.
word mux_show_answer
    let c_:MuxClient text:str in
        text rtrim text!
        text.len 0 == if ret end
        text '\n' index_of_byte 0 >= if c_ text mux_page else c_ text c_ MuxOpt.display_time mux_c_number mux_message end
    end
end

#mux_tell [*, m:Mux | text:str] -> [*]
# Something that nobody asked for: to the client that was used last, or to the
# first that comes.
word mux_tell
    let m:Mux text:str in
        text rtrim text!
        text.len 0 == if ret end
        # (show-messages has the last of it)
        m.told@ strbuf_len 8000 > if
            m.told@ strbuf_str let all:str in all.ptr all.len 4000 - + 4000 str_copy let end_:str in m.told@ strbuf_reset end_ strbuf_append m.told! end_ str_free end end
        end
        m.told@ text strbuf_append '\n' strbuf_append_char m.told!
        m mux_last_client let c_:MuxClient in
            c_ if c_ text mux_show_answer ret end
        end
        # (no more than a page of it)
        m.config_said@ nip 4000 > if ret end
        m.config_said@ let old:str in
            old.len 2 + text.len + strbuf_new old strbuf_append old.len if '\n' strbuf_append_char end text rtrim strbuf_append let sb in
                m Mux.config_said.addr sb strbuf_str mux_reset_str sb strbuf_free
            end
        end
    end
end

struct MuxCommand
    field name str
    field short str
    field opts str
    field usage str
    field least i64
    field most i64
    field code WordAddr
    field script i64            # a script's (mux_scripts.sl), 0: one of its own
    field quotation i64
end

struct MuxBinding
    field table str             # "root", "prefix", "copy-mode", "copy-mode-vi"
    field key i64
    field command str
    field repeat flag
    field doc str               # what list-keys says of a script's key
end

#mux_fail [*, k:MuxCall | why:str] -> [*]
# What went wrong, for the message or the shell.
word mux_fail
    let k:MuxCall why:str in
        1 k.failed! k.out@ why strbuf_append '\n' strbuf_append_char k.out!
    end
end

#mux_say [*, k:MuxCall | text:str] -> [*]
# A line it answers.
word mux_say let k:MuxCall s:str in k.out@ s strbuf_append '\n' strbuf_append_char k.out! end end

#mux_opt? [*, k:MuxCall | letter:int] -> [* | given:flag]
word mux_opt? let k:MuxCall ch in ch k.opts@[] 0 != end end

#mux_opt [*, k:MuxCall | letter:int] -> [* | value:str]
# An option's value, "" when it was not given.
word mux_opt let k:MuxCall ch in ch k.opts@[] let v in v 1 > if v dup strlen else "" end end end end

#mux_words [* | k:MuxCall] -> [* | n:int]
# How many words follow the options.
word mux_words let k:MuxCall in k.words@ strlist_len k.first@ - end end

#mux_word [*, k:MuxCall | i:int] -> [* | s:str]
word mux_word let k:MuxCall i in k.words@ k.first@ i + strlist_get end end

#mux_rest [* | k:MuxCall] -> [* | s:str]
# The words after the options with blanks between them (a new string).
word mux_rest
    let k:MuxCall in
        64 strbuf_new let sb in
            k mux_words for i in i if sb ' ' strbuf_append_char sb! end sb k i mux_word strbuf_append sb! end
            sb strbuf_detach
        end
    end
end

# ---------------------------------------------------------------------------
#  Targets: -t session:window.pane
# ---------------------------------------------------------------------------

#__find_session [*, m:Mux | name:str] -> [* | s:MuxSession]
# By `$` number, by name, by the beginning of only one name; 0 for none.
word __find_session
    let m:Mux name:str in
        name.len 0 == if 0 as MuxSession ret end
        name.ptr c@ '=' == let exact in
            exact if name.ptr 1 + name.len 1 - name! end
            name.ptr c@ '$' == name.len 1 > and if
                name.ptr 1 + name.len 1 - parse_int let id ok in
                    ok if m.sessions@ da_len for i in m i mux_session_at let s:MuxSession in s.id@ id == if s ret end end end end
                end
            end
            m name mux_session_named let s:MuxSession in s exact or if s ret end end
        end
        0 0 let found n in
            m.sessions@ da_len for i in
                m i mux_session_at let s:MuxSession in s.name@ name starts_with? if s found! n 1 + n! end end
            end
            n 1 == if found else 0 end as MuxSession
        end
    end
end

#__find_window [*, s:MuxSession | name:str] -> [* | w:MuxWindow]
# By number, `@` number, name, the beginning of its name, `!` `+` `-` `^` `$`.
word __find_window
    let s:MuxSession name:str in
        name.len 0 == if s.cur@ as MuxWindow ret end
        name match
            ["!" | "{last}"] => s.last@ as MuxWindow ret
            ["+" | "{next}"] => s 1 mux_window_next ret
            ["-" | "{previous}"] => s -1 mux_window_next ret
            ["^" | "{start}"] => s 0 mux_window_at ret
            ["$" | "{end}"] => s s.windows@ da_len 1 - mux_window_at ret
        end
        name.ptr c@ '@' == name.len 1 > and if
            name.ptr 1 + name.len 1 - parse_int let id ok in
                ok if s.windows@ da_len for i in s i mux_window_at let w:MuxWindow in w.id@ id == if w ret end end end end
            end
        end
        name parse_int let n ok in ok if s n mux_window_numbered let w:MuxWindow in w if w ret end end end end
        s.windows@ da_len for i in s i mux_window_at let w:MuxWindow in w.name@ name streq if w ret end end end
        s.windows@ da_len for i in s i mux_window_at let w:MuxWindow in w.name@ name starts_with? if w ret end end end
        0 as MuxWindow
    end
end

#__find_pane [*, w:MuxWindow | name:str] -> [* | p:MuxPane]
word __find_pane
    let w:MuxWindow name:str in
        name.len 0 == if w.active@ as MuxPane ret end
        w.panes@ w.active@ da_find w.panes@ da_len let at n in
            name match
                ["!" | "{last}"] => w.last@ as MuxPane ret
                ["+" | "{next}"] => w at 1 + n % mux_pane_at ret
                ["-" | "{previous}"] => w at n + 1 - n % mux_pane_at ret
                ["{up-of}"] => w.active@ as MuxPane MUX_ROWS 0 mux_pane_toward ret
                ["{down-of}"] => w.active@ as MuxPane MUX_ROWS 1 mux_pane_toward ret
                ["{left-of}"] => w.active@ as MuxPane MUX_COLUMNS 0 mux_pane_toward ret
                ["{right-of}"] => w.active@ as MuxPane MUX_COLUMNS 1 mux_pane_toward ret
            end
            name parse_int let i ok in
                i w MuxOpt.pane_base_index mux_w_number - i!
                ok i n u< and if w i mux_pane_at else 0 as MuxPane end
            end
        end
    end
end

enum MuxWhat session window pane end

#__point_at [*, k:MuxCall, s:MuxSession, w:MuxWindow | p:MuxPane] -> [*]
# That is what the call is about.
word __point_at
    let k:MuxCall s:MuxSession w:MuxWindow p:MuxPane in
        s k.s! w k.w! p k.p!
    end
end

#mux_aim [*, k:MuxCall, target:str | what:MuxWhat] -> [* | ok:flag]
# The call's session, window and pane from a target; 0 (and said) when there
# is no such thing.
word mux_aim
    let k:MuxCall target:str what in
        target.len 0 == if
            k.s@ if 1 else k "there is no session" mux_fail 0 end ret
        end
        k.m@ let m:Mux in
            # a pane or a window by its own number
            target.len 1 > if target.ptr c@ else 0 end let kind in
                kind '%' == if
                    target.ptr 1 + target.len 1 - parse_int if m swap mux_pane_id else drop 0 as MuxPane end let p:MuxPane in
                        p if k p.w@ MuxWindow.s@ p.w@ p __point_at 1 ret end
                    end
                end
                kind '@' == if
                    m.sessions@ da_len for i in
                        m i mux_session_at let s:MuxSession in
                            s target '.' str_cut drop let w_name:str p_name:str in
                                w_name.len 1 > if w_name __find_window else drop 0 as MuxWindow end let w:MuxWindow in
                                    w if
                                        w p_name __find_pane let p:MuxPane in p if k s w p __point_at 1 ret end end
                                    end
                                end
                            end
                        end
                    end
                    "there is no window " target str_cat let t:str in k t mux_fail t str_free end
                    0 ret
                end
            end
            k.s@ let s:MuxSession in
                target ':' str_cut let head:str rest:str colon in
                    colon if
                        head.len if m head __find_session s! end
                    elif what MuxWhat.session == if
                        m head __find_session s! "" rest!
                    else
                        head rest!
                        # a word without `:` is a window (or a pane) of the session, or a session
                        s if
                            what MuxWhat.pane == rest '.' index_of_byte 0 < and if
                                k.w@ rest __find_pane let p:MuxPane in p if k s k.w@ p __point_at 1 ret end end
                            end
                            s rest '.' str_cut drop 2drop __find_window 0 ==
                        else 1 end if
                            m rest __find_session let other:MuxSession in other if other s! "" rest! end end
                        end
                    end
                    s if
                        rest '.' str_cut drop let w_name:str p_name:str in
                            s w_name __find_window let w:MuxWindow in
                                w if
                                    w p_name __find_pane let p:MuxPane in p if k s w p __point_at 1 ret end end
                                end
                            end
                        end
                    end
                end
            end
        end
        "there is no " what match [MuxWhat.session] => "session " [MuxWhat.window] => "window " [_] => "pane " end str_cat 2dup target str_cat 2swap str_free let t:str in
            k t mux_fail t str_free
        end
        0
    end
end

#mux_aimed [*, k:MuxCall | what:MuxWhat] -> [* | ok:flag]
# The same from its option -t.
word mux_aimed let k:MuxCall what in k k 't' mux_opt what mux_aim end end

# ---------------------------------------------------------------------------
#  Running them
# ---------------------------------------------------------------------------

global _mux_commands               # a dyn_arr of MuxCommand

#mux_command [*, name:str, short:str, opts:str, usage:str, least:int, most:int | code:WordAddr] -> [*]
# Another command (see the top of the file); most -1: any number.
word mux_command
    let name:str short:str opts:str usage:str least most code in
        MuxCommand.size halloc dup MuxCommand.size memzero as MuxCommand let q:MuxCommand in
            name q.name! short q.short! opts q.opts! usage q.usage! least q.least! most q.most! code q.code!
            _mux_commands @ 0 == if 128 da_new _mux_commands! end
            _mux_commands @ q da_push _mux_commands!
        end
    end
end

#mux_command_named [* | name:str] -> [* | q:MuxCommand]
# The command of that name, short name, or beginning that only one has; 0.
word mux_command_named
    let name:str in
        0 0 let found n in
            _mux_commands @ da_len for i in
                _mux_commands @ i da_get as MuxCommand let q:MuxCommand in
                    q.name@ name streq q.short@ name streq or if q ret end
                    # (a script's own only by the whole name: the others keep their short ones)
                    q.script@ 0 == q.name@ name starts_with? and if q found! n 1 + n! end
                end
            end
            n 1 == if found else 0 end as MuxCommand
        end
    end
end

#__byte_at [*, s:str | i:int] -> [* | byte:int]
# 0 after the end.
word __byte_at let s:str i in i s.len < if s.ptr i + c@ else 0 end end end

#mux_split_words [* | text:str] -> [*, words:ptr, rest:str | ok:flag]
# The words of the text's first command (strs_free), and the text after it: a
# `;`, a line's end or a comment ends one.  0: a quote is not closed.
word mux_split_words
    let text:str in
        strlist_new 0 64 strbuf_new 0 0 let l i sb in_word quote in
            begin
                i text.len >= if break end
                text.ptr i + c@ let ch in
                    quote if
                        ch quote == if 0 quote!
                        elif ch '\\' == quote '"' == and i 1 + text.len < and if
                            i 1 + i! text.ptr i + c@ let e in
                                sb e match ['n'] => '\n' ['e'] => 27 ['t'] => 9 [_] => e end strbuf_append_char sb!
                            end
                        else sb ch strbuf_append_char sb! end
                    elif ch '"' == ch '\'' == or if ch quote! 1 in_word!
                    elif ch '\\' == i 1 + text.len < and if
                        i 1 + i!
                        # (a line goes on after a backslash)
                        text.ptr i + c@ '\n' != if sb text.ptr i + c@ strbuf_append_char sb! 1 in_word! end
                    elif ch ' ' == ch 9 == or ch '\n' == or ch ';' == or if
                        in_word if l sb strbuf_str str_copy strlist_push l! sb strbuf_reset drop 0 in_word! end
                        ch '\n' == ch ';' == or if i 1 + i! break end
                    # (#{...} begins no comment)
                    elif ch '#' == in_word not and text i 1 + __byte_at '{' != and if
                        while i text.len < if text.ptr i + c@ '\n' != else 0 end do i 1 + i! end
                        i 1 + i! break
                    else sb ch strbuf_append_char sb! 1 in_word! end
                end
                i 1 + i!
            again
            in_word if l sb strbuf_str str_copy strlist_push l! end
            sb strbuf_free
            i text.len min i!
            l text.ptr i + text.len i - quote 0 ==
        end
    end
end

#__options [* | k:MuxCall] -> [* | ok:flag]
# The options before the other words.
word __options
    let k:MuxCall in
        k.command@ as MuxCommand let q:MuxCommand in
            128 for i in i 0 k.opts![] end
            1 k.first!
            # (what follows a script's own command is for the script)
            q.script@ q.opts@ "*" streq or if 1 ret end
            begin
                k.first@ k.words@ strlist_len >= if break end
                k.words@ k.first@ strlist_get let s:str in
                    s.len 2 < if break end
                    s.ptr c@ '-' != if break end
                    s "--" streq if k.first@ 1 + k.first! break end
                    # (-5 is a number, unless the command has such an option)
                    s.ptr 1 + c@ is_digit? if q.opts@ s.ptr 1 + c@ index_of_byte 0 < if break end end
                    1 let i in
                        while i s.len < do
                            s.ptr i + c@ let ch in
                                q.opts@ ch index_of_byte let at in
                                    at 0 < ch ':' == or if
                                        32 strbuf_new "there is no option -" strbuf_append ch strbuf_append_char strbuf_detach let t:str in k t mux_fail t str_free end
                                        0 ret
                                    end
                                    q.opts@ let opts:str in
                                        at 1 + opts.len < if opts.ptr at + 1 + c@ ':' == else 0 end if
                                            i 1 + s.len < if
                                                ch s.ptr i + 1 + k.opts![]
                                            else
                                                k.first@ 1 + k.first!
                                                k.first@ k.words@ strlist_len >= if k "an option needs a value" mux_fail 0 ret end
                                                ch k.words@ k.first@ strlist_get drop k.opts![]
                                            end
                                            break
                                        end
                                    end
                                    ch 1 as ptr k.opts![]
                                end
                            end
                            i 1 + i!
                        end
                    end
                end
                k.first@ 1 + k.first!
            again
            k mux_words let n in
                n q.least@ < q.most@ 0 >= n q.most@ > and or if
                    64 strbuf_new "usage: " strbuf_append q.name@ strbuf_append ' ' strbuf_append_char q.usage@ strbuf_append strbuf_detach let t:str in
                        k t mux_fail t str_free
                    end
                    0 ret
                end
            end
            1
        end
    end
end

#__default_aim [* | k:MuxCall] -> [*]
# What a call is about before a -t says so: what the client shows.
word __default_aim
    let k:MuxCall in
        # the client's; for the shell the pane it is in, or what was used last
        k.c@ if k.c@ MuxClient.s@ else 0 as MuxSession end let s:MuxSession in
            s 0 == k.p@ 0 != and if k.p@ MuxPane.w@ MuxWindow.s@ s! k.p@ MuxPane.w@ k.w! ret end
            s 0 == if
                k.m@ let m:Mux in
                    m.sessions@ da_len for i in m i mux_session_at let o:MuxSession in s if o.used@ s.used@ > else 1 end if o s! end end end
                end
            end
            s k.s!
            s if s.cur@ else 0 end as MuxWindow k.w!
            k.w@ if k.w@ MuxWindow.active@ else 0 end as MuxPane k.p!
        end
    end
end

#__code_line [*, text:str | words:ptr] -> [* | rest:str]
# `l2 CODE`: the words become `l2` and the line's rest; what is left are the
# lines after it.
word __code_line
    let text:str l in
        # (the words are the list's own)
        while l strlist_len 1 > do l l strlist_len 1 - 2 * da_get as ptr hfree l l da_len 2 - da_truncate drop end
        text '\n' str_cut drop let line:str rest:str in
            line ltrim line! line.ptr 2 + line.len 2 - trim str_copy let code:str in l code strlist_push drop end
            rest
        end
    end
end

#mux_run_in [*, k:MuxCall | text:str] -> [*]
# Runs the commands of a text, the answers in k.out: up to the first that
# fails (k.failed).
word mux_run_in
    let k:MuxCall text:str in
        k.deep@ 20 > if k "commands call each other without end" mux_fail ret end
        k.deep@ 1 + k.deep!
        k.words@ k.first@ k.command@ let words first command in
            begin
                text.len 0 == k.failed@ or if break end
                text mux_split_words let l rest:str ok in
                    # (code is no words: the line as it was typed)
                    l strlist_len 1 > if l 0 strlist_get "l2" streq k.shell@ k.file@ not and not and else 0 end if
                        text l __code_line rest! 1 ok!
                    end
                    rest text!
                    ok not if k "a quote is not closed" mux_fail
                    elif l strlist_len if
                        l k.words! 1 k.first!
                        l 0 strlist_get mux_command_named as ptr k.command!
                        k.command@ 0 == if
                            "there is no command " l 0 strlist_get str_cat let t:str in k t mux_fail t str_free end
                        else
                            k __options if k k.command@ as MuxCommand MuxCommand.code@ call end
                        end
                    end
                    l strs_free
                end
            again
            words k.words! first k.first! command k.command!
        end
        k.deep@ 1 - k.deep!
    end
end

#mux_call_new [*, m:Mux | c:MuxClient] -> [* | k:MuxCall]
# A call for a client (or 0), about what it shows.
word mux_call_new
    let m:Mux c_:MuxClient in
        MuxCall.size halloc dup MuxCall.size memzero as MuxCall let k:MuxCall in
            m k.m! c_ k.c! 64 strbuf_new k.out! 64 strbuf_new k.errors! "" k.cwd! "" k.env! 24 k.rows! 80 k.cols!
            k __default_aim
            k
        end
    end
end

#mux_call_from [*, k:MuxCall | p:MuxPane] -> [*]
# The call comes from a shell in that pane.
word mux_call_from let k:MuxCall p:MuxPane in p k.p! k __default_aim end end

#mux_call_free [* | k:MuxCall] -> [*]
word mux_call_free let k:MuxCall in k.out@ strbuf_free k.errors@ strbuf_free k hfree end end

#mux_message [*, c:MuxClient, text:str | ms:int] -> [*]
# A line shown to a client for a while (0: until a key).
word mux_message
    let c_:MuxClient text:str ms in
        c_.text.addr text mux_reset_str
        MuxOver.message c_.over!
        ms if c_.m@ Mux.now@ ms 1000000 * + else 0 end c_.until!
        c_.m@ mux_changed
    end
end

#mux_run [*, m:Mux, c:MuxClient | text:str] -> [*]
# Runs commands for a client: what they answer is shown as a message, or as a
# page when it has several lines.
word mux_run let m:Mux c_:MuxClient text:str in m c_ m c_ mux_call_new text __run_call end end

#__run_call [*, m:Mux, c:MuxClient, k:MuxCall | text:str] -> [*]
# The same in that call, which ends.
word __run_call
    let m:Mux c_:MuxClient k:MuxCall text:str in
        k text mux_run_in
        k.wait@ if k.wait@ k.out@ strbuf_str k.failed@ mux_wait_end
        # (the client may have gone)
        elif c_ 0 != m.clients@ c_ da_find 0 >= and if c_ k.out@ strbuf_str mux_show_answer end
        k mux_call_free
    end
end

#mux_page [*, c:MuxClient | text:str] -> [*]
# Lines shown over the window until q.
word mux_page
    let c_:MuxClient text:str in
        c_.text.addr text mux_reset_str
        MuxOver.help c_.over! 0 c_.at! 0 c_.scroll!
        c_.m@ mux_changed
    end
end

#mux_over_end [* | c:MuxClient] -> [*]
# What lay over the window is gone.
word mux_over_end
    let c_:MuxClient in
        c_.over@ MuxOver.menu == if -1 c_.menu_row! end
        MuxOver.nothing c_.over! 0 c_.until!
        c_.m@ mux_changed
    end
end

# ---------------------------------------------------------------------------
#  Keys
# ---------------------------------------------------------------------------

#mux_binding [*, m:Mux, table:str | key:int] -> [* | b:MuxBinding]
# What the key does in the table, 0: nothing.
word mux_binding
    let m:Mux table:str key in
        m.tables@ da_len for i in
            m.tables@ i da_get as MuxBinding let b:MuxBinding in
                b.key@ key == if b.table@ table streq if b ret end end
            end
        end
        0 as MuxBinding
    end
end

#mux_unbind [*, m:Mux, table:str | key:int] -> [*]
word mux_unbind
    let m:Mux table:str key in
        m table key mux_binding let b:MuxBinding in b if m -1 table key 1 b.repeat@ b.command@ "" mux_note end end
        m table key __unbind
    end
end

#__unbind [*, m:Mux, table:str | key:int] -> [*]
word __unbind
    let m:Mux table:str key in
        m table key mux_binding let b:MuxBinding in
            b if
                m.tables@ dup b da_find da_remove drop m.tables!
                b.table@ str_free b.command@ str_free b.doc@ str_free b hfree
            end
        end
    end
end

#mux_bind [*, m:Mux, table:str, key:int, command:str | repeat:flag] -> [*]
# Binds the key; repeat: for a while it needs no prefix again.
word mux_bind
    let m:Mux table:str key command:str repeat in
        m.undo@ if
            m table key mux_binding let b:MuxBinding in
                b if m -1 table key 1 b.repeat@ b.command@ command mux_note else m -1 table key 0 0 "" command mux_note end
            end
        end
        m table key __unbind
        MuxBinding.size halloc as MuxBinding let b:MuxBinding in
            table str_copy b.table! key b.key! command str_copy b.command! repeat b.repeat! "" str_copy b.doc!
            m.tables@ b da_push m.tables!
        end
    end
end

# The keys after the prefix: a line for each, `*` before one that repeats.
const __PREFIX_KEYS "C-b send-prefix
C-o rotate-window
Space next-layout
! break-pane
\" split-window
# list-buffers
$ command-prompt -I \"#S\" -p \"(rename-session) \" \"rename-session -- '%%'\"
% split-window -h
& confirm-before -p \"kill-window #W? (y/n) \" kill-window
' command-prompt -p \"index \" \"select-window -t ':%%'\"
( switch-client -p
) switch-client -n
, command-prompt -I \"#W\" -p \"(rename-window) \" \"rename-window -- '%%'\"
. command-prompt -p \"(move-window) \" \"move-window -t ':%%'\"
: command-prompt
; last-pane
? list-keys -N
L switch-client -l
[ copy-mode
] paste-buffer -p
c new-window
C-z suspend-client
d detach-client
f command-prompt -p \"(find-window) \" \"find-window -- '%%'\"
i display-message
l last-window
n next-window
o select-pane -t :.+
p previous-window
q display-panes
r refresh-client
s choose-tree -s
w choose-tree -w
x confirm-before -p \"kill-pane #P? (y/n) \" kill-pane
z resize-pane -Z
{ swap-pane -U
} swap-pane -D
E select-layout -E
PPage copy-mode -u
M-1 select-layout even-horizontal
M-2 select-layout even-vertical
M-3 select-layout main-horizontal
M-4 select-layout main-vertical
M-5 select-layout tiled
M-n next-window -a
M-p previous-window -a
M-o rotate-window -D
*Up select-pane -U
*Down select-pane -D
*Left select-pane -L
*Right select-pane -R
*C-Up resize-pane -U
*C-Down resize-pane -D
*C-Left resize-pane -L
*C-Right resize-pane -R
*M-Up resize-pane -U 5
*M-Down resize-pane -D 5
*M-Left resize-pane -L 5
*M-Right resize-pane -R 5"

# In the copy mode: its commands (send-keys -X), and after a `=` other ones.
const __COPY_KEYS "Up cursor-up
Down cursor-down
Left cursor-left
Right cursor-right
PPage page-up
NPage page-down
Home start-of-line
End end-of-line
C-Up scroll-up
C-Down scroll-down
C-c cancel
q cancel
n search-again
N search-reverse
f =command-prompt -1 -p \"(jump forward)\" \"send-keys -X jump-forward '%%'\"
F =command-prompt -1 -p \"(jump backward)\" \"send-keys -X jump-backward '%%'\"
t =command-prompt -1 -p \"(jump to forward)\" \"send-keys -X jump-to-forward '%%'\"
T =command-prompt -1 -p \"(jump to backward)\" \"send-keys -X jump-to-backward '%%'\"
; jump-again
, jump-reverse
P toggle-position
X set-mark
M-x jump-to-mark"

const __COPY_KEYS_VI "h cursor-left
j cursor-down
k cursor-up
l cursor-right
BSpace cursor-left
C-h cursor-left
w next-word
W next-space
e next-word-end
E next-space-end
b previous-word
B previous-space
0 start-of-line
^ back-to-indentation
$ end-of-line
{ previous-paragraph
} next-paragraph
% next-matching-bracket
g history-top
G history-bottom
H top-line
M middle-line
L bottom-line
z scroll-middle
J scroll-down
K scroll-up
C-e scroll-down
C-y scroll-up
C-d halfpage-down
C-u halfpage-up
C-f page-down
C-b page-up
/ =command-prompt -p \"(search down)\" \"send-keys -X search-forward '%%'\"
? =command-prompt -p \"(search up)\" \"send-keys -X search-backward '%%'\"
* search-word
# search-word up
: =command-prompt -p \"(goto line)\" \"send-keys -X goto-line '%%'\"
Space begin-selection
v rectangle-toggle
C-v rectangle-toggle
V select-line
o other-end
Escape clear-selection
Enter copy-pipe-and-cancel
C-j copy-pipe-and-cancel
y copy-pipe-and-cancel
D copy-pipe-end-of-line-and-cancel
A append-selection-and-cancel"

const __COPY_KEYS_EMACS "Space page-down
C-Space begin-selection
C-a start-of-line
C-e end-of-line
C-b cursor-left
C-f cursor-right
C-n cursor-down
C-p cursor-up
M-b previous-word
M-f next-word-end
C-v page-down
M-v page-up
M-Up halfpage-up
M-Down halfpage-down
M-< history-top
M-> history-bottom
M-m back-to-indentation
M-r middle-line
M-R top-line
C-l scroll-middle
M-{ previous-paragraph
M-} next-paragraph
C-s =command-prompt -i -p \"(search down)\" \"send-keys -X search-forward-incremental '%%'\"
C-r =command-prompt -i -p \"(search up)\" \"send-keys -X search-backward-incremental '%%'\"
g =command-prompt -p \"(goto line)\" \"send-keys -X goto-line '%%'\"
C-g clear-selection
R rectangle-toggle
C-w copy-pipe-and-cancel
M-w copy-pipe-and-cancel
C-k copy-pipe-end-of-line-and-cancel
Escape cancel"

#__bind_lines [*, m:Mux, table:str, lines:str | before:str] -> [*]
# Binds each line's key to what follows it, put after `before` unless it
# starts with a `=`.
word __bind_lines
    let m:Mux table:str text:str before:str in
        text '\n' split_char let l in
            l strlist_len for i in
                l i strlist_get ' ' str_cut drop let name:str command:str in
                    name.len 1 > if name.ptr c@ '*' == else 0 end let repeat in
                        repeat if name.ptr 1 + name.len 1 - name! end
                        name mux_key_parse let key in
                            key 0 == if "mux: no key " name str_cat die end
                            command "=" starts_with? if command.ptr 1 + command.len 1 - str_copy else before command str_cat end let full:str in m table key full repeat mux_bind full str_free end
                        end
                    end
                end
            end
            l strlist_free
        end
    end
end

#mux_undo_all [*, m:Mux, list:ptr | only:str] -> [* | list:ptr]
# Takes back what the list notes, where nobody has changed it since; only: no
# more than the keys whose command begins so ("": all).
word mux_undo_all
    let m:Mux l only:str in
        m.undo@ 0 m.undo! let outer in
            0 let i in
                while i l da_len < do
                    l i da_get as MuxUndo let u:MuxUndo in
                        only.len if u.option@ 0 < u.after@ only starts_with? and else 1 end if
                            u.option@ 0 >= if
                                m u.option@ as MuxOpt mux_option mux_option_said let now:str in
                                    now u.after@ streq if m u.option@ as MuxOpt u.before@ mux_option_set drop end
                                    now str_free
                                end
                            else
                                m u.table@ u.key@ mux_binding let b:MuxBinding in
                                    b if b.command@ else "" end u.after@ streq if
                                        u.had@ if m u.table@ u.key@ u.before@ u.repeat@ mux_bind else m u.table@ u.key@ mux_unbind end
                                    end
                                end
                            end
                            u.table@ str_free u.before@ str_free u.after@ str_free u hfree
                            l i da_remove drop l!
                        else i 1 + i! end
                    end
                end
            end
            outer m.undo!
        end
        l
    end
end

#mux_free_commands [* | m:Mux] -> [*]
# The bindings of a Mux freed (before mux_free).
word mux_free_commands
    let m:Mux in
        while m.tables@ da_len do m.tables@ 0 da_get as MuxBinding let b:MuxBinding in m b.table@ b.key@ mux_unbind end end
    end
end

#mux_to_panes [*, c:MuxClient, s:str | paste:flag] -> [*]
# Bytes typed (or pasted) for the pane it shows, or for all of the window.
word mux_to_panes
    let c_:MuxClient s:str paste in
        c_ mux_window_of let w:MuxWindow in
            w 0 == if ret end
            w.panes@ da_len for i in
                w i mux_pane_at let p:MuxPane in
                    p w.active@ == w.together@ or p.copy@ 0 == and if p s mux_pane_write end
                end
            end
        end
    end
end

#mux_key_to_panes [*, c:MuxClient, key:int | raw:str] -> [*]
# A key for the pane: as the terminal sent it, but for the arrows and what
# else a program may want written another way.
word mux_key_to_panes
    let c_:MuxClient key raw:str in
        c_ mux_window_of let w:MuxWindow in
            w 0 == if ret end
            w.panes@ da_len for i in
                w i mux_pane_at let p:MuxPane in
                    p w.active@ == w.together@ or p.copy@ 0 == and if
                        raw.len 0 == key TUI_KEY_UP >= key TUI_KEY_END <= and or if
                            32 strbuf_new p.vt@ key mux_append_key let sb in p sb strbuf_str mux_pane_write sb strbuf_free end
                        else p raw mux_pane_write end
                    end
                end
            end
        end
    end
end

#mux_ask [*, c:MuxClient, question:str, first:str, command:str | yes_no:flag] -> [*]
# A question in the status line; the command runs with the answer in place of
# its %%, or when it was `y`.
word mux_ask
    let c_:MuxClient question:str first:str command:str yes_no in
        c_.text.addr question mux_reset_str c_.command.addr command mux_reset_str
        c_.input@ first tui_input_set
        yes_no if MuxOver.confirm else MuxOver.prompt end c_.over! MuxPrompt.plain c_.kind!
        c_.m@ mux_changed
    end
end

#__answered [* | c:MuxClient] -> [*]
# The prompt's command run with what was typed.
word __answered
    let c_:MuxClient in
        c_ mux_over_end c_ __run_answer
    end
end

#__run_answer [* | c:MuxClient] -> [*]
# The command with what is typed so far.
word __run_answer
    let c_:MuxClient in
        c_.input@ tui_input_text str_copy let typed:str in
            typed.len if
                # (a quote in it would end the one around %%)
                typed "'" "'\\''" replace let safe:str in
                    c_.command@ "%%" index_of 0 < if c_.command@ typed __joined else c_.command@ "%%" safe replace end let text:str in
                        c_.m@ c_ text mux_run text str_free
                    end
                    safe str_free
                end
            end
            typed str_free
        end
    end
end

#__joined [*, a:str | b:str] -> [* | s:str]
# The two with a blank between them (a new string).
word __joined
    let a:str b:str in a.len if a " " str_cat 2dup b str_cat 2swap str_free else b str_copy end end
end

#__typed [* | c:MuxClient] -> [*]
# Another character in the prompt.
word __typed
    let c_:MuxClient in
        c_.m@ mux_changed
        c_.kind@ match
            [MuxPrompt.one] =>
                # (its first character, of a paste)
                c_.input@ tui_input_text let t:str in
                    t.len if t.ptr t.ptr t.len utf8_decode nip str_copy let one:str in c_.input@ one tui_input_set one str_free end c_ __answered end
                end
            [MuxPrompt.running] => c_ __run_answer
            [MuxPrompt.plain] =>
        end
    end
end

#__key_prompt [*, c:MuxClient | key:int] -> [*]
word __key_prompt
    let c_:MuxClient key in
        key 3 == key 7 == or if c_ mux_over_end ret end
        # (Emacs's keys in a search: the next one)
        c_.kind@ MuxPrompt.running == key 19 == key 18 == or and if
            c_.m@ c_ key 19 == if "send-keys -X search-forward" else "send-keys -X search-backward" end mux_run ret
        end
        c_.input@ key match [8] => TUI_KEY_BACKSPACE [10] => TUI_KEY_ENTER [_] => key end tui_input_key match
            # (one that ran all the while has nothing more to do)
            [TUI_INPUT_SUBMIT] => c_.kind@ MuxPrompt.running == if c_ mux_over_end else c_ __answered end
            [TUI_INPUT_CANCEL] => c_ mux_over_end
            [_] => c_ __typed
        end
    end
end

# ---------------------------------------------------------------------------
#  Choosing from the tree of sessions and windows
# ---------------------------------------------------------------------------

#__tree_line [*, c:MuxClient, sb:ptr, id:str | text:str] -> [* | sb:ptr]
# Another line of the tree, for what that target (which it keeps) names.
word __tree_line
    let c_:MuxClient sb id:str text:str in
        c_.list@ strlist_len let n in
            sb n if '\n' strbuf_append_char end
            '(' strbuf_append_char
            n 10 < if n strbuf_append_int elif n 36 < if "M-" strbuf_append n 10 - 'a' + strbuf_append_char else 32 strbuf_append_char end
            ") " strbuf_append text strbuf_append sb!
        end
        c_.list@ id strlist_push c_.list!
        sb
    end
end

#__target [*, s:MuxSession | w:MuxWindow] -> [* | s:str]
# A target that is only this session's, or this window's (a new string).
word __target
    let s:MuxSession w:MuxWindow in
        32 strbuf_new '$' strbuf_append_char s.id@ strbuf_append_int
        w if ":@" strbuf_append w.id@ strbuf_append_int end strbuf_detach
    end
end

#__tree_clear [* | c:MuxClient] -> [*]
word __tree_clear
    let c_:MuxClient in
        c_.list@ 0 == if 16 da_new c_.list! ret end
        c_.list@ strs_clear
    end
end

#__tree_fill [*, c:MuxClient | windows:flag] -> [*]
word __tree_fill
    let c_:MuxClient windows in
        c_ __tree_clear
        MuxWho.size halloc dup MuxWho.size memzero as MuxWho let who:MuxWho in
            c_.m@ who.m!
            512 strbuf_new let sb in
                c_.m@ Mux.sessions@ da_len for i in
                    c_.m@ i mux_session_at let s:MuxSession in
                        s who.s! 0 as MuxWindow who.w! 0 as MuxPane who.p!
                        who "#{session_name}: #{session_windows} windows#{?session_attached, (attached),}" 1 mux_format let t:str in
                            c_ sb s 0 as MuxWindow __target t __tree_line sb!
                            t str_free
                        end
                        windows if
                            s.windows@ da_len for j in
                                s j mux_window_at let w:MuxWindow in
                                    w who.w! w.active@ as MuxPane who.p!
                                    who j s.windows@ da_len 1 - == if "  └─> #I: #W#F \"#{pane_title}\"" else "  ├─> #I: #W#F \"#{pane_title}\"" end 1 mux_format let t:str in
                                        c_ sb s w __target t __tree_line sb!
                                        t str_free
                                    end
                                end
                            end
                        end
                    end
                end
                c_.text.addr sb strbuf_str mux_reset_str
                sb strbuf_free
            end
            who hfree
        end
        c_.at@ c_.list@ strlist_len 1 - min 0 max c_.at!
    end
end

#__tree_key [*, c:MuxClient | key:int] -> [*]
word __tree_key
    let c_:MuxClient key in
        c_.list@ strlist_len c_ mux_view_rows let n rows in
            key match
                [TUI_KEY_UP | 'k' | 16] => c_.at@ 1 - c_.at!
                [TUI_KEY_DOWN | 'j' | 14] => c_.at@ 1 + c_.at!
                [TUI_KEY_PGUP | 2] => c_.at@ rows - c_.at!
                [TUI_KEY_PGDN | 6] => c_.at@ rows + c_.at!
                [TUI_KEY_HOME | 'g'] => 0 c_.at!
                [TUI_KEY_END | 'G'] => n c_.at!
                ['q' | TUI_KEY_ESC | 3] => c_ mux_over_end ret
                ['x'] =>
                    c_.at@ let at in
                        c_.list@ at strlist_get let id:str in
                            id ':' index_of_byte 0 < if "kill-session -t " else "kill-window -t " end id str_cat let text:str in
                                c_ "kill this one? (y/n) " "" text 1 mux_ask text str_free
                            end
                        end
                    end
                    ret
                [_] =>
                    -1 let at in
                        key '0' >= key '9' <= and if key '0' - at! end
                        key TUI_MOD_ALT band if key 255 band 'a' - 10 + at! at 10 < at 35 > or if -1 at! end end
                        at 0 >= at n < and if at c_.at! TUI_KEY_ENTER key! end
                    end
            end
            c_.at@ n 1 - min 0 max c_.at!
            key TUI_KEY_ENTER == n 0 > and if
                "switch-client -t " c_.list@ c_.at@ strlist_get str_cat let text:str in
                    c_ mux_over_end c_.m@ c_ text mux_run text str_free
                end
                ret
            end
        end
        c_.m@ mux_changed
    end
end

#__menu_step [*, c:MuxClient | by:int] -> [*]
# To the next one that is not a line, round the end.
word __menu_step
    let c_:MuxClient by in
        c_.list@ strlist_len 3 / let n in
            n for
                c_.at@ by + n + n % c_.at!
                c_.list@ c_.at@ 3 * strlist_get nip if break end
            end
        end
        c_.m@ mux_changed
    end
end

#__menu_do [*, c:MuxClient | i:int] -> [*]
# The menu is gone, and that of it runs.
word __menu_do
    let c_:MuxClient i in
        c_.list@ i 3 * 2 + strlist_get str_copy let text:str in
            c_ mux_over_end c_.m@ c_ text mux_run text str_free
        end
    end
end

#__menu_key [*, c:MuxClient | key:int] -> [*]
word __menu_key
    let c_:MuxClient key in
        c_.list@ strlist_len 3 / for i in
            c_.list@ i 3 * 1 + strlist_get let name:str in
                name.len if name mux_key_parse key == if c_ i __menu_do ret end end
            end
        end
        key match
            [TUI_KEY_UP | 'k' | 16 | TUI_KEY_BACKTAB] => c_ -1 __menu_step
            [TUI_KEY_DOWN | 'j' | 14 | TUI_KEY_TAB] => c_ 1 __menu_step
            [TUI_KEY_ENTER] => c_ c_.at@ __menu_do
            ['q' | TUI_KEY_ESC | 3] => c_ mux_over_end
            [_] =>
        end
    end
end

#__menu_mouse [*, c:MuxClient, row:int, col:int, button:int | press:flag] -> [*]
# The mouse on a menu: it is taken with a click, or by letting go there the
# button that opened it; a click beside it ends it.
word __menu_mouse
    let c_:MuxClient row col button press in
        c_ mux_menu_place let top left rows cols in
            row top - 1 - col left - let i k in
                i rows 2 - u< k cols u< and not if
                    press if
                        button VT_MOUSE_WHEEL_UP == if c_ -1 __menu_step elif button VT_MOUSE_WHEEL_DOWN == if c_ 1 __menu_step
                        elif i -1 != i rows 2 - != and k cols u< not or if c_ mux_over_end end
                    end
                    ret
                end
                button VT_MOUSE_WHEEL_UP band if c_ button 1 band if 1 else -1 end __menu_step ret end
                c_.list@ i 3 * strlist_get nip if c_ i __menu_do end
            end
        end
    end
end

#__help_key [*, c:MuxClient | key:int] -> [*]
word __help_key
    let c_:MuxClient key in
        c_.text@ '\n' count_byte 1 + c_ mux_view_rows - 0 max c_ mux_view_rows let last rows in
            key match
                [TUI_KEY_UP | 'k'] => c_.scroll@ 1 - c_.scroll!
                [TUI_KEY_DOWN | 'j' | TUI_KEY_ENTER] => c_.scroll@ 1 + c_.scroll!
                [TUI_KEY_PGUP | 'b'] => c_.scroll@ rows - c_.scroll!
                [TUI_KEY_PGDN | ' '] => c_.scroll@ rows + c_.scroll!
                [TUI_KEY_HOME | 'g'] => 0 c_.scroll!
                [TUI_KEY_END | 'G'] => last c_.scroll!
                [_] => c_ mux_over_end ret
            end
            c_.scroll@ last min 0 max c_.scroll!
            c_.scroll@ c_.at!
        end
        c_.m@ mux_changed
    end
end

# ---------------------------------------------------------------------------
#  What the terminal sends
# ---------------------------------------------------------------------------

#__copy_table [* | w:MuxWindow] -> [* | table:str]
word __copy_table MuxOpt.mode_keys mux_w_number if "copy-mode-vi" else "copy-mode" end end

#mux_key [*, c:MuxClient, key:int | raw:str] -> [*]
# A key: for what lies over the window, a binding, the copy mode, or the
# program in the pane.
word mux_key
    let c_:MuxClient key raw:str in
        c_.m@ let m:Mux in
            c_.over@ match
                [MuxOver.message] => c_ mux_over_end
                [MuxOver.prompt] => c_ key __key_prompt ret
                [MuxOver.confirm] =>
                    c_ mux_over_end
                    key 'y' == key 'Y' == or if
                        c_.command@ str_copy let text:str in m c_ text mux_run text str_free end
                    end
                    ret
                [MuxOver.tree] => c_ key __tree_key ret
                [MuxOver.help] => c_ key __help_key ret
                [MuxOver.menu] => c_ key __menu_key ret
                [MuxOver.numbers] =>
                    c_ mux_over_end
                    key '0' >= key '9' <= and if
                        "select-pane -t :." key '0' - int>str str_cat let text:str in m c_ text mux_run text str_free end
                        ret
                    end
                [MuxOver.nothing] =>
            end
            c_ mux_window_of let w:MuxWindow in
                w 0 == if ret end
                w.active@ as MuxPane let p:MuxPane in
                    "root" let table:str in
                        c_.table@ if
                            0 c_.table! m mux_changed
                            m "prefix" key mux_binding let b:MuxBinding in
                                b 0 == if
                                    # (after a key that repeats any other is a plain one)
                                    c_.repeat_until@ 0 == if ret end
                                    0 c_.repeat_until!
                                else c_.repeat_until@ 0 != b.repeat@ not and if 0 c_.repeat_until! else "prefix" table! end end
                            end
                        end
                        table "root" streq if
                            key c_ MuxOpt.prefix mux_c_number == if 1 c_.table! 0 c_.repeat_until! m mux_changed ret end
                            p.copy@ if p.w@ __copy_table table! m table key mux_binding 0 == if "root" table! end end
                        end
                        p.copy@ key '0' - 10 u< and p.w@ MuxOpt.mode_keys mux_w_number and if p key '0' - mux_copy_digit if ret end end
                        m table key mux_binding let b:MuxBinding in
                            b if
                                b.repeat@ table "prefix" streq and if
                                    1 c_.table! m.now@ c_ MuxOpt.repeat_time mux_c_number 1000000 * + c_.repeat_until!
                                end
                                # (what it runs may unbind it)
                                b.command@ str_copy let text:str in m c_ text mux_run text str_free end
                                ret
                            end
                        end
                    end
                    c_ key raw mux_key_to_panes
                end
            end
        end
    end
end

#__pasted [*, c:MuxClient | s:str] -> [*]
# Text between the brackets of a paste.
word __pasted
    let c_:MuxClient s:str in
        s.len 0 == if ret end
        c_.over@ MuxOver.prompt == if
            0 let i in
                while i s.len < do
                    s.ptr i + s.len i - utf8_decode let cp used in cp 32 >= if c_.input@ cp tui_input_key drop end i used + i! end
                end
            end
            c_ __typed ret
        end
        c_.over@ MuxOver.nothing == if c_ s 1 mux_to_panes end
    end
end

#__paste_edge [*, c:MuxClient | start:flag] -> [*]
# A paste starts or ends: said to the programs that asked for it.
word __paste_edge
    let c_:MuxClient start in
        start c_.paste!
        c_ mux_window_of let w:MuxWindow in
            w c_.over@ MuxOver.nothing == and if
                w.panes@ da_len for i in
                    w i mux_pane_at let p:MuxPane in
                        p w.active@ == w.together@ or p.vt@ vt_bracketed_paste? and p.copy@ 0 == and if
                            p start if "\e[200~" else "\e[201~" end mux_pane_write
                        end
                    end
                end
            end
        end
    end
end

#__tail_of [*, s:str | end:str] -> [* | n:int]
# How many of the bytes at the end are the start of `end`.
word __tail_of
    let s:str end_:str in
        s.len end_.len 1 - min let n in
            while n 0 > if s.ptr s.len + n - n end_.ptr n streq not else 0 end do n 1 - n! end
            n
        end
    end
end

#__answer_color [* | s:str] -> [* | rgb:int]
word __answer_color
    let s:str in s.ptr 5 + s.len 5 - "\e\\" strip_suffix drop let t:str in t 7 index_of_byte let at in t.ptr at 0 >= if at else t.len end vt_parse_color end end end
end

#__token [*, c:MuxClient | s:str] -> [*]
# One key, mouse report or answer.
word __token
    let c_:MuxClient s:str in
        s match
            ["\e[200~"] => c_ 1 __paste_edge ret
            ["\e[I"] => c_ 1 __focus ret
            ["\e[O"] => c_ 0 __focus ret
        end
        s "\e[<" starts_with? if c_ s mux_mouse ret end
        # (its colours, asked for by mux_client_start)
        s "\e]10;" starts_with? if c_.m@ s __answer_color -1 mux_colors ret end
        s "\e]11;" starts_with? if c_.m@ -1 s __answer_color mux_colors ret end
        s mux_key_decode let key in
            key if
                c_ key s mux_key
            # (an answer to a question nobody here asked; other sequences may be keys)
            elif s "\e[?" starts_with? s "\e]" starts_with? or s "\eP" starts_with? or s "\e[>" starts_with? or not if
                c_.over@ MuxOver.nothing == if c_ s 0 mux_to_panes end
            end
        end
    end
end

#__focus [*, c:MuxClient | on:flag] -> [*]
word __focus
    let c_:MuxClient on in
        c_ mux_window_of let w:MuxWindow in
            w c_.m@ MuxOpt.focus_events mux_number and if
                w.active@ as MuxPane let p:MuxPane in p.vt@ on vt_focus p mux_pane_fed end
            end
        end
    end
end

#__take_input [*, c:MuxClient | end:flag] -> [*]
# The whole keys that wait; end: what is there is all there will be.
word __take_input
    let c_:MuxClient end_ in
        0 let used in
            begin
                c_.in@ strbuf_data used + c_.in@ strbuf_len used - let s:str in
                    # (a script has the key before: these come after what it does)
                    s.len 0 == c_.held@ or if break end
                    c_.paste@ if
                        s "\e[201~" index_of let at in
                            at 0 >= if
                                c_ s.ptr at __pasted c_ 0 __paste_edge used at + 6 + used!
                            else
                                end_ if 0 else s "\e[201~" __tail_of end let keep in
                                    c_ s.ptr s.len keep - __pasted
                                    used s.len + keep - used!
                                end
                                break
                            end
                        end
                    else
                        s end_ mux_token let n in
                            n 0 == if break end
                            used n + used!
                            # (the buffer may move while the key is seen to)
                            s.ptr n str_copy let one:str in c_ one __token one str_free end
                            # (the client may have gone by that)
                            c_.s@ 0 == if c_.in@ strbuf_len used! break end
                        end
                    end
                end
            again
            used if c_.in@ strbuf_data used + c_.in@ strbuf_len used - str_copy let rest:str in c_.in@ strbuf_reset rest strbuf_append c_.in! rest str_free end end
        end
        c_.in@ strbuf_len if c_.m@ Mux.now@ else 0 end c_.in_since!
    end
end

#__seen_changes [* | c:MuxClient] -> [* | n:int]
# Another number when something changed that the client shows.
word __seen_changes
    let c_:MuxClient in
        c_.m@ Mux.changes@ 1000003 *
        c_.s@ if c_ mux_window_of let w:MuxWindow in w if w.changes@ + w.id@ 40 shl + end end end
    end
end

#mux_input [*, c:MuxClient | s:str] -> [*]
# Bytes from the client's terminal.
word mux_input
    let c_:MuxClient s:str in
        c_.m@ let m:Mux in
            m mux_use c_.used!
            c_.s@ if c_.s@ m mux_use MuxSession.used! end
            # (the window is as large as the one that is used wants)
            c_ mux_fit
            c_.in@ s strbuf_append c_.in!
            c_ __seen_changes let before in
                c_ 0 __take_input
                # (the picture that follows is not to wait, see mux_picture)
                m.clients@ c_ da_find 0 >= if m.now@ c_.typed! c_ __seen_changes before != if 1 c_.at_once! end end
            end
        end
    end
end

#mux_let_go [* | c:MuxClient] -> [*]
# The keys that waited for a script (mux_scripts.sl).
word mux_let_go
    let c_:MuxClient in
        c_.held@ 0 == if ret end
        0 c_.held!
        c_ __seen_changes let before in
            c_ 0 __take_input
            c_.m@ Mux.clients@ c_ da_find 0 >= if c_ __seen_changes before != if 1 c_.at_once! end end
        end
    end
end

#mux_client_tick [* | c:MuxClient] -> [* | wait_ms:int]
# What is due for the client: an Escape that stays alone, a message's end, the
# end of a repeat, the clock in the status line.  In how many milliseconds to
# look again (-1: when something happens).
word mux_client_tick
    let c_:MuxClient in
        c_.m@ -1 let m:Mux wait in
            c_.held@ if
                c_.held@ m.now@ <= if c_ mux_let_go else wait c_.held@ m.now@ - __sooner wait! end
            elif c_.in@ strbuf_len if
                c_.in_since@ m MuxOpt.escape_time mux_number 1000000 * + m.now@ - let left in
                    left 0 <= c_.paste@ not and if c_ 1 __take_input else wait left __sooner wait! end
                end
            end
            c_.select_until@ if
                c_.select_until@ m.now@ <= if c_ __mouse_due end
                c_.select_until@ if wait c_.select_until@ m.now@ - __sooner wait! end
            end
            c_.until@ if
                c_.until@ m.now@ - let left in left 0 <= if c_ mux_over_end else wait left __sooner wait! end end
            end
            c_.repeat_until@ if
                c_.repeat_until@ m.now@ - let left in
                    left 0 <= if 0 c_.repeat_until! 0 c_.table! m mux_changed else wait left __sooner wait! end
                end
            end
            c_ MuxOpt.status_interval mux_c_number c_ mux_status_rows and if
                c_ MuxOpt.status_interval mux_c_number 1000000000 * let every in
                        c_.drawn@ every + m.now@ - let left in
                        left 0 <= if m mux_changed 0 left! end
                        wait left __sooner wait!
                    end
                end
            end
            wait
        end
    end
end

#__sooner [*, wait_ms:int | ns:int] -> [* | wait_ms:int]
word __sooner let ms ns in ns 999999 + 1000000 / let other in ms 0 < other ms < or if other else ms end end end end

# ---------------------------------------------------------------------------
#  The mouse
# ---------------------------------------------------------------------------

const __DRAG_BORDER 1
const __DRAG_PANE 2             # a program gets all of it until the button is let go
const __DRAG_WAIT 3             # pressed in a pane: a selection when the mouse moves
const __DRAG_SELECT 4
const __DRAG_BOUND 5            # what a binding was for
const __DRAG_NS 40000000        # outside the pane the view moves a line each time
const __WHEEL_LINES 5
const __CLICK_NS 400000000      # clicks closer than this are one double click

#__node_in? [*, n:MuxNode | of:MuxNode] -> [* | flag:flag]
# Whether the tree (still) has the node.
word __node_in?
    let n:MuxNode of:MuxNode in
        of 0 == if 0 ret end
        n of == if 1 ret end
        of.kids@ if of mux_kids for i in n of i mux_kid __node_in? if 1 ret end end end
        0
    end
end

#__mouse_status [*, c:MuxClient, col:int, button:int | press:flag] -> [*]
# On the status line: a window's name chooses it, the wheel goes through them.
word __mouse_status
    let c_:MuxClient col button press in
        press not if ret end
        c_.s@ button VT_MOUSE_WHEEL_UP VT_MOUSE_WHEEL_DOWN bor band let s:MuxSession wheel in
            wheel if s button 1 band if 1 else -1 end mux_window_next mux_window_select c_ mux_fit ret end
            c_.tabs@ da_len 3 / for i in
                col c_.tabs@ i 3 * 1 + da_get >= col c_.tabs@ i 3 * 2 + da_get < and if
                    s.windows@ da_len for j in
                        s j mux_window_at let w:MuxWindow in w.id@ c_.tabs@ i 3 * da_get == if w mux_window_select c_ mux_fit ret end end
                    end
                end
            end
        end
    end
end

#__mouse_drag [*, c:MuxClient, w:MuxWindow, row:int | col:int] -> [*]
# The border held follows the mouse.
word __mouse_drag
    let c_:MuxClient w:MuxWindow r k in
        c_.drag_node@ as MuxNode let n:MuxNode in
            # (the layout may be another one since it was pressed)
            n w.root@ __node_in? if c_.drag_kid@ n mux_kids 1 - < w.zoom@ not and else 0 end if
                n c_.drag_kid@ mux_kid let kid:MuxNode in
                    n.kind@ MUX_ROWS == if r kid.row@ kid.rows@ + - else k kid.col@ kid.cols@ + - end let by in
                        by if n c_.drag_kid@ by mux_border_move if w mux_arrange end end
                    end
                end
            else 0 c_.drag! end
        end
    end
end

#__mouse_program [*, p:MuxPane, row:int, col:int, button:int | event:int] -> [*]
# The event for the program in the pane, at its place in there.
word __mouse_program
    let p:MuxPane r k button event in
        32 strbuf_new p.vt@ r p.row@ - 0 max p.rows@ 1 - min k p.col@ - 0 max p.cols@ 1 - min button event vt_append_mouse let sb in
            p sb strbuf_str mux_pane_write sb strbuf_free
        end
    end
end

#__mouse_press [*, c:MuxClient, p:MuxPane, row:int | col:int] -> [*]
# The left button on a pane whose program does not want it: a selection may
# begin, the second and the third time quickly at one place a word and a line.
word __mouse_press
    let c_:MuxClient p:MuxPane r k in
        c_.m@ Mux.now@ let now in
            r c_.click_row@ == k c_.click_col@ == and now c_.clicked@ - __CLICK_NS < and c_.clicks@ 3 < and if c_.clicks@ 1 + else 1 end c_.clicks!
            now c_.clicked! r c_.click_row! k c_.click_col!
        end
        __DRAG_WAIT c_.drag! p.id@ as ptr c_.drag_node!
        0 c_.select_until!
        c_.clicks@ 1 > if p r p.row@ - k p.col@ - c_.clicks@ mux_copy_click
        elif p.copy@ if p "clear-selection" "" mux_copy_do drop end
    end
end

#__mouse_select [*, c:MuxClient, row:int, col:int | release:flag] -> [*]
# The mouse moves with the button held, or the button is let go: then what is
# selected is copied and the copy mode left.
word __mouse_select
    let c_:MuxClient r k release in
        c_.m@ c_.drag_node@ as int mux_pane_id let p:MuxPane in
            p 0 == if 0 c_.drag! ret end
            r p.row@ - k p.col@ - let row col in
                c_.drag@ __DRAG_WAIT == r c_.click_row@ == k c_.click_col@ == and not and if
                    c_.clicks@ 1 == if p c_.click_row@ p.row@ - c_.click_col@ p.col@ - mux_copy_press end
                    __DRAG_SELECT c_.drag!
                end
                c_.drag@ __DRAG_SELECT == release not and if
                    p row col mux_copy_drag
                    row c_.drag_row! col c_.drag_col! c_.m@ Mux.now@ __DRAG_NS + c_.select_until!
                end
            end
            release if
                0 c_.select_until!
                c_.drag@ __DRAG_SELECT == if p "copy-pipe-and-cancel" "" mux_copy_do drop
                elif c_.clicks@ 1 > p.copy@ and if
                    # (seen for a moment, and a third click may come)
                    p "copy-pipe-no-clear" "" mux_copy_do drop
                    c_.m@ Mux.now@ __CLICK_NS + c_.select_until!
                end
            end
        end
    end
end

#__mouse_due [* | c:MuxClient] -> [*]
# The time of select_until: the mouse is held above a pane or under it, or the
# word that was clicked on has been seen.
word __mouse_due
    let c_:MuxClient in
        0 c_.select_until!
        c_.m@ c_.drag_node@ as int mux_pane_id let p:MuxPane in
            p if
                c_.drag@ __DRAG_SELECT == if
                    c_.drag_row@ p.rows@ u>= if p c_.drag_row@ c_.drag_col@ mux_copy_drag c_.m@ Mux.now@ __DRAG_NS + c_.select_until! end
                elif c_.drag@ 0 == if p "cancel" "" mux_copy_do drop end
            end
        end
    end
end

#__mouse_wheel [*, c:MuxClient, p:MuxPane | up:flag] -> [*]
# The wheel over a program that does not want it: the history, or on the
# alternate screen, which has none, the arrows.
word __mouse_wheel
    let c_:MuxClient p:MuxPane up in
        p.copy@ 0 == p.vt@ vt_alt? and if
            64 strbuf_new __WHEEL_LINES 2 - for p.vt@ up if TUI_KEY_UP else TUI_KEY_DOWN end mux_append_key end let sb in
                p sb strbuf_str mux_pane_write sb strbuf_free
            end
            ret
        end
        p.copy@ 0 == if
            up not if ret end
            p mux_copy_start 1 p mux_copy swap MuxCopy.wheel!
        end
        p __WHEEL_LINES up if neg end mux_copy_scroll
    end
end

#mux_mouse [*, c:MuxClient | s:str] -> [*]
# A mouse report of the client's terminal (ESC [ < button ; col ; row M or m).
word mux_mouse
    let c_:MuxClient s:str in
        s.ptr 3 + s.len 4 - 0 max ';' split_char let l in
            defer l strlist_free end
            l strlist_len 3 != if ret end
            l 0 strlist_get parse_int l 1 strlist_get parse_int l 2 strlist_get parse_int let code ok1 col ok2 row ok3 in
                ok1 ok2 and ok3 and not if ret end
                s.ptr s.len + 1 - c@ 'm' == code 32 band 0 != let release moved in
                    code 32 bnot band let button in
                        c_ row 1 - 0 max c_.rows@ 1 - min col 1 - 0 max c_.cols@ 1 - min button release if VT_MOUSE_RELEASE elif moved if VT_MOUSE_MOVE else VT_MOUSE_PRESS end __mouse_at
                    end
                end
            end
        end
    end
end

#__mouse_bound [*, c:MuxClient, row:int, col:int, button:int | event:int] -> [* | done:flag]
# What a key's binding has for it runs, about the pane or the window that the
# mouse is on.
word __mouse_bound
    let c_:MuxClient row col button event in
        c_.s@ c_ mux_window_of let s:MuxSession w:MuxWindow in
            w 0 == if 0 ret end
            button 3 band button VT_MOUSE_WHEEL_UP band if 1 band MUX_MOUSE_WHEEL + elif event VT_MOUSE_RELEASE == if MUX_MOUSE_UP + end let kind in
                kind 8 >= button 3 band 3 == or if 0 ret end
                w.active@ as MuxPane MUX_ON_PANE let p:MuxPane where in
                    c_ mux_status_rows row c_ mux_status_row == and if
                        MUX_ON_STATUS where!
                        c_.tabs@ da_len 3 / for i in
                            col c_.tabs@ i 3 * 1 + da_get >= col c_.tabs@ i 3 * 2 + da_get < and if
                                s.windows@ da_len for j in
                                    s j mux_window_at let one:MuxWindow in one.id@ c_.tabs@ i 3 * da_get == if one w! w.active@ as MuxPane p! end end
                                end
                            end
                        end
                    else
                        w.zoom@ not if
                            w.root@ row c_ mux_view_row - c_.top@ + col c_.side@ + mux_at let n:MuxNode border in
                                n 0 == if 0 ret end
                                border 0 >= if MUX_ON_BORDER where! else n.pane@ as MuxPane p! end
                            end
                        end
                    end
                    kind 3 * where + MUX_KEY_MOUSE +
                    button VT_MOUSE_SHIFT band if TUI_MOD_SHIFT bor end button VT_MOUSE_ALT band if TUI_MOD_ALT bor end button VT_MOUSE_CTRL band if TUI_MOD_CTRL bor end
                    c_.m@ let key m:Mux in
                        0 as MuxBinding let b:MuxBinding in
                            p.copy@ if m w __copy_table key mux_binding b! end
                            b 0 == if m "root" key mux_binding b! end
                            b 0 == if 0 ret end
                            # (nothing of the press is anybody else's)
                            event VT_MOUSE_PRESS == kind MUX_MOUSE_WHEEL < and if __DRAG_BOUND c_.drag! end
                            row c_.menu_row! col c_.menu_col!
                            b.command@ str_copy let text:str in
                                m c_ mux_call_new let k:MuxCall in k s w p __point_at m c_ k text __run_call end
                                text str_free
                            end
                            # (for those that keys open)
                            m.clients@ c_ da_find 0 >= if c_.over@ MuxOver.menu != if -1 c_.menu_row! end end
                        end
                    end
                end
            end
        end
        1
    end
end

#__mouse_at [*, c:MuxClient, row:int, col:int, button:int | event:int] -> [*]
word __mouse_at
    let c_:MuxClient row col button event in
        c_.over@ MuxOver.menu == if
            # (the button that opened it may be let go where it was pressed)
            event VT_MOUSE_RELEASE == if
                c_.drag@ __DRAG_BOUND == row c_.menu_row@ != col c_.menu_col@ != or and if c_ row col button 0 __menu_mouse end
                0 c_.drag!
            elif event VT_MOUSE_PRESS == if c_ row col button 1 __menu_mouse end
            ret
        end
        event VT_MOUSE_MOVE == if c_.drag@ __DRAG_BOUND != if c_ row col button event __mouse_plain end ret end
        event VT_MOUSE_PRESS == if
            c_.drag@ 0 == c_.over@ MuxOver.nothing == and if c_ row col button event __mouse_bound if ret end end
            c_ row col button event __mouse_plain ret
        end
        c_.drag@ __DRAG_BOUND == if 0 c_.drag! else c_ row col button event __mouse_plain end
        c_.over@ MuxOver.nothing == if c_ row col button event __mouse_bound drop end
    end
end

#__mouse_plain [*, c:MuxClient, row:int, col:int, button:int | event:int] -> [*]
# What the mouse does by itself.
word __mouse_plain
    let c_:MuxClient row col button event in
        c_ mux_window_of c_.m@ let w:MuxWindow m:Mux in
            w 0 == if ret end
            event VT_MOUSE_PRESS == let press in
                press if
                    c_.over@ match
                        [MuxOver.message | MuxOver.numbers] => c_ mux_over_end
                        [MuxOver.nothing] =>
                        [MuxOver.tree | MuxOver.help] =>
                            button VT_MOUSE_WHEEL_UP == if c_ TUI_KEY_UP "" mux_key elif button VT_MOUSE_WHEEL_DOWN == if c_ TUI_KEY_DOWN "" mux_key
                            elif c_.over@ MuxOver.tree == if
                                c_.scroll@ row + c_ mux_view_row - let at in
                                    at c_.list@ strlist_len u< if at c_.at@ == if c_ TUI_KEY_ENTER "" mux_key else at c_.at! m mux_changed end end
                                end
                            end
                            ret
                        [_] => ret
                    end
                end
                c_.drag@ 0 == c_ mux_status_rows and row c_ mux_status_row == and if c_ col button press __mouse_status ret end
                row c_ mux_view_row - c_.top@ + col c_.side@ + let r k in
                    c_.drag@ if
                        c_.drag@ __DRAG_BORDER == if c_ w r k __mouse_drag
                        elif c_.drag@ __DRAG_WAIT >= if c_ r k event VT_MOUSE_RELEASE == __mouse_select
                        else
                            m c_.drag_node@ as int mux_pane_id let p:MuxPane in p if p r k button event __mouse_program else 0 c_.drag! end end
                        end
                        event VT_MOUSE_RELEASE == if 0 c_.drag! end
                        ret
                    end
                    w.zoom@ if w.root@ w.active@ mux_leaf_of -1 else w.root@ r k mux_at end let n:MuxNode border in
                        n 0 == if ret end
                        border 0 >= if
                            press button VT_MOUSE_LEFT == and if __DRAG_BORDER c_.drag! n c_.drag_node! border c_.drag_kid! end
                            ret
                        end
                        n.pane@ as MuxPane let p:MuxPane in
                            button VT_MOUSE_WHEEL_UP band 0 != let wheel in
                                press wheel not and w.active@ p != and if p mux_pane_select end
                                p.vt@ vt_mouse 0 != p.copy@ 0 == and if
                                    p r k button event __mouse_program
                                    press wheel not and if __DRAG_PANE c_.drag! p.id@ as ptr c_.drag_node! end
                                    ret
                                end
                                press not if ret end
                                wheel if c_ p button 1 band 0 == __mouse_wheel
                                elif button VT_MOUSE_LEFT == if c_ p r k __mouse_press end
                            end
                        end
                    end
                end
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  The commands: sessions and clients
# ---------------------------------------------------------------------------

#mux_config [*, m:Mux, path:str | needed:flag] -> [*]
# The file of settings: its commands are run, before there is a session.  What
# is wrong is told to the first client.
word mux_config
    let m:Mux path:str needed in
        m Mux.config.addr path mux_reset_str
        m 0 as MuxClient mux_call_new let k:MuxCall in
            k path mux_read not needed and if k.out@ "cannot read " strbuf_append path strbuf_append k.out! end
            k.wait@ if k.wait@ k.out@ strbuf_str k.failed@ mux_wait_end
            else m k.out@ strbuf_str mux_tell end
            k mux_call_free
        end
    end
end

#mux_show [*, c:MuxClient | s:MuxSession] -> [*]
# The client shows another session.
word mux_show
    let c_:MuxClient s:MuxSession in
        c_.s@ 0 == let first in
            c_.s@ s != if c_.s@ c_.before! s c_.s! end
            first if s.m@ MuxEvent.client_attached s s.cur@ as MuxWindow 0 as MuxPane c_.name@ mux_event end
        end
        s.m@ mux_use s.used!
        c_ mux_fit
        s.m@ let m:Mux in
            m mux_changed
            m.config_said@ nip if c_ m.config_said@ mux_show_answer m Mux.config_said.addr "" mux_reset_str end
        end
    end
end

#mux_leave [*, c:MuxClient | why:str] -> [*]
# The client is told to go.
word mux_leave let c_:MuxClient why:str in c_.left.addr why mux_reset_str end end

#__start_dir [* | k:MuxCall] -> [* | dir:str]
# Where a new pane starts: -c, where the shell is, or where the pane is (a new
# string).
word __start_dir
    let k:MuxCall in
        k 'c' mux_opt? if
            k 'c' mux_opt let dir:str in
                dir "/" starts_with? if dir str_copy
                elif dir "#" starts_with? if k dir mux_format_for
                elif k.cwd@ nip if k.cwd@ dir path_join
                else dir str_copy end
            end
            ret
        end
        k.shell@ k.cwd@ nip 0 > and if k.cwd@ str_copy
        elif k.p@ if k.p@ mux_pane_dir
        else "HOME" getenv not if 2drop "/" end str_copy end
    end
end

#__command_of [*, k:MuxCall | from:int] -> [* | command:str]
# What a pane is to run: one word is a line for the shell, several are a
# program and its arguments (a new string).
word __command_of
    let k:MuxCall from in
        k mux_words from - let n in
            n 0 <= if "" str_copy ret end
            n 1 == if k from mux_word str_copy ret end
            64 strbuf_new let sb in
                n for i in
                    i if sb ' ' strbuf_append_char sb! end
                    k from i + mux_word "'" "'\\''" replace let one:str in sb "'" strbuf_append one strbuf_append "'" strbuf_append sb! one str_free end
                end
                sb strbuf_detach
            end
        end
    end
end

#mux_format_for [*, k:MuxCall | text:str] -> [* | s:str]
# A format with the names of what the call is about (a new string).
word mux_format_for
    let k:MuxCall text:str in
        MuxWho.size halloc as MuxWho let who:MuxWho in
            k.m@ who.m! k.c@ who.c! k.s@ who.s! k.w@ who.w! k.p@ who.p!
            who text 0 mux_format who hfree
        end
    end
end

#__number_opt [*, k:MuxCall, letter:int | default:int] -> [* | n:int]
word __number_opt
    let k:MuxCall ch default in k ch mux_opt? if k ch mux_opt parse_int not if drop default end else default end end
end

#__print_new [*, k:MuxCall | default:str] -> [*]
# -P: says what was made, as -F wants it.
word __print_new
    let k:MuxCall default:str in
        k 'P' mux_opt? if k k 'F' mux_opt? if k 'F' mux_opt else default end mux_format_for let t:str in k t mux_say t str_free end end
    end
end

#__do_new_session [* | k:MuxCall] -> [*]
word __do_new_session
    let k:MuxCall in
        k 'd' mux_opt? not if k __may_attach not if ret end end
        k.m@ let m:Mux in
            k 's' mux_opt mux_session_name let name:str in
                name.len if m name mux_session_named else 0 as MuxSession end let old:MuxSession in
                    old if
                        k 'A' mux_opt? if
                            k old old.cur@ as MuxWindow old.cur@ MuxWindow.active@ as MuxPane __point_at
                            k __attach
                        else "there is already a session " name str_cat let t:str in k t mux_fail t str_free end end
                        name str_free ret
                    end
                    k __start_dir k 0 __command_of let dir:str command:str in
                        m name dir mux_session_new let s:MuxSession in
                            k.env@ nip if s.env.addr k.env@ mux_reset_str end
                            s k 'n' mux_opt command dir -1 k 'x' k.cols@ __number_opt k 'y' k.rows@ __number_opt __first_window let w:MuxWindow in
                                k s w w.active@ as MuxPane __point_at
                            end
                        end
                        dir str_free command str_free
                    end
                end
                name str_free
            end
            k "#{session_name}:" __print_new
            k 'd' mux_opt? not if k __attach end
        end
    end
end

#__first_window [*, s:MuxSession, name:str, command:str, cwd:str, index:int, cols:int | rows:int] -> [* | w:MuxWindow]
# A session's first window, of that size from the start.
word __first_window
    let s:MuxSession name:str command:str cwd:str index cols rows in
        s name command cwd index mux_window_new let w:MuxWindow in w rows cols mux_window_resize w end
    end
end

#__attach [* | k:MuxCall] -> [*]
# The client shows the session of the call; the shell becomes a client
# (mux_net.sl sees to that: k.attach).
word __attach
    let k:MuxCall in
        k.c@ if k.c@ k.s@ mux_show
        elif k.shell@ if
            k __may_attach not if ret end
            k 'd' mux_opt? k 'A' mux_opt? not and k.command@ as MuxCommand MuxCommand.name@ "attach-session" streq and if k __others_leave end k.s@ k.attach!
        else k "needs a terminal" mux_fail end
    end
end

#__may_attach [* | k:MuxCall] -> [* | flag:flag]
# Whether the shell can show a session: it has a terminal, and is not in a
# pane (which would show itself).
word __may_attach
    let k:MuxCall in
        k.c@ if 1 ret end
        k.tty@ not if k "needs a terminal" mux_fail 0 ret end
        k "L2MUX" mux_call_env nip if k "this is a pane already; unset L2MUX to have one in the other" mux_fail 0 ret end
        1
    end
end

#mux_call_env [*, k:MuxCall | name:str] -> [* | value:str]
# A variable of the shell, "" for none.
word mux_call_env let k:MuxCall name:str in k.env@ name mux_env_get end end

#__others_leave [* | k:MuxCall] -> [*]
word __others_leave
    let k:MuxCall in
        k.m@ Mux.clients@ let l in l da_len for i in l i da_get as MuxClient let c_:MuxClient in c_.s@ k.s@ == c_ k.c@ != and if c_ "detached" mux_leave end end end end
    end
end

#__do_attach [* | k:MuxCall] -> [*]
word __do_attach
    let k:MuxCall in
        k MuxWhat.pane mux_aimed not if ret end
        k 't' mux_opt nip if k.w@ mux_window_select k.p@ mux_pane_select end
        k __attach
    end
end

#__someone [* | k:MuxCall] -> [* | c:MuxClient]
# The client that is meant: the one whose key it was; for the shell the one
# that was used last of those that show the call's session, or of all.
word __someone
    let k:MuxCall in
        k.c@ if k.c@ ret end
        0 as MuxClient let best:MuxClient in
            k.m@ Mux.clients@ let l in
                l da_len for i in
                    l i da_get as MuxClient let c_:MuxClient in
                        c_.s@ if
                            best 0 == if 1
                            elif c_.s@ k.s@ == best.s@ k.s@ == != if c_.s@ k.s@ ==
                            else c_.used@ best.used@ > end if c_ best! end
                        end
                    end
                end
            end
            best
        end
    end
end

#__do_switch [* | k:MuxCall] -> [*]
word __do_switch
    let k:MuxCall in
        k.m@ k __someone let m:Mux c_:MuxClient in
            c_ 0 == if k "there is no client" mux_fail ret end
            k 'l' mux_opt? if c_.before@ if c_ c_.before@ as MuxSession mux_show else k "there is no last session" mux_fail end ret end
            k 'n' mux_opt? k 'p' mux_opt? or if
                m.sessions@ da_len m.sessions@ c_.s@ da_find let n at in
                    c_ m at k 'n' mux_opt? if 1 else -1 end + n + n % mux_session_at mux_show
                end
                ret
            end
            k MuxWhat.pane mux_aimed not if ret end
            k 't' mux_opt nip if k.w@ mux_window_select k.p@ mux_pane_select end
            c_ k.s@ mux_show
        end
    end
end

#__do_detach [* | k:MuxCall] -> [*]
word __do_detach
    let k:MuxCall in
        k 's' mux_opt? if
            k k 's' mux_opt MuxWhat.session mux_aim not if ret end
            k.m@ Mux.clients@ let l in l da_len for i in l i da_get as MuxClient let c_:MuxClient in c_.s@ k.s@ == if c_ "detached" mux_leave end end end end
        elif k 'a' mux_opt? if k __others_leave
        elif k.c@ if k.c@ "detached" mux_leave
        else
            k __someone let c_:MuxClient in c_ if c_ "detached" mux_leave else k "there is no client" mux_fail end end
        end
    end
end

#__do_suspend [* | k:MuxCall] -> [*]
# Back to the shell that the client was started from, until it says `fg`.
word __do_suspend let k:MuxCall in k __someone let c_:MuxClient in c_ if 1 c_.sleep! end end end end

#__do_refresh [* | k:MuxCall] -> [*]
word __do_refresh let k:MuxCall in k __someone let c_:MuxClient in c_ if 1 c_.all! end end end end

#__list_line [*, k:MuxCall | default:str] -> [*]
# A line of a list: as -F wants it, or as it is.
word __list_line
    let k:MuxCall default:str in
        k k 'F' mux_opt? if k 'F' mux_opt else default end mux_format_for let t:str in k t mux_say t str_free end
    end
end

#__do_list_sessions [* | k:MuxCall] -> [*]
word __do_list_sessions
    let k:MuxCall in
        k.m@ let m:Mux in
            m.sessions@ da_len for i in
                m i mux_session_at let s:MuxSession in
                    k s s.cur@ as MuxWindow s.cur@ MuxWindow.active@ as MuxPane __point_at
                    s.created@ dup local_offset let at offset in
                        "#{session_name}: #{session_windows} windows (created %a %b %e %H:%M:%S %Y)#{?session_attached, (attached),}" at offset time_format let line:str in
                            k line __list_line line str_free
                        end
                    end
                end
            end
        end
    end
end

#__do_list_windows [* | k:MuxCall] -> [*]
word __do_list_windows
    let k:MuxCall in
        k 'a' mux_opt? not if k MuxWhat.session mux_aimed not if ret end end
        k.m@ k.s@ let m:Mux only:MuxSession in
            m.sessions@ da_len for i in
                m i mux_session_at let s:MuxSession in
                    k 'a' mux_opt? s only == or if
                        s.windows@ da_len for j in
                            s j mux_window_at let w:MuxWindow in
                                k s w w.active@ as MuxPane __point_at
                                k k 'a' mux_opt? if "#{session_name}:#I: #W#F (#{window_panes} panes) [#{window_width}x#{window_height}] #{window_id}"
                                else "#I: #W#F (#{window_panes} panes) [#{window_width}x#{window_height}] #{window_id}#{?window_active, (active),}" end __list_line
                            end
                        end
                    end
                end
            end
        end
    end
end

#__do_list_panes [* | k:MuxCall] -> [*]
word __do_list_panes
    let k:MuxCall in
        k 'a' mux_opt? not if k k 's' mux_opt? if MuxWhat.session else MuxWhat.window end mux_aimed not if ret end end
        k.m@ k.s@ k.w@ let m:Mux only:MuxSession one:MuxWindow in
            m.sessions@ da_len for i in
                m i mux_session_at let s:MuxSession in
                    s.windows@ da_len for j in
                        s j mux_window_at let w:MuxWindow in
                            k 'a' mux_opt? if 1 elif k 's' mux_opt? if s only == else w one == end if
                                w.panes@ da_len for h in
                                    k s w w h mux_pane_at __point_at
                                    k k 'a' mux_opt? if "#{session_name}:#I.#P: [#{pane_width}x#{pane_height}] [history #{history_size}/#{history_limit}, #{history_bytes} bytes] #{pane_id}#{?pane_active, (active),}"
                                    elif k 's' mux_opt? if "#I.#P: [#{pane_width}x#{pane_height}] [history #{history_size}/#{history_limit}, #{history_bytes} bytes] #{pane_id}#{?pane_active, (active),}"
                                    else "#P: [#{pane_width}x#{pane_height}] [history #{history_size}/#{history_limit}, #{history_bytes} bytes] #{pane_id}#{?pane_active, (active),}" end __list_line
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

#__do_list_clients [* | k:MuxCall] -> [*]
word __do_list_clients
    let k:MuxCall in
        k.c@ let before:MuxClient in
            k.m@ Mux.clients@ let l in
                l da_len for i in
                    l i da_get as MuxClient let c_:MuxClient in
                        c_.s@ if c_ k.c! k "#{client_name}: #{client_session} [#{client_width}x#{client_height}]" __list_line end
                    end
                end
            end
            before k.c!
        end
    end
end

#__do_has_session [* | k:MuxCall] -> [*]
word __do_has_session MuxWhat.session mux_aimed drop end

#__do_kill_session [* | k:MuxCall] -> [*]
word __do_kill_session
    let k:MuxCall in
        k MuxWhat.session mux_aimed not if ret end
        k.m@ k.s@ let m:Mux s:MuxSession in
            k 'a' mux_opt? if
                0 let i in while i m.sessions@ da_len < do m i mux_session_at s == if i 1 + i! else m i mux_session_at mux_session_close end end end
            else s mux_session_close end
        end
    end
end

#__do_kill_server [* | k:MuxCall] -> [*]
word __do_kill_server
    let k:MuxCall in
        k.m@ let m:Mux in
            while m.sessions@ da_len do m 0 mux_session_at mux_session_close end
            1 m.stop!
        end
    end
end

#__do_rename_session [* | k:MuxCall] -> [*]
word __do_rename_session
    let k:MuxCall in
        k MuxWhat.session mux_aimed not if ret end
        k 0 mux_word mux_session_name let name:str in
            k.m@ name mux_session_named let other:MuxSession in
                name.len 0 == if k "a session needs a name" mux_fail
                elif other other k.s@ != and if "there is already a session " name str_cat let t:str in k t mux_fail t str_free end
                else k.s@ MuxSession.name.addr name mux_reset_str k.m@ mux_changed k.m@ MuxEvent.session_renamed k.s@ 0 as MuxWindow 0 as MuxPane name mux_event end
            end
            name str_free
        end
    end
end

# ---------------------------------------------------------------------------
#  Windows
# ---------------------------------------------------------------------------

#__fits [* | k:MuxCall] -> [*]
# The window that the call's session shows now has the size its client wants.
word __fits
    let k:MuxCall in
        k.c@ if k.c@ mux_fit ret end
        k.m@ Mux.clients@ let l in
            l da_len for i in l i da_get as MuxClient let c_:MuxClient in c_.s@ if c_ mux_window_of c_.window@ != if c_ mux_fit end end end end
        end
    end
end

#__chosen_index [* | k:MuxCall] -> [* | index:int]
# The number a new window is to have (-t session:N), -1: the first free one,
# -2: it is taken.
word __chosen_index
    let k:MuxCall in
        k 't' mux_opt let t:str in
            t ':' index_of_byte let at in
                at 0 >= if t.ptr at + 1 + t.len at - 1 - else t end parse_int let n ok in
                    ok not if -1 ret end
                    n 0 < if -1 ret end
                    at 0 > if k.m@ t.ptr at __find_session else k.s@ end let s:MuxSession in
                        s 0 == if -1 ret end
                        s k.s!
                        s n mux_window_numbered if -2 else n end
                    end
                end
            end
        end
    end
end

#__do_new_window [* | k:MuxCall] -> [*]
word __do_new_window
    let k:MuxCall in
        k __chosen_index let index in
            index -2 == k 'k' mux_opt? not and if k "that number is taken" mux_fail ret end
            index 0 < if k k 't' mux_opt MuxWhat.session mux_aim not if ret end end
            k __start_dir k 0 __command_of let dir:str command:str in
                k.s@ let s:MuxSession in
                    index -2 == if
                        # (-k: in the place of the one that has it)
                        k MuxWhat.window mux_aimed drop k.w@ MuxWindow.index@ index!
                        s k 'n' mux_opt command dir s 100000 mux_free_number mux_window_new let w:MuxWindow in
                            k.w@ mux_window_close
                            s.windows@ dup w da_find da_remove drop s.windows! s w index mux_window_put
                            k s w w.active@ as MuxPane __point_at
                        end
                    else
                        k 'a' mux_opt? s.cur@ and if s s.cur@ MuxWindow.index@ 1 + __make_room s.cur@ MuxWindow.index@ 1 + index! end
                        s k 'n' mux_opt command dir index mux_window_new let w:MuxWindow in k s w w.active@ as MuxPane __point_at end
                    end
                    k 'd' mux_opt? not if k.w@ mux_window_select end
                end
                dir str_free command str_free
            end
            k __fits
            k "#{session_name}:#I.#P" __print_new
        end
    end
end

#__make_room [*, s:MuxSession | index:int] -> [*]
# No window has that number: those that follow each other from there go one on.
word __make_room
    let s:MuxSession index in
        s index mux_window_numbered let w:MuxWindow in
            w if s index 1 + __make_room index 1 + w.index! end
        end
    end
end

#__do_kill_window [* | k:MuxCall] -> [*]
word __do_kill_window
    let k:MuxCall in
        k MuxWhat.window mux_aimed not if ret end
        k 'a' mux_opt? if
            k.s@ k.w@ let s:MuxSession w:MuxWindow in
                0 let i in while i s.windows@ da_len < do s i mux_window_at w == if i 1 + i! else s i mux_window_at mux_window_close end end end
            end
        else k.w@ mux_window_close end
    end
end

#__choose [*, k:MuxCall | w:MuxWindow] -> [*]
# The window shown, as large as the client has room.
word __choose
    let k:MuxCall w:MuxWindow in
        w if w mux_window_select k __fits else k "there is no such window" mux_fail end
    end
end

#__do_select_window [* | k:MuxCall] -> [*]
word __do_select_window
    let k:MuxCall in
        k 'l' mux_opt? if k k.s@ MuxSession.last@ as MuxWindow __choose ret end
        k 'n' mux_opt? if k k.s@ 1 mux_window_next __choose ret end
        k 'p' mux_opt? if k k.s@ -1 mux_window_next __choose ret end
        k MuxWhat.window mux_aimed if k k.w@ __choose end
    end
end

#__do_next [*, k:MuxCall | by:int] -> [*]
# The next window or the one before; -a: that has something new to see.
word __do_next
    let k:MuxCall by in
        k MuxWhat.session mux_aimed not if ret end
        k.s@ let s:MuxSession in
            k 'a' mux_opt? if
                s.windows@ da_len 1 - for i in
                    s i 1 + by * mux_window_next let w:MuxWindow in w.bell@ w.activity@ or if k w __choose ret end end
                end
                k "no window has something new" mux_fail
            else k s by mux_window_next __choose end
        end
    end
end

word __do_next_window 1 __do_next end
word __do_previous_window -1 __do_next end

#__do_last_window [* | k:MuxCall] -> [*]
word __do_last_window
    let k:MuxCall in
        k MuxWhat.session mux_aimed not if ret end
        k.s@ MuxSession.last@ if k k.s@ MuxSession.last@ as MuxWindow __choose else k "there is no last window" mux_fail end
    end
end

#__do_rename_window [* | k:MuxCall] -> [*]
word __do_rename_window
    let k:MuxCall in
        k MuxWhat.window mux_aimed not if ret end
        k 0 mux_word mux_clean_name let name:str in
            k.w@ 0 MuxWindow.auto! k.w@ name mux_window_rename
            name str_free
        end
    end
end

#__do_move_window [* | k:MuxCall] -> [*]
# To another number, or another session.
word __do_move_window
    let k:MuxCall in
        k 'r' mux_opt? if k MuxWhat.session mux_aimed if k.s@ mux_renumber end ret end
        k 's' mux_opt? if k k 's' mux_opt MuxWhat.window mux_aim not if ret end end
        k.w@ let w:MuxWindow in
            k __chosen_index let index in
                index -2 == if k "that number is taken" mux_fail ret end
                index 0 < if k k 't' mux_opt MuxWhat.session mux_aim not if ret end end
                w.s@ k.s@ let from:MuxSession to:MuxSession in
                    index 0 < if to to MuxOpt.base_index mux_s_number mux_free_number index! end
                    from to == if
                        from.windows@ dup w da_find da_remove drop from.windows! from w index mux_window_put
                    else
                        w mux_window_leaves to w index mux_window_put
                        to.cur@ 0 == if w to.cur! end
                    end
                    k 'd' mux_opt? not if w mux_window_select end
                end
            end
        end
        k __fits
    end
end

#__do_swap_window [* | k:MuxCall] -> [*]
word __do_swap_window
    let k:MuxCall in
        k 's' mux_opt? if k k 's' mux_opt MuxWhat.window mux_aim not if ret end end
        k.w@ let a:MuxWindow in
            k MuxWhat.window mux_aimed not if ret end
            k.w@ let b:MuxWindow in
                a.s@ b.s@ != if k "the windows are of two sessions" mux_fail ret end
                a.s@ let s:MuxSession in
                    s.windows@ a da_find s.windows@ b da_find a.index@ b.index@ let ia ib na nb in
                        s.windows@ b ia da_set s.windows@ a ib da_set nb a.index! na b.index!
                    end
                end
                k 'd' mux_opt? not if b mux_window_select end
                k.m@ mux_changed
            end
        end
    end
end

#__do_find_window [* | k:MuxCall] -> [*]
# The next window with the words in its name, its title or on its screen.
word __do_find_window
    let k:MuxCall in
        k.s@ k mux_rest let s:MuxSession what:str in
            s.windows@ da_len for i in
                s i 1 + mux_window_next let w:MuxWindow in
                    w.name@ what contains_ci? let found in
                        w.panes@ da_len for j in
                            w j mux_pane_at let p:MuxPane in
                                p.title@ what contains_ci? if 1 found! end
                                p.vt@ vt_text drop let text:str in text what contains_ci? if 1 found! end text str_free end
                            end
                        end
                        found if k w __choose what str_free ret end
                    end
                end
            end
            "no window has " what str_cat let t:str in k t mux_fail t str_free end
            what str_free
        end
    end
end

# ---------------------------------------------------------------------------
#  Panes
# ---------------------------------------------------------------------------

#__size_opt [*, k:MuxCall | all:int] -> [* | size:int]
# -l N or N% of the lines or columns there are; -1 without.
word __size_opt
    let k:MuxCall all in
        k 'p' mux_opt? if all k 'p' mux_opt parse_int drop * 100 / ret end
        k 'l' mux_opt let t:str in
            t.len 0 == if -1 ret end
            t "%" strip_suffix let n:str part in n parse_int drop part if all * 100 / end end
        end
    end
end

#__do_split_window [* | k:MuxCall] -> [*]
word __do_split_window
    let k:MuxCall in
        k MuxWhat.pane mux_aimed not if ret end
        k __start_dir k 0 __command_of k.w@ k.p@ let dir:str command:str w:MuxWindow p:MuxPane in
            k 'h' mux_opt? if MUX_COLUMNS else MUX_ROWS end let kind in
                w 0 mux_zoom
                k k 'f' mux_opt? if kind MUX_ROWS == if w.rows@ else w.cols@ end else kind MUX_ROWS == if p.rows@ else p.cols@ end end __size_opt let size in
                    w k 'f' mux_opt? if 0 as MuxPane else p end kind size k 'b' mux_opt? command dir mux_pane_split let new:MuxPane in
                        dir str_free command str_free
                        new 0 == if k "there is no room for another pane" mux_fail ret end
                        k 'd' mux_opt? not if new mux_pane_select end
                        k 'Z' mux_opt? if w 1 mux_zoom end
                        k k.s@ w new __point_at
                    end
                end
            end
        end
        k "#{session_name}:#I.#P" __print_new
    end
end

#__do_kill_pane [* | k:MuxCall] -> [*]
word __do_kill_pane
    let k:MuxCall in
        k MuxWhat.pane mux_aimed not if ret end
        k 'a' mux_opt? if
            k.w@ k.p@ let w:MuxWindow p:MuxPane in
                0 let i in while i w.panes@ da_len < do w i mux_pane_at p == if i 1 + i! else w i mux_pane_at mux_pane_close end end end
            end
        else k.p@ mux_pane_close end
        k __fits
    end
end

#__toward [* | k:MuxCall] -> [*, kind:int, after:flag | given:flag]
# -U -D -L -R
word __toward
    let k:MuxCall in
        k 'U' mux_opt? if MUX_ROWS 0 1
        elif k 'D' mux_opt? if MUX_ROWS 1 1
        elif k 'L' mux_opt? if MUX_COLUMNS 0 1
        elif k 'R' mux_opt? if MUX_COLUMNS 1 1
        else 0 0 0 end
    end
end

#__do_select_pane [* | k:MuxCall] -> [*]
word __do_select_pane
    let k:MuxCall in
        k MuxWhat.pane mux_aimed not if ret end
        k 'T' mux_opt? if
            k 'T' mux_opt mux_clean_name let t:str in k.p@ MuxPane.title.addr t mux_reset_str t str_free end
            k.m@ mux_changed ret
        end
        k 'l' mux_opt? if k __do_last_pane ret end
        k.w@ MuxWindow.zoom@ let zoomed in
            k __toward let kind after given in
                given if
                    zoomed if k.w@ 0 mux_zoom end
                    k.p@ kind after mux_pane_toward let p:MuxPane in p if p k.p! end end
                end
            end
            k.p@ mux_pane_select
            k 'Z' mux_opt? zoomed and if k.w@ 1 mux_zoom end
        end
    end
end

#__do_last_pane [* | k:MuxCall] -> [*]
word __do_last_pane
    let k:MuxCall in
        k MuxWhat.window mux_aimed not if ret end
        k.w@ MuxWindow.last@ as MuxPane let p:MuxPane in p if p mux_pane_select else k "there is no last pane" mux_fail end end
    end
end

#__do_resize_pane [* | k:MuxCall] -> [*]
word __do_resize_pane
    let k:MuxCall in
        k MuxWhat.pane mux_aimed not if ret end
        k.w@ k.p@ let w:MuxWindow p:MuxPane in
            k 'Z' mux_opt? if
                w.zoom@ if w 0 mux_zoom else p mux_pane_select w 1 mux_zoom end
                ret
            end
            w 0 mux_zoom
            w.root@ p mux_leaf_of let n:MuxNode in
                k 'x' mux_opt? if n MUX_COLUMNS k 'x' mux_opt w.cols@ __lines mux_set_size end
                k 'y' mux_opt? if n MUX_ROWS k 'y' mux_opt w.rows@ __lines mux_set_size end
                k __toward let kind after given in
                    given if
                        k mux_words if k 0 mux_word parse_int not if drop 1 end else 1 end let by in
                            n kind after if by else by neg end mux_resize drop
                        end
                    end
                end
            end
            w mux_arrange
        end
    end
end

#__lines [*, text:str | all:int] -> [* | n:int]
# `20`, or `30%` of all.
word __lines let t:str all in t "%" strip_suffix let n:str part in n parse_int drop part if all * 100 / end end end end

#__do_swap_pane [* | k:MuxCall] -> [*]
word __do_swap_pane
    let k:MuxCall in
        k 's' mux_opt? if k k 's' mux_opt MuxWhat.pane mux_aim not if ret end end
        k.p@ let a:MuxPane in
            a.w@ let w:MuxWindow in
                w.panes@ a da_find w.panes@ da_len let at n in
                    k 'U' mux_opt? if w at n + 1 - n % mux_pane_at
                    elif k 'D' mux_opt? if w at 1 + n % mux_pane_at
                    else k MuxWhat.pane mux_aimed not if ret end k.p@ end let b:MuxPane in
                        a b mux_pane_swap
                        # (the active one stays active, where it is now)
                        w b.w@ == k 'd' mux_opt? not and if a mux_pane_select end
                    end
                end
            end
        end
    end
end

#__do_rotate_window [* | k:MuxCall] -> [*]
word __do_rotate_window
    let k:MuxCall in
        k MuxWhat.window mux_aimed not if ret end
        k.w@ let w:MuxWindow in
            w 0 mux_zoom
            w.panes@ da_len w.panes@ w.active@ da_find let n at in
                # (each swap brings a pane one place on)
                k 'D' mux_opt? if
                    n 1 - for i in w n 1 - i - mux_pane_at w n 2 - i - mux_pane_at mux_pane_swap end
                else
                    n 1 - for i in w i mux_pane_at w i 1 + mux_pane_at mux_pane_swap end
                end
                w at mux_pane_at mux_pane_select
            end
        end
    end
end

#__do_break_pane [* | k:MuxCall] -> [*]
# The pane in a window of its own.
word __do_break_pane
    let k:MuxCall in
        k 's' mux_opt? if k k 's' mux_opt MuxWhat.pane mux_aim not if ret end end
        k.s@ k.w@ k.p@ let s:MuxSession w:MuxWindow p:MuxPane in
            w.panes@ da_len 2 < if k "it is the only pane of its window" mux_fail ret end
            p mux_pane_off drop
            s k 'n' mux_opt p mux_window_with let new:MuxWindow in
                k 'd' mux_opt? not if new mux_window_select end
                k s new p __point_at
            end
        end
        k __fits
        k "#{session_name}:#I.#P" __print_new
    end
end

#__do_join_pane [* | k:MuxCall] -> [*]
# A pane of another window into this one.
word __do_join_pane
    let k:MuxCall in
        k 's' mux_opt? if k k 's' mux_opt MuxWhat.pane mux_aim not if ret end end
        k.p@ k.w@ let p:MuxPane from:MuxWindow in
            k.c@ if k.c@ mux_window_of let now:MuxWindow in now if k now.s@ now now.active@ as MuxPane __point_at end end end
            k MuxWhat.pane mux_aimed not if ret end
            k.p@ k.w@ let at:MuxPane w:MuxWindow in
                at p == if k "a pane cannot be joined to itself" mux_fail ret end
                k 'h' mux_opt? if MUX_COLUMNS else MUX_ROWS end let kind in
                    w 0 mux_zoom
                    at MUX_ROWS kind == if MuxPane.rows@ else MuxPane.cols@ end 3 < if k "there is no room for another pane" mux_fail ret end
                    k kind MUX_ROWS == if at.rows@ else at.cols@ end __size_opt let size in
                        p mux_pane_off let last in
                            w at p kind size k 'b' mux_opt? mux_pane_put drop
                            last if from mux_window_close end
                            k 'd' mux_opt? not if p mux_pane_select w mux_window_select end
                        end
                    end
                end
            end
        end
        k __fits
    end
end

#__layout_named [* | name:str] -> [* | layout:MuxLayout]
word __layout_named
    let name:str in
        MuxLayout.count for i in
            i as MuxLayout MuxLayout.name "_" "-" replace let t:str in
                t name streq t str_free if i as MuxLayout ret end
            end
        end
        -1 as MuxLayout
    end
end

#__do_select_layout [* | k:MuxCall] -> [*]
word __do_select_layout
    let k:MuxCall in
        k MuxWhat.window mux_aimed not if ret end
        k.w@ let w:MuxWindow in
            k 'E' mux_opt? if
                # the panes beside this one made as large as it
                w 0 mux_zoom
                w.root@ k.p@ mux_leaf_of let n:MuxNode in n.up@ if n.up@ mux_even w mux_arrange end end
                ret
            end
            k 'n' mux_opt? if w 1 __other_layout ret end
            k 'p' mux_opt? if w -1 __other_layout ret end
            k mux_words 0 == if w w.layout@ 0 max as MuxLayout mux_window_layout ret end
            k 0 mux_word __layout_named let layout in
                layout as int 0 < if
                    w k 0 mux_word mux_window_as let count in
                        count 0 < if "there is no layout " k 0 mux_word str_cat let t:str in k t mux_fail t str_free end
                        elif count 0 > if count w.panes@ da_len "the layout is for %d panes, there are %d" sprintf let t:str in k t mux_fail t str_free end end
                    end
                else w layout mux_window_layout end
            end
        end
    end
end

#__other_layout [*, w:MuxWindow | by:int] -> [*]
word __other_layout
    let w:MuxWindow by in w w.layout@ by + MuxLayout.count + MuxLayout.count % as MuxLayout mux_window_layout end
end

#__do_next_layout [* | k:MuxCall] -> [*]
word __do_next_layout let k:MuxCall in k MuxWhat.window mux_aimed if k.w@ 1 __other_layout end end end

#__do_respawn_pane [* | k:MuxCall] -> [*]
word __do_respawn_pane
    let k:MuxCall in
        k MuxWhat.pane mux_aimed not if ret end
        k.p@ MuxPane.over@ k 'k' mux_opt? or not if k "its program still runs (-k ends it)" mux_fail ret end
        k 0 __command_of let command:str in k.p@ command mux_respawn command str_free end
    end
end

#__do_display_panes [* | k:MuxCall] -> [*]
word __do_display_panes
    let k:MuxCall in
        k __someone let c_:MuxClient in
            c_ if
                MuxOver.numbers c_.over!
                k.m@ let m:Mux in m.now@ c_ MuxOpt.display_panes_time mux_c_number 1000000 * + c_.until! m mux_changed end
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  What is typed, what is seen
# ---------------------------------------------------------------------------

#__do_send_prefix [* | k:MuxCall] -> [*]
word __do_send_prefix
    let k:MuxCall in
        k MuxWhat.pane mux_aimed not if ret end
        8 strbuf_new k.p@ MuxPane.vt@ k.p@ MuxPane.w@ MuxWindow.s@ MuxOpt.prefix mux_s_number mux_append_key let sb in k.p@ sb strbuf_str mux_pane_write sb strbuf_free end
    end
end

#__do_send_keys [* | k:MuxCall] -> [*]
word __do_send_keys
    let k:MuxCall in
        k MuxWhat.pane mux_aimed not if ret end
        k.p@ let p:MuxPane in
            k 'R' mux_opt? if p.vt@ "\ec" vt_feed p mux_pane_fed end
            k 'N' 1 __number_opt 0 max 10000 min for
                k 'X' mux_opt? if
                    p.copy@ 0 == if k "the pane is not in copy mode" mux_fail ret end
                    k mux_words 0 == if k "which command?" mux_fail ret end
                    p k 0 mux_word k mux_words 1 > if k 1 mux_word else "" end mux_copy_do not if
                        "the copy mode has no command " k 0 mux_word str_cat let t:str in k t mux_fail t str_free end ret
                    end
                else
                    64 strbuf_new let sb in
                        k mux_words for i in
                            k i mux_word let word_:str in
                                k 'l' mux_opt? if 0 else word_ mux_key_parse end let key in
                                    key if sb p.vt@ key mux_append_key else sb word_ strbuf_append end sb!
                                end
                            end
                        end
                        p sb strbuf_str mux_pane_write
                        sb strbuf_free
                    end
                end
            end
        end
    end
end

#__line_opt [*, k:MuxCall, letter:int | default:int] -> [* | line:int]
# -S and -E: a row of the screen, a negative one of the history, `-` the
# first or the last there is.
word __line_opt
    let k:MuxCall ch default in
        k.p@ let p:MuxPane in
            p mux_line_last p.rows@ - 1 + let screen in
                k ch mux_opt? not if screen default + ret end
                k ch mux_opt "-" streq if ch 'S' == if p mux_line_first else p mux_line_last end ret end
                screen k ch mux_opt parse_int drop + p mux_line_first max p mux_line_last min
            end
        end
    end
end

#__do_capture_pane [* | k:MuxCall] -> [*]
# The pane's text: printed (-p), or as the first of the copied ones.
word __do_capture_pane
    let k:MuxCall in
        k MuxWhat.pane mux_aimed not if ret end
        k.p@ let p:MuxPane in
            k 'S' 0 __line_opt k 'E' p.rows@ 1 - __line_opt let from to in
                1024 strbuf_new to from - 1 + 0 max for i in
                    p from i + k 'e' mux_opt? mux_append_line
                    k 'J' mux_opt? if p from i + mux_line_goes_on? else 0 end not if '\n' strbuf_append_char end
                end let sb in
                    k 'p' mux_opt? if k.out@ sb strbuf_str strbuf_append k.out!
                    else k.m@ sb strbuf_str mux_buffer_add end
                    sb strbuf_free
                end
            end
        end
    end
end

#__do_copy_mode [* | k:MuxCall] -> [*]
word __do_copy_mode
    let k:MuxCall in
        k MuxWhat.pane mux_aimed not if ret end
        k 'q' mux_opt? if k.p@ mux_copy_end ret end
        k.p@ mux_copy_start
        k 'u' mux_opt? if k.p@ "page-up" "" mux_copy_do drop end
    end
end

#__do_paste_buffer [* | k:MuxCall] -> [*]
word __do_paste_buffer
    let k:MuxCall in
        k MuxWhat.pane mux_aimed not if ret end
        k.m@ let m:Mux in
            k 'b' 0 __number_opt let n in
                n 2 * m.buffers@ da_len >= if k "nothing was copied" mux_fail ret end
                m.buffers@ n strlist_get let text:str in
                    64 strbuf_new k.p@ MuxPane.vt@ text vt_append_paste let sb in k.p@ sb strbuf_str mux_pane_write sb strbuf_free end
                end
                k 'd' mux_opt? if m n mux_buffer_drop end
            end
        end
    end
end

#__do_list_buffers [* | k:MuxCall] -> [*]
word __do_list_buffers
    let k:MuxCall in
        k.m@ Mux.buffers@ let l in
            l strlist_len 0 == if k "nothing was copied" mux_say end
            l strlist_len for i in
                l i strlist_get let text:str in
                    64 strbuf_new i strbuf_append_int ": " strbuf_append text.len strbuf_append_int " bytes: \"" strbuf_append
                    text 60 utf8_truncate str_escape let t:str in t strbuf_append t str_free end '"' strbuf_append_char let sb in
                        k sb strbuf_str mux_say sb strbuf_free
                    end
                end
            end
        end
    end
end

#__buffer_set [*, k:MuxCall | text:str] -> [*]
# A text as if it had been copied; -w: for the terminals' clipboards too.
word __buffer_set
    let k:MuxCall text:str in
        k.m@ text mux_buffer_add
        k 'w' mux_opt? k.s@ and if k.s@ text mux_clipboard end
    end
end

#__do_set_buffer [* | k:MuxCall] -> [*]
word __do_set_buffer let k:MuxCall in k k 0 mux_word __buffer_set end end

#__file_named [*, k:MuxCall | given:str] -> [* | path:str]
# ~/ is the user's directory; one without a / at the start is in the caller's
# (a new string).
word __file_named
    let k:MuxCall given:str in
        given "~/" starts_with? if "HOME" getenv drop given.ptr 2 + given.len 2 - path_join
        elif given "/" starts_with? k.cwd@ nip 0 == or if given str_copy
        else k.cwd@ given path_join end
    end
end

#__do_load_buffer [* | k:MuxCall] -> [*]
word __do_load_buffer
    let k:MuxCall in
        k k 0 mux_word __file_named let path:str in
            path file_read let text:str ok in
                ok if k text __buffer_set text str_free else "cannot read " path str_cat let t:str in k t mux_fail t str_free end end
            end
            path str_free
        end
    end
end

#__do_save_buffer [* | k:MuxCall] -> [*]
# -a: at the end of what the file has.  A new file is for its owner only.
word __do_save_buffer
    let k:MuxCall in
        k.m@ Mux.buffers@ k 'b' 0 __number_opt let l n in
            n l strlist_len u< not if k "nothing was copied" mux_fail ret end
            k k 0 mux_word __file_named let path:str in
                path O_WRONLY O_CREAT bor O_CLOEXEC bor k 'a' mux_opt? if O_APPEND else O_TRUNC end bor 384 open_file let fd in
                    fd 0 < if -1 else fd as Fd l n strlist_get write_all fd as Fd close ignore end
                    0 < if "cannot write " path str_cat let t:str in k t mux_fail t str_free end end
                end
                path str_free
            end
        end
    end
end

#__do_show_buffer [* | k:MuxCall] -> [*]
word __do_show_buffer
    let k:MuxCall in
        k 'b' 0 __number_opt let n in
            n k.m@ Mux.buffers@ strlist_len u< if k.out@ k.m@ Mux.buffers@ n strlist_get strbuf_append k.out! else k "nothing was copied" mux_fail end
        end
    end
end

#__do_delete_buffer [* | k:MuxCall] -> [*]
word __do_delete_buffer let k:MuxCall in k.m@ k 'b' 0 __number_opt mux_buffer_drop end end

#__do_clear_history [* | k:MuxCall] -> [*]
word __do_clear_history let k:MuxCall in k MuxWhat.pane mux_aimed if k.p@ MuxPane.vt@ vt_history_clear end end end

#__do_display_message [* | k:MuxCall] -> [*]
word __do_display_message
    let k:MuxCall in
        k MuxWhat.pane mux_aimed not if ret end
        k mux_rest let given:str in
            k given.len if given else "[#S] #I:#W, current pane #P - (%H:%M %d-%b-%y)" end mux_format_for let t:str in
                k 'p' mux_opt? k __someone 0 == or if k t mux_say
                else k __someone t k 'd' k __someone MuxOpt.display_time mux_c_number __number_opt mux_message end
                t str_free
            end
            given str_free
        end
    end
end

# ---------------------------------------------------------------------------
#  Questions, options, keys
# ---------------------------------------------------------------------------

#__do_command_prompt [* | k:MuxCall] -> [*]
word __do_command_prompt
    let k:MuxCall in
        k __someone let c_:MuxClient in
            c_ 0 == if k "needs a client" mux_fail ret end
            k k 'I' mux_opt mux_format_for k k 'p' mux_opt? if k 'p' mux_opt else ":" end mux_format_for let first:str question:str in
                c_ question first k mux_words if k 0 mux_word else "" end 0 mux_ask
                k '1' mux_opt? if MuxPrompt.one elif k 'i' mux_opt? if MuxPrompt.running else MuxPrompt.plain end c_.kind!
                first str_free question str_free
            end
        end
    end
end

#__do_confirm_before [* | k:MuxCall] -> [*]
word __do_confirm_before
    let k:MuxCall in
        k.c@ let c_:MuxClient in
            k mux_rest let command:str in
                c_ 0 == if k command mux_run_in
                else
                    k 'p' mux_opt? if k 'p' mux_opt str_copy else "confirm '" command str_cat 2dup "'? (y/n) " str_cat 2swap str_free end let t:str in
                        k t mux_format_for let question:str in c_ question "" command 1 mux_ask question str_free end
                        t str_free
                    end
                end
                command str_free
            end
        end
    end
end

#__do_display_menu [* | k:MuxCall] -> [*]
# NAME KEY COMMAND for each thing of it; a name that is "" is a line.
word __do_display_menu
    let k:MuxCall in
        k __someone let c_:MuxClient in
            c_ 0 == if k "needs a client" mux_fail ret end
            c_ __tree_clear
            0 let i in
                while i k mux_words < do
                    k i mux_word nip 0 == if
                        "" "" ""
                        i 1 + i!
                    else
                        i 3 + k mux_words > if c_ __tree_clear k "each thing of a menu has a name, a key and a command" mux_fail ret end
                        k i 1 + mux_word let key:str in
                            key.len key mux_key_parse 0 == and if c_ __tree_clear "there is no key " key str_cat let t:str in k t mux_fail t str_free end ret end
                        end
                        k i mux_word k i 1 + mux_word k i 2 + mux_word
                        i 3 + i!
                    end let name:str key:str command:str in
                        k name mux_format_for k command mux_format_for let shown:str text:str in
                            c_.list@ shown strlist_push key str_copy strlist_push text strlist_push c_.list!
                        end
                    end
                end
            end
            k k 'T' mux_opt mux_format_for let title:str in c_.text.addr title mux_reset_str title str_free end
            MuxOver.menu c_.over! -1 c_.at!
            c_ 1 __menu_step
        end
    end
end

#__do_choose_tree [* | k:MuxCall] -> [*]
word __do_choose_tree
    let k:MuxCall in
        k __someone let c_:MuxClient in
            c_ 0 == if k "needs a client" mux_fail ret end
            0 c_.at! 0 c_.scroll!
            c_ k 's' mux_opt? not __tree_fill
            # on what is shown now
            c_.s@ k 's' mux_opt? if 0 as MuxWindow else c_ mux_window_of end __target let now:str in
                c_.list@ strlist_len for i in c_.list@ i strlist_get now streq if i c_.at! end end
                now str_free
            end
            MuxOver.tree c_.over!
            k.m@ mux_changed
        end
    end
end

#__option_owner [*, k:MuxCall | o:MuxOpt] -> [*, own:int | option:MuxOption]
# Whose value is meant: the address of the session's or the window's field
# `own`, 0 for that of all (-g, a line of a file without -t, or no session yet), -1: -t names none.  And
# the option as it is there.
word __option_owner
    let k:MuxCall o in
        k.m@ o mux_option let all:MuxOption in
            o mux_opt_scope let scope in
                k 'g' mux_opt? scope MuxScope.all == or k.file@ k 't' mux_opt? not and or if 0 all ret end
                k 't' mux_opt? if k scope MuxScope.window == if MuxWhat.window else MuxWhat.session end mux_aimed not if -1 all ret end end
                k.s@ 0 == k.w@ 0 == or if 0 all ret end
                scope MuxScope.window == if k.w@ MuxWindow.own.addr as int k.w@ o mux_w_option
                else k.s@ MuxSession.own.addr as int k.s@ o mux_s_option end
            end
        end
    end
end

#__do_set_option [* | k:MuxCall] -> [*]
word __do_set_option
    let k:MuxCall in
        k.m@ k 0 mux_word let m:Mux name:str in
            # (tmux keeps this one for each window; so it is here)
            name "synchronize-panes" streq if
                k MuxWhat.window mux_aimed not if ret end
                k.w@ let w:MuxWindow in
                    k mux_words 1 > if k 1 mux_word match ["on" | "1" | "yes"] => 1 [_] => 0 end else w.together@ not end w.together!
                    m mux_changed
                end
                ret
            end
            name mux_opt_named let o in
                o as int 0 < if
                    k 'q' mux_opt? not if "there is no option " name str_cat let t:str in k t mux_fail t str_free end end ret
                end
                k o __option_owner let own option:MuxOption in
                    own 0 < if ret end
                    k 'u' mux_opt? if own if own as ptr o mux_own_drop else m o mux_option_default end
                    else
                        k mux_words 1 > if k 1 mux_word str_copy else "" str_copy end let value:str in
                            k 'a' mux_opt? if option mux_option_said let old:str in old value str_cat value str_free value! old str_free end end
                            k 'o' mux_opt? if value str_free ret end
                            own if own as ptr option o value mux_own_set else m o value mux_option_set end not if
                                64 strbuf_new "option " strbuf_append name strbuf_append " cannot be " strbuf_append value strbuf_append strbuf_detach let t:str in k t mux_fail t str_free end
                            end
                            value str_free
                        end
                    end
                end
                m mux_changed
                o MuxOpt.history_limit == if
                    m.panes@ da_len for i in m.panes@ i da_get as MuxPane let p:MuxPane in p.vt@ p.w@ MuxWindow.s@ o mux_s_number vt_history_limit end end
                end
                # (the status line may have come or gone)
                k __all_fit
            end
        end
    end
end

#__all_fit [* | k:MuxCall] -> [*]
word __all_fit
    let k:MuxCall in
        k.m@ Mux.clients@ let l in l da_len for i in l i da_get as MuxClient let c_:MuxClient in c_.s@ if c_ mux_fit end end end end
    end
end

#mux_quoted [* | s:str] -> [* | s:str]
# As a word of a command (a new string).
word mux_quoted
    let s:str in
        0 let odd in
            s.len 0 == if 1 odd! end
            s.len for i in s.ptr i + c@ let ch in ch 33 < ch '#' == or ch ';' == or ch '\'' == or ch '"' == or ch '\\' == or if 1 odd! end end end
            odd not if s str_copy ret end
        end
        s "\\" "\\\\" replace let a:str in
            a "\"" "\\\"" replace let b:str in
                a str_free "\"" b str_cat let q:str in b str_free q "\"" str_cat q str_free end
            end
        end
    end
end

#__do_show_options [* | k:MuxCall] -> [*]
word __do_show_options
    let k:MuxCall in
        k.m@ let m:Mux in
            k mux_words if
                k 0 mux_word mux_opt_named let o in
                    o as int 0 < if "there is no option " k 0 mux_word str_cat let t:str in k t mux_fail t str_free end
                    else k o k 'v' mux_opt? not __say_option end
                end
            else MuxOpt.count for i in k i as MuxOpt k 'v' mux_opt? not __say_option end end
        end
    end
end

#__say_option [*, k:MuxCall, o:MuxOpt | named:flag] -> [*]
word __say_option
    let k:MuxCall o named in
        k o __option_owner nip mux_option_said let value:str in
            named if
                o mux_opt_name value mux_quoted let name:str q:str in
                    name " " str_cat let a:str in a q str_cat let line:str in k line mux_say line str_free end a str_free end
                    name str_free q str_free
                end
            else k value mux_say end
            value str_free
        end
    end
end

#__table_opt [* | k:MuxCall] -> [* | table:str]
word __table_opt let k:MuxCall in k 'n' mux_opt? if "root" elif k 'T' mux_opt? if k 'T' mux_opt else "prefix" end end end

#__do_bind_key [* | k:MuxCall] -> [*]
word __do_bind_key
    let k:MuxCall in
        k 0 mux_word mux_key_parse let key in
            key 0 == if "there is no key " k 0 mux_word str_cat let t:str in k t mux_fail t str_free end ret end
            # one word is a line of commands, several are the words of one
            k mux_words 2 == if k 1 mux_word str_copy
            else
                64 strbuf_new let sb in
                    k mux_words 1 - for i in
                        i if sb ' ' strbuf_append_char sb! end
                        k i 1 + mux_word let one:str in
                            one ";" streq if sb ";" strbuf_append sb! else one mux_quoted let q:str in sb q strbuf_append sb! q str_free end end
                        end
                    end
                    sb strbuf_detach
                end
            end let command:str in
                k.m@ k __table_opt key command k 'r' mux_opt? mux_bind
                command str_free
            end
        end
    end
end

#__do_unbind_key [* | k:MuxCall] -> [*]
word __do_unbind_key
    let k:MuxCall in
        k.m@ let m:Mux in
            k 'a' mux_opt? if
                0 let i in
                    while i m.tables@ da_len < do
                        m.tables@ i da_get as MuxBinding let b:MuxBinding in
                            b.table@ k __table_opt streq if m b.table@ b.key@ mux_unbind else i 1 + i! end
                        end
                    end
                end
                ret
            end
            k mux_words 0 == if k "which key?" mux_fail ret end
            k 0 mux_word mux_key_parse let key in
                key 0 == if "there is no key " k 0 mux_word str_cat let t:str in k t mux_fail t str_free end
                else m k __table_opt key mux_unbind end
            end
        end
    end
end

#__do_list_keys [* | k:MuxCall] -> [*]
word __do_list_keys
    let k:MuxCall in
        k.m@ let m:Mux in
            m.tables@ da_len for i in
                m.tables@ i da_get as MuxBinding let b:MuxBinding in
                    k 'T' mux_opt? k 'n' mux_opt? or k 'N' mux_opt? or if b.table@ k __table_opt streq else 1 end if
                        128 strbuf_new b.key@ mux_key_name let sb name:str in
                            k 'N' mux_opt? if
                                sb m MuxOpt.prefix mux_number mux_key_name let p:str in p strbuf_append p str_free end ' ' strbuf_append_char name strbuf_append 16 ' ' strbuf_pad_to
                            else
                                sb "bind-key " strbuf_append b.repeat@ if "-r " else "   " end strbuf_append "-T " strbuf_append b.table@ strbuf_append 28 ' ' strbuf_pad_to ' ' strbuf_append_char
                                name mux_quoted let q:str in q strbuf_append q str_free end 40 ' ' strbuf_pad_to
                            end
                            ' ' strbuf_append_char b.doc@ nip if "# " strbuf_append b.doc@ else b.command@ end strbuf_append sb!
                            k sb strbuf_str mux_say
                            sb strbuf_free name str_free
                        end
                    end
                end
            end
        end
    end
end

#__do_list_commands [* | k:MuxCall] -> [*]
word __do_list_commands
    let k:MuxCall in
        _mux_commands @ da_len for i in
            _mux_commands @ i da_get as MuxCommand let q:MuxCommand in
                64 strbuf_new q.name@ strbuf_append
                q.short@ let s:str in s.len if " (" strbuf_append s strbuf_append ')' strbuf_append_char end end
                26 ' ' strbuf_pad_to ' ' strbuf_append_char q.script@ if "# " strbuf_append end q.usage@ strbuf_append let sb in k sb strbuf_str mux_say sb strbuf_free end
            end
        end
    end
end

#__append_short [*, sb:ptr | path:str] -> [* | sb:ptr]
# A path with ~ for the user's directory.
word __append_short
    let sb path:str in
        "HOME" getenv let home:str has in
            has home.len 1 > and if path home starts_with? path.len home.len > and else 0 end if path.ptr home.len + c@ '/' == else 0 end if
                sb '~' strbuf_append_char path.ptr home.len + path.len home.len - strbuf_append
            else sb path strbuf_append end
        end
    end
end

#mux_read [*, k:MuxCall | path:str] -> [* | ok:flag]
# Reads a file of settings: one in L2 (X.sl) is a script, else it has commands.
word mux_read
    let k:MuxCall path:str in
        path ".sl" ends_with? not if k path mux_source ret end
        k.m@ Mux.on_script@ 0 == if k "a script needs a server" mux_fail 1 ret end
        path is_file? not if 0 ret end
        k path k.m@ Mux.on_script@ call 1
    end
end

#mux_source [*, k:MuxCall | path:str] -> [* | ok:flag]
# Runs a file's commands: all of them, those that fail said with the line's
# number.  0: it cannot be read.
word mux_source
    let k:MuxCall path:str in
        path file_read let text:str ok in
            ok not if text str_free 0 ret end
            text k.file@ let rest:str outer in
                1 k.file!
                1 let line in
                    begin
                        rest.len 0 == if break end
                        rest mux_split_words let l more:str closed in
                            closed if
                                # (run as a text, so that it is the same as everywhere)
                                l strlist_len if k rest.ptr rest.len more.len - mux_run_in end
                            else k "a quote is not closed" mux_fail end
                            l strs_free
                            k.failed@ if
                                0 k.failed!
                                64 strbuf_new path __append_short ':' strbuf_append_char line strbuf_append_int ": " strbuf_append k.out@ strbuf_str strbuf_append let sb in
                                    k.errors@ sb strbuf_str strbuf_append k.errors! sb strbuf_free
                                end
                            end
                            k.out@ strbuf_reset drop
                            line rest.ptr rest.len more.len - '\n' count_byte + line!
                            more rest!
                        end
                    again
                end
                outer k.file!
            end
            text str_free
        end
        k.errors@ strbuf_len if 1 k.failed! k.out@ k.errors@ strbuf_str strbuf_append k.out! k.errors@ strbuf_reset drop end
        1
    end
end

#__do_source_file [* | k:MuxCall] -> [*]
word __do_source_file
    let k:MuxCall in
        k mux_words 0 == if
            k.m@ Mux.config@ let path:str in
                path.len 0 == if k "which file?" mux_fail ret end
                k path mux_read not if "cannot read " path str_cat let t:str in k t mux_fail t str_free end end
            end
            ret
        end
        k mux_words for i in
            k i mux_word let given:str in
                k given __file_named let path:str in
                    k path mux_read not k 'q' mux_opt? not and if "cannot read " path str_cat let t:str in k t mux_fail t str_free end end
                    path str_free
                end
            end
        end
    end
end

#__do_show_messages [* | k:MuxCall] -> [*]
word __do_show_messages let k:MuxCall in k.m@ Mux.told@ let sb in sb strbuf_len if k sb strbuf_str rtrim mux_say end end end end

#__do_run_shell [* | k:MuxCall] -> [*]
# A command of the shell, not waited for; what it writes is lost.
word __do_run_shell
    let k:MuxCall in
        k mux_rest let t:str in
            k t mux_format_for let line:str in
                k.m@ line k.cwd@ "" mux_shell not if k "cannot start it" mux_fail end
                line str_free
            end
            t str_free
        end
    end
end

#mux_commands [* | m:Mux] -> [*]
# The commands there are, and the keys as they are at first.
word mux_commands
    let m:Mux in
        _mux_commands @ 0 == if
            "new-session" "new" "AdPc:F:n:s:x:y:" "[-AdP] [-c dir] [-n window] [-s name] [-x cols] [-y rows] [command]" 0 -1 &__do_new_session mux_command
            "attach-session" "attach" "dt:" "[-d] [-t session]" 0 0 &__do_attach mux_command
            "detach-client" "detach" "as:" "[-a] [-s session]" 0 0 &__do_detach mux_command
            "switch-client" "switchc" "lnpt:" "[-lnp] [-t session]" 0 0 &__do_switch mux_command
            "suspend-client" "suspendc" "" "" 0 0 &__do_suspend mux_command
            "refresh-client" "refresh" "" "" 0 0 &__do_refresh mux_command
            "list-sessions" "ls" "F:" "[-F format]" 0 0 &__do_list_sessions mux_command
            "list-windows" "lsw" "aF:t:" "[-a] [-F format] [-t session]" 0 0 &__do_list_windows mux_command
            "list-panes" "lsp" "asF:t:" "[-as] [-F format] [-t window]" 0 0 &__do_list_panes mux_command
            "list-clients" "lsc" "F:" "[-F format]" 0 0 &__do_list_clients mux_command
            "has-session" "has" "t:" "[-t session]" 0 0 &__do_has_session mux_command
            "rename-session" "rename" "t:" "[-t session] name" 1 1 &__do_rename_session mux_command
            "kill-session" "" "at:" "[-a] [-t session]" 0 0 &__do_kill_session mux_command
            "kill-server" "" "" "" 0 0 &__do_kill_server mux_command
            "new-window" "neww" "adkPc:F:n:t:" "[-adkP] [-c dir] [-n name] [-t session:number] [command]" 0 -1 &__do_new_window mux_command
            "select-window" "selectw" "lnpt:" "[-lnp] [-t window]" 0 0 &__do_select_window mux_command
            "next-window" "next" "at:" "[-a]" 0 0 &__do_next_window mux_command
            "previous-window" "prev" "at:" "[-a]" 0 0 &__do_previous_window mux_command
            "last-window" "last" "t:" "" 0 0 &__do_last_window mux_command
            "rename-window" "renamew" "t:" "[-t window] name" 1 1 &__do_rename_window mux_command
            "move-window" "movew" "drs:t:" "[-dr] [-s window] [-t session:number]" 0 0 &__do_move_window mux_command
            "swap-window" "swapw" "ds:t:" "[-d] [-s window] [-t window]" 0 0 &__do_swap_window mux_command
            "find-window" "findw" "" "text" 1 -1 &__do_find_window mux_command
            "kill-window" "killw" "at:" "[-a] [-t window]" 0 0 &__do_kill_window mux_command
            "split-window" "split" "bdfhvPZc:F:l:p:t:" "[-bdfhvPZ] [-c dir] [-l size] [-t pane] [command]" 0 -1 &__do_split_window mux_command
            "select-pane" "selectp" "DLRUZlt:T:" "[-DLRUZl] [-t pane] [-T title]" 0 0 &__do_select_pane mux_command
            "last-pane" "lastp" "t:" "" 0 0 &__do_last_pane mux_command
            "resize-pane" "resizep" "DLRUZt:x:y:" "[-DLRUZ] [-x cols] [-y rows] [-t pane] [lines]" 0 1 &__do_resize_pane mux_command
            "swap-pane" "swapp" "dDUs:t:" "[-dDU] [-s pane] [-t pane]" 0 0 &__do_swap_pane mux_command
            "rotate-window" "rotatew" "DUt:" "[-DU] [-t window]" 0 0 &__do_rotate_window mux_command
            "break-pane" "breakp" "dPF:n:s:" "[-dP] [-n name] [-s pane]" 0 0 &__do_break_pane mux_command
            "join-pane" "joinp" "bdhvl:p:s:t:" "[-bdhv] [-l size] [-s pane] [-t pane]" 0 0 &__do_join_pane mux_command
            "select-layout" "selectl" "Enpt:" "[-Enp] [-t window] [layout]" 0 1 &__do_select_layout mux_command
            "next-layout" "nextl" "t:" "[-t window]" 0 0 &__do_next_layout mux_command
            "respawn-pane" "respawnp" "kt:" "[-k] [-t pane] [command]" 0 -1 &__do_respawn_pane mux_command
            "kill-pane" "killp" "at:" "[-a] [-t pane]" 0 0 &__do_kill_pane mux_command
            "display-panes" "displayp" "" "" 0 0 &__do_display_panes mux_command
            "send-keys" "send" "lRXN:t:" "[-lRX] [-N count] [-t pane] key ..." 0 -1 &__do_send_keys mux_command
            "send-prefix" "" "t:" "[-t pane]" 0 0 &__do_send_prefix mux_command
            "capture-pane" "capturep" "eJpE:S:t:" "[-eJp] [-S from] [-E to] [-t pane]" 0 0 &__do_capture_pane mux_command
            "copy-mode" "" "equt:" "[-qu] [-t pane]" 0 0 &__do_copy_mode mux_command
            "paste-buffer" "pasteb" "dpb:t:" "[-d] [-b number] [-t pane]" 0 0 &__do_paste_buffer mux_command
            "list-buffers" "lsb" "" "" 0 0 &__do_list_buffers mux_command
            "set-buffer" "setb" "w" "[-w] text" 1 1 &__do_set_buffer mux_command
            "show-buffer" "showb" "b:" "[-b number]" 0 0 &__do_show_buffer mux_command
            "delete-buffer" "deleteb" "b:" "[-b number]" 0 0 &__do_delete_buffer mux_command
            "load-buffer" "loadb" "w" "[-w] file" 1 1 &__do_load_buffer mux_command
            "save-buffer" "saveb" "ab:" "[-a] [-b number] file" 1 1 &__do_save_buffer mux_command
            "clear-history" "clearhist" "t:" "[-t pane]" 0 0 &__do_clear_history mux_command
            "display-message" "display" "pd:t:" "[-p] [-d ms] [-t pane] [format]" 0 -1 &__do_display_message mux_command
            "command-prompt" "" "1iI:p:" "[-1i] [-I text] [-p question] [command with %%]" 0 1 &__do_command_prompt mux_command
            "confirm-before" "confirm" "p:" "[-p question] command" 1 -1 &__do_confirm_before mux_command
            "display-menu" "menu" "T:" "[-T title] name key command ..." 1 -1 &__do_display_menu mux_command
            "choose-tree" "" "sw" "[-sw]" 0 0 &__do_choose_tree mux_command
            "set-option" "set" "agopqsuwt:" "[-agou] [-t target] option [value]" 1 2 &__do_set_option mux_command
            "set-window-option" "setw" "agopqsuwt:" "[-agou] [-t window] option [value]" 1 2 &__do_set_option mux_command
            "show-options" "show" "gst:vw" "[-gv] [-t target] [option]" 0 1 &__do_show_options mux_command
            "bind-key" "bind" "nrT:N:" "[-nr] [-T table] key command" 2 -1 &__do_bind_key mux_command
            "unbind-key" "unbind" "anT:" "[-an] [-T table] key" 0 1 &__do_unbind_key mux_command
            "list-keys" "lsk" "nNT:" "[-nN] [-T table]" 0 0 &__do_list_keys mux_command
            "list-commands" "lscm" "" "" 0 0 &__do_list_commands mux_command
            "source-file" "source" "q" "[-q] [file ...]" 0 -1 &__do_source_file mux_command
            "show-messages" "showmsgs" "" "" 0 0 &__do_show_messages mux_command
            "run-shell" "run" "b" "[-b] command" 1 -1 &__do_run_shell mux_command
        end
        m "prefix" __PREFIX_KEYS "" __bind_lines
        10 for i in "select-window -t :" i int>str str_cat let t:str in m "prefix" '0' i + t 0 mux_bind t str_free end end
        m "copy-mode" __COPY_KEYS "send-keys -X " __bind_lines m "copy-mode" __COPY_KEYS_EMACS "send-keys -X " __bind_lines
        m "copy-mode-vi" __COPY_KEYS "send-keys -X " __bind_lines m "copy-mode-vi" __COPY_KEYS_VI "send-keys -X " __bind_lines
    end
end
