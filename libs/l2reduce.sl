# l2reduce.sl: makes an L2 program smaller while something stays true of it
#
#   path text q( still-fails? ) rd_new let r:Reducer in
#       4 r.jobs!
#       r rd_run                     # r.text@ is the smallest it found
#   end
#
# The quotation ([*, addr | len] -> [* | flag]) says whether a smaller text
# still does what the first one did.  It runs in a child process, r.jobs of
# them at a time, so it may do anything to its own memory; what it writes
# outside is its own affair (l2reduce.sl, the tool, gives each a view of the
# files of its own).
#
# What is cut follows the program, not its lines: definitions, imports (a
# local file's words are put in its place), the bodies of words, statements,
# blocks (gone, or without what is around them), the clauses of a match,
# expressions, calls, single tokens; numbers and strings are made small and
# names short at the end.  Most cuts leave the stack as it was: a statement
# is a run of tokens after which it is as deep as before, an expression
# becomes `0`, a call or a whole body the `drop`s and `0`s that its effect
# comes to.  So few of the texts tried do not even compile.
#
# The tries of a pass have an order, and the first that holds is taken, also
# when later ones are done before it: the result does not depend on how many
# run at a time.  A text that did not do is not tried again.
#
# Smaller is measured: a token counts 10, `drop`, `0` and `1` 2 (they stand
# for what is gone), an import of the library as much as 10 tokens, one of a
# local file as much as is in it.  Each change taken makes the sum smaller,
# or the text shorter, or a number smaller.

import stdlib.sl
import hma.sl
import str.sl
import strbuf.sl
import dyn_arr.sl
import smap.sl
import fs.sl
import hash.sl
import quot.sl
import process.sl
import time.sl
import ./l2source.sl
import ./l2fmt.sl

struct Reducer
    field path str          # the program's file, an absolute path
    field text str          # the smallest so far
    field still Quot*        # whether a text still does it
    field jobs int          # how many tries run at a time
    field stop int          # 1: no more tries (a signal's handler may set it)
    field until int         # when to end (monotonic_ns; 0: when nothing gets smaller)
    field loops int         # 1: what may end a loop stays while the loop does
    field pull int          # 1: the words of the library are cut too
    field keep ptr          # names that stay as they are (a string list)
    field shown Quot*        # called with nothing after each change and pass (0: none)
    field runs int          # the tries that ran
    field known int         # those whose answer was known
    field pass str          # what is being tried
end

global __r              # the reduction (a Reducer)
global __seen           # the texts that did not do (a smap of their SHA-256)
global __extra          # what an import of the path counts more (a smap)

# ---------------------------------------------------------------------------
#  The text in pieces
# ---------------------------------------------------------------------------
#
# A pass works on the text's tokens (an :asm body is one for each line). Each
# is there or not, and may have text put before it; what is tried and what
# was taken changes only this, so the places of a pass stay right until it
# ends.

global __base           # the text the pieces are of
global __base_n
global __np
global __from           # the pieces' starts, ends (dyn_arrs)
global __to
global __alive          # 1: it is there
global __put            # the text before it, 2 cells each (0 0: none)
global __piece          # the token's first piece (one more: the number of pieces)

#__add_piece [*, from | to] -> [*]
word __add_piece
    let a b in
        __from @ a da_push __from! __to @ b da_push __to! __alive @ 1 da_push __alive!
        __put @ 0 da_push 0 da_push __put! __np @ 1 + __np!
    end
end

#__pieces [*] -> [*]
# The pieces of the document as it is analysed.
word __pieces
    __from @ if __from @ da_free __to @ da_free __alive @ da_free __put @ da_free __piece @ da_free end
    0 _ll_ftext __base_n! __base!
    64 da_new __from! 64 da_new __to! 64 da_new __alive! 64 da_new __put! 64 da_new __piece! 0 __np!
    0 _ll_ftoks let t in
        t ll_ntoks for i in
            __piece @ __np @ da_push __piece!
            t i 0 ll_tok t i 1 ll_tok let a b in
                t i 4 ll_tok LK_ASM == if
                    # (its lines)
                    a let s in
                        begin
                            while s b < if __base @ s + u8@ 32 <= else 0 end do s 1 + s! end
                            s b >= if break end
                            s let e in
                                while e b < if __base @ e + u8@ '\n' != else 0 end do e 1 + e! end
                                s e __add_piece e s!
                            end
                        again
                    end
                else a b __add_piece end
            end
        end
    end
    __piece @ __np @ da_push __piece!
end

#__line_indent [* | at] -> [* | n]
# How many spaces the line of the offset begins with.
word __line_indent
    let at in
        while at 0 > if __base @ at + 1 - u8@ '\n' != else 0 end do at 1 - at! end
        at let e in
            while e __base_n @ < if __base @ e + u8@ ' ' == else 0 end do e 1 + e! end
            e at -
        end
    end
end

#__space [*, sb, last, at | next?] -> [*]
# What is between the last text written (it ended at LAST; -1: none) and that at AT:
# as it was when nothing is left out (NEXT?), else a new line or a space.
word __space
    let sb last at next in
        last 0 < if ret end
        __base @ last + at last - 0 max '\n' index_of_byte 0 >= if
            sb "\n" strbuf_append at __line_indent for " " strbuf_append end drop
        elif next if sb __base @ last + at last - 0 max strbuf_append drop
        else sb " " strbuf_append drop end
    end
end

#__render [*, alive | put] -> [*, addr | len]
# The text of the pieces (a new string).
word __render
    let alive put in
        __base_n @ 64 + strbuf_new -1 -1 let sb last lasti in
            __np @ for i in
                __from @ i da_get let at in
                    put i 2 * 1 + da_get let k in
                        k if
                            sb last at 0 __space
                            sb put i 2 * da_get k strbuf_append drop
                            at last! -1 lasti!
                        end
                        alive i da_get if
                            k if sb " " strbuf_append drop
                            else sb last at i 1 - lasti == __space end
                            sb __base @ at + __to @ i da_get dup last! at - strbuf_append drop
                            i lasti!
                        end
                    end
                end
            end
            sb "\n" strbuf_append strbuf_detach
        end
    end
end

# ---------------------------------------------------------------------------
#  A change: its edits
# ---------------------------------------------------------------------------
#
# A change is a dyn_arr of edits, 4 cells each: the tokens from A to before B
# go, and the text S (2 cells) comes there; with B = A it only comes, before
# A.  Of an edit whose tokens are gone already nothing is done.

global __changes        # those of the pass being made (a dyn_arr)
global __texts          # the texts made for them (a string list)

#__edit [*, c, a, b | s:str] -> [* | c]
word __edit let c a b s:str in c a da_push b da_push s.ptr da_push s.len da_push end end

#__own [* | s:str] -> [* | s:str]
# A new string that the pass frees when it ends.
word __own 2dup __texts @ -rot strlist_push __texts! end

#__change [* | c] -> [*]
# One more change to try (none without edits).
word __change
    let c in c da_len if __changes @ c da_push __changes! else c da_free end end
end

#__cut [*, a | b] -> [*]
# The tokens from A to before B gone.
word __cut let a b in 4 da_new a b "" __edit __change end end

#__apply [*, c, alive | put] -> [* | changed]
word __apply
    let c alive put in
        0 let any in
            c da_len 4 / for i in
                __piece @ c i 4 * da_get da_get __piece @ c i 4 * 1 + da_get da_get
                c i 4 * 2 + da_get c i 4 * 3 + da_get let a b s n in
                    a b == if
                        a __np @ < if alive a da_get else 0 end n and if
                            put a 2 * 1 + da_get if
                                s n " " str_cat __own put a 2 * da_get put a 2 * 1 + da_get str_cat __own n! s!
                            end
                            put a 2 * s da_set_at put a 2 * 1 + n da_set_at 1 any!
                        end
                    else
                        0 b a - 0 max for j in alive a j + da_get or put a j + 2 * 1 + da_get or end if
                            b a - for j in
                                alive a j + 0 da_set_at put a j + 2 * 1 + 0 da_set_at
                            end
                            put a 2 * s da_set_at put a 2 * 1 + n da_set_at 1 any!
                        end
                    end
                end
            end
            any
        end
    end
end

# ---------------------------------------------------------------------------
#  How large a text is
# ---------------------------------------------------------------------------

#__local [* | path:str] -> [*, file:str | found]
# The file beside the program that an import names (a new string, or 0 0);
# not one of the library.
word __local __r @ let r:Reducer in r.path@ path_dir end __local_from end

#__local_from [*, path:str | dir:str] -> [*, file:str | found]
# As __local, for an import in a file of that folder.
word __local_from
    let p:str d:str in
        d p path_from realpath let f:str err in
            err 0 == if
                f is_file? if
                    ll_root @ ll_root_n @ "/" str_cat f 2over starts_with? if
                        f ll_root @ ll_root_n @ "/stdlib/" str_cat starts_with?
                        f ll_root @ ll_root_n @ "/libs/" str_cat starts_with? or not
                    else 1 end
                    -rot str_free
                    if f 1 ret end
                end
            end
            f str_free 0 0 0
        end
    end
end

global __w_dir          # the folder of the local file that is weighed (0: the program)
global __w_dirn

