# tui/table - a table for tui.sl's programs: columns with titles, sorted and
# filtered, with a selection, scrolled both ways
#
#   import tui/table.sl                  # (it imports tui.sl)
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
#   t.values   [*, row:int | col:int] -> [* | n:int]   what a TUI_COL_NUMBER column is
#              sorted by; without it, the number its text begins with
#   t.keys     [* | row:int] -> [* | key:any]   a number that is the row's own (a
#              process's, a record's): the selection stays on it when the
#              rows change.  Without it, it stays on the row's number
#   t.where    [* | row:int] -> [* | bool]  0: the row is left out
#   t.style    [*, row:int, col:int | attr:a] -> [* | attr:a]   how a cell looks
#   t.title_attr, t.sel_attr, t.gap (the spaces between columns)
#
# and these when the rows come from a file or a server, a part at a time:
#
#   t.more     [* | n:int] -> [*, count:int | more:any]   asked to know at least n rows
#              before they are shown (once for each draw); it leaves how many
#              it knows now, and 0 when there are no more.  End asks for
#              TUI_ALL_ROWS; it may read fewer and leave 1
#   t.sorter   [*, col:int | dir:any] -> [*]   the rows are in the program's order:
#              called when the user sorts by another column
#   t.find     [* | key:any] -> [* | row:int]   the row of that key, or -1: asked
#              for in place of a look at each row's key

import ../stdlib.sl
import ../str.sl
import ../strbuf.sl
import ../dyn_arr.sl
import ../blk.sl
import ../lang/quot.sl
import ./tui.sl
import ../lang/short_circuit.sl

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
    field cells (sb:ptr row:int col:int -> sb:ptr)
    field values (row:int col:int -> n:int)
    field keys (row:int -> key:any)
    field where (row:int -> bool)
    field style (row:int col:int attr:int -> attr:int)
    field more (n:int -> count:int more:bool)
    field sorter (col:int dir:int -> )
    field find (key:any -> row:int)
    field title_attr i64
    field sel_attr i64
    field gap i64
    field fixed i64             # the columns that do not scroll
    field sort_col i64          # -1: none
    field sort_dir i64          # 1, or -1: the greatest first
    field cols List(TuiCol)     # a da of TuiCols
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

# A table of no columns and no rows; cells
# appends the text of a cell.  Free it with tui_table_free.
[* | cells:(sb:ptr row:int col:int -> sb:ptr)] -> [* | own t:TuiTable]
word tui_table_new
    TuiTable.size alloc as TuiTable let cells:Quot t:TuiTable in
        cells t.cells!
        8 da_new t.cols!  64 strbuf_new t.sb!  16 strbuf_new t.filter!
        TUI_BOLD t.title_attr!  TUI_REVERSE t.sel_attr!
        1 t.gap!  -1 t.sort_col!  1 t.sort_dir!  1 t.height!
        t
    end
end

[*, t:TuiTable | i:int] -> [* | c:TuiCol]
word __tui_table_col swap TuiTable.cols@ swap da_get end

# Frees the table (not the quotations it was given).
[* | own t:TuiTable] -> [*]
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

# Adds a column: its title, its width and TUI_COL_ flags (or-ed together).
[*, t:TuiTable, title:str, width:int | flags:int] -> [*]
word tui_table_column
    TuiCol.size alloc as TuiCol let t:TuiTable title:str width flags c:TuiCol in
        title str_copy c.title_len! c.title!
        width 1 max c.room!  flags c.flags!
        t.cols@ c da_push t.cols!
    end
end

# Gives the column another title.
[*, t:TuiTable, col:int | title:str] -> [*]
word tui_table_title
    let t:TuiTable col title:str in
        t col __tui_table_col let c:TuiCol in
            c.title@ c.title_len@ title str_copy c.title_len! c.title! str_free
        end
    end
end

