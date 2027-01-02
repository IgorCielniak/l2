# The database viewer (`l2 dbview`, tools/dbview/main.sl) and its model
# (tools/dbview/model.sl): windows of rows read forwards and backwards, sorted,
# filtered, counted, on random databases as sqlite3 orders them; the program's
# screens without a terminal (--screen, --keys), with a query too
# (test_l2sqlite_select.sl has the queries themselves); what it prints for
# scripts (--query, --table, --csv, --json); on a pseudo-terminal while other
# programs write to the file; and damaged files.  What sqlite3 is needed
# for is skipped where it is not installed.
#
#   tools/l2tests/run.sh tools/l2tests/test_l2dbview.sl

import ./tools_support.sl
import ./sqlite_support.sl
import ./lev_screen.sl
import ../dbview/model.sl
import sqlite/write.sl

global __dbv_tool           # the program this test built (a path), or 0

[*] -> [*]
word require-sqlite3 sqlite3? not if "sqlite3 is not installed" skip-test end end

# A database in the scratch directory, made by sqlite3.
[*, name:str | sql:str] -> [*]
word made
    let name:str sql:str in
        require-sqlite3
        # (the viewer may be reading just then, and has the file locked as long)
        name scratch-path ".timeout 10000\n" sql str_cat sqlite3 "" assert-str=
    end
end

# A database for tests without sqlite3, made by sqlite/write.sl.
[*] -> [*]
word books
    "books.db" scratch-path sq_create let db:Sqlite in
        db sq_no_sync
        db sq-transaction
            db "CREATE TABLE author(id INTEGER PRIMARY KEY, name TEXT NOT NULL UNIQUE, born INT)" sq_define drop
            db "CREATE TABLE book(id INTEGER PRIMARY KEY, title TEXT, author INT, year INT)" sq_define drop
            db "CREATE INDEX book_author ON book(author, year DESC)" sq_define drop
            db "CREATE TABLE tag(book INT, tag TEXT, PRIMARY KEY(tag, book)) WITHOUT ROWID" sq_define drop
            db "author" sq-insert name:str born:int in "Lem" 1921 end drop
            db "author" sq-insert name:str born:int in "Tokarczuk" 1962 end drop
            db "book" sq-insert title:str author:int year:int in "Solaris" 1 1961 end drop
            db "book" sq-insert title:str author:int year:int in "Flights" 2 2007 end drop
            db "book" sq-insert title:str author:int in "Fiasko" 1 end drop
        end
        db sq_close
    end
end

# The screen of that size after the keys (a part after each newline; ^U is
# Ctrl-U).
[*, given:str, size:str | keys:str] -> [*, addr:ptr | len:int]
word dbview
    let given:str size:str keys:str in
        __dbv_tool "l2dbview" _sup_tool dup strlen cmd_new given args "--screen" cmd_arg size cmd_arg "--keys" cmd_arg keys ctl cmd_arg
        scratch cmd_cwd 60000 cmd_timeout run
        code 0 != if "l2 dbview failed: " err str_cat fail-test end
        out
    end
end

# Whether a screen of 20 rows and 100 columns has the text after the keys.
[*, given:str, keys:str | want:str] -> [*]
word shows let given:str keys:str want:str in given "20x100" keys dbview want assert-contains end end

# Line n of the text, without blanks at its end.
[*, text:str | n:int] -> [*, addr:ptr | len:int]
word line
    let text:str n in
        n for text '\n' str_cut drop text! 2drop end
        text '\n' str_cut drop 2drop rtrim
    end
end

const SHOP "create table city(id integer primary key, name text not null collate nocase, land text default 'PL');
create table user(id integer primary key, name text, city integer references city(id), mail text unique, score real, pic blob, note text);
create index user_name on user(name); create index user_city on user(city); create index best on user(score desc) where score>50;
create table word(w text primary key, n int) without rowid;
create table plain(a, b, foreign key(a,b) references pair(x,y));
create table pair(x int, y int, z text, primary key(x,y));
create view rich as select * from user where score>50;
create trigger tr after insert on city begin select 1; end;
insert into city(name) values('Rome'),('Oslo'),('Łódź');
with recursive c(i) as (select 1 union all select i+1 from c where i<60) insert into user select i,'user '||i, nullif(i%4,0), 'u'||i||'@x.org', i*7%100+0.5, case when i%5=0 then x'00ff' end, case i%3 when 0 then null when 1 then '' else 'line one'||char(10)||'line two '||i end from c;
update user set pic=x'00ff41' where id=5;
insert into word values('b',2),('a',1),('c',null);
insert into pair values(1,2,'one two'); insert into plain values(1,2),(3,null);"

[*] -> [*]
word shop "shop.db" SHOP made end

# ---------------------------------------------------------------------------
#  The model
# ---------------------------------------------------------------------------

# The row's first cells, to tell it from others.
[*, sb:ptr | r:DbvRow] -> [* | sb:ptr]
word row-name
    let sb r:DbvRow in
        sb r.id@ strbuf_append_int sb!
        r.count@ 5 min for i in sb '|' strbuf_append_char r i dbv_cell dbv_cell_text sb! end
        sb '\n' strbuf_append_char
    end
end

# The rows of the window.
[* | s:DbvSet] -> [*, addr:ptr | len:int]
word window-text
    256 strbuf_new let s:DbvSet sb in
        s dbv_count for i in sb s i dbv_row row-name sb! end
        sb strbuf_detach
    end
end

