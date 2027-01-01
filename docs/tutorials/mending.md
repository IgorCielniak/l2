# Mending programs

Everybody writes programs that do not work at first. This tutorial has small ones that are broken, each
in a way that happens often. You mend them: first with what the compiler says, then where it says
nothing because the program is right as far as it can know, and does the wrong thing.

You need what [control_flow.md](control_flow.md) teaches: `if`, `while`, `for` and `let`.
[Finding bugs](debugging.md) goes on from here, with crashes, traces and the debugger.

## Read the message from the top

An error has a code, a place, and often what to do about it. Three habits save most of the time:

- Mend the *first* error and compile again. Those after it are often only its echo.
- Look at the mark under the line, then at the line before it. What is missing is often missing there.
- Read the `help` lines. They know what people write who come from other languages.

<!-- file: countdown.sl -->
```l2
# docs:skip-check (a deliberate error)
import stdlib.sl

word main
    3 let n in
        while n 0 > do
            n puti cr
            n--
        end
    end
    0
end
```

```bash
l2 run countdown.sl
```

```text
error[emission-unknown-word]: unknown word 'n--'
  --> /home/you/countdown.sl:8:13
    |
  8 |             n--
    |             ^^^
    |
    = help: `1 n-!` takes one from n

1 error(s) emitted
```

### Try it: a loop without an end

<!-- exercise: loop -->

`up_to` shall leave the sum of the numbers from 1 to `n`. It does not compile: the compiler knows
which word of the loop is not there.

```l2 start
import stdlib.sl

[* | n:int] -> [* | total:int]
word up_to
  0 let n total in
    while n 0 >
      n total+!
      1 n-!
    end
    total
  end
end
```

```l2 tests
import test.sl

test "1 + 2 + 3 + 4"
  4 up_to 10 assert=
end

test "nothing to add"
  0 up_to 0 assert=
end
```

<details>
<summary>Hints</summary>

1. The message names the loop and shows how one is written.
2. A `while` has its condition between `while` and a second word. Everything after that word
   is done in each round.
3. Write `do` at the end of the line with `while`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl

[* | n:int] -> [* | total:int]
word up_to
  0 let n total in
    while n 0 > do
      n total+!
      1 n-!
    end
    total
  end
end
```

Worth keeping: `while CONDITION do ... end`. The `do` is what looks at the condition.

</details>

## Count what is on the stack

A word promises with its effect what it takes and leaves. When it does something else, the
compiler says how many cells there are too many or too few, and where two ways through the word
meet with a different number:

<!-- file: bonus.sl -->
```l2
# docs:skip-check (a deliberate error)
import stdlib.sl

[* | points:int] -> [* | points:int]
word bonus
    dup 100 > if
        50
    end
end

word main
    120 bonus puti cr
    0
end
```

```bash
l2 run bonus.sl
```

```text
error[effect-wrong]: 'bonus' leaves the stack +1 on one path and +0 on another where they meet (line 8)
  --> /home/you/bonus.sl:4:1
    |
  4 | [* | points:int] -> [* | points:int]
    | ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

1 error(s) emitted
```

With more than 100 points the word leaves two cells, the points and a 50, otherwise one. An
`if` without an `else` has to leave as many cells as there were before it. Here a `+` is
missing. When you do not see it, write the stack beside each line, as a comment:

```l2
import stdlib.sl

[* | points:int] -> [* | points:int]
word bonus
    dup 100 > if    # points
        50 +        # points + 50
    end             # points, both ways
end

word main
    120 bonus puti cr
    0
end
```

```output
170
```

### Try it: one cell too many

<!-- exercise: branches -->

`next_even` shall leave the next even number after `n`: 8 after 7, and 8 after 6. One of its two
branches leaves more than the other. Write what is on the stack beside each line to find it.

```l2 start
import stdlib.sl

[* | n:int] -> [* | r:int]
word next_even
  dup 2 % if
    dup 1 +
  else
    2 +
  end
