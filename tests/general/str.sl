import stdlib.sl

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
    strconcat
    2dup
    puts
    free

    "hello world hello" "world" splitby
    for puts end
    "hello world hello world" "world" splitby
    for puts end
    "hello world hello world hello" "l" splitby
    for puts end

    # Empty fields are kept; fields are printed last first.
    "a,,b," "," splitby dup puti cr
    for 124 putc write_buf 124 putc cr end
    "nosep" "," splitby puti cr puts
    "" "," splitby puti cr 124 putc write_buf 124 putc cr

    "    f    " 2dup 2dup
    124 putc ltrim write_buf 124 putc cr
    124 putc rtrim write_buf 124 putc cr
    124 putc trim  write_buf 124 putc cr
end
