# sqlite_write_fuzz - random changes of a database: test_sqlite_write.sl runs
# it, and has sqlite3 make the same changes.
#
#   sqlite_write_fuzz FILE SEED CHANGES PAGE_SIZE ENCODING > changes.sql
#
# The changes are made with sqlite_write.sl and printed as SQL.  The program
# ends with 1 and a message when the file does not hold together after them.

import stdlib.sl
import fmt.sl
import str.sl
import strbuf.sl
import float.sl
import ./sqlite_support.sl
import sqlite_write.sl

global sql                      # a strbuf: the statement
global names                    # the columns of it
global literals
global vs
global key
global growing

[*, ptr, ptr | int] -> [*]
word say strbuf_append drop end

[*, sb:ptr | v:SqValue] -> [*]
word literal
    let sb v:SqValue in
        v.kind@ match
            [SqKind.null] => sb "NULL" say
            [SqKind.int] => v.v@ 0x8000000000000000 == if sb "(-9223372036854775807-1)" say else sb v.v@ strbuf_append_int drop end
            [SqKind.real] =>
                v.v@ as float 17 f>str_g let s:str in
                    sb s say
                    s '.' index_of_byte 0 < s 'e' index_of_byte 0 < and if sb ".0" say end
                end
            [SqKind.text] =>
                sb "'" say
                v.v@ as ptr v.n@ "'" "''" replace let s:str in sb s say s str_free end
                sb "'" say
            [SqKind.blob] =>
                sb "x'" say
                v.n@ for i in v.v@ as ptr i + u8@ let b in b 16 < if sb "0" say end sb b strbuf_append_hex drop end end
                sb "'" say
        end
    end
end

[*, vs:SqValues | n:int] -> [*]
word text-value
    32 strbuf_new let to n sb in
        n for i in
            sb 12 below match
                [0] => "a" [1] => "b" [2] => "C" [3] => "A" [4] => "B" [5] => " " [6] => "z"
                [7] => "ż" [8] => "€" [9] => "😀" [10] => "'" [_] => "c"
            end say
        end
        to sb strbuf_str sq_add_text
        sb strbuf_free
    end
end

[*, vs:SqValues | size:int] -> [*]
word any-value
    let to size in
        11 below match
            [0] => to sq_add_null
            [1] => to 7 below 3 - sq_add_int
            [2] => to 1 63 below shl 3 below 1 - + 2 below if neg end sq_add_int
            [3] => to 2000000 below 1000000 - int>float 64.0 f/ sq_add_real
            [4] => to 100000 below int>float sq_add_real
            [5] => 32 strbuf_new let sb in 40 below for sb 256 below strbuf_append_char drop end to sb strbuf_str sq_add_blob sb strbuf_free end
            [6] => to 6 below match [0] => "12" [1] => " 7" [2] => "3.5" [3] => "1e3" [4] => "12abc" [_] => "-4 " end sq_add_text
            [7] =>
                12 below if to 8 below text-value
                else 32 strbuf_new let sb in size 4 / 1 13 below max * for sb 'q' strbuf_append_char drop end to sb strbuf_str sq_add_text sb strbuf_free end end
            [_] => to 1 6 below shl below text-value
        end
    end
end

# Some columns' values, in vs, names and literals.
[*, size:int, table:str | update:int] -> [*]
word row-values
    let size table:str update in
        vs @ sq_values_clear  names @ strbuf_reset drop  literals @ strbuf_reset drop
        table match
            ["t"] => "id a b c d e f"
            ["w"] => "x y z v"
            [_] => "a b c"
        end
        ' ' split_char let cols in
            0 let some in
                cols strlist_len for i in
                    cols i strlist_get let col:str in
                        update if 3 below else 6 below not end if vs @ sq_add_keep continue end
                        col "id" streq if
                            update not 4 below and if vs @ sq_add_keep continue end
                            vs @ 9 below if 400 below 1 + elif 1 40 below shl 2 below if neg end sq_add_int
                        elif col "b" streq table "u" streq and if vs @ 9 below if 1 5 below shl 3 + text-value else sq_add_null end
                        else vs @ size any-value end
                        some if names @ "," say literals @ "," say end
                        1 some!
                        names @ col say
                        SqValue.size halloc as SqValue let v:SqValue in
                            vs @ i v _sq_value_at
                            literals @ v literal
                            v hfree
                        end
                    end
                end
            end
            cols strlist_free
        end
    end
