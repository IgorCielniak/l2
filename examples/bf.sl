# bf - a Brainfuck interpreter
#
#   ./build/l2c examples/bf.sl -o bf
#   ./bf                        # runs the two bundled programs
#   ./bf prog.b < input.txt     # runs the program in prog.b
#
# The program is first translated into a list of operations, two cells each
# (a kind and an argument), which the interpreter then runs:
#
#   +++++   one ADD 5       (runs of + and - fold into one signed add)
#   >>><    one MOVE 2      (runs of > and < likewise)
#   [-]     one CLEAR       (the usual idiom to zero a cell)
#   [ ]     JZ / JNZ with the index of the matching bracket as argument,
#           found once with a stack of open brackets (a dyn_arr.sl array)
#
# The tape is 30000 cells of one byte, wrapping at 0 and 255 (moving off
# either end of it is not checked); `,` stores 0 at the end of the input.

import stdlib.sl
import dyn_arr.sl
import fs.sl
import fmt.sl
import enum.sl

const TAPE_SIZE 30000

# Operation kinds
enum Op
    add 1       # (0: no operation)
    move
    out
    in
    jz          # jump past the matching jnz when the cell is 0
    jnz         # jump back past the matching jz when the cell is not 0
    clear
end

#op@ [*, ops | i] -> [*, kind | arg]
word op@ 16 * + dup @ swap 8 + @ end

#op! [*, ops, i, kind | arg] -> [*]
word op! 2swap 16 * + tuck 8 + swap ! swap ! end

#command? [* | byte] -> [* | flag]
# Whether the byte is one of the eight commands (the rest is comment).
word command?
    match
        ['+' | '-' | '<' | '>' | '.' | ',' | '[' | ']'] => 1
        [_] => 0
    end
end

#delta [* | byte] -> [* | n]
# +1 for + and >, -1 for - and <.
word delta dup '+' == swap '>' == or if 1 else -1 end end

#compile [*, addr | len] -> [*, ops | count]
# Translates the source into operations (an array of len entries at most,
# freed with `len 16 * free`).  An unbalanced bracket ends the program.
word compile
    dup 16 * 16 + alloc 0 8 da_new                 # src len ops n open
    with src len ops n open in
        0 while dup len @ < do
            src @ over + c@                         # i byte
            dup command? not if drop 1 + continue end
            dup '+' == over '-' == or over '<' == or over '>' == or if
                dup '+' == over '-' == or if Op.add else Op.move end
                swap delta                          # i kind d
                # fold the run of the same pair of commands into one add
                2 pick 1 +
                while dup len @ < do
                    src @ over + c@
                    dup command? not if drop 1 + continue end
                    dup '+' == over '-' == or if Op.add else
                        dup '<' == over '>' == or if Op.move else 0 end
                    end
                    4 pick != if drop break end
                    delta rot + swap 1 +
                end                                 # i kind d next
                -rot ops @ n @ 2swap op!            # i next
                nip 1 -
                n 1 +!
            elif dup '[' == if
                drop
                # [-] and [+] become CLEAR
                dup 3 + len @ <= if
                    src @ over + 1 + c@ dup '-' == swap '+' == or
                    src @ 2 pick + 2 + c@ ']' == and
                else 0 end
                if
                    ops @ n @ Op.clear 0 op!
                    2 +
                else
                    open @ n @ da_push open swap !
                    ops @ n @ Op.jz 0 op!           # its target comes with ]
                end
                n 1 +!
            elif dup ']' == if
                drop
                open @ da_len 0 == if "unmatched ']'" die end
                open @ da_pop nip                  # i jz
                ops @ n @ Op.jnz 3 pick op!
                ops @ over Op.jz n @ op!
                drop
                n 1 +!
            else
                '.' == if Op.out else Op.in end
                ops @ n @ rot 0 op!
                n 1 +!
            end
            1 +
        end drop
        open @ da_len 0 != if "unmatched '['" die end
        open @ da_free
        ops @ n @
    end
end

#run [*, ops | count] -> [* | steps]
# Runs the operations on a fresh tape; the result is how many operations
# ran.
word run
    TAPE_SIZE alloc 0 0 0
    with ops count tape ptr pc steps in
        while pc @ count @ < do
            steps 1 +!
            ops @ pc @ op@ swap
            match
                [Op.add] => tape @ ptr @ + dup c@ rot + 255 band c!
                [Op.move] => ptr ptr @ rot + !
                [Op.out] => drop tape @ ptr @ + c@ putc
                [Op.in] => drop tape @ ptr @ + getc dup 0 < if drop 0 end c!
                [Op.clear] => drop tape @ ptr @ + 0 c!
                [Op.jz] => tape @ ptr @ + c@ 0 == if pc swap ! else drop end
                [Op.jnz] => tape @ ptr @ + c@ 0 != if pc swap ! else drop end
            end
            pc 1 +!
        end
        tape @ TAPE_SIZE free
        steps @
    end
end

#count_commands [*, addr | len] -> [* | n]
word count_commands
    0 -rot for                                   # n addr
        dup c@ command? rot + swap 1 +
    end drop
end

#bf [*, addr | len] -> [*]
# Compiles and runs a program, then reports its size and the steps it took.
word bf
    let src len in
        src len compile                      # ops n
        2dup run                                 # ops n steps
        src len count_commands -rot          # ops commands n steps
        "-- %d commands, %d operations, %d steps\n" printf
        len 16 * 16 + free
    end
end

word main
    active_argc 2 >= if
        1 active_arg file_read not if "cannot read the program" die end
        2dup bf str_free
        0 exit
    end

    "hello world:" puts
    "++++++++[>++++[>++>+++>+++>+<<<<-]>+>+>->>+[<]<-]>>.>---.+++++++..+++.>>.<-.<.+++.------.--------.>>+.>++."
    bf

    "a line of the input, reversed:" puts
    # reads bytes into consecutive cells up to a newline (subtracting 10
    # makes it the 0 that ends the loop), then walks back printing them,
    # and prints a newline from the empty first cell; [-] there shows the
    # CLEAR folding
    "[-]>,----------[++++++++++>,----------]<[.<]++++++++++." bf
    0
end
