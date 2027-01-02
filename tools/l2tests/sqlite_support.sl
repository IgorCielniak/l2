# sqlite_support - what the suites of sqlite.sl and sqlite/write.sl share: all
# rows of a file as text, the SQL that has sqlite3 print the same, and
# databases made of random values

import stdlib.sl
import str.sl
import strbuf.sl
import fmt.sl
import fs.sl
import except.sl
import process.sl
import rand.sl
import sqlite/sqlite.sl

# In a catch, over a 0: the error's code.  caught-msg has its text.
sized_global _sqt_msg 16
[*, any | err:any] -> [* | code:int]
word caught
    let zero err in
        err err_msg str_copy let m:str in _sqt_msg m.ptr !  _sqt_msg 8 + m.len ! end
        err err_code err err_free
    end
end

[*] -> [*, addr:ptr | len:int]
word caught-msg _sqt_msg @ _sqt_msg 8 + @ end

# The value as sqlite3's list mode has it, a blob as x and hexadecimal digits.
[*, sb:ptr, c:SqRows | col:int] -> [*]
word row-text
    let sb c:SqRows col in
        c col sq_kind match
            [SqKind.null] => sb "NULL" strbuf_append drop
            [SqKind.blob] =>
                sb 'x' strbuf_append_char drop
                c col sq_blob let a n in
                    n for i in
                        a i + u8@ let b in
                            b 16 < if sb '0' strbuf_append_char drop end
                            sb b strbuf_append_hex drop
                        end
                    end
                end
            [_] => sb c col sq_append drop
        end
    end
end

# The count of the walk's rows, and each on a line.  Frees the walk.
[*, sb:ptr | c:SqRows] -> [*]
word rows-text
    let sb c:SqRows in
        sb c sq_count strbuf_append_int '\n' strbuf_append_char drop
        c sq-each c in
            c.table@ let t:SqTable in
                t.keyed@ not if sb c sq_rowid strbuf_append_int '|' strbuf_append_char drop end
                t sq_column_count for i in
                    t i sq_column_at SqColumn.slot@ 0 >= if
                        i if sb '|' strbuf_append_char drop end
                        sb c i row-text
                    end
                end
            end
            sb '\n' strbuf_append_char drop
        end
    end
end

[*, sb:ptr | name:str] -> [*]
word _sqt_name
    let sb name:str in
        name "\"" "\"\"" replace let q:str in
            sb '"' strbuf_append_char q strbuf_append '"' strbuf_append_char drop
            q str_free
        end
    end
end

# The SQL for all rows of the table in the index's order (0: the rowid's).
[*, sb:ptr, t:SqTable, ix:SqIndex | reverse:int] -> [*]
word _sqt_sql
    let sb t:SqTable ix:SqIndex rev in
        sb "select count(*) from " strbuf_append drop sb t.name@ _sqt_name
        sb "; select " strbuf_append t.keyed@ if "" else "rowid," end strbuf_append drop
        0 let some in
            t sq_column_count for i in
                t i sq_column_at let c:SqColumn in
                    c.slot@ 0 >= if
                        some if sb ',' strbuf_append_char drop end 1 some!
                        sb "case typeof(" strbuf_append drop sb c.name@ _sqt_name
                        sb ") when 'blob' then 'x'||lower(hex(" strbuf_append drop sb c.name@ _sqt_name
                        sb ")) else " strbuf_append drop sb c.name@ _sqt_name sb " end" strbuf_append drop
                    end
                end
            end
        end
        sb " from " strbuf_append drop sb t.name@ _sqt_name sb " order by " strbuf_append drop
        ix 0 == if sb "rowid" strbuf_append rev if " desc" strbuf_append end drop
        else
            ix.keys@ da_len for i in
                ix i sq_key_at let k:SqKey in
                    i if sb ',' strbuf_append_char drop end
                    k.column@ 0 < if sb "rowid" strbuf_append drop else sb t k.column@ sq_column_at SqColumn.name@ _sqt_name end
                    sb " collate " strbuf_append k.collation_name@ strbuf_append k.desc@ rev != if " desc" strbuf_append end drop
                end
            end
        end
        sb ";\n" strbuf_append drop
    end
end

# sql 0: sb gets the rows of each table, and of each index in its order; 1:
# the SQL that has sqlite3 print the same.
[*, db:Sqlite, reverse:int, sql:int | sb:ptr] -> [*]
word _sqt_walks
    let db:Sqlite rev sql sb in
        db sq_table_count for i in
            db i sq_table_at let t:SqTable in
                t.form@ SqForm.table == if
                    sql if sb t t.key@ rev _sqt_sql
                    else sb t sq_rows_of rev if sq_reverse end rows-text end
                    t sq_index_count for j in
                        t j sq_index_at let ix:SqIndex in
                            ix.computed@ ix.partial@ or not if
                                sql if sb t ix rev _sqt_sql
                                else sb db ix.name@ sq_rows_by rev if sq_reverse end rows-text end
                            end
                        end
                    end
                end
            end
        end
    end
