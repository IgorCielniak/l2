# dbview_sql - SELECT for the database viewer (`l2 dbview`, tools/l2dbview.sl)
#
#   "shop.db" dbv_open let f:DbvFile in
#       f "SELECT name, count(*) FROM users GROUP BY name" dbq_new let q:DbQuery in
#           defer q dbq_free end
#           q DBV_ALL dbq_step drop
#           q dbq_rows for i in
#               q i 0 dbq_value let v:SqValue in ... end      # its first column
#           end
#       end
#   end
#
# What it knows: SELECT [DISTINCT] of expressions, FROM tables with JOIN and
# LEFT JOIN, WHERE, GROUP BY, HAVING, ORDER BY, LIMIT and OFFSET.  The answers
# are SQLite's: its types, comparisons, collations and conversions.  What it
# does not know (a SELECT inside another, UNION, WITH, windows, dates) is an
# error that says so, never another answer.
#
# dbq_new reads the statement, dbq_step works on the answer until the time
# given (as dbv_more does) and leaves 1 when it is there.  Between two steps
# the file is not locked; when it was written to meanwhile, the query begins
# anew, and after DBQ_PATIENCE times keeps the file locked (for reading) until
# it has read it.  q.hold@ of 1 does that from the start.
#
# How: the tables are read in loops, one inside the other (DbqLoop).  The
# first is walked over; a row of a further one is found by its rowid, by an
# index, or in the memory, where its rows are kept by the value they are looked
# for by.  Groups, and what DISTINCT has seen, are kept there too.  A single table
# is read in the order of an index when that saves the sorting, and only the
# index when that has all the columns (__dbq_shorter).
#
# Errors are thrown: DBQ_WRONG for the statement, else those of sqlite.sl.

import stdlib.sl
import arena.sl
import blk.sl
import dyn_arr.sl
import enum.sl
import except.sl
import float.sl
import fmt.sl
import on_failure.sl
import peg.sl
import str.sl
import strbuf.sl
import time.sl
import sqlite.sl
import dbview.sl

const DBQ_WRONG -1100           # the statement is not right, or not supported
const DBQ_PATIENCE 3
const DBQ_TABLES 16             # so many tables in a FROM
const DBQ_ROOM 0x80000000       # so many bytes of rows are kept
const _DBQ_COUNTED 10000        # so many rows are counted, more are guessed

# No affinity, no collation.
const DBQ_NONE -1

enum DbqOp
    value column star call sums
    neg pos not bitnot
    add sub mul div mod concat bitand bitor shl shr
    and or
    eq ne lt le gt ge is isnot
    like glob between among
    truth choice cast collate
end

enum DbqFn
    # of the rows of a group
    counted sum total avg min max concat
    # of one row
    least greatest abs lower upper length substr trim ltrim rtrim replace instr round
    coalesce nullif typeof iif hex sign chars unicode
end

# Rows by the values of their first cells.
struct DbqTable
    field slots ptr             # the hash and the row of each
    field room i64
    field count i64
    field keys i64
    field how ptr               # the collation of each
end

# A part of an expression.
struct DbqNode
    field op DbqOp
    field a DbqNode*
    field b DbqNode*
    field c DbqNode*
    field list DbqNode*         # arguments, WHENs and THENs: linked by next
    field last DbqNode*
    field next DbqNode*
    field count i64
    field name str              # of a column, a function, a type, a collation
    field of str                # the table's, before the point
    field quoted i64            # 1: the name was in quotes
    field text str              # the whole as it was written, of a result
    field alias str
    field value SqValue         # what it was when it was looked at last
    field sb ptr                # room for a text
    field fn DbqFn
    field distinct i64
    field no i64                # NOT IN, IS NOT TRUE
    field source i64            # a column: of this table,
    field col i64               # its number, SQ_ROWID: the rowid
    field at i64                # the row its value is of,
    field slot i64              # and its place in the walk's records, -1: none
    field walk i64              # (the walk that is known for)
    field plain i64             # a LIKE: 1 when its pattern is always one of __dbq_plain?
    field number i64            # one of the sums: which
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
    field table DbqTable*       # DISTINCT: the values it had
    field seen DbqRow*          # and the last one found there,
    field numbers DbqTable*     # the numbers among them,
    field ordered i64           # 1: equal ones come one after the other: only the last is kept
    field ready i64
    # ORDER BY
    field desc i64
    field nulls i64             # 1: first, 2: last
    field in_range i64          # a comparison: the ends of the walk see to it
end

# A table of the FROM.
struct DbqSource
    field name str
    field alias str
    field table SqTable*
    field left i64              # 1: LEFT JOIN
    field on DbqNode*
    field serial i64            # counts the rows
    field walks i64             # and its walks, from 1
    field walk SqRows*
    field row ptr               # a row kept in the memory instead,
    field slots ptr             # and where its columns are there: numbers
    field used ptr              # a da of the columns that are needed
    field none i64              # 1: the row of NULLs of a LEFT JOIN
end

enum DbqWay scan rowid index hash rows end

struct DbqLoop
    field source i64
    field way DbqWay
    field index SqIndex*        # its order: an index, or 0
    field key DbqNode*          # the value to look for
    field side DbqNode*         # the column that has it
    field cond DbqNode*         # and the condition that says so
    field as i64
    field by i64
    field back i64              # 1: a scan goes from the last row to the first
    field low i64               # the limits of a scan's rowids
    field high i64
    field from SqValues*        # and those of an index, or 0
    field to SqValues*
    field conds ptr             # das: those of its ON,
    field after ptr             # of the WHERE,
    field loads ptr             # and those looked at when its rows are kept
    field table ptr             # a DbqTable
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
struct DbqRow
    field hash i64
    field link DbqRow*          # the next with the same key
    field tail DbqRow*          # the last of these
    field sums ptr              # a DbqSum for each
    field bare ptr              # its columns: the room for them, and the values
    field number i64
end

# What is known of a group for a sum.
struct DbqSum
    field count i64
    field whole i64             # the sum as an integer
    field real 8
    field error 8               # what was lost of it in rounding
    field rough i64             # 1: it is a double
    field over i64              # 1: because an integer was too small for it
    field value SqValue         # the least, the greatest, the texts
    field room i64
end

struct DbqTerm
    field cell i64
    field how i64
    field desc i64
    field last i64              # 1: NULLs come last
end

struct DbqSort
    field items ptr             # a da of the rows
    field from ptr              # each with its key: two numbers,
    field to ptr                # and where they are merged to
    field made i64              # so many have one
    field n i64
    field width i64
    field lo i64
    field i i64
    field j i64
    field k i64
    field terms ptr
    field count i64
end

enum DbqPhase begin load scan cut grouped groups sort done end

struct DbQuery
    field file DbvFile*
    field sql str
    field phase DbqPhase
    field hold i64              # 1: the file stays locked until it is read
    field held i64
    field most i64              # no more rows than these are kept, 0: all
    field cut_off i64           # 1: there were more
    field seen i64              # the rows read
    field restarts i64
    field rows ptr              # a da: the answer
    field names ptr             # a strlist: the columns' names
    field width i64             # and how many they are
    # the statement
    field distinct i64
    field results DbqNode*
    field where DbqNode*
    field groups DbqNode*
    field having DbqNode*
    field orders DbqNode*
    field limit DbqNode*
    field offset DbqNode*
    field sources ptr           # das
    field loops ptr
    field sums ptr
    field bare ptr              # columns that a group's first row gives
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
    field given i64
    field counting i64          # 1: only how many rows there are
    field nearest i64           # 1: only the first value that is not NULL
    field out i64               # 1: the columns have their group's values
    field at i64
    field arena ptr             # nodes
    field store ptr             # the answer's rows
    field keep ptr              # what else is kept
    field used i64              # so many bytes
    field seen_rows DbqTable*   # DISTINCT
    field seen_last DbqRow*     # the last one found there
    field group_table DbqTable*
    field group_list ptr
    field in_order i64          # 1: the rows of a group come one after the other,
    field group_on DbqRow*      # and this is the one they are in
    field sort DbqSort*
    field cells ptr             # room for a row
    field pair ptr              # and for two values
    field nodes i64             # how deep the deepest expression is
    field bufs ptr              # the nodes' strbufs
    field t1 ptr
    field t2 ptr
    field x SqValue
    field y SqValue
    field z SqValue
end

#__dbq_fail [* | msg:str] -> [*]
# Throws an error of the statement; msg is a new string.
word __dbq_fail let msg:str in DBQ_WRONG msg err_copy msg str_free throw end end
noreturn

#__dbq_wrong [* | msg:str] -> [*]
# The same with a constant text.
word __dbq_wrong let msg:str in DBQ_WRONG msg err_new throw end end
noreturn

# ---------------------------------------------------------------------------
#  The statement
# ---------------------------------------------------------------------------

#__dbq_node [*, q:DbQuery, a:DbqNode, b:DbqNode | op:DbqOp] -> [* | n:DbqNode]
word __dbq_node
    let q:DbQuery a:DbqNode b:DbqNode op:DbqOp in
        q.arena@ DbqNode.size arena_zalloc as DbqNode let n:DbqNode in
            op n.op!  a n.a!  b n.b!  DBQ_NONE n.affinity!  DBQ_NONE n.how!  DBQ_NONE n.as!  DBQ_NONE n.by!
            "" n.name!  "" n.of!  "" n.text!  "" n.alias!
            a if a.depth@ else 0 end b if b.depth@ else 0 end max 1 + n.depth!
            n.depth@ q.nodes@ max q.nodes!
            n
        end
    end
end

#__dbq_named [*, q:DbQuery, op:DbqOp | name:str] -> [* | n:DbqNode]
word __dbq_named
    let q:DbQuery op:DbqOp name:str in
        q 0 as DbqNode 0 as DbqNode op __dbq_node let n:DbqNode in name n.name! n end
    end
end

#__dbq_int [*, q:DbQuery | v:int] -> [* | n:DbqNode]
word __dbq_int
    let q:DbQuery v in
        q DbqOp.value "" __dbq_named let n:DbqNode in SqKind.int n.value.kind! v n.value.v! n end
    end
end

#__dbq_null [* | q:DbQuery] -> [* | n:DbqNode]
word __dbq_null DbqOp.value "" __dbq_named end

#__dbq_add [*, q:DbQuery, n:DbqNode | arg:DbqNode] -> [*]
# One more in the node's list.
word __dbq_add
    let q:DbQuery n:DbqNode arg:DbqNode in
        n.last@ if n.last@ arg DbqNode.next! else arg n.list! end
        arg n.last!  n.count@ 1 + n.count!
        arg.depth@ 1 + n.depth@ max n.depth!  n.depth@ q.nodes@ max q.nodes!
    end
end

#__dbq_unquote [*, q:DbQuery | s:str] -> [* | s:str]
# A quoted name or text without its quotes.
word __dbq_unquote
    let q:DbQuery s:str in
        s.ptr u8@ let mark in
            mark '[' == if s.ptr 1 + s.len 2 - ret end
            q.arena@ s.len arena_alloc 0 let to n in
                1 let i in
                    while i s.len 1 - < do
                        s.ptr i + u8@ let ch in to n + ch u8!  n 1 + n!  i ch mark == if 2 else 1 end + i! end
                    end
                end
                to n
            end
        end
    end
end

#__dbq_number [*, q:DbQuery | s:str] -> [* | n:DbqNode]
word __dbq_number
    let q:DbQuery s:str in
        q 0 __dbq_int let n:DbqNode in
            s _sq_number_text drop nip s _sq_text_int let real v fits in
                real not fits and if v n.value.v!
                else SqKind.real n.value.kind! s _sq_text_real n.value.v! end
            end
            n
        end
    end
end

#__dbq_text [*, q:DbQuery | s:str] -> [* | n:DbqNode]
word __dbq_text
    let q:DbQuery s:str in
        q 0 __dbq_int let n:DbqNode in SqKind.text n.value.kind! s n.value.n! n.value.v! n end
    end
end

#__dbq_digits [* | s:str] -> [* | v:int]
# Hexadecimal digits.
word __dbq_digits
    0 let s:str v in
        s.len for i in v 4 shl s.ptr i + u8@ dup '9' <= if '0' - else 32 bor 'a' - 10 + end bor v! end
        v
    end
end

#__dbq_blob [*, q:DbQuery | s:str] -> [* | n:DbqNode]
word __dbq_blob
    let q:DbQuery s:str in
        q.arena@ s.len 2 / 1 + arena_alloc let to in
            s.len 2 / for i in to i + s.ptr i 2 * + 2 __dbq_digits u8! end
            q to s.len 2 / __dbq_text let n:DbqNode in SqKind.blob n.value.kind! n end
        end
    end
end

#__dbq_source [*, q:DbQuery, name:str, alias:str | left:flag] -> [* | s:DbqSource]
word __dbq_source
    let q:DbQuery name:str alias:str left in
        q.arena@ DbqSource.size arena_zalloc as DbqSource let s:DbqSource in
            name s.name!  alias.len if alias else name end s.alias!  left s.left!
            q.sources@ s da_push q.sources!
            s
        end
    end
end

#__dbq_result [*, n:DbqNode | q:DbQuery] -> [*]
# One more of the results.
word __dbq_result
    let n:DbqNode q:DbQuery in
        q.results@ 0 == if q DbqOp.value "" __dbq_named q.results! end
        q q.results@ n __dbq_add
    end
end

#__dbq_deepen [*, q:DbQuery, n:DbqNode | part:DbqNode] -> [*]
word __dbq_deepen
    let q:DbQuery n:DbqNode part:DbqNode in
        part.depth@ 1 + n.depth@ max n.depth!  n.depth@ q.nodes@ max q.nodes!
    end
end

#__dbq_negated [*, q:DbQuery | a:DbqNode] -> [* | n:DbqNode]
word __dbq_negated
    let q:DbQuery a:DbqNode in
        # (the least integer has no positive)
        a.op@ DbqOp.value == if a.name@ "9223372036854775808" streq if q 0x8000000000000000 __dbq_int ret end end
        q a 0 as DbqNode DbqOp.neg __dbq_node
    end
end

grammar _DbqSql with q:DbQuery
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
    rule result "a column" = "*" { q DbqOp.star "" __dbq_named q __dbq_result }
        / t:name "." "*" { q DbqOp.star t __dbq_named q __dbq_result }
        / x:<e:expr> (K_AS a:label / a:label)? { x trim e.text! a e.alias! e q __dbq_result }
    rule label "a name" -> str = name / string
    rule tables = table (("," { 0 q.left! } / joining) table on?)*
    rule joining = K_NATURAL { "NATURAL JOIN is not supported: name the columns in ON" peg peg_fail }
        / (K_RIGHT / K_FULL) { "RIGHT and FULL JOIN are not supported" peg peg_fail }
        / K_LEFT K_OUTER? K_JOIN { 1 q.left! }
        / (K_CROSS / K_INNER)? K_JOIN { 0 q.left! }
    rule on = K_ON e:expr { q.sources@ da_last as DbqSource let s:DbqSource in e s.on! end }
        / K_USING { "USING is not supported: ON a.x = b.x says the same" peg peg_fail }
    rule table "a table" = "(" { "a SELECT or a join in parentheses is not supported in FROM" peg peg_fail }
        / t:name ("." u:name { t "main" streq_ci not if "only tables of the file itself (main) can be read" peg peg_fail end u t! })?
          ("(" { "functions that give tables are not supported" peg peg_fail })?
          (K_AS a:label / a:name)?
          (K_INDEXED { "INDEXED BY is not supported" peg peg_fail })?
          { q t a q.left@ __dbq_source drop }
    rule orders = order ("," order)*
    rule order = d:none n:none e:expr (K_DESC { 1 d! } / K_ASC)? (K_NULLS (K_FIRST { 1 n! } / K_LAST { 2 n! }))? {
        q.orders@ 0 == if q DbqOp.value "" __dbq_named q.orders! end
        # (a node of its own: the expression can be a result too)
        q e 0 as DbqNode DbqOp.pos __dbq_node let x:DbqNode in
            d x.desc! n x.nulls! q q.orders@ x __dbq_add
        end
    }
    rule none -> int = { 0 }
    rule exprs -> DbqNode = n:list_new a:expr { q n a __dbq_add } ("," b:expr { q n b __dbq_add })* { n }
    rule list_new -> DbqNode = { q DbqOp.value "" __dbq_named }

    rule expr "an expression" -> DbqNode = a:conjunction (K_OR b:conjunction { q a b DbqOp.or __dbq_node a! })* { a }
    rule conjunction -> DbqNode = a:inverse (K_AND b:inverse { q a b DbqOp.and __dbq_node a! })* { a }
    rule inverse -> DbqNode = K_NOT a:inverse { q a 0 as DbqNode DbqOp.not __dbq_node } / comparison
    rule comparison -> DbqNode = a:relation (
          ("==" / "=") b:relation { q a b DbqOp.eq __dbq_node a! }
        / ("<>" / "!=") b:relation { q a b DbqOp.ne __dbq_node a! }
        / K_IS K_NOT K_DISTINCT K_FROM b:relation { q a b DbqOp.is __dbq_node a! }
        / K_IS K_DISTINCT K_FROM b:relation { q a b DbqOp.isnot __dbq_node a! }
        / K_IS K_NOT b:relation { q a b DbqOp.isnot __dbq_node a! }
        / K_IS b:relation { q a b DbqOp.is __dbq_node a! }
        / K_ISNULL { q a q __dbq_null DbqOp.is __dbq_node a! }
        / (K_NOTNULL / K_NOT K_NULL) { q a q __dbq_null DbqOp.isnot __dbq_node a! }
        / m:negated? (
              K_BETWEEN b:relation K_AND c:relation {
                  q a b DbqOp.between __dbq_node a! c a.c! m a.no! q a c __dbq_deepen }
            / K_LIKE b:relation e:escape? { q a b DbqOp.like __dbq_node a! e a.c! m a.no! e if q a e __dbq_deepen end }
            / K_GLOB b:relation { q a b DbqOp.glob __dbq_node a! m a.no! }
            / K_IN l:members { q a 0 as DbqNode DbqOp.among __dbq_node a!
                  l.list@ a.list! l.count@ a.count! m a.no! q a l __dbq_deepen }
            / (K_REGEXP / K_MATCH) { "REGEXP and MATCH are not supported" peg peg_fail }
          )
        )* { a }
    rule negated -> int = K_NOT { 1 }
    rule escape -> DbqNode = K_ESCAPE relation
    rule members -> DbqNode = "(" K_SELECT { "a SELECT inside another is not supported" peg peg_fail q __dbq_null }
        / "(" exprs ")" / "(" ")" { q __dbq_null }
        / name { drop drop "IN takes a list in parentheses here" peg peg_fail q __dbq_null }
    rule relation -> DbqNode = a:bits (
          "<=" b:bits { q a b DbqOp.le __dbq_node a! }
        / ">=" b:bits { q a b DbqOp.ge __dbq_node a! }
        / "<" ![>] b:bits { q a b DbqOp.lt __dbq_node a! }
        / ">" b:bits { q a b DbqOp.gt __dbq_node a! }
        )* { a }
    rule bits -> DbqNode = a:sum (
          "<<" b:sum { q a b DbqOp.shl __dbq_node a! }
        / ">>" b:sum { q a b DbqOp.shr __dbq_node a! }
        / "&" b:sum { q a b DbqOp.bitand __dbq_node a! }
        / "|" ![|] b:sum { q a b DbqOp.bitor __dbq_node a! }
        )* { a }
    rule sum -> DbqNode = a:product (
          "+" b:product { q a b DbqOp.add __dbq_node a! }
        / "->" { "-> and ->> are not supported" peg peg_fail }
        / "-" b:product { q a b DbqOp.sub __dbq_node a! }
        )* { a }
    rule product -> DbqNode = a:joined (
          "*" b:joined { q a b DbqOp.mul __dbq_node a! }
        / "/" b:joined { q a b DbqOp.div __dbq_node a! }
        / "%" b:joined { q a b DbqOp.mod __dbq_node a! }
        )* { a }
    rule joined -> DbqNode = a:collated ("||" b:collated { q a b DbqOp.concat __dbq_node a! })* { a }
    rule collated -> DbqNode = a:unary (K_COLLATE c:label { q a 0 as DbqNode DbqOp.collate __dbq_node a! c a.name! })* { a }
    rule unary -> DbqNode = "-" a:unary { q a __dbq_negated }
        / "+" a:unary { q a 0 as DbqNode DbqOp.pos __dbq_node }
        / "~" a:unary { q a 0 as DbqNode DbqOp.bitnot __dbq_node }
        / primary
    rule primary "a value" -> DbqNode = K_NULL { q __dbq_null }
        / case
        / K_CAST "(" a:expr K_AS t:type ")" { q a 0 as DbqNode DbqOp.cast __dbq_node let n:DbqNode in t n.name! n end }
        / K_EXISTS { "a SELECT inside another is not supported" peg peg_fail q __dbq_null }
        / d:hexadecimal {
            d.len 16 > if "a hexadecimal number has up to 16 digits" peg peg_fail end
            q d __dbq_digits __dbq_int }
        / d:number { q d __dbq_number let n:DbqNode in d n.name! n end }
        / d:blob { d.len 1 band if "a blob has two digits for each byte" peg peg_fail end q d __dbq_blob }
        / s:string { q s __dbq_text }
        / "(" K_SELECT { "a SELECT inside another is not supported" peg peg_fail q __dbq_null }
        / "(" expr ")"
        / f:name "(" n:call_new (K_DISTINCT { 1 n.distinct! })? ("*" { q DbqOp.star "" __dbq_named n.a! } / a:expr { q n a __dbq_add } ("," b:expr { q n b __dbq_add })* { })?
          ")" ((K_FILTER "(") { "FILTER is not supported" peg peg_fail })?
          ((K_OVER ("(" / name { drop drop })) { "windows (OVER) are not supported" peg peg_fail })? { f n.name! n }
        / c:column
        / ("?" / [:@$]) { "there are no values for parameters here" peg peg_fail q __dbq_null }
    rule call_new -> DbqNode = { q DbqOp.call "" __dbq_named }
    rule column -> DbqNode = t:name "." c:name ("." { "write table.column" peg peg_fail })? { q DbqOp.column c __dbq_named let n:DbqNode in t n.of! n end }
        / x:<c:name> { q DbqOp.column c __dbq_named let n:DbqNode in x trim nip c.len != n.quoted! n end }
    rule case -> DbqNode = K_CASE n:case_new (a:expr { a n.a! q n a __dbq_deepen })?
        (K_WHEN w:expr K_THEN t:expr { q n w __dbq_add q n t __dbq_add })+
        (K_ELSE e:expr { e n.c! q n e __dbq_deepen })? K_END { n }
    rule case_new -> DbqNode = { q DbqOp.choice "" __dbq_named }
    rule type "a type" -> str = <word+ ("(" "-"? number ("," "-"? number)? ")")?>
    rule word -> str = plain
    rule name "a name" -> str = plain / quoted { let a:str in q a __dbq_unquote end }
    rule string "a text" -> str = text { let a:str in q a __dbq_unquote end }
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

