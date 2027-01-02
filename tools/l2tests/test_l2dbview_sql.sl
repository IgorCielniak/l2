# The queries of the database viewer (sqlite/select.sl): random ones on
# random tables answered as sqlite3 answers them, in one go and paused at
# every step; what is refused and with which words; a file that changes while
# a query runs; damaged files; and the answer as columns, CSV and JSON
# (tools/dbview/output.sl).  What sqlite3 is needed for is skipped where it is not
# installed.
#
#   tools/l2tests/run.sh tools/l2tests/test_l2sqlite_select.sl

import ./support.sl
import ./sqlite_support.sl
import ../dbview/complete.sl
import ../dbview/output.sl
import sqlite/select.sl
import sqlite/write.sl

# A small database, made without sqlite3.
[*] -> [* | f:DbvFile]
word shelf
    "shelf.db" scratch-path let path:str in
        path exists? if path dbv_open ret end
        path sq_create let db:Sqlite in
            db sq_no_sync
            db sq-transaction
                db "CREATE TABLE author(id INTEGER PRIMARY KEY, name TEXT COLLATE NOCASE, born INT)" sq_define drop
                db "CREATE TABLE book(id INTEGER PRIMARY KEY, title TEXT, author INT, price REAL, cover BLOB)" sq_define drop
                db "CREATE INDEX book_author ON book(author)" sq_define drop
                db "CREATE TABLE tag(book INT, tag TEXT, PRIMARY KEY(tag, book)) WITHOUT ROWID" sq_define drop
                db "CREATE TABLE \"order\"(\"from\" INT, \"a b\" TEXT)" sq_define drop
                db "author" sq-insert name:str born:int in "Lem" 1921 end drop
                db "author" sq-insert name:str born:int in "Tokarczuk" 1962 end drop
                db "author" sq-insert name:str in "Nobody" end drop
                db "book" sq-insert title:str author:int price:float in "Solaris" 1 12.5 end drop
                db "book" sq-insert title:str author:int price:float in "Flights" 2 20.0 end drop
                db "book" sq-insert title:str author:int in "Fiasko, \"the\" last" 1 end drop
                db "tag" sq-insert book:int tag:str in 1 "sf" end drop
                db "tag" sq-insert book:int tag:str in 3 "sf" end drop
                db "tag" sq-insert book:int tag:str in 2 "travel" end drop
            end
            db sq_close
        end
        path dbv_open
    end
end

# The value as sqlite3's list mode has it.
[*, sb:ptr | v:SqValue] -> [* | sb:ptr]
word add-shown
    let sb v:SqValue in
        v.kind@ match
            [SqKind.null] => sb "NULL" strbuf_append
            [SqKind.int] => sb v.v@ strbuf_append_int
            [SqKind.real] => sb v.v@ as float _sq_real_text
            [_] => sb v.v@ as ptr v.n@ strbuf_append
        end
    end
end

# The answer's rows, a line each; the steps take so many nanoseconds (0:
# there is only one; below 0: each is late from its start).  An error is its text after `error: `.
[*, f:DbvFile, sql:str | slice:int] -> [*, addr:ptr | len:int]
word answer
    256 strbuf_new let f:DbvFile sql:str slice sb in
        try
            f.db@ sql sq_select let q:SqSelect in
                defer q sq_select_free end
                while q slice if monotonic_ns slice + else DBV_ALL end sq_select_step not do end
                q sq_select_rows for row in
                    q.width@ for col in
                        col if sb '|' strbuf_append_char sb! end
                        sb q row col sq_select_value add-shown sb!
                    end
                    sb '\n' strbuf_append_char sb!
                end
            end
        catch let err in
            sb strbuf_reset "error: " strbuf_append err err_msg strbuf_append '\n' strbuf_append_char sb!
            err err_free
        end end
        sb strbuf_detach
    end
end

# Whether the query has this answer, however it is run.
[*, f:DbvFile, sql:str | want:str] -> [*]
word answers
    let f:DbvFile sql:str want:str in
        f sql 0 answer want assert-str=
        f sql -1 answer want assert-str=
    end
end

# The first column of the answer with these two values for its ?, a line each.
[*, f:DbvFile, sql:str, name:str | n:int] -> [* | own text:str]
word with-values
    sq_values_new let f:DbvFile sql:str name:str n vs:SqValues in
        defer vs sq_values_free end
        vs name sq_add_text  vs n sq_add_int
        64 strbuf_new let sb in
            try
                f.db@ sql vs sq_select_with let q:SqSelect in
                    defer q sq_select_free end
                    q DBV_ALL sq_select_step drop
                    q sq_select_rows for row in sb q row 0 sq_select_value add-shown "," strbuf_append sb! end
                end
            catch let err in sb err err_msg strbuf_append sb! err err_free end end
            sb strbuf_detach
        end
    end
end

test-each "a ? is the next value of a list"
    ( "SELECT title FROM book WHERE title = ? OR id = ?" "Solaris" 2 "Solaris,Flights," )
    ( "SELECT title FROM book WHERE title >= ? ORDER BY title LIMIT ?" "G" 1 "Solaris," )
    ( "SELECT count(*) FROM book WHERE title = ? AND id = ?" "x' OR 1 --" 1 "0," )
    ( "SELECT ? || ?" "it's" 7 "it's7," )
    ( "SELECT t || ? FROM (SELECT title AS t FROM book WHERE title = ?)" "Solaris" 1 "" )
    ( "SELECT title FROM book WHERE title LIKE ? AND id < ?" "%a%" 9 "Solaris,Fiasko, \"the\" last," )
    ( "SELECT id FROM book WHERE title <> ? ORDER BY ?" "" 1 "1,2,3," )
    ( "SELECT id FROM book WHERE title = ?" "x" 1 "there are more values than ?" )
    ( "SELECT ?, ?, ?" "x" 1 "there are more ? than values" )
    let sql:str name:str n want:str in
        shelf let f:DbvFile in
            f sql name n with-values want assert-str=
            f dbv_close
        end
    end
end

test-each "queries, without sqlite3"
    ( "SELECT 1" "1\n" )
    ( "select title from book where author = 1 order by title" "Fiasko, \"the\" last\nSolaris\n" )
    ( "SELECT name, count(b.id), sum(price) FROM author a LEFT JOIN book b ON b.author = a.id GROUP BY a.id ORDER BY 2 DESC, 1" "Lem|2|12.5\nTokarczuk|1|20.0\nNobody|0|NULL\n" )
    ( "SELECT a.name, t.tag FROM author a JOIN book b ON a.id = b.author JOIN tag t ON t.book = b.id WHERE t.tag <> 'sf'" "Tokarczuk|travel\n" )
    ( "SELECT name FROM author WHERE name = 'lem' OR born IS NULL" "Lem\nNobody\n" )
    ( "SELECT count(*), count(born), min(born), max(name), avg(born) FROM author" "3|2|1921|Tokarczuk|1941.5\n" )
    ( "SELECT count(*), sum(born) FROM author WHERE id > 100" "0|NULL\n" )
    ( "SELECT DISTINCT tag FROM tag" "sf\ntravel\n" )
    ( "SELECT * FROM (SELECT author, count(*) AS n FROM book GROUP BY author) WHERE n > 1" "1|2\n" )
    ( "SELECT max(n), sum(s.n) FROM (SELECT count(*) n FROM book GROUP BY author) AS s" "2|3\n" )
    ( "SELECT a.name, s.n FROM author a LEFT JOIN (SELECT author, count(*) AS n FROM book GROUP BY 1) s ON s.author = a.id ORDER BY a.id" "Lem|2\nTokarczuk|1\nNobody|NULL\n" )
    ( "SELECT title FROM (SELECT title, id FROM (SELECT * FROM book WHERE id > 1) ORDER BY id LIMIT 1)" "Flights\n" )
    ( "SELECT count(*) FROM (SELECT id FROM book) x, (SELECT id FROM author) y WHERE x.id = y.id" "3\n" )
    ( "SELECT a FROM (SELECT 1 AS a, 2 AS a), (SELECT 3)" "1\n" )
    ( "SELECT name FROM author a WHERE 2 = (SELECT n FROM (SELECT author, count(*) n FROM book GROUP BY author) WHERE author = a.id)" "Lem\n" )
    ( "SELECT id FROM book ORDER BY id DESC LIMIT 1 OFFSET 1" "2\n" )
    ( "SELECT tag, count(*) n FROM tag GROUP BY tag HAVING n > 1" "sf|2\n" )
    ( "SELECT CASE WHEN price > 15 THEN 'dear' WHEN price IS NULL THEN '?' ELSE 'cheap' END FROM book" "cheap\ndear\n?\n" )
    ( "SELECT length('zażółć gęślą jaźń, 20 €'), length(CAST(x'61808061C5BCBFBF6162636465666768C5' AS TEXT)), length(CAST(x'8061626364656667686970' AS TEXT))" "23|14|11\n" )
    ( "SELECT upper(substr(title, 1, 3)) || '.', length(title), round(price / 3, 2) FROM book WHERE id BETWEEN 1 AND 2" "SOL.|7|4.17\nFLI.|7|6.67\n" )
    ( "SELECT 7 / 2, 7 / 2.0, 7 % 4, 1 / 0, '3' + 4, 5 & 3, 1 << 4, -7 / 2, NOT 3, NULL OR 1" "3|3.5|3|NULL|7|1|16|-3|0|1\n" )
    ( "SELECT 9223372036854775807 + 1, 0.1 + 0.2, 1e100, CAST('12abc' AS INTEGER)" "9.22337203685478e+18|0.3|1.0e+100|12\n" )
    ( "SELECT 'a' LIKE 'A', 'a' GLOB 'A', 'x%y' LIKE 'x\\%y' ESCAPE '\\', 'abc' GLOB '[a-c]*'" "1|0|1|1\n" )
    ( "SELECT \"a b\" FROM \"order\"" "" )
    ( "SELECT name FROM sqlite_schema WHERE type = 'index'" "book_author\n" )
    ( "-- what for\nSELECT /* one */ 1;" "1\n" )
    ( "SELECT char(76, 101, 109, 0x142), unicode('łza'), unicode(''), char(-1)" "Lemł|322|NULL|�\n" )
    ( "SELECT replace('ab', '', NULL), replace('ab', 'b', NULL), replace(NULL, '', 'x')" "ab|NULL|NULL\n" )
    ( "SELECT substr('abc', -10000000001), substr('abc', 2, 10000000000)" "|bc\n" )
    ( "SELECT group_concat(tag, '+') FROM tag" "sf+sf+travel\n" )
    ( "SELECT x.id, y.id FROM author x, author y WHERE x.id < y.id" "1|2\n1|3\n2|3\n" )
    ( "SELECT (SELECT max(price) FROM book), (SELECT id FROM book WHERE id > 7)" "20.0|NULL\n" )
    ( "SELECT name FROM author a WHERE NOT EXISTS (SELECT 1 FROM book WHERE author = a.id)" "Nobody\n" )
    ( "SELECT title FROM book WHERE id IN (SELECT book FROM tag WHERE tag = 'sf') AND author IN (SELECT id FROM author)" "Solaris\nFiasko, \"the\" last\n" )
    ( "SELECT name, (SELECT count(*) FROM book b WHERE b.author = a.id) n, (SELECT title FROM book WHERE author = a.id ORDER BY id DESC LIMIT 1) FROM author a ORDER BY n DESC, 1" "Lem|2|Fiasko, \"the\" last\nTokarczuk|1|Flights\nNobody|0|NULL\n" )
    ( "SELECT id FROM book b WHERE id = (SELECT max(id) FROM book WHERE author = b.author) ORDER BY id" "2\n3\n" )
    ( "SELECT author FROM book GROUP BY author HAVING count(*) > (SELECT count(*) FROM author WHERE born IS NULL)" "1\n" )
    ( "SELECT 1 WHERE NULL IN (SELECT 1 WHERE 0)" "" )
    ( "SELECT 5 NOT IN (SELECT born FROM author), 1921 IN (SELECT born FROM author), ')' = (SELECT ')' /* ) */ )" "NULL|1|1\n" )
    let sql:str want:str in
        shelf let f:DbvFile in
            f sql want answers
            f dbv_close
        end
    end
