# game_of_life: cells that live and die

You build `game_of_life`. On a board of cells, each lives or is dead, and three rules say what the
next generation is. Small shapes blink, grow or walk away. This one walks:

```
.#.      ...      ...
..#      #.#      ..#
###      .##      #.#
...      .#.      .##
```

`l2 run examples/game_of_life.sl` shows it in the terminal.

Here you learn how a program works out a whole new state from the old one, and how a picture moves
in the terminal. The rules know nothing of the terminal, so each can be tested without one. There
are six steps. You need the tutorials [Memory](../tutorials/memory.md) and
[Strings](../tutorials/strings.md).

## Step 1: the board

A board is `WIDTH` times `HEIGHT` bytes in a row, 1 for a living cell and 0 for a dead one: first
the row at the top, then the next one. So the cell at `x` and `y` is the byte `y * WIDTH + x`.

The cells at the edge have neighbours that are not there. If one reads them all the same, one reads
the end of the row above, or memory that is not the board's. So the two words that read and write a
cell ask first. After that, no other word has to think of the edge.

### To do

<!-- exercise: cell -->

`on_board?` shall say whether `x` and `y` are a place on the board. `cell` shall leave the byte
there, and 0 for every place beyond the edge. `set_cell` shall write it, and do nothing beyond the
edge.

```l2 start
import stdlib.sl

const WIDTH 40
const HEIGHT 24

# A board with no living cell (free it with board_free).
[*] -> [* | board:ptr]
word board_new WIDTH HEIGHT * dup alloc tuck swap memzero end

[* | board:ptr] -> [*]
word board_free WIDTH HEIGHT * free end

[*, int | y:int] -> [* | bool]
word on_board? 2drop 1 end

# 1 for a living cell, 0 for a dead one and for every place beyond the edge.
[*, board:ptr, int | y:int] -> [* | alive:int]
word cell
    let board x y in
        0
    end
end

# Beyond the edge it does nothing.
[*, board:ptr, int, y:int | alive:int] -> [*]
word set_cell
    let board x y alive in
    end
end

word main 0 end
```

```l2 tests
import test.sl

test-each "on the board or not"
    ( 0 0 1 ) ( 39 23 1 ) ( 40 0 0 ) ( 0 24 0 ) ( -1 5 0 ) ( 5 -1 0 )
    let x y want in x y on_board? want assert= end
end

test "a cell lives where it was set, and only there"
    board_new let b in
        b 3 2 1 set_cell
        b 3 2 cell 1 assert=
        b 2 3 cell 0 assert=
        b 2 WIDTH * 3 + + u8@ 1 assert=
        b 3 2 0 set_cell
        b 3 2 cell 0 assert=
        b board_free
    end
end

test "beyond the edge"
    board_new let b in
        b 40 0 1 set_cell b -1 1 1 set_cell b 0 24 1 set_cell
        b 0 1 cell 0 assert= b 39 0 cell 0 assert=
        b 39 23 1 set_cell
        b 40 23 cell 0 assert= b -1 0 cell 0 assert=
        b board_free
    end
end
```

<details>
<summary>Hints</summary>

1. Four things have to be true: `x` is 0 or more, `x` is below `WIDTH`, and the same for `y` and
   `HEIGHT`. `and` joins them.
2. The address of the cell is `board y WIDTH * + x +`. `u8@` reads a byte.
3. `address value u8!` writes one.

</details>

<details>
<summary>Solution</summary>

```l2 solution
[*, int | y:int] -> [* | bool]
word on_board?
    let x y in
        x 0 >= x WIDTH < and y 0 >= y HEIGHT < and and
    end
end

# 1 for a living cell, 0 for a dead one and for every place beyond the edge.
[*, board:ptr, int | y:int] -> [* | alive:int]
word cell
    let board x y in
        x y on_board? if board y WIDTH * + x + u8@ else 0 end
    end
end

# Beyond the edge it does nothing.
[*, board:ptr, int, y:int | alive:int] -> [*]
word set_cell
    let board x y alive in
        x y on_board? if board y WIDTH * + x + alive u8! end
    end
end
```

Worth keeping: check the edge in the one word that reads. Then all others may ask for any place.

</details>

## Step 2: the neighbours

Each cell has eight neighbours: beside it, above and below, and at the corners. How many of them
live decides its fate.

### To do

<!-- exercise: neighbours -->

