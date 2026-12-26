# search - finding the right place in a program's help: an index of short
# texts, searched with a few words as people type them
#
#   import libs/search.sl
#
#   search_new let ix:SearchIndex in
#     ix SEARCH_ENGLISH search_stop_words
#     ix "copy yank duplicate" search_same          # words for the same thing
#     ix "y" "normal mode" "yank: into the register" 100 search_add drop   # entry 0
#     ix "<C-w>" "normal mode" "the windows" 100 search_add drop           # entry 1
#     ix "copy" search_find                         # how many entries it finds
#     ix 0 search_hit let h:SearchHit in h.entry@ puti end                 # 0
#     ix search_free
#   end
#
# An entry has names (what it is about: a key, a command, an option; words
# between spaces), headings and a text.  It is found by any of the query's
# words, in any order, the case ignored: a whole word, the beginning of one,
# a part of one (from three letters), another form of it (`windows`,
# `splitting`), or a word that means the same (search_same).  The best come
# first: a name before a heading and a heading before the text, words that
# few entries have before those that many have, entries with all of the
# words, and with the words close together, before the others.
#
# Keys are found the way people write them: `ctrl-w`, `C-w`, `^W`, `<C-w>`,
# `ctrl w`, `shift f7`.
#
# A word that nothing has is taken for a typing mistake: the nearest word is
# searched for in its place, and ix.fixed@ says so (the word typed, the word
# used, and so on; a strlist).  Words with nothing near are in ix.unknown@;
# ix.near@ has words that are a little like them.  search_marks tells which
# parts of a text the last search matched.

import stdlib.sl
import str.sl
import strbuf.sl
import dyn_arr.sl
import smap.sl
import arr.sl
import quot.sl

# The words of a question that say nothing of what is looked for.
const SEARCH_ENGLISH "a an the to of in on at by for with and or is are be was were am do does did done how can could i me my we you your it its this that these those what which who whom why when where there from as so if then than between want wants need needs would should must get gets some any have has had will please lev way another my just really like im dont cant doesnt isnt thing things stuff editor somewhere someone not yet"
# Words that say little: found, but they count less.
const SEARCH_ENGLISH_WEAK "all every everything use used uses using show see make makes made set go get put next time whole something without file files turn enable disable toggle other current two both after before again back"

const __SEARCH_MODS "ctrl control ctl alt meta option shift"
const __SEARCH_KEYS "esc escape cr enter return tab bs backspace del delete space up down left right home end pageup pagedown pgup pgdn insert ins click"

# Where a word is in an entry.
const __SEARCH_NAME 0           # a name of its own,
const __SEARCH_PART 1           # a part of one,
const __SEARCH_HEAD 2           # the headings,
const __SEARCH_TEXT 3           # the text,
const __SEARCH_ALSO 4           # what else people call it (search_also)

const __SEARCH_PLACES 4         # so many places of a term in a text are remembered

struct SearchHit
    field entry i64             # search_add's number
    field score i64
    field pos i64               # where in the text the words are closest together
end

struct SearchWord
    field text ptr
    field len i64
    field posts i64             # the last of its places in ix.posts, -1: none
end

struct SearchTerm
    field text ptr              # as typed, small letters
    field len i64
    field upper i64             # it was typed with a capital
    field matches ptr           # a da: a word's number, how well it matches (1 to 100)
    field weight i64            # more for a term that few entries have
end

struct SearchIndex
    field map ptr               # word -> its number
    field words ptr             # a da of SearchWords
    field posts ptr             # a da: a place (entry, field, position), the one before
    field entries ptr           # a da: an entry's weight, its words
    field same ptr              # a da of strlists: words that mean the same
    field stop ptr              # an smap: words not looked for
    field terms ptr             # the last search's
    field hits ptr
    field marked ptr            # a da, by word: 0, the bytes matched, or -1: all
    field fixed ptr
    field unknown ptr
    field near ptr
    field full i64              # the hits that have every term
    field buf ptr               # the last word read (a strbuf)
end

#search_new [*] -> [* | ix:SearchIndex]
# An empty index.  Free it with search_free.
word search_new
    SearchIndex.size halloc as SearchIndex let ix:SearchIndex in
        1024 smap_new ix.map!  1024 da_new ix.words!  4096 da_new ix.posts!  256 da_new ix.entries!
        16 da_new ix.same!  64 smap_new ix.stop!  8 da_new ix.terms!  64 da_new ix.hits!
        1024 da_new ix.marked!  strlist_new ix.fixed!  strlist_new ix.unknown!  strlist_new ix.near!
        0 ix.full!  32 strbuf_new ix.buf!
        ix
    end
end

#__search_free_strings [* | sl:ptr] -> [*]
# Frees a string list and its strings.
word __search_free_strings
    let sl in
        sl strlist_len for i in sl i strlist_get str_free end
        sl strlist_free
    end
end

#__search_free_da [* | da:ptr] -> [*]
# Frees a dyn_arr of blocks and the blocks.
word __search_free_da
    let da in da da_len for i in da i da_get hfree end da da_free end
end

