# sqlite.sl: recorded files (tools/l2tests/sqlite, make.sh there says how),
# keys and limits, WAL files, journals, locks, damaged files; and, where
# sqlite3 is installed, random databases read by both.
#
#   tools/l2tests/run.sh tools/l2tests/test_sqlite.sl

import ./support.sl
import ./sqlite_support.sl
import hash.sl

#recorded [* | name:str] -> [*, path:str]
# A recorded file.
word recorded let n:str in "tools/l2tests/sqlite/" n str_cat end end

#copied [* | name:str] -> [*, path:str]
# A recorded file copied to the scratch directory.
word copied
    let n:str in n recorded n scratch-path copy_file 0 assert= n scratch-path end
end

#require-sqlite3 [*] -> [*]
word require-sqlite3 sqlite3? not if "sqlite3 is not installed" skip-test end end

#text-of [* | c:SqRows] -> [*, addr | len]
# The walk's rows as rows-text gives them; frees the walk.
word text-of 64 strbuf_new let c:SqRows sb in sb c rows-text sb strbuf_detach end end

#names-of [* | c:SqRows] -> [*, addr | len]
# The first column of the walk's rows, a comma after each.
word names-of
    64 strbuf_new let c:SqRows sb in
        c sq-each c in sb c 0 sq_append ',' strbuf_append_char drop end
        sb strbuf_detach
    end
end

test "all rows of a recorded file, both ways, and by its indexes"
    # (compared by hash with what sqlite3 printed; with it, line by line)
    2 for back in
        "kinds.db" recorded back db-text let text:str in
            sqlite3? if text "kinds.db" copied let path:str in path back db-sql path 2swap sqlite3 end assert-str= end
            text fnv1a64 back if 0x27543d5f995a7955 else 0x5c0dc347fff46a51 end assert=
        end
    end
end

test-each "a double's 15 digits are SQLite's, also in the middle between two"
    ( 0x4001b5ad6b5ad6b6 "2.21370967741935" ) ( 0x42dc12218377de60 "123456789012346.0" )
    ( 0x40c0f00a140f1c4a "8672.07873715287" ) ( 0x41726839432b6912 "19301268.1980982" )
    ( 0x3fb999999999999a "0.1" ) ( 0x8000000000000000 "0.0" ) ( 0x54b249ad2594c37d "1.0e+100" )
    let bits want:str in
        32 strbuf_new let sb in sb bits as float _sq_real_text strbuf_str want assert-str= sb strbuf_free end
    end
end

test "UTF-16, and bytes reserved in each page"
    "utf16.db" recorded sq_open let db:Sqlite in
        db.encoding@ 3 assert=  db.usable@ 1000 assert=
        db "t" sq_rows text-of "5
1|Żuk|ab|end##
2|ALA|żuk|end
3|ala|Ab|enc
4|😀 smile|😀|end a
5|zebra|～|
" "#" " " replace assert-str=
        db "ta" sq_rows_by names-of "ALA,ala,zebra,Żuk,😀 smile," assert-str=
        db "tb" sq_rows_by sq_reverse names-of "zebra,😀 smile,ALA,Żuk,ala," assert-str=
        db "ta" "Ala" sq_where_text names-of "ALA,ala," assert-str=
        db "tb" "～" sq_where_text names-of "zebra," assert-str=
        db "tb" "😀" sq_where_text names-of "😀 smile," assert-str=
        db "tc" "end " sq_where_text names-of "Żuk,ALA," assert-str=
        db sq_close
    end
end

