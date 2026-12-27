# Programs and files

What a program is, and the directives that bring other files and settings into it.
(Part of the [language reference](README.md).)

- [`import`](#import)
- [`flags`](#flags)
- [`define`, `ifdef`, `ifndef`, `elsedef`, `endif`](#define-ifdef-ifndef-elsedef-endif)
- [`static-assert`](#static-assert)
- [`embed NAME "path"`](#embed-name-path)
- [`frontend`](#frontend)

A program is a source file and the files it imports. At the top level there are
only definitions and directives (`word`, `:asm`, `macro`, `const`, `extern`,
`import`, `struct`, ...); code outside a definition is an error
(`emission-top-level-form`), except that immediate words and `compile-time` run
there while the file is parsed. A library can ask for such code
([`ct-parser-top-code`](compile_time_api.md#parser-stream)) and make `main` of it: `l2 mux`'s
scripts are written so.

`main` is the entry point. When it returns, the program exits with the value on
top of the data stack as its status (0 when the stack is empty). `exit` ends the
program at once with the status on top of the stack. A program without `main`
is an error (`emission-main-missing`) unless it is built as a library
(`--artifact shared`, `static`, `obj` or `module`). `--check` takes such a file as a
library too: it checks all its words and says `[note] no 'main': checked as a library`.

Only the words `main` reaches are emitted; `--no-dce` emits every word, and
`preserve` keeps one. The data nothing names is left out with them: the globals and
tables of an imported file none of whose data is used, the cells of a `q( ... )` in a
dropped word. A library that is imported and not used so adds nothing to the program. The globals that the program's own file
declares stay ([what stays](compile_time_api.md#assembly-output-control)).

## `import`

`import PATH` includes a file once per compilation, where the parser reaches the
line. The path is searched for in the importing file's directory, then `.`,
`./stdlib`, the `-I` directories, and the compiler's own directory and its
`stdlib/`; so `import stdlib.sl` and `import libs/fn.sl` work from anywhere. A file
next to the importer that hides a stdlib module of the same name is reported; write
`import ./name.sl` to mean the local one. A file never imports itself: in a file
`build.sl`, `import build.sl` is the library's, and `.` and the compiler's own
directory, which may have another project's, are searched last. Nor is a program
(a file that defines `main`) taken for a stdlib module of its name: next to a build
script, `import build.sl` is the library's too, and `./build.sl` names the script.

`import PATH as P` puts the names the file defines under the prefix `P.`: its words,
`:asm` words, macros, constants, externs and structs (with their generated words),
what a library's defining word makes (`enum`, `hook`, `stack`: `P.` stands right before
the name written, so the word `>todo` of `stack todo 64` is `>P.todo`),
and the file's own references to them, `&name` included. Words it uses from
elsewhere, strings and comments are left alone, and the files it imports are
imported as usual. A file may be imported plainly and under one or more prefixes.
An aliased extern still calls its C function, under the name after the last dot.

`import PATH only A B ...` (or `import PATH as P only A B ...`, the names
then `P.A`, `P.B`) brings in only the public names listed, to the end of the line:
the file is included once more under a hidden prefix, and in the importing file
alone those names stand for its. Its other names stay hidden, so the importing
file may define them itself. The words made with a name (a struct's `NAME.FIELD`, a
global's `NAME!`, a stack's `>NAME`) come with it. Listing a name the file does not define publicly, or
one the importing file defines too, is an error.

## `flags`

`flags "OPTIONS"` at the start of a line gives compiler options from the source, as
if they were on the command line: `flags "-lc -O2"`. `-I` paths in it are relative to
the file, and so are its `-L` directories and the `-l` libraries it names by a relative
path with a `/` in it (`-l ../build/libl2.a`). A library named with alternatives, `-l libssl.so.3|libssl.so.4`, is the first
of them installed (in the `-L` directories or the system's library directories), so a
module can take either version of a library whose file name changes with it (as
`tls.sl` does).

## `define`, `ifdef`, `ifndef`, `elsedef`, `endif`

`define NAME` (or `-D NAME` on the command line) defines a symbol;
`ifdef NAME ... elsedef ... endif` and `ifndef NAME ... endif` keep or drop the
source between them before it is parsed. They nest. Each stands alone on its line.

The other branch begins with `elsedef`, not `else`: an `else` is a part of the text that is
kept or dropped. One in the dropped text that no `if` there or around it can own is the
warning `warning-skipped-else`, which gives the fix (`-W no-skipped-else` turns it off).

## `static-assert`

`static-assert CODE "message" end` at the top level runs CODE at compile time, as a
compile-only word's body, and stops the compilation with the message when the
condition it leaves is false (0). It adds nothing to the program. CODE may use the
words, constants and structs defined above it:

```
struct Header
    field magic 4
    field size 8
end
static-assert Header.size 12 == "Header is 12 bytes in the file" end
```

`error[static-assertion-failed]: static assertion failed: Header is 12 bytes in the
file` names the line. In compile-time code, `condition static-assert` is a word that
does the same without a message.

## `embed NAME "path"`

A top-level form that puts a file's bytes in the program: `NAME [*] -> [*, addr:ptr | len:int]`
is their address and their number. They are in the read-only data (`.rodata`), with a NUL
after them that `len` does not count, so `NAME drop` is a C string for a text file. The
path is searched as an import's (the importing file's directory first), and `NAME` is a
definition like any other: private in a `private` block, `P.NAME` under `import ... as P`.

```
embed USAGE "usage.txt"
word usage USAGE write_buf end
```

The file is one of the program's sources: the build cache and `--watch` see it change. It
is in the program only when the code names `NAME`, and `--emit-asm` shows it as an
`incbin` of its path. In compile-time code `NAME` is one string, as a string literal is
there. A file that is not found or cannot be read is an error at the path
(`embed-unresolved`). A program's own word named `embed` takes the name.

## `frontend`

A file that starts with `frontend "impl.sl" [ENTRY]` is parsed by a frontend
written in L2 (see [Imports and custom
frontends](compile_time_api.md#imports-and-custom-frontends)).
