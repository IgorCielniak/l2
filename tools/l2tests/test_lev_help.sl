# test_lev_help - the search through all of lev's help (tools/lev_helpfind.sl:
# / in the help, :help SOME WORDS) and the library under it, libs/search.sl;
# without a terminal, and on a pseudo-terminal what is highlighted.

import ./lev_screen.sl
import ../../libs/tui.sl
import ../../libs/search.sl

global g_lev_script         # the script it runs at start (a scratch file's name), or 0

# The keys with ^X written for Ctrl-X and ^^ for ^ (a new string).
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word ctl-keys
    0 let a n i in
        n strbuf_new
        while i n < do
            a i + u8@ let c in
                c 94 == i 1 + n < and if
                    1 i+! a i + u8@ dup 94 != if 64 - end
                else c end
                strbuf_append_char
            end
            1 i+!
        end
        strbuf_detach
    end
end

# The editor on a file of two lines, the keys (^X for Ctrl-X), and the
# screen in `out`.
[*, keys:ptr, keys_len:int, size:ptr | size_len:int] -> [*]
word lev
    2swap ctl-keys 2swap
    let ka kn sa sn in
        "a.txt" "one\ntwo\n" write-scratch 2drop
        g_lev_tool "lev" _sup_tool dup strlen cmd_new 120000 cmd_timeout cmd_tied
        "--screen" cmd_arg sa sn cmd_arg "--keys" cmd_arg ka kn cmd_arg
        "-u" cmd_arg g_lev_script @ dup if dup strlen else drop "NONE" end cmd_arg
        "a.txt" cmd_arg "--compiler" cmd_arg compiler-path cmd_arg
        "L2_ROOT" root cmd_env "LEV_CLIPBOARD" "internal" cmd_env "XDG_STATE_HOME" "state" scratch-path cmd_env
        "PATH" path-with-docs cmd_env scratch cmd_cwd run ok
    end
end

# A PATH whose l2docs knows the words mmap and epoll only (lev asks the one beside it,
# or this one).
[*] -> [*, addr:ptr | len:int]
word path-with-docs
    "docs" scratch-path mkdir_p drop
    "docs/l2docs" "#!/bin/sh
case \"$*\" in *mmap|*epoll) n=5;; *) n=0;; esac
echo \"[info] docs entries: $n/100\" >&2
" write-scratch 2dup 0o755 chmod ignore path_dir ":/usr/bin:/bin" str_cat
end

# Line i of the screen, from 0.
[* | i:int] -> [*, addr:ptr | len:int]
word out-line out 10 split_char swap strlist_get end

# Hit i of the list, from 0 (what the search says of itself is above them).
[* | i:int] -> [*, addr:ptr | len:int]
word hit-line
    2 out-line 2dup "no place has" contains? -rot "nothing " contains? or if 3 else 2 end + out-line
end

