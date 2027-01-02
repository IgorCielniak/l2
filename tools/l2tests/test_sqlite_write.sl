# sqlite/write.sl: rows, tables and indexes, what is refused, transactions
# and locks; the program stopped, the power cut and the disk full at every
# write of a commit; and, where sqlite3 is installed, random changes made by
# both, and both at work on one file.
#
#   tools/l2tests/run.sh tools/l2tests/test_sqlite_write.sl

import ./support.sl
import ./sqlite_support.sl
import sqlite/write.sl
import lang/short_circuit.sl

# The file is in order, and sqlite3 says so too when it is there.
[* | path:str] -> [*]
word holds-together
    let path:str in
        path db-problems "" assert-str=
        sqlite3? if path "pragma integrity_check;" sqlite3 "ok\n" assert-str= end
    end
end

[*, db:Sqlite | table:str] -> [*, addr:ptr | len:int]
word rows-of sq_rows 64 strbuf_new let c:SqRows sb in sb c rows-text sb strbuf_detach end end

# A new database in the scratch directory.
[* | name:str] -> [* | db:Sqlite]
word made
    scratch-path let path:str in path exists? if path unlink ignore end path sq_create end
end

[*, n:int | m:int] -> [* | vs:SqValues]
word ints sq_values_new let n m vs:SqValues in vs n sq_add_int vs m sq_add_int vs end end

# ---------------------------------------------------------------------------
#  Rows
# ---------------------------------------------------------------------------

test "a copy of a file in use"
    "b.db" made let db:Sqlite in
        db "CREATE TABLE t(id INTEGER PRIMARY KEY, name TEXT)" sq_define drop
        db sq-transaction 3000 for i in db "t" sq-insert name:str in "a name that takes some room" end drop end end
        db "copy.db" scratch-path sq_backup
        # (what comes later is not in it, and the file is still ours to write)
        db "t" sq-insert name:str in "later" end drop
        "copy.db" scratch-path sq_open let c:Sqlite in
            c "t" sq_rows let r:SqRows in r sq_count 3000 assert= r sq_rows_free end
            c sq_close
        end
        db "copy.db" scratch-path sq_backup
        "copy.db" scratch-path sq_open let c:Sqlite in c "t" 3001 sq_row sq-each name:str in name "later" assert-str= end c sq_close end
        db sq_begin
        0 try db "copy.db" scratch-path sq_backup catch caught end SQ_MISUSE assert=
        db sq_rollback
        0 try db "/nowhere/copy.db" sq_backup catch caught end 0 assert<
        db "t" sq-insert name:str in "still open" end 3002 assert=
        db sq_close
    end
    "copy.db" scratch-path holds-together
end

test "rows added, changed and deleted"
    "a.db" made let db:Sqlite in
        db "CREATE TABLE t(id INTEGER PRIMARY KEY, name TEXT, n INT DEFAULT 7, x REAL)" sq_define 1 assert=
        db "create table if not exists T(other)" sq_define 0 assert=
        db "t" sq-insert name:str x:float in "one" 1.5 end 1 assert=
        db "t" sq-insert id:int name:str n:int in 10 "ten" 3 end 10 assert=
        db "t" sq-insert name:str in "eleven" end 11 assert=
        db "t" sq-insert x:float in 4.0 end 12 assert=
        db "t" rows-of "4\n1|1|one|7|1.5\n10|10|ten|3|NULL\n11|11|eleven|7|NULL\n12|12|NULL|7|4.0\n" assert-str=
        db "t" 10 sq-update name:str n:int in "TEN" -3 end 1 assert=
        db "t" 9 sq-update name:str in "nine" end 0 assert=
        # another rowid: the row moves
        db "t" 11 sq-update id:int in 2 end 1 assert=
        db "t" 1 sq_delete 1 assert=  db "t" 1 sq_delete 0 assert=
        db "t" rows-of "3\n2|2|eleven|7|NULL\n10|10|TEN|-3|NULL\n12|12|NULL|7|4.0\n" assert-str=
        # by a list: what is not given is the default, or stays
        sq_values_new let vs:SqValues in
            vs sq_add_null  vs "list" sq_add_text
            db "t" vs sq_insert 13 assert=
            vs sq_values_clear  vs sq_add_keep  vs sq_add_keep  vs "12" sq_add_text
            db "t" vs sq_insert 14 assert=
            db "t" 13 vs sq_update 1 assert=
            vs sq_values_free
        end
        db "t" 13 sq_row sq-each name:str n:int in name "list" assert-str= n 12 assert= end
        db "t" 14 sq_row sq-each c in c 1 sq_null? assert-true c 2 sq_kind SqKind.int assert= end
        db sq_close
    end
    "a.db" scratch-path holds-together
end

test "each kind of value, and rows longer than a page"
    "a.db" made let db:Sqlite in
        1024 db.page_size!
        db "CREATE TABLE t(a, i INT, r REAL, s TEXT)" sq_define drop
        db "CREATE INDEX ta ON t(a)" sq_define drop
        5000 strbuf_new let sb in
            5000 for i in sb i 251 % strbuf_append_char drop end
            db "t" sq-insert a:blob i:str r:str s:float in sb strbuf_str "12" "3" 2.5 end 1 assert=
            db "t" sq-insert a:str i:str r:int s:int in sb strbuf_str 1000 min "12x" 4 5 end 2 assert=
            db "t" 1 sq_row sq-each c a:str in
                a sb strbuf_str assert-str=
                c 0 sq_kind SqKind.blob assert=  c 1 sq_kind SqKind.int assert=
                c 2 sq_kind SqKind.real assert=  c 3 sq_kind SqKind.text assert=  c 3 sq_text "2.5" assert-str=
            end
            db "t" 2 sq_row sq-each c in c 1 sq_text "12x" assert-str= c 2 sq_text "4.0" assert-str= c 3 sq_text "5" assert-str= end
            # (its pages are free after it, and used again)
            db.pages@ let before in
                db "t" 1 sq_delete drop
                db "t" sq-insert a:str in sb strbuf_str 4900 min end drop
                db.pages@ before assert=
            end
            sb strbuf_free
        end
        [ 0x7fffffffffffffff 0x8000000000000000 0 1 -1 127 128 -128 -129 32767 32768 -32769 8388607 -8388609 2147483647 -2147483649 140737488355327 140737488355328 -140737488355329 ]
        let numbers in
            numbers arr_len for k in db "t" sq-insert i:int in numbers k arr_get end drop end
            0 let k in
                db "t" sq_rows sq-each rowid:int i:int in rowid 3 > if i numbers k arr_get assert= 1 k+! end end
                k numbers arr_len assert=
            end
        end
        db sq_close
    end
    "a.db" scratch-path holds-together
end

test "a table WITHOUT ROWID"
    "a.db" made sq_values_new sq_values_new let db:Sqlite key:SqValues vs:SqValues in
        db "CREATE TABLE w(name TEXT COLLATE NOCASE, n INT, lang TEXT NOT NULL DEFAULT 'en', PRIMARY KEY(lang, name)) WITHOUT ROWID" sq_define drop
        db "CREATE INDEX wn ON w(n DESC)" sq_define drop
        db "w" sq-insert name:str n:int in "House" 3 end 0 assert=
        db "w" sq-insert name:str n:int in "cat" 5 end drop
        db "w" sq-insert name:str n:int lang:str in "kot" 5 "pl" end drop
        0 try db "w" sq-insert name:str in "HOUSE" end drop catch caught end SQ_CONSTRAINT assert=
        caught-msg "another row has the same w.lang, w.name (UNIQUE)" assert-contains
        0 try db "w" sq-insert n:int in 1 end drop catch caught end SQ_CONSTRAINT assert=
        caught-msg "w.name must have a value (NOT NULL)" assert-contains
        key "en" sq_add_text  key "house" sq_add_text
        vs "Home" sq_add_text
        db "w" key vs sq_update_key 1 assert=  db "w" key vs sq_update_key 0 assert=
        key sq_values_clear  key "en" sq_add_text  key "cat" sq_add_text
        db "w" key sq_delete_key 1 assert=  db "w" key sq_delete_key 0 assert=
        db "w" rows-of "2\nHome|3|en\nkot|5|pl\n" assert-str=
        db "wn" sq_rows_by sq-each name:str in name "kot" assert-str= break end
        # the words for the other kind of table
        0 try db "w" 1 sq_delete drop catch caught end SQ_MISUSE assert=
        key sq_values_clear  key "en" sq_add_text
        0 try db "w" key sq_delete_key drop catch caught end SQ_MISUSE assert=
        db "CREATE TABLE t(a)" sq_define drop
        0 try db "t" key sq_delete_key drop catch caught end SQ_MISUSE assert=
        key sq_values_free  vs sq_values_free
        db sq_close
    end
    "a.db" scratch-path holds-together
end

