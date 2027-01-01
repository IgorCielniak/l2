# A terminal program

You will build `todo`, a to-do list that fills the terminal: arrow keys move, Space marks an item as done,
`a` adds one, `d` deletes one. The list is a text file. The library for this is `stdlib/tui/tui.sl`. It
reads keys, draws a screen of cells, and has ready widgets such as lists and input lines.

The tutorial also shows how to *test* such a program. That decides its form: the part that knows the
to-do list never touches the terminal.

The whole program is in [examples/tutorials/todo/](../../examples/tutorials/todo/): `app.sl` is the
list, its screen and its keys, `todo.sl` runs it in the terminal, and `test_todo.sl` tests both. Read
[structs.md](structs.md), [files.md](files.md) and the start of [testing.md](testing.md) first.

## A screen without a terminal

`tui/tui.sl` draws into a *screen*, a block of memory with rows and columns of cells. It needs no
terminal for that. `tui_text` gives the screen back as text:

```l2
import stdlib.sl
import tui/tui.sl

word main
  5 40 tui_screen_new let scr in
    scr 0 " hello" TUI_REVERSE tui_bar
    scr 2 4 "keys: " 0 tui_put let col in
      scr 2 col "none yet" TUI_BOLD tui_put drop
    end
    scr tui_text let text:str in text write_buf text str_free end
    scr tui_screen_free
  end
  0
end
```

```output
 hello

    keys: none yet


```

- `5 40 tui_screen_new` makes a screen of 5 rows and 40 columns. Rows and columns count from 0.
- `tui_bar [*, scr:any, row:int, addr:ptr, len:int | attr:any] -> [*]` fills a row and writes text at its start.
- `tui_put [*, scr:any, row:int, col:int, addr:ptr, len:int | attr:any] -> [* | col:int]` writes text, and leaves the column after
  it.
- The last argument is how it looks: `TUI_BOLD`, `TUI_DIM`, `TUI_REVERSE`, or a color such as
  `TUI_RED tui_fg`. `bor` puts them together. 0 is plain text.

We will use `tui_text` all the time, to see what we do.

### Try it: a title and a text

<!-- exercise: title -->

`title` shall draw the first screen of a program: a bar with the name in row 0, in reverse,
and "press q to quit" in row 2, column 2, dim. The test looks at the screen's text, and at
two of its cells.

```l2 start
import stdlib.sl
import tui/tui.sl

[*, scr:any | name:str] -> [*]
word title
  let scr name:str in
    # your code goes here
  end
end
```

```l2 tests
import test.sl

test "the text"
  4 20 tui_screen_new let scr in
    scr " tea" title
    scr tui_text let s:str in s " tea\n\n  press q to quit\n\n" assert-str= s str_free end
    scr tui_screen_free
  end
end

test "the bar is reverse, the rest is dim"
  4 20 tui_screen_new let scr in
    scr " tea" title
    scr 0 15 tui_cell nip TUI_REVERSE assert=
    scr 2 2 tui_cell nip TUI_DIM assert=
    scr tui_screen_free
  end
end
```

<details>
<summary>Hints</summary>

1. `scr 0 name TUI_REVERSE tui_bar` makes the first row.
2. `tui_put` takes the screen, row, column, text and how it looks, and leaves the column after
   the text. You do not need that: `drop`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import tui/tui.sl

[*, scr:TuiScreen | name:str] -> [*]
word title
  let scr name:str in
    scr 0 name TUI_REVERSE tui_bar
    scr 2 2 "press q to quit" TUI_DIM tui_put drop
  end
end
```

Worth keeping: a word that draws gets the screen from its caller. So a test can give it one, and look.

</details>

## The loop

A terminal program is a loop: draw, wait for a key, do what it says. This one shows the last key's
name:

<!-- file: keys.sl -->

```l2
import stdlib.sl
import tui/tui.sl

