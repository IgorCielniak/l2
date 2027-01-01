# Projects and build scripts

One program needs one command: `l2s app.sl -o app`. A project has more: several files, tests, code
of other people. `l2 new` makes one that builds without a script. Later, with two programs, a
library, or options that nobody wants to type, you write down how it is built. In L2 that is a
program too, `build.sl`, and `l2 build` runs it. There is no other language to learn.

## A project in one command

```bash
l2 new bakery
cd bakery
l2 run
l2 test
```

```text
created bakery: project.sl, src/main.sl, tests/hello.sl
next: cd bakery && l2 run
Hello from bakery!
PASS /home/you/bakery/tests/hello.sl
1 passed, 0 failed
```

- `src/main.sl` is the program. `l2 build` makes `build/bakery` of it, and `l2 run` starts that
  too.
- `project.sl` holds the options for the compiler, such as `flags "-o build/bakery"`, and imports
  `src/main.sl`.
- Each program in `tests/` is run by `l2 test`. What it prints must be the same as the file
  `NAME.expected` beside it. ([testing.md](testing.md) shows tests that check single words.)

## Code of other people

A library is a git repository. Here is a small one, in a folder beside the project:

<!-- run -->

```bash
mkdir sizes
```

<!-- file: sizes/sizes.sl -->

```l2
import stdlib.sl

# How many kilobytes that are.
[* | bytes:int] -> [* | n:int]
word kilobytes 1000 / end
```

<!-- run -->

```bash
cd sizes
git init -q
git add sizes.sl
git -c user.name=You -c user.email=you@example.com commit -q -m "sizes"
```

`l2 add` takes the address of a repository, in most cases one that begins with `https://`:

<!-- file: bakery/src/main.sl -->

```l2
# docs:skip-check (it imports the library)
import stdlib.sl
import sizes/sizes.sl

word main 12345 kilobytes puti " kB" puts 0 end
```

```bash
cd bakery
l2 add ../sizes
l2 run
```

```text
l2: fetching sizes from ../sizes
added sizes: import sizes/FILE.sl
12 kB
```

The code is in `deps/sizes` now. `l2.lock` holds its exact version, so everybody who builds the
project gets the same one. Keep that file in your repository. `l2 update` goes to the newest
version. It first says what changes for your program, and changes nothing when the program would
not work with it.

Before you trust a library, ask what it can do. `l2 audit` follows every call in it:

<!-- not run: it needs a sandbox, which not every test machine has -->

```bash
cd bakery
l2 audit
```

```text
sizes  c6078f4cd6b9  1 file, 1 definition
    reaches nothing outside of the program
```

