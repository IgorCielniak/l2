# tools/lev/patterns - patterns as vim writes them (a part of tools/lev/main.sl).

#
# / ? :s :g and the like take vim's patterns, 'magic' as vim's default:
# \( \) \| \+ \? \= \{n,m} \{-} \< \> and the classes \a \l \u \x \h ...;
# \v very magic (the operators without backslashes), \m, \M nomagic, \V
# very nomagic; \c \C the case ignored, not.  vre turns one into the regex
# syntax of regex.sl (Python's).

global g_vre_err                # 1 when the last translation failed (\zs \ze)

global g_vre_wide               # 1 when the pattern has characters past ASCII

# \< (60) and \> (62): a word's start and end.  (regex.sl's \b, which it is
# quick at, knows the letters of ASCII only.)
[* | c:int] -> [*, addr:ptr | len:int]
word vre-edge
    g_vre_wide @ not if drop "\\b" ret end
    60 == if "(?<![\\w\\x80-\\xff])(?=[\\w\\x80-\\xff])" else "(?<=[\\w\\x80-\\xff])(?![\\w\\x80-\\xff])" end
end

# What \c is as a regex: a class or a boundary (0 0 for none).
[* | c:int] -> [*, addr:ptr|0 | len:int]
word vre-class
    dup is? [115 | 83 | 100 | 68 | 119 | 87] if
        drop 0 0 ret
    end
    dup 97 == if drop "[A-Za-z]" ret end
    dup 65 == if drop "[^A-Za-z]" ret end
    dup 108 == if drop "[a-z]" ret end
    dup 76 == if drop "[^a-z]" ret end
    dup 117 == if drop "[A-Z]" ret end
    dup 85 == if drop "[^A-Z]" ret end
    dup 120 == if drop "[0-9A-Fa-f]" ret end
    dup 88 == if drop "[^0-9A-Fa-f]" ret end
    dup 104 == if drop "[A-Za-z_]" ret end
    dup 72 == if drop "[^A-Za-z_]" ret end
    dup 111 == if drop "[0-7]" ret end
    dup 79 == if drop "[^0-7]" ret end
    dup is? [105 | 107] if drop "\\w" ret end
    dup 102 == if drop "[\\w./~+-]" ret end
    dup 112 == if drop "[ -~]" ret end
    dup is? [60 | 62] if vre-edge ret end
    dup 110 == if drop "\\n" ret end
    dup 116 == if drop "\\t" ret end
    dup 101 == if drop "\\x1b" ret end
    dup 114 == if drop "\\r" ret end
    drop 0 0
end

# The byte as itself (a backslash before the regex's operators).
[*, sb:ptr | c:int] -> [* | sb:ptr]
word vre-lit
    let sb c in
        "\\.^$|?*+()[]{}" c index_of_byte 0 >= if sb 92 strbuf_append_char drop end
        sb c strbuf_append_char
    end
end

# A [:name:] class's bytes, for inside a set (0 0 for a name not known).
[*, addr:ptr | len:int] -> [*, addr:ptr|0 | len:int]
word vre-posix
    let a n in
        a n "[:alpha:]" streq if "A-Za-z" ret end
        a n "[:digit:]" streq if "0-9" ret end
        a n "[:alnum:]" streq if "A-Za-z0-9" ret end
        a n "[:upper:]" streq if "A-Z" ret end
        a n "[:lower:]" streq if "a-z" ret end
        a n "[:space:]" streq if " \\t\\n\\r\\f\\v" ret end
        a n "[:blank:]" streq if " \\t" ret end
        a n "[:xdigit:]" streq if "0-9A-Fa-f" ret end
        a n "[:punct:]" streq if "!-/:-@\\[-`{-~" ret end
        0 0
    end
end

# The set [...] at i copied (its [:name:] classes as bytes); where it
# ends.  -1 when it does not end: the [ is a byte then.
[*, sb:ptr, addr:ptr, len:int | i:int] -> [* | i:int]
word vre-set
    let sb a n i in
        i 1 +
        dup n < if a over + u8@ 94 == if 1 + end end
        dup n < if a over + u8@ 93 == if 1 + end end
        begin
            dup n >= if drop -1 ret end
            a over + u8@
            dup 93 == if drop break end
            dup 92 == if drop 2 + continue end
            91 == if
                dup 1 + n < and-if a over + 1 + u8@ 58 == end if
                    # ([:name:]: to its :])
                    dup 2 +
                    while dup 1 + n < and-if a over + u8@ 58 != a 2 pick + 1 + u8@ 93 != or end do 1 + end
                    nip 2 +
                    continue
                end
            end
            1 +
        again
        let e in
            sb 91 strbuf_append_char drop
            i 1 +
            while dup e < do
                a over + u8@ 91 == and-if dup 1 + e < and-if a over + 1 + u8@ 58 == end end if
                    dup 2 +
                    while dup 1 + e < and-if a over + u8@ 58 != a 2 pick + 1 + u8@ 93 != or end do 1 + end
                    2 +
                    let s t in
                        a s + t s - vre-posix
                        dup if sb -rot strbuf_append drop else 2drop sb a s + t s - strbuf_append drop end
                        t
                    end
                    continue
                end
                a over + u8@ sb swap strbuf_append_char drop
                1 +
            end
            drop
            sb 93 strbuf_append_char drop
            e 1 +
        end
    end
