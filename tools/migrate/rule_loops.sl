# tools/migrate/rule_loops - the rules with, upto and range: with blocks as let blocks,
# loops with names (a part of tools/migrate/main.sl).

#
# A with block's name pushes the address of a cell, a let block's its value:
# `x!` sets it and `&x` is its address.  The rule with writes each with block
# as a let block:
#   - `x @` is `x`;
#   - `V x swap !` is `V x!`, `x V !` is `V x!`, `x V +!` is `x V + x!`, where
#     V is code that makes one value and takes none (wt-store: the words'
#     effects are the compiler's, l2s --emit-effects, see wt_drafts);
#   - every other x is `&x`, which is the same as x was: also where V calls a
#     word whose effect is not known or takes from deep in the stack (pick,
#     roll, qcall), and `x V +!` where the address of x is taken elsewhere;
#   - a name x that hides a word `x!` the block uses, or would hide one that is
#     defined, gets another (`x_`).
# The copies of `q( a b | BODY )` are let locals too then: in BODY `a @` is `a`,
# and so on (not where a is a str: it was a let local before).  `a @` is right in
# new code too, for a copy that is an address: so this is done where a with block
# says that the code is old, or when the rule is named.
#
# `n upto` and `lo hi range` pushed the index before each run of the body.  The
# rules upto and range name it:
#   - `n upto let i in BODY end end` is `n for i in BODY end`, with BODY's lines
#     less deep, when nothing in BODY sets i or takes its address;
#   - `n upto drop BODY end` is `n for BODY end`;
#   - else `n upto BODY end` is `n for i in i BODY end`, with a name BODY does
#     not use;
#   - `n upto NAME in` is `n for NAME in`; range stays the word, with a name.
#
# The rule add writes `x V + x!`, x a let name, as `V x+!`, `x 3 - x!` as
# `-3 x+!`, `V x + x!` too, and so for a field, `p.f@ V + p.f!`.  Where the
# address of x is taken, and for a field, V has only names, numbers and words
# that compute: nothing changes x before the sum is stored.  `x A + 1 + x!` is
# `A 1 + x+!`, and a global G with a word G+! has `G @ V + G!` as `V G+!`.
#
# Strings are read as code of their own, and Markdown's code blocks marked l2.
#
# Not decided: a block with no end here, one whose name a backtick quotation in
# it uses, and an upto or range whose body reads the return stack (its frame has
# other cells than a for's).

# The blocks.
enum WtKind
    plain
    definition
    paren
    quotation   # q( ... )
    cases       # match
    template    # a backtick quotation
    cell        # with
    value       # let
    counted     # upto and range
end

# What a name is.
enum WtSort
    cell        # a with block's, or a quotation's copy: the address of a cell
    value       # one that pushes its value
    pair        # a str: two cells
end

struct WtBlock
    field kind WtKind
    field at int        # the token that opens it
    field body int      # its body's first token
    field last int      # its end's token (-1: none)
    field pend int      # 1 after an elif, until the elif's if
    field floor int     # wt_floor outside of it
    field scope int     # how many names were in scope outside of it
    field first int     # its names in wt_names
    field count int
    field why ptr       # why it is left as it is (0: it is not)
    field why_n int
end

struct WtName
    field text ptr
    field len int
    field sort WtSort
    field block WtBlock*
    field type ptr      # its kind as written after the :
    field type_n int
    field held int      # 1: its address is taken
    field set int       # 1: something stores in it
    field hides int     # 1: the block uses a word NAME!
    field from WtName*  # a quotation's copy: the name it is of (0: none known)
    field copied int    # 1: a quotation in the block keeps a copy
    field new ptr       # its new name
    field new_n int
end

# What is done at a use of a name.
enum WtUse
    none
    address
    taken       # written &NAME
    read
    set         # NAME swap !
    add         # NAME swap +!
    sum         # V NAME swap NAME @ + !
    store       # NAME V !
    plus        # NAME V +!
end

global wt_rule                      # which rule runs: 0 with, 1 upto, 2 range, 3 add, 4 containers
global wt_blocks:List(WtBlock)      # all blocks of the text
global wt_open:List(WtBlock)        # those open
global wt_names:List(WtName)        # all names
global wt_scope:List(WtName)        # those in scope
global wt_floor                     # where the names seen here start in wt_scope
global wt_of                        # per token: the name it is (0: none)
global wt_dot                       # the name before its dot
global wt_puts                      # the let name it stores in (NAME!)
global wt_use                       # what is done there (a WtUse)
global wt_with                      # the token of the store it goes with
global wt_n                         # how many tokens
global wt_base                      # where the text being read starts in the file
global wt_part                      # 1: a string's text
global wt_whole                     # 1: it has definitions or an end
global wt_all:Map(str int)          # the words' effects, of all files: NAME -> in << 8 | out, -1: two have the name
global wt_mine:Map(str int)         # of the file being migrated
global wt_files:List(Map(str int))  # each file's (0: none)
global wt_trails:List(int)          # the comments after code: their offsets in the file
global wt_given                     # the names the loops got: block, name, its length each
global wt_deep                      # per byte: how much less deep the line that starts there gets
global is_els                       # the elements of the chain being read (address and length each)
global is_keep:List(str)            # the texts of the ranges in it
global is_first                     # its first token
global is_wide                      # how many tokens its value is
global is_took                      # 1: it takes the value
global is_made                      # 1: the file has a chain written anew
global wt_old                       # 1: the text read is from before let: a quotation's copy is an address
global wt_texts:List(int)           # the strings of the text read: offset, length each

const WT_WHY_END "no end found for this block: write it by hand"
const WT_WHY_TEMPLATE "a backtick quotation in the block uses one of its names: write it by hand"
const WT_WHY_COPIED "the name hides a word the block uses, and a quotation keeps a copy of it: write it by hand"
const WT_WHY_LEFT "a string with what looks like the old form, not read as code: write it by hand"
const AM_WHY_COMMENT "a comment before the store: write it by hand"
const AM_WHY_CHANGES "the code between may change it (a word that is given its address, or not known): x V + x! is V x+! when it does not"
const IS_WHY_COMMENT "a comment in the chain: write it by hand"
const WT_WHY_RSTACK "the body reads the return stack, where a for keeps other cells: write it by hand"

# Where token i is in the file.
[* | i:int] -> [* | offset:any]
word wt-at tok-off wt_base @ + end

# Where token i ends in the file.
[* | i:int] -> [* | offset:any]
word wt-after dup tok-off swap tok-len + wt_base @ + end

# tok= for a token that may be past the end.
[*, i:int, text:ptr | len:int] -> [* | bool]
word wt-code= let i a n in i wt_n @ < if i a n tok= else 0 end end end

# ---- Blocks and names ----

# The innermost open block (0: none).
[*] -> [* | block:any]
word wt-top wt_open@ dup da_len if da_last else drop 0 end end

[*] -> [* | kind:any]
word wt-kind wt-top dup if as WtBlock WtBlock.kind@ else drop -1 end end

[*, kind:WtKind | i:int] -> [* | block:WtBlock]
word wt-push
    WtBlock.size alloc
    let kind i b:WtBlock in
        kind b.kind! i b.at! i 1 + b.body! -1 b.last! 0 b.pend!
        wt_floor @ b.floor! wt_scope@ da_len b.scope! wt_names@ da_len b.first! 0 b.count!
        0 b.why! 0 b.why_n!
        wt_blocks@ b da_push wt_blocks! wt_open@ b da_push wt_open!
        b
    end
end

# The innermost block closed by token i (-1: by nothing).
[* | i:int] -> [*]
word wt-pop
    wt_open@ da_pop swap wt_open!
    let i b:WtBlock in
        i b.last! b.floor@ wt_floor! wt_scope@ b.scope@ da_truncate wt_scope!
    end
end

# Token i (NAME or NAME:KIND) as a name of the block's, in scope from here.
[*, i:int, block:WtBlock | sort:WtSort] -> [* | name:WtName]
word wt-name
    WtName.size dup alloc dup rot 0 memset
    let i b:WtBlock sort nm:WtName in
        i tok-text let a n in
            a n ':' index_of_byte let k in
                a nm.text! k 0 < if n else k end nm.len!
                k 0 > if a k + 1 + nm.type! n k - 1 - nm.type_n! end
            end
        end
        nm.type@ nm.type_n@ "str" streq if WtSort.pair else sort end nm.sort!
        b nm.block! nm.text@ nm.new! nm.len@ nm.new_n!
        wt_names@ nm da_push wt_names! wt_scope@ nm da_push wt_scope!
        1 b.count+!
        nm
    end
end

# The name in scope, of those from floor on (0: none).
[*, text:ptr, len:int | floor:int] -> [* | name:WtName|0]
word wt-find-from
    let a n lo in
        wt_scope@ da_len while dup lo > do
            1 - wt_scope@ over da_get let nm in
                nm.text@ nm.len@ a n streq if drop nm ret end
            end
        end
        drop 0
    end
end

[*, text:ptr | len:int] -> [* | name:WtName|0]
word wt-find wt_floor @ wt-find-from end

# A name used in a backtick quotation: a block around it that has it stays.
[*, text:ptr | len:int] -> [*]
word wt-outside
    let a n in
        0
        wt_open@ da_len for k in
            wt_open@ k da_get WtBlock.kind@ WtKind.template == if drop 1 end
        end
        not if ret end
        a n 0 wt-find-from let nm:WtName in
            nm if nm.sort@ WtSort.cell == if
                nm.block@ let b:WtBlock in WT_WHY_TEMPLATE b.why_n! b.why! end
            end end
        end
    end
end

# A definition starts: the blocks open are closed by nothing (up to a
# backtick quotation's).
[*] -> [*]
word wt-close-all
    while wt-kind dup -1 != swap WtKind.template != and do -1 wt-pop end
end

# A backtick: a template opens, or ends.
[* | i:int] -> [*]
word wt-tick
    let i in
        0 wt_open@ da_len for k in wt_open@ k da_get WtBlock.kind@ WtKind.template == if drop 1 end end
        if
            while wt-kind WtKind.template != do -1 wt-pop end
            i wt-pop
        else
            WtKind.template i wt-push drop wt_scope@ da_len wt_floor!
        end
    end
end

# A with or let at token i, its names up to its in (none: it is no block).
[*, kind:WtKind, i:int | sort:WtSort] -> [* | next:int]
word wt-named-block
    let kind i sort in
        i 1 + bt-in let j in
            j i 1 + <= if i 1 + ret end
            kind i wt-push let b:WtBlock in
                j i - 1 - for k in i 1 + k + b sort wt-name drop end
                j 1 + b.body!
            end
            j 1 +
        end
    end
end

# Token i is code and starts as a name does.
[* | i:int] -> [* | bool]
word wt-name-token?
    dup tok-code? if tok-text drop u8@ dup is_alpha? swap '_' == or else drop 0 end
