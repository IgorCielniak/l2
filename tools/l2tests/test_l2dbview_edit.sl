# The changes that the database viewer collects (libs/dbview_edit.sl): what a
# typed text is as a value, and what one types for a value; one change for a
# row; that all is written or nothing, also when another program wrote to the
# file before, or between the try and the writing; what foreign keys refer to
# then; and which tables are refused.  test_l2dbview.sl has the screens.
#
#   tools/l2tests/run.sh tools/l2tests/test_l2dbview_edit.sl

import ./support.sl
import ./sqlite_support.sl
import ../../libs/dbview_edit.sl

#shop [*] -> [* | f:DbvFile]
# A new database, open for reading.
word shop
    "shop.db" scratch-path let path:str in
        path exists? if path unlink drop end
        path sq_create let db:Sqlite in
            db sq_no_sync
            db sq-transaction
                db "CREATE TABLE maker(id INTEGER PRIMARY KEY, name TEXT NOT NULL UNIQUE, born INT)" sq_define drop
                db "CREATE TABLE item(id INTEGER PRIMARY KEY, title TEXT DEFAULT 'none', maker INT REFERENCES maker, price REAL)" sq_define drop
                db "CREATE INDEX item_title ON item(title)" sq_define drop
                db "CREATE TABLE tag(item INT, tag TEXT, n INT, PRIMARY KEY(tag, item)) WITHOUT ROWID" sq_define drop
                db "CREATE TABLE plain(x, y BLOB)" sq_define drop
                db "maker" sq-insert name:str born:int in "Lem" 1921 end drop
                db "maker" sq-insert name:str born:int in "Tokarczuk" 1962 end drop
                db "maker" sq-insert name:str born:int in "Nobody" 0 end drop
                db "item" sq-insert title:str maker:int price:float in "Solaris" 1 12.5 end drop
                db "item" sq-insert title:str maker:int price:float in "Flights" 2 20.0 end drop
                db "item" sq-insert title:str maker:int in "Fiasko" 1 end drop
                db "tag" sq-insert item:int tag:str in 1 "sf" end drop
                db "tag" sq-insert item:int tag:str in 2 "travel" end drop
                db "plain" sq-insert x:int in 5 end drop
            end
            db sq_close
        end
        path dbv_open
    end
end

#shop-text [*] -> [*, addr | len]
# All rows of the file.
word shop-text "shop.db" scratch-path 0 db-text end

#other [*, n:int | name:str] -> [*]
# Another program gives maker n a name.
word other
    let n name:str in
        "shop.db" scratch-path sq_open_write let db:Sqlite in
            db "maker" n sq-update name:str in name end drop
            db sq_close
        end
    end
end

#row-of [*, f:DbvFile, table:str | id:int] -> [* | c:SqRows]
word row-of
    let f:DbvFile table:str id in
        f table dbv_set sq_values_new let s:DbvSet vs:SqValues in
            vs id sq_add_int  s dbv_plan
            s vs dbv_walk_at let c:SqRows in s dbv_set_free vs sq_values_free c end
        end
    end
end

#change [*, f:DbvFile, e:DbEdits, table:str, id:int, col:int | text:str] -> [*]
word change
    let f:DbvFile e:DbEdits table:str id col text:str in
        f table id row-of let c:SqRows in
            e c col f c.table@ col sq_column_at text dbe_typed dbe_set
            c sq_rows_free
        end
    end
end

#remove [*, f:DbvFile, e:DbEdits, table:str | id:int] -> [* | deleted:flag]
word remove
    let f:DbvFile e:DbEdits table:str id in
        f table id row-of let c:SqRows in e c dbe_delete c sq_rows_free end
    end
end

#add [*, f:DbvFile, e:DbEdits, table:str | texts:str] -> [*]
# A new row, its values between |; an empty one is not given.
word add
    let f:DbvFile e:DbEdits table:str texts:str in
        f.db@ table sq_table let t:SqTable in
            e t dbe_add let r:DbeRow in
                texts '|' split_char let l in
                    l strlist_len for i in l i strlist_get let s:str in s.len if r i f t i sq_column_at s dbe_typed dbe_put end end end
                    l strlist_free
                end
            end
        end
    end
