# dbview - the model of the database viewer (`l2 dbview`,
# tools/l2dbview.sl): the rows of a SQLite file's tables, a window of them at
# a time
#
#   "shop.db" dbv_open let f:DbvFile in
#       f "users" dbv_set let s:DbvSet in
#           s 2 "Bob" dbv_is_text                # only those with this in column 2
#           s dbv_plan                           # (by an index, when there is one)
#           s dbv_start
#           s 50 DBV_ALL dbv_more drop           # the first 50 of them
#           s.rows@ da_len for i in s i dbv_row let r:DbvRow in ... end end
#           s dbv_set_free
#       end
#       f dbv_close
#   end
#
# A set (DbvSet) is a table's rows in some order, perhaps only some of them.
# Its window, s.rows@, is what was read: dbv_more reads on at its end,
# dbv_less before its start, dbv_start, dbv_end and dbv_go say where it
# begins anew.  So the last rows of a table are there as fast as the first,
# however many there are.
#
# What may take long is done in steps: the last input of dbv_more, dbv_less,
# dbv_count_step and dbv_sort_step is the time to stop (monotonic_ns, or
# DBV_ALL), and they leave 1 when they are done, 0 when they are to be called
# again.  Between two steps nothing is locked, so a program that writes does
# not wait longer than for one.  The file can be another one then: a place in
# it is kept as a row's key, not as a number, and dbv_poll tells that it
# changed.
#
# A place is an SqValues: the rowid, or the values of the index (or of the
# primary key of a table WITHOUT ROWID) that lead to the row.
#
# Errors are thrown, as sqlite.sl does.

import stdlib.sl
import arena.sl
import blk.sl
import dyn_arr.sl
import except.sl
import fs.sl
import hma.sl
import on_failure.sl
import str.sl
import strbuf.sl
import time.sl
import sqlite.sl

const DBV_ALL 0x7fffffffffffffff        # as a time to stop: never
const DBV_START 256                     # so many bytes of a value are kept for the screen
const DBV_WINDOW 4000                   # and no more rows than about this many

# What a cell can be besides an SqKind.
const DBV_COMPUTED -1                   # a virtual column: not in the file
const DBV_UNKNOWN -2                    # its default is an expression
const DBV_GONE -3                       # the row is not there any more

# ---------------------------------------------------------------------------
#  Structs
# ---------------------------------------------------------------------------

struct DbvFile
    field db Sqlite*
    field path str
    field stamp i64             # what the file's state was at the last dbv_poll
    field ino i64
    field sb ptr                # (a strbuf)
end

struct DbvCell
    field kind i64              # an SqKind, or one of the above
    field v i64                 # the integer, the double, or where the text is
    field n i64                 # its bytes that are kept
    field total i64             # those it has
end

struct DbvRow
    field id i64                # its rowid (0 in a table WITHOUT ROWID)
    field place SqValues*       # where it is in its set's order
    field number i64            # its number in a sorted set
    field count i64             # its cells, which follow
end

# A condition: the column's value is this one (compared as the column
# compares), or some column has the text in it (a col of -1).
struct DbvIf
    field col i64
    field value SqValues*
    field text str
    field number i64            # 1: a number can have the text in it
    field how SqCollation
    field name str              # the column's
end

struct DbvSet
    field file DbvFile*
    field table str
    field index str             # whose order it has; "": the table's own
    field only str              # not "": a partial index whose rows the set has, no others
    field back i64              # 1: from its end to its start
    field key SqValues*         # only the entries with this key, or 0
    field ifs ptr               # a da of DbvIfs
    field open i64              # how many of them the key does not see to
    field list ptr              # a sorted set: a da of rowids or places, else 0
    field listed i64            # 1: the list is another set's
    field picks i64             # 1: a list, and the conditions are looked at too
    field keyed i64             # 1: a table WITHOUT ROWID
    # the window
    field rows ptr              # a da of DbvRows
    field first i64             # how many rows of the set are before it, -1: not known
    field at_start i64          # 1: none are
    field at_end i64            # 1: none are after it
    field after SqValues*       # where to go on, 0: at the set's start (its end)
    field before SqValues*
    field with_after i64        # 1: the row of `after` itself is not read yet
    field seen i64              # the rows looked at
    # its rows counted
    field total i64             # -1: not known
    field counted i64           # so far
    field count_at SqValues*
    # those before the window counted
    field lead i64
    field lead_at SqValues*     # as far as they are
    field lead_to SqValues*     # the row to count up to
end

# A row to be sorted: its value, and its rowid or place.
struct DbvItem
    field kind i64
    field v i64
    field n i64
    field id i64
end

# A sort under way.  First the rows are read, then sorted by merging: runs of
# `run` items become runs of twice as many, from one half of the room to the
# other.
struct DbvSort
    field set DbvSet*           # what is to be sorted,
    field from DbvSet*          # and the same rows to read
    field col i64
    field desc i64
    field how SqCollation
    field items ptr
    field other ptr
    field count i64
    field room i64
    field texts ptr             # the arena with their texts
    field size i64              # the memory it takes
    field at SqValues*          # where to read on
    field read i64              # 1: all rows are
    field seen i64              # the rows looked at
    field run i64
    field lo i64                # the pair of runs that is merged,
    field a i64                 # the next of the first,
    field b i64                 # of the second,
    field out i64               # and where it goes
    field steps i64             # items moved, all in all
end

# A foreign key: these columns are the key of a row in another table.
struct DbvKey
    field table str
    field cols ptr              # a da of column numbers
    field to ptr                # a da of the other table's, by name (a strlist), empty: its primary key
end

#__dbv_fail [*, code:int | msg:str] -> [*]
# Throws an error; msg is a new string.
word __dbv_fail let code msg:str in code msg err_copy msg str_free end throw end
noreturn

# ---------------------------------------------------------------------------
#  The file
# ---------------------------------------------------------------------------

#__dbv_ino [* | path:str] -> [* | ino:int]
# Which file the path names (0: none).
word __dbv_ino
    144 halloc let p:str st in
        p str_copy let z:str in
            z.ptr st syscall.stat 0 < if 0 else st 8 + @ end
            z str_free st hfree
        end
    end
end

#dbv_file [* | db:Sqlite] -> [* | f:DbvFile]
# The same of a file that is open; dbv_close closes it.
word dbv_file
    DbvFile.size halloc as DbvFile let db:Sqlite f:DbvFile in
        db f.db!  db.path@ str_copy f.path!  f.path@ __dbv_ino f.ino!  256 strbuf_new f.sb!  0 f.stamp!
        f
    end
end
must-use

#dbv_open [* | path:str] -> [* | f:DbvFile]
word dbv_open
    let p:str in
        p sq_open let db:Sqlite in
            # (a program with a user does not stand still for longer)
            300 db.wait!
            db dbv_file
        end
    end
end
must-use

#dbv_close [* | f:DbvFile] -> [*]
# Closes the file.  Its sets are freed before.
word dbv_close
    let f:DbvFile in f.db@ sq_close f.path@ str_free f.sb@ strbuf_free f hfree end