end

# A `q(` at token i: its body sees no local but its copies.
[* | i:int] -> [* | next:int]
word wt-quotation
    let i in
        # (names only: the | of `match [1 | 2]` is another)
        i 2 + while dup wt_n @ < and-if dup wt-name-token? end do 1 + end
        let j in
            j "|" wt-code= not if i 1 + j! end
            # (what each copy is, by the names outside)
            WtKind.quotation i wt-push let b:WtBlock in
                j 1 + b.body!
                j i 1 + > if
                    j i - 2 - for k in
                        i 2 + k + tok-text 2dup ':' index_of_byte dup 0 < if drop else nip end
                        b.floor@ wt-find-from let was:WtName in
                            i 2 + k + b
                            was and-if was.sort@ WtSort.pair == end if WtSort.pair elif wt_old @ if WtSort.cell else WtSort.value end
                            wt-name let nm:WtName in was nm.from! end
                            was if was.sort@ WtSort.cell == if 1 was.copied! end end
                        end
                    end
                end
                b.scope@ wt_floor!
            end
            j 1 +
        end
    end
end

# The tokens i .. j-1 are names given, not uses.
[*, i:int | j:int] -> [*]
word wt-forget
    let i j in j i - 0 max for k in wt_of @ i k + 0 cell! wt_dot @ i k + 0 cell! end end
end

# The => at token i: its pattern's names ([Circle r]) are the clause's.
[* | i:int] -> [*]
word wt-arm
    let i in
        wt-kind WtKind.cases != if ret end
        wt-top as WtBlock let b:WtBlock in
            wt_scope@ b.scope@ da_truncate wt_scope!
            i 1 - while dup b.at@ > and-if dup "[" tok= not end do 1 - end
            let k in
                k "[" tok= not if ret end
                k 2 + while dup i 1 - < do
                    dup tok-text drop u8@ dup is_alpha? swap '_' == or if
                        dup dup 1 + wt-forget dup b WtSort.value wt-name drop
                    end
                    1 +
                end
                drop
            end
        end
    end
end

# The in at token i after a library's block word (`sq-each name:str c in`): the
# names before it are that block's.
[* | i:int] -> [*]
word wt-library-names
    let i in
        wt-top let b:WtBlock in
            b 0 == if ret end
            b.kind@ WtKind.plain != b.count@ 0 != or if ret end
            i 1 - while dup b.at@ > and-if dup tok-code? and-if dup tok-text drop u8@ dup is_alpha? swap '_' == or end end do 1 - end
            1 + while dup i < do
                dup dup 1 + wt-forget dup b WtSort.value wt-name drop
                1 +
            end
            drop
        end
    end
end

# The block word at token i; `WORD NAME in` names its index.
[* | i:int] -> [* | next:int]
word wt-opens
    let i in
        i "upto" tok= i "range" tok= or if WtKind.counted elif i "match" tok= if WtKind.cases else WtKind.plain end
        i wt-push let b:WtBlock in
            i 2 + "in" wt-code= and-if i 1 + tok-code? and-if i 1 + tok-text drop u8@ dup is_alpha? swap '_' == or end end if
                i 1 + b WtSort.value wt-name drop
                i 3 + b.body!
                i 3 + ret
            end
        end
        i 1 +
    end
end

# Token i starts its line and is a word that stands outside of all blocks.
[* | i:int] -> [* | bool]
word wt-top-word?
    let i in
        i tok-off dup 0 > if cur_text @ + 1 - u8@ 10 == else drop 1 end not if 0 ret end
        64 strbuf_new " " strbuf_append i tok-text strbuf_append " " strbuf_append let sb in
            " struct const import global priority inline test test-each property before-all before-each after-all after-each enum "
            sb strbuf_str contains?
            sb strbuf_free
        end
    end
end

# Token i, code that opens and closes no block: the name it is.
[* | i:int] -> [* | next:int]
word wt-word
    let i in
        i tok-text let a n in
            a n wt-find dup if wt_of @ i rot cell! i 1 + ret end drop
            a n wt-outside
            n 1 > if
                # (&NAME is the local's address in a with block too)
                a u8@ '&' == if
                    a 1 + n 1 - wt-find let nm:WtName in
                        nm if 1 nm.held! wt_of @ i nm cell! wt_use @ i WtUse.taken cell! i 1 + ret end
                    end
                end
                a n + 1 - u8@ '!' == if
                    # (NAME! and NAME+!, which add to it)
                    a n 1 - wt-find dup not n 2 > and if a n + 2 - u8@ '+' == if drop a n 2 - wt-find end end let nm:WtName in
                        nm if nm.sort@ WtSort.cell == if 1 nm.hides! else wt_puts @ i nm cell! 1 nm.set! end end
                    end
                end
                a n '.' index_of_byte let k in
                    k 0 > if
                        a k wt-find dup if wt_dot @ i rot cell! else drop end
                        a k wt-outside
                    end
                end
            end
        end
        i 1 +
    end
end

# Token i read.
[* | i:int] -> [* | next:any]
word wt-token
    let i in
        i tok-kind Kind.tick == if i wt-tick i 1 + ret end
        i tok-code? not if i 1 + ret end
        i wt-top-word? if wt-close-all end
        i "word" tok= i "macro" tok= or i ":asm" tok= or i ":py" tok= or if
            wt-close-all
            i ":asm" tok= i ":py" tok= or not if WtKind.definition i wt-push drop end
            i 2 + ret
        end
        i "with" tok= if WtKind.cell i WtSort.cell wt-named-block ret end
        i "let" tok= if WtKind.value i WtSort.value wt-named-block ret end
        i lt-quote? if i wt-quotation ret end
        i "(" tok= if WtKind.paren i wt-push drop i 1 + ret end
        i ")" tok= if
            0 wt_open@ da_len for k in
                wt_open@ k da_get WtBlock.kind@ is? [WtKind.paren | WtKind.quotation] if drop 1 end
            end
            if
                while wt-kind dup WtKind.paren != swap WtKind.quotation != and do -1 wt-pop end
                i wt-pop
            end
            i 1 + ret
        end
        i "end" tok= i "again" tok= or if
            wt-kind dup -1 != swap WtKind.template != and if i wt-pop end
            i 1 + ret
        end
        i ";" tok= if wt-kind WtKind.definition == if i wt-pop end i 1 + ret end
        i "elif" tok= if wt-top let b:WtBlock in b if 1 b.pend! end end i 1 + ret end
        i "if" tok= if
            wt-top let b:WtBlock in
                b and-if b.pend@ end if 0 b.pend! i 1 + ret end
            end
            WtKind.plain i wt-push drop i 1 + ret
        end
        i "=>" tok= if i wt-arm i 1 + ret end
        i "in" tok= if i wt-library-names i 1 + ret end
        i tok-text wt-find not if lt_open@ i tok-text smap_contains? if i wt-opens ret end end
        i wt-word
    end
end

# The text's blocks and names.
[*] -> [*]
word wt-scan
    ntoks wt_n!
    wt_n @ zero-cells wt_of! wt_n @ zero-cells wt_dot! wt_n @ zero-cells wt_puts!
    wt_n @ zero-cells wt_use! wt_n @ zero-cells wt_with!
    64 da_new wt_blocks! 16 da_new wt_open! 64 da_new wt_names! 32 da_new wt_scope! 0 wt_floor! 8 da_new wt_given!
    0 while dup wt_n @ < do wt-token end drop
    while wt_open@ da_len 0 > do -1 wt-pop end
end

# n cells of 0.
[* | n:int] -> [* | addr:ptr]
word zero-cells 1 max 8 * let b in b alloc dup b 0 memset end end

# What wt-scan made freed.
[*] -> [*]
word wt-unscan
    wt_blocks@ da_len for k in wt_blocks@ k da_get WtBlock.size free end
    wt_names@ da_len for k in
        wt_names@ k da_get let nm in
            nm.new@ nm.text@ != if nm.new@ nm.new_n@ str_free end
            nm WtName.size free
        end
    end
    wt_blocks@ da_free wt_open@ da_free wt_names@ da_free wt_scope@ da_free wt_given @ da_free
    wt_n @ 1 max 8 * let b in
        wt_of @ b free wt_dot @ b free wt_puts @ b free wt_use @ b free wt_with @ b free
    end
end

# ---- What code takes and leaves ----

# A word's: in << 8 | out (-1: not known).
[*, text:ptr | len:int] -> [* | effect:any]
word wt-effect
    let a n in
        wt_mine@ if wt_mine@ a n smap_find if ret end drop end
        wt_all@ a n smap_find not if drop -1 end
    end
end

# The effect of a word of the name's struct, field its text from the dot on
# (.x@): of the struct when the name says which, else of any that has it.
[*, name:WtName, field:ptr | field_len:int] -> [* | effect:any]
word wt-joined
    let nm:WtName f fn in
        nm.type_n@ 0 > if
            nm.type@ nm.type_n@ f fn str_cat let a n in a n wt-effect a n str_free end
            dup 0 >= if ret end drop
        end
        f fn wt-effect
    end
end

# How many values there are after a word (-1: it takes others, or is not
# known).
[*, d:int | effect:int] -> [* | d:int]
word wt-apply
    let d e in
        e 0 < if -1 ret end
        d e 8 shr < if -1 ret end
        d e 8 shr - e 255 band +
    end
end

# The code at token i, with d values made so far (next -1: it cannot be told).
[*, i:int | d:int] -> [*, next:any | d:any]
word wt-step
    let i d in
        i tok-kind match
            [Kind.char] => i 1 + d 1 + ret
            [Kind.string] => i 1 + d 2 + ret
            [Kind.plain] => i drop
            [_] => -1 0 ret
        end
        wt_of @ i cell@ let nm:WtName in nm if i 1 + d nm.sort@ WtSort.pair == if 2 else 1 end + ret end end
        wt_puts @ i cell@ let nm:WtName in
            nm if d nm.sort@ WtSort.pair == if 2 else 1 end - let e in e 0 < if -1 0 else i 1 + e end ret end end
        end
        i tok-text let a n in
            wt_dot @ i cell@ let nm:WtName in
                nm if
                    a n '.' index_of_byte let k in
                        nm.sort@ WtSort.pair == if
                            a k + n k - ".ptr" streq a k + n k - ".len" streq or if i 1 + d 1 + else -1 0 end ret
                        end
                        d 1 + nm a k + n k - wt-joined wt-apply let e in e 0 < if -1 0 else i 1 + e end ret end
                    end
                end
            end
            i "if" tok= if d 1 < if -1 0 else i 1 + d 1 - wt-chain end ret end
            i "and-if" tok= i "or-if" tok= or if
                d 1 < if -1 0 ret end
                i 1 + d 1 - 0 wt-run let t now in t 0 < or-if now d != t "end" tok= not or end if -1 0 else t 1 + d end end ret
            end
            i lt-quote? if i 1 + wt-close-of dup 0 < if 0 else 1 + d 1 + end ret end
            a u8@ '&' == n 1 > and if i 1 + d 1 + ret end
            " pick roll depth rpick call qcall sp@ sp! ndrop nslide >r r> rdrop execute ret exit break continue " a n wt-listed? if -1 0 ret end
            # (a number is one, whatever another file names a word)
            a n am-number? if wt_mine@ if wt_mine@ a n smap_contains? not else 1 end if i 1 + d 1 + ret end end
            # (in a text a letter or two stand for a value)
            wt_part @ wt_whole @ not and wt_rule @ 4 == and n 3 < and a u8@ is_alpha? and if i 1 + d 1 + ret end
            a n wt-effect let e in
                e 0 >= if d e wt-apply let now in now 0 < if -1 0 else i 1 + now end end ret end
            end
        end
        -1 0
    end
