# fuzzy - texts that hold what was typed, the best first
#
#   names "strct" fuzzy_order foreach let i:int in names i strlist_get puts end end
#
#   "src main" fuzzy_new let f in
#       f "src/web/main.sl" fuzzy_score puti cr     # above 0: it matches, how well
#       f "README.md" fuzzy_score puti cr           # -1: it does not
#       f fuzzy_free
#   end
#
# A text matches when it has the letters of what was typed in their order, with any others
# between them; capitals count as small letters (ASCII).  Words with a blank between them have to match
# each, in any order.  A match is the better the more letters stand side by side, and when they
# begin a part of the name: after / _ - . or a blank, or a capital after a small letter.  Of all
# ways to find the letters in the text the best one counts.
#
# A Fuzzy is what was typed, made ready: one for each thread.

import stdlib.sl
import hma.sl
import dyn_arr.sl
import strs.sl
import lang/short_circuit.sl

const __FZ_MOST 4096        # bytes of a text that are looked at

struct Fuzzy
    field text ptr              # what was typed, in small letters
    field text_len int
    field whole ptr             # a row: the best score with the first j letters found, the last one here
    field best ptr              # and a row: with the last one here or before
end

# What was typed, made ready; free it with fuzzy_free.
[*, query:ptr | query_len:int] -> [* | own f:Fuzzy]
word fuzzy_new
    let q qn in
        Fuzzy.size halloc let f:Fuzzy in
            qn 1 + halloc f.text! qn f.text_len!
            qn for i in f.text@ i + q i + u8@ __fz_small u8! end
            qn 1 + 8 * dup halloc f.whole! halloc f.best!
            f
        end
    end
end
must-use

[* | own f:Fuzzy] -> [*]
word fuzzy_free
    let f:Fuzzy in f.text@ hfree f.whole@ hfree f.best@ hfree f hfree end
end

[* | byte:int] -> [* | byte:int]
word __fz_small dup is? ['A'..'Z'] if 32 + end end

# What a letter found at i adds.
[*, text:ptr, i:int | name_at:int] -> [* | score:int]
word __fz_gain
    let a i name in
        i 0 == if 1 else
            a i + 1 - u8@ let before in
                before is? ['/' | '_' | '-' | '.' | ' ']
                before is? ['a'..'z'] a i + u8@ is? ['A'..'Z'] and or
            end
        end
        if 30 else 10 end
        i name >= if 5 + end
    end
end

# Where the last part of a path begins.
[*, text:ptr | text_len:int] -> [* | at:int]
word __fz_name let a n in 0 n for i in a i + u8@ '/' == if drop i 1 + end end end end

# The term's letters are in the text, in order.
[*, text:ptr, text_len:int, term:ptr | term_len:int] -> [* | bool]
word __fz_in?
    0 0 let a n t tn i j in
        while i n < j tn < and do
            a i + u8@ __fz_small t j + u8@ == if 1 j+! end
            1 i+!
        end
        j tn ==
    end
end

# The best score of one term in the text, -1 when it is not there.
[*, f:Fuzzy, text:ptr, text_len:int, name_at:int, term:ptr | term_len:int] -> [* | score:int]
word __fz_term
    let f:Fuzzy a n name t tn in
        a n t tn __fz_in? not if -1 ret end
        f.whole@ f.best@ let whole best in
            tn for j in whole j -1 cell! best j -1 cell! end
            n for i in
                a i + u8@ __fz_small let b in
                    # (from the last letter, so that what stands before it is of the byte before)
                    tn for k in
                        tn 1 - k - let j in
                            t j + u8@ b != if whole j -1 cell! continue end
                            j 0 == if 0 else
                                whole j 1 - cell@ dup 0 >= if 25 + end
                                best j 1 - cell@ max
                            end
                            dup 0 < if drop whole j -1 cell! continue end
                            a i name __fz_gain + let sum in
                                whole j sum cell! best j best j cell@ sum max cell!
                            end
                        end
                    end
                end
            end
            best tn 1 - cell@
        end
    end
end

