# sqlite_sql - what a database file of SQLite says about its tables: the text
# of CREATE TABLE and CREATE INDEX read into structs
#
# sqlite.sl imports it; a program wants its structs only:
#
#   t.name@ puts                                  # an SqTable
#   t sq_column_count for i in
#       t i sq_column_at let col:SqColumn in col.name@ puts col.type@ puts end
#   end
#
# A database file keeps no list of columns: it keeps the statement that made
# the table, as text.  The columns, their types, the keys and which index
# SQLite made by itself for a UNIQUE follow from it.

import stdlib.sl
import str.sl
import strbuf.sl
import float.sl
import dyn_arr.sl
import arena.sl
import enum.sl
import except.sl

# ---------------------------------------------------------------------------
#  Values
# ---------------------------------------------------------------------------

# What a value is, in the order in which SQLite sorts them (a number is int or
# real).
enum SqKind null int real text blob end

# A value: v is the integer, the double's bits, or the text's or blob's
# address and n its length.
struct SqValue
    field kind SqKind
    field v 8
    field n i64
end

# What a column makes of the values put in it.
enum SqAffinity blob text numeric integer real end

# How texts are compared.  `other`: a collation of the program that made the
# file; only the order of the bytes is known to it.
enum SqCollation binary nocase rtrim other end

#sq_collation [* | name:str] -> [* | c:SqCollation]
# The collation of that name.
word sq_collation
    let s:str in
        s "BINARY" streq_ci if SqCollation.binary
        elif s "NOCASE" streq_ci if SqCollation.nocase
        elif s "RTRIM" streq_ci if SqCollation.rtrim
        else SqCollation.other end
    end
end

#sq_affinity [* | type:str] -> [* | a:SqAffinity]
# The affinity of a column declared with that type ("" for none).
word sq_affinity
    let s:str in
        s "int" contains_ci? if SqAffinity.integer ret end
        s "char" contains_ci? s "clob" contains_ci? or s "text" contains_ci? or if SqAffinity.text ret end
        s.len 0 == s "blob" contains_ci? or if SqAffinity.blob ret end
        s "real" contains_ci? s "floa" contains_ci? or s "doub" contains_ci? or if SqAffinity.real ret end
        SqAffinity.numeric
    end
end

# ---------------------------------------------------------------------------
#  Numbers and texts
# ---------------------------------------------------------------------------

#__sq_blank? [* | c:byte] -> [* | flag:flag]
word __sq_blank? let c in c ' ' == c 9 >= c 13 <= and or end end

#_sq_number_text [* | s:str] -> [*, n:int, real:flag | all:flag]
# How many bytes of s, from its first, are a number as SQLite reads one
# (blanks before it counted), whether it has a point or an exponent, and
# whether it is all of s but for blanks.  0 bytes: it is none.
word _sq_number_text
    let s:str in
        0 0 0 0 let i digits real end_ in
            while i s.len < if s.ptr i + u8@ __sq_blank? else 0 end do i 1 + i! end
            i s.len < if s.ptr i + u8@ dup '-' == swap '+' == or else 0 end if i 1 + i! end
            while i s.len < if s.ptr i + u8@ '0' - 10 u< else 0 end do i 1 + i!  digits 1 + digits! end
            i s.len < if s.ptr i + u8@ '.' == else 0 end if
                i 1 + i!  1 real!
                while i s.len < if s.ptr i + u8@ '0' - 10 u< else 0 end do i 1 + i!  digits 1 + digits! end
            end
            digits 0 == if 0 0 0 ret end
            i end_!
            # an exponent counts with a digit only
            i s.len < if s.ptr i + u8@ 32 bor 'e' == else 0 end if
                i 1 + let j in
                    j s.len < if s.ptr j + u8@ dup '-' == swap '+' == or else 0 end if j 1 + j! end
                    j s.len < if s.ptr j + u8@ '0' - 10 u< else 0 end if
                        while j s.len < if s.ptr j + u8@ '0' - 10 u< else 0 end do j 1 + j! end
                        j end_!  1 real!
                    end
                end
            end
            end_ i!
            while i s.len < if s.ptr i + u8@ __sq_blank? else 0 end do i 1 + i! end
            end_ real i s.len ==
        end
    end
end

#_sq_text_int [* | s:str] -> [*, n:int | fits:flag]
# The digits of s (blanks and a sign before them) as an integer; fits is 0,
# and n the largest or least there is, when it is too large.
word _sq_text_int
    let s:str in
        0 0 0 1 let i minus n fits in
            while i s.len < if s.ptr i + u8@ __sq_blank? else 0 end do i 1 + i! end
            i s.len < if s.ptr i + u8@ dup '-' == minus! dup '-' == swap '+' == or else 0 end if i 1 + i! end
            # (counted downwards: the least integer has no positive)
            while i s.len < if s.ptr i + u8@ '0' - 10 u< else 0 end do
                s.ptr i + u8@ '0' - let d in
                    n -922337203685477580 < n -922337203685477580 == d 8 > and or if 0 fits! end
                    n 10 * d - n!
                end
                i 1 + i!
            end
            minus not n 0x8000000000000000 == and if 0 fits! end
            fits not if minus if 0x8000000000000000 else 0x7fffffffffffffff end 0
            else minus if n else n neg end 1 end
        end
    end
end
wrapping

#_sq_text_real [* | s:str] -> [* | x:float]
# The number at the start of s as a double, 0.0 for none.
word _sq_text_real
    let s:str in
        s _sq_number_text 2drop let n in
            0 let i in
                while i n < if s.ptr i + u8@ dup __sq_blank? swap '+' == or else 0 end do i 1 + i! end
                i n == if 0.0 as float ret end
                s.ptr i + n i - str>float drop as float
            end
        end
    end
end

#_sq_real_whole? [* | x:float] -> [*, n:int | flag:flag]
# Whether the double is an integer of 64 bits, and which.  (The outermost
# ones are left as they are, as SQLite does.)
word _sq_real_whole?
    let x:float in
        x -9.2e18 f> x 9.2e18 f< and not if 0 0 ret end
        x float>int let n in n n int>float x f== end
    end
end