#__search_forget [* | ix:SearchIndex] -> [*]
# Lets go of the last search's results.
word __search_forget
    let ix:SearchIndex in
        ix.terms@ da_len for i in
            ix.terms@ i da_get as SearchTerm let t:SearchTerm in
                t.text@ t.len@ str_free  t.matches@ da_free  t hfree
            end
        end
        ix.terms@ da_clear drop
        ix.hits@ da_len for i in ix.hits@ i da_get hfree end
        ix.hits@ da_clear drop
        ix.marked@ da_clear drop
        ix.fixed@ __search_free_strings  ix.unknown@ __search_free_strings  ix.near@ __search_free_strings
        strlist_new ix.fixed!  strlist_new ix.unknown!  strlist_new ix.near!
        0 ix.full!
    end
end

#search_free [* | ix:SearchIndex] -> [*]
word search_free
    let ix:SearchIndex in
        ix __search_forget
        ix.words@ da_len for i in
            ix.words@ i da_get as SearchWord let w:SearchWord in w.text@ w.len@ str_free w hfree end
        end
        ix.words@ da_free  ix.map@ smap_free  ix.posts@ da_free  ix.entries@ da_free
        ix.same@ da_len for i in ix.same@ i da_get __search_free_strings end
        ix.same@ da_free  ix.stop@ smap_free  ix.terms@ da_free  ix.hits@ da_free  ix.marked@ da_free
        ix.fixed@ strlist_free  ix.unknown@ strlist_free  ix.near@ strlist_free
        ix.buf@ strbuf_free  ix hfree
    end
end

# ---------------------------------------------------------------------------
#  Reading words and keys
# ---------------------------------------------------------------------------

#__search_letter? [* | byte] -> [* | flag]
# A letter, a digit, or a byte of a character that is not ASCII.
word __search_letter?
    let c in
        c 97 >= c 122 <= and c 65 >= c 90 <= and or
        c 48 >= c 57 <= and or c 128 >= or
    end
end

#__search_run [*, addr, len | pos] -> [* | end]
# Where the letters from pos on end.
word __search_run
    let a n i in
        while i n < if a i + c@ __search_letter? else 0 end do i 1 + i! end
        i
    end
end

#__search_item [*, addr, len | pos] -> [* | end]
# Where the text from pos to the next space ends.
word __search_item
    let a n i in
        while i n < if a i + c@ 32 > else 0 end do i 1 + i! end
        i
    end
end

#__search_word_in? [*, list, list_len, word | word_len] -> [* | flag]
# Whether the word is one of the list's (between spaces), the case ignored.
word __search_word_in?
    0 let la ln a n i in
        while i ln < do
            la ln i __search_item let e in
                e i - n == if la i + n a n streq_ci if 1 ret end end
                e 1 + i!
            end
        end
        0
    end
end

#__search_mod [*, addr | len] -> [* | letter]
# The modifier that a word names (c, a, s; ctrl, alt, shift), or 0.
word __search_mod
    let a n in
        n 1 == if
            a c@ char_lower
            dup 99 == if ret end
            dup 115 == if ret end
            dup 97 == over 109 == or if drop 97 ret end
            drop 0 ret
        end
        __SEARCH_MODS a n __search_word_in? not if 0 ret end
        a c@ char_lower
        dup 109 == over 111 == or if drop 97 end
    end
end

#__search_key_name [*, sb, addr | len] -> [* | sb]
# The key's name appended: small letters, the names of one key made one.
word __search_key_name
    let a n in
        a n "enter" streq_ci a n "return" streq_ci or if "cr" strbuf_append ret end
        a n "escape" streq_ci if "esc" strbuf_append ret end
        a n "backspace" streq_ci if "bs" strbuf_append ret end
        a n "delete" streq_ci if "del" strbuf_append ret end
        a n "pgup" streq_ci if "pageup" strbuf_append ret end
        a n "pgdn" streq_ci if "pagedown" strbuf_append ret end
        a n "ins" streq_ci if "insert" strbuf_append ret end
        n for i in a i + c@ char_lower strbuf_append_char end
    end
end

#__search_named_key? [*, addr | len] -> [* | flag]
# Whether the word is a key's name: Tab, Enter, F7.
word __search_named_key?
    let a n in
        __SEARCH_KEYS a n __search_word_in? if 1 ret end
        n 2 >= n 3 <= and if a c@ char_lower 102 == a 1 + c@ is_digit? and else 0 end
    end
end

