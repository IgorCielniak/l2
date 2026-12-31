# sqlite/tables - the tables of a SQLite file made from structs, and queries that
# are checked while the program is compiled
#
#   import tables.sl
#
#   type UserId int
#   type RepoId int
#
#   struct Repo
#       field id RepoId
#       field owner UserId
#       field name str
#       field stars
#   end
#
#   table repos of Repo
#       unique owner name
#       index stars desc
#       references users owner
#   end
#
#   query repos-of(owner:UserId) -> List(Repo)
#       SELECT * FROM repos WHERE owner = {owner} ORDER BY name
#   end
#
#   "site.db" sq_create let db:Sqlite in
#       db tables_ready                         # makes what the file does not have yet
#       arena-scope
#           db me repos-of foreach r:Repo in r.name@ puts end
#       end
#   end
#
# `table NAME of STRUCT ... end`, at the top level after the struct, is a table
# with a column for each field: a number, a bool, an enum or a type made of a
# number is an INTEGER, a float a REAL, a str a TEXT.  Each of its lines, all of them
# may be left out, says more:
#
#   key FIELD ...           the key.  A single number (`id`, when there is no such
#                           line) is given by the file: the next one, never one that
#                           was used before.  Else a row is found by the values of these fields
#   unique FIELD ...        no two rows have the same values there
#   index FIELD [desc] ...  rows are found, or read in order, by these
#   nocase FIELD ...        a and A are the same letter in it
#   null FIELD ...          0 or "" is kept as NULL, which no `unique` or `references` counts
#   references TABLE FIELD ...   it names a row of that table by its key
#
# It makes these words:
#
#   NAME.new     [*] -> [* | r:STRUCT]                        a struct for a row, all of it 0 and "", in
#                                                             the arena-scope's memory
#   NAME.add     [*, db:Sqlite | r:STRUCT] -> [* | id]        a new row; an id of 0 gets the next one,
#                                                             which is put in r too
#   NAME.save    [*, db:Sqlite | r:STRUCT] -> [* | there:bool]   changes the row with r's key
#   NAME.get     [*, db:Sqlite | id] -> [* | r:STRUCT]        the row, 0 when there is none
#   NAME.delete  [*, db:Sqlite | id] -> [* | there:bool]
#
# (With a key of more fields, or of no number, the last two take these, and add
# leaves nothing.)
#
# tables_ready [* | db:Sqlite] -> [*] makes the tables, columns and indexes that the
# file does not have, all or none of them, and has references checked from there on.
# What a program does not name any more stays in the file.
#
# `query NAME(VALUES) -> RESULT`, then the statement, then `end` at the column where
# query starts, is a word [*, db:Sqlite, VALUES] -> [* | RESULT].  {code} in it
# is a value: it is never read as part of the statement, whatever is in it.
#
#   SELECT ...              what sqlite/select.sl knows.  RESULT is List(STRUCT): a
#                           result for each field, by their names (* are the table's columns), STRUCT: the first row or
#                           0, List(int), or a number or str: the first value, 0 or "" without one
#   UPDATE t SET a = ... [WHERE ...], DELETE FROM t [WHERE ...]
#                           RESULT is int, how many rows, or is left out
#
# A table or column that does not exist, a result without a field, a value of
# another type than its column's (a UserId for a RepoId): errors while compiling.
#
# Rows and texts are in the memory of the arena-scope around the query, so none
# has to be freed.  Between sq_begin and sq_commit all is one change.

import ../stdlib.sl
import ../arena.sl
import ../lang/ct_store.sl
import ../dyn_arr.sl
import ../lang/enum.sl
import ../except.sl
import ../fmt.sl
import ../lang/on_failure.sl
import ../str.sl
import ../strbuf.sl
import sqlite.sl
import write.sl
import select.sl
import ../lang/short_circuit.sl
import ../lang/is.sl

# ---------------------------------------------------------------------------
#  While the program runs: rows
# ---------------------------------------------------------------------------

[*] -> [* | arena:ptr]
word _sqd_memory
    arena_current dup 0 == if SQ_MISUSE "a query's rows and texts are in the arena-scope around it, and there is none" err_new throw end
end

# A copy that stays when the query is freed.
[* | s:str] -> [* | s:str]
word _sqd_text let s:str in s.len if _sqd_memory s arena_strdup else "" end end end

# 0 or "" is NULL.
[*, vs:SqValues | n:int] -> [*]
word _sqd_add_int0 dup if sq_add_int else drop sq_add_null end end

[*, vs:SqValues | float] -> [*]
word _sqd_add_real0 let vs:SqValues x:float in x 0.0 f== if vs sq_add_null else vs x sq_add_real end end end

[*, vs:SqValues | s:str] -> [*]
word _sqd_add_text0 let vs:SqValues s:str in s.len if vs s sq_add_text else vs sq_add_null end end end

# Runs a query to its end; no more than `most` rows of it are needed (0: all).
[*, db:Sqlite, vs:SqValues, sql:str | most:int] -> [* | q:SqSelect]
word _sqd_run
    let db:Sqlite vs:SqValues sql:str most in
        db sq_hold
        defer db sq_release end
        db sql vs sq_select_with let q:SqSelect in
            defer on-failure q sq_select_free end
            1 q.hold!  most q.most!
            q SQ_SELECT_ALL sq_select_step drop
            q
        end
    end
end

# All rows, as structs of that size; fill sets one's fields.
[*, db:Sqlite, vs:SqValues, sql:str, size:int | fill:ptr(SqSelect int ptr -> )] -> [* | l:List(ptr)]
word _sqd_list
    let db:Sqlite vs:SqValues sql:str size fill in
        db vs sql 0 _sqd_run let q:SqSelect in
            defer q sq_select_free end
            _sqd_memory q sq_select_rows let ar n in
                n ar arena_memory da_new_in ar n size * 1 max arena_zalloc let l:List(ptr) at in
                    n for i in
                        q i at fill call
                        l at da_push l!
                        size at+!
                    end
                    l
                end
            end
        end
    end
end

# The first row, or 0.
[*, db:Sqlite, vs:SqValues, sql:str, size:int | fill:ptr(SqSelect int ptr -> )] -> [* | r:ptr]
word _sqd_first
    let db:Sqlite vs:SqValues sql:str size fill in
        db vs sql 1 _sqd_run let q:SqSelect in
            defer q sq_select_free end
            q sq_select_rows 0 == if 0 as ptr ret end
            _sqd_memory size arena_zalloc let r in q 0 r fill call r end
        end
    end
end

# The first value of all rows.
[*, db:Sqlite, vs:SqValues | sql:str] -> [* | l:List(int)]
word _sqd_ints
    0 _sqd_run let q:SqSelect in
        defer q sq_select_free end
        q sq_select_rows let n in
            n _sqd_memory arena_memory da_new_in let l:List(int) in
                n for i in l q i 0 sq_select_int da_push l! end
                l
            end
        end
    end
end

# The first row's first value.
[*, db:Sqlite, vs:SqValues | sql:str] -> [* | int]
word _sqd_int
    1 _sqd_run let q:SqSelect in
        defer q sq_select_free end
        q sq_select_rows if q 0 0 sq_select_int else 0 end
    end
end

[*, db:Sqlite, vs:SqValues | sql:str] -> [* | float]
word _sqd_real
    1 _sqd_run let q:SqSelect in
        defer q sq_select_free end
        q sq_select_rows if q 0 0 sq_select_real else 0.0 as float end
    end
end

[*, db:Sqlite, vs:SqValues | sql:str] -> [* | str]
word _sqd_str
    1 _sqd_run let q:SqSelect in
        defer q sq_select_free end
        q sq_select_rows if q 0 0 sq_select_text _sqd_text else "" end
    end
end

# ---------------------------------------------------------------------------
#  While the program runs: changes
# ---------------------------------------------------------------------------

# Begins a transaction unless there is one: 1 when it did.
[* | db:Sqlite] -> [* | own:bool]
word _sqd_begin let db:Sqlite in db sq_changing? if 0 else db sq_begin 1 end end end

[*, db:Sqlite | own:bool] -> [*]
word _sqd_undo let db:Sqlite own in own and-if db sq_changing? end if db sq_rollback end end end

[*, db:Sqlite | own:bool] -> [*]
word _sqd_done if sq_commit else drop end end

