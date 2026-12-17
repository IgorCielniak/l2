# diff.sl: unified diffs of lines (changes, a missing final newline, an empty side, context and hunks).
import stdlib.sl
import diff.sl
word t 2 diff_text 2dup write_buf 45 putc 45 putc cr str_free end
word main
  "a\nb\nc\n" "a\nc\nd\n" t
  "same\n" "same" t
  "" "x\ny\n" t
  "1\n2\n3\n4\n5\n6\n7\n8\n9\n10\n" "1\n2\n3\n4\nX\n6\n7\n8\n9\n10\n" t
  "1\n2\n3\n4\n5\n6\n7\n8\n9\n10\n" "0\n1\n2\n3\n4\n5\n6\n7\n8\n9\n10\n11\n" t
  "a\nb\nc\nd\ne\n" "e\nd\nc\nb\na\n" t
  0
end