end

# In a catch: a row that the table does not allow is no failure.
[* | err:ptr] -> [* | bool]
word allowed?
    let err in
        err err_code SQ_CONSTRAINT != if err throw end
        err err_free 0
    end
end

[*] -> [*]
word finish-statement
    sql @ ";\n" say  sql @ strbuf_str write_buf  sql @ strbuf_reset drop
end

[*, db:Sqlite, size:int | table:str] -> [*]
word insert
    let db:Sqlite size table:str in
        size table 0 row-values
        try db table vs @ sq_insert drop 1 catch allowed? end let ok in
            sql @ ok if "insert into " else "insert or ignore into " end say sql @ table say
            names @ strbuf_len if
                sql @ "(" say sql @ names @ strbuf_str say sql @ ") values(" say sql @ literals @ strbuf_str say sql @ ")" say
            else sql @ " default values" say end
            finish-statement
        end
    end
end

# The key of a row some n rows from an end or a row, in key; sql gets the condition.
# 0: there is none.
[*, db:Sqlite, table:str | n:int] -> [* | bool]
word key-of
    let db:Sqlite table:str n in
        db table sq_rows let c:SqRows in
            defer c sq_rows_free end
            2 below if
                c.keyed@ not if
                    key @ sq_values_clear  key @ 400 below sq_add_int  c key @ sq_from drop
                end
            else c sq_reverse drop end
            0 let on in
                n for c sq_next not if break end 1 on! end
                on not if 0 ret end
            end
            c sq_next not if 0 ret end
            key @ sq_values_clear
            c.table@ SqTable.keyed@ if
                c 2 _sq_get  key @ c.value.addr as SqValue let v:SqValue in v.kind@ SqKind.text == if c 2 sq_text v.n! v.v! end v _sq_add_value end
                c 0 _sq_get  key @ c.value.addr as SqValue let v:SqValue in v.kind@ SqKind.text == if c 0 sq_text v.n! v.v! end v _sq_add_value end
                literals @ strbuf_reset " where z is " say
                SqValue.size halloc as SqValue let v:SqValue in
                    key @ 0 v _sq_value_at literals @ v literal
                    literals @ " and x is " say
                    key @ 1 v _sq_value_at literals @ v literal
                    v hfree
                end
            else
                key @ c sq_rowid sq_add_int
                literals @ strbuf_reset " where rowid=" say literals @ c sq_rowid strbuf_append_int drop
            end
            1
        end
    end
end

[*, db:Sqlite, size:int | table:str] -> [*]
word update
    64 strbuf_new let db:Sqlite size table:str where in
        defer where strbuf_free end
        db table 60 below 1 + key-of not if ret end
        where literals @ strbuf_str say
        size table 1 row-values
        names @ strbuf_len 0 == if ret end
        try
            db table table "w" streq if key @ vs @ sq_update_key else key @ rowid-of vs @ sq_update end
            not if "the row to change is not there" throw_msg end
            1
        catch allowed? end let ok in
            sql @ ok if "update " else "update or ignore " end say sql @ table say sql @ " set (" say
            sql @ names @ strbuf_str say sql @ ")=(" say
            sql @ literals @ strbuf_str say sql @ ")" say
            sql @ where strbuf_str say
            finish-statement
        end
    end
end

[* | key:SqValues] -> [* | rowid:any]
word rowid-of
    SqValue.size halloc as SqValue let k v:SqValue in k 0 v _sq_value_at v.v@ v hfree end