#__file_weight [* | path:str] -> [* | w]
# What the tokens of a local file count, and those of the local ones it imports.
word __file_weight
    let p:str in
        __extra @ p smap_get if nip ret end 2drop
        __extra @ p 0 smap_set __extra!
        p file_read not if 2drop 0 ret end
        let t:str in
            # (what it imports is named from its own folder)
            __w_dir @ __w_dirn @ p path_dir __w_dirn! __w_dir!
            t __weight -rot __w_dirn! __w_dir!
            let w in __extra @ p w smap_set __extra! t str_free w end
        end
    end
end

#__import_weight [* | path:str] -> [* | w]
word __import_weight
    let p:str in
        p __w_dirn @ if __w_dir @ __w_dirn @ __local_from else __local end if 2dup __file_weight -rot str_free ret end 2drop
        __r @ Reducer.pull@ if 1000000 else 80 end
    end
end

global __w_num          # what the numbers of the text come to

#__weight [* | text:str] -> [* | w]
word __weight
    let s:str in
        s ll_tokens 0 0 let t w num in
            t ll_ntoks for i in
                s t i ll_text let a n in
                    t i 4 ll_tok match
                        [LK_COMMENT] => 5
                        [LK_PUNCT] => 2
                        [LK_STRING | LK_QUOTE | LK_ASM] => n 2 > if 10 n 8 / + else 4 end
                        [_] =>
                            a n "drop" streq a n "0" streq or a n "1" streq or if 2
                            elif a n parse_int if abs 1000 min num + num! 6
                            else
                                drop
                                a n "import" streq t i 3 ll_tok 0 == and i 1 + t ll_ntoks < and if
                                    s t i 1 + ll_text __import_weight 10 +
                                else 10 end
                            end
                    end w + w!
                end
            end
            t da_free num __w_num! w
        end
    end
end

#__measure [* | text:str] -> [* | m]
# How large the text is, as one number.
word __measure
    let s:str in
        s __weight 24 shl s.len 0xffffff min + 16 shl __w_num @ 0xffff min +
    end
end

# ---------------------------------------------------------------------------
#  The tries
# ---------------------------------------------------------------------------

struct __Try
    field at int            # which of the pass's changes
    field pid Pid           # the child that looks at it
    field holds int         # what it found (-1: not yet)
    field text str
end

global __tries          # those that run or wait for one before them, in order (a dyn_arr)
global __size           # what the text measures now
global __once           # 1: the first change that holds ends the pass
global __gone           # 1: a change was taken in this pass
global __any            # ... in this round

#__key [*, text:str | out:ptr] -> [*]
word __key sha256 end

#__over? [*] -> [* | flag]
# Whether to end.
word __over?
    __r @ let r:Reducer in
        r.stop@ if 1 ret end
        r.until@ if monotonic_ns r.until@ > else 0 end
    end
end

#__start [*, i | text:str] -> [*]
# A child that looks at the text.
word __start
    let i s:str in
        __Try.size halloc let t:__Try in
            i t.at! s t.text! -1 t.holds!
            __r @ let r:Reducer in
                r.runs@ 1 + r.runs!
                fork let pid in
                    pid 0 == if
                        0 0 syscall.setpgid ignore
                        # (it goes when this program does, and a Ctrl-C is this one's affair)
                        1 9 0 0 0 syscall.prctl ignore
                        s r.still@ qcall if 0 else 1 end exit
                    end
                    pid 0 < if "l2 reduce: cannot start a process\n" ewrite_buf 2 exit end
                    pid pid syscall.setpgid ignore
                    pid t.pid!
                end
            end
            __tries @ t da_push __tries!
        end
    end
end

#__drop_try [* | t:__Try] -> [*]
word __drop_try
    let t:__Try in
        t.pid@ if t.pid@ 9 kill_tree ignore t.pid@ 9 kill ignore t.pid@ 0 waitpid ignore ignore end
        t.text@ str_free t hfree
    end
end

#__drop_tries [*] -> [*]
word __drop_tries
    __tries @ let l in l da_len for i in l i da_get __drop_try end l da_clear drop end
end

#__look [*] -> [*]
# Waits until one of the children has ended (or the search is over).
word __look
    begin
        0 let done in
            __tries @ let l in
                l da_len for i in
                    l i da_get let t:__Try in
                        t.pid@ if
                            t.pid@ 1 waitpid let got status in
                                got 0 != if
                                    0 t.pid! got 0 > status 0 == and t.holds! 1 done!
                                end
                            end
                        end
                    end
                end
            end
            done __over? or if break end
        end
        1 sleep_ms
    again
end

#__tell [*] -> [*]
word __tell __r @ let r:Reducer in r.shown@ if r.shown@ qcall end end end

#__try_all [*] -> [*]
# Tries the pass's changes one after the other, and keeps those with which it
# still holds.
word __try_all
    __changes @ da_len 0 let n k in
        0 __gone!
        begin
            # (as many as may run)
            while k n < if __tries @ da_len __r @ Reducer.jobs@ < __over? not and else 0 end do
                __alive @ da_clone __put @ da_clone let alive put in
                    __changes @ k da_get alive put __apply if
                        alive put __render let s:str in
                            s __measure __size @ >= if s str_free
                            else
                                32 halloc let key in
                                    s key __key
                                    __seen @ key 32 smap_has? nip key hfree if
                                        __r @ let r:Reducer in r.known@ 1 + r.known! end s str_free
                                    else k s __start end
                                end
                            end
                        end
                    end
                    alive da_free put da_free
                end
                k 1 + k!
            end
            __tries @ da_len 0 == __over? or if break end
            __look
            begin
                __tries @ da_len 0 == if break end
                __tries @ 0 da_get let t:__Try in
                    t.holds@ -1 == if break end
                    t.holds@ if
                        __changes @ t.at@ da_get __alive @ __put @ __apply drop
                        __once @ if n else t.at@ 1 + end k! 1 __gone! 1 __any!
                        __r @ let r:Reducer in r.text@ str_free t.text@ str_copy r.text! end
                        t.text@ __measure __size!
                        __drop_tries __tell
                        break
                    end
                    32 halloc let key in t.text@ key __key __seen @ key 32 1 smap_set __seen! key hfree end
                    __tries @ 0 da_remove drop drop t __drop_try
                end
            again
        again
        __drop_tries
    end
end

#__groups [*] -> [*]
# The changes one by one become: all together, the halves, the quarters, ...
# and one by one at last.
word __groups
    __changes @ let one in
        one da_len let n in
            n 2 < if ret end
            n 2 * da_new n let all g in
                begin
                    n g + 1 - g / for i in
                        8 da_new let c in
                            g for j in
                                i g * j + let k in
                                    k n < if one k da_get let e in c e da_data e da_len da_extend c! end end
                                end
                            end
                            all c da_push all!
                        end
                    end
                    g 1 == if break end
                    g 1 + 2 / g!
                again
                all __changes!
            end
            n for i in one i da_get da_free end one da_free
        end
    end
end

#__pass [* | name:str] -> [*]
# Begins a pass.
word __pass __r @ let r:Reducer in r.pass! end 64 da_new __changes! strlist_new __texts! end

#__read [*] -> [*]
# The smallest text read: its pieces, definitions and blocks.
word __read
    __r @ let r:Reducer in
        r.path@ r.text@ str_copy __set_text
        __pieces __blocks
    end
end

global __doc            # the text the analysis is of
global __doc_n

#__set_text [*, path:str | text:str] -> [*]
# Analyses the text (a new string, kept until the next).
word __set_text
    let p:str t:str in
        __doc @ __doc_n @ let old:str in
            p t old.ptr if ll_reanalyse else ll_analyse end
            t __doc_n! __doc!
            old.ptr if old str_free end
        end
    end
end

#__do [*] -> [*]
# Tries what the pass has, and reads the text again when something was taken.
word __do
    __over? not if __tell __try_all else 0 __gone! end
    __changes @ let l in l da_len for i in l i da_get da_free end l da_free end
    __gone @ if __read end
    __texts @ let l in l strlist_len for i in l i strlist_get str_free end l strlist_free end
end

# ---------------------------------------------------------------------------
#  The blocks of the program
# ---------------------------------------------------------------------------
#
# A word's body is a run of nodes: a token, or a block with the runs in it.
# Of each it is known what it does to the stack: how far down it reaches
# (dip) and how much deeper the stack is after it (net), from the effects of
# the words called.

const NK_TOKEN 0
const NK_CALL 1         # a token that calls a word (def: its definition)
const NK_IF 2           # runs: the ways, before an elif's the condition
const NK_WHILE 3        # condition, body
const NK_BEGIN 4
const NK_FOR 5
const NK_LET 6
const NK_MATCH 7        # the clauses' bodies
const NK_TRY 8          # body, catch's, finally's
const NK_DEFER 9
const NK_SCOPE 10       # arena-scope and such
const NK_GROUP 11       # q( ), [ ], { }: one cell

struct __Node
    field kind int
    field from int          # its tokens
    field to int
    field dip int
    field net int
    field known int         # whether dip and net are
    field leaves int        # what is after it does not run (ret, break)
    field def int
    field runs ptr          # the runs in it (a dyn_arr), 0
    field body int          # a let's: the token after its in
end

struct __Run
    field from int
    field to int
    field nodes ptr         # a dyn_arr
    field dip int
    field net int
    field known int
    field leaves int
    field cond int          # 1: a condition: it leaves a cell
    field level int         # how many blocks it is in
    field start int         # a clause's: its pattern's [
end

struct __Loop
    field from int
    field to int
    field cond_from int     # what decides whether it goes on
    field cond_to int
end

