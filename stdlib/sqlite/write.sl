# sqlite/write - SQLite database files (version 3), written without SQLite's
# library; sqlite.sl reads them, and comes with this file
#
#   import sqlite/write.sl
#
#   "log.db" sq_create let db:Sqlite in          # the file, made when it is not there
#       defer db sq_close end
#       db "CREATE TABLE IF NOT EXISTS log(id INTEGER PRIMARY KEY, time INT, cpu REAL)" sq_define drop
#       db "log" sq-insert time:int cpu:float in realtime drop 0.5 end drop    # one row
#       db sq-transaction                                                # many as one
#           1000 for i in db "log" sq-insert time:int in i end drop end
#       end
#       db "log" 5 sq-update cpu:float in 0.5 end drop                   # the row 5
#       db "log" 7 sq_delete drop
#   end
#
# sq_open_write opens a file that is there.  Rows are written by values with
# the columns' names (sq-insert, sq-update) or by a list of values in the
# columns' order (sq_insert, sq_update).  The indexes follow.
#
# TRANSACTIONS.  What is between sq_begin and sq_commit, or in the block
# `db sq-transaction ... end`, is in the file as a whole or not at all,
# whatever happens: a throw, a kill, a power cut.  A write outside of one is
# a transaction of its own, and waits for the disk twice or more: put many
# in one.  Until the commit the changes are in memory.  Walks of the same
# Sqlite see them.  The change of a program that was stopped half way is
# undone by the next that opens the file for writing (or by SQLite).
#
# ERRORS ARE THROWN, as sqlite.sl's: SQ_CONSTRAINT when the table does not
# allow the row (NOT NULL, UNIQUE, a rowid that is there), SQ_LOCKED when
# another program has the file for longer than db.wait milliseconds.  A
# write that failed has changed nothing.
#
# LOCKS.  From sq_begin on no other program can write; they can read until
# the commit, which waits until they are done.
#
# What it does not do is refused (SQ_UNSUPPORTED) before anything is
# written: tables with triggers, CHECK, ON CONFLICT, computed columns,
# indexes on expressions or with a WHERE, collations of a program's own,
# virtual tables; files in WAL mode or with auto_vacuum.  A file never gets
# smaller: pages that are free are used again.  The file format is
# https://www.sqlite.org/fileformat2.html.
#
# REFERENCES are checked after `1 db.foreign_keys!`, as SQLite does it after
# PRAGMA foreign_keys=ON: each change by itself, those that are DEFERRABLE
# too.  ON DELETE CASCADE and its like are not done: a change that they would
# follow is refused.

import ../stdlib.sl
import ../core/linux.sl
import ../errno.sl
import ../except.sl
import ../fmt.sl
import ../str.sl
import ../strbuf.sl
import ../dyn_arr.sl
import ../arena.sl
import ../arr.sl
import ../blk.sl
import ../lang/enum.sl
import ../lang/on_failure.sl
import sqlite.sl
import ../lang/short_circuit.sl
import ../lang/is.sl

# A list of cells (or of what will be one): addresses and lengths.  It is in
# the writer's arena, as what it lists.
struct _SqPieces
    field arena ptr
    field count i64
    field room i64
    field items ptr
end

# One of the trees of a table: its own or an index's.
struct _SqTree
    field index SqIndex*        # 0: the table's own, by rowid
    field walk SqRows*
    field from ptr              # for each value of its records the table's column, or one of these
    field count i64             # so many
    field key SqValues*         # what is looked for
    field unique i64            # the first of the key's columns that only one row can have
end
const _SQ_FROM_ROWID -1
const _SQ_FROM_NULL -3          # (the INTEGER PRIMARY KEY: it is the rowid)

# A table that rows are written to.
struct _SqTarget
    field table SqTable*
    field trees ptr             # a da of _SqTrees, the table's own first
end

struct _SqWriter
    field db Sqlite*
    field open i64              # 1: in a transaction
    field changing i64          # 1: in the middle of a change
    field broken i64            # 1: one failed there: only sq_rollback helps; 2: a transaction in it was left
    field schema i64            # 1: the tables are others than before
    field unsynced i64          # 1: do not wait for the disk; 2: not for the journal's end
    field pages i64             # the file's before the transaction
    field head u8 104           # and its header
    field dirty ptr             # a da: the pages that are changed
    field arena ptr             # for one change
    field targets ptr           # a da
    field row SqValues*         # the row to write: texts in the file's encoding
    field old SqValues*         # the one before
    field named SqValues*       # sq-insert's
    field named_table SqTable*
    field counted SqTable*      # sqlite_sequence, once a table with AUTOINCREMENT was written to
    field value SqValue
    field other SqValue
    field text ptr              # a strbuf
    field rowid i64
    field old_rowid i64
    # (for foreign keys)
    field parents ptr           # a da: those with a walk
    field keys SqValues*
    field key_value SqValue
    field key_other SqValue
    field key_text ptr          # strbufs
    field key_text2 ptr
    field nonce i64
    # what is collected in db.run, to be written at once: so many bytes for
    # that place of the file
    field out_fd Fd
    field out_off i64
    field out_len i64
end

const _SQ_KEEP -1               # a value's kind: the column's default, or what is there

[* | db:Sqlite] -> [* | w:_SqWriter]
word __sq_writer
    let db:Sqlite in
        db.writer@ 0 == if db.path@ SQ_MISUSE "it was opened for reading only: sq_open_write or sq_create opens it for writing" str_copy _sq_fail end
        db.writer@ as _SqWriter
    end
end

# ---------------------------------------------------------------------------
#  Changing the disk
# ---------------------------------------------------------------------------

# All that is written goes through these six words: each gives 0 or an
# error's number.  (The tests put their own in the place of them.)

[*, fd:Fd, buf:ptr, n:int | off:int] -> [* | err:int]
word _sq_put
    let fd buf n off in
        while n 0 > do
            fd buf n off syscall.pwrite64 let k in
                k EINTR neg == if continue end
                k 0 < if k ret end
                k 0 == if EIO neg ret end
                k buf+!  k off+!  n k - n!
            end
        end
        0
    end
end

# Waits until the disk has it: its bytes, and how long it is (not its times,
# which nobody needs to read it; SQLite waits for no more either).
[* | fd:Fd] -> [* | err:int]
word _sq_sync syscall.fdatasync end

[*, fd:Fd | size:int] -> [* | err:int]
word _sq_cut syscall.ftruncate end

# An empty file, made anew.
[*, path:str | mode:int] -> [* | fd:int]
word _sq_make let path:str mode in path O_RDWR O_CREAT bor O_TRUNC bor O_CLOEXEC bor mode _sq_open_file end end

# Removes a file of a path that a 0 follows.
[* | path:str] -> [* | err:int]
word _sq_remove drop syscall.unlink end

# Waits until the disk knows which files the path's directory has.
[* | path:str] -> [*]
word _sq_sync_dir
    let path:str in
        path '/' last_index_of_byte let i in
            i 0 < if "." elif i 0 == if "/" else path.ptr i end O_RDONLY O_CLOEXEC bor 0 _sq_open_file let fd in
                fd 0 >= if fd syscall.fsync drop fd as Fd close ignore end
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Pages
# ---------------------------------------------------------------------------

# The page, to be changed: what is in the file is kept beside it.  When a
# walk is on it too, that gets to keep the page as it is, and this is a new
# one (the caller's use of p goes over to it).
[*, db:Sqlite | p:SqPage] -> [* | p:SqPage]
word _sq_dirty
    let db:Sqlite p:SqPage in
        p.dirty@ p.refs@ 1 == and if p ret end
        db.writer@ as _SqWriter let w:_SqWriter in
            p.before@ let before in
                p.dirty@ not if
                    p.number@ w.pages@ <= if
                        db _sq_room_take SqPage.size + p.data@ db.page_size@ memcpy drop before!
                    end
                    w.dirty@ p.number@ da_push w.dirty!
                end
                p.refs@ 1 > if
                    db p _sq_unchain  -1 db.kept+!
                    db p.number@ _sq_page_new let q:SqPage in
                        q.data@ p.data@ db.page_size@ memcpy 2drop
                        p.kind@ q.kind!  p.free@ q.free!  p.cells@ q.cells!  p.right@ q.right!  p.table@ p.data@ - q.data@ + q.table!
                        0 p.dirty!  0 p.before!  1 p.orphan!  -1 p.refs+!
                        p.aged@ if db p _sq_age_out end
                        q p!
                    end
                end
                before p.before!  1 p.dirty!
                p
            end
        end
    end
end

# Sets a number of the file's header.  (Its page is among the changed ones
# from sq_begin on, so it stays where it is, also under the writer's own walk.)
[*, db:Sqlite, off:int | int] -> [*]
word __sq_head_put
    let db:Sqlite off x in
        db 1 _sq_page let p:SqPage in p.data@ off + x be32!  db p _sq_page_drop end
        db.head.addr off + x be32!
    end
end

[*, db:Sqlite | p:SqPage] -> [* | p:SqPage]
word __sq_page_blank let db:Sqlite p:SqPage in p.data@ db.page_size@ memzero 0 p.kind! 0 p.free! p end end

# A page that nothing uses, or a new one at the file's end: empty, to be
# changed, used once.
[* | db:Sqlite] -> [* | p:SqPage]
word _sq_page_take
    let db:Sqlite in
        db.head.addr 32 + be32@ db.head.addr 36 + be32@ let trunk count in
            count if
                trunk 2 < if db "its list of free pages ends too early" str_copy _sq_damaged end
                db db trunk _sq_page _sq_dirty let t:SqPage in
                    t.data@ 4 + be32@ let n in
                        n db.usable@ 4 / 2 - > if db trunk "its list of free pages is too long" _sq_page_damaged end
                        db 36 count 1 - __sq_head_put
                        n 0 == if
                            # the page of the list itself
                            db 32 t.data@ be32@ __sq_head_put
                            db t __sq_page_blank ret
                        end
                        t.data@ 4 + n 1 - be32!
                        t.data@ 4 n * + 4 + be32@ let number in
                            db t _sq_page_drop
                            number 2 < number trunk == or if db trunk "its list of free pages has a page that cannot be free" _sq_page_damaged end
                            db db db number _sq_page _sq_dirty __sq_page_blank ret
                        end
                    end
                end
            end
        end
        db.pages@ 1 + let n in
            n 1 - db.page_size@ * _SQ_PENDING db.page_size@ / db.page_size@ * == if 1 n+! end
            n 0xfffffffe > if db.path@ SQ_FULL "it has as many pages as a file can have" str_copy _sq_fail end
            n db.pages!
            db n _sq_page_new let p:SqPage in
                1 p.dirty!
                db.writer@ as _SqWriter let w:_SqWriter in w.dirty@ n da_push w.dirty! end
                db p __sq_page_blank
            end
        end
    end
end

# Nothing uses the page any more: it goes on the list of free ones.
[*, db:Sqlite | p:SqPage] -> [*]
word _sq_page_give
    let db:Sqlite p:SqPage in
        db.head.addr 32 + be32@ db.head.addr 36 + be32@ let trunk count in
            db 36 count 1 + __sq_head_put
            count if
                db db trunk _sq_page _sq_dirty let t:SqPage in
                    t.data@ 4 + be32@ let n in
                        # (SQLite leaves the last six places empty)
                        n db.usable@ 4 / 8 - < if
                            t.data@ 4 n * + 8 + p.number@ be32!
                            t.data@ 4 + n 1 + be32!
                            db t _sq_page_drop
                            db p _sq_page_drop
                            ret
                        end
                    end
                    db t _sq_page_drop
                end
            end
            db db p _sq_dirty __sq_page_blank p!
            count if p.data@ trunk be32! end
            db 32 p.number@ __sq_head_put
            db p _sq_page_drop
        end
    end
end

# ---------------------------------------------------------------------------
#  Cells
# ---------------------------------------------------------------------------

# How many bytes of a record of total bytes are in the tree's page.
[*, usable:int, total:int | keyed:bool] -> [* | have:int]
word __sq_local
    let u total keyed in
        keyed if u 12 - 64 * 255 / 23 - else u 35 - end let most in
            total most <= if total ret end
            u 12 - 32 * 255 / 23 - let least in
                least total least - u 4 - % + dup most > if drop least end
            end
        end
    end
end

# How long the cell at a is, in a page of that kind.
[*, usable:int, kind:int | a:ptr] -> [* | bytes:int]
word __sq_cell_size
    let u kind a in
        a kind 8 < if 4 + end let p in
            kind 5 == if p _sq_varint nip a - ret end
            p _sq_varint p! let total in
                kind 13 == if p _sq_varint nip p! end
                u total kind 13 != __sq_local let have in
                    p a - have + have total < if 4 + end
                end
            end
        end
    end
end

# The same, as a page has it: four bytes at least.
[*, usable:int, kind:int | a:ptr] -> [* | bytes:int]
word __sq_cell_room __sq_cell_size 4 max end

# An empty list of cells.
[* | w:_SqWriter] -> [* | ps:_SqPieces]
word __sq_pieces
    let w:_SqWriter in
        w.arena@ _SqPieces.size arena_alloc as _SqPieces let ps:_SqPieces in
            w.arena@ ps.arena!  0 ps.count!  8 ps.room!
            w.arena@ 128 arena_alloc ps.items!
            ps
        end
    end
end

[*, ps:_SqPieces, a:ptr | n:int] -> [*]
word __sq_piece_add
    let ps:_SqPieces a n in
        ps.count@ ps.room@ == if
            ps.arena@ ps.room@ 64 * arena_alloc ps.items@ ps.room@ 16 * memcpy drop ps.items!
            ps.room@ 4 * ps.room!
        end
        ps.items@ ps.count@ 16 * + let e in e a ! e 8 + n ! end
        1 ps.count+!
    end
end

[*, ps:_SqPieces | i:int] -> [*, a:ptr | n:int]
word __sq_piece let ps:_SqPieces i in ps.items@ i 16 * + dup @ swap 8 + @ end end

# Where a tree's page has its header.
[* | p:SqPage] -> [* | h:ptr]
word __sq_top_of let p:SqPage in p.data@ p.number@ 1 == if 100 + end end end

# Where its cells begin: what is before, down to the table, is free.
[* | p:SqPage] -> [* | off:int]
word __sq_content __sq_top_of 5 + be16@ dup 0 == if drop 65536 end end

# How many bytes are free in a tree's page.
[*, db:Sqlite | p:SqPage] -> [* | bytes:int]
word __sq_room
    let db:Sqlite p:SqPage in
        p.free@ if p.free@ 1 - ret end
        p __sq_content p.table@ p.cells@ 2 * + p.data@ - - p __sq_top_of let room h in
            room 0 < p __sq_content db.usable@ > or if db p.number@ "its cells begin in the middle of its table" _sq_page_damaged end
            h 7 + u8@ room+!
            h 1 + be16@ let at in
                while at do
                    at 4 + db.usable@ > if db p.number@ "a gap is outside of it" _sq_page_damaged end
                    p.data@ at + 2 + be16@ room+!
                    p.data@ at + be16@ let after in
                        after after at 4 + < and if db p.number@ "its gaps are out of order" _sq_page_damaged end
                        after at!
                    end
                end
            end
            room db.usable@ > if db p.number@ "it has more gaps than room" _sq_page_damaged end
            room 1 + p.free!
            room
        end
    end
end

# Adds the page's cells to the list, with ins in the place of del cells from
# number at on.  The cells are a copy's, so the page can be written anew.
[*, w:_SqWriter, ps:_SqPieces, p:SqPage, at:int, del:int | ins:_SqPieces] -> [*]
word __sq_gather
    let w:_SqWriter ps:_SqPieces p:SqPage at del ins:_SqPieces in
        w.db@ let db:Sqlite in
            w.arena@ db.page_size@ 32 + arena_alloc p.data@ db.page_size@ 32 + memcpy drop let image in
                p.cells@ 1 + for i in
                    i at == if ins.count@ for j in ps ins j __sq_piece __sq_piece_add end end
                    i p.cells@ < i at < i at del + >= or and if
                        db p i _sq_cell let a in
                            db.usable@ p.kind@ a __sq_cell_room let n in
                                a n + p.data@ db.usable@ + u> if db p.number@ "a cell goes over its end" _sq_page_damaged end
                                ps image a p.data@ - + n __sq_piece_add
                            end
                        end
                    end
                end
            end
        end
    end
end

# Writes a tree's page from the cells from..to of the list; right is an
# inner page's last child.
[*, db:Sqlite, p:SqPage, kind:int, right:int, ps:_SqPieces, from:int | to:int] -> [*]
word __sq_page_build
    let db:Sqlite p:SqPage kind right ps:_SqPieces from to in
        p __sq_top_of db.usable@ let h at in
            h kind 8 < if 12 else 8 end + let table in
                kind p.kind!  to from - p.cells!  right p.right!  table p.table!
                to from - for i in
                    ps from i + __sq_piece let a n in
                        at n - at!
                        at table p.data@ - to from - 2 * + < if
                            db.path@ SQ_DAMAGED p.number@ "page %d: more cells than fit are put in it" sprintf _sq_fail
                        end
                        p.data@ at + a n memcpy 2drop
                        table i 2 * + at be16!
                    end
                end
                h kind u8!  h 1 + 0 be16!  h 3 + p.cells@ be16!  h 5 + at be16!  h 7 + 0 u8!
                kind 8 < if h 8 + right be32! end
                table p.cells@ 2 * + let free in
                    p.data@ at + free - let n in free n memzero  n 1 + p.free! end
                end
            end
        end
    end
end

# What is free in a page is before its cells, in gaps between them (four bytes
# and more: a list by their places, each with where the next is and how long
# it is) and in fragments of up to three bytes, of which only the sum is kept.

# n bytes at off, of a cell, are free now.
[*, db:Sqlite, p:SqPage, off:int | n:int] -> [*]
word __sq_gap_add
    let db:Sqlite p:SqPage off n in
        p.data@ p __sq_top_of off n + p __sq_content let d h end_ start in
            p.data@ off + n memzero
            0 h 1 + be16@ let prev at in
                while at and-if at off < end do at prev! d at + be16@ at! end
                at if at end_ < if db p.number@ "a gap is in a cell" _sq_page_damaged end end
                # one with the gap after it, and with what is between them
                at if end_ 3 + at >= if
                    h 7 + dup u8@ at end_ - - u8!
                    at d at + 2 + be16@ + end_!  d at + be16@ at!
                end end
                prev if
                    prev d prev + 2 + be16@ + let pend in
                        pend off > if db p.number@ "a gap is in a cell" _sq_page_damaged end
                        pend 3 + off >= if
                            h 7 + dup u8@ off pend - - u8!
                            d prev + at be16!  d prev + 2 + end_ prev - be16!
                            ret
                        end
                    end
                    d prev + off be16!
                elif off start <= if
                    # the first cell: the free part before them all is longer
                    h 1 + at be16!  h 5 + end_ be16!
                    ret
                else h 1 + off be16! end
                d off + at be16!  d off + 2 + end_ off - be16!
            end
        end
    end
end

