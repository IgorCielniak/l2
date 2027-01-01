# tools/migrate/rule_small - the rules qret, defer and bytes, and the blocks an end closes
# (a part of tools/migrate/main.sl).

# ---------------------------------------------------------------------------
#  The blocks an end closes (for the rules with, upto, range and short)
# ---------------------------------------------------------------------------
#
# if, for, while, begin ... again, with, let, match, defer, arena-scope, struct,
# cstruct, cunion, and the words compile-time code registers as block openers: the
# stdlib's, and those the files name in a
# `"NAME" ct-parser-register-block-opener`.

global lt_open      # the block openers (a smap)
global lt_all       # those of all files, for the rule let (lt-prepare)

# Whether token i opens a block an end closes (if aside).
[* | i:int] -> [* | bool]
word lt-opener?
    dup tok-code? if lt_open @ swap tok-text smap_contains? else drop 0 end
end

[*, addr:ptr | len:int] -> [*]
word lt-open-add lt_open @ -rot 1 smap_set lt_open! end

# The names the text registers as block openers ("NAME" right before
# ct-parser-register-block-opener).
[*, addr:ptr | len:int] -> [*]
word lt-scan-openers
    let a n in
        "\" ct-parser-register-block-opener"
        let pa pn in
            0
            let i in
                while i pn + n <= do
                    a i + pn pa pn streq if
                        i 1 -
                        let j in
                            while j 0 >= and-if a j + u8@ '"' != end do -1 j+! end
                            j 0 >= if a j + 1 + i j - 1 - lt-open-add end
                        end
                        pn i+!
                    else
                        1 i+!
                    end
                end
            end
        end
    end
end

# Whether token i is the q of a `q(` (the q right before its parenthesis).
[* | i:int] -> [* | bool]
word lt-quote?
    let i in
        i "q" tok= i 1 + ntoks < and and-if
            i 1 + "(" tok= i tok-off i tok-len + i 1 + tok-off == and
        end
    end
end

# The block openers: the language's, the stdlib's and the files'.
[*] -> [*]
word lt-prepare
    lt-known-openers
    in_reals @ strlist_len for
        in_reals @ in_reals @ strlist_len r@ - strlist_get file_read if
            2dup lt-scan-openers str_free
        else
            2drop
        end
    end
    lt_open @ lt_all!
end

# lt_open: the language's block openers and the stdlib's.
[*] -> [*]
word lt-known-openers
    64 smap_new lt_open!
    "for" lt-open-add "while" lt-open-add "begin" lt-open-add "with" lt-open-add
    "let" lt-open-add "match" lt-open-add "defer" lt-open-add "arena-scope" lt-open-add
    "struct" lt-open-add "cstruct" lt-open-add "cunion" lt-open-add
    "try" lt-open-add "upto" lt-open-add "range" lt-open-add "foreach" lt-open-add
    "foreachwith" lt-open-add "da_foreach" lt-open-add "strlist_foreach" lt-open-add
    "test" lt-open-add "test-each" lt-open-add "property" lt-open-add
    "before-all" lt-open-add "before-each" lt-open-add "after-all" lt-open-add "after-each" lt-open-add
    "foreach_gen" lt-open-add "format" lt-open-add "grammar" lt-open-add "sq-each" lt-open-add
    "task-group" lt-open-add "task-group-ms" lt-open-add "test-async" lt-open-add
    "and-if" lt-open-add "or-if" lt-open-add
end

# ---------------------------------------------------------------------------
#  The rule qret: `dup 0 < if ret end` as `?ret`
# ---------------------------------------------------------------------------
#
# `?ret` returns the value on top when it is negative, as `dup 0 < if ret
# end` does, its with frames dropped alike; it also drops the counters of
# the for loops it is in, which `ret` leaves.  The rule rewrites the six
# tokens (white space between them, no comment) in a word's body where
# nothing before them in it is a `for` (or an `elif`, whose if this could
# be, or a quotation or macro), in a file that defines none of the words
# and uses no control-override.

# Whether token i is in a word's body, with no for, elif, quotation or
# macro between the word's start and it.
[* | i:int] -> [* | bool]
word qr-def-ok?
    let i in
        i 1 -
        let k in
            while k 0 >= do
                k tok-code? if
                    k "word" tok= if 1 ret end
                    k "for" tok= k "elif" tok= or k "[:" tok= or k ";" tok= or
                    k "macro" tok= or k ":asm" tok= or k "q(" tok= or k "fn" tok= or
                    if 0 ret end
                end
                -1 k+!
            end
        end
        0
    end
end

