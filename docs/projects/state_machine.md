# state_machine: always in one of a few states

<!-- example: the same output -->

You build `state_machine`. It says of a text whether it is a number, and of which kind, or a time of
day:

```
$ state_machine
42       number: integer
6.02e23  number: scientific
1e       rejected
7:45     clock: time
24:00    rejected
...
```

A *state machine* reads one character after the other and is always in one of a few states. The
state is all that it remembers. Many things are best seen so: a protocol, a game, the keys of an
editor. Here you learn how an `enum` and `match` make one, and how a machine becomes a table, which
is data. There are six steps. You need the tutorials [Control flow](../tutorials/control_flow.md)
and [Structs, variants and derive](../tutorials/structs.md).

## Step 1: one character further

Read `-3.5` with a finger on the text. At the *start* a sign, a digit or a point may come. After the
sign you are in another state, *signed*: now a second sign is wrong. After the 3 you are in an
*int*, and a point may follow. After the point comes the *frac*tion.

```
start      + - to signed      digit to int      . to point
signed                        digit to int      . to point
int                           digit to int      . to frac      e E to exp_start
point                         digit to frac
frac                          digit to frac                    e E to exp_start
exp_start  + - to exp_sign    digit to exp
exp_sign                      digit to exp
exp                           digit to exp
```

`point` is a point with no digit before it, as in `.5`. There a digit has to follow. After `3.` it
may.

An `enum` gives each state a name and a number. The machine is a word that gets a state and a
character and leaves the next state. Where the table has nothing the machine is *stuck*.

### To do

<!-- exercise: step -->

Write `number_step` after the table above.

```l2 start
import stdlib.sl
import enum.sl
import fmt.sl
import str.sl

const STUCK -1

enum Number start signed int point frac exp_start exp_sign exp end

#number_step [*, state:int | c:byte] -> [* | state:int]
# The number machine, one character further; STUCK when it may not come there.
word number_step
    let state c in
        STUCK
    end
end

word main 0 end
```

```l2 tests
import test.sl

test-each "it goes on"
    ( Number.start '-' Number.signed ) ( Number.start '7' Number.int ) ( Number.start '.' Number.point )
    ( Number.signed '0' Number.int ) ( Number.signed '.' Number.point ) ( Number.int '9' Number.int ) ( Number.int '.' Number.frac )
    ( Number.int 'e' Number.exp_start ) ( Number.point '5' Number.frac ) ( Number.frac '5' Number.frac ) ( Number.frac 'E' Number.exp_start )
    ( Number.exp_start '-' Number.exp_sign ) ( Number.exp_start '2' Number.exp ) ( Number.exp_sign '2' Number.exp ) ( Number.exp '3' Number.exp )
    let state c want in state c number_step want assert= end
end

test-each "it is stuck"
    ( Number.start 'e' ) ( Number.start 'x' ) ( Number.signed '-' ) ( Number.int '-' ) ( Number.int ' ' ) ( Number.point '.' )
    ( Number.point 'e' ) ( Number.frac '.' ) ( Number.exp_start '.' ) ( Number.exp_sign '+' ) ( Number.exp '.' ) ( Number.exp 'e' )
    number_step STUCK assert=
end
```

<details>
<summary>Hints</summary>

1. A `match` on the state, and in each of its lines a `match` on the character.
2. `['+' | '-'] => Number.signed` is for one or the other. `[_] => STUCK` is for all the rest.
3. For the digits: `[*] when is_digit? => Number.int`. `[*]` fits everything, and the word after
   `when` has the last say.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#number_step [*, state:int | c:byte] -> [* | state:int]
# The number machine, one character further; STUCK when it may not come there.
word number_step
    let state c in
        state
        match
            [Number.start] =>
                c match ['+' | '-'] => Number.signed [*] when is_digit? => Number.int ['.'] => Number.point [_] => STUCK end
            [Number.signed] => c match [*] when is_digit? => Number.int ['.'] => Number.point [_] => STUCK end
            [Number.int] =>
                c match [*] when is_digit? => Number.int ['.'] => Number.frac ['e' | 'E'] => Number.exp_start [_] => STUCK end
            [Number.point] => c match [*] when is_digit? => Number.frac [_] => STUCK end
            [Number.frac] => c match [*] when is_digit? => Number.frac ['e' | 'E'] => Number.exp_start [_] => STUCK end
            [Number.exp_start] => c match ['+' | '-'] => Number.exp_sign [*] when is_digit? => Number.exp [_] => STUCK end
            [Number.exp_sign] => c match [*] when is_digit? => Number.exp [_] => STUCK end
            [Number.exp] => c match [*] when is_digit? => Number.exp [_] => STUCK end
            [_] => STUCK
        end
    end
