# lev_learn - the lessons with exercises (a part of tools/lev.sl): :learn
#
# The lessons are the tutorials and the projects (libs/l2learn.sl reads them).  The list of
# them is one buffer; an exercise is two windows: the page's text with the
# task, and the file one writes, a file of its own in the user's folder.  Its
# tests are marked as :live marks them (lev_live.sl), or its main, whose
# output is compared, so their results stand beside them after each pause in
# typing.  When all are green the exercise is done.

import stdlib.sl
import ../libs/l2learn.sl

const LE_WIDE 100               # the columns from which the two windows stand side by side

# What a line of the page's text is.
const LE_TEXT 0
const LE_HEAD 1
const LE_CODE 2
const LE_GOOD 3
const LE_BAD 4

global g_le                     # the lessons (a Learn*), 0: not read yet
global g_le_list                # the list's buffer, the page's,
global g_le_page
global g_le_buf                 # the file's
global g_le_ex                  # the exercise (0: none)
global g_le_hints               # how many hints are shown (one more than there are: the solution)
global g_le_all                 # how many marks it has, and how many are green
global g_le_good
global g_le_rows                # per line of the list what it is: a LearnLesson*, a LearnExercise*, 0
global g_le_kinds               # and whether it is an exercise (dyn_arrs)
global g_le_shown               # the lesson whose exercises are listed
global g_le_lines               # per line of the page what it is (LE_)
global g_le_sb                  # the page's text while it is made
global g_le_task                # the page's line with the task,
global g_le_last                # and the line where the last hint starts
global g_le_why                 # what a run that crashed or did not end did, in plain words (a view)
global g_le_whyn
global g_le_seq                 # the change the file was at when it was opened

#le? [* | buf] -> [* | flag]
# Whether the buffer is the list or the page.
word le? dup 0 != over g_le_list @ == rot g_le_page @ == or and end

#le-read [*] -> [* | ok]
# The lessons read, when they are not yet.
word le-read
    g_le @ if 1 ret end
    "L2_LEARN_DOCS" getenv over 0 > and if str_copy else 2drop ll_root @ ll_root_n @ "docs" path_join end
    learn_dir
    let docs:str dir:str in
        docs dir learn_open g_le!
        dir str_free
        g_le @ Learn.lessons@ da_len 0 == if
            g_le @ learn_free 0 g_le!
            docs "learn: there are no lessons in %s" sprintf say-err-str docs str_free 0 ret
        end
        docs str_free
    end
    64 da_new g_le_rows! 64 da_new g_le_kinds! 64 da_new g_le_lines!
    1024 strbuf_new g_le_sb! &le-remark quot g_lv_first! &le-checked quot g_lv_then!
    1
end

# ---------------------------------------------------------------------------
#  The buffers
# ---------------------------------------------------------------------------

#le-buf [*, var, name:str | text:str] -> [*]
# The text (taken) in the buffer that VAR holds, made the first time, under
# the name (taken).  Its windows stay at the lines they are at.
word le-buf
    let var name:str text:str in
        text tb_from text str_free
        let tb in
            8 da_new
            let tops in
                var @ if
                    g_wins @ da_len for i in tops g_wins @ i da_get Win.top@ da_push tops! end
                    var @ tb buf-retext
                    g_wins @ da_len for i in
                        g_wins @ i da_get
                        let w:Win in w.buf@ var @ == if tops i da_get tb tb_line_count 1 - min w.top! end end
                    end
                else tb buf-new var over ! drop end
                tops da_free
            end
            tb tb_mark_saved
        end
        var @
        let b:Buf in b.name@ if b.name@ b.namen@ str_free end name b.namen! b.name! end
    end
end

#le-win-of [* | buf] -> [* | win]
# The window that shows the buffer, 0 for none.
word le-win-of
    let b in
        b if g_wins @ da_len for i in g_wins @ i da_get dup Win.buf@ b == if ret end drop end end
        0
    end