# The pattern tried at token i: rewritten, the token after it; else i + 1.
[* | i:int] -> [* | next:int]
word qr-at
    let i in
        i 5 + ntoks < not if i 1 + ret end
        i "dup" gv= i 1 + "0" gv= and i 2 + "<" gv= and
        i 3 + "if" gv= and i 4 + "ret" gv= and i 5 + "end" gv= and
        not if i 1 + ret end
        i i 5 + gv-run-tight? not if i 1 + ret end
        i qr-def-ok? not if i 1 + ret end
        i tok-off i 5 + tok-off 3 + i tok-off - "?ret" "dup 0 < if ret end -> ?ret" edit
        i 6 +
    end
end

[*] -> [*]
word qr-prepare end

# The rule qret on the file being migrated.
[*] -> [*]
word qr-file
    gv-scan
    0
    let skip in
        g_bad @ "dup" smap_contains? g_bad @ "<" smap_contains? or g_bad @ "if" smap_contains? or
        g_bad @ "ret" smap_contains? or g_bad @ "end" smap_contains? or g_bad @ "?ret" smap_contains? or
        skip!
        ntoks for j in j dup "control-override" gv= if 1 skip! end drop end
        skip not if
            0
            let i in
                while i ntoks < do i qr-at i! end
            end
        end
    end
    g_ok @ smap_free g_bad @ smap_free g_mac @ da_free
end

# ---------------------------------------------------------------------------
#  The rule defer: defer.sl's funcs as the language's defers
# ---------------------------------------------------------------------------
#
# defer.sl's `func NAME ... fend` was a word whose `&W defer`s ran W at
# its end, the latest first: it is written `word NAME ... end`, each
# `&W defer` as `defer W end`, and the file's `import defer.sl` goes.  A
# file using defer_frame or run_defers (frames by hand), or defining func,
# fend or defer, is left to be written by hand: its places are listed.

[*] -> [*]
word df-prepare end

[*] -> [*]
word df-file
    0 0
    let hand uses in
        ntoks for i in
            i "defer_frame" tok= i "run_defers" tok= or if 1 hand! i tok-off "defer.sl's frames by hand: write them as defer blocks" undecided end
            i "func" tok= i "fend" tok= or i "defer" tok= or if 1 uses! end
            i 0 > and-if i 1 - "word" tok= i 1 - "macro" tok= or end
            i "func" tok= i "fend" tok= or i "defer" tok= or and if 1 hand! end
        end
        hand uses not or if ret end
        ntoks for i in
            i "func" tok= if i tok-off 4 "word" "func -> word" edit end
            i "fend" tok= if i tok-off 4 "end" "fend -> end" edit end
            i "defer" tok= i 0 > and if
                i 1 - tok-text
                let a n in
                    n 1 > and-if a u8@ 38 == end i 1 - tok-code? and if
                        i 1 - tok-off i tok-off i tok-len + i 1 - tok-off -
                        n 16 + strbuf_new "defer " strbuf_append a 1 + n 1 - strbuf_append " end" strbuf_append strbuf_detach
                        let ta tn in ta tn "&W defer -> defer W end" edit ta tn str_free end
                    end
                end
            end
            i "import" tok= i 1 + ntoks < and if
                i 1 + tok-text "defer.sl" streq if
                    # (the line: the import and its newline)
                    i tok-off i 1 + tok-off i 1 + tok-len + i tok-off -
                    2dup + cur-text drop + u8@ 10 == if 1 + end
                    "" "import defer.sl dropped" edit
                end
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  The rule bytes: c@ and c! as u8@ and u8!
# ---------------------------------------------------------------------------
#
# The byte fetch and the byte store were called c@ and c!.  In a let block
# with a name c, `c!` sets the name and stores no byte, so each `c!` is
# looked up as the compiler does it:
#   - c@ and &c@ are u8@ and &u8@ everywhere (a let name c has no c@);
#   - c! stays where a let name c is in scope: of a let block, of a library's
#     block with names before its in, or of a match pattern ([Circle c] =>);
#     under a with block's c, or a for loop's index c, it is the byte store;
#   - a file with a word c@ or c! of its own, or a `global c`, keeps those.
# In a string the text is read as code of its own; in a comment, and in a
# file that is no .sl file, c@ and c! are found where they stand alone.  A
# Markdown file's code blocks marked l2 are read as code.  The text of an
# :asm body stays.  The spaces before a comment at a line's end give way, so
# that comments below each other stay so.
#
# Not decided: a c! in a definition whose blocks do not add up, or where a c
# is used that nothing seen here names (a part of a program in a string).
#
# A c! that stays is checked with the compiler: when the file has fewer
# warnings with a byte store in its place, that is said.

# What c is: a value of bt_c.
enum CName
    nothing
    settable    # a let name: c! sets it
    cell        # a with name
    index       # a for loop's
end

# What a c! is.
enum CStore
    byte
    local
    unsure
    own         # the file's own c! or its global's
end

# The blocks open.
enum BtBlock
    plain
    cases       # match
    paren
    definition
    template    # a backtick quotation
end

