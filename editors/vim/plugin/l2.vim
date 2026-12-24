" The L2 language server (`l2 lsp`: diagnostics, hover, definitions,
" completion, rename, ...) for .sl files: Neovim's own client, or in Vim the
" vim-lsp or yegappan/lsp plugin when one is installed.
"
"   let g:l2_command = '/path/to/l2'    the l2 command (also for gq and :make)
"   let g:l2_lsp = 0                    no server
"   let g:l2_treesitter = 0             Neovim: syntax/l2.vim's highlighting
"                                       though the tree-sitter parser is there

if exists('g:loaded_l2')
  finish
endif
let g:loaded_l2 = 1

let g:l2_command = get(g:, 'l2_command', 'l2')

augroup l2_plugin
  autocmd!
  if has('nvim')
    autocmd FileType l2 lua require('l2').attach()
  elseif get(g:, 'l2_lsp', 1)
    autocmd User lsp_setup call lsp#register_server({
          \ 'name': 'l2', 'cmd': [g:l2_command, 'lsp'], 'allowlist': ['l2']})
    autocmd User LspSetup call LspAddServer([{
          \ 'name': 'l2', 'path': g:l2_command, 'args': ['lsp'], 'filetype': ['l2']}])
  endif
augroup END