word main
  tui_init not if "keys: this needs a terminal" eputs 2 ret end
  tui_term_size tui_screen_new let scr in
    0 let key in
      while key 'q' != key TUI_KEY_EOF != and do
        scr tui_clear
        scr 0 " press keys, q to quit" TUI_REVERSE tui_bar
        scr 2 4 key tui_key_name 0 tui_put drop
        scr tui_render
        -1 tui_read_key key!
        key TUI_KEY_RESIZE == if scr tui_term_size tui_screen_resize end
      end
    end
    scr tui_screen_free
  end
  tui_end
  0
end
```

Build and run it in your terminal:

<!-- not run: it needs a terminal -->

```bash
l2s keys.sl -o keys
./keys
```

- `tui_init` takes over the terminal: keys come at once, without Enter, and the shell's screen is put
  aside. It leaves 0 when there is no terminal, for example in a pipe. `tui_end` gives it back.
- `tui_render` sends the cells that changed since the last time. So you can draw everything new
  each time. That is simple, and still cheap.
- `-1 tui_read_key` waits for a key. A letter is its character code, Enter is `TUI_KEY_ENTER`, the up arrow is
  `TUI_KEY_UP`. A new size of the window comes as a key too, `TUI_KEY_RESIZE`.

Without a terminal it says so:

```bash
l2s keys.sl -o keys
./keys < /dev/null
echo "status $?"
```

```text
[info] built keys
keys: this needs a terminal
status 2
```

## The items

Now the list itself, in `app.sl`. An item has a text, in a `strbuf`, and is done or not. The whole
program's state is one struct, `App`:

```l2
# docs:skip-check (a part of examples/tutorials/todo/app.sl)
struct Item
  field done i64
  field text ptr        # a strbuf
end
```

```l2
# docs:skip-check (a part of examples/tutorials/todo/app.sl)
struct App
  field path ptr        # the file (the path is the caller's)
  field path_len i64
  field items List(Item)
  field list ptr        # the list on the screen
  field input ptr       # the line a new item is typed on
  field adding i64      # whether it is open
  field quit i64
  field error Err       # why the file was not read or written, or 0
end
```

The file has a line for each item, so that people can read and edit it too:

```l2
# docs:skip-check (a part of examples/tutorials/todo/app.sl)
# "[x] milk" is done, "[ ] milk" is not, and "milk" is taken as not done.
[*, line:ptr | len:int] -> [* | item:Item]
word Item.parse
  let line:str in
    line "[x] " starts_with? let done in
      done line "[ ] " starts_with? or if line.ptr 4 + line.len 4 - else line end
      Item.new let item:Item in done item.done! item end
    end
  end
end
```

`App.new` reads the file. Look at the end: a file that is not there is fine, it is a new list. Any other error must
not be ignored. If we showed an empty list, the next save would write over a file that we could not read.

```l2
# docs:skip-check (a part of examples/tutorials/todo/app.sl)
# The items of the file; none when there is no such file yet.  When it is
# there and cannot be read, the error is in the App.
[*, path:ptr | len:int] -> [* | app:App]
word App.new
  let path:str in
    App.size alloc as App let app:App in
      path.ptr app.path!  path.len app.path_len!
      8 da_new app.items!  tui_list_new app.list!  tui_input_new app.input!
      path file_read
      let text:str err in
        text let rest:str in
          while rest.len do
            rest '\n' str_cut drop rest!
            let line:str in line.len if app line Item.parse App.add end end
          end
        end
        text str_free
        err ENOENT neg != if err app.error! end
      end
      app.list@ 0 tui_list_select
      app
    end
  end
end
```

`App.save` writes it. `file_write_atomic` writes a new file and then gives it the old one's name, so a crash
leaves the old list or the new one, never half of one:

```l2
# docs:skip-check (a part of examples/tutorials/todo/app.sl)
# Writes the file; the error, if any, is for App.draw to show.
[* | app:App] -> [*]
word App.save
  let app:App in
    256 strbuf_new let sb in
      app App.count for i in
        app i App.item let item:Item in
          sb item.done@ if "[x] " else "[ ] " end strbuf_append
          item Item.str strbuf_append "\n" strbuf_append sb!
        end
      end
      app.path@ app.path_len@ sb strbuf_str file_write_atomic app.error!
      sb strbuf_free
    end
  end