end

test-each "what is refused, and how it is said"
    ( "" "the statement is empty" )
    ( "DELETE FROM book" "only SELECT is supported" )
    ( "SELECT (SELECT 1, 2)" "one column here, not 2" )
    ( "SELECT 1 IN (SELECT * FROM book)" "one column here, not 5" )
    ( "SELECT 1,\n  (SELECT id FROM\n book boo boo)" "3:11" )
    ( "SELECT (SELECT nope FROM book) FROM author" "there is no column nope" )
    ( "SELECT (SELECT a.nope FROM book) FROM author a" "the table a has no column nope" )
    ( "SELECT (SELECT sum(a.id) FROM book) FROM author a" "nothing but columns of the SELECT around this one" )
    ( "SELECT (SELECT id FROM book WHERE id = ?)" "more ? than values" )
    ( "SELECT 1 FROM (book JOIN author ON 1)" "a join in parentheses is not supported in FROM" )
    ( "SELECT 1 FROM author a, (SELECT id FROM book WHERE author = a.id)" "there is no table a in FROM" )
    ( "SELECT id FROM (SELECT title FROM book)" "there is no column id" )
    ( "SELECT 1 FROM\n  (SELECT id FROM\n book boo boo)" "3:11" )
    ( "SELECT 1 FROM (SELECT ?)" "more ? than values" )
    ( "SELECT 1 UNION SELECT 2" "UNION" )
    ( "WITH x AS (SELECT 1) SELECT 1" "WITH" )
    ( "SELECT nope FROM book" "nope" )
    ( "SELECT id FROM book, author" "id" )
    ( "SELECT * FROM nope" "nope" )
    ( "SELECT date('now')" "date" )
    ( "SELECT row_number() OVER () FROM book" "" )
    ( "SELECT count(count(*)) FROM book" "count" )
    ( "SELECT id FROM book WHERE count(*) > 1" "count" )
    ( "SELECT id FROM book WHERE id = ?" "more ? than values" )
    ( "SELECT id FROM book WHERE id = :id" "without a name" )
    ( "SELECT id FROM book WHERE id = ?2" "has no number" )
    ( "SELECT id FROM book RIGHT JOIN tag ON 1" "RIGHT" )
    ( "SELECT substr('a')" "substr" )
    ( "SELECT sum(9223372036854775807) FROM book" "overflow" )
    ( "SELECT 1 LIMIT 'x'" "LIMIT is not an integer" )
    ( "SELECT 1 1" "1:10" )
    ( "SELECT id FROM book ORDER BY 7" "one of the 1 results" )
    let sql:str want:str in
        shelf let f:DbvFile in
            f sql 0 answer let said:str in
                said "error: " starts_with? not if "it was answered: " said str_cat fail-test end
                said want assert-contains
                # (the file can be used on)
                f "SELECT count(*) FROM book" "3\n" answers
                said str_free
            end
            f dbv_close
        end
    end
end

# ---------------------------------------------------------------------------
#  Random queries
# ---------------------------------------------------------------------------

const TABLES "create table p(id integer primary key, n int, r real, s text, x);
create table q(n int, s text collate nocase, r numeric);
create table k(s text collate rtrim, n int, v, primary key(s, n)) without rowid;
create index pn on p(n); create index ps on p(s desc, n); create index qs on q(s); create index qn on q(n, r desc);
create index px on p(x); create index kv on k(v, n);
"

# Appends one of the words between bars.
[*, sb:ptr | words:str] -> [* | sb:ptr]
word one-of
    let sb words:str in
        words '|' split_char let l in
            sb l l strlist_len below strlist_get strbuf_append
            l strlist_free
        end
    end
end

# (numbers whose sums are exact)
[* | sb:ptr] -> [* | sb:ptr]
word add-value
    let sb in
        5 below match
            [0] => sb "NULL|0|1|2|3|'5'|'1.5'|' 7'|'2x'|''" one-of
            [1] => sb 40 below 20 - strbuf_append_int
            [2] => sb 40 below 20 - strbuf_append_int "|.5|.25|.75|.0" one-of
            [_] => sb "'a'|'A'|'b'|'B '|'b '|'abc'|'ABC'|'żó'|'a%c'|'b_'|'cab'" one-of
        end
    end
end

[*] -> [*, addr:ptr | len:int]
word random-tables
    8192 strbuf_new "begin;\n" strbuf_append TABLES strbuf_append let sb in
        60 below 5 + for i in
            sb "insert into p(n,r,s,x) values(" strbuf_append add-value "," strbuf_append add-value "," strbuf_append add-value "," strbuf_append add-value ");\n" strbuf_append
            "insert into q values(" strbuf_append add-value "," strbuf_append add-value "," strbuf_append add-value ");\n" strbuf_append
            "insert or ignore into k values(ifnull(" strbuf_append add-value ",'-')," strbuf_append i strbuf_append_int "," strbuf_append add-value ");\n" strbuf_append sb!
        end
        sb "commit;\n" strbuf_append strbuf_detach
    end
end

global inners               # so deep may SELECTs still stand in one another

# A SELECT of one column in parentheses, with the columns around it in its
# conditions.  first: only its first row counts, so that it needs an order.
[*, sb:ptr, cols:str, deep:int | first:bool] -> [* | sb:ptr]
word add-inner
    inners @ 3 below let sb cols:str deep first was table in
        inners was 1 - !
        table match
            [0] => "z.id|z.n|z.r|z.s|z.x" "p z" "z.id"
            [1] => "z.n|z.s|z.r|z.rowid" "q z" "z.rowid"
            [_] => "z.s|z.n|z.v" "k z" "z.s, z.n"
        end
        let mine:str from:str key:str in
            # (some without the table's name: the inner one's come first)
            4 below 0 == if mine "z." "" replace else mine str_copy end let mine:str in
                mine "|" str_cat let half:str in half cols str_cat half str_free end let all:str in
                    5 below let form in
                        first form 2 == and if 3 form! end
                        sb "(SELECT " strbuf_append sb!
                        form match
                            [0] => sb "count(*)" strbuf_append
                            [1] => sb "min(|max(|count(|total(|count(DISTINCT " one-of all 2 add-expr ")" strbuf_append
                            [_] => sb form 2 == if "DISTINCT " strbuf_append mine one-of else mine 2 add-expr end
                        end
                        " FROM " strbuf_append from strbuf_append sb!
                        4 below match
                            [0] =>
                            [1] => sb " WHERE " strbuf_append mine one-of " = | > | <= " one-of cols one-of sb!
                            [2] => sb " WHERE " strbuf_append mine one-of " = " strbuf_append cols one-of " AND " strbuf_append all 1 add-expr sb!
                            [_] => sb " WHERE " strbuf_append all 1 add-expr sb!
                        end
                        form 3 >= if sb " ORDER BY " strbuf_append key strbuf_append "| DESC" one-of "| LIMIT 1| LIMIT 3| LIMIT 1 OFFSET 1| LIMIT 0" one-of sb! end
                    end
                    all str_free
                end
                mine str_free
            end
        end
        inners was !
        sb ")" strbuf_append
    end
