# mandelbrot: a picture from one formula

You build `mandelbrot`. It draws the Mandelbrot set, a famous shape that comes out of
multiplying and adding, with nothing but letters:

```bash
l2 run examples/mandelbrot.sl | sed -n '13,20p'
```

```text
      ......:::::::::--==----*=------#@@@@@@@@@@@@@@@@@@@@@@@@@@@@+-:::.....
      ...::::::::::::----=##++@*+====+@@@@@@@@@@@@@@@@@@@@@@@@@@@=--::::....
      .:::::::::::::---*=*@@@@@@@@#++@@@@@@@@@@@@@@@@@@@@@@@@@@@@*--::::....
      ::::::::------+===#@@@@@@@@@@@+@@@@@@@@@@@@@@@@@@@@@@@@@@@@--:::::....
      ::---=------==+#@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@---::::::...
      ::---=------==+#@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@---::::::...
      ::::::::------+===#@@@@@@@@@@@+@@@@@@@@@@@@@@@@@@@@@@@@@@@@--:::::....
      .:::::::::::::---*=*@@@@@@@@#++@@@@@@@@@@@@@@@@@@@@@@@@@@@@*--::::....
```

Here you calculate with numbers that have a fraction, and turn a grid of characters into places on
a plane. There are five steps. You need the tutorial
[Control flow and locals](../tutorials/control_flow.md).

## Step 1: evenly spaced

A number with a point in it, `0.5`, is a *double*. It is one cell, as an integer is, but the bits
in it mean something else. So it has words of its own from `float.sl`: `f+ f- f* f/`, and `f<` and
`f>` to compare. `+` would add the bits, and the result is nonsense. `int>float` makes a double of
an integer.

The picture has 76 columns, and they stand for the numbers from -2.2 to 0.8. Which number does
column 10 stand for? The first column is the lowest number, the last one the highest, and between
them each is the same distance from the next.

### To do

<!-- exercise: lerp -->

`lo hi i n lerp` shall leave the one with the index `i` of `n` numbers spread evenly from `lo` to
`hi`. `0.0 10.0 3 11 lerp` is 3.0. Index 0 is `lo`, and index `n` - 1 is `hi`.

```l2 start
import stdlib.sl
import float.sl

#lerp [*, lo:float, hi:float, i:int | n:int] -> [* | x:float]
# The i-th of n evenly spaced doubles from lo to hi (both included).
word lerp
    let lo hi i n in
        lo
    end
end

word main
    5 for i in 0.0 1.0 i 5 lerp fputln end
    0
end
```

```l2 tests
import test.sl

test "from 0 to 10 in eleven steps"
    0.0 10.0 3 11 lerp 3.0 0.000001 assert-float~
    0.0 10.0 0 11 lerp 0.0 0.000001 assert-float~
    0.0 10.0 10 11 lerp 10.0 0.000001 assert-float~
end

test "from a negative number, and downwards"
    -2.0 2.0 1 3 lerp 0.0 0.000001 assert-float~
    1.0 -1.0 3 5 lerp -0.5 0.000001 assert-float~
end
```

<details>
<summary>Hints</summary>

1. How far is it from `lo` to `hi` in all? And which part of that way is it to index `i`?
2. The part is `i / (n - 1)`: between `n` numbers there are `n` - 1 gaps.
3. `hi lo f-` is the way, `i int>float f*` and `n 1 - int>float f/` make the part of it. Then add
   `lo`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#lerp [*, lo:float, hi:float, i:int | n:int] -> [* | x:float]
# The i-th of n evenly spaced doubles from lo to hi (both included).
word lerp
    let lo hi i n in
        hi lo f- i int>float f* n 1 - int>float f/ lo f+
    end