end

# All rows of a database, by the tables and by each index.
[*, path:str | reverse:int] -> [*, addr:ptr | len:int]
word db-text
    let path:str rev in
        path sq_open let db:Sqlite in
            defer db sq_close end
            1024 strbuf_new let sb in db rev 0 sb _sqt_walks sb strbuf_detach end
        end
    end
end

[*, path:str | reverse:int] -> [*, addr:ptr | len:int]
word db-sql
    let path:str rev in
        path sq_open let db:Sqlite in
            defer db sq_close end
            1024 strbuf_new let sb in db rev 1 sb _sqt_walks sb strbuf_detach end
        end
    end
end

[*] -> [* | bool]
word sqlite3? "sqlite3" which nip nip end

# The test is left out where the program is not installed.
[*] -> [*]
word require-sqlite3 sqlite3? not if "sqlite3 is not installed" skip-test end end

# What sqlite3 prints for the SQL.
[*, path:str | sql:str] -> [*, addr:ptr | len:int]
word sqlite3
    let path:str sql:str in
        "sqlite3" cmd_new "-batch" cmd_arg "-init" cmd_arg "/dev/null" cmd_arg "-nullvalue" cmd_arg "NULL" cmd_arg path cmd_arg sql cmd_stdin let cmd in
            cmd cmd_capture let out:str err:str code in
                cmd cmd_free
                err.len if out err str_cat out! end
                err str_free
                out
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Does a file hold together?
# ---------------------------------------------------------------------------

global _sqt_bad                 # a strbuf: what is wrong
global _sqt_used                # a byte for each page: used once
global _sqt_leaf                # the level of a tree's leaves

[*, page:int | what:str] -> [*]
word _sqt_wrong
    let page what:str in
        _sqt_bad @ strbuf_len 2000 < if _sqt_bad @ "page " strbuf_append page strbuf_append_int ": " strbuf_append what strbuf_append "\n" strbuf_append drop end
    end
end

[*, db:Sqlite | n:int] -> [* | ok:bool]
word _sqt_use
    let db:Sqlite n in
        n 1 < n db.pages@ > or if n "is not in the file" _sqt_wrong 0 ret end
        _sqt_used @ n + u8@ if n "is used twice" _sqt_wrong 0 ret end
        _sqt_used @ n + 1 u8!
        1
    end
end

# Looks at the pages of a tree: how full, on which level, the rest of long
# rows.  How many rows it has.
[*, db:Sqlite, n:int, keyed:bool | level:int] -> [* | rows:any]
word _sqt_tree
    let db:Sqlite n keyed level in
        db n _sqt_use not if 0 ret end
        db n _sq_page let p:SqPage in
            defer db p _sq_page_drop end
            db p keyed _sq_tree_page
            p.kind@ 8 < let inner in
                p.data@ n 1 == if 100 + end let h in
                    h 5 + be16@ dup 0 == if drop 65536 end p.data@ + p.table@ p.cells@ 2 * + - h 7 + u8@ + let room in
                        h 1 + be16@ let gap in
                            while gap do p.data@ gap + 2 + be16@ room+!  p.data@ gap + be16@ gap! end
                        end
                        0 let rows in
                            p.cells@ for i in
                                db p i _sq_cell let a in
                                    a inner if 4 + end let q in
                                        p.kind@ 5 == if q _sq_varint nip q!
                                        else
                                            q _sq_varint q! keyed not if q _sq_varint nip q! end let total in
                                                db.usable@ let u in
                                                    total keyed if u 12 - 64 * 255 / 23 - else u 35 - end > if
                                                        u 12 - 32 * 255 / 23 - let least in
                                                            least total least - u 4 - % + let have in
                                                                have keyed if u 12 - 64 * 255 / 23 - else u 35 - end > if least have! end
                                                                q have + be32@ let next in
                                                                    have 4 + q+!
                                                                    while have total < do
                                                                        db next _sqt_use not if break end
                                                                        db next _sq_page let o:SqPage in o.data@ be32@ next! db o _sq_page_drop end
                                                                        u 4 - have+!
                                                                    end
                                                                    next if n "a row has more pages than it needs" _sqt_wrong end
                                                                end
                                                            end
                                                        end
                                                    else total q+! end
                                                end
                                            end
                                        end
                                        q a - 4 max room+!
                                    end
                                    inner if db a be32@ keyed level 1 + _sqt_tree rows+! end
                                end
                            end
                            room p.table@ p.cells@ 2 * + p.data@ - + db.usable@ != if n "its free bytes are not counted right" _sqt_wrong end
                            inner if db p.right@ keyed level 1 + _sqt_tree rows+!
                            else
                                _sqt_leaf @ 0 < if _sqt_leaf level ! elif _sqt_leaf @ level != if n "a leaf is on another level than others" _sqt_wrong end
                                p.cells@ 0 == level 0 != and if n "is an empty leaf" _sqt_wrong end
                            end
                            inner not keyed or if p.cells@ rows+! end
                            rows
                        end
                    end
                end
            end
        end
    end