end

#le-put [*, text, text_len | kind] -> [*]
# The text's lines added to the page (a TEXT line four columns in is CODE).
word le-put
    let t:str kind in
        g_le_sb @ t strbuf_append "\n" strbuf_append g_le_sb!
        t.len 0 == if g_le_lines @ LE_TEXT da_push g_le_lines! ret end
        t lines
        let ls in
            ls strlist_foreach
                "    " starts_with? kind LE_TEXT == and if LE_CODE else kind end g_le_lines @ swap da_push g_le_lines!
            end
            ls strlist_free
        end
    end
end

#le-put-md [*, markdown, len | width] -> [*]
word le-put-md learn_render let t:str in t LE_TEXT le-put t str_free end end

#le-put-head [*, text | len] -> [*]
# A heading, an empty line on both sides.
word le-put-head "" LE_TEXT le-put LE_HEAD le-put "" LE_TEXT le-put end

#le-page-name [*] -> [*, name | len]
# The page's name, for its status line: where one is, and what is green.
word le-page-name
    g_le_ex @
    let e:LearnExercise in
        e.lesson@
        let s:LearnLesson in
            s.name@ s.namen@ e.at@ 1 + s.exercises@ da_len
            g_le_good @ g_le_all @ == g_le_all @ 0 != and if "done" str_copy
            elif g_le_all @ 1 > if g_le_good @ g_le_all @ "%d of %d green" sprintf
            else "not done" str_copy end
            let st:str in st "%s %d of %d: %s" sprintf st str_free end
        end
    end
end

#le-page-make [*] -> [*]
# The page's text for the exercise as things are.
word le-page-make
    g_le_ex @ g_le_page @ le-win-of
    let e:LearnExercise w:Win in
        w if w.w@ 1 - else 76 end 24 max
        let wd in
            g_le_sb @ strbuf_reset g_le_sb! g_le_lines @ da_clear g_le_lines!
            e.lesson@ let s:LearnLesson in s.title@ s.titlen@ LE_HEAD le-put end
            e.title@ e.titlen@ LE_HEAD le-put
            # (a step's section is its title)
            e.lesson@ LearnLesson.project@ if "" LE_TEXT le-put else e.section@ e.sectionn@ le-put-head end
            e.text@ e.textn@ wd le-put-md
            e.moren@ if
                e.more@ e.moren@ "The page has more before this: %s (:learn page)." sprintf
                let m:str in "" LE_TEXT le-put m wd le-put-md m str_free end
            end
            g_le_lines @ da_len 1 + g_le_task!
            "Your task" le-put-head
            e.task@ e.taskn@ wd le-put-md
            e.args@ if e.args@ e.argsn@ "It is started with the arguments: %s" sprintf let o:str in "" LE_TEXT le-put o LE_TEXT le-put o str_free end end
            e.input@ if
                "" LE_TEXT le-put "It reads" LE_TEXT le-put "" LE_TEXT le-put
                e.input@ e.inputn@ 4 indent let o:str in o LE_CODE le-put o str_free end
            end
            e.tests@ not if
                "" LE_TEXT le-put "It shall print" LE_TEXT le-put "" LE_TEXT le-put
                e.out@ e.outn@ 4 indent let o:str in o LE_CODE le-put o str_free end
            end
            -1 g_le_last!
            g_le_hints @ e.hints@ strlist_len min for i in
                g_le_lines @ da_len 1 + g_le_last!
                i 1 + e.hints@ strlist_len "Hint %d of %d" sprintf let h:str in h le-put-head h str_free end
                e.hints@ i strlist_get wd le-put-md
            end
            g_le_hints @ e.hints@ strlist_len > if
                g_le_lines @ da_len 1 + g_le_last!
                e.lesson@ LearnLesson.project@ if "A solution: what is new or changed" else "A solution" end le-put-head
                e.part@ e.partn@ 4 indent let o:str in o LE_CODE le-put o str_free end
            end
            "" LE_TEXT le-put
            g_le_whyn @ if
                g_le_lines @ da_len g_le_last!
                "What happened" LE_BAD le-put "" LE_TEXT le-put
                g_le_why @ g_le_whyn @ wd le-put-md "" LE_TEXT le-put
            end
            g_le_all @ g_le_good @ == g_le_all @ 0 != and if
                e wd le-put-done
                "All green. Enter opens the next one." LE_GOOD le-put
            else
                "gh a hint   ]e the next one   [e the one before" LE_TEXT le-put
                e.lesson@ LearnLesson.project@ if ":learn list, solution, reset, take, page, try" else ":learn list, solution, reset, page, try" end LE_TEXT le-put
            end
        end
    end
    g_le_page le-page-name g_le_sb @ strbuf_str rtrim str_copy le-buf
