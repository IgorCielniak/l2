# Control flow and locals

This tutorial builds a small bank ledger. It reads commands such as
`deposit 100` from standard input, keeps a balance and a history, and reports
bad lines. On the way it shows how L2 decides (`if`, `elif`, `match`), repeats
(`for`, `while`, `begin`), names values (`let`), leaves early (`ret`, `?ret`)
and cleans up (`defer`).

The whole program is [examples/tutorials/ledger.sl](../../examples/tutorials/ledger.sl).
You should know the basics of [getting_started.md](getting_started.md): the
stack, words, strings as two cells.

Every example here is a complete program. Save it as `x.sl` and run it with
`l2 run x.sl`.

## Deciding: `if`, `elif` and `else`

`if` pops a cell. When it is not zero, the code after `if` runs. When it is
zero, the code after `else` runs, if there is an `else`. `end` closes the block.

`elif` adds another test to the same chain. Its condition is ordinary code
written between `elif` and the next `if`. One `end` closes the whole chain.

The ledger has a number for each thing that can go wrong, and makes a message of it this way:

```l2
import stdlib.sl

const E_COMMAND -1001
const E_NUMBER -1002
const E_FUNDS -1003

[* | code:int] -> [* | text:str]
word error-text
  dup E_COMMAND == if drop "unknown command"
  elif dup E_NUMBER == if drop "not a positive number"
  elif dup E_FUNDS == if drop "not enough money"
  else drop "error"
  end
end

word main
  -1002 error-text puts
  -1003 error-text puts
  -9 error-text puts
  0
end
```

```output
not a positive number
not enough money
error
```

Each branch starts with `drop`: the test used a copy of the code (`dup`), and
the branch throws the original away before it pushes its string. Every branch
leaves the same thing on the stack, a string. The compiler checks this: a
branch that leaves a different number of cells is an error.

`const NAME VALUE` gives a number a name. The name is replaced by the number
where it is used.

### Try it: two prices

<!-- exercise: ticket -->

A ticket costs 5 for everyone under 18 and 10 for all others. `ticket` gets the age and
shall leave the price.

```l2 start
import stdlib.sl

[* | age:int] -> [* | price:int]
word ticket
  18 < if
    5
  end
end
```

```l2 tests
import test.sl

test "a child of 7 pays 5"
  7 ticket 5 assert=
end

test "at 40 it is 10"
  40 ticket 10 assert=
end

test "at 18 it is 10 already"
  18 ticket 10 assert=
end
```

<details>
<summary>Hints</summary>

1. For an age of 40 the `if` does nothing, and so no price is left. What belongs between
   the 5 and the `end`?
2. `else` starts the other branch. Both branches leave one number.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl

[* | age:int] -> [* | price:int]
word ticket
  18 < if
    5
  else
    10
  end
end
```

Worth keeping: Both branches of an `if` leave the same number of cells.

</details>

### Try it: three cases

<!-- exercise: water -->

`water` gets a temperature and shall leave a string: "ice" below 0, "steam" from 100 on,
and "water" in between. One case is still missing.

```l2 start
import stdlib.sl

[* | degrees:int] -> [* | s:str]
word water
  dup 0 < if drop "ice"
  else drop "water"
  end
end
```

```l2 tests
import test.sl

test "-5 is ice"
  -5 water "ice" assert-str=
end

test "20 is water"
  20 water "water" assert-str=
end

test "100 is steam"
  100 water "steam" assert-str=
end
```

<details>
<summary>Hints</summary>

1. Add an `elif` between the two branches. Its test comes after the word `elif`, and an
   `if` after the test.
2. The test needs a copy of the number, as the first one does: `dup 100 >=`. The branch
   then throws the number away before it leaves its string.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl

[* | degrees:int] -> [* | s:str]
word water
  dup 0 < if drop "ice"
  elif dup 100 >= if drop "steam"
  else drop "water"
  end
end
```

Worth keeping: Test the cases from one end to the other. Then each `elif` needs only one
comparison.

</details>

## Only when it matters: `and-if` and `or-if`