end

# Walks the table (ix 0) or an index: the order, the number of rows, and
# whether each entry is the table's row's.
[*, db:Sqlite, t:SqTable, ix:SqIndex | rows:any] -> [*]
word _sqt_order
    let db:Sqlite t:SqTable ix:SqIndex rows in
        db t ix _sq_rows_make 1 sq_values_new let c:SqRows first key:SqValues in
            defer c.own@ if c.own@ _sq_rows_end end c _sq_rows_end key sq_values_free end
            0 let n in
                while c sq_next do
                    1 n+!
                    c.keyed@ if
                        c _sq_index_of let k:SqIndex in
                            first not if c k key _sq_key_order 0 <= if k.root@ "the order of its tree is wrong" _sqt_wrong end end
                            key sq_values_clear
                            k.keys@ da_len for i in c i _sq_field drop db key k i sq_key_at c.value.addr as SqValue 1 _sq_key_add end
                        end
                    else
                        first not if c.rowid@ key.items@ as SqValue SqValue.v@ <= if t.root@ "the order of its tree is wrong" _sqt_wrong end end
                        key sq_values_clear key c.rowid@ sq_add_int
                    end
                    0 first!
                    t sq_column_count for i in c i sq_kind drop end
                end
                n rows != if t.root@ "a tree has not as many rows as its table" _sqt_wrong end
            end
        end
    end
end

# What is wrong with a database file, as far as SQLite's integrity_check
# looks: a line for each, "" when it holds together.
[* | path:str] -> [*, addr:ptr | len:int]
word db-problems
    let path:str in
        _sqt_bad 256 strbuf_new !
        path sq_open let db:Sqlite in
            defer db sq_close end
            db sq_hold
            _sqt_used db.pages@ 1 + halloc !  _sqt_used @ db.pages@ 1 + memzero
            defer _sqt_used @ hfree db sq_release end
            db.pages@ if
                # the free pages
                db.head.addr 32 + be32@ 0 let trunk count in
                    while trunk do
                        db trunk _sqt_use not if break end
                        db trunk _sq_page let p:SqPage in
                            p.data@ 4 + be32@ let n in
                                n db.usable@ 4 / 2 - > if trunk "lists too many free pages" _sqt_wrong 0 n! end
                                n for i in db p.data@ i 4 * + 8 + be32@ _sqt_use drop end
                                n 1 + count+!
                            end
                            p.data@ be32@ trunk!
                            db p _sq_page_drop
                        end
                    end
                    count db.head.addr 36 + be32@ != if 1 "the number of free pages is wrong" _sqt_wrong end
                end
                _sqt_leaf -1 !  db 1 0 0 _sqt_tree drop
                db sq_table_count for i in
                    db i sq_table_at let t:SqTable in
                        t.form@ SqForm.table == if
                            _sqt_leaf -1 !
                            db t.root@ t.keyed@ 0 _sqt_tree let rows in
                                db t 0 as SqIndex rows _sqt_order
                                t sq_index_count for j in
                                    t j sq_index_at let ix:SqIndex in
                                        _sqt_leaf -1 !
                                        db ix.root@ 1 0 _sqt_tree rows != if ix.root@ "an index has not as many entries as its table rows" _sqt_wrong end
                                        db t ix rows _sqt_order
                                    end
                                end
                            end
                        end
                    end
                end
                db.pages@ for i in
                    _sqt_used @ i 1 + + u8@ not i 0x40000000 db.page_size@ / != and if i 1 + "is not used and not free" _sqt_wrong end
                end
            end
        end
        _sqt_bad @ strbuf_detach
    end
end

# ---------------------------------------------------------------------------
#  Random databases
# ---------------------------------------------------------------------------

sized_global _sqt_rng 24

# A number from 0 to n - 1.
[* | n:int] -> [* | int]
word below _sqt_rng swap rng_below end