end

# A count {n,m} from i (after its {; \} or } ends it), as a regex's: {-...}
# the fewest, {} any number.  -1 when it does not end.
[*, sb:ptr, addr:ptr, len:int, i:int | lazy_ok:int] -> [* | i:int]
word vre-count
    drop
    let sb a n i in
        0 i
        begin
            dup n >= if 2drop -1 ret end
            a over + u8@ 125 == if break end
            a over + u8@ 92 == if dup 1 + n < and-if a over + 1 + u8@ 125 == end if break end end
            1 +
        again
        let lazy e in
            i e < and-if a i + u8@ 45 == end if 1 lazy! 1 i+! end
            e i == if
                sb 42 strbuf_append_char drop
            else
                sb 123 strbuf_append_char a i + e i - strbuf_append 125 strbuf_append_char drop
            end
            lazy if sb 63 strbuf_append_char drop end
            a e + u8@ 92 == if e 2 + else e 1 + end
        end
    end
end

# Whether c is one of the operators very magic writes bare and magic with
# a backslash.
[* | c:int] -> [* | bool]
word vre-op? "()|+?=" rot index_of_byte 0 >= end

# The vim pattern as a regex (a new string); icase 1 for \c, 2 for \C, 0
# for neither.  0 0 0 and g_vre_err set for a pattern it cannot take.
[*, addr:ptr | len:int] -> [*, addr:ptr|0, len:int | icase:int]
word vre
    0 g_vre_err! 0 g_vre_wide!
    let a n in
        n for i in a i + u8@ 128 >= if 1 g_vre_wide! end end
        n 2 * 16 + strbuf_new 2 0 0
        let sb m ic i in
            begin
                i n >= if break end
                a i + u8@
                let c in
                    # (a set: [ in magic and very magic, \[ in the others)
                    c 91 == m 2 >= and if
                        sb a n i vre-set dup 0 >= if i! continue end drop
                        sb 91 vre-lit drop 1 i+! continue
                    end
                    c 92 == i 1 + n < and if
                        a i + 1 + u8@
                        let e in
                            2 i+!
                            e 99 == if 1 ic! continue end
                            e 67 == if 2 ic! continue end
                            e 118 == if 3 m! continue end
                            e 109 == if 2 m! continue end
                            e 77 == if 1 m! continue end
                            e 86 == if 0 m! continue end
                            e 122 == if
                                sb strbuf_free 1 g_vre_err!
                                0 0 0 ret
                            end
                            e 91 == m 2 < and if
                                -1 i+!
                                sb a n i vre-set dup 0 >= if i! continue end drop
                                1 i+! sb 91 vre-lit drop continue
                            end
                            e 37 == if
                                i n < and-if a i + u8@ 40 == end if
                                    sb "(?:" strbuf_append drop 1 i+! continue
                                end
                                sb 37 vre-lit drop continue
                            end
                            m 2 < e is? [46 | 42] and if sb e strbuf_append_char drop continue end
                            e 123 == m 3 < and if
                                sb a n i 1 vre-count dup 0 < if drop sb 123 vre-lit drop else i! end
                                continue
                            end
                            e vre-op? m 3 < and if
                                e 61 == if sb 63 strbuf_append_char drop else sb e strbuf_append_char drop end
                                continue
                            end
                            e is? [49..57] if sb 92 strbuf_append_char e strbuf_append_char drop continue end
                            e vre-class dup if sb -rot strbuf_append drop continue end 2drop
                            e is? [115 | 83 | 100 | 68 | 119 | 87] if
                                sb 92 strbuf_append_char e strbuf_append_char drop continue
                            end
                            sb e vre-lit drop
                        end
                        continue
                    end
                    1 i+!
                    # (very magic: the operators bare, < > the word's edges)
                    m 3 == if
                        c 123 == if
                            sb a n i 1 vre-count dup 0 < if drop sb 123 vre-lit drop else i! end
                            continue
                        end
                        c 61 == if sb 63 strbuf_append_char drop continue end
                        c is? [60 | 62] if sb c vre-edge strbuf_append drop continue end
                        c 37 == i n < and if a i + u8@ 40 == if sb "(?:" strbuf_append drop 1 i+! continue end end
                        c 36 == if sb vre-eol drop continue end
                        c vre-op? c 46 == or c 42 == or c 94 == or if sb c strbuf_append_char drop continue end
                        sb c vre-lit drop continue
                    end
                    # (magic: . * ^ $ as themselves; nomagic: ^ $ only;
                    # very nomagic: ^ at the start and $ at the end)
                    c 94 == m 0 > i 1 == or and if sb 94 strbuf_append_char drop continue end
                    c 36 == m 0 > i n == or and if sb vre-eol drop continue end
                    c is? [46 | 42] m 2 >= and if sb c strbuf_append_char drop continue end
                    sb c vre-lit drop
                end
            again
            sb strbuf_detach ic
        end
    end
