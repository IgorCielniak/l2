# calc: what comes first, times or plus?

You build `calc`, a calculator that reads lines and knows variables:

```
calc> width = 12
calc> (width + 3) * 2 ^ 3
120
calc> 2 * (3 + 4
                ^ expected ')'
```

Here you learn how a program understands an expression: a *parser*, written by hand, with one word
for each level of precedence. Compilers read their languages in the same way. There are eight
steps. You need the tutorials [Strings](../tutorials/strings.md) and
[Structs, variants and derive](../tutorials/structs.md).

## Step 1: where am I?

A parser goes through its line from left to right and never back. So all its words share one thing:
the line and the place in it. They are in a struct, `Calc`, together with the first error and the
variables. Every word takes it as `c`.

`cur` leaves the byte at the place, and 0 at the end of the line. `advance` goes one on. Between
the parts of an expression there may be spaces. So most words ask with `peek`: it skips the spaces,
and then leaves the next byte without taking it.

### To do

<!-- exercise: numbers -->

Write `peek`, and `scan_number`, which takes all digits from the place on and leaves the number.
`parse_int` makes a number of a string, and leaves whether that worked. When the number is too large
for a cell, record the error: `c "the number is too large" from fail_at`, with the place where the
number began.

```l2 start
import stdlib.sl
import hashmap.sl
import intern.sl
import math.sl
import str.sl

struct Calc
    field src str           # the line that is read
    field pos int           # the next byte of it
    field error str         # what is wrong, "" for nothing
    field error_at int      # and where
    field names ptr         # an intern table: a variable's name -> its number
    field values ptr        # a hashmap: that number -> the value
end

#calc_new [*] -> [* | c:Calc]
word calc_new
    Calc.size halloc
    let c:Calc in
        c Calc.size memzero
        intern_new c.names! 16 hm_new c.values!
        c
    end
end

#calc_free [* | c:Calc] -> [*]
word calc_free
    let c:Calc in c.names@ intern_free c.values@ hm_free c hfree end
end

#cur [* | c:Calc] -> [* | byte:int]
# The byte at pos, 0 at the end of the line.
word cur
    let c:Calc in
        c.src@ let s:str in c.pos@ s.len < if s.ptr c.pos@ + u8@ else 0 end end
    end
end

#advance [* | c:Calc] -> [*]
word advance let c:Calc in c.pos@ 1 + c.pos! end end

#peek [* | c:Calc] -> [* | byte:int]
# The next byte that is not a space, which is not taken yet.
word peek
    let c in
        c cur
    end
end

#scan_number [* | c:Calc] -> [* | n:int]
# The decimal number at pos, taken.
word scan_number
    let c:Calc in
        c.pos@
        let from in
            0
        end
    end
end

#failed? [* | c:Calc] -> [* | flag:flag]
word failed? let c:Calc in c.error@ nip 0 != end end

#fail_at [*, c:Calc, msg:ptr, msg_len:int | at:int] -> [*]
# Records an error found at the position AT, unless one already was.
word fail_at
    let c:Calc msg:str at in
        c failed? if ret end
        msg c.error! at c.error_at!
    end
end

word main 0 end
```

```l2 tests
import test.sl

#on [*, line:ptr | len:int] -> [* | c:Calc]
# A calculator at the start of the line.
word on let line:str in calc_new let c:Calc in line c.src! c end end end

test "peek skips spaces and takes nothing"
    "  \t+ 1" on let c:Calc in
        c peek '+' assert= c peek '+' assert= c.pos@ 3 assert=
        c advance c peek '1' assert=
        c calc_free
    end
    "  " on let c in c peek 0 assert= c calc_free end
end

test-each "a number, and the place after it"
    ( "42" 42 2 ) ( "7+1" 7 1 ) ( "007 " 7 3 )
    let line:str want at in
        line on let c:Calc in
            c scan_number want assert= c.pos@ at assert= c failed? assert-false
            c calc_free
        end
    end
end

test "a number that is too large"
    "99999999999999999999" on let c:Calc in
        c scan_number drop
        c.error@ "the number is too large" assert-str= c.error_at@ 0 assert=
        c calc_free
    end
end
```

