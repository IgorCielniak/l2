" Vim filetype plugin for L2 (.sl)

if exists('b:did_ftplugin')
  finish
endif
let b:did_ftplugin = 1

let s:cpo_save = &cpo
set cpo&vim

setlocal commentstring=#\ %s
setlocal comments=:#
setlocal formatoptions-=t formatoptions+=croql
" A word is anything between whitespace and brackets: keep 2dup, r@, -rot,
" compile-only, cmp.cb and :asm whole for w, * and completion.
setlocal iskeyword=@,48-57,_,192-255,33,36-38,42-43,45-47,58,60-63,64,94,124,126
setlocal shiftwidth=4 softtabstop=4 expandtab
setlocal suffixesadd=.sl
setlocal include=^\\s*import\\s
if executable(get(g:, 'l2_command', 'l2'))
  " gq formats with `l2 fmt` (whole definitions format best).
  let &l:formatprg = shellescape(get(g:, 'l2_command', 'l2')) . ' fmt -'
endif

" matchit: % between a block's opener, else and end.
let b:match_ignorecase = 0
let b:match_words = '\<\%(word\|if\|for\|while\|begin\|with\|let\|defer\|arena-scope\|task-group\|task-group-ms\|and-if\|or-if\|match\|struct\|cstruct\|cunion\|enum\|bits\|variant\|private\|template\|format\|grammar\|foreach\|foreachwith\|foreach_gen\|da_foreach\|strlist_foreach\|upto\|range\)\>:\<\%(else\|elif\)\>:\<\%(end\|again\)\>'
let b:match_skip = 's:Comment\|String\|Character\|Quotation\|Asm'

let b:undo_ftplugin = 'setlocal commentstring< comments< formatoptions< iskeyword< shiftwidth< softtabstop< expandtab< suffixesadd< include< formatprg<'
      \ . ' | unlet! b:match_ignorecase b:match_words b:match_skip'

let &cpo = s:cpo_save
unlet s:cpo_save