# Shows the column, or with 0 hides it.
[*, t:TuiTable, col:int | bool] -> [*]
word tui_table_show
    let t:TuiTable col flag in
        t col __tui_table_col let c:TuiCol in
            c.flags@ TUI_COL_HIDDEN bnot band flag not if TUI_COL_HIDDEN bor end c.flags!
        end
    end
end

# How many rows it has after the filter.
[* | t:TuiTable] -> [* | n:int]
word tui_table_count
    let t:TuiTable in t.order@ if t.order@ da_len else t.count@ end end
end

# The row at place i of those it has, as they are sorted; -1 when there is
# none.
[*, t:TuiTable | i:int] -> [* | row:int]
word tui_table_row_at
    let t:TuiTable i in
        i 0 < i t tui_table_count >= or if -1 ret end
        t.order@ if t.order@ i da_get else i end
    end
end

# The place of the selection among the rows it has (0 when there are none).
[* | t:TuiTable] -> [* | i:int]
word tui_table_sel TuiTable.sel@ end

# The row selected, or -1.
[* | t:TuiTable] -> [* | row:int]
word tui_table_row dup TuiTable.sel@ tui_table_row_at end

[*, t:TuiTable | row:int] -> [* | key:any]
word __tui_table_key_of
    let t:TuiTable row in t.keys@ if row t.keys@ qcall else row end end
end

# Selects the row at place i (kept among those there are).
[*, t:TuiTable | i:int] -> [*]
word tui_table_select_at
    let t:TuiTable i in
        i t tui_table_count 1 - min 0 max t.sel!
        t tui_table_row let row in
            row 0 >= t.has_key!
            t.has_key@ if t row __tui_table_key_of t.sel_key! end
        end
    end
end

# The place of the row among those shown, or -1.
[*, t:TuiTable | row:int] -> [* | i:int]
word __tui_table_place
    let t:TuiTable row in
        t.order@ if t.order@ row da_find ret end
        row t.count@ < if row else -1 end
    end
end

# Selects the row: 0 when it is not among those shown.
[*, t:TuiTable | row:int] -> [* | bool]
word tui_table_select
    let t:TuiTable row in
        row 0 < if 0 ret end
        t row __tui_table_place let i in
            i 0 < if 0 ret end
            t i tui_table_select_at 1
        end
    end
end

# Puts the selection on the row with its key again; one that is gone leaves
# it where it is.
[* | t:TuiTable] -> [*]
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

# The cell's text (valid until the next one).
[*, t:TuiTable, row:int | col:int] -> [* | s:str]
word __tui_table_text
    let t:TuiTable row col in
        t.sb@ strbuf_reset row col t.cells@ qcall t.sb!
        t.sb@ strbuf_str
    end
end

# Whether the row is shown: t.where says so, and each word of the filter is
# in one of its cells.
[*, t:TuiTable | row:int] -> [* | bool]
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

# The decimal number the text begins with: -1, 0 or 1 for its sign (0 for a
# zero), its digits without zeros in front, and those after the point.  The
# sign is -2 when there is none.
[* | s:str] -> [*, sign:int, whole:str | part:str]
word __tui_number
    ltrim let s:str in
        s "-" starts_with? let minus in
            minus if s.ptr 1 + s.len 1 - s! end
            0 0 let digits from in
                while digits s.len < and-if s.ptr digits + u8@ '0' - 10 u< end do
                    s.ptr digits + u8@ '0' == from digits == and if 1 from+! end
                    1 digits+!
                end
                digits 1 + let at in
                    digits s.len < and-if s.ptr digits + u8@ '.' == end if
                        while at s.len < and-if s.ptr at + u8@ '0' - 10 u< end do 1 at+! end
                    end
                    at digits 1 + - let after in
                        digits after or 0 == if -2 "" "" ret end
                        # (zeros at the end say nothing)
                        while after and-if s.ptr digits + after + u8@ '0' == end do -1 after+! end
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

# Compares the numbers the texts begin with, exactly, however long they
# are; a text without one is before them all.
[*, a:str | b:str] -> [* | order:int]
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

