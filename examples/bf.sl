# bf - a Brainfuck interpreter
#
#   l2 run examples/bf.sl                        # the two bundled programs
#   l2 run examples/bf.sl prog.b < input.txt     # the program in prog.b
#
# The program is first translated into a list of operations, each a kind and an
# argument, which the interpreter then runs:
#
#   +++++   one ADD 5       (runs of + and - fold into one signed add)
#   >>><    one MOVE 2      (runs of > and < likewise)
#   [-]     one CLEAR       (the usual idiom to zero a cell)
#   [ ]     JZ / JNZ with the index of the matching bracket as argument,
#           found once with a stack of open brackets
#
# The tape is 30000 cells of one byte, wrapping at 0 and 255, and goes on at its
# other end when one moves off it; `,` stores 0 at the end of the input.
#
# docs/projects/bf.md builds this program step by step.

import stdlib.sl
import dyn_arr.sl
import enum.sl
import fmt.sl
import fs.sl
import math.sl

const TAPE_SIZE 30000

# The kinds of operations, and what the argument is.
enum Op
    add                     # to add to the cell
    move                    # how many cells to go to the right
    out                     # (none)
    in                      # (none)
    jz                      # when the cell is 0: go on after this operation
    jnz                     # when it is not: go on after this one
    clear                   # (none)
end

# A translated program: operation I is kinds[I] with args[I].
struct Code
    field kinds ptr         # a dyn_arr
    field args ptr          # and another
end

#code_new [*] -> [* | code:Code]
word code_new
    Code.size halloc
    let code:Code in 64 da_new code.kinds! 64 da_new code.args! code end
end

#code_free [* | code:Code] -> [*]
word code_free
    let code:Code in code.kinds@ da_free code.args@ da_free code hfree end
end

#code_len [* | code:Code] -> [* | n:int]
word code_len Code.kinds@ da_len end

#add_op [*, code:Code, kind:Op | arg:int] -> [*]
# One more operation at the end.
word add_op
    let code:Code kind arg in
        code.kinds@ kind da_push code.kinds!
        code.args@ arg da_push code.args!
    end
end

#command? [* | c:byte] -> [* | flag:flag]
# Whether the byte is one of the eight commands (the rest is comment).
word command?
    match
        ['+' | '-' | '<' | '>' | '.' | ',' | '[' | ']'] => 1
        [_] => 0
    end
end

#fold [*, src:ptr, len:int, at:int, up:byte | down:byte] -> [*, sum:int | next:int]
# The commands UP and DOWN from AT on as one number, up to another command:
# the UPs less the DOWNs, and where the other one is.
word fold
    0
    let src:str at up down sum in
        while at src.len < do
            src.ptr at + u8@
            let c in
                c up == if sum 1 + sum!
                elif c down == if sum 1 - sum!
                elif c command? if break
                end
            end
            at 1 + at!
        end
        sum at
    end
end

#clear? [*, src:ptr, len:int | at:int] -> [* | flag:flag]
# Whether the bracket at AT is a loop that only counts its cell down (or up,
# until it wraps), so the cell is 0 after it.
word clear?
    let src:str at in
        src.ptr at + src.len at -
        let rest:str in rest "[-]" starts_with? rest "[+]" starts_with? or end
    end
end

#close_loop [*, code:Code | open:ptr] -> [*]
# A `]`: it and the last open `[` get each other's index.
word close_loop
    let code:Code open in
        open da_len 0 == if "unmatched ']'" die end
        open da_pop nip
        let start in
            code.args@ start code code_len da_set_at
            code Op.jnz start add_op
        end
    end
end

#compile [*, src:ptr | len:int] -> [* | code:Code]
# Translates the source (free the code with code_free).  A bracket without its
# partner ends the program.
word compile
    code_new 8 da_new 0
    let src:str code:Code open at in
        while at src.len < do
            src.ptr at + u8@
            match
                ['+' | '-'] => src at '+' '-' fold at! code Op.add rot add_op
                ['>' | '<'] => src at '>' '<' fold at! code Op.move rot add_op
                ['.'] => code Op.out 0 add_op at 1 + at!
                [','] => code Op.in 0 add_op at 1 + at!
                ['['] =>
                    src at clear? if
                        code Op.clear 0 add_op
                        at 3 + at!
                    else
                        open code code_len da_push open!
                        code Op.jz 0 add_op           # (its target comes with the `]`)
                        at 1 + at!
                    end
                [']'] => code open close_loop at 1 + at!
                [_] => at 1 + at!
            end
        end
        open da_len if "unmatched '['" die end
        open da_free
        code
    end
end

#run [* | code:Code] -> [* | steps:int]
# Runs the operations on a fresh tape; the result is how many operations
# ran.
word run
    TAPE_SIZE alloc 0 0 0
    let code:Code tape at pc steps in
        tape TAPE_SIZE memzero
        while pc code code_len < do
            tape at + code.args@ pc da_get
            let cell arg in
                code.kinds@ pc da_get
                match
                    [Op.add] => cell cell u8@ arg + 255 band u8!
                    [Op.move] => at arg + TAPE_SIZE floormod at!
                    [Op.out] => cell u8@ putc
                    [Op.in] => cell getc 0 max u8!      # (-1 is the end of the input)
                    [Op.clear] => cell 0 u8!
                    [Op.jz] => cell u8@ 0 == if arg pc! end
                    [Op.jnz] => cell u8@ if arg pc! end
                end
            end
            pc 1 + pc!
            steps 1 + steps!
        end
        tape TAPE_SIZE free
        steps
    end
end

#count_commands [*, src:ptr | len:int] -> [* | n:int]
word count_commands
    0
    let src:str n in
        src.len for i in src.ptr i + u8@ command? n + n! end
        n
    end
end

#bf [*, src:ptr | len:int] -> [*]
# Compiles and runs a program, then reports its size and the steps it took.
word bf
    2dup compile
    let src:str code:Code in
        code run
        let steps in
            src count_commands code code_len steps "-- %d commands, %d operations, %d steps\n" printf
        end
        code code_free
    end
end

word main
    argc 1 > if
        1 arg file_read not if "cannot read the program" die end
        let src:str in src bf src str_free end
        0 ret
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