# A gap for n bytes, or 0.  (Few are looked at: a page with many is put
# together when it has no other room.)
[*, p:SqPage | n:int] -> [* | off:int]
word __sq_gap_take
    let p:SqPage n in
        p.data@ p __sq_top_of let d h in
            0 h 1 + be16@ let prev at in
                12 for
                    at 0 == if 0 ret end
                    d at + 2 + be16@ n - let more in
                        more 4 >= if d at + 2 + more be16!  at more + ret end
                        more 0 >= if
                            h 7 + u8@ more + 57 > if 0 ret end
                            h 7 + dup u8@ more + u8!
                            prev if d prev + else h 1 + end d at + be16@ be16!
                            at ret
                        end
                    end
                    at prev!  d at + be16@ at!
                end
            end
            0
        end
    end
end

# Moves the cells together: what is free is in one piece.
[*, w:_SqWriter | p:SqPage] -> [*]
word __sq_close_up
    let w:_SqWriter p:SqPage in
        w.db@ p __sq_top_of let db:Sqlite h in
            p __sq_content db.usable@ p.cells@ let start at n in
                w.arena@ at arena_alloc let copy in
                    copy start + p.data@ start + at start - memcpy 2drop
                    n for i in
                        db p i _sq_cell p.data@ - let off in
                            off start < if db p.number@ "a cell is outside of it" _sq_page_damaged end
                            db.usable@ p.kind@ copy off + __sq_cell_room let k in
                                off k + db.usable@ > if db p.number@ "a cell goes over its end" _sq_page_damaged end
                                at k - at!
                                at start < if db p.number@ "two cells are in one place" _sq_page_damaged end
                                p.data@ at + copy off + k memcpy 2drop
                                p.table@ i 2 * + at be16!
                            end
                        end
                    end
                end
                p.data@ start + at start - memzero
                h 1 + 0 be16!  h 5 + at be16!  h 7 + 0 u8!
                p.data@ at + p.table@ n 2 * + - 1 + p.free!
            end
        end
    end
end

# Puts a cell in the page as number i: there is room for it.
[*, w:_SqWriter, p:SqPage, i:int, a:ptr | n:int] -> [*]
word __sq_put_in
    let w:_SqWriter p:SqPage i a n in
        p __sq_top_of p.table@ p.cells@ 2 * + let h end_ in
            # (its place in the table is before all cells)
            p __sq_content end_ p.data@ - - let before in
                h 1 + be16@ before 2 >= and if p n __sq_gap_take else 0 end let at in
                    at 0 == if
                        before n 2 + < if
                            w p __sq_close_up
                            p.free@ 1 - n 2 + < if w.db@ p.number@ "it has less room than it says" _sq_page_damaged end
                        end
                        p __sq_content n - at!
                        h 5 + at be16!
                    end
                    p.data@ at + a n memcpy 2drop
                    p.table@ i 2 * + let slot in
                        slot 2 + slot end_ slot - memmove
                        slot at be16!
                    end
                end
            end
            1 p.cells+!  p.free@ n 2 + - p.free!
            h 3 + p.cells@ be16!
        end
    end
end

# Takes cell i out of the page.
[*, db:Sqlite, p:SqPage | i:int] -> [*]
word __sq_take_out
    let db:Sqlite p:SqPage i in
        db p i _sq_cell db.usable@ p.kind@ 2 pick __sq_cell_room let a n in
            a n + p.data@ db.usable@ + u> a p.data@ p __sq_content + < or if db p.number@ "a cell goes over its end" _sq_page_damaged end
            db p a p.data@ - n __sq_gap_add
            p.table@ i 2 * + let slot in
                slot slot 2 + p.cells@ i - 1 - 2 * memmove
                p.table@ p.cells@ 1 - 2 * + 0 be16!
            end
            -1 p.cells+!  n 2 + p.free+!
            p __sq_top_of 3 + p.cells@ be16!
        end
    end
end

# ---------------------------------------------------------------------------
#  Changing a tree
# ---------------------------------------------------------------------------
#
# A change is: in the page at a level of the walk, cells (none, one or a few)
# are put in the place of others.  When they do not fit, or the page is
# nearly empty after it, its cells and those of up to two pages beside it
# are spread again over as many pages as they need, which is a change of the
# page above.  All leaves stay on one level: a tree grows and shrinks at its
# root, whose page number never changes.

# The walk's page of that level, to be changed.
[*, c:SqRows | level:int] -> [* | p:SqPage]
word __sq_own_page
    let c:SqRows d in
        c.db@ d c.page@[] as SqPage _sq_dirty let p:SqPage in d p c.page![] p end
    end
end

# Sets the page before cell i of an inner page (after the last: its last
# child).
[*, p:SqPage, i:int | n:int] -> [*]
word __sq_child_put
    let p:SqPage i n in
        i p.cells@ < if p.data@ p.table@ i 2 * + be16@ + n be32!
        else n p.right!  p __sq_top_of 8 + n be32! end
    end
end

# The root is full: what it has goes to a new page, its only child.
[*, w:_SqWriter | c:SqRows] -> [*]
word __sq_deepen
    let w:_SqWriter c:SqRows in
        w.db@ w __sq_pieces let db:Sqlite ps:_SqPieces in
            c.depth@ _SQ_DEEP 2 - > if db 0 c.page@[] SqPage.number@ "the tree is too deep" _sq_page_damaged end
            c 0 __sq_own_page db _sq_page_take let root:SqPage p:SqPage in
                w ps root 0 0 w __sq_pieces __sq_gather
                db p root.kind@ root.right@ ps 0 ps.count@ __sq_page_build
                db root root.kind@ 8 < if root.kind@ else root.kind@ 8 - end p.number@ ps 0 0 __sq_page_build
                1 p c.page![]  1 0 c.at@[] c.at![]  0 0 c.at![]
                1 c.depth!
            end
        end
    end
end

# A root with one child takes its place, when there is room (the first page
# of the file has less).
[*, w:_SqWriter | c:SqRows] -> [*]
word __sq_root_less
    let w:_SqWriter c:SqRows in
        w.db@ let db:Sqlite in
            begin
                0 c.page@[] as SqPage let root:SqPage in
                    root.cells@ root.kind@ 8 >= or if ret end
                    db root.right@ _sq_page let p:SqPage in
                        db p c.keyed@ _sq_tree_page
                        db p __sq_room root __sq_top_of root.data@ - < if db p _sq_page_drop ret end
                        w __sq_pieces let ps:_SqPieces in
                            w ps p 0 0 w __sq_pieces __sq_gather
                            db root p.kind@ p.right@ ps 0 ps.count@ __sq_page_build
                        end
                        db p _sq_page_give
                    end
                end
            again
        end
    end
end

# Whether the page of that level is the last of its tree's level.
[*, c:SqRows | level:int] -> [* | bool]
word __sq_last?
    let c:SqRows d in
        d for l in l c.at@[] l c.page@[] SqPage.cells@ < if 0 ret end end
        1
    end
end

# A row after the last of a full leaf: it gets a page of its own, so that
# pages filled in order are full.  Gives the change of the page above.
[*, w:_SqWriter, c:SqRows, level:int | ins:_SqPieces] -> [*, i:int, del:int | ins:_SqPieces]
word __sq_append
    let w:_SqWriter c:SqRows d ins:_SqPieces in
        w.db@ d c.page@[] as SqPage let db:Sqlite p:SqPage in
            db _sq_page_take let q:SqPage in
                db q 13 0 ins 0 1 __sq_page_build
                w __sq_pieces w.arena@ 16 arena_alloc let up:_SqPieces cell in
                    cell p.number@ be32!
                    # the greatest rowid of the page before
                    db p p.cells@ 1 - _sq_cell _sq_varint nip _sq_varint drop cell 4 + swap __sq_varint! cell - up cell rot __sq_piece_add
                    c d 1 - __sq_own_page let above:SqPage in
                        above above.cells@ q.number@ __sq_child_put
                        db q _sq_page_drop  db p _sq_page_drop  d 1 - c.depth!
                        above.cells@ 0 up
                    end
                end
            end
        end
    end
end

# Writes a number of 1 to 9 bytes; p' is after it.
[*, p:ptr | int] -> [* | p:ptr]
word __sq_varint!
    let p x in
        x 0 >= x 128 < and if p x u8! p 1 + ret end
        x 56 shr if
            p 8 + x u8!  x 8 shr x!
            8 for i in p 7 i - + x 127 band 128 bor u8!  x 7 shr x! end
            p 9 + ret
        end
        1 let n in
            while x n 7 * shr do 1 n+! end
            n for i in p n 1 - i - + x 127 band i if 128 bor end u8!  x 7 shr x! end
            p n +
        end
    end
end
wrapping

struct _SqSpread
    field pages SqPage* 8       # the pages, first those that are there
    field first i64 9           # the cells of each: from here
    field end i64 9             # to here
    field size i64 9
    field count i64
end

# Which cells go to which page: each is filled from the first on, then the
# last ones get some of those before (append: only when they have none).
# between: the cell between two pages goes to the page above.
[*, s:_SqSpread, ps:_SqPieces, cap:int, between:bool | append:bool] -> [* | fits:bool]
word __sq_spread_plan
    let s:_SqSpread ps:_SqPieces cap between append in
        0 0 0 let q size first in
            ps.count@ for j in
                ps j __sq_piece nip 2 + let n in
                    size n + cap > if
                        q 7 >= if 0 ret end
                        q first s.first![]  q j s.end![]  q size s.size![]
                        1 q+!
                        between if j 1 + first! 0 size! else j first! n size! end
                    else n size+! end
                end
            end
            q first s.first![]  q ps.count@ s.end![]  q size s.size![]
            q 1 + s.count!
            while q 0 > do
                q 1 - let l in
                    begin
                        l s.end@[] l s.first@[] - 2 < if break end
                        l s.end@[] 1 - let e in
                            ps e __sq_piece nip 2 + let loss in
                                between if ps e 1 + __sq_piece nip 2 + else loss end let gain in
                                    q s.size@[] gain + cap > if break end
                                    q s.size@[] if
                                        append q s.size@[] gain + l s.size@[] loss - > or if break end
                                    end
                                    l e s.end![]  l l s.size@[] loss - s.size![]
                                    q e between if 1 + end s.first![]  q q s.size@[] gain + s.size![]
                                end
                            end
                        end
                    again
                end
                -1 q+!
            end
        end
        1
    end
end

# The cells over n pages, one more or two when those would be more than nine
# tenths full (the next rows would make them overflow again at once), as
# equally as whole cells allow.  0: they do not fit like this.
[*, s:_SqSpread, ps:_SqPieces, n:int, cap:int | between:bool] -> [* | fits:bool]
word __sq_spread_evenly
    let s:_SqSpread ps:_SqPieces n cap between in
        0 let all in
            ps.count@ for j in ps j __sq_piece nip 2 + all+! end
            all 10 * cap 9 * 1 - + cap 9 * / let need in
                need n > if need n! end
                n 8 > ps.count@ n 3 * < or if 0 ret end
                0 0 0 0 let q size first done in
                    ps.count@ for j in
                        ps j __sq_piece nip 2 + let k in
                            q 1 + n < and-if done k 2 / + n * all q 1 + * > end size k + cap > or size 0 > and if
                                q first s.first![]  q j s.end![]  q size s.size![]
                                1 q+!  q n >= if 0 ret end
                                between if j 1 + first! 0 size! else j first! k size! end
                            else k size+! end
                            k done+!
                        end
                    end
                    q first s.first![]  q ps.count@ s.end![]  q size s.size![]
                    q 1 + s.count!
                    size 0 >
                end
            end
        end
    end
end

# Makes the change in the page of that level and spreads the cells over it
# and the pages beside it.  Gives the change of the page above.
[*, w:_SqWriter, c:SqRows, level:int, i:int, del:int | ins:_SqPieces] -> [*, i:int, del:int | ins:_SqPieces]
word __sq_spread
    let w:_SqWriter c:SqRows d i del ins:_SqPieces in
        w.db@ d c.page@[] as SqPage c d 1 - __sq_own_page let db:Sqlite p:SqPage above:SqPage in
            p.kind@ d 1 - c.at@[] above.cells@ 1 + 3 min let kind k n in
                # (rows after the last go on from its page alone)
                c d __sq_last? i p.cells@ == and ins.count@ 0 != and if 1 n! k else k 1 - above.cells@ 1 + n - min 0 max end
                w.arena@ _SqSpread.size arena_zalloc as _SqSpread
                w __sq_pieces w __sq_pieces w __sq_pieces
                c d __sq_last? i p.cells@ == and ins.count@ 0 != and
                kind 13 != 0 n
                let from s:_SqSpread ps:_SqPieces parts:_SqPieces none:_SqPieces append between right were in
                    # (the cells between them, copied: the page above is changed later)
                    n 1 - for j in
                        db above from j + _sq_cell let a in
                            db.usable@ kind is? [2 | 10] if 2 else 5 end a __sq_cell_size let m in
                                w.arena@ m 8 + arena_alloc a m memcpy drop let copy in parts copy m __sq_piece_add end
                            end
                        end
                    end
                    n for j in
                        from j + k == if p else
                            db c above from j + _sq_child _sq_page dup db swap c.keyed@ _sq_tree_page
                        end
                        db swap _sq_dirty let q:SqPage in
                            q.kind@ kind != if db q.number@ "the pages beside it are of another kind" _sq_page_damaged end
                            j q s.pages![]
                            from j + k == if w ps q i del ins __sq_gather else w ps q 0 0 none __sq_gather end
                            q.right@ right!
                            j n 1 - < between and if
                                parts j __sq_piece let a m in
                                    kind 8 < if a right be32!  ps a m __sq_piece_add
                                    else ps a 4 + m 4 - 4 max __sq_piece_add end
                                end
                            end
                        end
                    end
                    d 1 - c.depth!
                    ins.count@ 0 > append not and and-if s ps n db.usable@ kind 8 < if 12 else 8 end - between __sq_spread_evenly end
                    not if s ps db.usable@ kind 8 < if 12 else 8 end - between append __sq_spread_plan else 1 end not if
                        db above.number@ "its pages have more cells than there can be" _sq_page_damaged
                    end
                    s.count@ let m in
                        # fewer pages or more; in the order of their numbers
                        while n m < do n db _sq_page_take s.pages![]  1 n+! end
                        n for a in
                            a let b in
                                while b 0 > and-if b 1 - s.pages@[] SqPage.number@ b s.pages@[] SqPage.number@ > end do
                                    b s.pages@[] b 1 - s.pages@[] let x y in b y s.pages![]  b 1 - x s.pages![] end
                                    -1 b+!
                                end
                            end
                        end
                        w __sq_pieces let up:_SqPieces in
                                m for j in
                                    j s.pages@[] as SqPage j s.first@[] j s.end@[] let q:SqPage first end_ in
                                        j m 1 - < if
                                            # what stands between this page and the next
                                            w.arena@ 16 arena_alloc let cell_ in
                                                kind 13 == if
                                                    ps end_ 1 - __sq_piece drop _sq_varint nip _sq_varint drop
                                                    cell_ 4 + swap __sq_varint! cell_ -
                                                else
                                                    ps end_ __sq_piece drop let a in
                                                        kind 8 < if
                                                            a be32@ right let next last in
                                                                db q kind next ps first end_ __sq_page_build
                                                            end
                                                            db.usable@ kind a __sq_cell_size
                                                            a cell_!
                                                        else
                                                            db.usable@ kind a __sq_cell_size 4 + let size in
                                                                w.arena@ size arena_alloc cell_!
                                                                cell_ 4 + a size 4 - memcpy 2drop
                                                                size
                                                            end
                                                        end
                                                    end
                                                end
                                                let size in
                                                    cell_ q.number@ be32!
                                                    up cell_ size __sq_piece_add
                                                end
                                            end
                                            kind 8 >= if db q kind 0 ps first end_ __sq_page_build end
                                        else
                                            db q kind right ps first end_ __sq_page_build
                                            above from were + 1 - q.number@ __sq_child_put
                                        end
                                    end
                                end
                                n for j in
                                    j s.pages@[] as SqPage let q:SqPage in j m < if db q _sq_page_drop else db q _sq_page_give end end
                                end
                                from were 1 - up
                        end
                    end
                end
            end
        end
    end
end

# Puts the cells ins in the place of del cells from number i on, in the
# walk's page of that level.  The walk is on no row after it.
[*, w:_SqWriter, c:SqRows, level:int, i:int, del:int | ins:_SqPieces] -> [*]
word _sq_edit
    let w:_SqWriter c:SqRows d i del ins:_SqPieces in
        w.db@ let db:Sqlite in
            while c.depth@ d > do db c _sq_top _sq_page_drop -1 c.depth+! end
            begin
                c d __sq_own_page let p:SqPage in
                    db p __sq_room 0 0 let room out need in
                        del for j in db.usable@ p.kind@ db p i j + _sq_cell __sq_cell_room 2 + out+! end
                        ins.count@ for j in ins j __sq_piece nip 2 + need+! end
                        need room out + <= if
                            w p i del ins __sq_apply
                            need out >= if ret end
                            d 0 == if w c __sq_root_less ret end
                            # less than a third of it is used: its cells may go to others
                            room out + need - 3 * db.usable@ 2 * <= if ret end
                            w c d 0 0 w __sq_pieces __sq_spread
                        else
                            p.kind@ 13 == i p.cells@ == and ins.count@ 1 == and del 0 == and c d __sq_last? and let in_order in
                                d 0 == if w c __sq_deepen 1 d! end
                                in_order if w c d ins __sq_append else w c d i del ins __sq_spread end
                            end
                        end
                        ins! del! i!
                    end
                end
                -1 d+!
            again
        end
    end
end

# The change of a page that has room for it.
[*, w:_SqWriter, p:SqPage, i:int, del:int | ins:_SqPieces] -> [*]
word __sq_apply
    let w:_SqWriter p:SqPage i del ins:_SqPieces in
        w.db@ ins.count@ let db:Sqlite n in
            del n + 0 == if ret end
            # (that of many cells is as quick with the page written anew)
            del n + 8 < if
                0 let j in
                    while j del < j n < and do
                        db p i j + _sq_cell ins j __sq_piece let old a size in
                            db.usable@ p.kind@ old __sq_cell_room size != if break end
                            old a size memcpy 2drop
                        end
                        1 j+!
                    end
                    del j - for db p i j + __sq_take_out end
                    while j n < do w p i j + ins j __sq_piece __sq_put_in  1 j+! end
                end
                ret
            end
            w __sq_pieces let ps:_SqPieces in
                w ps p i del ins __sq_gather
                db p p.kind@ p.right@ ps 0 ps.count@ __sq_page_build
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Records
# ---------------------------------------------------------------------------

# How an integer is stored: the serial type.
[*, n:int | small:bool] -> [* | type:int]
word __sq_int_type
    let n small in
        small n 1 u<= and if n 8 + ret end
        n n 63 sar bxor let m in
            m 128 < if 1 ret end
            m 32768 < if 2 ret end
            m 8388608 < if 3 ret end
            m 2147483648 < if 4 ret end
            m 140737488355328 < if 5 else 6 end
        end
    end
end

[* | int] -> [* | n:int]
word __sq_varint_size
    let x in
        x 56 shr if 9 ret end
        1 let n in while x n 7 * shr do 1 n+! end n end
    end
end