#__search_key [*, ix:SearchIndex, addr, len, pos | typed] -> [* | end]
# The key with a modifier that starts at pos, written into ix.buf@ as
# `<c-w>`: where it ends, or -1.  Read in any text: `<C-w>`, `Ctrl-W`,
# `Ctrl+W`; in a query (typed) also `C-w`, `^W`, `ctrl w`.
word __search_key
    0 0 0 0 0 let ix:SearchIndex a n i typed angle c alt shift from in
        i from!
        i n >= if -1 ret end
        # (^W)
        typed a i + c@ 94 == and i 1 + n < and if
            a n i 1 + __search_item i 2 + ==  a i 1 + + c@ 32 > and if
                ix.buf@ strbuf_reset "<c-" strbuf_append a i 1 + + c@ char_lower strbuf_append_char 62 strbuf_append_char drop
                i 2 + ret
            end
            -1 ret
        end
        a i + c@ 60 == if 1 angle! i 1 + i! end
        # the modifiers, each with a - or + after it (or, typed, a space)
        while 1 do
            a n i __search_run let e in
                e i == e n >= or if break end
                a i + e i - __search_mod let m in
                    m 0 == if break end
                    a e + c@ let sep in
                        sep 45 == sep 43 == or sep 32 == typed and angle not and e i - 1 > and or not if break end
                        # (one letter is a modifier in <C-w>, or typed)
                        e i - 1 == angle typed or not and if break end
                        sep 32 == if
                            e 1 + while dup n < if a over + c@ 32 == else 0 end do 1 + end
                            let k in
                                k n >= if break end
                                a n k __search_item let ke in
                                    # (`shift lines` is no key)
                                    a k + ke k - __search_named_key? m 115 != ke k - 1 == and or
                                    a k + ke k - 45 index_of_byte 0 > or a k + ke k - 43 index_of_byte 0 > or not if break end
                                    k i!
                                end
                            end
                        else
                            e 1 + i!
                        end
                    end
                    m 99 == if 1 c! end  m 97 == if 1 alt! end  m 115 == if 1 shift! end
                end
            end
        end
        c alt or shift or not i n >= or if -1 ret end
        # the key: a name, or one character
        a n i __search_run let e in
            e i - 1 > if a i + e i - __search_named_key? not if -1 ret end end
            e i == if a i + c@ 32 <= if -1 ret end i 1 + e! end
            ix.buf@ strbuf_reset 60 strbuf_append_char
            c if "c-" strbuf_append end  alt if "a-" strbuf_append end  shift if "s-" strbuf_append end
            a i + e i - __search_key_name 62 strbuf_append_char drop
            angle if e n < if a e + c@ 62 == else 0 end if e 1 + e! else -1 ret end end
            e
        end
    end
end

#__search_next [*, ix:SearchIndex, addr, len | pos] -> [*, start | end]
# The next word or key of the text from pos on, in small letters in
# ix.buf@; -1 -1 at the end.
word __search_next
    let ix:SearchIndex a n i in
        while i n < do
            a i + c@ let c in
                c 60 == c __search_letter? or if
                    # (a key starts with < or with a modifier's letter)
                    c 60 == c 32 bor dup 99 == over 97 == or over 115 == or over 109 == or swap 111 == or or if
                        ix a n i 0 __search_key dup 0 >= if i swap ret end drop
                    end
                    c 60 != if
                        a n i __search_run let e in
                            ix.buf@ strbuf_reset
                            e i - for k in a i + k + c@ char_lower strbuf_append_char end
                            drop i e ret
                        end
                    end
                end
            end
            i 1 + i!
        end
        -1 -1
    end
end

# ---------------------------------------------------------------------------
#  The index
# ---------------------------------------------------------------------------

#__search_words [* | sl_text:str] -> [* | sl:ptr]
# The words between spaces as a list of new strings, in small letters.
word __search_words
    split_ws let parts in
        strlist_new
        parts strlist_len for i in parts i strlist_get str_copy to_lower! strlist_push end
        parts strlist_free
    end
end

#search_same [*, ix:SearchIndex, words | words_len] -> [*]
# The words (between spaces) mean the same: a search for one finds the
# others too, a little lower.  A word may be in several such lists.
word search_same
    let ix:SearchIndex a n in ix.same@ a n __search_words da_push ix.same! end
end

#search_stop_words [*, ix:SearchIndex, words | words_len] -> [*]
# Words (between spaces) that are not looked for, unless there are no
# others in the query: SEARCH_ENGLISH.
word search_stop_words
    split_ws let ix:SearchIndex parts in
        parts strlist_len for i in ix.stop@ parts i strlist_get 1 smap_set drop end
        parts strlist_free
    end
end

#search_weak_words [*, ix:SearchIndex, words | words_len] -> [*]
# Words (between spaces) that count less than the others of a query:
# SEARCH_ENGLISH_WEAK.
word search_weak_words
    split_ws let ix:SearchIndex parts in
        parts strlist_len for i in ix.stop@ parts i strlist_get 2 smap_set drop end
        parts strlist_free
    end
end

#__search_stop? [*, ix:SearchIndex, addr | len] -> [* | flag]
# Whether the word is one of search_stop_words'.
word __search_stop? let ix:SearchIndex a n in ix.stop@ a n smap_get drop nip 1 == end end

#__search_word_of [*, ix:SearchIndex, addr | len] -> [* | w:SearchWord]
# The word's record (made when it is new).
word __search_word_of
    let ix:SearchIndex a n in
        ix.map@ a n smap_get rot drop if ix.words@ swap da_get as SearchWord ret end drop
        ix.map@ a n ix.words@ da_len smap_set drop
        SearchWord.size halloc as SearchWord let w:SearchWord in
            a n str_copy w.len! w.text!  -1 w.posts!
            ix.words@ w da_push ix.words!
            w
        end
    end