end

# An expression over the columns (between bars).
[*, sb:ptr, cols:str | deep:int] -> [* | sb:ptr]
word add-expr
    let sb cols:str deep in
        deep 3 > 3 below 0 == or if sb cols one-of ret end
        1 deep+!
        inners @ 0 > and-if 4 below 0 == end if
            4 below match
                [0] => sb "(EXISTS |(NOT EXISTS " one-of cols deep 0 add-inner ")" strbuf_append
                [1 | 2] => sb "(" strbuf_append cols deep add-expr " IN | NOT IN " one-of cols deep 0 add-inner ")" strbuf_append
                [_] => sb cols deep 1 add-inner
            end
            ret
        end
        15 below match
            [0] => sb add-value
            [1 | 2] => sb "(" strbuf_append cols deep add-expr 6 below if " + | - | * | / | % " one-of else " || " strbuf_append end cols deep add-expr ")" strbuf_append
            [3 | 4] => sb "(" strbuf_append cols deep add-expr " = | < | <= | > | >= | <> | IS | IS NOT " one-of cols deep add-expr ")" strbuf_append
            [5] => sb "(" strbuf_append cols deep add-expr " AND | OR " one-of cols deep add-expr ")" strbuf_append
            [6] => sb "(NOT |(- |(+ " one-of cols deep add-expr ")" strbuf_append
            [7] => sb "(" strbuf_append cols deep add-expr " BETWEEN | NOT BETWEEN " one-of cols deep add-expr " AND " strbuf_append cols deep add-expr ")" strbuf_append
            [8] => sb "(" strbuf_append cols deep add-expr " IN (| NOT IN (" one-of add-value "," strbuf_append cols deep add-expr "))" strbuf_append
            [9] => sb "CASE WHEN " strbuf_append cols deep add-expr " THEN " strbuf_append cols deep add-expr " ELSE " strbuf_append cols deep add-expr " END" strbuf_append
            [10] => sb "CASE " strbuf_append cols deep add-expr " WHEN " strbuf_append cols deep add-expr " THEN " strbuf_append cols deep add-expr " END" strbuf_append
            [11] => sb "CAST(" strbuf_append cols deep add-expr " AS INTEGER)| AS TEXT)| AS REAL)| AS NUMERIC)" one-of
            [12] => sb "(" strbuf_append cols deep add-expr " COLLATE NOCASE)| COLLATE BINARY)| COLLATE RTRIM)| IS NULL)| NOTNULL)| IS TRUE)" one-of
            [13] => sb "(ifnull(" strbuf_append cols deep add-expr ",'') " strbuf_append "LIKE 'a%'|NOT LIKE '%b'|LIKE '_'|GLOB 'A*'|GLOB '[a-c]*'" one-of ")" strbuf_append
            [_] =>
                6 below match
                    [0] => sb "abs(|lower(|upper(|length(|trim(|typeof(|round(" one-of cols deep add-expr ")" strbuf_append
                    [1] => sb "substr(" strbuf_append cols deep add-expr "," strbuf_append 9 below 4 - strbuf_append_int ",2)|,-1)|)" one-of
                    [2] => sb "replace(" strbuf_append cols deep add-expr ",'b'," strbuf_append cols deep add-expr ")" strbuf_append
                    [3] => sb "iif(" strbuf_append cols deep add-expr "," strbuf_append cols deep add-expr "," strbuf_append cols deep add-expr ")" strbuf_append
                    [_] => sb "coalesce(|ifnull(|nullif(|min(|max(|instr(" one-of cols deep add-expr "," strbuf_append cols deep add-expr ")" strbuf_append
                end
        end
    end
end

# By all columns, so that only one order is right.
[*, sb:ptr | n:int] -> [* | sb:ptr]
word add-orders
    let sb n in
        sb " ORDER BY " strbuf_append sb!
        n for i in sb i if ", " strbuf_append end i 1 + strbuf_append_int " COLLATE BINARY" strbuf_append "| DESC| DESC NULLS FIRST| NULLS LAST" one-of sb! end
        sb
    end
end

# Nothing, or a WHERE with values for columns, one after the other: these may be the first of an index.
[*, sb:ptr | cols:str] -> [* | sb:ptr]
word add-ones
    let sb cols:str in
        3 below for i in
            sb i if " AND " else " WHERE " end strbuf_append cols one-of " = " strbuf_append add-value
            i 3 below 0 == and if " AND " strbuf_append cols one-of " > | <= | < | >= " one-of add-value end sb!
        end
        sb
    end
end

# Columns as they are of one table, in the order of columns: what an index
# may have.
[* | sb:ptr] -> [* | sb:ptr]
word add-plain-query
    3 below let sb table in
        table match [0] => "id|n|r|s|x" [1] => "n|s|r|rowid" [_] => "s|n|v" end
        table match [0] => " FROM p" [1] => " FROM q" [_] => " FROM k" end let cols:str from:str in
            sb "SELECT " strbuf_append sb!
            # (of k's texts "b" and "b " are the same, of q's "a" and "A": either can be the one that is shown)
            4 below match
                [0] => sb "count(*)|count(*), count(*) + 1" one-of from strbuf_append "| WHERE | LIMIT 1" one-of sb! sb strbuf_str " WHERE " ends_with? if sb cols 2 add-expr sb! end
                [1] => sb "min(|max(" one-of table match [0] => cols [1] => "n|r|rowid" [_] => "n|v" end one-of ")" strbuf_append from strbuf_append 2 below if cols add-ones else "| WHERE n > 1" one-of end sb!
                [2] => sb "DISTINCT " strbuf_append table 2 == if "n|v" else cols end one-of from strbuf_append 1 add-orders sb!
                [_] =>
                    # (the last ones tell the rows apart)
                    sb cols one-of ", " strbuf_append cols one-of ", n" strbuf_append from strbuf_append 2 below if cols add-ones else "| WHERE n > 1| WHERE s >= 'a'" one-of end
                    " ORDER BY " strbuf_append cols one-of "| DESC| DESC NULLS FIRST| NULLS LAST" one-of ", " strbuf_append
                    2 below if cols one-of "| DESC" one-of ", " strbuf_append end
                    table match [0] => "id" [1] => "rowid" [_] => "s, n" end strbuf_append "| DESC" one-of
                    3 below 0 == if " LIMIT " strbuf_append 12 below strbuf_append_int "| OFFSET 2" one-of end sb!
            end
            sb
        end
    end
end

# A WHERE with ends for columns, and at times what no index helps with.
[*, sb:ptr | cols:str] -> [* | sb:ptr]
word add-range
    let sb cols:str in
        4 below 0 == if sb ret end
        sb " WHERE " strbuf_append sb!
        begin
            6 below match
                [0 | 1] => sb cols one-of " > | >= | < | <= " one-of add-value
                [2] => sb add-value " > | >= | < | <= " one-of cols one-of
                [3 | 4] => sb cols one-of " BETWEEN " strbuf_append add-value " AND " strbuf_append add-value
                [_] => sb cols one-of " IS NOT NULL| <> 3| > '5' COLLATE NOCASE" one-of
            end sb!
            2 below 0 == if sb ret end
            sb " AND " strbuf_append sb!
        again
    end
end

# Groups, rows and sums of a range, by columns that have an index or not.
[* | sb:ptr] -> [* | sb:ptr]
word add-group-query
    3 below let sb table in
        # what tells the rows apart; the keys; and them so that equal ones look the same
        table match
            [0] => " FROM p" "id" "n|s|x|n, r|s, n|r|id" "n|s|x + 0|n, r|s, n|r + 0.0|id"
            [1] => " FROM q" "rowid" "n|s|n, r|r|s, n|rowid" "n|upper(s)|n, r|r + 0|upper(s), n|rowid"
            [_] => " FROM k" "s COLLATE BINARY, n" "s|n|v|s, n|v, n" "rtrim(s)|n|v + 0|rtrim(s), n|v + 0, n"
        end
        let from:str rest:str keys:str shows:str in
            keys '|' split_char shows '|' split_char let keys_ shows_ in
                keys_ strlist_len below let i in
                    keys_ i strlist_get shows_ i strlist_get let key:str show:str in
                        key "," contains? not let one in
                            table match [0] => "n|r|s|x|id" [1] => "n|s|r" [_] => "s|n|v" end let cols:str in
                                sb "SELECT " strbuf_append sb!
                                4 below one not if 0 max 1 min end match
                                    [0 | 1] =>
                                        sb show strbuf_append ", count(*)|, sum(n)|, min(n), max(n)|, total(n), count(DISTINCT n)|, avg(n)" one-of from strbuf_append cols add-range
                                        " GROUP BY " strbuf_append key strbuf_append "||| HAVING count(*) > 1" one-of sb!
                                        2 below if
                                            sb " ORDER BY " strbuf_append key ", " " DESC, " replace let down:str in 2 below if key strbuf_append else down strbuf_append " DESC" strbuf_append end down str_free end
                                            " LIMIT " strbuf_append 6 below strbuf_append_int "| OFFSET 1" one-of sb!
                                        else sb 2 add-orders sb! end
                                    [2] =>
                                        show key key "min(%s)" sprintf let least:str in least replace least str_free end let of:str in
                                            sb of strbuf_append ", count(*), sum(n)||, count(DISTINCT n)" one-of from strbuf_append cols add-range sb!
                                            of str_free
                                        end
                                    [_] =>
                                        sb show strbuf_append ", n" strbuf_append from strbuf_append cols add-range " ORDER BY " strbuf_append key strbuf_append "| DESC" one-of ", " strbuf_append rest strbuf_append
                                        "| LIMIT 4| LIMIT 3 OFFSET 2" one-of sb!
                                end
                                sb
                            end
                        end
                    end
                end
                keys_ strlist_free shows_ strlist_free
            end
        end
    end