`board x y neighbours` shall leave how many of the eight cells around `x` and `y` live. The cell
itself does not count.

```l2 start
# How many of the eight cells around it live.
[*, board:ptr, int | y:int] -> [* | n:int]
word neighbours
    0
    let board x y n in
        n
    end
end
```

```l2 tests
import test.sl

test-each "a block of nine living cells"
    ( 5 5 8 ) ( 4 4 3 ) ( 5 4 5 ) ( 3 3 1 ) ( 6 7 2 ) ( 9 9 0 )
    board_new let x y want b in
        3 for i in 3 for j in b 4 i + 4 j + 1 set_cell end end
        b x y neighbours want assert=
        b board_free
    end
end

test "in a corner of the board"
    board_new let b in
        b 0 0 1 set_cell b 1 0 1 set_cell b 39 0 1 set_cell
        b 0 0 neighbours 1 assert=
        b 0 1 neighbours 2 assert=
        b board_free
    end
end
```

<details>
<summary>Hints</summary>

1. You could write eight lines. Two loops of 3, one in the other, go through all nine places.
2. With `i` and `j` from 0 to 2, the place is `x 1 - i +` and `y 1 - j +`.
3. Leave out the middle: `i 1 == j 1 == and not if ... end`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
# How many of the eight cells around it live.
[*, board:ptr, int | y:int] -> [* | n:int]
word neighbours
    0
    let board x y n in
        3 for i in
            3 for j in
                i 1 == j 1 == and not if
                    board x 1 - i + y 1 - j + cell n+!
                end
            end
        end
        n
    end
end
```

Worth keeping: `3 for i in` with `x 1 - i +` goes from one before to one after.

</details>

## Step 3: the next generation

The rules: a living cell with two or three living neighbours lives on. A dead one with exactly
three is born. All others are dead in the next generation.

All cells change at the same moment. If one wrote the new state into the board at once, the next
cell would count neighbours that are half old and half new. So there are two boards: one is read,
the other written.

### To do

<!-- exercise: step -->

`next_state` shall leave the new state of a cell, from its old one and the number of its
neighbours. `step` shall write the generation after `board` into `next`, every cell of it.

```l2 start
# A living cell with 2 or 3 neighbours lives on, a dead one with 3 is born.
[*, alive:int | n:int] -> [* | alive:int]
word next_state drop end

# The generation after the board's, into the other board.
[*, board:ptr | next:ptr] -> [*]
word step 2drop end
```

```l2 tests
import test.sl

test-each "the rules"
    ( 1 0 0 ) ( 1 1 0 ) ( 1 2 1 ) ( 1 3 1 ) ( 1 4 0 ) ( 0 2 0 ) ( 0 3 1 ) ( 0 4 0 )
    let alive n want in alive n next_state want assert= end
end

test "three in a row turn"
    board_new board_new let b next in
        3 for i in b 4 i + 5 1 set_cell end
        # (what was in the other board does not matter)
        next 20 20 1 set_cell
        b next step
        next 5 4 cell 1 assert= next 5 5 cell 1 assert= next 5 6 cell 1 assert=
        next 4 5 cell 0 assert= next 6 5 cell 0 assert= next 20 20 cell 0 assert=
        # (the old one is as it was)
        b 4 5 cell 1 assert= b 5 4 cell 0 assert=
        b board_free next board_free
    end
end
```

<details>
<summary>Hints</summary>

1. With three neighbours a cell lives, whatever it was. With two it stays what it was.
2. That is a chain: `n 3 == if 1 elif n 2 == if alive else 0 end`.
3. `step` goes through all `y` and all `x`, and gives `set_cell` the board `next`, `x`, `y`, and the
   new state.

</details>

<details>
<summary>Solution</summary>

```l2 solution
# A living cell with 2 or 3 neighbours lives on, a dead one with 3 is born.
[*, alive:int | n:int] -> [* | alive:int]
word next_state
    let alive n in
        n 3 == if 1
        elif n 2 == if alive
        else 0
        end
    end
end

# The generation after the board's, into the other board.
[*, board:ptr | next:ptr] -> [*]
word step
    let board next in
        HEIGHT for y in
            WIDTH for x in
                next x y
                board x y cell board x y neighbours next_state
                set_cell
            end
        end
    end