end

#__dbv_hash [*, h:int, p:ptr | n:int] -> [* | h:int]
word __dbv_hash
    let h p n in
        n for i in h p i + c@ bxor 0x100000001b3 * h! end
        h
    end
end
wrapping

#dbv_stamp [* | db:Sqlite] -> [* | stamp:int]
# A number for the state of the file that was read last.
word dbv_stamp
    let db:Sqlite in
        0x4bf29ce484222325 db.seen.addr 24 __dbv_hash db.wal_seen.addr 48 __dbv_hash
        db.pages@ bxor
        # (when the last program that wrote to a WAL closes it, all of it goes
        # to the file, and no count there tells)
        db.wal@ if db.path@ file_mtime_ns bxor end
    end
end

#dbv_poll [* | f:DbvFile] -> [* | what:int]
# Looks at the file: 0 it is as it was, 1 it was written to, 2 its name is
# another file's now (dbv_open it again).
word dbv_poll
    let f:DbvFile in
        f.path@ __dbv_ino let ino in ino if ino f.ino@ != if 2 ret end end end
        f.db@ sq_hold f.db@ dbv_stamp f.db@ sq_release let now in
            f.stamp@ let old in now f.stamp! old 0 != old now != and end
        end
    end
end

# ---------------------------------------------------------------------------
#  Values and places
# ---------------------------------------------------------------------------

#dbv_value [*, c:SqRows, col:int | to:SqValue] -> [*]
# The column's value; a text is good until the walk goes on.
word dbv_value
    let c:SqRows col to:SqValue in
        c col sq_kind let k:SqKind in
            k to.kind!  0 to.n!  0 to.v!
            k match
                [SqKind.null] =>
                [SqKind.int] => c col sq_int to.v!
                [SqKind.real] => c col sq_real to.v!
                [_] => c col sq_blob to.n! to.v!
            end
        end
    end
end

#dbv_add [*, vs:SqValues, c:SqRows | col:int] -> [*]
# Adds the column's value to the list.
word dbv_add
    SqValue.size halloc as SqValue let vs:SqValues c:SqRows col v:SqValue in
        defer v hfree end
        c col v dbv_value  vs v _sq_add_value
    end
end

#__dbv_order_of [* | c:SqRows] -> [* | ix:SqIndex]
# The index in whose order the walk goes, 0: by rowid.
word __dbv_order_of let c:SqRows in c.index@ if c.index@ else c.table@ SqTable.key@ end end end

#dbv_place [* | c:SqRows] -> [* | place:SqValues]
# Where the walk is, to come back to with sq_from (a new list).
word dbv_place
    sq_values_new let c:SqRows vs:SqValues in
        defer on-failure vs sq_values_free end
        c __dbv_order_of let ix:SqIndex in
            ix 0 == if vs c sq_rowid sq_add_int vs ret end
            ix.keys@ da_len for i in
                ix i sq_key_at SqKey.column@ let col in
                    col 0 < if vs c sq_rowid sq_add_int else vs c col dbv_add end
                end
            end
        end
        vs
    end
end

#dbv_same? [*, a:SqValues | b:SqValues] -> [* | flag:flag]
word dbv_same?
    SqValue.size 2 * halloc as SqValue let a:SqValues b:SqValues x:SqValue in
        defer x hfree end
        x SqValue.size + as SqValue let y:SqValue in
            a.count@ b.count@ != if 0 ret end
            a.count@ for i in
                a i x _sq_value_at  b i y _sq_value_at
                x y SqCollation.binary _sq_order if 0 ret end
            end
        end
        1
    end
end

#dbv_places_copy [* | a:SqValues] -> [* | b:SqValues]
word dbv_places_copy
    sq_values_new SqValue.size halloc as SqValue let a:SqValues b:SqValues v:SqValue in
        defer v hfree end
        a.count@ for i in a i v _sq_value_at b v _sq_add_value end
        b
    end
end

#__dbv_places_free [* | vs:SqValues] -> [*]
word __dbv_places_free let vs:SqValues in vs if vs sq_values_free end end end

# ---------------------------------------------------------------------------
#  Rows
# ---------------------------------------------------------------------------

#dbv_cell [*, r:DbvRow | i:int] -> [* | cell:DbvCell]
word dbv_cell let r:DbvRow i in r DbvRow.size + i DbvCell.size * + as DbvCell end end

#dbv_row_free [* | r:DbvRow] -> [*]
word dbv_row_free let r:DbvRow in r.place@ __dbv_places_free r hfree end end

#__dbv_cell_read [*, f:DbvFile, c:SqRows, i:int | cell:DbvCell] -> [*]
# Column i of the walk's row; a text goes to f.sb, its v is the place there.
word __dbv_cell_read
    let f:DbvFile c:SqRows i cell:DbvCell in
        0 cell.v! 0 cell.n! 0 cell.total!
        c.table@ i sq_column_at SqColumn.slot@ 0 < if DBV_COMPUTED cell.kind! ret end
        c i sq_kind cell.kind!
        cell.kind@ match
            [SqKind.null] =>
            [SqKind.int] => c i sq_int cell.v!
            [SqKind.real] => c i sq_real cell.v!
            [_] =>
                c i DBV_START sq_start cell.total! let s:str in
                    f.sb@ strbuf_len cell.v!  s.len cell.n!
                    f.sb@ s strbuf_append f.sb!
                end
        end
    end
end

#dbv_row_read [*, f:DbvFile | c:SqRows] -> [* | r:DbvRow]
# The row the walk is on (a new one).
word dbv_row_read
    let f:DbvFile c:SqRows in
        c.table@ let t:SqTable in
            t sq_column_count let n in
                n DbvCell.size * let room in
                    room halloc let cells in
                        defer cells hfree end
                        f.sb@ strbuf_reset f.sb!
                        n for i in
                            cells i DbvCell.size * + as DbvCell let cell:DbvCell in
                                t i sq_column_at let col:SqColumn in
                                    col.has_default@ col.default_known@ not and if
                                        try f c i cell __dbv_cell_read
                                        catch let err in
                                            err err_code SQ_UNSUPPORTED != if err throw end
                                            err err_free DBV_UNKNOWN cell.kind!
                                        end end
                                    else f c i cell __dbv_cell_read end
                                end
                            end
                        end
                        f.sb@ strbuf_str let texts:str in
                            DbvRow.size room + texts.len + halloc as DbvRow let r:DbvRow in
                                0 r.place!  0 r.number!  n r.count!  0 r.id!
                                defer on-failure r hfree end
                                r DbvRow.size + cells room memcpy 2drop
                                r DbvRow.size + room + let at in
                                    at texts memcpy 2drop
                                    n for i in r i dbv_cell let cell:DbvCell in cell.kind@ as SqKind SqKind.text >= if at cell.v@ + cell.v! end end end
                                end
                                t.keyed@ not if c sq_rowid r.id! end
                                c dbv_place r.place!
                                r
                            end
                        end
                    end
                end
            end
        end
    end