<details>
<summary>Hints</summary>

1. `while c cur is_space? do c advance end` skips the spaces.
2. For the number go on in the same way while there is a digit (`is_digit?`). Its text begins at
   `from` and is `c.pos@ from -` bytes long.
3. `c.src@ drop from +` is its address. `drop` takes away the length of the line.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#peek [* | c:Calc] -> [* | byte:int]
# The next byte that is not a space, which is not taken yet.
word peek
    let c in
        while c cur is_space? do c advance end
        c cur
    end
end

#scan_number [* | c:Calc] -> [* | n:int]
# The decimal number at pos, taken.
word scan_number
    let c:Calc in
        c.pos@
        let from in
            while c cur is_digit? do c advance end
            c.src@ drop from + c.pos@ from - parse_int
            not if c "the number is too large" from fail_at end
        end
    end
end
```

Worth keeping: "look" and "take" are two words. A parser looks one byte ahead and then decides.

</details>

## Step 2: a row of sums

`7 - 2 + 1` is a number, and after it any number of times a sign and a number. That can be said in
a line, a rule of a *grammar*:

```
expr := atom (('+' | '-') atom)*
```

The star means "again and again, or not at all". Each rule becomes a word, and what the rule says
becomes its code: first an `atom`, then a loop that goes on as long as a sign comes. The word
leaves its value on the stack. An *atom* is what cannot be taken apart, a number for now.

### To do

<!-- exercise: sums -->

Write `expr`. `"7 - 2 + 1"` is 6: it goes from left to right.

```l2 start
#fail [*, c:Calc, msg:ptr | msg_len:int] -> [*]
# Records an error at what comes next.
word fail
    let c:Calc msg:str in
        c peek drop
        c msg c.pos@ fail_at
    end
end

#atom [* | c:Calc] -> [* | value:int]
# atom := number
word atom
    let c:Calc in
        c failed? if 0 ret end
        c peek is_digit? if c scan_number else c "expected a number" fail 0 end
    end
end

#expr [* | c:Calc] -> [* | value:int]
# expr := atom (('+' | '-') atom)*
word expr
    let c in
        c atom
    end
end
```

```l2 tests
import test.sl

#value_of [*, line:ptr | len:int] -> [*, value:int, error:ptr | error_len:int]
word value_of
    let line:str in
        calc_new let c:Calc in
            line c.src!
            c expr c.error@
            c calc_free
        end
    end
end

test-each "sums"
    ( "5" 5 ) ( "1+2" 3 ) ( "7 - 2 + 1" 6 ) ( "1 - 2 - 3" -4 ) ( " 10+20 +30 " 60 )
    let line:str want in line value_of "" assert-str= want assert= end
end

test "a number is missing"
    "1 + " value_of "expected a number" assert-str= drop
    "+" value_of "expected a number" assert-str= drop
end
```

<details>
<summary>Hints</summary>

1. The value so far stays on the stack: `c atom`, and then `begin ... again`.
2. In each round: `c peek`, and `let left op in`. At a `+`: `c advance left c atom +`.
3. When neither sign comes, `left break` ends the loop and leaves the value.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#expr [* | c:Calc] -> [* | value:int]
# expr := atom (('+' | '-') atom)*
word expr
    let c in
        c atom
        begin
            c peek
            let left op in
                op '+' == if c advance left c atom +
                elif op '-' == if c advance left c atom -
                else left break
                end
            end
        again
    end
end
```

Worth keeping: a rule with a star is a loop, and the value on the stack goes from round to round.

</details>

## Step 3: times before plus

`2 + 3 * 4` is 14, not 20. How does the parser know that `3 * 4` belongs together? Not by looking
ahead. A sum is made of *terms*, and a term is made of factors:

```
expr := term (('+' | '-') term)*
term := atom (('*' | '/' | '%') atom)*
```

`expr` asks `term` for its next part. `term` does not come back before all `*` and `/` are used up.
So `3 * 4` is one number before `expr` sees it. That is all there is to precedence: what binds
tighter is called later.

