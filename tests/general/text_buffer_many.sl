# text.sl with thousands of pieces, marks and changes: what its words give after
# random edits, sweeps over the text, undo to any change and back, as one number
# for each part of the run.

import stdlib.sl
import str.sl
import strbuf.sl
import dyn_arr.sl
import regex.sl
import lang/gvars.sl
import text.sl

global seed
global sum
global T:ptr
global MARKS:List(any)

[* | n:int] -> [* | r:int]
word rnd
    seed@ 6364136223846793005 * 1442695040888963407 + dup seed! 33 shr swap u%
end
wrapping

[* | x:int] -> [*]
word note sum@ bxor 1099511628211 * dup 29 shr bxor sum! end
wrapping

[* | s:str] -> [*]
word note-text let s:str in s.len note s.len for i in s.ptr i + u8@ note end s str_free end end

[* | what:str] -> [*]
word show write_buf " " write_buf sum@ puti cr end

# What is asked at a random place.
[*] -> [*]
word look
    T@ tb_len 2 + rnd 1 - let at in
        T@ at tb_byte note
        T@ at tb_line_of let line in
            line note
            T@ line tb_line_start note
            T@ line tb_line_end note
            T@ line tb_line note-text
        end
        T@ at 300 rnd tb_slice note-text
        T@ at "b\na" tb_find note
        T@ tb_line_count 3 + rnd 1 - let line in T@ line tb_line_start note T@ line tb_line_end note end
    end
end

[*] -> [* | s:str]
word some-text
    12 strbuf_new
    1 9 rnd + for 5 rnd dup 4 == if drop 10 else 'a' + end strbuf_append_char end
    strbuf_detach
end

[*] -> [*]
word change
    T@ tb_len 1 + rnd some-text let at s:str in
        4 rnd match
            [0] => T@ at 30 rnd 1 + tb_delete
            [1] => T@ at 5 rnd s tb_replace
            # (typing, one byte after the other)
            [2] => s.len for i in T@ at i + s.ptr i + 1 tb_insert end
            [_] => T@ at s tb_insert
        end
        s str_free
    end
end

# The marks' places; some are freed, others made.
[*] -> [*]
word marks
    MARKS@ da_len for i in MARKS@ i da_get tb_mark_pos note end
    20 for
        MARKS@ da_len if
            MARKS@ dup da_len rnd da_swap_remove let m in drop T@ m tb_mark_free end
        end
    end
    23 for MARKS@ T@ T@ tb_len 1 + rnd 2 rnd tb_mark_new da_push MARKS! end
end

[*] -> [*]
word run
    16 da_new MARKS!
    150 for marks end
    3000 for i in
        change
        i 7 % 0 == if look end
        i 40 % 0 == if marks end
        i 90 % 0 == if T@ tb_group_begin 40 rnd for change end T@ tb_group_end end
        i 50 % 0 == if 30 rnd for T@ tb_undo drop end 10 rnd for T@ tb_redo drop end end
    end
    "edits" show
    # an edit at every twentieth byte, from the start and from the end
    T@ tb_len 20 / let n in
        n for i in T@ i 20 * "\n" tb_insert end
        n for i in T@ n i - 20 * 2 "xy" tb_replace end
        50 for look end
        "sweeps" show
        n for T@ tb_undo note end
    end
    T@ tb_text note-text
    "undone" show
    # to any change, and the ones before and after it
    T@ tb_undo_seq let last in
        60 for
            T@ last 1 + rnd tb_undo_goto note look
            3 for T@ 2 rnd 2 * 1 - tb_undo_step note look end
            T@ tb_undo_join note
            T@ tb_branches note
        end
    end
    T@ tb_undo_leaves let leaves in
        leaves da_len 3 / for i in leaves i 3 * da_get note leaves i 3 * 1 + da_get note end
        leaves da_free
    end
    "the tree" show
    marks
    # all of it gone, and back
    T@ 0 T@ tb_len tb_delete look
    T@ tb_undo drop look
    T@ tb_text note-text
    "[ab]+\n\n+b" 0 regex_compile let re in
        40 for T@ T@ tb_len 1 + rnd re tb_regex_find note note end
        re regex_free
    end
    "gone and back" show
    MARKS@ da_free
end

word main
    3 for i in
        i 17 + seed!
        i match [0] => "" str_copy [1] => "one line\n" str_copy [_] =>
            16 strbuf_new 9000 for some-text let s:str in s strbuf_append s str_free end end strbuf_detach
        end
        let s:str in s tb_from T! s str_free end
        run
        T@ tb_free
    end
    0
end