end
```

A program that uses this, still without a screen:

<!-- file: items.sl -->

```l2
import stdlib.sl
import examples/tutorials/todo/app.sl

word main
  "/tmp/todo-" temp_file if "cannot make a file" die end close ignore
  let path:str in
    path "[x] buy milk\nwrite a letter\n" file_write ignore
    path App.new let app:App in
      app "call Ann" Item.new App.add
      app App.save
      app App.free
    end
    path file_read ignore let text:str in text write_buf text str_free end
    path unlink ignore  path str_free
  end
  0
end
```

```output
[x] buy milk
[ ] write a letter
[ ] call Ann
```

(Here, and below, the programs import the finished `app.sl`. If you type along, import your own.)

### Try it: a line of the file

<!-- exercise: item-of -->

`item-of` shall take a line of the to-do file apart: "[x] milk" is 1 and "milk", "[ ] milk" is
0 and "milk", and a plain "milk" is 0 and "milk" too. There is only the effect yet. Write the
whole word.

```l2 start
import stdlib.sl
import str.sl

[* | line:str] -> [*, done:bool | text:str]
```

```l2 tests
import test.sl

test-each "item-of" ( "[x] milk" 1 "milk" ) ( "[ ] milk" 0 "milk" ) ( "milk" 0 "milk" ) ( "[x] " 1 "" )
  let line:str done text:str in
    line item-of text assert-str= done assert=
  end
end
```

<details>
<summary>Hints</summary>

1. `line "[x] " starts_with?` is the flag. When it is 1, or when the line begins with "[ ] ",
   four bytes go away in front.
2. The rest of a string `line` without four bytes: `line.ptr 4 + line.len 4 -`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import str.sl

[* | line:str] -> [*, done:bool | text:str]
word item-of
  let line:str in
    line "[x] " starts_with? let done in
      done
      line "[ ] " starts_with? done or if line.ptr 4 + line.len 4 - else line end
    end
  end
end
```

Worth keeping: a file that people edit too will have lines you did not write. Decide what they mean.

</details>

## Drawing the list

`tui/tui.sl` has a list widget. It knows how many items there are, which one is selected and which one is at the top of
the screen. What an item looks like is our part: a word that draws one row.

```l2
# docs:skip-check (a part of examples/tutorials/todo/app.sl)
[*, scr:TuiScreen, row:int, col:int, width:int, index:int | selected:any] -> [*]
word draw-item
  let scr row col width index selected in
    g_app @ as App index App.item let item:Item in
      item.done@ if TUI_DIM TUI_STRIKE bor else 0 end
      selected if TUI_REVERSE bor end
      let attr in
        item.done@ if " [x] " else " [ ] " end item Item.str str_cat
        let line:str in
          scr row col line attr width tui_put_pad
          line str_free
        end
      end
    end
  end
end
```

The widget calls it with the address `&draw-item`. It gets only an index, so it finds the `App` in a
global. `tui_put_pad` fills the row up to `width`, and so the selected row is a full bar.

`App.draw` draws everything, each time:

```l2
# docs:skip-check (a part of examples/tutorials/todo/app.sl)
# Draws everything: the title, the items, and the line at the bottom.
[*, app:App | scr:ptr] -> [*]
word App.draw
  let app:App scr in
    scr tui_rows 1 - let last in
      scr tui_clear  scr tui_cursor_hide
      app scr App.draw-title
      app g_app!
      app.list@ scr 1 0 last 1 - scr tui_cols &draw-item tui_list_draw
      app App.count 0 == if scr 1 1 "Nothing to do." TUI_DIM tui_put drop end
      app.adding@ if
        scr last 1 "new:" TUI_BOLD tui_put drop
        app.input@ scr last 6 scr tui_cols 7 - 0 tui_input_draw
      else
        scr last 1 "a add  Space done  d delete  q quit" TUI_BOLD TUI_DIM scr tui_cols tui_hints drop
      end
    end
  end
end
```

