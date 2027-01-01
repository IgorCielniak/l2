# Kinds: telling the compiler what a cell holds

This tutorial builds `till`, the till of a small cafe. It reads orders, prints a receipt and
adds the sales to a log file with C's stdio. A price, a count, a drink and an open file are all
just 64-bit cells, and it is easy to mix them up. *Kinds* give each of them a name of its own.
The compiler then tells you when you put one in the place of another. (A kind is the type of a
cell. The compiler's messages and this documentation use both words for the same thing.)

The whole program is [examples/tutorials/till.sl](../../examples/tutorials/till.sl). Read
[getting_started.md](getting_started.md) first, and [control_flow.md](control_flow.md) for
`let` and `match`.

## A mistake nobody sees

This word takes a user and an amount. Both are numbers:

<!-- file: charge1.sl -->

```l2
import stdlib.sl

[*, user:int | amount:int] -> [*]
word charge
  let user amount in "user " write_buf user puti " pays " write_buf amount puti cr end
end

word main
  1250 7 charge
  0
end
```

```output
user 1250 pays 7
```

User 7 had to pay 1250. The two cells came in the wrong order, and nobody noticed: the
program compiles without a word, and it runs.

## A kind of its own

`type NAME BASE` makes a new kind over another one. In an effect it stands where `int` stood.
`as` says which kind the value on top of the stack is:

<!-- file: charge2.sl -->

```l2
# docs:skip-check (it has a mistake on purpose)
import stdlib.sl

type User int
type Cents int

[*, user:User | amount:Cents] -> [*]
word charge
  let user amount in "user " write_buf user as int puti " pays " write_buf amount as int puti cr end
end

word main
  1250 as Cents 7 as User charge
  0
end
```

Now the compiler sees the mistake:

```bash
l2s charge2.sl -o charge2
```

```text
error[warning-kinds]: 'charge' takes user:User, but gets a Cents; write `as User` if it is one
  --> /home/you/charge2.sl:13:27
     |
  13 |   1250 as Cents 7 as User charge
     |                           ^^^^^^
error[warning-kinds]: 'charge' takes amount:Cents, but gets a User; write `as Cents` if it is one
  --> /home/you/charge2.sl:13:27
     |
  13 |   1250 as Cents 7 as User charge
     |                           ^^^^^^

2 error(s) emitted
```

Each error names the word that was called, the input that does not fit, and what it got
instead. Put the two in the right order, and the program builds.

`puti` prints an `int`. A `User` is none, so `charge` says `as int` before it. That is a word
more, and it is what tells you of a `1.5 puti` or of a printed address.

`--check` looks at a program without building it. It also makes errors of the warnings about
types, as the one for a `==` between a `User` and a `Cents`. Use it in your editor and in CI:

<!-- varies: charge2.sl -->

```bash
l2s --check charge2.sl > report.txt 2>&1 || echo "status $?"
tail -n 1 report.txt
```

```text
status 1
2 error(s) emitted
```

Kinds cost nothing. They make no code, and the program is the same one as without them.

### Try it: the right order

<!-- exercise: order -->

This program would charge user 1250 a sum of 7, so the compiler refuses it. Read what it
says, and mend `main`.

```l2 start
import stdlib.sl

type User int
type Cents int

[*, user:User | amount:Cents] -> [*]
word charge
  let user amount in "user " write_buf user as int puti " pays " write_buf amount as int puti cr end
end

word main
  1250 as Cents 7 as User charge
  0
end
```

It shall print:

```output
user 7 pays 1250
```

<details>
<summary>Hints</summary>

1. The kinds are right: 1250 are cents, and 7 is a user. `charge` wants them the other way
   round.
2. The effect of `charge` reads from left to right as you write the values: first
   the user, then the amount.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl

type User int
type Cents int

[*, user:User | amount:Cents] -> [*]
word charge
  let user amount in "user " write_buf user as int puti " pays " write_buf amount as int puti cr end
end

word main
  7 as User 1250 as Cents charge
  0
end
```

Worth keeping: two errors at one call mostly mean two values in the wrong order.

</details>

## What fits where

A cell of which the compiler does not know the kind fits everywhere. For the others the rules
are short:

- A number you write in the source fits every kind over `int`: `7 1250 charge` is fine.
- Any other `int` does not. Say what it is: `n as Cents`.
- A kind does not fit `int` either, and not another kind over `int`.
- `+`, `-`, comparisons and the other operators want two of the same kind, or a literal.
- `if` and `while` take every kind but a `float`.

```l2
import stdlib.sl

type Cents int

[* | c:Cents] -> [*]
word show
  let c in c 100 / as int puti '.' putc c 100 % let r in r 10 < if '0' putc end r as int puti end cr end
end

[*] -> [* | n:int]
word read-price 305 end

word main
  250 show                        # a literal
  read-price as Cents show        # an int from elsewhere
  read-price as Cents 95 + show   # Cents and a literal: Cents again
  0
end
```

```output
2.50
3.05
4.00
```

`as` checks nothing when the program runs, and it changes no bit of the value. It is your
word that the value is one. So write `as` in few places: where data enters the program,
and where you change one unit into another. If you find yourself writing `as` on every line,
the kind is too fine.

`till` multiplies a count and a price. That is such a change: three times 2.50 is 7.50, but the
compiler cannot know it. The word takes both as plain numbers, and gives the result its kind:

```l2
# docs:skip-check (a part of examples/tutorials/till.sl)
[*, n:Count, item:Item | e:Extra] -> [* | c:Cents]
word line-price
  extras-price swap price +       #: [*, n:Count | each:Cents]
  as int swap as int * as Cents
end
```

The comment that starts with `#:` is a *checkpoint*. It says what is on the stack at that place,
the top one last. The compiler checks it, the number of cells and their kinds. Write one
where you had to think about the stack: the next reader will have to think there too.

<!-- file: area.sl -->

```l2
# docs:skip-check (it has a mistake on purpose)
import stdlib.sl

[*, w:int | h:int] -> [*, area:int | edge:int]
word frame
  over over *         #: [*, w:int, h:int | area:int]
  -rot + 2 *          #: [* | edge:int]
end

word main 3 4 frame puti cr puti cr 0 end
```

```bash
l2s area.sl -o area
```

```text
warning[warning-stack-checkpoint]: the stack has 2 cells here, not 1: [*, int | int]
  --> /home/you/area.sl:7:23
    |
  7 |   -rot + 2 *          #: [* | edge:int]
    |                       ^^^^^^^^^^^^^^^^^

1 warning(s) emitted
[info] built area
```

The first checkpoint holds. The second one forgot `area`.

### Try it: a change of units

<!-- exercise: total --Werror -->

`total` shall leave the price of n cups. The compiler does not let you multiply a `Count`
and a `Cents`, and it is right: only you know that the result is a price. Tell it. There is
only the effect yet. Write the whole word.

```l2 start
import stdlib.sl

type Count int
type Cents int

[*, n:Count | each:Cents] -> [* | c:Cents]
```

```l2 tests
import test.sl

test "3 cups for 250"
  3 as Count 250 as Cents total as int 750 assert=
end

test "no cup"
  0 as Count 250 as Cents total as int 0 assert=
end
```

<details>
<summary>Hints</summary>

1. Take both as plain numbers with `as int`, multiply, and give the result its kind.
2. `as` looks at the top of the stack only. To reach the count, `swap` first.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl

type Count int
type Cents int

[*, n:Count | each:Cents] -> [* | c:Cents]
word total
  as int swap as int * as Cents
end
```

Worth keeping: `as` belongs where one unit becomes another, in a word of its own.

</details>

## Enums: one of a few

`enum` of `lang/enum.sl` names a few values. The enum's name is a kind too:

```l2
import stdlib.sl
import lang/enum.sl

enum Item coffee tea cake end

[* | item:Item] -> [* | cents:int]
word price
  match
    [Item.coffee] => 250
    [Item.tea] => 200
    [Item.cake] => 320
  end
end

word main
  Item.tea price puti cr
  Item.cake Item.name puts
  Item.count for i in i as Item Item.name write_buf ' ' putc end cr
  0
end
```

```output
200
cake
coffee tea cake 
```

`Item.name` gives the member's name, and `Item.count` how many there are. The loop's `i` is an
`int`, so it needs `as Item`. Here a literal does not help: `1 price` is an error, because
`Item.tea` says more than `1`.

`match` helps as well. When you add a member and forget a clause, the compiler tells you:

<!-- file: menu.sl -->

```l2
# docs:skip-check (it has a mistake on purpose)
import stdlib.sl
import lang/enum.sl

enum Item coffee tea cake juice end

[* | item:Item] -> [* | cents:int]
word price
  match
    [Item.coffee] => 250
    [Item.tea] => 200
    [Item.cake] => 320
  end
end

word main Item.tea price puti cr 0 end
```

```bash
l2s menu.sl -o menu
```

```text
warning[ct-warning-raised]: match on Item (line 9) has no clause for juice and no [_] clause
  --> /home/you/menu.sl:13:3
     |
  13 |   end
     |   ^^^

1 warning(s) emitted
[info] built menu
```

### Try it: something new on the menu

<!-- exercise: juice --Werror -->

The cafe sells juice now, for 280. The enum has it already. The compiler tells you which
word does not know it yet.

```l2 start
import stdlib.sl
import lang/enum.sl

enum Item coffee tea cake juice end

[* | item:Item] -> [* | cents:int]
word price
  match
    [Item.coffee] => 250
    [Item.tea] => 200
    [Item.cake] => 320
  end
end
```

```l2 tests
import test.sl

test "coffee costs 250"
  Item.coffee price 250 assert=
end

test "juice costs 280"
  Item.juice price 280 assert=
end
```

<details>
<summary>Hints</summary>

1. `price` has a clause for each item but one.
2. Add a line like the others: `[Item.juice] => 280`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import lang/enum.sl

enum Item coffee tea cake juice end

[* | item:Item] -> [* | cents:int]
word price
  match
    [Item.coffee] => 250
    [Item.tea] => 200
    [Item.cake] => 320
    [Item.juice] => 280
  end
end
```

Worth keeping: leave out `[_]` in a `match` over an enum. Then the compiler finds the clause
you forgot.

</details>

## Bits: any of a few

`bits` is an enum for things that go together. Its members are 1, 2, 4 and so on. `bor` puts
them together, and `band` asks for one:

```l2
import stdlib.sl
import lang/enum.sl

bits Extra milk sugar takeaway end

[* | e:Extra] -> [* | cents:int]
word extras-price
  let e in
    0
    e Extra.milk band if 30 + end
    e Extra.takeaway band if 20 + end
  end
end

word main
  Extra.milk Extra.takeaway bor
  let e in
    e Extra.name puts
    e extras-price puti cr
    e Extra.sugar band if "sugar" puts else "no sugar" puts end
  end
  0
end
```

```output
milk|takeaway
50
no sugar
```

What `bor` and `band` of two `Extra` leave is an `Extra` again. To compare an `Item` with an
`Extra` is a warning, and it is an error to pass one where the other is asked.

### Try it: neither milk nor sugar

<!-- exercise: plain -->

`plain?` shall leave 1 when an order has neither milk nor sugar, and 0 when it has one of
them or both. Whether it is a takeaway does not matter.

```l2 start
import stdlib.sl
import lang/enum.sl

bits Extra milk sugar takeaway end

[* | e:Extra] -> [* | yes:bool]
word plain?
  # your code goes here
end
```

```l2 tests
import test.sl

test "a takeaway is plain"
  Extra.takeaway plain? 1 assert=
end

test "one with milk is not"
  Extra.milk plain? 0 assert=
end

test "one with sugar to take away is not"
  Extra.sugar Extra.takeaway bor plain? 0 assert=
end

test "one with both is not"
  Extra.milk Extra.sugar bor plain? 0 assert=
end
```

<details>
<summary>Hints</summary>

1. `bor` puts milk and sugar together. `band` with that keeps only these two of the order.
2. When nothing is left, the order is plain. `0 ==` leaves 1 for that.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import lang/enum.sl

bits Extra milk sugar takeaway end

[* | e:Extra] -> [* | yes:bool]
word plain?
  Extra.milk Extra.sugar bor band 0 ==
end
```

Worth keeping: `a b bor band` asks for a and b at once: what is left is 0 when neither is there.

</details>

## Data from outside

The orders are text. Somewhere a word must turn a text into an `Item`, and this is the place
for `as`. After it, the rest of the program works with real items:

```l2
# docs:skip-check (a part of examples/tutorials/till.sl)
[* | name:str] -> [*, item:Item | ok:bool]
word item-named
  let name:str in
    Item.count for i in
      i as Item Item.name name streq if i as Item 1 ret end
    end
  end
  Item.coffee 0
end
```

`str` is a kind of two cells, an address and a length. `name:str` in an effect counts as two
inputs, and `let name:str` is one local for both. The word cannot leave a wrong item without
saying so: `ok` is 0 for a name that is not on the menu.

### Try it: from a text

<!-- exercise: season --Werror -->

`season-named` gets a text. It shall leave the season of that name and 1, or
`Season.spring` and 0 when there is none. The loop over all seasons is there.

```l2 start
import stdlib.sl
import str.sl
import lang/enum.sl

enum Season spring summer autumn winter end

[* | name:str] -> [*, s:Season | ok:bool]
word season-named
  let name:str in
    Season.count for i in
      # your code goes here
    end
  end
  Season.spring 0
end
```

```l2 tests
import test.sl

test "autumn is one"
  "autumn" season-named 1 assert=
  Season.name "autumn" assert-str=
end

test "monday is none"
  "monday" season-named 0 assert=
  drop
end
```

<details>
<summary>Hints</summary>

1. `i` is a plain number. `i as Season` is a season, and `Season.name` leaves its name.
2. `streq` compares it with `name`. When they are the same, leave the season and 1, and go
   with `ret`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import str.sl
import lang/enum.sl

enum Season spring summer autumn winter end

[* | name:str] -> [*, s:Season | ok:bool]
word season-named
  let name:str in
    Season.count for i in
      i as Season Season.name name streq if i as Season 1 ret end
    end
  end
  Season.spring 0
end
```

Worth keeping: one word turns text into the kind, and says whether it could. After it, all is
of the right kind.

</details>

## Handles: the Fd

The kernel gives an open file a small number, a *file descriptor*. `stdlib.sl` has
`type Fd int` for it, and the words of `core/io.sl`, `fs.sl` and `net.sl` take and leave an `Fd`:

<!-- file: fd.sl -->

```l2
# docs:skip-check (it has a mistake on purpose)
import stdlib.sl
import fs.sl

# Says how many bytes were written, and closes the file.
[*, fd:Fd | n:int] -> [*]
word finish let fd n in fd as int puti " bytes" puts n close ignore end end

word main
  "/tmp/l2-kinds" O_WRONLY O_CREAT bor 0o644 open_file if "cannot open the file" die end
  let fd in fd fd "hello" syscall.write finish end
  0
end
```

```bash
l2s fd.sl -o fd
```

```text
error[warning-kinds]: 'close' takes fd:Fd, but gets an int; write `as Fd` if it is one
  --> /home/you/fd.sl:7:56
    |
  7 | word finish let fd n in fd as int puti " bytes" puts n close ignore end end
    |                                                        ^^^^^

1 error(s) emitted
```

The names in `finish` are mixed up. At run time the word would close the descriptor whose number
is the count of the bytes. The `as int puti` says nothing about its part of the mistake: after an
`as` the compiler believes you.

`open_file` leaves an `Fd`, and on top of it an `Err`. Both are numbers, and both have a kind of
their own, so the compiler also tells when one is taken for the other. The raw `syscall.write`
leaves one number, which is a count or an error ([errors.md](errors.md)).

## Handles of a C library

C libraries give out *opaque* pointers: `FILE *`, `sqlite3 *`. You hand them back, and never
look behind them. A kind over `ptr` with the C type's name is made for that. `extern` with C's
own declaration then uses it:

```l2
import stdlib.sl

type FILE ptr

extern FILE *fopen(const char *path, const char *mode)
extern int fputs(const char *text, FILE *f)
extern int fclose(FILE *f)

word main
  "/tmp/l2-kinds.txt" drop "w" drop fopen
  let f in
    f 0 == if "cannot open the file" eputs 1 ret end
    "from L2\n" drop f fputs ignore
    f fclose ignore
  end
  "written" puts
  0
end
```

```output
written
```

`f` has the kind `FILE`, because that is what `fopen` returns. Another library's handle in
its place is an error:

<!-- file: handles.sl -->

```l2
# docs:skip-check (it has a mistake on purpose)
import stdlib.sl

type FILE ptr
type DIR ptr

extern DIR *opendir(const char *path)
extern int fclose(FILE *f)

word main
  "/tmp" drop opendir fclose drop
  0
end
```

```bash
l2s handles.sl -o handles
```

```text
error[warning-kinds]: 'fclose' takes FILE *f, but gets a DIR
  --> /home/you/handles.sl:11:23
     |
  11 |   "/tmp" drop opendir fclose drop
     |                       ^^^^^^

1 error(s) emitted
```

One thing is not caught. A plain `ptr`, such as a string's address, fits every kind over `ptr`
and every struct, and they fit `ptr`. Kinds tell a `FILE` from a `DIR`, not a `FILE` from an
address of which you said nothing. And `0` fits, as C's `NULL` does, so test what `fopen` gave you.

## What an address leads to: `ptr(float)`

`ptr` says that a cell is an address. `ptr(float)` also says what lies there. `@` then leaves a
`float`, `!` takes one, and the address of the next is a `ptr(float)` again:

```l2
import stdlib.sl
import float.sl

[*, temps:ptr(float) | n:int] -> [* | sum:float]
word sum-of
  let temps n in
    0.0 n for i in temps i 8 * + @ + end
  end
end

word main
  16 alloc as ptr(float) let temps in
    temps 20.5 ! temps 8 + 22.0 !
    temps 2 sum-of fputln
    temps 16 free
  end
  0
end
```

```output
42.500000
```

An `int` stored there is an error, and `+` with an `int` and what `@` gave is a warning. Lists
and maps say in the same way what they hold:
[`List(Person)`](containers.md#say-what-is-in-it-listperson).

You may leave the brackets of a `ptr` out. The compiler then does not know what `@` leaves and
checks nothing. `l2s -W bare-types FILE` tells which effects do that, and `ptr(any)` says that
it is meant.

### Try it: the warmest

<!-- exercise: warmest -->

`warmest` shall leave the highest of the `n` temperatures at the address. There is at least one.

```l2 start
import stdlib.sl
import float.sl

[*, temps:ptr(float) | n:int] -> [* | t:float]
```

```l2 tests
import test.sl

test "in the middle"
  24 alloc as ptr(float) let temps in
    temps 18.5 ! temps 8 + 23.25 ! temps 16 + 20.0 !
    temps 3 warmest 23.25 f== assert-true
    temps 24 free
  end
end

test "all below zero"
  16 alloc as ptr(float) let temps in
    temps -5.5 ! temps 8 + -2.0 !
    temps 2 warmest -2.0 f== assert-true
    temps 16 free
  end
end
```

<details>
<summary>Hints</summary>

1. Do not begin with 0: when all are below zero, it would win. Begin with the first, `temps @`.
2. `fmax` keeps the larger of two floats. Temperature `i` is at `temps i 8 * +`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import float.sl

[*, temps:ptr(float) | n:int] -> [* | t:float]
word warmest
  let temps n in
    temps @
    n for i in temps i 8 * + @ fmax end
  end
end
```

Worth keeping: with `ptr(float)` in the effect, `@` leaves a `float`, and an `int` cannot get
in between.

</details>

## The whole program

`sell` uses all of it. Its inputs are a `Count`, an `Item` and an `Extra`, and no two of them can
change places without an error:

```l2
# docs:skip-check (a part of examples/tutorials/till.sl)
# Prints the order's line, adds it to the total and to the log.
[*, n:Count, item:Item | e:Extra] -> [*]
word sell
  let n item e in
    n item e line-price let price in
      n as int puti ' ' putc item Item.name write_buf
      e if " with " write_buf e Extra.name write_buf end
      "  " write_buf price cents-print cr
      price total+!
      log@ as File "%ld %s %ld\n" drop n item Item.name drop price 3 fprintf drop
    end
  end
end
```

`log` is a global. `log@` leaves a cell of no known kind, so the program says `as File` there.
Without it the line compiles too, but the compiler could not help you any more. `"..." drop`
leaves only the address of a text, which is what C wants ([calling_c.md](calling_c.md)).

```bash
cat examples/tutorials/till.stdin
l2s examples/tutorials/till.sl -o till
./till sales.log < examples/tutorials/till.stdin || echo "$? bad lines"
cat sales.log
```

```text
2 coffee milk,sugar
1 cake
3 juice
1 tea takeaway
1 tea salt
[info] built till
2 coffee with milk|sugar  5.60
1 cake  3.20
line 3: not an order
1 tea with takeaway  2.20
line 5: not an order
total 11.00
2 bad lines
2 coffee 560
1 cake 320
1 tea 220
```

## When a kind error comes

1. Read what the word takes and what it got. Most often two values are in the wrong order,
   and the errors come in pairs.
2. Is the value right, but its kind is not known to the compiler? It comes from a text, from a
   file, from a calculation. Say it with `as`, once, where it is made.
3. Do you change one unit into another? Take it as an `int`, calculate, and give the result its
   kind, in a word of its own, as `line-price` does.
4. Do two words disagree about what a cell is? Then one effect is wrong. Correct
   it. `as` would only hide it.

`l2s --explain warning-kinds` has the rules in short. `-W no-kinds` turns the check off, for
one build of code that is not yours. `l2s --emit-kinds FILE` lists the kinds of a program.

## Exercises

1. Write `tip`, `[*, total:Cents | percent:Percent] -> [* | c:Cents]`, with a kind of its own
   for the percentage. What must you write `as` for?
2. Temperatures: make the kinds `Celsius` and `Kelvin` over `float`, and a word that turns
   one into the other.
3. Add an `Item` to `till.sl` and compile it. Which words does the compiler send you to?

### Solutions

1. The product is no longer a price and not a percentage, so all of it is a calculation with
   plain numbers:

```l2
import stdlib.sl

type Cents int
type Percent int

[*, total:Cents | percent:Percent] -> [* | c:Cents]
word tip as int swap as int * 100 / as Cents end

word main
  1100 as Cents 15 as Percent tip as int puti cr
  0
end
```

```output
165
```

2. A kind over `float` keeps the `float`'s operators: with `float.sl`, `+` adds two of them.

```l2
import stdlib.sl
import float.sl

type Celsius float
type Kelvin float

[* | c:Celsius] -> [* | k:Kelvin]
word kelvin as float 273.15 + as Kelvin end

word main
  20.0 as Celsius kelvin as float fputln
  0
end
```

```output
293.150000
```

3. To `price`, whose `match` has no clause for it. Every other word goes over `Item.count`
   and `Item.name`, so it knows the new item already.

## Next steps

- [structs.md](structs.md): records whose fields have kinds, and variants.
- [calling_c.md](calling_c.md): more on `extern`, and C's structs.
- [errors.md](errors.md): errors, and what to do with them.
- [the reference](../reference/kinds.md): every rule of the kind check.
