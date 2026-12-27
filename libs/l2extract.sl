# l2extract.sl: part of a word's body made a word of its own (it stands on
# libs/l2source.sl's analysis)
#
#   from to "name" lx_plan          # -> plan: what to change in the document
#   plan lx_repeats                 # -> n: the other places with the same tokens
#   plan 1 lx_edits                 # -> the changes, in them too (0: here only)
#   plan lx_free
#   from to "name" lx_call_plan     # -> plan: a word there is called there
#
# The document is file 0 of the analysis (ll_analyse, ll_reanalyse), FROM and
# TO byte offsets in its text.  The plan says what the new word is, where it
# goes and what takes the selection's place (struct LxPlan), or, in `why`, in
# plain words why it cannot be done; nothing is changed here.
#
# How it works.  The word around the selection is followed from its start, as
# ll_stack_rows does, but with an identity for each cell: its name, its kind
# where it is known, the `with` local whose address it is.  The stack before
# the selection and how deep the selection reaches into it give the inputs,
# the stack after it down to there the outputs.  Each token boundary knows the
# branch it is in: a selection is whole when both its ends are in the same one.
# The locals of the word that the selection uses become inputs above those of
# the stack:
#
#   - those the selection starts with, each read once and no others used, are
#     left in front of the call and taken from the stack;
#   - else they are bound again, under their names, by a `let` (by a `with`
#     when a let's `c!` would hide the word c!);
#   - a `with` local that is only read (`x @`) goes in by its value and is `x`
#     in the new word; one that is set, or whose address goes elsewhere, by its
#     address;
#   - a `let` local that is set and read later comes back as an output, which
#     `NAME!` after the call stores.
#
# A `ret`, `break` or `continue` at the end of the selection stays where it is,
# after the call.

import arena.sl
import ./l2source.sl

const LX_LET 0          # a let's name, or a match case's field
const LX_WITH 1
const LX_INDEX 2        # a loop's index

const LU_READ 0         # NAME
const LU_AT 1           # NAME @ of a with local
const LU_ADDR 2         # another NAME of a with local
const LU_SET 3          # NAME!
const LU_FIELD 4        # NAME.field@, NAME.len
const LU_QUOT 5         # q( NAME | ... )
const LU_STORE 6        # a ! on the address of a with local that is on the stack
const LU_PTR 7          # &NAME of a let's name
const LU_ADD 8          # NAME+!

const LR_BODY 0         # the word's own body
const LR_BRANCH 1       # an if's branch or a match's clause
const LR_LOOP 2         # a loop's body, or its condition
const LR_LET 3          # a let's, with's, arena-scope's or task-group's body
const LR_DEFER 4
const LR_TRY 5          # a try's body, its catch and its finally
const LR_LIST 6         # a list's values
const LR_HEAD 7         # names or a pattern: no code
const LR_IFDEF 8        # code of some builds

# A name of the word.
struct LxLocal
    field name ptr
    field namen int
    field kind ptr          # its kind, as declared or as what is stored in it has
    field kindn int
    field note ptr          # its declaration (NAME:KIND)
    field noten int
    field how int           # LX_
    field from int          # the tokens where it is in scope
    field to int
    field esc int           # its address goes to another word
    field uses ptr          # its uses: token, LU_ pairs
    field pass int          # (a plan's) 0 not used, 1 by its value, 2 by its address
    field out int           # (a plan's) it comes back
end

# A cell of the stack.
struct LxCell
    field name ptr          # what it is called ("" when nothing names it)
    field namen int
    field kind ptr
    field kindn int
    field bound ptr         # the name a let in the selection gives it
    field boundn int
    field want ptr          # the name and the kind the word that takes it uses
    field wantn int
    field wkind ptr
    field wkindn int
    field of LxLocal*       # the with local whose address it is
    field read LxLocal*     # the local it was read from
    field lit int           # a literal's value, when it has one
    field lit? int
    field tested int        # it is compared with 0 at that token: its kind is another in the branches
    field num int           # it is a number written in the code, whatever it goes for
    field num_at int        # and that number's token
    field okind ptr         # the kind the code after the selection takes it for
    field okindn int
end

# The stack: its top cell and what is below (never changed once made).
struct LxNode
    field cell LxCell*
    field below LxNode*
    field depth int
    field gen int           # each time the depth is lost another one
end

# A branch: the tokens between two of a block's words.
struct LxPart
    field up LxPart*
    field kind int          # LR_
    field open int          # the token its block starts with
    field close int         # and ends with
end

# A place with the selection's tokens.
struct LxSpot
    field from int          # the text to replace
    field to int
    field call ptr          # by this
    field calln int
    field name_at int       # where the word's name is in it
end

struct LxPlan
    field why ptr           # why it cannot be done (0: it can)
    field whyn int
    field name ptr
    field namen int
    field at int            # where the new word goes
    field def ptr           # its text, the empty line after it too
    field defn int
    field spot LxSpot*      # the selection's place
    field spots ptr         # lx_repeats': the others (a dyn_arr)
    field added LxSpot*     # the new word as a change (lx_edits')
    field def_no int        # the word it is in
    field s0 int            # its first and last token
    field s1 int
    field nin int           # the cells it takes from the stack, and leaves
    field nout int
    field sig ptr           # the kinds of what it takes, for lx_repeats
    field sign int
    field noreturn int
    field from_at int       # the places it was asked for
    field to_at int
end

global __lx_ar              # the arena of the walk
global __lx_f               # the file walked through (the document: 0),
global __lx_a               # its text
global __lx_n
global __lx_toks            # and tokens
global __lx_k               # the token the walk is at,
global __lx_to              # and where it ends
global __lx_from            # the body's first token
global __lx_st              # the stack (a LxNode*; 0: the code is not reached)
global __lx_gens
global __lx_locals          # every name met (a dyn_arr of LxLocal*)
global __lx_scope           # those in scope
global __lx_part            # the branch the walk is in
global __lx_parts           # per token of the body: the branch before it
global __lx_brk             # the innermost loop: the stack its breaks leave (0: none yet),
global __lx_loop            # and its LxPart (0: no loop)
global __lx_rs              # the return stack: LX_R_ cells (a dyn_arr)
global __lx_odd             # a token of a block that is not understood (-1: none)
global __lx_s0              # the selection's first and last token
global __lx_s1
global __lx_in              # the walk is in it
global __lx_snap0           # the stack before it and after it
global __lx_snap1
global __lx_low             # the least depth in it
global __lx_rbase           # the return stack's depth before it
global __lx_bad             # the first thing in it that cannot move (a string made, 0: none)
global __lx_badn
global __lx_rets            # it has a ret (its token, -1: none)
global __lx_d               # the word walked through
global __lx_with            # the new word binds its values by with (__lx_binding)
global __lx_retst           # and the stack there
global __lx_effects         # the effects found for words without a comment (per definition: a
global __lx_neffects        # length and a text, -1 none, 0 not looked for), how many,
global __lx_depth           # how deep the looking is,
global __lx_kept            # and whether they are kept after a plan (more follow)
global __lx_ct              # the word is compile-time code

const LX_R_LOOP 1           # a for's counter
const LX_R_FRAME 2          # a with's or a let's frame
const LX_R_CELL 3           # what >r moved there

# ---------------------------------------------------------------------------
#  Tokens
# ---------------------------------------------------------------------------

#__lx_file! [* | file:int] -> [*]
# The file whose tokens the words here mean.
word __lx_file!
    let f in f __lx_f! ll_texts @ f strlist_get __lx_n! __lx_a! f _ll_ftoks __lx_toks! end
end

#__lx_text [* | i:int] -> [*, addr:ptr | len:int]
# Token i's text.
word __lx_text __lx_a @ __lx_n @ rot __lx_toks @ swap ll_text end

#__lx_word? [* | i:int] -> [* | flag:flag]
# Whether token i is a word (not a string, a comment, ...).
word __lx_word?
    let i in
        i 0 < i __lx_toks @ ll_ntoks >= or if 0 ret end
        __lx_toks @ i 4 ll_tok LK_WORD ==
    end
end

#__lx_is? [*, i:int, word:ptr | len:int] -> [* | flag:flag]
# Whether token i is that word or punctuation.
word __lx_is?
    let i a n in
        i 0 < i __lx_toks @ ll_ntoks >= or if 0 ret end
        __lx_toks @ i 4 ll_tok
        dup LK_WORD != swap LK_PUNCT != and if 0 ret end
        i __lx_text a n streq
    end
end

#__lx_next [* | i:int] -> [* | j:int]
# The next token that is not a comment (the count of tokens at the end).
word __lx_next
    1 +
    while dup __lx_toks @ ll_ntoks < if __lx_toks @ over 4 ll_tok LK_COMMENT == else 0 end do 1 + end
end

#__lx_prev [* | i:int] -> [* | j:int]
# The token before i that is not a comment (-1: none).
word __lx_prev
    1 -
    while dup 0 >= if __lx_toks @ over 4 ll_tok LK_COMMENT == else 0 end do 1 - end
end

#__lx_line [* | i:int] -> [* | line:int]
# Token i's line, from 1.
word __lx_line __lx_toks @ swap 2 ll_tok 1 + end

#__lx_in? [*, addr:ptr, len:int, list:ptr | list_len:int] -> [* | flag:flag]
# Whether the word is one of the list's (between spaces).
word __lx_in? 2swap _ll_word_in? end

#__lx_name? [*, addr:ptr | len:int] -> [* | flag:flag]
# Whether the text can name a local.
word __lx_name?
    let a n in
        n 0 == if 0 ret end
        a u8@ dup is_alpha? swap 95 == or not if 0 ret end
        n for i in a i + u8@ dup is_alnum? swap 95 == or not if 0 ret end end
        1
    end
end

#__lx_label? [*, addr:ptr | len:int] -> [* | flag:flag]
# Whether the text can name a cell: a name, or a str's part (s.ptr, s.len).
word __lx_label?
    let a n in
        a n __lx_name? if 1 ret end
        a n ".ptr" ends_with? a n ".len" ends_with? or if a n 4 - __lx_name? else 0 end
    end
end

#__lx_plain? [*, addr:ptr | len:int] -> [* | flag:flag]
# Whether an effect's item says nothing of the cell: x, x1, x2, ...
word __lx_plain?
    let a n in
        n 0 == if 1 ret end
        a u8@ 120 != if 0 ret end
        n for i in i if a i + u8@ is_digit? not if 0 ret end end end
        1
    end
end

# ---------------------------------------------------------------------------
#  Cells
# ---------------------------------------------------------------------------

#__lx_new [* | size:int] -> [* | addr:ptr]
# Zeroed memory of the walk's.
word __lx_new __lx_ar @ swap arena_zalloc end

#__lx_cell [*, name:ptr, name_len:int, kind:ptr | kind_len:int] -> [* | c:LxCell]
word __lx_cell
    let na nn ka kn in
        LxCell.size __lx_new
        let c:LxCell in
            na nn __lx_label? if na c.name! nn c.namen! end
            ka c.kind! kn c.kindn!
            c
        end
    end
end

#__lx_unknown [*] -> [* | st:LxNode]
# A stack nothing is known of: cells enough for what the code takes.
word __lx_unknown
    __lx_gens @ 1 + __lx_gens!
    0
    let st:LxNode in
        64 for i in
            LxNode.size __lx_new
            let nd:LxNode in
                "" "" __lx_cell nd.cell! st nd.below! i 1 + nd.depth! __lx_gens @ nd.gen!
                nd st!
            end
        end
        st
    end
end

#__lx_cannot [*, i:int, text:ptr | len:int] -> [*]
# Token i cannot move with the selection: TEXT, a % in it the token, and
# its line.
word __lx_cannot
    let i a n in
        __lx_bad @ if ret end
        64 strbuf_new
        n for j in
            a j + u8@ 37 == if "'" strbuf_append i __lx_text strbuf_append "'" strbuf_append
            else a j + 1 strbuf_append end
        end
        " (line " strbuf_append i __lx_line strbuf_append_int ")" strbuf_append
        strbuf_detach __lx_badn! __lx_bad!
    end
end

#__lx_lose [*, why:ptr | len:int] -> [*]
# The stack is not known after the token the walk is at.
word __lx_lose
    let a n in
        __lx_st @ 0 == if ret end
        __lx_in @ if __lx_k @ a n __lx_cannot end
        __lx_unknown __lx_st!
    end
end

#__lx_push [* | c:LxCell] -> [*]
word __lx_push
    let c:LxCell in
        __lx_st @
        let st:LxNode in
            st 0 == if ret end
            LxNode.size __lx_new
            let nd:LxNode in
                c nd.cell! st nd.below! st.depth@ 1 + nd.depth! st.gen@ nd.gen!
                nd __lx_st!
            end
        end
    end
end

#__lx_pop [*] -> [* | c:LxCell]
# The top cell off.
word __lx_pop
    __lx_st @
    let st:LxNode in
        st 0 == if "" "" __lx_cell ret end
        st.below@
        let bl:LxNode in
            bl 0 == if "what is on the stack at % is not known" __lx_lose
            else
                bl __lx_st!
                __lx_in @ if bl.depth@ __lx_low @ < if bl.depth@ __lx_low! end end
            end
        end
        st.cell@
    end
end

#__lx_taken_for [*, kind:ptr, kind_len:int | c:LxCell] -> [*]
# Outside the selection a cell goes for the kind: a number the selection
# leaves is given it, for as a word's output it has one.
word __lx_taken_for
    let kn n c:LxCell in
        # (an address found to be 0 is an int: only where the test is)
        c.tested@ if
            c.tested@ __lx_s0 @ >= c.tested@ __lx_s1 @ <= and c __lx_narrowed? and kn n "int byte flag" __lx_in? and if
                c.tested@ "the value tested by % goes for a number after the selection, which only the test tells" __lx_cannot
            end
        end
        c.num@ c.okindn@ 0 == and kn n "any" streq not and if kn c.okind! n c.okindn! end
    end
end

#__lx_returned [*] -> [*]
# The word is left with the stack as it is: its numbers go for the kinds the
# word's comment gives.
word __lx_returned
    0
    8 for i in i __lx_peek dup if let c:LxCell in c.num@ c.tested@ or end else drop 0 end or end
    not if ret end
    __lx_d @ __lx_effect_items
    let ins outs ok in
        ok not if ret end
        outs strlist_len
        let n in
            n for i in
                i __lx_peek
                let c in c if outs n 1 - i - strlist_get __lx_item 2swap 2drop c __lx_taken_for end end
            end
        end
        ins strlist_free outs strlist_free
    end
end

#__lx_take [*, name:ptr, name_len:int, kind:ptr | kind_len:int] -> [* | c:LxCell]
# The top cell off, for a word that calls it NAME and wants the kind.
word __lx_take
    let na nn ka kn in
        __lx_pop
        let c:LxCell in
            c.of@ if c.of@ 1 LxLocal.esc! end
            __lx_in @ not if ka kn c __lx_taken_for end
            __lx_in @ if
                c.wantn@ 0 == na nn __lx_plain? not and na nn __lx_label? and if na c.want! nn c.wantn! end
                c.wkindn@ 0 == if ka c.wkind! kn c.wkindn! end
            end
            c
        end
    end
end

