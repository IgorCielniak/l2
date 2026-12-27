# tui_table - a table for tui.sl's programs: columns with titles, sorted and
# filtered, with a selection, scrolled both ways
#
#   import libs/tui_table.sl                  # (it imports tui.sl)
#
# The rows stay with the program: the table asks for the text of a cell when
# it draws the cell, so 100,000 rows cost nothing until they are shown.  Rows
# and columns are numbers from 0.
#
#   q( let row col in                         # appends the cell's text
#        row app @ App.item let item:Item in
#          col match
#            [0] => item.name@ item.name_len@ strbuf_append
#            [1] => item.size@ strbuf_append_int
#          end
#        end
#      end ) tui_table_new let t:TuiTable in
#     t "NAME" 10 TUI_COL_REST tui_table_column
#     t "SIZE" 8 TUI_COL_NUMBER tui_table_column
#     t 1 -1 tui_table_sort                   # by the size, the greatest first
#     t 250 tui_table_set_count               # and again when the rows changed
#     ... t scr 1 0 20 80 tui_table_draw
#     ... t key tui_table_key ...
#     t tui_table_row                         # the row selected, or -1
#
# A column's width is its number of columns, or with TUI_COL_FIT that and
# more when a cell shown needs it, or with TUI_COL_REST that and what the
# other columns leave.  When they do not all fit, Left and Right scroll by
# a column (the first t.fixed@ columns stay).
#
# These fields are set by the program when it needs them (`q( ... )
# t.keys!`); the quotations stay the program's:
#
#   t.values   [*, row | col] -> [* | n]   what a TUI_COL_NUMBER column is
#              sorted by; without it, the number its text begins with
#   t.keys     [* | row] -> [* | key]   a number that is the row's own (a
#              process's, a record's): the selection stays on it when the
#              rows change.  Without it, it stays on the row's number
#   t.where    [* | row] -> [* | flag]  0: the row is left out
#   t.style    [*, row, col | attr] -> [* | attr]   how a cell looks
#   t.title_attr, t.sel_attr, t.gap (the spaces between columns)
#
# and these when the rows come from a file or a server, a part at a time:
#
#   t.more     [* | n] -> [*, count | more]   asked to know at least n rows
#              before they are shown (once for each draw); it leaves how many
#              it knows now, and 0 when there are no more.  End asks for
#              TUI_ALL_ROWS; it may read fewer and leave 1
#   t.sorter   [*, col | dir] -> [*]   the rows are in the program's order:
#              called when the user sorts by another column
#   t.find     [* | key] -> [* | row]   the row of that key, or -1: asked
#              for in place of a look at each row's key

import stdlib.sl
import str.sl
import strbuf.sl
import dyn_arr.sl
import blk.sl
import quot.sl
import ./tui.sl

const TUI_COL_NUMBER 1          # its cells are numbers: sorted as such, at the right
const TUI_COL_RIGHT 2           # at the right
const TUI_COL_CENTER 4          # in the middle
const TUI_COL_FIT 8             # as wide as the cells shown need
const TUI_COL_REST 16           # takes the width that is left (several share it)
const TUI_COL_DOWN 32           # a click sorts the greatest first
const TUI_COL_NO_FILTER 64      # the filter does not look into it
const TUI_COL_HIDDEN 128        # not shown (tui_table_show)

const TUI_ALL_ROWS 0x3fffffffffffffff

struct TuiCol
    field title ptr
    field title_len i64
    field room i64              # the width asked for
    field flags i64
    field widest i64            # of the cells shown so far (TUI_COL_FIT)
    field x i64                 # where it was drawn last, from the table's left edge
    field w i64                 # and how wide; 0: it was not
end