`tui_hints` draws key hints: items with two spaces between them, the key in one style and its meaning in
another. Now look at it:

```l2
import stdlib.sl
import examples/tutorials/todo/app.sl

word main
  "/tmp/l2-todo-draw.txt" App.new let app:App in
    app "[x] buy milk" Item.parse App.add
    app "write a letter" Item.new App.add
    6 40 tui_screen_new let scr in
      app scr App.draw
      scr tui_text let text:str in text write_buf text str_free end
      scr tui_screen_free
    end
    app App.free
  end
  0
end
```

```output
 todo - 1 of 2 done
 [x] buy milk
 [ ] write a letter


 a add  Space done  d delete  q quit
```

### Try it: one row

<!-- exercise: draw-row -->

`draw-row` shall write a text in a row of the screen, one column from the left. The selected
row is a full bar in reverse, as wide as the screen. The others are plain.

```l2 start
import stdlib.sl
import tui/tui.sl

[*, scr:any, row:int, text:str | selected:bool] -> [*]
word draw-row
  let scr row text:str selected in
    # your code goes here
  end
end
```

```l2 tests
import test.sl

test "the text"
  2 10 tui_screen_new let scr in
    scr 0 "milk" 0 draw-row
    scr 1 "bread" 1 draw-row
    scr tui_text let s:str in s " milk\n bread\n" assert-str= s str_free end
    scr tui_screen_free
  end
end

test "how it looks"
  2 10 tui_screen_new let scr in
    scr 0 "milk" 0 draw-row
    scr 1 "bread" 1 draw-row
    scr 0 1 tui_cell nip 0 assert=
    scr 1 1 tui_cell nip TUI_REVERSE assert=
    scr 1 9 tui_cell nip TUI_REVERSE assert=
    scr tui_screen_free
  end
end
```

<details>
<summary>Hints</summary>

1. How it looks depends on `selected`: `selected if TUI_REVERSE else 0 end`.
2. `tui_bar` fills a whole row and takes the text for its start. The text needs a space in
   front: `tui_bar` first with an empty text, and then `tui_put` at column 1, both with the
   same look.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import tui/tui.sl

[*, scr:TuiScreen, row:int, text:str | selected:bool] -> [*]
word draw-row
  let scr row text:str selected in
    selected if TUI_REVERSE else 0 end let attr in
      scr row "" attr tui_bar
      scr row 1 text attr tui_put drop
    end
  end
end
```

Worth keeping: how something looks is one number, so it can be computed before the drawing.

</details>

### Try it: up and down

<!-- exercise: move -->

`move` shall move a selection with the arrow keys: the row that is selected, how many rows
there are and the key give the new row. It stops at the first and at the last one. Any other
key changes nothing.

```l2 start
import stdlib.sl
import tui/tui.sl

[*, row:int, count:int | key:int] -> [* | row:int]
word move
  let row count key in
    # your code goes here
    row
  end
end
```

```l2 tests
import test.sl

test-each "move" ( 1 5 TUI_KEY_DOWN 2 ) ( 1 5 TUI_KEY_UP 0 ) ( 1 5 'x' 1 )
  ( 4 5 TUI_KEY_DOWN 4 ) ( 0 5 TUI_KEY_UP 0 )
  let row count key want in row count key move want assert= end
end
```

<details>
<summary>Hints</summary>

1. `key match [TUI_KEY_UP] => ... [TUI_KEY_DOWN] => ... [_] => row end` leaves one number in
   each arm.
2. `row 1 - 0 max` goes up and stops at 0. `row 1 + count 1 - min` goes down and stops at the
   last one.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import tui/tui.sl

[*, row:int, count:int | key:int] -> [* | row:int]
word move
  let row count key in
    key match
      [TUI_KEY_UP] => row 1 - 0 max
      [TUI_KEY_DOWN] => row 1 + count 1 - min
      [_] => row
    end
  end
end
```

Worth keeping: `0 max` and `last min` keep a number inside its limits, without an `if`.

</details>

## The keys

