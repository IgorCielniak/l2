# tools/lev/help - the help and its topics (a part of tools/lev/main.sl).

# ---------------------------------------------------------------------------
#  Help (:help, F1)
# ---------------------------------------------------------------------------
#
# The help is a buffer of the topic's text, in the window it took over: q
# shows what the window showed before, as it was.  The listings of the
# keys and the commands are made from the keymaps and the command table as
# they are (what define-key-docs and define-command-docs say of them, and
# what a script says of its own, key-doc and command-doc); the list of the
# words a script calls is made from lev's own source.

const HELP_COL 22               # where a listing's descriptions start
const HELP_WIDTH 76             # and where its lines end
const HELP_LEFT 38              # a left part that goes further has them under it

# Whether the buffer is the help's.
[* | buf:Buf] -> [* | bool]
word help? g_help @ == end

# The keymaps and the : commands as lev starts with them, so that the help
# tells the keys and commands a script changed.
[*] -> [*]
word help-snapshot
    KM_COUNT da_new g_defkeys!
    KM_COUNT for j in j g_defkeys g_maps @ rot da_get smap-clone push end
    g_cmds @ smap-clone g_defcmds!
end

# A new map of the same keys and values (the values not copied).
[* | sm:ptr] -> [* | copy:ptr]
word smap-clone 64 smap_new swap q( smap_set ) smap_each end

# Whether the keymap's key (keys-enc's) does what it did at start.
[*, keymap:int, key:ptr | key_len:int] -> [* | bool]
word key-default?
    let km a n in
        km g_defkeys @ da_len >= if 0 ret end
        g_defkeys @ km da_get a n smap_find not if drop 0 ret end
        g_maps @ km da_get a n smap_find not if 2drop 0 ret end
        ==
    end
end

# Whether the : command is the one lev starts with.
[*, name:ptr | name_len:int] -> [* | bool]
word cmd-default?
    let a n in
        g_defcmds @ a n smap_find not if drop 0 ret end
        g_cmds @ a n smap_find not if 2drop 0 ret end
        ==
    end
end

# The keys of the notation as a keymap's key (keys-enc's; a new string).
[*, notation:ptr | notation_len:int] -> [*, addr:ptr | len:int]
word key-enc-of parse-keys dup keys-enc rot da_free end

# The name key-named reads for a key that is no character of its own ("" for
# the others).
[* | key:int] -> [*, addr:ptr | len:int]
word key-name
    let k in
        k TUI_KEY_ESC == if "Esc" ret end
        k TUI_KEY_ENTER == if "CR" ret end
        k TUI_KEY_TAB == if "Tab" ret end
        k TUI_KEY_BACKSPACE == if "BS" ret end
        k TUI_KEY_DELETE == if "Del" ret end
        k TUI_KEY_INSERT == if "Insert" ret end
        k TUI_KEY_UP == if "Up" ret end
        k TUI_KEY_DOWN == if "Down" ret end
        k TUI_KEY_LEFT == if "Left" ret end
        k TUI_KEY_RIGHT == if "Right" ret end
        k TUI_KEY_HOME == if "Home" ret end
        k TUI_KEY_END == if "End" ret end
        k TUI_KEY_PGUP == if "PageUp" ret end
        k TUI_KEY_PGDN == if "PageDown" ret end
        k TUI_KEY_BACKTAB == if "S-Tab" ret end
        k 32 == if "Space" ret end
        ""
    end
end

# The key appended as the help shows it: <C-w>, <CR>, <F1>, <A-x>,
# <C-Down>, <S-F5>, a character as itself.
[*, sb:ptr | key:int] -> [* | sb:ptr]
word key-notation
    let sb k in
        k 16777215 band
        let b in
            # (its modifiers, then its name)
            k TUI_MOD_CTRL band k TUI_MOD_ALT band or k TUI_MOD_SHIFT band or
            b key-name nip 0 > or b 32 < or b TUI_KEY_F1 >= b TUI_KEY_F12 <= and or
            not if
                8 alloc
                let buf in
                    sb buf buf b utf8_encode strbuf_append
                    buf 8 free
                end
                ret
            end
            sb 60 strbuf_append_char
            k TUI_MOD_CTRL band if "C-" strbuf_append end
            k TUI_MOD_ALT band if "A-" strbuf_append end
            k TUI_MOD_SHIFT band if "S-" strbuf_append end
            b key-name
            let na nn in
                nn if na nn strbuf_append 62 strbuf_append_char ret end
            end
            b TUI_KEY_F1 >= b TUI_KEY_F12 <= and if
                70 strbuf_append_char b TUI_KEY_F1 - 1 + strbuf_append_int 62 strbuf_append_char ret
            end
            b 32 < if
                "C-" strbuf_append b 27 < if b 96 + else b 64 + end strbuf_append_char
                62 strbuf_append_char ret
            end
            8 alloc
            let buf in
                buf buf b utf8_encode strbuf_append
                buf 8 free
            end
            62 strbuf_append_char
        end
    end
end

# A keymap's key (keys-enc's) appended as the help shows its keys.
[*, sb:ptr, key:ptr | key_len:int] -> [* | sb:ptr]
word enc-notation
    44 split_char
    let sb parts in
        parts strlist_len for j in
            j parts swap strlist_get parse_int if sb swap key-notation drop else drop end
        end
        parts strlist_free
        sb
    end
end

# n spaces appended (none for n below 1).
[*, sb:ptr | n:int] -> [* | sb:ptr]
word sb-spaces
    let sb n in
        n 0 max for sb 32 strbuf_append_char drop end
        sb
    end
end

# The text wrapped to the columns from col to HELP_WIDTH: its first row
# where sb is, the others indented to col; a newline after it.
[*, sb:ptr, text:ptr, text_len:int | col:int] -> [* | sb:ptr]
word help-wrap
    let sb ta tn c in
        ta tn HELP_WIDTH c - 24 max tui_wrap_text
        let wa wn in
            wa wn 10 split_char
            let rows in
                rows strlist_len for i in
                    i 0 > if sb 10 strbuf_append_char c sb-spaces drop end
                    sb rows i strlist_get strbuf_append drop
                end
                rows strlist_free
            end
            wa wn str_free
        end
        sb 10 strbuf_append_char
    end
end

# A listing's line: the left part (keys, a command) indented two columns,
# the text from HELP_COL (two columns after a longer left part, under one
# that leaves it no room).
[*, sb:ptr, left:ptr, left_len:int, text:ptr | text_len:int] -> [* | sb:ptr]
word help-row
    let sb la ln ta tn in
        sb "  " strbuf_append la ln strbuf_append drop
        tn 0 == if sb 10 strbuf_append_char ret end
        la ln tui_width 2 +
        let w in
            w HELP_LEFT > if sb 10 strbuf_append_char HELP_COL sb-spaces ta tn HELP_COL help-wrap ret end
            w 2 + HELP_COL max
            let c in
                sb c w - sb-spaces ta tn c help-wrap
            end
        end
    end
end

# While a topic is made for a lookup (g_help_anchors): the key, after its
# prefix (k for a keymap's key, : for a command, @ for a script's word), is
# on the line sb is at, unless an earlier line has it.
[*, sb:ptr, prefix:ptr, prefix_len:int, key:ptr | key_len:int] -> [* | sb:ptr]
word help-anchor
    let sb pa pn a n in
        g_help_anchors @ 0 == if sb ret end
        pa pn a n str_cat
        let ka kn in
            g_help_anchors @ ka kn smap_contains? not if
                g_help_anchors @ ka kn sb strbuf_str 10 count_byte smap_set drop
            end
            ka kn str_free
        end
        sb
    end
end

# The text up to its first space (a part of it).
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word first-word 2dup 32 index_of_byte dup 0 < if drop else nip end end

# Whether the word is one of the list's (words between spaces).
# (nothing allocated: the colours ask it of every word of a file)
[*, list:ptr, list_len:int, word:ptr | word_len:int] -> [* | bool]
word word-in?
    0
    let la ln a n i in
        n 0 == if 0 ret end
        while i ln < do
            la i + u8@ 32 <= if
                1 i+!
            else
                i
                while dup ln < and-if la over + u8@ 32 > end do 1 + end
                let e in
                    e i - n == if la i + n a n streq if 1 ret end end
                    e i!
                end
            end
        end
        0
    end
