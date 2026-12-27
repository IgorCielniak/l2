# bf: run another language

You build `bf`, an interpreter: a program that runs programs. The language it runs has eight
commands, a character each, and is called Brainfuck. This prints `HI`:

```
++++++++[>+++++++++<-]>.+.
```

Here you learn what is inside of most interpreters: the text is first translated into a list of
operations, and a jump table says where each loop begins and ends. Then a loop runs the list, one
operation after the other. There are seven steps. You need the tutorials
[Strings](../tutorials/strings.md) and [Structs, variants and derive](../tutorials/structs.md).

## Step 1: operations

A Brainfuck program works on a *tape*, a long row of cells that hold a byte each, all 0 at the
start. It stands at one of them. Six of the commands are simple:

```
+  -     add 1 to the cell, take 1 away
>  <     go to the next cell, to the one before
.  ,     print the cell as a character, read a character into it
```

All other characters are comment. (`[` and `]` come in step 3.)

The program is translated into operations. Each has a kind, such as `Op.add`, and an argument, a
number. `+` is `Op.add` with 1, `-` is `Op.add` with -1. So there are fewer kinds than commands.
`Code` holds the operations in two arrays, and `add_op` puts one at the end.

### To do

<!-- exercise: compile -->

`compile` gets the text of a program and shall leave its `Code`: `Op.add` and `Op.move` with 1 or
-1, `Op.out` and `Op.in` with 0. What is no command leaves nothing.

```l2 start
import stdlib.sl
import dyn_arr.sl
import enum.sl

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

#compile [*, src:ptr | len:int] -> [* | code:Code]
# Translates the source (free the code with code_free).
word compile
    code_new 0
    let src:str code:Code at in
        code
    end
end

word main 0 end
```

```l2 tests
import test.sl

test-each "each command alone"
    ( "+" Op.add 1 ) ( "-" Op.add -1 ) ( ">" Op.move 1 ) ( "<" Op.move -1 ) ( "." Op.out 0 ) ( "," Op.in 0 )
    let src:str kind arg in
        src compile let code:Code in
            code code_len 1 assert=
            code.kinds@ 0 da_get kind assert=
            code.args@ 0 da_get arg assert=
            code code_free
        end
    end
end

test "in their order, the rest is comment"
    "x> +. one" compile let code:Code in
        code code_len 3 assert=
        code.kinds@ 0 da_get Op.move assert=
        code.kinds@ 1 da_get Op.add assert=
        code.kinds@ 2 da_get Op.out assert=
        code code_free
    end
end
```

<details>
<summary>Hints</summary>

1. Go through the text with `at`, and choose by the byte: `match` has a line for each character.
2. `['+'] => code Op.add 1 add_op` is the first. `[_] =>` at the end is for all others, and does
   nothing.
3. Move `at` on after the `match`, or the loop never ends.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#compile [*, src:ptr | len:int] -> [* | code:Code]
# Translates the source (free the code with code_free).
word compile
    code_new 0
    let src:str code:Code at in
        while at src.len < do
            src.ptr at + u8@
            match
                ['+'] => code Op.add 1 add_op
                ['-'] => code Op.add -1 add_op
                ['>'] => code Op.move 1 add_op
                ['<'] => code Op.move -1 add_op
                ['.'] => code Op.out 0 add_op
                [','] => code Op.in 0 add_op
                [_] =>
            end
            at 1 + at!
        end
        code
    end
end
```

Worth keeping: translate first, run later. The text is looked at once, not in every round of a loop.

</details>

## Step 2: run it

The heart of an interpreter is small. `pc`, the *program counter*, is the index of the operation
that comes next. Take that operation, do what it says, add 1 to `pc`, until there are no more.

A cell is a byte: 255 and 1 more is 0, and 0 less 1 is 255. The lowest 8 bits of the sum are just
that, `255 band`. The tape is 30000 cells long. When the program walks off one end it comes in at
the other: `floormod` is the rest of a division that is never below 0, so -1 becomes 29999.

`getc` reads a byte, and leaves -1 at the end of the input. Then the cell shall be 0.

### To do

<!-- exercise: run -->

`run` shall run the operations and leave how many it ran. `main` shall run `,+.>,+.<.`, which reads
two characters and prints the one after each, then the first again. After that it shall end the
line and print the number of steps. With this input:

```l2 start
import fmt.sl
import math.sl

const TAPE_SIZE 30000

#run [* | code:Code] -> [* | steps:int]
# Runs the operations on a fresh tape; the result is how many operations
# ran.
word run
    TAPE_SIZE alloc 0 0 0
    let code:Code tape at pc steps in
        tape TAPE_SIZE memzero
        tape TAPE_SIZE free
        steps
    end
