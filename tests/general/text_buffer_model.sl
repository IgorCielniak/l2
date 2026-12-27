# text.sl against a plain string: random insertions and deletions (one
# group of three in each ten), with the text, the lines and two marks
# checked after each; a listener rebuilding the text from the changes;
# then every change undone, and redone, through the texts recorded.

import stdlib.sl
import str.sl
import strbuf.sl
import dyn_arr.sl
import gvars.sl
import rand.sl
import libs/text.sl

global rng
global model
global model_n
global copy             # the text the listener rebuilds
global copy_n
global fails
global m0               # marks: gravity 0 and 1, and where they should be
global m1
global m0_pos
global m1_pos

#rnd [* | n] -> [* | x]
word rnd rng @ swap rng_below end

#fail [*, addr | len] -> [*]
word fail "fail: " write_buf puts 1 fails+! end

#splice [*, addr, len, pos, del, ins | ins_len] -> [*, addr | len]
# The string with del bytes at pos replaced (a new one; the old freed).
word splice
    let a n pos del ia il in
        a pos ia il str_cat
        2dup a pos del + + n pos - del - str_cat
        2swap str_free
        a n str_free
    end
end

#mark_move [*, mp, pos, del, ins | gravity] -> [* | mp]
word mark_move
    let mp pos del ins g in
        mp pos < if mp ret end
        mp pos del + > if mp ins + del - ret end
        mp pos del + == del 0 > and if mp ins + del - ret end
        pos g if ins + end
    end
end

#on_change [*, pos, del, ins_addr | ins_len] -> [*]
# The listener: the same change to the copy.
word on_change
    let pos del ia il in
        copy @ copy_n @ pos del ia il splice copy_n! copy!
    end
end

#random_text [*] -> [*, addr | len]
# 1 to 6 bytes of a, b, c and newlines, as a new string.
word random_text
    8 strbuf_new
    6 rnd 1 + for
        4 rnd dup 3 == if drop 10 else 97 + end strbuf_append_char
    end
    strbuf_detach
end

#edit [* | tb] -> [*]
# One random change, to the buffer and the model.
word edit
    let tb in
        model_n @ 1 + rnd
        2 rnd 0 == model_n @ 0 > and if
            model_n @ over - 1 + 5 min rnd 1 + "" str_copy
        else
            0 random_text
        end
        with pos del ia il in
            del @ model_n @ pos @ - min del swap !
            tb pos @ del @ ia @ il @ tb_replace
            model @ model_n @ pos @ del @ ia @ il @ splice model_n! model!
            m0_pos m0_pos @ pos @ del @ il @ 0 mark_move !
            m1_pos m1_pos @ pos @ del @ il @ 1 mark_move !
            ia @ il @ str_free
        end
    end
end

#check [* | tb] -> [*]
# The buffer against the model.
word check
    let tb in
        tb tb_text
        let t tn in
            t tn model @ model_n @ streq not if "text" fail end
            t tn str_free
        end
        # (a part from every position, past the end too)
        model_n @ 1 + upto
            let from in
                from 7 * 13 %
                let len in
                    tb from len tb_slice
                    let t tn in
                        t tn model @ from + model_n @ from - len min streq not if "slice" fail end
                        t tn + u8@ 0 != if "a slice's end" fail end
                        t tn str_free
                    end
                end
            end
        end
        copy @ copy_n @ model @ model_n @ streq not if "listener's text" fail end
        tb tb_len model_n @ != if "length" fail end
        model @ model_n @ 10 count_byte 1 + tb tb_line_count != if "line count" fail end
        # each line's start, and the line of each position
        0 0 with line at in
            tb 0 tb_line_start 0 != if "line 0" fail end
            model_n @ upto
                let i in
                    tb i tb_line_of line @ != if "line of" fail end
                    model @ i + u8@ 10 == if
                        line line @ 1 + !
                        tb line @ tb_line_start i 1 + != if "line start" fail end
                    end
                end
            end
        end
        m0 @ tb_mark_pos m0_pos @ != if "left mark" fail end
        m1 @ tb_mark_pos m1_pos @ != if "right mark" fail end
    end
end

#remember [*, addr | len] -> [*]
# Adds the text to the ones recorded.
global texts
word remember
    let a n in texts @ a da_push n da_push texts! end
end

word main
    RNG_SIZE alloc 7 xs64_init rng!
    "ab\ncd\n" tb_from
    "ab\ncd\n" str_copy model_n! model!
    "ab\ncd\n" str_copy copy_n! copy!
    16 da_new texts!
    let tb in
        tb &on_change quot tb_listen
        tb 3 0 tb_mark_new m0! 3 m0_pos!
        tb 3 1 tb_mark_new m1! 3 m1_pos!
        # (the texts after each undoable change, the first the original)
        model @ model_n @ str_copy remember
        300 for
            r@ 10 % 0 == if
                tb tb_group_begin
                tb edit tb edit tb edit
                tb tb_group_end
            else
                tb edit
            end
            tb check
            model @ model_n @ str_copy remember
        end
        "changes: " write_buf texts @ da_len 2 / 1 - puti cr
        # all undone, the text checked after each
        texts @ da_len 2 / 1 - for
            tb tb_undo not if "undo" fail end
            r@ 1 - 2 * tb tb_text
            let k t tn in
                texts @ k da_get texts @ k 1 + da_get
                t tn streq not if "undone text" fail end
                t tn str_free
            end
        end
        tb tb_undo if "undo past the root" fail end
        tb tb_modified? if "modified at the root" fail end
        # and redone
        texts @ da_len 2 / 1 - for
            tb tb_redo not if "redo" fail end
        end
        tb tb_redo if "redo past the end" fail end
        tb tb_text model @ model_n @ streq not if "redone text" fail end
        copy @ copy_n @ model @ model_n @ streq not if "listener after undo and redo" fail end
        tb tb_modified? not if "not modified" fail end
        # an empty group leaves no change to undo
        tb tb_group_begin tb tb_group_end
        tb tb_branches 0 != if "empty group" fail end
        # a new change after an undo makes a branch
        tb tb_undo drop
        tb 0 "x" tb_insert
        tb tb_undo drop
        tb tb_branches puti cr
        texts @ da_len 2 / upto
            texts @ over 2 * da_get texts @ rot 2 * 1 + da_get str_free
        end
        texts @ da_free
        tb tb_free
    end
    model @ model_n @ str_free copy @ copy_n @ str_free
    rng @ RNG_SIZE free
    "failures: " write_buf fails @ puti cr
    0
end