#__lx_peek [* | i:int] -> [* | c:LxCell]
# The cell i below the top, which the code reads (0 when it is not known).
word __lx_peek
    let i in
        __lx_st @
        let st:LxNode in
            i for st if st.below@ st! end end
            st 0 == if 0 ret end
            __lx_in @ st.depth@ 1 - __lx_low @ < and if st.depth@ 1 - __lx_low! end
            st.cell@
        end
    end
end

#__lx_float? [* | c:LxCell] -> [* | flag:flag]
word __lx_float? let c:LxCell in c.kind@ c.kindn@ "float" streq end end

#__lx_int? [* | c:LxCell] -> [* | flag:flag]
word __lx_int? let c:LxCell in c.kind@ c.kindn@ "int byte flag" __lx_in? end end

#__lx_join_kind [*, a:LxCell | b:LxCell] -> [*, addr:ptr | len:int]
# The kind of a cell that is one or the other ("": not known).
word __lx_join_kind
    let a:LxCell b:LxCell in
        a.kind@ a.kindn@ b.kind@ b.kindn@ streq if a.kind@ a.kindn@ ret end
        a __lx_int? b __lx_int? and if "int" ret end
        # (a number is a float's bits, a literal 0 an address too)
        a.num@ b __lx_float? and b.num@ a __lx_float? and or if "float" ret end
        a.lit?@ if a.lit@ 0 == else 0 end if b.kind@ b.kindn@ ret end
        b.lit?@ if b.lit@ 0 == else 0 end if a.kind@ a.kindn@ ret end
        ""
    end
end

#__lx_join_cell [*, a:LxCell | b:LxCell] -> [* | c:LxCell]
word __lx_join_cell
    let a:LxCell b:LxCell in
        a b == if a ret end
        a.of@ if a.of@ 1 LxLocal.esc! end
        b.of@ if b.of@ 1 LxLocal.esc! end
        a.namen@ 0 == if b.name@ b.namen@ else a.name@ a.namen@ end
        a b __lx_join_kind __lx_cell
        let c:LxCell in a.num@ b.num@ and c.num! a.num_at@ c.num_at! c end
    end
end

#__lx_join [*, a:LxNode | b:LxNode] -> [* | st:LxNode]
# The stack where two ways meet (0: a way that does not get there).
word __lx_join
    let a:LxNode b:LxNode in
        a 0 == if b ret end
        b 0 == a b == or if a ret end
        a.gen@ b.gen@ != a.depth@ b.depth@ != or if
            __lx_in @ if __lx_k @ "the ways that meet at % leave stacks of different depths" __lx_cannot end
            __lx_unknown ret
        end
        a.cell@ b.cell@ __lx_join_cell a.below@ b.below@ __lx_join
        let c bl in
            LxNode.size __lx_new
            let nd:LxNode in
                c nd.cell! bl nd.below! a.depth@ nd.depth! a.gen@ nd.gen!
                nd
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Names
# ---------------------------------------------------------------------------

#__lx_local [*, decl:ptr, decl_len:int, how:int | from:int] -> [* | l:LxLocal]
# A name declared (NAME or NAME:KIND), in scope from the token on.
word __lx_local
    let a n how from in
        a n 58 _ll_cut
        let na nn in
            LxLocal.size __lx_new
            let l:LxLocal in
                na l.name! nn l.namen! a l.note! n l.noten! how l.how! from l.from! __lx_to @ l.to!
                nn n < if a nn + 1 + l.kind! n nn - 1 - l.kindn! end
                8 da_new l.uses!
                __lx_locals @ l da_push __lx_locals! __lx_scope @ l da_push __lx_scope!
                l
            end
        end
    end
end

#__lx_find [*, name:ptr | name_len:int] -> [* | l:LxLocal]
# The name in scope (0: none).
word __lx_find
    let a n in
        __lx_scope @ da_len
        let i in
            while i do
                i 1 - i!
                __lx_scope @ i da_get
                let l:LxLocal in l.name@ l.namen@ a n streq if l ret end end
            end
        end
        0
    end
end

#__lx_tuple? [*, kind:ptr | kind_len:int] -> [* | flag:flag]
# Whether the kind is a tuple other than str (`kind Span (ptr int)`): more
# cells than one, which are not followed here.
word __lx_tuple?
    let a n in
        n 0 == a n "int ptr flag float byte any str" __lx_in? or if 0 ret end
        a n ll_find
        let d in
            d 0 < if 0 ret end
            d 2 ll_def LD_STRUCT != if 0 ret end
            d 3 ll_def _ll_ftoks d 3 ll_def d 4 ll_def ll_tok_index 1 +
            let toks i in
                i toks ll_ntoks >= if 0 ret end
                ll_texts @ d 3 ll_def strlist_get toks i ll_text "(" streq
                ll_texts @ d 3 ll_def strlist_get d 5 ll_def - swap d 5 ll_def + swap "kind" starts_with? and
            end
        end
    end
end

#__lx_str? [* | l:LxLocal] -> [* | flag:flag]
# Whether it is a str: two cells.
word __lx_str? let l:LxLocal in l.kind@ l.kindn@ "str" streq end end

#__lx_use [*, l:LxLocal | how:int] -> [*]
# A use of it at the token the walk is at.
word __lx_use let l:LxLocal how in l.uses@ __lx_k @ da_push how da_push l.uses! end end

#__lx_unscope [* | n:int] -> [*]
# The names after the first n go out of scope here.
word __lx_unscope
    let n in
        __lx_scope @ da_len n - 0 max for i in __lx_scope @ n i + da_get __lx_k @ LxLocal.to! end
        __lx_scope @ n da_truncate drop
    end
end

#__lx_part_name [*, name:ptr, name_len:int, part:ptr | part_len:int] -> [*, addr:ptr | len:int]
# "NAMEPART", a string of the walk's.
word __lx_part_name
    let a n b m in
        n m + __lx_new
        let s in s a n memcpy 2drop s n + b m memcpy 2drop s n m + end
    end
end

#__lx_named [*, l:LxLocal, part:ptr, part_len:int, kind:ptr | kind_len:int] -> [* | c:LxCell]
# A cell read from it.
word __lx_named
    let l:LxLocal pa pn ka kn in
        l.name@ l.namen@ ka kn __lx_cell
        let c:LxCell in
            pn if l.name@ l.namen@ pa pn __lx_part_name c.namen! c.name! end
            l c.read! c
        end
    end
end

#__lx_read [* | l:LxLocal] -> [*]
# NAME: what it holds, or its address, on the stack.
word __lx_read
    let l:LxLocal in
        l __lx_str? if
            l ".ptr" "ptr" __lx_named __lx_push l ".len" "int" __lx_named __lx_push
            l LU_READ __lx_use ret
        end
        l.kind@ l.kindn@ __lx_tuple? if "the kind of % has more cells than one" __lx_lose l LU_READ __lx_use ret end
        l.how@ LX_WITH == if
            "" "ptr" __lx_cell
            let c:LxCell in l c.of! c __lx_push end
            # (an @ the selection leaves out reads what is on the stack)
            l __lx_k @ __lx_next "@" __lx_is? __lx_k @ __lx_s1 @ != and if LU_AT else LU_ADDR end __lx_use ret
        end
        l "" l.kind@ l.kindn@ __lx_named __lx_push
        l LU_READ __lx_use
    end
end

#__lx_kind_of! [*, l:LxLocal | c:LxCell] -> [*]
# The local holds the cell: its kind the cell's when it has none (not a 0's,
# which goes for an address too, nor that of a number that may be a float's
# bits).
word __lx_kind_of!
    let l:LxLocal c:LxCell in
        l.kindn@ 0 == if c.kind@ l.kind! c.kindn@ l.kindn! end
        c.lit?@ l.kindn@ and if l.kind@ l.kindn@ "int" streq c.lit@ 0 == c.lit@ abs 1 52 shl > or and if 0 l.kindn! end end
    end
end

#__lx_bind [*, l:LxLocal, part:ptr | part_len:int] -> [*]
# The top cell taken into it.
word __lx_bind
    let l:LxLocal pa pn in
        "" "" __lx_take
        let c:LxCell in
            pn if ret end
            __lx_in @ c.boundn@ 0 == and if l.name@ c.bound! l.namen@ c.boundn! end
            l c __lx_kind_of!
            l.kindn@ c.wkindn@ 0 == and if l.kind@ c.wkind! l.kindn@ c.wkindn! end
        end
    end
end

#__lx_bind_str [* | l:LxLocal] -> [*]
# The top two cells taken into a str.
word __lx_bind_str
    let l:LxLocal in
        "" "int" __lx_take "" "ptr" __lx_take
        let n:LxCell p:LxCell in
            __lx_in @ if
                n.boundn@ 0 == p.boundn@ 0 == and if
                    l.name@ l.namen@ ".len" __lx_part_name n.boundn! n.bound!
                    l.name@ l.namen@ ".ptr" __lx_part_name p.boundn! p.bound!
                end
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Blocks
# ---------------------------------------------------------------------------

#__lx_enter [*, kind:int | open:int] -> [* | up:LxPart]
# A branch of the block that token OPEN starts; the one around it.
word __lx_enter
    __lx_part @
    let kind open up in
        LxPart.size __lx_new
        let p:LxPart in up p.up! kind p.kind! open p.open! -1 p.close! p __lx_part! end
        up
    end
end

#__lx_leave [* | up:LxPart] -> [*]
# Out of the block, whose last token is the one the walk is at.
word __lx_leave
    let up:LxPart in
        __lx_parts @
        let ps in
            __lx_part @ LxPart.open@
            let open in
                __lx_k @ open - 0 max for i in
                    ps open i + 1 + __lx_from @ - 8 * + @
                    let p:LxPart in
                        p if p.open@ open == if __lx_k @ p.close! end end
                    end
                end
            end
        end
        up __lx_part!
    end
end

#__lx_mark [*] -> [*]
# The token the walk is at: its branch noted, the selection's ends seen.
word __lx_mark
    __lx_part @ __lx_parts @ __lx_k @ __lx_from @ - 8 * + swap !
    __lx_k @ __lx_s0 @ == if
        1 __lx_in! __lx_st @ __lx_snap0! __lx_rs @ da_len __lx_rbase!
        __lx_st @ if __lx_st @ LxNode.depth@ else 0 end __lx_low!
    end
    __lx_in @ __lx_k @ __lx_s1 @ > and if
        0 __lx_in! __lx_st @ __lx_snap1!
        __lx_rs @ da_len __lx_rbase @ != if __lx_s1 @ "the selection does not leave the return stack as it found it" __lx_cannot end
    end
end

#__lx_step_to [* | i:int] -> [*]
# On to token i, each one on the way marked.
word __lx_step_to
    let i in
        while __lx_k @ i < __lx_k @ __lx_to @ < and do __lx_k @ 1 + __lx_k! __lx_mark end
    end
end

#__lx_expect [*, word:ptr | len:int] -> [* | ok:flag]
# Past the word that ends a branch; when it is another one, or the text's
# end, the blocks are not understood.
word __lx_expect
    let a n in
        __lx_k @ __lx_to @ < if __lx_k @ a n __lx_is? else 0 end if 1 ret end
        __lx_odd @ 0 < if __lx_k @ __lx_to @ min __lx_odd! end
        __lx_to @ __lx_k! 0
    end
end

#__lx_pass [*] -> [*]
# Past the token the walk is at.
word __lx_pass __lx_k @ 1 + __lx_step_to end

const LX_ELIF 1         # __lx_run's modes: the code between an elif and its if
const LX_CLAUSE 2       # a match's clause, or its guard

#__lx_stop? [* | mode:int] -> [* | flag:flag]
# Whether the token the walk is at ends the code around it.
word __lx_stop?
    let mode in
        __lx_toks @ __lx_k @ 4 ll_tok
        let kind in
            kind LK_PUNCT == if
                __lx_k @ __lx_text drop u8@
                let c in
                    c 93 == c 125 == or c 41 == or if 1 ret end
                    c 91 == mode LX_CLAUSE == and if __lx_f @ __lx_k @ __lx_to @ _ll_clause_end 0 >= ret end
                    0 ret
                end
            end
            kind LK_WORD != if 0 ret end
        end
        __lx_k @ __lx_text
        let a n in
            a n "end again else elif do catch finally endif elsedef" __lx_in? if 1 ret end
            mode LX_ELIF == a n "if" streq and if 1 ret end
            mode LX_CLAUSE == a n "=>" streq and
        end
    end
end

#__lx_run [* | mode:int] -> [*]
# The code from the token the walk is at up to the one that ends it.
word __lx_run
    let mode in
        while __lx_k @ __lx_to @ < if mode __lx_stop? not else 0 end do __lx_token end
    end
end

#__lx_if [*] -> [*]
# The if at the token: its branches, one after another.
word __lx_if
    __lx_k @ 0
    let open out in
        LR_BRANCH open __lx_enter
        let up in
            begin
                "" "" __lx_take drop __lx_st @
                let else_ in
                    up __lx_part! LR_BRANCH open __lx_enter drop
                    __lx_pass 0 __lx_run
                    __lx_k @ "elif" __lx_is? if
                        out __lx_st @ __lx_join out! else_ __lx_st!
                        up __lx_part! LR_BRANCH open __lx_enter drop
                        __lx_pass LX_ELIF __lx_run
                        "if" __lx_expect if continue end break
                    end
                    __lx_k @ "else" __lx_is? if
                        out __lx_st @ __lx_join out! else_ __lx_st!
                        up __lx_part! LR_BRANCH open __lx_enter drop
                        __lx_pass 0 __lx_run
                    else
                        out else_ __lx_join out!
                    end
                    "end" __lx_expect drop break
                end
            again
            out __lx_st @ __lx_join __lx_st!
            up __lx_leave
        end
    end
    __lx_pass
end

#__lx_loop_body [*, open:int, up:LxPart, after:LxNode, end:ptr | end_len:int] -> [*]
# A loop's body, from the token after the one the walk is at to its end; the
# stack after the loop is AFTER, or what its breaks leave.
word __lx_loop_body
    __lx_brk @ __lx_loop @
    let open up after ea en brk loop in
        0 __lx_brk! __lx_part @ __lx_loop!
        __lx_pass 0 __lx_run
        ea en __lx_expect drop
        # (a turn leaves the stack as it found it)
        after __lx_st @ and if after __lx_st @ __lx_join after! end
        after __lx_brk @ __lx_join __lx_st!
        brk __lx_brk! loop __lx_loop!
        up __lx_leave
    end
end

#__lx_while [*] -> [*]
word __lx_while
    __lx_k @ dup LR_LOOP swap __lx_enter
    let open up in
        # (a break in the condition is the loop's)
        __lx_loop @ __lx_part @ __lx_loop!
        __lx_pass 0 __lx_run __lx_loop!
        "do" __lx_expect not if up __lx_part! ret end
        "" "" __lx_take drop
        up __lx_part! LR_LOOP open __lx_enter drop
        open up __lx_st @ "end" __lx_loop_body
    end
    __lx_pass
end