test "what is only in the WAL file, up to its last transaction"
    "wal.db" copied "wal.db-wal" copied 2drop let path:str in
        path sq_open let db:Sqlite in
            db.wal@ 1 assert=
            db "t" sq_rows text-of "2\n1|1|first\n2|2|second\n" assert-str=
            db "late" sq_rows text-of "1\n1|in the WAL only\n" assert-str=
            db "late" sq_rows text-of "1\n1|in the WAL only\n" assert-str=
            db sq_close
        end
        path "-shm" str_cat exists? assert-false
        # without it the database alone is older
        path "-wal" str_cat unlink 0 assert=
        path 0 db-text "1\n1|1|first\n" assert-str=
        # one that ends in the middle of a page, one with a changed byte
        "wal.db-wal" recorded file_read assert-true let w:str in
            path "-wal" str_cat w.ptr 400 file_write 0 assert>=
            path 0 db-text "1\n1|1|first\n" assert-str=
            path "-wal" str_cat w.ptr 32 536 + 100 + file_write 0 assert>=
            path 0 db-text "2\n1|1|first\n2|2|second\n" assert-str=
            w.ptr 100 + 7 u8!
            path "-wal" str_cat w file_write 0 assert>=
            path 0 db-text "1\n1|1|first\n" assert-str=
        end
    end
end

test "a change that was not finished is no state to read"
    "hot.db" copied "hot.db-journal" copied 2drop let path:str in
        0 try path sq_open drop catch caught end SQ_HOT_JOURNAL assert=
        caught-msg "hot.db: a program was stopped while it wrote to it: open it for writing once" assert-contains
        # a journal that says it is empty, and one of a program that is at work
        "hot.db" copied ".at-work" str_cat drop drop
        path O_RDWR 0 open_file as Fd let fd:Fd in
            fd path _sq_new let other:Sqlite in
                other fd 1 0x40000001 1 _sq_lock 0 assert=
                path sq_open let db:Sqlite in db "t" sq_rows dup sq_count 300 assert= sq_rows_free db sq_close end
                other sq_close
            end
        end
        path "-journal" str_cat let j:str in
            j "" file_write drop
            path sq_open sq_close
            j "\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0" file_write drop
            path sq_open sq_close
        end
    end
end

test "the read lock: from the first walk to the last"
    "kinds.db" copied let path:str in
        path O_RDWR 0 open_file as Fd path _sq_new let other:Sqlite in
            path sq_open let db:Sqlite in
                50 db.wait!  20 other.wait!
                # (what a writer needs at its commit)
                other other.fd@ 1 0x40000002 510 _sq_lock 0 assert=
                0 try db "people" sq_rows drop catch caught end SQ_LOCKED assert=
                caught-msg "kinds.db: locked by another program that writes" assert-ends-with
                db.walks@ 0 assert=  db.holds@ 0 assert=
                other other.fd@ 2 0x40000002 510 _sq_lock 0 assert=
                db "people" sq_rows db "word" sq_rows let a:SqRows b:SqRows in
                    a sq_next assert-true
                    other other.fd@ 1 0x40000002 510 _sq_lock_wait EAGAIN neg assert=
                    a sq_rows_free
                    other other.fd@ 1 0x40000002 510 _sq_lock EAGAIN neg assert=
                    # one that waits for the readers to go lets no new one in
                    other other.fd@ 1 0x40000000 1 _sq_lock 0 assert=
                    b sq_next assert-true
                    b sq_rows_free
                    0 try db sq_hold catch caught end SQ_LOCKED assert=
                    other other.fd@ 2 0x40000000 1 _sq_lock 0 assert=
                end
                other other.fd@ 1 0x40000002 510 _sq_lock 0 assert=
                other other.fd@ 2 0x40000002 510 _sq_lock 0 assert=
                db sq_hold
                other other.fd@ 1 0x40000002 510 _sq_lock EAGAIN neg assert=
                db "people" sq_rows sq_rows_free
                other other.fd@ 1 0x40000002 510 _sq_lock EAGAIN neg assert=
                db sq_release
                other other.fd@ 1 0x40000002 510 _sq_lock 0 assert=
                db sq_close
            end
            other sq_close
        end
    end
end

#young [*, db:Sqlite | age] -> [*, addr | len]
# The first name of an age below that.
word young
    let db:Sqlite max in
        db "people" sq_rows sq-each name:str age:int in age max < if name str_copy ret end end
        "none" str_copy
    end
end