# The whole set, read `step` rows at a time from its start.
[*, s:DbvSet | step:int] -> [*, addr:ptr | len:int]
word all-rows
    let s:DbvSet step in
        s dbv_start
        while s.at_end@ not do s step DBV_ALL dbv_more 1 assert= end
        s window-text
    end
end

# Reads the set in all ways, which must give the same rows; there are so many
# (-1: not known).
[*, s:DbvSet | want:int] -> [*]
word check-set
    let s:DbvSet want in
        s 7 all-rows let whole:str in
            defer whole str_free end
            s dbv_count let n in
                want 0 >= if n want assert= end
                # backwards
                s dbv_end
                while s.at_start@ not do s 5 DBV_ALL dbv_less 1 assert= end
                s window-text let t:str in t whole assert-str= t str_free end
                # with no time: a step still goes on
                s dbv_start
                while s 1000 1 dbv_more not do end
                s window-text let t:str in t whole assert-str= t str_free end
                # counted
                s.open@ 0 == if
                    s dbv_recount
                    while s 1 dbv_count_step not do end
                    s.total@ n assert=
                end
                n 0 == if ret end
                # from a place in the middle, both ways
                n 2 / let at in
                    s.list@ if s at dbv_go_number
                    else s at dbv_row DbvRow.place@ dbv_places_copy let place:SqValues in s place dbv_go place sq_values_free end end
                    s 1 DBV_ALL dbv_more 1 assert=
                    s.open@ 0 == if
                        while s 1 dbv_lead_step not do end
                        s 0 dbv_number at assert=
                    end
                    while s.at_start@ not do s 4 DBV_ALL dbv_less 1 assert= end
                    while s.at_end@ not do s 9 DBV_ALL dbv_more 1 assert= end
                    s window-text let t:str in t whole assert-str= t str_free end
                    s.open@ 0 == if s 0 dbv_number 0 assert= end
                end
            end
        end
    end
end

# The rowids of the whole set, a line each.
[* | s:DbvSet] -> [*, addr:ptr | len:int]
word ids
    256 strbuf_new let s:DbvSet sb in
        s dbv_start s 100000 DBV_ALL dbv_more 1 assert=
        s dbv_count for i in sb s i dbv_row DbvRow.id@ strbuf_append_int '\n' strbuf_append_char sb! end
        sb strbuf_detach
    end
end

[*, s:DbvSet, col:int | desc:bool] -> [* | by_index:bool]
word by-column
    let s:DbvSet col desc in
        s col desc dbv_order if 1 ret end
        s col desc dbv_sort_new let q:DbvSort in
            while q 1 dbv_sort_step not do end
            q dbv_sort_part 100 assert=
            q dbv_sort_done q dbv_sort_free
        end
        0
    end
end

# The name in double quotes, for SQL.
[* | name:str] -> [*, addr:ptr | len:int]
word quoted
    let name:str in
        name "\"" "\"\"" replace let q:str in "\"" q str_cat "\"" str_cat q str_free end
    end
end

[* | text:str] -> [*, addr:ptr | len:int]
word sorted-lines
    let text:str in
        text '\n' split_char strlist_sort let l in l "\n" join l strlist_free end
    end
end

# The table by each of its columns, both ways.
[*, path:str, f:DbvFile | t:SqTable] -> [*]
word check-sorts
    let path:str f:DbvFile t:SqTable in
        f t.name@ dbv_set let s:DbvSet in
            s dbv_plan
            t sq_column_count for col in
                t col sq_column_at let c:SqColumn in
                    c.slot@ 0 >= if
                        2 for desc in
                            s col desc by-column let by_index in
                                s -1 check-set
                                # (rows with the same value are in an index's own order)
                                t.keyed@ by_index or not if
                                    t.name@ quoted c.name@ quoted desc if " desc" else "" end let tn:str cn:str way:str in
                                        path tn cn way "select rowid from %s order by %s%s, rowid;" sprintf sqlite3 let want:str in
                                            s ids let got:str in got want assert-str= got str_free end
                                            want str_free
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
            s dbv_set_free
        end
    end
end

# The rows that have the value of some row, for each column.
[*, path:str, f:DbvFile | t:SqTable] -> [*]
word check-filters
    let path:str f:DbvFile t:SqTable in
        t sq_column_count 4 * for i in
            i 4 / let col in
                f t.name@ dbv_set let s:DbvSet in
                    defer s dbv_set_free end
                    t col sq_column_at let c:SqColumn in
                        c.slot@ 0 < if continue end
                        s dbv_start s 40 DBV_ALL dbv_more drop
                        s dbv_count 0 == if continue end
                        s i 7 * s dbv_count % dbv_row let r:DbvRow in
                            r.id@ let id in
                                sq_values_new let vs:SqValues in
                                    s r.place@ dbv_walk_at let w:SqRows in w 0 != assert-true vs w col _sq_add_column w sq_rows_free end
                                    s col vs dbv_is
                                end
                                s dbv_plan
                                s -1 check-set
                                t.keyed@ not if
                                    t.name@ quoted c.name@ quoted let tn:str cn:str in
                                        path tn cn cn tn id "select rowid from %s where %s is (select %s from %s where rowid=%d) order by rowid;" sprintf sqlite3 let want:str in
                                            # (by an index the order is the same: one value)
                                            s col 0 by-column drop s -1 0 dbv_order drop
                                            s ids let got:str in got sorted-lines want sorted-lines assert-str= end
                                            want str_free
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