end

# The vim pattern compiled (0: pat-error says why).
[*, addr:ptr, len:int | flags:int] -> [* | re:ptr|0]
word vre-compile
    let a n f in
        a n vre
        let ra rn ic in
            g_vre_err @ if ra rn str_free 0 ret end
            ic 1 == if f REGEX_ICASE bor f! end
            ic 2 == if f REGEX_ICASE bnot band f! end
            ra rn f regex_compile
            ra rn str_free
        end
    end
end

# Why the last pattern did not compile.
[*] -> [*, addr:ptr | len:int]
word pat-error
    g_vre_err @ if "\\zs and \\ze are not supported" ret end
    regex_error
end

# How a search's pattern is compiled: ^ and $ at each line; case ignored
# with ignorecase, but for a pattern with a capital in it with smartcase.
[*, addr:ptr | len:int] -> [* | flags:int]
word search-flags
    let a n in
        REGEX_MULTILINE
        g_ic @ if
            0 n for j in j a swap + u8@ is? [65..90] or end
            g_scs @ and not if REGEX_ICASE bor end
        end
    end
end

# The last match on the line (the text the buffer's) starting before
# limit; -1 for none.  Only the line is searched (and its newline).
[*, re:ptr, text:ptr, text_len:int, line:int | limit:int] -> [* | pos:int]
word line-last-match
    let re t tn l lim in
        l lstart l lend 1 + tn min -1
        let from le best in
            begin
                from le > if break end
                re t le from regex_search_from not if break end
                re 0 regex_group
                let ms me in
                    ms lim >= ms l lend > or if break end
                    ms best! me ms 1 + max from!
                end
            again
            best
        end
    end
end

# The match before pos, line by line back from its line, round the start
# to the last of all (wrapped 1); -1 for none.
[*, re:ptr | pos:int] -> [*, pos:int | wrapped:int]
word search-back
    clarge? if large-search-back ret end
    ctb tb_text
    let re p t tn in
        p line-of
        let pl in
            pl 1 + for j in
                j pl swap -
                let l in
                    re t tn l l pl == if p else 1 62 shl end line-last-match
                    dup 0 >= if t tn str_free 0 ret end drop
                end
            end
            nlines pl - for j in
                j nlines 1 - swap -
                let l in
                    re t tn l 1 62 shl line-last-match
                    dup 0 >= if t tn str_free 1 ret end drop
                end
            end
        end
        t tn str_free -1 0
    end
end

# The next match of the last search from pos (forward: after it; back:
# before it), round the end; -1 for none.
[*, pos:int | dir:int] -> [* | pos:int]
word search-from
    let p d in
        g_search @ strbuf_len 0 == if "no search yet" say-err -1 ret end
        1 g_hls_on!
        g_search @ strbuf_str 2dup search-flags vre-compile
        dup 0 == if drop pat-error say-err -1 ret end
        let re in
            d 0 > if
                ctb p 1 + tlen min re tb_regex_find drop
                dup 0 < if drop ctb 0 p 1 + re tb_regex_find_to drop dup 0 >= if "search hit BOTTOM, continuing at TOP" say end end
            else
                re p search-back if "search hit TOP, continuing at BOTTOM" say end
            end
            re regex_free
            dup 0 < big-stopped? not and if
                cbuf hx-bytes? if "not in the bytes shown (no others are searched): " else "pattern not found: " end
                g_search @ strbuf_str str_cat say-err-str
            end
        end
    end
end

# n (0) and N (1).
[* | reverse:int] -> [* | pos:int]
word m-search-next
    g_sdir @ swap if neg end cpos
    let d p in
        count1 for
            p 0 >= if p d search-from p! end
        end
        p
    end
