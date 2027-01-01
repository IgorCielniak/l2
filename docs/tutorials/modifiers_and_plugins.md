# Modifiers and plugins

This tutorial builds `shortid`. It gives each line of its input a short name of six letters and
digits, as link shorteners do. The program is small. The point is what stands next to the
words: *modifiers*, which tell the compiler something about a word, and *plugins*, which
teach it the rules of a project. At the end a build script uses both.

The whole project is the directory
[examples/tutorials/shortid](../../examples/tutorials/shortid/shortid.sl). Read
[control_flow.md](control_flow.md) first. For the second half, know what a macro is
([macros.md](macros.md)).

## must-use: do not lose a result

`take` takes pieces out of a stock. There may be fewer than one asks for, so it tells how many it
got. It is easy to forget that number:

<!-- file: take.sl -->

```l2
# docs:skip-check (it has a mistake on purpose)
import stdlib.sl
import lang/gvars.sl

global stock

# Takes n pieces out of the stock, or all there are.  How many it took.
[* | n:int] -> [* | taken:int]
word take stock @ min dup stock @ swap - stock! end
must-use

word main
  3 stock!
  5 take drop
  "5 pieces sent" puts
  0
end
```

A modifier is a word on the definition's last line, after its `end`, or on the line below. A few,
such as `inline`, go in front. `must-use` says that a caller must look at the result:

```bash
l2s take.sl -o take
./take
```

```text
warning[warning-must-use]: the result of 'take' is dropped: handle it, or drop it with `ignore`
  --> /home/you/take.sl:14:10
     |
  14 |   5 take drop
     |          ^^^^

1 warning(s) emitted
[info] built take
5 pieces sent
```

The program lied, and the warning told you where. Look at the result, or write `ignore` in the place
of `drop` when it really does not matter.

