# tools/lev/large - files of any size, also larger than the memory (a part of
# tools/lev/main.sl).
#
# A file of g_large_mb megabytes or more (:set largefile) is not read when it
# is opened: text.sl maps it (tb_open_large), so the kernel loads what is
# looked at and drops it again when the memory is needed.  A change is kept in
# memory as in any other text, and :w writes the text in parts to a new file
# that then takes the old one's place.
#
# What is different in such a file:
# - Line numbers.  The first g_large_first bytes are counted when it is opened,
#   the rest while nothing is typed (:set countlines), or when a line is asked
#   for by its number.  What was not counted yet shows a ? for its number.
#   text.sl's own numbers of such lines are only in the right order; large-sync
#   has them made the true ones, between two commands, when more was counted.
# - A line longer than 64 KB shows as several (text.sl breaks it where 64 KB
#   have no newline); the ones after the first have no number.
# - What looks around the cursor (words, brackets, text objects) sees
#   NEAR_BYTES to each side: near-text.
# - Searches go through the file in parts; Ctrl-C ends one (big-wait).
# - What needs the whole text is off (highlighting, git's signs, the language
#   server, recovery copies, folds) or refused (large-refused?).  A range or
#   a selection is changed when it is no larger than BIG_RANGE or BIG_OP.

import stdlib.sl
import fs.sl
import str.sl
import core/linux.sl
import text.sl
import file_lines.sl
import map_guard.sl
import dyn_arr.sl
import time.sl
import evloop.sl
import tui/tui.sl
import lang/short_circuit.sl
import lang/is.sl

const NEAR_BYTES 4194304        # what is looked at to each side of the cursor
const CMP_BYTES 262144          # ... for the words that complete one
const FAR_BYTES 67108864        # how far } and { and ap go
const BIG_RANGE 16777216        # the largest range a : command takes
const BIG_OP 67108864           # the most an operator takes
const PART_BYTES 4194304        # a part of the text written to another file
const READ_MAX 1073741824       # the largest file :r and :grep read

global g_large_mb               # :set largefile: from how many megabytes on (0: never)
global g_large_min              # the same in bytes (-1: g_large_mb's; for the tests)
global g_large_first            # the bytes counted when a file is opened
global g_count_on               # :set countlines: the rest counted while nothing is typed
global g_large_timer            # its timer (0: none)
global g_large_drawn            # when it last drew the screen
global g_near                   # where near-text's text starts

global g_big_stop               # 1: a long pass was stopped (Ctrl-C, or its time is over)
global g_big_until              # the time it has to end at (0: none)
global g_big_from               # when the key was typed, and when big-wait last looked
global g_big_last

[*] -> [*]
word large-init
    64 g_large_mb! -1 g_large_min! 16777216 g_large_first! 1 g_count_on!
    &big-wait fl_on_wait
end

[* | buf:Buf] -> [* | bool]
word large? Buf.tb@ tb_large? end

# Whether the current buffer is a large file.
[*] -> [* | bool]
word clarge? g_win@ dup if Win.buf@ large? end end

# Whether the file is one to open as a large one.
[*, addr:ptr | len:int] -> [* | bool]
word large-file?
    let a n in
        g_large_min @ dup 0 < if drop g_large_mb @ 1048576 * dup 0 == if drop 1 62 shl end end
        a n file_size ignore <= and-if a n is_file? end
    end
end

# The file's text as tb_open gives it, a large one as tb_open_large does.
[*, addr:ptr | len:int] -> [*, tb:ptr | err:Err]
word text-open
    let a n in
        a n large-file? if
            a n tb_open_large
            let tb err in
                tb if tb g_large_first @ tb_count_more drop tb tb_settle drop tb err ret end
            end
        end
        # (no large one, or one that cannot be mapped)
        a n tb_open
    end
end

# :set largefile changed (in an init script the files are open already): the
# files without changes that are open the other way read again.
[*] -> [*]
word large-reconsider
    g_bufs@ da_len for i in
        g_bufs@ i da_get
        let b:Buf in
            b view? not b.tb@ tb_modified? not and and-if
                b.tb@ tb_path dup if large-file? b large? != else nip end
            end if b buf-reload end
        end
    end
end

# ---------------------------------------------------------------------------
#  Long passes
# ---------------------------------------------------------------------------

# Before a command: nothing is stopped yet.
[*] -> [*]
word big-begin 0 g_big_stop! monotonic_ns dup g_big_from! g_big_last! end