global __mem            # what the tree is made of, freed together
global __runs           # every run of the program (a dyn_arr)
global __nodes          # every node with runs in it, and every call
global __loops
global __names          # the locals in scope: 3 cells each: name, cells
global __at             # the token being read
global __end            # the end of the body
global __mine           # the program's own definitions by their names (a smap)
global __eff            # what each definition takes and leaves, 2 cells (-1: not known)

#__new [* | size] -> [* | p]
word __new halloc dup __mem @ swap da_push __mem! end

#__new_da [*] -> [* | l]
# A dyn_arr of the tree's.  (It may move as it grows: it is freed by its owner.)
word __new_da 4 da_new end

#__free_tree [*] -> [*]
word __free_tree
    __mem @ 0 == if ret end
    __nodes @ let l in l da_len for i in l i da_get let d:__Node in d.runs@ if d.runs@ da_free end end end l da_free end
    __runs @ let l in l da_len for i in l i da_get __Run.nodes@ da_free end l da_free end
    __mem @ let l in l da_len for i in l i da_get hfree end l da_free end
    __loops @ da_free __names @ da_free __eff @ da_free 0 __mem!
end

global __file           # the file whose tokens are read (0: the program)

#__tk [* | i] -> [* | s:str]
word __tk __file @ swap _ll_tok_text end

#__word? [*, i | s:str] -> [* | flag]
# Whether token i is that word.
word __word? let i a n in i __file @ _ll_ftoks ll_ntoks >= if 0 ret end i __tk a n streq end end

#__effect [* | def] -> [*, ins | outs]
# How many cells the definition takes and leaves; -1 -1 when it is not known.
word __effect
    let d in
        __eff @ d 2 * da_get dup -2 != if __eff @ d 2 * 1 + da_get ret end drop
        d ll_effect d ll_def_name _ll_items let a b ok in
            ok if a strlist_len b strlist_len a strlist_free b strlist_free else -1 -1 end
        end
        let a b in __eff @ d 2 * a da_set_at __eff @ d 2 * 1 + b da_set_at a b end
    end
end

#__name_push [*, name:str | cells] -> [*]
word __name_push let a n k in __names @ a da_push n da_push k da_push __names! end end

#__name_find [* | name:str] -> [* | cells]
# The cells of the local of that name, 0 when there is none.
word __name_find
    let a n in
        __names @ let l in
            l da_len 3 / for i in
                l da_len i 1 + 3 * - let j in
                    l j da_get l j 1 + da_get a n streq if l j 2 + da_get ret end
                end
            end
        end
        0
    end
end

#__cells [*, d:__Node, dip | net] -> [*]
word __cells let d:__Node dip net in dip d.dip! net d.net! 1 d.known! end end

#__token_effect [* | d:__Node] -> [*]
# What a single token does to the stack.
word __token_effect
    let d:__Node in
        d.from@ __tk let a n in
            0 d.from@ _ll_tok_kind match
                [LK_STRING] => d 0 2 __cells ret
                [LK_CHAR] => d 0 1 __cells ret
                [LK_WORD] =>
                [_] => ret
            end
            a n _ll_number? if d 0 1 __cells ret end
            a n __name_find dup if d 0 rot __cells ret end drop
            a n "ret" streq a n "break" streq or a n "continue" streq or if 1 d.leaves! d 0 0 __cells ret end
            a u8@ '&' == n 1 > and if d 0 1 __cells ret end
            a n + 1 - u8@ '!' == if
                a n 1 - __name_find dup if d swap dup 0 swap - __cells ret end drop
            end
            0 d.from@ _ll_leaves? d.leaves!
            NK_CALL d.kind!
            a n ll_find -1 d.def! let f in
                f 0 >= if
                    f d.def!
                    f 2 ll_def match
                        [LD_CONST | LD_GLOBAL | LD_MEMBER] => d 0 1 __cells ret
                        [_] =>
                    end
                    f __effect let i o in i 0 >= if d i o i - __cells end end
                    ret
                end
            end
            # (p.x@, s.len: a local's)
            a n '.' index_of_byte let dot in
                dot 0 > if
                    a dot __name_find 0 == if ret end
                    NK_TOKEN d.kind!
                    a dot + 1 + n dot - 1 - 2dup "ptr" streq -rot "len" streq or if d 0 1 __cells ret end
                    0 d.from@ ll_field_def let f in
                        f 0 < if ret end
                        f __effect let i o in i 1 >= if d i 1 - o i 1 - - __cells end end
                    end
                    ret
                end
            end
            # (a global's words)
            a n ll_global_part if
                NK_TOKEN d.kind!
                a n + 1 - u8@ '@' == if d 0 1 __cells else d 1 -1 __cells end
            end
        end
    end
end

#__add [*, w:__Run | d:__Node] -> [*]
# The node at the run's end.
word __add
    let w:__Run d:__Node in
        w.nodes@ d da_push w.nodes!
        d.known@ not if 0 w.known! end
        w.leaves@ if ret end
        w.dip@ d.dip@ w.net@ - max w.dip! w.net@ d.net@ + w.net!
        d.leaves@ if 1 w.leaves! end
    end
end

#__run_new [* | level] -> [* | w:__Run]
word __run_new
    let level in
        __Run.size __new let w:__Run in
            w __Run.size 0 memset
            __at @ w.from! __new_da w.nodes! 1 w.known! level w.level!
            __runs @ w da_push __runs!
            w
        end
    end
end

#__divides? [*] -> [* | flag]
# Whether the token ends the run it is in: the word is a block's.
word __divides?
    0 __at @ _ll_tok_kind LK_WORD != if
        # (a clause's `[...] =>`, a ) or ])
        __at @ "]" __word? __at @ ")" __word? or __at @ "}" __word? or if 1 ret end
        0 __at @ __end @ _ll_clause_end 0 >= ret
    end
    "end again else elif catch finally do =>" __at @ __tk _ll_word_in?
end

#__run [* | level] -> [* | w:__Run]
# The run at the token, to the word that ends it.
word __run
    let level in
        level __run_new let w:__Run in
            while __at @ __end @ < if __divides? not else 0 end do
                0 __at @ _ll_tok_kind LK_COMMENT == if __at @ 1 + __at!
                else w level __node __add end
            end
            __at @ w.to!
            w
        end
    end
end

#__take [* | s:str] -> [* | flag]
# Goes over the token when it is that word.
word __take
    let s:str in
        __at @ __end @ < if __at @ s __word? else 0 end dup if __at @ 1 + __at! end
    end
end

#__first_net [* | l] -> [* | net]
# The net of the first run whose end is reached.
word __first_net
    let l in
        l da_len for i in l i da_get let w:__Run in w.cond@ w.leaves@ or not if w.net@ ret end end end
        0
    end
end

#__sum [*, d:__Node, dip | net] -> [*]
# The block's effect: it takes DIP cells itself, then its runs begin.
word __sum
    let d:__Node dip net in
        d.runs@ let l in
            1 let ok in
                l da_len for i in
                    l i da_get let w:__Run in
                        w.known@ not if 0 ok! end
                        dip w.dip@ + d.dip@ max d.dip!
                    end
                end
                d.dip@ dip max d.dip! net dip - d.net! ok d.known!
            end
        end
    end
end

#__run_in [*, d:__Node | level] -> [* | w:__Run]
# One more run of the block.
word __run_in
    let d:__Node level in
        level 1 + __run let w:__Run in d.runs@ w da_push d.runs! w end
    end
end

#__names_header [*] -> [* | cells]
# The names from the token to `in`, in scope from here on.
word __names_header
    0 let cells in
        while __at @ __end @ < do
            "in" __take if break end
            0 __at @ _ll_tok_kind LK_WORD == if
                __at @ __tk let a n in
                    a n ':' index_of_byte let c in
                        c 0 < if a n 1 __name_push cells 1 +
                        else
                            a c + 1 + n c - 1 - "str" streq if 2 else 1 end let k in a c k __name_push cells k + end
                        end cells!
                    end
                end
            end
            __at @ 1 + __at!
        end
        cells
    end
end

#__loop [*, d:__Node, from | to] -> [*]
# A loop that goes on as long as something says so.
word __loop
    let d:__Node a b in
        __Loop.size __new let l:__Loop in
            d.from@ l.from! d.to@ l.to! a l.cond_from! b l.cond_to!
            __loops @ l da_push __loops!
        end
    end
end

#__node_if [*, d:__Node | level] -> [*]
word __node_if
    let d:__Node level in
        begin
            d level __run_in drop
            "elif" __take if
                d level __run_in let w:__Run in 1 w.cond! end
                "if" __take drop
            elif "else" __take if d level __run_in drop break
            else break end
        again
        d 1 d.runs@ __first_net __sum
    end
end

#__node_match [*, d:__Node | level] -> [*]
word __node_match
    let d:__Node level in
        1 let cells in
            begin
                __at @ __end @ >= if break end
                0 __at @ _ll_tok_kind LK_COMMENT == if __at @ 1 + __at! continue end
                0 __at @ __end @ _ll_clause_end let e in
                    e 0 < if break end
                    __at @ __names @ da_len let start up in
                        e start - for k in 0 start k + _ll_tok_kind LK_STRING == if 2 cells! end end
                        0 __at @ __end @ _ll_clause_name let k in
                            k 0 >= if k __tk ':' _ll_cut 1 __name_push end
                        end
                        e 1 + __at!
                        "when" __take if d level __run_in let w:__Run in 1 w.cond! end end
                        "=>" __take not if break end
                        d level __run_in let w:__Run in start w.start! end
                        __names @ up da_truncate __names!
                    end
                end
            again
            d cells d.runs@ __first_net __sum
        end
    end