end
```

Worth keeping: multiply first and divide after, `way * i / gaps`: `i / gaps` in integers would be 0.

</details>

## Step 2: does it run away?

The set is made of points of the plane. A point has two numbers, `cr` to the right and `ci`
upwards. Take a second point `z`, which starts at 0, and again and again put it at `z * z + c`. For
some `c` it runs away, farther each time. For others it never does. Those are the set.

Points are multiplied by a rule of their own. All you need of it is this: the new `z` is

```
zr*zr - zi*zi + cr        to the right
2*zr*zi + ci              upwards
```

Once `z` is more than 2 away from the middle, it never comes back. So the program counts the rounds
until then. "Never" cannot be waited for: after `MAX_ITER` rounds it takes the point to be in the
set.

### To do

<!-- exercise: escape -->

`cr ci escape_time` shall leave the number of the round, from 0, at whose beginning `z` is farther
than 2 away, or `MAX_ITER`. To save a root, compare the square of the distance,
`zr*zr + zi*zi`, with 4.

```l2 start
const MAX_ITER 256

#escape_time [*, cr:float | ci:float] -> [* | n:int]
# The number of rounds before |z| > 2, or MAX_ITER when it never got there.
word escape_time
    0.0 0.0
    let cr ci zr zi in
        MAX_ITER for n in
        end
        MAX_ITER
    end
end
```

```l2 tests
import test.sl

test-each "points that run away"
    ( 3.0 0.0 1 ) ( 1.0 0.0 3 ) ( 0.0 2.1 1 ) ( 0.5 0.0 5 ) ( -2.2 0.0 1 ) ( 0.3 0.6 15 ) ( 0.4 0.4 9 )
    let cr ci n in cr ci escape_time n assert= end
end

test-each "points that stay"
    ( 0.0 0.0 ) ( -1.0 0.0 ) ( -2.0 0.0 ) ( 0.0 1.0 )
    escape_time MAX_ITER assert=
end
```

<details>
<summary>Hints</summary>

1. In each round: is it far away? Then `n ret`. If not, work out the next `z`.
2. `zr zr f* zi zi f* f+ 4.0 f> if n ret end`.
3. Both new numbers need both old ones. Leave the two results on the stack and store them after
   that: `zi! zr!`, the last one first.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#escape_time [*, cr:float | ci:float] -> [* | n:int]
# The number of rounds before |z| > 2, or MAX_ITER when it never got there.
word escape_time
    0.0 0.0
    let cr ci zr zi in
        MAX_ITER for n in
            zr zr f* zi zi f* f+ 4.0 f> if n ret end
            # (zr + zi i)^2 + c  =  zr^2 - zi^2 + cr  +  (2 zr zi + ci) i
            zr zr f* zi zi f* f- cr f+
            2.0 zr f* zi f* ci f+
            zi! zr!
        end
        MAX_ITER
    end
end
```

Worth keeping: compute all new values from the old ones first, then store them. Stored one by one, the second would see the first one's new value.

</details>

## Step 3: a letter for a number

A number of rounds becomes a character: the more rounds, the more ink. A point of the set is a
`@`, one that is gone at once a space.

`main` prints a line of the picture through the middle now, straight from the words you have.

### To do

<!-- exercise: shade -->

`shade` shall leave the character for the number of rounds:

- below 2 a space, below 4 `.`, below 6 `:`, below 10 `-`
- below 16 `=`, below 32 `+`, below 64 `*`, and `#` for more
- `@` for `MAX_ITER`

```l2 start
#shade [* | n:int] -> [* | c:byte]
# A character for an escape time: the slower the escape, the denser.
word shade
    drop '?'
end
```

```l2 tests
import test.sl

test-each "a character for the rounds"
    ( 0 ' ' ) ( 1 ' ' ) ( 2 '.' ) ( 4 ':' ) ( 9 '-' ) ( 10 '=' ) ( 31 '+' ) ( 32 '*' ) ( 64 '#' ) ( 255 '#' ) ( MAX_ITER '@' )
    let n want in n shade want assert= end
end
```

<details>
<summary>Hints</summary>