end

#le-put-done [*, exercise | width] -> [*]
# It is solved: what is worth keeping, and the page's way of what one wrote in
# another one.
word le-put-done
    let e:LearnExercise wd in
        "Worth keeping: " e.keep@ e.keepn@ str_cat let k:str in k wd le-put-md k str_free end
        g_le_buf @ Buf.tb@ tb_text let t:str in
            e t learn_other_way
            let way:str shorter in
                way.len if
                    shorter if "A shorter way" else "The usual way" end le-put-head
                    way 4 indent let o:str in o LE_CODE le-put o str_free end
                end
                way str_free
            end
            t str_free
        end
        e learn_end
        let head:str text:str in
            head.len if head le-put-head text wd le-put-md end
        end
        "" LE_TEXT le-put
    end
end

#le-scroll [* | line] -> [*]
# The page's window with the line at its top, but no farther than to the
# page's end.
word le-scroll
    g_le_page @ le-win-of
    let l w:Win in
        w 0 == if ret end
        w.buf@ Buf.tb@ tb_line_count w.h@ - 0 max l min
        let top in
            top w.top!
            # (its cursor in what is seen)
            w.cur@ w.buf@ Buf.tb@ top tb_line_start tb_mark_set
        end
    end
end

#le-show-line [* | line] -> [*]
# The page's window moved when the line and the few after it are not seen.
word le-show-line
    g_le_page @ le-win-of
    let l w:Win in
        w if l w.top@ < l 5 + w.top@ w.h@ + > or if l 6 + w.h@ - 0 max l min le-scroll end end
    end
end

# ---------------------------------------------------------------------------
#  An exercise
# ---------------------------------------------------------------------------

#le-save [*] -> [*]
# What was written kept on the disk.
word le-save
    g_le_buf @ if g_le_buf @ dup Buf.tb@ tb_modified? if buf-write drop else drop end end
end

#le-close [*] -> [*]
# The exercise's file saved, its marks gone, the page's window closed.
word le-close
    le-save
    g_le_buf @ if g_le_buf @ lv-drop-buf end
    g_le_page @ le-win-of dup if win-close else drop end
end

#le-marks [*] -> [*]
# The file's tests (its main, for one that prints) marked and run.
word le-marks
    g_le_buf @ g_lv_flagsbuf! g_le_ex @ LearnExercise.flags@ g_lv_flags! g_le_ex @ LearnExercise.flagsn@ g_lv_flagsn! g_le_ex @ learn_compiles? g_lv_nolimit!
    g_le_ex @ let e:LearnExercise in e.input@ e.inputn@ g_lv_inputn! g_lv_input! e.args@ e.argsn@ g_lv_argsn! g_lv_args! end
    g_le_buf @ lv-drop-buf 0 g_le_all! 0 g_le_good!
    le-remark g_le_buf @ le-marked dup da_len g_le_all! da_free
    1 lv-arm
end