# ---------------------------------------------------------------------------
#  What the names mean
# ---------------------------------------------------------------------------

const _DBQ_ALIAS 1              # the name of a result can be used here
const _DBQ_SUMS 2               # and a count, sum ...

#__dbq_table [*, q:DbQuery | i:int] -> [* | s:DbqSource]
word __dbq_table let q:DbQuery i in q.sources@ i da_get as DbqSource end end

#__dbq_how [* | how:int] -> [* | how:int]
# A collation to compare with: the bytes when there is none.
word __dbq_how
    let how in
        how SqCollation.other as int == if "a collation that the program which made the file brings along is needed for this: it is not known here" __dbq_wrong end
        how DBQ_NONE == if SqCollation.binary as int else how end
    end
end

#__dbq_by [*, a:DbqNode | b:DbqNode] -> [* | how:int]
# How the two are compared.
word __dbq_by
    let a:DbqNode b:DbqNode in
        a.fixed@ if a.how@
        elif b.fixed@ if b.how@
        elif a.how@ DBQ_NONE != if a.how@
        else b.how@ end
        __dbq_how
    end
end

#__dbq_as [*, a:int | b:int] -> [* | affinity:int]
# The affinity that is put on both values of a comparison, from theirs.
word __dbq_as
    let a b in
        a DBQ_NONE == if b
        elif b DBQ_NONE == if a
        elif a SqAffinity.numeric as int >= b SqAffinity.numeric as int >= or if SqAffinity.numeric as int
        else DBQ_NONE end
        let as_ in
            as_ SqAffinity.numeric as int >= if SqAffinity.numeric as int
            elif as_ SqAffinity.text as int == if as_ else DBQ_NONE end
        end
    end
end

#__dbq_pick [*, n:DbqNode | part:DbqNode] -> [*]
# What the node takes over from a part of it.
word __dbq_pick
    let n:DbqNode part:DbqNode in
        part if
            n.refs@ part.refs@ bor n.refs!
            n.has_sums@ part.has_sums@ bor n.has_sums!
            part.fixed@ n.fixed@ not and if 1 n.fixed! part.how@ n.how! end
        end
    end
end

#__dbq_first_how [* | n:DbqNode] -> [* | how:int]
# The collation of the first argument that has one.
word __dbq_first_how
    DbqNode.list@ let arg:DbqNode in
        while arg do arg.how@ DBQ_NONE != if arg.how@ __dbq_how ret end arg.next@ arg! end
        SqCollation.binary as int
    end
end

#__dbq_is_rowid? [* | name:str] -> [* | flag:flag]
word __dbq_is_rowid?
    let s:str in s "rowid" streq_ci s "_rowid_" streq_ci or s "oid" streq_ci or end
end

#__dbq_needs [*, q:DbQuery, source:int, col:int | n:DbqNode] -> [*]
# Makes n that column.
word __dbq_needs
    let q:DbQuery source col n:DbqNode in
        q source __dbq_table let s:DbqSource in
            s.table@ let t:SqTable in
                col t.rowid@ == t.keyed@ not and if SQ_ROWID col! end
                DbqOp.column n.op!  source n.source!  col n.col!  1 source shl n.refs!
                col SQ_ROWID == if
                    SqAffinity.integer as int n.affinity!
                    t.rowid@ 0 >= if t t.rowid@ sq_column_at SqColumn.name@ else "rowid" end n.name!
                else
                    t col sq_column_at let c:SqColumn in
                        c.slot@ 0 < if t.name@ c.name@ "the column %s.%s is computed when it is read and not in the file: it cannot be used here" sprintf __dbq_fail end
                        c.affinity@ as int n.affinity!  c.collation@ as int n.how!  c.name@ n.name!
                    end
                end
                s.used@ col da_find 0 < if s.used@ col da_push s.used! end
            end
        end
    end
end

#__dbq_column [*, q:DbQuery, n:DbqNode | mode:int] -> [* | n:DbqNode]
# The node for a name: a column, a result, true or false.
word __dbq_column
    0 0 0 0 let q:DbQuery n:DbqNode mode found source col tables in
        q.sources@ da_len for i in
            q i __dbq_table let s:DbqSource in
                n.of@ let of:str in of.len 0 == of s.alias@ streq_ci or end if
                    tables 1 + tables!
                    s.table@ sq_column_count for k in
                        s.table@ k sq_column_at SqColumn.name@ n.name@ streq_ci if found 1 + found!  i source!  k col! end
                    end
                end
            end
        end
        found 0 == n.name@ __dbq_is_rowid? and if
            q.sources@ da_len for i in
                q i __dbq_table let s:DbqSource in
                    n.of@ let of:str in of.len 0 == of s.alias@ streq_ci or end s.table@ SqTable.keyed@ not and if
                        found 1 + found!  i source!  SQ_ROWID col!
                    end
                end
            end
        end
        found 1 > if n.name@ "%s: more than one table has this column; write table.column" sprintf __dbq_fail end
        found if q source col n __dbq_needs n ret end
        n.of@ let of:str in
            of.len if
                tables if of n.name@ else 0 "" end let a:str b:str in
                    tables if a b "the table %s has no column %s" sprintf else of "there is no table %s in FROM" sprintf end __dbq_fail
                end
            end
        end
        mode _DBQ_ALIAS band if
            q.results@ DbqNode.list@ let r:DbqNode in
                while r do
                    r.alias@ n.name@ streq_ci if
                        r.has_sums@ mode _DBQ_SUMS band not and if n.name@ "%s is a count or sum: it cannot be used here" sprintf __dbq_fail end
                        # (a copy, so that it can stand in another list)
                        q.arena@ DbqNode.size arena_alloc as DbqNode let to:DbqNode in
                            to r DbqNode.size memcpy 2drop 0 to.next!
                            to.op@ DbqOp.sums == if q.sums@ to da_push q.sums! end
                            0 to.sb!
                            to
                        end
                        ret
                    end
                    r.next@ r!
                end
            end
        end
        n.quoted@ not if
            n.name@ "true" streq_ci if q 1 __dbq_int ret end
            n.name@ "false" streq_ci if q 0 __dbq_int ret end
        end
        n.quoted@ if n.name@ "there is no column \"%s\" (a text is written in single quotes)"
        elif q.sources@ da_len 0 == if n.name@ "there is no column %s: there is no FROM"
        else n.name@ "there is no column %s" end sprintf __dbq_fail
    end
end

#__dbq_function [* | n:DbqNode] -> [*]
# Which function the call is, and whether it has the arguments for it.
word __dbq_function
    let n:DbqNode in
        n.name@ let name:str in
            name.len halloc let low in
                defer low hfree end
                low name.ptr name.len memcpy 2drop
                low name.len to_lower! let s:str in
                    s match
                        ["count"] => DbqFn.counted 0 1
                        ["sum"] => DbqFn.sum 1 1
                        ["total"] => DbqFn.total 1 1
                        ["avg"] => DbqFn.avg 1 1
                        ["min"] => n.count@ 1 == if DbqFn.min else DbqFn.least end 1 100
                        ["max"] => n.count@ 1 == if DbqFn.max else DbqFn.greatest end 1 100
                        ["group_concat"] => DbqFn.concat 1 2
                        ["string_agg"] => DbqFn.concat 2 2
                        ["abs"] => DbqFn.abs 1 1
                        ["lower"] => DbqFn.lower 1 1
                        ["upper"] => DbqFn.upper 1 1
                        ["length"] => DbqFn.length 1 1
                        ["substr"] => DbqFn.substr 2 3
                        ["substring"] => DbqFn.substr 2 3
                        ["trim"] => DbqFn.trim 1 2
                        ["ltrim"] => DbqFn.ltrim 1 2
                        ["rtrim"] => DbqFn.rtrim 1 2
                        ["replace"] => DbqFn.replace 3 3
                        ["instr"] => DbqFn.instr 2 2
                        ["round"] => DbqFn.round 1 2
                        ["coalesce"] => DbqFn.coalesce 2 100
                        ["ifnull"] => DbqFn.coalesce 2 2
                        ["nullif"] => DbqFn.nullif 2 2
                        ["typeof"] => DbqFn.typeof 1 1
                        ["iif"] => DbqFn.iif 3 3
                        ["hex"] => DbqFn.hex 1 1
                        ["sign"] => DbqFn.sign 1 1
                        ["char"] => DbqFn.chars 1 100
                        ["unicode"] => DbqFn.unicode 1 1
                        [_] => name "there is no function %s here" sprintf __dbq_fail 0 0 0
                    end
                    let fn least most in
                        fn n.fn!
                        n.count@ least < n.count@ most > or if name n.count@ "%s: %d is not a number of arguments it takes" sprintf __dbq_fail end
                        n.a@ fn DbqFn.counted != and if name "%s(*): only count takes a *" sprintf __dbq_fail end
                        n.distinct@ if
                            fn DbqFn.concat > if name "%s does not take DISTINCT" sprintf __dbq_fail end
                            n.count@ 1 != if name "%s(DISTINCT ...) takes one argument" sprintf __dbq_fail end
                        end
                    end
                end
            end
        end
    end
end

#__dbq_resolve [*, q:DbQuery, n:DbqNode | mode:int] -> [* | n:DbqNode]
# Finds what the names in the expression mean, and what it is compared as;
# another node can stand for it then.
word __dbq_resolve
    let q:DbQuery n:DbqNode mode in
        n 0 == if n ret end
        n.ready@ if n ret end
        n.op@ DbqOp.star == if "* stands alone, or in count(*)" __dbq_wrong end
        n.op@ DbqOp.column == if
            q n mode __dbq_column let to:DbqNode in 1 to.ready! to ret end
        end
        n.op@ DbqOp.call == if
            n __dbq_function
            n.fn@ DbqFn.concat <= if
                mode _DBQ_SUMS band not if n.name@ "%s cannot be used here: it is of many rows" sprintf __dbq_fail end
                DbqOp.sums n.op!  mode _DBQ_SUMS bxor mode!
                n.a@ if 0 n.a! end
            end
        end
        # CASE x WHEN y is CASE WHEN x = y
        n.op@ DbqOp.choice == n.a@ and if
            n.list@ 0 let w:DbqNode before:DbqNode in
                while w do
                    q n.a@ w DbqOp.eq __dbq_node let x:DbqNode in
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
        n.op@ DbqOp.is == n.op@ DbqOp.isnot == or if
            n.b@ let b:DbqNode in
                # (for SQLite x IN () is the word false itself)
                b.op@ DbqOp.among == if b.count@ 0 == if
                    q b.no@ __dbq_int n.b!  n.op@ DbqOp.isnot == n.no!  DbqOp.truth n.op!
                end end
                b.op@ DbqOp.column == if
                    q b mode __dbq_resolve let to:DbqNode in
                        to n.b!
                        to.op@ DbqOp.value == if
                            n.op@ DbqOp.isnot == n.no!  DbqOp.truth n.op!
                        end
                    end
                end
            end
        end
        q n.a@ mode __dbq_resolve n.a!  q n.b@ mode __dbq_resolve n.b!  q n.c@ mode __dbq_resolve n.c!
        0 n.list@ 0 let before:DbqNode arg:DbqNode next:DbqNode in
            while arg do
                arg.next@ next!
                q arg mode __dbq_resolve let to:DbqNode in
                    next to.next!
                    before if to before.next! else to n.list! end
                    to before!
                end
                next arg!
            end
        end
        n n.a@ __dbq_pick  n n.b@ __dbq_pick
        n.list@ let arg:DbqNode in while arg do n arg __dbq_pick arg.next@ arg! end end
        n n.c@ __dbq_pick
        n.a@ n.b@ let a:DbqNode b:DbqNode in
            n.op@ match
                [DbqOp.collate] =>
                    n.name@ sq_collation as int n.how!  1 n.fixed!  a.affinity@ n.affinity!
                    n.how@ SqCollation.other as int == if n.name@ "there is no collation %s here: BINARY, NOCASE and RTRIM are known" sprintf __dbq_fail end
                [DbqOp.cast] => a.how@ n.how!  n.name@ sq_affinity as int n.affinity!
                [DbqOp.pos] => a.how@ n.how!
                [DbqOp.eq | DbqOp.ne | DbqOp.lt | DbqOp.le | DbqOp.gt | DbqOp.ge | DbqOp.is | DbqOp.isnot] =>
                    a.affinity@ b.affinity@ __dbq_as n.as!  a b __dbq_by n.by!
                [DbqOp.between] =>
                    a.affinity@ b.affinity@ __dbq_as n.as!  a b __dbq_by n.by!
                    a.affinity@ n.c@ DbqNode.affinity@ __dbq_as n.as_too!  a n.c@ __dbq_by n.by_too!
                [DbqOp.among] =>
                    a.affinity@ DBQ_NONE __dbq_as n.as!
                    # (SQLite makes x = y of x IN (y))
                    n.count@ 1 == if n.list@ DbqNode.refs@ 0 == else 0 end if a n.list@ __dbq_by else a.how@ __dbq_how end n.by!
                [DbqOp.call | DbqOp.sums] =>
                    n.fn@ let fn in
                        fn DbqFn.min == fn DbqFn.max == or fn DbqFn.least == or fn DbqFn.greatest == or fn DbqFn.nullif == or n.distinct@ or if
                            n __dbq_first_how n.by!
                        end
                    end
                [_] =>
            end
        end
        n.op@ DbqOp.sums == if 1 n.has_sums! q.sums@ n da_push q.sums! end
        1 n.ready!
        n
    end
end

#__dbq_star [*, q:DbQuery, of:str | n:DbqNode] -> [*]
# The columns that a * among the results stands for, added to the list n.
word __dbq_star
    0 let q:DbQuery of:str n:DbqNode found in
        q.sources@ da_len 0 == if "* needs a FROM" __dbq_wrong end
        q.sources@ da_len for i in
            q i __dbq_table let s:DbqSource in
                of.len 0 == of s.alias@ streq_ci or if
                    1 found!
                    s.table@ sq_column_count for k in
                        q DbqOp.column "" __dbq_named let x:DbqNode in
                            q i k x __dbq_needs  1 x.ready!  q n x __dbq_add
                        end
                    end
                end
            end
        end
        found not if of "there is no table %s in FROM" sprintf __dbq_fail end
    end
end

#__dbq_listed [*, q:DbQuery, list:DbqNode, mode:int | what:str] -> [*]
# Resolves the terms of a GROUP BY or ORDER BY: a number is that result.
word __dbq_listed
    let q:DbQuery list:DbqNode mode what:str in
        0 list.list@ 0 let before:DbqNode term:DbqNode next:DbqNode in
            while term do
                term.next@ next!
                # (ORDER BY's are each in a node that says how)
                what.ptr u8@ 'O' == let order in
                    order if term.a@ else term end let x:DbqNode in
                        x 0 as DbqNode let core:DbqNode under:DbqNode in
                            while core.op@ DbqOp.collate == do core under! core.a@ core! end
                            0 let to:DbqNode in
                                core.op@ DbqOp.neg == core.op@ DbqOp.pos == or if core.a@ else core end let digits:DbqNode in
                                    digits.op@ DbqOp.value == digits.name@ nip and if digits.value.kind@ SqKind.int == digits.value.v@ 0x7fffffff <= and else 0 end if
                                        core.op@ DbqOp.neg == if 0 else digits.value.v@ end let k in
                                            k 1 < k q.results@ DbqNode.count@ > or if what q.results@ DbqNode.count@ "%s: a number is one of the %d results" sprintf __dbq_fail end
                                            q.results@ DbqNode.list@ to!
                                            k 1 - for i in to.next@ to! end
                                        end
                                    end
                                end
                                # the name of a result comes before a column's in ORDER BY
                                to 0 == order and core.op@ DbqOp.column == and if
                                    core.of@ nip 0 == if
                                        q.results@ DbqNode.list@ let r:DbqNode in
                                            while r do r.alias@ core.name@ streq_ci if r to! break end r.next@ r! end
                                        end
                                    end
                                end
                                to if
                                    to.has_sums@ mode _DBQ_SUMS band not and if what "%s: this result is a count or sum" sprintf __dbq_fail end
                                    # (a node that has the result's value, for it can be in one list only)
                                    q to 0 as DbqNode DbqOp.collate __dbq_node let link:DbqNode in
                                        to.how@ link.how!  to.affinity@ link.affinity!  to.refs@ link.refs!  to.fixed@ link.fixed!  to.has_sums@ link.has_sums!
                                        1 link.ready!
                                        under if link under.a! else link x! end
                                    end
                                end
                            end
                        end
                        q x mode __dbq_resolve let to:DbqNode in
                            order if
                                to term.a!  to.how@ term.how!  to.refs@ term.refs!  to.has_sums@ term.has_sums!  1 term.ready!
                            else
                                # (its own node too, for a column can be in two lists)
                                to.next@ if q to 0 as DbqNode DbqOp.collate __dbq_node let link:DbqNode in to.how@ link.how! to.refs@ link.refs! 1 link.ready! link to! end end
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

#__dbq_null! [* | n:DbqNode] -> [*]
word __dbq_null! let n:DbqNode in SqKind.null n.value.kind! 0 n.value.v! 0 n.value.n! end end

#__dbq_int! [*, v:int | n:DbqNode] -> [*]
word __dbq_int! let v n:DbqNode in SqKind.int n.value.kind! v n.value.v! 0 n.value.n! end end

#__dbq_real! [*, x:float | n:DbqNode] -> [*]
word __dbq_real! let x:float n:DbqNode in x fnan? if n __dbq_null! else SqKind.real n.value.kind! x n.value.v! 0 n.value.n! end end end

#__dbq_text! [*, s:str | n:DbqNode] -> [*]
word __dbq_text! let s:str n:DbqNode in SqKind.text n.value.kind! s n.value.n! n.value.v! end end

#__dbq_value! [*, v:SqValue | n:DbqNode] -> [*]
word __dbq_value! let v:SqValue n:DbqNode in v.kind@ n.value.kind! v.v@ n.value.v! v.n@ n.value.n! end end

#__dbq_copy [*, v:SqValue | to:SqValue] -> [*]
word __dbq_copy let v:SqValue to:SqValue in v.kind@ to.kind! v.v@ to.v! v.n@ to.n! end end

#__dbq_sb [*, q:DbQuery | n:DbqNode] -> [* | sb:ptr]
# The node's room for a text, empty.
word __dbq_sb
    let q:DbQuery n:DbqNode in
        n.sb@ 0 == if 32 strbuf_new n.sb!  q.bufs@ n.sb@ da_push q.bufs! end
        n.sb@ strbuf_reset
    end
end

#__dbq_utf8 [* | q:DbQuery] -> [*]
# A blob is taken as a text, or a text as a blob: only the same bytes are the
# same in both.
word __dbq_utf8
    let q:DbQuery in
        q.file@ DbvFile.db@ Sqlite.encoding@ 1 > if "a blob as a text, or a text as a blob, is not supported in a file with UTF-16 texts" __dbq_wrong end
    end