global bt_c         # what c is at the token read (a CName)
global bt_blocks    # the blocks open: kind, what c was before, 1 after an elif
global bt_stores    # each c! read: offset, a CStore
global bt_openers   # the words that open a block an end closes (a smap)
global bt_file      # the file's text
global bt_base      # where the text being read starts in the file
global bt_part      # 1: that text is a string's
global bt_own_at    # 1: the file defines c@
global bt_own_set   # 1: it defines c!, or a global c
global bt_own_c     # 1: it defines c
global bt_names     # the names its let and with blocks give: offset, length each
global bt_first     # the current definition's first c!, an index in bt_stores
global bt_had       # 1: it has a let or with name c
global bt_free      # how many c it uses that nothing seen names
global bt_bad       # 1: its blocks do not add up
global bt_def_off   # where it starts
global bt_trails    # the offsets of the comments after code on their line
global bt_kept      # the offsets of the c! in code that set a local

const BT_WHY_SHAPE "`c!` left as it is: the blocks of this definition do not add up here, and one of them names a c"
const BT_WHY_FREE "`c!` left as it is: a c is used here that is named elsewhere (if it is no local, write `u8!`)"
const BT_WHY_PROSE "`c!` in a comment left as it is: a local c is in scope here"
const BT_WHY_MEANT "`c!` sets the local c here, and the stack adds up only with a byte store: write `u8!`, or give the local another name"

[* | kind:BtBlock] -> [*]
word bt-push
    let k in bt_blocks @ k da_push bt_c @ da_push 0 da_push bt_blocks! end
    od_on @ if od-open end
end

# A field of the innermost block (-1 without one).
[* | field:int] -> [* | value:any]
word bt-top
    let f in
        bt_blocks @ da_len dup 0 == if drop -1 ret end
        3 - f + bt_blocks @ swap da_get
    end
end

# Whether the innermost block waits for the if of an elif.
[* | bool] -> [*]
word bt-elif
    let v in
        bt_blocks @ da_len dup 0 == if drop ret end
        1 - bt_blocks @ swap v da_set_at
    end
end

# The innermost block left: c is what it was before.
[*] -> [*]
word bt-pop
    1 bt-top bt_c!
    3 for bt_blocks @ da_pop drop drop end
    od_on @ if od-close end
end

# Whether token i, a block's name, is c (or c:KIND).
[* | i:int] -> [* | bool]
word bt-names-c?
    tok-text let a n in
        a n "c" streq a n "c:" starts_with? or
    end
end

# The in that ends the names from token i on (-1: they are no names).
[* | i:int] -> [* | j:int]
word bt-in
    let i in
        i while dup ntoks < and-if dup tok-code? end do
            dup "in" tok= if ret end
            dup tok-text let a n in
                a u8@ dup is_alpha? swap '_' == or not a n "end" streq or a n "word" streq or if drop -1 ret end
            end
            dup i - 1000 > if drop -1 ret end
            1 +
        end
        drop -1
    end
end

# Whether one of the tokens i .. j-1 names c.
[*, i:int | j:int] -> [* | bool]
word bt-any-c?
    let i j in
        j i - 0 max for k in i k + bt-names-c? if 1 ret end end
        0
    end
end

# The definition ends: its c! that cannot be told are unsure.
[*] -> [*]
word bt-finish
    bt_bad @ bt_had @ and
    bt_free @ 0 > bt_own_c @ not and
    let bad free in
        bad free or od_on @ not and if
            bt_first @ while dup bt_stores @ da_len < do
                let k in
                    bt_stores @ k 1 + da_get
                    let was in
                        was CStore.byte == was CStore.local == bad and or if
                            bt_stores @ k 1 + CStore.unsure da_set_at
                            bt_stores @ k da_get bad if BT_WHY_SHAPE else BT_WHY_FREE end undecided
                        end
                    end
                    k 2 +
                end
            end
            drop
        end
    end
    bt_stores @ da_len bt_first! bt_names @ da_clear drop 0 bt_had! 0 bt_free! 0 bt_bad!
end

# The names of the tokens i .. j-1 kept (without their kinds).
[*, i:int | j:int] -> [*]
word bt-name-all
    let i j in
        j i - 0 max for k in
            i k + tok-text 2dup ':' index_of_byte dup 0 < if drop else nip end
            let a n in
                bt_names @ a da_push n da_push bt_names!
                od_on @ if a n od-scope end
            end
        end
    end
end

# Whether token i is a name of the definition's.
[* | i:int] -> [* | bool]
word bt-named?
    tok-text let a n in
        bt_names @ da_len 2 / for k in
            bt_names @ k 2 * da_get bt_names @ k 2 * 1 + da_get a n streq if 1 ret end
        end
        0
    end
end