#le-marked [* | buf] -> [* | lines]
# The lines of the buffer's marks (a dyn_arr).
word le-marked
    8 da_new
    let b at in
        g_lvs @ da_len for i in g_lvs @ i da_get dup Lv.buf@ b == if lv-at at swap da_push at! else drop end end
        at
    end
end

#le-remark [*] -> [*]
# The marks made anew when they are not at the lines with a test (a main):
# lines were written or deleted.
word le-remark
    g_le_buf @ 0 == g_le_ex @ 0 == or if ret end
    g_le_buf @ g_le_ex @ g_le_buf @ le-marked 8 da_new
    let b:Buf e:LearnExercise old now in
        b.tb@ tb_text let t:str in
            t lines let ls in
                ls strlist_foreach i in
                    let l:str in
                        e.tests@ if l "test \"" starts_with? l "test-each \"" starts_with? or else l "word main" starts_with? end
                        if now i da_push now! end
                    end
                end
                ls strlist_free t str_free
            end end
        old da_len now da_len == if 1 now da_foreach i in old i da_get == and end else 0 end
        not if
            b lv-drop-buf
            now da_foreach
                let i in
                    b e.tests@ if LV_TEST else LV_PROG end b.tb@ i tb_line_start
                    e.tests@ if 0 0 else e.out@ e.outn@ str_copy end lv-new drop
                end
            end
        end
        old da_free now da_free
    end
end

#le-start-line [* | tb] -> [* | line]
# Where one starts to write: the line that says so, else the first line of
# the first word, or the effect comment that has no word yet.
word le-start-line
    tb_text
    let t:str in
        t lines -1 -1
        let ls at last in
            ls strlist_foreach i in
                let l:str in
                    l LEARN_LINE streq if break end
                    l.len if i last! end
                    l "# your code goes here" contains? if i at! break end
                    at 0 < l "word " starts_with? and l " end" ends_with? not and if i 1 + at! end
                end
            end
            last 0 >= if ls last strlist_get "#" starts_with? if last at! end end
            ls strlist_free t str_free
            at 0 max
        end
    end
end

#le-to-start [*] -> [*]
# The cursor where one starts to write.
word le-to-start ctb le-start-line ctb swap tb_line_start cpos! clamp-normal set-want end

#le-show [* | exercise] -> [*]
# The exercise in the two windows.
word le-show
    le-save
    let e:LearnExercise in
        g_le @ e learn_work let p:str res in
            res 0 < if p res strerror "learn: cannot write %s: %s" sprintf say-err-str p str_free ret end
            # (the window for the file: the one of the file before, else one without the page)
            g_le_page @ le-win-of g_le_buf @ le-win-of
            let pw cw in
                cw 0 == if
                    g_win @ cw!
                    g_wins @ da_len for i in cw pw == if g_wins @ i da_get cw! end end
                    cw pw == if 0 pw! end
                end
                cw g_win!
                g_le_buf @
                let old in
                    p buf-open dup g_le_buf! dup cbuf != if g_win @ swap win-show else drop end
                    old if old g_le_buf @ != old buf-listed? and if old buf-delete end end
                end
                p str_free
                e g_le_ex! "" g_le_whyn! g_le_why! 0 g_le_hints! 0 g_le_all! 0 g_le_good! e.lesson@ g_le_shown!
                pw 0 == if
                    g_le_page @ 0 == if g_le_page "[learn]" str_copy "" str_copy le-buf end
                    g_scr @ tui_cols LE_WIDE >= if NK_COLS else NK_ROWS end
                    let kind in kind win-room? if kind g_le_page @ win-split layout-all end end
                    cw g_win!
                end
            end
        end
        le-marks le-page-make 0 le-scroll
        le-to-start
        cbuf buf-chgs g_le_seq!
        e.title@ e.titlen@ say
    end
end