`tui_list_key` moves the selection. It takes the arrows, PgUp, PgDn, Home, End, the mouse wheel and a click. It leaves 1
when it used the key, 2 for a click on the item already selected, and 0 when the key means nothing to it. The rest is
ours:

```l2
# docs:skip-check (a part of examples/tutorials/todo/app.sl)
[*, app:App | key:int] -> [*]
word App.key
  let app:App key in
    # (Ctrl-C, or the terminal is gone: also while an item is typed)
    key is? [3 | TUI_KEY_EOF] if 1 app.quit! ret end
    app.adding@ if app key App.input-key ret end
    app.list@ key tui_list_key match
      [1] => ret
      [2] => app App.toggle ret
      [_] =>
    end
    key match
      ['a'] => app.input@ "" tui_input_set 1 app.adding!
      [' ' | TUI_KEY_ENTER] => app App.toggle
      ['d' | TUI_KEY_DELETE] => app App.delete
      ['q' | TUI_KEY_ESC] => 1 app.quit!
      [_] =>
    end
  end
end
```

While `adding` is on, every key goes to the input line. So `q` is a letter there, and does not quit.
In raw mode Ctrl-C is a key as well, number 3, so we must ask for it. `TUI_KEY_EOF` comes when the terminal is gone.
Without that line the loop would then run for ever.
`tui_input_key` edits the line, and tells us what happened:

```l2
# docs:skip-check (a part of examples/tutorials/todo/app.sl)
# A key while a new item is typed.
[*, app:App | key:int] -> [*]
word App.input-key
  let app:App key in
    app.input@ key tui_input_key match
      [TUI_INPUT_SUBMIT] =>
        app.input@ tui_input_text trim let text:str in
          text.len if app text Item.new App.add app App.save end
        end
        0 app.adding!
      [TUI_INPUT_CANCEL] => 0 app.adding!
      [_] =>
    end
  end
end
```

Nothing here reads the keyboard. `App.key` takes a key as a number. `tui_feed` takes text as if it was typed, and
`tui_next_key` decodes one key from it. So a program can press keys:

```l2
import stdlib.sl
import examples/tutorials/todo/app.sl

# Types the keys, and prints the screen.
[*, app:App, keys:ptr | len:int] -> [*]
word press
  let app:App keys:str in
    keys tui_feed
    while tui_pending do app tui_next_key App.key end
    5 40 tui_screen_new let scr in
      app scr App.draw
      scr tui_text let text:str in text puts text str_free end
      scr tui_screen_free
    end
  end
end

word main
  "/tmp/todo-" temp_file if "cannot make a file" die end close ignore
  let path:str in
    path App.new let app:App in
      app "abuy milk\racall Ann" press
      app "\r\e[A " press
      app App.free
    end
    path unlink ignore  path str_free
  end
  0
end
```

```output
 todo - 0 of 1 done
 [ ] buy milk


 new: call Ann

 todo - 1 of 2 done
 [x] buy milk
 [ ] call Ann

 a add  Space done  d delete  q quit

```

`\r` is Enter, and `\e[A` is what a terminal sends for the up arrow.

### Try it: a q is a letter too

<!-- exercise: quitting -->

`a` begins a new item, Enter ends it, and `q` quits. But the list cannot hold "quince": the
`q` in it quits. Mend `press`.

```l2 start
import stdlib.sl
import lang/gvars.sl
import tui/tui.sl

global adding                 # an item is being typed
global quit
global letters                # typed so far

[* | key:int] -> [*]
word press
  match
    ['q'] => 1 quit!
    ['a'] => 1 adding!
    [TUI_KEY_ENTER] => 0 adding!
    [_] => adding @ if 1 letters+! end
  end
end
```

```l2 tests
import test.sl

[* | keys:str] -> [*]
word type tui_feed while tui_pending do tui_next_key press end end

test "a new item with q and a"
  "aquark cake" type
  quit @ 0 assert=
  letters @ 10 assert=
end

test "q quits after Enter"
  "aquark\r" type quit @ 0 assert=
  "q" type quit @ 1 assert=
end

test "q quits"
  "q" type quit @ 1 assert=
end
```