# The column's number, -1: there is none.
[*, t:SqTable | name:str] -> [* | col:int]
word _sqd_column
    let t:SqTable name:str in
        t sq_column_count for i in t i sq_column_at SqColumn.name@ name streq_ci if i ret end end
        -1
    end
end

# The values are those of the columns cols names ("id,name"); they are put in the
# order the file has its columns in, and a column that is not named gets its default, or keeps
# what it has.
[*, t:SqTable, cols:str | vs:SqValues] -> [*]
word _sqd_order
    let t:SqTable cols:str vs:SqValues in
        t sq_column_count vs.count@ vs.items@ 1 let all n old same in
            cols let left:str in
                n for i in
                    left ',' cut_char let name:str rest:str in
                        i all < and-if t i sq_column_at SqColumn.name@ name streq end not if 0 same! break end
                        rest left!
                    end
                end
            end
            same if ret end
            all SqValue.size * halloc vs.items!  all vs.room!  0 vs.count!
            all for i in vs sq_add_keep end
            defer old hfree end
            cols let left:str in
                n for i in
                    left ',' cut_char let name:str rest:str in
                        t name _sqd_column let k in
                            k 0 < if
                                t.name@ name "the file's table %s has no column %s: tables_ready adds it" sprintf _sqd_misfit
                            end
                            vs.items@ k SqValue.size * + old i SqValue.size * + SqValue.size memcpy 2drop
                        end
                        rest left!
                    end
                end
            end
        end
    end
end

# A row with the fields of r: its rowid.
[*, db:Sqlite, table:str, cols:str, r:ptr | put:ptr(SqValues ptr -> )] -> [* | rowid:int]
word _sqd_add
    let db:Sqlite table:str cols:str r put in
        sq_values_new db _sqd_begin let vs:SqValues own in
            defer vs sq_values_free end
            defer on-failure db own _sqd_undo end
            vs r put call
            db table _sq_find_table cols vs _sqd_order
            db table vs sq_insert
            db own _sqd_done
        end
    end
end

# The row with r's key (key's values; 0: the rowid) gets the fields of r.
[*, db:Sqlite, table:str, cols:str, r:ptr, put:ptr(SqValues ptr -> ), key:ptr(SqValues ptr -> ) | rowid:int] -> [* | there:bool]
word _sqd_save
    let db:Sqlite table:str cols:str r put key rowid in
        sq_values_new sq_values_new db _sqd_begin let vs:SqValues ks:SqValues own in
            defer vs sq_values_free ks sq_values_free end
            defer on-failure db own _sqd_undo end
            vs r put call
            db table _sq_find_table cols vs _sqd_order
            key as int if ks r key call db table ks vs sq_update_key else db table rowid vs sq_update end
            db own _sqd_done
        end
    end
end

# The first values of the row i: a key.
[*, ks:SqValues, q:SqSelect, i:int | keys:int] -> [*]
word _sqd_key
    let ks:SqValues q:SqSelect i keys in
        ks sq_values_clear
        keys for k in ks q i k sq_select_value _sq_add_value end
    end
end

# Deletes the rows whose keys q gives.  One that another of them names (REFERENCES) can only
# go after that one, so what is refused is tried again as long as others went.
[*, db:Sqlite, table:str, q:SqSelect, ks:SqValues | keys:int] -> [*]
word _sqd_delete
    let db:Sqlite table:str q:SqSelect ks:SqValues keys in
        q sq_select_rows dup 1 + strbuf_new let n gone in
            defer gone strbuf_free end
            n for gone 0 strbuf_append_char drop end
            n 0 let left why in
                defer why if why err_free end end
                begin
                    left let before in
                        n for i in
                            gone strbuf_data i + u8@ if continue end
                            try
                                keys if ks q i keys _sqd_key db table ks sq_delete_key else db table q i 0 sq_select_int sq_delete end drop
                                gone strbuf_data i + 1 u8!  -1 left+!
                            catch let e in
                                why if why err_free end  e why!
                                e err_code SQ_CONSTRAINT != if 0 why! e throw end
                            end end
                        end
                        left 0 == if ret end
                        left before == if why 0 why! throw end
                    end
                again
            end
        end
    end
end

# What an UPDATE or DELETE does, sql being the SELECT of the rows' keys (keys
# columns, 0: the rowid) and of the new values of the columns cols names ("": the
# rows go): how many rows.
[*, db:Sqlite, vs:SqValues, sql:str, table:str, cols:str | keys:int] -> [* | n:int]
word _sqd_change
    let db:Sqlite vs:SqValues sql:str table:str cols:str keys in
        sq_values_new sq_values_new db _sqd_begin let ks:SqValues new:SqValues own in
            defer ks sq_values_free new sq_values_free end
            defer on-failure db own _sqd_undo end
            db vs sql 0 _sqd_run keys 1 max let q:SqSelect first in
                defer q sq_select_free end
                q sq_select_rows let n in
                    cols.len if
                        n for i in
                            new sq_values_clear
                            q.width@ first - for k in new q i first k + sq_select_value _sq_add_value end
                            db table _sq_find_table cols new _sqd_order
                            keys if ks q i keys _sqd_key db table ks new sq_update_key else db table q i 0 sq_select_int new sq_update end drop
                        end
                    else db table q ks keys _sqd_delete end
                    n
                end
            end
            db own _sqd_done
        end
    end
end

# ---------------------------------------------------------------------------
#  While the program runs: the file's tables
# ---------------------------------------------------------------------------

# Makes the table when the file has none of that name, else the columns it does not
# have.  columns: a line for each, as in a CREATE TABLE.
[*, db:Sqlite, name:str, create:str | columns:str] -> [*]
word _sqd_table
    let db:Sqlite name:str create:str columns:str in
        db name _sq_named 0 == if db create sq_define drop ret end
        columns let left:str in
            while left.len do
                left '\n' cut_char let line:str rest:str in
                    rest left!
                    line.ptr 1 + line.len 1 - '"' cut_char let col:str def:str in
                        db name _sq_find_table let t:SqTable in
                            t col _sqd_column let k in
                                k 0 < if
                                    def " NOT NULL" contains? def " REFERENCES " contains? and and-if t _sqd_rows? end if
                                        name col "the new column %s.%s names a row of another table, and the rows that are there cannot: note it `null`" sprintf _sqd_misfit
                                    end
                                    db name line sq_add_column
                                else
                                    def trim ' ' cut_char 2drop sq_affinity t k sq_column_at SqColumn.affinity@ != if
                                        name col "the column %s.%s is of another type in the file" sprintf _sqd_misfit
                                    end
                                    def " COLLATE NOCASE" contains? t k sq_column_at SqColumn.collation_name@ "NOCASE" streq_ci != if
                                        name col "the column %s.%s and the one in the file do not both have `nocase`" sprintf _sqd_misfit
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

[* | t:SqTable] -> [* | bool]
word _sqd_rows? sq_rows_of let c:SqRows in defer c sq_rows_free end c sq_next end end

[* | msg:str] -> [*]
word _sqd_misfit let msg:str in SQ_MISUSE msg err_copy msg str_free throw end end
noreturn

[*, db:Sqlite, name:str | create:str] -> [*]
word _sqd_index
    let db:Sqlite name:str create:str in db name _sq_index_named 0 == if db create sq_define drop end end
end

# ---------------------------------------------------------------------------
#  Statements (used while a program is compiled)
# ---------------------------------------------------------------------------

# Where the statement's next part begins and ends, from at on: a name, a number, a sign, a text
# or name in quotes, or what is in ( ).  start is s.len at the end.
[*, s:str | at:int] -> [*, start:int | end:int]
word _sqd_part
    let s:str i in
        begin
            while i s.len < and-if s.ptr i + u8@ ' ' <= end do 1 i+! end
            i s.len < and-if s.ptr i + s.len i - "--" starts_with? end if
                while i s.len < and-if s.ptr i + u8@ '\n' != end do 1 i+! end
            else break end
        again
        i let start in
            i s.len >= if s.len s.len ret end
            s.ptr i + u8@ let c in
                c '(' == if
                    1 i+!
                    begin
                        s i _sqd_part let a b in
                            a s.len >= if s.len i! break end
                            b i!
                            s.ptr a + u8@ ')' == if break end
                        end
                    again
                elif c is? ['\'' | '"' | '`' | '['] if
                    c '[' == if ']' c! end
                    1 i+!
                    begin
                        i s.len >= if break end
                        s.ptr i + u8@ c == if
                            1 i+!
                            i s.len < and-if s.ptr i + u8@ c == c ']' != and end if 1 i+! else break end
                        else 1 i+! end
                    again
                elif c _sqd_of_name? if
                    while i s.len < and-if s.ptr i + u8@ _sqd_of_name? end do 1 i+! end
                else 1 i+! end
            end
            start i
        end
    end