end

# Whether the list (words between spaces, one before the first and after the
# last) has the word.
[*, list:ptr, list_len:int, text:ptr | len:int] -> [* | bool]
word wt-listed?
    let l ln a n in
        0 while dup ln < do
            let p in
                l p + ln p - a n index_of let k in
                    k 0 < if 0 ret end
                    k p+!
                    p 0 > p n + ln < and if l p + 1 - u8@ ' ' == l p + n + u8@ ' ' == and if 1 ret end end
                end
                p 1 +
            end
        end
        drop 0
    end
end

# The ) of the ( at token i (-1: none).
[* | i:int] -> [* | j:int]
word wt-close-of
    0 let i depth in
        while i wt_n @ < do
            i "(" tok= if 1 depth+! end
            i ")" tok= if -1 depth+! depth 0 == if i ret end end
            1 i+!
        end
        -1
    end
end

# The code from token i to the else, elif or end of the block it is in (cond:
# to the if of an elif).
[*, i:int, d:int | cond:int] -> [*, next:any | d:any]
word wt-run
    let i d cond in
        while i wt_n @ < do
            i "end" tok= i "else" tok= or i "elif" tok= or if cond if -1 0 else i d end ret end
            i "if" tok= cond and if i d ret end
            i d wt-step d! i!
            i 0 < if -1 0 ret end
        end
        -1 0
    end
end

# After an if (its condition taken) to after its end: every way leaves the
# same.
[*, i:int | d:int] -> [*, next:any | d:any]
word wt-chain
    -1 let i d left in
        begin
            i d 0 wt-run let t now in
                t 0 < if -1 0 ret end
                left 0 < if now left! end
                now left != if -1 0 ret end
                t "end" tok= if
                    # (no else: the way past it)
                    left d != if -1 0 ret end
                    t 1 + left ret
                end
                t "else" tok= if
                    t 1 + d 0 wt-run let u last in
                        u 0 < if -1 0 ret end
                        u "end" tok= last left == and if u 1 + left else -1 0 end ret
                    end
                end
                t 1 + d 1 wt-run let u last in
                    u 0 < if -1 0 ret end
                    last d 1 + != if -1 0 ret end
                    u 1 + i!
                end
            end
        again
    end
end

# The ! or +! that stores in the name's cell the one value the code from token
# i on makes (-1: it is not told).
[*, i:int | name:WtName] -> [* | j:any]
word wt-store
    0 let i nm d in
        while i wt_n @ < do
            i "!" tok= i "+!" tok= or d 1 == and if i ret end
            # (the name itself in between: only read)
            wt_of @ i cell@ nm == if i 1 + "@" wt-code= not if -1 ret end end
            i d wt-step d! i!
            i 0 < if -1 ret end
        end
        -1
    end
end

# ---- The rule with ----

# What is done at each use of the block's names.
[* | block:WtBlock] -> [*]
word wt-uses
    let b:WtBlock in
        b.last@ b.body@ - for k in
            b.body@ k + let i in
                wt_of @ i cell@ let nm:WtName in
                    nm 0 == if continue end
                    nm.block@ b != nm.sort@ WtSort.cell != or if continue end
                    wt_use @ i cell@ WtUse.none != if continue end
                    i nm wt-use-at let use j in
                        wt_use @ i use cell! wt_with @ i j cell!
                        use WtUse.address == if 1 nm.held! end
                        use WtUse.read > if 1 nm.set! end
                        # (the second NAME of a sum is a part of it)
                        use WtUse.sum == if
                            j i - for m in i 1 + m + let q in wt_of @ q cell@ nm == if wt_use @ q WtUse.sum cell! wt_with @ q -1 cell! end end end
                        end
                    end
                end
            end
        end
    end
end

# What is done at token i, a with name; j: the store's token.
[*, i:int | name:WtName] -> [*, use:WtUse | j:any]
word wt-use-at
    let i nm:WtName in
        # (quot.sl refuses `NAME @` of a copy, for one forgotten: what a pointer
        # in it points to is `&NAME @ @`)
        nm.block@ let b:WtBlock in
            b.kind@ WtKind.quotation == i 1 + "@" wt-code= and i 2 + "@" wt-code= and if WtUse.address -1 ret end
        end
        i 1 + "@" wt-code= if WtUse.read i 1 + ret end
        i 1 + "swap" wt-code= if
            i 2 + "!" wt-code= if WtUse.set i 2 + ret end
            i 2 + "+!" wt-code= if WtUse.add i 2 + ret end
            i 2 + wt_n @ < and-if wt_of @ i 2 + cell@ nm == end i 3 + "@" wt-code= and i 4 + "+" wt-code= and i 5 + "!" wt-code= and if
                WtUse.sum i 5 + ret
            end
        end
        i 1 + wt_n @ < and-if wt_of @ i 1 + cell@ nm == end i 2 + "@" wt-code= and i 3 + "rot" wt-code= and i 4 + "+" wt-code= and i 5 + "!" wt-code= and if
            WtUse.sum i 5 + ret
        end
        i 1 + nm wt-store let j in
            j 0 < if WtUse.address -1 ret end
            j "!" tok= if WtUse.store else WtUse.plus end j
        end
    end
end

# Whether a token of the block, or a word seen there, is the text, or starts
# with it and a dot, ! or +!.
[*, block:WtBlock, text:ptr | len:int] -> [* | bool]
word wt-used-word?
    let b:WtBlock a n in
        a n wt-effect -1 != if 1 ret end
        b.last@ b.at@ - for k in
            b.at@ k + let i in
                i tok-code? if
                    i tok-text let t tn in
                        tn n >= and-if t n a n streq end if
                            tn n == if 1 ret end
                            t n + u8@ is? ['.' | '!' | ':' | '+'] if 1 ret end
                        end
                        tn n 1 + == t u8@ '&' == and if t 1 + n a n streq if 1 ret end end
                    end
                end
            end
        end
        0
    end
end

# Another name, when this one hides a word NAME!.
[*, block:WtBlock | name:WtName] -> [*]
word wt-rename
    let b nm:WtName in
        nm.hides@ not nm.set@ and if
            nm.text@ nm.len@ "!" str_cat let a n in a n wt-effect -1 != if 1 nm.hides! end a n str_free end
        end
        nm.hides@ not if ret end
        nm.text@ nm.len@ "_" str_cat
        begin
            let a n in
                b a n wt-used-word? not if a nm.new! n nm.new_n! ret end
                a n "_" str_cat a n str_free
            end
        again
    end
end

# Only blanks and line ends from..to-1 of the text (offsets in it).
[*, from:int | to:int] -> [* | bool]
word wt-blank?
    let from to in cur_text @ from + to from - trim nip 0 == end
end

# The @ at token i taken out, with the blanks before it.
[*, i:int, what:ptr | what_len:int] -> [*]
word wt-cut-at
    let i wh whn in
        i 1 - tok-off i 1 - tok-len + i tok-off let from to in
            from to wt-blank? not if
                # (a comment between: it stays)
                to while dup from > and-if cur_text @ over + 1 - u8@ ' ' == end do 1 - end from!
            end
            wt_base @ from + i wt-after over - "" wh whn edit
        end
    end
end

# The name at token i taken out, with the blanks up to the next token.
[*, i:int, what:ptr | what_len:int] -> [*]
word wt-cut-name let i wh whn in i i 1 + wh whn wt-cut end end

# Whether the text ends there, or the line.  (In a string's text a blank stands
# for the \ of an escape.)
[* | at:int] -> [* | bool]
word wt-end?
    let at in
        at cur_text_n @ >= if 1 ret end
        cur_text @ at + u8@ 10 == if 1 ret end
        wt_part @ at 1 + cur_text_n @ < and and-if cur_text @ at + u8@ ' ' == cur_text @ at + 1 + u8@ 10 == and end
    end
end

# The tokens i..j-1 taken out, with the blanks up to the next one.
[*, i:int, j:int, what:ptr | what_len:int] -> [*]
word wt-cut
    let i j wh whn in
        i tok-off j 1 - tok-off j 1 - tok-len + let from to in
            while to wt-end? not and-if cur_text @ to + u8@ ' ' == end do
                # (a string's \")
                wt_part @ if to 1 + cur_text_n @ < and-if cur_text @ to + 1 + u8@ '"' == end if break end end
                1 to+!
            end
            to wt-end? if
                # (the last of its line: the blanks before it go, not the line's end)
                while from 0 > and-if cur_text @ from + 1 - u8@ ' ' == end do -1 from+! end
                from 0 > and-if cur_text @ from + 1 - u8@ 10 == end to cur_text_n @ < and wt_part @ not and if
                    # (alone on its line: the line goes)
                    1 to+!
                end
            end
            wt_base @ from + to from - "" wh whn edit
        end
    end
end

# Token i written anew.
[*, i:int, text:ptr, len:int, what:ptr | what_len:int] -> [*]
word wt-replace
    let i t tn wh whn in i wt-at i tok-len t tn wh whn edit end
end

