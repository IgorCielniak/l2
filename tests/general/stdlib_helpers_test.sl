import stdlib.sl
import math.sl
import str.sl
import fs.sl
import process.sl
import json.sl
import net.sl

# The stdlib words that were once private helpers of other modules: byte
# order, cell swaps, byte searches, rounding and comparing, hex digits,
# lines, glob patterns, the PATH lookup, pipes, signal names, JSON strings
# and whole socket reads and writes.

[* | n:any] -> [*]
word p puti 32 putc end

[*, addr:ptr | len:int] -> [*]
word show 34 putc write_buf 34 putc 32 putc end

[*, addr:ptr | len:int] -> [*]
word show_lines
    lines let sl in
        sl strlist_len p
        sl strlist_len for
            sl dup strlist_len r@ - strlist_get show
        end
        sl strlist_free
        cr
    end
end

word main
    # byte order and cells
    16 alloc let b in
        b 0x1234 be16! b u8@ p b 1 + u8@ p b be16@ p
        b 0x01020304 be32! b be32@ p b u8@ p
        b 0x0102030405060708 be64! b be64@ p b 7 + u8@ p cr
        b 11 ! b 8 + 22 ! b dup 8 + cells_swap b @ p b 8 + @ p cr
        b 16 free
    end

    # byte searches
    "a/b/c" '/' index_of_byte p "a/b/c" '/' last_index_of_byte p
    "abc" '/' last_index_of_byte p "" '/' last_index_of_byte p
    "/" '/' last_index_of_byte p "abc" 256 last_index_of_byte p cr

    # rounding and comparing
    13 8 align_up p 16 8 align_up p 0 8 align_up p 13 8 align_down p
    7 2 div_ceil p 8 2 div_ceil p 0 3 div_ceil p cr
    -7 2 floordiv p 7 2 floordiv p 7 -2 floordiv p -7 -2 floordiv p -8 2 floordiv p cr
    -7 2 floormod p 7 2 floormod p 7 -2 floormod p -7 -2 floormod p -8 2 floormod p cr
    3 5 cmp p 5 5 cmp p 6 5 cmp p -9 9 cmp p cr

    # hex digits
    '7' hex_digit_value p 'F' hex_digit_value p 'a' hex_digit_value p
    'g' hex_digit_value p '/' hex_digit_value p
    0 hex_char putc 9 hex_char putc 10 hex_char putc 15 hex_char putc cr

    # lines
    "" show_lines "a" show_lines "a\n" show_lines "a\nb" show_lines
    "\n" show_lines "a\n\nb\n" show_lines
    # a carriage return stays in its line
    "x\r\ny" lines dup 0 strlist_get nip p dup 1 strlist_get nip p strlist_free cr

    # glob patterns
    "main.sl" "*.sl" glob_match? p "main.sl" "*.c" glob_match? p
    "abc" "a?c" glob_match? p "ac" "a?c" glob_match? p
    "b1" "[a-c][0-9]" glob_match? p "d1" "[!a-c]?" glob_match? p "d1" "[^a-c]?" glob_match? p "b1" "[^a-c]?" glob_match? p
    "" "*" glob_match? p "x" "" glob_match? p "a*b" "a[*]b" glob_match? p cr

    # the PATH lookup
    "sh" which if path_base show 1 p else 2drop 0 p end
    "/bin/sh" which p show
    "/nonexistent/sh" which p 2drop
    "no-such-program-here" which p p p
    "" which p p p cr

    # pipes and reading to the end
    open_pipe ignore let r w in
        r 0 > p w 0 > p
        w "through a pipe\nand back\n" write_all p
        w close ignore
        r fd_read_all p 2dup show_lines str_free
        r close ignore
    end
    -1 fd_read_all p dup p str_free cr

    # signal names
    15 signal_name show 9 signal_name show 31 signal_name show
    0 signal_name show 99 signal_name show cr
    "SIGTERM" signal_number puti space "kill" signal_number puti space "9" signal_number puti space
    "99" signal_number puti space "SIG" signal_number puti space "" signal_number puti cr

    # a crash's report
    "error: segmentation fault in word get at a.sl:4: reading address 8 (a null pointer?)\n  called from main at a.sl:9\n" crash_brief puts
    "error: data stack overflow in word f at a.sl:1 (a recursion without an end?)\n" crash_brief puts
    "division by zero in word at:it (3 times)" crash_brief puts
    "error: bus error: executing address 0" crash_brief puts
    "error: data stack underflow in word: add3\n" crash_brief puts
    "error: disk full at 3: no space\nmore" crash_brief puts
    "" crash_brief puts

    # JSON strings
    64 strbuf_new "say \"hi\"\n\tbye\\" json_emit_string
    32 strbuf_append_char "" json_emit_string
    dup strbuf_str puts strbuf_free

    # whole socket reads and writes, over a socket pair
    0 let buf_ in
        SOCK_STREAM SOCK_CLOEXEC bor socketpair ignore
        let a b in
            16 alloc buf_!
            a "0123456789" sock_send_all p
            b buf_ 4 1000 sock_recv_exact ignore p buf_ 4 show
            b buf_ 6 -1 sock_recv_exact ignore p buf_ 6 show
            b buf_ 4 50 sock_recv_exact nip p
            a "xy" sock_send_all p a close ignore
            b buf_ 4 1000 sock_recv_exact ignore p buf_ 2 show
            b close p
            buf_ 16 free
        end
        cr
    end

    # open_file, seek and close on a file of the test's own
    "/proc/self/exe" O_RDONLY O_CLOEXEC bor 0 open_file ignore
    let fd in
        fd 0 > p
        fd 1 SEEK_SET seek ignore p
        fd 0 SEEK_CUR seek ignore p
        fd close p
    end
    "/no/such/file" O_RDONLY 0 open_file nip p
    cr
    0
end
