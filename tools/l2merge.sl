# l2merge - L2 files merged by their definitions (`l2 merge`), a merge driver
# for git
#
#   selfhost/l2s tools/l2merge.sl -o build/l2merge   (./build.sh l2merge)
#
#   l2merge [OPTIONS] BASE OURS THEIRS    the merge written into OURS, status 1
#                                         when it has conflicts (as git merge-file)
#   l2merge --install                     used for *.sl in the current repository
#
# git's own merge is made first, and taken when it has no conflict and
# defines no word twice and has no comment twice that was moved.  Else the
# three files are cut into items: each definition with the comment above it,
# each other comment, each other line (read-items).  The items of OURS and of
# THEIRS are compared with BASE's by name (align), and the merge is made item
# by item (merge-items):
#
#   - a definition changed on one side is that side's; changed on both, its
#     comment and its code are merged by git, each on its own
#   - what both sides add at one place is there, ours first, when it is
#     definitions; other text is a conflict
#   - a definition one side moved or renamed keeps the other's changes
#   - one removed on one side and changed on the other is a conflict
#
# Every line of the result is a line of one of the files.  The merge is
# git's when an item is not understood (a word without its end), when the
# merge by items has more conflicts, or when a line would be lost or there
# twice (kept?, text-doubled?).
#
# What is allocated stays until the end: a run merges one file.

import stdlib.sl
import str.sl
import strbuf.sl
import dyn_arr.sl
import fs.sl
import process.sl
import smap.sl
import diff.sl
import errno.sl
import shared/whole.sl
import lang/short_circuit.sl
import lang/is.sl

# What a line or an item is.
const BLANK 0
const COMMENT 1
const CODE 2            # a line outside a definition
const DEFINITION 3      # a definition, or lines up to an `end` at a line's start

struct Line
    field from int          # (where it ends: the next one's from)
    field inside int        # it begins in a string, a quotation or an :asm body
    field indented int
    field class int         # BLANK, COMMENT or CODE
    field first ptr         # its first token
    field first_len int
    field closed int        # its last token closes a definition
    field closes int        # one of its tokens does
end

struct Item
    field class int
    field text ptr
    field len int
    field doc_len int       # how much of the text is before the definition
    field key ptr           # what it is compared by
    field key_len int
    field named int         # the key is a name of its own (not only its text)
    field base int          # the item of BASE it is (-1: none, it was added)
    field done int          # it is in the result already
end

struct Side
    field text ptr
    field len int
    field lines Line*
    field nlines int
    field items ptr         # a dynamic array of Item
    field counts ptr        # how many definitions have each key (an smap)
    field index ptr         # the definitions' numbers by key
    field unclear int       # an item was not understood
    field at ptr            # for each item of BASE the side's own (a dynamic array; -1: none)
    field added ptr         # for each gap between BASE's items those put there (arrays)
end

global base_side:Side
global our_side:Side
global their_side:Side
global g_out               # the result (a strbuf)
global g_conflicts         # how many conflicts it has
global o_marker            # --marker-size
global o_marker_len
global o_path              # --path, for messages
global o_path_len
global o_labels:List(str)  # what the markers name: ours, base, theirs

# ---------------------------------------------------------------------------
#  Lines
# ---------------------------------------------------------------------------

[*, text:ptr, len:int, words:ptr | words_len:int] -> [* | bool]
word one-of?
    split_ws let a n l in l a n strlist_contains? l strlist_free end
end

# After the string, character or quotation that is open at AT.
[*, side:Side, at:int | quote:int] -> [* | end:int]
word text-end
    let s:Side at q in
        while at s.len@ < do
            s.text@ at + u8@
            let c in
                c q == if at 1 + ret end
                c '\\' == if at 2 + else at 1 + end at!
            end
        end
        s.len@
    end
end

# After the token that begins at AT.
[*, side:Side | at:int] -> [* | end:int]
word token-end
    let s:Side at in
        s.text@ at + u8@
        let c in
            c is? ['"' | '`'] if s at 1 + c text-end ret end
            c '\'' == if s at 1 + c text-end dup at 12 + <= if ret end drop end
        end
        s.text@ s.len@ at
        let a n i in
            "()[]{};," a at + 1 contains? if at 1 + ret end
            begin
                1 i+!
                i n >= if break end
                a i + u8@ 33 < "#\"`()[]{};," a i + 1 contains? or if break end
            again
            i
        end
    end
end

# The token can be the last of a definition.
[*, token:any | len:int] -> [* | bool]
word closer?
    let t n in t n is? ["end" | "}" | ";"] end
end

const MODIFIERS "inline immediate compile-only compile-time must-use wrapping pure noinline noreturn static runtime-only priority"

# The token can come after a definition's end, on its line.
[*, token:ptr | len:int] -> [* | bool]
word after-closer?
    let t n in t n MODIFIERS one-of? t n "command" streq or t n "\"" starts_with? or end
end

[*, side:Side, from:int | inside:int] -> [* | line:Line]
word next-line
    let s:Side from inside in
        s.lines@ s.nlines@ Line.[]
        let l:Line in from l.from! inside l.inside! inside if CODE l.class! end l end
        1 s.nlines+!
    end
end

# The side's lines, and which of them begin inside a token.
[* | side:Side] -> [*]
word read-lines
    let s:Side in
        s.text@ s.len@ 2
        let a n count in
            n for i in a i + u8@ '\n' == if 1 count+! end end
            count Line.size * alloc s.lines!
        end
        s 0 0 next-line 0 0
        let l:Line at asm in
            while at s.len@ < do
                s.text@ at + u8@
                let c in
                    c '\n' == if 1 at+! s at 0 next-line l! continue end
                    c 33 < if 1 at+! continue end
                    l.class@ BLANK == if at l.from@ != l.indented! end
                    c '#' == if
                        l.class@ BLANK == if COMMENT l.class! end
                        while at s.len@ < and-if s.text@ at + u8@ '\n' != end do 1 at+! end
                        continue
                    end
                    asm c '{' == and if s at '}' text-end else s at token-end end s.len@ min
                    let to in
                        s.text@ at + to at -
                        let t tn in
                            CODE l.class!
                            l.first_len@ 0 == if t l.first! tn l.first_len! end
                            tn for i in t i + u8@ '\n' == if s at i + 1 + 1 next-line l! end end
                            asm c '{' == and if
                                0 asm! 1 l.closed! 1 l.closes!
                            else
                                t tn ":asm" streq if 1 asm! end
                                l.closed@ and-if t tn after-closer? end t tn closer? or l.closed!
                                t tn closer? if 1 l.closes! end
                            end
                        end
                        to at!
                    end
                end
            end
            # (the end of the text, as one more line)
            l.from@ at != if s at 0 next-line drop end
            -1 s.nlines+!
        end
    end