# file_lines.sl's and text.sl's long passes ask this now and then: whether to
# stop.  After a while how far it is shows under the windows.
[*, done:int | total:int] -> [* | stop:bool]
word big-wait
    let d a in
        g_big_stop @ if 1 ret end
        monotonic_ns
        let now in
            g_big_until @ if g_big_until @ now < dup g_big_stop! ret end
            g_headless @ g_scr@ 0 == or if 0 ret end
            now g_big_last @ - 100000000 < if 0 ret end
            now g_big_last!
            tui_take_interrupt if 1 g_big_stop! 1 ret end
            now g_big_from @ - 300000000 < if 0 ret end
        end
        g_scr@ tui_rows 1 - g_scr@ tui_cols
        let r cols in
            64 strbuf_new "going through the file: " strbuf_append
            d a 1048576 / 1 max / 100 * 1048576 / 100 min strbuf_append_int "% (Ctrl-C stops)" strbuf_append
            strbuf_detach
            let ta tn in
                g_scr@ r 0 1 cols 32 0 tui_fill
                g_scr@ r 0 ta tn 0 tui_put drop
                ta tn str_free
            end
            g_scr@ tui_render
        end
        0
    end
end

# Whether a long pass was stopped by Ctrl-C (said).
[*] -> [* | bool]
word big-stopped? g_big_stop @ dup if "stopped" say-err end end

# ---------------------------------------------------------------------------
#  What is near the cursor
# ---------------------------------------------------------------------------

# Where the text around the cursor starts and ends: all of it, or so many
# bytes to each side in a large file.
[* | bytes:int] -> [*, start:int | end:int]
word near-span
    let k in
        clarge? not if 0 tlen ret end
        cpos k - 0 max cpos k + tlen min
        let s e in
            # (no part of a character)
            while s cpos < and-if s 0 > ctb s tb_byte 192 band 128 == and end do 1 s+! end
            while e cpos > and-if e tlen < ctb e tb_byte 192 band 128 == and end do -1 e+! end
            s e
        end
    end
end

# The text around the cursor (a new string), and where in it the cursor is;
# g_near is where it starts.
[*] -> [*, addr:ptr, len:int | pos:int]
word near-text
    NEAR_BYTES near-span
    let s e in
        s g_near!
        s e s - slice cpos s -
    end
end

# Where it starts and ends.
[*] -> [*, start:int | end:int]
word near-ends NEAR_BYTES near-span end

# The first position ge looks at.
[*] -> [* | pos:int]
word near-start near-ends drop end

# The words' text for completion: of the current buffer as near-text, of
# another large file none.
[* | buf:Buf] -> [*, addr:ptr | len:int]
word near-words
    let b:Buf in
        b large? not if b.tb@ tb_text ret end
        b cbuf != if "" str_copy ret end
        CMP_BYTES near-span over - slice
    end
end

# The buffer's text; of a large file none.
[* | buf:Buf] -> [*, addr:ptr | len:int]
word whole-text dup large? if drop "" str_copy else Buf.tb@ tb_text end end

# Whether the line ends at i in the text (near-text's, or another with a 0
# after it): a newline, or in a large file the CR before one.
[*, addr:ptr | i:int] -> [* | bool]
word brk-at?
    + let at in
        at u8@ 10 == if 1 ret end
        at u8@ 13 == and-if at 1 + u8@ 10 == clarge? and end
    end
end

# How many bytes the line's end at pos has: 0 when the line does not end there.
[* | pos:int] -> [* | n:int]
word brk-len
    let p in
        ctb p tb_byte let c in
            c 10 == if 1 ret end
            c 13 == clarge? and and-if ctb p 1 + tb_byte 10 == end if 2 else 0 end
        end
    end
end

# The largest file :r and :grep read.
[*] -> [* | bytes:int]
word read-max READ_MAX end

global g_skipped                # the files :grep left out: larger than that

# file_read for a file that is not larger.
[*, path:ptr | path_len:int] -> [*, addr:ptr, len:int | ok:bool]
word file-text
    2dup file_size ignore READ_MAX > if 2drop 1 g_skipped+! 0 0 0 ret end
    file_read 0 ==
end

# Whether the line is too far from the cursor for a loop over lines (said).
[* | line:int] -> [* | bool]
word too-far?
    clarge? not if drop 0 ret end
    lstart cpos - abs FAR_BYTES > dup if "none within 64 MB of the cursor" say-err end