1. A chain does it: `if`, then an `elif` for each limit, and an `else` at the end.
2. When the smaller limits come first, each question needs only one side: `elif n 4 < if '.'`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#shade [* | n:int] -> [* | c:byte]
# A character for an escape time: the slower the escape, the denser.
word shade
    let n in
        n MAX_ITER >= if '@'
        elif n 2 < if ' '
        elif n 4 < if '.'
        elif n 6 < if ':'
        elif n 10 < if '-'
        elif n 16 < if '='
        elif n 32 < if '+'
        elif n 64 < if '*'
        else '#'
        end
    end
end
```

Worth keeping: in a chain of `elif` each question may count on the ones before it having said no.

</details>

## Step 4: one line of the picture

A line of the picture is one row: `ci` stays the same, `cr` goes from left to right. Rows are
counted from the top, but on the plane up is more. So row 0 is `IM_MAX`, and `lerp` goes
downwards.

Writing each character on its own costs a call to the system each. A *buffered writer* gathers
them: `bw_stdout` is the one for the standard output, `out '@' bw_char` puts a character in and
leaves the writer, `bw_cr` ends the line, and `bw_flush` sends all of it off.

### To do

<!-- exercise: row -->

`out row draw_row` shall write one line of `WIDTH` characters and leave how many of its points are
in the set. `ci` is worked out already. Then `main` shall draw row 15 with it, and print the number:

```l2 start
import bufio.sl
import fmt.sl

const WIDTH 76
const HEIGHT 32

# The region of the plane shown
const RE_MIN -2.2
const RE_MAX 0.8
const IM_MIN -1.2
const IM_MAX 1.2

#draw_row [*, out:ptr | row:int] -> [* | inside:int]
# One line of the picture into the writer; how many of its points are in the
# set.  The first row is the top one, IM_MAX.
word draw_row
    IM_MAX IM_MIN 2 pick HEIGHT lerp 0
    let out row ci inside in
        inside
    end
end
```

```output
      ::---=------==+#@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@---::::::...
42 points of this line are in the set
```

<details>
<summary>Hints</summary>

1. For each `col` of `WIDTH`: which `cr` is it, how many rounds, which character?
2. `RE_MIN RE_MAX col WIDTH lerp` is `cr`. With `ci` and `escape_time` it gives the rounds.
3. `out n shade bw_char drop` writes the character. `drop` takes the writer off, `out` has it still.
4. `main` is `out 15 draw_row`, then `out bw_flush drop`, then
   `"%d points of this line are in the set\n" printf`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#draw_row [*, out:ptr | row:int] -> [* | inside:int]
# One line of the picture into the writer; how many of its points are in the
# set.  The first row is the top one, IM_MAX.
word draw_row
    IM_MAX IM_MIN 2 pick HEIGHT lerp 0
    let out row ci inside in
        WIDTH for col in
            RE_MIN RE_MAX col WIDTH lerp ci escape_time
            let n in
                n MAX_ITER == if inside 1 + inside! end
                out n shade bw_char drop
            end
        end
        out bw_cr drop
        inside
    end
end

word main
    bw_stdout
    let out in
        out 15 draw_row
        out bw_flush drop
        "%d points of this line are in the set\n" printf
    end
    0
end
```

Worth keeping: gather small writes and send them together. Flush before you print in another way, or the order is wrong.

</details>

## Step 5: the whole picture

Now `main` draws all rows, and adds up what `draw_row` leaves. Above the picture it says which part
of the plane is seen, below it how much belongs to the set.

### To do

<!-- exercise: picture -->

Write `show_range`, which prints two doubles as `-2.2 .. 0.8`; `fput` prints one. Then write `main`
for the whole picture:

```l2 start
#show_range [*, lo:float | hi:float] -> [*]
word show_range 2drop end
```