### To do

<!-- exercise: term -->

Write `term`, and let `expr` use it. `divide` is there: it reports a division by zero. It gets `c`,
the two numbers, the operator, and the place of the operator for the error.

```l2 start
#divide [*, c:Calc, a:int, b:int, op:byte | at:int] -> [* | value:int]
# a / b or a % b; the operator stands at AT.
word divide
    let c a b op at in
        b 0 == if c "division by zero" at fail_at 0
        elif b -1 == if op '/' == if a neg else 0 end    # (the lowest number / -1 has no answer)
        elif op '/' == if a b /
        else a b %
        end
    end
end

#term [* | c:Calc] -> [* | value:int]
# term := atom (('*' | '/' | '%') atom)*
word term
    let c:Calc in
        c atom
    end
end
```

```l2 tests
import test.sl

#value_of [*, line:ptr | len:int] -> [*, value:int, error:ptr | error_len:int]
word value_of
    let line:str in
        calc_new let c:Calc in
            line c.src!
            c expr c.error@
            c calc_free
        end
    end
end

test-each "terms and sums"
    ( "2 + 3 * 4" 14 ) ( "2 * 3 + 4" 10 ) ( "20 / 2 / 5" 2 ) ( "17 % 5 * 2" 4 ) ( "10 - 6 / 2 - 1" 6 ) ( "3" 3 )
    let line:str want in line value_of "" assert-str= want assert= end
end

test "by zero"
    calc_new let c:Calc in
        "8 / 0" c.src! c expr drop
        c.error@ "division by zero" assert-str= c.error_at@ 2 assert=
        c calc_free
    end
    "5 % 0" value_of "division by zero" assert-str= drop
end
```

<details>
<summary>Hints</summary>

1. `term` is `expr` again, with other operators.
2. The place of the operator has to be known before `advance`: `c peek c.pos@`, and
   `let left op at in`.
3. `op '/' == op '%' == or if c advance c left c atom op at divide`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#term [* | c:Calc] -> [* | value:int]
# term := atom (('*' | '/' | '%') atom)*
word term
    let c:Calc in
        c atom
        begin
            c peek c.pos@
            let left op at in
                op '*' == if c advance left c atom *
                elif op '/' == op '%' == or if c advance c left c atom op at divide
                else left break
                end
            end
        again
    end
end

#expr [* | c:Calc] -> [* | value:int]
# expr := term (('+' | '-') term)*
word expr
    let c in
        c term
        begin
            c peek
            let left op in
                op '+' == if c advance left c term +
                elif op '-' == if c advance left c term -
                else left break
                end
            end
        again
    end
end
```

Worth keeping: one word for each level of precedence, and each calls the next tighter one.

</details>

## Step 4: brackets and signs

`(1 + 2) * 3`: in the brackets is a whole expression. So an atom is a number, or `(`, an `expr` and
`)`. `atom` calls `expr`, which calls `term`, which calls `atom`. That is allowed: a word may call
one that stands further down, and itself too. Each call has its own locals.

The sign of `-5` or `-(2 + 3)` stands before its number, not between two. It gets a level of its
own, between `term` and `atom`, and `--5` is 5:

```
unary := '-' unary | atom
atom  := number | '(' expr ')'
```

### To do

<!-- exercise: brackets -->

Write `unary`, let `term` use it, and teach `atom` the brackets. When the closing one is missing the
error is `expected ')'`. When there is no atom it is `expected a number or '('`.

```l2 start
#unary [* | c:Calc] -> [* | value:int]
# unary := '-' unary | atom
word unary atom end
```

```l2 tests
import test.sl

#value_of [*, line:ptr | len:int] -> [*, value:int, error:ptr | error_len:int]
word value_of
    let line:str in
        calc_new let c:Calc in
            line c.src!
            c expr c.error@
            c calc_free
        end
    end
end