end

#__search_post [*, ix:SearchIndex, addr, len, entry, place | pos] -> [*]
# The word is in the entry, at the place.
word __search_post
    let ix:SearchIndex a n e f p in
        ix a n __search_word_of let w:SearchWord in
            ix.posts@ e 36 shl f 32 shl bor p bor da_push w.posts@ da_push ix.posts!
            ix.posts@ da_len 2 - w.posts!
        end
    end
end

#__search_add_text [*, ix:SearchIndex, addr, len, entry | place] -> [* | words]
# The words of the text put in the index; how many.
word __search_add_text
    0 0 let ix:SearchIndex a n e f i count in
        while 1 do
            ix a n i __search_next let s t in
                s 0 < if break end
                ix ix.buf@ strbuf_str e f s __search_post
                t i!  count 1 + count!
            end
        end
        count
    end
end

#__search_upper? [*, addr | len] -> [* | flag]
# Whether a capital is in it.
word __search_upper?
    let a n in
        n for i in a i + c@ dup 65 >= swap 90 <= and if 1 ret end end
        0
    end
end

#__search_name [*, ix:SearchIndex, addr | len] -> [* | plain]
# A name as the index has it, in ix.buf@: a key as `<c-w>`, else in small
# letters.  Whether it is letters only (or a key), so has no parts.
word __search_name
    let ix:SearchIndex a n in
        ix a n 0 1 __search_key n == if 1 ret end
        a n "<" starts_with? a n ">" ends_with? and n 3 > and if
            a 1 + n 2 - __search_named_key? if
                ix.buf@ strbuf_reset a 1 + n 2 - __search_key_name drop 1 ret
            end
        end
        ix.buf@ strbuf_reset n for k in a k + c@ char_lower strbuf_append_char end drop
        a n 0 __search_run n ==
    end
end

#search_add [*, ix:SearchIndex, names, names_len, head, head_len, text, text_len | weight] -> [* | entry:int]
# An entry (they are numbered from 0): its names, its headings, its text;
# the weight is 100, more for entries that are to come first.  The texts
# are not kept.
word search_add
    let ix:SearchIndex na nn ha hn ta tn weight in
        ix.entries@ da_len 2 / let e in
            0 let i in
                while i nn < do
                    na i + c@ 32 <= if
                        i 1 + i!
                    else
                        na nn i __search_item let t in
                            ix na i + t i - __search_name let plain in
                                ix ix.buf@ strbuf_str e __SEARCH_NAME na i + t i - __search_upper? __search_post
                                plain not if ix na i + t i - e __SEARCH_PART __search_add_text drop end
                            end
                            t i!
                        end
                    end
                end
            end
            ix ha hn e __SEARCH_HEAD __search_add_text drop
            ix.entries@ weight da_push  ix ta tn e __SEARCH_TEXT __search_add_text da_push ix.entries!
            e
        end
    end
end

#search_also [*, ix:SearchIndex, entry, words | words_len] -> [*]
# What else people call the thing the entry is about: words it is found by
# that are in none of its texts.  The first of them count most.
word search_also
    let ix:SearchIndex e a n in ix a n e __SEARCH_ALSO __search_add_text drop end
end

#search_boost [*, ix:SearchIndex, entry | percent] -> [*]
# The entry's weight made that much of what it was.
word search_boost
    let ix:SearchIndex e per in
        ix.entries@ e 2 * da_get per * 100 / let w in ix.entries@ w e 2 * da_set end
    end
end

#search_key [*, ix:SearchIndex, text | text_len] -> [*, addr | len]
# The text as a key with a modifier, `<c-w>` for `ctrl-w`, `C-w`, `^W` or
# `<C-w>` (valid until the next word that takes the index); "" when it is
# none.
word search_key
    let ix:SearchIndex a n in
        ix a n 0 1 __search_key n == n 0 > and if ix.buf@ strbuf_str else "" end
    end
end

# ---------------------------------------------------------------------------
#  Searching
# ---------------------------------------------------------------------------

#__search_stem [*, addr | len] -> [* | n]
# How much of the word is left without its ending (windows, copies,
# searches, splitting, closed): its length when it has none.
word __search_stem
    let a n in
        n 4 < if n ret end
        a n "ies" ends_with? n 5 >= and if n 3 - ret end
        a n "ing" ends_with? n 6 >= and if
            n 3 - let k in k 1 - a + c@ k 2 - a + c@ == k 4 >= and if k 1 - else k end end ret
        end
        a n "ed" ends_with? n 5 >= and if
            n 2 - let k in k 1 - a + c@ k 2 - a + c@ == k 4 >= and if k 1 - else k end end ret
        end
        a n "ches" ends_with? a n "shes" ends_with? or a n "xes" ends_with? or a n "sses" ends_with? or if n 2 - ret end
        a n "s" ends_with? a n "ss" ends_with? not and if n 1 - ret end
        n
    end
end