end
```

```l2 tests
import test.sl

test "after an odd number"
  7 next_even 8 assert=
end

test "after an even one"
  6 next_even 8 assert=
end
```

<details>
<summary>Hints</summary>

1. Before the `if` there is `n` and what is left of dividing it by 2. The `if` takes the
   second of these.
2. So each branch starts with `n` alone, and shall end with the result alone.
3. `dup 1 +` keeps the old `n` below the new number. Nobody needs it.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl

[* | n:int] -> [* | r:int]
word next_even
  dup 2 % if
    1 +
  else
    2 +
  end
end
```

Worth keeping: `if` takes the condition, so both of its branches begin with what was below it.

</details>

## First where, then what

`!` stores a value in memory. It takes the address first and the value on top of it. The other
way round is the most common mistake with it, and a bad one: the program writes to an address that
is no address.

<!-- file: score.sl -->
```l2
# docs:skip-check (a deliberate error)
import stdlib.sl
import lang/gvars.sl

global score

word main
    0 score !
    score @ puti cr
    0
end
```

```bash
l2 check score.sl
```

```text
error[warning-kinds]: address and value look swapped: '!' takes [addr value], but gets an int and a ptr: write `score 0 !` or `0 score!`
  --> /home/you/score.sl:8:13
    |
  8 |     0 score !
    |             ^

1 error(s) emitted
```

`score 0 !` is the right order. For a global there is also `score!`, which needs no order: it
takes the value only. `5 score+!` adds 5.

### Try it: the counter that crashes

<!-- exercise: counter -->

`hit` shall count one more hit. The program compiles with a warning and crashes when it runs.

```l2 start
import stdlib.sl
import lang/gvars.sl

global hits

[*] -> [*]
word hit hits @ 1 + hits ! end
```

```l2 tests
import test.sl

test "two hits"
  0 hits!
  hit hit
  hits @ 2 assert=
end
```

<details>
<summary>Hints</summary>

1. What is on the stack when `!` comes? The new number, and above it the address. `!` wants
   the address below.
2. You can begin with the address: `hits`, then the new number, then `!`.
3. Or leave the address out: `hits!` takes the number only, and `1 hits+!` does all of it.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import lang/gvars.sl

global hits

[*] -> [*]
word hit 1 hits+! end
```

Worth keeping: With `hits!`, `hits+!` and `hits-!` there is no order to get wrong.

</details>

## When the compiler says nothing

A program can be right in every way the compiler can see and give a wrong answer. Then do three
things, in this order:

1. Find the smallest input with a wrong answer: 0, 1, an empty text, two values.
2. Say what the answer should be, as a test. Now you know when you are done.
3. Look at the values on the way. `dump` prints the top of the stack and leaves it as it is.

Here `share` shall divide a sum among some people, and gives 0 to each:

```l2
import stdlib.sl
import debug.sl

[*, sum:int | people:int] -> [* | each:int]
word share
    let people sum in
        sum people 2 dump
        /
    end
end

word main
    60 4 share puti cr
    0
end
```

```output
60
4
0
```

`dump` prints the top cell first: the divisor is 60. The names in the `let` stand in the
wrong order. The *last* name gets the top of the stack, so it is `let sum people in`, in the same
order as in the effect above the word.

### Try it: the change is negative

<!-- exercise: names -->

`change` gets the price and what was paid, and shall leave the change. For a price of 7 and a
payment of 10 it leaves -3.

```l2 start
import stdlib.sl

[*, price:int | paid:int] -> [* | change:int]
word change
  let paid price in
    paid price -
  end
end
```

```l2 tests
import test.sl

test "7 paid with 10"
  7 10 change 3 assert=
end

test "paid exactly"
  5 5 change 0 assert=
end
```

<details>
<summary>Hints</summary>

1. The subtraction is right as it stands. What do its two names hold?
2. Compare the `let` with the effect above the word.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl

[*, price:int | paid:int] -> [* | change:int]
word change
  let price paid in
    paid price -
  end
end
```