struct TuiTable
    field cells Quot*           # [*, sb:ptr, row:int | col:int] -> [* | sb:ptr]
    field values Quot*          # [*, row:int | col:int] -> [* | n:int]
    field keys Quot*            # [* | row:int] -> [* | key]
    field where Quot*           # [* | row:int] -> [* | flag]
    field style Quot*           # [*, row:int, col:int | attr:int] -> [* | attr:int]
    field more Quot*            # [* | n:int] -> [*, count:int | more:flag]
    field sorter Quot*          # [*, col:int | dir:int] -> [*]
    field find Quot*            # [* | key] -> [* | row:int]
    field title_attr i64
    field sel_attr i64
    field gap i64
    field fixed i64             # the columns that do not scroll
    field sort_col i64          # -1: none
    field sort_dir i64          # 1, or -1: the greatest first
    field cols ptr              # a da of TuiCols
    field sb ptr                # a cell's text
    field filter ptr            # a strbuf
    field count i64             # the rows there are
    field pending i64           # t.more may know more
    field order ptr             # a da of the rows to show, or 0: all as they come
    field sel i64               # the selection: a place among the rows shown,
    field sel_key i64           # and its row's key (when has_key)
    field has_key i64
    field top i64
    field left i64              # the first column shown after the fixed ones
    field over i64              # whether there are more to the right
    field row i64               # where it was drawn last (the first row,
    field titled i64            # with the titles above it or not)
    field col i64
    field height i64            # (without the titles)
    field width i64
end

#tui_table_new [* | cells:Quot] -> [* | t:TuiTable]
# A table of no columns and no rows; cells [*, sb:ptr, row:int | col:int] -> [* | sb:ptr]
# appends the text of a cell.  Free it with tui_table_free.
word tui_table_new
    TuiTable.size alloc as TuiTable let cells:Quot t:TuiTable in
        cells t.cells!
        8 da_new t.cols!  64 strbuf_new t.sb!  16 strbuf_new t.filter!
        TUI_BOLD t.title_attr!  TUI_REVERSE t.sel_attr!
        1 t.gap!  -1 t.sort_col!  1 t.sort_dir!  1 t.height!
        t
    end
end

#__tui_table_col [*, t:TuiTable | i] -> [* | c:TuiCol]
word __tui_table_col swap TuiTable.cols@ swap da_get as TuiCol end

#tui_table_free [* | t:TuiTable] -> [*]
# Frees the table (not the quotations it was given).
word tui_table_free
    let t:TuiTable in
        t.cols@ da_len for i in
            t i __tui_table_col let c:TuiCol in c.title@ c.title_len@ str_free c TuiCol.size free end
        end
        t.cols@ da_free  t.sb@ strbuf_free  t.filter@ strbuf_free
        t.order@ if t.order@ da_free end
        t TuiTable.size free
    end
end

#tui_table_column [*, t:TuiTable, title:str, width | flags] -> [*]
# Adds a column: its title, its width and TUI_COL_ flags (or-ed together).
word tui_table_column
    TuiCol.size alloc as TuiCol let t:TuiTable title:str width flags c:TuiCol in
        title str_copy c.title_len! c.title!
        width 1 max c.room!  flags c.flags!
        t.cols@ c da_push t.cols!
    end
end

#tui_table_title [*, t:TuiTable, col | title:str] -> [*]
# Gives the column another title.
word tui_table_title
    let t:TuiTable col title:str in
        t col __tui_table_col let c:TuiCol in
            c.title@ c.title_len@ title str_copy c.title_len! c.title! str_free
        end
    end
end

#tui_table_show [*, t:TuiTable, col | flag] -> [*]
# Shows the column, or with 0 hides it.
word tui_table_show
    let t:TuiTable col flag in
        t col __tui_table_col let c:TuiCol in
            c.flags@ TUI_COL_HIDDEN bnot band flag not if TUI_COL_HIDDEN bor end c.flags!
        end
    end
end

#tui_table_count [* | t:TuiTable] -> [* | n]
# How many rows it has after the filter.
word tui_table_count
    let t:TuiTable in t.order@ if t.order@ da_len else t.count@ end end
end

#tui_table_row_at [*, t:TuiTable | i] -> [* | row]
# The row at place i of those it has, as they are sorted; -1 when there is
# none.
word tui_table_row_at
    let t:TuiTable i in
        i 0 < i t tui_table_count >= or if -1 ret end
        t.order@ if t.order@ i da_get else i end
    end
end

#tui_table_sel [* | t:TuiTable] -> [* | i]
# The place of the selection among the rows it has (0 when there are none).
word tui_table_sel TuiTable.sel@ end

#tui_table_row [* | t:TuiTable] -> [* | row]
# The row selected, or -1.
word tui_table_row dup TuiTable.sel@ tui_table_row_at end

