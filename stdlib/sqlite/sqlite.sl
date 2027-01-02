# sqlite/sqlite - SQLite database files (version 3), read without SQLite's library;
# sqlite/write.sl writes them
#
#   import sqlite/sqlite.sl
#
#   "shop.db" sq_open let db:Sqlite in
#       defer db sq_close end
#       db "users" sq_rows sq-each name:str age:int in    # every row of the table
#           name write_buf ": " write_buf age puti cr
#       end
#       db "users" 5 sq_row sq-each name:str in name puts end         # the row 5
#       db "users_name" "Bob" sq_where_text sq-each age:int in ... end   # by an index
#   end
#
# A walk (SqRows) goes over the rows of a table, one at a time: sq_rows,
# sq_rows_by (in the order of an index), sq_row and sq_where_... make one.
# `sq-each NAME:KIND ... in BODY end` runs its body for each row, the columns
# of these names as locals, and frees the walk however the body is left.  By
# hand it is
#
#   db "users" sq_rows let c:SqRows in
#       while c sq_next do c 1 sq_text puts end      # column 1, from 0
#       c sq_rows_free
#   end
#
# Limits are set before the first sq_next: `c key sq_only`, `sq_from`,
# `sq_to`, with a list of values (SqValues) for the first columns of the
# index, and `c sq_reverse` for the other direction.  Each leaves c.  After
# `c sq_rewind` other limits can be set: to look for many keys, do that with
# one walk (of a table: `c rowid sq_find`), which finds the next from where it
# is.
#
# ERRORS ARE THROWN (except.sl): an error record with one of the codes below
# or the system's (-ENOENT), and a text that says which file and where.  Any read
# of a value can come upon a damaged page, and a result that says so in
# `while c sq_next do` would be overlooked.  Nothing in a file, however
# damaged, makes a read go outside of it or go on for ever.
#
# LOCKS.  The file has SQLite's read lock from the first walk that is open to
# the last that is freed (or from sq_hold to sq_release).  In that time it
# does not change: SQLite and this library can read it too, but a program
# that writes waits at its commit, or gets "database is locked" when it does
# not want to wait.  So free a walk when it is done.  A file in WAL mode is
# written on meanwhile; the walk shows it as it was at the start.  A program
# can change a table (sqlite/write.sl) that it walks over: the next sq_next
# looks for the row after this one in what is there then.
#
# What it reads: all page sizes, encodings (texts are always UTF-8 here),
# tables WITHOUT ROWID, columns added later, a WAL file beside the database.
# A computed column that is not stored (GENERATED ... VIRTUAL) has no value
# in the file: reading it is an error.  Views and virtual tables have no rows
# there.  There is no SQL.
#
# sqlite/sql.sl has the structs that say what is in the file (SqTable,
# SqColumn, SqIndex).

import ../stdlib.sl
import ../core/linux.sl
import ../errno.sl
import ../except.sl
import ../fmt.sl
import ../hashmap.sl
import ../arr.sl
import ../blk.sl
import ../lang/on_failure.sl
import sql.sl
import ../lang/short_circuit.sl
import ../lang/is.sl

const SQ_NOT_A_DATABASE -1001   # the file is something else
const SQ_DAMAGED -1002          # it does not hold together
const SQ_LOCKED -1003           # another program has it, for longer than db.wait
const SQ_HOT_JOURNAL -1004      # a program was stopped while it wrote
const SQ_UNSUPPORTED -1005      # something this library does not do
const SQ_NOT_FOUND -1006        # no table, index or column of that name
const SQ_MISUSE -1007           # a word used where it cannot be
const SQ_CONSTRAINT -1008       # a row that the table does not allow (sqlite/write.sl)
const SQ_FULL -1009             # no rowid is left

const _SQ_PENDING 0x40000000    # the bytes that are locked
const _SQ_RESERVED 0x40000001
const _SQ_SHARED 0x40000002     # and 509 after it

const _SQ_DEEP 20               # the levels a tree may have

# A page in memory.  Its bytes follow it, and 32 zeros after them, so that a
# number that begins in the page can be read before its end is checked.
struct SqPage
    field data ptr
    field number i64
    field piece SqPiece*        # the memory it is in
    field refs i64              # how many use it now
    field chain SqPage*         # the next of the same hash
    field newer SqPage*         # those that can be forgotten, by age
    field older SqPage*
    field aged i64              # 1: it is one of those
    field again i64             # 1: it was used since it came there
    field kind i64              # of a tree: 2, 5 (inner), 10, 13 (leaf); 0: not looked at yet
    field cells i64             # how many it has
    field table ptr             # where their offsets are
    field right i64             # the last child of an inner page
    # (sqlite/write.sl's)
    field free i64              # the bytes that are free in it and 1; 0: not counted yet
    field dirty i64             # 1: it is changed, and not in the file yet
    field before ptr            # what the file has, once it is changed
    field orphan i64            # 1: a walk's, of a page that was changed since
end

# Memory for pages is taken in pieces of many: a new one has twice the pages
# of the one before, up to 2 MB (so big that the system can map it at once).
struct SqPiece
    field prev SqPiece*         # those with room
    field next SqPiece*
    field bytes i64             # how long it is, with this
    field used i64              # the pages of it that are used
    field each i64              # how long the memory of one is
    field freed ptr             # those given back, chained by their first cell
    field fresh ptr             # what was never used
    field stop ptr
end

struct Sqlite
    field path str
    field fd Fd
    field wait i64              # how long to wait for a lock, in milliseconds
    field cache i64             # how many bytes of pages to keep
    field page_size i64
    field usable i64            # without the bytes reserved at its end
    field pages i64             # how many the file has
    field encoding i64          # 1: UTF-8, 2, 3: UTF-16, the low or the high byte first
    field format i64
    field change i64            # the counter that says the file changed
    field cookie i64            # and the one for its tables
    field user_version i64
    field application i64
    field wal i64               # 1: it is in WAL mode
    field tables List(SqTable)  # a da of SqTables
    # the rest is the library's own
    field tables_named SqTable* 256     # the first of those whose names have a number (_sq_name_place)
    field indexes_named SqIndex* 256
    field holds i64
    field locked i64            # 1: it has the read lock
    field arena ptr
    field schema SqTable*       # the table that lists them
    field schemas ptr           # a da: the arenas and the tables from before a change
    field walks i64             # those that are not freed
    field head u8 104           # the file's header
    field seen u8 40            # and what of it tells a change
    field buckets ptr
    field bucket_count i64
    field kept i64              # the pages in memory
    field newest SqPage*
    field oldest SqPage*
    field idle i64              # and how many they are
    field pieces SqPiece*       # the memory for pages that has room
    field piece_next i64        # how many bytes the next one gets
    field spare SqRows*         # walks that ended, for the next ones (chained by own)
    field spares i64
    field spare_keys SqValues* 4 # keys that are not used now
    field spare_count i64
    field near SqIndex*         # the index looked for last
    field parts u8 512          # where several pages are read to at once (iovecs)
    field run ptr               # room for what is read or written at once, or 0
    field text ptr              # a strbuf and a value for what is made on the way
    field one SqValue
    field lock_cells i64 4
    field wal_fd Fd
    field shm_fd Fd
    field shm_made i64
    field frames ptr            # a map: page -> frame of the WAL
    field wal_head u8 136
    field wal_seen u8 48
    # (sqlite/write.sl's)
    field writer ptr
    field undo ptr(db:Sqlite -> )         # undoes the change of a journal
    field finish ptr(... -> ...)       # the same shape: before the file is closed
    field writes i64            # counts the changes: a walk looks for its place anew
    field sort_room i64         # how many bytes of rows an index is sorted in
    field foreign_keys i64      # 1: REFERENCES are checked
    # (sqlite/select.sl's)
    field statements ptr        # those that are kept for the next time
    field statement_next i64
    field statements_end ptr(db:Sqlite -> )    # frees them
end

# A list of values: a key to look for, or a new row.
struct SqValues
    field count i64
    field room i64
    field items ptr             # SqValues; a text's v is its place in bytes
    field bytes ptr             # a strbuf
end

struct SqRows
    field db Sqlite*
    field table SqTable*
    field index SqIndex*        # the index it goes by, or 0
    field root i64
    field keyed i64             # 1: its tree is an index's
    field state i64             # 0: before the first row, 1: on one, 2: after the last
    field backwards i64
    field from SqValues*        # limits, or 0
    field to SqValues*
    field strict i64            # 1: the rows that have `from` itself are left out, 2: those that have `to`, 3: both
    field low i64               # the same for rowids
    field high i64
    field none i64              # 1: the limits leave nothing
    field depth i64             # the level it is on, -1: nowhere
    field page SqPage* 20
    field at i64 20
    field ahead i64             # how many pages the next look ahead reads
    field visits i64            # the pages it went down to
    field writes i64            # db.writes when it did
    field stays i64             # 1: a reader's, that looks for the next row from where it is
    field inside SqPage*        # all of this leaf is within the limit at the far end
    field passed i64            # how many rows of the leaf were looked at for that
    # the row it is on
    field rowid i64
    field rec ptr               # its record,
    field total i64             # so long,
    field have i64              # so much of it at rec
    field more i64              # the page with the rest
    field big ptr               # a record that is on several pages
    field big_room i64
    field parsed i64            # the values whose places are known
    field head_at i64
    field head_end i64
    field body_at i64
    field types ptr
    field places ptr
    field width i64
    field own SqRows*           # an index's walk: the rows of its table
    field own_on i64            # 1: it is on this row
    field own_key SqValues*     # (what it is looked for by, in a table WITHOUT ROWID)
    field texts ptr             # a da of texts made for this row
    # the value read last
    field value SqValue
    field raw i64               # 1: its text is in the file's encoding
    field want i64              # so many bytes of a text or blob are enough; 0: all
    field other SqValue         # (what it is compared with)
    field first SqValue         # (the first of a key it looks for)
    field edge SqValue          # (the first of the limit at its far end)
    field edged i64             # 1: that decides most rows, 3, 4 (DESC): it is an integer and
                                # all of the limit, 2: it does not, 0: not looked at yet
    field bytes ptr             # (a strbuf, for texts made of others)
end

# ---------------------------------------------------------------------------
#  Errors
# ---------------------------------------------------------------------------

# Throws an error with the code and "path: msg"; msg is a new string.
[*, path:str, code:int | msg:str] -> [*]
word _sq_fail
    let path:str code msg:str in
        path msg "%s: %s" sprintf let s:str in
            code s err_copy
            s str_free msg str_free
        end
    end
    throw
end
noreturn noinline

[*, db:Sqlite | msg:str] -> [*]
word _sq_damaged
    let db:Sqlite msg:str in db.path@ SQ_DAMAGED msg "damaged: %s" sprintf msg str_free _sq_fail end
end
noreturn noinline

[*, db:Sqlite, number:any | what:str] -> [*]
word _sq_page_damaged
    let db:Sqlite n what:str in db n what "page %d: %s" sprintf _sq_damaged end
end
noreturn noinline

# Throws a system call's error.
[*, db:Sqlite, code:int | what:str] -> [*]
word _sq_io
    let db:Sqlite code what:str in db.path@ code what code as Err strerror "%s: %s" sprintf _sq_fail end
end
noreturn noinline

# ---------------------------------------------------------------------------
#  Numbers
# ---------------------------------------------------------------------------

# One of several bytes.
[*, p:ptr | first:int] -> [*, int | p:ptr]
word _sq_varint_long
    let p x in
        x 127 band x!
        7 for i in
            p i 1 + + u8@ let b in
                x 7 shl b 127 band bor x!
                b 128 < if x p i 2 + + ret end
            end
        end
        x 8 shl p 8 + u8@ bor p 9 +
    end
end

# The number at p, of 1 to 9 bytes, and what is after it.
[* | p:ptr] -> [*, int | p:ptr]
word _sq_varint
    let p in p u8@ let x in x 128 < if x p 1 + else p x _sq_varint_long end end end
end
wrapping

# Reads n bytes at off: how many there are, or an error.
[*, fd:Fd, buf:ptr, n:int | off:int] -> [* | got:int]
word _sq_pread
    0 let fd buf n off got in
        while got n < do
            fd buf got + n got - off got + syscall.pread64 let k in
                k EINTR neg == if continue end
                k 0 < if k ret end
                k 0 == if break end
                k got+!
            end
        end
        got
    end
end

# The same of a file whose end says something: an error is thrown, not taken for it.
[*, db:Sqlite, fd:Fd, buf:ptr, n:int, off:int | what:str] -> [* | got:int]
word _sq_pread_sure
    let db:Sqlite fd buf n off what:str in
        fd buf n off _sq_pread let got in
            got 0 < if db got what _sq_io end
            got
        end
    end
end

# ---------------------------------------------------------------------------
#  Locks
# ---------------------------------------------------------------------------

# Locks these bytes (0: to read, 1: to write, 2: unlocks them).  The error is
# -EAGAIN when another has them.  The lock is the open
# file's, not the process's: closing another descriptor of the file does not
# end it, and two Sqlites of one program see each other's.
[*, db:Sqlite, fd:Fd, type:int, start:int | len:int] -> [* | err:Err]
word _sq_lock
    let db:Sqlite fd type start len in
        db.lock_cells.addr let l in
            l type !  l 8 + start !  l 16 + len !  l 24 + 0 !
            begin
                fd 37 l syscall.fcntl let r in       # F_OFD_SETLK
                    r EINTR neg == if continue end
                    r EINVAL neg == if fd 6 l syscall.fcntl r! end
                    r EACCES neg == if EAGAIN neg r! end
                    r ret
                end
            again
        end
    end
end

# Who else has a lock on the byte: 0 a reader, 1 a writer, 2 nobody.
[*, db:Sqlite, fd:Fd | start:int] -> [* | type:int]
word _sq_lock_taken?
    let db:Sqlite fd start in
        db.lock_cells.addr let l in
            l 1 !  l 8 + start !  l 16 + 1 !  l 24 + 0 !
            fd 36 l syscall.fcntl EINVAL neg == if fd 5 l syscall.fcntl drop end
            l u16@
        end
    end
end

# Milliseconds of a clock that nobody sets.
[*] -> [* | ms:int]
word _sq_now 1 clock_read 1000000 / swap 1000 * + end

[* | ms:int] -> [*]
word _sq_sleep
    16 halloc let ms t in
        t ms 1000 / !  t 8 + ms 1000 % 1000000 * !
        t 0 syscall.nanosleep drop
        t hfree
    end
end

# The same, trying again for as long as db.wait says.
[*, db:Sqlite, fd:Fd, type:int, start:int | len:int] -> [* | err:Err]
word _sq_lock_wait
    1 _sq_now let db:Sqlite fd type start len pause begun in
        begin
            db fd type start len _sq_lock let r in
                r EAGAIN neg != if r ret end
                _sq_now begun - db.wait@ >= if r ret end
            end
            pause _sq_sleep  pause 2 * 25 min pause!
        again
    end
end

[*, db:Sqlite | err:int] -> [*]
word _sq_locked_out
    let db:Sqlite err in
        err EAGAIN neg == if db.path@ SQ_LOCKED "locked by another program that writes" str_copy _sq_fail end
        db err "cannot lock it" _sq_io
    end
end
noreturn noinline

# Gives the read lock back.
[* | db:Sqlite] -> [*]
word _sq_unlock
    let db:Sqlite in
        db.locked@ if db db.fd@ 2 _SQ_PENDING 512 _sq_lock drop 0 db.locked! end
    end
end

# Takes the read lock: a writer that waits for its turn (it has the pending
# byte) goes first.
[* | db:Sqlite] -> [*]
word _sq_lock_shared
    let db:Sqlite in
        db.locked@ if ret end
        db db.fd@ 0 _SQ_PENDING 1 _sq_lock_wait let r in r 0 < if db r _sq_locked_out end end
        db db.fd@ 0 _SQ_SHARED 510 _sq_lock_wait let r in
            db db.fd@ 2 _SQ_PENDING 1 _sq_lock drop
            r 0 < if db r _sq_locked_out end
        end
        1 db.locked!
    end
end

# ---------------------------------------------------------------------------
#  Pages in memory
# ---------------------------------------------------------------------------

[* | db:Sqlite] -> [* | bytes:int]
word _sq_page_room Sqlite.page_size@ SqPage.size + 32 + end

# A page stays where it is among the aged ones when it is used again: that is
# only noted, and looked at when room is needed.  (Else each use would touch
# its neighbours too.)

const _SQ_PIECE_MOST 2097152

# It has no room (or is gone).
[*, db:Sqlite | m:SqPiece] -> [*]
word __sq_piece_out
    let db:Sqlite m:SqPiece in
        m.prev@ if m.prev@ m.next@ SqPiece.next! else m.next@ db.pieces! end
        m.next@ if m.next@ m.prev@ SqPiece.prev! end
    end
end

[*, db:Sqlite | m:SqPiece] -> [*]
word __sq_piece_in
    let db:Sqlite m:SqPiece in
        0 m.prev!  db.pieces@ m.next!
        db.pieces@ if db.pieces@ m SqPiece.prev! end
        m db.pieces!
    end