# The next term from i on: where it begins and ends (begin = end: no more).
[*, f:Fuzzy | i:int] -> [*, from:int | to:int]
word __fz_next
    let f:Fuzzy i in
        while i f.text_len@ < and-if f.text@ i + u8@ ' ' == end do 1 i+! end
        i
        while i f.text_len@ < and-if f.text@ i + u8@ ' ' != end do 1 i+! end
        i
    end
end

# How well the text matches: -1 when it does not, 0 when nothing was typed.
[*, f:Fuzzy, text:ptr | text_len:int] -> [* | score:int]
word fuzzy_score
    0 0 let f:Fuzzy a n at score in
        n __FZ_MOST min n!
        a n __fz_name let name in
            begin
                f at __fz_next let from to in
                    from to == if score ret end
                    f a n name f.text@ from + to from - __fz_term
                    dup 0 < if ret end
                    score + score! to at!
                end
            again
        end
    end
end

# The bytes of the text that the letters were found at, in order; one that two words have, twice (none when it does not match):
# what a list shows in bold.
[*, f:Fuzzy, text:ptr | text_len:int] -> [* | own at:List(int)]
word fuzzy_marks
    0 let f:Fuzzy a n at in
        n __FZ_MOST min n!
        8 da_new let marks in
            f a n fuzzy_score 0 <= if marks ret end
            a n __fz_name let name in
                begin
                    f at __fz_next let from to in
                        from to == if marks da_sort ret end
                        marks a n name f.text@ from + to from - __fz_trace marks!
                        to at!
                    end
                again
            end
        end
    end
end
must-use

# The places of one term that is there, put on the list: all scores are kept this time.
[*, own marks:List(int), text:ptr, text_len:int, name_at:int, term:ptr | term_len:int] -> [* | own marks:List(int)]
word __fz_trace
    let marks a n name t tn in
        n 1 + tn * 8 * halloc let all in
            # (all[i * tn + j]: letter j found at i)
            n for i in
                tn for j in
                    i tn * j + let here in
                        all here -1 cell!
                        a i + u8@ __fz_small t j + u8@ != if continue end
                        j 0 == if 0 else
                            i 0 == if -1 else all tn i j __fz_before drop end
                        end
                        dup 0 < if drop continue end
                        a i name __fz_gain + all swap here swap cell!
                    end
                end
            end
            # (back from the best end)
            -1 -1 let best end_ in
                n for i in all i tn * tn + 1 - cell@ dup best > if best! i end_! else drop end end
                tn for k in
                    marks end_ da_push marks!
                    tn 1 - k - let j in j 0 > if all tn end_ j __fz_before end_! drop end end
                end
            end
            all hfree
        end
        marks
    end
end

# The best of letter j - 1 before i: its score, with what standing side by side adds, and its place.
[*, all:ptr, tn:int, i:int | j:int] -> [*, score:int | at:int]
word __fz_before
    -1 -1 let all tn i j best at in
        i for k in
            all k tn * j + 1 - cell@
            dup 0 >= k 1 + i == and if 25 + end
            dup best >= over 0 >= and if best! k at! else drop end
        end
        best at
    end
end

# The numbers of the texts that match, the best first; of two alike the shorter one, then the
# one that comes first.  All of them in their order when nothing was typed.
[*, texts:List(str), query:ptr | query_len:int] -> [* | own order:List(int)]
word fuzzy_order
    fuzzy_new let texts f in
        texts strlist_len let count in
            count da_new count da_new let keys order in
                count for i in
                    texts i strlist_get let a n in
                        f a n fuzzy_score dup 0 >= if
                            # (one number to sort by: the score turned round, the length, the place;
                            # the place alone when nothing was typed)
                            dup if 0x7fffff swap - 0 max 12 shl __FZ_MOST 1 - n min bor end
                            28 shl i bor
                            keys swap da_push keys!
                        else drop end
                    end
                end
                keys da_sort keys!
                keys da_len for i in order keys i da_get 0xfffffff band da_push order! end
                keys da_free f fuzzy_free
                order
            end
        end
    end
end
must-use