#__search_form? [*, word, word_len, base | base_len] -> [* | quality]
# How well a word of the index is a form of the base: 100 the same, 75 with
# an ending, 0 not.
word __search_form?
    let a n b m in
        a n b m streq if 100 ret end
        m 3 < n m - 4 > or if 0 ret end
        a n b m starts_with? if 75 ret end
        # (write: writing; copy: copies)
        b m "e" ends_with? n m 1 - > and if a n b m 1 - starts_with? a n "ing" ends_with? and n m 2 + == and if 75 ret end end
        b m "y" ends_with? n m 1 - > and if a n b m 1 - starts_with? a m 1 - + c@ 105 == and if 75 ret end end
        0
    end
end

#__search_quality [*, t:SearchTerm, word | word_len] -> [* | quality]
# How well a word of the index matches the term as it was typed, 0 to 100.
word __search_quality
    let t:SearchTerm a n in
        t.text@ t.len@ let b m in
            n m < if 0 else a n b m starts_with? end if
                n m == if 100 ret end
                m 1 == if 12 ret end
                50 35 m * n / + ret
            end
            b m __search_stem let k in
                k m < if a n b k __search_form? dup if 92 * 100 / ret end drop end
            end
            m 3 >= if a n b m index_of 0 > if 22 ret end end
            0
        end
    end
end

#__search_match [*, ix:SearchIndex, t:SearchTerm, addr, len | share] -> [*]
# Adds the index's words that are forms of the text to the term's matches,
# at that share of their quality (in hundredths).
word __search_match
    let ix:SearchIndex t:SearchTerm b m share in
        ix.words@ da_len for i in
            ix.words@ i da_get as SearchWord let w:SearchWord in
                w.text@ w.len@ b m __search_form? dup if
                    share * 100 / let q in t.matches@ i da_push q da_push t.matches! end
                else
                    drop
                end
            end
        end
    end
end

#__search_match_same [*, ix:SearchIndex, t:SearchTerm, addr, len | share] -> [*]
# The words that mean the same as the text (itself in small letters, or
# without its ending).
word __search_match_same
    let ix:SearchIndex t:SearchTerm a n share in
        a n __search_stem let k in
            ix.same@ da_len for g in
                ix.same@ g da_get let sl in
                    -1
                    sl strlist_len for i in
                        sl i strlist_get let b m in
                            b m a n streq  k n < k 3 >= and if b m a k __search_form? 0 > else 0 end or if drop i end
                        end
                    end
                    let at in
                        at 0 >= if
                            sl strlist_len for i in
                                i at != if ix t sl i strlist_get share __search_match end
                            end
                        end
                    end
                end
            end
        end
    end
end

#__search_term [*, ix:SearchIndex, addr | len] -> [* | t:SearchTerm]
# A term of the query, with the words that match it.
word __search_term
    let ix:SearchIndex a n in
        SearchTerm.size halloc as SearchTerm let t:SearchTerm in
            a n __search_upper? t.upper!
            a n str_copy to_lower! t.len! t.text!
            32 da_new t.matches!  0 t.weight!
            ix.words@ da_len for i in
                ix.words@ i da_get as SearchWord let w:SearchWord in
                    t w.text@ w.len@ __search_quality let q in
                        q if t.matches@ i da_push q da_push t.matches! end
                    end
                end
            end
            ix t t.text@ t.len@ 68 __search_match_same
            t
        end
    end
end

#__search_nearest [*, ix:SearchIndex, addr, len, limit, skip | skip_len] -> [*, addr, len | distance]
# The word nearest to the text, at most limit changes away and not in the
# list skip: of the index, or one that search_same has; the distance is
# limit + 1 when there is none.  Of two as near, the one with the same
# first letter, then the one of the same length.
word __search_nearest
    0 0 0 let ix:SearchIndex a n lim sa sn ba bn best in
        lim 1 + 4 * best!
        q( let ix:SearchIndex a n lim sa sn ba bn best w m in
            m 3 < m n - abs lim > or if ba bn best ret end
            a n w m lim edit_distance
            # (a short word is near with fewer: `eol` is not `epoll`)
            dup m 2 * 5 / 1 max > if drop ba bn best ret end
            # (a wrong first letter: two letters swapped, or a long word with one mistake)
            a c@ w c@ != if
                dup 1 > n 6 < or a c@ w 1 + c@ == a 1 + c@ w c@ == and not and if drop ba bn best ret end
            end
            4 * a c@ w c@ != if 2 + end  n m != if 1 + end
            let d in
                d best < if w m 0 __search_run m == else 0 end if
                    sa sn w m __search_word_in? not if w m d ret end
                end
            end
            ba bn best
        end ) let look in
            ix.words@ da_len for i in
                ix.words@ i da_get as SearchWord let w:SearchWord in
                    ix a n lim sa sn ba bn best w.text@ w.len@ look qcall best! bn! ba!
                end
            end
            ix.same@ da_len for g in
                ix.same@ g da_get let sl in
                    sl strlist_len for i in
                        ix a n lim sa sn ba bn best sl i strlist_get look qcall best! bn! ba!
                    end
                end
            end
        end
        ba bn best 4 /
    end