test "what a table does not allow changes nothing"
    "a.db" made let db:Sqlite in
        db "CREATE TABLE t(id INTEGER PRIMARY KEY, a TEXT NOT NULL, b INT UNIQUE, c TEXT, d, UNIQUE(c, d))" sq_define drop
        db "t" sq-insert a:str b:int c:str d:int in "x" 1 "p" 1 end drop
        db "t" sq-insert a:str b:int c:str d:int in "y" 2 "p" 2 end drop
        db "t" sq-insert a:str c:str in "z" "p" end drop
        db "t" sq-insert a:str c:str in "z" "p" end drop       # (NULLs are never the same)
        "a.db" scratch-path 0 db-text let was:str in
            0 try db "t" sq-insert b:int in 5 end drop catch caught end SQ_CONSTRAINT assert=
            caught-msg "a.db: t.a must have a value (NOT NULL)" assert-ends-with
            0 try db "t" sq-insert a:str b:int in "n" 2 end drop catch caught end SQ_CONSTRAINT assert=
            caught-msg "a.db: another row has the same t.b (UNIQUE)" assert-ends-with
            0 try db "t" sq-insert a:str c:str d:int in "n" "p" 2 end drop catch caught end SQ_CONSTRAINT assert=
            caught-msg "the same t.c, t.d (UNIQUE)" assert-contains
            0 try db "t" sq-insert id:int a:str in 2 "n" end drop catch caught end SQ_CONSTRAINT assert=
            caught-msg "t.id has that value in another row (PRIMARY KEY)" assert-contains
            0 try db "t" sq-insert id:str a:str in "two" "n" end drop catch caught end SQ_CONSTRAINT assert=
            0 try db "t" 1 sq-update b:int in 2 end drop catch caught end SQ_CONSTRAINT assert=
            0 try db "t" 1 sq-update id:int in 2 end drop catch caught end SQ_CONSTRAINT assert=
            0 try db "t" sq-insert e:int in 2 end drop catch caught end SQ_NOT_FOUND assert=
            0 try db "u" sq-insert e:int in 2 end drop catch caught end SQ_NOT_FOUND assert=
            "a.db" scratch-path 0 db-text was assert-str=
        end
        db "t" 1 sq-update b:int a:str in 1 "same" end 1 assert=
        # in a transaction the changes before it stay
        db sq-transaction
            db "t" 1 sq_delete drop
            0 try db "t" sq-insert a:str b:int in "n" 2 end drop catch caught end SQ_CONSTRAINT assert=
            db "t" sq-insert a:str b:int in "n" 1 end 5 assert=
        end
        db "t" sq_rows dup sq_count 4 assert= sq_rows_free
        # the last rowid there is
        db "t" sq-insert id:int a:str in 9223372036854775807 "last" end drop
        0 try db "t" sq-insert a:str in "more" end drop catch caught end SQ_FULL assert=
        db "CREATE TABLE s(i INT, a ANY, r REAL, b BLOB) STRICT" sq_define drop
        db "s" sq-insert i:str a:str r:int in "5" "5" 3 end drop
        db "s" 1 sq_row sq-each c in c 0 sq_kind SqKind.int assert= c 1 sq_kind SqKind.text assert= c 2 sq_kind SqKind.real assert= end
        0 try db "s" sq-insert i:str in "five" end drop catch caught end SQ_CONSTRAINT assert=
        0 try db "s" sq-insert b:str in "text" end drop catch caught end SQ_CONSTRAINT assert=
        db sq_close
    end
    "a.db" scratch-path holds-together
end

# ---------------------------------------------------------------------------
#  Tables
# ---------------------------------------------------------------------------

test "tables and indexes made and dropped"
    "a.db" made let db:Sqlite in
        db "CREATE TABLE main.t(a, b)  ; " sq_define 1 assert=
        db sq-transaction 300 for i in db "t" sq-insert a:int b:int in i i 7 % end drop end end
        db "CREATE  UNIQUE INDEX IF NOT EXISTS ta ON t(a DESC);" sq_define 1 assert=
        db "create index tb on t(b, a)" sq_define 1 assert=
        db "tb" 3 sq_where_int dup sq_count 43 assert= sq_rows_free
        db "sqlite_schema" sq_rows sq-each name:str sql:str in
            name "t" streq if sql "CREATE TABLE t(a, b)" assert-str=
            elif name "ta" streq if sql "CREATE UNIQUE INDEX ta ON t(a DESC)" assert-str=
            else sql "CREATE INDEX tb on t(b, a)" assert-str= end
        end
        # an index that the rows do not allow is not made
        0 try db "CREATE UNIQUE INDEX tc ON t(b)" sq_define drop catch caught end SQ_CONSTRAINT assert=
        db "sqlite_schema" sq_rows dup sq_count 3 assert= sq_rows_free
        0 try db "tc" sq_index drop catch caught end SQ_NOT_FOUND assert=
        db "TA" sq_drop_index
        db "t" sq_table sq_index_count 1 assert=
        db.pages@ let pages in
            db "t" sq_drop_table
            db sq_table_count 0 assert=
            # its pages are used again
            db "CREATE TABLE u(a UNIQUE, b)" sq_define drop
            db sq-transaction 200 for i in db "u" sq-insert a:int b:int in i i end drop end end
            db.pages@ pages assert=
        end
        0 try db "sqlite_autoindex_u_1" sq_drop_index catch caught end SQ_MISUSE assert=
        0 try db "nothing" sq_drop_table catch caught end SQ_NOT_FOUND assert=
        db 41 sq_set_user_version  db.user_version@ 41 assert=
        db sq_close
    end
    "a.db" scratch-path holds-together
    "a.db" scratch-path sq_open let db:Sqlite in db.user_version@ 41 assert= db sq_close end
end

# Adds a value of any kind, often one of a few that are nearly alike.
[*, vs:SqValues | n:int] -> [*]
word any-value
    let vs:SqValues n in
        n match
            [0] => vs sq_add_null
            [1] => vs 5 below 2 - sq_add_int
            [2] => vs _sqt_rng xs64_next 60 below shr sq_add_int
            [3] => vs 6 below match [0] => 0.0 fneg [1] => 0.5 [2] => -0.5 [3] => 1.0 [4] => -2.0 [_] => 0.0 end sq_add_real
            [4] => vs _sqt_rng xs64_next int>float sq_add_real
            [5] => vs 9007199254740992 3 below + sq_add_int
            [6] => vs 6 below match [0] => "Same start, a" [1] => "same start, A" [2] => "Same start, a  " [3] => "same" [4] => "" [_] => "łóŁÓ" end sq_add_text
            [7] => vs 8 below match [0] => "a" [1] => "A" [2] => "a " [3] => "zażółć gęślą" [4] => "~" [5] => "a\0c" [6] => "A\0b" [_] => "a\0" end sq_add_text
            [8] => vs 3 below match [0] => "zażółć" [1] => "" [_] => "same start, blob" end sq_add_blob
            [_] =>
                # (some are longer than a page)
                8 below 0 == if 900 else 20 end below 64 strbuf_new let len sb in
                    len for sb 'a' 3 below + 4 below 0 == if 32 - end strbuf_append_char drop end
                    vs sb strbuf_str sq_add_text
                    sb strbuf_free
                end
        end
    end
end

# The rows of the index's table in its order.
[*, db:Sqlite | name:str] -> [*, addr:ptr | len:int]
word index-text sq_rows_by 64 strbuf_new let c:SqRows sb in sb c rows-text sb strbuf_detach end end

test-each "an index of rows that are there is the one that the rows make one by one"
    ( 512 1 33554432 ) ( 512 1 4000 ) ( 512 2 9000 ) ( 1024 3 33554432 ) ( 4096 1 1 ) ( 65536 2 20000 )
    let size encoding room in
        _sqt_rng size encoding + room + xs64_init drop
        "a.db" made sq_values_new let db:Sqlite vs:SqValues in
            size db.page_size!  encoding db.encoding!  room db.sort_room!
            db "CREATE TABLE t(id INTEGER PRIMARY KEY, a, b)" sq_define drop
            db "CREATE TABLE w(a, b, c INT, PRIMARY KEY(c)) WITHOUT ROWID" sq_define drop
            db "CREATE TABLE p(id INTEGER PRIMARY KEY, a)" sq_define drop
            2 for late in
                late if
                    db sq-transaction
                        700 for i in
                            vs sq_values_clear  vs sq_add_null  vs 10 below any-value  vs 10 below any-value
                            db "t" vs sq_insert drop
                            i 3 % 0 == if
                                vs sq_values_clear  vs 10 below any-value  vs 10 below any-value  vs i 7919 * 10007 % sq_add_int
                                db "w" vs sq_insert drop
                            end
                            vs sq_values_clear  vs sq_add_null
                            # texts only, that begin alike
                            32 strbuf_new let sb in
                                sb "https://l2/" strbuf_append drop
                                14 below for sb "a\0b" drop 3 below + 1 strbuf_append drop end
                                vs sb strbuf_str sq_add_text  sb strbuf_free
                            end
                            db "p" vs sq_insert drop
                        end
                    end
                end
                9 for i in
                    late if "late" else "early" end i i match
                        [0] => "t(a)" [1] => "t(a desc, b)" [2] => "t(b collate nocase, a)"
                        [3] => "t(b collate rtrim desc)" [4] => "w(a collate nocase desc, b collate rtrim)" [5] => "w(b, a)"
                        [6] => "p(a)" [7] => "p(a desc, id)" [_] => "t(id desc, b)"
                    end "CREATE INDEX %s%d ON %s" sprintf let sql:str in db sql sq_define drop sql str_free end
                end
            end
            9 for i in
                db i "early%d" sprintf index-text db i "late%d" sprintf index-text let early:str late:str in
                    late early assert-str=
                end
            end
            db sq_close  vs sq_values_free
        end
        "a.db" scratch-path holds-together
    end
end

test "an index of a column that is newer than the rows"
    require-sqlite3
    "a.db" scratch-path let path:str in
        path "create table t(a, id integer primary key); insert into t values('x', 5), ('y', 6);
            alter table t add column b default 'none'; alter table t add column c; insert into t values('z', 7, 'some', 3);" sqlite3 "" assert-str=
        path sq_open_write let db:Sqlite in
            db "CREATE INDEX tb ON t(b, a)" sq_define drop
            db "CREATE INDEX tc ON t(c, id DESC)" sq_define drop
            db "tb" index-text "3\n5|x|5|none|NULL\n6|y|6|none|NULL\n7|z|7|some|3\n" assert-str=
            db "tc" index-text "3\n6|y|6|none|NULL\n5|x|5|none|NULL\n7|z|7|some|3\n" assert-str=
            db sq_close
        end
        path holds-together
    end
end

test "many tables and indexes are found by their names, in either case"
    "many.db" made let db:Sqlite in
        db sq-transaction
            120 for i in
                db i i "CREATE TABLE Table_%d(a INT UNIQUE, b INT DEFAULT %d)" sprintf sq_define drop
                db i i "CREATE INDEX By_%d ON table_%d(b, a)" sprintf sq_define drop
            end
        end
        120 for i in
            i "tABLE_%d" sprintf let name:str in
                db name sq_table SqTable.name@ name streq_ci assert-true
                db name sq_has_table? assert-true
                db i "bY_%d" sprintf sq_index let ix:SqIndex in ix.table@ db name sq_table assert= end
                db i "sqlite_autoindex_Table_%d_1" sprintf sq_index let ix:SqIndex in ix.table@ db name sq_table assert= end
            end
        end
        db "table_7" sq_drop_table
        db "Table_7" sq_has_table? assert-false
        0 try db "By_7" sq_index drop catch caught end SQ_NOT_FOUND assert=
        db "By_77" sq_index SqIndex.name@ "By_77" assert-str=
        db sq_close
    end
