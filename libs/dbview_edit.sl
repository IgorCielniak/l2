# dbview_edit - changes to the rows of a SQLite file, collected in the memory
# and written all at once or not at all (the editing of `l2 dbview`,
# tools/l2dbview.sl)
#
#   dbe_new let e:DbEdits in
#       e c 2 v dbe_set                     # column 2 of the row that the walk c is on
#       e c dbe_delete drop                 # that row is to go
#       e t dbe_add let r:DbeRow in r 1 v dbe_put end     # a new row of the table t
#       e f dbe_try let notes in            # an error, or what is to be known; nothing is written
#           e f notes dbe_write             # writes it
#           notes dbe_notes_free
#       end
#       e dbe_free
#   end
#
# f is the file as it is open for reading (dbv_open).  Only dbe_try and
# dbe_write open it for writing, and close it again.  There is one change for
# a row, whatever was done to it.  It has the row's values from before: when
# the file has others then, another program wrote them, and nothing is
# written (DBE_CHANGED).  Both look, in the transaction: a try before is no
# promise.
#
# FOREIGN KEYS are treated as SQLite does it when a program does not turn
# them on: rows that refer to nothing are written, and nothing else is
# deleted or changed with them.  The notes of dbe_try say where that is so.
#
# A VALUE THAT IS TYPED (dbe_typed) is a text, of which the column makes what
# it makes in SQLite: `7` is a number in a column of numbers.  In a column
# without a type a number is one too.  Nothing is NULL in a column of
# numbers.  After a `=` it is an expression: `=NULL`, `='7'`, `=x'00ff'`,
# `=upper('a') || char(10)`.  dbe_plain gives what one would type.

import stdlib.sl
import dyn_arr.sl
import enum.sl
import except.sl
import float.sl
import fmt.sl
import hma.sl
import on_failure.sl
import str.sl
import strbuf.sl
import time.sl
import sqlite_write.sl
import dbview.sl
import dbview_sql.sl

const DBE_CHANGED -1200                 # another program changed what is to be changed
const DBE_WRONG -1201                   # a value that cannot be typed so
const DBE_LINE 4000                     # so long can a value be that is typed

const DBE_MOST 10000                    # changes at once,
const DBE_BYTES 268435456               # and bytes of the rows' values from before

const _DBE_LOOK 1000000000              # nanoseconds for all looks at what refers to what

enum DbeWhat changed added deleted end

struct DbeRow
    field what DbeWhat
    field table str
    field sql str               # the statement that made the table
    field cols i64
    field keyed i64             # 1: a table WITHOUT ROWID
    field rowid i64
    field place SqValues*       # its rowid, or its primary key's values; 0: a new row
    field old SqValues*         # its values, 0: a new row
    field now ptr               # for each column a list of one value, 0: it stays (or gets the default)
end

struct DbEdits
    field rows ptr              # a da of DbeRows
    field at i64                # after an error of dbe_try and dbe_write: the change it is about, or -1
    field bytes i64             # of the values from before
    field version i64           # another number after each change
end

#__dbe_fail [*, code:int | msg:str] -> [*]
# Throws an error; msg is a new string.
word __dbe_fail let code msg:str in code msg err_copy msg str_free end throw end
noreturn

# ---------------------------------------------------------------------------
#  The list
# ---------------------------------------------------------------------------

#dbe_new [*] -> [* | e:DbEdits]
word dbe_new
    DbEdits.size halloc as DbEdits let e:DbEdits in 8 da_new e.rows!  0 e.bytes!  -1 e.at!  1 e.version!  e end
end
must-use

#dbe_count [* | e:DbEdits] -> [* | n:int]
# How many rows are to be changed, added or deleted.
word dbe_count DbEdits.rows@ da_len end

#dbe_row [*, e:DbEdits | i:int] -> [* | r:DbeRow]
word dbe_row let e:DbEdits i in e.rows@ i da_get as DbeRow end end

#__dbe_bytes [* | r:DbeRow] -> [* | n:int]
word __dbe_bytes let r:DbeRow in r.old@ if r.old@ SqValues.bytes@ strbuf_len else 0 end end end

#__dbe_row_free [* | r:DbeRow] -> [*]
word __dbe_row_free
    let r:DbeRow in
        r.cols@ for i in r.now@ i 8 * + @ let vs:SqValues in vs if vs sq_values_free end end end
        r.now@ hfree
        r.place@ if r.place@ sq_values_free end
        r.old@ if r.old@ sq_values_free end
        r.table@ str_free r.sql@ str_free r hfree
    end
