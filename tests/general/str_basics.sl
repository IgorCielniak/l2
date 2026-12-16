import stdlib.sl
import str.sl

#put_fields_rev [* | sl] -> [*]
# Prints the list's strings last first, a line each, and frees the list.
word put_fields_rev
    dup strlist_len for dup r@ 1 - strlist_get puts end strlist_free
end

word main
    "ggggggggh" "ggggggggh"
    streq
    puti cr

    "ggggggggh" "ggggggggd"
    streq
    puti cr

    # strcmp orders like C: negative, zero or positive.
    "abc" "abc" strcmp puti cr
    "abc" "abd" strcmp 0 < puti cr
    "abd" "abc" strcmp 0 > puti cr
    "ab" "abc" strcmp 0 < puti cr
    "abc" "ab" strcmp 0 > puti cr
    "" "" strcmp puti cr
    "é" "a" strcmp 0 > puti cr

    "hello world hello world hello " "world hello world hello world"
    str_cat
    2dup
    puts
    str_free

    "hello world hello" "world" split put_fields_rev
    "hello world hello world" "world" split put_fields_rev
    "hello world hello world hello" "l" split put_fields_rev

    # Empty fields are kept; fields are printed last first.
    "a,,b," "," split dup strlist_len puti cr
    dup strlist_len for dup r@ 1 - strlist_get 124 putc write_buf 124 putc cr end
    strlist_free
    "nosep" "," split dup strlist_len puti cr dup 0 strlist_get puts strlist_free
    "" "," split dup strlist_len puti cr dup 0 strlist_get 124 putc write_buf 124 putc cr strlist_free

    "    f    " 2dup 2dup
    124 putc ltrim write_buf 124 putc cr
    124 putc rtrim write_buf 124 putc cr
    124 putc trim  write_buf 124 putc cr
end