end

test-each "a column added to a table that has rows, as sqlite3 adds it"
    ( "CREATE TABLE t(a INTEGER PRIMARY KEY, b TEXT)" "c INT" "" )
    ( "CREATE TABLE t(a INTEGER PRIMARY KEY, b TEXT)" "c INT NOT NULL DEFAULT 7" "7" )
    ( "CREATE TABLE t(a INTEGER PRIMARY KEY AUTOINCREMENT, b TEXT UNIQUE)" "c TEXT NOT NULL DEFAULT 'it''s'" "it's" )
    ( "CREATE TABLE t ( a, b , UNIQUE(b, a) )" "\"c\" REAL DEFAULT 1" "1.0" )
    ( "CREATE TABLE t(a INT, b TEXT, PRIMARY KEY(b)) WITHOUT ROWID" "c DEFAULT -5" "-5" )
    ( "CREATE TABLE t(a INT, b TEXT -- the last\n)" "c DEFAULT 'x'" "x" )
    let table:str column:str want:str in
        "alter.db" scratch-path let path:str in
            path unlink ignore
            path sq_create let db:Sqlite in
                db table sq_define drop
                db "CREATE INDEX t_a ON t(a)" sq_define drop
                40 for i in db "t" sq-insert a:int b:str in i 1 + i int>str end drop end
                db "t" column sq_add_column
                db "t" sq-insert a:int b:str c:str in 100 "new" "9" end drop
                0 let n in
                    db "t" sq_rows sq-each c:str in c want streq if 1 n+! end end
                    n 40 assert=
                end
                db "t_a" 100 sq_where_int sq-each b:str c:str in b "new" assert-str= c "9" starts_with? assert-true end
                db sq_close
            end
            path holds-together
            sqlite3? if path "SELECT count(*), typeof(c) FROM t WHERE b <> 'new' GROUP BY c;" sqlite3 "40|" starts_with? assert-true end
        end
    end
end

test-each "a column that cannot be added leaves the table as it was"
    ( "b INT" "has a column b already" )
    ( "c INT UNIQUE" "no key and not UNIQUE" )
    ( "c INTEGER PRIMARY KEY" "" )
    ( "c INT NOT NULL" "needs a default" )
    ( "c INT DEFAULT (1 + a)" "is a constant" )
    ( "c INT, d INT" "not one column" )
    ( "c INT CHECK (c > 0)" "no CHECK" )
    ( "c INT) --" "not one column" )
    ( "" "" )
    let column:str why:str in
        "alter2.db" made let db:Sqlite in
            db "CREATE TABLE t(a INTEGER PRIMARY KEY, b TEXT)" sq_define drop
            0 try db "t" column sq_add_column catch let err in drop 1 err err_msg why assert-contains err err_free end end assert-true
            db "t" sq_table SqTable.sql@ "CREATE TABLE t(a INTEGER PRIMARY KEY, b TEXT)" assert-str=
            db sq_close
        end
        "alter2.db" scratch-path holds-together
    end
end

test "an index sorted in parts knows what is there twice"
    "a.db" made let db:Sqlite in
        2000 db.sort_room!
        db "CREATE TABLE t(a, b)" sq_define drop
        db sq-transaction
            300 for i in db "t" sq-insert a:int b:int in i 7919 * 301 % i end drop end
            # (NULLs are never the same)
            db "t" sq-insert b:int in 5 end drop  db "t" sq-insert b:int in 5 end drop
        end
        db "CREATE UNIQUE INDEX ta ON t(a)" sq_define 1 assert=
        db "CREATE UNIQUE INDEX tba ON t(b, a)" sq_define 1 assert=
        "a.db" scratch-path file_read 0 assert= let was:str in
            0 try db "CREATE UNIQUE INDEX tb ON t(b)" sq_define drop catch caught end SQ_CONSTRAINT assert=
            caught-msg "another row has the same t.b (UNIQUE)" assert-contains
            "a.db" scratch-path file_read 0 assert= was assert-str=
        end
        db sq_close
    end
    "a.db" scratch-path holds-together
end

test "after rows with negative rowids the next is the greatest and one, with AUTOINCREMENT 1"
    "neg.db" made let db:Sqlite in
        db "CREATE TABLE t(id INTEGER PRIMARY KEY, a INT)" sq_define drop
        db "CREATE TABLE u(id INTEGER PRIMARY KEY AUTOINCREMENT, a INT)" sq_define drop
        db "t" sq-insert id:int a:int in -100 1 end -100 assert=
        db "t" sq-insert a:int in 2 end -99 assert=
        db "u" sq-insert id:int a:int in -100 1 end -100 assert=
        db "u" sq-insert a:int in 2 end 1 assert=
        db "t" sq-insert id:int a:int in -1 3 end -1 assert=
        db "t" sq-insert a:int in 4 end 0 assert=
        db "t" sq-insert a:int in 5 end 1 assert=
        db sq_close
    end
    "neg.db" scratch-path holds-together
end

test-each "what a column REFERENCES, in all its forms"
    ( "a INT REFERENCES p" ) ( "a INT REFERENCES p(id) ON DELETE NO ACTION ON UPDATE NO ACTION NOT NULL" )
    ( "a INT REFERENCES p ON UPDATE SET DEFAULT ON DELETE SET NULL DEFAULT 5" ) ( "a INT REFERENCES p MATCH FULL ON DELETE CASCADE UNIQUE" )
    ( "a INT REFERENCES p NOT DEFERRABLE INITIALLY IMMEDIATE NOT NULL" ) ( "a INT, FOREIGN KEY(a) REFERENCES p(id) ON DELETE RESTRICT DEFERRABLE INITIALLY DEFERRED" )
    let columns:str in
        "a.db" made let db:Sqlite in
            db "CREATE TABLE p(id INTEGER PRIMARY KEY)" sq_define drop
            columns "CREATE TABLE t(%s)" sprintf let sql:str in db sql sq_define 1 assert= sql str_free end
            db "t" sq_table sq_column_count 1 assert=
            db "t" sq-insert a:int in 5 end 1 assert=
            db sq_close
        end
        "a.db" scratch-path holds-together
    end
end

test-each "a statement that is not taken makes nothing"
    ( "CREATE TABLE t(a INTEGER PRIMARY KEY DESC AUTOINCREMENT)" SQ_MISUSE "t: AUTOINCREMENT is for an INTEGER PRIMARY KEY" )
    ( "CREATE TABLE t(a CHECK(a > 1))" SQ_UNSUPPORTED "has CHECK conditions" )
    ( "CREATE TABLE t(a UNIQUE ON CONFLICT REPLACE)" SQ_UNSUPPORTED "has ON CONFLICT rules" )
    ( "CREATE TABLE t(a, b AS (a + 1))" SQ_UNSUPPORTED "has computed columns" )
    ( "CREATE TABLE t(a PRIMARY KEY COLLATE mine)" SQ_UNSUPPORTED "t would have a key with a collation" )
    ( "CREATE TABLE t(a, A)" SQ_MISUSE "t would have two columns A" )
    ( "CREATE TABLE t(a) WITHOUT ROWID" SQ_MISUSE "a table WITHOUT ROWID has no primary key" )
    ( "CREATE TABLE t(a TEXTUAL) STRICT" SQ_MISUSE "t.a: a STRICT table's column is" )
    ( "CREATE TABLE sqlite_t(a)" SQ_MISUSE "names that begin with sqlite_" )
    ( "CREATE TABLE t(a" SQ_MISUSE "the statement is not understood: ) expected at the end" )
    ( "DROP TABLE old" SQ_MISUSE "create expected, not DROP" )
    ( "CREATE TABLE old(a)" SQ_CONSTRAINT "there is a table or an index old already" )
    ( "CREATE INDEX i ON old(a) WHERE a > 1" SQ_UNSUPPORTED "an index with a WHERE" )
    ( "CREATE INDEX i ON old(a + 1)" SQ_UNSUPPORTED "an index on an expression" )
    ( "CREATE INDEX i ON old(b)" SQ_NOT_FOUND "the table old has no column b" )
    ( "CREATE INDEX i ON new(b)" SQ_NOT_FOUND "there is no table new" )
    ( "CREATE INDEX i ON old(a COLLATE mine)" SQ_UNSUPPORTED "the collation mine is not known" )
    let sql:str code why:str in
        "a.db" made let db:Sqlite in
            db "CREATE TABLE old(a)" sq_define drop
            "a.db" scratch-path file_read 0 assert= let was:str in
                0 try db sql sq_define drop catch caught end code assert=
                caught-msg why assert-contains
                "a.db" scratch-path file_read 0 assert= was assert-str=
            end
            db sq_close
        end
    end
end

test "REFERENCES are not checked, as SQLite does it without PRAGMA foreign_keys"
    "a.db" made let db:Sqlite in
        db "CREATE TABLE u(id INTEGER PRIMARY KEY, name TEXT UNIQUE)" sq_define drop
        db "CREATE TABLE t(a INT REFERENCES u(id) ON DELETE CASCADE, b TEXT, FOREIGN KEY(b) REFERENCES u(name) ON UPDATE SET NULL)" sq_define 1 assert=
        db "CREATE INDEX ta ON t(a)" sq_define drop
        db "u" sq-insert name:str in "one" end drop
        db "t" sq-insert a:int b:str in 1 "one" end drop
        db "t" sq-insert a:int b:str in 77 "nobody" end 2 assert=
        db "t" 1 sq-update a:int in 78 end 1 assert=
        db "u" 1 sq-update name:str in "other" end 1 assert=
        db "u" 1 sq_delete 1 assert=
        db "t" rows-of "2\n1|78|one\n2|77|nobody\n" assert-str=
        db "u" sq_drop_table
        db "t" 2 sq_delete 1 assert=
        db "t" rows-of "1\n1|78|one\n" assert-str=
        db "t" sq_refusal "" assert-str=
        db sq_close
    end
    "a.db" scratch-path holds-together
end