end
```

Worth keeping: draw the states first. The program is then the drawing, line by line.

</details>

## Step 2: a whole text

To read a text is to take a step for each character, from the start on. Then the text is over, and
the question is: may it end here? `12` may, `12e` may not. A state where it may end *accepts*. Here
each such state also knows what was read.

`run` shall not be for numbers only, since a second machine follows. So it gets the *address*
of the word for a step: `&number_step`. `state c step call` calls the word that is there.

### To do

<!-- exercise: run -->

`run` shall leave the state at the end of the text, or `STUCK`. `number_label` shall leave
`integer`, `decimal` or `scientific` for the states in which a number may end, and an empty string
for the others.

```l2 start
#run [*, s:str | step:WordAddr] -> [* | state:int]
# The state a machine is in after the text, from state 0 on, or STUCK.
word run let s:str step in 0 end end

#number_label [* | state:int] -> [*, label:str]
# What was read when the text ends in the state, "" when it may not end there.
word number_label drop "" end
```

```l2 tests
import test.sl

test-each "numbers"
    ( "42" "integer" ) ( "-7" "integer" ) ( "0" "integer" ) ( "3.25" "decimal" ) ( ".5" "decimal" ) ( "-.5" "decimal" ) ( "3." "decimal" )
    ( "6.02e23" "scientific" ) ( "1e-9" "scientific" ) ( "1E5" "scientific" )
    let text:str want:str in text &number_step run number_label want assert-str= end
end

test-each "none"
    ( "" ) ( "-" ) ( "." ) ( "1e" ) ( "1e-" ) ( "+." ) ( "12x" ) ( "x12" ) ( "1.2.3" ) ( "1 2" ) ( "--1" )
    let text:str in text &number_step run number_label "" assert-str= end
end

test "the state"
    "12" &number_step run Number.int assert= "1x2" &number_step run STUCK assert=
    "" &number_step run Number.start assert=
end
```

<details>
<summary>Hints</summary>

1. `0 let s:str step state in`, and a loop `s.len for i in`.
2. `state s.ptr i + c@ step call state!` is a step.
3. When the machine is stuck it does not go on: `state STUCK == if STUCK ret end`.
4. In `number_label` three lines have a text, and `[_] => ""` is the rest.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#run [*, s:str | step:WordAddr] -> [* | state:int]
# The state a machine is in after the text, from state 0 on, or STUCK.
word run
    0
    let s:str step state in
        s.len for i in
            state s.ptr i + c@ step call state!
            state STUCK == if STUCK ret end
        end
        state
    end
end

#number_label [* | state:int] -> [*, label:str]
# What was read when the text ends in the state, "" when it may not end there.
word number_label
    match
        [Number.int] => "integer"
        [Number.frac] => "decimal"
        [Number.exp] => "scientific"
        [_] => ""
    end
end
```

Worth keeping: not each text that has begun well has also ended well. Ask at the end, too.

</details>

## Step 3: a second machine

A time of day goes from `0:00` to `23:59`. The hour has one or two digits. Is `2` followed by `4`
right? No: after a 2 only 0 to 3 may come. After a 0 or a 1 every digit may. So the first digit
decides what the second can be, and the machine has to remember it, as a state.

```
start    0 1 to h01    2 to h2    3-9 to h1
h01      0-9 to h1     : to m
h2       0-3 to h1     : to m
h1                     : to m
m        0-5 to m1
m1       0-9 to m2
m2
```

### To do

<!-- exercise: clock -->

Write `clock_step` and `clock_label`. Only in `m2` a time may end. Its label is `time`.

```l2 start
enum Clock start h01 h2 h1 m m1 m2 end

#clock_step [*, state:int | c:byte] -> [* | state:int]
# The machine for a time of day, one character further.
word clock_step 2drop STUCK end

#clock_label [* | state:int] -> [*, label:str]
word clock_label drop "" end
```

```l2 tests
import test.sl

test-each "times" ( "0:00" ) ( "7:45" ) ( "07:45" ) ( "19:07" ) ( "20:00" ) ( "23:59" ) ( "2:30" ) ( "9:59" )
    let text:str in text &clock_step run clock_label "time" assert-str= end
end

test-each "none" ( "" ) ( "24:00" ) ( "12:60" ) ( "30:00" ) ( "123:00" ) ( "7" ) ( "7:" ) ( "7:4" ) ( "7:455" ) ( ":30" ) ( "7.45" )
    let text:str in text &clock_step run clock_label "" assert-str= end
end
```

<details>
<summary>Hints</summary>

1. The start: `['0' | '1'] => Clock.h01 ['2'] => Clock.h2 [*] when is_digit? => Clock.h1`. The first
   line that fits is taken, so the last one is for 3 to 9.
