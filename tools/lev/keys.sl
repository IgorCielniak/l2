# tools/lev/keys - the keys of normal and visual mode, and where a key goes (a part of
# tools/lev/main.sl).

# ---------------------------------------------------------------------------
#  The keys of normal and visual mode
# ---------------------------------------------------------------------------

# The default keymaps.
[*] -> [*]
word define-keys
    # motions
    KM_MOTION "h" q( m-left mfail? ) key-map
    KM_MOTION "<Left>" q( m-left mfail? ) key-map
    KM_MOTION "<BS>" q( m-left ) key-map
    KM_MOTION "l" q( m-right mfail? ) key-map
    KM_MOTION "<Right>" q( m-right mfail? ) key-map
    KM_MOTION "<Space>" q( m-right ) key-map
    KM_MOTION "j" q( m-down mfail? ) key-map
    KM_MOTION "<Down>" q( m-down mfail? ) key-map
    KM_MOTION "<C-n>" q( m-down ) key-map
    KM_MOTION "k" q( m-up mfail? ) key-map
    KM_MOTION "<Up>" q( m-up mfail? ) key-map
    KM_MOTION "<C-p>" q( m-up ) key-map
    KM_MOTION "<CR>" q( m-down g_mkind MK_LINE ! dup 0 >= if line-of first-nonblank end 0 g_keepwant! ) key-map
    KM_MOTION "+" q( m-down dup 0 >= if line-of first-nonblank end 0 g_keepwant! ) key-map
    KM_MOTION "-" q( m-up dup 0 >= if line-of first-nonblank end 0 g_keepwant! ) key-map
    KM_MOTION "0" q( m-bol ) key-map
    KM_MOTION "<Home>" q( m-bol ) key-map
    KM_MOTION "^" q( m-first ) key-map
    KM_MOTION "$" q( m-eol ) key-map
    KM_MOTION "<End>" q( m-eol ) key-map
    KM_MOTION "gg" q( 1 g_jump! m-top ) key-map
    KM_MOTION "G" q( 1 g_jump! m-line ) key-map
    KM_MOTION "w" q( m-w mfail? ) key-map
    KM_MOTION "W" q( 1 g_big! m-w mfail? ) key-map
    KM_MOTION "e" q( 1 m-words mfail? ) key-map
    KM_MOTION "E" q( 1 g_big! 1 m-words mfail? ) key-map
    KM_MOTION "b" q( 2 m-words mfail? ) key-map
    KM_MOTION "ge" q( m-word-end-back mfail? ) key-map
    KM_MOTION "gE" q( 1 g_big! m-word-end-back mfail? ) key-map
    KM_MOTION "B" q( 1 g_big! 2 m-words mfail? ) key-map
    KM_MOTION "<S-Right>" q( m-w mfail? ) key-map
    KM_MOTION "<C-Right>" q( 1 g_big! m-w mfail? ) key-map
    KM_MOTION "<S-Left>" q( 2 m-words mfail? ) key-map
    KM_MOTION "<C-Left>" q( 1 g_big! 2 m-words mfail? ) key-map
    KM_MOTION "f" q( 0 m-fchar ) key-map
    KM_MOTION "F" q( 1 m-fchar ) key-map
    KM_MOTION "t" q( 2 m-fchar ) key-map
    KM_MOTION "T" q( 3 m-fchar ) key-map
    KM_MOTION ";" q( 0 m-repeat-f ) key-map
    KM_MOTION "," q( 1 m-repeat-f ) key-map
    KM_MOTION "%" q( 1 g_jump! g_count @ if m-percent else m-match end ) key-map
    KM_MOTION "}" q( 1 g_jump! 1 m-para ) key-map
    KM_MOTION "{" q( 1 g_jump! -1 m-para ) key-map
    KM_MOTION "H" q( 1 g_jump! 0 m-screen ) key-map
    KM_MOTION "M" q( 1 g_jump! 1 m-screen ) key-map
    KM_MOTION "L" q( 1 g_jump! 2 m-screen ) key-map
    KM_MOTION "n" q( 1 g_jump! 0 m-search-next ) key-map
    KM_MOTION "N" q( 1 g_jump! 1 m-search-next ) key-map
    KM_MOTION "/" q( 1 g_jump! 1 m-search ) key-map
    KM_MOTION "?" q( 1 g_jump! -1 m-search ) key-map
    KM_MOTION "*" q( 1 g_jump! 1 m-star ) key-map
    KM_MOTION "#" q( 1 g_jump! -1 m-star ) key-map
    KM_MOTION "'" q( 1 g_jump! 39 m-mark ) key-map
    # text objects
    KM_MOTION "iw" q( 0 tobj-word ) key-map
    KM_MOTION "aw" q( 1 tobj-word ) key-map
    KM_MOTION "iW" q( 1 g_big! 0 tobj-word ) key-map
    KM_MOTION "aW" q( 1 g_big! 1 tobj-word ) key-map
    KM_MOTION "i(" q( 40 41 0 tobj-pair ) key-map
    KM_MOTION "i)" q( 40 41 0 tobj-pair ) key-map
    KM_MOTION "ib" q( 40 41 0 tobj-pair ) key-map
    KM_MOTION "a(" q( 40 41 1 tobj-pair ) key-map
    KM_MOTION "a)" q( 40 41 1 tobj-pair ) key-map
    KM_MOTION "ab" q( 40 41 1 tobj-pair ) key-map
    KM_MOTION "i[" q( 91 93 0 tobj-pair ) key-map
    KM_MOTION "i]" q( 91 93 0 tobj-pair ) key-map
    KM_MOTION "a[" q( 91 93 1 tobj-pair ) key-map
    KM_MOTION "a]" q( 91 93 1 tobj-pair ) key-map
    KM_MOTION "i{" q( 123 125 0 tobj-pair ) key-map
    KM_MOTION "i}" q( 123 125 0 tobj-pair ) key-map
    KM_MOTION "iB" q( 123 125 0 tobj-pair ) key-map
    KM_MOTION "a{" q( 123 125 1 tobj-pair ) key-map
    KM_MOTION "a}" q( 123 125 1 tobj-pair ) key-map
    KM_MOTION "aB" q( 123 125 1 tobj-pair ) key-map
    KM_MOTION "i<lt>" q( 60 62 0 tobj-pair ) key-map
    KM_MOTION "i>" q( 60 62 0 tobj-pair ) key-map
    KM_MOTION "a<lt>" q( 60 62 1 tobj-pair ) key-map
    KM_MOTION "a>" q( 60 62 1 tobj-pair ) key-map
    KM_MOTION "i\"" q( 34 0 tobj-quote ) key-map
    KM_MOTION "a\"" q( 34 1 tobj-quote ) key-map
    KM_MOTION "i'" q( 39 0 tobj-quote ) key-map
    KM_MOTION "a'" q( 39 1 tobj-quote ) key-map
    KM_MOTION "i`" q( 96 0 tobj-quote ) key-map
    KM_MOTION "a`" q( 96 1 tobj-quote ) key-map
    KM_MOTION "ip" q( 0 tobj-para ) key-map
    KM_MOTION "ap" q( 1 tobj-para ) key-map
    KM_MOTION "`" q( 1 g_jump! 96 m-mark ) key-map
    # commands
    KM_NORMAL "K" &c-hover quot key-map
    KM_NORMAL "gd" &c-definition quot key-map
    KM_NORMAL "g." &c-fix quot key-map
    KM_VISUAL "g." &c-fix quot key-map
    KM_NORMAL "g[" &effect-write quot key-map
    KM_NORMAL "gD" &c-declaration quot key-map
    KM_NORMAL "gv" &c-gv quot key-map
    KM_NORMAL "gr" &c-references quot key-map
    KM_NORMAL "gt" q( g_count @ if g_count @ 1 - else g_tab @ 1 + end tab-go 0 g_count! ) key-map
    KM_NORMAL "gT" q( g_tab @ count1 - tab-go 0 g_count! ) key-map
    KM_NORMAL "<C-p>" q( mc? if c-mc-back else c-pick-files end ) key-map
    KM_NORMAL "<C-^>" &c-alternate quot key-map
    KM_NORMAL "<C-n>" &c-mc-next quot key-map
    KM_NORMAL "<C-x>" q( mc? if c-mc-skip end ) key-map
    KM_NORMAL "<C-Down>" q( 1 c-mc-line ) key-map
    KM_NORMAL "<C-Up>" q( -1 c-mc-line ) key-map
    KM_VISUAL "<C-n>" &c-mc-next quot key-map
    KM_VISUAL "<C-x>" q( mc? if c-mc-skip end ) key-map
    KM_VISUAL "<C-p>" q( mc? if c-mc-back else q( m-up ) run-motion end ) key-map
    KM_NORMAL "g-" q( -1 c-undo-step ) key-map
    KM_NORMAL "g+" q( 1 c-undo-step ) key-map
    KM_NORMAL "<C-o>" &c-jump-back quot key-map
    KM_NORMAL "<Tab>" &c-jump-forward quot key-map
    KM_NORMAL "]d" q( 1 c-next-diag ) key-map
    KM_MOTION "]c" q( 1 git-hunk ) key-map
    KM_MOTION "[c" q( -1 git-hunk ) key-map
    KM_NORMAL "[d" q( -1 c-next-diag ) key-map
    KM_NORMAL "i" q( 0 c-insert ) key-map
    KM_NORMAL "<Insert>" q( 0 c-insert ) key-map
    KM_NORMAL "a" q( 1 c-insert ) key-map
    KM_NORMAL "I" q( 2 c-insert ) key-map
    KM_NORMAL "A" q( 3 c-insert ) key-map
    KM_NORMAL "o" q( 1 c-open ) key-map
    KM_NORMAL "O" q( 0 c-open ) key-map
    KM_NORMAL "d" q( 100 start-op ) key-map
    KM_NORMAL "c" q( 99 start-op ) key-map
    KM_NORMAL "y" q( 121 start-op ) key-map
    KM_NORMAL ">" q( 62 start-op ) key-map
    KM_NORMAL "<lt>" q( 60 start-op ) key-map
    KM_NORMAL "g~" q( 126 start-op ) key-map
    KM_NORMAL "gU" q( 85 start-op ) key-map
    KM_NORMAL "gu" q( 117 start-op ) key-map
    KM_NORMAL "x" q( 100 q( m-right ) c-op-motion ) key-map
    KM_NORMAL "<Del>" q( 100 q( m-right ) c-op-motion ) key-map
    KM_NORMAL "X" q( 100 q( m-left ) c-op-motion ) key-map
    KM_NORMAL "D" q( 100 q( m-eol ) c-op-motion ) key-map
    KM_NORMAL "C" q( 99 q( m-eol ) c-op-motion ) key-map
    KM_NORMAL "s" q( 99 q( m-right ) c-op-motion ) key-map
    KM_NORMAL "S" q( 99 start-op op-lines ) key-map
    KM_NORMAL "Y" q( 121 start-op op-lines ) key-map
    KM_NORMAL "p" q( 1 c-paste ) key-map
    KM_NORMAL "P" q( 0 c-paste ) key-map
    KM_NORMAL "u" q( 0 c-undo ) key-map
    KM_NORMAL "<C-r>" q( 1 c-undo ) key-map
    KM_NORMAL "J" q( c-join ) key-map
    KM_NORMAL "&" q( sub-init -1 g_ra! "" 0 sub-again ) key-map
    KM_NORMAL "g&" q( sub-init 0 g_ra! g_rb nlines 1 - ! "s" large-refused? if ret end "&" 1 sub-again ) key-map
    KM_NORMAL "r" q( g_charq &c-replace-char ! ) key-map
    KM_NORMAL "~" q( c-tilde ) key-map
    KM_NORMAL "." q( c-dot ) key-map
    KM_NORMAL "v" q( M_VISUAL c-visual ) key-map
    KM_NORMAL "V" q( M_VLINE c-visual ) key-map
    KM_NORMAL "<C-v>" q( M_VBLOCK c-visual ) key-map
    KM_NORMAL ":" q( c-cmdline ) key-map
    KM_NORMAL "m" q( g_charq &mark-set-char ! ) key-map
    KM_NORMAL "q" q( c-q ) key-map
    KM_NORMAL "@" q( g_charq &play-char ! ) key-map
    KM_NORMAL "\"" q( g_charq &reg-char ! ) key-map
    KM_VISUAL "\"" q( g_charq &reg-char ! ) key-map
    KM_NORMAL "<C-d>" q( 0 c-scroll ) key-map
    KM_NORMAL "<C-e>" q( 1 c-scroll-lines ) key-map
    KM_NORMAL "<C-y>" q( 0 c-scroll-lines ) key-map
    KM_NORMAL "gi" q( cbuf Buf.lastins@ dup 0 < if drop "no insert yet" say-err ret end tlen min enter-insert ) key-map
    KM_NORMAL "<C-u>" q( 1 c-scroll ) key-map
    KM_NORMAL "<C-f>" q( 2 c-scroll ) key-map
    KM_NORMAL "<PageDown>" q( 2 c-scroll ) key-map
    KM_NORMAL "<S-Down>" q( 2 c-scroll ) key-map
    KM_NORMAL "<S-Up>" q( 3 c-scroll ) key-map
    KM_NORMAL "<C-b>" q( 3 c-scroll ) key-map
    KM_NORMAL "<PageUp>" q( 3 c-scroll ) key-map
    KM_NORMAL "zf" q( 122 start-op ) key-map
    KM_NORMAL "zF" q( cline dup count1 + 1 - fold-create 0 g_count! ) key-map
    KM_NORMAL "zo" q( 0 c-fold ) key-map
    KM_NORMAL "zc" q( 1 c-fold ) key-map
    KM_NORMAL "za" q( 2 c-fold ) key-map
    KM_NORMAL "zd" q( 3 c-fold ) key-map
    KM_NORMAL "zO" q( 4 c-fold ) key-map
    KM_NORMAL "zC" q( 5 c-fold ) key-map
    KM_NORMAL "zA" q( 6 c-fold ) key-map
    KM_NORMAL "zE" q( cbuf folds-clear ) key-map
    KM_NORMAL "zR" q( 0 folds-all ) key-map
    KM_NORMAL "zM" q( 1 folds-all ) key-map
    KM_MOTION "zj" q( 1 fold-jump ) key-map
    KM_MOTION "zk" q( -1 fold-jump ) key-map
    KM_VISUAL "zf" q( 122 v-op ) key-map
    KM_NORMAL "zz" q( 0 c-z ) key-map
    KM_NORMAL "zt" q( 1 c-z ) key-map
    KM_NORMAL "zb" q( 2 c-z ) key-map
    KM_NORMAL "ZZ" q( "x" ex-run ) key-map
    KM_NORMAL "ZQ" q( "q!" ex-run ) key-map
    KM_NORMAL "<C-w>" q( 1 g_ctrlw! ) key-map
    KM_NORMAL "<C-g>" &file-info quot key-map
    KM_NORMAL "<C-l>" q( g_headless @ not if g_scr @ tui_invalidate end ) key-map
    KM_NORMAL "<F1>" q( "" help-open ) key-map
    dbg-keys lv-keys lx-keys rp-keys le-keys cm-keys
    # visual mode
    KM_VISUAL "<Esc>" q( visual-end clamp-normal ) key-map
    KM_VISUAL "v" q( M_VISUAL c-visual ) key-map
    KM_VISUAL "V" q( M_VLINE c-visual ) key-map
    KM_VISUAL "o" q( v-other ) key-map
    KM_VISUAL "O" q( blk-other-col ) key-map
    KM_VISUAL "<C-v>" q( M_VBLOCK c-visual ) key-map
    KM_VISUAL "I" q( 0 v-insert ) key-map
    KM_VISUAL "A" q( 1 v-insert ) key-map
    KM_VISUAL "r" q( g_charq &v-replace-char ! ) key-map
    KM_VISUAL "d" q( 100 v-op ) key-map
    KM_VISUAL "x" q( 100 v-op ) key-map
    KM_VISUAL "<Del>" q( 100 v-op ) key-map
    KM_VISUAL "y" q( 121 v-op ) key-map
    KM_VISUAL "c" q( 99 v-op ) key-map
    KM_VISUAL "s" q( 99 v-op ) key-map
    KM_VISUAL ">" q( 62 v-op ) key-map
    KM_VISUAL "<lt>" q( 60 v-op ) key-map
    KM_VISUAL "~" q( 126 v-op ) key-map
    KM_VISUAL "U" q( 85 v-op ) key-map
    KM_VISUAL "u" q( 117 v-op ) key-map
    KM_VISUAL "J" q( g_vanchor @ tb_mark_pos line-of cline
        let a b in visual-end a b min lstart cpos! a b - abs 1 + g_count! c-join end ) key-map
    KM_VISUAL "p" q( v-paste ) key-map
    KM_VISUAL ":" q( visual-end c-cmdline g_cmd @ "'<,'>" tui_input_set ) key-map
    KM_VISUAL "<F1>" q( visual-end clamp-normal "" help-open ) key-map