end
```

```input
GH
```

```output
HIH
9 steps
```

<details>
<summary>Hints</summary>

1. The loop is `while pc code code_len < do ... pc 1 + pc! steps 1 + steps! end`.
2. In it, get the cell's address and the argument: `tape at +` and `code.args@ pc da_get`. Then
   `match` on `code.kinds@ pc da_get`.
3. `[Op.add] => cell cell u8@ arg + 255 band u8!`
4. `[Op.move] => at arg + TAPE_SIZE floormod at!`
5. `[Op.in] => cell getc 0 max u8!` makes a 0 of the -1.
6. In `main`: `",+.>,+.<." compile`, then `code run cr "%d steps\n" printf`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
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
                    [_] =>
                end
            end
            pc 1 + pc!
            steps 1 + steps!
        end
        tape TAPE_SIZE free
        steps
    end
end

word main
    ",+.>,+.<." compile
    let code:Code in
        code run cr "%d steps\n" printf
        code code_free
    end
    0
end
```

Worth keeping: a processor does the same: take the operation at `pc`, do it, go on.

</details>

## Step 3: loops

`[` and `]` stand around a loop. At `[` the program looks at its cell: when that is 0, it goes on
behind the matching `]`. At `]`, when the cell is not 0, it goes back behind the `[`.

Which one matches? One could search for it each time, but loops run often. So `compile` finds it
once and writes it down: the argument of `[` is the index of its `]`, and the other way round. That
is a *jump table*.

`[` comes first, and its `]` is not known yet. `compile` remembers the index of the `[` on a list of
open ones. A `]` belongs to the last one that is still open: it takes that from the list, and fills
in both arguments.

### To do

<!-- exercise: loops -->

`compile` shall translate `[` to `Op.jz` and `]` to `Op.jnz`. `close_loop` does the work of a `]`:
it takes the index of the last `[` from `open`, stores its own index as that one's argument, and
emits `Op.jnz` with the index of the `[`. In `run`, both set `pc` to their argument when they jump.

