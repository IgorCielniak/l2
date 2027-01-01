# tools/migrate/rule_containers - the rule containers: what stays on the stack (a part of
# tools/migrate/main.sl).

#
# A word that only asks a container takes it now, one that changes it keeps
# it.  The words whose effect changed have new names:
#   - asking, which kept the container: hm_get sm_get smap_get as hm_find
#     sm_find smap_find; hm_has? sm_has? smap_has? iset_has? sset_has? as
#     hm_contains? and so on; sset_find as sset_slot, intern_find as intern_id;
#     a Map's and a StrMap's NAME.get as NAME.find, their and a Set's NAME.has?
#     as NAME.contains?;
#   - changing, which took it: bitset_set _clear _flip as bitset_add _remove
#     _toggle, ring_push ring_clear as ring_add ring_reset, strs_clear _remove
#     _take as strs_reset strs_remove_at strs_take_at.
# strlist_has? and bitset_has? took it before; they are strlist_contains? and
# bitset_contains? now.
#
# After a call that asks, the code that follows is read with the container
# under the results (cn-walk: the words' effects are the compiler's) to the
# place that drops it.  The shuffles there are written for the stack without
# it: `m k smap_get rot drop if` is `m k smap_find if`, `m k smap_has? nip` is
# `m k smap_contains?`; so in each way an if goes.  Where the container is used
# later, or it cannot be told, it is kept before the call: `m dup k smap_find`.
#
# A call that changes gets a drop after it: `b i bitset_set` is
# `b i bitset_add drop`; `b dup i bitset_set` is `b i bitset_add`, and before
# another use of the same local, `b i bitset_set b j bitset_set`, it stays.
#
# Strings and Markdown are read as the rules with and upto do; a name alone in
# a comment or a text is renamed.
#
# Not decided: the address of a word whose effect changed, a NAME.get whose
# `make` is in none of the files, a call in a text with inputs not seen there.

# What a name is.
enum CnWord
    none
    asks        # took nothing off: the container is under its results
    changes     # left no container
    renamed     # the same effect
    unknown     # a NAME.get nothing is known of
    two         # one made of a Map in one file and of a Vec in another
end

# How a walk ends.
enum CnEnd
    used        # the container is used, or it cannot be told
    on          # at an else, elif, do or end, the container still there
    gone        # it was dropped
end

global cn_cuts      # what the walk writes anew: first token, the one after, text, its length
global cn_path      # the shuffles found: indexes in cn-shuffle-name

const CN_WHY_ADDRESS "`&` of a word that takes or keeps its container now: write it by hand"
const CN_WHY_UNKNOWN "its `make` is in none of the files given: a Map's or StrMap's `get` is `find` now, `has?` is `contains?`, and both take the container"
const CN_WHY_TWO "containers of two kinds have this name in the files given: write it by hand (Map, StrMap: `find`, `contains?`, which take the container)"
const CN_WHY_SPAN "the word takes or keeps its container now: write the call by hand"

# A word of the library: how many cells it takes, how many it leaves above the
# container, and its name today.
[*, addr:ptr | len:int] -> [*, inputs:int, above:int, new:str | what:CnWord]
word cn-library
    let a n in
        a n match
            ["hm_get"] => 2 2 "hm_find" CnWord.asks
            ["hm_has?"] => 2 1 "hm_contains?" CnWord.asks
            ["sm_get"] => 2 2 "sm_find" CnWord.asks
            ["sm_has?"] => 2 1 "sm_contains?" CnWord.asks
            ["smap_get"] => 3 2 "smap_find" CnWord.asks
            ["smap_has?"] => 3 1 "smap_contains?" CnWord.asks
            ["iset_has?"] => 2 1 "iset_contains?" CnWord.asks
            ["sset_has?"] => 3 1 "sset_contains?" CnWord.asks
            ["sset_find"] => 3 1 "sset_slot" CnWord.asks
            ["intern_find"] => 3 1 "intern_id" CnWord.asks
            ["bitset_set"] => 2 0 "bitset_add" CnWord.changes
            ["bitset_clear"] => 2 0 "bitset_remove" CnWord.changes
            ["bitset_flip"] => 2 0 "bitset_toggle" CnWord.changes
            ["ring_push"] => 2 0 "ring_add" CnWord.changes
            ["ring_clear"] => 1 0 "ring_reset" CnWord.changes
            ["strs_clear"] => 1 0 "strs_reset" CnWord.changes
            ["strs_remove"] => 2 0 "strs_remove_at" CnWord.changes
            ["strs_take"] => 2 2 "strs_take_at" CnWord.changes
            ["strlist_has?"] => 3 1 "strlist_contains?" CnWord.renamed
            ["bitset_has?"] => 2 1 "bitset_contains?" CnWord.renamed
            [_] => 0 0 "" CnWord.none
        end
    end