end

# What keys of the keymap do (their notations, a space between: "w W"),
# for the help's listing of the keymap.
[*, keymap:int, keys:ptr, keys_len:int, text:ptr | text_len:int] -> [*]
word doc-key
    40 halloc
    let km ka kn ta tn r in
        r km ! r 8 + ka ! r 16 + kn ! r 24 + ta ! r 32 + tn !
        g_keydocs r push
    end
end

# A heading in the help's listing of the keymap.
[*, keymap:int, title:ptr | title_len:int] -> [*]
word doc-key-head let km ta tn in km "" ta tn doc-key end end

# What the keys of define-keys do (the help lists each key the keymaps
# have with what is said of it here; {c} is the character typed next).
[*] -> [*]
word define-key-docs
    16 da_new g_keydocs!
    # motions
    KM_MOTION "LEFT, RIGHT, UP, DOWN" doc-key-head
    KM_MOTION "h <Left> <BS>" "left" doc-key
    KM_MOTION "l <Right> <Space>" "right" doc-key
    KM_MOTION "j <Down> <C-n>" "down (the column kept)" doc-key
    KM_MOTION "k <Up> <C-p>" "up" doc-key
    KM_MOTION "<CR> +" "the next line's first non-blank" doc-key
    KM_MOTION "-" "the line above's first non-blank" doc-key
    KM_MOTION "IN THE LINE" doc-key-head
    KM_MOTION "0 <Home>" "the line's start" doc-key
    KM_MOTION "^" "its first non-blank" doc-key
    KM_MOTION "$ <End>" "its end (a count: count - 1 lines down)" doc-key
    KM_MOTION "f F" "f{c}, F{c}: the next c on the line, the one before" doc-key
    KM_MOTION "t T" "t{c}, T{c}: just before the next c, just after the one before" doc-key
    KM_MOTION "; ," "the last f F t T again, the other way" doc-key
    KM_MOTION "WORDS" doc-key-head
    KM_MOTION "w W <S-Right> <C-Right>" "the next word's start (W, <C-Right>: words between spaces)" doc-key
    KM_MOTION "e E" "the word's end" doc-key
    KM_MOTION "b B <S-Left> <C-Left>" "the word's start, back (B, <C-Left>: words between spaces)" doc-key
    KM_MOTION "ge gE" "back to the end of the word before (gE: of words between spaces)" doc-key
    KM_MOTION "IN THE TEXT" doc-key-head
    KM_MOTION "gg" "go to the first line (with a count to that line: 50gg; :50 too)" doc-key
    KM_MOTION "G" "go to the last line (with a count to that line: 50G)" doc-key
    KM_MOTION "{ }" "back, forward to an empty line (paragraphs)" doc-key
    KM_MOTION "]c [c" "the start of the next change since git's index, of the one before" doc-key
    KM_MOTION "zj zk" "the start of the next fold below, the end of the one above" doc-key
    KM_MOTION "%" "the bracket matching the one at the cursor, or after it on the line; {N}%: the line that is N% down the file" doc-key
    KM_MOTION "H M L" "the window's top, middle, bottom line" doc-key
    KM_MOTION "SEARCHING" doc-key-head
    KM_MOTION "/ ?" "/{pat}<CR>, ?{pat}<CR>: the pattern searched forward, back (an empty one: the last again); patterns are vim's: . * [] ^ $, \\( \\) \\| \\+ \\= \\{n,m} \\{-} (the fewest), \\< \\> (a word's edges), \\s \\d \\w \\a \\u \\l \\x, \\n (across lines), \\v (very magic: ( ) | + without \\), \\V (all as typed), \\c \\C (the case ignored, not)" doc-key
    KM_MOTION "n N" "the last search again, the other way" doc-key
    KM_MOTION "* #" "the word at the cursor (or the next one on its line) searched forward, back" doc-key
    KM_MOTION "MARKS" doc-key-head
    KM_MOTION "'" "'{a-z}: the mark's line, its first non-blank (m{a-z} sets a mark)" doc-key
    KM_MOTION "`" "`{a-z}: the mark ('' and ``: where the cursor was before the last jump; '< '>: the last selection's ends)" doc-key
    KM_MOTION "TEXT OBJECTS (AFTER AN OPERATOR, OR IN VISUAL MODE)" doc-key-head
    KM_MOTION "iw aw" "the word (a run of spaces is one too); aw with the spaces after it, else before" doc-key
    KM_MOTION "iW aW" "the same for words between spaces" doc-key
    KM_MOTION "i( a( i) a) ib ab" "inside the ( ) around the cursor, or the next on the line; a: with them" doc-key
    KM_MOTION "i[ a[ i] a]" "inside the [ ], with them" doc-key
    KM_MOTION "i{ a{ i} a} iB aB" "inside the { }, with them (inside a block on lines of its own: its lines)" doc-key
    KM_MOTION "i<lt> a<lt> i> a>" "inside the < >, with them" doc-key
    KM_MOTION "i\" a\" i' a' i` a`" "inside the quotes around the cursor on its line, with them" doc-key
    KM_MOTION "ip ap" "the paragraph's lines; ap with the blank lines after it" doc-key
    KM_MOTION "gc" "after an operator: the comment lines around the cursor (dgc deletes them)" doc-key
    # normal mode
    KM_NORMAL "INSERTING" doc-key-head
    KM_NORMAL "i <Insert>" "insert before the cursor (with a count, what is typed goes in count times: 3ix<Esc>; a I A o O too)" doc-key
    KM_NORMAL "a" "insert after it" doc-key
    KM_NORMAL "gi" "insert where insert mode last ended in the buffer" doc-key
    KM_NORMAL "I" "insert at the line's first non-blank" doc-key
    KM_NORMAL "A" "insert at the line's end" doc-key
    KM_NORMAL "o" "a new line below, indented as this one, to type on" doc-key
    KM_NORMAL "O" "the same above" doc-key
    KM_NORMAL "OPERATORS: THEN A MOTION OR A TEXT OBJECT, OR AGAIN FOR LINES" doc-key-head
    KM_NORMAL "d" "delete (into the register)" doc-key
    KM_NORMAL "c" "change: delete, then insert" doc-key
    KM_NORMAL "y" "yank: copy into the register" doc-key
    KM_NORMAL "> <lt>" "indent, unindent the lines by sw columns" doc-key
    KM_NORMAL "g~" "swap the case" doc-key
    KM_NORMAL "gU gu" "upper case, lower case" doc-key
    KM_NORMAL "gc" "comment the lines out, or back when all of them are comments (gcc: the line, gcip: the paragraph, gcgc: the comment around the cursor); the sign is the file type's (:set cms=//)" doc-key
    KM_NORMAL "EDITING" doc-key-head
    KM_NORMAL "x <Del>" "delete the character at the cursor (dl)" doc-key
    KM_NORMAL "X" "delete the one before it (dh)" doc-key
    KM_NORMAL "D" "delete to the line's end (d$)" doc-key
    KM_NORMAL "C" "change to the line's end (c$)" doc-key
    KM_NORMAL "s" "change the character (cl)" doc-key
    KM_NORMAL "S" "change the line (cc)" doc-key
    KM_NORMAL "Y" "yank the line (yy)" doc-key
    KM_NORMAL "p P" "paste the register after, before the cursor (lines: below, above)" doc-key
    KM_NORMAL "J" "join count lines (two at least), a space between them" doc-key
    KM_NORMAL "&" "the last :s again on the line (without its flags)" doc-key
    KM_NORMAL "g&" "the last :s again on every line, with its flags and the last search's pattern" doc-key
    KM_NORMAL "r" "r{c}: count characters replaced by c" doc-key
    KM_NORMAL "~" "the case of count characters swapped" doc-key
    KM_NORMAL "." "the last change again (count times)" doc-key
    KM_NORMAL "u" "undo" doc-key
    KM_NORMAL "<C-r>" "redo (the undo tree keeps every branch)" doc-key
    KM_NORMAL "REGISTERS, MARKS, MACROS" doc-key-head
    KM_NORMAL "\"" "\"{c}: the register the next command uses: a-z (A-Z appends), \" the unnamed one, 0 the last yank, _ none, + or * the clipboard (see |registers|)" doc-key
    KM_VISUAL "\"" "\"{c}: the register the operator uses (as in normal mode)" doc-key
    KM_NORMAL "m" "m{a-z}: a mark at the cursor (' and ` go to it)" doc-key
    KM_NORMAL "q" "q{a-z}: the keys recorded into a macro, until q again" doc-key
    KM_NORMAL "@" "@{a-z}: the macro played (count times); @@ the last one again; @: the last : command again" doc-key
    KM_NORMAL "SCROLLING" doc-key-head
    KM_NORMAL "<C-d> <C-u>" "half a window down, up" doc-key
    KM_NORMAL "<C-e> <C-y>" "the text a line (count lines) up, down: the cursor stays on its line while it shows"  doc-key
    KM_NORMAL "<C-f> <PageDown> <S-Down>" "a window down" doc-key
    KM_NORMAL "<C-b> <PageUp> <S-Up>" "a window up" doc-key
    KM_NORMAL "zz zt zb" "the cursor's line in the middle, at the top, at the bottom" doc-key
    KM_NORMAL "zf" "zf{motion}: a fold over its lines, closed (shown as one line)" doc-key
    KM_NORMAL "zF" "a fold over count lines from the cursor's" doc-key
    KM_NORMAL "zo zc za" "the fold at the cursor opened, closed, one or the other" doc-key
    KM_NORMAL "zO zC zA" "every fold at the cursor opened, closed, one or the other" doc-key
    KM_NORMAL "zd zE" "the fold at the cursor deleted, every fold deleted" doc-key
    KM_NORMAL "zR zM" "every fold opened, closed" doc-key
    KM_NORMAL "<C-l>" "the screen drawn again" doc-key
    KM_NORMAL "THE JUMP LIST" doc-key-head
    KM_NORMAL "<C-o>" "back to where the last jump left" doc-key
    KM_NORMAL "<Tab>" "forward again (Ctrl-I)" doc-key
    KM_NORMAL "L2 FILES" doc-key-head
    KM_NORMAL "K" "the word at the cursor's effect, place and comment, in a box (with a language server: its hover)" doc-key
    KM_NORMAL "gd" "go to the word's definition (in its file; a server's several: the quickfix list)" doc-key
    KM_NORMAL "gD" "to the declaration, as the language server knows it (else as gd)" doc-key
    KM_NORMAL "<C-n>" "cursors: the word at the cursor selected, then each time another cursor on the next place with it (selected too); a command then runs at every cursor" doc-key
    KM_NORMAL "<C-x>" "with other cursors: the main one to the next place instead" doc-key
    KM_NORMAL "<C-Down> <C-Up>" "another cursor on the line below, above" doc-key
    KM_VISUAL "<C-n>" "another cursor on the next place with the selection's text (V or Ctrl-V: a cursor on each of its lines)" doc-key
    KM_VISUAL "<C-x>" "with other cursors: the main one to the next place instead" doc-key
    KM_VISUAL "<C-p>" "with other cursors: the main one let go (else the line above)" doc-key
    KM_NORMAL "<C-p>" "the files under the working directory in a picker: typing narrows it (the letters in order), Enter opens the one chosen (with other cursors: the main one let go)" doc-key
    KM_NORMAL "gt" "the next tab page (with a count: tab page count)" doc-key
    KM_NORMAL "gT" "the tab page before (count back)" doc-key
    KM_NORMAL "gr" "where the word is used, who calls it: the places that name it on the quickfix list (a language server's references; an L2 file: its tokens in the files the analysis read and the L2 buffers; else its whole-word matches in the buffers)" doc-key
    KM_NORMAL "g- g+" "to the change made before, after this one, on whichever branch of the undo tree" doc-key
    KM_NORMAL "]d [d" "the next diagnostic, the one before" doc-key
    KM_NORMAL "g." "the quick fix of the message on the line made (a missing import, the word meant, ...), a list when there are several; :fixall makes the certain ones of the file" doc-key
    KM_NORMAL "MODES, WINDOWS, FILES" doc-key-head
    KM_NORMAL "v V <C-v>" "visual mode: characters, lines, a block (|visual|)" doc-key
    KM_NORMAL "gv" "the last selection again" doc-key
    KM_NORMAL ":" "the command line (|commands|)" doc-key
    KM_NORMAL "<C-w>" "<C-w>{c}: the windows (|windows|)" doc-key
    KM_NORMAL "<C-g>" "the file's name, whether it changed, its lines" doc-key
    KM_NORMAL "<C-^>" "the buffer the window showed before (:e #)" doc-key
    KM_NORMAL "ZZ" "write when it changed, then close (:x)" doc-key
    KM_NORMAL "ZQ" "close without writing (:q!)" doc-key
    KM_NORMAL "<F1>" "this help" doc-key
    dbg-key-docs lv-key-docs lx-key-docs rp-key-docs le-key-docs
    # visual mode
    KM_VISUAL "THE SELECTION" doc-key-head
    KM_VISUAL "<Esc>" "back to normal mode" doc-key
    KM_VISUAL "v V <C-v>" "characters, lines, a block (columns of lines; the same one again: back to normal mode)" doc-key
    KM_VISUAL "o" "the cursor to the selection's other end" doc-key
    KM_VISUAL "O" "in a block: the cursor to the other end of its line of it" doc-key
    KM_VISUAL "$" "in a block: to each line's end" doc-key
    KM_VISUAL "OPERATORS ON IT" doc-key-head
    KM_VISUAL "d x <Del>" "delete it" doc-key
    KM_VISUAL "y" "yank it" doc-key
    KM_VISUAL "c s" "change it" doc-key
    KM_VISUAL "> <lt>" "indent, unindent its lines" doc-key
    KM_VISUAL "~ U u" "swap its case, upper case, lower case" doc-key
    KM_NORMAL "g[" "the effect of the word at the cursor written above it, as the compiler finds it (:effect)" doc-key
    KM_VISUAL "g." "the quick fix of the messages on its lines, a list when there are several" doc-key
    KM_VISUAL "gc" "comment its lines out, or back when all of them are comments" doc-key
    KM_VISUAL "J" "join its lines" doc-key
    KM_VISUAL "p" "replace it by the register (which gets the text replaced)" doc-key
    KM_VISUAL "r" "r{c}: each of its characters replaced by c" doc-key
    KM_VISUAL "zf" "a fold over its lines, closed" doc-key
    KM_VISUAL "I A" "insert on each of its lines: before the block, after it (at each line's end after $); for lines and characters at each line's first non-blank, its end" doc-key
    KM_VISUAL ":" "the command line, on the selection's lines ('<,'>)" doc-key
    KM_VISUAL "<F1>" "this help" doc-key