test-each "brackets and signs"
    ( "(1 + 2) * 3" 9 ) ( "2 * (3 + (4 - 1))" 12 ) ( "-5" -5 ) ( "--5" 5 ) ( "3 - -2" 5 ) ( "-(2 + 3) * 2" -10 ) ( "((7))" 7 )
    let line:str want in line value_of "" assert-str= want assert= end
end

test-each "mistakes"
    ( "(1 + 2" "expected ')'" ) ( "2 * )" "expected a number or '('" ) ( "" "expected a number or '('" ) ( "(1 2)" "expected ')'" )
    let line:str want:str in line value_of want assert-str= drop end
end
```

<details>
<summary>Hints</summary>

1. `unary`: at a `-`, `c advance c unary neg`. Else `c atom`.
2. In `atom`, at a `(`: `c advance c expr`, and then `c peek` has to be a `)`. Take it, too.
3. In `term`, both calls of `atom` become `unary`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#atom [* | c:Calc] -> [* | value:int]
# atom := number | '(' expr ')'
word atom
    let c:Calc in
        c failed? if 0 ret end
        c peek
        let b in
            b is_digit? if c scan_number
            elif b '(' == if
                c advance c expr
                c peek ')' == if c advance else c "expected ')'" fail end
            else
                c "expected a number or '('" fail 0
            end
        end
    end
end

#unary [* | c:Calc] -> [* | value:int]
# unary := '-' unary | atom
word unary
    let c in
        c peek '-' == if c advance c unary neg else c atom end
    end
end

#term [* | c:Calc] -> [* | value:int]
# term := unary (('*' | '/' | '%') unary)*
word term
    let c:Calc in
        c unary
        begin
            c peek c.pos@
            let left op at in
                op '*' == if c advance left c unary *
                elif op '/' == op '%' == or if c advance c left c unary op at divide
                else left break
                end
            end
        again
    end
end
```

Worth keeping: a rule that contains itself is a word that calls itself. The stack remembers what is still open.

</details>

## Step 5: powers

`2 ^ 3` is 2 * 2 * 2. Two things are new about it. It is read from the right: `2 ^ 3 ^ 2` is
2 ^ 9, and not 8 ^ 2. And it binds tighter than the sign: `-2 ^ 2` is -4. So `power` comes below
`unary`, and what stands right of the `^` is a `unary` again:

```
unary := '-' unary | power
power := atom ('^' unary)?
```

The question mark means "once, or not at all". So there is no loop here: the right side takes all
the rest for itself.

### To do

<!-- exercise: power -->

Write `power`, and let `unary` use it. `ipow` works out a power. A negative exponent gives no
integer: report `negative exponent` at the `^`, and leave 0.

```l2 start
#power [* | c:Calc] -> [* | value:int]
# power := atom ('^' unary)?    (so 2^3^2 is 2^9)
word power
    let c:Calc in
        c atom
    end
end
```

```l2 tests
import test.sl

#value_of [*, line:ptr | len:int] -> [*, value:int, error:ptr | error_len:int]
word value_of
    let line:str in
        calc_new let c:Calc in
            line c.src!
            c expr c.error@
            c calc_free
        end
    end
end

test-each "powers"
    ( "2 ^ 3" 8 ) ( "2 ^ 3 ^ 2" 512 ) ( "(2 ^ 3) ^ 2" 64 ) ( "-2 ^ 2" -4 ) ( "2 * 3 ^ 2" 18 ) ( "7 ^ 0" 1 ) ( "4" 4 )
    let line:str want in line value_of "" assert-str= want assert= end
end

test "a negative exponent"
    calc_new let c:Calc in
        "2 ^ -1" c.src! c expr drop
        c.error@ "negative exponent" assert-str= c.error_at@ 2 assert=
        c calc_free
    end
end
```

<details>
<summary>Hints</summary>

1. `c atom` first. Then ask whether a `^` comes. If not, the value is on the stack and all is done.
2. If so: `c.pos@ c advance c unary`, and `let base at exp in` names all three.
3. `exp 0 < if c "negative exponent" at fail_at 0 else base exp ipow end`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#power [* | c:Calc] -> [* | value:int]
# power := atom ('^' unary)?    (so 2^3^2 is 2^9)
word power
    let c:Calc in
        c atom
        c peek '^' == if
            c.pos@ c advance c unary
            let base at exp in
                exp 0 < if c "negative exponent" at fail_at 0
                else base exp ipow
                end
            end
        end
    end