end

#tried [*, e:DbEdits | f:DbvFile] -> [*, addr | len]
# The notes, or `error:` and why.
word tried
    64 strbuf_new let e:DbEdits f:DbvFile sb in
        try
            e f dbe_try let notes in
                notes strlist_len for i in sb notes i strlist_get strbuf_append "\n" strbuf_append sb! end
                notes dbe_notes_free
            end
        catch let err in
            sb "error: " strbuf_append err err_msg let msg:str in msg "shop.db: " index_of let at in at 0 >= if msg.ptr at + 9 + msg.len at - 9 - else msg end end end strbuf_append sb!
            err err_free
        end end
        sb strbuf_detach
    end
end

#error-is [*, err:ptr | want:str] -> [*]
# What a try left: an error with the text, not 0.
word error-is
    let err want:str in
        err 0 == if "no error" fail-test end
        err err_msg want assert-contains
        err err_free
    end
end

#writes [*, e:DbEdits | f:DbvFile] -> [*]
# Tries them and writes them with the notes that gave.
word writes let e:DbEdits f:DbvFile in e f dbe_try let notes in e f notes dbe_write notes dbe_notes_free end end end

#whole [*] -> [*]
# The file holds together, and sqlite3 thinks so too.
word whole
    "shop.db" scratch-path let path:str in
        path db-problems "" assert-str=
        sqlite3? if path "PRAGMA integrity_check;" sqlite3 "ok\n" assert-str= end
    end
end

#add-exact [*, sb:ptr | vs:SqValues] -> [* | sb:ptr]
# The value with its kind.
word add-exact
    SqValue.size halloc as SqValue let sb vs:SqValues v:SqValue in
        vs 0 v _sq_value_at
        sb v.kind@ match [SqKind.null] => "null " [SqKind.int] => "int " [SqKind.real] => "real " [SqKind.text] => "text " [_] => "blob " end strbuf_append
        vs 0 dbe_text
        v hfree
    end
end

# ---------------------------------------------------------------------------
#  What is typed
# ---------------------------------------------------------------------------

test-each "a typed text is what the column makes of it"
    ( "INT" "7" "int 7" )
    ( "INT" " 7 " "int 7" )
    ( "INT" "7.0" "int 7" )
    ( "INT" "7.5" "real 7.5" )
    ( "INT" "seven" "text seven" )
    ( "INT" "" "null NULL" )
    ( "INT" "='7'" "int 7" )
    ( "INT" "=NULL" "null NULL" )
    ( "INT" "=2+3*4" "int 14" )
    ( "REAL" "7" "real 7.0" )
    ( "REAL" "1e3" "real 1000.0" )
    ( "TEXT" "7" "text 7" )
    ( "TEXT" "" "text " )
    ( "TEXT" "=7" "text 7" )
    ( "TEXT" "='='" "text =" )
    ( "TEXT" "NULL" "text NULL" )
    ( "TEXT" "=null" "null NULL" )
    ( "TEXT" "=upper('a') || char(10) || 'b'" "text A↵b" )
    ( "TEXT" "=x'00ff'" "blob x'00ff' 2 bytes" )
    ( "" "7" "int 7" )
    ( "" "7.0" "real 7.0" )
    ( "" "='7'" "text 7" )
    ( "" " 7" "text  7" )
    ( "" "" "text " )
    ( "" "seven" "text seven" )
    ( "BLOB" "7" "int 7" )
    ( "NUMERIC" "0x10" "text 0x10" )
    ( "NUMERIC" "9223372036854775808" "real 9.22337203685478e+18" )
    let type:str typed:str want:str in
        "typed.db" scratch-path let path:str in
            path exists? if path unlink drop end
            path sq_create let db:Sqlite in
                db sq_no_sync
                "CREATE TABLE t(a " type str_cat ")" str_cat let sql:str in db sq_begin db sql sq_define drop db sq_commit end
                db sq_close
            end
            path dbv_open let f:DbvFile in
                f f.db@ "t" sq_table 0 sq_column_at typed dbe_typed let vs:SqValues in
                    32 strbuf_new vs add-exact strbuf_str want assert-str=
                    vs sq_values_free
                end
                f dbv_close
            end
        end
    end