end

#__search_fix [*, ix:SearchIndex | t:SearchTerm] -> [*]
# A term nothing has: the nearest word searched for instead, when it is
# near enough for a typing mistake; else words a little like it noted.
word __search_fix
    let ix:SearchIndex t:SearchTerm in
        t.text@ t.len@ let a n in
            a n 0 __search_run n == if n else 0 end
            dup 4 < if drop 0 else 8 < if 1 else 2 end end let lim in
                lim if
                    ix a n lim "" __search_nearest let ba bn d in
                        d lim <= if
                            ix t ba bn 80 __search_match
                            t.matches@ da_len 0 == if ix t ba bn 55 __search_match_same end
                            t.matches@ da_len if
                                ix.fixed@ a n str_copy strlist_push ba bn str_copy strlist_push ix.fixed!
                                ret
                            end
                        end
                    end
                end
                ix.unknown@ a n str_copy strlist_push ix.unknown!
                lim 0 == n 5 < or if ret end
                64 strbuf_new let seen in
                    3 for i in
                        ix a n n 2 * 5 / seen strbuf_str __search_nearest let ba bn d in
                            d n 2 * 5 / > if break end
                            ix.near@ ba bn str_copy strlist_push ix.near!
                            seen ba bn strbuf_append 32 strbuf_append_char drop
                        end
                    end
                    seen strbuf_free
                end
            end
        end
    end
end

#__search_add_term [*, ix:SearchIndex, addr | len] -> [*]
# A word of the query (one that is there already only once).
word __search_add_term
    let ix:SearchIndex a n in
        ix.terms@ da_len 16 >= if ret end
        ix.terms@ da_len for i in
            ix.terms@ i da_get as SearchTerm let t:SearchTerm in t.text@ t.len@ a n streq_ci if ret end end
        end
        ix.terms@ ix a n __search_term da_push ix.terms!
    end
end

#__search_is_name? [*, ix:SearchIndex, addr | len] -> [* | flag]
# Whether a word of the index is the text or starts with it (small letters).
word __search_is_name?
    let ix:SearchIndex a n in
        ix.map@ a n smap_has? nip if 1 ret end
        ix.words@ da_len for i in
            ix.words@ i da_get as SearchWord let w:SearchWord in
                w.len@ n > if w.text@ n a n streq if 1 ret end end
            end
        end
        0
    end
end

#__search_parse [*, ix:SearchIndex, query, query_len | all] -> [*]
# The query's terms: its keys, its names (`:w`, `]d`), its words; without
# the stop words, unless all is asked for.
word __search_parse
    0 let ix:SearchIndex a n all i in
        while i n < do
            a i + c@ 32 <= if i 1 + i! continue end
            ix a n i 1 __search_key let e in
                e 0 > if
                    ix.buf@ strbuf_str str_copy let ka kn in ix ka kn __search_add_term ka kn str_free end
                    e i! continue
                end
            end
            a n i __search_item let e in
                a i + e i - let b m in
                    # (`ctrl` alone, and `ctrl-` before the key is typed)
                    b m 0 __search_run let r in
                        r 1 > r 1 + m >= and if b r __search_mod else 0 end let mod in
                            r m == mod 115 == and if 0 mod! end
                            mod if
                                16 strbuf_new 60 strbuf_append_char mod strbuf_append_char 45 strbuf_append_char let sb in
                                    ix sb strbuf_str __search_is_name? if ix sb strbuf_str __search_add_term else 0 mod! end
                                    sb strbuf_free
                                end
                            end
                            mod if e i! continue end
                        end
                    end
                    ix b m __search_name let plain in
                        ix.buf@ strbuf_str str_copy let ka kn in
                            plain ix ka kn __search_stop? all not and and if
                                # nothing
                            elif plain ix ka kn __search_is_name? or if
                                # (a key's name, <Esc>, is a word; else as typed, for its capitals)
                                b c@ 60 == plain and if ix ka kn else ix b m end __search_add_term
                            else
                                0 let j in
                                    while 1 do
                                        ix b m j __search_next let s t in
                                            s 0 < if break end
                                            ix ix.buf@ strbuf_str __search_stop? all not and not if
                                                ix b s + t s - __search_add_term
                                            end
                                            t j!
                                        end
                                    end
                                end
                            end
                            ka kn str_free
                        end
                    end
                end
                e i!
            end
        end
    end
end

#__search_bits [* | n] -> [* | bits]
# The base 2 logarithm of n, in eighths.
word __search_bits
    0 let n b in
        n 0 <= if 0 ret end
        while n 2 >= n 1048576 < and do
            n 2 < if break end
            n 16 < if break end
            n 2 / n! b 8 + b!
        end
        # (n is 1 to 15: 2, 4 and 8 are 8, 16 and 24; between them in a line)
        n 8 >= if b 24 + n 8 - + ret end
        n 4 >= if b 16 + n 4 - 2 * + ret end
        n 2 >= if b 8 + n 2 - 4 * + ret end
        b
    end