test "a table with AUTOINCREMENT: rows are changed and deleted, as sqlite3 does it"
    require-sqlite3
    "a.db" scratch-path "b.db" scratch-path let mine:str theirs:str in
        mine "create table t(id integer primary key autoincrement, a text unique);
            insert into t(a) values('x'), ('y'), ('z'), ('w');" sqlite3 "" assert-str=
        mine theirs copy_file 0 assert=
        mine sq_open_write let db:Sqlite in
            db "t" 2 sq-update a:str in "changed" end 1 assert=
            # (not counted, not even by SQLite: a greater rowid from an update)
            db "t" 3 sq-update id:int in 50 end 1 assert=
            db "t" 4 sq_delete 1 assert=
            db "CREATE INDEX ta ON t(a, id)" sq_define 1 assert=
            db sq_close
        end
        theirs "update t set a = 'changed' where id = 2; update t set id = 50 where id = 3; delete from t where id = 4;
            create index ta on t(a, id);" sqlite3 "" assert-str=
        mine 0 db-text theirs 0 db-text assert-str=
        mine "select * from sqlite_sequence;" sqlite3 "t|4\n" assert-str=
        mine holds-together
    end
end

test "AUTOINCREMENT: no rowid is given twice, and sqlite_sequence is as sqlite3 writes it"
    require-sqlite3
    "a.db" scratch-path "b.db" scratch-path let mine:str theirs:str in
        mine sq_create let db:Sqlite in
            db "CREATE TABLE p(x)" sq_define drop
            db "CREATE TABLE t(id INTEGER PRIMARY KEY AUTOINCREMENT, a TEXT UNIQUE)" sq_define drop
            db "CREATE TABLE v(id INTEGER PRIMARY KEY AUTOINCREMENT, a)" sq_define drop
            db "t" sq-insert a:str in "one" end 1 assert=
            db "t" sq-insert a:str in "two" end 2 assert=
            db "t" 2 sq_delete 1 assert=
            db "t" sq-insert a:str in "three" end 3 assert=
            db "t" sq-insert id:int a:str in 100 "hundred" end 100 assert=
            db "t" sq-insert id:int a:str in 50 "fifty" end 50 assert=
            db "t" 100 sq_delete 1 assert=
            db "t" sq-insert a:str in "next" end 101 assert=
            # what is not taken, or undone, does not count
            0 try db "t" sq-insert a:str in "next" end drop catch caught end SQ_CONSTRAINT assert=
            db sq_begin db "t" sq-insert a:str in "undone" end 102 assert= db sq_rollback
            db sq-transaction 3 for i in db "t" sq-insert a:int in i end i 102 + assert= end end
            db "v" sq-insert id:int in -5 end -5 assert=
            db "sqlite_sequence" rows-of "2\n1|t|104\n2|v|0\n" assert-str=
            db "v" sq-insert a:int in 7 end 1 assert=
            db "v" sq_drop_table
            db "sqlite_sequence" rows-of "1\n1|t|104\n" assert-str=
            db "CREATE TABLE v(id INTEGER PRIMARY KEY AUTOINCREMENT, a)" sq_define drop
            db "v" sq-insert a:int in 8 end 1 assert=
            # (a count that somebody set)
            db "sqlite_sequence" 1 sq-update seq:str in "500" end 1 assert=
            db "t" sq-insert a:str in "far" end 501 assert=
            db "v" sq-insert id:int in 0x7fffffffffffffff end drop
            0 try db "v" sq-insert a:int in 1 end drop catch caught end SQ_FULL assert=
            db "v" 0x7fffffffffffffff sq_delete 1 assert=
            0 try db "v" sq-insert a:int in 1 end drop catch caught end SQ_FULL assert=
            0 try db "sqlite_sequence" sq_drop_table catch caught end SQ_MISUSE assert=
            db sq_close
        end
        mine holds-together
        theirs "CREATE TABLE p(x); CREATE TABLE t(id INTEGER PRIMARY KEY AUTOINCREMENT, a TEXT UNIQUE);
            CREATE TABLE v(id INTEGER PRIMARY KEY AUTOINCREMENT, a);
            insert into t(a) values('one'), ('two'); delete from t where id = 2; insert into t(a) values('three');
            insert into t values(100, 'hundred'), (50, 'fifty'); delete from t where id = 100; insert into t(a) values('next');
            begin; insert into t(a) values('undone'); rollback; insert into t(a) values(0), (1), (2);
            insert into v(id) values(-5); insert into v(a) values(7); drop table v;
            CREATE TABLE v(id INTEGER PRIMARY KEY AUTOINCREMENT, a); insert into v(a) values(8);
            update sqlite_sequence set seq = '500' where name = 't'; insert into t(a) values('far');
            insert into v(id) values(9223372036854775807); delete from v where id > 1;" sqlite3 "" assert-str=
        mine 0 db-text theirs 0 db-text assert-str=
        "select rowid, name, seq, typeof(seq) from sqlite_sequence; select type, name, tbl_name, sql from sqlite_schema order by name;" let sql:str in
            mine sql sqlite3 theirs sql sqlite3 assert-str=
        end
        # sqlite3 goes on where this stopped
        mine "insert into t(a) values('theirs'); select max(id) from t;" sqlite3 "502\n" assert-str=
    end
end

test "a table with AUTOINCREMENT in a file whose sqlite_sequence is gone"
    require-sqlite3
    "a.db" scratch-path let path:str in
        path ".dbconfig defensive off
            create table t(id integer primary key autoincrement, a); pragma writable_schema=1;
            delete from sqlite_schema where name = 'sqlite_sequence';" sqlite3 2drop
        path sq_open_write let db:Sqlite in
            0 try db "t" sq-insert a:int in 1 end drop catch caught end SQ_DAMAGED assert=
            caught-msg "there is no table sqlite_sequence" assert-contains
            db "t" rows-of "0\n" assert-str=
            db sq_close
        end
    end
end

# ---------------------------------------------------------------------------
#  Foreign keys
# ---------------------------------------------------------------------------

const FAMILY "CREATE TABLE p(id INTEGER PRIMARY KEY, x INT, y TEXT COLLATE NOCASE, UNIQUE(x, y));CREATE TABLE c(id INTEGER PRIMARY KEY, a INT REFERENCES p, b TEXT REFERENCES p(id) ON DELETE NO ACTION, x TEXT, y, FOREIGN KEY(y, x) REFERENCES p(y, x));CREATE INDEX ca ON c(a);CREATE TABLE s(id INTEGER PRIMARY KEY, up INT REFERENCES s(id), k TEXT UNIQUE, kk REFERENCES s(k));CREATE TABLE w(a TEXT, b INT, PRIMARY KEY(b, a)) WITHOUT ROWID;CREATE TABLE d(m INT, n TEXT, FOREIGN KEY(m, n) REFERENCES w)"

# A value of few, so that many are alike: to the row, and to the statement.
[*, vs:SqValues | sql:ptr] -> [*]
word some-value
    let vs:SqValues sql in
        9 below match
            [0] => vs sq_add_null sql "NULL" strbuf_append drop
            [1] => vs "a" sq_add_text sql "'a'" strbuf_append drop
            [2] => vs "A" sq_add_text sql "'A'" strbuf_append drop
            [3] => vs "2" sq_add_text sql "'2'" strbuf_append drop
            [4] => vs 3.0 sq_add_real sql "3.0" strbuf_append drop
            [_] => 5 below 1 + let n in vs n sq_add_int sql n strbuf_append_int drop end
        end
    end
end

# A change of one row, and the statement that says the same: 0 when it is
# refused.
[*, db:Sqlite | sql:ptr] -> [* | done:bool]
word family-change
    sq_values_new let db:Sqlite sql vs:SqValues in
        defer vs sq_values_free end
        4 below 6 below 1 + let table row in
            table match [0] => "p" 3 [1] => "c" 5 [2] => "s" 4 [_] => "d" 2 end let name:str width in
                try
                    8 below match
                        [0 | 1 | 2] =>
                            sql "INSERT INTO " strbuf_append name strbuf_append " VALUES(" strbuf_append drop
                            width for i in
                                i if sql "," strbuf_append drop end
                                i 0 == table 3 != and if vs row sq_add_int sql row strbuf_append_int drop else vs sql some-value end
                            end
                            sql ");" strbuf_append drop
                            db name vs sq_insert drop
                        [3 | 4 | 5] =>
                            width below let col in
                                sql "UPDATE " strbuf_append name strbuf_append " SET " strbuf_append db name sq_table col sq_column_at SqColumn.name@ strbuf_append " = " strbuf_append drop
                                col for vs sq_add_keep end
                                col 0 == table 3 != and if 6 below 1 + let to in vs to sq_add_int sql to strbuf_append_int drop end else vs sql some-value end
                                sql " WHERE rowid = " strbuf_append row strbuf_append_int ";" strbuf_append drop
                                db name row vs sq_update drop
                            end
                        [6] =>
                            sql "DELETE FROM " strbuf_append name strbuf_append " WHERE rowid = " strbuf_append row strbuf_append_int ";" strbuf_append drop
                            db name row sq_delete drop
                        [_] =>
                            3 below 4 below let a b in
                                a if "a" else "A" end let t:str in
                                    a 2 == if
                                        vs b sq_add_int vs t sq_add_text
                                        sql "DELETE FROM w WHERE a = '" strbuf_append t strbuf_append "' AND b = " strbuf_append b strbuf_append_int ";" strbuf_append drop
                                        db "w" vs sq_delete_key drop
                                    else
                                        vs t sq_add_text vs b sq_add_int
                                        sql "INSERT INTO w VALUES('" strbuf_append t strbuf_append "'," strbuf_append b strbuf_append_int ");" strbuf_append drop
                                        db "w" vs sq_insert drop
                                    end
                                end
                            end
                    end
                    1
                catch let e in e err_code SQ_CONSTRAINT assert= e err_free 0 end end
            end
        end
    end
end