end

test "what cannot be typed"
    shop let f:DbvFile in
        f.db@ "maker" sq_table 1 sq_column_at let c:SqColumn in
            try f c "=foo" dbe_typed drop 0 catch end "there is no column foo" error-is
            try f c "=1, 2" dbe_typed drop 0 catch end "one value is wanted" error-is
            try f c "=1 WHERE 0" dbe_typed drop 0 catch end "one value is wanted" error-is
            try f c "=" dbe_typed drop 0 catch end "" error-is
            try f c "='a" dbe_typed drop 0 catch end "" error-is
        end
        f dbv_close
    end
end

test "what one types for a value gives that value"
    shop sq_values_new let f:DbvFile vs:SqValues in
        # each kind of value, in columns that keep it as it is
        vs sq_add_null  vs 0 sq_add_int  vs -9223372036854775807 1 - sq_add_int  vs 42 sq_add_int
        vs 0.1 sq_add_real  vs 1.0 sq_add_real  vs 1.0e300 sq_add_real  vs -2.5e-7 sq_add_real
        vs 1.0 0.0 f/ sq_add_real  vs -1.0 0.0 f/ sq_add_real  vs 123456789012345680.0 sq_add_real
        vs "" sq_add_text  vs "7" sq_add_text  vs "=7" sq_add_text  vs "it's" sq_add_text  vs "a\nb" sq_add_text  vs "\n\n'" sq_add_text
        vs " 7" sq_add_text  vs "7.0" sq_add_text  vs "żółw" sq_add_text  vs "NULL" sq_add_text  vs "\xff\xfe" sq_add_text  vs "a\0b" sq_add_text
        vs "" sq_add_blob  vs "\0\x01\xff" sq_add_blob  vs "text" sq_add_blob
        vs sq_values_count for i in
            f.db@ "plain" sq_table 0 sq_column_at let c:SqColumn in
                64 strbuf_new c vs i dbe_plain let sb in
                    f c sb strbuf_str dbe_typed let back:SqValues in
                        back 0 vs i dbe_exact? not if sb strbuf_str fail-test end
                        back sq_values_free
                    end
                    sb strbuf_free
                end
            end
        end
        # plain where it can be
        64 strbuf_new f.db@ "maker" sq_table 1 sq_column_at vs 12 dbe_plain strbuf_str "7" assert-str=
        64 strbuf_new f.db@ "plain" sq_table 0 sq_column_at vs 12 dbe_plain strbuf_str "='7'" assert-str=
        64 strbuf_new f.db@ "maker" sq_table 1 sq_column_at vs 15 dbe_plain strbuf_str "='a' || char(10) || 'b'" assert-str=
        # too long for a line
        vs sq_values_clear
        5000 strbuf_new 5000 for 'x' strbuf_append_char end let sb in vs sb strbuf_str sq_add_text sb strbuf_free end
        try 64 strbuf_new f.db@ "maker" sq_table 1 sq_column_at vs 0 dbe_plain drop 0 catch end "5000 bytes is too long" error-is
        vs sq_values_free f dbv_close
    end
end

# ---------------------------------------------------------------------------
#  The list
# ---------------------------------------------------------------------------

test "one change for a row, and none when it is as it was"
    shop dbe_new let f:DbvFile e:DbEdits in
        f e "maker" 1 1 "Stanisław" change
        f e "maker" 1 2 "1920" change
        f e "maker" 2 1 "Olga" change
        e dbe_count 2 assert=
        e 0 dbe_row dbe_changes 2 assert=
        f e "maker" 1 1 "Lem" change
        e 0 dbe_row dbe_changes 1 assert=
        f e "maker" 1 2 "1921" change
        e dbe_count 1 assert=
        # a row that goes has no values any more
        f e "maker" 2 remove assert-true
        e dbe_count 1 assert=
        e 0 dbe_row DbeRow.what@ DbeWhat.deleted assert=
        f e "maker" 2 remove assert-false
        e dbe_count 0 assert=
        # the change of a row of a window
        f e "maker" 2 2 "5" change
        f "maker" dbv_set let s:DbvSet in
            s dbv_plan s dbv_start s 10 0x7fffffffffffffff dbv_more drop
            e f.db@ "maker" sq_table s 0 dbv_row dbe_of 0 assert=
            e f.db@ "maker" sq_table s 1 dbv_row dbe_of e 0 dbe_row assert=
            e f.db@ "item" sq_table s 1 dbv_row dbe_of 0 assert=
            s dbv_set_free
        end
        e dbe_free f dbv_close
    end
