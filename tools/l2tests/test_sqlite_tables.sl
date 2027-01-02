# sqlite/tables.sl: tables made from structs, what tables_ready does to a file that has older
# ones, queries of each kind, and every error a wrong table or query is while compiling,
# at its place.
#
#   tools/l2tests/run.sh tools/l2tests/test_sqlite_tables.sl

import ./support.sl
import ./sqlite_support.sl
import sqlite/tables.sl

type UserId int
type RepoId int
enum Vis open closed end

struct User
    field id UserId
    field name str
end

struct Repo
    field id RepoId
    field owner UserId
    field name str
    field vis Vis
    field stars
    field score float
    field parent RepoId
    field about str
    field hidden bool
    field small i16
end

struct Star
    field user UserId
    field repo RepoId
    field at i64
end

# (fields called as words of L2)
struct Found
    field word str
    field match int
    field at i64
end

struct Setting
    field name str
    field value str
end

table users of User
    unique name
    nocase name
end

table repos of Repo
    key id
    unique owner name       # a comment
    index stars desc name
    null parent about
    references users owner
    references repos parent
end

table stars of Star
    key user repo
    references users user
    references repos repo
end

table finds of Found
    key word match
end

table settings of Setting
    key name
end

# What a query gives need not be a table's row.
struct Line
    field name str
    field owner_name str
    field n
    field share float
end

query repos-of(owner:UserId) -> List(Repo)
    SELECT * FROM repos WHERE owner = {owner} ORDER BY name
end

query repo-lines(least:int, part:str) -> List(Line)
    SELECT r.name, u.name AS owner_name, count(s.user) AS n, r.stars / 2.0 AS share
    FROM repos r JOIN users u ON u.id = r.owner LEFT JOIN stars s ON s.repo = r.id
    WHERE r.stars >= {least 1 +} AND r.name LIKE {"%" part str_cat "%" str_cat}
    GROUP BY r.id ORDER BY r.name
end

query both -> List(Pair)
    SELECT u.*, r.stars AS n FROM users u, repos r WHERE r.owner = u.id ORDER BY r.id
end
struct Pair
    field name str
    field n
    field id UserId
end

query user-named(name:str) -> User
    SELECT * FROM users WHERE name = {name}
end
query repo-count -> int
    SELECT count(*) FROM repos
end
query name-of(id:UserId) -> str
    SELECT name FROM users WHERE id = {id}
end
query mean(owner:UserId) -> float
    SELECT avg(score) FROM repos WHERE owner = {owner}
end
query vis-of(id:RepoId) -> Vis
    SELECT vis FROM repos WHERE id = {id}
end
query repo-ids -> List(RepoId)
    SELECT id FROM repos ORDER BY id DESC
end
query idle(least:int) -> List(User)
    SELECT * FROM users u WHERE NOT EXISTS (SELECT * FROM repos WHERE owner = u.id AND stars >= {least}) ORDER BY id
end
query best(who:str) -> List(Repo)
    SELECT * FROM repos r WHERE owner IN (SELECT id FROM users WHERE name = {who})
        AND stars = (SELECT max(stars) FROM repos WHERE owner = r.owner)
end
# (a SELECT in FROM, with a name and without one)
query busy(least:int) -> List(Busy)
    SELECT *, 7 AS seven FROM (SELECT u.name AS name, count(*) AS n FROM users u JOIN repos r ON r.owner = u.id GROUP BY u.id) WHERE n >= {least} ORDER BY name
end
query busiest -> int
    SELECT max(c.n) FROM (SELECT count(*) AS n FROM repos GROUP BY owner) AS c
end
struct Busy
    field name str
    field n int
    field seven int
end

query braces -> str
    SELECT '{ {{name} "q" \ -- ''x' FROM users LIMIT 1
end

query starred(id:RepoId, by:int)
    UPDATE repos SET stars = stars + {by}, name = upper(name) || ',' || {"x"} WHERE id = {id}
end
query set-parent(id:RepoId, parent:RepoId, about:str) -> int
    UPDATE repos SET parent = {parent}, about = {about} WHERE id = {id}
end
query touch-all(at:int) -> int
    update "stars" set at = {at}
end
query forget(owner:UserId) -> int
    DELETE FROM repos WHERE owner = {owner}
