# lev_helpfind - the search through all of the help (a part of tools/lev.sl):
# / in the help, :help SOME WORDS
#
# Every topic's text is cut into entries: a listing's row with the lines that
# go on with it, a paragraph, a heading, a topic of the index.  libs/search.sl
# finds them by a few words.  The texts are made when the search opens (what
# scripts, options and lev's other files say is in them), so the search
# always knows what the pages show.
#
# The list is drawn over the windows while it is open.  Enter shows the page
# at the hit, n and N go to the next and the one before, across the pages,
# and Ctrl-O opens the list again as it was.
#
# HELP_SAME has the words that mean the same: a line for each group.  A
# script adds its own with help-same.

import stdlib.sl
import ../libs/search.sl
import ../libs/tui.sl

const HELP_SAME "copy yank duplicate
paste put
cut delete remove erase kill
find search look locate
replace substitute replaced
undo revert history
split divide
close quit exit leave
new create blank empty
arguments args parameters flags
again repeat
inside within between
pattern regex regexp
cancel abort interrupt
highlight highlighted highlighting
program application app executable
vertical vertically
horizontal horizontally
save write store keep
open edit load
go goto jump move switch
line row
bottom end last
top start first beginning
window pane
folder directory tree browser listing
fold collapse hide
unfold opened open
indent shift
complete completion autocomplete suggestion
shortcut key keys map mapping binding keybinding bind
option options setting settings config configure preference
help documentation docs manual
error errors diagnostic diagnostics problem problems warning warnings issue issues
debug debugger debugging
variable variables local locals
value values
show see display view list
run execute launch
compile build built
terminal shell console
script plugin extension
macro record recorded
clipboard system
select selection selected
bookmark mark marks
all every everywhere whole
project files
previous before back backward backwards
next forward forwards step
uppercase upper capital capitals
lowercase lower
word name symbol identifier
function word method procedure
definition declaration defined define
usage usages uses used references reference callers calls
rename renamed
profile profiler performance slow time
memory heap leak leaks allocated
coverage untested
sort order sorted
bigger larger taller higher grow
smaller shrink shrunk narrower
wide wider width
high height
assembly asm machine disassemble
format formatting fmt pretty
colour color coloured colors
restore recover recovery
crash crashed crashes segfault
lesson lessons tutorial exercise exercises course
multiple several more many
edit change modify alter
breakpoint break stop
comment comments
compare difference diff
calls stack
author who blame
watch print
reload reread again
join merge combine
exchange swap
evaluate evaluated result
explain describe comment
resize size
hex binary bytes
character letter
number numbers
session workspace"

# HELP_BASIC has the rows that beginners ask for (as HELP_CALLED names them):
# of rows that answer as well, these come first.
const HELP_BASIC "
normal i
normal d
normal y
normal p
normal u
normal <C-r>
normal .
normal v
normal K
normal gc
normal g.
normal gd
normal <C-p>
motions gg
motions G
motions /
motions n
motions w
insert <Esc>
insert <C-n>
windows w
: :w
: :q
: :wq
: :e
: :sp
: :vs
: :[range]s/re/text/[flags]
: :set
: :map
: :term
: :run
: :debug
: :fmt
: :grep
: :help
: :tabnew
: nu
"

