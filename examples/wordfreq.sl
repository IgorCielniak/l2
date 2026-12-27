# wordfreq - count the words of a text and print the most frequent ones
#
#   l2 run examples/wordfreq.sl < some.txt          # the 10 most frequent words
#   l2 run examples/wordfreq.sl 25 < some.txt       # the 25 most frequent
#
# A word is a run of letters (an apostrophe after the first one, as in "don't",
# is kept); case is ignored.  Each distinct word gets a small number, counting
# up from 0 (intern.sl), so the counts are an array with a place for each
# number.  The ranking sorts the numbers with a comparison of our own: the
# higher count first, and words with equal counts alphabetically.
#
# docs/projects/wordfreq.md builds this program step by step.

import stdlib.sl
import bufio.sl
import dyn_arr.sl
import fmt.sl
import intern.sl
import str.sl

const DEFAULT_TOP 10

# The words seen so far and how often each came.
struct Freq
    field words ptr         # an intern table: each word has a number, from 0
    field counts ptr        # a dyn_arr: how often the word of that number came
    field total int         # all words, repeats included
end

#freq_new [*] -> [* | f:Freq]
word freq_new
    Freq.size halloc
    let f:Freq in
        intern_new f.words!
        8 da_new f.counts!
        0 f.total!
        f
    end
end

#freq_free [* | f:Freq] -> [*]
word freq_free
    let f:Freq in
        f.words@ intern_free
        f.counts@ da_free
        f hfree
    end
end

#word_byte? [* | c:int] -> [* | flag:flag]
# A word goes on with a letter or an apostrophe.
word word_byte? dup is_alpha? swap '\'' == or end

#word_end [*, line:ptr, len:int | at:int] -> [* | stop:int]
# Where the word ends that begins at AT: AT itself when no letter is there.
word word_end
    let line:str at in
        at line.len < if line.ptr at + u8@ is_alpha? else 0 end not if at ret end
        while at line.len < if line.ptr at + u8@ word_byte? else 0 end do at 1 + at! end
        at
    end
end

#count_word [*, f:Freq, name:ptr | len:int] -> [*]
# The word came once more, in whatever case.
word count_word
    to_lower
    let f:Freq name:str in
        f.words@ name intern nip
        let id in
            id f.counts@ da_len == if f.counts@ 0 da_push f.counts! end
            f.counts@ id over id da_get 1 + da_set_at
        end
        f.total@ 1 + f.total!
        name str_free
    end
end

#count_line [*, f:Freq, line:ptr | len:int] -> [*]
# Counts each word of the line.
word count_line
    0
    let f:Freq line:str at in
        while at line.len < do
            line at word_end
            let stop in
                stop at > if
                    f line.ptr at + stop at - count_word
                    stop at!
                else
                    at 1 + at!
                end
            end
        end
    end
end

#count_all [*, f:Freq | fd:Fd] -> [*]
# Counts the words of all lines there are to read.
word count_all
    65536 br_new
    let f:Freq reader in
        while reader br_line do f -rot count_line end
        2drop
        reader br_free
    end
end

#before? [*, a:int, b:int | f:Freq] -> [* | order:int]
# The ranking of two words by their numbers: below 0 when A comes first.  The
# more frequent one does, and of two alike the one first in the alphabet.
word before?
    let a b f:Freq in
        f.counts@ b da_get f.counts@ a da_get -
        dup 0 != if ret end
        drop
        f.words@ a intern_str f.words@ b intern_str strcmp
    end
end

#ranked [* | f:Freq] -> [* | ids:ptr]
# The numbers of all words, the best first (a dyn_arr; free it with da_free).
word ranked
    let f:Freq in
        f.counts@ da_len
        dup da_new
        let n ids in
            n for i in ids i da_push ids! end
            q( f | f @ before? )
            let order in ids order da_sort_by order qfree end
        end
    end
end

#print_top [*, f:Freq | n:int] -> [*]
# The N best words with their counts, a line each.
word print_top
    let f:Freq n in
        f ranked
        let ids in
            n ids da_len min for i in
                ids i da_get
                let id in f.words@ id intern_str f.counts@ id da_get "%-12s %4d\n" printf end
            end
            ids da_free
        end
    end
end

#top_n [*] -> [* | n:int]
# How many words to print: the first argument, else DEFAULT_TOP.
word top_n
    argc 2 < if DEFAULT_TOP ret end
    1 arg parse_int not if drop DEFAULT_TOP end
end

word main
    freq_new
    let f:Freq in
        f 0 count_all
        f.total@ f.counts@ da_len "%d words, %d distinct\n\n" printf
        f top_n print_top
        f freq_free
    end
    0
end