#le-own? [*] -> [* | flag]
# Whether the file's tests are the page's.
word le-own?
    g_le_buf @ Buf.tb@ tb_text g_le_ex @ learn_text
    let t:str p:str in
        p LEARN_LINE index_of
        let k in k 0 < if 1 else t rtrim p rtrim k le-drop ends_with? end end
        t str_free p str_free
    end
end

#le-drop [*, text, len | n] -> [*, text | len]
word le-drop let n in n - swap n + swap end end

#le-checked [*] -> [*]
# The marks have their results (lev_live.sl's lv-over).
word le-checked
    g_le_ex @ 0 == g_le_buf @ 0 == or if ret end
    0 0 ""
    let good all why:str in
        g_lvs @ da_len for i in
            g_lvs @ i da_get
            let v:Lv in
                v.buf@ g_le_buf @ == v.kind@ LV_TEST == v.kind@ LV_PROG == or and if
                    all 1 + all!
                    v.how@ 3 == if 1 else v.res@ v.resn@ "the test " contains? end if why.len 0 == if v.res@ v.resn@ learn_plain why! end end
                    v.how@ 1 == v.seq@ v.buf@ buf-chgs == and if good 1 + good! end
                end
            end
        end
        all 0 == if ret end
        good all == if
            le-own? not if "learn: the tests are not the page's any more (:learn reset sets the file back)" say-err ret end
            g_le_ex @ LearnExercise.state@ LEARN_DONE != if
                g_le @ g_le_ex @ LEARN_DONE learn_mark
                let res in res 0 < if res strerror "learn: what is done cannot be kept: %s" sprintf say-err-str end end
            end
        end
        le-save
        good g_le_good @ != all g_le_all @ != or why.ptr g_le_why @ != or if
            good g_le_good! all g_le_all! why g_le_whyn! g_le_why! le-page-make
            why.len if g_le_last @ le-show-line end
            good all == if g_le_page @ Buf.tb@ tb_line_count le-scroll "All green: Enter opens the next one" say end
        end
        # (one began to write: the task is what one looks at)
        g_le_seq @ g_le_buf @ buf-chgs != g_le_seq @ 0 >= and if
            -1 g_le_seq!
            g_le_page @ le-win-of let w:Win in w if w.top@ w.h@ + g_le_page @ Buf.tb@ tb_line_count < if g_le_task @ le-scroll end end end
        end
    end
end

#le-next [*] -> [*]
# The next exercise; one that is not done is skipped.
word le-next
    g_le_ex @ 0 == if g_le @ learn_current dup if le-show else drop le-list end ret end
    g_le_ex @ LearnExercise.state@ LEARN_DONE != if g_le @ g_le_ex @ LEARN_SKIPPED learn_mark ignore end
    g_le @ g_le_ex @ learn_next
    let e in e if e le-show else le-list "That was the last exercise" say end end
end

#le-before [*] -> [*]
word le-before
    g_le_ex @ if g_le @ g_le_ex @ learn_before else 0 end
    let e in e if e le-show else "learn: this is the first exercise" say-err end end
end

#le-hint [* | n] -> [*]
# So many hints shown (one more than there are: the solution).
word le-hint
    let n in
        g_le_ex @ 0 == if "learn: no exercise is open (:learn)" say-err ret end
        g_le_ex @ LearnExercise.hints@ strlist_len
        let all in
            n all 1 + min g_le_hints!
            le-page-make g_le_last @ le-scroll
            g_le_hints @ all < if "gh: the next hint" say elif g_le_hints @ all == if "gh: the solution" say else "" say end
        end
    end
end

#le-reset [*] -> [*]
# The file as it was at the start (u takes it back).
word le-reset
    g_le_ex @ 0 == if "learn: no exercise is open (:learn)" say-err ret end
    g_le @ g_le_ex @ learn_start le-retext
    "The file is as it was at the start (u: what you had)" say
end