#__sq_tie? [* | x:float] -> [* | flag:flag]
# Whether the double lies in the middle between two numbers of 15 digits, as
# far as 19 digits of it say (SQLite looks at no more).
word __sq_tie?
    19 f>str_g let s:str in
        0 0 let n last in
            s.len for i in
                s.ptr i + u8@ let b in
                    b 'e' == if break end
                    b '0' - 10 u< if n b '0' != or if n 1 + n! b last! end end
                end
            end
            n 16 == last '5' == and
        end
    end
end

#_sq_real_text [*, sb:ptr | x:float] -> [* | sb:ptr]
# The double as SQLite makes a text of it: 15 digits, always with a point.
word _sq_real_text
    let sb x:float in
        # (of two that are as near C takes the even one, SQLite the greater)
        x __sq_tie? if x as int 1 + as float x! end
        x finf? if sb x 0.0 f< if "-Inf" else "Inf" end strbuf_append ret end
        x 0.0 f== if sb "0.0" strbuf_append ret end          # (-0.0 too)
        x 15 f>str_g let s:str in
            s '.' index_of_byte 0 >= if sb s strbuf_append ret end
            s 'e' index_of_byte let e in
                e 0 < if sb s strbuf_append ".0" strbuf_append ret end
                sb s.ptr e strbuf_append ".0" strbuf_append s.ptr e + s.len e - strbuf_append
            end
        end
    end
end

#_sq_apply [*, v:SqValue, aff:SqAffinity | sb:ptr] -> [*]
# What a column of that affinity keeps of the value.  A text it makes is
# appended to sb, and is v's as long as sb does not grow.
word _sq_apply
    let v:SqValue aff:SqAffinity sb in
        v.kind@ let k:SqKind in
            k SqKind.null == k SqKind.blob == or aff SqAffinity.blob == or if ret end
            aff SqAffinity.text == if
                k SqKind.text == if ret end
                sb 40 strbuf_reserve drop
                sb strbuf_len let at in
                    k SqKind.int == if sb v.v@ strbuf_append_int drop else sb v.v@ as float _sq_real_text drop end
                    sb strbuf_data at + v.v!  sb strbuf_len at - v.n!  SqKind.text v.kind!
                end
                ret
            end
            k SqKind.text == if
                v.v@ as ptr v.n@ _sq_number_text let n real all in
                    n 0 == all not or if ret end
                    v.v@ as ptr n _sq_text_int real not and if v.v! SqKind.int v.kind!
                    else drop v.v@ as ptr n _sq_text_real v.v! SqKind.real v.kind! end
                end
            end
            aff SqAffinity.real == if
                v.kind@ SqKind.int == if v.v@ int>float v.v! SqKind.real v.kind! end
            elif v.kind@ SqKind.real == if
                v.v@ as float _sq_real_whole? if v.v! SqKind.int v.kind! else drop end
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Tables, columns, indexes
# ---------------------------------------------------------------------------

# How a column that is computed from others is kept.
enum SqComputed no virtual stored end

struct SqColumn
    field name str
    field type str              # as it is declared, "" for none
    field affinity SqAffinity
    field collation SqCollation
    field collation_name str
    field not_null i64
    field primary i64           # its place in the primary key, from 1; 0: not in it
    field computed SqComputed   # GENERATED ALWAYS AS: a virtual one is not in the file
    field default SqValue       # what rows from before the column was added have
    field has_default i64       # 0: none is declared (NULL);
    field default_sql str       # else its text
    field default_known i64     # 0: an expression, not a constant
    field slot i64              # its place in the row's record, -1: in none
end

# What a table is.
enum SqForm table view virtual end

# A foreign key: these columns name a row of another table.
struct SqForeign
    field next SqForeign*
    field names ptr             # 16 bytes for each column: its name
    field count i64
    field table str
    field to_names ptr          # the other table's columns; none: its primary key
    field to_count i64
    field on_delete str         # "CASCADE", "SET NULL", "SET DEFAULT", else ""
    field on_update str
    # (sqlite_write.sl's, once it looked at both tables)
    field parent SqTable*
    field index SqIndex*        # what the other's rows are found by, 0: the rowid
    field walk ptr              # (an SqRows that looks for them)
    field cols ptr              # the columns' numbers,
    field to_cols ptr           # the other's,
    field order ptr             # and which of them each column of the index is
end

struct SqTable
    field db ptr                # (the Sqlite it is of)
    field name str
    field sql str               # the statement that made it
    field form SqForm
    field root i64              # the page its tree starts at
    field columns ptr           # a da of SqColumns
    field indexes ptr           # a da of SqIndexes
    field triggers i64          # how many it has
    field rowid i64             # the INTEGER PRIMARY KEY's column, -1: none
    field keyed i64             # 1: WITHOUT ROWID, the rows lie in the primary key's order
    field strict i64
    field auto i64              # AUTOINCREMENT
    field counted i64           # (where its row in sqlite_sequence was last, 0: not known)
    field checks i64            # CHECK conditions it has
    field foreign i64           # REFERENCES and FOREIGN KEYs it has,
    field foreigns SqForeign*   # and what they say
    field conflicts i64         # ON CONFLICT clauses it has
    field width i64             # the values in a row's record
    field key SqIndex*          # the primary key of a WITHOUT ROWID table
    field problem str           # not "": why its statement could not be read
    field uniques ptr           # (a da of SqIndexes: the keys and UNIQUEs, in their order)
    field stale i64             # (1: the schema was read anew since)
end

# A column of an index.
struct SqKey
    field column i64            # the table's column, -1: the rowid, -2: an expression
    field name str
    field collation SqCollation
    field collation_name str
    field desc i64              # 1: the greatest first
end

struct SqIndex
    field table SqTable*
    field name str
    field sql str               # "" for one that SQLite made for a UNIQUE
    field root i64
    field keys ptr              # a da of SqKeys: those it is made on,
    field count i64             # so many; after them those that tell the row
    field unique i64
    field primary i64           # it is the PRIMARY KEY's
    field partial i64           # it has a WHERE: not all rows are in it
    field computed i64          # it is on an expression
    field problem str
    field stale i64
end