# So many rows or fewer are sorted in place.
const __TUI_TABLE_FEW 48

# The n pairs of cells at pairs as __tui_table_by_key orders them, in place.
[*, pairs:ptr | n:int] -> [*]
word __tui_table_few_by_key
    let p n in
        1 n range i in
            p i 16 * + dup @ over 8 + @ let at key row in
                while at p > and-if key at 16 - @ u< end do
                    at at 16 - @ ! at 8 + at 8 - @ ! -16 at+!
                end
                at key ! at 8 + row !
            end
        end
    end
end

# The n pairs of cells (a key and a row) at pairs in the order of their keys, those of
# one key as they were, a byte of the keys at a time: where they are then, pairs or
# the room as large.
[*, pairs:ptr, room:ptr | n:int] -> [* | pairs:ptr]
word __tui_table_by_key
    let p room n in
        n __TUI_TABLE_FEW <= if p n __tui_table_few_by_key p ret end
        16384 blk_alloc dup 16384 memzero let counts in
            n for i in
                p i 16 * + @ let key in
                    8 for b in counts b 8 shl key b 8 * shr 255 band + cells + 1 +! end
                end
            end
            n if
                8 for b in
                    counts b 2048 * + let count in
                        # (nothing to do when they all have the same)
                        count p @ b 8 * shr 255 band cells + @ n != if
                            0 256 for i in count i cells + dup @ let c at had in at c ! c had + end end drop
                            n for i in
                                p i 16 * + dup @ swap 8 + @ let key row in
                                    count key b 8 * shr 255 band cells + let at in
                                        room at @ 16 * + dup key ! 8 + row !
                                        at 1 +!
                                    end
                                end
                            end
                            p room p! room!
                        end
                    end
                end
            end
            counts 16384 blk_free
        end
        p
    end
end

# Sorts the rows at rows (n of them) by the keys keyed gives, as numbers without a sign.
# same (or 0) orders those whose keys are the same.
[*, rows:ptr, n:int, keyed:(row:int -> key:int) | same:(a:int b:int -> order:int)] -> [*]
word __tui_table_sort_keys
    let rows n keyed:Quot same:Quot in
        n 32 * blk_alloc let pairs in
            n for i in
                rows i cells + @ let row in pairs i 16 * + dup row keyed qcall ! 8 + row ! end
            end
            pairs dup n 16 * + n __tui_table_by_key let p in
                n for i in rows i cells + p i 16 * + 8 + @ ! end
                same if
                    0 let i in
                        while i n < do
                            i 1 + let to in
                                while to n < and-if p to 16 * + @ p i 16 * + @ == end do 1 to+! end
                                to i - 1 > if rows i cells + to i - same sort_by end
                                to i!
                            end
                        end
                    end
                end
            end
            pairs n 32 * blk_free
        end
    end
end

# Sorts the rows shown by the column's numbers of t.values.
[*, t:TuiTable | col:int] -> [*]
word __tui_table_sort_values
    let t:TuiTable col in
        t.sort_dir@ 0 < if -1 else 0 end let down in
            q( t col down | let row in row col t.values@ qcall 1 63 shl bxor down bxor end ) let keyed in
                t.order@ da_data t.order@ da_len keyed 0 __tui_table_sort_keys
                keyed qfree
            end
        end
    end
end

# A number for the one the text begins with (__tui_number), not less than that of a
# smaller one.
[* | s:str] -> [* | key:int]
word __tui_number_key
    __tui_number let sign whole:str part:str in
        sign -2 == if 0 ret end
        whole.len 15 > if 1000000000000000000 whole.len 1000000 min + sign * 1 63 shl bxor ret end
        0 whole.len for i in 10 * whole.ptr i + u8@ + '0' - end
        3 for i in 10 * i part.len < if part.ptr i + u8@ + '0' - end end
        sign * 1 63 shl bxor
    end
end