end

# ---------------------------------------------------------------------------
#  Keys: the dispatch
# ---------------------------------------------------------------------------

# A key in normal or visual mode.
[* | key:int] -> [*]
word normal-key
    let k in
        g_charq @ if
            g_charq @ 0 g_charq!
            # (a key that is no character: what was half typed forgotten)
            k 1114111 > k 32 < k 9 != and k 13 != and k 27 != and or if drop reset-op ret end
            # (a count was this command's; the motions, " and @ see to theirs)
            dup &c-replace-char == over &mark-set-char == or over &macro-char == or
            k rot call
            if 0 g_count! end
            ret
        end
        k 3 == if TUI_KEY_ESC k! end
        g_ctrlw @ if 0 g_ctrlw! k ctrlw-char g_ctrlw @ not if 0 g_count! end ret end
        k TUI_KEY_ESC == g_pend @ da_len 0 == and if
            g_op @ g_count @ or g_regsel @ 0 >= or if reset-op ret end
            g_mode @ M_NORMAL != if visual-end clamp-normal ret end
            g_umode @ if mode-leave end
            ret
        end
        # a count
        g_pend @ da_len 0 == if
            k is? [49..57] k 48 == g_count @ 0 > and or if
                g_count g_count @ 10 * k 48 - + 99999999 min !
                ret
            end
        end
        g_pend k push
        # the operator again: lines
        g_op @ if g_pend @ da_len 1 == k g_op @ dup CM_OP == if drop 99 end == and if g_pend @ da_clear drop op-lines ret end end
        # (the maps :nmap :vmap :omap made, first: their keys, or held for one)
        g_xskip @ 0 g_xskip! not g_noremap @ 0 == and if
            g_op @ if XM_O elif g_mode @ M_NORMAL == if XM_N else XM_V end g_pend @ xmap-find
            let r kind in
                kind 2 == if g_pend @ da_clear drop 0 g_xheld! r xmap-run ret end
                kind 1 == if 1 g_xheld! map-wait ret end
            end
        end
        g_pend @ keys-enc
        let ea en in
            g_op @ 0 == g_umode @ and g_mode @ M_NORMAL == and if
                g_umode @ ea en km-get
                if
                    ea en str_free g_pend @ da_clear drop qcall
                    g_charq @ 0 == g_ctrlw @ not and if 0 g_count! end
                    ret
                end
                drop
            end
            g_op @ 0 == if
                g_mode @ M_NORMAL == if KM_NORMAL else KM_VISUAL end ea en km-get
                if
                    ea en selection-too-big? if drop ea en str_free reset-op ret end
                    ea en str_free g_pend @ da_clear drop qcall
                    # (a command waiting for a character, or for the key after Ctrl-W, keeps the count for it)
                    g_charq @ 0 == g_ctrlw @ not and if 0 g_count! end
                    ret
                end
                drop
            end
            KM_MOTION ea en km-get
            if ea en str_free g_pend @ da_clear drop run-motion ret end
            drop
            g_op @ 0 == and-if g_mode @ M_NORMAL == if KM_NORMAL else KM_VISUAL end ea en km-prefix? end
            KM_MOTION ea en km-prefix? or
            g_op @ 0 == g_umode @ and g_mode @ M_NORMAL == and if g_umode @ ea en km-prefix? or end
            ea en str_free
            # (keys held for a map that they are not: typed again, the first without the maps)
            if 0 g_xheld! elif g_xheld @ g_pend @ da_len 1 > and if pend-retype else reset-op end
        end
    end