#sq_column_count [* | t:SqTable] -> [* | n:int]
word sq_column_count SqTable.columns@ da_len end

#sq_column_at [*, t:SqTable | i:int] -> [* | col:SqColumn]
# Column i of the table, from 0 (it is not checked).
word sq_column_at swap SqTable.columns@ swap da_get as SqColumn end

#sq_column [*, t:SqTable | name:str] -> [* | i:int]
# The number of the column with that name (in either case), or -1.  rowid,
# oid and _rowid_ are not among them.
word sq_column
    let t:SqTable name:str in
        t sq_column_count for i in
            t i sq_column_at SqColumn.name@ name streq_ci if i ret end
        end
        -1
    end
end

#sq_index_count [* | t:SqTable] -> [* | n:int]
word sq_index_count SqTable.indexes@ da_len end

#sq_index_at [*, t:SqTable | i:int] -> [* | ix:SqIndex]
# Index i of the table, from 0 (it is not checked).
word sq_index_at swap SqTable.indexes@ swap da_get as SqIndex end

#sq_key_at [*, ix:SqIndex | i:int] -> [* | k:SqKey]
# Column i of the index, from 0 (it is not checked).
word sq_key_at swap SqIndex.keys@ swap da_get as SqKey end

# ---------------------------------------------------------------------------
#  Reading a statement
# ---------------------------------------------------------------------------

# What a word of the statement is.
enum _SqWord none ident quoted literal sign end

# What is read, and where the reader is.  All of it lies in the arena, but the da
# lists.
struct _SqBuild
    field arena ptr
    field table SqTable*        # the table made, or 0: an index
    field index SqIndex*        # the index, or the key being read
    field column SqColumn*
    field desc i64
    field primary_desc i64      # a column's own PRIMARY KEY DESC, which is no rowid
    field sb ptr                # for texts
    field sql str
    field at i64                # the byte after the next word,
    field start i64             # its first,
    field word str              # the word
    field kind _SqWord
    field on str                # the table of an index
    field named i64             # where the name of the table or index begins
    field exists i64            # 1: IF NOT EXISTS
end

#__sq_zero [*, b:_SqBuild | size:int] -> [* | p:ptr]
word __sq_zero swap _SqBuild.arena@ swap arena_zalloc end

#_sq_name [*, arena:ptr | s:str] -> [* | s:str]
# A name without its quotes ("a""b", `a`, [a], 'a'), in the arena.
word _sq_name
    let arena s:str in
        s.len 2 >= if s.ptr u8@ dup '"' == over '`' == or over '\'' == or swap '[' == or else 0 end not if
            arena s arena_strdup ret
        end
        s.ptr u8@ dup '[' == if drop ']' end
        arena s.len arena_alloc 0 let q to n in
            1 let i in
                while i s.len 1 - < do
                    s.ptr i + u8@ let byte in
                        to n + byte u8!  n 1 + n!
                        # (a doubled quote stands for one)
                        i 1 + i!  byte q == if i 1 + i! end
                    end
                end
            end
            to n
        end
    end
end

#_sq_table_start [*, b:_SqBuild | name:str] -> [*]
word _sq_table_start
    let b:_SqBuild name:str in
        b SqTable.size __sq_zero as SqTable let t:SqTable in
            b.arena@ name _sq_name t.name!
            8 da_new t.columns!  4 da_new t.indexes!  4 da_new t.uniques!
            -1 t.rowid!
            t b.table!
        end
    end
end

#_sq_column_start [*, b:_SqBuild | name:str] -> [*]
word _sq_column_start
    let b:_SqBuild name:str in
        b SqColumn.size __sq_zero as SqColumn let c:SqColumn in
            b.arena@ name _sq_name c.name!
            "BINARY" c.collation_name!
            b.table@ let t:SqTable in t.columns@ c da_push t.columns! end
            c b.column!
        end
    end
end

#_sq_column_type [*, b:_SqBuild | type:str] -> [*]
word _sq_column_type
    let b:_SqBuild type:str in
        # (`INTEGER GENERATED ALWAYS AS ...`: the two words are not the type's)
        b.column@ let c:SqColumn in b.arena@ type arena_strdup c.type! end
    end
end

#_sq_key_start [*, b:_SqBuild | primary:int] -> [*]
# A PRIMARY KEY (1) or UNIQUE (0): an index with no columns yet.
word _sq_key_start
    let b:_SqBuild primary in
        b SqIndex.size __sq_zero as SqIndex let ix:SqIndex in
            2 da_new ix.keys!  1 ix.unique!  primary ix.primary!  b.table@ ix.table!
            b.table@ if b.table@ let t:SqTable in t.uniques@ ix da_push t.uniques! end end
            ix b.index!
        end
    end
end

#_sq_key_column [*, b:_SqBuild, name:str, collation:str | desc:int] -> [*]
# One more column of the key; collation "" for the column's own, name "" for
# an expression.
word _sq_key_column
    let b:_SqBuild name:str coll:str desc in
        b SqKey.size __sq_zero as SqKey let k:SqKey in
            name.len if b.arena@ name _sq_name k.name! end
            coll.len if b.arena@ coll _sq_name k.collation_name! end
            desc k.desc!
            name.len if -1 else -2 end k.column!
            b.index@ let ix:SqIndex in ix.keys@ k da_push ix.keys! end
        end
    end
end

#_sq_column_key [*, b:_SqBuild, primary:int | desc:int] -> [*]
# PRIMARY KEY or UNIQUE at the column itself.
word _sq_column_key
    let b:_SqBuild primary desc in
        b primary _sq_key_start
        b b.column@ SqColumn.name@ "" desc _sq_key_column
        # (the name is in the arena already, and has no quotes to take off)
        b.index@ SqIndex.keys@ 0 da_get as SqKey let k:SqKey in b.column@ SqColumn.name@ k.name! end
        primary desc and if 1 b.primary_desc! end
    end
end

#_sq_index_start [*, b:_SqBuild, name:str, table:str | unique:int] -> [*]
word _sq_index_start
    let b:_SqBuild name:str table:str unique in
        b 0 _sq_key_start
        b.arena@ table _sq_name b.on!
        b.index@ let ix:SqIndex in
            b.arena@ name _sq_name ix.name!  unique ix.unique!
        end
    end
