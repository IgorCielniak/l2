import stdlib.sl
import libs/text.sl

# text.sl's undo tree walked in the order the changes were made, across
# branches (vi's g- and g+, :earlier, :later, :undolist).

#show [* | tb] -> [*]
# The text and the number of the change it is at, relative to the first.
word show
    dup tb_text 2dup write_buf str_free
    32 putc tb_undo_seq base @ - puti cr
end

global base

word main
    "" tb_from
    let tb in
        tb tb_undo_seq base!
        tb 0 "a" tb_insert         # 1: a
        tb 1 "b" tb_insert         # 2: ab
        tb tb_undo drop            # back to a
        tb 1 "c" tb_insert         # 3: ac (another branch)
        tb show
        # (g-: the change before, on the other branch)
        tb -1 tb_undo_step puti cr tb show
        tb -1 tb_undo_step drop tb show
        tb -1 tb_undo_step drop tb show
        tb -1 tb_undo_step puti cr
        # (g+ back up through both branches)
        tb 1 tb_undo_step drop tb show
        tb 1 tb_undo_step drop tb show
        tb 1 tb_undo_step drop tb show
        tb 1 tb_undo_step puti cr
        # (straight to a change by its number, and to the start)
        tb base @ 2 + tb_undo_goto drop tb show
        tb base @ tb_undo_goto drop tb show
        tb base @ 99 + tb_undo_goto puti cr
        # (the leaves: the last change of each branch, oldest first)
        tb tb_undo_leaves
        let ls in
            ls da_len 3 / for j in
                j 3 * dup ls swap da_get base @ - puti 32 putc ls swap 1 + da_get puti cr
            end
            ls da_free
        end
        tb base @ 3 + tb_undo_time 0 > puti cr
        # (undone, a group with no change, redone: the branch it was on)
        tb base @ 2 + tb_undo_goto drop tb tb_undo drop
        tb tb_group_begin tb tb_group_end
        tb tb_redo drop tb show
        tb tb_free
    end
    # (two changes joined: undone and redone as one, with the last one's number)
    "a" tb_from
    let tb in
        tb tb_undo_join puti cr
        tb 1 "b" tb_insert tb tb_undo_join puti cr
        tb 2 "c" tb_insert tb tb_undo_seq
        let k in tb tb_undo_join puti cr tb tb_undo_seq k == puti cr end
        tb 3 "d" tb_insert tb tb_undo_join puti cr
        tb tb_undo drop tb show tb tb_redo drop tb show
        # (one more after it, undone alone)
        tb 0 "x" tb_insert tb tb_undo drop tb show
        # (another branch from the one before: not joined)
        tb 0 "y" tb_insert tb tb_undo_join puti cr tb show
        tb tb_free
    end
    0
end
