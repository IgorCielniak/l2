# snake - the Snake game in the terminal, in real time
#
#   l2 run examples/snake.sl          # W A S D steer, q or Ctrl-C quits
#
# The game itself, `Game`, knows nothing of keys and screens: words turn the
# snake, move it one step, and put food on the board, with the random number
# handed in.  So each rule can be tried and tested without a terminal.  `draw`
# writes a picture of it, `play` reads the keys and keeps the time.
#
# A place on the board is one number, y * WIDTH + x.  The snake is the list of
# its places with the head at the end: a step adds one there and takes the
# first one away, and nothing between them moves.
#
# docs/projects/snake.md builds this program step by step.

import stdlib.sl
import bufio.sl
import dyn_arr.sl
import lang/enum.sl
import lang/fill.sl
import math.sl
import process.sl
import term.sl
import termios.sl
import time.sl

const WIDTH 20
const HEIGHT 12
const FRAME_MS 350          # the time of a step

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

# ── The game ──────────────────────────────────────────────────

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

# The snake goes there from now on; it cannot turn back on itself.
[*, g:Game | dir:Dir] -> [*]
word turn
    let g:Game dir in
        g.dir@ dir - abs 2 != if dir g.dir! end
    end
end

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

# ── What one sees ─────────────────────────────────────────────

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

# ── Playing ───────────────────────────────────────────────────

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

# The key that was pressed, 0 for none (standard input does not wait).
[*] -> [* | c:int]
word read_key
    0 let buf in FD_STDIN &buf 1 syscall.read 1 == if &buf u8@ else 0 end end
end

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
