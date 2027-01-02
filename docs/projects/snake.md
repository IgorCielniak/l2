# snake: a game, and the screen beside it

You build the old game: a snake runs over a board, eats, and grows, until it hits the wall or
itself.

```
Score: 2
....................
......*.............
....................
....................
.........oooo.......
............o.......
```

Here you learn how to build something that runs in real time and can still be tested. The trick is
to keep apart what belongs apart: the *model*, which knows the rules of the game, the picture of
it, and the keys and the clock. The model never sees a screen. There are six steps. You need the
tutorials [Containers](../tutorials/containers.md) and
[Structs, variants and derive](../tutorials/structs.md).

## Step 1: the place before the head

A place on the board is one number, `y * WIDTH + x`. So one right is 1 more, and one down is
`WIDTH` more. The snake is the list of its places, a `dyn_arr`, with the head at the end. When it
goes one place on, a new head comes at the end and the tail goes away at the front. Nothing between
them has to move.

`Game` holds the list, and also a byte for each place that says whether the snake is there. That
answers "is this place free?" without a search.

Is there a wall? To the right it is when `x` is the last column. `place WIDTH %` is `x`.

### To do

<!-- exercise: next -->

`next_place` shall leave the place before the head in the direction of the snake, or -1 when the
wall is there.

```l2 start
import stdlib.sl
import dyn_arr.sl
import lang/enum.sl
import lang/fill.sl
import math.sl

const WIDTH 20
const HEIGHT 12

# (the opposite direction is two further)
enum Dir right down left up end

enum State playing lost won quit end

struct Game
    field board ptr         # a byte for each place, 1 where the snake is
    field body List(int)    # the snake's places, the head last
    field dir Dir           # where it goes
    field food int          # the food's place
    field state State
end

# The snake's head at the place, before the head it had.
[*, g:Game | place:int] -> [*]
word put_head
    let g:Game place in
        g.body@ place da_push g.body!
        g.board@ place + 1 u8!
    end
end

# The snake's last place is free again.
[* | g:Game] -> [*]
word drop_tail
    let g:Game in
        g.body@ 0 da_remove nip
        let place in g.board@ place + 0 u8! end
    end
end

# A snake of three in the middle, going right, and no food yet.
[*] -> [* | g:Game]
word game_new
    Game.size halloc
    Game{ board: WIDTH HEIGHT * halloc  body: 16 da_new  dir: Dir.right  food: -1  state: State.playing }
    let g:Game in
        g.board@ WIDTH HEIGHT * memzero
        3 for i in g HEIGHT 2 / WIDTH * WIDTH 2 / + 2 - i + put_head end
        g
    end
end

[* | g:Game] -> [*]
word game_free
    let g:Game in g.board@ hfree g.body@ da_free g hfree end
end

# How much it has eaten.
[* | g:Game] -> [* | n:int]
word score Game.body@ da_len 3 - end

# The place before the snake's head, or -1 when the wall is there.
[* | g:Game] -> [* | place:int]
word next_place
    let g:Game in
        g.body@ da_last
        let head in
            head
        end
    end
end

word main 0 end
```

```l2 tests
import test.sl

[*, x:int, y:int | dir:Dir] -> [* | place:int]
word before_head
    game_new let x y dir g:Game in
        dir g.dir! g y WIDTH * x + put_head
        g next_place
        g game_free
    end
end

test-each "in the middle"
    ( Dir.right 5 105 ) ( Dir.left 5 103 ) ( Dir.up 5 84 ) ( Dir.down 5 124 )
    let dir y want in 4 y dir before_head want assert= end
end

test-each "at the walls"
    ( 19 3 Dir.right ) ( 0 3 Dir.left ) ( 7 0 Dir.up ) ( 7 11 Dir.down ) ( 19 11 Dir.down ) ( 0 0 Dir.left )
    before_head -1 assert=
end

test-each "along the walls"
    ( 19 3 Dir.left 78 ) ( 0 3 Dir.right 61 ) ( 19 3 Dir.down 99 ) ( 19 0 Dir.left 18 )
    let x y dir want in x y dir before_head want assert= end
end
```

<details>
<summary>Hints</summary>

1. `match` on `g.dir@` has four lines, one for each direction.
2. To the right: `x WIDTH 1 - == if -1 else head 1 + end`, with `x` from `head WIDTH %`.
3. Upwards the wall is there when `head` is below `WIDTH`. Downwards the new place is
   `WIDTH HEIGHT *` or more.