#__lx_for [*] -> [*]
# The for, upto, range or foreach at the token.
word __lx_for
    __lx_k @ dup __lx_text __lx_scope @ da_len __lx_rs @ da_len
    let open a n scope rs in
        # (foreach_gen's generator stays below the values)
        a n "for upto range" __lx_in? if "n" "int" __lx_take drop
        elif a n "foreach_gen" streq not if "list" "ptr" __lx_take drop end
        a n "range" streq if "from" "int" __lx_take drop end
        LR_HEAD open __lx_enter
        let up in
            open __lx_next
            let i in
                a n "foreachwith" streq i __lx_next "in" __lx_is? or
                let named in
                    named if
                        i __lx_text a n "foreachwith" streq if LX_WITH else LX_INDEX end i 1 + __lx_local
                        let l:LxLocal in a n "for upto range" __lx_in? if "int" l.kindn! l.kind! end end
                        a n "foreachwith" streq if i else i __lx_next end __lx_step_to
                    end
                    __lx_rs @ named a n "for" streq or if LX_R_LOOP else LX_R_FRAME end da_push __lx_rs!
                    __lx_st @
                    named not if
                        a n "upto" streq a n "range" streq or if "i" "int" __lx_cell __lx_push
                        elif a n "strlist_foreach" streq if "addr" "ptr" __lx_cell __lx_push "len" "int" __lx_cell __lx_push
                        elif a n "for" streq not if "x" "" __lx_cell __lx_push
                        end
                    end
                    let after in
                        up __lx_part! LR_LOOP open __lx_enter drop
                        open up after "end" __lx_loop_body
                    end
                end
            end
        end
        __lx_rs @ rs da_truncate __lx_rs!
        scope __lx_unscope
    end
    __lx_pass
end

#__lx_begin [*] -> [*]
word __lx_begin
    __lx_k @ dup LR_LOOP swap __lx_enter
    let open up in open up 0 "again" __lx_loop_body end
    __lx_pass
end

#__lx_let [*] -> [*]
# The let or with at the token, and its body.
word __lx_let
    __lx_k @ dup "with" __lx_is? if LX_WITH else LX_LET end
    __lx_scope @ da_len __lx_rs @ da_len 8 da_new
    let open how scope rs names in
        LR_HEAD open __lx_enter
        let up in
            __lx_k @ __lx_next
            let i in
                while i __lx_to @ < if i "in" __lx_is? not else 0 end do
                    names i __lx_text how i __lx_local da_push names!
                    i __lx_next i!
                end
                # (the last name takes the top)
                names da_len for j in
                    names names da_len 1 - j - da_get
                    dup __lx_str? if __lx_bind_str else "" __lx_bind end
                end
                i __lx_step_to
                names da_len for j in names j da_get i LxLocal.from! end
            end
            names da_free
            __lx_rs @ LX_R_FRAME da_push __lx_rs!
            up __lx_part! LR_LET open __lx_enter drop
            __lx_pass 0 __lx_run "end" __lx_expect drop
            __lx_rs @ rs da_truncate __lx_rs!
            up __lx_leave
        end
        scope __lx_unscope
    end
    __lx_pass
end

#__lx_named_str [* | l:LxLocal] -> [*]
# The local is a str.
word __lx_named_str
    let l:LxLocal in
        l.namen@ 4 + __lx_new let p in
            p l.name@ l.namen@ memcpy 2drop
            p l.namen@ + ":str" memcpy 2drop
            p l.note! l.namen@ 4 + l.noten!
        end
        "str" l.kindn! l.kind!
    end
end

#__lx_match [*] -> [*]
# The match at the token: each clause from the stack without the value.
word __lx_match
    __lx_k @ __lx_st @ 0 __lx_scope @ da_len 0 0 0
    let open before out scope dflt text name in
        __lx_toks @ open __lx_next __lx_next 4 ll_tok LK_STRING == text!
        text if 2 else 1 end for "" "" __lx_take drop end
        __lx_st @
        let after in
            LR_HEAD open __lx_enter
            let up in
                __lx_pass
                while __lx_k @ __lx_to @ < if __lx_k @ "[" __lx_is? if __lx_f @ __lx_k @ __lx_to @ _ll_clause_end 0 >= else __lx_toks @ __lx_k @ 4 ll_tok LK_COMMENT == end else 0 end do
                    __lx_toks @ __lx_k @ 4 ll_tok LK_COMMENT == if __lx_pass continue end
                    # (its [ is the end of the clause before)
                    up __lx_part! LR_HEAD open __lx_enter drop
                    __lx_f @ __lx_k @ __lx_to @ _ll_clause_end __lx_k @ 1 +
                    let e i in
                        i "_" __lx_is? if 1 dflt! end
                        # ([Shape.rect w h]: the case's fields)
                        i __lx_text 46 index_of_byte 0 > i 1 + "|" __lx_is? not and i __lx_word? and if
                            e i - 1 - 0 max for k in i 1 + k + __lx_text LX_LET e __lx_local drop end
                        else
                            # ([30..37 c]: the value)
                            __lx_f @ i 1 - __lx_to @ _ll_clause_name name!
                            name 0 > if
                                name __lx_text LX_LET e __lx_local
                                let l:LxLocal in text l.kindn@ 0 == and if l __lx_named_str end end
                            end
                        end
                        e 1 + __lx_step_to
                    end
                    __lx_k @ "when" __lx_is? if
                        name 0 > if after else before end __lx_st! up __lx_part! LR_BRANCH open __lx_enter drop
                        __lx_pass LX_CLAUSE __lx_run
                        "=>" __lx_expect not if break end
                    end
                    after __lx_st!
                    up __lx_part! LR_BRANCH open __lx_enter drop
                    __lx_pass LX_CLAUSE __lx_run
                    out __lx_st @ __lx_join out!
                    scope __lx_unscope
                end
                "end" __lx_expect drop
                # (no default: one of its clauses is taken when what they leave says so)
                dflt not out and if
                    out LxNode.depth@ after if after LxNode.depth@ else -1 end == if out after __lx_join out! end
                end
                out 0 == dflt not and if after out! end
                out __lx_st!
                up __lx_leave
            end
        end
    end
    __lx_pass
end

#__lx_defer [*] -> [*]
word __lx_defer
    __lx_k @ __lx_st @ __lx_rs @ da_len
    let open st rs in
        __lx_in @ if open "a % runs when the word it is in ends" __lx_cannot end
        LR_DEFER open __lx_enter
        let up in
            __lx_unknown __lx_st!
            __lx_pass 0 __lx_run "end" __lx_expect drop
            up __lx_leave
        end
        __lx_rs @ rs da_truncate __lx_rs!
        st __lx_st!
    end
    __lx_pass
end

#__lx_and_if [*] -> [*]
# The and-if or or-if at the token: its body, or the cell it leaves without.
word __lx_and_if
    "" "" __lx_take drop __lx_st @
    LR_BRANCH __lx_k @ __lx_enter
    let without up in
        __lx_pass 0 __lx_run
        __lx_st @ let with_ in
            without __lx_st! "" "int" __lx_cell __lx_push
            with_ __lx_st @ __lx_join __lx_st!
        end
        "end" __lx_expect drop
        up __lx_leave
    end
    __lx_pass
end

#__lx_arena [*] -> [*]
# The arena-scope or task-group at the token.
word __lx_arena
    LR_LET __lx_k @ __lx_enter
    __lx_rs @ da_len
    let up rs in
        __lx_rs @ LX_R_FRAME da_push __lx_rs!
        __lx_pass 0 __lx_run "end" __lx_expect drop
        __lx_rs @ rs da_truncate __lx_rs!
        up __lx_leave
    end
    __lx_pass
end

#__lx_try [*] -> [*]
# The try at the token, its catch and its finally.
word __lx_try
    __lx_k @ __lx_st @ 0
    let open before out in
        LR_TRY open __lx_enter
        let up in
            __lx_pass 0 __lx_run
            __lx_k @ "catch" __lx_is? if
                out __lx_st @ __lx_join out! before __lx_st! 0 before!
                "err" "" __lx_cell __lx_push
                up __lx_part! LR_TRY open __lx_enter drop
                __lx_pass 0 __lx_run
            end
            __lx_k @ "finally" __lx_is? if
                out __lx_st @ __lx_join __lx_st! 0 out! 0 before!
                up __lx_part! LR_TRY open __lx_enter drop
                __lx_pass 0 __lx_run
            end
            "end" __lx_expect drop
            out __lx_st @ __lx_join before __lx_join __lx_st!
            up __lx_leave
        end
    end
    __lx_pass
end

#__lx_ifdef [*] -> [*]
# The ifdef or ifndef at the token, up to its endif.
word __lx_ifdef
    __lx_k @ __lx_st @
    let open before in
        LR_IFDEF open __lx_enter
        let up in
            __lx_k @ 1 + __lx_step_to
            __lx_pass 0 __lx_run
            __lx_k @ "elsedef" __lx_is? if
                __lx_st @ before __lx_st! __lx_pass 0 __lx_run
                __lx_st @ __lx_join __lx_st!
            else before __lx_st @ __lx_join __lx_st! end
            "endif" __lx_expect drop
            up __lx_leave
        end
    end
    __lx_pass
end

#__lx_list [*, open:int, close:ptr | len:int] -> [*]
# A list's values, from its bracket: one cell, its address.
word __lx_list
    let open ca cn in
        __lx_st @ LR_LIST open __lx_enter
        let st up in
            __lx_pass 0 __lx_run ca cn __lx_expect drop
            up __lx_leave
            st if
                __lx_st @
                let e:LxNode in
                    e if e.gen@ st LxNode.gen@ != e.depth@ st LxNode.depth@ < or if "the values of the list at % are not known" __lx_lose else st __lx_st! end end
                end
            end
        end
        "list" "ptr" __lx_cell __lx_push
    end
    __lx_pass
end

#__lx_parens [* | open:int] -> [* | close:int]
# The ) that closes the parenthesis at the token.
word __lx_parens
    let i in
        0
        while i __lx_to @ < do
            i "(" __lx_is? if 1 + end
            i ")" __lx_is? if 1 - dup 0 == if drop i ret end end
            i 1 + i!
        end
        drop __lx_to @
    end
end

#__lx_quot [*] -> [*]
# The q( ... ) at the token: a cell; the names before its | are copied.
word __lx_quot
    __lx_k @ LR_HEAD over __lx_enter
    let open up in
        open 1 + __lx_parens open 2 +
        let e i in
            # (NAMES |)
            i
            while dup e < if dup __lx_word? if dup "|" __lx_is? not else 0 end else 0 end do 1 + end
            let bar in
                bar "|" __lx_is? if
                    bar i - for k in
                        i k + __lx_text __lx_find
                        let l:LxLocal in l if i k + __lx_step_to l LU_QUOT __lx_use end end
                    end
                end
            end
            e __lx_step_to
        end
        up __lx_leave
        "q" "ptr" __lx_cell __lx_push
    end
    __lx_pass
end

# ---------------------------------------------------------------------------
#  A token's work
# ---------------------------------------------------------------------------

#__lx_shuffle [*, name:ptr | name_len:int] -> [* | done:flag]
# The stack words: the same cells, in another order.
word __lx_shuffle
    let a n in
        a n "dup" streq if __lx_pop dup __lx_push __lx_push 1 ret end
        a n "drop ignore" __lx_in? if __lx_pop drop 1 ret end
        a n "2drop" streq if __lx_pop drop __lx_pop drop 1 ret end
        a n "swap over nip tuck 2dup" __lx_in? if
            __lx_pop __lx_pop
            let y x in
                a n "swap" streq if y __lx_push x __lx_push
                elif a n "over" streq if x __lx_push y __lx_push x __lx_push
                elif a n "nip" streq if y __lx_push
                elif a n "tuck" streq if y __lx_push x __lx_push y __lx_push
                else x __lx_push y __lx_push x __lx_push y __lx_push end
            end
            1 ret
        end
        a n "rot -rot 3dup" __lx_in? if
            __lx_pop __lx_pop __lx_pop
            let z y x in
                a n "rot" streq if y __lx_push z __lx_push x __lx_push
                elif a n "-rot" streq if z __lx_push x __lx_push y __lx_push
                else 2 for x __lx_push y __lx_push z __lx_push end end
            end
            1 ret
        end
        a n "2swap 2over 4dup" __lx_in? if
            __lx_pop __lx_pop __lx_pop __lx_pop
            let z y x w in
                a n "2swap" streq if y __lx_push z __lx_push w __lx_push x __lx_push
                else
                    w __lx_push x __lx_push y __lx_push z __lx_push
                    w __lx_push x __lx_push
                    a n "4dup" streq if y __lx_push z __lx_push end
                end
            end
            1 ret
        end
        0
    end
end

#__lx_float_bits [* | c:LxCell] -> [*]
# An operator takes the cell and a float: a number written there is taken as
# the float's bits, which one that a word leaves is not.
word __lx_float_bits
    let c:LxCell in
        c.num@ if
            c.num_at@ __lx_s0 @ >= c.num_at@ __lx_s1 @ <= and
            __lx_k @ __lx_s0 @ >= __lx_k @ __lx_s1 @ <= and
            != if c.num_at@ "% goes with a float by its bits, so it stays with the operator that takes it" __lx_cannot end
        end
    end
end

#__lx_arith [*, name:ptr | name_len:int] -> [* | done:flag]
# The operators, whose result has a kind their operands say.
word __lx_arith
    let a n in
        a n "+ - * / % min max == != < > <= >=" __lx_in? not if 0 ret end
        "" "" __lx_take "" "" __lx_take
        let y:LxCell x:LxCell in
            x __lx_float? y __lx_float? or if
                # (a value that goes with a float is one)
                x.kindn@ 0 == if "float" x.wkindn! x.wkind! end
                y.kindn@ 0 == if "float" y.wkindn! y.wkind! end
                x __lx_float_bits y __lx_float_bits
                a n "== != < > <= >=" __lx_in? if "flag" "flag" else "" "float" end __lx_cell __lx_push 1 ret
            end
            a n "== != < > <= >=" __lx_in? if y.lit?@ y.lit@ 0 == and if __lx_k @ x.tested! end "flag" "flag" __lx_cell __lx_push 1 ret end
            a n "+ -" __lx_in? if
                x.kindn@ 0 == y.kindn@ 0 == or if ""
                else
                    # (an address and an offset; two addresses: their distance)
                    x __lx_int? y __lx_int? and if "int"
                    elif x __lx_int? if y.kind@ y.kindn@ "ptr" streq if "ptr" else "" end
                    elif x.kind@ x.kindn@ "ptr" streq if y __lx_int? if "ptr" else "int" end
                    else ""
                    end
                end
            else
                x __lx_int? y __lx_int? and if "int" else "" end
            end
            let ka kn in "" ka kn __lx_cell __lx_push end
        end
        1
    end
end

#__lx_memory [*, name:ptr | name_len:int] -> [* | done:flag]
# @, ! and +! on a local's address are the local's own.
word __lx_memory
    let a n in
        a n "@" streq if
            __lx_pop
            let c:LxCell in
                c.of@
                let l:LxLocal in
                    l if l "" l.kind@ l.kindn@ __lx_named __lx_push 1 ret end
                end
                c.wkindn@ 0 == if "ptr" c.wkindn! c.wkind! end
                # (g_x @: x)
                c.name@ c.namen@ 2dup "g_" starts_with? if 2 - swap 2 + swap end
                "" __lx_cell __lx_push
            end
            1 ret
        end
        a n "!" streq a n "+!" streq or if
            "" "" __lx_take __lx_pop
            let x:LxCell c:LxCell in
                c.of@ if c.of@ LU_STORE __lx_use c.of@ x __lx_kind_of! else c.wkindn@ 0 == if "ptr" c.wkindn! c.wkind! end end
            end
            1 ret
        end
        0
    end