end

[*] -> [*, addr:ptr | len:int]
word random-query
    512 strbuf_new 0 let sb kind in
        4 below 0 == if sb add-plain-query strbuf_detach ret end
        3 below 0 == if sb add-group-query strbuf_detach ret end
        5 below kind!
        kind match
            [0 | 1] => "a.id|a.n|a.r|a.s|a.x"
            [2] => "a.id|a.n|a.r|a.s|a.x|b.n|b.s|b.r"
            [3] => "b.s|b.n|b.v|a.n|a.s|a.r"
            [_] => "a.id|a.n|a.s|b.id|b.n|b.r|c.s|c.n"
        end
        let cols:str in
            # what it says after the columns
            256 strbuf_new kind match
                [0 | 1] => " FROM p a" strbuf_append
                [2] => " FROM p a JOIN q b ON | FROM p a LEFT JOIN q b ON " one-of "a.n = b.n|a.s = b.s|b.s = a.x|a.id = b.r|a.n = b.n AND b.r > 2" one-of
                [3] => " FROM q a JOIN k b ON | FROM q a LEFT JOIN k b ON " one-of "b.s = a.s|b.n = a.r AND b.s > 'a'|a.n + 1 = b.n" one-of
                [_] => " FROM p a, p b, k c WHERE a.n = b.id AND c.n = b.n AND " strbuf_append cols 1 add-expr
            end
            kind 4 < if
                4 below match
                    [0] => " WHERE " strbuf_append cols 1 add-expr
                    [1] => " WHERE " strbuf_append cols one-of " = | < | >= " one-of add-value
                    [2] => " WHERE " strbuf_append cols one-of " BETWEEN " strbuf_append add-value " AND " strbuf_append add-value " AND " strbuf_append cols 1 add-expr
                    [_] =>
                end
            end
            let from in
                sb "SELECT " strbuf_append sb!
                3 below 0 == if
                    sb "count(*), " strbuf_append 2 for " count(| sum(| total(| avg(| min(| max(| count(DISTINCT | sum(DISTINCT " one-of cols 2 add-expr ")," strbuf_append end
                    " 1" strbuf_append from strbuf_str strbuf_append
                    3 below if " GROUP BY " strbuf_append cols one-of 2 below if ", coalesce(" strbuf_append cols 2 add-expr ",NULL)" strbuf_append end end
                    3 below 0 == if " HAVING count(*) > 1" strbuf_append end
                    3 add-orders sb!
                else
                    1 3 below + let n in
                        sb n for i in i if ", " strbuf_append end cols 1 add-expr end
                        from strbuf_str strbuf_append n add-orders
                        3 below 0 == if " LIMIT " strbuf_append 12 below strbuf_append_int "| OFFSET 2" one-of end
                        sb!
                    end
                end
                from strbuf_free
            end
        end
        sb strbuf_detach
    end
end

test-each "random queries are answered as sqlite3 answers them" ( 1 "UTF-8" 0 ) ( 2 "UTF-8" 0 ) ( 3 "UTF-16le" 0 ) ( 4 "UTF-8" 0 ) ( 5 "UTF-16be" 0 ) ( 6 "UTF-8" 0 )
    ( 7 "UTF-8" 1 ) ( 8 "UTF-16le" 1 ) ( 9 "UTF-8" 2 ) ( 10 "UTF-8" 2 )
    let seed enc:str nested in
        inners nested !
        sqlite3? not if "sqlite3 is not installed" skip-test end
        _sqt_rng seed xs64_init drop
        "rq.db" scratch-path let path:str in
            path enc "PRAGMA encoding='%s';" sprintf sqlite3 "" assert-str=
            path random-tables sqlite3 "" assert-str=
            path dbv_open strlist_new 16384 strbuf_new 0 let f:DbvFile asked sql same in
                90 for
                    random-query let one:str in
                        asked one strlist_push asked!
                        sql one strbuf_append ";\nselect '=====';\n" strbuf_append sql!
                    end
                end
                path sql strbuf_str sqlite3 let all:str in
                    asked strlist_len for i in
                        all "=====\n" index_of let k in
                            all.ptr k asked i strlist_get let want:str one:str in
                                f one 0 answer let got:str in
                                    f one 1 answer got assert-str=
                                    # (a sum that is too large ends both)
                                    want "rror" contains? got "error: " starts_with? and or-if
                                        # (a sum of the columns around it alone)
                                        nested got "SELECT around this one is not supported" contains? and
                                    end not if
                                        got want streq not if one "\n" str_cat got str_cat "\nsqlite3:\n" str_cat want str_cat fail-test end
                                        1 same+!
                                    end
                                end
                            end
                            all.ptr k + 6 + all.len k - 6 - all!
                        end
                    end
                end
                same nested if 40 else 80 end > 1 assert=
                asked strlist_free sql strbuf_free f dbv_close
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Many rows
# ---------------------------------------------------------------------------

# A table of 3000 rows with texts that begin alike, as addresses do, doubles, and NULLs.
[*] -> [* | f:DbvFile]
word crowd
    "crowd.db" scratch-path let path:str in
        path exists? if path dbv_open ret end
        path sq_create let db:Sqlite in
            db sq_no_sync
            64 strbuf_new let sb in
                db sq-transaction
                    db "CREATE TABLE c(id INTEGER PRIMARY KEY, t TEXT, u TEXT COLLATE NOCASE, v TEXT COLLATE RTRIM, r REAL, g INT, z BLOB)" sq_define drop
                    db "CREATE INDEX cg ON c(g, t)" sq_define drop
                    3000 for i in
                        i 7919 * 3001 % let k in
                            sb strbuf_reset "https://example.com/some/long/way/" strbuf_append k 900 % strbuf_append_int k 3 % 0 == if " /x" strbuf_append end drop
                            sb strbuf_str let t:str in
                                i 11 % 0 == if db "c" sq-insert g:int in k 40 % end drop
                                else
                                    db "c" sq-insert t:str u:str v:str r:float g:int z:str in
                                        t
                                        t.ptr t.len k 5 % 0 == if 7 - 0 max end
                                        k 2 % if "ab      " else "ab" end
                                        k 77 % int>float 7.0 f/
                                        k 40 %
                                        t
                                    end drop
                                end
                            end
                        end
                    end
                end
                sb strbuf_free
            end
            db sq_close
        end
        path dbv_open
    end
end

# Whether the rows of the query, whose first column is the key and whose last is the id, are in the order of the
# key (down: the other way round), and equal ones in that of the id.
[*, f:DbvFile, sql:str, how:SqCollation | down:bool] -> [*]
word in-order
    let f:DbvFile sql:str how:SqCollation down in
        2 for turn in
            f.db@ sql sq_select let q:SqSelect in
                while q turn if 1 else DBV_ALL end sq_select_step not do end
                q sq_select_rows 3000 assert=
                1 q sq_select_rows range i in
                    q i 1 - 0 sq_select_value q i 0 sq_select_value how _sq_order down if neg end
                    dup 0 == if drop q i 1 - 1 sq_select_int q i 1 sq_select_int < if -1 else 1 end end
                    0 < assert-true
                end
                q sq_select_free
            end
        end
    end
end

test "many rows are in order, whatever their texts have in common"
    crowd let f:DbvFile in
        f "SELECT t, id FROM c ORDER BY t, id" SqCollation.binary 0 in-order
        f "SELECT t, id FROM c ORDER BY t DESC, id" SqCollation.binary 1 in-order
        f "SELECT u, id FROM c ORDER BY u, id" SqCollation.nocase 0 in-order
        f "SELECT v, id FROM c ORDER BY v, id" SqCollation.rtrim 0 in-order
        f "SELECT v, id FROM c ORDER BY v COLLATE BINARY DESC, id" SqCollation.binary 1 in-order
        f "SELECT r, id FROM c ORDER BY r, id" SqCollation.binary 0 in-order
        f "SELECT z, id FROM c ORDER BY z, id" SqCollation.binary 0 in-order
        f "SELECT coalesce(r, t), id FROM c ORDER BY 1 DESC, id" SqCollation.binary 1 in-order
        f "SELECT 9007199254740992 + g, id FROM c ORDER BY 1, id" SqCollation.binary 0 in-order
        f dbv_close
    end
end