# The use of the name at token i written for a let local.
[*, i:int | name:WtName] -> [*]
word wt-write-use
    let i nm:WtName in
        wt_use @ i cell@ wt_with @ i cell@ let use j in
            nm.new@ nm.new_n@ "!" str_cat nm.new@ nm.new_n@ " + " str_cat nm.new@ nm.new_n@ str_cat "!" str_cat
            let s sn p pn in
                use WtUse.plus == nm.held@ and if WtUse.address use! end
                nm.new@ nm.text@ != let anew in
                    use match
                        [WtUse.read] =>
                            anew if i nm.new@ nm.new_n@ "NAME @ -> NAME" wt-replace end
                            j "NAME @ -> NAME" wt-cut-at
                        [WtUse.set] =>
                            i s sn "NAME swap ! -> NAME!" wt-replace
                            i wt-after j wt-after over - "" "NAME swap ! -> NAME!" edit
                        [WtUse.add] =>
                            i p pn "NAME swap +! -> NAME + NAME!" wt-replace
                            i wt-after j wt-after over - "" "NAME swap +! -> NAME + NAME!" edit
                        [WtUse.sum] =>
                            j 0 >= if
                                i p pn "NAME swap NAME @ + ! -> NAME + NAME!" wt-replace
                                i wt-after j wt-after over - "" "NAME swap NAME @ + ! -> NAME + NAME!" edit
                            end
                        [WtUse.store] =>
                            i "NAME V ! -> V NAME!" wt-cut-name
                            j s sn "NAME V ! -> V NAME!" wt-replace
                        [WtUse.plus] =>
                            anew if i nm.new@ nm.new_n@ "NAME V +! -> NAME V + NAME!" wt-replace end
                            s sn "+ " 2swap str_cat let q qn in
                                j q qn "NAME V +! -> NAME V + NAME!" wt-replace q qn str_free
                            end
                        [WtUse.taken] =>
                            anew if
                                "&" nm.new@ nm.new_n@ str_cat let q qn in
                                    i q qn "a name that hides a word" wt-replace q qn str_free
                                end
                            end
                        [_] =>
                            "&" nm.new@ nm.new_n@ str_cat let q qn in
                                i q qn "NAME -> &NAME" wt-replace q qn str_free
                            end
                    end
                end
                s sn str_free p pn str_free
            end
        end
    end
end

# The block stays, so the quotations in it that keep copies of its names do
# (they come after it; it is said once).
[* | block:WtBlock] -> [*]
word wt-leave-copies
    let b in
        wt_names@ da_len for k in
            wt_names@ k da_get let nm in
                nm.from@ if
                    nm.from@ WtName.block@ b == if nm.block@ let q:WtBlock in 1 as ptr q.why! 0 q.why_n! end end
                end
            end
        end
    end
end

# Whether a block with no end is code all the same: not a word of a sentence
# in a string (one whose names are used, or with a number before it in a
# text with definitions or ends).
[* | block:WtBlock] -> [* | bool]
word wt-is-code?
    let b:WtBlock in
        wt_part @ not if 1 ret end
        wt_n @ for i in
            wt_of @ i cell@ let nm:WtName in nm if nm.block@ b == if 1 ret end end end
        end
        wt_whole @ b.at@ 0 > and and-if b.at@ 1 - tok-text drop u8@ '0' - 10 u< end
    end
end

# A with block, or a quotation with copies.
[* | block:WtBlock] -> [*]
word wt-convert
    let b:WtBlock in
        b.last@ 0 < if
            b.kind@ WtKind.cell == b wt-is-code? and if b.at@ wt-at WT_WHY_END undecided end ret
        end
        b.why@ if
            b.why_n@ 0 > if b.at@ wt-at b.why@ b.why_n@ undecided end
            b wt-leave-copies ret
        end
        b wt-uses
        b.count@ for k in
            wt_names@ b.first@ k + da_get let nm in
                nm.sort@ WtSort.cell == if
                    b nm wt-rename
                    nm.new@ nm.text@ != nm.copied@ and if b.at@ wt-at WT_WHY_COPIED undecided b wt-leave-copies ret end
                    nm.new@ nm.text@ != b.kind@ WtKind.quotation == and if b.at@ wt-at WT_WHY_COPIED undecided ret end
                end
            end
        end
        b.kind@ WtKind.cell == if
            b.at@ "let" "with -> let" wt-replace
            b.count@ for k in
                wt_names@ b.first@ k + da_get let nm in
                    nm.new@ nm.text@ != if
                        b.at@ 1 + k + wt-at nm.len@ nm.new@ nm.new_n@ "a name that hides a word" edit
                    end
                end
            end
        end
        b.last@ b.body@ - for k in
            b.body@ k + let i in
                wt_of @ i cell@ let nm:WtName in
                    nm and-if nm.block@ b == nm.sort@ WtSort.cell == and end if i nm wt-write-use end
                end
            end
        end
    end
end

# ---- The rules upto and range ----

# Whether code of the block (not of a quotation in it) reads what is on the
# return stack from before it: not what it put there itself, nor the count of
# a for in it.
[* | block:WtBlock] -> [* | bool]
word wt-reads-rstack?
    let b:WtBlock in
        b.body@ 0 let i own in
            while i b.last@ < do
                i lt-quote? if i 1 + wt-close-of dup 0 > if i! else drop end end
                i tok-code? if
                    i ">r" tok= if 1 own+!
                    elif i "r>" tok= i "rdrop" tok= or if -1 own+! own 0 < if 1 ret end
                    elif i "r@" tok= if own 0 == if i b wt-in-for? not if 1 ret end end
                    elif i "rpick" tok= i "rdepth" tok= or if 1 ret end
                end
                1 i+!
            end
        end
        0
    end
end

# Whether token i is in a for of the block.
[*, i:int | block:WtBlock] -> [* | bool]
word wt-in-for?
    let i b:WtBlock in
        wt_blocks@ da_len for k in
            wt_blocks@ k da_get let f in
                f.at@ b.at@ > f.at@ i < and f.last@ i > and if f.at@ "for" tok= if 1 ret end end
            end
        end
        0
    end
end

# Whether a loop around the block got the name.
[*, block:WtBlock, text:ptr | len:int] -> [* | bool]
word wt-given?
    let b:WtBlock a n in
        wt_given @ da_len 3 / for k in
            wt_given @ k 3 * da_get let o:WtBlock in
                o.at@ b.at@ < o.last@ b.last@ > and if
                    wt_given @ k 3 * 1 + da_get wt_given @ k 3 * 2 + da_get a n streq if 1 ret end
                end
            end
        end
        0
    end
end

# A name for the loop's index that nothing in its body has.
[* | block:WtBlock] -> [*, text:ptr | len:int]
word wt-index-name
    let b in
        0 begin
            "i j k m q u v w i2 j2 k2 m2 i3 j3 k3" " " let l ln s sn in
                dup while dup 0 > do
                    l ln s sn index_of 1 + let p in p l+! ln p - ln! end
                    1 -
                end
                drop
                l ln s sn index_of dup 0 < if drop ln end l swap
            end
            let a n in
                b a n wt-used-word? b a n wt-given? or not if
                    drop wt_given @ b da_push a da_push n da_push wt_given! a n ret
                end
            end
            1 + dup 14 > if drop "index_" ret end
        again
    end
end

# Token i is the first of its line.
[* | i:int] -> [* | bool]
word wt-line-start?
    tok-off while dup 0 > and-if cur_text @ over + 1 - u8@ is? [' ' | 9] end do 1 - end
    dup 0 == if drop 1 else cur_text @ + 1 - u8@ 10 == end
end

# Where the line of token i starts (in the text).
[* | i:int] -> [* | offset:any]
word wt-line-of tok-off while dup 0 > and-if cur_text @ over + 1 - u8@ 10 != end do 1 - end end

# Whether the place in the text is in a string.
[* | offset:int] -> [* | bool]
word wt-in-string?
    let o in
        wt_n @ for i in
            i tok-kind Kind.string == if i tok-off o < i tok-off i tok-len + o > and if 1 ret end end
        end
        0
    end
end

# How many spaces the line there starts with.
[* | offset:int] -> [* | n:int]
word wt-indent let o in 0 while cur_text @ o + over + u8@ ' ' == do 1 + end end end

# The lines that start in from..to-1 of the text n spaces less deep, once all
# loops are seen (wt-dedent-all: a line may be in several).
[*, from:int, to:int | n:int] -> [*]
word wt-dedent
    let from to n in
        from while dup to < do
            let p in
                p wt-in-string? not if
                    wt_deep @ p cell@ n + let k in wt_deep @ p k cell! end
                end
                cur_text @ p + to p - 10 index_of_byte dup 0 < if drop to else p + 1 + end
            end
        end
        drop
    end
end

# The lines written less deep; those that go (-1 there and less) not.
[*] -> [*]
word wt-dedent-all
    cur_text_n @ for p in
        wt_deep @ p cell@ let n in
            n 0 > if
                p wt-indent n min let k in
                    k 0 > if wt_base @ p + k "" "the lines of a let's body, now the loop's" edit end
                end
            end
        end
    end
end

# `upto let NAME in BODY end end` written with the name at the loop (WORD NAME
# in); 0: it is of another shape.
[*, block:WtBlock, word:ptr | word_len:int] -> [* | bool]
word wt-let-loop
    let b:WtBlock w wn in
        b.body@ "let" wt-code= not if 0 ret end
        wt_blocks@ da_len for k in
            wt_blocks@ k da_get let l in
                l.at@ b.body@ != if continue end
                l.count@ 1 != l.last@ 0 < or if 0 ret end
                l.last@ 1 + b.last@ != if 0 ret end
                wt_names@ l.first@ da_get let nm in
                    nm.held@ nm.set@ or nm.sort@ WtSort.value != or if 0 ret end
                    nm.type_n@ 0 > if nm.type@ nm.type_n@ "int" streq not if 0 ret end end
                    b.at@ tok-off b.at@ tok-len + l.at@ tok-off wt-blank? not if 0 ret end
                    l.last@ tok-off 3 + b.last@ tok-off wt-blank? not if 0 ret end
                    w wn " " str_cat 2dup nm.text@ nm.len@ str_cat 2swap str_free 2dup " in" str_cat 2swap str_free
                    let t tn in
                        b.at@ wt-at l.body@ 1 - wt-after over - t tn "the index named at the loop" edit
                        t tn str_free
                    end
                    # (a line start in what goes: not less deep for an outer loop)
                    l.at@ wt-line-start? if wt_deep @ l.at@ wt-line-of -1000000 cell! end
                    l.last@ wt-line-start? b.last@ wt-line-start? and l.at@ wt-line-start? and if
                        # (the let's lines: its own went, its end's goes)
                        l.at@ wt-line-of wt-indent b.last@ wt-line-of wt-indent - 0 max let deep in
                            cur_text @ l.body@ 1 - tok-off + cur_text_n @ l.body@ 1 - tok-off - 10 index_of_byte
                            l.body@ 1 - tok-off + 1 + l.last@ wt-line-of deep wt-dedent
                            wt_deep @ l.last@ wt-line-of -1000000 cell!
                            wt_base @ l.last@ wt-line-of + b.last@ wt-line-of l.last@ wt-line-of - "" "the let's end" edit
                        end
                    else
                        b.last@ wt-line-start? if wt_deep @ b.last@ wt-line-of -1000000 cell! end
                        l.last@ wt-after b.last@ wt-after over - "" "the let's end" edit
                    end
                    1 ret
                end
            end
        end
        0
    end
end