end

[* | db:Sqlite] -> [*]
word __sq_piece_new
    let db:Sqlite in
        db.piece_next@ db _sq_page_room 16 * SqPiece.size + max _SQ_PIECE_MOST min db _sq_page_room 4 * SqPiece.size + max 4095 + -4096 band let size in
            size 2 * _SQ_PIECE_MOST min db.piece_next!
            size map_alloc as SqPiece let m:SqPiece in
                # (large pages, where the system has them for who asks: 14)
                size _SQ_PIECE_MOST >= if m size 14 syscall.madvise drop end
                size m.bytes!  db _sq_page_room m.each!  m SqPiece.size + m.fresh!  m size + m.stop!
                db m __sq_piece_in
            end
        end
    end
end

# Memory for a page: only p.piece is set.
[* | db:Sqlite] -> [* | p:SqPage]
word _sq_room_take
    let db:Sqlite in
ifdef __L2_CHECK_MEMORY
        db _sq_page_room blk_alloc as SqPage
elsedef
        # (before the first page is read the size of the pages can change)
        db.pieces@ if db.pieces@ SqPiece.each@ db _sq_page_room != else 1 end if db __sq_piece_new end
        db.pieces@ db _sq_page_room let m:SqPiece size in
            1 m.used+!
            m.freed@ let p in
                p if p @ m.freed! else m.fresh@ p!  p size + m.fresh! end
                m.freed@ 0 == m.fresh@ size + m.stop@ u> and if db m __sq_piece_out end
                p m SqPage.piece!
                p as SqPage
            end
        end
endif
    end
end

# Gives it back.
[*, db:Sqlite | p:SqPage] -> [*]
word _sq_room_give
    let db:Sqlite p:SqPage in
ifdef __L2_CHECK_MEMORY
        p db _sq_page_room blk_free
elsedef
        p.piece@ let m:SqPiece in
            m.freed@ 0 == m.fresh@ m.each@ + m.stop@ u> and if db m __sq_piece_in end
            p m.freed@ !  p m.freed!
            -1 m.used+!
            # (one that is empty stays for the next page)
            m.used@ 0 == m.next@ m.prev@ or 0 != and if db m __sq_piece_out m m.bytes@ map_free end
        end
endif
    end
end

# Nobody uses the page now: it is the newest of those.
[*, db:Sqlite | p:SqPage] -> [*]
word _sq_age_in
    let db:Sqlite p:SqPage in
        1 p.aged!  0 p.again!  1 db.idle+!
        0 p.newer!  db.newest@ p.older!
        db.newest@ if db.newest@ p SqPage.newer! else p db.oldest! end
        p db.newest!
    end
end

[*, db:Sqlite | p:SqPage] -> [*]
word _sq_age_out
    let db:Sqlite p:SqPage in
        0 p.aged!  -1 db.idle+!
        p.newer@ if p.newer@ p.older@ SqPage.older! else p.older@ db.newest! end
        p.older@ if p.older@ p.newer@ SqPage.newer! else p.newer@ db.oldest! end
    end
end

# Takes the page out of the table of pages.
[*, db:Sqlite | p:SqPage] -> [*]
word _sq_unchain
    let db:Sqlite p:SqPage in
        db.buckets@ p.number@ db.bucket_count@ 1 - band 8 * + let at in
            at @ p == if at p.chain@ ! ret end
            at @ as SqPage let q:SqPage in
                while q.chain@ p != do q.chain@ q! end
                p.chain@ q.chain!
            end
        end
    end
end

# Frees a page that nobody uses.
[*, db:Sqlite | p:SqPage] -> [*]
word _sq_page_forget
    let db:Sqlite p:SqPage in
        p.aged@ if db p _sq_age_out end  db p _sq_unchain
        -1 db.kept+!
        db p _sq_room_give
    end
end

# Forgets the pages (those of the file before it changed).
[* | db:Sqlite] -> [*]
word _sq_cache_drop
    let db:Sqlite in
        while db.oldest@ do
            db.oldest@ let p:SqPage in
                p.refs@ p.dirty@ bor if db p _sq_age_out else db p _sq_page_forget end
            end
        end
    end
end

# Forgets pages, the oldest first, until no more than that are kept or all
# others are used.  A quarter of it is for pages that are not changed, however
# many a transaction has changed: else each would be read again and again.
[*, db:Sqlite | bytes:int] -> [*]
word _sq_cache_trim
    let db:Sqlite room in
        while db.kept@ db.page_size@ * room > db.idle@ db.page_size@ * room 4 / 0 max > and do
            db.oldest@ let p:SqPage in
                p.refs@ p.dirty@ bor if db p _sq_age_out
                elif p.again@ if db p _sq_age_out db p _sq_age_in
                else db p _sq_page_forget end
            end
        end
    end
end

[* | db:Sqlite] -> [*]
word __sq_chains_grow
    let db:Sqlite in
        db.buckets@ db.bucket_count@ let old n in
            n 4 * db.bucket_count!
            db.bucket_count@ 8 * blk_alloc0 db.buckets!
            n for i in
                old i 8 * + @ as SqPage let p:SqPage in
                    while p do
                        p.chain@ let after:SqPage in
                            db.buckets@ p.number@ db.bucket_count@ 1 - band 8 * + let at in at @ p.chain!  at p ! end
                            after p!
                        end
                    end
                end
            end
            old n 8 * blk_free
        end
    end
end

# Room for page n in memory, used once; what is in it is not set.
[*, db:Sqlite | n:int] -> [* | p:SqPage]
word _sq_page_new
    let db:Sqlite n in
        db db.cache@ db.page_size@ - _sq_cache_trim
        db.kept@ db.bucket_count@ > if db __sq_chains_grow end
        db _sq_room_take let p:SqPage in
            p.piece@ let m in p SqPage.size memzero m p.piece! end
            p SqPage.size + p.data!  n p.number!  1 p.refs!
            # (all but the zeros after it is the caller's to fill)
            p.data@ db.page_size@ + 32 memzero
            db.buckets@ n db.bucket_count@ 1 - band 8 * + let at in at @ p.chain!  at p ! end
            1 db.kept+!
            p
        end
    end
end

# One that used the page does not any more.
[*, db:Sqlite | p:SqPage] -> [*]
word _sq_page_drop
    let db:Sqlite p:SqPage in
        -1 p.refs+!
        p.refs@ 0 == p.dirty@ 0 == and if
            p.orphan@ if db p _sq_room_give elif p.aged@ not if db p _sq_age_in end
        end
    end
end

# The page when it is in memory, else 0.
[*, db:Sqlite | n:int] -> [* | p:SqPage]
word __sq_page_look
    let db:Sqlite n in
        db.buckets@ n db.bucket_count@ 1 - band 8 * + @ as SqPage let p:SqPage in
            while p and-if p.number@ n != end do p.chain@ p! end
            p
        end
    end
end

# The page when it is in memory (one more uses it), else 0.
[*, db:Sqlite | n:int] -> [* | p:SqPage]
word _sq_page_known
    __sq_page_look let p:SqPage in
        p if 1 p.refs+!  1 p.again! end
        p
    end
end

# Reads page n from the WAL file or the database.
[*, db:Sqlite, n:int | buf:ptr] -> [*]
word __sq_page_read
    let db:Sqlite n buf in
        db.page_size@ let size in
            db.frames@ if db.frames@ n hm_find else 0 0 end if
                let frame in
                    db.wal_fd@ buf size frame 1 - size 24 + * 56 + _sq_pread let got in
                        got 0 < if db got "cannot read its WAL file" _sq_io end
                        got size < if db n "its WAL file ends in the middle of it" _sq_page_damaged end
                    end
                end
                ret
            end
            drop
            db.fd@ buf size n 1 - size * _sq_pread let got in
                got 0 < if db got "cannot read it" _sq_io end
                got size < if db n "the file ends before it" _sq_page_damaged end
            end
        end
    end
end

# Page n, from memory or the file.  _sq_page_drop it.
[*, db:Sqlite | n:int] -> [* | p:SqPage]
word _sq_page
    let db:Sqlite n in
        n 1 < n db.pages@ > or if db n db.pages@ "page %d is used, but the file has %d pages" sprintf _sq_damaged end
        db n _sq_page_known let p:SqPage in p if p ret end end
        n 1 - db.page_size@ * _SQ_PENDING db.page_size@ / db.page_size@ * == if db n "it is the page of the locks" _sq_page_damaged end
        db n _sq_page_new let p:SqPage in
            defer on-failure db p _sq_page_drop db p _sq_page_forget end
            db n p.data@ __sq_page_read
            p
        end
    end
end

# How many of the pages n, n + 1, ... can be read at once: they are in the
# file (not in a WAL) and not in memory.
[*, db:Sqlite, n:int | most:int] -> [* | count:int]
word __sq_run_of
    let db:Sqlite n most in
        db.wal@ n 1 < or if 0 ret end
        _SQ_PENDING db.page_size@ / 1 + n - 0 let locks k in
            while k most < n k + db.pages@ <= and k locks != and do
                db n k + __sq_page_look if break end
                1 k+!
            end
            k
        end
    end
end

const _SQ_AHEAD 32              # so many pages at most

# Reads the pages from n on, which nobody uses yet, in one go.  When that
# fails they are not in memory: who needs one reads it, and gets the error.
[*, db:Sqlite, n:int | count:int] -> [*]
word __sq_pages_ahead
    let db:Sqlite n count in
        count for i in
            db n i + _sq_page_new let p:SqPage in
                db.parts.addr i 16 * + let v in v p.data@ !  v 8 + db.page_size@ ! end
            end
        end
        db.fd@ db.parts.addr count n 1 - db.page_size@ * syscall.preadv let got in
            count for i in
                db n i + __sq_page_look let p:SqPage in
                    db p _sq_page_drop
                    i 1 + db.page_size@ * got > if db p _sq_page_forget end
                end
            end
        end
    end
end

# Reads what a page of a tree says of itself; an error when it is none of an
# index's tree (keyed) or a table's.
[*, db:Sqlite, p:SqPage | keyed:bool] -> [*]
word _sq_tree_page
    let db:Sqlite p:SqPage keyed in
        p.kind@ 0 == if
            p.data@ p.number@ 1 == if 100 else 0 end + let h in
                h u8@ let k in
                    k is? [2 | 5] let inner in
                        inner k 10 == or k 13 == or not if db p.number@ "it is no page of a tree" _sq_page_damaged end
                        h inner if 12 else 8 end + p.table!
                        h 3 + be16@ p.cells!
                        inner if h 8 + be32@ p.right! end
                        p.table@ p.cells@ 2 * + p.data@ db.usable@ + > if db p.number@ "it has more cells than room" _sq_page_damaged end
                        k p.kind!
                    end
                end
            end
        end
        p.kind@ is? [2 | 10] keyed == not if db p.number@ "it is of another kind of tree" _sq_page_damaged end
    end
end

# Where cell i of a tree's page is.
[*, db:Sqlite, p:SqPage | i:int] -> [* | addr:ptr]
word _sq_cell
    let db:Sqlite p:SqPage i in
        p.table@ i 2 * + be16@ p.data@ + let a in
            a p.table@ p.cells@ 2 * + u< a p.data@ db.usable@ + 4 - u> or if db p.number@ "a cell is outside of it" _sq_page_damaged end
            a
        end
    end
end

# ---------------------------------------------------------------------------
#  A WAL file beside it
# ---------------------------------------------------------------------------
#
# A database in WAL mode is changed by appending pages to its -wal file; now
# and then they are copied into the database.  The locks for that are on
# bytes of the -shm file, which also has a list of the WAL's pages.  A reader
# that holds the first of the read locks keeps the database file as it is
# (nothing is copied into it) and, as long as it has not all of the WAL's
# pages, the WAL too.  So no page changes under a walk, and the -shm file is
# only read.

const _SQ_WAL_HEAD 136
const _SQ_WAL_READ 123          # the byte of the first read lock
const _SQ_WAL_ALIVE 128         # locked by everyone who has the file open

[*, path:str, flags:int | mode:int] -> [* | fd:int]
word _sq_open_file
    let path:str flags mode in
        path 0 index_of_byte 0 >= if EINVAL neg ret end
        path str_copy drop let p in p flags mode syscall.open p hfree end
    end
end

# Who may read and write the file: what files beside it get.
[* | fd:Fd] -> [* | mode:int]
word _sq_mode
    144 halloc let fd st in
        fd st syscall.fstat 0 < if 0x180 else st 24 + u32@ 0x1b6 band end
        st hfree
    end
end

# A new string: the path of a file beside the database.
[*, db:Sqlite | suffix:str] -> [* | path:str]
word _sq_beside let db:Sqlite s:str in db.path@ s str_cat end end

# Opens the -shm file, and makes it when there is none.
[* | db:Sqlite] -> [*]
word __sq_shm_open
    let db:Sqlite in
        db.shm_fd@ 0 >= if ret end
        db "-shm" _sq_beside let path:str in
            defer path str_free end
            path O_RDWR O_CLOEXEC bor 0 _sq_open_file let fd in
                1 let writes in
                    fd ENOENT neg == if
                        path O_RDWR O_CREAT bor O_CLOEXEC bor db.fd@ _sq_mode _sq_open_file fd!
                        fd 0 >= if 1 db.shm_made! end
                    elif fd 0 < if
                        path O_RDONLY O_CLOEXEC bor 0 _sq_open_file fd!  0 writes!
                    end
                    # (nobody can write to a file system that is read only)
                    fd EROFS neg == if ret end
                    fd 0 < if db fd "it is in WAL mode, and its -shm file cannot be opened" _sq_io end
                    fd as Fd db.shm_fd!
                    # the first to open it empties it: what it says may be from before a crash
                    writes and-if db db.shm_fd@ _SQ_WAL_ALIVE _sq_lock_taken? 2 == end if
                        db db.shm_fd@ 1 _SQ_WAL_ALIVE 1 _sq_lock 0 == if db.shm_fd@ 3 syscall.ftruncate drop end
                    end
                    db db.shm_fd@ 0 _SQ_WAL_ALIVE 1 _sq_lock_wait let r in r 0 < if db r _sq_locked_out end end
                end
            end
        end
    end
end

# The WAL's check sum, gone on with over n bytes (a multiple of 8).
[*, p:ptr, n:int, big:bool, s0:int | s1:int] -> [*, s0:int | s1:int]
word __sq_wal_sum
    let p n big a b in
        p n + let end_ in
            big if
                while p end_ < do
                    p be32@ a + b + 0xffffffff band a!  p 4 + be32@ b + a + 0xffffffff band b!
                    8 p+!
                end
            else
                while p end_ < do
                    p u32@ a + b + 0xffffffff band a!  p 4 + u32@ b + a + 0xffffffff band b!
                    8 p+!
                end
            end
        end
        a b
    end
end

# Opens the -wal file when there is one.
[* | db:Sqlite] -> [* | there:bool]
word __sq_wal_open
    let db:Sqlite in
        db.wal_fd@ 0 >= if 1 ret end
        db "-wal" _sq_beside let path:str in
            path O_RDONLY O_CLOEXEC bor 0 _sq_open_file let fd in
                path str_free
                fd ENOENT neg == if 0 ret end
                fd 0 < if db fd "cannot open its WAL file" _sq_io end
                fd as Fd db.wal_fd!
            end
        end
        1
    end
end

# The pages of the WAL as the -shm file lists them; 0 when it does not.
[* | db:Sqlite] -> [* | known:bool]
word __sq_wal_listed
    let db:Sqlite in
        db.wal_head.addr let h in
            db.shm_fd@ h _SQ_WAL_HEAD 0 _sq_pread _SQ_WAL_HEAD < if 0 ret end
            h h 48 + 48 memeq not if 0 ret end
            h u32@ 3007000 != h 12 + u8@ 0 == or if 0 ret end
            h 40 0 0 0 __sq_wal_sum h 44 + u32@ == swap h 40 + u32@ == and not if 0 ret end
            h 14 + u16@ dup 1 == if drop 65536 end db.page_size@ != if 0 ret end
            h 16 + u32@ h 96 + u32@ let last copied in
                # (the same as before: the pages in memory are good)
                h db.wal_seen.addr 48 memeq not if
                    db _sq_cache_drop
                    db.frames@ hm_clear drop
                    db.wal_seen.addr h 48 memcpy 2drop
                end
                h 20 + u32@ if h 20 + u32@ db.pages! end
                last copied <= if db.frames@ hm_clear drop 1 ret end
                db.frames@ hm_len if 1 ret end
                db __sq_wal_open not if 0 ret end
                # it is another WAL when its salt is another
                32 halloc let w in
                    db.wal_fd@ w 32 0 _sq_pread 32 == and-if w 16 + h 32 + 8 memeq end
                    w hfree
                    not if 0 ret end
                end
                32768 halloc let list in
                    defer list hfree end
                    0 0 let frame block in
                        while frame last < do
                            block if 0 4096 else _SQ_WAL_HEAD 4062 end last frame - min let at n in
                                db.shm_fd@ list n 4 * block 32768 * at + _sq_pread n 4 * < if 0 ret end
                                n for i in db.frames@ list i 4 * + u32@ frame i 1 + + hm_set drop end
                                n frame+!  1 block+!
                            end
                        end
                    end
                end
            end
            1
        end
    end
