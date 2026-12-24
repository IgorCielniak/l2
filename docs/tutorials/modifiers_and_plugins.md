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

`save` writes a file. It gives 0, or a negative error number. It is easy to forget the number:

<!-- file: save.sl -->

```l2
# docs:skip-check (it has a mistake on purpose)
import stdlib.sl
import fs.sl

#save [*, path, path_len, text | text_len] -> [* | res]
# 0, or a negative errno.
word save file_write 0 min end
must-use

word main
  "/no/such/dir/ids.txt" "abc\n" save drop
  "saved" puts
  0
end
```

A modifier is a word on the definition's last line, after its `end`, or on the line below. A few,
such as `inline`, go in front. `must-use` says that a caller must look at the result:

```bash
l2s save.sl -o save
./save
```

```text
warning[warning-must-use]: the result of 'save' is dropped: handle it, or drop it with `ignore`
  --> /home/you/save.sl:11:39
     |
  11 |   "/no/such/dir/ids.txt" "abc\n" save drop
     |                                       ^^^^

1 warning(s) emitted
[info] built save
saved
```

The program lied, and the warning told you where. Test the result, or write `ignore` in the place
of `drop` when it really does not matter. The words of the standard library that can fail are
marked in this way too.

## wrapping: an overflow on purpose

An `int` has 64 bits. A sum or a product that does not fit loses its high bits, silently.
`--check-overflow` builds a program that stops there. But a hash loses bits on purpose:

<!-- file: hash.sl -->

```l2
import stdlib.sl

#fnv1a [*, addr | len] -> [* | hash]
word fnv1a
  let s:str in
    0xcbf29ce484222325
    s.len for i in s.ptr i + c@ bxor 0x100000001b3 * end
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

## pure: a word that only computes

A *pure* word reads its inputs and gives its outputs. It prints nothing, and touches no memory but
its own locals. The compiler checks that:

<!-- file: notpure.sl -->

```l2
# docs:skip-check (it has a mistake on purpose)
import stdlib.sl
import gvars.sl

global calls

#power [*, base | n] -> [* | r]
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

#power [*, base | n] -> [* | r]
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
#digit [* | d] -> [* | char]
# 0 to 9, then a to z.
inline word digit dup 10 < if '0' + else 10 - 'a' + end end
```

Use it for a very small word in a hot loop, and measure. l2s puts small words in place by itself
at every level but `-O0`, so it is seldom needed: see [performance.md](performance.md). An inline word cannot
call itself. The opposite is `noinline`.

## Ready-made modifiers

`modifiers.sl` has some more. `traced` prints when a word starts and when it is left, `timed` how
long it took:

<!-- file: traced.sl -->

```l2
import stdlib.sl
import modifiers.sl

#half [* | n] -> [* | n]
word half 2 / end traced

#capped [* | n] -> [* | n]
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

`wrap-modifier` of `modifiers.sl` makes a modifier that runs a text of code before and after a
word. `check-modifier` makes one that looks at the word while the program is compiled:

<!-- file: own.sl -->

```l2
# docs:skip-check (it has a mistake on purpose)
import stdlib.sl
import modifiers.sl

#short-check [* | def] -> [*]
# An error when the word has more than 12 tokens.
word short-check
  ct-def-tokens syntax-length 12 > if "this word is too long to be `short`" ct-modifier-error end
end
compile-only

#modifiers [*] -> [*]
word modifiers
  "line-after" nil "cr" wrap-modifier
  "short" "short-check" check-modifier
end
compile-only
compile-time modifiers

#print-sum [*, a | b] -> [*]
word print-sum + puti end line-after

#area [*, w | h] -> [* | n]
word area * end short

#volume [*, w, h | d] -> [* | n]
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

## Your own, with an argument

`shortid` prints some numbers at the end: how many names, how many clashes. Each comes from a word.
It would be nice to write the label next to the word, and nothing else:

```l2
# docs:skip-check (a part of examples/tutorials/shortid/shortid.sl)
#names-read [*] -> [* | n]
word names-read names @ end stat "names"
#ids-taken [*] -> [* | n]
word ids-taken clashes @ end stat "clashes"
```

`stat` is a modifier of the program. `ct-modifier-define` makes one from four things: its name,
the compile-only word that handles it, its place (`"prefix"`, `"suffix"` or `"both"`), and a list
of what it may stand on:

```l2
# docs:skip-check (a part of examples/tutorials/shortid/shortid.sl)
#stat-h [* | h] -> [*]
# stat LABEL: the word's number is a line of print-stats.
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
#gen-print-stats [*] -> [*]
# Defines print-stats: a line on stderr for each word marked with stat.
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
    source "end" string-append ct-definition-register-source drop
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