end

[* | c:int] -> [* | bool]
word _sqd_of_name?
    let c in c 128 >= c '_' == or c '$' == or c '0' >= c '9' <= and or c 32 bor 'a' >= c 32 bor 'z' <= and or end
end

# The text of a string literal as the compiler makes it of a query's: without its quotes, \" and
# \\ are " and \, {{ is { (a new string).
[* | s:str] -> [* | s:str]
word _sqd_unquoted
    let s:str in
        s.len strbuf_new 1 let sb i in
            while i s.len 1 - < do
                s.ptr i + u8@ dup '\\' == swap '{' == s.ptr i + 1 + u8@ '{' == and or if 1 i+! end
                sb s.ptr i + u8@ strbuf_append_char sb!  1 i+!
            end
            sb strbuf_detach
        end
    end
end

# Which character of the literal byte n of its text is.
[*, s:str | n:int] -> [* | at:int]
word _sqd_place
    let s:str n in
        1 1 let i at in
            while n 0 > i s.len 1 - < and do
                s.ptr i + u8@ dup '\\' == swap '{' == s.ptr i + 1 + u8@ '{' == and or if 1 i+! 1 at+! end
                1 i+!  -1 n+!
                s.ptr i + u8@ 0xc0 band 0x80 != if 1 at+! end
            end
            at
        end
    end
end

# Where in the statement an error of the parser is ("line L:C: ..."): what is wrong, and
# the byte, -1 when it does not say.
[*, sql:str | msg:str] -> [*, msg:str | at:int]
word _sqd_error_at
    let sql:str msg:str in
        msg "line " starts_with? not if msg "the program: " starts_with? if msg.ptr 13 + msg.len 13 - else msg end -1 ret end
        msg.ptr 5 + msg.len 5 - ':' cut_char let line:str rest:str in
            rest ':' cut_char let col:str text:str in
                line parse_int drop col parse_int drop 0 let l c at in
                    while l 1 > do sql.ptr at + sql.len at - '\n' index_of_byte 1 + at+! -1 l+! end
                    text ltrim at c + 1 -
                end
            end
        end
    end
end

# The name without its quotes.
[* | s:str] -> [* | s:str]
word _sqd_bare
    let s:str in s.len 2 >= and-if s.ptr u8@ is? ['"' | '`' | '['] end if s.ptr 1 + s.len 2 - else s end end
end

# What the statement does (0 a SELECT, 1 an UPDATE, 2 a DELETE, 3 something else),
# to which table, and where what follows the table's name begins.
[* | s:str] -> [*, how:int, table:str | at:int]
word _sqd_kind_of
    let s:str in
        s 0 _sqd_part let a b in
            s.ptr a + b a - let first:str in
                first "select" streq_ci if 0 "" 0 ret end
                first "update" streq_ci if 1 elif first "delete" streq_ci if s b _sqd_part b! drop 2 else 3 "" 0 ret end
            end
            s b _sqd_part let from to in s.ptr from + to from - _sqd_bare to end
        end
    end
end

# The SELECT of the rows an UPDATE or DELETE is about: its results are keys (as they stand in a
# SELECT), then each new value.  sb gets it, and cols the names of the columns
# that change ("a,b").  nulls (",a,b,") names those where 0 and "" are NULL.
# problem says what is not understood.
[*, s:str, how:int, at:int, keys:str, nulls:str, sb:ptr | cols:ptr] -> [* | problem:str]
word _sqd_as_select
    let s:str how at keys:str nulls:str sb cols in
        s 0 _sqd_part nip let table in
            how 2 == if s table _sqd_part nip table! end
            sb "SELECT " strbuf_append keys strbuf_append sb!
            s at _sqd_part let a b in
                how 1 == if
                    s.ptr a + b a - "set" streq_ci not if "SET is expected after the table's name" ret end
                    begin
                        s b _sqd_part let c d in
                            s d _sqd_part let e f in
                                f e - 1 != or-if s.ptr e + u8@ '=' != end if "SET is followed by column = value, ..." ret end
                                s.ptr c + d c - _sqd_bare let name:str in
                                    f f f let from to end_ in
                                        begin
                                            s to _sqd_part b! a!
                                            a s.len >= if break end
                                            s.ptr a + b a - let x:str in x "," streq x "where" streq_ci or x ";" streq or end if break end
                                            b to! b end_!
                                        again
                                        s.ptr from + end_ from - trim let value:str in
                                            value.len 0 == if "a value is missing after =" ret end
                                            cols strbuf_len if cols ',' strbuf_append_char cols! end
                                            cols name strbuf_append cols!
                                            nulls "," contains? and-if nulls name _sqd_listed? end let empty in
                                                sb empty if ", nullif(nullif(" else ", (" end strbuf_append value strbuf_append
                                                empty if ", 0), '')" else ")" end strbuf_append sb!
                                            end
                                        end
                                    end
                                end
                            end
                        end
                        a s.len < and-if s.ptr a + u8@ ',' == end not if break end
                    again
                end
                sb " FROM " strbuf_append s.ptr table + at table - trim strbuf_append sb!
                a s.len < if
                    s.ptr a + b a - "where" streq_ci not if "WHERE is expected here, or nothing" ret end
                    sb ' ' strbuf_append_char s.ptr a + s.len a - strbuf_append drop
                end
                ""
            end
        end
    end
end

# ",a,b," has the name.
[*, list:str | name:str] -> [* | bool]
word _sqd_listed?
    let left:str name:str in
        while left.len do
            left ',' cut_char let one:str rest:str in one name streq_ci if 1 ret end rest left! end
        end
        0
    end
end

# The statement read with the tables of db, for so many values: what is wrong with it, or "".
[*, db:Sqlite, sql:str | asked:int] -> [*, q:SqSelect | problem:str]
word _sqd_read
    sq_values_new let db:Sqlite sql:str asked vs:SqValues in
        asked for vs sq_add_null end
        db sql vs _sq_select_new let q:SqSelect in
            try q _sq_select_read q "" catch let e:ptr in q e err_msg str_copy end end
        end
    end
end

# What is compared with what in it: the two nodes of each comparison, one after the other.
[* | q:SqSelect] -> [* | pairs:List(SqSelectNode)]
word _sqd_compared
    16 da_new let q:SqSelect out:List(SqSelectNode) in
        q.inners@ da_len for i in
            q.inners@ i da_get _sqd_compared let more:List(SqSelectNode) in
                more da_len for k in out more k da_get da_push out! end
                more da_free
            end
        end
        out q.results@ _sqd_compared_in q.where@ _sqd_compared_in q.groups@ _sqd_compared_in
        q.having@ _sqd_compared_in q.orders@ _sqd_compared_in out!
        q.sources@ da_len for i in
            q.sources@ i da_get let s:SqSelectSource in out s.on@ _sqd_compared_in out! end
        end
        out
    end
end

[*, out:List(SqSelectNode) | n:SqSelectNode] -> [* | out:List(SqSelectNode)]
word _sqd_compared_in
    let out:List(SqSelectNode) n:SqSelectNode in
        n 0 == if out ret end
        n.op@ match
            [SqSelectOp.eq | SqSelectOp.ne | SqSelectOp.lt | SqSelectOp.le | SqSelectOp.gt | SqSelectOp.ge | SqSelectOp.is | SqSelectOp.isnot] =>
                out n.a@ da_push n.b@ da_push out!
            [SqSelectOp.between] => out n.a@ da_push n.b@ da_push n.a@ da_push n.c@ da_push out!
            [SqSelectOp.among] =>
                n.inner@ if out n.a@ da_push n.inner@ SqSelect.results@ SqSelectNode.list@ da_push out! end
                n.list@ let x:SqSelectNode in while x do out n.a@ da_push x da_push out! x.next@ x! end end
            [_] =>
        end
        out n.a@ _sqd_compared_in n.b@ _sqd_compared_in n.c@ _sqd_compared_in out!
        n.list@ let x:SqSelectNode in while x do out x _sqd_compared_in out! x.next@ x! end end
        out
    end
end

