# mux_format - what the status line, the borders and list-... -F write: a
# text with places for names (`l2 mux`, libs/mux.sl)
#
#   who "#S:#I #{?window_zoomed_flag,zoomed,} %H:%M" 0 mux_format    # a new string
#
# #S #I #W #F #P #D #T #H #h, or by name #{session_name}; #{=20:pane_title}
# cuts it to 20 columns (=-20: its end), #{?name,yes,no} is the one or the
# other, ## a `#`.  %H and its kind are the time (time.sl's
# strbuf_append_time).  #(command) is the last line of what a command of the
# shell writes, only in a text that is drawn: it runs now and then (mux_job).
# #[fg=red,bold] is left as it is: the word that draws
# the text reads it (mux_draw.sl), and with the flag a `#` in a value is
# doubled, so that a program's title cannot be one.

import stdlib.sl
import str.sl
import strbuf.sl
import time.sl
import tz.sl
import unicode.sl
import ./vt.sl
import ./mux.sl

# Whom a text is about; what is 0 has no names.
struct MuxWho
    field m Mux*
    field c MuxClient*
    field s MuxSession*
    field w MuxWindow*
    field p MuxPane*
end

#mux_flags [* | w:MuxWindow] -> [* | s:str]
# `*` the window shown, `-` the last one, Z zoomed, # activity, ! a bell (a new
# string).
word mux_flags
    let w:MuxWindow in
        8 strbuf_new w.s@ let sb s:MuxSession in
            w.activity@ if sb '#' strbuf_append_char sb! end
            w.bell@ if sb '!' strbuf_append_char sb! end
            s.cur@ w == if sb '*' strbuf_append_char sb! elif s.last@ w == if sb '-' strbuf_append_char sb! end
            w.zoom@ if sb 'Z' strbuf_append_char sb! end
            sb strbuf_detach
        end
    end
end

#mux_attached [* | s:MuxSession] -> [* | n:int]
# How many clients show the session.
word mux_attached
    let s:MuxSession in
        0 let n in
            s.m@ Mux.clients@ let l in l da_len for i in l i da_get MuxClient.s@ s == if n 1 + n! end end end
            n
        end
    end
end

#__letter_name [* | letter:int] -> [* | name:str]
word __letter_name
    match
        ['S'] => "session_name"
        ['I'] => "window_index"
        ['W'] => "window_name"
        ['F'] => "window_flags"
        ['P'] => "pane_index"
        ['D'] => "pane_id"
        ['T'] => "pane_title"
        ['H'] => "host"
        ['h'] => "host_short"
        [_] => ""
    end
end