test-each "foreign keys: random changes are taken and refused as sqlite3 does it" ( 1 1 ) ( 2 1 ) ( 3 1 ) ( 4 2 ) ( 5 3 ) ( 6 1 )
    let seed code in
        require-sqlite3
        _sqt_rng seed xs64_init drop
        "a.db" scratch-path "b.db" scratch-path 65536 strbuf_new let mine:str theirs:str sql in
            sql "PRAGMA encoding='" strbuf_append code match [1] => "UTF-8" [2] => "UTF-16le" [_] => "UTF-16be" end strbuf_append "';" strbuf_append
            FAMILY strbuf_append "; PRAGMA foreign_keys=ON; BEGIN;\n" strbuf_append drop
            mine sq_create let db:Sqlite in
                code db.encoding!  1 db.foreign_keys!
                FAMILY ';' split_char let l in l strlist_len for i in db l i strlist_get sq_define drop end l strlist_free end
                0 0 let done refused in
                    db sq-transaction
                        1500 for
                            db sql family-change if 1 done+! else 1 refused+! end
                            sql "\n" strbuf_append drop
                        end
                    end
                    done 400 > 1 assert=  refused 200 > 1 assert=
                end
                db sq_close
            end
            sql "COMMIT;" strbuf_append drop
            theirs sql strbuf_str sqlite3 2drop
            mine 0 db-text theirs 0 db-text assert-str=
            # (SQLite lets a row go that a column without a type names by the number 4, itself being the
            # text "4": both files have the same such rows)
            mine "PRAGMA foreign_key_check;" sqlite3 theirs "PRAGMA foreign_key_check;" sqlite3 assert-str=
            mine holds-together
            sql strbuf_free
        end
    end
end

# (what is refused after the first two statements, with which code)
test-each "foreign keys: what is not done is refused, and nothing is changed"
    ( "p" 1 SQ_CONSTRAINT "c.a names this row of p (REFERENCES)" "CREATE TABLE c(a INT REFERENCES p)" )
    ( "p" 1 SQ_UNSUPPORTED "rows of c name this one of p, with ON DELETE CASCADE: that is not done here" "CREATE TABLE c(a INT REFERENCES p ON DELETE CASCADE)" )
    ( "p" 1 SQ_UNSUPPORTED "rows of c name this one of p, with ON DELETE SET NULL: that is not done here" "CREATE TABLE c(a INT, FOREIGN KEY(a) REFERENCES p(id) ON DELETE SET NULL ON UPDATE CASCADE)" )
    let table:str row code why:str child:str in
        "fk.db" made let db:Sqlite in
            1 db.foreign_keys!
            db "CREATE TABLE p(id INTEGER PRIMARY KEY, n INT)" sq_define drop
            db child sq_define drop
            2 for db "p" sq-insert n:int in 7 end drop end
            db "c" sq-insert a:int in 1 end drop
            0 "" let got said:str in
                try db table row sq_delete drop catch let e in e err_code got! e err_msg str_copy said! e err_free end end
                got code assert=  said why contains? 1 assert=  said str_free
            end
            # nobody names this one, or anything any more
            db "p" 2 sq_delete 1 assert=
            db "c" 1 sq_delete 1 assert=
            db "p" 1 sq_delete 1 assert=
            db sq_close
        end
        "fk.db" scratch-path holds-together
    end
end

test "foreign keys: of many tables in turn, in a transaction larger than the cache"
    require-sqlite3
    "fk.db" made let db:Sqlite in
        65536 db.cache!  1 db.foreign_keys!
        db "CREATE TABLE p(id INTEGER PRIMARY KEY, n TEXT UNIQUE)" sq_define drop
        20 for i in i "CREATE TABLE c%d(a INT REFERENCES p, b TEXT REFERENCES p(n), c TEXT)" sprintf let sql:str in db sql sq_define drop sql str_free end end
        db sq-transaction
            500 for i in i "%d" sprintf let n:str in db "p" sq-insert n:str in n end drop n str_free end end
            3000 for i in
                i 20 % "c%d" sprintf i 500 % "%d" sprintf let name:str n:str in
                    db name sq-insert a:int b:str c:str in i 500 % 1 + n "some more text, so that there are many pages" end drop
                    0 try db name sq-insert a:int b:str in 1 "none" end drop catch caught end SQ_CONSTRAINT assert=
                    name str_free n str_free
                end
            end
        end
        0 try db "p" 7 sq_delete drop catch caught end SQ_CONSTRAINT assert=
        db sq_close
    end
    "fk.db" scratch-path holds-together
    "fk.db" scratch-path "PRAGMA foreign_key_check;" sqlite3 "" assert-str=
end

test "foreign keys: the other table has to be there with a key, and is not dropped"
    "fk.db" made let db:Sqlite in
        1 db.foreign_keys!
        db "CREATE TABLE c(a INT REFERENCES p(n))" sq_define drop
        # no table, no key, a key, none again
        0 try db "c" sq-insert a:int in 5 end drop catch caught end SQ_CONSTRAINT assert=
        db "CREATE TABLE p(n INT)" sq_define drop
        db "p" sq-insert n:int in 5 end drop
        0 try db "c" sq-insert a:int in 5 end drop catch caught end SQ_CONSTRAINT assert=
        db "CREATE UNIQUE INDEX pn ON p(n)" sq_define drop
        0 try db "c" sq-insert a:int in 5 end drop catch caught end 0 assert=
        0 try db "p" sq_drop_table catch caught end SQ_CONSTRAINT assert=
        db "pn" sq_drop_index
        0 try db "c" sq-insert a:int in 5 end drop catch caught end SQ_CONSTRAINT assert=
        # without the check all is taken
        0 db.foreign_keys!
        0 try db "c" sq-insert a:int in 6 end drop catch caught end 0 assert=
        0 try db "p" sq_drop_table catch caught end 0 assert=
        db sq_close
    end
    "fk.db" scratch-path holds-together
end

test-each "a table that needs what this does not do is not written to"
    ( "create table t(a); create trigger r after insert on t begin select 1; end;" "has triggers" "has triggers" )
    ( "create table t(a check(a > 1));" "has CHECK conditions" "has CHECK conditions" )
    ( "create table t(a, b as (a + 1));" "has computed columns" "has computed columns" )
    ( "create table t(a); create index i on t(a) where a > 1;" "has an index with a WHERE" "has an index with a WHERE" )
    ( "create table t(a); create index i on t(a + 1);" "has an index on an expression" "has an index on an expression" )
    ( "create table t(a unique on conflict ignore);" "has ON CONFLICT rules" "has ON CONFLICT rules" )
    ( "create view t as select 1;" "t is a view" "is a view" )
    ( "pragma auto_vacuum=1; create table t(a);" "it has auto_vacuum" "is in a file with auto_vacuum" )
    ( "pragma journal_mode=wal; create table t(a);" "it is in WAL mode" "is in a file in WAL mode" )
    let sql:str why:str refusal:str in
        require-sqlite3
        "a.db" scratch-path let path:str in
            path sql sqlite3 2drop
            path sq_open_write let db:Sqlite in
                0 try db "t" sq-insert a:int in 5 end drop catch caught end SQ_UNSUPPORTED assert=
                caught-msg why assert-contains
                db sq_close
            end
            # (a file open for reading only says why)
            path sq_open let db:Sqlite in
                db "t" sq_refusal refusal assert-str=
                0 try db "none" sq_refusal 2drop catch caught end SQ_NOT_FOUND assert=
                db sq_close
            end
            path "pragma integrity_check;" sqlite3 "ok\n" assert-str=
        end
    end
end

# ---------------------------------------------------------------------------
#  Transactions
# ---------------------------------------------------------------------------

[*, db:Sqlite | n:int] -> [*]
word left-by-ret
    let db:Sqlite n in
        db sq-transaction
            db "t" sq-insert a:int in n end drop
            n 5 == if ret end
        end
    end
end

[*, db:Sqlite | n:int] -> [*]
word put-in-one
    let db:Sqlite n in
        db sq-transaction
            db "t" sq-insert a:int in n end drop
            n 5 == if ret end
            n 6 == if 66 throw end
        end
    end
end

test "a transaction in another is a part of it"
    "a.db" made let db:Sqlite in
        db "CREATE TABLE t(a)" sq_define drop
        db sq-transaction db 1 put-in-one db 2 put-in-one db "t" rows-of "2\n1|1\n2|2\n" assert-str= end
        db "t" rows-of "2\n1|1\n2|2\n" assert-str=
        # the outer one is left
        0 try db sq-transaction db 3 put-in-one 77 throw end catch caught end 77 assert=
        db "t" rows-of "2\n1|1\n2|2\n" assert-str=
        # an inner one is left: by a throw that goes on, by one that is caught, by ret
        0 try db sq-transaction db 6 put-in-one end catch caught end 66 assert=
        0 try db sq-transaction 0 try db 6 put-in-one catch caught end drop end catch caught end SQ_MISUSE assert=
        0 try db sq-transaction db 5 put-in-one end catch caught end SQ_MISUSE assert=
        db "t" rows-of "2\n1|1\n2|2\n" assert-str=
        # in one that was begun by hand
        db sq_begin db 4 put-in-one db sq_rollback
        db sq_begin db 4 put-in-one db sq_commit
        db "t" rows-of "3\n1|1\n2|2\n3|4\n" assert-str=
        db sq_close
    end
end

test "a transaction is there as a whole or not at all"
    "a.db" made let db:Sqlite in
        db "CREATE TABLE t(a)" sq_define drop
        db 4 left-by-ret  db 5 left-by-ret  db 6 left-by-ret
        db "t" rows-of "2\n1|4\n2|6\n" assert-str=
        0 try db sq-transaction db "t" sq-insert a:int in 7 end drop 77 throw end catch caught end 77 assert=
        db "t" sq_rows dup sq_count 2 assert= sq_rows_free
        # tables too
        db sq_begin
        db "CREATE TABLE u(a UNIQUE)" sq_define drop  db "u" sq-insert a:int in 1 end drop
        db "t" sq_drop_table
        db sq_table_count 1 assert=
        db sq_rollback
        db sq_table_count 1 assert=  db "t" rows-of "2\n1|4\n2|6\n" assert-str=
        # what is not in its place
        0 try db sq_commit catch caught end SQ_MISUSE assert=
        0 try db sq_rollback catch caught end SQ_MISUSE assert=
        db sq_begin
        0 try db sq_begin catch caught end SQ_MISUSE assert=
        db sq_commit
        # one that is open when the file is closed is undone, one without changes writes nothing
        "a.db" scratch-path file_read 0 assert= let was:str in
            db sq-transaction end
            db sq_begin  db "t" sq-insert a:int in 8 end drop  db sq_close
            "a.db" scratch-path file_read 0 assert= was assert-str=
        end
        "a.db-journal" scratch-path exists? assert-false
    end
    "a.db" scratch-path sq_open let db:Sqlite in
        0 try db "t" sq-insert a:int in 1 end drop catch caught end SQ_MISUSE assert=
        caught-msg "it was opened for reading only" assert-contains
        db sq_close
    end