test "sq-each: the columns as locals, and the walk freed at every way out"
    "kinds.db" recorded sq_open let db:Sqlite in
        0 0 let ages longest in
            db "people" sq_rows sq-each age:int note:str in
                ages age + ages!
                note.len longest max longest!
            end
            ages 8394179 assert=  longest 3000 assert=
        end
        # the walk by a name, the rowid, a double, no column at all
        db "people" 2002 sq_row sq-each c rowid:int w:float age:str in
            rowid 2002 assert=  w 3.5 0.0 assert-float~  age "12x" assert-str=
            c 2 sq_kind SqKind.text assert=  c 4 sq_kind SqKind.text assert=
        end
        0 let n in db "word" sq_rows sq-each in n 1 + n! end n 35 assert= end
        # break, continue, and one in another
        0 let hits in
            db "word" sq_rows sq-each w:str n:int in
                n 2 == if continue end
                db "word_n" n sq_where_int sq-each w:str in hits 1 + hits! break end
                w "house" streq if break end
            end
            hits 2 assert=
        end
        db 5 young "Zoe " assert-str=  db -1000 young "none" assert-str=
        db.walks@ 0 assert=
        0 try db "people" sq_rows sq-each name:str in 77 throw end catch caught end 77 assert=
        0 try db "people" sq_rows sq-each nam:str in end catch caught end SQ_NOT_FOUND assert=
        caught-msg "kinds.db: the table people has no column nam" assert-ends-with
        db.walks@ 0 assert=  db.holds@ 0 assert=
        db sq_close
    end
end

test-each "sq-each: what is wrong with its names"
    ( "sq-each a b in end" "'b' has no kind" )
    ( "sq-each a:int:x in end" "'a:int:x' is no name with a kind" )
    ( "sq-each 5:int in end" "'5:int' is no name with a kind" )
    let use:str why:str in
        "bad.sl" "import stdlib.sl\nimport sqlite.sl\nword f sq_rows " use str_cat "\nend\nword main 0 end\n" str_cat write-scratch
        let p:str in l2s p cmd_arg "--check" cmd_arg run end
        code 1 assert=
        err "error[sq-each-invalid]" assert-contains
        err why assert-contains
    end
end

test "a row by its rowid, and where a walk goes on from it"
    "kinds.db" recorded sq_open let db:Sqlite in
        db "people" 6 sq_row names-of "6," assert-str=
        db "people" 7 sq_row names-of "" assert-str=
        db "people" 9223372036854775807 sq_row names-of "9223372036854775807," assert-str=
        db "people" -5 sq_row names-of "-5," assert-str=
        db "people" sq_rows let c:SqRows in
            c 90 sq_find assert-true  c 1 sq_text "p30" assert-str=
            c sq_next assert-true  c sq_rowid 93 assert=
            c 91 sq_find assert-false
            0 try c sq_rowid drop catch caught end SQ_MISUSE assert=
            c 3000 sq_find assert-true  c 5 sq_text "Gdynia" assert-str=
            c sq_rewind sq_next assert-true  c sq_rowid -5 assert=
            c sq_rows_free
        end
        0 try db "word" 1 sq_row drop catch caught end SQ_MISUSE assert=
        db.walks@ 0 assert=
        db sq_close
    end
end

#key1 [* | n:int] -> [* | vs:SqValues]
word key1 sq_values_new let n vs:SqValues in vs n sq_add_int vs end end

