# Sessions that are there again after the machine was started anew: their
# names, their windows with their names and layouts, and the directory of each
# pane.  What ran in them is not started again.
#
# They are written down every 10 seconds, and made again when the server starts.
# `l2 mux forget` begins with nothing the next time.

import libs/mux_api.sl

global saved                    # what the file has: a str
global saved_len

#home [* | rest:str] -> [* | path:str]
word home let rest:str in "HOME" getenv drop rest path_join end end

#file [*] -> [* | path:str]
word file ".local/state/l2/mux-sessions" home end

#put [*, sb:ptr | text:str] -> [* | sb:ptr]
# A new text (freed), without what the file's lines are divided by.
word put
    let sb text:str in
        text.len for i in text.ptr i + u8@ let c_ in c_ 32 >= if sb c_ strbuf_append_char sb! end end end
        text str_free sb
    end
end

#state [*] -> [* | text:str]
# All sessions: a line for each session, window and pane, its parts divided by
# tabs.
word state
    1024 strbuf_new sessions let sb all in
        all da_len for i in
            all i da_get as Session let s in
                sb "session\t" strbuf_append s "#S" session-format put
                "\t" strbuf_append s "#{session_path}" session-format put "\n" strbuf_append sb!
                s windows let ws in
                    ws da_len for j in
                        ws j da_get as Window let w in
                            sb "window\t" strbuf_append w "#W" window-format put
                            "\t" strbuf_append w "#{window_layout}" window-format put "\n" strbuf_append sb!
                            w panes let ps in
                                ps da_len for k in
                                    sb "pane\t" strbuf_append ps k da_get as Pane "#{pane_current_path}" pane-format put "\n" strbuf_append sb!
                                end
                                ps da_free
                            end
                        end
                    end
                    ws da_free
                end
            end
        end
        all da_free
        sb strbuf_detach
    end
end

#save [*] -> [*]
word save
    state let now:str in
        now.len 0 == now saved @ saved_len @ streq or if now str_free ret end
        saved @ if saved @ saved_len @ str_free end
        now saved_len! saved!
        file path_dir mkdir_p ignore
        file now file_write_atomic 0 != if "the sessions cannot be saved" error end
    end
end

#mux-freed [* | command:str] -> [*]
# A command of the multiplexer; its text is freed.
word mux-freed let command:str in command mux command str_free end end

#made [*, w:Window | layout:str] -> [*]
# A window that has its panes gets its layout.
word made
    let w layout:str in
        w 0 >= if w layout "select-layout -t @%d '%s'" sprintf mux-freed end
    end
end

#without [*, first:Window | s:Session] -> [*]
# The window that a session has from the start goes: there are others.
word without
    let first s in
        first 0 >= if first "kill-window -t @%d" sprintf mux-freed s as int "move-window -r -t $%d:" sprintf mux-freed end
    end
end

#restore [* | text:str] -> [*]
word restore
    lines let all in
        defer all strlist_free end
        -1 as Session -1 as Window -1 as Window "" "" let s first w name:str layout:str in
            all strlist_len for i in
                all i strlist_get '\t' split_char let part in
                    part 0 strlist_get match
                        ["session"] =>
                            w layout made
                            first s without
                            part 1 strlist_get part 2 strlist_get new-session s!
                            s windows let ws in ws 0 da_get as Window first! ws da_free end -1 as Window w!
                        ["window"] =>
                            w layout made
                            part 1 strlist_get name! part 2 strlist_get layout! -1 as Window w!
                        ["pane"] =>
                            part 1 strlist_get mux-quoted let dir:str in
                                w 0 < if
                                    name mux-quoted let named:str in
                                        named dir "-n %s -c %s" sprintf let how:str in s how "" new-window w! how str_free end
                                        named str_free
                                    end
                                else
                                    # (from the last one on, so that there is room)
                                    dir "-d -c %s" sprintf w panes let how:str ps in
                                        ps ps da_len 1 - da_get as Pane how "" new-pane drop
                                        how str_free ps da_free
                                    end
                                    w "select-layout -t @%d tiled" sprintf mux-freed
                                end
                                dir str_free
                            end
                        [_] =>
                    end
                    part strlist_free
                end
            end
            w layout made
            first s without
        end
    end
end

file file_read let text:str ok in
    # (only for a server that has just started, not when this file is read again)
    ok sessions da_len 0 == and if try text restore catch err_msg error end end
end

10000 q( save ) every

"forget" q( file unlink ignore "the sessions are not kept" message ) command
"forget" "what was kept of the sessions is deleted" command-doc
