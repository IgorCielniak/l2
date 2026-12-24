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
`l2 run x.sl` (or `l2s x.sl -o x && ./x`).

## Deciding: `if`, `elif` and `else`

`if` pops a cell. When it is not zero, the code after `if` runs. When it is
zero, the code after `else` runs, if there is an `else`. `end` closes the block.

`elif` adds another test to the same chain. Its condition is ordinary code
written between `elif` and the next `if`. One `end` closes the whole chain.

The ledger turns its error codes into messages this way:

```l2
import stdlib.sl

const E_COMMAND -1
const E_NUMBER -2
const E_FUNDS -3

#error-text [* | code] -> [*, addr | len]
word error-text
  dup E_COMMAND == if drop "unknown command"
  elif dup E_NUMBER == if drop "not a positive number"
  elif dup E_FUNDS == if drop "not enough money"
  else drop "error"
  end
end

word main
  -2 error-text puts
  -3 error-text puts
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
leaves the same thing on the stack, a string. The compiler checks this. A
branch that leaves a different number of cells is reported.

`const NAME VALUE` gives a number a name. The name is replaced by the number
where it is used.

## Choosing by value: `match`

When a word compares one value with many constants, `match` is shorter. It
pops the value and runs the first clause whose pattern fits. `[_]` is the
default and must come last. A string match compares the bytes:

```l2
import stdlib.sl

#kind [*, addr | len] -> [* | n]
word kind
  match
    ["deposit"] => 1
    ["withdraw" | "take"] => 2
    [_] => 0
  end
end

word main
  "deposit" kind puti cr
  "take" kind puti cr
  "spend" kind puti cr
  0
end
```

```output
1
2
0
```

Numbers match too: `[0]`, `[1 | 2 | 3]`, a range `[10..20]`, or a guard,
`[*] when 100 > => ...`. See [the reference](../reference/control.md#match-in-runtime-code).

## Naming values: `let`

Stack code gets hard to read when a word juggles three or four values. `let`
takes values off the stack and gives them names. The last name gets the top of
the stack. Inside the block a name pushes its value. `NAME!` gives it a new
value:

```l2
import stdlib.sl

#average [*, a, b | c] -> [* | avg]
word average
  let a b c in
    a b + c + 3 /
  end
end

#count-down [* | n] -> [*]
word count-down
  let n in
    while n 0 > do
      n puti 32 putc
      n 1 - n!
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

A name can have a kind after a colon. The kind `str` takes two cells, the
address and the length of a string. `s` pushes both, and `s.ptr` and `s.len`
push one each:

```l2
import stdlib.sl

word main
  "hello" let s:str in
    s puts
    s.len puti cr
    s.ptr c@ putc cr
  end
  0
end
```

```output
hello
5
h
```

Other kinds (`n:int`, `p:Point`) are notes for readers and tools. They do not
change the code.

`with` is the older form. Its names push the address of a cell, so you read
with `x @` and write with `x 5 !`. Use `with` when you need an address, for
example to pass a cell to another word. Use `let` everywhere else.

## Repeating: `for`, `while` and `begin`

`N for BODY end` runs the body N times. `N for i in BODY end` also names the
index: `i` pushes 0, 1, ..., N - 1. The ledger prints its history this way:

```l2
import stdlib.sl
import dyn_arr.sl

word main
  4 da_new 100 da_push 250 da_push -80 da_push
  let h in
    h da_len for i in
      i 1 + puti ": " write_buf
      h i da_get puti cr
    end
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
    i puti 32 putc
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

## Leaving early: `ret` and `?ret`

`ret` returns from the word at once. The stack must hold what the word returns
at its other exits.

Many stdlib words return a number that is negative on failure (often a
negative errno). The ledger does the same: `amount` returns the amount, or
`E_NUMBER`. `?ret` checks the value on top of the stack: when it is negative,
the word returns it at once; otherwise the word goes on with it. It is the
error check written in one word:

```l2
import stdlib.sl
import str.sl

const E_NUMBER -2

#amount [*, addr | len] -> [* | n]
# The positive number in the text, or E_NUMBER.
word amount
  trim parse_int not if drop E_NUMBER ret end
  dup 0 <= if drop E_NUMBER end