#le-take [*] -> [*]
# The file with the page's program of the step before, not one's own.
word le-take
    g_le_ex @ 0 == if "learn: no exercise is open (:learn)" say-err ret end
    g_le_ex @ LearnExercise.lesson@ LearnLesson.project@ not if "learn: only a project's step has a program to take" say-err ret end
    g_le_ex @ learn_text le-retext
    "The page's program of the step before (u: what you had)" say
end

#le-retext [*, text | len] -> [*]
# The file with another text (taken).
word le-retext
    let t:str in
        g_le_buf @ Buf.tb@ dup tb_group_begin dup 0 over tb_len t tb_replace tb_group_end
        t str_free
    end
    g_win @ Win.buf@ g_le_buf @ == if le-to-start end
    le-save le-marks le-page-make
end

# ---------------------------------------------------------------------------
#  The list of the lessons
# ---------------------------------------------------------------------------

#le-row [*, text, len, what | exercise?] -> [*]
# A line of the list (the text taken).
word le-row
    let t:str what ex in
        g_le_sb @ t strbuf_append "\n" strbuf_append g_le_sb! t str_free
        g_le_rows @ what da_push g_le_rows! g_le_kinds @ ex da_push g_le_kinds!
    end
end

#le-list-make [*] -> [*]
# The list's text; the exercises of the lesson shown under it.
word le-list-make
    g_le_sb @ strbuf_reset g_le_sb! g_le_rows @ da_clear g_le_rows! g_le_kinds @ da_clear g_le_kinds!
    "L2, step by step" str_copy 0 0 le-row "" str_copy 0 0 le-row
    0 0 0
    let done all part in
        g_le @ Learn.lessons@ da_foreach
            let s:LearnLesson in
                s.project@ part != if
                    s.project@ part!
                    "" str_copy 0 0 le-row "Projects: a program each, built in steps" str_copy 0 0 le-row "" str_copy 0 0 le-row
                end
                s learn_done s.exercises@ da_len
                let d n in
                    done d + done! all n + all!
                    32 strbuf_new
                    let sb in
                        s.exercises@ da_foreach
                            LearnExercise.state@
                            let st in sb st LEARN_DONE == if '#' elif st LEARN_SKIPPED == if '-' else '.' end strbuf_append_char sb! end
                        end
                        s.title@ s.titlen@ 44 utf8_truncate let t:str in
                            44 t str_width - 0 max let pad in t " " pad str_repeat let ps:str in ps sb strbuf_str d n "  %s%s  %-12s %d of %d" sprintf ps str_free end end
                        end
                        s 0 le-row
                        sb strbuf_free
                    end
                end
                s g_le_shown @ == if
                    s.exercises@ da_foreach
                        let e:LearnExercise in
                            e.state@ LEARN_DONE == if "#" elif e.state@ LEARN_SKIPPED == if "-" else "." end
                            e.title@ e.titlen@ "      %s %s" sprintf e 1 le-row
                        end
                    end
                end
            end
        end
        "" str_copy 0 0 le-row
        done all "%d of %d exercises are done: # done, - skipped, . open" sprintf 0 0 le-row
        "" str_copy 0 0 le-row
        "Enter  open the lesson where you stopped, or the exercise" str_copy 0 0 le-row
        "Tab    the lesson's exercises" str_copy 0 0 le-row
        "t      a file to try things out in" str_copy 0 0 le-row
        "q      leave" str_copy 0 0 le-row
    end
    g_le_list "[lessons]" str_copy g_le_sb @ strbuf_str rtrim str_copy le-buf
end

#le-line-of [* | what] -> [* | line]
# The list's line of the lesson or the exercise.
word le-line-of g_le_rows @ swap da_find 0 max end