end

#__dbq_put [*, q:DbQuery, sb:ptr | v:SqValue] -> [* | sb:ptr]
# Appends the value as a text.
word __dbq_put
    let q:DbQuery sb v:SqValue in
        v.kind@ match
            [SqKind.text] => sb v.v@ as ptr v.n@ strbuf_append
            [SqKind.int] => sb v.v@ strbuf_append_int
            [SqKind.real] => sb v.v@ as float _sq_real_text
            [SqKind.blob] => q __dbq_utf8 sb v.v@ as ptr v.n@ strbuf_append
            [_] => sb
        end
    end
end

#__dbq_str [*, q:DbQuery, v:SqValue | sb:ptr] -> [* | s:str]
# The value as a text, made in sb when it is none.
word __dbq_str
    let q:DbQuery v:SqValue sb in
        v.kind@ SqKind.text == if v.v@ as ptr v.n@ else q sb strbuf_reset v __dbq_put strbuf_str end
    end
end

#__dbq_c [* | s:str] -> [* | s:str]
# Up to a NUL: some functions look no further.
word __dbq_c
    let s:str in s.ptr s.len 0 index_of_byte let i in i 0 < if s else s.ptr i end end end
end

#__dbq_num [* | v:SqValue] -> [*, x | kind:SqKind]
# The value to compute with: an integer or a double.
word __dbq_num
    let v:SqValue in
        v.kind@ let k:SqKind in
            k SqKind.text == k SqKind.blob == or not if v.v@ k ret end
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

#__dbq_real [* | v:SqValue] -> [* | x:float]
word __dbq_real __dbq_num let x k in k SqKind.int == if x int>float elif k SqKind.real == if x as float else 0.0 as float end end end

#__dbq_cut [* | x:float] -> [* | n:int]
# The double as an integer, without what is after its point.
word __dbq_cut
    let x:float in
        x -9223372036854775808.0 f<= if 0x8000000000000000 ret end
        x 9223372036854775807.0 f>= if 0x7fffffffffffffff ret end
        x float>int
    end
end

#__dbq_whole [* | v:SqValue] -> [* | n:int]
# The value as an integer.  (Of a text, the digits before a point.)
word __dbq_whole
    let v:SqValue in
        v.kind@ match
            [SqKind.int] => v.v@
            [SqKind.real] => v.v@ as float __dbq_cut
            [SqKind.null] => 0
            [_] => v.v@ as ptr v.n@ _sq_text_int drop
        end
    end
end

#__dbq_small [* | v:SqValue] -> [* | n:int]
# The same in 32 bits: SQLite's functions take no more of an integer.
word __dbq_small __dbq_whole 32 shl 32 sar end

#__dbq_truth [* | v:SqValue] -> [* | t:int]
# 0: false, 1: true, 2: NULL.
word __dbq_truth
    let v:SqValue in
        v.kind@ SqKind.null == if 2
        elif v.kind@ SqKind.int == if v.v@ 0 !=
        else v __dbq_real 0.0 f!= end
    end
end

#__dbq_order [*, q:DbQuery, a:SqValue, b:SqValue | by:int] -> [* | order:int]
word __dbq_order
    let q:DbQuery a:SqValue b:SqValue by in
        by SqCollation.binary as int == a.kind@ SqKind.text == and b.kind@ SqKind.text == and if
            q.file@ DbvFile.db@ Sqlite.encoding@ let code in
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

#__dbq_textual [*, q:DbQuery, v:SqValue | sb:ptr] -> [*]
# Makes a number a text.
word __dbq_textual
    let q:DbQuery v:SqValue sb in
        v.kind@ SqKind.int == v.kind@ SqKind.real == or if q v sb __dbq_str v.n! v.v! SqKind.text v.kind! end
    end
end

#__dbq_compare [*, q:DbQuery, a:SqValue, b:SqValue, as:int | by:int] -> [* | order:int]
# Two values as a comparison has them.
word __dbq_compare
    let q:DbQuery a:SqValue b:SqValue as_ by in
        as_ DBQ_NONE != a.kind@ SqKind.text == b.kind@ SqKind.text == or and if
            q.x.addr as SqValue q.y.addr as SqValue let x:SqValue y:SqValue in
                a x __dbq_copy  b y __dbq_copy
                as_ SqAffinity.text as int == if q x q.t1@ __dbq_textual  q y q.t2@ __dbq_textual
                else x SqAffinity.numeric q.t1@ _sq_apply  y SqAffinity.numeric q.t2@ _sq_apply end
                q x y by __dbq_order
            end
        else q a b by __dbq_order end
    end
end

# ---------------------------------------------------------------------------
#  Patterns
# ---------------------------------------------------------------------------

#__dbq_low [* | cp:int] -> [* | cp:int]
word __dbq_low let c in c 'A' - 26 u< if c 32 + else c end end end

#__dbq_set [*, p:str, i:int | c:int] -> [* | next:int]
# The character against the [...] whose content begins at i: where the
# pattern goes on, or -1.
word __dbq_set
    0 0 0 let p:str i c before seen not_ in
        i p.len < if p.ptr i + u8@ '^' == else 0 end if 1 not_! i 1 + i! end
        i p.len < if p.ptr i + u8@ ']' == else 0 end if c ']' == seen! i 1 + i! end
        begin
            i p.len >= if -1 ret end
            p.ptr i + p.len i - utf8_decode let d size in
                i size + i!
                d ']' == if break end
                d '-' == before 0 > and i p.len < and if p.ptr i + u8@ ']' != else 0 end if
                    p.ptr i + p.len i - utf8_decode let e size_too in
                        i size_too + i!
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

#__dbq_same_low? [*, a:ptr, b:ptr | n:int] -> [* | flag:flag]
# Whether n bytes are the same but for the case of ASCII letters.
word __dbq_same_low?
    let a b n in
        n for i in
            a i + u8@ b i + u8@ let x y in x y != if x __dbq_low y __dbq_low != if 0 ret end end end
        end
        1
    end
end

#__dbq_plain? [* | p:str] -> [* | flag:flag]
# Whether the pattern of a LIKE has ASCII characters and % only.
word __dbq_plain?
    let p:str in
        p.len for i in p.ptr i + u8@ let b in b 127 > b '_' == or if 0 ret end end end
        1
    end
end

#__dbq_percent [* | p:str] -> [* | i:int]
# Where its first % is, -1: it has none.  (a pattern is short)
word __dbq_percent let p:str in p.len for i in p.ptr i + u8@ '%' == if i ret end end -1 end end

#__dbq_like_plain? [*, s:str | p:str] -> [* | flag:flag]
# The same as __dbq_matches? for such a pattern, byte by byte: what is between
# two % has to be there, in this order.
word __dbq_like_plain?
    0 0 let s:str p:str i first in
        p __dbq_percent let k in
            k 0 < if s.len p.len == if s.ptr p.ptr p.len __dbq_same_low? else 0 end ret end
            s.len k < if 0 ret end
            s.ptr p.ptr k __dbq_same_low? not if 0 ret end
            k i!
            p.ptr k 1 + + p.len k 1 + - p!
        end
        begin
            p __dbq_percent let k in
                k 0 < if
                    s.len i - p.len < if 0 ret end
                    s.ptr s.len + p.len - p.ptr p.len __dbq_same_low? ret
                end
                k if
                    p.ptr u8@ __dbq_low first!
                    begin
                        i k + s.len > if 0 ret end
                        s.ptr i + u8@ __dbq_low first == if s.ptr i + p.ptr k __dbq_same_low? else 0 end if break end
                        i 1 + i!
                    again
                    i k + i!
                end
                p.ptr k 1 + + p.len k 1 + - p!
            end
        again
    end
end

#__dbq_matches? [*, s:str, p:str, glob:flag | escape:int] -> [* | flag:flag]
# Whether the text is as the pattern says: LIKE's % and _, or GLOB's *, ? and
# [...]; escape: LIKE's ESCAPE, -1 for none.
word __dbq_matches?
    0 0 -1 0 0 let s:str p:str glob escape i j star at_ one in
        glob if '?' else '_' end one!
        begin
            0 let good in
                j p.len < if
                    p.ptr j + p.len j - utf8_decode let c size in
                        c glob if '*' else '%' end == c escape != and if
                            j size + dup j! star!  i at_!
                            1 good!
                        elif i s.len < if
                            s.ptr i + s.len i - utf8_decode let d wide in
                                c escape == if
                                    j size + p.len < if
                                        p.ptr j + size + p.len j - size - utf8_decode let e more in
                                            e d == e __dbq_low d __dbq_low == or if 1 good! j size + more + j! end
                                        end
                                    end
                                elif glob c '[' == and if
                                    p j 1 + d __dbq_set let k in k 0 >= if 1 good! k j! end end
                                elif c one == c d == or glob not c __dbq_low d __dbq_low == and or if
                                    1 good! j size + j!
                                end
                                good if i wide + i! end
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

#__dbq_compute [*, op:DbqOp, a:SqValue, b:SqValue | n:DbqNode] -> [*]
# n is a + b, a - b, a * b, a / b or a % b: integers as long as they fit.
word __dbq_compute
    let op:DbqOp a:SqValue b:SqValue n:DbqNode in
        a.kind@ SqKind.null == b.kind@ SqKind.null == or if n __dbq_null! ret end
        a.kind@ SqKind.int == if a.v@ SqKind.int else a __dbq_num end
        b.kind@ SqKind.int == if b.v@ SqKind.int else b __dbq_num end let x j y k in
            j SqKind.int == k SqKind.int == and if
                op match
                    [DbqOp.add] => x y + dup x bxor over y bxor band 0 < not
                    [DbqOp.sub] => x y - x y bxor over x bxor band 0 < not
                    [DbqOp.mul] =>
                        x y * let z in
                            z
                            x 0 == if 1
                            elif x -1 == if y 0x8000000000000000 !=
                            elif y 0x8000000000000000 == z y == and if x 1 ==
                            elif x 0x80000000 + y 0x80000000 + bor 0x100000000 u< if 1
                            else z x / y == end
                        end
                    [_] =>
                        y 0 == if n __dbq_null! ret end
                        op DbqOp.mod == if y -1 == if 0 else x y % end 1
                        elif y -1 == if x neg x 0x8000000000000000 !=
                        else x y / 1 end
                end
                let z fits in fits if z n __dbq_int! ret end end
            end
            j SqKind.int == if x int>float else x end as float k SqKind.int == if y int>float else y end as float let v:float w:float in
                op match
                    [DbqOp.add] => v w f+ n __dbq_real!
                    [DbqOp.sub] => v w f- n __dbq_real!
                    [DbqOp.mul] => v w f* n __dbq_real!
                    [DbqOp.div] => w 0.0 f== if n __dbq_null! else v w f/ n __dbq_real! end
                    [_] =>
                        a __dbq_whole b __dbq_whole let c d in
                            d 0 == if n __dbq_null! elif d -1 == if 0.0 n __dbq_real! else c d % int>float n __dbq_real! end
                        end
                end
            end
        end
    end
end
wrapping

#__dbq_round [*, x:float | places:int] -> [* | x:float]
# x with so many decimals; what lies in the middle goes away from zero.
word __dbq_round
    let x:float places in
        x -4503599627370496.0 f< x 4503599627370496.0 f> or if x ret end
        places 0 == if x x 0.0 f< if -0.5 else 0.5 end f+ float>int int>float ret end
        x fabs let y:float in
            y places f>str_f str_copy let near:str in
                # in the middle: one binary digit more than decimals, and the last is a 5
                y 1.0 places 1 + for i in 2.0 f* end f* let z:float in
                    z 9.0e15 f< if z ffloor z f== else 0 end if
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
                                            i 1 - i!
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

#__dbq_letter [* | s:str] -> [* | n:int]
# The bytes of the first character, as SQLite steps over it.
word __dbq_letter
    let s:str in
        s.ptr u8@ 0xc0 < if 1 ret end
        1 let n in while n s.len < if s.ptr n + u8@ 0xc0 band 0x80 == else 0 end do n 1 + n! end n end
    end
end

#__dbq_letters [* | s:str] -> [* | n:int]
word __dbq_letters
    0 0 let s:str i n in
        while i s.len < do i s.ptr i + s.len i - __dbq_letter + i! n 1 + n! end
        n
    end
end

#__dbq_after [*, s:str | n:int] -> [* | i:int]
# Where n characters end.
word __dbq_after
    0 let s:str n i in
        while i s.len < n 0 > and do i s.ptr i + s.len i - __dbq_letter + i! n 1 - n! end
        i
    end
end

#__dbq_substr [*, q:DbQuery | n:DbqNode] -> [*]
word __dbq_substr
    let q:DbQuery n:DbqNode in
        n.list@ let a:DbqNode in
            a.next@ let b:DbqNode in
                b.next@ let c:DbqNode in
                    b.value.kind@ SqKind.null == c if c.value.kind@ SqKind.null == else 0 end or a.value.kind@ SqKind.null == or if n __dbq_null! ret end
                    a.value.kind@ SqKind.blob == b.value.addr as SqValue __dbq_small c if c.value.addr as SqValue __dbq_small else 1000000000 end
                    let raw from many in
                        raw if a.value.v@ as ptr a.value.n@ else q a.value.addr as SqValue q n __dbq_sb __dbq_str __dbq_c end let s:str in
                            raw s.len 0 == and if n __dbq_null! ret end
                            raw if s.len elif from 0 < if s __dbq_letters else 0 end many 0 < let len back in
                                back if many neg many! end
                                from 0 < if
                                    from len + from!
                                    from 0 < if many from + 0 max many! 0 from! end
                                elif from 0 > if from 1 - from!
                                elif many 0 > if many 1 - many! end
                                back if
                                    from many - from!
                                    from 0 < if many from + many! 0 from! end
                                end
                                many 0 max many!
                                raw if
                                    from len min from!
                                    s.ptr from + many len from - min n __dbq_text!  SqKind.blob n.value.kind!
                                else
                                    s from __dbq_after let i in
                                        s.ptr i + s.len i - let rest:str in rest.ptr rest many __dbq_after n __dbq_text! end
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

#__dbq_strip [*, s:str, set:str, left:flag | right:flag] -> [* | s:str]
# Without the characters of the set at the ends.
word __dbq_strip
    let s:str set:str left right in
        2 for side in
            side 0 == if left else right end if
                begin
                    0 0 let i cut in
                        while i set.len < do
                            set.ptr i + set.len i - __dbq_letter let k in
                                k s.len <= if
                                    side 0 == if s.ptr else s.ptr s.len + k - end set.ptr i + k memeq if k cut! break end
                                end
                                i k + i!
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

#__dbq_read [*, q:DbQuery | n:DbqNode] -> [*]
# A column's value in the row its table is on.
word __dbq_read
    let q:DbQuery n:DbqNode in
        q n.source@ __dbq_table let s:DbqSource in
            s.none@ if n __dbq_null! ret end
            s.row@ if
                s.row@ DbqRow.size + s.slots@ n.col@ 0 < if s.table@ sq_column_count else n.col@ end 8 * + @ SqValue.size * + as SqValue n __dbq_value!
                ret
            end
            n.at@ s.serial@ != if
                s.walk@ let c:SqRows in
                    n.walk@ s.walks@ != if s.walks@ n.walk!  c n.col@ _sq_slot n.slot! end
                    n.slot@ 0 >= if c n.slot@ n.value.addr as SqValue _sq_slot_to
                    elif n.slot@ -2 == if SqKind.int n.value.kind! c.rowid@ n.value.v! 0 n.value.n! 1
                    else 0 end not if c n.col@ n.value.addr as SqValue dbv_value end
                end
                s.serial@ n.at!
            end
        end
    end
end

#__dbq_v [*, q:DbQuery | n:DbqNode] -> [* | v:SqValue]
# (constants and columns are looked at here: the processor guesses each place's
# kind of node better than that of all in __dbq_eval)
word __dbq_v
    let q:DbQuery n:DbqNode in
        n.op@ DbqOp.column == if q.out@ not if q n __dbq_read end
        elif n.op@ DbqOp.value != if q n __dbq_eval end
        n.value.addr as SqValue
    end
end

#__dbq_call [*, q:DbQuery | n:DbqNode] -> [*]
# A function of one row; its arguments are computed.
word __dbq_call
    let q:DbQuery n:DbqNode in
        n.list@ let a:DbqNode in
            a.next@ a.value.addr as SqValue let b:DbqNode v:SqValue in
                # those that take a NULL
                n.fn@ match
                    [DbqFn.typeof] =>
                        v.kind@ match
                            [SqKind.null] => "null" [SqKind.int] => "integer" [SqKind.real] => "real" [SqKind.text] => "text" [_] => "blob"
                        end n __dbq_text! ret
                    [DbqFn.hex] =>
                        q n __dbq_sb let sb in
                            v.kind@ SqKind.text == q.file@ DbvFile.db@ Sqlite.encoding@ 1 > and if q __dbq_utf8 end
                            v.kind@ SqKind.blob == if v.v@ as ptr v.n@ else q v q.t1@ __dbq_str end let s:str in
                                s.len for i in
                                    s.ptr i + u8@ let c in
                                        sb "0123456789ABCDEF" drop c 4 shr + u8@ strbuf_append_char "0123456789ABCDEF" drop c 15 band + u8@ strbuf_append_char drop
                                    end
                                end
                            end
                            sb strbuf_str n __dbq_text!
                        end
                        ret
                    [DbqFn.chars] =>
                        q n __dbq_sb let sb in
                            while a do
                                a.value.addr as SqValue __dbq_whole let c in sb c 0x10ffff u> if 0xfffd else c end strbuf_append_utf8 drop end
                                a.next@ a!
                            end
                            sb strbuf_str n __dbq_text! ret
                        end
                    [DbqFn.coalesce] =>
                        while a do a.value.kind@ SqKind.null != if a.value.addr as SqValue n __dbq_value! ret end a.next@ a! end
                        n __dbq_null! ret
                    [DbqFn.iif] =>
                        v __dbq_truth 1 == if b else b.next@ end DbqNode.value.addr as SqValue n __dbq_value! ret
                    [DbqFn.nullif] =>
                        q v b.value.addr as SqValue n.by@ __dbq_order if v n __dbq_value! else n __dbq_null! end ret
                    [DbqFn.substr] => q n __dbq_substr ret
                    [DbqFn.replace] =>
                        # (looking for '' leaves it as it is, whatever it would be replaced by)
                        v.kind@ SqKind.null != b.value.kind@ SqKind.text >= and if b.value.n@ 0 == else 0 end if
                            q v q n __dbq_sb __dbq_str n __dbq_text! ret
                        end
                    [_] =>
                end
                a let arg:DbqNode in while arg do arg.value.kind@ SqKind.null == if n __dbq_null! ret end arg.next@ arg! end end
                n.fn@ match
                    [DbqFn.least | DbqFn.greatest] =>
                        a b let best:DbqNode arg:DbqNode in
                            while arg do
                                q best.value.addr as SqValue arg.value.addr as SqValue n.by@ __dbq_order let d in
                                    n.fn@ DbqFn.least == if d 0 >= else d 0 < end if arg best! end
                                end
                                arg.next@ arg!
                            end
                            best.value.addr as SqValue n __dbq_value!
                        end
                    [DbqFn.abs] =>
                        v.kind@ SqKind.int == if
                            v.v@ 0x8000000000000000 == if "abs: integer overflow" __dbq_wrong end
                            v.v@ dup 0 < if neg end n __dbq_int!
                        else v __dbq_real fabs n __dbq_real! end
                    [DbqFn.sign] =>
                        v.kind@ SqKind.blob == if n __dbq_null! ret end
                        v.kind@ SqKind.text == if
                            v.v@ as ptr v.n@ _sq_number_text nip let size all in size 0 == all not or if n __dbq_null! ret end end
                        end
                        v __dbq_real let x:float in x 0.0 f> if 1 elif x 0.0 f< if -1 else 0 end n __dbq_int! end
                    [DbqFn.lower | DbqFn.upper] =>
                        q n __dbq_sb let sb in
                            q sb v __dbq_put strbuf_str n.fn@ DbqFn.lower == if to_lower! else to_upper! end n __dbq_text!
                        end
                    [DbqFn.length] =>
                        v.kind@ SqKind.blob == if v.n@
                        else q v q.t1@ __dbq_str v.kind@ SqKind.text == if __dbq_c __dbq_letters else nip end end n __dbq_int!
                    [DbqFn.trim | DbqFn.ltrim | DbqFn.rtrim] =>
                        q v q n __dbq_sb __dbq_str
                        b if q b.value.addr as SqValue q.t2@ __dbq_str __dbq_c else " " end
                        n.fn@ DbqFn.rtrim != n.fn@ DbqFn.ltrim != __dbq_strip n __dbq_text!
                    [DbqFn.replace] =>
                        b.next@ let c:DbqNode in
                            q b.value.addr as SqValue q.t1@ __dbq_str let old:str in
                                old.len 0 == if 1 else old.ptr u8@ 0 == end if q v q n __dbq_sb __dbq_str n __dbq_text! ret end
                                q c.value.addr as SqValue q.t2@ __dbq_str let new_:str in
                                    q n __dbq_sb let sb in
                                        32 strbuf_new let room_ in
                                            q v room_ __dbq_str 0 let s:str i in
                                                while i s.len < do
                                                    i old.len + s.len <= if s.ptr i + old memeq else 0 end if sb new_ strbuf_append drop i old.len + i!
                                                    else sb s.ptr i + u8@ strbuf_append_char drop i 1 + i! end
                                                end
                                            end
                                            room_ strbuf_free
                                        end
                                        sb strbuf_str n __dbq_text!
                                    end
                                end
                            end
                        end
                    [DbqFn.instr] =>
                        v.kind@ SqKind.blob == b.value.kind@ SqKind.blob == and let raw in
                            raw if v.v@ as ptr v.n@ b.value.v@ as ptr b.value.n@ else q v q.t1@ __dbq_str q b.value.addr as SqValue q.t2@ __dbq_str end let s:str x:str in
                                x.len 0 == if 1 n __dbq_int! ret end
                                1 let k in
                                    while x.len s.len <= do
                                        s.ptr x memeq if k n __dbq_int! ret end
                                        k 1 + k!
                                        s.ptr 1 + s.len 1 - s!
                                        raw not if while s.len if s.ptr u8@ 0xc0 band 0x80 == else 0 end do s.ptr 1 + s.len 1 - s! end end
                                    end
                                    0 n __dbq_int!
                                end
                            end
                        end
                    [DbqFn.unicode] =>
                        q v q.t1@ __dbq_str let s:str in
                            s.len if s utf8_decode drop n __dbq_int! else n __dbq_null! end
                        end
                    [DbqFn.round] => v __dbq_real b if b.value.addr as SqValue __dbq_small 0 max 30 min else 0 end __dbq_round n __dbq_real!
                    [_] =>
                end
            end
        end
    end