test "limits of a walk by rowid"
    "kinds.db" recorded sq_open sq_values_new let db:Sqlite v:SqValues in
        db "people" sq_rows 1999 key1 sq_from 3000 key1 sq_to names-of "2000,2001,2002,3000," assert-str=
        db "people" sq_rows 1999 key1 sq_from 3000 key1 sq_to sq_reverse names-of "3000,2002,2001,2000," assert-str=
        db "people" sq_rows 1999 key1 sq_from 3000 key1 sq_to let c:SqRows in
            c sq_count 4 assert=  c sq_count 4 assert=
            c sq_next assert-true
            0 try c 5 key1 sq_only drop catch caught end SQ_MISUSE assert=
            c sq_rows_free
        end
        db "people" sq_rows 5 key1 sq_from 4 key1 sq_to names-of "" assert-str=
        # a key that is no integer: between two, a text of digits, one of letters
        v 2000.5 sq_add_real  db "people" sq_rows v sq_from 2002 key1 sq_to names-of "2001,2002," assert-str=
        db "people" sq_rows v sq_only names-of "" assert-str=
        v sq_values_clear v "2001" sq_add_text  db "people" sq_rows v sq_only names-of "2001," assert-str=
        v sq_values_clear v "x" sq_add_text  db "people" sq_rows v sq_from names-of "" assert-str=
        db "people" sq_rows v sq_to dup sq_count 140 assert= sq_rows_free
        v sq_values_clear v sq_add_null  db "people" sq_rows v sq_to names-of "" assert-str=
        db "people" sq_rows v sq_only names-of "" assert-str=
        v sq_values_clear v 1e300 sq_add_real  db "people" sq_rows v sq_to dup sq_count 140 assert= sq_rows_free
        db "people" sq_rows v sq_from names-of "" assert-str=
        v 1 sq_add_int
        db "people" sq_rows let c:SqRows in
            0 try c v sq_only drop catch caught end SQ_MISUSE assert=
            c sq_rows_free
        end
        v sq_values_free
        db sq_close
    end
end

test "finding by an index"
    "kinds.db" recorded sq_open sq_values_new let db:Sqlite v:SqValues in
        # NOCASE, a number in a text column, two columns, one DESC with RTRIM
        db "sqlite_autoindex_people_1" "ŁÓDŹ" sq_where_text names-of "" assert-str=
        db "sqlite_autoindex_people_1" "ZOE " sq_where_text names-of "-5," assert-str=
        db "people_age" 7 sq_where_int names-of "3,543," assert-str=
        db "people_age" "20" sq_where_text names-of "510," assert-str=
        db "word" "pl" sq_where_text names-of "dom,kot," assert-str=
        v "pl" sq_add_text v "kot" sq_add_text
        db "word" v sq_where names-of "kot," assert-str=
        db "word_n" 2 sq_where_int names-of "cat,kot," assert-str=
        v "x" sq_add_text
        0 try db "word" v sq_where drop catch caught end SQ_MISUSE assert=
        0 try db "nothing" 1 sq_where_int drop catch caught end SQ_NOT_FOUND assert=
        0 try db "people" 1 sq_where_int drop catch caught end SQ_NOT_FOUND assert=
        db.walks@ 0 assert=
        v sq_values_free
        db sq_close
    end
end

# A column added later whose DEFAULT is a blob: its bytes, not a buffer never
# written.
test "a blob for a default"
    require-sqlite3
    "blob.db" scratch-path let path:str in
        path "create table t(a); insert into t values(1); alter table t add column b default x'00ff7A10'; alter table t add column c default -7;" sqlite3 "" assert-str=
        path sq_open let db:Sqlite in
            db "t" 1 sq_row sq-each c in
                c 1 sq_blob let b n in n 4 assert=  b be32@ 0x00ff7a10 assert= end
                c 2 sq_int -7 assert=
            end
            db sq_close
        end
    end
end

test "what sq_text, sq_int and sq_real make of each kind of value"
    "kinds.db" recorded sq_open let db:Sqlite in
        db "people" 1000000000000 sq_row sq-each c w:str in
            w "-2.5" assert-str=  c 3 sq_int -2 assert=  c 2 sq_text "-129" assert-str=  c 2 sq_real -129.0 0.0 assert-float~
            c 4 sq_kind SqKind.text assert=  c 4 sq_text nip 3000 assert=
            c 1 sq_int 0 assert=  c SQ_ROWID sq_int 1000000000000 assert=
        end
        db "people" -5 sq_row sq-each c in
            c 2 sq_null? assert-true  c 2 sq_int 0 assert=  c 2 sq_text "" assert-str=  c 2 sq_real 0.0 0.0 assert-float~
            c 3 sq_text "1.0e+300" assert-str=  c 3 sq_int 0x7fffffffffffffff assert=
            c 4 sq_blob let b n in n 3 assert= b be32@ 8 shr 0xff10 assert= end  c 4 sq_kind SqKind.blob assert=
        end
        db "people" 2002 sq_row sq-each c in
            c 2 sq_int 12 assert=  c 2 sq_real 12.0 0.0 assert-float~  c 3 sq_int 3 assert=
            # what the row has none of: the columns came later
            c 5 sq_text "Kraków" assert-str=  c 6 sq_kind SqKind.real assert=  c 6 sq_text "5.0" assert-str=
            0 try c 7 sq_int drop catch caught end SQ_MISUSE assert=
            0 try c -1 sq_int drop catch caught end SQ_MISUSE assert=
        end
        db "people" sq_rows let c:SqRows in
            0 try c 0 sq_int drop catch caught end SQ_MISUSE assert=
            sq_values_new let v:SqValues in
                c sq_next assert-true  v c sq_values_row  v sq_values_count 7 assert=
                v sq_values_free
            end
            c sq_rows_free
        end
        db sq_close
    end