end

# The pages of the WAL, read from the WAL itself: up to its last whole
# transaction.
[* | db:Sqlite] -> [*]
word __sq_wal_scan
    let db:Sqlite in
        db _sq_cache_drop
        db.frames@ hm_clear drop
        db.wal_seen.addr 48 memzero
        db __sq_wal_open not if ret end
        db.page_size@ 24 + 16 da_new let size pending in
            # (many frames are read at once)
            db.wal_fd@ 0 2 seek ignore 32 - size max 131072 size max min size / size * let room in
            64 halloc room blk_alloc let head bufs in
                defer head hfree bufs room blk_free pending da_free end
                begin
                    db.frames@ hm_clear drop  pending da_clear drop
                    0 0 0 let a b big in
                        db db.wal_fd@ head 32 0 "cannot read its WAL file" _sq_pread_sure 32 < if ret end
                        head be32@ dup 0x377f0683 == big! 0x377f0682 == big or not if ret end
                        head 4 + be32@ 3007000 != if ret end
                        head 24 big 0 0 __sq_wal_sum b! a!
                        head 24 + be32@ a == head 28 + be32@ b == and not if ret end
                        head 8 + be32@ db.page_size@ != if db "its WAL file has pages of another size" str_copy _sq_damaged end
                        1 bufs 0 let frame buf left in
                            begin
                                left size < if
                                    bufs buf!  db db.wal_fd@ buf room frame 1 - size * 32 + "cannot read its WAL file" _sq_pread_sure left!
                                    left size < if break end
                                end
                                buf 8 + head 16 + 8 memeq not if break end
                                buf 8 big a b __sq_wal_sum b! a!
                                buf 24 + db.page_size@ big a b __sq_wal_sum b! a!
                                buf 16 + be32@ a == buf 20 + be32@ b == and not if break end
                                pending buf be32@ da_push pending!
                                buf 4 + be32@ let count in
                                    count if
                                        pending da_len let n in
                                            n for i in db.frames@ pending i da_get frame n - i 1 + + hm_set drop end
                                        end
                                        pending da_clear drop
                                        count db.pages!
                                    end
                                end
                                1 frame+!  size buf+!  size neg left+!
                            again
                        end
                    end
                    # (one that writes may have begun it anew meanwhile)
                    db db.wal_fd@ head 32 + 32 0 "cannot read its WAL file" _sq_pread_sure 32 == and-if head head 32 + 32 memeq end if ret end
                again
            end end
        end
    end
end

# The state of a database in WAL mode, kept until _sq_wal_end.
[* | db:Sqlite] -> [*]
word __sq_wal_begin
    let db:Sqlite in
        db __sq_shm_open
        db.frames@ 0 == if 64 hm_new db.frames! end
        db.shm_fd@ 0 >= if
            db db.shm_fd@ 0 _SQ_WAL_READ 1 _sq_lock_wait let r in r 0 < if db r _sq_locked_out end end
            db __sq_wal_listed if ret end
        end
        db __sq_wal_scan
    end
end

[* | db:Sqlite] -> [*]
word _sq_wal_end
    let db:Sqlite in db.shm_fd@ 0 >= if db db.shm_fd@ 2 _SQ_WAL_READ 1 _sq_lock drop end end
end

# ---------------------------------------------------------------------------
#  The file's header
# ---------------------------------------------------------------------------

# Whether there is a journal of a change that was not finished.
[* | db:Sqlite] -> [* | bool]
word _sq_hot?
    let db:Sqlite in
        db "-journal" _sq_beside let path:str in
            path O_RDONLY O_CLOEXEC bor 0 _sq_open_file let fd in
                path str_free
                fd ENOENT neg == if 0 ret end
                fd 0 < if db fd "it has a journal that cannot be opened" _sq_io end
                1024 halloc let head in
                    defer head hfree fd as Fd close ignore end
                    begin
                        db fd as Fd head 28 0 "cannot read its journal" _sq_pread_sure 28 < if 0 ret end
                        head be64@ 0xd9d505f920a163d7 != if 0 ret end
                        # one without records is of a change that did not come to the
                        # database, but for a file that grew
                        head 8 + be32@ 0 == if db.fd@ 0 2 seek ignore head 16 + be32@ head 24 + be32@ * <= if 0 ret end end
                        # one that writes just now has a lock
                        db db.fd@ _SQ_RESERVED _sq_lock_taken? 2 != if 0 ret end
                        db fd as Fd head 32 + 28 0 "cannot read its journal" _sq_pread_sure 28 == and-if head head 32 + 28 memeq end if break end
                    again
                    # a change of several databases is over when the file that names them is gone
                    fd as Fd 0 2 seek ignore let size in
                        size 16 < if 1 ret end
                        db fd as Fd head 16 size 16 - "cannot read its journal" _sq_pread_sure 16 < if 1 ret end
                        head 8 + be64@ 0xd9d505f920a163d7 != if 1 ret end
                        head be32@ let n in
                            n 0 == n 1000 > or n 16 + size > or if 1 ret end
                            db fd as Fd head n size 16 - n - "cannot read its journal" _sq_pread_sure n < if 1 ret end
                            head n + 0 u8!  head 0 syscall.access 0 ==
                        end
                    end
                end
            end
        end
    end
end

# What the header says of the file.
[*, db:Sqlite | h:ptr] -> [*]
word _sq_head_take
    let db:Sqlite h in
        h "SQLite format 3" drop 16 memeq not if db.path@ SQ_NOT_A_DATABASE "it is not a SQLite database" str_copy _sq_fail end
        h 16 + be16@ dup 1 == if drop 65536 end let size in
            size 512 < size size 1 - band 0 != or if db size "its pages would have %d bytes" sprintf _sq_damaged end
            db.page_size@ size != db.page_size@ and if
                db.oldest@ 0 != if db _sq_cache_drop end
                db.kept@ if db.path@ SQ_LOCKED "its pages have another size than before" str_copy _sq_fail end
            end
            size db.page_size!
            size h 20 + u8@ - db.usable!
            db.usable@ 480 < if db "too many bytes of its pages are reserved" str_copy _sq_damaged end
        end
        h 19 + u8@ let v in
            v 2 > v 1 < or if db.path@ SQ_UNSUPPORTED v "its format is %d, a newer one" sprintf _sq_fail end
            v 2 == db.wal!
        end
        h 44 + be32@ db.format!
        db.format@ 4 > if db.path@ SQ_UNSUPPORTED "its tables are of a newer format" str_copy _sq_fail end
        h 56 + be32@ let e in
            e 3 > if db e "its texts' encoding is %d" sprintf _sq_damaged end
            e 1 max db.encoding!
        end
        h 24 + be32@ db.change!
        h 60 + be32@ db.user_version!  h 68 + be32@ db.application!
        db.head.addr h 100 memcpy 2drop
    end
end

# Starts to read: the lock, the header, and what is in memory forgotten when
# the file changed.
[* | db:Sqlite] -> [*]
word __sq_begin
    let db:Sqlite in
        defer on-failure db.shm_fd@ 0 >= if db _sq_wal_end else db _sq_unlock end end
        db _sq_lock_shared
        db.wal@ not if
            db _sq_hot? if
                db.undo@ 0 == if
                    db.path@ SQ_HOT_JOURNAL "a program was stopped while it wrote to it: open it for writing once (sq_open_write, or sqlite3), which undoes the half change" str_copy _sq_fail
                end
                db db.undo@ call
            end
        end
        db.fd@ 0 2 seek 104 halloc let size err h in
            defer h hfree end
            err if db err as int "cannot read it" _sq_io end
            size 0 == if
                # an empty file is a database without tables
                db _sq_cache_drop  0 db.pages!  0 db.change!  db.head.addr 100 memzero
                db.page_size@ 0 == if 4096 db.page_size! 4096 db.usable! 1 db.encoding! end
                ret
            end
            db db.fd@ h 100 0 "cannot read it" _sq_pread_sure 100 < if db.path@ SQ_NOT_A_DATABASE "it is not a SQLite database" str_copy _sq_fail end
            db h _sq_head_take
            size db.page_size@ 1 - + db.page_size@ / let there in
                h 28 + be32@ let said in
                    said 0 != h 24 + be32@ h 92 + be32@ == and not if there said! end
                    said there > db.wal@ not and if db said there "it says that it has %d pages, but it has %d" sprintf _sq_damaged end
                    said db.pages!
                end
            end
            db.wal@ if
                db __sq_wal_begin
                # (its first page may be in the WAL)
                db.frames@ hm_len if
                    db 1 _sq_page let p:SqPage in
                        db p.data@ _sq_head_take
                        db p _sq_page_drop
                    end
                end
            else
                # the counter, the count of pages and of free ones, and the size of the file
                h 24 + 16 + size !
                h 24 + db.seen.addr 24 memeq not if
                    db _sq_cache_drop
                    db.seen.addr h 24 + 24 memcpy 2drop
                end
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Lists of values
# ---------------------------------------------------------------------------

# An empty list of values: a key to look for, or a row to write.  Free it with
# sq_values_free.
[*] -> [* | own vs:SqValues]
word sq_values_new
    SqValues.size halloc as SqValues let vs:SqValues in
        0 vs.count!  4 vs.room!
        4 SqValue.size * halloc vs.items!
        32 strbuf_new vs.bytes!
        vs
    end
end
must-use

[* | own vs:SqValues] -> [*]
word sq_values_free
    let vs:SqValues in vs.items@ hfree vs.bytes@ strbuf_free vs hfree end
end

# Empties the list, for the next key or row.
[* | vs:SqValues] -> [*]
word sq_values_clear
    let vs:SqValues in 0 vs.count! vs.bytes@ strbuf_reset drop end
end

[* | vs:SqValues] -> [* | n:int]
word sq_values_count SqValues.count@ end

[*, vs:SqValues, kind:SqKind, v:any | n:int] -> [*]
word _sq_add
    let vs:SqValues kind:SqKind v n in
        vs.count@ vs.room@ == if
            vs.room@ 2 * vs.room!
            vs.items@ vs.room@ SqValue.size * hrealloc vs.items!
        end
        vs.items@ vs.count@ SqValue.size * + as SqValue let e:SqValue in kind e.kind! v e.v! n e.n! end
        1 vs.count+!
    end
end

[*, vs:SqValues | n:int] -> [*]
word sq_add_int let vs:SqValues n in vs SqKind.int n 0 _sq_add end end

# (NaN is stored as NULL.)
[*, vs:SqValues | float] -> [*]
word sq_add_real
    let vs:SqValues x:float in
        vs x fnan? if SqKind.null 0 else SqKind.real x end 0 _sq_add
    end
end

[* | vs:SqValues] -> [*]
word sq_add_null SqKind.null 0 0 _sq_add end

[*, vs:SqValues, kind:SqKind | s:str] -> [*]
word _sq_add_bytes
    let vs:SqValues kind:SqKind s:str in
        vs kind vs.bytes@ strbuf_len s.len _sq_add
        vs.bytes@ s strbuf_append drop
    end
end

# Adds a text (UTF-8); it is copied.
[*, vs:SqValues | s:str] -> [*]
word sq_add_text let vs:SqValues s:str in vs SqKind.text s _sq_add_bytes end end

# Adds bytes; they are copied.
[*, vs:SqValues | s:str] -> [*]
word sq_add_blob let vs:SqValues s:str in vs SqKind.blob s _sq_add_bytes end end

# Adds a value whose text is at v.v.
[*, vs:SqValues | v:SqValue] -> [*]
word _sq_add_value
    let vs:SqValues v:SqValue in
        v.kind@ SqKind.text >= if vs v.kind@ v.v@ as ptr v.n@ _sq_add_bytes
        else vs v.kind@ v.v@ 0 _sq_add end
    end
end

# Value i, its text at to.v (until the list grows).
[*, vs:SqValues, i:int | to:SqValue] -> [*]
word _sq_value_at
    let vs:SqValues i to:SqValue in
        vs.items@ i SqValue.size * + as SqValue let e:SqValue in
            e.kind@ to.kind!  e.n@ to.n!
            e.kind@ SqKind.text >= if vs.bytes@ strbuf_data e.v@ + else e.v@ end to.v!
        end
    end
end

# ---------------------------------------------------------------------------
#  UTF-16
# ---------------------------------------------------------------------------

# Appends the text as UTF-8 (a half pair as U+FFFD).
[*, sb:ptr, addr:ptr, len:int | big:bool] -> [* | sb:ptr]
word _sq_utf16>utf8
    0 let sb p n big i in
        while i 1 + n < do
            p i + big if be16@ else u16@ end let c in
                2 i+!
                c 0xd800 >= c 0xe000 < and if
                    c 0xdc00 < i 1 + n < and if p i + big if be16@ else u16@ end else 0 end let d in
                        d 0xdc00 >= d 0xe000 < and if
                            c 0xd800 - 10 shl d 0xdc00 - + 0x10000 + c!  2 i+!
                        else 0xfffd c! end
                    end
                end
                sb c strbuf_append_utf8 drop
            end
        end
        sb
    end
end

[*, sb:ptr, s:str | big:bool] -> [* | sb:ptr]
word _sq_utf8>utf16
    let sb s:str big in
        while s.len do
            s utf8_next let c in
                s!
                c 0 < if 0xfffd c! end
                c 0x10000 >= if
                    -0x10000 c+!
                    sb c 10 shr 0xd800 + 2 big if strbuf_append_be else strbuf_append_le end drop
                    c 1023 band 0xdc00 + c!
                end
                sb c 2 big if strbuf_append_be else strbuf_append_le end drop
            end
        end
        sb
    end
end

# ---------------------------------------------------------------------------
#  Walking a tree
# ---------------------------------------------------------------------------

[* | c:SqRows] -> [* | p:SqPage]
word _sq_top let c:SqRows in c.depth@ c.page@[] as SqPage end end

# Gives the pages back that it is on.
[* | c:SqRows] -> [*]
word _sq_leave
    let c:SqRows in
        while c.depth@ 0 >= do
            c.db@ c _sq_top _sq_page_drop
            -1 c.depth+!
        end
    end
end

[* | c:SqRows] -> [*]
word __sq_up let c:SqRows in c.db@ c _sq_top _sq_page_drop -1 c.depth+! end end

# Goes to page n, a level deeper, before its first cell.  A tree has each
# page once, so a walk that has been on more pages than there are goes round
# in circles.
[*, c:SqRows | n:int] -> [*]
word _sq_down
    let c:SqRows n in
        c.depth@ _SQ_DEEP 1 - >= if c.db@ n "the tree is too deep" _sq_page_damaged end
        1 c.visits+!
        c.visits@ c.db@ Sqlite.pages@ _SQ_DEEP 2 * + > if c.db@ n "the tree comes to it again" _sq_page_damaged end
        c.db@ n _sq_page let p:SqPage in
            1 c.depth+!
            c.depth@ p c.page![]  c.depth@ 0 c.at![]
            0 c.inside!  0 c.passed!
            c.db@ p c.keyed@ _sq_tree_page
        end
    end
end

# The page before cell i of an inner page; after the last, its last child.
[*, c:SqRows, p:SqPage | i:int] -> [* | n:int]
word _sq_child
    let c:SqRows p:SqPage i in
        i p.cells@ < if c.db@ p i _sq_cell be32@ else p.right@ end
    end
end

# The walk goes from child to child of an inner page, and child i is next:
# when it and those after it follow each other in the file they are read
# together, twice as many each time.
[*, c:SqRows, p:SqPage | i:int] -> [*]
word __sq_look_ahead
    let c:SqRows p:SqPage i in
        c p i _sq_child let n in
            c.db@ let db:Sqlite in
                db n __sq_page_look if ret end
                c.ahead@ 2 * 2 max _SQ_AHEAD min db.cache@ db.page_size@ 4 * / min c.ahead!
                c.ahead@ p.cells@ 1 + i - min let most in
                    1 let k in
                        while k most < do c p i k + _sq_child n k + != if break end 1 k+! end
                        db n k __sq_run_of k!
                        k 1 > if db n k __sq_pages_ahead end
                    end
                end
            end
        end
    end
end

# Down to the first leaf under the page and cell it is at.
[* | c:SqRows] -> [*]
word _sq_leftmost
    let c:SqRows in
        begin
            c _sq_top let p:SqPage in
                p.kind@ 8 >= if ret end
                c.depth@ c.at@[] let i in
                    i if c p i __sq_look_ahead end
                    c c p i _sq_child _sq_down
                end
            end
        again
    end
end

# Down to the last leaf under it, after its last cell.
[* | c:SqRows] -> [*]
word _sq_rightmost
    let c:SqRows in
        begin
            c _sq_top let p:SqPage in
                p.kind@ 8 >= if c.depth@ p.cells@ c.at![] ret end
                c c p c.depth@ c.at@[] _sq_child _sq_down
                c _sq_top let q:SqPage in q.kind@ 8 < if c.depth@ q.cells@ c.at![] end end
            end
        again
    end