test-each "random databases: windows, orders and filters as sqlite3 has them"
    ( 512 "UTF-8" 90 1 ) ( 1024 "UTF-16le" 90 2 ) ( 4096 "UTF-8" 200 3 )
    let size enc:str rows seed in
        require-sqlite3
        "r.db" scratch-path let path:str in
            path seed size enc 0 rows random-sql sqlite3 "" assert-str=
            path dbv_open let f:DbvFile in
                f.db@ sq_table_count for i in
                    f.db@ i sq_table_at let t:SqTable in
                        f t.name@ dbv_set let s:DbvSet in
                            s dbv_plan
                            t sq_rows_of let c:SqRows in c sq_count c sq_rows_free end let n in s n check-set end
                            s dbv_set_free
                        end
                        path f t check-sorts
                        path f t check-filters
                    end
                end
                f dbv_close
            end
        end
    end
end

test "a file without a table, an empty table, a table of one row"
    "e.db" "create table a(x); create table b(x); insert into b values('one');" made
    "e.db" scratch-path dbv_open let f:DbvFile in
        f "a" dbv_set let s:DbvSet in s dbv_plan s 0 check-set s 0 0 by-column drop s 0 check-set s dbv_set_free end
        f "b" dbv_set let s:DbvSet in s dbv_plan s 1 check-set s 0 1 by-column drop s 1 check-set s dbv_set_free end
        0 try f "c" dbv_set ignore catch caught end SQ_NOT_FOUND assert=
        f dbv_close
    end
end

test "a window holds so many rows and no more"
    "w.db" "create table t(a integer primary key); with recursive c(i) as (select 1 union all select i+1 from c where i<9000) insert into t select i from c;" made
    "w.db" scratch-path dbv_open let f:DbvFile in
        f "t" dbv_set let s:DbvSet in
            s dbv_plan s dbv_start
            90 for s 100 DBV_ALL dbv_more 1 assert= s dbv_count DBV_WINDOW 1 + assert< end
            s s dbv_count 1 - dbv_row DbvRow.id@ 9000 assert=
            s s dbv_count 1 - dbv_number 8999 assert=
            s 0 dbv_row DbvRow.id@ s 0 dbv_number 1 + assert=
            91 for s 100 DBV_ALL dbv_less drop s dbv_count DBV_WINDOW 1 + assert< end
            s 0 dbv_row DbvRow.id@ 1 assert=  s 0 dbv_number 0 assert=
            s dbv_set_free
        end
        f dbv_close
    end
end

test "foreign keys as the statement has them"
    "f.db" "create table a(id integer primary key, \"b\" int references \"b t\"(x) on delete cascade, c text /* , d int references no(n) */, check (c <> 'references x('), constraint k foreign key (c, [b]) references [c t] ([p], q) deferrable, foreign key(id) references z);" made
    "f.db" scratch-path dbv_open let f:DbvFile in
        f.db@ "a" sq_table dbv_keys let keys in
            128 strbuf_new
            keys da_len for i in
                keys i da_get let k:DbvKey in
                    k.table@ strbuf_append ':' strbuf_append_char
                    k.cols@ da_len for j in k.cols@ j da_get strbuf_append_int ',' strbuf_append_char end
                    k.to@ strlist_len for j in k.to@ j strlist_get strbuf_append ';' strbuf_append_char end
                    '\n' strbuf_append_char
                end
            end
            let sb in sb strbuf_str "b t:1,x;\nc t:2,1,p;q;\nz:0,\n" assert-str= sb strbuf_free end
            keys dbv_keys_free
        end
        f dbv_close
    end
end

test "dbv_poll tells that the file was written to, or is another one"
    "p.db" "create table t(a); insert into t values(1);" made
    "p.db" scratch-path dbv_open let f:DbvFile in
        f dbv_poll 0 assert=
        f dbv_poll 0 assert=
        "p.db" "insert into t values(2);" made
        f dbv_poll 1 assert=
        f dbv_poll 0 assert=
        "p.db" scratch-path "pragma journal_mode=wal; insert into t values(3);" sqlite3 "wal\n" assert-str=
        f dbv_poll 1 assert=
        f dbv_poll 0 assert=
        "p.db" "insert into t values(4);" made
        f dbv_poll 1 assert=
        "q.db" "create table other(a);" made
        "q.db" scratch-path "p.db" scratch-path rename 0 assert=
        f dbv_poll 2 assert=
        f dbv_close
    end
end

# ---------------------------------------------------------------------------
#  The program
# ---------------------------------------------------------------------------

test "the tables of a file, without sqlite3"
    books
    "books.db" "14x100" "" dbview let s:str in
        s 0 line " bytes, 3 tables" assert-ends-with
        s 2 line "NAME                         KIND            ROWS  COLS  INDEXES  COLUMNS" assert-str=
        s 3 line "author                       table              2     3        1  id, name, born" assert-str=
        s 4 line "  sqlite_autoindex_author_1  unique index       2     1           name" assert-str=
        s 6 line "  book_author                index              3     2           author, year desc" assert-str=
        s 7 line "tag                          table              0     2        0  book, tag" assert-str=
    end
    "books.db book" "" "row 1 of 3" shows
    "books.db book" "lls" "book, by author (index book_author)" shows
    "books.db book" "lls=" "book, by author (index book_author)" shows
    "books.db book" "jll=" "book where author = 2 (by the index book_author)" shows
    "books.db book" "jllo" "this table refers to no other one" shows
    "books.db book" "/s\r" " title TEXT  Flights" shows
    "books.db book" "/SK\r" " title TEXT  Fiasko" shows
    "books.db tag" "" "no rows" shows
end

