# sqlite/select - SELECT on a SQLite database file, without SQLite's library
#
#   import sqlite/select.sl
#
#   "shop.db" sq_open let db:Sqlite in
#       db "SELECT name, count(*) FROM users GROUP BY name" sq_select let q:SqSelect in
#           defer q sq_select_free end
#           q SQ_SELECT_ALL sq_select_step drop
#           q sq_select_rows for i in
#               q i 0 sq_select_text puts           # its first column
#               q i 1 sq_select_int puti cr         # (sq_select_value: as it is, NULL too)
#           end
#       end
#   end
#
# What it knows: SELECT [DISTINCT] of expressions, FROM tables with JOIN and
# LEFT JOIN, WHERE, GROUP BY, HAVING, ORDER BY, LIMIT and OFFSET, and a SELECT
# inside another as a value, in IN, in EXISTS and as a table in FROM.  The
# answers are SQLite's: its types, comparisons, collations and conversions.
# What it does not know (UNION, WITH, windows, dates) is an error that says so,
# never another answer.
#
# sq_select reads the statement, sq_select_step works on the answer until the
# time given (a monotonic_ns, SQ_SELECT_ALL: as long as it takes) and leaves 1
# when it is there.  Between two steps
# the file is not locked; when it was written to meanwhile, the query begins
# anew, and after SQ_SELECT_PATIENCE times keeps the file locked (for reading) until
# it has read it.  q.hold@ of 1 does that from the start, and so does a SELECT
# inside of the statement.
#
# A ? in the statement stands for the next value of the list that
# sq_select_with is given: `db "... WHERE name = ?" vs sq_select_with`.  A text
# of someone else belongs there, never in the statement.
#
# How: the tables are read in loops, one inside the other (SqSelectLoop).  The
# first is walked over; a row of a further one is found by its rowid, by an
# index, or in the memory, where its rows are kept by the value they are looked
# for by.  Groups, and what DISTINCT has seen, are kept there too.  A single table
# is read in the order of an index when that saves the sorting, and only the
# index when that has all the columns; the conditions on an index's first
# columns say which part of it is read (__sqs_shorter), and the values of an IN or
# of x = 1 OR x = 2 are looked up in it one after the other (__sqs_by_each); of x = 1 OR y = 2 each side
# is looked up in an index of its own (__sqs_by_either).  A SELECT inside another
# is a query of its own (n.inner@); it is answered again only when a value it
# takes from the outer one has changed.
#
# A further table's rows are looked for by all columns of an index that have a value (__sqs_lookup),
# or between two ends (__sqs_between).  Several tables are read in another order than they are written in when that
# is likely shorter (__sqs_best_order), and with a LIMIT in the order that ORDER BY asks for when the
# first rows are enough then (__sqs_lead); a LEFT JOIN is a JOIN for that when a condition
# leaves out its rows of NULLs.  Rows that no ORDER BY asks for an order
# of come as they are found.  Rows are sorted by digits of a number for each (__sqs_sort);
# with a LIMIT those that come after the last one wanted so far are left out at once.
#
# Errors are thrown: SQ_WRONG_STATEMENT for the statement, else those of
# sqlite.sl.

import ../stdlib.sl
import ../arena.sl
import ../blk.sl
import ../dyn_arr.sl
import ../lang/enum.sl
import ../except.sl
import ../float.sl
import ../fmt.sl
import ../lang/on_failure.sl
import ../peg.sl
import ../str.sl
import ../strbuf.sl
import ../time.sl
import sqlite.sl
import ../fs.sl
import ../lang/short_circuit.sl
import ../lang/is.sl

const SQ_SELECT_ALL 0x7fffffffffffffff     # as a time to stop: never
const SQ_WRONG_STATEMENT -1100           # the statement is not right, or not supported
const SQ_SELECT_PATIENCE 3
const SQ_SELECT_TABLES 16             # so many tables in a FROM
const SQ_SELECT_ROOM 0x80000000       # so many bytes of rows are kept
const _SQS_LISTED 16            # so many times the values of an IN are gone through one after the other
const _SQS_COUNTED 10000        # so many rows are counted, more are guessed

# ---------------------------------------------------------------------------
#  Places and indexes
# ---------------------------------------------------------------------------

[*, h:int, p:ptr | n:int] -> [* | h:int]
word __sqs_hash_on
    let h p n in
        n for i in h p i + u8@ bxor 0x100000001b3 * h! end
        h
    end
end
wrapping

# A number for the state of the file that was read last.
[* | db:Sqlite] -> [* | stamp:int]
word _sq_stamp
    let db:Sqlite in
        0x4bf29ce484222325 db.seen.addr 24 __sqs_hash_on db.wal_seen.addr 48 __sqs_hash_on
        db.pages@ bxor
        # (when the last program that wrote to a WAL closes it, all of it goes
        # to the file, and no count there tells)
        db.wal@ if db.path@ file_mtime_ns ignore bxor end
    end
end

# Adds the column's value to the list.
[*, vs:SqValues, c:SqRows | col:int] -> [*]
word _sq_add_column
    SqValue.size halloc as SqValue let vs:SqValues c:SqRows col v:SqValue in
        defer v hfree end
        c col v _sq_get_to  vs v _sq_add_value
    end
end

# The index in whose order the walk goes, 0: by rowid.
[* | c:SqRows] -> [* | ix:SqIndex]
word _sq_order_of let c:SqRows in c.index@ if c.index@ else c.table@ SqTable.key@ end end end

# Where the walk is, to come back to with sq_from (a new list).
[* | c:SqRows] -> [* | place:SqValues]
word _sq_place
    sq_values_new let c:SqRows vs:SqValues in
        defer on-failure vs sq_values_free end
        c _sq_order_of let ix:SqIndex in
            ix 0 == if vs c sq_rowid sq_add_int vs ret end
            ix.keys@ da_len for i in
                ix i sq_key_at SqKey.column@ let col in
                    col 0 < if vs c sq_rowid sq_add_int else vs c col _sq_add_column end
                end
            end
        end
        vs
    end
end

# Whether the index has all rows, in the column's own order.
[*, t:SqTable, ix:SqIndex | col:int] -> [* | bool]
word _sq_usable?
    let t:SqTable ix:SqIndex col in
        ix.partial@ ix.computed@ or ix.problem@ nip or if 0 ret end
        ix.keys@ da_len for i in ix i sq_key_at SqKey.collation@ SqCollation.other == if 0 ret end end
        ix 0 sq_key_at let k:SqKey in
            k.column@ col == and-if k.collation_name@ t col sq_column_at SqColumn.collation_name@ let a:str b:str in
                # (a column without one compares by the bytes)
                a.len if a else "BINARY" end b.len if b else "BINARY" end streq_ci
            end end
        end
    end
end

# An index whose order is the column's, or 0.
[*, t:SqTable | col:int] -> [* | ix:SqIndex]
word _sq_index_on
    let t:SqTable col in
        t sq_index_count for i in
            t i sq_index_at let ix:SqIndex in t ix col _sq_usable? if ix ret end end
        end
        0 as SqIndex
    end
end

# No affinity, no collation.
const SQ_SELECT_NONE -1

enum SqSelectOp
    value column star call sums
    neg pos not bitnot
    add sub mul div mod concat bitand bitor shl shr
    and or
    eq ne lt le gt ge is isnot
    like glob between among
    truth choice cast collate
    inner outer                 # the answer of a SELECT inside; a column of the SELECT around this one
end

enum SqSelectFn
    # of the rows of a group
    counted sum total avg min max concat
    # of one row
    least greatest abs lower upper length substr trim ltrim rtrim replace instr round
    coalesce nullif typeof iif hex sign chars unicode
end

# Rows by the values of their first cells.
struct SqSelectTable
    field slots ptr             # the hash and the row of each
    field room i64
    field count i64
    field keys i64
    field how ptr               # the collation of each
end

# A part of an expression.
struct SqSelectNode
    field op SqSelectOp
    field a SqSelectNode*
    field b SqSelectNode*
    field c SqSelectNode*
    field list SqSelectNode*         # arguments, WHENs and THENs: linked by next
    field last SqSelectNode*
    field next SqSelectNode*
    field count i64
    field name str              # of a column, a function, a type, a collation
    field of str                # the table's, before the point
    field quoted i64            # 1: the name was in quotes
    field text str              # the whole as it was written, of a result
    field alias str
    field value SqValue         # what it was when it was looked at last
    field sb ptr                # room for a text
    field fn SqSelectFn
    field distinct i64
    field no i64                # NOT IN, IS NOT TRUE
    field source i64            # a column: of this table,
    field col i64               # its number, SQ_ROWID: the rowid
    field at i64                # the row its value is of,
    field slot i64              # and its place in the walk's records, -1: none
    field walk i64              # (the walk that is known for)
    field glance i64            # a column: 1: only its kind is asked for, 2: and the length of a blob
    field plain i64             # a LIKE: 1 when its pattern is always one of __sqs_plain?
    field number i64            # one of the sums: which
    field asked i64             # a value for a ?: which, from 1
    field refs i64              # the tables it needs, a bit for each
    field has_sums i64
    field depth i64
    field affinity i64
    field how i64               # the collation
    field fixed i64             # 1: a COLLATE in it says so
    field as i64                # a comparison: what affinity the two get,
    field by i64                # and the collation they are compared with
    field as_too i64            # (BETWEEN's second)
    field by_too i64
    field table SqSelectTable*       # DISTINCT: the values it had
    field seen SqSelectRow*          # and the last one found there,
    field numbers SqSelectTable*     # the numbers among them,
    field listed i64            # x IN (1, 2, 3): how often it was asked; _SQS_LISTED: `table` has the
                                # values, and one more: it cannot
    field ordered i64           # 1: equal ones come one after the other: only the last is kept
    field ready i64
    # ORDER BY
    field desc i64
    field nulls i64             # 1: first, 2: last; of an IN: 1: NULL is among its values
    field in_range i64          # a comparison: the ends of the walk see to it
    # a SELECT inside
    field inner SqSelect*       # the SELECT of an `inner`, or of an IN
    field exists i64            # 1: only whether it has a row
    field outer SqSelectNode*   # of an `outer`: the column's node there
    field home SqTable*         # a column's table
end

# A table of the FROM.
struct SqSelectSource
    field name str
    field alias str
    field table SqTable*
    field left i64              # 1: LEFT JOIN
    field on SqSelectNode*
    field serial i64            # counts the rows
    field walks i64             # and its walks, from 1
    field walk SqRows*
    field row ptr               # a row kept in the memory instead,
    field slots ptr             # and where its columns are there: numbers
    field used ptr              # a da of the columns that are needed
    field none i64              # 1: the row of NULLs of a LEFT JOIN
    field inner SqSelect*       # FROM (SELECT ...): its rows are the table's, 0: one of the file
    field merged SqSelect*      # (SELECT a, b FROM t WHERE ...): `table` is t itself, which has only these columns here
    # what was found out to choose the order of the tables, each and 1: 0 is not known yet
    field about i64             # how many rows it has,
    field coming i64            # how many of them its own conditions leave,
    field passing i64           # which part of those that are found by another (of 2^20),
    field fetch i64             # and how long one takes to find
    field part SqSelectLoop*    # (a loop over what its own conditions leave)
end

enum SqSelectWay scan rowid index hash rows end

# What a column of an index is compared with.
struct SqSelectKey
    field cond SqSelectNode*    # the condition that says so,
    field side SqSelectNode*    # the column in it,
    field key SqSelectNode*     # and the value
    field next SqSelectKey*     # that of the index's next column
end

struct SqSelectLoop
    field source i64
    field way SqSelectWay
    field index SqIndex*        # its order: an index, or 0
    field key SqSelectNode*          # the value to look for
    field side SqSelectNode*         # the column that has it
    field cond SqSelectNode*         # and the condition that says so
    field as i64
    field by i64
    field more SqSelectKey*     # an index: the values of its next columns,
    field ranged i64            # 1: and there are ends of the one after them,
    field least SqSelectKey*    # the low one, or 0,
    field most SqSelectKey*     # and the high one; without `key` it is the first column, or the rowid
    field per i64               # about how many rows it has for each value, 0: not known yet
    field back i64              # 1: it goes from the last row to the first
    field each List(SqSelectRow)     # the values to look for, one after the other (x IN (...)), or 0
    field each_at i64
    field wide i64              # so many values in each: a whole key of a table WITHOUT ROWID; 0: one
    field trying i64            # 1: the rows of one of them are begun
    field low i64               # the limits of a scan's rowids
    field high i64
    field from SqValues*        # and those of an index, or 0
    field to SqValues*
    field strict i64            # 1: what has the first end itself is not among the rows, 2: the last end, 3: both
    field conds List(SqSelectNode)   # das: those of its ON,
    field after List(SqSelectNode)   # of the WHERE,
    field loads ptr             # and those looked at when its rows are kept
    field table ptr             # a SqSelectTable
    field rows ptr              # a da of rows
    # where it is
    field walk SqRows*
    field on i64                # 1: begun and not at its end
    field keys SqValues*
    field place SqValues*       # after a pause
    field was i64               # (the same of a row found by its rowid)
    field pos i64
    field row ptr
    field matched i64
end

# A row in the memory; its cells follow.  (link and tail are for what is
# looked for by a key, the others for a group.)
struct SqSelectRow
    field hash i64
    field link SqSelectRow*          # the next with the same key
    field tail SqSelectRow*          # the last of these
    field sums ptr              # a SqSelectSum for each
    field bare ptr              # its columns: the room for them, and the values
    field number i64
end

# What is known of a group for a sum.
struct SqSelectSum
    field count i64
    field whole i64             # the sum as an integer
    field real
    field error                 # what was lost of it in rounding
    field rough i64             # 1: it is a double
    field over i64              # 1: because an integer was too small for it
    field value SqValue         # the least, the greatest, the texts
    field room i64
end

struct SqSelectTerm
    field cell i64
    field how i64
    field desc i64
    field last i64              # 1: NULLs come last
end

enum SqSelectStage next keys digits split merge end

struct SqSelectSort
    field items ptr             # a da of the rows
    field from ptr              # each with its key: two numbers,
    field to ptr                # and where they are put in order
    field n i64
    field terms ptr
    field count i64
    field runs ptr              # a da: the parts that are not in order yet, four numbers each
    field stage SqSelectStage
    # the part it is at
    field start i64             # its first row
    field size i64
    field term i64              # the rows are equal in the terms before this one,
    field off i64               # and in so many bytes of its texts
    field made i64              # so many have a key
    field counts ptr            # how often each of the eight digits has each value
    field digit i64             # the keys are in the order of so many of them
    field flip i64              # 1: the part is in `to`
    # the merge's
    field width i64
    field lo i64
    field i i64
    field j i64
    field k i64
end

enum SqSelectPhase begin load scan cut grouped groups sort done end

struct SqSelect
    field db Sqlite*
    field sql str
    field values SqValues*      # what each ? stands for, 0: nothing
    field asked i64             # so many there were
    field phase SqSelectPhase
    field hold i64              # 1: the file stays locked until it is read
    field held i64
    field most i64              # no more rows than these are kept, 0: all
    field cut_off i64           # 1: there were more
    field seen i64              # the rows read
    field restarts i64
    field rows List(SqSelectRow)     # a da: the answer
    field names ptr             # a strlist: the columns' names
    field width i64             # and how many they are
    # the statement
    field distinct i64
    field results SqSelectNode*
    field where SqSelectNode*
    field groups SqSelectNode*
    field having SqSelectNode*
    field orders SqSelectNode*
    field limit SqSelectNode*
    field offset SqSelectNode*
    field sources List(SqSelectSource) # das
    field loops List(SqSelectLoop)
    field sums List(SqSelectNode)
    field bare List(SqSelectNode)    # columns that a group's first row gives
    field first_of i64          # the sum whose row gives them instead, -1: none
    field grouping i64
    field left i64              # (the parser's: the next table is a LEFT JOIN's)
    # how far it is
    field stamp i64
    field level i64
    field loading i64
    field skip i64              # rows to leave out
    field take i64              # rows to give, -1: all
    field capped i64            # 1: that is because of `most`
    field given_out i64
    field counting i64          # 1: only how many rows there are
    field nearest i64           # 1: only the first value that is not NULL
    field strict i64            # (SqSelectLoop.strict for that index)
    field share float           # LIMIT: about this part of the rows is looked at, 1.0: all of them
    field led i64               # 1: the first loop goes in the order that is asked for
    field expected i64          # about how many rows the order of the tables that was looked at last gives
    field pins i64              # so many first columns of an index have one value (__sqs_range)
    field out i64               # 1: the columns have their group's values
    field at i64
    field arena ptr             # nodes
    field store ptr             # the answer's rows
    field keep ptr              # what else is kept
    field used i64              # so many bytes
    field seen_rows SqSelectTable*   # DISTINCT
    field seen_last SqSelectRow*     # the last one found there
    field seen_near i64         # 1: equal ones come one after the other: only the last is looked at
    field group_table SqSelectTable*
    field group_list List(SqSelectRow)
    field in_order i64          # 1: the rows of a group come one after the other,
    field group_on SqSelectRow*      # and this is the one they are in
    field sort SqSelectSort*
    field bar SqSelectRow*      # when enough rows are there: the last of the best ones
    field bar_key i64           # (and the key of its first term)
    field much i64              # when the rows take more bytes than this only the first are kept, 0: not known yet
    field cells ptr             # room for a row
    field pair ptr              # and for two values
    field nodes i64             # how deep the deepest expression is
    field bufs ptr              # the nodes' strbufs
    # SELECTs in one another
    field inners List(SqSelect)
    field outside SqSelect*     # the one this stands in
    field within i64            # how deep that is
    field given List(SqSelectNode)   # the `outer` nodes: what is taken from there
    field single i64            # 1: the first row is enough
    field fresh i64             # 1: its answer is that for the values it was given last
    field set SqSelectTable*    # of an IN: the values,
    field nulls i64             # and whether NULL is among them,
    field gathers SqSelectNode* # and the IN, when its values are put there at once and not kept as rows
    field kept ptr              # the rows of further tables, which stay from one answer to the next,
    field kept_used i64         # their bytes,
    field loaded i64            # and whether they are there
    field order_terms ptr
    field group_terms ptr
    field t1 ptr
    field t2 ptr
    # a statement that is asked again
    field keeps i64             # 1: what was read of it is kept as it was, for the next time
    field sql_at ptr            # where its text was, by which it is found then
    field asks List(SqSelectNode)    # the nodes that have the value of a ?
    field base ptr              # where the arena's first bytes are,
    field mark ptr              # and its end when the statement was read
    field image ptr             # all of it then: this record and those bytes; 0: there is none
    field tables ptr            # the db's list of tables that it was read with
    field x SqValue
    field y SqValue
    field z SqValue
end

# Throws an error of the statement; msg is a new string.
[* | msg:str] -> [*]
word __sqs_fail let msg:str in SQ_WRONG_STATEMENT msg err_copy msg str_free throw end end
noreturn

# The same with a constant text.
[* | msg:str] -> [*]
word __sqs_wrong let msg:str in SQ_WRONG_STATEMENT msg err_new throw end end
noreturn

# ---------------------------------------------------------------------------
#  The statement
# ---------------------------------------------------------------------------

[*, q:SqSelect, a:SqSelectNode, b:SqSelectNode | op:SqSelectOp] -> [* | n:SqSelectNode]
word __sqs_node
    let q:SqSelect a:SqSelectNode b:SqSelectNode op:SqSelectOp in
        q.arena@ SqSelectNode.size arena_zalloc as SqSelectNode let n:SqSelectNode in
            op n.op!  a n.a!  b n.b!  SQ_SELECT_NONE n.affinity!  SQ_SELECT_NONE n.how!  SQ_SELECT_NONE n.as!  SQ_SELECT_NONE n.by!
            "" n.name!  "" n.of!  "" n.text!  "" n.alias!
            a if a.depth@ else 0 end b if b.depth@ else 0 end max 1 + n.depth!
            n.depth@ q.nodes@ max q.nodes!
            n
        end
    end
end

[*, q:SqSelect, op:SqSelectOp | name:str] -> [* | n:SqSelectNode]
word __sqs_named
    let q:SqSelect op:SqSelectOp name:str in
        q 0 as SqSelectNode 0 as SqSelectNode op __sqs_node let n:SqSelectNode in name n.name! n end
    end
end

[*, q:SqSelect | v:int] -> [* | n:SqSelectNode]
word __sqs_int
    let q:SqSelect v in
        q SqSelectOp.value "" __sqs_named let n:SqSelectNode in SqKind.int n.value.kind! v n.value.v! n end
    end
end

[* | q:SqSelect] -> [* | n:SqSelectNode]
word __sqs_null SqSelectOp.value "" __sqs_named end

# One more in the node's list.
[*, q:SqSelect, n:SqSelectNode | arg:SqSelectNode] -> [*]
word __sqs_add
    let q:SqSelect n:SqSelectNode arg:SqSelectNode in
        n.last@ if n.last@ arg SqSelectNode.next! else arg n.list! end
        arg n.last!  1 n.count+!
        arg.depth@ 1 + n.depth@ max n.depth!  n.depth@ q.nodes@ max q.nodes!
    end
end

# A quoted name or text without its quotes.
[*, q:SqSelect | s:str] -> [* | s:str]
word __sqs_unquote
    let q:SqSelect s:str in
        s.ptr u8@ let mark in
            mark '[' == if s.ptr 1 + s.len 2 - ret end
            q.arena@ s.len arena_alloc 0 let to n in
                1 let i in
                    while i s.len 1 - < do
                        s.ptr i + u8@ let ch in to n + ch u8!  1 n+!  ch mark == if 2 else 1 end i+! end
                    end
                end
                to n
            end
        end
    end
end

[*, q:SqSelect | s:str] -> [* | n:SqSelectNode]
word __sqs_number
    let q:SqSelect s:str in
        q 0 __sqs_int let n:SqSelectNode in
            s _sq_number_text drop nip s _sq_text_int let real v fits in
                real not fits and if v n.value.v!
                else SqKind.real n.value.kind! s _sq_text_real n.value.v! end
            end
            n
        end
    end
end

[*, q:SqSelect | s:str] -> [* | n:SqSelectNode]
word __sqs_text
    let q:SqSelect s:str in
        q 0 __sqs_int let n:SqSelectNode in SqKind.text n.value.kind! s n.value.n! n.value.v! n end
    end
end

# Hexadecimal digits.
[* | s:str] -> [* | v:int]
word __sqs_digits
    0 let s:str v in
        s.len for i in v 4 shl s.ptr i + u8@ dup '9' <= if '0' - else 32 bor 'a' - 10 + end bor v! end
        v
    end
end

# The value the next ? stands for.
[* | q:SqSelect] -> [* | n:SqSelectNode]
word __sqs_given
    let q:SqSelect in
        1 q.asked+!
        q __sqs_null let n:SqSelectNode in
            q.values@ let vs:SqValues in
                vs if vs.count@ else 0 end q.asked@ < if "there are more ? than values" __sqs_wrong end
                vs q.asked@ 1 - n.value.addr as SqValue _sq_value_at
            end
            q.asked@ n.asked!
            q.asks@ n da_push q.asks!
            n
        end
    end
end

[*, q:SqSelect | s:str] -> [* | n:SqSelectNode]
word __sqs_blob
    let q:SqSelect s:str in
        q.arena@ s.len 2 / 1 + arena_alloc let to in
            s.len 2 / for i in to i + s.ptr i 2 * + 2 __sqs_digits u8! end
            q to s.len 2 / __sqs_text let n:SqSelectNode in SqKind.blob n.value.kind! n end
        end
    end
end

[*, q:SqSelect, name:str, alias:str | left:bool] -> [* | s:SqSelectSource]
word __sqs_source
    let q:SqSelect name:str alias:str left in
        q.arena@ SqSelectSource.size arena_zalloc as SqSelectSource let s:SqSelectSource in
            name s.name!  alias.len if alias else name end s.alias!  left s.left!
            q.sources@ s da_push q.sources!
            s
        end
    end
end

# The node with its text as it was written.
[*, n:SqSelectNode | text:str] -> [* | n:SqSelectNode]
word __sqs_said let n:SqSelectNode text:str in text n.text! n end end

# One more of the results.
[*, n:SqSelectNode | q:SqSelect] -> [*]
word __sqs_result
    let n:SqSelectNode q:SqSelect in
        q.results@ 0 == if q SqSelectOp.value "" __sqs_named q.results! end
        q q.results@ n __sqs_add
    end
end

[*, q:SqSelect, n:SqSelectNode | part:SqSelectNode] -> [*]
word __sqs_deepen
    let q:SqSelect n:SqSelectNode part:SqSelectNode in
        part.depth@ 1 + n.depth@ max n.depth!  n.depth@ q.nodes@ max q.nodes!
    end
end

[*, q:SqSelect | a:SqSelectNode] -> [* | n:SqSelectNode]
word __sqs_negated
    let q:SqSelect a:SqSelectNode in
        # (the least integer has no positive)
        a.op@ SqSelectOp.value == if a.name@ "9223372036854775808" streq if q 0x8000000000000000 __sqs_int ret end end
        q a 0 as SqSelectNode SqSelectOp.neg __sqs_node
    end
end

# A SELECT in parentheses: a statement of its own.  Its text has blanks for
# what is before it, so that an error says where it is in the whole.
[*, q:SqSelect | text:str] -> [* | i:SqSelect]
word __sqs_inner
    let q:SqSelect text:str in
        q.within@ 20 > if "too many SELECTs inside one another" __sqs_wrong end
        q.db@ "" q.values@ _sq_select_new let i:SqSelect in
            q.inners@ i da_push q.inners!
            q i.outside!  q.within@ 1 + i.within!
            text.ptr q.sql@ drop - let before in
                i.sql@ str_free
                before text.len + strbuf_new let sb in
                    before for n in sb q.sql@ drop n + u8@ '\n' == if '\n' else ' ' end strbuf_append_char drop end
                    sb text strbuf_append strbuf_detach i.sql!
                end
            end
            q.asked@ i.asked!
            i __sqs_parse
            i.asked@ q.asked!
            i
        end
    end
end

# The node for a SELECT inside.
[*, q:SqSelect, i:SqSelect | exists:bool] -> [* | n:SqSelectNode]
word __sqs_inside
    let q:SqSelect i:SqSelect exists in
        q SqSelectOp.inner "" __sqs_named let n:SqSelectNode in i n.inner! exists n.exists! 1 i.single! n end
    end
end

grammar _SqSelectSql with q:SqSelect
    skip ([' '\t\n\r\x0c]+ / "--" [^\n]* / "/*" (!"*/" .)* ("*/" / !.))*
    rule start = K_SELECT (K_DISTINCT { 1 q.distinct! } / K_ALL)? results
        (K_FROM tables)?
        (K_WHERE w:expr { w q.where! })?
        (K_GROUP K_BY g:exprs { g q.groups! })?
        (K_HAVING h:expr { h q.having! })?
        (K_WINDOW { "windows are not supported" peg peg_fail })?
        ((K_UNION / K_EXCEPT / K_INTERSECT) { "UNION, EXCEPT and INTERSECT are not supported" peg peg_fail })?
        (K_ORDER K_BY orders)?
        (K_LIMIT l:expr { l q.limit! }
            (K_OFFSET o:expr { o q.offset! } / "," m:expr { q.limit@ q.offset! m q.limit! })?)?
        ";"*
    rule results = result ("," result)*
    rule result "a column" = x:<"*"> { q SqSelectOp.star "" __sqs_named x __sqs_said q __sqs_result }
        / x:<t:name "." "*"> { q SqSelectOp.star t __sqs_named x __sqs_said q __sqs_result }
        / x:<e:expr> (K_AS a:label / a:label)? { x trim e.text! a e.alias! e q __sqs_result }
    rule label "a name" -> str = name / string
    rule tables = table (("," { 0 q.left! } / joining) table on?)*
    rule joining = K_NATURAL { "NATURAL JOIN is not supported: name the columns in ON" peg peg_fail }
        / (K_RIGHT / K_FULL) { "RIGHT and FULL JOIN are not supported" peg peg_fail }
        / K_LEFT K_OUTER? K_JOIN { 1 q.left! }
        / (K_CROSS / K_INNER)? K_JOIN { 0 q.left! }
    rule on = K_ON e:expr { q.sources@ da_last let s:SqSelectSource in e s.on! end }
        / K_USING { "USING is not supported: ON a.x = b.x says the same" peg peg_fail }
    rule table "a table" = i:inner (K_AS a:label / a:name)? {
            # (it knows nothing of the other tables in FROM)
            0 as SqSelect i.outside!
            q "" a q.left@ __sqs_source let s:SqSelectSource in i s.inner! end
        }
        / "(" { "a join in parentheses is not supported in FROM" peg peg_fail }
        / t:name ("." u:name { t "main" streq_ci not if "only tables of the file itself (main) can be read" peg peg_fail end u t! })?
          ("(" { "functions that give tables are not supported" peg peg_fail })?
          (K_AS a:label / a:name)?
          (K_INDEXED { "INDEXED BY is not supported" peg peg_fail })?
          { q t a q.left@ __sqs_source drop }
    rule orders = order ("," order)*
    rule order = d:none n:none e:expr (K_DESC { 1 d! } / K_ASC)? (K_NULLS (K_FIRST { 1 n! } / K_LAST { 2 n! }))? {
        q.orders@ 0 == if q SqSelectOp.value "" __sqs_named q.orders! end
        # (a node of its own: the expression can be a result too)
        q e 0 as SqSelectNode SqSelectOp.pos __sqs_node let x:SqSelectNode in
            d x.desc! n x.nulls! q q.orders@ x __sqs_add
        end
    }
    rule none -> int = { 0 }
    rule exprs -> SqSelectNode = n:list_new a:expr { q n a __sqs_add } ("," b:expr { q n b __sqs_add })* { n }
    rule list_new -> SqSelectNode = { q SqSelectOp.value "" __sqs_named }

    rule expr "an expression" -> SqSelectNode = a:conjunction (K_OR b:conjunction { q a b SqSelectOp.or __sqs_node a! })* { a }
    rule conjunction -> SqSelectNode = a:inverse (K_AND b:inverse { q a b SqSelectOp.and __sqs_node a! })* { a }
    rule inverse -> SqSelectNode = K_NOT a:inverse { q a 0 as SqSelectNode SqSelectOp.not __sqs_node } / comparison
    rule comparison -> SqSelectNode = a:relation (
          ("==" / "=") b:relation { q a b SqSelectOp.eq __sqs_node a! }
        / ("<>" / "!=") b:relation { q a b SqSelectOp.ne __sqs_node a! }
        / K_IS K_NOT K_DISTINCT K_FROM b:relation { q a b SqSelectOp.is __sqs_node a! }
        / K_IS K_DISTINCT K_FROM b:relation { q a b SqSelectOp.isnot __sqs_node a! }
        / K_IS K_NOT b:relation { q a b SqSelectOp.isnot __sqs_node a! }
        / K_IS b:relation { q a b SqSelectOp.is __sqs_node a! }
        / K_ISNULL { q a q __sqs_null SqSelectOp.is __sqs_node a! }
        / (K_NOTNULL / K_NOT K_NULL) { q a q __sqs_null SqSelectOp.isnot __sqs_node a! }
        / m:negated? (
              K_BETWEEN b:relation K_AND c:relation {
                  q a b SqSelectOp.between __sqs_node a! c a.c! m a.no! q a c __sqs_deepen }
            / K_LIKE b:relation e:escape? { q a b SqSelectOp.like __sqs_node a! e a.c! m a.no! e if q a e __sqs_deepen end }
            / K_GLOB b:relation { q a b SqSelectOp.glob __sqs_node a! m a.no! }
            / K_IN i:inner { q a 0 as SqSelectNode SqSelectOp.among __sqs_node a! i a.inner! m a.no! }
            / K_IN l:members { q a 0 as SqSelectNode SqSelectOp.among __sqs_node a!
                  l.list@ a.list! l.count@ a.count! m a.no! q a l __sqs_deepen }
            / (K_REGEXP / K_MATCH) { "REGEXP and MATCH are not supported" peg peg_fail }
          )
        )* { a }
    rule negated -> int = K_NOT { 1 }
    rule escape -> SqSelectNode = K_ESCAPE relation
    rule inner -> SqSelect = "(" &K_SELECT x:<balanced> ")" { q x __sqs_inner }
    rule balanced = (text { drop drop } / quoted { drop drop } / "(" balanced ")" / plainly)*
    token plainly = (!"--" !"/*" !['\''] !['"'] !['`'] !['['] [^()])+
    rule members -> SqSelectNode = "(" exprs ")" / "(" ")" { q __sqs_null }
        / name { drop drop "IN takes a list in parentheses here" peg peg_fail q __sqs_null }
    rule relation -> SqSelectNode = a:bits (
          "<=" b:bits { q a b SqSelectOp.le __sqs_node a! }
        / ">=" b:bits { q a b SqSelectOp.ge __sqs_node a! }
        / "<" ![>] b:bits { q a b SqSelectOp.lt __sqs_node a! }
        / ">" b:bits { q a b SqSelectOp.gt __sqs_node a! }
        )* { a }
    rule bits -> SqSelectNode = a:sum (
          "<<" b:sum { q a b SqSelectOp.shl __sqs_node a! }
        / ">>" b:sum { q a b SqSelectOp.shr __sqs_node a! }
        / "&" b:sum { q a b SqSelectOp.bitand __sqs_node a! }
        / "|" ![|] b:sum { q a b SqSelectOp.bitor __sqs_node a! }
        )* { a }
    rule sum -> SqSelectNode = a:product (
          "+" b:product { q a b SqSelectOp.add __sqs_node a! }
        / "->" { "-> and ->> are not supported" peg peg_fail }
        / "-" b:product { q a b SqSelectOp.sub __sqs_node a! }
        )* { a }
    rule product -> SqSelectNode = a:joined (
          "*" b:joined { q a b SqSelectOp.mul __sqs_node a! }
        / "/" b:joined { q a b SqSelectOp.div __sqs_node a! }
        / "%" b:joined { q a b SqSelectOp.mod __sqs_node a! }
        )* { a }
    rule joined -> SqSelectNode = a:collated ("||" b:collated { q a b SqSelectOp.concat __sqs_node a! })* { a }
    rule collated -> SqSelectNode = a:unary (K_COLLATE c:label { q a 0 as SqSelectNode SqSelectOp.collate __sqs_node a! c a.name! })* { a }
    rule unary -> SqSelectNode = "-" a:unary { q a __sqs_negated }
        / "+" a:unary { q a 0 as SqSelectNode SqSelectOp.pos __sqs_node }
        / "~" a:unary { q a 0 as SqSelectNode SqSelectOp.bitnot __sqs_node }
        / primary
    rule primary "a value" -> SqSelectNode = K_NULL { q __sqs_null }
        / case
        / K_CAST "(" a:expr K_AS t:type ")" { q a 0 as SqSelectNode SqSelectOp.cast __sqs_node let n:SqSelectNode in t n.name! n end }
        / K_EXISTS i:inner { q i 1 __sqs_inside }
        / d:hexadecimal {
            d.len 16 > if "a hexadecimal number has up to 16 digits" peg peg_fail end
            q d __sqs_digits __sqs_int }
        / d:number { q d __sqs_number let n:SqSelectNode in d n.name! n end }
        / d:blob { d.len 1 band if "a blob has two digits for each byte" peg peg_fail end q d __sqs_blob }
        / s:string { q s __sqs_text }
        / i:inner { q i 0 __sqs_inside }
        / "(" expr ")"
        / f:name "(" n:call_new (K_DISTINCT { 1 n.distinct! })? ("*" { q SqSelectOp.star "" __sqs_named n.a! } / a:expr { q n a __sqs_add } ("," b:expr { q n b __sqs_add })* { })?
          ")" ((K_FILTER "(") { "FILTER is not supported" peg peg_fail })?
          ((K_OVER ("(" / name { drop drop })) { "windows (OVER) are not supported" peg peg_fail })? { f n.name! n }
        / c:column
        / "?" [0-9]+ { "a ? has no number: the values are in their order" peg peg_fail q __sqs_null }
        / "?" { q __sqs_given }
        / [:@$] { "a value is a ?, without a name" peg peg_fail q __sqs_null }
    rule call_new -> SqSelectNode = { q SqSelectOp.call "" __sqs_named }
    rule column -> SqSelectNode = t:name "." c:name ("." { "write table.column" peg peg_fail })? { q SqSelectOp.column c __sqs_named let n:SqSelectNode in t n.of! n end }
        / x:<c:name> { q SqSelectOp.column c __sqs_named let n:SqSelectNode in x trim nip c.len != n.quoted! n end }
    rule case -> SqSelectNode = K_CASE n:case_new (a:expr { a n.a! q n a __sqs_deepen })?
        (K_WHEN w:expr K_THEN t:expr { q n w __sqs_add q n t __sqs_add })+
        (K_ELSE e:expr { e n.c! q n e __sqs_deepen })? K_END { n }
    rule case_new -> SqSelectNode = { q SqSelectOp.choice "" __sqs_named }
    rule type "a type" -> str = <part+ ("(" "-"? number ("," "-"? number)? ")")?>
    rule part -> str = plain
    rule name "a name" -> str = plain / quoted { let a:str in q a __sqs_unquote end }
    rule string "a text" -> str = text { let a:str in q a __sqs_unquote end }
    token hexadecimal "a number" = "0" [xX] <[0-9a-fA-F]+> !letter
    token number "a number" = <([0-9]+ ("." [0-9]*)? / "." [0-9]+) ([eE] [+\-]? [0-9]+)?> !letter ![.]
    token blob "a blob" = [xX] "'" <[0-9a-fA-F]*> "'"
    token text "a text" = <"'" ("''" / [^'\''])* "'">
    token quoted "a name" = <"\"" ("\"\"" / [^'"'])* "\"" / "[" [^']']* "]" / "`" ("``" / [^'`'])* "`">
    token plain "a name" = !reserved <[a-zA-Z_\x80-\xff] [a-zA-Z0-9_$\x80-\xff]*>
    token letter = [a-zA-Z0-9_$\x80-\xff]
    # (the longer ones first: "not" is the start of "notnull")
    token reserved = (~"intersect" / ~"distinct" / ~"natural" / ~"notnull" / ~"between" / ~"collate" / ~"indexed" /
        ~"select" / ~"having" / ~"isnull" / ~"regexp" / ~"escape" / ~"exists" / ~"except" / ~"window" /
        ~"values" / ~"where" / ~"group" / ~"order" / ~"limit" / ~"using" / ~"right" / ~"outer" / ~"inner" /
        ~"cross" / ~"match" / ~"union" / ~"from" / ~"join" / ~"left" / ~"full" / ~"null" / ~"like" /
        ~"glob" / ~"case" / ~"when" / ~"then" / ~"else" / ~"cast" / ~"with" / ~"and" / ~"not" / ~"end" /
        ~"as" / ~"on" / ~"or" / ~"is" / ~"in") !letter
    token K_SELECT "SELECT" = ~"select" !letter
    token K_FROM "FROM" = ~"from" !letter
    token K_WHERE "WHERE" = ~"where" !letter
    token K_GROUP "GROUP" = ~"group" !letter
    token K_BY "BY" = ~"by" !letter
    token K_HAVING "HAVING" = ~"having" !letter
    token K_ORDER "ORDER" = ~"order" !letter
    token K_LIMIT "LIMIT" = ~"limit" !letter
    token K_OFFSET "OFFSET" = ~"offset" !letter
    token K_DISTINCT "DISTINCT" = ~"distinct" !letter
    token K_ALL "ALL" = ~"all" !letter
    token K_AS "AS" = ~"as" !letter
    token K_ON "ON" = ~"on" !letter
    token K_USING "USING" = ~"using" !letter
    token K_JOIN "JOIN" = ~"join" !letter
    token K_LEFT "LEFT" = ~"left" !letter
    token K_RIGHT "RIGHT" = ~"right" !letter
    token K_FULL "FULL" = ~"full" !letter
    token K_OUTER "OUTER" = ~"outer" !letter
    token K_INNER "INNER" = ~"inner" !letter
    token K_CROSS "CROSS" = ~"cross" !letter
    token K_NATURAL "NATURAL" = ~"natural" !letter
    token K_AND "AND" = ~"and" !letter
    token K_OR "OR" = ~"or" !letter
    token K_NOT "NOT" = ~"not" !letter
    token K_NULL "NULL" = ~"null" !letter
    token K_ISNULL "ISNULL" = ~"isnull" !letter
    token K_NOTNULL "NOTNULL" = ~"notnull" !letter
    token K_IS "IS" = ~"is" !letter
    token K_IN "IN" = ~"in" !letter
    token K_BETWEEN "BETWEEN" = ~"between" !letter
    token K_LIKE "LIKE" = ~"like" !letter
    token K_GLOB "GLOB" = ~"glob" !letter
    token K_REGEXP "REGEXP" = ~"regexp" !letter
    token K_MATCH "MATCH" = ~"match" !letter
    token K_ESCAPE "ESCAPE" = ~"escape" !letter
    token K_COLLATE "COLLATE" = ~"collate" !letter
    token K_CASE "CASE" = ~"case" !letter
    token K_WHEN "WHEN" = ~"when" !letter
    token K_THEN "THEN" = ~"then" !letter
    token K_ELSE "ELSE" = ~"else" !letter
    token K_END "END" = ~"end" !letter
    token K_CAST "CAST" = ~"cast" !letter
    token K_EXISTS "EXISTS" = ~"exists" !letter
    token K_UNION "UNION" = ~"union" !letter
    token K_EXCEPT "EXCEPT" = ~"except" !letter
    token K_INTERSECT "INTERSECT" = ~"intersect" !letter
    token K_WINDOW "WINDOW" = ~"window" !letter
    token K_ASC "ASC" = ~"asc" !letter
    token K_DESC "DESC" = ~"desc" !letter
    token K_NULLS "NULLS" = ~"nulls" !letter
    token K_FIRST "FIRST" = ~"first" !letter
    token K_LAST "LAST" = ~"last" !letter
    token K_FILTER "FILTER" = ~"filter" !letter
    token K_OVER "OVER" = ~"over" !letter
    token K_INDEXED "INDEXED" = ~"indexed" !letter