end

#__dbq_says [*, order:int | op:DbqOp] -> [* | flag:flag]
# Whether values in this order are as the comparison says.
word __dbq_says
    let d op:DbqOp in
        op match
            [DbqOp.eq | DbqOp.is] => d 0 ==
            [DbqOp.ne | DbqOp.isnot] => d 0 !=
            [DbqOp.lt] => d 0 <
            [DbqOp.le] => d 0 <=
            [DbqOp.gt] => d 0 >
            [_] => d 0 >=
        end
    end
end

#__dbq_is [*, q:DbQuery, a:SqValue, b:SqValue, op:DbqOp, as:int | by:int] -> [* | t:int]
# A comparison: 0, 1, or 2 for NULL.
word __dbq_is
    let q:DbQuery a:SqValue b:SqValue op:DbqOp as_ by in
        a.kind@ SqKind.null == b.kind@ SqKind.null == or op DbqOp.is < and if 2 ret end
        q a b as_ by __dbq_compare op __dbq_says
    end
end

#__dbq_flag! [*, t:int | n:DbqNode] -> [*]
word __dbq_flag! let t n:DbqNode in t 2 == if n __dbq_null! else t n.no@ if not end n __dbq_int! end end end

#__dbq_cast [*, q:DbQuery | n:DbqNode] -> [*]
word __dbq_cast
    let q:DbQuery n:DbqNode in
        n.a@ DbqNode.value.addr as SqValue let v:SqValue in
            v n __dbq_value!
            v.kind@ SqKind.null == if ret end
            n.affinity@ match
                [SqAffinity.blob] =>
                    v.kind@ SqKind.blob != if q __dbq_utf8 q v q n __dbq_sb __dbq_str n __dbq_text! SqKind.blob n.value.kind! end
                [SqAffinity.text] => v.kind@ SqKind.text != if q v q n __dbq_sb __dbq_str n __dbq_text! end
                [SqAffinity.integer] => v.kind@ SqKind.blob == if q __dbq_utf8 end v __dbq_whole n __dbq_int!
                [SqAffinity.real] => v.kind@ SqKind.blob == if q __dbq_utf8 end v __dbq_real n __dbq_real!
                [_] =>
                    v.kind@ SqKind.blob == if q __dbq_utf8 end
                    v.kind@ SqKind.text == v.kind@ SqKind.blob == or if
                        v __dbq_num let x k in
                            k SqKind.int == if x n __dbq_int!
                            else
                                x as float __dbq_cut let i in i int>float x as float f== if i n __dbq_int! else x as float n __dbq_real! end end
                            end
                        end
                    end
            end
        end
    end
end

#__dbq_like [*, q:DbQuery | n:DbqNode] -> [* | t:int]
word __dbq_like
    let q:DbQuery n:DbqNode in
        q n.a@ __dbq_v q n.b@ __dbq_v let a:SqValue b:SqValue in
            # (as SQLite when it is built as it advises: a blob is like nothing)
            a.kind@ SqKind.blob == b.kind@ SqKind.blob == or if 0 ret end
            -1 let escape in
                n.c@ if
                    q n.c@ __dbq_v let c:SqValue in
                        c.kind@ SqKind.null == if 2 ret end
                        q c q.t1@ __dbq_str let s:str in
                            s.len if s __dbq_letters 1 == else 0 end not if "ESCAPE takes one character" __dbq_wrong end
                            s utf8_decode drop escape!
                        end
                    end
                end
                a.kind@ SqKind.null == b.kind@ SqKind.null == or if 2 ret end
                q a q.t1@ __dbq_str __dbq_c
                n.plain@ if b.v@ as ptr b.n@ else q b q.t2@ __dbq_str __dbq_c end let s:str p:str in
                    n.plain@ if 1 elif n.op@ DbqOp.like == escape 0 < and if p __dbq_plain? else 0 end if
                        # (known for the next row when the pattern is a text in the statement)
                        n.b@ DbqNode.op@ DbqOp.value == b.kind@ SqKind.text == and p.len b.n@ == and n.plain!
                        1
                    else 0 end if s p __dbq_like_plain?
                    else s p n.op@ DbqOp.glob == escape __dbq_matches? end
                end
            end
        end
    end
end

#__dbq_eval [*, q:DbQuery | n:DbqNode] -> [*]
# Computes n.value for the rows the tables are on.
word __dbq_eval
    let q:DbQuery n:DbqNode in
        n.op@ let op:DbqOp in
            op DbqOp.value == if ret end
            op DbqOp.column == op DbqOp.sums == or if q.out@ if ret end q n __dbq_read ret end
            op DbqOp.eq >= op DbqOp.isnot <= and if
                q n.a@ __dbq_v q n.b@ __dbq_v let a:SqValue b:SqValue in
                    a.kind@ SqKind.int == b.kind@ SqKind.int == and n.as@ SqAffinity.text as int != and if a.v@ b.v@ > a.v@ b.v@ < - op __dbq_says
                    else q a b op n.as@ n.by@ __dbq_is end
                    n __dbq_flag!
                end
                ret
            end
            op DbqOp.add >= op DbqOp.mod <= and if op q n.a@ __dbq_v q n.b@ __dbq_v n __dbq_compute ret end
            op match
                [DbqOp.and | DbqOp.or] =>
                    q n.a@ __dbq_v __dbq_truth op DbqOp.or == let t end_ in
                        t end_ != if
                            q n.b@ __dbq_v __dbq_truth let u in
                                u end_ == if end_ t! elif u 2 == if 2 t! end
                            end
                        end
                        t n __dbq_flag!
                    end
                [DbqOp.not] => q n.a@ __dbq_v __dbq_truth let t in t 2 == if 2 else t not end n __dbq_flag! end
                [DbqOp.between] =>
                    q n.a@ __dbq_v let a:SqValue in
                        q a q n.b@ __dbq_v DbqOp.ge n.as@ n.by@ __dbq_is
                        q a q n.c@ __dbq_v DbqOp.le n.as_too@ n.by_too@ __dbq_is
                        let t u in t 0 == u 0 == or if 0 elif t 2 == u 2 == or if 2 else 1 end n __dbq_flag! end
                    end
                [DbqOp.among] =>
                    n.count@ 0 == if 0 n __dbq_flag! ret end
                    q n.a@ __dbq_v 0 n.list@ let a:SqValue t arg:DbqNode in
                        while arg do
                            q a q arg __dbq_v DbqOp.eq n.as@ n.by@ __dbq_is let u in u 1 == if 1 t! break end u 2 == if 2 t! end end
                            arg.next@ arg!
                        end
                        t n __dbq_flag!
                    end
                [DbqOp.like | DbqOp.glob] => q n __dbq_like n __dbq_flag!
                [DbqOp.truth] => q n.a@ __dbq_v __dbq_truth n.b@ DbqNode.value.v@ == n __dbq_flag!
                [DbqOp.choice] =>
                    n.list@ let w:DbqNode in
                        while w do
                            q w __dbq_v __dbq_truth 1 == if q w.next@ __dbq_v n __dbq_value! ret end
                            w.next@ DbqNode.next@ w!
                        end
                    end
                    n.c@ if q n.c@ __dbq_v n __dbq_value! else n __dbq_null! end
                [DbqOp.collate | DbqOp.pos] => q n.a@ __dbq_v n __dbq_value!
                [DbqOp.cast] => q n.a@ __dbq_eval q n __dbq_cast
                [DbqOp.neg] =>
                    q n.a@ __dbq_v let a:SqValue in
                        SqKind.int q.z.kind! 0 q.z.v!
                        DbqOp.sub q.z.addr as SqValue a n __dbq_compute
                    end
                [DbqOp.bitnot] => q n.a@ __dbq_v let a:SqValue in a.kind@ SqKind.null == if n __dbq_null! else a __dbq_whole -1 bxor n __dbq_int! end end
                [DbqOp.concat] =>
                    q n.a@ __dbq_v q n.b@ __dbq_v let a:SqValue b:SqValue in
                        a.kind@ SqKind.null == b.kind@ SqKind.null == or if n __dbq_null! ret end
                        q q q n __dbq_sb a __dbq_put b __dbq_put strbuf_str n __dbq_text!
                    end
                [DbqOp.bitand | DbqOp.bitor | DbqOp.shl | DbqOp.shr] =>
                    q n.a@ __dbq_v q n.b@ __dbq_v let a:SqValue b:SqValue in
                        a.kind@ SqKind.null == b.kind@ SqKind.null == or if n __dbq_null! ret end
                        a __dbq_whole b __dbq_whole let x y in
                            op DbqOp.bitand == if x y band
                            elif op DbqOp.bitor == if x y bor
                            else
                                op DbqOp.shl == let left in
                                    y 0 < if left not left!  y -64 > if y neg else 64 end y! end
                                    y 64 >= if left x 0 >= or if 0 else -1 end
                                    elif left if x y shl else x y sar end
                                end
                            end
                            n __dbq_int!
                        end
                    end
                [DbqOp.call] =>
                    n.list@ let arg:DbqNode in while arg do q arg __dbq_eval arg.next@ arg! end end
                    q n __dbq_call
                [_] =>
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Rows in the memory
# ---------------------------------------------------------------------------

#__dbq_cells [* | row:DbqRow] -> [* | cells:ptr]
word __dbq_cells DbqRow.size + as ptr end

#__dbq_cell [*, cells:ptr | i:int] -> [* | v:SqValue]
word __dbq_cell SqValue.size * + as SqValue end

#__dbq_room [*, q:DbQuery, arena:ptr | size:int] -> [* | addr:ptr]
word __dbq_room
    let q:DbQuery arena size in
        q.used@ size + q.used!
        q.used@ DBQ_ROOM > if "the answer needs more than 2 GiB of memory: a WHERE or a LIMIT makes it smaller" __dbq_wrong end
        arena size arena_alloc let p in p 0 == if "out of memory" __dbq_wrong end p end
    end
end

#__dbq_keep [*, q:DbQuery, arena:ptr, cells:ptr | n:int] -> [* | row:DbqRow]
# A copy of the values, as a row.
word __dbq_keep
    0 let q:DbQuery arena cells n bytes in
        n for i in cells i __dbq_cell let v:SqValue in v.kind@ SqKind.text >= if bytes v.n@ + bytes! end end end
        q arena DbqRow.size n SqValue.size * + bytes + 7 + -8 band __dbq_room as DbqRow let row:DbqRow in
            row DbqRow.size memzero
            row __dbq_cells n SqValue.size * + let to in
                n for i in
                    cells i __dbq_cell row __dbq_cells i __dbq_cell let v:SqValue w:SqValue in
                        v w __dbq_copy
                        v.kind@ SqKind.text >= if to v.v@ as ptr v.n@ memcpy 2drop to w.v! to v.n@ + to! end
                    end
                end
            end
            row
        end
    end
end

#__dbq_mix [*, h:int | x:int] -> [* | h:int]
# (twice: a small number is a double whose low bits are all 0)
word __dbq_mix
    bxor 0x9e3779b97f4a7c15 * dup 32 shr bxor
    0xd6e8feb86659fd93 * dup 32 shr bxor
end
wrapping

#__dbq_hash [*, h:int, v:SqValue | how:int] -> [* | h:int]
# The same for values that are equal.
word __dbq_hash
    let h v:SqValue how in
        v.kind@ match
            [SqKind.null] => h 1 __dbq_mix
            [SqKind.int] => h v.v@ int>float as int __dbq_mix
            [SqKind.real] => h v.v@ as float 0.0 f== if 0 else v.v@ end __dbq_mix
            [_] =>
                v.v@ as ptr v.n@ v.kind@ SqKind.blob == if SqCollation.binary how! end let s:str in
                    how SqCollation.rtrim == if while s.len if s.ptr s.len + 1 - u8@ ' ' == else 0 end do s.ptr s.len 1 - s! end end
                    h s.len __dbq_mix h!
                    # (NOCASE looks no further than a NUL)
                    how SqCollation.nocase == if s __dbq_c s! end
                    s.len 8 / let words_ in
                        how SqCollation.nocase == if 0 words_! end
                        words_ for i in h s.ptr i 8 * + @ __dbq_mix h! end
                        words_ 8 * s.len range i in h s.ptr i + u8@ how SqCollation.nocase == if __dbq_low end __dbq_mix h! end
                    end
                end
                h
        end
    end
end

#__dbq_table_new [*, q:DbQuery | keys:int] -> [* | t:DbqTable]
word __dbq_table_new
    let q:DbQuery keys in
        q.keep@ DbqTable.size arena_zalloc as DbqTable let t:DbqTable in
            keys t.keys!  q.keep@ keys 1 + 8 * arena_zalloc t.how!
            256 t.room!  4096 halloc t.slots!  t.slots@ 4096 memzero
            t
        end
    end
end

#__dbq_table_hash [*, t:DbqTable | cells:ptr] -> [* | h:int]
word __dbq_table_hash
    17 let t:DbqTable cells h in
        t.keys@ for i in h cells i __dbq_cell t.how@ i 8 * + @ __dbq_hash h! end
        h
    end
end

#__dbq_same_keys? [*, t:DbqTable, cells:ptr | row:DbqRow] -> [* | flag:flag]
word __dbq_same_keys?
    let t:DbqTable cells row:DbqRow in
        t.keys@ for k in
            cells k __dbq_cell row __dbq_cells k __dbq_cell let v:SqValue w:SqValue in
                v.kind@ SqKind.int == w.kind@ SqKind.int == and if v.v@ w.v@ != else v w t.how@ k 8 * + @ _sq_order end if 0 ret end
            end
        end
        1
    end
end

#__dbq_table_find [*, t:DbqTable, cells:ptr | h:int] -> [* | row:DbqRow]
# The row with these keys, 0: none.
word __dbq_table_find
    let t:DbqTable cells h in
        h t.room@ 1 - band let i in
            begin
                t.slots@ i 16 * + let at in
                    at 8 + @ as DbqRow let row:DbqRow in
                        row 0 == if row ret end
                        at @ h == if t cells row __dbq_same_keys? if row ret end end
                    end
                end
                i 1 + t.room@ 1 - band i!
            again
        end
    end
end

#__dbq_table_put [*, slots:ptr, room:int | row:DbqRow] -> [*]
word __dbq_table_put
    let slots room row:DbqRow in
        row.hash@ room 1 - band let i in
            while slots i 16 * + 8 + @ do i 1 + room 1 - band i! end
            slots i 16 * + let at in at row.hash@ ! at 8 + row ! end
        end
    end
end

#__dbq_table_add [*, t:DbqTable, row:DbqRow | h:int] -> [*]
# Adds a row whose keys are not there yet.
word __dbq_table_add
    let t:DbqTable row:DbqRow h in
        h row.hash!
        t.count@ 1 + t.count!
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
        t.slots@ t.room@ row __dbq_table_put
    end
end

#__dbq_number_new? [*, t:DbqTable, group:int | v:SqValue] -> [* | new:flag]
# Adds an integer or a double to the group's, in a table of nothing else (its
# slots: the number, and the group with what kind of number it is).
word __dbq_number_new?
    let t:DbqTable group v:SqValue in
        v.v@ group 4 * 1 + let x tag in
            v.kind@ SqKind.real == if
                # (a whole one is the same as the integer)
                x as float fabs 9.0e18 f< if x as float float>int int>float x as float f== else 0 end if x as float float>int x!
                else tag 2 + tag! end
            end
            17 x __dbq_mix tag bxor t.room@ 1 - band let i in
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
        t.count@ 1 + t.count!
        t.count@ 3 * t.room@ 2 * > if
            t.room@ 2 * let room in
                room 16 * halloc let slots in
                    slots room 16 * memzero
                    t.room@ for i in
                        t.slots@ i 16 * + let from in
                            from 8 + @ let tag in
                                tag if
                                    17 from @ __dbq_mix tag bxor room 1 - band let k in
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

#__dbq_table_free [* | t:DbqTable] -> [*]
word __dbq_table_free let t:DbqTable in t if t.slots@ if t.slots@ hfree 0 t.slots! end end end end

# ---------------------------------------------------------------------------
#  Sorting
# ---------------------------------------------------------------------------

#__dbq_sort [*, items:ptr, terms:ptr | count:int] -> [* | s:DbqSort]
# To sort the rows (a da) by the terms.
word __dbq_sort
    let items terms count in
        DbqSort.size halloc as DbqSort let s:DbqSort in
            s DbqSort.size memzero
            items s.items!  items da_len s.n!  terms s.terms!  count s.count!
            1 s.width!  1 s.j!
            s.n@ 16 * 16 + blk_alloc s.from!  s.n@ 16 * 16 + blk_alloc s.to!
            s
        end
    end
end

#__dbq_sort_free [* | s:DbqSort] -> [*]
word __dbq_sort_free
    let s:DbqSort in
        s if s.from@ s.n@ 16 * 16 + blk_free  s.to@ s.n@ 16 * 16 + blk_free  s hfree end
    end
end

#__dbq_number_key [*, x:float | exact:flag] -> [* | key:int]
# 62 bits in the order of the numbers.  The lowest says whether another number
# can have the same: it is the opposite of the highest when none has.
word __dbq_number_key
    let x:float exact in
        x 0.0 f== if 0 else x as int end let b in
            b 0 < if b bnot else b 0x8000000000000000 bor end let m in
                m 3 shr 1 shl
                b 0 < if exact m 7 band 7 == and else exact m 7 band 0 == and not end bor
            end
        end
    end
end

#__dbq_text_key [*, s:str, how:int | known:flag] -> [* | key:int]
# 62 bits in the order of the texts: seven bytes, and how many there are, 8:
# more.  (known 0: nothing is known of the order)
word __dbq_text_key
    0 0 let s:str how known key i in
        known not if 8 ret end
        how SqCollation.rtrim as int == if while s.len if s.ptr s.len + 1 - u8@ ' ' == else 0 end do s.ptr s.len 1 - s! end end
        s.len 7 min let n in
            while i n < do
                s.ptr i + u8@ let b in
                    how SqCollation.nocase as int == if b 0 == if break end b __dbq_low b! end
                    b 48 i 8 * - shl key bor key!
                end
                i 1 + i!
            end
        end
        key 6 shl s.len 8 min bor
    end
end

#__dbq_sort_key [*, q:DbQuery, t:DbqTerm | v:SqValue] -> [* | key:int]
# Rows whose keys differ (without a sign) are in the order of their keys.
word __dbq_sort_key
    let q:DbQuery t:DbqTerm v:SqValue in
        v.kind@ SqKind.null == if t.last@ if -1 else 0 end ret end
        v.kind@ match
            [SqKind.int] => v.v@ int>float v.v@ 9007199254740992 + 18014398509481984 u<= __dbq_number_key 1 62 shl bor
            [SqKind.real] => v.v@ as float dup as float fabs 9007199254740992.0 f<= __dbq_number_key 1 62 shl bor
            [SqKind.text] =>
                v.v@ as ptr v.n@ t.how@ q.file@ DbvFile.db@ Sqlite.encoding@ 1 <= t.how@ SqCollation.binary as int != or __dbq_text_key 2 62 shl bor
            [_] => v.v@ as ptr v.n@ SqCollation.binary as int 1 __dbq_text_key 3 62 shl bor
        end
        t.desc@ if bnot end
    end