<details>
<summary>Hints</summary>

1. While an item is typed, only Enter means something special. Ask for that first, before the
   `match`.
2. `adding @ if TUI_KEY_ENTER == if 0 adding! else 1 letters+! end ret end` stands before the
   `match`. The arms for Enter and for the other keys then have nothing to do.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import lang/gvars.sl
import tui/tui.sl

global adding                 # an item is being typed
global quit
global letters                # typed so far

[* | key:int] -> [*]
word press
  adding @ if
    TUI_KEY_ENTER == if 0 adding! else 1 letters+! end
    ret
  end
  match
    ['q'] => 1 quit!
    ['a'] => 1 adding!
    [_] =>
  end
end
```

Worth keeping: a key means something else in another state. Look at the state first, then at the key.

</details>

## Rows with columns

Our items have one text each. A list of files or of processes has columns, and people want to
sort it. `stdlib/tui/table.sl` has a table for that. It is a file of its own, and imports
`tui/tui.sl`. You give it the columns, and a quotation that writes the text of one cell. It asks only
for the cells on the screen:

```l2
import stdlib.sl
import str.sl
import tui/table.sl

[*, sb:ptr, row:int | col:int] -> [* | sb:ptr]
word cell
  let row col in
    col 0 == if
      row match [0] => "milk" [1] => "apples" [_] => "bread" end strbuf_append
    else
      row match [0] => 2 [1] => 12 [_] => 1 end strbuf_append_int
    end
  end
end

word main
  q( cell ) tui_table_new let t:TuiTable in
    t "ITEM" 6 TUI_COL_REST tui_table_column
    t "HOW MANY" 9 TUI_COL_NUMBER tui_table_column
    t 3 tui_table_set_count
    t 1 -1 tui_table_sort
    4 24 tui_screen_new let scr in
      t scr 0 0 4 24 tui_table_draw
      scr tui_text let text:str in text write_buf text str_free end
      scr tui_screen_free
    end
    t tui_table_row puti cr
    t tui_table_free
  end
  0
end
```

```output
ITEM           HOW MANY▼
apples                12
milk                   2
bread                  1
0
```

- `TUI_COL_REST` gives a column the width that is left. `TUI_COL_NUMBER` sorts 12 after 2, as
  numbers, and writes them at the right.
- `t 1 -1 tui_table_sort` sorts by column 1, the greatest first. A click on a title does it too.
- `tui_table_row` is the row that is selected, by the program's own number. Row 0 is "milk",
  wherever it stands on the screen.
- `tui_table_key` takes the keys, as `tui_list_key` does.

The whole list is in [the reference](../reference/stdlib.md#tables-in-the-terminal-tuitablesl).

### Try it: files in a table

<!-- exercise: table -->

`files` shall make a table of `count` files with two columns: "NAME", which takes the
width that is left (at least 5), and "SIZE", 6 wide, numbers. It begins with the greatest file.
The word `file-cell` that writes a cell is there.

```l2 start
import stdlib.sl
import str.sl
import tui/table.sl

[*, sb:ptr, row:int | col:int] -> [* | sb:ptr]
word file-cell
  let row col in
    col 0 == if "file" strbuf_append row strbuf_append_int
    else row 7 * 10 % 1 + 5 * strbuf_append_int end
  end
end

[* | count:int] -> [* | t:TuiTable]
word files
  let count in
    q( file-cell ) tui_table_new let t:TuiTable in
      # your code goes here
      t
    end
  end
end
```

```l2 tests
import test.sl

test "the table"
  4 files let t:TuiTable in
    5 16 tui_screen_new let scr in
      t scr 0 0 5 16 tui_table_draw
      scr tui_text let s:str in
        s "NAME       SIZE▼\nfile1         40\nfile2         25\nfile3         10\nfile0          5\n"
        assert-str= s str_free
      end
      scr tui_screen_free
    end
    t tui_table_row 0 assert=
    t tui_table_free
  end
end

