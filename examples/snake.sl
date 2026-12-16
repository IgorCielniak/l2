# Terminal Snake (classic real-time: WASD steer, q quit)

import stdlib.sl
import arr.sl
import linux.sl
import time.sl
import termios.sl
import term.sl
import bufio.sl

macro WIDTH `20` emit ;
macro HEIGHT `12` emit ;
macro CELLS `WIDTH HEIGHT *` emit ;

macro CH_W `119` emit ;
macro CH_A `97` emit ;
macro CH_S `115` emit ;
macro CH_D `100` emit ;
macro CH_Q `113` emit ;
macro CH_w `87` emit ;
macro CH_a `65` emit ;
macro CH_s `83` emit ;
macro CH_d `68` emit ;
macro CH_q `81` emit ;
macro FRAME_DELAY_NS `350000000` emit ;

# state layout (qwords)
macro ST_DIR `0` emit ;
macro ST_LEN `8` emit ;
macro ST_FOOD_X `16` emit ;
macro ST_FOOD_Y `24` emit ;
macro ST_GAME_OVER `32` emit ;
macro ST_QUIT `40` emit ;
macro ST_WIN `48` emit ;

# direction constants
macro DIR_RIGHT `0` emit ;
macro DIR_DOWN `1` emit ;
macro DIR_LEFT `2` emit ;
macro DIR_UP `3` emit ;

#xy_idx [*, x | y] -> [* | idx]
word xy_idx
    WIDTH * +
end

#board_get [*, board, x | y] -> [* | value]
word board_get
    xy_idx
    1 - arr_get
end

#board_set [*, board, x, y | value] -> [*]
word board_set
    >r
    xy_idx
    r> swap 1 - arr_set
end

#state_dir@ [* | state] -> [* | dir]
word state_dir@
    ST_DIR + @
end

#state_dir! [*, state | dir] -> [*]
word state_dir!
    swap ST_DIR + swap !
end

#state_len@ [* | state] -> [* | len]
word state_len@
    ST_LEN + @
end

#state_len! [*, state | len] -> [*]
word state_len!
    swap ST_LEN + swap !
end

#state_food_x@ [* | state] -> [* | x]
word state_food_x@
    ST_FOOD_X + @
end

#state_food_x! [*, state | x] -> [*]
word state_food_x!
    swap ST_FOOD_X + swap !
end

#state_food_y@ [* | state] -> [* | y]
word state_food_y@
    ST_FOOD_Y + @
end

#state_food_y! [*, state | y] -> [*]
word state_food_y!
    swap ST_FOOD_Y + swap !
end

#state_game_over@ [* | state] -> [* | flag]
word state_game_over@
    ST_GAME_OVER + @
end

#state_game_over! [*, state | flag] -> [*]
word state_game_over!
    swap ST_GAME_OVER + swap !
end

#state_quit@ [* | state] -> [* | flag]
word state_quit@
    ST_QUIT + @
end

#state_quit! [*, state | flag] -> [*]
word state_quit!
    swap ST_QUIT + swap !
end

#state_win@ [* | state] -> [* | flag]
word state_win@
    ST_WIN + @
end

#state_win! [*, state | flag] -> [*]
word state_win!
    swap ST_WIN + swap !
end

#clear_board [* | board] -> [*]
word clear_board
    0
    while dup CELLS < do
        over over 8 * + 0 !
        1 +
    end
    drop
    drop
end

#init_state [* | state] -> [*]
word init_state
    dup DIR_RIGHT state_dir!
    dup 3 state_len!
    dup 0 state_food_x!
    dup 0 state_food_y!
    dup 0 state_game_over!
    dup 0 state_quit!
    dup 0 state_win!
    drop
end

#init_snake [*, board, xs | ys] -> [*]
word init_snake
    with b xs ys in
        WIDTH 2 /
        HEIGHT 2 /
        with cx cy in
            xs @ 0 cx @ swap 1 - arr_set
            ys @ 0 cy @ swap 1 - arr_set
            b @ cx @ cy @ 1 board_set

            xs @ 1 cx @ 1 - swap 1 - arr_set
            ys @ 1 cy @ swap 1 - arr_set
            b @ cx @ 1 - cy @ 1 board_set

            xs @ 2 cx @ 2 - swap 1 - arr_set
            ys @ 2 cy @ swap 1 - arr_set
            b @ cx @ 2 - cy @ 1 board_set
        end
    end
end

#spawn_food [*, board | state] -> [*]
word spawn_food
    with b s in
        rand syscall.getpid + CELLS %
        0
        0
        with start tried found in
            while tried @ CELLS < do
                start @ tried @ + CELLS %
                dup b @ swap 1 - arr_get 0 == if
                    dup WIDTH % s @ swap state_food_x!
                    dup WIDTH / s @ swap state_food_y!
                    drop
                    1 found swap !
                    CELLS tried swap !
                else
                    drop
                    tried @ 1 + tried swap !
                end
            end

            found @ 0 == if
                s @ 1 state_win!
            end
        end
    end
end

#draw_game [*, board, xs, ys | state] -> [*]
# Into the stdout writer's buffer: a frame goes out in one write, not one
# per cell.
word draw_game
    with b xs ys s in
        bw_stdout
        "Snake (WASD to steer, q to quit)" bw_line
        "Score: " bw_write
        s @ state_len@ 3 - bw_int
        bw_cr

        xs @ drop
        ys @ drop

        0
        while dup HEIGHT < do
            0
            while dup WIDTH < do
                over s @ state_food_y@ == if
                    dup s @ state_food_x@ == if
                        42
                    else
                        over WIDTH * over +
                        b @ swap 1 - arr_get
                        if 111 else 46 end
                    end
                else
                    over WIDTH * over +
                    b @ swap 1 - arr_get
                    if 111 else 46 end
                end
                # bw x y byte
                3 pick swap bw_char drop
                1 +
            end
            drop
            over bw_cr drop
            1 +
        end
        drop

        s @ state_game_over@ if
            "Game over!" bw_line
        end
        s @ state_win@ if
            "You win!" bw_line
        end
        bw_flush drop
    end