</details>

<details>
<summary>Solution</summary>

```l2 solution
# The place before the snake's head, or -1 when the wall is there.
[* | g:Game] -> [* | place:int]
word next_place
    let g:Game in
        g.body@ da_last
        let head in
            head WIDTH %
            let x in
                g.dir@
                match
                    [Dir.right] => x WIDTH 1 - == if -1 else head 1 + end
                    [Dir.left] => x 0 == if -1 else head 1 - end
                    [Dir.up] => head WIDTH < if -1 else head WIDTH - end
                    [Dir.down] => head WIDTH + dup WIDTH HEIGHT * >= if drop -1 end
                end
            end
        end
    end
end
```

Worth keeping: one number for a place makes everything simple but the walls to the left and right. Look at `x` there.

</details>

## Step 2: one step

Time moves the game: at each tick of a clock the snake goes one place on. `step` is one tick. It
asks for the next place. At the wall the game is lost, and so it is when the snake is there itself.
Else the tail goes and the head comes.

The order matters. A snake may follow its own tail: that place is taken now, but it is free when
the head arrives. So the tail goes first, and then `step` looks.

`turn` sets the direction. A snake cannot turn back on the spot, it would bite its neck. The
directions are numbered so that the opposite one is two further, or two back.

### To do

<!-- exercise: step -->

Write `turn` and `step`. (`r` is for the next step.)

```l2 start
# The snake goes there from now on; it cannot turn back on itself.
[*, g:Game | dir:Dir] -> [*]
word turn 2drop end

# The snake goes one place on; at the wall or at itself the game is lost.
[*, g:Game | r:int] -> [*]
word step
    let g:Game r in
    end
end
```

```l2 tests
import test.sl

[* | g:Game] -> [* | place:int]
word head Game.body@ da_last end

test "it moves"
    game_new let g:Game in
        g head let from in
            g 0 step g 0 step
            g head from 2 + assert= g score 0 assert= g.state@ State.playing assert=
            g.board@ from 2 + + u8@ 1 assert= g.board@ from 1 - + u8@ 0 assert=
            g Dir.down turn g 0 step g head from 2 + WIDTH + assert=
        end
        g game_free
    end
end

test-each "a turn, but not back"
    ( Dir.right Dir.up Dir.up ) ( Dir.right Dir.left Dir.right ) ( Dir.up Dir.down Dir.up ) ( Dir.left Dir.right Dir.left )
    ( Dir.down Dir.left Dir.left ) ( Dir.up Dir.up Dir.up )
    game_new let from to want g:Game in
        from g.dir! g to turn g.dir@ want assert=
        g game_free
    end
end

test "into the wall"
    game_new let g:Game in
        9 for g 0 step end g.state@ State.playing assert=
        g 0 step g.state@ State.lost assert=
        g game_free
    end
end

test "into itself, and after its own tail"
    game_new let g:Game in
        # (a square of four: the head goes where the tail was)
        g g head 1 + put_head
        g Dir.down turn g 0 step g Dir.left turn g 0 step g Dir.up turn g 0 step
        g.state@ State.playing assert=
        g Dir.right turn g 0 step g.state@ State.playing assert=
        g game_free
    end
    # (one longer, and it is in the way)
    game_new let g:Game in
        g g head 1 + put_head g g head 1 + put_head
        g Dir.down turn g 0 step g Dir.left turn g 0 step g Dir.up turn g 0 step
        g.state@ State.lost assert=
        g game_free
    end
end
```

<details>
<summary>Hints</summary>

1. `turn`: the two directions are opposite when they are 2 apart: `g.dir@ dir - abs 2 !=`.
2. `step`: `g next_place let place in`. Below 0 it is lost: `State.lost g.state! ret`.
3. Then `g drop_tail`, then look at `g.board@ place + u8@`, and at last `g place put_head`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
# The snake goes there from now on; it cannot turn back on itself.
[*, g:Game | dir:Dir] -> [*]
word turn
    let g:Game dir in
        g.dir@ dir - abs 2 != if dir g.dir! end
    end
end