end

# Normal mode in a terminal's buffer: the keys that mean another thing
# there (1 when the key was one).
[* | key:int] -> [* | done:int]
word term-normal-key
    let k in
        k is? [105 | 97 | 73 | 65 | 111 | 79] if term-insert 1 ret end
        k TUI_KEY_ENTER == if c-goto-place 1 ret end
        0
    end
end

# A key, in the mode the editor is in (at every cursor, when there are
# more than one).
[* | key:int] -> [*]
word handle
    let k in
        g_mc_play @ mc? not or if k handle-one else k mc-handle end
        # (a jump that landed in a closed fold: the fold opened)
        g_jumped @ if 0 g_jumped! g_mode @ M_CMD != if cbuf cline folds-open-at end end
        # (the quickfix list, the help and a directory's listing: not to be
        # changed)
        cbuf read-only? if ro-keep end
    end
end

# Whether the buffer is the quickfix list's, a directory's listing, :asm's,
# the debugger's panel or :hex's (the help keeps itself as it is).
[* | buf:Buf] -> [* | bool]
word read-only? dup qf? over dir? or over asm? or over dbg-panel? or swap hex? or end

# A read-only buffer's changes undone, insert mode left.
[*] -> [*]
word ro-keep
    g_mode @ M_INSERT == if g_mode M_NORMAL ! "the buffer cannot be changed" say-err end
    ctb tb_modified? not if ret end
    100 for ctb tb_modified? if ctb tb_undo drop end end
    clamp-normal
    "the buffer cannot be changed" say-err