# What a node is: the column name of table (its name in the file), or the value
# asked for by the ? of that number (from 1), or neither ("" and 0).
[*, q:SqSelect | n:SqSelectNode] -> [*, table:str, name:str | asked:int]
word _sqd_node
    let q:SqSelect n:SqSelectNode in
        begin
            n 0 == if "" "" 0 ret end
            n.asked@ if "" "" n.asked@ ret end
            n.op@ match
                [SqSelectOp.column] => n.home@ SqTable.name@ n.name@ 0 ret
                [SqSelectOp.outer] => n.outer@ n!
                [SqSelectOp.inner] => n.exists@ if "" "" 0 ret end n.inner@ SqSelect.results@ SqSelectNode.list@ n!
                [SqSelectOp.collate] => n.a@ n!
                [SqSelectOp.call] => n.fn@ SqSelectFn.nullif == if n.list@ n! else "" "" 0 ret end
                [_] => "" "" 0 ret
            end
        again
    end
end

# The statement with each * written out as the columns it stands for.
[*, q:SqSelect | sql:str] -> [* | sql:str]
word _sqd_starless
    let q:SqSelect sql:str in
        sql.len 256 + strbuf_new q.results@ SqSelectNode.list@ 0 0 let sb n:SqSelectNode at last in
            while n do
                # (what * stands for has the text of the *)
                n.text@ let text:str in
                    n.op@ SqSelectOp.column == and-if text.len and-if text.ptr text.len + 1 - u8@ '*' == end end if
                        text.ptr last == if sb ", " strbuf_append sb!
                        else
                            text.ptr last!
                            text.ptr q.sql@ drop - let place in
                                sb sql.ptr at + place at - strbuf_append sb!
                                place text.len + at!
                            end
                        end
                        q.sources@ n.source@ da_get let s:SqSelectSource in
                            sb '"' strbuf_append_char s.alias@ strbuf_append "\".\"" strbuf_append n.name@ strbuf_append '"' strbuf_append_char sb!
                        end
                    end
                end
                n.next@ n!
            end
            sb sql.ptr at + sql.len at - strbuf_append strbuf_detach
        end
    end
end

# A table of the program's added to a db that is no file.
[*, db:Sqlite | create:str] -> [*]
word _sqd_declare
    let db:Sqlite create:str in
        create.len 4 * 4096 + arena_new_heap let ar in
            ar ar create arena_strdup 4 _sq_table_read let t:SqTable in
                db t.db!
                db.tables@ 0 == if 8 da_new db.tables! end
                db.tables@ t da_push db.tables!
            end
        end
    end
end

# The db that has these tables: none yet.
[*] -> [* | db:Sqlite]
word _sqd_nowhere -1 as Fd "the program" _sq_new let db:Sqlite in 1 db.holds! db end end

# What the result's column i is called.
[*, q:SqSelect | i:int] -> [* | name:str]
word _sqd_result_name let q:SqSelect i in q.names@ i strlist_get end end

[*, q:SqSelect | i:int] -> [* | n:SqSelectNode]
word _sqd_result
    let q:SqSelect i in
        q.results@ SqSelectNode.list@ let n:SqSelectNode in i for n.next@ n! end n end
    end
end

# ---------------------------------------------------------------------------
#  While a program is compiled
# ---------------------------------------------------------------------------
#
# A table is a map: tok (its name's token), name (in SQL), type, fields (maps:
# name kind class null? nocase? ref), key (a list of names), rowid?, indexes (maps: name cols unique?)
# and refs (maps: tok table fields).  A query is a map: tok, sql (its text, a ? for each
# value; the type of one is stored as "sqlite-kind \"QUERY VALUE\""), number, values (their tokens), count, result, pieces (of
# the text, maps: tok, and at, where in sql it begins, in bytes) and at (its first word's token).

[*, msg:any | tok:any] -> [*]
word __st-fail
    let msg tok in
        "error" "sql-invalid" "ct_diagnostic" nil msg tok token-origin list-new
        diagnostic-new ct-diagnostic-raise
    end
end
compile-only

[*, map:any | key:any] -> [* | value:any]
word __st-get map-get drop end
compile-only

# The strings from the nil on, joined.
[*, nil:any, parts ... | last:any] -> [* | text:any]
word __st-join
    "" let out in
        begin
            dup nil? if drop break end
            out string-append out!
        again
        out
    end
end
compile-only

# The text's tokens, made at tok, added to out.
[*, out:any, text:any | tok:any] -> [*]
word __st-code
    let out text tok in
        text "<sqlite/tables.sl>" ct-tokenizer-run let toks in
            toks list-length for i in out tok toks i list-get token-lexeme token-with-lexeme list-append drop end
        end
    end
end
compile-only

# The text as a string literal.
[* | text:any] -> [* | text:any]
word __st-quoted
    let s in nil "\"" s "\\" "\\\\" string-replace "\"" "\\\"" string-replace "\n" "\\n" string-replace "\t" "\\t" string-replace "\"" __st-join end
end
compile-only

# This file's name for a type (it has a prefix after an import as P).
[*] -> [* | name:any]
word __st-db `Sqlite` syntax>list 0 list-get token-lexeme end
compile-only

[*] -> [* | name:any]
word __st-vals `SqValues` syntax>list 0 list-get token-lexeme end
compile-only

# A name without what an import as P or a private block put before it.
[* | name:any] -> [* | name:any]
word __st-plain "." string-split list-last ":" string-split list-last end
compile-only

# What a value of the type is in a file: "int", "real" or "text", nil for none.
[* | kind:any] -> [* | class:any]
word __st-class
    let k in
        k nil? if nil ret end
        k "str" string-equal? if "text" ret end
        k "float" string-equal? if "real" ret end
        k ct-kind-info let i in
            i nil? if nil ret end
            i "form" __st-get "any" string-equal? if nil ret end
            i "base" __st-get let b in
                k "int" string-equal? b "int" string-equal? or if "int" ret end
                b "float" string-equal? if "real" ret end
            end
        end
        nil
    end
end
compile-only

# The word that adds a value of that class to a list, with what is needed before it.
[*, class:any | null?:any] -> [* | code:any]
word __st-adds
    let c nullable in
        c "text" string-equal? if "sq_add_text" "_sqd_add_text0"
        elif c "real" string-equal? if "sq_add_real" "_sqd_add_real0"
        else "as int sq_add_int" "as int _sqd_add_int0" end
        nullable if nip else drop end
    end
end
compile-only

# The value of that class in the result's column i, for a value of the type.
[*, class:any, kind:any | i:int] -> [* | code:any]
word __st-takes
    let c kind i in
        nil " " i int>string
        c "text" string-equal? if " sq_select_text _sqd_text"
        elif c "real" string-equal? if " sq_select_real"
        elif kind "int" string-equal? if " sq_select_int"
        else " sq_select_int as " kind string-append end
        __st-join
    end
end
compile-only

# The struct's description, nil without one.
[* | name:any] -> [* | type:any]
word __st-struct
    let name in
        # (all are made anew each time they are asked for: one is looked for once)
        "sqlite-struct " name string-append let key in
            key nil ct-store-get-or let known in known nil? not if known ret end end
            ct-program-types let all in
                all list-length for i in
                    all i list-get let t in
                        t "name" __st-get name string-equal? and-if t "form" __st-get "struct" string-equal? end if key t ct-store-set t ret end
                    end
                end
            end
        end
        nil
    end
end
compile-only

# The first map of the list whose value of key is that one, nil without one.
[*, list:any, key:any | value:any] -> [* | map:any]
word __st-find
    let l key v in
        l list-length for i in l i list-get key __st-get v string-equal? if l i list-get ret end end
        nil
    end
end
compile-only

[*, l:any | sep:any] -> [* | text:any]
word __st-names
    let l sep in
        list-new let out in
            l list-length for i in out nil "\"" l i list-get "\"" __st-join list-append drop end
            out sep string-join
        end
    end
end
compile-only

# ---- table -----------------------------------------------------------------------

[*, table:any, name:any | tok:any] -> [* | field:any]
word __st-field
    let t name tok in
        t "fields" __st-get "name" name __st-find let f in
            f nil? if nil t "type" __st-get " has no field " name __st-join tok __st-fail end
            f
        end
    end
end
compile-only

# The names of fields a line has from its token i on.
[*, table:any, line:any | i:int] -> [* | names:any]
word __st-fields
    list-new let t line i out in
        i line list-length >= if line 0 list-get let at in nil at token-lexeme " needs the name of a field" __st-join at __st-fail end end
        while i line list-length < do
            line i list-get let tok in t tok token-lexeme tok __st-field drop out tok token-lexeme list-append drop end
            1 i+!
        end
        out
    end