It opens no files, uses no network and starts no programs. If it did, you would see the word
that does it, and its line. [The tools](../tools.md#what-a-dependency-can-do) explain the rest.

The rest of this page is about `build.sl`. The [reference](../reference/build.md) lists all its
words.

## Two programs and a file they share

This is the project for the script. (`mkdir -p shop/src` makes the directories.)

<!-- run -->

```bash
mkdir -p shop/src
```

<!-- file: shop/src/prices.sl -->

```l2
import stdlib.sl

[* | cents:int] -> [* | cents:int]
word with-tax let cents in cents cents 23 * 100 / + end end
```

<!-- file: shop/src/label.sl -->

```l2
# docs:skip-check (a file of the project)
import ./prices.sl
word main "price: " write_buf 500 with-tax puti cr 0 end
```

<!-- file: shop/src/total.sl -->

```l2
# docs:skip-check (a file of the project)
import ./prices.sl
word main 500 with-tax 1200 with-tax + puti cr 0 end
```

## The first script

A *compilation* is one run of the compiler. Make one, say what it should do, and run it:

<!-- file: shop/build.sl -->

```l2
import stdlib.sl
import build.sl

word main
    "build" mkdir_p ignore
    compilation-new
    "src/label.sl" compilation-add-file
    "build/label" compilation-output
    2 compilation-opt
    let c in
        c compilation-run let status in
            c compilation-print
            c compilation-free
            status
        end
    end
end
```

```bash
cd shop
l2 build
./build/label
```

```text
price: 615
```

`l2 build` compiles the script, runs it in its directory, and ends with its status. Each word
with an option leaves the compilation, so they follow each other. `2 compilation-opt` is
`-O2`. `compilation-flags` takes any other options as text: `"-W all"`.

### Try it: compile it

<!-- exercise: compiled -->

`compiled` shall compile the text of a program into the file `output`, with `-O2`, and leave the
status of the compile. The compilation has to be freed. (`compilation-add-source` adds a text as
`compilation-add-file` adds a file.)

```l2 start
import stdlib.sl
import build.sl

[*, source:str | output:str] -> [* | status:int]
word compiled
  let source:str output:str in
    compilation-new
    # your code goes here
    drop 1
  end
end
```

```l2 tests
import test.sl
import fs.sl
import str.sl
import process.sl

@timeout 10000
test "a program that is right"
  "l2-learn" mkdtemp 0 assert= let dir:str in
    dir "a" path_join let exe:str in
      "import stdlib.sl\nword main 7 end\n" exe compiled 0 assert=
      exe cmd_new let c in c cmd_run 7 assert= c cmd_free end
      exe str_free
    end
    dir rm_tree ignore dir str_free
  end
end

@timeout 10000
test "one that is wrong"
  "l2-learn" mkdtemp 0 assert= let dir:str in
    dir "a" path_join let exe:str in
      "import stdlib.sl\nword main nosuch end\n" exe compiled 1 assert=
      exe str_free
    end
    dir rm_tree ignore dir str_free
  end
end
```

<details>
<summary>Hints</summary>

1. Every word with an option leaves the compilation: `source compilation-add-source output
   compilation-output 2 compilation-opt`.
2. Then name it: `let c in c compilation-run c compilation-free end`. The status stays on the
   stack.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import build.sl

[*, source:str | output:str] -> [* | status:int]
word compiled
  let source:str output:str in
    compilation-new
    source compilation-add-source output compilation-output 2 compilation-opt
    let c in
      c compilation-run
      c compilation-free
    end
  end
end
```

Worth keeping: a build script is an ordinary program, and a compilation is a value in it.

</details>

## Targets

A script like this compiles everything each time. A table of *targets* does only what is
needed. A target has a name, what it is made from, and what must be there before it:

<!-- file: shop/build.sl -->

```l2
import stdlib.sl
import build.sl

# The compilation of src/NAME.sl into build/NAME.
[* | name:str] -> [* | own c:ptr]
word program
    let name:str in
        "src/" name str_cat ".sl" str_cat "build/" name str_cat let source:str output:str in
            compilation-new source compilation-add-file output compilation-output
            2 compilation-opt
        end
    end
end

[*] -> [* | code:int]
word run-tests "test \"$(build/total)\" = 2091 && echo tests passed" build-sh end

word main
    "build" mkdir_p ignore
    targets-new
    "all" 0 target-add "label" target-dep "total" target-dep
    "label" "label" program target-compile "src/prices.sl" target-input
    "total" "total" program target-compile "src/prices.sl" target-input
    "test" q( run-tests ) target-add "total" target-dep
    "clean" q( "build" rm_tree as int ) target-add
    targets-main
end
```

```bash
cd shop
rm -r build
l2 build
l2 build
touch src/label.sl
l2 build
l2 build . -- test
```

```text
[build] label
[build] total
[build] all is up to date
[build] label
[build] test
tests passed
```

- `target-compile` adds a target that a compilation makes. The source and the output of the
  compilation belong to it. What the source *imports* you have to name: `target-input`.
  `"src/**/*.sl" build-glob target-inputs` names all files that fit a pattern.
- `target-add` adds one that a quotation makes, which leaves 0 when all is well. With 0
  instead of a quotation the target only stands for others.
- `target-dep` names a target that has to be made before.
- `targets-main` makes the targets you name after `--`, or else the first. It compiles as
  many programs at once as there are processors.

When nothing has changed, nothing is compiled. `-f` makes the targets all the same, `-j N`
limits how many compilers run, and `--list` prints the names.

### Try it: what comes first

<!-- exercise: steps -->

Three targets write down when they run. `steps` shall make the table: "all" stands for "ship",
"ship" needs "test", and "test" needs "code". So the order is code, test, ship. Only "code" is
there yet.

```l2 start
import stdlib.sl
import build.sl
import lang/gvars.sl

global done

[* | n:int] -> [* | zero:int]
word did done@ 10 * + done! 0 end

[*] -> [* | targets:ptr]
word steps
  targets-new
  "code" q( 1 did ) target-add
end
```

```l2 tests
import test.sl

test "code, test, ship"
  steps "all" targets-run 0 assert=
  done@ 123 assert=
end

test "only what is needed"
  steps "test" targets-run 0 assert=
  done@ 12 assert=
end
```

<details>
<summary>Hints</summary>

1. `"test" q( 2 did ) target-add "code" target-dep` is a target and what it needs. The table
   stays on the stack.
2. A target that only stands for others has 0 in the place of the quotation:
   `"all" 0 target-add "ship" target-dep`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import build.sl
import lang/gvars.sl

global done

[* | n:int] -> [* | zero:int]
word did done@ 10 * + done! 0 end

[*] -> [* | targets:ptr]
word steps
  targets-new
  "all" 0 target-add "ship" target-dep
  "ship" q( 3 did ) target-add "test" target-dep
  "test" q( 2 did ) target-add "code" target-dep
  "code" q( 1 did ) target-add
end
```

Worth keeping: say what a target needs, not in which order to work. The order follows from it.

</details>

### Try it: is it old

<!-- exercise: old -->

`old?` shall tell whether a file has to be made again: when it is not there, or when it is
older than the file it is made from. There is only the effect yet. Write the whole word.
(`build-mtime` leaves the time a file was last written, and a number below 0 for none.)

```l2 start
import stdlib.sl
import build.sl

[*, output:str | input:str] -> [* | bool]
```

```l2 tests
import test.sl
import fs.sl
import str.sl
import time.sl

test "old, new and not there"
  "l2-learn" mkdtemp 0 assert= let dir:str in
    dir "a" path_join dir "b" path_join dir "none" path_join let a:str b:str none:str in
      a "1" file_write ignore
      20 sleep_ms
      b "2" file_write ignore
      a b old? 1 assert=            # a is older than b
      b a old? 0 assert=
      none a old? 1 assert=
      a str_free b str_free none str_free
    end
    dir rm_tree ignore dir str_free
  end
end
```

<details>
<summary>Hints</summary>

1. Two times, and which is smaller. A file that is not there has a time below 0, so it is
   smaller than every other one, and needs no case of its own.
2. `output build-mtime input build-mtime <`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import build.sl

[*, output:str | input:str] -> [* | bool]
word old?
  let output:str input:str in output build-mtime input build-mtime < end
end
```

Worth keeping: all that a build tool knows is which file is newer. `target-compile` and
`target-input` ask this for you.

</details>

## When a compile fails

The message is printed, and the build ends with a status that is not 0:

```bash
cd shop
sed -i 's/1200 with-tax/1200 with-tx/' src/total.sl
l2 build 2>&1 | grep -v '^ '
```

```text
[build] total
error[emission-unknown-word]: unknown word 'with-tx'
build: build/total failed (status 1)
```

A script can also look at the messages itself. `compilation-diagnostic` gives each as a
record: the code, the text, the file and the line.

### Try it: what is wrong with it

<!-- exercise: first-error -->

`first-error` shall leave the line of the first thing the compiler says about a program, and 0
when it says nothing. The compile is there. Look at its diagnostics.

```l2 start
import stdlib.sl
import build.sl

[* | source:str] -> [* | line:int]
word first-error
  let source:str in
    compilation-new source compilation-add-source "--check" compilation-flags let c in
      c compilation-run drop
      # your code goes here
      0
      c compilation-free
    end
  end
end
```

```l2 tests
import test.sl

@timeout 10000
test "line 3"
  "import stdlib.sl\nword main\n  nosuch\n  0\nend\n" first-error 3 assert=
end

@timeout 10000
test "nothing"
  "import stdlib.sl\nword main 0 end\n" first-error 0 assert=
end
```

<details>
<summary>Hints</summary>

1. `c compilation-diagnostic-count` says how many there are. With none, the answer is 0.
2. `c 0 compilation-diagnostic diagnostic-line` is the line of the first one.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import build.sl

[* | source:str] -> [* | line:int]
word first-error
  let source:str in
    compilation-new source compilation-add-source "--check" compilation-flags let c in
      c compilation-run drop
      c compilation-diagnostic-count if c 0 compilation-diagnostic diagnostic-line else 0 end
      c compilation-free
    end
  end
end
```

Worth keeping: a program that compiles others need not read their messages: each is a record.

</details>

## Your own settings

An argument `NAME=VALUE` is a setting. `build-option` reads it, with a flag that tells whether
it is there:

<!-- run -->

```bash
mkdir -p settings
```

<!-- file: settings/build.sl -->

```l2
import stdlib.sl
import build.sl

word main
    "PREFIX" build-option not if 2drop "/usr/local" end
    let prefix:str in "installing into " write_buf prefix puts end
    0
end
```

```bash
l2 build settings
l2 build settings -- PREFIX=/opt
```

```text
installing into /usr/local
installing into /opt
```

## Larger examples

- [examples/build_demo/](../../examples/build_demo/) builds two programs and a library and
  tests them.
- [build.sl](../../build.sl) at the top of the repository builds L2 itself: the compiler, until
  it builds an equal copy of itself, the libraries, some twenty programs, and an install.

A build script may do what any program may. Look at one before you run it.

## Next steps

- [Build scripts](../reference/build.md) in the reference: every word.
- [Files and processes](files.md): `cmd_new`, `mkdir_p`, `walk` and the others that a script
  needs.
- [Testing](testing.md).