test "a table's rows: the cursor, the last row, a rowid"
    shop
    "shop.db user" "" "row 1 of 60" shows
    "shop.db user" "jjj" "row 4 of 60" shows
    "shop.db user" "G" "row 60 of 60" shows
    "shop.db user" "Gkk" "row 58 of 60" shows
    "shop.db user" "g33\r" "row 33 of 60" shows
    "shop.db user" "g33\r" " id integer  33" shows
    "shop.db user" "g999\r" "row 60 of 60" shows
    "shop.db user" "gx\r" "a whole number is wanted" shows
    "shop.db user" "G\e[H" "row 1 of 60" shows
    "shop.db user" "l" " name text  user 1" shows
    "shop.db user" "\e[6~\e[6~" "row 29 of 60" shows
end

test "NULL, an empty text, a blob and a text of lines are told apart"
    shop
    "shop.db user" "llllll" " note text\n" shows
    "shop.db user" "jjllllll" " note text  NULL" shows
    "shop.db user" "jllllll" " note text  line one↵line two 2" shows
    "shop.db user" "jjjjlllll" " pic blob  x'00ff41' 3 bytes" shows
    # filtered, each is another value
    "shop.db user" "llllll=" "note = '' (every row is looked at)" shows
    "shop.db user" "llllll=" "row 1 of 20" shows
    "shop.db user" "jjllllll=" "note is NULL" shows
    "shop.db user" "jjllllll=" "row 1 of 20" shows
end

test "a row as a card, and the next one"
    shop
    "shop.db user" "40x60" "jjjj\r" dbview let s:str in
        s "│ id     5 " assert-contains
        s "│ pic  a blob of 3 bytes" assert-contains
        s "│   0000  00 ff 41 " assert-contains
        s "..A" assert-contains
        s "│   line one" assert-contains
        s "│   line two 5 " assert-contains
    end
    "shop.db user" "\r]]" "│ id     3 " shows
    "shop.db user" "\r]][" "│ name   user 2 " shows
    "shop.db user" "\r]]\e" "row 3 of 60" shows
end

test "search goes to the next text and back"
    shop
    "shop.db user" "/ER 5\r" "row 5 of 60" shows
    "shop.db user" "/ER 5\rn" "row 50 of 60" shows
    "shop.db user" "/ER 5\rnn" " name text  user 51" shows
    "shop.db user" "/ER 5\rnnNN" "row 5 of 60" shows
    "shop.db user" "/ER 5\rN" "from the last row again" shows
    "shop.db user" "/ER 5\rN" "row 59 of 60" shows
    "shop.db user" "/line two 59\rn" "from the first row again" shows
    "shop.db user" "jj/er 3\rnnnnnnnnnn" "row 3 of 60" shows
    "shop.db user" "/nobody\r" "no row has it" shows
    # numbers are searched as they are shown
    "shop.db user" "/35.5\r" "row 5 of 60" shows
    "shop.db user" "/98.5\r" " score real  98.5" shows
    # in the order that is shown
    "shop.db user" "ls/user 9\r" "row 60 of 60" shows
    "shop.db user" "lllls/user 9\r" "user, by score (sorted)" shows
end

test "sorting: by an index, by reading all, both ways, and the own order"
    shop
    "shop.db user" "ls" "user, by name (index user_name)" shows
    "shop.db user" "lss" "user, by name, the greatest first (index user_name)" shows
    "shop.db user" "llllsj" "user, by score (sorted)" shows
    "shop.db user" "llllsj" " score real  3.5" shows
    "shop.db user" "llllssj" " score real  98.5" shows
    "shop.db user" "llllsS" "12  user 12" shows
    "shop.db user" "llllsg60\r" "row 60 of 60" shows
    "shop.db user" "lsguser 3\r" " name text  user 3\n" shows
    "shop.db word" "ls" "word, by n (sorted)" shows
    "shop.db word" "lsj" " n int  1" shows
end

test "a key whose column is not there has no value to go to"
    books
    # (a file that is damaged so that its statement says something else)
    "books.db" scratch-path let path:str in
        path file_read 0 assert= let text:str in
            text "KEY(tag" index_of let at in at 0 > assert-true text.ptr at + 4 + 'x' u8! end
            path text file_write 0 assert=
        end
    end
    "books.db tag" "g" "g cannot go to a value in this order" shows
end

test "only some rows: a value, a typed one, a text, and back"
    shop
    "shop.db user" "ll=" "user where city = 1 (by the index user_city)" shows
    "shop.db user" "ll=" "row 1 of 15" shows
    "shop.db user" "ll=j=" "user where city = 1, id = 5" shows
    "shop.db user" "ll=" "row 1 of 60" shows
    "shop.db user" "llf2\r" "user where city = 2" shows
    "shop.db user" "llf2\rG" "row 15 of 15" shows
    "shop.db user" "lfnobody\r" "no rows" shows
    "shop.db city" "lfrome\r" "Rome" shows
    "shop.db user" "&two 5\r" "user where a text has 'two 5' (every row is looked at)" shows
    "shop.db user" "&two 5\rG" "row 5 of 5" shows
    "shop.db user" "&two 5\rs" "row 1 of 5" shows
end

test "a foreign key leads to its row"
    shop
    "shop.db user" "llo" "city where id = 1" shows
    "shop.db user" "llo" "Rome" shows
    "shop.db user" "jjjo" "NULL: it refers to no row" shows
    "shop.db user" "llo" "row 1 of 60" shows
    "shop.db plain" "lo" "one two" shows
    "shop.db plain" "jlo" "NULL: it refers to no row" shows
    "shop.db city" "o" "this table refers to no other one" shows
end