end

test "the tables, their columns and indexes"
    "kinds.db" recorded sq_open let db:Sqlite in
        db sq_table_count 4 assert=
        db "PEOPLE" sq_table let t:SqTable in
            t.name@ "people" assert-str=  t.rowid@ 0 assert=  t.triggers@ 1 assert=
            t sq_column_count 7 assert=
            t "City" sq_column 5 assert=  t "none" sq_column -1 assert=
            t 5 sq_column_at let c:SqColumn in c.type@ "text" assert-str= c.default_sql@ "'Kraków'" assert-str= c.has_default@ 1 assert= end
            t sq_index_count 2 assert=
            t 1 sq_index_at let ix:SqIndex in
                ix.name@ "people_age" assert-str=  ix.count@ 2 assert=
                ix 0 sq_key_at SqKey.desc@ 1 assert=  ix 1 sq_key_at SqKey.collation@ SqCollation.rtrim assert=
            end
        end
        db "word" sq_table SqTable.keyed@ 1 assert=
        db "old" sq_table SqTable.form@ SqForm.view assert=
        db "people_age" sq_index SqIndex.unique@ 0 assert=
        db "people" sq_has_table? assert-true  db "peoples" sq_has_table? assert-false
        0 try db "old" sq_rows drop catch caught end SQ_UNSUPPORTED assert=
        caught-msg "old is a view: its rows are not in the file" assert-contains
        0 try db "peoples" sq_table drop catch caught end SQ_NOT_FOUND assert=
        0 try db 4 sq_table_at drop catch caught end SQ_MISUSE assert=
        # the table of tables is one too
        db "sqlite_schema" sq_rows sq_reverse sq-each type:str name:str in type "trigger" assert-str= name "tr" assert-str= break end
        db sq_close
    end
end

test "files that are no database, and an empty one"
    0 try "nothing.db" recorded sq_open drop catch caught end ENOENT neg assert=
    caught-msg "nothing.db: cannot open it: No such file or directory" assert-ends-with
    0 try "make.sh" recorded sq_open drop catch caught end SQ_NOT_A_DATABASE assert=
    0 try "short" "SQLite" write-scratch sq_open drop catch caught end SQ_NOT_A_DATABASE assert=
    0 try "tools" sq_open drop catch caught end 0 assert!=
    "empty" "" write-scratch sq_open let db:Sqlite in
        db sq_table_count 0 assert=
        db "sqlite_schema" sq_rows sq_rows_free
        db sq_close
    end
end

test "damaged files give errors, never a wrong read (--check-memory)"
    l2s "tools/l2tests/sqlite_fuzz.sl" root-path cmd_arg "--no-cache" cmd_arg "--check-memory" cmd_arg
    "--temp-dir" cmd_arg "tmp" scratch-path cmd_arg "-o" cmd_arg "fuzz" scratch-path cmd_arg run
    code 0 assert=
    3 for i in
        i match [0] => "kinds.db" [1] => "utf16.db" [_] => "wal.db" end let name:str in
            "wal.db-wal" copied 2drop
            "fuzz" scratch-path cmd_new name copied cmd_arg 1000 i * int>s cmd_arg "250" cmd_arg run
            code 0 assert=  err "" assert-str=  out "1\n" assert-str=
        end
    end
end

# ---------------------------------------------------------------------------
#  Beside sqlite3
# ---------------------------------------------------------------------------