#mux_value [*, who:MuxWho | name:str] -> [* | s:str]
# The value of a name, "" for one that is not known (a new string).
word mux_value
    let who:MuxWho name:str in
        who.m@ who.c@ who.s@ who.w@ who.p@ let m:Mux c_:MuxClient s:MuxSession w:MuxWindow p:MuxPane in
            name match
                ["host"] => m.host@ str_copy ret
                ["host_short"] => m.host@ '.' str_cut drop 2drop str_copy ret
                ["version"] => "l2 mux 1" str_copy ret
                ["socket_path"] => m.socket@ ',' str_cut drop 2drop str_copy ret
                ["pid"] => getpid as int int>str str_copy ret
            end
            name "client_" starts_with? if
                c_ 0 == if "" str_copy ret end
                name match
                    ["client_name" | "client_tty"] => c_.name@ str_copy ret
                    ["client_width"] => c_.cols@ int>str str_copy ret
                    ["client_height"] => c_.rows@ int>str str_copy ret
                    ["client_session"] => c_.s@ if c_.s@ MuxSession.name@ else "" end str_copy ret
                    ["client_prefix"] => c_.table@ 0 > int>str str_copy ret
                end
            end
            s if
                name match
                    ["session_name"] => s.name@ str_copy ret
                    ["session_id"] => "$" s.id@ int>str str_cat ret
                    ["session_windows"] => s.windows@ da_len int>str str_copy ret
                    ["session_attached"] => s mux_attached int>str str_copy ret
                    ["session_created"] => s.created@ int>str str_copy ret
                    ["session_path"] => s.cwd@ str_copy ret
                end
            end
            w if
                name match
                    ["window_name"] => w.name@ str_copy ret
                    ["window_index"] => w.index@ int>str str_copy ret
                    ["window_id"] => "@" w.id@ int>str str_cat ret
                    ["window_flags" | "window_raw_flags"] => w mux_flags ret
                    ["window_panes"] => w.panes@ da_len int>str str_copy ret
                    ["window_width"] => w.cols@ int>str str_copy ret
                    ["window_height"] => w.rows@ int>str str_copy ret
                    ["window_layout"] => w.root@ q( as MuxPane MuxPane.id@ ) mux_layout_text ret
                    ["window_active"] => w.s@ MuxSession.cur@ w == int>str str_copy ret
                    ["window_zoomed_flag"] => w.zoom@ int>str str_copy ret
                    ["window_bell_flag"] => w.bell@ int>str str_copy ret
                    ["window_activity_flag"] => w.activity@ int>str str_copy ret
                    ["pane_synchronized"] => w.together@ int>str str_copy ret
                end
            end
            p if
                name match
                    ["pane_id"] => "%" p.id@ int>str str_cat ret
                    ["pane_index"] => p mux_pane_number int>str str_copy ret
                    ["pane_title"] => p.title@ str_copy ret
                    ["pane_pid"] => p.pid@ as int int>str str_copy ret
                    ["pane_width"] => p.cols@ int>str str_copy ret
                    ["pane_height"] => p.rows@ int>str str_copy ret
                    ["pane_top"] => p.row@ int>str str_copy ret
                    ["pane_left"] => p.col@ int>str str_copy ret
                    ["pane_active"] => p.w@ MuxWindow.active@ p == int>str str_copy ret
                    ["pane_dead"] => p.over@ int>str str_copy ret
                    ["pane_dead_status"] => p.code@ int>str str_copy ret
                    ["pane_in_mode"] => p.copy@ 0 != int>str str_copy ret
                    ["pane_current_command"] => p mux_program ret
                    ["pane_current_path"] => p mux_pane_dir ret
                    ["pane_start_command"] => p.command@ str_copy ret
                    ["history_size"] => p.vt@ vt_history int>str str_copy ret
                    ["history_limit"] => p.w@ MuxWindow.s@ MuxOpt.history_limit mux_s_number int>str str_copy ret
                    ["history_bytes"] => p.vt@ vt_history_bytes int>str str_copy ret
                    ["cursor_x"] => p.vt@ vt_cursor nip int>str str_copy ret
                    ["cursor_y"] => p.vt@ vt_cursor drop int>str str_copy ret
                    ["alternate_on"] => p.vt@ vt_alt? int>str str_copy ret
                end
            end
            # an option's
            name mux_opt_named let o in
                o as int 0 >= if m o mux_option_text ret end
            end
            "" str_copy
        end
    end
end

#mux_cut_width [*, s:str | cols:int] -> [* | s:str]
# As much of the text as fits in the columns; of its end when negative.
word mux_cut_width
    let s:str cols in
        cols 0 >= if
            0 0 let i width in
                while i s.len < do
                    s.ptr i + s.len i - utf8_decode let cp used in
                        width cp uc_width + width!
                        width cols > if break end
                        i used + i!
                    end
                end
                s.ptr i
            end
        else
            s str_width cols + 0 max let skip in
                0 let i in
                    while skip 0 > i s.len < and do
                        s.ptr i + s.len i - utf8_decode let cp used in skip cp uc_width - skip! i used + i! end
                    end
                    s.ptr i + s.len i -
                end
            end
        end
    end
end

#__brace_end [* | s:str] -> [* | n:int]
# Where the `}` is that ends the text, over those inside it; -1 without one.
word __brace_end
    let s:str in
        0 0 let depth i in
            while i s.len < do
                s.ptr i + u8@ let ch in
                    ch '{' == if depth 1 + depth!
                    elif ch '}' == if depth 0 == if i ret end depth 1 - depth! end
                end
                i 1 + i!
            end
        end
        -1
    end
end