end

[*, db:Sqlite | table:str] -> [*]
word delete
    let db:Sqlite table:str in
        db table 60 below 1 + key-of not if ret end
        sql @ "delete from " say sql @ table say sql @ literals @ strbuf_str say
        finish-statement
        db table table "w" streq if key @ sq_delete_key else key @ rowid-of sq_delete end
        not if "the row to delete is not there" throw_msg end
    end
end

[*, db:Sqlite | statement:str] -> [*]
word define
    let db:Sqlite s:str in
        try db s sq_define drop 1 catch allowed? end if sql @ s say finish-statement end
    end
end

[* | db:Sqlite] -> [*]
word tables
    let db:Sqlite in
        db "create table if not exists t(id integer primary key, a text, b int, c real, d blob, e numeric, f)" define
        db "create table if not exists w(x text collate nocase, y int, z, v text default 'the default', primary key(z desc, x)) without rowid" define
        db "create table if not exists u(a unique, b text not null unique, c real default 1.5)" define
        db "create index if not exists ta on t(a collate nocase, b desc)" define
        db "create index if not exists tb on t(b)" define
        db "create index if not exists tce on t(c desc, e)" define
        db "create index if not exists wv on w(v)" define
        db "create index if not exists wy on w(y, x collate rtrim)" define
    end
end

word main
    1 arg let path:str in
        _sqt_rng 2 arg parse_int drop xs64_init drop
        sql 256 strbuf_new !  names 256 strbuf_new !  literals 256 strbuf_new !  vs sq_values_new !  key sq_values_new !
        path sq_create 3 arg parse_int drop 4 arg parse_int drop let db:Sqlite count size in
            size db.page_size!
            5 arg "UTF-16le" streq if 2 db.encoding! elif 5 arg "UTF-16be" streq if 3 db.encoding! end
            db sq_no_sync
            20000 db.cache!
            sql @ "pragma page_size=" say sql @ size strbuf_append_int "; pragma encoding='" say sql @ 5 arg say sql @ "'" say
            finish-statement
            db tables
            growing 1 !
            0 let open in
                count for i in
                    i 400 % 0 == if growing 3 below ! end
                    40 below match
                        [0] => open not if db sq_begin 1 open! sql @ "begin" say finish-statement end
                        [1] => open if db sq_commit 0 open! sql @ "commit" say finish-statement end
                        [2] => open 3 below 0 == and if db sq_rollback 0 open! sql @ "rollback" say finish-statement end
                        [3] =>
                            30 below match
                                [0] => db "wv" sq_drop_index sql @ "drop index wv" say finish-statement
                                [1] => db "ta" sq_drop_index sql @ "drop index ta" say finish-statement
                                [2] => db "w" sq_drop_table sql @ "drop table w" say finish-statement
                                [3] => db "u" sq_drop_table sql @ "drop table u" say finish-statement
                                [4] => db "t" sq_drop_table sql @ "drop table t" say finish-statement
                                [5] => db "tce" sq_drop_index sql @ "drop index tce" say finish-statement
                                [6] => db "wy" sq_drop_index sql @ "drop index wy" say finish-statement
                                [7] => db "tb" sq_drop_index sql @ "drop index tb" say finish-statement
                            end
                            # (sorted in parts of a few rows, or at once)
                            3 below if 20000 below else 33554432 end db.sort_room!
                            db tables
                        [_] =>
                            6 below match [0] => "u" [1] => "w" [2] => "w" [_] => "t" end let table:str in
                                10 below let what in
                                    what growing @ match [0] => 2 [1] => 7 [_] => 4 end < if db size table insert
                                    elif what 9 < if db table delete
                                    else db size table update end
                                end
                            end
                    end
                end
                open if db sq_commit sql @ "commit" say finish-statement end
            end
            db sq_close
        end
        path db-problems let bad:str in
            bad.len if bad eputs 1 exit end
            bad str_free
        end
    end
    0
end