end

test "a walk goes on while its table is changed"
    "a.db" made let db:Sqlite in
        512 db.page_size!
        db "CREATE TABLE t(id INTEGER PRIMARY KEY, n INT, s TEXT)" sq_define drop
        db "CREATE INDEX tn ON t(n)" sq_define drop
        db sq-transaction 500 for i in db "t" sq-insert n:int s:str in 1000 i - "some text" end drop end end
        # every second row deleted, the others changed, by a walk of the table and of the index
        db sq-transaction
            0 let seen in
                db "t" sq_rows sq-each id:int in
                    1 seen+!  id seen assert=
                    id 1 band if db "t" id sq_delete 1 assert= else db "t" id sq-update s:str in "a text that is longer than it was before" end 1 assert= end
                end
                seen 500 assert=
            end
        end
        db "t" sq_rows dup sq_count 250 assert= sq_rows_free
        0 let last in
            db "tn" sq_rows_by sq-each id:int n:int in
                n last assert>  n last!
                db "t" id sq_delete 1 assert=
                db "t" sq-insert id:int n:int in id n 5000 - end drop    # (before the walk's place)
            end
            last 999 assert=
        end
        db "tn" sq_rows_by sq_reverse sq-each id:int in db "t" id sq_delete 1 assert= end
        db "t" sq_rows dup sq_count 0 assert= sq_rows_free
        # what was not read of a row before the change
        db "t" sq-insert n:int s:str in 1 "x" end drop
        db "tn" sq_rows_by let c:SqRows in
            c sq_next assert-true
            db "t" 1 sq-update s:str in "y" end drop
            0 try c 2 sq_text 2drop catch caught end SQ_MISUSE assert=
            c sq_next assert-false
            c sq_rows_free
        end
        db sq_close
    end
    "a.db" scratch-path holds-together
end

test "locks: one writes, the others read until its commit"
    "a.db" made let a:Sqlite in
        a "CREATE TABLE t(a)" sq_define drop
        "a.db" scratch-path sq_open_write let b:Sqlite in
            20 a.wait!  20 b.wait!
            a sq_begin
            a "t" sq-insert a:int in 1 end drop
            b "t" rows-of "0\n" assert-str=
            0 try b sq_begin catch caught end SQ_LOCKED assert=
            0 try b "t" sq-insert a:int in 2 end drop catch caught end SQ_LOCKED assert=
            b "t" sq_rows let c:SqRows in
                # a reader: the commit waits, and can be tried again
                0 try a sq_commit catch caught end SQ_LOCKED assert=
                "a.db-journal" scratch-path exists? assert-false
                c sq_next assert-false
                c sq_rows_free
            end
            a sq_commit
            b "t" rows-of "1\n1|1\n" assert-str=
            b "t" sq-insert a:int in 2 end 2 assert=
            a "t" rows-of "2\n1|1\n2|2\n" assert-str=
            # its own walks are not in the way
            a "t" sq_rows sq-each rowid:int in a "t" sq-insert a:int in rowid 4 + end drop break end
            b.holds@ 0 assert=  b.locked@ 0 assert=  a.locked@ 0 assert=
            b sq_close
        end
        a sq_close
    end
    "a.db" scratch-path holds-together
end

# ---------------------------------------------------------------------------
#  Stopped at any point
# ---------------------------------------------------------------------------

# Every write goes through six words of the library.  These take their place:
# they do the same, and keep a list of what they did.

struct Step
    field what i64              # 0 put, 1 sync, 2 cut, 3 make, 4 remove, 5 sync of the directory
    field journal i64           # 1: of the journal, 0: of the database
    field at i64
    field n i64
    field bytes ptr
end
global steps                    # a da of Steps, or 0: nobody looks
global database-fd
global fail-at                  # the step that fails, or -1

# Notes the step; an error for the one that is to fail.
[*, what:int, fd:Fd, at:int, bytes:ptr | n:int] -> [* | err:int]
word step
    let what fd at bytes n in
        steps @ 0 == if 0 ret end
        fail-at @ steps @ da_len == if ENOSPC neg fail-at -1 ! ret end
        Step.size halloc as Step let s:Step in
            what s.what!  fd database-fd @ != s.journal!  at s.at!  n s.n!
            bytes if n halloc bytes n memcpy drop s.bytes! else 0 s.bytes! end
            steps steps @ s da_push !
        end
        0
    end
end

[*, fd:Fd, buf:ptr, n:int | off:int] -> [* | err:int]
priority 1
word _sq_put let fd buf n off in 0 fd off buf n step dup 0 < if ret end drop fd buf n off syscall.pwrite64 dup n == if drop 0 end end end
[* | fd:Fd] -> [* | err:int]
priority 1
word _sq_sync let fd in 1 fd 0 0 0 step dup 0 < if ret end drop 0 end end
[*, fd:Fd | size:int] -> [* | err:int]
priority 1
word _sq_cut let fd size in 2 fd size 0 0 step dup 0 < if ret end drop fd size syscall.ftruncate end end
[*, path:str | mode:int] -> [* | fd:int]
priority 1
word _sq_make let path:str mode in 3 -1 0 0 0 step dup 0 < if ret end drop path O_RDWR O_CREAT bor O_TRUNC bor mode open_file let fd err in err if err as int else fd as int end end end end
[* | path:str] -> [* | err:int]
priority 1
word _sq_remove let path:str in 4 -1 0 0 0 step dup 0 < if ret end drop path unlink as int end end
[* | path:str] -> [*]
priority 1
word _sq_sync_dir let path:str in 5 -1 0 0 0 step drop end end

# A file as a disk has it: what is sure to be there, and what is not yet.
struct Disk
    field bytes ptr
    field size i64
    field there i64
    field waiting List(Step)    # a da of Steps since the last sync
    field named i64             # what the directory will say of it once it is synced
end
const DISK_ROOM 4000000

# Does a write or a cut: all of it (part 0), or some of its sectors.
[*, d:Disk, s:Step | part:int] -> [*]
word disk-do
    let d:Disk s:Step part in
        s.what@ 2 == if s.at@ d.size! ret end
        s.at@ s.n@ + DISK_ROOM assert<=
        0 let i in
            while i s.n@ < do
                s.n@ i - 512 min let k in
                    part 0 == or-if 2 below end if
                        d.bytes@ d.size@ + s.at@ i + d.size@ - 0 max memzero
                        d.bytes@ s.at@ + i + s.bytes@ i + k memcpy 2drop
                        d.size@ s.at@ i + k + max d.size!
                    end
                end
                512 i+!
            end
        end
    end
end

[* | d:Disk] -> [*]
word disk-sync
    let d:Disk in
        d.waiting@ da_len for i in d d.waiting@ i da_get 0 disk-do end
        d.waiting@ da_clear drop
    end
end

# What the disk has when the program is stopped before step n (cut 0), or
# the power is cut there: then what was not synced is there, not there, or
# half.
[*, list:ptr, db:Disk, j:Disk, n:int | cut:int] -> [*]
word disks-after
    let list db:Disk j:Disk n cut in
        n for i in
            list i da_get let s:Step in
                s.journal@ if j else db end let d:Disk in
                    s.what@ match
                        [1] => d disk-sync
                        [3] => 0 j.size!  j.waiting@ da_clear drop  1 j.named!
                        [4] => 0 j.named!
                        [5] => j.named@ j.there!
                        [_] => d.waiting@ s da_push d.waiting!
                    end
                end
            end
        end
        2 for i in
            i if j else db end let d:Disk in
                cut not if d disk-sync d.named@ d.there!
                else
                    d.waiting@ da_len for k in
                        3 below let how in how if d d.waiting@ k da_get how 1 - disk-do end end
                    end
                    d.waiting@ da_clear drop
                    2 below if d.named@ d.there! end
                end
            end
        end
    end
end

[* | bytes:str] -> [* | d:Disk]
word disk-new
    let b:str in
        Disk.size halloc as Disk let d:Disk in
            DISK_ROOM blk_alloc0 d.bytes!  8 da_new d.waiting!
            d b disk-set
            d
        end
    end
end

[*, d:Disk | bytes:str] -> [*]
word disk-set
    let d:Disk b:str in
        d.bytes@ b memcpy 2drop  b.len d.size!  1 d.there!  1 d.named!
        d.waiting@ da_clear drop
    end
end

# Makes the files that a program finds after it.
[*, path:str, db:Disk | j:Disk] -> [*]
word disks-write
    let path:str db:Disk j:Disk in
        path db.bytes@ db.size@ file_write 0 assert=
        path "-journal" str_cat let jp:str in
            j.there@ if jp j.bytes@ j.size@ file_write 0 assert= else jp unlink ignore end
            jp str_free
        end
    end
end

[* | list:ptr] -> [*]
word steps-free
    let list in
        list da_len for i in list i da_get let s:Step in s.bytes@ if s.bytes@ hfree end s hfree end end
        list da_free
    end
end

# Changes that take pages of all kinds: some become free, some are used
# again, the file grows.
[*, db:Sqlite | which:int] -> [*]
word the-change
    let db:Sqlite which in
        which match
            [0] =>
                # one row
                db "t" sq-insert name:str in "one more" end drop
            [1] =>
                db sq-transaction
                    40 for i in db "t" i 3 * 1 + sq_delete drop end
                    30 for i in db "t" sq-insert name:str n:int in "added in the change" i end drop end
                    db "t" 50 sq-update name:str in "a long text, of which there are few, so that this row needs some room of its own: a long text, of which there are few, so that this row needs some room of its own: a long text, of which there are few, so that this row needs some room of its own" end drop
                end
            [2] =>
                db sq-transaction
                    db "t" sq_drop_table
                    db "CREATE TABLE later(a, b UNIQUE)" sq_define drop
                    20 for i in db "later" sq-insert a:int b:int in i i 7 * end drop end
                end
        end
    end