A word that leaves an error, an `Err`, needs no `must-use`: a dropped error is a warning by itself
([errors.md](errors.md#errors-you-must-not-forget)). Use `must-use` for the other results that only
a mistake throws away: a count that may be too small, or a new string that somebody has to free.

### Try it: do not lose it

<!-- exercise: sent --Werror -->

`sent` shall take pieces out of the stock and print how many it sent. When there were fewer than
asked for, it shall also print how many are missing. Now it always prints the number that was asked
for, and the compiler has a warning about it.

```l2 start
import stdlib.sl
import fmt.sl
import lang/gvars.sl

global stock

# Takes n pieces out of the stock, or all there are.  How many it took.
[* | n:int] -> [* | taken:int]
word take stock @ min dup stock @ swap - stock! end
must-use

[* | n:int] -> [*]
word sent
  let n in
    n take drop
    n "%d sent\n" printf
  end
end
```

```l2 tests
import test.sl

test "enough of them"
  9 stock!
  "5 sent\n" assert-stdout ( 5 sent )
end

test "too few"
  3 stock!
  "3 sent\n2 missing\n" assert-stdout ( 5 sent )
end
```

<details>
<summary>Hints</summary>

1. `take` leaves how many it took. Give that a name too: `n take let taken in`.
2. Print `taken`. Some are missing when `taken n <`, and `n taken -` is how many.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import fmt.sl
import lang/gvars.sl

global stock

# Takes n pieces out of the stock, or all there are.  How many it took.
[* | n:int] -> [* | taken:int]
word take stock @ min dup stock @ swap - stock! end
must-use

[* | n:int] -> [*]
word sent
  let n in
    n take let taken in
      taken "%d sent\n" printf
      taken n < if n taken - "%d missing\n" printf end
    end
  end
end
```

Worth keeping: mark a word with `must-use` when a caller who drops its result has made a mistake. The
compiler then remembers it for you.

</details>

## wrapping: an overflow on purpose

An `int` has 64 bits. A sum or a product that does not fit loses its high bits, silently.
`--check-overflow` builds a program that stops there. But a hash loses bits on purpose:

<!-- file: hash.sl -->

```l2
import stdlib.sl

[*, addr:ptr | len:int] -> [* | hash:int]
word fnv1a
  let s:str in
    0xcbf29ce484222325
    s.len for i in s.ptr i + u8@ bxor 0x100000001b3 * end
  end
end

word main
  "hello" fnv1a puti cr
  0
end
```

```bash
l2s hash.sl --check-overflow -o hash
./hash || echo "status $?"
```

```text
[info] built hash
error: integer overflow in word: fnv1a (hash.sl:7): -3750763034362895539 * 1099511628211
status 134
```

`wrapping` after the `end` says that this word may do it. Then the option checks every other
word, and not this one:

```bash
sed '0,/^end$/s//end wrapping/' hash.sl > hash2.sl
tail -n +9 hash2.sl | head -n 1
l2s hash2.sl --check-overflow -o hash2
./hash2
```

```text
end wrapping
[info] built hash2
-6615550055289275125
```

### Try it: this one may

<!-- exercise: mix --check-overflow -->

`mix` makes a number that looks random from another one. It is meant to lose the high bits. But
the tests are built with `--check-overflow`, and they stop there. Say that this word may do it.

```l2 start
import stdlib.sl

[* | n:int] -> [* | m:int]
word mix 6364136223846793005 * 1442695040888963407 + end
```

```l2 tests
import test.sl

test "of 0, 1 and 2"
  0 mix 1442695040888963407 assert=
  1 mix 7806831264735756412 assert=
  2 mix -4275776585127002199 assert=
end
```

<details>
<summary>Hints</summary>

1. It is not the code that is wrong. The word needs a modifier.
2. It stands after the `end`: `wrapping`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl

[* | n:int] -> [* | m:int]
word mix 6364136223846793005 * 1442695040888963407 + end wrapping
```

Worth keeping: a modifier says what you mean, to the compiler and to the next reader.

</details>

## pure: a word that only computes

A *pure* word reads its inputs and gives its outputs. It prints nothing, and touches no memory but
its own locals. The compiler checks that:

<!-- file: notpure.sl -->

```l2
# docs:skip-check (it has a mistake on purpose)
import stdlib.sl
import lang/gvars.sl

global calls

[*, base:int | n:int] -> [* | r:int]
word power
  1 calls+!
  let base n in 1 n for base * end end
end
pure

word main 36 6 power puti cr 0 end
```

```bash
l2s notpure.sl -o notpure || echo "status $?"
```

```text
error[definition-pure-error]: 'power' is pure, but it calls 'calls+!', which is not pure
  --> /home/you/notpure.sl:9:5
    |
  9 |   1 calls+!
    |     ^^^^^^^

1 error(s) emitted
status 1
```

What do you get for it? When the arguments are numbers in the source, the compiler makes the call
itself. Without the counter, the program has the result in it, and no call:

<!-- file: power.sl -->

```l2
import stdlib.sl

[*, base:int | n:int] -> [* | r:int]
word power let base n in 1 n for base * end end end pure

word main 36 6 power puti cr 0 end
```

```output
2176782336
```

```bash
l2s --emit-asm -o power.asm power.sl
grep -c "call w_power" power.asm
grep "2176782336" power.asm
```

```text
[info] wrote power.asm
0
    mov rax, 2176782336
```

So `36 6 power` in a loop costs nothing, and you need no table of powers written by hand.

## inline: no call at all

`inline word` puts a copy of the body at each call:

```l2
# docs:skip-check (a part of examples/tutorials/shortid/shortid.sl)
# 0 to 9, then a to z.
[* | d:int] -> [* | char:int]
inline word digit dup 10 < if '0' + else 10 - 'a' + end end
```

Use it for a very small word in a hot loop, and measure. l2s puts small words in place by itself
at every level but `-O0`, so it is seldom needed: see [performance.md](performance.md). An inline word cannot
call itself. The opposite is `noinline`.

## never: a promise about what is called

A word that plays sound must be ready in time, each time. So it may not take memory, and it may not
wait for the system. The next person who works on it does not know that. `lang/never.sl` turns the rule
into a modifier. `no-alloc` promises that the word takes no memory, `never syscall` that it makes no
system call, and `never NAME` that it does not call that word. All of this counts for the words it
calls too, and for those that they call:

<!-- file: play.sl -->

```l2
# docs:skip-check (it has a mistake on purpose)
import stdlib.sl
import str.sl
import lang/never.sl

[* | sample:int] -> [* | sample:int]
word louder 3 * -32768 max 32767 min end no-alloc

[* | name:str] -> [*]
word tell "now: " 2swap str_cat 2dup puts str_free end

[* | sample:int] -> [* | sample:int]
word play "sample" tell louder end no-alloc

word main 20000 play puti cr 0 end
```

```bash
l2s play.sl -o play 2>&1 | grep '^error' | sed 's/ (called.*//'
```

```text
error[promise-broken]: 'play' is no-alloc, but takes memory: play -> tell -> str_cat -> halloc
```

The message shows the way from the word to the call. The compiler checks this in the source, so a promise
costs nothing in the program. Some calls it cannot follow, such as one of a C function. For those you give your
own word: `trust labs no-alloc`. [The reference](../reference/modifiers.md#promises-langneversl) has the
rules.

### Try it: keep the promise

<!-- exercise: stars -->

`stars` shall write n stars into the buffer it is given, and leave them as a string: the
buffer's address, and n. It promises to take no memory. There is only the effect yet. Write
the whole word, with the promise.

```l2 start
import stdlib.sl
import lang/never.sl

[*, buffer:ptr | n:int] -> [* | s:str]
```

```l2 tests
import test.sl

test "three, and none"
  16 alloc let b in
    b 3 stars "***" assert-str=
    b 0 stars "" assert-str=
    b 16 free
  end
end

[*, buffer:ptr | n:int] -> [* | s:str]
word promised stars end no-alloc
```

<details>
<summary>Hints</summary>

1. A loop over n writes one byte in each round: `buffer i + '*' u8!`. At the end the address and
   n are the string.
2. The promise stands after the word's `end`: `end no-alloc`. A version with `str_repeat`
   would break it.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import lang/never.sl

[*, buffer:ptr | n:int] -> [* | s:str]
word stars
  let buffer n in
    n for i in buffer i + '*' u8! end
    buffer n
  end
end no-alloc
```

Worth keeping: a word that gets its buffer from the caller needs no memory of its own, and can promise
it.

</details>

## max-stack: a promise about the stacks

A thread with a small stack must not run over it. How much a word takes, with all that it calls,
is hard to see in the source. `lang/max_stack.sl` lets the compiler add it up:

<!-- file: report.sl -->

```l2
# docs:skip-check (it has a mistake on purpose)
import stdlib.sl
import lang/max_stack.sl

[* | n:int] -> [*]
word report "so far: " write_buf puti cr end max-stack 64

word main 7 report 0 end
```

```bash
l2s report.sl -o report 2>&1 | grep '^error' | sed 's/, but.*//'
```

```text
error[max-stack-broken]: 'report' promises max-stack 64
```

The message goes on with what it can take, and with the way that goes deepest: `report 16 -> puti 64`.
With `max-stack 256` the program compiles, and stays
as it was: this promise costs nothing either. `l2 stack-depth report.sl` prints the numbers for a
whole program. A word that calls itself needs your word for how often:
`trust fib max-nested 25`. [The reference](../reference/modifiers.md#promises-about-the-stacks-langmax_stacksl)
has the rules, and a thread whose stack is just as large as it must be.

## hook: a word that can be exchanged

A library wants to say something, but the program decides where it goes: to the terminal, to a file, or nowhere.
With `lang/hook.sl` the library's word is a *hook*, and `is` gives it another meaning while the program runs:

<!-- file: report.sl -->

```l2
import stdlib.sl
import lang/hook.sl

# Called for each thing worth telling.
[* | text:str] -> [*]
hook report &puts

[*] -> [*]
word work "half done" report end

[* | text:str] -> [*]
word loud "!! " write_buf puts end

[* | text:str] -> [*]
word quiet 2drop end

word main
  work
  &loud is report  work
  report.handler@ let before in
    &quiet is report  work
    before is report  work
  end
  0
end
```

```output
half done
!! half done
!! half done
```

`hook NAME` takes the effect above it. `&puts` is what it does at first. `is` refuses a word
with another number of cells. `report.handler@` leaves what it does now, so that you can put it back. A call costs one jump
more than that of an ordinary word. A test can put a word of its own in the place of one that uses the
network.

### Try it: nobody sends anything

<!-- exercise: send -->

`remind` sends a message to each name in a list. A test must not send anything. So `send` shall
be a hook, and at first it prints. Only that word has to be changed.

```l2 start
import stdlib.sl
import str.sl
import lang/hook.sl

[* | name:str] -> [*]
word print-message "message to " write_buf puts end

[* | name:str] -> [*]
word send print-message end

[* | names:List(str)] -> [*]
word remind foreach send end end
```

```l2 tests
import test.sl
import lang/gvars.sl

global seen

[* | name:str] -> [*]
word count 2drop 1 seen+! end

[*] -> [* | names:ptr]
word names "Ann,Bo,Cy" ',' split_char end

test "at first it prints"
  "message to Ann\nmessage to Bo\nmessage to Cy\n" assert-stdout ( names dup remind strlist_free )
end

test "with another handler nothing is sent"
  &count is send
  "" assert-stdout ( names dup remind strlist_free )
  seen @ 3 assert=
end
```

<details>
<summary>Hints</summary>

1. `hook send` takes the effect above it. It has no body and no `end`.
2. What it does at first stands after the name, as an address: `&print-message`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import str.sl
import lang/hook.sl

[* | name:str] -> [*]
word print-message "message to " write_buf puts end

[* | name:str] -> [*]
hook send &print-message

[* | names:List(str)] -> [*]
word remind foreach send end end
```

Worth keeping: a hook is the place where a program, or a test, may put a word of its own.

</details>

## Ready-made modifiers

`lang/modifiers.sl` has some more. `traced` prints when a word starts and when it is left, `timed` how
long it took:

<!-- file: traced.sl -->

```l2
import stdlib.sl
import lang/modifiers.sl

[* | n:int] -> [* | n:int]
word half 2 / end traced

[* | n:int] -> [* | n:int]
word capped dup 9 > if drop 9 ret end half end traced

word main
  20 capped puti cr
  6 capped puti cr
  0
end
```

```bash
l2s traced.sl -o traced
./traced
```

```text
[info] built traced
> capped
< capped
9
> capped
> half
< half
< capped
3
```

The lines are on stderr, so they do not mix with a program's output. `capped` is left at its `ret`
the first time, and the modifier saw that too.

## Your own, in one line

`wrap-modifier` of `lang/modifiers.sl` makes a modifier that runs a text of code before and after a
word. `check-modifier` makes one that looks at the word while the program is compiled:

<!-- file: own.sl -->

```l2
# docs:skip-check (it has a mistake on purpose)
import stdlib.sl
import lang/modifiers.sl

# An error when the word has more than 12 tokens.
[* | def:any] -> [*]
word short-check
  ct-def-tokens syntax-length 12 > if "this word is too long to be `short`" ct-modifier-error end
end
compile-only

[*] -> [*]
word modifiers
  "line-after" nil "cr" wrap-modifier
  "short" "short-check" check-modifier
end
compile-only
compile-time modifiers

[*, a:any | b:any] -> [*]
word print-sum + puti end line-after

[*, w:any | h:any] -> [* | n:int]
word area * end short

[*, w:any, h:any | d:any] -> [* | n:int]
word volume let w h d in w 0 > h 0 > and d 0 > and if w h * d * else 0 end end end short

word main 1 2 print-sum 3 4 area puti cr 0 end
```

```bash
l2s own.sl -o own || echo "status $?"
```

```text
error[definition-modifier-error]: this word is too long to be `short`
  --> /home/you/own.sl:27:84
     |
  27 | word volume let w h d in w 0 > h 0 > and d 0 > and if w h * d * else 0 end end end short
     |                                                                                    ^^^^^
     | = note: compile-time stack: _md-check-h -> ct-modifier-later -> short-check -> ct-modifier-error

1 error(s) emitted
status 1
```

`compile-only` words run in the compiler. `compile-time modifiers` runs that word at once, so the
two names are there for the lines after it. In the text for `wrap-modifier`, `{name}` stands for the
word's name.

### Try it: before and after

<!-- exercise: boxed -->

Make a modifier `boxed`: a word that has it prints "[" before it runs and "]" after it, with no
line breaks. The line for `line-after` shows how.

```l2 start
import stdlib.sl
import lang/modifiers.sl

[*] -> [*]
word modifiers
  "line-after" nil "cr" wrap-modifier
end
compile-only
compile-time modifiers
```

```l2 tests
import test.sl

[* | n:int] -> [*]
word show puti end boxed

[*, a:int | b:int] -> [*]
word show-sum + puti end boxed line-after

test "a number in a box"
  "[7]" assert-stdout ( 7 show )
end

test "two modifiers"
  "[5]\n" assert-stdout ( 2 3 show-sum )
end
```

<details>
<summary>Hints</summary>

1. `wrap-modifier` takes the name, the code before and the code after. Each is a text, or `nil`
   for none.
2. The code before is `"[" write_buf`. In a string its quotes are written `\"`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import lang/modifiers.sl

[*] -> [*]
word modifiers
  "line-after" nil "cr" wrap-modifier
  "boxed" "\"[\" write_buf" "\"]\" write_buf" wrap-modifier
end
compile-only
compile-time modifiers
```

Worth keeping: what many words do before and after their work belongs in a modifier, not in the words.

</details>

## Your own, with an argument

`shortid` prints some numbers at the end: how many names, how many clashes. Each comes from a word.
It would be nice to write the label next to the word, and nothing else:

```l2
# docs:skip-check (a part of examples/tutorials/shortid/shortid.sl)
[*] -> [* | n:int]
word names-read names @ end stat "names"
[*] -> [* | n:int]
word ids-taken clashes @ end stat "clashes"
```

`stat` is a modifier of the program. `ct-modifier-define` makes one from four things: its name,
the compile-only word that handles it, its place (`"prefix"`, `"suffix"` or `"both"`), and a list
of what it may stand on:

```l2
# docs:skip-check (a part of examples/tutorials/shortid/shortid.sl)
# stat LABEL: the word's number is a line of print-stats.
[* | h:any] -> [*]
word stat-h "stat" ct-parser-consume token-lexeme ct-def-tag end
compile-only
```

The handler gets the definition as a *handle*. It reads its argument from the source with
`ct-parser-consume`, and ties it to the word: `ct-def-tag` takes the handle, a name for the tag and
a value.

Later, `ct-defs-tagged` gives all words with the tag, in the order of the source. A
compile-time word goes over them, and writes the word `print-stats`:

```l2
# docs:skip-check (a part of examples/tutorials/shortid/shortid.sl)
# Defines print-stats: a line on stderr for each word marked with stat.
[*] -> [*]
word gen-print-stats
  "word print-stats " let source in
    "stat" ct-defs-tagged let words in
      words list-length for i in
        words i list-get let h in
          source h ct-tags-of "stat" map-get drop string-append " " string-append
          h ct-def-name string-append " \"%s: %d\n\" eprintf " string-append source!
        end
      end
    end
    source "end" string-append ct-def-register-source drop
  end
end
compile-only
compile-time gen-print-stats
```

For our two words the text is this:

```
word print-stats "names" names-read "%s: %d\n" eprintf "clashes" ids-taken "%s: %d\n" eprintf end
```

You can now add a third number with one line, and never touch `print-stats`. Commands, routes of a
server and tests can be collected in the same way. Here is the program at work:

```bash
cat examples/tutorials/shortid/shortid.stdin
l2s examples/tutorials/shortid/shortid.sl -o shortid
./shortid < examples/tutorials/shortid/shortid.stdin
```

```text
alpha
beta
alpha

https://example.org/a/long/path
[info] built shortid
f34u23 alpha
fpffdz beta
f34u23 alpha
j4ux45 
rcnzpz https://example.org/a/long/path
names: 5
clashes: 0
```

## A lint: a rule of the project

A modifier changes one word. A *plugin* sees the whole program, and the program's source does not
change for it. A *lint* is a plugin that gives warnings.

The project's rule is: every word has an effect. The lint is a file in
`plugins/lint/`, and its name is the file's name:

```l2
# docs:skip-check (a part of examples/tutorials/shortid/plugins/lint/documented.sl)
# A warning at each word without an effect; main needs none, and what a macro
# made has no line of its own.
[* | defs:any] -> [*]
word check
  let defs in
    defs list-length for i in
      defs i list-get
      let h in
        h ct-def-name "main" string-equal? if continue end
        h ct-def-made-by nil? not if continue end
        h ct-def-effect swap drop nil? if
          "documented" "'" h ct-def-name string-append "' has no effect" string-append h ct-lint-warn
        end
      end
    end
  end
end compile-only

[*] -> [*]
word plugin-init "documented" "check" ct-lint-define end compile-only
```

The compiler runs `plugin-init` when it loads the file. `ct-lint-define` names the word to
call when the program is compiled. That word gets a list with the handles of the program's own
definitions, not the library's, and asks each for its effect. `ct-lint-warn` takes the lint's
name, the text, and a place: here the definition itself.

`-W NAME` turns a lint on. The compiler finds the file in the working directory's `plugins/lint/`:

```bash
cp -r examples/tutorials/shortid project
cd project
echo 'word twice dup + end' >> shortid.sl
l2s -W documented shortid.sl -o shortid
```

```text
warning[warning-effect-missing]: 'twice' has no effect above it
  --> /home/you/project/shortid.sl:127:1
      |
  127 | word twice dup + end
      | ^^^^
warning[warning-documented]: 'twice' has no effect
  --> /home/you/project/shortid.sl:127:1
      |
  127 | word twice dup + end
      | ^^^^

2 warning(s) emitted
[info] built shortid
```

## A plugin that adds a word

A plugin can also add to the program. This one gives it a word `version`:

```l2
# docs:skip-check (a part of examples/tutorials/shortid/plugins/stamp.sl)
[*] -> [*]
word plugin-init
  ct-plugin-arg dup nil? if drop "unknown" end
  let text in
    "[*] -> [*, addr:ptr | len:int]\nword version \"" text string-append "\" end" string-append
    ct-def-register-source drop
  end
end compile-only
```

`-p NAME=ARG` loads `plugins/NAME.sl`, and `ct-plugin-arg` is the ARG. The program must compile
without the plugin too, so it has a `version` of its own. `priority -1` makes it the weaker one: when
there is another, that one is taken:

```l2
# docs:skip-check (a part of examples/tutorials/shortid/shortid.sl)
# The build's (build.sl gives it with the plugin stamp), else this one.
[*] -> [*, addr:ptr | len:int]
priority -1
word version "development" end
```

```bash
cd project
l2s shortid.sl -o mine
./mine --version
l2s -p stamp=1.2 shortid.sl -o release
./release --version
```

```text
warning[warning-effect-missing]: 'twice' has no effect above it
  --> /home/you/project/shortid.sl:127:1
      |
  127 | word twice dup + end
      | ^^^^

1 warning(s) emitted
[info] built mine
development
warning[warning-effect-missing]: 'twice' has no effect above it
  --> /home/you/project/shortid.sl:127:1
      |
  127 | word twice dup + end
      | ^^^^

1 warning(s) emitted
[info] built release
1.2
```

`l2s -p` needs no change in the source. That is the difference from a macro or a modifier, which
the program imports. A profiler, a coverage tool and a test runner come as such plugins with l2s:
`-p test` runs the tests of a program.

## The build script

Nobody types these options each time. `build.sl` does it, and every build has the same rules
([build.md](build.md) has the whole story):

```l2
# docs:skip-check (a part of examples/tutorials/shortid/build.sl)
# The compilation: every lint l2s has, the project's own, and no warning.
[*] -> [* | c:ptr]
word shortid
  compilation-new
  "shortid.sl" compilation-add-file
  "-W all -W documented --Werror" compilation-flags
end

# "stamp=VERSION", from the command line.
[*] -> [*, addr:ptr | len:int]
word stamp
  "VERSION" build-option not if 2drop "development" end
  let version:str in "stamp=" version str_cat end
end
```

`stamp compilation-plugin` in `main` hands the plugin on. `--Werror` makes a warning an error, so the word without a
comment stops the build:

```bash
cd project
l2 build || echo "status $?"
sed -i '$d' shortid.sl
l2 build . -- VERSION=1.2
build/shortid --version
```

```text
[build] all
error[warning-effect-missing]: 'twice' has no effect above it
  --> /home/you/project/shortid.sl:127:1
error[warning-unused]: 'twice' is never used
  --> /home/you/project/shortid.sl:127:1
error[warning-documented]: 'twice' has no effect
  --> /home/you/project/shortid.sl:127:1
build: build/shortid failed (status 1)
status 1
[build] all
1.2
```

## Which one do I need?

- Something is true of a word, and the compiler can use it or check it: a built-in modifier.
- Something must never happen in a word, however deep: `lang/never.sl`.
- What a word does is decided while the program runs: a hook.
- The same thing happens around, or for, many words: a modifier of your own.
- A rule for the whole program, or something the source should not know about: a plugin.
- Options, files and steps: the build script.

A plugin runs in the compiler, with your rights. Load only what you would run.

## Exercises

1. Make a modifier `loud` for `traced.sl`: it prints `!` and the word's name before the word runs.
2. Mark a word with `leaf` of `lang/modifiers.sl`. What does the compiler say when the word calls
   another one?
3. Write a lint `short-names`: a warning for a word whose name has more than 20 letters.

### Solutions

1. One line with `wrap-modifier`:

```l2
import stdlib.sl
import lang/modifiers.sl

[*] -> [*]
word modifiers "loud" "\"!{name}\" puts" nil wrap-modifier end
compile-only
compile-time modifiers

[* | n:int] -> [* | n:int]
word half 2 / end loud

word main 10 half puti cr 0 end
```

```output
!half
5
```

2. An error: a `leaf` word may only use inline and `:asm` words.

<!-- file: leaf.sl -->

```l2
# docs:skip-check (it has a mistake on purpose)
import stdlib.sl
import lang/modifiers.sl

[* | n:int] -> [*]
word show puti cr end

[*, a:any | b:any] -> [*]
word show-sum + show end leaf

word main 1 2 show-sum 0 end
```

```bash
l2s leaf.sl -o leaf || echo "status $?"
```

```text
error[definition-modifier-error]: a leaf word calls no other word; this one calls 'show'
  --> /home/you/leaf.sl:9:26
    |
  9 | word show-sum + show end leaf
    |                          ^^^^
    | = note: compile-time stack: _md-check-h -> ct-modifier-later -> _md-leaf-do -> ct-modifier-error

1 error(s) emitted
status 1
```

3. The file is `plugins/lint/short-names.sl`:

<!-- run -->

```bash
mkdir -p plugins/lint
```

The loop is the one of `documented`:

<!-- file: plugins/lint/short-names.sl -->

```l2
# docs:skip-check (a plugin, not a program)
import core/core.sl

[* | defs:any] -> [*]
word check
  let defs in
    defs list-length for i in
      defs i list-get let h in
        h ct-def-name string-length 20 > if
          "short-names" "a long name: " h ct-def-name string-append h ct-lint-warn
        end
      end
    end
  end
end compile-only

[*] -> [*]
word plugin-init "short-names" "check" ct-lint-define end compile-only
```

<!-- file: long.sl -->

```l2
import stdlib.sl

[*] -> [* | n:int]
word the-number-of-the-answer 42 end

word main the-number-of-the-answer puti cr 0 end
```

```bash
l2s -W short-names long.sl -o long
```

```text
warning[warning-short-names]: a long name: the-number-of-the-answer
  --> /home/you/long.sl:4:1
    |
  4 | word the-number-of-the-answer 42 end
    | ^^^^

1 warning(s) emitted
[info] built long
```

## Next steps

- [macros.md](macros.md) and [ct_dsl.md](ct_dsl.md): more code that runs in the compiler.
- [performance.md](performance.md): what `inline` and `pure` bring, measured.
- [build.md](build.md): build scripts with more than one program.
- [Modifiers](../reference/modifiers.md) and
  [plugins](../reference/compilation.md#plugins) in the reference.