end

# Reads q.sql@.
[* | q:SqSelect] -> [*]
word __sqs_parse
    let q:SqSelect in
        q.sql@ q _SqSelectSql.parse let problem:str in problem nip if problem __sqs_fail end end
        q.nodes@ 900 > if "the expression is nested too deeply" __sqs_wrong end
        q.sources@ da_len SQ_SELECT_TABLES > if "too many tables" __sqs_wrong end
    end
end

# ---------------------------------------------------------------------------
#  What the names mean
# ---------------------------------------------------------------------------

const _SQS_OUTER 0x100000000    # among a node's tables: a value of the SELECT around this one

const _SQS_ALIAS 1              # the name of a result can be used here
const _SQS_SUMS 2               # and a count, sum ...

[*, q:SqSelect | i:int] -> [* | s:SqSelectSource]
word __sqs_table let q:SqSelect i in q.sources@ i da_get end end

# A collation to compare with: the bytes when there is none.
[* | how:int] -> [* | how:int]
word __sqs_how
    let how in
        how SqCollation.other as int == if "a collation that the program which made the file brings along is needed for this: it is not known here" __sqs_wrong end
        how SQ_SELECT_NONE == if SqCollation.binary as int else how end
    end
end

# How the two are compared.
[*, a:SqSelectNode | b:SqSelectNode] -> [* | how:int]
word __sqs_by
    let a:SqSelectNode b:SqSelectNode in
        a.fixed@ if a.how@
        elif b.fixed@ if b.how@
        elif a.how@ SQ_SELECT_NONE != if a.how@
        else b.how@ end
        __sqs_how
    end
end

# The affinity that is put on both values of a comparison, from theirs.
[*, a:int | b:int] -> [* | affinity:int]
word __sqs_as
    let a b in
        a SQ_SELECT_NONE == if b
        elif b SQ_SELECT_NONE == if a
        elif a SqAffinity.numeric as int >= b SqAffinity.numeric as int >= or if SqAffinity.numeric as int
        else SQ_SELECT_NONE end
        let as_ in
            as_ SqAffinity.numeric as int >= if SqAffinity.numeric as int
            elif as_ SqAffinity.text as int == if as_ else SQ_SELECT_NONE end
        end
    end
end

# What the node takes over from a part of it.
[*, n:SqSelectNode | part:SqSelectNode] -> [*]
word __sqs_pick
    let n:SqSelectNode part:SqSelectNode in
        part if
            n.refs@ part.refs@ bor n.refs!
            n.has_sums@ part.has_sums@ bor n.has_sums!
            part.fixed@ n.fixed@ not and if 1 n.fixed! part.how@ n.how! end
        end
    end
end

# The collation of the first argument that has one.
[* | n:SqSelectNode] -> [* | how:int]
word __sqs_first_how
    SqSelectNode.list@ let arg:SqSelectNode in
        while arg do arg.how@ SQ_SELECT_NONE != if arg.how@ __sqs_how ret end arg.next@ arg! end
        SqCollation.binary as int
    end
end

[* | name:str] -> [* | bool]
word __sqs_is_rowid?
    let s:str in s "rowid" streq_ci s "_rowid_" streq_ci or s "oid" streq_ci or end
end

# How many columns it has for the statement.
[* | s:SqSelectSource] -> [* | n:int]
word __sqs_width let s:SqSelectSource in s.merged@ if s.merged@ SqSelect.names@ strlist_len else s.table@ sq_column_count end end end

# Makes n that column.
[*, q:SqSelect, source:int, col:int | n:SqSelectNode] -> [*]
word __sqs_needs
    let q:SqSelect source col n:SqSelectNode in
        q source __sqs_table let s:SqSelectSource in
            s.merged@ if
                n.alias@ nip 0 == if s.merged@ SqSelect.names@ col strlist_get n.alias! end
                s.merged@ SqSelect.results@ SqSelectNode.list@ let r:SqSelectNode in
                    col for r.next@ r! end
                    r.col@ col!
                end
            end
            s.table@ let t:SqTable in
                col t.rowid@ == t.keyed@ not and if SQ_ROWID col! end
                SqSelectOp.column n.op!  source n.source!  col n.col!  1 source shl n.refs!  t n.home!
                col SQ_ROWID == if
                    SqAffinity.integer as int n.affinity!
                    t.rowid@ 0 >= if t t.rowid@ sq_column_at SqColumn.name@ else "rowid" end n.name!
                else
                    t col sq_column_at let c:SqColumn in
                        c.slot@ 0 < if t.name@ c.name@ "the column %s.%s is computed when it is read and not in the file: it cannot be used here" sprintf __sqs_fail end
                        c.affinity@ as int n.affinity!  c.collation@ as int n.how!  c.name@ n.name!
                    end
                end
                s.used@ col da_find 0 < if s.used@ col da_push s.used! end
            end
        end
    end
end

# How many of the tables in FROM have the column, the last of these and its
# number there, and how many tables have that name.
[*, q:SqSelect | n:SqSelectNode] -> [*, tables:int, source:int, col:int | found:int]
word __sqs_where
    0 0 0 0 let q:SqSelect n:SqSelectNode found source col tables in
        q.sources@ da_len for i in
            q i __sqs_table let s:SqSelectSource in
                n.of@ let of:str in of.len 0 == of s.alias@ streq_ci or end if
                    1 tables+!
                    s __sqs_width for k in
                        s.merged@ if s.merged@ SqSelect.names@ k strlist_get else s.table@ k sq_column_at SqColumn.name@ end n.name@ streq_ci if
                            1 found+!  i source!  k col!
                            # (a SELECT in FROM can have two of the name: the first counts)
                            break
                        end
                    end
                end
            end
        end
        found 0 == n.name@ __sqs_is_rowid? and if
            q.sources@ da_len for i in
                q i __sqs_table let s:SqSelectSource in
                    n.of@ let of:str in of.len 0 == of s.alias@ streq_ci or end s.table@ SqTable.keyed@ not and s.merged@ 0 == and if
                        1 found+!  i source!  SQ_ROWID col!
                    end
                end
            end
        end
        tables source col found
    end
end

# The node for a column of a SELECT around this one, 0: they have none of that name.
[*, q:SqSelect | n:SqSelectNode] -> [* | g:SqSelectNode]
word __sqs_outward
    dup SqSelectNode.name@ let q:SqSelect n:SqSelectNode name:str in
        q.outside@ let o:SqSelect in
            o 0 == if 0 as SqSelectNode ret end
            o n __sqs_where let tables source col found in
                tables drop
                found 1 > if name "%s: more than one table has this column; write table.column" sprintf __sqs_fail end
                found if
                    o SqSelectOp.column name __sqs_named let y:SqSelectNode in o source col y __sqs_needs 1 y.ready! y end
                else
                    n.of@ nip 0 == o.results@ 0 != and if
                        o.results@ SqSelectNode.list@ let r:SqSelectNode in
                            while r do
                                r.alias@ name streq_ci if name "%s is the name of a result of the SELECT around this one: write what it stands for" sprintf __sqs_fail end
                                r.next@ r!
                            end
                        end
                    end
                    o n __sqs_outward
                end let y:SqSelectNode in
                    y 0 == if y ret end
                    q SqSelectOp.outer name __sqs_named let g:SqSelectNode in
                        n.of@ g.of!  y g.outer!  y.affinity@ g.affinity!  y.how@ g.how!  _SQS_OUTER g.refs!  1 g.ready!
                        q.given@ g da_push q.given!
                        g
                    end
                end
            end
        end
    end
end

# The node for a name: a column, a result, true or false.
[*, q:SqSelect, n:SqSelectNode | mode:int] -> [* | n:SqSelectNode]
word __sqs_column
    let q:SqSelect n:SqSelectNode mode in q n __sqs_where let tables source col found in
        found 1 > if n.name@ "%s: more than one table has this column; write table.column" sprintf __sqs_fail end
        found if q source col n __sqs_needs n ret end
        n.of@ let of:str in
            of.len if
                q n __sqs_outward let g:SqSelectNode in g if g ret end end
                q.outside@ let o:SqSelect in while o do o n __sqs_where 2drop drop tables max tables! o.outside@ o! end end
                tables if of n.name@ else "" "" end let a:str b:str in
                    tables if a b "the table %s has no column %s" sprintf else of "there is no table %s in FROM" sprintf end __sqs_fail
                end
            end
        end
        mode _SQS_ALIAS band if
            q.results@ SqSelectNode.list@ let r:SqSelectNode in
                while r do
                    r.alias@ n.name@ streq_ci if
                        r.has_sums@ mode _SQS_SUMS band not and if n.name@ "%s is a count or sum: it cannot be used here" sprintf __sqs_fail end
                        # (a copy, so that it can stand in another list)
                        q.arena@ SqSelectNode.size arena_alloc as SqSelectNode let to:SqSelectNode in
                            to r SqSelectNode.size memcpy 2drop 0 to.next!
                            to.op@ SqSelectOp.sums == if q.sums@ to da_push q.sums! end
                            0 to.sb!
                            to.asked@ if q.asks@ to da_push q.asks! end
                            to
                        end
                        ret
                    end
                    r.next@ r!
                end
            end
        end
        q n __sqs_outward let g:SqSelectNode in g if g ret end end
        n.quoted@ not if
            n.name@ "true" streq_ci if q 1 __sqs_int ret end
            n.name@ "false" streq_ci if q 0 __sqs_int ret end
        end
        n.quoted@ if n.name@ "there is no column \"%s\" (a text is written in single quotes)"
        elif q.sources@ da_len 0 == if n.name@ "there is no column %s: there is no FROM"
        else n.name@ "there is no column %s" end sprintf __sqs_fail
    end end
end

# Which function the call is, and whether it has the arguments for it.
[*, q:SqSelect | n:SqSelectNode] -> [*]
word __sqs_function
    let q:SqSelect n:SqSelectNode in
        n.name@ let name:str in
            q.arena@ name.len arena_alloc let low in
                low name.ptr name.len memcpy 2drop
                low name.len to_lower! let s:str in
                    s match
                        ["count"] => SqSelectFn.counted 0 1
                        ["sum"] => SqSelectFn.sum 1 1
                        ["total"] => SqSelectFn.total 1 1
                        ["avg"] => SqSelectFn.avg 1 1
                        ["min"] => n.count@ 1 == if SqSelectFn.min else SqSelectFn.least end 1 100
                        ["max"] => n.count@ 1 == if SqSelectFn.max else SqSelectFn.greatest end 1 100
                        ["group_concat"] => SqSelectFn.concat 1 2
                        ["string_agg"] => SqSelectFn.concat 2 2
                        ["abs"] => SqSelectFn.abs 1 1
                        ["lower"] => SqSelectFn.lower 1 1
                        ["upper"] => SqSelectFn.upper 1 1
                        ["length"] => SqSelectFn.length 1 1
                        ["substr"] => SqSelectFn.substr 2 3
                        ["substring"] => SqSelectFn.substr 2 3
                        ["trim"] => SqSelectFn.trim 1 2
                        ["ltrim"] => SqSelectFn.ltrim 1 2
                        ["rtrim"] => SqSelectFn.rtrim 1 2
                        ["replace"] => SqSelectFn.replace 3 3
                        ["instr"] => SqSelectFn.instr 2 2
                        ["round"] => SqSelectFn.round 1 2
                        ["coalesce"] => SqSelectFn.coalesce 2 100
                        ["ifnull"] => SqSelectFn.coalesce 2 2
                        ["nullif"] => SqSelectFn.nullif 2 2
                        ["typeof"] => SqSelectFn.typeof 1 1
                        ["iif"] => SqSelectFn.iif 3 3
                        ["hex"] => SqSelectFn.hex 1 1
                        ["sign"] => SqSelectFn.sign 1 1
                        ["char"] => SqSelectFn.chars 1 100
                        ["unicode"] => SqSelectFn.unicode 1 1
                        [_] => name "there is no function %s here" sprintf __sqs_fail 0 0 0
                    end
                    let fn least most in
                        fn n.fn!
                        n.count@ least < n.count@ most > or if name n.count@ "%s: %d is not a number of arguments it takes" sprintf __sqs_fail end
                        n.a@ fn SqSelectFn.counted != and if name "%s(*): only count takes a *" sprintf __sqs_fail end
                        n.distinct@ if
                            fn SqSelectFn.concat > if name "%s does not take DISTINCT" sprintf __sqs_fail end
                            n.count@ 1 != if name "%s(DISTINCT ...) takes one argument" sprintf __sqs_fail end
                        end
                    end
                end
            end
        end
    end
end

# Finds what the names in the expression mean, and what it is compared as;
# another node can stand for it then.
[*, q:SqSelect, n:SqSelectNode | mode:int] -> [* | n:SqSelectNode]
word __sqs_resolve
    let q:SqSelect n:SqSelectNode mode in
        n 0 == if n ret end
        n.ready@ if n ret end
        n.op@ SqSelectOp.star == if "* stands alone, or in count(*)" __sqs_wrong end
        n.op@ SqSelectOp.column == if
            q n mode __sqs_column let to:SqSelectNode in 1 to.ready! to ret end
        end
        n.op@ SqSelectOp.call == if
            q n __sqs_function
            n.fn@ SqSelectFn.concat <= if
                mode _SQS_SUMS band not if n.name@ "%s cannot be used here: it is of many rows" sprintf __sqs_fail end
                SqSelectOp.sums n.op!  mode _SQS_SUMS bxor mode!
                n.a@ if 0 n.a! end
            end
        end
        # CASE x WHEN y is CASE WHEN x = y
        n.op@ SqSelectOp.choice == n.a@ and if
            n.list@ 0 let w:SqSelectNode before:SqSelectNode in
                while w do
                    q n.a@ w SqSelectOp.eq __sqs_node let x:SqSelectNode in
                        w.next@ x.next!
                        before if x before.next! else x n.list! end
                    end
                    w.next@ before!
                    before.next@ w!
                end
            end
            0 n.a!
        end
        # IS TRUE, unless there is a column of that name
        n.op@ is? [SqSelectOp.is | SqSelectOp.isnot] if
            n.b@ let b:SqSelectNode in
                # (for SQLite x IN () is the word false itself)
                b.op@ SqSelectOp.among == if b.count@ 0 == b.inner@ 0 == and if
                    q b.no@ __sqs_int n.b!  n.op@ SqSelectOp.isnot == n.no!  SqSelectOp.truth n.op!
                end end
                b.op@ SqSelectOp.column == if
                    q b mode __sqs_resolve let to:SqSelectNode in
                        to n.b!
                        to.op@ SqSelectOp.value == if
                            n.op@ SqSelectOp.isnot == n.no!  SqSelectOp.truth n.op!
                        end
                    end
                end
            end
        end
        q n.a@ mode __sqs_resolve n.a!  q n.b@ mode __sqs_resolve n.b!  q n.c@ mode __sqs_resolve n.c!
        n.inner@ if n n.inner@ __sqs_know end
        0 n.list@ 0 let before:SqSelectNode arg:SqSelectNode next:SqSelectNode in
            while arg do
                arg.next@ next!
                q arg mode __sqs_resolve let to:SqSelectNode in
                    next to.next!
                    before if to before.next! else to n.list! end
                    to before!
                end
                next arg!
            end
        end
        n n.a@ __sqs_pick  n n.b@ __sqs_pick
        n.list@ let arg:SqSelectNode in while arg do n arg __sqs_pick arg.next@ arg! end end
        n n.c@ __sqs_pick
        n.a@ n.b@ let a:SqSelectNode b:SqSelectNode in
            n.op@ match
                [SqSelectOp.collate] =>
                    n.name@ sq_collation as int n.how!  1 n.fixed!  a.affinity@ n.affinity!
                    n.how@ SqCollation.other as int == if n.name@ "there is no collation %s here: BINARY, NOCASE and RTRIM are known" sprintf __sqs_fail end
                [SqSelectOp.cast] => a.how@ n.how!  n.name@ sq_affinity as int n.affinity!
                [SqSelectOp.pos] => a.how@ n.how!
                [SqSelectOp.eq | SqSelectOp.ne | SqSelectOp.lt | SqSelectOp.le | SqSelectOp.gt | SqSelectOp.ge | SqSelectOp.is | SqSelectOp.isnot] =>
                    a.affinity@ b.affinity@ __sqs_as n.as!  a b __sqs_by n.by!
                [SqSelectOp.between] =>
                    a.affinity@ b.affinity@ __sqs_as n.as!  a b __sqs_by n.by!
                    a.affinity@ n.c@ SqSelectNode.affinity@ __sqs_as n.as_too!  a n.c@ __sqs_by n.by_too!
                [SqSelectOp.among] => n.inner@ if
                        # (x IN (SELECT y) compares as x = y)
                        n.inner@ SqSelect.results@ SqSelectNode.list@ let y:SqSelectNode in
                            a.affinity@ y.affinity@ __sqs_as n.as!  a y __sqs_by n.by!
                        end
                    else
                    a.affinity@ SQ_SELECT_NONE __sqs_as n.as!
                    # (SQLite makes x = y of x IN (y))
                    n.count@ 1 == and-if n.list@ SqSelectNode.refs@ 0 == end if a n.list@ __sqs_by else a.how@ __sqs_how end n.by!
                    end
                [SqSelectOp.call | SqSelectOp.sums] =>
                    n.fn@ let fn in
                        fn is? [SqSelectFn.min | SqSelectFn.max | SqSelectFn.least | SqSelectFn.greatest | SqSelectFn.nullif] n.distinct@ or if
                            n __sqs_first_how n.by!
                        end
                    end
                [_] =>
            end
        end
        # (of a column whose bytes do not matter a long row is not read)
        n.op@ match
            [SqSelectOp.is | SqSelectOp.isnot] => n.b@ let b:SqSelectNode in b.op@ SqSelectOp.value == b.asked@ 0 == and b.value.kind@ SqKind.null == and if n.a@ 1 else 0 as SqSelectNode 0 end end
            [SqSelectOp.call] => n.list@ n.fn@ SqSelectFn.typeof == if 1 elif n.fn@ SqSelectFn.length == if 2 else 0 end
            [SqSelectOp.sums] => n.list@ n.fn@ SqSelectFn.counted == n.distinct@ 0 == and if 1 else 0 end
            [_] => 0 as SqSelectNode 0
        end
        let of:SqSelectNode glance in of glance 0 != and and-if of.op@ SqSelectOp.column == end if glance of.glance! end end
        n.op@ SqSelectOp.sums == if
            # (SQLite makes it one of the outer SELECT)
            n.refs@ _SQS_OUTER == if n.name@ "%s: a count or sum of nothing but columns of the SELECT around this one is not supported" sprintf __sqs_fail end
            1 n.has_sums! q.sums@ n da_push q.sums!
        end
        1 n.ready!
        n
    end
end

# What the names in the SELECT inside mean, and what that makes of its node.
[*, n:SqSelectNode | i:SqSelect] -> [*]
word __sqs_know
    let n:SqSelectNode i:SqSelect in
        # (EXISTS looks at no column of a *)
        n.exists@ i.sources@ da_len 0 != and i.groups@ 0 == and i.having@ 0 == and i.orders@ 0 == and if
            i.results@ SqSelectNode.list@ let r:SqSelectNode in
                r.op@ SqSelectOp.star == r.name@ nip 0 == and r.next@ 0 == and if i 1 __sqs_int let one:SqSelectNode in r.text@ one.text! i.results@ one SqSelectNode.list! i.results@ one SqSelectNode.last! end end
            end
        end
        i __sqs_names
        n.exists@ not i.width@ 1 != and if i.width@ "a SELECT inside another gives one column here, not %d" sprintf __sqs_fail end
        i.given@ da_len for k in
            i.given@ k da_get SqSelectNode.outer@ SqSelectNode.refs@ n.refs@ bor n.refs!
        end
        n.op@ SqSelectOp.inner == n.exists@ not and if i.results@ SqSelectNode.list@ SqSelectNode.affinity@ n.affinity! end
    end
end

# The columns that a * among the results stands for, added to the list n (their
# text is the * as it was written).
[*, q:SqSelect, star:SqSelectNode | n:SqSelectNode] -> [*]
word __sqs_star
    0 2 pick SqSelectNode.name@ let q:SqSelect star:SqSelectNode n:SqSelectNode found of:str in
        q.sources@ da_len 0 == if "* needs a FROM" __sqs_wrong end
        q.sources@ da_len for i in
            q i __sqs_table let s:SqSelectSource in
                of.len 0 == of s.alias@ streq_ci or if
                    1 found!
                    s __sqs_width for k in
                        q SqSelectOp.column "" __sqs_named let x:SqSelectNode in
                            q i k x __sqs_needs  1 x.ready!  star.text@ x.text!  q n x __sqs_add
                        end
                    end
                end
            end
        end
        found not if of "there is no table %s in FROM" sprintf __sqs_fail end
    end
end

# Resolves the terms of a GROUP BY or ORDER BY: a number is that result.
[*, q:SqSelect, list:SqSelectNode, mode:int | what:str] -> [*]
word __sqs_listed
    let q:SqSelect list:SqSelectNode mode what:str in
        0 list.list@ 0 let before:SqSelectNode term:SqSelectNode next:SqSelectNode in
            while term do
                term.next@ next!
                # (ORDER BY's are each in a node that says how)
                what.ptr u8@ 'O' == let order in
                    order if term.a@ else term end let x:SqSelectNode in
                        x 0 as SqSelectNode let core:SqSelectNode under:SqSelectNode in
                            while core.op@ SqSelectOp.collate == do core under! core.a@ core! end
                            0 let to:SqSelectNode in
                                core.op@ is? [SqSelectOp.neg | SqSelectOp.pos] if core.a@ else core end let digits:SqSelectNode in
                                    digits.op@ SqSelectOp.value == digits.name@ nip and and-if digits.value.kind@ SqKind.int == digits.value.v@ 0x7fffffff <= and end if
                                        core.op@ SqSelectOp.neg == if 0 else digits.value.v@ end let k in
                                            k 1 < k q.results@ SqSelectNode.count@ > or if what q.results@ SqSelectNode.count@ "%s: a number is one of the %d results" sprintf __sqs_fail end
                                            q.results@ SqSelectNode.list@ to!
                                            k 1 - for i in to.next@ to! end
                                        end
                                    end
                                end
                                # the name of a result comes before a column's in ORDER BY
                                to 0 == order and core.op@ SqSelectOp.column == and if
                                    core.of@ nip 0 == if
                                        q.results@ SqSelectNode.list@ let r:SqSelectNode in
                                            while r do r.alias@ core.name@ streq_ci if r to! break end r.next@ r! end
                                        end
                                    end
                                end
                                to if
                                    to.has_sums@ mode _SQS_SUMS band not and if what "%s: this result is a count or sum" sprintf __sqs_fail end
                                    # (a node that has the result's value, for it can be in one list only)
                                    q to 0 as SqSelectNode SqSelectOp.collate __sqs_node let link:SqSelectNode in
                                        to.how@ link.how!  to.affinity@ link.affinity!  to.refs@ link.refs!  to.fixed@ link.fixed!  to.has_sums@ link.has_sums!
                                        1 link.ready!
                                        under if link under.a! else link x! end
                                    end
                                end
                            end
                        end
                        q x mode __sqs_resolve let to:SqSelectNode in
                            order if
                                to term.a!  to.how@ term.how!  to.refs@ term.refs!  to.has_sums@ term.has_sums!  1 term.ready!
                            else
                                # (its own node too, for a column can be in two lists)
                                to.next@ if q to 0 as SqSelectNode SqSelectOp.collate __sqs_node let link:SqSelectNode in to.how@ link.how! to.refs@ link.refs! 1 link.ready! link to! end end
                                next to.next!
                                before if to before.next! else to list.list! end
                                to before!
                            end
                        end
                    end
                end
                next term!
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Values
# ---------------------------------------------------------------------------

[* | n:SqSelectNode] -> [*]
word __sqs_null! let n:SqSelectNode in SqKind.null n.value.kind! 0 n.value.v! 0 n.value.n! end end

[*, v:int | n:SqSelectNode] -> [*]
word __sqs_int! let v n:SqSelectNode in SqKind.int n.value.kind! v n.value.v! 0 n.value.n! end end

[*, float | n:SqSelectNode] -> [*]
word __sqs_real! let x:float n:SqSelectNode in x fnan? if n __sqs_null! else SqKind.real n.value.kind! x n.value.v! 0 n.value.n! end end end

[*, s:str | n:SqSelectNode] -> [*]
word __sqs_text! let s:str n:SqSelectNode in SqKind.text n.value.kind! s n.value.n! n.value.v! end end

[*, v:SqValue | n:SqSelectNode] -> [*]
word __sqs_value! let v:SqValue n:SqSelectNode in v.kind@ n.value.kind! v.v@ n.value.v! v.n@ n.value.n! end end

[*, v:SqValue | to:SqValue] -> [*]
word __sqs_copy let v:SqValue to:SqValue in v.kind@ to.kind! v.v@ to.v! v.n@ to.n! end end

# The node's room for a text, empty.
[*, q:SqSelect | n:SqSelectNode] -> [* | sb:ptr]
word __sqs_sb
    let q:SqSelect n:SqSelectNode in
        n.sb@ 0 == if 32 strbuf_new n.sb!  q.bufs@ n.sb@ da_push q.bufs! end
        n.sb@ strbuf_reset
    end
end

# A blob is taken as a text, or a text as a blob: only the same bytes are the
# same in both.
[* | q:SqSelect] -> [*]
word __sqs_utf8
    let q:SqSelect in
        q.db@ Sqlite.encoding@ 1 > if "a blob as a text, or a text as a blob, is not supported in a file with UTF-16 texts" __sqs_wrong end
    end
end

# Appends the value as a text.
[*, q:SqSelect, sb:ptr | v:SqValue] -> [* | sb:ptr]
word __sqs_put
    let q:SqSelect sb v:SqValue in
        v.kind@ match
            [SqKind.text] => sb v.v@ as ptr v.n@ strbuf_append
            [SqKind.int] => sb v.v@ strbuf_append_int
            [SqKind.real] => sb v.v@ as float _sq_real_text
            [SqKind.blob] => q __sqs_utf8 sb v.v@ as ptr v.n@ strbuf_append
            [_] => sb
        end
    end
end

# The value as a text, made in sb when it is none.
[*, q:SqSelect, v:SqValue | sb:ptr] -> [* | s:str]
word __sqs_str
    let q:SqSelect v:SqValue sb in
        v.kind@ SqKind.text == if v.v@ as ptr v.n@ else q sb strbuf_reset v __sqs_put strbuf_str end
    end
end

# Up to a NUL: some functions look no further.
[* | s:str] -> [* | s:str]
word __sqs_c
    let s:str in s.ptr s.len 0 index_of_byte let i in i 0 < if s else s.ptr i end end end
end

# The value to compute with: an integer or a double.
[* | v:SqValue] -> [*, any | kind:SqKind]
word __sqs_num
    let v:SqValue in
        v.kind@ let k:SqKind in
            k is? [SqKind.text | SqKind.blob] not if v.v@ k ret end
            v.v@ as ptr v.n@ let s:str in
                s _sq_number_text let n real all in
                    n 0 == if 0 SqKind.int ret end
                    real not if s _sq_text_int if SqKind.int ret end drop end
                    s _sq_text_real SqKind.real
                end
            end
        end
    end
end

[* | v:SqValue] -> [* | float]
word __sqs_real
    dup __sqs_num let v:SqValue x k in
        k SqKind.real == if x as float ret end
        k SqKind.int != if 0.0 as float ret end
        x 0 == v.kind@ SqKind.text >= and if
            # (the 0 of a text with a minus is below 0)
            v.v@ as ptr v.n@ trim let s:str in s.len and-if s.ptr u8@ '-' == end if -0.0 as float ret end end
        end
        x int>float
    end
end

# The double as an integer, without what is after its point.
[* | float] -> [* | n:int]
word __sqs_cut
    let x:float in
        x -9223372036854775808.0 f<= if 0x8000000000000000 ret end
        x 9223372036854775807.0 f>= if 0x7fffffffffffffff ret end
        x float>int
    end
end

# The value as an integer.  (Of a text, the digits before a point.)
[* | v:SqValue] -> [* | n:int]
word __sqs_whole
    let v:SqValue in
        v.kind@ match
            [SqKind.int] => v.v@
            [SqKind.real] => v.v@ as float __sqs_cut
            [SqKind.null] => 0
            [_] => v.v@ as ptr v.n@ _sq_text_int drop
        end
    end
end

# (bits go off at the top, as they do in SQLite)
[*, x:int | y:int] -> [* | n:int]
word __sqs_shl shl end wrapping

# The same in 32 bits: SQLite's functions take no more of an integer.
[* | v:SqValue] -> [* | n:int]
word __sqs_small __sqs_whole 32 shl 32 sar end wrapping

# 0: false, 1: true, 2: NULL.
[* | v:SqValue] -> [* | t:int]
word __sqs_truth
    let v:SqValue in
        v.kind@ SqKind.null == if 2
        elif v.kind@ SqKind.int == if v.v@ 0 !=
        else v __sqs_real 0.0 f!= end
    end
end

[*, q:SqSelect, a:SqValue, b:SqValue | by:int] -> [* | order:int]
word __sqs_order
    let q:SqSelect a:SqValue b:SqValue by in
        by SqCollation.binary as int == a.kind@ SqKind.text == and b.kind@ SqKind.text == and if
            q.db@ Sqlite.encoding@ let code in
                code 1 > if
                    # (the bytes are those that the file has)
                    64 strbuf_new 64 strbuf_new let x y in
                        x a.v@ as ptr a.n@ code 3 == _sq_utf8>utf16 drop  y b.v@ as ptr b.n@ code 3 == _sq_utf8>utf16 drop
                        x strbuf_str y strbuf_str by as SqCollation _sq_text_order
                        x strbuf_free y strbuf_free
                    end
                    ret
                end
            end
        end
        a b by as SqCollation _sq_order
    end
end

# Makes a number a text.
[*, q:SqSelect, v:SqValue | sb:ptr] -> [*]
word __sqs_textual
    let q:SqSelect v:SqValue sb in
        v.kind@ is? [SqKind.int | SqKind.real] if q v sb __sqs_str v.n! v.v! SqKind.text v.kind! end
    end
end

# The value's text is copied to sb: its place may be written over.
[*, v:SqValue | sb:ptr] -> [*]
word __sqs_aside
    let v:SqValue sb in
        v.kind@ SqKind.text >= if sb strbuf_reset v.v@ as ptr v.n@ strbuf_append strbuf_data v.v! end
    end
end

# Two values as a comparison has them.
[*, q:SqSelect, a:SqValue, b:SqValue, as:int | by:int] -> [* | order:int]
word __sqs_compare
    let q:SqSelect a:SqValue b:SqValue as_ by in
        as_ SQ_SELECT_NONE != a.kind@ SqKind.text == b.kind@ SqKind.text == or and if
            q.x.addr as SqValue q.y.addr as SqValue let x:SqValue y:SqValue in
                a x __sqs_copy  b y __sqs_copy
                as_ SqAffinity.text as int == if q x q.t1@ __sqs_textual  q y q.t2@ __sqs_textual
                else x SqAffinity.numeric q.t1@ _sq_apply  y SqAffinity.numeric q.t2@ _sq_apply end
                q x y by __sqs_order
            end
        else q a b by __sqs_order end
    end
end

# ---------------------------------------------------------------------------
#  Patterns
# ---------------------------------------------------------------------------

