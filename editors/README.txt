Editor support for L2
=====================

  tree-sitter-l2/   a tree-sitter grammar with highlight, injection (NASM
                    in :asm bodies), locals, fold, indent and tag queries:
                    Neovim (nvim-treesitter), Helix, Zed and other
                    tree-sitter editors
  vscode/           a VS Code extension: TextMate grammar, indentation,
                    snippets, and the language server through l2 lsp
  vim/              Vim and Neovim runtime files: syntax, indent, ftplugin,
                    filetype detection, :compiler l2
  emacs/            l2-mode.el: highlighting, indentation, imenu,
                    l2 fmt / l2 check commands, eglot setup

Each directory has its own README.txt (the Emacs mode's instructions are
at the top of l2-mode.el).

All of them indent as `l2 fmt` (libs/l2fmt.sl) does: four spaces per
block; else, elif, end, again, ; and } at the level of the line that
opened the block; the first `if` after an `elif` in its block, and
`else ... if` on one line, go on with the same chain.

The language server is `l2 lsp` (LSP over stdin/stdout); each README shows
how to connect it.

tools/l2tests/test_editors.sl checks them (tools/l2tests/run.sh
tools/l2tests/test_editors.sl builds and runs it; parts whose tools, such as
the tree-sitter CLI, vim or emacs, are not installed are skipped).