# Whether token i, in a string, sets another name of one letter that nothing
# seen names (`a! b! c!`): what puts the string in its place has the names.
[* | i:int] -> [* | bool]
word bt-sets-letter?
    let i in
        bt_part @ not if 0 ret end
        i tok-text let a n in
            n 2 == and-if a u8@ is_alpha? a 1 + u8@ '!' == and end not if 0 ret end
            bt_names @ da_len 2 / for k in
                bt_names @ k 2 * da_get bt_names @ k 2 * 1 + da_get a 1 streq if 0 ret end
            end
            a u8@ 'c' !=
        end
    end
end

# A definition starts at token i (word, :asm, macro): the blocks left open
# are its predecessor's mistake.
[* | i:int] -> [* | next:int]
word bt-define
    let i in
        while bt_blocks @ da_len 0 > and-if 0 bt-top BtBlock.template != end do 1 bt_bad! bt-pop end
        bt-finish
        i tok-off bt_def_off!
        i ":asm" tok= i ":py" tok= or not if BtBlock.definition bt-push end
        i 2 +
    end
end

# The blanks before the byte at offset when it is its line's first (else -1).
[* | offset:int] -> [* | n:int]
word bt-indent
    let o in
        0 while dup o < and-if cur_text @ o + over - 1 - u8@ is? [' ' | 9] end do 1 + end
        dup o == if ret end
        cur_text @ o + over - 1 - u8@ 10 != if drop -1 end
    end
end

# Whether the end at token i can be a definition's last: the definition is
# one line, or what follows stands on the end's line or starts one, no
# deeper than the definition (an end: less deep).
[* | i:int] -> [* | bool]
word bt-ends-well?
    let i in
        cur_text @ bt_def_off @ + i tok-off bt_def_off @ - 10 index_of_byte 0 < if 1 ret end
        i 1 + ntoks < not if 1 ret end
        i 1 + tok-off bt-indent bt_def_off @ bt-indent 0 max let next def in
            i 1 + "end" tok= if next 0 >= next def < and else next def <= end
        end
    end
end

[* | i:int] -> [*]
word bt-end
    let i in
        0 bt-top match
            [-1] => ret
            [BtBlock.definition] =>
                i bt-ends-well? not if 1 bt_bad! end
                bt-pop bt-finish
            [BtBlock.template] => ret
            [_] =>
                bt-pop
                bt_blocks @ da_len 0 == if bt-finish end
        end
    end
end

# A backtick: a template opens, with no local of its surroundings, or ends.
[*] -> [*]
word bt-tick
    bt_blocks @ da_len while dup 0 > do
        3 - dup bt_blocks @ swap da_get BtBlock.template == if
            drop
            while 0 bt-top BtBlock.template != do bt-pop end
            bt-pop ret
        end
    end
    drop
    BtBlock.template bt-push CName.nothing bt_c!
end

[*] -> [*]
word bt-close-paren
    0 bt-top BtBlock.paren == if bt-pop end
end

# A `q(` at token i: its body sees no local but those before its |, which
# are with names there.
[* | i:int] -> [* | next:int]
word bt-quotation
    let i in
        BtBlock.paren bt-push
        od_on @ if od_names @ da_len od_floor! end
        i 2 + while dup ntoks < and-if dup tok-code? and-if dup "|" tok= over ")" tok= or not end end do 1 + end
        let j in
            CName.nothing bt_c!
            j ntoks < and-if j "|" tok= end if
                i 2 + j bt-any-c? if CName.cell bt_c! 1 bt_had! end
                j 1 +
            else i 2 + end
        end
    end
end

# The block word at token i.
[* | i:int] -> [* | next:int]
word bt-block
    let i in
        i "if" tok= if 2 bt-top 1 == if 0 bt-elif else BtBlock.plain bt-push end i 1 + ret end
        i "match" tok= if BtBlock.cases bt-push i 1 + ret end
        i "let" tok= i "with" tok= or if
            i 1 + bt-in let j in
                j 0 < if i 1 + ret end
                BtBlock.plain bt-push i 1 + j bt-name-all
                i 1 + j bt-any-c? if i "let" tok= if CName.settable else CName.cell end bt_c! 1 bt_had! end
                j 1 + ret
            end
        end
        BtBlock.plain bt-push
        i "for" tok= and-if i 2 + dup ntoks < if "in" tok= else drop 0 end end if
            i 1 + i 2 + bt-name-all
            i 1 + bt-names-c? bt_c @ CName.settable != and if CName.index bt_c! end
            i 3 + ret
        end
        i 1 +
    end
end

# A c just read was a let name's, not one used.
[*] -> [*]
word bt-named
    CName.settable bt_c! 1 bt_had!
    bt_free @ 0 > if -1 bt_free+! end
end

# The in at token i after a library's block word (`sq-each name:str c in`):
# the names before it are let names of that block.
[* | i:int] -> [*]
word bt-library-names
    let i in
        i 1 - while dup 0 >= and-if
            dup tok-code? and-if
                dup tok-text bt_openers @ -rot smap_contains? not
                over tok-text drop u8@ dup is_alpha? swap '_' == or and
            end
        end do
            dup bt-names-c? if bt-named end
            1 -
        end
        drop
    end
