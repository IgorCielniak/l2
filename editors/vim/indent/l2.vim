" Vim indent file for L2 (.sl)
"
" Indents as `l2 fmt` (libs/l2fmt.sl) does: one shiftwidth per line that
" opened blocks still open (word/if/for/while/begin/with/let/match/struct ...
" end or again, the test library's test/test-each/property and fixtures,
" words the file makes block openers, macro ... ;, { ... }); end, again,
" else, elif, ;, } and a do that starts a line sit at the level of their
" block's first line; a match clause's body is one level in from its
" `[PATTERN] =>`; the first `if` after an `elif` in its block (blocks in
" the condition between them have their own) goes on with the same chain,
" which one `end` closes (an `if` after an `else` is a block of its own).
" Lines inside a multi-line string or quotation keep their indentation.
" In an :asm body (which the formatter leaves alone) instructions get one
" level more than the :asm line, labels and the closing } its level.

if exists('b:did_indent')
  finish
endif
let b:did_indent = 1

setlocal indentexpr=GetL2Indent()
setlocal indentkeys=0=end,0=fend,0=again,0=else,0=elif,0=catch,0=finally,0=do,0==>,0;,0},!^F,o,O
setlocal autoindent nosmartindent nolisp

let b:undo_indent = 'setlocal indentexpr< indentkeys< autoindent< smartindent< lisp< | unlet! b:l2_indent_cache b:l2_own b:l2_extra b:l2_own_size b:l2_own_tick b:l2_func'

if exists('*GetL2Indent')
  finish
endif

let s:cpo_save = &cpo
set cpo&vim

" The words opening blocks that `end` closes, besides the language's: the
" test library's, and those the file registers (GetL2Indent sets s:extra).
let s:openers = {}
for s:w in ['word', 'if', 'for', 'while', 'begin', 'with', 'let', 'defer', 'arena-scope', 'task-group', 'task-group-ms', 'and-if', 'or-if', 'match', 'struct', 'cstruct', 'cunion',
      \ 'foreach', 'foreachwith', 'foreach_gen', 'da_foreach', 'strlist_foreach', 'upto', 'range', 'try']
  let s:openers[s:w] = 1
endfor
unlet s:w
let s:test_words = ['test', 'test-each', 'property', 'before-each', 'after-each', 'before-all', 'after-all']