[* | cp:int] -> [* | cp:int]
word __sqs_low let c in c 'A' - 26 u< if c 32 + else c end end end

# The character against the [...] whose content begins at i: where the
# pattern goes on, or -1.
[*, p:str, i:int | c:int] -> [* | next:int]
word __sqs_set
    0 0 0 let p:str i c before seen not_ in
        i p.len < and-if p.ptr i + u8@ '^' == end if 1 not_! 1 i+! end
        i p.len < and-if p.ptr i + u8@ ']' == end if c ']' == seen! 1 i+! end
        begin
            i p.len >= if -1 ret end
            p.ptr i + p.len i - utf8_decode let d size in
                size i+!
                d ']' == if break end
                d '-' == before 0 > and i p.len < and and-if p.ptr i + u8@ ']' != end if
                    p.ptr i + p.len i - utf8_decode let e size_too in
                        size_too i+!
                        c before >= c e <= and if 1 seen! end
                    end
                    0 before!
                else
                    c d == if 1 seen! end
                    d before!
                end
            end
        again
        seen not_ != if i else -1 end
    end
end

# Whether n bytes are the same but for the case of ASCII letters.
[*, a:ptr, b:ptr | n:int] -> [* | bool]
word __sqs_same_low?
    let a b n in
        n for i in
            a i + u8@ b i + u8@ let x y in x y != if x __sqs_low y __sqs_low != if 0 ret end end end
        end
        1
    end
end

# Whether the pattern of a LIKE has ASCII characters and % only.
[* | p:str] -> [* | bool]
word __sqs_plain?
    let p:str in
        p.len for i in p.ptr i + u8@ let b in b 127 > b '_' == or if 0 ret end end end
        1
    end
end

# Where its first % is, -1: it has none.  (a pattern is short)
[* | p:str] -> [* | i:int]
word __sqs_percent let p:str in p.len for i in p.ptr i + u8@ '%' == if i ret end end -1 end end

# The same as __sqs_matches? for such a pattern, byte by byte: what is between
# two % has to be there, in this order.
[*, s:str | p:str] -> [* | bool]
word __sqs_like_plain?
    0 0 let s:str p:str i first in
        p __sqs_percent let k in
            k 0 < if s.len p.len == and-if s.ptr p.ptr p.len __sqs_same_low? end ret end
            s.len k < if 0 ret end
            s.ptr p.ptr k __sqs_same_low? not if 0 ret end
            k i!
            p.ptr k 1 + + p.len k 1 + - p!
        end
        begin
            p __sqs_percent let k in
                k 0 < if
                    s.len i - p.len < if 0 ret end
                    s.ptr s.len + p.len - p.ptr p.len __sqs_same_low? ret
                end
                k if
                    p.ptr u8@ __sqs_low first!
                    begin
                        i k + s.len > if 0 ret end
                        s.ptr i + u8@ __sqs_low first == and-if s.ptr i + p.ptr k __sqs_same_low? end if break end
                        1 i+!
                    again
                    k i+!
                end
                p.ptr k 1 + + p.len k 1 + - p!
            end
        again
    end
end

# Whether the text is as the pattern says: LIKE's % and _, or GLOB's *, ? and
# [...]; escape: LIKE's ESCAPE, -1 for none.
[*, s:str, p:str, glob:bool | escape:int] -> [* | bool]
word __sqs_matches?
    0 0 -1 0 0 let s:str p:str glob escape i j star at_ one in
        glob if '?' else '_' end one!
        begin
            0 let good in
                j p.len < if
                    p.ptr j + u8@ dup 128 < if 1 else drop p.ptr j + p.len j - utf8_decode end let c size in
                        c glob if '*' else '%' end == c escape != and if
                            j size + dup j! star!  i at_!
                            1 good!
                        elif i s.len < if
                            s.ptr i + u8@ dup 128 < if 1 else drop s.ptr i + s.len i - utf8_decode end let d wide in
                                c escape == if
                                    j size + p.len < if
                                        p.ptr j + size + p.len j - size - utf8_decode let e more in
                                            e d == e __sqs_low d __sqs_low == or if 1 good! j size + more + j! end
                                        end
                                    end
                                elif glob c '[' == and if
                                    p j 1 + d __sqs_set let k in k 0 >= if 1 good! k j! end end
                                elif c is? [one | d] glob not c __sqs_low d __sqs_low == and or if
                                    1 good! size j+!
                                end
                                good if wide i+! end
                            end
                        end
                    end
                elif i s.len == if 1 ret end
                good not if
                    # one more character for the last star
                    star 0 < at_ s.len >= or if 0 ret end
                    at_ s.ptr at_ + s.len at_ - utf8_decode nip + dup at_! i!
                    star j!
                end
            end
        again
    end
end

# ---------------------------------------------------------------------------
#  Expressions
# ---------------------------------------------------------------------------

# n is a + b, a - b, a * b, a / b or a % b: integers as long as they fit.
[*, op:SqSelectOp, a:SqValue, b:SqValue | n:SqSelectNode] -> [*]
word __sqs_compute
    let op:SqSelectOp a:SqValue b:SqValue n:SqSelectNode in
        a.kind@ SqKind.null == b.kind@ SqKind.null == or if n __sqs_null! ret end
        a.kind@ SqKind.int == if a.v@ SqKind.int else a __sqs_num end
        b.kind@ SqKind.int == if b.v@ SqKind.int else b __sqs_num end let x j y k in
            j SqKind.int == k SqKind.int == and if
                op match
                    [SqSelectOp.add] => x y + dup x bxor over y bxor band 0 < not
                    [SqSelectOp.sub] => x y - x y bxor over x bxor band 0 < not
                    [SqSelectOp.mul] =>
                        x y * let z in
                            z
                            x 0 == if 1
                            elif x -1 == if y 0x8000000000000000 !=
                            elif y 0x8000000000000000 == z y == and if x 1 ==
                            elif x 0x80000000 + y 0x80000000 + bor 0x100000000 u< if 1
                            else z x / y == end
                        end
                    [_] =>
                        y 0 == if n __sqs_null! ret end
                        op SqSelectOp.mod == if y -1 == if 0 else x y % end 1
                        elif y -1 == if x neg x 0x8000000000000000 !=
                        else x y / 1 end
                end
                let z fits in fits if z n __sqs_int! ret end end
            end
            j SqKind.int == if a __sqs_real else x end as float k SqKind.int == if b __sqs_real else y end as float let v:float w:float in
                op match
                    [SqSelectOp.add] => v w f+ n __sqs_real!
                    [SqSelectOp.sub] => v w f- n __sqs_real!
                    [SqSelectOp.mul] => v w f* n __sqs_real!
                    [SqSelectOp.div] => w 0.0 f== if n __sqs_null! else v w f/ n __sqs_real! end
                    [_] =>
                        a __sqs_whole b __sqs_whole let c d in
                            d 0 == if n __sqs_null! elif d -1 == if 0.0 n __sqs_real! else c d % int>float n __sqs_real! end
                        end
                end
            end
        end
    end
end
wrapping

# x with so many decimals; what lies in the middle goes away from zero.
[*, x:float | places:int] -> [* | x:float]
word __sqs_round
    let x:float places in
        x -4503599627370496.0 f< x 4503599627370496.0 f> or if x ret end
        places 0 == if x x 0.0 f< if -0.5 else 0.5 end f+ float>int int>float ret end
        x fabs let y:float in
            y places f>str_f str_copy let near:str in
                # in the middle: one binary digit more than decimals, and the last is a 5
                y 1.0 places 1 + for i in 2.0 f* end f* let z:float in
                    z 9.0e15 f< and-if z ffloor z f== end if
                        y places 1 + f>str_f let long:str in
                            long.ptr long.len + 1 - u8@ '5' == if
                                # its digits without the 5, and one more
                                near str_free
                                long.ptr long.len 1 - str_copy let up:str in
                                    up.len 1 - 1 let i carry in
                                        while i 0 >= carry and do
                                            up.ptr i + u8@ let d in
                                                d '.' != if d '9' == if up.ptr i + '0' u8! else up.ptr i + d 1 + u8! 0 carry! end end
                                            end
                                            -1 i+!
                                        end
                                        up str>float drop as float carry if up.len places - 1 - 1.0 swap for i in 10.0 f* end f+ end y!
                                    end
                                    up str_free
                                end
                                x 0.0 f< if y fneg else y end ret
                            end
                        end
                    end
                end
                near str>float drop as float y!  near str_free
            end
            x 0.0 f< if y fneg else y end
        end
    end
end

# The bytes of the first character, as SQLite steps over it.
[* | s:str] -> [* | n:int]
word __sqs_letter
    let s:str in
        s.ptr u8@ 0xc0 < if 1 ret end
        1 let n in while n s.len < and-if s.ptr n + u8@ 0xc0 band 0x80 == end do 1 n+! end n end
    end
end

[* | s:str] -> [* | n:int]
word __sqs_letters
    1 0 0x8080808080808080 let s:str i n high in
        s.len 0 == if 0 ret end
        # (a letter is a byte that goes on with none, unless one goes on where nothing began: these are
        # counted one by one)
        s.ptr u8@ 0xc0 band 0x80 == if s __sqs_letters_each ret end
        1 n!
        while i 8 + s.len <= do
            s.ptr i + @ let w in
                w high band if
                    w w 1 shl bnot band high band let on in
                        on s.ptr i + 1 - @ bnot band if s __sqs_letters_each ret end
                        on 7 shr 0x0101010101010101 * 56 shr n-!
                    end
                end
            end
            8 i+! 8 n+!
        end
        while i s.len < do
            s.ptr i + u8@ 0xc0 band 0x80 == if s.ptr i + 1 - u8@ 128 < if s __sqs_letters_each ret end else 1 n+! end
            1 i+!
        end
        n
    end
end

[* | s:str] -> [* | n:int]
word __sqs_letters_each
    0 0 let s:str i n in
        while i s.len < do s.ptr i + s.len i - __sqs_letter i+! 1 n+! end
        n
    end
end

# Where n characters end.
[*, s:str | n:int] -> [* | i:int]
word __sqs_after
    0 let s:str n i in
        while i s.len < n 0 > and do s.ptr i + s.len i - __sqs_letter i+! -1 n+! end
        i
    end
end

[*, q:SqSelect | n:SqSelectNode] -> [*]
word __sqs_substr
    let q:SqSelect n:SqSelectNode in
        n.list@ let a:SqSelectNode in
            a.next@ let b:SqSelectNode in
                b.next@ let c:SqSelectNode in
                    b.value.kind@ SqKind.null == c and-if c.value.kind@ SqKind.null == end or a.value.kind@ SqKind.null == or if n __sqs_null! ret end
                    a.value.kind@ SqKind.blob == b.value.addr as SqValue __sqs_small c if c.value.addr as SqValue __sqs_small else 1000000000 end
                    let raw from many in
                        raw if a.value.v@ as ptr a.value.n@ else q a.value.addr as SqValue q n __sqs_sb __sqs_str __sqs_c end let s:str in
                            raw s.len 0 == and if n __sqs_null! ret end
                            raw if s.len elif from 0 < if s __sqs_letters else 0 end many 0 < let len back in
                                back if many neg many! end
                                from 0 < if
                                    len from+!
                                    from 0 < if many from + 0 max many! 0 from! end
                                elif from 0 > if -1 from+!
                                elif many 0 > if -1 many+! end
                                back if
                                    from many - from!
                                    from 0 < if from many+! 0 from! end
                                end
                                many 0 max many!
                                raw if
                                    from len min from!
                                    s.ptr from + many len from - min n __sqs_text!  SqKind.blob n.value.kind!
                                else
                                    s from __sqs_after let i in
                                        s.ptr i + s.len i - let rest:str in rest.ptr rest many __sqs_after n __sqs_text! end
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

# Without the characters of the set at the ends.
[*, s:str, set:str, left:bool | right:bool] -> [* | s:str]
word __sqs_strip
    let s:str set:str left right in
        2 for side in
            side 0 == if left else right end if
                begin
                    0 0 let i cut in
                        while i set.len < do
                            set.ptr i + set.len i - __sqs_letter let k in
                                k s.len <= if
                                    side 0 == if s.ptr else s.ptr s.len + k - end set.ptr i + k memeq if k cut! break end
                                end
                                k i+!
                            end
                        end
                        cut 0 == if break end
                        side 0 == if s.ptr cut + else s.ptr end s.len cut - s!
                    end
                again
            end
        end
        s
    end
end

# A column's value in the row its table is on.
[*, q:SqSelect | n:SqSelectNode] -> [*]
word __sqs_read
    let q:SqSelect n:SqSelectNode in
        q n.source@ __sqs_table let s:SqSelectSource in
            s.none@ if n __sqs_null! ret end
            s.row@ if
                s.row@ SqSelectRow.size + s.slots@ n.col@ 0 < if s.table@ sq_column_count else n.col@ end 8 * + @ SqValue.size * + as SqValue n __sqs_value!
                ret
            end
            n.at@ s.serial@ != if
                s.walk@ let c:SqRows in
                    n.walk@ s.walks@ != if s.walks@ n.walk!  c n.col@ _sq_slot n.slot! end
                    n.slot@ 0 >= if c n.slot@ n.value.addr as SqValue n.glance@ 0 != c.have@ c.total@ < and if n.glance@ 1 == _sq_slot_look else _sq_slot_to end
                    elif n.slot@ -2 == if SqKind.int n.value.kind! c.rowid@ n.value.v! 0 n.value.n! 1
                    else 0 end not if c n.col@ n.value.addr as SqValue _sq_get_to end
                end
                s.serial@ n.at!
            end
        end
    end
end

# (constants and columns are looked at here: the processor guesses each place's
# kind of node better than that of all in __sqs_eval)
[*, q:SqSelect | n:SqSelectNode] -> [* | v:SqValue]
word __sqs_v
    let q:SqSelect n:SqSelectNode in
        n.op@ SqSelectOp.column == if q.out@ not if q n __sqs_read end
        elif n.op@ SqSelectOp.value != if q n __sqs_eval end
        n.value.addr as SqValue
    end
end

# A function of one row; its arguments are computed.
[*, q:SqSelect | n:SqSelectNode] -> [*]
word __sqs_call
    let q:SqSelect n:SqSelectNode in
        n.list@ let a:SqSelectNode in
            a.next@ a.value.addr as SqValue let b:SqSelectNode v:SqValue in
                # those that take a NULL
                n.fn@ match
                    [SqSelectFn.typeof] =>
                        v.kind@ match
                            [SqKind.null] => "null" [SqKind.int] => "integer" [SqKind.real] => "real" [SqKind.text] => "text" [_] => "blob"
                        end n __sqs_text! ret
                    [SqSelectFn.hex] =>
                        q n __sqs_sb let sb in
                            v.kind@ SqKind.text == q.db@ Sqlite.encoding@ 1 > and if q __sqs_utf8 end
                            v.kind@ SqKind.blob == if v.v@ as ptr v.n@ else q v q.t1@ __sqs_str end let s:str in
                                s.len for i in
                                    s.ptr i + u8@ let c in
                                        sb "0123456789ABCDEF" drop c 4 shr + u8@ strbuf_append_char "0123456789ABCDEF" drop c 15 band + u8@ strbuf_append_char drop
                                    end
                                end
                            end
                            sb strbuf_str n __sqs_text!
                        end
                        ret
                    [SqSelectFn.chars] =>
                        q n __sqs_sb let sb in
                            while a do
                                a.value.addr as SqValue __sqs_whole let c in sb c 0x10ffff u> if 0xfffd else c end strbuf_append_utf8 drop end
                                a.next@ a!
                            end
                            sb strbuf_str n __sqs_text! ret
                        end
                    [SqSelectFn.coalesce] =>
                        while a do a.value.kind@ SqKind.null != if a.value.addr as SqValue n __sqs_value! ret end a.next@ a! end
                        n __sqs_null! ret
                    [SqSelectFn.iif] =>
                        v __sqs_truth 1 == if b else b.next@ end SqSelectNode.value.addr as SqValue n __sqs_value! ret
                    [SqSelectFn.nullif] =>
                        q v b.value.addr as SqValue n.by@ __sqs_order if v n __sqs_value! else n __sqs_null! end ret
                    [SqSelectFn.substr] => q n __sqs_substr ret
                    [SqSelectFn.replace] =>
                        # (looking for '' leaves it as it is, whatever it would be replaced by)
                        v.kind@ SqKind.null != b.value.kind@ SqKind.text >= and and-if b.value.n@ 0 == end if
                            q v q n __sqs_sb __sqs_str n __sqs_text! ret
                        end
                    [_] =>
                end
                a let arg:SqSelectNode in while arg do arg.value.kind@ SqKind.null == if n __sqs_null! ret end arg.next@ arg! end end
                n.fn@ match
                    [SqSelectFn.least | SqSelectFn.greatest] =>
                        a b let best:SqSelectNode arg:SqSelectNode in
                            while arg do
                                q best.value.addr as SqValue arg.value.addr as SqValue n.by@ __sqs_order let d in
                                    n.fn@ SqSelectFn.least == if d 0 >= else d 0 < end if arg best! end
                                end
                                arg.next@ arg!
                            end
                            best.value.addr as SqValue n __sqs_value!
                        end
                    [SqSelectFn.abs] =>
                        v.kind@ SqKind.int == if
                            v.v@ 0x8000000000000000 == if "abs: integer overflow" __sqs_wrong end
                            v.v@ dup 0 < if neg end n __sqs_int!
                        else v __sqs_real let x:float in x 0.0 f< if x fneg else x end n __sqs_real! end end
                    [SqSelectFn.sign] =>
                        v.kind@ SqKind.blob == if n __sqs_null! ret end
                        v.kind@ SqKind.text == if
                            v.v@ as ptr v.n@ _sq_number_text nip let size all in size 0 == all not or if n __sqs_null! ret end end
                        end
                        v __sqs_real let x:float in x 0.0 f> if 1 elif x 0.0 f< if -1 else 0 end n __sqs_int! end
                    [SqSelectFn.lower | SqSelectFn.upper] =>
                        q n __sqs_sb let sb in
                            q sb v __sqs_put strbuf_str n.fn@ SqSelectFn.lower == if to_lower! else to_upper! end n __sqs_text!
                        end
                    [SqSelectFn.length] =>
                        v.kind@ SqKind.blob == if v.n@
                        elif q v q.t1@ __sqs_str v.kind@ SqKind.text == if __sqs_c __sqs_letters else nip end n __sqs_int!
                    [SqSelectFn.trim | SqSelectFn.ltrim | SqSelectFn.rtrim] =>
                        q v q n __sqs_sb __sqs_str
                        b if q b.value.addr as SqValue q.t2@ __sqs_str __sqs_c else " " end
                        n.fn@ SqSelectFn.rtrim != n.fn@ SqSelectFn.ltrim != __sqs_strip n __sqs_text!
                    [SqSelectFn.replace] =>
                        b.next@ let c:SqSelectNode in
                            q b.value.addr as SqValue q.t1@ __sqs_str let old:str in
                                old.len 0 == or-if old.ptr u8@ 0 == end if q v q n __sqs_sb __sqs_str n __sqs_text! ret end
                                q c.value.addr as SqValue q.t2@ __sqs_str let new_:str in
                                    q n __sqs_sb let sb in
                                        32 strbuf_new let room_ in
                                            q v room_ __sqs_str 0 let s:str i in
                                                while i s.len < do
                                                    i old.len + s.len <= and-if s.ptr i + old memeq end if sb new_ strbuf_append drop old.len i+!
                                                    else sb s.ptr i + u8@ strbuf_append_char drop 1 i+! end
                                                end
                                            end
                                            room_ strbuf_free
                                        end
                                        sb strbuf_str n __sqs_text!
                                    end
                                end
                            end
                        end
                    [SqSelectFn.instr] =>
                        v.kind@ SqKind.blob == b.value.kind@ SqKind.blob == and let raw in
                            raw if v.v@ as ptr v.n@ b.value.v@ as ptr b.value.n@ else q v q.t1@ __sqs_str q b.value.addr as SqValue q.t2@ __sqs_str end let s:str x:str in
                                x.len 0 == if 1 n __sqs_int! ret end
                                1 let k in
                                    while x.len s.len <= do
                                        s.ptr x memeq if k n __sqs_int! ret end
                                        1 k+!
                                        s.ptr 1 + s.len 1 - s!
                                        raw not if while s.len and-if s.ptr u8@ 0xc0 band 0x80 == end do s.ptr 1 + s.len 1 - s! end end
                                    end
                                    0 n __sqs_int!
                                end
                            end
                        end
                    [SqSelectFn.unicode] =>
                        q v q.t1@ __sqs_str let s:str in
                            s.len if s utf8_decode drop n __sqs_int! else n __sqs_null! end
                        end
                    [SqSelectFn.round] => v __sqs_real b if b.value.addr as SqValue __sqs_small 0 max 30 min else 0 end __sqs_round n __sqs_real!
                    [_] =>
                end
            end
        end
    end
end

# Whether values in this order are as the comparison says.
[*, order:int | op:SqSelectOp] -> [* | bool]
word __sqs_says
    let d op:SqSelectOp in
        op match
            [SqSelectOp.eq | SqSelectOp.is] => d 0 ==
            [SqSelectOp.ne | SqSelectOp.isnot] => d 0 !=
            [SqSelectOp.lt] => d 0 <
            [SqSelectOp.le] => d 0 <=
            [SqSelectOp.gt] => d 0 >
            [_] => d 0 >=
        end
    end
end

# A comparison: 0, 1, or 2 for NULL.
[*, q:SqSelect, a:SqValue, b:SqValue, op:SqSelectOp, as:int | by:int] -> [* | t:int]
word __sqs_is
    let q:SqSelect a:SqValue b:SqValue op:SqSelectOp as_ by in
        a.kind@ b.kind@ let x y in
            x SqKind.null == y SqKind.null == or if op SqSelectOp.is < if 2 else x y != op __sqs_says end ret end
            x y == as_ SqAffinity.text as int != and if
                x SqKind.int == if a.v@ b.v@ > a.v@ b.v@ < - op __sqs_says ret end
                x SqKind.real == if a.v@ as float b.v@ as float f> a.v@ as float b.v@ as float f< - op __sqs_says ret end
            end
        end
        q a b as_ by __sqs_compare op __sqs_says
    end
end

[*, t:int | n:SqSelectNode] -> [*]
word __sqs_flag! let t n:SqSelectNode in t 2 == if n __sqs_null! else t n.no@ if not end n __sqs_int! end end end

[*, q:SqSelect | n:SqSelectNode] -> [*]
word __sqs_cast
    let q:SqSelect n:SqSelectNode in
        n.a@ SqSelectNode.value.addr as SqValue let v:SqValue in
            v n __sqs_value!
            v.kind@ SqKind.null == if ret end
            n.affinity@ match
                [SqAffinity.blob] =>
                    v.kind@ SqKind.blob != if q __sqs_utf8 q v q n __sqs_sb __sqs_str n __sqs_text! SqKind.blob n.value.kind! end
                [SqAffinity.text] => v.kind@ SqKind.text != if q v q n __sqs_sb __sqs_str n __sqs_text! end
                [SqAffinity.integer] => v.kind@ SqKind.blob == if q __sqs_utf8 end v __sqs_whole n __sqs_int!
                [SqAffinity.real] => v.kind@ SqKind.blob == if q __sqs_utf8 end v __sqs_real n __sqs_real!
                [_] =>
                    v.kind@ SqKind.blob == if q __sqs_utf8 end
                    v.kind@ is? [SqKind.text | SqKind.blob] if
                        v __sqs_num let x k in
                            k SqKind.int == if x n __sqs_int!
                            else
                                x as float __sqs_cut let i in i int>float x as float f== if i n __sqs_int! else x as float n __sqs_real! end end
                            end
                        end
                    end
            end
        end
    end
end

[*, q:SqSelect | n:SqSelectNode] -> [* | t:int]
word __sqs_like
    let q:SqSelect n:SqSelectNode in
        q n.a@ __sqs_v q n.b@ __sqs_v let a:SqValue b:SqValue in
            # (as SQLite when it is built as it advises: a blob is like nothing)
            a.kind@ SqKind.blob == b.kind@ SqKind.blob == or if 0 ret end
            -1 let escape in
                n.c@ if
                    q n.c@ __sqs_v let c:SqValue in
                        c.kind@ SqKind.null == if 2 ret end
                        q c q.t1@ __sqs_str let s:str in
                            s.len and-if s __sqs_letters 1 == end not if "ESCAPE takes one character" __sqs_wrong end
                            s utf8_decode drop escape!
                        end
                    end
                end
                a.kind@ SqKind.null == b.kind@ SqKind.null == or if 2 ret end
                q a q.t1@ __sqs_str __sqs_c
                n.plain@ if b.v@ as ptr b.n@ else q b q.t2@ __sqs_str __sqs_c end let s:str p:str in
                    n.plain@ if 1 elif n.op@ SqSelectOp.like == escape 0 < and if p __sqs_plain? else 0 end and-if
                        # (known for the next row when the pattern is a text in the statement)
                        n.b@ SqSelectNode.op@ SqSelectOp.value == b.kind@ SqKind.text == and p.len b.n@ == and n.plain!
                        1
                    end if s p __sqs_like_plain?
                    else s p n.op@ SqSelectOp.glob == escape __sqs_matches? end
                end
            end
        end
    end
end

# Computes n.value for the rows the tables are on.
[*, q:SqSelect | n:SqSelectNode] -> [*]
word __sqs_eval
    let q:SqSelect n:SqSelectNode in
        n.op@ let op:SqSelectOp in
            op SqSelectOp.value == if ret end
            op SqSelectOp.outer == if ret end
            op is? [SqSelectOp.column | SqSelectOp.sums] if q.out@ if ret end q n __sqs_read ret end
            op SqSelectOp.eq >= op SqSelectOp.isnot <= and if
                q n.a@ __sqs_v q n.b@ __sqs_v let a:SqValue b:SqValue in
                    a.kind@ SqKind.int == b.kind@ SqKind.int == and n.as@ SqAffinity.text as int != and if a.v@ b.v@ > a.v@ b.v@ < - op __sqs_says
                    else q a b op n.as@ n.by@ __sqs_is end
                    n __sqs_flag!
                end
                ret
            end
            op SqSelectOp.add >= op SqSelectOp.mod <= and if op q n.a@ __sqs_v q n.b@ __sqs_v n __sqs_compute ret end
            op match
                [SqSelectOp.and | SqSelectOp.or] =>
                    q n.a@ __sqs_v __sqs_truth op SqSelectOp.or == let t end_ in
                        t end_ != if
                            q n.b@ __sqs_v __sqs_truth let u in
                                u end_ == if end_ t! elif u 2 == if 2 t! end
                            end
                        end
                        t n __sqs_flag!
                    end
                [SqSelectOp.not] => q n.a@ __sqs_v __sqs_truth let t in t 2 == if 2 else t not end n __sqs_flag! end
                [SqSelectOp.between] =>
                    q n.a@ __sqs_v let a:SqValue in
                        q a q n.b@ __sqs_v SqSelectOp.ge n.as@ n.by@ __sqs_is
                        q a q n.c@ __sqs_v SqSelectOp.le n.as_too@ n.by_too@ __sqs_is
                        let t u in t 0 == u 0 == or if 0 elif t 2 == u 2 == or if 2 else 1 end n __sqs_flag! end
                    end
                [SqSelectOp.among] =>
                    n.inner@ if q n __sqs_in n __sqs_flag! ret end
                    n.count@ 0 == if 0 n __sqs_flag! ret end
                    n.count@ 3 >= and-if n.listed@ _SQS_LISTED < if q n __sqs_list_in end n.listed@ _SQS_LISTED == end if q n __sqs_listed? n __sqs_flag! ret end
                    q n.a@ __sqs_v 0 n.list@ let a:SqValue t arg:SqSelectNode in
                        while arg do
                            q a q arg __sqs_v SqSelectOp.eq n.as@ n.by@ __sqs_is let u in u 1 == if 1 t! break end u 2 == if 2 t! end end
                            arg.next@ arg!
                        end
                        t n __sqs_flag!
                    end
                [SqSelectOp.like | SqSelectOp.glob] => q n __sqs_like n __sqs_flag!
                [SqSelectOp.truth] => q n.a@ __sqs_v __sqs_truth n.b@ SqSelectNode.value.v@ == n __sqs_flag!
                [SqSelectOp.choice] =>
                    n.list@ let w:SqSelectNode in
                        while w do
                            q w __sqs_v __sqs_truth 1 == if q w.next@ __sqs_v n __sqs_value! ret end
                            w.next@ SqSelectNode.next@ w!
                        end
                    end
                    n.c@ if q n.c@ __sqs_v n __sqs_value! else n __sqs_null! end
                [SqSelectOp.collate | SqSelectOp.pos] => q n.a@ __sqs_v n __sqs_value!
                [SqSelectOp.cast] => q n.a@ __sqs_eval q n __sqs_cast
                [SqSelectOp.neg] =>
                    q n.a@ __sqs_v let a:SqValue in
                        # (-0.0 in the statement is that, not 0 - 0.0)
                        a.kind@ SqKind.real == n.a@ SqSelectNode.op@ SqSelectOp.value == and n.a@ SqSelectNode.asked@ 0 == and if a.v@ as float fneg n __sqs_real! ret end
                        SqKind.int q.z.kind! 0 q.z.v!
                        SqSelectOp.sub q.z.addr as SqValue a n __sqs_compute
                    end
                [SqSelectOp.bitnot] => q n.a@ __sqs_v let a:SqValue in a.kind@ SqKind.null == if n __sqs_null! else a __sqs_whole -1 bxor n __sqs_int! end end
                [SqSelectOp.concat] =>
                    q n.a@ __sqs_v q n.b@ __sqs_v let a:SqValue b:SqValue in
                        a.kind@ SqKind.null == b.kind@ SqKind.null == or if n __sqs_null! ret end
                        q q q n __sqs_sb a __sqs_put b __sqs_put strbuf_str n __sqs_text!
                    end
                [SqSelectOp.bitand | SqSelectOp.bitor | SqSelectOp.shl | SqSelectOp.shr] =>
                    q n.a@ __sqs_v q n.b@ __sqs_v let a:SqValue b:SqValue in
                        a.kind@ SqKind.null == b.kind@ SqKind.null == or if n __sqs_null! ret end
                        a __sqs_whole b __sqs_whole let x y in
                            op SqSelectOp.bitand == if x y band
                            elif op SqSelectOp.bitor == if x y bor
                            else
                                op SqSelectOp.shl == let left in
                                    y 0 < if left not left!  y -64 > if y neg else 64 end y! end
                                    y 64 >= if left x 0 >= or if 0 else -1 end
                                    elif left if x y __sqs_shl else x y sar end
                                end
                            end
                            n __sqs_int!
                        end
                    end
                [SqSelectOp.call] =>
                    n.list@ let arg:SqSelectNode in while arg do q arg __sqs_eval arg.next@ arg! end end
                    q n __sqs_call
                [SqSelectOp.inner] =>
                    q n __sqs_answered let i:SqSelect in
                        n.exists@ if i.rows@ da_len 0 != n __sqs_int!
                        elif i.rows@ da_len if i.rows@ 0 da_get __sqs_cells as SqValue n __sqs_value!
                        else n __sqs_null! end
                    end
                [_] =>
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Rows in the memory
# ---------------------------------------------------------------------------

[* | row:SqSelectRow] -> [* | cells:ptr]
word __sqs_cells SqSelectRow.size + as ptr end

[*, cells:ptr | i:int] -> [* | v:SqValue]
word __sqs_cell SqValue.size * + as SqValue end

[*, q:SqSelect, arena:ptr | size:int] -> [* | addr:ptr]
word __sqs_room
    let q:SqSelect arena size in
        size q.used+!
        q.used@ SQ_SELECT_ROOM > if "the answer needs more than 2 GiB of memory: a WHERE or a LIMIT makes it smaller" __sqs_wrong end
        arena size arena_alloc let p in p 0 == if "out of memory" __sqs_wrong end p end
    end
end

# A copy of the values, as a row.
[*, q:SqSelect, arena:ptr, cells:ptr | n:int] -> [* | row:SqSelectRow]
word __sqs_keep
    0 let q:SqSelect arena cells n bytes in
        n for i in cells i __sqs_cell let v:SqValue in v.kind@ SqKind.text >= if v.n@ bytes+! end end end
        q arena SqSelectRow.size n SqValue.size * + bytes + 7 + -8 band __sqs_room as SqSelectRow let row:SqSelectRow in
            row SqSelectRow.size memzero
            row __sqs_cells n SqValue.size * + let to in
                n for i in
                    cells i __sqs_cell row __sqs_cells i __sqs_cell let v:SqValue w:SqValue in
                        v w __sqs_copy
                        v.kind@ SqKind.text >= if to v.v@ as ptr v.n@ memcpy 2drop to w.v! v.n@ to+! end
                    end
                end
            end
            row
        end
    end
end

# (twice: a small number is a double whose low bits are all 0)
[*, h:int | int] -> [* | h:int]
word __sqs_mix
    bxor 0x9e3779b97f4a7c15 * dup 32 shr bxor
    0xd6e8feb86659fd93 * dup 32 shr bxor
end
wrapping

# The same for values that are equal.
[*, h:int, v:SqValue | how:int] -> [* | h:int]
word __sqs_hash
    let h v:SqValue how in
        v.kind@ match
            [SqKind.null] => h 1 __sqs_mix
            [SqKind.int] => h v.v@ int>float as int __sqs_mix
            [SqKind.real] => h v.v@ as float 0.0 f== if 0 else v.v@ end __sqs_mix
            [_] =>
                v.v@ as ptr v.n@ v.kind@ SqKind.blob == if SqCollation.binary how! end let s:str in
                    how SqCollation.rtrim == if while s.len and-if s.ptr s.len + 1 - u8@ ' ' == end do s.ptr s.len 1 - s! end end
                    h s.len __sqs_mix h!
                    # (NOCASE looks no further than a NUL)
                    how SqCollation.nocase == if s __sqs_c s! end
                    s.len 8 / let words_ in
                        how SqCollation.nocase == if 0 words_! end
                        words_ for i in h s.ptr i 8 * + @ __sqs_mix h! end
                        words_ 8 * s.len range i in h s.ptr i + u8@ how SqCollation.nocase == if __sqs_low end __sqs_mix h! end
                    end
                end
                h
        end
    end
end

[*, q:SqSelect | keys:int] -> [* | t:SqSelectTable]
word __sqs_table_new
    let q:SqSelect keys in
        q.arena@ SqSelectTable.size arena_zalloc as SqSelectTable let t:SqSelectTable in
            keys t.keys!  q.arena@ keys 1 + 8 * arena_zalloc t.how!
            256 t.room!  4096 halloc t.slots!  t.slots@ 4096 memzero
            t
        end
    end
end

[*, t:SqSelectTable | cells:ptr] -> [* | h:int]
word __sqs_table_hash
    17 let t:SqSelectTable cells h in
        t.keys@ for i in h cells i __sqs_cell t.how@ i 8 * + @ __sqs_hash h! end
        h
    end
end

[*, t:SqSelectTable, cells:ptr | row:SqSelectRow] -> [* | bool]
word __sqs_same_keys?
    let t:SqSelectTable cells row:SqSelectRow in
        t.keys@ for k in
            cells k __sqs_cell row __sqs_cells k __sqs_cell let v:SqValue w:SqValue in
                v.kind@ SqKind.int == w.kind@ SqKind.int == and if v.v@ w.v@ != else v w t.how@ k 8 * + @ _sq_order end if 0 ret end
            end
        end
        1
    end
end

# The row with these keys, 0: none.
[*, t:SqSelectTable, cells:ptr | h:int] -> [* | row:SqSelectRow]
word __sqs_table_find
    let t:SqSelectTable cells h in
        h t.room@ 1 - band let i in
            begin
                t.slots@ i 16 * + let at in
                    at 8 + @ as SqSelectRow let row:SqSelectRow in
                        row 0 == if row ret end
                        at @ h == if t cells row __sqs_same_keys? if row ret end end
                    end
                end
                i 1 + t.room@ 1 - band i!
            again
        end
    end
end

[*, slots:ptr, room:int | row:SqSelectRow] -> [*]
word __sqs_table_put
    let slots room row:SqSelectRow in
        row.hash@ room 1 - band let i in
            while slots i 16 * + 8 + @ do i 1 + room 1 - band i! end
            slots i 16 * + let at in at row.hash@ ! at 8 + row ! end
        end
    end
end