end

# ---------------------------------------------------------------------------
#  Items
# ---------------------------------------------------------------------------

[*, side:Side | i:int] -> [* | line:Line]
word line swap Side.lines@ swap Line.[] end

# With its newline.
[*, side:Side | i:int] -> [*, addr:ptr | len:int]
word line-text
    let s:Side i in
        s i line Line.from@ let from in s.text@ from + s i 1 + line Line.from@ from - end
    end
end

# Which of a line's words says what is defined (-1: none).
[* | words:ptr] -> [* | i:int]
word kind-at
    let l in
        l strlist_len 6 min for i in
            l i strlist_get
            "word macro :asm const global sized_global struct enum variant cstruct extern callback import template test test-each" one-of?
            if i ret end
            l i strlist_get
            MODIFIERS one-of?
            not if -1 ret end
        end
        -1
    end
end

# The line begins a definition.
[*, side:Side | i:int] -> [* | bool]
word defines?
    let s:Side i in
        s i line Line.indented@ s i line Line.class@ CODE != or if 0 ret end
        s i line-text split_ws let l in l kind-at 0 >= l strlist_free end
    end
end

# The line is one before a definition that is about it (`@timeout 60`).
[*, side:Side | i:int] -> [* | bool]
word about-next?
    let s:Side i in
        i s.nlines@ >= if 0 ret end
        s i line let l:Line in l.first@ l.first_len@ "@" starts_with? l.indented@ not and end
    end
end

# The line is one after a definition that is about it (`compile-only`).
[*, side:Side | i:int] -> [* | bool]
word about-last?
    let s:Side i in
        i s.nlines@ >= if 0 ret end
        s i line let l:Line in
            l.first@ l.first_len@ MODIFIERS one-of?
            l.indented@ not and
        end
        s i defines? not and
    end
end

# The first line from I on that does not begin inside a token.
[*, side:Side | i:int] -> [* | i:int]
word past-inside
    let s:Side i in
        while i s.nlines@ < and-if s i line Line.inside@ end do 1 i+! end
        i
    end
end

# After the last line of what begins at line I: the lines set in from the
# start of a line, and the `end` at the start of one.  Of a definition that
# has a body also other lines up to its end.
[*, side:Side, i:int | body:bool] -> [* | end:int]
word item-end
    0 0
    let s:Side i body last deeper in
        s i 1 + past-inside last!
        begin
            last
            while dup s.nlines@ < and-if s over line Line.class@ CODE != end do 1 + end
            let k in
                k s.nlines@ >= if break end
                s k line s last 1 - line
                let l:Line b:Line in
                    l.indented@ if
                        1 deeper!
                    elif l.first@ l.first_len@ "end } ; ) ]" one-of? if
                        # (a definition on one line, and the end of what it is in)
                        deeper not b.closed@ and if break end
                        s k 1 + past-inside ret
                    else
                        body not b.closed@ or b.closes@ deeper not and or if break end
                        s k defines? if 1 s.unclear! break end
                        1 deeper!
                    end
                end
                s k 1 + past-inside last!
            end
        again
        last
    end
end

# What the definition is compared by: its name; the whole line of an import
# or a test; `callback NAME`, which is beside a word of the name.
[*, line:ptr, len:int, kind:ptr | kind_len:int] -> [*, key:ptr | key_len:int]
word called
    let a n k kn in
        a n trim n! a!
        k kn "import test test-each" one-of? if a n ret end
        k kn "extern callback template" one-of? if
            a n '(' str_cut
            let h hn t tn cut in
                cut if
                    h hn split_ws let l in l l strlist_len 1 - strlist_get end
                    while dup and-if over u8@ '*' == end do 1 - swap 1 + swap end
                    k kn "callback" streq if "callback " 2swap str_cat end
                    ret
                end
            end
        end
        a n split_ws let l in
            l kind-at 1 + let i in i l strlist_len < if l i strlist_get else a n end end
        end
    end
end

# The lines, of which those before CODE are the comment above it.
[*, side:Side, class:int, from:int, code:int | to:int] -> [* | item:Item]
word item-add
    let s:Side class from code to in
        Item.size alloc
        let m:Item in
            class m.class!
            s from line Line.from@ let at in
                s.text@ at + m.text!
                s to line Line.from@ at - m.len!
                s code line Line.from@ at - m.doc_len!
            end
            m.text@ m.key! m.len@ m.key_len!
            -1 m.base!
            s.items@ m da_push s.items!
            m
        end
    end
end

# What begins at line CODE, a comment above it at FROM.
[*, side:Side, from:int | code:int] -> [* | to:int]
word read-definition
    let s:Side from code in
        s code line-text split_ws dup kind-at
        let l k in
            s code k 0 >= and-if l k strlist_get "const global sized_global import extern callback" one-of? not end item-end
            let to in
                k 0 < to code 1 + == and if s CODE from code to item-add drop to ret end
                k 0 >= if
                    l k strlist_get "word" streq s to 1 - line Line.closes@ not and
                    if 1 s.unclear! end
                    while s to about-last? do s to 1 + past-inside to! end
                end
                s DEFINITION from code to item-add
                let m:Item in
                    s code line-text
                    k 0 >= if l k strlist_get called 1 m.named! else trim end
                    m.key_len! m.key!
                end
                to
            end
        end
    end
end

# The side cut into items: what it is from the first byte to the last.
[* | side:Side] -> [*]
word read-items
    let s:Side in
        64 da_new s.items!
        s read-lines
        0 let i in
            while i s.nlines@ < do
                s i line Line.class@ BLANK == if s BLANK i i i 1 + item-add drop 1 i+! continue end
                i
                while dup s.nlines@ < and-if s over line Line.class@ COMMENT == end do 1 + end
                dup
                while s over about-next? do 1 + end
                let after code in
                    s code defines? if s i code read-definition i! continue end
                    after i > if s COMMENT i i after item-add drop after i! continue end
                end
                s i i read-definition i!
            end
        end
    end
end

[*, side:Side | i:int] -> [* | item:Item]
word item swap Side.items@ swap da_get end

[* | side:Side] -> [* | n:int]
word items Side.items@ da_len end

# How many of the side's items have the key.
[*, side:Side, key:ptr | key_len:int] -> [* | n:int]
word key-count
    let s:Side k kn in s.counts@ k kn smap_find let n found in found if n else 0 end end end
end

