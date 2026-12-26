# l2dbview - `l2 dbview FILE`: what is in a SQLite database file, in the
# terminal
#
#   l2 dbview shop.db             its tables (q quits, ? helps)
#   l2 dbview shop.db users       the rows of a table
#   l2 dbview shop.db --query "SELECT count(*) FROM users"
#
# stdlib/sqlite.sl reads the file, libs/dbview.sl has the rows a window at a
# time, dbview_sql.sl answers queries (dbview_out.sl writes the answer as a
# text, dbview_complete.sl is Tab), dbview_edit.sl collects the changes and
# writes them, this file draws them (libs/tui.sl,
# tui_table.sl) and takes the keys.
# What takes long is done a slice at a time between two keys (`work`), so
# that the screen goes on and Esc ends it.

flags "--no-ct-run-main"
import stdlib.sl
import argparse.sl
import errno.sl
import except.sl
import fmt.sl
import fs.sl
import time.sl
import ../libs/tui.sl
import ../libs/tui_table.sl
import ../libs/dbview.sl
import ../libs/dbview_complete.sl
import ../libs/dbview_edit.sl
import ../libs/dbview_out.sl
import ../libs/dbview_sql.sl

enum View tables rows query changes end
enum Mode normal ask sql card about help form sure end
enum Ask search text value go cell field end
enum Job none search sort end

const SLICE 20000000            # nanoseconds of work between two looks at the keys
const POLL 1000000000           # and between two at whether the file changed
const COPY_MOST 1000000         # a terminal takes no more on its clipboard
const CARD_MOST 65536           # so many bytes of one value on a card
const CELL_MOST 1000            # and in a cell of an answer
const ANSWER_MOST 100000        # rows of an answer that are kept
const PAST_MOST 1000            # statements that are remembered

# A table, view or index in the first list.
struct Item
    field t SqTable*
    field ix SqIndex*           # 0: it is the table
    field set DbvSet*           # its rows being counted
    field count i64             # -1: not known yet, -2: it has none, -3: damaged
end

# The rows of a table, all of them or some, and how they are looked at.
struct Page
    field before Page*          # what Backspace goes back to
    field set DbvSet*
    field t SqTable*
    field keys ptr              # its foreign keys
    field table TuiTable*
    field extra i64             # 1: the first column is the rowid, which is none of the table's
    field col i64               # the column the cursor is in
    field sort_col i64          # -1: the table's own order
    field sort_desc i64
    field last flag             # the cursor goes to the last row, when it is read
    field middle flag           # and here to the middle of the screen
    field stale flag            # the file changed since its rows were sorted
    field broken ptr            # a strbuf: why no more rows are read
    field finder DbvSet*        # what / looks for
    field find_col i64
    field title ptr             # a strbuf
end

struct App
    field f DbvFile*
    field scr ptr
    field view View
    field mode Mode
    field quit flag
    field wide flag
    # the tables
    field items ptr             # a da of Items
    field list TuiTable*
    field tables ptr            # (the file's da they were made of)
    # the rows
    field page Page*
    # what is being done
    field job Job
    field sort DbvSort*
    field dir i64               # the search goes 1 down, -1 up
    field wrapped flag          # and began again at the other end
    field wait_until i64        # another program has the file
    field waits i64
    field polled i64
    field gone flag             # another file has its name now
    # a question at the bottom
    field ask Ask
    field input ptr             # a tui input
    field words ptr             # a strbuf: what / looked for last
    # the query: its line, and the answer to the one that was run last
    field line ptr              # a tui input
    field asked ptr             # a strbuf: the statement that was run
    field query DbQuery*        # 0: there is none
    field answer TuiTable*
    field answer_col i64        # the column the cursor is in
    field sized flag            # the rows told on which side the columns' texts are
    field running flag
    field stepping flag         # it is the query that works on the file now
    field restarts i64
    field began i64
    field took i64              # nanoseconds
    field wrong ptr             # a strbuf: why there is no answer
    field older flag            # the file changed after it
    field past ptr              # the statements before, a strlist
    field past_at i64
    field draft ptr             # a strbuf: what was in the line before Up
    field saves flag            # they are kept in a file
    field offers ptr            # what Tab offers, 0: nothing
    field offer i64
    field offer_from i64        # where in the line it goes, and how long it is
    field offer_len i64
    # the changes that are not written yet
    field edits DbEdits*
    field lines ptr             # a da: what each line of their list is (line-of)
    field lines_of i64          # the version of the edits it was made of
    field changes TuiTable*
    field place SqValues*       # the row whose cell is asked for,
    field edit i64              # or the change
    field edit_col i64          # and the column
    field back Mode             # what a question goes back to
    field form TuiTable*        # a new row: its columns
    field notes ptr             # of the try to write them, or why it failed; 0: none
    field failed flag
    field clearing flag         # the question is whether to throw them away
    field leaving flag          # q was pressed: once more leaves them
    field look_row DbvRow*      # the last row whose change was looked up, while drawing
    field look DbeRow*
    field drawing flag
    # a window with a text
    field text ptr              # a tui view
    # a line said at the bottom, and until when
    field said ptr
    field said_until i64
end

# ---------------------------------------------------------------------------
#  Small things
# ---------------------------------------------------------------------------

#say [*, app:App | text:str] -> [*]
# Shows a line at the bottom for some seconds.
word say
    let app:App text:str in
        app.said@ strbuf_reset text strbuf_append app.said!
        monotonic_ns 5000000000 + app.said_until!
    end
end

#say-new [*, app:App | text:str] -> [*]
# The same with a new string, which it frees.
word say-new let app:App text:str in app text say text str_free end end

#add-count [*, sb:ptr | n:int] -> [* | sb:ptr]
# Appends the number in groups of three digits.
word add-count
    let sb n in
        # (int>str's text is good until its next one)
        n int>str let s:str in
            s.len for i in
                i 0 > s.len i - 3 % 0 == and if s.ptr i 1 - + c@ '-' != if sb ',' strbuf_append_char sb! end end
                sb s.ptr i + c@ strbuf_append_char sb!
            end
        end
        sb
    end
end

#error-text [*, app:App | err:ptr] -> [*, addr | len]
# What the error says, without the file's name before it.
word error-text
    let app:App err in
        err err_msg app.f@ if app.f@ DbvFile.path@ else "" end let msg:str path:str in
            msg path starts_with? path.len 0 > and if msg.ptr path.len + 2 + msg.len path.len - 2 - else msg end
        end
    end
end

#busy-error? [* | err:ptr] -> [* | flag:flag]
# Whether it is only that another program writes to the file now.
word busy-error? let err in err err_code SQ_LOCKED == end end

#quot-free [* | q:Quot] -> [*]
word quot-free let q:Quot in q if q qfree end end end

#table-free [* | table:TuiTable] -> [*]
# The table and its quotations.
word table-free
    let table:TuiTable in
        table.cells@ quot-free table.values@ quot-free table.style@ quot-free table.sorter@ quot-free
        table tui_table_free
    end
end

# ---------------------------------------------------------------------------
#  The tables
# ---------------------------------------------------------------------------

#item-at [*, app:App | row:int] -> [* | it:Item]
word item-at let app:App row in app.items@ row da_get as Item end end

#item-kind [* | it:Item] -> [*, addr | len]
word item-kind
    let it:Item in
        it.ix@ if
            it.ix@ let ix:SqIndex in
                ix.primary@ if "primary key" elif ix.unique@ if "unique index" elif ix.partial@ if "partial index" else "index" end
            end
        else it.t@ SqTable.form@ match [SqForm.view] => "view" [SqForm.virtual] => "virtual table" [_] => "table" end end
    end
end

#add-keys [*, sb:ptr | ix:SqIndex] -> [* | sb:ptr]
# Appends the columns the index is on.
word add-keys
    let sb ix:SqIndex in
        ix.count@ for i in
            i if sb ", " strbuf_append sb! end
            ix i sq_key_at let k:SqKey in
                sb k.column@ -2 == if "(expression)" else k.name@ end strbuf_append
                k.desc@ if " desc" strbuf_append end
                sb!
            end
        end
        sb
    end
end

#item-value [*, row:int, col:int | app:App] -> [* | n:int]
word item-value
    let row col app:App in
        app row item-at let it:Item in
            col match
                [2] => it.count@
                [3] => it.ix@ if it.ix@ SqIndex.count@ else it.t@ sq_column_count end
                [_] => it.ix@ if -1 else it.t@ sq_index_count end
            end
        end
    end
end

#item-cell [*, sb:ptr, row:int, col:int | app:App] -> [* | sb:ptr]
word item-cell
    let sb row col app:App in
        app row item-at let it:Item in
            col match
                [0] => sb it.ix@ if "  " strbuf_append it.ix@ SqIndex.name@ else it.t@ SqTable.name@ end strbuf_append
                [1] => sb it item-kind strbuf_append
                [2] =>
                    it.count@ match
                        [-1] => sb "..." strbuf_append
                        [-2] => sb
                        [-3] => sb "damaged" strbuf_append
                        [_] => sb it.count@ add-count
                    end
                [3] => it.ix@ it.t@ sq_column_count or if sb row col app item-value strbuf_append_int else sb end
                [4] => it.ix@ if sb else sb row col app item-value strbuf_append_int end
                [_] => it.ix@ if sb it.ix@ add-keys else
                    sb it.t@ let t:SqTable in
                        t sq_column_count 24 min for i in
                            i if ", " strbuf_append end
                            t i sq_column_at SqColumn.name@ strbuf_append
                        end
                    end
                end
            end
        end
    end
end

#items-free [* | app:App] -> [*]
word items-free
    let app:App in
        app.items@ da_len for i in
            app i item-at let it:Item in it.set@ if it.set@ dbv_set_free end it hfree end
        end
        app.items@ da_clear drop
    end
end

#item-new [*, app:App, t:SqTable | ix:SqIndex] -> [*]
word item-new
    let app:App t:SqTable ix:SqIndex in
        Item.size halloc as Item let it:Item in
            t it.t! ix it.ix! 0 it.set!
            t.form@ SqForm.table != t.problem@ nip or if -2 else -1 end it.count!
            app.items@ it da_push app.items!
        end
    end
end

#items-read [* | app:App] -> [*]
# Makes the list of what the file says it has.
word items-read
    let app:App in
        app items-free
        app.f@ DbvFile.db@ let db:Sqlite in
            db.tables@ app.tables!
            db sq_table_count for i in
                db i sq_table_at let t:SqTable in
                    app t 0 as SqIndex item-new
                    t sq_index_count for k in app t t k sq_index_at item-new end
                end
            end
        end
        app.list@ app.items@ da_len tui_table_set_count
        app.list@ tui_table_refresh
    end
end

#count-items [*, app:App | until:int] -> [* | done:flag]
# Counts the rows of the next table whose number is not known.
word count-items
    let app:App until in
        app.items@ da_len for i in
            app i item-at let it:Item in
                it.count@ -1 == if
                    # (an index of all rows has as many as its table, which is before it)
                    it.ix@ if it.ix@ SqIndex.partial@ not else 0 end if
                        i 1 - let k in
                            while app k item-at Item.ix@ do k 1 - k! end
                            app k item-at Item.count@ it.count!
                        end
                    else
                        try
                            it.set@ not if
                                app.f@ it.t@ SqTable.name@ dbv_set it.set!
                                it.ix@ if it.set@ it.ix@ SqIndex.name@ dbv_by end
                            end
                            it.set@ until dbv_count_step if
                                it.set@ DbvSet.total@ it.count!
                                it.set@ dbv_set_free 0 it.set!
                            end
                        catch let err in
                            err busy-error? if err throw end
                            err err_free -3 it.count!
                            it.set@ if it.set@ dbv_set_free 0 it.set! end
                        end end
                    end
                    0 ret
                end
            end
        end
        1
    end
end

#key-of [*, keys:ptr | col:int] -> [* | k:DbvKey]
# The foreign key that the column is in, or 0.
word key-of
    let keys col in
        keys da_len for i in
            keys i da_get as DbvKey let k:DbvKey in k.cols@ col da_find 0 >= if k ret end end
        end
        0 as DbvKey
    end
end

#about-item [*, sb:ptr | it:Item] -> [* | sb:ptr]
# Everything the file says about the table or index.
word about-item
    let sb it:Item in
        it.t@ it.ix@ let t:SqTable ix:SqIndex in
            ix if
                sb it item-kind strbuf_append " on " strbuf_append t.name@ strbuf_append " (" strbuf_append ix add-keys ")\n" strbuf_append
                ix.problem@ nip if "\nnot understood: " strbuf_append ix.problem@ strbuf_append "\n" strbuf_append end
                ix.sql@ nip if "\n" strbuf_append ix.sql@ strbuf_append ";\n" strbuf_append
                else "\nSQLite made it by itself for a key of the table.\n" strbuf_append end
                ret
            end
            sb it item-kind strbuf_append
            t.keyed@ if ", without rowid" strbuf_append end
            t.strict@ if ", strict" strbuf_append end
            t.auto@ if ", autoincrement" strbuf_append end
            "\n" strbuf_append sb!
            t.problem@ nip t.form@ SqForm.table == and if sb "\nnot understood: " strbuf_append t.problem@ strbuf_append "\n" strbuf_append sb! end
            t sq_column_count if
                t dbv_keys let keys in
                    sb "\n" strbuf_append sb!
                    t sq_column_count for i in
                        t i sq_column_at let c:SqColumn in
                            sb c.name@ strbuf_append
                            c.type@ nip if "  " strbuf_append c.type@ strbuf_append end
                            c.primary@ if "  primary key" strbuf_append end
                            c.not_null@ if "  not null" strbuf_append end
                            c.computed@ SqComputed.no != if "  computed" strbuf_append end
                            c.collation@ SqCollation.binary != if "  collate " strbuf_append c.collation_name@ strbuf_append end
                            c.has_default@ if "  default " strbuf_append c.default_sql@ strbuf_append end
                            sb!
                            keys i key-of let k:DbvKey in
                                k if
                                    sb "  -> " strbuf_append k.table@ strbuf_append sb!
                                    k.to@ strlist_len if sb "(" strbuf_append k.to@ k.cols@ i da_find k.to@ strlist_len 1 - min strlist_get strbuf_append ")" strbuf_append sb! end
                                end
                            end
                            sb "\n" strbuf_append sb!
                        end
                    end
                    keys dbv_keys_free
                end
            end
            t sq_index_count if
                sb "\n" strbuf_append sb!
                t sq_index_count for i in
                    t i sq_index_at let x:SqIndex in
                        sb x.unique@ if "unique " strbuf_append end "index " strbuf_append x.name@ strbuf_append " (" strbuf_append x add-keys ")" strbuf_append
                        x.partial@ if ", not of all rows" strbuf_append end
                        "\n" strbuf_append sb!
                    end
                end
            end
            t.triggers@ if sb "\n" strbuf_append t.triggers@ strbuf_append_int t.triggers@ 1 == if " trigger" else " triggers" end strbuf_append "\n" strbuf_append sb! end
            sb "\n" strbuf_append t.sql@ strbuf_append ";\n" strbuf_append
        end
    end
