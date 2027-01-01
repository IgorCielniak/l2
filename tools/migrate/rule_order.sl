# tools/migrate/rule_order - the rule order: da_set and its like by their names today, the
# value last (a part of tools/migrate/main.sl).

#
# Words that store at a place take the object, the place and the value, in
# this order; da_set, arr_set, the simd sets and Vec.set and Soa.set (of a
# `make NAME Vec(T)`: NAME.set) had the value before the place, arr_item_ptr
# the index before the list.  They have other names now (od-word), dq_set
# and Queue.set too, whose order stays.  At a call the last two inputs change
# places in the source only where each is an expression of these alone, so
# that neither writes, calls the program's words or takes what the other
# leaves (od-expr):
#   - a number, a character, a const, an enum's value, a global's address or
#     NAME@, a name of a let or with block or a for loop in scope, a field of a
#     let name (`p.x@`, also .ptr, .len and .addr), r@;
#   - @, u8@ and the other fetches, neg not bnot abs cells, arithmetic,
#     comparisons and shifts, da_len da_data da_get arr_get dq_len dq_get
#     strlist_len on such expressions;
#   - a `dup` as the first word of the value: the object itself, written `over`
#     behind the index.
# A name the file, or one it imports, defines as a word is none of them.
# `a 5 i da_set` is `a i 5 da_set_at`; a swap or rot before the call is dropped
# or replaced by the one that fits; everywhere else a `swap` is put in before
# the call.  With --swaps it is put in everywhere: what the other form must do.
#
# The text is walked by the rule bytes' words (bt-walk), so strings with code,
# templates and Markdown's code blocks are read as code.  In a comment and in
# Markdown's text the name alone is renamed, and a span in backticks with more
# in it is read as code.
#
# Not decided: the address of a word whose order changed, a NAME.set whose
# `make` is in none of the files, and a call in such a span or in a string's
# piece of code with inputs that are none of the above.

const OD_WHY_ADDRESS "`&` of a word whose last two inputs have changed places: write it by hand"
const OD_WHY_SPAN "the last two inputs have changed places: write the call by hand"
const OD_WHY_UNKNOWN "its `make` is in none of the files given: a Vec's or Soa's is `set_at` with the index before the value now, a Queue's `set_at`"
const OD_WHY_TWO "containers of two kinds have this name in the files given: write it by hand (Vec, Soa: `set_at`, the index before the value; Queue: `set_at`)"

# A file of those given (several of one name are one).
struct OdFile
    field zero ptr      # its globals, consts and enum values (a smap, see od_zero)
    field words ptr     # the words it defines (a smap)
    field imports ptr   # the names of the files it imports (a string list)
    field library int   # 1: a file of the library
    field seen int      # the file (cur_i, from 1) it was looked at for last
end

# What a name is: a value of od-word.
enum OdWord
    none
    turned      # its last two inputs have changed places
    renamed
    unknown     # a NAME.set nothing is known of
    two         # one made of a Vec in one file and of a Queue in another
    other       # one of another container's
    map         # these three are the rule containers'
    strmap
    set
end

global od_on                     # 1: bt-walk runs for this rule
global od_made:Map(str OdWord)   # NAME of each `make NAME CONTAINER(` of the files
global od_here:Map(str OdWord)   # the same of this file
global od_words:Map(str int)     # the words NAME.set, NAME.get and NAME.has? the files define, and an enum's value set
global od_files:Map(str OdFile)  # by each file's name (without its directory)
global od_zero:Map(str int)      # what this file and the files it imports define that pushes one value
                                 # and does nothing else (a smap): 1 a global, 2 a const or an enum's value
global od_taken:Map(str int)     # the words they define, a library's own only if this file is it (a smap;
                                 # `T.f@` also as `.f@`)
global od_own:Map(str int)       # what this file defines
global od_names                  # the names in scope: address, length each
global od_marks:List(int)        # for each open block: how many cells od_names had, and od_floor
global od_floor                  # where the names a quotation sees start
global od_dup                    # the token `dup` of the expression just read (-1: none)
global od_done:List(int)         # the file's offsets of the names the walk has seen