end

#unary [* | c:Calc] -> [* | value:int]
# unary := '-' unary | power
word unary
    let c in
        c peek '-' == if c advance c unary neg else c power end
    end
end
```

Worth keeping: from the left is a loop, from the right is a call.

</details>

## Step 6: lines and mistakes

Now `calc` becomes a program. It reads lines, prints each behind its prompt, and below it the value
or what is wrong. An error knows its place, so a caret can point at it:

```
calc> 3 4
        ^ unexpected text
```

That one is new: `3` is a good expression, but something stands after it.

### To do

<!-- exercise: lines -->

`whole` shall read an `expr`, and report `unexpected text` when the line is not at its end then.
`run_line` shall print the prompt and the line, and then the value or the error. An empty line, and
one whose first character is `#`, has no value. `show_error` prints the caret: as many spaces as
the prompt is long and the place says, then `^ ` and the message. With this input:

```l2 start
import bufio.sl

const PROMPT "calc> "

#whole [* | c:Calc] -> [* | value:int]
# An expression with nothing after it.
word whole expr end

#show_error [* | c:Calc] -> [*]
# A caret under the place of the error, then the message.
word show_error drop end

#run_line [*, c:Calc, line:ptr | len:int] -> [*]
word run_line
    let c:Calc line:str in
        PROMPT write_buf line puts
        line c.src! 0 c.pos! "" c.error!
    end
end

word main
    calc_new 0 4096 br_new
    let c reader in
        while reader br_line do c -rot run_line end
        2drop
        reader br_free
        c calc_free
    end
    0
end
```

```input
# sums
1 + 2 * 3
2 * (3 + 4
3 4

7 / (1 - 1)
```

```output
calc> # sums
calc> 1 + 2 * 3
7
calc> 2 * (3 + 4
                ^ expected ')'
calc> 3 4
        ^ unexpected text
calc> 
calc> 7 / (1 - 1)
        ^ division by zero
```

<details>
<summary>Hints</summary>

1. At the end of the line `peek` leaves 0. So `c peek if c "unexpected text" fail end`.
2. `PROMPT nip` is the length of the prompt. `for ' ' putc end` prints that many spaces and those of
   `c.error_at@`.
3. In `run_line`: `c peek dup 0 == swap '#' == or if ret end`. Then `c whole`, and look at
   `c failed?` before you print.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#whole [* | c:Calc] -> [* | value:int]
# An expression with nothing after it.
word whole
    let c in
        c expr
        c peek if c "unexpected text" fail end
    end
end

#show_error [* | c:Calc] -> [*]
# A caret under the place of the error, then the message.
word show_error
    let c:Calc in
        PROMPT nip c.error_at@ + for ' ' putc end
        "^ " write_buf c.error@ puts
    end
end

#run_line [*, c:Calc, line:ptr | len:int] -> [*]
word run_line
    let c:Calc line:str in
        PROMPT write_buf line puts
        line c.src! 0 c.pos! "" c.error!
        c peek dup 0 == swap '#' == or if ret end    # empty, or a comment
        c whole
        let value in
            c failed? if c show_error else value puti cr end
        end
    end
end

word main
    calc_new 0 4096 br_new
    let c reader in
        while reader br_line do c -rot run_line end
        2drop
        reader br_free
        c calc_free
    end
    0
end
```

Worth keeping: only the first error is shown. All that follow from it would be noise.

</details>

## Step 7: names

A variable is a name with a value. As in `wordfreq`, each name gets a small number from an intern
table, and a map leads from the number to the value. `lookup` and `assign` are the only two words
that know this.

A name is an atom: where a number may stand, a name may stand.

### To do

<!-- exercise: names -->

`scan_name` shall take letters, digits and `_`, and leave them as a view of the line. `assign` shall
store a value under a name, `lookup` leave it; `at` is where the name stands, for the error
`unknown variable`. `atom` shall know names, which begin with a letter or `_`, and its error is now
`expected a number, a name or '('`.

```l2 start
#name_byte? [* | byte:int] -> [* | flag:flag]
word name_byte? dup is_alnum? swap '_' == or end

