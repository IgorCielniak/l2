# wordfreq - count the words of a text and print the most frequent ones
#
#   ./build/l2c examples/wordfreq.sl -o wordfreq
#   ./wordfreq < some.txt          # the 10 most frequent words
#   ./wordfreq 25 < some.txt       # the 25 most frequent
#
# A word is a run of letters (an apostrophe inside one, as in "don't", is
# kept); case is ignored.  Each distinct word is interned (intern.sl gives
# it a small integer id, counting up from 0), so the counts live in a
# growable array indexed by id.  The ranking is a sorted map (a skip list,
# sortedmap.sl) whose keys are the ids, ordered by a comparison word of our
# own: the higher count first, and words with equal counts alphabetically.

import stdlib.sl
import bufio.sl
import str.sl
import intern.sl
import dyn_arr.sl
import sortedmap.sl
import fmt.sl
import gvars.sl

const DEFAULT_TOP 10
const MAX_WORD 64          # longer words are cut to this many bytes

global words               # the intern table: word <-> id
global counts              # dyn_arr.sl array: counts[id]
global total               # every word seen, repeats included
sized_global word_buf 64   # the word being read (MAX_WORD bytes)
global word_len

#count_word [*] -> [*]
# Counts the word in word_buf (if there is one) and empties the buffer.
word count_word
    word_len @ 0 == if ret end
    words @ word_buf word_len @ intern nip       # id
    dup counts @ arr_len == if
        drop counts @ 1 arr_push counts swap !   # a new word: its count is 1
    else
        counts @ over dyn_arr_get 1 +            # id count+1
        counts @ swap rot dyn_arr_set
    end
    total total @ 1 + !
    word_len 0 !
end

#word_byte? [* | byte] -> [* | flag]
# Whether the byte continues a word: a letter, or an apostrophe after one.
word word_byte?
    dup is_alpha? if drop 1 ret end
    '\'' == word_len @ 0 > and
end

#add_byte [* | byte] -> [*]
# Appends the byte, lowercased, to the word (dropping it when it is full).
word add_byte
    word_len @ MAX_WORD < if
        char_lower word_buf word_len @ + swap c!
        word_len word_len @ 1 + !
    else
        drop
    end
end

#read_words [*] -> [*]
# Reads standard input to its end, counting each word.
word read_words
    0 65536 br_new
    begin
        dup br_getc
        dup -1 == if drop break end
        dup word_byte? if add_byte else drop count_word end
    again
    count_word
    br_free
end

#by_rank [*, id_a | id_b] -> [* | order]
# The ranking: negative when word a comes first.  More frequent words come
# first; equal counts go by the words' bytes.
word by_rank
    dup counts @ swap dyn_arr_get            # a b count_b
    counts @ 3 pick dyn_arr_get -            # a b count_b-count_a
    dup 0 != if nip nip ret end
    drop
    with a b in
        words @ a @ intern_str words @ b @ intern_str strcmp
    end
end

#print_top [* | n] -> [*]
# Prints the n best ranked words with their counts.
word print_top
    &by_rank sm_new_cmp                      # n map
    0 while dup counts @ arr_len < do        # every id, ranked as it goes in
        swap over 0 sm_set swap 1 +
    end drop
    dup sm_first                             # n map node
    rot for
        dup 0 == if break end
        dup sm_node_key                      # node id
        words @ over intern_str              # node id word
        rot counts @ swap dyn_arr_get        # node word count
        "%-12s %4d\n" printf
        sm_node_next
    end
    drop sm_free
end

#top_n [*] -> [* | n]
# How many words to print: the first argument, else DEFAULT_TOP.
word top_n
    argc 2 < if DEFAULT_TOP ret end
    1 argv@ dup strlen toint? if else drop DEFAULT_TOP end
end

word main
    intern_new words swap !
    8 arr_new counts swap !

    read_words
    total @ counts @ arr_len "%d words, %d distinct\n\n" printf
    top_n print_top

    counts @ dyn_arr_free
    words @ intern_free
    0
end