#__tui_table_key_of [*, t:TuiTable | row] -> [* | key]
word __tui_table_key_of
    let t:TuiTable row in t.keys@ if row t.keys@ qcall else row end end
end

#tui_table_select_at [*, t:TuiTable | i] -> [*]
# Selects the row at place i (kept among those there are).
word tui_table_select_at
    let t:TuiTable i in
        i t tui_table_count 1 - min 0 max t.sel!
        t tui_table_row let row in
            row 0 >= t.has_key!
            t.has_key@ if t row __tui_table_key_of t.sel_key! end
        end
    end
end

#__tui_table_place [*, t:TuiTable | row] -> [* | i]
# The place of the row among those shown, or -1.
word __tui_table_place
    let t:TuiTable row in
        t.order@ if t.order@ row da_find ret end
        row t.count@ < if row else -1 end
    end
end

#tui_table_select [*, t:TuiTable | row] -> [* | flag]
# Selects the row: 0 when it is not among those shown.
word tui_table_select
    let t:TuiTable row in
        row 0 < if 0 ret end
        t row __tui_table_place let i in
            i 0 < if 0 ret end
            t i tui_table_select_at 1
        end
    end
end

#__tui_table_find [* | t:TuiTable] -> [*]
# Puts the selection on the row with its key again; one that is gone leaves
# it where it is.
word __tui_table_find
    let t:TuiTable in
        t.has_key@ if
            t.keys@ not if t t.sel_key@ tui_table_select if ret end
            elif t.find@ if t t.sel_key@ t.find@ qcall tui_table_select if ret end
            else
                # (most often it is where it was)
                t tui_table_row let row in
                    row 0 >= if t row __tui_table_key_of t.sel_key@ == if ret end end
                end
                t tui_table_count for i in
                    t t i tui_table_row_at __tui_table_key_of t.sel_key@ == if i t.sel! ret end
                end
            end
        end
        t t.sel@ tui_table_select_at
    end
end

#__tui_table_text [*, t:TuiTable, row | col] -> [* | s:str]
# The cell's text (valid until the next one).
word __tui_table_text
    let t:TuiTable row col in
        t.sb@ strbuf_reset row col t.cells@ qcall t.sb!
        t.sb@ strbuf_str
    end
end

#__tui_table_fits? [*, t:TuiTable | row] -> [* | flag]
# Whether the row is shown: t.where says so, and each word of the filter is
# in one of its cells.
word __tui_table_fits?
    let t:TuiTable row in
        t.where@ if row t.where@ qcall not if 0 ret end end
        t.filter@ strbuf_len 0 == if 1 ret end
        t.sb@ strbuf_reset
        t.cols@ da_len for col in
            t col __tui_table_col TuiCol.flags@ TUI_COL_NO_FILTER band not if
                row col t.cells@ qcall '\n' strbuf_append_char
            end
        end
        t.sb!
        t.filter@ strbuf_str let words:str in
            while words.len do
                words ' ' str_cut drop let word_:str rest:str in
                    t.sb@ strbuf_str word_ tui_has_ci? not if 0 ret end
                    rest words!
                end
            end
        end
        1
    end
end

#__tui_number [* | s:str] -> [*, sign, whole:str | part:str]
# The decimal number the text begins with: -1, 0 or 1 for its sign (0 for a
# zero), its digits without zeros in front, and those after the point.  The
# sign is -2 when there is none.
word __tui_number
    ltrim let s:str in
        s "-" starts_with? let minus in
            minus if s.ptr 1 + s.len 1 - s! end
            0 0 let digits from in
                while digits s.len < if s.ptr digits + u8@ '0' - 10 u< else 0 end do
                    s.ptr digits + u8@ '0' == from digits == and if from 1 + from! end
                    digits 1 + digits!
                end
                digits 1 + let at in
                    digits s.len < if s.ptr digits + u8@ '.' == else 0 end if
                        while at s.len < if s.ptr at + u8@ '0' - 10 u< else 0 end do at 1 + at! end
                    end
                    at digits 1 + - let after in
                        digits after or 0 == if -2 "" "" ret end
                        # (zeros at the end say nothing)
                        while after if s.ptr digits + after + u8@ '0' == else 0 end do after 1 - after! end
                        digits from - after or 0 == if 0
                        elif minus if -1
                        else 1 end
                        s.ptr from + digits from -
                        s.ptr digits + 1 + after
                    end
                end
            end
        end
    end