# The name a word of the library has now, and what has changed.
[*, addr:ptr | len:int] -> [*, new:str | what:OdWord]
word od-new
    let a n in
        a n match
            ["da_set"] => "da_set_at" OdWord.turned
            ["arr_set"] => "arr_set_at" OdWord.turned
            ["arr_item_ptr"] => "arr_addr" OdWord.turned
            ["v2f_set"] => "v2f_set_lane" OdWord.turned
            ["v4f_set"] => "v4f_set_lane" OdWord.turned
            ["v2i_set"] => "v2i_set_lane" OdWord.turned
            ["v4i_set"] => "v4i_set_lane" OdWord.turned
            ["v16b_set"] => "v16b_set_lane" OdWord.turned
            ["dq_set"] => "dq_set_at" OdWord.renamed
            [_] => "" OdWord.none
        end
    end
end

[*, addr:ptr | len:int] -> [* | bool]
word has-blank? let a n in a n ' ' index_of_byte 0 >= a n '\n' index_of_byte 0 >= or end end

[* | what:OdWord] -> [* | what:OdWord]
word od-known let w in w OdWord.other >= if OdWord.none else w end end end

# What NAME.set is.
[*, addr:ptr | len:int] -> [* | what:OdWord]
word od-container
    let a n in
        n 5 < if OdWord.none ret end
        a n ".set" ends_with? not if OdWord.none ret end
        od_here@ a n 4 - smap_find if od-known ret end drop
        od_words@ a n smap_contains? if OdWord.none ret end
        od_made@ a n 4 - smap_find if od-known ret end drop
        # (a type's name; `s.set` is something else)
        a u8@ is? ['A'..'Z'] if OdWord.unknown else OdWord.none end
    end
end

[*, addr:ptr | len:int] -> [* | what:OdWord]
word od-word
    let a n in
        od_own@ a n smap_contains? if OdWord.none ret end
        a n od-new let nw nn what in what OdWord.none != if what ret end end
        a n od-container
    end
end

# The name today, a new string.
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word od-name
    let a n in
        a n od-new drop let nw nn in
            nn if nw nn str_copy else a n "_at" str_cat end
        end
    end
end

# Each `make NAME CONTAINER(` in the text put in the map.
[*, text:ptr, len:int | map:ptr] -> [*]
word od-makes
    0 let t tn m p in
        while p tn < do
            t p + tn p - "make " index_of dup 0 < if drop ret end
            p+!
            p 1 > and-if t p + 1 - u8@ dup is_alnum? swap '_' == or t p + 2 - u8@ '\\' != and end
            5 p+!
            not if
                t p + tn p - ltrim let a n in
                    0 while dup n < and-if a over + u8@ dup is_alnum? swap '_' == or end do 1 + end
                    let k in
                        a k + n k - ltrim let b bn in
                            b bn "Vec(" starts_with? b bn "Soa(" starts_with? or if OdWord.turned
                            elif b bn "Queue(" starts_with? if OdWord.renamed
                            elif b bn "Map(" starts_with? if OdWord.map
                            elif b bn "StrMap(" starts_with? if OdWord.strmap
                            elif b bn "Set(" starts_with? if OdWord.set
                            else OdWord.other end
                            let what in
                                b bn '(' index_of_byte let b2 in b2 0 > and-if b b2 has-blank? not end end k 0 > and if
                                    m a k smap_find not if drop what elif dup what != if drop OdWord.two end
                                    let v in m a k v smap_set drop end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

# What the file being read defines, its names put in the maps: the words, and
# those that take nothing from the stack (globals, consts, an enum's values: 2
# among the words).
[*, words:ptr | zero:ptr] -> [*]
word od-defines
    let words zero in
        ntoks 1 - 0 max for i in
            i tok-code? i 1 + tok-code? and if
                i 1 + tok-text let a n in
                    i "word" tok= i ":asm" tok= or i ":py" tok= or i "extern" tok= or i "macro" tok= or if words a n 1 smap_set drop end
                    i "global" tok= if words a n 2 smap_set drop zero a n 1 smap_set drop end
                    i "const" tok= if words a n 2 smap_set drop zero a n 2 smap_set drop end
                    i "enum" tok= if
                        i 2 + while dup ntoks < and-if dup "end" tok= not end do
                            dup tok-code? if
                                a n "." str_cat 2dup 4 pick tok-text str_cat let da dn va vn in
                                    zero va vn 2 smap_set drop
                                    da dn str_free va vn str_free
                                end
                            end
                            1 +
                        end
                        drop
                    end
                end
            end
        end
    end