end
query unstar(user:UserId) -> int
    DELETE FROM stars WHERE user = {user}
end

[* | name:str] -> [* | db:Sqlite]
word fresh scratch-path let path:str in path unlink ignore path sq_create end end

[* | name:str] -> [* | u:User]
word user users.new let name:str u:User in name u.name! u end end

[*, owner:UserId | name:str] -> [* | r:Repo]
word repo repos.new let owner:UserId name:str r:Repo in owner r.owner! name r.name! r end end

test "rows: added, read, changed, deleted"
    "tables.db" fresh let db:Sqlite in
        defer db sq_close end
        db tables_ready
        arena-scope
            "Ann" user "Bob" user let ann:User bob:User in
                db ann users.add as int 1 assert=  ann.id@ as int 1 assert=
                db bob users.add as int 2 assert=
                bob.id@ "l2" repo let r:Repo in
                    Vis.closed r.vis!  7 r.stars!  1.5 r.score!  1 as bool r.hidden!  -3 r.small!
                    db r repos.add as int 1 assert=
                    db r.id@ repos.get let g:Repo in
                        g.name@ "l2" assert-str=  g.owner@ as int 2 assert=  g.vis@ Vis.closed assert=
                        g.stars@ 7 assert=  g.score@ 1.5 f== assert-true  g.hidden@ assert-true  g.small@ -3 assert=
                        g.parent@ as int 0 assert=  g.about@ "" assert-str=
                        8 g.stars!  "x'y\"z" g.about!
                        db g repos.save assert-true
                    end
                    db r.id@ repos.get let g:Repo in g.stars@ 8 assert=  g.about@ "x'y\"z" assert-str= end
                    db 77 as RepoId repos.get as int 0 assert=
                    77 as RepoId r.id!  db r repos.save 0 assert=
                    # an id of its own
                    "seventy-seven" r.name!  db r repos.add as int 77 assert=
                    db 77 as RepoId repos.delete assert-true  db 77 as RepoId repos.delete 0 assert=
                    # an id is never given twice
                    0 as RepoId r.id!  "next" r.name!  db r repos.add as int 78 assert=
                end
            end
        end
        db.path@ db-problems "" assert-str=
    end
end

test "a key of two fields, and one that is a text"
    "keys.db" fresh let db:Sqlite in
        defer db sq_close end
        db tables_ready
        arena-scope
            db "Ann" user users.add let ann in
                db ann "l2" repo repos.add let l2 in
                    stars.new let s:Star in
                        ann s.user!  l2 s.repo!  5 s.at!  db s stars.add
                        db ann l2 stars.get let g:Star in g.at@ 5 assert=  6 g.at!  db g stars.save assert-true end
                        db ann l2 stars.get let g:Star in g.at@ 6 assert= end
                        db ann 9 as RepoId stars.get as int 0 assert=
                        db 12 touch-all 1 assert=
                        db ann l2 stars.get let g:Star in g.at@ 12 assert= end
                        db ann unstar 1 assert=  db ann unstar 0 assert=
                        db s stars.add  db ann l2 stars.delete assert-true  db ann l2 stars.delete 0 assert=
                    end
                end
            end
            finds.new let f:Found in
                "x" f.word!  3 f.match!  5 f.at!  db f finds.add
                db "x" 3 finds.get let g:Found in g.at@ 5 assert= end
                6 f.at!  db f finds.save assert-true
                db "x" 4 finds.delete 0 assert=  db "x" 3 finds.delete assert-true
            end
            settings.new let s:Setting in
                "color" s.name!  "black" s.value!  db s settings.add
                db "color" settings.get let g:Setting in g.value@ "black" assert-str= end
                db "colour" settings.get as int 0 assert=
                "white" s.value!  db s settings.save assert-true
                db "color" settings.get let g:Setting in g.value@ "white" assert-str= end
                db "color" settings.delete assert-true
            end
        end
    end
end

[* | db:Sqlite] -> [*, ann:UserId | bob:UserId]
word filled
    let db:Sqlite in
        db tables_ready
        db "Ann" user users.add db "Bob" user users.add let ann bob in
            ann "lpm" repo let r:Repo in 3 r.stars!  2.0 r.score!  db r repos.add drop end
            ann "l2" repo let r:Repo in 9 r.stars!  1.0 r.score!  Vis.closed r.vis!  db r repos.add drop end
            bob "dots" repo let r:Repo in db r repos.add drop end
            ann bob
        end
    end