# The record of a row in one of the table's trees, in the writer's arena.
[*, w:_SqWriter, t:_SqTree, row:SqValues | rowid:int] -> [*, rec:ptr | n:int]
word __sq_record
    let w:_SqWriter t:_SqTree row:SqValues rowid in
        w.arena@ t.count@ 24 * arena_alloc 0 1 w.value.addr as SqValue w.db@ let types body head v:SqValue db:Sqlite in
            t.walk@ SqRows.table@ let table:SqTable in
                t.count@ for i in
                    t.from@ i 8 * + @ let col in
                        col 0 >= if
                            row col v _sq_value_at
                            v.kind@ SqKind.real == if
                                table col sq_column_at SqColumn.affinity@ SqAffinity.real == if
                                    # a whole number is kept as an integer, to save room
                                    v.v@ as float _sq_real_whole? let n flag in
                                        flag n 140737488355328 + 281474976710656 u< and if SqKind.int v.kind! n v.v! end
                                    end
                                end
                            end
                        elif col _SQ_FROM_ROWID == if SqKind.int v.kind! rowid v.v!
                        else SqKind.null v.kind! end
                    end
                    v.kind@ match
                        [SqKind.null] => 0 0
                        [SqKind.int] => v.v@ db.format@ 4 >= __sq_int_type dup _sq_size_of
                        [SqKind.real] => 7 8
                        [SqKind.text] => v.n@ 2 * 13 + v.n@
                        [SqKind.blob] => v.n@ 2 * 12 + v.n@
                    end
                    let type size in
                        types i 24 * + let e in e type ! e 8 + v.v@ ! end
                        size body+!  type __sq_varint_size head+!
                    end
                end
            end
            head 127 > if 1 head+! end
            head body + 1000000000 > if db.path@ SQ_CONSTRAINT "a row is longer than 1000000000 bytes" str_copy _sq_fail end
            w.arena@ head body + 16 + arena_alloc let rec in
                rec head __sq_varint! rec head + let p q in
                    t.count@ for i in
                        types i 24 * + dup @ swap 8 + @ let type x in
                            p type __sq_varint! p!
                            type _sq_size_of let size in
                                type 12 >= if q x as ptr size memcpy 2drop
                                elif size if q x 8 size - 8 * shl be64! end
                                size q+!
                            end
                        end
                    end
                end
                rec head body +
            end
        end
    end
end

# A leaf's cell with the record; what does not fit is put on pages of its own.
[*, w:_SqWriter, keyed:bool, rowid:int, rec:ptr | n:int] -> [* | ps:_SqPieces]
word __sq_cell_make
    let w:_SqWriter keyed rowid rec n in
        w.db@ w __sq_pieces let db:Sqlite ps:_SqPieces in
            db.usable@ n keyed __sq_local let have in
                w.arena@ have 32 + arena_alloc let cell in
                    cell n __sq_varint!
                    keyed not if rowid __sq_varint! end
                    let p in
                        p rec have memcpy 2drop  have p+!
                        have n < if
                            0 as SqPage let last:SqPage in
                                while have n < do
                                    db _sq_page_take let q:SqPage in
                                        last if last.data@ q.number@ be32! db last _sq_page_drop else p q.number@ be32! end
                                        n have - db.usable@ 4 - min let k in
                                            q.data@ 4 + rec have + k memcpy 2drop
                                            k have+!
                                        end
                                        q last!
                                    end
                                end
                                db last _sq_page_drop
                            end
                            4 p+!
                        end
                        p 0 be32!
                        ps cell p cell - 4 max __sq_piece_add
                    end
                end
            end
            ps
        end
    end
end

# Frees the pages that have so many bytes of a record.
[*, db:Sqlite, first:int | bytes:int] -> [*]
word __sq_rest_give
    let db:Sqlite n left in
        while left 0 > do
            n 2 < if db n "a row ends too early" _sq_page_damaged end
            db n _sq_page let p:SqPage in
                p.data@ be32@ n!
                p.refs@ 1 > if db n "a row goes on on a page of a tree" _sq_page_damaged end
                db p _sq_page_give
            end
            left db.usable@ 4 - - left!
        end
    end
end

# ---------------------------------------------------------------------------
#  A table's trees
# ---------------------------------------------------------------------------

[*, db:Sqlite, name:str | what:str] -> [*]
word __sq_refuse
    let db:Sqlite name:str what:str in db.path@ SQ_UNSUPPORTED name what "the table %s %s: it is not written to" sprintf _sq_fail end
end
noreturn noinline

# What the table has that a writer would have to do and this one does not;
# "" for nothing.
[* | t:SqTable] -> [* | why:str]
word __sq_why_not
    let t:SqTable in
        t.root@ is? [0 | 1] if "is one of SQLite's own" ret end
        t.triggers@ if "has triggers" ret end
        t.checks@ if "has CHECK conditions" ret end
        t.conflicts@ if "has ON CONFLICT rules" ret end
        t sq_column_count for i in
            t i sq_column_at SqColumn.computed@ SqComputed.no != if "has computed columns" ret end
        end
        t sq_index_count for i in
            t i sq_index_at let ix:SqIndex in
                ix.problem@ nip if "has an index that is not understood" ret end
                ix.partial@ if "has an index with a WHERE" ret end
                ix.computed@ if "has an index on an expression" ret end
            end
        end
        t.keyed@ if t.key@ __sq_collations_known not if "has a key with a collation that is not known here" ret end end
        t sq_index_count for i in
            t i sq_index_at __sq_collations_known not if "has an index with a collation that is not known here" ret end
        end
        ""
    end
end

# An error when the table cannot be written to.
[*, db:Sqlite | t:SqTable] -> [*]
word __sq_writable
    let db:Sqlite t:SqTable in
        db t 0 as SqIndex _sq_readable
        t __sq_why_not let why:str in why.len if db t.name@ why __sq_refuse end end
    end
end

[* | ix:SqIndex] -> [* | bool]
word __sq_collations_known
    let ix:SqIndex in
        ix.keys@ da_len for i in ix i sq_key_at SqKey.collation@ SqCollation.other == if 0 ret end end
        1
    end
end

# ix: 0 for the table's own tree.
[*, w:_SqWriter, t:SqTable | ix:SqIndex] -> [* | tree:_SqTree]
word __sq_tree_new
    let w:_SqWriter t:SqTable ix:SqIndex in
        _SqTree.size halloc as _SqTree let tree:_SqTree in
            tree _SqTree.size memzero
            w.db@ t ix _sq_rows_make tree.walk!
            sq_values_new tree.key!
            ix if ix else t.key@ end tree.index!
            ix if ix.keys@ da_len else t.width@ end tree.count!
            tree.count@ 1 max 8 * halloc tree.from!
            ix if
                tree.count@ for i in
                    # (the INTEGER PRIMARY KEY is the rowid, which may be chosen later than the row is made)
                    tree.from@ i 8 * + ix i sq_key_at SqKey.column@ dup 0 >= over t.rowid@ == and if drop _SQ_FROM_ROWID end !
                end
                ix.unique@ if ix.count@ tree.unique! end
            else
                t sq_column_count for i in
                    t i sq_column_at SqColumn.slot@ let slot in
                        tree.from@ slot 8 * + i t.rowid@ == if _SQ_FROM_NULL else i end !
                    end
                end
                t.keyed@ if t.key@ SqIndex.count@ tree.unique! end
            end
            tree
        end
    end
end

[* | tg:_SqTarget] -> [*]
word __sq_target_free
    let tg:_SqTarget in
        tg.trees@ da_len for i in
            tg.trees@ i da_get as _SqTree let tree:_SqTree in
                tree.walk@ _sq_rows_end  tree.key@ sq_values_free  tree.from@ hfree  tree hfree
            end
        end
        tg.trees@ da_free  tg hfree
    end
end

[* | w:_SqWriter] -> [*]
word __sq_targets_drop
    let w:_SqWriter in
        w.targets@ da_len for i in w.targets@ i da_get as _SqTarget __sq_target_free end
        w.targets@ da_clear drop
        w.parents@ da_len for i in
            w.parents@ i da_get let f:SqForeign in f.walk@ as SqRows _sq_rows_end 0 f.walk! end
        end
        w.parents@ da_clear drop
    end
end

# The table's trees, made ready to be written to.
[*, w:_SqWriter | t:SqTable] -> [* | tg:_SqTarget]
word __sq_target
    let w:_SqWriter t:SqTable in
        w.targets@ da_len for i in
            w.targets@ i da_get as _SqTarget let tg:_SqTarget in tg.table@ t == if tg ret end end
        end
        t w.db@ Sqlite.schema@ != if w.db@ t __sq_writable end
        w.targets@ da_len 16 >= if w __sq_targets_drop end
        _SqTarget.size halloc as _SqTarget let tg:_SqTarget in
            t tg.table!
            4 da_new w t 0 as SqIndex __sq_tree_new da_push
            t sq_index_count for i in w t t i sq_index_at __sq_tree_new da_push end
            tg.trees!
            w.targets@ tg da_push w.targets!
            tg
        end
    end
end

[*, tg:_SqTarget | i:int] -> [* | tree:_SqTree]
word __sq_tree swap _SqTarget.trees@ swap da_get as _SqTree end

# Sets the tree's key to the row's; null: one of the columns that only one
# row can have is NULL, which any number of rows can have.
[*, w:_SqWriter, tree:_SqTree, row:SqValues | rowid:int] -> [* | null:bool]
word __sq_key_make
    let w:_SqWriter tree:_SqTree row:SqValues rowid in
        tree.key@ sq_values_clear
        0 w.value.addr as SqValue let null v:SqValue in
            tree.index@ let ix:SqIndex in
                ix.keys@ da_len for i in
                    ix i sq_key_at let k:SqKey in
                        tree.from@ i 8 * + @ 0 >= if row k.column@ v _sq_value_at else SqKind.int v.kind! rowid v.v! end
                        v.kind@ SqKind.null == i tree.unique@ < and if 1 null! end
                        w.db@ tree.key@ k v 1 _sq_key_add
                    end
                end
            end
            null
        end
    end
end

# Whether the entry after the walk's place (which can be a level up) has the
# tree's key.
[* | tree:_SqTree] -> [* | bool]
word __sq_at_key?
    let tree:_SqTree in
        tree.walk@ let c:SqRows in
            c.depth@ let leaf in
                defer leaf c.depth! end
                while c.depth@ c.at@[] c _sq_top SqPage.cells@ < not do
                    c.depth@ 0 == if 0 ret end
                    -1 c.depth+!
                end
                c _sq_here
                c tree.index@ tree.key@ _sq_key_order 0 ==
            end
        end
    end
end

# Finds the place in a leaf for the row's entry; 0 when another row has the
# values that only one can have.
[*, w:_SqWriter, tree:_SqTree, row:SqValues | rowid:int] -> [* | free:bool]
word __sq_entry_place
    let w:_SqWriter tree:_SqTree row:SqValues rowid in
        w tree row rowid __sq_key_make let null in
            tree.key@ let key:SqValues in
                key.count@ let all in
                    tree.unique@ null not and if
                        tree.unique@ key.count!
                        tree.walk@ key 0 _sq_go_key
                        tree __sq_at_key? let there in all key.count! there not end
                    else tree.walk@ key 0 _sq_go_key 1 end
                end
            end
        end
    end
end

# Puts the row's entry (of a table WITHOUT ROWID: the row) where the walk is.
[*, w:_SqWriter, tree:_SqTree, row:SqValues | rowid:int] -> [*]
word __sq_entry_add
    let w:_SqWriter tree:_SqTree row:SqValues rowid in
        tree.walk@ let c:SqRows in
            w c c.depth@ c.depth@ c.at@[] 0 w 1 rowid w tree row rowid __sq_record __sq_cell_make _sq_edit
        end
    end
end

# Takes the row's entry out of an index's tree.
[*, w:_SqWriter, tree:_SqTree, row:SqValues | rowid:int] -> [*]
word __sq_entry_take
    let w:_SqWriter tree:_SqTree row:SqValues rowid in
        w tree row rowid __sq_key_make drop
        w.db@ tree.walk@ tree.key@ let db:Sqlite c:SqRows key:SqValues in
            c key 0 _sq_seek_key and-if c _sq_here c tree.index@ key _sq_key_order 0 == end not if
                db tree.index@ SqIndex.name@ "the index %s has no entry for a row" sprintf _sq_damaged
            end
            c _sq_here
            c.have@ c.total@ < if db c.more@ c.total@ c.have@ - __sq_rest_give end
            c.depth@ let d in
                d c.at@[] let i in
                    c _sq_top SqPage.kind@ 8 < if
                        # the entry before it, a leaf's last one, comes in its place
                        db c _sq_top i _sq_cell be32@ let child in
                            c _sq_rightmost
                            c.depth@ c.at@[] 0 == if c "a leaf is empty" _sq_row_damaged end
                            c.depth@ c.depth@ c.at@[] 1 - c.at![]
                            c _sq_here
                            key sq_values_clear
                            c.db@ c tree.index@ key __sq_key_of_entry
                            db c _sq_top c.depth@ c.at@[] _sq_cell let a in
                                db.usable@ 10 a __sq_cell_size let n in
                                    w.arena@ n 4 + arena_alloc w __sq_pieces let cell ps:_SqPieces in
                                        cell child be32!  cell 4 + a n memcpy 2drop
                                        ps cell n 4 + __sq_piece_add
                                        w c d i 1 ps _sq_edit
                                    end
                                end
                            end
                        end
                        c key 0 _sq_go_key
                        c.depth@ d!  d c.at@[] i!
                        i c _sq_top SqPage.cells@ < and-if c _sq_here c tree.index@ key _sq_key_order 0 == end not if
                            c "an entry is not where its key belongs" _sq_row_damaged
                        end
                    end
                    w c d i 1 w __sq_pieces _sq_edit
                end
            end
        end
    end
end

# Adds the values of the entry that the walk is on to the key.
[*, db:Sqlite, c:SqRows, ix:SqIndex | key:SqValues] -> [*]
word __sq_key_of_entry
    let db:Sqlite c:SqRows ix:SqIndex key:SqValues in
        ix.keys@ da_len for i in
            c i _sq_field not if c "an index's entry has too few values" _sq_row_damaged end
            db key ix i sq_key_at c.value.addr as SqValue 1 _sq_key_add
        end
    end
end

# ---------------------------------------------------------------------------
#  Rows
# ---------------------------------------------------------------------------

[*, w:_SqWriter, t:SqTable, col:SqColumn | what:str] -> [*]
word __sq_not_allowed
    let w:_SqWriter t:SqTable col:SqColumn what:str in
        w.db@ Sqlite.path@ SQ_CONSTRAINT t.name@ col.name@ what "%s.%s %s" sprintf _sq_fail
    end
end
noreturn noinline

# The error for a second row with the values of an index's key.
[*, w:_SqWriter | tree:_SqTree] -> [*]
word __sq_twice
    let w:_SqWriter tree:_SqTree in
        tree.walk@ SqRows.table@ 32 strbuf_new let t:SqTable sb in
            defer sb strbuf_free end
            tree.unique@ for i in
                i if sb ", " strbuf_append drop end
                sb t.name@ strbuf_append "." strbuf_append tree.index@ i sq_key_at SqKey.name@ strbuf_append drop
            end
            w.db@ Sqlite.path@ SQ_CONSTRAINT sb strbuf_str "another row has the same %s (UNIQUE)" sprintf _sq_fail
        end
    end
end
noreturn noinline

# Adds a value to a row: a text (UTF-8) in the file's encoding.
[*, w:_SqWriter, to:SqValues | v:SqValue] -> [*]
word __sq_row_put
    let w:_SqWriter to:SqValues v:SqValue in
        v.kind@ SqKind.text == w.db@ Sqlite.encoding@ 1 != and if
            32 strbuf_new let sb in
                to SqKind.text sb v.v@ as ptr v.n@ w.db@ Sqlite.encoding@ 3 == _sq_utf8>utf16 strbuf_str _sq_add_bytes
                sb strbuf_free
            end
        else to v _sq_add_value end
    end
end

# Whether a STRICT table's column can have the value.
[*, col:SqColumn | v:SqValue] -> [* | bool]
word __sq_type_right?
    let col:SqColumn v:SqValue in
        v.kind@ SqKind.null == if 1 ret end
        col.type@ let s:str in
            s "ANY" streq_ci if 1 ret end
            s "TEXT" streq_ci if v.kind@ SqKind.text == ret end
            s "BLOB" streq_ci if v.kind@ SqKind.blob == ret end
            s "REAL" streq_ci if v.kind@ SqKind.real == ret end
            v.kind@ SqKind.int ==
        end
    end
end

# Makes w.row and w.rowid of the values: each as its column keeps it, the
# missing ones from w.old (old) or the columns' defaults.  Checks what a
# column does not allow.  A rowid that is still to be chosen: kind null in
# its place.
[*, w:_SqWriter, t:SqTable, vs:SqValues | old:bool] -> [*]
word __sq_row_fill
    let w:_SqWriter t:SqTable vs:SqValues old in
        w.row@ w.value.addr as SqValue let row:SqValues v:SqValue in
            row sq_values_clear
            vs.count@ t sq_column_count > if
                w.db@ Sqlite.path@ SQ_MISUSE vs.count@ t.name@ t sq_column_count "%d values, but the table %s has %d columns" sprintf _sq_fail
            end
            t sq_column_count for i in
                t i sq_column_at let col:SqColumn in
                    _SQ_KEEP as SqKind v.kind!
                    i vs.count@ < if vs i v _sq_value_at end
                    v.kind@ as int _SQ_KEEP == let kept in
                        kept old and if w.old@ i v _sq_value_at row v _sq_add_value continue end
                        kept if
                            col.has_default@ if
                                col.default_known@ not if
                                    w.db@ Sqlite.path@ SQ_UNSUPPORTED t.name@ col.name@ "the default of %s.%s is an expression: give the row a value" sprintf _sq_fail
                                end
                                v col.default.addr SqValue.size memcpy 2drop
                            else SqKind.null v.kind! end
                        end
                    end
                    i t.rowid@ == if
                        v SqAffinity.integer w.text@ strbuf_reset _sq_apply
                        v.kind@ SqKind.int == if v.v@ w.rowid!
                        elif v.kind@ SqKind.null != if w t col "is the rowid: an integer" __sq_not_allowed
                        elif old if w t col "is the rowid, and cannot be NULL" __sq_not_allowed end
                        row v _sq_add_value
                        continue
                    end
                    v.kind@ SqKind.real == if v.v@ fnan? if SqKind.null v.kind! end end
                    v col.affinity@ w.text@ strbuf_reset _sq_apply
                    v.kind@ SqKind.null == col.not_null@ t.keyed@ col.primary@ 0 != and or and if w t col "must have a value (NOT NULL)" __sq_not_allowed end
                    t.strict@ if
                        col v __sq_type_right? not if w t col "is of another type (STRICT)" __sq_not_allowed end
                    end
                    w row v __sq_row_put
                end
            end
        end
    end
end

# Adds the column of the row that the walk of the table is on to w.old.
[*, w:_SqWriter, c:SqRows | i:int] -> [*]
word __sq_column_old
    let w:_SqWriter c:SqRows i in
        c i _sq_get
        c.value.addr as SqValue let v:SqValue in
            c.raw@ if w.old@ v _sq_add_value else w w.old@ v __sq_row_put end
        end
    end
end

# Makes w.old of the row that the walk of the table is on.
[*, w:_SqWriter | c:SqRows] -> [*]
word __sq_row_old
    let w:_SqWriter c:SqRows in
        w.old@ sq_values_clear
        c.table@ sq_column_count for i in w c i __sq_column_old end
    end