end

# The database before the change.
[* | path:str] -> [*]
word a-base
    let path:str in
        path exists? if path unlink ignore end
        path sq_create let db:Sqlite in
            512 db.page_size!
            db "CREATE TABLE t(id INTEGER PRIMARY KEY, name TEXT, n INT)" sq_define drop
            db "CREATE INDEX tn ON t(name)" sq_define drop
            db sq-transaction 120 for i in db "t" sq-insert name:str n:int in i 37 * 120 % int>s i end drop end end
            db sq_close
        end
    end
end

# The rows of the file after a writer has opened it, which undoes what is
# half done.
[* | path:str] -> [*, addr:ptr | len:int]
word text-after
    let path:str in
        path sq_open_write sq_close
        path db-problems "" assert-str=
        path 0 db-text
    end
end

[*, text:str, old:str | new:str] -> [* | is-new:int]
word either
    let text:str old:str new:str in
        text new streq if 1 ret end
        text old assert-str=
        0
    end
end

# (with 1, as SQLite waits for the disk: the last commit may be gone, not half of it)
test-each "stopped before any write, the old state or the new one is there"
    ( 0 0 ) ( 1 0 ) ( 2 0 ) ( 1 1 )
    let which less in
        _sqt_rng which 5 + xs64_init drop
        "a.db" scratch-path "b.db" scratch-path let path:str copy:str in
            path a-base
            path file_read 0 assert= path 0 db-text let bytes:str old:str in
                path sq_open_write let db:Sqlite in
                    steps 64 da_new !  database-fd db.fd@ !  fail-at -1 !
                    less if db sq_full_sync end
                    db which the-change
                    db sq_close
                end
                steps @ path 0 db-text let list new:str in
                    steps 0 !
                    bytes disk-new "" disk-new let d:Disk j:Disk in
                        0 0 list da_len 20 / 1 max let olds news beside in
                            list da_len 1 + for n in
                                # (a power cut leaves any part of what was not synced: tried often)
                                16 for cut in
                                    d bytes disk-set  j "" disk-set  0 j.there! 0 j.named!
                                    list d j n cut disks-after
                                    copy d j disks-write
                                    # (sqlite3 undoes it as well: at some of the steps)
                                    sqlite3? n beside % 0 == and cut 1 > cut 4 < and and if
                                        copy "pragma integrity_check;" sqlite3 "ok\n" assert-str=
                                        copy 0 db-text old new either drop
                                        copy d j disks-write
                                    end
                                    copy text-after old new either if 1 news+! else 1 olds+! end
                                    # done is done
                                    n list da_len == less not cut 0 == or and if copy 0 db-text new assert-str= end
                                end
                            end
                            olds 20 assert>=  news 4 assert>=
                        end
                        d.bytes@ DISK_ROOM blk_free  j.bytes@ DISK_ROOM blk_free
                    end
                    list steps-free
                end
            end
        end
    end
end

test "stopped while a half change is undone"
    _sqt_rng 77 xs64_init drop
    "a.db" scratch-path "b.db" scratch-path let path:str copy:str in
        path a-base
        path file_read 0 assert= path 0 db-text let bytes:str old:str in
            path sq_open_write let db:Sqlite in
                steps 64 da_new !  database-fd db.fd@ !  fail-at -1 !
                db 1 the-change
                db sq_close
            end
            steps @ let list in
                steps 0 !
                bytes disk-new "" disk-new let d:Disk j:Disk in
                    # stopped before the journal is removed: half of the pages are written
                    list da_len 3 - for half in
                        half 9 % 0 == half list da_len 4 - == or if
                            d bytes disk-set  j "" disk-set  0 j.there! 0 j.named!
                            list d j half 0 disks-after
                            copy d j disks-write
                            j.there@ if
                                copy file_read 0 assert= copy "-journal" str_cat file_read 0 assert= let b:str jb:str in
                                    copy O_RDWR 0 open_file 0 assert= copy _sq_new let db:Sqlite in
                                        steps 64 da_new !  database-fd db.fd@ !
                                        db sq_close
                                    end
                                    copy sq_open_write let db:Sqlite in database-fd db.fd@ ! db sq_close end
                                    steps @ let undo in
                                        steps 0 !
                                        undo da_len 1 + for n in
                                            8 for cut in
                                                d b disk-set  j jb disk-set
                                                undo d j n cut disks-after
                                                copy d j disks-write
                                                copy text-after old assert-str=
                                            end
                                        end
                                        undo steps-free
                                    end
                                end
                            end
                        end
                    end
                    d.bytes@ DISK_ROOM blk_free  j.bytes@ DISK_ROOM blk_free
                end
                list steps-free
            end
        end
    end
end

test "a write that fails leaves the old state, and the file can be used on"
    "a.db" scratch-path let path:str in
        path a-base
        path 0 db-text let old:str in
            0 let n in
                begin
                    path sq_open_write let db:Sqlite in
                        steps 64 da_new !  database-fd db.fd@ !  fail-at n !
                        0 try db 1 the-change catch caught end let code in
                            steps @ steps-free steps 0 !
                            code 0 == if
                                db sq_close
                                fail-at @ -1 != if break end
                                # (that the directory is not synced is no error)
                                path a-base  1 n+! continue
                            end
                            code ENOSPC neg assert=
                            path 0 db-text old assert-str=
                            path "-journal" str_cat exists? assert-false
                            # the same Sqlite goes on
                            db "t" 5 sq-update n:int in 5 end 1 assert=
                            db "t" sq-insert name:str in "later" end drop
                            db sq_close
                            path db-problems "" assert-str=
                            path a-base
                        end
                    end
                    n 1 + n!
                again
                # (one write takes many pages, so there are few)
                n 8 assert>
            end
        end
    end
end

test "the journal of another program is undone, one of a program at work is not"
    "tools/l2tests/sqlite/hot.db" "hot.db" scratch-path copy_file 0 assert=
    "tools/l2tests/sqlite/hot.db-journal" "hot.db-journal" scratch-path copy_file 0 assert=
    "hot.db" scratch-path let path:str in
        path file_read 0 assert= path "-journal" str_cat file_read 0 assert= let b:str j:str in
            path text-after let text:str in
                text "300\n1|1|row 1\n" assert-starts-with
                # by sqlite3 the same
                sqlite3? if
                    path b file_write ignore  path "-journal" str_cat j file_write ignore
                    path "pragma integrity_check;" sqlite3 "ok\n" assert-str=
                    path 0 db-text text assert-str=
                end
            end
        end
    end
end

# The text of row id: up to 5000 bytes that begin with its number.
[*, id:int | round:int] -> [*, addr:ptr | len:int]
word long-text
    let id round in
        id 1009 * round 731 * + 5000 % 64 strbuf_new let n sb in
            sb id strbuf_append_int drop
            while sb strbuf_len n < do sb 'a' id sb strbuf_len + 26 % + strbuf_append_char drop end
            sb strbuf_detach
        end
    end
end

test "walks and long values whose pages are all over the file, with little memory and much"
    "a.db" made let db:Sqlite in
        512 db.page_size!
        db "CREATE TABLE t(id INTEGER PRIMARY KEY, n INT, s TEXT)" sq_define drop
        db "CREATE INDEX ts ON t(n, s)" sq_define drop
        # (what is deleted leaves its pages to others: no value's follow each other for long)
        3 for round in
            db sq-transaction
                90 for i in
                    i round + 3 % 0 == round 0 == or if
                        db "t" i sq_delete drop
                        i round long-text let s:str in db "t" sq-insert id:int n:int s:str in i i 7 * 90 % s end drop s str_free end
                    end
                end
            end
        end
        db sq_close
    end
    "a.db" scratch-path holds-together
    "a.db" scratch-path sq_open let db:Sqlite in
        [ 1 3000 40000 10000000 ] let sizes in
            4 for k in
                sizes k arr_get db.cache!
                2 for back in
                    0 db "t" sq_rows back if sq_reverse end let count c:SqRows in
                        while c sq_next do
                            c sq_rowid let i in
                                back if 89 count - else count end i assert=
                                i 1 + 3 % 0 == if 1 elif i 2 + 3 % 0 == if 2 else 0 end i swap long-text let want:str in
                                    c 2 sq_text want assert-str=  want str_free
                                end
                            end
                            1 count+!
                        end
                        c sq_rows_free  count 90 assert=
                    end
                end
                0 db "ts" sq_rows_by let count c:SqRows in
                    while c sq_next do c 1 sq_int count assert=  1 count+! end
                    c sq_rows_free  count 90 assert=
                end
                db "ts" sq_rows_by let c:SqRows in c sq_count 90 assert= c sq_rows_free end
            end
            sizes arr_free
        end
        db sq_close
    end
end

# How many rows the walk has: each must be one that is there, and those with
# the same value in the order of their rowids.
[*, c:SqRows | vals:ptr] -> [* | n:int]
word walk-count
    0 -1 -1 let c:SqRows vals n last id in
        while c sq_next do
            c sq_rowid c 1 sq_int let r a in
                vals r da_get a assert=
                a last == if c.backwards@ if r id < else r id > end assert-true end
                r id!  a last!  1 n+!
            end
        end
        n
    end
end

[*, vals:ptr, lo:int | hi:int] -> [* | n:int]
word between
    0 let vals lo hi n in
        vals da_len for i in vals i da_get let a in a 0 >= a lo >= and a hi <= and if 1 n+! end end end
        n
    end
end

[* | a:int] -> [* | vs:SqValues]
word values-of sq_values_new let a vs:SqValues in vs a sq_add_int vs end end

