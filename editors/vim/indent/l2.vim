" Vim indent file for L2 (.sl)
"
" Indents as `l2 fmt` (libs/l2fmt.sl) does: one shiftwidth per open block
" (word/if/for/while/begin/with/match/struct ... end or again, macro ... ;,
" { ... }); end, again, else, ;, } and a do or => that starts a line sit at
" the level of their block's first line; `else ... if` on one line goes on
" with the same chain.  Lines inside a multi-line string or quotation keep
" their indentation.  In an :asm body (which the formatter leaves alone)
" instructions get one level more than the :asm line, labels and the
" closing } its level.

if exists('b:did_indent')
  finish
endif
let b:did_indent = 1

setlocal indentexpr=GetL2Indent()
setlocal indentkeys=0=end,0=again,0=else,0=do,0==>,0;,0},!^F,o,O
setlocal autoindent nosmartindent nolisp

let b:undo_indent = 'setlocal indentexpr< indentkeys< autoindent< smartindent< lisp< | unlet! b:l2_indent_cache b:l2_own b:l2_own_size b:l2_own_tick'

if exists('*GetL2Indent')
  finish
endif

let s:cpo_save = &cpo
set cpo&vim

" What a token does to the open blocks: push e (closed by end/again), ; (a
" macro) or } (a { block), or pop one of them.
let s:effect = {'macro': '+;', '{': '+}', 'end': '-e', 'again': '-e', ';': '-;', '}': '-}'}
for s:w in ['word', 'if', 'for', 'while', 'begin', 'with', 'match', 'struct', 'cstruct', 'cunion',
      \ 'foreach', 'foreachwith', 'foreach_gen', 'upto', 'range']
  let s:effect[s:w] = '+e'
endfor
unlet s:w

" A closed string or quotation.  Replaced by a placeholder, it leaves the
" tokens around it as they were (a token runs to whitespace, a string or
" quotation inside it included) and hides a # or whitespace inside it.
let s:strings = '\%#=1"\%([^"\\]\|\\.\)*"\|`[^`]*`'
let s:asm_label = '^\s*[A-Za-z_.$?@][A-Za-z0-9_.$?@#~]*:'
" The line that ends an :asm body: a } before any ; comment.
let s:asm_end = '^[^;]*}'
" A line that may open or close a block (most lines do neither).
let s:blocky = '\%#=1\C\%(^\|[ \t]\)\%(word\|if\|for\|while\|begin\|with\|match\|struct\|cstruct\|cunion\|foreach\|foreachwith\|foreach_gen\|upto\|range\|macro\|end\|again\|else\|;\|:asm\)\%([ \t]\|$\)\|[{}]'
" A line that may change the state at all: one that may open or close a
" block, or a string or quotation.
let s:changes = s:blocky . '\|["`]'