test-each "random databases read as sqlite3 reads them"
    ( 512 "UTF-8" 0 150 ) ( 512 "UTF-16le" 32 120 ) ( 1024 "UTF-16be" 0 120 ) ( 1024 "UTF-8" 0 150 )
    ( 4096 "UTF-8" 32 150 ) ( 8192 "UTF-16le" 0 100 ) ( 65536 "UTF-8" 0 100 )
    let size enc:str reserve rows in
        require-sqlite3
        3 for seed in
            "db" seed int>s str_cat scratch-path let path:str in
                path seed size + size enc reserve rows random-sql sqlite3 reserve if "32\n" else "" end assert-str=
                2 for back in
                    path back db-text path path back db-sql sqlite3 assert-str=
                end
            end
        end
    end
end

test "a file that sqlite3 changes between two walks"
    require-sqlite3
    "a.db" scratch-path let path:str in
        path "create table t(a); insert into t values(1);" sqlite3 2drop
        path sq_open let db:Sqlite in
            db "t" sq_rows names-of "1," assert-str=
            db "t" sq_table let old:SqTable in
                path "insert into t values(2); create table u(b unique); insert into u values('x');" sqlite3 "" assert-str=
                db "t" sq_rows names-of "1,2," assert-str=
                old.stale@ 1 assert=
                old sq_rows_of names-of "1,2," assert-str=
                db "sqlite_autoindex_u_1" "x" sq_where_text names-of "x," assert-str=
                path "drop table t; vacuum;" sqlite3 "" assert-str=
                0 try old sq_rows_of drop catch caught end SQ_NOT_FOUND assert=
                old.name@ "t" assert-str=
            end
            # a walk shows the state it began with, and has the writer wait
            db "u" sq_rows let c:SqRows in
                path "insert into u values('y');" sqlite3 "locked" assert-contains
                c names-of "x," assert-str=
            end
            path "insert into u values('y'); pragma page_size=8192; vacuum;" sqlite3 "" assert-str=
            db "u" sq_rows names-of "x,y," assert-str=
            db.page_size@ 8192 assert=
            path "pragma journal_mode=wal; insert into u values('z');" sqlite3 "wal\n" assert-str=
            db "u" sq_rows names-of "x,y,z," assert-str=
            db sq_close
        end
        path "pragma integrity_check;" sqlite3 "ok\n" assert-str=
    end
end

#consistent [*, db:Sqlite | last] -> [* | state]
# The sum of the values is 1000 in every state, by the index too: the number
# of the state, or -1.
word consistent
    let db:Sqlite last in
        db sq_hold
        0 0 0 let a b state in
            db "t" sq_rows sq-each v:int in a v + a! end
            db "tv" sq_rows_by sq-each v:int pad:str in b v + b! end
            db "g" sq_rows sq-each n:int in n state! end
            db sq_release
            a 1000 != b 1000 != or state last < or if -1 else state end
        end
    end
end

test-each "reading while sqlite3 writes" ( "wal" ) ( "delete" ) ( "persist" )
    let mode:str in
        require-sqlite3
        "live.db" scratch-path let path:str in
            path "pragma page_size=1024; pragma journal_mode=" mode str_cat "; create table t(id integer primary key, v int, pad); create index tv on t(v); create table g(n); insert into g values(0);
with recursive n(i) as (select 1 union all select i+1 from n where i<100) insert into t select i, 10, 'pad' from n;" str_cat sqlite3 2drop
            65536 strbuf_new let sb in
                sb ".timeout 10000\npragma synchronous=off; pragma wal_autocheckpoint=20;\n" strbuf_append drop
                400 for i in
                    sb "begin immediate; update t set v=v-7, pad=printf('%.*c'," strbuf_append i 37 * 400 % strbuf_append_int
                    ",'x') where id=" strbuf_append i 13 * 100 % 1 + strbuf_append_int
                    "; update t set v=v+7 where id=" strbuf_append i 29 * 100 % 1 + strbuf_append_int
                    "; update g set n=n+1; commit;\n" strbuf_append drop
                end
                "sqlite3" cmd_new "-batch" cmd_arg path cmd_arg ".read " "changes.sql" sb strbuf_str write-scratch str_cat cmd_arg cmd_spawn let pid in
                    path sq_open 0 let db:Sqlite state in
                        monotonic_ns 60000000000 + let until in
                            while state 400 < state 0 >= and monotonic_ns until < and do db state consistent state! end
                        end
                        state 400 assert=
                        db sq_close
                    end
                    pid wait_code 0 assert=
                end
                path "pragma integrity_check;" sqlite3 "ok\n" assert-str=
            end
        end
    end