#scan_name [* | c:Calc] -> [*, addr:ptr | len:int]
# The name at pos (letters, digits, _), taken; a view of the line.
word scan_name
    drop ""
end

#lookup [*, c:Calc, name:ptr, name_len:int | at:int] -> [* | value:int]
# The variable's value; AT is where the name stands, for the error.
word lookup 2drop 2drop 0 end

#assign [*, c:Calc, name:ptr, name_len:int | value:int] -> [*]
word assign 2drop 2drop end
```

```l2 tests
import test.sl

test "a name is read"
    calc_new let c:Calc in
        "width_2+1" c.src! c scan_name "width_2" assert-str= c.pos@ 7 assert=
        c calc_free
    end
end

test "stored, found, stored again"
    calc_new let c:Calc in
        c "a" 5 assign c "b" -7 assign c "a" 6 assign
        c "a" 0 lookup 6 assert= c "b" 0 lookup -7 assert= c failed? assert-false
        c "c" 3 lookup 0 assert= c.error@ "unknown variable" assert-str= c.error_at@ 3 assert=
        c calc_free
    end
end

test "in an expression"
    calc_new let c:Calc in
        c "width" 12 assign c "_h" 2 assign
        "(width + 3) * _h ^ 3" c.src! c whole 120 assert= c failed? assert-false
        "2 * size" c.src! 0 c.pos! c whole drop
        c.error@ "unknown variable" assert-str= c.error_at@ 4 assert=
        "*" c.src! 0 c.pos! "" c.error! c whole drop
        c.error@ "expected a number, a name or '('" assert-str=
        c calc_free
    end
end
```

<details>
<summary>Hints</summary>

1. `scan_name` is `scan_number` with `name_byte?`, without the `parse_int`.
2. `intern_find` leaves the table and the number, or -1. `intern` makes a new number when the name is
   new. `nip` drops the table.
3. `c.values@ id hm_get` leaves the map, the value and a flag. `c.values@ id value hm_set c.values!`
   stores one.
4. In `atom`: `c.pos@ let at in c c scan_name at lookup end`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#scan_name [* | c:Calc] -> [*, addr:ptr | len:int]
# The name at pos (letters, digits, _), taken; a view of the line.
word scan_name
    let c:Calc in
        c.pos@
        let from in
            while c cur name_byte? do c advance end
            c.src@ drop from + c.pos@ from -
        end
    end
end

#lookup [*, c:Calc, name:ptr, name_len:int | at:int] -> [* | value:int]
# The variable's value; AT is where the name stands, for the error.
word lookup
    let c:Calc name:str at in
        c.names@ name intern_find nip
        let id in
            id 0 < if c "unknown variable" at fail_at 0 ret end
            c.values@ id hm_get drop nip
        end
    end
end

#assign [*, c:Calc, name:ptr, name_len:int | value:int] -> [*]
word assign
    let c:Calc name:str value in
        c.names@ name intern nip
        let id in c.values@ id value hm_set c.values! end
    end
end

#atom [* | c:Calc] -> [* | value:int]
# atom := number | name | '(' expr ')'
word atom
    let c:Calc in
        c failed? if 0 ret end
        c peek
        let b in
            b is_digit? if c scan_number
            elif b is_alpha? b '_' == or if
                c.pos@ let at in c c scan_name at lookup end
            elif b '(' == if
                c advance c expr
                c peek ')' == if c advance else c "expected ')'" fail end
            else
                c "expected a number, a name or '('" fail 0
            end
        end
    end
end
```

Worth keeping: two words know how variables are kept. Everything else says `lookup` and `assign`.

</details>

## Step 8: statements

