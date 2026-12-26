# test_lev_help - the search through all of lev's help (tools/lev_helpfind.sl:
# / in the help, :help SOME WORDS) and the library under it, libs/search.sl;
# without a terminal, and on a pseudo-terminal what is highlighted.

import ./lev_screen.sl
import ../../libs/tui.sl
import ../../libs/search.sl

global g_lev_script         # the script it runs at start (a scratch file's name), or 0

#ctl-keys [*, addr | len] -> [*, addr | len]
# The keys with ^X written for Ctrl-X and ^^ for ^ (a new string).
word ctl-keys
    0 let a n i in
        n strbuf_new
        while i n < do
            a i + c@ let c in
                c 94 == i 1 + n < and if
                    i 1 + i! a i + c@ dup 94 != if 64 - end
                else c end
                strbuf_append_char
            end
            i 1 + i!
        end
        strbuf_detach
    end
end

#lev [*, keys, keys_len, size | size_len] -> [*]
# The editor on a file of two lines, the keys (^X for Ctrl-X), and the
# screen in `out`.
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

#path-with-docs [*] -> [*, addr | len]
# A PATH whose l2docs knows the words mmap and epoll only (lev asks the one beside it,
# or this one).
word path-with-docs
    "docs" scratch-path mkdir_p drop
    "docs/l2docs" "#!/bin/sh
case \"$*\" in *mmap|*epoll) n=5;; *) n=0;; esac
echo \"[info] docs entries: $n/100\" >&2
" write-scratch 2dup 0o755 chmod ignore path_dir ":/usr/bin:/bin" str_cat
end

#out-line [* | i] -> [*, addr | len]
# Line i of the screen, from 0.
word out-line out 10 split_char swap strlist_get end

#hit-line [* | i] -> [*, addr | len]
# Hit i of the list, from 0 (what the search says of itself is above them).
word hit-line
    2 out-line 2dup "no place has" contains? -rot "nothing " contains? or if 3 else 2 end + out-line
end

# What someone may ask, and a part of the line that answers it.
const QUESTIONS "how do I replace in all files|:rewrite
go back to where I was|<C-o>
show the value of a variable|locals' values
close window|:close
split the window side by side|:vs
undo a change|u  undo
redo a change|<C-r>  redo
copy a line|[range]y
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
comment out lines|I A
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

test "questions: the line that answers each is one of the first three hits"
    QUESTIONS lines let qs in
        qs strlist_len 80 > assert-true
        qs strlist_len for i in
            qs i strlist_get 2dup 124 index_of_byte let a n at in
                ":help " a at str_cat "\r" str_cat "16x124" lev
                a at + 1 + n at - 1 - let e en in
                    0 3 for k in k hit-line e en contains? or end
                    not if
                        a at str_copy ": none of the first three hits has \"" str_cat e en str_cat "\":\n" str_cat out str_cat fail-test
                    end
                end
            end
        end
    end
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
    0 out-line ":q                  close the window; the last one quits lev" assert-contains out "[help] commands" assert-contains
    ":help visual\r/close window\rnN" "10x80" lev 0 out-line ":close" assert-contains
    # Ctrl-O: the list as it was (at the hit n went to), the page before under it
    ":help visual\r/close window\rn^O" "10x80" lev
    out "/ close window" assert-contains 1 hit-line "> commands" assert-contains
    ":help visual\r/close window\rn^O\e" "10x80" lev out "[help] visual" assert-contains
    # a link followed in between: back to the page, then to the list
    ":help visual\r/index\r^O\e" "10x80" lev out "[help] visual" assert-contains
    # the hit chosen with the arrows' keys
    ":help visual\r/close window^N\r" "10x80" lev out "[help] commands" assert-contains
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
    out "/ close window\n> windows    :close  close t…\n  commands   :q  close the w…\n" assert-contains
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

#lev-start-docs [*, rows | cols] -> [*]
# lev-start, with path-with-docs.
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

#bold-at? [*, row, addr | len] -> [* | flag]
# Whether the text's first cell on the terminal's row is bold.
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

#found [*, ix, query | query_len] -> [*, addr | len]
# The entries the query finds, in order: "0 2 1".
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
