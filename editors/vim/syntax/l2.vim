" Vim syntax file for L2 (.sl)
"
" The bodies of :asm definitions are highlighted with Vim's NASM syntax
" (let g:l2_asm_syntax = 0 for plain text).

if exists('b:current_syntax')
  finish
endif

let s:cpo_save = &cpo
set cpo&vim

" NASM inside :asm bodies.  nasm.vim sets the buffer's iskeyword and the
" sync rules; both are put back below.
if get(g:, 'l2_asm_syntax', 1) && !empty(globpath(&runtimepath, 'syntax/nasm.vim'))
  let s:iskeyword = &l:iskeyword
  syn include @l2Nasm syntax/nasm.vim
  unlet! b:current_syntax
  let &l:iskeyword = s:iskeyword
  unlet s:iskeyword
else
  syn cluster l2Nasm contains=NONE
endif

syn case match
syn sync clear
" Words run between whitespace and brackets (2dup, r@, -rot, :asm, =>).
syn iskeyword @,48-57,_,192-255,33,36-38,42-43,45-47,58,60-63,64,94,124,126

" ---------------------------------------------------------------------------
" Words

syn match l2Constant /\<[A-Z][A-Z0-9_]*\>/
syn match l2Function /\<\k\+\.cb\>/
syn match l2WordPointer /\<&\k\+/
syn match l2Number /\<[+-]\=\%(0[xX][0-9A-Fa-f_]\+\|0[bB][01_]\+\|0[oO][0-7_]\+\|\d[0-9_]*\%(\.[0-9_]*\)\=\%([eE][+-]\=\d\+\)\=\|\.\d[0-9_]*\%([eE][+-]\=\d\+\)\=\)\>/

syn keyword l2Constant CT nil
syn keyword l2Builtin dup drop swap over rot -rot nip tuck pick 2dup 2drop 2swap >r r> r@ rdrop
syn keyword l2Builtin @ ! u8@ u8! c@ c! @64 !64 call jmp depth emit syscall
syn keyword l2Operator + - * / % == != < > <= >= = and or not band bor bxor bnot shl shr sar neg
syn keyword l2Operator f+ f- f* f/
syn keyword l2Conditional if else elif
syn keyword l2Repeat for while do begin again break continue foreach foreachwith foreach_gen da_foreach strlist_foreach upto range
syn keyword l2Exception try catch finally throw rethrow throw_msg
syn keyword l2Keyword end in match when => defer arena-scope task-group task-group-ms and-if or-if
syn keyword l2Keyword with let nextgroup=l2Locals skipwhite
syn keyword l2Return ret exit
syn keyword l2Modifier immediate compile-only runtime runtime-only inline preserve noinline noreturn returns-twice must-use pure wrapping takes-format priority
syn keyword l2Directive label goto stack-effect frontend block-opener on-event emit-event static-assert
syn keyword l2Directive compile-time nextgroup=l2DefName skipwhite

" with a b c in, let a n:int in
syn match l2Locals /\%(\%(in\>\)\@!\k\+\s\+\)\+\ze\<in\>/ contained contains=l2Local,l2LocalKind
syn match l2Local /\%(\k\&[^:]\)\+/ contained
" NAME:KIND
syn match l2LocalKind /:\@1<=\k\+/ contained
" VALUE as KIND
syn keyword l2Keyword as nextgroup=l2TypeName skipwhite

" ---------------------------------------------------------------------------
" Definitions

