Editor support for L2
=====================

One command installs an editor's support and connects the language server:

    l2 editor vim | nvim | emacs | vscode | helix

(./l2 in a checkout.)  It copies what is here to where the editor looks for
it, so the checkout may move; run it again to update the copy.  When l2 is
not on the PATH, the copy names the checkout's or the install's by its path.
Nothing is downloaded.

  vim/              Vim and Neovim runtime files: syntax, indent, ftplugin,
                    filetype detection, :compiler l2, the language server
  emacs/            l2-mode.el: highlighting, indentation, imenu,
                    l2 fmt / l2 check commands, the language server by eglot
  vscode/           a VS Code extension: TextMate grammar, indentation,
                    snippets, the language server and the debugger
  tree-sitter-l2/   a tree-sitter grammar with highlight, injection (NASM
                    in :asm bodies), locals, fold, indent and tag queries:
                    Neovim, Helix, Zed and other tree-sitter editors

The parser of the tree-sitter grammar is made on installing, for Neovim and
Helix, when the tree-sitter command and a C compiler are there; without them
Neovim uses vim/'s highlighting and Helix has none.

Each directory has its own README.txt (the Emacs mode's instructions are
at the top of l2-mode.el).

All of them indent as `l2 fmt` (tools/fmt/layout.sl) does: four spaces per
block; else, elif, end, again, ; and } at the level of the line that
opened the block; the first `if` after an `elif` in its block goes on
with the same chain.

The language server is `l2 lsp` (LSP over stdin/stdout), for any other
editor too.  The debugger is `l2 db --dap` (the Debug Adapter Protocol, the
same way): docs/tools.md, "In an editor", has the lines for Neovim and Emacs.

tools/l2tests/test_editors.sl checks them (tools/l2tests/run.sh
tools/l2tests/test_editors.sl builds and runs it; parts whose tools, such as
the tree-sitter CLI, vim or emacs, are not installed are skipped).