# Whether the text defines a word of the rule's name: none of arr.sl's there.
[*] -> [* | bool]
word wt-own-loop?
    wt_n @ for i in
        i 0 > and-if i wt_rule @ 1 == if "upto" else "range" end tok= end if
            i 1 - "word" tok= i 1 - "macro" tok= or i 1 - ":asm" tok= or if 1 ret end
        end
    end
    0
end

# An upto or range (the rule's).
[* | block:WtBlock] -> [*]
word wt-loop
    let b:WtBlock in
        b.kind@ WtKind.counted != if ret end
        b.at@ wt_rule @ 1 == if "upto" else "range" end tok= not if ret end
        # (`:[range]m` in a string is text: a loop has its numbers before it)
        wt_part @ b.at@ 0 > and if b.at@ 1 - "[" tok= if ret end end
        wt_rule @ 1 == if "for" else "range" end let w wn in
            b.count@ 0 > if
                wt_rule @ 1 == if b.at@ "for" "upto NAME in -> for NAME in" wt-replace end ret
            end
            b.last@ 0 < if b wt-is-code? if b.at@ wt-at WT_WHY_END undecided end ret end
            b wt-reads-rstack? if b.at@ wt-at WT_WHY_RSTACK undecided ret end
            b w wn wt-let-loop if ret end
            b.body@ "drop" wt-code= b.body@ b.last@ < and let dropped in
                dropped wt_rule @ 1 == and if
                    b.at@ "for" "upto drop -> for" wt-replace
                else
                    b wt-index-name let a n in
                        w wn " " str_cat 2dup a n str_cat 2swap str_free 2dup " in" str_cat 2swap str_free let t tn in
                            b.at@ t tn "the index named" wt-replace t tn str_free
                        end
                        dropped not if
                            a n " " str_cat let t tn in b.body@ wt-at 0 t tn "the index pushed by its name" edit t tn str_free end
                        end
                    end
                end
                dropped if b.body@ "the index not pushed" wt-cut-name end
            end
        end
    end
end

# ---- The rule is ----

[*] -> [* | n:int]
word is-count is_els @ da_len 2 / end

# Element k as it is written.
[* | k:int] -> [*, text:any | len:int]
word is-el 2 * let k in is_els @ k da_get is_els @ k 1 + da_get end end

# Only blanks between token i and token j after it.
[*, i:int | j:int] -> [* | bool]
word is-gap? let i j in i tok-off i tok-len + j tok-off wt-blank? end end

# The text is a constant's name as they are written: BIG_ONE, Color.red.
[*, text:ptr | len:int] -> [* | bool]
word is-const?
    let a n in
        a u8@ 'A' - 26 u< not if 0 ret end
        a n '.' index_of_byte let dot in
            dot 0 > if
                a n + 1 - u8@ let c in c is? ['@' | '!' | ']'] end if 0 ret end
            else
                n for i in a i + u8@ let c in c 'A' - 26 u< c '0' - 10 u< or c '_' == or not if 0 ret end end end
            end
        end
        a n wt-effect let e in e is? [1 | -1] end
    end
end

# Token i can stand between the [ ] of is? as it is.
[* | i:int] -> [* | bool]
word is-element?
    let i in
        i wt_n @ >= if 0 ret end
        i tok-kind Kind.char == if 1 ret end
        i tok-kind Kind.plain != if 0 ret end
        wt_of @ i cell@ dup if WtName.sort@ WtSort.value == ret end drop
        wt_dot @ i cell@ if 0 ret end
        i tok-text let a n in a n parse_int nip a n is-const? or end
    end
end

# How many tokens at i give the value again that the chain's first ones, at
# first, gave; as many as a flag's place each has depth results over the value
# (0: none).  is_took is 1 when they take it.
[*, i:int, first:int | depth:int] -> [* | n:int]
word is-value
    let i first depth in
        first "dup" tok= if
            i first == if 1 ret end
            i "over" wt-code= depth 1 == and if 1 ret end
            i "2" wt-code= i 1 + "pick" wt-code= and depth 2 == and if 2 ret end
            i "swap" wt-code= depth 1 == and i "rot" wt-code= depth 2 == and or if 1 is_took! 1 ret end
            0 ret
        end
        is_wide @ for k in
            i k + wt_n @ < and-if i k + tok-text first k + tok-text streq i k + tok-code? and end not if 0 ret end
        end
        is_wide @
    end
end

# How many tokens the value at token i is: a dup, a local or a field of one, or
# the two cells of a text (0: none that is read without a side effect).
[* | i:int] -> [* | n:int]
word is-names
    let i in
        i "dup" tok= if 1 ret end
        i tok-kind Kind.plain != if 0 ret end
        wt_dot @ i cell@ if
            i tok-text let a n in a n + 1 - u8@ '@' == a n '[' index_of_byte 0 < and if 1 ret end end
        end
        wt_of @ i cell@ let nm:WtName in
            nm 0 == if 0 ret end
            i 1 + wt_n @ < and-if i 1 + tok-kind Kind.string == end if nm.sort@ WtSort.pair == ret end
            nm.sort@ WtSort.value != if 0 ret end
            i 2 + wt_n @ < and-if i 2 + tok-kind Kind.string == wt_of @ i 1 + cell@ 0 != and end if 2 else 1 end
        end
    end
end

# What a result of a part of a chain is.
enum IsPart
    set         # whether the value is one of some elements
    least       # whether it is E or more
    most        # whether it is E or less
end

# The part token i, an element, and the operator after it are (-1: none).
[* | i:int] -> [* | part:int]
word is-part
    let i in
        i 1 + wt_n @ >= if -1 ret end
        i tok-kind Kind.string == if i 1 + "streq" tok= is_first @ "dup" tok= not and if IsPart.set as int else -1 end ret end
        i is-element? not if -1 ret end
        i 1 + "==" tok= if IsPart.set as int ret end
        i 1 + ">=" tok= if IsPart.least as int ret end
        i 1 + "<=" tok= if IsPart.most as int ret end
        -1
    end
end

# The or or the and at token i makes one part of the two on top.
[*, parts:ptr | i:int] -> [* | bool]
word is-joins?
    let ps i in
        ps da_len let n in
            n 2 < if 0 ret end
            ps n 2 - da_get ps n 1 - da_get let a b in
                i "or" tok= if a IsPart.set == b IsPart.set == and ret end
                i "and" tok= not if 0 ret end
                a IsPart.least == b IsPart.most == and a IsPart.most == b IsPart.least == and or not if 0 ret end
                # (a range: of two numbers or characters, in their order)
                is-count let m in
                    m 2 - is-el m 1 - is-el a IsPart.most == if 2swap end
                    let lo lon hi hin in
                        lo lon is-number hi hin is-number let x okx y oky in okx oky and x y <= and end not if 0 ret end
                        lo lon ".." str_cat 2dup hi hin str_cat 2swap str_free let t tn in
                            is_els @ m 2 - 2 * da_truncate t da_push tn da_push is_els! is_keep@ t tn strlist_push is_keep!
                        end
                    end
                end
                1
            end
        end
    end
end

# A number's or a character's value (of \xHH and \u{H} none).
[*, text:ptr | len:int] -> [*, value:int | ok:bool]
word is-number
    let a n in
        a u8@ '\'' != if a n parse_int ret end
        n 3 == if a 1 + u8@ 1 ret end
        n 4 == a 1 + u8@ '\\' == and if
            a 2 + u8@ match
                ['n'] => 10 1
                ['t'] => 9 1
                ['r'] => 13 1
                ['0'] => 0 1
                ['e'] => 27 1
                ['\\' | '\'' | '"'] => a 2 + u8@ 1
                [_] => 0 0
            end
            ret
        end
        0 0
    end
end

# Where the chain that starts at token i ends (its last token, -1: none is
# here): its elements in is_els, is_took 1 when it takes the value.
[* | i:int] -> [* | end:int]
word is-chain
    let i in
        i is_first! i is-names is_wide! 0 is_took!
        is_wide @ 0 == if -1 ret end
        8 da_new i -1 0 0 let ps at end_ took count in
            while at wt_n @ < do
                ps da_len 2 >= at "or" tok= at "and" tok= or and if
                    ps at is-joins? not if break end
                    at "and" tok= let range in
                        ps da_pop drop da_pop drop IsPart.set as int da_push ps!
                    end
                    1 at+!
                else
                    is_took @ if break end
                    at i ps da_len is-value let n in
                        n 0 == if break end
                        at n + is-part let part in
                            part 0 < if is_took @ took is_took! drop break end
                            ps part da_push ps!
                            at n + tok-text let t tn in is_els @ t da_push tn da_push is_els! end
                            n 2 + at+!
                        end
                    end
                end
                ps da_len 1 == and-if ps 0 da_get IsPart.set == end if
                    is-count count! at 1 - end_! is_took @ took!
                end
            end
            ps da_free
            took is_took!
            is_els @ count 2 * da_truncate is_els!
            # (one test alone stays, a range does not)
            count 0 == if -1 end_! end
            count 1 == if 0 is-el ".." contains? not if -1 end_! end end
            end_
        end
    end
end

# The chain from token i to token end written as V is? [ ... ].
[*, i:int | end:int] -> [*]
word is-write
    let i end_ in
        end_ i - for k in i k + i k + 1 + is-gap? not if i wt-at IS_WHY_COMMENT undecided ret end end
        256 strbuf_new let sb in
            is_took @ not if is_wide @ for k in sb i k + tok-text strbuf_append " " strbuf_append drop end end
            sb "is? [" strbuf_append drop
            cur_text @ i tok-off 10 last_index_of_byte 1 + let line in
                i tok-off line - sb strbuf_len + let col in
                    is-count for k in
                        k is-el let t tn in
                            k if
                                col tn + 100 > if
                                    # (a long one goes on on the next line, a step deeper)
                                    sb " |\n" strbuf_append line wt-indent 4 + for " " strbuf_append end drop line wt-indent 4 + col!
                                else sb " | " strbuf_append drop 3 col+! end
                            end
                            sb t tn strbuf_append drop tn col+!
                        end
                    end
                end
            end
            sb "]" strbuf_append drop
            i wt-at end_ wt-after over - sb strbuf_str "a chain of == and or -> is? [ ]" edit
            sb strbuf_free
        end
        1 is_made!
    end
end

# Whether the definition around token i is compile-time code (`end immediate`, `end
# compile-only`).  u<, which is? has for ranges, is an :asm word: compile-time
# code runs it much slower than >= and <=.
[* | i:int] -> [* | bool]
word is-compile-time?
    let i in
        while i 1 + wt_n @ < do
            i "word" tok= if 0 ret end
            i "end" tok= if i 1 + "immediate" tok= i 1 + "compile-only" tok= or if 1 ret end end
            1 i+!
        end
    end
    0
end

# Whether token i is between an ifdef and its endif: not in every program.
[* | i:int] -> [* | bool]
word in-ifdef?
    0 swap for i in
        i "ifdef" tok= i "ifndef" tok= or if 1 + elif i "endif" tok= if 1 - end
    end
    0 >