# Adds a row whose keys are not there yet.
[*, t:SqSelectTable, row:SqSelectRow | h:int] -> [*]
word __sqs_table_add
    let t:SqSelectTable row:SqSelectRow h in
        h row.hash!
        1 t.count+!
        t.count@ 3 * t.room@ 2 * > if
            t.room@ 2 * let room in
                room 16 * halloc let slots in
                    slots room 16 * memzero
                    t.room@ for i in
                        t.slots@ i 16 * + let from in
                            from 8 + @ if
                                from @ room 1 - band let k in
                                    while slots k 16 * + 8 + @ do k 1 + room 1 - band k! end
                                    slots k 16 * + let at in at from @ ! at 8 + from 8 + @ ! end
                                end
                            end
                        end
                    end
                    t.slots@ hfree  slots t.slots!  room t.room!
                end
            end
        end
        t.slots@ t.room@ row __sqs_table_put
    end
end

# Adds an integer or a double to the group's, in a table of nothing else (its
# slots: the number, and the group with what kind of number it is).
[*, t:SqSelectTable, group:int | v:SqValue] -> [* | new:bool]
word __sqs_number_new?
    let t:SqSelectTable group v:SqValue in
        v.v@ group 4 * 1 + let x tag in
            v.kind@ SqKind.real == if
                # (a whole one is the same as the integer)
                x as float -9223372036854775808.0 f>= x as float 9223372036854775808.0 f< and and-if x as float float>int int>float x as float f== end if x as float float>int x!
                else 2 tag+! end
            end
            17 x __sqs_mix tag bxor t.room@ 1 - band let i in
                begin
                    t.slots@ i 16 * + let at in
                        at 8 + @ let had in
                            had 0 == if at x ! at 8 + tag ! break end
                            had tag == if at @ x == if 0 ret end end
                        end
                    end
                    i 1 + t.room@ 1 - band i!
                again
            end
        end
        1 t.count+!
        t.count@ 3 * t.room@ 2 * > if
            t.room@ 2 * let room in
                room 16 * halloc let slots in
                    slots room 16 * memzero
                    t.room@ for i in
                        t.slots@ i 16 * + let from in
                            from 8 + @ let tag in
                                tag if
                                    17 from @ __sqs_mix tag bxor room 1 - band let k in
                                        while slots k 16 * + 8 + @ do k 1 + room 1 - band k! end
                                        slots k 16 * + let at in at from @ ! at 8 + tag ! end
                                    end
                                end
                            end
                        end
                    end
                    t.slots@ hfree  slots t.slots!  room t.room!
                end
            end
        end
        1
    end
end

[* | t:SqSelectTable] -> [*]
word __sqs_table_free let t:SqSelectTable in t if t.slots@ if t.slots@ hfree 0 t.slots! end end end end

# ---------------------------------------------------------------------------
#  Sorting
# ---------------------------------------------------------------------------

const _SQS_FEW 200              # fewer rows than these are merged, not sorted by digits
const _SQS_DIGITS 16384         # the bytes of SqSelectSort.counts

# A part of the rows is to be sorted.  (off: -1 when its keys say no more)
[*, s:SqSelectSort, start:int, size:int, term:int | off:int] -> [*]
word __sqs_sort_add
    let s:SqSelectSort start size term off in s.runs@ start da_push size da_push term da_push off da_push s.runs! end
end

# To sort the rows (a da) by the terms.
[*, items:ptr, terms:ptr | count:int] -> [* | s:SqSelectSort]
word __sqs_sort
    let items terms count in
        SqSelectSort.size halloc as SqSelectSort let s:SqSelectSort in
            s SqSelectSort.size memzero
            items s.items!  items da_len s.n!  terms s.terms!  count s.count!
            s.n@ 16 * 16 + blk_alloc s.from!  s.n@ 16 * 16 + blk_alloc s.to!
            s.n@ for i in items i da_get s.from@ i 16 * + 8 + swap ! end
            16 da_new s.runs!
            s.n@ 1 > if s 0 s.n@ 0 0 __sqs_sort_add end
            s
        end
    end
end

[* | s:SqSelectSort] -> [*]
word __sqs_sort_free
    let s:SqSelectSort in
        s if
            s.from@ s.n@ 16 * 16 + blk_free  s.to@ s.n@ 16 * 16 + blk_free
            s.counts@ if s.counts@ _SQS_DIGITS blk_free end
            s.runs@ da_free  s hfree
        end
    end
end

# 62 bits in the order of the numbers.  The lowest says whether another number
# can have the same: it is the opposite of the highest when none has.
[*, float | exact:bool] -> [* | key:int]
word __sqs_number_key
    let x:float exact in
        x 0.0 f== if 0 else x as int end let b in
            b 0 < if b bnot else b 0x8000000000000000 bor end let m in
                m 3 shr 1 shl
                b 0 < if exact m 7 band 7 == and else exact m 7 band 0 == and not end bor
            end
        end
    end
end

# 62 bits in the order of the texts: seven bytes, and how many there are, 8:
# more.  (known 0: nothing is known of the order)
[*, s:str, how:int | known:bool] -> [* | key:int]
word __sqs_text_key
    0 0 let s:str how known key i in
        known not if 8 ret end
        how SqCollation.rtrim as int == if while s.len and-if s.ptr s.len + 1 - u8@ ' ' == end do s.ptr s.len 1 - s! end end
        s.len 8 >= how SqCollation.nocase as int != and if s.ptr be64@ 8 shr 6 shl 8 bor ret end
        s.len 7 min let n in
            while i n < do
                s.ptr i + u8@ let b in
                    how SqCollation.nocase as int == if b 0 == if break end b __sqs_low b! end
                    b 48 i 8 * - shl key bor key!
                end
                1 i+!
            end
        end
        key 6 shl s.len 8 min bor
    end
end

# Rows whose keys differ (without a sign) are in the order of their keys.
[*, q:SqSelect, t:SqSelectTerm | v:SqValue] -> [* | key:int]
word __sqs_sort_key
    let q:SqSelect t:SqSelectTerm v:SqValue in
        v.kind@ SqKind.null == if t.last@ if -1 else 0 end ret end
        v.kind@ match
            [SqKind.int] => v.v@ int>float v.v@ 9007199254740992 + 18014398509481984 u<= __sqs_number_key 1 62 shl bor
            [SqKind.real] => v.v@ as float dup as float fabs 9007199254740992.0 f<= __sqs_number_key 1 62 shl bor
            [SqKind.text] =>
                v.v@ as ptr v.n@ t.how@ q.db@ Sqlite.encoding@ 1 <= t.how@ SqCollation.binary as int != or __sqs_text_key 2 62 shl bor
            [_] => v.v@ as ptr v.n@ SqCollation.binary as int 1 __sqs_text_key 3 62 shl bor
        end
        t.desc@ if bnot end
    end
end wrapping

# Whether values with this key are equal.
[*, key:int | desc:int] -> [* | bool]
word __sqs_key_whole?
    let key desc in
        key 1 + 1 u<= if 1 ret end
        desc if key bnot key! end
        key 62 shr 1 == if key 61 shr key bxor 1 band else key 63 band 8 < end
    end
end wrapping

# Two rows by the terms from number `from` on.
[*, q:SqSelect, terms:ptr, count:int, from:int, c:ptr | d:ptr] -> [* | order:int]
word __sqs_cells_order
    let q:SqSelect terms count from c d in
        while from count < do
            terms from SqSelectTerm.size * + as SqSelectTerm let t:SqSelectTerm in
                c t.cell@ __sqs_cell d t.cell@ __sqs_cell let v:SqValue w:SqValue in
                    v.kind@ SqKind.null == w.kind@ SqKind.null == let j k in
                        j k or if
                            j k != if j t.last@ != if -1 else 1 end ret end
                        else
                            q v w t.how@ __sqs_order let o in o if t.desc@ if o neg else o end ret end end
                        end
                    end
                end
            end
            1 from+!
        end
        0
    end
end

# Two rows with their keys.
[*, q:SqSelect, s:SqSelectSort, a:ptr | b:ptr] -> [* | order:int]
word __sqs_before
    let q:SqSelect s:SqSelectSort a b in
        a @ b @ let x y in
            x y != if x y u< if -1 else 1 end ret end
            q s.terms@ s.count@ s.term@ x s.terms@ s.term@ SqSelectTerm.size * + as SqSelectTerm SqSelectTerm.desc@ __sqs_key_whole? +
            a 8 + @ as SqSelectRow __sqs_cells b 8 + @ as SqSelectRow __sqs_cells __sqs_cells_order
        end
    end
end

[* | until:int] -> [* | bool]
word __sqs_late? let until in until SQ_SELECT_ALL != and-if monotonic_ns until >= end end end

# The same for what comes after the first bytes of a text, which are equal.
[*, q:SqSelect, t:SqSelectTerm, v:SqValue | off:int] -> [* | key:int]
word __sqs_sort_key_on
    let q:SqSelect t:SqSelectTerm v:SqValue off in
        v.v@ as ptr v.n@ v.kind@ SqKind.text == if t.how@ else SqCollation.binary as int end let s:str how in
            how SqCollation.rtrim as int == if while s.len and-if s.ptr s.len + 1 - u8@ ' ' == end do s.ptr s.len 1 - s! end end
            s.ptr off + s.len off - how 1 __sqs_text_key v.kind@ SqKind.text == if 2 else 3 end 62 shl bor
        end
        t.desc@ if bnot end
    end
end wrapping

# The value of the row that the part is sorted by.
[*, s:SqSelectSort | at:ptr] -> [* | v:SqValue]
word __sqs_sort_value
    let s:SqSelectSort at_ in
        at_ 8 + @ as SqSelectRow __sqs_cells s.terms@ s.term@ SqSelectTerm.size * + as SqSelectTerm SqSelectTerm.cell@ __sqs_cell
    end
end

# Where the part is, and where it is put next.
[* | s:SqSelectSort] -> [*, from:ptr | to:ptr]
word __sqs_sort_sides
    let s:SqSelectSort in
        s.from@ s.start@ 16 * + s.to@ s.start@ 16 * + s.flip@ if swap end
    end
end

# The part is back in its place.
[* | s:SqSelectSort] -> [*]
word __sqs_sort_home
    let s:SqSelectSort in
        s.flip@ if s __sqs_sort_sides swap s.size@ 16 * memcpy 2drop 0 s.flip! end
    end
end

# The part's keys, and how often they have each digit: 0 when the time is over.
[*, q:SqSelect, s:SqSelectSort | until:int] -> [* | done:bool]
word __sqs_sort_keys
    let q:SqSelect s:SqSelectSort until in
        s.terms@ s.term@ SqSelectTerm.size * + as SqSelectTerm s.from@ s.start@ 16 * + s.counts@ s.size@ _SQS_FEW >= s.made@ s.off@
        let t:SqSelectTerm base counts many i off in
            while i s.size@ < do
                base i 16 * + let at_ in
                    s at_ __sqs_sort_value let v:SqValue in off if q t v off __sqs_sort_key_on else q t v __sqs_sort_key end end
                    let key in
                        at_ key !
                        many if
                            counts key
                            8 for
                                let to x in to x 255 band 8 * + let c in c c @ 1 + ! end to 2048 + x 8 shr end
                            end
                            2drop
                        end
                    end
                end
                1 i+!
                i 1023 band 0 == if until __sqs_late? if i s.made! 0 ret end end
            end
        end
        1
    end
end

# The part in the order of its keys, equal ones as they were, by one digit after
# the other from the last on: 0 when the time is over.
[*, s:SqSelectSort | until:int] -> [* | done:bool]
word __sqs_sort_digits
    let s:SqSelectSort until in
        while s.digit@ 8 < do
            s __sqs_sort_sides s.counts@ s.digit@ 2048 * + s.digit@ 8 * s.size@ 16 * let from to counts shift size in
                # (all have the same one: nothing moves)
                counts from @ shift shr 255 band 8 * + @ s.size@ != if
                    0 256 for i in counts i 8 * + let at_ in at_ @ over at_ swap ! + end end drop
                    0 let i in
                        while i size < do
                            from i + let a in
                                a @ let key in
                                    counts key shift shr 255 band 8 * + let at_ in
                                        at_ @ let k in
                                            to k 16 * + let b in b key ! b 8 + a 8 + @ ! end
                                            at_ k 1 + !
                                        end
                                    end
                                end
                            end
                            16 i+!
                        end
                    end
                    s.flip@ not s.flip!
                end
            end
            1 s.digit+!
            until __sqs_late? if 0 ret end
        end
        s __sqs_sort_home
        1
    end
end

# How many bytes, from off on, all texts of the part have in common.
[*, s:SqSelectSort | off:int] -> [* | n:int]
word __sqs_sort_common
    let s:SqSelectSort off in
        s.from@ s.start@ 16 * + let base in
            s base __sqs_sort_value let first:SqValue in
                first.v@ as ptr off + first.n@ off - let p same in
                    1 s.size@ range i in
                        s base i 16 * + __sqs_sort_value let v:SqValue in
                            v.v@ as ptr off + same v.n@ off - min 0 let r n k in
                                while k 8 + n <= and-if p k + @ r k + @ == end do 8 k+! end
                                while k n < and-if p k + u8@ r k + u8@ == end do 1 k+! end
                                k same!
                            end
                        end
                    end
                    same
                end
            end
        end
    end
end

# Rows of the part with the same key are to be sorted by what comes after it: 0
# when the time is over.
[*, q:SqSelect, s:SqSelectSort | until:int] -> [* | done:bool]
word __sqs_sort_split
    0 let q:SqSelect s:SqSelectSort until steps in
        s.terms@ s.term@ SqSelectTerm.size * + as SqSelectTerm s.from@ s.start@ 16 * + s.made@ let t:SqSelectTerm base i in
            while i s.size@ < do
                base i 16 * + @ i 1 + let key j in
                    while j s.size@ < and-if base j 16 * + @ key == end do 1 j+! end
                    j i - let n in
                        n 1 == if
                        elif key t.desc@ __sqs_key_whole? if s.term@ 1 + s.count@ < if s s.start@ i + n s.term@ 1 + 0 __sqs_sort_add end
                        else
                            t.desc@ if key bnot key! end
                            # (the order of texts that are not UTF-8 says nothing, NOCASE none after a NUL)
                            key 62 shr 1 > n _SQS_FEW >= and
                            and-if key 62 shr 3 == q.db@ Sqlite.encoding@ 1 <= or t.how@ SqCollation.binary as int != or end
                            and-if t.how@ SqCollation.nocase as int != or-if key 6 shr let x in 1 7 for k in x k 8 * shr 255 band 0 != and end end end end if
                                s.off@ 7 + let off in
                                    n s.size@ == key 62 shr 3 == t.how@ SqCollation.binary as int == or and if off s off __sqs_sort_common + off! end
                                    s s.start@ i + n s.term@ off __sqs_sort_add
                                end
                            else s s.start@ i + n s.term@ -1 __sqs_sort_add end
                        end
                    end
                    j i!
                end
                1 steps+!
                steps 255 band 0 == if until __sqs_late? if i s.made! 0 ret end end
            end
        end
        1
    end
end

# A few rows: each goes before the ones it should be before.
[*, q:SqSelect | s:SqSelectSort] -> [*]
word __sqs_sort_few
    dup __sqs_sort_sides let q:SqSelect s:SqSelectSort from one in
        1 s.size@ range i in
            i 16 * let at_ in
                q s from at_ + 16 - from at_ + __sqs_before 0 > if
                    one from at_ + 16 memcpy 2drop
                    begin
                        from at_ + dup 16 - 16 memcpy 2drop
                        -16 at_+!
                        at_ and-if q s from at_ + 16 - one __sqs_before 0 > end not if break end
                    again
                    from at_ + one 16 memcpy 2drop
                end
            end
        end
    end
end

# Merges the part's rows until the time; equal rows stay in their order.
[*, q:SqSelect, s:SqSelectSort | until:int] -> [* | done:bool]
word __sqs_sort_merge
    0 let q:SqSelect s:SqSelectSort until steps in s.size@ let n in
        n 16 <= if q s __sqs_sort_few 1 ret end
        while s.width@ n < do
            s __sqs_sort_sides let from to in
                s.lo@ s.width@ + n min s.lo@ s.width@ 2 * + n min let mid end_ in
                    s.k@ s.lo@ == if
                        mid end_ >= or-if q s from mid 16 * + 16 - from mid 16 * + __sqs_before 0 <= end if
                            # (they are in order already)
                            to s.lo@ 16 * + from s.lo@ 16 * + end_ s.lo@ - 16 * memcpy 2drop
                            end_ s.k!
                        end
                    end
                    s.i@ s.j@ s.k@ let i j k in
                        while k end_ < do
                            i mid >= if 0
                            elif j end_ >= if 1
                            else
                                from i 16 * + from j 16 * + let a b in
                                    a @ b @ let x y in x y != if x y u< else q s a b __sqs_before 0 <= end end
                                end
                            end
                            if from i 16 * + 1 i+! else from j 16 * + 1 j+! end
                            to k 16 * + let a b in b a @ ! b 8 + a 8 + @ ! end
                            1 k+!
                            1 steps+!
                            steps 1023 band 0 == if until __sqs_late? if i s.i! j s.j! k s.k! 0 ret end end
                        end
                    end
                    end_ s.lo!
                end
            end
            s.lo@ n >= if
                s.flip@ not s.flip!
                0 s.lo!  s.width@ 2 * s.width!
            end
            s.lo@ dup s.i! dup s.k! s.width@ + n min s.j!
        end
        s __sqs_sort_home
        1
    end end
end

# Sorts until the time.  The rows are put in the order of the first term's keys;
# those with the same key are parts that are sorted by what follows.
[*, q:SqSelect, s:SqSelectSort | until:int] -> [* | done:bool]
word __sqs_sort_step
    let q:SqSelect s:SqSelectSort until in
        begin
            s.stage@ match
                [SqSelectStage.next] =>
                    s.runs@ da_len 4 - let at_ in
                        at_ 0 < if
                            s.items@ da_data s.from@ let items from in s.n@ for i in items i 8 * + from i 16 * + 8 + @ ! end end
                            1 ret
                        end
                        s.runs@ at_ da_get s.start!  s.runs@ at_ 1 + da_get s.size!  s.runs@ at_ 2 + da_get s.term!  s.runs@ at_ 3 + da_get s.off!
                        s.runs@ at_ da_truncate drop
                    end
                    0 s.made!  0 s.digit!
                    1 s.width!  0 s.lo!  0 s.i!  1 s.j!  0 s.k!
                    s.off@ 0 < if SqSelectStage.merge
                    else
                        s.size@ _SQS_FEW >= if
                            s.counts@ 0 == if _SQS_DIGITS blk_alloc s.counts! end
                            s.counts@ _SQS_DIGITS memzero
                        end
                        SqSelectStage.keys
                    end s.stage!
                [SqSelectStage.keys] =>
                    q s until __sqs_sort_keys not if 0 ret end
                    s.size@ _SQS_FEW >= if SqSelectStage.digits else SqSelectStage.merge end s.stage!
                [SqSelectStage.digits] => s until __sqs_sort_digits not if 0 ret end 0 s.made! SqSelectStage.split s.stage!
                [SqSelectStage.split] => q s until __sqs_sort_split not if 0 ret end SqSelectStage.next s.stage!
                [_] => q s until __sqs_sort_merge not if 0 ret end SqSelectStage.next s.stage!
            end
        again
    end
end

# ---------------------------------------------------------------------------
#  Groups
# ---------------------------------------------------------------------------

[*, row:SqSelectRow | i:int] -> [* | s:SqSelectSum]
word __sqs_sum_at let row:SqSelectRow i in row.sums@ i SqSelectSum.size * + as SqSelectSum end end

# Adds a double, and keeps what the rounding took from it (Neumaier).
[*, s:SqSelectSum | float] -> [*]
word __sqs_sum_real
    let s:SqSelectSum x:float in
        s.real@ as float s.error@ as float let sum:float err:float in
            sum x f+ let t:float in
                sum fabs x fabs f> if sum t f- x f+ else x t f- sum f+ end err f+ s.error!
                t s.real!
            end
        end
    end
end

# Adds an integer to a sum that is a double.
[*, s:SqSelectSum | n:int] -> [*]
word __sqs_sum_whole
    let s:SqSelectSum n in
        n -4503599627370496 <= n 4503599627370496 >= or if
            n 16384 % let low in s n low - int>float __sqs_sum_real s low int>float __sqs_sum_real end
        else s n int>float __sqs_sum_real end
    end
end

# From now on the sum is a double.
[* | s:SqSelectSum] -> [*]
word __sqs_sum_rough
    let s:SqSelectSum in
        1 s.rough!
        s.whole@ let n in
            n -4503599627370496 <= n 4503599627370496 >= or if
                n 16384 % let low in n low - int>float s.real! low int>float s.error! end
            else n int>float s.real! 0 s.error! end
        end
    end
end

# The value is the least or greatest so far.
[*, q:SqSelect, s:SqSelectSum | v:SqValue] -> [*]
word __sqs_sum_keep
    let q:SqSelect s:SqSelectSum v:SqValue in
        v.kind@ SqKind.text >= if
            v.n@ s.room@ > if
                v.n@ s.room@ 2 * max 16 max s.room!
                q q.keep@ s.room@ __sqs_room s.value.v!
            end
            s.value.v@ as ptr v.v@ as ptr v.n@ memcpy 2drop  v.n@ s.value.n!  v.kind@ s.value.kind!
        else v s.value.addr as SqValue __sqs_copy 0 s.room! end
    end
end

[*, q:SqSelect, s:SqSelectSum | text:str] -> [*]
word __sqs_sum_append
    let q:SqSelect s:SqSelectSum text:str in
        s.value.n@ text.len + s.room@ > if
            s.value.n@ text.len + 2 * 32 max s.room!
            q q.keep@ s.room@ __sqs_room let to in
                to s.value.v@ as ptr s.value.n@ memcpy 2drop to s.value.v!
            end
        end
        s.value.v@ as ptr s.value.n@ + text memcpy 2drop  text.len s.value.n+!
        SqKind.text s.value.kind!
    end
end

# The row for the group's sum, one with an argument: 1 when it is the one that
# gives the group's columns.
[*, q:SqSelect, row:SqSelectRow | n:SqSelectNode] -> [* | first:bool]
word __sqs_sum_step
    let q:SqSelect row:SqSelectRow n:SqSelectNode in
        row n.number@ __sqs_sum_at let s:SqSelectSum in
            q n.list@ __sqs_v let v:SqValue in
                # (mostly a number is added to others of its kind)
                n.fn@ SqSelectFn.sum >= n.fn@ SqSelectFn.avg <= and n.distinct@ not and if
                    v.kind@ SqKind.int == s.rough@ not and if s.whole@ v.v@ __sqs_plus if s.whole! 1 s.count+! 0 ret else drop end end
                    v.kind@ SqKind.real == s.rough@ and if 0 s.over! 1 s.count+! s v.v@ as float __sqs_sum_real 0 ret end
                end
                n.fn@ is? [SqSelectFn.min | SqSelectFn.max] let best in
                    v.kind@ SqKind.null == if best s.value.kind@ SqKind.null == and ret end
                    n.distinct@ if n.ordered@ if
                        s.count@ if
                            s.value.addr as SqValue let w:SqValue in
                                v.kind@ SqKind.int == w.kind@ SqKind.int == and if v.v@ w.v@ == else v w n.by@ as SqCollation _sq_order 0 == end if 0 ret end
                            end
                        end
                        q s v __sqs_sum_keep
                    elif v.kind@ SqKind.text < if n.numbers@ row.number@ v __sqs_number_new? not if 0 ret end
                    else
                        # (rows that an index gives are often as the one before)
                        n.seen@ if
                            n.seen@ __sqs_cells let had in
                                had 0 __sqs_cell SqValue.v@ row.number@ == if
                                    had 1 __sqs_cell let w:SqValue in
                                        v.kind@ SqKind.int == w.kind@ SqKind.int == and if v.v@ w.v@ == else v w n.by@ as SqCollation _sq_order 0 == end if 0 ret end
                                    end
                                end
                            end
                        end
                        q.pair@ let cells in
                            cells 0 __sqs_cell let g:SqValue in SqKind.int g.kind! row.number@ g.v! 0 g.n! end
                            v cells 1 __sqs_cell __sqs_copy
                            n.table@ cells __sqs_table_hash let h in
                                n.table@ cells h __sqs_table_find let old:SqSelectRow in old if old n.seen! 0 ret end end
                                q q.keep@ cells 2 __sqs_keep n.seen!
                                n.table@ n.seen@ h __sqs_table_add
                            end
                        end
                    end end
                    best if
                        s.value.kind@ SqKind.null == or-if q s.value.addr as SqValue v n.by@ __sqs_order let d in n.fn@ SqSelectFn.min == if d 0 > else d 0 < end end end
                        and-if q s v __sqs_sum_keep 1 end
                        ret
                    end
                end
                1 s.count+!
                n.fn@ match
                    [SqSelectFn.counted] =>
                    [SqSelectFn.concat] =>
                        s.count@ 1 > if
                            q s
                            n.list@ SqSelectNode.next@ let sep:SqSelectNode in sep if q q sep __sqs_v q.t1@ __sqs_str else "," end end
                            __sqs_sum_append
                        end
                        q s q v q.t1@ __sqs_str __sqs_sum_append
                    [_] =>
                        v __sqs_num let x k in
                            v.kind@ SqKind.text == if v.v@ as ptr v.n@ _sq_number_text nip let size all in size all and end else v.kind@ SqKind.blob != end let number in
                                number not k SqKind.int == and if x int>float x! end
                                number k SqKind.int == and if
                                    s.rough@ if s x __sqs_sum_whole
                                    else
                                        s.whole@ x __sqs_plus let y fits in
                                            fits if y s.whole!
                                            else s __sqs_sum_rough 1 s.over! s x __sqs_sum_whole end
                                        end
                                    end
                                else
                                    s.rough@ if 0 s.over! else s __sqs_sum_rough end
                                    s x as float __sqs_sum_real
                                end
                            end
                        end
                end
                0
            end
        end
    end
end

[*, int | y:int] -> [*, z:int | fits:bool]
word __sqs_plus let x y in x y + dup x bxor over y bxor band 0 < not end end
wrapping

# The sum of the whole group.
[*, row:SqSelectRow | n:SqSelectNode] -> [*]
word __sqs_sum_done
    let row:SqSelectRow n:SqSelectNode in
        row n.number@ __sqs_sum_at let s:SqSelectSum in
            s.rough@ if
                s.real@ as float s.error@ as float let x:float err:float in err fnan? err finf? or if x else x err f+ end end
            else s.whole@ int>float end
            let x:float in
                n.fn@ match
                    [SqSelectFn.counted] => s.count@ n __sqs_int!
                    [SqSelectFn.min | SqSelectFn.max | SqSelectFn.concat] => s.value.addr as SqValue n __sqs_value!
                    [SqSelectFn.total] => x n __sqs_real!
                    [_] =>
                        s.count@ 0 == if n __sqs_null!
                        elif n.fn@ SqSelectFn.avg == if x s.count@ int>float f/ n __sqs_real!
                        elif s.rough@ if
                            s.over@ if "sum: integer overflow" __sqs_wrong end
                            x n __sqs_real!
                        else s.whole@ n __sqs_int! end
                end
            end
        end
    end
end

# The group's columns are those of the row the tables are on.
[*, q:SqSelect | row:SqSelectRow] -> [*]
word __sqs_bare_keep
    let q:SqSelect row:SqSelectRow in
        q.bare@ da_len 0 let k size in
            k 0 == if ret end
            k SqValue.size * 8 + size!
            k for i in
                q q.bare@ i da_get __sqs_v let v:SqValue in v.kind@ SqKind.text >= v.v@ and if v.n@ size+! end end
            end
            row.bare@ if row.bare@ @ else 0 end let room in
                room size < if q q.keep@ size room 2 * max __sqs_room row.bare!  row.bare@ size room 2 * max ! end
            end
            row.bare@ 8 + row.bare@ 8 + k SqValue.size * + let cells to in
                k for i in
                    q.bare@ i da_get cells i __sqs_cell let n:SqSelectNode w:SqValue in
                        n.value.addr as SqValue w __sqs_copy
                        # (0: nobody asks for its bytes)
                        n.value.kind@ SqKind.text >= n.value.v@ and if to n.value.v@ as ptr n.value.n@ memcpy 2drop to w.v! n.value.n@ to+! end
                    end
                end
            end
        end
    end
end

# A group with the keys in q.cells.
[*, q:SqSelect | keys:int] -> [* | row:SqSelectRow]
word __sqs_group_new
    let q:SqSelect keys in
        q q.keep@ q.cells@ keys __sqs_keep let row:SqSelectRow in
            q.sums@ da_len SqSelectSum.size * let size in
                q q.keep@ size 8 + __sqs_room row.sums!  row.sums@ size memzero
            end
            # (each by itself, its number is all that is asked of the ones before)
            q.in_order@ if q.at@ row.number! 1 q.at+!
            else q.group_list@ da_len row.number!  q.group_list@ row da_push q.group_list! end
            row
        end
    end
end

# The values that the row is grouped by, to q.cells.
[* | q:SqSelect] -> [* | keys:int]
word __sqs_group_keys
    0 let q:SqSelect i in
        q.groups@ SqSelectNode.list@ let n:SqSelectNode in
            while n do q n __sqs_v q.cells@ i __sqs_cell __sqs_copy 1 i+! n.next@ n! end
        end
        i
    end
end

# Whether the row the tables are on is of this group.
[*, q:SqSelect | row:SqSelectRow] -> [* | bool]
word __sqs_group_same?
    let q:SqSelect row:SqSelectRow in
        q.groups@ SqSelectNode.list@ 0 let n:SqSelectNode k in
            while n do
                q n __sqs_v row __sqs_cells k __sqs_cell let v:SqValue w:SqValue in
                    v.kind@ SqKind.int == w.kind@ SqKind.int == and if v.v@ w.v@ != else v w q.group_table@ SqSelectTable.how@ k 8 * + @ as SqCollation _sq_order end if 0 ret end
                end
                1 k+!  n.next@ n!
            end
        end
        1
    end
end

# Adds the row the tables are on to its group: 0 when no more are wanted.
[* | q:SqSelect] -> [* | more:bool]
word __sqs_group
    0 let q:SqSelect new_ in
        0 as SqSelectRow let row:SqSelectRow in
            q.groups@ if
                q.in_order@ if
                    q.group_on@ row!
                    row and-if q row __sqs_group_same? end not if
                        row if q __sqs_group_end not if 0 ret end end
                        q q __sqs_group_keys __sqs_group_new row!  row q.group_on!  1 new_!
                    end
                else
                    q __sqs_group_keys let keys in
                        q.group_table@ q.cells@ __sqs_table_hash let h in
                            q.group_table@ q.cells@ h __sqs_table_find row!
                            row 0 == if q keys __sqs_group_new row!  q.group_table@ row h __sqs_table_add  1 new_! end
                        end
                    end
                end
            elif q.group_list@ da_len if q.group_list@ 0 da_get row!
            else q 0 __sqs_group_new row! 1 new_! end
            q.sums@ da_len for i in
                q.sums@ i da_get let n:SqSelectNode in
                    n.list@ 0 == if row i __sqs_sum_at let sum:SqSelectSum in 1 sum.count+! end
                    elif q row n __sqs_sum_step q.first_of@ i == and if 1 new_! end
                end
            end
            new_ if q row __sqs_bare_keep end
        end
        1
    end
end

# The group that the rows were in has no more of them: it is a row of the
# answer.
[* | q:SqSelect] -> [* | more:bool]
word __sqs_group_end
    let q:SqSelect in
        q.group_on@ let row:SqSelectRow in
            row 0 == if 1 ret end
            0 q.group_on!
            q row __sqs_output
            # (the columns had the group's values)
            0 q.out!  q 0 __sqs_table let s:SqSelectSource in 1 s.serial+! end
        end
    end
end

# Takes everything out of it.
[* | t:SqSelectTable] -> [*]
word __sqs_table_clear
    let t:SqSelectTable in
        t 0 == or-if t.count@ 0 == end if ret end
        t.room@ 256 > if t.slots@ hfree  256 t.room!  4096 halloc t.slots! end
        t.slots@ 4096 memzero  0 t.count!
    end
end

# ---------------------------------------------------------------------------
#  How the tables are read
# ---------------------------------------------------------------------------

# The conditions that all have to hold, each by itself, in a da.
[*, q:SqSelect, n:SqSelectNode | to:ptr] -> [* | to:ptr]
word __sqs_split
    let q:SqSelect n:SqSelectNode to in
        n 0 == if to ret end
        n.op@ SqSelectOp.and == if q n.b@ q n.a@ to __sqs_split __sqs_split ret end
        n.op@ SqSelectOp.between == n.no@ not and if
            q n.a@ n.b@ SqSelectOp.ge __sqs_node q n.a@ n.c@ SqSelectOp.le __sqs_node let x:SqSelectNode y:SqSelectNode in
                n.as@ x.as!  n.by@ x.by!  n.as_too@ y.as!  n.by_too@ y.by!
                x x.a@ __sqs_pick x x.b@ __sqs_pick  y y.a@ __sqs_pick y y.b@ __sqs_pick
                to x da_push y da_push
            end
            ret
        end
        to n da_push
    end
end

[*, q:SqSelect | source:int] -> [* | l:SqSelectLoop]
word __sqs_loop
    let q:SqSelect source in
        q.arena@ SqSelectLoop.size arena_zalloc as SqSelectLoop let l:SqSelectLoop in
            source l.source!  SqSelectWay.scan l.way!  0x8000000000000000 l.low!  0x7fffffffffffffff l.high!
            q.loops@ l da_push q.loops!
            2 da_new l.conds!  2 da_new l.after!  2 da_new l.loads!
            l
        end
    end
end

# Whether the comparison takes the column's values as they are kept.  (When it
# makes others of them, these are not in the order of an index.)
[*, side:SqSelectNode | as:int] -> [* | bool]
word __sqs_as_kept?
    let side:SqSelectNode as_ in
        as_ SqAffinity.numeric as int == side.affinity@ SqAffinity.numeric as int < and as_ SqAffinity.text as int == side.affinity@ SqAffinity.text as int != and or not
    end
end

# Takes the condition off the list when it is there.
[*, conds:ptr | n:SqSelectNode] -> [*]
word __sqs_without
    0 let conds n:SqSelectNode left in
        conds da_len for i in conds i da_get let m in m n != if conds left m da_set_at 1 left+! end end end
        conds left da_truncate drop
    end
end

# What the column of the loop's table is compared with, by a condition whose other side needs only the
# tables `before`, 0: nothing.  want: 0: what it is equal to, 1: what it is not less than, -1: not greater.
[*, q:SqSelect, l:SqSelectLoop, conds:ptr, before:int, col:int, how:int | want:int] -> [* | k:SqSelectKey]
word __sqs_key_for
    let q:SqSelect l:SqSelectLoop conds before col how want in
        conds da_len for i in
            conds i da_get let n:SqSelectNode in
                n.op@ let op:SqSelectOp in
                    want if op SqSelectOp.lt >= op SqSelectOp.ge <= and else op SqSelectOp.eq == end n.by@ how == and n.has_sums@ not and if
                        2 for turn in
                            turn if n.b@ n.a@ else n.a@ n.b@ end let side:SqSelectNode key:SqSelectNode in
                                side.op@ SqSelectOp.column == and-if side.source@ l.source@ == side.col@ col == and key.refs@ before bnot band 0 == and end
                                and-if side n.as@ __sqs_as_kept? end
                                and-if want if
                                        # (a column of texts has its index make a text of a number)
                                        op is? [SqSelectOp.gt | SqSelectOp.ge] turn != want 0 > ==
                                        side.affinity@ SqAffinity.text as int == n.as@ SqAffinity.text as int != and not and
                                    else 1 end
                                end if
                                    q.arena@ SqSelectKey.size arena_zalloc as SqSelectKey let k:SqSelectKey in n k.cond! side k.side! key k.key! k ret end
                                end
                            end
                        end
                    end
                end
            end
        end
        0 as SqSelectKey
    end
end