# A text of n letters in quotes.
[*, sb:ptr | n:int] -> [*]
word _sqt_text
    let sb n in
        sb '\'' strbuf_append_char drop
        n for i in
            sb 16 below match
                [0] => "a" [1] => "b" [2] => "C" [3] => "A" [4] => "B" [5] => " " [6] => " " [7] => "z"
                [8] => "ż" [9] => "Ż" [10] => "€" [11] => "😀" [12] => "''" [13] => "_" [14] => "～" [_] => "c"
            end strbuf_append drop
        end
        sb '\'' strbuf_append_char drop
    end
end

# A value as SQL.
[*, sb:ptr | page_size:int] -> [*]
word random-value
    let sb size in
        12 below match
            [0] => sb "NULL" strbuf_append drop
            [1] => sb 7 below 3 - strbuf_append_int drop
            [2] =>
                # (about the sizes of an integer in the file)
                sb 1 63 below shl 3 below 1 - + 2 below if neg end dup 0x8000000000000000 == if drop 5 end strbuf_append_int drop
            [3] => sb 2000000 below 1000000 - strbuf_append_int '.' strbuf_append_char 1000 below strbuf_append_int drop
            [4] => sb 8 below match [0] => "1.0" [1] => "1e300" [2] => "1e-300" [3] => "0.1" [4] => "123456789012345678.0" [5] => "-5.0" [6] => "9007199254740993.0" [_] => "0.0" end strbuf_append drop
            [5] => sb "x'" strbuf_append drop 30 below for sb 256 below dup 16 < if swap '0' strbuf_append_char swap end strbuf_append_hex drop end sb '\'' strbuf_append_char drop
            [6] => sb 8 below match [0] => "'12'" [1] => "' 7'" [2] => "'3.5'" [3] => "'1e3'" [4] => "'0x10'" [5] => "'12abc'" [6] => "'-4 '" [_] => "'+9'" end strbuf_append drop
            [7] => 3 below if sb 8 below _sqt_text else sb "printf('%.*c'," strbuf_append size 4 / 1 13 below max * strbuf_append_int ",'q')" strbuf_append drop end
            [_] => sb 1 6 below shl below _sqt_text
        end
    end
end

[*, sb:ptr, size:int | n:int] -> [*]
word _sqt_values
    let sb size n in
        n for i in i if sb ',' strbuf_append_char drop end sb size random-value end
        sb ");\n" strbuf_append drop
    end
end

# The SQL that makes a database of several tables with random rows.
[*, seed:int, page_size:int, encoding:str, reserve:int | rows:int] -> [*, addr:ptr | len:int]
word random-sql
    let seed size enc:str reserve rows in
        _sqt_rng seed xs64_init drop
        8192 strbuf_new let sb in
            sb "pragma page_size=" strbuf_append size strbuf_append_int "; pragma encoding='" strbuf_append enc strbuf_append "';\n" strbuf_append drop
            reserve if sb "create table x(a);\n.filectrl reserve_bytes " strbuf_append reserve strbuf_append_int "\nvacuum;\ndrop table x;\n" strbuf_append drop end
            sb "begin;
create table t(id integer primary key, a text, b int, c real, d blob, e numeric, f);
create index ta on t(a collate nocase, b desc); create index tr on t(a collate rtrim); create index tb on t(b); create index tcf on t(c desc, f);
create index te on t(e, d, f desc); create index tf on t(f);
create table w(x text collate nocase, y int, z, v text, primary key(z desc, x)) without rowid; create index wv on w(v); create index wx on w(x); create index wy on w(y, z);
create table u(a unique, b text unique on conflict replace, \"odd \"\"name\" real, g as (b||'!'), s as (typeof(b)||'?') stored);
" strbuf_append drop
            rows for i in
                10 below if sb "insert or ignore into t(a,b,c,d,e,f) values(" strbuf_append drop
                else sb "insert or replace into t(id,a,b,c,d,e,f) values(" strbuf_append 1 40 below shl 2 below if neg end strbuf_append_int ',' strbuf_append_char drop end
                sb size 6 _sqt_values
                sb "insert or ignore into w values(" strbuf_append drop sb 9 below _sqt_text sb ',' strbuf_append_char drop sb size random-value
                sb ",ifnull(" strbuf_append drop sb size random-value sb ",5)," strbuf_append drop sb size 1 _sqt_values
                sb "insert or ignore into u values(" strbuf_append drop sb size 3 _sqt_values
                5 below not if sb "delete from t where rowid%" strbuf_append 5 35 below + strbuf_append_int "=0;\n" strbuf_append drop end
            end
            sb "alter table t add late text default 5; alter table t add l2 real default 7; alter table t add l3; alter table w add late int default '12'; insert into t(a,late) values('q','new');\ncommit;\n" strbuf_append drop
            sb strbuf_detach
        end
    end
end