end

# import lang/is.sl after the file's first imports.
[*] -> [*]
word is-imports
    -1 ntoks for i in
        i "import" tok= i 1 + ntoks < and if
            i 1 + "is.sl" tok= i 1 + "lang/is.sl" tok= or if drop ret end
            i in-ifdef? not if drop i 1 + end
        elif i "word" tok= if break end
    end
    let at in at 0 >= if at wt-after 0 "\nimport lang/is.sl" "import lang/is.sl" edit end end
end

# (Not in the files stdlib.sl is made of, which is.sl is read after, nor where
# a word of the program's has the name.)
[*] -> [*]
word is-file
    0 is_made! 0 wt_base! 0 wt_part!
    0 ntoks 1 - for i in
        i "import" tok= i 1 + "stdlib.sl" tok= and if drop 1 end
        i "is?" tok= if i 1 + "[" tok= not if drop 0 break end end
    end
    not if ret end
    lt-known-openers "if" lt-open-add "enum" lt-open-add "variant" lt-open-add bt-own-openers cur-text lt-scan-openers
    wt_files@ cur_i @ da_get wt_mine!
    wt-scan 32 da_new is_els! strlist_new is_keep!
    0 while dup wt_n @ < do
        is_els @ da_clear is_els!
        dup is-chain let end_ in
            end_ 0 >= if
                dup is-compile-time? not if dup end_ is-write end
                drop end_
            end
        end
        1 +
    end drop
    is_els @ da_free is_keep@ strlist_free
    wt-unscan lt_open@ smap_free 0 wt_mine!
    is_made @ if is-imports end
end

# ---- Texts ----

# The strings of the text read, and the comments after code (these of the
# file's own text only).
[*] -> [*]
word wt-note-texts
    0 let was in
        wt_n @ for i in
            i tok-kind Kind.string == i tok-len 8 > and if
                wt_texts@ i tok-off 1 + da_push i tok-len 2 - da_push wt_texts!
            end
            wt_part @ not if i was wt-note-trail end
            i tok-off i tok-len + was!
        end
        wt_part @ not if cur_text_n @ was wt-note-trail-to end
    end
end

[*, i:int | from:int] -> [*]
word wt-note-trail swap tok-off swap wt-note-trail-to end

# A comment between two tokens, on the line of the first.
[*, to:int | from:int] -> [*]
word wt-note-trail-to
    let to from in
        from 0 > to from > and if
            cur_text @ from + to from - '#' index_of_byte let k in
                k 0 > if
                    cur_text @ from + k 10 index_of_byte 0 < if wt_trails@ wt_base @ from + k + da_push wt_trails! end
                end
            end
        end
    end
end

# Whether the text has a with block (`with NAME ... in` in code).
[*] -> [* | bool]
word wt-with-here?
    ntoks for i in
        i "with" tok= if
            i 1 + while dup ntoks < and-if dup wt-name-token? over "in" tok= not and end do 1 + end
            dup ntoks < if dup "in" tok= swap i 1 + > and else drop 0 end if 1 ret end
        end
    end
    0
end

# A text in the file (at base) read as code and rewritten, then its strings
# (part 1: it is a string's itself).
[*, text:ptr, len:int, base:any | part:int] -> [*]
word wt-text
    let t tn base part in
        cur_text @ cur_text_n @ cur_toks @ cur_lines@ wt_base @ wt_part @ wt_texts@ wt_old @
        let ct cn ck cl cb cp cs old in
            t cur_text! tn cur_text_n! 0 cur_toks! 0 cur_lines! base wt_base! part wt_part! 16 da_new wt_texts!
            lex wt_old @ or-if wt-with-here? end wt_old!
            wt-scan
            0 wt_n @ for i in i "end" tok= i "word" tok= or if drop 1 break end end wt_whole!
            wt-note-texts
            wt_rule @ if tn zero-cells wt_deep! end
            wt_rule @ and-if wt-own-loop? end not if wt_blocks@ da_len else 0 end for k in
                wt_blocks@ k da_get let b in
                    wt_rule @ 0 == if
                        b.kind@ WtKind.cell == b.kind@ WtKind.quotation == b.count@ 0 > and wt_old @ and or if b wt-convert end
                    elif wt_rule @ 3 < if b wt-loop end
                end
            end
            wt_rule @ 3 == if wt_n @ for j in j am-store end end
            wt_rule @ 4 == if wt_n @ for j in j cn-token end end
            wt_rule @ if wt-dedent-all wt_deep @ tn 1 max 8 * free end
            wt-unscan cur_toks @ da_free cur_lines@ da_free
            wt_texts@ da_len 2 / for k in wt_texts@ k 2 * da_get wt_texts@ k 2 * 1 + da_get wt-string end
            # (a word upto in a string is one of old code only where there is some)
            part not wt_rule @ 1 != o_rules@ strlist_len 0 > or nedits 0 > or and if
                wt_texts@ da_len 2 / for k in wt_texts@ k 2 * da_get wt_texts@ k 2 * 1 + da_get wt-say-left end
            end
            wt_texts@ da_free
            ct cur_text! cn cur_text_n! ck cur_toks! cl cur_lines! cb wt_base! cp wt_part! cs wt_texts! old wt_old!
        end
    end
end

# A string of the text: its content as code (an escape as what it stands for,
# in as many bytes).
[*, offset:int | len:int] -> [*]
word wt-string
    let o n in
        cur_text @ o + n str_copy let t tn in
            t tn wt-has-one? if
                0 while dup 1 + tn < do
                    dup t + let p in
                        p u8@ '\\' == if
                            p 1 + u8@ let e in
                                # (of a string in the string: an escaped quote, or another escape)
                                e '\\' == if
                                    dup 3 + tn < and-if p 2 + u8@ '\\' == p 3 + u8@ '"' == and end if
                                        p 1 + ' ' u8! p 2 + '\\' u8! 2 +
                                    end
                                elif e 'n' == if p 1 + 10 u8!
                                elif e 'x' == dup 3 + tn < and if p 1 + 3 ' ' memset 2 +
                                elif e '"' != if p 1 + ' ' u8! end
                            end
                            p ' ' u8!
                            1 +
                        end
                    end
                    1 +
                end
                drop
                t tn wt_base @ o + 1 wt-text
            end
            t tn str_free
        end
    end
end

# Where the name (letters, digits, - ? and more: up to a blank, a quote or a
# backslash) that starts there ends.
[*, text:ptr, len:int | from:int] -> [* | to:int]
word wt-name-end
    let t tn from in
        from while dup tn < and-if t over + u8@ let c in c ' ' > c '"' != and c '\\' != and end end do 1 + end
    end
end

# Whether an edit or a note of the file is there.
[* | offset:any] -> [* | bool]
word wt-known-place?
    let o in
        nedits for i in i 0 edit-at o == if 1 ret end end
        nnotes for i in i 0 note-at o == if 1 ret end end
        0
    end
end

# Whether names and an "in" follow (the with ends at from), and one of the
# names is read by @ or written by ! after that: no sentence.
[*, text:ptr, len:int | from:int] -> [* | bool]
word wt-old-with?
    let t tn from in
        from 0 let at names in
            while at tn < and-if t at + u8@ ' ' == end do
                t tn at 1 + wt-name-end let to in
                    t at + 1 + to at - 1 - let nm nn in
                        nn 0 == if 0 ret end
                        nm nn "in" streq if
                            from let k in
                                while k at < do
                                    t tn k 1 + wt-name-end let e in
                                        t k + e k - " " str_cat let q qn in
                                            t to + tn to - q qn "@" str_cat 2dup let r rn in contains? r rn str_free end
                                            t to + tn to - q qn "swap !" str_cat 2dup let r rn in contains? r rn str_free end or
                                            q qn str_free
                                        end if names 0 > ret end
                                        e k!
                                    end
                                end
                            end
                            0 ret
                        end
                        1 names+!
                    end
                    to at!
                end
            end
            0
        end
    end
end

# The places in a string of the text that still have the rule's old form and
# that nothing was said of (a text in pieces, a list of words).
[*, offset:int | len:int] -> [*]
word wt-say-left
    wt_rule @ match [0] => "with" [1] => "upto" [_] => 2drop ret end
    let o n w wn in
        # (a word of the text's own by that name)
        cur_text @ o + n "word upto" contains? if ret end
        cur_text @ o + 0 let t at in
            while at n < do
                t n at wt-name-end let to in
                    to at == if 1 at+! continue end
                    t at + to at - w wn streq if
                        wt_rule @ or-if t n to wt-old-with? end if
                            wt_base @ o + at + dup wt-known-place? if drop else WT_WHY_LEFT undecided end
                        end
                    end
                    to at!
                end
            end
        end
    end
end

# ---- The rule add ----

# What token j, NAME! or NAME.FIELD!, sets (name 0: it is no such store).
[* | j:int] -> [*, name:any | dotted:int]
word am-target
    let j in
        j tok-code? not if 0 0 ret end
        j tok-text let t tn in
            tn 2 < if 0 0 ret end
            t tn + 1 - u8@ '!' != t tn + 2 - u8@ '+' == or if 0 0 ret end
            wt_puts @ j cell@ dup if dup WtName.sort@ WtSort.value == if 0 ret end end drop
            # (a field of a name that says its struct, or a cell of a text)
            wt_dot @ j cell@ dup if dup let nm:WtName in nm.sort@ WtSort.pair == nm.sort@ WtSort.value == nm.type_n@ 0 > and or end if 1 ret end end drop
        end
        0 0
    end
end

# Whether token i reads what token j, a store, sets.
[*, i:int, j:int, name:WtName | dotted:int] -> [* | bool]
word am-reads?
    let i j nm:WtName dotted in
        i 0 < if 0 ret end
        dotted not if wt_of @ i cell@ nm == ret end
        wt_dot @ i cell@ nm != if 0 ret end
        i tok-text j tok-text 1 - let r rn s sn in
            nm.sort@ WtSort.pair == if r rn s sn streq ret end
            rn sn 1 + == and-if r rn 1 - s sn streq r rn + 1 - u8@ '@' == and end
        end
    end
end

const AM_PURE " + - * / % min max neg abs not and or band bor bxor bnot shl shr sar == != < > <= >= u< u> u<= u>= @ u8@ i8@ c@ u16@ i16@ u32@ i32@ i64@ dup over swap drop nip tuck rot -rot f+ f- f* f/ int>float float>int cells cell+ "

# Whether the tokens only read and compute: nothing they do changes a variable.
[*, from:int | to:int] -> [* | bool]
word am-pure?
    let from to in
        to from - for k in
            from k + let i in
                i tok-code? if
                    wt_puts @ i cell@ if 0 ret end
                    i tok-text let a n in
                        wt_of @ i cell@
                        wt_dot @ i cell@ if a n + 1 - u8@ dup '!' != swap ']' != and or end
                        a n am-number? or AM_PURE a n wt-listed? or a n am-constant? or
                        not if 0 ret end
                    end
                end
            end
        end
        1
    end
