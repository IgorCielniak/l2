# diff - the differences between two lists of lines
#
#   "a\nb\nc\n" lines  "a\nc\nd\n" lines
#   2dup diff_lines                       # a b edits
#   64 strbuf_new 3 pick 3 pick 3 pick 3 diff_write ...
#   #   a
#   # - b
#   #   c
#   # + d
#   diff_free strlist_free strlist_free
#
# diff_lines finds a shortest list of edits (lines kept, removed from a,
# added from b) turning a into b, by the longest common subsequence of the
# lines between their common start and end (when that middle part is
# larger than 4096 x 4096 lines, its lines are all removed and then all
# added: still right, not shortest).  The edits are a dynamic array of
# pairs: the kind (DIFF_SAME, DIFF_DEL, DIFF_ADD) and the line's index
# (in a for DIFF_SAME and DIFF_DEL, in b for DIFF_ADD).

import stdlib.sl
import strbuf.sl
import str.sl
import dyn_arr.sl
import arr.sl

const DIFF_SAME 0
const DIFF_DEL 1
const DIFF_ADD 2

#diff_len [* | edits] -> [* | n]
# The number of edits.
word diff_len da_len 2 / end

#diff_kind [*, edits | i] -> [* | kind]
word diff_kind 2 * da_get end

#diff_index [*, edits | i] -> [* | line]
word diff_index 2 * 1 + da_get end

#diff_free [* | edits] -> [*]
word diff_free da_free end

#diff_changed? [* | edits] -> [* | flag]
# 1 when an edit removes or adds a line.
word diff_changed?
    0 swap dup diff_len upto
        over swap diff_kind DIFF_SAME != rot or swap
    end
    drop
end

#__diff_push [*, edits, kind | line] -> [* | edits]
word __diff_push >r da_push r> da_push end

#__diff_eq? [*, a, i, b | j] -> [* | flag]
# Whether line i of a and line j of b are the same.
word __diff_eq? >r >r strlist_get r> r> strlist_get streq end

#diff_lines [*, a | b] -> [* | edits]
# The edits turning the string list a into the string list b (free them
# with diff_free).
word diff_lines
    with a b in
        a @ strlist_len b @ strlist_len 0
        # the common start
        while dup 3 pick < over 3 pick < and if
            a @ over b @ 3 pick __diff_eq?
        else 0 end do 1 + end
        with n m lo in
            # the common end
            n @ m @ 0
            while dup lo @ + 3 pick < over lo @ + 3 pick < and if
                a @ 3 pick 2 pick - 1 - b @ 4 pick 4 pick - 1 - __diff_eq?
            else 0 end do 1 + end
            nip nip
            with hi in
                n @ hi @ - lo @ - m @ hi @ - lo @ -
                with rn rm in
                    16 da_new
                    lo @ upto DIFF_SAME swap __diff_push end
                    rn @ 4096 > rm @ 4096 > or if
                        rn @ upto lo @ + DIFF_DEL swap __diff_push end
                        rm @ upto lo @ + DIFF_ADD swap __diff_push end
                    else
                        a @ b @ lo @ rn @ rm @ __diff_lcs
                    end
                    hi @ upto n @ hi @ - + DIFF_SAME swap __diff_push end
                end
            end
        end
    end
end