end

# The file's buffer in the window.
[*, path:ptr | path_len:int] -> [*]
word show-file buf-open dup cbuf != if g_win @ swap win-show else drop end end

# The directory's (or the file's) buffer in the window, a jump to come
# back to; the cursor on the line of NAME when the buffer lists it.
[*, addr:ptr | len:int] -> [*]
word dir-show
    jump-push
    show-file
end

# The cursor to the line that is the text, when there is one.
[*, addr:ptr | len:int] -> [*]
word dir-find-line
    let a n in
        nlines for l in
            l ltext 2dup a n streq -rot str_free
            if l lstart cpos! set-want ret end
        end
    end
end

# -: the directory above, the cursor on the one it came from.
[*] -> [*]
word dir-up
    cbuf Buf.dir@ cbuf Buf.dirn@ str_copy
    let a n in
        a n path_dir dir-show
        a n path_base "/" str_cat 2dup dir-find-line str_free
        a n str_free
    end
end

# Enter in a directory's listing: the file or directory on the line in
# the window (../ the one above).
[*] -> [*]
word dir-enter
    cline ltext dup
    let a on n in
        n 0 > and-if a n + 1 - u8@ 47 == end if -1 n+! end
        n 0 == if a on str_free ret end
        a n is? [".."] if a on str_free dir-up ret end
        cbuf Buf.dir@ cbuf Buf.dirn@ a n path_join
        2dup dir-show str_free
        a on str_free
    end