end

#__node [*, w | level] -> [*, w | d:__Node]
# The node at the token.
word __node
    let level in
        __Node.size __new let d:__Node in
            d __Node.size 0 memset
            __at @ d.from! -1 d.def!
            __at @ __tk __at @ 1 + __at! __names @ da_len let a n up in
                0 d.from@ _ll_tok_kind LK_WORD != if
                    a n "[" streq a n "{" streq or a n "(" streq or if
                        NK_GROUP d.kind! __new_da d.runs! d level __run_in drop
                        __at @ __end @ < if __at @ 1 + __at! end
                        d 0 1 __cells
                        a n "(" streq if 0 d.known! end
                    else d __token_effect end
                elif a n "q" streq __at @ "(" __word? and if
                    __at @ 1 + __at! NK_GROUP d.kind! __new_da d.runs!
                    # (q( a b | ... ): the copies)
                    d level __run_in drop
                    __at @ __end @ < if __at @ 1 + __at! end
                    d 0 1 __cells
                elif a n "if" streq if
                    NK_IF d.kind! __new_da d.runs! d level __node_if "end" __take drop
                elif a n "while" streq if
                    NK_WHILE d.kind! __new_da d.runs!
                    d level __run_in let c:__Run in
                        1 c.cond! "do" __take drop d level __run_in drop "end" __take drop
                        d 0 0 __sum 0 d.net! __at @ d.to! d c.from@ c.to@ __loop
                    end
                elif a n "begin" streq if
                    NK_BEGIN d.kind! __new_da d.runs! d level __run_in drop "again" __take not if "end" __take drop end
                    d 0 0 __sum 0 d.net! __at @ d.to! d 0 0 __loop
                elif a n "let" streq a n "with" streq or if
                    NK_LET d.kind! __new_da d.runs!
                    __names_header let k in
                        __at @ d.body!
                        d level __run_in let b:__Run in "end" __take drop d k b.net@ __sum b.leaves@ d.leaves! end
                    end
                elif a n "match" streq if
                    NK_MATCH d.kind! __new_da d.runs! d level __node_match "end" __take drop
                elif a n "try" streq if
                    NK_TRY d.kind! __new_da d.runs! d level __run_in drop
                    "catch" __take if d level __run_in drop end
                    "finally" __take if d level __run_in drop end
                    "end" __take drop
                    d 0 d.runs@ 0 da_get __Run.net@ __sum
                elif a n "defer" streq if
                    NK_DEFER d.kind! __new_da d.runs! "on-failure" __take drop d level __run_in drop "end" __take drop
                    d 0 0 __cells
                elif "for upto range foreach da_foreach strlist_foreach foreach_gen foreachwith" a n _ll_word_in? if
                    NK_FOR d.kind! __new_da d.runs!
                    __at @ 1 + __end @ < if
                        __at @ 1 + "in" __word? if __at @ __tk 1 __name_push __at @ 2 + __at! end
                    end
                    d level __run_in let b:__Run in
                        "end" __take drop
                        d a n "range" streq if 2 else 1 end 0 __sum
                        # (what the loop gives its body is not known here)
                        a n "for" streq a n "range" streq or if 1 else 0 end d.known@ and d.known!
                    end
                elif "arena-scope task-group task-group-ms and-if or-if" a n _ll_word_in? if
                    NK_SCOPE d.kind! __new_da d.runs!
                    d level __run_in let b:__Run in
                        "end" __take drop
                        "task-group-ms and-if or-if" a n _ll_word_in? let k in
                            d k b.net@ __sum
                            a n "and-if" streq a n "or-if" streq or if 0 d.net! end
                        end
                    end
                elif a n "as" streq if
                    __at @ 1 + __at! d 0 0 __cells
                elif a n "?fail" streq if
                    __at @ 1 + __end @ min __at! d 1 0 __cells
                else d __token_effect end
                __names @ up da_truncate __names!
            end
            __at @ d.to!
            d.runs@ d.kind@ NK_CALL == or if __nodes @ d da_push __nodes! end
            d
        end
    end
end

#__blocks [*] -> [*]
# The runs and nodes of every word of the program.  A word whose comment does
# not say what it does to the stack: what its body does; and once more, for
# those that call it.
word __blocks
    __free_tree
    ll_ndefs 2 * 1 max da_new ll_ndefs 2 * for -2 da_push end
    64 smap_new ll_ndefs for d in d 3 ll_def 0 == if d ll_def_name d smap_set end end let eff mine in
        __mine @ if __mine @ smap_free end
        6 for turn in
            turn if __free_tree end
            eff da_clone __eff! mine __mine! 0 let more in
                256 da_new __mem! 256 da_new __runs! 256 da_new __nodes! 16 da_new __loops! 48 da_new __names!
                ll_ndefs for d in
                    d 3 ll_def 0 == d 2 ll_def LD_WORD == and if
                        d ll_body __end! __at!
                        __at @ __end @ < if 0 __run else 0 end let w:__Run in
                            w __at @ __end @ >= and if
                                # (its only run is the whole body)
                                w.known@ w.leaves@ not and __eff @ d 2 * da_get 0 < and if
                                    d __effect drop -1 == if
                                        eff d 2 * w.dip@ da_set_at eff d 2 * 1 + w.dip@ w.net@ + 0 max da_set_at 1 more!
                                    end
                                end
                            end
                        end
                        begin
                            __at @ __end @ >= if break end
                            # (a word that ends no block here)
                            __at @ 1 + __at!
                            0 __run drop
                        again
                    end
                end
                more not if break end
            end
        end
        eff da_free
    end
end

# ---------------------------------------------------------------------------
#  What is cut: comments, definitions, imports
# ---------------------------------------------------------------------------

#__stub [*, dip | net] -> [* | s:str]
# Words that do to the stack what something with that effect does.
word __stub
    let dip net in
        32 strbuf_new let sb in
            dip for sb "drop " strbuf_append drop end
            dip net + 0 max for sb "0 " strbuf_append drop end
            sb strbuf_detach rtrim __own
        end
    end
end

#__p_comments [* | all?] -> [*]
# The comments; without ALL?, all but those that say a word's effect (the
# other passes need them).
word __p_comments
    let all in
        "comments" __pass
        0 _ll_ftoks ll_ntoks 16 da_new let n c in
            n for i in
                0 i _ll_tok_kind LK_COMMENT == if
                    all if 1 else i __tk "] -> [" contains? not end if
                        c i i 1 + "" __edit c!
                        all if i i 1 + __cut end
                    end
                end
            end
            __changes @ 0 c da_insert __changes!
        end
        __do
    end
end

global __units          # the definitions and what else stands outside of them: 2 cells
                        # each, its first token and the one after its last

#__modifier? [* | s:str] -> [* | flag]
# A word that belongs to the definition before it.
word __modifier?
    "end ; noinline inline pure wrapping must-use noreturn preserve runtime immediate compile-only endif elsedef in do else elif" 2swap _ll_word_in?
end

#__starts? [* | i] -> [* | flag]
# Whether token i begins something outside of the definitions.
word __starts?
    let i in
        __file @ _ll_ftoks let t in
            i 0 > if t i 1 - 2 ll_tok t i 2 ll_tok == else 0 end if 0 ret end
            __file @ i _ll_tok_kind LK_WORD != if 0 ret end
            __file @ i _ll_toplevel? if i __tk _ll_modifier_line? t ll_ntoks i 1 + > and if
                    # (`inline` alone on its line: the definition's before it)
                    t i 1 + 2 ll_tok t i 2 ll_tok == ret
                end 1 ret end
            t i 3 ll_tok 0 == i __tk __modifier? not and
        end
    end
end

#__find_units [*] -> [*]
word __find_units
    __units @ if __units @ da_free end
    32 da_new __file @ _ll_ftoks ll_ntoks -1 let l n first in
        n for i in
            i __starts? if
                # (with the comments right before it)
                i let k in
                    while k 0 > if __file @ k 1 - _ll_tok_kind LK_COMMENT == else 0 end do k 1 - k! end
                    first 0 >= if l first da_push k da_push l! end
                    k first!
                end
            end
        end
        first 0 >= if l first da_push n da_push l! end
        l __units!
    end
end

#__unit_of [* | i] -> [* | u]
# The unit token i is in, or -1.
word __unit_of
    let i in
        __units @ let l in
            0 l da_len 2 / let lo hi in
                while lo hi < do
                    lo hi + 2 / let m in l m 2 * 1 + da_get i <= if m 1 + lo! else m hi! end end
                end
                lo 2 * l da_len < if l lo 2 * da_get i <= if lo ret end end
                -1
            end
        end
    end
end

#__def_unit [* | d] -> [* | u]
word __def_unit let d in 0 d 5 ll_def ll_tok_index __unit_of end end

#__named_def [* | i] -> [* | d]
# The definition of the program that token i names, in one of the ways a name
# is written (&NAME, NAME@, NAME.x), or -1.
word __named_def __tk __def_in end

#__def_in [* | s:str] -> [* | d]
word __def_in
    let a n in
        n 1 > if a u8@ '&' == else 0 end if a 1 + a! n 1 - n! end
        begin
            __mine @ a n smap_get if nip ret end 2drop
            n 1 > not if break end
            a n + 1 - u8@ dup '@' == over '!' == or over '*' == or swap '+' == or if n 1 - n!
            else
                a n "." last_index_of dup 0 <= if drop break end n!
            end
        again
        -1
    end