end

#__dbv_row_gone [* | place:SqValues] -> [* | r:DbvRow]
# What stands for a row that is not there any more.
word __dbv_row_gone
    DbvRow.size DbvCell.size + halloc as DbvRow let place:SqValues r:DbvRow in
        place r.place!  0 r.id!  0 r.number!  1 r.count!
        r 0 dbv_cell let cell:DbvCell in DBV_GONE cell.kind! 0 cell.v! 0 cell.n! 0 cell.total! end
        r
    end
end

#dbv_cell_text [*, sb:ptr | cell:DbvCell] -> [* | sb:ptr]
# Appends the cell for one line of the screen: `NULL`, a blob as x'0102...',
# signs for a line's end and other bytes that are none of a text.
word dbv_cell_text
    let sb cell:DbvCell in
        cell.kind@ match
            [SqKind.null] => sb "NULL" strbuf_append
            [SqKind.int] => sb cell.v@ strbuf_append_int
            [SqKind.real] => sb cell.v@ as float _sq_real_text
            [SqKind.blob] =>
                sb "x'" strbuf_append
                cell.n@ 24 min for i in
                    cell.v@ as ptr i + c@ let b in b 16 < if '0' strbuf_append_char end b strbuf_append_hex end
                end
                cell.total@ 24 > if "…" strbuf_append end
                "' " strbuf_append cell.total@ strbuf_append_int cell.total@ 1 == if " byte" else " bytes" end strbuf_append
            [SqKind.text] =>
                cell.v@ as ptr cell.n@ let s:str in
                    0 let from in
                        s.len for i in
                            s.ptr i + c@ let b in
                                b 32 < b 127 == or if
                                    sb s.ptr from + i from - strbuf_append b '\n' == if "↵" elif b '\t' == if "→" else "·" end strbuf_append sb!
                                    i 1 + from!
                                end
                            end
                        end
                        sb s.ptr from + s.len from - strbuf_append
                    end
                end
                cell.total@ cell.n@ > if "…" strbuf_append end
            [DBV_COMPUTED] => sb "(computed)" strbuf_append
            [DBV_UNKNOWN] => sb "(default)" strbuf_append
            [_] => sb "(deleted)" strbuf_append
        end
    end
end

# ---------------------------------------------------------------------------
#  Sets
# ---------------------------------------------------------------------------

#dbv_set [*, f:DbvFile | table:str] -> [* | s:DbvSet]
# All rows of the table, in its own order.
word dbv_set
    let f:DbvFile name:str in
        f.db@ name sq_table let t:SqTable in
            DbvSet.size halloc as DbvSet let s:DbvSet in
                s DbvSet.size memzero
                f s.file!  t.name@ str_copy s.table!  "" s.index!  "" s.only!
                2 da_new s.ifs!  64 da_new s.rows!  t.keyed@ s.keyed!
                -1 s.total!  1 s.at_start!
                s
            end
        end
    end
end
must-use

#dbv_clear [* | s:DbvSet] -> [*]
# Forgets the window.
word dbv_clear
    let s:DbvSet in
        s.rows@ da_len for i in s.rows@ i da_get as DbvRow dbv_row_free end
        s.rows@ da_clear drop
        s.after@ __dbv_places_free 0 s.after!  s.before@ __dbv_places_free 0 s.before!
        0 s.with_after!  0 s.at_start!  0 s.at_end!  -1 s.first!  0 s.seen!
    end
end

#__dbv_list_free [* | s:DbvSet] -> [*]
word __dbv_list_free
    let s:DbvSet in
        s.list@ s.listed@ not and if
            s.keyed@ if s.list@ da_len for i in s.list@ i da_get as SqValues sq_values_free end end
            s.list@ da_free
        end
        0 s.list! 0 s.listed!
    end
end

#__dbv_lead_forget [* | s:DbvSet] -> [*]
word __dbv_lead_forget
    let s:DbvSet in
        0 s.lead!  s.lead_at@ __dbv_places_free 0 s.lead_at!  s.lead_to@ __dbv_places_free 0 s.lead_to!
    end
end

#dbv_recount [* | s:DbvSet] -> [*]
# The number of rows is not known any more.
word dbv_recount
    let s:DbvSet in
        -1 s.total! 0 s.counted! s.count_at@ __dbv_places_free 0 s.count_at!
        s __dbv_lead_forget
    end
end

#dbv_set_free [* | s:DbvSet] -> [*]
word dbv_set_free
    let s:DbvSet in
        s dbv_clear  s __dbv_list_free  s dbv_recount
        s.ifs@ da_len for i in
            s.ifs@ i da_get as DbvIf let q:DbvIf in
                q.value@ __dbv_places_free q.text@ str_free q.name@ str_free q hfree
            end
        end
        s.ifs@ da_free s.rows@ da_free s.key@ __dbv_places_free
        s.table@ str_free s.index@ nip if s.index@ str_free end  s.only@ nip if s.only@ str_free end
        s hfree
    end
end

#__dbv_in_number? [* | text:str] -> [* | flag:flag]
# Whether a number's text can have this in it (1.5e-07, -Inf).
word __dbv_in_number?
    let text:str in
        text.len for i in "0123456789.+-eEinfINF" text.ptr i + c@ index_of_byte 0 < if 0 ret end end
        1
    end
end

#__dbv_if [*, s:DbvSet, col:int, value:SqValues | text:str] -> [*]
# Adds a condition, which takes the value.
word __dbv_if
    let s:DbvSet col value:SqValues text:str in
        DbvIf.size halloc as DbvIf let q:DbvIf in
            col q.col!  value q.value!  text str_copy q.text!  text __dbv_in_number? q.number!  SqCollation.binary q.how!  "" str_copy q.name!
            col 0 >= if
                s.file@ DbvFile.db@ s.table@ sq_table col sq_column_at let c:SqColumn in
                    q.name@ str_free c.name@ str_copy q.name!  c.collation@ q.how!
                end
            end
            s.ifs@ q da_push s.ifs!
        end
    end
end

#dbv_is [*, s:DbvSet, col:int | value:SqValues] -> [*]
# Only the rows with this value (the list's first; the set takes the list) in
# the column; NULL is one as others are.
word dbv_is let s:DbvSet col value:SqValues in s col value "" __dbv_if end end

#dbv_typed [*, s:DbvSet, col:int | text:str] -> [* | value:SqValues]
# A text that was typed, as what the column would keep of it (a new list of
# this value): `7` is the integer in a column of integers.
word dbv_typed
    sq_values_new SqValue.size halloc as SqValue let s:DbvSet col text:str vs:SqValues v:SqValue in
        defer v hfree end
        SqKind.text v.kind! text v.n! v.v!
        v s.file@ DbvFile.db@ s.table@ sq_table col sq_column_at SqColumn.affinity@ s.file@ DbvFile.sb@ strbuf_reset _sq_apply
        vs v _sq_add_value
        vs
    end
end
must-use

