import ../../stdlib/stdlib.sl
import ../../stdlib/regex.sl

# regex_search_pieces and regex_search_chunks give the match, and every group of it, that the
# contiguous search gives, for the text split at every pair of borders (so into one, two or
# three chunks, empty ones too) and searched from every start.  Prints each pattern with how
# many of its searches differed.

global g_text
global g_tlen
global g_cut1
global g_cut2
global g_pieces
global g_a
global g_b
global g_bad

# The chunks of the text cut at g_cut1 and g_cut2 (address 0 past them).
[* | i:int] -> [*, addr:ptr | len:int]
word chunk_reader
    let i in
        i 0 == if g_text @ g_cut1 @ ret end
        i 1 == if g_text @ g_cut1 @ + g_cut2 @ g_cut1 @ - ret end
        i 2 == if g_text @ g_cut2 @ + g_tlen @ g_cut2 @ - ret end
        0 0
    end
end

# g_pieces: the three chunks as (address, length) pairs.
[*] -> [*]
word fill_pieces
    g_pieces @
    let p in
        p g_text @ !  p 8 + g_cut1 @ !
        p 16 + g_text @ g_cut1 @ + !  p 24 + g_cut2 @ g_cut1 @ - !
        p 32 + g_text @ g_cut2 @ + !  p 40 + g_tlen @ g_cut2 @ - !
    end
end

# The found flag, then each group's start and end, into dst.
[*, re:ptr, dst:ptr | found:bool] -> [*]
word snap
    let re dst found in
        dst found !
        found if
            0 let g_ in
                while g_ re regex_groups < do
                    re g_ regex_group
                    let s e in
                        dst 8 g_ 16 * + + s !
                        dst 16 g_ 16 * + + e !
                    end
                    1 g_+!
                end
            end
        end
    end
end

# 1 when the two snapshots differ.
[* | re:ptr] -> [* | n:int]
word differ
    regex_groups 2 * 1 + let n in
        0 let i in
            while i n < do
                g_a @ i 8 * + @ g_b @ i 8 * + @ != if 1 ret end
                1 i+!
            end
        end
        0
    end
end

# Every split of the text, searched from `from`.
[*, re:ptr | from:int] -> [*]
word one
    let re from in
        re g_text @ g_tlen @ from regex_search_from
        re g_a @ rot snap
        0 0 let c1 c2 in
            while c1 g_tlen @ <= do
                c1 g_cut1!
                c1 c2!
                while c2 g_tlen @ <= do
                    c2 g_cut2!
                    fill_pieces
                    re g_pieces @ 3 from regex_search_pieces
                    re g_b @ rot snap
                    re differ g_bad+!
                    re q( chunk_reader ) from regex_search_chunks
                    re g_b @ rot snap
                    re differ g_bad+!
                    1 c2+!
                end
                1 c1+!
            end
        end
    end
end

[*, pattern:ptr, pattern_len:int, text:ptr, text_len:int | flags:int] -> [*]
word t
    let p pn tx tn fl in
        tx g_text! tn g_tlen!
        0 g_bad!
        p pn fl regex_compile
        let re in
            re 0 == if "bad pattern: " write_buf p pn puts ret end
            0 let from in
                while from tn <= do
                    re from one
                    1 from+!
                end
            end
            p pn write_buf " differing: " write_buf g_bad @ puti cr
            re regex_free
        end
    end
end

word main
    48 halloc g_pieces!
    512 halloc g_a!
    512 halloc g_b!
    "^(\\w+)=(\\d+)$" "ab=12\nxy=7\n" REGEX_MULTILINE t
    "^ab" "ab=12" 0 t
    "\\d$" "x1\n" 0 t
    "\\bfoo\\b" "a foo b" 0 t
    "\\Boo" "foo boo" 0 t
    "(?<=a)b" "abab" 0 t
    "(?<!a)b" "abbb" 0 t
    "(?<=ab)c(?=d)" "abcdabcd" 0 t
    "(a+)b\\1" "xaabaa aba" 0 t
    "(\\w)\\1" "hello bookkeeper" 0 t
    "(?i)(ab)\\1" "xABab" 0 t
    "x[0-9]+" "aaax12bbx3" 0 t
    "[xyz]+q" "..xyzq.zq" 0 t
    "[xyz]+q" "xyzxyz.yzqzz" 0 t
    "([xyz]+)(q|\\d+)$" "xyq.zz12 yzx3" 0 t
    "(foo|bar)baz" "..foobaz barbaz" 0 t
    "^b" "a\nb\nc" REGEX_MULTILINE t
    "a$" "a\na\n" REGEX_MULTILINE t
    "\\Aab\\Z" "ab" 0 t
    "a.c" "a\nc abc" REGEX_DOTALL t
    "(a)|(b)" "xb" 0 t
    "" "ab" 0 t
    "q" "" 0 t
    0
end