# The eight bytes from place at of a text, small letters for capitals, as a number
# that is less for what strcasecmp puts first.
[*, s:str | at:int] -> [* | key:int]
word __tui_text_key
    let s n at in
        0 8 for i in
            8 shl
            at i + n < if s at i + + u8@ dup 'A' - 26 u< if 32 + end bor end
        end
    end
end

# How many bytes the n texts at places all start with, capitals or not.
[*, texts:ptr, places:ptr, rows:ptr | n:int] -> [* | k:int]
word __tui_common
    let texts places rows n in
        n 0 == if 0 ret end
        places rows @ 16 * + dup @ texts + swap 8 + @ let first k in
            1 n range i in
                places rows i cells + @ 16 * + dup 8 + @ k min k! @ texts + let p in
                    0 while dup k < and-if p over + u8@ first 2 pick + u8@ == end do 1 + end
                    # (only a letter of the other case may go on)
                    while dup k < and-if p over + 1 first 3 pick + 1 streq_ci end do 1 + end
                    k!
                end
            end
            k
        end
    end
end

# Sorts the rows shown by the column's texts, as numbers or not.
[*, t:TuiTable, col:int | number:int] -> [*]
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
                    16 * places + swap 16 * places + let b a in
                        a @ data + a 8 + @  b @ data + b 8 + @
                        number if __tui_number_cmp else strcasecmp end dir *
                    end
                )
                dir 0 < if -1 else 0 end
                number if 0 else data places t.order@ da_data t.order@ da_len __tui_common end
                let cmp down common in
                    number if
                        q( places data down | 16 * places + dup @ data + swap 8 + @ __tui_number_key down bxor )
                    else
                        q( places data down common | 16 * places + dup @ data + swap 8 + @ common __tui_text_key down bxor )
                    end let keyed in
                        t.order@ da_data t.order@ da_len keyed cmp __tui_table_sort_keys
                        keyed qfree
                    end
                    cmp qfree
                end
            end
            texts strbuf_free
            places t.count@ 16 * blk_free
        end
    end
end

# Whether the table sorts the rows itself.
[* | t:TuiTable] -> [* | bool]
word __tui_table_sorts?
    let t:TuiTable in t.sort_col@ 0 >= t.sorter@ not and end
end

# Adds those of the rows that are shown to t.order.
[*, t:TuiTable, from:int | to:int] -> [*]
word __tui_table_take
    let t:TuiTable from to in
        from to range row in
            t row __tui_table_fits? if t.order@ row da_push t.order! end
        end
    end
end

# Filters and sorts again, the selection staying on its row: after the
# program changed what its rows hold, or what t.where leaves out.
[* | t:TuiTable] -> [*]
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

# The program has n rows now, others than before or with other values: they
# are filtered and sorted again, and the selection stays on its row (see
# t.keys).
[*, t:TuiTable | n:int] -> [*]
word tui_table_set_count
    let t:TuiTable n in
        n 0 max t.count!
        t.more@ 0 != t.pending!
        t tui_table_refresh
    end
end

# Whether t.more may know more rows than there are.
[* | t:TuiTable] -> [* | bool]
word tui_table_loading? TuiTable.pending@ end

# Asks t.more once when fewer places are filled than that.
[*, t:TuiTable | places:int] -> [*]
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

# Leaves only the rows that have each word of the text in some cell (the
# case of ASCII letters does not matter); "" shows all.
[*, t:TuiTable | text:str] -> [*]
word tui_table_filter
    let t:TuiTable text:str in
        t.filter@ strbuf_reset text strbuf_append t.filter!
        t tui_table_refresh
    end
end

# Sorts by the column, the least first (dir 1) or the greatest (-1); equal
# rows stay as the program has them.  A col of -1: as the program has them
# all.
[*, t:TuiTable, col:int | dir:int] -> [*]
word tui_table_sort
    let t:TuiTable col dir in
        col t.cols@ da_len >= if ret end
        col -1 max t.sort_col!
        dir 0 < if -1 else 1 end t.sort_dir!
        t.sorter@ if t.sort_col@ t.sort_dir@ t.sorter@ qcall end
        t tui_table_refresh
    end
