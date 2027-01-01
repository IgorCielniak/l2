L2 for Visual Studio Code
=========================

Highlighting (a TextMate grammar), indentation, bracket and comment
handling, snippets, and the L2 language server (`l2 lsp`: diagnostics and
their quick fixes, hover with stack effects and docs, go-to-definition,
completion, signature help, references, rename, document and workspace
symbols, formatting with `l2 fmt`, folding, semantic tokens), and the
debugger (`l2 db --dap`).

Files
  package.json                    the extension manifest
  extension.js                    starts the language server and the debugger
  client.js                       the LSP client
  language-configuration.json     comments, brackets, indentation rules
  syntaxes/l2.tmLanguage.json     the TextMate grammar (scope source.l2)
  snippets/l2.json                word, if, for, while, let, match, macro,
                                  :asm, struct, extern, ...

Install

    l2 editor vscode

(by the command code, codium, code-insiders or cursor, the first there is).
Or write the extension to a file and install that from the editor:

    l2 editor vscode --vsix l2.vsix

Neither needs npm: the extension has no dependencies.

The language server is `l2 lsp`.  When the l2 command was not on the PATH as
the extension was made, "l2.serverCommand" is its path by default.  Settings:

  l2.serverCommand          the l2 command (default "l2")
  l2.serverArgs             its arguments (default ["lsp"])
  l2.enableLanguageServer   false: highlighting and indentation only
  l2.trace.server           log the LSP messages ("messages", "verbose")

The command "L2: Restart Language Server" restarts it.
"L2: Show What the Optimizer Did (on/off)" compiles the file with -O3 and shows at
each line what was copied in, done several rounds at once or made once, and
what was not and why.

Debugging: F5 in a .sl file builds it and runs it to the first breakpoint.
A launch.json ("L2: ..." among its snippets) gives a program arguments, a
terminal ("console"), records it so that it can go backwards ("record"),
attaches to one that runs, or opens a core file.  docs/tools.md, "In an
editor", has all of it.

The bodies of :asm definitions are highlighted with an installed assembly
grammar for the scope source.asm when there is one, and with a small NASM
fallback otherwise.

`build/l2tests/test_editors 'VS Code*'` (tools/l2tests/run.sh
tools/l2tests/test_editors.sl builds it) checks the manifest, the
files it names, the indentation rules and the grammar's regexes.