2. After `m2` nothing may come, and it needs no line of its own: `[_] => STUCK` is there for it.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#clock_step [*, state:int | c:byte] -> [* | state:int]
# The machine for a time of day, one character further.
word clock_step
    let state c in
        state
        match
            [Clock.start] =>
                c match ['0' | '1'] => Clock.h01 ['2'] => Clock.h2 [*] when is_digit? => Clock.h1 [_] => STUCK end
            [Clock.h01] => c match [*] when is_digit? => Clock.h1 [':'] => Clock.m [_] => STUCK end
            [Clock.h2] => c match ['0' | '1' | '2' | '3'] => Clock.h1 [':'] => Clock.m [_] => STUCK end
            [Clock.h1] => c match [':'] => Clock.m [_] => STUCK end
            [Clock.m] => c match ['0' | '1' | '2' | '3' | '4' | '5'] => Clock.m1 [_] => STUCK end
            [Clock.m1] => c match [*] when is_digit? => Clock.m2 [_] => STUCK end
            [_] => STUCK
        end
    end
end

#clock_label [* | state:int] -> [*, label:str]
word clock_label match [Clock.m2] => "time" [_] => "" end end
```

Worth keeping: what a machine must remember is a state. Two states that go on in the same way are one.

</details>

## Step 4: watch it

When a machine does not do what it should, one wants to see its way. An enum knows the names of its
values: `Number.name` leaves the name of a state, and an empty string for a number that is none.

A name in L2's enums has no hyphen. For the reader `exp-start` looks better, so the `_` in it is
printed as `-`. (`Number.name` wants a `Number`, not any `int`. `state as Number` says that it is
one.)

### To do

<!-- exercise: trace -->

`trace` shall print a text and all the states the number machine goes through, one line, up to the
end or to `stuck`. `main` traces `-1.5e3` and `12x`:

```l2 start
#print_state [* | state:int] -> [*]
# The state's name, with - for _, or `stuck`.
word print_state drop end

#trace [*, s:str] -> [*]
# The states the number machine goes through on the text.
word trace 2drop end
```

```output
-1.5e3: start -> signed -> int -> frac -> frac -> exp-start -> exp
12x: start -> int -> int -> stuck
```

<details>
<summary>Hints</summary>

1. `print_state`: for `STUCK` it is `"stuck" write_buf`. Else
   `state as Number Number.name "_" "-" replace` makes a new string; print it and free it.
2. `trace` is `run` with something to print in the loop: `" -> " write_buf state print_state`.
3. The first state is printed before the loop. After `stuck` comes nothing more: `break`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#print_state [* | state:int] -> [*]
# The state's name, with - for _, or `stuck`.
word print_state
    let state in
        state STUCK == if "stuck" write_buf ret end
        state as Number Number.name "_" "-" replace
        let name:str in name write_buf name str_free end
    end
end

#trace [*, s:str] -> [*]
# The states the number machine goes through on the text.
word trace
    Number.start
    let s:str state in
        s write_buf ": " write_buf state print_state
        s.len for i in
            state s.ptr i + c@ number_step state!
            " -> " write_buf state print_state
            state STUCK == if break end
        end
        cr
    end
end

word main
    "-1.5e3" trace
    "12x" trace
    0
end
```

Worth keeping: a machine is easy to watch, since all it knows is one word.

</details>

## Step 5: a machine is a table

A step asks one question after the other: which state, which character? But there are only 8 states
and 256 characters. One can ask `number_step` for each pair beforehand and write down the answers, a
byte each. After that a step is one look: at place `state 256 * c +`.

And the machine is then data. The same loop runs any of them. It can be written to a file, or be
made by another program.

### To do

<!-- exercise: table -->

`table_new` shall make the table of a machine from its step and the number of its states. `STUCK`
does not fit into a byte, and is written as 255. `table_run` shall do what `run` does, with a table.

```l2 start
const TABLE_STUCK 255

#table_new [*, step:WordAddr | states:int] -> [* | table:ptr]
# The machine as a table, on the heap: for each state 256 bytes, the next state
# for each character.
word table_new nip 256 * halloc end

#table_run [*, s:str | table:ptr] -> [* | state:int]
# What run leaves, by the table.
word table_run drop 2drop 0 end
```

```l2 tests
import test.sl

test "what is in it"
    &number_step Number.count table_new let table in
        table Number.start 256 * + '7' + c@ Number.int assert=
        table Number.exp 256 * + '7' + c@ Number.exp assert=
        table Number.exp 256 * + 255 + c@ 255 assert=
        table 0 + c@ 255 assert=
        table hfree
    end
end

test-each "both say the same"
    ( "" ) ( "42" ) ( "-3.5" ) ( "1e-9" ) ( "1e" ) ( "12x3" ) ( "é" ) ( "7:45" ) ( "23:59" ) ( "24:00" )
    &number_step Number.count table_new &clock_step Clock.count table_new
    let text:str number clock in
        text number table_run text &number_step run assert=
        text clock table_run text &clock_step run assert=
        number hfree clock hfree
    end
end
```