end

#__reach [*, live, todo | d] -> [* | todo]
# The definition's unit is needed.
word __reach
    let live todo d in
        d 0 < if todo ret end
        d __def_unit let v in
            v 0 >= if live v 8 * + @ not if live v 8 * + 1 ! todo v da_push todo! end end
        end
        todo
    end
end

#__reach_text [*, live, todo | s:str] -> [* | todo]
# The units of what a token names: also the kind after a : and those of an
# effect comment.
word __reach_text
    let live todo s:str in
        live todo s __def_in __reach todo!
        0 0 let i from in
            while i s.len <= do
                i s.len == if 1 else ":*|,[]() " s.ptr i + u8@ index_of_byte 0 >= end if
                    i from > i from - s.len < and if live todo s.ptr from + i from - __def_in __reach todo! end
                    i 1 + from!
                end
                i 1 + i!
            end
        end
        todo
    end
end

#__unreached [* | all?] -> [*]
# The change without the definitions that main does not come to.  ALL?: and
# without what stands outside of definitions, but for imports and what is said of
# a word that is needed.
word __unreached
    let all in
        __units @ da_len 2 / let n in
            n 1 max 8 * halloc 16 da_new n 1 max 8 * halloc let live todo has in
                live n 8 * 0 memset has n 8 * 0 memset
                ll_ndefs for d in
                    d 3 ll_def 0 == if d __def_unit let u in u 0 >= if has u 8 * + 1 ! end end end
                end
                __mine @ "main" smap_get if nip live swap todo swap __reach todo! else 2drop end
                n for u in
                    has u 8 * + @ not if
                        __units @ u 2 * da_get let a in
                            all if a "import" __word? else a "compile-time" __word? not end if live u 8 * + 1 ! todo u da_push todo! end
                        end
                    end
                end
                begin
                    todo da_len 0 == if break end
                    todo da_pop let u in drop
                        __units @ u 2 * 1 + da_get __units @ u 2 * da_get let to from in
                            to from - for k in
                                0 from k + _ll_tok_kind dup LK_WORD == swap LK_COMMENT == or if live todo from k + __tk __reach_text todo! end
                            end
                        end
                    end
                again
                16 da_new let c in
                    n for u in
                        __units @ u 2 * da_get __units @ u 2 * 1 + da_get let a b in
                            live u 8 * + @ not a "compile-time" __word? a 1 + b < and and if
                                a 1 + __named_def dup 0 >= if __def_unit let v in v 0 >= if live v 8 * + @ if live u 8 * + 1 ! end end end else drop end
                            end
                            live u 8 * + @ not if c a b "" __edit c! end
                        end
                    end
                    c __change
                end
                live hfree has hfree todo da_free
            end
        end
    end
end

#__p_unreached [*] -> [*]
# The definitions that main does not come to, all at once.
word __p_unreached
    "words that are not called" __pass
    __find_units
    1 __unreached 0 __unreached
    __do
end

#__p_units [* | imports?] -> [*]
# Definitions, imports and what else stands outside (or only the imports), in
# groups and alone.
word __p_units
    let imports in
        imports if "imports" else "definitions and imports" end __pass
        __find_units
        __units @ let l in
            # (the last first: what is defined there is used by less)
            l da_len 2 / for i in
                l da_len i 1 + 2 * - let u in
                    l u da_get "import" __word? imports not or if l u da_get l u 1 + da_get __cut end
                end
            end
        end
        __groups
        __do
    end
end

#__import_at? [* | i] -> [* | flag]
# An import of a path, with nothing after it.
word __import_at?
    let i in
        i __starts? i "import" __word? and not if 0 ret end
        0 _ll_ftoks ll_ntoks i 2 + > not if 0 _ll_ftoks ll_ntoks i 1 + > ret end
        0 _ll_ftoks i 2 + 2 ll_tok 0 _ll_ftoks i 1 + 2 ll_tok !=
    end
end

#__local_text [*, sb, path:str | seen] -> [*, sb | seen]
# The text of a local file after that of the local files it imports, each
# once, without the lines that import them; the paths of the others as they are.
word __local_text
    let sb p:str seen in
        seen p strlist_has? if sb seen ret end
        seen p str_copy strlist_push seen!
        p file_read not if 2drop sb seen ret end
        let t:str in
            t lines let l in
                l strlist_len for i in
                    l i strlist_get 2dup split_ws let a n ws in
                        0 let taken in
                            ws strlist_len 2 == if ws 0 strlist_get "import" streq if
                                # (from where that file is)
                                ws 1 strlist_get p path_dir __local_from let f:str local in
                                    local if sb f seen __local_text seen! sb! 1 taken! end
                                    f str_free
                                end
                            end end
                            taken not if sb a n strbuf_append "\n" strbuf_append sb! end
                        end
                        ws strlist_free
                    end
                end
                l strlist_free
            end
            t str_free
        end
        sb seen
    end
end

#__p_locals [*] -> [*]
# The local files put in the place of their imports: all together, then each.
word __p_locals
    "the files it imports" __pass
    0 _ll_ftoks ll_ntoks let n in
        strlist_new 16 da_new let seen all in
            n for i in
                i __import_at? if
                    i 1 + __tk __local if
                        let f:str in
                            4096 strbuf_new f seen __local_text seen! strbuf_detach __own let t:str in
                                all i i 2 + t __edit all!
                            end
                            4096 strbuf_new f strlist_new __local_text strlist_free strbuf_detach __own let t:str in
                                4 da_new i i 2 + t __edit __change
                            end
                            f str_free
                        end
                    else 2drop end
                end
            end
            __changes @ 0 all da_insert __changes!
            seen strlist_free
        end
    end
    __do
end

#__p_imports [*] -> [*]
# A module of the library: one of those it imports in its place.
word __p_imports
    "imports" __pass
    0 _ll_ftoks ll_ntoks for i in
        i __import_at? if
            i 1 + __tk ll_root @ ll_root_n @ "stdlib" path_join 2swap path_from let f:str in
                f file_read if
                    __own lines let l in
                        l strlist_len for k in
                            l k strlist_get split_ws let ws in
                                ws strlist_len 2 >= if ws 0 strlist_get "import" streq if
                                    4 da_new i 1 + i 2 + ws 1 strlist_get __own_copy __edit __change
                                end end
                                ws strlist_free
                            end
                        end
                        l strlist_free
                    end
                else 2drop end
                f str_free
            end
        end
    end
    __do
end

#__own_copy [* | s:str] -> [* | s:str]
word __own_copy str_copy __own end

# ---------------------------------------------------------------------------
#  What is cut in the words
# ---------------------------------------------------------------------------

#__loop_ends? [*, a, b | whole?] -> [* | flag]
# Whether the change of the tokens from A to before B could keep a loop around
# them from ending, where that matters (Reducer.loops): then a program that
# hangs would become one that hangs for another reason.  WHOLE?: they are
# statements that go (not an expression that becomes 0).
word __loop_ends?
    let a b whole in
        __r @ Reducer.loops@ not if 0 ret end
        __loops @ let l in
            l da_len for i in
                l i da_get let p:__Loop in
                    p.from@ a <= b p.to@ <= and p.from@ a == b p.to@ == and not and if
                        whole not if 1 ret end
                        p.cond_to@ a > b p.cond_from@ > and if 1 ret end
                        b a - for k in
                            a k + __tk let s n in
                                "break ret ?ret ?fail exit throw end again else elif do" s n _ll_word_in? if
                                    # (of blocks that go whole these do not matter)
                                    s n "end" streq s n "else" streq or s n "elif" streq or s n "do" streq or s n "again" streq or not if 1 ret end
                                end
                                s n + 1 - u8@ '!' == if 1 ret end
                            end
                        end
                    end
                end
            end
        end
        0
    end
end

#__cut_run [*, w:__Run, k | m] -> [*]
# The nodes from K to before M gone.
word __cut_run
    let w:__Run k m in
        w.nodes@ k da_get __Node.from@ w.nodes@ m 1 - da_get __Node.to@ let a b in
            a b 1 __loop_ends? not if a b __cut end
        end
    end
end

const __REACH 400       # how many nodes a statement has at most

#__p_statements [* | level] -> [*]
# The statements of the runs that are that many blocks deep, in groups and
# alone.
word __p_statements
    let level in
        "statements" __pass
        __runs @ let l in
            l da_len for i in
                l i da_get let w:__Run in
                    w.level@ level == if
                        w.nodes@ da_len 0 let n k in
                            while k n < do
                                # (the shortest run of nodes from here that leaves the stack as it was)
                                0 k -1 let net m to in
                                    while m n < m k - __REACH < and do
                                        w.nodes@ m da_get let d:__Node in
                                            d.known@ not d.dip@ net > or if break end
                                            net d.net@ + net!
                                        end
                                        m 1 + m!
                                        net 0 == if m to! break end
                                    end
                                    to 0 > if w k to __cut_run to k! else k 1 + k! end
                                end
                            end
                        end
                    end
                end
            end
        end
        __groups
        __do
    end
end

#__levels [*] -> [* | n]
word __levels
    0 let n in __runs @ let l in l da_len for i in l i da_get __Run.level@ 1 + n max n! end end n end
end

#__p_bodies [*] -> [*]
# The bodies of words: what does the same to the stack in their place.
word __p_bodies
    "bodies of words" __pass
    ll_ndefs for d in
        d 3 ll_def 0 == d 2 ll_def LD_WORD == and if
            d __effect let i o in
                i 0 >= if
                    d ll_body let a b in
                        a b < if 4 da_new a b i o i - __stub __edit __change end
                    end
                end
            end
        end
    end
    __groups
    __do