end
compile-only

[*, table:any, names:any | key:any] -> [*]
word __st-mark
    let t names key in
        names list-length for i in t "fields" __st-get "name" names i list-get __st-find key 1 map-set drop end
    end
end
compile-only

# One line of a table.
[*, table:any | line:any] -> [*]
word __st-line
    let t line in
        line 0 list-get dup token-lexeme let at what in
            what "key" string-equal? if
                t "key" __st-get nil? not if "this table has a key already" at __st-fail end
                t "key" t line 1 __st-fields map-set drop
            elif what "unique" string-equal? if
                t line 1 __st-fields let names in
                    t "indexes" __st-get map-new
                    "name" nil t "name" __st-get "_" names "_" string-join "_unique" __st-join map-set
                    "cols" names "," __st-names map-set "unique?" 1 map-set list-append drop
                end
            elif what "index" string-equal? if
                list-new list-new 1 let cols names i in
                    line list-length 2 < if "index needs the name of a field" at __st-fail end
                    while i line list-length < do
                        line i list-get dup token-lexeme let tok name in
                            name "desc" string-equal? names list-empty? not and if
                                cols -1 cols list-last " DESC" string-append list-set drop
                                names -1 names list-last "_desc" string-append list-set drop
                            else
                                t name tok __st-field drop
                                cols nil "\"" name "\"" __st-join list-append drop
                                names name list-append drop
                            end
                        end
                        1 i+!
                    end
                    t "indexes" __st-get map-new
                    "name" nil t "name" __st-get "_" names "_" string-join __st-join map-set
                    "cols" cols "," string-join map-set "unique?" 0 map-set list-append drop
                end
            elif what "nocase" string-equal? if
                t t line 1 __st-fields "nocase?" __st-mark
                line list-length 1 - for i in
                    t line i 1 + list-get token-lexeme at __st-field "class" __st-get "text" string-equal? not if "nocase is for texts" line i 1 + list-get __st-fail end
                end
            elif what "null" string-equal? if t t line 1 __st-fields "null?" __st-mark
            elif what "references" string-equal? if
                line list-length 3 < if "references TABLE FIELD ...: the fields that name a row of it" at __st-fail end
                t "refs" __st-get map-new "tok" line 1 list-get map-set "table" line 1 list-get token-lexeme __st-plain map-set "fields" t line 2 __st-fields map-set list-append drop
            else
                nil "a line of a table starts with key, unique, index, nocase, null or references, not " what __st-join at __st-fail
            end
        end
    end
end
compile-only

# The field as a table's map has it.
[*, field:any | tok:any] -> [* | field:any]
word __st-column
    let f tok in
        f "kind" __st-get dup nil? or-if dup "any" string-equal? end if drop "int" end let kind in
            f "array?" __st-get dup nil? if drop 0 end let array in
                array not if kind __st-class else nil end let class in
                    class nil? if
                        nil "the field " f "name" __st-get " is of no type a table has: a number, a float, a bool, an enum or a str" __st-join tok __st-fail
                    end
                    map-new "name" f "name" __st-get map-set "kind" kind map-set "class" class map-set
                end
            end
        end
    end
end
compile-only

# The column's line in a CREATE TABLE.
[*, table:any | field:any] -> [* | text:any]
word __st-define
    let t f in
        f "class" __st-get dup "text" string-equal? if drop "TEXT" "''" elif "real" string-equal? if "REAL" "0.0" else "INTEGER" "0" end let type zero in
            t "key" __st-get f "name" __st-get list-contains? let key in
                nil "\"" f "name" __st-get "\" " type
                key t "rowid?" __st-get and if " PRIMARY KEY AUTOINCREMENT"
                elif f "null?" map-has? if ""
                elif key if " NOT NULL"
                else " NOT NULL DEFAULT " zero string-append end
                f "nocase?" map-has? if " COLLATE NOCASE" else "" end
                "" t "refs" __st-get let refs in
                    refs list-length for i in
                        refs i list-get let r in
                            r "fields" __st-get let rf in
                                rf list-length 1 == and-if rf 0 list-get f "name" __st-get string-equal? end if
                                    drop nil " REFERENCES \"" r "table" __st-get "\"" __st-join
                                end
                            end
                        end
                    end
                end
                __st-join
            end
        end
    end
end
compile-only

# The words of a table.
[*, table:any | out:any] -> [*]
word __st-words
    let t out in
        t "tok" __st-get dup token-lexeme t "type" __st-get t "fields" __st-get t "key" __st-get t "rowid?" __st-get
        let tok name type fields key rowid in
            t "name" __st-get __st-quoted list-new let sql cols in
                fields list-length for i in cols fields i list-get "name" __st-get list-append drop end
                cols "," string-join __st-quoted cols!
                # its values, in the order of the fields
                out nil "word " name "._put let _v:SqValues _r:" type " in" __st-join tok __st-code
                fields list-length for i in
                    fields i list-get let f in
                        out nil " _v _r." f "name" __st-get "@ " f "class" __st-get f "null?" map-has? rowid key f "name" __st-get list-contains? and or __st-adds __st-join tok __st-code
                    end
                end
                out "end end" tok __st-code
                nil name "._put" __st-join nil "[*, vs:" __st-vals " | r:" type "] -> [*]" __st-join ct-definition-set-kinds drop
                rowid not if
                    out nil "word " name "._key let _v:SqValues _r:" type " in" __st-join tok __st-code
                    key list-length for i in
                        t key i list-get tok __st-field let f in out nil " _v _r." f "name" __st-get "@ " f "class" __st-get f "null?" map-has? __st-adds __st-join tok __st-code end
                    end
                    out "end end" tok __st-code
                    nil name "._key" __st-join nil "[*, vs:" __st-vals " | r:" type "] -> [*]" __st-join ct-definition-set-kinds drop
                end
                # new, add, save
                out nil "word " name ".new _sqd_memory " type ".size arena_zalloc as " type " end" __st-join tok __st-code
                nil name ".new" __st-join nil "[*] -> [* | r:" type "]" __st-join ct-definition-set-kinds drop
                out nil "word " name ".add let _d:Sqlite _r:" type " in _d " sql " " cols " _r as ptr &" name "._put _sqd_add " __st-join tok __st-code
                rowid if
                    t key 0 list-get tok __st-field "kind" __st-get let kind in
                        out nil "as " kind " dup _r." key 0 list-get "! end end" __st-join tok __st-code
                        nil name ".add" __st-join nil "[*, db:" __st-db " | r:" type "] -> [* | " key 0 list-get ":" kind "]" __st-join ct-definition-set-kinds drop
                    end
                else
                    out "drop end end" tok __st-code
                    nil name ".add" __st-join nil "[*, db:" __st-db " | r:" type "] -> [*]" __st-join ct-definition-set-kinds drop
                end
                out nil "word " name ".save let _d:Sqlite _r:" type " in _d " sql " " cols " _r as ptr &" name "._put "
                rowid if nil "0 as ptr _r." key 0 list-get "@ as int" __st-join else nil "&" name "._key 0" __st-join end
                " _sqd_save end end" __st-join tok __st-code
                nil name ".save" __st-join nil "[*, db:" __st-db " | r:" type "] -> [* | there:bool]" __st-join ct-definition-set-kinds drop
                # delete, get (the values under names of ours: a field may be called as a word of L2)
                list-new list-new "" let args shown code in
                    key list-length for i in
                        t key i list-get tok __st-field let f in
                            args nil "_k" i int>string ":" f "kind" __st-get __st-join list-append drop
                            shown nil key i list-get ":" f "kind" __st-get __st-join list-append drop
                            nil code " _v _k" i int>string " " f "class" __st-get 0 __st-adds __st-join code!
                        end
                    end
                    out nil "word " name ".delete let _d:Sqlite " args " " string-join " in" __st-join tok __st-code
                    rowid if out nil " _d " sql " _k0 as int sq_delete" __st-join tok __st-code
                    else out nil " sq_values_new let _v:SqValues in defer _v sq_values_free end" code " _d " sql " _v sq_delete_key end" __st-join tok __st-code end
                    out " end end" tok __st-code
                    nil name ".delete" __st-join
                    nil "[*, db:" __st-db shown list-length 1 - for i in ", " shown i list-get end " | " shown list-last "] -> [* | there:bool]" __st-join ct-definition-set-kinds drop
                    # (get is a query, as one the program has)
                    `query` syntax>list 0 list-get token-lexeme let q in
                        out tok q token-with-lexeme list-append drop
                        out nil name ".get (" args ", " string-join ") -> " type __st-join tok __st-code
                        nil "\"SELECT * FROM \\\"" t "name" __st-get "\\\" WHERE \"" __st-join let text in
                            key list-length for i in
                                out tok nil i if "\" AND \"" else text end 0 -1 string-slice "\\\"" key i list-get "\\\" = \"" __st-join token-with-lexeme list-append drop
                                out nil "{ _k" i int>string " }" __st-join tok __st-code
                            end
                        end
                        out tok "\"\"" token-with-lexeme list-append drop
                        out tok "end" token-with-lexeme list-append drop
                    end
                end
            end
        end
    end