end

# The name a script's description goes by in g_userdocs: the keymap (-1 for
# a command), a colon, the keys or the name (a new string).
[*, keymap:int, key:ptr | key_len:int] -> [*, addr:ptr | len:int]
word user-doc-key
    let km a n in km int>str ":" str_cat 2dup a n str_cat 2swap str_free end
end

# A script's description of the keys (a copy kept; the one before freed).
[*, keymap:int, key:ptr, key_len:int, text:ptr | text_len:int] -> [*]
word user-doc!
    let km a n ta tn in
        g_userdocs @ 0 == if 16 smap_new g_userdocs! end
        km a n user-doc-key
        let ka kn in
            g_userdocs @ ka kn smap_find if strbuf_free else drop end
            g_userdocs @ ka kn tn 1 + strbuf_new ta tn strbuf_append smap_set drop
            ka kn str_free
        end
    end
end

# A script's description of the keys (key-doc), or of a command (keymap
# -1, command-doc); "" for none.
[*, keymap:int, key:ptr | key_len:int] -> [*, addr:ptr | len:int]
word user-doc
    user-doc-key
    let a n in
        g_userdocs @ dup if a n smap_find else 0 end
        a n str_free
        if strbuf_str else drop "" end
    end
end

# The file of the script whose map or command (OW_MAP, OW_CMD) the
# quotation is, "" for none (lev's own, or one :l2 made).
[*, kind:int, keymap:int, key:ptr, key_len:int | q:any] -> [*, addr:ptr | len:int]
word owner-of
    let k km a n q in
        g_owned @ da_len
        while dup 0 > do
            1 -
            g_owned @ over da_get
            let r in
                r 16 + @ k == r 56 + @ q == and
                k OW_CMD == r 24 + @ km == or and
                r 32 + @ r 40 + @ a n streq and
                if drop r @ r 8 + @ path_base_of ret end
            end
        end
        drop ""
    end
end

# What the help says of a key (OW_MAP) or a command (OW_CMD) no description
# of lev's covers: the script's description and its file (a new string).
[*, kind:int, keymap:int, key:ptr | key_len:int] -> [*, addr:ptr | len:int]
word help-other-text
    let k km a n in
        k OW_CMD == if -1 else km end a n user-doc
        k OW_CMD == if g_cmds @ else g_maps @ km da_get end a n smap_find drop
        let da dn q in
            k km a n q owner-of
            let oa on in
                64 strbuf_new da dn strbuf_append
                on if
                    dn if 32 strbuf_append_char end
                    "(" strbuf_append oa on strbuf_append ")" strbuf_append
                end
                dup strbuf_len 0 == if "(no description)" strbuf_append end
                strbuf_detach
            end
        end
    end
end

# smap_each's word for the keys or commands a listing did not show: the
# key added to sl unless seen has it.
[*, sl:a, seen:ptr, key:ptr, key_len:int | value:any] -> [*, sl:a | seen:ptr]
word help-unseen
    drop
    let sl seen a n in
        seen a n smap_contains? not if sl a n strlist_push sl! end
        sl seen
    end
end

# The keys (OW_MAP, of the keymap) or the commands (OW_CMD) of the map
# that the listing did not show (seen has those), in order, under a heading
# (but a script's mode's): a script's, or ones without a description.
[*, sb:ptr, kind:int, keymap:int, map:ptr | seen:ptr] -> [* | sb:ptr]
word help-others
    let sb k km sm seen in
        strlist_new seen sm q( help-unseen ) smap_each drop
        strlist_new
        let keys rows in
            # (each one's row: what it shows, a tab, the key)
            keys strlist_len for j in
                j keys swap strlist_get
                let a n in
                    32 strbuf_new
                    k OW_CMD == if 58 strbuf_append_char a n strbuf_append else a n enc-notation end
                    9 strbuf_append_char a n strbuf_append strbuf_detach
                    rows -rot strlist_push rows!
                end
            end
            rows strlist_sort drop
            # (a script's mode's keys: all of them its own, under its heading)
            rows strlist_len k OW_CMD == km KM_COUNT < or and if
                sb k OW_CMD == if "\nOTHER COMMANDS: A SCRIPT'S, OR WITHOUT A DESCRIPTION\n" else "\nOTHER KEYS: A SCRIPT'S, OR WITHOUT A DESCRIPTION\n" end strbuf_append drop
            end
            rows strlist_len for j in
                j rows swap strlist_get
                2dup 9 index_of_byte
                let ra rn t in
                    ra t + 1 + rn t - 1 -
                    let ea en in
                        sb k OW_CMD == if ":" else "k" end ea en help-anchor
                        ra t k km ea en help-other-text
                        let ta tn in ta tn help-row drop ta tn str_free end
                    end
                    ra rn str_free
                end
            end
            rows strlist_free keys strlist_free
        end
        sb
    end
end

# A line of doc-key's record: its keys that do what they did at start
# (each put in seen) and what they do, when there is one; or a heading.
[*, sb:ptr, rec:ptr | seen:ptr] -> [* | sb:ptr]
word help-key-line
    let sb r seen in
        r 16 + @ 0 == if
            sb 10 strbuf_append_char r 24 + @ r 32 + @ strbuf_append 10 strbuf_append_char ret
        end
        32 strbuf_new
        r 8 + @ r 16 + @ split_ws
        let ks parts in
            parts strlist_len for j in
                j parts swap strlist_get key-enc-of
                let ea en in
                    r @ ea en key-default? if
                        seen ea en 1 smap_set drop
                        sb "k" ea en help-anchor drop
                        ks strbuf_len if ks 32 strbuf_append_char drop end
                        ks ea en enc-notation drop
                    end
                    ea en str_free
                end
            end
            parts strlist_free
            ks strbuf_len if sb ks strbuf_str r 24 + @ r 32 + @ help-row drop end
            ks strbuf_free
        end
        sb
    end
end

# The keymap's keys listed: the ones described (doc-key) in their order,
# then the others.
[*, sb:ptr | keymap:int] -> [* | sb:ptr]
word help-keys
    let sb km in
        64 smap_new
        let seen in
            g_keydocs @ da_len for j in
                j g_keydocs @ swap da_get
                dup @ km == if sb swap seen help-key-line drop else drop end
            end
            sb OW_MAP km g_maps @ km da_get seen help-others drop
            seen smap_free
        end
        sb
    end
end

# The lines of the keymap's listing whose first keys are the list's (words
# between spaces), without the headings.
[*, sb:ptr, keymap:int, list:ptr | list_len:int] -> [* | sb:ptr]
word help-keys-of
    let sb km la ln in
        64 smap_new
        let seen in
            g_keydocs @ da_len for j in
                j g_keydocs @ swap da_get
                let r in
                    r @ km == r 16 + @ 0 > and if
                        la ln r 8 + @ r 16 + @ first-word word-in? if sb r seen help-key-line drop end
                    end
                end
            end
            seen smap_free
        end
        sb
    end
end

# A line of doc-cmd's record: its form when its commands are the ones lev
# starts with (each put in seen); the names left, when some are a script's;
# or a heading.
[*, sb:ptr, rec:ptr | seen:ptr] -> [* | sb:ptr]
word help-cmd-line
    let sb r seen in
        r 8 + @ 0 == if
            sb 10 strbuf_append_char r 32 + @ r 40 + @ strbuf_append 10 strbuf_append_char ret
        end
        32 strbuf_new 0 r @ r 8 + @ split_ws
        let ls shown parts in
            parts strlist_len for j in
                j parts swap strlist_get
                let a n in
                    # (! is read by the command line itself)
                    a n cmd-default? a n "!" streq or if
                        seen a n 1 smap_set drop
                        sb ":" a n help-anchor drop
                        ls strbuf_len if ls 32 strbuf_append_char drop end
                        ls 58 strbuf_append_char a n strbuf_append drop
                        1 shown+!
                    end
                end
            end
            shown parts strlist_len == if ls strbuf_reset r 16 + @ r 24 + @ strbuf_append drop end
            shown if sb ls strbuf_str r 32 + @ r 40 + @ help-row drop end
            parts strlist_free ls strbuf_free
        end
        sb
    end