end

# f run on each name after the word `what` in the text, comments and strings
# included.
[*, text:ptr, len:int, what:ptr, what_len:int | f:ptr] -> [*]
word od-named-after
    0 let t tn w wn f p in
        while p tn < do
            t p + tn p - w wn index_of dup 0 < if drop ret end
            p+!
            p 0 == if 1 elif t p + 1 - u8@ let b in b is_alnum? b '_' == or b '-' == or not end p 2 >= if t p + 2 - u8@ '\\' == or end
            wn p+!
            t p + u8@ ' ' == and if
                t p + tn p - ltrim let a n in
                    0 while dup n < and-if a over + u8@ dup 33 >= swap '"' != and a 2 pick + u8@ '\\' != and end do 1 + end
                    dup 0 > if a swap f call else drop end
                end
            end
        end
    end
end

# A word of the name is defined.
[*, addr:ptr | len:int] -> [*]
word od-take
    let a n in
        od_taken@ a n 1 smap_set drop
        a n '.' last_index_of_byte let k in
            k 0 > if od_taken@ a k + n k - 1 smap_set drop end
        end
    end
end

# od-take of each word the text defines, in a string or a comment too.
[*, text:ptr | len:int] -> [*]
word od-takes
    let t tn in
        t tn "word" &od-take od-named-after t tn ":asm" &od-take od-named-after
        t tn ":py" &od-take od-named-after t tn "macro" &od-take od-named-after
        t tn "extern" &od-take od-named-after
    end
end

global od_list:List(str)  # the imports od-import adds to

[*, addr:ptr | len:int] -> [*]
word od-import path_base od_list@ -rot str_copy strlist_push od_list! end

# The file of that name (0: none given has it).
[*, addr:ptr | len:int] -> [* | file:OdFile]
word od-file od_files@ -rot smap_find drop end

[*] -> [*]
word order-prepare
    64 smap_new od_made! 64 smap_new od_words! 1024 smap_new od_files!
    in_reals@ strlist_len for k in
        in_reals@ k strlist_get file_read if 2drop continue end
        let t tn in
            t tn od_made@ od-makes
            in_paths@ k strlist_get ".sl" ends_with? if
                in_reals@ k strlist_get path_base let na nn in
                    na nn od-file dup 0 == if
                        drop OdFile.size alloc let new:OdFile in
                            16 smap_new new.zero! 16 smap_new new.words! strlist_new new.imports! 0 new.seen!
                            in_reals@ k strlist_get "/stdlib/" contains? new.library!
                            od_files@ na nn new smap_set drop
                            new
                        end
                    end
                    let f:OdFile in
                        t cur_text! tn cur_text_n! lex
                        f.words@ f.zero@ od-defines
                        f.imports@ od_list! t tn "import" &od-import od-named-after od_list@ f.imports!
                        ntoks 1 - 0 max for i in
                            i 1 + tok-text let a n in
                                a n ".set" ends_with? a n ".get" ends_with? or a n ".has?" ends_with? or if
                                    f.words@ a n smap_contains? if od_words@ a n 1 smap_set drop end
                                end
                                i "enum" tok= if
                                    a n ".set" str_cat let v vn in
                                        f.zero@ v vn smap_contains? if od_words@ v vn 1 smap_set drop end
                                        v vn str_free
                                    end
                                end
                            end
                        end
                    end
                end
            end
            t tn str_free
        end
    end
end

# What the file of that name and those it imports define, put in od_zero and
# od_taken.
[*, addr:ptr | len:int] -> [*]
word od-join
    od-file let f:OdFile in
        f 0 == if ret end
        f.seen@ cur_i @ 1 + == if ret end
        cur_i @ 1 + f.seen!
        f.zero@ as Map(str int) foreach let name:str v in od_zero@ name v smap_set drop end end
        f.library@ not if f.words@ as Map(str int) foreach 1 == if od-take else 2drop end end end
        f.imports@ strlist_len for i in f.imports@ i strlist_get od-join end
    end
end

# od_zero and od_taken of the file being migrated: a name that is a global here
# and a word there is taken.
[*] -> [*]
word od-names
    64 smap_new od_zero! 64 smap_new od_taken!
    cur_path @ cur_path_n @ ".sl" ends_with? if cur_path @ cur_path_n @ path_base od-join end
    strlist_new od_list! cur-text "import" &od-import od-named-after
    od_list@ strlist_len for i in od_list@ i strlist_get od-join end
    od_list@ strlist_free
    cur-text od-takes