end

test "queries: lists, a row, single values"
    "queries.db" fresh let db:Sqlite in
        defer db sq_close end
        arena-scope
            db filled let ann bob in
                db ann repos-of let l:List(Repo) in
                    l da_len 2 assert=
                    l 0 da_get let r:Repo in r.name@ "l2" assert-str=  r.stars@ 9 assert=  r.vis@ Vis.closed assert= end
                    l 1 da_get let r:Repo in r.name@ "lpm" assert-str=  r.owner@ ann assert= end
                end
                db 99 as UserId repos-of da_len 0 assert=
                stars.new let s:Star in bob s.user!  1 as RepoId s.repo!  db s stars.add end
                db 2 "l" repo-lines let l:List(Line) in
                    l da_len 2 assert=
                    l 0 da_get let r:Line in r.name@ "l2" assert-str=  r.owner_name@ "Ann" assert-str=  r.n@ 0 assert=  r.share@ 4.5 f== assert-true end
                    l 1 da_get let r:Line in r.name@ "lpm" assert-str=  r.n@ 1 assert= end
                end
                db both let l:List(Pair) in l da_len 3 assert=  l 0 da_get let p:Pair in p.name@ "Ann" assert-str=  p.n@ 3 assert=  p.id@ ann assert= end end
                db "aNN" user-named let u:User in u.id@ ann assert=  u.name@ "Ann" assert-str= end
                db "x' OR '1'='1" user-named as int 0 assert=
                db repo-count 3 assert=
                db bob name-of "Bob" assert-str=  db 9 as UserId name-of "" assert-str=
                db ann mean 1.5 f== assert-true  db 9 as UserId mean 0.0 f== assert-true
                db 2 as RepoId vis-of Vis.closed assert=
                db repo-ids let l:List(RepoId) in l da_len 3 assert=  l 0 da_get as int 3 assert= end
                db 3 idle let l:List(User) in l da_len 1 assert=  l 0 da_get let u:User in u.id@ bob assert= end end
                db 4 idle da_len 1 assert=  db 0 idle da_len 0 assert=  db 10 idle da_len 2 assert=
                db "Ann" best let l:List(Repo) in l da_len 1 assert=  l 0 da_get let r:Repo in r.name@ "l2" assert-str= end end
                db braces "{ {name} \"q\" \\ -- 'x" assert-str=
            end
        end
    end
end

# ( ? twice: once in what a name stands for )
query near(by:int) -> List(int)
    SELECT stars + {by} AS n FROM repos WHERE n > {by} ORDER BY n
end
struct Said field w str end
query as-given(what:str) -> List(Said)
    SELECT {what} AS w FROM repos WHERE w <> 'none' ORDER BY w
end

# What the queries answer, as one text.
[*, db:Sqlite | least:int] -> [* | own s:str]
word answers
    256 strbuf_new let db:Sqlite least sb in
        "Ann" "Bob" "nobody" 3 for let who:str in
            db who user-named let u:User in sb u if u.name@ else "-" end strbuf_append ' ' strbuf_append_char drop end
            db who best foreach let r:Repo in sb r.name@ strbuf_append ',' strbuf_append_char drop end end
        end end
        db least idle foreach let u:User in sb u.name@ strbuf_append '/' strbuf_append_char drop end end
        db least "l" repo-lines foreach let r:Line in sb r.name@ strbuf_append r.n@ strbuf_append_int ';' strbuf_append_char drop end end
        db least near foreach let n in sb n strbuf_append_int '+' strbuf_append_char drop end end
        db 1 as UserId repos-of foreach let r:Repo in sb r.name@ strbuf_append '.' strbuf_append_char drop end end
        db 1 as UserId mean float>int let n in sb n strbuf_append_int drop end
        sb strbuf_detach
    end
end

# A file that is opened anew has no statement that it knows.
[*, db:Sqlite | least:int] -> [*]
word same-anew
    let db:Sqlite least in
        db least answers db.path@ sq_open let known:str new:Sqlite in
            defer known str_free new sq_close end
            new least answers let first:str in known first assert-str= first str_free end
        end
    end