test "what a table is, and an index"
    shop
    "shop.db" "j\ni" "city  integer  -> city(id)" shows
    "shop.db" "j\ni" "index best (score desc), not of all rows" shows
    "shop.db" "i" "name  text  not null  collate nocase" shows
    "shop.db" "i" "1 trigger" shows
    "shop.db" "jjj\n\r" "user in the order of the index user_name" shows
    "shop.db" "jjjjj\n\rG" "row 29 of 29" shows
    "shop.db" "jjjjj\n\r" "user in the partial index best" shows
    "shop.db" "/word\r\n\r" "row 1 of 3" shows
    "shop.db" "\e[F\n\r" "rich is a view: its rows are not in the file" shows
end

# ---------------------------------------------------------------------------
#  Queries
# ---------------------------------------------------------------------------

test "a query: its rows, the cursor, a card"
    books
    "books.db" "3^Uselect title, year, author * 10 as ten from book order by title\r" "SQL select title, year, author * 10 as ten from book order by title" shows
    "books.db" "20x100" "3^Uselect title, year, author * 10 as ten from book order by title\r" dbview let s:str in
        s 3 line " 3 rows  3 read" assert-str=
        s 4 line "title     year   ten" assert-str=
        s 5 line "Fiasko    NULL    10" assert-str=
        s 6 line "Flights   2007    20" assert-str=
        s 18 line " title  Fiasko" assert-str=
    end
    "books.db" "3^Uselect title, year, author * 10 as ten from book order by title\rjll" " ten  20" shows
    "books.db" "3^Uselect title, year, author * 10 as ten from book order by title\rj\r" "│ year   2007" shows
    "books.db" "3^Uselect title, year, author * 10 as ten from book order by title\rj\r]" "│ title  Solaris" shows
    "books.db" "3^Uselect title from book\rjy" "the value is copied: 7 bytes" shows
    "books.db" "3^Uselect title, id, null from book\rjY" "the row is copied: 10 bytes" shows
    "books.db" "3^Uselect 1 where 0\r" " 0 rows" shows
end

test "the line of a query"
    books
    # it begins with the table that was looked at
    "books.db" "3\r" "SQL SELECT * FROM author" shows
    "books.db book" "3 where year>2000\r" "SQL SELECT * FROM book where year>2000" shows
    "books.db book" "3 where year>2000\r" " 1 row " shows
    # one that is wrong is written on
    "books.db" "3^Uselect titl from book\r" "there is no column titl" shows
    "books.db" "3^Uselect titl from book\r^A\e[1;5C\e[1;5C\e[Dxx" "SQL select titlxx from book" shows
    # Esc leaves it, e goes on; the answer stays
    "books.db" "3\r\n3\ne where 0\n\e\n" "SQL SELECT * FROM author" shows
    "books.db" "3\r\n3\ne where 0\n\e\ne" "SQL SELECT * FROM author where 0" shows
    "books.db" "3\r\n3\ne where 0\r" " 0 rows" shows
    # the ones before, and back to what was typed
    "books.db" "3^Uselect 1\re^Uselect 2\re^Usel\e[A" "SQL select 2" shows
    "books.db" "3^Uselect 1\re^Uselect 2\re^Usel\e[A\e[A\e[A" "SQL select 1" shows
    "books.db" "3^Uselect 1\re^Uselect 2\re^Usel\e[A\e[A\e[B\e[B" "SQL sel\n" shows
end

test "Tab completes names"
    books
    "books.db" "3^Uselect tit\t fro\t bo\t\r" "SQL select title FROM book\n 3 rows" shows
    "books.db" "20x100" "3^Uselect t.\e[D\e[C from book t\e[1;5D\e[1;5D\e[1;5D\e[D\t\t\t" dbview let s:str in
        s 2 line " SQL select t.author from book t" assert-str=
        s 3 line " author  year  id  title" assert-str=
    end
    "books.db" "3^Uselect t.\e[D\e[C from book t\e[1;5D\e[1;5D\e[1;5D\e[D\t\t\t\e[Z" "SQL select t.title from book t" shows
    "books.db" "3^Uselect zz\t" "Tab knows nothing for this" shows
end

# What the program writes without a terminal, and its exit code.
[*, args:str, want:str | want_code:int] -> [*]
word prints
    let given:str want:str ended in
        __dbv_tool "l2dbview" _sup_tool dup strlen cmd_new
        given '|' split_char let l in l strlist_len for i in l i strlist_get cmd_arg end l strlist_free end
        "select title from book where id = 2;" cmd_stdin
        scratch cmd_cwd 60000 cmd_timeout run
        ended if err want assert-contains out "" assert-str= else out want assert-str= end
        code ended assert=
    end
end

# ---------------------------------------------------------------------------
#  Changes
# ---------------------------------------------------------------------------

