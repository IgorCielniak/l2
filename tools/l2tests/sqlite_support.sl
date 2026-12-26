# sqlite_support - what the suites of sqlite.sl and sqlite_write.sl share: all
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
import sqlite.sl

#caught [*, 0 | err] -> [* | code]
# In a catch, over a 0: the error's code.  caught-msg has its text.
sized_global _sqt_msg 16
word caught
    let zero err in
        err err_msg str_copy let m:str in _sqt_msg m.ptr !  _sqt_msg 8 + m.len ! end
        err err_code err err_free
    end
end

#caught-msg [*] -> [*, addr | len]
word caught-msg _sqt_msg @ _sqt_msg 8 + @ end

#row-text [*, sb, c:SqRows | col] -> [*]
# The value as sqlite3's list mode has it, a blob as x and hexadecimal digits.
word row-text
    let sb c:SqRows col in
        c col sq_kind match
            [SqKind.null] => sb "NULL" strbuf_append drop
            [SqKind.blob] =>
                sb 'x' strbuf_append_char drop
                c col sq_blob let a n in
                    n for i in
                        a i + c@ let b in
                            b 16 < if sb '0' strbuf_append_char drop end
                            sb b strbuf_append_hex drop
                        end
                    end
                end
            [_] => sb c col sq_append drop
        end
    end
end

#rows-text [*, sb | c:SqRows] -> [*]
# The count of the walk's rows, and each on a line.  Frees the walk.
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

#_sqt_name [*, sb | name:str] -> [*]
word _sqt_name
    let sb name:str in
        name "\"" "\"\"" replace let q:str in
            sb '"' strbuf_append_char q strbuf_append '"' strbuf_append_char drop
            q str_free
        end
    end
end

#_sqt_sql [*, sb, t:SqTable, ix:SqIndex | reverse] -> [*]
# The SQL for all rows of the table in the index's order (0: the rowid's).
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

#_sqt_walks [*, db:Sqlite, reverse, sql | sb] -> [*]
# sql 0: sb gets the rows of each table, and of each index in its order; 1:
# the SQL that has sqlite3 print the same.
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

#db-text [*, path:str | reverse] -> [*, addr | len]
# All rows of a database, by the tables and by each index.
word db-text
    let path:str rev in
        path sq_open let db:Sqlite in
            defer db sq_close end
            1024 strbuf_new let sb in db rev 0 sb _sqt_walks sb strbuf_detach end
        end
    end
end

#db-sql [*, path:str | reverse] -> [*, addr | len]
word db-sql
    let path:str rev in
        path sq_open let db:Sqlite in
            defer db sq_close end
            1024 strbuf_new let sb in db rev 1 sb _sqt_walks sb strbuf_detach end
        end
    end
end

#sqlite3? [*] -> [* | flag]
word sqlite3? "sqlite3" which nip nip end

#sqlite3 [*, path:str | sql:str] -> [*, addr | len]
# What sqlite3 prints for the SQL.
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
#  Random databases
# ---------------------------------------------------------------------------

sized_global _sqt_rng 24

#below [* | n] -> [* | x]
# A number from 0 to n - 1.
word below _sqt_rng swap rng_below end

#_sqt_text [*, sb | n] -> [*]
# A text of n letters in quotes.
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

#random-value [*, sb | page_size] -> [*]
# A value as SQL.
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

#_sqt_values [*, sb, size | n] -> [*]
word _sqt_values
    let sb size n in
        n for i in i if sb ',' strbuf_append_char drop end sb size random-value end
        sb ");\n" strbuf_append drop
    end
end

#random-sql [*, seed, page_size, encoding:str, reserve | rows] -> [*, addr | len]
# The SQL that makes a database of several tables with random rows.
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