end

#__lx_format [*, addr:ptr | len:int] -> [* | n:int]
# The cells a printf format takes (its text as written), -1 with a %v.
word __lx_format
    0 0
    let a n i cells in
        while i n < do
            a i + u8@ 37 == if
                i 1 + i!
                while i n < if a i + u8@ let c in c is_digit? "-+ #.*lhzjt" c index_of_byte 0 >= or end else 0 end do
                    a i + u8@ 42 == if cells 1 + cells! end
                    i 1 + i!
                end
                i n < if
                    a i + u8@
                    let c in
                        c 118 == if -1 ret end
                        c 115 == if cells 2 + cells!
                        elif "diuxXobpcfegFEG" c index_of_byte 0 >= if cells 1 + cells! end
                    end
                end
            end
            i 1 + i!
        end
        cells
    end
end

#__lx_rstack [*, name:ptr | name_len:int] -> [* | done:flag]
# The return stack's words; in the selection they reach only what it put there.
word __lx_rstack
    let a n in
        a n ">r r> r@ rdrop rswap rpick" __lx_in? not if 0 ret end
        __lx_rs @ da_len dup if __lx_rs @ da_last else 0 end
        let len top in
            __lx_in @ if len __lx_rbase @ <= else 0 end
            let out in
                a n ">r" streq if "" "" __lx_take drop __lx_rs @ LX_R_CELL da_push __lx_rs! 1 ret end
                a n "r@" streq if
                    out top LX_R_FRAME == __lx_in @ and or if __lx_k @ "% reads the return stack of the code around the selection" __lx_cannot end
                    "" "" __lx_cell
                    let c:LxCell in top LX_R_LOOP == if "i" c.namen! c.name! "int" c.kindn! c.kind! end c __lx_push end
                    1 ret
                end
                a n "r>" streq a n "rdrop" streq or if
                    out top LX_R_CELL != __lx_in @ and or if __lx_k @ "% takes from the return stack what the selection did not put there" __lx_cannot
                    elif top LX_R_CELL == if __lx_rs @ len 1 - da_truncate __lx_rs! end
                    a n "r>" streq if "" "" __lx_cell __lx_push end
                    1 ret
                end
                __lx_in @ if __lx_k @ "% uses the return stack" __lx_cannot end
                a n "rpick" streq if __lx_pop drop "" "" __lx_cell __lx_push end
            end
        end
        1
    end
end

#__lx_counted [*, name:ptr | name_len:int] -> [* | done:flag]
# The words whose work the literal before them says: pick, syscall,
# loop-index.
word __lx_counted
    let a n in
        a n "pick syscall loop-index" __lx_in? not if 0 ret end
        __lx_pop
        let c:LxCell in
            c.lit?@ not __lx_st @ 0 != and if "how far % reaches is not known: there is no number right before it" __lx_lose
            elif a n "pick" streq if
                c.lit@ __lx_peek dup if __lx_push else drop "" "" __lx_cell __lx_push end 1 ret
            elif a n "syscall" streq if
                __lx_pop
                let m:LxCell in
                    m.lit?@ not __lx_st @ 0 != and if "how many cells % takes is not known: there is no number before it" __lx_lose
                    else m.lit@ 0 max 6 min for "" "" __lx_take drop end end
                end
                "result" "" __lx_cell __lx_push 1 ret
            else
                # (the loops of the selection around it)
                __lx_in @ if
                    0 __lx_rbase @
                    let loops i in
                        while i __lx_rs @ da_len < do __lx_rs @ i da_get LX_R_LOOP == if loops 1 + loops! end i 1 + i! end
                        c.lit@ loops >= if __lx_k @ "% reads the index of a loop around the selection" __lx_cannot end
                    end
                end
            end
        end
        "i" "int" __lx_cell __lx_push
        1
    end
end

#__lx_leaving [*, name:ptr | name_len:int] -> [* | done:flag]
# ret, break and continue, and their kin.
word __lx_leaving
    let a n in
        # (in compile-time code exit leaves the word too)
        a n "ret" streq a n "exit" streq __lx_ct @ and or if
            __lx_in @ if __lx_rets @ 0 < if __lx_k @ __lx_rets! end __lx_st @ __lx_retst! end
            __lx_in @ not if __lx_returned end
            0 __lx_st! 1 ret
        end
        a n "?ret" streq if
            __lx_in @ __lx_rets @ 0 < and if __lx_k @ __lx_rets! end
            1 ret
        end
        a n "?fail" streq if __lx_k @ 1 + __lx_step_to 1 ret end
        a n "break continue" __lx_in? if
            __lx_loop @
            let p:LxPart in
                __lx_in @ if p if p.open@ __lx_s0 @ < else 1 end if __lx_k @ "% leaves a loop that starts before the selection" __lx_cannot end end
                a n "break" streq if __lx_brk @ __lx_st @ __lx_join __lx_brk! end
            end
            0 __lx_st! 1 ret
        end
        a n "goto label jmp" __lx_in? if
            __lx_in @ if __lx_k @ "a jump (%) stays in its word" __lx_cannot end
            a n "jmp" streq if 0 __lx_st! else __lx_k @ 1 + __lx_step_to "the stack after % is not known" __lx_lose end
            1 ret
        end
        0
    end
end

#__lx_is_one [*] -> [*]
# The is? at the token (is.sl): its value for a flag; a local among the
# elements is read.  The elements are no code, as a match's pattern is none.
word __lx_is_one
    LR_HEAD __lx_k @ __lx_enter
    __lx_k @ 2 + __lx_step_to
    __lx_toks @ __lx_k @ 4 ll_tok LK_STRING == if 2 else 1 end for "" "" __lx_take drop end
    while __lx_k @ __lx_to @ < if __lx_k @ "]" __lx_is? not else 0 end do
        __lx_k @ __lx_word? if __lx_k @ __lx_text __lx_find dup if LU_READ __lx_use else drop end end
        __lx_pass
    end
    "flag" "int" __lx_cell __lx_push
    __lx_leave
    __lx_pass
end

#__lx_block [*, name:ptr | name_len:int] -> [* | done:flag]
# The blocks: from the word that opens one to after its end.
word __lx_block
    let a n in
        a n "if" streq if __lx_if 1 ret end
        a n "while" streq if __lx_while 1 ret end
        a n "for upto range foreach foreachwith da_foreach strlist_foreach foreach_gen" __lx_in? a n ".foreach" ends_with? or if __lx_for 1 ret end
        a n "begin" streq if __lx_begin 1 ret end
        a n "let" streq a n "with" streq or if __lx_let 1 ret end
        a n "match" streq if
            # (it tests the tokens that follow)
            __lx_ct @ if __lx_k @ __lx_odd! __lx_to @ __lx_k! else __lx_match end 1 ret
        end
        a n "is?" streq __lx_k @ 1 + "[" __lx_is? and if __lx_is_one 1 ret end
        a n "defer" streq if __lx_defer 1 ret end
        a n "task-group-ms" streq if "ms" "int" __lx_take drop end
        a n "arena-scope task-group task-group-ms" __lx_in? if __lx_arena 1 ret end
        a n "and-if or-if" __lx_in? if __lx_and_if 1 ret end
        a n "ifdef ifndef" __lx_in? if __lx_ifdef 1 ret end
        a n "try" streq if __lx_try 1 ret end
        a n "q" streq __lx_k @ 1 + "(" __lx_is? and if __lx_quot 1 ret end
        0
    end
end

#__lx_field_kind [* | d:int] -> [*, kind:ptr | kind_len:int]
# The kind of what a struct's word S.F@ leaves, from the field's type.
word __lx_field_kind
    let d in
        d ll_def_name + 1 - u8@ 64 != if "" ret end
        d 3 ll_def
        let f in
            f _ll_ftoks f d 4 ll_def ll_tok_index 1 +
            let toks i in
                i toks ll_ntoks >= if "" ret end
                ll_texts @ f strlist_get toks i ll_text
                let a n in
                    # (a field of the struct that this field is: S.v.F@, by its own word V.F@)
                    d ll_def_name ll_texts @ f strlist_get toks i 1 - ll_text a n __lx_inner_field
                    let inner in
                        inner 0 >= if inner __lx_field_kind ret end
                        inner -2 == if "" ret end
                    end
                    a n "f32 f64 float double" __lx_in? if "float" ret end
                    a n "i8 i16 i32 i64 u16 u32 u64 int long short" __lx_in? if "int" ret end
                    a n "u8 byte char" __lx_in? if "byte" ret end
                    a n "ptr flag" __lx_in? if a n ret end
                    n 1 > if a n + 1 - u8@ 42 == else 0 end if a n 1 - __lx_name? if a n 1 - else "ptr" end ret end
                    a n __lx_name? if a n else "" end
                end
            end
        end
    end
end

#__lx_inner_field [*, word:ptr, word_len:int, field:ptr, field_len:int, type:ptr | type_len:int] -> [* | d:int]
# When a struct's word S.FIELD.F@ is for a field of the struct TYPE in it:
# the definition of TYPE.F@ (-2: not found); -1 when it is FIELD's own.
word __lx_inner_field
    let wa wn fa fn ta tn in
        wa wn 46 index_of_byte 1 +
        let at in
            at fn + wn < not if -1 ret end
            wa at + fn fa fn streq wa at + fn + u8@ '.' == and not if -1 ret end
            ta tn wa at + fn + wn at - fn - str_cat
            let a n in a n ll_find a n str_free dup 0 < if drop -2 end end
        end
    end
end

#__lx_item [*, addr:ptr | len:int] -> [*, name:ptr, name_len:int, kind:ptr | kind_len:int]
# An effect's item: NAME or NAME:KIND, or a C parameter (char *s).
word __lx_item
    let a n in
        a n 58 index_of_byte
        let c in
            c 0 >= if a c a c 1 + + n c 1 + - 2dup __lx_name? not if 2drop "" end ret end
        end
        # (a str's two cells)
        a n ".ptr" ends_with? if a n "ptr" ret end
        a n ".len" ends_with? if a n "int" ret end
        a n 32 last_index_of_byte
        let s in
            s 0 < if a n "" ret end
            # (a C function's)
            a n 42 index_of_byte 0 >= if "ptr" elif a s "double" streq a s "float" streq or if "float" else "int" end
            let ka kn in
                a s 1 + + n s 1 + -
                while dup if over u8@ 42 == else 0 end do 1 - swap 1 + swap end
                ka kn
            end
        end
    end
end

#__lx_effect_items [* | d:int] -> [*, ins:ptr, outs:ptr | ok:flag]
# The items of a word's effect, its comment's or its body's: not ok when it
# varies, or has a kind of more cells than one.
word __lx_effect_items
    let d in
        d ll_effect dup 0 == if 2drop __lx_part @ if d __lx_infer else "" end end d ll_def_name _ll_items
        let ins outs ok in
            ok if
                0
                ins strlist_len for i in ins i strlist_get __lx_item __lx_tuple? nip nip or end
                outs strlist_len for i in outs i strlist_get __lx_item __lx_tuple? nip nip or end
                if ins strlist_free outs strlist_free 0 0 0 ret end
            end
            ins outs ok
        end
    end
end

#__lx_call [*, d:int | self:LxLocal] -> [*]
# A call of the definition: what its effect says.  SELF is the let local
# whose field it reads or sets (0: none).
word __lx_call
    let d self:LxLocal in
        d 2 ll_def
        let k in
            k LD_GLOBAL == if d ll_def_name "ptr" __lx_cell __lx_push ret end
        end
        d __lx_effect_items
        let ins outs ok in
            ok not if "what % does to the stack is not known: it has no effect comment, or one that varies" __lx_lose ret end
            ins strlist_len
            let i in
                while i do
                    i 1 - i!
                    i 0 == self 0 != and if break end
                    ins i strlist_get __lx_item __lx_take drop
                end
            end
            outs strlist_len for i in
                outs i strlist_get __lx_item
                let na nn ka kn in
                    na nn __lx_plain? if 0 nn! end
                    kn 0 == if
                        # (an input's name: its kind)
                        ins strlist_len for j in
                            ins j strlist_get __lx_item
                            let ia in_ ja jn in in_ if ia in_ na nn streq if ja ka! jn kn! end end end
                        end
                        kn 0 == if d 2 ll_def LD_FIELD == if d __lx_field_kind kn! ka! end end
                    end
                    d 2 ll_def LD_FIELD == if
                        # (S.F@: F)
                        d ll_def_name
                        let fa fn in
                            fn 1 > if fa fn + 1 - u8@ 64 == else 0 end if
                                fa fn 1 - 2dup 46 last_index_of_byte 1 +
                                let xa xn p in xa p + na! xn p - nn! end
                            end
                        end
                    end
                    na nn ka kn __lx_cell __lx_push
                end
            end
            ins strlist_free outs strlist_free
        end
    end
end

#__lx_formatted [* | d:int] -> [* | done:flag]
# A call of a word that takes a printf format: the format right before it
# says how many cells.
word __lx_formatted
    let d in
        d ll_effect 2dup "args ..." index_of
        let ea en p in
            p 0 < if 0 ret end
            __lx_k @ __lx_prev
            let s in
                s 0 < if 0 ret end
                __lx_toks @ s 4 ll_tok LK_STRING != if 0 ret end
                s __lx_text __lx_format
                let cells in
                    cells 0 < if "how many cells the %v's of the format before % take is not known" __lx_lose 1 ret end
                    # (the format, and what is before the arguments)
                    "" "" __lx_take drop "" "" __lx_take drop
                    cells for "" "" __lx_take drop end
                    ea p 44 count_byte 1 - 0 max for "" "ptr" __lx_take drop end
                    # (its outputs, in a string that stays)
                    "[] -> [" ea en "] -> [" index_of 6 + let o in ea o + en o - end __lx_part_name
                    "" _ll_items
                    let ins outs ok in
                        ok if
                            outs strlist_len for i in outs i strlist_get __lx_item __lx_cell __lx_push end
                            ins strlist_free outs strlist_free
                        end
                    end
                end
            end
        end
        1
    end
end

#__lx_syscall [*, d:int, name:ptr | name_len:int] -> [* | done:flag]
# linux.sl's syscall.NAME: as many cells as syscall.NAME.argc says.
word __lx_syscall
    let d a n in
        a n "syscall." starts_with? d 2 ll_def LD_MACRO == and not if 0 ret end
        a n ".argc" __lx_part_name ll_find
        let c in
            c 0 < if 0 ret end
            __lx_st @ c __lx_const __lx_st @ LxNode.cell@ swap __lx_st!
            let k:LxCell in k.lit@ for "" "" __lx_take drop end end
        end
        "result" "" __lx_cell __lx_push
        1
    end
end

#__lx_literal [*, kind:ptr, kind_len:int, value:int | known:flag] -> [*]
word __lx_literal
    let ka kn v k in
        "" ka kn __lx_cell
        let c:LxCell in v c.lit! k c.lit?! ka kn "int" streq c.num! __lx_k @ c.num_at! c __lx_push end
    end