end

#__dbq_key_whole? [*, key:int | desc:int] -> [* | flag:flag]
# Whether values with this key are equal.
word __dbq_key_whole?
    let key desc in
        key 1 + 1 u<= if 1 ret end
        desc if key bnot key! end
        key 62 shr 1 == if key 61 shr key bxor 1 band else key 63 band 8 < end
    end
end

#__dbq_before [*, q:DbQuery, s:DbqSort, a:ptr | b:ptr] -> [* | order:int]
# Two rows with their keys.
word __dbq_before
    let q:DbQuery s:DbqSort a b in
        a @ b @ let x y in
            x y != if x y u< if -1 else 1 end ret end
            s.count@ if x s.terms@ as DbqTerm DbqTerm.desc@ __dbq_key_whole? else 0 end let from in
                a 8 + @ as DbqRow __dbq_cells b 8 + @ as DbqRow __dbq_cells let c d in
                    while from s.count@ < do
                        s.terms@ from DbqTerm.size * + as DbqTerm let t:DbqTerm in
                            c t.cell@ __dbq_cell d t.cell@ __dbq_cell let v:SqValue w:SqValue in
                                v.kind@ SqKind.null == w.kind@ SqKind.null == let j k in
                                    j k or if
                                        j k != if j t.last@ != if -1 else 1 end ret end
                                    else
                                        q v w t.how@ __dbq_order let o in o if t.desc@ if o neg else o end ret end end
                                    end
                                end
                            end
                        end
                        from 1 + from!
                    end
                end
            end
        end
        0
    end
end

#__dbq_late? [* | until:int] -> [* | flag:flag]
word __dbq_late? let until in until DBV_ALL != if monotonic_ns until >= else 0 end end end

#__dbq_sort_step [*, q:DbQuery, s:DbqSort | until:int] -> [* | done:flag]
# Merges runs until the time; equal rows stay in their order.
word __dbq_sort_step
    0 let q:DbQuery s:DbqSort until steps in
        s.items@ da_data let items in
            while s.made@ s.n@ < do
                s.from@ s.made@ 16 * + items s.made@ 8 * + @ as DbqRow let at row:DbqRow in
                    at s.count@ if q s.terms@ as DbqTerm row __dbq_cells s.terms@ as DbqTerm DbqTerm.cell@ __dbq_cell __dbq_sort_key else 0 end !
                    at 8 + row !
                end
                s.made@ 1 + s.made!
                steps 1 + steps!
                steps 1023 band 0 == if until __dbq_late? if 0 ret end end
            end
        end
        begin
            s.from@ s.to@ let from to in
                s.width@ s.n@ >= if
                    s.items@ da_data let items in s.n@ for i in items i 8 * + from i 16 * + 8 + @ ! end end
                    1 ret
                end
                s.lo@ s.width@ + s.n@ min s.lo@ s.width@ 2 * + s.n@ min let mid end_ in
                    s.k@ s.lo@ == if
                        mid end_ >= if 1 else q s from mid 16 * + 16 - from mid 16 * + __dbq_before 0 <= end if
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
                                    a @ b @ let x y in x y != if x y u< else q s a b __dbq_before 0 <= end end
                                end
                            end
                            if from i 16 * + i 1 + i! else from j 16 * + j 1 + j! end
                            to k 16 * + let a b in b a @ ! b 8 + a 8 + @ ! end
                            k 1 + k!
                            steps 1 + steps!
                            steps 1023 band 0 == if until __dbq_late? if i s.i! j s.j! k s.k! 0 ret end end
                        end
                    end
                    end_ s.lo!
                end
                s.lo@ s.n@ >= if
                    to s.from!  from s.to!
                    0 s.lo!  s.width@ 2 * s.width!
                end
            end
            s.lo@ dup s.i! dup s.k! s.width@ + s.n@ min s.j!
        again
    end
end

# ---------------------------------------------------------------------------
#  Groups
# ---------------------------------------------------------------------------

#__dbq_sum_at [*, row:DbqRow | i:int] -> [* | s:DbqSum]
word __dbq_sum_at let row:DbqRow i in row.sums@ i DbqSum.size * + as DbqSum end end

#__dbq_sum_real [*, s:DbqSum | x:float] -> [*]
# Adds a double, and keeps what the rounding took from it (Neumaier).
word __dbq_sum_real
    let s:DbqSum x:float in
        s.real@ as float s.error@ as float let sum:float err:float in
            sum x f+ let t:float in
                sum fabs x fabs f> if sum t f- x f+ else x t f- sum f+ end err f+ s.error!
                t s.real!
            end
        end
    end
end

#__dbq_sum_whole [*, s:DbqSum | n:int] -> [*]
# Adds an integer to a sum that is a double.
word __dbq_sum_whole
    let s:DbqSum n in
        n -4503599627370496 <= n 4503599627370496 >= or if
            n 16384 % let low in s n low - int>float __dbq_sum_real s low int>float __dbq_sum_real end
        else s n int>float __dbq_sum_real end
    end
end

#__dbq_sum_rough [* | s:DbqSum] -> [*]
# From now on the sum is a double.
word __dbq_sum_rough
    let s:DbqSum in
        1 s.rough!
        s.whole@ let n in
            n -4503599627370496 <= n 4503599627370496 >= or if
                n 16384 % let low in n low - int>float s.real! low int>float s.error! end
            else n int>float s.real! 0 s.error! end
        end
    end
end

#__dbq_sum_keep [*, q:DbQuery, s:DbqSum | v:SqValue] -> [*]
# The value is the least or greatest so far.
word __dbq_sum_keep
    let q:DbQuery s:DbqSum v:SqValue in
        v.kind@ SqKind.text >= if
            v.n@ s.room@ > if
                v.n@ s.room@ 2 * max 16 max s.room!
                q q.keep@ s.room@ __dbq_room s.value.v!
            end
            s.value.v@ as ptr v.v@ as ptr v.n@ memcpy 2drop  v.n@ s.value.n!  v.kind@ s.value.kind!
        else v s.value.addr as SqValue __dbq_copy 0 s.room! end
    end
end

#__dbq_sum_append [*, q:DbQuery, s:DbqSum | text:str] -> [*]
word __dbq_sum_append
    let q:DbQuery s:DbqSum text:str in
        s.value.n@ text.len + s.room@ > if
            s.value.n@ text.len + 2 * 32 max s.room!
            q q.keep@ s.room@ __dbq_room let to in
                to s.value.v@ as ptr s.value.n@ memcpy 2drop to s.value.v!
            end
        end
        s.value.v@ as ptr s.value.n@ + text memcpy 2drop  s.value.n@ text.len + s.value.n!
        SqKind.text s.value.kind!
    end
end

#__dbq_sum_step [*, q:DbQuery, row:DbqRow | n:DbqNode] -> [* | first:flag]
# The row for the group's sum, one with an argument: 1 when it is the one that
# gives the group's columns.
word __dbq_sum_step
    let q:DbQuery row:DbqRow n:DbqNode in
        row n.number@ __dbq_sum_at let s:DbqSum in
            q n.list@ __dbq_v let v:SqValue in
                # (mostly a number is added to others of its kind)
                n.fn@ DbqFn.sum >= n.fn@ DbqFn.avg <= and n.distinct@ not and if
                    v.kind@ SqKind.int == s.rough@ not and if s.whole@ v.v@ __dbq_plus if s.whole! s.count@ 1 + s.count! 0 ret else drop end end
                    v.kind@ SqKind.real == s.rough@ and if 0 s.over! s.count@ 1 + s.count! s v.v@ as float __dbq_sum_real 0 ret end
                end
                n.fn@ DbqFn.min == n.fn@ DbqFn.max == or let best in
                    v.kind@ SqKind.null == if best s.value.kind@ SqKind.null == and ret end
                    n.distinct@ if n.ordered@ if
                        s.count@ if
                            s.value.addr as SqValue let w:SqValue in
                                v.kind@ SqKind.int == w.kind@ SqKind.int == and if v.v@ w.v@ == else v w n.by@ as SqCollation _sq_order 0 == end if 0 ret end
                            end
                        end
                        q s v __dbq_sum_keep
                    elif v.kind@ SqKind.text < if n.numbers@ row.number@ v __dbq_number_new? not if 0 ret end
                    else
                        # (rows that an index gives are often as the one before)
                        n.seen@ if
                            n.seen@ __dbq_cells let had in
                                had 0 __dbq_cell SqValue.v@ row.number@ == if
                                    had 1 __dbq_cell let w:SqValue in
                                        v.kind@ SqKind.int == w.kind@ SqKind.int == and if v.v@ w.v@ == else v w n.by@ as SqCollation _sq_order 0 == end if 0 ret end
                                    end
                                end
                            end
                        end
                        q.pair@ let cells in
                            cells 0 __dbq_cell let g:SqValue in SqKind.int g.kind! row.number@ g.v! 0 g.n! end
                            v cells 1 __dbq_cell __dbq_copy
                            n.table@ cells __dbq_table_hash let h in
                                n.table@ cells h __dbq_table_find let old:DbqRow in old if old n.seen! 0 ret end end
                                q q.keep@ cells 2 __dbq_keep n.seen!
                                n.table@ n.seen@ h __dbq_table_add
                            end
                        end
                    end end
                    best if
                        s.value.kind@ SqKind.null == if 1
                        else q s.value.addr as SqValue v n.by@ __dbq_order let d in n.fn@ DbqFn.min == if d 0 > else d 0 < end end end
                        if q s v __dbq_sum_keep 1 else 0 end
                        ret
                    end
                end
                s.count@ 1 + s.count!
                n.fn@ match
                    [DbqFn.counted] =>
                    [DbqFn.concat] =>
                        s.count@ 1 > if
                            q s
                            n.list@ DbqNode.next@ let sep:DbqNode in sep if q q sep __dbq_v q.t1@ __dbq_str else "," end end
                            __dbq_sum_append
                        end
                        q s q v q.t1@ __dbq_str __dbq_sum_append
                    [_] =>
                        v __dbq_num let x k in
                            v.kind@ SqKind.text == if v.v@ as ptr v.n@ _sq_number_text nip let size all in size all and end else v.kind@ SqKind.blob != end let number in
                                number not k SqKind.int == and if x int>float x! end
                                number k SqKind.int == and if
                                    s.rough@ if s x __dbq_sum_whole
                                    else
                                        s.whole@ x __dbq_plus let y fits in
                                            fits if y s.whole!
                                            else s __dbq_sum_rough 1 s.over! s x __dbq_sum_whole end
                                        end
                                    end
                                else
                                    s.rough@ if 0 s.over! else s __dbq_sum_rough end
                                    s x as float __dbq_sum_real
                                end
                            end
                        end
                end
                0
            end
        end
    end
end

#__dbq_plus [*, x:int | y:int] -> [*, z:int | fits:flag]
word __dbq_plus let x y in x y + dup x bxor over y bxor band 0 < not end end
wrapping

#__dbq_sum_done [*, row:DbqRow | n:DbqNode] -> [*]
# The sum of the whole group.
word __dbq_sum_done
    let row:DbqRow n:DbqNode in
        row n.number@ __dbq_sum_at let s:DbqSum in
            s.rough@ if
                s.real@ as float s.error@ as float let x:float err:float in err fnan? err finf? or if x else x err f+ end end
            else s.whole@ int>float end
            let x:float in
                n.fn@ match
                    [DbqFn.counted] => s.count@ n __dbq_int!
                    [DbqFn.min | DbqFn.max | DbqFn.concat] => s.value.addr as SqValue n __dbq_value!
                    [DbqFn.total] => x n __dbq_real!
                    [_] =>
                        s.count@ 0 == if n __dbq_null!
                        elif n.fn@ DbqFn.avg == if x s.count@ int>float f/ n __dbq_real!
                        elif s.rough@ if
                            s.over@ if "sum: integer overflow" __dbq_wrong end
                            x n __dbq_real!
                        else s.whole@ n __dbq_int! end
                end
            end
        end
    end
end

#__dbq_bare_keep [*, q:DbQuery | row:DbqRow] -> [*]
# The group's columns are those of the row the tables are on.
word __dbq_bare_keep
    let q:DbQuery row:DbqRow in
        q.bare@ da_len 0 let k size in
            k 0 == if ret end
            k SqValue.size * 8 + size!
            k for i in
                q q.bare@ i da_get as DbqNode __dbq_v let v:SqValue in v.kind@ SqKind.text >= if size v.n@ + size! end end
            end
            row.bare@ if row.bare@ @ else 0 end let room in
                room size < if q q.keep@ size room 2 * max __dbq_room row.bare!  row.bare@ size room 2 * max ! end
            end
            row.bare@ 8 + row.bare@ 8 + k SqValue.size * + let cells to in
                k for i in
                    q.bare@ i da_get as DbqNode cells i __dbq_cell let n:DbqNode w:SqValue in
                        n.value.addr as SqValue w __dbq_copy
                        n.value.kind@ SqKind.text >= if to n.value.v@ as ptr n.value.n@ memcpy 2drop to w.v! to n.value.n@ + to! end
                    end
                end
            end
        end
    end
end

#__dbq_group_new [*, q:DbQuery | keys:int] -> [* | row:DbqRow]
# A group with the keys in q.cells.
word __dbq_group_new
    let q:DbQuery keys in
        q q.keep@ q.cells@ keys __dbq_keep let row:DbqRow in
            q.sums@ da_len DbqSum.size * let size in
                q q.keep@ size 8 + __dbq_room row.sums!  row.sums@ size memzero
            end
            # (each by itself, its number is all that is asked of the ones before)
            q.in_order@ if q.at@ row.number! q.at@ 1 + q.at!
            else q.group_list@ da_len row.number!  q.group_list@ row da_push q.group_list! end
            row
        end
    end
end

#__dbq_group_keys [* | q:DbQuery] -> [* | keys:int]
# The values that the row is grouped by, to q.cells.
word __dbq_group_keys
    0 let q:DbQuery i in
        q.groups@ DbqNode.list@ let n:DbqNode in
            while n do q n __dbq_v q.cells@ i __dbq_cell __dbq_copy i 1 + i! n.next@ n! end
        end
        i
    end
end

#__dbq_group_same? [*, q:DbQuery | row:DbqRow] -> [* | flag:flag]
# Whether the row the tables are on is of this group.
word __dbq_group_same?
    let q:DbQuery row:DbqRow in
        q.groups@ DbqNode.list@ 0 let n:DbqNode k in
            while n do
                q n __dbq_v row __dbq_cells k __dbq_cell let v:SqValue w:SqValue in
                    v.kind@ SqKind.int == w.kind@ SqKind.int == and if v.v@ w.v@ != else v w q.group_table@ DbqTable.how@ k 8 * + @ as SqCollation _sq_order end if 0 ret end
                end
                k 1 + k!  n.next@ n!
            end
        end
        1
    end
end

#__dbq_group [* | q:DbQuery] -> [* | more:flag]
# Adds the row the tables are on to its group: 0 when no more are wanted.
word __dbq_group
    0 let q:DbQuery new_ in
        0 as DbqRow let row:DbqRow in
            q.groups@ if
                q.in_order@ if
                    q.group_on@ row!
                    row if q row __dbq_group_same? else 0 end not if
                        row if q __dbq_group_end not if 0 ret end end
                        q q __dbq_group_keys __dbq_group_new row!  row q.group_on!  1 new_!
                    end
                else
                    q __dbq_group_keys let keys in
                        q.group_table@ q.cells@ __dbq_table_hash let h in
                            q.group_table@ q.cells@ h __dbq_table_find row!
                            row 0 == if q keys __dbq_group_new row!  q.group_table@ row h __dbq_table_add  1 new_! end
                        end
                    end
                end
            elif q.group_list@ da_len if q.group_list@ 0 da_get as DbqRow row!
            else q 0 __dbq_group_new row! 1 new_! end
            q.sums@ da_len for i in
                q.sums@ i da_get as DbqNode let n:DbqNode in
                    n.list@ 0 == if row i __dbq_sum_at let sum:DbqSum in sum.count@ 1 + sum.count! end
                    elif q row n __dbq_sum_step q.first_of@ i == and if 1 new_! end
                end
            end
            new_ if q row __dbq_bare_keep end
        end
        1
    end
end

#__dbq_group_end [* | q:DbQuery] -> [* | more:flag]
# The group that the rows were in has no more of them: it is a row of the
# answer.
word __dbq_group_end
    let q:DbQuery in
        q.group_on@ let row:DbqRow in
            row 0 == if 1 ret end
            0 q.group_on!
            q row __dbq_output
            # (the columns had the group's values)
            0 q.out!  q 0 __dbq_table let s:DbqSource in s.serial@ 1 + s.serial! end
        end
    end
end

# ---------------------------------------------------------------------------
#  How the tables are read
# ---------------------------------------------------------------------------

#__dbq_split [*, q:DbQuery, n:DbqNode | to:ptr] -> [* | to:ptr]
# The conditions that all have to hold, each by itself, in a da.
word __dbq_split
    let q:DbQuery n:DbqNode to in
        n 0 == if to ret end
        n.op@ DbqOp.and == if q n.b@ q n.a@ to __dbq_split __dbq_split ret end
        n.op@ DbqOp.between == n.no@ not and if
            q n.a@ n.b@ DbqOp.ge __dbq_node q n.a@ n.c@ DbqOp.le __dbq_node let x:DbqNode y:DbqNode in
                n.as@ x.as!  n.by@ x.by!  n.as_too@ y.as!  n.by_too@ y.by!
                x x.a@ __dbq_pick x x.b@ __dbq_pick  y y.a@ __dbq_pick y y.b@ __dbq_pick
                to x da_push y da_push
            end
            ret
        end
        to n da_push
    end
end

#__dbq_loop [*, q:DbQuery | source:int] -> [* | l:DbqLoop]
word __dbq_loop
    let q:DbQuery source in
        q.arena@ DbqLoop.size arena_zalloc as DbqLoop let l:DbqLoop in
            source l.source!  DbqWay.scan l.way!  0x8000000000000000 l.low!  0x7fffffffffffffff l.high!
            q.loops@ l da_push q.loops!
            2 da_new l.conds!  2 da_new l.after!  2 da_new l.loads!
            l
        end
    end
end

#__dbq_as_kept? [*, side:DbqNode | as:int] -> [* | flag:flag]
# Whether the comparison takes the column's values as they are kept.  (When it
# makes others of them, these are not in the order of an index.)
word __dbq_as_kept?
    let side:DbqNode as_ in
        as_ SqAffinity.numeric as int == side.affinity@ SqAffinity.numeric as int < and as_ SqAffinity.text as int == side.affinity@ SqAffinity.text as int != and or not
    end
end

#__dbq_found [*, q:DbQuery, l:DbqLoop, side:DbqNode, key:DbqNode, as:int | by:int] -> [* | worth:int]
# How well the loop's rows are found by side = key: 3 by the rowid, 2 by an
# index, 1 when they are kept by it in the memory, 0 not at all.
word __dbq_found
    let q:DbQuery l:DbqLoop side:DbqNode key:DbqNode as_ by in
        side.op@ DbqOp.column == side.source@ l.source@ == and not if 0 ret end
        side.col@ SQ_ROWID == if 3 ret end
        side as_ __dbq_as_kept? not if 0 ret end
        q l.source@ __dbq_table DbqSource.table@ let t:SqTable in
            side.how@ __dbq_how by == if
                t side.col@ dbv_index_on let ix:SqIndex in
                    ix 0 == t.key@ and if t t.key@ side.col@ dbv_usable? if t.key@ ix! end end
                    ix if ix l.index! 2 ret end
                end
            end
        end
        1
    end
end

#__dbq_without [*, conds:ptr | n:DbqNode] -> [*]
# Takes the condition off the list when it is there.
word __dbq_without
    0 let conds n:DbqNode left in
        conds da_len for i in conds i da_get let m in m n != if conds left m da_set_at left 1 + left! end end end
        conds left da_truncate drop
    end
end

#__dbq_reach [*, q:DbQuery, l:DbqLoop, conds:ptr | before:int] -> [* | worth:int]
# The best way to the loop's rows by one of the conditions, when the tables
# `before` are on a row; its key is the loop's then.
word __dbq_reach
    0 let q:DbQuery l:DbqLoop conds before best in
        conds da_len for i in
            conds i da_get as DbqNode let n:DbqNode in
                n.op@ DbqOp.eq == n.has_sums@ not and if
                    2 for turn in
                        turn if n.b@ n.a@ else n.a@ n.b@ end let side:DbqNode key:DbqNode in
                            key.refs@ before bnot band 0 == if
                                l.index@ let old:SqIndex in
                                    q l side key n.as@ n.by@ __dbq_found let worth in
                                        worth best > if
                                            worth best!  side l.side!  key l.key!  n l.cond!  n.as@ l.as!  n.by@ l.by!
                                        else old l.index! end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
        best
    end
end