test "changes are collected and shown, not written"
    books
    "books.db" scratch-path file_read ignore let before:str in
        "books.db author" "le^UStan\rje\x15=NULL\r" "name TEXT  Tokarczuk  will be NULL" shows
        "books.db author" "le^UStan\r" "1 change not written" shows
        # its line begins with the value
        "books.db author" "leisław\r" "Lem  will be Lemisław" shows
        "books.db author" "le^U7\ree" "=1+2): 7e" shows
        # as it was: no change
        "books.db author" "20x100" "leX\re\x7f\r" dbview "not written" contains? assert-false
        "books.db author" "d" "row 2 of 2" shows
        "books.db author" "djk" "(the row is to be deleted)" shows
        "books.db author" "20x100" "dkd" dbview "not written" contains? assert-false
        "books.db author" "20x100" "dku" dbview "not written" contains? assert-false
        "books.db author" "dke" "the row is to be deleted: u undoes that" shows
        # one that is wrong is asked for again
        "books.db author" "le^U=foo\r" "there is no column foo" shows
        "books.db author" "le^U=foo\r" "=1+2): =foo" shows
        # in the card, and in the list
        "books.db author" "le^UStan\r\r" "will be Stan" shows
        "books.db author" "20x100" "le^UStan\rjd4" dbview let text:str in
            text 2 line "WHAT    TABLE   ROW   COLUMN   WAS                 WILL BE" assert-str=
            text 3 line "change  author  1     name     Lem                 Stan" assert-str=
            text 4 line "delete  author  2              2, Tokarczuk, 1962" assert-str=
        end
        "books.db author" "le^UStan\rl4x" "Nothing is to be written." shows
        "books.db author" "le^UStan\r4\r^ULem S.\r" "Lem S." shows
        "books.db author" "jd4X" "y throws away 1 change, any other key keeps them" shows
        "books.db author" "jd4Xy" "Nothing is to be written." shows
        "books.db author" "jd4Xn" "delete  author  2" shows
        "books.db author" "dq" "1 change not written: W writes, q once more throws away" shows
        # it is only tried before the y
        "books.db author" "dW" "y writes 1 change to books.db, any other key does not" shows
        "books.db author" "dWn" "nothing is written" shows
        "books.db" scratch-path file_read ignore before assert-str=
    end
end

test "a new row"
    books
    "books.db author" "a" "name      TEXT     (is wanted: NOT NULL)" shows
    "books.db author" "a" "id        INTEGER  (the next number)" shows
    "books.db author" "a\e" "no value was given: no row is added" shows
    "books.db author" "aj\rNew\rx\e" "no value was given: no row is added" shows
    "books.db author" "aj\rNew\r\e\n4" "add     author  new   name                 New" shows
    # it is opened again in the list
    "books.db author" "aj\rNew\r\e\n4\r" "name      TEXT     New" shows
    # one that lacks a value is not written, and stays
    "books.db author" "ajj\r1999\r\e\nW" "author.name must have a value (NOT NULL)" shows
end

test "changes are written after W and y"
    books
    "books.db author" "20x100" "le^UStan\rjdaj\rNew\r\e\nWy" dbview let text:str in
        text "3 changes written" assert-contains
        text 4 line "  1  Stan        1921" assert-str=
        text 5 line "  2  New         NULL" assert-str=
        text "not written" contains? assert-false
    end
    "books.db" scratch-path db-problems "" assert-str=
    # the key of a table WITHOUT ROWID, an index's order
    "books.db tag" "aj\r7\rk\rsf\r\e\nWy" "1 change written" shows
    "books.db book" "lsje^UZ\rWy" "1 change written" shows
    "books.db" scratch-path db-problems "" assert-str=
    "books.db" scratch-path 0 db-text "|Z|" assert-contains
end

test "tables that are not written to say why"
    "refused.db" "create table t(a check(a > 0)); insert into t values(1); create table n(i integer primary key autoincrement, a); insert into n values(1, 2);" made
    "refused.db t" "le" "t has CHECK conditions: it is not written to here" shows
    "refused.db t" "a" "t has CHECK conditions: it is not written to here" shows
    "refused.db t" "d" "t has CHECK conditions: it is not written to here" shows
    "refused.db t" "e" "it is not written to here" shows
    "refused.db n" "a" "(the next number)" shows
    "refused.db n" "le^U5\raj\r6\r\e\nWy" "2 changes written" shows
    "refused.db" scratch-path "select * from n; select * from sqlite_sequence; pragma integrity_check;" sqlite3 "1|5\n2|6\nn|2\nok\n" assert-str=
end

test "what refers to what is said before it is written"
    "keys.db" "create table a(id integer primary key, n); create table b(id integer primary key, a references a); insert into a values(1,1),(2,2); insert into b values(1,1),(2,1);" made
    "keys.db a" "20x100" "dW" dbview let text:str in
        text "a 1: 2 rows of b refer to it (a)" assert-contains
        text "(read the lines above)" assert-contains
    end
    "keys.db b" "le^U9\rW" "b 1: refers to no row of a" shows
    "keys.db b" "20x100" "le^U2\rW" dbview "above" contains? assert-false
end

test "what it prints for scripts"
    books
    "books.db|--query|select id, title from book where year > 1970" "id  title\n--  -------\n 2  Flights\n" 0 prints
    "books.db|author|--csv" "id,name,born\n1,Lem,1921\n2,Tokarczuk,1962\n" 0 prints
    "books.db|author|--table" "id  name       born\n--  ---------  ----\n 1  Lem        1921\n 2  Tokarczuk  1962\n" 0 prints
    "books.db|author|--json" "[{\"id\":1,\"name\":\"Lem\",\"born\":1921},\n{\"id\":2,\"name\":\"Tokarczuk\",\"born\":1962}]\n" 0 prints
    "books.db|--csv" "type,name,table\ntable,author,author\ntable,book,book\nindex,book_author,book\ntable,tag,tag\n" 0 prints
    "books.db|--csv|-q|-" "title\nFlights\n" 0 prints
    "books.db|-q|select nope" "l2 dbview: there is no column nope" 1 prints
    "books.db|nope|--csv" "there is no table nope" 1 prints
    "nothing.db|--csv" "cannot open it" 1 prints
    "books.db|author|-q|select 1" "a table or --query, not both" 2 prints
    "books.db|--csv|--json" "one of --table, --csv and --json" 2 prints
    "books.db|--csv|--screen|20x80" "--screen shows the viewer" 2 prints
end

