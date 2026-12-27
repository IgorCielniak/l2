# diff.sl's words under diff_text, which no other test calls: diff_lines
# (the edits of a shortest script: lines kept, removed and added, each
# with its line's index in a or in b), diff_len, diff_kind, diff_index,
# diff_changed? (0 for lists with the same lines, empty ones too),
# diff_write (with every kept line, with none kept, with one line of
# context, after text the buffer held already) and diff_free.
import stdlib.sl
import str.sl
import strbuf.sl
import diff.sl

# Prints the number of edits and each one as KIND:INDEX (= kept, - removed,
# + added), then whether any line changed.
[* | edits:ptr] -> [*]
word edits
    let e in
        e diff_len puti 58 putc
        0 while dup e diff_len < do
            32 putc
            e over diff_kind
            dup DIFF_SAME == if 61 elif dup DIFF_DEL == if 45 else 43 end putc drop
            e over diff_index puti
            1 +
        end
        drop
        "  changed " write_buf e diff_changed? puti cr
    end
end

# The edits between the lines of two texts.
[*, a_addr:ptr, a_len:int, b_addr:ptr | b_len:int] -> [*]
word case
    lines -rot lines swap
    let a b in
        a b diff_lines dup edits diff_free
        a strlist_free b strlist_free
    end
end

# diff_write of two texts with the context, after a line already in the
# buffer.
[*, a_addr:ptr, a_len:int, b_addr:ptr, b_len:int | context:int] -> [*]
word written
    let aa an ba bn ctx in
        aa an lines ba bn lines
        let a b in
            a b diff_lines
            let e in
                16 strbuf_new "(start)\n" strbuf_append
                a b e ctx diff_write
                dup strbuf_str write_buf strbuf_free
                "--" puts
                e diff_free
            end
            a strlist_free b strlist_free
        end
    end
end

# The numbers below n as lines: with step 0 as they are; with step 1 each
# with from before it; else line step left out, line from doubled and the
# next one changed.
[*, n:int, step:int | from:int] -> [*, addr:ptr | len:int]
word numbered
    let n step from in
        4096 strbuf_new
        n for i in
            step 1 > i step == and not if
                step 1 == if from strbuf_append_int 32 strbuf_append_char end
                i strbuf_append_int
                step 1 > if
                    i from == if 10 strbuf_append_char i strbuf_append_int end
                    i from 1 + == if 120 strbuf_append_char end
                end
                10 strbuf_append_char
            end
        end
        strbuf_detach
    end
end

# How many edits there are between two texts, and the first eight that are
# no kept lines.
[*, a_addr:ptr, a_len:int, b_addr:ptr | b_len:int] -> [*]
word changes
    lines -rot lines swap
    let a b in
        a b diff_lines 0
        let e k in
            e diff_len puti 58 putc
            e diff_len for i in
                e i diff_kind DIFF_SAME != if
                    1 k+!
                    k 8 <= if 32 putc e i diff_kind DIFF_DEL == if 45 else 43 end putc e i diff_index puti end
                end
            end
            " of " write_buf k puti cr
            e diff_free
        end
        a strlist_free b strlist_free
    end
end

word main
    "a\nb\nc\n" "a\nc\nd\n" case
    "a\nb\n" "a\nb\n" case
    "" "" case
    "" "x\ny\n" case
    "x\ny\n" "" case
    # one line in common: 4 removed, 4 added, 1 kept
    "a\nb\nc\nd\ne\n" "e\nd\nc\nb\na\n" case
    # the common start and end kept, the middle replaced
    "p\nq\n1\n2\nr\ns\n" "p\nq\n3\nr\ns\n" case
    "1\n2\n3\n4\n5\n6\n7\n8\n" "1\n2\n3\nX\n5\n6\n7\n8\n" -1 written
    "1\n2\n3\n4\n5\n6\n7\n8\n" "1\n2\n3\nX\n5\n6\n7\n8\n" 0 written
    "1\n2\n3\n4\n5\n6\n7\n8\n" "1\n2\n3\nX\n5\n6\n7\n8\n" 1 written
    # a context whose double is no number: all lines
    "1\n2\n" "1\nX\n" 1 62 shl written
    # the same lines: only the kept ones, each written
    "a\nb\n" "a\nb\n" -1 written
    # long texts with a few lines changed far apart: only those
    10000 0 0 numbered 10000 7 9000 numbered changes
    # nothing the same in more than 1024 lines of texts too long for the
    # table: all of one removed, all of the other added
    5000 1 0 numbered 5000 1 1 numbered changes
    0
end