end

# ---------------------------------------------------------------------------
#  A page of rows
# ---------------------------------------------------------------------------

#page-table-col [*, p:Page | col:int] -> [* | col:int]
# The table's column that is column col of the page, -1: the rowid.
word page-table-col let p:Page col in col p.extra@ - end end

#page-row [* | p:Page] -> [* | r:DbvRow]
# The row the cursor is on, 0 when there is none.
word page-row
    let p:Page in
        p.table@ TuiTable.sel@ let sel in
            sel p.set@ dbv_count u< if p.set@ sel dbv_row else 0 as DbvRow end
        end
    end
end

#row-change [*, app:App, p:Page | r:DbvRow] -> [* | e:DbeRow]
# What is to be done to the row, 0: nothing.
word row-change
    let app:App p:Page r:DbvRow in
        app.edits@ dbe_count 0 == r 0 == or if 0 as DbeRow ret end
        # (asked for each of a row's cells)
        app.drawing@ app.look_row@ r == and if app.look@ ret end
        r app.look_row!  app.edits@ p.t@ r dbe_of dup app.look!
    end
end

#cut-cell [*, sb:ptr, from:int | app:App] -> [* | sb:ptr]
# A cell takes no more than so many columns.
word cut-cell
    let sb from app:App in
        app.wide@ if 200 else 40 end let most in
            sb strbuf_str from - let a n in
                a from + n tui_width most > if
                    a from + n most 1 - tui_fit nip let keep in sb from keep + strbuf_truncate "…" strbuf_append sb! end
                end
            end
        end
        sb
    end
end

#page-cell [*, sb:ptr, row:int, col:int, p:Page | app:App] -> [* | sb:ptr]
word page-cell
    let sb row col p:Page app:App in
        p.set@ row dbv_row p col page-table-col let r:DbvRow c in
            c 0 < if sb r.id@ strbuf_append_int ret end
            c r.count@ >= if sb ret end
            sb strbuf_len let from in
                app p r row-change let e:DbeRow in
                    e if e c dbe_given else 0 as SqValues end let new_:SqValues in
                        sb new_ if new_ 0 dbe_text else r c dbv_cell dbv_cell_text end sb!
                    end
                end
                sb from app cut-cell
            end
        end
    end
end

#page-look [*, row:int, col:int, attr:int, p:Page | app:App] -> [* | attr:int]
word page-look
    let row col attr p:Page app:App in
        attr 0 != col p.col@ == and if TUI_REVERSE ret end
        p.set@ row dbv_row p col page-table-col let r:DbvRow c in
            app p r row-change let e:DbeRow in
                e if
                    e.what@ DbeWhat.deleted == if attr TUI_RED tui_color bor ret end
                    c 0 >= if e c dbe_given if attr TUI_BOLD bor TUI_YELLOW tui_color bor ret end end
                end
            end
            c 0 < if attr TUI_DIM bor ret end
            c r.count@ >= if attr ret end
            attr r c dbv_cell DbvCell.kind@ match
                [SqKind.null | DBV_COMPUTED | DBV_UNKNOWN | DBV_GONE] => TUI_DIM bor
                [SqKind.blob] => TUI_MAGENTA tui_color bor
                [_] => p.keys@ c key-of if TUI_CYAN tui_color bor end
            end
        end
    end
end

#page-free [* | p:Page] -> [*]
word page-free
    let p:Page in
        p.finder@ if p.finder@ dbv_set_free end
        p.table@ table-free p.keys@ dbv_keys_free p.set@ dbv_set_free
        p.title@ strbuf_free p.broken@ strbuf_free p hfree
    end
end

#page-names [* | p:Page] -> [*]
# What the page shows, in words: its title.
word page-names
    let p:Page in
        p.set@ p.title@ strbuf_reset let s:DbvSet sb in
            sb s.table@ strbuf_append s.only@ nip if " in the partial index " strbuf_append s.only@ strbuf_append end sb!
            s.ifs@ da_len for i in
                s.ifs@ i da_get as DbvIf let q:DbvIf in
                    sb i if ", " else " where " end strbuf_append sb!
                    q.col@ 0 < if sb "a text has '" strbuf_append q.text@ strbuf_append "'" strbuf_append sb!
                    else
                        SqValue.size halloc as SqValue let v:SqValue in
                            q.value@ 0 v _sq_value_at
                            sb q.name@ strbuf_append
                            v.kind@ SqKind.null == if " is NULL" else " = " end strbuf_append sb!
                            v.kind@ match
                                [SqKind.null] =>
                                [SqKind.int] => sb v.v@ strbuf_append_int sb!
                                [SqKind.real] => sb v.v@ as float _sq_real_text sb!
                                [SqKind.text] => sb "'" strbuf_append v.v@ as ptr v.n@ 40 tui_fit strbuf_append v.n@ 40 > if "…" strbuf_append end "'" strbuf_append sb!
                                [_] => sb "a blob of " strbuf_append v.n@ strbuf_append_int " bytes" strbuf_append sb!
                            end
                            v hfree
                        end
                    end
                end
            end
            s.ifs@ da_len if s.open@ if
                s.key@ 0 == if sb " (every row is looked at)" strbuf_append sb! end
            elif s.index@ nip if sb " (by the index " strbuf_append s.index@ strbuf_append ")" strbuf_append sb! end end
            p.sort_col@ 0 >= if
                sb ", by " strbuf_append p.t@ p.sort_col@ sq_column_at SqColumn.name@ strbuf_append
                p.sort_desc@ if ", the greatest first" strbuf_append end
                s.list@ if " (sorted)" strbuf_append elif s.index@ nip if " (index " strbuf_append s.index@ strbuf_append ")" strbuf_append end
                sb!
            elif s.ifs@ da_len 0 == s.index@ nip 0 != and s.only@ nip 0 == and if sb " in the order of the index " strbuf_append s.index@ strbuf_append sb! end
            sb p.title!
        end
    end
end

#page-forget [* | p:Page] -> [*]
# The page's order is another one: what was looked for in the old one ends.
word page-forget
    let p:Page in
        p.finder@ if p.finder@ dbv_set_free 0 p.finder! end
        p.broken@ strbuf_reset p.broken!
        0 p.last! 0 p.middle! 0 p.stale!
        p page-names
    end
end

#cursor-to [*, t:TuiTable, sel:int | top:int] -> [*]
# The cursor is on that row of the window, which can be one that is read
# only later.
word cursor-to
    let t:TuiTable sel top in
        # (it does not stay on the row whose number it had)
        0 t.has_key!  sel t.sel!  top t.top!
    end
end

#page-top [* | p:Page] -> [*]
# The cursor goes to the first row.
word page-top
    let p:Page in
        p.set@ DbvSet.at_start@ not if p.set@ dbv_start end
        p.table@ 0 0 cursor-to
        0 p.last! 0 p.middle!  p.broken@ strbuf_reset p.broken!
    end
end

#page-marks [* | p:Page] -> [*]
# The mark at the title of the column that the rows are sorted by.
word page-marks
    let p:Page in
        p.table@ let t:TuiTable in
            p.sort_col@ 0 >= if p.sort_col@ p.extra@ + else -1 end t.sort_col!
            p.sort_desc@ if -1 else 1 end t.sort_dir!
        end
    end
end

#stop-job [* | app:App] -> [*]
# Ends the search or the sort under way.
word stop-job
    let app:App in
        app.sort@ if app.sort@ dbv_sort_free 0 app.sort! end
        Job.none app.job!
    end
end

#page-sort [*, app:App, col:int | desc:flag] -> [*]
# Sorts the page by the table's column (-1: its own order).
word page-sort
    let app:App col desc in
        app stop-job
        app.page@ let p:Page in
            p not if ret end
            col 0 >= if
                p.t@ col sq_column_at SqColumn.slot@ 0 < if app "the values of this column are not in the file" say ret end
            end
            p.set@ col desc dbv_order if
                col p.sort_col! desc p.sort_desc!
                p page-forget p page-top p page-marks
            else
                p.set@ col desc dbv_sort_new app.sort!  Job.sort app.job!
            end
        end
    end
end

#page-new [*, app:App | s:DbvSet] -> [*]
# Shows the set (which it takes) on a page of its own; Backspace goes back to
# the one before.
word page-new
    let app:App s:DbvSet in
        app stop-job
        Page.size halloc as Page s.file@ DbvFile.db@ s.table@ sq_table let p:Page t:SqTable in
            app.page@ p.before!  s p.set!  t p.t!  t dbv_keys p.keys!
            t.keyed@ t.rowid@ 0 >= or not p.extra!  0 p.col!
            -1 p.sort_col! 0 p.sort_desc! 0 p.finder! -1 p.find_col!
            0 p.last! 0 p.middle! 0 p.stale!  64 strbuf_new p.broken!  64 strbuf_new p.title!
            q( p app | p @ app @ page-cell ) tui_table_new let table:TuiTable in
                table p.table!
                p.extra@ if table "rowid" 5 TUI_COL_FIT TUI_COL_RIGHT bor tui_table_column end
                t sq_column_count for i in
                    t i sq_column_at let c:SqColumn in
                        table c.name@ dup 40 min 3 max TUI_COL_FIT
                        c.affinity@ SqAffinity.integer == c.affinity@ SqAffinity.real == or c.affinity@ SqAffinity.numeric == or if TUI_COL_RIGHT bor end
                        tui_table_column
                    end
                end
                TUI_BOLD table.sel_attr!  TUI_BOLD TUI_UNDERLINE bor table.title_attr!  2 table.gap!
                t sq_column_count p.extra@ + 2 > table.fixed!
                q( p app | p @ app @ page-look ) table.style!
                q( app | let col dir in app @ col app @ App.page@ Page.extra@ - dir 0 < page-sort end ) table.sorter!
            end
            p page-names
            p app.page!  View.rows app.view!
        end
    end
end

#pages-free [* | app:App] -> [*]
word pages-free
    let app:App in
        app stop-job
        while app.page@ do app.page@ let p:Page in p.before@ app.page! p page-free end end
    end
end

#page-back [* | app:App] -> [*]
word page-back
    let app:App in
        app.page@ let p:Page in
            p not if ret end
            app stop-job
            p.before@ if p.before@ app.page! p page-free else View.tables app.view! end
        end
    end
end

#page-fill [*, app:App, p:Page | until:int] -> [* | done:flag]
# Reads what is missing around the rows shown: 1 when nothing is.
word page-fill
    let app:App p:Page until in
        p.table@ p.set@ app.scr@ tui_rows let t:TuiTable s:DbvSet h in
            s dbv_count let n in
                n 0 == s.at_end@ and s.at_start@ not and let from_end in
                    from_end p.last@ s.at_start@ not and n h < and or if 1
                    elif s.at_end@ not n t.sel@ h 2 * + 1 + < and if 0
                    elif s.at_start@ not t.sel@ h < and if 1
                    else 0 p.last! 0 p.middle! 1 ret end
                    let back in
                        p page-row let keep in
                            back if s h 3 * until dbv_less else s h 3 * until dbv_more end drop
                            keep if s.rows@ keep da_find else -1 end let at in
                                at 0 >= if t at t.top@ at t.sel@ - + cursor-to end
                            end
                        end
                        t s dbv_count tui_table_set_count
                        from_end p.last@ or if t s dbv_count 1 - tui_table_select_at end
                        p.middle@ if t.sel@ t.height@ 2 / - 0 max t.top! end
                    end
                end
            end
        end
        0
    end
end

#page-jump [*, p:Page | r:DbvRow] -> [*]
# The cursor goes to a row of the set (r is another set's).
word page-jump
    let p:Page r:DbvRow in
        p.set@ p.table@ let s:DbvSet t:TuiTable in
            s dbv_count for i in
                s i dbv_row let q:DbvRow in
                    s.list@ if q.number@ r.number@ == else q.place@ r.place@ dbv_same? end if t i tui_table_select_at ret end
                end
            end
            s.list@ if s r.number@ dbv_go_number else s r.place@ dbv_go end
            t 0 0 cursor-to  1 p.middle! 0 p.last!
        end
    end
end

# ---------------------------------------------------------------------------
#  Searching
# ---------------------------------------------------------------------------

#search [*, app:App | dir:int] -> [*]
# Looks for the words of the last / below the cursor (1) or above it (-1).
word search
    let app:App dir in
        app stop-job
        app.page@ let p:Page in
            app.words@ strbuf_len 0 == if app "/ says what to look for" say ret end
            p page-row let r:DbvRow in
                r not if app "there are no rows here" say ret end
                p.finder@ not if p.set@ dbv_like p.finder! p.finder@ app.words@ strbuf_str dbv_has end
                p.finder@ let s:DbvSet in
                    s.list@ if s r.number@ dir 0 > if 1 + end dbv_go_number
                    else s r.place@ dbv_go 0 s.with_after! end
                end
                dir app.dir!  0 app.wrapped!  Job.search app.job!
            end
        end
    end
end

#search-step [*, app:App | until:int] -> [*]
word search-step
    let app:App until in
        app.page@ let p:Page in
            p.finder@ let s:DbvSet in
                s 1 until app.dir@ 0 > if dbv_more else dbv_less end not if ret end
                Job.none app.job!
                s dbv_count 0 == if
                    # (once round, from the other end)
                    app.wrapped@ if app "no row has it" say ret end
                    1 app.wrapped!  Job.search app.job!
                    s app.dir@ 0 > if dbv_start else dbv_end end
                    ret
                end
                app.wrapped@ if app app.dir@ 0 > if "from the first row again" else "from the last row again" end say end
                s app.dir@ 0 > if 0 else s dbv_count 1 - end dbv_row let r:DbvRow in
                    p r page-jump
                    # (the column it is in, as far as its start tells)
                    64 strbuf_new let sb in
                        r.count@ for i in
                            sb strbuf_reset r i dbv_cell dbv_cell_text sb!
                            r i dbv_cell DbvCell.kind@ as SqKind let k:SqKind in k SqKind.null != k SqKind.blob != and end if
                                sb strbuf_str app.words@ strbuf_str contains_ci? if i p.extra@ + p.col! break end
                            end
                        end
                        sb strbuf_free
                    end
                end
            end
        end
    end
end