end

# What the container NAME is made of.
[*, addr:ptr | len:int] -> [* | what:OdWord]
word cn-made
    let a n in
        od_here @ a n smap_find if ret end drop
        od_made @ a n smap_find if ret end drop
        OdWord.none
    end
end

# NAME.get (get: 1) or NAME.has?, its dot at that place.
[*, addr:ptr, len:int, dot:int | get:int] -> [*, inputs:int, above:int | what:CnWord]
word cn-template
    let a n k get in
        # (NAME.get: what a text says for each of them)
        od_words @ a n smap_contains? a k "NAME" streq or if 0 0 CnWord.none ret end
        a n wt-effect let e in
            a k cn-made match
                [OdWord.map] => 2
                [OdWord.strmap] => 3
                [OdWord.set] => get if 0 0 CnWord.none ret end 2
                [OdWord.two] => 0 0 CnWord.two ret
                [OdWord.none] =>
                    # (a type's name, and a word that keeps something under what it gives)
                    a u8@ 'A' - 26 u< e 0 > and and-if e 255 band get 1 + 1 + == e 8 shr is? [2 | 3] and end
                    if 0 0 CnWord.unknown else 0 0 CnWord.none end ret
                [_] => 0 0 CnWord.none ret
            end
            get if 2 else 1 end CnWord.asks
        end
    end
end

[*, addr:ptr | len:int] -> [*, inputs:int, above:int | what:CnWord]
word cn-word
    let a n in
        n 5 < if 0 0 CnWord.none ret end
        od_own @ a n smap_contains? od_taken @ a n smap_contains? or if 0 0 CnWord.none ret end
        a n cn-library let in_ up nw nn what in
            what CnWord.none != if in_ up what ret end
        end
        a n ".get" ends_with? if a n n 4 - 1 cn-template ret end
        a n ".has?" ends_with? if a n n 5 - 0 cn-template ret end
        0 0 CnWord.none
    end
end

# The name today, a new string.
[*, addr:ptr | len:int] -> [* | new:str]
word cn-name
    let a n in
        a n cn-library drop let in_ up nw nn in
            nn if nw nn str_copy ret end
        end
        a n ".get" ends_with? if a n 3 - "find" str_cat else a n 4 - "contains?" str_cat end
    end
end

# ---- Shuffles
#
# A stack of a few values is a number, four bits each, the top one lowest; 15 is
# the container.

[* | k:int] -> [*, addr:ptr | len:int]
word cn-shuffle-name
    match
        [0] => "drop"
        [1] => "nip"
        [2] => "swap"
        [3] => "dup"
        [4] => "over"
        [5] => "rot"
        [6] => "-rot"
        [7] => "2drop"
        [8] => "2dup"
        [9] => "tuck"
        [_] => ""
    end
end

# What shuffle k takes, and leaves: 0 the top value, 1 the one under it, 2.
[* | k:int] -> [*, inputs:int, out:ptr | out_len:int]
word cn-shuffle-of
    match
        [0] => 1 ""
        [1] => 2 "0"
        [2] => 2 "01"
        [3] => 1 "00"
        [4] => 2 "101"
        [5] => 3 "102"
        [6] => 3 "021"
        [7] => 2 ""
        [8] => 2 "1010"
        [_] => 2 "010"
    end
end

# The shuffle token i is (-1: none).
[* | i:int] -> [* | k:int]
word cn-shuffled?
    let i in
        i tok-code? if wt_of @ i cell@ else 1 end if -1 ret end
        10 for k in i k cn-shuffle-name tok= if k ret end end
        -1
    end
end

# After shuffle k (-1: it takes what is under the container).
[*, stack:int | k:int] -> [* | stack:int]
word cn-shuffle
    let p k in
        k cn-shuffle-of let n o on in
            p n 1 - 4 * shr 0 == if -1 ret end
            p n 4 * shr
            on for m in 4 shl p o m + u8@ '0' - 4 * shr 15 band bor end
        end
    end