end

# The => at token i: its pattern's names ([Circle c]) are let names to the
# next one.
[* | i:int] -> [*]
word bt-arm
    let i in
        0 bt-top BtBlock.cases != if ret end
        1 bt-top bt_c!
        i 1 - while dup 0 >= and-if dup "[" tok= not i 32 - 2 pick < and end do 1 - end
        dup 0 >= and-if dup "[" tok= end if
            2 + while dup i < do
                dup bt-names-c? if bt-named end
                1 +
            end
        end
        drop
    end
end

# The c! at token i.
[* | i:int] -> [*]
word bt-store
    let i in
        bt_stores @ bt_base @ i tok-off + da_push
        bt_c @ CName.settable == if CStore.local elif bt_own_set @ if CStore.own else CStore.byte end
        da_push bt_stores!
    end
end

# Token i, code.
[* | i:int] -> [* | next:any]
word bt-code
    let i in
        i "word" tok= i "macro" tok= or i ":asm" tok= or i ":py" tok= or if i bt-define ret end
        i "end" tok= i "again" tok= or if i bt-end i 1 + ret end
        i ";" tok= if while 0 bt-top BtBlock.definition == do bt-pop bt-finish end i 1 + ret end
        i "elif" tok= if 1 bt-elif i 1 + ret end
        i "c!" tok= if i bt-store i 1 + ret end
        i "c" tok= if bt_c @ CName.nothing == if 1 bt_free+! end i 1 + ret end
        i bt-sets-letter? if 1 bt_free+! i 1 + ret end
        i lt-quote? if i bt-quotation ret end
        i "(" tok= if BtBlock.paren bt-push i 1 + ret end
        i ")" tok= if bt-close-paren i 1 + ret end
        i "in" tok= if i bt-library-names i 1 + ret end
        i "=>" tok= if i bt-arm i 1 + ret end
        od_on @ if i od-token if i 1 + ret end end
        bt_openers @ i tok-text smap_contains? if i bt-named? not if i bt-block ret end end
        i 1 +
    end
end

# The c@ or c! at the file's offset written anew.
[*, offset:int, what:ptr, what_len:int, where:ptr | where_len:int] -> [*]
word bt-rename
    od_on @ if 2drop 2drop drop ret end
    str_cat let o wh whn in
        o 1 "u8" wh whn edit wh whn str_free
    end
end

# A byte that makes a word of what it touches.
[* | byte:int] -> [* | bool]
word bt-joins?
    let b in
        b is_alnum? b '_' == or b '@' == or b '!' == or b '$' == or b '-' == or b '+' == or b '*' == or
        b '%' == or b '=' == or b '?' == or b '<' == or b '>' == or b 127 > or
    end
end

# One of the quotation marks « and » (two bytes).
[* | addr:ptr] -> [* | bool]
word bt-guillemet? dup u8@ 0xc2 == swap 1 + u8@ is? [0xab | 0xbb] and end

# Whether the two bytes at p of the file stand alone in from..to-1.
[*, from:int, to:int | p:int] -> [* | bool]
word bt-alone?
    let from to p in
        bt_file @ p + let t in
            p from > if
                t 1 - u8@ let b in
                    b '.' == if 0 ret end
                    b bt-joins? p 1 - from > if t 2 - bt-guillemet? not and end if
                        # (the last letter of an escape: \n)
                        bt_part @ p 1 - from > and and-if t 2 - u8@ '\\' == b is? ['n' | 't' | 'r'] and end
                        not if 0 ret end
                    end
                end
            end
            p 2 + to >= if 1 ret end
            t 2 + u8@ let b in
                b bt-joins? p 3 + to < if t 2 + bt-guillemet? not and end b '(' == or b '[' == or if 0 ret end
                b '.' == p 3 + to < and if t 3 + u8@ bt-joins? if 0 ret end end
            end
            1
        end
    end
end

# Whether the text from..p-1 opens a let with a name c and does not end it.
[*, from:int | p:int] -> [* | bool]
word bt-let-before?
    let from p in
        bt_file @ from + p from - let a n in
            a n " let " last_index_of let k in
                k 0 < if 0 ret end
                a k + n k - let s sn in
                    s sn " c " contains? s sn " c:" contains? or s sn " in" contains? and
                    s sn " end" contains? not and
                end
            end
        end
    end
end

# What the walk said of the c! at the offset (-1: it saw none).
[* | offset:int] -> [* | store:any]
word bt-found
    let o in
        bt_stores @ da_len 2 / for k in
            bt_stores @ k 2 * da_get o == if bt_stores @ k 2 * 1 + da_get ret end
        end
        -1
    end
end