end

# ---- The names in scope (called by the walk)

# A block opens.
[*] -> [*]
word od-open od_marks@ od_names @ da_len da_push od_floor @ da_push od_marks! end

# The innermost block ends.
[*] -> [*]
word od-close
    od_marks@ da_len 0 == if ret end
    od_marks@ da_pop od_floor! da_pop swap drop
    od_names @ swap da_truncate drop
end

# A name of the block that has just opened.
[*, addr:ptr | len:int] -> [*]
word od-scope let a n in od_names @ a da_push n da_push od_names! end end

[*, addr:ptr | len:int] -> [* | bool]
word od-scoped?
    let a n in
        od_names @ da_len while dup od_floor @ > do
            2 - od_names @ over da_get od_names @ 2 pick 1 + da_get a n streq if drop 1 ret end
        end
        drop 0
    end
end

# ---- What stands before a call

[* | i:int] -> [* | bool]
word od-number?
    let i in
        i tok-kind Kind.char == if 1 ret end
        i tok-text let a n in
            a u8@ '-' == n 1 > and if a 1 + u8@ else a u8@ end is_digit?
        end
    end
end

# Whether token i takes nothing from the stack and pushes one value, without
# an effect.
[* | i:int] -> [* | bool]
word od-leaf?
    let i in
        i od-number? if 1 ret end
        i tok-text let a n in
            a n od-scoped? if 1 ret end
            od_taken@ a n smap_contains? if 0 ret end
            od_zero@ a n smap_contains? i "r@" tok= or if 1 ret end
            a n '.' index_of_byte let k in
                # (a field of a local's struct, a text's address or length; the words
                # of its type may do anything)
                k 0 > if
                    a k od-scoped? not if 0 ret end
                    a k + n k - let f fn in
                        f fn is? [".ptr" | ".len" | ".addr"] a n + 1 - u8@ '@' == or not if 0 ret end
                        od_taken@ f fn '.' last_index_of_byte let l in f l + fn l - end smap_contains? not ret
                    end
                end
            end
            n 1 > if a n + 1 - u8@ '@' == if od_zero@ a n 1 - smap_find drop 1 == ret end end
            0
        end
    end
end

# How many values the word takes that gives one and has no effect (0: it is
# none known).
[*, addr:ptr | len:int] -> [* | n:int]
word od-inputs
    let a n in
        od_taken@ a n smap_contains? if 0 ret end
        " @ u8@ c@ u16@ u32@ i8@ i16@ i32@ neg not bnot abs cells da_len da_data dq_len strlist_len " a n od-listed? if 1 ret end
        " + - * / % band bor bxor shl shr sar min max == != < > <= >= u< u> and or da_get arr_get dq_get " a n od-listed? if 2 ret end
        0
    end
end

[*, words:ptr, words_len:int, addr:ptr | len:int] -> [* | bool]
word od-listed?
    " " str_cat let ws wn a n in
        " " a n str_cat let k kn in
            ws wn k kn contains?
            k kn str_free a n str_free
        end
    end
end

# Whether tokens i and j (after it) have only white space between them, and
# are in the same code.
[*, i:int | j:int] -> [* | bool]
word od-near?
    let i j in
        i 0 < j ntoks >= or if 0 ret end
        i tok-kind dup Kind.char == if drop Kind.plain end j tok-kind dup Kind.char == if drop Kind.plain end != if 0 ret end
        cur_text @ i tok-off + i tok-len + j tok-off i tok-off - i tok-len - '#' index_of_byte 0 <
    end
end

# The first token of the expression that ends at token i and gives one value,
# without an effect (-1: what stands there is not known to be one).  A `dup`
# counts as a value: od_dup is its token then.
[* | i:int] -> [* | start:any]
word od-expr
    let i in
        i 0 < if -1 ret end
        i tok-kind is? [Kind.char | Kind.plain | Kind.quoted] not if -1 ret end
        i "dup" tok= if od_dup @ 0 >= if -1 ret end i od_dup! i ret end
        i od-leaf? if i ret end
        i tok-text od-inputs let n in
            n 0 == if -1 ret end
            i 1 - i od-near? not if -1 ret end
            i 1 - od-expr let s in
                n 1 == s 0 < or if s ret end
                s 1 - s od-near? not if -1 ret end
                s 1 - od-expr
            end
        end
    end