end

#dbe_undo [*, e:DbEdits | i:int] -> [*]
# Forgets change i.
word dbe_undo
    let e:DbEdits i in
        e i dbe_row let r:DbeRow in e.bytes@ r __dbe_bytes - e.bytes!  r __dbe_row_free end
        e.rows@ i da_remove 2drop
        e.version@ 1 + e.version!  -1 e.at!
    end
end

#dbe_clear [* | e:DbEdits] -> [*]
# Forgets all changes.
word dbe_clear let e:DbEdits in while e dbe_count do e e dbe_count 1 - dbe_undo end end end

#dbe_free [* | e:DbEdits] -> [*]
word dbe_free let e:DbEdits in e dbe_clear e.rows@ da_free e hfree end end

#__dbe_make [*, e:DbEdits, t:SqTable | what:DbeWhat] -> [* | r:DbeRow]
word __dbe_make
    let e:DbEdits t:SqTable what in
        e dbe_count DBE_MOST >= e.bytes@ DBE_BYTES > or if DBE_WRONG "so many changes are not kept: write these first" str_copy __dbe_fail end
        DbeRow.size halloc as DbeRow let r:DbeRow in
            r DbeRow.size memzero
            what r.what!  t.name@ str_copy r.table!  t.sql@ str_copy r.sql!  t.keyed@ r.keyed!
            t sq_column_count r.cols!
            r.cols@ 8 * 8 + halloc r.now!  r.now@ r.cols@ 8 * 8 + memzero
            e.rows@ r da_push e.rows!
            e.version@ 1 + e.version!  -1 e.at!
            r
        end
    end
end

#dbe_find [*, e:DbEdits | c:SqRows] -> [* | i:int]
# The change of the row that the walk is on, -1: there is none.
word dbe_find
    let e:DbEdits c:SqRows in
        c dbv_own_place let place:SqValues in
            defer place sq_values_free end
            e dbe_count for i in
                e i dbe_row let r:DbeRow in
                    r.place@ if r.table@ c.table@ SqTable.name@ streq else 0 end if
                        r.place@ place dbv_same? if i ret end
                    end
                end
            end
        end
        -1
    end
end

#__dbe_take [*, e:DbEdits, c:SqRows | what:DbeWhat] -> [* | r:DbeRow]
# A change of the walk's row, with its values.
word __dbe_take
    let e:DbEdits c:SqRows what in
        # (what can fail is read first)
        c dbv_own_place sq_values_new let place:SqValues old:SqValues in
            defer on-failure place sq_values_free old sq_values_free end
            c.table@ sq_column_count for i in old c i dbv_add end
            e c.table@ what __dbe_make let r:DbeRow in
                place r.place!  old r.old!
                r.keyed@ not if c sq_rowid r.rowid! end
                e.bytes@ r __dbe_bytes + e.bytes!
                r
            end
        end
    end
end

#dbe_exact? [*, a:SqValues, i:int, b:SqValues | j:int] -> [* | flag:flag]
# Whether both lists have the same value there, to the byte: 1 is not 1.0.
word dbe_exact?
    SqValue.size 2 * halloc as SqValue let a:SqValues i b:SqValues j x:SqValue in
        defer x hfree end
        x 1 SqValue.[] let y:SqValue in
            a i x _sq_value_at  b j y _sq_value_at
            x.kind@ y.kind@ != if 0 ret end
            x.kind@ match
                [SqKind.null] => 1
                [SqKind.int | SqKind.real] => x.v@ y.v@ ==
                [_] => x.v@ as ptr x.n@ y.v@ as ptr y.n@ streq
            end
        end
    end
end

#dbe_given [*, r:DbeRow | col:int] -> [* | vs:SqValues]
# The value that the column gets (a list of one), 0: none is given.
word dbe_given let r:DbeRow col in r.now@ col 8 * + @ as SqValues end end

#dbe_put [*, r:DbeRow, col:int | vs:SqValues] -> [*]
# Gives the column the list's first value; the change takes the list.  0: it
# stays as it was, or gets its default in a new row.
word dbe_put
    let r:DbeRow col vs:SqValues in
        r col dbe_given let before:SqValues in before if before sq_values_free end end
        # (what it was before is no change)
        vs r.old@ and if vs 0 r.old@ col dbe_exact? if vs sq_values_free 0 vs! end end
        r.now@ col 8 * + vs !
    end
end