end

# Whether depth shuffles make to of from; cn_path has them from k on.
[*, from:int, to:int, depth:int | k:int] -> [* | bool]
word cn-search
    let from to depth k in
        depth 0 == if from to == ret end
        10 for w in
            from w cn-shuffle let p in
                p 0 >= if
                    cn_path @ k w cell!
                    p to depth 1 - k 1 + cn-search if 1 ret end
                end
            end
        end
        0
    end
end

# The fewest shuffles that make to of from (a new strbuf; not ok: more than 3).
[*, from:int | to:int] -> [*, text:ptr|0 | ok:bool]
word cn-shuffles
    let from to in
        4 for depth in
            from to depth 0 cn-search if
                32 strbuf_new
                depth for m in
                    m if " " strbuf_append end
                    cn_path @ m cell@ cn-shuffle-name strbuf_append
                end
                1 ret
            end
        end
        0 0
    end
end

# Where the container is (-1: gone), and how often.
[* | stack:int] -> [*, depth:any | count:int]
word cn-has
    -1 0 0 let p at n k in
        while p do
            p 15 band 15 == if k at! 1 n+! end
            p 4 shr p! 1 k+!
        end
        at n
    end
end

# The shuffles from token i on, with up values above the container, written for
# the stack without it (up' -1: they drop it; next -1: it is used).
[*, i:int | up:int] -> [*, next:int | up:any]
word cn-run
    let start up in
        up 6 > if -1 0 ret end
        15 0 up for k in k 1 + swap 4 shl over bor -rot swap 4 shl bor swap end
        start let p base i in
            while p cn-has nip if i cn-shuffled? else -1 end dup 0 >= do
                p swap cn-shuffle p!
                p 0 < if -1 0 ret end
                p cn-has nip 1 > if -1 0 ret end
                i start > if i 1 - tok-off i 1 - tok-len + i tok-off wt-blank? not if -1 0 ret end end
                1 i+!
            end
            drop
            i start == if -1 0 ret end
            p cn-has drop let at in
                # (it must be the lowest)
                at 0 >= if
                    p at 1 + 4 * shr if -1 0 ret end
                    p 1 at 4 * shl 1 - band p!
                end
                base p cn-shuffles let sb ok in
                    ok not if -1 0 ret end
                    sb strbuf_detach let t tn in
                        cn_cuts @ start da_push i da_push t da_push tn da_push cn_cuts!
                    end
                end
                i at
            end
        end
    end
end

# ---- The walk

# The block token i opens (0: none, or one with no end).
[* | i:int] -> [* | block:WtBlock|0]
word cn-block-at
    let i in
        wt_blocks @ da_len for k in
            wt_blocks @ k da_get let b:WtBlock in b.at@ i == if b.last@ i > if b else 0 end ret end end
        end
        0
    end
end

# The else, elif or end that ends the way of an if starting at token i.
[*, i:int | last:int] -> [* | j:int]
word cn-arm-end
    let i last in
        while i last < do
            i "else" tok= i "elif" tok= or if i ret end
            i cn-block-at dup if WtBlock.last@ i! else drop end
            1 i+!
        end
        last
    end
end

# Whether the code before token i ends the word, the loop's turn or the program.
[* | i:int] -> [* | bool]
word cn-leaves?
    1 - tok-text let a n in " ret continue break exit " a n wt-listed? end
end

# The if at token i, its condition taken.
[*, i:int | up:int] -> [*, end:CnEnd, next:int | up:any]
word cn-if
    let at up in
        at cn-block-at let b:WtBlock in
            b 0 == if CnEnd.used 0 0 ret end
            at 1 + -1 0 0 let i left falls other in
                begin
                    i up cn-walk let st t u in
                        st CnEnd.used == if CnEnd.used 0 0 ret end
                        i b.last@ cn-arm-end i!
                        st CnEnd.gone == if
                            i cn-leaves? not if 1 falls! end
                        else
                            t i != left 0 >= left u != and or if CnEnd.used 0 0 ret end
                            u left!
                        end
                    end
                    i b.last@ == if break end
                    i "else" tok= if 1 other! 1 i+!
                    else
                        i 1 + up cn-walk let st t u in
                            st CnEnd.on != if CnEnd.used 0 0 ret end
                            t "if" tok= u up 1 + == and not if CnEnd.used 0 0 ret end
                            t 1 + i!
                        end
                    end
                again
                other not if
                    # (no else: the way past it)
                    left 0 >= left up != and if CnEnd.used 0 0 ret end
                    up left!
                end
                left 0 < if CnEnd.gone b.last@ 1 + 0 ret end
                falls if CnEnd.used 0 0 ret end
                CnEnd.on b.last@ 1 + left
            end
        end
    end