test-each "any size" ( "1x1" ) ( "1x80" ) ( "2x10" ) ( "3x3" ) ( "5x20" ) ( "8x200" ) ( "12x40" ) ( "60x20" ) ( "50x300" )
    let size:str in
        books
        "" "\r" "\rlll" "\r\r" "?" "i" "\r/a\r" "\rgs" 8 for
            let keys:str in "books.db" size keys dbview str_free end
        end
    end
end

test "what is no database, or none at all"
    "no.db" "this is no database, but a text that is long enough to be a header of one, which has a hundred bytes and more, so it is" write-scratch 2drop
    __dbv_tool "l2dbview" _sup_tool dup strlen cmd_new "no.db" cmd_arg scratch cmd_cwd run
    code 2 assert= err "no.db" assert-contains
    __dbv_tool "l2dbview" _sup_tool dup strlen cmd_new "none.db" cmd_arg scratch cmd_cwd run
    code 2 assert= err "none.db" assert-contains
end

const HURT "\rllll\r]\e=oGn|j\rlllllsGssS&ser\r/9\rnN|jj\rG=\rs\eg3\riYy|jjjjjjj\rlsgb\r=oG|jjjjjjjj\ros\r|3\rjll\re^Uselect * from user u join city c on u.city=c.id order by 3\t\r|3^Uselect city, count(*), max(note) from user where score>3 group by 1\r\r|jjj\rllsG=/x\r|G\ro\r\es"

global __dbv_fail               # l2fail's path, once it is built

test "a table that could not be read for now is not called damaged"
    shop
    0 let unread in
        30 60 range n in
            __dbv_fail "l2fail" _sup_tool dup strlen cmd_new n "%d:EIO" sprintf let which:str in which cmd_arg which str_free end
            __dbv_tool "l2dbview" _sup_tool dup strlen cmd_arg
            "--screen" cmd_arg "20x90" cmd_arg "shop.db" cmd_arg scratch cmd_cwd 60000 cmd_timeout run
            out "damaged" assert-not-contains
            out "unread" contains? if out ": Input/output error" assert-contains 1 unread+! end
        end
        unread assert-true
    end
end

test-each "damaged files: a message, no crash" ( 1 ) ( 2 ) ( 3 ) ( 4 )
    let seed in
        shop
        24 halloc let rng in
            defer rng hfree end
            rng seed xs64_init drop
            "shop.db" scratch-path file_read 0 assert= HURT '|' split_char let file:str keys in
                25 for
                    file str_copy let hurt:str in
                        1 rng 5 rng_below shl for
                            # (half of it where a page's cells are listed)
                            rng 2 rng_below if rng hurt.len rng_below else rng hurt.len 4096 / rng_below 4096 * rng 100 rng_below + end
                            hurt.ptr + rng 4 rng_below match [0] => 0 [1] => 255 [2] => 128 [_] => rng 256 rng_below end u8!
                        end
                        "hurt.db" scratch-path hurt.ptr rng 10 rng_below if hurt.len else rng hurt.len rng_below end file_write 0 assert=
                        hurt str_free
                    end
                    __dbv_tool "l2dbview" _sup_tool dup strlen cmd_new "hurt.db" cmd_arg "--screen" cmd_arg "20x90" cmd_arg
                    "--keys" cmd_arg keys rng keys strlist_len rng_below strlist_get ctl cmd_arg
                    scratch cmd_cwd 60000 cmd_timeout run
                    # (0, or 2 when it could not be opened)
                    code 0 != code 2 != and if "it ended with " code int>s str_cat ": " str_cat err str_cat fail-test end
                end
                keys strlist_free file str_free
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  On a terminal, while others write
# ---------------------------------------------------------------------------

# The viewer on a terminal of 20 rows and 100 columns, until it shows the text.
[*, given:str | want:str] -> [*]
word on-screen
    let given:str want:str in
        __dbv_tool "l2dbview" _sup_tool dup strlen cmd_new 120000 cmd_timeout cmd_tied given args
        scratch cmd_cwd "TERM" "xterm" cmd_env "XDG_STATE_HOME" "state" scratch-path cmd_env 20 100 screen-start
        want wait-screen
    end
end

[*] -> [*]
word quit
    "q" keys
    begin 5000 lev-take 0 == if break end again
    g_lev_pid @ wait_code 0 assert=
    g_lev_fd @ close ignore
end

test "what another program writes is shown"
    shop
    "shop.db user" "row 1 of 60" on-screen
    "shop.db" "delete from user where id<3; insert into user(id,name) values(100,'late');" made
    "row 1 of 59" wait-screen
    "user 3" wait-screen
    "G" keys
    "late" wait-screen
    # the cursor's row stays while rows before it go
    "shop.db" "delete from user where id<30;" made
    "row 32 of 32" wait-screen
    # tables too
    "1" keys
    "shop.db" "create table fresh(x);" made
    "fresh" wait-screen
    # a sorted one says so, and r sorts again
    "2l" keys
    "row 32 of 32" wait-screen
    # (by score, whose column no index has all of)
    "lll" keys
    " score real " wait-screen
    "s" keys
    "(sorted)" wait-screen
    "shop.db" "insert into user(id,mail) values(101,'a@a');" made
    "r sorts again" wait-screen
    "r" keys
    "row 1 of 33" wait-screen
    # the table that is shown goes
    "shop.db" "drop table user;" made
    "another program changed the tables" wait-screen
    quit
end

test "the file is not locked while the viewer waits for a key"
    shop
    "shop.db user" "row 1 of 60" on-screen
    # (sqlite3 does not wait for a lock: a held one would be an error)
    "shop.db" scratch-path "begin exclusive; insert into user(id) values(500); commit;" sqlite3 "" assert-str=
    "row 1 of 61" wait-screen
    quit