#dbe_changes [* | r:DbeRow] -> [* | n:int]
# How many columns are given a value.
word dbe_changes 0 let r:DbeRow n in r.cols@ for i in r i dbe_given if n 1 + n! end end n end end

#dbe_give [*, e:DbEdits, i:int, col:int | vs:SqValues] -> [*]
# The same for change i, which is forgotten when its row is as it was again.
word dbe_give
    let e:DbEdits i col vs:SqValues in
        e i dbe_row let r:DbeRow in
            r col vs dbe_put
            e.version@ 1 + e.version!  -1 e.at!
            r.what@ DbeWhat.changed == r dbe_changes 0 == and if e i dbe_undo end
        end
    end
end

#dbe_set [*, e:DbEdits, c:SqRows, col:int | vs:SqValues] -> [*]
# The column of the walk's row gets the value (a list of one, which the
# change takes).  A row that is as it was again is no change any more.
word dbe_set
    let e:DbEdits c:SqRows col vs:SqValues in
        defer on-failure vs sq_values_free end
        e c dbe_find let i in
            i 0 < if e c DbeWhat.changed __dbe_take drop e dbe_count 1 - i! end
            e i dbe_row let r:DbeRow in r.what@ DbeWhat.deleted == if DbeWhat.changed r.what! end end
            e i col vs dbe_give
        end
    end
end

#dbe_delete [*, e:DbEdits | c:SqRows] -> [* | deleted:flag]
# The walk's row is to be deleted; one that was to be already stays (0).
word dbe_delete
    let e:DbEdits c:SqRows in
        e c dbe_find let i in
            i 0 < if e c DbeWhat.deleted __dbe_take drop 1 ret end
            e i dbe_row DbeRow.what@ DbeWhat.deleted == if e i dbe_undo 0 ret end
            e i dbe_undo
            e c DbeWhat.deleted __dbe_take drop
            1
        end
    end
end

#dbe_add [*, e:DbEdits | t:SqTable] -> [* | r:DbeRow]
# A new row of the table, its columns with their defaults so far.
word dbe_add let e:DbEdits t:SqTable in e t DbeWhat.added __dbe_make end end

#__dbe_cell_is? [*, cell:DbvCell, vs:SqValues, i:int | v:SqValue] -> [* | flag:flag]
# Whether the cell, which has a long value's start only, can be the value.
word __dbe_cell_is?
    let cell:DbvCell vs:SqValues i v:SqValue in
        vs i v _sq_value_at
        cell.kind@ v.kind@ as int != if 0 ret end
        v.kind@ match
            [SqKind.null] => 1
            [SqKind.int | SqKind.real] => cell.v@ v.v@ ==
            [_] => cell.total@ v.n@ == if cell.v@ as ptr cell.n@ v.v@ as ptr cell.n@ streq else 0 end
        end
    end
end

#dbe_of [*, e:DbEdits, t:SqTable | row:DbvRow] -> [* | r:DbeRow]
# The change of a row of a window of the table t, 0: there is none.
word dbe_of
    let e:DbEdits t:SqTable row:DbvRow in
        e dbe_count 0 == if 0 as DbeRow ret end
        SqValue.size halloc as SqValue let v:SqValue in
            defer v hfree end
            e dbe_count for i in
                e i dbe_row let r:DbeRow in
                    r.place@ r.keyed@ r.rowid@ row.id@ == or and if r.table@ t.name@ streq else 0 end if
                        r.keyed@ not if r.rowid@ row.id@ == if r ret end
                        else
                            1 let same in
                                r.place@ sq_values_count for k in
                                    t.key@ k sq_key_at SqKey.column@ let col in
                                        col row.count@ < if row col dbv_cell r.place@ k v __dbe_cell_is? else 0 end not if 0 same! break end
                                    end
                                end
                                same if r ret end
                            end
                        end
                    end
                end
            end
        end
        0 as DbeRow
    end
end

# ---------------------------------------------------------------------------
#  Values that are typed
# ---------------------------------------------------------------------------

#__dbe_kept [*, vs:SqValues, v:SqValue, aff:SqAffinity | bare:flag] -> [*]
# Adds what a column of that affinity keeps of the value; bare: it was typed
# as it is.
word __dbe_kept
    64 strbuf_new let vs:SqValues v:SqValue aff:SqAffinity bare sb in
        defer sb strbuf_free end
        bare aff SqAffinity.blob == and if
            v.v@ as ptr v.n@ _sq_number_text let n real all in
                # (a number, but not one with blanks around it)
                n v.n@ == all and v.n@ 0 > and if v.v@ as ptr c@ 33 >= else 0 end if real if SqAffinity.real else SqAffinity.numeric end aff! end
            end
        end
        v aff sb _sq_apply
        vs v _sq_add_value
    end
