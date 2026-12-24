# The philosophy of L2

> Give the programmer raw power and get out of the way.

## What is L2?

At its core, L2 is a programmable assembly templating engine with a Forth-style
stack interface. You write small *words* that compose into larger programs, and each
word compiles to a sequence of x86-64 instructions you can look at. The language sits
just above raw assembly: close enough to see every byte, high enough to be productive.

But L2 is more than a macro assembler. It runs L2 code while it compiles: generate
words, compute lookup tables, build structs, or make whole subsystems before a single
byte of the program is written. Macros, rewrite rules and token hooks extend the
syntax in ways that feel like language features, because they are.

## Why does L2 exist?

L2 was built for fun, and that's a feature, not an excuse. It exists because writing a
compiler is deeply satisfying, because Forth's ideas deserve to be pushed further, and
because sometimes you want to write a program that does exactly what you told it to.

That said, "fun" doesn't mean "toy". L2 makes real native programs, calls C libraries
and is called from C, and its compiler, editor and tools are written in L2.

## Core tenets

1. **Simplicity over convenience.** No garbage collector, no hidden magic. The runtime
   is small, and you can read and change it. You own every allocation and every free.
2. **Transparency.** `--emit-asm` shows exactly what runs on the metal.
3. **Composability.** Small words build big programs. The stack is the universal
   interface: if it fits on the stack, it composes. The kinds you may write next to
   values are there to catch mistakes, not to stand in your way.
4. **Metaprogrammability.** The language is yours to extend: macros, rewrite rules,
   immediate words, modifiers and plugins reshape it at compile time. Compile-time
   code is ordinary L2, so the border between "language" and "metaprogram" is blurry on
   purpose.
5. **Unsafe by design.** Safety is the programmer's job, not the language's. L2 trusts
   you with raw memory, inline assembly and direct syscalls. When you want help, ask for
   it: `--check-memory`, `--check-dstack` and `--leak-check` cost nothing until you do.
6. **Building blocks, not policy.** The standard library gives you strings, containers,
   files, sockets and threads. It does not tell you how to put a program together, and a
   program carries only the words it reaches.
7. **Fun first.** If using L2 feels like a chore, the design has failed. The language
   should reward curiosity and make you want to dig deeper into how things work. At least
   it's fun for me to write programs in. ;)

L2 is for programmers who want to understand every byte their program emits, and who
believe that the best abstraction is the one you built yourself.
