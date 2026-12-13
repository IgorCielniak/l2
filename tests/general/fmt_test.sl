import stdlib.sl
import fmt.sl

# printf-style formatting: every conversion, flags, widths (also from the
# arguments), string precision, unknown letters, the argument count of a
# format, and each destination (stdout, a descriptor, a new string, a
# strbuf, a bufio writer).  The stack depth is checked after each call.

word main
    depth
    "plain text, no placeholders\n" printf
    42 -42 42 "%d %i %u\n" printf
    255 255 8 5 "%x %X %o %b\n" printf
    65 "abc" "%c %s %%\n" printf
    -9223372036854775807 1 - "%d\n" printf
    -1 -1 -1 "%u %x %o\n" printf
    0 0 0 0 "%d %x %b %u\n" printf

    # widths and flags
    7 -7 7 "[%5d] [%5d] [%-5d]\n" printf
    7 -7 7 "[%05d] [%05d] [%-05d]\n" printf
    7 -7 0 "[%+d] [%+d] [% d]\n" printf
    255 255 5 0 "[%#x] [%#X] [%#b] [%#x]\n" printf
    255 "[%#010x]\n" printf
    4096 "%p\n" printf
    "ab" "ab" "abcdef" "[%5s] [%-5s] [%.3s]\n" printf
    "abcdef" "[%10.2s]\n" printf
    120 120 "[%3c] [%-3c]\n" printf
    6 42 -6 42 "[%*d] [%*d]\n" printf
    2 "abcdef" "[%.*s]\n" printf
    -9223372036854775808 5 "[%*d]\n" printf       # a width that negated stays below 0: none
    1 2 3 "%ld %lld %zu\n" printf

    # unknown letters and a trailing % are copied
    5 "%q %d 100%" printf cr

    # cells per format
    "" fmt_cells puti cr
    "%d %s %%" fmt_cells puti cr
    "%*d %.*s %c" fmt_cells puti cr

    # a new string
    "id" 7 "[%-4s|%3d]" sprintf 2dup puts str_free
    "" sprintf dup puti cr str_free

    # appending to a strbuf, chained
    16 strbuf_new
    1 "one=%d" strbuf_printf
    "two" ", two=%s" strbuf_printf
    3 4 ", %d+%d" strbuf_printf
    dup strbuf_str puts
    strbuf_free

    # a descriptor, and a bufio writer
    1 "x" 9 "dprintf %s %d\n" dprintf
    1 2 "to fd 1: %d\n" dprintf
    1 64 bw_new
    10 20 "bw %d %d\n" bw_printf
    "s" "bw %s\n" bw_printf
    bw_free

    depth swap - 1 - puti cr
    0
end