end
compile-only

# Whether the table of that name may be there already: a program built with --live is given
# its files again when they change.
ifdef L2_LIVE_SESSION
[* | name:any] -> [* | bool]
word __st-again? drop 1 end
elsedef
[* | name:any] -> [* | bool]
word __st-again? drop 0 end
endif
compile-only

# table NAME of STRUCT LINES end: see the top.
[*] -> [*]
word table
    ct-parser-current let at in
        ct-parser-definition nil? not if "table stands at the top level" at __st-fail end
        ct-parser-consume ct-parser-consume ct-parser-consume let name of type in
            of token-lexeme "of" string-equal? not if "a table is of a struct: table NAME of STRUCT" of __st-fail end
            type token-lexeme __st-struct let s in
                s nil? if nil "there is no struct " type token-lexeme " before this table" __st-join type __st-fail end
                "sqlite-tables" list-new ct-store-get-or let all in
                    name token-lexeme __st-plain let sql in
                        all "name" sql __st-find nil? not and-if name __st-again? not end if nil "there is a table " sql " already" __st-join name __st-fail end
                        map-new "tok" name map-set "name" sql map-set "type" type token-lexeme map-set
                        "indexes" list-new map-set "refs" list-new map-set
                    end
                    let t in
                        list-new s "fields" __st-get let fields from in
                            from list-length for i in fields from i list-get type __st-column list-append drop end
                            t "fields" fields map-set drop
                        end
                        # its lines
                        list-new -1 let line row in
                            begin
                                ct-parser-eof? if "this table has no end" name __st-fail end
                                ct-parser-consume let tok in
                                    tok token-line row == not tok token-lexeme "end" string-equal? or if
                                        line list-empty? not if t line __st-line list-new line! end
                                        tok token-line row!
                                        tok token-lexeme "end" string-equal? if break end
                                    end
                                    line tok list-append drop
                                end
                            again
                        end
                        t "key" __st-get nil? if
                            t "fields" __st-get "name" "id" __st-find nil? if "this struct has no field id: say which is the key, `key FIELD`" name __st-fail end
                            t "key" list-new "id" list-append map-set drop
                        end
                        t "key" __st-get let key in
                            t "rowid?" key list-length 1 == and-if t key 0 list-get name __st-field "class" __st-get "int" string-equal? end map-set drop
                        end
                        # (one that comes again takes the place of the first)
                        -1 all list-length for i in all i list-get "name" __st-get t "name" __st-get string-equal? if drop i end end let had in
                            had 0 < if all t list-append drop else all had t list-set drop end
                        end
                        "sqlite-tables" all ct-store-set
                        "sqlite-table-count" all list-length ct-store-set
                        list-new let out in
                            t out __st-words
                            out ct-parser-inject
                        end
                    end
                end
                `_sqlite-check` syntax>list ct-parser-inject-end
            end
        end
    end
end
immediate
compile-only

# ---- query -----------------------------------------------------------------------

# The text of a string literal of the query.
[* | tok:any] -> [* | text:any]
word __st-text
    token-lexeme _sqd_unquoted let a n in a n cells>string end
end
compile-only

# The token of that part of the statement, from one byte of it to another.
[*, m:any, from:int | to:int] -> [* | tok:any]
word __st-spot
    let m from to in
        m "pieces" __st-get let ps in
            nil let p in
                ps list-length for i in ps i list-get "at" __st-get from <= if ps i list-get p! end end
                p nil? if m "tok" __st-get ret end
                p "tok" __st-get p "at" __st-get let tok base in
                    tok token-lexeme from base - _sqd_place tok token-lexeme to base - _sqd_place
                    tok token-lexeme string-length 1 - min let a b in
                        a b < if tok a b token-slice else tok end
                    end
                end
            end
        end
    end
end
compile-only

# The same of the part that begins there.
[*, m:any | from:int] -> [* | tok:any]
word __st-spot-at
    let m from in
        m m "sql" __st-get from _sqd_part __st-spot
    end
end
compile-only

# The values in the ( ) after a query's name: their names and types.
[* | at:any] -> [*, names:any | kinds:any]
word __st-values
    list-new list-new let at names kinds in
        0 ct-parser-peek dup nil? if drop "" else token-lexeme end "(" string-equal? if
            ct-parser-consume drop
            "(" ")" ct-parser-collect-balanced not if "this ( has no )" at __st-fail end
            list-new let toks one in
                toks at "," token-with-lexeme list-append drop
                toks list-length for i in
                    toks i list-get let t in
                        t token-lexeme "," string-equal? if
                            one list-empty? not if
                                "" one list-length for j in one j list-get token-lexeme string-append end
                                ":" string-split let ps in
                                    ps list-length 2 < if nil "say the type of " ps 0 list-get ": " ps 0 list-get ":str" __st-join one 0 list-get __st-fail end
                                    names one 0 list-get ps 0 list-get token-with-lexeme list-append drop
                                    kinds ps 1 ps list-length list-slice ":" string-join list-append drop
                                end
                                list-new one!
                            end
                        else one t list-append drop end
                    end
                end
            end
        end
        names kinds
    end
end
compile-only

# After a value's code: adds it to the list under it, and notes its type.  The string
# after it says which query's it is and which one.
[*] -> [*]
word _query-value
    ct-parser-consume 0 ct-kind-top 1 ct-kind-top 2 ct-kind-top __st-vals let tok top under third base in
        under nil? not and-if under base string-equal? end if
            top nil? if "the type of this value is not known here: say it, {... as int}" tok __st-fail end
            top __st-class nil? if nil "a value is a number or a text, not a '" top "'" __st-join tok __st-fail end
            top
        elif third nil? not and-if third base string-equal? end if
            top nil? or-if top "int" string-equal? end under nil? or-if under "ptr" string-equal? end and not if
                "this leaves two values, and a { } gives one" tok __st-fail
            end
            "str"
        else "a { } gives one value, a number or a text, and this leaves something else" tok __st-fail nil end
        let kind in
            # (what is stored is a copy: a key of its own)
            "sqlite-kind " tok token-lexeme string-append kind ct-store-set
            list-new let out in out kind __st-class 0 __st-adds tok __st-code out ct-parser-inject end
        end
    end
end
immediate
compile-only