[* | side:Side] -> [*]
word count-keys
    let s:Side in
        s items 16 + smap_new s.counts!
        s items for i in
            s i item let m:Item in
                m.class@ DEFINITION == if
                    s.counts@ m.key@ m.key_len@ s m.key@ m.key_len@ key-count 1 + smap_set s.counts!
                end
            end
        end
    end
end

# The keys of definitions that are there several times (the words of an
# `ifdef` and its `elsedef`) with their number, when all three files have
# as many; else, and blocks without a name, they are compared by their text.
[* | side:Side] -> [*]
word tell-apart
    let s:Side in
        s items 16 + smap_new
        let seen in
            s items for i in
                s i item let m:Item in
                    m.class@ DEFINITION != if continue end
                    base_side@ m.key@ m.key_len@ key-count our_side@ m.key@ m.key_len@ key-count their_side@ m.key@ m.key_len@ key-count
                    let b o t in
                        b o max t max 2 < if continue end
                        m.named@ not b o != or o t != or if
                            CODE m.class! 0 m.named! m.text@ m.key! m.len@ m.key_len! continue
                        end
                    end
                    seen dup m.key@ m.key_len@ smap_find not if drop 0 end
                    let sm n in
                        sm m.key@ m.key_len@ n 1 + smap_set seen!
                        m.key_len@ 24 + strbuf_new m.key@ m.key_len@ strbuf_append "\n" strbuf_append n strbuf_append_int strbuf_detach
                        m.key_len! m.key!
                    end
                end
            end
        end
    end
end

# The side's index: the numbers of the definitions by key.
[* | side:Side] -> [*]
word index-items
    let s:Side in
        s items 16 + smap_new s.index!
        s items for i in
            s i item let m:Item in
                m.class@ DEFINITION == if s.index@ m.key@ m.key_len@ i smap_set s.index! end
            end
        end
    end
end

# The side's definition of the item's name (-1: none).
[*, side:Side | item:Item] -> [* | i:int]
word by-key
    let s:Side m:Item in
        m.class@ DEFINITION != if -1 ret end
        s.index@ m.key@ m.key_len@ smap_find let i found in found if i else -1 end end
    end
end

# ---------------------------------------------------------------------------
#  The items of two files compared
# ---------------------------------------------------------------------------

# The items that are not blank lines, and what diff_lines compares of them:
# definitions are the same by name, others by text.
[* | side:Side] -> [*, numbers:ptr | keys:ptr]
word full-items
    let s:Side in
        s items da_new strlist_new let l keys in
            s items for i in
                s i item let m:Item in
                    m.class@ BLANK == if continue end
                    l i da_push l!
                    keys m.class@ DEFINITION == if "\n" m.key@ m.key_len@ str_cat else m.key@ m.key_len@ end strlist_push keys!
                end
            end
            l keys
        end
    end
end

# The items of the class.
[*, side:Side, numbers:ptr | class:int] -> [* | numbers:ptr]
word of-class
    let s:Side from class in
        from da_len da_new
        from da_len for i in
            from i da_get let k in s k item Item.class@ class == if k da_push end end
        end
    end
end

# The side's item is BASE's item AT.
[*, side:Side, own:int | at:int] -> [*]
word same-item
    let s:Side own at in s.at@ at own da_set_at s own item at Item.base! end
end

# As many comments (or other lines) are added as are gone: each is one of
# them, changed.
[*, side:Side, gone:ptr, added:ptr | class:int] -> [*]
word pair-texts
    let s:Side gone added class in
        base_side@ gone class of-class s added class of-class
        let g a in
            g da_len a da_len != if ret end
            g da_len for i in s a i da_get g i da_get same-item end
        end
    end
end

# What is between two items that are the same.
[*, side:Side, gone:ptr, added:ptr | gaps:ptr] -> [*]
word place-run
    let s:Side gone added gaps in
        s gone added COMMENT pair-texts
        s gone added CODE pair-texts
        added da_len for i in
            added i da_get gaps i da_get let own gap in
                s own item Item.base@ 0 < if
                    s.added@ s.added@ gap da_get own da_push gap swap da_set_at
                end
            end
        end
        gone da_clear drop added da_clear drop gaps da_clear drop
    end
end

# Which item of BASE each of the side's is, blank lines aside.
[* | side:Side] -> [*]
word match-items
    let s:Side in
        base_side@ full-items s full-items
        let bl bk l k in
            bk k diff_lines 0 0 let edits i n in
                edits diff_len for e in
                    edits e diff_kind
                    match
                        [DIFF_DEL] => 1 i+!
                        [DIFF_ADD] => 1 n+!
                        [_] => s l n da_get bl i da_get same-item 1 i+! 1 n+!
                    end
                end
            end
        end
    end
end

# The side's item that is the next of BASE's from I on that it has.
[*, side:Side | i:int] -> [* | own:any]
word next-match
    let s:Side i in
        while i base_side@ items < and-if s.at@ i da_get 0 < end do 1 i+! end
        i base_side@ items < if s.at@ i da_get else s items end
    end
end

# The blank lines between two items that are the same, in their order.
[* | side:Side] -> [*]
word match-blanks
    let s:Side in
        s 0 next-match 0 let limit own in
            base_side@ items for i in
                s.at@ i da_get 0 >= if
                    s.at@ i da_get 1 + own!
                    s i 1 + next-match limit!
                    continue
                end
                base_side@ i item Item.class@ BLANK != if continue end
                while own limit < and-if s own item Item.class@ BLANK != end do 1 own+! end
                own limit < if s own i same-item 1 own+! end
            end
        end
    end
end

# Which item of BASE each of the side's is, and between which of BASE's the
# others are.
[* | side:Side] -> [*]
word align
    let s:Side in
        base_side@ items 1 + let n in
            n da_new n for -1 da_push end s.at!
            n da_new n for 4 da_new da_push end s.added!
            s match-items s match-blanks
            n da_new n da_new n da_new 0
            let gone added gaps own in
                n for i in
                    i n 1 - == if s items else s.at@ i da_get end
                    let to in
                        to 0 < if gone i da_push gone! continue end
                        while own to < do added own da_push added! gaps i da_push gaps! 1 own+! end
                        s gone added gaps place-run
                        to 1 + own!
                    end
                end
            end
        end
    end
end

# BASE's items are two blank lines.
[*, i:int | k:int] -> [* | bool]
word blank-pair?
    let i k in
        k base_side@ items >= if 0 ret end
        base_side@ i item Item.class@ BLANK == base_side@ k item Item.class@ BLANK == and
    end
end