end

#__dbe_numbers? [* | aff:SqAffinity] -> [* | flag:flag]
word __dbe_numbers? let aff:SqAffinity in aff SqAffinity.integer == aff SqAffinity.real == or aff SqAffinity.numeric == or end end

#__dbe_line_value [*, col:SqColumn | text:str] -> [* | vs:SqValues]
# The value of a line that is no expression.
word __dbe_line_value
    sq_values_new SqValue.size halloc as SqValue let col:SqColumn text:str vs:SqValues v:SqValue in
        defer v hfree end
        text.len 0 == col.affinity@ __dbe_numbers? and if vs sq_add_null vs ret end
        SqKind.text v.kind!  text v.n! v.v!
        vs v col.affinity@ 1 __dbe_kept
        vs
    end
end

#dbe_typed [*, f:DbvFile, col:SqColumn | text:str] -> [* | vs:SqValues]
# What the column keeps of a line that was typed (a new list of one value);
# after a `=` it is an expression.
word dbe_typed
    let f:DbvFile col:SqColumn text:str in
        text.len 0 > if text.ptr c@ '=' == else 0 end not if col text __dbe_line_value ret end
        "SELECT " text.ptr 1 + text.len 1 - str_cat let sql:str in
            defer sql str_free end
            f sql dbq_new let q:DbQuery in
                defer q dbq_free end
                2 q.most!
                q monotonic_ns _DBE_LOOK 5 * + dbq_step not if DBE_WRONG "that takes too long" str_copy __dbe_fail end
                q.width@ 1 != q dbq_rows 1 != or if DBE_WRONG "one value is wanted after the =" str_copy __dbe_fail end
                sq_values_new SqValue.size halloc as SqValue let vs:SqValues v:SqValue in
                    q 0 0 dbq_value let from:SqValue in from.kind@ v.kind!  from.v@ v.v!  from.n@ v.n! end
                    vs v col.affinity@ 0 __dbe_kept
                    v hfree
                    vs
                end
            end
        end
    end
end

#__dbe_hex [*, sb:ptr | s:str] -> [* | sb:ptr]
word __dbe_hex
    let sb s:str in
        sb "x'" strbuf_append sb!
        s.len for i in s.ptr i + c@ let b in sb b 16 < if '0' strbuf_append_char end b strbuf_append_hex sb! end end
        sb "'" strbuf_append
    end
end

#__dbe_quoted [*, sb:ptr | s:str] -> [* | sb:ptr]
# The text as an expression: 'one' || char(10) || 'two'.
word __dbe_quoted
    let sb s:str in
        s utf8_valid? s 0 index_of_byte 0 < and not if sb "CAST(" strbuf_append s __dbe_hex " AS TEXT)" strbuf_append ret end
        0 0 let open parts in
            s.len for i in
                s.ptr i + c@ let b in
                    b 32 < b 127 == or if
                        open if sb "'" strbuf_append sb! 0 open! end
                        sb parts if " || " strbuf_append end "char(" strbuf_append b strbuf_append_int ")" strbuf_append sb!
                        1 parts!
                    else
                        open not if sb parts if " || " strbuf_append end "'" strbuf_append sb! 1 open! 1 parts! end
                        b '\'' == if sb "'" strbuf_append sb! end
                        sb b strbuf_append_char sb!
                    end
                end
            end
            open if sb "'" strbuf_append sb! end
            parts not if sb "''" strbuf_append sb! end
        end
        sb
    end
end

#dbe_text [*, sb:ptr, vs:SqValues | i:int] -> [* | sb:ptr]
# Appends the value as the cells of a window are shown (dbv_cell_text).
word dbe_text
    SqValue.size DbvCell.size + halloc as SqValue let sb vs:SqValues i v:SqValue in
        defer v hfree end
        v 1 SqValue.[] as ptr as DbvCell let cell:DbvCell in
            vs i v _sq_value_at
            v.kind@ as int cell.kind!  v.v@ cell.v!  v.n@ cell.total!
            v.n@ 256 > v.kind@ SqKind.text >= and if
                256 let n in
                    v.kind@ SqKind.text == if while v.v@ as ptr n + c@ 0xc0 band 0x80 == n 250 > and do n 1 - n! end end
                    n cell.n!
                end
            else v.n@ cell.n! end
            sb cell dbv_cell_text
        end
    end