end

#_sq_flag [*, b:_SqBuild | what:_SqFlag] -> [*]
# Something the table or the column has.
enum _SqFlag not_null check foreign conflict auto keyed strict virtual stored partial end
word _sq_flag
    let b:_SqBuild what in
        b.table@ b.column@ let t:SqTable c:SqColumn in
            what match
                [_SqFlag.not_null] => 1 c.not_null!
                [_SqFlag.check] => t.checks@ 1 + t.checks!
                [_SqFlag.foreign] => t.foreign@ 1 + t.foreign!
                [_SqFlag.conflict] => t.conflicts@ 1 + t.conflicts!
                [_SqFlag.auto] => 1 t.auto!
                [_SqFlag.keyed] => 1 t.keyed!
                [_SqFlag.strict] => 1 t.strict!
                [_SqFlag.virtual] => SqComputed.virtual c.computed!
                [_SqFlag.stored] => SqComputed.stored c.computed!
                [_SqFlag.partial] => b.index@ 1 SqIndex.partial!
            end
        end
    end
end

#_sq_default [*, b:_SqBuild | text:str] -> [*]
word _sq_default
    let b:_SqBuild s:str in
        b.column@ let c:SqColumn in 1 c.has_default!  b.arena@ s arena_strdup c.default_sql! end
    end
end

#_sq_column_collation [*, b:_SqBuild | name:str] -> [*]
word _sq_column_collation
    let b:_SqBuild s:str in
        b.column@ let c:SqColumn in
            b.arena@ s _sq_name c.collation_name!
            c.collation_name@ sq_collation c.collation!
        end
    end
end

# The statement is read word by word: b.kind and b.word are the next one, not
# taken yet.

#__sq_word_byte? [* | c:byte] -> [* | flag:flag]
word __sq_word_byte?
    let c in c 32 bor 'a' - 26 u< c '0' - 10 u< or c '_' == or c 128 >= or c '$' == or end
end

#__sq_byte? [*, p:ptr, n:int, i:int | c:byte] -> [* | flag:flag]
# Whether byte i of the n is this one.
word __sq_byte?
    let p n i c in i n < if p i + u8@ c == else 0 end end
end

#__sq_from? [*, p:ptr, n:int, i:int | c:byte] -> [* | flag:flag]
# Whether byte i of the n is one of the ten from c on.
word __sq_from?
    let p n i c in i n < if p i + u8@ c - 10 u< else 0 end end
end

#__sq_next [* | b:_SqBuild] -> [*]
# Goes to the next word: a name, a text or name in quotes, a number or x'..',
# or any other byte.  Blanks and comments are passed over.
word __sq_next
    let b:_SqBuild in
        b.at@ b.sql@ let i p n in
            begin
                i n < not if break end
                p i + u8@ let c in
                    c __sq_blank? if i 1 + i!
                    elif c '-' == p n i 1 + '-' __sq_byte? and if
                        while i n < if p i + u8@ '\n' != else 0 end do i 1 + i! end
                    elif c '/' == p n i 1 + '*' __sq_byte? and if
                        p i + 2 + n i - 2 - "*/" index_of let k in k 0 < if n else i k + 4 + end i! end
                    else break end
                end
            again
            i b.start!
            i n < not if _SqWord.none b.kind!  p n + 0 b.word!  n b.at! ret end
            p i + u8@ i 1 + let c j in
                c 32 bor 'x' == p n j '\'' __sq_byte? and if '\'' c!  j 1 + j!  _SqWord.literal
                elif c '\'' == c '"' == or c '`' == or c '[' == or if _SqWord.quoted
                elif c '0' - 10 u< p n j '0' __sq_from? c '.' == and or if _SqWord.literal
                elif c __sq_word_byte? if _SqWord.ident
                else _SqWord.sign end
                b.kind!
                b.kind@ match
                    [_SqWord.ident] => while j n < if p j + u8@ __sq_word_byte? else 0 end do j 1 + j! end
                    [_SqWord.sign] => 0 drop
                    [_] =>
                        c '0' - 10 u< c '.' == or if
                            while j n < if p j + u8@ dup '.' == swap __sq_word_byte? or p j + u8@ dup '-' == swap '+' == or p j + 1 - u8@ 32 bor 'e' == and or else 0 end do j 1 + j! end
                        else
                            c '[' == if ']' c! end
                            begin
                                j n < not if break end
                                j 1 + j!
                                p j + 1 - u8@ c == if
                                    # (a doubled quote stands for one)
                                    c ']' != p n j c __sq_byte? and if j 1 + j! else break end
                                end
                            again
                        end
                end
                p i + j i - b.word!  j b.at!
            end
        end
    end
end

#__sq_is [*, b:_SqBuild | s:str] -> [* | flag:flag]
# Whether the next word is this one, in either case.
word __sq_is
    let b:_SqBuild s:str in
        b.word@ nip s.len == if b.word@ s streq_ci b.kind@ _SqWord.quoted != and else 0 end
    end
end

#__sq_take [*, b:_SqBuild | s:str] -> [* | flag:flag]
# Takes the next word if it is this one.
word __sq_take
    let b:_SqBuild s:str in b s __sq_is if b __sq_next 1 else 0 end end
end

#__sq_expected [*, b:_SqBuild | what:str] -> [*]
# Ends the reading with an error at the next word.
word __sq_expected
    let b:_SqBuild what:str in
        b.sb@ strbuf_reset what strbuf_append " expected" strbuf_append
        b.kind@ _SqWord.none == if " at the end" strbuf_append
        else ", not " strbuf_append b.word@ 40 min strbuf_append end drop
        1 b.arena@ b.sb@ strbuf_str arena_strdup err_new throw
    end
end

#__sq_need [*, b:_SqBuild | s:str] -> [*]
word __sq_need
    let b:_SqBuild s:str in b s __sq_take not if b s __sq_expected end end
end

#__sq_need_name [* | b:_SqBuild] -> [* | name:str]
# Takes a name, in quotes or not.
word __sq_need_name
    let b:_SqBuild in
        b.kind@ _SqWord.ident == b.kind@ _SqWord.quoted == or not if b "a name" __sq_expected end
        b.word@ b __sq_next
    end