# About how many rows the index has for each value of its first `cols` columns: by some of its
# entries, from the middle and the end.
[*, q:SqSelect, t:SqTable, ix:SqIndex | cols:int] -> [* | n:int]
word __sqs_each_key
    let q:SqSelect t:SqTable ix:SqIndex cols in
        ix.unique@ 0 != ix t.key@ == or ix.count@ cols <= and if 1 ret end
        cols 4 min 1 - let slot in
            ix.apart_for@ 0 > if -1 ix.apart_for+! else 4 for i in i 0 ix.apart![] end end
            slot ix.apart@[] let known in known if known ret end end
            ix t.key@ != if q.db@ ix.name@ sq_rows_by else q.db@ t.name@ sq_rows end sq_values_new q.x.addr as SqValue let c:SqRows key:SqValues v:SqValue in
                defer c sq_rows_free key sq_values_free end
                0 0 let sum all in
                    2 for turn in
                        0 0 0 let seen apart last in
                            turn if c sq_rewind sq_reverse sq_next else c _sq_middle end let there in while there do
                                17 let h in
                                    cols for i in
                                        ix i sq_key_at let k:SqKey in
                                            c k.column@ 0 < if SQ_ROWID else k.column@ end v _sq_get_to
                                            h v k.collation@ as int __sqs_hash h!
                                        end
                                    end
                                    seen 0 == h last != or if 1 apart+! h last! end
                                end
                                1 seen+!
                                seen 64 < and-if c sq_next end there!
                            end end
                            seen all+!
                            apart 1 == seen 64 == and if
                                # (a value that many have: these are counted)
                                key sq_values_clear
                                cols for i in
                                    ix i sq_key_at SqKey.column@ let col in col 0 < if key c sq_rowid sq_add_int else key c col _sq_add_column end end
                                end
                                turn if c sq_rewind sq_reverse drop end
                                c sq_rewind key sq_only 4000 sq_skip sum+!
                                turn not if c _sq_unlimited end
                            elif seen if seen apart 1 - 1 max / 1 max sum+! end
                        end
                    end
                    sum 1 + 2 / 1 max let n in
                        slot n ix.apart![]
                        ix.apart_for@ 0 <= if all 8 * ix.apart_for! end
                        n
                    end
                end
            end
        end
    end
end

# How many of the index's first columns have one value by these conditions.
[*, q:SqSelect, l:SqSelectLoop, conds:ptr, before:int | ix:SqIndex] -> [* | n:int]
word __sqs_key_columns
    0 let q:SqSelect l:SqSelectLoop conds before ix:SqIndex n in
        while n ix.keys@ da_len < and-if
            ix n sq_key_at let k:SqKey in
                k.column@ 0 >= and-if q l conds before k.column@ k.collation@ as int 0 __sqs_key_for 0 != end
            end
        end do 1 n+! end
        n
    end
end

# The ends that the conditions say of a column of the loop's index, or of the rowid.
[*, q:SqSelect, l:SqSelectLoop, conds:ptr, before:int, col:int | how:int] -> [*]
word __sqs_ends
    let q:SqSelect l:SqSelectLoop conds before col how in
        q l conds before col how 1 __sqs_key_for l.least!
        q l conds before col how -1 __sqs_key_for l.most!
        l.least@ 0 != l.most@ 0 != or l.ranged!
    end
end

# Looks the loop's rows up in the index that has the fewest for the values the conditions say, by all of
# its columns that have one; 0: there is none.
[*, q:SqSelect, l:SqSelectLoop, conds:ptr | before:int] -> [* | bool]
word __sqs_lookup
    let q:SqSelect l:SqSelectLoop conds before in
        q l.source@ __sqs_table SqSelectSource.table@ 0 0 as SqIndex 0 let t:SqTable some best:SqIndex cols in
            0x7fffffffffffffff let least in
                t sq_index_count 1 + for i in
                    i if t i 1 - sq_index_at else t.key@ end let ix:SqIndex in
                        ix and-if ix __sqs_sound? end if
                            q l conds before ix __sqs_key_columns let n in
                                n if
                                    # (one alone needs no comparing)
                                    some if
                                        some 1 == if q t best cols __sqs_each_key least! end
                                        q t ix n __sqs_each_key let per in per least < if per least! ix best! n cols! end end
                                    else ix best! n cols! end
                                    1 some+!
                                end
                            end
                        end
                    end
                end
                some 0 == if 0 ret end
                best l.index!  some 1 > if least l.per! end
            end
            0 as SqSelectKey let before_:SqSelectKey in
                cols for i in
                    best i sq_key_at let k:SqKey in
                        q l conds before k.column@ k.collation@ as int 0 __sqs_key_for let one:SqSelectKey in
                            i 0 == if one.key@ l.key! one.side@ l.side! one.cond@ let n:SqSelectNode in n l.cond! n.as@ l.as! n.by@ l.by! end
                            elif i 1 == if one l.more!
                            else one before_.next! end
                            one before_!
                        end
                    end
                end
            end
            cols best.keys@ da_len < if
                best cols sq_key_at let k:SqKey in k.column@ 0 >= if q l conds before k.column@ k.collation@ as int __sqs_ends end end
            end
        end
        1
    end
end

# The loop's rows are those between two values of an index, or of the rowid: one that has both ends before
# others, and the rowid before an index.  0: no condition says one.
[*, q:SqSelect, l:SqSelectLoop, conds:ptr | before:int] -> [* | bool]
word __sqs_between
    let q:SqSelect l:SqSelectLoop conds before in
        q l.source@ __sqs_table SqSelectSource.table@ 0 0 as SqIndex let t:SqTable best from:SqIndex in
            0 as SqSelectKey 0 as SqSelectKey let least:SqSelectKey most:SqSelectKey in
                t sq_index_count 1 + for i in
                    i if t i 1 - sq_index_at else t.key@ end let ix:SqIndex in
                        ix if
                            ix __sqs_sound? and-if ix 0 sq_key_at SqKey.column@ 0 >= end if
                                ix 0 sq_key_at let k:SqKey in q l conds before k.column@ k.collation@ as int __sqs_ends end
                            end
                        elif i 0 == if q l conds before SQ_ROWID SqCollation.binary as int __sqs_ends end
                        l.ranged@ if
                            l.least@ 0 != l.most@ 0 != and if 2 else 1 end let good in
                                good best > if good best! ix from! l.least@ least! l.most@ most! end
                            end
                        end
                        0 l.ranged!
                    end
                end
                best 0 == if 0 l.least! 0 l.most! 0 ret end
                from l.index! least l.least! most l.most! 1 l.ranged!
            end
        end
        1
    end
end

# The best way to the loop's rows by the conditions, when the tables `before` are on a row: 3: by the
# rowid, 2: by an index, 1: when they are kept in the memory by a value, 0: not by one.
# (l.ranged is 1 then when they are between two values.)
[*, q:SqSelect, l:SqSelectLoop, conds:ptr | before:int] -> [* | worth:int]
word __sqs_reach
    0 let q:SqSelect l:SqSelectLoop conds before best in
        0 l.index! 0 l.key! 0 l.side! 0 l.cond! 0 l.more! 0 l.ranged! 0 l.least! 0 l.most! 0 l.per!
        conds da_len for i in
            conds i da_get let n:SqSelectNode in
                n.op@ SqSelectOp.eq == n.has_sums@ not and if
                    2 for turn in
                        turn if n.b@ n.a@ else n.a@ n.b@ end let side:SqSelectNode key:SqSelectNode in
                            side.op@ SqSelectOp.column == and-if side.source@ l.source@ == end and-if key.refs@ before bnot band 0 == end if
                                # (those with one value are kept by it, not looked for by it)
                                side.col@ SQ_ROWID == if 3 elif key.refs@ 0 != if 1 else 0 end let worth in
                                    worth best > if worth best!  side l.side!  key l.key!  n l.cond!  n.as@ l.as!  n.by@ l.by! end
                                end
                            end
                        end
                    end
                end
            end
        end
        best 3 == if best ret end
        q l conds before __sqs_lookup if 2 ret end
        best 0 == if q l conds before __sqs_between drop end
        best
    end
end

# The conditions on the first table's rowid say where its walk begins and ends.
[*, q:SqSelect | l:SqSelectLoop] -> [*]
word __sqs_limits
    let q:SqSelect l:SqSelectLoop in
        l.after@ da_len for i in
            l.after@ i da_get let n:SqSelectNode in
                n.op@ let op:SqSelectOp in
                    op SqSelectOp.lt >= op SqSelectOp.ge <= and if
                        2 for turn in
                            turn if n.b@ n.a@ else n.a@ n.b@ end let side:SqSelectNode key:SqSelectNode in
                                side.op@ SqSelectOp.column == and-if side.source@ l.source@ == side.col@ SQ_ROWID == and key.refs@ 0 == and end if
                                    q key __sqs_v let v:SqValue in
                                        v.kind@ SqKind.int == if
                                            # (a value next to the least or greatest integer is looked at again)
                                            op is? [SqSelectOp.gt | SqSelectOp.lt] v.v@ 0x8000000000000000 != and v.v@ 0x7fffffffffffffff != and let strict in
                                                op is? [SqSelectOp.gt | SqSelectOp.ge] turn != if v.v@ strict + l.low@ max l.low! else v.v@ strict - l.high@ min l.high! end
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
end

# The walk is only over the rowids between the loop's limits.
[*, c:SqRows | l:SqSelectLoop] -> [*]
word __sqs_bound
    sq_values_new let c:SqRows l:SqSelectLoop vs:SqValues in
        defer vs sq_values_free end
        l.low@ 0x8000000000000000 != if vs l.low@ sq_add_int c vs sq_from drop end
        l.high@ 0x7fffffffffffffff != if vs sq_values_clear vs l.high@ sq_add_int c vs sq_to drop end
    end
end

# How many rows the walk has from here on when these are not more than `most`,
# else about how many its tree has.
[*, c:SqRows | most:int] -> [* | n:int]
word __sqs_about
    let c:SqRows most in
        c most 1 + sq_skip let n in
            n most <= if n ret end
            1.0 let all:float in
                c.depth@ 1 + for d in
                    d c.page@[] as SqPage SqPage.cells@ d c.depth@ < if 1 + end int>float all f* all!
                end
                all 1000000000000.0 fmin float>int n max
            end
        end
    end
end

# The rows of a SELECT in FROM, which is answered when they are asked for first.
[* | i:SqSelect] -> [* | rows:List(SqSelectRow)]
word __sqs_filled
    let i:SqSelect in
        i.fresh@ not if
            i __sqs_again
            i SQ_SELECT_ALL __sqs_run drop
            1 i.fresh!
        end
        i.rows@ as List(SqSelectRow)
    end
end

# About how many rows the table has.  The more were counted, the longer that is taken to be
# so: it only says which way is the shorter one.
[*, q:SqSelect | source:int] -> [* | n:int]
word __sqs_rows_of
    let q:SqSelect source in
        q source __sqs_table let s:SqSelectSource in
            s.inner@ if s.inner@ __sqs_filled da_len ret end
            s.about@ 0 == if
                s.table@ let t:SqTable in
                    t.about_for@ 0 > if -1 t.about_for+!
                    else
                        q.db@ t.name@ sq_rows let c:SqRows in
                            defer c sq_rows_free end
                            c _SQS_COUNTED __sqs_about let n in n 1 + t.about!  n _SQS_COUNTED min 16 / t.about_for! end
                        end
                    end
                    t.about@ s.about!
                end
            end
            s.about@ 1 -
        end
    end
end

# About how many rows of all in the loop's table the conditions leave: by the
# limits of the rowids, or the range of one of the indexes, whichever is less.
[*, q:SqSelect, l:SqSelectLoop | all:int] -> [* | n:int]
word __sqs_rows_left
    sq_values_new sq_values_new let q:SqSelect l:SqSelectLoop all from:SqValues to:SqValues in
        defer from sq_values_free to sq_values_free end
        q.db@ q l.source@ __sqs_table SqSelectSource.table@ let db:Sqlite t:SqTable in
            all 0 as SqIndex let least best:SqIndex in
                t sq_index_count 1 + for i in
                    i if t i 1 - sq_index_at else t.key@ end let ix:SqIndex in
                        ix if ix __sqs_sound? else 1 end if
                            q l ix from to __sqs_range drop
                            from.count@ to.count@ or if
                                i if db ix.name@ sq_rows_by else db t.name@ sq_rows end let c:SqRows in
                                    defer c sq_rows_free end
                                    from.count@ if c from sq_from drop end
                                    to.count@ if c to sq_to drop end
                                    c 1001 sq_skip let n in
                                        n 1000 > if all int>float q l ix from to __sqs_share int>float f* 1048576.0 f/ float>int n max n! end
                                        n least < if n least! ix best! end
                                    end
                                end
                            end
                        end
                    end
                end
                # (the conditions of that range are known by their in_range then)
                q l best from to __sqs_range drop
                least
            end
        end
    end
end

# Which part of the rows the conditions on the loop's table alone leave, those
# of a range aside: tried on a few rows from all over the table.
[*, q:SqSelect, l:SqSelectLoop | me:int] -> [* | part:float]
word __sqs_passing
    0 0 2 da_new let q:SqSelect l:SqSelectLoop me seen left conds in
        defer conds da_free end
        l.after@ da_len for i in l.after@ i da_get let n:SqSelectNode in n.refs@ me == n.in_range@ not and if conds n da_push conds! end end end
        conds da_len 0 == if 1.0 ret end
        q l.source@ __sqs_table let s:SqSelectSource in
            s.inner@ if 1.0 ret end
            try
                q.db@ s.table@ SqTable.name@ sq_rows let c:SqRows in
                    defer 0 s.walk! 1 s.walks+! c sq_rows_free end
                    c s.walk!
                    1 0 let first last in
                        s.table@ SqTable.keyed@ not if c sq_next if c sq_rowid first! end c sq_rewind sq_reverse sq_next if c sq_rowid last! end c sq_rewind sq_reverse drop end
                        # (as doubles: they may be all over the integers)
                        last int>float first int>float f- 8.0 f/ let step:float in
                            8 for part in
                                part if
                                    s.table@ SqTable.keyed@ step 40.0 f< or if break end
                                    sq_values_new let from:SqValues in
                                        from first int>float step part int>float f* f+ float>int sq_add_int
                                        c sq_rewind from sq_from drop
                                        from sq_values_free
                                    end
                                end
                                step 40.0 f< s.table@ SqTable.keyed@ or if 320 else 40 end for
                                    c sq_next not if break end
                                    1 s.serial+!  1 seen+!
                                    q conds __sqs_hold? if 1 left+! end
                                end
                            end
                        end
                    end
                end
            catch let e in e err_free 1.0 ret end end
            1 s.serial+!
        end
        left 1 + int>float seen 1 + int>float f/
    end
end

# About how many rows the first loop gives.
[*, q:SqSelect | l:SqSelectLoop] -> [* | n:int]
word __sqs_coming
    let q:SqSelect l:SqSelectLoop in
        q l.source@ __sqs_rows_of let all in
            q l all __sqs_rows_left int>float q l 1 l.source@ shl __sqs_passing f* float>int 1 max
        end
    end
end

# About how long it takes to find a row by its rowid: longer when the table is larger than what the
# processor has at hand, and much longer when it is than what is kept of the file in memory.
[*, q:SqSelect, source:int | all:int] -> [* | ns:int]
word __sqs_fetch
    let q:SqSelect source all in
        q.db@ q source __sqs_table let db:Sqlite s:SqSelectSource in
            s.fetch@ 0 == if
                db s.table@ SqTable.name@ sq_rows let c:SqRows in
                    defer c sq_rows_free end
                    c sq_next if all c _sq_top SqPage.cells@ 1 max / db.page_size@ * else 0 end let bytes in
                        bytes db.cache@ > if 1800 elif bytes 8000000 > if 450 else 300 end s.fetch!
                    end
                end
            end
            s.fetch@
        end
    end
end

# Whether the inner loop's keys go up or down when the outer one goes by this
# index, 0: by its rowids.  (Rows are found sooner then: each is near the last.)
[*, inner:SqSelectLoop, outer:SqSelectLoop | ix:SqIndex] -> [* | bool]
word __sqs_keys_from?
    let inner:SqSelectLoop outer:SqSelectLoop ix:SqIndex in
        inner.key@ let key:SqSelectNode in
            key and-if key.op@ SqSelectOp.column == and-if key.source@ outer.source@ == end end not if 0 ret end
            ix if ix 0 sq_key_at SqKey.column@ else SQ_ROWID end key.col@ ==
        end
    end
end

# Whether the outer loop can go over all of its table so.
[*, q:SqSelect, outer:SqSelectLoop | inner:SqSelectLoop] -> [* | bool]
word __sqs_near?
    let q:SqSelect outer:SqSelectLoop inner:SqSelectLoop in
        q outer.source@ __sqs_table let s:SqSelectSource in
            s.table@ let t:SqTable in
                inner outer t.key@ __sqs_keys_from? if 1 ret end
                t sq_index_count for i in
                    t i sq_index_at let ix:SqIndex in
                        inner outer ix __sqs_keys_from? if ix __sqs_sound? if s ix __sqs_covers? if 1 ret end end end
                    end
                end
            end
        end
        0
    end
end

# About how many rows of the loop's table, which has so many, its index has for the values of one look.
[*, q:SqSelect, l:SqSelectLoop | others:int] -> [* | n:int]
word __sqs_per
    let q:SqSelect l:SqSelectLoop others in
        l.per@ 0 == if
            l.key@ if
                1 l.more@ let cols k:SqSelectKey in
                    while k do 1 cols+! k.next@ k! end
                    q q l.source@ __sqs_table SqSelectSource.table@ l.index@ cols __sqs_each_key
                end
            else others end l.per!
        end
        l.per@
        l.ranged@ if l.least@ 0 != l.most@ 0 != and if 20 else 3 end / 1 max end
    end
end

# How the rows of a table are best found for each of n rows of the ones
# before, about how many nanoseconds that takes, and how many rows come of it.
# worth: how they can be (__sqs_reach), near: their keys are in an order.
[*, q:SqSelect, n:int, near:bool, inner:SqSelectLoop | worth:int] -> [*, cost:int, rows:int | way:SqSelectWay]
word __sqs_cost
    let q:SqSelect n near inner:SqSelectLoop worth in
        q inner.source@ __sqs_rows_of  n int>float q.share@ f* float>int 1 max let others looks in
            # looking them up in the memory, where all of them are put first (of
            # many, few are in the processor's cache)
            others 350 * looks others 20000 < if 80 elif others 100000 < if 120 else 200 end * + let kept in
                # (as many as each row of the table that the key is from has)
                worth 3 == if n
                elif worth 2 == inner.ranged@ or if
                    n int>float q inner others __sqs_per int>float f*
                    inner.key@ and-if inner.key@ SqSelectNode.op@ SqSelectOp.column == inner.key@ SqSelectNode.col@ SQ_ROWID == and end if
                        others int>float n int>float f* q inner.key@ SqSelectNode.source@ __sqs_rows_of 1 max int>float f/ fmin
                    end
                    1.0e15 fmin float>int 1 max
                elif worth 0 == if others int>float n int>float f* 1.0e15 fmin float>int
                else
                    inner.key@ SqSelectNode.op@ SqSelectOp.column == if q inner.key@ SqSelectNode.source@ __sqs_rows_of else others end others min 1 max let all in
                        others int>float n int>float f* all int>float f/ 1.0e15 fmin float>int 1 max
                    end
                end
                let rows in
                    rows int>float q.share@ f* float>int let wanted in
                        worth 2 == inner.ranged@ or if
                            wanted inner.index@ let ix:SqIndex in ix and-if q inner.source@ __sqs_table ix __sqs_covers? end end if 40
                            else q inner.source@ others __sqs_fetch inner.index@ if 100 + else drop 60 end end *
                            looks near if 250 else 500 end * +
                        else 0 end let found in
                            worth match
                                # (what is kept takes memory: where the rowid finds them only so many are)
                                [3] => looks near if 80 else q inner.source@ others __sqs_fetch end * let found in kept found < others 200000 < and if kept SqSelectWay.hash else found SqSelectWay.rowid end end
                                [2] => kept found < if kept SqSelectWay.hash else found SqSelectWay.index end
                                [1] => kept SqSelectWay.hash
                                [_] =>
                                    others 350 * looks int>float others int>float f* 50.0 f* 1.0e17 fmin float>int + let all in
                                        inner.ranged@ found all < and if found SqSelectWay.index else all SqSelectWay.rows end
                                    end
                            end
                            let cost way in cost wanted 50 * + rows way end
                        end
                    end
                end
            end
        end
    end
end

# A loop, not one of the query's, over the rows that these conditions leave.
[*, q:SqSelect, source:int | conds:ptr] -> [* | l:SqSelectLoop]
word __sqs_part
    let q:SqSelect source conds in
        q.arena@ SqSelectLoop.size arena_zalloc as SqSelectLoop let l:SqSelectLoop in
            source l.source!  0x8000000000000000 l.low!  0x7fffffffffffffff l.high!  conds l.after!  conds l.conds!
            q l __sqs_limits
            l
        end
    end
end

# The loop for finding out what it takes to have the table at another place.
[*, q:SqSelect, source:int | conds:ptr] -> [* | l:SqSelectLoop]
word __sqs_tried
    let q:SqSelect source conds in
        q source __sqs_table let s:SqSelectSource in
            s.part@ 0 == if q source conds __sqs_part s.part! end
            s.part@ 0 SqSelectLoop.index!
            s.part@
        end
    end
end

# About how many rows the table gives when it is the first.
[*, q:SqSelect, source:int | conds:ptr] -> [* | n:int]
word __sqs_first_rows
    let q:SqSelect source conds in
        q source __sqs_table q source conds __sqs_tried let s:SqSelectSource l:SqSelectLoop in
            s.coming@ 0 == if
                q l conds _SQS_OUTER __sqs_reach 3 == if 1 else 0 as SqIndex l.index! q l __sqs_coming end 1 + s.coming!
            end
            s.coming@ 1 -
        end
    end
end

# Which part of the rows of the table that are found by those of another its own conditions leave.
[*, q:SqSelect, source:int | conds:ptr] -> [* | part:float]
word __sqs_later_part
    let q:SqSelect source conds in
        q source __sqs_table let s:SqSelectSource in
            s.passing@ 0 == if
                conds da_len for i in conds i da_get as SqSelectNode 0 SqSelectNode.in_range! end
                q q source conds __sqs_tried 1 source shl __sqs_passing 1048576.0 f* float>int 1 + s.passing!
            end
            s.passing@ 1 - int>float 1048576.0 f/
        end
    end
end

# About how long it takes to go over the tables in this order: their numbers, where one below 0
# is for the table that takes the least there, whose number is put in its place.  Of an order
# that takes longer than `most` only that is told.  (q.expected: so many rows come of it.)
[*, q:SqSelect, conds:ptr, order:ptr, count:int | most:int] -> [* | ns:int]
word __sqs_order_cost
    0 0 0 let q:SqSelect conds order count most before n total in
        count for i in
            0x7fffffffffffffff 0 -1 order i 8 * + @ let least rows best wanted in
                count for k in
                    1 k shl before band 0 == wanted 0 < wanted k == or and if
                        i 0 == if
                            q k conds __sqs_first_rows let found in
                                found  q k __sqs_rows_of dup 60 * swap found - found 400 * min max int>float q.share@ f* float>int
                            end
                        else
                            q k conds __sqs_tried let l:SqSelectLoop in
                                q l conds before _SQS_OUTER bor __sqs_reach let worth in
                                    q n i 1 == and-if q q order @ conds __sqs_tried l __sqs_near? end l worth __sqs_cost drop swap
                                end
                            end
                            let found cost in found int>float q k conds __sqs_later_part f* float>int 1 max cost end
                        end
                        let found cost in cost least < if cost least! found rows! k best! end end
                    end
                end
                order i 8 * + best !
                1 best shl before bor before!  rows n!  total least + total!
            end
            total most >= if total ret end
        end
        n q.expected!
        total
    end
end

# The order in which the first tables are best gone over, all joined by JOIN: as they are written
# when no other is clearly better.
[*, q:SqSelect, conds:ptr | count:int] -> [* | order:ptr]
word __sqs_best_order
    2 pick SqSelect.arena@ let q:SqSelect conds count arena in
        arena count 8 * arena_alloc arena count 8 * arena_alloc let best tried in
            count for i in best i 8 * + i ! end
            q conds best count 0x7fffffffffffffff __sqs_order_cost 5 / 4 * let least in
                count for first in
                    tried first !
                    1 count range i in tried i 8 * + -1 ! end
                    q conds tried count least __sqs_order_cost let cost in
                        cost least < if cost least! best tried best! tried! end
                    end
                end
            end
            best
        end
    end
end

# Moves the conditions that need no other table.
[*, to:ptr, from:ptr | me:int] -> [* | to:ptr]
word __sqs_own
    0 let to from me left in
        from da_len for i in
            from i da_get let n:SqSelectNode in
                n.refs@ me bnot band 0 == if to n da_push to! else from left n da_set_at 1 left+! end
            end
        end
        from left da_truncate drop
        to
    end
end

# Whether the index has all rows, in an order that is known.
[* | ix:SqIndex] -> [* | bool]
word __sqs_sound?
    let ix:SqIndex in
        ix.partial@ ix.computed@ or ix.problem@ nip or if 0 ret end
        ix.keys@ da_len for i in ix i sq_key_at SqKey.collation@ SqCollation.other == if 0 ret end end
        1
    end
end

# Whether more of an index than its first column may be of use for the first
# table, whose rows are found by l.index: __sqs_shorter looks at it then.
[*, q:SqSelect | l:SqSelectLoop] -> [* | bool]
word __sqs_wider?
    let q:SqSelect l:SqSelectLoop in
        l.after@ da_len 1 > or-if q.sources@ da_len 1 == q.orders@ 0 != q.sums@ da_len 1 == or and end not if 0 ret end
        l.index@ SqIndex.unique@ 0 != l.index@ SqIndex.count@ 1 == and if 0 ret end
        q l.source@ __sqs_table SqSelectSource.table@ let t:SqTable in
            t sq_index_count 1 + for i in
                i if t i 1 - sq_index_at else t.key@ end let ix:SqIndex in
                    ix and-if ix __sqs_sound? end and-if ix.count@ 1 > q.orders@ 0 != or ix 0 sq_key_at SqKey.column@ l.side@ SqSelectNode.col@ == and end if 1 ret end
                end
            end
        end
        # (or another index by another of the conditions)
        l.after@ da_len 1 > and-if q l.source@ __sqs_table SqSelectSource.table@ sq_index_count 1 > end if
            q l.source@ __sqs_table SqSelectSource.table@ let t:SqTable in
                t sq_index_count for i in
                    t i sq_index_at let ix:SqIndex in
                        ix l.index@ != and-if ix __sqs_sound? end and-if
                            ix 0 sq_key_at let k:SqKey in
                                0 0 as SqSelectKey let want one:SqSelectKey in
                                    3 for turn in
                                        one 0 == if q l l.after@ 0 k.column@ k.collation@ as int turn 1 - __sqs_key_for one! end
                                    end
                                    one 0 !=
                                end
                            end
                        end if 1 ret end
                    end
                end
            end
        end
        0
    end
end

# The ON of a table that is not LEFT JOINed leaves out rows as WHERE does: it is one of its
# conditions, and looked at as early, before a LEFT JOIN that stands between too.
[*, q:SqSelect, conds:List(SqSelectNode) | i:int] -> [* | conds:List(SqSelectNode)]
word __sqs_on_too
    let q:SqSelect conds i in
        q i __sqs_table conds da_len let s:SqSelectSource start in
            q s.on@ conds __sqs_split conds!  0 s.on!
            start conds da_len range k in
                conds k da_get as SqSelectNode SqSelectNode.refs@ 2 i shl 1 - _SQS_OUTER bor bnot band if "ON uses a table that comes after it" __sqs_wrong end
            end
        end
        conds
    end
end

# A number that stands in the statement, -1: another thing.
[* | n:SqSelectNode] -> [* | k:int]
word __sqs_plain_number
    let n:SqSelectNode in
        n.op@ SqSelectOp.value == n.value.kind@ SqKind.int == and if n.value.v@ -1 max else -1 end
    end
end

# So many rows are enough, by LIMIT, when each that is found is one of the answer; 0: all are needed,
# or that is not known yet.
[* | q:SqSelect] -> [* | n:int]
word __sqs_few
    let q:SqSelect in
        q.limit@ 0 == q.grouping@ or q.distinct@ or if 0 ret end
        q.limit@ __sqs_plain_number  q.offset@ if q.offset@ __sqs_plain_number else 0 end let take skip in
            take 1 < skip 0 < or take 1000000 > or skip 1000000 > or if 0 else take skip + end
        end
    end
end

# What a row takes when ORDER BY asks for columns of this table only, in the order of one of its indexes or of the
# rowids, and it is read so; 0: it does not.
[*, q:SqSelect, source:int | conds:ptr] -> [* | ns:int]
word __sqs_leads?
    let q:SqSelect source conds in
        q.orders@ SqSelectNode.list@ let n:SqSelectNode in
            while n do
                n.a@ let of:SqSelectNode in
                    while of.op@ SqSelectOp.collate == do of.a@ of! end
                    of.op@ SqSelectOp.column == and-if of.source@ source == end not if 0 ret end
                end
                n.next@ n!
            end
        end
        q source conds __sqs_tried q source __sqs_table SqSelectSource.table@ sq_values_new sq_values_new let l:SqSelectLoop t:SqTable from:SqValues to:SqValues in
            defer from sq_values_free to sq_values_free end
            t sq_index_count 1 + for i in
                i if t i 1 - sq_index_at else t.key@ end let ix:SqIndex in
                    ix if ix __sqs_sound? else i 0 == end if
                        q l ix from to __sqs_range drop
                        q ix __sqs_sorted_by if
                            ix 0 == or-if q source __sqs_table ix __sqs_covers? end if 60 else q source q source __sqs_rows_of __sqs_fetch 100 + end ret
                        end
                    end
                end
            end
        end
        0
    end
end

# With a LIMIT: which part of the rows is looked at (q.share), and the table that is to come first, in the
# order that ORDER BY asks for, -1: none is.  inner: so many tables are before the first LEFT JOIN.
[*, q:SqSelect, conds:ptr | inner:int] -> [* | source:int]
word __sqs_lead
    2 pick SqSelect.arena@ over 8 * arena_alloc let q:SqSelect conds inner order in
        q __sqs_few let few in
            q.outside@ 0 != few 0 == or if -1 ret end
            q 0 __sqs_table SqSelectSource.inner@ if -1 ret end
            0x7fffffffffffffff 1 let sorted all in
                inner for i in
                    inner for k in order k 8 * + -1 ! end  order i !
                    q conds order inner sorted __sqs_order_cost let cost in cost sorted < if cost sorted!  q.expected@ 1 max all! end end
                end
                    few int>float all int>float f/ 1.0 fmin let part:float in
                        q.orders@ 0 == if part q.share! -1 ret end
                        sorted all 200 * + sorted!
                        inner for i in
                            q i __sqs_table SqSelectSource.inner@ if 0 else q i conds __sqs_leads? end let each in each if
                                part q.share!
                                inner for k in order k 8 * + -1 ! end  order i !
                                q conds order inner sorted 2 / 1 max __sqs_order_cost
                                # (its rows in that order)
                                q i __sqs_rows_of int>float part f* q i __sqs_rows_of 2 / 1 max int>float fmin float>int
                                each * + 3 * 2 / sorted < if i ret end
                                1.0 q.share!
                            end end
                        end
                    end
            end
        end
        -1
    end
end

# The rows come in the order that is asked for when the index, whose first q.pins columns
# have one value in all of them, has it: nothing is sorted then.
[*, q:SqSelect | l:SqSelectLoop] -> [*]
word __sqs_as_ordered
    1 over SqSelectLoop.more@ let q:SqSelect l:SqSelectLoop cols k:SqSelectKey in
        l.key@ 0 == if 0 cols! end
        while k do 1 cols+! k.next@ k! end
        cols q.pins!
        q.sources@ da_len 1 != q.groups@ 0 != or if ret end
        q.grouping@ if
            # (the least or greatest value is at an end)
            l.after@ da_len l.conds@ da_len or 0 == q.sums@ da_len 1 == and q.bare@ da_len 0 == and l.ranged@ 0 == and l.index@ 0 != and and-if cols l.index@ SqIndex.keys@ da_len < end if
                q.sums@ 0 da_get let n:SqSelectNode in
                    n.fn@ is? [SqSelectFn.min | SqSelectFn.max] n.list@ 0 != and and-if n.list@ SqSelectNode.op@ SqSelectOp.column == end if
                        l.index@ cols sq_key_at n.list@ let key:SqKey of:SqSelectNode in
                            key.column@ 0 < if of.col@ SQ_ROWID == else key.column@ of.col@ == key.collation@ as int n.by@ __sqs_how == and end if
                                n.fn@ SqSelectFn.max == key.desc@ 0 != != l.back!  1 q.nearest!
                            end
                        end
                    end
                end
            end
            ret
        end
        q.orders@ if
            q l.index@ __sqs_sorted_by let way in way if way 2 == l.back!  0 q.orders! end end
        end
    end
end

# The conditions that the loop's walk sees to are not looked at again: what an index finds is equal.
# (But a column of texts has its index make a text of a number.)
[*, l:SqSelectLoop, side:SqSelectNode | cond:SqSelectNode] -> [*]
word __sqs_seen_to
    let l:SqSelectLoop side:SqSelectNode cond:SqSelectNode in
        l.way@ SqSelectWay.index == side.affinity@ SqAffinity.text as int == and cond.as@ SqAffinity.text as int != and not if
            l.conds@ cond __sqs_without  l.after@ cond __sqs_without
        end
    end
end

# Whether conditions on the table alone find a few rows of it by an index or the rowid.
[*, q:SqSelect, source:int | conds:ptr] -> [* | bool]
word __sqs_found_few?
    let q:SqSelect source conds in
        q source conds __sqs_tried let l:SqSelectLoop in
            q l conds _SQS_OUTER __sqs_reach match
                [3] => 1
                [2] => q l q source __sqs_rows_of __sqs_per 100 <
                [_] => 0
            end
        end
    end
end

# The order in which two tables are best gone over.
[*, q:SqSelect | conds:ptr] -> [* | order:ptr]
word __sqs_turned
    let q:SqSelect conds in
        2 for first in
            q first conds __sqs_found_few? if
                q 1 first - conds __sqs_tried let l:SqSelectLoop in
                    q l conds 1 first shl _SQS_OUTER bor __sqs_reach 2 >= if
                        q.arena@ 16 arena_alloc let order in order first ! order 8 + 1 first - ! order ret end
                    end
                end
            end
        end
        q conds 2 __sqs_best_order
    end
end

# The same for the conditions that say between what the rows are; l.strict.
[* | l:SqSelectLoop] -> [*]
word __sqs_ends_seen_to
    let l:SqSelectLoop in
        1 l.more@ let cols k:SqSelectKey in
            l.key@ 0 == if 0 cols! end
            while k do 1 cols+! k.next@ k! end
            0 l.strict!
            2 for turn in
                turn if l.most@ else l.least@ end let end_:SqSelectKey in
                    end_ if
                        end_.cond@ SqSelectNode.op@ is? [SqSelectOp.gt | SqSelectOp.lt] let strict in
                            l.index@ if
                                strict if l.index@ cols sq_key_at SqKey.desc@ 0 != turn != if 2 else 1 end l.strict+! end
                                l end_.side@ end_.cond@ __sqs_seen_to
                            # (of the rowid it can be a value between two)
                            elif strict not if l end_.side@ end_.cond@ __sqs_seen_to end
                        end
                    end
                end
            end
        end
    end
end

