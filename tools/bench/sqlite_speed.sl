# The cases of tools/bench/c/sqlite_speed.c with stdlib/sqlite/sqlite.sl and
# sqlite/write.sl, for tools/bench/bench_sqlite.sl:  PROGRAM CASE DIRECTORY  does
# the case and prints
#
#     processor-us wall-us check
#
# (check: a number made of what was read or written, the same as the C
# program's, which also makes the files).  The two are to be kept the same.

import stdlib.sl
import str.sl
import strbuf.sl
import float.sl
import fs.sl
import core/linux.sl
import process.sl
import time.sl
import sqlite/write.sl
import sqlite/select.sl

const ROWS 200000
const MANY 1000000

global check
global seed
global start-cpu
global start-wall
global spent-cpu
global spent-wall

[* | n:int] -> [* | int]
word below
    let n in
        seed @ 6364136223846793005 * 1442695040888963407 + let s in
            seed s !
            s 33 shr n %
        end
    end
end
wrapping

# The processor time, the program's and the kernel's for it.
[*] -> [* | us:int]
word cpu-us
    144 halloc let r in
        0 r syscall.getrusage drop
        r @ r 16 + @ + 1000000 * r 8 + @ + r 24 + @ +
        r hfree
    end
end

[*] -> [*]
word begin-time start-cpu cpu-us ! start-wall monotonic_ns ! end
[*] -> [*]
word end-time spent-cpu cpu-us start-cpu @ - ! spent-wall monotonic_ns start-wall @ - ! end

[* | int] -> [*]
word count-up check @ + check swap ! end

[* | name:str] -> [* | path:str]
word in-dir 2 arg 2swap path_join end

[* | name:str] -> [* | db:Sqlite]
word open-file
    in-dir let p:str in p sq_open p str_free end
    dup 67108864 Sqlite.cache!
end

[*] -> [* | db:Sqlite]
word fresh
    "l2_w.db" in-dir let p:str in p unlink ignore p sq_create p str_free end
    dup 67108864 Sqlite.cache!
end

[* | name:str] -> [* | db:Sqlite]
word copy-of
    in-dir "l2_w.db" in-dir let from_:str to_:str in
        from_ to_ copy_file 0 < if "cannot copy" eputs 1 exit end
        to_ sq_open_write from_ str_free to_ str_free
    end
    dup 67108864 Sqlite.cache!
end

# A new string: `name N of all`.
[* | i:int] -> [*, s:ptr | s_len:int]
word text-of
    let i in 32 strbuf_new "name " strbuf_append i 7919 * 1000003 % strbuf_append_int " of all" strbuf_append strbuf_detach end
end

# ---- Queries --------------------------------------------------------------------

[* | name:str] -> [* | sql:str]
word query-of
    match
        ["q-count"] => "SELECT count(*) FROM b"
        ["q-sums"] => "SELECT sum(a), avg(w), max(w) FROM b"
        ["q-where"] => "SELECT count(*) FROM b WHERE a * 2 > 1000 AND name LIKE '%99'"
        ["q-distinct"] => "SELECT DISTINCT a FROM b ORDER BY 1"
        ["q-join"] => "SELECT count(*), sum(b.w) FROM b JOIN s ON b.a = s.id"
        ["q-join-range"] => "SELECT count(*), sum(r.w) FROM p JOIN r ON r.p = p.id WHERE p.g BETWEEN 5000 AND 15000"
        ["q-join-few"] => "SELECT count(*), sum(r.w) FROM p JOIN r ON r.p = p.id WHERE p.g BETWEEN 100 AND 1100"
        ["q-join-rowid"] => "SELECT count(*), sum(r.w), max(p.g) FROM r JOIN p ON p.id = r.p"
        ["q-join-index"] => "SELECT count(*), sum(r.id) FROM p JOIN r ON r.p = p.id"
        ["q-join-left"] => "SELECT count(*), sum(r.w) FROM p LEFT JOIN r ON r.p = p.g WHERE p.id < 20000"
        ["q-join-three"] => "SELECT count(*), sum(r.w) FROM s JOIN p ON p.g = s.id JOIN r ON r.p = p.id"
        ["q-count-distinct"] => "SELECT count(DISTINCT a) FROM b"
        ["q-count-distinct-any"] => "SELECT count(DISTINCT w), count(DISTINCT name) FROM b"
        ["q-order"] => "SELECT id, a FROM b ORDER BY a, id"
        ["q-sort"] => "SELECT id, w FROM b ORDER BY w, id"
        ["q-all"] => "SELECT * FROM b"
        ["q-group"] => "SELECT name, count(*) FROM b GROUP BY name"
        ["q-group-int"] => "SELECT a, count(*) FROM b GROUP BY a ORDER BY 2 DESC, 1 LIMIT 3"
        ["q-group-first"] => "SELECT a, sum(w) FROM b GROUP BY a LIMIT 50"
        ["q-range"] => "SELECT sum(w) FROM b WHERE a BETWEEN 100 AND 200"
        [_] => ""
    end