test-each "the first rows of many are those of the whole answer"
    ( "SELECT id, t FROM c ORDER BY t, id" ) ( "SELECT id, v FROM c ORDER BY v DESC, r, id" ) ( "SELECT id, abs(g) FROM c ORDER BY g, u DESC" ) ( "SELECT t, count(*), max(r) FROM c GROUP BY t ORDER BY 3, 1" ) ( "SELECT DISTINCT u, g FROM c ORDER BY g, u" ) ( "SELECT * FROM c" ) ( "SELECT g, count(*) FROM c GROUP BY g" )
    let sql:str in
        crowd let f:DbvFile in
            f sql 0 answer let all:str in
                all '\n' split_char let lines in
                    "0 0|1 0|5 0|5 3|20 2000|9 2995|3 4000" '|' split_char let limits in
                        limits strlist_len for i in
                            limits i strlist_get split_ws let two in
                                two 0 strlist_get parse_int ignore two 1 strlist_get parse_int ignore let n from in
                                    64 strbuf_new let want in
                                        from from n + lines strlist_len 1 - min range k in want lines k strlist_get strbuf_append '\n' strbuf_append_char drop end
                                        sql n from "%s LIMIT %d OFFSET %d" sprintf let some:str in f some want strbuf_str answers end
                                    end
                                end
                            end
                        end
                    end
                end
            end
            f dbv_close
        end
    end
end

test-each "queries of many rows"
    ( "SELECT count(*), count(z), sum(length(z)), count(DISTINCT typeof(z)) FROM c" "3000|2727|103223|2\n" )
    ( "SELECT count(*) FROM (SELECT DISTINCT g FROM c)" "40\n" )
    ( "SELECT count(*) FROM (SELECT DISTINCT g FROM c WHERE t IS NULL)" "8\n" )
    ( "SELECT count(*) FROM c WHERE g IN (1, 5, -7, '9', 5.0, 77)" "225\n" )
    ( "SELECT count(*) FROM c WHERE g + 0 IN (1, 5, -7, '9', NULL, 77) OR g NOT IN (3, 4, NULL, 5)" "150\n" )
    ( "SELECT count(*), count(DISTINCT a.id) FROM c a, c b, c d WHERE b.g = a.g AND d.id = b.id AND d.id = 77" "74|74\n" )
    ( "SELECT count(DISTINCT x) FROM (SELECT CASE WHEN id % 2 THEN -9223372036854775807 - 1 ELSE -9223372036854775808.0 END AS x FROM c)" "1\n" )
    ( "SELECT a.id FROM c a WHERE a.id < 9 AND NOT EXISTS (SELECT 1 FROM c b WHERE b.id = a.id * 400)" "8\n" )
    ( "SELECT count(*), count(b.id), count(d.id) FROM c a LEFT JOIN c b ON b.id = a.g AND b.g > 20 JOIN c d ON d.id = a.id AND a.id = 'k2'" "0|0|0\n" )
    ( "SELECT count(*), count(b.id), count(d.id) FROM c a LEFT JOIN c b ON b.id = a.g AND b.g > 20 JOIN c d ON d.id = a.id AND a.id < 100" "99|36|99\n" )
    ( "SELECT count(*), count(b.id) FROM c a LEFT JOIN c b ON b.id = a.g AND b.g > 20 WHERE b.g < 30" "600|600\n" )
    ( "SELECT count(*), count(b.id) FROM c a LEFT JOIN c b ON b.id = a.g AND b.g > 20 WHERE b.g IS NULL" "1501|0\n" )
    ( "SELECT count(*), count(b.id) FROM c a LEFT JOIN c b ON b.id = a.g AND b.g > 20 WHERE b.g IS NOT 30" "2701|1200\n" )
    ( "SELECT count(*), count(b.id) FROM c a LEFT JOIN c b ON b.id = a.g AND b.g > 20 WHERE b.g < 30 OR a.id < 50" "649|618\n" )
    ( "SELECT count(*), count(b.id), count(d.id) FROM c a LEFT JOIN c b ON b.id = a.g AND b.g > 20 LEFT JOIN c d ON d.id = b.g WHERE d.g = a.g" "75|75|75\n" )
    ( "SELECT count(*), count(b.id), count(d.id) FROM c a LEFT JOIN c b ON b.id = a.g AND b.g > 20 LEFT JOIN c d ON d.id = b.g AND d.r > 3 WHERE b.r > 1" "1424|1424|824\n" )
    let sql:str want:str in crowd let f:DbvFile in f sql want answers f dbv_close end end
end

test "columns of every two types are joined as they are compared"
    "types.db" scratch-path sq_create let db:Sqlite in
        db sq_no_sync
        db "CREATE TABLE m(id INTEGER PRIMARY KEY, i INT, t TEXT, n NUMERIC, r REAL, x, c TEXT COLLATE NOCASE)" sq_define drop
        db "CREATE INDEX mt ON m(t)" sq_define drop
        db "CREATE INDEX mn ON m(n)" sq_define drop
        "5|5.0|05| 5|5x|k1|K1||-0|0|0.0|1e1|10|9007199254740993|9007199254740992.0|2.5|2.50" '|' split_char let texts in
            db sq-transaction
                240 for i in
                    texts i 7 * texts strlist_len % strlist_get let s:str in
                        sq_values_new let vs:SqValues in
                            vs sq_add_null
                            6 for k in
                                i k + 5 % match
                                    [0] => vs i k * 11 % sq_add_int
                                    [1] => vs i k + 9 % int>float 2.0 f/ sq_add_real
                                    [2] => i 3 % if vs s sq_add_blob else vs sq_add_null end
                                    [_] => vs s sq_add_text
                                end
                            end
                            db "m" vs sq_insert drop
                            vs sq_values_free
                        end
                    end
                end
            end
        end
        db sq_close
    end
    "types.db" scratch-path dbv_open let f:DbvFile in
        "i t n r x c id" split_ws let cols in
            cols foreach let a:str in cols foreach let b:str in
                # (no index and nothing kept can answer the second)
                f b a "SELECT count(*), total(p.id * 7 + q.id) FROM m p JOIN m q ON NOT (q.%s <> p.%s)" sprintf 0 answer let want:str in
                    f b a "SELECT count(*), total(p.id * 7 + q.id) FROM m p JOIN m q ON q.%s = p.%s" sprintf want answers
                    f b a "SELECT count(*), total(p.id * 7 + q.id) FROM m p LEFT JOIN m o ON o.id = p.id JOIN m q ON q.%s = p.%s" sprintf want answers
                end
            end end end end
        end
        f dbv_close
    end
end

test "a zero below 0 stays one"
    shelf let f:DbvFile in
        f.db@ "SELECT -0.0, CAST('-0' AS REAL), '-0' * 1.5, abs(-0.0), 0 - 0.0, -(0), round(-0.0)" sq_select let q:SqSelect in
            q DBV_ALL sq_select_step assert-true
            4 for i in q 0 i sq_select_value SqValue.v@ 1 63 shl assert= end
            4 7 range i in q 0 i sq_select_value SqValue.v@ 0 assert= end
            q sq_select_free
        end
        f dbv_close
    end
end

# ---------------------------------------------------------------------------
#  While others write, and damaged files
# ---------------------------------------------------------------------------

# A table of so many numbers.
[*, name:str | n:int] -> [*]
word numbers
    let name:str n in
        name scratch-path sq_create let db:Sqlite in
            db sq_no_sync
            db sq-transaction
                db "CREATE TABLE t(a INTEGER PRIMARY KEY, b INT)" sq_define drop
                n for i in db "t" sq-insert b:int in i 1 + end drop end
            end
            db sq_close
        end
    end
end

test "a join from few rows of a table looks for the others by the index"
    "range.db" scratch-path let path:str in
        path sq_create let db:Sqlite in
            db sq_no_sync
            db sq-transaction
                db "CREATE TABLE s(id INTEGER PRIMARY KEY, label TEXT, grade INT)" sq_define drop
                db "CREATE INDEX s_grade ON s(grade DESC)" sq_define drop
                db "CREATE TABLE b(id INTEGER PRIMARY KEY, a INT, n INT)" sq_define drop
                db "CREATE INDEX b_a ON b(a)" sq_define drop
                500 for i in i int>str let l:str in db "s" sq-insert label:str grade:int in l i 3 * end drop end end
                20000 for i in i 7919 * 700 % i let a n in db "b" sq-insert a:int n:int in a n end drop end end
            end
            db sq_close
        end
        path dbv_open let f:DbvFile in
            "WHERE s.id < 5|WHERE s.id BETWEEN 490 AND 600 AND b.n > 100|WHERE s.id > 497 AND s.id > 499|WHERE s.id < -3|WHERE s.id <= 3 OR s.id = 5|WHERE s.grade < 12|WHERE s.grade BETWEEN 30 AND 60 AND s.id > 12|WHERE s.grade >= 1490 AND b.n < 9000|WHERE s.grade < 900|WHERE s.grade > 9 AND s.grade < NULL" '|' split_char let ways in
                ways strlist_len for i in
                    # (+ keeps it from the index)
                    ways i strlist_get "SELECT count(*), sum(b.n), max(s.label) FROM s JOIN b ON +b.a = s.id %s" sprintf let plain:str in
                        f plain 0 answer let want:str in
                            f plain -1 answer want assert-str=
                            f ways i strlist_get "SELECT count(*), sum(b.n), max(s.label) FROM s JOIN b ON b.a = s.id %s" sprintf want answers
                            f ways i strlist_get "SELECT count(*), sum(b.n), max(s.label) FROM b JOIN s ON b.a = s.id %s" sprintf want answers
                            f ways i strlist_get "SELECT count(*), sum(b.n), max(s.label) FROM s LEFT JOIN b ON b.a = s.id %s" sprintf 0 answer nip 0 > assert-true
                        end
                    end
                end
            end
            "s.id < 5|s.grade < 15|s.grade > 1485" '|' split_char let few in
                few strlist_len for i in
                    f.db@ few i strlist_get "SELECT count(*) FROM s JOIN b ON b.a = s.id WHERE %s" sprintf sq_select let q:SqSelect in
                        q DBV_ALL sq_select_step assert-true
                        q.seen@ 500 < assert-true
                        q sq_select_free
                    end
                end
            end
            f dbv_close
        end
    end