end

# A key in a directory's listing, in normal mode with nothing half typed:
# Enter opens the line's file or directory, - goes up, R reads it again
# (1 when it was one of those).
[* | key:int] -> [* | done:int]
word dir-key
    let k in
        k TUI_KEY_ENTER == if dir-enter 1 ret end
        k 45 == if dir-up 1 ret end
        k 82 == if
            cline
            cbuf dup Buf.dir@ over Buf.dirn@ str_copy 2dup >r >r dir-load drop r> r> str_free
            nlines 1 - min lstart cpos! 1 ret
        end
        0
    end
end

# :open: a new empty buffer in the window; :open FILE or DIR: the file, or
# the directory's listing, there.
[*] -> [*]
word ex-open
    ex-arg nip 0 == if
        jump-push "" tb_from buf-new g_win @ swap win-show ret
    end
    ex-edit
end command "open"

# In normal or visual mode: whether a map has the key, or begins with it.
[* | key:int] -> [* | bool]
word key-mapped?
    let k in
        g_mode @ M_INSERT == g_mode @ M_CMD == or if 0 ret end
        2 da_new k da_push
        let ks in
            ks keys-enc
            let ea en in
                g_mode @ M_NORMAL == if KM_NORMAL else KM_VISUAL end
                let km in km ea en km-get nip km ea en km-prefix? or KM_MOTION ea en km-get nip or end
                g_mode @ M_NORMAL == if XM_N else XM_V end ks xmap-find nip 0 != or
                ea en str_free
            end
            ks da_free
        end
    end