# A blank line of BASE that is gone: of those above it the first after an item
# that is gone too.
[*, side:Side | i:int] -> [*]
word gone-blank
    let s:Side i in
        i
        while dup 0 > and-if
            base_side@ over 1 - item Item.class@ BLANK == s.at@ 2 pick 1 - da_get 0 >= and s.added@ 2 pick da_get da_len 0 == and
        end do 1 - end
        let first in
            first is? [i | 0] if ret end
            s.at@ first 1 - da_get 0 >= if ret end
            i first - for -1 i+! s s.at@ i da_get i 1 + same-item end
            s.at@ first -1 da_set_at
        end
    end
end

# Of the blank lines around what the side removed or added, the one after it
# went or came with it: so both sides' changes are read alike.
[* | side:Side] -> [*]
word slide
    let s:Side in
        base_side@ items for i in
            # (removed: from I to K)
            s.at@ i da_get 0 >= if
                # (added before I: its first line is as I)
                s.added@ i da_get let l in
                    l da_len 0 == if continue end
                    s l 0 da_get item Item.class@ BLANK == base_side@ i item Item.class@ BLANK == and not if continue end
                    s.added@ i 1 + da_get let next in
                        next da_len if continue end
                        1 l da_len range k in next l k da_get da_push next! end
                        next s.at@ i da_get da_push next!
                        s.added@ i 1 + next da_set_at
                    end
                    s l 0 da_get i same-item
                    s s.added@ i 1 + da_get da_last item -1 Item.base!
                    s.added@ 0 da_new i swap da_set_at
                end
                continue
            end
            i
            while dup base_side@ items < and-if s.at@ over da_get 0 < s.added@ 2 pick da_get da_len 0 == and end do 1 + end
            let k in
                k i == if continue end
                k i 1 + == base_side@ i item Item.class@ BLANK == and if s i gone-blank s.at@ i da_get 0 >= if continue end end
                i k blank-pair? not if continue end
                s.at@ k da_get 0 < s.added@ k da_get da_len or if continue end
                s s.at@ k da_get i same-item
                s.at@ k -1 da_set_at
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  The merge
# ---------------------------------------------------------------------------

global g_tmp            # the directory git merge-file reads its files in
global g_tmp_len

# The end when the merge cannot be made: no file is changed.
[* | why:str] -> [*]
word give-up
    "l2merge: " ewrite_buf eputs
    g_tmp @ if g_tmp @ g_tmp_len @ rm_tree ignore end
    129 exit
end
noreturn

[*, name:ptr, name_len:int, text:ptr | text_len:int] -> [*, path:ptr | path_len:int]
word tmp-file
    let n nn t tn in
        g_tmp @ 0 == if
            "TMPDIR" getenv not if 2drop "/tmp" end "l2merge-" path_join mkdtemp
            if "cannot make a temporary directory" give-up end
            g_tmp_len! g_tmp!
        end
        g_tmp @ g_tmp_len @ n nn path_join
        2dup t tn file_write if "cannot write in " g_tmp @ g_tmp_len @ str_cat give-up end
    end
end

# The lines merged by git.
[*, base:ptr, base_len:int, ours:ptr, ours_len:int, theirs:ptr, theirs_len:int, option:ptr | option_len:int] -> [*, text:ptr, len:int | conflicts:int]
word git-merge
    let b bn o on t tn p pn in
        o on t tn streq if o on 0 ret end
        b bn o on streq if t tn 0 ret end
        b bn t tn streq if o on 0 ret end
        "git" cmd_new "merge-file" cmd_arg "-p" cmd_arg "-q" cmd_arg p pn cmd_arg
        "--marker-size=" o_marker @ o_marker_len @ str_cat cmd_arg
        3 for i in "-L" cmd_arg o_labels@ i strlist_get cmd_arg end
        "ours" o on tmp-file cmd_arg "base" b bn tmp-file cmd_arg "theirs" t tn tmp-file cmd_arg
        cmd_output
        # (127: as many conflicts or more, or a git that did not start and so wrote nothing)
        dup 0 < over 127 > or over 127 == 3 pick 0 == and or if "git merge-file failed" give-up end
    end
end

# The lines merged by git, and the tables in them by entries; g_conflicts
# gets the number of conflicts more.
[*, base:ptr, base_len:int, ours:ptr, ours_len:int, theirs:ptr | theirs_len:int] -> [*, text:ptr | len:int]
word merge-text
    let b bn o on t tn in
        b bn o on t tn "-q" git-merge
        dup if
            let n in
                2drop
                b bn o on t tn &merge-rows solve let b2 bn2 o2 on2 t2 tn2 left in
                    b2 bn2 o2 on2 t2 tn2 "-q" git-merge
                    # (the last line's newline is solve's when no side has it)
                    o on "\n" ends_with? t tn "\n" ends_with? or not if swap dup if 1 - end swap end
                end
            end
        end
        g_conflicts+!
    end
end

# The three texts with git's merge where it is clean, and at each conflict
# what `how` makes of it: [*, base:ptr, base_len:int, ours:ptr, ours_len:int, theirs:ptr | theirs_len:int] -> [*, text:any, len:int | ok:bool].  Left: the conflicts not solved.
[*, base:ptr, base_len:int, ours:ptr, ours_len:int, theirs:ptr, theirs_len:int | how:ptr] -> [*, base:ptr, base_len:int, ours:ptr, ours_len:int, theirs:ptr, theirs_len:int | left:any]
word solve
    let how in
        "--diff3" git-merge drop lines how
    end
    let l how in
        1024 strbuf_new 1024 strbuf_new 1024 strbuf_new 0 0
        # (in: 0 what is merged, 1 ours, 2 base, 3 theirs)
        let bs os ts in_part left in
            0 0 0 let ho hb ht in
                l strlist_len for i in
                    l i strlist_get let a n in
                        in_part 0 == a n '<' mark? and if
                            1 in_part! 64 strbuf_new ho! 64 strbuf_new hb! 64 strbuf_new ht! continue
                        end
                        in_part 1 == a n '|' mark? and if 2 in_part! continue end
                        in_part 2 == a n '=' mark? and if 3 in_part! continue end
                        in_part 3 == a n '>' mark? and if
                            0 in_part!
                            hb strbuf_str ho strbuf_str ht strbuf_str how call
                            let r rn ok in
                                ok if r rn r rn r rn else hb strbuf_str ho strbuf_str ht strbuf_str 1 left+! end
                            end
                            let x xn y yn z zn in
                                bs x xn strbuf_append bs! os y yn strbuf_append os! ts z zn strbuf_append ts!
                            end
                            continue
                        end
                        in_part 0 == if
                            bs a n add-line bs! os a n add-line os! ts a n add-line ts!
                        elif in_part 1 == if ho a n add-line ho!
                        elif in_part 2 == if hb a n add-line hb!
                        else ht a n add-line ht! end
                    end
                end
            end
            bs strbuf_str os strbuf_str ts strbuf_str left
        end
    end