end

test "a number of a column without a type is not equal to a text, also by an index"
    "range.db" scratch-path let path:str in
        path sq_create let db:Sqlite in
            db sq-transaction
                db "CREATE TABLE u(v)" sq_define drop
                db "CREATE TABLE t(x TEXT)" sq_define drop
                db "CREATE INDEX tx ON t(x)" sq_define drop
                db "u" sq-insert v:int in 3 end drop
                db "u" sq-insert v:str in "4" end drop
                1000 for i in db "t" sq-insert x:int in i 10 % end drop end
            end
            db sq_close
        end
        path dbv_open let f:DbvFile in
            f "SELECT count(*), min(t.x), max(t.x) FROM u JOIN t ON t.x = u.v" "100|4|4\n" answers
            f "SELECT u.v, count(t.x) FROM u LEFT JOIN t ON t.x = u.v GROUP BY u.v" "3|0\n4|100\n" answers
            f "SELECT count(DISTINCT x), count(DISTINCT x || ''), sum(DISTINCT x), avg(DISTINCT x + 0.5) FROM t" "10|10|45|5.0\n" answers
            f dbv_close
        end
    end
end

test "a query begins again when the file changed, and lets others write"
    "n.db" 2000 numbers
    "n.db" scratch-path let path:str in
        path dbv_open let f:DbvFile in
            f.db@ "SELECT count(*), sum(b), min(a) FROM t" sq_select let q:SqSelect in
                q 1 sq_select_step 0 assert=
                q.seen@ 2000 < 1 assert=
                # (nothing is locked between two steps)
                path sq_open_write let db:Sqlite in
                    db sq_no_sync
                    db sq-transaction db "t" sq-insert b:int in 1000000 end drop end
                    db sq_close
                end
                while q 1 sq_select_step not do end
                q.restarts@ 1 assert=
                q 0 0 sq_select_value SqValue.v@ 2001 assert=
                q 0 1 sq_select_value SqValue.v@ 3001000 assert=
                q sq_select_free
            end
            f dbv_close
        end
    end
end

test "a query that others disturb again and again holds the file at last"
    "n.db" 2000 numbers
    "n.db" scratch-path let path:str in
        path dbv_open let f:DbvFile in
            f.db@ "SELECT count(b) FROM t" sq_select 0 let q:SqSelect wrote in
                while q 1 sq_select_step not do
                    try
                        path sq_open_write let db:Sqlite in
                            defer db sq_close end
                            db sq_no_sync
                            db sq-transaction db "t" sq-insert b:int in 1 end drop end
                            1 wrote+!
                        end
                    catch let err in err err_code SQ_LOCKED assert= err err_free break end end
                end
                while q DBV_ALL sq_select_step not do end
                wrote 3 assert=
                q 0 0 sq_select_value SqValue.v@ 2003 assert=
                q sq_select_free
            end
            f dbv_close
        end
    end
end

# (the rows that are read, and whether the answer's come at once)
test-each "an index saves the sorting, and the reading of the table"
    ( "SELECT max(b) FROM t" 1 1 ) ( "SELECT min(a) FROM t" 1 1 )
    ( "SELECT * FROM t ORDER BY b DESC LIMIT 5" 5 1 ) ( "SELECT a FROM t ORDER BY b, a LIMIT 7" 7 1 )
    ( "SELECT b FROM t ORDER BY a DESC LIMIT 3" 3 1 ) ( "SELECT b FROM t WHERE b > 10 ORDER BY b LIMIT 2" 2 1 )
    ( "SELECT count(*) FROM t" 3000 1 ) ( "SELECT a FROM t ORDER BY b + 1 LIMIT 2" 3000 0 )
    ( "SELECT a, b FROM t WHERE b BETWEEN 10 AND 14" 5 1 ) ( "SELECT count(*) FROM t WHERE b > 2990" 10 1 )
    ( "SELECT a FROM t WHERE a + 0 > 5 AND b < 4" 3 1 ) ( "SELECT max(b) FROM t WHERE b < 100" 1 1 )
    ( "SELECT b, sum(a) FROM t GROUP BY b LIMIT 3" 4 1 ) ( "SELECT b, count(*) FROM t WHERE b > 2 GROUP BY b ORDER BY b DESC LIMIT 2" 3 1 )
    ( "SELECT b, count(*) FROM t GROUP BY b ORDER BY 2 LIMIT 2" 3000 0 )
    let sql:str seen come in
        "in.db" scratch-path let path:str in
            path exists? not if
                "in.db" 3000 numbers
                path sq_open_write let db:Sqlite in db sq_no_sync db "CREATE INDEX tb ON t(b)" sq_define drop db sq_close end
            end
            path dbv_open let f:DbvFile in
                f.db@ sql sq_select let q:SqSelect in
                    q sq_select_rows_come? come assert=
                    q DBV_ALL sq_select_step drop
                    q.seen@ seen assert=
                    q sq_select_free
                end
                f dbv_close
            end
        end
    end
end

# (the rows that are read, and whether the answer's come at once)
test-each "conditions on the first columns of an index say which part of it is read"
    ( "SELECT max(n) FROM t WHERE g = 7" 1 1 "99" ) ( "SELECT n FROM t WHERE g = 7 ORDER BY n DESC LIMIT 1" 1 1 "99" )
    ( "SELECT v FROM t WHERE g = 7 AND n = 42" 1 1 "742" ) ( "SELECT v FROM t WHERE n = 42 AND 7 = g" 1 1 "742" )
    ( "SELECT v FROM t WHERE g = 7 AND n >= 90 AND n < 92 ORDER BY n" 2 1 "790" )
    ( "SELECT v FROM t WHERE g = 7 AND n > 89 ORDER BY g, n DESC LIMIT 2" 2 1 "799" )
    ( "SELECT min(n) FROM t WHERE g = 7 AND n > 10" 1 1 "11" ) ( "SELECT count(*) FROM t WHERE g = 7 AND n = NULL" 100 1 "0" )
    ( "SELECT v FROM t WHERE k = 3 AND g = 7 ORDER BY id LIMIT 1" 1 1 "703" ) ( "SELECT v FROM t WHERE g = 7 ORDER BY v DESC LIMIT 1" 100 0 "799" )
    let sql:str seen come first:str in
        "wide.db" scratch-path let path:str in
            path exists? not if
                path sq_create let db:Sqlite in
                    db sq_no_sync
                    db sq-transaction
                        db "CREATE TABLE t(id INTEGER PRIMARY KEY, g INT, n INT, k INT, v INT, UNIQUE(g, n))" sq_define drop
                        db "CREATE INDEX tk ON t(g, k)" sq_define drop
                        40 for g in 100 for n in db "t" sq-insert g:int n:int k:int v:int in g n n 10 % g 100 * n + end drop end end
                    end
                    db sq_close
                end
            end
            path dbv_open let f:DbvFile in
                f.db@ sql sq_select let q:SqSelect in
                    q sq_select_rows_come? come assert=
                    q DBV_ALL sq_select_step drop
                    q 0 0 sq_select_text first assert-str=
                    q.seen@ seen assert=
                    q sq_select_free
                end
                f dbv_close
            end
        end
    end
end

# The lines in the order of their bytes.
[* | text:str] -> [* | text:str]
word sorted-lines lines strlist_sort "\n" join end