end

#__sq_group [* | b:_SqBuild] -> [*]
# Passes over ( ... ), groups in it included.
word __sq_group
    0 let b:_SqBuild deep in
        b "(" __sq_is not if b "(" __sq_expected end
        begin
            b.kind@ _SqWord.none == if b ")" __sq_expected end
            b "(" __sq_is if deep 1 + deep! end
            b ")" __sq_is if deep 1 - deep! end
            b __sq_next
            deep 0 == if ret end
        again
    end
end

#__sq_since [*, b:_SqBuild | from:int] -> [* | s:str]
# The text from there to the word before the next.
word __sq_since
    let b:_SqBuild from in b.sql@ drop from + b.start@ from - rtrim end
end

#__sq_conflict [* | b:_SqBuild] -> [*]
# ON CONFLICT ..., when it is there.
word __sq_conflict
    let b:_SqBuild in
        b "on" __sq_take if b "conflict" __sq_need b __sq_need_name 2drop b _SqFlag.conflict _sq_flag end
    end
end

#__sq_order [* | b:_SqBuild] -> [* | desc:int]
word __sq_order
    let b:_SqBuild in b "desc" __sq_take if 1 ret end b "asc" __sq_take drop 0 end
end

#__sq_reserved? [* | b:_SqBuild] -> [* | flag:flag]
# Whether the next word begins a part of a column, and is not its type's.
word __sq_reserved?
    let b:_SqBuild in
        b "constraint" __sq_is b "primary" __sq_is or b "not" __sq_is or b "null" __sq_is or b "unique" __sq_is or
        b "check" __sq_is or b "default" __sq_is or b "collate" __sq_is or b "references" __sq_is or
        b "generated" __sq_is or b "as" __sq_is or
    end
end

#__sq_names [* | b:_SqBuild] -> [*, names:ptr | n:int]
# ( name, ... ): each in 16 bytes, its address and length.
word __sq_names
    0 0 let b:_SqBuild names n in
        b "(" __sq_need
        begin
            b.arena@ n 1 + 16 * arena_alloc let more in
                n if more names n 16 * memcpy 2drop end
                b.arena@ b __sq_need_name _sq_name more n 16 * + let a:str at_ in at_ a.ptr ! at_ 8 + a.len ! end
                more names!  n 1 + n!
            end
            b "," __sq_take not if break end
        again
        b ")" __sq_need
        names n
    end
end

#__sq_references [*, b:_SqBuild, names:ptr | n:int] -> [*]
# REFERENCES table (columns) ON DELETE ... DEFERRABLE ..., of these columns.
word __sq_references
    let b:_SqBuild names n in
        b SqForeign.size __sq_zero as SqForeign let f:SqForeign in
        names f.names!  n f.count!
        b.table@ let t:SqTable in t.foreigns@ f.next! f t.foreigns! end
        b "references" __sq_need b.arena@ b __sq_need_name _sq_name f.table!
        b _SqFlag.foreign _sq_flag
        b "(" __sq_is if b __sq_names f.to_count! f.to_names! end
        begin
            b "on" __sq_take if
                b "delete" __sq_is b __sq_next let deletes in
                    b "set" __sq_take if b "null" __sq_take if "SET NULL" else b "default" __sq_need "SET DEFAULT" end
                    elif b "no" __sq_take if b "action" __sq_need ""
                    elif b "cascade" __sq_take if "CASCADE"
                    else b __sq_need_name 2drop "" end
                    deletes if f.on_delete! else f.on_update! end
                end
            elif b "not" __sq_is if
                b.at@ b.start@ let after here in
                    b __sq_next
                    b "deferrable" __sq_take not if
                        # (NOT NULL is the column's)
                        here b.at!  b __sq_next ret
                    end
                end
            elif b "deferrable" __sq_take if
            elif b "match" __sq_is b "initially" __sq_is or if b __sq_next b __sq_need_name 2drop
            else ret end
        again
        end
    end
end

#__sq_default_text [* | b:_SqBuild] -> [* | s:str]
# What stands after DEFAULT.
word __sq_default_text
    let b:_SqBuild in
        b.start@ let from in
            while b "-" __sq_is b "+" __sq_is or do b __sq_next end
            b "(" __sq_is if b __sq_group
            elif b.kind@ _SqWord.sign == b.kind@ _SqWord.none == or if b "a value" __sq_expected
            else b __sq_next end
            b from __sq_since
        end
    end
end

#__sq_column_rule [* | b:_SqBuild] -> [* | flag:flag]
# One part of a column after its type; 0 when there is no more.
word __sq_column_rule
    let b:_SqBuild in
        b.kind@ _SqWord.ident != if 0 ret end
        b "constraint" __sq_take if b __sq_need_name 2drop 1 ret end
        b "not" __sq_take if b "null" __sq_need b _SqFlag.not_null _sq_flag b __sq_conflict 1 ret end
        b "null" __sq_take if b __sq_conflict 1 ret end
        b "primary" __sq_take if
            b "key" __sq_need
            b 1 b __sq_order _sq_column_key
            b __sq_conflict
            b "autoincrement" __sq_take if b _SqFlag.auto _sq_flag end
            1 ret
        end
        b "unique" __sq_take if b 0 0 _sq_column_key b __sq_conflict 1 ret end
        b "check" __sq_take if b __sq_group b _SqFlag.check _sq_flag b __sq_conflict 1 ret end
        b "default" __sq_take if b b __sq_default_text _sq_default 1 ret end
        b "collate" __sq_take if b b __sq_need_name _sq_column_collation 1 ret end
        b "references" __sq_is if
            b.arena@ 16 arena_alloc let one in b.column@ SqColumn.name@ one let a:str at_ in at_ a.ptr ! at_ 8 + a.len ! end b one 1 __sq_references end
            1 ret
        end
        b "generated" __sq_is b "as" __sq_is or if
            b "generated" __sq_take if b "always" __sq_need end
            b "as" __sq_need b __sq_group
            b _SqFlag.virtual _sq_flag
            b "stored" __sq_take if b _SqFlag.stored _sq_flag else b "virtual" __sq_take drop end
            1 ret
        end
        0
    end