end

#__tui_number_cmp [*, a:str | b:str] -> [* | order]
# Compares the numbers the texts begin with, exactly, however long they
# are; a text without one is before them all.
word __tui_number_cmp
    let a:str b:str in
        a __tui_number b __tui_number
        let sa wa:str pa:str sb wb:str pb:str in
            sa sb != if sa sb - ret end
            sa -2 == if a b strcasecmp ret end
            wa.len wb.len != if wa.len wb.len -
            else
                wa wb strcmp dup 0 == if drop pa pb strcmp end
            end
            sa *
        end
    end
end

#__tui_table_sort_values [*, t:TuiTable | col] -> [*]
# Sorts the rows shown by the column's numbers of t.values.
word __tui_table_sort_values
    let t:TuiTable col in
        t.count@ cells blk_alloc t.sort_dir@ let vals dir in
            t.order@ da_len for i in
                t.order@ i da_get let row in vals row row col t.values@ qcall cell! end
            end
            q( vals dir |
                vals @ swap cell@ swap vals @ swap cell@ let b a in a b > a b < - dir @ * end
            ) let cmp in
                t.order@ cmp da_sort_by t.order!
                cmp qfree
            end
            vals t.count@ cells blk_free
        end
    end
end

#__tui_table_sort_texts [*, t:TuiTable, col | number] -> [*]
# Sorts the rows shown by the column's texts, as numbers or not.
word __tui_table_sort_texts
    let t:TuiTable col number in
        t.count@ 16 * blk_alloc t.sort_dir@ 4096 strbuf_new let places dir texts in
            t.order@ da_len for i in
                t.order@ i da_get let row in
                    texts strbuf_len let from in
                        texts row col t.cells@ qcall texts!
                        places row 16 * + let p in p from ! p 8 + texts strbuf_len from - ! end
                    end
                end
            end
            texts strbuf_data let data in
                q( places dir number data |
                    16 * places @ + swap 16 * places @ + let b a in
                        a @ data @ + a 8 + @  b @ data @ + b 8 + @
                        number @ if __tui_number_cmp else strcasecmp end dir @ *
                    end
                ) let cmp in
                    t.order@ cmp da_sort_by t.order!
                    cmp qfree
                end
            end
            texts strbuf_free
            places t.count@ 16 * blk_free
        end
    end
end

#__tui_table_sorts? [* | t:TuiTable] -> [* | flag]
# Whether the table sorts the rows itself.
word __tui_table_sorts?
    let t:TuiTable in t.sort_col@ 0 >= t.sorter@ not and end
end

#__tui_table_take [*, t:TuiTable, from | to] -> [*]
# Adds those of the rows that are shown to t.order.
word __tui_table_take
    let t:TuiTable from to in
        from to range row in
            t row __tui_table_fits? if t.order@ row da_push t.order! end
        end
    end
end

#tui_table_refresh [* | t:TuiTable] -> [*]
# Filters and sorts again, the selection staying on its row: after the
# program changed what its rows hold, or what t.where leaves out.
word tui_table_refresh
    let t:TuiTable in
        t.filter@ strbuf_len t.where@ or t __tui_table_sorts? or if
            t.order@ if t.order@ da_clear else t.count@ 16 max da_new end t.order!
            t 0 t.count@ __tui_table_take
            t __tui_table_sorts? if
                t.sort_col@ let col in
                    t col __tui_table_col TuiCol.flags@ TUI_COL_NUMBER band let number in
                        number t.values@ and if t col __tui_table_sort_values
                        else t col number __tui_table_sort_texts end
                    end
                end
            end
        else
            t.order@ if t.order@ da_free 0 t.order! end
        end
        t __tui_table_find
        t.top@ t.sel@ min t.top!
    end
end

#tui_table_set_count [*, t:TuiTable | n] -> [*]
# The program has n rows now, others than before or with other values: they
# are filtered and sorted again, and the selection stays on its row (see
# t.keys).
word tui_table_set_count
    let t:TuiTable n in
        n 0 max t.count!
        t.more@ 0 != t.pending!
        t tui_table_refresh
    end