<details>
<summary>Hints</summary>

1. Two loops: `states for s in 256 for c in`. Then `s c step call` is the next state.
2. `next STUCK == if TABLE_STUCK else next end` is what `c!` stores at `table s 256 * + c +`.
3. `table_run` is `run` with `table state 256 * + s.ptr i + c@ + c@` for the step.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#table_new [*, step:WordAddr | states:int] -> [* | table:ptr]
# The machine as a table, on the heap: for each state 256 bytes, the next state
# for each character.
word table_new
    dup 256 * halloc
    let step states table in
        states for s in
            256 for c in
                s c step call
                let next in
                    table s 256 * + c + next STUCK == if TABLE_STUCK else next end c!
                end
            end
        end
        table
    end
end

#table_run [*, s:str | table:ptr] -> [* | state:int]
# What run leaves, by the table.
word table_run
    0
    let s:str table state in
        s.len for i in
            table state 256 * + s.ptr i + c@ + c@ state!
            state TABLE_STUCK == if STUCK ret end
        end
        state
    end
end
```

Worth keeping: when there are few questions, ask them all once and keep the answers.

</details>

## Step 6: the program

Now both machines look at each text. `classify` prints the text in 9 columns, and then `number: `
and the label, or `clock: ` and the label, or `rejected`.

`main` makes the two tables and hands them on. `run` is not needed for that any more. It stays as
what the tables are checked against.

### To do

<!-- exercise: program -->

Write `classify`, and in `main` the list of texts, the two traces from before, and a line about the
tables:

```l2 start
#classify [*, s:str, number:ptr | clock:ptr] -> [*]
# The text and what it is by the two tables: a number or a time, or neither.
word classify 2drop 2drop end
```

```output
42       number: integer
-7       number: integer
3.25     number: decimal
.5       number: decimal
6.02e23  number: scientific
1e-9     number: scientific
1e       rejected
+.       rejected
0:00     clock: time
7:45     clock: time
23:59    clock: time
24:00    rejected
12:60    rejected

-1.5e3: start -> signed -> int -> frac -> frac -> exp-start -> exp
12x: start -> int -> int -> stuck
tables: number 8 states, clock 7 states (2048 and 1792 bytes)
```

<details>
<summary>Hints</summary>

1. `s "%-9s" printf` prints a string and fills it up to 9.
2. `s number table_run number_label let kind:str in`, and it is a number when `kind.len` is not 0.
3. The texts can be one string: `"42 -7 3.25" split_ws let texts in`, and then
   `texts strlist_foreach number clock classify end`.
4. The last line: `Number.count Clock.count over 256 * over 256 *` leaves its four numbers.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#classify [*, s:str, number:ptr | clock:ptr] -> [*]
# The text and what it is by the two tables: a number or a time, or neither.
word classify
    let s:str number clock in
        s "%-9s" printf
        s number table_run number_label s clock table_run clock_label
        let kind:str time:str in
            kind.len if "number: " write_buf kind puts
            elif time.len if "clock: " write_buf time puts
            else "rejected" puts
            end
        end
    end
end

word main
    &number_step Number.count table_new &clock_step Clock.count table_new
    let number clock in
        "42 -7 3.25 .5 6.02e23 1e-9 1e +. 0:00 7:45 23:59 24:00 12:60" split_ws
        let texts in
            texts strlist_foreach number clock classify end
            texts strlist_free
        end
        number hfree clock hfree
    end
    cr
    "-1.5e3" trace
    "12x" trace
    Number.count Clock.count over 256 * over 256 *
    "tables: number %d states, clock %d states (%d and %d bytes)\n" printf
    0
end
```

Worth keeping: `Number.count` grows with the enum. A number that can be asked for should not be written down.

</details>

## The program is done

[examples/state_machine.sl](../../examples/state_machine.sl) prints the same, but there a machine is
*described*:

```
machine clock
    class 0-1 "01"
    ...
    state start   0-1 -> h01   2 -> h2   0-9 -> h1
```

`machine` is a word that the compiler runs. It reads the description and works out the table while
the program is compiled, so nothing is left to do at the start. How such a word is made is in
[A language of your own](../tutorials/ct_dsl.md).

What you could add:

- The machine for a date, `2026-12-24`, or for a number with `_` between the digits.
- The machine for a comment in C, `/* ... */`. It needs four states.
- A word that finds the longest number at the start of a text: remember the last state that accepted.
- A table that is one row for all characters that behave alike.