#dbv_is_text [*, s:DbvSet, col:int | text:str] -> [*]
# The same for a text that was typed.
word dbv_is_text
    let s:DbvSet col text:str in s col s col text dbv_typed dbv_is end
end

#dbv_has [*, s:DbvSet | text:str] -> [*]
# Only the rows that have the text in one of their texts or numbers (the case
# of ASCII letters does not matter).
word dbv_has let s:DbvSet text:str in s -1 0 as SqValues text __dbv_if end end

#dbv_usable? [*, t:SqTable, ix:SqIndex | col:int] -> [* | flag:flag]
# Whether the index has all rows, in the column's own order.
word dbv_usable?
    let t:SqTable ix:SqIndex col in
        ix.partial@ ix.computed@ or ix.problem@ nip or if 0 ret end
        ix.keys@ da_len for i in ix i sq_key_at SqKey.collation@ SqCollation.other == if 0 ret end end
        ix 0 sq_key_at let k:SqKey in
            k.column@ col == if k.collation_name@ t col sq_column_at SqColumn.collation_name@ let a:str b:str in
                # (a column without one compares by the bytes)
                a.len if a else "BINARY" end b.len if b else "BINARY" end streq_ci
            end else 0 end
        end
    end
end

#dbv_index_on [*, t:SqTable | col:int] -> [* | ix:SqIndex]
# An index whose order is the column's, or 0.
word dbv_index_on
    let t:SqTable col in
        t sq_index_count for i in
            t i sq_index_at let ix:SqIndex in t ix col dbv_usable? if ix ret end end
        end
        0 as SqIndex
    end
end

#__dbv_index_set [*, s:DbvSet | name:str] -> [*]
word __dbv_index_set
    let s:DbvSet name:str in
        s.index@ nip if s.index@ str_free end
        name.len if name str_copy else "" end s.index!
    end
end

#dbv_plan [* | s:DbvSet] -> [*]
# After the conditions are given: looks for an index that finds the rows, or
# the rowid.  (s.open@ is then how many conditions each row is looked at
# for; 0: none are read in vain.)
word dbv_plan
    let s:DbvSet in
        s dbv_clear 1 s.at_start!  s __dbv_list_free  s dbv_recount
        s.key@ __dbv_places_free 0 s.key!  s "" __dbv_index_set  0 s.back!
        s.ifs@ da_len s.open!
        s.only@ nip if s s.only@ __dbv_index_set ret end
        s.file@ DbvFile.db@ s.table@ sq_table let t:SqTable in
            s.ifs@ da_len for i in
                s.ifs@ i da_get as DbvIf let q:DbvIf in
                    q.col@ 0 >= if
                        q.col@ t.rowid@ == t.keyed@ not and if 1
                        else
                            t q.col@ dbv_index_on let ix:SqIndex in
                                ix if s ix.name@ __dbv_index_set 1
                                else t.key@ if t t.key@ q.col@ dbv_usable? else 0 end end
                            end
                        end
                        if q.value@ dbv_places_copy s.key! s.open@ 1 - s.open! ret end
                    end
                end
            end
        end
    end
end

#__dbv_walk [*, s:DbvSet, back:flag | place:SqValues] -> [* | c:SqRows]
# A walk over the set (s.index, s.key), forwards or back, from the place (0:
# from its start, or its end).
word __dbv_walk
    let s:DbvSet back place:SqValues in
        s.file@ DbvFile.db@ s.index@ nip if s.index@ sq_rows_by else s.table@ sq_rows end let c:SqRows in
            defer on-failure c sq_rows_free end
            s.key@ if c s.key@ sq_only drop end
            s.back@ back bxor if
                c sq_reverse drop
                place if c place sq_to drop end
            else place if c place sq_from drop end end
            c
        end
    end
end

#__dbv_fits? [*, s:DbvSet, c:SqRows | x:SqValue] -> [* | flag:flag]
# Whether the conditions hold for the walk's row (x: room for two values).
word __dbv_fits?
    let s:DbvSet c:SqRows x:SqValue in
        s.open@ s.picks@ or not if 1 ret end
        x SqValue.size + as SqValue let y:SqValue in
            s.ifs@ da_len for i in
                s.ifs@ i da_get as DbvIf let q:DbvIf in
                    q.col@ 0 >= if
                        c q.col@ x dbv_value  q.value@ 0 y _sq_value_at
                        x y q.how@ _sq_order if 0 ret end
                    else
                        0 let has in
                            c.table@ sq_column_count for k in
                                c.table@ k sq_column_at SqColumn.slot@ 0 >= if
                                    c k sq_kind let j:SqKind in
                                        j SqKind.text == if 1 else q.number@ j SqKind.null != and j SqKind.blob != and end if
                                            c k sq_text q.text@ contains_ci? if 1 has! break end
                                        end
                                    end
                                end
                            end
                            has not if 0 ret end
                        end
                    end
                end
            end
        end
        1
    end
end

# ---------------------------------------------------------------------------
#  Its window
# ---------------------------------------------------------------------------

#dbv_row [*, s:DbvSet | i:int] -> [* | r:DbvRow]
# Row i of the window.
word dbv_row let s:DbvSet i in s.rows@ i da_get as DbvRow end end

#dbv_count [* | s:DbvSet] -> [* | n:int]
# The rows of the window.
word dbv_count DbvSet.rows@ da_len end

#dbv_number [*, s:DbvSet | i:int] -> [* | n:int]
# The number of the window's row i in the whole set, from 0; -1 when it is
# not known.
word dbv_number
    let s:DbvSet i in
        s.first@ 0 >= if s.first@ i + ret end
        s.at_end@ s.total@ 0 >= and if s.total@ s.rows@ da_len - i + ret end
        -1
    end
end

#dbv_start [* | s:DbvSet] -> [*]
# The window is at the start of the set, and empty (dbv_more fills it).
word dbv_start let s:DbvSet in s dbv_clear 1 s.at_start! 0 s.first! end end

#dbv_end [* | s:DbvSet] -> [*]
# At its end (dbv_less fills it).
word dbv_end
    let s:DbvSet in s dbv_clear 1 s.at_end! s.list@ if s.list@ da_len s.first! end end
end

#dbv_go [*, s:DbvSet | place:SqValues] -> [*]
# At a place, which is copied: dbv_more reads the row there first, or when
# there is none the one after it.
word dbv_go
    let s:DbvSet place:SqValues in
        place dbv_places_copy place dbv_places_copy let a:SqValues b:SqValues in
            s dbv_clear a s.after! b s.before! 1 s.with_after!
        end
    end
end

#dbv_go_number [*, s:DbvSet | n:int] -> [*]
# Before row n of a sorted set.
word dbv_go_number
    let s:DbvSet n in s dbv_clear n 0 max s.list@ da_len min s.first! s.first@ 0 == s.at_start! end
end