end

# Begins a change; auto: in a transaction of its own.
[* | db:Sqlite] -> [* | auto:bool]
word __sq_enter
    let db:Sqlite in
        db __sq_writer let w:_SqWriter in
            w.broken@ if db.path@ SQ_MISUSE "a change before failed in the middle: the transaction can only be undone (sq_rollback)" str_copy _sq_fail end
            w.open@ not let auto in
                auto if db sq_begin end
                w.arena@ arena_reset drop
                auto
            end
        end
    end
end

# Ends a change that went well.
[*, db:Sqlite | auto:bool] -> [*]
word __sq_leave
    let db:Sqlite auto in
        db __sq_writer let w:_SqWriter in 0 w.changing! end
        auto if db sq_commit end
    end
end

# After an error: a change that had begun is undone with its transaction.
[*, db:Sqlite | auto:bool] -> [*]
word __sq_failed
    let db:Sqlite auto in
        db.writer@ as _SqWriter let w:_SqWriter in
            w.targets@ da_len for i in
                w.targets@ i da_get as _SqTarget let tg:_SqTarget in
                    tg.trees@ da_len for j in tg j __sq_tree _SqTree.walk@ _sq_leave end
                end
            end
            w.changing@ if 1 w.broken! end
            0 w.changing!
            auto w.open@ and if db sq_rollback end
        end
    end
end

# Whether the row's column i, the INTEGER PRIMARY KEY (-1: none), is not NULL.
[*, row:SqValues | i:int] -> [* | bool]
word __sq_rowid_given?
    let row:SqValues i in i 0 >= and-if row.items@ i SqValue.size * + as SqValue SqValue.kind@ SqKind.null != end end
end

# ---------------------------------------------------------------------------
#  Foreign keys (db.foreign_keys@ of 1)
# ---------------------------------------------------------------------------
#
# Looked at before a row is changed: one that names a row of another table
# needs that row, and one that others name stays.

# (what: with a %s for the other table's name)
[*, w:_SqWriter, t:SqTable, f:SqForeign | what:str] -> [*]
word __sq_foreign_wrong
    let w:_SqWriter t:SqTable f:SqForeign what:str in
        f.names@ @ f.names@ 8 + @ let col:str in
            f.table@ what sprintf let why:str in w.db@ Sqlite.path@ SQ_CONSTRAINT t.name@ col why "%s.%s %s" sprintf why str_free _sq_fail end
        end
    end
end
noreturn noinline

# Finds the other table, its columns and what its rows are found by.
[*, w:_SqWriter, t:SqTable | f:SqForeign] -> [*]
word __sq_foreign_known
    let w:_SqWriter t:SqTable f:SqForeign in
        f.parent@ if f.parent@ SqTable.stale@ not if ret end end
        w.db@ f.table@ _sq_named let p:SqTable in
            p 0 == if w t f "names a row of %s, and there is no such table (REFERENCES)" __sq_foreign_wrong end
            f.count@ let n in
                w.db@ Sqlite.arena@ n 24 * arena_zalloc let room in
                    room f.cols!  room n 8 * + f.to_cols!  room n 16 * + f.order!
                end
                n for i in
                    t f.names@ i 16 * + dup @ swap 8 + @ sq_column let col in
                        col 0 < if w t f "is not a column that it can name a row of %s by" __sq_foreign_wrong end
                        f.cols@ i 8 * + col !
                    end
                end
                0 as SqIndex 0 let ix:SqIndex found in
                    f.to_count@ 0 == if
                        p.rowid@ 0 >= p.keyed@ not and if n 1 == found! f.to_cols@ p.rowid@ !
                        else
                            p.keyed@ if p.key@ ix!
                            else p.uniques@ da_len for i in p.uniques@ i da_get let u:SqIndex in u.primary@ if u ix! end end end end
                            ix and-if ix.count@ n == end if
                                n for i in f.to_cols@ i 8 * + ix i sq_key_at SqKey.column@ ! f.order@ i 8 * + i ! end
                                1 found!
                            end
                        end
                    elif f.to_count@ n == if
                        n for i in
                            f.to_cols@ i 8 * + p f.to_names@ i 16 * + dup @ swap 8 + @ sq_column !
                        end
                        n 1 == f.to_cols@ @ p.rowid@ == and p.rowid@ 0 >= and p.keyed@ not and if 1 found!
                        else
                            p sq_index_count 1 + for i in
                                i p sq_index_count < if p i sq_index_at else p.key@ end let u:SqIndex in
                                    u and-if u.unique@ u p.key@ == or u.partial@ not and u.computed@ not and u.count@ n == and end if
                                        1 let same_ in
                                            n for k in
                                                u k sq_key_at let key:SqKey in
                                                    -1 let at_ in
                                                        n for j in f.to_cols@ j 8 * + @ key.column@ == if j at_! end end
                                                        at_ 0 < if 0 same_!
                                                        elif key.collation@ p key.column@ sq_column_at SqColumn.collation@ != if 0 same_!
                                                        else f.order@ k 8 * + at_ ! end
                                                    end
                                                end
                                            end
                                            same_ if u ix! 1 found! break end
                                        end
                                    end
                                end
                            end
                        end
                    end
                    found not if w t f "names a row of %s by columns that are not a key of it: a PRIMARY KEY or UNIQUE" __sq_foreign_wrong end
                    # (the key as the table finds its own: it has the order of the names)
                    ix p.key@ == if 0 as SqIndex ix! end
                    ix f.index!
                end
            end
            # (the walk was over the table as it was)
            f.walk@ if w.parents@ w.parents@ f da_find da_remove 2drop  f.walk@ as SqRows _sq_rows_end 0 f.walk! end
            p f.parent!
        end
    end
end

# Sets w.key_value to the row's value, a text as UTF-8.
[*, w:_SqWriter, t:SqTable, row:SqValues, rowid:int | col:int] -> [*]
word __sq_foreign_value
    let w:_SqWriter t:SqTable row:SqValues rowid col in
        w.key_value.addr as SqValue let v:SqValue in
            col t.rowid@ == t.keyed@ not and if SqKind.int v.kind! rowid v.v!
            else
                row col v _sq_value_at
                w.db@ v w.key_text@ _sq_as_utf8
            end
        end
    end
end

# Whether the row of the other table has this key.
[*, w:_SqWriter, f:SqForeign, row:SqValues, rowid:int | keys:SqValues] -> [* | bool]
word __sq_foreign_same?
    let w:_SqWriter f:SqForeign row:SqValues rowid keys:SqValues in
        f.parent@ let p:SqTable in
            f.count@ for i in
                f.order@ i 8 * + @ let k in
                    f.index@ 0 == f.count@ 1 == and if 0 k! end
                    p f.to_cols@ k 8 * + @ sq_column_at let c:SqColumn in
                        w p row rowid f.to_cols@ k 8 * + @ __sq_foreign_value
                        keys i w.key_other.addr as SqValue _sq_value_at
                        w.key_value.addr as SqValue w.key_other.addr as SqValue c.collation@ _sq_order if 0 ret end
                    end
                end
            end
        end
        1
    end
end

# Sets w.keys to the row's values in the columns, in the order of the other
# table's key; 0 when one is NULL, which names no row.
[*, w:_SqWriter, t:SqTable, row:SqValues, rowid:int, cols:ptr | f:SqForeign] -> [* | there:bool]
word __sq_foreign_keys_of
    let w:_SqWriter t:SqTable row:SqValues rowid cols f:SqForeign in
        w.keys@ sq_values_clear
        f.count@ for i in
            f.order@ i 8 * + @ let k in
                w t row rowid cols k 8 * + @ __sq_foreign_value
                w.key_value.addr as SqValue let v:SqValue in
                    v f.parent@ f.to_cols@ k 8 * + @ sq_column_at SqColumn.affinity@ w.key_text2@ strbuf_reset _sq_apply
                    v.kind@ SqKind.null == if 0 ret end
                    w.keys@ v _sq_add_value
                end
            end
        end
        1
    end
end

# Whether one of w.row's columns is NULL: it names no row then.
[*, w:_SqWriter, t:SqTable | f:SqForeign] -> [* | bool]
word __sq_foreign_nulls?
    let w:_SqWriter t:SqTable f:SqForeign in
        f.count@ for i in
            t f.names@ i 16 * + dup @ swap 8 + @ sq_column let col in
                col 0 >= col t.rowid@ != and if
                    w.row@ col w.key_value.addr as SqValue _sq_value_at
                    w.key_value.kind@ SqKind.null == if 1 ret end
                end
            end
        end
        0
    end
end

# Whether the other table has a row with the key w.keys.
[*, w:_SqWriter | f:SqForeign] -> [* | bool]
word __sq_parent_there?
    let w:_SqWriter f:SqForeign in
        f.walk@ 0 == if w.db@ f.parent@ f.index@ _sq_rows_make f.walk!  w.parents@ f da_push w.parents! end
        f.walk@ as SqRows let c:SqRows in
            # (its pages are not kept: the next change may be of the same table)
            defer c _sq_leave end
            c.keyed@ if c sq_rewind w.keys@ sq_only sq_next
            else
                w.keys@ 0 w.key_value.addr as SqValue _sq_value_at
                w.key_value.kind@ SqKind.int == and-if c w.key_value.v@ sq_find end
            end
        end
    end
end

# Whether w.row, of a table whose rows name others of it, names itself.  (To
# the byte, whatever the key's collation: as SQLite looks at it.)
[*, w:_SqWriter, t:SqTable | f:SqForeign] -> [* | bool]
word __sq_names_itself?
    let w:_SqWriter t:SqTable f:SqForeign in
        f.index@ 0 == t.keyed@ not and if w f w.row@ w.rowid@ w.keys@ __sq_foreign_same? ret end
        f.count@ for i in
            w.row@ f.cols@ i 8 * + @ w.key_value.addr as SqValue _sq_value_at
            w.row@ f.to_cols@ i 8 * + @ w.key_other.addr as SqValue _sq_value_at
            w.key_value.addr as SqValue w.key_other.addr as SqValue SqCollation.binary _sq_order if 0 ret end
        end
        1
    end
end

# Whether the key's column i is compared as numbers are: one of the two is.
[*, of:SqTable, f:SqForeign | i:int] -> [* | bool]
word __sq_by_number?
    let of:SqTable f:SqForeign i in
        of f.cols@ i 8 * + @ sq_column_at SqColumn.affinity@ SqAffinity.numeric >=
        f.parent@ f.to_cols@ i 8 * + @ sq_column_at SqColumn.affinity@ SqAffinity.numeric >= or
    end
end

# Whether the row that the walk is on names this row of the other table.
[*, w:_SqWriter, c:SqRows, f:SqForeign, row:SqValues | rowid:int] -> [* | bool]
word __sq_child_of?
    let w:_SqWriter c:SqRows f:SqForeign row:SqValues rowid in
        f.parent@ w.key_value.addr as SqValue w.key_other.addr as SqValue let p:SqTable x:SqValue v:SqValue in
            f.count@ for i in
                c f.cols@ i 8 * + @ v _sq_get_to
                w p row rowid f.to_cols@ i 8 * + @ __sq_foreign_value
                v.kind@ SqKind.null == x.kind@ SqKind.null == or if 0 ret end
                c.table@ f i __sq_by_number? if
                    v SqAffinity.numeric w.key_text2@ _sq_apply  x SqAffinity.numeric w.key_text2@ _sq_apply
                end
                v x p f.to_cols@ i 8 * + @ sq_column_at SqColumn.collation@ _sq_order if 0 ret end
            end
        end
        1
    end
end

# Whether a row of the table names w.old, and not w.row, which comes in its
# place (changes).  A row that names itself does not count.
[*, w:_SqWriter, of:SqTable, f:SqForeign | changes:bool] -> [* | bool]
word __sq_child_there?
    let w:_SqWriter of:SqTable f:SqForeign changes in
        f.parent@ f.cols@ @ f.to_cols@ @ 0 as SqIndex let p:SqTable col to ix:SqIndex in
            w p w.old@ w.old_rowid@ to __sq_foreign_value
            w.key_value.kind@ SqKind.null == if 0 ret end
            # an index that begins with the first of the columns, and compares as the two are
            of col sq_column_at SqColumn.affinity@ SqAffinity.numeric >= let number in
                number of f 0 __sq_by_number? not or if
                    of sq_index_count for i in
                        of i sq_index_at let u:SqIndex in
                            u 0 sq_key_at let key:SqKey in
                                u.partial@ u.computed@ or not key.column@ col == and key.collation@ p to sq_column_at SqColumn.collation@ == and if u ix! end
                            end
                        end
                    end
                end
                w.db@ of ix _sq_rows_make let c:SqRows in
                    defer c _sq_rows_end end
                    ix if
                        number if w.key_value.addr as SqValue SqAffinity.numeric w.key_text2@ _sq_apply end
                        w.keys@ sq_values_clear  w.keys@ w.key_value.addr as SqValue _sq_add_value
                        c w.keys@ sq_only drop
                    end
                    while c sq_next do
                        w c f w.old@ w.old_rowid@ __sq_child_of? if
                            changes if w c f w.row@ w.rowid@ __sq_child_of? not else 1 end if
                                of p == if w c __sq_is_old? not else 1 end if 1 ret end
                            end
                        end
                    end
                end
            end
        end
        0
    end
end

# Whether the row that the walk is on is w.old.
[*, w:_SqWriter | c:SqRows] -> [* | bool]
word __sq_is_old?
    let w:_SqWriter c:SqRows in
        c.table@ let t:SqTable in
            t.keyed@ not if c sq_rowid w.old_rowid@ == ret end
            t.key@ SqIndex.count@ for i in
                t.key@ i sq_key_at SqKey.column@ let col in
                    c col w.key_other.addr as SqValue _sq_get_to
                    w t w.old@ 0 col __sq_foreign_value
                    w.key_value.addr as SqValue w.key_other.addr as SqValue SqCollation.binary _sq_order if 0 ret end
                end
            end
        end
        1
    end
end

# Whether the values of an update have one for the column.
[*, vs:SqValues | col:int] -> [* | bool]
word __sq_column_given?
    let vs:SqValues col in col vs.count@ u< and-if vs.items@ col SqValue.size * + as SqValue SqValue.kind@ as int _SQ_KEEP != end end
end

# An error when w.row names a row that is not there.  vs: it is to be in the
# place of w.old, and has these values new; 0: it is a new row.
[*, w:_SqWriter, t:SqTable | vs:SqValues] -> [*]
word __sq_parents_there
    let w:_SqWriter t:SqTable vs:SqValues in
        t.foreigns@ let f:SqForeign in
            while f do
                f.table@ t.name@ streq_ci let own in
                    # (what it named before is not looked at again, unless that can be itself)
                    vs 0 == own or let look in
                        look not if
                            f.count@ for i in vs t f.names@ i 16 * + dup @ swap 8 + @ sq_column __sq_column_given? if 1 look! break end end
                        end
                        look and-if w t f __sq_foreign_nulls? not end if
                            w t f __sq_foreign_known
                            w t w.row@ w.rowid@ f.cols@ f __sq_foreign_keys_of if
                                own and-if w t f __sq_names_itself? end not if
                                    w f __sq_parent_there?
                                    # (the row itself has another key now)
                                    own vs 0 != and if and-if w f w.old@ w.old_rowid@ w.keys@ __sq_foreign_same? not end end
                                    not if w t f "names a row that %s does not have (REFERENCES)" __sq_foreign_wrong end
                                end
                            end
                        end
                    end
                end
                f.next@ f!
            end
        end
    end
end

# An error when it is not known whether rows of the one table name rows of the
# other.
[*, w:_SqWriter, of:SqTable | t:SqTable] -> [*]
word __sq_foreign_clear
    let w:_SqWriter of:SqTable t:SqTable in
        of.problem@ nip 0 == of.form@ SqForm.table != or if ret end
        of.sql@ "references" contains_ci? if
            w.db@ Sqlite.path@ SQ_UNSUPPORTED of.problem@ t.name@ of.name@ "%s may name rows of %s, and its statement is not understood: %s" sprintf _sq_fail
        end
    end
end

# An error when a row names w.old, which is to go; changes: w.row comes in its
# place, which may have the same key.
[*, w:_SqWriter, t:SqTable | changes:bool] -> [*]
word __sq_children_none
    let w:_SqWriter t:SqTable changes in
        w.db@ Sqlite.tables@ let tables in
            tables da_len for i in
                tables i da_get let of:SqTable in
                    w of t __sq_foreign_clear
                    of.foreigns@ let f:SqForeign in
                        while f do
                            f.table@ t.name@ streq_ci if
                                w of f __sq_foreign_known
                                w of f changes __sq_child_there? if
                                    changes if f.on_update@ else f.on_delete@ end let does:str in
                                        does.len if
                                            w.db@ Sqlite.path@ SQ_UNSUPPORTED of.name@ t.name@ changes if "UPDATE" else "DELETE" end does
                                            "rows of %s name this one of %s, with ON %s %s: that is not done here" sprintf _sq_fail
                                        end
                                        w of f "names this row of %s (REFERENCES)" __sq_foreign_wrong
                                    end
                                end
                            end
                            f.next@ f!
                        end
                    end
                end
            end
        end
    end
end

[*, w:_SqWriter, t:SqTable | vs:SqValues] -> [* | rowid:int]
word __sq_insert
    0 0 let w:_SqWriter t:SqTable vs:SqValues at_ seq in
        t.auto@ if w t __sq_counted seq! at_! end
        w t __sq_target w.db@ let tg:_SqTarget db:Sqlite in
            0 w.rowid!  w t vs 0 __sq_row_fill
            w.row@ tg 0 __sq_tree let row:SqValues own:_SqTree in
                own.walk@ let c:SqRows in
                    # where the row and its entries go: nothing is changed yet
                    1 db.writes+!
                    t.keyed@ if
                        w own row 0 __sq_entry_place not if w own __sq_twice end
                    elif row t.rowid@ __sq_rowid_given? if
                        c w.rowid@ _sq_go_rowid
                        c.depth@ c.at@[] c _sq_top SqPage.cells@ < if
                            c _sq_here c.rowid@ w.rowid@ == if w t t t.rowid@ sq_column_at "has that value in another row (PRIMARY KEY)" __sq_not_allowed end
                        end
                    else
                        # after the last
                        c _sq_start
                        c.depth@ c _sq_top SqPage.cells@ c.at![]
                        c _sq_top SqPage.kind@ 8 < if c _sq_rightmost end
                        1 w.rowid!
                        c.depth@ c.at@[] 0 > if
                            db c _sq_top c.depth@ c.at@[] 1 - _sq_cell _sq_varint nip _sq_varint drop let last in
                                last 0x7fffffffffffffff == if db.path@ SQ_FULL t.name@ "the table %s has a row with the last rowid there is" sprintf _sq_fail end
                                last 1 + w.rowid!
                            end
                        end
                        # (AUTOINCREMENT: none that a row had before)
                        t.auto@ seq w.rowid@ >= and if
                            seq 0x7fffffffffffffff == if db.path@ SQ_FULL t.name@ "the table %s had a row with the last rowid there is" sprintf _sq_fail end
                            seq 1 + w.rowid!
                        end
                    end
                    tg.trees@ da_len for i in
                        i if w tg i __sq_tree row w.rowid@ __sq_entry_place not if w tg i __sq_tree __sq_twice end end
                    end
                    db.foreign_keys@ if w t 0 as SqValues __sq_parents_there end
                    1 w.changing!
                    t.keyed@ if w own row 0 __sq_entry_add
                    else w c c.depth@ c.depth@ c.at@[] 0 w 0 w.rowid@ w own row w.rowid@ __sq_record __sq_cell_make _sq_edit end
                    tg.trees@ da_len for i in
                        i if w tg i __sq_tree row w.rowid@ __sq_entry_add end
                    end
                    tg __sq_target_leave
                end
            end
            w.rowid@ let rowid in
                t.auto@ if w t at_ seq rowid max __sq_count_to end
                rowid
            end
        end
    end