end

#dbe_plain [*, sb:ptr, col:SqColumn, vs:SqValues | i:int] -> [* | sb:ptr]
# What one types for the value i of the list: as it is when that gives the
# same value, else an expression.  An error when it is longer than DBE_LINE.
word dbe_plain
    SqValue.size halloc as SqValue let sb col:SqColumn vs:SqValues i v:SqValue in
        defer v hfree end
        vs i v _sq_value_at
        v.kind@ SqKind.text >= v.n@ DBE_LINE > and if DBE_WRONG v.n@ "a value of %d bytes is too long for the line" sprintf __dbe_fail end
        64 strbuf_new let one in
            defer one strbuf_free end
            v.kind@ match
                [SqKind.null] =>
                [SqKind.int] => one v.v@ strbuf_append_int one!
                [SqKind.real] => one v.v@ as float f>str_short strbuf_append one!
                [SqKind.text] => one v.v@ as ptr v.n@ strbuf_append one!
                [_] =>
            end
            0 let clear in
                one strbuf_str let s:str in
                    s utf8_valid? clear!
                    s.len 0 > if s.ptr c@ '=' == if 0 clear! end end
                    s.len for k in s.ptr k + c@ let b in b 32 < b 127 == or if 0 clear! break end end end
                    clear if col s __dbe_line_value let back:SqValues in back 0 vs i dbe_exact? clear! back sq_values_free end end
                    clear if sb s strbuf_append ret end
                end
            end
            sb '=' strbuf_append_char sb!
            v.kind@ match
                [SqKind.null] => sb "NULL" strbuf_append
                [SqKind.int] => sb v.v@ strbuf_append_int
                [SqKind.real] =>
                    v.v@ as float let x:float in
                        x finf? if sb x 0.0 f< if "-9e999" else "9e999" end strbuf_append
                        else
                            sb x f>str_short let s:str in s strbuf_append s '.' index_of_byte 0 < s 'e' index_of_byte 0 < and if ".0" strbuf_append end end
                        end
                    end
                [SqKind.text] => sb v.v@ as ptr v.n@ __dbe_quoted
                [_] => sb v.v@ as ptr v.n@ __dbe_hex
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Writing
# ---------------------------------------------------------------------------

#dbe_refusal [*, f:DbvFile, t:SqTable | adding:flag] -> [*, why:ptr | len:int]
# Why sqlite_write.sl does not write to the table (adding: puts no new row
# into it); "" when it does.
word dbe_refusal
    let f:DbvFile t:SqTable adding in
        f.db@ Sqlite.wal@ if "the file is in WAL mode" ret end
        f.db@ Sqlite.head.addr 52 + be32@ if "the file has auto_vacuum" ret end
        t.form@ SqForm.table != if "it is no table" ret end
        t.root@ 2 < if "it is one of SQLite's own" ret end
        t.problem@ nip if t.problem@ ret end
        t.triggers@ if "it has triggers" ret end
        t.checks@ if "it has CHECK conditions" ret end
        adding t.auto@ and if "it has AUTOINCREMENT, a new row's number is not counted here" ret end
        t.conflicts@ if "it has ON CONFLICT rules" ret end
        t sq_column_count for i in t i sq_column_at SqColumn.computed@ SqComputed.no != if "it has computed columns" ret end end
        t sq_index_count t.keyed@ + for i in
            i t sq_index_count < if t i sq_index_at else t.key@ end let ix:SqIndex in
                ix.problem@ nip if "it has an index that is not understood" ret end
                ix.partial@ if "it has an index with a WHERE" ret end
                ix.computed@ if "it has an index on an expression" ret end
                ix.keys@ da_len for k in ix k sq_key_at SqKey.collation@ SqCollation.other == if "it has an index with a collation that is not known here" ret end end
            end
        end
        ""
    end
end

#dbe_named [*, sb:ptr | r:DbeRow] -> [* | sb:ptr]
# Appends which row it is: its rowid, its primary key, or `new`.
word dbe_named
    let sb r:DbeRow in
        r.place@ 0 == if sb "new" strbuf_append ret end
        SqValue.size halloc as SqValue let v:SqValue in
            r.keyed@ if r.place@ sq_values_count else 1 end for i in
                r.place@ i v _sq_value_at
                sb i if ", " strbuf_append end
                v.kind@ match
                    [SqKind.null] => "NULL" strbuf_append
                    [SqKind.int] => v.v@ strbuf_append_int
                    [SqKind.real] => v.v@ as float _sq_real_text
                    [SqKind.text] => v.v@ as ptr v.n@ 40 min strbuf_append
                    [_] => "a blob" strbuf_append
                end
                sb!
            end
            v hfree
        end
        sb
    end