#__comma [* | s:str] -> [*, head:str | tail:str]
# The text before its first `,` that is in no braces, and what is after it.
word __comma
    let s:str in
        0 0 let depth i in
            while i s.len < do
                s.ptr i + u8@ let ch in
                    ch '{' == if depth 1 + depth! elif ch '}' == if depth 1 - depth!
                    elif ch ',' == depth 0 == and if s.ptr i s.ptr i + 1 + s.len i - 1 - ret end
                end
                i 1 + i!
            end
        end
        s ""
    end
end

#__in_braces [*, sb:ptr, who:MuxWho, s:str | double:flag] -> [* | sb:ptr]
# What is written for #{...}.
word __in_braces
    let sb who:MuxWho s:str double in
        s.len if s.ptr u8@ '?' == else 0 end if
            s.ptr 1 + s.len 1 - __comma let cond:str rest:str in
                rest __comma let yes:str no:str in
                    # (the condition is a name, or a text of its own)
                    cond "#{" contains? if who cond 0 __expand else who cond mux_value end let v:str in
                        v.len 0 > v "0" streq not and v str_free let true_ in
                            sb who true_ if yes else no end double __expand let t:str in t strbuf_append t str_free end
                        end
                    end
                end
            end
            ret
        end
        1000000 let most in
            s.len if s.ptr u8@ '=' == else 0 end if
                s.ptr 1 + s.len 1 - ':' str_cut drop let n:str rest:str in
                    n parse_int if most! else drop end rest s!
                end
            end
            # (what a script gives has its styles)
            who.m@ s mux_part let q:MuxPart in q if sb q.text@ strbuf_append ret end end
            who s mux_value let v:str in
                v most mux_cut_width let t:str in
                    double if t "#" "##" replace let u:str in sb u strbuf_append u str_free end
                    else sb t strbuf_append end
                end
                v str_free
            end
        end
    end
end

#__paren_end [* | s:str] -> [* | at:int]
# Where the `)` is that ends a #(, -1 for none.
word __paren_end
    let s:str in
        1 let deep in
            s.len for i in
                s.ptr i + u8@ let ch in ch '(' == if deep 1 + deep! elif ch ')' == if deep 1 - deep! deep 0 == if i ret end end end
            end
        end
        -1
    end
end

#__expand [*, who:MuxWho, s:str | double:flag] -> [* | s:str]
word __expand
    let who:MuxWho s:str double in
        s.len 32 + strbuf_new 0 let sb i in
            while i s.len < do
                s.ptr i + u8@ '#' == i 1 + s.len < and if
                    s.ptr i + 1 + u8@ let k in
                        k '{' == if
                            s.ptr i + 2 + s.len i - 2 - let rest:str in
                                rest __brace_end let n in
                                    n 0 < if s.len i! else
                                        sb who rest.ptr n double __in_braces sb!
                                        i n + 3 + i!
                                    end
                                end
                            end
                        elif k '#' == if
                            sb double if "##" else "#" end strbuf_append sb! i 2 + i!
                        elif k '(' == double and if
                            s.ptr i + 2 + s.len i - 2 - let rest:str in
                                rest __paren_end let n in
                                    n 0 < if s.len i! else
                                        sb who.m@ rest.ptr n mux_job strbuf_append sb!
                                        i n + 3 + i!
                                    end
                                end
                            end
                        elif k '[' == if
                            sb "#[" strbuf_append sb! i 2 + i!
                        else
                            k __letter_name let name:str in
                                name.len if sb who name double __in_braces else sb '#' strbuf_append_char k strbuf_append_char end sb!
                            end
                            i 2 + i!
                        end
                    end
                else
                    sb s.ptr i + u8@ strbuf_append_char sb! i 1 + i!
                end
            end
            sb strbuf_detach
        end
    end
end

#mux_format [*, who:MuxWho, text:str | double:flag] -> [* | s:str]
# The text with what it names (a new string); double: for a text that is
# drawn with its #[styles].
word mux_format
    let who:MuxWho text:str double in
        text '%' index_of_byte 0 < if who text double __expand ret end
        realtime drop let now in
            text.len 32 + strbuf_new text now now local_offset strbuf_append_time let sb in
                who sb strbuf_str double __expand sb strbuf_free
            end
        end
    end
end