end

# Whether no other leaf of the tree is after the one that the walk is on.
[* | c:SqRows] -> [* | bool]
word _sq_last_leaf?
    let c:SqRows in
        c.depth@ for d in d c.at@[] d c.page@[] as SqPage SqPage.cells@ < if 0 ret end end
        1
    end
end

[* | c:SqRows] -> [* | bool]
word _sq_first_leaf?
    let c:SqRows in
        c.depth@ for d in d c.at@[] if 0 ret end end
        1
    end
end

# From a place between two cells of a leaf to the cell after it, which may be
# on another page; 0 at the tree's end.
[* | c:SqRows] -> [* | bool]
word _sq_settle
    let c:SqRows in
        begin
            c _sq_top c.depth@ let p:SqPage d in
                d c.at@[] let i in
                    p.kind@ 5 == if
                        # (a table's inner page: i is the child it was in last)
                        i p.cells@ <= if c _sq_leftmost continue end
                    elif i p.cells@ < if 1 ret
                    # (the next key may be here too)
                    elif p.kind@ 8 >= c.stays@ and if c _sq_last_leaf? if 0 ret end end
                end
                d 0 == if 0 ret end
                c __sq_up
                c.keyed@ not if d 1 - d 1 - c.at@[] 1 + c.at![] end
            end
        again
    end
end

# To the next cell; 0 when it was the last.
[* | c:SqRows] -> [* | bool]
word _sq_step
    let c:SqRows in
        c.depth@ let d in
            d d c.at@[] 1 + c.at![]
            c _sq_top let p:SqPage in
                p.kind@ 8 >= if
                    d c.at@[] p.cells@ < if 1 ret end
                else c _sq_leftmost end
            end
        end
        c _sq_settle
    end
end

# To the cell before this place; 0 when there is none.
[* | c:SqRows] -> [* | bool]
word _sq_step_back
    let c:SqRows in
        # (from an index's inner cell: the last one under its child)
        c _sq_top SqPage.kind@ 2 == if c _sq_rightmost end
        begin
            c.depth@ let d in
                d c.at@[] 0 > if
                    d d c.at@[] 1 - c.at![]
                    c _sq_top SqPage.kind@ 5 == if c _sq_rightmost continue end
                    1 ret
                end
                d 0 == if 0 ret end
                c __sq_up
            end
        again
    end
end

# ---------------------------------------------------------------------------
#  The row it is on
# ---------------------------------------------------------------------------

# Frees the texts made for the row before.
[* | c:SqRows] -> [*]
word __sq_texts_drop
    let c:SqRows in
        c.texts@ da_len 0 == if ret end
        c.texts@ da_len for i in c.texts@ i da_get hfree end
        c.texts@ da_clear drop
    end
end

# Reads the cell it is at: where its record is.
[* | c:SqRows] -> [*]
word _sq_here
    let c:SqRows in
        c.texts@ da_len if c __sq_texts_drop end
        0 c.own_on!
        c.db@ c _sq_top let db:Sqlite p:SqPage in
            db p c.depth@ c.at@[] _sq_cell let a in
                p.kind@ 2 == if 4 a+! end
                # (mostly a short one: all of it is there, whatever the page's size)
                a u8@ 90 <= c.keyed@ and if
                    a u8@ let n in
                        a 1 + n + p.data@ db.usable@ + u> if db p.number@ "a row goes over its end" _sq_page_damaged end
                        a 1 + c.rec!  n c.total!  n c.have!
                        0 c.parsed!  0 c.head_end!
                        ret
                    end
                end
                a _sq_varint a! let total in
                    c.keyed@ not if a _sq_varint a! c.rowid! end
                    total 0x7fffffff u> if db p.number@ "a row is too long" _sq_page_damaged end
                    db.usable@ total let u have in
                        total c.keyed@ if u 12 - 64 * 255 / 23 - else u 35 - end > if
                            u 12 - 32 * 255 / 23 - let least in
                                least total least - u 4 - % + have!
                                have c.keyed@ if u 12 - 64 * 255 / 23 - else u 35 - end > if least have! end
                            end
                            a have + 4 + p.data@ u + u> if db p.number@ "a row goes over its end" _sq_page_damaged end
                            a have + be32@ c.more!
                        else
                            a have + p.data@ u + u> if db p.number@ "a row goes over its end" _sq_page_damaged end
                        end
                        a c.rec!  total c.total!  have c.have!
                        0 c.parsed!  0 c.head_end!
                    end
                end
            end
        end
    end
end

# What a walk has not read of its row yet can be gone when the file was
# changed since.
[* | c:SqRows] -> [*]
word __sq_not_changed
    let c:SqRows in
        c.writes@ c.db@ Sqlite.writes@ != if
            c.db@ Sqlite.path@ SQ_MISUSE "a value of a walk's row is read after a change: read it before, or after the next sq_next" str_copy _sq_fail
        end
    end
end

const _SQ_RUN 131072

# The database's room for _SQ_RUN bytes that are read or written at once.
[* | db:Sqlite] -> [* | buf:ptr]
word _sq_run
    let db:Sqlite in
        db.run@ 0 == if _SQ_RUN blk_alloc db.run! end
        db.run@
    end
end

# The next pages of a long record, when there are several: they mostly
# follow each other in the file, so a stretch of it is read, and used as far
# as that is so.
[*, c:SqRows | need:int] -> [* | done:bool]
word __sq_load_run
    let c:SqRows need in
        c.db@ c.more@ let db:Sqlite n in
            db.usable@ 4 - db.page_size@ let each size in
                db n need c.have@ - each 1 - + each / _SQ_RUN size / min __sq_run_of let k in
                    k 2 < if 0 ret end
                    db.fd@ db _sq_run k size * n 1 - size * _sq_pread k size * < if 0 ret end
                    k for i in
                        db.run@ i size * + let p in
                            c.total@ c.have@ - each min let m in
                                c.big@ c.have@ + p 4 + m memcpy 2drop
                                m c.have+!
                            end
                            p be32@ c.more!
                        end
                        c.more@ n i + 1 + != if break end
                    end
                end
            end
            1
        end
    end
end

# Gets at least the first n bytes of a record that goes on on other pages.
[*, c:SqRows | n:int] -> [*]
word _sq_load
    let c:SqRows need in
        c.have@ need >= if ret end
        c __sq_not_changed
        c.db@ let db:Sqlite in
            c.rec@ c.big@ != if
                c.total@ db.pages@ db.usable@ * > if db c _sq_top SqPage.number@ "a row is longer than the file" _sq_page_damaged end
                c.total@ 16 + let room in
                    room c.big_room@ > if
                        c.big@ if c.big@ c.big_room@ blk_free end
                        0 c.big!  room c.big_room!  room blk_alloc c.big!
                    end
                end
                c.big@ c.rec@ c.have@ memcpy 2drop
                c.big@ c.total@ + 16 memzero
                c.big@ c.rec!
            end
            while c.have@ need < do
                c need __sq_load_run if continue end
                db c.more@ _sq_page let p:SqPage in
                    c.total@ c.have@ - db.usable@ 4 - min let k in
                        c.big@ c.have@ + p.data@ 4 + k memcpy 2drop
                        k c.have+!
                    end
                    p.data@ be32@ c.more!
                    db p _sq_page_drop
                end
            end
        end
    end
end

[*, c:SqRows | what:str] -> [*]
word _sq_row_damaged
    let c:SqRows what:str in c.db@ c _sq_top SqPage.number@ what _sq_page_damaged end
end
noreturn noinline

# How long a value of the serial type is.
[* | type:int] -> [* | bytes:int]
word _sq_size_of
    let t in
        t 12 u< if 0x88643210 t 4 * shr 15 band else t 12 - 1 shr end
    end
end

# The value at p of the serial type t.
[*, v:SqValue, p:ptr | t:int] -> [*]
word _sq_value_read
    let v:SqValue p t in
        t 12 >= if t 1 band if SqKind.text else SqKind.blob end v.kind!  p v.v!  t 12 - 1 shr v.n! ret end
        t 7 == if
            p be64@ v.v!
            v.v@ fnan? if SqKind.null else SqKind.real end v.kind!
            ret
        end
        t 0 == if SqKind.null v.kind! ret end
        SqKind.int v.kind!
        t match
            [1] => p i8@
            [2] => p be16@ sext16
            [3] => p be32@ sext32 8 sar
            [4] => p be32@ sext32
            [5] => p be16@ sext16 32 shl p 2 + be32@ bor
            [6] => p be64@
            [8] => 0
            [_] => 1
        end
        v.v!
    end
end

# Reads value number slot of the record into c.value (a text in the file's
# encoding); 0 when the record has fewer.
[*, c:SqRows | slot:int] -> [* | there:bool]
word _sq_field over SqRows.value.addr as SqValue _sq_field_to end

# Finds where value number slot of the record is; 0 when the record has fewer.
[*, c:SqRows | slot:int] -> [* | there:bool]
word __sq_field_find
    let c:SqRows slot in
        c.head_end@ 0 == if
            c.rec@ _sq_varint c.rec@ - c.head_at! let n in
                n c.total@ u> n c.head_at@ < or if c "a row's header is longer than the row" _sq_row_damaged end
                n c.head_end!  n c.body_at!
                n c.have@ > if c n _sq_load end
            end
        end
        c.parsed@ slot <= if
            c.rec@ c.head_end@ + c.rec@ c.head_at@ + c.parsed@ c.body_at@ let end_ p k at in
                while k slot <= and-if p end_ u< end do
                    p _sq_varint p! let t in
                        c.types@ k 8 * + t !  c.places@ k 8 * + at !
                        t 10 u>= t 12 u< and if c "a value is of no known type" _sq_row_damaged end
                        t _sq_size_of at+!
                        # (t may be negative, a number of 64 bits)
                        at c.total@ > t 0 < or if c "a row's values are longer than the row" _sq_row_damaged end
                    end
                    1 k+!
                end
                p end_ u> if c "a row's header ends in a number" _sq_row_damaged end
                k c.parsed!  p c.rec@ - c.head_at!  at c.body_at!
            end
            c.parsed@ slot <= if 0 ret end
        end
        1
    end
end

# Reads value number slot of the record; 0 when the record has fewer.
[*, c:SqRows, slot:int | to:SqValue] -> [* | there:bool]
word _sq_field_to
    let c:SqRows slot to:SqValue in
        c.parsed@ slot <= if c slot __sq_field_find not if 0 ret end end
        c.types@ slot 8 * + @ c.places@ slot 8 * + @ let t at in
            t _sq_size_of let n in
                n at + c.have@ > if c t 12 >= c.want@ and if n c.want@ min else n end at + _sq_load end
                to c.rec@ at + t _sq_value_read
            end
        end
        1
    end
end

# ---------------------------------------------------------------------------
#  Comparing
# ---------------------------------------------------------------------------

[* | int] -> [* | s:int]
word _sq_sign let x in x 0 > x 0 < - end end

# An integer and a double, compared exactly.
[*, n:int | float] -> [* | order:int]
word _sq_int_real
    let n x:float in
        x -9223372036854775808.0 f< if 1 ret end
        x 9223372036854775808.0 f>= if -1 ret end
        x float>int let y in
            n y < if -1 ret end
            n y > if 1 ret end
        end
        n int>float let m:float in m x f> m x f< - end
    end
end

# Two texts (UTF-8, but for `binary`), as the collation compares them.
[*, a:str, b:str | how:SqCollation] -> [* | order:int]
word _sq_text_order
    let a:str b:str how:SqCollation in
        how SqCollation.nocase == if
            a.len b.len min 0 let n i in
                while i n < do
                    a.ptr i + u8@ b.ptr i + u8@ let x y in
                        x 'A' - 26 u< if 32 x+! end
                        y 'A' - 26 u< if 32 y+! end
                        x y != if x y - _sq_sign ret end
                        # (SQLite looks no further than a NUL in both)
                        x 0 == if break end
                    end
                    1 i+!
                end
            end
            a.len b.len - _sq_sign ret
        end
        how SqCollation.rtrim == if
            a.ptr a.len b.ptr b.len let p n q m in
                while n and-if p n + 1 - u8@ ' ' == end do -1 n+! end
                while m and-if q m + 1 - u8@ ' ' == end do -1 m+! end
                p n a!  q m b!
            end
        end
        a.ptr b.ptr a.len b.len min memcmp let d in
            d if d else a.len b.len - end _sq_sign
        end
    end
end

# Two values as SQLite sorts them: -1, 0 or 1.
[*, a:SqValue, b:SqValue | how:SqCollation] -> [* | order:int]
word _sq_order
    let a:SqValue b:SqValue how:SqCollation in
        a.kind@ b.kind@ let j k in
            j SqKind.int == if
                k SqKind.int == if a.v@ b.v@ > a.v@ b.v@ < - ret end
                k SqKind.real == if a.v@ b.v@ as float _sq_int_real ret end
            elif j SqKind.real == if
                k SqKind.int == if b.v@ a.v@ as float _sq_int_real neg ret end
                k SqKind.real == if a.v@ as float b.v@ as float let x:float y:float in x y f> x y f< - end ret end
            elif j k == if
                j SqKind.null == if 0 ret end
                a.v@ as ptr a.n@ b.v@ as ptr b.n@ j SqKind.text == if how else SqCollation.binary end _sq_text_order ret
            end
            j k > j k < -
        end
    end
end

# Makes a text of the file UTF-8, in sb (emptied first).
[*, db:Sqlite, v:SqValue | sb:ptr] -> [*]
word _sq_as_utf8
    let db:Sqlite v:SqValue sb in
        db.encoding@ 1 == v.kind@ SqKind.text != or if ret end
        sb strbuf_reset v.v@ as ptr v.n@ db.encoding@ 3 == _sq_utf16>utf8 drop
        sb strbuf_data v.v!  sb strbuf_len v.n!
    end
end

# The entry of the index that c is on, compared with a key that __sq_key
# made: by as many columns as the key has.
[*, c:SqRows, ix:SqIndex | key:SqValues] -> [* | order:int]
word _sq_key_order
    let c:SqRows ix:SqIndex key:SqValues in
        c.other.addr as SqValue let e:SqValue in
        key.count@ for i in
            c i _sq_field not if c "an index's entry has too few values" _sq_row_damaged end
            key i e _sq_value_at
            ix i sq_key_at let k:SqKey in
                c.value.addr as SqValue let v:SqValue in
                    v.kind@ SqKind.text == k.collation@ SqCollation.binary != and c.db@ Sqlite.encoding@ 1 != and if
                        c.db@ v c.bytes@ _sq_as_utf8
                    end
                    v e k.collation@ _sq_order let r in
                        r if k.desc@ if r neg else r end ret end
                    end
                end
            end
        end
        end
        0
    end
end

# ---------------------------------------------------------------------------
#  Finding a place
# ---------------------------------------------------------------------------

# To the root of its tree.
[* | c:SqRows] -> [*]
word _sq_start
    let c:SqRows in
        c _sq_leave  0 c.visits!  0 c.ahead!  0 c.own_on!  0 c.inside!  0 c.passed!
        c.db@ Sqlite.writes@ c.writes!
        c c.root@ _sq_down
    end
end

# To the first row with that rowid or a greater one; 0: the end.
[*, c:SqRows | rowid:int] -> [* | bool]
word _sq_seek_rowid over swap _sq_go_rowid _sq_settle end

# The rowid in cell i of a table's page.
[*, db:Sqlite, p:SqPage, i:int | inner:bool] -> [* | r:int]
word __sq_rowid_at
    let inner in _sq_cell inner if 4 + else _sq_varint nip end _sq_varint drop end
end

# Gives the pages back that are deeper than that.
[*, c:SqRows | d:int] -> [*]
word _sq_to_level let c:SqRows d in while c.depth@ d > do c __sq_up end end end

# Whether the pages it is on are the way to a place in the tree still.
[* | c:SqRows] -> [* | bool]
word __sq_kept?
    let c:SqRows in
        c.depth@ 0 >= c.writes@ c.db@ Sqlite.writes@ == and and-if
            1 c.visits!  0 c.ahead!  0 c.own_on!  0 c.inside!  0 c.passed!
            1
        end
    end
end

# To the place in a leaf where that rowid is or would be, which may be after
# the leaf's last cell.  The pages on the way that it is on already are not
# looked for again.
[*, c:SqRows | rowid:int] -> [*]
word _sq_go_rowid
    0 let c:SqRows r d in
        c __sq_kept? if
            c.stays@ not if c 0 _sq_to_level
            elif c.depth@ if
                # most often it is in the same leaf
                c _sq_top let p:SqPage in
                    p.kind@ 13 == p.cells@ and if
                        c.db@ p 0 0 __sq_rowid_at r <= if c.db@ p p.cells@ 1 - 0 __sq_rowid_at r >= if c.depth@ d! end end
                    end
                end
            end
        else c _sq_start end
        begin
            d c.page@[] as SqPage let p:SqPage in
                p.kind@ 5 == let inner in
                    0 p.cells@ let lo hi in
                        hi if
                            # (they go up by one at least; mostly by one: the place is known then)
                            c.db@ p 0 inner __sq_rowid_at let first in
                                r first <= if 0 hi!
                                elif r first - hi u< if
                                    r first - let m in c.db@ p m inner __sq_rowid_at r == if m lo! end m hi! end
                                end
                            end
                        end
                        while lo hi < do
                            lo hi + 1 shr let m in
                                c.db@ p m inner __sq_rowid_at r < if m 1 + lo! else m hi! end
                            end
                        end
                        inner not if d lo c.at![] ret end
                        c.depth@ d > and-if d c.at@[] lo == end not if
                            c d _sq_to_level  d lo c.at![]
                            c c p lo _sq_child _sq_down
                        end
                        1 d+!
                    end
                end
            end
        again
    end