# The c@ and c! that stand alone in a part of the file that is no code of
# the file's.
[*, from:int, to:int, what:ptr | what_len:int] -> [*]
word bt-text
    let from to wh whn in
        od_on @ if from to od-prose ret end
        from while dup 1 + to < do
            let p in
                bt_file @ p + u8@ 'c' == if bt_file @ p + 1 + u8@ else 0 end
                let b in
                    b is? ['@' | '!'] and-if from to p bt-alone? end if
                        b '@' == if
                            bt_own_at @ not if p "c@ -> u8@" wh whn bt-rename end
                        else
                            p bt-found match
                                [CStore.byte] => 1
                                [-1] =>
                                    bt_own_set @ if 0
                                    elif from p bt-let-before? if 0
                                    elif bt_c @ CName.settable == bt_part @ not and if p BT_WHY_PROSE undecided 0
                                    else 1 end
                                [_] => 0
                            end
                            if p "c! -> u8!" wh whn bt-rename end
                        end
                    end
                end
                p 1 +
            end
        end
        drop
    end
end

# Whether token i defines the name.
[*, i:int, name:ptr | name_len:int] -> [* | bool]
word bt-own-word?
    let i a n in
        i 1 + ntoks < and-if i 1 + tok-code? end not if 0 ret end
        i 1 + tok-text a n streq not if 0 ret end
        i "word" tok= i ":asm" tok= or i ":py" tok= or i "const" tok= or i "global" tok= or i "extern" tok= or
    end
end

# bt_own_at, bt_own_set and bt_own_c of the text being read (a string: or of
# the file).
[*] -> [*]
word bt-own
    bt_part @ not if 0 bt_own_at! 0 bt_own_set! 0 bt_own_c! end
    ntoks for i in
        i tok-code? if
            i "c@" bt-own-word? if 1 bt_own_at! end
            i "c!" bt-own-word? if 1 bt_own_set! end
            i "c" bt-own-word? if 1 bt_own_c! i "global" tok= if 1 bt_own_set! end end
        end
    end
end

# What is between two tokens: its comments, and where one stands after code.
[*, from:int | to:int] -> [*]
word bt-gap
    let from to in
        cur_text @ from + to from - '#' index_of_byte let k in
            k 0 < if ret end
            from 0 > and-if cur_text @ from + k 10 index_of_byte 0 < end if
                bt_trails @ bt_base @ from k + + da_push bt_trails!
            end
            bt_part @ not if bt_base @ from + bt_base @ to + " in a comment" bt-text end
        end
    end
end

# c@, &c@ and &c! are the same wherever they are.
[* | i:int] -> [*]
word bt-token
    let i in
        i tok-text let a n in
            bt_base @ i tok-off + let o in
                a n "c@" streq bt_own_at @ not and if o "c@ -> u8@" "" bt-rename end
                a n "&c@" streq bt_own_at @ not and if o 1 + "c@ -> u8@" "" bt-rename end
                a n "&c!" streq bt_own_set @ not and if o 1 + "c! -> u8!" "" bt-rename end
            end
        end
    end
end

# The text being read, token by token.
[*] -> [*]
word bt-walk
    bt-own
    0 0 let i at in
        while i ntoks < do
            at i tok-off bt-gap
            i tok-off i tok-len + at!
            i tok-kind let k in
                k Kind.string == bt_part @ not and if i bt-string 1 i+! continue end
                k Kind.tick == if bt-tick 1 i+! continue end
                i tok-code? not if 1 i+! continue end
                # (a file may end at a `word` without a name)
                i bt-code ntoks min let next in
                    bt_part @ not if
                        while i next < do
                            i tok-code? if i bt-token end
                            i 1 + next < if i tok-off i tok-len + i 1 + tok-off bt-gap end
                            1 i+!
                        end
                        next 1 - ntoks < if next 1 - tok-off next 1 - tok-len + at! end
                    end
                    next i!
                end
            end
        end
        at cur_text_n @ bt-gap
    end
    bt_part @ not bt_blocks @ da_len 0 > and if 1 bt_bad! end
    bt-finish
end

# A text in the file (at base) read as code of its own, by bt-walk; a
# string's (part 1) c! are in bt_stores then.
[*, text:ptr, len:int, base:any | part:int] -> [*]
word bt-inner
    let t tn base part in
        cur_text @ cur_text_n @ cur_toks @ cur_lines @ bt_base @ bt_part @ bt_c @ bt_blocks @
        let ct cn ck cl cb cp cc bl in
            bt_names @ 16 da_new bt_names!
            bt_own_at @ bt_own_set @ bt_own_c @ bt_first @ bt_had @ bt_free @ bt_bad @ bt_def_off @
            let na oa os oc fi ha fr ba de in
                t cur_text! tn cur_text_n! 0 cur_toks! 0 cur_lines! base bt_base! part bt_part!
                CName.nothing bt_c! 16 da_new bt_blocks!
                bt_stores @ da_len bt_first! 0 bt_had! 0 bt_free! 0 bt_bad! 0 bt_def_off!
                lex bt-walk
                cur_toks @ da_free cur_lines @ da_free bt_blocks @ da_free bt_names @ da_free na bt_names!
                ct cur_text! cn cur_text_n! ck cur_toks! cl cur_lines! cb bt_base! cp bt_part! cc bt_c! bl bt_blocks!
                oa bt_own_at! os bt_own_set! oc bt_own_c! fi bt_first! ha bt_had! fr bt_free! ba bt_bad! de bt_def_off!
            end
        end
    end