The project's rule is: every word has an effect comment. The lint is a file in
`plugins/lint/`, and its name is the file's name:

```l2
# docs:skip-check (a part of examples/tutorials/shortid/plugins/lint/documented.sl)
#check [* | defs] -> [*]
# A warning at each word without an effect; main needs none, and what a macro
# made has no line of its own.
word check
  let defs in
    defs list-length for i in
      defs i list-get
      let h in
        h ct-def-name "main" string-equal? if continue end
        h ct-def-made-by nil? not if continue end
        h ct-def-effect swap drop nil? if
          "documented" "'" h ct-def-name string-append "' has no effect comment" string-append h ct-lint-warn
        end
      end
    end
  end
end compile-only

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
warning[warning-documented]: 'twice' has no effect comment
  --> /home/you/project/shortid.sl:132:1
      |
  132 | word twice dup + end
      | ^^^^

1 warning(s) emitted
[info] built shortid
```

## A plugin that adds a word

A plugin can also add to the program. This one gives it a word `version`:

```l2
# docs:skip-check (a part of examples/tutorials/shortid/plugins/stamp.sl)
word plugin-init
  ct-plugin-arg dup nil? if drop "unknown" end
  let text in
    "#version [*] -> [*, addr | len]\nword version \"" text string-append "\" end" string-append
    ct-definition-register-source drop
  end
end compile-only
```

`-p NAME=ARG` loads `plugins/NAME.sl`, and `ct-plugin-arg` is the ARG. The program must compile
without the plugin too, so it has a `version` of its own. `priority -1` makes it the weaker one: when
there is another, that one is taken:

```l2
# docs:skip-check (a part of examples/tutorials/shortid/shortid.sl)
#version [*] -> [*, addr | len]
# The build's (build.sl gives it with the plugin stamp), else this one.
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
[info] built mine
development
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
#shortid [*] -> [* | c]
# The compilation: every lint l2s has, the project's own, and no warning.
word shortid
  compilation-new
  "shortid.sl" compilation-add-file
  "-W all -W documented --Werror" compilation-flags
end

#stamp [*] -> [*, addr | len]
# "stamp=VERSION", from the command line.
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
error[warning-unused]: 'twice' is never used
  --> /home/you/project/shortid.sl:132:1
error[warning-documented]: 'twice' has no effect comment
  --> /home/you/project/shortid.sl:132:1
build: build/shortid failed (status 1)
status 1
[build] all
1.2
```

## Which one do I need?

- Something is true of a word, and the compiler can use it or check it: a built-in modifier.
- The same thing happens around, or for, many words: a modifier of your own.
- A rule for the whole program, or something the source should not know about: a plugin.
- Options, files and steps: the build script.

A plugin runs in the compiler, with your rights. Load only what you would run.

## Exercises

1. Make a modifier `loud` for `traced.sl`: it prints `!` and the word's name before the word runs.
2. Mark a word with `leaf` of `modifiers.sl`. What does the compiler say when the word calls
   another one?
3. Write a lint `short-names`: a warning for a word whose name has more than 20 letters.

### Solutions

1. One line with `wrap-modifier`:

```l2
import stdlib.sl
import modifiers.sl

word modifiers "loud" "\"!{name}\" puts" nil wrap-modifier end
compile-only
compile-time modifiers

#half [* | n] -> [* | n]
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
import modifiers.sl

#show [* | n] -> [*]
word show puti cr end

#show-sum [*, a | b] -> [*]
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
import core.sl

#check [* | defs] -> [*]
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

word plugin-init "short-names" "check" ct-lint-define end compile-only
```

<!-- file: long.sl -->

```l2
import stdlib.sl

#the-number-of-the-answer [*] -> [* | n]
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