end

#__sq_column [* | b:_SqBuild] -> [*]
word __sq_column
    let b:_SqBuild in
        b b __sq_need_name _sq_column_start
        b.start@ let from in
            while b.kind@ _SqWord.ident == b.kind@ _SqWord.quoted == or if b __sq_reserved? not else 0 end do b __sq_next end
            b "(" __sq_is b.start@ from > and if b __sq_group end
            b.start@ from > if b b from __sq_since _sq_column_type end
        end
        while b __sq_column_rule do end
    end
end

#__sq_key_part [* | b:_SqBuild] -> [*]
# A column of a key or an index, or an expression.
word __sq_key_part
    let b:_SqBuild in
        b.start@ let from in
            b.kind@ _SqWord.ident == b.kind@ _SqWord.quoted == or if
                b __sq_need_name "" let name:str coll:str in
                    b "collate" __sq_take if b __sq_need_name coll! end
                    b __sq_order let desc in
                        b "," __sq_is b ")" __sq_is or b "autoincrement" __sq_is or if b name coll desc _sq_key_column ret end
                    end
                end
            end
            from b.at!  b __sq_next
            0 let desc in
                while b "," __sq_is b ")" __sq_is or not do
                    b.kind@ _SqWord.none == if b ")" __sq_expected end
                    b "desc" __sq_is desc!
                    b "(" __sq_is if b __sq_group else b __sq_next end
                end
                b "" "" desc _sq_key_column
            end
        end
    end
end

#__sq_key_parts [* | b:_SqBuild] -> [*]
# ( column, ... )
word __sq_key_parts
    let b:_SqBuild in
        b "(" __sq_need
        begin b __sq_key_part b "," __sq_take not if break end again
        b "autoincrement" __sq_take if b _SqFlag.auto _sq_flag end
        b ")" __sq_need
    end
end

#__sq_table_rule [* | b:_SqBuild] -> [* | flag:flag]
# A constraint of the table; 0 when the next word begins none.
word __sq_table_rule
    let b:_SqBuild in
        b.kind@ _SqWord.ident != if 0 ret end
        b "constraint" __sq_take if b __sq_need_name 2drop b __sq_table_rule drop 1 ret end
        b "primary" __sq_take if b "key" __sq_need b 1 _sq_key_start b __sq_key_parts b __sq_conflict 1 ret end
        b "unique" __sq_take if b 0 _sq_key_start b __sq_key_parts b __sq_conflict 1 ret end
        b "check" __sq_take if b __sq_group b _SqFlag.check _sq_flag b __sq_conflict 1 ret end
        b "foreign" __sq_take if b "key" __sq_need b b __sq_names __sq_references 1 ret end
        0
    end
end

#__sq_whole_name [* | b:_SqBuild] -> [* | name:str]
# IF NOT EXISTS, when it is there, and a name, of a database's too.
word __sq_whole_name
    let b:_SqBuild in
        b "if" __sq_take if b "not" __sq_need b "exists" __sq_need 1 b.exists! end
        b.start@ b.named!
        b __sq_need_name let n:str in
            b "." __sq_take if b.start@ b.named! b __sq_need_name n! end
            n
        end
    end
end

#__sq_statement [* | b:_SqBuild] -> [*]
# CREATE TABLE or CREATE INDEX, all of it.
word __sq_statement
    let b:_SqBuild in
        b __sq_next
        b "create" __sq_need
        b "table" __sq_take if
            b b __sq_whole_name _sq_table_start
            b "(" __sq_need
            b __sq_column
            begin
                # (a comma may be left out before a constraint)
                b "," __sq_take let comma in
                    b __sq_table_rule not if comma if b __sq_column else break end end
                end
            again
            b ")" __sq_need
            begin
                b "without" __sq_take if b "rowid" __sq_need b _SqFlag.keyed _sq_flag
                elif b "strict" __sq_take if b _SqFlag.strict _sq_flag
                else break end
                b "," __sq_take drop
            again
        else
            b "unique" __sq_take let unique in
                b "index" __sq_need
                b __sq_whole_name let name:str in
                    b "on" __sq_need
                    b name b __sq_need_name unique _sq_index_start
                end
            end
            b __sq_key_parts
            b "where" __sq_take if b _SqFlag.partial _sq_flag  while b.kind@ _SqWord.none != do b __sq_next end end
        end
        while b ";" __sq_take do end
        b.kind@ _SqWord.none != if b "the end" __sq_expected end
    end
end

#_sq_create_read [*, sql:str | b:_SqBuild] -> [* | problem:str]
# Reads a statement into b (the text in the arena): "", or why it could not.
word _sq_create_read
    let sql:str b:_SqBuild in
        b.arena@ sql arena_strdup b.sql!  0 b.at!
        try b __sq_statement
        catch let err in
            b.arena@ err err_msg arena_strdup err err_free ret
        end end
        ""
    end
end

# ---------------------------------------------------------------------------
#  What follows from it
# ---------------------------------------------------------------------------