end

# How many values the names of a let or with block take.
[* | block:WtBlock] -> [* | n:int]
word cn-cells
    let b:WtBlock in
        0 b.count@ for k in wt_names @ b.first@ k + da_get WtName.sort@ WtSort.pair == if 2 else 1 end + end
    end
end

# Whether the code from there to the block's end leaves up' values, the
# container under them.
[*, block:WtBlock, from:int, up:int | up:any] -> [* | ok:bool]
word cn-inner
    let b:WtBlock from up now in
        cn_cuts @ da_len let had in
            from up cn-walk let st t u in
                # (in a loop it is dropped once a turn)
                st CnEnd.on == t b.last@ == and u now == and cn_cuts @ da_len had == and
            end
        end
    end
end

# Whether the let block has more than one name and does not use its first, one
# value.
[* | block:WtBlock] -> [* | bool]
word cn-unused?
    let b:WtBlock in
        b.kind@ WtKind.value == b.count@ 1 > and not if 0 ret end
        wt_names @ b.first@ da_get let nm:WtName in
            nm.sort@ WtSort.value != if 0 ret end
            b.last@ b.body@ - for k in
                b.body@ k + let i in
                    wt_of @ i cell@ nm == wt_dot @ i cell@ nm == or wt_puts @ i cell@ nm == or if 0 ret end
                    # (a quotation in it may have a copy)
                    i tok-kind Kind.tick == if 0 ret end
                end
            end
        end
        1
    end
end

# The code from token i on, with up values above the container, to where it is
# dropped or the end of the block it is in.
[*, i:int | up:int] -> [*, end:any, next:any | up:any]
word cn-walk
    let i up in
        while i wt_n @ < do
            i cn-shuffled? let k in
                k 0 >= if
                    k cn-shuffle-of 2drop up > if
                        i up cn-run up! i!
                        i 0 < if CnEnd.used 0 0 ret end
                        up 0 < if CnEnd.gone i 0 ret end
                        continue
                    end
                end
            end
            i tok-code? wt_of @ i cell@ not and if
                i "end" tok= i "else" tok= or i "elif" tok= or i "do" tok= or if CnEnd.on i up ret end
                i "exit" tok= if CnEnd.gone i 1 + 0 ret end
                i "?ret" tok= if CnEnd.used 0 0 ret end
                i cn-block-at let b:WtBlock in
                    i "if" tok= if
                        # (an elif's)
                        b 0 == if CnEnd.on i up ret end
                        up 1 < if CnEnd.used 0 0 ret end
                        i up 1 - cn-if let st t u in
                            st CnEnd.on != if st t u ret end
                            t i! u up!
                        end
                        continue
                    end
                    b if
                        b.kind@ is? [WtKind.value | WtKind.cell] if
                            up b cn-cells - let u in
                                u -1 == and-if b cn-unused? end if
                                    cn_cuts @ b.at@ 1 + da_push b.at@ 2 + da_push 0 da_push 0 da_push cn_cuts!
                                    CnEnd.gone i 0 ret
                                end
                                u 0 < if CnEnd.used 0 0 ret end
                                b.body@ u cn-walk let st t now in
                                    st CnEnd.on != if st t now ret end
                                    t b.last@ != if CnEnd.used 0 0 ret end
                                    now up!
                                end
                            end
                            b.last@ 1 + i!
                            continue
                        end
                        i "for" tok= if
                            up 1 < if CnEnd.used 0 0 ret end
                            b b.body@ up 1 - dup cn-inner not if CnEnd.used 0 0 ret end
                            -1 up+! b.last@ 1 + i!
                            continue
                        end
                        i "and-if" tok= i "or-if" tok= or if
                            up 1 < if CnEnd.used 0 0 ret end
                            b b.body@ up 1 - up cn-inner not if CnEnd.used 0 0 ret end
                            b.last@ 1 + i!
                            continue
                        end
                        i "while" tok= if
                            cn_cuts @ da_len let had in
                                b.body@ up cn-walk let st t u in
                                    st CnEnd.on == u up 1 + == and cn_cuts @ da_len had == and not if CnEnd.used 0 0 ret end
                                    t "do" tok= not if CnEnd.used 0 0 ret end
                                    b t 1 + up up cn-inner not if CnEnd.used 0 0 ret end
                                end
                            end
                            b.last@ 1 + i!
                            continue
                        end
                    end
                end
            end
            i up wt-step up! i!
            i 0 < if CnEnd.used 0 0 ret end
        end
        CnEnd.used 0 0
    end