end

#__dbe_other [*, r:DbeRow | what:str] -> [*]
# Throws that the row is another one now.
word __dbe_other
    let r:DbeRow what:str in
        64 strbuf_new r dbe_named let sb in
            r.table@ sb strbuf_str what "%s %s %s: nothing is written" sprintf let msg:str in sb strbuf_free DBE_CHANGED msg __dbe_fail end
        end
    end
end
noreturn

#__dbe_as_before [*, f:DbvFile | r:DbeRow] -> [*]
# An error when the row in the file is not the one that was changed.
word __dbe_as_before
    let f:DbvFile r:DbeRow in
        f.db@ r.table@ sq_has_table? not if DBE_CHANGED r.table@ "the table %s is not there any more: nothing is written" sprintf __dbe_fail end
        f.db@ r.table@ sq_table let t:SqTable in
            t.sql@ r.sql@ streq not if DBE_CHANGED r.table@ "another program changed the table %s: nothing is written" sprintf __dbe_fail end
            r.place@ 0 == if ret end
            f r.table@ dbv_set sq_values_new let s:DbvSet vs:SqValues in
                defer vs sq_values_free s dbv_set_free end
                s r.place@ dbv_walk_at let c:SqRows in
                    c 0 == if r "was deleted by another program" __dbe_other end
                    defer c sq_rows_free end
                    r.cols@ for i in
                        vs c i dbv_add
                        vs i r.old@ i dbe_exact? not if
                            t i sq_column_at SqColumn.name@ "was changed by another program (%s)" sprintf let what:str in
                                defer what str_free end
                                r what __dbe_other
                            end
                        end
                    end
                end
            end
        end
    end
end

#__dbe_apply [*, db:Sqlite | r:DbeRow] -> [* | rowid:int]
# Does it; gives the row's rowid after it.
word __dbe_apply
    let db:Sqlite r:DbeRow in
        r.what@ DbeWhat.deleted == if
            r.keyed@ if db r.table@ r.place@ sq_delete_key else db r.table@ r.rowid@ sq_delete end drop
            r.rowid@ ret
        end
        sq_values_new SqValue.size halloc as SqValue let vs:SqValues v:SqValue in
            defer vs sq_values_free v hfree end
            r.cols@ for i in
                r i dbe_given let one:SqValues in
                    one if one 0 v _sq_value_at vs v _sq_add_value else vs sq_add_keep end
                end
            end
            r.what@ DbeWhat.added == if db r.table@ vs sq_insert ret end
            r.keyed@ if db r.table@ r.place@ vs sq_update_key else db r.table@ r.rowid@ vs sq_update end drop
            db r.table@ sq_table SqTable.rowid@ let col in
                col 0 >= if r col dbe_given let one:SqValues in one if one 0 v _sq_value_at v.v@ ret end end end
            end
            r.rowid@
        end
    end
end

#__dbe_value [*, r:DbeRow, t:SqTable, col:int, rowid:int | to:SqValues] -> [*]
# Adds the value that the column has after the change.
word __dbe_value
    SqValue.size halloc as SqValue let r:DbeRow t:SqTable col rowid to:SqValues v:SqValue in
        defer v hfree end
        r col dbe_given let one:SqValues in
            one if one 0 v _sq_value_at
            elif r.old@ if r.old@ col v _sq_value_at
            elif t.rowid@ col == if to rowid sq_add_int ret
            else t col sq_column_at let c:SqColumn in c.has_default@ if v c.default.addr SqValue.size memcpy 2drop else SqKind.null v.kind! end end end
        end
        to v _sq_add_value
    end
end

#__dbe_agreed [*, notes:ptr | agreed:ptr] -> [*]
# An error when there is a note that was not among those of the try.
word __dbe_agreed
    let notes agreed in
        notes strlist_len for i in
            agreed notes i strlist_get strlist_index_of 0 < if DBE_CHANGED notes i strlist_get "the file changed since it was tried (%s): nothing is written" sprintf __dbe_fail end
        end
    end
end