end

# The writer's own walk of sqlite_sequence, which has the table's row.
[*, w:_SqWriter | t:SqTable] -> [* | c:SqRows]
word __sq_counted_in
    let w:_SqWriter t:SqTable in
        w.counted@ let of:SqTable in
            of if of.stale@ else 1 end if
                w.db@ let db:Sqlite in
                    db "sqlite_sequence" _sq_named of!
                    of if of.keyed@ of sq_column_count 2 != or else 1 end if
                        db.path@ SQ_DAMAGED t.name@ "the table %s has AUTOINCREMENT, but there is no table sqlite_sequence as it needs" sprintf _sq_fail
                    end
                end
                of w.counted!
            end
            w of __sq_target 0 __sq_tree _SqTree.walk@
        end
    end
end

# What sqlite_sequence says of a table with AUTOINCREMENT: its row there, 0:
# none yet; and the greatest rowid that the table had.  The walk stays there.
[*, w:_SqWriter | t:SqTable] -> [*, at:int | seq:int]
word __sq_counted
    let w:_SqWriter t:SqTable in
        w t __sq_counted_in let c:SqRows in
            t.counted@ if
                c t.counted@ _sq_go_rowid
                c.depth@ c.at@[] c _sq_top SqPage.cells@ < if
                    c _sq_here 1 c.state!
                    c.rowid@ t.counted@ == and-if c 0 sq_text t.name@ streq end if t.counted@ c 1 sq_int ret end
                end
            end
            c _sq_leave
            w.db@ w.counted@ 0 as SqIndex _sq_rows_make let all:SqRows in
                defer all _sq_rows_end end
                while all sq_next do
                    all 0 sq_text t.name@ streq if all.rowid@ t.counted! all.rowid@ all 1 sq_int ret end
                end
            end
        end
    end
    0 0
end

# Writes it there: over the number that is there, when it is as long.
[*, w:_SqWriter, t:SqTable, at:int | seq:int] -> [*]
word __sq_count_to
    let w:_SqWriter t:SqTable at_ seq in
        w t __sq_counted_in let on:SqRows in
            on.depth@ 0 >= if
                on 1 _sq_field on.have@ on.total@ == and if
                    on.types@ 8 + @ on.places@ 8 + @ let type place in
                        on.value.kind@ SqKind.int == on.value.v@ seq == and if on _sq_leave ret end
                        type is? [1..6] seq w.db@ Sqlite.format@ 4 >= __sq_int_type type == and if
                            on.rec@ place + on _sq_top SqPage.data@ - let off in
                                on on.depth@ __sq_own_page SqPage.data@ off + type _sq_size_of let to size in
                                    size for i in to i + seq size 1 - i - 8 * shr 255 band u8! end
                                end
                            end
                            on _sq_leave ret
                        end
                    end
                end
                on _sq_leave
            end
        end
        sq_values_new let vs:SqValues in
            defer vs sq_values_free end
            vs t.name@ sq_add_text  vs seq sq_add_int
            at_ if w w.counted@ at_ 0 as SqValues vs __sq_update drop else w w.counted@ vs __sq_insert t.counted! end
        end
    end
end

[* | tg:_SqTarget] -> [*]
word __sq_target_leave
    let tg:_SqTarget in tg.trees@ da_len for i in tg i __sq_tree _SqTree.walk@ _sq_leave end end
end

# Puts the walk of the table on a row: by its rowid, or by its key (of a
# table WITHOUT ROWID).
[*, w:_SqWriter, tg:_SqTarget, rowid:int | key:SqValues] -> [* | there:bool]
word __sq_place
    let w:_SqWriter tg:_SqTarget rowid key:SqValues in
        w.db@ tg 0 __sq_tree tg.table@ let db:Sqlite own:_SqTree t:SqTable in
            own.walk@ let c:SqRows in
                1 db.writes+!
                t.keyed@ not if
                    key if db.path@ SQ_MISUSE t.name@ "the rows of the table %s have rowids: sq_update and sq_delete are its words" sprintf _sq_fail end
                    c rowid _sq_go_rowid
                    c.depth@ c.at@[] c _sq_top SqPage.cells@ < and-if c _sq_here c.rowid@ rowid == end
                else
                    key 0 == if db.path@ SQ_MISUSE t.name@ "%s is a table WITHOUT ROWID: sq_update_key and sq_delete_key are its words" sprintf _sq_fail end
                    key.count@ t.key@ SqIndex.count@ != if
                        db.path@ SQ_MISUSE key.count@ t.name@ t.key@ SqIndex.count@ "a key of %d values, but the table %s has one of %d" sprintf _sq_fail
                    end
                    db t t.key@ key _sq_key let k:SqValues in
                        defer db k _sq_key_give end
                        c k 0 _sq_seek_key and-if c _sq_here c t.key@ k _sq_key_order 0 == end
                    end
                end
                let there in there if 1 c.state! end there end
            end
        end
    end
end

# Takes the row w.old, which the walk of the table is on, out of its tree.
[*, w:_SqWriter | tg:_SqTarget] -> [*]
word __sq_row_take
    let w:_SqWriter tg:_SqTarget in
        w.db@ tg 0 __sq_tree let db:Sqlite own:_SqTree in
            own.walk@ let c:SqRows in
                tg.table@ SqTable.keyed@ if w own w.old@ 0 __sq_entry_take
                else
                    # (looked at anew: its values may be put together since)
                    c _sq_here
                    c.have@ c.total@ < if db c.more@ c.total@ c.have@ - __sq_rest_give end
                    w c c.depth@ c.depth@ c.at@[] 1 w __sq_pieces _sq_edit
                end
            end
        end
    end
end

[*, w:_SqWriter, t:SqTable, rowid:int | key:SqValues] -> [* | there:bool]
word __sq_delete
    let w:_SqWriter t:SqTable rowid key:SqValues in
        w t __sq_target let tg:_SqTarget in
            w tg rowid key __sq_place not if tg __sq_target_leave 0 ret end
            w.db@ Sqlite.foreign_keys@ let checks in
                tg.trees@ da_len 1 > t.keyed@ or checks or if w tg 0 __sq_tree _SqTree.walk@ __sq_row_old end
                checks if rowid w.old_rowid! w t 0 __sq_children_none end
            end
            1 w.changing!
            w tg __sq_row_take
            tg.trees@ da_len for i in i if w tg i __sq_tree w.old@ rowid __sq_entry_take end end
            tg __sq_target_leave
            1
        end
    end
end

# Whether two rows have the same entry in an index, to the byte (rowids
# aside).
[*, w:_SqWriter, a:SqValues, b:SqValues | tree:_SqTree] -> [* | bool]
word __sq_same_values?
    let w:_SqWriter a:SqValues b:SqValues tree:_SqTree in
        w.value.addr as SqValue w.other.addr as SqValue let x:SqValue y:SqValue in
            tree.count@ for i in
                tree.from@ i 8 * + @ let col in
                    col 0 >= if
                        a col x _sq_value_at  b col y _sq_value_at
                        x.kind@ y.kind@ != if 0 ret end
                        x.kind@ SqKind.text >= if x.v@ as ptr x.n@ y.v@ as ptr y.n@ streq
                        else x.v@ y.v@ == x.kind@ SqKind.null == or end
                        not if 0 ret end
                    end
                end
            end
        end
        1
    end
end

[*, w:_SqWriter, t:SqTable, rowid:int, key:SqValues | vs:SqValues] -> [* | there:bool]
word __sq_update
    let w:_SqWriter t:SqTable rowid key:SqValues vs:SqValues in
        w t __sq_target w.db@ let tg:_SqTarget db:Sqlite in
            w tg rowid key __sq_place not if tg __sq_target_leave 0 ret end
            tg 0 __sq_tree let own:_SqTree in
                own.walk@ let c:SqRows in
                    w c __sq_row_old
                    rowid w.rowid!  w t vs 1 __sq_row_fill
                    w.row@ w.old@ w.rowid@ let row:SqValues old:SqValues new in
                        # is it allowed?
                        t.keyed@ not new rowid != and if
                            c new _sq_go_rowid
                            c.depth@ c.at@[] c _sq_top SqPage.cells@ < if
                                c _sq_here c.rowid@ new == if w t t t.rowid@ sq_column_at "has that value in another row (PRIMARY KEY)" __sq_not_allowed end
                            end
                        end
                        tg.trees@ da_len for i in
                            tg i __sq_tree let tree:_SqTree in
                                tree.unique@ if w tree __sq_other_has? if w tree __sq_twice end end
                            end
                        end
                        db.foreign_keys@ if rowid w.old_rowid! w t vs __sq_parents_there w t 1 __sq_children_none end
                        # (its place again, when the look for another row left it)
                        t.keyed@ new rowid != or if w tg rowid key __sq_place drop else c _sq_here end
                        1 w.changing!
                        t.keyed@ if
                            w tg __sq_row_take
                            w own row 0 __sq_entry_place drop
                            w own row 0 __sq_entry_add
                        elif new rowid == if
                            c.have@ c.total@ < if db c.more@ c.total@ c.have@ - __sq_rest_give end
                            w c c.depth@ c.depth@ c.at@[] 1 w 0 rowid w own row rowid __sq_record __sq_cell_make _sq_edit
                        else
                            w tg __sq_row_take
                            c new _sq_go_rowid
                            w c c.depth@ c.depth@ c.at@[] 0 w 0 new w own row new __sq_record __sq_cell_make _sq_edit
                        end
                        tg.trees@ da_len for i in
                            i if
                                tg i __sq_tree let tree:_SqTree in
                                    new rowid == w old row tree __sq_same_values? and not if
                                        w tree old rowid __sq_entry_take
                                        w tree row new __sq_entry_place drop
                                        w tree row new __sq_entry_add
                                    end
                                end
                            end
                        end
                    end
                    tg __sq_target_leave
                end
            end
            1
        end
    end
end

# Whether another row than w.old has the values of w.row that only one can
# have.
[*, w:_SqWriter | tree:_SqTree] -> [* | bool]
word __sq_other_has?
    let w:_SqWriter tree:_SqTree in
        w tree w.row@ w.rowid@ __sq_key_make if 0 ret end
        tree.key@ let key:SqValues in
            tree.unique@ key.count!
            # (the row that is changed has them itself: they stay)
            w.old@ tree __sq_row_has_key? if 0 ret end
            tree.walk@ key 0 _sq_go_key
            tree __sq_at_key?
        end
    end
end

# Whether the row has the values of the tree's key, as the index compares.
[*, row:SqValues | tree:_SqTree] -> [* | bool]
word __sq_row_has_key?
    let row:SqValues tree:_SqTree in
        tree.walk@ SqRows.db@ sq_values_new SqValue.size 2 * halloc as SqValue let db:Sqlite mine:SqValues x:SqValue in
            defer mine sq_values_free x hfree end
            x 1 SqValue.[] let y:SqValue in
                tree.key@ sq_values_count for i in
                    tree.index@ i sq_key_at let k:SqKey in
                        row k.column@ x _sq_value_at
                        mine sq_values_clear
                        db mine k x 1 _sq_key_add
                        mine 0 x _sq_value_at  tree.key@ i y _sq_value_at
                        x y k.collation@ _sq_order if 0 ret end
                    end
                end
            end
        end
        1
    end
end

# ---------------------------------------------------------------------------
#  Transactions
# ---------------------------------------------------------------------------

[*, db:Sqlite, err:int | what:str] -> [*]
word __sq_must let db:Sqlite err what:str in err 0 < if db err what _sq_io end end end

const _SQ_JOURNAL_MAGIC 0xd9d505f920a163d7
const _SQ_SECTOR 4096           # what a disk writes at once, at most
const _SQ_VERSION 3046000       # (the SQLite whose format this is)

# The first page of an empty file: the header and no tables.
[* | db:Sqlite] -> [*]
word __sq_file_new
    let db:Sqlite in
        db.page_size@ db.usable!  4 db.format!
        db _sq_page_take let p:SqPage in
            p.data@ let h in
                h "SQLite format 3" drop 16 memcpy 2drop
                h 16 + db.page_size@ 65536 == if 1 else db.page_size@ end be16!
                h 18 + 1 u8!  h 19 + 1 u8!  h 20 + 0 u8!  h 21 + 64 u8!  h 22 + 32 u8!  h 23 + 32 u8!
                h 28 + 1 be32!  h 44 + 4 be32!  h 56 + db.encoding@ be32!
                db.head.addr h 100 memcpy 2drop
            end
            db p 13 0 0 as _SqPieces 0 0 __sq_page_build
            db p _sq_page_drop
        end
    end
end

# Begins a transaction: from here to sq_commit no other program can write to
# the file.  Waits for one that writes, as long as db.wait says.
[* | db:Sqlite] -> [*]
word sq_begin
    1 _sq_now let db:Sqlite pause begun in
        db __sq_writer let w:_SqWriter in
            w.open@ if db.path@ SQ_MISUSE "sq_begin in a transaction" str_copy _sq_fail end
            begin
                db sq_hold
                db.wal@ if
                    db sq_release
                    db.path@ SQ_UNSUPPORTED "it is in WAL mode: it is not written to (sqlite3 ends that with PRAGMA journal_mode=DELETE)" str_copy _sq_fail
                end
                db.head.addr 52 + be32@ if
                    db sq_release
                    db.path@ SQ_UNSUPPORTED "it has auto_vacuum: it is not written to" str_copy _sq_fail
                end
                db db.fd@ 1 _SQ_RESERVED 1 _sq_lock let r in
                    r 0 >= if break end
                    db sq_release
                    r EAGAIN neg != _sq_now begun - db.wait@ >= or if db r _sq_locked_out end
                end
                pause _sq_sleep  pause 2 * 25 min pause!
            again
            1 w.open!  0 w.broken!  0 w.changing!  0 w.schema!
            db.pages@ w.pages!  w.head.addr db.head.addr 100 memcpy 2drop
            db.pages@ 0 == if db __sq_file_new
            else db db db 1 _sq_page _sq_dirty _sq_page_drop end
        end
    end
end

# Ends the changes of pages: they are in the file (keep), or forgotten.
[*, w:_SqWriter | keep:bool] -> [*]
word __sq_pages_clean
    let w:_SqWriter keep in
        w.db@ let db:Sqlite in
            w.dirty@ da_len for i in
                db w.dirty@ i da_get _sq_page_known let p:SqPage in
                    p if
                        p.before@ if db p.before@ SqPage.size - as SqPage _sq_room_give 0 p.before! end
                        0 p.dirty!
                        keep not if
                            db p _sq_unchain  -1 db.kept+!  1 p.orphan!
                            p.aged@ if db p _sq_age_out end
                        end
                        db p _sq_page_drop
                    end
                end
            end
            w.dirty@ da_clear drop
            db db.cache@ _sq_cache_trim
        end
    end
end

# The transaction is over: others may write.
[* | w:_SqWriter] -> [*]
word __sq_end
    let w:_SqWriter in
        w.db@ let db:Sqlite in
            0 w.open!  0 w.broken!  0 w.changing!  0 w.schema!
            db db.fd@ 2 _SQ_RESERVED 1 _sq_lock drop
            db sq_release
        end
    end
end

# 1 between sq_begin and its sq_commit or sq_rollback.
[* | db:Sqlite] -> [* | bool]
word sq_changing? let db:Sqlite in db __sq_writer let w:_SqWriter in w.open@ end end end

# Undoes the transaction: the file was not touched yet.
[* | db:Sqlite] -> [*]
word sq_rollback
    let db:Sqlite in
        db __sq_writer let w:_SqWriter in
            w.open@ not if db.path@ SQ_MISUSE "sq_rollback without sq_begin" str_copy _sq_fail end
            defer w __sq_end end
            w 0 __sq_pages_clean
            w.pages@ db.pages!  db.head.addr w.head.addr 100 memcpy 2drop
            db.head.addr 60 + be32@ db.user_version!
            1 db.writes+!
            w.schema@ if w __sq_targets_drop db _sq_tables_read end
        end
    end
end

# The journal's check sum of a page: of one byte in 200.
[*, p:ptr, size:int | nonce:int] -> [* | sum:int]
word __sq_sum
    let p i sum in
        -200 i+!
        while i 0 > do p i + u8@ sum+!  -200 i+! end
        sum 0xffffffff band
    end
end

# Writes what is collected.
[* | w:_SqWriter] -> [* | err:int]
word __sq_out_end
    let w:_SqWriter in
        w.out_len@ let n in
            n 0 == if 0 ret end
            0 w.out_len!
            w.out_fd@ w.db@ _sq_run n w.out_off@ _sq_put
        end
    end
end

# Room for the next n bytes of the file, at off: they are written with those
# before when they follow them, at the latest by __sq_out_end.
[*, w:_SqWriter, n:int | off:int] -> [*, buf:ptr | err:int]
word __sq_out
    let w:_SqWriter n off in
        0 let err in
            off w.out_off@ w.out_len@ + != w.out_len@ n + _SQ_RUN > or if w __sq_out_end err!  off w.out_off! end
            w.db@ _sq_run w.out_len@ + n w.out_len+! err
        end
    end
end

# Writes what the changed pages were before.  Its first page says how many
# there are, once the disk has them: until then it counts for nothing.
[*, w:_SqWriter | path:str] -> [*]
word __sq_journal_write
    let w:_SqWriter path:str in
        w.db@ let db:Sqlite in
            path db.fd@ _sq_mode _sq_make let made in
                db made "cannot make its journal" __sq_must
                made as Fd let fd:Fd in
                    defer fd close ignore end
                    fd w.out_fd!  0 w.out_len!  0 w.out_off!
                    0 _SQ_SECTOR let n off in
                        _SQ_SECTOR blk_alloc0 let buf in
                            defer buf _SQ_SECTOR blk_free end
                            w.nonce@ 6364136223846793005 * 1442695040888963407 + _sq_now bxor w.nonce!
                            w.nonce@ 32 shr 0xffffffff band let nonce in
                                buf _SQ_JOURNAL_MAGIC be64!
                                buf 12 + nonce be32!  buf 16 + w.pages@ be32!
                                buf 20 + _SQ_SECTOR be32!  buf 24 + db.page_size@ be32!
                                # (synced, it says first that it has no pages; else that is not waited for)
                                w _SQ_SECTOR 0 __sq_out drop buf _SQ_SECTOR memcpy 2drop
                                w.dirty@ da_len for i in
                                    db w.dirty@ i da_get _sq_page_known let p:SqPage in
                                        p.before@ if
                                            w db.page_size@ 8 + off __sq_out let to err in
                                                err 0 < if db p _sq_page_drop end
                                                db err "cannot write its journal" __sq_must
                                                to p.number@ be32!
                                                to 4 + p.before@ db.page_size@ memcpy 2drop
                                                to 4 + db.page_size@ + p.before@ db.page_size@ nonce __sq_sum be32!
                                            end
                                            db.page_size@ 8 + off+!  1 n+!
                                        end
                                        db p _sq_page_drop
                                    end
                                end
                                db w __sq_out_end "cannot write its journal" __sq_must
                            end
                            w.unsynced@ 1 != if db fd _sq_sync "cannot write its journal" __sq_must end
                            buf 8 + n be32!
                            db fd buf _SQ_SECTOR 0 _sq_put "cannot write its journal" __sq_must
                            w.unsynced@ 1 != if
                                db fd _sq_sync "cannot write its journal" __sq_must
                                path _sq_sync_dir
                            end
                        end
                    end
                end
            end
        end
    end