end

# ---- A call written anew

# The token the code starts at that makes the n values before token i (-1: it
# is not told).
[*, i:int | n:int] -> [* | s:int]
word cn-args
    let i n in
        n 0 == if i ret end
        i 1 - while dup 0 >= and-if dup i 80 - > end do
            let s in
                s 0 let j d in
                    while j 0 >= j i < and do j d wt-step d! j! end
                    j i == d n == and if s ret end
                end
                s 1 -
            end
        end
        drop -1
    end
end

# Whether an edit made is in these bytes of the file (from == to: one takes the
# place in).
[*, from:any | to:any] -> [* | bool]
word cn-edited?
    let from to in
        nedits for e in
            e 0 edit-at dup e 1 edit-at + let a b in
                from to == if a from <= from b < and a b != and else a to < b from > and a b == a from >= and a to < and or end if 1 ret end
            end
        end
        0
    end
end

# What the walk wrote after the first n freed.
[* | n:int] -> [*]
word cn-forget-cuts
    let n in
        n 4 / while dup cn_cuts @ da_len 4 / < do cn_cuts @ over 4 * 2 + da_get cn_cuts @ 2 pick 4 * 3 + da_get str_free 1 + end drop
        cn_cuts @ n da_truncate cn_cuts!
    end
end

# What the walk wrote that starts at token i (-1: nothing).
[* | i:int] -> [* | k:int]
word cn-pending
    let i in cn_cuts @ da_len 4 / for k in cn_cuts @ k 4 * da_get i == if k ret end end -1 end
end

# The tokens from..to-1, which only dropped the container, taken out, and the
# if they leave empty written shorter: `if else X end` is `not if X end`,
# `if X else end` is `if X end`.  next is the token after the call; value: the
# call left a value (0 when there is none) and a flag, so that `if else drop 0
# end` is `drop`.
[*, from:any, to:int, next:int | value:bool] -> [*]
word cn-dropped
    let from to next value in
        from 0 > to wt_n @ < and and-if from 1 - "if" tok= to "else" tok= and end if
            from 1 - cn-block-at let b:WtBlock in
                b and-if from 2 - "not" tok= not end if
                    value from 1 - next == and to 1 + cn-pending 0 >= and if
                        b.last@ 1 - "0" tok= b.last@ 1 - to 1 + cn-pending 4 * 1 + cn_cuts @ swap da_get == and
                        if
                            cur_text @ next tok-off + b.last@ tok-off next tok-off - '#' index_of_byte 0 < if
                                next wt-at b.last@ wt-after over - "drop" "the value is 0 when there is none" edit ret
                            end
                        end
                    end
                    from 1 - "not if" "an if with nothing before its else" wt-replace
                    from to 1 + "an if with nothing before its else" wt-cut ret
                end
            end
        end
        from 0 > to wt_n @ < and and-if from 1 - "else" tok= to "end" tok= and end if -1 from+! end
        from to "the container's drop goes" wt-cut
    end
end

# The call at token i of a word that takes its container now.
[*, i:int, inputs:int, above:int, new:ptr, new_len:int, what:ptr | what_len:int] -> [*]
word cn-ask
    let i in_ up nw nn wh whn in
        i 1 + up cn-walk 2drop CnEnd.gone == let ok in
            cn_cuts @ da_len 4 / for k in
                cn_cuts @ k 4 * da_get wt-at cn_cuts @ k 4 * 1 + da_get 1 - wt-after cn-edited? if 0 ok! end
            end
            ok if
                i nw nn wh whn wt-replace
                cn_cuts @ da_len 4 / for k in
                    cn_cuts @ k 4 * da_get cn_cuts @ k 4 * 1 + da_get cn_cuts @ k 4 * 2 + da_get cn_cuts @ k 4 * 3 + da_get
                    let from to t tn in
                        tn from wt-at to 1 - wt-after cn-edited? not and if
                            from wt-at to 1 - wt-after over - t tn "the shuffles without the container" edit
                        # (the drop of the flag went with its if)
                        elif from wt-at to 1 - wt-after cn-edited? not if from to i 1 + up 2 == cn-dropped end
                    end
                end
            else
                i in_ 1 - cn-args i in_ nw nn wh whn cn-keep
            end
        end
    end