#__dbv_drop [*, s:DbvSet, n:int | front:flag] -> [*]
# Forgets n rows of the window at one end.
word __dbv_drop
    let s:DbvSet n front in
        s.rows@ da_len let len in
            front if
                n for i in s i dbv_row dbv_row_free end
                s.rows@ da_data dup n 8 * + len n - 8 * memmove
                s.first@ 0 >= if s.first@ n + s.first! end
                0 s.at_start!
                s.before@ __dbv_places_free s 0 dbv_row DbvRow.place@ dbv_places_copy s.before!
            else
                n for i in s len 1 - i - dbv_row dbv_row_free end
                0 s.at_end!  0 s.with_after!
                s.after@ __dbv_places_free s len n - 1 - dbv_row DbvRow.place@ dbv_places_copy s.after!
            end
            s.rows@ len n - da_truncate drop
        end
    end
end

#__dbv_list_walk [*, s:DbvSet, n:int | c:SqRows] -> [*, c:SqRows | there:flag]
# A walk on row n of a sorted set; there 0: the row is gone.  c is the walk
# of the row before (0: none), which is used again or freed.
word __dbv_list_walk
    let s:DbvSet n c:SqRows in
        defer on-failure c if c sq_rows_free end end
        s.keyed@ if
            c if c sq_rows_free 0 as SqRows c! end
            s 0 s.list@ n da_get as SqValues __dbv_walk c!
            c sq_next if c dbv_place let p:SqValues in p s.list@ n da_get as SqValues dbv_same? p sq_values_free end else 0 end
        else
            c not if s.file@ DbvFile.db@ s.table@ sq_rows c! end
            c s.list@ n da_get sq_find
        end
        let there in c there end
    end
end

#__dbv_list_read [*, s:DbvSet, n:int, until:int | back:flag] -> [* | done:flag]
# dbv_more and dbv_less in a sorted set.
word __dbv_list_read
    0 as SqRows SqValue.size 2 * halloc as SqValue let s:DbvSet want until back c:SqRows x:SqValue in
        defer x hfree c if c sq_rows_free end end
        s.list@ da_len let len in
            begin
                # (where it goes on: beside the window, or in vain searched on)
                back if s.first@ 1 - s.seen@ - else s.first@ s.rows@ da_len + s.seen@ + end let n in
                    n 0 < if 1 s.at_start! 1 ret end
                    n len >= if 1 s.at_end! 1 ret end
                    want 0 <= if 1 ret end
                    0 let there in
                        s n c 0 as SqRows c! __dbv_list_walk there! c!
                        there s.picks@ and if s c x __dbv_fits? else s.picks@ not end if
                            there if s.file@ c dbv_row_read
                            else s.keyed@ if s.list@ n da_get as SqValues dbv_places_copy else sq_values_new dup s.list@ n da_get sq_add_int end __dbv_row_gone end
                            let r:DbvRow in
                                n r.number!
                                back if s.rows@ 0 r da_insert s.rows! s.first@ 1 - s.first! else s.rows@ r da_push s.rows! end
                            end
                            want 1 - want!
                        else s.seen@ 1 + s.seen! end
                    end
                end
                until DBV_ALL != if monotonic_ns until >= if 0 ret end end
            again
        end
    end
end

#__dbv_read [*, s:DbvSet, n:int, until:int | back:flag] -> [* | done:flag]
word __dbv_read
    let s:DbvSet want until back in
        s.list@ if s want until back __dbv_list_read ret end
        back if s.at_start@ else s.at_end@ end want 0 <= or if 1 ret end
        s back back if s.before@ else s.after@ end __dbv_walk
        SqValue.size 2 * halloc as SqValue
        back if s.before@ else s.after@ end
        back if 0 else s.with_after@ end
        16 da_new
        let c:SqRows x:SqValue from:SqValues with_from got in
            defer
                # (those read backwards go in front in one go)
                got da_len let k in
                    k if
                        s.rows@ da_len let old in
                            k for i in s.rows@ 0 da_push s.rows! end
                            s.rows@ da_data let p in
                                p k 8 * + p old 8 * memmove
                                k for i in p i 8 * + got k 1 - i - da_get ! end
                            end
                        end
                        s.first@ 0 > if s.first@ k - 0 max s.first! end
                    end
                end
                got da_free  c sq_rows_free  x hfree
                # (the place gone to can be less than a whole key: from now on it is the first row's)
                with_from s.rows@ da_len 0 > and if s.before@ __dbv_places_free s 0 dbv_row DbvRow.place@ dbv_places_copy s.before! end
            end
            0 let looked in
                begin
                    c sq_next not if
                        back if 1 s.at_start! 0 s.first!
                        else
                            1 s.at_end!
                            s.first@ 0 >= if s.first@ s.rows@ da_len + s.total! end
                        end
                        1 ret
                    end
                    looked 0 == from 0 != and with_from not and if
                        # (the row it was on before)
                        c dbv_place let p:SqValues in p from dbv_same? p sq_values_free end
                    else 0 end
                    looked 1 + looked!
                    not if
                        s.seen@ 1 + s.seen!
                        s c x __dbv_fits? if
                            s.file@ c dbv_row_read let r:DbvRow in
                                back if got r da_push got! else s.rows@ r da_push s.rows! end
                            end
                            want 1 - want!
                        end
                    end
                    looked 63 band 0 == until DBV_ALL != and if monotonic_ns until >= else 0 end want 0 == or if
                        c dbv_place back if s.before@ __dbv_places_free s.before! else s.after@ __dbv_places_free s.after! 0 s.with_after! end
                        want 0 == ret
                    end
                again
            end
        end
    end
end

#dbv_more [*, s:DbvSet, n:int | until:int] -> [* | done:flag]
# Reads up to n rows after those of the window: 1 when that is done or there
# are no more (s.at_end@), 0 when the time was over before.
word dbv_more
    let s:DbvSet n until in
        s n until 0 __dbv_read let done in
            s.rows@ da_len DBV_WINDOW > if s s.rows@ da_len DBV_WINDOW 3 * 4 / - 1 __dbv_drop end
            done
        end
    end
end

#dbv_less [*, s:DbvSet, n:int | until:int] -> [* | done:flag]
# Reads up to n rows before those of the window.
word dbv_less
    let s:DbvSet n until in
        s n until 1 __dbv_read let done in
            s.rows@ da_len DBV_WINDOW > if s s.rows@ da_len DBV_WINDOW 3 * 4 / - 0 __dbv_drop end
            done
        end
    end
end

#dbv_walk_at [*, s:DbvSet | place:SqValues] -> [* | c:SqRows]
# A walk on the row at the place, 0 when it is not there any more.  (For its
# whole values.  sq_rows_free it.)
word dbv_walk_at
    let s:DbvSet place:SqValues in
        s 0 place __dbv_walk let c:SqRows in
            defer on-failure c sq_rows_free end
            c sq_next if c dbv_place let p:SqValues in p place dbv_same? p sq_values_free end else 0 end
            not if c sq_rows_free 0 as SqRows c! end
            c
        end
    end
end