end

#__lx_const [* | d:int] -> [*]
# A const: the literal after its name.
word __lx_const
    let d in
        d 3 ll_def
        let f in
            f _ll_ftoks f d 4 ll_def ll_tok_index 1 +
            let toks i in
                i toks ll_ntoks >= if "" "" __lx_cell __lx_push ret end
                toks i 4 ll_tok LK_STRING == if "" "ptr" __lx_cell __lx_push "" "int" __lx_cell __lx_push ret end
                ll_texts @ f strlist_get toks i ll_text
                let a n in
                    a n parse_int
                    let v ok in
                        ok if "int" v 1
                        elif toks i 4 ll_tok LK_CHAR == if "int" 0 0
                        elif a n _ll_number? if "float" 0 0
                        else "" 0 0 end
                    end
                    __lx_literal
                end
            end
        end
    end
end

#__lx_name [*, name:ptr | name_len:int] -> [* | done:flag]
# A word that names a local, one of its parts, or sets it.
word __lx_name
    let a n in
        n 1 > if a u8@ '&' == else 0 end if
            a 1 + n 1 - __lx_find
            let l:LxLocal in
                l 0 == if 0 ret end
                l.how@ LX_WITH == if l __lx_read 1 ret end
                1 l.esc! l LU_PTR __lx_use
                "" "ptr" __lx_cell
                let c:LxCell in l c.of! c __lx_push end
                1 ret
            end
        end
        a n __lx_find
        let l:LxLocal in l if l __lx_read 1 ret end end
        a n ll_local_set for cut in
            a n 1 - cut - __lx_find
            let l:LxLocal in
                l if l.how@ LX_LET == else 0 end if
                    l __lx_str? if "" "" __lx_take drop "" "" __lx_take drop
                    else "" "" __lx_take cut if drop else l swap __lx_kind_of! end end
                    l cut if LU_ADD else LU_SET end __lx_use 1 ret
                end
            end
        end
        a n ll_find 0 >= if 0 ret end
        a n 46 _ll_cut
        let ba bn in
            bn n == bn 0 == or if 0 ret end
            ba bn __lx_find
            let l:LxLocal in
                l 0 == if 0 ret end
                l __lx_str? if
                    a bn + n bn - 2dup ".ptr" streq -rot ".len" streq or not if 0 ret end
                    l a bn + n bn - 2dup ".ptr" streq if "ptr" else "int" end __lx_named __lx_push
                    l LU_FIELD __lx_use 1 ret
                end
                l.kindn@ 0 == if 0 ret end
                l.kind@ l.kindn@ a bn + n bn - ll_field_find
                let d in
                    d 0 < if 0 ret end
                    d l __lx_call l LU_FIELD __lx_use
                end
            end
        end
        1
    end
end

#__lx_leaves? [* | d:int] -> [* | flag:flag]
# Whether the word does not come back.
word __lx_leaves?
    let d in
        d 2 ll_def LD_WORD == d 2 ll_def LD_ASM == or not if 0 ret end
        d ll_def_name "exit die abort abort_msg dief throw" __lx_in? if 1 ret end
        d 2 ll_def LD_WORD != if 0 ret end
        d 3 ll_def d ll_body nip 1 + "noreturn" _ll_tok_is?
    end
end

#__lx_as [*] -> [*]
# as KIND: the top cell is of the kind.
word __lx_as
    __lx_k @ 1 + __lx_step_to
    __lx_k @ __lx_text
    let a n in
        a n "str" streq if ret end
        a n __lx_tuple? if "the kind % has more cells than one" __lx_lose ret end
        __lx_pop
        let c:LxCell in
            c.name@ c.namen@ a n __lx_cell
            let x:LxCell in c.of@ x.of! x __lx_push end
        end
    end
end

#__lx_word [*] -> [*]
# The word at the token (no block's).
word __lx_word
    __lx_k @ __lx_text
    let a n in
        a n __lx_name if ret end
        a n _ll_number? if
            a n parse_int
            let v ok in
                ok if "int" v 1 __lx_literal
                elif a n 46 index_of_byte 0 >= a n 101 index_of_byte 0 >= or if "float" 0 0 __lx_literal
                else "int" 0 0 __lx_literal end
            end
            ret
        end
        a n __lx_shuffle if ret end
        a n __lx_memory if ret end
        a n __lx_rstack if ret end
        a n __lx_counted if ret end
        a n __lx_leaving if ret end
        a n "as" streq if __lx_as ret end
        a n __lx_arith if ret end
        n 1 > if a u8@ 38 == else 0 end if "" "ptr" __lx_cell __lx_push ret end
        a n ll_find
        let d in
            d 0 < if
                # (a global's words)
                a n ll_global_part let g in
                    g if
                        a g 2dup "g_" starts_with? if 2 - swap 2 + swap end ""
                        a n + 1 - u8@ '@' == if __lx_cell __lx_push else __lx_take drop end ret
                    end
                end
                "% is not a word that is known here" __lx_lose ret
            end
            d a n __lx_syscall if ret end
            d 2 ll_def LD_CONST == if d ll_effect nip 0 == if d __lx_const ret end end
            d __lx_formatted not if d 0 __lx_call end
            d __lx_leaves? if 0 __lx_st! end
        end
    end
end

#__lx_token [*] -> [*]
# The token the walk is at, and the block it opens.
word __lx_token
    __lx_toks @ __lx_k @ 4 ll_tok
    match
        [LK_COMMENT] =>
        [LK_STRING] =>
            __lx_ct @ if "text" "" __lx_cell __lx_push __lx_pass ret end
            "" "ptr" __lx_cell
            let c:LxCell in "addr" c.wantn! c.want! c __lx_push end
            "" "int" __lx_cell
            let c:LxCell in "len" c.wantn! c.want! c __lx_push end
        [LK_CHAR] => "int" 0 0 __lx_literal
        [LK_PUNCT] =>
            __lx_k @ "[" __lx_is? if __lx_k @ "]" __lx_list ret end
            __lx_k @ "{" __lx_is? if __lx_k @ "}" __lx_list ret end
            __lx_k @ "(" __lx_is? if
                __lx_k @ __lx_parens __lx_step_to
                "what the parentheses at % stand for is not known" __lx_lose
            else "the stack after % is not known" __lx_lose end
        [LK_WORD] =>
            __lx_k @ __lx_text __lx_block if ret end
            __lx_word
        [_] => "the stack after % is not known" __lx_lose
    end
    __lx_pass
end

# ---------------------------------------------------------------------------
#  The walk
# ---------------------------------------------------------------------------

#__lx_mods [* | d:int] -> [* | bits:int]
# The word's modifiers that the new word has too: 1 inline, 2 compile-only,
# 4 wrapping.
word __lx_mods
    let d in
        0 d __lx_def_tok 1 -
        let k i in
            while i __lx_word? if i __lx_text "inline preserve" __lx_in? else 0 end do
                i "inline" __lx_is? if k 1 bor k! end
                i 1 - i!
            end
            d ll_body nip 1 + i!
            while i __lx_word? if i __lx_text "inline immediate compile-only wrapping must-use pure noinline takes-format returns-twice runtime-only noreturn" __lx_in? else 0 end do
                i "inline" __lx_is? if k 1 bor k! end
                i "immediate" __lx_is? i "compile-only" __lx_is? or if k 2 bor k! end
                i "wrapping" __lx_is? if k 4 bor k! end
                i 1 + i!
            end
            k
        end
    end
end

#__lx_def_tok [* | d:int] -> [* | i:int]
# The token that defines d (its `word`), in its file.
word __lx_def_tok let d in d 3 ll_def d 5 ll_def ll_tok_index end end

#__lx_walk_end [*] -> [*]
# Gives back what a walk made.
word __lx_walk_end
    __lx_ar @ 0 == if ret end
    __lx_locals @ da_len for i in __lx_locals @ i da_get LxLocal.uses@ da_free end
    __lx_locals @ da_free __lx_scope @ da_free __lx_rs @ da_free
    __lx_ar @ arena_free 0 __lx_ar!
    __lx_bad @ if __lx_bad @ __lx_badn @ str_free 0 __lx_bad! end
end

#__lx_walk [*, d:int, s0:int | s1:int] -> [*]
# Goes through the word's body, the selection its tokens s0 to s1.
word __lx_walk
    __lx_s1! __lx_s0!
    let d in
        __lx_walk_end
        65536 arena_new __lx_ar!
        d __lx_d!
        d ll_body __lx_to! dup __lx_from! __lx_k!
        8 da_new __lx_locals! 8 da_new __lx_scope! 8 da_new __lx_rs!
        0 __lx_gens! 0 __lx_brk! 0 __lx_loop! -1 __lx_odd! 0 __lx_in! 0 __lx_snap0! 0 __lx_snap1!
        0 __lx_low! 0 __lx_rbase! -1 __lx_rets! 0 __lx_retst! 0 __lx_part! 0 __lx_bad!
        d __lx_mods 2 band __lx_ct!
        __lx_to @ __lx_from @ - 2 + 8 * __lx_new __lx_parts!
        # (what its comment says it takes, above cells nothing is known of)
        __lx_unknown __lx_st!
        d __lx_effect_items
        let ins outs ok in
            ok if
                ins strlist_len for i in ins i strlist_get __lx_item __lx_cell __lx_push end
                ins strlist_free outs strlist_free
            end
        end
        LR_BODY -1 __lx_enter drop __lx_part @ __lx_to @ LxPart.close!
        __lx_mark
        0 __lx_run
        __lx_in @ not __lx_st @ 0 != and if __lx_returned end
        __lx_k @ __lx_to @ < __lx_odd @ 0 < and if __lx_k @ __lx_odd! end
    end
end

#__lx_state [*] -> [* | cells:ptr]
# The cells of a walk.
word __lx_state
    32 da_new
    __lx_ar da_push __lx_f da_push __lx_a da_push __lx_n da_push __lx_toks da_push __lx_k da_push
    __lx_to da_push __lx_from da_push __lx_st da_push __lx_gens da_push __lx_locals da_push
    __lx_scope da_push __lx_part da_push __lx_parts da_push __lx_brk da_push __lx_loop da_push
    __lx_rs da_push __lx_odd da_push __lx_s0 da_push __lx_s1 da_push __lx_in da_push
    __lx_snap0 da_push __lx_snap1 da_push __lx_low da_push __lx_rbase da_push __lx_bad da_push
    __lx_d da_push __lx_badn da_push __lx_rets da_push __lx_retst da_push __lx_ct da_push
end

#__lx_inferred [* | d:int] -> [*, effect:ptr | len:int]
# What __lx_infer found.
word __lx_inferred
    8 * __lx_effects @ + @
    let r:ptr in r -1 == if "" else r 8 + r @ end end
end

#__lx_infer [* | d:int] -> [*, effect:ptr | len:int]
# The effect of a word without an effect comment, from its body ("": it
# cannot be told); found once for each analysis.
word __lx_infer
    let d in
        __lx_effects @ 0 == if
            ll_ndefs dup __lx_neffects! 8 * 8 + halloc __lx_effects!
            __lx_effects @ ll_ndefs 8 * 0 memset_bytes
        end
        __lx_effects @ d 8 * + @ if d __lx_inferred ret end
        # (while it is looked for: not known, so that a word that calls itself ends)
        __lx_effects @ d 8 * + -1 !
        d 2 ll_def LD_WORD != __lx_depth @ 40 > or if "" ret end
        __lx_depth @ 1 + __lx_depth!
        __lx_state dup da_clone
        let cells kept in
            cells da_len for i in kept i cells i da_get @ da_set_at end
            0 __lx_ar!
            d 3 ll_def __lx_file!
            d d ll_body 1 - __lx_walk
            __lx_odd @ 0 < __lx_bad @ 0 == and __lx_snap0 @ 0 != and if
                LxPlan.size __lx_new 64 strbuf_new __lx_effect
                let sb in
                    __lx_snap1 @ dup 0 == if drop __lx_retst @ end
                    let e:LxNode in
                        e if e.gen@ __lx_snap0 @ LxNode.gen@ == else 0 end
                    end
                    if
                        sb strbuf_len 9 + halloc
                        let r in
                            r sb strbuf_len ! r 8 + sb strbuf_str memcpy 2drop
                            __lx_effects @ d 8 * + r !
                        end
                    end
                    sb strbuf_free
                end
            end
            __lx_walk_end
            cells da_len for i in cells i da_get kept i da_get ! end
            cells da_free kept da_free
        end
        __lx_depth @ 1 - __lx_depth!
        d __lx_inferred
    end
end

#__lx_effects_free [*] -> [*]
# Forgets the effects found.
word __lx_effects_free
    __lx_effects @ if
        __lx_neffects @ for i in __lx_effects @ i 8 * + @ dup 0 != over -1 != and if hfree else drop end end
        __lx_effects @ hfree 0 __lx_effects!
    end
end

# ---------------------------------------------------------------------------
#  The plan
# ---------------------------------------------------------------------------

#__lx_no [*, p:LxPlan, text:ptr | len:int] -> [*]
# It cannot be done: TEXT (a string of its own) says why.
word __lx_no let p:LxPlan a n in p.why@ if a n str_free else a p.why! n p.whyn! end end end

#__lx_say_no [*, p:LxPlan, text:ptr | len:int] -> [*]
word __lx_say_no str_copy __lx_no end

#__lx_no_at [*, p:LxPlan, i:int, text:ptr | len:int] -> [*]
# The same, with token i for each % of the text, and its line.
word __lx_no_at
    let p i a n in
        __lx_bad @ __lx_badn @ 0 __lx_bad!
        i a n __lx_cannot
        p __lx_bad @ __lx_badn @ __lx_no
        __lx_badn! __lx_bad!
    end
end

#__lx_part_at [* | i:int] -> [* | p:LxPart]
# The branch before token i.
word __lx_part_at __lx_from @ - 8 * __lx_parts @ + @ end

#__lx_opener? [* | i:int] -> [* | flag:flag]
word __lx_opener?
    let i in
        i __lx_word? not if 0 ret end
        i __lx_text
        let a n in
            a n "if while begin let with match defer arena-scope task-group task-group-ms try" __lx_in?
            a n "for upto range foreach foreachwith da_foreach strlist_foreach foreach_gen" __lx_in? or
        end
    end
end

#__lx_not_whole [*, p:LxPlan, s0:int | s1:int] -> [*]
# Says which block the selection cuts.
word __lx_not_whole
    8 da_new
    let p:LxPlan s0 s1 open in
        s0 __lx_part_at
        let q:LxPart in
            q.kind@ LR_HEAD == if
                p q.open@ "the selection starts within the names, the pattern or the quotation of %" __lx_no_at
                open da_free ret
            end
        end
        s1 s0 - 1 + for i in
            s0 i +
            let k in
                k __lx_word? if
                    k __lx_opener? if
                        # (an elif's if goes on with its chain)
                        k "if" __lx_is? if k __lx_part_at LxPart.kind@ LR_BRANCH == k 1 + __lx_part_at LxPart.open@ k != and else 0 end
                        not if open k da_push open! end
                    elif k "end" __lx_is? k "again" __lx_is? or if
                        open da_len 0 == if
                            64 strbuf_new "the '" strbuf_append k __lx_text strbuf_append "' on line " strbuf_append k __lx_line strbuf_append_int
                            " ends the '" strbuf_append k __lx_part_at LxPart.open@ __lx_text strbuf_append
                            "' on line " strbuf_append k __lx_part_at LxPart.open@ __lx_line strbuf_append_int ", which the selection leaves out" strbuf_append
                            strbuf_detach p -rot __lx_no
                            open da_free ret
                        end
                        open da_pop drop open!
                    elif k __lx_text "else elif do catch finally" __lx_in? open da_len 0 == and if
                        p k "% belongs to a block that starts before the selection" __lx_no_at
                        open da_free ret
                    end
                end
            end
        end
        open da_len if p open da_last "the selection has %, but not all of its block" __lx_no_at
        else p s1 "the selection ends within a block, a pattern or a quotation, at %" __lx_no_at end
        open da_free
    end