end

[*, sb:ptr, line:ptr | len:int] -> [* | sb:ptr]
word add-line strbuf_append '\n' strbuf_append_char end

# The line is one of git's: the byte as often as the markers are long.
[*, line:ptr, len:int | byte:int] -> [* | bool]
word mark?
    let a n c in
        o_marker @ o_marker_len @ parse_int drop let size in
            n size < if 0 ret end
            size for i in a i + u8@ c != if 0 ret end end
            n size == or-if a size + u8@ ' ' == end
        end
    end
end

# A table is a long string on one line: entries that end with `\n`, or that
# begin with `~~~ NAME`.  The two sides' changes to one are merged by its
# lines, and new entries both put at one place are both there.

const TABLE_ROWS 8      # from how many lines on a string is a table

# The line cut after each `\n` in it, and how many there are.
[*, line:ptr | len:int] -> [*, text:ptr, len:int | n:int]
word rows
    let a n in
        n 16 + strbuf_new 0 0
        let sb i count in
            while i n < do
                a i + u8@ '\\' == i 1 + n < and and-if a i + 1 + u8@ 'n' == end if
                    sb '\n' strbuf_append_char sb! 1 count+! 2 i+!
                else
                    sb a i + u8@ strbuf_append_char sb! 1 i+!
                end
            end
            sb '\n' strbuf_append_char strbuf_str count
        end
    end
end

# Lines both sides changed, as many on each: each is a table or was changed
# on one side only.
[*, base:ptr, base_len:int, ours:ptr, ours_len:int, theirs:ptr | theirs_len:int] -> [*, text:ptr, len:int | ok:bool]
word merge-rows
    let b bn o on t tn in
        b bn lines o on lines t tn lines 256 strbuf_new
        let bl ol tl sb in
            bl strlist_len ol strlist_len != bl strlist_len tl strlist_len != or if "" 0 ret end
            bl strlist_len for i in
                bl i strlist_get ol i strlist_get tl i strlist_get merge-table
                not if 2drop "" 0 ret end
                sb -rot add-line sb!
            end
            sb strbuf_str 1
        end
    end
end

[*, base:ptr, base_len:int, ours:ptr, ours_len:int, theirs:ptr | theirs_len:int] -> [*, line:ptr, len:int | ok:bool]
word merge-table
    let b bn o on t tn in
        o on t tn streq b bn t tn streq or if o on 1 ret end
        b bn o on streq if t tn 1 ret end
        b bn rows o on rows t tn rows
        let br brn bc or_ orn oc tr trn tc in
            bc TABLE_ROWS < oc TABLE_ROWS < or tc TABLE_ROWS < or if "" 0 ret end
            br brn or_ orn tr trn &both-new solve
            let b2 bn2 o2 on2 t2 tn2 left in
                left if "" 0 ret end
                o2 on2 as-row 1
            end
        end
    end
end

# What rows cut, as one line again.
[*, text:ptr | len:int] -> [*, line:ptr | len:int]
word as-row
    let a n in
        n 2 * strbuf_new
        let sb in
            # (the last newline is not one of the line's)
            n 1 - for i in
                sb a i + u8@ dup '\n' == if drop "\\n" strbuf_append else strbuf_append_char end sb!
            end
            sb strbuf_str
        end
    end
end

# Entries both put at one place, none the same.
[*, base:ptr, base_len:int, ours:ptr, ours_len:int, theirs:ptr | theirs_len:int] -> [*, text:ptr, len:int | ok:bool]
word both-new
    let b bn o on t tn in
        bn if "" 0 ret end
        o on entries t tn entries
        let oe te in
            oe strlist_len 0 == te strlist_len 0 == or if "" 0 ret end
            oe strlist_len for i in te oe i strlist_get strlist_contains? if "" 0 ret end end
        end
        o on t tn str_cat 1
    end
end

# Of the lines `~~~ NAME` when there are any, else each line's first word.
[*, text:ptr | len:int] -> [* | names:ptr]
word entries
    lines strlist_new strlist_new
    let l marked first in
        l strlist_len for i in
            l i strlist_get let a n in
                a n "~~~ " starts_with? if marked a n strlist_push marked! end
                a n split_ws let w in w strlist_len if first w 0 strlist_get strlist_push first! end w strlist_free end
            end
        end
        marked strlist_len if marked else first end
    end
end

# Into the result, on a line of its own.
[*, text:ptr | len:int] -> [*]
word put
    let a n in
        n 0 == if ret end
        g_out @ strbuf_str let o on in
            on if o on + 1 - u8@ '\n' != if g_out @ '\n' strbuf_append_char g_out! end end
        end
        g_out @ a n strbuf_append g_out!
    end
end

# (0: nothing)
[* | item:Item] -> [*, text:ptr | len:int]
word item-text
    dup 0 == if drop "" else dup Item.text@ swap Item.len@ end
end

[* | item:Item] -> [*, text:ptr | len:int]
word item-doc
    dup 0 == if drop "" else dup Item.text@ swap Item.doc_len@ end
end

[* | item:Item] -> [*, text:ptr | len:int]
word item-code
    dup 0 == if drop "" else
        let m:Item in m.text@ m.doc_len@ + m.len@ m.doc_len@ - end
    end
end

# One item, each 0 where it is not there.
[*, base:Item, ours:Item | theirs:Item] -> [*]
word put-merged
    let b o t in
        # (removed on one side: the whole of it is the other's)
        b 0 != o 0 == t 0 == or and if
            b item-text o item-text t item-text merge-text put ret
        end
        b item-doc o item-doc t item-doc merge-text put
        b item-code o item-code t item-code merge-text put
    end
end

# 0 for -1.
[*, side:Side | i:int] -> [* | item:Item]
word side-item dup 0 < if 2drop 0 else item end end

[* | side:Side] -> [* | side:Side]
word other-side our_side@ == if their_side@ else our_side@ end end

# One that the side put somewhere: new, or moved.
[*, side:Side | item:Item] -> [*]
word put-definition
    let s:Side m:Item in
        base_side@ dup m by-key side-item
        s other-side dup m by-key side-item
        let b other in
            # (moved as it was, and removed by the other side: git keeps it)
            other 0 == b 0 != and if b item-text m item-text streq if m item-text put ret end end
            s our_side@ == if b m other else b other m end put-merged
        end
    end
end

[*, side:Side | numbers:ptr] -> [*]
word put-items
    let s:Side l in
        l da_len for i in
            s l i da_get item let m:Item in
                m.class@ DEFINITION == if s m put-definition else m item-text put end
            end
        end
    end
end