end

# search-back in a large file: the match before pos, else the last of all
# after it (wrapped 1); -1 for none.
[*, re:ptr | pos:int] -> [*, pos:int | wrapped:int]
word large-search-back
    let re p in
        ctb p re tb_regex_find_back drop dup 0 >= g_big_stop @ or if 0 ret end drop
        # (after the last newline is no line)
        ctb tlen dup 0 > and-if ctb tlen 1 - tb_byte 10 == end not if 1 + end re tb_regex_find_back drop
        # (the ones before p were looked at)
        dup p < if drop -1 end 1
    end
end

# A pattern's $ as a regex: in a large file whose lines end in CR LF, before
# the CR, which its text has.
[* | sb:ptr] -> [* | sb:ptr]
word vre-eol clarge? and-if ctb tb_crlf? end if "(?=\\r?$)" strbuf_append else 36 strbuf_append_char end end

# ---------------------------------------------------------------------------
#  Lines by their numbers
# ---------------------------------------------------------------------------

# The line with the number (from 0), as the commands have lines: the one past
# the last when there is none.  In a large file what is before it is counted.
[* | n:int] -> [* | line:int]
word true-line
    let n in
        clarge? not n 0 <= or if n ret end
        ctb n tb_true_start
        let p in
            p -2 == if big-stopped? drop cline ret end
            p 0 < if nlines ret end
            p line-of
        end
    end
end

# The number of the text's line that pos is on, from 1; -1 when it is not known.
[*, tb:ptr | pos:int] -> [* | n:int]
word line-number tb_true_line dup 0 >= if 1 + end end

# The number of the line at pos as it shows: ? when it is not known (as
# int>str, not to be freed).
[*, tb:ptr | pos:int] -> [*, addr:ptr | len:int]
word line-label line-number dup 0 < if drop "?" else int>str end end

# The current buffer's line's.
[* | line:int] -> [*, addr:ptr | len:int]
word label-of
    let l in
        clarge? not if l 1 + int>str ret end
        l lstart
        let p in ctb p tb_soft? if "" else ctb p line-label end end
    end
end

# The line as text.sl numbers it: another for a number that is no line's
# (one between parts of a large file that were read by themselves).
[*, tb:ptr | line:int] -> [* | line:int]
word norm-in
    let tb l in
        tb tb_large? not l 0 <= or if l ret end
        l tb tb_line_count 1 - >= if l ret end
        tb dup l tb_line_start tb_line_of
    end
end

[* | line:int] -> [* | line:int]
word norm-line ctb swap norm-in end

# How many lines the text has as nlines counts them, -1 when not all of
# it was counted.
[* | tb:ptr] -> [* | n:int]
word lines-in
    let tb in
        tb tb tb_len tb_true_line
        let n in
            n 0 < if -1 ret end
            tb tb_len 0 > and-if tb tb tb_len 1 - tb_byte 10 == end if n else n 1 + end 1 max
        end
    end
end

# Whether all lines of the current buffer were counted.
[*] -> [* | bool]
word counted? clarge? not if 1 ret end ctb tb_counted >= end

# How many lines there will be, by those counted (for the numbers' columns).
[*] -> [* | n:int]
word lines-guess
    ctb lines-in
    let n in
        n 0 >= if n ret end
        ctb tb_counted
        let c a in
            c 1024 < if 1000000 ret end
            ctb tb_file_lines dup if c 1 - fl_true 1 max a c 1024 / / * 1024 / end
        end
    end
end

# How far down the window is, in percent (by bytes while the lines are not all
# counted).
[*] -> [* | percent:int]
word win-percent
    g_win@
    let w:Win in
        counted? if w.top@ 100 * nlines w.h@ - / ret end
        w.top@ lstart 100 * tlen /
    end
end

# {N}%: the line that far down the file (by bytes while not all lines are counted).
[*] -> [* | pos:int]
word m-percent
    g_mkind MK_LINE !
    g_count @
    let k in
        k 100 > if "not more than 100%" say-err -1 ret end
        counted? if k nlines * 99 + 100 / 1 -
        else k 100 == if nlines 1 - else tlen k * 100 / line-of end end
        0 max nlines 1 - min first-nonblank
    end
end

# The last line's number (:=): the lines not counted yet are, now.
[*] -> [*]
word say-last-line
    ctb 1 62 shl tb_true_start drop
    big-stopped? if ret end
    ctb lines-in int>str say