end

#double-amount [*, addr | len] -> [* | n]
word double-amount
  amount ?ret
  2 *
end

word main
  " 21 " double-amount puti cr
  "ten" double-amount puti cr
  "-5" double-amount puti cr
  0
end
```

```output
42
-2
-2
```

`parse_int` is `[*, addr | len] -> [*, value | ok]`. When `ok` is 0 the text
was not a number, and `amount` drops the value and returns its code.

`?fail "MESSAGE"` is the same check for code that uses exceptions: it throws
an error with the code and the message. See [errors.md](errors.md).

## Cleaning up: `defer`

`defer BODY end` runs BODY when the scope it is in is left: the word, a `let` or
`with` block, or one run of a loop body. It runs at the `end`, at a `ret` or
`?ret`, at `break` and `continue`, and when an exception passes. Several defers
run in reverse order. Write the cleanup next to the thing it cleans up, and you
cannot forget it on an early return:

```l2
import stdlib.sl

#work [* | n] -> [*]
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

## The whole ledger

The main loop reads lines with a `bufio.sl` reader. `br_line` is
`[* | br] -> [*, addr, len | ok]`; at the end of the input `ok` is 0. Each line
is split at its first space with `str_cut` and handed to `run-command`:

```l2
# docs:skip-check (a part of examples/tutorials/ledger.sl)
#run-command [*, addr | len] -> [* | n]
# Runs one line's command: 0, or a negative code.
word run-command
  ' ' str_cut drop             # command, then the rest of the line
  let cmd:str arg:str in
    cmd match
      ["deposit"] => arg deposit
      ["withdraw"] => arg withdraw
      ["balance"] => "balance: " write_buf balance @ puti cr 0
      ["history"] => show-history 0
      [_] => E_COMMAND
    end
  end
end
```

`main` reads the lines and counts the bad ones:

```l2
# docs:skip-check (a part of examples/tutorials/ledger.sl)
word main
  16 da_new history!
  defer history @ da_free end
  0 4096 br_new 0
  let reader number in
    defer reader br_free end
    while reader br_line do
      number 1 + number!
      let line:str in
        line skip? if continue end
        line run-command
        dup 0 < if
          "line " write_buf number puti ": " write_buf error-text puts
          1 bad-lines+!
        else
          drop
        end
      end
    end
    2drop
  end
  bad-lines @
end
```

`balance`, `history` and `bad-lines` are globals (`import gvars.sl`).
`global balance` defines `balance` (its address), `balance!` (store) and
`balance+!` (add). The `continue` inside the `let` leaves the block and starts
the next line; the two defers still run at the end of `main`.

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
   amount back. Use `da_pop` (`[* | arr] -> [*, arr | x]`). An empty history is
   an error.
2. Write `clamp` (`[*, x, lo | hi] -> [* | y]`) with `let` and `elif`.
3. Write `first-negative` (`[* | arr] -> [* | index]`): the index of the first
   negative number in a `dyn_arr`, or -1. Use a named `for` index and `ret`.

### Solutions

1. The new clause in `run-command` is `["undo"] => undo`, and:

```l2
# docs:skip-check (an addition to examples/tutorials/ledger.sl)
const E_EMPTY -4

#undo [*] -> [* | n]
# Takes back the last entry: 0, or E_EMPTY.
word undo
  history @ da_len 0 == if E_EMPTY ret end
  history @ da_pop nip neg balance+!
  0
end
```

2. and 3.:

```l2
import stdlib.sl
import dyn_arr.sl

#clamp [*, x, lo | hi] -> [* | y]
word clamp
  let x lo hi in
    x lo < if lo
    elif x hi > if hi
    else x
    end
  end
end

#first-negative [* | arr] -> [* | index]
word first-negative
  let a in
    a da_len for i in
      a i da_get 0 < if i ret end
    end
    -1
  end
end

word main
  -5 0 10 clamp puti 32 putc
  5 0 10 clamp puti 32 putc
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

- [memory.md](memory.md): where memory comes from, and how to give it back.
- [errors.md](errors.md): exceptions, errno and results that must be used.
- [The reference](../reference/control.md) has every control word.
