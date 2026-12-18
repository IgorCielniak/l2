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

#edits [* | edits] -> [*]
# Prints the number of edits and each one as KIND:INDEX (= kept, - removed,
# + added), then whether any line changed.
word edits
    with e in
        e @ diff_len puti 58 putc
        0 while dup e @ diff_len < do
            32 putc
            e @ over diff_kind
            dup DIFF_SAME == if 61 else dup DIFF_DEL == if 45 else 43 end end putc drop
            e @ over diff_index puti
            1 +
        end
        drop
        "  changed " write_buf e @ diff_changed? puti cr
    end
end

#case [*, a_addr, a_len, b_addr | b_len] -> [*]
# The edits between the lines of two texts.
word case
    lines -rot lines swap
    with a b in
        a @ b @ diff_lines dup edits diff_free
        a @ strlist_free b @ strlist_free
    end
end

#written [*, a_addr, a_len, b_addr, b_len | context] -> [*]
# diff_write of two texts with the context, after a line already in the
# buffer.
word written
    with aa an ba bn ctx in
        aa @ an @ lines ba @ bn @ lines
        with a b in
            a @ b @ diff_lines
            with e in
                16 strbuf_new "(start)\n" strbuf_append
                a @ b @ e @ ctx @ diff_write
                dup strbuf_str write_buf strbuf_free
                "--" puts
                e @ diff_free
            end
            a @ strlist_free b @ strlist_free
        end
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
    # the same lines: only the kept ones, each written
    "a\nb\n" "a\nb\n" -1 written
    0
end