end
wrapping

# Waits until nobody reads the file, and keeps others from it.
[* | db:Sqlite] -> [* | err:Err]
word __sq_lock_all
    let db:Sqlite in
        db db.fd@ 1 _SQ_PENDING 1 _sq_lock_wait ?ret
        db db.fd@ 1 _SQ_SHARED 510 _sq_lock_wait let r in
            r if db db.fd@ 2 _SQ_PENDING 1 _sq_lock ignore end
            r
        end
    end
end

# Lets others read again.
[* | db:Sqlite] -> [*]
word __sq_lock_less
    let db:Sqlite in
        db db.fd@ db.locked@ if 0 else 2 end _SQ_SHARED 510 _sq_lock drop
        db db.fd@ 2 _SQ_PENDING 1 _sq_lock drop
    end
end

# Puts the pages of a journal back in the file, and removes it.  Nobody else
# has the file.  (When the journal cannot be read it stays: to take that for its end
# would leave the half change for good.)
[*, db:Sqlite | path:str] -> [*]
word __sq_play_back
    let db:Sqlite path:str in
        path O_RDWR O_CLOEXEC bor 0 _sq_open_file let j in
            db j "it has a journal that cannot be opened" __sq_must
            j as Fd 512 halloc let fd:Fd head in
                defer head hfree fd close ignore end
                fd 0 2 seek ignore 0 -1 0 let size off pages page_size in
                    begin
                        db fd head 28 off "cannot read its journal" _sq_pread_sure 28 < if break end
                        head be64@ _SQ_JOURNAL_MAGIC != if break end
                        head 8 + be32@ head 12 + be32@ head 20 + be32@ let count nonce sector in
                            off 0 == if head 16 + be32@ pages!  head 24 + be32@ page_size! end
                            page_size 512 < page_size 65536 > or page_size page_size 1 - band or
                            sector 32 < or sector 65536 > or sector sector 1 - band or if break end
                            sector off+!
                            count 0xffffffff == if size off - page_size 8 + / count! end
                            page_size 8 + blk_alloc let buf in
                                defer buf page_size 8 + blk_free end
                                0 let bad in
                                    count for i in
                                        db fd buf page_size 8 + off "cannot read its journal" _sq_pread_sure page_size 8 + < if 1 bad! break end
                                        buf be32@ let n in
                                            n 0 == buf 4 + page_size + be32@ buf 4 + page_size nonce __sq_sum != or if 1 bad! break end
                                            n pages <= if db db.fd@ buf 4 + page_size n 1 - page_size * _sq_put "cannot undo a half change" __sq_must end
                                        end
                                        page_size 8 + off+!
                                    end
                                    bad if break end
                                end
                            end
                            off sector + 1 - sector 1 - bnot band off!
                        end
                    again
                    pages 0 >= page_size 0 != and if
                        db.fd@ 0 2 seek ignore pages page_size * > if
                            db db.fd@ pages page_size * _sq_cut "cannot undo a half change" __sq_must
                        end
                    end
                    db db.fd@ _sq_sync "cannot undo a half change" __sq_must
                    db path _sq_remove "cannot remove its journal" __sq_must
                    path _sq_sync_dir
                end
            end
        end
    end
end

# The file has the journal of a program that was stopped: its change is
# undone (sqlite.sl calls this when it has the read lock).
[* | db:Sqlite] -> [*]
word __sq_undo
    let db:Sqlite in
        db __sq_lock_all let r in r 0 < if db r _sq_locked_out end end
        defer db __sq_lock_less end
        # (another may have done it in the meantime)
        db _sq_hot? if
            db "-journal" _sq_beside let path:str in
                defer path str_free end
                db path __sq_play_back
            end
            db _sq_cache_drop
        end
    end
end

# Whether the transaction has changed nothing.
[* | w:_SqWriter] -> [* | bool]
word __sq_unchanged?
    let w:_SqWriter in
        w.dirty@ da_len 1 != w.pages@ 0 == or if 0 ret end
        w.db@ let db:Sqlite in
            db 1 _sq_page_known let p:SqPage in p.data@ p.before@ db.page_size@ memeq db p _sq_page_drop end
        end
    end
end

# Writes the changed pages to the file.
[* | w:_SqWriter] -> [* | err:int]
word __sq_pages_write
    let w:_SqWriter in
        w.db@ let db:Sqlite in
            db.fd@ w.out_fd!  0 w.out_len!
            w.dirty@ da_len for i in
                db w.dirty@ i da_get _sq_page_known let p:SqPage in
                    w db.page_size@ p.number@ 1 - db.page_size@ * __sq_out let to err in
                        err 0 >= if to p.data@ db.page_size@ memcpy 2drop end
                        db p _sq_page_drop
                        err 0 < if err ret end
                    end
                end
            end
            w __sq_out_end dup 0 < if ret end drop
            w.unsynced@ 1 == if 0 else db.fd@ _sq_sync end
        end
    end
end

# Ends the transaction: when it returns, the change is in the file and on
# the disk.  SQ_LOCKED when others read for longer than db.wait: the
# transaction is open still, to try again or to roll back.
[* | db:Sqlite] -> [*]
word sq_commit
    let db:Sqlite in
        db __sq_writer let w:_SqWriter in
            w.open@ not if db.path@ SQ_MISUSE "sq_commit without sq_begin" str_copy _sq_fail end
            w.broken@ if w.broken@ 2 == let left in
                db sq_rollback
                db.path@ SQ_MISUSE left if "an sq-transaction in this one was left before its end: all of it is undone" else "a change failed in the middle: the transaction is undone" end str_copy _sq_fail
            end end
            w __sq_unchanged? if db sq_rollback ret end
            db.head.addr 24 + be32@ 1 + 0xffffffff band let change in
                db 24 change __sq_head_put  db 92 change __sq_head_put  db 96 _SQ_VERSION __sq_head_put
                change db.change!
            end
            db 28 db.pages@ __sq_head_put
            w.dirty@ da_sort drop
            db "-journal" _sq_beside let path:str in
                defer path str_free end
                1 let waiting in
                    defer on-failure waiting if path _sq_remove drop end end
                    w path __sq_journal_write
                    db __sq_lock_all let r in r 0 < if db r _sq_locked_out end end
                    0 waiting!
                end
                defer db __sq_lock_less end
                w __sq_pages_write let r in
                    r 0 >= if path _sq_remove r! end
                    r 0 < if
                        db path __sq_play_back
                        db sq_rollback
                        db r "cannot write to it" _sq_io
                    end
                end
                w.unsynced@ not if path _sq_sync_dir end
            end
            # what is in memory is what the file has now
            db.seen.addr db.head.addr 24 + 16 memcpy 2drop
            db.seen.addr 16 + db.pages@ db.page_size@ * !
            w 1 __sq_pages_clean
        end
        db __sq_writer __sq_end
    end
end

# ---------------------------------------------------------------------------
#  Writing rows
# ---------------------------------------------------------------------------

# n values that say: the default, or what is there.
[*, vs:SqValues | n:int] -> [*]
word __sq_keep let vs:SqValues n in n for i in vs _SQ_KEEP as SqKind 0 0 _sq_add end end end

# Adds the place of a value that is not given: sq_insert puts the column's
# default there, sq_update leaves what is there.  (So do the columns after
# the list's last.)
[* | vs:SqValues] -> [*]
word sq_add_keep 1 __sq_keep end

# Adds a row: the values are its columns', in order.  An INTEGER PRIMARY KEY
# that is NULL or not given gets the next number.  Gives the row's rowid (0
# for a table WITHOUT ROWID).
[*, db:Sqlite, table:str | vs:SqValues] -> [* | rowid:int]
word sq_insert
    let db:Sqlite name:str vs:SqValues in
        db __sq_enter let auto in
            defer on-failure db auto __sq_failed end
            db __sq_writer db name _sq_find_table vs __sq_insert
            db auto __sq_leave
        end
    end
end

# Changes the row with that rowid: its first columns get the values (see
# sq_add_keep), the others keep theirs.  0: there is no such row.
[*, db:Sqlite, table:str, rowid:int | vs:SqValues] -> [* | there:bool]
word sq_update
    let db:Sqlite name:str rowid vs:SqValues in
        db __sq_enter let auto in
            defer on-failure db auto __sq_failed end
            db __sq_writer db name _sq_find_table rowid 0 as SqValues vs __sq_update
            db auto __sq_leave
        end
    end
end

# The same for a table WITHOUT ROWID: key has the values of its primary key.
[*, db:Sqlite, table:str, key:SqValues | vs:SqValues] -> [* | there:bool]
word sq_update_key
    let db:Sqlite name:str key:SqValues vs:SqValues in
        db __sq_enter let auto in
            defer on-failure db auto __sq_failed end
            db __sq_writer db name _sq_find_table 0 key vs __sq_update
            db auto __sq_leave
        end
    end
end

# Deletes the row with that rowid; 0: there is none.
[*, db:Sqlite, table:str | rowid:int] -> [* | there:bool]
word sq_delete
    let db:Sqlite name:str rowid in
        db __sq_enter let auto in
            defer on-failure db auto __sq_failed end
            db __sq_writer db name _sq_find_table rowid 0 as SqValues __sq_delete
            db auto __sq_leave
        end
    end
end

# The same for a table WITHOUT ROWID.
[*, db:Sqlite, table:str | key:SqValues] -> [* | there:bool]
word sq_delete_key
    let db:Sqlite name:str key:SqValues in
        db __sq_enter let auto in
            defer on-failure db auto __sq_failed end
            db __sq_writer db name _sq_find_table 0 key __sq_delete
            db auto __sq_leave
        end
    end
end

# Sets the number that a program can keep in the file (db.user_version, 32
# bits; SQLite's PRAGMA user_version): of its tables' layout, say.
[*, db:Sqlite | n:int] -> [*]
word sq_set_user_version
    let db:Sqlite n in
        db __sq_enter let auto in
            defer on-failure db auto __sq_failed end
            db 60 n 0xffffffff band __sq_head_put  n 0xffffffff band db.user_version!
            db auto __sq_leave
        end
    end
end

# ---------------------------------------------------------------------------
#  Tables
# ---------------------------------------------------------------------------

# A tree without rows: the number of its page.
[*, db:Sqlite | keyed:bool] -> [* | number:int]
word __sq_root_new
    let db:Sqlite keyed in
        db _sq_page_take let p:SqPage in
            db p keyed if 10 else 13 end 0 0 as _SqPieces 0 0 __sq_page_build
            p.number@ db p _sq_page_drop
        end
    end
end

# A row of the table that lists the tables.
[*, w:_SqWriter, type:str, name:str, table:str, root:int | sql:str] -> [*]
word __sq_schema_add
    sq_values_new let w:_SqWriter type:str name:str table:str root sql:str vs:SqValues in
        defer vs sq_values_free end
        vs type sq_add_text  vs name sq_add_text  vs table sq_add_text  vs root sq_add_int
        sql.len if vs sql sq_add_text else vs sq_add_null end
        w w.db@ Sqlite.schema@ vs __sq_insert drop
    end
end

# The tables are others now: every program that has the file open sees it by
# this number.
[* | w:_SqWriter] -> [*]
word __sq_schema_changed
    let w:_SqWriter in
        1 w.schema!
        w.db@ let db:Sqlite in
            db 40 db.head.addr 40 + be32@ 1 + 0xffffffff band __sq_head_put
            db.head.addr 44 + be32@ 0 == if db 44 4 __sq_head_put 4 db.format! end
            w __sq_targets_drop
            db _sq_tables_read
        end
    end
end

# Without the `;` after it.
[* | sql:str] -> [* | sql:str]
word __sq_statement_end
    let s:str in
        s rtrim s!
        while s.len and-if s.ptr s.len 1 - + u8@ ';' == end do s.ptr s.len 1 - rtrim s! end
        s
    end
end

[*, w:_SqWriter, name:str | sql:str] -> [*]
word __sq_define_table
    let w:_SqWriter name:str sql:str in
        w.db@ w.arena@ sql 4 _sq_table_read let db:Sqlite t:SqTable in
            defer t _sq_table_lists_free end
            t.problem@ nip if db.path@ SQ_MISUSE t.problem@ "the statement is not understood: %s" sprintf _sq_fail end
            t sq_column_count for i in
                t i sq_column_at let c:SqColumn in
                    t c.name@ sq_column i != if db.path@ SQ_MISUSE name c.name@ "%s would have two columns %s" sprintf _sq_fail end
                    t.strict@ if
                        c.type@ let s:str in
                            s "INT" streq_ci s "INTEGER" streq_ci or s "REAL" streq_ci or s "TEXT" streq_ci or s "BLOB" streq_ci or s "ANY" streq_ci or not if
                                db.path@ SQ_MISUSE name c.name@ "%s.%s: a STRICT table's column is INT, INTEGER, REAL, TEXT, BLOB or ANY" sprintf _sq_fail
                            end
                        end
                    end
                end
            end
            t.uniques@ da_len for i in
                t.uniques@ i da_get __sq_collations_known not if db.path@ SQ_UNSUPPORTED name "%s would have a key with a collation that is not known" sprintf _sq_fail end
            end
            # (what could not be written to is not made)
            2 t.root!  db t __sq_writable
            t.auto@ t.rowid@ 0 < and if db.path@ SQ_MISUSE name "%s: AUTOINCREMENT is for an INTEGER PRIMARY KEY" sprintf _sq_fail end
            1 w.changing!
            w "table" name name db t.keyed@ __sq_root_new sql __sq_schema_add
            t.uniques@ da_len for i in
                t.uniques@ i da_get let ix:SqIndex in
                    ix t.key@ != if w "index" ix.name@ name db 1 __sq_root_new "" __sq_schema_add end
                end
            end
            t.auto@ if
                db "sqlite_sequence" _sq_named 0 == if
                    w "table" "sqlite_sequence" "sqlite_sequence" db 0 __sq_root_new "CREATE TABLE sqlite_sequence(name,seq)" __sq_schema_add
                end
            end
        end
        w __sq_schema_changed
    end
end

# ---------------------------------------------------------------------------
#  An index of rows that are there
# ---------------------------------------------------------------------------
#
# Its entries are sorted, and put after one another in the tree: each page is
# written once, and full.  When they need more than db.sort_room bytes they are
# sorted in parts, which wait in a file without a name and are merged.
#
# An entry to sort: a number that orders most of them (__sq_first_order), the
# length of its record, and the record.

struct _SqSort
    field w _SqWriter*
    field tree _SqTree*
    field arena ptr             # the entries of a part
    field used i64              # their bytes
    field items ptr             # a da: for each the number, and where it is
    field fd i64                # the file of the parts, or -1
    field parts ptr             # a da: where in it each ends
    field size i64              # and all of them
    field buf ptr               # a strbuf: what is written next
    field a SqValue
    field b SqValue
    field text_a ptr            # strbufs: texts made UTF-8
    field text_b ptr
    # what goes to the tree
    field batch _SqPieces*
    field bytes i64
    field mark ptr
    field last ptr              # a strbuf: the record before, where no two may be alike
end

# A part that is read again.
struct _SqPart
    field number i64            # the entry it is at, as in _SqSort.items
    field entry ptr
    field buf ptr
    field room i64
    field from i64              # what of buf is not used yet
    field to i64
    field at i64                # where the file goes on,
    field end_at i64            # and where the part ends
end

# Makes a text as its collation compares it.
[*, s:_SqSort, v:SqValue, k:SqKey | sb:ptr] -> [*]
word __sq_sort_value
    let s:_SqSort v:SqValue k:SqKey sb in
        v.kind@ SqKind.text == k.collation@ SqCollation.binary != and if s.w@ _SqWriter.db@ v sb _sq_as_utf8 end
    end
end

# A number of a record's first value: when those of two are different, they
# are in the order of the numbers.
[*, s:_SqSort | rec:ptr] -> [* | int]
word __sq_first_order
    let s:_SqSort rec in
        s.tree@ let tree:_SqTree in
            tree.index@ 0 sq_key_at s.a.addr as SqValue let k:SqKey v:SqValue in
                rec _sq_varint _sq_varint drop let head type in v rec head + type _sq_value_read end
                s v k s.text_a@ __sq_sort_value
                v.kind@ match
                    [SqKind.null] => 0
                    [SqKind.int | SqKind.real] =>
                        v.v@ v.kind@ SqKind.int == if int>float else as float end let x:float in
                            x 0.0 f== if 0.0 x! end
                            # (the bits of doubles are in their order, below 0 the other way round)
                            x as int dup 0 < if bnot else 1 63 shl bor end 3 shr 1 61 shl bor
                        end
                    [SqKind.text | SqKind.blob] =>
                        v.kind@ SqKind.text == if k.collation@ else SqCollation.binary end v.v@ as ptr v.n@ 0 let how:SqCollation p n x in
                            how SqCollation.rtrim == if while n and-if p n + 1 - u8@ ' ' == end do -1 n+! end end
                            8 for i in
                                i n < if p i + u8@ else 0 end let c in
                                    how SqCollation.nocase == if
                                        c 'A' - 26 u< if 32 c+! end
                                        c 0 == if 0 n! end
                                    end
                                    x 8 shl c bor x!
                                end
                            end
                            x 3 shr v.kind@ SqKind.text == if 2 else 3 end 61 shl bor
                        end
                end
                k.desc@ if 0x7fffffffffffffff swap - end
            end
        end
    end
end
wrapping

# Two records of the index, compared by their first n values.
[*, s:_SqSort, ptr, y:ptr | n:int] -> [* | order:int]
word __sq_records_order
    let s:_SqSort x y n in
        x _sq_varint y _sq_varint s.tree@ _SqTree.index@ let hx tx hy ty ix:SqIndex in
            hx x+!  hy y+!
            n for i in
                tx _sq_varint tx! ty _sq_varint ty! ix i sq_key_at let t u k:SqKey in
                    # (texts that are compared byte by byte need no more than that)
                    t 13 >= t 1 band and u 13 >= and u 1 band and k.collation@ SqCollation.binary == and if
                        t 13 - 1 shr u 13 - 1 shr let a b in
                            x y a b min memcmp let r in
                                r 0 == if a b - r! end
                                r if r 0 > k.desc@ if not end if 1 else -1 end ret end
                            end
                            a x+!  b y+!
                        end
                        continue
                    end
                    s.a.addr as SqValue s.b.addr as SqValue let v:SqValue o:SqValue in
                        v x t _sq_value_read  o y u _sq_value_read
                        s v k s.text_a@ __sq_sort_value  s o k s.text_b@ __sq_sort_value
                        v o k.collation@ _sq_order let r in r if k.desc@ if r neg else r end ret end end
                    end
                    t _sq_size_of x+!  u _sq_size_of y+!
                end
            end
        end
        0
    end