[*, side:Side | numbers:ptr] -> [*, text:ptr | len:int]
word items-text
    let s:Side l in
        256 strbuf_new l da_len for i in s l i da_get item item-text strbuf_append end strbuf_str
    end
end

# The number a constant is, when it is more than 1 (else 0).
[* | item:Item] -> [* | n:int]
word const-value
    item-code split_ws let l in
        l strlist_len 3 < if 0 ret end
        l 0 strlist_get "const" streq not if 0 ret end
        l 2 strlist_get parse_int let n ok in ok n 1 > and if n else 0 end end
    end
end

# Both added a constant of the same number: maybe the next free one.
[*, ours:ptr | theirs:ptr] -> [* | bool]
word same-number?
    let o t in
        o da_len for i in
            our_side@ o i da_get item const-value let v in
                v 0 == if continue end
                t da_len for k in their_side@ t k da_get item const-value v == if 1 ret end end
            end
        end
        0
    end
end

[*, side:Side, numbers:ptr | class:int] -> [* | n:int]
word how-many of-class da_len end

# There are lines outside definitions: an `ifdef` holds for what comes after
# it, so what the other side put there may not stand beside it.
[*, ours:ptr | theirs:ptr] -> [* | bool]
word code-in? their_side@ swap CODE how-many swap our_side@ swap CODE how-many or end

# What both put at one place, with nothing in common.
[*, ours:ptr | theirs:ptr] -> [*]
word put-both
    let o t in
        o da_len our_side@ o BLANK how-many == if
            t da_len o da_len < t da_len their_side@ t BLANK how-many == and if our_side@ o else their_side@ t end put-items ret
        end
        t da_len their_side@ t BLANK how-many == if our_side@ o put-items ret end
        our_side@ o DEFINITION how-many 0 == their_side@ t DEFINITION how-many 0 == or
        o t same-number? or o t code-in? or if
            "" our_side@ o items-text their_side@ t items-text merge-text put ret
        end
        # (words go before the other side's new section)
        our_side@ o COMMENT how-many 0 != their_side@ t COMMENT how-many 0 == and if
            their_side@ t put-items our_side@ o put-items ret
        end
        our_side@ o put-items their_side@ t put-items
    end
end

# The items' texts to be compared with the other side's; a blank line is as
# no other.
[*, side:Side | numbers:ptr] -> [* | list:ptr]
word text-keys
    let s:Side l in
        strlist_new
        l da_len for i in
            s l i da_get item let m:Item in
                m.class@ BLANK == if s our_side@ == if "o" else "t" end i int>str str_cat else m item-text end strlist_push
            end
        end
    end
end

# Their comment is one of BASE's that they moved, and we did too.
[* | item:Item] -> [* | bool]
word moved-comment?
    let m:Item in
        m.class@ COMMENT != if 0 ret end
        0 let found in
            our_side@ items for i in
                our_side@ i item let o:Item in
                    o.class@ COMMENT == o.base@ 0 < and if o item-text m item-text streq if 1 found! end end
                end
            end
            found not if 0 ret end
        end
        base_side@ items for i in base_side@ i item item-text m item-text streq if 1 ret end end
        0
    end
end

# What the side added is not put there: it is in the result already, or it is
# theirs and ours is an added one too.
[*, side:Side | item:Item] -> [* | bool]
word left-out?
    let s:Side m:Item in
        m.done@ if 1 ret end
        s our_side@ == if 0 ret end
        m moved-comment? if 1 ret end
        our_side@ dup m by-key side-item let o in o and-if o Item.base@ 0 < end end
    end
end

# The side's item is a blank line (also before its first and after its last).
[*, side:Side | i:int] -> [* | bool]
word blank-at?
    let s:Side i in
        i 0 < i s items >= or if 1 ret end
        s i item Item.class@ BLANK ==
    end
end

# Those that are put here; of the blank lines on both sides of one left out
# one goes too.
[*, side:Side | numbers:ptr] -> [* | numbers:ptr]
word left
    let s:Side l in
        l da_len da_new 0
        let to drop_next in
            l da_len for i in
                l i da_get let own in
                    drop_next if 0 drop_next! continue end
                    s s own item left-out? not if to own da_push to! continue end
                    s own 1 - blank-at? s own 1 + blank-at? and not if continue end
                    i 1 + l da_len < if 1 drop_next! continue end
                    to da_len if s to da_last blank-at? if to da_pop drop to! end end
                end
            end
            to
        end
    end
end

# What the sides put before BASE's item (or at the end).
[* | gap:int] -> [*]
word put-gap
    let gap in
        our_side@ dup Side.added@ gap da_get left
        their_side@ dup Side.added@ gap da_get left
        let o t in
            o da_len 0 == t da_len 0 == or if our_side@ o put-items their_side@ t put-items ret end
            o t code-in? if o t put-both ret end
            our_side@ o text-keys their_side@ t text-keys diff_lines 0 0 4 da_new 4 da_new
            let edits i k ho ht in
                edits diff_len for e in
                    edits e diff_kind
                    match
                        [DIFF_DEL] => ho o i da_get da_push ho! 1 i+!
                        [DIFF_ADD] => ht t k da_get da_push ht! 1 k+!
                        [_] =>
                            ho ht put-both
                            0 da_new o i da_get da_push let one in our_side@ one put-items one da_free end
                            ho da_clear ho! ht da_clear ht!
                            1 i+! 1 k+!
                    end
                end
                ho ht put-both
            end
        end
    end
end

# BASE's item is a blank line that one side removed, with what was before it,
# and the other side has it after something it added there.
[*, i:int, ours:Item | theirs:Item] -> [* | bool]
word blank-after-added?
    let i o t in
        base_side@ i item Item.class@ BLANK != if 0 ret end
        o if our_side@ else their_side@ end let s in
            s.added@ i da_get let l in
                l da_len and-if s l da_last item Item.class@ BLANK != end
            end
        end
    end
end

# BASE's item as the sides have it.
[* | i:int] -> [*]
word put-kept
    let i in
        base_side@ i item
        our_side@ dup Side.at@ i da_get side-item
        their_side@ dup Side.at@ i da_get side-item
        let b o t in
            o 0 == t 0 == bxor if i o t blank-after-added? if b item-text put ret end end
            o 0 == if
                # (removed; or moved, and put there)
                t 0 == if ret end
                our_side@ b by-key 0 >= if ret end
                t item-text b item-text streq if ret end
            elif t 0 == if
                their_side@ b by-key 0 >= if ret end
                o item-text b item-text streq if ret end
            end
            b o t put-merged
        end
    end
end