end

#__p_entry [*] -> [*]
# main calls one of the words and nothing else, the words in their order (the
# called mostly come before their callers).  The bodies are cut already: only
# words with something left in them are tried.
word __p_entry
    "what main calls" __pass
    __mine @ "main" smap_get if nip else 2drop -1 end let m in
        m 0 >= if m ll_body else 0 0 end let a b in
            a b < if
                ll_ndefs for d in
                    d 3 ll_def 0 == d 2 ll_def LD_WORD == and d m != and if
                        d __effect d ll_body let i o from to in
                            i 0 >= to from - i 2 * o + 2 max > and if
                                64 strbuf_new let sb in
                                    i for sb "0 " strbuf_append drop end
                                    sb d ll_def_name strbuf_append drop
                                    o for sb " drop" strbuf_append drop end
                                    m __effect nip 0 > if sb " 0" strbuf_append drop end
                                    4 da_new a b sb strbuf_detach __own __edit __change
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    1 __once! __do 0 __once!
end

#__edit_out [*, c, a | b] -> [* | c]
word __edit_out "" __edit end

#__p_blocks [*] -> [*]
# Blocks without what is around their runs: an if's way, a loop's body once, a
# let without its names, a clause less.
word __p_blocks
    "blocks" __pass
    __nodes @ let l in
        l da_len for x in
            # (the outer ones first)
            l l da_len 1 - x - da_get let d:__Node in
                d.runs@ d.from@ d.to@ let runs a b in
                    a b 0 __loop_ends? runs 0 == or if continue end
                    runs da_len let n in
                        # (whole, with what it takes and leaves)
                        d.known@ if 4 da_new a b d.dip@ 0 max d.net@ __stub __edit __change end
                        d.kind@ match
                            [NK_IF | NK_MATCH | NK_TRY | NK_SCOPE | NK_BEGIN | NK_DEFER | NK_FOR | NK_WHILE] =>
                                n for i in
                                    runs i da_get let w:__Run in
                                        w.cond@ d.kind@ NK_WHILE == or if
                                            d.kind@ NK_WHILE == i 1 == and if
                                                # (the condition and the body once)
                                                runs 0 da_get let c:__Run in
                                                    8 da_new a c.from@ __edit_out c.to@ w.from@ "drop" __edit w.to@ b __edit_out __change
                                                end
                                            end
                                        else
                                            8 da_new
                                            a w.from@ d.kind@ match
                                                [NK_FOR] => a "upto" __word? if "" else "drop" end
                                                [NK_IF | NK_MATCH] => "drop"
                                                [NK_TRY] => i 1 == if "0" else "" end
                                                [_] => ""
                                            end __edit
                                            w.to@ b __edit_out __change
                                            # (what it takes may be gone)
                                            d.kind@ dup NK_IF == over NK_FOR == or swap NK_MATCH == or if
                                                8 da_new a w.from@ __edit_out w.to@ b __edit_out __change
                                            end
                                        end
                                    end
                                end
                            [NK_LET] =>
                                # (its names are read somewhere, or they are drops)
                                runs 0 da_get let w:__Run in
                                    8 da_new a w.from@ d __let_cells 0 over - __stub __edit w.to@ b __edit_out __change
                                end
                            [_] =>
                        end
                        d.kind@ match
                            [NK_IF] =>
                                # (without the way that begins here: an elif's with its condition)
                                n 1 > if
                                    n for i in
                                        runs i da_get let w:__Run in
                                            i n 1 - == if
                                                4 da_new runs i 1 - da_get __Run.to@ w.to@ __edit_out __change
                                            elif w.cond@ if
                                                4 da_new runs i 1 - da_get __Run.to@ runs i 1 + da_get __Run.to@ __edit_out __change
                                            end
                                        end
                                    end
                                end
                            [NK_MATCH] =>
                                n for i in
                                    runs i da_get let w:__Run in
                                        w.cond@ if
                                            # (the guard)
                                            4 da_new w.from@ 1 - w.to@ __edit_out __change
                                        else 4 da_new w.start@ w.to@ __edit_out __change end
                                    end
                                end
                            [NK_TRY] =>
                                n 1 > if 4 da_new runs n 2 - da_get __Run.to@ runs n 1 - da_get __Run.to@ __edit_out __change end
                            [_] =>
                        end
                    end
                end
            end
        end
    end
    __do
end

#__let_cells [* | d:__Node] -> [* | cells]
# How many cells a let takes.
word __let_cells
    let d:__Node in
        0 let k in
            d.body@ d.from@ - for i in
                d.from@ i + let t in
                    0 t _ll_tok_kind LK_WORD == t "let" __word? not and t "with" __word? not and t "in" __word? not and if
                        k t __tk ":str" ends_with? if 2 else 1 end + k!
                    end
                end
            end
            k
        end
    end
end

struct __Span
    field size int          # how many tokens
    field from int
    field to int
    field dip int
    field net int
end

#__p_expressions [*] -> [*]
# Runs of nodes: what they do to the stack in their place, the longest first.
word __p_expressions
    "expressions" __pass
    64 da_new let spans in
        __runs @ let l in
            l da_len for i in
                l i da_get let w:__Run in
                    w.nodes@ da_len let n in
                        n for k in
                            0 0 0 0 let dip net first len in
                                n k - 24 min for j in
                                    w.nodes@ k j + da_get let d:__Node in
                                        d.known@ not d.leaves@ or if break end
                                        dip d.dip@ net - max dip! net d.net@ + net!
                                        j 0 == if d.from@ first! end
                                        d.to@ first - len!
                                        # (only what is shorter than it: a drop or a 0 counts little)
                                        dip net + 0 max dip + len 4 * <= j 0 > d.kind@ NK_TOKEN != or d.to@ d.from@ - 1 > or and
                                        dip 3 < and dip net + 3 < and if
                                            __Span.size __new let s:__Span in
                                                len s.size! first s.from! d.to@ s.to! dip s.dip! net s.net!
                                                spans s da_push spans!
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
        spans q( let a:__Span b:__Span in b.size@ a.size@ - end ) da_sort_by spans!
        spans da_len for i in
            spans i da_get let s:__Span in
                s.from@ s.to@ 0 __loop_ends? not if
                    4 da_new s.from@ s.to@ s.dip@ s.net@ __stub __edit __change
                end
            end
        end
        spans da_free
    end
    __do
end

#__mentions [*, name:str | i] -> [* | flag]
# Whether token i is the name, or a call of it by address or a word of it.
word __mentions
    __tk let a n b bn in
        a n b bn streq if 1 ret end
        bn n > if b bn a n index_of dup 0 >= else 0 0 end if
            let p in
                p 0 == if 1 else b p + 1 - u8@ dup '&' == swap '.' == or end
                p n + bn == if 1 else b p n + + u8@ dup '@' == over '!' == or over '.' == or over ':' == or over '+' == or over '*' == or swap 39 == or end
                and ret
            end
        end drop
        0
    end
end

#__p_calls [*] -> [*]
# A word gone, with drops and 0s where it was called; and the body of one that
# is called once in the place of the call.
word __p_calls
    "calls" __pass
    __find_units
    0 _ll_ftoks ll_ntoks let nt in
        ll_ndefs for d in
            d 3 ll_def 0 == d 2 ll_def dup LD_WORD == swap LD_ASM == or and d ll_def_name "main" streq not and if
                d __effect d __def_unit let i o u in
                    u 0 >= if
                        __units @ u 2 * da_get __units @ u 2 * 1 + da_get 8 da_new 0 -1 let a b c calls at in
                            nt for t in
                                t a < t b >= or if d ll_def_name t __mentions if
                                    # (outside of the words, as `compile-time NAME`: all of that)
                                    t __unit_of let v in
                                        v 0 < if continue end
                                        __units @ v 2 * da_get "compile-time" __word? if
                                            c __units @ v 2 * da_get __units @ v 2 * 1 + da_get __edit_out c!
                                        else
                                            t __tk d ll_def_name streq if calls 1 + calls! t at! i 0 >= if c t t 1 + i o i - __stub __edit c! end
                                            else c t t 1 + "0" __edit c! end
                                        end
                                    end
                                end end
                            end
                            i 0 >= calls 0 == or __calls_ok? and if c a b __edit_out __change else c da_free end
                            calls 1 == d 2 ll_def LD_WORD == and if
                                d ll_body let from to in
                                    0 let rets in
                                        to from - for k in from k + "ret" __word? from k + "?ret" __word? or if 1 rets! end end
                                        rets not from to < and if
                                            0 _ll_ftoks from 0 ll_tok 0 _ll_ftoks to 1 - 1 ll_tok let s e in
                                                8 da_new at at 1 + __base @ s + e s - __edit a b __edit_out __change
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    __do
end

#__calls_ok? [*] -> [* | flag]
# Whether a call may become a 0 (in a loop it may be what ends it).
word __calls_ok? __r @ Reducer.loops@ not __loops @ da_len 0 == or end

#__p_tokens [*] -> [*]
# Up to three tokens or lines of assembly, whatever they are.
word __p_tokens
    "tokens" __pass
    0 _ll_ftoks ll_ntoks let n in
        3 for g in
            3 g - let k in
                n for i in
                    i k + n <= i i k + 0 __loop_ends? not and if i i k + __cut end
                end
            end
        end
    end
    __do