end

test "changes, new rows and deletions are written together"
    shop dbe_new let f:DbvFile e:DbEdits in
        shop-text let before:str in
            f e "item" 1 1 "Eden" change
            f e "item" 1 3 "=NULL" change
            f e "item" 3 remove drop
            f e "item" "|The Books|2|7" add
            f e "item" "" add
            f e "maker" 3 0 "9" change
            f e "maker" 2 1 "Olga" change
            f e "plain" 1 1 "=x'0102'" change
            shop-text before assert-str=
            e f tried "" assert-str=
            shop-text before assert-str=
        end
        e f writes
        whole
        "SELECT * FROM item" let sql:str in
            f sql dbq_new let q:DbQuery in
                q 0x7fffffffffffffff dbq_step assert-true
                256 strbuf_new let sb in
                    q dbq_rows for r in q.width@ for i in q r i dbq_value let v:SqValue in sb v.kind@ SqKind.null == if "-" strbuf_append else v.kind@ SqKind.text == if v.v@ as ptr v.n@ strbuf_append elif v.kind@ SqKind.real == if v.v@ as float _sq_real_text else v.v@ strbuf_append_int end end " " strbuf_append sb! end end sb "\n" strbuf_append sb! end
                    sb strbuf_str "1 Eden 1 - \n2 Flights 2 20.0 \n3 The Books 2 7.0 \n4 none - - \n" assert-str=
                    sb strbuf_free
                end
                q dbq_free
            end
        end
        # what was written is no change from there on
        try e f dbe_try drop 0 catch end "item 1 was changed by another program (title)" error-is
        e dbe_free f dbv_close
    end
end

test "a table WITHOUT ROWID: values, keys, new rows"
    shop dbe_new let f:DbvFile e:DbEdits in
        f "tag" dbv_set let s:DbvSet in
            s dbv_plan s dbv_start s 10 0x7fffffffffffffff dbv_more drop
            f.db@ "tag" sq_table let t:SqTable in
                s 0 dbv_row s 1 dbv_row let a:DbvRow b:DbvRow in
                    s a.place@ dbv_walk_at let c:SqRows in e c 2 f t 2 sq_column_at "5" dbe_typed dbe_set  e c 1 f t 1 sq_column_at "sci-fi" dbe_typed dbe_set c sq_rows_free end
                    s b.place@ dbv_walk_at let c:SqRows in e c dbe_delete drop c sq_rows_free end
                    e t a dbe_of e 0 dbe_row assert=  e t b dbe_of e 1 dbe_row assert=
                end
            end
            s dbv_set_free
        end
        f e "tag" "3|new|" add
        32 strbuf_new e 0 dbe_row dbe_named strbuf_str "sf, 1" assert-str=
        e f writes
        whole
        shop-text "3|new|NULL" assert-contains
        shop-text "1|sci-fi|5" assert-contains
        shop-text "travel" contains? assert-false
        e dbe_free f dbv_close
    end
end

# ---------------------------------------------------------------------------
#  All or nothing
# ---------------------------------------------------------------------------