end

# The index whose order its tree has.
[* | c:SqRows] -> [* | ix:SqIndex]
word _sq_index_of
    let c:SqRows in c.index@ if c.index@ else c.table@ SqTable.key@ end end
end

# Cell i of an index's page compared with a text or a number by its first
# value, in one look at the page; 2 when that does not decide it (or is not
# done here).
[*, db:Sqlite, p:SqPage, i:int | e:SqValue] -> [* | order:int]
word __sq_quick_order
    let db:Sqlite p:SqPage i e:SqValue in
        db p i _sq_cell p.kind@ 2 == if 4 + end _sq_varint let total rec in
            rec u8@ rec 1 + _sq_varint drop let h t in
                # (a whole record in the page, with a header that is not long)
                total db.usable@ 2 sar 26 - u> rec total + p.data@ db.usable@ + > or h 128 >= or h 2 < or h total > or if 2 ret end
                rec h + let v in
                    e.kind@ SqKind.text == if
                        t 13 < t 1 band 0 == or if 2 ret end
                        t 13 - 1 shr let n in
                            h n + total > if 2 ret end
                            v e.v@ as ptr n e.n@ min memcmp let d in
                                d if d else n e.n@ - end _sq_sign ret
                            end
                        end
                    end
                    # (what is after the page's end is zeros, up to 32)
                    t 9 u> h t _sq_size_of + total > or if 2 ret end
                    t 7 == if
                        v be64@ as float let x:float in
                            x fnan? if 2 ret end
                            e.kind@ SqKind.int == if e.v@ x _sq_int_real neg
                            else e.v@ as float let y:float in x y f> x y f< - end end
                            ret
                        end
                    end
                    t match
                        [1] => v i8@
                        [2] => v be16@ sext16
                        [3] => v be32@ sext32 8 sar
                        [4] => v be32@ sext32
                        [5] => v be16@ sext16 32 shl v 2 + be32@ bor
                        [6] => v be64@
                        [8] => 0
                        [9] => 1
                        [_] => 2 ret
                    end
                    e.kind@ SqKind.real == if e.v@ as float _sq_int_real ret end
                    e.v@ let x y in x y > x y < - end
                end
            end
        end
    end
end

# The first cell of an index's page that is not before x (past: that is after
# it) by its first value alone; way: -1 when these go down.  -1 when one that
# it looks at is no integer, or not a short record.
[*, db:Sqlite, p:SqPage, x:int, way:int | past:bool] -> [* | i:int]
word __sq_int_place
    let db:Sqlite p:SqPage x way past in
        p.table@ p.data@ p.data@ db.usable@ + p.kind@ 2 == if 4 else 0 end let table data end_ skip in
            table p.cells@ 2 * + end_ over - 4 - 0 p.cells@ let low room lo hi in
                while lo hi < do
                    lo hi + 1 shr let m in
                        table m 2 * + be16@ data + let a in
                            a low - room u> if -1 ret end
                            skip a+!
                            # its length, that of its header, the first type
                            a u8@ a 1 + u8@ a 2 + u8@ let total h t in
                                total 90 > h total > or h 2 < or t 9 > or a total + end_ >= or if -1 ret end
                                h t _sq_size_of + total > if -1 ret end
                                a 1 + h + let v in
                                    t match
                                        [1] => v i8@
                                        [2] => v be16@ sext16
                                        [3] => v be32@ sext32 8 sar
                                        [4] => v be32@ sext32
                                        [5] => v be16@ sext16 32 shl v 2 + be32@ bor
                                        [6] => v be64@
                                        [8] => 0
                                        [9] => 1
                                        [_] => -1 ret
                                    end
                                end
                            end
                        end
                        let y in
                            y x == if past elif way 0 > if y x < else y x > end if m 1 + lo! else m hi! end
                        end
                    end
                end
                lo
            end
        end
    end
end

# Whether __sq_quick_order can compare entries of the index with a key that
# begins with this value.
[*, ix:SqIndex | e:SqValue] -> [* | bool]
word __sq_quick_key?
    let ix:SqIndex e:SqValue in
        e.kind@ is? [SqKind.int | SqKind.real] e.kind@ SqKind.text == ix 0 sq_key_at SqKey.collation@ SqCollation.binary == and or
    end
end

# Cell i of an index's page compared with all values of the key, in the order of the index, in one look
# at the page; 2 when that does not decide it.
[*, db:Sqlite, p:SqPage, i:int, ix:SqIndex | key:SqValues] -> [* | order:int]
word __sq_keys_order
    let db:Sqlite p:SqPage i ix:SqIndex key:SqValues in
        db p i _sq_cell p.kind@ 2 == if 4 + end _sq_varint let total rec in
            rec u8@ rec 1 + let h at_ in
                # (a whole record in the page, with a header that is not long)
                total db.usable@ 2 sar 26 - u> rec total + p.data@ db.usable@ + > or h 128 >= or h total > or if 2 ret end
                rec h + let v in
                    key.count@ for k in
                        at_ rec h + >= if 2 ret end
                        at_ _sq_varint at_! let t in
                            t _sq_size_of key.items@ k SqValue.size * + as SqValue let n e:SqValue in
                                v n + rec total + > if 2 ret end
                                e.kind@ SqKind.int == if
                                    t match
                                        [0] => 0x8000000000000000
                                        [1] => v i8@
                                        [2] => v be16@ sext16
                                        [3] => v be32@ sext32 8 sar
                                        [4] => v be32@ sext32
                                        [5] => v be16@ sext16 32 shl v 2 + be32@ bor
                                        [6] => v be64@
                                        [8] => 0
                                        [9] => 1
                                        [_] => 2 ret
                                    end
                                    e.v@ let x y in t 0 == if -1 else x y > x y < - end end
                                elif e.kind@ SqKind.text == if
                                    t 12 < if -1
                                    elif t 1 band 0 == ix k sq_key_at SqKey.collation@ SqCollation.binary != or if 2 ret
                                    else v key.bytes@ strbuf_data e.v@ + n e.n@ min memcmp let d in d if d else n e.n@ - end _sq_sign end end
                                else 2 ret end
                                let r in
                                    r if ix k sq_key_at SqKey.desc@ if r neg else r end ret end
                                end
                                n v+!
                            end
                        end
                    end
                end
            end
        end
        0
    end
end

# The entry that c is on, compared with the limit at the walk's far end.
[*, c:SqRows, ix:SqIndex | key:SqValues] -> [* | order:int]
word __sq_edge_order
    let c:SqRows ix:SqIndex key:SqValues in
        c.edged@ 0 == if
            key 0 c.edge.addr as SqValue _sq_value_at
            ix c.edge.addr as SqValue __sq_quick_key? if
                key.count@ 1 == c.edge.kind@ SqKind.int == and if ix 0 sq_key_at SqKey.desc@ if 4 else 3 end else 1 end
            else 2 end c.edged!
        end
        c.edged@ 2 != if
            c.db@ c _sq_top c.depth@ c.at@[] c.edge.addr as SqValue __sq_quick_order let r in
                r 2 != r 0 != key.count@ 1 == or and if ix 0 sq_key_at SqKey.desc@ if r neg else r end ret end
                r 0 == if c.db@ c _sq_top c.depth@ c.at@[] ix key __sq_keys_order let all in all 2 != if all ret end end end
            end
        end
        c ix key _sq_key_order
    end
end

# To the first entry that is not before the key, or (past) the first that
# is after it; 0: the end.
[*, c:SqRows, key:SqValues | past:bool] -> [* | bool]
word _sq_seek_key 2 pick -rot _sq_go_key _sq_settle end

# Where the first entry is that is not before the value (past: that is after
# it), when that is in the leaf that the walk is on; else -1.  It looks near
# the walk's place first.
[*, c:SqRows, e:SqValue, way:int | past:bool] -> [* | i:int]
word __sq_near
    let c:SqRows e:SqValue way past in
        c.db@ c _sq_top c.depth@ c.at@[] let db:Sqlite p:SqPage i in
            p.cells@ 1 - let last in
                p.kind@ 10 != last 0 < or if -1 ret end
                i last min i!
                0 last let lo hi in
                    db p i e __sq_quick_order let o in
                        o 2 == if -1 ret end
                        o way * past < if
                            # after this one: not later than the last
                            i last == if c _sq_last_leaf? if last 1 + else -1 end ret end
                            db p i 1 + e __sq_quick_order let q in q 2 == if -1 ret end q way * past >= if i 1 + ret end end
                            i 2 + lo!
                            lo last > if -1 ret end
                            db p last e __sq_quick_order let q in q 2 == if -1 ret end q way * past < if c _sq_last_leaf? if last 1 + else -1 end ret end end
                        else
                            i 0 == if c _sq_first_leaf? 1 - ret end
                            db p i 1 - e __sq_quick_order let q in q 2 == if -1 ret end q way * past < if i ret end end
                            i 1 - hi!
                            db p 0 e __sq_quick_order let q in q 2 == if -1 ret end q way * past >= if c _sq_first_leaf? 1 - ret end end
                            1 lo!
                        end
                    end
                    while lo hi < do
                        lo hi + 1 shr let m in
                            db p m e __sq_quick_order let q in
                                q 2 == if -1 ret end
                                q way * past < if m 1 + lo! else m hi! end
                            end
                        end
                    end
                    lo
                end
            end
        end
    end
end

# To that place in a leaf, which may be after the leaf's last cell.
[*, c:SqRows, key:SqValues | past:bool] -> [*]
word _sq_go_key
    0 let c:SqRows key:SqValues past d in
        c _sq_index_of c.first.addr as SqValue let ix:SqIndex e:SqValue in
            # the first value decides most steps
            key 0 e _sq_value_at
            ix e __sq_quick_key?  ix 0 sq_key_at SqKey.desc@ if -1 else 1 end  key.count@ 1 == let quick way one in
                quick one e.kind@ SqKind.int == and and let number in
                    c.stays@ and-if c __sq_kept? end if
                        quick one and c.depth@ and if
                            # (most often in the same leaf)
                            c e way past __sq_near let i in i 0 >= if c.depth@ i c.at![] ret end end
                        end
                    else c _sq_start end
                    begin
                        d c.page@[] as SqPage let p:SqPage in
                            number if c.db@ p e.v@ way past __sq_int_place else -1 end 0 let lo hi in
                                lo 0 < if
                                    0 lo!  p.cells@ hi!
                                    while lo hi < do
                                        lo hi + 1 shr let m in
                                            quick if c.db@ p m e __sq_quick_order else 2 end let r in
                                                r 2 != r 0 != one or and if r way * else r 0 == if c.db@ p m ix key __sq_keys_order else 2 end let all in all 2 != if all else
                                                    c d _sq_to_level
                                                    d m c.at![]
                                                    c _sq_here
                                                    c ix key _sq_key_order
                                                end end end
                                                past < if m 1 + lo! else m hi! end
                                            end
                                        end
                                    end
                                end
                                p.kind@ 8 >= if d lo c.at![] ret end
                                c.depth@ d > and-if d c.at@[] lo == end not if
                                    c d _sq_to_level  d lo c.at![]
                                    c c p lo _sq_child _sq_down
                                end
                                1 d+!
                            end
                        end
                    again
                end
            end
        end
    end
end

# An error when the order of the index's first n columns is not known here.
[*, db:Sqlite, ix:SqIndex | n:int] -> [*]
word _sq_key_order_known
    let db:Sqlite ix:SqIndex n in
        n ix.keys@ da_len > if db.path@ SQ_MISUSE n ix.name@ ix.keys@ da_len "a key of %d values, and the index %s has %d columns" sprintf _sq_fail end
        n for i in
            ix i sq_key_at let k:SqKey in
                k.collation@ SqCollation.other == if
                    db.path@ SQ_UNSUPPORTED ix.name@ k.collation_name@ "the index %s has the collation %s, which is the program's that made it" sprintf _sq_fail
                end
            end
        end
    end
end

# Adds the value to a key as _sq_key_order takes it: a text in the file's
# encoding when its bytes are compared, else UTF-8.  raw: v's text is in the
# file's encoding.
[*, db:Sqlite, to:SqValues, k:SqKey, v:SqValue | raw:bool] -> [*]
word _sq_key_add
    let db:Sqlite to:SqValues k:SqKey v:SqValue raw in
        v.kind@ SqKind.text == db.encoding@ 1 != and if
            k.collation@ SqCollation.binary == raw != if
                32 strbuf_new let sb in
                    raw if db v sb _sq_as_utf8 to v _sq_add_value
                    else to SqKind.text sb v.v@ as ptr v.n@ db.encoding@ 3 == _sq_utf8>utf16 strbuf_str _sq_add_bytes end
                    sb strbuf_free
                end
                ret
            end
        end
        to v _sq_add_value
    end
end

# The values as a key of the index: each as its column would keep it.
[*, db:Sqlite, t:SqTable, ix:SqIndex | from:SqValues] -> [* | key:SqValues]
word _sq_key
    let db:Sqlite t:SqTable ix:SqIndex from:SqValues in
        db ix from.count@ _sq_key_order_known
        db _sq_key_take db.text@ db.one.addr as SqValue let key:SqValues sb v:SqValue in
            from.count@ for i in
                ix i sq_key_at let k:SqKey in
                    from i v _sq_value_at
                    sb strbuf_reset drop
                    v
                    k.column@ 0 >= if
                        # (an integer that a double cannot hold is in no REAL column)
                        t k.column@ sq_column_at SqColumn.affinity@ dup SqAffinity.real == if drop SqAffinity.numeric end
                    elif k.column@ -1 == if SqAffinity.integer else SqAffinity.blob end
                    sb _sq_apply
                    db key k v 0 _sq_key_add
                end
            end
            key
        end
    end
end

# A limit for a rowid: the least integer that is not less than the value
# (up), or the greatest that is not more.  way: 0 r is it, -1 the value is
# before all rowids, 1 after them.
[*, vs:SqValues | up:bool] -> [*, r:int | way:int]
word __sq_rowid_limit
    let vs:SqValues up in
        SqValue.size halloc as SqValue let v:SqValue in
            defer v hfree end
            vs 0 v _sq_value_at
            v SqAffinity.integer 0 _sq_apply
            v.kind@ match
                [SqKind.null] => 0 -1 ret
                [SqKind.int] => v.v@ 0 ret
                [SqKind.real] =>
                    v.v@ as float let x:float in
                        x -9223372036854775808.0 f< if 0 -1 ret end
                        x 9223372036854775808.0 f>= if 0 1 ret end
                        x float>int let n in
                            n x _sq_int_real let o in
                                up o 0 < and if 1 n+! end
                                up not o 0 > and if -1 n+! end
                            end
                            n 0 ret
                        end
                    end
                [_] => 0 1
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Using the file
# ---------------------------------------------------------------------------

# Ends a sq_hold: when no walk is open either, others may write to the file.
[* | db:Sqlite] -> [*]
word sq_release
    let db:Sqlite in
        -1 db.holds+!
        db.holds@ 0 == if db.wal@ if db _sq_wal_end else db _sq_unlock end end
    end
end

# A walk, in a state of the file that the caller holds.
[*, db:Sqlite, t:SqTable | ix:SqIndex] -> [* | c:SqRows]
word _sq_rows_make
    let db:Sqlite t:SqTable ix:SqIndex in
        db.spare@ ix if ix.keys@ da_len else t.width@ end 1 max let c:SqRows width in
        c if
            c.own@ db.spare!  -1 db.spares+!
            c.types@ c.places@ c.texts@ c.width@ let types places texts have in
                c SqRows.size memzero
                have width < if types hfree  width 16 * halloc types!  types width 8 * + places!  width have! end
                types c.types!  places c.places!  texts c.texts!  have c.width!
            end
        else
            SqRows.size halloc as SqRows c!  c SqRows.size memzero
            width c.width!  width 16 * halloc c.types!  c.types@ width 8 * + c.places!
            2 da_new c.texts!
        end
        db c.db!  t c.table!  ix c.index!
        ix if ix.root@ 1 else t.root@ t.keyed@ end c.keyed! c.root!
        0x8000000000000000 c.low!  0x7fffffffffffffff c.high!
        -1 c.depth!
        db.encoding@ 1 != if 32 strbuf_new c.bytes! end
        1 db.walks+!
        c
        end
    end
end

# Frees a walk that ended.
[* | c:SqRows] -> [*]
word __sq_rows_drop
    let c:SqRows in c.texts@ da_free c.types@ hfree c hfree end