end

test "sq_start: the first bytes of a long value, the rest of the row not read for it"
    require-sqlite3
    "s.db" scratch-path let path:str in
        path "create table t(id integer primary key, a, b, c text); create index ta on t(id, c); insert into t values(1, 'zażółć', zeroblob(3000000), 'after'), (2, 12345, null, printf('%.*c', 100000, 'x')), (3, 2.5, x'0102', '');" sqlite3 "" assert-str=
        path sq_open let db:Sqlite in
            db "t" sq_rows let c:SqRows in
                c sq_next assert-true
                # (a letter is not cut in two)
                c 1 4 sq_start 10 assert= "zaż" assert-str=
                c 1 5 sq_start 10 assert= "zaż" assert-str=
                c 1 99 sq_start 10 assert= "zażółć" assert-str=
                c 2 2 sq_start 3000000 assert= "\0\0" assert-str=
                c 2 sq_kind SqKind.blob assert=
                c.have@ 5000 assert<
                c 3 3 sq_start 5 assert= "aft" assert-str=
                c 2 sq_blob nip 3000000 assert=
                c sq_next assert-true
                c 1 2 sq_start 5 assert= "12345" assert-str=
                c 2 2 sq_start 0 assert= "" assert-str=
                c 3 6 sq_start 100000 assert= "xxxxxx" assert-str=
                c 3 sq_text nip 100000 assert=
                c sq_rows_free
            end
            # (by an index whose entries are long too)
            db "ta" sq_rows_by let c:SqRows in
                c sq_next assert-true c 2 sq_kind SqKind.blob assert= c 1 4 sq_start 10 assert= "zaż" assert-str=
                c sq_next assert-true c 3 2 sq_start 100000 assert= "xx" assert-str= c 1 sq_int 12345 assert=
                c sq_rows_free
            end
            db sq_close
        end
        path str_free
    end
end

test "sq_skip goes on as many times sq_next do, by a table and an index, both ways, with limits"
    require-sqlite3
    "k.db" scratch-path let path:str in
        path "pragma page_size=512; create table t(id integer primary key, a text); create index ta on t(a); with recursive c(i) as (select 1 union all select i+1 from c where i<900) insert into t select i*3, printf('%05d', i*7%901) from c;" sqlite3 "" assert-str=
        path sq_open let db:Sqlite in
            defer db sq_close end
            6 for way in
                way 1 band if db "ta" sq_rows_by else db "t" sq_rows end let c:SqRows in
                    way 2 / match
                        [0] =>
                        [1] => c sq_reverse drop
                        [_] => sq_values_new let vs:SqValues in
                            way 1 band if vs "00500" sq_add_text else vs 1500 sq_add_int end
                            c vs sq_to drop vs sq_values_free
                        end
                    end
                    # (the rowids in their order, then the same by leaps of several lengths)
                    1000 da_new let ids in
                        while c sq_next do ids c sq_rowid da_push ids! end
                        "1 2 3 7 50 899 900 901" split_ws let steps in
                            steps strlist_len for s in
                                steps s strlist_get parse_int drop let n in
                                    c sq_rewind drop
                                    0 let at in
                                        begin
                                            c n sq_skip let gone in
                                                at gone + at!
                                                gone n < if at ids da_len assert= break end
                                                c sq_rowid ids at 1 - da_get assert=
                                            end
                                        again
                                    end
                                end
                            end
                            steps strlist_free
                        end
                        ids da_free
                    end
                    c sq_rows_free
                end
            end
        end
        path str_free
    end
end