#le-list [*] -> [*]
# The list in the window, the cursor where to go on.
word le-list
    le-close
    g_le @ learn_current
    let e:LearnExercise in
        g_le_shown @ 0 == e and if e.lesson@ g_le_shown! end
        le-list-make
        cbuf g_le_list @ != if g_win @ g_le_list @ win-show end
        g_le_ex @ if g_le_ex @ LearnExercise.state@ LEARN_DONE != if g_le_ex @ e! end end
        e if e.lesson@ g_le_shown @ != if e.lesson@ else e end le-line-of else 2 end lstart cpos!
    end
    clamp-normal set-want
end

#le-list-key [* | key] -> [* | taken]
word le-list-key
    let k in
        g_le_rows @ cline 0 da_get_or g_le_kinds @ cline 0 da_get_or
        let what ex in
            k TUI_KEY_ENTER == what and if ex if what else what learn_lesson_next end le-show 1 ret end
            k TUI_KEY_TAB == what and if
                ex if what LearnExercise.lesson@ else what end
                let s in
                    s g_le_shown @ == if 0 else s end g_le_shown!
                    le-list-make s le-line-of lstart cpos! clamp-normal set-want
                end
                1 ret
            end
        end
        k 't' == if le-try 1 ret end
        k 'q' == if le-leave 1 ret end
        0
    end
end

#le-leave [*] -> [*]
# q in the list: another buffer, or the end of lev when there is none.
word le-leave
    g_bufs @ da_len for i in
        g_bufs @ i da_get
        let b:Buf in
            b le? b g_le_buf @ == or b.tb@ tb_len 0 == or not if g_win @ b win-show ret end
        end
    end
    ex-quit
end

#le-try [*] -> [*]
# A file of one's own, its main's result beside it.
word le-try
    le-close
    g_le @ Learn.dir@ g_le @ Learn.dirn@
    let d:str in
        d mkdir_p ignore d "try.sl" path_join
        let p:str in
            p is_file? not if
                p "# A place to try things out: change what you like, it is run as you type.
# What main prints stands beside it. gl shows the result of another word, or of
# code you selected with v; :run runs it all in a window.
import stdlib.sl

word main
    2 3 + puti cr
    0
end
" file_write ignore
            end
            p buf-open let b:Buf in
                b cbuf != if g_win @ b win-show end
                b lv-drop-buf
                nlines for i in
                    i ltext let l:str in
                        l "word main" starts_with? if b LV_WORD ctb i tb_line_start 0 0 lv-new drop i 1 + lstart cpos! clamp-normal set-want end
                        l str_free
                    end
                end
            end
            p str_free
        end
    end
    1 lv-arm
end

# ---------------------------------------------------------------------------
#  Keys and commands
# ---------------------------------------------------------------------------

#le-key [* | key] -> [* | taken]
# In the list, and Enter in an exercise that is done.
word le-key
    let k in
        cbuf g_le_list @ == if k le-list-key ret end
        k TUI_KEY_ENTER == cbuf g_le_buf @ == cbuf g_le_page @ == or and g_le_ex @ 0 != and
        if g_le_all @ g_le_good @ == g_le_all @ 0 != and if le-next 1 ret end end
        0
    end
end

#le-hl [*, addr, len, line | list?] -> [*]
# Classes a line of the list, or of the page, into g_hl.
word le-hl
    let t:str l in_list in
        in_list not if g_le_lines @ l LE_TEXT da_get_or LE_CODE == if t 0 hl-line drop ret end end
        g_hl @ strbuf_reset t.len 0 strbuf_pad_to drop
        in_list if
            l 0 == if 0 t.len HL_NAME hl-set end
            # (what is done)
            g_le_rows @ l 0 da_get_or if t.len for i in t.ptr i + u8@ '#' == if i i 1 + HL_STRING hl-set end end end
            ret
        end
        g_le_lines @ l LE_TEXT da_get_or
        match
            [LE_HEAD] => 0 t.len HL_NAME hl-set
            [LE_GOOD] => 0 t.len HL_STRING hl-set
            [LE_BAD] => 0 t.len HL_NUMBER hl-set
            [_] => t le-hl-ticks
        end
    end
end