Worth keeping: The names after `let` stand in the order of the effect: the last one is the
top of the stack.

</details>

### Try it: one too few

<!-- exercise: rounds -->

`up_to` is back, with a `for` this time, and for 4 it leaves 6. Ask the smallest inputs first: what
does it leave for 1?

```l2 start
import stdlib.sl

[* | n:int] -> [* | total:int]
word up_to
  0 let total in
    for i in
      i total+!
    end
    total
  end
end
```

```l2 tests
import test.sl

test "1 alone"
  1 up_to 1 assert=
end

test "1 + 2 + 3 + 4"
  4 up_to 10 assert=
end
```

<details>
<summary>Hints</summary>

1. For 1 the loop makes one round. What is `i` in it?
2. `for i in` counts from 0: in four rounds `i` is 0, 1, 2 and 3. The number of rounds is
   right, the numbers are not.
3. Add one more than `i`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl

[* | n:int] -> [* | total:int]
word up_to
  0 let total in
    for i in
      i 1 + total+!
    end
    total
  end
end
```

Worth keeping: `n for i in` makes `n` rounds, and `i` goes from 0 to `n` - 1.

</details>

### Try it: the number nobody tried

<!-- exercise: digits -->

`digits` counts the digits of a number that is not negative. It is right for 7, for 10 and for
1027. There is one number for which it is wrong. Find it and mend the word. The tests know it, but try to
find it before you run them.

```l2 start
import stdlib.sl

[* | n:int] -> [* | count:int]
word digits
  0 let n count in
    while n 0 > do
      n 10 / n!
      1 count+!
    end
    count
  end
end
```

```l2 tests
import test.sl

test "some numbers"
  7 digits 1 assert=
  10 digits 2 assert=
  1027 digits 4 assert=
end

test "the one nobody tried"
  0 digits 1 assert=
end
```

<details>
<summary>Hints</summary>

1. For which number does the loop make no round at all?
2. 0 has one digit. Every number has at least one.
3. Count the first digit before the loop, and let the loop go on while there is more than one
   digit left.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl

[* | n:int] -> [* | count:int]
word digits
  1 let n count in
    while n 9 > do
      n 10 / n!
      1 count+!
    end
    count
  end
end
```

Worth keeping: Try 0, 1 and the empty text first. Most mistakes that hide are there.

</details>

## Once more from the start

The shortest way out of a broken word is sometimes to write it again, now that you know what it
shall do, with the tests beside it.

### Try it: write it again

<!-- exercise: fit_in -->

Somebody's `fit_in` had four `swap`s and was wrong for half of all inputs. They threw it away. Only the
effect is left. It shall leave `n`, but never less than `low` and never more than `high`.

```l2 start
import stdlib.sl

[*, n:int, low:int | high:int] -> [* | r:int]
```

```l2 tests
import test.sl

test "in between it stays"
  5 1 10 fit_in 5 assert=
end

test "too small, too large"
  -3 1 10 fit_in 1 assert=
  99 1 10 fit_in 10 assert=
end

test "at the edges"
  1 1 10 fit_in 1 assert=
  10 1 10 fit_in 10 assert=
end
```

<details>
<summary>Hints</summary>

1. Three values: give them names with `let n low high in`.
2. There are three cases, so `if`, `elif` and `else`, and each leaves one value.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl

[*, n:int, low:int | high:int] -> [* | r:int]
word fit_in
  let n low high in
    n low < if low
    elif n high > if high
    else n end
  end
end
```

Worth keeping: When you need more than one `swap`, give the values names.

</details>

## Next steps

- [Strings](strings.md) goes on with the language.
- [Finding bugs](debugging.md): crashes, `--debug`, traces and the debugger, when a program is too
  large to see it all at once.
- [Testing](testing.md): tests of your own, as the ones in these exercises.