end

#__p_lines [*] -> [*]
# The lines outside of words (fields, members, assembly), in groups and alone.
word __p_lines
    "lines of definitions" __pass
    __find_units
    __units @ let l in
        l da_len 2 / for u in
            l u 2 * da_get l u 2 * 1 + da_get let a b in
                while a b < if 0 a _ll_tok_kind LK_COMMENT == else 0 end do a 1 + a! end
                a b < if a "word" __word? a "import" __word? or not else 0 end if
                    0 _ll_ftoks let t in
                        a let s in
                            b a - 1 + for k in
                                a k + let i in
                                    i b == if 1 else t i 2 ll_tok t s 2 ll_tok != end if
                                        s a != i b < and if s i __cut end
                                        i s!
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    __groups
    __do
end

#__p_asm [*] -> [*]
# The lines of :asm bodies, in groups and alone.
word __p_asm
    "assembly" __pass
    0 _ll_ftoks let t in
        t ll_ntoks for i in
            t i 4 ll_tok LK_ASM == if
                0 _ll_ftext drop t i 0 ll_tok + t i 1 ll_tok t i 0 ll_tok - 2 - 0 max let a n in
                    a 1 + n lines let l in
                        l strlist_len 1 max let g in
                            begin
                                l strlist_len g + 1 - g / for h in
                                    n 16 + strbuf_new "{" strbuf_append let sb in
                                        l strlist_len for k in
                                            k g / h != if sb l k strlist_get strbuf_append "\n" strbuf_append sb! end
                                        end
                                        4 da_new i i 1 + sb "}" strbuf_append strbuf_detach __own __edit __change
                                    end
                                end
                                g 1 <= if break end
                                g 1 + 2 / g!
                            again
                        end
                        l strlist_free
                    end
                end
            end
        end
    end
    __do
end

#__p_unread [*] -> [*]
# A name of a let that nothing reads, and with it, when it is a word's input,
# the input: its cell is dropped before.
word __p_unread
    "names that are not read" __pass
    __nodes @ let l in
        l da_len for x in
            l x da_get let d:__Node in
                d.kind@ NK_LET != if continue end
                d __let_cells d.body@ d.from@ - 2 - let cells names in
                    d.from@ d.to@ 0 __loop_ends? if continue end
                    names for j in
                        d.from@ 1 + j + let t in
                            t __tk ':' _ll_cut 1 let a n used in
                                # (only plain names: the cells above it are then as many as the names)
                                cells names != if 0 used! else
                                    0 used!
                                    d.to@ d.body@ - for k in
                                        a n d.body@ k + __mentions if 1 used! break end
                                    end
                                    used not used!
                                end
                                used if
                                    names 1 - j - match [0] => "drop" [1] => "nip" [2] => "rot drop" [_] => "" end let s:str in
                                        s.len if
                                            16 da_new let c in
                                                c names 1 == if
                                                    d.from@ d.body@ s __edit d.to@ 1 - d.to@ __edit_out
                                                else d.from@ d.from@ s __edit t t 1 + __edit_out end c!
                                                c __change
                                                d s j names __input_gone
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    __do
end

#__input_gone [*, d:__Node, s:str, j | names] -> [*]
# The same where the let is the first in a word and takes its inputs: input j
# gone from its effect too, and S before each call.
word __input_gone
    let d:__Node s:str j names in
        d.from@ 1 - let head in
            ll_ndefs for f in
                f 3 ll_def 0 == f 2 ll_def LD_WORD == and if else continue end
                f ll_body drop d.from@ != if continue end
                f __effect drop names != if break end
                f ll_def_name let a n in
                    head while dup 0 >= if 0 over _ll_tok_kind LK_COMMENT == not else 0 end do 1 - end let h in
                        h 0 < if break end
                        h __tk let c:str in
                            c "[" index_of c "]" index_of let p q in
                                p 0 < q p < or c a n contains? not or if break end
                                c.ptr p + 1 + q p - 1 - "|" "," replace "," split 64 strbuf_new "[" strbuf_append 0 let items sb at in
                                    items strlist_len 1 - let left in
                                        items strlist_len for i in
                                            i j 1 + != if
                                                at if at 1 + left == if " | " else ", " end sb -rot strbuf_append drop end
                                                sb items i strlist_get trim strbuf_append drop at 1 + at!
                                            end
                                        end
                                    end
                                    items strlist_free
                                    16 da_new
                                    h h 1 + c.ptr p sb strbuf_detach __own str_cat __own c.ptr q + c.len q - str_cat __own __edit
                                    names 1 == if d.from@ d.body@ __edit_out d.to@ 1 - d.to@ __edit_out
                                    else d.from@ 1 + j + d.from@ 2 + j + __edit_out end
                                    let e in
                                        0 _ll_ftoks ll_ntoks for i in
                                            0 i _ll_tok_kind LK_WORD == i head > i 1 - "word" __word? not or and if
                                                i __tk a n streq i "word" __word? not and i head != and if e i i s __edit e! end
                                            end
                                        end
                                        e __change
                                    end
                                end
                            end
                        end
                    end
                end
                break
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Numbers, strings, names
# ---------------------------------------------------------------------------

#__p_numbers [*] -> [*]
word __p_numbers
    "numbers" __pass
    0 _ll_ftoks ll_ntoks let n in
        n for i in
            0 i _ll_tok_kind LK_WORD == if i __tk parse_int swap 1 band drop else 0 end
            0 i _ll_tok_kind LK_CHAR == or if
                i i 1 + 0 __loop_ends? not if 4 da_new i i 1 + "0" __edit __change end
            end
        end
        __groups
        n for i in
            0 i _ll_tok_kind LK_WORD == if
                i __tk parse_int if
                    let v in
                        i i 1 + 0 __loop_ends? not if
                            v abs 1 > if
                                4 da_new i i 1 + "1" __edit __change
                                v abs 2 > if 4 da_new i i 1 + "2" __edit __change end
                                v abs 9 > if 4 da_new i i 1 + v 10 / int>str __own_copy __edit __change end
                                4 da_new i i 1 + v 2 / int>str __own_copy __edit __change
                                4 da_new i i 1 + v 1 - int>str __own_copy __edit __change
                            end
                            v 0 < if 4 da_new i i 1 + 0 v - int>str __own_copy __edit __change end
                        end
                    end
                else drop end
            end
        end
    end
    __do
end

#__p_strings [*] -> [*]
word __p_strings
    "strings" __pass
    0 _ll_ftoks ll_ntoks let n in
        n for i in 0 i _ll_tok_kind LK_STRING == if 4 da_new i i 1 + "\"\"" __edit __change end end
        __groups
        n for i in
            0 i _ll_tok_kind LK_STRING == if
                i __tk let a k in
                    k 2 - 2 / let h in
                        h 0 > if
                            4 da_new i i 1 + a 1 h + "\"" str_cat __own __edit __change
                            4 da_new i i 1 + "\"" a 1 + h + k 1 - h - str_cat __own __edit __change
                            4 da_new i i 1 + a k 2 - "\"" str_cat __own __edit __change
                        end
                    end
                end
            end
        end
    end
    __do
end

#__part_end? [* | byte] -> [* | flag]
# Whether the byte is none of a name's (what is written before and after one).
word __part_end?
    "&.@!:*|,[]#() \n\t" rot index_of_byte 0 >=
end

#__renamed [*, s:str, name:str | to:str] -> [*, s':str | changed]
# The token with the name changed wherever it stands as a whole.
word __renamed
    let s:str a n b bn in
        s a n contains? not if s 0 ret end
        s.len 16 + strbuf_new 0 0 let sb i any in
            while i s.len < do
                s.ptr i + s.len i - a n starts_with?
                i 0 == if 1 else s.ptr i + 1 - u8@ __part_end? end and
                i n + s.len >= if 1 else s.ptr i + n + u8@ __part_end? end and if
                    sb b bn strbuf_append sb! i n + i! 1 any!
                else sb s.ptr i + u8@ strbuf_append_char sb! i 1 + i! end
            end
            any if sb strbuf_detach __own 1 else sb strbuf_free s 0 end
        end
    end
end

#__add_name [*, names | name:str] -> [* | names]
# A name that may be made shorter.
word __add_name
    let l a n in
        n 1 > not if l ret end
        n for i in a i + u8@ __part_end? if l ret end end
        a n "main" streq a n _ll_number? or if l ret end
        l a n strlist_has? if l ret end
        __r @ Reducer.keep@ dup if a n strlist_has? if l ret end else drop end
        l a n strlist_push
    end
end

#__short_name [* | k] -> [* | s:str]
word __short_name
    let k in
        16 strbuf_new "abcdefghijklmnopqrstuvwxyz" drop k 26 % + u8@ strbuf_append_char
        k 26 >= if k 26 / strbuf_append_int end
        strbuf_detach
    end
end

