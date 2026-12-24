" Vim compiler file for L2: `:compiler l2`, then `:make` checks the current
" file with `l2 check` (`:make lint` would need makeprg=l2\ lint\ %:S).
" The diagnostics: `error[code]: message` / `warning: message`, then
" `  --> file:line:column`.

if exists('current_compiler')
  finish
endif
let current_compiler = 'l2'

if exists(':CompilerSet') != 2
  command -nargs=* CompilerSet setlocal <args>
endif

let s:cpo_save = &cpo
set cpo&vim

execute 'CompilerSet makeprg=' . escape(shellescape(get(g:, 'l2_command', 'l2')), ' \|"') . '\ check\ %:S'
CompilerSet errorformat=
      \%Eerror[%*[^]]]:\ %m,
      \%Eerror:\ %m,
      \%Wwarning[%*[^]]]:\ %m,
      \%Wwarning:\ %m,
      \%Inote[%*[^]]]:\ %m,
      \%Inote:\ %m,
      \%C\ %#-->\ %f:%l:%c,
      \%C\ %#-->\ %f:%l,
      \%-G%.%#

let &cpo = s:cpo_save
unlet s:cpo_save