end

test "a SELECT in FROM: its columns go into a struct, its number is one"
    "inner.db" fresh let db:Sqlite in
        defer db sq_close end
        db tables_ready
        arena-scope
            db "Bob" user users.add db "Ann" user users.add db "Eve" user users.add let bob ann eve in
                db bob "l2" repo repos.add drop  db bob "x" repo repos.add drop  db ann "y" repo repos.add drop
                db 1 busy let l:List(Busy) in
                    l da_len 2 assert=
                    l 0 da_get let b:Busy in b.name@ "Ann" assert-str=  b.n@ 1 assert=  b.seven@ 7 assert= end
                    l 1 da_get let b:Busy in b.name@ "Bob" assert-str=  b.n@ 2 assert=  b.seven@ 7 assert= end
                end
                db 2 busy da_len 1 assert=  db 3 busy da_len 0 assert=
                db busiest 2 assert=
            end
        end
    end
end

test "a query that is asked again"
    "again.db" fresh let db:Sqlite in
        defer db sq_close end
        arena-scope
            db filled let ann bob in
                3 for 12 for i in db i same-anew end end
                # other rows, more of them, none
                40 for i in
                    ann i "lib%d" sprintf let name:str in name repo let r:Repo in i 7 % r.stars! i int>float r.score! db r repos.add drop end name str_free end
                    i 10 % 0 == if db i 5 % same-anew end
                end
                db 5 same-anew
                db 1 as RepoId 4 starred  db 3 same-anew
                db ann forget drop  db 3 same-anew  db 0 same-anew
                # (a text of another length, and none)
                db "abc" as-given let l:List(Said) in l da_len 1 assert=  l 0 da_get Said.w@ "abc" assert-str= end
                db "none" as-given da_len 0 assert=
                db "a longer one than before" as-given let l:List(Said) in l 0 da_get Said.w@ "a longer one than before" assert-str= end
            end
        end
    end
end

test "a query that is asked again when the tables are others"
    require-sqlite3
    "again2.db" fresh let db:Sqlite in
        defer db sq_close end
        arena-scope
            db filled let ann bob in
                db 2 same-anew
                db.path@ "alter table users add column more text; create index often on repos(stars); insert into users(id, name) values (77, 'Cy');" sqlite3 str_free
                db "Cy" user-named let u:User in u.name@ "Cy" assert-str= u.id@ as int 77 assert= end
                db 2 same-anew
                db.path@ "drop index often; delete from repos;" sqlite3 str_free
                db repo-count 0 assert=  db 2 same-anew
            end
        end
    end
end

test "UPDATE and DELETE"
    "changes.db" fresh let db:Sqlite in
        defer db sq_close end
        arena-scope
            db filled let ann bob in
                db 1 as RepoId 5 starred
                db 1 as RepoId repos.get let r:Repo in r.stars@ 8 assert=  r.name@ "LPM,x" assert-str=  r.owner@ ann assert= end
                db 2 as RepoId repos.get let r:Repo in r.stars@ 9 assert= end
                db 2 as RepoId 1 as RepoId "a fork" set-parent 1 assert=
                db 2 as RepoId repos.get let r:Repo in r.parent@ as int 1 assert=  r.about@ "a fork" assert-str= end
                # nothing is NULL, which names no row
                db 2 as RepoId 0 as RepoId "" set-parent 1 assert=
                db "SELECT count(*) FROM repos WHERE parent IS NULL AND about IS NULL" sq_select let q:SqSelect in
                    q SQ_SELECT_ALL sq_select_step drop  q 0 0 sq_select_int 3 assert=  q sq_select_free
                end
                # what another row names stays: all or nothing goes
                db 2 as RepoId 1 as RepoId "" set-parent drop
                -1 let failed in
                    db sq_begin  db bob forget 1 assert=  db sq_rollback
                    db repo-count 3 assert=
                    try db 1 as RepoId repos.delete drop catch err_code failed! end
                    failed SQ_CONSTRAINT assert=
                end
                db sq_changing? 0 assert=
                db ann forget 2 assert=  db repo-count 1 assert=
            end
        end
        db.path@ db-problems "" assert-str=
    end
end

