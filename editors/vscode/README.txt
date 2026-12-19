L2 for Visual Studio Code
=========================

Highlighting (a TextMate grammar), indentation, bracket and comment
handling, snippets, and the L2 language server (`l2 lsp`: diagnostics and
their quick fixes, hover with stack effects and docs, go-to-definition,
completion, signature help, references, rename, document and workspace
symbols, formatting with `l2 fmt`, folding, semantic tokens).

Files
  package.json                    the extension manifest
  extension.js                    starts the language server
  language-configuration.json     comments, brackets, indentation rules
  syntaxes/l2.tmLanguage.json     the TextMate grammar (scope source.l2)
  snippets/l2.json                word, if, for, while, with, match, macro,
                                  :asm, struct, extern, ...

Install from the checkout

    cd editors/vscode
    npm install --omit=dev
    ln -s "$PWD" ~/.vscode/extensions/l2-lang.l2-0.1.0

or build a .vsix and install it:

    npm install
    npx vsce package
    code --install-extension l2-0.1.0.vsix

The language server is `l2 lsp`.  When the l2 command is not on the PATH,
set "l2.serverCommand" to its path (for example
"/home/me/l2/l2").  Settings:

  l2.serverCommand          the l2 command (default "l2")
  l2.serverArgs             its arguments (default ["lsp"])
  l2.enableLanguageServer   false: highlighting and indentation only
  l2.trace.server           log the LSP messages ("messages", "verbose")

The command "L2: Restart Language Server" restarts it.

The bodies of :asm definitions are highlighted with an installed assembly
grammar for the scope source.asm when there is one, and with a small NASM
fallback otherwise.

`build/l2tests/test_editors 'VS Code*'` (tools/l2tests/run.sh
tools/l2tests/test_editors.sl builds it) checks the manifest, the
files it names, the indentation rules and the grammar's regexes.