test "what SQLite would not take: nothing is written, and which change it is"
    shop dbe_new shop-text let f:DbvFile e:DbEdits before:str in
        f e "item" 1 1 "Eden" change
        f e "maker" 2 1 "Lem" change
        e f tried "UNIQUE" assert-contains
        e.at@ 1 assert=
        try e f strlist_new dbe_write 0 catch end "" error-is
        e 1 dbe_undo
        f e "maker" 2 1 "=NULL" change
        e f tried "maker.name must have a value" assert-contains
        e 1 dbe_undo
        f e "maker" "||1" add
        e f tried "error: " assert-contains  e.at@ 1 assert=
        shop-text before assert-str=
        e dbe_free f dbv_close
    end
end

test "another program changed the row: nothing is written"
    shop dbe_new let f:DbvFile e:DbEdits in
        f e "item" 1 1 "Eden" change
        f e "maker" 2 2 "1" change
        # another row of the table is no matter
        3 "Somebody" other
        e f tried "" assert-str=
        # the same row in another column is
        2 "Olga" other
        shop-text let before:str in
            e f tried "maker 2 was changed by another program (name): nothing is written" assert-contains
            e.at@ 1 assert=
            shop-text before assert-str=
        end
        e dbe_free f dbv_close
    end
end

test "another program writes between the try and the writing"
    shop dbe_new let f:DbvFile e:DbEdits in
        f e "item" 1 1 "Eden" change
        f e "maker" 2 2 "1" change
        e f dbe_try let notes in
            2 "Olga" other
            shop-text let before:str in
                try e f notes dbe_write 0 catch end "maker 2 was changed by another program (name)" error-is
                shop-text before assert-str=
            end
            notes dbe_notes_free
        end
        # a row that is gone, and one with the same value as another kind
        "shop.db" scratch-path sq_open_write let db:Sqlite in db "maker" 2 sq_delete drop db sq_close end
        e f tried "maker 2 was deleted by another program" assert-contains
        e dbe_free f dbv_close
    end
end

test "another table or another file of that name: nothing is written"
    shop dbe_new let f:DbvFile e:DbEdits in
        f e "plain" 1 0 "6" change
        sqlite3? if
            "shop.db" scratch-path "alter table plain add z;" sqlite3 "" assert-str=
            e f tried "another program changed the table plain" assert-contains
            "shop.db" scratch-path "drop table plain;" sqlite3 "" assert-str=
            e f tried "the table plain is not there any more" assert-contains
        end
        e dbe_clear
        f e "maker" 1 2 "6" change
        "shop.db" scratch-path "old.db" scratch-path rename 0 assert=
        shop dbv_close
        shop-text let before:str in
            e f tried "another file has this name now" assert-contains
            shop-text before assert-str=
        end
        e dbe_free f dbv_close
    end
end

test "a file that is not to be written"
    shop dbe_new let f:DbvFile e:DbEdits in
        f e "maker" 1 2 "6" change
        "shop.db" scratch-path sq_open_write let db:Sqlite in
            db sq_begin
            # (it waits some time for the other)
            e f tried "error: " assert-contains
            db sq_rollback db sq_close
        end
        e f tried "" assert-str=
        e dbe_free f dbv_close
    end
end

test "so many changes and no more"
    shop dbe_new let f:DbvFile e:DbEdits in
        f.db@ "maker" sq_table let t:SqTable in
            DBE_MOST for e t dbe_add drop end
            try e t dbe_add drop 0 catch end "write these first" error-is
        end
        e dbe_free f dbv_close
    end
end

# ---------------------------------------------------------------------------
#  Foreign keys
# ---------------------------------------------------------------------------

test "what will refer to nothing is said"
    shop dbe_new let f:DbvFile e:DbEdits in
        f e "item" 2 2 "7" change
        e f tried "item 2: refers to no row of maker\n" assert-str=
        f e "item" 2 2 "3" change
        e f tried "" assert-str=
        f e "item" 2 2 "=NULL" change
        e f tried "" assert-str=
        e dbe_clear
        # a new row that refers to a new one
        f e "maker" "8|New|" add
        f e "item" "|Book|8|" add
        e f tried "" assert-str=
        f e "item" "|Book|9|" add
        e f tried "item new: refers to no row of maker\n" assert-str=
        e dbe_clear
        # the row that others refer to
        f e "maker" 1 remove drop
        e f tried "maker 1: 2 rows of item refer to it (maker)\n" assert-str=
        f e "item" 1 remove drop
        e f tried "maker 1: 1 row of item refers to it (maker)\n" assert-str=
        f e "item" 3 remove drop
        e f tried "" assert-str=
        e dbe_clear
        # its number changes; another value of it does not matter
        f e "maker" 1 1 "Stan" change
        e f tried "" assert-str=
        f e "maker" 1 0 "11" change
        e f tried "maker 1: 2 rows of item refer to it (maker)\n" assert-str=
        # another row gets the number
        f e "maker" 3 0 "1" change
        e f tried "" assert-str=
        e dbe_free f dbv_close
    end