# The snake goes one place on; at the wall or at itself the game is lost.
[*, g:Game | r:int] -> [*]
word step
    let g:Game r in
        g next_place
        let place in
            place 0 < if State.lost g.state! ret end
            # (the tail goes first: the head may follow into its place)
            g drop_tail
            g.board@ place + u8@ if State.lost g.state! ret end
            g place put_head
        end
    end
end
```

Worth keeping: all the rules of a tick are in one word that waits for nothing. A test runs a thousand of them in no time.

</details>

## Step 3: food

Food lies at a free place, chosen by chance. A word that asks for a random number itself does
something else each time, and cannot be tested. So `place_food` gets the number from outside. It
takes the first free place from that number on, and begins again at 0 after the last one.

When the snake eats, its tail stays: so it is one longer. When no free place is left, the game is
won.

### To do

<!-- exercise: food -->

Write `place_food`. Then let `step` look for food: when it is at the next place, the tail stays, and
new food comes with the number `r`.

```l2 start
# Food at the free place that comes first from the number R on.  When the snake
# is everywhere the game is won.
[*, g:Game | r:int] -> [*]
word place_food 2drop end
```

```l2 tests
import test.sl

test-each "the first free place"
    ( 0 0 ) ( 57 57 ) ( 127 127 ) ( 128 132 ) ( 131 132 ) ( 240 0 ) ( 32767 127 )
    game_new let r want g:Game in
        # (128 to 131 are the snake's)
        g 131 put_head
        g r place_food g.food@ want assert=
        g game_free
    end
end

test "it eats and grows"
    game_new let g:Game in
        g g next_place place_food
        g 5 step
        g score 1 assert= g.body@ da_len 4 assert= g.food@ 5 assert=
        g 5 step g score 1 assert= g.body@ da_len 4 assert=
        g game_free
    end
end

test "the board is full"
    game_new let g:Game in
        WIDTH HEIGHT * for i in g.board@ i + 1 u8! end
        g 7 place_food g.state@ State.won assert=
        g game_free
    end
end
```

<details>
<summary>Hints</summary>

1. A loop over all places: `WIDTH HEIGHT * for i in`, with `r i +` and `floormod`.
2. At a free one: `place g.food! ret`. After the loop there was none.
3. `step`: `place g.food@ ==` is whether it eats. Then `eats not if g drop_tail end`, and at the end
   `eats if g r place_food end`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
# Food at the free place that comes first from the number R on.  When the snake
# is everywhere the game is won.
[*, g:Game | r:int] -> [*]
word place_food
    let g:Game r in
        WIDTH HEIGHT * for i in
            r i + WIDTH HEIGHT * floormod
            let place in
                g.board@ place + u8@ 0 == if place g.food! ret end
            end
        end
        State.won g.state!
    end
end

# The snake goes one place on.  It grows when food is there, and new food comes
# with the random number R; at the wall or at itself the game is lost.
[*, g:Game | r:int] -> [*]
word step
    let g:Game r in
        g next_place
        let place in
            place 0 < if State.lost g.state! ret end
            place g.food@ ==
            let eats in
                # (the tail goes first: the head may follow into its place)
                eats not if g drop_tail end
                g.board@ place + u8@ if State.lost g.state! ret end
                g place put_head
                eats if g r place_food end
            end
        end
    end
end
```

Worth keeping: hand chance in from outside, as you hand in any other value. Then a game can be repeated.

</details>

## Step 4: the picture

`draw` makes text of a game: the score, a line for each row, and at the end how it went. It only
looks, and changes nothing. A *buffered writer* gathers the characters, so that the picture goes
out in one piece and does not flicker. `out 'o' bw_char` puts a character in and leaves the writer,
`bw_cr` ends a line, `bw_flush` sends it all.

### To do

<!-- exercise: draw -->

Write `draw`, with `o` for the snake, `*` for the food, and `.` for a free place. `main` shall make a
game, put food at 47, go four steps, turn down, go one more, and draw it. That gives:

```l2 start
import bufio.sl

# The score and the board: `o` is the snake, `*` the food.  All of it goes out
# in one write.
[* | g:Game] -> [*]
word draw
    bw_stdout
    let g:Game out in
        out "Snake (WASD to steer, q to quit)" bw_line
        "Score: " bw_write g score bw_int bw_cr drop
        g.state@ State.lost == if out "Game over!" bw_line drop end
        g.state@ State.won == if out "You win!" bw_line drop end
        out bw_flush drop
    end
end
```