`and` joins two conditions, but both are computed first. Often the second one is only safe
when the first holds: there is no first letter in an empty text. `and-if` from
`lang/short_circuit.sl` computes the second one only then:

```l2
import stdlib.sl
import lang/short_circuit.sl

[* | s:str] -> [* | yes:bool]
word order?
  let s:str in
    s.len 0 > and-if s.ptr u8@ '/' == end
  end
end

word main
  "/quit" order? puti
  "hello" order? puti
  "" order? puti cr
  0
end
```

```output
100
```

When the cell before `and-if` is 0, the result is 0 and the code up to `end` does not run.
Otherwise that code runs and leaves the result. `or-if` is the other way round: a cell that
is not 0 gives 1 at once, and only a 0 runs the code.

The `end` closes the condition, so it comes before the `if` that tests it:
`a and-if b end if ... end`.

A pointer that is 0 is the same trap: `n 0 != n.value@ 2 == and` reads through `n` even when
it is 0. The compiler sees that one and warns (`warning-null-read`), with `and-if` as the fix.

### Try it: safe to divide

<!-- exercise: fits -->

`fits?` gets a sum and a number of people. It shall leave 1 when the sum can be divided
among them with nothing left over, and 0 when it cannot, or when there are no people. It works, but
for 0 people it crashes.

```l2 start
import stdlib.sl
import lang/short_circuit.sl

[*, sum:int | people:int] -> [* | yes:bool]
word fits?
  let sum people in
    people 0 > sum people % 0 == and
  end
end
```

```l2 tests
import test.sl

test "12 among 4"
  12 4 fits? 1 assert=
end

test "13 among 4"
  13 4 fits? 0 assert=
end

test "nobody is there"
  12 0 fits? 0 assert=
end
```

<details>
<summary>Hints</summary>

1. `%` by 0 crashes, and `and` is too late to stop it: both sides ran already.
2. Put `and-if` right after the first condition, and `end` where the `and` is.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import lang/short_circuit.sl

[*, sum:int | people:int] -> [* | yes:bool]
word fits?
  let sum people in
    people 0 > and-if sum people % 0 == end
  end
end
```

Worth keeping: Write the condition that makes the other one safe first, then `and-if`.

</details>

## Choosing by value: `match`

When a word compares one value with many constants, `match` is shorter. It
pops the value and runs the first clause whose pattern fits. `[_]` is the
default and must come last. So the ledger's `error-text` is:

```l2
import stdlib.sl

const E_COMMAND -1001
const E_NUMBER -1002
const E_FUNDS -1003

[* | code:int] -> [* | text:str]
word error-text
  match
    [E_COMMAND] => "unknown command"
    [E_NUMBER] => "not a positive number"
    [E_FUNDS] => "not enough money"
    [_] => "error"
  end
end

# Whether the command changes the balance.
[* | command:str] -> [* | yes:bool]
word changes?
  match
    ["deposit"] => 1
    ["withdraw" | "take"] => 1
    [_] => 0
  end
end

word main
  -1003 error-text puts
  "take" changes? puti cr
  "history" changes? puti cr
  0
end
```

```output
not enough money
1
0
```

A match on strings compares their bytes, and `|` stands between patterns that share a clause.

Numbers match too: `[0]`, `[1 | 2 | 3]`, a range `[10..20]` or `['0'..'9']`, or a guard,
`[*] when 100 > => ...`. See [the reference](../reference/control.md#match-in-runtime-code).

### Try it: the days of a month

<!-- exercise: days -->

`days` gets the number of a month and shall leave how many days it has: 30 in April,
June, September and November (4, 6, 9, 11), 28 in February, else 31. (No leap years.)

```l2 start
import stdlib.sl

[* | month:int] -> [* | n:int]
word days
  match
    [2] => 28
    [_] => 31
  end
end
```

```l2 tests
import test.sl

test "January has 31"
  1 days 31 assert=
end

test "February has 28"
  2 days 28 assert=
end

test-each "these have 30" ( 4 ) ( 6 ) ( 9 ) ( 11 )
  days 30 assert=
end