#dbv_own_place [* | c:SqRows] -> [* | place:SqValues]
# The place of the walk's row in its table's own order (a new list).
word dbv_own_place
    let c:SqRows in
        c.table@ SqTable.key@ let key:SqIndex in
            key 0 == if sq_values_new dup c sq_rowid sq_add_int ret end
            sq_values_new let vs:SqValues in
                defer on-failure vs sq_values_free end
                key.keys@ da_len for i in vs c key i sq_key_at SqKey.column@ dbv_add end
                vs
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Counting
# ---------------------------------------------------------------------------

#dbv_count_step [*, s:DbvSet | until:int] -> [* | done:flag]
# Counts the set's rows (s.counted@ so far), those that no condition has to be
# looked at for; s.total@ is then known.
word dbv_count_step
    let s:DbvSet until in
        s.total@ 0 >= s.open@ or if 1 ret end
        s.list@ if s.list@ da_len s.total! 1 ret end
        s 0 s.count_at@ __dbv_walk let c:SqRows in
            defer c sq_rows_free end
            s.count_at@ 0 != let again_ in
                begin
                    c again_ if 1 else 2000 end sq_skip let k in
                        # (the first of a further step was counted, when it is still there)
                        again_ k 0 > and if c dbv_place let p:SqValues in p s.count_at@ dbv_same? p sq_values_free end if 0 k! end end
                        s.counted@ k + s.counted!
                        c.state@ 1 != if s.counted@ s.total! 1 ret end
                        0 again_!
                    end
                    until DBV_ALL != if monotonic_ns until >= else 0 end if
                        c dbv_place s.count_at@ __dbv_places_free s.count_at!
                        0 ret
                    end
                again
            end
        end
    end
end

#dbv_lead_step [*, s:DbvSet | until:int] -> [* | done:flag]
# Counts the rows before the window when it began in the middle: s.first@ is
# then known, and dbv_number too.
word dbv_lead_step
    let s:DbvSet until in
        s.first@ 0 >= s.open@ or s.list@ or s dbv_count 0 == or if 1 ret end
        s.lead_to@ 0 == if s 0 dbv_row DbvRow.place@ dbv_places_copy s.lead_to! end
        s 0 s.lead_at@ __dbv_walk let c:SqRows in
            defer c sq_rows_free end
            s.back@ if c s.lead_to@ sq_from else c s.lead_to@ sq_to end drop
            s.lead_at@ 0 != let again_ in
                begin
                    c again_ if 1 else 2000 end sq_skip let k in
                        again_ k 0 > and if c dbv_place let p:SqValues in p s.lead_at@ dbv_same? p sq_values_free end if 0 k! end end
                        s.lead@ k + s.lead!
                        c.state@ 1 != if
                            s.lead@ 1 - let n in
                                s dbv_count for i in
                                    s i dbv_row DbvRow.place@ s.lead_to@ dbv_same? if n i - 0 max s.first! break end
                                end
                            end
                            s __dbv_lead_forget  s.first@ 0 >= ret
                        end
                        0 again_!
                    end
                    until DBV_ALL != if monotonic_ns until >= else 0 end if
                        c dbv_place s.lead_at@ __dbv_places_free s.lead_at!
                        0 ret
                    end
                again
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Another order
# ---------------------------------------------------------------------------

#dbv_order [*, s:DbvSet, col:int | desc:flag] -> [* | done:flag]
# The rows by the column (-1: the order dbv_plan gives them): 1 when an index or the
# table has them in that order, and the set is at its start; 0 when they are
# to be sorted (dbv_sort_new), which reads all of them.
word dbv_order
    let s:DbvSet col desc in
        desc 0 != desc!
        col 0 < if s dbv_plan desc s.back! s dbv_start 1 ret end
        # (few rows of many are sorted sooner than an index is gone through)
        s.only@ nip s.list@ 0 != s.ifs@ da_len 0 > and or if 0 ret end
        s.file@ DbvFile.db@ s.table@ sq_table 0 "" let t:SqTable own name:str in
            col t.rowid@ == t.keyed@ not and own!
            own not t.key@ 0 != and if
                t t.key@ col dbv_usable? if 1 own! desc t.key@ 0 sq_key_at SqKey.desc@ bxor desc! end
            end
            own not if
                t col dbv_index_on let ix:SqIndex in
                    ix not if 0 ret end
                    ix.name@ name!  desc ix 0 sq_key_at SqKey.desc@ bxor desc!
                end
            end
            # (a key of another index: its rows are not in this order)
            s.key@ 0 != if own if 1 else s.index@ name streq_ci not end if 0 ret end end
            s dbv_clear s __dbv_list_free s dbv_recount
            s name __dbv_index_set  desc s.back!
            s dbv_start
            1
        end
    end
end

#dbv_by [*, s:DbvSet | name:str] -> [*]
# The rows in the order of the index with that name, only those it has.
word dbv_by
    let s:DbvSet name:str in
        s.file@ DbvFile.db@ name sq_index let ix:SqIndex in
            ix.computed@ if SQ_UNSUPPORTED ix.name@ "the index %s is on an expression: its table can be shown, not its order" sprintf __dbv_fail end
            ix.keys@ da_len for i in
                ix i sq_key_at let k:SqKey in
                    k.collation@ SqCollation.other == if
                        SQ_UNSUPPORTED ix.name@ k.collation_name@ "the index %s has the order %s, which only the program that made it knows" sprintf __dbv_fail
                    end
                end
            end
            ix.partial@ if s.only@ nip if s.only@ str_free end ix.name@ str_copy s.only! end
        end
        s dbv_clear s __dbv_list_free s dbv_recount
        s.key@ __dbv_places_free 0 s.key!  s.ifs@ da_len s.open!
        s name __dbv_index_set  0 s.back!
        s dbv_start
    end
end

const DBV_SORT_ROOM 0x40000000          # a sort takes no more memory than about this

#dbv_sort_new [*, s:DbvSet, col:int | desc:flag] -> [* | q:DbvSort]
# Begins to sort the set's rows by the column, which leaves the set as it is
# until dbv_sort_done.
word dbv_sort_new
    let s:DbvSet col desc in
        DbvSort.size halloc as DbvSort let q:DbvSort in
            q DbvSort.size memzero
            s q.set!  s dbv_narrow q.from!  q.from@ dbv_plan
            col q.col! desc 0 != q.desc!
            s.file@ DbvFile.db@ s.table@ sq_table col sq_column_at SqColumn.collation@ q.how!
            1024 q.room!  q.room@ DbvItem.size * blk_alloc q.items!
            65536 arena_new q.texts!
            q
        end
    end
end
must-use

#dbv_sort_free [* | q:DbvSort] -> [*]
# Ends a sort, done or not.
word dbv_sort_free
    let q:DbvSort in
        q.items@ if
            q.from@ DbvSet.keyed@ if q.count@ for i in q.items@ i DbvItem.size * + as DbvItem DbvItem.id@ as SqValues sq_values_free end end
            q.items@ q.room@ DbvItem.size * blk_free
        end
        q.other@ if q.other@ q.room@ DbvItem.size * blk_free end
        q.from@ dbv_set_free  q.texts@ arena_free q.at@ __dbv_places_free q hfree
    end
end