```output
Snake (WASD to steer, q to quit)
Score: 0
....................
....................
.......*............
....................
....................
....................
.............oo.....
..............o.....
....................
....................
....................
....................
```

<details>
<summary>Hints</summary>

1. Two loops, `HEIGHT for y in` and `WIDTH for x in`, and `y WIDTH * x +` is the place.
2. Which character? First the food, then the snake, else a dot. `out` before it, `bw_char drop`
   after it.
3. `main`: `game_new let g in g 47 place_food 4 for g 0 step end g Dir.down turn g 0 step g draw`, and
   `g game_free`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
# The score and the board: `o` is the snake, `*` the food.  All of it goes out
# in one write.
[* | g:Game] -> [*]
word draw
    bw_stdout
    let g:Game out in
        out "Snake (WASD to steer, q to quit)" bw_line
        "Score: " bw_write g score bw_int bw_cr drop
        HEIGHT for y in
            WIDTH for x in
                y WIDTH * x +
                let place in
                    out
                    place g.food@ == if '*'
                    elif g.board@ place + u8@ if 'o'
                    else '.'
                    end
                    bw_char drop
                end
            end
            out bw_cr drop
        end
        g.state@ State.lost == if out "Game over!" bw_line drop end
        g.state@ State.won == if out "You win!" bw_line drop end
        out bw_flush drop
    end
end

word main
    game_new
    let g in
        g 47 place_food
        4 for g 0 step end
        g Dir.down turn g 0 step
        g draw
        g game_free
    end
    0
end
```

Worth keeping: a word that draws should only look. Then it can be called at any time, and as often as one likes.

</details>

## Step 5: keys

A terminal keeps what is typed until Enter is pressed, and shows it. A game wants each key at once,
and does not want to wait when there is none. `play` will switch the terminal to that. After it,
`read_key` leaves the key that was pressed, or 0.

What a key means is a rule again, and can be tested without a keyboard.

### To do

<!-- exercise: keys -->

`g c key` shall turn the snake for `w`, `a`, `s` and `d`, and end the game with `State.quit` for `q`.
Large letters do the same. Any other byte, also the 0, does nothing.

```l2 start
# The key that was pressed, 0 for none (standard input does not wait).
[*] -> [* | c:int]
word read_key
    0 let buf in FD_STDIN &buf 1 syscall.read 1 == if &buf u8@ else 0 end end
end

# What a key does; others do nothing.
[*, g:Game | c:int] -> [*]
word key 2drop end
```

```l2 tests
import test.sl

test-each "what it does"
    ( 'w' Dir.up ) ( 'W' Dir.up ) ( 's' Dir.down ) ( 'S' Dir.down ) ( 'd' Dir.right ) ( 'a' Dir.right ) ( 'x' Dir.right ) ( 0 Dir.right )
    game_new let c want g:Game in
        g c key g.dir@ want assert= g.state@ State.playing assert=
        g game_free
    end
end

test "left, and quit"
    game_new let g:Game in
        g 'w' key g 'A' key g.dir@ Dir.left assert=
        g 'q' key g.state@ State.quit assert=
        g game_free
    end
end
```

<details>
<summary>Hints</summary>

1. A `match` line may have several values: `['w' | 'W'] => g Dir.up turn`.
2. `turn` knows already that a snake does not go back.

</details>

<details>
<summary>Solution</summary>

```l2 solution
# What a key does; others do nothing.
[*, g:Game | c:int] -> [*]
word key
    let g:Game c in
        c
        match
            ['w' | 'W'] => g Dir.up turn
            ['a' | 'A'] => g Dir.left turn
            ['s' | 'S'] => g Dir.down turn
            ['d' | 'D'] => g Dir.right turn
            ['q' | 'Q'] => State.quit g.state!
            [_] =>
        end
    end
