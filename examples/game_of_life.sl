# Conway's Game of Life

import stdlib/stdlib.sl
import stdlib/io.sl
import stdlib/mem.sl
import stdlib/time.sl
import stdlib/term.sl
import stdlib/bufio.sl

#macro WIDTH `40` emit ;
#macro HEIGHT `24` emit ;
#macro GENERATIONS `80` emit ;
#macro CELLS `WIDTH HEIGHT *` emit ;
#macro FRAME_DELAY_NS `100000000` emit ;   # 0.1 s between generations

const WIDTH  40
const HEIGHT 24
const GENERATIONS 80
const FRAME_DELAY_NS 100000000
macro CELLS `WIDTH HEIGHT *` emit ;


#cell_addr [*, grid, x | y] -> [* | addr]
word cell_addr
    WIDTH * + 8 * +
end

#get_cell [*, grid, x | y] -> [* | value]
word get_cell
    dup 0 < if
        2drop drop 0
    else dup HEIGHT >= if
        2drop drop 0
    else over 0 < if
        2drop drop 0
    else over WIDTH >= if
        2drop drop 0
    else
        cell_addr @
    end
end

#quick? [*] -> [* | flag]
# With an argument (`game_of_life quick`: what the test suite runs) a few
# generations without the pause between them.
word quick? argc 1 > end

#frame_sleep [*] -> [*]
# The pause between two generations (none when quick?).
word frame_sleep
    quick? if else FRAME_DELAY_NS sleep_ns end
end

#set_cell [*, grid, x, y | value] -> [*]
word set_cell
    >r
    cell_addr
    r> !
end

#count_neighbors [*, grid, x | y] -> [* | n]
word count_neighbors
    with g x y in
        0
        g @ x @ 1 - y @ 1 - get_cell +
        g @ x @     y @ 1 - get_cell +
        g @ x @ 1 + y @ 1 - get_cell +
        g @ x @ 1 - y @     get_cell +
        g @ x @ 1 + y @     get_cell +
        g @ x @ 1 - y @ 1 + get_cell +
        g @ x @     y @ 1 + get_cell +
        g @ x @ 1 + y @ 1 + get_cell +
    end
end

#print_cell [* | state] -> [*]
# Into the stdout writer's buffer: a frame goes out in one write, not one
# per cell.
word print_cell
    bw_stdout swap if 35 else 46 end bw_char drop
end

#print_board [* | grid] -> [*]
word print_board
    0
    while dup HEIGHT < do
        0
        while dup WIDTH < do
            2 pick
            1 pick
            3 pick
            get_cell print_cell
            1 +
        end
        drop
        bw_stdout bw_cr drop
        1 +
    end
    drop
    drop
    bw_stdout bw_cr bw_flush drop
end

#evolve [*, state | neighbors] -> [* | new_state]
word evolve
    over 1 == if
        nip
        dup 2 == if
            drop 1
        else
            dup 3 == if drop 1 else drop 0 end
        end
    else
        nip
        dup 3 == if drop 1 else drop 0 end
    end
end

#copy_qwords [*, dst, src | count] -> [*]
word copy_qwords
    while dup 0 > do
        over @
        3 pick swap !
        swap 8 + swap
        rot 8 + -rot
        1 -
    end
    drop 2drop
end

#clear_board [* | grid] -> [*]
word clear_board
    0
    while dup CELLS < do
        over over 8 * + 0 !
        1 +
    end
    drop
    drop
end

#seed_glider [* | grid] -> [*]
word seed_glider
    dup 1 0 1 set_cell
    dup 2 1 1 set_cell
    dup 0 2 1 set_cell
    dup 1 2 1 set_cell
    dup 2 2 1 set_cell
    drop
end

#step [*, current | next] -> [*, current | next]
word step
    0
    while dup HEIGHT < do
        0
        while dup WIDTH < do
            # current next y x
            3 pick
            1 pick
            3 pick
            get_cell
            # current next y x state

            4 pick
            2 pick
            4 pick
            count_neighbors
            # current next y x state neighbors

            evolve
            # current next y x new_state

            3 pick
            2 pick
            4 pick
            cell_addr
            swap !
            # current next y x

            1 +
        end
        drop
        1 +
    end
    drop
end

word main
    CELLS 8 * alloc
    CELLS 8 * alloc

    over clear_board
    dup clear_board

    over seed_glider

    term_enter

    quick? if 4 else GENERATIONS end for
        term_clear_home
        over print_board
        frame_sleep
        step
        over over CELLS copy_qwords
    end

    term_leave

    swap CELLS 8 * free
    CELLS 8 * free

    0
end