end

# A key at the main cursor.
[* | key:int] -> [*]
word handle-one
    let k in
        # (the terminal's window got the focus: the files looked at)
        k TUI_KEY_FOCUS_IN == if disk-check-all git-forget-all ret end
        k TUI_KEY_FOCUS_OUT == if ret end
        map-wait-end
        g_popup @ strbuf_reset drop
        g_pick @ if k pick-key ret end
        g_hf @ if k hf-key ret end
        k mouse-key? if k mouse-event ret end
        # (Alt and a key: Esc, then the key, as a terminal sends them; to
        # a terminal's program as it is, and to a map)
        k TUI_MOD_ALT band k TUI_MOD_ALT bnot band 1114112 < and
        g_mode @ M_INSERT == cbuf term? and not and and-if k key-mapped? not end if
            TUI_KEY_ESC handle k TUI_MOD_ALT bnot band handle ret
        end
        g_macro @ g_mc_play @ not and g_maprun @ not and if g_macro_keys k push end
        g_sc_re @ if k sc-key ret end
        g_lx @ if k lx-key ret end
        g_lw @ if k lw-key ret end
        # (in the lessons' windows, and Enter in an exercise that is done)
        g_mode @ M_NORMAL == g_le @ 0 != and if idle? if k le-key if ret end end end
        g_mode @ M_INSERT == cbuf term? and if k term-key ret end
        g_mode @ M_INSERT == if k rec-key k typed-key g_incmd @ idle? and if command-end end ret end
        # (in a terminal's buffer: i a I A o O type to its program, Enter
        # goes to the place on the line; nothing half typed, so f i and
        # Ctrl-W o are what they are elsewhere)
        g_mode @ M_NORMAL == cbuf term? and idle? and if
            k term-normal-key if ret end
        end
        # (in the quickfix list's buffer: Enter goes to the entry)
        g_mode @ M_NORMAL == cbuf qf? and idle? and if
            k qf-key if ret end
        end
        # (in a directory's listing: Enter opens, - goes up)
        g_mode @ M_NORMAL == cbuf dir? and idle? and if
            k dir-key if ret end
        end
        # (in the debugger's panel: Enter goes to the call, c n s f ...)
        g_mode @ M_NORMAL == cbuf dbg-panel? and idle? and if
            k dbg-key if ret end
        end
        # (in a binary file's bytes: they are more than its text has)
        g_mode @ M_NORMAL == cbuf hex? and idle? and if
            k hx-key if ret end
        end
        # (in the help: q closes it, Enter follows a link)
        g_mode @ M_NORMAL == cbuf help? and idle? and if
            k help-key if ret end
        end
        g_mode @ M_CMD == if k rec-key k typed-key g_incmd @ idle? and if command-end end ret end
        # (a paste in normal or visual mode: the text put in at the cursor,
        # as i would, not run as keys)
        k TUI_KEY_PASTE_START == g_mode @ M_NORMAL == visual? or and cbuf term? not and if
            visual? if visual-end end
            reset-op
            g_incmd @ not if command-start end
            g_rec 105 push 105 normal-key
            g_mode @ M_INSERT == if g_rec k push 1 g_pasting! 1 g_paste_normal! end
            ret
        end
        idle? g_incmd @ not and if command-start end
        k rec-key
        k normal-key
        g_incmd @ idle? and if command-end end
    end
end