test "two of the same where only one can be"
    "unique.db" fresh let db:Sqlite in
        defer db sq_close end
        arena-scope
            db filled let ann bob in
                0 let failed in
                    try db ann "l2" repo repos.add drop catch err_code failed! end
                    failed SQ_CONSTRAINT assert=
                    db bob "l2" repo repos.add drop
                    0 failed!  try db "ANN" user users.add drop catch err_code failed! end
                    failed SQ_CONSTRAINT assert=
                    0 failed!  try db 50 as UserId "l3" repo repos.add drop catch err_code failed! end
                    failed SQ_CONSTRAINT assert=
                end
            end
        end
        db sq_changing? 0 assert=
    end
end

test "rows need an arena-scope, a number does not"
    "arena.db" fresh let db:Sqlite in
        defer db sq_close end
        db tables_ready
        db repo-count 0 assert=
        try db 1 as UserId repos-of drop 0 catch err_msg "arena-scope" contains? end assert-true
    end
end

# ---------------------------------------------------------------------------
#  A file from before
# ---------------------------------------------------------------------------

test "tables_ready adds what an older file does not have"
    "older.db" fresh let db:Sqlite in
        defer db sq_close end
        # (its columns in another order, and one the program does not know)
        db "CREATE TABLE users(old TEXT DEFAULT 'was', name TEXT NOT NULL COLLATE NOCASE DEFAULT '', id INTEGER PRIMARY KEY)" sq_define drop
        db "CREATE TABLE repos(id INTEGER PRIMARY KEY, name TEXT NOT NULL DEFAULT '', owner INTEGER NOT NULL DEFAULT 0)" sq_define drop
        db "users" sq-insert name:str in "Ann" end drop
        db "repos" sq-insert name:str owner:int in "l2" 1 end drop
        db tables_ready
        arena-scope
            db 1 as RepoId repos.get let r:Repo in
                r.name@ "l2" assert-str=  r.owner@ as int 1 assert=  r.stars@ 0 assert=  r.about@ "" assert-str=  r.parent@ as int 0 assert=
                4 r.stars!  db r repos.save assert-true
            end
            db "ann" user-named let u:User in "Anna" u.name!  db u users.save assert-true end
            db "Bob" user users.add as int 2 assert=
            db "SELECT old, name FROM users ORDER BY id" sq_select let q:SqSelect in
                q SQ_SELECT_ALL sq_select_step drop
                q 0 0 sq_select_text "was" assert-str=  q 0 1 sq_select_text "Anna" assert-str=
                q 1 0 sq_select_text "was" assert-str=  q 1 1 sq_select_text "Bob" assert-str=
                q sq_select_free
            end
            db 1 as UserId repos-of 0 da_get let r:Repo in r.stars@ 4 assert= end
        end
        db "repos_owner_name_unique" sq_index as int assert-true
        # again: nothing to do, and nothing written
        db.change@ let before in db tables_ready db.change@ before assert= end
        db.path@ db-problems "" assert-str=
        sqlite3? if db.path@ "pragma integrity_check; pragma foreign_key_check;" sqlite3 "ok\n" assert-str= end
    end
end

test "tables_ready refuses a column of another type, and changes nothing"
    "other.db" fresh let db:Sqlite in
        defer db sq_close end
        db "CREATE TABLE repos(id INTEGER PRIMARY KEY, name INTEGER)" sq_define drop
        try db tables_ready 0 catch err_msg "the column repos.name is of another type in the file" streq end assert-true
        db "users" _sq_named as int 0 assert=
        db sq_changing? 0 assert=
    end
end

test "a new column that names a row needs rows without one"
    "refs.db" fresh let db:Sqlite in
        defer db sq_close end
        db "CREATE TABLE repos(id INTEGER PRIMARY KEY, name TEXT)" sq_define drop
        db "repos" sq-insert name:str in "l2" end drop
        try db tables_ready 0 catch err_msg "repos.owner names a row of another table" contains? end assert-true
    end
end

test "a table that tables_ready did not make"
    "none.db" fresh let db:Sqlite in
        defer db sq_close end
        arena-scope try db "Ann" user users.add drop 0 catch err_msg "there is no table users" contains? end assert-true end
        db "CREATE TABLE users(id INTEGER PRIMARY KEY, nick TEXT)" sq_define drop
        arena-scope try db "Ann" user users.add drop 0 catch err_msg "the file's table users has no column name: tables_ready adds it" contains? end assert-true end
    end