# Makes the loops.
[* | q:SqSelect] -> [*]
word __sqs_plan
    dup SqSelect.sources@ da_len 8 da_new let q:SqSelect count conds in
        defer conds da_free end
        count 0 == if ret end
        q q.where@ conds __sqs_split conds!
        1 count range i in q i __sqs_table SqSelectSource.left@ not if q conds i __sqs_on_too conds! end end
        # a LEFT JOIN is a JOIN when a comparison leaves out its rows of NULLs (the list grows)
        0 let k in
            while k conds da_len < do
                conds k da_get let n:SqSelectNode in
                    n.op@ SqSelectOp.eq >= n.op@ SqSelectOp.is < and if
                        2 for side in
                            side if n.b@ else n.a@ end let c:SqSelectNode in
                                c.op@ SqSelectOp.column == and-if q c.source@ __sqs_table SqSelectSource.left@ end if
                                    q c.source@ __sqs_table 0 SqSelectSource.left!
                                    q conds c.source@ __sqs_on_too conds!
                                end
                            end
                        end
                    end
                end
                1 k+!
            end
        end
        1.0 q.share!  0 q.led!
        1 0 as ptr let inner order in
            # (only those before the first LEFT JOIN go in another order)
            while inner count < and-if q inner __sqs_table SqSelectSource.left@ not end do 1 inner+! end
            count 1 > if q conds inner __sqs_lead else -1 end let lead in
                lead 0 >= if
                    1 q.led!
                    q.arena@ inner 8 * arena_alloc order!
                    inner for i in order i 8 * + -1 ! end  order lead !
                    q conds order inner 0x7fffffffffffffff __sqs_order_cost drop
                elif inner 2 == if q conds __sqs_turned order!
                elif inner 1 > if q conds inner __sqs_best_order order! end
            end
            count for i in q order i inner < and if order i 8 * + @ else i end __sqs_loop drop end
        end
        # each condition is looked at as soon as its tables are on a row
        _SQS_OUTER 0 let before coming in
            count for i in
                q.loops@ i da_get let l:SqSelectLoop in
                    q l.source@ __sqs_table let s:SqSelectSource in
                        1 l.source@ shl let me in
                            q s.on@ l.conds@ __sqs_split l.conds!
                            l.conds@ da_len for k in
                                l.conds@ k da_get SqSelectNode.refs@ before me bor bnot band if "ON uses a table that comes after it" __sqs_wrong end
                            end
                            conds da_len for k in
                                conds k da_get let n:SqSelectNode in
                                    n if n.refs@ before me bor bnot band 0 == if l.after@ n da_push l.after! conds k 0 da_set_at end end
                                end
                            end
                            q l s.left@ if l.conds@ else l.after@ end before __sqs_reach
                            let worth in
                                i 0 == s.inner@ and if
                                    SqSelectWay.rows l.way!
                                    count 1 > if q l __sqs_coming coming! end
                                elif i 0 == if
                                    # (values of the SELECT around this one are not known yet)
                                    0 worth 2 == if l.key@ SqSelectNode.refs@ bor end l.more@ let refs k:SqSelectKey in
                                        while k do k.key@ SqSelectNode.refs@ refs bor refs! k.next@ k! end
                                        l.least@ if l.least@ SqSelectKey.key@ SqSelectNode.refs@ refs bor refs! end
                                        l.most@ if l.most@ SqSelectKey.key@ SqSelectNode.refs@ refs bor refs! end
                                        worth 3 == if SqSelectWay.rowid l.way!
                                        elif worth 2 == if
                                            refs 0 == and-if q.led@ if 1 else q l __sqs_wider? end end not if SqSelectWay.index l.way! end
                                        elif l.ranged@ refs 0 != and and-if l.index@ 0 == or-if s l.index@ __sqs_covers? end or-if l.least@ 0 != l.most@ 0 != and end end if
                                            SqSelectWay.index l.way!
                                        end
                                        l.way@ SqSelectWay.scan == if q l __sqs_limits end
                                        count 1 > if
                                            l.way@ match
                                                [SqSelectWay.rowid] => 1
                                                [SqSelectWay.index] =>
                                                    refs if q l q l.source@ __sqs_rows_of __sqs_per
                                                    else
                                                        q l __sqs_begin_loop
                                                        l.walk@ if l.walk@ _SQS_COUNTED __sqs_about else 1 end 1 max
                                                        q l __sqs_walk_free 0 l.on!
                                                    end
                                                [_] => q l __sqs_coming
                                            end coming!
                                        end
                                    end
                                else
                                    q coming i 1 == and-if q q.loops@ 0 da_get l __sqs_near? end l worth __sqs_cost l.way! s.left@ if coming max end coming! drop
                                    s.left@ not if coming int>float q l me __sqs_passing f* float>int 1 max coming! end
                                end
                                l.way@ SqSelectWay.index != if 0 l.index! 0 l.more! 0 l.ranged! end
                                l.key@ 0 != l.way@ is? [SqSelectWay.index | SqSelectWay.rowid | SqSelectWay.hash] and if
                                    l l.side@ l.cond@ __sqs_seen_to
                                    l.more@ let k:SqSelectKey in while k do l k.side@ k.cond@ __sqs_seen_to k.next@ k! end end
                                end
                                l.ranged@ if l __sqs_ends_seen_to end
                                i 0 == l.way@ SqSelectWay.index == and if q l __sqs_as_ordered end
                                l.way@ is? [SqSelectWay.hash | SqSelectWay.rows] if
                                    # those on this table alone, before its rows are kept
                                    0 l.index!
                                    l.loads@ l.conds@ me __sqs_own l.loads!
                                    s.left@ not if l.loads@ l.after@ me __sqs_own l.loads! end
                                    q.arena@ s.table@ sq_column_count 1 + 8 * arena_zalloc s.slots!
                                    # (a row's first cell is its key)
                                    s.used@ da_len for k in
                                        s.used@ k da_get let col in s.slots@ col 0 < if s.table@ sq_column_count else col end 8 * + k 1 + ! end
                                    end
                                    64 da_new l.rows!
                                    l.way@ SqSelectWay.hash == if q 1 __sqs_table_new l.table!  l.table@ SqSelectTable.how@ l.by@ ! end
                                end
                            end
                            before me bor before!
                        end
                    end
                end
            end
        end
    end
end

# Whether the index has all the columns that are needed.
[*, s:SqSelectSource | ix:SqIndex] -> [* | bool]
word __sqs_covers?
    let s:SqSelectSource ix:SqIndex in
        s.used@ da_len for i in
            s.used@ i da_get SQ_ROWID == s.table@ SqTable.keyed@ not and let there in
                there not if
                    ix.keys@ da_len for j in ix j sq_key_at SqKey.column@ s.used@ i da_get == if 1 there! break end end
                end
                there not if 0 ret end
            end
        end
        1
    end
end

# Whether one of the index's first columns, that have one value in all rows
# (__sqs_range was asked for it last), is this one.
[*, q:SqSelect, ix:SqIndex, of:SqSelectNode | how:int] -> [* | bool]
word __sqs_pinned?
    let q:SqSelect ix:SqIndex of:SqSelectNode how in
        q.pins@ for i in ix i sq_key_at let k:SqKey in k.column@ of.col@ == k.collation@ as int how == and if 1 ret end end end
        0
    end
end

# Whether the index, 0: the table's rowids, has the order that is asked for:
# 1, or 2 from its end; 0: it has not.  (__sqs_range was asked for it last.)
[*, q:SqSelect | ix:SqIndex] -> [* | way:int]
word __sqs_sorted_by
    0 0 let q:SqSelect ix:SqIndex p way in
        q.pins@ p!
        q.orders@ SqSelectNode.list@ let n:SqSelectNode in
            while n do
                # (the term's node has the collation; the column is in it)
                n.a@ let of:SqSelectNode in
                while of.op@ SqSelectOp.collate == do of.a@ of! end
                of.op@ SqSelectOp.column != if 0 ret end
                # (all rows have the same there)
                q.pins@ and-if q ix of n.how@ __sqs_how __sqs_pinned? end if n.next@ n! continue end
                of.col@ SQ_ROWID == n.desc@ 0 != let rowid back in
                    ix if
                        p ix.keys@ da_len >= if 0 ret end
                        ix p sq_key_at let k:SqKey in
                            k.column@ 0 < if rowid else k.column@ of.col@ == k.collation@ as int n.how@ __sqs_how == and end not if 0 ret end
                            back k.desc@ 0 != != back!
                        end
                    elif rowid not if 0 ret end
                    # (where the NULLs are when nothing is said)
                    n.nulls@ if n.nulls@ n.desc@ if 2 else 1 end != if 0 ret end end
                    way back 1 + + 3 == if 0 ret end
                    back 1 + way!
                    rowid if way ret end
                end
                end
                1 p+!  n.next@ n!
            end
        end
        way 1 max
    end
end

# The value of key as the comparison has it, in q.z.  0: it is NULL.
[*, q:SqSelect, key:SqSelectNode, as:int | v:SqValue] -> [* | bool]
word __sqs_compared
    let q:SqSelect key:SqSelectNode as_ v:SqValue in
        q key __sqs_v v __sqs_copy
        v.kind@ SqKind.null == if 0 ret end
        as_ SqAffinity.numeric as int == if v SqAffinity.numeric q.t1@ _sq_apply
        elif as_ SqAffinity.text as int == if q v q.t1@ __sqs_textual end
        1
    end
end

# The value of key is an end of the range, when it is a nearer one than that
# in `to`.  0: it is NULL.  which: 1: the range's first end, 2: its last; strict: the value itself is not in it.
[*, q:SqSelect, key:SqSelectNode, as:int, by:int, to:SqValues, lower:bool, which:int | strict:bool] -> [* | bool]
word __sqs_range_end
    let q:SqSelect key:SqSelectNode as_ by to:SqValues lower which strict in
        q.z.addr as SqValue q.y.addr as SqValue let v:SqValue old:SqValue in
            q key as_ v __sqs_compared not if 0 ret end
            to.count@ if
                to 0 old _sq_value_at
                v old by __sqs_how as SqCollation _sq_order let d in d 0 == strict and if q.strict@ which bor q.strict! end lower if d 0 > else d 0 < end not if 1 ret end end
                to sq_values_clear
            end
            to v _sq_add_value
            q.strict@ 3 which - band strict if which bor end q.strict!
            1
        end
    end
end

# Adds the values of the other list.
[*, q:SqSelect, to:SqValues | more:SqValues] -> [*]
word __sqs_values_add
    let q:SqSelect to:SqValues more:SqValues in
        q.y.addr as SqValue let v:SqValue in more.count@ for i in more i v _sq_value_at to v _sq_add_value end end
    end
end

# A condition that the index's column p has one value: it is added to pins.
[*, q:SqSelect, l:SqSelectLoop, ix:SqIndex, p:int | pins:SqValues] -> [* | bool]
word __sqs_pin
    let q:SqSelect l:SqSelectLoop ix:SqIndex p pins:SqValues in
        ix p sq_key_at let k:SqKey in
            l.after@ da_len for i in
                l.after@ i da_get let n:SqSelectNode in
                    n.op@ SqSelectOp.eq == n.has_sums@ not and k.collation@ as int n.by@ == and if
                        2 for turn in
                            turn if n.b@ n.a@ else n.a@ n.b@ end let side:SqSelectNode key:SqSelectNode in
                                side.op@ SqSelectOp.column == and-if side.source@ l.source@ == side.col@ k.column@ == and key.refs@ 0 == and end
                                and-if side n.as@ __sqs_as_kept? end and-if q key n.as@ q.z.addr as SqValue __sqs_compared end if
                                    pins q.z.addr as SqValue _sq_add_value
                                    # (a column of texts has its index make a text of a number)
                                    side.affinity@ SqAffinity.text as int == n.as@ SqAffinity.text as int != and if 2 else 1 end n.in_range!
                                    1 ret
                                end
                            end
                        end
                    end
                end
            end
        end
        0
    end
end

# What the conditions say of the index, 0: of the rowid (that is in l.low and
# l.high): the ends of the range, in the order of the index.  They begin with
# the values of its first columns that have only one, q.pins of them; then the
# least or greatest of the next one.
# left: how many of the conditions are to be looked at besides.
[*, q:SqSelect, l:SqSelectLoop, ix:SqIndex, from:SqValues | to:SqValues] -> [* | left:int]
word __sqs_range
    let q:SqSelect l:SqSelectLoop ix:SqIndex from:SqValues to:SqValues in
        from sq_values_clear to sq_values_clear
        0 q.pins! 0 q.strict!
        l.after@ da_len for i in l.after@ i da_get as SqSelectNode 0 SqSelectNode.in_range! end
        0 as SqValues let pins:SqValues in
            defer pins if pins sq_values_free end end
            ix if
                l.after@ da_len for i in
                    l.after@ i da_get as SqSelectNode SqSelectNode.op@ SqSelectOp.eq == if sq_values_new pins! break end
                end
                pins if
                    while q.pins@ ix.keys@ da_len < and-if ix q.pins@ sq_key_at SqKey.column@ 0 >= end and-if q l ix q.pins@ pins __sqs_pin end do 1 q.pins+! end
                end
            else
                l.low@ 0x8000000000000000 != if from l.low@ sq_add_int end
                l.high@ 0x7fffffffffffffff != if to l.high@ sq_add_int end
            end
            ix and-if q.pins@ ix.keys@ da_len < end if ix q.pins@ sq_key_at else 0 as SqKey end
            0 0 as SqSelectNode let k:SqKey left of:SqSelectNode in
                l.after@ da_len for i in
                    l.after@ i da_get let n:SqSelectNode in
                        n.in_range@ let known in
                            n.op@ SqSelectOp.lt >= n.op@ SqSelectOp.ge <= and if
                                2 for turn in
                                    turn if n.b@ n.a@ else n.a@ n.b@ end let side:SqSelectNode key:SqSelectNode in
                                        known not side.op@ SqSelectOp.column == and side.source@ l.source@ == and key.refs@ 0 == and if
                                            ix if
                                                k and-if k.column@ side.col@ == k.collation@ as int n.by@ == and end and-if side n.as@ __sqs_as_kept? end if
                                                    n.op@ is? [SqSelectOp.gt | SqSelectOp.ge] turn != let lower in
                                                        q key n.as@ n.by@ lower k.desc@ 0 != != if from 1 else to 2 end lower swap n.op@ is? [SqSelectOp.gt | SqSelectOp.lt] __sqs_range_end if 1 known! side of! end
                                                    end
                                                end
                                            elif side.col@ SQ_ROWID == if q key __sqs_v let v:SqValue in v.kind@ SqKind.int == and-if v.v@ 0x8000000000000000 != v.v@ 0x7fffffffffffffff != and end known! end end
                                        end
                                    end
                                end
                            end
                            known not if 1 left+! end
                            n.op@ SqSelectOp.eq == if n.in_range@ 1 == else known end n.in_range!
                        end
                    end
                end
                # (a value is less than another: it is not NULL then)
                of if
                    k.desc@ if to else from end let low:SqValues in
                        low.count@ 0 == if
                            of.affinity@ SqAffinity.text as int == if low "" sq_add_text else low 0xfff0000000000000 as float sq_add_real end
                        end
                    end
                end
                left
            end
            q.pins@ if
                2 for turn in
                    turn if to else from end let edge:SqValues in
                        # (one value may come after them)
                        edge.count@ let more in
                            more if edge 0 q.z.addr as SqValue _sq_value_at q.z.addr as SqValue q.t1@ __sqs_aside end
                            edge sq_values_clear
                            q edge pins __sqs_values_add
                            more if edge q.z.addr as SqValue _sq_add_value end
                        end
                    end
                end
            end
        end
    end
end

# About how much of the tree is before the walk's row, of 2^20.
[* | c:SqRows] -> [* | part:int]
word __sqs_spot
    0.0 1.0 let c:SqRows sum:float each:float in
        c.depth@ 1 + for d in
            d c.page@[] as SqPage SqPage.cells@ 1 + int>float let n:float in
                each n f/ each!
                sum each d c.at@[] int>float f* f+ sum!
            end
        end
        sum 1048576.0 f* float>int 0 max 1048576 min
    end
end

# About how much of the rows are in the range, of 2^20.
[*, q:SqSelect, l:SqSelectLoop, ix:SqIndex, from:SqValues | to:SqValues] -> [* | part:int]
word __sqs_share
    let q:SqSelect l:SqSelectLoop ix:SqIndex from:SqValues to:SqValues in
        0 1048576 let low high in
            q l.source@ __sqs_table SqSelectSource.table@ let t:SqTable in
                2 for turn in
                    turn if to else from end let edge:SqValues in
                        edge.count@ if
                            q.db@ ix and-if ix t.key@ != end if ix.name@ sq_rows_by else t.name@ sq_rows end let c:SqRows in
                                defer c sq_rows_free end
                                turn if c edge sq_to sq_reverse else c edge sq_from end sq_next not if 0 ret end
                                c __sqs_spot turn if high! else low! end
                            end
                        end
                    end
                end
            end
            high low - 1 max
        end
    end
end

# Whether the index, 0: the table's rowids, has the rows of each group one
# after the other, the groups in their order, and in each the rows as the
# table has them.
[*, q:SqSelect, s:SqSelectSource | ix:SqIndex] -> [* | bool]
word __sqs_grouped_by?
    let q:SqSelect s:SqSelectSource ix:SqIndex in
        q.groups@ SqSelectNode.count@ let n in
            q.groups@ SqSelectNode.list@ 0 let of:SqSelectNode i in
                while of do
                    of let at_:SqSelectNode in
                        while at_.op@ SqSelectOp.collate == do at_.a@ at_! end
                        at_.op@ SqSelectOp.column != if 0 ret end
                        ix if
                            i ix.keys@ da_len >= if 0 ret end
                            ix i sq_key_at let k:SqKey in k.column@ at_.col@ == k.collation@ as int of.how@ __sqs_how == and k.desc@ 0 == and not if 0 ret end end
                        elif at_.col@ SQ_ROWID == n 1 == and not if 0 ret end
                    end
                    1 i+!  of.next@ of!
                end
            end
            ix 0 == if 1 ret end
            ix.keys@ da_len n == if 1 ret end
            s ix __sqs_covers? if 1 ret end
            q ix __sqs_loose? not
        end
    end
end

# Adds the values that the condition has for the column of its first comparison, each as that
# takes it, to the das: x IN (1, 2), x IN (SELECT ...), x = 1, and such with OR between them.
# side: that column, 0: none yet; by: how it is compared.  0: it is another condition, or its
# values are not known before the rows are.
[*, q:SqSelect, l:SqSelectLoop, n:SqSelectNode, side:SqSelectNode, by:int | rows:List(SqSelectRow)] -> [*, side:SqSelectNode, by:int, rows:List(SqSelectRow) | bool]
word __sqs_each_of
    let q:SqSelect l:SqSelectLoop n:SqSelectNode side:SqSelectNode by rows:List(SqSelectRow) in
        n.op@ SqSelectOp.or == if
            q l n.a@ side by rows __sqs_each_of let ok in rows! by! side! ok not if side by rows 0 ret end end
            q l n.b@ side by rows __sqs_each_of ret
        end
        n.has_sums@ n.op@ is? [SqSelectOp.eq | SqSelectOp.among] not or n.no@ or if side by rows 0 ret end
        2 for turn in
            turn n.op@ SqSelectOp.among == and if break end
            turn if n.b@ n.a@ else n.a@ n.b@ end let of:SqSelectNode key:SqSelectNode in
                of.op@ SqSelectOp.column == and-if of.source@ l.source@ == end and-if
                    side if of.col@ side.col@ == by n.by@ == and else 1 end
                end and-if of n.as@ __sqs_as_kept? end and-if
                    # (an index of texts makes a text of a number: such are not equal)
                    of.affinity@ SqAffinity.text as int == n.as@ SqAffinity.text as int != and not
                end if
                    of side! n.by@ by!
                    n.op@ SqSelectOp.eq == if
                        key.refs@ if side by rows 0 ret end
                        q rows key n.as@ __sqs_each_add rows!
                    elif n.inner@ 0 == if
                        n.list@ let arg:SqSelectNode in
                            while arg do
                                arg.refs@ if side by rows 0 ret end
                                q rows arg n.as@ __sqs_each_add rows!
                                arg.next@ arg!
                            end
                        end
                    else
                        # (not when it takes a value from the row: that is not known before)
                        n.inner@ SqSelect.given@ da_len if side by rows 0 ret end
                        q n __sqs_answered let i:SqSelect in
                            i __sqs_nothing? if side by rows 1 ret end
                            i.set@ let t:SqSelectTable in
                                t.room@ for k in t.slots@ k 16 * + 8 + @ as SqSelectRow let row:SqSelectRow in row if rows row da_push rows! end end end
                            end
                        end
                    end
                    side by rows 1 ret
                end
            end
        end
        side by rows 0
    end
end

# One more, unless it is NULL.
[*, q:SqSelect, rows:List(SqSelectRow), key:SqSelectNode | as:int] -> [* | rows:List(SqSelectRow)]
word __sqs_each_add
    let q:SqSelect rows:List(SqSelectRow) key:SqSelectNode as_ in
        q key as_ q.z.addr as SqValue __sqs_compared if rows q q.arena@ q.z.addr 1 __sqs_keep da_push else rows end
    end
end

# The values in the order of the index's first column, each once.
[*, q:SqSelect, rows:List(SqSelectRow), by:int | desc:bool] -> [* | rows:List(SqSelectRow)]
word __sqs_each_sort
    let q:SqSelect rows:List(SqSelectRow) by desc in q.arena@ SqSelectTerm.size arena_zalloc as SqSelectTerm let t:SqSelectTerm in
        by __sqs_how t.how!  desc t.desc!
        rows t 1 __sqs_sort let s:SqSelectSort in
            q s SQ_SELECT_ALL __sqs_sort_step drop
            s __sqs_sort_free
        end
        0 let n in
            rows da_len for i in
                rows i da_get let row:SqSelectRow in
                    n 0 == or-if row __sqs_cells as SqValue rows n 1 - da_get __sqs_cells as SqValue by __sqs_how as SqCollation _sq_order end if rows n row da_set_at 1 n+! end
                end
            end
            rows n da_truncate
        end
    end end
end

# About how many rows the index, 0: the rowids, has of all those values: some are tried,
# no more than `most` rows of one counted.
[*, q:SqSelect, t:SqTable, ix:SqIndex, rows:List(SqSelectRow) | most:int] -> [* | n:int]
word __sqs_each_rows
    let q:SqSelect t:SqTable ix:SqIndex rows:List(SqSelectRow) most in
        rows da_len let all in
            ix 0 == all 0 == or if all ret end
            sq_values_new q.db@ ix t.key@ != if ix.name@ sq_rows_by else t.name@ sq_rows end let key:SqValues c:SqRows in
                defer key sq_values_free c sq_rows_free end
                0 0 all 8 min let sum seen tries in
                    tries for i in
                        key sq_values_clear
                        key rows i all * tries / da_get __sqs_cells as SqValue _sq_add_value
                        c sq_rewind key sq_only most sq_skip sum+!  1 seen+!
                    end
                    sum all * seen /
                end
            end
        end
    end
end

# One side of an `or`: the values to look for, and the index that has them.
struct SqSelectSide
    field index SqIndex*        # 0: they are rowids
    field rows List(SqSelectRow)
end

# The sides of the `or`, each with the index that has the fewest rows of it, are added to the
# das; about how many rows they are, -1: one of them can be looked for in no index.  Of an
# `and` one half is enough: the whole condition is looked at again for each row.
[*, q:SqSelect, l:SqSelectLoop, t:SqTable, n:SqSelectNode, sides:List(SqSelectSide) | total:int] -> [*, sides:List(SqSelectSide) | found:int]
word __sqs_sides_of
    let q:SqSelect l:SqSelectLoop t:SqTable n:SqSelectNode sides:List(SqSelectSide) total in
        n.op@ is? [SqSelectOp.or | SqSelectOp.and] n.no@ not and if
            sides da_len let start in
                q l t n.a@ sides total __sqs_sides_of let a in sides!
                    n.op@ SqSelectOp.or == if
                        a 0 < if sides -1 ret end
                        q l t n.b@ sides total __sqs_sides_of let b in sides! sides b 0 < if -1 else a b + end end
                        ret
                    end
                    sides da_len let middle in
                        q l t n.b@ sides total __sqs_sides_of let b in sides!
                            b 0 < if sides middle da_truncate a ret end
                            a 0 >= a b <= and if sides middle da_truncate a ret end
                            sides da_len middle - for i in sides start i + sides middle i + da_get da_set_at end
                            sides start sides da_len middle - + da_truncate b
                        end
                    end
                end
            end
            ret
        end
        q l n 0 as SqSelectNode 0 8 da_new as List(SqSelectRow) __sqs_each_of let side:SqSelectNode by rows:List(SqSelectRow) ok in
            ok not if rows da_free sides -1 ret end
            rows da_len 0 == if rows da_free sides 0 ret end
            0 as SqIndex -1 let best:SqIndex least in
                side.col@ SQ_ROWID == if
                    rows da_len least!
                    rows foreach let row:SqSelectRow in row __sqs_cells as SqValue let v:SqValue in v.kind@ SqKind.int != if -1 least! end end end end
                else
                    t sq_index_count t.key@ 0 != + for k in
                        k t sq_index_count < if t k sq_index_at else t.key@ end let ix:SqIndex in
                            ix __sqs_sound? and-if ix 0 sq_key_at let key:SqKey in key.column@ side.col@ == key.collation@ as int by == and end end if
                                q t ix rows total 8 / 1000 max __sqs_each_rows let found in
                                    least 0 < found least < or if found least! ix best! end
                                end
                            end
                        end
                    end
                end
                least 0 < if rows da_free sides -1 ret end
                q.arena@ SqSelectSide.size arena_zalloc as SqSelectSide let one:SqSelectSide in
                    best one.index! rows one.rows!
                    sides one da_push least
                end
            end
        end
    end
end

# The rowids of the rows that the sides have, in their order and each once.
[*, q:SqSelect, t:SqTable | sides:List(SqSelectSide)] -> [* | rows:List(SqSelectRow)]
word __sqs_side_rows
    64 da_new let q:SqSelect t:SqTable sides:List(SqSelectSide) ids in
        defer ids da_free end
        sides foreach let one:SqSelectSide in
            one.index@ let ix:SqIndex in
                ix 0 == if
                    one.rows@ foreach let row:SqSelectRow in ids row __sqs_cells as SqValue SqValue.v@ da_push ids! end end
                else
                    sq_values_new q.db@ ix.name@ sq_rows_by let key:SqValues c:SqRows in
                        defer key sq_values_free c sq_rows_free end
                        one.rows@ foreach let row:SqSelectRow in
                            key sq_values_clear
                            key row __sqs_cells as SqValue _sq_add_value
                            c sq_rewind key sq_only drop
                            while c sq_next do ids c sq_rowid da_push ids! end
                        end end
                    end
                end
            end
        end end
        ids da_sort drop
        ids da_len da_new as List(SqSelectRow) q.z.addr as SqValue let rows:List(SqSelectRow) v:SqValue in
            SqKind.int v.kind!
            ids da_len for i in
                ids i da_get let id in
                    i 0 == or-if ids i 1 - da_get id != end if id v.v! rows q q.arena@ v 1 __sqs_keep da_push rows! end
                end
            end
            rows
        end
    end
end

# The same of a table WITHOUT ROWID: the values of its key.
[*, q:SqSelect, t:SqTable | sides:List(SqSelectSide)] -> [* | rows:List(SqSelectRow)]
word __sqs_side_keys
    64 da_new as List(SqSelectRow) 2 pick SqTable.key@ dup SqIndex.count@ let q:SqSelect t:SqTable sides:List(SqSelectSide) rows:List(SqSelectRow) pk:SqIndex n in
        q.arena@ n SqValue.size * arena_zalloc let cells in
            sides foreach let one:SqSelectSide in
                sq_values_new one.index@ t.key@ == if q.db@ t.name@ sq_rows else q.db@ one.index@ SqIndex.name@ sq_rows_by end let key:SqValues c:SqRows in
                    defer key sq_values_free c sq_rows_free end
                    one.rows@ foreach let row:SqSelectRow in
                        key sq_values_clear
                        key row __sqs_cells as SqValue _sq_add_value
                        c sq_rewind key sq_only drop
                        while c sq_next do
                            n for i in c pk i sq_key_at SqKey.column@ cells i __sqs_cell _sq_get_to end
                            rows q q.arena@ cells n __sqs_keep da_push rows!
                        end
                    end end
                end
            end end
        end
        q.arena@ n SqSelectTerm.size * arena_zalloc let terms in
            n for i in
                terms i SqSelectTerm.size * + as SqSelectTerm let w:SqSelectTerm in
                    pk i sq_key_at let k:SqKey in i w.cell! k.collation@ as int w.how! k.desc@ w.desc! end
                end
            end
            rows terms n __sqs_sort let s:SqSelectSort in
                q s SQ_SELECT_ALL __sqs_sort_step drop
                s __sqs_sort_free
            end
        end
        0 let m in
            rows foreach let row:SqSelectRow in
                0 let apart in
                    m if
                        rows m 1 - da_get let last:SqSelectRow in
                            n for i in row __sqs_cells i __sqs_cell last __sqs_cells i __sqs_cell SqCollation.binary _sq_order if 1 apart! break end end
                        end
                    else 1 apart! end
                    apart if rows m row da_set_at 1 m+! end
                end
            end end
            rows m da_truncate
        end
    end
end

# The same as __sqs_by_each for a condition of several columns (x = 1 OR y = 2): each side is
# looked for in an index of its own, and the rows of all are read by their rowids (or their keys).
[*, q:SqSelect, l:SqSelectLoop, t:SqTable, n:SqSelectNode, total:int | cost:int] -> [* | bool]
word __sqs_by_either
    let q:SqSelect l:SqSelectLoop t:SqTable n:SqSelectNode total cost in
        t.key@ and-if t.key@ __sqs_sound? not end if 0 ret end
        q l t n 4 da_new as List(SqSelectSide) total __sqs_sides_of let sides:List(SqSelectSide) found in
            defer sides foreach SqSelectSide.rows@ da_free end sides da_free end
            found 0 < or-if found 27000 * q.orders@ if found 500 * + end total / cost >= end if 0 ret end
            SQ_SELECT_NONE l.as!
            t.key@ if
                SqSelectWay.index l.way!  t.key@ l.index!
                q t sides __sqs_side_keys l.each!
                q SqSelectOp.value "" __sqs_named l.key!
                t.key@ SqIndex.count@ l.wide!
                0 as SqSelectKey let before:SqSelectKey in
                    l.wide@ 1 - for
                        q.arena@ SqSelectKey.size arena_zalloc as SqSelectKey let k:SqSelectKey in
                            q SqSelectOp.value "" __sqs_named dup k.key! k.cond!
                            before if k before.next! else k l.more! end
                            k before!
                        end
                    end
                end
                1 ret
            end
            SqSelectWay.rowid l.way!  0 as SqIndex l.index!
            q t sides __sqs_side_rows l.each!
            q SqSelectOp.value "" __sqs_named l.key!
            # (the condition stays: a side may be one half of an `and`)
            1
        end
    end
end

# Whether the first loop should look its rows up by the values that a condition has (x IN (1, 2)): it
# does so then.  cost: what the best other way takes, a walk over the whole table is 1000 (__sqs_shorter).
[*, q:SqSelect, l:SqSelectLoop, t:SqTable | cost:int] -> [* | bool]
word __sqs_by_each
    let q:SqSelect l:SqSelectLoop t:SqTable cost in
        # (the first row of a group gives its columns, and there are no first ones then)
        q.grouping@ if
            q.groups@ if q 0 as SqIndex __sqs_loose? else q.bare@ da_len or-if 0 q.sums@ da_len for i in q.sums@ i da_get SqSelectNode.fn@ SqSelectFn.concat == or end end end if 0 ret end
        end
        q l.source@ __sqs_table 0 let s:SqSelectSource total in
            l.after@ da_len for i in
                l.after@ i da_get let n:SqSelectNode in
                    n.op@ is? [SqSelectOp.or | SqSelectOp.among] if
                        q l n 0 as SqSelectNode 0 8 da_new as List(SqSelectRow) __sqs_each_of let side:SqSelectNode by rows:List(SqSelectRow) ok in
                            total 0 == if q l.source@ __sqs_rows_of 1 max total! end
                            # (looking one up takes as long as some fifteen rows of a walk)
                            ok and-if rows da_len 15000 * total / cost < end if
                                side.col@ SQ_ROWID == if 0 else t sq_index_count 1 + end let count in
                                    count 1 max for k in
                                        count 0 == if 0 as SqIndex elif k if t k 1 - sq_index_at else t.key@ end let ix:SqIndex in
                                            count 0 == or-if ix and-if ix __sqs_sound? end and-if ix 0 sq_key_at let key:SqKey in key.column@ side.col@ == key.collation@ as int by == and end end end if
                                                q rows by ix if ix 0 sq_key_at SqKey.desc@ 0 != else 0 end __sqs_each_sort rows!
                                                q t ix rows total 8 / 1000 max __sqs_each_rows let found in
                                                    rows da_len 15000 * found ix 0 == if 0 elif s ix __sqs_covers? if 1000 else 25000 end * +
                                                    q.orders@ if found 500 * + end total / cost < if
                                                        ix if SqSelectWay.index else SqSelectWay.rowid end l.way!  ix l.index!
                                                        rows l.each!  side l.side!  SQ_SELECT_NONE l.as!  by l.by!
                                                        q SqSelectOp.value "" __sqs_named l.key!
                                                        l.after@ n __sqs_without
                                                        1 ret
                                                    end
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                            rows da_free
                        end
                    end
                    n.op@ SqSelectOp.or == if
                        total 0 == if q l.source@ __sqs_rows_of 1 max total! end
                        q l t n total cost __sqs_by_either if 1 ret end
                    end
                end
            end
        end
        0
    end
end

# Whether an answer has more of a group than its keys and what is the same in
# whatever order its rows come.
[*, q:SqSelect | ix:SqIndex] -> [* | bool]
word __sqs_loose?
    let q:SqSelect ix:SqIndex in
        q.sums@ da_len for i in q.sums@ i da_get SqSelectNode.fn@ SqSelectFn.concat == if 1 ret end end
        q.bare@ da_len for i in
            q.bare@ i da_get SqSelectNode.col@ let col in
                0 let key in
                    q.groups@ SqSelectNode.list@ let of:SqSelectNode in
                        while of do
                            of let at_:SqSelectNode in while at_.op@ SqSelectOp.collate == do at_.a@ at_! end at_.col@ col == if 1 key! end end
                            of.next@ of!
                        end
                    end
                    key not if 1 ret end
                end
            end
        end
        0
    end
end

# Whether the first loop's index has equal values of a count(DISTINCT x), sum
# or avg one after the other, all rows being one group.
[*, q:SqSelect | n:SqSelectNode] -> [* | bool]
word __sqs_in_order?
    let q:SqSelect n:SqSelectNode in
        q.groups@ q.loops@ da_len 0 == or n.fn@ SqSelectFn.counted == n.fn@ SqSelectFn.sum >= n.fn@ SqSelectFn.avg <= and or not or if 0 ret end
        q.loops@ 0 da_get n.list@ let l:SqSelectLoop of:SqSelectNode in
            l.way@ SqSelectWay.scan == l.index@ and of.op@ SqSelectOp.column == and and-if of.source@ l.source@ == end not if 0 ret end
            l.index@ 0 sq_key_at let k:SqKey in k.column@ of.col@ == k.collation@ as int n.by@ __sqs_how == and end
        end
    end
end

# Whether the only table is read in the order of an index that begins with the columns of a
# SELECT DISTINCT, in whatever order.
[* | q:SqSelect] -> [* | bool]
word __sqs_seen_near?
    let q:SqSelect in
        q.loops@ da_len 1 == q.grouping@ 0 == and not if 0 ret end
        q.loops@ 0 da_get let l:SqSelectLoop in
            l.way@ SqSelectWay.scan == l.index@ and not if 0 ret end
            l.index@ SqIndex.keys@ da_len q.width@ < if 0 ret end
            q.width@ for i in
                l.index@ i sq_key_at q.results@ SqSelectNode.list@ 0 let k:SqKey n:SqSelectNode found in
                    while n do
                        n.op@ SqSelectOp.column == and-if n.col@ k.column@ == n.how@ __sqs_how k.collation@ as int == and end if 1 found! break end
                        n.next@ n!
                    end
                    found not if 0 ret end
                end
            end
        end
        1
    end
end

# The least or greatest value of a column is at an end of its index.
[*, q:SqSelect, l:SqSelectLoop | t:SqTable] -> [* | done:bool]
word __sqs_nearest
    let q:SqSelect l:SqSelectLoop t:SqTable in
        q.sums@ 0 da_get let n:SqSelectNode in
            n.fn@ is? [SqSelectFn.min | SqSelectFn.max] n.list@ 0 != and not if 0 ret end
            n.list@ let of:SqSelectNode in
                of.op@ SqSelectOp.column != if 0 ret end
                sq_values_new sq_values_new let from:SqValues to:SqValues in
                    defer from sq_values_free to sq_values_free end
                    t sq_index_count 1 + for i in
                        i if t i 1 - sq_index_at else t.key@ end let ix:SqIndex in
                            ix if ix __sqs_sound? else i 0 == end and-if q l ix from to __sqs_range 0 == end if
                                n.fn@ SqSelectFn.max == let back in
                                    # (the column comes after those that have one value)
                                    ix if
                                        q.pins@ ix.keys@ da_len <
                                        and-if ix q.pins@ sq_key_at let k:SqKey in k.desc@ 0 != back != back! k.column@ of.col@ == k.collation@ as int n.by@ __sqs_how == and end end
                                    else of.col@ SQ_ROWID == end if
                                        q l ix from to back __sqs_take
                                        1 q.nearest!
                                        1 ret
                                    end
                                end
                            end
                        end
                    end
                end
                0
            end
        end
    end
end

# The loop goes by this index, 0: by the rowids.  (__sqs_range was asked for
# it last.)
[*, q:SqSelect, l:SqSelectLoop, ix:SqIndex, from:SqValues, to:SqValues | back:bool] -> [*]
word __sqs_take
    let q:SqSelect l:SqSelectLoop ix:SqIndex from:SqValues to:SqValues back in
        ix l.index!  back l.back!  ix if q.strict@ else 0 end l.strict!
        0 let left in
            l.after@ da_len for i in
                l.after@ i da_get let n:SqSelectNode in n.in_range@ not if l.after@ left n da_set_at 1 left+! end end
            end
            l.after@ left da_truncate drop
        end
        ix if
            0x8000000000000000 l.low!  0x7fffffffffffffff l.high!
            from.count@ if sq_values_new l.from!  q l.from@ from __sqs_values_add end
            to.count@ if sq_values_new l.to!  q l.to@ to __sqs_values_add end
        end
    end