end

#read_input [*, input_buf | state] -> [*]
word read_input
    with ibuf s in
        FD_STDIN ibuf @ 8 syscall.read
        dup 0 <= if
            drop
        else
            drop
            ibuf @ c@

            dup CH_Q == if
                drop
                s @ 1 state_quit!
            else dup CH_q == if
                drop
                s @ 1 state_quit!
            else dup CH_W == if
                drop
                s @ state_dir@ DIR_DOWN != if
                    s @ DIR_UP state_dir!
                end
            else dup CH_w == if
                drop
                s @ state_dir@ DIR_DOWN != if
                    s @ DIR_UP state_dir!
                end
            else dup CH_S == if
                drop
                s @ state_dir@ DIR_UP != if
                    s @ DIR_DOWN state_dir!
                end
            else dup CH_s == if
                drop
                s @ state_dir@ DIR_UP != if
                    s @ DIR_DOWN state_dir!
                end
            else dup CH_A == if
                drop
                s @ state_dir@ DIR_RIGHT != if
                    s @ DIR_LEFT state_dir!
                end
            else dup CH_a == if
                drop
                s @ state_dir@ DIR_RIGHT != if
                    s @ DIR_LEFT state_dir!
                end
            else dup CH_D == if
                drop
                s @ state_dir@ DIR_LEFT != if
                    s @ DIR_RIGHT state_dir!
                end
            else dup CH_d == if
                drop
                s @ state_dir@ DIR_LEFT != if
                    s @ DIR_RIGHT state_dir!
                end
            else
                drop
            end
        end
    end
end

#step_game [*, board, xs, ys | state] -> [*]
word step_game
    with b xs ys s in
        xs @ 0 1 - arr_get
        ys @ 0 1 - arr_get
        with hx hy in
            # Compute next head from direction.
            s @ state_dir@ DIR_RIGHT == if
                hx @ 1 +
                hy @
            else s @ state_dir@ DIR_DOWN == if
                hx @
                hy @ 1 +
            else s @ state_dir@ DIR_LEFT == if
                hx @ 1 -
                hy @
            else
                hx @
                hy @ 1 -
            end

            with nx ny in
                # dead flag from wall collision
                0
                nx @ 0 < if drop 1 end
                nx @ WIDTH >= if drop 1 end
                ny @ 0 < if drop 1 end
                ny @ HEIGHT >= if drop 1 end

                with dead in
                    dead @ if
                        s @ 1 state_game_over!
                    else
                        # grow flag
                        0
                        nx @ s @ state_food_x@ == if
                            ny @ s @ state_food_y@ == if
                                drop 1
                            end
                        end

                        with grow in
                            # when not growing, remove tail before collision check
                            grow @ 0 == if
                                s @ state_len@ 1 -
                                with ti in
                                    xs @ ti @ 1 - arr_get
                                    ys @ ti @ 1 - arr_get
                                    with tx ty in
                                        b @ tx @ ty @ 0 board_set
                                    end
                                end
                            end

                            # self collision
                            b @ nx @ ny @ board_get if
                                s @ 1 state_game_over!
                            else
                                # shift body
                                s @ state_len@
                                grow @ if
                                    # start at len for growth
                                else
                                    1 -
                                end
                                while dup 0 > do
                                    dup >r
                                    xs @ r@ xs @ r@ 2 - arr_get swap 1 - arr_set
                                    ys @ r@ ys @ r@ 2 - arr_get swap 1 - arr_set
                                    rdrop
                                    1 -
                                end
                                drop

                                # write new head
                                xs @ 0 nx @ swap 1 - arr_set
                                ys @ 0 ny @ swap 1 - arr_set
                                b @ nx @ ny @ 1 board_set

                                grow @ if
                                    s @ state_len@ 1 + s @ swap state_len!
                                    b @ s @ spawn_food
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

word main
    CELLS 8 * alloc
    CELLS 8 * alloc
    CELLS 8 * alloc
    56 alloc
    8 alloc
    64 alloc
    64 alloc
    8 alloc
    16 alloc

    with board xs ys state input term_orig term_work fd_flags sleep_ts in
        board @ clear_board
        state @ init_state
        board @ xs @ ys @ init_snake
        board @ state @ spawn_food

        sleep_ts @ 0 !
        sleep_ts @ 8 + FRAME_DELAY_NS !

        term_orig @ term_work @ term_raw_on
        fd_flags @ stdin_nonblock_on
        term_enter

        1
        while dup do
            drop
            term_clear_home
            board @ xs @ ys @ state @ draw_game

            state @ state_game_over@ if
                0
            else state @ state_win@ if
                0
            else state @ state_quit@ if
                0
            else
                input @ state @ read_input
                state @ state_quit@ if
                    0
                else
                    board @ xs @ ys @ state @ step_game
                    sleep_ts @ nanosleep
                    1
                end
            end
        end
        drop

        term_clear_home
        board @ xs @ ys @ state @ draw_game

        fd_flags @ stdin_nonblock_off
        term_orig @ term_raw_off
        term_leave

        sleep_ts @ 16 free
        fd_flags @ 8 free
        term_work @ 64 free
        term_orig @ 64 free
        input @ 8 free
        state @ 56 free
        ys @ CELLS 8 * free
        xs @ CELLS 8 * free
        board @ CELLS 8 * free
    end

    0
end