end

# Whether the entry of item i goes before that of j.
[*, s:_SqSort, i:ptr | j:ptr] -> [* | bool]
word __sq_before?
    let s:_SqSort i j in
        i @ j @ let x y in x y != if x y < ret end end
        s i 8 + @ 16 + j 8 + @ 16 + s.tree@ _SqTree.count@ __sq_records_order 0 <
    end
end

# Merges the items from i to mid and from mid to end into those at `to`.
[*, s:_SqSort, to:ptr, i:ptr, mid:ptr | end:ptr] -> [*]
word __sq_sort_merge
    let s:_SqSort k i mid end_ in
        mid end_ < and-if s mid mid 16 - __sq_before? end not if k i end_ i - memcpy 2drop ret end
        mid let j in
            while i mid < j end_ < and do
                s j i __sq_before? if k j 16 memcpy 2drop 16 j+! else k i 16 memcpy 2drop 16 i+! end
                16 k+!
            end
            k i mid i - memcpy 2drop
            k mid i - + j end_ j - memcpy 2drop
        end
    end
end

# The first value of an item's record when it is a text, else 0 and -1.
[* | item:ptr] -> [*, addr:ptr | len:int]
word __sq_first_text
    8 + @ 16 + let rec in
        rec _sq_varint _sq_varint drop let head type in
            type 13 >= type 1 band and if rec head + type 13 - 1 shr else 0 -1 end
        end
    end
end

# When all entries begin with a text (compared byte by byte), what those have
# in common at their start says nothing: the numbers are made of the 8 bytes
# after it.
[* | s:_SqSort] -> [*]
word __sq_sort_texts
    let s:_SqSort in
        s.tree@ _SqTree.index@ 0 sq_key_at s.items@ da_data s.items@ da_len 8 * let k:SqKey items size in
            k.collation@ SqCollation.binary != if ret end
            items __sq_first_text let first:str in
                first.len let same in
                    16 let at in
                        while at size < do
                            items at + __sq_first_text let t:str in
                                t.len 0 < first.len 0 < or if ret end
                                same t.len min same!
                                0 let i in
                                    while i same < and-if first.ptr i + u8@ t.ptr i + u8@ == end do 1 i+! end
                                    i same!
                                end
                            end
                            16 at+!
                        end
                    end
                    0 let at in
                        while at size < do
                            items at + __sq_first_text same - swap same + swap let p n in
                                n 8 >= if p be64@ else 0 8 for i in 8 shl i n < if p i + u8@ bor end end end
                                1 shr k.desc@ if 0x7fffffffffffffff swap - end
                                items at + swap !
                            end
                            16 at+!
                        end
                    end
                end
            end
        end
    end
end

[* | s:_SqSort] -> [*]
word __sq_sort_items
    let s:_SqSort in
        s.items@ da_len 8 * let size in
            size 32 < if ret end
            s __sq_sort_texts
            s.items@ da_data size blk_alloc let src tmp in
                tmp src 16 let a b w in
                    while w size < do
                        0 let at in
                            while at size < do
                                s a at + b at + b at w + size min + b at w 2 * + size min + __sq_sort_merge
                                w 2 * at+!
                            end
                        end
                        a b a! b!
                        w 2 * w!
                    end
                    b src != if src b size memcpy 2drop end
                end
                tmp size blk_free
            end
        end
    end
end

# Writes the buffer to the file of the parts.
[* | s:_SqSort] -> [*]
word __sq_sort_write
    let s:_SqSort in
        s.buf@ strbuf_str let p n in
            while n do
                s.fd@ as Fd p n s.size@ syscall.pwrite64 let k in
                    k EINTR neg == if continue end
                    k 1 < if s.w@ _SqWriter.db@ k 0 == if EIO neg else k end "cannot write the parts of an index to sort" _sq_io end
                    k p+!  n k - n!  k s.size+!
                end
            end
        end
        s.buf@ strbuf_reset drop
    end
end

# A file without a name beside the database.
[* | db:Sqlite] -> [* | fd:int]
word __sq_sort_file
    let db:Sqlite in
        db.path@ let s:str in
            while s.len and-if s.ptr s.len 1 - + u8@ '/' != end do s.ptr s.len 1 - s! end
            s.len if s else "." end str_copy let dir:str in
                dir 0x410000 O_RDWR bor O_CLOEXEC bor 0x180 _sq_open_file let fd in
                    dir str_free
                    fd 0 < if
                        # (a file system that has none: one that loses its name)
                        db.path@ "-sort" str_cat let name:str in
                            name O_RDWR O_CREAT bor O_EXCL bor O_CLOEXEC bor 0x180 _sq_open_file fd!
                            fd 0 >= if name drop syscall.unlink drop end
                            name str_free
                        end
                    end
                    fd 0 < if db fd "cannot make a file for the parts of an index to sort" _sq_io end
                    fd
                end
            end
        end
    end
end

# Sorts what there is and writes it as a part.
[* | s:_SqSort] -> [*]
word __sq_part_out
    let s:_SqSort in
        s __sq_sort_items
        s.fd@ 0 < if s.w@ _SqWriter.db@ __sq_sort_file s.fd! end
        s.items@ da_len 2 / for i in
            s.items@ i 2 * 1 + da_get let e in s.buf@ e dup 8 + @ 16 + strbuf_append drop end
            s.buf@ strbuf_len 262144 > if s __sq_sort_write end
        end
        s __sq_sort_write
        s.parts@ s.size@ da_push s.parts!
        s.items@ da_clear drop  s.arena@ arena_reset drop  0 s.used!
    end
end

# Reads on until n bytes are in the part's buffer.
[*, s:_SqSort, p:_SqPart | n:int] -> [*]
word __sq_part_has
    let s:_SqSort p:_SqPart n in
        p.to@ p.from@ - let have in
            have n >= if ret end
            n p.room@ > if
                n blk_alloc let new in
                    new p.buf@ p.from@ + have memcpy 2drop
                    p.buf@ p.room@ blk_free  new p.buf!  n p.room!
                end
            else p.buf@ p.buf@ p.from@ + have memmove end
            0 p.from!
            p.room@ have - p.end_at@ p.at@ - min let k in
                s.fd@ as Fd p.buf@ have + k p.at@ _sq_pread let got in
                    got k != if s.w@ _SqWriter.db@ got 0 >= if EIO neg else got end "cannot read the parts of an index again" _sq_io end
                end
                k p.at+!  have k + p.to!
            end
        end
    end
end

# To the part's next entry; its first one the first time.
[*, s:_SqSort | p:_SqPart] -> [* | there:bool]
word __sq_part_next
    let s:_SqSort p:_SqPart in
        p.entry@ if 16 p.entry@ 8 + @ + p.from+! end
        p.from@ p.to@ == p.at@ p.end_at@ == and if 0 ret end
        s p 16 __sq_part_has
        s p p.buf@ p.from@ + 8 + @ 16 + __sq_part_has
        p.buf@ p.from@ + p.entry!  p.entry@ @ p.number!
        1
    end
end

# Puts the cells of the batch at the tree's end.
[* | s:_SqSort] -> [*]
word __sq_batch_out
    let s:_SqSort in
        s.w@ let w:_SqWriter in
            s.batch@ and-if s.batch@ _SqPieces.count@ end if
                s.tree@ _SqTree.walk@ let c:SqRows in
                    c _sq_start  0 c _sq_top SqPage.cells@ c.at![]  c _sq_rightmost
                    w c c.depth@ c.depth@ c.at@[] 0 s.batch@ _sq_edit
                    c _sq_leave
                end
            end
            w.arena@ s.mark@ arena_release
            w __sq_pieces s.batch!  0 s.bytes!
        end
    end
end

# Whether one of a record's first n values is NULL.
[*, rec:ptr | n:int] -> [* | bool]
word __sq_null_in?
    let rec n in
        rec _sq_varint nip let p in n for i in p _sq_varint p! 0 == if 1 ret end end end
        0
    end
end

# The next entry in order: it goes to the end of the tree.
[*, s:_SqSort, rec:ptr | n:int] -> [*]
word __sq_sorted_add
    let s:_SqSort rec n in
        s.w@ s.tree@ let w:_SqWriter tree:_SqTree in
            tree.unique@ if
                s.last@ strbuf_len if
                    s s.last@ strbuf_data rec tree.unique@ __sq_records_order 0 == if
                        rec tree.unique@ __sq_null_in? not if w tree __sq_twice end
                    end
                end
                s.last@ strbuf_reset rec n strbuf_append drop
            end
            s.bytes@ w.db@ Sqlite.usable@ 4 * > if s __sq_batch_out end
            w 1 0 rec n __sq_cell_make 0 __sq_piece let a m in
                s.batch@ a m __sq_piece_add
                m 2 + s.bytes+!
            end
        end
    end
end

[* | s:_SqSort] -> [*]
word __sq_parts_merge
    let s:_SqSort in
        s.parts@ da_len _SqPart.size over * blk_alloc0 let n all in
            defer
                n for i in all i _SqPart.size * + as _SqPart let p:_SqPart in p.buf@ if p.buf@ p.room@ blk_free end end end
                all n _SqPart.size * blk_free
            end
            0 let left in
                n for i in
                    all left _SqPart.size * + as _SqPart let p:_SqPart in
                        i if s.parts@ i 1 - da_get else 0 end p.at!  s.parts@ i da_get p.end_at!
                        s.w@ _SqWriter.db@ Sqlite.sort_room@ n / 65536 max p.room!  p.room@ blk_alloc p.buf!
                        s p __sq_part_next drop
                        1 left+!
                    end
                end
                while left do
                    all let best in
                        left 1 - for i in all i 1 + _SqPart.size * + let q in s q best __sq_before? if q best! end end end
                        best as _SqPart let p:_SqPart in
                            s p.entry@ 16 + p.entry@ 8 + @ __sq_sorted_add
                            s p __sq_part_next not if
                                # the last one comes in its place
                                p.buf@ p.room@ blk_free  0 p.buf!
                                -1 left+!
                                all left _SqPart.size * + let q in
                                    q best != if best q _SqPart.size memcpy 2drop q _SqPart.size memzero end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

[* | s:_SqSort] -> [*]
word __sq_sort_free
    let s:_SqSort in
        s.fd@ 0 >= if s.fd@ syscall.close drop end
        s.arena@ arena_free  s.items@ da_free  s.parts@ da_free  s.buf@ strbuf_free
        s.text_a@ strbuf_free  s.text_b@ strbuf_free  s.last@ strbuf_free
        s.tree@ let tree:_SqTree in tree.walk@ _sq_rows_end tree.key@ sq_values_free tree.from@ hfree tree hfree end
        s hfree
    end
end

# The entry to sort of the row that `on` is on, its values copied as they are in
# the row: an index has them in the same form.  0: one of them is not there
# (the column is newer than the row), or there are very many.
[*, s:_SqSort | on:SqRows] -> [* | e:ptr]
word __sq_entry_copy
    let s:_SqSort on:SqRows in
        s.tree@ on.table@ let tree:_SqTree t:SqTable in
            tree.count@ tree.from@ let count from in
                count 100 > if 0 ret end
                # how long it gets
                1 0 0 let head body end_ in
                    count for i in
                        from i 8 * + @ let col in
                            col 0 >= if
                                t col sq_column_at SqColumn.slot@ let slot in
                                    slot 0 < if 0 ret end
                                    slot on.parsed@ >= if on slot _sq_field not if 0 ret end end
                                    on.types@ slot 8 * + @ dup _sq_size_of let type size in
                                        type __sq_varint_size head+!  size body+!
                                        on.places@ slot 8 * + @ size + end_ max end_!
                                    end
                                end
                            elif col _SQ_FROM_ROWID == if
                                1 head+!  on.rowid@ s.w@ _SqWriter.db@ Sqlite.format@ 4 >= __sq_int_type _sq_size_of body+!
                            else 0 ret end
                        end
                    end
                    head 127 > if 0 ret end
                    on end_ _sq_load
                    # (8 bytes more: a rowid is written as so many)
                    s.arena@ head body + 24 + arena_alloc let e in
                        e 8 + head body + !
                        e 16 + head u8!
                        e 17 + e 16 + head + let p q in
                            count for i in
                                from i 8 * + @ let col in
                                    col 0 >= if
                                        t col sq_column_at SqColumn.slot@ 8 * let at in
                                            on.types@ at + @ on.places@ at + @ let type place in
                                                p type __sq_varint! p!
                                                type _sq_size_of let size in q on.rec@ place + size memcpy 2drop  size q+! end
                                            end
                                        end
                                    else
                                        on.rowid@ s.w@ _SqWriter.db@ Sqlite.format@ 4 >= __sq_int_type let type in
                                            p type u8!  1 p+!
                                            type _sq_size_of let size in
                                                size if q on.rowid@ 8 size - 8 * shl be64! end
                                                size q+!
                                            end
                                        end
                                    end
                                end
                            end
                        end
                        e
                    end
                end
            end
        end
    end
end

# Puts the table's rows in a new index.
[*, w:_SqWriter, t:SqTable | ix:SqIndex] -> [*]
word __sq_fill
    let w:_SqWriter t:SqTable ix:SqIndex in
        w.db@ _SqSort.size halloc as _SqSort let db:Sqlite s:_SqSort in
            s _SqSort.size memzero
            w s.w!  w t ix __sq_tree_new s.tree!
            65536 arena_new_heap s.arena!  1024 da_new s.items!  8 da_new s.parts!  -1 s.fd!
            64 strbuf_new s.buf!  64 strbuf_new s.text_a!  64 strbuf_new s.text_b!  64 strbuf_new s.last!
            defer s __sq_sort_free end
            db t 0 as SqIndex _sq_rows_make s.tree@ w.arena@ arena_mark let c:SqRows tree:_SqTree mark in
                mark s.mark!
                defer c _sq_rows_end end
                while c sq_next do
                    s c __sq_entry_copy let e in
                        e 0 == if
                            # (only the columns that it has)
                            w.old@ sq_values_clear
                            t sq_column_count for i in
                                0 tree.count@ for j in tree.from@ j 8 * + @ i == if drop 1 end end if
                                    w c i __sq_column_old
                                else w.old@ sq_add_null end
                            end
                            w tree w.old@ t.keyed@ if 0 else c.rowid@ end __sq_record let rec n in
                                s.arena@ n 16 + arena_alloc e!
                                e 16 + rec n memcpy 2drop  e 8 + n !
                            end
                            w.arena@ mark arena_release
                        end
                        s e 16 + __sq_first_order let x in
                            e x !
                            s.items@ x da_push e da_push s.items!
                        end
                        e 8 + @ 48 + s.used+!
                    end
                    s.used@ db.sort_room@ > if s __sq_part_out end
                end
            end
            s __sq_batch_out
            s.parts@ da_len if
                s.items@ da_len if s __sq_part_out end
                s __sq_parts_merge
            else
                s __sq_sort_items
                s.items@ da_len 2 / for i in
                    s.items@ i 2 * 1 + da_get let e in s e 16 + e 8 + @ __sq_sorted_add end
                end
            end
            s __sq_batch_out
        end
    end
end

[*, w:_SqWriter, b:_SqBuild | sql:str] -> [*]
word __sq_define_index
    let w:_SqWriter b:_SqBuild sql:str in
        w.db@ b.index@ let db:Sqlite ix:SqIndex in
            db b.on@ _sq_find_table let t:SqTable in
                db t __sq_writable
                ix.partial@ if db.path@ SQ_UNSUPPORTED "an index with a WHERE is not made" str_copy _sq_fail end
                ix.keys@ da_len for i in
                    ix i sq_key_at let k:SqKey in
                        k.name@ nip 0 == if db.path@ SQ_UNSUPPORTED "an index on an expression is not made" str_copy _sq_fail end
                        t k.name@ sq_column 0 < if db.path@ SQ_NOT_FOUND t.name@ k.name@ "the table %s has no column %s" sprintf _sq_fail end
                        k.collation_name@ nip if
                            k.collation_name@ sq_collation SqCollation.other == if
                                db.path@ SQ_UNSUPPORTED k.collation_name@ "the collation %s is not known" sprintf _sq_fail
                            end
                        end
                    end
                end
                1 w.changing!
                w "index" ix.name@ t.name@ db 1 __sq_root_new sql __sq_schema_add
                w __sq_schema_changed
                db ix.name@ sq_index let made:SqIndex in w made.table@ made __sq_fill end
            end
        end
    end
end

# Makes a table or an index: a CREATE TABLE or CREATE [UNIQUE] INDEX
# statement as SQLite has them, which is kept in the file as it is.  With IF
# NOT EXISTS 0 when it is there; without, that is an error.
[*, db:Sqlite | sql:str] -> [* | made:bool]
word sq_define
    let db:Sqlite sql:str in
        db __sq_enter let auto in
            defer on-failure db auto __sq_failed end
            db __sq_writer _SqBuild.size halloc as _SqBuild let w:_SqWriter b:_SqBuild in
                b _SqBuild.size memzero
                w.arena@ b.arena!  64 strbuf_new b.sb!
                defer
                    b.table@ if b.table@ _sq_table_lists_free elif b.index@ if b.index@ SqIndex.keys@ da_free end
                    b.sb@ strbuf_free b hfree
                end
                sql b _sq_create_read let err:str in
                    err.len if db.path@ SQ_MISUSE err "the statement is not understood: %s" sprintf _sq_fail end
                end
                b.table@ if b.table@ SqTable.name@ else b.index@ SqIndex.name@ end let name:str in
                    db name _sq_named db name _sq_index_named or if
                        b.exists@ if 0 db auto __sq_leave ret end
                        db.path@ SQ_CONSTRAINT name "there is a table or an index %s already" sprintf _sq_fail
                    end
                    name 7 min "sqlite_" streq_ci if db.path@ SQ_MISUSE "names that begin with sqlite_ are SQLite's own" str_copy _sq_fail end
                    # kept as SQLite keeps it: from the name on as it was written
                    w.arena@
                    b.table@ if "CREATE TABLE " elif b.index@ SqIndex.unique@ if "CREATE UNIQUE INDEX " else "CREATE INDEX " end
                    b.sql@ b.named@ - swap b.named@ + swap __sq_statement_end __sq_joined let text:str in
                        b.table@ if w name text __sq_define_table else w b text __sq_define_index end
                    end
                end
            end
            1
            db auto __sq_leave
        end
    end
end

[*, arena:ptr, a:str | b:str] -> [* | s:str]
word __sq_joined
    let arena a:str b:str in
        arena a.len b.len + arena_alloc let p in
            p a memcpy 2drop  p a.len + b memcpy 2drop
            p a.len b.len +
        end
    end
end

# Frees all pages of a tree.
[*, db:Sqlite, number:int, keyed:bool | deep:int] -> [*]
word __sq_tree_give
    let db:Sqlite n keyed deep in
        deep _SQ_DEEP > if db n "the tree is too deep" _sq_page_damaged end
        db n _sq_page let p:SqPage in
            db p keyed _sq_tree_page
            p.cells@ for i in
                db p i _sq_cell let a in
                    p.kind@ 8 < if db a be32@ keyed deep 1 + __sq_tree_give end
                    p.kind@ 5 != if
                        a p.kind@ 2 == if 4 + end _sq_varint keyed not if _sq_varint nip end let total rec in
                            db.usable@ total keyed __sq_local let have in
                                have total < if db rec have + be32@ total have - __sq_rest_give end
                            end
                        end
                    end
                end
            end
            p.kind@ 8 < if db p.right@ keyed deep 1 + __sq_tree_give end
            db p _sq_page_give
        end
    end