# What someone may ask, and a part of the line that answers it.
const QUESTIONS "how do I replace in all files|rewrite 'PATTERN'
go back to where I was|<C-o>
show the value of a variable|locals' values
close window|:close
split the window side by side|:vs
undo a change|u  undo
redo a change|<C-r>  redo
copy a line|Y  yank the line
paste from the clipboard|clipboard
find a word in all files|:grep
search and replace|:[range]s/re/text/
jump to the definition|gd
where is this word used|gr
save the file|:w
quit without saving|ZQ
save and quit|:wq
open a file|:e
switch between buffers|buffer
more than one cursor|cursor
set a breakpoint|F9
step into a word|<F10> <F11>
run the tests|:test
run my program|:run
format the file|:fmt
rename a word|:rename
line numbers|number
ignore case when searching|ignorecase
tabs as spaces|expandtab
delete a word|<C-w>  delete the word before
delete to the end of the line|D  delete to the line's end
upper case|gU gu
record a macro|q  q{a-z}
repeat the last change|.  the last change again
fold the lines|zf
sort lines|:[range]sort
indent a block|>
go to line 50|50G
which lines are slow|:profile
memory leaks|:heap
recover a file after a crash|recover
key bindings in my init file|scripting
turn off the mouse|mouse
who changed this line|:blame
autocomplete a word|<C-n> <C-p>
terminal in a window|:term
scroll half a page|<C-d> <C-u>
make the window bigger|+ -
next error|]d
see the machine code|:asm
select everything|visual
comment out lines|gc  comment
undo everything since an hour|:earlier
restore my windows next time|:mksession
move a line down|:[range]m
join two lines|J
insert at the end of the line|A
new line below|o
next window|w <C-w>
search backwards|/ ?
highlight matches off|:noh
stop highlighting|:noh
match a bracket|%
change inside quotes|i\"
open the file tree|listing
list of registers|:reg
tab pages|:tabn
go to previous tab|gT
git changes|:gdiff
compare with the last commit|:gdiff
run a shell command|:!CMD
filter lines through a command|filter
map a key|:map
how do I write a plugin|scripting
language server for python|python
stack at the cursor|:stack
jump to a mark|'
set a mark|m
multiple cursors|cursor
count matches|n (the matches counted
cursor on every match|:mcall
completion in insert mode|<C-n> <C-p>
wrap long lines|A line longer
indent with 2 spaces|sw=4
redraw the screen|<C-l>
test coverage|:coverage
hex dump of a binary|:hex
tutorial|learn
evaluate an expression|:live
ctrl-w v|v <C-v>
where is my init file|init.sl
who calls this function|gr
quit all windows|:qa
read only|-R
suspend the editor|<C-z>
swap two windows|x <C-x>
visual block|v V <C-v>"

# Those that people asked before anybody looked at what the search says to
# them, as they typed them; any of the parts will do.  `-`: lev has no such
# thing, and the search says which word nothing has.  Not answered yet:
# "keep settings after restart"; "autosave"; "can I get back a file I closed
# by accident a minute ago"; "what is the way for see changes I did not save
# yet".
const ASKED "save as another name|:sav[!] FILE;:w [FILE]
see what a function does|K  
repeat last command|.  
turn off line numbers|nu  
copy whole file|:[range]y
open a shell|:sh;:term
paste from system clipboard|+ *;cb=
move a line down|:[range]m
command palette|:  ;: starts the command line
multi cursor|<C-n>;CURSORS;cursors
go to file|<C-p>;:files;:e [FILE]
format document|:fmt
duplicate line|:[range]t;Y  
toggle sidebar|-
find|/ ?
replace|:[range]s/re/text
quit|:q
exit|:q
save|:w
tabs|:tabs;:tabn;expandtab;tabstop;:tabp
mouse|mouse  
search history|<Up>;:reg
go to symbol|:symbols;:wsymbols
peek definition|K  ;gd
expand selection|iw aw;i( a(;ip ap;o  
trim trailing whitespace|:[range]s/re/text
word wrap|A line longer than
zoom in|-
new file|:ene;:open;:new;:e [FILE]
close all other tabs|:tabonly;:tabo
reopen last closed file|<C-^>;:e [FILE];<C-o>
git blame|:blame
integrated terminal|:term
keyboard shortcuts|MAPS;:map;normal;NORMAL MODE
how to exit insert mode|<Esc>
yank to system clipboard|clipboard;+ *
delete till end of line|D  
change inside parentheses|i( a(
delete blank lines|:[range]g/
jump back|<C-o>
split vertical|:vs;v <C-v>
reload file from disk|:e [FILE];CHANGES ON DISK;When something else
indent selection|> <;:[range]>
fold function|:folddefs;zf
run current file|:run
show whitespace|list  
hover docs|K
syntax highlighting off|wordkinds;semantic
rename|:rename NEW  
clipbord|+ *  ;cb=  ;\"  ;The clipboard is the system's;:set clipboard=unnamed makes
line numbers|nu  
indent|> <  ;:[range]>  ;:[range]<  ;sw=4  ;ai  ;:[range]le [N]  
breakpoint|<F9> gb  ;<S-F9> gB  ;:break [if EXPR]  ;:nobreak[!]  ;:breaks  ;<F9> sets a breakpoint
splti screen|s S <C-s>  ;v <C-v>  ;:sp [FILE]  ;:vs [FILE]  ;:new [FILE]  ;:vne [FILE]  ;:sv FILE  
bookmarks|m  ;'  ;`  ;:[line]ma {a-z}  ;:[line]k{a-z}  ;:marks [CHARS]  ;:delm {marks}  
autocomplete|<C-n> <C-p>  ;Ctrl-N Ctrl-P  ;the cursor.  ;<C-y> <C-e>  
redo|<C-r>  ;:red  
comment out|gc  comment
theme|semantic  
close window|c q  ;:close  ;:q  ;:hid [CMD]  ;ZZ  ;ZQ  ;:wq  ;:x  
uppercase|gU gu  ;~ U u  
macro|q  ;@  
backtrace|lines that name them, and a panel;<CR>  ;:dbg [CMD]  
move a line up|:[range]m {line}  
delete to end of line|D  
jump to matching bracket|%  
open a recent file|:buffers  
select the whole file|v V <C-v>  ;v selects characters, V whole
set indent to two spaces|sw=4  ;:set NAME... sets options
go to line number|gg  ;G  ;its line (:12).;(all of them): :%s/a/b/g
repeat last change|.  
remap a key|:map {lhs} {rhs}  ;:noremap {lhs} {rhs}  ;A script maps keys and
step over a function|<F10> <F11>  ;c n s f  ;:dbg [CMD]  
see all compiler errors|:cdiag  ;:check  ;]d [d  
switch to other window|w <C-w>  ;h j k l  ;<C-w>  ;:winc {c}  
turn off syntax higlighting|semantic  
how do I copy a word and paste it somewhere else|y  ;p P  
I closed a file by accident how do I get it back|<C-^>  ;:e [FILE]  ;:ls  ;:b N;:buffers  ;:recover[!]  
my program crashes and I want to see what is on the stack|<F5>  ;:debug [ARGS]  ;:db [ARGS]  ;lines that name them, and a panel;expressions, the breakpoints and
where can I see all the places that call this function|gr  ;gd gD gr  
can I run a shell command without leaving the editor|:!CMD, :{range}!CMD  ;:term [CMD]  ;:sh  ;:r FILE, :r !CMD  
is there a way to pass arguments to my program when it runs|:debug [ARGS]  ;:db [ARGS]  
help I am stuck and typing does nothing what do I press|i <Insert>  ;insert  ;<Esc>  ;<Esc> in normal mode forgets
what is the way for scroll so the current line is in middle of screen|zz zt zb  
can my friend and I edit the same file together live|-
is there a marketplace where I can download plugins|-
fold code|zf  ;zF  ;zo zc za  ;zO zC zA  ;zR zM  ;:[range]fold  ;:folddefs  
go back|<C-o>  ;The jumps (G gg /;<C-^>  ;`  
yank line|y  ;Y  ;:[range]y [x] [N]  
split vertically|:vs [FILE]  ;v <C-v>  ;:vne [FILE]  ;:vert CMD  
goto definition|gd  ;gd gD gr  
comment|gc  comment
serach backwards|/ ?  ;n N  ;* #  
terminal|:term [CMD]  ;:sh  ;terminals  ;Programs run in windows above
rectangle select|v V <C-v>  ;v selects characters, V whole
find references|gr  ;gd gD gr  
reload file|:e [FILE]  ;When something else writes a
paste|p P  ;p  ;<C-r>  ;:[line]pu[!] [x]  
watch variable|w d  ;:dbg [CMD]  ;Expressions (:dbg print, :dbg watch,
how to save as|:sav[!] FILE  ;:w [FILE]  
search in all files|:grep RE [PATH...]  
run my program|:run  ;<F5>  ;:!CMD, :{range}!CMD  
chnage tab width|ts=8  ;sw=4  ;:set NAME... sets options, several
see compiler errors|:check  ;]d [d  ;:cdiag  ;The compiler checks the file;nocheck  ;diagnostics  
switch between split windows|w <C-w>  ;h j k l  ;<C-w>  ;:winc {c}  ;windows  
record keystrokes and play back|q  ;@  
undo all my changes|u  ;:u [N]  ;:earlier [N;:e [FILE]  
shwo documentation for word|K  ;:doc [WORD]  ;:docs [QUERY]  
jump to a specific line|gg  ;G  ;A command may start with
open file tree sidebar|:e [FILE]  ;:open [FILE;DIR  
continue after stopping in debugger|<F5>  ;c n s f  ;:dbg [CMD]  
how do I get out without keeping my changes|:q  ;:qa  ;ZQ  
is there a way to change a word everywhere in the whole project|:rename NEW  ;:[range]rewrite 'PATTERN';:rewrite 'dup 0 ==' '0=?'  ;rewrite  
I want see what is on stack when program is stop|<F9> sets a breakpoint on;Expressions (:dbg print, :dbg watch,;:dbg [CMD]  
my program crashes and I want to know where it happened|<F5>  ;:debug [ARGS]  ;<S-F7> records the program from;<F9> sets a breakpoint on;debugging  
how can I make the editor remember my settings after restart|lev is built with libl2s's;scripting  ;:mksession[!] [FILE]  ;:mksession [FILE] writes the buffers
what is the way to push several lines further to the right|> <  ;:[range]>  
can I install extensions from a marketplace|-
how do I make the font bigger on my screen|-
can two people edit the same file together at once|-
split screen|:sp [FILE]  ;:vs [FILE]  ;s S <C-s>  ;v <C-v>  ;:new [FILE]  ;:vne [FILE]  ;:sv FILE  ;:vert CMD  ;-o -O -p  ;windows  
undo|u  ;:u [N]  ;g- g+  ;:earlier [N  ;:undolist  
folding|zf  ;zF  ;zo zc za  ;zO zC zA  ;zd zE  ;zR zM  ;:[range]fold  ;:folddefs  ;zj zk  
tab width|ts=8  ;sw=4  ;:[range]ret[!] [N]  
sort lines|:[range]sort[!] [n] [i] [u]  ;:!CMD, :{range}!CMD  
git diff|:gdiff  ;:git ARGS  ;git  
minimap|-
show tabs|list  
show trailing spaces|list  
how can I see invisible characters|list  
hide whitespace|list  
show line endings|lcs=
quick fix|g.  
fix all errors|:fixall
auto fix|:fix
apply the suggested fix|g.  
how do I add a missing import|g.  
uncomment|gc  comment
toggle comment|gc  comment
comment a block of code|gc  comment
how do I comment several lines at once|gc  comment
change the comment symbol for a language|cms=
swtich buffer|:bn  ;:bp  ;:b N  ;:bf  ;:bl  ;:ls  ;:buffers  ;<C-^>  ;windows  
join lines|J  ;:[range]j[!] [N]  
snippets|Ctrl-N Ctrl-P  
run tests|:test [ARGS]  ;gl  ;:live [EXPR  
search in all project files|:grep RE [PATH...]  ;:[range]rewrite 'PATTERN' ['REPLACEMENT' [FILE  
go back to previous place|<C-o>  ;:ju  ;`  
paste something I deleted earlier|p P  ;\"  ;:reg [CHARS]  ;:di [CHARS]  ;a-z  ;:[line]pu[!] [x]  ;registers  
select a column block|v V <C-v>  
show who calls this function|gr  ;gd gD gr  
remove trailing whitespace|:[range]s/re/text/[flags] [count]  
stage only some changes|:git ARGS  
move line up or down|:[range]m {line}  
delte the whole word|iw aw  ;iW aW  ;d  ;<C-w>  
repeat the last change|.  
increase number under cursor|-
center screen on cursor|zz zt zb  
continue until next stop|<F5>  ;c n s f  ;:dbg [CMD]  
end of the file|G  
check spelling in comments|-
how do I run the program I am currently editing|:run  ;<F5>  ;:debug [ARGS]  ;terminals  
how can I see the value of a variable when the program is stopped|w d  ;:dbg [CMD]  ;<F9> sets a breakpoint on;Expressions (:dbg print, :dbg watch,;debugging  
I want the tab key to insert spaces not tab characters|et  ;<Tab>  
where is the list of all keyboard shortcuts|<F1>  ;:help [TOPIC]  ;normal  ;motions  ;visual  ;insert  
how to copy the text inside quotes but not the quotes|i\" a\" i' a' i` a`  
how can I add the same text to the beginning of many lines|I A  ;:[range]normal KEYS  ;:[range]s/re/text/[flags] [count]  ;V or <C-v> then <C-n>  ;<C-n>  ;<C-Down> <C-Up>  
the screen shows garbage characters how can I draw it again|<C-l>  
can I open a file on another computer over ssh|-
how do I get back my work after the editor crashed|:recover[!]  ;While a buffer has changes"

# Whether one of the first three hits has one of the parts (between `;`).
[*, parts:ptr | parts_len:int] -> [* | bool]
word answered?
    59 split_char let ps in
        0
        ps strlist_len for i in 3 for k in k hit-line ps i strlist_get contains? or end end
        ps strlist_free
    end
end

# Each question (a line: it, `|`, the parts) asked, and its answer looked for.
[* | questions:ptr] -> [*]
word ask
    let qs in
        qs strlist_len for i in
            qs i strlist_get 2dup 124 index_of_byte let a n at in
                ":help\r/" a at str_cat "16x124" lev
                a at + 1 + n at - 1 - let e en in
                    e en "-" streq if 2 out-line "nothing " contains? else e en answered? end not if
                        a at str_copy ": none of the first three hits has \"" str_cat e en str_cat "\":\n" str_cat out str_cat fail-test
                    end
                end
            end
        end
    end
end

test "questions: the line that answers each is one of the first three hits"
    QUESTIONS lines dup strlist_len 80 > assert-true ask
end

test "questions as people typed them"
    ASKED lines dup strlist_len 150 > assert-true ask
end

test "/ in the help: a list as the words are typed, Enter to the line, n and N, Ctrl-O to the list"
    ":help visual\r/" "24x80" lev
    out "search all of the help" assert-contains out "a few words, in any order" assert-contains
    # each hit: the page, the heading, the line; under them all of the one chosen
    ":help visual\r/close window" "24x80" lev
    0 hit-line "> windows    COMMANDS            :close  close the window (not the last one)" assert-contains
    out "── windows: COMMANDS ──" assert-contains
    # (each key typed searches: a word half typed, one taken back)
    ":help visual\r/clo" "24x80" lev 0 hit-line ":clo" assert-contains
    ":help visual\r/close xx^Wwindow" "24x80" lev 0 hit-line ":close" assert-contains
    # any order, any case
    ":help visual\r/WINDOW Close" "24x80" lev 0 hit-line ":close" assert-contains
    # Enter: the page at the line, n and N across the pages
    ":help visual\r/close window\r" "10x80" lev
    0 out-line ":close              close the window" assert-contains out "[help] windows" assert-contains
    9 out-line "1 of " assert-contains 9 out-line "for \"close window\"  n the next  N the one before  ^O the list" assert-contains
    ":help visual\r/close window\rn" "10x80" lev
    0 out-line "c q                 close the window (not the last one)" assert-contains
    ":help visual\r/leave insert mode\r" "10x80" lev out "[help] insert" assert-contains
    ":help visual\r/leave insert mode\rn" "10x80" lev out "[help] modes" assert-contains
    ":help visual\r/leave insert mode\rnN" "10x80" lev out "[help] insert" assert-contains
    ":help visual\r/close window\rnN" "10x80" lev 0 out-line ":close" assert-contains
    # Ctrl-O: the list as it was (at the hit n went to), the page before under it
    ":help visual\r/close window\rn^O" "10x80" lev
    out "/ close window" assert-contains 1 hit-line "> windows    CTRL-W, THEN A KEY  c q" assert-contains
    ":help visual\r/close window\rn^O\e" "10x80" lev out "[help] visual" assert-contains
    # a link followed in between: back to the page, then to the list
    ":help visual\r/index\r^O\e" "10x80" lev out "[help] visual" assert-contains
    # the hit chosen with the arrows' keys
    ":help visual\r/leave insert mode^N\r" "10x80" lev out "[help] modes" assert-contains
    # q: the file again, nothing left of the search
    ":help visual\r/close window\rq" "10x80" lev out " 1 one" assert-contains 9 out-line "" assert-str=
    # the search before this one
    ":help visual\r/close window\r/\r" "10x80" lev out "/ close window" assert-contains
end

test "? in the help searches the page alone, as / does in a file"
    ":help visual\r?block\r" "10x80" lev out "[help] visual" assert-contains out "Ctrl-V a block" assert-contains
    ":help visual\r?nosuchthing\r" "10x80" lev 9 out-line "pattern not found: nosuchthing" assert-contains
    # (n is the page's then, also after a search through all)
    ":help visual\r/close window\r?screen\rn" "10x80" lev out "[help] windows" assert-contains 9 out-line "for \"" assert-not-contains
end

test "every page says how to search it"
    ":help lsp\r" "10x80" lev 0 out-line "/ searches all of the help" assert-contains
    9 out-line "/ search all the help  ? this page" assert-contains
    ":help lsp\r" "10x40" lev 9 out-line "/ search the help" assert-contains
    ":help\r" "30x80" lev out "search all of the help" assert-contains out "search only this page" assert-contains
end

test ":help WORDS: a name goes to its line, a key as it is typed, other words are searched for"
    ":help windows\r" "10x80" lev out "[help] windows" assert-contains
    ":help :q\r" "10x80" lev 0 out-line "  :q " assert-contains
    ":help ctrl-w\r" "10x80" lev 0 out-line "  <C-w>  " assert-contains
    ":help ^^W\r" "10x80" lev 0 out-line "  <C-w>  " assert-contains
    ":help C-w\r" "10x80" lev 0 out-line "  <C-w>  " assert-contains
    ":help shift f7\r" "10x80" lev 0 out-line "  <S-F7>  " assert-contains
    ":help close window\r" "10x80" lev out "/ close window" assert-contains
    # (from the file: Enter opens the help, q goes back to the file)
    ":help close window\r\r" "10x80" lev out "[help] windows" assert-contains
    ":help close window\r\rq" "10x80" lev out " 1 one" assert-contains out "[help]" assert-not-contains
    ":help close window\r\r^O" "10x80" lev out "/ close window" assert-contains
    ":help close window\r\e" "10x80" lev out " 1 one" assert-contains out "[help]" assert-not-contains
end

test "words for the same thing, keys in every notation"
    ":help\r/duplicate lines" "24x80" lev out "copy the lines below the line" assert-contains out "yank the lines" assert-contains
    ":help\r/ctrl w v" "24x80" lev 0 hit-line "v <C-v>" assert-contains
    ":help\r/<C-w> v" "24x80" lev 0 hit-line "v <C-v>" assert-contains
    ":help\r/^^W v" "24x80" lev 0 hit-line "v <C-v>" assert-contains
end

test "a typing mistake is said; a word that nothing has, and the L2 documentation for it"
    ":help\r/serach backwards" "24x80" lev
    2 out-line "nothing has \"serach\"" assert-contains 2 out-line "this is \"search\"" assert-contains
    0 hit-line "motions" assert-contains
    # nothing: said, with the topics to go to
    ":help\r/qwertzu" "24x80" lev
    2 out-line "nothing in the help has \"qwertzu\"" assert-contains out "> :help   the list of the help's topics" assert-contains
    ":help\r/epoll" "24x80" lev
    2 out-line "nothing in the help has \"epoll\"" assert-contains out "> :docs epoll   the L2 documentation has it (" assert-contains
    ":help\r/mmap" "24x80" lev 2 out-line "nothing has \"mmap\" (^D: :docs has it): this is \"map\"" assert-contains
    ":help\r/qwertzu\r" "24x80" lev out "[help] index" assert-contains
    # the others' hits, without the word nothing has
    ":help\r/close qwertzu window" "24x80" lev
    2 out-line "nothing has \"qwertzu\": this is without it" assert-contains 0 hit-line ":close" assert-contains
end

test "small windows"
    ":help close window\r" "6x30" lev
    out "/ close window\n> windows    :close  close t…\n  windows    c q  close the …\n" assert-contains
    5 out-line "Enter goes there  Esc closes" assert-str=
    # (the end of what was typed, in one as narrow as this)
    ":help close window\r" "3x12" lev 0 out-line "/ e window" assert-str=
    ":help close window\r\r" "4x20" lev 0 out-line ":close" assert-contains
end

test "what scripts add is found: keys, commands, a topic, words for the same thing"
    "s.sl" "\"<C-t>\" q( ) nmap \"normal\" \"<C-t>\" \"put a zebra here\" key-doc
\"hey\" q( ) command \"hey\" \"greets the giraffe\" command-doc
word zoo-help \"ANIMALS\\n\\nThe elephant is large.\\n\" strbuf_append end
\"zoo\" \"the animals\" &zoo-help help-topic-add
\"elephant jumbo\" help-same
" write-scratch 2drop
    "s.sl" drop g_lev_script!
    ":help zebra\r" "24x80" lev 0 hit-line "<C-t>  put a zebra here" assert-contains
    ":help giraffe\r" "24x80" lev 0 hit-line ":hey  greets the giraffe" assert-contains
    ":help jumbo\r" "24x80" lev 0 hit-line "zoo        ANIMALS             The elephant is large." assert-contains
    0 g_lev_script!
end

# lev-start, with path-with-docs.
[*, rows:int | cols:int] -> [*]
word lev-start-docs
    let rows cols in
        g_lev_tool "lev" _sup_tool dup strlen cmd_new 120000 cmd_timeout cmd_tied
        "-u" cmd_arg "NONE" cmd_arg "--compiler" cmd_arg compiler-path cmd_arg
        "L2_ROOT" root cmd_env "LEV_CLIPBOARD" "internal" cmd_env "XDG_STATE_HOME" "state" scratch-path cmd_env
        "PATH" path-with-docs cmd_env "NO_COLOR" cmd_unset_env scratch cmd_cwd
        rows cols pty_spawn g_lev_fd! g_lev_pid!
        rows cols vt_new g_lev_vt!
    end
end

# Whether the text's first cell on the terminal's row is bold.
[*, row:int, addr:ptr | len:int] -> [* | bool]
word bold-at?
    let r a n in
        r screen-row let s sn in
            s sn a n index_of let at in
                at 0 < if 0 ret end
                g_lev_vt @ r s at tui_width vt_cell vt_cell_attr VT_BOLD band 0 !=
            end
        end
    end
end

test "on a terminal: what matched is bold, the L2 documentation is asked"
    24 80 lev-start-docs
    ":help close window\r" keys "search all of the help" wait-screen "not the last one" wait-screen
    2 "close the" bold-at? 1 assert= 2 "the window" bold-at? 0 assert=
    # (nothing here: l2docs is asked once the typing stops)
    "^Ummap" ctl-keys keys "^D: :docs has it" wait-screen
    "^Uclose window\r" ctl-keys keys "[help] windows" wait-screen
    lev-quit
end

# ---------------------------------------------------------------------------
#  libs/search.sl
# ---------------------------------------------------------------------------

# The entries the query finds, in order: "0 2 1".
[*, ix:SearchIndex, query:ptr | query_len:int] -> [*, addr:ptr | len:int]
word found
    let ix:SearchIndex a n in
        ix a n search_find let hits in
            32 strbuf_new hits for i in
                i 0 > if 32 strbuf_append_char end ix i search_hit SearchHit.entry@ strbuf_append_int
            end
            strbuf_detach
        end
    end
end

test "libs/search.sl: words, forms, places and keys"
    search_new let ix:SearchIndex in
        ix SEARCH_ENGLISH search_stop_words
        ix "copy yank" search_same
        ix "y" "keys" "yank into the register" 100 search_add 0 assert=
        ix "<C-w>" "keys" "the windows of the editor and their commands" 100 search_add 1 assert=
        ix ":close" "commands" "closes a window" 100 search_add 2 assert=
        ix "" "about" "Ctrl-W then c, the copies of files that are kept" 100 search_add 3 assert=
        ix "register" found "0" assert-str=
        ix "yank" found "0 3" assert-str=
        ix "copies" found "3 0" assert-str=
        ix "closing the windows" found "2 1" assert-str=
        ix.full@ 1 assert=
        # a key, in each way it is written
        ix "ctrl-w" found "1 3" assert-str= ix "C-W" found "1 3" assert-str= ix "^w" found "1 3" assert-str=
        ix "<c-w>" found "1 3" assert-str= ix "ctrl w" found "1 3" assert-str=
        ix "ctrl-w" search_key "<c-w>" assert-str= ix "alt+shift+f5" search_key "<a-s-f5>" assert-str=
        ix "shift lines" search_key "" assert-str= ix "word" search_key "" assert-str=
        # a name with signs
        ix ":cl" found "2" assert-str=
        # only words that say nothing: they are looked for
        ix "the" found nip 0 > assert-true
        ix "" found "" assert-str= ix "  ?" found "" assert-str=
        # mistakes
        ix "regsiter" found "0" assert-str= ix.fixed@ 1 strlist_get "register" assert-str=
        ix "zzzzzz" found "" assert-str= ix.unknown@ 0 strlist_get "zzzzzz" assert-str=
        # what matched, in any text: whole words, and the beginning of one
        ix "win clos" found 2drop
        8 da_new ix swap "Close the windows" search_marks let m in
            m da_len 4 assert= m 0 da_get 0 assert= m 1 da_get 4 assert= m 2 da_get 10 assert= m 3 da_get 13 assert=
            m da_free
        end
        ix "yank" found 2drop
        8 da_new ix swap "yank, copies, nothing" search_marks let m in
            m da_len 4 assert= m 1 da_get 4 assert= m 2 da_get 6 assert= m 3 da_get 12 assert=
            m da_free
        end
        ix search_free
    end
end

test "search: search_also and search_boost, a name that only starts with the word, nothing but a weak word left"
    search_new let ix:SearchIndex in
        ix SEARCH_ENGLISH search_stop_words ix SEARCH_ENGLISH_WEAK search_weak_words
        ix ":fmt" "" "make it neat" 100 search_add ix swap "format document" search_also
        ix ":repeated" "" "code found several times" 100 search_add drop
        ix "." "" "repeat the last change" 100 search_add drop
        ix "a" "" "the same words" 100 search_add drop
        ix "b" "" "the same words" 100 search_add ix swap 150 search_boost
        ix "c" "" "show the numbers" 100 search_add drop
        ix "format document" search_find 1 assert= ix 0 search_hit SearchHit.entry@ 0 assert=
        ix "repeat" search_find 2 assert= ix 0 search_hit SearchHit.entry@ 2 assert=
        ix "same words" search_find drop ix 0 search_hit SearchHit.entry@ 4 assert=
        ix "show" search_find 1 assert=
        ix "show qwertzu" search_find 0 assert=
        ix search_free
    end
end