What is left is `width = 12`. A line that begins with a name can be an assignment, or an expression
such as `width * 2`. The parser sees which only behind the name. So `assignment?` reads the name
and looks for a `=`. When there is none, it goes back to where it was, and the line is read as an
expression. Here a step back is easy: the place is a number.

`vars` alone on a line lists the variables.

### To do

<!-- exercise: statements -->

Write `assignment?`, `list_vars` and `statement`, and use `statement` in `run_line`. After a mistake
nothing is stored. With this input:

```l2 start
#list_vars [* | c:Calc] -> [*]
# Prints each variable, in the order they were first assigned.
word list_vars drop end

#assignment? [* | c:Calc] -> [*, name:ptr, name_len:int | flag:flag]
# Whether the line begins with NAME = (taken then).
word assignment? drop "" 0 end

#statement [* | c:Calc] -> [*]
# NAME = EXPR, `vars`, or an expression, whose value is printed.
word statement drop end
```

```input
vars
width = 12
width * 2
area = width * (width / 4 + 1)
area = 1 / 0
vars
2 = 3
size
```

```output
calc> vars
no variables
calc> width = 12
calc> width * 2
24
calc> area = width * (width / 4 + 1)
calc> area = 1 / 0
               ^ division by zero
calc> vars
width = 12
area = 48
calc> 2 = 3
        ^ unexpected text
calc> size
      ^ unknown variable
```

<details>
<summary>Hints</summary>

1. `assignment?`: `c.pos@` is remembered, then `c scan_name`. When it is not empty and `c peek` is a
   `=`, take that and leave the name and 1. Else `from c.pos!`, and leave `"" 0`.
2. A digit begins no name. Ask that first, or `2 = 3` makes a variable `2`.
3. `statement`: after `c assignment?` comes `c whole` in both cases. Then `assign`, or print.
4. The names have the numbers from 0 to `c.names@ intern_len`, in the order they came.
   `c.names@ id intern_str` is the name.
5. `run_line` ends with `c statement c failed? if c show_error end`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
#list_vars [* | c:Calc] -> [*]
# Prints each variable, in the order they were first assigned.
word list_vars
    let c:Calc in
        c.names@ intern_len
        let n in
            n 0 == if "no variables" puts end
            n for id in
                c.names@ id intern_str write_buf " = " write_buf
                c.values@ id hm_get drop nip puti cr
            end
        end
    end
end

#assignment? [* | c:Calc] -> [*, name:ptr, name_len:int | flag:flag]
# Whether the line begins with NAME = (taken then).
word assignment?
    let c:Calc in
        c peek is_digit? if "" 0 ret end
        c.pos@
        let from in
            c scan_name
            let name:str in
                name.len c peek '=' == and if c advance name 1 ret end
                from c.pos!                     # no: it is read again
                "" 0
            end
        end
    end
end

#statement [* | c:Calc] -> [*]
# NAME = EXPR, `vars`, or an expression, whose value is printed.
word statement
    let c:Calc in
        c.src@ trim "vars" streq if c list_vars ret end
        c assignment?
        let name:str assigns in
            c whole
            let value in
                c failed? if ret end
                assigns if c name value assign else value puti cr end
            end
        end
    end
end

#run_line [*, c:Calc, line:ptr | len:int] -> [*]
word run_line
    let c:Calc line:str in
        PROMPT write_buf line puts
        line c.src! 0 c.pos! "" c.error!
        c peek dup 0 == swap '#' == or if ret end    # empty, or a comment
        c statement
        c failed? if c show_error end
    end
end
```

Worth keeping: when a parser must try, it remembers its place and goes back.

</details>

## The program is done

[examples/calc.sl](../../examples/calc.sl) is the same program. Compare it with yours.

What you could add:

- `ans`, the last value, is a variable that `statement` sets.
- Words with brackets, such as `max(a, b)`: a name with a `(` behind it.
- Numbers with a fraction: `float.sl` has the words, and only the atoms and the operators change.
- [`peg.sl`](../reference/stdlib.md#parsers-from-a-grammar-pegsl) makes such a parser from the rules alone.
