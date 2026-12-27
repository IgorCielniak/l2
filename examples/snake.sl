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
import enum.sl
import linux.sl
import math.sl
import poll.sl
import process.sl
import signalfd.sl
import term.sl
import termios.sl

const WIDTH 20
const HEIGHT 12
const FRAME_MS 350          # the time of a step

# (the opposite direction is two further)
enum Dir right down left up end

enum State playing lost won quit end

struct Game
    field board ptr         # a byte for each place, 1 where the snake is
    field body ptr          # the snake's places, a dyn_arr, the head last
    field dir Dir           # where it goes
    field food int          # the food's place
    field state State
end

# ── The game ──────────────────────────────────────────────────

#put_head [*, g:Game | place:int] -> [*]
# The snake's head at the place, before the head it had.
word put_head
    let g:Game place in
        g.body@ place da_push g.body!
        g.board@ place + 1 u8!
    end
end

#drop_tail [* | g:Game] -> [*]
# The snake's last place is free again.
word drop_tail
    let g:Game in
        g.body@ 0 da_remove nip
        let place in g.board@ place + 0 u8! end
    end
end

#game_new [*] -> [* | g:Game]
# A snake of three in the middle, going right, and no food yet.
word game_new
    Game.size halloc
    let g:Game in
        WIDTH HEIGHT * dup halloc tuck swap memzero g.board!
        16 da_new g.body!
        Dir.right g.dir! State.playing g.state! -1 g.food!
        3 for i in g HEIGHT 2 / WIDTH * WIDTH 2 / + 2 - i + put_head end
        g
    end
end

#game_free [* | g:Game] -> [*]
word game_free
    let g:Game in g.board@ hfree g.body@ da_free g hfree end
end

#score [* | g:Game] -> [* | n:int]
# How much it has eaten.
word score Game.body@ da_len 3 - end

#next_place [* | g:Game] -> [* | place:int]
# The place before the snake's head, or -1 when the wall is there.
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

#turn [*, g:Game | dir:Dir] -> [*]
# The snake goes there from now on; it cannot turn back on itself.
word turn
    let g:Game dir in
        g.dir@ dir - abs 2 != if dir g.dir! end
    end
end

#place_food [*, g:Game | r:int] -> [*]
# Food at the free place that comes first from the number R on.  When the snake
# is everywhere the game is won.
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

#step [*, g:Game | r:int] -> [*]
# The snake goes one place on.  It grows when food is there, and new food comes
# with the random number R; at the wall or at itself the game is lost.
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

#draw [* | g:Game] -> [*]
# The score and the board: `o` is the snake, `*` the food.  All of it goes out
# in one write.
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

#key [*, g:Game | c:byte] -> [*]
# What a key does; others do nothing.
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

#read_key [*] -> [* | c:byte]
# The key that was pressed, 0 for none (standard input does not wait).
word read_key
    0 let buf in FD_STDIN &buf 1 syscall.read 1 == if &buf u8@ else 0 end end
end

#play [*, g:Game | frame_ms:int] -> [*]
# The game in the terminal until it ends, a step each FRAME_MS milliseconds.
word play
    SIGINT signalfd_new 64 halloc 64 halloc 8 halloc
    let g:Game frame_ms stop before work flags in
        before work term_raw_on flags stdin_nonblock_on term_enter
        g rand place_food
        while g.state@ State.playing == do
            term_clear_home g draw
            # (the pause between two steps, and Ctrl-C ends it)
            stop POLLIN frame_ms wait_fd if State.quit g.state! end
            g read_key key
            g.state@ State.playing == if g rand step end
        end
        term_clear_home g draw
        flags stdin_nonblock_off before term_raw_off term_leave
        flags hfree work hfree before hfree
        stop close ignore SIGINT sig_unblock ignore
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
