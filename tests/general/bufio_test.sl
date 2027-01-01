import stdlib.sl
import bufio.sl

# Buffered writer: strings, numbers of the whole int range, characters,
# pieces larger than the buffer, automatic flushing, the static stdout
# writer and a failing descriptor.  Buffered reader: lines (one longer
# than the buffer), fields up to a delimiter, integers, single bytes, raw
# reads and the end of input.

# The value, or the error in its place.
[*, v:any | err:Err] -> [* | v:any]
inline word either dup if nip else drop end end

[*, addr:ptr, len:int | ok:bool] -> [*]
word show_line
    "ok=" write_buf puti " [" write_buf write_buf "]" puts
end

word writer_tests
    1 16 bw_new
    "hello, " bw_write "world" bw_line
    0 bw_int bw_cr
    -7 bw_int 32 bw_char 42 bw_int bw_cr
    -9223372036854775807 1 - bw_int bw_cr
    9223372036854775807 bw_int bw_cr
    -1 bw_uint bw_cr
    255 bw_hex 32 bw_char -1 bw_hex 32 bw_char 0 bw_hex bw_cr
    # nothing reached stdout yet: the buffer holds it
    dup bw_buffered 0 > puti cr
    bw_flush
    dup bw_buffered puti cr
    # a piece larger than the buffer goes straight out, in order
    "abc" bw_write
    "0123456789012345678901234567890123456789012345678901234567890123456789" bw_write
    "xyz" bw_line
    # many small writes flush by themselves
    100 for 46 bw_char end bw_cr
    300 for r@ 10 % bw_int end bw_cr
    bw_flush dup bw_err as int puti cr
    bw_free

    bw_stdout "static writer" bw_line 12345 bw_int bw_cr bw_flush drop
    bw_stdout "again" bw_line bw_free

    # a descriptor that is not open: the error is kept, the data dropped
    99 64 bw_new "lost" bw_write bw_flush
    dup bw_err as int puti cr
    "more" bw_write bw_flush dup bw_err as int puti cr
    bw_free
    99 64 bw_new "lost" bw_write bw_free
end

# Calls br_read until len bytes arrived or the input ended.
[*, br:ptr, buf:ptr | len:int] -> [* | n:int]
word read_exact
    0 let br buf len got_ in
        while got_ len < do
            br buf got_ + len got_ - br_read either
            dup 0 <= if drop break end
            got_+!
        end
        got_
    end
end

word reader_tests
    0 16 br_new
    dup br_line show_line
    dup br_line show_line
    dup br_line show_line
    dup 44 br_until show_line
    dup 44 br_until show_line
    dup br_line show_line
    dup br_int swap puti " " write_buf puti cr
    dup br_int swap puti " " write_buf puti cr
    dup br_int swap puti " " write_buf puti cr
    dup br_int swap puti " " write_buf puti cr
    dup br_int swap puti " " write_buf puti cr
    dup br_int swap puti " " write_buf puti cr
    dup br_peek putc cr
    dup br_getc putc cr
    dup br_line show_line
    # raw reads
    8 alloc
    let r buf in
        r buf 8 read_exact
        dup puti cr
        buf swap puts
        buf 8 free
        r
    end
    dup br_line show_line
    dup br_line show_line
    dup br_line show_line
    dup br_getc puti cr
    8 alloc let r buf in r buf 8 br_read either puti cr buf 8 free r end
    dup br_err as int puti cr
    br_free
end

word main
    writer_tests
    reader_tests
    0
end