end

# ---------------------------------------------------------------------------
#  Errors while compiling
# ---------------------------------------------------------------------------

const HEAD "import sqlite/tables.sl
type AId int
type BId int
struct A field id AId field name str field b BId field n end
struct B field id BId field name str end
struct L field name str end
"

# The program with that text after two tables: the error, at that line and column (counted from
# the text's first line).
[*, text:str, message:str | at:str] -> [*]
word wrong
    let s:str m:str at:str in
        "wrong.sl" HEAD s str_cat "\nword main 0 end\n" str_cat write-scratch let p:str in
            scratch l2s-in p cmd_arg "--check" cmd_arg run
        end
        code 1 assert=
        err "error[sql-invalid]: " m str_cat assert-contains
        at ':' cut_char let line:str col:str in
            err "wrong.sl:" line parse_int drop 6 + int>str str_cat ":" str_cat col str_cat "\n" str_cat assert-contains
        end
    end
end

const TABLES "table aa of A
    references bb b
end
table bb of B
end
"

[*, text:str, message:str | at:str] -> [*]
word wrong-query
    let s:str m:str at:str in
        TABLES s str_cat m at ':' cut_char let line:str col:str in line parse_int drop 5 + int>str ":" str_cat col str_cat end wrong
    end
end

test-each "wrong tables"
    ( "table aa of Nosuch\nend" "there is no struct Nosuch before this table" "1:13" )
    ( "table aa A\nend" "a table is of a struct" "1:10" )
    ( "table aa of A\n    unique name" "a line of a table starts with" "3:1" )
    ( "table aa of A\n    unique nam\nend" "A has no field nam" "2:12" )
    ( "table aa of A\n    uniqe name\nend" "a line of a table starts with key, unique, index, nocase, null or references, not uniqe" "2:5" )
    ( "table aa of A\n    unique\nend" "unique needs the name of a field" "2:5" )
    ( "table aa of A\n    nocase n\nend" "nocase is for texts" "2:12" )
    ( "table aa of L\nend" "this struct has no field id: say which is the key" "1:7" )
    ( "table aa of A\nend\ntable aa of B\nend" "there is a table aa already" "3:7" )
    ( "table aa of A\n    references bb b\nend" "there is no table bb" "2:16" )
    ( "table aa of A\n    references bb n b\nend\ntable bb of B\nend" "a row of bb is named by id" "2:16" )
    ( "table aa of A\n    references bb id\nend\ntable bb of B\nend" "bb.id is a BId, and id a AId" "2:16" )
    ( "struct P field id field q ptr end\ntable ps of P\nend" "the field q is of no type a table has" "2:13" )
    ( "struct P field id field q u8 8 end\ntable ps of P\nend" "the field q is of no type a table has" "2:13" )
    let s:str m:str at:str in s m at wrong end
end

