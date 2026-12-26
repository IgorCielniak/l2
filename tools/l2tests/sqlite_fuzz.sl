# sqlite_fuzz - reads damaged database files: FILE SEED N changes some bytes of
# the file N times, and reads all of it each time by every way there is.  An
# error that sqlite.sl throws is what should come of it; test_sqlite.sl builds
# this with --check-memory.

import stdlib.sl
import str.sl
import fmt.sl
import fs.sl
import except.sl
import rand.sl
import sqlite.sl

sized_global rng_ 24
word pick_ rng_ swap rng_below end

#expected [* | err] -> [*]
# Frees the error; one that is not sqlite.sl's own ends the program.
word expected
    let err in
        err err_code SQ_UNSUPPORTED >= err err_code SQ_NOT_A_DATABASE <= and not if
            err err_msg eputs 1 exit
        end
        err err_free
    end
end

#read-table [*, db:Sqlite, t:SqTable | sb] -> [*]
word read-table
    let db:Sqlite t:SqTable sb in
        try
            t sq_rows_of sq-each c in
                t sq_column_count for i in t i sq_column_at SqColumn.slot@ 0 >= if sb strbuf_reset c i sq_append drop end end
            end
            t sq_rows_of let c:SqRows in defer c sq_rows_free end c sq_count drop end
        catch expected end
        try t sq_rows_of sq_reverse sq-each c in c 0 sq_int drop end catch expected end
        t sq_index_count for i in
            t i sq_index_at SqIndex.name@ let name:str in
                try
                    db name sq_rows_by sq-each c in
                        t sq_column_count for k in t k sq_column_at SqColumn.slot@ 0 >= if c k sq_real drop end end
                    end
                catch expected end
                try db name 5 sq_where_int sq-each c in c 0 sq_kind drop end catch expected end
                try db name "abc" sq_where_text sq-each c in c 0 sq_kind drop end catch expected end
            end
        end
    end
end

#read-all [* | path:str] -> [*]
word read-all
    let path:str in
        path sq_open let db:Sqlite in
            defer db sq_close end
            64 strbuf_new let sb in
                defer sb strbuf_free end
                db sq_table_count for i in
                    db i sq_table_at let t:SqTable in t.form@ SqForm.table == if db t sb read-table end end
                end
            end
        end
    end
end

#damage [*, s:ptr | len:int] -> [* | len:int]
# Changes one to three bytes, most often near the start of a page or of the
# file; now and then the file is cut.
word damage
    let s n in
        1 3 pick_ + for
            n pick_ let at in
                4 pick_ if at 511 bnot band 40 pick_ + at! end
                8 pick_ 0 == if 100 pick_ at! end
                at n < if
                    s at + 4 pick_ match [0] => 0 [1] => 255 [2] => s at + c@ 1 8 pick_ shl bxor [_] => 256 pick_ end c!
                end
            end
        end
        32 pick_ if n else n pick_ end
    end
end

word main
    argv 8 + @ dup strlen argv 16 + @ dup strlen parse_int drop argv 24 + @ dup strlen parse_int drop
    let path:str seed rounds in
        path file_read ignore path ".damaged" str_cat let orig:str copy:str in
            0 let refused in
                rounds for i in
                    rng_ seed i + xs64_init drop
                    orig str_copy let s:str in
                        copy s.ptr s damage file_write ignore
                        try copy read-all catch expected refused 1 + refused! end
                        s str_free
                    end
                end
                rounds refused < not puti cr
            end
            copy unlink ignore
            orig str_free copy str_free
        end
    end
    0
end