end

# A string: its text read as code (an escape as what it stands for, in as
# many bytes), then its c@ and c!.
[* | i:int] -> [*]
word bt-string
    let i in
        i tok-text 2 - 0 max let a n in
            od_on @ if a 1 + n "set" contains? a 1 + n "arr_item_ptr" contains? or
            else a 1 + n "c@" contains? a 1 + n "c!" contains? or end not if ret end
            a 1 + n str_copy let t tn in
                0 while dup 1 + tn < do
                    dup t + let p in
                        p u8@ '\\' == if
                            p 1 + u8@ dup 'n' == if drop 10 elif dup '"' == not if drop ' ' end
                            p 1 + swap u8! p ' ' u8!
                            1 +
                        end
                    end
                    1 +
                end
                drop
                bt_stores @ da_len let had in
                    bt_base @ i tok-off + 1 + let at in
                        t tn at 1 bt-inner
                        bt_part @ 1 bt_part!
                        at at n + " in a string" bt-text
                        bt_part!
                    end
                    while bt_stores @ da_len had > do bt_stores @ da_pop drop drop end
                end
                t tn str_free
            end
        end
    end
end

# The c! of the code renamed, or kept for the check.
[*] -> [*]
word bt-stores-made
    od_on @ if ret end
    bt_stores @ da_len 2 / for k in
        bt_stores @ k 2 * da_get bt_stores @ k 2 * 1 + da_get match
            [CStore.byte] => "c! -> u8!" "" bt-rename
            [CStore.local] => bt_kept @ swap da_push bt_kept!
            [_] => drop
        end
    end
end

# The comments after code: the spaces before each give way to what its line
# grew by (one stays).
[*] -> [*]
word bt-align
    nedits let n in
        bt_trails @ da_len for k in
            bt_trails @ k da_get let at in
                bt_file @ at + let p in
                    0 while dup at < and-if p over - 1 - u8@ ' ' == end do 1 + end
                    0
                    let room grew in
                        room 1 > if
                            bt_file @ at 10 last_index_of_byte 1 + let start in
                                n for e in
                                    e 0 edit-at start >= e 0 edit-at at < and if grew e 3 edit-at + e 1 edit-at - grew! end
                                end
                            end
                            grew room 1 - min let g in
                                g 0 > if at g - g "" "a comment kept in its column" edit end
                            end
                        end
                    end
                end
            end
        end
    end
end

# A Markdown file: its code blocks marked l2 are code, the rest is text.
[*] -> [*]
word bt-markdown
    bt_file @ cur_text_n @ let a n in
        0 0 let from at in
            while at n < do
                a at + n at - 10 index_of_byte dup 0 < if drop n at - end at + 1 + n min let next in
                    a at + next at - trim let l ln in
                        l ln "```l2" starts_with? and-if ln 5 == or-if l 5 + u8@ is_alnum? not end end if
                            from next "" bt-text
                            next let stop in
                                while stop n < and-if a stop + n stop - ltrim "```" starts_with? not end do
                                    a stop + n stop - 10 index_of_byte dup 0 < if drop n stop - end stop + 1 + n min stop!
                                end
                                a next + stop next - next 0 bt-inner
                                stop from! stop next!
                            end
                        end
                    end
                    next at!
                end
            end
            from n "" bt-text
        end
    end
end

global bt_said      # the first run's lines of the reports: a da of line numbers

# The numbers after each MARK in the text added to the list.
[*, addr:ptr, len:int, mark:ptr, mark_len:int | lines:ptr] -> [* | lines:ptr]
word bt-said-numbers
    let a n m mn said in
        while a n m mn index_of dup 0 >= do
            mn + let k in k a+! n k - n! end
            0 while n 0 > and-if a u8@ '0' - 10 u< end do 10 * a u8@ '0' - + 1 a+! -1 n+! end
            said swap da_push said!
        end
        drop said
    end
end

# The lines (in the copy that was compiled) the compiler's reports name.
[*, addr:ptr | len:int] -> [* | lines:ptr]
word bt-said-lines
    let a n in
        ".l2migrate-" getpid as int int>str str_cat ".sl:" str_cat let m mn in
            a n "line " a n m mn 8 da_new bt-said-numbers bt-said-numbers
            m mn str_free
        end
    end
end