#__p_names [*] -> [*]
# Short names for what the program defines: all together, then each.
word __p_names
    "names" __pass
    strlist_new 0 _ll_ftoks ll_ntoks 0 let names n k in
        ll_ndefs for d in
            d 3 ll_def 0 == d 2 ll_def dup LD_FIELD != swap LD_EXTERN != and and if names d ll_def_name __add_name names! end
        end
        n for i in
            i "let" __word? i "with" __word? or if
                i 1 + let j in
                    while j n < if j "in" __word? not else 0 end do
                        0 j _ll_tok_kind LK_WORD == if names j __tk ':' _ll_cut __add_name names! end
                        j 1 + j!
                    end
                end
            elif i "for" __word? i 2 + n < and if i 2 + "in" __word? if names i 1 + __tk __add_name names! end
            elif i "field" __word? i 1 + n < and if names i 1 + __tk __add_name names! end
        end
        32 da_new let all in
            names strlist_len for j in
                names j strlist_get
                # (the next short name nobody has)
                0 0 let s:str in
                    begin
                        s.ptr if s str_free end
                        k __short_name s! k 1 + k!
                        s ll_find 0 >= if continue end
                        0 let taken in
                            n for i in s i __mentions if 1 taken! break end end
                            taken not if break end
                        end
                    again
                    let a an in
                        s __own let to:str in
                            16 da_new let c in
                                n for i in
                                    i __tk a an to __renamed if
                                        let t:str in all i i 1 + t __edit all! c i i 1 + t __edit c! end
                                    else 2drop end
                                end
                                c __change
                            end
                        end
                    end
                end
            end
            __changes @ 0 all da_insert __changes!
        end
        names strlist_free
    end
    __do
end

# ---------------------------------------------------------------------------
#  The library's words in the file
# ---------------------------------------------------------------------------

#__file_named [* | path:str] -> [* | f]
# The file of the analysis with that path, or -1.
word __file_named
    let p:str in
        ll_paths @ let l in l strlist_len for f in l f strlist_get p streq if f ret end end end
        -1
    end
end

#__import_order [*, l, f | seen] -> [* | l]
# The files after those they import.
word __import_order
    let l f seen in
        seen f 8 * + @ if l ret end
        seen f 8 * + 1 !
        f _ll_ftoks ll_ntoks for i in
            f i "import" _ll_tok_is? if f _ll_ftoks i 3 ll_tok 0 == else 0 end if
                f f i _ll_next _ll_tok_text let p:str in
                    ll_paths @ f strlist_get path_dir p path_from realpath let q:str err in
                        q __file_named err if drop -1 end q str_free
                    end
                    dup 0 < if drop ll_root @ ll_root_n @ "stdlib" path_join 2dup p path_from 2swap str_free 2dup __file_named -rot str_free end
                    let g in g 0 >= if l g seen __import_order l! end end
                end
            end
        end
        l f da_push
    end
end

#__p_pull [*] -> [*]
# The words of the library that the program needs put in it, in the place of
# the imports.
word __p_pull
    "words of the library" __pass
    ll_paths @ strlist_len ll_ndefs 0 0 let nf nd live todo in
        nd 1 max 8 * halloc live! live nd 8 * 0 memset 64 da_new todo!
        nf 8 * halloc nf 8 * halloc nd 1 max 8 * halloc let units seen du in
            seen nf 8 * 0 memset
            nf for f in f __file! 0 __units! __find_units units f 8 * + __units @ ! end
            nd for d in d 3 ll_def __file! units d 3 ll_def 8 * + @ __units! du d 8 * + d 3 ll_def d 5 ll_def ll_tok_index __unit_of ! end
            0 __file! units @ __units!
            0 _ll_ftoks ll_ntoks for i in
                0 i _ll_tok_kind LK_WORD == i __import_at? not and if
                    i __tk __any_def let d in d 0 >= if live d 8 * + @ not if live d 8 * + 1 ! todo d da_push todo! end end end
                end
            end
            begin
                todo da_len 0 == if break end
                todo da_pop let d in drop
                    d 3 ll_def du d 8 * + @ let f u in
                        f 0 > u 0 >= and if
                            f __file! units f 8 * + @ let l in
                                # (all that the unit defines comes with it)
                                l u 2 * da_get l u 2 * 1 + da_get let a b in
                                    b a - for k in
                                        f a k + _ll_tok_kind LK_WORD == if
                                            a k + __tk __any_def let e in e 0 >= if live e 8 * + @ not if live e 8 * + 1 ! todo e da_push todo! end end end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            again
            4096 strbuf_new 16 da_new 0 seen __import_order let sb order in
                order da_len for o in
                    order o da_get let f in
                        f 0 == if continue end
                        f __file! units f 8 * + @ let l in
                            l da_len 2 / 1 max 8 * halloc let want in
                                want l da_len 4 * 0 memset
                                nd for d in d 3 ll_def f == live d 8 * + @ and du d 8 * + @ 0 >= and if want du d 8 * + @ 8 * + 1 ! end end
                                l da_len 2 / for u in
                                    l u 2 * da_get l u 2 * 1 + da_get let a b in
                                        a "compile-time" __word? a 1 + b < and if
                                            a 1 + __tk __any_def let d in d 0 >= if live d 8 * + @ if want u 8 * + 1 ! end end end
                                        end
                                        want u 8 * + @ if
                                            f _ll_ftext drop f _ll_ftoks a 0 ll_tok + f _ll_ftoks b 1 - 1 ll_tok f _ll_ftoks a 0 ll_tok -
                                            sb -rot strbuf_append "\n" strbuf_append sb!
                                        end
                                    end
                                end
                                want hfree
                            end
                        end
                    end
                end
                order da_free
                0 __file! units @ __units!
                sb strbuf_detach __own 32 da_new 0 let t:str c first in
                    0 _ll_ftoks ll_ntoks for i in
                        i __import_at? if
                            c i i 2 + first if "" else t end __edit c! 1 first!
                        end
                    end
                    c __change
                end
            end
            nf 1 - for f in units f 1 + 8 * + @ da_free end
            units hfree seen hfree du hfree
        end
        live hfree todo da_free
    end
    __do
end

#__any_def [* | s:str] -> [* | d]
# The definition the token names, in any file, or -1.
word __any_def
    let a n in
        n 1 > if a u8@ '&' == else 0 end if a 1 + a! n 1 - n! end
        begin
            a n ll_find dup 0 >= if ret end drop
            n 1 > not if break end
            a n + 1 - u8@ dup '@' == over '!' == or swap '*' == or if n 1 - n!
            else a n "." last_index_of dup 0 <= if drop break end n! end
        again
        -1
    end
end

# ---------------------------------------------------------------------------
#  The reduction
# ---------------------------------------------------------------------------

#rd_new [*, path:str, text:str | still:Quot] -> [* | r:Reducer]
# A reduction of the program with that text; its imports are looked for from
# where the path is.
word rd_new
    let p:str t:str still in
        Reducer.size halloc let r:Reducer in
            r Reducer.size 0 memset
            p str_copy r.path! t str_copy r.text! still r.still! 1 r.jobs!
            r
        end
    end
end

#rd_free [* | r:Reducer] -> [*]
word rd_free
    let r:Reducer in r.path@ str_free r.text@ str_free r hfree end
end

#rd_tokens [* | text:str] -> [* | n]
# How many tokens a text has, without its comments.
word rd_tokens
    ll_tokens 0 let t n in
        t ll_ntoks for i in t i 4 ll_tok LK_COMMENT != if n 1 + n! end end
        t da_free n
    end
end

#rd_size [*, path:str | text:str] -> [* | n]
# How many tokens a program has, with those of the local files it imports.
word rd_size
    let p:str t:str in
        p t &__no quot rd_new let r:Reducer in
            r __r! ll_root @ 0 == if _ll_set_root end
            4096 strbuf_new strlist_new let sb seen in
                p t rd_tokens let n in
                    t lines let l in
                        l strlist_len for i in
                            l i strlist_get split_ws let ws in
                                ws strlist_len 2 >= if ws 0 strlist_get "import" streq if
                                    ws 1 strlist_get __local if sb -rot seen __local_text seen! sb! else 2drop end
                                end end
                                ws strlist_free
                            end
                        end
                        l strlist_free
                    end
                    2drop sb strbuf_str rd_tokens n +
                end
                sb strbuf_free seen strlist_free
            end
            r rd_free
        end
    end
end

#__no [* | text:str] -> [* | flag]
word __no drop drop 0 end

#__round [*] -> [*]
# Every pass once.
word __round
    # (what takes away most first: a try with a large program is slow)
    __p_unreached __p_locals 0 __p_comments __p_bodies __p_entry __p_unreached 1 __p_units
    0 let level in
        while level __levels < do level __p_statements level 1 + level! end
    end
    __p_unreached 0 __p_units __p_blocks __p_calls __p_expressions __p_unread __p_unreached
    __p_lines __p_asm
end

#rd_run [* | r:Reducer] -> [*]
# Makes r.text@ smaller until nothing more does.
word rd_run
    let r:Reducer in
        r __r! 64 smap_new __seen! 16 smap_new __extra! 16 da_new __tries!
        ll_root @ 0 == if _ll_set_root end
        0 __file! __read
        r.text@ __measure __size!
        r.pull@ if __p_pull end
        0 __p_comments
        begin
            # (the passes that take away much, until they do not, before the ones that try each token)
            begin 0 __any! __round __any @ not __over? or if break end again
            0 __any!
            __p_tokens __p_numbers __p_strings __p_imports
            __any @ not if __p_pull end
            __any @ not if 1 __p_comments end
            __any @ not __over? or if break end
        again
        __p_names
        # (short names may be all that kept a line from being laid out)
        r.text@ l2fmt_format let t:str in
            __over? not t r.text@ streq not and if
                "layout" r.pass! 0 t str_copy __start __look
                __tries @ da_len if __tries @ 0 da_get __Try.holds@ 1 == if r.text@ str_free t r.text! else t str_free end __drop_tries end
            end
        end
        __seen @ smap_free __extra @ smap_free __tries @ da_free
    end
end
