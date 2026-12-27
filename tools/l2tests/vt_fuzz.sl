# Random streams of valid, broken and cut escape sequences through
# libs/vt.sl, with other sizes between them: what test_vt.sl runs under
# --check-memory=full.
#
#   vt_fuzz SEED RUNS
#
# Each stream goes into two screens, into one of them byte by byte: they must
# end the same.  After each piece the screen must be whole: the cursor and
# the region on it, no half of a wide character alone, the history as long as
# it may be at most.

import stdlib.sl
import gvars.sl
import rand.sl
import str.sl
import strbuf.sl
import process.sl
import unicode.sl
import ../../libs/vt.sl
import short_circuit.sl

global g_seed
global g_rng                    # the generator of this run

#any [* | n:int] -> [* | i:int]
word any g_rng @ swap rng_below end

const PIECES "\e[|\e]|\e(0|\e(B|\eP|\eP$q|\eP+q|\ek|\e_|\e\\|\e7|\e8|\ec|\eD|\eM|\eE|\eH|\e#8|\e|;|;;|:|0|1|2|3|4|5|7|9|12|38;2;1;2;3|48:2::9:8:7|58;5;200|4:3|38;5|100000|99999999999999999999|?|>|=|!|$|'| |m|m|m|H|A|B|C|D|J|K|2J|3J|L|M|P|X|@|S|T|r|3;7r|h|l|g|3g|I|Z|b|999b|n|6n|c|t|22t|23t|18t|q|u|s|p|$p|?6h|?6l|?7l|?7h|?47h|?47l|?1049h|?1049l|?1000h|?1006h|?2004h|?2026h|4h|4l|20h|a|hello world|日|本語|é|é|‍|👨‍👩|❤️|🇵🇱|0123456789|\t|\r|\n|\n\n\n|0;title|2;|4;1;rgb:ff/00/7|4;300;?|4;1;?|10;?|11;#123|8;;http://a/b|8;id=x;http://c|8;;|52;c;aGVsbG8=|52;c;?|133;A|133;C|51;open x|104|112;"

#stream [* | n:int] -> [* | s:str]
# n pieces, most of them of the list, one after the other.
word stream
    let n in
        256 strbuf_new PIECES '|' split_char let sb pieces in
            n for
                40 any let kind in
                    kind 0 == if sb 256 any strbuf_append_char sb!
                    elif kind 1 == if sb 7 2 any + strbuf_append_char sb!
                    elif kind 2 == if sb 24 strbuf_append_char sb!
                    elif kind 3 == if sb 14 2 any + strbuf_append_char sb!
                    elif kind 4 == if 60 any for sb 'w' strbuf_append_char sb! end
                    elif kind 6 == n 40 > and if
                        # (more styles, clusters and links than their tables have room for)
                        150 for
                            sb "\e[38;2;" strbuf_append 256 any strbuf_append_int ";7;" strbuf_append 256 any strbuf_append_int "m\e]8;;x:" strbuf_append
                            200 any strbuf_append_int "\e\\a" strbuf_append 0x300 100 any + strbuf_append_utf8 sb!
                        end
                    elif kind 5 == if 30 any for sb "字" strbuf_append sb! end
                    else
                        # (most sequences are to start properly)
                        kind 16 < if sb "\e[" strbuf_append sb! end
                        sb pieces pieces strlist_len any strlist_get strbuf_append sb!
                    end
                end
            end
            pieces strlist_free
            sb strbuf_detach
        end
    end
end

#wrong [* | what:str] -> [*]
word wrong ewrite_buf ": seed " ewrite_buf g_seed @ int>str eputs 1 exit end

#whole [* | v:VT] -> [*]
# The screen is one that can be.
word whole
    let v:VT in
        v.r@ v.rows@ u< v.c@ v.cols@ u< and not if "the cursor is off the screen" wrong end
        v.top@ 0 >= v.top@ v.bot@ <= and v.bot@ v.rows@ < and not if "the region is off the screen" wrong end
        v.pend@ v.c@ v.cols@ 1 - != and if "a wrap waits inside the row" wrong end
        v.rows@ for r in
            v r vt_row_cells let p in
                v.cols@ for i in
                    p i cells + @ 0xffffffff band 0 == if
                        i 0 == if "half a character at the start" wrong end
                        p i 1 - cells + @ 0xffffffff band 0 == if "half a character alone" wrong end
                    else
                        v r i vt_cell vt_cell_char uc_width 2 == if
                            i 1 + v.cols@ >= or-if p i 1 + cells + @ 0xffffffff band 0 != end if "a wide character without its other half" wrong end
                        end
                    end
                end
            end
        end
        v vt_history v.hist.limit@ > if "too much history" wrong end
        v vt_text drop let s n in s n utf8_valid? not if "text that is no UTF-8" wrong end s n str_free end
    end
end

#same [*, a:VT | b:VT] -> [*]
# Both show the same.
word same
    let a:VT b:VT in
        a vt_cursor b vt_cursor let ar ac br bc in ar br == ac bc == and not if "the cursors differ" wrong end end
        a.rows@ for r in
            a.cols@ for i in a r i vt_cell b r i vt_cell != if "cells differ" wrong end end
        end
        a vt_history b vt_history != if "the histories differ" wrong end
        a.cols@ cells alloc b.cols@ cells alloc let p q in
            a vt_history for i in
                a i p a.cols@ vt_history_row b i q b.cols@ vt_history_row let n m in
                    n m != if "a row of the history differs" wrong end
                    n for j in p j cells + @ 0xffffffff band dup 0x80000000 band if drop 0 end q j cells + @ 0xffffffff band dup 0x80000000 band if drop 0 end != if "the history differs" wrong end end
                end
            end
            p a.cols@ cells free q b.cols@ cells free
        end
        a vt_title b vt_title streq not if "the titles differ" wrong end
        a vt_take_reply b vt_take_reply let s n t m in s n t m streq not if "the answers differ" wrong end s n str_free t m str_free end
    end
end

#run [*] -> [*]
word run
    1 12 any + 1 40 any + let rows cols in
        # (now and then no history: the lines are text)
        rows cols vt_new rows cols vt_new 4 any if 1 50 any + else 0 end let a b limit in
            a limit vt_history_limit b limit vt_history_limit
            6 for
                1 60 any + stream let s n in
                    a s n vt_feed
                    n for i in b s i + 1 vt_feed end
                    s n str_free
                end
                a whole b whole a b same
                a vt_take_scrolled b vt_take_scrolled let s n t m in s n t m streq not if "the lines differ" wrong end s n str_free t m str_free end
                3 any 0 == if
                    1 12 any + 1 40 any + let r c in a r c vt_resize b r c vt_resize end
                    a whole a b same
                end
            end
            a vt_free b vt_free
        end
    end
end

word main
    1 argv@ dup strlen parse_int drop 2 argv@ dup strlen parse_int drop let seed runs in
        runs for i in
            seed i + g_seed! RNG_SIZE alloc g_seed @ xs64_init g_rng!
            run
            g_rng @ RNG_SIZE free
        end
        "ok" puts
    end
    0
end