# BASE's definition is gone from the side, which put one new definition in
# its place: when the other side's changes fit into that, it is the same one
# with another name.
[*, side:Side | i:int] -> [*]
word renamed
    let s:Side i in
        base_side@ i item let b:Item in
            b.class@ DEFINITION != s.at@ i da_get 0 >= or if ret end
            s b by-key 0 >= if ret end
            s other-side let x:Side in
                x.at@ i da_get 0 < if ret end
                x x.at@ i da_get item let t in
                    t item-text b item-text streq if ret end
                    s s.added@ i da_get DEFINITION of-class
                    s s.added@ i 1 + da_get DEFINITION of-class
                    let before after in
                        after da_len for k in before after k da_get da_push before! end
                        before da_len 1 != if ret end
                        before 0 da_get let own in
                            s own item let m:Item in
                                base_side@ m by-key 0 >= x m by-key 0 >= or if ret end
                                g_conflicts @
                                b item-text m item-text t item-text merge-text 2drop
                                g_conflicts @ over g_conflicts! == if
                                    s own i same-item
                                    1 m.done!
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

[*] -> [*, text:ptr | len:int]
word merge-items
    our_side@ align their_side@ align
    our_side@ slide their_side@ slide
    base_side@ items for i in our_side@ i renamed their_side@ i renamed end
    our_side@ Side.len@ their_side@ Side.len@ + 16 + strbuf_new g_out!
    0 g_conflicts!
    base_side@ items 1 + for i in
        i put-gap
        i base_side@ items < if i put-kept end
    end
    g_out @ strbuf_str
end

# ---------------------------------------------------------------------------
#  Which merge is taken
# ---------------------------------------------------------------------------

[*, text:ptr | len:int] -> [* | side:Side]
word side-new
    Side.size alloc let a n s:Side in a s.text! n s.len! s end
end

[*, line:ptr | len:int] -> [* | bool]
word marker? "<<<<<<<" starts_with? end

# How many lines the conflicts have.
[*, text:ptr | len:int] -> [* | n:int]
word conflict-lines
    lines let l in
        0 0 let n in_one in
            l strlist_len for i in
                l i strlist_get let a an in
                    a an marker? if 1 in_one! end
                    in_one if 1 n+! end
                    a an ">>>>>>>" starts_with? if 0 in_one! end
                end
            end
            n
        end
    end
end

[*, text:ptr | len:int] -> [* | counts:ptr]
word line-counts
    lines let l in
        l strlist_len 16 + smap_new
        l strlist_len for i in
            l i strlist_get let m a an in
                m dup a an smap_find not if drop 0 end let sm n in sm a an n 1 + smap_set end
            end
        end
    end
end

[*, counts:ptr, line:ptr | len:int] -> [* | n:int]
word count-of smap_find if else drop 0 end end

[*, text:ptr | len:int] -> [*, text:ptr | len:int]
word all-rows rows drop end

# Each line (and row of a table) is in the merge at least as often as the
# sides' changes to BASE say.
[*, text:ptr | len:int] -> [* | bool]
word kept?
    all-rows base_side@ side-text all-rows our_side@ side-text all-rows their_side@ side-text all-rows
    let r rn b bn o on t tn in
        r rn line-counts b bn line-counts o on line-counts t tn line-counts
        let rc bc oc tc in
            o on rc bc oc tc counts-fit? t tn rc bc oc tc counts-fit? and
        end
    end
end

# kept?, of the lines of one text.
[*, text:ptr, len:int, merged:ptr, base:ptr, ours:ptr | theirs:ptr] -> [* | bool]
word counts-fit?
    let x xn rc bc oc tc in
        x xn lines let l in
            l strlist_len for k in
                l k strlist_get let a n in
                    a n trim nip 0 == if continue end
                    rc a n count-of bc a n count-of oc a n count-of tc a n count-of
                    let c b o t in
                        c o t min o t + b - min < if 0 ret end
                    end
                end
            end
            1
        end
    end
end

[* | side:Side] -> [*, text:ptr | len:int]
word side-text dup Side.text@ swap Side.len@ end

# How often each text outside definitions is there.
[* | side:Side] -> [* | counts:ptr]
word text-counts
    let s:Side in
        s items 16 + smap_new
        s items for i in
            s i item let c m:Item in
                c
                m.class@ is? [DEFINITION | BLANK] if continue end
                m item-text c m item-text count-of 1 + smap_set
            end
        end
    end
end

# A comment (or line) outside definitions is in the merge more often than the
# sides' changes to BASE say.
[*, text:ptr | len:int] -> [* | bool]
word text-doubled?
    side-new dup read-items
    dup text-counts base_side@ text-counts our_side@ text-counts their_side@ text-counts
    let r:Side rc bc oc tc in
        r items for i in
            r i item let m:Item in
                m.class@ is? [DEFINITION | BLANK] if continue end
                bc m item-text count-of oc m item-text count-of tc m item-text count-of
                let b o t in
                    rc m item-text count-of o t max o t + b - max > if 1 ret end
                end
            end
        end
        0
    end
end

# What the merge defines more often than each of the sides.
[*, text:ptr | len:int] -> [* | names:ptr]
word doubled
    side-new dup read-items dup count-keys
    let r:Side in
        strlist_new
        r items for i in
            r i item let m:Item in
                m.named@ not if continue end
                m item-code "import" starts_with? if continue end
                dup m.key@ m.key_len@ strlist_contains? if continue end
                r m.key@ m.key_len@ key-count
                our_side@ m.key@ m.key_len@ key-count their_side@ m.key@ m.key_len@ key-count max
                > if m.key@ m.key_len@ strlist_push end
            end
        end
    end
end

[*, base:ptr, base_len:int, ours:ptr, ours_len:int, theirs:ptr | theirs_len:int] -> [*, text:ptr, len:int | conflicts:any]
word merge
    side-new their_side! side-new our_side! side-new base_side!
    0 g_conflicts!
    base_side@ side-text our_side@ side-text their_side@ side-text "-q" git-merge
    let g gn gc in
        base_side@ read-items our_side@ read-items their_side@ read-items
        base_side@ count-keys our_side@ count-keys their_side@ count-keys
        gc if strlist_new else g gn doubled end
        let twice in
            gc 0 == twice strlist_len 0 == and and-if g gn text-doubled? not end if g gn 0 ret end
            base_side@ tell-apart our_side@ tell-apart their_side@ tell-apart
            base_side@ index-items our_side@ index-items their_side@ index-items
            base_side@ Side.unclear@ our_side@ Side.unclear@ or their_side@ Side.unclear@ or
            base_side@ side-text "\n<<<<<<<" contains? or not if
                merge-items let r rn in
                    r rn kept? g_conflicts @ or-if r rn doubled strlist_len r rn text-doubled? or 0 == end and if
                        gc 0 == twice strlist_len 0 != and if r rn g_conflicts @ ret end
                        g_conflicts @ gc < g_conflicts @ gc == r rn conflict-lines g gn conflict-lines <= and or if
                            r rn g_conflicts @ ret
                        end
                    end
                end
            end
            twice strlist_len for i in
                "l2merge: " ewrite_buf o_path @ o_path_len @ ewrite_buf ": both define " ewrite_buf twice i strlist_get eputs
            end
            g gn gc twice strlist_len +
        end
    end