" The index of the character closing a string (") or quotation (`) from i
" on, or -1.
function! s:Closing(line, i, quote) abort
  if a:quote ==# '`'
    return stridx(a:line, '`', a:i)
  endif
  let end = matchend(a:line, '^\%([^"\\]\|\\.\)*"', a:i)
  return end < 0 ? -1 : end - 1
endfunction

" The code tokens of a line (a string or quotation in one stands for the
" placeholder S); a string or quotation still open at the end of the line
" stays open in st.quote.
function! s:Split(line, st) abort
  let line = a:line
  if a:st.quote !=# ''
    let j = s:Closing(line, 0, a:st.quote)
    if j < 0
      return []
    endif
    let a:st.quote = ''
    let line = strpart(line, j + 1)
  endif
  if line =~# '["`]'
    let line = substitute(line, s:strings, 'S', 'g')
  endif
  let line = substitute(line, '\%(^\|[ \t]\)#.*', '', '')
  let open = match(line, '["`]')
  if open >= 0
    let a:st.quote = line[open]
    let line = strpart(line, 0, open) . 'S'
  endif
  return split(line, '[ \t]\+')
endfunction

" upto and range are a program's own words, not blocks, in a file that
" defines a word of the name (as l2 fmt reads them); GetL2Indent sets it.
let s:own = {}

function! s:Track(tok, st) abort
  if has_key(s:own, a:tok)
    return
  endif
  let effect = get(s:effect, a:tok, '')
  if effect ==# ''
    if a:tok[0] ==# '}'
      let effect = '-}'
    elseif a:tok[-2 :] ==# '){'
      let effect = '+}'
    else
      return
    endif
  endif
  if effect[0] ==# '+'
    let a:st.stack .= effect[1]
  elseif a:st.stack[-1 :] ==# effect[1]
    let a:st.stack = a:st.stack[: -2]
  endif
endfunction

" The level of a line (-1: keep its indentation), with st (the open blocks,
" an open string or quotation, the level of an :asm line whose body this is)
" moved past it.
function! s:Step(st, raw) abort
  if a:st.asm >= 0
    let level = a:st.asm + 1
    if a:raw =~# '^\s*}' || a:raw =~# s:asm_label
      let level = a:st.asm
    endif
    if a:raw =~# s:asm_end
      let a:st.asm = -1
    endif
    return level
  endif
  if a:st.quote !=# ''
    for tok in s:Split(a:raw, a:st)
      call s:Track(tok, a:st)
    endfor
    return -1
  endif
  let depth = strlen(a:st.stack)
  if a:raw !~# '\S'
    return depth
  endif
  let tokens = s:Split(a:raw, a:st)
  let level = depth
  if !empty(tokens) && depth > 0
    let first = tokens[0]
    if first ==# 'end' || first ==# 'again' || first ==# 'else' || first ==# 'do'
          \ || first ==# ';' || first ==# '}' || first ==# '=>'
      let level = depth - 1
    endif
  endif
  if a:raw !~# s:blocky
    return level
  endif
  let after_else = 0
  let base = 0
  let index = 0
  for tok in tokens
    if tok ==# ':asm'
      " :asm NAME { body } ;  -- the body is not L2.
      let rest = join(tokens[index :], ' ')
      let brace = stridx(rest, '{')
      if brace >= 0 && stridx(rest, '}', brace + 1) < 0
        let a:st.asm = level
      endif
      break
    endif
    " (`else ... if`: the if is the chain's in the else's own block, the
    " blocks opened after the else closed)
    if tok ==# 'else'
      let after_else = 1
      let base = len(a:st.stack)
    elseif tok ==# 'if' && after_else && len(a:st.stack) == base
      let after_else = 0
    else
      call s:Track(tok, a:st)
      if after_else && len(a:st.stack) < base
        let after_else = 0
      endif
    endif
    let index += 1
  endfor
  return level
endfunction

" st moved past lines, stepping only through the lines that can change it
" (found by match(), which is quick on a List).
function! s:Scan(st, lines) abort
  let i = match(a:lines, s:changes)
  while i >= 0
    call s:Step(a:st, a:lines[i])
    if a:st.asm >= 0
      let i = match(a:lines, s:asm_end, i + 1)
    elseif a:st.quote !=# ''
      let i = match(a:lines, a:st.quote, i + 1)
    else
      let i = match(a:lines, s:changes, i + 1)
    endif
  endwhile
endfunction

" The state is kept from one call to the next (b:l2_indent_cache): the line
" asked about, the state before and after it and the lines above it.
function! GetL2Indent() abort
  let lnum = v:lnum
  " (looked for again after a change that is not to indentation alone)
  if get(b:, 'l2_own_size', -1) != line('$') || b:changedtick - get(b:, 'l2_own_tick', -9) > 1
    let b:l2_own = {}
    for w in ['upto', 'range']
      if search('\C^\s*word\s\+' . w . '\%(\s\|$\)', 'nw') > 0
        let b:l2_own[w] = 1
      endif
    endfor
    let b:l2_own_size = line('$')
  endif
  let b:l2_own_tick = b:changedtick
  let s:own = b:l2_own
  let cache = get(b:, 'l2_indent_cache', {})
  let above = 0
  if !empty(cache) && cache.lnum < lnum && cache.size == line('$')
        \ && b:changedtick - cache.tick <= 1 && prevnonblank(lnum - 1) <= cache.lnum
    " Reindenting a range (=): one line after the other, only indentation
    " changed in between.
    let st = copy(cache.after)
  elseif !empty(cache) && cache.lnum <= lnum && type(cache.above) == type([])
        \ && getline(1, cache.lnum - 1) ==# cache.above
    " Typing: the lines above the line asked about last are as they were.
    let st = copy(cache.before)
    if cache.lnum < lnum
      call s:Scan(st, getline(cache.lnum, lnum - 1))
    endif
    let above = getline(1, lnum - 1)
  else
    let st = {'stack': '', 'quote': '', 'asm': -1}
    let above = getline(1, lnum - 1)
    call s:Scan(st, above)
  endif
  let before = copy(st)
  let level = s:Step(st, getline(lnum))
  let b:l2_indent_cache = {'tick': b:changedtick, 'lnum': lnum, 'size': line('$'),
        \ 'before': before, 'after': st, 'above': above}
  return level < 0 ? -1 : level * shiftwidth()
endfunction

let &cpo = s:cpo_save
unlet s:cpo_save