end

# Ctrl-G's part about the lines.
[* | sb:ptr] -> [* | sb:ptr]
word lines-info
    ctb lines-in
    let n in
        clarge? not if nlines strbuf_append_int " lines" strbuf_append ret end
        n 0 >= if n strbuf_append_int " lines, " strbuf_append end
        tlen strbuf_append_int " bytes, at byte " strbuf_append cpos strbuf_append_int
        n 0 < if
            ", lines counted: " strbuf_append
            ctb tb_counted 100 / 1 max / strbuf_append_int 37 strbuf_append_char
        end
    end
end

# ---------------------------------------------------------------------------
#  The numbers made the true ones
# ---------------------------------------------------------------------------

# The top lines of the buffer's windows as positions (windows and positions
# in turn), for tops-back when its line numbers are others.
[* | buf:Buf] -> [* | tops:ptr]
word tops-kept
    8 da_new
    let b:Buf out in
        all-wins let ws in
            ws da_len for i in
                ws i da_get
                let w:Win in
                    w.buf@ b == if out w da_push b.tb@ w.top@ tb_line_start da_push out! end
                end
            end
        end
        out
    end
end

[*, buf:Buf | tops:ptr] -> [*]
word tops-back
    let b:Buf tops in
        tops da_len 2 / for i in
            tops i 2 * da_get
            b.tb@ tops i 2 * 1 + da_get b.tb@ tb_len min tb_line_of
            Win.top!
        end
        tops da_free
    end
end

# Whether no command holds line numbers.
[*] -> [* | bool]
word lines-free? idle? g_sc_re @ 0 == and g_bi @ 0 == and g_play_depth @ 0 == and g_mc_play @ 0 == and end

# The buffer's numbers made the true ones as far as its lines were counted.
[* | buf:Buf] -> [*]
word lines-settle
    let b:Buf in
        b.tb@ tb_unsettled? not if ret end
        b tops-kept
        let tops in b.tb@ tb_settle drop b tops tops-back end
    end
end

# The lines between the positions counted, so that their numbers follow one
# another, for a loop over them.  No line number from before is right after it.
[*, a:int | b:int] -> [*]
word lines-read
    clarge? not if 2drop ret end
    2dup min -rot max
    let at end_ in
        while at end_ < do at line-of drop 262144 at+! end
        end_ line-of drop
        cbuf lines-settle
    end
end

# The lines a few windows up and down from what the window shows read, so
# that their numbers follow one another once they are settled.
[* | win:Win] -> [*]
word lines-around
    let w:Win in
        w.buf@ large? not if ret end
        w.buf@ Buf.tb@ w.h@ 3 *
        let tb k in
            tb w.top@ k - 0 max tb_line_start drop
            tb w.top@ k + tb_line_start drop
            tb w.cur@ tb_mark_pos tb_line_of
            let l in tb l k - 0 max tb_line_start drop tb l k + tb_line_start drop end
        end
    end
end

# Between two commands: a large file's numbers made right for what was
# counted, and a file that was changed or cut by another program noticed.
[*] -> [*]
word large-sync
    lines-free? not if ret end
    g_wins@ da_len for i in g_wins@ i da_get lines-around end
    g_bufs@ da_len for i in
        g_bufs@ i da_get lines-settle
    end
    g_wins@ da_len for i in
        i g_wins@ da_len < if g_wins@ i da_get Win.buf@ large-watch end
    end
end

# The buffer's file looked at: one cut shorter is read again (when it has no
# changes), else that it changed is said once.
[* | buf:Buf] -> [*]
word large-watch
    let b:Buf in
        b.tb@ tb_cut? if
            b.big_said@ 2 == if ret end
            2 b.big_said!
            b.tb@ tb_modified? not if b disk-check ret end
            "the file was cut shorter, so a part of the text is gone (:e! reads what there is): " b buf-name str_cat say-err-str ret
        end
        b large? not b.big_said@ or if ret end
        b.tb@ tb_file_lines dup if fl_changed? end if
            1 b.big_said!
            b buf-name " changed on disk: what shows is what it has now (:e" str_cat
            let a n in
                a n b.tb@ tb_modified? if "! reads it again)" else " reads it again)" end str_cat say-err-str
                a n str_free
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  The lines counted while nothing is typed
# ---------------------------------------------------------------------------