end

# A SELECT, and each value of its answer.
[* | sql:str] -> [*]
word ask
    "query.db" in-dir let sql:str path:str in
        path dbv_open let f:DbvFile in
            f.db@ 67108864 Sqlite.cache!
            begin-time
            f.db@ sql sq_select let q:SqSelect in
                q DBV_ALL sq_select_step drop
                q sq_select_rows for i in
                    q.width@ for k in
                        q i k sq_select_value let v:SqValue in
                            v.kind@ match
                                [SqKind.int] => v.v@
                                [SqKind.real] => v.v@ as float float>int
                                [SqKind.null] => 0
                                [_] => v.n@
                            end count-up
                        end
                    end
                end
                q sq_select_free
            end
            end-time
            f dbv_close path str_free
        end
    end
end

# ---- Reading --------------------------------------------------------------------

[* | db:Sqlite] -> [*]
word scan-all
    let db:Sqlite in
        begin-time
        db "t" sq_rows let c:SqRows in
            while c sq_next do
                c 0 sq_int c 1 sq_int + c 2 sq_text nip + c 3 sq_real float>int + c 4 sq_text nip + c 5 sq_int +
                c 6 sq_text nip + c 7 sq_int + c 8 sq_text nip + c 9 sq_real float>int + count-up
            end
            c sq_rows_free
        end
        end-time
        db sq_close
    end
end

[* | db:Sqlite] -> [*]
word find-rowid
    let db:Sqlite in
        begin-time
        db sq_hold
        db "t" sq_rows let c:SqRows in
            ROWS for c ROWS below 1 + sq_find drop c 1 sq_int count-up end
            c sq_rows_free
        end
        db sq_release
        end-time
        db sq_close
    end
end

[* | db:Sqlite] -> [*]
word find-int
    let db:Sqlite in
        begin-time
        db sq_hold
        ROWS for db "ta" ROWS below 7919 * 1000003 % sq_where_int sq-each e:int in e count-up end end
        db sq_release
        end-time
        db sq_close
    end
end

[* | db:Sqlite] -> [*]
word find-text
    let db:Sqlite in
        begin-time
        db sq_hold
        ROWS for
            ROWS below text-of let s:str in
                db "tb" s sq_where_text sq-each e:int in e count-up end
                s str_free
            end
        end
        db sq_release
        end-time
        db sq_close
    end
end

[* | db:Sqlite] -> [*]
word range
    let db:Sqlite in
        begin-time
        db sq_hold
        sq_values_new sq_values_new let low high in
            2000 for
                990000 below let a in low sq_values_clear low a sq_add_int high sq_values_clear high a 500 + sq_add_int end
                db "ta" sq_rows_by low sq_from high sq_to sq-each e:int in e count-up end
            end
            low sq_values_free high sq_values_free
        end
        db sq_release
        end-time
        db sq_close
    end
end

# ---- Writing --------------------------------------------------------------------

[*, db:Sqlite | i:int] -> [*]
word insert-row
    let db:Sqlite i in
        i text-of let s:str in
            db "w" sq-insert a:int b:str c:float in i 7919 * 1000003 % s i int>float 0.5 f* end drop
            s str_free
        end
        i count-up
    end
end

const TABLE_W "CREATE TABLE w(id INTEGER PRIMARY KEY, a INT, b TEXT, c REAL)"

[*, indexes:int, n:int | random:bool] -> [*]
word insert
    let indexes n random in
        fresh let db:Sqlite in
            begin-time
            db sq-transaction
                db indexes 0 < if TABLE_W "PRIMARY KEY" "PRIMARY KEY AUTOINCREMENT" replace else TABLE_W end sq_define drop
                indexes 0 > if db "CREATE INDEX wa ON w(a)" sq_define drop end
                indexes 1 > if db "CREATE INDEX wb ON w(b)" sq_define drop db "CREATE INDEX wc ON w(c)" sq_define drop end
                random if
                    n for i in
                        i text-of let s:str in
                            db "w" sq-insert id:int a:int b:str c:float in i 7919 * 1000003 % dup s i int>float 0.5 f* end drop
                            s str_free
                        end
                        i count-up
                    end
                else n for i in db i insert-row end end
            end
            end-time
            db sq_close
        end
    end
end

# (full: as many waits for the disk as SQLite's FULL)
[* | full:bool] -> [*]
word insert-each
    fresh let full db:Sqlite in
        full if db sq_full_sync end
        db TABLE_W sq_define drop
        begin-time 100 for i in db i insert-row end end-time
        db sq_close
    end
