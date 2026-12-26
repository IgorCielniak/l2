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
save write store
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
error errors diagnostic diagnostics problem warning
debug debugger debugging
variable variables local locals
value values
show display print view list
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
crash crashed
lesson lessons tutorial exercise exercises course
multiple several more many
edit change
breakpoint break stop
comment comments
compare difference diff
calls stack
author who blame
watch print
reload reread again
join merge combine
exchange swap switch
evaluate evaluated result
explain describe comment
resize size
hex binary bytes
character letter
number numbers
session workspace"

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
global g_hf_same                # the groups that scripts added (a strlist)

# ---------------------------------------------------------------------------
#  The entries
# ---------------------------------------------------------------------------

#hf-spaces [*, addr | len] -> [* | n]
# The spaces the line starts with.
word hf-spaces
    let a n in
        0 while dup n < if a over + c@ 32 == else 0 end do 1 + end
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
                    a k + c@ 32 != a k + 1 - c@ 32 == and a k + 2 - c@ 32 == and if
                        k while dup i > if a over + 1 - c@ 32 == else 0 end do 1 - end k ret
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
        while i n < if a i + c@ 32 == else 0 end do i 1 + i! end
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
        ln 1 > if la c@ 58 == else 0 end if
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

#hf-add [*, topic, line, head, head_len, text, text_len, left, starts, names, names_len | weight] -> [*]
# An entry (the text and the starts are the entry's from now on).
word hf-add
    let r l ha hn ta tn left starts na nn weight in
        HfEntry.size halloc as HfEntry let e:HfEntry in
            r e.topic!  l e.line!  ha hn str_copy e.head_len! e.head!
            ta e.text!  tn e.text_len!  left e.left!  starts e.starts!  g_hf_ents @ da_len e.same!  0 e.listed!
            64 strbuf_new r @ r 8 + @ strbuf_append 32 strbuf_append_char ha hn strbuf_append let sb in
                g_hf_ix @ na nn sb strbuf_str ta left + tn left - weight search_add drop
                sb strbuf_free
            end
            g_hf_ents @ e da_push g_hf_ents!
        end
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
                        r from ha hn ta tn left starts names strbuf_str api if 70 elif r @ r 8 + @ "index" streq if 80 else 130 end hf-add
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
    g_hf_ix @ SEARCH_ENGLISH search_stop_words
    g_hf_ix @ SEARCH_ENGLISH_WEAK search_weak_words
    HELP_SAME lines let ls in
        ls strlist_len for i in g_hf_ix @ ls i strlist_get search_same end
        ls strlist_free
    end
    g_hf_same @ if g_hf_same @ strlist_len for i in g_hf_ix @ g_hf_same @ i strlist_get search_same end end
    g_help_topics @ da_len for i in g_help_topics @ i da_get hf-page end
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
        n while dup 0 > if a over + 1 - c@ 32 != else 0 end do 1 - end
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
                    pos 16 - while dup start > if e.text@ over + 1 - c@ 32 != else 0 end do 1 - end from!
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