# (a + in the place of the ? keeps the condition from the index: the answer has to be the same)
test-each "x IN (...), x = 1 OR x = 2, and x = 1 OR y = 2 look their rows up by the index"
    ( "SELECT v, g FROM e WHERE ?g IN (7, 3, 3, NULL, 900)" 20 ) ( "SELECT v FROM e WHERE ?g = 7 OR g = 3 OR g IN (5, 6)" 40 )
    ( "SELECT v FROM e WHERE ?id IN (7, 9, 11.0, 11.5, 'x', 99999)" 3 ) ( "SELECT v FROM e WHERE ?g IN (SELECT id FROM e WHERE id < 4)" 33 )
    ( "SELECT count(*), sum(v), min(s), count(DISTINCT s) FROM e WHERE ?g IN (7, 3)" 20 ) ( "SELECT g, count(*) FROM e WHERE ?g IN (7, 3) GROUP BY g" 20 )
    ( "SELECT v FROM e WHERE ?g IN (7, 3) ORDER BY v DESC LIMIT 4" 20 ) ( "SELECT v FROM e WHERE ?g IN (7, 3) AND v > 2000" 20 )
    ( "SELECT v FROM e WHERE ?s IN ('s5', 7, 's9')" 20 ) ( "SELECT v FROM e WHERE ?g IN (SELECT 1 FROM e WHERE id < 0)" 0 )
    ( "SELECT e.v, o.v FROM e JOIN e o ON o.id = e.g WHERE ?e.g IN (7, 3)" 40 )
    ( "SELECT v, g FROM e WHERE ?g = 7 OR ?s = 's9'" 20 ) ( "SELECT v FROM e WHERE ?g = 7 OR ?s = 's7' OR ?id = 8" 11 )
    ( "SELECT v FROM e WHERE (?g = 7 AND v < 2000) OR (v > 5 AND ?s IN ('s9', 's5')) ORDER BY v DESC LIMIT 7" 30 )
    ( "SELECT count(*), max(v) FROM e WHERE (?g = 7 OR ?s = 's9') AND v > 100" 20 ) ( "SELECT g, count(*) FROM e WHERE ?g = 7 OR ?s = 's9' GROUP BY g" 20 )
    ( "SELECT v FROM e WHERE ?g = 7777 OR ?s = 'none'" 0 ) ( "SELECT v FROM e WHERE ?g = 7 OR v = 12" 3000 ) ( "SELECT v FROM e WHERE ?g = 7 OR NOT (?s = 's9')" 3000 )
    ( "SELECT e.v, o.v FROM e JOIN e o ON o.id = e.g WHERE ?e.g = 7 OR ?e.s = 's9'" 40 )
    let sql:str most in
        "each.db" scratch-path let path:str in
            path exists? not if
                path sq_create let db:Sqlite in
                    db sq_no_sync
                    db sq-transaction
                        db "CREATE TABLE e(id INTEGER PRIMARY KEY, g INT, s TEXT, v INT)" sq_define drop
                        db "CREATE INDEX e_g ON e(g DESC)" sq_define drop
                        db "CREATE INDEX e_s ON e(s, v)" sq_define drop
                        3000 for i in i 300 % "s%d" sprintf let s:str in db "e" sq-insert g:int s:str v:int in i 300 % s i end drop end end
                    end
                    db sq_close
                end
            end
            path dbv_open let f:DbvFile in
                # (in an order of their own, which nobody asked for)
                sql "?" "" replace let plain:str in
                    f.db@ plain sq_select let q:SqSelect in
                        q DBV_ALL sq_select_step drop
                        q.seen@ most > if q.seen@ most assert= end
                        q sq_select_free
                    end
                    f plain 0 answer sorted-lines f sql "?" "+" replace 0 answer sorted-lines assert-str=
                    f plain -1 answer f plain 0 answer assert-str=
                end
                f dbv_close
            end
        end
    end
end

# (a + in the place of the ? keeps the condition from the indexes, or ORDER BY from their order; most: no
# more rows than these are read)
test-each "the rows of a further table, or of a SELECT inside, are found by all columns of an index, and by ends of a range; a LIMIT stops early"
    ( "SELECT count(*), sum(e.at) FROM u JOIN e ON ?e.u = u.id AND ?e.k = 2 WHERE u.g = 3" 500 )
    ( "SELECT count(*), sum(e.at) FROM u LEFT JOIN e ON ?e.k = 2 AND ?e.u = u.id WHERE u.g = 3" 500 )
    ( "SELECT count(*), sum(e.at) FROM u JOIN e ON ?e.u = u.id AND ?e.k >= 2 AND ?e.k < 4 WHERE u.g = 3" 950 )
    ( "SELECT count(*), sum(e.at) FROM u JOIN e ON ?e.at BETWEEN u.id * 10 AND u.id * 10 + 5 WHERE u.g = 3" 700 )
    ( "SELECT count(*), sum(e.at) FROM u JOIN e ON ?e.id > u.id * 90 AND ?e.id <= u.id * 90 + 5.5 WHERE u.g = 3" 700 )
    ( "SELECT count(*), sum(e.at) FROM u LEFT JOIN e ON ?e.id > CAST(u.name AS INT) AND ?e.id < 9 WHERE u.g = 3" 9000 )
    ( "SELECT count(*), sum(g.a) FROM f JOIN f g ON ?g.a = f.b AND ?g.b = f.a" 3200 )
    ( "SELECT count(*), max(e.at) FROM e WHERE ?e.k = 3 AND ?e.u = 17" 12 )
    ( "SELECT e.at, u.name FROM e JOIN u ON u.id = e.u ORDER BY ?e.at DESC LIMIT 5" 30 )
    ( "SELECT e.at, u.name FROM u JOIN e ON u.id = e.u ORDER BY ?e.at LIMIT 5 OFFSET 3" 30 )
    ( "SELECT u.id, u.name FROM u LEFT JOIN e ON e.u = u.id AND e.k = 1 WHERE u.g > 3 ORDER BY ?u.id DESC LIMIT 1" 60 )
    ( "SELECT e.at, u.name FROM e JOIN u ON u.id = e.u WHERE u.id = 8 ORDER BY ?e.at DESC LIMIT 5" 60 )
    ( "SELECT at FROM e WHERE k <> 2 ORDER BY ?at DESC LIMIT 5" 400 )
    ( "SELECT at FROM e WHERE at % 1000 = 77 ORDER BY ?at DESC LIMIT 5" 9000 )
    ( "SELECT u.id, (SELECT at FROM e WHERE ?e.u = u.id ORDER BY ?e.id DESC LIMIT 1), (SELECT max(k) FROM e WHERE ?e.u = u.id) FROM u" 200 )
    ( "SELECT u.id FROM u WHERE EXISTS (SELECT * FROM e WHERE ?e.u = u.id AND ?e.k = 4 AND at > 4000)" 200 )
    ( "SELECT u.id FROM u WHERE NOT EXISTS (SELECT * FROM f WHERE ?f.b = u.id AND ?f.a = u.g) AND u.id < 90" 200 )
    ( "SELECT u.id, (SELECT count(*) FROM e WHERE ?e.at < u.id AND e.k = 1) FROM u" 200 )
    ( "SELECT u.id FROM u WHERE u.id IN (SELECT e.u FROM f JOIN e ON ?e.id = f.a WHERE ?f.b = u.g)" 200 )
    ( "SELECT count(*), max(x.w) FROM (SELECT at AS w, k, u AS id FROM e WHERE k > 1) x WHERE ?x.id = 17 AND x.w < 8000" 60 )
    ( "SELECT x.*, y.name FROM (SELECT at AS w, u FROM (SELECT * FROM e WHERE k = 2) WHERE ?at < 300) x JOIN u y ON y.id = x.u" 400 )
    ( "SELECT u.id, x.w FROM u LEFT JOIN (SELECT at AS w, u FROM e WHERE k = 2) x ON ?x.u = u.id AND x.w < 1500" 2200 )
    ( "SELECT id FROM u WHERE id NOT IN (SELECT u FROM e WHERE ?u > 9) AND id NOT IN (SELECT b FROM f WHERE b < 5 LIMIT 3 OFFSET 99)" 200 )
    ( "SELECT count(*), sum(c) FROM h WHERE ?a = 7 OR ?b = 7" 60 )
    ( "SELECT a, b, c FROM h WHERE ?a = 7 OR ?b IN (7, 9) OR (?b = 11 AND c > 3000) ORDER BY a DESC, b" 120 )
    ( "SELECT count(*) FROM u LEFT JOIN f ON f.b = u.id WHERE u.id IN (SELECT e.u FROM f JOIN e ON ?e.id = f.a WHERE ?f.b = u.g)" 5000 )
    let sql:str most in
        "led.db" scratch-path let path:str in
            path exists? not if
                path sq_create let db:Sqlite in
                    db sq_no_sync
                    db sq-transaction
                        db "CREATE TABLE u(id INTEGER PRIMARY KEY, name TEXT, g INT)" sq_define drop
                        db "CREATE TABLE e(id INTEGER PRIMARY KEY, u INT, k INT, at INT, note TEXT)" sq_define drop
                        db "CREATE INDEX e_k ON e(k)" sq_define drop
                        db "CREATE INDEX e_uk ON e(u, k DESC)" sq_define drop
                        db "CREATE UNIQUE INDEX e_at ON e(at)" sq_define drop
                        db "CREATE TABLE f(a INT, b INT, PRIMARY KEY(a, b)) WITHOUT ROWID" sq_define drop
                        db "CREATE TABLE h(a INT, b INT, c INT, PRIMARY KEY(a DESC, b)) WITHOUT ROWID" sq_define drop
                        db "CREATE INDEX h_b ON h(b)" sq_define drop
                        6000 for i in i 300 % i 300 / i 7 * + 300 % let a b in db "h" sq-insert a:int b:int c:int in a b i end drop end end
                        200 for i in i int>str let s:str in db "u" sq-insert name:str g:int in s i 7 % end drop end end
                        9000 for i in i 7919 * 9001 % i 7907 * 211 % i 5 % let at u k in db "e" sq-insert u:int k:int at:int note:str in u k at "some words that make the row longer" end drop end end
                        200 for i in 8 for k in i i k 25 * + 1 + 200 % let a b in db "f" sq-insert a:int b:int in a b end drop end end end
                    end
                    db sq_close
                end
            end
            path dbv_open let f:DbvFile in
                sql "?" "" replace let plain:str in
                    f.db@ plain sq_select let q:SqSelect in
                        q DBV_ALL sq_select_step drop
                        q.seen@ most > if q.seen@ most assert= end
                        q sq_select_free
                    end
                    f plain 0 answer sorted-lines f sql "?" "+" replace 0 answer sorted-lines assert-str=
                    f plain -1 answer f plain 0 answer assert-str=
                end
                f dbv_close
            end
        end
    end
end