end

# Whether tokens i and j are on one line.
[*, i:int | j:int] -> [* | bool]
word cn-line? let i j in cur_text @ i tok-off + j tok-off i tok-off - 10 index_of_byte 0 < end end

# The same, the container kept: a dup before the arguments, which start at
# token s.
[*, s:int, i:int, inputs:int, new:ptr, new_len:int, what:ptr | what_len:int] -> [*]
word cn-keep
    let s i in_ nw nn wh whn in
        s 0 > if
            s 1 - tok-text let a n in " in do if else then => " a n wt-listed? end
            s 1 - wt-after dup cn-edited? or s 1 - s cn-line? not or not if
                s 1 - wt-after 0 " dup" "the container is kept" edit i nw nn wh whn wt-replace ret
            end
        end
        s 0 >= if
            s i < and-if s wt-at dup cn-edited? not end if s wt-at 0 "dup " "the container is kept" edit i nw nn wh whn wt-replace ret end
        end
        in_ 2 == if "over swap " else "2 pick -rot " end nw nn str_cat let t tn in
            i t tn wh whn wt-replace t tn str_free
        end
    end
end

# Whether tokens i and j are the same let name.
[*, i:int | j:int] -> [* | bool]
word cn-same-local?
    let i j in
        i 0 < j wt_n @ >= or if 0 ret end
        wt_of @ i cell@ let nm:WtName in
            nm 0 == if 0 ret end
            nm wt_of @ j cell@ == nm.sort@ WtSort.value == and
        end
    end
end

# The call at token i of a word that keeps its container now.
[*, i:int, inputs:int, above:int, new:ptr, new_len:int, what:ptr | what_len:int] -> [*]
word cn-change
    let i in_ up nw nn wh whn in
        i in_ 1 - cn-args let s in
            s 0 > if
                s 1 - "dup" tok= if
                    s 1 - wt-at s 1 - wt-after cn-edited? not if
                        s 1 - s "the container stays by itself" wt-cut
                        i nw nn wh whn wt-replace ret
                    end
                end
                up 0 == s 1 - i 1 + cn-same-local? and if
                    cur_text @ i tok-off + i tok-len + i 1 + tok-off i tok-off - i tok-len - let g gn in
                        g gn trim nip 0 == g gn 10 index_of_byte 0 < and if
                            i nw nn wh whn wt-replace
                            i 1 + i 2 + "the container stays by itself" wt-cut ret
                        end
                    end
                end
            end
        end
        nw nn up if " rot drop" else " drop" end str_cat let t tn in
            i t tn wh whn wt-replace t tn str_free
        end
    end
end

# Token i of the text read.
[* | i:int] -> [*]
word cn-token
    let i in
        i tok-code? not if ret end
        wt_of @ i cell@ if ret end
        i 0 > if i 1 - tok-text let a n in " word :asm :py extern global const import macro inline struct jump " a n wt-listed? if ret end end end
        i tok-text let a n in
            n 1 > and-if a u8@ '&' == end let amp in
                amp a+! n amp - n!
                a n cn-word let in_ up what in
                    what match
                        [CnWord.none] => ret
                        [CnWord.unknown] => i wt-at CN_WHY_UNKNOWN undecided ret
                        [CnWord.two] => i wt-at CN_WHY_TWO undecided ret
                        [_] =>
                    end
                    amp what CnWord.renamed != and if i wt-at CN_WHY_ADDRESS undecided ret end
                    a n cn-name let nw nn in
                        a n " -> " str_cat 2dup nw nn str_cat 2swap str_free let wh whn in
                            what CnWord.renamed == wt_part @ wt_whole @ not and i 0 == and or if
                                i wt-at amp + n nw nn wh whn edit
                            elif wt_part @ wt_whole @ not and i in_ 1 - cn-args 0 < and if
                                i wt-at CN_WHY_SPAN undecided
                            elif what CnWord.asks == if i in_ up nw nn wh whn cn-ask 0 cn-forget-cuts
                            else i in_ up nw nn wh whn cn-change end
                            wh whn str_free
                        end
                        nw nn str_free
                    end
                end
            end
        end
    end
