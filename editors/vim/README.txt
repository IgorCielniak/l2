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
  compiler/l2.vim     :compiler l2, then :make runs `l2 check` on the file
                      and fills the quickfix list

Install

  Vim 8+ packages:

      mkdir -p ~/.vim/pack/l2/start
      ln -s /path/to/l2/editors/vim ~/.vim/pack/l2/start/l2

  Neovim:

      mkdir -p ~/.local/share/nvim/site/pack/l2/start
      ln -s /path/to/l2/editors/vim ~/.local/share/nvim/site/pack/l2/start/l2

  or with a plugin manager, the editors/vim directory of the repository
  (for example vim-plug: Plug '/path/to/l2', { 'rtp': 'editors/vim' }).

  `filetype plugin indent on` and `syntax on` (the defaults in Neovim) are
  needed.

Language server

  `l2 lsp` speaks LSP on stdin/stdout: diagnostics and their quick fixes,
  hover (stack effects and docs), go-to-definition, completion, signature
  help, references, rename, document and workspace symbols, formatting,
  folding, semantic tokens.

  Neovim 0.11+:

      vim.lsp.config('l2', {
        cmd = { 'l2', 'lsp' },
        filetypes = { 'l2' },
        root_markers = { 'project.sl', '.git' },
      })
      vim.lsp.enable('l2')

  Older Neovim:

      vim.api.nvim_create_autocmd('FileType', {
        pattern = 'l2',
        callback = function(ev)
          vim.lsp.start({ name = 'l2', cmd = { 'l2', 'lsp' },
                          root_dir = vim.fs.root(ev.buf, { 'project.sl', '.git' }) })
        end,
      })

  Vim with vim-lsp:

      au User lsp_setup call lsp#register_server({
            \ 'name': 'l2', 'cmd': ['l2', 'lsp'], 'allowlist': ['l2'] })

  Tree-sitter highlighting for Neovim: editors/tree-sitter-l2/README.txt.

`build/l2tests/test_editors 'vim/*'` (tools/l2tests/run.sh
tools/l2tests/test_editors.sl builds it) checks that the files load,
highlight the main constructs and indent a sample and formatted stdlib
files as `l2 fmt` does.