end

#__lx_tail? [*, s0:int | s1:int] -> [* | flag:flag]
# Whether nothing runs in the word after the selection, so that a ret in it
# means the same in a word of its own.
word __lx_tail?
    swap __lx_part_at
    let e p:LxPart in
        begin
            e __lx_next
            let t in
                p.kind@ LR_BODY == if t __lx_to @ == ret end
                p.kind@ LR_LET == if t p.close@ != if 0 ret end
                elif p.kind@ LR_BRANCH == if
                    t p.close@ == t __lx_text "else elif" __lx_in? or t "[" __lx_is? or not if 0 ret end
                else 0 ret end
            end
            p.close@ e! p.up@ p!
        again
        0
    end
end

#__lx_live? [*, l:LxLocal, s0:int | s1:int] -> [* | flag:flag]
# Whether the local is read after the selection: later in the text, in a loop
# around it, or by a defer.
word __lx_live?
    let l:LxLocal s0 s1 in
        s0 __lx_part_at
        # (the outermost loop around the selection in the local's scope)
        dup 0
        let here p:LxPart loop:LxPart in
            while p do
                p.kind@ LR_LOOP == p.open@ l.from@ >= and if p loop! end
                p.up@ p!
            end
            l.uses@ da_len 2 / for i in
                l.uses@ i 2 * da_get l.uses@ i 2 * 1 + da_get
                let k how in
                    k __lx_part_at
                    let q:LxPart in
                        how LU_SET != if
                            loop if k loop.open@ > k loop.close@ < and if 1 ret end end
                            k s1 > if 1 ret end
                            # (a defer runs last)
                            while q do q.kind@ LR_DEFER == if 1 ret end q.up@ q! end
                        elif k s1 > q here == and loop 0 == and if
                            # (set again first; a defer before it would have been seen)
                            0 ret
                        end
                    end
                end
            end
        end
        0
    end
end

#__lx_tally [*, l:LxLocal, b0:int, b1:int | how:int] -> [* | n:int]
# How many uses of that kind the local has in the tokens b0 to b1.
word __lx_tally
    let l:LxLocal b0 b1 how in
        0
        l.uses@ da_len 2 / for i in
            l.uses@ i 2 * da_get dup b0 >= swap b1 <= and if l.uses@ i 2 * 1 + da_get how == if 1 + end end
        end
    end
end

#__lx_sets? [*, name:ptr, name_len:int | l:LxLocal] -> [* | flag:flag]
# The text is NAME! or NAME+! of the local's name.
word __lx_sets?
    let a n l:LxLocal in
        a n ll_local_set for cut in a n 1 - cut - l.name@ l.namen@ streq if 1 ret end end
        0
    end
end

#__lx_uses [*, l:LxLocal, b0:int | b1:int] -> [* | n:int]
# How many times the tokens name the local.
word __lx_uses let l b0 b1 in l b0 b1 LU_PTR __lx_tally l b0 b1 LU_ADD __lx_tally + 6 for i in l b0 b1 i __lx_tally + end end end

#__lx_use_at [* | k:int] -> [*, l:LxLocal | how:int]
# The local token k uses, and how (0 -1: none).
word __lx_use_at
    let k in
        __lx_locals @ da_len for i in
            __lx_locals @ i da_get
            let l:LxLocal in
                l.uses@ da_len 2 / for j in
                    l.uses@ j 2 * da_get k == if l l.uses@ j 2 * 1 + da_get ret end
                end
            end
        end
        0 -1
    end
end

#__lx_outer? [*, l:LxLocal | b0:int] -> [* | flag:flag]
# Whether the local is declared before token b0 and in scope there.
word __lx_outer? let l:LxLocal b0 in l.from@ b0 <= l.to@ b0 > and end end

#__lx_pass_locals [*, p:LxPlan, b0:int | b1:int] -> [*]
# How each local of the word gets into the new one, and which come back.
word __lx_pass_locals
    let p:LxPlan b0 b1 in
        __lx_locals @ da_len for i in
            __lx_locals @ i da_get
            let l:LxLocal in
                0 l.pass! 0 l.out!
                l b0 __lx_outer? if l b0 b1 __lx_uses else 0 end if
                    1 l.pass!
                    l.how@ LX_WITH == if
                        l b0 b1 LU_ADDR __lx_tally l b0 b1 LU_STORE __lx_tally or l.esc@ or if
                            2 l.pass!
                            l b0 b1 LU_QUOT __lx_tally if
                                "a quotation in the selection copies '" l.name@ l.namen@ str_cat "', which is also set or used by its address" __lx_cat p -rot __lx_no
                            end
                        end
                    elif l.esc@ if
                        "the address of '" l.name@ l.namen@ str_cat "' is taken (&" __lx_cat l.name@ l.namen@ __lx_cat
                        "): the new word would have a copy of it" __lx_cat p -rot __lx_no
                    elif l b0 b1 LU_SET __lx_tally l b0 b1 LU_ADD __lx_tally or if
                        l b0 b1 __lx_live? if
                            1 l.out!
                            __lx_rets @ 0 >= if
                                p __lx_rets @ "% leaves the word before a local the selection sets comes back" __lx_no_at
                            end
                            b0 __lx_part_at
                            let q:LxPart in
                                while q do
                                    q.kind@ LR_TRY == q.open@ l.from@ >= and if
                                        "the selection sets '" l.name@ l.namen@ str_cat "' in a try: a throw would lose it" __lx_cat p -rot __lx_no
                                        0 q!
                                    else q.up@ q! end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

#__lx_cat [*, a:ptr, a_len:int, b:ptr | b_len:int] -> [*, addr:ptr | len:int]
# str_cat that frees its first string.
word __lx_cat let a n b m in a n b m str_cat a n str_free end end

#__lx_strip_sets [*, p:LxPlan, b0:int, b1:int | post:ptr] -> [* | b1:int]
# The stores into locals at the end of the selection stay with the caller:
# their text (NAME!, or `NAME swap !` of a with local) to POST.
word __lx_strip_sets
    0
    let p b0 b1 post n in
        __lx_rets @ 0 >= if b1 ret end
        # (the first one stripped)
        b1 n!
        begin
            n __lx_prev
            let q in
                q b0 < if break end
                n __lx_use_at
                let l:LxLocal how in
                    l how LU_SET == and if l b0 __lx_outer? else 0 end if q n! continue end
                end
                n "!" __lx_is? n "+!" __lx_is? or q "swap" __lx_is? and if
                    q __lx_prev
                    let r in
                        r __lx_use_at
                        let l:LxLocal how in
                            r b0 > l 0 != and how LU_ADDR == and if l b0 __lx_outer? l.esc@ not and l b0 r 1 - LU_ADDR __lx_tally 0 == and else 0 end
                            if r __lx_prev n! continue end
                        end
                    end
                end
                break
            end
        again
        n b1 < if
            n __lx_next
            let i in while i b1 <= do post 32 strbuf_append_char i __lx_text strbuf_append drop i __lx_next i! end end
        end
        n
    end
end

#__lx_strip_reads [*, b0:int, b1:int | pre:ptr] -> [* | b0:int]
# When the selection starts with all the locals it uses, each used once: they
# stay with the caller (their text to PRE), and the new word finds them on the
# stack.
word __lx_strip_reads
    let b0 b1 pre in
        b0
        let i in
            while i b1 < do
                i __lx_use_at
                let l:LxLocal how in
                    l 0 == if break end
                    l b0 __lx_outer? not if break end
                    l b0 b1 __lx_uses 1 != l.pass@ 1 != or if break end
                    how LU_READ == how LU_AT == or not if break end
                    i how LU_AT == if __lx_next end __lx_next
                    let j in j b1 > if break end j i! end
                end
            end
            i b0 == if b0 ret end
            # (others are used after them: a let names them all)
            __lx_locals @ da_len for j in
                __lx_locals @ j da_get
                let l in l b0 __lx_outer? l i b1 __lx_uses and if b0 ret end end
            end
            b0
            let k in while k i < do pre k __lx_text strbuf_append 32 strbuf_append_char drop k __lx_next k! end end
            i
        end
    end
end

#__lx_unique [*, name:ptr, name_len:int | names:ptr] -> [*, addr:ptr | len:int]
# The name, with a number after it when NAMES (a string list) has it.
word __lx_unique
    let a n names in
        names a n strlist_contains? not if a n ret end
        2
        begin
            let i in
                # (a str's part: the number before its dot)
                a n 46 last_index_of_byte dup 0 < if drop n end
                let c in
                    a c i int>str __lx_part_name a c + n c - __lx_part_name
                    2dup names -rot strlist_contains? not if ret end 2drop
                end
                i 1 +
            end
        again
    end
end

#__lx_items [*, names:ptr | kinds:ptr] -> [* | items:ptr]
# The effect's items: NAME or NAME:KIND, a str's two cells as one.
word __lx_items
    strlist_new
    let names kinds items in
        0
        let i in
            while i names strlist_len < do
                names i strlist_get kinds i strlist_get
                let a n ka kn in
                    a n ".ptr" ends_with? i 1 + names strlist_len < and if
                        names i 1 + strlist_get a n 4 - ".len" __lx_part_name streq
                    else 0 end
                    if items a n 4 - ":str" __lx_part_name strlist_push items! i 1 + i!
                    else
                        # (a part of a str alone: s_len)
                        a n 46 index_of_byte
                        let c in c 0 > if a c "_" __lx_part_name a c + 1 + n c - 1 - __lx_part_name n! a! end end
                        kn if a n ":" __lx_part_name ka kn __lx_part_name n! a! end
                        items a n strlist_push items!
                    end
                end
                i 1 + i!
            end
        end
        items
    end
end

#__lx_side [*, sb:ptr, items:ptr | ins:ptr] -> [* | sb:ptr]
# A side of an effect, `[*, a:ptr | n:int]`.  An item without a type is the input of its
# name, or of any.
word __lx_side
    let sb items ins in
        sb "[*" strbuf_append drop
        items strlist_len for i in
            sb i 1 + items strlist_len == if " | " else ", " end strbuf_append drop
            items i strlist_get let a n in
                sb a n strbuf_append drop
                a n 58 index_of_byte 0 < if
                    ":any" let t tn in
                        ins strlist_len for k in
                            ins k strlist_get let b m in
                                m n > if b n a n streq b n + u8@ 58 == and else 0 end if b n + t! m n - tn! end
                            end
                        end
                        sb t tn strbuf_append drop
                    end
                end
            end
        end
        sb "]" strbuf_append
    end
end

#__lx_cells [*, st:LxNode | low:int] -> [* | cells:ptr]
# The stack's cells above the depth, the deepest first.
word __lx_cells
    8 da_new
    let st:LxNode low cells in
        while st if st.depth@ low > else 0 end do cells st.cell@ da_push cells! st.below@ st! end
        cells da_len 2 / for i in
            cells i da_get cells cells da_len 1 - i - da_get
            let a b in cells i b da_set_at cells cells da_len 1 - i - a da_set_at end
        end
        cells
    end
end

#__lx_letter [*, a:ptr | b:ptr] -> [*, addr:ptr | len:int]
# A letter that is in neither list of names (a, a2 ... once all are).
word __lx_letter
    let a b in
        "abcdefghijklmnopqrstuvwxyz"
        let s n in
            n for i in s i + 1 a -rot strlist_contains? s i + 1 b -rot strlist_contains? or not if s i + 1 ret end end
            s 1 a __lx_unique b __lx_unique
        end
    end
end

#__lx_in_name [*, c:LxCell | names:ptr] -> [*, addr:ptr | len:int]
# What an input is called: as the selection names it, as the code before it
# does, as the word that takes it does, else n for a number or a letter.
word __lx_in_name
    let c:LxCell names in
        c.boundn@ if c.bound@ c.boundn@
        elif c.namen@ if c.name@ c.namen@
        elif c.wantn@ if c.want@ c.wantn@
        elif c.num@ if "n"
        else names names __lx_letter ret end
        names __lx_unique
    end
end

#__lx_narrowed? [* | c:LxCell] -> [* | flag:flag]
# Whether a test against 0 may have given it another kind somewhere (an
# address or a descriptor is an int where it is none).
word __lx_narrowed?
    let c:LxCell in c.tested@ c __lx_int? not and c __lx_float? not and end
end

#__lx_in_kind [* | c:LxCell] -> [*, kind:ptr | kind_len:int]
word __lx_in_kind
    let c:LxCell in
        # (a number goes for more than one kind)
        c __lx_narrowed? if "" ret end
        c.num@ c.kindn@ 0 == or c.kind@ c.kindn@ "any" streq or if c.wkind@ c.wkindn@ else c.kind@ c.kindn@ end
        2dup "any" streq if 2drop "" end
    end
end

#__lx_kept_kind? [* | l:LxLocal] -> [* | flag:flag]
# Whether what the local holds after the selection has the kind it had
# before.
word __lx_kept_kind?
    let l:LxLocal in
        l __lx_s0 @ __lx_s1 @ LU_SET __lx_tally l __lx_s0 @ __lx_s1 @ LU_ADD __lx_tally or 0 == l.kind@ l.kindn@ "int byte flag float" __lx_in? or
    end
end