#sort-step [*, app:App | until:int] -> [*]
word sort-step
    let app:App until in
        app.sort@ let q:DbvSort in
            q until dbv_sort_step not if ret end
            q dbv_sort_done
            app.page@ let p:Page in
                q.col@ p.sort_col! q.desc@ p.sort_desc!
                p page-forget p page-top p page-marks
            end
            app stop-job
        end
    end
end

# ---------------------------------------------------------------------------
#  Work between the keys
# ---------------------------------------------------------------------------

#do-work [*, app:App | until:int] -> [* | busy:flag]
# One step of what is to be done, the most wanted first; 0: nothing is.
word do-work
    let app:App until in
        app.running@ app.view@ View.query == and if app until query-step 1 ret end
        app.job@ match
            [Job.search] => app until search-step 1 ret
            [Job.sort] => app until sort-step 1 ret
            [_] =>
        end
        app.page@ let p:Page in
            app.view@ View.rows == p 0 != and if p.broken@ strbuf_len 0 == else 0 end if
                app p until page-fill not if 1 ret end
                p.set@ DbvSet.open@ 0 == if
                    p.set@ DbvSet.first@ 0 < p.set@ dbv_count 0 > and if p.set@ until dbv_lead_step drop 1 ret end
                    p.set@ DbvSet.total@ 0 < if p.set@ until dbv_count_step drop 1 ret end
                end
            end
        end
        app.running@ if app until query-step 1 ret end
        app until count-items not
    end
end

#work [* | app:App] -> [* | busy:flag]
# A slice of work: 0 when there is none left.
word work
    0 let app:App busy in
        app.wait_until@ monotonic_ns > if 1 ret end
        0 app.stepping!
        try
            app monotonic_ns SLICE + do-work busy!
            0 app.waits!
        catch let err in
            app err error-text str_copy let msg:str in
                err busy-error? app.waits@ 20 < and if
                    app.waits@ 1 + app.waits!
                    monotonic_ns 300000000 + app.wait_until!
                    app "another program writes to the file: waiting" say
                else
                    app msg say
                    app.stepping@ if app msg query-failed
                    elif app.job@ Job.none == if app.page@ let p:Page in p if p.broken@ strbuf_reset msg strbuf_append p.broken! end end end
                    app stop-job
                end
                msg str_free
            end
            err err_free
            1 busy!
        end end
        busy
    end
end

#page-reload [* | p:Page] -> [*]
# Reads the rows shown again, from the first of them on.
word page-reload
    let p:Page in
        p.set@ p.table@ let s:DbvSet t:TuiTable in
            p.broken@ strbuf_reset p.broken!
            s.list@ if 1 p.stale! ret end
            t.top@ let top in
                s.at_start@ top 0 == and s dbv_count top <= or if
                    s dbv_start
                else
                    s top dbv_row DbvRow.place@ dbv_places_copy let place:SqValues in s place dbv_go place sq_values_free end
                    t t.sel@ top - 0 cursor-to
                end
            end
            s dbv_recount
        end
    end
end

#tables-changed? [* | app:App] -> [* | flag:flag]
# Whether a table that a page shows is another one now, or gone.
word tables-changed?
    let app:App in
        app.page@ let p:Page in
            while p do
                app.f@ DbvFile.db@ p.t@ SqTable.name@ sq_has_table? not if 1 ret end
                app.f@ DbvFile.db@ p.t@ SqTable.name@ sq_table let t:SqTable in
                    t.sql@ p.t@ SqTable.sql@ streq not if 1 ret end
                    t p.t!
                end
                p.before@ p!
            end
        end
        0
    end
end

#file-changed [* | app:App] -> [*]
# Another program wrote to the file: all is read again but what is sorted.
word file-changed
    let app:App in
        app.query@ app.running@ not and if 1 app.older! end
        app.tables@ app.f@ DbvFile.db@ Sqlite.tables@ != if
            app items-read
            app tables-changed? if
                app pages-free View.tables app.view!
                app.mode@ match [Mode.card | Mode.about | Mode.ask] => Mode.normal app.mode! [_] => end
                app "another program changed the tables" say ret
            end
        end
        app.items@ da_len for i in
            app i item-at let it:Item in
                it.count@ -2 != if
                    -1 it.count!  it.set@ if it.set@ dbv_set_free 0 it.set! end
                end
            end
        end
        app.page@ let p:Page in while p do p page-reload p.before@ p! end end
        app "the file was written to by another program" say
    end
end

#poll [* | app:App] -> [*]
# Looks whether the file changed.
word poll
    let app:App in
        monotonic_ns app.polled!
        try
            app.f@ dbv_poll match
                [1] => app file-changed
                [2] => app.gone@ not if 1 app.gone! app "another file has this name now: r opens it" say end
                [_] =>
            end
        catch let err in
            err busy-error? not if app app err error-text say end
            err err_free
        end end
    end
end

#open-file [*, app:App | path:str] -> [*]
# Opens the file (again), or throws.
word open-file
    let app:App path:str in
        path dbv_open let f:DbvFile in
            app pages-free  app items-free  app query-free
            app.f@ if app.f@ dbv_close end
            f app.f!  0 app.gone!  View.tables app.view!
        end
        app items-read
        app poll
    end
end

# ---------------------------------------------------------------------------
#  A row as a card, a value as text
# ---------------------------------------------------------------------------

#add-hex [*, sb:ptr, addr:ptr | len:int] -> [* | sb:ptr]
# Lines of 16 bytes: where they are, in hex, as characters.
word add-hex
    let sb a n in
        n 15 + 16 / for line in
            line 16 * let at in
                sb "  " strbuf_append sb!
                4 for k in at 12 k 4 * - shr 15 band let d in sb d 10 < if '0' else 'W' end d + strbuf_append_char sb! end end
                16 for k in
                    sb k 7 band 0 == if "  " else " " end strbuf_append sb!
                    at k + n < if
                        a at + k + c@ let b in b 16 < if sb '0' strbuf_append_char sb! end sb b strbuf_append_hex sb! end
                    else sb "  " strbuf_append sb! end
                end
                sb "  " strbuf_append sb!
                n at - 16 min for k in
                    a at + k + c@ let b in sb b 32 >= b 127 < and if b else '.' end strbuf_append_char sb! end
                end
                sb "\n" strbuf_append sb!
            end
        end
        sb
    end
end

#add-text [*, sb:ptr | s:str] -> [* | sb:ptr]
# The text with its lines (all but the first two columns in), other signs
# that are none of a text as dots.
word add-text
    let sb s:str in
        s.len for i in
            s.ptr i + c@ let b in
                sb b 32 >= b '\n' == or b '\t' == or b 127 != and if b strbuf_append_char else "·" strbuf_append end
                b '\n' == if "  " strbuf_append end sb!
            end
        end
        sb
    end
end

#card-part [*, view:ptr, name:str, k:SqKind, s:str, total:int | width:int] -> [*]
# A name, and the value (its first bytes, of so many) beside it or below.
word card-part
    let view name:str k:SqKind s:str total width in
        256 strbuf_new name strbuf_append view tui_view_line_count let sb line in
            defer sb strbuf_free end
            k SqKind.text == if s '\n' index_of_byte 0 >= s.len 200 > or s.len 0 > and else k SqKind.blob == end if
                sb k SqKind.blob == if "  a blob of " else "  a text of " end strbuf_append total add-count " bytes" strbuf_append sb!
                view sb strbuf_str 0 tui_view_add
                view line 0 name.len TUI_BOLD tui_view_span
                view line name.len 200 TUI_DIM tui_view_span
                sb strbuf_reset
                k SqKind.blob == if s.len 4096 min s.len! s add-hex else "  " strbuf_append s add-text end
                s.len total < if "\n  (" strbuf_append total s.len - add-count " more bytes)" strbuf_append end
                sb!
                view sb strbuf_str 0 tui_view_add
            else
                sb width ' ' strbuf_pad_to "  " strbuf_append
                k SqKind.null == if "NULL" strbuf_append else s add-text end
                sb!
                view sb strbuf_str 0 tui_view_add
                view line 0 name.len TUI_BOLD tui_view_span
                k SqKind.null == if view line width 2 + 4 TUI_DIM tui_view_span end
            end
        end
    end
end

#card-value [*, view:ptr, c:SqRows, i:int | width:int] -> [*]
# Column i of the row: its name, and its value beside it or below.
word card-value
    let view c:SqRows i width in
        c.table@ i sq_column_at 256 strbuf_new let col:SqColumn sb in
            defer sb strbuf_free end
            sb col.name@ strbuf_append sb!
            view tui_view_line_count let line in
                col.slot@ 0 < if
                    sb width ' ' strbuf_pad_to "  (computed, not in the file)" strbuf_append sb!
                    view sb strbuf_str 0 tui_view_add  view line 0 width TUI_DIM tui_view_span ret
                end
                c i sq_kind let k:SqKind in
                    c i CARD_MOST sq_start let s:str total in
                        view col.name@ k s total width card-part
                    end
                end
            end
        end
    end
end

#card-new [*, app:App | text:str] -> [*]
# A line about what is not written yet.
word card-new
    let app:App text:str in
        app.text@ let view in
            view tui_view_line_count let line in view text 0 tui_view_add  view line 0 text.len TUI_YELLOW tui_color tui_view_span end
        end
    end
end

#card-fill [* | app:App] -> [*]
# The window's text: the row the cursor is on, whole.
word card-fill
    let app:App in
        app.text@ tui_view_clear app.text@ 0 tui_view_set_top
        app.page@ let p:Page in
            p page-row let r:DbvRow in
                r not if app.text@ "there is no row" 0 tui_view_add ret end
                try
                    p.set@ r.place@ dbv_walk_at let c:SqRows in
                        c not if app.text@ "the row is not there any more" 0 tui_view_add
                        else
                            defer c sq_rows_free end
                            5 let width in
                                p.t@ sq_column_count for i in p.t@ i sq_column_at SqColumn.name@ nip width max 24 min width! end
                                p.extra@ if
                                    64 strbuf_new "rowid" strbuf_append width ' ' strbuf_pad_to "  " strbuf_append r.id@ strbuf_append_int let sb in
                                        app.text@ sb strbuf_str 0 tui_view_add  app.text@ 0 0 5 TUI_DIM tui_view_span
                                        sb strbuf_free
                                    end
                                end
                                app p r row-change let e:DbeRow in
                                    e if e.what@ DbeWhat.deleted == if app "The row is to be deleted, when the changes are written." card-new end end
                                    p.t@ sq_column_count for i in
                                        app.text@ c i width card-value
                                        e if e i dbe_given else 0 as SqValues end let new_:SqValues in
                                            new_ if
                                                64 strbuf_new "" strbuf_append width ' ' strbuf_pad_to "  will be " strbuf_append new_ 0 dbe_text let sb in
                                                    app sb strbuf_str card-new sb strbuf_free
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                catch let err in
                    app.text@ app err error-text 0 tui_view_add err err_free
                end end
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  What the keys do with a cell
# ---------------------------------------------------------------------------

#row-walk [* | app:App] -> [* | c:SqRows]
# A walk on the cursor's row (sq_rows_free it), 0 after saying that there is
# none.
word row-walk
    let app:App in
        app.page@ let p:Page in
            p page-row let r:DbvRow in
                r not if app "there is no row here" say 0 as SqRows ret end
                p.set@ r.place@ dbv_walk_at let c:SqRows in
                    c not if app "the row is not there any more" say end
                    c
                end
            end
        end
    end
end

#open-narrow [*, app:App, col:int | vs:SqValues] -> [*]
# A page with only the rows that have this value.
word open-narrow
    let app:App col vs:SqValues in
        app.page@ Page.set@ dbv_narrow let n:DbvSet in
            n col vs dbv_is n dbv_plan n dbv_start
            app n page-new
        end
    end
end

#filter-cell [* | app:App] -> [*]
# Only the rows with the cursor's value in its column.
word filter-cell
    let app:App in
        app.page@ dup Page.col@ page-table-col let col in
            col 0 < if app "a rowid is there once: g goes to one" say ret end
            app row-walk let c:SqRows in
                c not if ret end
                sq_values_new let vs:SqValues in
                    try defer c sq_rows_free end vs c col dbv_add
                    catch let err in vs sq_values_free err throw end end
                    app col vs open-narrow
                end
            end
        end
    end
end

#follow [* | app:App] -> [*]
# Goes to the row that the cursor's column refers to.
word follow
    let app:App in
        app.page@ let p:Page in
            p.keys@ p p.col@ page-table-col key-of let k:DbvKey in
                k not p.keys@ da_len 1 == and if p.keys@ 0 da_get as DbvKey k! end
                k not if
                    app p.keys@ da_len if "this column refers to no other table: those that do are cyan" else "this table refers to no other one" end say ret
                end
                app row-walk let c:SqRows in
                    c not if ret end
                    defer c sq_rows_free end
                    app.f@ k c dbv_follow let n:DbvSet in
                        n if n dbv_start app n page-new
                        else app "NULL: it refers to no row" say end
                    end
                end
            end
        end
    end
end

#copy-text [*, app:App, sb:ptr | what:str] -> [*]
# Puts it on the clipboard.
word copy-text
    let app:App sb what:str in
        sb strbuf_len COPY_MOST > if app sb strbuf_len "%d bytes are too many for the clipboard" sprintf say-new ret end
        tui_active? if sb strbuf_str tui_clipboard end
        app what sb strbuf_len "%s copied: %d bytes" sprintf say-new
    end
end

#add-blob [*, sb:ptr | s:str] -> [* | sb:ptr]
word add-blob
    let sb s:str in
        sb "x'" strbuf_append sb!
        s.len for k in s.ptr k + c@ let b in b 16 < if sb '0' strbuf_append_char sb! end sb b strbuf_append_hex sb! end end
        sb "'" strbuf_append
    end
end

#add-whole [*, sb:ptr, c:SqRows | i:int] -> [* | sb:ptr]
# Appends all of the value: a blob as x'0102', NULL as nothing.
word add-whole
    let sb c:SqRows i in
        c.table@ i sq_column_at SqColumn.slot@ 0 < if sb ret end
        c i sq_kind SqKind.blob == if sb c i COPY_MOST 2 / 1 + sq_start drop add-blob else sb c i COPY_MOST 1 + sq_start drop strbuf_append end
    end
end

#copy [*, app:App | all:flag] -> [*]
# Copies the cursor's cell, or its row with tabs between the values.
word copy
    let app:App all in
        app.page@ app row-walk let p:Page c:SqRows in
            c not if ret end
            256 strbuf_new let sb in
                defer c sq_rows_free sb strbuf_free end
                all if
                    p.extra@ if sb c sq_rowid strbuf_append_int sb! end
                    p.t@ sq_column_count for i in
                        i p.extra@ + if sb '\t' strbuf_append_char sb! end
                        sb c i add-whole sb!
                    end
                    app sb "the row is" copy-text
                else
                    p p.col@ page-table-col let i in i 0 < if sb c sq_rowid strbuf_append_int else sb c i add-whole end sb! end
                    app sb "the value is" copy-text
                end
            end
        end
    end