#__dbe_note [*, notes:ptr | text:str] -> [* | notes:ptr]
# Adds a new string, once.
word __dbe_note
    let notes text:str in
        notes text strlist_index_of 0 >= if text str_free notes else notes text strlist_push end
    end
end

#dbe_notes_free [* | notes:ptr] -> [*]
word dbe_notes_free
    let notes in
        notes strlist_len for i in notes i strlist_get str_free end
        notes strlist_free
    end
end

#__dbe_there [*, s:DbvSet, most:int | until:int] -> [* | n:int]
# How many rows the set has, up to so many; -1: the time was over before one
# was found.  Frees the set.
word __dbe_there
    let s:DbvSet most until in
        defer s dbv_set_free end
        s dbv_start
        s most until dbv_more let done in s dbv_count dup 0 == done not and if drop -1 end end
    end
end

#__dbe_key_there? [*, db:Sqlite | k:DbvKey] -> [* | flag:flag]
# Whether there is what the foreign key names.
word __dbe_key_there?
    let db:Sqlite k:DbvKey in
        db k.table@ sq_has_table? not if 0 ret end
        db k.table@ sq_table let t:SqTable in k.cols@ da_len for i in k t i dbv_key_to 0 < if 0 ret end end end
        1
    end
end

#__dbe_refers [*, f:DbvFile, r:DbeRow, rowid:int, notes:ptr | until:int] -> [* | notes:ptr]
# Notes which foreign keys of the row, as it is now, refer to nothing.
word __dbe_refers
    let f:DbvFile r:DbeRow rowid notes until in
        f.db@ r.table@ sq_table let t:SqTable in
            t.foreign@ 0 == if notes ret end
            t dbv_keys let keys in
                defer keys dbv_keys_free end
                keys da_len for i in
                    keys i da_get as DbvKey sq_values_new let k:DbvKey vs:SqValues in
                        defer vs sq_values_free end
                        r.what@ DbeWhat.added == let touched in
                            k.cols@ da_len for j in
                                k.cols@ j da_get let col in
                                    col 0 < if 0 touched! break end
                                    r col dbe_given if 1 touched! end
                                    r t col rowid vs __dbe_value
                                end
                            end
                            touched if
                                64 strbuf_new r.table@ strbuf_append " " strbuf_append r dbe_named ":" strbuf_append let sb in
                                    defer sb strbuf_free end
                                    f.db@ k __dbe_key_there? not if
                                        notes sb strbuf_str k.table@ "%s refers to a table or column that is not there (%s)" sprintf __dbe_note notes!
                                    else
                                        f k vs dbv_referred let s:DbvSet in
                                            s if
                                                s 1 until __dbe_there let n in
                                                    n 0 == if notes sb strbuf_str k.table@ "%s refers to no row of %s" sprintf __dbe_note notes!
                                                    elif n 0 < if notes sb strbuf_str k.table@ "%s: whether %s has the row it refers to was not looked for to the end (no index)" sprintf __dbe_note notes! end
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
        notes
    end
end

#__dbe_referred [*, f:DbvFile, r:DbeRow, notes:ptr | until:int] -> [* | notes:ptr]
# Notes which rows of other tables refer to the row as it was, when no row is
# like that any more.
word __dbe_referred
    let f:DbvFile r:DbeRow notes until in
        r.old@ 0 == if notes ret end
        f.db@ r.table@ sq_table let t:SqTable in
            f.db@ sq_table_count for i in
                f.db@ i sq_table_at let other:SqTable in
                    other.form@ SqForm.table == other.foreign@ 0 != and other.problem@ nip 0 == and if
                        other dbv_keys let keys in
                            defer keys dbv_keys_free end
                            keys da_len for j in
                                keys j da_get as DbvKey let k:DbvKey in
                                    k.table@ r.table@ streq_ci if f r t other k notes until __dbe_referred_by notes! end
                                end
                            end
                        end
                    end
                end
            end
        end
        notes
    end
end

