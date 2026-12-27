# game_of_life - Conway's Game of Life in the terminal
#
#   l2 run examples/game_of_life.sl            # 80 generations of a glider
#   l2 run examples/game_of_life.sl quick      # 4 of them, without a pause
#
# The board is an array of bytes, 1 for a living cell and 0 for a dead one, a
# row after the other.  A generation is worked out into a second board, since
# every cell looks at its neighbours as they were; then the two change places.
# Beyond the edge all is dead.
#
# docs/projects/game_of_life.md builds this program step by step.

import stdlib.sl
import bufio.sl
import linux.sl
import poll.sl
import process.sl
import signalfd.sl
import str.sl
import term.sl

const WIDTH 40
const HEIGHT 24
const GENERATIONS 80
const FRAME_MS 100          # the pause between two generations

#board_new [*] -> [* | board:ptr]
# A board with no living cell (free it with board_free).
word board_new WIDTH HEIGHT * dup alloc tuck swap memzero end

#board_free [* | board:ptr] -> [*]
word board_free WIDTH HEIGHT * free end

#on_board? [*, x:int | y:int] -> [* | flag:flag]
word on_board?
    let x y in
        x 0 >= x WIDTH < and y 0 >= y HEIGHT < and and
    end
end

#cell [*, board:ptr, x:int | y:int] -> [* | alive:int]
# 1 for a living cell, 0 for a dead one and for every place beyond the edge.
word cell
    let board x y in
        x y on_board? if board y WIDTH * + x + u8@ else 0 end
    end
end

#set_cell [*, board:ptr, x:int, y:int | alive:int] -> [*]
# Beyond the edge it does nothing.
word set_cell
    let board x y alive in
        x y on_board? if board y WIDTH * + x + alive u8! end
    end
end

#neighbours [*, board:ptr, x:int | y:int] -> [* | n:int]
# How many of the eight cells around it live.
word neighbours
    0
    let board x y n in
        3 for i in
            3 for j in
                i 1 == j 1 == and not if
                    board x 1 - i + y 1 - j + cell n + n!
                end
            end
        end
        n
    end
end

#next_state [*, alive:int | n:int] -> [* | alive:int]
# A living cell with 2 or 3 neighbours lives on, a dead one with 3 is born.
word next_state
    let alive n in
        n 3 == if 1
        elif n 2 == if alive
        else 0
        end
    end
end

#step [*, board:ptr | next:ptr] -> [*]
# The generation after the board's, into the other board.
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

#seed [*, board:ptr, x:int, y:int, shape:ptr | len:int] -> [*]
# Draws the shape with its upper left corner at x y: `#` is a living cell, a
# space begins the next row.
word seed
    let board x y shape:str in
        x
        let at in
            shape.len for i in
                shape.ptr i + u8@
                let mark in
                    mark ' ' == if
                        y 1 + y! x at!
                    else
                        board at y mark '#' == set_cell
                        at 1 + at!
                    end
                end
            end
        end
    end
end

#show [* | board:ptr] -> [*]
# The board as text: `#` and `.`, and an empty line.  All of it goes out in one
# write.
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

#play [*, board:ptr, generations:int | pause:int] -> [*]
# Shows one generation after the other, each at the same place, PAUSE
# milliseconds apart; Ctrl-C ends it.  The board is freed.
word play
    board_new SIGINT signalfd_new
    let board generations pause next stop in
        term_enter
        generations for
            term_clear_home
            board show
            stop POLLIN pause wait_fd if break end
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