#__dbv_sort_add [*, q:DbvSort | c:SqRows] -> [*]
# The walk's row.
word __dbv_sort_add
    let q:DbvSort c:SqRows in
        q.count@ q.room@ == if
            q.room@ 2 * DbvItem.size * blk_alloc let new in
                new q.items@ q.count@ DbvItem.size * memcpy 2drop
                q.items@ q.room@ DbvItem.size * blk_free  new q.items!  q.room@ 2 * q.room!
            end
        end
        q.items@ q.count@ DbvItem.size * + as DbvItem let e:DbvItem in
            c q.col@ e as SqValue dbv_value
            q.size@ DbvItem.size 2 * + q.size!
            e.kind@ as SqKind SqKind.text >= if
                # (SQLite compares the texts as they are in the file)
                c.db@ Sqlite.encoding@ let enc in
                    e.kind@ as SqKind SqKind.text == q.how@ SqCollation.binary == and enc 1 != and if
                        q.from@ DbvSet.file@ DbvFile.sb@ strbuf_reset e.v@ as ptr e.n@ enc 3 == _sq_utf8>utf16 strbuf_str e.n! as int e.v!
                    end
                end
                q.size@ e.n@ + q.size!
                q.texts@ e.v@ as ptr e.n@ arena_strdup drop as int e.v!
            end
            c.table@ SqTable.keyed@ if c dbv_own_place q.size@ 200 + q.size! else c sq_rowid end e.id!
            q.count@ 1 + q.count!
            q.size@ DBV_SORT_ROOM > if
                SQ_UNSUPPORTED "sorting these rows takes more than a gigabyte of memory; an index on the column would do it without" str_copy __dbv_fail
            end
        end
    end
end

#__dbv_sort_read [*, q:DbvSort | until:int] -> [* | done:flag]
word __dbv_sort_read
    let q:DbvSort until in
        q.from@ let s:DbvSet in
            s 0 q.at@ __dbv_walk SqValue.size 2 * halloc as SqValue q.at@ 0 let c:SqRows x:SqValue from:SqValues looked in
                defer c sq_rows_free x hfree end
                begin
                    c sq_next not if 1 q.read! 1 ret end
                    looked 0 == from 0 != and if c dbv_place let p:SqValues in p from dbv_same? p sq_values_free end else 0 end
                    looked 1 + looked!
                    not if
                        q.seen@ 1 + q.seen!
                        s c x __dbv_fits? if q c __dbv_sort_add end
                    end
                    looked 63 band 0 == until DBV_ALL != and if monotonic_ns until >= else 0 end if
                        c dbv_place q.at@ __dbv_places_free q.at!
                        0 ret
                    end
                again
            end
        end
    end
end

#__dbv_sort_after? [*, q:DbvSort, x:DbvItem | y:DbvItem] -> [* | flag:flag]
# Whether x comes after y.
word __dbv_sort_after?
    let q:DbvSort x:DbvItem y:DbvItem in
        x as SqValue y as SqValue q.how@ _sq_order let o in q.desc@ if o 0 < else o 0 > end end
    end
end

#dbv_sort_step [*, q:DbvSort | until:int] -> [* | done:flag]
word dbv_sort_step
    let q:DbvSort until in
        q.read@ not if q until __dbv_sort_read not if 0 ret end end
        q.run@ 0 == if 1 q.run! q.room@ DbvItem.size * blk_alloc q.other! end
        begin
            q.run@ q.count@ >= if 1 ret end
            q.lo@ q.count@ >= if
                q.items@ q.other@ q.items! q.other!
                q.run@ 2 * q.run!  0 q.lo! 0 q.a! 0 q.b! 0 q.out!
            else
                q.lo@ q.run@ + q.count@ min q.run@ q.lo@ + q.run@ + q.count@ min q.lo@ q.a@ + let mid hi i in
                    mid q.b@ + let j in
                        4096 for n in
                            q.out@ hi >= if break end
                            i mid >= if 1
                            elif j hi >= if 0
                            else q q.items@ i DbvItem.size * + as DbvItem q.items@ j DbvItem.size * + as DbvItem __dbv_sort_after? end
                            if j j 1 + j! else i i 1 + i! end let from in
                                q.other@ q.out@ DbvItem.size * + q.items@ from DbvItem.size * + DbvItem.size memcpy 2drop
                            end
                            q.out@ 1 + q.out!  q.steps@ 1 + q.steps!
                        end
                        i q.lo@ - q.a!  j mid - q.b!
                    end
                    q.out@ hi >= if hi q.lo! 0 q.a! 0 q.b! end
                end
                until DBV_ALL != if monotonic_ns until >= if 0 ret end end
            end
        again
    end
end

#dbv_sort_part [* | q:DbvSort] -> [* | part:int]
# How much of the merging is done, in hundredths; -1 while rows are read.
word dbv_sort_part
    let q:DbvSort in
        q.run@ 0 == if -1 ret end
        q.count@ 2 < if 100 ret end
        # (as many rounds as doublings of 1 up to the count)
        0 1 let rounds n in
            while n q.count@ < do n 2 * n! rounds 1 + rounds! end
            q.steps@ 100 * q.count@ rounds * /
        end
    end
end

#dbv_sort_done [* | q:DbvSort] -> [*]
# The set has the order now, and is at its start.
word dbv_sort_done
    let q:DbvSort in
        q.set@ q.count@ da_new let s:DbvSet list in
            q.count@ for i in list q.items@ i DbvItem.size * + as DbvItem DbvItem.id@ da_push list! end
            0 q.count!
            s dbv_clear s __dbv_list_free s dbv_recount
            s "" __dbv_index_set  s.key@ __dbv_places_free 0 s.key!  0 s.back!
            list s.list!  0 s.open!
            list da_len s.total!  s dbv_start
        end
    end
end

# ---------------------------------------------------------------------------
#  Another set of the same rows
# ---------------------------------------------------------------------------

#__dbv_ifs_copy [*, s:DbvSet | n:DbvSet] -> [*]
word __dbv_ifs_copy
    let s:DbvSet n:DbvSet in
        s.ifs@ da_len for i in
            s.ifs@ i da_get as DbvIf let q:DbvIf in n q.col@ q.value@ if q.value@ dbv_places_copy else 0 as SqValues end q.text@ __dbv_if end
        end
    end
end

#dbv_narrow [* | s:DbvSet] -> [* | n:DbvSet]
# A set of the same table with the same conditions, for more of them (then
# dbv_plan).
word dbv_narrow
    let s:DbvSet in
        s.file@ s.table@ dbv_set let n:DbvSet in
            s n __dbv_ifs_copy  s.only@ nip if s.only@ str_copy n.only! end
            n
        end
    end
end
must-use

#dbv_like [* | s:DbvSet] -> [* | n:DbvSet]
# A set with the same rows in the same order, to look for one in it with
# further conditions (dbv_has, dbv_is; they do not change the order).  It
# borrows a sorted set's list, so it is freed first.
word dbv_like
    let s:DbvSet in
        s.file@ s.table@ dbv_set let n:DbvSet in
            n s.index@ __dbv_index_set  s.back@ n.back!  s.key@ if s.key@ dbv_places_copy n.key! end
            s n __dbv_ifs_copy
            n.ifs@ da_len 1 + n.open!
            s.list@ if s.list@ n.list! 1 n.listed! 1 n.picks! end
            n
        end
    end