end

# The : commands listed: the ones described (doc-cmd) in their order, then
# the others.
[* | sb:ptr] -> [* | sb:ptr]
word help-cmds
    64 smap_new
    let sb seen in
        g_cmddocs @ da_len for j in j sb g_cmddocs @ rot da_get seen help-cmd-line drop end
        sb OW_CMD 0 g_cmds @ seen help-others drop
        seen smap_free
        sb
    end
end

# The lines of the commands' listing whose first names are the list's.
[*, sb:ptr, list:ptr | list_len:int] -> [* | sb:ptr]
word help-cmds-of
    let sb la ln in
        64 smap_new
        let seen in
            g_cmddocs @ da_len for j in
                j g_cmddocs @ swap da_get
                let r in
                    r 8 + @ if
                        la ln r @ r 8 + @ first-word word-in? if sb r seen help-cmd-line drop end
                    end
                end
            end
            seen smap_free
        end
        sb
    end
end

# ---------------------------------------------------------------------------
#  Help: the topics
# ---------------------------------------------------------------------------

# A topic: its name, its line on the index, the word that makes its text
# ([* | sb:a] -> [* | sb:a]).
[*, name:ptr, name_len:int, line:ptr, line_len:int | word:ptr] -> [*]
word help-topic-add
    40 halloc
    let na nn la ln w r in
        r na ! r 8 + nn ! r 16 + la ! r 24 + ln ! r 32 + w !
        g_help_topics r push
    end
end

# The help's topics, in the index's order.
[*] -> [*]
word define-help-topics
    16 da_new g_help_topics!
    "index" "this list" &help-index help-topic-add
    "modes" "normal, insert, visual mode, the command line" &help-modes help-topic-add
    "normal" "the keys of normal mode" &help-normal help-topic-add
    "motions" "the motions and the text objects" &help-motions help-topic-add
    "visual" "the keys of visual mode" &help-visual help-topic-add
    "insert" "the keys of insert mode" &help-insert help-topic-add
    "cursors" "more than one cursor: Ctrl-N, Ctrl-Down, :mcall" &help-cursors help-topic-add
    "windows" "windows and buffers: Ctrl-W, :sp, :vs, :b" &help-windows help-topic-add
    "files" "lev's arguments, files, changes on disk, recovery copies, sessions" &help-files help-topic-add
    "large" "files larger than the memory: what is not read yet, what does not work there" &help-large help-topic-add
    "registers" "registers and the clipboard" &help-registers help-topic-add
    "commands" "the : commands, ranges, the command line's keys" &help-commands help-topic-add
    "options" ":set, and the options as they are now" &help-options help-topic-add
    "l2" "L2 files: the stack, K, gd, the checks, :rename, :fmt" &help-l2 help-topic-add
    "lsp" "language servers: diagnostics, K, gd, completion, :rename, :action, :fmt, hints" &help-lsp help-topic-add
    "terminals" "programs in windows: :term, :repl, :run, :test, :db" &help-terminals help-topic-add
    "debugging" "breakpoints, stepping, the values beside the text: F9, F5, :debug" &help-debugging help-topic-add
    "profiling" "the time each line and word took, the lines that did not run, what they allocated: :profile, :coverage, :heap" &help-profiling help-topic-add
    "live" "a word's, a test's or an expression's result beside it as you type: gl, :live" &help-live help-topic-add
    "hex" "a binary file's bytes, and the fields of its format: :hex" &help-hex help-topic-add
    "extract" "the code selected made a word of its own: gx, :extract" &help-extract help-topic-add
    "repeated" "code that is there several times made a word, and shown to do the same: :repeated, gX" &help-repeated help-topic-add
    "rewrite" "search and replace by structure over the project: :rewrite" &help-rewrite help-topic-add
    "learn" "the lessons with exercises: :learn" &help-learn help-topic-add
    "scripting" "init.sl, :source, :l2, maps, commands, hooks, modes" &help-scripting help-topic-add
    "api" "the words a script calls" &help-api help-topic-add
end

# The topic of the name, 0 for none.
[*, name:ptr | name_len:int] -> [* | topic:any]
word help-topic
    let a n in
        g_help_topics @ da_len for j in
            j g_help_topics @ swap da_get
            dup @ over 8 + @ a n streq if ret end
            drop
        end
        0
    end
end

# The one topic whose name starts with the text, 0 for none or more.
[*, text:ptr | text_len:int] -> [* | topic:any]
word help-topic-prefix
    0 0
    let a n found count_ in
        g_help_topics @ da_len for j in
            j g_help_topics @ swap da_get
            dup @ over 8 + @ a n starts_with? if found! 1 count_+! else drop end
        end
        count_ 1 == if found else 0 end
    end
end

# The topic's text (a new string): a line naming it, then its word's.
[* | topic:ptr] -> [*, addr:ptr | len:int]
word help-text
    let r in
        4096 strbuf_new "lev help: " strbuf_append r @ r 8 + @ strbuf_append
        "      |index|  / searches all of the help  q closes it\n\n" strbuf_append
        r 32 + @ call
        strbuf_detach
    end
end

# The index topic's text: what lev is, the help's keys, the topics.
[* | sb:ptr] -> [* | sb:ptr]
word help-index
    "LEV

lev is a modal text editor, written in L2 and for L2: vi's keys, windows,
L2 files highlighted, analysed as they are typed and checked when written,
programs in windows, and scripts in L2 that call the editor's own words.

THIS HELP
" strbuf_append
    "<CR>" "the topic of the link (a name between bars) at the cursor, or of the line's first" help-row
    "<Tab> <S-Tab>" "the next link, the one before" help-row
    "<C-o>" "back to the topic before" help-row
    "q <Esc> :q" "the help closed: the window shows what it showed, as it was" help-row
    "/" "search all of the help: a few words in any order (copy line), a key (ctrl-w), a command; a list to choose from as you type" help-row
    "n N" "after that the next hit, the one before, on whatever page it is; <C-o> comes back to the list" help-row
    "?" "search only this page, as / does in a file (n and N go on in it)" help-row
    "
:help WORDS searches all of the help too (:help replace in all files).
:help TOPIC shows a topic (the start of its name will do).  :help KEYS
goes to the line of a key of normal mode, a motion or a key of visual
mode (:help dd, :help gU, :help <C-w>), :help :NAME to a command's
(:help :w), :help NAME to a word a script calls (:help cursor!).  The
keys are written as nmap reads them: <C-w> is Ctrl-W, <CR> Enter, <Esc>,
<Tab>, <BS> Backspace, <Up>, <F1>, <A-x> Alt-x, <Space>.

TOPICS
" strbuf_append
    g_help_topics @ da_len for j in
        j g_help_topics @ swap da_get
        let r in
            r @ r 8 + @ "index" streq not if
                64 strbuf_new 124 strbuf_append_char r @ r 8 + @ strbuf_append 124 strbuf_append_char strbuf_detach
                let la ln in la ln r 16 + @ r 24 + @ help-row la ln str_free end
            end
        end
    end
end

# The modes topic's text, the scripts' modes' keys after it.
[* | sb:ptr] -> [* | sb:ptr]
word help-modes
    "MODES

lev's modes are vi's.  The last row shows the mode when it is not normal
mode (-- INSERT --, -- VISUAL --, -- VISUAL LINE --, a script's mode's
-- NAME --), and, at its right, the keys of a command half typed.

" strbuf_append
    "normal" "the keys move the cursor and run commands; a count before one repeats it (3j, 2dd): see |normal| and |motions|" help-row
    "insert" "i a I A o O (and c s S C) start it: the keys type text, <Esc> goes back to normal mode: see |insert|" help-row
    "visual" "v selects characters, V lines; the motions move the selection's end, an operator acts on it: see |visual|" help-row
    "command line" ": (and / ? for a search) types a line at the bottom, <CR> runs it, <Esc> cancels it: see |commands|" help-row
    "a script's mode" "a script defines modes (mode-define): their keys first, then normal mode's; <Esc> leaves one: see |scripting|" help-row
    "a terminal" "in a program's window, insert mode types to the program: see |terminals|" help-row
    "