end

# ---------------------------------------------------------------------------
#  The command line
# ---------------------------------------------------------------------------

[*] -> [*, text:ptr | len:int]
word usage
    "usage: l2 merge [OPTIONS] BASE OURS THEIRS
       l2 merge --install

Merges two changed copies of an L2 file by its definitions and writes the
result into OURS; the exit status is 1 when it has conflicts.

  -p               print the result, OURS stays as it is
  --install        use it for *.sl in this repository: .git/config, .gitattributes
  --marker-size N  the length of the conflict markers (7)
  --path PATH      the file's name, for messages
  --ours NAME, --base NAME, --theirs NAME   what the markers say"
end

# (more than 128: for git the merge failed, it is not a conflict)
[*, message:ptr | len:int] -> [* | code:int]
word fail "l2 merge: " 2swap str_cat eputs 129 end

# What git prints, without the newline.
[* | cmd:ptr] -> [*, line:ptr, len:int | ok:bool]
word git-line
    dup cmd_capture let c a n e en code in
        code 0 != if e en ewrite_buf end
        a n trim code 0 ==
    end
end

# For the shell.
[*, path:ptr | len:int] -> [*, text:ptr | len:int]
word quoted "'" 2swap "'" "'\\''" replace str_cat "'" str_cat end

[*, key:ptr, key_len:int, value:ptr | value_len:int] -> [* | ok:bool]
word set-config
    let k kn v vn in
        "git" cmd_new "config" cmd_arg "--local" cmd_arg k kn cmd_arg v vn cmd_arg git-line nip nip
        dup if "  " k kn str_cat " = " str_cat v vn str_cat puts end
    end
end

# This git gives a driver what the markers say (%S, %X and %Y: 2.44).
[*] -> [* | bool]
word labels?
    "git" cmd_new "version" cmd_arg git-line drop split_ws let w in
        w strlist_len 3 < if 0 ret end
        w 2 strlist_get '.' str_cut let a an b bn cut in
            b bn '.' str_cut drop 2drop let c cn in
                a an parse_int drop 1000 * c cn parse_int drop + 2044 >=
            end
        end
    end
end

[*] -> [* | code:int]
word install
    "git" cmd_new "rev-parse" cmd_arg "--show-toplevel" cmd_arg git-line not if 2drop 129 ret end
    "/proc/self/exe" realpath ignore
    let top topn self selfn in
        "git" cmd_new "rev-parse" cmd_arg "--path-format=absolute" cmd_arg "--git-common-dir" cmd_arg git-line drop
        "/config:" str_cat puts
        "merge.l2.name" "L2 files, by their definitions" set-config
        # (the program may be gone one day: then git's merge)
        "merge.l2.driver" "if test -x " self selfn quoted str_cat "; then " str_cat self selfn quoted str_cat
        " --marker-size %L --path %P" str_cat labels? if " --base %S --ours %X --theirs %Y" str_cat end " %O %A %B; else git merge-file --marker-size=%L" str_cat
        labels? if " -L %X -L %S -L %Y" str_cat end " %A %O %B; fi" str_cat set-config
        and not if 129 ret end
        top topn "/.gitattributes" str_cat let f fn in
            f fn file_read let a n err in
                err 0 != err ENOENT neg != and if "cannot read " f fn str_cat fail ret end
                err if "" n! a! end
                a n lines let l in
                    l strlist_len for i in
                        l i strlist_get split_ws let w in
                            w "*.sl" strlist_index_of 0 == w "merge=l2" strlist_contains? and if
                                f fn write_buf ": *.sl merge=l2 is there" puts w strlist_free 0 ret
                            end
                            w strlist_free
                        end
                    end
                end
                # (added at its end: what is in it stays, whatever happens)
                f fn a n "\n" ends_with? n 0 == or if "" else "\n" end "*.sl merge=l2\n" str_cat
                file_append if "cannot write " f fn str_cat fail ret end
                f fn ":" str_cat puts "  *.sl merge=l2" puts
            end
        end
        0
    end
end

[* | args:ptr] -> [* | code:any]
word run
    let l in
        strlist_new "ours" strlist_push "base" strlist_push "theirs" strlist_push o_labels!
        "7" o_marker_len! o_marker! "" o_path_len! o_path!
        strlist_new 0 0
        let files print i in
            while i l strlist_len < do
                l i strlist_get
                i 1 + l strlist_len < if l i 1 + strlist_get else "" end
                let a n v vn in
                    1 i+!
                    a n "-p" streq if 1 print! continue end
                    a n "--install" streq if install ret end
                    a n is? ["-h" | "--help"] if usage puts 0 ret end
                    a n "-" starts_with? not if files a n strlist_push files! continue end
                    1 i+!
                    a n "--marker-size" streq if v vn o_marker_len! o_marker! continue end
                    a n "--path" streq if v vn o_path_len! o_path! continue end
                    a n "--ours" streq if v vn 0 set-label continue end
                    a n "--base" streq if v vn 1 set-label continue end
                    a n "--theirs" streq if v vn 2 set-label continue end
                    "unknown option " a n str_cat a n usage did_you_mean dup 0 == if 2drop " (l2 merge --help lists them)" end str_cat fail ret
                end
            end
            files strlist_len 3 != if usage eputs 129 ret end
            o_path_len @ 0 == if files 1 strlist_get o_path_len! o_path! end
            3 for k in
                files k strlist_get file_read if 2drop "cannot read " files k strlist_get str_cat fail ret end
            end
            merge
            let a n conflicts in
                g_tmp @ if g_tmp @ g_tmp_len @ rm_tree ignore end
                print if 1 a n write_all if "cannot write the merged text" fail ret end else
                    files 1 strlist_get a n write_whole if "cannot write " files 1 strlist_get str_cat fail ret end
                end
                conflicts 0 !=
            end
        end
    end
end

[*, name:any, len:int | i:int] -> [*]
word set-label
    let a n at in
        strlist_new 3 for i in i at == if a n else o_labels@ i strlist_get end strlist_push end o_labels!
    end
end

word main
    strlist_new 1 argc range i in i arg strlist_push end
    run
end