test "Down selects the next one"
  4 files let t:TuiTable in
    t 0 tui_table_select_at
    t TUI_KEY_DOWN tui_table_key 1 assert=
    t tui_table_row 2 assert=
    t tui_table_free
  end
end
```

<details>
<summary>Hints</summary>

1. A column is `t "NAME" 5 TUI_COL_REST tui_table_column`. The columns come in the order they
   are added.
2. `t count tui_table_set_count` says how many rows there are, and `t 1 -1 tui_table_sort` sorts
   by column 1, the greatest first.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import str.sl
import tui/table.sl

[*, sb:ptr, row:int | col:int] -> [* | sb:ptr]
word file-cell
  let row col in
    col 0 == if "file" strbuf_append row strbuf_append_int
    else row 7 * 10 % 1 + 5 * strbuf_append_int end
  end
end

[* | count:int] -> [* | t:TuiTable]
word files
  let count in
    q( file-cell ) tui_table_new let t:TuiTable in
      t "NAME" 5 TUI_COL_REST tui_table_column
      t "SIZE" 6 TUI_COL_NUMBER tui_table_column
      t count tui_table_set_count
      t 1 -1 tui_table_sort
      t
    end
  end
end
```

Worth keeping: the table keeps no text. It asks, so there is never an old copy on the screen.

</details>

## In the terminal

`todo.sl` is short now. It has the loop from the start, and `main`:

```l2
# docs:skip-check (a part of examples/tutorials/todo/todo.sl)
# Draws, waits for a key, does it, until one says to quit.
[* | app:App] -> [*]
word run
  let app:App in
    tui_term_size tui_screen_new let scr in
      while app.quit@ not do
        app scr App.draw  scr tui_render
        -1 tui_read_key let key in
          key TUI_KEY_RESIZE == if scr tui_term_size tui_screen_resize else app key App.key end
        end
      end
      scr tui_screen_free
    end
  end
end
```

```l2
# docs:skip-check (a part of examples/tutorials/todo/todo.sl)
word main
  argc 1 > if 1 arg else "todo.txt" end let path:str in
    path App.new let app:App in
      defer app App.free end
      app.error@ if path app.error@ strerror "todo: %s: %s\n" eprintf 1 ret end
      tui_init not if "todo: this needs a terminal" eputs 2 ret end
      tui_guard
      1 tui_mouse
      app run
      tui_end
    end
  end
  0
end
```

Three things keep the user's terminal and file safe:

- The file is read *before* `tui_init`. So an error is an ordinary message in the shell.
- `defer app App.free end` runs on each way out of the block.
- `tui_init` gives the terminal back when a signal or a crash ends the program. `tui_guard` does it
  even for `kill -9`: a small second process waits for the end of the first one.

`1 tui_mouse` asks for clicks and the wheel. The list knows what to do with them. Run it:

<!-- not run: it needs a terminal -->

```bash
l2s examples/tutorials/todo/todo.sl -o todo
./todo shopping.txt
```

## Tests

The first tests press keys and look at the screen's text. Each gets an `App` with a file of its own:

```l2
# docs:skip-check (a part of examples/tutorials/todo/test_todo.sl)
# Each test gets the App of a file of its own, with two items.
before-each
  "/tmp/todo-" temp_file 0 assert= close ignore let path:str in
    path "[ ] milk\n[x] bread\n" file_write ignore
    path App.new
  end
end

after-each
  as App let app:App in
    app.path@ app.path_len@ let path:str in path unlink ignore path str_free end
    app App.free
  end
end

# After the keys the screen holds the text.
[*, app:App, keys:ptr, keys_len:int, want:ptr | len:int] -> [* | app:App]
word shows
  let app:App keys:str want:str in
    app keys after let screen:str in
      screen want assert-contains
      screen str_free
    end
    app
  end
end

test "draws the title, the items and the hints"
  dup "" after let screen:str in
    screen " todo - 1 of 2 done\n [ ] milk\n [x] bread\n\n\n a add  Space done  d delete  q quit\n" assert-str=
    screen str_free
  end
end

test "Space marks an item and writes the file"
  " " "2 of 2 done" shows
  dup App.path@ over App.path_len@ "[x] milk\n[x] bread\n" file-is
end

test "Down, then Space"
  "\e[B " "0 of 2 done" shows
end
```