#__dbq_limits [*, q:DbQuery | l:DbqLoop] -> [*]
# The conditions on the first table's rowid say where its walk begins and ends.
word __dbq_limits
    let q:DbQuery l:DbqLoop in
        l.after@ da_len for i in
            l.after@ i da_get as DbqNode let n:DbqNode in
                n.op@ let op:DbqOp in
                    op DbqOp.lt >= op DbqOp.ge <= and if
                        2 for turn in
                            turn if n.b@ n.a@ else n.a@ n.b@ end let side:DbqNode key:DbqNode in
                                side.op@ DbqOp.column == if side.source@ l.source@ == side.col@ SQ_ROWID == and key.refs@ 0 == and else 0 end if
                                    q key __dbq_v let v:SqValue in
                                        v.kind@ SqKind.int == if
                                            op DbqOp.gt == op DbqOp.ge == or turn != if v.v@ l.low@ max l.low! else v.v@ l.high@ min l.high! end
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

#__dbq_bound [*, c:SqRows | l:DbqLoop] -> [*]
# The walk is only over the rowids between the loop's limits.
word __dbq_bound
    sq_values_new let c:SqRows l:DbqLoop vs:SqValues in
        defer vs sq_values_free end
        l.low@ 0x8000000000000000 != if vs l.low@ sq_add_int c vs sq_from drop end
        l.high@ 0x7fffffffffffffff != if vs sq_values_clear vs l.high@ sq_add_int c vs sq_to drop end
    end
end

#__dbq_about [*, c:SqRows | most:int] -> [* | n:int]
# How many rows the walk has from here on when these are not more than `most`,
# else about how many its tree has.
word __dbq_about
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

#__dbq_rows_of [*, q:DbQuery | source:int] -> [* | n:int]
# About how many rows the table has.
word __dbq_rows_of
    let q:DbQuery source in
        q.file@ DbvFile.db@ q source __dbq_table DbqSource.table@ SqTable.name@ sq_rows let c:SqRows in
            defer c sq_rows_free end
            c _DBQ_COUNTED __dbq_about
        end
    end
end

#__dbq_rows_left [*, q:DbQuery, l:DbqLoop | all:int] -> [* | n:int]
# About how many rows of all in the loop's table the conditions leave: by the
# limits of the rowids, or the range of one of the indexes, whichever is less.
word __dbq_rows_left
    sq_values_new sq_values_new let q:DbQuery l:DbqLoop all from:SqValues to:SqValues in
        defer from sq_values_free to sq_values_free end
        q.file@ DbvFile.db@ q l.source@ __dbq_table DbqSource.table@ let db:Sqlite t:SqTable in
            all let least in
                t sq_index_count 1 + for i in
                    i if t i 1 - sq_index_at else t.key@ end let ix:SqIndex in
                        ix if ix __dbq_sound? else 1 end if
                            q l ix from to __dbq_range drop
                            from.count@ to.count@ or if
                                i if db ix.name@ sq_rows_by else db t.name@ sq_rows end let c:SqRows in
                                    defer c sq_rows_free end
                                    from.count@ if c from sq_from drop end
                                    to.count@ if c to sq_to drop end
                                    c _DBQ_COUNTED 1 + sq_skip let n in
                                        n _DBQ_COUNTED > if all int>float q l ix from to __dbq_share int>float f* 1048576.0 f/ float>int n max n! end
                                        n least min least!
                                    end
                                end
                            end
                        end
                    end
                end
                least
            end
        end
    end
end

#__dbq_passing [*, q:DbQuery, l:DbqLoop | me:int] -> [* | part:float]
# Which part of the rows the conditions on the loop's table alone leave, those
# of a range aside: tried on a few rows from all over the table.
word __dbq_passing
    0 0 2 da_new let q:DbQuery l:DbqLoop me seen left conds in
        defer conds da_free end
        l.after@ da_len for i in l.after@ i da_get as DbqNode let n:DbqNode in n.refs@ me == n.in_range@ not and if conds n da_push conds! end end end
        conds da_len 0 == if 1.0 ret end
        q l.source@ __dbq_table let s:DbqSource in
            try
                q.file@ DbvFile.db@ s.table@ SqTable.name@ sq_rows let c:SqRows in
                    defer 0 s.walk! s.walks@ 1 + s.walks! c sq_rows_free end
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
                                    s.serial@ 1 + s.serial!  seen 1 + seen!
                                    q conds __dbq_hold? if left 1 + left! end
                                end
                            end
                        end
                    end
                end
            catch let e in e err_free 1.0 ret end end
            s.serial@ 1 + s.serial!
        end
        left 1 + int>float seen 1 + int>float f/
    end
end

#__dbq_coming [*, q:DbQuery | l:DbqLoop] -> [* | n:int]
# About how many rows the first loop gives.
word __dbq_coming
    let q:DbQuery l:DbqLoop in
        q l.source@ __dbq_rows_of let all in
            q l all __dbq_rows_left int>float q l 1 l.source@ shl __dbq_passing f* float>int 1 max
        end
    end
end

#__dbq_fetch [*, q:DbQuery, source:int | all:int] -> [* | ns:int]
# About how long it takes to find a row by its rowid: longer when the table is
# larger than what is kept of the file in memory.
word __dbq_fetch
    let q:DbQuery source all in
        q.file@ DbvFile.db@ let db:Sqlite in
            db q source __dbq_table DbqSource.table@ SqTable.name@ sq_rows let c:SqRows in
                defer c sq_rows_free end
                c sq_next not if 300 ret end
                all c _sq_top SqPage.cells@ 1 max / db.page_size@ * db.cache@ > if 1800 else 300 end
            end
        end
    end
end

#__dbq_keys_from? [*, inner:DbqLoop, outer:DbqLoop | ix:SqIndex] -> [* | flag:flag]
# Whether the inner loop's keys go up or down when the outer one goes by this
# index, 0: by its rowids.  (Rows are found sooner then: each is near the last.)
word __dbq_keys_from?
    let inner:DbqLoop outer:DbqLoop ix:SqIndex in
        inner.key@ let key:DbqNode in
            key if key.op@ DbqOp.column == if key.source@ outer.source@ == else 0 end else 0 end not if 0 ret end
            ix if ix 0 sq_key_at SqKey.column@ else SQ_ROWID end key.col@ ==
        end
    end
end

#__dbq_near? [*, q:DbQuery, outer:DbqLoop | inner:DbqLoop] -> [* | flag:flag]
# Whether the outer loop can go over all of its table so.
word __dbq_near?
    let q:DbQuery outer:DbqLoop inner:DbqLoop in
        q outer.source@ __dbq_table let s:DbqSource in
            s.table@ let t:SqTable in
                inner outer t.key@ __dbq_keys_from? if 1 ret end
                t sq_index_count for i in
                    t i sq_index_at let ix:SqIndex in
                        inner outer ix __dbq_keys_from? if ix __dbq_sound? if s ix __dbq_covers? if 1 ret end end end
                    end
                end
            end
        end
        0
    end
end

#__dbq_cost [*, q:DbQuery, n:int, near:flag, inner:DbqLoop | worth:int] -> [*, cost:int, rows:int | way:DbqWay]
# How the rows of a table are best found for each of n rows of the ones
# before, about how many nanoseconds that takes, and how many rows come of it.
# worth: how they can be (__dbq_reach), near: their keys are in an order.
word __dbq_cost
    let q:DbQuery n near inner:DbqLoop worth in
        q inner.source@ __dbq_rows_of let others in
            # looking them up in the memory, where all of them are put first (of
            # many, few are in the processor's cache)
            others 350 * n others 20000 < if 80 else 200 end * + let kept in
                # (as many as each row of the table that the key is from has)
                worth 3 == if n elif worth 0 == if others int>float n int>float f* 1.0e15 fmin float>int
                else
                    inner.key@ DbqNode.op@ DbqOp.column == if q inner.key@ DbqNode.source@ __dbq_rows_of else others end others min 1 max let all in
                        others int>float n int>float f* all int>float f/ 1.0e15 fmin float>int 1 max
                    end
                end
                let rows in
                    worth match
                        # (what is kept takes memory: where the rowid finds them only so many are)
                        [3] => n near if 80 else q inner.source@ others __dbq_fetch end * let found in kept found < others 200000 < and if kept DbqWay.hash else found DbqWay.rowid end end
                        [2] =>
                            rows q inner.source@ __dbq_table inner.index@ __dbq_covers? if 40 else q inner.source@ others __dbq_fetch 100 + end *
                            n near if 250 else 500 end * + let found in kept found < if kept DbqWay.hash else found DbqWay.index end end
                        [1] => kept DbqWay.hash
                        [_] => others 350 * rows 50 * + DbqWay.rows
                    end
                    let cost way in cost rows 50 * + rows way end
                end
            end
        end
    end
end

#__dbq_part [*, q:DbQuery, source:int | conds:ptr] -> [* | l:DbqLoop]
# A loop, not one of the query's, over the rows that these conditions leave.
word __dbq_part
    let q:DbQuery source conds in
        q.arena@ DbqLoop.size arena_zalloc as DbqLoop let l:DbqLoop in
            source l.source!  0x8000000000000000 l.low!  0x7fffffffffffffff l.high!  conds l.after!  conds l.conds!
            q l __dbq_limits
            l
        end
    end
end

#__dbq_turned? [*, q:DbQuery | conds:ptr] -> [* | flag:flag]
# Whether the second of two tables should better be the first.
word __dbq_turned?
    let q:DbQuery conds in
        q 0 conds __dbq_part q 1 conds __dbq_part let a:DbqLoop b:DbqLoop in
            q a conds 0 __dbq_reach 2 >= q b conds 0 __dbq_reach 2 >= let a_found b_found in
                0 a.index! 0 b.index!
                q b conds 1 __dbq_reach q a conds 2 __dbq_reach let ab ba in
                    a_found ab 2 >= and if 0 ret end
                    b_found ba 2 >= and if 1 ret end
                    ab ba or 0 == if 0 ret end
                    q q a __dbq_coming q a b __dbq_near? b ab __dbq_cost 2drop
                    q q b __dbq_coming q b a __dbq_near? a ba __dbq_cost 2drop >
                end
            end
        end
    end
end

#__dbq_own [*, to:ptr, from:ptr | me:int] -> [* | to:ptr]
# Moves the conditions that need no other table.
word __dbq_own
    0 let to from me left in
        from da_len for i in
            from i da_get as DbqNode let n:DbqNode in
                n.refs@ me bnot band 0 == if to n da_push to! else from left n da_set_at left 1 + left! end
            end
        end
        from left da_truncate drop
        to
    end
end

#__dbq_plan [* | q:DbQuery] -> [*]
# Makes the loops.
word __dbq_plan
    dup DbQuery.sources@ da_len 0 8 da_new let q:DbQuery count turned conds in
        defer conds da_free end
        count 0 == if ret end
        q q.where@ conds __dbq_split conds!
        count 2 == if q 1 __dbq_table DbqSource.left@ not else 0 end if
            q q 1 __dbq_table DbqSource.on@ conds __dbq_split conds!
            q 1 __dbq_table 0 DbqSource.on!
            q conds __dbq_turned? turned!
        end
        count for i in q turned if 1 i - else i end __dbq_loop drop end
        # each condition is looked at as soon as its tables are on a row
        0 0 let before coming in
            count for i in
                q.loops@ i da_get as DbqLoop let l:DbqLoop in
                    q l.source@ __dbq_table let s:DbqSource in
                        1 l.source@ shl let me in
                            q s.on@ l.conds@ __dbq_split l.conds!
                            l.conds@ da_len for k in
                                l.conds@ k da_get as DbqNode DbqNode.refs@ before me bor bnot band if "ON uses a table that comes after it" __dbq_wrong end
                            end
                            conds da_len for k in
                                conds k da_get as DbqNode let n:DbqNode in
                                    n if n.refs@ before me bor bnot band 0 == if l.after@ n da_push l.after! conds k 0 da_set_at end end
                                end
                            end
                            q l l.conds@ before __dbq_reach
                            s.left@ not if
                                l.key@ l.side@ l.cond@ l.index@ l.as@ l.by@ let key side cond index as_ by in
                                    q l l.after@ before __dbq_reach let worth in
                                        dup worth < if drop worth else key l.key! side l.side! cond l.cond! index l.index! as_ l.as! by l.by! end
                                    end
                                end
                            end
                            let worth in
                                i 0 == if
                                    worth 3 == if DbqWay.rowid l.way! elif worth 2 == if DbqWay.index l.way! else q l __dbq_limits end
                                    count 1 > if
                                        worth match
                                            [3] => 1
                                            [2] =>
                                                q l __dbq_begin_loop
                                                l.walk@ if l.walk@ _DBQ_COUNTED __dbq_about else 1 end 1 max
                                                q l __dbq_walk_free 0 l.on!
                                            [_] => q l __dbq_coming
                                        end coming!
                                    end
                                else
                                    q coming i 1 == if q q.loops@ 0 da_get as DbqLoop l __dbq_near? else 0 end l worth __dbq_cost l.way! s.left@ if coming max end coming! drop
                                    s.left@ not if coming int>float q l me __dbq_passing f* float>int 1 max coming! end
                                end
                                l.way@ DbqWay.index != if 0 l.index! end
                                # (the rows found by the key are those that are equal; but a
                                # column of texts has its index make a text of a number)
                                l.way@ DbqWay.index == if
                                    l.side@ DbqNode.affinity@ SqAffinity.text as int == l.as@ SqAffinity.text as int != and not
                                else 0 end l.way@ DbqWay.rowid == or l.way@ DbqWay.hash == or if
                                    l.conds@ l.cond@ __dbq_without  l.after@ l.cond@ __dbq_without
                                end
                                l.way@ DbqWay.hash == l.way@ DbqWay.rows == or if
                                    # those on this table alone, before its rows are kept
                                    0 l.index!
                                    l.loads@ l.conds@ me __dbq_own l.loads!
                                    s.left@ not if l.loads@ l.after@ me __dbq_own l.loads! end
                                    q.keep@ s.table@ sq_column_count 1 + 8 * arena_zalloc s.slots!
                                    # (a row's first cell is its key)
                                    s.used@ da_len for k in
                                        s.used@ k da_get let col in s.slots@ col 0 < if s.table@ sq_column_count else col end 8 * + k 1 + ! end
                                    end
                                    64 da_new l.rows!
                                    l.way@ DbqWay.hash == if q 1 __dbq_table_new l.table!  l.table@ DbqTable.how@ l.by@ ! end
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

#__dbq_sound? [* | ix:SqIndex] -> [* | flag:flag]
# Whether the index has all rows, in an order that is known.
word __dbq_sound?
    let ix:SqIndex in
        ix.partial@ ix.computed@ or ix.problem@ nip or if 0 ret end
        ix.keys@ da_len for i in ix i sq_key_at SqKey.collation@ SqCollation.other == if 0 ret end end
        1
    end
end

#__dbq_covers? [*, s:DbqSource | ix:SqIndex] -> [* | flag:flag]
# Whether the index has all the columns that are needed.
word __dbq_covers?
    let s:DbqSource ix:SqIndex in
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

#__dbq_sorted_by [*, q:DbQuery | ix:SqIndex] -> [* | way:int]
# Whether the index, 0: the table's rowids, has the order that is asked for:
# 1, or 2 from its end; 0: it has not.
word __dbq_sorted_by
    0 0 let q:DbQuery ix:SqIndex p way in
        q.orders@ DbqNode.list@ let n:DbqNode in
            while n do
                # (the term's node has the collation; the column is in it)
                n.a@ let of:DbqNode in
                while of.op@ DbqOp.collate == do of.a@ of! end
                of.op@ DbqOp.column != if 0 ret end
                of.col@ SQ_ROWID == n.desc@ 0 != let rowid back in
                    ix if
                        p ix.keys@ da_len >= if 0 ret end
                        ix p sq_key_at let k:SqKey in
                            k.column@ 0 < if rowid else k.column@ of.col@ == k.collation@ as int n.how@ __dbq_how == and end not if 0 ret end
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
                p 1 + p!  n.next@ n!
            end
        end
        way
    end
end

#__dbq_range_end [*, q:DbQuery, key:DbqNode, as:int, by:int, to:SqValues | lower:flag] -> [* | flag:flag]
# The value of key is an end of the range, when it is a nearer one than that
# in `to`.  0: it is NULL.
word __dbq_range_end
    let q:DbQuery key:DbqNode as_ by to:SqValues lower in
        q.z.addr as SqValue q.y.addr as SqValue let v:SqValue old:SqValue in
            q key __dbq_v v __dbq_copy
            v.kind@ SqKind.null == if 0 ret end
            as_ SqAffinity.numeric as int == if v SqAffinity.numeric q.t1@ _sq_apply
            elif as_ SqAffinity.text as int == if q v q.t1@ __dbq_textual end
            to.count@ if
                to 0 old _sq_value_at
                v old by __dbq_how as SqCollation _sq_order let d in lower if d 0 > else d 0 < end not if 1 ret end end
                to sq_values_clear
            end
            to v _sq_add_value
            1
        end
    end
end

#__dbq_range [*, q:DbQuery, l:DbqLoop, ix:SqIndex, from:SqValues | to:SqValues] -> [* | left:int]
# What the conditions say of the index's first column, 0: of the rowid (that
# is in l.low and l.high): the ends of the range, in the order of the index.
# left: how many of the conditions are to be looked at besides.
word __dbq_range
    let q:DbQuery l:DbqLoop ix:SqIndex from:SqValues to:SqValues in
        from sq_values_clear to sq_values_clear
        ix 0 == if
            l.low@ 0x8000000000000000 != if from l.low@ sq_add_int end
            l.high@ 0x7fffffffffffffff != if to l.high@ sq_add_int end
        end
        l.conds@ da_len 0 as DbqNode let left of:DbqNode in
            l.after@ da_len for i in
                l.after@ i da_get as DbqNode let n:DbqNode in
                    0 let known in
                        n.op@ DbqOp.lt >= n.op@ DbqOp.ge <= and if
                            2 for turn in
                                turn if n.b@ n.a@ else n.a@ n.b@ end let side:DbqNode key:DbqNode in
                                    known not side.op@ DbqOp.column == and side.source@ l.source@ == and key.refs@ 0 == and if
                                        ix if
                                            ix 0 sq_key_at let k:SqKey in
                                                k.column@ side.col@ == k.collation@ as int n.by@ == and if side n.as@ __dbq_as_kept? else 0 end if
                                                    n.op@ DbqOp.gt == n.op@ DbqOp.ge == or turn != let lower in
                                                        q key n.as@ n.by@ lower k.desc@ 0 != != if from else to end lower __dbq_range_end if 1 known! side of! end
                                                    end
                                                end
                                            end
                                        elif side.col@ SQ_ROWID == if q key __dbq_v SqValue.kind@ SqKind.int == known! end
                                    end
                                end
                            end
                        end
                        known not if left 1 + left! end
                        known n.op@ DbqOp.le == n.op@ DbqOp.ge == or and n.in_range!
                    end
                end
            end
            # (a value is less than another: it is not NULL then)
            of if
                ix 0 sq_key_at SqKey.desc@ if to else from end let low:SqValues in
                    low.count@ 0 == if
                        of.affinity@ SqAffinity.text as int == if low "" sq_add_text else low 0xfff0000000000000 as float sq_add_real end
                    end
                end
            end
            left
        end
    end
end

#__dbq_spot [* | c:SqRows] -> [* | part:int]
# About how much of the tree is before the walk's row, of 2^20.
word __dbq_spot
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

#__dbq_share [*, q:DbQuery, l:DbqLoop, ix:SqIndex, from:SqValues | to:SqValues] -> [* | part:int]
# About how much of the rows are in the range, of 2^20.
word __dbq_share
    let q:DbQuery l:DbqLoop ix:SqIndex from:SqValues to:SqValues in
        0 1048576 let low high in
            q l.source@ __dbq_table DbqSource.table@ let t:SqTable in
                2 for turn in
                    turn if to else from end let edge:SqValues in
                        edge.count@ if
                            q.file@ DbvFile.db@ ix if ix t.key@ != else 0 end if ix.name@ sq_rows_by else t.name@ sq_rows end let c:SqRows in
                                defer c sq_rows_free end
                                turn if c edge sq_to sq_reverse else c edge sq_from end sq_next not if 0 ret end
                                c __dbq_spot turn if high! else low! end
                            end
                        end
                    end
                end
            end
            high low - 1 max
        end
    end
end

#__dbq_grouped_by? [*, q:DbQuery, s:DbqSource | ix:SqIndex] -> [* | flag:flag]
# Whether the index, 0: the table's rowids, has the rows of each group one
# after the other, the groups in their order, and in each the rows as the
# table has them.
word __dbq_grouped_by?
    let q:DbQuery s:DbqSource ix:SqIndex in
        q.groups@ DbqNode.count@ let n in
            q.groups@ DbqNode.list@ 0 let of:DbqNode i in
                while of do
                    of let at_:DbqNode in
                        while at_.op@ DbqOp.collate == do at_.a@ at_! end
                        at_.op@ DbqOp.column != if 0 ret end
                        ix if
                            i ix.keys@ da_len >= if 0 ret end
                            ix i sq_key_at let k:SqKey in k.column@ at_.col@ == k.collation@ as int of.how@ __dbq_how == and k.desc@ 0 == and not if 0 ret end end
                        else at_.col@ SQ_ROWID == n 1 == and not if 0 ret end end
                    end
                    i 1 + i!  of.next@ of!
                end
            end
            ix 0 == if 1 ret end
            ix.keys@ da_len n == if 1 ret end
            s ix __dbq_covers? if 1 ret end
            q ix __dbq_loose? not
        end
    end