end

#order-column [* | p:Page] -> [* | col:int]
# The column that `g` takes a value of: -1 the rowid, -2: a row's number, -3:
# there is none.
word order-column
    let p:Page in
        p.set@ p.t@ let s:DbvSet t:SqTable in
            s.list@ if -2 ret end
            s.index@ nip if s.file@ DbvFile.db@ s.index@ sq_index else t.key@ end let ix:SqIndex in
                s.key@ if
                    # (of the rows with one value: they are in the order of the rowid)
                    ix 0 == if -3 elif ix.count@ 1 == t.keyed@ not and s.key@ sq_values_count 1 == and if -1 else -3 end ret
                end
                # (an index can be on an expression)
                ix if ix 0 sq_key_at SqKey.column@ dup -1 < if drop -3 end else -1 end
            end
        end
    end
end

#go-to [*, app:App | text:str] -> [*]
# To the row with this rowid, value or number, or the next one there is.
word go-to
    let app:App text:str in
        app.page@ let p:Page in
            p.set@ p order-column let s:DbvSet col in
                text trim text!
                text.len 0 == if ret end
                0 as SqValues let vs:SqValues in
                    col 0 < if
                        text parse_int not if drop app "a whole number is wanted" say ret end let n in
                            col -2 == if
                                s n 1 - 0 max s.list@ da_len 1 - min dbv_go_number
                            else
                                s.key@ if s.key@ dbv_places_copy else sq_values_new end vs!
                                vs n sq_add_int
                            end
                        end
                    else s col text dbv_typed vs! end
                    vs if s vs dbv_go vs sq_values_free end
                end
                p.table@ 0 0 cursor-to
                1 p.middle! 0 p.last!  p.broken@ strbuf_reset p.broken!
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  A query
# ---------------------------------------------------------------------------

#query-free [* | app:App] -> [*]
# Forgets the answer.
word query-free
    let app:App in
        app.query@ if app.query@ dbq_free 0 app.query! end
        app.answer@ if app.answer@ table-free 0 app.answer! end
        0 app.running! 0 app.stepping! 0 app.older! 0 app.sized! 0 app.answer_col! 0 app.took!
        app.wrong@ strbuf_reset app.wrong!
    end
end

#answer-rows [* | app:App] -> [* | n:int]
# The rows of the answer that are known.
word answer-rows
    let app:App in app.query@ if app.query@ dbq_rows_come? if app.query@ dbq_rows ret end end 0 end
end

#answer-cell [*, sb:ptr, row:int, col:int | app:App] -> [* | sb:ptr]
word answer-cell
    let sb row col app:App in
        row app answer-rows u< not if sb ret end
        sb strbuf_len let from in
            sb app.query@ row col dbq_value CELL_MOST dbq_text sb!
            sb from app cut-cell
        end
    end
end

#answer-look [*, row:int, col:int, attr:int | app:App] -> [* | attr:int]
word answer-look
    let row col attr app:App in
        row app answer-rows u< not if attr ret end
        attr 0 != col app.answer_col@ == and if TUI_REVERSE ret end
        attr app.query@ row col dbq_value SqValue.kind@ match
            [SqKind.null] => TUI_DIM bor
            [SqKind.blob] => TUI_MAGENTA tui_color bor
            [_] =>
        end
    end
end

#answer-new [* | app:App] -> [*]
# The table that shows the answer.
word answer-new
    let app:App in
        app.answer@ if app.answer@ table-free end
        q( app | app @ answer-cell ) tui_table_new let t:TuiTable in
            t app.answer!  0 app.sized!  0 app.answer_col!
            app.query@ let q:DbQuery in
                q.width@ for i in t q i dbq_name dup 40 min 3 max TUI_COL_FIT tui_table_column end
                q.width@ 3 > t.fixed!
                q.restarts@ app.restarts!
            end
            TUI_BOLD t.sel_attr!  TUI_BOLD TUI_UNDERLINE bor t.title_attr!  2 t.gap!
            q( app | app @ answer-look ) t.style!
        end
    end
end

#answer-sides [* | app:App] -> [*]
# Columns of numbers are at the right: the first rows tell.
word answer-sides
    let app:App in
        app.query@ let q:DbQuery in
            q.width@ for col in
                app answer-rows 100 min for row in
                    q row col dbq_value SqValue.kind@ let k:SqKind in
                        k SqKind.null != if
                            k SqKind.int == k SqKind.real == or if
                                app.answer@ TuiTable.cols@ col da_get as TuiCol let c:TuiCol in c.flags@ TUI_COL_RIGHT bor c.flags! end
                            end
                            break
                        end
                    end
                end
            end
        end
        1 app.sized!
    end
end

#query-failed [*, app:App | text:str] -> [*]
# There is no answer, or no more of it.
word query-failed
    let app:App text:str in
        app.wrong@ strbuf_reset text strbuf_append app.wrong!
        0 app.running! 0 app.stepping!
    end
end

#query-run [* | app:App] -> [*]
# Begins the statement in app.asked.
word query-run
    let app:App in
        app query-free
        monotonic_ns app.began!
        try
            app.f@ app.asked@ strbuf_str dbq_new app.query!
            app.query@ ANSWER_MOST DbQuery.most!
            app answer-new
            1 app.running!
        catch let err in
            app app err error-text query-failed
            err err_free
        end end
    end
end

#query-step [*, app:App | until:int] -> [*]
word query-step
    let app:App until in
        1 app.stepping!
        app.query@ let q:DbQuery in
            q until dbq_step if 0 app.running! end
            0 app.stepping!
            monotonic_ns app.began@ - app.took!
            # (begun again, it can have other columns)
            q.restarts@ app.restarts@ != if app answer-new end
            app.sized@ not if app answer-rows if app answer-sides end end
        end
    end
end

#query-stop [* | app:App] -> [*]
word query-stop
    let app:App in
        0 app.running!
        96 strbuf_new "stopped after " strbuf_append app.query@ DbQuery.seen@ add-count " rows read" strbuf_append let sb in
            app sb strbuf_str query-failed
            sb strbuf_free
        end
    end
end

#answer-card [* | app:App] -> [*]
# The window's text: the row of the answer that the cursor is on.
word answer-card
    let app:App in
        app.text@ tui_view_clear app.text@ 0 tui_view_set_top
        app.query@ app.answer@ TuiTable.sel@ let q:DbQuery row in
            row app answer-rows u< not if app.text@ "there is no row" 0 tui_view_add ret end
            5 let width in
                q.width@ for i in q i dbq_name nip width max 24 min width! end
                q.width@ for i in
                    q row i dbq_value let v:SqValue in
                        v.kind@ SqKind.text == v.kind@ SqKind.blob == or if
                            app.text@ q i dbq_name v.kind@ v.v@ as ptr v.n@ CARD_MOST min v.n@ width card-part
                        else
                            40 strbuf_new v CELL_MOST dbq_text let sb in
                                app.text@ q i dbq_name v.kind@ sb strbuf_str dup width card-part
                                sb strbuf_free
                            end
                        end
                    end
                end
            end
        end
    end
end

#answer-copy [*, app:App | all:flag] -> [*]
# Copies the cursor's value, or its row with tabs between.
word answer-copy
    let app:App all in
        app.query@ app.answer@ TuiTable.sel@ let q:DbQuery row in
            row app answer-rows u< not if app "there is no row here" say ret end
            256 strbuf_new let sb in
                defer sb strbuf_free end
                q.width@ for i in
                    all i app.answer_col@ == or if
                        all i and if sb '\t' strbuf_append_char sb! end
                        q row i dbq_value let v:SqValue in
                            v.kind@ match
                                [SqKind.null] =>
                                [SqKind.text] => sb v.v@ as ptr v.n@ COPY_MOST 1 + min strbuf_append sb!
                                [SqKind.blob] => sb v.v@ as ptr v.n@ COPY_MOST 2 / 1 + min add-blob sb!
                                [_] => sb v CELL_MOST dbq_text sb!
                            end
                        end
                    end
                end
                app sb all if "the row is" else "the value is" end copy-text
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  The queries before, and Tab
# ---------------------------------------------------------------------------

#past-file [*] -> [*, path:ptr | len:int]
# Where they are kept (a new string): $XDG_STATE_HOME/l2/dbview_history, else
# in ~/.local/state.
word past-file
    "XDG_STATE_HOME" getenv over 0 > and if "l2/dbview_history" path_join ret end
    2drop
    "HOME" getenv not if 2drop "." end
    ".local/state/l2/dbview_history" path_join
end

#past-read [* | app:App] -> [*]
# Reads those of the times before, and keeps new ones from now on.
word past-read
    let app:App in
        1 app.saves!
        past-file let path:str in
            defer path str_free end
            path file_read not if 2drop ret end let text:str in
                defer text str_free end
                text '\n' split_char let lines in
                    lines strlist_len let n in
                        # (the newest of them)
                        n PAST_MOST - 1 - 0 max n range i in
                            lines i strlist_get let one:str in one.len if app.past@ one str_copy strlist_push app.past! end end
                        end
                        n PAST_MOST 2 * > if
                            text.len strbuf_new let sb in
                                app.past@ strlist_len for i in sb app.past@ i strlist_get strbuf_append '\n' strbuf_append_char sb! end
                                path sb strbuf_str file_write_atomic ignore
                                sb strbuf_free
                            end
                        end
                    end
                    lines strlist_free
                end
            end
        end
    end
end

#past-add [*, app:App | text:str] -> [*]
# Remembers the statement (once when it is run again).
word past-add
    let app:App text:str in
        app.past@ strlist_len let n in
            n if app.past@ n 1 - strlist_get text streq else 0 end not if
                app.past@ text str_copy strlist_push app.past!
                app.saves@ if
                    past-file let path:str in
                        defer path str_free end
                        path path_dir mkdir_p drop
                        # (nobody else reads what one asked for)
                        path O_WRONLY O_CREAT bor O_APPEND bor O_CLOEXEC bor 384 open_file let fd in
                            fd 0 >= if
                                text.len 1 + strbuf_new text strbuf_append '\n' strbuf_append_char let sb in
                                    fd as Fd sb strbuf_str write_all ignore
                                    sb strbuf_free
                                end
                                fd as Fd syscall.close drop
                            end
                        end
                    end
                end
            end
        end
        app.past@ strlist_len app.past_at!
    end
end

#past-step [*, app:App | by:int] -> [*]
# Puts the statement before (-1) or after (1) into the line.
word past-step
    let app:App by in
        app.past@ strlist_len app.past_at@ by + let n to in
            to 0 < to n > or if ret end
            app.past_at@ n == if app.draft@ strbuf_reset app.line@ tui_input_text strbuf_append app.draft! end
            to app.past_at!
            app.line@ to n == if app.draft@ strbuf_str else app.past@ to strlist_get end tui_input_set
        end
    end
end

#offers-free [* | app:App] -> [*]
word offers-free
    let app:App in app.offers@ if app.offers@ dbq_offers_free 0 app.offers! end end
end

#line-put [*, app:App, from, len | text:str] -> [*]
# Puts the text in the place of so many bytes of the line, the cursor behind
# it.
word line-put
    let app:App from len text:str in
        app.line@ tui_input_text let old:str in
            old.len text.len + strbuf_new
            old.ptr from strbuf_append text strbuf_append old.ptr from + len + old.len from - len - strbuf_append let sb in
                app.line@ sb strbuf_str tui_input_set
                app.line@ from text.len + TuiInput.cur!
                sb strbuf_free
            end
        end
    end
end

#complete [*, app:App | by:int] -> [*]
# Tab: what can be at the cursor, then the next one or the one before.
word complete
    let app:App by in
        app.offers@ 0 == if
            app.line@ tui_input_cursor let cursor in
                app.f@ app.line@ tui_input_text cursor dbq_complete app.offer_from! app.offers!
                cursor app.offer_from@ - app.offer_len!
                by 0 > if -1 else 0 end app.offer!
            end
        end
        app.offers@ strlist_len let n in
            n 0 == if app offers-free app "Tab knows nothing for this" say ret end
            app.offer@ by + n + n % app.offer!
            app.offers@ app.offer@ strlist_get let text:str in
                app app.offer_from@ app.offer_len@ text line-put
                text.len app.offer_len!
            end
            n 1 == if app offers-free end
        end
    end
end

#begin-sql [* | app:App] -> [*]
# The cursor goes into the line; an empty one begins with the table that was
# looked at.
word begin-sql
    let app:App in
        Mode.sql app.mode!
        app.past@ strlist_len app.past_at!
        app.line@ tui_input_text nip if ret end
        app.page@ if app.page@ Page.t@ else app.list@ tui_table_row let row in row 0 < if 0 as SqTable else app row item-at Item.t@ end end end let t:SqTable in
            t if t.form@ SqForm.table == else 0 end if
                64 strbuf_new "SELECT * FROM " strbuf_append t.name@ dbq_sql_name let sb in
                    app.line@ sb strbuf_str tui_input_set
                    sb strbuf_free
                end
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Changes
# ---------------------------------------------------------------------------

#add-changes [*, sb:ptr | n:int] -> [* | sb:ptr]
word add-changes let sb n in sb n add-count n 1 == if " change" else " changes" end strbuf_append end end

#notes-free [* | app:App] -> [*]
word notes-free let app:App in app.notes@ if app.notes@ dbe_notes_free 0 app.notes! end 0 app.failed! end end

#line-of [*, app:App | line:int] -> [*, i:int | col:int]
# The change that the line of the list is about, and its column, -1: the row.
word line-of let app:App line in app.lines@ line da_get let n in n 65536 / n 65535 band 1 - end end end

#changes-read [* | app:App] -> [*]
# Makes the list of the changes, when they are others now: a line for each
# value, or for a row that is deleted.
word changes-read
    let app:App in
        app.edits@ let e:DbEdits in
            e.version@ app.lines_of@ == if ret end
            e.version@ app.lines_of!  app notes-free
            app.lines@ da_clear let lines in
                e dbe_count for i in
                    e i dbe_row let r:DbeRow in
                        r.what@ DbeWhat.deleted == r dbe_changes 0 == or if lines i 65536 * da_push lines!
                        else r.cols@ for k in r k dbe_given if lines i 65536 * k 1 + + da_push lines! end end end
                    end
                end
                lines app.lines!
                app.changes@ lines da_len tui_table_set_count
                app.changes@ tui_table_refresh
            end
        end
    end
