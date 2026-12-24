L2 for Vim and Neovim
=====================

Runtime files for .sl files:

  ftdetect/l2.vim     *.sl (and a #! line naming l2) is filetype l2
  syntax/l2.vim       highlighting: definitions and their names, macro
                      parameters, quotations with splices, effect comments,
                      strings, characters, numbers, imports, externs and
                      callbacks, structs, directives, with locals; :asm
                      bodies with Vim's NASM syntax (let g:l2_asm_syntax = 0
                      for plain text)
  indent/l2.vim       indentation as `l2 fmt` writes it: 4 spaces per block,
                      else / elif / end / again / ; / } back to the block's
                      level; in :asm bodies instructions one level in,
                      labels and the closing } at the :asm line's level
  ftplugin/l2.vim     # comments (commentstring, gc / gcc with a comment
                      plugin), shiftwidth 4 with spaces, iskeyword for L2
                      words (2dup, r@, compile-only, cmp.cb), matchit pairs
                      (% between word/if/... else/elif end), gq with
                      `l2 fmt` when l2 is on the PATH
  plugin/l2.vim       the language server (with lua/l2.lua in Neovim)
  compiler/l2.vim     :compiler l2, then :make runs `l2 check` on the file
                      and fills the quickfix list

Install

      l2 editor vim         (to ~/.vim/pack/l2/start/l2)
      l2 editor nvim        (to ~/.local/share/nvim/site/pack/l2/start/l2)

  or with a plugin manager, the editors/vim directory of the repository
  (for example vim-plug: Plug '/path/to/l2', { 'rtp': 'editors/vim' }).

  `filetype plugin indent on` and `syntax on` (the defaults in Neovim) are
  needed.

Language server

  `l2 lsp` speaks LSP on stdin/stdout: diagnostics and their quick fixes,
  hover (stack effects and docs), go-to-definition, completion, signature
  help, references, rename, document and workspace symbols, formatting,
  folding, semantic tokens.

  Neovim starts it by itself.  Vim has no client of its own: with vim-lsp
  (prabirshrestha/vim-lsp) or yegappan/lsp installed it is registered there.

      let g:l2_command = '/path/to/l2'    the l2 command (default l2)
      let g:l2_lsp = 0                    no language server

  Neovim highlights with the tree-sitter grammar when its parser is
  installed (`l2 editor nvim` makes it when the tree-sitter command and a C
  compiler are there; let g:l2_treesitter = 0: syntax/l2.vim's).

`build/l2tests/test_editors 'vim/*'` (tools/l2tests/run.sh
tools/l2tests/test_editors.sl builds it) checks that the files load,
highlight the main constructs and indent a sample and formatted stdlib
files as `l2 fmt` does.