end

#__dbq_loose? [*, q:DbQuery | ix:SqIndex] -> [* | flag:flag]
# Whether an answer has more of a group than its keys and what is the same in
# whatever order its rows come.
word __dbq_loose?
    let q:DbQuery ix:SqIndex in
        q.sums@ da_len for i in q.sums@ i da_get as DbqNode DbqNode.fn@ DbqFn.concat == if 1 ret end end
        q.bare@ da_len for i in
            q.bare@ i da_get as DbqNode DbqNode.col@ let col in
                0 let key in
                    q.groups@ DbqNode.list@ let of:DbqNode in
                        while of do
                            of let at_:DbqNode in while at_.op@ DbqOp.collate == do at_.a@ at_! end at_.col@ col == if 1 key! end end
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

#__dbq_in_order? [*, q:DbQuery | n:DbqNode] -> [* | flag:flag]
# Whether the first loop's index has equal values of a count(DISTINCT x), sum
# or avg one after the other, all rows being one group.
word __dbq_in_order?
    let q:DbQuery n:DbqNode in
        q.groups@ q.loops@ da_len 0 == or n.fn@ DbqFn.counted == n.fn@ DbqFn.sum >= n.fn@ DbqFn.avg <= and or not or if 0 ret end
        q.loops@ 0 da_get as DbqLoop n.list@ let l:DbqLoop of:DbqNode in
            l.way@ DbqWay.scan == l.index@ and of.op@ DbqOp.column == and if of.source@ l.source@ == else 0 end not if 0 ret end
            l.index@ 0 sq_key_at let k:SqKey in k.column@ of.col@ == k.collation@ as int n.by@ __dbq_how == and end
        end
    end
end

#__dbq_nearest [*, q:DbQuery, l:DbqLoop | t:SqTable] -> [* | done:flag]
# The least or greatest value of a column is at an end of its index.
word __dbq_nearest
    let q:DbQuery l:DbqLoop t:SqTable in
        q.sums@ 0 da_get as DbqNode let n:DbqNode in
            n.fn@ DbqFn.min == n.fn@ DbqFn.max == or n.list@ 0 != and not if 0 ret end
            n.list@ let of:DbqNode in
                of.op@ DbqOp.column != if 0 ret end
                n.fn@ DbqFn.max == 0 as SqIndex let back ix:SqIndex in
                    of.col@ SQ_ROWID != if
                        t of.col@ dbv_index_on ix!
                        ix 0 == t.key@ and if t t.key@ of.col@ dbv_usable? if t.key@ ix! end end
                        ix 0 == if 0 ret end
                        ix 0 sq_key_at let k:SqKey in
                            k.collation@ as int n.by@ __dbq_how != if 0 ret end
                            back k.desc@ 0 != != back!
                        end
                    elif t.keyed@ if 0 ret end
                    sq_values_new sq_values_new let from:SqValues to:SqValues in
                        defer from sq_values_free to sq_values_free end
                        q l ix from to __dbq_range if 0 ret end
                        q l ix from to back __dbq_take
                    end
                    1 q.nearest!
                    1
                end
            end
        end
    end
end

#__dbq_take [*, q:DbQuery, l:DbqLoop, ix:SqIndex, from:SqValues, to:SqValues | back:flag] -> [*]
# The loop goes by this index, 0: by the rowids.  (__dbq_range was asked for
# it last.)
word __dbq_take
    let q:DbQuery l:DbqLoop ix:SqIndex from:SqValues to:SqValues back in
        ix l.index!  back l.back!
        0 let left in
            l.after@ da_len for i in
                l.after@ i da_get as DbqNode let n:DbqNode in n.in_range@ not if l.after@ left n da_set_at left 1 + left! end end
            end
            l.after@ left da_truncate drop
        end
        ix if
            0x8000000000000000 l.low!  0x7fffffffffffffff l.high!
            from.count@ if sq_values_new l.from!  from 0 q.z.addr as SqValue _sq_value_at  l.from@ q.z.addr as SqValue _sq_add_value end
            to.count@ if sq_values_new l.to!  to 0 q.z.addr as SqValue _sq_value_at  l.to@ q.z.addr as SqValue _sq_add_value end
        end
    end
end

#__dbq_shorter [* | q:DbQuery] -> [*]
# How the first table is read when none of its rows is looked for by a value:
# from its start, or by an index that has a range of the rows, all that is
# needed of them, or their order.  Each way is given what it is thought to
# cost; a row of the table is 1000.
word __dbq_shorter
    let q:DbQuery in
        q.loops@ da_len 0 == if ret end
        q.loops@ 0 da_get as DbqLoop let l:DbqLoop in
            l.way@ DbqWay.scan != if ret end
            q.loops@ da_len 1 == q l.source@ __dbq_table let one s:DbqSource in s.table@ let t:SqTable in
                one q.grouping@ and q.groups@ 0 == and q.sums@ da_len 0 > and if
                    l.after@ da_len l.conds@ da_len or 0 == q.bare@ da_len 0 == and if
                        1 q.counting!
                        q.sums@ da_len for i in
                            q.sums@ i da_get as DbqNode let n:DbqNode in n.fn@ DbqFn.counted == n.list@ 0 == and not if 0 q.counting! end end
                        end
                    end
                    q.sums@ da_len 1 == if q l t __dbq_nearest if ret end end
                end
                sq_values_new sq_values_new let from:SqValues to:SqValues in
                    defer from sq_values_free to sq_values_free end
                    0x7fffffffffffffff 0 as SqIndex 0 let least best:SqIndex best_way in
                        t sq_index_count 1 + for i in
                            i if t i 1 - sq_index_at else t.key@ end let ix:SqIndex in
                                i 0 == ix 0 == and if 1 elif ix __dbq_sound? if 1 else i 0 == end if
                                    q l ix from to __dbq_range 0 let left way in
                                        # 1: the rows come in the order that is wanted, 2: from the end, 0: not
                                        1 let needs in
                                            one not if 0 needs!
                                            elif q.groups@ if
                                                q s ix __dbq_grouped_by? way!
                                                way q.orders@ 0 != and q.limit@ 0 != and if
                                                    q ix __dbq_sorted_by 2 == if q ix __dbq_loose? not if 2 way! end end
                                                end
                                            elif q.grouping@ if 0 needs!
                                            elif q.orders@ if q ix __dbq_sorted_by way!
                                            else 0 needs! end
                                            ix if ix __dbq_sound? not if 0 way! end end
                                            t sq_column_count ix if ix.keys@ da_len else 0 end let columns keys in
                                                i 0 == if 1000
                                                elif s ix __dbq_covers? if keys columns < if 1000 keys 1 + * columns 1 + / 250 max 900 min else 1000 end
                                                else 25000 end
                                                let each in
                                                    # few rows are read when the first ones are enough
                                                    one q.limit@ 0 != and left 0 == and q.having@ 0 == and q.distinct@ 0 == and q.groups@ 0 != q.grouping@ 0 == or and if
                                                        q.orders@ if way if q ix __dbq_sorted_by way == else 0 end
                                                        elif needs if way
                                                        else 1 end
                                                    else 0 end if each 1000 / 1 +
                                                    else
                                                        from.count@ to.count@ or if q l ix from to __dbq_share else 1048576 end let part in
                                                        # (rows of the next table are looked up in some order or in none)
                                                        one not if q.loops@ 1 da_get as DbqLoop let next:DbqLoop in
                                                            next.way@ DbqWay.index == next.way@ DbqWay.rowid == or if next l ix __dbq_keys_from? not if each 15000 + each! end end
                                                        end end
                                                            part each * needs way 0 == and if part 500 * + end 1048576 /
                                                        end
                                                    end
                                                    let cost in cost least < if cost least! ix best! way best_way! end end
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                        end
                        q l best from to __dbq_range drop
                        q l best from to best_way 2 == __dbq_take
                        one best_way 0 != and if
                            q.groups@ if 1 q.in_order! end
                            q.orders@ if q best __dbq_sorted_by best_way == if 0 q.orders! end end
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

#__dbq_walk_free [*, q:DbQuery | l:DbqLoop] -> [*]
word __dbq_walk_free
    let q:DbQuery l:DbqLoop in
        l.walk@ if l.walk@ sq_rows_free 0 l.walk! q l.source@ __dbq_table let s:DbqSource in 0 s.walk! s.walks@ 1 + s.walks! end end
    end
end

#__dbq_place_free [* | l:DbqLoop] -> [*]
word __dbq_place_free let l:DbqLoop in l.place@ if l.place@ sq_values_free 0 l.place! end end end

#__dbq_drop [* | q:DbQuery] -> [*]
# Forgets the statement and all that was found.
word __dbq_drop
    let q:DbQuery in
        q.loops@ da_len for i in
            q.loops@ i da_get as DbqLoop let l:DbqLoop in
                q l __dbq_walk_free  l __dbq_place_free
                l.keys@ if l.keys@ sq_values_free end
                l.from@ if l.from@ sq_values_free end
                l.to@ if l.to@ sq_values_free end
                l.conds@ da_free l.after@ da_free l.loads@ da_free
                l.rows@ if l.rows@ da_free end
                l.table@ __dbq_table_free
            end
        end
        q.sources@ da_len for i in q i __dbq_table DbqSource.used@ let used in used if used da_free end end end
        q.sums@ da_len for i in q.sums@ i da_get as DbqNode let n:DbqNode in n.table@ __dbq_table_free n.numbers@ __dbq_table_free end end
        q.seen_rows@ __dbq_table_free  q.group_table@ __dbq_table_free
        q.bufs@ da_len for i in q.bufs@ i da_get strbuf_free end
        q.sort@ __dbq_sort_free
        q.loops@ da_clear drop  q.sources@ da_clear drop  q.sums@ da_clear drop  q.bufs@ da_clear drop
        q.bare@ da_clear drop  q.group_list@ da_clear drop  q.rows@ da_clear drop
        q.names@ strlist_free strlist_new q.names!
        q.arena@ arena_reset drop  q.store@ arena_reset drop  q.keep@ arena_reset drop
        0 q.sort! 0 q.seen_rows! 0 q.seen_last! 0 q.group_table! 0 q.in_order! 0 q.group_on! 0 q.used! 0 q.nodes!
        0 q.distinct! 0 q.results! 0 q.where! 0 q.groups! 0 q.having! 0 q.orders! 0 q.limit! 0 q.offset!
        0 q.grouping! 0 q.left! 0 q.level! 0 q.loading! 0 q.skip! 0 q.given! 0 q.out! 0 q.at! 0 q.counting! 0 q.nearest! 0 q.capped! 0 q.cut_off! 0 q.seen!
        -1 q.first_of! -1 q.take!  DbqPhase.begin q.phase!
    end
end

#dbq_free [* | q:DbQuery] -> [*]
word dbq_free
    let q:DbQuery in
        q __dbq_drop
        q.held@ if q.file@ DbvFile.db@ sq_release end
        q.loops@ da_free q.sources@ da_free q.sums@ da_free q.bufs@ da_free q.bare@ da_free q.group_list@ da_free q.rows@ da_free
        q.names@ strlist_free  q.sql@ str_free
        q.arena@ arena_free q.store@ arena_free q.keep@ arena_free
        q.t1@ strbuf_free q.t2@ strbuf_free
        q hfree
    end
end

#__dbq_bares [*, q:DbQuery | n:DbqNode] -> [*]
# The columns outside of the sums: a group's first row gives them.
word __dbq_bares
    let q:DbQuery n:DbqNode in
        n 0 == if ret end
        n.op@ DbqOp.sums == if ret end
        n.op@ DbqOp.column == if q.bare@ n da_find 0 < if q.bare@ n da_push q.bare! end ret end
        q n.a@ __dbq_bares q n.b@ __dbq_bares q n.c@ __dbq_bares
        n.list@ let arg:DbqNode in while arg do q arg __dbq_bares arg.next@ arg! end end
    end
end

#__dbq_opening [* | q:DbQuery] -> [*]
# Refuses what is not a SELECT by its first word.
word __dbq_opening
    let q:DbQuery in
        q.sql@ trim let s:str in
            0 let n in
                while n s.len < if s.ptr n + u8@ is_alpha? else 0 end do n 1 + n! end
                s.len 0 == if "the statement is empty" __dbq_wrong end
                n 0 > s.ptr n "select" streq_ci not and if
                    s.ptr n "only SELECT is supported, not %s" sprintf __dbq_fail
                end
            end
        end
    end
end

#__dbq_prepare [* | q:DbQuery] -> [*]
# Reads the statement, and says how it is answered.
word __dbq_prepare
    let q:DbQuery in
        q __dbq_drop
        q __dbq_opening
        q.sql@ q _DbqSql.parse let problem:str in problem nip if problem __dbq_fail end end
        q.nodes@ 900 > if "the expression is nested too deeply" __dbq_wrong end
        q.sources@ da_len DBQ_TABLES > if "too many tables" __dbq_wrong end
        q.file@ DbvFile.db@ let db:Sqlite in
            q.sources@ da_len for i in
                q i __dbq_table let s:DbqSource in
                    db s.name@ sq_table let t:SqTable in
                        t s.table!  4 da_new s.used!  1 s.walks!
                        t.form@ SqForm.view == if t.name@ "%s is a view: only tables can be read" sprintf __dbq_fail end
                        t.form@ SqForm.virtual == if t.name@ "%s is a virtual table: its rows are not in the file as a table's" sprintf __dbq_fail end
                        t.problem@ nip if t.problem@ t.name@ "%s: %s" sprintf __dbq_fail end
                    end
                end
            end
        end
        # the results
        q DbqOp.value "" __dbq_named q.results@ DbqNode.list@ let all:DbqNode r:DbqNode in
            while r do
                r.next@ let next:DbqNode in
                    0 r.next!
                    r.op@ DbqOp.star == if q r.name@ all __dbq_star
                    else
                        q r _DBQ_SUMS __dbq_resolve let to:DbqNode in
                            r.alias@ to.alias!  r.text@ to.text!
                            q all to __dbq_add
                        end
                    end
                    next r!
                end
            end
            all q.results!
            all.list@ r!
            while r do
                q.names@ r.alias@ nip if r.alias@ elif r.op@ DbqOp.column == if r.name@ else r.text@ end strlist_push q.names!
                r.next@ r!
            end
            all.count@ q.width!
        end
        q q.where@ _DBQ_ALIAS __dbq_resolve q.where!
        q.sources@ da_len for i in
            q i __dbq_table let s:DbqSource in q s.on@ 0 __dbq_resolve s.on! end
        end
        q.groups@ if q q.groups@ _DBQ_ALIAS "GROUP BY" __dbq_listed end
        q q.having@ _DBQ_ALIAS _DBQ_SUMS bor __dbq_resolve q.having!
        q.orders@ if q q.orders@ _DBQ_ALIAS _DBQ_SUMS bor "ORDER BY" __dbq_listed end
        q q.limit@ 0 __dbq_resolve q.limit!  q q.offset@ 0 __dbq_resolve q.offset!
        q.limit@ if q.limit@ DbqNode.refs@ if "LIMIT is a number" __dbq_wrong end end
        q.offset@ if q.offset@ DbqNode.refs@ if "OFFSET is a number" __dbq_wrong end end
        q.groups@ q.sums@ da_len or if 1 else 0 end q.grouping!
        q.having@ q.grouping@ not and if "HAVING is for groups: there is no GROUP BY" __dbq_wrong end
        q.grouping@ if
            q.results@ DbqNode.list@ let r:DbqNode in while r do q r __dbq_bares r.next@ r! end end
            q q.having@ __dbq_bares
            q.orders@ if q.orders@ DbqNode.list@ let r:DbqNode in while r do q r __dbq_bares r.next@ r! end end end
            0 let best in
                q.sums@ da_len for i in
                    q.sums@ i da_get as DbqNode let n:DbqNode in
                        i n.number!
                        n.fn@ DbqFn.min == n.fn@ DbqFn.max == or if best 1 + best! i q.first_of! end
                        n.distinct@ if q 2 __dbq_table_new n.table!  n.table@ DbqTable.how@ 8 + n.by@ !  q 0 __dbq_table_new n.numbers! end
                    end
                end
                best 1 != if -1 q.first_of! end
            end
            q.groups@ if
                q q.groups@ DbqNode.count@ __dbq_table_new q.group_table!
                q.groups@ DbqNode.list@ 0 let n:DbqNode i in while n do q.group_table@ DbqTable.how@ i 8 * + n.how@ __dbq_how ! i 1 + i! n.next@ n! end end
            end
        end
        q.distinct@ if
            q q.width@ __dbq_table_new q.seen_rows!
            q.results@ DbqNode.list@ 0 let n:DbqNode i in while n do q.seen_rows@ DbqTable.how@ i 8 * + n.how@ __dbq_how ! i 1 + i! n.next@ n! end end
        end
        q __dbq_plan  q __dbq_shorter
        q.sums@ da_len for i in q.sums@ i da_get as DbqNode let n:DbqNode in n.distinct@ if q n __dbq_in_order? n.ordered! end end end
        q.arena@
        q.width@ q.orders@ if q.orders@ DbqNode.count@ else 0 end + q.groups@ if q.groups@ DbqNode.count@ else 0 end max
        0 q.sources@ da_len for i in q i __dbq_table DbqSource.used@ da_len 1 + max end max
        1 + SqValue.size * arena_zalloc q.cells!
        q.arena@ SqValue.size 2 * arena_zalloc q.pair!
        DbqPhase.begin q.phase!
        q.file@ DbvFile.db@ dbv_stamp q.stamp!
    end
end

#dbq_new [*, f:DbvFile | sql:str] -> [* | q:DbQuery]
# A query; the error says what is wrong in the statement.
word dbq_new
    let f:DbvFile sql:str in
        DbQuery.size halloc as DbQuery let q:DbQuery in
            q DbQuery.size memzero
            f q.file!  sql str_copy q.sql!
            4 da_new q.loops! 4 da_new q.sources! 4 da_new q.sums! 4 da_new q.bufs! 4 da_new q.bare! 4 da_new q.group_list! 64 da_new q.rows!
            strlist_new q.names!
            4096 arena_new_heap q.arena! 65536 arena_new_heap q.store! 65536 arena_new_heap q.keep!
            64 strbuf_new q.t1! 64 strbuf_new q.t2!
            defer on-failure q dbq_free end
            f.db@ sq_hold
            defer f.db@ sq_release end
            q __dbq_prepare
            q
        end
    end
end
must-use

#__dbq_open [*, q:DbQuery | l:DbqLoop] -> [*]
# The loop's walk, from its start or from where it was.
word __dbq_open
    let q:DbQuery l:DbqLoop in
        q l.source@ __dbq_table let s:DbqSource in
            q.file@ DbvFile.db@ s.table@ let db:Sqlite t:SqTable in
                l.index@ if l.index@ t.key@ != else 0 end if db l.index@ SqIndex.name@ sq_rows_by else db t.name@ sq_rows end let c:SqRows in
                    c l.walk!  c s.walk!
                    l.back@ if c sq_reverse drop end
                    l.way@ match
                        [DbqWay.index] => c l.keys@ sq_only drop
                        [DbqWay.scan] =>
                            c l __dbq_bound
                            l.from@ if c l.from@ sq_from drop end
                            l.to@ if c l.to@ sq_to drop end
                        [_] =>
                    end
                    l.place@ if
                        l.way@ DbqWay.rowid == if c l.was@ sq_find else c l.place@ l.back@ if sq_to else sq_from end sq_next end
                        not if "a row is not there any more" __dbq_wrong end
                        l __dbq_place_free
                        s.serial@ 1 + s.serial!
                    end
                end
            end
        end
    end
end

#__dbq_key [*, q:DbQuery | l:DbqLoop] -> [* | v:SqValue]
# The value that the loop's rows are looked for by, as the comparison has it.
word __dbq_key
    let q:DbQuery l:DbqLoop in
        q.z.addr as SqValue let v:SqValue in
            q l.key@ __dbq_v v __dbq_copy
            l.as@ SqAffinity.numeric as int == if v SqAffinity.numeric q.t1@ _sq_apply
            elif l.as@ SqAffinity.text as int == if q v q.t1@ __dbq_textual end
            v
        end
    end
end