syn keyword l2Define word nextgroup=l2DefName skipwhite
syn match l2DefName /[^ \t()\[\]{};,#"'`]\+/ contained

syn keyword l2Define macro nextgroup=l2MacroName skipwhite
syn match l2MacroName /[^ \t()\[\]{};,#"'`]\+/ contained nextgroup=l2MacroParams skipwhite
syn region l2MacroParams matchgroup=l2Delimiter start=/(/ end=/)/ contained oneline contains=l2Param
syn match l2Param /[^ \t()]\+/ contained

syn keyword l2Define :asm nextgroup=l2AsmName skipwhite
syn match l2AsmName /[^ \t(){}\[\]]\+/ contained nextgroup=l2AsmOperands,l2AsmEffects,l2AsmBody skipwhite skipnl
" [*, a:rax | b:rbx] -> [* | c:rax]: the operands and their registers
syn region l2AsmOperands matchgroup=l2Delimiter start=/\[/ end=/\]/ contained contains=l2AsmOperand
      \ nextgroup=l2AsmArrow,l2AsmEffects,l2AsmBody skipwhite skipnl
syn match l2AsmArrow /->/ contained nextgroup=l2AsmOperands skipwhite skipnl
syn match l2AsmOperand /[^][ \t|,:*]\+/ contained nextgroup=l2AsmRegister,l2AsmKind
syn match l2AsmKind /:\zs[^][ \t|,:]\+/ contained nextgroup=l2AsmRegister
syn match l2AsmRegister /:\zs\%(r[a-ds][xip]\|r\d\+\|xmm\d\+\)\>/ contained
syn region l2AsmEffects matchgroup=l2Delimiter start=/(/ end=/)/ contained contains=l2AsmEffect
      \ nextgroup=l2AsmBody skipwhite skipnl
syn match l2AsmEffect /[^ \t()]\+/ contained
syn match l2AsmComment /;.*$/ contained contains=l2Todo
syn match l2AsmLabel /^\s*[A-Za-z_.$?@][A-Za-z0-9_.$?@#~]*:/ contained
syn region l2AsmBody matchgroup=l2AsmBrace start=/{/ end=/}/ contained
      \ contains=@l2Nasm,l2AsmLabel,l2AsmComment

syn keyword l2Define const nextgroup=l2ConstName skipwhite
" (kind NAME BASE and kind NAME (K1 K2 ...), first on its line)
syn match l2Define /^\s*\zskind\ze\s\+[^ \t"()]\+\s\+[(A-Za-z_]/ nextgroup=l2TypeName skipwhite
" (embed NAME "path"; a program's own word may have the name)
syn match l2Define /\<embed\ze\s\+[^ \t"]\+\s\+"/ nextgroup=l2ConstName skipwhite
syn match l2ConstName /[^ \t()\[\]{};,#"'`]\+/ contained

syn keyword l2Structure struct cstruct cunion nextgroup=l2TypeName skipwhite
syn match l2TypeName /[^ \t()\[\]{};,#"'`]\+/ contained
" enum.sl's enum, bits and variant start their line (bits in the first
" column: a program's own word may have the name)
syn match l2Structure /^\s*\zs\%(enum\|variant\)\ze\s/ nextgroup=l2TypeName skipwhite
syn match l2Structure /^bits\ze\s/ nextgroup=l2TypeName skipwhite
" (format.sl's `format NAME`, in the first column)
syn match l2Structure /^format\ze\s\+[A-Za-z_]/ nextgroup=l2TypeName skipwhite
" (peg.sl's `grammar NAME`, too)
syn match l2Structure /^grammar\ze\s\+[A-Za-z_]/ nextgroup=l2TypeName skipwhite
" (template.sl's `template NAME(T)` and `make NAME TEMPLATE(ARG)`)
syn match l2Structure /^\s*\zstemplate\ze\s\+[^ \t()]\+\s*(/ nextgroup=l2TypeName skipwhite
syn match l2Structure /^\s*\zsmake\ze\s\+[^ \t()]\+\s\+[^ \t()]\+\s*(/ nextgroup=l2TypeName skipwhite
syn match l2Field /\%(^\s*\%(variant\s.*\s\)\=\)\@<=case\ze\s/ nextgroup=l2ConstName skipwhite
syn keyword l2Field field cfield nextgroup=l2FieldName skipwhite
syn match l2FieldName /[^ \t()\[\]{};,#"'`]\+/ contained nextgroup=l2FieldType skipwhite
syn match l2FieldType /\<\%(\d\+\>\)\@![^ \t#]\+/ contained

" extern NAME IN OUT, extern TYPE NAME(PARAMS), callback TYPE NAME(PARAMS),
" extern TYPE (*NAME)(PARAMS)
syn region l2ExternDecl matchgroup=l2Extern start=/\<\%(extern\|callback\)\>/ end=/$/ oneline keepend
      \ contains=l2CType,l2CFunction,l2CPointer,l2ExternName,l2Number,l2Comment,l2Delimiter
syn match l2CType /[^ \t(),#]\+/ contained
syn match l2CFunction /[^ \t(),*#]\+\ze\s*(\%(\s*\*\)\@!/ contained
syn match l2CPointer /\%((\s*\*\s*\)\@<=[^ \t(),*#]\+\ze\s*)\s*(/ contained
syn match l2ExternName /\%(\<extern\s\+\)\@<=[^ \t(#]\+\ze\%(\s\+\d\+\)\{0,2}\s*\%(#.*\)\=$/ contained

" ---------------------------------------------------------------------------
" Imports and directives

syn keyword l2Include import nextgroup=l2ImportPath skipwhite
syn match l2ImportPath /[^ \t#]\+/ contained nextgroup=l2ImportAs,l2ImportOnly skipwhite
syn keyword l2Include cimport nextgroup=l2CImportPath skipwhite
syn match l2CImportPath /"[^"]*"/ contained nextgroup=l2ImportAs skipwhite
syn keyword l2ImportAs as contained nextgroup=l2ImportAlias skipwhite
syn match l2ImportAlias /[^ \t#]\+/ contained nextgroup=l2ImportOnly skipwhite
" (only NAMES, to the line's end)
syn keyword l2ImportOnly only contained nextgroup=l2ImportName skipwhite
syn match l2ImportName /[^ \t#]\+/ contained nextgroup=l2ImportName skipwhite

syn match l2PreProc /^\s*\zs\%(ifdef\|ifndef\|define\)\ze\s/ nextgroup=l2PreProcName skipwhite
syn match l2PreProcName /[^ \t#]\+/ contained
syn match l2PreProc /^\s*\zs\%(elsedef\|endif\)\>/
syn match l2PreProc /^\s*\zsflags\ze\s\+["-]/
" (private ... end, alone on its line)
syn match l2Keyword /^\s*\zsprivate\ze\s*\%(#.*\)\=$/

" ---------------------------------------------------------------------------
" Literals, quotations, comments

syn match l2Escape /\\\%(x\x\x\|u{\x\{1,6}}\|.\)/ contained
syn region l2String start=/"/ skip=/\\./ end=/"/ contains=l2Escape,@Spell
syn match l2Character /'\%([^'\\]\|\\x\x\x\|\\u{\x\{1,6}}\|\\.\)'/

syn match l2Splice /\$\%((\|[^ \t()\[\]{};,#"'`]\+\)/ contained
syn match l2QuoteEscape /\\[`$]/ contained
syn cluster l2Code contains=l2Constant,l2Function,l2WordPointer,l2Number,l2Builtin,l2Operator,
      \l2Conditional,l2Repeat,l2Exception,l2Keyword,l2Return,l2Modifier,l2Directive,l2Define,l2Structure,l2Field,
      \l2Include,l2String,l2Character,l2Comment,l2Splice,l2QuoteEscape
syn region l2Quotation matchgroup=l2QuoteDelim start=/`/ skip=/\\`/ end=/`/ contains=@l2Code

syn keyword l2Todo TODO FIXME XXX NOTE contained
syn match l2Comment /\%(^\|\s\)\zs#.*$/ contains=l2Todo,@Spell
" #name [inputs] -> [outputs]
syn match l2EffectComment /^\s*\zs#[^ \t#\[]\+\s\+\[.*$/ contains=l2EffectName,l2EffectArrow
syn match l2EffectName /#\zs[^ \t\[]\+/ contained
syn match l2EffectArrow /->\|[|*]\|\.\.\./ contained

syn match l2Delimiter /[()\[\]{},]/
" [*, int | int] -> [* | int] above a word, R: [*] -> [*] behind it (after
" l2Delimiter: of two that start at one place the later one counts)
syn match l2Effect /^\s*\zs\[\_s*\*\_[^\]]*\]\_s*->\_s*\[\_s*\*\_[^\]]*\]\(\_s*||\_s*\[\_s*\*\_[^\]]*\]\)*\(\_s*R:\_s*\(\[\_s*\*\_[^\]]*\]\_s*->\_s*\[\_s*\*\_[^\]]*\]\|?\)\)\?/ contains=l2EffectArrow,l2Comment
" S.tags[], S.tags@[]: one word, its [] too
syn match l2ArrayWord /[^ \t()\[\]{};,#"'`]\+\[\]/

" Strings, quotations and :asm bodies span lines, and a definition's head
" decides what follows it: parse from the start.
syn sync fromstart

" ---------------------------------------------------------------------------

hi def link l2Comment       Comment
hi def link l2EffectComment SpecialComment
hi def link l2Effect        Type
hi def link l2EffectName    Function
hi def link l2EffectArrow   SpecialComment
hi def link l2Todo          Todo
hi def link l2String        String
hi def link l2Escape        SpecialChar
hi def link l2Character     Character
hi def link l2Number        Number
hi def link l2Constant      Constant
hi def link l2Function      Function
hi def link l2WordPointer   Function
hi def link l2Builtin       Function
hi def link l2Operator      Operator
hi def link l2Conditional   Conditional
hi def link l2Repeat        Repeat
hi def link l2Exception     Exception
hi def link l2Keyword       Keyword
hi def link l2Return        Statement
hi def link l2Modifier      StorageClass
hi def link l2Directive     PreProc
hi def link l2Local         Identifier
hi def link l2LocalKind     Type
hi def link l2Define        Keyword
hi def link l2DefName       Function
hi def link l2MacroName     Macro
hi def link l2Param         Identifier
hi def link l2AsmName       Function
hi def link l2AsmArrow      Operator
hi def link l2AsmOperand    Identifier
hi def link l2AsmKind       Type
hi def link l2AsmRegister   Special
hi def link l2AsmEffect     Special
hi def link l2AsmBrace      Delimiter
hi def link l2AsmComment    Comment
hi def link l2AsmLabel      Label
hi def link l2ConstName     Constant
hi def link l2Structure     Structure
hi def link l2TypeName      Type
hi def link l2Field         Keyword
hi def link l2FieldName     Identifier
hi def link l2FieldType     Type
hi def link l2Extern        Keyword
hi def link l2CType         Type
hi def link l2CFunction     Function
hi def link l2CPointer      Function
hi def link l2ExternName    Function
hi def link l2Include       Include
hi def link l2ImportPath    String
hi def link l2CImportPath   String
hi def link l2ImportAs      Include
hi def link l2ImportAlias   Identifier
hi def link l2ImportOnly    Include
hi def link l2ImportName    Identifier
hi def link l2PreProc       PreProc
hi def link l2PreProcName   Macro
hi def link l2Splice        Identifier
hi def link l2QuoteEscape   SpecialChar
hi def link l2QuoteDelim    Special
hi def link l2Delimiter     Delimiter

let b:current_syntax = 'l2'

let &cpo = s:cpo_save
unlet s:cpo_save