# The next large file of the windows that has lines to count, 0 for none.
[*] -> [* | buf:Buf|0]
word large-next
    g_wins@ da_len for i in
        g_wins@ i da_get Win.buf@
        let b:Buf in
            b large? and-if b.tb@ tb_counted < end if b ret end
        end
    end
    0
end

# The timer for it set, when there is something to count.
[*] -> [*]
word large-arm
    g_large_timer @ g_headless @ or g_loop @ 0 == or g_count_on @ not or if ret end
    large-next 0 == if ret end
    g_loop @ 5 0 q( drop 0 g_large_timer! large-tick ) ev_timer ignore g_large_timer!
end

# A few milliseconds of it; how far it is shows twice a second.
[*] -> [*]
word large-tick
    large-next
    let b:Buf in
        b 0 == g_count_on @ not or if ret end
        monotonic_ns
        let from in
            begin
                b.tb@ 1048576 tb_count_more
                monotonic_ns from - 8000000 < and not if break end
            again
            b.tb@ tb_counted >= from g_large_drawn @ - 500000000 > or if
                from g_large_drawn!
                draw g_scr@ tui_render
            end
        end
    end
    large-arm
end

# ---------------------------------------------------------------------------
#  What is not done in a large file
# ---------------------------------------------------------------------------

# Whether the : command is one that needs the whole text.
[*, name:ptr | name_len:int] -> [* | bool]
word whole-command?
    let a n in
        a n is? [
            "asm" | "effect" | "rename" | "fmt" | "lsp" | "action" | "symbols" | "blame" | "gdiff" |
            "fold" | "folddefs" | "mcall" | "send" | "live" | "patch" | "expand" | "check" | "stack" |
            "repeated" | "same" | "rewrite" | "recover" | "extract" | "fix" | "fixall"
        ]
    end
end

# Whether it takes all lines when it has no range.
[*, name:ptr | name_len:int] -> [* | bool]
word all-lines-command?
    let a n in a n is? ["g" | "global" | "v" | "vglobal" | "sor" | "sort" | "ret" | "retab"] end
end

# Whether the : command (its range read) is not for a large file: said why.
[*, name:ptr | name_len:int] -> [* | bool]
word large-refused?
    let a n in
        clarge? not if 0 ret end
        a n whole-command? if "not in a large file: :" a n str_cat say-err-str 1 ret end
        g_ra @ 0 < if
            a n all-lines-command? not a n w-command-pipe? not and if 0 ret end
            0 tlen
        else
            # (written in parts, or only the line's place taken)
            a n is? ["w" | "write" | "k" | "ma" | "mark" | "=" | "wq" | "x"] a n w-command-pipe? not and if 0 ret end
            ex-range range-ends
        end
        let from to in
            to from - BIG_RANGE > if "too much at once in a large file: give a range of 16 MB at most" say-err 1 ret end
            # (the range's first and last line, by the numbers they have then)
            g_ra @ 0 < if from to lines-read else
                g_ra @ lstart g_rb @ lstart
                let ap bp in from to lines-read ap line-of g_ra! bp line-of g_rb! end
            end
        end
        0
    end
end

# Where the lines from the first to the last start and end.
[*, first:int | last:int] -> [*, start:int | end:int]
word range-ends let l1 l2 in l1 lstart l2 1 + nlines < if l2 1 + lstart else tlen end end end

# Whether it is :w !CMD, which takes the lines at once.
[*, name:ptr | name_len:int] -> [* | bool]
word w-command-pipe?
    let a n in a n is? ["w" | "write"] ex-arg dup if drop u8@ 33 == else nip end and end
end

# Whether an operator may not take so much of a large file: said.  Else the
# lines are counted for it.
[*, start:int, end:int | op:int] -> [* | bool]
word op-too-big?
    let s e op in
        clarge? not if 0 ret end
        e s - op is? [100 | 121] if BIG_OP else BIG_RANGE end <= if op is? [100 | 121] not if s e lines-read end 0 ret end
        op 100 == g_regsel @ 29 == and if 0 ret end
        op 100 == if "too much for a register: \"_d deletes any amount"
        elif op 121 == if "too much at once (64 MB at most); :'<,'>w FILE writes any amount"
        else "too much at once in a large file (16 MB at most)" end
        say-err 1
    end
end