end
```

Worth keeping: when every new value depends on the old ones, write into a second place.

</details>

## Step 4: a shape from a picture

To begin, some cells must live. One could write a `set_cell` for each. It is nicer to draw the
shape in the program: `".#. ..# ###"` is the walker of the first lines, a row after the other, with
a space between them.

### To do

<!-- exercise: seed -->

`board 5 2 ".#. ..# ###" seed` shall draw that shape, with its upper left corner at 5 and 2. A `#`
makes a cell live, any other character makes it dead, and a space begins the next row.

```l2 start
# Draws the shape with its upper left corner at x y: `#` is a living cell, a
# space begins the next row.
[*, board:ptr, x:int, y:int, shape:ptr | len:int] -> [*]
word seed
    let board x y shape:str in
        x
        let at in
        end
    end
end
```

```l2 tests
import test.sl

[* | b:ptr] -> [* | n:int]
word alive 0 let b n in HEIGHT for y in WIDTH for x in b x y cell n+! end end n end end

test "the walker"
    board_new let b in
        b 5 2 ".#. ..# ###" seed
        b 6 2 cell 1 assert= b 7 3 cell 1 assert=
        b 5 4 cell 1 assert= b 6 4 cell 1 assert= b 7 4 cell 1 assert=
        b alive 5 assert=
        # (a dot is a dead cell)
        b 6 2 "." seed b alive 4 assert=
        b board_free
    end
end

test "nothing, and a shape that hangs over the edge"
    board_new let b in
        b 0 0 "" seed b alive 0 assert=
        b 38 0 "#### #" seed b alive 3 assert= b 38 1 cell 1 assert=
        b board_free
    end
end
```

<details>
<summary>Hints</summary>

1. `at` is the column to draw at. Go through the bytes of the string with `shape.len for i in`.
2. At a space: one row down, and `at` is `x` again. At anything else: set the cell, and `at` goes
   one to the right.
3. `mark '#' ==` is 1 or 0, just what `set_cell` takes.

</details>

<details>
<summary>Solution</summary>

```l2 solution
# Draws the shape with its upper left corner at x y: `#` is a living cell, a
# space begins the next row.
[*, board:ptr, x:int, y:int, shape:ptr | len:int] -> [*]
word seed
    let board x y shape:str in
        x
        let at in
            shape.len for i in
                shape.ptr i + u8@
                let mark in
                    mark ' ' == if
                        1 y+! x at!
                    else
                        board at y mark '#' == set_cell
                        1 at+!
                    end
                end
            end
        end
    end
end
```

Worth keeping: data drawn in the program can be checked by looking at it.

</details>

## Step 5: show it

Now the board becomes text. A *buffered writer* gathers the characters and sends them off
together: `bw_stdout` is the one for the standard output. `out '#' bw_char` puts a character in,
`bw_cr` ends the line, `bw_flush` sends all of it. Each of them leaves the writer again. For moving
pictures this matters: a board that comes in one piece does not flicker.

### To do

<!-- exercise: show -->

`board show` shall print `HEIGHT` lines of `WIDTH` characters, `#` for a living cell and `.` for a
dead one, and an empty line after them. `main` shall put the walker at 0 and 0, make two steps, and
show the board:

```l2 start
import bufio.sl
import str.sl

# The board as text: `#` and `.`, and an empty line.  All of it goes out in one
# write.
[* | board:ptr] -> [*]
word show drop end
```

```output
........................................
..#.....................................
#.#.....................................
.##.....................................
........................................
........................................
........................................
........................................
........................................
........................................
........................................
........................................
........................................
........................................
........................................
........................................
........................................
........................................
........................................
........................................
........................................
........................................
........................................
........................................
```

<details>
<summary>Hints</summary>

1. Two loops again. In the inner one: `out board x y cell if '#' else '.' end bw_char drop`.
2. After each row `out bw_cr drop`, after all of them `out bw_cr bw_flush drop`.
3. `main` needs two boards. After the step from the first into the second, step back from the
   second into the first.

</details>

<details>
<summary>Solution</summary>

```l2 solution
# The board as text: `#` and `.`, and an empty line.  All of it goes out in one
# write.
[* | board:ptr] -> [*]
word show
    bw_stdout
    let board out in
        HEIGHT for y in
            WIDTH for x in
                out board x y cell if '#' else '.' end bw_char drop
            end
            out bw_cr drop
        end
        out bw_cr bw_flush drop
    end
end

word main
    board_new board_new
    let board next in
        board 0 0 ".#. ..# ###" seed
        board next step
        next board step
        board show
        next board_free board board_free
    end
    0