#__lx_effect [*, p:LxPlan | sb:ptr] -> [* | sb:ptr]
# The new word's effect, "[...] -> [...]", from the stack before and after
# the selection and the locals it is given; the plan's counts and kinds.
word __lx_effect
    __lx_snap0 @ __lx_low @ __lx_cells
    __lx_snap1 @ dup 0 == if drop __lx_retst @ end __lx_low @ __lx_cells
    strlist_new strlist_new strlist_new strlist_new strlist_new
    let p:LxPlan sb ins outs taken in_ ik on ok in
        # (the locals it is given keep their names)
        __lx_locals @ da_len for i in
            __lx_locals @ i da_get
            let l:LxLocal in l.pass@ if taken l.name@ l.namen@ strlist_push taken! end end
        end
        ins da_len p.nin! outs da_len p.nout!
        ins da_len for i in
            ins i da_get
            let c in
                c taken __lx_in_name
                let a n in
                    in_ a n strlist_push in_! taken a n strlist_push taken!
                end
                ik c __lx_in_kind strlist_push ik!
            end
        end
        __lx_locals @ da_len for i in
            __lx_locals @ i da_get
            let l:LxLocal in
                l.pass@ if
                    l __lx_str? if
                        in_ l.name@ l.namen@ ".ptr" __lx_part_name strlist_push l.name@ l.namen@ ".len" __lx_part_name strlist_push in_!
                        ik "ptr" strlist_push "int" strlist_push ik!
                    else
                        in_ l.name@ l.namen@ strlist_push in_!
                        ik l.pass@ 2 == if "ptr" else l.kind@ l.kindn@ end 2dup "any" streq if 2drop "" end strlist_push ik!
                    end
                end
            end
        end
        outs da_len for i in
            outs i da_get
            let c:LxCell in
                # (an input left as it is, or what a local given holds: its name)
                -1 ins da_len for j in ins j da_get c == if drop j end end
                let j in
                    c.read@ if c.read@ LxLocal.pass@ 1 == c.read@ __lx_kept_kind? and else 0 end
                    j 0 >= if drop on in_ j strlist_get strlist_push on! ok "" strlist_push ok!
                    elif if on c.name@ c.namen@ strlist_push on! ok "" strlist_push ok!
                    else
                        c.namen@ if c.name@ c.namen@ taken __lx_unique on __lx_unique
                        elif outs da_len 1 == if "x" taken __lx_unique
                        else taken on __lx_letter end
                        let a n in on a n strlist_push on! end
                        ok c.num@ if c.okind@ c.okindn@ elif c __lx_narrowed? if "" else c.kind@ c.kindn@ end 2dup "any" streq if 2drop "" end strlist_push ok!
                    end
                end
            end
        end
        __lx_locals @ da_len for i in
            __lx_locals @ i da_get
            let l:LxLocal in
                l.out@ if
                    l __lx_str? if
                        on l.name@ l.namen@ ".ptr" __lx_part_name strlist_push l.name@ l.namen@ ".len" __lx_part_name strlist_push on!
                        ok "" strlist_push "" strlist_push ok!
                    else
                        # (an output with an input's name is of its kind too)
                        on l.name@ l.namen@ l __lx_kept_kind? not if in_ __lx_unique on __lx_unique end strlist_push on!
                        ok "" strlist_push ok!
                    end
                end
            end
        end
        in_ ik __lx_items on ok __lx_items
        let a b in
            sb a a __lx_side " -> " strbuf_append b a __lx_side drop
            a strlist_free b strlist_free
        end
        ik "," join p.sign! p.sig!
        ins da_free outs da_free taken strlist_free in_ strlist_free ik strlist_free on strlist_free ok strlist_free
        sb
    end
end

#__lx_newlines [*, from:int | to:int] -> [* | n:int]
# The newlines between two places of the text.
word __lx_newlines let s e in __lx_a @ s + e s - 0 max 10 count_byte end end

#__lx_indent [* | at:int] -> [* | n:int]
# How far the line at the place is indented.
word __lx_indent
    __lx_a @ __lx_n @ rot _ll_line_at
    let s e in
        0
        while dup s + e < if __lx_a @ over s + + u8@ dup 32 == swap 9 == or else 0 end do 1 + end
    end
end

#__lx_spaces [*, sb:ptr | n:int] -> [* | sb:ptr]
word __lx_spaces 0 max for 32 strbuf_append_char end end

#__lx_start [* | i:int] -> [* | at:int]
word __lx_start __lx_toks @ swap 0 ll_tok end

#__lx_end [* | i:int] -> [* | at:int]
word __lx_end __lx_toks @ swap 1 ll_tok end

#__lx_dropped? [* | k:int] -> [* | flag:flag]
# Whether token k is the @ of a with local that the new word is given by its
# value.
word __lx_dropped?
    let k in
        k "@" __lx_is? not __lx_with @ or if 0 ret end
        k __lx_prev __lx_use_at
        let l:LxLocal how in l if l.pass@ 1 == how LU_AT == and else 0 end end
    end
end

#__lx_code [*, sb:ptr, c0:int, c1:int | to:int] -> [* | sb:ptr]
# The tokens c0 to c1, comments too, as they are written, the first line
# indented to TO already and the others moved with it.
word __lx_code
    let sb c0 c1 to in
        c0 __lx_start __lx_indent
        let base in
            c1 c0 - for i in
                c0 i + __lx_end c0 i + 1 + __lx_start __lx_newlines if
                    c0 i + 1 + __lx_start __lx_indent base min base!
                end
            end
            to base - -1
            let by gap in
                c1 c0 - 1 + for i in
                    c0 i +
                    let k in
                        # (around a token left out: one of the two gaps)
                        gap 0 < if k else k gap __lx_newer_gap end gap!
                        k c0 > if k __lx_dropped? else 0 end not if
                            i if
                                gap 1 - __lx_end gap __lx_start __lx_newlines
                                let nl in
                                    nl if
                                        nl for 10 sb swap strbuf_append_char drop end
                                        sb gap __lx_start __lx_indent by + __lx_spaces drop
                                    else
                                        sb __lx_a @ gap 1 - __lx_end + gap __lx_start gap 1 - __lx_end - strbuf_append drop
                                    end
                                end
                            end
                            -1 gap!
                            sb __lx_a @ k __lx_start + k __lx_end k __lx_start - strbuf_append drop
                        end
                    end
                end
            end
        end
        sb
    end
end

#__lx_newer_gap [*, k:int | gap:int] -> [* | gap:int]
# The gap before a token left out, or the one after it when only that has a
# newline.
word __lx_newer_gap
    let k gap in
        k 1 - __lx_end k __lx_start __lx_newlines gap 1 - __lx_end gap __lx_start __lx_newlines 0 == and if k else gap end
    end
end

#__lx_unit [* | d:int] -> [* | n:int]
# How far the body of the word is indented (4 when it is on one line).
word __lx_unit
    let d in
        d __lx_def_tok
        let w in
            __lx_to @ __lx_from @ - for i in
                __lx_from @ i +
                let k in
                    k 1 - __lx_end k __lx_start __lx_newlines if
                        k __lx_start __lx_indent w __lx_start __lx_indent -
                        dup 1 >= over 8 <= and not if drop 4 end ret
                    end
                end
            end
        end
        4
    end
end

#__lx_place [* | d:int] -> [* | at:int]
# Where a word goes that stands before d: above its effect, its comment and
# the lines of its modifiers.
word __lx_place
    let d in
        __lx_a @ __lx_n @ d 5 ll_def _ll_line_at drop
        let at in
            __lx_a @ __lx_n @ at _ll_effect_above nip if __lx_a @ __lx_n @ rot _ll_line_at drop at! else drop end
            while at do
                __lx_a @ __lx_n @ at 1 - _ll_line_at
                let s e in
                    __lx_a @ s + e s - trim
                    let a n in
                        n if a u8@ 35 == a n _ll_modifier_line? or else 0 end not if break end
                    end
                    s at!
                end
            end
            at
        end
    end
end

#__lx_comments? [*, c0:int | c1:int] -> [* | flag:flag]
word __lx_comments?
    let c0 c1 in
        c1 c0 - 1 + for i in __lx_toks @ c0 i + 4 ll_tok LK_COMMENT == if 1 ret end end
        0
    end
end

#__lx_binds [* | sb:ptr] -> [* | n:int]
# The names of the new word's let, a space before each; how many.
word __lx_binds
    let sb in
        0
        __lx_locals @ da_len for i in
            __lx_locals @ i da_get
            let l:LxLocal in
                l.pass@ if
                    1 +
                    sb 32 strbuf_append_char l.pass@ 2 == if l.name@ l.namen@ else l.note@ l.noten@ end strbuf_append drop
                end
            end
        end
    end
end

#__lx_def_text [*, p:LxPlan, d:int, c0:int | c1:int] -> [*]
# The new word's text, its body the tokens c0 to c1.
word __lx_def_text
    256 strbuf_new 32 strbuf_new
    let p:LxPlan d c0 c1 sb names in
        d __lx_def_tok __lx_start __lx_indent d __lx_mods d __lx_unit names __lx_binds
        let ind mods unit nb in
            sb ind __lx_spaces drop
            p sb __lx_effect 10 strbuf_append_char ind __lx_spaces
            mods 1 band if "inline " strbuf_append end
            "word " strbuf_append p.name@ p.namen@ strbuf_append drop
            nb 0 == c0 __lx_start c1 __lx_end __lx_newlines 0 == and c0 c1 __lx_comments? not and
            c1 __lx_end c0 __lx_start - p.namen@ + ind + 80 < and if
                sb 32 strbuf_append_char c0 c1 0 __lx_code " end\n" strbuf_append drop
            else
                sb 10 strbuf_append_char ind unit + __lx_spaces drop
                nb if
                    sb __lx_with @ if "with" else "let" end strbuf_append names strbuf_str strbuf_append " in\n" strbuf_append ind unit 2 * + __lx_spaces drop
                    unit 2 *
                else unit end
                ind +
                let to in
                    sb c0 c1 to __lx_code drop
                    # (what comes back)
                    0
                    __lx_locals @ da_len for i in
                        __lx_locals @ i da_get
                        let l:LxLocal in
                            l.out@ if
                                dup 0 == if sb 10 strbuf_append_char to __lx_spaces else sb 32 strbuf_append_char end
                                l.name@ l.namen@ strbuf_append drop 1 +
                            end
                        end
                    end
                    drop
                end
                nb if sb 10 strbuf_append_char ind unit + __lx_spaces "end" strbuf_append drop end
                sb 10 strbuf_append_char ind __lx_spaces "end\n" strbuf_append drop
            end
            mods 2 band if sb ind __lx_spaces "compile-only\n" strbuf_append drop end
            mods 4 band if sb ind __lx_spaces "wrapping\n" strbuf_append drop end
            p.noreturn@ if sb ind __lx_spaces "noreturn\n" strbuf_append drop end
            sb 10 strbuf_append_char strbuf_detach p.defn! p.def!
        end
        names strbuf_free
    end
end

#__lx_call_text [*, p:LxPlan, pre:ptr | post:ptr] -> [*, addr:ptr, len:int | name_at:int]
# What takes the selection's place (the locals, the word, the stores), and
# where the word's name is in it.
word __lx_call_text
    64 strbuf_new
    let p:LxPlan pre post sb in
        sb pre strbuf_str strbuf_append drop
        __lx_locals @ da_len for i in
            __lx_locals @ i da_get
            let l:LxLocal in
                l.pass@ if
                    sb l.name@ l.namen@ strbuf_append l.how@ LX_WITH == l.pass@ 1 == and if " @" strbuf_append end
                    32 strbuf_append_char drop
                end
            end
        end
        sb strbuf_len
        sb p.name@ p.namen@ strbuf_append drop
        __lx_locals @ da_len for i in
            __lx_locals @ dup da_len 1 - i - da_get
            let l:LxLocal in l.out@ if sb 32 strbuf_append_char l.name@ l.namen@ strbuf_append "!" strbuf_append drop end end
        end
        sb post strbuf_str strbuf_append strbuf_detach rot
    end
end

#__lx_glued? [* | i:int] -> [* | flag:flag]
# Whether token i belongs to the word before it: as KIND, ?fail "TEXT", and
# the number that says how far pick reaches.
word __lx_glued?
    let i in
        i __lx_prev
        let q in
            q "as" __lx_is? q "?fail" __lx_is? or q "goto" __lx_is? or q "label" __lx_is? or if 1 ret end
            i "pick" __lx_is? i "rpick" __lx_is? or i "syscall" __lx_is? or i "loop-index" __lx_is? or if
                q __lx_word? if q __lx_text parse_int nip else 0 end ret
            end
            # (q( ... ))
            i "(" __lx_is?
        end
    end
end

#__lx_pick_tokens [*, p:LxPlan, from:int | to:int] -> [*]
# The selection's first and last token: those it touches, the comments
# around left out.
word __lx_pick_tokens
    let p:LxPlan from to in
        -1 p.s0! -1 p.s1!
        0 from ll_tok_index 0 max
        let i in
            while i __lx_toks @ ll_ntoks < if i __lx_start to < else 0 end do
                i __lx_end from > __lx_toks @ i 4 ll_tok LK_COMMENT != and if
                    p.s0@ 0 < if i p.s0! end
                    i p.s1!
                end
                i 1 + i!
            end
        end
        p.s0@ 0 < if p "no code is selected" __lx_say_no ret end
        while p.s0@ __lx_glued? do p.s0@ __lx_prev p.s0! end
        while p.s1@ __lx_next dup __lx_toks @ ll_ntoks < if __lx_glued? else drop 0 end do p.s1@ __lx_next p.s1! end
    end
end

#__lx_word_at [* | i:int] -> [* | d:int]
# The word of the document whose body has token i (-1: none).
word __lx_word_at
    let i in
        i __lx_start
        let at in
            ll_ndefs
            let d in
                while d do
                    d 1 - d!
                    d 3 ll_def 0 == if d 2 ll_def LD_WORD == d 4 ll_def at <= and else 0 end if
                        d ll_body
                        let from to in i from >= i to < and if d ret end end
                    end
                end
            end
        end
        -1
    end
end

#__lx_in_template? [* | d:int] -> [* | flag:flag]
# Whether the word is written in a template, whose words have its name.
word __lx_in_template?
    __lx_def_tok
    let i in
        while i 0 > do
            __lx_toks @ i 3 ll_tok 0 == __lx_toks @ i 4 ll_tok LK_COMMENT != and if
                i "template" __lx_is? i "end" __lx_is? or if i "template" __lx_is? ret end
            end
            i 1 - i!
        end
        0
    end
end

#lx_name_ok [*, name:ptr | len:int] -> [*, why:ptr | why_len:int]
# Why the text cannot name a new word of the document (a new string; 0 0: it
# can).
word lx_name_ok
    let a n in
        n 0 == if "a new word needs a name" str_copy ret end
        n for i in
            a i + u8@
            let c in c 32 <= c 34 == or c 35 == or c 96 == or c __lx_punct? or if "a word's name has no blanks, quotes, brackets or #" str_copy ret end end
        end
        a n _ll_number? a u8@ 39 == or a u8@ 38 == or if "'" a n str_cat "' is not a word's name" __lx_cat ret end
        a n "word end if else elif while do for upto range begin again break continue ret let with in defer match try catch finally import const global struct enum bits variant macro inline preserve extern callback arena-scope task-group task-group-ms and-if or-if compile-time priority private as kind q" __lx_in? if
            "'" a n str_cat "' is a word of the language" __lx_cat ret
        end
        a n ll_find
        let d in
            d 0 >= if
                "there is a word '" a n str_cat "' already, in " __lx_cat
                ll_paths @ d 3 ll_def strlist_get path_base __lx_cat ret
            end
        end
        0 0
    end
end

#__lx_punct? [* | c:int] -> [* | flag:flag]
word __lx_punct? "()[]{};," rot index_of_byte 0 >= end