end

#__search_field [* | place] -> [* | weight]
# What a word at the place counts, in hundredths.
word __search_field
    let f in
        f __SEARCH_NAME == if 100 ret end
        f __SEARCH_PART == if 55 ret end
        f __SEARCH_HEAD == if 22 ret end
        f __SEARCH_ALSO == if 75 ret end
        35
    end
end

#__search_gather [*, ix:SearchIndex, best, places | nt] -> [*]
# Goes through the places of each term's words: best has each entry's best
# value for each term, places its first few positions in the text (from 1).
word __search_gather
    let ix:SearchIndex best places nt in
        nt for ti in
            ix.terms@ ti da_get as SearchTerm let t:SearchTerm in
                0 t.matches@ da_len 2 / for mi in
                    t.matches@ mi 2 * 1 + da_get let q in
                        ix.words@ t.matches@ mi 2 * da_get da_get SearchWord.posts@ let at in
                            while at 0 >= do
                                ix.posts@ at da_get let post in
                                    post 36 shr post 32 shr 15 band post 0xffffffff band let e f p in
                                        q f __search_field *
                                        # (`:repeated` for `repeat`: less than a line that says repeat)
                                        f __SEARCH_NAME == q 100 < and t.len@ 5 >= and if 65 * 100 / end
                                        f __SEARCH_NAME == if p t.upper@ == t.len@ 3 <= and if 110 * 100 / end end
                                        f __SEARCH_TEXT == p 30 < and if 125 * 100 / end
                                        # (a word of a long text: lower)
                                        f __SEARCH_TEXT == if ix.entries@ e 2 * 1 + da_get 12 - 0 max 60 min let words in 120 * words 120 + / end end
                                        f __SEARCH_ALSO == if p 0 == if 120 elif p 24 < if 100 else 85 end * 100 / end
                                        let v in
                                            best e nt * ti + cells + let b in
                                                b @ 0 == if 1 + end
                                                v b @ > if b v ! end
                                            end
                                            f __SEARCH_TEXT == q 40 > and if
                                                places e nt * ti + __SEARCH_PLACES * cells + let pl in
                                                    0 while dup __SEARCH_PLACES < if pl over cells + @ 0 != else 0 end do 1 + end
                                                    dup __SEARCH_PLACES < if pl swap cells + p 1 + ! else
                                                        # (the places come from the last: the first ones are kept)
                                                        drop pl __SEARCH_PLACES 1 - cells + p 1 + !
                                                    end
                                                end
                                            end
                                        end
                                    end
                                end
                                ix.posts@ at 1 + da_get at!
                            end
                        end
                    end
                end
                # (how many entries have it)
                ix.entries@ da_len 2 / 1 + 16 * swap 1 max / __search_bits 32 - 8 max
                ix.stop@ t.text@ t.len@ smap_get drop nip 2 == if 6 / end t.weight!
            end
        end
    end
end

#__search_span [*, best, places | nt] -> [*, pos | span]
# Where an entry's terms are closest together in its text, and in how many
# bytes (a term in the names or the headings counts as at the start); its
# first term's place and 0 for one term.
word __search_span
    0 1000000 let best places nt pos span in
        nt for ti in
            __SEARCH_PLACES for k in
                places ti __SEARCH_PLACES * k + cells + @ let p in
                    p 0 == if break end
                    # the nearest place of each other term
                    p p let lo hi in
                        nt for tj in
                            tj ti != best tj cells + @ 0 > and if
                                1000000 1 let d at in
                                    __SEARCH_PLACES for m in
                                        places tj __SEARCH_PLACES * m + cells + @ let r in
                                            r 0 == if break end
                                            r p - abs d < if r p - abs d! r at! end
                                        end
                                    end
                                    at lo min lo!  at hi max hi!
                                end
                            end
                        end
                        hi lo - span < if hi lo - span! lo 1 - 0 max pos! end
                    end
                end
            end
        end
        span 1000000 == if 0 span! end
        pos span
    end
end

#__search_hit_cmp [*, a | b] -> [* | order]
# The higher score first, then the first entry.
word __search_hit_cmp
    @ as SearchHit swap @ as SearchHit let b:SearchHit a:SearchHit in
        b.score@ a.score@ - dup if ret end drop
        a.entry@ b.entry@ -
    end
end

#search_sort [* | ix:SearchIndex] -> [*]
# Puts the hits in the order of their scores again, after the program changed
# some (h.score!).
word search_sort
    SearchIndex.hits@ let hits in hits da_data hits da_len 8 q( __search_hit_cmp ) sort_records end
end