end

# An empty list of values.
[* | db:Sqlite] -> [* | key:SqValues]
word _sq_key_take
    let db:Sqlite in
        db.spare_count@ 0 == if sq_values_new ret end
        -1 db.spare_count+!
        db.spare_count@ db.spare_keys@[] as SqValues let key:SqValues in key sq_values_clear key end
    end
end

# It is not used any more: the next may have it.
[*, db:Sqlite | key:SqValues] -> [*]
word _sq_key_give
    let db:Sqlite key:SqValues in
        # (a check of the memory shall see who still uses it)
ifdef __L2_CHECK_MEMORY
        key sq_values_free
elsedef
        db.spare_count@ 4 >= key.room@ 64 > or key.bytes@ strbuf_len 4096 > or if key sq_values_free
        else db.spare_count@ key db.spare_keys![]  1 db.spare_count+! end
endif
    end
end

# The walk has no such limits any more.  (Both can be the same key.)
[*, c:SqRows, first:bool | last:bool] -> [*]
word __sq_limits_drop
    let c:SqRows first last in
        0 c.edged!
        first if
            c.from@ if c.from@ c.to@ != if c.db@ c.from@ _sq_key_give end end
            0 c.from!
        end
        last if
            c.to@ if c.to@ c.from@ != if c.db@ c.to@ _sq_key_give end end
            0 c.to!
        end
    end
end

[* | c:SqRows] -> [*]
word _sq_rows_end
    let c:SqRows in
        c _sq_leave
        c __sq_texts_drop
        c.big@ if c.big@ c.big_room@ blk_free end
        c.bytes@ if c.bytes@ strbuf_free end
        c 1 1 __sq_limits_drop
        c.own_key@ if c.own_key@ sq_values_free end
        c.db@ let db:Sqlite in
            -1 db.walks+!
ifdef __L2_CHECK_MEMORY
            c __sq_rows_drop
elsedef
            # (without its database, so that who still uses it fails at once)
            db.spares@ 4 >= c.width@ 256 > or if c __sq_rows_drop
            else 0 c.db!  db.spare@ c.own!  c db.spare!  1 db.spares+! end
endif
        end
    end
end

# Ends the walk.  When it was the last, the file is free for writers.
[* | c:SqRows] -> [*]
word sq_rows_free
    let c:SqRows in
        c.own@ if c.own@ _sq_rows_end end
        c.db@ c _sq_rows_end sq_release
    end
end

# ---------------------------------------------------------------------------
#  Walking
# ---------------------------------------------------------------------------

# To the first row of the walk, limits aside.
[* | c:SqRows] -> [* | bool]
word __sq_first
    let c:SqRows in
        c.none@ if 0 ret end
        c.backwards@ if
            c.keyed@ if
                c.to@ if c c.to@ c.strict@ 2 band 0 == _sq_seek_key drop c _sq_step_back ret end
            elif c.high@ 0x7fffffffffffffff != if
                c c.high@ 1 + _sq_seek_rowid drop c _sq_step_back ret
            end
            c _sq_start
            c.depth@ c _sq_top SqPage.cells@ c.at![]
            c _sq_top SqPage.kind@ 8 < if c _sq_rightmost end
            c _sq_step_back ret
        end
        c.keyed@ if
            c.from@ if 1 c.stays! c c.from@ c.strict@ 1 band _sq_seek_key ret end
        elif c.low@ 0x8000000000000000 != if c c.low@ _sq_seek_rowid ret end
        c _sq_start
        c _sq_leftmost
        c _sq_settle
    end
end

# Whether the index's entry it is on is within the limit at the walk's far
# end.
[* | c:SqRows] -> [* | bool]
word __sq_within?
    let c:SqRows in
        c.backwards@ if
            c.from@ if c c _sq_index_of c.from@ __sq_edge_order c.strict@ 1 band >= else 1 end
        elif c.to@ if c c _sq_index_of c.to@ __sq_edge_order c.strict@ 2 band if 0 < else 0 <= end else 1 end
    end
end

# Whether the last entry of the leaf that the walk comes to is (then all are).
[* | c:SqRows] -> [* | bool]
word __sq_leaf_within?
    let c:SqRows in
        c _sq_top c.depth@ let p:SqPage d in
            p.kind@ 8 < if 0 ret end
            d c.at@[] let i in
                d c.backwards@ if 0 else p.cells@ 1 - end c.at![]
                c _sq_here c __sq_within?
                d i c.at![]  c _sq_here
            end
        end
    end
end

# Whether the row it is on is within the limit at the walk's far end.
[* | c:SqRows] -> [* | bool]
word __sq_inside?
    let c:SqRows in
        c.keyed@ not if c.backwards@ if c.rowid@ c.low@ >= else c.rowid@ c.high@ <= end ret end
        c.inside@ and-if c.inside@ c _sq_top == end if 1 ret end
        c.backwards@ if c.from@ else c.to@ end 0 == if 1 ret end
        # (one look for a whole leaf, when it is not for a few rows)
        1 c.passed+!
        c.passed@ 16 == if c __sq_leaf_within? if c _sq_top c.inside! 1 ret end end
        c __sq_within?
    end
end

# The next row, after the file was changed by this program: looked for by
# what the row it is on has.  (Its pages are kept as they were.)
[* | c:SqRows] -> [* | bool]
word __sq_again
    let c:SqRows in
        c.keyed@ not if
            c.rowid@ let r in
                c.backwards@ if c r _sq_seek_rowid drop c _sq_step_back ret end
                r 0x7fffffffffffffff == if 0 ret end
                c r 1 + _sq_seek_rowid ret
            end
        end
        c _sq_index_of sq_values_new let ix:SqIndex key:SqValues in
            defer key sq_values_free end
            c.db@ ix ix.keys@ da_len _sq_key_order_known
            ix.keys@ da_len for i in
                c i _sq_field not if break end
                c.db@ key ix i sq_key_at c.value.addr as SqValue 1 _sq_key_add
            end
            c.backwards@ if c key 0 _sq_seek_key drop c _sq_step_back
            else c key 1 _sq_seek_key end
        end
    end
end

# The same for most rows, in one look: one in the same leaf, forwards, with a
# short record.  0: it did nothing; -1: that row is not within the limit.
[* | c:SqRows] -> [* | way:int]
word __sq_next_short
    let c:SqRows in
        c _sq_top c.depth@ c.at@[] 1 + let p:SqPage i in
            p.kind@ 8 < i p.cells@ >= or if 0 ret end
            p.table@ p.data@ c.db@ Sqlite.usable@ + let table end_ in
                table i 2 * + be16@ p.data@ + let a in
                    a table p.cells@ 2 * + u< a end_ 4 - u> or if 0 ret end
                    a u8@ a 1 + let n rec in
                        n 90 > if 0 ret end
                        c.keyed@ not if rec _sq_varint rec! c.rowid! end
                        rec n + end_ u> if 0 ret end
                        c.texts@ da_len if c __sq_texts_drop end
                        c.depth@ i c.at![]
                        0 c.own_on!  rec c.rec!  n c.total!  n c.have!  0 c.parsed!  0 c.head_end!
                        c.keyed@ not if c.rowid@ c.high@ <= if 1 else -1 end ret end
                        c.to@ 0 == if 1 ret end
                        c.edged@ 3 >= if
                            # (the record's first number is at hand)
                            rec u8@ rec 1 + u8@ let h t in
                                t 1 - 4 u< h 128 < and and-if h t + n <= end if
                                    rec h + let v in
                                        t match [1] => v i8@ [2] => v be16@ sext16 [3] => v be32@ sext32 8 sar [_] => v be32@ sext32 end
                                    end
                                    c.edge.v@ c.strict@ 2 band if c.edged@ 3 == if < else > end else c.edged@ 3 == if <= else >= end end if 1 else -1 end ret
                                end
                            end
                        end
                    end
                end
            end
        end
        c __sq_inside? if 1 else -1 end
    end
end

# Goes to the next row (at first, the first): 0 when there is none.
[* | c:SqRows] -> [* | bool]
word sq_next
    let c:SqRows in
        c.state@ match
            [0] => c __sq_first
            [1] =>
                c.writes@ c.db@ Sqlite.writes@ != if c __sq_again
                elif c.backwards@ if c _sq_step_back
                else
                    c __sq_next_short let way in
                        way 0 > if 1 ret end
                        way if 2 c.state!  c.from@ if c.from@ c.to@ != else 1 end if c _sq_leave end  c __sq_texts_drop  0 ret end
                    end
                    c _sq_step
                end
            [_] => 0
        end
        if
            c _sq_here c __sq_inside? if 1 c.state! 1 ret end
        end
        # (who looks for one key looks for the next from here)
        c.from@ if c.from@ c.to@ != else 1 end if c _sq_leave end
        2 c.state!  c __sq_texts_drop
        0
    end
end

# To a row somewhere in the middle, limits aside; 0: there is none.
[* | c:SqRows] -> [* | bool]
word _sq_middle
    let c:SqRows in
        c __sq_texts_drop
        c _sq_start
        while c _sq_top SqPage.kind@ 8 < do
            c _sq_top SqPage.cells@ 2 / let i in
                c.depth@ i c.at![]
                c c c _sq_top i _sq_child _sq_down
            end
        end
        c.depth@ c _sq_top SqPage.cells@ 2 / c.at![]
        c _sq_settle if c _sq_here 1 c.state! 1 else 2 c.state! 0 end
    end
end

# The walk goes over all rows again: it has no limits.
[* | c:SqRows] -> [*]
word _sq_unlimited
    let c:SqRows in
        c 1 1 __sq_limits_drop  0 c.strict!
        0x8000000000000000 c.low!  0x7fffffffffffffff c.high!  0 c.none!
        c sq_rewind drop
    end
end

# Goes n rows on, as sq_next n times does, but without a look at those it
# goes over: how many it went, fewer when the walk ended.
[*, c:SqRows | n:int] -> [* | gone:int]
word sq_skip
    let c:SqRows n in
        c.backwards@ c.none@ or if 0 elif c.keyed@ if c.to@ 0 == else c.high@ 0x7fffffffffffffff == end 0 let plain gone in
            while gone n < do
                # (after a change sq_next looks for its place again)
                plain c.writes@ c.db@ Sqlite.writes@ == and and-if c.state@ 1 == end if
                    c _sq_top c.depth@ let p:SqPage d in
                        p.kind@ 8 >= if
                            p.cells@ 1 - d c.at@[] - n gone - 1 - min let k in
                                d d c.at@[] k + c.at![]  k gone+!
                            end
                        end
                    end
                end
                c sq_next not if break end
                1 gone+!
            end
            gone
        end
    end
end

# Before the first row again.
[* | c:SqRows] -> [* | c:SqRows]
word sq_rewind
    let c:SqRows in c __sq_texts_drop 0 c.state! c end
end

[* | c:SqRows] -> [*]
word __sq_not_begun
    let c:SqRows in
        c.state@ if c.db@ Sqlite.path@ SQ_MISUSE "a limit is set before the walk's first row" str_copy _sq_fail end
    end
end

# The other direction: from the last row to the first.
[* | c:SqRows] -> [* | c:SqRows]
word sq_reverse
    let c:SqRows in c __sq_not_begun  0 c.edged!  c.backwards@ not c.backwards!  c end
end

[*, c:SqRows, key:SqValues, first:bool | last:bool] -> [* | c:SqRows]
word __sq_limit
    let c:SqRows key:SqValues first last in
        c __sq_not_begun
        key.count@ 0 == if c ret end
        c.strict@ first if 2 band end last if 1 band end c.strict!
        c.keyed@ if
            c.db@ c.table@ c _sq_index_of let db:Sqlite t:SqTable ix:SqIndex in
                c first last __sq_limits_drop
                db t ix key _sq_key let made:SqValues in
                    first if made c.from! end
                    last if made c.to! end
                end
            end
            c ret
        end
        key.count@ 1 > if c.db@ Sqlite.path@ SQ_MISUSE "a row of a table is found by one value, its rowid" str_copy _sq_fail end
        first if
            key 1 __sq_rowid_limit let r way in way 0 == if r c.low! elif way 0 > if 1 c.none! end end
        end
        last if
            key 0 __sq_rowid_limit let r way in way 0 == if r c.high! elif way 0 < if 1 c.none! end end
        end
        c.low@ c.high@ > if 1 c.none! end
        c
    end
end

# Only the rows that have this key: values for the first columns of the index
# it goes by (of a table: its rowid).
[*, c:SqRows | key:SqValues] -> [* | c:SqRows]
word sq_only 1 1 __sq_limit end

# The same for an integer, after sq_rewind of a walk that had another one; 0
# when it did not: ask sq_only.
[*, c:SqRows | n:int] -> [* | done:bool]
word _sq_only_int
    let c:SqRows n in
        c.from@ let key:SqValues in
            key and-if key c.to@ == key.count@ 1 == and end not if 0 ret end
            key.items@ as SqValue let v:SqValue in
                v.kind@ SqKind.int != if 0 ret end
                n v.v!
            end
            c.edged@ 3 >= if n c.edge.v! else 0 c.edged! end
            1
        end
    end
end

# The same for the i-th of several values, without the sq_rewind.
[*, c:SqRows, i:int | n:int] -> [* | done:bool]
word _sq_only_int_at
    let c:SqRows i n in
        c.from@ let key:SqValues in
            key and-if key c.to@ == i key.count@ < and end not if 0 ret end
            key.items@ i SqValue.size * + as SqValue let v:SqValue in
                v.kind@ SqKind.int != if 0 ret end
                n v.v!
            end
            i 0 == if 0 c.edged! end
            1
        end
    end
end

# Only the rows from this key on, in the order of the index (of a column that
# is DESC in it, the lesser ones); those with the key itself too.
[*, c:SqRows | key:SqValues] -> [* | c:SqRows]
word sq_from 1 0 __sq_limit end

# Only the rows up to this key and those that have it.
[*, c:SqRows | key:SqValues] -> [* | c:SqRows]
word sq_to 0 1 __sq_limit end

# Leaves the rows out that have the first limit's values themselves (1), the last one's (2), or both (3); of
# an index's walk, after sq_from and sq_to.
[*, c:SqRows | which:int] -> [*]
word _sq_strict SqRows.strict! end

# Goes to the row with that rowid; 0, and to no row, when there is none.
# (Limits do not count.  sq_next goes on from there.)
[*, c:SqRows | rowid:int] -> [* | bool]
word sq_find
    let c:SqRows r in
        c.keyed@ if c.db@ Sqlite.path@ SQ_MISUSE c.table@ SqTable.name@ "sq_find is for a walk of a table by its rowids (%s)" sprintf _sq_fail end
        # (it is there: many rows of a join have the same key)
        c.rowid@ r == if c.state@ 1 == c.stays@ and c.writes@ c.db@ Sqlite.writes@ == and if 1 ret end end
        1 c.stays!
        c r _sq_seek_rowid if
            c _sq_here
            c.rowid@ r == if 1 c.state! 1 ret end
        end
        2 c.state!  c __sq_texts_drop
        0
    end
end

# Goes to the last row of the page that the walk, forwards and without a limit,
# is on: over so many rows.
[* | c:SqRows] -> [* | n:int]
word _sq_page_rest
    let c:SqRows in
        c _sq_top c.depth@ let p:SqPage d in
            p.kind@ 8 < c.writes@ c.db@ Sqlite.writes@ != or if 0 ret end
            p.cells@ 1 - d c.at@[] - let n in
                n if d p.cells@ 1 - c.at![] c _sq_here end
                n
            end
        end
    end
end

# How many rows the walk has.  Without limits the rows are only counted, not
# read.  The walk is before its first row again.
[* | c:SqRows] -> [* | n:int]
word sq_count
    0 let c:SqRows n in
        c sq_rewind drop
        c.from@ 0 == c.to@ 0 == and c.none@ 0 == and c.low@ 0x8000000000000000 == and c.high@ 0x7fffffffffffffff == and not if
            while c sq_next do 1 n+! end
        else
            c _sq_start c _sq_leftmost
            c _sq_settle let on in
                while on do
                    c _sq_top c.depth@ let p:SqPage d in
                        p.kind@ 8 >= if
                            p.cells@ d c.at@[] - n+!
                            d p.cells@ c.at![]
                            c _sq_settle on!
                        else 1 n+! c _sq_step on! end
                    end
                end
            end
        end
        c sq_rewind _sq_leave
        n
    end
end

# ---------------------------------------------------------------------------
#  Values
# ---------------------------------------------------------------------------

const SQ_ROWID -2               # as a column: the rowid