end

#change-cell [*, sb:ptr, row:int, col:int | app:App] -> [* | sb:ptr]
word change-cell
    let sb row col app:App in
        app row line-of let i k in
            app.edits@ i dbe_row let r:DbeRow in
                sb strbuf_len let from in
                    sb col match
                        [0] => r.what@ match [DbeWhat.changed] => "change" [DbeWhat.added] => "add" [_] => "delete" end strbuf_append
                        [1] => r.table@ strbuf_append
                        [2] => r dbe_named
                        [3] => k 0 >= if app.f@ DbvFile.db@ r k column-name strbuf_append end
                        [4] =>
                            r.old@ if
                                k 0 >= if r.old@ k dbe_text
                                else r.cols@ 12 min for j in j if ", " strbuf_append end r.old@ j dbe_text end r.cols@ 12 > if ", …" strbuf_append end end
                            end
                        [_] =>
                            k 0 >= if r k dbe_given 0 dbe_text
                            elif r.what@ DbeWhat.added == if "(all defaults)" strbuf_append end
                    end
                    from app cut-cell
                end
            end
        end
    end
end

#column-name [*, db:Sqlite, r:DbeRow | col:int] -> [*, addr | len]
# Its name, or its number when the table is another one now.
word column-name
    let db:Sqlite r:DbeRow col in
        db r.table@ sq_has_table? if db r.table@ sq_table let t:SqTable in col t sq_column_count < if t col sq_column_at SqColumn.name@ ret end end end
        col 1 + int>str
    end
end

#change-look [*, app:App | row:int] -> [* | attr:int]
word change-look
    let app:App row in
        app.edits@ app row line-of drop dbe_row DbeRow.what@ DbeWhat.deleted == if TUI_RED tui_color else 0 end
    end
end

#can-write? [*, app:App, t:SqTable | adding:flag] -> [* | flag:flag]
# Whether the table is written to; says why not.
word can-write?
    let app:App t:SqTable adding in
        app.f@ t adding dbe_refusal let why:str in
            why.len 0 == if 1 ret end
            app t.name@ adding if " gets no new rows here: " else " is not written to here: " end str_cat let a:str in
                a why str_cat say-new a str_free
            end
            0
        end
    end
end

#ask-new [*, app:App, ask:Ask, col:SqColumn | vs:SqValues] -> [*]
# Asks for a value, beginning with the one there is (0: none).
word ask-new
    64 strbuf_new let app:App ask col:SqColumn vs:SqValues sb in
        defer sb strbuf_free end
        vs if sb col vs 0 dbe_plain sb! end
        app ask sb strbuf_str begin-ask
    end
end

#edit-cell [*, app:App | p:Page] -> [*]
# Asks for another value of the cursor's cell.
word edit-cell
    let app:App p:Page in
        app p.t@ 0 can-write? not if ret end
        p p.col@ page-table-col let col in
            col 0 < if app "the rowid is no column of this table: it stays as it is" say ret end
            app row-walk let c:SqRows in
                c not if ret end
                defer c sq_rows_free end
                app.edits@ c dbe_find let i in
                    i 0 >= if app.edits@ i dbe_row else 0 as DbeRow end let r:DbeRow in
                        r if r.what@ DbeWhat.deleted == if app "the row is to be deleted: u undoes that" say ret end end
                        app.place@ if app.place@ sq_values_free end
                        p page-row DbvRow.place@ dbv_places_copy app.place!
                        col app.edit_col!
                        r if r col dbe_given if app Ask.cell p.t@ col sq_column_at r col dbe_given ask-new ret end end
                        sq_values_new let vs:SqValues in
                            defer vs sq_values_free end
                            vs c col dbv_add
                            app Ask.cell p.t@ col sq_column_at vs ask-new
                        end
                    end
                end
            end
        end
    end
end

#edit-change [*, app:App, i:int | col:int] -> [*]
# Asks for the value that the change gives the column.
word edit-change
    let app:App i col in
        i app.edit! col app.edit_col!
        app.edits@ i dbe_row let r:DbeRow in
            app.f@ DbvFile.db@ r.table@ sq_table let t:SqTable in
                app Ask.field t col sq_column_at r col dbe_given ask-new
            end
        end
    end
end

#give [*, app:App | text:str] -> [*]
# Enter in the question for a value.  One that is wrong is asked for again.
word give
    let app:App text:str in
        app.back@ let back in
        try
            app.ask@ Ask.cell == if
                app.page@ let p:Page in
                    p.set@ app.place@ dbv_walk_at let c:SqRows in
                        c not if app "the row is not there any more" say ret end
                        defer c sq_rows_free end
                        app.f@ p.t@ app.edit_col@ sq_column_at text dbe_typed let vs:SqValues in app.edits@ c app.edit_col@ vs dbe_set end
                    end
                end
            else
                app.f@ DbvFile.db@ app.edits@ app.edit@ dbe_row DbeRow.table@ sq_table let t:SqTable in
                    app.f@ t app.edit_col@ sq_column_at text dbe_typed let vs:SqValues in app.edits@ app.edit@ app.edit_col@ vs dbe_give end
                end
            end
        catch let err in
            err busy-error? if app "another program writes to the file: try it again" say else app app err error-text say end
            err err_free
            app app.ask@ text begin-ask  back app.back!
        end end
        end
    end
end

#delete-row [*, app:App | p:Page] -> [*]
# The cursor's row is to be deleted, or not any more; the cursor goes on.
word delete-row
    let app:App p:Page in
        app p.t@ 0 can-write? not if ret end
        app row-walk let c:SqRows in
            c not if ret end
            defer c sq_rows_free end
            app.edits@ c dbe_delete drop
        end
        p.table@ TUI_KEY_DOWN tui_table_key drop
    end
end

#undo-row [*, app:App | p:Page] -> [*]
word undo-row
    let app:App p:Page in
        app p p page-row row-change let r:DbeRow in
            r not if app "nothing is changed in this row" say ret end
            app.edits@ app.edits@ DbEdits.rows@ r da_find dbe_undo
        end
    end
end

#add-row [*, app:App | p:Page] -> [*]
# A new row: a window with its columns.
word add-row
    let app:App p:Page in
        app p.t@ 1 can-write? not if ret end
        app.edits@ p.t@ dbe_add drop
        app app.edits@ dbe_count 1 - form-open
    end
end

#form-open [*, app:App | i:int] -> [*]
# The window with the columns of the new row that change i is.
word form-open
    let app:App i in
        i app.edit!
        app.form@ app.edits@ i dbe_row DbeRow.cols@ tui_table_set_count
        app.form@ 0 0 cursor-to  app.form@ tui_table_refresh
        Mode.form app.mode!
    end
end

#form-cell [*, sb:ptr, row:int, col:int | app:App] -> [* | sb:ptr]
word form-cell
    let sb row col app:App in
        app.edits@ app.edit@ dbe_row let r:DbeRow in
            app.f@ DbvFile.db@ r.table@ sq_table let t:SqTable in
                row t sq_column_count >= if sb ret end
                t row sq_column_at let c:SqColumn in
                    sb col match
                        [0] => c.name@ strbuf_append
                        [1] => c.type@ strbuf_append
                        [_] =>
                            r row dbe_given if r row dbe_given 0 dbe_text
                            elif t.rowid@ row == if "(the next number)" strbuf_append
                            elif c.has_default@ if
                                c.default_known@ if "(" strbuf_append c.default_sql@ strbuf_append ", the default)" strbuf_append
                                else "(is wanted: the default is an expression)" strbuf_append end
                            elif c.not_null@ if "(is wanted: NOT NULL)" strbuf_append
                            else "(NULL)" strbuf_append end
                    end
                end
            end
        end
    end
end

#key-form [*, app:App | key:int] -> [*]
# A key in the window of a new row.
word key-form
    let app:App key in
        app.form@ key vi-key tui_table_key let did in
            app.form@ TuiTable.sel@ let col in
                did 2 == key 'e' == or if app app.edit@ col edit-change  Mode.form app.back! ret end
                did if ret end
                key match
                    ['x' | 'u' | TUI_KEY_DELETE] => app.edits@ app.edit@ col 0 as SqValues dbe_give
                    [TUI_KEY_ESC | 'q' | TUI_KEY_BACKSPACE] =>
                        Mode.normal app.mode!
                        app.edits@ app.edit@ dbe_row dbe_changes 0 == if
                            app.edits@ app.edit@ dbe_undo  app "no value was given: no row is added" say
                        else app "the row is in the list of changes (4)" say end
                    [_] =>
                end
            end
        end
    end
end

#leave [* | app:App] -> [*]
# Ends; when changes are not written, only the second time.
word leave
    let app:App in
        app.edits@ dbe_count let n in
            n 0 == app.leaving@ or if 1 app.quit! ret end
            1 app.leaving!
            64 strbuf_new n add-changes " not written: W writes, q once more throws away" strbuf_append let sb in app sb strbuf_str say sb strbuf_free end
        end
    end
end

#try-changes [* | app:App] -> [*]
# Shows the changes and tries them; then it is asked whether to write them.
word try-changes
    let app:App in
        app.edits@ let e:DbEdits in
            e dbe_count 0 == if app "there are no changes to write" say ret end
            app stop-job  View.changes app.view!
            app changes-read app notes-free
            try
                e app.f@ dbe_try app.notes!
                app.notes@ strlist_len 0 == if app notes-free end
                0 app.clearing!  Mode.sure app.mode!
            catch let err in app err write-failed err err_free end end
        end
    end
end

#write-failed [*, app:App | err:ptr] -> [*]
# Says why nothing was written, below the list; the cursor goes to the change
# it is about.
word write-failed
    let app:App err in
        app notes-free
        strlist_new
        err busy-error? if "another program writes to the file: try it again" else app err error-text end str_copy strlist_push app.notes!
        1 app.failed!
        app.edits@ DbEdits.at@ let at in
            at 0 >= if
                app.lines@ da_len for i in app i line-of drop at == if app.changes@ i tui_table_select_at break end end
            end
        end
    end
end

#write-changes [* | app:App] -> [*]
word write-changes
    let app:App in
        app.edits@ dbe_count let n in
            app.notes@ if app.notes@ else strlist_new end let notes in
                0 app.notes!
                defer notes dbe_notes_free end
                try app.edits@ app.f@ notes dbe_write
                catch let err in app err write-failed err err_free ret end end
            end
            app.edits@ dbe_clear
            app.page@ if View.rows else View.tables end app.view!
            app poll
            64 strbuf_new n add-changes " written" strbuf_append let sb in app sb strbuf_str say sb strbuf_free end
        end
    end
end

#key-sure [*, app:App | key:int] -> [*]
# The answer to whether they are to be written, or thrown away.
word key-sure
    let app:App key in
        Mode.normal app.mode!
        key 'y' != if app app.clearing@ if "the changes are kept" else "nothing is written" end say app notes-free ret end
        app.clearing@ if app.edits@ dbe_clear app "the changes are thrown away" say
        else app write-changes end
    end
end

#key-changes [*, app:App | key:int] -> [*]
# A key in the list of the changes.
word key-changes
    let app:App key in
        app.edits@ dbe_count 0 == if ret end
        app changes-read
        app.changes@ key vi-key tui_table_key let did in
            app.changes@ tui_table_row let row in
                row 0 < if ret end
                app row line-of let i col in
                    app.edits@ i dbe_row DbeRow.what@ let what:DbeWhat in
                        did 2 == key 'e' == or if
                            what match
                                [DbeWhat.added] => app i form-open
                                [DbeWhat.changed] => app i col edit-change
                                [_] => app "the row is to be deleted: x keeps it" say
                            end
                            ret
                        end
                        did if ret end
                        key match
                            ['x' | 'u' | TUI_KEY_DELETE] =>
                                col 0 < if app.edits@ i dbe_undo
                                else
                                    app.edits@ i col 0 as SqValues dbe_give
                                    # (of a new row nothing is left)
                                    what DbeWhat.added == if app.edits@ i dbe_row dbe_changes 0 == if app.edits@ i dbe_undo end end
                                end
                            ['X'] => 1 app.clearing! Mode.sure app.mode!
                            ['W'] => app try-changes
                            ['w'] =>
                                app.wide@ not app.wide!
                                app.changes@ TuiTable.cols@ let cols in cols da_len for k in cols k da_get 0 TuiCol.widest! end end
                            [_] =>
                        end
                    end
                end
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Drawing
# ---------------------------------------------------------------------------

#window [*, app:App, height, width, title:str] -> [*, row, col, height | width]
# A box in the middle of the screen, as large as fits: what is inside it.
word window
    let app:App h w title:str in
        app.scr@ let scr in
            h scr tui_rows min w scr tui_cols min let hh ww in
                scr tui_rows hh - 2 / scr tui_cols ww - 2 / let row col in
                    scr row col hh ww title 0 tui_box
                    row 1 + col 2 + hh 2 - 0 max ww 4 - 0 max
                end
            end
        end
    end
end

#draw-window [*, app:App, title:str | hints:str] -> [*]
# The text over the rest.
word draw-window
    let app:App title:str hints:str in
        app.scr@ let scr in
            app scr tui_rows 2 - scr tui_cols 4 - 110 min title window let row col h w in
                app.text@ scr row col h 1 - 0 max w tui_view_draw
                scr row h + 1 - col hints TUI_BOLD TUI_DIM col w + tui_hints drop
            end
        end
    end
end

#draw-title [*, app:App | width] -> [*]
# The file at the left.
word draw-title
    let app:App w in
        app.f@ DbvFile.db@ let db:Sqlite in
            128 strbuf_new " " strbuf_append app.f@ DbvFile.path@ path_base strbuf_append "  " strbuf_append
            db.pages@ db.page_size@ * add-count " bytes, " strbuf_append
            0 let n in
                app.items@ da_len for i in app i item-at Item.ix@ 0 == if n 1 + n! end end
                n strbuf_append_int n 1 == if " table" else " tables" end strbuf_append
            end
            db.wal@ if ", WAL" strbuf_append end
            app.gone@ if "  (the file was replaced: r opens the new one)" strbuf_append end
            app.edits@ dbe_count let n in n if "  " strbuf_append n add-changes " not written" strbuf_append end end
            let sb in
                app.scr@ 0 sb strbuf_str TUI_REVERSE tui_bar
                sb strbuf_free
            end
        end
    end
end