# HELP_CALLED has what people call the thing a row of the help is about, when
# the row itself says it in other words: the row's page (`:` for a command's
# or an option's), its first key or name, and those words; the first of them
# count most.  A page's name twice: the page as a whole.
const HELP_CALLED "normal i start typing write enter text insert mode
normal a append type after
normal I beginning
normal A append end of line
normal o add blank empty line insert line under
normal O add blank empty line insert line over
normal d delete line cut line delete word remove cut
normal c word line overwrite rewrite text
normal > indent tab indentation block shift right left outdent dedent
normal g~ toggle case letters
normal gc comment out uncomment lines toggle comment code ctrl-/ line comment block disable code several multiple lines at once
normal gU uppercase upper case lowercase lower case capitals capitalize all caps
normal x single character letter
normal D remove rest of line kill
normal C rest of line
normal Y copy current whole line duplicate
normal p insert copied text clipboard copy and paste deleted
normal J merge lines into one combine
normal & repeat substitution again
normal r overwrite single character letter
normal ~ toggle case uppercase lowercase capital letter
normal . repeat last command action edit do it again
normal u undo mistake revert take back go back ctrl-z
normal <C-r> redo undone undo the undo ctrl-y ctrl-shift-z
normal m set bookmark position remember place
normal q record macro start stop recording automate
normal @ play run replay execute macro recorded repeat
normal <C-d> scroll half page pagedown pageup
normal <C-e> scroll line without moving cursor
normal <C-f> scroll page down next screen
normal <C-b> scroll page up previous screen
normal zz center centre cursor on screen scroll
normal zf create make fold collapse code block
normal zo toggle fold unfold expand collapse region block
normal zO toggle fold unfold expand collapse nested recursively
normal zR unfold expand collapse all folds everything
normal zd remove folds
normal <C-l> redraw refresh repaint screen garbled broken display
normal <C-o> go jump back previous location position navigate where i was place
normal <Tab> go jump forward next location navigate place
normal K function info hover tooltip quick documentation docs peek signature type show
normal gd go to jump definition open declaration source where is function defined peek ctrl-click f12
normal gD go to jump declaration
normal <C-n> select next occurrence add multi multiple cursors selection ctrl-d same word
normal <C-Down> add multi multiple cursors column editing above below several lines at once
normal <C-p> go to open file by name fuzzy finder quick open search files project ctrl-p switch
normal gt next tab switch change tabs
normal gT previous tab switch change tabs
normal gr find all references usages callers callees who calls function
normal g- undo tree time travel older newer
normal ]d go to next previous error warning problem
normal v select text all everything start selection highlight mark block column rectangular lines line select a word whole file
normal gv reselect select again
normal : command palette prompt ctrl-shift-p run type command
normal <C-w> manage panes splits
normal <C-g> column number position file info path statistics count which file name
normal <C-^> alternate last recent previous file reopen switch between two files closed
normal ZZ save and quit exit
normal ZQ quit exit without saving discard changes force
normal <F1> show get open help
normal <F9> toggle set add remove breakpoint
normal <S-F9> conditional breakpoint
normal <F5> start debugger debug program continue resume launch
normal <S-F5> stop end quit restart debugging debugger session kill program
normal <F6> pause break interrupt running program
normal <F8> continue until here run to cursor
normal <F10> step over into function next line debugger
normal <F12> step out of function finish return
normal <S-F7> record execution time travel reverse debugging
normal <F7> reverse continue backwards debugging
normal <C-F10> step back backwards reverse debugging
normal <S-F8> who changed variable last write watch
normal gl evaluate show result value inline live run word
normal gX extract duplicate duplicated code function refactor
normal gR duplicate duplicated code clones find all
normal 1-9 repeat number times count
normal <Esc> cancel abort command stuck
normal <C-z> background suspend pause shell job
motions h move cursor arrow keys left
motions l move cursor arrow keys right
motions j move cursor arrow keys down next line
motions k move cursor arrow keys up previous line
motions 0 go jump to beginning start of line home
motions ^ go to start beginning of line first character text
motions $ go jump to end of line
motions f jump to character letter in line find
motions t jump until till before character letter
motions ; repeat find character
motions w move forward next word
motions e move end of word
motions b move back previous word
motions gg go jump to top beginning start of file document first line number goto
motions G goto line go jump to bottom end of file document last line number
motions { move by paragraph block next previous blank line
motions ]c next previous change hunk modification git diff
motions zj next previous fold
motions % matching bracket parenthesis brace paren pair jump
motions H top middle bottom of screen visible
motions / find search text in file ctrl-f look for string word backwards regex regular expression pattern
motions n next previous match result occurrence search again find next backwards
motions * search find word under cursor next occurrence same highlight highlight current word
motions ' go jump to bookmark mark
motions ` go jump to bookmark mark exact position place
motions iw select whole word current text object expand extend selection
motions ip select paragraph text object block expand extend selection
motions i( select change delete inside between parentheses brackets round parens text object
motions i[ select change delete inside between square brackets text object
motions i{ select change delete inside between curly braces brackets block text object
motions i< select change delete inside between angle brackets tag text object
motions i\" select change delete inside between quotes string quotation marks text object
visual v select text block column rectangular mode
visual o extend other end start of selection
visual d remove cut selected text selection
visual y copy selected text clipboard selection
visual c overwrite selected text replace
visual > indent tab block shift right left outdent dedent selected
visual gc comment out uncomment selected lines selection toggle comment ctrl-/
visual ~ uppercase lowercase capitals selected text toggle case
visual J merge selected lines
visual p overwrite selection with copied text
visual r fill
visual I column edit block insert same text on several multiple lines at once prefix append
insert <Esc> stop typing leave exit stop insert mode get out finish typing
insert <CR> new line break enter
insert <BS> erase previous letter
insert <Tab> indent insert tab character
insert <C-w> erase previous last word ctrl-backspace
insert <C-u> erase line
insert <C-r> paste while in insert mode from clipboard
insert <C-n> autocomplete autocompletion intellisense suggestions completion popup ctrl-space
insert <C-y> accept reject dismiss completion suggestion
windows s horizontal split pane editor screen below top
windows v vertical split pane editor side by side right
windows w switch change focus next pane other split
windows h go move focus to other pane split between left right up down
windows c close pane split
windows o maximize close other panes splits
windows + resize make height taller bigger smaller shorter pane split
windows > resize make width wider bigger smaller pane split
windows _ maximize height full
windows | maximize width full
windows = equalize equal sizes balance panes splits even
windows x swap exchange panes splits
windows r exchange panes splits
windows K move pane split
windows H move pane split
registers + clipboard system clipboard ctrl-c ctrl-v copy paste other programs applications outside
registers a-z several clipboards named
registers 0 yanked last copied
registers _ delete without copying overwriting clipboard black hole
files -o open several multiple files at start arguments split command line
files +LINE open start at line number command line argument
files -R open readonly view only without changing
files - pipe standard input stdin
files DIR file browser explorer tree manager folder netrw
files -u other config configuration settings startup file init.sl vimrc no none
files -S restore reopen load last session
: :w save file save as ctrl-s store disk another different other name write out
: :up save if changed
: :sav save as another different new other name copy of file rename
: :f rename file name path info unsaved modified
: :cd change current folder working directory project root
: :pwd which show current folder path where am i
: :q exit leave stop editor program without saving discard force force close file get out
: :wq save and exit quit close
: :x save and exit quit close
: :qa exit quit leave everything all files without saving discard force
: :wa save all files everything
: :wqa save all exit quit everything
: :e open load file reload revert discard changes from disk again go to go to closed file again
: :recover restore lost unsaved work after crash swap backup
: :r insert contents of another file paste output of command
: :!CMD run external terminal shell command program filter pipe lines through
: :open new file untitled file browser explorer manager folder tree
: :sp horizontal split pane editor screen two files
: :vs vertical split pane editor side by side two files
: :res resize change window height size pane bigger smaller
: :vert vertical split resize change window width size pane
: :close close pane split
: :only maximize close all other panes splits
: :bn switch next open file cycle
: :bp switch previous open file cycle
: :b switch go to open file by name change
: :ls show list all open files which unsaved modified changed
: :bd close file editor
: :ene new blank untitled file create
: :new new blank untitled file create horizontal
: :vne new blank untitled file create vertical
: :sv view readonly
: :windo run in all panes every
: :bufdo run in all every open files
: :tabdo run in all every tabs
: :copen show errors problems results list panel
: :cclose hide errors problems results list panel
: :cw errors problems results list panel
: :clist show errors problems results
: :cn go to next error problem result
: :cp go to previous error problem result
: :cc go to error number
: :files go to open file by name fuzzy finder quick search project
: :buffers switch go to open files recent list closed file reopen
: :mksession save session workspace open files layout windows restore reopen later
: :tabnew open new file in new tab create
: :tabclose close current tab
: :tabonly close all other tabs
: :tabn switch go to next tab
: :tabp switch go to previous tab
: :tabs list show all open tabs
: :mcall select all occurrences matches multi multiple cursors change every ctrl-shift-l
: :blame git blame annotate author who wrote changed line commit
: :gdiff git diff show view changes compare original modified uncommitted unsaved not saved
: :git git commit push pull status log version control stage add source
: :[range]fold collapse hide code region block
: :folddefs collapse fold all functions words definitions outline
: :grep find search in all files project text folder everywhere ctrl-shift-f ripgrep
: :cdiag list all errors warnings problems panel
: :earlier undo go back in time history minutes ago older version
: :later redo time history newer
: :undolist show undo history tree branches versions
: :u take back mistake
: :red undone
: :[range]s/re/text/[flags] replace find and replace all every in file rename text change ctrl-h substitute whole everywhere regex regular expression count matches occurrences remove trailing whitespace trim
: :[range]d delete remove cut several lines range
: :[range]y copy several lines range all whole file entire everything
: :[range]m move swap line up down reorder drag lines alt-up swap lines
: :[range]t duplicate copy current line below another place
: :[range]j merge lines into one
: :[range]le indentation set
: :[range]ri align text right
: :[range]ce align text center middle
: :[range]ret convert tabs to spaces whitespace
: :[range]= how many line count number total
: :[range]g/RE/CMD delete remove all lines containing matching pattern empty blank run command
: :[range]v/RE/CMD delete keep lines not containing matching without pattern
: :[range]sort alphabetically alphabetical order remove duplicate unique lines reverse numerically
: :[range]normal run keys macro on every all lines repeat
: :[range]> tab shift right selection block
: :[range]< tab shift left outdent dedent selection block
: :set change turn on off enable disable setting preference configure permanently
: :noh clear remove stop hide turn off search highlight highlighting
: :marks list show all bookmarks
: :delm remove clear bookmarks
: :reg show clipboard history contents copied text macros deleted earlier
: :ju location history navigation positions list
: :map custom keyboard shortcut define create change remap rebind keys keybindings hotkey list
: :noremap custom keyboard shortcut remap rebind hotkey
: :unmap remove delete keyboard shortcut mapping hotkey
: :mapclear remove reset all keyboard shortcuts mappings
: :check lint linter compile syntax errors find problems build
: :stack show stack effect contents here types
: :doc what does function do show documentation hover source
: :expand expand macro expansion preprocess
: :[range]fix quick fix quickfix auto correct error lightbulb suggestion repair
: :fixall fix all quick fixes auto fix every error correct whole file automatically
normal g. quick fix quickfix auto fix error apply suggestion lightbulb code action correct import missing
: :rename rename symbol variable function everywhere refactor f2 change name
: :[range]extract extract function method refactor selection move code
: :repeated find duplicate duplicated code clones copy paste refactor
: :same equivalent prove check refactoring
: :[range]rewrite replace in all files project search structural refactor codemod multiple
: :learn tutorial beginner course start teach getting started vimtutor
: :hex hexadecimal view edit binary file bytes dump
: :asm show assembly generated machine code disassembly disassemble compiler output
: :effect type signature stack search find function by
: :fmt format document code file beautify prettier pretty auto indent reformat tidy style clean
: :action quick fix refactor code actions lightbulb suggestions menu import organize
: :symbols go to symbol in file outline functions list structure jump
: :wsymbols go to symbol in workspace project find function class
: :lsp language server start stop restart status setup log intellisense
: :term open integrated terminal shell console bash command prompt run command process
: :sh open integrated terminal console bash command prompt
: :repl interactive interpreter prompt try code
: :run run execute current program file build compile start play
: :test run unit tests all
: :[range]send send selection to terminal repl evaluate execute lines
: :attach hot reload live connect process running
: :[range]patch hot reload function code live running program replace
: :docs browse read language manual reference search standard library api
: :db debugger gdb lldb crash crashes segfault pass arguments parameters
: :debug start debugging debugger with arguments find bug why program crash crashes fails segfault pass arguments parameters
: :dbg debug console panel variables locals call stack window command backtrace stack trace traceback inspect
: :break conditional breakpoint set add
: :nobreak remove clear delete all breakpoints
: :breaks list show all breakpoints
: :profile measure speed slow performance cpu time hot spots optimize benchmark
: :coverage which lines tested code test
: :heap memory usage leaks leaking allocations consumption
: :live evaluate inline show results values as you type watch expression
: :source load reload run script config init.sl vimrc settings
: :l2 evaluate run code expression scripting calculator
: :unload disable remove plugin script extension
: :help manual get find documentation f1
: ts tab size width spaces indentation
: sw indentation size width indent spaces tab
: et spaces instead of tabs soft convert insert indentation
: :[range]comment comment out uncomment lines toggle comment
: cms comment sign symbol character marker for language file type
: list tabs whitespace show trailing spaces invisible hidden characters see blanks non-breaking
: lcs show whitespace symbols characters for tabs spaces line endings end of line
: nu show hide line numbers gutter numbering
: ai auto indentation automatic smart new line
: hls highlight search results matches
: is live search while typing incremental
: ic case insensitive sensitive search upper lower
: scs case sensitive insensitive search upper lower
: check lint errors automatically on save diagnostics squiggles
: stack show stack panel types
: git changed lines gutter signs markers modified diff
: mouse click scroll wheel support select
: cb use system clipboard always by default share copy paste other programs
: lsp language server intellisense completion
: l2lsp language server l2
: hints inlay parameter hints type annotations inline ghost
: semantic syntax highlighting colours colors theme code scheme dark light mode
: stackhints show stack inline hints
: stackline show stack inline hints current line
: wordkinds syntax highlighting colours colors theme code
normal y copy line word text and paste
normal <C-x> skip occurrence next cursor multiple cursors
visual <C-x> skip occurrence next cursor multiple cursors
visual <C-n> add next occurrence multi multiple cursors
visual <Esc> cancel deselect unselect selection
visual zf fold selection collapse
visual r fill selection same character
insert <Up> arrow keys move cursor
files -c run command at start startup command line
files +/PAT open at search match start
motions - up line above
motions <CR> down line below next line
motions ge back previous word end
normal X backspace erase previous character
normal s overwrite character
normal S overwrite whole line
normal gi last insert position continue typing
normal \" named register clipboard copy
normal g& repeat substitution everywhere
insert <Del> erase next character
insert <Left> arrow keys move cursor
insert <Home> beginning start end of line
visual : run command on selected lines
visual O other corner block
visual gx extract function refactor
visual gl evaluate selected expression value
extract gx extract function refactor
windows R exchange panes splits
debugging <CR> backtrace call stack stack trace frame thread caller
debugging c continue next step finish keys panel
debugging w watch expression variable
debugging p pause restart
debugging q hide panel
hex h move bytes cursor
hex gg go to offset address byte
hex w next previous field
hex q close quit hex view
modes a leave exit terminal mode type into program
: :[line]pu paste lines below
: :[line]ma bookmark set
: :hid close without saving keep changes
: :detach stop live hot reload disconnect
: :tabfirst go to first tab
: :tablast go to last tab
: :bf go to first file
: :bl go to last file
: :cfirst first error
: :clast last error
: :mks save session
: :xa save all quit
: :bw close file
modes modes stuck what mode am i in beginner basics how to start vi vim keys
normal normal keyboard shortcuts keys hotkeys keybindings list cheat sheet
motions motions navigation navigate movement moving cursor shortcuts
visual visual selection selecting text shortcuts
insert insert typing writing text shortcuts
cursors cursors multi cursor multiple cursors column editing edit several places at once
windows windows panes splits layout wrap scroll sideways status bar line endings crlf
files files command line arguments flags options usage start autosave backup swap unsaved changed on disk external change auto save
registers registers clipboard copy paste history
commands commands all commands list palette
options options settings preferences configure list
l2 l2 language support
lsp lsp language server intellisense setup python rust typescript javascript go c clangd
terminals terminals integrated terminal shell output leave exit terminal mode scroll programs
debugging debugging debugger how to debug backtrace call stack stack trace traceback variables watch inspect crash segfault
profiling profiling performance slow optimize coverage memory leak flame graph
live live inline results repl notebook
hex hex binary file hexadecimal editor
extract extract refactor refactoring function method
repeated repeated duplicate code clones refactoring
rewrite rewrite structural search replace project refactoring
learn learn tutorial course beginner getting started lessons
scripting scripting init.sl config file configuration vimrc dotfile keep settings permanent permanently default defaults startup plugins plugin extensions addon customize automate macros remember restart
api api script plugin functions"

const HF_HIT 0                  # what a row of the list is: an entry found,
const HF_NEAR 1                 # a word a little like the one typed,
const HF_DOCS 2                 # the L2 documentation's explorer,
const HF_INDEX 3                # the help's topics

const HF_MOST 200               # so many hits are listed
const HF_DOCS_MS 250            # the documentation is asked after this pause in typing

struct HfEntry
    field topic ptr             # the topic's record, and the entry's first line there
    field line i64
    field head ptr              # the headings it is under
    field head_len i64
    field text ptr              # its lines, joined
    field text_len i64
    field left i64              # what of the text is a listing's left part (and two spaces); 0: none
    field starts ptr            # a da: where each of its lines starts in the text
    field same i64              # the first entry with the same text
    field listed i64            # the search that listed it (or one with its text) last
end

global g_hf                     # 1: the list is open
global g_hf_ix                  # the index (0: not made yet) and its entries
global g_hf_ents
global g_hf_q                   # what was typed (a strbuf), and the search before it
global g_hf_last
global g_hf_rows                # the list: HF_, and its hit, or its word's number
global g_hf_sel                 # the row chosen
global g_hf_at                  # the row n and N go on from, -1: they search the page
global g_hf_marks               # what of a line is highlighted (a da)
global g_hf_docs                # how many words `l2docs` has for it: -1 not known, -2 not asked
global g_hf_docs_w              # the timer's or the process's watcher
global g_hf_docs_pid
global g_hf_docs_fd
global g_hf_top                 # where the list was drawn: its first row on the screen,
global g_hf_first               # and the first of its rows shown there
global g_hf_shown
global g_hf_count               # counts the searches
global g_hf_called              # where a row's words are in HELP_CALLED (an smap)
global g_hf_same                # the groups that scripts added (a strlist)

# ---------------------------------------------------------------------------
#  The entries
# ---------------------------------------------------------------------------

#hf-spaces [*, addr | len] -> [* | n]
# The spaces the line starts with.
word hf-spaces
    let a n in
        0 while dup n < if a over + u8@ 32 == else 0 end do 1 + end
    end
end

#hf-gap [*, addr | len] -> [*, end | start]
# In a listing's line: where its left part ends and where its description
# starts (the bytes); 0 0 in a line that has none.
word hf-gap
    let a n in
        a n hf-spaces let i in
            i n == if 0 0 ret end
            # (help-row's: the description at HELP_COL)
            0 0 let k col in
                while k n < col HELP_COL < and do
                    k a n k utf8-len-at + k! col 1 + col!
                end
                i 2 == col HELP_COL == and k n < and k 2 > and if
                    a k + u8@ 32 != a k + 1 - u8@ 32 == and a k + 2 - u8@ 32 == and if
                        k while dup i > if a over + 1 - u8@ 32 == else 0 end do 1 - end k ret
                    end
                end
            end
            # (else the first two spaces, or three where text would have two)
            a i + n i - i 0 > if "  " else "   " end index_of let g in
                g 0 < if 0 0 ret end
                i g + dup a n rot hf-after
            end
        end
    end
end

#hf-after [*, addr, len | pos] -> [* | pos]
# The first byte from pos on that is no space.
word hf-after
    let a n i in
        while i n < if a i + u8@ 32 == else 0 end do i 1 + i! end
        i
    end
end

#hf-names [*, sb, topic, left | left_len] -> [* | sb]
# The names of a listing's row: its left part; a command's and an option's
# other names too.
word hf-names
    let sb r la ln in
        sb la ln strbuf_append 32 strbuf_append_char drop
        # (a command's row: the names doc-cmd has for it)
        ln 1 > if la u8@ 58 == else 0 end if
            g_cmddocs @ da_len for i in
                g_cmddocs @ i da_get let c in
                    c 16 + @ c 24 + @ la ln streq if
                        c @ c 8 + @ split_ws let parts in
                            parts strlist_len for k in
                                sb 58 strbuf_append_char parts k strlist_get strbuf_append 32 strbuf_append_char
                                parts k strlist_get strbuf_append 32 strbuf_append_char drop
                            end
                            parts strlist_free
                        end
                    end
                end
            end
        end
        r @ r 8 + @ "options" streq if
            la ln 61 index_of_byte dup 0 < if drop ln end let n in
                la n "no" starts_with? if la 2 + n 2 - else la n end opt-id let o in
                    o if sb o opt-short strbuf_append 32 strbuf_append_char o opt-name strbuf_append " set " strbuf_append drop end
                end
            end
        end
        sb
    end
end

#hf-called-key [*, sb, topic, left | left_len] -> [* | sb]
# The row's page and its first key or name, as HELP_CALLED has them.
word hf-called-key
    let sb r la ln in
        la ln 32 index_of_byte let k in k 0 >= if k ln! end end
        ln 1 > la ln "," ends_with? and if ln 1 - ln! end
        r @ r 8 + @ "options" streq if
            la ln 61 index_of_byte let k in k 0 >= if k ln! end end
            la ln "no" starts_with? if la 2 + la! ln 2 - ln! end
            sb ": " strbuf_append la ln opt-id dup if opt-short strbuf_append else drop end ret
        end
        ln 1 > if la u8@ 58 == else 0 end if
            # (`:w` of `:w [FILE]` and `:sav` of `:sav[!] FILE`)
            la 1 + ln 1 - 91 index_of_byte let k in k 0 > if k 1 + ln! end end
            la ln "[!]" ends_with? if ln 3 - ln! end
            sb ": " strbuf_append la ln strbuf_append ret
        end
        sb r @ r 8 + @ strbuf_append 32 strbuf_append_char la ln strbuf_append
    end
end

#hf-called [*, entry, topic, left | left_len] -> [*]
# The entry of a row found by what HELP_CALLED has for it too; an option's
# by the words for turning it on and off as well.
word hf-called
    let e r la ln in
        32 strbuf_new r la ln hf-called-key let sb in
            g_hf_called @ sb strbuf_str smap_get let at found in
                g_hf_called!
                32 strbuf_new 10 strbuf_append_char sb strbuf_str strbuf_append 10 strbuf_append_char let line in
                    HELP_BASIC line strbuf_str index_of 0 >= if g_hf_ix @ e 118 search_boost end
                    line strbuf_free
                end
                found if
                    HELP_CALLED at - swap at + swap let wa wn in
                        wa wn 10 index_of_byte let k in g_hf_ix @ e wa k 0 < if wn else k end search_also end
                    end
                end
            end
            r @ r 8 + @ "options" streq if
                sb strbuf_str 2 - swap 2 + swap opt-id let o in
                    o if
                        g_hf_ix @ e "set option turn switch toggle enable disable on off" search_also
                        o opt-kind 0 == if
                            sb strbuf_reset "no" strbuf_append o opt-short strbuf_append " no" strbuf_append o opt-name strbuf_append drop
                            g_hf_ix @ e sb strbuf_str search_also
                        end
                    end
                end
            end
            sb strbuf_free
        end
    end
end

#hf-called-read [*] -> [*]
# Where each row's words are in HELP_CALLED, by the row.
word hf-called-read
    512 smap_new g_hf_called!
    HELP_CALLED 0 let a n i in
        while i n < do
            a i + n i - 10 index_of_byte let k in
                k 0 < if n i - k! end
                a i + k 32 index_of_byte 1 + let t in
                    a i + t + k t - 32 index_of_byte t + let u in
                        g_hf_called @ a i + u i u + 1 + smap_set g_hf_called!
                    end
                end
                i k + 1 + i!
            end
        end
    end
end

#hf-add [*, topic, line, head, head_len, text, text_len, left, starts, names, names_len | weight] -> [*]
# An entry (the text and the starts are the entry's from now on).
word hf-add
    let r l ha hn ta tn left starts na nn weight in
        HfEntry.size halloc as HfEntry let e:HfEntry in
            r e.topic!  l e.line!  ha hn str_copy e.head_len! e.head!
            ta e.text!  tn e.text_len!  left e.left!  starts e.starts!  g_hf_ents @ da_len e.same!  0 e.listed!
            64 strbuf_new r @ r 8 + @ strbuf_append 32 strbuf_append_char ha hn strbuf_append let sb in
                g_hf_ix @ na nn sb strbuf_str ta left + tn left - weight search_add
                left 2 > if r ta left 2 - hf-called else drop end
                sb strbuf_free
            end
            g_hf_ents @ e da_push g_hf_ents!
        end
    end
end

#hf-shown? [*, topic, left | left_len] -> [* | flag]
# Whether the row's left part is what lev shows beside a program's text (a
# share of the time, a result), so nothing to type.
word hf-shown?
    let r a n in
        r @ r 8 + @ "profiling" streq r @ r 8 + @ "live" streq or not if 0 ret end
        a u8@ 58 == if 0 ret end
        a n 32 index_of_byte 0 >= a u8@ 128 >= or
    end
end

#hf-block [*, topic, lines, from, to, head, head_len, row | api] -> [*]
# The lines from to (not included) made an entry: a listing's row, or a
# paragraph; those of the words a script calls (api) come after the others.
word hf-block
    let r ls from to ha hn row api in
        128 strbuf_new 8 da_new 0 let sb starts left in
            to from - for i in
                ls from i + strlist_get let a n in
                    a n hf-spaces let s in
                        i 0 > if sb 32 strbuf_append_char drop end
                        starts sb strbuf_len da_push starts!
                        row i 0 == and if
                            a n hf-gap let e d in
                                d if
                                    sb a s + e s - strbuf_append "  " strbuf_append drop
                                    sb strbuf_len left!
                                    sb a d + n d - strbuf_append drop
                                else
                                    # (a left part so long that the rest is under it)
                                    sb a s + n s - strbuf_append 32 strbuf_append_char drop
                                    sb strbuf_len 1 + left!
                                end
                            end
                        else
                            sb a s + n s - strbuf_append drop
                        end
                    end
                end
            end
            left sb strbuf_len min left!
            sb strbuf_detach let ta tn in
                # (a topic of the index: its page, not its line there)
                r @ r 8 + @ "index" streq row and ta tn 0 link-at 0 > and if
                    ta 1 + ta tn 0 link-at 2 - let na nn in
                        na nn help-topic let t in
                            t if
                                t 0 "" na nn "  " str_cat 2dup ta left + tn left - str_cat 2swap str_free nn 2 + starts na nn 95 hf-add
                                ta tn str_free ret
                            end
                        end
                    end
                end
                row if
                    64 strbuf_new r ta left 2 - 0 max hf-names let names in
                        r from ha hn ta tn left starts names strbuf_str api if 70 elif r ta left 2 - 0 max hf-shown? if 40 elif r @ r 8 + @ "index" streq if 80 else 130 end hf-add
                        names strbuf_free
                    end
                else
                    r from ha hn ta tn 0 starts "" r @ r 8 + @ "index" streq if 70 else 100 end hf-add
                end
            end
        end
    end
end

#hf-row? [*, lines, count | i] -> [* | flag]
# Whether line i starts a row: it has a left part and a description, or the
# description is under it.
word hf-row?
    let ls n i in
        ls i strlist_get let a an in
            a an hf-gap nip if 1 ret end
            i 1 + n >= if 0 ret end
            ls i 1 + strlist_get let b bn in
                bn 0 > b bn hf-spaces a an hf-spaces 8 + >= and
            end
        end
    end
end

#hf-page [* | topic] -> [*]
# The topic's entries.
word hf-page
    dup help-text let r ta tn in
        ta tn lines let ls in
            ls strlist_len let n in
                r @ r 8 + @ "api" streq "" 2 let api ha hn i in
                    # (the first line names the page)
                    while i n < do
                        ls i strlist_get let a an in
                            an 0 == if i 1 + i! continue end
                            a an help-heading? if
                                a ha! an hn!
                                4 da_new 0 da_push let starts in
                                    r i "" a an str_copy 0 starts "" 105 hf-add
                                end
                                i 1 + i! continue
                            end
                            ls n i hf-row? a an hf-spaces let row ind in
                                # as far as the lines go on with it
                                i 1 + let j in
                                    while j n < do
                                        ls j strlist_get let b bn in
                                            bn 0 == b bn help-heading? or if break end
                                            row if
                                                b bn hf-spaces ind <= if break end
                                            else
                                                ls n j hf-row? if break end
                                            end
                                        end
                                        j 1 + j!
                                    end
                                    r ls i j ha hn row api hf-block
                                    j i!
                                end
                            end
                        end
                    end
                end
            end
            ls strlist_free
        end
        ta tn str_free
    end
end

#hf-free [*] -> [*]
# The index and its entries let go.
word hf-free
    g_hf_ix @ 0 == if ret end
    g_hf_ix @ search_free 0 g_hf_ix!
    g_hf_ents @ da_len for i in
        g_hf_ents @ i da_get as HfEntry let e:HfEntry in
            e.head@ e.head_len@ str_free  e.text@ e.text_len@ str_free  e.starts@ da_free  e hfree
        end
    end
    g_hf_ents @ da_clear drop
end

#hf-build [*] -> [*]
# The index made of the help as it is now.
word hf-build
    hf-free
    g_hf_ents @ 0 == if
        1024 da_new g_hf_ents! 64 da_new g_hf_rows! 32 strbuf_new g_hf_q! 32 strbuf_new g_hf_last! 16 da_new g_hf_marks!
    end
    search_new g_hf_ix!
    hf-called-read
    g_hf_ix @ SEARCH_ENGLISH search_stop_words
    g_hf_ix @ SEARCH_ENGLISH_WEAK search_weak_words
    HELP_SAME lines let ls in
        ls strlist_len for i in g_hf_ix @ ls i strlist_get search_same end
        ls strlist_free
    end
    g_hf_same @ if g_hf_same @ strlist_len for i in g_hf_ix @ g_hf_same @ i strlist_get search_same end end
    g_help_topics @ da_len for i in g_help_topics @ i da_get hf-page end
    g_hf_called @ smap_free
    # (the same row on several pages: listed once)
    1024 smap_new let seen in
        g_hf_ents @ da_len for i in
            g_hf_ents @ i da_get as HfEntry let e:HfEntry in
                seen e.text@ e.text_len@ smap_get rot drop if e.same! else drop seen e.text@ e.text_len@ i smap_set drop end
            end
        end
        seen smap_free
    end
end

# ---------------------------------------------------------------------------
#  Searching
# ---------------------------------------------------------------------------

#hf-search [*] -> [*]
# The list for what was typed: the hits, the page shown a little before the
# others; when there are none, or a word that nothing has, what is near.
word hf-search
    g_hf_ix @ as SearchIndex let ix:SearchIndex in
        g_hf_rows @ da_clear drop 0 g_hf_sel! 0 g_hf_first!
        hf-docs-stop
        g_hf_q @ strbuf_str let qa qn in
            ix qa qn search_find drop
            qa qn trim nip 0 == if ret end
        end
        cbuf help? if g_help_topic @ else 0 end let page in
            page if
                ix.hits@ da_len for i in
                    ix i search_hit let h:SearchHit in
                        g_hf_ents @ h.entry@ da_get HfEntry.topic@ page == if h.score@ 120 * 100 / h.score! end
                    end
                end
                ix search_sort
            end
        end
        g_hf_count @ 1 + g_hf_count!
        ix.hits@ da_len for i in
            ix i search_hit let h:SearchHit in
                h.score@ 12 * ix 0 search_hit SearchHit.score@ < g_hf_rows @ da_len HF_MOST 2 * >= or if break end
                g_hf_ents @ g_hf_ents @ h.entry@ da_get HfEntry.same@ da_get as HfEntry let e:HfEntry in
                    e.listed@ g_hf_count @ != if
                        g_hf_count @ e.listed!
                        g_hf_rows @ HF_HIT da_push i da_push g_hf_rows!
                    end
                end
            end
        end
        ix.unknown@ strlist_len ix.fixed@ strlist_len or g_hf_rows @ da_len 0 == or if
            ix.near@ strlist_len for i in g_hf_rows @ HF_NEAR da_push i da_push g_hf_rows! end
            hf-docs-later
        end
        g_hf_rows @ da_len 0 == if g_hf_rows @ HF_INDEX da_push 0 da_push g_hf_rows! end
    end
end

#hf-row-kind [* | i] -> [*, kind | value]
# Row i of the list.
word hf-row-kind 2 * let k in g_hf_rows @ k da_get g_hf_rows @ k 1 + da_get end end

#hf-row-count [*] -> [* | n]
word hf-row-count g_hf_rows @ da_len 2 / end

#hf-hit-count [*] -> [* | n]
# How many of the rows are hits (they come first).
word hf-hit-count
    0 while dup hf-row-count < if dup hf-row-kind drop HF_HIT == else 0 end do 1 + end
end

#hf-hit-of [* | row] -> [*, e:HfEntry | pos]
# A hit's entry, and where in its text it is.
word hf-hit-of
    hf-row-kind nip g_hf_ix @ swap search_hit let h:SearchHit in
        g_hf_ents @ h.entry@ da_get as HfEntry let e:HfEntry in
            e h.pos@ e.left@ + e.text_len@ min
        end
    end
end

#hf-line-of [*, e:HfEntry | pos] -> [* | line]
# Which of the entry's lines, from 0, has the byte of its text.
word hf-line-of
    let e:HfEntry p in
        e.starts@ da_len 1 -
        while dup 0 > if e.starts@ over da_get p > else 0 end do 1 - end
    end
end

# ---------------------------------------------------------------------------
#  The L2 documentation, when the help has nothing
# ---------------------------------------------------------------------------

#hf-docs-word [*] -> [*, addr | len]
# The word to look for there: the first one the help does not have (or that
# another was taken for), else all that was typed.
word hf-docs-word
    g_hf_ix @ as SearchIndex let ix:SearchIndex in
        ix.unknown@ strlist_len if ix.unknown@ 0 strlist_get ret end
        ix.fixed@ strlist_len if ix.fixed@ 0 strlist_get ret end
        g_hf_q @ strbuf_str trim
    end
end

#hf-docs-stop [*] -> [*]
# The timer or the process let go; nothing known.
word hf-docs-stop
    g_hf_docs_w @ if g_hf_docs_w @ ev_cancel 0 g_hf_docs_w! end
    g_hf_docs_pid @ if
        g_hf_docs_pid @ SIGKILL kill_tree ignore g_hf_docs_pid @ wait_code ignore
        g_hf_docs_fd @ close ignore 0 g_hf_docs_pid!
    end
    -2 g_hf_docs!
end

#hf-docs-later [*] -> [*]
# Asks l2docs once nothing was typed for a while (without a terminal: when
# the list is drawn).
word hf-docs-later
    -1 g_hf_docs!
    g_headless @ if ret end
    g_loop @ HF_DOCS_MS 0 q( drop 0 g_hf_docs_w! hf-docs-ask ) ev_timer g_hf_docs_w!
end

#hf-docs-ask [*] -> [*]
# l2docs run for the word: it says how many it finds.
word hf-docs-ask
    docs-program open_pipe "/dev/null" O_WRONLY 0 open_file let da dn r w null in
        da dn cmd_new "--list" cmd_arg "--query" cmd_arg hf-docs-word cmd_arg
        "" cmd_stdin cmd_group cmd_tied
        # (only the line with the count is read: it is on stderr)
        dup -1 null w cmd_spawn_fds swap cmd_free
        da dn str_free w close ignore null close ignore
        let pid in
            pid 0 <= if r close ignore 0 g_hf_docs! ret end
            pid g_hf_docs_pid! r g_hf_docs_fd!
        end
    end
    g_headless @ if g_hf_docs_pid @ wait_code ignore hf-docs-read ret end
    g_loop @ g_hf_docs_pid @ q( drop 0 g_hf_docs_w! hf-docs-read draw g_scr @ tui_render ) ev_child g_hf_docs_w!
end

#hf-docs-read [*] -> [*]
# The process ended: the count it wrote.  When there is one and the list has
# no hits, a row opens the documentation (else Ctrl-D, which hf-note says);
# the index's stays the last.
word hf-docs-read
    256 halloc let buf in
        g_hf_docs_fd @ buf 256 read 0 max let n in
            g_hf_docs_fd @ close ignore 0 g_hf_docs_pid!
            buf n "entries: " index_of let at in
                at 0 < if 0 else
                    buf at + 9 + n at - 9 - 2dup 47 index_of_byte 0 max nip parse_int not if drop 0 end
                end
                g_hf_docs!
            end
        end
        buf hfree
    end
    g_hf_docs @ 0 > hf-hit-count 0 == and if
        hf-row-count if hf-row-count 1 - hf-row-kind drop HF_INDEX == else 0 end let index in
            index if g_hf_rows @ dup da_len 2 - da_truncate g_hf_rows! end
            g_hf_rows @ HF_DOCS da_push 0 da_push index if HF_INDEX da_push 0 da_push end g_hf_rows!
        end
    end
end

# ---------------------------------------------------------------------------
#  The list
# ---------------------------------------------------------------------------

struct HfPlace                  # what Ctrl-O comes back to: a search and the row chosen
    field query ptr
    field query_len i64
    field sel i64
end

#help-hist-clear [*] -> [*]
# The help's way back forgotten.  It has pairs: a topic and the cursor
# there, or HF_LIST and an HfPlace, or 0 and 0 (no page was shown).
word help-hist-clear
    g_help_hist @ da_len 2 / for i in
        g_help_hist @ i 2 * da_get HF_LIST == if
            g_help_hist @ i 2 * 1 + da_get as HfPlace let p:HfPlace in p.query@ p.query_len@ str_free p hfree end
        end
    end
    g_help_hist @ da_clear drop
end

#hf-query! [*, addr | len] -> [*]
# The query, and its search.
word hf-query!
    str_copy let a n in g_hf_q @ strbuf_reset a n strbuf_append g_hf_q! a n str_free end
    -1 g_hf_at! hf-search
end

#hf-open [*, query | query_len] -> [*]
# The list opened on the search for the words (none yet: "").
word hf-open
    str_copy let a n in
        hf-build
        a n hf-query! a n str_free
        1 g_hf!
        g_msg @ strbuf_reset drop
    end
end

#hf-close [*] -> [*]
word hf-close 0 g_hf! hf-docs-stop end

#hf-goto [* | row] -> [*]
# The page of the hit on the row, the cursor on its line and the start of
# what it is in at the window's top; n and N go on from it.
word hf-goto
    let row in
        row hf-hit-of let e:HfEntry pos in
            e pos hf-line-of let k in
                e.topic@ e.line@ k + help-show
                # (the row's first line over it, when there is room)
                k 0 > k g_win @ Win.h@ 1 - < and if g_win @ e.line@ Win.top! end
            end
        end
        row g_hf_at!
        64 strbuf_new row 1 + strbuf_append_int " of " strbuf_append hf-hit-count strbuf_append_int " for \"" strbuf_append
        g_hf_q @ strbuf_str trim strbuf_append "\"  n the next  N the one before  ^O the list" strbuf_append
        strbuf_detach say-str
    end
end

#hf-next [* | dir] -> [*]
# n (1) and N (-1) after a hit: the next one, the one before, round the end.
word hf-next
    let d in
        hf-hit-count let n in
            g_hf_at @ d + n + n % let row in
                row hf-goto
                g_help_hist @ da_len 2 >= if
                    g_help_hist @ dup da_len 2 - da_get HF_LIST == if
                        g_help_hist @ da_last as HfPlace let p:HfPlace in
                            p.query@ p.query_len@ g_hf_q @ strbuf_str streq if row p.sel! end
                        end
                    end
                end
            end
        end
    end
end

#hf-enter-hit [*] -> [*]
# Enter on a hit: its page, the list left on the way back.
word hf-enter-hit
    hf-close
    HfPlace.size halloc as HfPlace let p:HfPlace in
        g_hf_q @ strbuf_str str_copy p.query_len! p.query!  g_hf_sel @ p.sel!
        g_hf_last @ strbuf_reset g_hf_q @ strbuf_str strbuf_append g_hf_last!
        cbuf help? let inside in
            inside if g_help_hist g_help_topic @ push g_help_hist cpos push end
            g_hf_sel @ hf-goto
            inside not if g_help_hist 0 push g_help_hist 0 push end
        end
        g_help_hist HF_LIST push g_help_hist p push
    end
end

#hf-back [* | p:HfPlace] -> [*]
# Ctrl-O to the list (its place taken from the history already): the page
# that was under it, and the list as it was.
word hf-back
    let p:HfPlace in
        g_help_hist @ da_pop swap da_pop let pos arr r in
            g_help_hist arr !
            r if r 0 help-show pos tlen min cpos! clamp-normal set-want end
        end
        p.query@ p.query_len@ g_hf_q @ strbuf_str streq not if p.query@ p.query_len@ hf-query! end
        p.sel@ hf-row-count 1 - 0 max min g_hf_sel!
        g_msg @ strbuf_reset drop
        1 g_hf!
        p.query@ p.query_len@ str_free p hfree
    end
end

#hf-take-near [* | i] -> [*]
# The word nothing has replaced by the i-th near one, and searched again.
word hf-take-near
    g_hf_ix @ as SearchIndex let i ix:SearchIndex in
        ix.near@ i strlist_get str_copy g_hf_q @ strbuf_str str_copy let na nn qa qn in
            ix.unknown@ strlist_len if qa qn ix.unknown@ 0 strlist_get 0 tui_find_ci else -1 end
            ix.unknown@ strlist_len if ix.unknown@ 0 strlist_get nip else 0 end
            let at un in
                at 0 < if na nn hf-query! else
                    qn nn + strbuf_new qa at strbuf_append na nn strbuf_append qa at + un + qn at - un - strbuf_append let sb in
                        sb strbuf_str hf-query! sb strbuf_free
                    end
                end
            end
            na nn str_free qa qn str_free
        end
    end
end

#hf-docs-go [*] -> [*]
# The L2 documentation on the word.
word hf-docs-go
    hf-docs-word str_copy hf-close let a n in a n docs-open a n str_free end
end

#hf-enter [*] -> [*]
# Enter in the list.
word hf-enter
    g_hf_q @ strbuf_len 0 == if g_hf_last @ strbuf_str hf-query! ret end
    hf-row-count 0 == if ret end
    g_hf_sel @ hf-row-kind let kind v in
        kind HF_HIT == if hf-enter-hit ret end
        kind HF_NEAR == if v hf-take-near ret end
        kind HF_DOCS == if hf-docs-go ret end
        hf-close "" help-open
    end
end

#hf-move [* | d] -> [*]
# The row chosen moved.
word hf-move g_hf_sel @ + hf-row-count 1 - min 0 max g_hf_sel! end

#hf-cut-word [*] -> [*]
# The last word typed taken back.
word hf-cut-word
    g_hf_q @ strbuf_str rtrim let a n in
        n while dup 0 > if a over + 1 - u8@ 32 != else 0 end do 1 - end
        g_hf_q @ swap strbuf_truncate drop
    end
    -1 g_hf_at! hf-search
end

#hf-mouse [* | key] -> [*]
# The wheel moves through the list, a click takes the hit it is on.
word hf-mouse
    let k in
        k TUI_KEY_WHEEL_UP == if -3 hf-move ret end
        k TUI_KEY_WHEEL_DOWN == if 3 hf-move ret end
        k TUI_KEY_CLICK == if
            tui_mouse_row g_hf_top @ - let r in
                r 0 >= r g_hf_shown @ < and r g_hf_first @ + hf-row-count < and if r g_hf_first @ + g_hf_sel! hf-enter end
            end
        end
    end
end

#hf-key [* | key] -> [*]
# A key while the list is open: typed text is the query; Up Down (Ctrl-P
# Ctrl-N, Ctrl-K Ctrl-J, Tab, PageUp PageDown) choose, Enter goes there, Ctrl-D
# looks in the L2 documentation, Esc closes it.
word hf-key
    let k in
        k mouse-key? if k hf-mouse ret end
        k TUI_KEY_ESC == k 3 == or if hf-close ret end
        k TUI_KEY_ENTER == if hf-enter ret end
        k TUI_KEY_UP == k 16 == or k 11 == or k TUI_KEY_BACKTAB == or if -1 hf-move ret end
        k TUI_KEY_DOWN == k 14 == or k 10 == or k TUI_KEY_TAB == or if 1 hf-move ret end
        k TUI_KEY_PGUP == k 2 == or if g_hf_shown @ neg hf-move ret end
        k TUI_KEY_PGDN == k 6 == or if g_hf_shown @ hf-move ret end
        k 23 == if hf-cut-word ret end
        k TUI_KEY_BACKSPACE == k 8 == or if
            g_hf_q @ strbuf_len 0 == if hf-close ret end
            g_hf_q @ strbuf_str utf8-last-start g_hf_q @ swap strbuf_truncate drop -1 g_hf_at! hf-search ret
        end
        k 21 == if "" hf-query! ret end
        k 4 == if hf-docs-go ret end
        k 32 >= k 1114112 < and if g_hf_q @ k strbuf_append_utf8 g_hf_q! -1 g_hf_at! hf-search end
    end
end

#hf-help-key [* | key] -> [* | done]
# The help's keys that search: / opens the list, ? is vi's search of the
# page shown, n and N go through the hits after one was opened.
word hf-help-key
    let k in
        k 47 == if "" hf-open 1 ret end
        k 63 == if -1 g_hf_at! 47 normal-key 1 ret end
        # (a search of the page by a word: n and N are its own again)
        k 42 == k 35 == or if -1 g_hf_at! 0 ret end
        g_hf_at @ 0 < if 0 ret end
        k 110 == if 1 hf-next 1 ret end
        k 78 == if -1 hf-next 1 ret end
        0
    end
end

#hf-line-matches [*, addr | len] -> [*]
# g_shl: what of a line of the help the search matched, while n goes
# through its hits.
word hf-line-matches
    let a n in g_shl @ da_clear g_hf_ix @ swap a n search_marks g_shl! end
end

# ---------------------------------------------------------------------------
#  Drawing it
# ---------------------------------------------------------------------------

#hf-put [*, row, col, addr, len, attr | width] -> [*]
# The text in width cells, what the search matched in it bold.
word hf-put
    let r c a n at w in
        w 0 <= if ret end
        g_scr @ r c a n at w tui_put_pad
        g_hf_marks @ da_clear g_hf_ix @ swap a n search_marks g_hf_marks!
        g_hf_marks @ da_len 2 / for i in
            g_hf_marks @ i 2 * da_get g_hf_marks @ i 2 * 1 + da_get let s e in
                a s tui_width let x in
                    a s + e s - tui_width w x - min let cw in
                        cw 0 > if g_scr @ r c x + cw at TUI_BOLD bor TUI_YELLOW tui_fg tui_attr_range end
                    end
                end
            end
        end
    end
end

#hf-hit-text [*, e:HfEntry, pos | width] -> [* | sb]
# What the list shows of a hit in width cells, as a strbuf: its line; of a
# listing's row the left part, and the description from its start or from
# where the match is.
word hf-hit-text
    let e:HfEntry pos w in
        128 strbuf_new let sb in
            e.left@ if sb e.text@ e.left@ 2 - 0 max strbuf_append "  " strbuf_append drop end
            e.left@ if e.left@ else e.starts@ e pos hf-line-of da_get end
            dup let start from in
                pos start - sb strbuf_len + 12 + w > pos start 20 + > and if
                    # (a word's start a little before it)
                    pos 16 - while dup start > if e.text@ over + 1 - u8@ 32 != else 0 end do 1 - end from!
                end
                from start > if sb "… " strbuf_append drop end
                sb e.text@ from + e.text_len@ from - strbuf_append
            end
        end
    end
end

#hf-draw-row [*, row, col, width | i] -> [*]
# Row i of the list: the page, the headings when there is room, the line.
word hf-draw-row
    let r c w i in
        i g_hf_sel @ == let sel in
            sel if TUI_REVERSE else 0 end let at in
                g_scr @ r c 1 w 32 at tui_fill
                g_scr @ r c sel if ">" else " " end at tui_put drop
                i hf-row-kind let kind v in
                    kind HF_HIT == if
                        w 96 >= if 28 elif w 70 >= if 18 else 0 end let hw in
                            i hf-hit-of let e:HfEntry pos in
                                r c 2 + e.topic@ @ e.topic@ 8 + @ at TUI_CYAN tui_fg 10 hf-put
                                hw if r c 13 + e.head@ e.head_len@ at TUI_DIM bor hw hf-put end
                                13 hw if hw 2 + + end let x in
                                    e pos w x - hf-hit-text let sb in
                                        r c x + sb strbuf_str at w x - 1 - hf-put sb strbuf_free
                                    end
                                end
                            end
                        end
                        ret
                    end
                    64 strbuf_new let sb in
                        kind HF_NEAR == if
                            sb "perhaps " strbuf_append g_hf_ix @ SearchIndex.near@ v strlist_get strbuf_append drop
                        elif kind HF_DOCS == if
                            sb ":docs " strbuf_append hf-docs-word strbuf_append "   the L2 documentation has it (" strbuf_append
                            g_hf_docs @ strbuf_append_int ")" strbuf_append drop
                        else
                            sb ":help   the list of the help's topics" strbuf_append drop
                        end
                        g_scr @ r c 2 + sb strbuf_str at w 3 - tui_put_pad
                        sb strbuf_free
                    end
                end
            end
        end
    end
end

#hf-note-docs [* | sb] -> [* | sb]
# How to get to the L2 documentation, when it has the word and the list has
# no row for it.
word hf-note-docs
    g_hf_docs @ 0 > hf-hit-count 0 > and if " (^D: :docs has it)" strbuf_append end
end

#hf-note [*] -> [* | sb]
# What there is to say of the search, as a strbuf: a word taken for another,
# a word nothing has.
word hf-note
    g_hf_ix @ as SearchIndex 64 strbuf_new let ix:SearchIndex sb in
        ix.unknown@ strlist_len if
            sb hf-hit-count if "nothing has " else "nothing in the help has " end strbuf_append drop
            ix.unknown@ strlist_len for i in
                i 0 > if sb " or " strbuf_append drop end
                sb 34 strbuf_append_char ix.unknown@ i strlist_get strbuf_append 34 strbuf_append_char drop
            end
            sb hf-note-docs drop
        end
        ix.fixed@ strlist_len 2 / for i in
            sb strbuf_len if sb ", " strbuf_append drop end
            sb "nothing has \"" strbuf_append ix.fixed@ i 2 * strlist_get strbuf_append 34 strbuf_append_char drop
            i 0 == ix.unknown@ strlist_len 0 == and if sb hf-note-docs drop end
            sb ": this is \"" strbuf_append ix.fixed@ i 2 * 1 + strlist_get strbuf_append 34 strbuf_append_char drop
        end
        sb strbuf_len if
            ix.unknown@ strlist_len hf-hit-count and if sb ": this is without it" strbuf_append drop end
        elif hf-hit-count 0 > ix.full@ 0 == and if
            sb "no place has all the words: the nearest ones" strbuf_append drop
        end
        sb
    end
end

#hf-draw-tips [*, row, col, width | lines] -> [*]
# What may be typed, while nothing is.
word hf-draw-tips
    let r c w n in
        "a few words, in any order: copy line, replace all files
a key: ctrl-w  C-w  ^W  shift f7
a command, an option, a script's word: :w  number  cursor!" lines let ls in
            ls strlist_len n min for i in g_scr @ r i + c 2 + ls i strlist_get TUI_DIM w 3 - tui_put_pad end
            ls strlist_free
        end
        n 3 > g_hf_last @ strbuf_len and if
            "Enter: the last search again, " g_hf_last @ strbuf_str str_cat let a an in
                g_scr @ r 3 + c 2 + a an TUI_DIM w 3 - tui_put_pad a an str_free
            end
        end
    end
end

#hf-draw-whole [*, row, col, width | lines] -> [*]
# Under the list, all of the hit chosen: where it is, and its text wrapped
# (from the line with the match, when that is further down).
word hf-draw-whole
    let r c w n in
        g_scr @ r c w TUI_DIM tui_hline
        g_hf_sel @ hf-row-count < if g_hf_sel @ hf-row-kind drop HF_HIT == else 0 end not if ret end
        g_hf_sel @ hf-hit-of let e:HfEntry pos in
            64 strbuf_new 32 strbuf_append_char e.topic@ @ e.topic@ 8 + @ strbuf_append
            ": " strbuf_append e.head@ e.head_len@ strbuf_append 32 strbuf_append_char let sb in
                g_scr @ r c 2 + sb strbuf_str TUI_DIM c w + 2 - tui_put_clip drop sb strbuf_free
            end
            e.text@ e.text_len@ w 4 - tui_wrap_text let ta tn in
                ta tn lines let ls in
                    # (the row with the match: rows before it are skipped when it would not show)
                    0 0 let k seen in
                        while k ls strlist_len 1 - < if seen ls k strlist_get nip + 1 + pos <= else 0 end do
                            seen ls k strlist_get nip + 1 + seen! k 1 + k!
                        end
                        k n < if 0 else k 1 - ls strlist_len n - min 0 max end k!
                        n for i in
                            k i + ls strlist_len < if r 1 + i + c 2 + ls k i + strlist_get 0 w 4 - hf-put end
                        end
                    end
                    ls strlist_free
                end
                ta tn str_free
            end
        end
    end
end

#hf-draw [*, rows | cols] -> [*]
# The list: in a frame with what was typed at its top (a small window has
# no frame), and under the hits all of the one chosen.
word hf-draw
    # (without a terminal no time passes: asked now)
    g_headless @ g_hf_docs @ -1 == and if hf-docs-ask end
    let rows cols in
        cols 124 min rows 1 - 44 min let w h in
            cols w - 2 / rows 1 - h - 2 / h 9 >= let c r framed in
                g_scr @ r c h w 32 0 tui_fill
                framed if
                    g_scr @ r c h w " search all of the help " 0 tui_box
                    hf-hit-count let n in
                        n if
                            32 strbuf_new 32 strbuf_append_char g_hf_sel @ 1 + n min strbuf_append_int " of " strbuf_append n strbuf_append_int 32 strbuf_append_char let sb in
                                w 50 >= if g_scr @ r c w + sb strbuf_len - 2 - sb strbuf_str 0 tui_put drop end sb strbuf_free
                            end
                        end
                    end
                    r 1 + r! c 1 + c! w 2 - w! h 2 - h!
                end
                # what was typed (its end, when it is long)
                g_scr @ r c "/" TUI_BOLD tui_put drop
                g_hf_q @ strbuf_str let qa qn in
                    0 while qa over + qn 2 pick - tui_width w 4 - > do dup qa qn rot utf8-len-at + end let from in
                        g_scr @ r c 2 + qa from + qn from - 0 w 3 - tui_put_pad
                        g_scr @ r c 2 + qa from + qn from - tui_width + tui_cursor
                    end
                end
                g_hf_q @ strbuf_str trim nip 0 == if r 1 + c w h 1 - hf-draw-tips
                else
                    r 1 + h 1 - let y left in
                        hf-note let sb in
                            sb strbuf_len left 1 > and if
                                g_scr @ y c 2 + sb strbuf_str TUI_ITALIC w 3 - tui_put_pad
                                y 1 + y! left 1 - left!
                            end
                            sb strbuf_free
                        end
                        left 11 >= if
                            left 26 >= if 6 else 4 end let n in
                                y left + n - 1 - c w n hf-draw-whole
                                left n - 1 - left!
                            end
                        end
                        # (the rows that have the one chosen)
                        g_hf_first @ g_hf_sel @ min g_hf_sel @ left - 1 + max 0 max g_hf_first!
                        y g_hf_top! left g_hf_shown!
                        left for i in
                            g_hf_first @ i + hf-row-count < if y i + c w g_hf_first @ i + hf-draw-row end
                        end
                    end
                end
            end
        end
        g_scr @ rows 1 - 0 1 cols 32 0 tui_fill
        g_scr @ rows 1 - 0 cols 64 >= if "Enter goes there, ^O comes back   Up Down choose   Esc closes" else "Enter goes there  Esc closes" end TUI_DIM cols tui_put_pad
    end
end