# The row of the table that an index's walk is on.
[* | c:SqRows] -> [* | own:SqRows]
word _sq_own
    let c:SqRows in
        c.own@ 0 == if c.db@ c.table@ 0 as SqIndex _sq_rows_make c.own! end
        c.own_on@ if c.own@ ret end
        c __sq_not_changed
        c.own@ c.table@ let own:SqRows t:SqTable in
            own __sq_texts_drop  0 own.want!  1 own.stays!
            t.keyed@ if
                c.own_key@ 0 == if sq_values_new c.own_key! end
                c.own_key@ sq_values_clear
                t.key@ let key:SqIndex in
                    key.count@ for i in
                        key i sq_key_at let k:SqKey in
                            c.index@ let ix:SqIndex in
                                ix.keys@ da_len for j in
                                    ix j sq_key_at let l:SqKey in
                                        l.column@ k.column@ == and-if l.collation_name@ k.collation_name@ streq_ci end if
                                            c j _sq_field not if c "an index's entry has too few values" _sq_row_damaged end
                                            c.db@ c.own_key@ k c.value.addr as SqValue 1 _sq_key_add
                                            break
                                        end
                                    end
                                end
                            end
                        end
                    end
                    c.db@ key key.count@ _sq_key_order_known
                    own c.own_key@ 0 _sq_seek_key and-if own _sq_here own key c.own_key@ _sq_key_order 0 == end
                end
            else own c sq_rowid _sq_seek_rowid and-if own _sq_here own.rowid@ c sq_rowid == end end
            not if c "an index has an entry for a row that its table does not have" _sq_row_damaged end
            1 c.own_on!
            own
        end
    end
end

# The rowid of the row (a table WITHOUT ROWID has none: an error).
[* | c:SqRows] -> [* | rowid:int]
word sq_rowid
    let c:SqRows in
        c.state@ 1 != if c.db@ Sqlite.path@ SQ_MISUSE "a value is read, but the walk is on no row" str_copy _sq_fail end
        c.keyed@ not if c.rowid@ ret end
        c.table@ SqTable.keyed@ if c.db@ Sqlite.path@ SQ_MISUSE c.table@ SqTable.name@ "%s is a table WITHOUT ROWID" sprintf _sq_fail end
        c c.index@ SqIndex.keys@ da_len 1 - _sq_field
        and-if c.value.kind@ SqKind.int == end not if c "an index's entry has no rowid" _sq_row_damaged end
        c.value.v@
    end
end

# The value just read by another walk is c's value.
[*, c:SqRows | from:SqRows] -> [*]
word __sq_took
    let c:SqRows from:SqRows in c.value.addr from.value.addr SqValue.size memcpy 2drop 1 c.raw! end
end

# Reads the column's value of this row into c.value.
[*, c:SqRows | col:int] -> [*]
word _sq_get
    let c:SqRows col in
        col SQ_ROWID == col c.table@ SqTable.rowid@ == col 0 >= and or if
            c sq_rowid let r in SqKind.int c.value.kind! r c.value.v! end
            ret
        end
        c.state@ 1 != if c.db@ Sqlite.path@ SQ_MISUSE "a value is read, but the walk is on no row" str_copy _sq_fail end
        c.table@ let t:SqTable in
            col t sq_column_count u>= if c.db@ Sqlite.path@ SQ_MISUSE t.name@ col "the table %s has no column of number %d" sprintf _sq_fail end
            t col sq_column_at -1 let cd:SqColumn slot in
                cd.slot@ 0 < if
                    c.db@ Sqlite.path@ SQ_UNSUPPORTED t.name@ cd.name@ "the column %s.%s is computed when it is read: the file has no value for it" sprintf _sq_fail
                end
                c.index@ if
                    c.index@ let ix:SqIndex in
                        ix.keys@ da_len for i in ix i sq_key_at SqKey.column@ col == if i slot! break end end
                    end
                    slot 0 >= if
                        c slot _sq_field not if c "an index's entry has too few values" _sq_row_damaged end
                        1 c.raw!
                    end
                end
                slot 0 < if
                    # (the values that the row is found by are read whole)
                    c.index@ if c.want@ 0 c.want! c _sq_own swap c.want! else c end let from:SqRows in
                        c.want@ from.want!
                        from cd.slot@ _sq_field
                        from c != if 0 from.want! end
                        if
                            from c != if c from __sq_took else 1 c.raw! end
                        else
                            # the row is older than the column
                            cd.has_default@ cd.default_known@ not and if
                                c.db@ Sqlite.path@ SQ_UNSUPPORTED t.name@ cd.name@ "the default of %s.%s is an expression" sprintf _sq_fail
                            end
                            c.value.addr cd.default.addr SqValue.size memcpy 2drop
                            0 c.raw!
                        end
                    end
                end
                # (a whole number is kept as an integer, to save room)
                cd.affinity@ SqAffinity.real == c.value.kind@ SqKind.int == and if
                    c.value.v@ int>float c.value.v!  SqKind.real c.value.kind!
                end
            end
        end
    end
end

# The column's value as it is, in one look; a text (in UTF-8) or a blob is
# good until the walk goes on.
[*, c:SqRows, col:int | to:SqValue] -> [*]
word _sq_get_to
    let c:SqRows col to:SqValue in
        c col _sq_get
        c.value.kind@ let k:SqKind in
            k to.kind!
            k SqKind.text >= if
                k SqKind.text == if c _sq_utf8 else c.value.v@ c.value.n@ end to.n! to.v!
            else k SqKind.null == if 0 else c.value.v@ end to.v! 0 to.n! end
        end
    end
end

# Where the walk's records have the column: for _sq_slot_to; -1 when they
# have not, -2 when it is the walk's rowid.  (Twice the place, and 1 when its
# whole numbers are reals.)
[*, c:SqRows | col:int] -> [* | slot:int]
word _sq_slot
    let c:SqRows col in
        c.table@ let t:SqTable in
            col SQ_ROWID == col 0 >= col t.rowid@ == and or if
                # (an index has it last)
                t.keyed@ if -1 elif c.index@ if c.index@ SqIndex.keys@ da_len 1 - 2 * else -2 end ret
            end
            col 0 < if -1 ret end
            t col sq_column_at let cd:SqColumn in
                cd.slot@ let slot in
                    c.index@ if
                        -1 slot!
                        c.index@ SqIndex.keys@ let keys in keys da_len for i in keys i da_get SqKey.column@ col == if i slot! break end end end
                    end
                    slot 0 < if -1 else slot 2 * cd.affinity@ SqAffinity.real == bor end
                end
            end
        end
    end
end

# The same as _sq_get_to; 0 when it is to be asked instead.
[*, c:SqRows, slot:int | to:SqValue] -> [* | there:bool]
word _sq_slot_to
    let c:SqRows slot to:SqValue in
        slot 0 == c.have@ 2 >= and if
            # (most often the first column is an integer, whose place is known)
            c.rec@ be16@ let first in
                first 255 band first 8 shr let t at in
                    t 1 - 6 u< at 128 < and and-if t _sq_size_of at + c.have@ <= end if
                        to c.rec@ at + t _sq_value_read  0 to.n!
                        1 ret
                    end
                end
            end
        end
        c.db@ Sqlite.encoding@ 1 == if
            slot 1 shr 7 u< c.parsed@ 0 == and if
                # (one of the first: the types before it, when they are short, say where)
                c.rec@ dup u8@ slot 1 shr let rec at k in
                    at k 1 + > at 128 < and if
                        rec 1 + u8@ let t in
                            1 k 1 + range i in
                                t 127 > if break end
                                t _sq_size_of at+!
                                rec i 1 + + u8@ t!
                            end
                            t 1 - 7 u< t 12 - 116 u< or and-if t _sq_size_of at + c.have@ <= end if
                                to rec at + t _sq_value_read
                                t 12 < if
                                    0 to.n!
                                    slot 1 band if to.kind@ SqKind.int == if SqKind.real to.kind! to.v@ int>float to.v! end end
                                    to.kind@ SqKind.null == if 0 to.v! end
                                end
                                1 ret
                            end
                        end
                    end
                end
            end
            c slot 1 shr to _sq_field_to not if 0 ret end
            to.kind@ SqKind.text < if 0 to.n! to.kind@ SqKind.null == if 0 to.v! end end
            to.kind@ SqKind.int == if slot 1 band if SqKind.real to.kind! to.v@ int>float to.v! end end
            1 ret
        end
        c slot 1 shr _sq_field not if 0 ret end
        c.value.kind@ let k:SqKind in
            k to.kind!
            k SqKind.int == slot 1 band and if SqKind.real to.kind! c.value.v@ int>float to.v! 0 to.n!
            elif k SqKind.text < if k SqKind.null == if 0 else c.value.v@ end to.v! 0 to.n!
            else
                1 c.raw!
                k SqKind.text == if c _sq_utf8 else c.value.v@ c.value.n@ end to.n! to.v!
            end
        end
        1
    end
end

# The same for what the value is, without its bytes (v is 0 then): a blob's
# length, and a text's when only its kind is wanted.  A long row is not read for that.
[*, c:SqRows, slot:int, to:SqValue | kind_only:bool] -> [* | there:bool]
word _sq_slot_look
    let c:SqRows slot to:SqValue kind_only in
        c slot 1 shr __sq_field_find not if 0 ret end
        c.types@ slot 1 shr 8 * + @ let t in
            t 12 >= t 1 band kind_only not and not and if
                t 1 band if SqKind.text else SqKind.blob end to.kind!  0 to.v!  t _sq_size_of to.n!  1 ret
            end
            # (a double can be none, that is NULL)
            kind_only t 7 != and if
                t 0 == if SqKind.null elif slot 1 band if SqKind.real else SqKind.int end to.kind!  0 to.v!  0 to.n!  1 ret
            end
        end
        c slot to _sq_slot_to
    end
end

# What the value in the column is: SqKind.null, int, real, text or blob.
[*, c:SqRows | col:int] -> [* | kind:SqKind]
word sq_kind
    let c:SqRows col in
        defer 0 c.want! end
        1 c.want!  c col _sq_get
        c.value.kind@
    end
end

[*, c:SqRows | col:int] -> [* | bool]
word sq_null? sq_kind SqKind.null == end

# The buffer's text, kept until the next row.  Frees sb.
[*, c:SqRows | sb:ptr] -> [*, addr:ptr | len:int]
word __sq_own_text
    let c:SqRows sb in
        sb '\0' strbuf_append_char drop
        sb strbuf_detach let a n in c.texts@ a da_push c.texts!  a n 1 - end
    end
end

# The text or blob in c.value; a text as UTF-8.
[* | c:SqRows] -> [*, addr:ptr | len:int]
word _sq_utf8
    let c:SqRows in
        c.value.addr as SqValue let v:SqValue in
            v.kind@ SqKind.text == c.raw@ and c.db@ Sqlite.encoding@ 1 != and if
                c v.n@ 16 + strbuf_new v.v@ as ptr v.n@ c.db@ Sqlite.encoding@ 3 == _sq_utf16>utf8 __sq_own_text
            else v.v@ as ptr v.n@ end
        end
    end
end

# The value as an integer: a real cut off, a text's number at its start, 0
# for NULL.
[*, c:SqRows | col:int] -> [* | n:int]
word sq_int
    let c:SqRows col in
        c col _sq_get
        c.value.v@ let v in
            c.value.kind@ match
                [SqKind.int] => v
                [SqKind.null] => 0
                [SqKind.real] =>
                    v as float let x:float in
                        x -9223372036854775808.0 f<= if 0x8000000000000000
                        elif x 9223372036854775807.0 f>= if 0x7fffffffffffffff
                        else x float>int end
                    end
                [_] => c _sq_utf8 _sq_text_int drop
            end
        end
    end
end

# The value as a double, 0.0 for NULL.
[*, c:SqRows | col:int] -> [* | float]
word sq_real
    let c:SqRows col in
        c col _sq_get
        c.value.kind@ match
            [SqKind.int] => c.value.v@ int>float
            [SqKind.null] => 0.0 as float
            [SqKind.real] => c.value.v@ as float
            [_] => c _sq_utf8 _sq_text_real
        end
    end
end

# The value as a text, in UTF-8; of a number its digits, "" for NULL.  It is
# good until the walk goes to another row.
[*, c:SqRows | col:int] -> [*, addr:ptr in c | len:int]
word sq_text
    let c:SqRows col in
        c col _sq_get
        c.value.kind@ match
            [SqKind.null] => ""
            [SqKind.int] => c 24 strbuf_new c.value.v@ strbuf_append_int __sq_own_text
            [SqKind.real] => c 32 strbuf_new c.value.v@ as float _sq_real_text __sq_own_text
            [_] => c _sq_utf8
        end
    end
end

# The value's bytes.  (sq_text gives the same for a blob; of a text both give
# UTF-8.)
[*, c:SqRows | col:int] -> [*, addr:ptr in c | len:int]
word sq_blob sq_text end

# The value's first bytes as sq_text gives them, at most `most` (1 or more;
# a character is not cut in two), and how long a text or blob is in the
# file.  Of one that goes over many pages only the first are read.
[*, c:SqRows, col:int | most:int] -> [*, addr:ptr, len:int | total:int]
word sq_start
    let c:SqRows col most in
        defer 0 c.want! end
        most 1 max most!
        most 8 + c.want!  c col _sq_get
        c.value.addr as SqValue let v:SqValue in
            v.kind@ is? [SqKind.text | SqKind.blob] not if
                c col sq_text let s:str in s s.len end ret
            end
            v.n@ let total in
                # (at most `most` bytes, but whole numbers of 16 bits)
                v.n@ most 7 + -2 band min v.n!
                c _sq_utf8 let s:str in
                    s.len most > if
                        most s.len!
                        v.kind@ SqKind.text == if
                            while s.len 0 > and-if s.ptr s.len + u8@ 0xc0 band 0x80 == end do -1 s.len+! end
                        end
                    end
                    s total
                end
            end
        end
    end
end

# Appends the value as sq_text gives it.
[*, sb:ptr, c:SqRows | col:int] -> [* | sb:ptr]
word sq_append sq_text strbuf_append end

# Adds all values of the row to the list (its table's columns, in order).
[*, vs:SqValues | c:SqRows] -> [*]
word sq_values_row
    SqValue.size halloc as SqValue let vs:SqValues c:SqRows v:SqValue in
        defer v hfree end
        c.table@ sq_column_count for i in
            c i _sq_get
            v c.value.addr SqValue.size memcpy 2drop
            v.kind@ SqKind.text == if c _sq_utf8 v.n! v.v! end
            vs v _sq_add_value
        end
    end
end

# ---------------------------------------------------------------------------
#  The tables of the file
# ---------------------------------------------------------------------------

# A number below 256 of the name, the same in either case.
[*, p:ptr | n:int] -> [* | place:int]
word __sq_name_place
    0 let p n h in
        n for p u8@ 32 bor h 31 * + h! 1 p+! end
        h dup 8 shr bxor 255 band
    end
end
wrapping

# The table is one of the file's from now on.
[*, db:Sqlite | t:SqTable] -> [*]
word _sq_table_known
    let db:Sqlite t:SqTable in
        db.tables@ t da_push db.tables!
        # (at the end: of two with a name the first is found)
        db.tables_named.addr t.name@ __sq_name_place 8 * + let at in
            while at @ do at @ as SqTable SqTable.named.addr at! end
            at t !
        end
    end
end

# The table with that name, or 0.
[*, db:Sqlite | name:str] -> [* | t:SqTable]
word _sq_named
    let db:Sqlite name:str in
        db.tables_named.addr name __sq_name_place 8 * + @ as SqTable let t:SqTable in
            while t do t.name@ name streq_ci if t ret end t.named@ t! end
        end
        name "sqlite_schema" streq_ci name "sqlite_master" streq_ci or if db.schema@ else 0 as SqTable end
    end
end

[*, db:Sqlite | name:str] -> [* | ix:SqIndex]
word _sq_index_named
    let db:Sqlite name:str in
        db.near@ if db.near@ SqIndex.name@ name streq if db.near@ ret end end
        db.indexes_named.addr name __sq_name_place 8 * + @ as SqIndex let ix:SqIndex in
            while ix do ix.name@ name streq_ci if ix db.near! ix ret end ix.named@ ix! end
        end
        # (one that a damaged file lists twice has the later name)
        db.tables@ da_len for i in
            db.tables@ i da_get let t:SqTable in
                t sq_index_count for j in
                    t j sq_index_at let ix:SqIndex in ix.name@ name streq_ci if ix db.near! ix ret end end
                end
            end
        end
        0 as SqIndex
    end
end

# The table of a row of the schema.
[*, db:Sqlite, c:SqRows | form:SqForm] -> [*]
word __sq_add_table
    let db:Sqlite c:SqRows form:SqForm in
        c 4 sq_text let sql:str in
            c 3 sq_int 0 == form SqForm.table == and if SqForm.virtual form! end
            db.arena@ form SqForm.table == if sql else "" end db.format@ _sq_table_read let t:SqTable in
                form SqForm.table != if "" t.problem!  db.arena@ sql arena_strdup t.sql! end
                db t.db!  form t.form!  c 3 sq_int t.root!
                db.arena@ c 1 sq_text arena_strdup t.name!
                t.key@ if t.key@ t.root@ SqIndex.root! end
                t.uniques@ da_len for i in t.uniques@ i da_get t SqIndex.table! end
                db t _sq_table_known
            end
        end
    end
end