end

[*] -> [*]
word insert-long
    fresh 20000 strbuf_new let db:Sqlite sb in
        20000 for sb 'x' strbuf_append_char drop end
        begin-time
        db sq-transaction
            db "CREATE TABLE l(id INTEGER PRIMARY KEY, x TEXT)" sq_define drop
            2000 for i in db "l" sq-insert x:str in sb strbuf_str end drop i count-up end
        end
        end-time
        db sq_close sb strbuf_free
    end
end

[*, db:Sqlite | sql:str] -> [*]
word index-on let db:Sqlite sql:str in begin-time db sql sq_define drop end-time db sq_close end end

word main
    seed 1 !
    1 arg match
        ["open"] =>
            begin-time
            1000 for
                "read.db" open-file let db:Sqlite in
                    db "t" sq_rows let c:SqRows in c sq_next drop c 2 sq_text nip count-up c sq_rows_free end
                    db sq_close
                end
            end
            end-time
        ["scan-int"] => "read.db" open-file let db:Sqlite in begin-time db "t" sq_rows sq-each a:int in a count-up end end-time db sq_close end
        ["scan-text"] => "read.db" open-file let db:Sqlite in begin-time db "t" sq_rows sq-each b:str in b.ptr u8@ b.len + count-up end end-time db sq_close end
        ["scan-all"] => "read.db" open-file scan-all
        ["scan-last"] => "read.db" open-file let db:Sqlite in begin-time db "t" sq_rows sq-each i:float in i float>int count-up end end-time db sq_close end
        ["scan-million"] => "many.db" open-file let db:Sqlite in begin-time db "m" sq_rows sq-each age:int in age count-up end end-time db sq_close end
        ["scan-long"] => "long.db" open-file let db:Sqlite in begin-time db "l" sq_rows sq-each x:str in x.ptr u8@ x.len + count-up end end-time db sq_close end
        ["order"] => "read.db" open-file let db:Sqlite in begin-time db "ta" sq_rows_by sq-each b:str in b.ptr u8@ b.len + count-up end end-time db sq_close end
        ["find-rowid"] => "read.db" open-file find-rowid
        ["find-int"] => "read.db" open-file find-int
        ["find-text"] => "read.db" open-file find-text
        ["range"] => "read.db" open-file range
        ["count"] =>
            "many.db" open-file let db:Sqlite in
                begin-time db "m" sq_rows let c in 20 for c sq_count count-up end c sq_rows_free end end-time
                db sq_close
            end
        ["insert-each"] => 1 insert-each
        ["insert-each-extra"] => 0 insert-each
        ["insert"] => 0 ROWS 0 insert
        ["insert-auto"] => -1 ROWS 0 insert
        ["insert-1-index"] => 1 ROWS 0 insert
        ["insert-3-indexes"] => 3 ROWS 0 insert
        ["insert-random"] => 0 ROWS 1 insert
        ["insert-million"] => 0 MANY 0 insert
        ["insert-long"] => insert-long
        ["update"] =>
            "read.db" copy-of let db:Sqlite in
                begin-time
                db sq-transaction 100000 for i in db "t" ROWS below 1 + sq-update e:int in i end drop i count-up end end
                end-time db sq_close
            end
        ["update-index"] =>
            "read.db" copy-of let db:Sqlite in
                begin-time
                db sq-transaction 100000 for i in 1000000 below let a in db "t" ROWS below 1 + sq-update a:int in a end drop end i count-up end end
                end-time db sq_close
            end
        ["delete"] =>
            "read.db" copy-of let db:Sqlite in
                begin-time
                db sq-transaction 100000 for i in db "t" ROWS below 1 + sq_delete drop i count-up end end
                end-time db sq_close
            end
        ["index-int"] => "read.db" copy-of "CREATE INDEX n1 ON t(g)" index-on
        ["index-real"] => "read.db" copy-of "CREATE INDEX n1 ON t(i)" index-on
        ["index-text"] => "read.db" copy-of "CREATE INDEX n1 ON t(b, a)" index-on
        ["index-mixed"] => "read.db" copy-of "CREATE INDEX n1 ON t(d)" index-on
        ["index-unique"] => "read.db" copy-of "CREATE UNIQUE INDEX n1 ON t(b COLLATE NOCASE)" index-on
        ["index-million"] => "many.db" copy-of "CREATE INDEX n1 ON m(name)" index-on
        [_] => 1 arg query-of let sql:str in sql.len if sql ask else "no such case" eputs 1 exit end end
    end
    spent-cpu @ puti " " write_buf spent-wall @ 1000 / puti " " write_buf check @ puti cr
    0
end