test "no more rows than wanted are kept, and what was taken is forgotten"
    "n.db" 3000 numbers
    "n.db" scratch-path dbv_open let f:DbvFile in
        f.db@ "SELECT a FROM t ORDER BY b DESC" sq_select let q:SqSelect in
            100 q.most!
            while q 1 sq_select_step not do end
            q sq_select_rows 100 assert= q.cut_off@ 1 assert=
            q 0 0 sq_select_value SqValue.v@ 3000 assert=  q 99 0 sq_select_value SqValue.v@ 2901 assert=
            q sq_select_free
        end
        f.db@ "SELECT a FROM t LIMIT 100" sq_select let q:SqSelect in
            100 q.most!
            while q 1 sq_select_step not do end
            q sq_select_rows 100 assert= q.cut_off@ 0 assert=
            q sq_select_free
        end
        f.db@ "SELECT a FROM t WHERE a % 2" sq_select 0 let q:SqSelect sum in
            begin
                q 1 sq_select_step let done in
                    q sq_select_rows for i in q i 0 sq_select_value SqValue.v@ sum+! end
                    q sq_select_taken  q sq_select_rows 0 assert=
                    done if break end
                end
            again
            sum 2250000 assert=
            q sq_select_free
        end
        f dbv_close
    end
end

# The rows, taken a few at a time, are those of the whole answer.
[*, f:DbvFile | sql:str] -> [*]
word taken-alike
    let f:DbvFile sql:str in
        64 strbuf_new 0 f.db@ sql sq_select f.db@ sql sq_select let sb at all:SqSelect q:SqSelect in
            all SQ_SELECT_ALL sq_select_step assert-true
            begin
                q 1 sq_select_step let done in
                    q sq_select_rows_come? if
                        q sq_select_rows for i in
                            q.width@ for k in
                                # (the texts that were there are written over)
                                sb strbuf_reset q i k sq_select_text strbuf_append drop
                                sb strbuf_str all at k sq_select_text assert-str=
                            end
                            1 at+!
                        end
                        q sq_select_taken
                    end
                    done if break end
                end
            again
            at all sq_select_rows assert=
            sb strbuf_free  q sq_select_free  all sq_select_free
        end
    end
end

test-each "rows that are taken a few at a time are those of the whole answer"
    ( "SELECT DISTINCT b.t, b.id FROM c a LEFT JOIN c b ON b.id = a.g JOIN c d ON d.id = a.id" )
    ( "SELECT DISTINCT t FROM c" ) ( "SELECT DISTINCT u, g FROM c LIMIT 2000 OFFSET 50" ) ( "SELECT DISTINCT g, t FROM c" ) ( "SELECT DISTINCT t, g FROM c WHERE g IN (1, 5, 9)" )
    ( "SELECT DISTINCT t, g FROM c ORDER BY g, t LIMIT 700" ) ( "SELECT DISTINCT t, count(*) FROM c GROUP BY t, g" ) ( "SELECT t, max(u), min(v) FROM c GROUP BY t" )
    ( "SELECT max(t), z FROM c GROUP BY g, t" ) ( "SELECT t FROM c ORDER BY t DESC LIMIT 900 OFFSET 30" ) ( "SELECT q.t, q.n FROM (SELECT DISTINCT t, g AS n FROM c) q" )
    let sql:str in crowd let f:DbvFile in f sql taken-alike f dbv_close end end
end

test-each "damaged files: an error, no crash" ( 1 ) ( 2 ) ( 3 )
    let seed in
        shelf dbv_close
        _sqt_rng seed xs64_init drop
        "shelf.db" scratch-path file_read 0 assert= let file:str in
            60 for
                file str_copy let hurt:str in
                    1 5 below shl for
                        2 below if hurt.len below else hurt.len 4096 / below 4096 * 100 below + end hurt.ptr +
                        4 below match [0] => 0 [1] => 255 [2] => 128 [_] => 256 below end u8!
                    end
                    "hurt.db" scratch-path hurt file_write 0 assert=
                    hurt str_free
                end
                try
                    "hurt.db" scratch-path dbv_open let f:DbvFile in
                        "SELECT * FROM book ORDER BY title|SELECT a.name, count(*) FROM author a JOIN book b ON b.author = a.id GROUP BY 1|SELECT * FROM tag WHERE tag = 'sf'|SELECT name, sql FROM sqlite_schema|SELECT * FROM book WHERE id > 1|SELECT a.*, b.* FROM author a, book b, tag t WHERE t.book = b.id" '|' split_char let l in
                            l strlist_len for i in f l i strlist_get 2 below answer str_free end
                            l strlist_free
                        end
                        f dbv_close
                    end
                catch err_free end
            end
            file str_free
        end
    end
end

# ---------------------------------------------------------------------------
#  The answer as a text, and Tab
# ---------------------------------------------------------------------------

# What sq_select_write makes of the answer.
[*, sql:str | form:SqSelectForm] -> [*, addr:ptr | len:int]
word written
    let sql:str form:SqSelectForm in
        shelf let f:DbvFile in
            f.db@ sql sq_select let q:SqSelect in
                "out.txt" scratch-path O_RDWR O_CREAT bor O_TRUNC bor 420 open_file 0 assert= let fd:Fd in
                    q fd form sq_select_write 0 assert=
                    fd syscall.close drop
                end
                q sq_select_free
            end
            f dbv_close
        end
        "out.txt" scratch-path file_read 0 assert=
    end
end

test "columns, CSV and JSON"
    "SELECT id, title, price, x'01ff' AS b FROM book" let sql:str in
        sql SqSelectForm.table written "id  title               price  b
--  ------------------  -----  ---------------
 1  Solaris              12.5  x'01ff' 2 bytes
 2  Flights              20.0  x'01ff' 2 bytes
 3  Fiasko, \"the\" last   NULL  x'01ff' 2 bytes
" assert-str=
        sql SqSelectForm.csv written "id,title,price,b
1,Solaris,12.5,x'01ff'
2,Flights,20.0,x'01ff'
3,\"Fiasko, \"\"the\"\" last\",,x'01ff'
" assert-str=
        sql SqSelectForm.json written "[{\"id\":1,\"title\":\"Solaris\",\"price\":12.5,\"b\":\"x'01ff'\"},
{\"id\":2,\"title\":\"Flights\",\"price\":20.0,\"b\":\"x'01ff'\"},
{\"id\":3,\"title\":\"Fiasko, \\\"the\\\" last\",\"price\":null,\"b\":\"x'01ff'\"}]
" assert-str=
    end
    # (numbers are read again as the same; '' is not NULL)
    "SELECT 0.1 + 0.2 a, 3.0 b, '' c, NULL d, 'ż' e" SqSelectForm.csv written "a,b,c,d,e\n0.30000000000000004,3.0,\"\",,ż\n" assert-str=
    "SELECT 1 a WHERE 0" SqSelectForm.table written "a\n-\n" assert-str=
    "SELECT 1 a WHERE 0" SqSelectForm.csv written "a\n" assert-str=
    "SELECT 1 a WHERE 0" SqSelectForm.json written "[]\n" assert-str=
    # nothing of the file reaches the terminal as a control character
    "SELECT 'a' || replace('_', '_', '\e') || 'b' AS \"x\ey\"" SqSelectForm.table written "x·y\n---\na·b\n" assert-str=
end

test "an answer longer than the first rows"
    "n.db" 5000 numbers
    "n.db" scratch-path dbv_open let f:DbvFile in
        f.db@ "SELECT a, b * 2 AS twice FROM t" sq_select let q:SqSelect in
            1 q.hold!
            "long.txt" scratch-path O_RDWR O_CREAT bor O_TRUNC bor 420 open_file 0 assert= let fd:Fd in q fd SqSelectForm.csv sq_select_write 0 assert= fd syscall.close drop end
            q sq_select_free
        end
        f dbv_close
    end
    "long.txt" scratch-path file_read 0 assert= let s:str in
        s '\n' split_char let l in
            l strlist_len 5002 assert=
            l 1234 strlist_get "1234,2468" assert-str=
            l 5000 strlist_get "5000,10000" assert-str=
        end
    end
end

test-each "what Tab offers"
    ( "SELECT na^" "7: name" )
    ( "SELECT ti^ FROM book" "7: title" )
    ( "SELECT nu^" "7: NULL NULLS nullif(" )
    ( "SELECT b.^ FROM author a JOIN book AS b" "9: id title author price cover" )
    ( "SELECT * FROM ^" "14: author book tag \"order\"" )
    ( "SELECT * FROM ta^" "14: tag" )
    ( "SELECT \"a^" "7: author \"a b\"" )
    ( "SELECT 'a^" "8:" )
    ( "SELECT 'x' || pri^ FROM book" "14: price" )
    ( "SELECT o.^ FROM \"order\" o" "9: \"from\" \"a b\"" )
    ( "sel^" "0: SELECT" )
    ( "SELECT * FROM book WH^ERE" "19: WHERE WHEN" )
    ( "^" "0: id name born title author price cover book tag \"from\" \"a b\" \"order\"" )
    let text:str want:str in
        shelf let f:DbvFile in
            text '^' str_cut drop let head:str tail:str in
                f head tail str_cat head.len sq_select_complete let list from in
                    from int>s ":" str_cat let got:str in
                        list strlist_len for i in got " " str_cat list i strlist_get str_cat got! end
                        got want assert-str=
                    end
                    list sq_select_offers_free
                end
            end
            f dbv_close
        end
    end
end