# query NAME(VALUES) -> RESULT, its text, end: see the top.
[*] -> [*]
word query
    ct-parser-current let at in
        ct-parser-definition nil? not if "query stands at the top level" at __st-fail end
        ct-parser-consume at __st-values list-new "" "" 0 list-new list-new list-new list-new let name names kinds result type sql n out first pieces vals in
            # (its result, up to the text)
            begin
                ct-parser-eof? if "this query has no end" name __st-fail end
                ct-parser-consume let t in
                    t token-lexeme "\"" string-starts-with? if first t list-append drop break end
                    t token-lexeme "end" string-equal? if "this query has no statement" name __st-fail end
                    result t list-append drop
                end
            again
            result list-empty? not if
                result 0 list-get token-lexeme "->" string-equal? not if "after the values comes -> and what the query gives, or nothing" result 0 list-get __st-fail end
                result list-length for i in i if type result i list-get token-lexeme string-append type! end end
                type "" string-equal? if "after -> comes what the query gives: List(STRUCT), STRUCT, int, str ..." result 0 list-get __st-fail end
            end
            # (each query is kept on its own: a list of them would be copied for each)
            "sqlite-query-count" 0 ct-store-get-or let number in
                out nil "word " name token-lexeme " let _db:Sqlite" __st-join name __st-code
                names list-length for i in out names i list-get nil names i list-get token-lexeme ":" kinds i list-get __st-join token-with-lexeme list-append drop end
                out "in sq_values_new let _v:SqValues in defer _v sq_values_free end" name __st-code
                first 0 list-get let t in
                    begin
                        t token-lexeme "end" string-equal? if break end
                        t token-lexeme "{" string-equal? if
                            "{" "}" ct-parser-collect-balanced drop let code in
                                code list-empty? if "a { } gives one value, and this is empty" t __st-fail end
                                1 n+! sql "?" string-append sql!
                                vals code 0 list-get list-append drop
                                out name "_v" token-with-lexeme list-append drop
                                out code list-extend drop
                                out t "_query-value" token-with-lexeme list-append drop
                                out code 0 list-get nil "\"" number int>string " " n int>string "\"" __st-join token-with-lexeme list-append drop
                            end
                        else
                            pieces map-new "tok" t map-set "at" sql string-utf8-length map-set list-append drop
                            sql t __st-text string-append sql!
                        end
                        ct-parser-eof? if "this query has no end" name __st-fail end
                        ct-parser-consume t!
                    again
                end
                out nil "_db _v " name token-lexeme "._run end end end" __st-join name __st-code
                nil type "" string-equal? if " -> [*]" else " -> [* | " type "]" end __st-join let gives in
                    nil name token-lexeme "._run" __st-join nil "[*, db:" __st-db " | vs:" __st-vals "]" gives __st-join ct-definition-set-kinds drop
                    name token-lexeme
                    names list-empty? if nil "[* | db:" __st-db "]" gives __st-join
                    else
                        nil "[*, db:" __st-db
                        names list-length for i in i 1 + names list-length == if " | " else ", " end names i list-get token-lexeme ":" kinds i list-get end
                        "]" gives __st-join
                    end
                    ct-definition-set-kinds drop
                end
                "sqlite-query-count" number 1 + ct-store-set
                map-new "tok" name map-set "sql" sql map-set "count" n map-set "number" number map-set "result" type map-set "pieces" pieces map-set "values" vals map-set
                let m in
                    m "at" m sql 0 _sqd_part drop __st-spot-at map-set drop
                    nil "sqlite-query " number int>string __st-join m ct-store-set
                end
                out ct-parser-inject
                `_sqlite-check` syntax>list ct-parser-inject-end
            end
        end
    end
end
immediate
compile-only

# ---- When all is read ----------------------------------------------------------------

# The CREATE TABLE, and its columns' lines, one after the other.
[* | table:any] -> [*, create:any | columns:any]
word __st-create
    let t in
        list-new t "fields" __st-get let lines fields in
            fields list-length for i in lines t fields i list-get __st-define list-append drop end
            lines "\n" string-join let columns in
                t "rowid?" __st-get not if lines nil "PRIMARY KEY(" t "key" __st-get "," __st-names ")" __st-join list-append drop end
                t "refs" __st-get let refs in
                    refs list-length for i in
                        refs i list-get let r in
                            r "fields" __st-get list-length 1 > if
                                lines nil "FOREIGN KEY(" r "fields" __st-get "," __st-names ") REFERENCES \"" r "table" __st-get "\"" __st-join list-append drop
                            end
                        end
                    end
                end
                nil "CREATE TABLE \"" t "name" __st-get "\"(\n    " lines ",\n    " string-join "\n)" t "rowid?" __st-get if "" else " WITHOUT ROWID" end __st-join
                columns
            end
        end
    end
end
compile-only

# Whether a value of one type can be compared with, or put where, the other is.
[*, a:any | b:any] -> [* | bool]
word __st-alike?
    let a b in
        a nil? b nil? or if 1 ret end
        a b string-equal? if 1 ret end
        a __st-class b __st-class let c d in
            c nil? d nil? or if 1 ret end
            c "text" string-equal? d "text" string-equal? or if c d string-equal? ret end
        end
        # (two types of its own each: a UserId is no RepoId)
        a ct-kind-info "form" __st-get b ct-kind-info "form" __st-get let c d in
            c "distinct" string-equal? c "enum" string-equal? or d "distinct" string-equal? d "enum" string-equal? or and not
        end
    end
end
compile-only

# The fields that name a row of another table: as many as its key has, of its types.
[*, tables:any | table:any] -> [*]
word __st-check-refs
    let all t in
        t "refs" __st-get let refs in
            refs list-length for i in
                refs i list-get let r in
                    all "name" r "table" __st-get __st-find let to in
                        to nil? if nil "there is no table " r "table" __st-get __st-join r "tok" __st-get __st-fail end
                        to "key" __st-get r "fields" __st-get let key own in
                            key list-length own list-length == not if
                                nil "a row of " to "name" __st-get " is named by " key ", " string-join __st-join r "tok" __st-get __st-fail
                            end
                            key list-length for k in
                                to key k list-get r "tok" __st-get __st-field "kind" __st-get
                                t own k list-get r "tok" __st-get __st-field "kind" __st-get
                                let a b in
                                    a b __st-alike? not if
                                        nil to "name" __st-get "." key k list-get " is a " a ", and " own k list-get " a " b __st-join r "tok" __st-get __st-fail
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
compile-only

# The type of a part of a statement (nil: not known) and what it is.
[*, m:any, tables:any, q:ptr | n:ptr] -> [*, kind:any | what:any]
word __st-node
    let m all q n in
        q as SqSelect n as SqSelectNode _sqd_node let ta tn na nn asked in
            asked if
                nil "sqlite-kind \"" m "number" __st-get int>string " " asked int>string "\"" __st-join ct-store-get drop let kind in kind nil "a value that is a " kind __st-join end
            else
                all "name" ta tn cells>string __st-find na nn cells>string let t name in
                    t nil? if nil ""
                    else
                        t "fields" __st-get "name" name __st-find let f in
                            f nil? if nil "" else f "kind" __st-get dup nil t "name" __st-get "." name ", a " __st-join swap string-append end
                        end
                    end
                end
            end
        end
    end
end
compile-only

[*, m:any, tables:any, q:ptr, a:ptr | b:ptr] -> [*]
word __st-check-pair
    let m all q a b in
        m all q a __st-node m all q b __st-node let ka wa kb wb in
            ka kb __st-alike? not if
                q as SqSelect a as SqSelectNode _sqd_node let ta tn na nn x in
                    q as SqSelect b as SqSelectNode _sqd_node let tb tm nb nm y in
                        nil wa ", is compared with " wb __st-join
                        x if m "values" __st-get x 1 - list-get elif y if m "values" __st-get y 1 - list-get else m "at" __st-get end
                        __st-fail
                    end
                end
            end
        end
    end
end
compile-only

# The token of the result i.
[*, m:any, q:ptr | i:int] -> [* | tok:any]
word __st-result-at
    let m q i in
        q as SqSelect i _sqd_result SqSelectNode.text@ q as SqSelect SqSelect.sql@ let a n b k in
            n if m a b - a b - n + __st-spot else m "at" __st-get end
        end
    end
end
compile-only

# The word that sets a struct's fields from a row, NAME._row, for the results of q.
[*, m:any, tables:any, q:ptr, type:any | out:any] -> [*]
word __st-row
    let m all q type out in
        m "tok" __st-get m "at" __st-get type __st-struct "fields" __st-get let tok at fields in
            tok token-lexeme map-new list-new let name got code in
                q as SqSelect SqSelect.width@ for i in
                    q as SqSelect i _sqd_result_name cells>string let col in
                        fields "name" col __st-find let f in
                            f nil? if nil "this gives `" col "`, and " type " has no field of that name (AS gives a result another)" __st-join m q i __st-result-at __st-fail end
                            got col map-has? if nil "two results are called `" col "`: only one can be " type "'s field (name the ones that are needed, AS gives another name)" __st-join m q i __st-result-at __st-fail end
                            got col 1 map-set drop
                            f at __st-column let c in
                                m all q q as SqSelect i _sqd_result __st-node let k what in
                                    k c "kind" __st-get __st-alike? not if nil what ", is the value of " type "." col ", a " c "kind" __st-get __st-join m q i __st-result-at __st-fail end
                                end
                                code nil " _q _i " c "class" __st-get c "kind" __st-get i __st-takes " _r." col "!" __st-join list-append drop
                            end
                        end
                    end
                end
                fields list-length for i in
                    fields i list-get "name" __st-get let f in
                        got f map-has? not if nil type "'s field " f " gets no value: this gives no `" f "`" __st-join at __st-fail end
                    end
                end
                out nil "word " name "._row let _q:SqSelect _i _r:" type " in" code "" string-join " end end" __st-join tok __st-code
                nil name "._row" __st-join nil "[*, q:" `SqSelect` syntax>list 0 list-get token-lexeme ", i:int | r:" type "] -> [*]" __st-join ct-definition-set-kinds drop
            end
        end
    end