end

# The name of a const (A_NAME) or a struct's size.
[*, text:ptr | len:int] -> [* | bool]
word am-constant?
    let a n in
        a n wt-effect 1 != if 0 ret end
        a n ".size" ends_with? if 1 ret end
        n 1 > and-if a u8@ 'A' - 26 u< end not if 0 ret end
        n for i in a i + u8@ let c in c 'A' - 26 u< c '0' - 10 u< or c '_' == or not if 0 ret end end end
        1
    end
end

# The text is a number (and no word: 2dup).
[*, text:ptr | len:int] -> [* | bool]
word am-number?
    let a n in
        a n parse_int nip if 1 ret end
        # (a float: 1.5, -2e3)
        a n '.' index_of_byte 0 < if 0 ret end
        n for i in a i + u8@ let c in c '0' - 10 u< c '.' == or c '-' == or c 'e' == or c '_' == or not if 0 ret end end end
        1
    end
end

# Where `x V + x!` starts that ends at token j: its x, V making one value
# (-1: it is none).
[*, j:int, name:WtName | dotted:int] -> [* | i:int]
word am-start
    let j nm:WtName dotted in
        j 2 - while dup j 80 - 0 max >= do
            let s in
                s wt_n @ < and-if s "word" tok= s ";" tok= or end if -1 ret end
                s j nm dotted am-reads? if
                    s 1 + 0 let i d in
                        while i j 1 - < i 0 >= and do
                            i am-sets? nm == if -1 i! break end
                            i d wt-step d! i!
                        end
                        i j 1 - == d 1 == and if s ret end
                    end
                end
                s 1 -
            end
        end
        drop -1
    end
end

# The name token i sets, or the struct it changes a field of (0: none).
[* | i:int] -> [* | name:any]
word am-sets? am-target drop end

# The tokens from..j, the last a store, written as its NAME+!.
[*, j:int, from:int, what:ptr | what_len:int] -> [*]
word am-write
    let j from wh whn in
        j tok-text 1 - "+!" str_cat let t tn in
            from wt-at j wt-after over - t tn wh whn edit
            t tn str_free
        end
    end
end

# `x 3 - x!` at the store j, written -3 x+!.
[*, j:int, name:WtName | dotted:int] -> [*]
word am-minus
    let j nm:WtName dotted in
        j 3 - j nm dotted am-reads? not if ret end
        j 2 - tok-code? not if ret end
        j 2 - tok-text let c cn in
            c cn am-number? not if ret end
            j am-blanks? not if ret end
            c u8@ '-' == if c 1 + cn 1 - str_copy else "-" c cn str_cat end let t tn in
                j 3 - "x C - x! -> -C x+!" wt-cut-name
                j 2 - t tn "x C - x! -> -C x+!" wt-replace
                j j 1 - "x C - x! -> -C x+!" am-write
                t tn str_free
            end
        end
    end
end

# Only blanks between token j and the one before it (else its comment is
# said to be in the way).
[* | j:int] -> [* | bool]
word am-blanks?
    let j in
        j 1 - tok-off j 1 - tok-len + j tok-off wt-blank? dup not if j wt-at AM_WHY_COMMENT undecided end
    end
end

# Where the code from token i on has made one value and a + or the token last
# follows (-1: it does not).
[*, i:int | last:int] -> [* | j:any]
word am-value
    0 let i last d in
        while i last < do
            i "+" tok= d 1 == and if i ret end
            i d wt-step d! i!
            i 0 < if -1 ret end
        end
        i last == d 1 == and if i else -1 end
    end
end

# One token, an integer's literal.
[*, from:int | to:int] -> [* | bool]
word am-integer? let from to in from 1 + to == and-if from tok-code? end and-if from tok-text parse_int nip end end end

# `x A + B + x!` at the store j, and with - before the store, written
# A B + x+!: A or B is an integer's literal (the sum of floats has an order).
[*, j:int, name:WtName | dotted:int] -> [*]
word am-sum
    let j nm:WtName dotted in
        j 2 - while dup j 80 - 0 max >= do
            let s in
                s wt_n @ < and-if s "word" tok= s ";" tok= or end if ret end
                s j nm dotted am-reads? if
                    s 1 + j 1 - am-value let p in
                        p 0 > p j 1 - < and and-if p 1 + j 1 - am-value j 1 - == end
                        and-if s 1 + p am-integer? p 1 + j 1 - am-integer? or end if
                            nm.held@ dotted or and-if s 1 + p am-pure? p 1 + j 1 - am-pure? and not end if s wt-at AM_WHY_CHANGES undecided ret end
                            j am-blanks? not if ret end
                            s "x A + B + x! -> A B + x+!" wt-cut-name
                            p "x A + B + x! -> A B + x+!" wt-cut-name
                            j j "x A + B + x! -> A B + x+!" am-write
                        end
                    end
                    ret
                end
                s 1 -
            end
        end
        drop
    end
end

# Whether token j, G!, stores in a global with a word G+!.
[* | j:int] -> [* | bool]
word am-global?
    let j in
        wt_part @ if 0 ret end
        j tok-code? not if 0 ret end
        j tok-text let t tn in
            tn 2 < or-if t tn + 1 - u8@ '!' != end if 0 ret end
            wt_puts @ j cell@ wt_dot @ j cell@ or if 0 ret end
            t tn 1 - wt-effect 1 == t tn wt-effect 256 == and not if 0 ret end
            t tn 1 - "+!" str_cat let a n in a n wt-effect 256 == a n str_free end
        end
    end
end

# `G @ V + G!` at the store j, G a global, written V G+!, and `V G @ + G!`
# and `G @ 3 - G!`.
[* | j:int] -> [*]
word am-global
    let j in
        j tok-text 1 - let g gn in
            # (the value first: V G @ + G!)
            j 1 - "+" tok= and-if j 2 - "@" tok= j 3 - g gn tok= and end if
                j am-blanks? if j j 3 - "V G @ + G! -> V G+!" am-write end ret
            end
            j 3 - while dup j 80 - 0 max >= do
                let s in
                    s "word" tok= s ";" tok= or if ret end
                    s g gn tok= wt_of @ s cell@ 0 == and and-if s 1 + "@" tok= end if
                        s 2 + j 1 - am-value j 1 - != if ret end
                        s 2 + j 1 - am-pure? not if s wt-at AM_WHY_CHANGES undecided ret end
                        j am-blanks? not if ret end
                        j 1 - "+" tok= if
                            s "G @ V + G! -> V G+!" wt-cut-name s 1 + "G @ V + G! -> V G+!" wt-cut-name
                            j j 1 - "G @ V + G! -> V G+!" am-write ret
                        end
                        s 3 + j 1 - == and-if s 2 + tok-text am-number? end not if ret end
                        s 2 + tok-text let c cn in
                            c u8@ '-' == if c 1 + cn 1 - str_copy else "-" c cn str_cat end let t tn in
                                s "G @ C - G! -> -C G+!" wt-cut-name s 1 + "G @ C - G! -> -C G+!" wt-cut-name
                                s 2 + t tn "G @ C - G! -> -C G+!" wt-replace
                                j j 1 - "G @ C - G! -> -C G+!" am-write
                                t tn str_free
                            end
                        end
                        ret
                    end
                    s 1 -
                end
            end
            drop
        end
    end
end

# The store at token j, when it is of a sum of what it sets.
[* | j:int] -> [*]
word am-store
    let j in
        j 3 < if ret end
        j am-target let nm:WtName dotted in
            nm 0 == if j 1 - "+" tok= j 1 - "-" tok= or and-if j am-global? end if j am-global end ret end
            j 1 - "-" tok= if nedits j nm dotted am-minus nedits == if j nm dotted am-sum end ret end
            j 1 - "+" tok= not if ret end
            j 2 - j nm dotted am-reads? if
                j am-blanks? j 2 - tok-off j 2 - tok-len + j 1 - tok-off wt-blank? and if j j 2 - "V x + x! -> V x+!" am-write end ret
            end
            j nm dotted am-start let s in
                s 0 < if j nm dotted am-sum ret end
                nm.held@ dotted or if
                    s 1 + j 1 - am-pure? not if s wt-at AM_WHY_CHANGES undecided ret end
                end
                j am-blanks? not if ret end
                s "x V + x! -> V x+!" wt-cut-name
                j j 1 - "x V + x! -> V x+!" am-write
            end
        end
    end
end

# Whether the rule's word (or a q( ) is in the text.
[*, text:ptr | len:int] -> [* | bool]
word wt-has-one?
    let t tn in
        wt_rule @ match
            [0] => t tn "with" contains? t tn "q(" contains? or
            [1] => t tn "upto" contains?
            [3] => t tn "!" contains? and-if t tn "+" contains? t tn "-" contains? or end
            [4] => t tn cn-has-one?
            [_] => t tn "range" contains?
        end
    end
end

# A Markdown file's code blocks marked l2.
[*] -> [*]
word wt-markdown
    cur-text 0 0 let a n at from in
        while at n < do
            a at + n at - 10 index_of_byte dup 0 < if drop n else at + 1 + end let next in
                a at + next at - trim let l ln in
                    from 0 == if
                        l ln "```l2" starts_with? and-if ln 5 == or-if l 5 + u8@ is_alnum? not end end if next from! end
                    elif l ln "```" starts_with? if
                        a from + at from - from 0 wt-text 0 from!
                    end
                end
                next at!
            end
        end
    end
end

# The comments after code kept in their columns: more or fewer spaces before
# each, by what its line lost or grew (one stays).
[*] -> [*]
word wt-align
    nedits let n in
        wt_trails@ da_len for k in
            wt_trails@ k da_get 0 0 let at room grew in
                while at room > and-if cur_text @ at + room - 1 - u8@ ' ' == end do 1 room+! end
                room 1 > if
                    cur_text @ at 10 last_index_of_byte 1 + let start in
                        n for e in
                            e 0 edit-at start >= e 0 edit-at at < and e 4 edit-at cur_rule @ == and
                            if e 3 edit-at e 1 edit-at - e 0 edit-at start == e 3 edit-at 0 == and if drop 0 end grew+! end
                        end
                    end
                    grew room 1 - min let g in
                        g 0 > if at g - g "" "a comment kept in its column" edit end
                        g 0 < if
                            32 strbuf_new 0 g - for " " strbuf_append end let sb in
                                at 0 sb strbuf_str "a comment kept in its column" edit sb strbuf_free
                            end
                        end
                    end
                end
            end
        end
    end
end

# ---- The effects of the words ----