end

test "a file that another replaced is opened with r"
    shop
    "shop.db user" "row 1 of 60" on-screen
    "new.db" "create table brandnew(x);" made
    "new.db" scratch-path "shop.db" scratch-path rename 0 assert=
    "the file was replaced" wait-screen
    "r" keys
    "brandnew" wait-screen
    quit
end

# Waits until the screen says after how many rows Esc stopped it: fewer than
# there are.
[* | most:int] -> [*]
word stopped-after
    "stopped after " wait-screen
    let most in
        screen "stopped after " index_of screen drop let at s in
            0 let n in
                14 s + at+!
                while at u8@ '0' - 10 u< at u8@ ',' == or do
                    at u8@ ',' != if n 10 * at u8@ '0' - + n! end
                    1 at+!
                end
                n most < 1 assert=
            end
        end
    end
end

test "a query is told that the file changed, and the queries are kept"
    shop
    "shop.db" "user_city" on-screen
    "3" keys "Enter run" wait-screen
    "^Uselect count(*) from user\r" ctl keys
    "1 row  60 read" wait-screen
    "shop.db" "delete from user where id<30;" made
    "the file changed: r runs it again" wait-screen
    "r" keys
    "1 row  31 read" wait-screen
    # a table that went is missed when it runs again
    "shop.db" "drop table user;" made
    "the file changed: r runs it again" wait-screen
    "r" keys
    "there is no table user" wait-screen
    quit
    "state/l2/dbview_history" scratch-path file_read 0 assert= "select count(*) from user\n" assert-str=
    "state/l2/dbview_history" scratch-path file_mode 0 assert= 511 band 384 assert=
    # the next time
    "shop.db" "city" on-screen
    "3" keys "Enter run" wait-screen
    "\e[A" keys
    "SQL select count(*) from user" wait-screen
    "\e" keys "e edit the query" wait-screen
    quit
end

test "the queries are not kept with --no-history"
    books
    "books.db --no-history" "id, name, born" on-screen
    "3" keys "Enter run" wait-screen
    "^Uselect 1\r" ctl keys
    "1 row" wait-screen
    # (they are there until the end)
    "e" keys "Enter run" wait-screen
    "^Uselect 2\r" ctl keys
    "e edit the query" wait-screen
    "e" keys "Enter run" wait-screen
    "\e[A\e[A" keys "SQL select 1" wait-screen
    "\e" keys "e edit the query" wait-screen
    quit
    "state/l2/dbview_history" scratch-path exists? assert-false
end

test "another program changes a row before the y"
    "two.db" "create table user(id integer primary key, name text); insert into user values(1, 'one'), (2, 'two');" made
    "two.db user" "row 1 of 2" on-screen
    "l" keys " name text " wait-screen
    "e^Unew name\r" ctl keys
    "will be new name" wait-screen
    "W" keys
    "y writes 1 change" wait-screen
    "two.db" "update user set name = 'other' where id = 1;" made
    "y" keys
    "user 1 was changed by another program (name): nothing is written" wait-screen
    "two.db" scratch-path "select name from user where id = 1;" sqlite3 "other\n" assert-str=
    # thrown away and made again
    "x" keys "Nothing is to be written" wait-screen
    "2" keys "other" wait-screen
    "e^Unew name\r" ctl keys
    "will be new name" wait-screen
    "Wy" keys
    "1 change written" wait-screen
    "two.db" scratch-path "select name from user where id = 1;" sqlite3 "new name\n" assert-str=
    # what is not written is not left by accident
    "d" keys "1 change not written" wait-screen
    "\x03" keys "once more throws away" wait-screen
    "\x03" keys
    begin 5000 lev-take 0 == if break end again
    g_lev_pid @ wait_code 0 assert=
    g_lev_fd @ close ignore
    "two.db" scratch-path "select count(*) from user;" sqlite3 "2\n" assert-str=
end

test "the table goes while its card or a question is there"
    books
    "books.db" scratch-path file_read ignore let before:str in
        "books.db author" "Tokarczuk" on-screen
        "\r" keys "] next" wait-screen
        "books.db" "drop table author;" made
        "another program changed the tables" wait-screen
        "]" keys "[" keys "j" keys
        "1" keys "book" wait-screen
        quit
    end
end

test "Esc stops a search, a sort and a query"
    "big.db" "create table t(a integer primary key, b); with recursive c(i) as (select 1 union all select i+1 from c where i<400000) insert into t select i, i*7919%1000003 from c;" made
    "big.db t" "row 1 of 400,000" on-screen
    # (Esc is there already when the first slice of work ends)
    "l" keys
    "s\e" keys
    400000 stopped-after
    screen "(sorted)" contains? 0 assert=
    "/nowhere\r\e" keys
    400000 stopped-after
    "G" keys
    "of 400,000" wait-screen
    # one that would take years
    "3" keys
    "^Uselect count(*) from t a, t b, t c where a.b+b.b+c.b=1\r\e" ctl keys
    q( 3 screen-row "stopped after " contains? ) "the end of the query" wait-until
    # what came before that stays
    "e^Uselect a.a from t a, t b where a.a = 1 and b.a < 4 or a.b + b.b = -1\r" ctl keys
    "3 rows so far" wait-screen
    "\e" keys
    "the first 3 rows: stopped after " wait-screen
    # and no more than so many rows are kept
    "e^Uselect a.a from t a, t b\r" ctl keys
    "only the first 100,000 rows" wait-screen
    quit
end