end
compile-only

# NAME._run of a SELECT, read as q.
[*, m:any, tables:any, q:ptr | out:any] -> [*]
word __st-select
    let m all q out in
        m "tok" __st-get m "at" __st-get m "result" __st-get let tok at type in
            tok token-lexeme q as SqSelect dup SqSelect.sql@ _sqd_starless cells>string __st-quoted let name sql in
                type "" string-equal? if "say what this query gives: query NAME(...) -> List(STRUCT)" tok __st-fail end
                type "List(" string-starts-with? let many in
                    many if type 5 -1 string-slice else type end let one in
                        one __st-struct nil? not let whole in
                            whole if m all q one out __st-row
                            else
                                one __st-class nil? if nil "a query gives no " type ": List(STRUCT), STRUCT, List(int), or a number or a text" __st-join tok __st-fail end
                                many one __st-class "int" string-equal? not and if "a list is one of numbers or of a struct: List(STRUCT), its field being the result's name" tok __st-fail end
                                q as SqSelect SqSelect.width@ 1 == not if nil type " is one result, and this gives " q as SqSelect SqSelect.width@ int>string __st-join at __st-fail end
                                m all q q as SqSelect 0 _sqd_result __st-node let k what in
                                    k one __st-alike? not if nil what ", is what this gives, and the query says " one __st-join m q 0 __st-result-at __st-fail end
                                end
                            end
                            out nil "word " name "._run let _d:Sqlite _v:SqValues in _d _v " sql
                            whole if
                                " " one ".size &" name "._row " many if "_sqd_list" else "_sqd_first" end " as " type
                            elif many if " _sqd_ints as " type
                            else
                                one __st-class dup "text" string-equal? if drop " _sqd_str"
                                elif "real" string-equal? if " _sqd_real"
                                else " _sqd_int as " type end
                            end
                            " end end" __st-join tok __st-code
                        end
                    end
                end
            end
        end
    end
end
compile-only

# A query looked at with the program's tables, and its NAME._run.
[*, m:any, tables:any, db:ptr | out:any] -> [*]
word __st-check-query
    let m all db out in
        m "tok" __st-get m "at" __st-get m "sql" __st-get let tok at sql in
            sql _sqd_kind_of let how ta tn from in
                how 3 == if "a query is a SELECT, an UPDATE or a DELETE FROM (TABLE.add makes a row)" at __st-fail end
                256 strbuf_new 64 strbuf_new nil let sb cols t in
                    how if
                        all "name" ta tn cells>string __st-find t!
                        t nil? if nil "there is no table " ta tn cells>string __st-join at __st-fail end
                        "" t "fields" __st-get let nulls fields in
                            fields list-length for i in fields i list-get let f in f "null?" map-has? if nil nulls "," f "name" __st-get __st-join nulls! end end end
                            sql how from t "rowid?" __st-get if "rowid" else t "key" __st-get "," __st-names end nulls sb cols _sqd_as_select cells>string
                            let problem in problem "" string-equal? not if problem at __st-fail end end
                        end
                        sb strbuf_str cells>string sql!
                    end
                    db as Sqlite sql m "count" __st-get _sqd_read let q pa pn in
                        pn if
                            sql pa pn _sqd_error_at let ea en from in
                                ea en cells>string how 0 == from 0 >= and if m from __st-spot-at else at end __st-fail
                            end
                        end
                        q as SqSelect SqSelect.asked@ m "count" __st-get == not if "a value of a query is written {value}, not ?" at __st-fail end
                        q as SqSelect _sqd_compared let pairs in
                            pairs da_len 2 / for i in m all q pairs i 2 * da_get pairs i 2 * 1 + da_get __st-check-pair end
                        end
                        how 0 == if m all q out __st-select
                        else
                            t "rowid?" __st-get if 0 else t "key" __st-get list-length end cols strbuf_str cells>string let keys names in
                                names "" string-equal? not if
                                    names "," string-split let ns in
                                        ns list-length for i in
                                            t ns i list-get at __st-field "kind" __st-get
                                            m all q q as SqSelect keys 1 max i + _sqd_result __st-node
                                            let want k what in
                                                want k __st-alike? not if nil what ", is the new value of " ns i list-get ", a " want __st-join at __st-fail end
                                            end
                                        end
                                    end
                                end
                                m "result" __st-get let type in
                                    type "" string-equal? type "int" string-equal? or not if "an UPDATE or DELETE gives an int, how many rows, or nothing" tok __st-fail end
                                    out nil "word " tok token-lexeme "._run let _d:Sqlite _v:SqValues in _d _v " sql __st-quoted " " t "name" __st-get __st-quoted " " names __st-quoted " " keys int>string
                                    " _sqd_change" type "" string-equal? if " drop" else "" end " end end" __st-join tok __st-code
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end
compile-only

# The word tables_ready.
[*, tables:any | out:any] -> [*]
word __st-ready
    let all out in
        all 0 list-get "tok" __st-get let at in
            out "word tables_ready let _d:Sqlite in _d _sqd_begin let _o in defer on-failure _d _o _sqd_undo end" at __st-code
            all list-length for i in
                all i list-get let t in
                    t __st-create let create columns in
                        out nil "_d " t "name" __st-get __st-quoted " " create __st-quoted " " columns __st-quoted " _sqd_table" __st-join at __st-code
                    end
                    t "indexes" __st-get let ixs in
                        ixs list-length for k in
                            ixs k list-get let ix in
                                out nil "_d " ix "name" __st-get __st-quoted " "
                                nil "CREATE " ix "unique?" __st-get if "UNIQUE " else "" end "INDEX \"" ix "name" __st-get "\" ON \"" t "name" __st-get "\"(" ix "cols" __st-get ")" __st-join __st-quoted
                                " _sqd_index" __st-join at __st-code
                            end
                        end
                    end
                end
            end
            out "_d _o _sqd_done 1 _d.foreign_keys! end end end" at __st-code
            "tables_ready" nil "[* | db:" __st-db "] -> [*]" __st-join ct-definition-set-kinds drop
        end
    end
end
compile-only

# The db the queries are read with, and how many of the n tables it has already.  It is kept from one check to the
# next: a program has many files with queries, and each time all tables were read again.
[* | n:int] -> [*, db:any | declared:int]
word __st-declared
    let n in
        "sqlite-db" 0 ct-store-get-or let db in
            0 let declared in
                db if db as Sqlite Sqlite.tables@ let l:List(SqTable) in l if l da_len declared! end end end
                # (tables that are not there any more: an evaluation that failed)
                db 0 == declared n > or if _sqd_nowhere as int db! 0 declared! "sqlite-db" db ct-store-set end
                db declared
            end
        end
    end
end
compile-only

# All queries looked at, when all tables are known.
[*] -> [*]
word _sqlite-check
    "sqlite-query-count" 0 ct-store-get-or "sqlite-checked" 0 ct-store-get-or let queries from in
        # (it is asked after each file; the tables are copied by reading them)
        from queries == and-if "sqlite-tables-checked" 0 ct-store-get-or "sqlite-table-count" 0 ct-store-get-or == end if ret end
        "sqlite-checked" queries ct-store-set "sqlite-tables-checked" "sqlite-table-count" 0 ct-store-get-or ct-store-set
        "sqlite-tables" list-new ct-store-get-or list-new let all out in
            all list-length __st-declared let db declared in
                all list-length declared - for i in
                    all i declared + list-get let t in
                        all t __st-check-refs
                        db t __st-create drop _sqd_declare
                    end
                end
                while from queries < do nil "sqlite-query " from int>string __st-join ct-store-get drop all db out __st-check-query 1 from+! end
                all list-empty? "sqlite-ready" ct-store-has? or not if "sqlite-ready" 1 ct-store-set all out __st-ready end
                out list-empty? not if out ct-parser-inject end
            end
        end
    end
end
immediate
compile-only

[*] -> [*]
word __st-forms-on
    "table NAME end" ct-parser-register-definition-form
    "table" ct-parser-register-block-opener
    "query NAME text" ct-parser-register-definition-form
    "query" ct-parser-register-block-opener
end
compile-only
compile-time __st-forms-on