end

#tui_table_loading? [* | t:TuiTable] -> [* | flag]
# Whether t.more may know more rows than there are.
word tui_table_loading? TuiTable.pending@ end

#__tui_table_fetch [*, t:TuiTable | places] -> [*]
# Asks t.more once when fewer places are filled than that.
word __tui_table_fetch
    let t:TuiTable places in
        t.pending@ not t tui_table_count places >= or if ret end
        t.count@ places t tui_table_count - + t.more@ qcall let count more in
            t.count@ let old in
                more t.pending!
                count old <= if ret end
                count t.count!
                t __tui_table_sorts? if t tui_table_refresh ret end
                t.order@ if t old count __tui_table_take end
                t.has_key@ not if t t.sel@ tui_table_select_at end
            end
        end
    end
end

#tui_table_filter [*, t:TuiTable | text:str] -> [*]
# Leaves only the rows that have each word of the text in some cell (the
# case of ASCII letters does not matter); "" shows all.
word tui_table_filter
    let t:TuiTable text:str in
        t.filter@ strbuf_reset text strbuf_append t.filter!
        t tui_table_refresh
    end
end

#tui_table_sort [*, t:TuiTable, col | dir] -> [*]
# Sorts by the column, the least first (dir 1) or the greatest (-1); equal
# rows stay as the program has them.  A col of -1: as the program has them
# all.
word tui_table_sort
    let t:TuiTable col dir in
        col t.cols@ da_len >= if ret end
        col -1 max t.sort_col!
        dir 0 < if -1 else 1 end t.sort_dir!
        t.sorter@ if t.sort_col@ t.sort_dir@ t.sorter@ qcall end
        t tui_table_refresh
    end
end

#tui_table_sort_turn [*, t:TuiTable | col] -> [*]
# Sorts by the column as a click on its title does: the other way round
# when it is sorted by it already.
word tui_table_sort_turn
    let t:TuiTable col in
        col 0 < if ret end
        t col
        col t.sort_col@ == if t.sort_dir@ neg
        elif t col __tui_table_col TuiCol.flags@ TUI_COL_DOWN band if -1
        else 1 end
        tui_table_sort
    end
end

#tui_table_sort_step [*, t:TuiTable | by] -> [*]
# Sorts by the next column that is shown (by 1), or the one before (-1).
word tui_table_sort_step
    let t:TuiTable by in
        t.sort_col@ let col in
            t.cols@ da_len for
                col by + col!
                col 0 < if t.cols@ da_len 1 - col! end
                col t.cols@ da_len >= if 0 col! end
                t col __tui_table_col TuiCol.flags@ TUI_COL_HIDDEN band not if
                    -1 t.sort_col!  t col tui_table_sort_turn ret
                end
            end
        end
    end
end

#__tui_table_measure [*, t:TuiTable | rows] -> [*]
# Widens the TUI_COL_FIT columns to the cells of the rows shown.
word __tui_table_measure
    let t:TuiTable rows in
        t.cols@ da_len for i in
            t i __tui_table_col let c:TuiCol in
                c.flags@ TUI_COL_FIT TUI_COL_HIDDEN bor band TUI_COL_FIT == if
                    c.widest@ c.title@ c.title_len@ tui_width 1 + max
                    rows for y in
                        t t.top@ y + tui_table_row_at let row in
                            row 0 >= if t row i __tui_table_text tui_width max end
                        end
                    end
                    c.widest!
                end
            end
        end
    end
end

#__tui_table_col_width [*, c:TuiCol | most] -> [* | w]
# The least width of the column, 0 when it is hidden.
word __tui_table_col_width
    let c:TuiCol most in
        c.flags@ TUI_COL_HIDDEN band if 0 ret end
        c.room@ c.flags@ TUI_COL_FIT band if c.widest@ max end most min
    end
end