end

# ---- Text

# A byte of a name such as these.
[* | byte:int] -> [* | bool]
word cn-letter? dup od-letter? swap '?' == or end

# The text in backticks around p on its line, or the example on a comment's line
# (three spaces or more before it), when more than one word is in it (else 0 0).
[*, text:any, from:any, to:any | p:any] -> [*, start:any | end:any]
word cn-span
    let t from to p in
        p p let s e in
            while s from > and-if t s + 1 - u8@ dup '`' != swap 10 != and end do -1 s+! end
            while e to < and-if t e + u8@ dup '`' != swap 10 != and end do 1 e+! end
            s from > e to < and and-if t s + 1 - u8@ '`' == t e + u8@ '`' == and end
            t s + e s - ltrim "#   " starts_with? or
            if
                s e < and-if t s + u8@ '#' == end if 1 s+! end
                t s + e s - trim ' ' index_of_byte 0 >= if s e ret end
            end
            0 0
        end
    end
end

# The names in a part of the file that is no code of the file's.
[*, from:any | to:any] -> [*]
word cn-prose
    let p to in
        p let from in
            while p to < do
                cur_text @ p + u8@ cn-letter? not if 1 p+! continue end
                p while dup to < and-if cur_text @ over + u8@ cn-letter? end do 1 + end
                let q in
                    cur_text @ p + q p - let a n in
                        # (a sentence's end)
                        while n 0 > and-if a n + 1 - u8@ '.' == end do -1 n+! end
                        p from > and-if a 1 - u8@ is? ['-' | '$'] end
                        q to < and-if a n + u8@ let b in b is? ['!' | '@' | '-' | '('] end end or not
                        if
                            a n cn-word nip nip let what in
                                what is? [CnWord.none | CnWord.unknown] p wt-known-place? or not if
                                    cur_text @ from to p cn-span let s e in
                                        e if cur_text @ s + e s - s 1 wt-text end
                                    end
                                    p wt-known-place? not if
                                        what CnWord.two == if p CN_WHY_TWO undecided
                                        else
                                            a n cn-name let nw nn in
                                                p n nw nn "a name in a text" edit nw nn str_free
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                    q p!
                end
            end
        end
    end
end

# Whether one of the rule's names can be in the text.
[*, text:ptr | len:int] -> [* | bool]
word cn-has-one?
    let t n in
        t n "_get" contains? if 1 ret end
        t n "has?" contains? if 1 ret end
        t n "_find" contains? if 1 ret end
        t n ".get" contains? if 1 ret end
        t n "bitset_" contains? if 1 ret end
        t n "ring_" contains? if 1 ret end
        t n "strs_" contains?
    end
end

[*] -> [*]
word containers-prepare order-prepare wt-prepare end

[*] -> [*]
word containers-file
    cur-text cn-has-one? not if ret end
    16 smap_new od_here! 64 smap_new od_own! 16 da_new cn_cuts! 4 zero-cells cn_path!
    cur-text od_here @ od-makes
    cur_path @ cur_path_n @ ".sl" ends_with? let code in
        code if 16 smap_new let zero in od_own @ zero od-defines zero smap_free end end
        od-names
        4 wt-file
        lt-known-openers "if" lt-open-add "enum" lt-open-add "variant" lt-open-add bt-own-openers cur-text lt-scan-openers
        wt_files @ cur_i @ da_get wt_mine! 8 da_new wt_trails! 4 wt_rule!
        code if
            0 ntoks for i in
                i tok-off cn-prose
                i tok-kind Kind.string == if i tok-off i tok-off i tok-len + cn-prose end
                i tok-off i tok-len +
            end
            cur_text_n @ cn-prose
        else 0 cur_text_n @ cn-prose end
        wt_trails @ da_free lt_open @ smap_free 0 wt_mine!
    end
    od_zero @ smap_free od_taken @ smap_free od_here @ smap_free od_own @ smap_free cn_cuts @ da_free cn_path @ 32 free
end