test "December has 31"
  12 days 31 assert=
end
```

<details>
<summary>Hints</summary>

1. One more clause does it. It must stand before `[_]`, which fits everything.
2. A pattern can hold several values with `|` between them, as in the example
   `["withdraw" | "take"]`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl

[* | month:int] -> [* | n:int]
word days
  match
    [2] => 28
    [4 | 6 | 9 | 11] => 30
    [_] => 31
  end
end
```

Worth keeping: `[4 | 6 | 9 | 11] => 30` is one clause for several values.

</details>

A clause often needs the value itself. `match` has dropped it, but with `lang/match_name.sl` a clause
can give it a name, after the pattern:

```l2
import stdlib.sl
import lang/match_name.sl

[* | amount:int] -> [* | fee:int]
word fee
  match
    [0..99 n] => n 10 /
    [* n] when n 1000 > => 50
    [_ n] => n 20 /
  end
end

word main
  50 fee puti cr
  400 fee puti cr
  5000 fee puti cr
  0
end
```

```output
5
20
50
```

`n` is the value in the clause's code and in its guard. A guard with a name takes nothing from
the stack.

And with `lang/match_pattern.sl` a clause can test more than equality: `[starts "GET "] =>`,
`[above 100] =>`, or a pattern of your own (see
[Patterns of your own](../reference/control.md#patterns-of-your-own-in-a-match)).

### Try it: one hex digit

<!-- exercise: hex-value -->

`hex-value` gets a character and shall leave what it is worth as a hex digit: 0 to 9 for
`'0'` to `'9'`, 10 to 15 for `'a'` to `'f'`, and -1 for all others. The letters are missing.

```l2 start
import stdlib.sl
import lang/match_name.sl

[* | c:int] -> [* | n:int]
word hex-value
  match
    ['0'..'9' c] => c '0' -
    [_] => -1
  end
end
```

```l2 tests
import test.sl

test "digits"
  '0' hex-value 0 assert=
  '9' hex-value 9 assert=
end

test "letters"
  'a' hex-value 10 assert=
  'f' hex-value 15 assert=
end

test "no digit"
  'g' hex-value -1 assert=
  '-' hex-value -1 assert=
end
```

<details>
<summary>Hints</summary>

1. The new clause is like the first one, with the range `'a'..'f'`. It goes before `[_]`.
2. `c 'a' -` is 0 for `'a'`. It shall be 10.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import lang/match_name.sl

[* | c:int] -> [* | n:int]
word hex-value
  match
    ['0'..'9' c] => c '0' -
    ['a'..'f' c] => c 'a' - 10 +
    [_] => -1
  end
end
```

Worth keeping: A name after the pattern saves the `dup` before the `match` and the `drop` in
the other clauses.

</details>

## One of several: `is?`

Often you only ask whether a value is one of some. `is?` (`lang/is.sl`) takes the value and
leaves 1 or 0. Between its brackets stands what a clause of `match` has:

```l2
import stdlib.sl
import lang/is.sl

[* | c:int] -> [* | yes:bool]
word vowel? is? ['a' | 'e' | 'i' | 'o' | 'u'] end

word main
  'e' vowel? puti 'f' vowel? puti cr
  15 is? [10..19] if "in the teens" puts end
  "no" is? ["no" | "never"] if "refused" puts end
  0
end
```

```output
10
in the teens
refused
```

### Try it: may it stand in a name?

<!-- exercise: name-char -->

`name-char?` gets a character. It shall leave 1 for a small letter, a digit and `'_'`, else 0. Only
small letters are there.

```l2 start
import stdlib.sl
import lang/is.sl

[* | c:int] -> [* | yes:bool]
word name-char? is? ['a'..'z'] end
```

```l2 tests
import test.sl

test "letters"
  'a' name-char? 1 assert=
  'z' name-char? 1 assert=
end

test "digits and the underscore"
  '0' name-char? 1 assert=
  '9' name-char? 1 assert=
  '_' name-char? 1 assert=
end

test "no others"
  ' ' name-char? 0 assert=
  'A' name-char? 0 assert=
end
```

<details>
<summary>Hints</summary>

1. A `|` stands between two elements.
2. The digits are a range too: `'0'..'9'`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import lang/is.sl

[* | c:int] -> [* | yes:bool]
word name-char? is? ['a'..'z' | '0'..'9' | '_'] end
```

Worth keeping: `is?` leaves yes or no, `match` runs code. Take `is?` when that is all you want.

</details>

## Naming values: `let`

Stack code gets hard to read when a word juggles three or four values. `let`
takes values off the stack and gives them names. The last name gets the top of
the stack. Inside the block a name pushes its value. `NAME!` gives it a new
value, `NAME+!` adds to it and `NAME-!` subtracts from it: `3 n+!` is `n 3 + n!`, and
`3 n-!` is `n 3 - n!`:

```l2
import stdlib.sl

[*, a:int, b:int | c:int] -> [* | avg:int]
word average
  let a b c in
    a b + c + 3 /
  end
end

[* | n:int] -> [*]
word count-down
  let n in
    while n 0 > do
      n puti ' ' putc
      1 n-!
    end
    cr
  end
end

word main
  3 4 8 average puti cr
  5 count-down
  0
end
```

```output
5
5 4 3 2 1 
```

`putc` prints one character. A name can have a type after a colon. `str` takes two cells, the
address and the length of a string. `s` pushes both, and `s.ptr` and `s.len`
push one each:

```l2
import stdlib.sl

word main
  "hello" let s:str in
    s puts
    s.len puti cr
    s.ptr u8@ putc cr
  end
  0
end
```

```output
hello
5
h
```

Most names need no type: the compiler knows it from the value. Where it does not, you say it,
as with `h:List(int)` or `p:Point` for a struct of yours ([structs.md](structs.md)).

Sometimes another word shall write a result into your local. It needs to know where the local
is: `&x` is the address of `x`. The word stores with `!`, and `x` has the new value:

```l2
import stdlib.sl

# n / 2 into result, what is left over into rest.
[*, n:int, result:ptr | rest:ptr] -> [*]
word half
  let n result rest in
    result n 2 / !
    rest n 2 % !
  end
end

word main
  0 0 let r left in
    7 &r &left half
    r puti cr
    left puti cr
  end
  0
end
```

```output
3
1
```

The address is good until the block's `end`.

### Try it: names in order

<!-- exercise: price -->

`each count off price` shall leave what COUNT things cost at EACH, less OFF.

This time there is no word yet, only the effect, that says what it takes and leaves. Write
it all, from `word` to `end`.

```l2 start
import stdlib.sl

[*, each:int, count:int | off:int] -> [* | sum:int]
```

```l2 tests
import test.sl

test "3 at 20 each, 5 off"
  20 3 5 price 55 assert=
end

test "1 at 8, nothing off"
  8 1 0 price 8 assert=
end
```

<details>
<summary>Hints</summary>

1. Begin with `word price` and end with `end`. Three values are easier with names: `let ... in`,
   and one more `end`.
2. The names stand in the order of the stack, the deepest first: `let each count off in`.
   Then multiply two of them, and take the third away.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl

[*, each:int, count:int | off:int] -> [* | sum:int]
word price
  let each count off in
    each count * off -
  end
end
```

Worth keeping: The names of a `let` stand in the order of the effect: the last one
is the top of the stack.

</details>

## Repeating: `for`, `while` and `begin`

`N for BODY end` runs the body N times. `N for i in BODY end` also names the
index: `i` pushes 0, 1, ..., N - 1. `A B range i in BODY end` counts from A up to B - 1:

```l2
import stdlib.sl
import arr.sl

word main
  3 for "la " write_buf end cr
  5 for i in i i * puti ' ' putc end cr
  7 10 range n in n puti ' ' putc end cr
  0
end
```

```output
la la la 
0 1 4 9 16 
7 8 9 
```

To go through a list, do not count. `foreach` gives the body each element, and with a name
before `in` the index too. The ledger keeps its history in an array that grows, of
`dyn_arr.sl`, and prints it this way:

```l2
import stdlib.sl
import dyn_arr.sl

word main
  4 da_new 100 da_push 250 da_push -80 da_push
  let h in
    h foreach i in i 1 + puti ": " write_buf puti cr end
    h da_free
  end
  0
end
```

```output
1: 100
2: 250
3: -80
```

It goes over `[ 1 2 3 ]` lists, arrays, lists of strings, maps, sets and the lines of a file
too: [containers.md](containers.md#an-array-that-grows) has more.

`while COND do BODY end` tests before each run. `begin BODY again` runs for ever,
until a `break`, a `ret` or an `exit`. `break` leaves the innermost loop and
`continue` starts its next run:

```l2
import stdlib.sl

word main
  # the first power of two above 1000
  1 while dup 1000 <= do 2 * end puti cr
  # the odd numbers below 10
  10 for i in
    i 2 % 0 == if continue end
    i puti ' ' putc
  end cr
  # count until 5, then stop
  0 begin 1 + dup 5 == if break end again puti cr
  0
end
```

```output
1024
1 3 5 7 9 
5
```

`for` without a name counts down: `r@` reads its counter, which goes from N to
1. Prefer a named index. It is clearer and it keeps working when the loop body
uses the return stack.

### Try it: a sum in a loop

<!-- exercise: sum-to -->

`sum-to` gets a number n and shall leave 1 + 2 + ... + n. The names are ready: `sum` begins
at 0.

```l2 start
import stdlib.sl

[* | n:int] -> [* | sum:int]
word sum-to
  0 let n sum in
    n for i in
      # your code goes here
    end
    sum
  end
end
```

```l2 tests
import test.sl

test "1 + 2 + 3 + 4 is 10"
  4 sum-to 10 assert=
end

test "up to 100 it is 5050"
  100 sum-to 5050 assert=
end

test "nothing to add is 0"
  0 sum-to 0 assert=
end
```

<details>
<summary>Hints</summary>

1. `i` goes from 0 to n - 1, so the number to add is `i 1 +`.
2. `NAME+!` adds what is on the stack to a local: push the number, then `sum+!`. The body
   then leaves the stack as it found it.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl

[* | n:int] -> [* | sum:int]
word sum-to
  0 let n sum in
    n for i in
      i 1 + sum+!
    end
    sum
  end
end
```

Worth keeping: `x sum+!` adds x to the local `sum`, as `sum x + sum!` does.

</details>

### Try it: until it is small enough

<!-- exercise: digits -->

How many digits has a number? Cut the last one off (divide by 10) until the number is
smaller than 10, and count the cuts. A number below 10 has one digit.

```l2 start
import stdlib.sl

[* | n:int] -> [* | count:int]
word digits
  1 let n count in
    # your code goes here
    count
  end
end
```

```l2 tests
import test.sl

test "7 has one digit"
  7 digits 1 assert=
end

test "10 has two"
  10 digits 2 assert=
end

test "123456 has six"
  123456 digits 6 assert=
end
```

<details>
<summary>Hints</summary>

1. You do not know the number of rounds before, so this is a `while`. When does it go on?
2. `while n 9 > do ... end`. Two things happen in the body: `n` becomes a tenth, and
   `count` becomes one more.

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

Worth keeping: A `while` tests before each round, so it may run no round at all.

</details>

## Leaving early: `ret` and `?ret`

`ret` returns from the word at once. The stack must hold what the word returns
at its other exits.

A word that can fail leaves an error on top of its results: 0 when all went well, else
a negative number. Its effect ends with `err:Err`. The ledger does the same: `amount`
leaves the amount and an error.

Two words leave such a word early. `E_NUMBER fail-ret` ends it with that error. `?ret`
takes the error of the word called before it: when it is 0, the word goes on, and when it
is not, the word ends with the same error. Both put the stack in order themselves: the
caller finds a 0 for each other result.

```l2
import stdlib.sl
import str.sl

const E_NUMBER -1002

# The positive number in the text.
[* | text:str] -> [*, n:int | err:Err]
word amount
  trim parse_int not if E_NUMBER fail-ret end
  dup 0 <= if E_NUMBER fail-ret end
  0
end

[* | text:str] -> [*, n:int | err:Err]
word double-amount
  amount ?ret
  2 *
  0
end

[* | text:str] -> [*]
word show-double
  double-amount let n err in
    err if "no positive number" puts else n puti cr end
  end
end

word main
  " 21 " show-double
  "ten" show-double
  "-5" show-double
  0
end
```

```output
42
no positive number
no positive number
```

`parse_int` is `[* | text:str] -> [*, value:int | ok:bool]`. It leaves a flag and no
error, as there is nothing more to tell: when `ok` is 0 the text was not a number. The
0 at the end of `amount` and `double-amount` is their error: there is none.

`?fail "MESSAGE"` is the same check for code that uses exceptions: it throws
an error with the code and the message. [errors.md](errors.md) has all of this.

### Try it: leave when you know

<!-- exercise: prime -->

A prime number has no divisor but 1 and itself. `prime?` shall leave 1 for a prime and 0
for any other number, from 2 on. It tries all numbers from 2 to n - 1. When one divides
n, the answer is known, and the word can leave at once.

```l2 start
import stdlib.sl

[* | n:int] -> [* | yes:bool]
word prime?
  let n in
    n for i in
      i 2 < if continue end
      # leave here with 0 when i divides n
    end
    1
  end
end
```

```l2 tests
import test.sl

test-each "is prime" ( 2 ) ( 3 ) ( 13 ) ( 97 )
  prime? 1 assert=
end

test-each "is not" ( 4 ) ( 15 ) ( 49 ) ( 91 )
  prime? 0 assert=
end
```

<details>
<summary>Hints</summary>

1. i divides n when the remainder of `n i %` is 0.
2. An `if` with two words in it: push the answer, then `ret`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl

[* | n:int] -> [* | yes:bool]
word prime?
  let n in
    n for i in
      i 2 < if continue end
      n i % 0 == if 0 ret end
    end
    1
  end
end
```

Worth keeping: A `ret` in a loop ends the whole word as soon as the answer is known.

</details>

## Cleaning up: `defer`

`defer BODY end` runs BODY when the scope it is in is left: the word, a `let`
block, or one run of a loop body. It runs at the `end`, at a `ret` or
`?ret`, at `break` and `continue`, and when an exception passes. Several defers
run in reverse order. Write the cleanup next to the thing it cleans up, and you
cannot forget it on an early return:

```l2
import stdlib.sl

[* | n:int] -> [*]
word work
  "open" puts
  defer "close" puts end
  dup 0 < if drop "bad input" puts ret end
  puti cr
end

word main
  5 work
  -1 work
  0
end
```

```output
open
5
close
open
bad input
close
```

A defer's body must leave the stack as it found it. So it cannot use a value
that is only on the stack. Put the value in a `let` first, then defer:

```l2
import stdlib.sl
import dyn_arr.sl

word main
  16 da_new
  let list in
    defer list da_free "freed" puts end
    list 7 da_push drop
    list da_len puti cr
  end
  0
end
```

```output
1
freed
```

### Try it: turn off the light

<!-- exercise: light -->

`visit` turns the light on and off again. But on a day with nothing to do it leaves early,
and the light stays on. Mend it with a `defer`, so that the light goes off on every way out.

```l2 start
import stdlib.sl

[* | jobs:int] -> [*]
word visit
  let jobs in
    "light on" puts
    jobs 0 == if "nothing to do" puts ret end
    jobs puti " jobs done" puts
    "light off" puts
  end
end

word main
  3 visit
  0 visit
  0
end
```

It shall print:

```output
light on
3 jobs done
light off
light on
nothing to do
light off
```

<details>
<summary>Hints</summary>

1. The `ret` jumps over the last line. A second "light off" before the `ret` would help
   here, but the next `ret` somebody writes would forget it again.
2. Move `"light off" puts` into a `defer ... end` right after the light was turned on. It
   runs whenever the word is left.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl

[* | jobs:int] -> [*]
word visit
  let jobs in
    "light on" puts
    defer "light off" puts end
    jobs 0 == if "nothing to do" puts ret end
    jobs puti " jobs done" puts
  end
end

word main
  3 visit
  0 visit
  0
end
```

Worth keeping: Write the `defer` right after what it undoes. Then no way out can miss it.

</details>

## The whole ledger

The main loop goes through the lines of a `bufio.sl` reader. Each line is handed to
`run-command`, which splits it at its first space with `str_cut`:

```l2
# docs:skip-check (a part of examples/tutorials/ledger.sl)
# Runs one line's command.
[* | line:str] -> [* | err:Err]
word run-command
  ' ' str_cut drop             # command, then the rest of the line
  let cmd:str arg:str in
    cmd match
      ["deposit"] => arg deposit
      ["withdraw"] => arg withdraw
      ["balance"] => "balance: " write_buf balance@ puti cr 0
      ["history"] => show-history 0
      [_] => E_COMMAND fail-ret
    end
  end
end
```

`main` reads the lines and counts the bad ones:

```l2
# docs:skip-check (a part of examples/tutorials/ledger.sl)
word main
  16 da_new history!
  defer history@ da_free end
  0 4096 br_new 0
  let reader number in
    defer reader br_free end
    reader foreach let line:str in
      1 number+!
      line skip? if continue end
      line run-command
      let err in
        err if
          "line " write_buf number puti ": " write_buf err error-text puts
          1 bad-lines+!
        end
      end
    end end
  end
  bad-lines@
end
```

`balance`, `history` and `bad-lines` are globals (`import lang/gvars.sl`).
`global balance` defines `balance@` (its value), `balance!` (store), `balance+!` (add),
`balance-!` (subtract) and `balance` (its address). The `continue` inside the `let` leaves the
block and starts the next line; the two defers still run at the end of `main`.

Run it on the sample input:

```bash
l2 run examples/tutorials/ledger.sl < examples/tutorials/ledger.stdin; echo "exit $?"
```

```text
balance: 270
line 7: not enough money
line 8: not a positive number
line 9: unknown command
1: 100
2: 250
3: -80
4: -70
4 entries
balance: 200
exit 3
```

The exit status is the value `main` leaves: here the number of bad lines.

## Exercises

1. Add a command `undo` that removes the last history entry and gives its
   amount back. Use `da_pop` (`[* | arr:List(a)] -> [*, arr:List(a) | a]`). An empty history is
   an error.
2. Write `clamp` (`[*, x:int, lo:int | hi:int] -> [* | y:int]`) with `let` and `elif`.
3. Write `first-negative` (`[* | xs:List(int)] -> [* | index:int]`): the index of the first
   negative number in an array, or -1. Use `foreach` with an index, and `ret`.

### Solutions

1. The new clause in `run-command` is `["undo"] => undo`, and:

```l2
# docs:skip-check (an addition to examples/tutorials/ledger.sl)
const E_EMPTY -1004

# Takes back the last entry.
[*] -> [* | err:Err]
word undo
  history@ da_len 0 == if E_EMPTY fail-ret end
  history@ da_pop nip balance-!
  0
end
```

2. and 3.:

```l2
import stdlib.sl
import dyn_arr.sl

[*, x:int, lo:int | hi:int] -> [* | y:int]
word clamp
  let x lo hi in
    x lo < if lo
    elif x hi > if hi
    else x
    end
  end
end

[* | xs:List(int)] -> [* | index:int]
word first-negative
  foreach i in 0 < if i ret end end
  -1
end

word main
  -5 0 10 clamp puti ' ' putc
  5 0 10 clamp puti ' ' putc
  50 0 10 clamp puti cr
  4 da_new 3 da_push 1 da_push -4 da_push
  dup first-negative puti cr
  da_free
  0
end
```

```output
0 5 10
2
```

## Next steps

- [mending.md](mending.md): small broken programs to mend, and how to find what is wrong.
- [memory.md](memory.md): where memory comes from, and how to give it back.
- [errors.md](errors.md): errors on top of the results, and exceptions.
- [The reference](../reference/control.md) has every control word.