#__tui_table_layout [*, t:TuiTable | w] -> [*]
# Gives each column its place and width for a table w columns wide.
word __tui_table_layout
    let t:TuiTable w in
        t.cols@ da_len t.gap@ neg 0 let n need rests in
            n for i in
                t i __tui_table_col let c:TuiCol in
                    c w __tui_table_col_width c.w!
                    c.w@ if
                        need c.w@ + t.gap@ + need!
                        c.flags@ TUI_COL_REST band if rests 1 + rests! end
                    end
                end
            end
            need w <= if
                t.fixed@ t.left!
                w need - let spare in
                    n for i in
                        t i __tui_table_col let c:TuiCol in
                            c.w@ c.flags@ TUI_COL_REST band and if
                                spare rests / let part in
                                    c.w@ part + c.w!  spare part - spare!  rests 1 - rests!
                                end
                            end
                        end
                    end
                end
            else
                # (not further than the last column needs)
                n w let last room in
                    t.fixed@ n min for i in room t i __tui_table_col TuiCol.w@ - t.gap@ - room! end
                    while last t.fixed@ > if t last 1 - __tui_table_col TuiCol.w@ dup room <= swap last n == and or else 0 end do
                        last 1 - last!
                        t last __tui_table_col TuiCol.w@ let cw in cw if room cw - t.gap@ - room! end end
                    end
                    t.left@ last min t.fixed@ max t.left!
                end
            end
            0 0 let x over in
                n for i in
                    t i __tui_table_col let c:TuiCol in
                        x c.x!
                        i t.fixed@ >= i t.left@ < and if 0 c.w! end
                        c.w@ if
                            x c.w@ + w > if 1 over! end
                            c.w@ w x - 0 max min c.w!
                            x c.w@ + t.gap@ + x!
                        end
                    end
                end
                over t.over!
            end
        end
    end
end

#__tui_table_scroll [*, t:TuiTable | by] -> [* | result]
# Shows the columns further right (by 1) or left (-1): 0 when there are none.
word __tui_table_scroll
    let t:TuiTable by in
        by 0 > if t.over@ else t.left@ t.fixed@ > end not if 0 ret end
        t.left@ by + let at in
            while at t.fixed@ > at t.cols@ da_len < and
                if t at __tui_table_col TuiCol.flags@ TUI_COL_HIDDEN band else 0 end do at by + at! end
            at t.left!
        end
        t t.width@ __tui_table_layout
        1
    end
end

#__tui_table_click [* | t:TuiTable] -> [* | result]
word __tui_table_click
    let t:TuiTable in
        tui_mouse_row t.row@ - tui_mouse_col t.col@ - let y x in
            x 0 < x t.width@ >= or y t.height@ >= or if 0 ret end
            y -1 == t.titled@ and if
                t.cols@ da_len for i in
                    t i __tui_table_col let c:TuiCol in
                        c.w@ x c.x@ >= and x c.x@ c.w@ + < and if t i tui_table_sort_turn 1 ret end
                    end
                end
                0 ret
            end
            t.top@ y + let i in
                y 0 < i t tui_table_count >= or if 0 ret end
                i t.sel@ == if 2 ret end
                t i tui_table_select_at 1
            end
        end
    end
end

#tui_table_key [*, t:TuiTable | key] -> [* | result]
# Moves the selection (Up, Down, PgUp, PgDn, Home, End, the wheel, a click
# on a row), scrolls the columns (Left, Right, Shift and the wheel) and
# sorts (a click on a title): 1 then, 2 for Enter and for a click on the
# row already selected (open it), 0 for another key.
word tui_table_key
    let t:TuiTable key in
        t.sel@ let sel in
            key match
                [TUI_KEY_UP] => sel 1 -
                [TUI_KEY_DOWN] => sel 1 +
                [TUI_KEY_PGUP] => sel t.height@ -
                [TUI_KEY_PGDN] => sel t.height@ +
                [TUI_KEY_HOME] => 0
                [TUI_KEY_END] => t TUI_ALL_ROWS __tui_table_fetch TUI_ALL_ROWS
                [TUI_KEY_WHEEL_UP] => sel 3 -
                [TUI_KEY_WHEEL_DOWN] => sel 3 +
                [TUI_KEY_LEFT] => t -1 __tui_table_scroll ret
                [TUI_KEY_RIGHT] => t 1 __tui_table_scroll ret
                [TUI_KEY_CLICK] => t __tui_table_click ret
                [TUI_KEY_ENTER] => t tui_table_count if 2 else 0 end ret
                [_] =>
                    key TUI_KEY_WHEEL_UP TUI_MOD_SHIFT bor == if t -1 __tui_table_scroll ret end
                    key TUI_KEY_WHEEL_DOWN TUI_MOD_SHIFT bor == if t 1 __tui_table_scroll ret end
                    0 ret
            end
            t swap tui_table_select_at
            1
        end
    end