# Walks look for the next key from the place of the one before (sq_find, and
# sq_rewind with sq_only): what they find is compared with a list of the rows.
test-each "walks that stay open find each row, also after changes" ( 1 512 7 ) ( 2 1024 40 ) ( 3 4096 3000 ) ( 4 512 3000 )
    3000 1000 da_new RNG_SIZE halloc let seed size wide rows vals rng in
        rng seed xs64_init rng!
        "a.db" made let db:Sqlite in
            size db.page_size!
            db "CREATE TABLE t(id INTEGER PRIMARY KEY, a INT, s TEXT)" sq_define drop
            db "CREATE INDEX up ON t(a)" sq_define drop
            db "CREATE INDEX down ON t(a DESC)" sq_define drop
            db "CREATE INDEX texts ON t(s)" sq_define drop
            db sq_begin
            rows for i in
                # (first without gaps, then with)
                i 1500 < i 3 % 0 == or if rng wide rng_below else -1 end let a in
                    vals a da_push vals!
                    a 0 >= if db "t" sq-insert id:int a:int s:str in i a a "w%d" sprintf end drop end
                end
            end
            db "t" sq_rows 3 da_new "up down texts" ' ' split_char let table:SqRows walks names in
                3 for i in walks db names i strlist_get sq_rows_by da_push walks! end
                names strlist_free
                0 let near in
                4000 for turn in
                    rng 4 rng_below if near rng 9 rng_below + 4 - 0 max rows 1 - min else rng rows rng_below end near!
                    vals near da_get rng wide rng_below rng 12 rng_below let old new what in
                        what 0 == turn 1000 > and if
                            old 0 < if db "t" sq-insert id:int a:int s:str in near new new "w%d" sprintf end drop
                            elif new 1 band if db "t" near sq-update a:int s:str in new new "w%d" sprintf end 1 assert=
                            else db "t" near sq_delete 1 assert=  -1 new! end
                            vals new near swap da_set_at
                        elif what 6 < if
                            table near sq_find old 0 >= assert=
                            old 0 >= if
                                table 1 sq_int old assert=
                                # and the rows after it
                                rng 4 rng_below for
                                    1 near+!
                                    while near rows < and-if vals near da_get 0 < end do 1 near+! end
                                    table sq_next near rows < assert=
                                    near rows >= if rows 1 - near! break end
                                    table sq_rowid near assert=
                                end
                            end
                        else
                            rng 3 rng_below let which in
                                walks which da_get as SqRows sq_rewind let c:SqRows in
                                    rng 8 rng_below 0 == if c sq_reverse drop end
                                    what 10 < if
                                        old 0 >= if old new! end
                                        which 2 == if sq_values_new else new values-of end let key:SqValues in
                                            which 2 == if key new "w%d" sprintf sq_add_text end
                                            c key sq_only drop  key sq_values_free
                                        end
                                        # (now and then it is left in the middle)
                                        what 9 == if c sq_next drop else c vals walk-count vals new new between assert= end
                                    elif which 2 < if
                                        new new rng 30 rng_below + let lo hi in
                                            which if hi lo else lo hi end values-of swap values-of let to:SqValues from:SqValues in
                                                c from sq_from to sq_to drop
                                                from sq_values_free to sq_values_free
                                            end
                                            c vals walk-count vals lo hi between assert=
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
                end
                table sq_rows_free  3 for i in walks i da_get as SqRows sq_rows_free end  walks da_free
            end
            db sq_commit db sq_close
        end
        vals da_free rng hfree
    end
    "a.db" scratch-path holds-together
end

test "integers of every size are found in an index, and the rows on both sides"
    "a.db" made let db:Sqlite in
        db "CREATE TABLE t(id INTEGER PRIMARY KEY, a)" sq_define drop
        db "CREATE INDEX up ON t(a)" sq_define drop
        db "CREATE INDEX down ON t(a DESC)" sq_define drop
        64 da_new let all in
            [ 0 0x7fffffffffffffff 0x8000000000000000 ] let ends in 3 for i in all ends i arr_get da_push all! end ends arr_free end
            62 for k in 3 for d in 2 for sign in
                1 k shl d 1 - + sign if neg end let n in
                    0 all da_len for i in all i da_get n == or end not if all n da_push all! end
                end
            end end end
            db sq-transaction
                all da_len for i in db "t" sq-insert id:int a:int in i all i da_get end drop end
                # others that sort before and after them
                db "t" sq-insert id:int in 1000 end drop
                db "t" sq-insert id:int a:str in 1001 "text" end drop
            end
            all da_len for i in
                all i da_get 0 0 let n less more in
                    all da_len for j in
                        all j da_get let m in m n < if 1 less+! end m n > if 1 more+! end end
                    end
                    2 for down in
                        down if "down" else "up" end let ix:str in
                            db ix n sq_where_int let c:SqRows in
                                c sq_next assert-true  c sq_rowid i assert=  c sq_next assert-false
                                c sq_rows_free
                            end
                            sq_values_new let key:SqValues in
                                key n sq_add_int
                                # (NULL is before all integers, a text after them)
                                db ix sq_rows_by key sq_from let c:SqRows in c sq_count down if less else more end 2 + assert= c sq_rows_free end
                                db ix sq_rows_by key sq_to let c:SqRows in
                                    0 while c sq_next do 1 + end down if more else less end 2 + assert=
                                    c sq_rows_free
                                end
                                db ix sq_rows_by key sq_from sq_reverse let c:SqRows in
                                    0 while c sq_next do 1 + end down if less else more end 2 + assert=
                                    c sq_rows_free
                                end
                                key sq_values_free
                            end
                        end
                    end
                end
            end
            all da_free
        end
        db sq_close
    end
end

test "gaps in a page are used again, and the page is put together when none is long enough"
    "a.db" made let db:Sqlite in
        512 db.page_size!
        db "CREATE TABLE t(id INTEGER PRIMARY KEY, s TEXT)" sq_define drop
        db sq-transaction 8 for i in "x" 40 str_repeat let s:str in db "t" sq-insert id:int s:str in i s end drop s str_free end end end
        "a.db" scratch-path file_size 0 assert= let before in
            400 for k in
                k 5 * 8 % k 13 * 50 % let i n in
                    db "t" i sq_delete 1 assert=
                    "y" n str_repeat let s:str in db "t" sq-insert id:int s:str in i s end drop s str_free end
                end
                k 40 % 0 == if "a.db" scratch-path db-problems "" assert-str= end
            end
            "a.db" scratch-path file_size 0 assert= before assert=
        end
        db sq_close
    end
    "a.db" scratch-path holds-together
end

# ---------------------------------------------------------------------------
#  Beside sqlite3
# ---------------------------------------------------------------------------

test "random changes hold together, and sqlite3 comes to the same rows"
    l2s "tools/l2tests/sqlite_write_fuzz.sl" root-path cmd_arg "--no-cache" cmd_arg "--check-memory" cmd_arg
    "--temp-dir" cmd_arg "tmp" scratch-path cmd_arg "-o" cmd_arg "fuzz" scratch-path cmd_arg run
    code 0 assert=
    12 for seed in
        "f" seed int>s str_cat scratch-path "g" seed int>s str_cat scratch-path let f:str g:str in
            "fuzz" scratch-path cmd_new f cmd_arg seed 90 + int>s cmd_arg "500" cmd_arg
            seed 4 % match [0] => "4096" [1] => "1024" [2] => "65536" [_] => "512" end cmd_arg
            seed 3 % match [0] => "UTF-8" [1] => "UTF-16le" [_] => "UTF-16be" end cmd_arg run
            err "" assert-str=  code 0 assert=
            sqlite3? if
                g "pragma synchronous=off;\n" out str_cat sqlite3 "" assert-str=
                f "pragma integrity_check;" sqlite3 "ok\n" assert-str=
                f 0 db-text g 0 db-text assert-str=
            end
        end
    end
end

test "writing to damaged files gives errors, never a crash (--check-memory)"
    l2s "tools/l2tests/sqlite_fuzz.sl" root-path cmd_arg "--no-cache" cmd_arg "--check-memory" cmd_arg
    "--temp-dir" cmd_arg "tmp" scratch-path cmd_arg "-o" cmd_arg "damage" scratch-path cmd_arg run
    code 0 assert=
    "a.db" made let db:Sqlite in
        512 db.page_size!
        db "CREATE TABLE t(id INTEGER PRIMARY KEY, a, b)" sq_define drop
        db "CREATE INDEX ta ON t(a)" sq_define drop
        db "CREATE TABLE w(k, a TEXT, b INT, PRIMARY KEY(a, b)) WITHOUT ROWID" sq_define drop
        db "CREATE TABLE u(x UNIQUE, y)" sq_define drop
        db sq-transaction
            60 for i in
                db "t" sq-insert a:int b:str in i 7 * 60 % "some text of a row" end drop
                db "w" sq-insert k:int a:str b:int in i "text" i 11 * 60 % end drop
                db "u" sq-insert x:int in i end drop
            end
            30 for i in db "u" i sq_delete drop end
        end
        db sq_close
    end
    "damage" scratch-path cmd_new "a.db" scratch-path cmd_arg "3000" cmd_arg "60" cmd_arg "write" cmd_arg run
    code 0 assert=  err "" assert-str=  out "1\n" assert-str=
end

test "sqlite3 and this library take turns on one file"
    require-sqlite3
    "a.db" made "a.db" scratch-path let db:Sqlite path:str in
        db "CREATE TABLE t(a UNIQUE, b)" sq_define drop
        5 for i in
            path "insert into t select value + (select count(*) from t), 'lite' from generate_series(1, 100);" sqlite3 "" assert-str=
            db sq-transaction 100 for k in db "t" sq-insert a:int b:str in 1000 i 100 * + k + "l2" end drop end end
            path "delete from t where b = 'l2' and a % 3 = 0; select count(*) from t;" sqlite3 2drop
            db "t" i 3 * 1 + sq_delete 1 assert=
            path "create table if not exists u(x); insert into u values(1); pragma integrity_check;" sqlite3 "ok\n" assert-str=
        end
        db "u" sq_rows dup sq_count 5 assert= sq_rows_free
        # each waits for the other
        db sq_begin  db "u" sq-insert x:int in 5 end drop
        path "insert into u values(6);" sqlite3 "database is locked" assert-contains
        path "select count(*) from u;" sqlite3 "5\n" assert-str=
        db sq_commit
        path "select count(*) from u;" sqlite3 "6\n" assert-str=
        db sq_close
        path holds-together
    end
end