# The index of a row of the schema.
[*, db:Sqlite | c:SqRows] -> [*]
word __sq_add_index
    let db:Sqlite c:SqRows in
        db c 2 sq_text _sq_named let t:SqTable in
            t 0 == t db.schema@ == or if ret end
            c 4 sq_text c 1 sq_text 0 as SqIndex let sql:str name:str ix:SqIndex in
                sql.len if
                    db.arena@ sql t db.format@ _sq_index_read ix!
                else
                    # one that SQLite made has a number: the how manieth key it is for
                    name 17 min "sqlite_autoindex_" streq_ci if
                        name '_' last_index_of_byte 1 + let at in
                            name.ptr at + name.len at - parse_int not if drop 0 end 1 - let n in
                                n t.uniques@ da_len u< if t.uniques@ n da_get ix! end
                            end
                        end
                    end
                    ix 0 == ix t.key@ == or if
                        db.arena@ "" t db.format@ _sq_index_read ix!
                        "the statement of its table does not tell what it is on" ix.problem!
                    end
                end
                c 3 sq_int ix.root!
                db.arena@ name arena_strdup ix.name!
                t.indexes@ ix da_push t.indexes!
                t sq_index_count 1 - for j in t j sq_index_at ix == if ret end end
                db.indexes_named.addr ix.name@ __sq_name_place 8 * + let at in
                    while at @ do at @ as SqIndex SqIndex.named.addr at! end
                    at ix !
                end
            end
        end
    end
end

[*, tables:ptr | arena:ptr] -> [*]
word __sq_tables_end
    let ts arena in
        ts da_len for i in ts i da_get as SqTable _sq_table_lists_free end
        ts da_free  arena arena_free
    end
end

# Reads which tables there are.  Those from before a change are kept, for
# who still has one: stale says so.
[* | db:Sqlite] -> [*]
word _sq_tables_read
    let db:Sqlite in
        0 db.near!
        db.tables@ if
            db.tables@ da_len for i in
                db.tables@ i da_get let t:SqTable in
                    1 t.stale!
                    t sq_index_count for j in t j sq_index_at 1 SqIndex.stale! end
                end
            end
            db.schemas@ db.tables@ da_push db.arena@ da_push db.schemas!
        end
        db.tables_named.addr 2048 memzero  db.indexes_named.addr 2048 memzero
        16 da_new db.tables!  8192 arena_new_heap db.arena!  0 db.cookie!
        db.pages@ 0 == if ret end
        2 for pass in
            db db.schema@ 0 as SqIndex _sq_rows_make let c:SqRows in
                defer c _sq_rows_end end
                while c sq_next do
                    c 0 sq_text let what:str in
                        what "index" streq if pass 1 == if db c __sq_add_index end
                        elif what "table" streq if pass 0 == if db c SqForm.table __sq_add_table end
                        elif what "view" streq if pass 0 == if db c SqForm.view __sq_add_table end
                        elif what "trigger" streq if
                            pass 1 == if db c 2 sq_text _sq_named let t:SqTable in t if 1 t.triggers+! end end end
                        end
                    end
                end
            end
        end
        db.head.addr 40 + be32@ db.cookie!  0 db.near!
    end
end

# Keeps the file as it is now, until sq_release: several walks see one state
# of it.  (Each walk does so for itself.)
[* | db:Sqlite] -> [*]
word sq_hold
    let db:Sqlite in
        1 db.holds+!
        db.holds@ 1 > if ret end
        defer on-failure db sq_release end
        db __sq_begin
        db.tables@ if db.head.addr 40 + be32@ db.cookie@ != else 1 end if db _sq_tables_read end
    end
end

# Opens a database file for reading.  An empty file is a database without
# tables.
[*, path:ptr | len:int] -> [* | db:Sqlite]
word sq_open
    let path:str in
        path O_RDONLY O_CLOEXEC bor 0 _sq_open_file let fd in
            fd 0 < if path fd fd as Err strerror "cannot open it: %s" sprintf _sq_fail end
            fd as Fd path _sq_new let db:Sqlite in
                defer on-failure db sq_close end
                db sq_hold db sq_release
                db
            end
        end
    end
end
must-use

# A Sqlite for the open file; nothing is read yet.
[*, fd:Fd | path:str] -> [* | db:Sqlite]
word _sq_new
    Sqlite.size halloc as Sqlite let fd:Fd path:str db:Sqlite in
        db Sqlite.size memzero
        path str_copy db.path!  fd db.fd!
        5000 db.wait!  2097152 db.cache!  33554432 db.sort_room!  1 db.encoding!  4 db.format!
        -1 as Fd db.wal_fd!  -1 as Fd db.shm_fd!
        256 db.bucket_count!  2048 blk_alloc0 db.buckets!
        2 da_new db.schemas!  32 strbuf_new db.text!
        1024 arena_new_heap let arena in
            arena "CREATE TABLE sqlite_schema(type TEXT, name TEXT, tbl_name TEXT, rootpage INTEGER, sql TEXT)" 4 _sq_table_read let t:SqTable in
                db t.db!  1 t.root!  "sqlite_schema" t.name!  t db.schema!
                2 da_new t da_push arena swap let ts in db.schemas@ ts da_push swap da_push db.schemas! end
            end
        end
        db
    end
end

# Removes the -shm file that this Sqlite made, when nobody else has the
# database open.
[* | db:Sqlite] -> [*]
word __sq_shm_remove
    let db:Sqlite in
        db.path@ O_RDWR O_CLOEXEC bor 0 _sq_open_file let fd in
            fd 0 < if ret end
            db fd as Fd 1 _SQ_SHARED 510 _sq_lock 0 == if
                db "-shm" _sq_beside let path:str in path.ptr syscall.unlink drop path str_free end
            end
            fd as Fd close ignore
        end
    end
end

# Closes the file and frees all of it: the tables too.  The walks are freed
# before.
[* | db:Sqlite] -> [*]
word sq_close
    let db:Sqlite in
        db.finish@ if db db.finish@ call end
        db.statements@ if db db.statements_end@ call end
        db.walks@ if db.path@ SQ_MISUSE "sq_close, but a walk is not freed yet" str_copy _sq_fail end
        db _sq_cache_drop
        while db.spare@ do db.spare@ let c:SqRows in c.own@ db.spare!  c __sq_rows_drop end end
        db.spare_count@ for i in i db.spare_keys@[] as SqValues sq_values_free end
        db.text@ strbuf_free
        db.run@ if db.run@ _SQ_RUN blk_free end
        while db.pieces@ do db.pieces@ let m:SqPiece in db m __sq_piece_out m m.bytes@ map_free end end
        db _sq_unlock
        db.wal_fd@ 0 >= if db.wal_fd@ close ignore end
        db.shm_fd@ 0 >= if db.shm_fd@ close ignore end
        db.shm_made@ if db __sq_shm_remove end
        db.fd@ close ignore
        db.frames@ if db.frames@ hm_free end
        db.tables@ if db.tables@ db.arena@ __sq_tables_end end
        db.schemas@ let old in
            old da_len 2 / for i in old i 2 * da_get old i 2 * 1 + da_get __sq_tables_end end
            old da_free
        end
        db.buckets@ db.bucket_count@ 8 * blk_free
        db.path@ str_free
        db hfree
    end
end

# The table, or an error.
[*, db:Sqlite | name:str] -> [* | t:SqTable]
word _sq_find_table
    let db:Sqlite name:str in
        db name _sq_named let t:SqTable in
            t 0 == if db.path@ SQ_NOT_FOUND name "there is no table %s" sprintf _sq_fail end
            t
        end
    end
end

# How many tables, views and virtual tables there are (as of the last time
# the file was read; sq_table and the walks look again).
[* | db:Sqlite] -> [* | n:int]
word sq_table_count Sqlite.tables@ da_len end

# Table i, from 0, in the order in which they were made.  (A walk in a loop
# over them may find that another program made or dropped one, and the
# numbers are others then: sq_hold before the loop.)
[*, db:Sqlite | i:int] -> [* | t:SqTable]
word sq_table_at
    let db:Sqlite i in
        i db.tables@ da_len u>= if db.path@ SQ_MISUSE i "there is no table number %d" sprintf _sq_fail end
        db.tables@ i da_get
    end
end

# Whether there is a table (or view) of that name.
[*, db:Sqlite | name:str] -> [* | bool]
word sq_has_table?
    let db:Sqlite name:str in db sq_hold db sq_release db name _sq_named 0 != end
end

# The table with that name (in either case); none is an error.  It is good
# until sq_close; when the tables change it is what the table was.
[*, db:Sqlite | name:str] -> [* | t:SqTable]
word sq_table
    let db:Sqlite name:str in db sq_hold db sq_release db name _sq_find_table end
end

# The index with that name; none is an error.
[*, db:Sqlite | name:str] -> [* | ix:SqIndex]
word sq_index
    let db:Sqlite name:str in
        db sq_hold db sq_release
        db name _sq_index_named let ix:SqIndex in
            ix 0 == if db.path@ SQ_NOT_FOUND name "there is no index %s" sprintf _sq_fail end
            ix
        end
    end
end

# ---------------------------------------------------------------------------
#  Making a walk
# ---------------------------------------------------------------------------

# An error when the rows are not in the file, or not known how.
[*, db:Sqlite, t:SqTable | ix:SqIndex] -> [*]
word _sq_readable
    let db:Sqlite t:SqTable ix:SqIndex in
        t.form@ SqForm.view == if db.path@ SQ_UNSUPPORTED t.name@ "%s is a view: its rows are not in the file" sprintf _sq_fail end
        t.form@ SqForm.virtual == if db.path@ SQ_UNSUPPORTED t.name@ "%s is a virtual table: its rows are not in the file as those of others" sprintf _sq_fail end
        t.problem@ nip if db.path@ SQ_UNSUPPORTED t.name@ t.problem@ "the statement that made the table %s is not understood: %s" sprintf _sq_fail end
        ix and-if ix.problem@ nip end if db.path@ SQ_UNSUPPORTED ix.name@ ix.problem@ "the index %s is not understood: %s" sprintf _sq_fail end
    end
end

# A walk over all rows of the table, in the order of their rowids (WITHOUT
# ROWID: of the primary key).  Free it with sq_rows_free, or give it to
# sq-each.
[*, db:Sqlite | name:str] -> [* | c:SqRows]
word sq_rows
    let db:Sqlite name:str in
        db sq_hold
        defer on-failure db sq_release end
        db name _sq_find_table let t:SqTable in
            db t 0 as SqIndex _sq_readable
            db t 0 as SqIndex _sq_rows_make
        end
    end
end
must-use

# The same for a table that sq_table or sq_table_at gave.
[* | t:SqTable] -> [* | c:SqRows]
word sq_rows_of
    let t:SqTable in t.db@ as Sqlite t.name@ sq_rows end
end
must-use

# A walk over the rows of an index's table in the index's order.  A partial
# index has not all rows of the table.
[*, db:Sqlite | index:str] -> [* | c:SqRows]
word sq_rows_by
    let db:Sqlite name:str in
        db sq_hold
        defer on-failure db sq_release end
        db name _sq_index_named let ix:SqIndex in
            ix 0 == if
                # (the primary key of a table WITHOUT ROWID is the table)
                db name _sq_named let t:SqTable in
                    t and-if t.keyed@ end if db t 0 as SqIndex _sq_readable db t 0 as SqIndex _sq_rows_make ret end
                end
                db.path@ SQ_NOT_FOUND name "there is no index %s" sprintf _sq_fail
            end
            db ix.table@ ix _sq_readable
            db ix.table@ ix _sq_rows_make
        end
    end
end
must-use

# A walk of one row, or none: that with the rowid.
[*, db:Sqlite, table:str | rowid:int] -> [* | c:SqRows]
word sq_row
    let db:Sqlite name:str r in
        db name sq_rows let c:SqRows in
            defer on-failure c sq_rows_free end
            c.keyed@ if db.path@ SQ_MISUSE name "%s is a table WITHOUT ROWID: sq_where_int and sq_where_text find by its key" sprintf _sq_fail end
            r c.low!  r c.high!
            c
        end
    end
end
must-use

# A walk over the rows that have the key: values for the first columns of the
# index (or, given a table WITHOUT ROWID, of its primary key).
[*, db:Sqlite, index:str | key:SqValues] -> [* | c:SqRows]
word sq_where
    let db:Sqlite name:str key:SqValues in
        db name sq_rows_by let c:SqRows in
            defer on-failure c sq_rows_free end
            c key sq_only
        end
    end
end
must-use

# The rows whose first column in the index is this text.
[*, db:Sqlite, index:str | s:str] -> [* | c:SqRows]
word sq_where_text
    let db:Sqlite name:str s:str in db _sq_key_take let key:SqValues in
        defer db key _sq_key_give end
        key s sq_add_text
        db name key sq_where
    end end
end
must-use

# The rows whose first column in the index is this integer.
[*, db:Sqlite, index:str | n:int] -> [* | c:SqRows]
word sq_where_int
    let db:Sqlite name:str n in db _sq_key_take let key:SqValues in
        defer db key _sq_key_give end
        key n sq_add_int
        db name key sq_where
    end end
end
must-use

# The number of the column in the walk's table; `rowid` too (SQ_ROWID).  No
# such column is an error.
[*, c:SqRows | name:str] -> [* | col:int]
word sq_col
    let c:SqRows name:str in
        c.table@ let t:SqTable in
            t name sq_column let i in
                i 0 >= if i ret end
                t.keyed@ not if
                    name "rowid" streq_ci name "oid" streq_ci or name "_rowid_" streq_ci or if SQ_ROWID ret end
                end
                c.db@ Sqlite.path@ SQ_NOT_FOUND t.name@ name "the table %s has no column %s" sprintf _sq_fail
            end
        end
    end
end

# Reads what stands between sq-each and its `in`: the name for the walk (nil
# for none), the columns' names and their kinds (lexemes).
[* | tpl:any] -> [*, cursor:any, columns:any | kinds:any]
word __sq-each-names
    list-new list-new nil let tpl cols kinds cursor in
        begin
            ct-parser-eof? if "[sq-each-invalid] 'sq-each' without 'in': write 'sq-each NAME:KIND ... in BODY end'" ct-parser-error end
            ct-parser-consume let tok in
                tok token-lexeme let s in
                    s "in" string-equal? if break end
                    s ":" string-split let parts in
                        parts 0 list-get identifier? parts list-length 3 < and not if
                            "[sq-each-invalid] sq-each: '" s string-append "' is no name with a kind" string-append ct-parser-error
                        end
                        parts list-length 2 == if
                            cols tok parts 0 list-get token-with-lexeme list-append cols!
                            kinds parts 1 list-get list-append kinds!
                        else
                            cursor nil? not if "[sq-each-invalid] sq-each: '" s string-append "' has no kind (a column is NAME:str, NAME:int or NAME:float; one name without a kind is the walk's)" string-append ct-parser-error end
                            tok cursor!
                        end
                    end
                end
            end
        again
        cursor cols kinds
    end
end
compile-only

# `WALK sq-each NAME:KIND ... in BODY end` runs BODY for each row of the walk
# (sq_rows, sq_row, sq_where_...), with the columns of these names as locals:
# `:str` as sq_text gives it, `:float` as sq_real, `:int` (or any other kind)
# as sq_int; `rowid:int` is the rowid.  The columns are looked up once, before
# the first row.  A name without a kind is the walk itself, for its other
# words (`c` in `sq-each c name:str in`).  The walk is freed when the loop is
# left: at its end, by break or ret, or by a throw.
[*] -> [*]
word sq-each
    ct-parser-current let tpl in
        tpl __sq-each-names let cursor cols kinds in
            ct-parser-collect-block not if drop "[sq-each-invalid] 'sq-each' without 'end'" ct-parser-error end
            let body in
                cursor nil? if tpl "__sq_walk" token-with-lexeme cursor! end
                `let $( cursor token-lexeme ":SqRows" string-append cursor swap token-with-lexeme ) in defer $( cursor ) sq_rows_free end` emit
                cols list-length let n in
                    n if
                        n for i in
                            cols i list-get let col in
                                `$( cursor ) $( col "\"" col token-lexeme string-append "\"" string-append token-with-lexeme ) sq_col` emit
                            end
                        end
                        `let` emit
                        n for i in `$( tpl "__sq_col_" i int>string string-append token-with-lexeme )` emit end
                        `in` emit
                    end
                    `while $( cursor ) sq_next do` emit
                    n if
                        n for i in
                            kinds i list-get let kind in
                                `$( cursor ) $( tpl "__sq_col_" i int>string string-append token-with-lexeme )` emit
                                kind "str" string-equal? if `sq_text` emit
                                elif kind "float" string-equal? if `sq_real` emit
                                else `sq_int` emit end
                            end
                        end
                        `let` emit
                        n for i in
                            cols i list-get let col in
                                `$( col col token-lexeme ":" string-append kinds i list-get string-append token-with-lexeme )` emit
                            end
                        end
                        `in` emit
                    end
                    body list>syntax emit
                    n if `end` emit end
                    `end` emit
                    n if `end` emit end
                    `end` emit
                end
            end
        end
    end
end
immediate
compile-only

[*] -> [*]
word __sq-register "sq-each" ct-parser-register-block-opener end
compile-only
compile-time __sq-register