`after` types the keys and gives the screen, as `press` did above. These tests take about a millisecond
each, so write many.

They do not prove that `todo.sl` works in a real terminal. For that, one test starts the program in a
*pseudo-terminal*. The program cannot tell it from a real one. `pty_spawn` starts it, and
`stdlib/tui/vt.sl` is a terminal's screen in memory: it reads the output, with all its escape
sequences, and knows what stands where.

```l2
# docs:skip-check (a part of examples/tutorials/todo/test_todo.sl)
# Reads what the program draws until the screen holds the text; 0 after
# ten seconds, or when the program is gone.
[*, vt:VT, master:Fd, want:ptr | len:int] -> [* | found:int]
word wait-for
  let vt master:Fd want:str in
    500 for
      master 20 pty_read_all let out:str in vt out vt_feed out str_free end
      vt vt_text drop let screen:str in screen want contains? screen str_free end
      if 1 ret end
    end
    0
  end
end
```

The program runs beside the test, so the test must wait for each change, and must not guess how long
it takes. The test itself:

```l2
# docs:skip-check (a part of examples/tutorials/todo/test_todo.sl)
# The path of the program: TODO=./todo ./test_todo
test "in a terminal"
  "TODO" getenv not if 2drop "TODO does not name the program" skip-test ret end
  let program:str in
    "/tmp/todo-" temp_file 0 assert= close ignore let path:str in
      program cmd_new path cmd_arg let cmd in
        8 50 vt_new let vt in
          cmd 8 50 pty_spawn 0 assert= let pid master:Fd in
            vt master "Nothing to do." wait-for assert-true
            master "aread a book\r" write_all ignore
            vt master "0 of 1 done" wait-for assert-true
            master " q" write_all ignore
            pid wait_code 0 assert=
            vt master "never" wait-for ignore
            vt vt_alt? 0 assert=             # the terminal is as it was
            master close ignore
          end
          vt vt_free
        end
        cmd cmd_free
      end
      path "[x] read a book\n" file-is
      path unlink ignore path str_free
    end
  end
end
```

```bash
l2s examples/tutorials/todo/todo.sl -o todo
l2s examples/tutorials/todo/test_todo.sl -o test_todo
TODO=./todo ./test_todo --no-timing --slowest=0
```

```text
[info] built todo
[info] built test_todo
...........
11 passed
```

## Exercises

1. Let `J` and `K` move the selected item down and up.
2. Let `u` take back the last delete.
3. Write a test for a list that is longer than the screen.

### Solutions

1. Swap two items, and move the selection along. This word goes into `app.sl`:

   ```l2
   # docs:skip-check (it goes into app.sl)
   [*, app:App | by:any] -> [*]
   word App.move
     let app:App by in
       app.list@ tui_list_sel let from in
         from by + let to in
           to 0 < to app App.count >= or if ret end
           app from App.item app to App.item let a b in
             app.items@ from b da_set_at  app.items@ to a da_set_at
           end
           app.list@ to tui_list_select
           app App.save
         end
       end
     end
   end
   ```

   `App.key` gets two lines: `['J'] => app 1 App.move` and `['K'] => app -1 App.move`.

2. Give `App` a field `deleted ptr`. `App.delete` puts the item there and does not free it (it frees the one that
   was there before). `u` adds it with `App.add` and sets the field to 0. `App.free` must free it too.

3. Add 20 items, feed `\e[F` (End), and check that the screen holds the last one and not the first.

## Next steps

- [testing.md](testing.md): fixtures, tables and the runner's options.
- [systems.md](systems.md): processes and signals.
- `stdlib/tui/tui.sl` begins with a list of all it can do: views of long text, tabs, popups, menus.
  `stdlib/tui/events.sl` reads keys in an event loop, for a program that also waits for the network.