#__dbe_referred_by [*, f:DbvFile, r:DbeRow, t:SqTable, other:SqTable, k:DbvKey, notes:ptr | until:int] -> [* | notes:ptr]
word __dbe_referred_by
    sq_values_new SqValue.size halloc as SqValue let f:DbvFile r:DbeRow t:SqTable other:SqTable k:DbvKey notes until vs:SqValues v:SqValue in
        defer vs sq_values_free v hfree end
        r.what@ DbeWhat.deleted == let touched in
            k.cols@ da_len for i in
                k.cols@ i da_get 0 < if notes ret end
                k t i dbv_key_to let col in
                    col 0 < if notes ret end
                    r col dbe_given if 1 touched! end
                    r.old@ col v _sq_value_at
                    v.kind@ SqKind.null == if notes ret end
                    vs v _sq_add_value
                end
            end
            touched not if notes ret end
        end
        # another row can have the values now
        f k vs dbv_referred let s:DbvSet in s if s 1 until __dbe_there 0 != if notes ret end end end
        f other.name@ dbv_set let s:DbvSet in
            1 let mine in
                defer mine if s dbv_set_free end end
                k.cols@ da_len for i in
                    vs i v _sq_value_at
                    sq_values_new let one:SqValues in one v _sq_add_value s k.cols@ i da_get one dbv_is end
                end
                s dbv_plan
                0 mine!
            end
            s 1000 until __dbe_there let n in
                n 0 == if notes ret end
                64 strbuf_new r.table@ strbuf_append " " strbuf_append r dbe_named ": " strbuf_append let sb in
                    defer sb strbuf_free end
                    n 0 < if notes sb strbuf_str other.name@ "%swhether rows of %s refer to it was not looked for to the end (no index)" sprintf __dbe_note
                    else
                        n 1000 >= if sb "1000 or more" strbuf_append else sb n strbuf_append_int end n 1 == if " row" else " rows" end strbuf_append
                        " of " strbuf_append other.name@ strbuf_append n 1 == if " refers" else " refer" end strbuf_append
                        " to it (" strbuf_append sb!
                        k.cols@ da_len for i in sb i if ", " strbuf_append end other k.cols@ i da_get sq_column_at SqColumn.name@ strbuf_append sb! end
                        sb ")" strbuf_append sb!
                        notes sb strbuf_str str_copy __dbe_note
                    end
                end
            end
        end
    end
end

#__dbe_do [*, e:DbEdits, reads:DbvFile | agreed:ptr] -> [* | notes:ptr]
# Does all changes in one transaction and undoes it again, or writes it, when
# it has no notes but those agreed (0: it is only tried).
word __dbe_do
    strlist_new let e:DbEdits reads:DbvFile agreed notes in
        defer on-failure notes dbe_notes_free end
        -1 e.at!
        reads.path@ sq_open_write dbv_file let f:DbvFile in
            defer f dbv_close end
            f.ino@ reads.ino@ != if DBE_CHANGED "another file has this name now: nothing is written" str_copy __dbe_fail end
            f.db@ let db:Sqlite in
                2000 db.wait!
                db sq_begin
                1 let open in
                    defer open if db sq_rollback end end
                    # all rows are as they were
                    e dbe_count for i in i e.at!  f e i dbe_row __dbe_as_before end
                    e dbe_count 8 * 8 + halloc let ids in
                        defer ids hfree end
                        # (those that go make room for the others)
                        e ids db DbeWhat.deleted __dbe_apply_all
                        e ids db DbeWhat.changed __dbe_apply_all
                        e ids db DbeWhat.added __dbe_apply_all
                        monotonic_ns _DBE_LOOK + let until in
                            e dbe_count for i in
                                i e.at!
                                e i dbe_row let r:DbeRow in
                                    r.what@ DbeWhat.deleted != if f r ids i 8 * + @ notes until __dbe_refers notes! end
                                    f r notes until __dbe_referred notes!
                                end
                            end
                        end
                    end
                    -1 e.at!
                    agreed if notes agreed __dbe_agreed db sq_commit 0 open! end
                end
            end
        end
        notes
    end
end

#__dbe_apply_all [*, e:DbEdits, ids:ptr, db:Sqlite | what:DbeWhat] -> [*]
word __dbe_apply_all
    let e:DbEdits ids db:Sqlite what in
        e dbe_count for i in
            e i dbe_row let r:DbeRow in r.what@ what == if i e.at!  ids i 8 * + db r __dbe_apply ! end end
        end
    end
end

#dbe_try [*, e:DbEdits | f:DbvFile] -> [* | notes:ptr]
# Whether the changes can be written: does them and undoes it.  An error says
# why they cannot; e.at is the change it is about.  The notes are texts to
# read before (free them with dbe_notes_free).
word dbe_try 0 __dbe_do end
must-use

#dbe_write [*, e:DbEdits, f:DbvFile | notes:ptr] -> [*]
# Writes the changes, all in one transaction.  An error means that nothing
# was written: also when another program changed one of the rows, or there is
# a note that dbe_try did not have.
word dbe_write __dbe_do dbe_notes_free end
