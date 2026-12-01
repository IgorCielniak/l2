" L2 source files.  `set filetype` (not setfiletype): Vim's own detection
" has already called *.sl S-Lang by the time this runs.
autocmd BufRead,BufNewFile *.sl set filetype=l2
autocmd BufRead,BufNewFile * if !did_filetype() && getline(1) =~# '^#!.*\<l2\>' | setfiletype l2 | endif