#__lx_checks [* | p:LxPlan] -> [*]
# Whether the walk's selection can be a word: a whole piece, whose stack is
# known, that nothing leaves.
word __lx_checks
    let p:LxPlan in
        __lx_odd @ 0 >= if p __lx_odd @ "the blocks of the word are not understood from % on" __lx_no_at ret end
        p.s1@ 1 + __lx_part_at p.s0@ __lx_part_at != p.s0@ __lx_part_at LxPart.kind@ LR_HEAD == or if p p.s0@ p.s1@ __lx_not_whole ret end
        __lx_bad @ if p __lx_bad @ __lx_badn @ __lx_say_no ret end
        p.s0@ __lx_part_at
        let q:LxPart in
            while q do
                q.kind@ LR_IFDEF == if p q.open@ "the selection is in the code of an %, which not every build has" __lx_no_at ret end
                q.up@ q!
            end
        end
        __lx_snap0 @ 0 == if p p.s0@ "the code at % is never reached" __lx_no_at ret end
        __lx_rets @ 0 >= if
            p.s0@ p.s1@ __lx_tail? not if p __lx_rets @ "% leaves the word, and code follows the selection" __lx_no_at ret end
        end
        0 p.noreturn!
        __lx_snap1 @ 0 == __lx_rets @ 0 < and if 1 p.noreturn! end
        __lx_snap1 @ dup 0 == if drop __lx_retst @ end
        let e:LxNode in
            e if e.gen@ __lx_snap0 @ LxNode.gen@ != if p "what the selection does to the stack is not known" __lx_say_no end end
        end
    end
end

#lx_plan [*, from:int, to:int, name:ptr | name_len:int] -> [* | p:LxPlan]
# The plan to make the document's code between two places a word of that
# name (see the top of the file).  The name is not checked (lx_name_ok).
word lx_plan
    LxPlan.size halloc
    let from to na nn p:LxPlan in
        p LxPlan.size 0 memset_bytes
        na nn str_copy p.namen! p.name!
        0 __lx_file!
        from p.from_at! to p.to_at!
        p from to __lx_pick_tokens p.why@ if p ret end
        p.s0@ __lx_word_at dup p.def_no!
        let d in
            d 0 < if p "the selection is not in a word's body" __lx_say_no p ret end
            p.s1@ d ll_body nip >= if p "the selection goes on after the word's end" __lx_say_no p ret end
            d __lx_in_template? if p "the word is a part of a template" __lx_say_no p ret end
            # (what leaves the word or a loop at the end of it stays there)
            while p.s1@ p.s0@ > if p.s1@ __lx_text "ret break continue" __lx_in? else 0 end do p.s1@ __lx_prev p.s1! end
            d p.s0@ p.s1@ __lx_walk
            # (`x | @`, `x @` of a with local: both or none)
            p.s0@ "@" __lx_is? if p.s0@ __lx_prev __lx_use_at swap drop LU_AT == else 0 end
            p.s1@ __lx_next "@" __lx_is? if p.s1@ __lx_use_at drop dup if LxLocal.how@ LX_WITH == end else 0 end
            let before after in
                before if p.s0@ __lx_prev p.s0! end
                after if p.s1@ __lx_next p.s1! end
                before after or if d p.s0@ p.s1@ __lx_walk end
            end
            p __lx_checks
            p.why@ not if p d __lx_make end
            p.why@ not if
                __lx_locals @ da_len for i in
                    __lx_locals @ i da_get
                    let l:LxLocal in l.name@ l.namen@ na nn streq na nn l __lx_sets? or if p "the word has a local of that name" __lx_say_no end end
                end
            end
            __lx_walk_end
            __lx_kept @ not if __lx_effects_free end
        end
        p
    end
end

#__lx_binding [*, p:LxPlan, b0:int | b1:int] -> [*]
# How the new word binds the locals it is given: by a let, but by a with when
# a let's NAME! would hide a word of that name the selection uses (c!, for a
# local c).
word __lx_binding
    0 __lx_with!
    let p:LxPlan b0 b1 in
        -1 1
        let hidden values in
            __lx_locals @ da_len for i in
                __lx_locals @ i da_get
                let l:LxLocal in
                    l.pass@ if
                        l.how@ LX_WITH == l.pass@ 1 == and not if 0 values! end
                        l.how@ LX_LET != if
                            b1 b0 - 1 + for j in
                                b0 j + __lx_text
                                let a n in
                                    a n l __lx_sets? if b0 j + hidden! end
                                end
                            end
                        end
                    end
                end
            end
            hidden 0 < if ret end
            values if 1 __lx_with! else p hidden "the new word would have a local whose NAME! hides % here: rename the local first" __lx_no_at end
        end
    end
end

#__lx_make [*, p:LxPlan | d:int] -> [*]
# The plan's texts and places, after the first walk.
word __lx_make
    32 strbuf_new 32 strbuf_new
    let p:LxPlan d pre post in
        p.s0@ p.s1@
        let b0 b1 in
            p b0 b1 post __lx_strip_sets b1!
            p b0 b1 __lx_pass_locals
            b0 b1 pre __lx_strip_reads b0!
            p.why@ not b0 p.s0@ != b1 p.s1@ != or and if
                d b0 b1 __lx_walk
                p b0 b1 __lx_pass_locals
            end
            p.why@ not if p b0 b1 __lx_binding end
            p.why@ not if
                b0 b1
                let c0 c1 in
                    # (the comments selected before it, and the one on its last line)
                    b0 p.s0@ == if while c0 1 - p.from_at@ __lx_lead? do c0 1 - c0! end end
                    b1 p.s1@ == if
                        c1 1 + __lx_toks @ ll_ntoks < if
                            __lx_toks @ c1 1 + 4 ll_tok LK_COMMENT == c1 1 + __lx_start p.to_at@ < and c1 __lx_end c1 1 + __lx_start __lx_newlines 0 == and
                        else 0 end
                        if c1 1 + c1! end
                    end
                    p d c0 c1 __lx_def_text
                    p pre post __lx_call_text
                    let ca cn at in
                        LxSpot.size halloc
                        let s:LxSpot in
                            c0 p.s0@ min __lx_start s.from! c1 p.s1@ max __lx_end s.to! ca s.call! cn s.calln! at s.name_at!
                            s p.spot!
                        end
                    end
                    d __lx_place p.at!
                end
            end
        end
        pre strbuf_free post strbuf_free
    end
end

#__lx_lead? [*, k:int | from:int] -> [* | flag:flag]
# Whether token k is a comment on a line of its own that the selection, from
# the place on, touches.
word __lx_lead?
    let k from in
        k 0 < if 0 ret end
        __lx_toks @ k 4 ll_tok LK_COMMENT == k __lx_end from > and not if 0 ret end
        k 0 == if 1 ret end
        k 1 - __lx_end k __lx_start __lx_newlines 0 !=
    end
end

#__lx_spot_free [* | s:LxSpot] -> [*]
word __lx_spot_free let s:LxSpot in s.call@ s.calln@ str_free s hfree end end

#lx_free [* | p:LxPlan] -> [*]
# Frees a plan.
word lx_free
    let p:LxPlan in
        p.why@ if p.why@ p.whyn@ str_free end
        p.name@ p.namen@ str_free
        p.def@ if p.def@ p.defn@ str_free end
        p.sig@ if p.sig@ p.sign@ str_free end
        p.spot@ if p.spot@ __lx_spot_free end
        p.added@ if p.added@ hfree end
        p.spots@ if p.spots@ da_len for i in p.spots@ i da_get __lx_spot_free end p.spots@ da_free end
        p hfree
    end
end

# ---------------------------------------------------------------------------
#  The same tokens elsewhere
# ---------------------------------------------------------------------------

#__lx_same_tokens [*, i:int, s0:int | s1:int] -> [* | e:int]
# The last token of a run from token i on that is the tokens s0 to s1 again,
# with no comment in it (-1: it is not).
word __lx_same_tokens
    let i s0 s1 in
        i s0
        let k q in
            begin
                k __lx_toks @ ll_ntoks >= if -1 ret end
                __lx_toks @ k 4 ll_tok __lx_toks @ q 4 ll_tok != if -1 ret end
                k __lx_text q __lx_text streq not if -1 ret end
                q s1 == if k ret end
                q __lx_next q! k 1 + k!
            again
        end
    end
end

#__lx_same_sig? [*, p:LxPlan | q:LxPlan] -> [* | flag:flag]
# Whether both take values of the same kinds: a float is no int, and what
# is not known is no float.
word __lx_same_sig?
    let p:LxPlan q:LxPlan in
        p.sig@ p.sign@ q.sig@ q.sign@ streq if 1 ret end
        p.sig@ p.sign@ 44 split_char q.sig@ q.sign@ 44 split_char
        let a b in
            a strlist_len b strlist_len ==
            a strlist_len b strlist_len min for i in
                a i strlist_get b i strlist_get
                let xa xn ya yn in
                    xa xn ya yn streq if 1
                    elif xa xn "float" streq ya yn "float" streq or if 0
                    elif xn 0 == yn 0 == or if 1
                    else xa xn "int byte flag" __lx_in? ya yn "int byte flag" __lx_in? and end
                end
                and
            end
            a strlist_free b strlist_free
        end
    end
end

#lx_repeats [* | p:LxPlan] -> [* | n:int]
# Finds the other places in the document with the same tokens where the new
# word does the same, the plan's `spots`; how many.
word lx_repeats
    let p:LxPlan in
        p.spots@ 0 == if 8 da_new p.spots! end
        p.why@ if 0 ret end
        1 __lx_kept!
        0 __lx_file!
        0
        let i in
            while i __lx_toks @ ll_ntoks < do
                i p.s0@ == if p.s1@ 1 + i! continue end
                i p.s0@ p.s1@ __lx_same_tokens
                let e in
                    e 0 < i p.s0@ < e p.s0@ >= and or if i 1 + i! continue end
                    i __lx_start e __lx_end p.name@ p.namen@ lx_plan
                    let q:LxPlan in
                        q.why@ 0 == if
                            q.nin@ p.nin@ == q.nout@ p.nout@ == and q.noreturn@ p.noreturn@ == and
                            q.spot@ LxSpot.call@ q.spot@ LxSpot.calln@ p.spot@ LxSpot.call@ p.spot@ LxSpot.calln@ streq and
                            p q __lx_same_sig? and
                            # (a word used before its definition has no float results)
                            i __lx_start p.at@ < p.def@ p.defn@ ":float" index_of 0 >= and not and
                        else 0 end
                        if p.spots@ q.spot@ da_push p.spots! 0 q.spot! e 1 + i! else i 1 + i! end
                        q lx_free
                    end
                end
            end
        end
        0 __lx_kept! __lx_effects_free
        p.spots@ da_len
    end
end

#lx_edits [*, p:LxPlan | all:flag] -> [* | edits:ptr]
# The plan's changes in the order to make them, from the text's end to its
# start, so that none moves another (a dyn_arr of LxSpot*; da_free frees it,
# the plan has the rest): the selection, the new word (from and to the same
# place), and with all the places lx_repeats found.
word lx_edits
    8 da_new
    let p:LxPlan all out in
        p.added@ 0 == if
            LxSpot.size halloc
            let w:LxSpot in p.at@ w.from! p.at@ w.to! p.def@ w.call! p.defn@ w.calln! 0 w.name_at! w p.added! end
        end
        out p.spot@ da_push out!
        # (lx_call_plan's has no new word)
        p.def@ if out p.added@ da_push out! end
        all if p.spots@ da_len for i in out p.spots@ i da_get da_push out! end end
        out q( __lx_later ) da_sort_by
    end
end

#__lx_later [*, a:LxSpot | b:LxSpot] -> [* | order:int]
# Compares two cells' changes: the later in the text first.
word __lx_later
    let a:LxSpot b:LxSpot in b.from@ a.from@ - end
end

#lx_apply [*, p:LxPlan | all:flag] -> [*, text:ptr | len:int]
# The document's text with the plan's changes made (lx_edits), a new string.
word lx_apply
    lx_edits ll_doc_text @ ll_doc_n @ str_copy
    let edits a n in
        edits da_len for i in
            edits i da_get
            let s:LxSpot in
                n s.calln@ + strbuf_new a s.from@ strbuf_append s.call@ s.calln@ strbuf_append
                a s.to@ + n s.to@ - strbuf_append strbuf_detach
                a n str_free n! a!
            end
        end
        edits da_free
        a n
    end
end

#lx_inline [* | p:LxPlan] -> [*]
# The new word is to be `inline`: the program stays as fast as it was.
word lx_inline
    let p:LxPlan in
        p.def@ 0 == if ret end
        # (after its comment, whose first line is the only one before `word`)
        p.def@ p.defn@ 10 index_of_byte 1 +
        let at in
            while p.def@ at + u8@ 32 == p.def@ at + u8@ 9 == or do at 1 + at! end
            p.def@ at + p.defn@ at - "word " starts_with? if
                p.defn@ 8 + strbuf_new p.def@ at strbuf_append "inline " strbuf_append p.def@ at + p.defn@ at - strbuf_append
                strbuf_detach p.def@ p.defn@ str_free p.defn! p.def!
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  A word that is there already
# ---------------------------------------------------------------------------

#__lx_call_spot [*, p:LxPlan, i:int | e:int] -> [* | s:LxSpot]
# The tokens i to e replaced by the plan's word.
word __lx_call_spot
    LxSpot.size halloc
    let p:LxPlan i e s:LxSpot in
        i __lx_start s.from! e __lx_end s.to! 0 s.name_at!
        p.name@ p.namen@ str_copy s.calln! s.call!
        s
    end
end

#lx_call_plan [*, from:int, to:int, name:ptr | name_len:int] -> [* | p:LxPlan]
# The plan to call a word there is where the document's code between two
# places is all of that word's body; the same tokens elsewhere are its `spots`
# already.  The word itself is left alone.
word lx_call_plan
    LxPlan.size halloc
    let from to na nn p:LxPlan in
        p LxPlan.size 0 memset_bytes
        na nn str_copy p.namen! p.name!
        8 da_new p.spots!
        0 __lx_file!
        from p.from_at! to p.to_at!
        na nn ll_find
        let w in
            w 0 < if p "there is no word '" na nn str_cat "' here: its file is not imported" __lx_cat __lx_no p ret end
            p from to __lx_pick_tokens p.why@ if p ret end
            p.s0@ __lx_word_at dup p.def_no!
            let d in
                d 0 < if p "the code is not in a word's body" __lx_say_no p ret end
                d ll_def_name na nn streq if p "the code is the word itself" __lx_say_no p ret end
            end
            p p.s0@ p.s1@ __lx_call_spot p.spot!
            0
            let i in
                while i __lx_toks @ ll_ntoks < do
                    i p.s0@ == if p.s1@ 1 + i! continue end
                    i p.s0@ p.s1@ __lx_same_tokens
                    let e in
                        e 0 < i p.s0@ < e p.s0@ >= and or if i 1 + i! continue end
                        i __lx_word_at dup 0 >= if ll_def_name na nn streq not else drop 0 end if
                            p.spots@ p i e __lx_call_spot da_push p.spots!
                        end
                        e 1 + i!
                    end
                end
            end
        end
        p
    end
end

# ---------------------------------------------------------------------------
#  The words of the document, for who compares two texts of it
# ---------------------------------------------------------------------------

#lx_word_places [* | d:int] -> [*, at:int, word:int, name:int | end:int]
# Where the document's word d is: its comment and modifiers from AT, its
# `word`, its name, and after its `end`.
word lx_word_places
    let d in
        0 __lx_file!
        d __lx_place d __lx_def_tok __lx_start d 4 ll_def d ll_body nip __lx_end
    end
end

#lx_word_inline? [* | d:int] -> [* | flag:flag]
word lx_word_inline? 0 __lx_file! __lx_mods 1 band end