end

# Whether only the number of all the rows of one table is asked for.
[*, q:SqSelect | l:SqSelectLoop] -> [* | bool]
word __sqs_counting?
    let q:SqSelect l:SqSelectLoop in
        q.loops@ da_len 1 == q.grouping@ 0 != and q.groups@ 0 == and q.sums@ da_len 0 > and q.bare@ da_len 0 == and
        l.way@ is? [SqSelectWay.scan | SqSelectWay.rows] and l.after@ da_len l.conds@ da_len or l.loads@ da_len or 0 == and not if 0 ret end
        q.sums@ da_len for i in q.sums@ i da_get let n:SqSelectNode in n.fn@ SqSelectFn.counted == n.list@ 0 == and not if 0 ret end end end
        1
    end
end

# Whether a SELECT inside looks its rows up by a column of this one whose values are in no order when the only table
# is read by this index, 0: by its rowids.
[*, q:SqSelect | ix:SqIndex] -> [* | bool]
word __sqs_inner_far?
    let q:SqSelect ix:SqIndex in
        q.inners@ da_len for i in
            q.inners@ i da_get let inner:SqSelect in
                inner.loops@ da_len 0 != and-if
                    inner.loops@ 0 da_get let l:SqSelectLoop in
                        l.way@ is? [SqSelectWay.index | SqSelectWay.rowid] l.key@ 0 != and and-if l.key@ SqSelectNode.op@ SqSelectOp.outer == end and-if
                            l.key@ SqSelectNode.outer@ let of:SqSelectNode in
                                of.op@ SqSelectOp.column == and-if of.col@ ix if ix 0 sq_key_at SqKey.column@ -1 max else SQ_ROWID end != end
                            end
                        end
                    end
                end if 1 ret end
            end
        end
        0
    end
end

# Which part of the rows, of 2^20, is likely read until `few` are found that the conditions leave, those
# of a range aside; more than that when it is not sure.  part: how many there are in the range.
[*, part:int, q:SqSelect, l:SqSelectLoop | few:int] -> [* | part:int]
word __sqs_first_part
    1 2 pick SqSelectLoop.source@ shl let part q:SqSelect l:SqSelectLoop few me in
        q l.source@ __sqs_rows_of let all in
            # (finding out takes as long as some thousand rows)
            all part * 2097152000 < if 1048576 ret end
            l.after@ da_len for i in l.after@ i da_get let n:SqSelectNode in n.in_range@ not n.refs@ me != and if 1048576 ret end end end
            few int>float all int>float q l me __sqs_passing f* f/ 4.0 f* 1.0 fmin 1048576.0 f* float>int
        end
    end
end

# How the first table is read when none of its rows is looked for by a value:
# from its start, or by an index that has a range of the rows, all that is
# needed of them, or their order.  Each way is given what it is thought to
# cost; a row of the table is 1000.
[* | q:SqSelect] -> [*]
word __sqs_shorter
    let q:SqSelect in
        q.loops@ da_len 0 == if ret end
        q.loops@ 0 da_get let l:SqSelectLoop in
            q l __sqs_counting? q.counting!
            l.way@ SqSelectWay.scan != if ret end
            q.loops@ da_len 1 == q l.source@ __sqs_table let one s:SqSelectSource in s.table@ let t:SqTable in
                one q.grouping@ and q.groups@ 0 == and q.sums@ da_len 0 > and if
                    q.sums@ da_len 1 == if q l t __sqs_nearest if ret end end
                end
                sq_values_new sq_values_new let from:SqValues to:SqValues in
                    defer from sq_values_free to sq_values_free end
                    0x7fffffffffffffff 0 as SqIndex 0 q __sqs_few let least best:SqIndex best_way few in
                        # (then those whose first rows may be enough, when that is worth finding out)
                        0 t sq_index_count 1 + let maybe count in count 2 * for turn in
                            turn count % let i in
                            turn count == maybe 0 == or-if q l.source@ __sqs_rows_of int>float least int>float f* 2000000.0 f< end and if break end
                            i if t i 1 - sq_index_at else t.key@ end let ix:SqIndex in
                                i 0 == ix 0 == and if 1 elif ix __sqs_sound? if 1 else i 0 == end if
                                    q l ix from to __sqs_range 0 let left way in
                                        # 1: the rows come in the order that is wanted, 2: from the end, 0: not
                                        1 let needs in
                                            one not if q.led@ if q ix __sqs_sorted_by way! else 0 needs! end
                                            elif q.groups@ if
                                                q s ix __sqs_grouped_by? way!
                                                way q.orders@ 0 != and q.limit@ 0 != and if
                                                    q ix __sqs_sorted_by 2 == if q ix __sqs_loose? not if 2 way! end end
                                                end
                                            elif q.grouping@ if 0 needs!
                                            elif q.orders@ if q ix __sqs_sorted_by way!
                                            else 0 needs! end
                                            ix if ix __sqs_sound? not if 0 way! end end
                                            t sq_column_count ix if ix.keys@ da_len else 0 end let columns keys in
                                                i 0 == if 1000
                                                elif s ix __sqs_covers? if keys columns < if 1000 keys 1 + * columns 1 + / 250 max 900 min else 1000 end
                                                else 25000 end
                                                let each in
                                                    # few rows are read when the first ones are enough
                                                    one q.limit@ 0 != and left 0 == and q.having@ 0 == and q.distinct@ 0 == and q.groups@ 0 != q.grouping@ 0 == or and and-if
                                                        q.orders@ if way and-if q ix __sqs_sorted_by way == end
                                                        elif needs if way
                                                        else 1 end
                                                    end if each 1000 / 1 +
                                                    else
                                                        from.count@ to.count@ or if q l ix from to __sqs_share else 1048576 end
                                                        # (few of those rows are read when they come in the order that is wanted)
                                                        q.orders@ 0 != way 0 != and q.grouping@ 0 == and one and few 0 != and if
                                                            turn count >= if dup q l few __sqs_first_part min else 1 maybe! end
                                                        end
                                                        let part in
                                                        # (rows of the next table are looked up in some order or in none)
                                                        one not if q.loops@ 1 da_get let next:SqSelectLoop in
                                                            next.way@ is? [SqSelectWay.index | SqSelectWay.rowid] if next l ix __sqs_keys_from? not if q next.source@ q next.source@ __sqs_rows_of __sqs_fetch 10 * each+! end end
                                                        end end
                                                            # (so are those of a SELECT inside)
                                                            q ix __sqs_inner_far? if left 1 > if 1000 else 4000 end each+! end
                                                            part each * needs way 0 == and if part 500 * + end 1048576 /
                                                        end
                                                    end
                                                    # (the first rows of a range are surely nearer)
                                                    turn count >= if 30 max end
                                                    q.led@ way 0 == and if drop 0x7ffffffffffffffe end
                                                    let cost in cost least < if cost least! ix best! way best_way! end end
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                            end
                        end end
                        least 2 > q.led@ 0 == and and-if q l t least __sqs_by_each end if ret end
                        q l best from to __sqs_range drop
                        q l best from to best_way 2 == __sqs_take
                        one q.led@ or best_way 0 != and if
                            q.groups@ if 1 q.in_order! end
                            q.orders@ if q best __sqs_sorted_by best_way == if 0 q.orders! end end
                        end
                    end
                end
            end end
        end
    end
end

# ---------------------------------------------------------------------------
#  Running
# ---------------------------------------------------------------------------

[*, q:SqSelect | l:SqSelectLoop] -> [*]
word __sqs_walk_free
    let q:SqSelect l:SqSelectLoop in
        l.walk@ if l.walk@ sq_rows_free 0 l.walk! q l.source@ __sqs_table let s:SqSelectSource in 0 s.walk! 1 s.walks+! end end
    end
end

# Frees the walks when all is read.  Those of a SELECT inside that look rows up stay: the
# next values are looked for from where they are.
[* | q:SqSelect] -> [*]
word __sqs_walks_end
    let q:SqSelect in
        q.loops@ da_len for i in
            q.loops@ i da_get let l:SqSelectLoop in
                q.outside@ 0 != l.way@ is? [SqSelectWay.index | SqSelectWay.rowid] and l.each@ 0 == and not if q l __sqs_walk_free end
            end
        end
    end
end

[* | l:SqSelectLoop] -> [*]
word __sqs_place_free let l:SqSelectLoop in l.place@ if l.place@ sq_values_free 0 l.place! end end end

# Forgets how the statement is answered and all that was found.
[* | q:SqSelect] -> [*]
word __sqs_clear
    let q:SqSelect in
        q.loops@ da_len for i in
            q.loops@ i da_get let l:SqSelectLoop in
                q l __sqs_walk_free  l __sqs_place_free
                l.keys@ if l.keys@ sq_values_free end
                l.from@ if l.from@ sq_values_free end
                l.to@ if l.to@ sq_values_free end
                l.conds@ da_free l.after@ da_free l.loads@ da_free
                l.each@ if l.each@ da_free end
                # (they can be the rows of the SELECT in FROM themselves)
                l.rows@ if q l.source@ __sqs_table SqSelectSource.inner@ let i:SqSelect in i and-if i.rows@ l.rows@ == end not if l.rows@ da_free end end end
                l.table@ __sqs_table_free
            end
        end
        q.sums@ da_len for i in q.sums@ i da_get let n:SqSelectNode in n.table@ __sqs_table_free n.numbers@ __sqs_table_free end end
        q.seen_rows@ __sqs_table_free  q.group_table@ __sqs_table_free  q.set@ __sqs_table_free
        q.kept@ if q.kept@ arena_free 0 q.kept! end
        q.bufs@ da_len for i in q.bufs@ i da_get strbuf_free end
        q.sort@ __sqs_sort_free
        q.loops@ da_clear drop  q.bufs@ da_clear drop
        q.bare@ da_clear drop  q.group_list@ da_clear drop  q.rows@ da_clear drop
        q.store@ arena_reset drop  q.keep@ arena_reset drop
    end
end

# Forgets the statement too.
[* | q:SqSelect] -> [*]
word __sqs_drop
    let q:SqSelect in
        q __sqs_clear
        q.sources@ da_len for i in
            q i __sqs_table let s:SqSelectSource in
                s.used@ if s.used@ da_free end
                s.inner@ s.table@ and if s.table@ let t:SqTable in t.columns@ da_free t.indexes@ da_free end end
            end
        end
        q.inners@ da_len for i in q.inners@ i da_get sq_select_free end
        q.inners@ da_clear drop  q.given@ da_clear drop  q.asks@ da_clear drop
        q.image@ if q.image@ hfree 0 q.image! end
        0 q.set! 0 q.nulls! 0 q.kept_used! 0 q.loaded! 0 q.fresh! 0 q.order_terms! 0 q.group_terms!
        q.sources@ da_clear drop  q.sums@ da_clear drop
        q.names@ strlist_free strlist_new q.names!
        q.arena@ arena_reset drop
        0 q.sort! 0 q.seen_rows! 0 q.seen_last! 0 q.gathers! 0 q.seen_near! 0 q.bar! 0 q.much! 0 q.group_table! 0 q.in_order! 0 q.group_on! 0 q.used! 0 q.nodes! 0 q.asked!
        0 q.distinct! 0 q.results! 0 q.where! 0 q.groups! 0 q.having! 0 q.orders! 0 q.limit! 0 q.offset!
        0 q.grouping! 0 q.left! 0 q.level! 0 q.loading! 0 q.skip! 0 q.given_out! 0 q.out! 0 q.at! 0 q.counting! 0 q.nearest! 0 q.capped! 0 q.cut_off! 0 q.seen!
        -1 q.first_of! -1 q.take!  SqSelectPhase.begin q.phase!
    end
end

[* | own q:SqSelect] -> [*]
word sq_select_free
    let q:SqSelect in
        q __sqs_drop
        q.held@ if q.db@ sq_release end
        q.loops@ da_free q.sources@ da_free q.sums@ da_free q.bufs@ da_free q.bare@ da_free q.group_list@ da_free q.rows@ da_free
        q.inners@ da_free q.given@ da_free q.asks@ da_free
        q.names@ strlist_free  q.sql@ str_free
        q.arena@ arena_free q.store@ arena_free q.keep@ arena_free
        q.t1@ strbuf_free q.t2@ strbuf_free
        q hfree
    end
end

# The columns outside of the sums: a group's first row gives them.
[*, q:SqSelect | n:SqSelectNode] -> [*]
word __sqs_bares
    let q:SqSelect n:SqSelectNode in
        n 0 == if ret end
        n.op@ SqSelectOp.sums == if ret end
        n.op@ SqSelectOp.column == if q.bare@ n da_find 0 < if q.bare@ n da_push q.bare! end ret end
        q n.a@ __sqs_bares q n.b@ __sqs_bares q n.c@ __sqs_bares
        n.inner@ if
            n.inner@ SqSelect.given@ let given in given da_len for i in q given i da_get SqSelectNode.outer@ __sqs_bares end end
        end
        n.list@ let arg:SqSelectNode in while arg do q arg __sqs_bares arg.next@ arg! end end
    end
end

# Refuses what is not a SELECT by its first word.
[* | q:SqSelect] -> [*]
word __sqs_opening
    let q:SqSelect in
        q.sql@ trim let s:str in
            0 let n in
                while n s.len < and-if s.ptr n + u8@ is_alpha? end do 1 n+! end
                s.len 0 == if "the statement is empty" __sqs_wrong end
                n 0 > s.ptr n "select" streq_ci not and if
                    s.ptr n "only SELECT is supported, not %s" sprintf __sqs_fail
                end
            end
        end
    end
end

# Reads the statement and looks up what its names mean, in q.db's list of
# tables.  (sqlite/tables.sl has it done while a program is compiled, where no
# word it calls can have a `defer`.)
[* | q:SqSelect] -> [*]
word _sq_select_read
    let q:SqSelect in
        q __sqs_drop
        q __sqs_opening
        q __sqs_parse
        q.values@ if q.values@ SqValues.count@ q.asked@ > if "there are more values than ?" __sqs_wrong end end
        q __sqs_names
    end
end

# The table that a SELECT in FROM is: the columns of its answer, without a rowid or an index.
[*, q:SqSelect | s:SqSelectSource] -> [*]
word __sqs_inner_table
    dup SqSelectSource.inner@ let q:SqSelect s:SqSelectSource i:SqSelect in
        q.arena@ SqTable.size arena_zalloc as SqTable let t:SqTable in
            t s.table!  4 da_new s.used!  1 s.walks!
            q.db@ t.db!  s.alias@ t.name!  -1 t.rowid!  1 t.keyed!  i.width@ t.width!
            i.width@ da_new as List(SqColumn) t.columns!  1 da_new as List(SqIndex) t.indexes!
            i.results@ SqSelectNode.list@ 0 let r:SqSelectNode k in
                while r do
                    q.arena@ SqColumn.size arena_zalloc as SqColumn let c:SqColumn in
                        i.names@ k strlist_get c.name!  k c.slot!
                        r.affinity@ as SqAffinity c.affinity!  r.how@ __sqs_how as SqCollation c.collation!
                        t.columns@ c da_push t.columns!
                    end
                    r.next@ r!  1 k+!
                end
            end
        end
    end
end

# Whether a SELECT in FROM gives columns of one table and nothing else, so that table can stand in its place.
[* | i:SqSelect] -> [* | bool]
word __sqs_merges?
    let i:SqSelect in
        i.sources@ da_len 1 == i.distinct@ 0 == and i.grouping@ 0 == and i.orders@ 0 == and i.limit@ 0 == and i.offset@ 0 == and i.given@ da_len 0 == and not if 0 ret end
        i 0 __sqs_table SqSelectSource.inner@ if 0 ret end
        i.inners@ da_len for k in i.inners@ k da_get SqSelect.width@ if 0 ret end end
        i.results@ SqSelectNode.list@ let r:SqSelectNode in
            while r do r.op@ SqSelectOp.column != if 0 ret end r.next@ r! end
        end
        1
    end
end

# The node is one of q now, and its columns are of the table `to` there.
[*, q:SqSelect, n:SqSelectNode | to:int] -> [*]
word __sqs_moved
    let q:SqSelect n:SqSelectNode to in
        n 0 == if ret end
        n.refs@ if 1 to shl n.refs! end
        n.op@ SqSelectOp.column == if
            to n.source!
            q to __sqs_table let s:SqSelectSource in s.used@ n.col@ da_find 0 < if s.used@ n.col@ da_push s.used! end end
        end
        q n.a@ to __sqs_moved  q n.b@ to __sqs_moved  q n.c@ to __sqs_moved
        n.list@ let arg:SqSelectNode in while arg do q arg to __sqs_moved arg.next@ arg! end end
    end
end

# The table of a SELECT in FROM takes its place; its conditions are the query's (a LEFT JOIN's: its ON's).
[*, q:SqSelect, s:SqSelectSource | source:int] -> [*]
word __sqs_merge
    dup 2 pick SqSelectSource.inner@ let q:SqSelect s:SqSelectSource source to i:SqSelect in
        i s.merged!  0 s.inner!
        i 0 __sqs_table let t:SqSelectSource in t.name@ s.name!  t.table@ s.table! end
        4 da_new s.used!  1 s.walks!
        q i.where@ to __sqs_moved
        i.where@ if
            s.left@ if s.on@ else q.where@ end let old:SqSelectNode in
                old if q i.where@ old SqSelectOp.and __sqs_node else i.where@ end
                s.left@ if s.on! else q.where! end
            end
        end
        q.nodes@ i.nodes@ max 1 + q.nodes!
        # (it has no answer of its own)
        0 i.width!
    end
end

# Looks up what the names in the statement mean.
[* | q:SqSelect] -> [*]
word __sqs_names
    let q:SqSelect in
        q.db@ let db:Sqlite in
            q.sources@ da_len for i in
                q i __sqs_table let s:SqSelectSource in
                    s.inner@ if
                        s.inner@ __sqs_names
                        s.inner@ __sqs_merges? if q s i __sqs_merge else q s __sqs_inner_table end
                        continue
                    end
                    db s.name@ _sq_find_table let t:SqTable in
                        t s.table!  4 da_new s.used!  1 s.walks!
                        t.form@ SqForm.view == if t.name@ "%s is a view: only tables can be read" sprintf __sqs_fail end
                        t.form@ SqForm.virtual == if t.name@ "%s is a virtual table: its rows are not in the file as a table's" sprintf __sqs_fail end
                        t.problem@ nip if t.name@ t.problem@ "%s: %s" sprintf __sqs_fail end
                    end
                end
            end
        end
        # the results
        q SqSelectOp.value "" __sqs_named q.results@ SqSelectNode.list@ let all:SqSelectNode r:SqSelectNode in
            while r do
                r.next@ let next:SqSelectNode in
                    0 r.next!
                    r.op@ SqSelectOp.star == if q r all __sqs_star
                    else
                        q r _SQS_SUMS __sqs_resolve let to:SqSelectNode in
                            r.alias@ to.alias!  r.text@ to.text!
                            q all to __sqs_add
                        end
                    end
                    next r!
                end
            end
            all q.results!
            all.list@ r!
            while r do
                q.names@ r.alias@ nip if r.alias@ elif r.op@ SqSelectOp.column == if r.name@ else r.text@ end strlist_push q.names!
                r.next@ r!
            end
            all.count@ q.width!
        end
        q q.where@ _SQS_ALIAS __sqs_resolve q.where!
        q.sources@ da_len for i in
            q i __sqs_table let s:SqSelectSource in q s.on@ 0 __sqs_resolve s.on! end
        end
        q.groups@ if q q.groups@ _SQS_ALIAS "GROUP BY" __sqs_listed end
        q q.having@ _SQS_ALIAS _SQS_SUMS bor __sqs_resolve q.having!
        q.orders@ if q q.orders@ _SQS_ALIAS _SQS_SUMS bor "ORDER BY" __sqs_listed end
        q q.limit@ 0 __sqs_resolve q.limit!  q q.offset@ 0 __sqs_resolve q.offset!
        q.limit@ if q.limit@ SqSelectNode.refs@ if "LIMIT is a number" __sqs_wrong end end
        q.offset@ if q.offset@ SqSelectNode.refs@ if "OFFSET is a number" __sqs_wrong end end
        q.groups@ q.sums@ da_len or if 1 else 0 end q.grouping!
        q.having@ q.grouping@ not and if "HAVING is for groups: there is no GROUP BY" __sqs_wrong end
    end
end

# Reads the statement, and says how it is answered.
[* | q:SqSelect] -> [*]
word __sqs_prepare
    let q:SqSelect in
        q _sq_select_read
        q.keeps@ if q __sqs_photo end
        q __sqs_planned
    end
end

[* | q:SqSelect] -> [*]
word __sqs_planned
    let q:SqSelect in
        q __sqs_ways
        q.inners@ da_len if 1 q.hold! end
        q.db@ _sq_stamp q.stamp!
    end
end

# ---- Statements that are asked again ----
#
# How a statement is answered depends on its values and on what is in the file, so that is found
# anew each time; but what was read of its text is the same as long as the tables are. That is in
# the arena, with addresses in it: put back byte for byte it is as it was.

# Keeps the statement as it is now, just read, and those inside it.  (Not when its
# nodes are in several pieces of memory.)
[* | q:SqSelect] -> [*]
word __sqs_photo
    let q:SqSelect in
        q.arena@ arena_chunks 1 != if ret end
ifdef __L2_CHECK_MEMORY
        # (a copy of everything there knows no single blocks: read anew each time)
        ret
endif
        q.inners@ da_len for i in
            q.inners@ i da_get let inner:SqSelect in inner __sqs_photo inner.image@ 0 == if ret end end
        end
        q.arena@ arena_mark q.mark!  q.db@ Sqlite.tables@ q.tables!
        q.mark@ q.base@ - let bytes in
            SqSelect.size bytes + halloc let to in
                to q SqSelect.size memcpy 2drop
                to SqSelect.size + q.base@ bytes memcpy 2drop
                to q.image!
            end
        end
    end
end

# The statement as it was when __sqs_photo was called.
[* | q:SqSelect] -> [*]
word __sqs_photo_back
    let q:SqSelect in
        q.inners@ da_len for i in q.inners@ i da_get __sqs_photo_back end
        q __sqs_clear
        # (these have grown, maybe)
        q.image@ q.loops@ q.bufs@ q.bare@ q.group_list@ q.rows@ let image loops bufs bare group_list rows in
            q image SqSelect.size memcpy 2drop
            image q.image! loops q.loops! bufs q.bufs! bare q.bare! group_list q.group_list! rows q.rows!
            q.arena@ q.mark@ arena_release
            q.base@ image SqSelect.size + q.mark@ q.base@ - memcpy 2drop
        end
    end
end

# The values that its ? stand for now.
[*, q:SqSelect | values:SqValues] -> [*]
word __sqs_photo_values
    let q:SqSelect values:SqValues in
        values q.values!
        q.asks@ da_len for i in
            q.asks@ i da_get let n:SqSelectNode in values n.asked@ 1 - n.value.addr as SqValue _sq_value_at end
        end
        q.inners@ da_len for i in q.inners@ i da_get values __sqs_photo_values end
    end
end

const _SQS_KEPT 64              # so many statements are kept for a file,
const _SQS_KEPT_NEAR 4          # each at one of so many places

# The place, from 0, of the statement's i-th place.
[*, db:Sqlite, sql_at:ptr | i:int] -> [* | at:ptr]
word __sqs_kept_at let db:Sqlite sql_at i in db.statements@ sql_at as int dup 6 shr bxor i + _SQS_KEPT 1 - band 8 * + end end

# Frees all that are kept.
[* | db:Sqlite] -> [*]
word __sqs_kept_free
    let db:Sqlite in
        _SQS_KEPT for i in db.statements@ i 8 * + @ as SqSelect let q:SqSelect in q if q sq_select_free end end end
        db.statements@ hfree 0 db.statements!
    end
end

# The statement if it is kept, 0 if not; it is not kept from here on, for another
# task may ask the same.
[*, db:Sqlite | sql:str] -> [* | q:SqSelect|0]
word __sqs_kept_take
    let db:Sqlite sql:str in
        db.statements@ 0 == if 0 as SqSelect ret end
        _SQS_KEPT_NEAR for i in
            db sql.ptr i __sqs_kept_at let at in
                at @ as SqSelect let q:SqSelect in
                    q and-if q.sql@ sql streq end if
                        at 0 !
                        q.tables@ db.tables@ == if q ret end
                        q sq_select_free
                        0 as SqSelect ret
                    end
                end
            end
        end
        0 as SqSelect
    end
end

# sq_select_with for a statement that is likely asked again: _sq_select_done frees it,
# or keeps it for the next time.
[*, db:Sqlite, sql:str | values:SqValues] -> [* | q:SqSelect]
word _sq_select_again
    let db:Sqlite sql:str values:SqValues in
        db sq_hold
        defer db sq_release end
        db sql __sqs_kept_take let q:SqSelect in
            q 0 != let known in
                known not if db sql values _sq_select_new q! end
                defer on-failure q sq_select_free end
                known and-if values if values.count@ else 0 end q.asked@ == end if
                    q values __sqs_photo_values
                    q __sqs_planned
                else
                    values q.values! 1 q.keeps! sql.ptr q.sql_at!
                    q __sqs_prepare
                end
            end
            q
        end
    end
end
must-use

[* | own q:SqSelect] -> [*]
word _sq_select_done
    let q:SqSelect in
ifdef __L2_CHECK_MEMORY
        # (what is used too long is told of memory that is freed)
        q sq_select_free
elsedef
        # (nor one that has got large)
        q.image@ 0 == or-if q.rows@ da_len 4096 > end or-if q.t1@ strbuf_cap q.t2@ strbuf_cap max 65536 > end if q sq_select_free ret end
        q.db@ let db:Sqlite in
            q.held@ if db sq_release end
            q __sqs_photo_back
            db.statements@ 0 == if
                _SQS_KEPT 8 * halloc db.statements!  db.statements@ _SQS_KEPT 8 * memzero
                &__sqs_kept_free db.statements_end!
            end
            0 as ptr let free_ in
                _SQS_KEPT_NEAR for i in
                    db q.sql_at@ i __sqs_kept_at let at in
                        at @ as SqSelect let other:SqSelect in
                            other 0 == if at free_!
                            # (another task asked it at the same time)
                            elif other.sql@ q.sql@ streq if q sq_select_free ret end
                        end
                    end
                end
                free_ 0 == if
                    db q.sql_at@ db.statement_next@ _SQS_KEPT_NEAR % __sqs_kept_at free_!  1 db.statement_next+!
                    free_ @ as SqSelect sq_select_free
                end
                free_ q !
            end
        end
endif
    end
end

# Says how the statement is answered.
[* | q:SqSelect] -> [*]
word __sqs_ways
    let q:SqSelect in
        # (one in an expression that was found not to matter)
        q.width@ 0 == if ret end
        # (those inside first: their answers can say where a walk begins)
        q.inners@ da_len for i in q.inners@ i da_get __sqs_ways end
        q.grouping@ if
            q.results@ SqSelectNode.list@ let r:SqSelectNode in while r do q r __sqs_bares r.next@ r! end end
            q q.having@ __sqs_bares
            q.orders@ if q.orders@ SqSelectNode.list@ let r:SqSelectNode in while r do q r __sqs_bares r.next@ r! end end end
            0 let best in
                q.sums@ da_len for i in
                    q.sums@ i da_get let n:SqSelectNode in
                        i n.number!
                        n.fn@ is? [SqSelectFn.min | SqSelectFn.max] if 1 best+! i q.first_of! end
                        n.distinct@ if q 2 __sqs_table_new n.table!  n.table@ SqSelectTable.how@ 8 + n.by@ !  q 0 __sqs_table_new n.numbers! end
                    end
                end
                best 1 != if -1 q.first_of! end
            end
            q.groups@ if
                q q.groups@ SqSelectNode.count@ __sqs_table_new q.group_table!
                q.groups@ SqSelectNode.list@ 0 let n:SqSelectNode i in while n do q.group_table@ SqSelectTable.how@ i 8 * + n.how@ __sqs_how ! 1 i+! n.next@ n! end end
            end
        end
        q.distinct@ if
            q q.width@ __sqs_table_new q.seen_rows!
            q.results@ SqSelectNode.list@ 0 let n:SqSelectNode i in while n do q.seen_rows@ SqSelectTable.how@ i 8 * + n.how@ __sqs_how ! 1 i+! n.next@ n! end end
        end
        q.arena@ SqValue.size 2 * arena_zalloc q.pair!
        q __sqs_plan  q __sqs_shorter
        q.distinct@ if q __sqs_seen_near? q.seen_near! end
        q.sums@ da_len for i in q.sums@ i da_get let n:SqSelectNode in n.distinct@ if q n __sqs_in_order? n.ordered! end end end
        q.arena@
        q.width@ q.orders@ if q.orders@ SqSelectNode.count@ else 0 end + q.groups@ if q.groups@ SqSelectNode.count@ else 0 end max
        0 q.sources@ da_len for i in q i __sqs_table SqSelectSource.used@ da_len 1 + max end max
        1 + SqValue.size * arena_zalloc q.cells!
        SqSelectPhase.begin q.phase!
    end
end

# A query of which nothing is read yet.  The values are kept by the caller until
# it is freed (0: there are none).
[*, db:Sqlite, sql:str | values:SqValues] -> [* | q:SqSelect]
word _sq_select_new
    let db:Sqlite sql:str values:SqValues in
        SqSelect.size halloc as SqSelect let q:SqSelect in
            q SqSelect.size memzero
            db q.db!  sql str_copy q.sql!  values q.values!
            4 da_new q.loops! 4 da_new q.sources! 4 da_new q.sums! 4 da_new q.bufs! 4 da_new q.bare! 4 da_new q.group_list! 64 da_new q.rows!
            2 da_new q.inners! 2 da_new q.given! 2 da_new q.asks!
            strlist_new q.names!
            65536 arena_new_heap q.arena! 16384 arena_new_heap q.store! 16384 arena_new_heap q.keep!
            q.arena@ arena_mark q.base!
            64 strbuf_new q.t1! 64 strbuf_new q.t2!
            q
        end
    end
end

# A query with the values its ? stand for, kept by the caller until it is freed.
# The error says what is wrong in the statement.
[*, db:Sqlite, sql:str | values:SqValues] -> [* | q:SqSelect]
word sq_select_with
    let db:Sqlite sql:str values:SqValues in
        db sql values _sq_select_new let q:SqSelect in
            defer on-failure q sq_select_free end
            db sq_hold
            defer db sq_release end
            q __sqs_prepare
            q
        end
    end
end
must-use

[*, db:Sqlite | sql:str] -> [* | q:SqSelect]
word sq_select 0 as SqValues sq_select_with end
must-use

# The loop's walk, from its start or from where it was.
[*, q:SqSelect | l:SqSelectLoop] -> [*]
word __sqs_open
    let q:SqSelect l:SqSelectLoop in
        q l.source@ __sqs_table let s:SqSelectSource in
            q.db@ s.table@ let db:Sqlite t:SqTable in
                l.index@ and-if l.index@ t.key@ != end if db l.index@ SqIndex.name@ sq_rows_by else db t.name@ sq_rows end let c:SqRows in
                    c l.walk!  c s.walk!
                    l.back@ if c sq_reverse drop end
                    l.way@ match
                        [SqSelectWay.index] =>
                            l.ranged@ if c l.from@ sq_from l.to@ sq_to drop c l.strict@ _sq_strict
                            else c l.keys@ sq_only drop end
                        [SqSelectWay.scan] =>
                            c l __sqs_bound
                            l.from@ if c l.from@ sq_from drop end
                            l.to@ if c l.to@ sq_to drop end
                            l.strict@ if c l.strict@ _sq_strict end
                        [_] =>
                    end
                    l.place@ if
                        l.way@ SqSelectWay.rowid == if c l.was@ sq_find else c l.place@ l.back@ if sq_to else sq_from end sq_next end
                        not if "a row is not there any more" __sqs_wrong end
                        l __sqs_place_free
                        1 s.serial+!
                    end
                end
            end
        end
    end
end

# The value that the loop's rows are looked for by, as the comparison has it.
[*, q:SqSelect | l:SqSelectLoop] -> [* | v:SqValue]
word __sqs_key
    let q:SqSelect l:SqSelectLoop in
        q.z.addr as SqValue let v:SqValue in
            q l.key@ __sqs_v v __sqs_copy
            l.as@ SqAffinity.numeric as int == if v SqAffinity.numeric q.t1@ _sq_apply
            elif l.as@ SqAffinity.text as int == if q v q.t1@ __sqs_textual end
            v
        end
    end
end

# Adds the value that the condition has for its column to the list; 0: it is NULL.
[*, q:SqSelect, to:SqValues | k:SqSelectKey] -> [* | bool]
word __sqs_look_for
    let q:SqSelect to:SqValues k:SqSelectKey in
        q k.key@ k.cond@ SqSelectNode.as@ q.z.addr as SqValue __sqs_compared if to q.z.addr as SqValue _sq_add_value 1 else 0 end
    end
end

# Puts the values for the row the loops around are on in the place of those that the walk has: 1, or -1
# when one is NULL; 0: they are not all whole numbers, where they are no constants.
[*, q:SqSelect | l:SqSelectLoop] -> [* | way:int]
word __sqs_look_up_ints
    let q:SqSelect l:SqSelectLoop in
        l.walk@ sq_rewind let c:SqRows in
            0 l.more@ l.key@ l.as@ let i k:SqSelectKey n:SqSelectNode as_ in
                while n do
                    n.op@ SqSelectOp.value != l.wide@ or if
                        q n __sqs_v let v:SqValue in
                            v.kind@ SqKind.null == if -1 ret end
                            v.kind@ SqKind.int == as_ SqAffinity.text as int != and and-if c i v.v@ _sq_only_int_at end not if 0 ret end
                            # (for a pause)
                            l.keys@ SqValues.items@ i SqValue.size * + as SqValue let key:SqValue in SqKind.int key.kind! v.v@ key.v! end
                        end
                    end
                    1 i+!
                    k if k.key@ n!  k.cond@ SqSelectNode.as@ as_!  k.next@ k! else 0 as SqSelectNode n! end
                end
            end
        end
        1
    end
end

# The loop's rows are those of an index that have the values of several columns, or are
# between two values.
[*, q:SqSelect | l:SqSelectLoop] -> [*]
word __sqs_look_up
    let q:SqSelect l:SqSelectLoop in
        0 l.on!
        l.walk@ 0 != l.ranged@ 0 == and if
            # (most often only whole numbers change)
            q l __sqs_look_up_ints let way in way if way 0 > if 1 l.on! end ret end end
        end
        l.keys@ 0 == if sq_values_new l.keys! end
        l.keys@ sq_values_clear
        0 let cols in
            l.key@ if
                q l __sqs_key let v:SqValue in v.kind@ SqKind.null == if ret end l.keys@ v _sq_add_value end
                1 cols!
            end
            l.more@ let k:SqSelectKey in while k do q l.keys@ k __sqs_look_for not if ret end 1 cols+! k.next@ k! end end
            l.ranged@ if
                l.from@ 0 == if sq_values_new l.from! sq_values_new l.to! end
                l.from@ sq_values_clear  l.to@ sq_values_clear
                q l.from@ l.keys@ __sqs_values_add  q l.to@ l.keys@ __sqs_values_add
                l.index@ if l.index@ cols sq_key_at SqKey.desc@ else 0 end if l.to@ l.from@ else l.from@ l.to@ end let low:SqValues high:SqValues in
                    l.least@ if q low l.least@ __sqs_look_for not if ret end
                    elif l.index@ if
                        # (a value is less than another: it is not NULL then)
                        l.most@ SqSelectKey.side@ SqSelectNode.affinity@ SqAffinity.text as int == if low "" sq_add_text else low 0xfff0000000000000 as float sq_add_real end
                    end
                    l.most@ if q high l.most@ __sqs_look_for not if ret end end
                end
            end
        end
        1 l.on!
        l.walk@ if
            l.ranged@ if l.walk@ _sq_unlimited l.walk@ l.from@ sq_from l.to@ sq_to drop l.walk@ l.strict@ _sq_strict
            else l.walk@ sq_rewind l.keys@ sq_only drop end
        else q l __sqs_open end
    end
end