end

# Takes the rows out of the list of tables that have the name in that column
# (1 the name, 2 the table's).
[*, w:_SqWriter, col:int | name:str] -> [*]
word __sq_schema_drop
    let w:_SqWriter col name:str in
        w.db@ let db:Sqlite in
            db db.schema@ 0 as SqIndex _sq_rows_make let c:SqRows in
                defer c _sq_rows_end end
                while c sq_next do
                    c col sq_text name streq_ci c 0 sq_text "view" streq not and if
                        w db.schema@ c.rowid@ 0 as SqValues __sq_delete drop
                    end
                end
            end
        end
    end
end

# An error when rows of another table name rows of this one.
[*, w:_SqWriter | t:SqTable] -> [*]
word __sq_nobody_names
    let w:_SqWriter t:SqTable in
        w.db@ Sqlite.tables@ let tables in
            tables da_len for i in
                tables i da_get let of:SqTable in
                    w of t __sq_foreign_clear
                    of.foreigns@ let f:SqForeign in
                        while f do
                            of t != f.table@ t.name@ streq_ci and if
                                w of f __sq_foreign_known
                                w.db@ of 0 as SqIndex _sq_rows_make let c:SqRows in
                                    defer c _sq_rows_end end
                                    while c sq_next do
                                        1 let named in
                                            f.count@ for k in c f.cols@ k 8 * + @ sq_null? if 0 named! break end end
                                            named if w of f "names rows of %s (REFERENCES)" __sq_foreign_wrong end
                                        end
                                    end
                                end
                            end
                            f.next@ f!
                        end
                    end
                end
            end
        end
    end
end

# Takes a table with its rows and indexes out of the file.  Its pages are used
# again.  (No walk may be on it.)
[*, db:Sqlite | name:str] -> [*]
word sq_drop_table
    let db:Sqlite name:str in
        db __sq_enter let auto in
            defer on-failure db auto __sq_failed end
            db __sq_writer db name _sq_find_table let w:_SqWriter t:SqTable in
                db t __sq_writable
                name "sqlite_sequence" streq_ci if db.path@ SQ_MISUSE "sqlite_sequence is SQLite's own: it stays" str_copy _sq_fail end
                db.foreign_keys@ if w t __sq_nobody_names end
                t.auto@ if w t __sq_counted drop w t __sq_counted_in _sq_leave else 0 end let at_ in
                    1 w.changing!
                    at_ if w w.counted@ at_ 0 as SqValues __sq_delete drop end
                end
                w __sq_targets_drop
                t sq_index_count for i in db t i sq_index_at SqIndex.root@ 1 0 __sq_tree_give end
                db t.root@ t.keyed@ 0 __sq_tree_give
                w 2 t.name@ __sq_schema_drop
                w __sq_schema_changed
            end
            db auto __sq_leave
        end
    end
end

# Adds a column after the last one: what stands for it in a CREATE TABLE
# (`about TEXT NOT NULL DEFAULT ''`).  The rows that are there have its
# default; so it must have one that is a constant when it is NOT NULL, and it can be
# no key and not UNIQUE.
[*, db:Sqlite, table:str | column:str] -> [*]
word sq_add_column
    let db:Sqlite name:str column:str in
        db __sq_enter let auto in
            defer on-failure db auto __sq_failed end
            db __sq_writer db name _sq_find_table let w:_SqWriter t:SqTable in
                db t __sq_writable
                t.sql@ let old:str in
                    w.text@ strbuf_reset old.ptr t.columns_end@ strbuf_append ", " strbuf_append column strbuf_append
                    old.ptr t.columns_end@ + old.len t.columns_end@ - strbuf_append w.text!
                    w.arena@ w.text@ strbuf_str arena_strdup
                end
                let sql:str in
                    w.arena@ sql 4 _sq_table_read let new:SqTable in
                        defer new _sq_table_lists_free end
                        new.problem@ nip if db.path@ SQ_MISUSE new.problem@ "the column is not understood: %s" sprintf _sq_fail end
                        new sq_column_count t sq_column_count 1 + != or-if new.columns_end@ t.columns_end@ - column rtrim nip 2 + != end if db.path@ SQ_MISUSE "this is not one column" str_copy _sq_fail end
                        new new sq_column_count 1 - sq_column_at let c:SqColumn in
                            t c.name@ sq_column 0 >= if db.path@ SQ_CONSTRAINT t.name@ c.name@ "%s has a column %s already" sprintf _sq_fail end
                            c.primary@ new.uniques@ da_len t.uniques@ da_len != or if db.path@ SQ_UNSUPPORTED c.name@ "%s: a column that is added is no key and not UNIQUE" sprintf _sq_fail end
                            c.computed@ SqComputed.no != new.checks@ t.checks@ != or if db.path@ SQ_UNSUPPORTED c.name@ "%s: a column that is added is not computed and has no CHECK" sprintf _sq_fail end
                            c.default_known@ not c.has_default@ and if db.path@ SQ_UNSUPPORTED c.name@ "%s: the default of a column that is added is a constant" sprintf _sq_fail end
                            c.not_null@ and-if c.has_default@ not c.default.kind@ SqKind.null == or end if
                                db.path@ SQ_CONSTRAINT c.name@ "%s: a column that is added and NOT NULL needs a default" sprintf _sq_fail
                            end
                        end
                    end
                    w __sq_targets_drop
                    0 let row in
                        db db.schema@ 0 as SqIndex _sq_rows_make let c:SqRows in
                            defer c _sq_rows_end end
                            while c sq_next do c 1 sq_text t.name@ streq_ci c 0 sq_text "table" streq and if c.rowid@ row! break end end
                        end
                        sq_values_new let vs:SqValues in
                            defer vs sq_values_free end
                            4 for vs sq_add_keep end  vs sql sq_add_text
                            1 w.changing!
                            w db.schema@ row 0 as SqValues vs __sq_update drop
                        end
                    end
                    w __sq_schema_changed
                end
            end
            db auto __sq_leave
        end
    end
end

# Takes an index out of the file.  (Not one that a UNIQUE or a PRIMARY KEY
# made; and no walk may be on it.)
[*, db:Sqlite | name:str] -> [*]
word sq_drop_index
    let db:Sqlite name:str in
        db __sq_enter let auto in
            defer on-failure db auto __sq_failed end
            db __sq_writer db name sq_index let w:_SqWriter ix:SqIndex in
                ix.sql@ nip 0 == if db.path@ SQ_MISUSE name "the index %s is its table's: a UNIQUE or PRIMARY KEY has it" sprintf _sq_fail end
                w __sq_targets_drop
                1 w.changing!
                db ix.root@ 1 0 __sq_tree_give
                w 1 ix.name@ __sq_schema_drop
                w __sq_schema_changed
            end
            db auto __sq_leave
        end
    end
end

# ---------------------------------------------------------------------------
#  Opening
# ---------------------------------------------------------------------------

# Before the file is closed: an open transaction is undone.
[* | db:Sqlite] -> [*]
word __sq_finish
    let db:Sqlite in
        db.writer@ as _SqWriter let w:_SqWriter in
            w.open@ if db sq_rollback end
            w __sq_targets_drop  w.targets@ da_free  w.parents@ da_free  w.dirty@ da_free  w.arena@ arena_free
            w.row@ sq_values_free  w.old@ sq_values_free  w.named@ sq_values_free  w.text@ strbuf_free
            w.keys@ sq_values_free  w.key_text@ strbuf_free  w.key_text2@ strbuf_free
            w hfree
            0 db.writer!
        end
    end
end

[*, path:str | make:bool] -> [* | db:Sqlite]
word __sq_open
    let path:str make in
        path O_RDWR O_CLOEXEC bor make if O_CREAT bor end 0x1a4 _sq_open_file let fd in
            fd 0 < if path fd fd as Err strerror "cannot open it for writing: %s" sprintf _sq_fail end
            fd as Fd path _sq_new _SqWriter.size halloc as _SqWriter let db:Sqlite w:_SqWriter in
                w _SqWriter.size memzero
                db w.db!  w db.writer!
                16 da_new w.dirty!  4 da_new w.targets!  4 da_new w.parents!  65536 arena_new_heap w.arena!
                sq_values_new w.row!  sq_values_new w.old!  sq_values_new w.named!  64 strbuf_new w.text!
                sq_values_new w.keys!  64 strbuf_new w.key_text!  64 strbuf_new w.key_text2!
                fd syscall.getpid 32 shl bxor 1 clock_read bxor bxor w.nonce!
                &__sq_undo db.undo!  &__sq_finish db.finish!
                defer on-failure db sq_close end
                db sq_hold db sq_release
                db
            end
        end
    end
end

# Opens a database file for reading and writing.  When a program was stopped
# while it wrote to the file, the half change is undone.
[*, path:ptr | len:int] -> [* | db:Sqlite]
word sq_open_write 0 __sq_open end
must-use

# The same, and makes an empty file when there is none.  (Before its first
# table `n db.page_size!` sets the size of its pages, 512 to 65536, a power
# of two; it is 4096.)
[*, path:ptr | len:int] -> [* | db:Sqlite]
word sq_create 1 __sq_open end
must-use

# Why the table is not written to: "has triggers", "is a view", "is in a file
# in WAL mode"; "" when it is.  The file may be open for reading only.
[*, db:Sqlite | table:str] -> [* | why:str]
word sq_refusal
    let db:Sqlite name:str in
        db sq_hold
        defer db sq_release end
        db name _sq_find_table let t:SqTable in
            t.form@ SqForm.view == if "is a view" ret end
            t.form@ SqForm.virtual == if "is a virtual table" ret end
            t.problem@ nip if "is made by a statement that is not understood" ret end
            db.wal@ if "is in a file in WAL mode" ret end
            db.head.addr 52 + be32@ if "is in a file with auto_vacuum" ret end
            t __sq_why_not
        end
    end
end

# Copies the database to that path while others go on reading it, and it is in use here:
# what is in the file now, as a whole.  Who writes waits until it is done.  A file
# that is there is replaced once the copy is whole and on the disk.  Not in a transaction.
[*, db:Sqlite | path:str] -> [*]
word sq_backup
    let db:Sqlite path:str in
        db sq_begin
        defer db sq_rollback end
        path ".new" str_cat 1048576 halloc let new:str buf in
            defer buf hfree new str_free end
            new 0o600 _sq_make let to in
                to 0 < if new to "cannot be made" str_copy _sq_fail end
                defer to as Fd close ignore end
                defer on-failure new _sq_remove drop end
                # (by db's own descriptor: a second one of the file, closed, would end its locks)
                0 0 let at bad in
                    begin
                        db.fd@ buf 1048576 at syscall.pread64 let n in
                            n EINTR neg == if continue end
                            n 0 < if db.path@ n "cannot be read" str_copy _sq_fail end
                            n 0 == if break end
                            to as Fd buf n at _sq_put bad!
                            bad if new bad "cannot be written" str_copy _sq_fail end
                            n at+!
                        end
                    again
                    to as Fd _sq_sync bad!
                    bad if new bad "cannot be written" str_copy _sq_fail end
                    path str_copy let z:str in new.ptr z.ptr syscall.rename bad! z str_free end
                    bad if path bad "cannot be replaced" str_copy _sq_fail end
                    path _sq_sync_dir
                end
            end
        end
    end
end

# Do not wait for the disk from here on: many times faster for small
# transactions.  A program that is stopped still leaves the file whole; a
# power cut can damage it.
[* | db:Sqlite] -> [*]
word sq_no_sync let db:Sqlite in db __sq_writer let w:_SqWriter in 1 w.unsynced! end end end

# Wait for the disk as SQLite does with synchronous=FULL, its default: once
# less for each commit, not for the directory that the journal is gone from.
# The file is whole after a power cut all the same, but the cut can undo the
# last commit, though sq_commit had returned.
[* | db:Sqlite] -> [*]
word sq_full_sync let db:Sqlite in db __sq_writer let w:_SqWriter in 2 w.unsynced! end end end

# ---------------------------------------------------------------------------
#  The blocks
# ---------------------------------------------------------------------------

# A row by its columns' names: none is given yet.
[*, db:Sqlite | table:str] -> [*]
word _sq_row_begin
    let db:Sqlite name:str in
        db __sq_writer let w:_SqWriter in
            # (the tables as they are: a file that nobody holds may have others)
            db sq_hold
            defer db sq_release end
            db name _sq_find_table w.named_table!
            w w.named_table@ __sq_target drop
            w.named@ sq_values_clear
            w.named@ w.named_table@ sq_column_count __sq_keep
        end
    end
end

[*, db:Sqlite, col:str, kind:SqKind, v:any | n:int] -> [*]
word __sq_row_value
    let db:Sqlite col:str kind:SqKind v n in
        db __sq_writer let w:_SqWriter in
            w.named_table@ let t:SqTable in
                t col sq_column let i in
                    i 0 < if db.path@ SQ_NOT_FOUND t.name@ col "the table %s has no column %s" sprintf _sq_fail end
                    w.named@ let vs:SqValues in
                        vs.items@ i SqValue.size * + as SqValue let e:SqValue in
                            kind SqKind.text >= if
                                vs.bytes@ strbuf_len  vs.bytes@ v as ptr n strbuf_append drop  v!
                            end
                            kind e.kind!  v e.v!  n e.n!
                        end
                    end
                end
            end
        end
    end
end

[*, db:Sqlite, col:str | int] -> [*]
word _sq_row_int let x in SqKind.int x 0 __sq_row_value end end

[*, db:Sqlite, col:str | float] -> [*]
word _sq_row_float let x:float in SqKind.real x as int 0 __sq_row_value end end

[*, db:Sqlite, col:str | s:str] -> [*]
word _sq_row_str let s:str in SqKind.text s.ptr as int s.len __sq_row_value end end

[*, db:Sqlite, col:str | s:str] -> [*]
word _sq_row_blob let s:str in SqKind.blob s.ptr as int s.len __sq_row_value end end

[*, db:Sqlite | table:str] -> [* | rowid:int]
word _sq_row_insert let db:Sqlite name:str in db name db __sq_writer _SqWriter.named@ sq_insert end end

[*, db:Sqlite, table:str | rowid:int] -> [* | there:bool]
word _sq_row_update let db:Sqlite name:str rowid in db name rowid db __sq_writer _SqWriter.named@ sq_update end end

# Reads what stands between the word and its `in`: NAME:KIND ...
[* | tpl:any] -> [*, columns:any | kinds:any]
word __sq-columns
    list-new list-new let tpl cols kinds in
        begin
            ct-parser-eof? if "[sq-row-invalid] '" tpl token-lexeme string-append "' without 'in': write it as NAME:KIND ... in VALUES end" string-append ct-parser-error end
            ct-parser-consume let tok in
                tok token-lexeme let s in
                    s "in" string-equal? if break end
                    s ":" string-split let parts in
                        parts list-length 2 == and-if parts 0 list-get identifier? "int float str blob" " " string-split parts 1 list-get list-contains? and end not if
                            "[sq-row-invalid] " tpl token-lexeme string-append ": '" string-append s string-append "' is no NAME:KIND (the kinds: int, float, str, blob)" string-append ct-parser-error
                        end
                        cols tok parts 0 list-get token-with-lexeme list-append cols!
                        kinds parts 1 list-get list-append kinds!
                    end
                end
            end
        again
        cols list-length 0 == if "[sq-row-invalid] '" tpl token-lexeme string-append "' without a column" string-append ct-parser-error end
        cols kinds
    end
end
compile-only

# Compiles sq-insert or sq-update.
[*, tpl:any | update:bool] -> [*]
word __sq-row
    let tpl update in
        tpl __sq-columns let cols kinds in
            ct-parser-collect-block not if drop "[sq-row-invalid] '" tpl token-lexeme string-append "' without 'end'" string-append ct-parser-error end
            let body in
                `let __sq_db:Sqlite __sq_name:str` emit
                update if `__sq_id` emit end
                `in` emit
                body list>syntax emit
                `let` emit
                cols list-length for i in
                    `$( tpl "__sq_value_" i int>string string-append kinds i list-get let kind in
                        kind "int" string-equal? if ":int" elif kind "float" string-equal? if ":float" else ":str" end end
                        string-append token-with-lexeme )` emit
                end
                `in __sq_db __sq_name _sq_row_begin` emit
                cols list-length for i in
                    cols i list-get let col in
                        `__sq_db $( col "\"" col token-lexeme string-append "\"" string-append token-with-lexeme )
                            $( tpl "__sq_value_" i int>string string-append token-with-lexeme )
                            $( tpl "_sq_row_" kinds i list-get string-append token-with-lexeme )` emit
                    end
                end
                update if `__sq_db __sq_name __sq_id _sq_row_update end end` emit
                else `__sq_db __sq_name _sq_row_insert end end` emit end
            end
        end
    end
end
compile-only

# `db "log" sq-insert time:int text:str in VALUES end` adds a row with the
# values that the block leaves for these columns, in this order (kinds: int,
# float, str, blob), and the defaults for the others.  Leaves its rowid.
[*] -> [*]
word sq-insert ct-parser-current 0 __sq-row end
immediate
compile-only

# `db "log" 5 sq-update text:str in VALUES end` changes these columns of the
# row 5.  Leaves 0 when there is no such row.
[*] -> [*]
word sq-update ct-parser-current 1 __sq-row end
immediate
compile-only

# A transaction's block begins: 1 when it is in another one, whose part it is then.
[* | db:Sqlite] -> [* | inner:int]
word _sq_scope_begin
    let db:Sqlite in
        db.writer@ if db.writer@ as _SqWriter _SqWriter.open@ if 1 ret end end
        db sq_begin 0
    end
end

# It is left; inner is 2 when it was an inner one that came to its end.  Else it is undone, and with
# an inner one all of the outer one will be.
[*, db:Sqlite | inner:int] -> [*]
word _sq_scope_end
    let db:Sqlite inner in
        db.writer@ 0 == inner 2 == or if ret end
        db.writer@ as _SqWriter let w:_SqWriter in
            w.open@ if inner if 2 w.broken! else db sq_rollback end end
        end
    end
end

# `db sq-transaction BODY end`: what BODY writes is in the file as a whole
# when it comes to its end.  When it is left before, by ret, break or a throw,
# nothing of it is.  One in another, in a word that BODY calls for instance, is a part of
# that one: it is in the file when the outer one is.
[*] -> [*]
word sq-transaction
    ct-parser-collect-block not if drop "[sq-transaction-invalid] 'sq-transaction' without 'end'" ct-parser-error end
    let body in
        `dup _sq_scope_begin let __sq_tx:Sqlite __sq_inner in defer __sq_tx __sq_inner _sq_scope_end end` emit
        body list>syntax emit
        `__sq_inner if 2 __sq_inner! else __sq_tx sq_commit end end` emit
    end
end
immediate
compile-only

[*] -> [*]
word __sq-write-register
    "sq-insert" ct-parser-register-block-opener
    "sq-update" ct-parser-register-block-opener
    "sq-transaction" ct-parser-register-block-opener
end
compile-only
compile-time __sq-write-register