#le-hl-ticks [*, addr | len] -> [*]
# The parts between backticks.
word le-hl-ticks
    -1 let t:str from in
        t.len for i in
            t.ptr i + u8@ '`' == if from 0 < if i from! else from i 1 + HL_KEYWORD hl-set -1 from! end end
        end
    end
end

#ex-learn [*] -> [*]
word ex-learn
    le-read not if ret end
    ex-arg
    let a:str in
        a match
            ["" | "list"] => le-list
            ["next" | "skip"] => le-next
            ["prev" | "back"] => le-before
            ["hint"] => g_le_hints @ 1 + le-hint
            ["solution"] => 1000 le-hint
            ["reset"] => le-reset
            ["take"] => le-take
            ["try"] => le-try
            ["page"] =>
                g_le_ex @ 0 == if "learn: no exercise is open (:learn)" say-err ret end
                g_le_ex @
                let e:LearnExercise in
                    e.lesson@ let s:LearnLesson in le-close s.path@ s.pathn@ buf-open g_win @ swap win-show end
                    e.line@ 1 - lstart cpos! clamp-normal set-want 1 c-z
                end
            [_] =>
                g_le @ a learn_find
                let e in e if e le-show else a "learn: there is no lesson %s (:learn lists them)" sprintf say-err-str end end
        end
    end
end command "learn"

#le-keys [*] -> [*]
word le-keys
    KM_NORMAL "gh" q( "hint" le-cmd ) key-map
    KM_NORMAL "]e" q( "next" le-cmd ) key-map
    KM_NORMAL "[e" q( "prev" le-cmd ) key-map
end

#le-cmd [*, arg | len] -> [*]
word le-cmd
    let a:str in
        g_le @ 0 == if "no lesson is open (:learn)" say-err ret end
        "learn " a str_cat let c:str in c ex-run c str_free end
    end
end

#le-key-docs [*] -> [*]
word le-key-docs
    KM_NORMAL "gh" "in an exercise of :learn: the next hint, after the last one the solution" doc-key
    KM_NORMAL "]e" "the next exercise (one not done is skipped)" doc-key
    KM_NORMAL "[e" "the exercise before" doc-key
end

#le-cmd-docs [*] -> [*]
word le-cmd-docs
    "learn" ":learn [LESSON[/EXERCISE]|next|prev|hint|solution|reset|take|page|try]" "the lessons with exercises: the list, or the exercise named; next: the next one (Enter when all is green), hint and solution, reset: the file as at the start, take: a project's step begun with the page's program, page: the tutorial itself, try: a file to try things out in" doc-cmd
end

#help-learn [* | sb] -> [* | sb]
# The topic's text.
word help-learn
    "LESSONS

:learn lists the lessons, one for each tutorial, with what is done.  Enter on
one opens it where you stopped.  (l2 learn starts lev like this.)

An exercise has two windows.  One has the page's text and your task.  The
other one is your file: a program with something missing or wrong, and below
it the tests that say what is asked.  Change the program.  Nothing needs to be
started or written: the tests run after each pause in typing, and beside each
stands whether it passed, or what was expected and what came instead.  When
all are green, Esc and Enter open the next one.

gh shows a hint, again a better one, and at last a solution.  :learn reset
puts the file back as it was, ]e goes on without solving it (it stays open in
the list as skipped), :learn page shows the whole tutorial, :learn try opens a
file to try things out in.

The projects are at the end of the list.  A project is one program that you
build in steps.  Each step goes on with the program you wrote in the step
before.  When you skipped that one, or would rather have the page's program,
:learn take puts it into the file.

Your files and what is done are in ~/.local/share/l2-learn.

KEYS AND COMMANDS
" strbuf_append
    KM_NORMAL "gh" help-keys-of
    KM_NORMAL "]e" help-keys-of
    KM_NORMAL "[e" help-keys-of
    "learn" help-cmds-of
end