<Esc> in normal mode forgets a count, an operator or a register half
typed.  On a terminal, <C-z> in normal mode suspends lev (fg brings it
back).
" strbuf_append
    help-umodes
end

# The keys of the scripts' modes, under a heading each.
[* | sb:ptr] -> [* | sb:ptr]
word help-umodes
    strlist_new g_umodes @ q( help-umode-name ) smap_each strlist_sort
    let sb names in
        names strlist_len for j in
            j names swap strlist_get
            let a n in
                sb "\nTHE SCRIPT'S MODE " strbuf_append a n strbuf_append 10 strbuf_append_char drop
                g_umodes @ a n smap_find drop
                1 smap_new
                let km seen in
                    sb OW_MAP km g_maps @ km da_get seen help-others drop
                    seen smap_free
                end
            end
        end
        names strlist_free
        sb
    end
end

# smap_each's word for help-umodes: the mode's name added to sl.
[*, sl:List(str), name:ptr, name_len:int | keymap:any] -> [* | sl:List(str)]
word help-umode-name drop strlist_push end

# The normal topic's text: normal mode's keys, from its keymap.
[* | sb:ptr] -> [* | sb:ptr]
word help-normal
    "NORMAL MODE

The keys move the cursor and run commands.  A count typed before a command
repeats it (3x, 2dd, 5j; 0 after a digit is part of the count), \"{c}
before one names the register it uses, and an operator waits for a
motion or a text object (|motions|; dw, c$, yip), or for itself again:
lines (dd, cc, yy, >>, g~~, gUU).  The motions are normal mode's keys
too.
" strbuf_append
    KM_NORMAL help-keys
    "
NOT IN THE KEYMAP
" strbuf_append
    "1-9, then 0-9" "a count" help-row
    "<Esc>" "forget a count, an operator or a register half typed; leave a script's mode" help-row
    "<C-z>" "suspend lev (on a terminal; fg brings it back)" help-row
    "
In a terminal's window, i a I A o O type to the program and <CR> goes to
the place the line names: see |terminals|.  In this help, q <Esc> <CR>
<Tab> <S-Tab> <C-o> are the help's (|index|).
" strbuf_append
end

# The motions topic's text: the motions and text objects, from their keymap.
[* | sb:ptr] -> [* | sb:ptr]
word help-motions
    "MOTIONS