test-each "wrong queries"
    ( "query qq -> int\n    SELECT count(*) FROM cs\nend" "there is no table cs" "2:5" )
    ( "query qq -> int\n    SELECT count(nam) FROM aa\nend" "there is no column nam" "2:5" )
    ( "query qq -> int\n    SELEC 1\nend" "a query is a SELECT, an UPDATE or a DELETE" "2:5" )
    ( "query qq -> int\n    INSERT INTO bb(name) VALUES('x')\nend" "a query is a SELECT, an UPDATE or a DELETE" "2:5" )
    ( "query qq\n    SELECT 1\nend" "say what this query gives" "1:7" )
    ( "query qq -> List(L)\n    SELECT name, n FROM aa\nend" "this gives `n`, and L has no field of that name" "2:18" )
    ( "query qq -> List(B)\n    SELECT id FROM bb\nend" "B's field name gets no value" "2:5" )
    ( "query qq -> List(L)\n    SELECT aa.name, bb.name FROM aa, bb\nend" "two results are called `name`" "2:21" )
    ( "query qq -> List(B)\n    SELECT id, name FROM aa\nend" "aa.id, a AId, is the value of B.id, a BId" "2:12" )
    ( "query qq -> int\n    SELECT id, n FROM aa\nend" "int is one result, and this gives 2" "2:5" )
    ( "query qq -> int\n    SELECT name FROM aa\nend" "aa.name, a str, is what this gives, and the query says int" "2:12" )
    ( "query qq -> ptr\n    SELECT n FROM aa\nend" "a query gives no ptr" "1:7" )
    ( "query qq -> List(str)\n    SELECT name FROM aa\nend" "a list is one of numbers or of a struct" "1:7" )
    ( "query qq(id:BId) -> A\n    SELECT * FROM aa WHERE id = {id}\nend" "aa.id, a AId, is compared with a value that is a BId" "2:34" )
    ( "query qq -> A\n    SELECT * FROM aa WHERE n = {\"x\"}\nend" "aa.n, a int, is compared with a value that is a str" "2:33" )
    ( "query qq -> List(L)\n    SELECT aa.name FROM aa JOIN bb ON bb.id = aa.id\nend" "bb.id, a BId, is compared with aa.id, a AId" "2:5" )
    ( "query qq -> List(A)\n    SELECT * FROM aa WHERE id IN (SELECT id FROM bb)\nend" "aa.id, a AId, is compared with bb.id, a BId" "2:5" )
    ( "query qq -> List(A)\n    SELECT * FROM aa WHERE EXISTS (SELECT 1 FROM bb WHERE id = aa.id)\nend" "bb.id, a BId, is compared with aa.id, a AId" "2:5" )
    ( "query qq -> List(A)\n    SELECT * FROM aa WHERE id = (SELECT max(id) FROM aa WHERE n = {\"x\"})\nend" "aa.n, a int, is compared with a value that is a str" "2:68" )
    ( "query qq -> A\n    SELECT * FROM aa WHERE n = ?\nend" "there are more ? than values" "2:5" )
    ( "query qq(p:ptr) -> A\n    SELECT * FROM aa WHERE n = {p}\nend" "a value is a number or a text, not a 'ptr'" "2:33" )
    ( "query qq(id) -> A\n    SELECT * FROM aa\nend" "say the type of id: id:str" "1:10" )
    ( "query qq(id:AId)\n    UPDATE aa SET b = {id}\nend" "a value that is a AId, is the new value of b, a BId" "2:5" )
    ( "query qq\n    UPDATE aa SET nam = 1\nend" "A has no field nam" "2:5" )
    ( "query qq\n    UPDATE aa n = 1\nend" "SET is expected after the table's name" "2:5" )
    ( "query qq\n    UPDATE aa SET n 1\nend" "SET is followed by column = value" "2:5" )
    ( "query qq\n    DELETE FROM aa n = 1\nend" "WHERE is expected here, or nothing" "2:5" )
    ( "query qq -> str\n    DELETE FROM aa\nend" "an UPDATE or DELETE gives an int" "1:7" )
    ( "query qq\n    DELETE FROM cs\nend" "there is no table cs" "2:5" )
    let s:str m:str at:str in s m at wrong-query end
end

test "the library, its tables and its queries under a prefix"
    "shop.sl" "import sqlite/tables.sl as Q
type ThingId int
struct Thing field id ThingId field name str end
Q.table things of Thing
    unique name
end
Q.query all-things -> List(Thing)
    SELECT * FROM things WHERE name <> {\"no\"} ORDER BY id
end
" write-scratch 2drop
    "under.sl" "import sqlite/write.sl
import arr.sl
import arena.sl
import shop.sl as S
word main
    \"under.db\" sq_create let db:Sqlite in
        db tables_ready
        arena-scope
            S.things.new let t:S.Thing in
                \"one\" t.name! db t S.things.add as int puti cr
                0 as S.ThingId t.id! \"no\" t.name! db t S.things.add as int puti cr
            end
            db S.all-things foreach let t in t.name@ puts end end
        end
    end
    0
end
" write-scratch let p:str in
        "under.db" scratch-path unlink ignore
        scratch l2s-in p cmd_arg "--no-cache" cmd_arg "-o" cmd_arg "under" cmd_arg run
        err "" assert-str=  code 0 assert=
        "under" scratch-path cmd_new scratch cmd_cwd run  out "1\n2\none\n" assert-str=
    end
end