#__diff_lcs [*, edits, a, b, lo, rn | rm] -> [* | edits]
# Appends the edits of lines lo .. lo + rn of a against lo .. lo + rm of
# b, by the table of the longest common runs of their ends.
word __diff_lcs
    with edits a b lo rn rm in
        rn @ 1 + rm @ 1 + * cells alloc
        with t in
            # t[i][j]: the longest common subsequence of a[i..] and b[j..]
            rn @ 1 + for
                r@ 1 -
                rm @ 1 + for
                    r@ 1 -
                    over rn @ == over rm @ == or if
                        0
                    else
                        a @ 2 pick lo @ + b @ 3 pick lo @ + __diff_eq? if
                            t @ 2 pick 1 + rm @ 1 + * 2 pick 1 + + cell@ 1 +
                        else
                            t @ 2 pick 1 + rm @ 1 + * 2 pick + cell@
                            t @ 3 pick rm @ 1 + * 3 pick 1 + + cell@ max
                        end
                    end
                    t @ 3 pick rm @ 1 + * 3 pick + rot cell!
                    drop
                end
                drop
            end
            # walk it from the start
            0 0
            while over rn @ < over rm @ < or do
                over rn @ < over rm @ < and if
                    a @ 2 pick lo @ + b @ 3 pick lo @ + __diff_eq?
                else 0 end
                if
                    edits @ DIFF_SAME 3 pick lo @ + __diff_push edits swap !
                    1 + swap 1 + swap
                else
                    over rn @ < if
                        dup rm @ == if 1 else
                            t @ 2 pick 1 + rm @ 1 + * 2 pick + cell@
                            t @ 3 pick rm @ 1 + * 3 pick 1 + + cell@ >=
                        end
                    else 0 end
                    if
                        edits @ DIFF_DEL 3 pick lo @ + __diff_push edits swap !
                        swap 1 + swap
                    else
                        edits @ DIFF_ADD 2 pick lo @ + __diff_push edits swap !
                        1 +
                    end
                end
            end
            2drop
            t @ rn @ 1 + rm @ 1 + * cells free
            edits @
        end
    end
end

#__diff_line [*, sb, mark, sl | i] -> [* | sb]
# Appends "MARK line\n" (the mark one byte: space, - or +, then a space).
word __diff_line
    with sb mark sl i in
        sb @ mark @ strbuf_append_char 32 strbuf_append_char
        sl @ i @ strlist_get strbuf_append 10 strbuf_append_char
    end
end

#__diff_edit [*, sb, a, b, edits | i] -> [* | sb]
# Appends edit i's line.
word __diff_edit
    with sb a b edits i in
        edits @ i @ diff_kind edits @ i @ diff_index
        with k l in
            k @ DIFF_SAME == if sb @ 32 a @ l @ __diff_line ret end
            k @ DIFF_DEL == if sb @ 45 a @ l @ __diff_line ret end
            sb @ 43 b @ l @ __diff_line
        end
    end
end

#diff_write [*, sb, a, b, edits | context] -> [* | sb]
# Appends the edits as lines: "  " before a kept line, "- " before a
# removed one, "+ " before an added one; a run of kept lines longer than
# twice context keeps only context lines next to the changes, "...\n" in
# place of the rest (a negative context keeps them all).
word diff_write
    with sb a b edits ctx in
        edits @ diff_len 0
        with total i in
            while i @ total @ < do
                edits @ i @ diff_kind DIFF_SAME == ctx @ 0 >= and if
                    i @ dup
                    while dup total @ < if edits @ over diff_kind DIFF_SAME == else 0 end do 1 + end
                    with start stop in
                        stop @ start @ - ctx @ 2 * > if
                            start @ 0 != if
                                ctx @ upto start @ + sb @ a @ b @ edits @ 4 pick __diff_edit drop drop end
                            end
                            sb @ "...\n" strbuf_append drop
                            stop @ total @ != if
                                ctx @ upto stop @ ctx @ - + sb @ a @ b @ edits @ 4 pick __diff_edit drop drop end
                            end
                        else
                            stop @ start @ - upto start @ + sb @ a @ b @ edits @ 4 pick __diff_edit drop drop end
                        end
                        i stop @ !
                    end
                else
                    sb @ a @ b @ edits @ i @ __diff_edit drop
                    i 1 +!
                end
            end
        end
        sb @
    end
end

#diff_text [*, a_addr, a_len, b_addr, b_len | context] -> [*, addr | len]
# The line diff of two texts (diff_write with that context), as a new
# string (free it with str_free); "" when their lines are the same.
word diff_text
    with aa an ba bn ctx in
        aa @ an @ lines ba @ bn @ lines
        with a b in
            a @ b @ diff_lines
            dup diff_changed? if
                64 strbuf_new a @ b @ 3 pick ctx @ diff_write strbuf_detach
            else
                0 strbuf_new strbuf_detach
            end
            rot diff_free
            a @ strlist_free b @ strlist_free
        end
    end
end