A motion moves the cursor, in normal and visual mode; after an operator,
the operator acts from the cursor to where the motion goes (dw, d$, y},
>G).  A count repeats the motion (3w, d2j).  With an operator, the motions
that go by lines (j k + - <CR> G gg H M L ') act on whole lines.  A text
object, after an operator or in visual mode, is a thing around the
cursor (diw, ci\", yap, vi().

The jumps (G gg / ? n N * # % { } H M L ' `, :N, gd) are recorded in the
jump list: <C-o> goes back, <Tab> forward again.
" strbuf_append
    KM_MOTION help-keys
end

# The visual topic's text: visual mode's keys, from its keymap.
[* | sb:ptr] -> [* | sb:ptr]
word help-visual
    "VISUAL MODE

v selects characters, V whole lines, from where it started to the cursor;
Ctrl-V a block: the columns between the two on each of their lines ($
takes it to each line's end).  The motions and the text objects
(|motions|) move the cursor, a count before one repeating it.  An
operator acts on the selection and ends visual mode.  I and A insert on
each line of it: what is typed on the first goes on the others when Esc
ends the insert (a block's yank pastes as a block).
" strbuf_append
    KM_VISUAL help-keys
end

# The cursors topic's text.
[* | sb:ptr] -> [* | sb:ptr]
word help-cursors
    "CURSORS

Every command typed runs at each cursor: motions, operators (c d y > ...),
insert mode (each key typed goes in at all of them), visual mode, p, x,
r, ~, . and counts.  Each cursor has its own selection, column and
unnamed register (a y at each, then a p at each, pastes each one's own
text).  All the changes of a command are one change for u.  The others
are drawn black on cyan, the last row counts them.

<C-n>         in normal mode the word at the cursor selected; again (and
              in visual mode, with the selection's text): another cursor
              on the next place with it (round the end), selected too
<C-x>         the main cursor to the next place instead of this one
<C-p>         the newest cursor let go, the one before it the main one
V or <C-v> then <C-n>
              a cursor on each line of the selection
<C-Down> <C-Up>
              another cursor on the line below, above
Ctrl-click, Alt-click
              a cursor there, or the one there let go
:mcall [RE]   a cursor at each match of the regex (without one: each
              place with the word at the cursor)
<Esc>         in normal mode with nothing typed: one cursor again (an
              Esc first ends visual or insert mode)

The commands that are about the editor, not the text, run once, at the
main cursor: : commands, / and ? searches, u and Ctrl-R, q and @, marks,
folds (z), windows (Ctrl-W), K, gd, gr, the jumps.  Changing the window
or the buffer lets the others go.
" strbuf_append
end

# The insert topic's text: insert mode's keys (insert-key's).
[* | sb:ptr] -> [* | sb:ptr]
word help-insert
    "INSERT MODE

i a I A o O (and c s S C, which delete first) start it: the keys type text
at the cursor, and <Esc> goes back to normal mode.  What was typed is one
change, for u, and . types it again.  A new line is indented as the line
before (autoindent; :set noai turns it off), and an indentation nothing
was typed after goes again.  Text pasted into the terminal is not
indented.  In an L2 file the last row shows the effect of the word before
the cursor.  <C-n> and <C-p> complete the word being typed from the
buffers' words (in an L2 file, also the names the analysis knows), the
candidates in a box under it.

THE KEYS
" strbuf_append
    "<Esc>" "back to normal mode (the cursor one character back)" help-row
    "<CR>" "a new line, indented as this one" help-row
    "<BS> <C-h>" "delete the character before the cursor (at the line's start: join the line to the one above); in an indentation of spaces, with expandtab, back to the tab stop before" help-row
    "<Del>" "delete the character at the cursor (at the line's end: join the next line)" help-row
    "<Tab>" "spaces to the next stop of sw columns (expandtab), or a tab (:set noet)" help-row
    "<C-w>" "delete the word before the cursor" help-row
    "<C-u>" "delete back to the line's first non-blank" help-row
    "<C-r>" "<C-r>{c}: the register's text typed (a-z, \", 0, + * the clipboard)" help-row
    "<C-c>" "as <Esc>" help-row
    "<C-n> <C-p>" "complete the word: the next candidate, the one before (round through what was typed)" help-row
    "<C-y> <C-e>" "while completing: keep the candidate, put back what was typed" help-row
    "<Left> <Right>" "a character left, right" help-row
    "<Up> <Down>" "the line above, below (the column kept)" help-row
    "<Home> <End>" "the line's start, its end" help-row
    "<F1>" "this help (insert mode ends first)" help-row
end

# The files topic's text: starting lev, files, what keeps work from
# being lost.
[* | sb:ptr] -> [* | sb:ptr]
word help-files
    "FILES

lev [OPTIONS] [+LINE|+/PAT|+CMD] [FILE|DIR|-]... opens each file in a
buffer, the first in the window:

" strbuf_append
    "-o -O -p" "a window for each file, one above another, side by side, or a tab page each" help-row
    "+LINE +" "the first file at the line, at the last line" help-row
    "+/PAT" "at the pattern's first match" help-row
    "-c CMD, +CMD" "the : command run once the files are open (more than one: in turn)" help-row
    "-R" "read-only: :w refuses (:w! writes), the status line says [RO]" help-row
    "-" "a buffer of what stdin gives (:w FILE writes it); the keys then come from the terminal" help-row
    "DIR" "a listing of the directory: <CR> opens the line's file or directory, - goes up, R reads it again" help-row
    "-u INIT" "the script run at start in place of ~/.config/lev/init.sl (NONE: none; see |scripting|)" help-row
    "-S SESSION" "a session :mksession wrote, made again" help-row
    "--" "what follows are files" help-row
    "
CHANGES ON DISK
When something else writes a file lev has open, lev reads it again when
the buffer has no changes (when a window shows it, or the terminal gets
the focus back), and says so; with changes it warns, and :w refuses to
write over the other's text (:w! does, :e! takes it).  A file whose
every line ends in CR LF is read without the CRs and written with them
([dos]).  A file of 64 MB or more is not read as a whole (|large|).

RECOVERY COPIES
While a buffer has changes not written, lev keeps a copy of its text in
~/.local/state/lev/recover ($XDG_STATE_HOME/lev when that is set), two
seconds after the typing stops, and when lev is ended by a signal (a
hangup, SIGTERM) or crashes.  A copy goes when the buffer is written or
lev quits as asked.  Opening a file that has one says so: :recover takes
its text (u takes it back), :recover! drops it.  Another lev editing the
same file is named instead.  However lev ends, the terminal is given back
(a small process waits for it).

SESSIONS
:mksession [FILE] writes the buffers, the tab pages and windows (their
files, cursors, sizes), the folds and the options as a script; lev -S
FILE or :source FILE makes them again.  Windows of no file (terminals,
the help, the quickfix list) are left out.

COMMANDS
" strbuf_append
    "e open w up sav f cd pwd r recover mksession" help-cmds-of
end

# The registers topic's text: the registers and the clipboard.
[* | sb:ptr] -> [* | sb:ptr]
word help-registers
    "REGISTERS

\"{c} before a command names the register it uses: y d c x p and their
kin, visual mode's operators, <C-r>{c} in insert mode and on the
command line.

" strbuf_append
    "\"" "the unnamed one: the last yank or delete (the one used without \"{c})" help-row
    "a-z" "named ones; A-Z appends to a-z" help-row
    "0" "the last yank" help-row
    "_" "none: what is deleted into it goes nowhere" help-row
    "+ *" "the system's clipboard" help-row
    "
The clipboard is the system's when there is one: wl-copy and wl-paste
(Wayland), xclip or xsel (X), else the terminal's (OSC 52, written only).
lev also keeps it in ~/.local/state/lev, so two levs share it, and a line
or block yanked in one pastes back in the other as lines or a block.
:set clipboard=unnamed makes yanks and deletes with no register go to
the clipboard too, and p without one take it.  LEV_CLIPBOARD=internal
keeps it inside lev.

COMMANDS
" strbuf_append
    "reg di y pu marks ma k delm ju" help-cmds-of
end

# The windows topic's text: Ctrl-W's keys, the windows' commands.
[* | sb:ptr] -> [* | sb:ptr]
word help-windows
    "WINDOWS AND BUFFERS

Each file is in a buffer, and a window shows a buffer.  The windows share
the screen, above one another and side by side; each has a status line:
the buffer's name ([+] when it changed since it was written, [dos] when
its file's lines end in CR LF, which it is written back with, [RO] when it
was opened with -R), the cursor's line and column, and where the window
is in the text (All, Top, Bot, a percentage).  A narrow window shows its
marks and the end of the name before the rest.  A line longer than the
window is wide does not wrap: the text moves sideways with the cursor.

CTRL-W, THEN A KEY
" strbuf_append
    "s S <C-s>" "split the window: the buffer again in a new one above" help-row
    "v <C-v>" "the same side by side: the new window on the left" help-row
    "w <C-w>" "the next window" help-row
    "h j k l" "the window left, below, above, right (the arrows too)" help-row
    "c q" "close the window (not the last one)" help-row
    "o" "only this window: the others closed" help-row
    "+ -" "the window a line higher, lower (a count before <C-w>, or after it: that many)" help-row
    "> <" "a column wider, narrower" help-row
    "_ <C-_>" "as high as it goes (with a count: that many lines)" help-row
    "|" "as wide as it goes (with a count: that many columns)" help-row
    "=" "every window the same size, as far as it goes" help-row
    "x <C-x>" "swap this window and the next: they change places (the one before, for the last; with a count, the Nth); the cursor stays where it was on the screen" help-row
    "r <C-r>" "the windows in this one's row or column rotated: the last one first (none of them split)" help-row
    "R" "rotated the other way: the first one last" help-row
    "K J" "this window moved to the top, the bottom: the whole width, half the height" help-row
    "H L" "moved to the far left, the far right: the whole height, half the width" help-row
    "
A window is never less than a line of text and its status line high, and a
column wide (a split without room for two is refused); a window grows
taking lines (columns) from the ones after it, then from the ones before,
and gives them to the next one.  When the terminal changes size the
windows keep their shares of it.

COMMANDS
" strbuf_append
    "sp vs new vne sv close hid only res vert winc windo bn bp b bf bl ls bd bw ene bufdo tabdo e" help-cmds-of
end

# The commands topic's text: the command line, ranges, the commands.
[* | sb:ptr] -> [* | sb:ptr]
word help-commands
    "COMMANDS

: starts the command line: <CR> runs it, <Esc> or <C-c> (or <BS> on an
empty line) cancels it, <Up> and <Down> bring back the lines run before.
On it, <Left> <Right> <Home> <End> (<C-b> <C-f> <C-a> <C-e>) move, <BS>
<Del> <C-d> delete a character, <C-u> <C-k> <C-w> to the start, to the
end, the word before.  <Tab> and <S-Tab> complete the word (a command's
name, a file, a buffer, a help topic, an option; more than one: a box of
them, <Tab> again the next), <C-r>{c} types a register's text and
<C-r><C-w> the word at the cursor.  / and ? are search lines, the same
way.  @: in normal mode runs the last command line again (@@ then too).

A command may start with a range of lines: N (line N), . (the cursor's),
$ (the last), 'x (mark x's), '<,'> (the last selection's, which : in
visual mode types), each with +N or -N after it (lines down, up; alone:
from the cursor's), N,M (from one to the other; N;M counts M from N), %
(all of them): :%s/a/b/g, :2,5d, :.,$>, :.,+3d.  A range alone goes to
its line (:12).  ! after the name forces the command (:q!, :e!).  A
name lev does not know is said so.
" strbuf_append
    help-cmds
end

# What the option does, for the help.
[* | id:int] -> [*, addr:ptr | len:int]
word opt-doc
    dup 1 == if drop "expandtab: Tab types spaces, not a tab" ret end
    dup 2 == if drop "number: the lines' numbers in a column at the left" ret end
    dup 3 == if drop "autoindent: a new line indented as the one before" ret end
    dup 4 == if drop "hlsearch: the last search's matches highlighted (:noh until the next)" ret end
    dup 5 == if drop "incsearch: while / or ? is typed, its matches shown and the cursor at the next" ret end
    dup 6 == if drop "ignorecase: searches and :s ignore the case" ret end
    dup 7 == if drop "smartcase: with ignorecase, a pattern with a capital letter does not ignore it" ret end
    dup 8 == if drop "L2 files checked by the compiler after :w (:check any time; on at start on a terminal)" ret end
    dup 9 == if drop "under the windows, the stack at the cursor in an L2 file" ret end
    dup 10 == if drop "the lines changed since git's index marked in the gutter (+ added, ~ changed, _ lines deleted after)" ret end
    dup 11 == if drop "the mouse: a click puts the cursor there (in its window), a drag selects or moves a status line or a separator, the wheel scrolls; off, the terminal selects text" ret end
    dup 12 == if drop "tabstop: a tab's columns (1 to 32)" ret end
    dup 13 == if drop "shiftwidth: the columns (spaces) of an indent, for > <, Tab and Backspace (1 to 32)" ret end
    dup 14 == if drop "clipboard: =unnamed: yanks and deletes with no register go to the clipboard too, p without one takes it (=: not)" ret end
    dup 15 == if drop "files get their language's server (:help lsp), started on the first one" ret end
    dup 16 == if drop "L2 files through the L2 language server (l2 lsp) too, not lev's own analysis" ret end
    dup 17 == if drop "the servers' inlay hints shown after their lines" ret end
    dup 18 == if drop "the servers' semantic tokens colour the text" ret end
    dup 19 == if drop "in an L2 file, the stack after each line of a word shown after the line" ret end
    dup 20 == if drop "stackhints only on the cursor's line" ret end
    dup 21 == if drop "in an L2 file, the words that name macros, compile-time and :asm words, and the locals, coloured" ret end
    dup 22 == if drop "commentstring: the sign gc comments out with in the files of this one's type (:set cms=//, :set cms=/*%s*/: %s is the text; :set cms= for none)" ret end
    dup 23 == if drop "list: spaces at a line's end, tabs and no-break spaces shown, dim" ret end
    dup 24 == if drop "listchars: what list shows for them: tab: (two signs, or three with its last column's), trail: (spaces after the text), nbsp:, space:, lead: (before the text), eol: (the line's end), extends: and precedes: (a line longer than the window), with commas between; a space is written \\ and a space (:set lcs=tab:>\\ ,trail:-,eol:$)" ret end
    dup 25 == if drop "largefile: files of so many megabytes on are read in parts (:help large); 0: none is" ret end
    dup 26 == if drop "in a large file, the lines not counted yet are counted while nothing is typed" ret end
    drop ""
end

# The options topic's text: :set's options, with their values now.
[* | sb:ptr] -> [* | sb:ptr]
word help-options
    "OPTIONS

:set NAME... sets options, several at once (:set ts=4 sw=2 noet): NAME or
noNAME turns one on or off, NAME! and invNAME the other way, NAME=VALUE
sets a number or a word, NAME? shows it; :set alone shows them all.  The
short names (et, nu, ts ...) do as well.  Here they are as they are now.

" strbuf_append
    OPT_COUNT for j in
        j opt-at
        let i in
            32 strbuf_new i opt-show-short strbuf_detach
            let a n in a n i opt-doc help-row a n str_free end
        end
    end
end

# The l2 topic's text: what lev does with L2 files, its keys and commands.
[* | sb:ptr] -> [* | sb:ptr]
word help-l2
    "L2 FILES

A file whose name ends in .sl is L2: lev highlights it (comments, strings,
numbers, the keywords, the names being defined, effects) and knows
it as `l2 lsp` does (tools/lsp/analysis.sl's analysis of the file and its
imports).  Under the windows, in normal mode, is the stack after the
token at the cursor, as `l2 stack` follows it (:set nostack hides it).
:set stackhints shows the stack after each line of a word after the
line, dim (:set stackline: on the cursor's line only).
The words that name macros (magenta), compile-time words (immediate or
compile-only; red), :asm words (green) and locals (with's names, a
named loop's; cyan, italic) are coloured by kind (:set nowordkinds).

:asm shows the machine code of the word at the cursor (the one its token
names, else the one whose body it is in) in a pane at the right: the
compiler's assembly of the buffer's text (--emit-asm --annotate-asm, at
-O2 or the level :asm -ON sets), its size in bytes at the top (from nasm
and nm, when they are there), each part under the source line it is
from.  Moving in either window moves the other's cursor to the same
line; :w builds it again, and a build's errors show in the pane.

The compiler checks the file (--check, on a copy of the text) after each
:w (:set check, on at start on a terminal; a file is not checked, its
compile-time code not run, just because it was opened) and at :check: a
diagnostic's place is underlined, its line's number red for an error,
yellow for a warning, and its message is shown under the windows when the
cursor is on its line.  A :w while the check of the text before runs ends
that one.  The checks run the tree's l2s; --compiler PATH names another.
With :set l2lsp the file goes to the L2 language server (l2 lsp) as other
languages' files go to theirs (:help lsp): its diagnostics, hover,
definitions, hints and the rest then, not lev's own.

KEYS
" strbuf_append
    KM_NORMAL "K gd ]d" help-keys-of
    "
COMMANDS
" strbuf_append
    "check stack doc expand fix rename extract fmt asm effect" help-cmds-of
end

# The language servers topic's text.
[* | sb:ptr] -> [* | sb:ptr]
word help-lsp
    "LANGUAGE SERVERS

A file gets its language's server (the Language Server Protocol) when
one is configured for its extension and the command is there: one
server per language and project, started for its first file, in the
project's root (the nearest directory from the file's up with one of
the language's marker files or .git, else the file's).  It is told of
the file's changes (as ranges when it takes them so), of :w and of :bd,
and it ends (shutdown, exit) when lev does.  One that ends is started
again after a pause (doubled each time, up to 8 s); after its sixth end
it is left stopped until :lsp restart.  A command that is not there is
said once.

The servers lev knows (:lsp lists them):
  l2           .sl        l2 lsp (the tree's build/l2lsp when there)
  c            .c .h ...  clangd
  rust         .rs        rust-analyzer
  python       .py .pyi   pyright-langserver --stdio
  go           .go        gopls
  typescript   .ts .js .. typescript-language-server --stdio
In init.sl, NAME EXTS CMD lsp-server sets one (\"zig\" \".zig\" \"zls\"
lsp-server; \"\" as the command: none) and NAME MARKERS lsp-root its
project's markers; :lsp server and :lsp root do so from the command
line.  :set nolsp turns them off.  L2 files keep lev's own analysis
(:help l2) unless :set l2lsp sends them through the L2 server.

What a server does, where it can:
  diagnostics    as the compiler's: underlined, the message on the
                 cursor's line, ]d [d go through them
  K              its hover, in a box
  gd gD gr       to the definition or declaration; the references on the
                 quickfix list (several places: on it too)
  Ctrl-N Ctrl-P  in insert mode its completion (on its trigger characters
                 too); Ctrl-Y keeps a snippet, Tab goes to its next place
                 and what is typed takes the place's text
  Ctrl-K         in insert mode its signature help (on ( and , too), the
                 parameter bold, under the windows until ) or Esc
  :rename NEW    in the buffers and the files on the disk
  :action        its code actions here (or for a range j inj 's lines), a menu
  :fmt           its formatting (:'<,'>fmt the lines, when it can)
  hints          its inlay hints after the line's end (:set nohints)
  colours        its semantic tokens over lev's own (:set nosemantic)
  :symbols       the file's symbols, :wsymbols [QUERY] the project's,
                 in a picker
:lsp log shows what the buffer's server wrote on stderr.

COMMANDS
" strbuf_append
    "lsp action symbols wsymbols" help-cmds-of
end

# The terminals topic's text: programs in windows and their commands.
[* | sb:ptr] -> [* | sb:ptr]
word help-terminals
    "PROGRAMS IN WINDOWS

Programs run in windows above the current one, on pseudo-terminals, told
the window's size.  A terminal emulator (stdlib/tui/vt.sl) draws their output,
in their colours, so full-screen programs work; the buffer's text is the
lines that went off the screen, then the screen.  When the program ends,
[exited N] says its exit code.

In such a window, i a I A o O type to the program (<Esc> goes back to
normal mode, <C-\\> sends the program an Esc), and <CR> on a line naming
a place (FILE:LINE or FILE:LINE:COL, as the compiler's errors do) goes
there, in a window showing a file.  A program's buffer is no file's: :w
refuses it, and :q refuses its window while the program runs (:q! ends
it).  :!CMD runs a command in such a window too; :{range}!CMD filters the
lines through it instead.

COMMANDS
" strbuf_append
    "term ! repl run test send docs db" help-cmds-of
end

# The scripting topic's text: init files, scripts' commands, an example.
[* | sb:ptr] -> [* | sb:ptr]
word help-scripting
    "SCRIPTING

lev is built with libl2s's eval and its word table, so the L2 it evaluates
calls the editor's own words.  On a terminal, at start, it evaluates
~/.config/lev/init.sl ($LEV_INIT names another file; $XDG_CONFIG_HOME/lev
when that is set), then ~/.config/lev/plugins/*.sl in their names' order;
-u FILE evaluates FILE instead (-u NONE: nothing).

COMMANDS
" strbuf_append
    "source l2 unload" help-cmds-of
    "
What a script prints is shown as a message (in a box when it is longer
than a line).  An error thrown in a script (except.sl's throw), or one
that does not compile, is reported, and the editor goes on; so is a
fault in its code (a bad address, a division by 0, calls too deep), and
Ctrl-C stops a script that runs too long (or a :expand that hangs).  The
scripts' imports come from the L2 tree lev is in (or $L2_ROOT, or one in
~/.local/share/l2, /usr/local/share/l2, /usr/share/l2 or /usr/lib/l2).
The maps, commands, hooks, timers and words a script makes are its own:
sourced again, it replaces them; :unload, or an error at its top level,
takes them away, and the ones they replaced come back.

A script maps keys and defines commands with quotations:

    \"<C-t>\" q( \"TODO: \" insert ) nmap        # nmap vmap: normal, visual mode
    \"Q\" q( 0 ) omap                          # a motion: leaves a position
    \"hello\" q( cmd-arg message ) command     # :hello ARG
    500 q( \"later\" message ) after           # once, 500 ms from now
    60000 q( save-notes ) every               # again and again
    \"date\" q( let out:str code in out message end ) run-out  # a command's output
    \"write\" q( \"saved\" message ) on          # hooks: \"write\", \"open\"
    \"notes\" q( \"[notes]\" \"a\\nb\\n\" pane ) command
    \"make\" q( \"make -j8\" run ) command       # a program in a window
    \"win\" mode-define                        # a mode of the script's: its
    \"win\" \"h\" q( \"<C-w>h\" keys ) mode-map    # keys, then normal mode's
    \"<C-w>m\" q( \"win\" mode-enter ) nmap      # (<Esc> leaves it)

and sets the comment sign of files by their extension or name:

    \".zig .foo\" \"//\" comment-sign           # \"/* %s */\": %s is the text

and describes them for this help (the mode: normal, visual, motion, or a
script's mode's name):

    \"normal\" \"<C-t>\" \"types TODO:\" key-doc
    \"hello\" \"shows its argument\" command-doc
    \"greet hello welcome\" help-same     # the help's search: the same thing

The session has the compile-time words of short_circuit.sl, quot.sl,
except.sl, arr.sl and gvars.sl (and-if and or-if, q( and curry, try, range,
global); the runtime words
are the editor's, so a script shares its heap and its try.  An import in
a script would make copies of a library, with state of their own.

|api| lists the words a script calls.
" strbuf_append
end

# The words of lev's source's section of them, each with its effect and
# its comment.
[* | sb:ptr] -> [* | sb:ptr]
word help-api
    "THE WORDS A SCRIPT CALLS

Every word of the editor's can be called; these are the ones made for
scripts (lev's source lists them, tools/lev/script.sl).

" strbuf_append
    "tools/lev/script.sl" root-file
    let pa pn in
        pa pn file_read
        if
            let ta tn in ta tn api-words ta tn str_free end
        else
            2drop "(" strbuf_append pa pn strbuf_append " is not there to list them from.)\n" strbuf_append
        end
        pa pn str_free
    end
end

# The words of the source's section "Scripting: the words a script
# calls": each one's name and effect, then its comment (which is above the effect).
[*, sb:ptr, source:ptr | source_len:int] -> [* | sb:ptr]
word api-words
    lines -1 0 64 strbuf_new 0
    let sb sl hdr state desc i in
        while i sl strlist_len < do
            sl i strlist_get
            let la ln in
                # (the section: from the divider after its title to the next)
                la ln "# ---" starts_with?
                let div in
                    state 2 == div and if sl strlist_len i! end
                    state 1 == div and if 2 state! end
                    state 0 == la ln "#  Scripting: the words a script calls" starts_with? and if 1 state! end
                    state 2 == div not and if
                        la ln "word " starts_with? hdr 0 >= and if
                            sb la 5 + ln 5 - first-word sl hdr strlist_get desc strbuf_str api-entry drop
                            -1 hdr!
                        end
                        la ln "# " starts_with? if
                            desc strbuf_len if desc 32 strbuf_append_char drop end
                            desc la 2 + ln 2 - strbuf_append drop
                        end
                        la ln "[*" starts_with? if i hdr! end
                        ln 0 == if -1 hdr! desc strbuf_reset drop end
                    end
                end
            end
            1 i+!
        end
        sl strlist_free desc strbuf_free
        sb
    end
end

# A script word's lines: its name and effect, then its comment, indented.
[*, sb:ptr, name:ptr, name_len:int, effect:ptr, effect_len:int, comment:ptr | comment_len:int] -> [* | sb:ptr]
word api-entry
    let sb na nn ea en da dn in
        sb "@" na nn help-anchor
        na nn ea en help-row
        dn if 6 sb-spaces da dn 6 help-wrap end
        drop
        sb
    end
end

# ---------------------------------------------------------------------------
#  Help: looking up, showing, closing
# ---------------------------------------------------------------------------

# The line of the topic's text the key is on (help-anchor's), -1 for none.
[*, topic:ptr, key:ptr | key_len:int] -> [* | line:any]
word help-anchor-in
    let r a n in
        r 0 == if -1 ret end
        16 smap_new g_help_anchors!
        r help-text str_free
        g_help_anchors @ a n smap_find not if drop -1 end
        g_help_anchors @ smap_free 0 g_help_anchors!
    end
end

# The topic and the key's line in it; 0 0 when it has no such line.
[*, topic:ptr, key:ptr | key_len:int] -> [*, topic:ptr | line:any]
word help-try
    let r a n in
        r a n help-anchor-in
        dup 0 < if drop 0 0 ret end
        r swap
    end
end

# The listing with the line of the keymap's key (keys-enc's): normal
# mode's, else the motions', else visual mode's; 0 0 for none.
[*, key:ptr | key_len:int] -> [*, topic:any | line:any]
word help-try-enc
    "k" 2swap str_cat
    let ka kn in
        "normal" help-topic ka kn help-try over if ka kn str_free ret end 2drop
        "motions" help-topic ka kn help-try over if ka kn str_free ret end 2drop
        "visual" help-topic ka kn help-try
        ka kn str_free
    end
end

# The listing with the line of the keys (help-try-enc); 0 0 for none.
[*, notation:ptr | notation_len:int] -> [*, topic:any | line:any]
word help-try-keys
    key-enc-of
    let ea en in ea en help-try-enc ea en str_free end
end

# For keys whose last two are the same (dd, gUU: an operator on lines): the
# listing with the line of the keys without the last one; 0 0 for none.
[*, notation:ptr | notation_len:int] -> [*, topic:any | line:any]
word help-try-twice
    parse-keys
    let ks in
        ks da_len 2 < if ks da_free 0 0 ret end
        ks ks da_len 1 - da_get ks ks da_len 2 - da_get != if ks da_free 0 0 ret end
        ks 0 ks da_len 1 - da_slice
        let pk in
            pk keys-enc
            let ea en in ea en help-try-enc ea en str_free end
            pk da_free
        end
        ks da_free
    end
end

# The topic and the line of the name after the prefix (: a command, @ a
# script's word); 0 0 for none.
[*, topic_name:ptr, topic_name_len:int, prefix:ptr, prefix_len:int, name:ptr | name_len:int] -> [*, topic:any | line:any]
word help-try-name
    let ta tn pa pn a n in
        pa pn a n str_cat
        let ka kn in
            ta tn help-topic ka kn help-try
            ka kn str_free
        end
    end
end

# What :help NAME shows, and the line to show: a topic (none: the index),
# a key of normal mode, a motion, a key of visual mode, :NAME a command, a
# script's word, the start of a topic's name, an operator twice (dd: d's
# line); 0 0 for none.
[*, name:ptr | name_len:int] -> [*, topic:any | line:any]
word help-find
    let a n in
        n 0 == if "index" help-topic 0 ret end
        a n help-topic dup if 0 ret end drop
        a u8@ 58 == if "commands" help-topic a n help-try ret end
        a n help-try-keys over if ret end 2drop
        "commands" ":" a n help-try-name over if ret end 2drop
        "api" "@" a n help-try-name over if ret end 2drop
        a n help-topic-prefix dup if 0 ret end drop
        a n help-try-twice over if ret end 2drop
        # (a key as people write it: ctrl-w, ^W)
        search_new let ix in
            ix a n search_key dup if help-try-keys else 2drop 0 0 end
            ix search_free
        end
    end
end

# The help's window made the current one: the one showing the help, else
# the current window (what it shows kept, for help-close).
[*] -> [*]
word help-take-window
    cbuf help? if ret end
    g_help_win @ dup g_wins @ swap da_find 0 >= if
        dup Win.buf@ help? if g_win! ret end
    end
    drop
    g_win @ g_help_win!
    g_help_prev cbuf ! g_help_pos cpos !
    g_help_top g_win @ Win.top@ ! g_help_left g_win @ Win.left@ ! g_help_want g_win @ Win.want@ !
    help-hist-clear
    g_win @ g_help @ win-show
end

# The topic in the help's window, its line at the window's top with the
# cursor on it.
[*, topic:ptr | line:int] -> [*]
word help-show
    let r l in
        r help-text
        let ta tn in ta tn tb_from ta tn str_free end
        let tb in
            g_help @ 0 == if tb buf-new g_help! else g_help @ tb buf-retext end
            g_help @ Buf.tb@ tb_mark_saved
        end
        g_help @ Buf.name@ if g_help @ Buf.name@ g_help @ Buf.namen@ str_free end
        "[help] " r @ r 8 + @ str_cat g_help @ swap Buf.namen! g_help @ swap Buf.name!
        g_help_topic r !
        help-take-window
        l nlines 1 - min 0 max
        dup lstart cpos! g_win @ swap Win.top! g_win @ 0 Win.left!
        clamp-normal set-want
    end
end

# :help NAME (help-find's), or the search of all of the help for the words
# when it is no name; the topic shown before is kept for Ctrl-O.
[*, name:ptr | name_len:int] -> [*]
word help-open
    let a n in
        a n help-find
        let r l in
            r 0 == if a n hf-open ret end
            cbuf help? if g_help_hist g_help_topic @ push g_help_hist cpos push end
            r l help-show
        end
    end
end

# The jump list's places in the help taken out of it.
[*] -> [*]
word help-forget-jumps
    jump-count
    while dup 0 > do
        1 -
        dup 2 * g_jumps @ swap da_get help? if
            let i in
                g_jumps @ i 2 * da_remove drop
                i 2 * da_remove
                let arr m in
                    g_jumps arr !
                    g_help @ Buf.tb@ m tb_mark_free
                end
                i
            end
        end
    end
    drop
    jump-count g_jidx!
end

# q in the help: the window shows what it showed before, its cursor and its
# view as they were (else the first buffer).
[*] -> [*]
word help-close
    help-forget-jumps
    g_hf_at @ 0 >= if g_msg @ strbuf_reset drop -1 g_hf_at! end
    g_win @ g_help_win @ == g_help_prev @ and if
        g_win @ g_help_prev @ win-show
        g_help_pos @ tlen min cpos! clamp-normal
        g_win @ g_help_top @ Win.top! g_win @ g_help_left @ Win.left! g_win @ g_help_want @ Win.want!
        0 g_help_win! 0 g_help_prev!
        ret
    end
    g_win @ g_bufs @ 0 da_get win-show
end

# Whether the byte goes on a link's name: a letter, a digit, - or _.
[* | byte:int] -> [* | bool]
word link-byte?
    let c in
        c is? [97..122 | 65..90 | 48..57 | 45 | 95]
    end
end

# The length of the link (|NAME|) that starts at i, 0 for none.
[*, addr:ptr, len:int | i:int] -> [* | n:int]
word link-at
    let a n i in
        i n < and-if a i + u8@ 124 == end not if 0 ret end
        i 1 +
        while dup n < and-if a over + u8@ link-byte? end do 1 + end
        let e in
            e n < e i 1 + > and and-if a e + u8@ 124 == end
            if e i - 1 + else 0 end
        end
    end
end

# The name of the link at the cursor, else of its line's first (a new
# string, "" for none).
[*] -> [*, addr:ptr | len:int]
word help-link-here
    cline ltext cpos cline lstart - -1 -1 0
    let a n col first here i in
        while i n < do
            a n i link-at
            let k in
                k if
                    first 0 < if i first! end
                    col i >= col i k + < and if i here! end
                    k i+!
                else
                    1 i+!
                end
            end
        end
        here 0 < if first here! end
        here 0 < if a n str_free "" str_copy ret end
        a here + 1 + a n here link-at 2 - str_copy
        a n str_free
    end
end

# Enter in the help: the topic of the link at the cursor (or of its line's
# first).
[*] -> [*]
word help-follow
    help-link-here
    let a n in
        n 0 == if "no link here (Tab goes to the next one)" say a n str_free ret end
        a n help-open
        a n str_free
    end
end

# Tab (1) and Shift-Tab (-1) in the help: the cursor to the next link, or
# to the one before (round the text's end).
[* | dir:int] -> [*]
word help-next-link
    ctb tb_text cpos -1
    let dir a n p found in
        n for j in
            j found 0 < if
                1 + dir * p + n + n %
                dup a n rot link-at if found! else drop end
            else
                drop
            end
        end
        a n str_free
        found 0 < if "no links here" say ret end
        found 1 + cpos! set-want
    end
end

# Ctrl-O in the help: the topic shown before, the cursor where it was, or the
# search's list.
[*] -> [*]
word help-back
    g_help_hist @ da_len 2 < if "no topic to go back to" say ret end
    g_help_hist @ da_pop swap da_pop
    let pos arr r in
        g_help_hist arr !
        r HF_LIST == if pos hf-back ret end
        -1 g_hf_at!
        r 0 help-show
        pos tlen min cpos! clamp-normal set-want
    end
end

# A key in the help, in normal mode with nothing half typed: q (unless a
# macro is being recorded) and Esc close it, Enter follows a link, Tab and
# Shift-Tab go to the links, Ctrl-O back, / ? n N search (1 when it was one
# of those).
[* | key:int] -> [* | done:int]
word help-key
    let k in
        k 113 == g_macro @ not and k TUI_KEY_ESC == or if help-close 1 ret end
        k TUI_KEY_ENTER == if help-follow 1 ret end
        k TUI_KEY_TAB == if 1 help-next-link 1 ret end
        k TUI_KEY_BACKTAB == if -1 help-next-link 1 ret end
        k 15 == if help-back 1 ret end
        k hf-help-key
    end
end

# After a key: the help is not edited (insert mode left, its changes
# undone).
[*] -> [*]
word help-guard
    g_help @ 0 == if ret end
    cbuf help? not if ret end
    g_mode @ M_INSERT == ctb tb_modified? or not if ret end
    g_mode @ M_INSERT == if TUI_KEY_ESC handle end
    while ctb tb_modified? and-if ctb tb_undo end do end
    cpos tlen min cpos! clamp-normal set-want
    "the help is not for editing (q closes it)" say-err
end

# Whether a line of the help is a heading: from its first column, capitals
# and no small letters.
[*, addr:ptr | len:int] -> [* | bool]
word help-heading?
    0 0
    let a n caps i in
        n 0 == if 0 ret end
        a u8@ 32 == if 0 ret end
        while i n < do
            a i + u8@
            dup is? [97..122] if drop 0 ret end
            is? [65..90] if 1 caps! end
            1 i+!
        end
        caps
    end
end

# Classes a line of the help's bytes into g_hl, as hl-line does an L2
# line's: a heading, a listing's keys or command, the links.
[*, addr:ptr | len:int] -> [*]
word help-hl
    let a n in
        g_hl @ strbuf_reset n 0 strbuf_pad_to drop
        a n help-heading? if 0 n HL_NAME hl-set ret end
        n 2 > and-if a u8@ 32 == a 1 + u8@ 32 == and a 2 + u8@ 32 != and end if
            a 2 + n 2 - "  " index_of
            dup 0 < if drop n 2 - end
            2 swap 2 + HL_KEYWORD hl-set
        end
        0
        let i in
            while i n < do
                a n i link-at
                let k in
                    k if i i k + HL_EFFECT hl-set k i+! else 1 i+! end
                end
            end
        end
    end
end