end

# / (1) and ? (-1): the command line, then the search.
[* | dir:int] -> [* | pos:int]
word m-search
    g_cmdkind over 0 > if 47 else 63 end !
    g_sdir!
    g_is_pos cpos !
    g_cmd @ "" tui_input_set
    g_mode @ g_charq_arg!
    g_mode M_CMD !
    -2
end

# The word at the cursor, a new string ("" for none).
[*] -> [*, addr:ptr | len:int]
word word-under
    near-text
    let a n p in
        # (not on a word: the next one on the line)
        while p n < and-if a p cls-at 1 != a p + u8@ 10 != and end do 1 p+! end
        p n < and-if a p cls-at 1 == end not if a n str_free "" str_copy ret end
        p p
        let s e in
            while s 0 > and-if a s 1 - cls-at 1 == end do -1 s+! end
            while e n < and-if a e cls-at 1 == end do 1 e+! end
            a s + e s - str_copy
        end
        a n str_free
    end
end

# The text as a vim pattern matching it, a new string.
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word regex-quote
    let a n in
        n 2 * strbuf_new
        n for j in
            j a swap + u8@
            dup "\\.^$*[]~/" rot index_of_byte 0 >= if swap 92 strbuf_append_char swap end
            strbuf_append_char
        end
        strbuf_detach
    end
end

# * (1) and # (-1): the word at the cursor searched as a word.
[* | dir:int] -> [* | pos:int]
word m-star
    word-under
    let d a n in
        n 0 == if a n str_free "no word under the cursor" say-err -1 ret end
        a n regex-quote
        let qa qn in
            g_search @ strbuf_reset "\\<" strbuf_append qa qn strbuf_append "\\>" strbuf_append drop
            qa qn str_free
        end
        a n str_free
        g_sdir d !
        0 m-search-next
    end
end

# Where the mark a-z of the buffer is, -1 for none.
[* | char:int] -> [* | pos:any]
word mark-of
    # ('' and ``: before the last jump)
    dup is? [39 | 96] if drop ctx-mark ret end
    # ('< and '>: the last selection's start and end)
    dup is? [60 | 62] if
        cbuf Buf.marks@
        let c m in
            m 208 + @ 0 == if -1 ret end
            m 208 + @ tb_mark_pos m 216 + @ tb_mark_pos
            c 60 == if min else max end
        end
        ret
    end
    dup 97 < over 122 > or if drop -1 ret end
    97 - 8 * cbuf Buf.marks@ + @
    dup 0 == if drop -1 ret end
    tb_mark_pos
end

# The character after ' or `: to the mark (its line's first non-blank
# for ').
[* | key:int] -> [*]
word mark-char
    mark-of
    dup 0 < if drop "mark not set" say-err reset-op ret end
    g_charq_arg @ 39 == if line-of first-nonblank g_mkind MK_LINE ! end
    motion-finish
end

# byte-class of the text's byte (a WORD's: 1 for any but space with gE).
[* | pos:int] -> [* | class:int]
word tb-cls ctb swap tb_byte byte-class dup 0 != g_big @ and if drop 1 end end

# ge and gE: back to the end of the word before (count times; an empty
# line is one).
[*] -> [* | pos:int]
word m-word-end-back
    near-start cpos
    let lo p in
    # (nowhere to go back to: no motion for an operator)
    p 0 == g_op @ and if 0 g_big! -1 ret end
    count1 for
            p lo <= if lo p! else
                p tlen < if p tb-cls else 0 end
                let c0 in
                    # (out of the word the cursor is in)
                    c0 if
                        while p lo > and-if p 1 - tb-cls c0 == end do -1 p+! end
                    end
                    p lo > if -1 p+! end
                    # (back over spaces, to an empty line at most)
                    begin
                        p lo <= if break end
                        p tb-cls 0 != if break end
                        p brk-len 0 > ctb p 1 - tb_byte 10 == and if break end
                        -1 p+!
                    again
                    # (a character's first byte)
                    while p 0 > and-if ctb p tb_byte 192 band 128 == end do -1 p+! end
                end
            end
    end
    p
    end
    0 g_big!
    g_mkind MK_INCL !
end

# '' and ``: where the cursor was before the last jump in the buffer (the
# latest place on the jump list on another line); -1 for none.
[*] -> [* | pos:any]
word ctx-mark
    jump-count for j in
        j jump-count 1 - swap - jump-at
        let b pos in
            b cbuf == if pos tlen min line-of cline != if pos tlen min ret end end
        end
    end
    -1
end

[* | how:int] -> [* | pos:int]
word m-mark g_charq_arg! g_charq &mark-char ! -2 end
