# Build scripts

One program needs one command: `l2s app.sl -o app`. A project has more: two programs, a
library, tests, options that nobody wants to type. In L2 you write that down as a program
too, `build.sl`, and `l2 build` runs it. There is no other language to learn.

This tutorial makes the build script of a small project. The
[reference](../reference/build.md) lists all the words.

## The project

Two programs share a file. (`mkdir -p shop/src` makes the directories.)

<!-- run -->

```bash
mkdir -p shop/src
```

<!-- file: shop/src/prices.sl -->

```l2
import stdlib.sl

#with-tax [* | cents:int] -> [* | cents:int]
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

## Targets

A script like this compiles everything each time. A table of *targets* does only what is
needed. A target has a name, what it is made from, and what must be there before it:

<!-- file: shop/build.sl -->

```l2
import stdlib.sl
import build.sl

#program [* | name:str] -> [* | c]
# The compilation of src/NAME.sl into build/NAME.
word program
    let name:str in
        "src/" name str_cat ".sl" str_cat "build/" name str_cat let source:str output:str in
            compilation-new source compilation-add-file output compilation-output
            2 compilation-opt
        end
    end
end

#run-tests [*] -> [* | code]
word run-tests "test \"$(build/total)\" = 2091 && echo tests passed" build-sh end

word main
    "build" mkdir_p ignore
    targets-new
    "all" 0 target-add "label" target-dep "total" target-dep
    "label" "label" program target-compile "src/prices.sl" target-input
    "total" "total" program target-compile "src/prices.sl" target-input
    "test" q( run-tests ) target-add "total" target-dep
    "clean" q( "build" rm_tree ) target-add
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