end
```

Worth keeping: translate keys into words of the game at one place. Other keys, or a joystick, are then a change of a few lines.

</details>

## Step 6: play

Now the clock. A round of the loop is a picture, a pause, a look at the keys, and a step. The pause
decides how fast the snake is.

The terminal needs care. `term_raw_on` switches off that it waits for Enter, `stdin_nonblock_on`
that reading waits, and `term_enter` takes a fresh screen. All three have to be undone at the end,
or the terminal is not usable afterwards. But a *signal* ends a program on the spot: Ctrl-C sends
SIGINT, Ctrl-\ SIGQUIT, `kill` SIGTERM, and a window that is closed SIGHUP. So `signal_handle` has
a word of ours called instead, `leave_soon`, which only notes it in a global. The loop looks there
after each pause and ends as it does after `q`. (`callback` makes the word one that the system can
call, `leave_soon.cb` is its address.)

### To do

<!-- exercise: play -->

The start of `play` switches the terminal and back. Write what comes between: put the first food,
then the loop as long as the state is `State.playing`. `rand` leaves a random number. After the loop
draw once more. `main` shall play with `FRAME_MS`, and show the last picture again when the game was
lost or won, since the fresh screen is gone then. Then play: `l2 run FILE`.

```l2 start
import process.sl
import term.sl
import termios.sl
import time.sl

const FRAME_MS 350          # the time of a step

global leaving              # a signal asked the program to end

# Ctrl-C, or the terminal is closed, or the program is told to end: the game sees it.
[* | sig:int] -> [*]
word leave_soon drop 1 leaving! end
callback void leave_soon(int sig)

# The game in the terminal until it ends, a step each FRAME_MS milliseconds.
[*, g:Game | frame_ms:int] -> [*]
word play
    0 leaving!
    SIGINT SIGTERM SIGHUP SIGQUIT 4 for leave_soon.cb signal_handle ignore end
    64 halloc 64 halloc 8 halloc
    let g:Game frame_ms before work flags in
        before work term_raw_on flags stdin_nonblock_on term_enter
        # (here)
        flags stdin_nonblock_off before term_raw_off term_leave
        flags hfree work hfree before hfree
        SIGINT SIGTERM SIGHUP SIGQUIT 4 for signal_default ignore end
    end
end
```

```l2 tests
import test.sl

test "until the wall, without a pause"
    game_new let g:Game in
        # (the food is by chance: with some, the snake is longer)
        capture-stdout ( game_new dup 0 play game_free ) let seen:str in
            seen "\e[?1049h" assert-starts-with seen "\e[?1049l" assert-ends-with
            # (nine steps, and the picture before each and after the last)
            seen "\e[2J\e[H" split let frames in
                frames strlist_len 12 assert= frames strlist_free
            end
            seen "Game over!" assert-contains
            seen str_free
        end
        g 0 play g.state@ State.lost assert=
        g game_free
    end
end
```

<details>
<summary>Hints</summary>

1. `g rand place_food` first.
2. The loop: `term_clear_home g draw`, then the pause, then `g read_key key`, then a step.
3. The pause: `frame_ms sleep_ms`, then `leaving@ if State.quit g.state! end`.
4. After `q` or Ctrl-C there is no step: ask for `State.playing` again before it.
5. `main`: `g FRAME_MS play`, and `g.state@ State.quit != if g draw end`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
# The game in the terminal until it ends, a step each FRAME_MS milliseconds.
[*, g:Game | frame_ms:int] -> [*]
word play
    0 leaving!
    SIGINT SIGTERM SIGHUP SIGQUIT 4 for leave_soon.cb signal_handle ignore end
    64 halloc 64 halloc 8 halloc
    let g:Game frame_ms before work flags in
        before work term_raw_on flags stdin_nonblock_on term_enter
        g rand place_food
        while g.state@ State.playing == do
            term_clear_home g draw
            frame_ms sleep_ms
            leaving@ if State.quit g.state! end
            g read_key key
            g.state@ State.playing == if g rand step end
        end
        term_clear_home g draw
        flags stdin_nonblock_off before term_raw_off term_leave
        flags hfree work hfree before hfree
        SIGINT SIGTERM SIGHUP SIGQUIT 4 for signal_default ignore end
    end
end

word main
    game_new
    let g:Game in
        g FRAME_MS play
        g.state@ State.quit != if g draw end
        g game_free
    end
    0
end
```

Worth keeping: the loop of a game is small when it owns nothing but the clock.

</details>

## The program is done

[examples/snake.sl](../../examples/snake.sl) is the same program. Compare it with yours.

What you could add:

- It gets faster with each bite: the pause depends on `g score`.
- The best score, kept in a file.
- The board as large as the terminal: `term_size`.
- `stdlib/tui/tui.sl` has keys, colors and a screen that sends only what has changed:
  [A terminal program](../tutorials/terminal_app.md).
- A snake that plays by itself. The model does not care who turns it.