#__dbq_begin_loop [*, q:DbQuery | l:DbqLoop] -> [*]
# Before the first row of the loop, for the rows the ones around it are on.
word __dbq_begin_loop
    let q:DbQuery l:DbqLoop in
        1 l.on! 0 l.matched! 0 l.pos!
        q l.source@ __dbq_table let s:DbqSource in
            0 s.none!
            l.way@ match
                [DbqWay.scan] => q l __dbq_open
                [DbqWay.rowid] =>
                    q l __dbq_key let v:SqValue in
                        v.kind@ SqKind.int == if v.v@ l.pos!
                        elif v.kind@ SqKind.real == if
                            v.v@ as float __dbq_cut l.pos!
                            l.pos@ v.v@ as float _sq_int_real if 0 l.on! end
                        else 0 l.on! end
                    end
                [DbqWay.index] =>
                    q l __dbq_key let v:SqValue in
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
                        l.walk@ if l.walk@ sq_rewind l.keys@ sq_only drop else q l __dbq_open end
                    end
                [DbqWay.hash] =>
                    0 l.row!
                    q l __dbq_key let v:SqValue in
                        # (a double that is no whole number is nobody's rowid)
                        v.kind@ SqKind.real == l.side@ DbqNode.col@ SQ_ROWID == and if v.v@ as float dup float>int int>float f== else v.kind@ SqKind.null != end not if 0 l.on!
                        else
                            v q.pair@ as SqValue __dbq_copy
                            l.table@ q.pair@ l.table@ q.pair@ __dbq_table_hash __dbq_table_find l.row!
                            l.row@ not if 0 l.on! end
                        end
                    end
                [_] =>
            end
        end
    end
end

#__dbq_next [*, q:DbQuery | l:DbqLoop] -> [* | flag:flag]
# The loop's next row.
word __dbq_next
    let q:DbQuery l:DbqLoop in
        l.on@ not if 0 ret end
        q l.source@ __dbq_table let s:DbqSource in
            l.way@ match
                [DbqWay.scan | DbqWay.index] =>
                    l.walk@ sq_next if s.serial@ 1 + s.serial! q.seen@ 1 + q.seen! 1 ret end
                    # (an index's walk looks for the next key too)
                    l.way@ DbqWay.index != if q l __dbq_walk_free end
                [DbqWay.rowid] =>
                    0 l.on!
                    l.walk@ 0 == if q l __dbq_open end
                    l.walk@ l.pos@ sq_find if s.serial@ 1 + s.serial! q.seen@ 1 + q.seen! 1 ret end
                [DbqWay.hash] =>
                    l.row@ as DbqRow let row:DbqRow in row if row s.row! row.link@ l.row! 1 ret end end
                [_] =>
                    l.pos@ l.rows@ da_len < if l.rows@ l.pos@ da_get s.row! l.pos@ 1 + l.pos! 1 ret end
            end
        end
        0 l.on!
        0
    end
end

#__dbq_hold? [*, q:DbQuery | conds:ptr] -> [* | flag:flag]
# Whether all of the conditions are true.
word __dbq_hold?
    let q:DbQuery conds in
        conds da_len for i in q conds i da_get as DbqNode __dbq_v __dbq_truth 1 != if 0 ret end end
        1
    end
end

#__dbq_give [* | q:DbQuery] -> [* | more:flag]
# One row of the answer, from what the tables or the group have now: 0 when
# no more are wanted.
word __dbq_give
    dup DbQuery.results@ DbqNode.list@ 0 let q:DbQuery n:DbqNode i in
        while n do q n __dbq_v q.cells@ i __dbq_cell __dbq_copy i 1 + i! n.next@ n! end
        q.distinct@ if
            # (rows that an index gives are often as the one before)
            q.seen_last@ if q.seen_rows@ q.cells@ q.seen_last@ __dbq_same_keys? if 1 ret end end
            q.seen_rows@ q.cells@ __dbq_table_hash let h in
                q.seen_rows@ q.cells@ h __dbq_table_find let old:DbqRow in old if old q.seen_last! 1 ret end end
                q q.keep@ q.cells@ q.width@ __dbq_keep q.seen_last!
                q.seen_rows@ q.seen_last@ h __dbq_table_add
            end
        end
        q.orders@ if
            q.orders@ DbqNode.list@ n!
            while n do q n __dbq_v q.cells@ i __dbq_cell __dbq_copy i 1 + i! n.next@ n! end
        else
            q.take@ q.given@ == if 0 ret end
            q.skip@ if q.skip@ 1 - q.skip! 1 ret end
        end
        q.rows@ q q.store@ q.cells@ i __dbq_keep da_push q.rows!
        q.given@ 1 + q.given!
        q.orders@ if 1 else q.given@ q.take@ != end
    end
end

#__dbq_step_loops [* | q:DbQuery] -> [* | more:flag]
# Goes on from row to row, in the innermost loop that has one, up to 64
# times: 0 when there is none, or no more are wanted.
word __dbq_step_loops
    64 let q:DbQuery times in
        begin
            q.loops@ q.level@ da_get as DbqLoop let l:DbqLoop in
                q l.source@ __dbq_table q.level@ 1 + q.loops@ da_len ==
                l.conds@ da_len l.after@ da_len q.grouping@ q.counting@ q.nearest@ or let s:DbqSource inmost conds after grouping special in
                    # as long as it is this loop's turn
                    begin
                        times 0 == if 1 ret end
                        times 1 - times!
                        q l __dbq_next if
                            conds if q l.conds@ __dbq_hold? not if continue end end
                            1 l.matched!
                        else
                            s.left@ l.matched@ not and not if
                                q.level@ 0 == if 0 ret end
                                q.level@ 1 - q.level! break
                            end
                            1 l.matched!  1 s.none!
                        end
                        after if q l.after@ __dbq_hold? not if continue end end
                        inmost not if
                            q.loops@ q.level@ 1 + da_get as DbqLoop let next:DbqLoop in
                                q next __dbq_begin_loop
                                # (nothing for this row: the next row at once)
                                next.on@ if 0 else q next.source@ __dbq_table DbqSource.left@ not end if continue end
                            end
                            q.level@ 1 + q.level!
                            break
                        end
                        grouping if
                            q __dbq_group drop
                            special not if continue end
                            q.counting@ if
                                # (the other rows of its page)
                                l.walk@ _sq_page_rest q.group_list@ 0 da_get as DbqRow let more row:DbqRow in
                                    q.seen@ more + q.seen!
                                    q.sums@ da_len for i in row i __dbq_sum_at let sum:DbqSum in sum.count@ more + sum.count! end end
                                end
                            elif q.nearest@ if
                                q.group_list@ 0 da_get as DbqRow 0 __dbq_sum_at let sum:DbqSum in sum.value.kind@ SqKind.null != if 0 ret end end
                            end
                        elif q __dbq_give not if 0 ret end
                    again
                end
            end
        again
    end
end

#__dbq_step_table [* | q:DbQuery] -> [* | more:flag]
# The same for one table that is read from its start: up to 64 rows.
word __dbq_step_table
    dup DbQuery.loops@ 0 da_get as DbqLoop let q:DbQuery l:DbqLoop in
        l.on@ not if 0 ret end
        q l.source@ __dbq_table l.walk@ l.after@ q.grouping@ let s:DbqSource c:SqRows conds grouping in
            64 for
                c sq_next not if q l __dbq_walk_free 0 l.on! 0 ret end
                s.serial@ 1 + s.serial!  q.seen@ 1 + q.seen!
                conds da_len if q conds __dbq_hold? not if continue end end
                grouping if q __dbq_group else q __dbq_give end not if 0 ret end
            end
        end
        1
    end
end

#__dbq_load [*, q:DbQuery, l:DbqLoop | until:int] -> [* | done:flag]
# Keeps the rows of a further table, those that its own conditions leave.
word __dbq_load
    0 let q:DbQuery l:DbqLoop until steps in
        q l.source@ __dbq_table let s:DbqSource in
            l.walk@ 0 == if q l __dbq_open end
            while l.walk@ sq_next do
                s.serial@ 1 + s.serial!  q.seen@ 1 + q.seen!
                q l.loads@ __dbq_hold? if
                    q.cells@ 0 __dbq_cell SqKind.null SqValue.kind!
                    l.way@ DbqWay.hash == if
                        q l.side@ __dbq_v q.z.addr as SqValue __dbq_copy
                        q.z.addr as SqValue let v:SqValue in
                            l.as@ SqAffinity.numeric as int == if v SqAffinity.numeric q.t1@ _sq_apply end
                            v q.cells@ 0 __dbq_cell __dbq_copy
                        end
                    end
                    q.cells@ 0 __dbq_cell SqValue.kind@ SqKind.null != l.way@ DbqWay.rows == or if
                        s.used@ da_len for i in
                            s.walk@ s.used@ i da_get q.cells@ i 1 + __dbq_cell dbv_value
                        end
                        q q.keep@ q.cells@ s.used@ da_len 1 + __dbq_keep let row:DbqRow in
                            l.way@ DbqWay.hash == if
                                l.table@ row __dbq_cells __dbq_table_hash let h in
                                    l.table@ row __dbq_cells h __dbq_table_find let old:DbqRow in
                                        old if
                                            old.tail@ if old.tail@ else old end row DbqRow.link!  row old.tail!
                                        else l.table@ row h __dbq_table_add end
                                    end
                                end
                            else l.rows@ row da_push l.rows! end
                        end
                    end
                end
                steps 1 + steps!
                steps 63 band 0 == if until __dbq_late? if 0 ret end end
            end
            q l __dbq_walk_free
            1
        end
    end
end

#__dbq_pause [* | q:DbQuery] -> [*]
# Remembers where the walks are, and frees them: nothing is locked then.
word __dbq_pause
    let q:DbQuery in
        q.loops@ da_len for i in
            q.loops@ i da_get as DbqLoop let l:DbqLoop in
                l.walk@ if
                    l.walk@ SqRows.state@ 1 == if l __dbq_place_free  l.walk@ dbv_place l.place! l.way@ DbqWay.rowid == if l.walk@ sq_rowid l.was! end end
                    l.walk@ SqRows.state@ 2 == l.way@ DbqWay.rowid != and if 0 l.on! end
                    q l __dbq_walk_free
                end
            end
        end
    end
end

#__dbq_resume [* | q:DbQuery] -> [*]
word __dbq_resume
    let q:DbQuery in
        q.loops@ da_len for i in
            q.loops@ i da_get as DbqLoop let l:DbqLoop in
                # (one that had begun, but was on no row yet, has no place)
                l.place@ if 1 elif l.on@ l.walk@ 0 == and if l.way@ DbqWay.scan == l.way@ DbqWay.index == or else 0 end if q l __dbq_open end
            end
        end
    end
end

#__dbq_number_of [*, q:DbQuery, n:DbqNode | what:str] -> [* | k:int]
# What LIMIT or OFFSET says.
word __dbq_number_of
    let q:DbQuery n:DbqNode what:str in
        q n __dbq_v let v:SqValue in
            v SqAffinity.numeric q.t1@ _sq_apply
            v.kind@ SqKind.real == if v.v@ as float _sq_real_whole? if v.v! SqKind.int v.kind! else drop end end
            v.kind@ SqKind.int != if what "%s is not an integer" sprintf __dbq_fail end
            v.v@
        end
    end
end

#__dbq_begin [* | q:DbQuery] -> [*]
word __dbq_begin
    let q:DbQuery in
        q.offset@ if q q.offset@ "OFFSET" __dbq_number_of 0 max q.skip! end
        q.limit@ if q q.limit@ "LIMIT" __dbq_number_of -1 max q.take! end
        q.most@ if
            q.take@ 0 < q.take@ q.most@ > or if q.most@ 1 + q.take!  1 q.capped! end
        end
        q.sources@ da_len 0 == if
            # one row of no table
            q.where@ if q q.where@ __dbq_v __dbq_truth 1 == else 1 end if
                q.grouping@ if q __dbq_group else q __dbq_give end drop
            end
            q.grouping@ if DbqPhase.grouped else DbqPhase.sort end q.phase!
            ret
        end
        1 q.loading!
        DbqPhase.load q.phase!
    end
end

#__dbq_order_terms [* | q:DbQuery] -> [* | terms:ptr]
word __dbq_order_terms
    let q:DbQuery in
        q.arena@ q.orders@ DbqNode.count@ DbqTerm.size * arena_zalloc let terms in
            q.orders@ DbqNode.list@ 0 let n:DbqNode i in
                while n do
                    terms i DbqTerm.size * + as DbqTerm let t:DbqTerm in
                        q.width@ i + t.cell!  n.how@ __dbq_how t.how!  n.desc@ t.desc!
                        n.nulls@ if n.nulls@ 2 == else n.desc@ end t.last!
                    end
                    i 1 + i!  n.next@ n!
                end
            end
            terms
        end
    end
end

#__dbq_wanted [* | q:DbQuery] -> [* | n:int]
# How many rows of a sorted answer are needed, -1: all.
word __dbq_wanted let q:DbQuery in q.take@ 0 < if -1 else q.skip@ q.take@ + dup 0 < if drop -1 end end end end

#__dbq_cut_rows [* | q:DbQuery] -> [*]
# Only the first of the sorted rows are kept, in new room.
word __dbq_cut_rows
    65536 arena_new_heap let q:DbQuery new_ in
        q.rows@ q __dbq_wanted da_truncate drop
        0 q.used!
        q.rows@ da_len for i in
            q.rows@ q new_ q.rows@ i da_get as DbqRow __dbq_cells q.width@ q.orders@ DbqNode.count@ + __dbq_keep i swap da_set_at
        end
        q.store@ arena_free new_ q.store!
    end
end

#__dbq_output [*, q:DbQuery | row:DbqRow] -> [* | more:flag]
# A group's row of the answer.
word __dbq_output
    let q:DbQuery row:DbqRow in
        1 q.out!
        q.bare@ da_len for i in
            q.bare@ i da_get as DbqNode let n:DbqNode in
                row.bare@ if row.bare@ 8 + i __dbq_cell n __dbq_value! else n __dbq_null! end
            end
        end
        q.sums@ da_len for i in row q.sums@ i da_get as DbqNode __dbq_sum_done end
        q.having@ if q q.having@ __dbq_v __dbq_truth 1 != if 1 ret end end
        q __dbq_give
    end
end

#__dbq_run [*, q:DbQuery | until:int] -> [* | done:flag]
word __dbq_run
    0 let q:DbQuery until steps in
        begin
            q.phase@ match
                [DbqPhase.begin] => q __dbq_begin
                [DbqPhase.load] =>
                    while q.loading@ q.loops@ da_len < do
                        q.loops@ q.loading@ da_get as DbqLoop let l:DbqLoop in
                            l.way@ DbqWay.hash == l.way@ DbqWay.rows == or if
                                q l until __dbq_load not if 0 ret end
                            end
                        end
                        q.loading@ 1 + q.loading!
                    end
                    0 q.level!  q q.loops@ 0 da_get as DbqLoop __dbq_begin_loop
                    DbqPhase.scan q.phase!
                [DbqPhase.scan] =>
                    q __dbq_wanted dup 0 < q.orders@ 0 == or if drop 0x7fffffffffffffff else 2 * 4096 + end let full in
                        q.loops@ 0 da_get as DbqLoop DbqLoop.way@ DbqWay.scan == q.loops@ da_len 1 == and q.counting@ q.nearest@ or not and let table in
                            while table if q __dbq_step_table else q __dbq_step_loops end do
                                q.rows@ da_len full >= if DbqPhase.cut q.phase! break end
                                steps 64 + steps!
                                steps 63 band 0 == if until __dbq_late? if 0 ret end end
                            end
                        end
                    end
                    q.phase@ DbqPhase.scan == if
                        q.loops@ da_len for i in q q.loops@ i da_get as DbqLoop __dbq_walk_free end
                        q.in_order@ if q __dbq_group_end drop DbqPhase.sort
                        elif q.grouping@ if DbqPhase.grouped
                        else DbqPhase.sort end q.phase!
                    end
                [DbqPhase.cut] =>
                    q.sort@ 0 == if q.rows@ q __dbq_order_terms q.orders@ DbqNode.count@ __dbq_sort q.sort! end
                    q q.sort@ until __dbq_sort_step not if 0 ret end
                    q.sort@ __dbq_sort_free 0 q.sort!
                    q __dbq_cut_rows
                    DbqPhase.scan q.phase!
                [DbqPhase.grouped] =>
                    # in the order of their keys, as SQLite gives them
                    q.groups@ if
                        q.sort@ 0 == if
                            q.arena@ q.groups@ DbqNode.count@ DbqTerm.size * arena_zalloc let terms in
                                q.groups@ DbqNode.count@ for i in
                                    terms i DbqTerm.size * + as DbqTerm let t:DbqTerm in i t.cell! q.group_table@ DbqTable.how@ i 8 * + @ t.how! end
                                end
                                q.group_list@ terms q.groups@ DbqNode.count@ __dbq_sort q.sort!
                            end
                        end
                        q q.sort@ until __dbq_sort_step not if 0 ret end
                        q.sort@ __dbq_sort_free 0 q.sort!
                    elif q.group_list@ da_len 0 == if
                        # (no rows are a group too when there is no GROUP BY)
                        q 0 __dbq_group_new drop
                    end
                    DbqPhase.groups q.phase!
                [DbqPhase.groups] =>
                    begin
                        q.at@ q.group_list@ da_len >= if break end
                        q q.group_list@ q.at@ da_get as DbqRow __dbq_output not if break end
                        q.at@ 1 + q.at!
                        steps 1 + steps!
                        steps 63 band 0 == if until __dbq_late? if 0 ret end end
                    again
                    DbqPhase.sort q.phase!
                [DbqPhase.sort] =>
                    q.orders@ if
                        q.sort@ 0 == if q.rows@ q __dbq_order_terms q.orders@ DbqNode.count@ __dbq_sort q.sort! end
                        q q.sort@ until __dbq_sort_step not if 0 ret end
                        q.sort@ __dbq_sort_free 0 q.sort!
                        q __dbq_wanted let k in k 0 >= if q.rows@ q.rows@ da_len k min da_truncate drop end end
                        q.skip@ if
                            q.skip@ q.rows@ da_len min let k in
                                q.rows@ da_data dup k 8 * + q.rows@ da_len k - 8 * memmove
                                q.rows@ q.rows@ da_len k - da_truncate drop
                            end
                        end
                    end
                    q.capped@ if q.rows@ da_len q.most@ > if q.rows@ q.most@ da_truncate drop 1 q.cut_off! end end
                    DbqPhase.done q.phase!
                [_] => 1 ret
            end
        again
    end
end

#__dbq_let_go [* | q:DbQuery] -> [*]
word __dbq_let_go let q:DbQuery in q.held@ if 0 q.held! q.file@ DbvFile.db@ sq_release end end end

#dbq_step [*, q:DbQuery | until:int] -> [* | done:flag]
# Works on the answer until the time: 1 when all of it is there.
word dbq_step
    let q:DbQuery until in
        q.phase@ DbqPhase.done == if 1 ret end
        q.phase@ DbqPhase.cut <= if
            q.held@ not if q.file@ DbvFile.db@ sq_hold 1 q.held! end
            defer on-failure
                q.loops@ da_len for i in q.loops@ i da_get as DbqLoop let l:DbqLoop in q l __dbq_walk_free end end
                q __dbq_let_go
            end
            q.file@ DbvFile.db@ dbv_stamp q.stamp@ != if
                # another file than the one that was read so far
                q __dbq_prepare
                q.restarts@ 1 + q.restarts!
                q.restarts@ DBQ_PATIENCE >= if 1 q.hold! end
            end
            q __dbq_resume
            q until __dbq_run let done in
                q.phase@ DbqPhase.cut > if q __dbq_let_go
                elif q.hold@ not if q __dbq_pause q __dbq_let_go end
                done
            end
        else q until __dbq_run end
    end
end

# ---------------------------------------------------------------------------
#  The answer
# ---------------------------------------------------------------------------

#dbq_rows [* | q:DbQuery] -> [* | n:int]
# How many rows of the answer are there.
word dbq_rows DbQuery.rows@ da_len end

#dbq_value [*, q:DbQuery, row:int | col:int] -> [* | v:SqValue]
word dbq_value let q:DbQuery row col in q.rows@ row da_get as DbqRow __dbq_cells col __dbq_cell end end

#dbq_name [*, q:DbQuery | col:int] -> [* | name:str]
# What the column is called: by AS, the column's own name, or as it was
# written.
word dbq_name let q:DbQuery col in q.names@ col strlist_get end end

#dbq_taken [* | q:DbQuery] -> [*]
# Forgets the rows that are there; the next steps bring further ones.
word dbq_taken
    let q:DbQuery in
        q.phase@ DbqPhase.scan == q.phase@ DbqPhase.groups == or q.phase@ DbqPhase.done == or q.orders@ 0 == q.phase@ DbqPhase.done == or and if
            q.rows@ da_clear drop  q.store@ arena_reset drop
        end
    end
end

#dbq_rows_come? [* | q:DbQuery] -> [* | flag:flag]
# Whether the rows that are there now are the answer's first already (they
# are not before all is sorted).
word dbq_rows_come? let q:DbQuery in q.orders@ 0 == q.phase@ DbqPhase.done == or end end