end

#__tui_table_put [*, t:TuiTable, scr, r, i, s:str | attr] -> [*]
# Draws a text in column i of the table, on the screen's row r.
word __tui_table_put
    let t:TuiTable scr r i s:str attr in
        t i __tui_table_col let c:TuiCol in
            # (of a very long text no more than can be seen)
            s.len c.w@ 1 + 32 * min s.len!
            c.flags@ let flags in
                flags TUI_COL_NUMBER TUI_COL_RIGHT bor TUI_COL_CENTER bor band if
                    c.w@ s tui_width - 0 max flags TUI_COL_CENTER band if 2 / end
                else 0 end let pad in
                    scr r t.col@ c.x@ + pad + s attr c.w@ pad - tui_put_pad
                end
            end
        end
    end
end

#__tui_table_titles [*, t:TuiTable, scr | r] -> [*]
word __tui_table_titles
    let t:TuiTable scr r in
        scr r t.col@ 1 t.width@ ' ' t.title_attr@ tui_fill
        t.cols@ da_len for i in
            t i __tui_table_col let c:TuiCol in
                c.w@ if
                    t.sb@ strbuf_reset
                    i t.sort_col@ == if
                        c.title@ c.title_len@ c.w@ 1 - tui_fit strbuf_append
                        t.sort_dir@ 0 > if "▲" else "▼" end strbuf_append
                    else c.title@ c.title_len@ strbuf_append end
                    t.sb!
                    t scr r i t.sb@ strbuf_str t.title_attr@ __tui_table_put
                end
            end
        end
        t.left@ t.fixed@ > if
            scr r t.fixed@ 0 > if t t.fixed@ 1 - __tui_table_col let c:TuiCol in c.x@ c.w@ + end else 0 end
            t.col@ + '‹' t.title_attr@ tui_set
        end
        t.over@ if scr r t.col@ t.width@ + 1 - '›' t.title_attr@ tui_set end
    end
end

#__tui_table_draw_row [*, t:TuiTable, scr, r, row | selected] -> [*]
word __tui_table_draw_row
    let t:TuiTable scr r row selected in
        selected if t.sel_attr@ else 0 end let base in
            scr r t.col@ 1 t.width@ ' ' base tui_fill
            t.cols@ da_len for i in
                t i __tui_table_col TuiCol.w@ if
                    base t.style@ if let attr in row i attr t.style@ qcall end end let attr in
                        t scr r i t row i __tui_table_text attr __tui_table_put
                    end
                end
            end
        end
    end
end

#tui_table_draw [*, t:TuiTable, scr, row, col, height | width] -> [*]
# Draws the table in the rectangle: the titles, the rows with the selection
# in view, and a scroll bar in the last column when not every row fits.
word tui_table_draw
    let t:TuiTable scr r c h w in
        h 1 < w 1 < or if ret end
        h 1 > let titles in
            titles t.titled!  r titles + t.row!  c t.col!
            h titles - let rows in
                rows t.height!
                t t.sel@ t.top@ rows 2 * + max rows + __tui_table_fetch
                t tui_table_count let n in
                    t.sel@ n 1 - min 0 max t.sel!
                    t.sel@ t.top@ min t.sel@ rows - 1 + max n rows - min 0 max t.top!
                    n rows > let bar in
                        w bar - t.width!
                        t rows __tui_table_measure
                        t t.width@ __tui_table_layout
                        titles if t scr r __tui_table_titles bar if scr r c w + 1 - ' ' t.title_attr@ tui_set end end
                        rows for i in
                            t t.top@ i + tui_table_row_at let row in
                                row 0 < if scr t.row@ i + c 1 w ' ' 0 tui_fill
                                else t scr t.row@ i + row t.top@ i + t.sel@ == __tui_table_draw_row end
                            end
                        end
                        bar if scr t.row@ c w + 1 - rows t.top@ n rows tui_scrollbar end
                    end
                end
            end
        end
    end
end