#draw-where [*, app:App, p:Page, row | width] -> [*]
# What the page shows, and which row of how many the cursor is on.
word draw-where
    let app:App p:Page row w in
        p.set@ p.table@ TuiTable.sel@ app.scr@ let s:DbvSet sel scr in
            64 strbuf_new let sb in
                s dbv_count if
                    s sel dbv_number let n in
                        n 0 >= if sb "row " strbuf_append n 1 + add-count sb! end
                    end
                    s.total@ 0 >= if sb sb strbuf_len if " of " strbuf_append end s.total@ add-count sb strbuf_len 0 == if " rows" strbuf_append end sb! end
                elif s.at_start@ s.at_end@ and if sb "no rows" strbuf_append sb! end
                p.stale@ if sb "  (the file changed: r sorts again)" strbuf_append sb! end
                sb strbuf_str tui_width let used in
                    scr row 1 p.title@ strbuf_str TUI_BOLD w used - 3 - tui_put_clip drop
                    scr row w used - 1 - sb strbuf_str TUI_DIM tui_put drop
                end
                sb strbuf_free
            end
        end
    end
end

#show-col [*, app:App, t:TuiTable, col, row, height | width] -> [*]
# Draws the table again until the cursor's column is one of those shown.
word show-col
    let app:App t:TuiTable col row h w in
        col t.fixed@ < if ret end
        col t.left@ < if col t.left! end
        begin
            t.cols@ col da_get as TuiCol let c:TuiCol in
                c.w@ if c.x@ c.w@ + t.width@ < c.w@ c.room@ c.widest@ max w min >= or t.left@ col >= or else t.left@ col >= end if break end
            end
            t.left@ 1 + t.fixed@ max t.left!
            t app.scr@ row 0 h w tui_table_draw
        again
        t app.scr@ row 0 h w tui_table_draw
    end
end

#draw-rows [*, app:App, p:Page, row, height | width] -> [*]
word draw-rows
    let app:App p:Page row h w in
        app.scr@ p.table@ p.set@ let scr t:TuiTable s:DbvSet in
            t s dbv_count tui_table_set_count
            t scr row 0 h w tui_table_draw
            app t p.col@ row h w show-col
            # its bar is for the rows it knows: another one for all
            h 1 > if
                scr row 1 + w 1 - h 1 - 1 ' ' 0 tui_fill
                s dbv_count if
                    s t.top@ dbv_number let first in
                        first 0 >= s.total@ h 1 - > and if scr row 1 + w 1 - h 1 - first s.total@ h 1 - tui_scrollbar end
                    end
                end
            end
            s dbv_count 0 == if
                p.broken@ strbuf_len if scr row 2 + 2 p.broken@ strbuf_str TUI_RED tui_color tui_put drop end
            end
        end
    end
end

#draw-cell [*, app:App, p:Page, row | width] -> [*]
# The cursor's cell: its column, type and value on a line of its own.
word draw-cell
    let app:App p:Page row w in
        p page-row p p.col@ page-table-col app.scr@ let r:DbvRow i scr in
            r not if ret end
            i 0 < if scr row 1 "rowid " TUI_CYAN tui_color tui_put let x in scr row x r.id@ int>str 0 tui_put drop end ret end
            p.t@ i sq_column_at let c:SqColumn in
                scr row 1 c.name@ TUI_CYAN tui_color w tui_put_clip let x in
                    i r.count@ >= if ret end
                    128 strbuf_new let sb in
                        c.type@ nip if sb " " strbuf_append c.type@ strbuf_append sb! end
                        p.keys@ i key-of let k:DbvKey in k if sb " -> " strbuf_append k.table@ strbuf_append sb! end end
                        scr row x sb strbuf_str TUI_DIM w tui_put_clip 2 + x!
                        sb strbuf_reset r i dbv_cell let cell:DbvCell in
                            cell dbv_cell_text sb!
                            scr row x sb strbuf_str cell.kind@ as SqKind SqKind.null == if TUI_DIM else 0 end w tui_put_clip x!
                        end
                        sb strbuf_reset app p r row-change let e:DbeRow in
                            e if
                                e.what@ DbeWhat.deleted == if "  (the row is to be deleted)" strbuf_append
                                elif e i dbe_given if "  will be " strbuf_append e i dbe_given 0 dbe_text end
                            end
                            sb!
                        end
                        scr row x sb strbuf_str TUI_YELLOW tui_color w tui_put_clip drop
                        sb strbuf_free
                    end
                end
            end
        end
    end
end

#draw-offers [*, app:App, row | width] -> [*]
# What Tab offers, from the one that is in the line on.
word draw-offers
    let app:App row w in
        1 let x in
            app.offers@ strlist_len for i in
                x w >= if ret end
                app.offer@ i + app.offers@ strlist_len % let k in
                    app.scr@ row x app.offers@ k strlist_get i if TUI_DIM else TUI_REVERSE end w tui_put_clip 2 + x!
                end
            end
        end
    end
end

#draw-answer-state [*, app:App, row | width] -> [*]
# How many rows the answer has, or why there is none.
word draw-answer-state
    let app:App row w in
        app.query@ let q:DbQuery in
            128 strbuf_new let sb in
                app.wrong@ strbuf_len if
                    app answer-rows let n in n if sb "the first " strbuf_append n add-count " rows: " strbuf_append sb! end end
                    app.scr@ row 1 sb app.wrong@ strbuf_str strbuf_append dup sb! strbuf_str TUI_RED tui_color w tui_put_clip drop
                elif q if
                    app answer-rows let n in
                        sb q.cut_off@ if "only the first " strbuf_append end
                        n add-count n 1 == if " row" else " rows" end strbuf_append
                        app.running@ if " so far" strbuf_append end
                        q.seen@ if "  " strbuf_append q.seen@ add-count " read" strbuf_append end
                        app.took@ 100000000 >= if "  " strbuf_append app.took@ 1000000 / strbuf_append_int " ms" strbuf_append end
                        app.older@ if "  (the file changed: r runs it again)" strbuf_append end
                        sb!
                    end
                    app.scr@ row 1 sb strbuf_str TUI_DIM w tui_put_clip drop
                end
                sb strbuf_free
            end
        end
    end
end

#draw-query [*, app:App, row, height | width] -> [*]
# The line, how it went, the rows of the answer and the cursor's cell.
word draw-query
    let app:App row h w in
        app.scr@ app.answer@ app.query@ let scr t:TuiTable q:DbQuery in
            scr row 1 "SQL " TUI_BOLD tui_put let x in
                app.mode@ Mode.sql == if app.line@ scr row x w x - 1 - 1 max TUI_UNDERLINE tui_input_draw
                elif app.asked@ strbuf_len if scr row x app.asked@ strbuf_str 0 w tui_put_clip drop
                else scr row x "e writes a query" TUI_DIM tui_put drop end
            end
            app.offers@ if app row 1 + w draw-offers else app row 1 + w draw-answer-state end
            q 0 == if ret end
            t app answer-rows tui_table_set_count
            app.query@ dbq_rows_come? app.running@ not or if
                t scr row 2 + 0 h 3 - 0 max w tui_table_draw
                app t app.answer_col@ row 2 + h 3 - 0 max w show-col
            end
            h 4 > t.sel@ app answer-rows u< and if
                scr row h + 1 - 1 q app.answer_col@ dbq_name TUI_CYAN tui_color w tui_put_clip 2 + let x in
                    128 strbuf_new q t.sel@ app.answer_col@ dbq_value CELL_MOST dbq_text let sb in
                        scr row h + 1 - x sb strbuf_str q t.sel@ app.answer_col@ dbq_value SqValue.kind@ SqKind.null == if TUI_DIM else 0 end w tui_put_clip drop
                        sb strbuf_free
                    end
                end
            end
        end
    end
end

#draw-changes [*, app:App, row, height | width] -> [*]
# The list of what is to be written, and below it what is to be known.
word draw-changes
    let app:App row h w in
        app.scr@ let scr in
            app changes-read
            app.edits@ dbe_count 0 == if
                scr row 1 + 2 "Nothing is to be written. In the rows: e changes a value, a adds a row, d deletes one." TUI_DIM tui_put drop ret
            end
            app.notes@ if app.notes@ strlist_len else 0 end let n in
                n h 2 / min 0 max let shown in
                    app.changes@ scr row 0 h shown - 0 max w tui_table_draw
                    shown for i in
                        scr row h + shown - i + 1
                        i shown 1 - == n shown > and if n shown - 1 + "and %d more" sprintf else app.notes@ i strlist_get str_copy end let text:str in
                            text app.failed@ if TUI_RED else TUI_YELLOW end tui_color w tui_put_clip drop
                            text str_free
                        end
                    end
                end
            end
        end
    end
end

#draw-form [* | app:App] -> [*]
# The window with the columns of a new row.
word draw-form
    let app:App in
        app.scr@ app.edits@ app.edit@ dbe_row let scr r:DbeRow in
            r.table@ "a new row of %s" sprintf let title:str in
                app r.cols@ 4 + scr tui_rows 2 - min scr tui_cols 4 - 100 min title window let row col h w in
                    title str_free
                    app.form@ scr row col h 1 - 0 max w tui_table_draw
                    scr row h + 1 - col "Enter give a value  x take it back  Esc done" TUI_BOLD TUI_DIM col w + tui_hints drop
                end
            end
        end
    end
end

const TABLE_HINTS "? help  Enter its rows  i about it  / find  2 rows  3 query  q quit"
const ROW_HINTS "? help  Enter card  / search  = filter  s sort  o follow  g go to  y copy  e edit  3 query  Backspace back  q quit"
const EDIT_HINTS "? help  e edit  a add  d delete  u undo  4 the list  W write  q quit"
const CHANGE_HINTS "? help  W write them  Enter edit  x throw one away  X all  2 rows  q quit"
const SQL_HINTS "Enter run  Tab complete  Up Down queries before  Esc leave the line"
const ANSWER_HINTS "? help  e edit the query  Enter card  y copy  r run again  1 tables  2 rows  q quit"

#draw-progress [*, app:App | sb:ptr] -> [* | sb:ptr]
# What is being done, or nothing.
word draw-progress
    let app:App sb in
        app.page@ let p:Page in
            app.job@ match
                [Job.search] =>
                    sb "searching for '" strbuf_append app.words@ strbuf_str strbuf_append "': " strbuf_append
                    p.finder@ DbvSet.seen@ add-count " rows looked at  (Esc stops)" strbuf_append
                [Job.sort] =>
                    app.sort@ let q:DbvSort in
                        sb "no index has this order, so all rows are read: " strbuf_append q.seen@ add-count
                        q dbv_sort_part let n in n 0 >= if ", sorted " strbuf_append n strbuf_append_int "%" strbuf_append end end
                        "  (Esc stops)" strbuf_append
                    end
                [_] =>
                    app.view@ View.query == if
                        app.running@ if
                            app.query@ let q:DbQuery in
                                sb q.seen@ add-count " rows read" strbuf_append
                                q.phase@ DbqPhase.sort == q.phase@ DbqPhase.grouped == or if ", sorting" strbuf_append end
                                q.restarts@ if ", from the start again as the file changed" strbuf_append end
                                "  (Esc stops)" strbuf_append sb!
                            end
                        end
                        sb ret
                    end
                    sb p if
                        app.view@ View.rows == p.set@ DbvSet.open@ 0 != and p.broken@ strbuf_len 0 == and
                        p.set@ let s:DbvSet in s.at_end@ not s dbv_count app.scr@ tui_rows < and end and
                        if p.set@ DbvSet.seen@ add-count " rows looked at  (Esc stops)" strbuf_append end
                    end
            end
        end
    end
end

#ask-label [* | app:App] -> [*, addr | len]
# What the question at the bottom is (a new string).
word ask-label
    let app:App in
        app.page@ let p:Page in
            app.ask@ match
                [Ask.search] => app.view@ View.tables == if "tables with " else "search: " end str_copy
                [Ask.text] => "only rows that have the text: " str_copy
                [Ask.cell] => p.t@ app.edit_col@ sq_column_at SqColumn.name@ "%s (a text, or =NULL, =x'00', =1+2): " sprintf
                [Ask.field] =>
                    app.f@ DbvFile.db@ app.edits@ app.edit@ dbe_row DbeRow.table@ sq_table app.edit_col@ sq_column_at SqColumn.name@ "%s (a text, or =NULL, =x'00', =1+2): " sprintf
                [Ask.value] => p.t@ p p.col@ page-table-col sq_column_at SqColumn.name@ "only rows where %s = " sprintf
                [_] =>
                    p order-column let col in
                        col -2 == if "go to row number: " str_copy elif col -1 == if "go to rowid: " str_copy
                        else p.t@ col sq_column_at SqColumn.name@ "go to %s = " sprintf end
                    end
            end
        end
    end
end

#draw-bottom [*, app:App, row | width] -> [*]
# A question, what is being done, what was said last, or the keys.
word draw-bottom
    let app:App row w in
        app.scr@ let scr in
            app.mode@ Mode.ask == if
                app ask-label let label:str in
                    scr row 1 label TUI_BOLD tui_put let x in
                        app.input@ scr row x w x - 1 - 1 max TUI_UNDERLINE tui_input_draw
                    end
                    label str_free
                end
                # (what was wrong with it)
                app.said@ strbuf_len monotonic_ns app.said_until@ < and row 2 > and if
                    scr row 1 - 0 1 w ' ' 0 tui_fill
                    scr row 1 - 1 app.said@ strbuf_str TUI_YELLOW tui_color w tui_put_clip drop
                end
                ret
            end
            app.mode@ Mode.sure == if
                64 strbuf_new app.clearing@ if "y throws away " else "y writes " end strbuf_append app.edits@ dbe_count add-changes
                app.clearing@ if ", any other key keeps them" else " to " strbuf_append app.f@ DbvFile.path@ path_base strbuf_append ", any other key does not" end strbuf_append
                app.notes@ if "  (read the lines above)" strbuf_append end let sb in
                    scr row 1 sb strbuf_str TUI_YELLOW tui_color TUI_BOLD bor w tui_put_clip drop
                    sb strbuf_free
                end
                ret
            end
            app 64 strbuf_new draw-progress let sb in
                sb strbuf_len if scr row 1 sb strbuf_str TUI_YELLOW tui_color w tui_put_clip drop
                elif app.said@ strbuf_len monotonic_ns app.said_until@ < and if scr row 1 app.said@ strbuf_str TUI_YELLOW tui_color w tui_put_clip drop
                else scr row 1 app.mode@ Mode.sql == if SQL_HINTS else app.view@ match [View.tables] => TABLE_HINTS [View.rows] => app.edits@ dbe_count if EDIT_HINTS else ROW_HINTS end [View.changes] => CHANGE_HINTS [_] => ANSWER_HINTS end end TUI_BOLD TUI_DIM w tui_hints drop end
                sb strbuf_free
            end
        end
    end
end

const VIEW_NAMES "1 tables|2 rows|3 query|4 changed"

const HELP "Keys

