# Random keys, commands, mouse reports, sizes and output through the model of
# `l2 mux` (libs/mux_cmd.sl and what it is made of) without programs: what
# test_mux.sl runs under --check-memory=full.
#
#   mux_fuzz SEED RUNS
#
# Every client's bytes go to a terminal (libs/vt.sl), which must then show what
# the client's grid says, cell for cell, and the panes of each window must
# fill it.

import stdlib.sl
import gvars.sl
import rand.sl
import str.sl
import strbuf.sl
import process.sl
import ../../libs/mux_cmd.sl

global g_rng
global g_seed
global g_step
sized_global g_prefix 8    # C-b: a string cannot be written with it
global g_last           # what was done last (a strbuf)

#any [* | n:int] -> [* | i:int]
word any g_rng @ swap rng_below end

#wrong [* | what:str] -> [*]
word wrong
    ewrite_buf ": seed " ewrite_buf g_seed @ int>str ewrite_buf " step " ewrite_buf g_step @ int>str ewrite_buf " after " ewrite_buf
    g_last @ strbuf_str str_escape eputs 1 exit
end

#did [* | s:str] -> [* | s:str]
word did 2dup let s:str in g_last @ strbuf_reset s strbuf_append g_last! end end

const COMMANDS "display-menu a b 'new-window' '' long M-x 'split-window -h'|display-menu -T '#{window_name}' one '' ''|display-menu ''|bind -n MouseDown1Pane display-menu a a 'kill-pane' b b 'split-window'|bind -n MouseDown1Status select-pane -R|bind -n MouseUp1Pane split-window|bind -n WheelUpBorder rename-window w|unbind -n MouseDown1Pane|unbind -n MouseUp1Pane|select-layout '2x2{1x2,1x2[1x1,1x1]}'|select-layout '3x1{1x1,2x1}'|select-layout '1x1'|split-window|split-window -h|split-window -b|split-window -hf|split-window -l 3|split-window -h -l 30%|new-window|new-window -n x|new-window -a|kill-pane|kill-window|kill-pane -a|select-pane -U|select-pane -D|select-pane -L|select-pane -R|select-pane -t :.+|last-pane|resize-pane -Z|resize-pane -U 3|resize-pane -D 2|resize-pane -L 5|resize-pane -R 5|resize-pane -x 10|resize-pane -y 50%|swap-pane -U|swap-pane -D|rotate-window|rotate-window -D|break-pane|break-pane -d|join-pane -s :.0|join-pane -h -s :0|join-pane -s :1.0|select-layout tiled|select-layout main-vertical|select-layout even-horizontal|select-layout -E|next-layout|select-layout main-horizontal|next-window|previous-window|last-window|select-window -t :1|move-window -t :7|move-window -r|swap-window -t :0|rename-window 日本x|new-session -d|new-session|kill-session|switch-client -n|switch-client -l|kill-session -a|set status off|set status on|set status-position top|set status-position bottom|set base-index 1|set history-limit 50|set mouse off|set mouse on|set status-left '#[fg=red,bold]#S#[default] #{=5:pane_title}'|copy-mode|copy-mode|copy-mode -u|send-keys -X begin-selection|send-keys -X select-line|send-keys -X select-word|send-keys -X rectangle-toggle|send-keys -X other-end|send-keys -X next-word|send-keys -X next-word-end|send-keys -X previous-word|send-keys -X next-space-end|send-keys -X previous-space|send-keys -X next-paragraph|send-keys -X previous-paragraph|send-keys -X next-matching-bracket|send-keys -X start-of-line|send-keys -X end-of-line|send-keys -X back-to-indentation|send-keys -X cursor-right|send-keys -X cursor-left|send-keys -X cursor-down|send-keys -X top-line|send-keys -X bottom-line|send-keys -X scroll-middle|send-keys -X set-mark|send-keys -X jump-to-mark|send-keys -X search-again|send-keys -X search-reverse|send-keys -X search-word|send-keys -X history-bottom|send-keys -X copy-selection|send-keys -X copy-pipe-no-clear|send-keys -X copy-line|send-keys -X append-selection|send-keys -X copy-pipe-end-of-line-and-cancel|send-keys -X previous-prompt|send-keys -X halfpage-up|send-keys -X page-down|send-keys -X cancel|send-keys -X search-backward a|send-keys -X search-forward 日|send-keys -X search-forward-incremental x|send-keys -X jump-forward b|send-keys -X jump-to-backward ' '|send-keys -X goto-line 7|set mode-keys vi|set mode-keys emacs|set set-clipboard on|set set-clipboard off|send-keys -X page-up|send-keys -X cursor-up|send-keys -X history-top|send-keys a b Enter|capture-pane|capture-pane -S - -e|paste-buffer|delete-buffer|choose-tree|choose-tree -s|display-panes|display-message|list-keys|list-panes -a|show-options|command-prompt|command-prompt -I '#W' 'rename-window %%'|confirm-before kill-pane|find-window x|clear-history|set synchronize-panes|bind-key -r x split-window|unbind-key x|display-message -p '#{?window_zoomed_flag,z,n} ## %H'|nonsense|split-window ; split-window -h|select-pane -t %3|kill-pane -t @2|respawn-pane -k|detach-client|refresh-client|set pane-border-style fg=colour200,bg=#102030|set -u pane-border-style|set -g status off|set -g status on|set -u status|set -u status-left|set -u mode-keys|set -g mode-keys vi|setw -t :0 pane-base-index 3|set -a status-right x|show-options status-left|show-options -g mode-keys|'|;;"