# The word's effect in the map; -1 when it has another there.
[*, map:ptr, name:ptr, len:int | effect:int] -> [* | map:ptr]
word wt-learn
    let m a n e in
        m a n smap_find let was found in
            found if was e == if m ret end m a n -1 smap_set ret end
        end
        m a n e smap_set
    end
end

# `NAME IN OUT PLACE...` of --emit-effects: into wt_all, and into the map when
# the file has the name.
[*, line:ptr, len:int, map:ptr | names:ptr] -> [*]
word wt-learn-line
    let l ln map names in
        l ln ' ' index_of_byte let k in
            k 0 <= if ret end
            l k + 1 + ln k - 1 - 2dup ' ' index_of_byte let r rn k2 in
                k2 0 <= if ret end
                r k2 parse_int let in_ ok in
                    r k2 + 1 + rn k2 - 1 - 2dup ' ' index_of_byte dup 0 < if drop else nip end parse_int let out_ ok2 in
                        ok ok2 and if in_ 8 shl out_ bor else -2 end let e in
                            wt_all@ l k e wt-learn drop
                            l k '.' last_index_of_byte let d in
                                d 0 > if wt_all@ l d + k d - e wt-learn drop end
                                names l d 0 > if d + k d - else k end smap_contains?
                                l k 1 - + u8@ '!' == k 1 > and if names l k 1 - smap_contains? or end
                                if
                                    map l k e wt-learn drop
                                    d 0 > if map l d + k d - e wt-learn drop end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

# The constant at token i, which --emit-effects does not list: of a number or
# a character one value, of a string two.
[* | i:int] -> [*]
word wt-learn-const
    let i in
        i 1 + ntoks < not if ret end
        0
        i 1 + tok-kind let kind in
            kind Kind.string == if drop 2 end
            kind Kind.char == if drop 1 end
            kind Kind.plain == if i 1 + tok-text am-number? if drop 1 end end
        end
        let e in e if wt_all@ i tok-text e wt-learn drop end end
    end
end

# The words of the text (an smap); of P.x its .x too, of NAME:KIND the name.
[*, text:ptr | len:int] -> [* | names:ptr]
word wt-names-of
    cur_text_n! cur_text! 0 cur_toks! 0 cur_lines! lex
    256 smap_new let m in
        ntoks for i in
            i tok-code? if
                i tok-text let a n in
                    a n ':' index_of_byte dup 0 > if n! else drop end
                    m a n 1 smap_set drop
                    i 1 > and-if i 1 - "const" tok= end if i wt-learn-const end
                    a n '.' index_of_byte let d in d 0 > if m a d + n d - 1 smap_set drop end end
                end
            end
        end
        cur_toks @ da_free cur_lines@ da_free 0 cur_toks! 0 cur_lines!
        m
    end
end

# The compiler refuses the old forms, so it is given the program as the rules
# write it with no effect known, which is right too (`&NAME` in more places): each
# file so as K.sl in the temporary directory, its imports of the others by those
# names.
global wt_drafts    # 1: the files are there

# Which .sl file the import NAME of the file at path is (-1: none of them), and
# its place when it is beside it.
[*, path:ptr, len:int, name:ptr | len:int] -> [* | k:any]
word wt-draft-of
    let p pn a an in
        p pn root-of let r rn in
            3 for i in
                i match
                    [0] => p pn path_dir a an path_join
                    [1] => r rn a an path_join
                    [_] => r rn "/stdlib/" str_cat let b bn in b bn a an str_cat b bn str_free end
                end
                let f fn in
                    f fn realpath f fn str_free let q qn err in
                        err 0 == if in_set@ q qn smap_find q qn str_free else 0 0 end
                    end
                end
                if r rn str_free ret end drop
            end
            r rn str_free
        end
        -1
    end
end

# The imports of the draft of the file at path: of another draft, or by the whole
# path of a file beside it.
[* | path:str] -> [*]
word wt-draft-imports
    let p pn in
        lex
        ntoks 1 - 0 max for i in
            i "import" tok= i 1 + tok-code? and not if continue end
            i 1 + tok-text let a an in
                p pn a an wt-draft-of let k in
                    k 0 >= if
                        32 strbuf_new k strbuf_append_int ".sl" strbuf_append strbuf_detach
                    else
                        p pn path_dir a an path_join 2dup exists? not if str_free continue end
                    end
                    let t tn in i 1 + tok-off an t tn "a draft's import" edit t tn str_free end
                end
            end
        end
        rule-made drop
    end
end

# File k as the rules write it with no effect known.
[* | k:int] -> [*, text:any | len:int]
word wt-draft
    let k in
        k cur_i! in_paths@ k strlist_get cur_path_n! cur_path!
        in_reals@ k strlist_get file_read if 2drop "" str_copy end cur_text_n! cur_text!
        1 t_quiet!
        r_names@ strlist_len for r in
            r_names@ r strlist_get 2dup " with upto range " 2swap wt-listed? -rot " elif short else-if " 2swap wt-listed? not r_on@ r da_get and or if
                r cur_rule! lex
                r_file@ r da_get call
                rule-made drop
            end
        end
        in_reals@ k strlist_get wt-draft-imports
        0 t_quiet!
        cur_text @ cur_text_n @ 0 cur_text! 0 cur_text_n!
    end
end

# Whether file k is an .sl file with one of the old forms.
[* | k:int] -> [* | bool]
word wt-old-file?
    let k in
        in_paths@ k strlist_get ".sl" ends_with? not if 0 ret end
        in_reals@ k strlist_get file_read if str_free 0 ret end
        let t tn in
            t tn "with" contains? t tn "upto" contains? or t tn "range" contains? or
            t tn str_free
        end
    end
end

[*, dir:ptr, len:int | k:int] -> [*, path:ptr | len:int]
word wt-draft-file let d dn k in 64 strbuf_new d dn strbuf_append "/" strbuf_append k strbuf_append_int ".sl" strbuf_append strbuf_detach end end

# The drafts, when a file has an old form.
[*, dir:ptr | len:int] -> [*]
word wt-write-drafts
    let d dn in
        0 in_reals@ strlist_len for k in k wt-old-file? if drop 1 break end end wt_drafts!
        wt_drafts @ not if ret end
        in_reals@ strlist_len for k in
            in_paths@ k strlist_get ".sl" ends_with? not if continue end
            k wt-draft let t tn in
                d dn k wt-draft-file let q qn in q qn t tn file_write ignore q qn str_free end
                t tn str_free
            end
        end
    end
end

# The compiler asked for the effects of the words of file k.
[*, dir:ptr, len:int, k:int | out_fd:Fd] -> [* | pid:Pid]
word wt-start
    let d dn k fd in
        in_reals@ k strlist_get let p pn in
            o_cwd @ if o_cwd @ o_cwd_n @ str_copy else p pn root-of end
            wt_drafts @ if d dn k wt-draft-file else p pn str_copy end
            let c cn q qn in
                o_l2s @ o_l2s_n @ cmd_new q qn cmd_arg "--emit-effects" cmd_arg "--check" cmd_arg "--no-cache" cmd_arg c cn cmd_cwd
                let cmd in cmd j_null@ fd j_null@ cmd_spawn_fds ignore cmd cmd_free end
                c cn str_free q qn str_free
            end
        end
    end
end

# What the compiler wrote about file k.
[*, k:int, path:ptr | len:int] -> [*]
word wt-read
    let k p pn in
        in_reals@ k strlist_get file_read if 2drop ret end
        let t tn in
            t tn wt-names-of let names in
                p pn file_read if 2drop names smap_free t tn str_free ret end
                256 smap_new let o on map in
                    0 while dup on < do
                        let at in
                            o at + on at - 10 index_of_byte dup 0 < if drop on at - end let n in
                                o at + n map names wt-learn-line
                                at n + 1 +
                            end
                        end
                    end
                    drop
                    on 0 > if wt_files@ k map da_set_at else map smap_free end
                    o on str_free
                end
                names smap_free
            end
            t tn str_free
        end
    end
end

# The words' effects, each .sl file asked for alone, o_jobs at a time (once
# for the three rules).  Without a compiler none is known: `&NAME` then where
# one is needed.
[*] -> [*]
word wt-prepare
    wt_files@ if ret end
    4096 smap_new wt_all! in_reals@ strlist_len let n in
        n zeros wt_files!
        1 o_optional! choose-l2s not if ret end
        "l2migrate-" mkdtemp let d dn err in
            err if "cannot make a temporary directory" error ret end
            d dn wt-write-drafts
            "/dev/null" O_RDWR O_CLOEXEC bor 0 open_file if drop -1 as Fd end j_null!
            0 while dup n < do
                let first in
                    first o_jobs @ + n min let stop in
                        stop first - zeros let pids in
                            stop first - for m in
                                first m + let k in
                                    in_paths@ k strlist_get ".sl" ends_with? not if continue end
                                    d dn m wt-out-file let p pn in
                                        p pn O_WRONLY O_CREAT bor O_TRUNC bor O_CLOEXEC bor 420 open_file let fd err in
                                            err 0 == if pids d dn k fd wt-start m swap da_set_at fd close ignore end
                                        end
                                        p pn str_free
                                    end
                                end
                            end
                            stop first - for m in
                                pids m da_get let pid in
                                    pid 0 > if
                                        pid 0 waitpid ignore 2drop
                                        d dn m wt-out-file let p pn in first m + p pn wt-read p pn str_free end
                                    end
                                end
                            end
                            pids da_free
                        end
                        stop
                    end
                end
            end
            drop
            j_null@ close ignore d dn rm_tree ignore d dn str_free
        end
    end
    0 cur_text! 0 cur_text_n!
end

[*, dir:ptr, len:int | m:int] -> [*, path:ptr | len:int]
word wt-out-file let d dn m in 64 strbuf_new d dn strbuf_append "/" strbuf_append m strbuf_append_int strbuf_detach end end

# One of the three rules on the file being migrated.
[* | rule:int] -> [*]
word wt-file
    wt_rule!
    cur-text wt-has-one? not if ret end
    o_rules@ strlist_len 0 > wt_old!
    lt-known-openers "if" lt-open-add "enum" lt-open-add "variant" lt-open-add bt-own-openers cur-text lt-scan-openers
    wt_files@ cur_i @ da_get wt_mine! 32 da_new wt_trails!
    cur_path @ cur_path_n @ ".sl" ends_with? if
        cur_text @ cur_text_n @ 0 0 wt-text
        # (the text's tokens again: the edits' lines are told from them)
        wt-align
    elif cur_path @ cur_path_n @ ".md" ends_with? if wt-markdown end
    wt_trails@ da_free lt_open@ smap_free 0 wt_mine!
end

[*] -> [*]
word with-file 0 wt-file end
[*] -> [*]
word upto-file 1 wt-file end
[*] -> [*]
word range-file 2 wt-file end
[*] -> [*]
word add-file 3 wt-file end