" A closed string or quotation.  Replaced by a placeholder, it leaves the
" tokens around it as they were (a token runs to whitespace, a string or
" quotation inside it included) and hides a # or whitespace inside it.
let s:strings = '\%#=1"\%([^"\\]\|\\.\)*"\|`[^`]*`'
" A character literal of a quote or backtick: it starts no string.
let s:quote_chars = '\%#=1\%(^\|[ \t]\)\zs''\\\=["`]''\ze\%([ \t]\|$\)'
let s:asm_label = '^\s*[A-Za-z_.$?@][A-Za-z0-9_.$?@#~]*:'
" The line that ends an :asm body: a } before any ; comment.
let s:asm_end = '^[^;]*}'
" A line that may open or close a block (most lines do neither).
let s:blocky_words = 'word\|static-assert\|if\|for\|while\|begin\|with\|let\|defer\|arena-scope\|task-group\|task-group-ms\|and-if\|or-if\|match\|struct\|cstruct\|cunion\|foreach\|foreachwith\|foreach_gen\|da_foreach\|strlist_foreach\|upto\|range\|try\|enum\|bits\|variant\|format\|grammar\|private\|template\|[^ \t]*\.foreach\|func\|fend\|macro\|end\|again\|else\|elif\|;\|:asm\|=>\|block-opener\|q(\|)'
let s:blocky = '\%#=1\C\%(^\|[ \t]\)\%(' . s:blocky_words . '\)\%([ \t]\|$\)\|[{}]'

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
    let line = substitute(line, s:quote_chars, 'Q', 'g')
    let line = substitute(line, s:strings, 'S', 'g')
  endif
  let line = substitute(line, '\%(^\|[ \t]\)#.*', '', '')
  let open = match(line, '["`]')
  if open >= 0
    let a:st.quote = line[open]
    let line = strpart(line, 0, open) . 'S'
  endif
  let tokens = split(line, '[ \t]\+')
  " (defer.sl's func NAME ... fend is a definition: read as word ... end)
  if s:func
    call map(tokens, {_, t -> t ==# 'fend' ? 'end' : (t ==# 'func' ? 'word' : t)})
  endif
  return tokens
endfunction

" upto, range and try (except.sl's) are a program's own words, not blocks,
" in a file that defines a word of the name, and try in a file that does
" not name except.sl (as l2 fmt reads them); GetL2Indent sets it.
let s:own = {}
let s:extra = {}
" 1 when the file names defer.sl and defines no macro func.
let s:func = 0

function! s:Opener(tok) abort
  " (NAME.foreach: containers.sl's loops)
  return (has_key(s:openers, a:tok) && !has_key(s:own, a:tok)) || has_key(s:extra, a:tok) || a:tok =~# '.\.foreach$'
endfunction

function! s:Top(st) abort
  return empty(a:st.stack) ? '' : a:st.stack[-1]
endfunction

function! s:Push(st, closer) abort
  call add(a:st.stack, a:closer)
  call add(a:st.from, a:st.n)
endfunction

function! s:Pop(st) abort
  if !empty(a:st.stack)
    call remove(a:st.stack, -1)
    call remove(a:st.from, -1)
  endif
endfunction

" The level inside the outermost depth blocks: the lines that opened them.
function! s:Level(st, depth) abort
  let n = 0
  let i = 0
  while i < a:depth
    if i == 0 || a:st.from[i] != a:st.from[i - 1]
      let n += 1
    endif
    let i += 1
  endwhile
  return n
endfunction

" The level of the line that opened the innermost block.
function! s:OpenLevel(st) abort
  let k = len(a:st.stack) - 1
  while k > 0 && a:st.from[k - 1] == a:st.from[k]
    let k -= 1
  endwhile
  return s:Level(a:st, k)
endfunction

" The depth at which the innermost elif waits for the if continuing its
" chain, 0 when none does (one whose block closed waits no more).
function! s:ElifWait(st) abort
  while !empty(a:st.elif) && a:st.elif[-1] > len(a:st.stack)
    call remove(a:st.elif, -1)
  endwhile
  return empty(a:st.elif) ? 0 : a:st.elif[-1]
endfunction

" Whether an elif waits at the innermost block's level, which is taken: an
" if there continues its chain, an end there closes it.
function! s:ElifTake(st) abort
  let depth = len(a:st.stack)
  if depth == 0 || s:ElifWait(a:st) != depth
    return 0
  endif
  call remove(a:st.elif, -1)
  return 1
endfunction

" An `end`: it closes the innermost block (an elif chain's one), a match's
" clause with the match.
function! s:End(st) abort
  let top = s:Top(a:st)
  if top ==# 'C'
    call s:Pop(a:st)
    if s:Top(a:st) ==# 'M'
      call s:Pop(a:st)
    endif
  elseif top ==# 'M' || top ==# 'b' || top ==# 'e' || top ==# 'P'
    call s:Pop(a:st)
  endif
endfunction

function! s:Track(tok, st) abort
  if a:st.named
    let a:st.named = 0
    return
  endif
  let tok = a:tok
  " (what an enum, bits or variant lists up to its end are names; at the top
  " level only: elsewhere these are a program's own words)
  let top = s:Top(a:st)
  if top ==# 'N'
    if tok ==# 'end'
      call s:Pop(a:st)
    endif
    return
  endif
  if top ==# '' || top ==# 'P'
    if tok ==# 'enum' || tok ==# 'bits' || tok ==# 'variant'
      call s:Push(a:st, 'N')
      let a:st.named = 1
      return
    endif
    " (a private block: its definitions one level in)
    if tok ==# 'private' && top ==# ''
      call s:Push(a:st, 'P')
      return
    endif
    " (format.sl's block: lines of fields; peg.sl's: definitions)
    if tok ==# 'format' || tok ==# 'grammar'
      call s:Push(a:st, 'e')
      let a:st.named = 1
      return
    endif
    " (template.sl's block: the same)
    if tok ==# 'template'
      call s:Push(a:st, 'P')
      let a:st.named = 1
      return
    endif
  endif
  if tok ==# 'word' || tok ==# 'block-opener'
    let a:st.named = 1
  endif
  " (an elif: the first if after it in its block, the blocks of the
  " condition between them closed, continues its chain, opening no block:
  " the chain's end closes the first if's)
  if tok ==# 'elif'
    if !empty(a:st.stack)
      call add(a:st.elif, len(a:st.stack))
    endif
    return
  endif
  if tok ==# 'if' && s:ElifTake(a:st)
    return
  endif
  if tok ==# 'match'
    call s:Push(a:st, 'M')
  elseif tok ==# 'static-assert' && empty(a:st.stack)
    " (at the top level; after a condition in a definition it is a word)
    call s:Push(a:st, 'e')
  elseif tok ==# 'begin'
    call s:Push(a:st, 'b')
  elseif s:Opener(tok)
    call s:Push(a:st, 'e')
  elseif tok ==# 'macro'
    call s:Push(a:st, ';')
  elseif tok ==# '{' || tok[-2 :] ==# '){'
    call s:Push(a:st, '}')
  elseif tok ==# 'q(' && !has_key(s:own, 'q')
    " (quot.sl's quotation: its `)` closes it)
    call s:Push(a:st, ')')
  elseif tok ==# ')'
    if s:Top(a:st) ==# ')'
      call s:Pop(a:st)
    endif
  elseif tok ==# '=>'
    if s:Top(a:st) ==# 'M'
      call s:Push(a:st, 'C')
    endif
  elseif tok ==# 'end'
    call s:ElifTake(a:st)
    call s:End(a:st)
  elseif tok ==# 'again'
    if s:Top(a:st) ==# 'b' || s:Top(a:st) ==# 'e'
      call s:Pop(a:st)
    endif
  elseif tok ==# ';'
    if s:Top(a:st) ==# ';'
      call s:Pop(a:st)
    endif
  elseif tok[0] ==# '}'
    if s:Top(a:st) ==# '}'
      call s:Pop(a:st)
    endif
  endif
endfunction

" A line in a match's clause that starts the next clause ([PATTERN] ...
" =>) or holds the match's `end`: the clause's body ends before it.
function! s:ClauseStart(st, tokens) abort
  if s:Top(a:st) !=# 'C' || empty(a:tokens)
    return
  endif
  if a:tokens[0] ==# 'end'
    call s:Pop(a:st)
  elseif a:tokens[0][0] ==# '[' && (index(a:tokens, '=>') >= 0 || index(a:tokens, 'when') >= 0)
    call s:Pop(a:st)
  endif
endfunction

" The level of a line (-1: keep its indentation), with st (the open blocks,
" an open string or quotation, the level of an :asm line whose body this is)
" the level of an :asm line whose `{` is on a later one, after the operands
" it declares) moved past it.
function! s:Step(st, raw) abort
  let a:st.n += 1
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
  if a:raw !~# '\S'
    return s:Level(a:st, len(a:st.stack))
  endif
  let tokens = s:Split(a:raw, a:st)
  if a:st.head >= 0
    let head = a:st.head
    if empty(tokens) || index(['word', 'inline', ':asm', 'end', 'import'], tokens[0]) < 0
      call s:AsmBody(join(tokens, ' '), head, a:st)
      return head + (get(tokens, 0, '')[0] !=# '{')
    endif
    let a:st.head = -1
  endif
  call s:ClauseStart(a:st, tokens)
  let depth = len(a:st.stack)
  let level = s:Level(a:st, depth)
  if !empty(tokens) && depth > 0
    let first = tokens[0]
    if first ==# 'end' || first ==# 'again' || first ==# 'else' || first ==# 'elif' || first ==# 'do'
          \ || first ==# ';' || first ==# '}' || (first ==# '=>' && s:Top(a:st) !=# 'M')
          \ || ((first ==# 'catch' || first ==# 'finally') && !has_key(s:own, 'try'))
          \ || (first ==# ')' && s:Top(a:st) ==# ')')
      let level = s:OpenLevel(a:st)
    endif
  endif
  if a:raw !~# s:blocky && !s:HasExtra(tokens) && !a:st.named
    return level
  endif
  let index = 0
  for tok in tokens
    if tok ==# ':asm'
      " :asm NAME { body } ;  -- the body is not L2.
      call s:AsmBody(join(tokens[index :], ' '), level, a:st)
      break
    endif
    call s:Track(tok, a:st)
    let index += 1
  endfor
  return level
endfunction

" An :asm word's head (from :asm on, or a later line of it), at the level:
" its body opens, or without a `{` the head goes on.
function! s:AsmBody(text, level, st) abort
  let brace = stridx(a:text, '{')
  let a:st.head = brace < 0 ? a:level : -1
  if brace >= 0 && stridx(a:text, '}', brace + 1) < 0
    let a:st.asm = a:level
  endif
endfunction

function! s:HasExtra(tokens) abort
  if empty(s:extra)
    return 0
  endif
  for tok in a:tokens
    if has_key(s:extra, tok)
      return 1
    endif
  endfor
  return 0
endfunction

" st moved past the lines (of the buffer, in order), stepping only through
" the lines that can change it (found by match(), which is quick on a
" List).
function! s:Scan(st, lines) abort
  let changes = s:blocky . '\|["`]'
  if !empty(s:extra)
    let changes .= '\|\%(^\|[ \t]\)\%(' . join(map(keys(s:extra), 'escape(v:val, ''\.*$^~[]'')'), '\|') . '\)\%([ \t]\|$\)'
  endif
  let i = match(a:lines, changes)
  while i >= 0
    call s:Step(a:st, a:lines[i])
    if a:st.asm >= 0
      let i = match(a:lines, s:asm_end, i + 1)
    elseif a:st.quote !=# ''
      let i = match(a:lines, a:st.quote, i + 1)
    elseif a:st.named || a:st.head >= 0
      let i += 1
    else
      let i = match(a:lines, changes, i + 1)
    endif
  endwhile
endfunction

" The words the buffer makes block openers: the test library's (unless it
" defines them) and those it registers itself.
function! s:Extras() abort
  let extra = {}
  let names = copy(s:test_words)
  for l in getline(1, '$')
    if l =~# 'ct-parser-register-block-opener'
      let m = matchlist(l, '"\([^" \t]\+\)"\s\+ct-parser-register-block-opener')
      if !empty(m)
        call add(names, m[1])
      endif
    endif
    if l =~# 'block-opener '
      let m = matchlist(l, '\%(^\|[ \t]\)block-opener\s\+\(\S\+\)')
      if !empty(m)
        call add(names, m[1])
      endif
    endif
  endfor
  for w in names
    if !has_key(s:openers, w) && search('\C^\s*word\s\+' . escape(w, '\.*$^~[]') . '\%(\s\|$\)', 'nw') == 0
      let extra[w] = 1
    endif
  endfor
  return extra
endfunction

" The state is kept from one call to the next (b:l2_indent_cache): the line
" asked about, the state before and after it and the lines above it.
function! GetL2Indent() abort
  let lnum = v:lnum
  " (looked for again after a change that is not to indentation alone)
  if get(b:, 'l2_own_size', -1) != line('$') || b:changedtick - get(b:, 'l2_own_tick', -9) > 1
    let b:l2_own = {}
    for w in ['upto', 'range', 'try', 'q']
      if search('\C^\s*word\s\+' . w . '\%(\s\|$\)', 'nw') > 0
        let b:l2_own[w] = 1
      endif
    endfor
    " (try is except.sl's: a block only in a file that imports it, or
    " taskgroup.sl, which does)
    if search('\C\%(except\|taskgroup\)\.sl', 'nw') == 0
      let b:l2_own['try'] = 1
    endif
    let b:l2_func = search('\Cdefer\.sl', 'nw') > 0 && search('\C^\s*macro\s\+func\%(\s\|$\)', 'nw') == 0
    let b:l2_extra = s:Extras()
    let b:l2_own_size = line('$')
  endif
  let b:l2_own_tick = b:changedtick
  let s:own = b:l2_own
  let s:func = get(b:, 'l2_func', 0)
  let s:extra = b:l2_extra
  let cache = get(b:, 'l2_indent_cache', {})
  let above = 0
  if !empty(cache) && cache.lnum < lnum && cache.size == line('$')
        \ && b:changedtick - cache.tick <= 1 && prevnonblank(lnum - 1) <= cache.lnum
    " Reindenting a range (=): one line after the other, only indentation
    " changed in between.
    let st = deepcopy(cache.after)
    if cache.lnum + 1 < lnum
      call s:Scan(st, getline(cache.lnum + 1, lnum - 1))
    endif
  elseif !empty(cache) && cache.lnum <= lnum && type(cache.above) == type([])
        \ && getline(1, cache.lnum - 1) ==# cache.above
    " Typing: the lines above the line asked about last are as they were.
    let st = deepcopy(cache.before)
    if cache.lnum < lnum
      call s:Scan(st, getline(cache.lnum, lnum - 1))
    endif
    let above = getline(1, lnum - 1)
  else
    let st = {'stack': [], 'from': [], 'elif': [], 'quote': '', 'asm': -1, 'head': -1, 'n': 0, 'named': 0}
    let above = getline(1, lnum - 1)
    call s:Scan(st, above)
  endif
  let before = deepcopy(st)
  let level = s:Step(st, getline(lnum))
  let b:l2_indent_cache = {'tick': b:changedtick, 'lnum': lnum, 'size': line('$'),
        \ 'before': before, 'after': st, 'above': above}
  let effect = level < 0 ? 0 : s:Effect(lnum, level)
  return level < 0 ? -1 : effect > 0 ? indent(effect) + 1 : level * shiftwidth()
endfunction

" The line where the effect above a word starts that goes on in this one
" (0: none does): `[*, dst:ptr, src:ptr`, its next lines one blank further in.
function! s:Effect(lnum, level) abort
  let i = a:lnum - 1
  let text = ''
  while i > 0 && i > a:lnum - 40
    let line = substitute(getline(i), '\%(^\|[ \t]\)#.*', '', '')
    if getline(i) =~# '^\s*$' || line =~# s:blocky
      return 0
    endif
    let text = line . text
    if line =~# '^\s*\['
      let open = len(substitute(text, '[^[(]', '', 'g')) - len(substitute(text, '[^])]', '', 'g'))
      return open > 0 && indent(i) == a:level * shiftwidth() && s:TopLevel(i) ? i : 0
    endif
    let i -= 1
  endwhile
  return 0
endfunction

" The line is in no word: a list in one is code.
function! s:TopLevel(lnum) abort
  let i = a:lnum
  while i > 0 && (getline(i) =~# '^\s*$' || indent(i) >= indent(a:lnum))
    let i -= 1
  endwhile
  return indent(a:lnum) == 0 || getline(i) =~# '^\s*\%(private\|template\)\%(\s\|$\)'
endfunction

let &cpo = s:cpo_save
unlet s:cpo_save