end
must-use

# ---------------------------------------------------------------------------
#  Foreign keys
# ---------------------------------------------------------------------------

#__dbv_word [*, sql:str | at:int] -> [*, at:int | word:str]
# The next word, name, number or sign of the statement from byte `at` on
# (blanks and comments passed over), and where it ends; "" at the end.
word __dbv_word
    let p n at in
        begin
            at n >= if n "" ret end
            p at + c@ at 1 + n < if p at + 1 + c@ else 0 end let c d in
                c 33 < if at 1 + at!
                elif c '-' == d '-' == and if while at n < if p at + c@ '\n' != else 0 end do at 1 + at! end
                elif c '/' == d '*' == and if
                    at 2 + at!
                    while at 1 + n < if p at + c@ '*' == p at + 1 + c@ '/' == and not else 0 end do at 1 + at! end
                    at 2 + at!
                else
                    at let from in
                        c '"' == c '\'' == or c '`' == or c '[' == or if
                            c '[' == if ']' else c end let q in
                                at 1 + at!
                                begin
                                    at n >= if break end
                                    p at + c@ q == if
                                        # (twice is one of them inside)
                                        at 1 + n < q ']' != and if p at + 1 + c@ q == else 0 end if at 1 + at! else break end
                                    end
                                    at 1 + at!
                                again
                                at 1 + n min at!
                            end
                        else
                            begin
                                at n >= if break end
                                p at + c@ let k in k is_alnum? k '_' == or k '$' == or k 127 > or not if break end end
                                at 1 + at!
                            again
                            at from == if at 1 + at! end
                        end
                        at p from + at from - ret
                    end
                end
            end
        again
    end
end

#dbv_keys [* | t:SqTable] -> [* | keys:ptr]
# The table's foreign keys: a da of DbvKeys (dbv_keys_free).
word dbv_keys
    4 da_new 512 arena_new_heap let t:SqTable keys names in
        defer names arena_free end
        t.sql@ 0 0 1 0 -1 let sql:str at depth start cols col in
            defer cols if cols da_free end end
            begin
                sql at __dbv_word let w:str in at!
                    w.len 0 == if break end
                    w "(" streq if depth 1 + depth! depth 1 == start! continue end
                    w ")" streq if depth 1 - depth! depth 0 <= if break end continue end
                    depth 1 != if continue end
                    w "," streq if 1 start! -1 col! cols if cols da_free 0 cols! end continue end
                    start if
                        0 start!
                        w "foreign" streq_ci if
                            2 da_new cols!
                            sql at __dbv_word 2drop at!                # KEY
                            sql at __dbv_word 2drop at!                # (
                            begin
                                sql at __dbv_word let c:str in at!
                                    c.len 0 == c ")" streq or if break end
                                    c "," streq not if cols t names c _sq_name sq_column da_push cols! end
                                end
                            again
                        elif w "constraint" streq_ci if
                            sql at __dbv_word 2drop at!
                            1 start!
                        else t names w _sq_name sq_column col! end
                        continue
                    end
                    w "references" streq_ci if
                        DbvKey.size halloc as DbvKey let k:DbvKey in
                            sql at __dbv_word let to:str in at! names to _sq_name str_copy k.table! end
                            strlist_new k.to!
                            cols if cols k.cols! 0 cols! else 1 da_new col da_push k.cols! end
                            sql at __dbv_word let next c:str in
                                c "(" streq if
                                    next at!
                                    begin
                                        sql at __dbv_word let n:str in at!
                                            n.len 0 == n ")" streq or if break end
                                            n "," streq not if k.to@ names n _sq_name str_copy strlist_push k.to! end
                                        end
                                    again
                                end
                            end
                            keys k da_push keys!
                        end
                    end
                end
            again
        end
        keys
    end
end

#dbv_keys_free [* | keys:ptr] -> [*]
word dbv_keys_free
    let keys in
        keys da_len for i in
            keys i da_get as DbvKey let k:DbvKey in
                k.to@ strlist_len for j in k.to@ j strlist_get str_free end
                k.table@ str_free k.cols@ da_free k.to@ strlist_free k hfree
            end
        end
        keys da_free
    end
end

#dbv_key_to [*, k:DbvKey, t:SqTable | i:int] -> [* | col:int]
# The column of the table t, which the key refers to, that its column i is a
# value of, -1: there is none.
word dbv_key_to
    -1 let k:DbvKey t:SqTable i to in
        k.to@ strlist_len if
            i k.to@ strlist_len < if t k.to@ i strlist_get sq_column to! end
        elif t.rowid@ 0 >= if i 0 == if t.rowid@ to! end
        else
            t.uniques@ da_len for j in
                t.uniques@ j da_get as SqIndex let ix:SqIndex in
                    ix.primary@ i ix.count@ < and if ix i sq_key_at SqKey.column@ to! end
                end
            end
        end
        to
    end
end

#dbv_referred [*, f:DbvFile, k:DbvKey | vs:SqValues] -> [* | s:DbvSet]
# The rows that the key's values (in the order of its columns) refer to; 0
# when one is NULL.
word dbv_referred
    SqValue.size halloc as SqValue let f:DbvFile k:DbvKey vs:SqValues v:SqValue in
        defer v hfree end
        vs.count@ for i in vs i v _sq_value_at v.kind@ SqKind.null == if 0 as DbvSet ret end end
        f.db@ k.table@ sq_table f k.table@ dbv_set let t:SqTable s:DbvSet in
            defer on-failure s dbv_set_free end
            64 strbuf_new let sb in
                defer sb strbuf_free end
                k.cols@ da_len for i in
                    k t i dbv_key_to let to in
                        to 0 < if SQ_NOT_FOUND k.table@ "%s does not have the column that the foreign key names" sprintf __dbv_fail end
                        vs i v _sq_value_at
                        # (compared as the column it names would keep it)
                        v t to sq_column_at SqColumn.affinity@ sb strbuf_reset _sq_apply
                        sq_values_new let one:SqValues in one v _sq_add_value s to one dbv_is end
                    end
                end
            end
            s dbv_plan
            s
        end
    end
end

#dbv_follow [*, f:DbvFile, k:DbvKey | c:SqRows] -> [* | s:DbvSet]
# The rows that the walk's row refers to by the key; 0 when it has NULL there.
word dbv_follow
    sq_values_new let f:DbvFile k:DbvKey c:SqRows vs:SqValues in
        defer vs sq_values_free end
        k.cols@ da_len for i in
            k.cols@ i da_get let col in
                col 0 < if SQ_NOT_FOUND "the foreign key names a column that the table does not have" str_copy __dbv_fail end
                vs c col dbv_add
            end
        end
        f k vs dbv_referred
    end
end