```output
re -2.200000 .. 0.800000, im -1.200000 .. 1.200000
               .............................................................
              ..............................::::::--::::::..................
             ...........................:::::::::--+---::::::...............
            .........................::::::::::::---++=--::::::.............
           ........................::::::::::::--==+*+=--::::::::...........
          .......................:::::::::::----=+*@@@+*=-::::::::..........
         .....................::::::::::--------=+@@@@@+-------:::::........
        ....................::::::::::--+*==-=*=+++@@#+++=*=----+-:::.......
        .................:::::::::::----=+@@+@@@@@@@@@@@@@@+=+#*+=-::.......
       ...............::::::::::::-----==+#@@@@@@@@@@@@@@@@@@@@#+--:::......
       ...........::::-=--------------+@#@@@@@@@@@@@@@@@@@@@@@@+*---:::.....
      ......:::::::::--==----*=------#@@@@@@@@@@@@@@@@@@@@@@@@@@@@+-:::.....
      ...::::::::::::----=##++@*+====+@@@@@@@@@@@@@@@@@@@@@@@@@@@=--::::....
      .:::::::::::::---*=*@@@@@@@@#++@@@@@@@@@@@@@@@@@@@@@@@@@@@@*--::::....
      ::::::::------+===#@@@@@@@@@@@+@@@@@@@@@@@@@@@@@@@@@@@@@@@@--:::::....
      ::---=------==+#@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@---::::::...
      ::---=------==+#@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@---::::::...
      ::::::::------+===#@@@@@@@@@@@+@@@@@@@@@@@@@@@@@@@@@@@@@@@@--:::::....
      .:::::::::::::---*=*@@@@@@@@#++@@@@@@@@@@@@@@@@@@@@@@@@@@@@*--::::....
      ...::::::::::::----=##++@*+====+@@@@@@@@@@@@@@@@@@@@@@@@@@@=--::::....
      ......:::::::::--==----*=------#@@@@@@@@@@@@@@@@@@@@@@@@@@@@+-:::.....
       ...........::::-=--------------+@#@@@@@@@@@@@@@@@@@@@@@@+*---:::.....
       ...............::::::::::::-----==+#@@@@@@@@@@@@@@@@@@@@#+--:::......
        .................:::::::::::----=+@@+@@@@@@@@@@@@@@+=+#*+=-::.......
        ....................::::::::::--+*==-=*=+++@@#+++=*=----+-:::.......
         .....................::::::::::--------=+@@@@@+-------:::::........
          .......................:::::::::::----=+*@@@+*=-::::::::..........
           ........................::::::::::::--==+*+=--::::::::...........
            .........................::::::::::::---++=--::::::.............
             ...........................:::::::::--+---::::::...............
              ..............................::::::--::::::..................
               .............................................................
484 of 2432 points are in the set
```

<details>
<summary>Hints</summary>

1. `swap fput " .. " write_buf fput` prints a range.
2. The line above the picture has to be out before the writer's: print it before the first
   `draw_row`, the last line after `bw_flush`.
3. `HEIGHT for row in out row draw_row inside + inside! end` draws and adds up.
4. There are `WIDTH HEIGHT *` points in all.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#show_range [*, lo:float | hi:float] -> [*]
word show_range swap fput " .. " write_buf fput end

word main
    "re " write_buf RE_MIN RE_MAX show_range
    ", im " write_buf IM_MIN IM_MAX show_range cr
    bw_stdout 0
    let out inside in
        HEIGHT for row in out row draw_row inside + inside! end
        out bw_flush drop
        inside WIDTH HEIGHT * "%d of %d points are in the set\n" printf
    end
    0
end
```

Worth keeping: `draw_row` leaves a number, and `main` adds them up. No word had to know about a total.

</details>

## The program is done

[examples/mandelbrot.sl](../../examples/mandelbrot.sl) is the same program. Compare it with yours.

What you could add:

- Look closer. Between -0.8 and -0.7, and 0.05 and 0.15, is the valley of the sea horses.
- Take the region from the arguments: `str>float` reads a double.
- Colors: `term_sgr` from `term.sl` switches them on, `term_reset` off.
- Let several threads draw, a few rows each: [Threads and channels](../tutorials/threads.md).
