# L2 language reference

This is the reference for the language that L2's compiler, `l2s`, implements. If you
are new to L2, begin with [the tutorials](../README.md); this document states the
rules. Each chapter can be read alone.

**The language**

- [Lexical syntax](lexical.md): how source text is cut into tokens, and how numbers,
  characters and strings are written.
- [Programs and files](programs.md): what a program is, and the directives that
  bring other files and settings into it.
- [Definitions](definitions.md): words, macros and constants, and what can be
  written next to them.
- [Kinds](kinds.md): names for what a cell holds, and the check that uses them.
- [Data types](types.md): structs, globals, enums, bit sets and variants, the
  words that can be made for a type, and templates.
- [Control words](control.md): decisions, loops and `match`.
- [Locals and scopes](locals.md): names for values (`let`), and code that
  runs when a block is left (`defer`, `arena-scope`).

**Under it**

- [C](c.md): calling C functions, being called from C, and libraries that C programs
  link.
- [Memory and the calling convention](machine.md): what is in memory, what is in the
  registers, and what an `:asm` word may touch.

**Code that runs while compiling**

- [Quotations and macros](macros.md): code as a value at compile time, and macros
  that make code.
- [User-defined modifiers](modifiers.md): modifiers of your own, such as `inline`
  and `must-use` are; promises about what a word calls (`no-alloc`, `never WORD`).
- [Programs that watch their own compilation](compilation.md): events, the program
  as data, lints, plugins and metaprograms.
- [The compile-time API](compile_time_api.md): the words compile-time code can call.

**Words**

- [Core runtime words](core_words.md): the words every program has.
- [Standard library modules](stdlib.md): what each module of `stdlib/` is for.
- [Build scripts](build.md): `l2 build` and the words of `build.sl`.
- [Fuzzing](fuzz.md): `l2 fuzz` finds inputs that make a word fail, `l2 compare` those for which another program does something else.
- [Finding a word](find.md): `l2 find '3 4 -> 7'` lists the words that do that.
- [Laws](laws.md): rewrite rules that test themselves (`law dup drop =>`).

## Finding a word

The standard library's words are listed, with stack effect and comment, by the
compiler and by the documentation explorer, which also searches this reference:

```bash
l2 docs                     # the explorer (a listing when piped)
l2 docs str_cut             # one word
l2s --docs --docs-query puts   # the words whose name or comment holds "puts"
l2 find '"hello" -> "HELLO"'   # the words that do what the example says
```

`l2 find` runs the words to see what they do: [Finding a word by an example](find.md).

## How stack effects are written

`[*, a:any | b:any] -> [* | c:any]` takes `a` and `b` (`b` on top) and leaves `c`; `*` is the
rest of the stack, which the word does not touch. A string is two cells, its address
and its length (the length on top).
`...` stands for as many cells as the word is told to take or leaves: `[*, ... | n]`
takes `n` cells and their number. The compiler's stack check compares a word with its
effect, but not a side with `...`.

The examples that print something are followed by their output; the test suite
compiles and runs them.