end

# The same, of a value that may start with a `dup`.
[* | i:int] -> [* | start:any]
word od-value
    -1 od_dup!
    od-expr let s in
        od_dup @ 0 >= od_dup @ s != and if -1 else s end
    end
end

# The same, with no `dup`.
[* | i:int] -> [* | start:any]
word od-place -1 od_dup! od-expr od_dup @ 0 >= if drop -1 end end

# ---- A call written anew

# Where token i is in the file.
[* | i:int] -> [* | offset:any]
word od-at tok-off bt_base @ + end

# The text of the tokens i .. j-1 with the edits made in it before, which are
# taken back; a new string.
[*, i:int | j:int] -> [*, addr:ptr | len:int]
word od-text
    let i j in
        i od-at j 1 - od-at j 1 - tok-len + let from to in
            64 strbuf_new from let sb at in
                0 while dup nedits < do
                    let e in
                        e 0 edit-at from >= e 0 edit-at to < and if
                            sb bt_file @ at + e 0 edit-at at - strbuf_append e 2 edit-at e 3 edit-at strbuf_append sb!
                            e 0 edit-at e 1 edit-at + at!
                            e 2 edit-at e 3 edit-at str_free e 5 edit-at e 6 edit-at str_free
                            7 for cur_edits @ e 7 * da_remove drop drop end
                            e
                        else e 1 + end
                    end
                end
                drop
                sb bt_file @ at + to at - strbuf_append strbuf_detach
            end
        end
    end
end

# The tokens i .. j-1 and the white space after them taken out.
[*, i:int | j:int] -> [*]
word od-cut
    let i j in i od-at j od-at i od-at - "" "the last two inputs change places" edit end
end

# The text and a space put in before token i.
[*, i:int, text:ptr | text_len:int] -> [*]
word od-put
    let i t tn in t tn " " str_cat let s sn in i od-at 0 s sn "the last two inputs change places" edit s sn str_free end end
end

# The name at the offset of the file written as it is today.
[*, offset:int, addr:ptr | len:int] -> [*]
word od-named
    let o a n in
        a n od-name let nw nn in
            64 strbuf_new a n strbuf_append " -> " strbuf_append nw nn strbuf_append strbuf_detach let w wn in
                o n nw nn w wn edit w wn str_free
            end
            nw nn str_free
        end
    end
end

# The call at token i of a word whose last two inputs have changed places: what
# stands before it changed so that they come as they must.
[* | i:int] -> [*]
word od-turn
    let i in
        o_swaps @ i 1 - i od-near? not or if i "swap" od-put ret end
        # X swap CALL: as it is without the swap
        i 1 - "swap" tok= if i 1 - i od-cut ret end
        # V rot CALL, with a value V: swap V CALL
        i 1 - "rot" tok= i 2 - i 1 - od-near? and if
            i 2 - od-place let s in s 0 >= if s "swap" od-put i 1 - i od-cut ret end end
        end
        i 1 - od-place let p in
            p 0 < if i "swap" od-put ret end
            p 1 - p od-near? if
                # swap P CALL: P rot CALL
                p 1 - "swap" tok= if p 1 - p od-cut i "rot" od-put ret end
                p 1 - od-value let v in
                    v 0 >= if
                        od_dup @ v == let first in
                            p i od-text let t tn in
                                v t tn od-put t tn str_free
                            end
                            first if v od-at 3 "over" "the last two inputs change places" edit end
                        end
                        p i od-cut ret
                    end
                end
            end
            i "swap" od-put
        end
    end
end

# Whether the code being read is a definition's or a template's (a string of
# text may be none).
[*] -> [* | bool]
word od-in-word?
    bt_blocks @ da_len 3 / for k in
        bt_blocks @ k 3 * da_get is? [BtBlock.definition | BtBlock.template] if 1 ret end
    end
    0
end

# Whether what stands before token i shows a call.
[* | i:int] -> [* | bool]
word od-clear?
    let i in
        i 1 - i od-near? not if 0 ret end
        i 1 - "swap" tok= i 1 - "rot" tok= or if 1 ret end
        i 1 - od-place 0 >=
    end