end
```

Worth keeping: collect a whole picture, then send it once.

</details>

## Step 6: let it run

A moving picture is one picture after the other at the same place, with a pause between them.
`term.sl` has the words: `term_enter` takes a fresh screen and hides the cursor, `term_clear_home`
clears it and goes to its upper left corner, `term_leave` gives the old screen back.

What if someone presses Ctrl-C? That sends the program the *signal* SIGINT, which ends it on the
spot, and the terminal would stay without a cursor. `SIGINT signalfd_new` gives a descriptor
instead that has something to read once Ctrl-C was pressed. `stop POLLIN pause wait_fd` waits that
many milliseconds for it, so it is the pause as well, and leaves 0 when nothing came. Both words
can fail, so each leaves an error on top, which is 0 when all is well.

### To do

<!-- exercise: play -->

`board generations pause play` shall show that many generations, each on a clean screen, `pause`
milliseconds apart, and stop at Ctrl-C. It frees the board. `main` shall play `GENERATIONS` of them,
and when it is given an argument only 4 without a pause. Then start it yourself:
`l2 run FILE`, with the file you see beside this.

```l2 start
import core/linux.sl
import poll.sl
import process.sl
import signalfd.sl
import term.sl

const GENERATIONS 80
const FRAME_MS 100          # the pause between two generations

# Shows one generation after the other, each at the same place, PAUSE
# milliseconds apart; Ctrl-C ends it.  The board is freed.
[*, board:ptr, generations:int | pause:int] -> [*]
word play
    2drop board_free
end
```

```l2 tests
import test.sl

import strbuf.sl

[*] -> [* | b:ptr]
word walker board_new dup 0 0 ".#. ..# ###" seed end

# A picture as it shall be: cleared, then the rows and an empty line.
[*, sb:ptr | b:ptr] -> [* | sb:ptr]
word frame
    let sb b in
        sb "\e[2J\e[H" strbuf_append sb!
        HEIGHT for y in
            WIDTH for x in sb b x y cell if '#' else '.' end strbuf_append_char sb! end
            sb "\n" strbuf_append sb!
        end
        sb "\n" strbuf_append
    end
end

test "two generations, and the terminal as before after them"
    walker board_new 256 strbuf_new let b next sb in
        b next step
        sb "\e[?1049h\e[?25l" strbuf_append b frame next frame "\e[?25h\e[?1049l" strbuf_append strbuf_detach
        assert-stdout ( walker 2 0 play )
        b board_free next board_free
    end
end
```

<details>
<summary>Hints</summary>

1. Before the loop `term_enter`, after it `term_leave`. In it: clear, show, wait, step.
2. After a step the two boards change places: `board next board! next!`. The next round reads the
   new one and writes over the old one.
3. `stop POLLIN pause wait_fd ignore if break end` waits, and ends the loop at Ctrl-C. Without
   the descriptor nobody can stop the show, so `die` when `signalfd_new` leaves an error.
4. At the end `stop close ignore`, and free both boards.
5. In `main`: `argc 1 > if board 4 0 else board GENERATIONS FRAME_MS end play`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
# Shows one generation after the other, each at the same place, PAUSE
# milliseconds apart; Ctrl-C ends it.  The board is freed.
[*, board:ptr, generations:int | pause:int] -> [*]
word play
    board_new SIGINT signalfd_new if "cannot wait for Ctrl-C" die end
    let board generations pause next stop in
        term_enter
        generations for
            term_clear_home
            board show
            stop POLLIN pause wait_fd ignore if break end
            board next step
            board next board! next!
        end
        term_leave
        stop close ignore
        next board_free board board_free
    end
end

word main
    board_new
    let board in
        board 0 0 ".#. ..# ###" seed
        argc 1 > if board 4 0 else board GENERATIONS FRAME_MS end play
    end
    0
end
```

Worth keeping: two buffers that change places cost no copying.

</details>

## The program is done

[examples/game_of_life.sl](../../examples/game_of_life.sl) is the same program. Compare it with
yours.

What you could add:

- More shapes: `".## ##. .#."` lives for a thousand generations, on a board that is large enough.
- Take the shape from a file, or as big a board as the terminal has: `term_size`.
- Let the board go on at the other side: a cell at the right edge has neighbours at the left one.
- Set the cells with the arrow keys: [A terminal program](../tutorials/terminal_app.md).