```l2 start
#close_loop [*, code:Code | open:ptr] -> [*]
# A `]`: it and the last open `[` get each other's index.
word close_loop 2drop end
```

```l2 tests
import test.sl

test "the brackets know each other"
    "+[>[-]<-]." compile let code:Code in
        code code_len 10 assert=
        code.args@ 1 da_get 8 assert= code.args@ 8 da_get 1 assert=
        code.args@ 3 da_get 5 assert= code.args@ 5 da_get 3 assert=
        code.kinds@ 1 da_get Op.jz assert= code.kinds@ 5 da_get Op.jnz assert=
        code code_free
    end
end

word run_text compile let code:Code in code run drop code code_free end end

test "a loop runs, and one that need not is passed over"
    "HI" assert-stdout ( "++++++++[>+++++++++<-]>.+." run_text )
    "" assert-stdout ( "[.]>[.[.].]" run_text )
end

test "loops in loops"
    "0" assert-stdout ( "++++[>++++[>+++<-]<-]>>." run_text )
end
```

<details>
<summary>Hints</summary>

1. `open` is a `dyn_arr` with an index for each open `[`. At a `[` add one:
   `open code code_len da_push open!`, and then `code Op.jz 0 add_op`. The 0 is filled in later.
2. `da_pop` leaves the array and the last element; `nip` drops the array.
3. In `close_loop`, `code code_len` is the index the `]` will have. `da_set_at` takes the array, the
   value and then the index: `code.args@ code code_len start da_set_at`. Do that before `add_op`.
4. `[Op.jz] => cell u8@ 0 == if arg pc! end`. The `pc 1 +` after it goes behind the bracket.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#close_loop [*, code:Code | open:ptr] -> [*]
# A `]`: it and the last open `[` get each other's index.
word close_loop
    let code:Code open in
        open da_pop nip
        let start in
            code.args@ start code code_len da_set_at
            code Op.jnz start add_op
        end
    end
end

#compile [*, src:ptr | len:int] -> [* | code:Code]
# Translates the source (free the code with code_free).
word compile
    code_new 8 da_new 0
    let src:str code:Code open at in
        while at src.len < do
            src.ptr at + u8@
            match
                ['+'] => code Op.add 1 add_op
                ['-'] => code Op.add -1 add_op
                ['>'] => code Op.move 1 add_op
                ['<'] => code Op.move -1 add_op
                ['.'] => code Op.out 0 add_op
                [','] => code Op.in 0 add_op
                ['['] =>
                    open code code_len da_push open!
                    code Op.jz 0 add_op           # (its target comes with the `]`)
                [']'] => code open close_loop
                [_] =>
            end
            at 1 + at!
        end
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
                    [Op.jz] => cell u8@ 0 == if arg pc! end
                    [Op.jnz] => cell u8@ if arg pc! end
                    [_] =>
                end
            end
            pc 1 + pc!
            steps 1 + steps!
        end
        tape TAPE_SIZE free
        steps
    end
end
```

Worth keeping: brackets of any kind are matched with a stack: what was opened last is closed first.

</details>

## Step 4: a bracket too many

What does your program do with `+]`? There is no open `[`, and `da_pop` has nothing to take. And
with `[+`? The jump goes to operation 0, perhaps forever. The one who wrote the program made a
mistake, and should be told.

`die` prints `error: ` and a text on the standard error output, and ends the program with status 1.

### To do

<!-- exercise: brackets -->

A `]` without a `[` shall end the program with `unmatched ']'`, and a `[` that is still open at the
end with `unmatched '['`.

```l2 start
# (nothing new: change `close_loop` and `compile`)
```

```l2 tests
import test.sl

word translate compile code_free end

test "a bracket without its partner"
    "error: unmatched ']'\n" assert-stderr ( 1 assert-exits ( "+]" translate ) )
    "error: unmatched ']'\n" assert-stderr ( 1 assert-exits ( "[]]+" translate ) )
    "error: unmatched '['\n" assert-stderr ( 1 assert-exits ( "[[+]" translate ) )
end

test "a program that is right"
    "" assert-stderr ( "[[+]-][]" translate )
    "" assert-stderr ( "" translate )
end
```

<details>
<summary>Hints</summary>

1. At a `]`, ask first: `open da_len 0 ==`.
2. When all is translated, an index left in `open` is a `[` without a `]`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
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
                ['+'] => code Op.add 1 add_op
                ['-'] => code Op.add -1 add_op
                ['>'] => code Op.move 1 add_op
                ['<'] => code Op.move -1 add_op
                ['.'] => code Op.out 0 add_op
                [','] => code Op.in 0 add_op
                ['['] =>
                    open code code_len da_push open!
                    code Op.jz 0 add_op           # (its target comes with the `]`)
                [']'] => code open close_loop
                [_] =>
            end
            at 1 + at!
        end
        open da_len if "unmatched '['" die end
        open da_free
        code
    end
end
```

Worth keeping: a mistake found while translating is reported before anything has run.

</details>

## Step 5: many as one

Brainfuck programs are full of `++++++++` and `>>>`. Eight operations for one sum is slow. A
translator can do better: it reads the whole run and emits one `Op.add` with 8. `run` can do that
already, since it adds the argument, whatever it is.

`-` and `+` belong together, `++-` is 1. Comment between them does not matter, but any other
command ends the run.

### To do

<!-- exercise: fold -->

`src at '+' '-' fold` shall go on from `at` as long as there are only `+`, `-` and comment, and
leave their sum and the place where it stopped. `compile` shall use it for `+` and `-`, and in the
same way for `>` and `<`.

```l2 start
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
        sum at
    end
end
```

```l2 tests
import test.sl

test-each "a run is one number"
    ( "+++" 0 3 3 ) ( "+++." 0 3 3 ) ( "+-+ +" 0 2 5 ) ( "--" 0 -2 2 ) ( ".++>+" 1 2 3 ) ( "+ and + [" 0 2 8 )
    let src:str at want stop in
        src at '+' '-' fold let sum next in sum want assert= next stop assert= end
    end
end

test-each "fewer operations"
    ( "+++++" 1 ) ( "+++>>><-" 3 ) ( ">+<." 4 ) ( "++[>+++<-]" 7 ) ( "" 0 )
    let src:str want in src compile let code:Code in code code_len want assert= code code_free end end
end

word run_text compile let code:Code in code run drop code code_free end end

test "it runs as before"
    "HI" assert-stdout ( "++++++++[>+++++++++<-]>.+." run_text )
end
```

<details>
<summary>Hints</summary>

1. In `fold`: `up` adds 1 to `sum`, `down` takes 1 away. Any other byte for which `command?` is true
   is a `break`.
2. In `compile`, `src at '+' '-' fold at!` leaves the sum. `code Op.add rot add_op` brings it to the
   top.
3. `at` has moved then. So now each line of the `match` moves it itself, and the `at 1 + at!` at the
   end goes away.

</details>

<details>
<summary>Solution</summary>

```l2 solution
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
                    open code code_len da_push open!
                    code Op.jz 0 add_op           # (its target comes with the `]`)
                    at 1 + at!
                [']'] => code open close_loop at 1 + at!
                [_] => at 1 + at!
            end
        end
        open da_len if "unmatched '['" die end
        open da_free
        code
    end
end
```