#__sq_constant [*, b:_SqBuild, s:str | v:SqValue] -> [* | known:flag]
# The value of a DEFAULT's text; 0 when it is no constant.
word __sq_constant
    let b:_SqBuild s:str v:SqValue in
        s trim s!
        s.len 0 == if 0 ret end
        s.ptr u8@ let ch in
            ch '(' == if
                s.ptr s.len 1 - + u8@ ')' == not if 0 ret end
                b s.ptr 1 + s.len 2 - v __sq_constant ret
            end
            ch '-' == ch '+' == or if
                b s.ptr 1 + s.len 1 - v __sq_constant not if 0 ret end
                v.kind@ SqKind.text >= if 0 ret end
                ch '-' == if
                    v.kind@ SqKind.int == if
                        v.v@ 0x8000000000000000 == if v.v@ int>float fneg v.v! SqKind.real v.kind! else v.v@ neg v.v! end
                    elif v.kind@ SqKind.real == if
                        # (9223372036854775808 alone is no integer, but with its sign)
                        v.v@ as float fneg dup -9223372036854775808.0 f== if drop 0x8000000000000000 v.v! SqKind.int v.kind! else v.v! end
                    end
                end
                1 ret
            end
            ch 'x' == ch 'X' == or if s.len 3 >= if s.ptr 1 + u8@ '\'' == else 0 end else 0 end if
                s.len 3 - 2 / let n in
                    s.len 3 - 1 band if 0 ret end
                    b.arena@ n arena_alloc let to in
                        n for i in
                            s.ptr 2 + i 2 * + dup u8@ hex_digit_value swap 1 + u8@ hex_digit_value let hi lo in
                                hi 0 < lo 0 < or if 0 ret end
                                to i + hi 16 * lo + u8!
                            end
                        end
                        SqKind.blob v.kind!  to v.v!  n v.n!
                    end
                end
                1 ret
            end
            ch '\'' == ch '"' == or ch '`' == or ch '[' == or if
                # (one text, not two with something between)
                s.ptr s.len 1 - + u8@ ch '[' == if ']' else ch end == not if 0 ret end
                ch '[' == not if s.ptr 1 + s.len 2 - ch count_byte 1 band if 0 ret end end
                b.arena@ s _sq_name v.n! v.v!  SqKind.text v.kind! 1 ret
            end
            ch '0' - 10 u< ch '.' == or if
                s.len 2 > if s.ptr 1 + u8@ 32 bor 'x' == else 0 end if
                    s.ptr 2 + s.len 2 - parse_hex not if drop 0 ret end v.v! SqKind.int v.kind! 1 ret
                end
                s _sq_number_text let n real all in
                    n s.len == not if 0 ret end
                    s _sq_text_int real not and if v.v! SqKind.int v.kind!
                    else drop s _sq_text_real v.v! SqKind.real v.kind! end
                end
                1 ret
            end
            s "null" streq_ci if SqKind.null v.kind! 1 ret end
            s "true" streq_ci if SqKind.int v.kind! 1 v.v! 1 ret end
            s "false" streq_ci if SqKind.int v.kind! 0 v.v! 1 ret end
            s "current_date" streq_ci s "current_time" streq_ci or s "current_timestamp" streq_ci or if 0 ret end
            # (a name stands for its text)
            s.len for i in
                s.ptr i + u8@ dup is_alnum? over '_' == or over '$' == or swap 127 > or not if 0 ret end
            end
            SqKind.text v.kind!  s.ptr v.v!  s.len v.n!
            1
        end
    end
end

#__sq_same_key? [*, x:SqIndex | y:SqIndex] -> [* | flag:flag]
# Whether both are on the same columns, compared in the same way.
word __sq_same_key?
    let x:SqIndex y:SqIndex in
        x.count@ y.count@ != if 0 ret end
        x.count@ for i in
            x i sq_key_at y i sq_key_at let k:SqKey l:SqKey in
                k.column@ l.column@ != if 0 ret end
                k.collation_name@ l.collation_name@ streq_ci not if 0 ret end
            end
        end
        1
    end
end

#__sq_resolve [*, t:SqTable, ix:SqIndex | format:int] -> [*]
# The columns of the index's keys by number, their collations, and how many
# there are.
word __sq_resolve
    let t:SqTable ix:SqIndex format in
        ix.keys@ da_len ix.count!
        ix.count@ for i in
            ix i sq_key_at let k:SqKey in
                format 4 < if 0 k.desc! end
                k.column@ -2 == not if
                    t k.name@ sq_column k.column!
                    k.column@ 0 < if -2 k.column! end
                end
                k.collation_name@ nip 0 == if
                    k.column@ 0 >= if t k.column@ sq_column_at SqColumn.collation_name@ else "BINARY" end k.collation_name!
                end
                k.collation_name@ sq_collation k.collation!
                k.column@ -2 == if 1 ix.computed! end
            end
        end
    end
end

#__sq_row_keys [*, b:_SqBuild, t:SqTable | ix:SqIndex] -> [*]
# Adds to the index's keys those that tell the row: the rowid, or the
# columns of the primary key that it does not have yet.
word __sq_row_keys
    let b:_SqBuild t:SqTable ix:SqIndex in
        t.keyed@ not if
            b SqKey.size __sq_zero as SqKey let k:SqKey in
                -1 k.column!  "BINARY" k.collation_name!
                ix.keys@ k da_push ix.keys!
            end
            ret
        end
        t.key@ SqIndex.count@ for i in
            t.key@ i sq_key_at 0 let p:SqKey there in
                ix.keys@ da_len for j in
                    ix j sq_key_at let k:SqKey in
                        k.column@ p.column@ == if k.collation_name@ p.collation_name@ streq_ci if 1 there! end end
                    end
                end
                there not if ix.keys@ p da_push ix.keys! end
            end
        end
    end
end

#__sq_slots [* | t:SqTable] -> [*]
# Where each column's value is in the row's record.
word __sq_slots
    0 let t:SqTable at in
        t sq_column_count for i in t i sq_column_at -1 SqColumn.slot! end
        t.keyed@ if
            # the primary key's columns first (each once)
            t.key@ let key:SqIndex in
                key.count@ for i in
                    t key i sq_key_at SqKey.column@ sq_column_at let c:SqColumn in
                        c.slot@ 0 < if at c.slot! at 1 + at! end
                    end
                end
            end
        end
        t sq_column_count for i in
            t i sq_column_at let c:SqColumn in
                c.slot@ 0 < c.computed@ SqComputed.virtual != and if at c.slot! at 1 + at! end
            end
        end
        at t.width!
    end
end