arrows, h j k l, PgUp PgDn    move the cursor (the wheel and a click too)
Home End                      the first, the last row
Tab  1 2 3 4                  the tables, the rows, a query, what is changed
?  q                          this help, quit

The tables

Enter                         the rows; of an index: in its order
i                             columns, keys, indexes and the statement that made it
/                             only those with these words
r                             read again

The rows

Enter  v                      the row as a card, all values whole;
                              ] and [ go to the next and the one before
/  n  N                       search all columns for a text, the next, the one before
                              (at the end it goes on from the start)
=                             only rows with this value in the column
f                             only rows with a value that is typed
&                             only rows that have a text somewhere
s                             sort by the column; once more: the greatest first
S                             the table's own order again
o                             the row in another table that a cyan value refers to
Backspace                     back to the page before
g                             go to a rowid; when sorted, to a value or a row's number
y  Y                          copy the value, the row (with tabs)
w                             wide columns, or not
i                             about the table
r                             read again, sort again
Esc                           stop what is being done

Changes

e                             change the value: a text, of which the column makes a
                              number when it is one of numbers; after a = an
                              expression, as =NULL, ='7', =x'00ff', =upper('a')
a                             add a row; what is not given gets its default
d                             delete the row, or not
u                             the row as it was
4                             the list: each value as it was and as it will be
  Enter                       change it again
  x  X                        throw one away, all of them
W                             write them: they are tried first, then it is asked

Nothing is written before the y after W; then all of it is, or nothing: also when
another program changed one of the rows. The file is open for reading only until W.
Of foreign keys the list says what will refer to nothing; as in SQLite, unless a
program turns them on, that is no error. Tables with triggers, CHECK and some
other things are not written to: e says why.

The query

e  /                          write a SELECT in the line at the top
  Enter                       run it
  Tab  Shift-Tab              complete the name of a table or column, or a word of
                              SQL; once more: the next one, the one before
  Up  Down                    the queries before (they are kept for the next time)
  Esc                         leave the line
Enter  v                      the row as a card
y  Y  w                       copy the value, the row; wide columns
r                             run it again
Esc                           stop it; what was found so far stays

SELECT has expressions, WHERE, JOIN and LEFT JOIN, GROUP BY, HAVING, ORDER BY,
LIMIT, DISTINCT, CASE, CAST, the sums (count, sum, total, avg, min, max,
group_concat) and SQLite's plain functions; the answer is SQLite's. What is not
there (a SELECT in a SELECT, UNION, WITH, windows, dates) is said, not guessed.
Of a longer answer the first 100,000 rows are kept.

NULL is grey; a text '' shows nothing. A blob is x'..' with its size.

Values are found by an index when there is one, else every row is looked at: the
title says which. The file is locked only while something is read, so other
programs can write to it; what they wrote is shown within a second. Rows that
were sorted stay as they were until r."

#draw [* | app:App] -> [*]
# Everything, each time: tui_render sends what changed.
word draw
    let app:App in
        app.scr@ app.page@ let scr p:Page in
            1 app.drawing!  0 app.look_row!
            defer 0 app.drawing! end
            scr tui_rows scr tui_cols let h w in
                scr tui_clear
                scr tui_cursor_hide
                app w draw-title
                VIEW_NAMES '|' split_char let names in
                    scr 1 0 names app.view@ TUI_DIM TUI_BOLD TUI_UNDERLINE bor tui_tabs let x in
                        app.view@ View.tables == app.list@ TuiTable.filter@ strbuf_str nip 0 != and if
                            scr 1 x 2 + "with '" TUI_DIM tui_put let y in
                                scr 1 y app.list@ TuiTable.filter@ strbuf_str TUI_YELLOW tui_color tui_put let z in scr 1 z "'" TUI_DIM tui_put drop end
                            end
                        end
                    end
                    names strlist_free
                end
                app.view@ View.tables == if
                    # what the selected one is, beside the list when there is room
                    w 110 >= if w 3 * 5 / else w end let left in
                        app.list@ scr 2 0 h 3 - 0 max left tui_table_draw
                        left w < h 6 > and if
                            app.list@ tui_table_row let row in
                                row 0 >= app.mode@ Mode.normal == app.mode@ Mode.ask == or and if
                                    app.text@ tui_view_clear
                                    512 strbuf_new app row item-at about-item let sb in app.text@ sb strbuf_str 0 tui_view_add sb strbuf_free end
                                    app.text@ scr 2 left 2 + h 3 - w left - 2 - tui_view_draw
                                end
                            end
                        end
                    end
                    app.items@ da_len 0 == if scr 3 2 "the file has no tables" TUI_DIM tui_put drop end
                elif app.view@ View.query == if app 2 h 3 - 0 max w draw-query
                elif app.view@ View.changes == if app 2 h 3 - 0 max w draw-changes
                elif p if
                    app p 2 w draw-where
                    app p 3 h 5 - 0 max w draw-rows
                    h 6 > if app p h 2 - w draw-cell end
                else scr 3 2 "Enter on a table shows its rows" TUI_DIM tui_put drop end
                app.mode@ Mode.ask == app.back@ Mode.form == and if app draw-form end
                h 2 > if app h 1 - w draw-bottom end
                app.mode@ match
                    [Mode.card] => app app.view@ View.query == if "a row of the answer" else p.set@ DbvSet.table@ end "] next  [ before  Up Down scroll  Esc back" draw-window
                    [Mode.about] => app "about" "Up Down scroll  Esc back" draw-window
                    [Mode.help] => app "l2 dbview" "Up Down scroll  Esc back" draw-window
                    [Mode.form] => app draw-form
                    [_] =>
                end
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Keys
# ---------------------------------------------------------------------------

#open-item [* | app:App] -> [*]
# The rows of the table (or in the order of the index) that is selected.
word open-item
    let app:App in
        app.list@ tui_table_row let row in
            row 0 < if ret end
            app row item-at let it:Item in
                it.t@ let t:SqTable in
                    t.form@ SqForm.table != if app t.name@ it item-kind "%s is a %s: its rows are not in the file (i shows what it is)" sprintf say-new ret end
                    t.problem@ nip if app t.name@ t.problem@ "the statement that made %s is not understood: %s" sprintf say-new ret end
                    app.f@ t.name@ dbv_set let s:DbvSet in
                        defer on-failure s dbv_set_free end
                        s dbv_plan
                        it.ix@ if s it.ix@ SqIndex.name@ dbv_by end
                        s dbv_start
                        app pages-free
                        app s page-new
                    end
                end
            end
        end
    end
end

#show-about [* | app:App] -> [*]
# The window with everything about the table or index.
word show-about
    let app:App in
        app.text@ tui_view_clear app.text@ 0 tui_view_set_top
        512 strbuf_new app.view@ View.tables == if
            app.list@ tui_table_row let row in row 0 >= if app row item-at about-item end end
        elif app.page@ if
            app.items@ da_len for i in
                app i item-at let it:Item in it.t@ app.page@ Page.t@ == it.ix@ 0 == and if it about-item break end end
            end
        end
        let sb in
            sb strbuf_len if app.text@ sb strbuf_str 0 tui_view_add Mode.about app.mode! end
            sb strbuf_free
        end
    end
end

#begin-ask [*, app:App, ask:Ask | text:str] -> [*]
# Asks for a text at the bottom.
word begin-ask
    let app:App ask text:str in
        ask app.ask!  Mode.normal app.back!  app.input@ text tui_input_set  Mode.ask app.mode!
    end
end

#answer [*, app:App | text:str] -> [*]
# Enter in a question.
word answer
    let app:App text:str in
        app.ask@ match
            [Ask.search] =>
                app.view@ View.tables == if ret end
                text.len if app.words@ strbuf_reset text strbuf_append app.words! end
                app.page@ let p:Page in p.finder@ if p.finder@ dbv_set_free 0 p.finder! end end
                app 1 search
            [Ask.text] =>
                text.len 0 == if ret end
                app.page@ Page.set@ dbv_narrow let n:DbvSet in
                    n text dbv_has n dbv_plan n dbv_start
                    app n page-new
                end
            [Ask.value] =>
                app.page@ dup Page.col@ page-table-col let col in
                    app col app.page@ Page.set@ col text dbv_typed open-narrow
                end
            [Ask.cell | Ask.field] => app text give
            [_] => app text go-to
        end
    end
end

#key-ask [*, app:App | key:int] -> [*]
word key-ask
    let app:App key in
        app.view@ View.tables == let names in
            app.input@ key tui_input_key match
                [TUI_INPUT_SUBMIT] =>
                    app.back@ app.mode!
                    app.input@ tui_input_text str_copy let text:str in defer text str_free end app text answer end
                [TUI_INPUT_CANCEL] => app.back@ app.mode! names if app.list@ "" tui_table_filter end
                [TUI_INPUT_CHANGED] => names if app.list@ app.input@ tui_input_text tui_table_filter end
                [TUI_INPUT_IGNORED] => names if app.list@ key tui_table_key drop end
                [_] =>
            end
        end
    end
end

#key-tables [*, app:App | key:int] -> [*]
word key-tables
    let app:App key in
        key match
            ['j'] => TUI_KEY_DOWN key!
            ['k'] => TUI_KEY_UP key!
            [_] =>
        end
        app.list@ key tui_table_key let did in
            did 2 == if app open-item end
            did if ret end
        end
        key match
            ['/'] => app Ask.search app.list@ TuiTable.filter@ strbuf_str begin-ask
            ['i'] => app show-about
            ['r'] => app app.f@ DbvFile.path@ str_copy let path:str in defer path str_free end path open-file end
            [TUI_KEY_ESC] => app.list@ "" tui_table_filter
            [_] =>
        end
    end
end

#key-col [*, t:TuiTable, col:int | key:int] -> [* | col:int]
# The column that the key (Left, Right, a click) takes the cursor to.
word key-col
    let t:TuiTable col key in
        t.cols@ let cols in
            key match
                [TUI_KEY_LEFT] => col 1 - 0 max
                [TUI_KEY_RIGHT] => col 1 + cols da_len 1 - min 0 max
                [TUI_KEY_CLICK] =>
                    cols da_len for i in
                        cols i da_get as TuiCol let c:TuiCol in
                            c.w@ tui_mouse_col c.x@ >= and if tui_mouse_col c.x@ c.w@ + 2 + < else 0 end if i ret end
                        end
                    end
                    col
                [_] => col
            end
        end
    end
end

#vi-key [* | key:int] -> [* | key:int]
# h j k l and G as the keys they stand for.
word vi-key
    let key in
        key match
            ['j'] => TUI_KEY_DOWN
            ['k'] => TUI_KEY_UP
            ['h'] => TUI_KEY_LEFT
            ['l'] => TUI_KEY_RIGHT
            ['G'] => TUI_KEY_END
            [_] => key
        end
    end
end

#key-move [*, app:App, p:Page | key:int] -> [* | used:flag]
# The keys that move the cursor.
word key-move
    let app:App p:Page key in
        p.set@ p.table@ let s:DbvSet t:TuiTable in
            key vi-key key!
            t p.col@ key key-col p.col!
            key match
                [TUI_KEY_LEFT | TUI_KEY_RIGHT] => 1 ret
                [TUI_KEY_HOME] => p page-top 1 ret
                [TUI_KEY_END] =>
                    p.broken@ strbuf_reset p.broken!
                    s.at_end@ if t s dbv_count 1 - 0 max tui_table_select_at
                    else s dbv_end t 0 0 cursor-to 1 p.last! end
                    1 ret
                [_] =>
            end
            t key tui_table_key let did in
                did if 0 p.last! end
                did 2 == if app card-fill Mode.card app.mode! end
                did
            end
        end
    end
end

#key-rows [*, app:App, p:Page | key:int] -> [*]
word key-rows
    let app:App p:Page key in
        key TUI_KEY_ESC == if
            app.job@ Job.none != if
                app.job@ Job.sort == if app.sort@ DbvSort.seen@ else p.finder@ DbvSet.seen@ end let seen in
                    app stop-job
                    96 strbuf_new "stopped after " strbuf_append seen add-count " rows" strbuf_append let sb in app sb strbuf_str say sb strbuf_free end
                end
            elif p.set@ DbvSet.open@ p.set@ DbvSet.at_end@ not and if p.broken@ strbuf_reset "stopped: r goes on" strbuf_append p.broken! app "stopped: r goes on" say end
            ret
        end
        app p key key-move if ret end
        key match
            ['v'] => app card-fill Mode.card app.mode!
            ['/'] => app Ask.search "" begin-ask
            ['n'] => app 1 search
            ['N'] => app -1 search
            ['='] => app filter-cell
            ['f'] =>
                p p.col@ page-table-col 0 < if app "a rowid is there once: g goes to one" say else app Ask.value "" begin-ask end
            ['&'] => app Ask.text "" begin-ask
            ['s'] =>
                p p.col@ page-table-col let col in
                    app col dup p.sort_col@ == p.sort_desc@ not and page-sort
                end
            ['S'] => app -1 0 page-sort
            ['o'] => app follow
            [TUI_KEY_BACKSPACE | 'b'] => app page-back
            ['g' | ':'] =>
                p order-column -3 == if app "g cannot go to a value in this order" say
                else app Ask.go "" begin-ask end
            ['e'] => app p edit-cell
            ['a'] => app p add-row
            ['d'] => app p delete-row
            ['u'] => app p undo-row
            ['W'] => app try-changes
            ['y'] => app 0 copy
            ['Y'] => app 1 copy
            ['w'] =>
                app.wide@ not app.wide!
                p.table@ TuiTable.cols@ let cols in cols da_len for i in cols i da_get 0 TuiCol.widest! end end
            ['i'] => app show-about
            ['r'] =>
                p.stale@ p.sort_col@ 0 >= and p.set@ DbvSet.list@ 0 != and if app p.sort_col@ p.sort_desc@ page-sort
                else p.set@ DbvSet.at_end@ not p.broken@ strbuf_len 0 != and if p.broken@ strbuf_reset p.broken! else p page-reload end end
            [_] =>
        end
    end
end

#key-sql [*, app:App | key:int] -> [*]
# A key in the statement's line.
word key-sql
    let app:App key in
        key match
            [TUI_KEY_TAB] => app 1 complete ret
            [TUI_KEY_BACKTAB] => app -1 complete ret
            [_] =>
        end
        app offers-free
        key match
            [TUI_KEY_UP] => app -1 past-step ret
            [TUI_KEY_DOWN] => app 1 past-step ret
            [_] =>
        end
        app.line@ key tui_input_key match
            [TUI_INPUT_SUBMIT] =>
                app.line@ tui_input_text trim let text:str in
                    text.len 0 == if ret end
                    app.asked@ strbuf_reset text strbuf_append app.asked!
                end
                app app.asked@ strbuf_str past-add
                app query-run
                # (one that is wrong is written on)
                app.running@ if Mode.normal app.mode! end
            [TUI_INPUT_CANCEL] => Mode.normal app.mode!
            [_] =>
        end
    end
end

#key-answer [*, app:App | key:int] -> [*]
# A key in the answer.
word key-answer
    let app:App key in
        key vi-key key!
        key match
            [TUI_KEY_ESC] => app.running@ if app query-stop end ret
            ['e' | '/' | ':' | 'i'] => app begin-sql ret
            ['r'] => app.asked@ strbuf_len if app query-run end ret
            [_] =>
        end
        app.answer@ let t:TuiTable in
            t 0 == if ret end
            t app.answer_col@ key key-col app.answer_col!
            key TUI_KEY_LEFT == key TUI_KEY_RIGHT == or if ret end
            t key tui_table_key let did in
                did 2 == key 'v' == or if app answer-card Mode.card app.mode! ret end
                did if ret end
            end
            key match
                ['y'] => app 0 answer-copy
                ['Y'] => app 1 answer-copy
                ['w'] =>
                    app.wide@ not app.wide!
                    t.cols@ let cols in cols da_len for i in cols i da_get 0 TuiCol.widest! end end
                [_] =>
            end
        end
    end
end

#key-normal [*, app:App | key:int] -> [*]
word key-normal
    let app:App key in
        key match
            ['q' | TUI_KEY_F10] => app leave ret
            ['?' | TUI_KEY_F1] =>
                app.text@ tui_view_clear app.text@ HELP 0 tui_view_add app.text@ 0 tui_view_set_top Mode.help app.mode! ret
            [TUI_KEY_TAB] => app.view@ match [View.tables] => View.rows [View.rows] => View.query [View.query] => View.changes [_] => View.tables end app.view! ret
            [TUI_KEY_BACKTAB] => app.view@ match [View.tables] => View.changes [View.rows] => View.tables [View.query] => View.rows [_] => View.query end app.view! ret
            ['1'] => View.tables app.view! ret
            ['2'] => View.rows app.view! ret
            ['3'] =>
                View.query app.view!
                app.asked@ strbuf_len 0 == if app begin-sql end
                ret
            ['4'] => View.changes app.view! ret
            [_] =>
        end
        key 'r' == app.gone@ and if
            app.f@ DbvFile.path@ str_copy let path:str in defer path str_free end app path open-file end ret
        end
        app.view@ View.tables == if app key key-tables
        elif app.view@ View.query == if app key key-answer
        elif app.view@ View.changes == if app key key-changes
        elif app.page@ if app app.page@ key key-rows end
    end
end

#card-step [*, app:App | by:int] -> [*]
# The card of the next row, or the one before.
word card-step
    let app:App by in
        app.view@ View.query == if
            app.answer@ let t:TuiTable in
                t.sel@ by + app answer-rows u< if t t.sel@ by + tui_table_select_at app answer-card end
            end
            ret
        end
        app.page@ let p:Page in
            p.table@ TuiTable.sel@ by + let to in
                to p.set@ dbv_count u< if p.table@ to tui_table_select_at app card-fill end
            end
        end
    end
end

#handle-key [*, app:App | key:int] -> [*]
word handle-key
    let app:App key in
        app.mode@ match
            [Mode.normal] => app key key-normal
            [Mode.ask] => app key key-ask
            [Mode.sql] => app key key-sql
            [Mode.form] => app key key-form
            [Mode.sure] => app key key-sure
            [_] =>
                key match
                    [TUI_KEY_ESC | TUI_KEY_ENTER | 'q' | TUI_KEY_BACKSPACE] => Mode.normal app.mode! ret
                    [']' | '['] => app.mode@ Mode.card == if app key ']' == if 1 else -1 end card-step ret end
                    ['j'] => TUI_KEY_DOWN key!
                    ['k'] => TUI_KEY_UP key!
                    [_] =>
                end
                app.text@ key tui_view_key drop
        end
    end
end

#handle [*, app:App | key:int] -> [*]
# A key.  What it could not do is said.
word handle
    let app:App key in
        key 'q' != key 3 != and key TUI_KEY_F10 != and key TUI_KEY_NONE != and if 0 app.leaving! end
        key match
            [TUI_KEY_EOF] => 1 app.quit! ret
            [3] => app leave ret
            [12] => app.scr@ tui_invalidate ret
            [26] => tui_suspend app.scr@ tui_invalidate ret
            [TUI_KEY_RESIZE] => app.scr@ tui_term_size tui_screen_resize ret
            [TUI_KEY_NONE] => ret
            [_] =>
        end
        try app key handle-key
        catch let err in
            err busy-error? if app "another program writes to the file: try it again" say
            else app app err error-text say end
            err err_free
        end end
    end
end

# ---------------------------------------------------------------------------
#  Start and end
# ---------------------------------------------------------------------------

#app-new [*] -> [* | app:App]
word app-new
    App.size halloc as App let app:App in
        app App.size memzero
        View.tables app.view!  Mode.normal app.mode!  Job.none app.job!
        32 da_new app.items!  tui_input_new app.input!  32 strbuf_new app.words!
        tui_view_new app.text!  64 strbuf_new app.said!
        tui_input_new app.line!  64 strbuf_new app.asked!  64 strbuf_new app.wrong!  64 strbuf_new app.draft!  strlist_new app.past!
        q( app | app @ item-cell ) tui_table_new let table:TuiTable in
            table app.list!
            table "NAME" 12 TUI_COL_FIT tui_table_column
            table "KIND" 5 TUI_COL_FIT tui_table_column
            table "ROWS" 6 TUI_COL_NUMBER TUI_COL_DOWN bor TUI_COL_FIT bor tui_table_column
            table "COLS" 4 TUI_COL_NUMBER TUI_COL_DOWN bor tui_table_column
            table "INDEXES" 7 TUI_COL_NUMBER TUI_COL_DOWN bor tui_table_column
            table "COLUMNS" 10 TUI_COL_REST tui_table_column
            2 table.gap!  1 table.fixed!
            q( app | app @ item-value ) table.values!
            q( app | let row col attr in
                attr if attr
                elif app @ row item-at Item.ix@ col 5 == or if TUI_DIM
                else 0 end
            end ) table.style!
        end
        dbe_new app.edits!  32 da_new app.lines!
        q( app | app @ change-cell ) tui_table_new let table:TuiTable in
            table app.changes!
            table "WHAT" 6 TUI_COL_FIT tui_table_column
            table "TABLE" 5 TUI_COL_FIT tui_table_column
            table "ROW" 3 TUI_COL_FIT tui_table_column
            table "COLUMN" 6 TUI_COL_FIT tui_table_column
            table "WAS" 10 TUI_COL_FIT tui_table_column
            table "WILL BE" 10 TUI_COL_REST tui_table_column
            2 table.gap!  0 table.fixed!
            q( app | let row col attr in
                attr if attr elif col 5 == if TUI_YELLOW tui_color else app @ row change-look end
            end ) table.style!
        end
        q( app | app @ form-cell ) tui_table_new let table:TuiTable in
            table app.form!
            table "COLUMN" 8 TUI_COL_FIT tui_table_column
            table "TYPE" 4 TUI_COL_FIT tui_table_column
            table "VALUE" 10 TUI_COL_REST tui_table_column
            2 table.gap!
            q( app | let row col attr in
                attr if attr elif app @ App.edits@ app @ App.edit@ dbe_row row dbe_given if 0 else TUI_DIM end
            end ) table.style!
        end
        app
    end
end

#app-free [* | app:App] -> [*]
word app-free
    let app:App in
        app pages-free app items-free app query-free app offers-free
        app notes-free app.edits@ dbe_free app.lines@ da_free app.changes@ table-free app.form@ table-free
        app.place@ if app.place@ sq_values_free end
        app.line@ tui_input_free app.asked@ strbuf_free app.wrong@ strbuf_free app.draft@ strbuf_free
        app.past@ dbq_offers_free
        app.items@ da_free app.list@ table-free
        app.input@ tui_input_free app.words@ strbuf_free app.text@ tui_view_free app.said@ strbuf_free
        app.f@ if app.f@ dbv_close end
        app.scr@ if app.scr@ tui_screen_free end
        app hfree
    end
end

#work-all [* | app:App] -> [*]
# Everything there is to do, and the screen after it.
word work-all
    let app:App in
        begin
            while app work do
                app.wait_until@ monotonic_ns > if 50 sleep_ms end
            end
            app draw
            # (a wider screen, or another page, can want more)
            app work not if break end
        again
        app draw
    end
end

#run-headless [*, app:App, rows, cols | keys:str] -> [*]
# Without a terminal: the keys (each part between newlines read on its
# own), then the screen printed.
word run-headless
    let app:App rows cols keys:str in
        rows cols tui_screen_new app.scr!
        app work-all
        keys '\n' split_char let parts in
            parts strlist_len for i in
                parts i strlist_get tui_feed
                begin
                    tui_next_key let key in
                        key TUI_KEY_NONE == app.quit@ or if break end
                        # (nothing here to suspend, nor another size)
                        key 26 != if app key handle app work-all end
                    end
                again
            end
            parts strlist_free
        end
        app.scr@ tui_text write_buf
    end
end

#run-tui [* | app:App] -> [* | ok:flag]
# On the terminal, until it is told to stop.
word run-tui
    let app:App in
        tui_init not if 0 ret end
        tui_guard
        tui_term_size tui_screen_new app.scr!
        1 tui_mouse
        0 0 let busy drawn in
            begin
                # (what is quickly done is not drawn half done)
                busy not monotonic_ns drawn - 50000000 > or if app draw app.scr@ tui_render monotonic_ns drawn! end
                busy if app.wait_until@ monotonic_ns > if 100 else 0 end else 1000 end tui_read_key let key in
                    app key handle
                    key TUI_KEY_NONE != if 0 drawn! end
                end
                app.quit@ if break end
                monotonic_ns app.polled@ - POLL > if app poll end
                app work busy!
            again
        end
        tui_end
        1
    end
end

#options [*] -> [* | ap:ptr]
word options
    "l2 dbview" "Shows what is in a SQLite database file: its tables, their rows, and the\nanswers to queries. Changes to rows are written when W and then y are pressed.\nThe keys are listed under ?." ap_new
    "FILE" "the database; after it, a table to begin with" ap_positional
    "query" 'q' "SQL: print the answer to a SELECT (- reads it from the input)" ap_option
    "table" 't' "print it, or the table, or the list of tables, in columns" ap_flag
    "csv" 'c' "the same as CSV, with the names first" ap_flag
    "json" 'j' "the same as a JSON array of objects" ap_flag
    "no-history" 0 "do not read or keep the queries that are typed" ap_flag
    "screen" 0 "ROWSxCOLS: draw once on such a screen, without a terminal" ap_option
    "keys" 0 "the keys typed before that" ap_option
end

#wrong [* | text:str] -> [*]
# Says it and ends.
word wrong "l2 dbview: " ewrite_buf eputs 2 exit end

#screen-size [* | text:str] -> [*, rows | cols]
# `24x80`; 0 0 when it is not one.
word screen-size
    'x' str_cut drop let rows:str cols:str in
        rows parse_int cols parse_int let r rok c cok in
            rok cok and r 1 - 1000 u< and c 1 - 1000 u< and if r c else 0 0 end
        end
    end
end

#print-answer [*, path:str, sql:str | form:DbqForm] -> [* | code:int]
# The answer on the standard output: 1 when there is none, or not all.
word print-answer
    let path:str sql:str form:DbqForm in
        try
            path dbv_open let f:DbvFile in
                defer f dbv_close end
                f sql dbq_new let q:DbQuery in
                    defer q dbq_free end
                    1 q.hold!
                    q 1 as Fd form dbq_write let err in
                        err 0 < if "l2 dbview: the answer cannot be written: " ewrite_buf err neg errno_name eputs 1 ret end
                    end
                end
            end
        catch let err in
            "l2 dbview: " ewrite_buf err err_msg eputs
            err err_free
            1 ret
        end end
        0
    end
end

#print-asked [*, ap:ptr | form:DbqForm] -> [* | code:int]
# What the options say to print: a query, a table or the list of tables.
word print-asked
    over ap_pos_len let ap form:DbqForm n in
        ap "query" ap_get let sql:str query in
            query if
                n 2 == if "a table or --query, not both" wrong end
                sql "-" streq if read_stdin 0 < if "the input cannot be read" wrong end sql! else sql str_copy sql! end
            elif n 2 == if
                64 strbuf_new "SELECT * FROM " strbuf_append ap 1 ap_pos dbq_sql_name let sb in sb strbuf_str str_copy sql! sb strbuf_free end
            else "SELECT type, name, tbl_name AS \"table\" FROM sqlite_schema WHERE name NOT LIKE 'sqlite~_%' ESCAPE '~'" str_copy sql! end
            ap 0 ap_pos sql form print-answer
            sql str_free
        end
    end
end

#start [* | ap:ptr] -> [* | code:int]
word start
    let ap in
        ap ap_pos_len let n in
            n 0 == if "which file? l2 dbview FILE [TABLE]" wrong end
            n 2 > if "one file and one table" wrong end
            ap "table" ap_flag? ap "csv" ap_flag? ap "json" ap_flag? ap "screen" ap_get nip nip let table csv json headless in
                table csv + json + 1 > if "one of --table, --csv and --json" wrong end
                table csv + json + if 1 else ap "query" ap_get nip nip end if
                    headless if "--screen shows the viewer, --query and the formats print" wrong end
                    ap csv if DbqForm.csv elif json if DbqForm.json else DbqForm.table end print-asked ret
                end
            end
            app-new let app:App in
                defer app app-free end
                try
                    app ap 0 ap_pos open-file
                    n 2 == if
                        app.f@ ap 1 ap_pos dbv_set let s:DbvSet in s dbv_plan s dbv_start app s page-new end
                    end
                catch let err in
                    err err_msg wrong
                end end
                ap "screen" ap_get let size:str headless in
                    headless if
                        size screen-size let rows cols in
                            rows 0 == if "--screen takes ROWSxCOLS" wrong end
                            app rows cols ap "keys" "" ap_get_or run-headless
                        end
                    else
                        ap "no-history" ap_flag? not if app past-read end
                        app run-tui not if "this is no terminal (--table prints, --screen 24x80 draws without one)" wrong end
                    end
                end
            end
        end
        0
    end
end

#main [*] -> [* | code:int]
word main
    options let ap in
        defer ap ap_free end
        ap ap_parse match
            [AP_HELP] => 0
            [AP_ERROR] => 2
            [_] => ap start
        end
    end
end