Worth keeping: work done once while translating is saved in every round while running.

</details>

## Step 6: a loop that is no loop

`[-]` takes 1 away until the cell is 0. There is no other way in this language to clear a cell, so
it stands in most programs. For a cell of 200 it is 400 operations, and all it says is "0". `[+]`
does the same the other way round, since after 255 comes 0. `compile` can know both, and add_op one
`Op.clear`.

### To do

<!-- exercise: clear -->

`clear?` shall say whether `[-]` or `[+]` begins at `at`. `compile` shall then add_op `Op.clear` with
0 and go on after it, and `run` shall know it.

```l2 start
#clear? [*, src:ptr, len:int | at:int] -> [* | flag:flag]
# Whether the bracket at AT is a loop that only counts its cell down (or up,
# until it wraps), so the cell is 0 after it.
word clear? drop 2drop 0 end
```

```l2 tests
import test.sl

test-each "is it one?"
    ( "[-]" 0 1 ) ( "[+]" 0 1 ) ( ">[-]<" 1 1 ) ( ">[-]<" 0 0 ) ( "[->+<]" 0 0 ) ( "[-" 0 0 ) ( "[" 0 0 )
    let src:str at want in src at clear? want assert= end
end

#steps_of [*, src:ptr | len:int] -> [* | steps:int]
word steps_of compile let code:Code in code run code code_free end end

test "one step in place of many"
    "+++++[-]" steps_of 2 assert=
    "" assert-stdout ( "+++++[-][.]" steps_of drop )
    # (a loop that does more stays one)
    "++[->+<]" steps_of 12 assert=
end
```

<details>
<summary>Hints</summary>

1. The rest of the text from `at` on is `src.ptr at + src.len at -`. `starts_with?` compares its
   first characters.
2. In the line for `[`: `src at clear? if ... else ... end`. The `Op.clear` stands for three
   characters.
3. `[Op.clear] => cell 0 u8!`. Now all kinds have a line, and `[_] =>` can go.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#clear? [*, src:ptr, len:int | at:int] -> [* | flag:flag]
# Whether the bracket at AT is a loop that only counts its cell down (or up,
# until it wraps), so the cell is 0 after it.
word clear?
    let src:str at in
        src.ptr at + src.len at -
        let rest:str in rest "[-]" starts_with? rest "[+]" starts_with? or end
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
```

Worth keeping: a compiler gets better by knowing the patterns people really write.

</details>

## Step 7: the program

What is left is around it. `bf` runs a text and reports: how many commands it had, how many
operations became of them, and how many steps they took. `main` runs the program in a file, when
one is named: `file_read` leaves the text and whether that worked. Without a name it runs two that
it brings along.

### To do

<!-- exercise: report -->

Write `count_commands` and `bf`. This is `main`; put it in place of yours:

```
word main
    argc 1 > if
        1 arg file_read not if "cannot read the program" die end
        let src:str in src bf src str_free end
        0 ret
    end
    "hello world:" puts
    "++++++++[>++++[>++>+++>+++>+<<<<-]>+>+>->>+[<]<-]>>.>---.+++++++..+++.>>.<-.<.+++.------.--------.>>+.>++." bf
    "a line of the input, reversed:" puts
    "[-]>,----------[++++++++++>,----------]<[.<]++++++++++." bf
    0
end
```

With this input:

```l2 start
import fs.sl

#count_commands [*, src:ptr | len:int] -> [* | n:int]
word count_commands 2drop 0 end

#bf [*, src:ptr | len:int] -> [*]
# Compiles and runs a program, then reports its size and the steps it took.
word bf 2drop end
```

```input
stressed desserts, a racecar
```

```output
hello world:
Hello World!
-- 106 commands, 59 operations, 583 steps
a line of the input, reversed:
racecar a ,stressed desserts
-- 55 commands, 17 operations, 233 steps
```

<details>
<summary>Hints</summary>

1. `command?` leaves 1 or 0. Add it up for each byte of the text.
2. `bf` needs the text twice: `2dup compile` keeps one.
3. `code run` prints while it runs. So keep its result, and print the line after it:
   `"-- %d commands, %d operations, %d steps\n" printf`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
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
```

Worth keeping: numbers about your own program show whether a trick was worth it. Take the `clear?` out and look again.

</details>

## The program is done

[examples/bf.sl](../../examples/bf.sl) is the same program. Compare it with yours.

What you could add:

- `[->+<]` adds a cell to the next one. That is a pattern too, with a distance as its argument.
- Bigger programs print slowly, a call to the system for each character. `bw_stdout` gathers them;
  flush it before a `,` reads.
- Do not interpret, translate: print an L2 program that does the same, and give it to `l2 run`.