# Before the first row of the loop, for the rows the ones around it are on.
[*, q:SqSelect | l:SqSelectLoop] -> [*]
word __sqs_begin_loop
    let q:SqSelect l:SqSelectLoop in
        1 l.on! 0 l.matched! 0 l.pos!
        q l.source@ __sqs_table let s:SqSelectSource in
            0 s.none!
            l.each@ l.trying@ not and if 0 l.on! 0 l.each_at! ret end
            l.way@ match
                [SqSelectWay.scan] => q l __sqs_open
                [SqSelectWay.rowid] =>
                    q l __sqs_key let v:SqValue in
                        v.kind@ SqKind.int == if v.v@ l.pos!
                        elif v.kind@ SqKind.real == if
                            v.v@ as float __sqs_cut l.pos!
                            l.pos@ v.v@ as float _sq_int_real if 0 l.on! end
                        else 0 l.on! end
                    end
                [SqSelectWay.index] =>
                    l.more@ 0 != l.ranged@ or if q l __sqs_look_up ret end
                    q l __sqs_key let v:SqValue in
                        v.kind@ SqKind.null == if 0 l.on! ret end
                        l.walk@ v.kind@ SqKind.int == and if
                            l.walk@ sq_rewind v.v@ _sq_only_int if
                                # (for a pause)
                                l.keys@ SqValues.items@ as SqValue let key:SqValue in SqKind.int key.kind! v.v@ key.v! end
                                ret
                            end
                        end
                        l.keys@ 0 == if sq_values_new l.keys! end
                        l.keys@ sq_values_clear
                        v.v@ as ptr v.n@ let text:str in
                            v.kind@ match
                                [SqKind.int] => l.keys@ v.v@ sq_add_int
                                [SqKind.real] => l.keys@ v.v@ as float sq_add_real
                                [SqKind.text] => l.keys@ text sq_add_text
                                [_] => l.keys@ text sq_add_blob
                            end
                        end
                        l.walk@ if l.walk@ sq_rewind l.keys@ sq_only drop else q l __sqs_open end
                    end
                [SqSelectWay.hash] =>
                    0 l.row!
                    q l __sqs_key let v:SqValue in
                        # (a double that is no whole number is nobody's rowid)
                        v.kind@ SqKind.real == l.side@ SqSelectNode.col@ SQ_ROWID == and if v.v@ as float dup float>int int>float f== else v.kind@ SqKind.null != end not if 0 l.on!
                        else
                            v q.pair@ as SqValue __sqs_copy
                            l.table@ q.pair@ l.table@ q.pair@ __sqs_table_hash __sqs_table_find l.row!
                            l.row@ not if 0 l.on! end
                        end
                    end
                [_] =>
            end
        end
    end
end

# The first row for the next of the values that has one.
[*, q:SqSelect | l:SqSelectLoop] -> [* | bool]
word __sqs_next_each
    dup SqSelectLoop.each@ let q:SqSelect l:SqSelectLoop each:List(SqSelectRow) in
        while l.each_at@ each da_len < do
            each l.each_at@ da_get __sqs_cells let cells in
                cells as SqValue l.key@ __sqs_value!
                l.wide@ 1 > if l.more@ let k:SqSelectKey in l.wide@ 1 - for i in cells i 1 + __sqs_cell k.key@ __sqs_value! k.next@ k! end end end
            end
            1 l.each_at+!
            1 l.trying!  q l __sqs_begin_loop  q l __sqs_next  0 l.trying!
            if 1 ret end
        end
        0
    end
end

# The loop's next row.
[*, q:SqSelect | l:SqSelectLoop] -> [* | bool]
word __sqs_next
    let q:SqSelect l:SqSelectLoop in
        l.on@ not if l.each@ l.trying@ not and if q l __sqs_next_each else 0 end ret end
        q l.source@ __sqs_table let s:SqSelectSource in
            l.way@ match
                [SqSelectWay.scan | SqSelectWay.index] =>
                    l.walk@ sq_next if 1 s.serial+! 1 q.seen+! 1 ret end
                    # (an index's walk looks for the next key too)
                    l.way@ SqSelectWay.index != if q l __sqs_walk_free end
                [SqSelectWay.rowid] =>
                    0 l.on!
                    l.walk@ 0 == if q l __sqs_open end
                    l.walk@ l.pos@ sq_find if 1 s.serial+! 1 q.seen+! 1 ret end
                [SqSelectWay.hash] =>
                    l.row@ as SqSelectRow let row:SqSelectRow in row if row s.row! row.link@ l.row! 1 ret end end
                [_] =>
                    l.pos@ l.rows@ da_len < if l.rows@ l.pos@ da_get s.row! 1 l.pos+! 1 ret end
            end
        end
        0 l.on!
        l.each@ l.trying@ not and if q l __sqs_next_each else 0 end
    end
end

# Whether all of the conditions are true.
[*, q:SqSelect | conds:ptr] -> [* | bool]
word __sqs_hold?
    let q:SqSelect conds in
        conds da_len for i in q conds i da_get as SqSelectNode __sqs_v __sqs_truth 1 != if 0 ret end end
        1
    end
end

# Whether the row whose ORDER BY has the values in q.cells comes after all that are wanted.
[* | q:SqSelect] -> [* | bool]
word __sqs_barred?
    let q:SqSelect in
        q.order_terms@ as SqSelectTerm let t:SqSelectTerm in
            q t q.cells@ t.cell@ __sqs_cell __sqs_sort_key let key in
                key q.bar_key@ != if key q.bar_key@ u> ret end
                q q.order_terms@ q.orders@ SqSelectNode.count@ key t.desc@ __sqs_key_whole? q.cells@ q.bar@ __sqs_cells __sqs_cells_order 0 >=
            end
        end
    end
end

# The values of the row's ORDER BY to q.cells, after the columns: 0 when it is not wanted.
[* | q:SqSelect] -> [* | bool]
word __sqs_give_terms
    dup SqSelect.orders@ SqSelectNode.list@ over SqSelect.width@ let q:SqSelect n:SqSelectNode i in
        while n do q n __sqs_v q.cells@ i __sqs_cell __sqs_copy 1 i+! n.next@ n! end
        q.bar@ if q __sqs_barred? not else 1 end
    end
end

# Puts a value of the answer where IN finds it.
[*, i:SqSelect, n:SqSelectNode | v:SqValue] -> [*]
word __sqs_gather_one
    2 pick SqSelect.pair@ as SqValue let i:SqSelect n:SqSelectNode v:SqValue key:SqValue in
        v.kind@ SqKind.null == if 1 i.nulls! ret end
        # (an index gives them as the one before)
        i.seen_last@ let last:SqSelectRow in
            last and-if last __sqs_cells as SqValue let w:SqValue in v.kind@ SqKind.int == w.kind@ SqKind.int == and v.v@ w.v@ == and end end if ret end
        end
        v key __sqs_copy
        i key n.as@ __sqs_become
        i.set@ i.pair@ __sqs_table_hash let h in
            i.set@ i.pair@ h __sqs_table_find let row:SqSelectRow in
                row 0 == if i i.keep@ i.pair@ 1 __sqs_keep row! i.set@ row h __sqs_table_add end
                row i.seen_last!
            end
        end
    end
end

# One row of the answer, from what the tables or the group have now: 0 when
# no more are wanted.  (As in SQLite, what is not wanted is not computed.)
[* | q:SqSelect] -> [* | more:bool]
word __sqs_give
    dup SqSelect.results@ SqSelectNode.list@ 0 let q:SqSelect n:SqSelectNode i in
        q.gathers@ if q q.gathers@ q n __sqs_v __sqs_gather_one 1 q.given_out+! 1 ret end
        q.distinct@ not if
            q.orders@ if q __sqs_give_terms not if 1 ret end
            else
                q.take@ q.given_out@ == if 0 ret end
                q.skip@ if -1 q.skip+! 1 ret end
            end
        end
        while n do q n __sqs_v q.cells@ i __sqs_cell __sqs_copy 1 i+! n.next@ n! end
        q.distinct@ if
            # (rows that an index gives are often as the one before)
            q.seen_last@ if q.seen_rows@ q.cells@ q.seen_last@ __sqs_same_keys? if 1 ret end end
            q.seen_near@ if 0 else q.seen_rows@ q.cells@ __sqs_table_hash end let h in
                q.seen_near@ not if q.seen_rows@ q.cells@ h __sqs_table_find let old:SqSelectRow in old if old q.seen_last! 1 ret end end end
                q.orders@ q.skip@ or if q q.keep@ q.cells@ q.width@
                else
                    # (the answer's row is the one to compare with)
                    q.take@ q.given_out@ == if 0 ret end
                    q q.store@ q.cells@ i
                end __sqs_keep let row:SqSelectRow in
                    row q.seen_last!
                    q.seen_near@ not if q.seen_rows@ row h __sqs_table_add end
                    q.orders@ if q __sqs_give_terms not if 1 ret end
                    elif q.skip@ if -1 q.skip+! 1 ret
                    else
                        q.rows@ row da_push q.rows!
                        1 q.given_out+!
                        q.given_out@ q.take@ != ret
                    end
                end
            end
        end
        q.rows@ q q.store@ q.cells@ i q.orders@ if q.orders@ SqSelectNode.count@ + end __sqs_keep da_push q.rows!
        1 q.given_out+!
        q.orders@ or-if q.given_out@ q.take@ != end
    end
end

# Goes on from row to row, in the innermost loop that has one, up to 64
# times: 0 when there is none, or no more are wanted.
[* | q:SqSelect] -> [* | more:bool]
word __sqs_step_loops
    64 let q:SqSelect times in
        begin
            q.loops@ q.level@ da_get let l:SqSelectLoop in
                q l.source@ __sqs_table q.level@ 1 + q.loops@ da_len ==
                l.conds@ da_len l.after@ da_len q.grouping@ q.counting@ q.nearest@ or let s:SqSelectSource inmost conds after grouping special in
                    # as long as it is this loop's turn
                    begin
                        times 0 == if 1 ret end
                        -1 times+!
                        q l __sqs_next if
                            conds if q l.conds@ __sqs_hold? not if continue end end
                            1 l.matched!
                        else
                            s.left@ l.matched@ not and not if
                                q.level@ 0 == if 0 ret end
                                -1 q.level+! break
                            end
                            1 l.matched!  1 s.none!
                        end
                        after if q l.after@ __sqs_hold? not if continue end end
                        inmost not if
                            q.loops@ q.level@ 1 + da_get let next:SqSelectLoop in
                                q next __sqs_begin_loop
                                # (nothing for this row: the next row at once)
                                next.on@ if 0 else q next.source@ __sqs_table SqSelectSource.left@ not end if continue end
                            end
                            1 q.level+!
                            break
                        end
                        grouping if
                            q __sqs_group drop
                            special not if continue end
                            q.counting@ if
                                # (the other rows of its page)
                                l.walk@ if l.walk@ _sq_page_rest else l.rows@ da_len l.pos@ - l.rows@ da_len l.pos! end q.group_list@ 0 da_get let more row:SqSelectRow in
                                    more q.seen+!
                                    q.sums@ da_len for i in row i __sqs_sum_at let sum:SqSelectSum in more sum.count+! end end
                                end
                            elif q.nearest@ if
                                q.group_list@ 0 da_get 0 __sqs_sum_at let sum:SqSelectSum in sum.value.kind@ SqKind.null != if 0 ret end end
                            end
                        elif q __sqs_give not if 0 ret end
                    again
                end
            end
        again
    end
end

# The same for one table that is read from its start: up to 64 rows.
[* | q:SqSelect] -> [* | more:bool]
word __sqs_step_table
    dup SqSelect.loops@ 0 da_get let q:SqSelect l:SqSelectLoop in
        l.on@ not if 0 ret end
        q l.source@ __sqs_table l.walk@ l.after@ q.grouping@ let s:SqSelectSource c:SqRows conds grouping in
            q.skip@ conds da_len 0 == and grouping q.distinct@ or 0 == and q.orders@ 0 == and if
                # (rows that are left out and nothing is asked of)
                c q.skip@ 65536 min sq_skip let gone in gone neg q.skip+! gone q.seen+! gone s.serial+! gone if 1 ret end end
            end
            64 for
                c sq_next not if q l __sqs_walk_free 0 l.on! 0 ret end
                1 s.serial+!  1 q.seen+!
                conds da_len if q conds __sqs_hold? not if continue end end
                grouping if q __sqs_group else q __sqs_give end not if 0 ret end
            end
        end
        1
    end
end

# Keeps the row that the loop's table is on.
[*, q:SqSelect | l:SqSelectLoop] -> [*]
word __sqs_load_row
    let q:SqSelect l:SqSelectLoop in
        q l.source@ __sqs_table let s:SqSelectSource in
            q.cells@ 0 __sqs_cell SqKind.null SqValue.kind!
            l.way@ SqSelectWay.hash == if
                q l.side@ __sqs_v q.z.addr as SqValue __sqs_copy
                q.z.addr as SqValue let v:SqValue in
                    l.as@ SqAffinity.numeric as int == if v SqAffinity.numeric q.t1@ _sq_apply
                    elif l.as@ SqAffinity.text as int == if q v q.t1@ __sqs_textual end
                    v q.cells@ 0 __sqs_cell __sqs_copy
                end
            end
            q.cells@ 0 __sqs_cell SqValue.kind@ SqKind.null != l.way@ SqSelectWay.rows == or if
                s.used@ da_len for i in
                    s.used@ i da_get q.cells@ i 1 + __sqs_cell let col to:SqValue in
                        s.row@ if s.row@ as SqSelectRow __sqs_cells col __sqs_cell to __sqs_copy else s.walk@ col to _sq_get_to end
                    end
                end
                q q.kept@ q.cells@ s.used@ da_len 1 + __sqs_keep let row:SqSelectRow in
                    l.way@ SqSelectWay.hash == if
                        l.table@ row __sqs_cells __sqs_table_hash let h in
                            l.table@ row __sqs_cells h __sqs_table_find let old:SqSelectRow in
                                old if
                                    old.tail@ if old.tail@ else old end row SqSelectRow.link!  row old.tail!
                                else l.table@ row h __sqs_table_add end
                            end
                        end
                    else l.rows@ row da_push l.rows! end
                end
            end
        end
    end
end

# Keeps the rows of a SELECT in FROM that its own conditions leave.
[*, q:SqSelect | l:SqSelectLoop] -> [*]
word __sqs_load_inner
    let q:SqSelect l:SqSelectLoop in
        q l.source@ __sqs_table let s:SqSelectSource in
            # each column is in the cell of its number until they are kept; when all rows are
            # wanted they stay where they are
            s.slots@ q.arena@ s.table@ sq_column_count 1 + 8 * arena_alloc let slots own in
                s.table@ sq_column_count for k in own k 8 * + k ! end
                own s.slots!
                l.loads@ da_len 0 == l.way@ SqSelectWay.rows == and if
                    l.rows@ da_free  s.inner@ __sqs_filled l.rows!  l.rows@ da_len q.seen+!
                    ret
                end
                s.inner@ __sqs_filled foreach let row:SqSelectRow in
                    row s.row!  1 s.serial+!  1 q.seen+!
                    q l.loads@ __sqs_hold? if q l __sqs_load_row end
                end end
                0 s.row!  slots s.slots!
            end
        end
    end
end

# Keeps the rows of a further table, those that its own conditions leave.
[*, q:SqSelect, l:SqSelectLoop | until:int] -> [* | done:bool]
word __sqs_load
    0 let q:SqSelect l:SqSelectLoop until steps in
        q l.source@ __sqs_table let s:SqSelectSource in
            q.kept@ 0 == if 65536 arena_new_heap q.kept! end
            s.inner@ if q l __sqs_load_inner 1 ret end
            l.walk@ 0 == if q l __sqs_open end
            while l.walk@ sq_next do
                1 s.serial+!  1 q.seen+!
                q l.loads@ __sqs_hold? if q l __sqs_load_row end
                1 steps+!
                steps 63 band 0 == if until __sqs_late? if 0 ret end end
            end
            q l __sqs_walk_free
            1
        end
    end
end

# Remembers where the walks are, and frees them: nothing is locked then.
[* | q:SqSelect] -> [*]
word __sqs_pause
    let q:SqSelect in
        q.loops@ da_len for i in
            q.loops@ i da_get let l:SqSelectLoop in
                l.walk@ if
                    l.walk@ SqRows.state@ 1 == if l __sqs_place_free  l.walk@ _sq_place l.place! l.way@ SqSelectWay.rowid == if l.walk@ sq_rowid l.was! end end
                    l.walk@ SqRows.state@ 2 == l.way@ SqSelectWay.rowid != and if 0 l.on! end
                    q l __sqs_walk_free
                end
            end
        end
    end
end

[* | q:SqSelect] -> [*]
word __sqs_resume
    let q:SqSelect in
        q.loops@ da_len for i in
            q.loops@ i da_get let l:SqSelectLoop in
                # (one that had begun, but was on no row yet, has no place)
                l.place@ if 1 elif l.on@ l.walk@ 0 == and if l.way@ is? [SqSelectWay.scan | SqSelectWay.index] else 0 end if q l __sqs_open end
            end
        end
    end
end

# What LIMIT or OFFSET says.
[*, q:SqSelect, n:SqSelectNode | what:str] -> [* | k:int]
word __sqs_number_of
    let q:SqSelect n:SqSelectNode what:str in
        q n __sqs_v let v:SqValue in
            v SqAffinity.numeric q.t1@ _sq_apply
            v.kind@ SqKind.real == if v.v@ as float _sq_real_whole? if v.v! SqKind.int v.kind! else drop end end
            v.kind@ SqKind.int != if what "%s is not an integer" sprintf __sqs_fail end
            v.v@
        end
    end
end

[* | q:SqSelect] -> [*]
word __sqs_begin
    let q:SqSelect in
        q.offset@ if q q.offset@ "OFFSET" __sqs_number_of 0 max q.skip! end
        q.limit@ if q q.limit@ "LIMIT" __sqs_number_of -1 max q.take! end
        q.most@ if
            q.take@ 0 < q.take@ q.most@ > or if q.most@ 1 + q.take!  1 q.capped! end
        end
        q.single@ q.take@ 0 != and if 1 q.take! end
        q.sources@ da_len 0 == if
            # one row of no table
            q.where@ if q q.where@ __sqs_v __sqs_truth 1 == else 1 end if
                q.grouping@ if q __sqs_group else q __sqs_give end drop
            end
            q.grouping@ if SqSelectPhase.grouped else SqSelectPhase.sort end q.phase!
            ret
        end
        q.loaded@ if q.loops@ da_len else 0 end q.loading!
        SqSelectPhase.load q.phase!
    end
end

[* | q:SqSelect] -> [* | terms:ptr]
word __sqs_order_terms
    let q:SqSelect in
        q.order_terms@ if q.order_terms@ ret end
        q.arena@ q.orders@ SqSelectNode.count@ SqSelectTerm.size * arena_zalloc let terms in
            terms q.order_terms!
            q.orders@ SqSelectNode.list@ 0 let n:SqSelectNode i in
                while n do
                    terms i SqSelectTerm.size * + as SqSelectTerm let t:SqSelectTerm in
                        q.width@ i + t.cell!  n.how@ __sqs_how t.how!  n.desc@ t.desc!
                        n.nulls@ if n.nulls@ 2 == else n.desc@ end t.last!
                    end
                    1 i+!  n.next@ n!
                end
            end
            terms
        end
    end
end

# How many rows of a sorted answer are needed, -1: all.
[* | q:SqSelect] -> [* | n:int]
word __sqs_wanted let q:SqSelect in q.take@ 0 < if -1 elif q.skip@ q.take@ + dup 0 < if drop -1 end end end

# Of so many rows that are to be sorted only the first are kept.
[* | q:SqSelect] -> [* | n:int]
word __sqs_enough dup SqSelect.orders@ if __sqs_wanted else drop -1 end let n in n 0 < if 0x7fffffffffffffff else n 2 * 4096 + end end end
wrapping

# Whether there are more rows, or more bytes of them, than are worth keeping when only the first are wanted.
[*, q:SqSelect | full:int] -> [* | bool]
word __sqs_cut?
    let q:SqSelect full in
        q.rows@ da_len full >= if 1 ret end
        q.much@ 0 == if q.used@ 1000000 + q.much! end
        q.used@ q.much@ > full 0x7fffffffffffffff != and q.rows@ da_len q __sqs_wanted 2 * 64 + > and
    end
end

# Only the first of the sorted rows are kept, in new room.
[* | q:SqSelect] -> [*]
word __sqs_cut_rows
    65536 arena_new_heap let q:SqSelect new_ in
        q.rows@ q __sqs_wanted da_truncate drop
        0 q.used!
        q.rows@ da_len for i in
            q.rows@ q new_ q.rows@ i da_get __sqs_cells q.width@ q.orders@ SqSelectNode.count@ + __sqs_keep i swap da_set_at
        end
        q.store@ arena_free new_ q.store!
        q.used@ 2 * 1000000 + q.much!
        q.rows@ da_len if
            q.rows@ da_last as SqSelectRow let last:SqSelectRow in
                last q.bar!
                q.order_terms@ as SqSelectTerm let t:SqSelectTerm in q t last __sqs_cells t.cell@ __sqs_cell __sqs_sort_key q.bar_key! end
            end
        end
    end
end

# A group's row of the answer.
[*, q:SqSelect | row:SqSelectRow] -> [* | more:bool]
word __sqs_output
    let q:SqSelect row:SqSelectRow in
        1 q.out!
        q.bare@ da_len for i in
            q.bare@ i da_get let n:SqSelectNode in
                row.bare@ if row.bare@ 8 + i __sqs_cell n __sqs_value! else n __sqs_null! end
            end
        end
        q.sums@ da_len for i in row q.sums@ i da_get __sqs_sum_done end
        q.having@ if q q.having@ __sqs_v __sqs_truth 1 != if 1 ret end end
        q __sqs_give
    end
end

[*, q:SqSelect | until:int] -> [* | done:bool]
word __sqs_run
    0 let q:SqSelect until steps in
        begin
            q.phase@ match
                [SqSelectPhase.begin] => q __sqs_begin
                [SqSelectPhase.load] =>
                    while q.loading@ q.loops@ da_len < do
                        q.loops@ q.loading@ da_get let l:SqSelectLoop in
                            l.way@ is? [SqSelectWay.hash | SqSelectWay.rows] if
                                q l until __sqs_load not if 0 ret end
                            end
                        end
                        1 q.loading+!
                    end
                    q.loaded@ not if 1 q.loaded! q.used@ q.kept_used! end
                    0 q.level!  q q.loops@ 0 da_get __sqs_begin_loop
                    SqSelectPhase.scan q.phase!
                [SqSelectPhase.scan] =>
                    q __sqs_enough let full in
                        q.loops@ 0 da_get SqSelectLoop.way@ SqSelectWay.scan == q.loops@ da_len 1 == and q.counting@ q.nearest@ or not and let table in
                            while table if q __sqs_step_table else q __sqs_step_loops end do
                                q.rows@ da_len full >= or-if q.used@ q.much@ > end if q full __sqs_cut? if SqSelectPhase.cut q.phase! break end end
                                64 steps+!
                                steps 63 band 0 == if until __sqs_late? if 0 ret end end
                            end
                        end
                    end
                    q.phase@ SqSelectPhase.scan == if
                        q __sqs_walks_end
                        q.in_order@ if q __sqs_group_end drop SqSelectPhase.sort
                        elif q.grouping@ if SqSelectPhase.grouped
                        else SqSelectPhase.sort end q.phase!
                    end
                [SqSelectPhase.cut] =>
                    q.sort@ 0 == if q.rows@ q __sqs_order_terms q.orders@ SqSelectNode.count@ __sqs_sort q.sort! end
                    q q.sort@ until __sqs_sort_step not if 0 ret end
                    q.sort@ __sqs_sort_free 0 q.sort!
                    q __sqs_cut_rows
                    q.grouping@ q.in_order@ not and if SqSelectPhase.groups else SqSelectPhase.scan end q.phase!
                [SqSelectPhase.grouped] =>
                    # in the order of their keys, as SQLite gives them
                    q.groups@ if
                        q.sort@ 0 == if
                            q.group_terms@ if q.group_terms@ else q.arena@ q.groups@ SqSelectNode.count@ SqSelectTerm.size * arena_zalloc end let terms in
                                terms q.group_terms!
                                q.groups@ SqSelectNode.count@ for i in
                                    terms i SqSelectTerm.size * + as SqSelectTerm let t:SqSelectTerm in i t.cell! q.group_table@ SqSelectTable.how@ i 8 * + @ t.how! end
                                end
                                q.group_list@ terms q.groups@ SqSelectNode.count@ __sqs_sort q.sort!
                            end
                        end
                        q q.sort@ until __sqs_sort_step not if 0 ret end
                        q.sort@ __sqs_sort_free 0 q.sort!
                    elif q.group_list@ da_len 0 == if
                        # (no rows are a group too when there is no GROUP BY)
                        q 0 __sqs_group_new drop
                    end
                    SqSelectPhase.groups q.phase!
                [SqSelectPhase.groups] =>
                    q __sqs_enough let full in begin
                        q.at@ q.group_list@ da_len >= if break end
                        q.rows@ da_len full >= if SqSelectPhase.cut q.phase! break end
                        q q.group_list@ q.at@ da_get __sqs_output not if break end
                        1 q.at+!
                        1 steps+!
                        steps 63 band 0 == if until __sqs_late? if 0 ret end end
                    again end
                    q.phase@ SqSelectPhase.groups == if SqSelectPhase.sort q.phase! end
                [SqSelectPhase.sort] =>
                    q.orders@ if
                        q.sort@ 0 == if q.rows@ q __sqs_order_terms q.orders@ SqSelectNode.count@ __sqs_sort q.sort! end
                        q q.sort@ until __sqs_sort_step not if 0 ret end
                        q.sort@ __sqs_sort_free 0 q.sort!
                        q __sqs_wanted let k in k 0 >= if q.rows@ q.rows@ da_len k min da_truncate drop end end
                        q.skip@ if
                            q.skip@ q.rows@ da_len min let k in
                                q.rows@ da_data dup k 8 * + q.rows@ da_len k - 8 * memmove
                                q.rows@ q.rows@ da_len k - da_truncate drop
                            end
                        end
                    end
                    q.capped@ if q.rows@ da_len q.most@ > if q.rows@ q.most@ da_truncate drop 1 q.cut_off! end end
                    SqSelectPhase.done q.phase!
                [_] => 1 ret
            end
        again
    end
end

# ---------------------------------------------------------------------------
#  A SELECT inside another
# ---------------------------------------------------------------------------

# Forgets the answer, not how it is found: it begins anew.
[* | q:SqSelect] -> [*]
word __sqs_again
    let q:SqSelect in
        q __sqs_walks_end
        q.loops@ da_len for i in q.loops@ i da_get let l:SqSelectLoop in 0 l.on! 0 l.row! end end
        q.sums@ da_len for i in q.sums@ i da_get let n:SqSelectNode in n.table@ __sqs_table_clear n.numbers@ __sqs_table_clear 0 n.seen! end end
        q.seen_rows@ __sqs_table_clear  q.group_table@ __sqs_table_clear  q.set@ __sqs_table_clear
        q.sort@ __sqs_sort_free 0 q.sort!
        q.group_list@ da_clear drop  q.rows@ da_clear drop
        q.store@ arena_reset drop  q.keep@ arena_reset drop
        0 q.seen_last! 0 q.bar! 0 q.much! 0 q.group_on! 0 q.skip! 0 q.given_out! 0 q.out! 0 q.at! 0 q.level! 0 q.nulls!
        -1 q.take!  q.kept_used@ q.used!  SqSelectPhase.begin q.phase!
    end
end

# Whether the value is another than the one the node has; the node has it then.
[*, q:SqSelect, n:SqSelectNode | v:SqValue] -> [* | bool]
word __sqs_other?
    let q:SqSelect n:SqSelectNode v:SqValue in
        v.kind@ SqKind.text >= let text in
            v.kind@ n.value.kind@ == and-if text if v.v@ as ptr v.n@ n.value.v@ as ptr n.value.n@ streq else v.v@ n.value.v@ == end end if 0 ret end
            v n __sqs_value!
            # (its own copy: the row that it is of goes on)
            text if q n __sqs_sb v.v@ as ptr v.n@ strbuf_append strbuf_str n.value.n! n.value.v! end
        end
        1
    end
end

# The SELECT of the node, with its answer for the rows the outer one is on.
[*, q:SqSelect | n:SqSelectNode] -> [* | i:SqSelect]
word __sqs_answered
    dup SqSelectNode.inner@ dup SqSelect.fresh@ let q:SqSelect n:SqSelectNode i:SqSelect fresh in
        i.given@ da_len for k in
            i.given@ k da_get let g:SqSelectNode in i g q g.outer@ __sqs_v __sqs_other? if 0 fresh! end end
        end
        fresh if i ret end
        0 i.fresh!
        i __sqs_again
        n.op@ SqSelectOp.among == if i n __sqs_gathering end
        i SQ_SELECT_ALL __sqs_run drop
        n.op@ SqSelectOp.among == i.gathers@ 0 == and if i n __sqs_gather end
        1 i.fresh!
        i
    end
end

# The value as IN compares it.
[*, q:SqSelect, v:SqValue | as:int] -> [*]
word __sqs_become
    let q:SqSelect v:SqValue as_ in
        as_ SqAffinity.numeric as int == if v SqAffinity.numeric q.t1@ _sq_apply
        elif as_ SqAffinity.text as int == if q v q.t1@ __sqs_textual end
    end
end

# The values of the answer are put where IN finds them, at once when all rows are of it.
[*, i:SqSelect | n:SqSelectNode] -> [*]
word __sqs_gathering
    let i:SqSelect n:SqSelectNode in
        i.set@ 0 == if i 1 __sqs_table_new i.set! i.set@ SqSelectTable.how@ n.by@ ! end
        i.orders@ i.limit@ or i.offset@ or if 0 as SqSelectNode else n end i.gathers!
    end
end

# The same for an answer that is there, as rows.
[*, i:SqSelect | n:SqSelectNode] -> [*]
word __sqs_gather
    let i:SqSelect n:SqSelectNode in
        0 i.seen_last!
        i.rows@ da_len for k in i n i.rows@ k da_get __sqs_cells as SqValue __sqs_gather_one end
    end
end

# Whether the SELECT of an IN has no row.
[* | i:SqSelect] -> [* | bool]
word __sqs_nothing? let i:SqSelect in i.gathers@ if i.given_out@ else i.rows@ da_len end 0 == end end

# x IN (SELECT ...): 0, 1, or 2 for NULL.
[*, q:SqSelect | n:SqSelectNode] -> [* | t:int]
word __sqs_in
    let q:SqSelect n:SqSelectNode in
        q n __sqs_answered let i:SqSelect in
            i __sqs_nothing? if 0 ret end
            q n.a@ __sqs_v i.pair@ as SqValue __sqs_copy
            i.pair@ SqValue.kind@ SqKind.null == if 2 ret end
            i i.pair@ as SqValue n.as@ __sqs_become
            i.set@ i.pair@ i.set@ i.pair@ __sqs_table_hash __sqs_table_find if 1 elif i.nulls@ if 2 else 0 end
        end
    end
end

# Puts the values of x IN (1, 2, 3) where they are found at once, when all stand in the statement
# and it is not for a few rows.
[*, q:SqSelect | n:SqSelectNode] -> [*]
word __sqs_list_in
    let q:SqSelect n:SqSelectNode in
        n.listed@ 1 + n.listed!
        n.listed@ _SQS_LISTED < if ret end
        _SQS_LISTED 1 + n.listed!
        n.list@ let arg:SqSelectNode in
            while arg do
                arg.op@ let op in op SqSelectOp.value == or-if op SqSelectOp.neg == and-if arg.a@ SqSelectNode.op@ SqSelectOp.value == end end not if ret end end
                arg.next@ arg!
            end
        end
        # (its slots are in the arena, and never too few)
        q.arena@ SqSelectTable.size arena_zalloc as SqSelectTable q.pair@ as SqValue 64 let t:SqSelectTable key:SqValue room in
            while room n.count@ 2 * < do room 2 * room! end
            1 t.keys!  q.arena@ 16 arena_zalloc t.how!  t.how@ n.by@ !
            room t.room!  q.arena@ room 16 * arena_zalloc t.slots!
            n.list@ let arg:SqSelectNode in
                while arg do
                    q arg __sqs_v key __sqs_copy
                    key.kind@ SqKind.null == if 1 n.nulls!
                    else
                        q key n.as@ __sqs_become
                        t key __sqs_table_hash let h in
                            t key h __sqs_table_find 0 == if t q q.arena@ key 1 __sqs_keep h __sqs_table_add end
                        end
                    end
                    arg.next@ arg!
                end
            end
            t n.table!
        end
        _SQS_LISTED n.listed!
    end
end

# x IN (1, 2, 3), when they are there: 0, 1, or 2 for NULL.
[*, q:SqSelect | n:SqSelectNode] -> [* | t:int]
word __sqs_listed?
    let q:SqSelect n:SqSelectNode in
        q n.a@ __sqs_v q.pair@ as SqValue let v:SqValue key:SqValue in
            v.kind@ SqKind.null == if 2 ret end
            v key __sqs_copy
            n.as@ SQ_SELECT_NONE != if q key n.as@ __sqs_become end
            n.table@ key n.table@ key __sqs_table_hash __sqs_table_find if 1 elif n.nulls@ if 2 else 0 end
        end
    end
end

# Frees every walk, those of the SELECTs inside too.
[* | q:SqSelect] -> [*]
word __sqs_stop
    let q:SqSelect in
        q.loops@ da_len for i in q.loops@ i da_get let l:SqSelectLoop in q l __sqs_walk_free end end
        q.inners@ da_len for i in q.inners@ i da_get __sqs_stop end
    end
end

[* | q:SqSelect] -> [*]
word __sqs_let_go let q:SqSelect in q.held@ if 0 q.held! q.db@ sq_release end end end

# Works on the answer until the time: 1 when all of it is there.
[*, q:SqSelect | until:int] -> [* | done:bool]
word sq_select_step
    let q:SqSelect until in
        q.phase@ SqSelectPhase.done == if 1 ret end
        # (what is inside is read as long as there are rows to give)
        q.phase@ SqSelectPhase.cut <= q.inners@ da_len or if
            q.held@ not if q.db@ sq_hold 1 q.held! end
            defer on-failure
                q __sqs_stop
                q __sqs_let_go
            end
            q.db@ _sq_stamp q.stamp@ != if
                # another file than the one that was read so far
                q __sqs_prepare
                1 q.restarts+!
                q.restarts@ SQ_SELECT_PATIENCE >= if 1 q.hold! end
            end
            q __sqs_resume
            q until __sqs_run let done in
                done if q.inners@ da_len for i in q.inners@ i da_get __sqs_stop end end
                q.phase@ SqSelectPhase.cut > done q.inners@ da_len 0 == or and if q __sqs_let_go
                elif q.hold@ not if q __sqs_pause q __sqs_let_go end
                done
            end
        else q until __sqs_run end
    end
end

# ---------------------------------------------------------------------------
#  The answer
# ---------------------------------------------------------------------------

# How many rows of the answer are there.
[* | q:SqSelect] -> [* | n:int]
word sq_select_rows SqSelect.rows@ da_len end

[*, q:SqSelect, row:int | col:int] -> [* | v:SqValue]
word sq_select_value let q:SqSelect row col in q.rows@ row da_get __sqs_cells col __sqs_cell end end

# The same as an int, a double or a text (good until the next sq_select_ word), as
# SQLite makes one of it; NULL is 0 or "".
[*, q:SqSelect, row:int | col:int] -> [* | int]
word sq_select_int sq_select_value let v:SqValue in v.kind@ SqKind.null == if 0 else v __sqs_whole end end end

[*, q:SqSelect, row:int | col:int] -> [* | float]
word sq_select_real
    sq_select_value let v:SqValue in
        v.kind@ SqKind.null == if 0.0 as float ret end
        v __sqs_num SqKind.int == if as int int>float else as float end
    end
end

[*, q:SqSelect, row:int | col:int] -> [* | str]
word sq_select_text
    let q:SqSelect row col in
        q row col sq_select_value let v:SqValue in v.kind@ SqKind.null == if "" else q v q.t1@ __sqs_str end end
    end
end

# What the column is called: by AS, the column's own name, or as it was
# written.
[*, q:SqSelect | col:int] -> [* | name:str in q]
word sq_select_name let q:SqSelect col in q.names@ col strlist_get end end

# Forgets the rows that are there; the next steps bring further ones.
[* | q:SqSelect] -> [*]
word sq_select_taken
    let q:SqSelect in
        q.phase@ is? [SqSelectPhase.scan | SqSelectPhase.groups | SqSelectPhase.done] q.orders@ 0 == q.phase@ SqSelectPhase.done == or and if
            q.rows@ da_clear drop
            # (what DISTINCT has seen can be rows of the answer)
            q.seen_last@ if
                q.seen_near@ not if ret end
                q q.keep@ q.seen_last@ __sqs_cells q.width@ __sqs_keep q.seen_last!
            end
            q.store@ arena_reset drop
        end
    end
end

# Whether the rows that are there now are the answer's first already (they
# are not before all is sorted).
[* | q:SqSelect] -> [* | bool]
word sq_select_rows_come? let q:SqSelect in q.orders@ 0 == q.phase@ SqSelectPhase.done == or end end