end

# Sorts by the column as a click on its title does: the other way round
# when it is sorted by it already.
[*, t:TuiTable | col:int] -> [*]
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

# Sorts by the next column that is shown (by 1), or the one before (-1).
[*, t:TuiTable | by:int] -> [*]
word tui_table_sort_step
    let t:TuiTable by in
        t.sort_col@ let col in
            t.cols@ da_len for
                by col+!
                col 0 < if t.cols@ da_len 1 - col! end
                col t.cols@ da_len >= if 0 col! end
                t col __tui_table_col TuiCol.flags@ TUI_COL_HIDDEN band not if
                    -1 t.sort_col!  t col tui_table_sort_turn ret
                end
            end
        end
    end
end

# Widens the TUI_COL_FIT columns to the cells of the rows shown.
[*, t:TuiTable | rows:int] -> [*]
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

# The least width of the column, 0 when it is hidden.
[*, c:TuiCol | most:int] -> [* | w:int]
word __tui_table_col_width
    let c:TuiCol most in
        c.flags@ TUI_COL_HIDDEN band if 0 ret end
        c.room@ c.flags@ TUI_COL_FIT band if c.widest@ max end most min
    end
end

# Gives each column its place and width for a table w columns wide.
[*, t:TuiTable | w:int] -> [*]
word __tui_table_layout
    let t:TuiTable w in
        t.cols@ da_len t.gap@ neg 0 let n need rests in
            n for i in
                t i __tui_table_col let c:TuiCol in
                    c w __tui_table_col_width c.w!
                    c.w@ if
                        need c.w@ + t.gap@ + need!
                        c.flags@ TUI_COL_REST band if 1 rests+! end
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
                                    part c.w+!  spare part - spare!  -1 rests+!
                                end
                            end
                        end
                    end
                end
            else
                # (not further than the last column needs)
                n w let last room in
                    t.fixed@ n min for i in room t i __tui_table_col TuiCol.w@ - t.gap@ - room! end
                    while last t.fixed@ > and-if t last 1 - __tui_table_col TuiCol.w@ dup room <= swap last n == and or end do
                        -1 last+!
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

# Shows the columns further right (by 1) or left (-1): 0 when there are none.
[*, t:TuiTable | by:int] -> [* | result:int]
word __tui_table_scroll
    let t:TuiTable by in
        by 0 > if t.over@ else t.left@ t.fixed@ > end not if 0 ret end
        t.left@ by + let at in
            while at t.fixed@ > at t.cols@ da_len < and
                and-if t at __tui_table_col TuiCol.flags@ TUI_COL_HIDDEN band end do by at+! end
            at t.left!
        end
        t t.width@ __tui_table_layout
        1
    end
end

[* | t:TuiTable] -> [* | result:int]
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

# Moves the selection (Up, Down, PgUp, PgDn, Home, End, the wheel, a click
# on a row), scrolls the columns (Left, Right, Shift and the wheel) and
# sorts (a click on a title): 1 then, 2 for Enter and for a click on the
# row already selected (open it), 0 for another key.
[*, t:TuiTable | key:int] -> [* | result:int]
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

# Draws a text in column i of the table, on the screen's row r.
[*, t:TuiTable, scr:ptr, r:int, i:int, s:str | attr:int] -> [*]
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

[*, t:TuiTable, scr:TuiScreen | r:int] -> [*]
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

[*, t:TuiTable, scr:ptr, r:int, row:int | selected:bool] -> [*]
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

# Draws the table in the rectangle: the titles, the rows with the selection
# in view, and a scroll bar in the last column when not every row fits.
[*, t:TuiTable, scr:ptr, row:int, col:int, height:int | width:int] -> [*]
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