end

# Token i, code: 1 when it is a word of the rule's (or its address).
[* | i:int] -> [* | bool]
word od-token
    let i in
        i tok-text let a n in
            n 1 > and-if a u8@ '&' == end let amp in
                a amp + n amp - od-word let what in
                    what OdWord.none == if 0 ret end
                    i od-at amp + let o in
                        od_done@ o da_push od_done!
                        what OdWord.unknown == if o OD_WHY_UNKNOWN undecided 1 ret end
                        what OdWord.two == if o OD_WHY_TWO undecided 1 ret end
                        what OdWord.turned == amp and if o OD_WHY_ADDRESS undecided 1 ret end
                        what OdWord.turned == bt_part @ and od-in-word? not and if
                            i 1 - i od-near? and-if i od-clear? not end if o OD_WHY_SPAN undecided 1 ret end
                        end
                        what OdWord.turned == bt_part @ not i od-clear? or od-in-word? or and if i od-turn end
                        o a amp + n amp - od-named
                    end
                    1
                end
            end
        end
    end
end

# ---- Text

# A byte of a name such as these.
[* | byte:int] -> [* | bool]
word od-letter? let b in b is_alnum? b '_' == or b '.' == or end end

# The text in backticks around p on its line, when more than one word is in it
# (else 0 0).
[*, from:any, to:any | p:any] -> [*, start:any | end:any]
word od-span
    let from to p in
        p while dup from > and-if bt_file @ over + 1 - u8@ dup '`' != swap 10 != and end do 1 - end
        p while dup to < and-if bt_file @ over + u8@ dup '`' != swap 10 != and end do 1 + end
        let s e in
            s from > e to < and and-if bt_file @ s + 1 - u8@ '`' == bt_file @ e + u8@ '`' == and end
            if bt_file @ s + e s - ' ' index_of_byte 0 >= if s e ret end end
            0 0
        end
    end
end

[* | offset:any] -> [* | bool]
word od-seen?
    let o in
        od_done@ da_len while dup 0 > do
            1 - od_done@ over da_get o == if drop 1 ret end
        end
        drop 0
    end
end

# The names that stand alone in a part of the file that is no code of the
# file's.
[*, from:int | to:int] -> [*]
word od-prose
    let from to in
        from while dup to < do
            let p in
                bt_file @ p + u8@ od-letter? not if p 1 + continue end
                p while dup to < and-if bt_file @ over + u8@ od-letter? end do 1 + end
                let q in
                    # (a sentence's end)
                    bt_file @ q + 1 - u8@ '.' == if q 1 - else q end p - bt_file @ p + swap
                    let a n in
                        q to < and-if a n + u8@ let b in b is? ['!' | '@' | '?' | '-' | '('] end end
                        p from > and-if a 1 - u8@ let b in b is? ['-' | '$'] end end or not
                        n 4 > and if
                            a n od-word let what in
                                what is? [OdWord.none | OdWord.unknown] p od-seen? or not if
                                    from to p od-span let s e in
                                        e bt_part @ not and if
                                            bt_file @ s + e s - s 1 bt-inner
                                        end
                                    end
                                    p od-seen? not if
                                        what OdWord.two == if p OD_WHY_TWO undecided else p a n od-named end
                                    end
                                end
                            end
                        end
                    end
                    q
                end
            end
        end
        drop
    end
end

# Whether one of the rule's names can be in the text.
[*, text:ptr | len:int] -> [* | bool]
word od-has-one? let t n in t n "_set" contains? t n ".set" contains? or t n "arr_item_ptr" contains? or end end

# The rule order on the file being migrated.
[*] -> [*]
word order-file
    16 smap_new od_here! 64 smap_new od_own! 64 da_new od_names! 64 da_new od_marks! 64 da_new od_done! 0 od_floor!
    cur-text od_here@ od-makes
    cur_path @ cur_path_n @ ".sl" ends_with? if
        16 smap_new let zero in od_own@ zero od-defines zero smap_free end
    end
    cur-text od-has-one? if od-names else 1 smap_new od_zero! 1 smap_new od_taken! end
    1 od_on! bt-file 0 od_on!
    od_zero@ smap_free od_taken@ smap_free od_here@ smap_free od_own@ smap_free od_names @ da_free od_marks@ da_free od_done@ da_free
end