const KEYS "<2>|a|b|\r|\e|q|y|n|1|\e[A|\e[B|\e[1;5C|\e[5~|\e[200~pasted\e[201~|\e[<0;5;5M|\e[<32;9;9M|\e[<0;9;9m|\e[<64;4;4M|\e[<65;4;4M|\e[<0;40;12M|\e[<32;30;6M|\e[<0;3;24M|\e[I|\e[O|日|\e[?1;2c|%|\"|c|w|s|z|x|o|:|,|["

const OUTPUT "hello|\r\n|\r\n|\n\n\n|\e[31mred\e[m|日本語|👨‍👩‍👧|\e[2J|\e[H|\e[?1049h|\e[?1049l|\e[?25l|\e[?25h|\e[4;5H|\e[7m x \e[m|\e[38;2;1;2;3mtrue|\e]2;title\e\\|\e]2;#[fg=red] 日\e\\|\e[?1000h|\e[?1003h|\e[?1006h|\e[?1000l|\e[3 q|\e[?2026h|\e[?2026l|\e[?2004h|\e[?5h|\e[?5l|\e[4:3mcurly|\e]8;;http://x\e\\link\e]8;;\e\\|0123456789012345678901234567890123456789012345678901234567890123456789|\e[K|\e[1;1H\e[L|é|\ec"

#one_of [* | all:str] -> [* | s:str]
word one_of
    '|' split_char let l in l l strlist_len any strlist_get l strlist_free end
end

#same_cell? [*, pool:VtPool, a:int | b:int] -> [* | flag:flag]
# The same character and looks, and a link to the same address.
word same_cell?
    let pool:VtPool a b in
        a b == if 1 ret end
        a b bxor 0xffffffff band if 0 ret end
        VtStyle.size halloc VtStyle.size halloc let sa:VtStyle sb:VtStyle in
            pool a 32 shr sa vt_attr_style pool b 32 shr sb vt_attr_style
            pool sa.link@ vt_link pool sb.link@ vt_link streq
            0 sa.link! 0 sb.link!
            sa VtStyle.size sb VtStyle.size streq and
            sa hfree sb hfree
        end
    end
end

#check [*, c:MuxClient | term:VT] -> [*]
# The terminal shows what the grid has.
word check
    let c_:MuxClient t:VT in
        c_ mux_draw
        t c_.out@ strbuf_str vt_feed c_.out@ strbuf_reset drop
        t vt_take_reply str_free
        c_.rows@ for r in
            c_.cols@ for k in
                c_.back@ r c_.cols@ * k + cells + @
                t r vt_row_cells k cells + @ let want got in
                    c_.m@ Mux.pool@ want got same_cell? not if
                        64 strbuf_new "row " strbuf_append r strbuf_append_int " col " strbuf_append k strbuf_append_int " is " strbuf_append got strbuf_append_hex " not " strbuf_append want strbuf_append_hex strbuf_detach wrong
                    end
                end
            end
        end
        c_ mux_window_of let w:MuxWindow in
            w if
                w.active@ if else "a window without an active pane" wrong end
                w.panes@ w.active@ da_find 0 < if "the active pane is not in the window" wrong end
                w.root@ 8 da_new mux_leaves let l in l da_len w.panes@ da_len != if "the tree and the panes differ" wrong end l da_free end
                w.panes@ da_len for i in w i mux_pane_at let p:MuxPane in p.w@ w != if "a pane of another window" wrong end end end
            end
        end
    end
end

#fuzz_run [*] -> [*]
word fuzz_run
    0 mux_new let m:Mux in
        m mux_commands
        # one pool for all: the cells can be compared
        16777216 let colors in
            m 24 80 colors "one" mux_client_new m 10 37 colors "two" mux_client_new 24 80 m.pool@ vt_new_in 10 37 m.pool@ vt_new_in let a:MuxClient b:MuxClient ta:VT tb:VT in
                a mux_client_start b mux_client_start
                120 for step in
                    step g_step!
                    m.now@ 100 any 1000000 * + m.now!
                    m.sessions@ da_len 0 == if m 0 as MuxClient "new-session -d" mux_run end
                    a.s@ 0 == if a m 0 mux_session_at mux_show end
                    b.s@ 0 == if b m m.sessions@ da_len 1 - mux_session_at mux_show end
                    3 any if a else b end let c_:MuxClient in
                        10 any let kind in
                            kind 5 < if m c_ COMMANDS one_of did mux_run
                            elif kind 7 < if c_ KEYS one_of 2dup "<2>" streq if 2drop g_prefix 1 end did mux_input
                            elif kind 8 < if c_ 1 30 any + 1 90 any + mux_client_resize c_ mux_fit c_ a == if ta else tb end c_.rows@ c_.cols@ vt_resize "a size" did 2drop
                            else
                                m.panes@ da_len if
                                    m.panes@ m.panes@ da_len any da_get as MuxPane let p:MuxPane in
                                        1 6 any + for p.vt@ OUTPUT one_of did vt_feed end
                                        p mux_pane_fed
                                    end
                                end
                            end
                        end
                    end
                    m mux_tick drop a mux_client_tick drop b mux_client_tick drop
                    a ta check b tb check
                end
                ta vt_free tb vt_free a mux_client_free b mux_client_free
            end
        end
        m mux_free_commands m mux_free
    end
end

word main
    1 argv@ dup strlen parse_int drop 2 argv@ dup strlen parse_int drop let seed runs in
        64 strbuf_new g_last! g_prefix 2 u8!
        runs for i in
            seed i + g_seed! RNG_SIZE alloc g_seed @ xs64_init g_rng!
            fuzz_run
            g_rng @ RNG_SIZE free
        end
        g_last @ strbuf_free
        "ok" puts
    end
    0
end