#__sq_keys_done [*, b:_SqBuild | format:int] -> [*]
# The keys of a table: the rowid's column, and the indexes SQLite makes.
word __sq_keys_done
    let b:_SqBuild format in
        b.table@ let t:SqTable in
            4 da_new let kept in
                0 let last in
                    t.uniques@ da_len for i in
                        t.uniques@ i da_get as SqIndex let ix:SqIndex in
                            t ix format __sq_resolve
                            ix.computed@ if "a key names a column that the table does not have" t.problem! end
                            ix.primary@ ix.count@ 1 == and if ix 0 sq_key_at SqKey.column@ else -1 end let c in
                                c 0 >= if t c sq_column_at SqColumn.type@ "integer" streq_ci else 0 end if
                                    t.keyed@ if ix last!
                                    elif b.primary_desc@ not if
                                        c t.rowid!  t c sq_column_at 1 SqColumn.primary!  ix.keys@ da_free 0 ix!
                                    end
                                end
                            end
                            ix 0 != ix last != and if
                                # (the same key twice is one index)
                                kept da_len for j in
                                    ix if kept j da_get as SqIndex ix __sq_same_key? else 0 end if
                                        ix.primary@ if kept j da_get as SqIndex 1 SqIndex.primary! end
                                        ix.keys@ da_free 0 ix!
                                    end
                                end
                                ix if kept ix da_push kept! end
                            end
                        end
                    end
                    last if kept last da_push kept! end
                end
                t.uniques@ da_free  kept t.uniques!
                kept da_len for i in
                    kept i da_get as SqIndex let ix:SqIndex in
                        b.sb@ strbuf_reset "sqlite_autoindex_" strbuf_append t.name@ strbuf_append '_' strbuf_append_char i 1 + strbuf_append_int drop
                        b.arena@ b.sb@ strbuf_str arena_strdup ix.name!
                        ix.primary@ if
                            ix t.key!
                            ix.count@ for j in
                                t ix j sq_key_at SqKey.column@ dup 0 < if 2drop else
                                    sq_column_at let c:SqColumn in c.primary@ 0 == if j 1 + c.primary! end end
                                end
                            end
                        end
                    end
                end
                t.keyed@ not if 0 t.key!
                elif t.key@ 0 == if "a table WITHOUT ROWID has no primary key" t.problem!
                else
                    # (a column named twice in it is there once)
                    t.key@ let key:SqIndex in
                        2 da_new let keys in
                            key.count@ for i in
                                key i sq_key_at 1 let k:SqKey new in
                                    keys da_len for j in
                                        keys j da_get as SqKey let l:SqKey in
                                            l.column@ k.column@ == if l.collation_name@ k.collation_name@ streq_ci if 0 new! end end
                                        end
                                    end
                                    new if keys k da_push keys! end
                                end
                            end
                            key.keys@ da_free  keys key.keys!  keys da_len key.count!
                        end
                    end
                end
            end
        end
    end
end

#_sq_table_done [*, b:_SqBuild | format:int] -> [*]
# Everything of a table that its statement tells.
word _sq_table_done
    let b:_SqBuild format in
        b.table@ let t:SqTable in
            t sq_column_count for i in
                t i sq_column_at let c:SqColumn in
                    t.strict@ if c.type@ "any" streq_ci else 0 end if SqAffinity.blob else c.type@ sq_affinity end c.affinity!
                    c.has_default@ if
                        c.default.addr as SqValue let v:SqValue in
                            b c.default_sql@ v __sq_constant c.default_known!
                            c.default_known@ if
                                b.sb@ strbuf_reset drop
                                v c.affinity@ b.sb@ _sq_apply
                                b.sb@ strbuf_len if b.arena@ b.sb@ strbuf_str arena_strdup v.n! v.v! end
                            end
                        end
                    end
                end
            end
            b format __sq_keys_done
            t.problem@ nip 0 == if
                t __sq_slots
                t.uniques@ da_len for i in
                    t.uniques@ i da_get as SqIndex let ix:SqIndex in
                        ix t.key@ != if b t ix __sq_row_keys end
                    end
                end
            end
        end
    end
end

#_sq_table_read [*, arena:ptr, sql:str | format:int] -> [* | t:SqTable]
# A CREATE TABLE's table.  One that cannot be read has the reason in
# t.problem, and no columns.
word _sq_table_read
    _SqBuild.size halloc as _SqBuild let arena sql:str format b:_SqBuild in
        b _SqBuild.size memzero
        arena b.arena!  64 strbuf_new b.sb!
        defer b.sb@ strbuf_free b hfree end
        sql b _sq_create_read let err:str in
            err.len b.table@ 0 == or if
                b.table@ if b.table@ _sq_table_lists_free end
                b SqTable.size __sq_zero as SqTable b.table!
                b.table@ let t:SqTable in
                    1 da_new t.columns!  1 da_new t.indexes!  1 da_new t.uniques!  -1 t.rowid!
                    err.len if err else "it makes no table" end t.problem!
                end
            else b format _sq_table_done end
        end
        b.table@ let t:SqTable in arena sql arena_strdup t.sql! t end
    end
end

#_sq_index_read [*, arena:ptr, sql:str, t:SqTable | format:int] -> [* | ix:SqIndex]
# A CREATE INDEX's index on the table.
word _sq_index_read
    _SqBuild.size halloc as _SqBuild let arena sql:str t:SqTable format b:_SqBuild in
        b _SqBuild.size memzero
        arena b.arena!  64 strbuf_new b.sb!
        defer b.sb@ strbuf_free b hfree end
        sql b _sq_create_read let err:str in
            b.index@ 0 == b.table@ 0 != or if
                b.table@ if b.table@ _sq_table_lists_free 0 b.table! end
                b 0 _sq_key_start
                err.len 0 == if b.index@ let ix:SqIndex in "it makes no index" ix.problem! end end
            end
            b.index@ let ix:SqIndex in
                err.len if err ix.problem! end
                t ix.table!
                t.problem@ nip if t.problem@ ix.problem! end
                ix.problem@ nip 0 == if t ix format __sq_resolve  b t ix __sq_row_keys end
                arena sql arena_strdup ix.sql!
                ix
            end
        end
    end
end

#_sq_table_lists_free [* | t:SqTable] -> [*]
# Frees what does not lie in the arena.
word _sq_table_lists_free
    let t:SqTable in
        t.uniques@ da_len for i in t.uniques@ i da_get as SqIndex SqIndex.keys@ da_free end
        t.indexes@ da_len for i in
            t.indexes@ i da_get as SqIndex let ix:SqIndex in
                t.uniques@ ix da_find 0 < if ix.keys@ da_free end
            end
        end
        t.columns@ da_free  t.indexes@ da_free  t.uniques@ da_free
    end
end