# Whether visual mode's command with these keys may not be for the
# selection: said.
[*, keys:ptr | keys_len:int] -> [* | bool]
word selection-too-big?
    let a n in
        clarge? not visual? not or if 0 ret end
        a n is? ["<Esc>" | "v" | "V" | "o" | "O" | "<C-v>" | ":" | "\"" | "<F1>" | "y" | "d" | "x" | "<Del>" | "$"] if
            # (d and y in a block take it line by line)
            g_mode @ M_VBLOCK != a n is? ["y" | "d" | "x" | "<Del>"] not or if 0 ret end
        end
        g_vanchor @ tb_mark_pos cpos - abs BIG_RANGE <= if g_vanchor @ tb_mark_pos cpos lines-read 0 ret end
        "too much at once in a large file (16 MB at most)" say-err 1
    end
end

# ---------------------------------------------------------------------------
#  Writing
# ---------------------------------------------------------------------------

# The buffer's text saved: tb_save's result.  A large file is another one
# then, its lines counted anew from the start.
[* | buf:Buf] -> [* | err:Err]
word text-save
    let b:Buf in
        b large? not if b.tb@ tb_save ret end
        # (before the places are taken: it puts bytes in)
        b.tb@ tb_add_crs
        b tops-kept
        let tops in
            b.tb@ tb_save
            0 b.big_said!
            b.tb@ g_large_first @ tb_count_more drop
            b.tb@ tb_settle drop
            b tops tops-back
        end
    end
end

# The bytes from start to end of the text to the file, in parts, a newline
# after the last line when it has none: a new file that takes its place, or
# after what it has.  It leaves how many lines they are.
[*, path:ptr, path_len:int, start:int, end:int | append:bool] -> [*, n:int | err:Err]
word part-write
    let pa pn from to app in
        pa pn file_mode if drop 420 else 4095 band end
        let mode in
            app if pa pn str_copy pa pn O_WRONLY O_CREAT bor O_APPEND bor mode open_file
            else
                # (beside it, also when it has no directory)
                pa pn 47 index_of_byte 0 < if "./" pa pn str_cat else pa pn str_copy end
                2dup ".tmp-" str_cat 2swap str_free
                2dup temp_file >r >r 2swap str_free r> r>
            end
            let t tn fd err in
                err if t tn str_free err fail-ret end
                fd from to part-out let n why in
                    fd close let lost in why 0 == if lost why! end end
                    app not if
                        why 0 == if t tn mode chmod ignore t tn pa pn rename why! end
                        why if t tn unlink ignore end
                    end
                    t tn str_free
                    n why
                end
            end
        end
    end
end

# part-write's bytes to the descriptor.
[*, fd:Fd, start:int | end:int] -> [*, n:int | err:Err]
word part-out
    let fd from to in
        from 0
        let at n in
            while at to < do
                at to at - PART_BYTES min slice
                let a k in
                    a k 10 count_byte n+!
                    fd a k write_all
                    a k str_free ?ret
                    k at+!
                end
                at from - to from - fl_wait if -4 fail-ret end
            end
            to from > and-if ctb to 1 - tb_byte 10 != end if
                fd "\n" write_all ?ret 1 n+!
            end
            n 0
        end
    end
end

# The large topic's text.
[* | sb:ptr] -> [* | sb:ptr]
word help-large
    "LARGE FILES

A file of 64 MB or more (:set largefile=N: N megabytes, 0: never) is not
read when it is opened.  What the window shows and what a search goes
through is read from the file when it is needed, and the memory is given
back, so a file larger than the memory opens at once and can be looked
at, searched, changed and written.

LINE NUMBERS
A line's number is known once all lines before it were counted.  lev
counts them while nothing is typed (:set nocountlines: it does not).
Until then ? stands for the number, and the percentage is the place in
bytes.  G and 50% go there at once; :N and NG count as far as line N.
Ctrl-G says how much was counted, := counts all of it.
A line longer than 64 KB with no end is shown as several; on them the
status line has the byte in the line.

LONG PASSES
A search, := or :w shows how far it is.  Ctrl-C stops it.

CHANGES
What is changed is kept in memory, the rest stays in the file.  :w writes
a new file beside it, which then takes its place (there has to be room for
it on the disk).  A range is 16 MB at most, a selection or what an operator
takes 64 MB; \"_d deletes any amount.  There are no recovery copies.

WHAT DOES NOT WORK THERE
Colours, git's signs, language servers, folds, more than one cursor by
:mcall, :fmt and other commands that need the whole text.

When something else writes the file, what shows is what the file has now;
lev says that it changed, and :e reads it again.

COMMANDS
" strbuf_append
    "=" help-cmds-of
end