# A definition may start at the line's start off.
[* | off:int] -> [* | bool]
word bt-top-line?
    dup cur_text_n @ >= if drop 0 ret end
    cur_text @ over + cur_text_n @ rot - let p n in
        p u8@ is_alpha? p u8@ ':' == or and-if p n "end" starts_with? not end
    end
end

# The compiler complained of the definition the place is in.
[* | off:int] -> [* | bool]
word bt-suspect?
    let o in
        cur_text @ o "\n" count_of let line in
            line line let from to in
                o while dup 0 > and-if dup cur_text @ + 1 - u8@ '\n' == if dup bt-top-line? not else 1 end end do
                    1 - dup cur_text @ + u8@ '\n' == if -1 from+! end
                end drop
                o while dup cur_text_n @ < and-if dup cur_text @ + 1 - u8@ '\n' == if dup bt-top-line? not else 1 end end do
                    dup cur_text @ + u8@ '\n' == if 1 to+! end 1 +
                end drop
                bt_said @ da_len for k in
                    bt_said @ k da_get 1 - dup from >= swap to <= and if 1 ret end
                end
                0
            end
        end
    end
end

# The warnings and errors the compiler has for the file with the edits
# made (-1: it could not be asked).
[* | order:ptr] -> [* | reports:int]
word bt-compiled
    apply let t tn ok in
        ok not if t tn str_free -1 ret end
        in_reals @ cur_i @ strlist_get path_dir
        32 strbuf_new ".l2migrate-" strbuf_append getpid as int strbuf_append_int ".sl" strbuf_append strbuf_detach
        path_join let p pn in
            p pn t tn file_write 0 < if t tn str_free p pn str_free -1 ret end
            o_l2s @ o_l2s_n @ cmd_new p pn cmd_arg "--check" cmd_arg "--artifact" cmd_arg "obj" cmd_arg
            o_timeout @ 1000 * cmd_timeout
            dup cmd_capture let cmd oa on ea en code in
                cmd cmd_free p pn unlink drop
                bt_said @ 0 == if ea en bt-said-lines bt_said! end
                ea en "\nwarning" count_of ea en "warning" starts_with? + ea en "\nerror" count_of + ea en "error" starts_with? +
                oa on str_free ea en str_free t tn str_free p pn str_free
            end
        end
    end
end

# Each c! that stays tried as a byte store: said when the compiler has
# less to say then. (Of many only those in a definition it complains of.)
[*] -> [*]
word bt-meant
    bt_kept @ da_len 0 == o_l2s @ 0 == or if ret end
    0 bt_said!
    cur_edits @ 7 by-offset let ord in ord bt-compiled ord da_free end
    let was in
        was 1 < if ret end
        bt_kept @ da_len for k in
            bt_kept @ k da_get let o in
                bt_kept @ da_len 4 > if o bt-suspect? not if continue end end
                o 1 "u8" "" edit
                cur_edits @ 7 by-offset let ord in ord bt-compiled ord da_free end
                let now in
                    nedits 1 - let e in e 2 edit-at e 3 edit-at str_free e 5 edit-at e 6 edit-at str_free end
                    7 for cur_edits @ da_pop drop drop end
                    now 0 < not now was < and if o BT_WHY_MEANT undecided end
                end
            end
        end
    end
end

[*] -> [*]
word bt-prepare 1 o_optional! choose-l2s drop end

# A library's block word (not the language's own) is none where the file defines a word of the name.
[*] -> [*]
word bt-own-openers
    ntoks 1 - 0 max for i in
        i "word" tok= i ":asm" tok= or i 1 + tok-code? and if
            i 1 + tok-text let a n in
                " for while begin with let match defer arena-scope if struct cstruct cunion " a n contains? not if
                    lt_open @ a n smap_remove drop drop
                end
            end
        end
    end
end

# The rule bytes on the file being migrated.
[*] -> [*]
word bt-file
    lt-known-openers "if" lt-open-add "enum" lt-open-add bt-own-openers cur-text lt-scan-openers lt_open @ bt_openers!
    cur_text @ bt_file! 0 bt_base! 0 bt_part! CName.nothing bt_c!
    16 da_new bt_blocks! 16 da_new bt_names! 64 da_new bt_stores! 64 da_new bt_trails! 16 da_new bt_kept!
    0 bt_first! 0 bt_had! 0 bt_free! 0 bt_bad! 0 bt_def_off!
    0 bt_own_at! 0 bt_own_set! 0 bt_own_c!
    cur_path @ cur_path_n @ let p pn in
        p pn ".sl" ends_with? if bt-walk
        elif p pn ".md" ends_with? if bt-markdown
        else 0 cur_text_n @ "" bt-text end
        bt-stores-made bt-align
        p pn ".sl" ends_with? od_on @ not and if bt-meant end
    end
    lt_open @ smap_free
    bt_blocks @ da_free bt_names @ da_free bt_stores @ da_free bt_trails @ da_free bt_kept @ da_free
end