end

test "a note that the try did not have stops the writing"
    shop dbe_new let f:DbvFile e:DbEdits in
        f e "item" 2 2 "3" change
        e f dbe_try let notes in
            notes strlist_len 0 assert=
            "shop.db" scratch-path sq_open_write let db:Sqlite in db "maker" 3 sq_delete drop db sq_close end
            try e f notes dbe_write 0 catch end "item 2: refers to no row of maker" error-is
            notes dbe_notes_free
        end
        # but it is written when one was told
        e f writes
        shop-text "2|Flights|3|" assert-contains
        e dbe_free f dbv_close
    end
end

# ---------------------------------------------------------------------------
#  Tables that are not written to
# ---------------------------------------------------------------------------

test-each "a table that is refused says why, and the writer refuses it too"
    ( "create table t(a check(a > 0));" "it has CHECK conditions" 1 )
    ( "create table t(a); create trigger x after insert on t begin select 1; end;" "it has triggers" 1 )
    ( "create table t(a, b as (a + 1));" "it has computed columns" 1 )
    ( "create table t(a unique on conflict ignore);" "it has ON CONFLICT rules" 1 )
    ( "create table t(a); create index i on t(a) where a > 1;" "it has an index with a WHERE" 1 )
    ( "create table t(a); create index i on t(a + 1);" "it has an index on an expression" 1 )
    ( "create table t(i integer primary key autoincrement, a);" "" 1 )
    ( "create table t(a references u(b));" "" 1 )
    ( "create table t(a); pragma journal_mode=wal;" "the file is in WAL mode" 1 )
    ( "pragma auto_vacuum=1; create table t(a);" "the file has auto_vacuum" 1 )
    let sql:str why:str n in
        sqlite3? not if "sqlite3 is not installed" skip-test end
        "refused.db" scratch-path let path:str in
            path exists? if path unlink drop end
            path sql " insert into t default values;" str_cat sqlite3 2drop
            path dbv_open let f:DbvFile in
                f.db@ "t" sq_table let t:SqTable in
                    f t 0 dbe_refusal why assert-str=
                    dbe_new let e:DbEdits in
                        why.len if try f "t" 1 row-of let c:SqRows in defer c sq_rows_free end e c dbe_delete drop end e f dbe_try drop 0 catch end "" error-is
                        else f e "t" 1 remove drop e f tried "" assert-str= end
                        e dbe_free
                    end
                    t.auto@ if f t 1 dbe_refusal "AUTOINCREMENT" assert-contains end
                end
                f dbv_close
            end
        end
    end
end

test "damaged files: an error or not, but no crash"
    shop dbv_close
    "shop.db" scratch-path "hurt.db" scratch-path let path:str hurt:str in
        _sqt_rng 77 xs64_init drop
        path file_read assert-true let whole_:str in
            400 for i in
                whole_ str_copy let text:str in
                    6 for k in text.ptr k 2 < if 100 below else text.len below end + 256 below c! end
                    hurt text file_write 0 > assert-true
                    text str_free
                end
                dbe_new let e:DbEdits in
                    try
                        hurt dbv_open let f:DbvFile in
                            defer f dbv_close end
                            f e "maker" 1 remove drop
                            f e "item" 2 2 "=1+1" change
                            f e "item" "|x|3|" add
                            e f dbe_try let notes in e f notes dbe_write notes dbe_notes_free end
                        end
                    catch let err in err err_free end end
                    e dbe_free
                end
            end
        end
    end
end