#__search_rank [*, ix:SearchIndex, best, places | nt] -> [*]
# The entries that have some of the terms made hits, the best first.
word __search_rank
    0 let ix:SearchIndex best places nt all in
        nt for ti in ix.terms@ ti da_get SearchTerm.weight@ all + all! end
        ix.entries@ da_len 2 / for e in
            best e nt * cells + 0 0 0 let row sum have count in
                nt for ti in
                    row ti cells + @ let v in
                        v if
                            ix.terms@ ti da_get SearchTerm.weight@ let w in
                                v w * sum + sum!  w have + have!  count 1 + count!
                            end
                        end
                    end
                end
                count if
                    row places e nt * __SEARCH_PLACES * cells + nt __search_span let pos span in
                        # (few of the terms: much lower; close together: higher)
                        sum have * all / have * all /
                        count 1 > if 100 span 100 < if 100 span - 2 / else 0 end + * 100 / end
                        ix.entries@ e 2 * da_get * 100 /
                        let score in
                            SearchHit.size halloc as SearchHit let h:SearchHit in
                                e h.entry!  score h.score!  pos h.pos!
                                ix.hits@ h da_push ix.hits!
                            end
                            count nt == if ix ix.full@ 1 + SearchIndex.full! end
                        end
                    end
                end
            end
        end
        ix search_sort
    end
end

#__search_mark_words [* | ix:SearchIndex] -> [*]
# ix.marked@: which words the terms matched, and how much of each.
word __search_mark_words
    let ix:SearchIndex in
        ix.words@ da_len for i in ix.marked@ 0 da_push ix.marked! end
        ix.terms@ da_len for ti in
            ix.terms@ ti da_get as SearchTerm let t:SearchTerm in
                t.matches@ da_len 2 / for mi in
                    t.matches@ mi 2 * da_get t.matches@ mi 2 * 1 + da_get let wi q in
                        ix.words@ wi da_get as SearchWord let w:SearchWord in
                            q 30 < if 0
                            elif w.text@ w.len@ t.text@ t.len@ starts_with? w.len@ t.len@ > and if t.len@
                            else -1 end
                            ix.marked@ wi da_get let part had in
                                part 0 < had 0 < or if ix.marked@ -1 wi da_set else ix.marked@ part had max wi da_set end
                            end
                        end
                    end
                end
            end
        end
    end
end

#__search_zeros [* | bytes] -> [* | addr]
# A block of zeros.
word __search_zeros dup halloc let n p in p n 0 memset p end end

#search_find [*, ix:SearchIndex, query | query_len] -> [* | hits:int]
# Searches: how many entries were found (search_hit has them, the best
# first).  ix.full@ is how many of them have every word of the query.
word search_find
    let ix:SearchIndex a n in
        ix __search_forget
        ix a n 0 __search_parse
        ix.terms@ da_len 0 == if ix a n 1 __search_parse end
        # the terms that nothing has: mistakes, or left out
        0 let i in
            while i ix.terms@ da_len < do
                ix.terms@ i da_get as SearchTerm let t:SearchTerm in
                    t.matches@ da_len 0 == if ix t __search_fix end
                    t.matches@ da_len 0 == if
                        t.text@ t.len@ str_free t.matches@ da_free t hfree
                        ix.terms@ i da_remove drop ix.terms!
                    else
                        i 1 + i!
                    end
                end
            end
        end
        ix.terms@ da_len let nt in
            nt 0 == if 0 ret end
            # (only `show` left of `show whitespace`: what it finds is no answer)
            ix.unknown@ strlist_len if
                1 nt for i in ix.terms@ i da_get as SearchTerm let t:SearchTerm in ix.stop@ t.text@ t.len@ smap_get drop nip 2 == and end end
                if 0 ret end
            end
            ix.entries@ da_len 2 / nt * let cellsn in
                cellsn cells __search_zeros  cellsn __SEARCH_PLACES * cells __search_zeros
                let best places in
                    ix best places nt __search_gather
                    ix best places nt __search_rank
                    best hfree places hfree
                end
            end
        end
        ix __search_mark_words
        ix.hits@ da_len
    end
end

#search_hit [*, ix:SearchIndex | i:int] -> [* | h:SearchHit]
# The last search's hit i, from 0 (it goes with the next search).
word search_hit swap SearchIndex.hits@ swap da_get as SearchHit end

#search_marks [*, ix:SearchIndex, pairs:ptr, text | text_len] -> [* | pairs:ptr]
# What of the text the last search matched: the start and the end of each
# part pushed on the dyn_arr.  The text need not be one of the index's.
word search_marks
    0 let ix:SearchIndex pairs a n i in
        ix.marked@ da_len 0 == if pairs ret end
        while i n < do
            a i + c@ 32 <= if i 1 + i! continue end
            a n i __search_item let e in
                # a name as a whole, else its words
                ix a i + e i - __search_name drop
                ix.map@ ix.buf@ strbuf_str smap_get rot drop if ix.marked@ swap da_get else drop 0 end let m in
                    m if
                        pairs i da_push m 0 < if e else i m + end da_push pairs!
                    else
                        i let j in
                            while 1 do
                                ix a e j __search_next let s t in
                                    s 0 < if break end
                                    ix.map@ ix.buf@ strbuf_str smap_get rot drop if ix.marked@ swap da_get else drop 0 end let k in
                                        k if pairs s da_push k 0 < if t else s k + end da_push pairs! end
                                    end
                                    t j!
                                end
                            end
                        end
                    end
                end
                e i!
            end
        end
        pairs
    end
end
