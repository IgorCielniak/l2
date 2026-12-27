# l2prof.sl: the profile report of a program built with --profile
# (`l2 prof`, tools/l2prof.sl)
#
#   args l2prof_run     # -> status; args: a string list, as l2prof's command line
#   program n samples n l2prof_load     # -> status; then l2prof_frame's words
#
# A program built with --profile writes, every millisecond of its CPU
# time, a sample to l2prof.out: the address it runs at and the return
# addresses of the words it is in (see the usage text below).  The report
# reads the program's code symbols with nm (and its source lines with
# addr2line, for --lines), and is the Python tool's (tools/l2prof.py) was:
# the same tables, the same order (words with as many samples as each
# other in the order they first come up), the same numbers.

import stdlib.sl
import str.sl
import strbuf.sl
import fs.sl
import smap.sl
import hashmap.sl
import float.sl
import dyn_arr.sl
import process.sl
import elf.sl
import chart.sl
import l2heap.sl

# The first cell of a profile with call chains ("L2PROF\0\2").
const __LP_MAGIC 0x0200464f5250324c
# That of an -O3 build's, whose code's lines are before the samples (a
# count, and an address and a key each: for the compiler's --profile-use).
const __LP_MAGIC_LINES 0x0300464f5250324c
# Why a sample's chain ends: at the program's start (or where its code
# returns to code outside it), and the walk's stops.
const __LP_COMPLETE 0

global __lp_out         # the report (a strbuf)
global __lp_names       # each name (a string list of copies); a name's id is its index
global __lp_ids         # name -> id
global __lp_saddr       # the code symbols' addresses, in order
global __lp_ssym        # their names (a string list)
global __lp_sid         # the id of each one's word name
global __lp_slide       # where the program ran, less where nm says
global __lp_flat        # every sample's words (ids), innermost first, one after the other
global __lp_addrs       # and where in each of them it was (a call's last byte)
global __lp_data        # l2prof.out's bytes
global __lp_off         # where each sample's words start in __lp_flat
global __lp_len         # how many words each sample has
global __lp_end         # why each sample's chain ends
global __lp_first       # each sample's address (where it ran)
global __lp_walked      # whether the samples have call chains
global __lp_base        # where the program loaded __l2_install_profiler (walked)
global __lp_self        # samples per name id taken in its own code
global __lp_incl        # samples per name id taken in it or its callees
global __lp_stamp       # per name id, the last sample counted for it (+1)
global __lp_count       # counts the comparators read (per id)
global __lp_kids        # the call tree: each node's children (a da, or 0)
global __lp_nname       # each node's name id
global __lp_ncount      # each node's samples
global __lp_child       # (node, name) -> node

#__lp_usage [*] -> [*, addr | len]
word __lp_usage
    "l2prof: the profile of an L2 program built with --profile.

    l2prof PROGRAM [SAMPLES]          the words the program spent its time in
                                      (SAMPLES: l2prof.out by default)
    options:
      --top N                         the N busiest words (default 20)
      --lines                         also the busiest source lines (a --debug build)
      --callers WORD                  the words WORD was called from, by the time
                                      spent in WORD and its callees (repeatable)
      --callees WORD                  the words WORD called, likewise (repeatable)
      --chains                        for each of the --top busiest words, its most
                                      common callers' chains (WORD <- CALLER <- ...)
      --depth N                       the callers --chains shows (default 4)
      --tree                          the call tree from main down, each word with
                                      the time spent in it and its callees
      --time                          when the busiest words ran: a row for each,
                                      darker where more of the time was its own
      --min PERCENT                   the least share of the samples --tree shows,
                                      and that --hot takes (default 1 for --tree,
                                      2 for --hot)
      --collapsed FILE                write the samples' call chains as collapsed
                                      stacks (root;...;word COUNT), the input of
                                      flame graph tools (flamegraph.pl, speedscope)
      --hot FILE                      write the words with at least --min percent of
                                      the samples to FILE, for --hot-words (profile-guided
                                      inlining)
    l2prof --heap PROGRAM [FILE]      what each line of a --heap-profile build
                                      allocated and did not free (l2prof --heap --help)

A program built with --profile writes, every millisecond of its CPU time, a
sample to l2prof.out in its working directory: the address it runs at and
the return addresses of the words it is in (the
compiler emits a table of how far rsp is from the return address at each
point of the code, and the profiler walks the stack with it, up to 64
words deep).  Each address is counted for the word whose code holds it
(inlined words count for the word they were inlined into); the runtime's
own code (_start, the stdlib's assembly) counts under its labels.  A
word's \"self\" time is the samples taken in its own code, its total time
those taken in it or in a word it called (each sample once, recursion or
not).  A chain the walk could not finish starts at \"[unknown]\" in --tree and
--collapsed (code whose frame is not known: a C function's, a coroutine's
switch), \"[deeper]\" (past the depth limit) or \"[other stack]\" (a thread's
or coroutine's own stack).  \"[outside]\" is code that is not the
program's: a C library's, or the kernel's that reads the clock.  A profile without a header holds the
addresses alone (no callers).  `l2 prof FILE [ARGS]` builds, runs and
reports in one go."
end

# ---------------------------------------------------------------------------
#  Output
# ---------------------------------------------------------------------------

#__lp_append [*, addr | len] -> [*]
# Text added to the report's line.
word __lp_append __lp_out @ -rot strbuf_append drop end

#__lp_put [*, addr | len] -> [*]
# The rest of a line of the report.
word __lp_put __lp_append __lp_out @ 10 strbuf_append_char drop end

#__lp_flush [*] -> [*]
# The report so far, on stdout.
word __lp_flush
    1 __lp_out @ strbuf_data __lp_out @ strbuf_len write_all ignore
    __lp_out @ 0 strbuf_truncate drop
end

#__lp_spaces [* | n] -> [*]
word __lp_spaces
    while dup 0 > do " " __lp_append 1 - end
    drop
end

#__lp_ulen [*, addr | len] -> [* | n]
# The characters in the UTF-8 text (its bytes but the continuation ones).
word __lp_ulen
    0 0
    with a n i c in
        while i @ n @ < do
            a @ i @ + u8@ 192 band 128 != if c c @ 1 + ! end
            i i @ 1 + !
        end
        c @
    end
end

#__lp_right [*, addr, len | width] -> [*]
# The text right-aligned in WIDTH characters.
word __lp_right
    let a n w in
        w a n __lp_ulen - __lp_spaces a n __lp_append
    end
end

#__lp_left [*, addr, len | width] -> [*]
# The text left-aligned in WIDTH characters.
word __lp_left
    let a n w in
        a n __lp_append w a n __lp_ulen - __lp_spaces
    end
end

#__lp_int [*, n | width] -> [*]
# The number right-aligned in WIDTH characters.
word __lp_int swap int>str rot __lp_right end

#__lp_pct [*, part:int, whole | prec] -> [*, addr | len]
# 100 * part / whole (0 for a whole of 0) with PREC digits after the point.
word __lp_pct
    let p w d in
        w 0 == if 0 int>float else p int>float 100 int>float f* w int>float f/ end
        d f>str_f
    end
end

#__lp_pctw [*, part, whole | width] -> [*]
# The share with 2 digits after the point, right-aligned in WIDTH.
word __lp_pctw
    let p w n in
        p w 2 __lp_pct n __lp_right
    end
end

#__lp_row [*, part, whole | count] -> [*]
# A row's "  12.34      123  " start: the share and the count.
word __lp_row
    let p w c in
        p w 6 __lp_pctw " " __lp_append c 8 __lp_int "  " __lp_append
    end
end

#__lp_name [* | id] -> [*, addr | len]
word __lp_name __lp_names @ swap strlist_get end

#__lp_say_err [*, addr | len] -> [*]
# A line on stderr (the report so far first on stdout).
word __lp_say_err __lp_flush eputs end

# ---------------------------------------------------------------------------
#  Names
# ---------------------------------------------------------------------------

#__lp_intern [*, addr | len] -> [* | id]
# The name's id (a new one, with a copy of it, the first time).
word __lp_intern
    let a n in
        __lp_ids @ a n smap_get if nip ret end
        2drop
        a n str_copy
        let ca cn in
            __lp_names @ strlist_len
            __lp_names @ ca cn strlist_push __lp_names!
            __lp_ids @ ca cn 3 pick smap_set __lp_ids!
        end
    end
end

# ---------------------------------------------------------------------------
#  The symbols and the samples
# ---------------------------------------------------------------------------

#__lp_symbols [*, program | program_len] -> [* | ok]
# The program's code symbols (nm -n), and the name id of each; 0 (the
# error said) when nm fails.
word __lp_symbols
    let pa pn in
        256 da_new __lp_saddr! strlist_new __lp_ssym! 256 da_new __lp_sid!
        "nm" cmd_new "-n" cmd_arg pa pn cmd_arg cmd_capture
        let oa on ea en code in
            code 0 != if
                "l2prof: cannot read the symbols of " pa pn str_cat ": " str_cat
                ea en trim str_cat __lp_say_err 0 ret
            end
            oa on lines 0
            with sl i in
                while i @ sl @ strlist_len < do
                    sl @ i @ strlist_get split_ws
                    let f in
                        f strlist_len 3 == if
                            f 1 strlist_get
                            let ta tn in
                                tn 1 == if
                                    ta u8@ 116 == ta u8@ 84 == or if
                                        f 2 strlist_get elf_word_symbol? if
                                            f 0 strlist_get parse_hex drop
                                            __lp_saddr @ swap da_push __lp_saddr!
                                            f 2 strlist_get str_copy
                                            let sa sn in
                                                __lp_ssym @ sa sn strlist_push __lp_ssym!
                                                # (past the program's code: a C library, the kernel's clock)
                                                sa sn "__l2_text_end" streq if "[outside]" str_copy else sa sn elf_word_name end 2dup __lp_intern -rot str_free
                                                __lp_sid @ swap da_push __lp_sid!
                                            end
                                        end
                                    end
                                end
                            end
                        end
                        f strlist_free
                    end
                    i i @ 1 + !
                end
                sl @ strlist_free
            end
        end
        1
    end
end

#__lp_find [* | address:int] -> [* | index]
# The index of the last symbol at or before the address, or -1.
word __lp_find
    __lp_saddr @ da_len 0
    with x hi lo in
        # (bisect_right, then one back)
        while lo @ hi @ < do
            lo @ hi @ + 2 /
            let mid in
                x @ __lp_saddr @ mid da_get < if hi mid ! else lo mid 1 + ! end
            end
        end
        lo @ 1 -
    end
end

#__lp_sym [* | index] -> [*, addr | len]
# The symbol at the index ("?" for -1).
word __lp_sym
    dup 0 < if drop "?" ret end
    __lp_ssym @ swap strlist_get
end

#__lp_id_of [* | index] -> [* | id]
# The name id of the symbol at the index.
word __lp_id_of
    dup 0 < if drop "?" __lp_intern ret end
    __lp_sid @ swap da_get
end

#__lp_same_word? [*, inner | outer] -> [* | flag]
# Whether OUTER (the caller in a chain) is wr_NAME and INNER w_NAME: the
# -O3 entry calling its register body, one word.
word __lp_same_word?
    let i o in
        i __lp_sym "w_" starts_with? not if 0 ret end
        o __lp_sym "wr_" starts_with? not if 0 ret end
        i __lp_sym 2 - swap 2 + swap o __lp_sym 3 - swap 3 + swap streq
    end
end

#__lp_add_chain [*, addr, n | end] -> [*]
# A sample: the N addresses at ADDR (where it ran, then the return
# addresses, the call the byte before each) as its words.
word __lp_add_chain
    let a n e in
        __lp_first @ a @ da_push __lp_first!
        __lp_end @ e da_push __lp_end!
        __lp_off @ __lp_flat @ da_len da_push __lp_off!
        0 -1 0
        with k prev count in
            while k @ n < do
                a k @ 8 * + @ k @ if 1 - end __lp_slide @ - __lp_find
                let idx in
                    k @ 0 > idx prev @ __lp_same_word? and not if
                        __lp_flat @ idx __lp_id_of da_push __lp_flat!
                        __lp_addrs @ a k @ 8 * + @ k @ if 1 - end da_push __lp_addrs!
                        count count @ 1 + !
                    end
                    prev idx !
                end
                k k @ 1 + !
            end
            __lp_len @ count @ da_push __lp_len!
        end
    end
end

#__lp_samples [*, addr | len] -> [* | at]
# The cell of the profile (LEN cells) its samples with call chains start at
# (0: it has none).
word __lp_samples
    let a n in
        n 3 < if 0 ret end
        a @ __LP_MAGIC == if 3 ret end
        a @ __LP_MAGIC_LINES != n 4 < or if 0 ret end
        a 24 + @ 2 * 4 +
    end
end

#__lp_header [*, addr | len] -> [*]
# Whether the profile (the bytes of l2prof.out) has call chains, and where
# the program it was taken of loaded __l2_install_profiler.
word __lp_header
    8 /
    let a n in
        a n __lp_samples 0 != __lp_walked!
        __lp_walked @ if __lp_base a 8 + @ ! end
    end
end

#__lp_peek [*, addr | len] -> [* | flag]
# Whether the profile holds a sample.
word __lp_peek
    8 /
    let a n in
        n 0 == if 0 ret end
        a @ __LP_MAGIC != a @ __LP_MAGIC_LINES != and if 1 ret end
        a n __lp_samples
        let at in
            at 0 == at n >= or if 0 ret end
            a at 8 * + u32@
            let m in
                m 0 != at 1 + m + n <= and
            end
        end
    end
end

#__lp_load [*, addr | len] -> [*]
# The samples in the profile (the bytes of l2prof.out): with call chains
# after the header, else an address a sample.
word __lp_load
    8 /
    let a n in
        __lp_walked @ not if
            0
            while dup n < do
                a over 8 * + 1 1 __lp_add_chain
                1 +
            end
            drop ret
        end
        a n __lp_samples
        with at in
            while at @ n < do
                a at @ 8 * + @
                let head in
                    head 4294967295 band
                    let m in
                        m 0 == at @ 1 + m + n > or if ret end
                        a at @ 1 + 8 * + m head 32 shr __lp_add_chain
                        at at @ 1 + m + !
                    end
                end
            end
        end
    end
end

#__lp_base_slide [*] -> [*]
# How far the program ran from where nm says (a position-independent
# program runs where it was loaded): from __l2_install_profiler's address.
word __lp_base_slide
    0 __lp_slide!
    __lp_walked @ not if ret end
    0
    while dup __lp_ssym @ strlist_len < do
        __lp_ssym @ over strlist_get "__l2_install_profiler" streq if
            __lp_base @ __lp_saddr @ rot da_get - __lp_slide! ret
        end
        1 +
    end
    drop
end

#__lp_read [*, program, program_len, samples | samples_len] -> [* | status]
# The profile's samples as words: 0, or 1 when it has none, 2 when the
# program's symbols cannot be read (said).
word __lp_read
    let pa pn sa sn in
        strlist_new __lp_names! 256 smap_new_borrowed __lp_ids!
        4096 da_new __lp_flat! 256 da_new __lp_off! 256 da_new __lp_len!
        256 da_new __lp_end! 256 da_new __lp_first! 4096 da_new __lp_addrs!
        sa sn file_read ignore
        let da dn in
            # (the symbols are read once the profile has samples: a
            # chain's addresses are kept until then)
            da dn __lp_peek not if da dn str_free 1 ret end
            pa pn __lp_symbols not if da dn str_free 2 ret end
            da dn __lp_header __lp_base_slide
            da dn __lp_load
            da __lp_data!
        end
        "(self)" __lp_intern drop "(root)" __lp_intern drop "[unknown]" __lp_intern drop
        "[deeper]" __lp_intern drop "[other stack]" __lp_intern drop "?" __lp_intern drop
        0
    end
end

# ---------------------------------------------------------------------------
#  The samples for another program (lev shows them beside the text)
# ---------------------------------------------------------------------------

#l2prof_load [*, program, program_len, samples | samples_len] -> [* | status]
# The profile read: 0, or 1 when it has no samples, 2 when the program's
# symbols cannot be read (said on stderr).  Its samples are asked for with
# the words below, until l2prof_free.
word l2prof_load
    4096 strbuf_new __lp_out!
    __lp_read
end

#l2prof_free [*] -> [*]
# What l2prof_load read given back.
word l2prof_free
    __lp_names @ if __lp_names @ strlist_free 0 __lp_names! end
    __lp_ids @ if __lp_ids @ smap_free 0 __lp_ids! end
    __lp_ssym @ if __lp_ssym @ strlist_free __lp_saddr @ da_free __lp_sid @ da_free 0 __lp_ssym! end
    __lp_flat @ if
        __lp_flat @ da_free __lp_off @ da_free __lp_len @ da_free __lp_end @ da_free __lp_first @ da_free __lp_addrs @ da_free
        0 __lp_flat!
    end
    __lp_data @ if __lp_data @ hfree 0 __lp_data! end
    __lp_out @ if __lp_out @ strbuf_free 0 __lp_out! end
end

#l2prof_samples [*] -> [* | n]
# How many samples there are, a millisecond of CPU time each.
word l2prof_samples __lp_nsamples end

#l2prof_frames [* | sample] -> [* | n]
# How many words the sample was in, each in the next one's.
word l2prof_frames __lp_len @ swap da_get end

#l2prof_frame [*, sample | k] -> [*, name, name_len | key]
# The k-th of them (0: where it ran) by its name, and the key of the source
# line it was at (as l2prof_line_keys makes it; 0: not known, or the
# program not an -O3 build).
word l2prof_frame
    let s k in
        s k __lp_word __lp_name
        __lp_addrs @ __lp_off @ s da_get k + da_get __lp_line_key
    end
end

#__lp_line_key [* | address] -> [* | key]
# The key of the line whose code the address is in, by the table before the
# samples of an -O3 build.
word __lp_line_key
    __lp_data @ dup @ __LP_MAGIC_LINES != if 2drop 0 ret end
    let x d in
        0 d 24 + @
        let lo hi in
            while lo hi < do
                lo hi + 2 /
                let mid in d 32 + mid 16 * + @ x <= if mid 1 + lo! else mid hi! end end
            end
            lo if d 32 + lo 1 - 16 * + 8 + @ else 0 end
        end
    end
end

#__lp_fnv [*, h, addr | len] -> [* | h]
word __lp_fnv
    let a n in n for i in a i + u8@ bxor 0x100000001b3 * end end
end
wrapping

#__lp_mix [*, h | seen] -> [* | key]
# The key of a line whose text is hashed, met so often.
word __lp_mix
    0x9e3779b97f4a7c15 * bxor
    dup 32 shr bxor 0xd6e8feb86659fd93 * dup 32 shr bxor
    0x3fffffffffffffff band 1 bor
end
wrapping

#l2prof_line_keys [*, path, path_len, text | text_len] -> [* | keys]
# The key of each line of a file (a da, the first line's first), as the
# compiler puts it into an -O3 --profile build (l2s_ssa.sl,
# line-keys-make): a hash of the file's name, the line's text without the
# spaces around it, and how many lines above it have the same text.
word l2prof_line_keys
    let pa pn a n in
        # (the name without its directories)
        pn while dup 0 > if dup 1 - pa + u8@ 47 != else 0 end do 1 - end
        let b in 0xcbf29ce484222325 pa b + pn b - __lp_fnv end
        n 40 / 64 + da_new n 40 / 64 + hm_new 0
        let h0 keys seen i in
            while i n < do
                a i + n i - 10 index_of_byte dup 0 < if drop n i - end
                let len in
                    h0 a i + len __lp_trim __lp_fnv
                    let h in
                        seen h hm_get not if drop 0 end nip 1 +
                        let k in
                            seen h k hm_set seen!
                            keys h k __lp_mix da_push keys!
                        end
                    end
                    i len + 1 + i!
                end
            end
            seen hm_free
            keys
        end
    end
end

#__lp_trim [*, addr | len] -> [*, addr | len]
# Without the bytes up to a space at both ends.
word __lp_trim
    while dup if over u8@ 33 < else 0 end do 1 - swap 1 + swap end
    while dup if 2dup + 1 - u8@ 33 < else 0 end do 1 - end
end

#__lp_nsamples [*] -> [* | n]
word __lp_nsamples __lp_len @ da_len end

#__lp_word [*, sample | k] -> [* | id]
# Word k (from the innermost) of the sample.
word __lp_word swap __lp_off @ swap da_get + __lp_flat @ swap da_get end

#__lp_outer [* | end] -> [* | id]
# What stands for the callers a chain the walk did not finish lacks.
word __lp_outer
    dup 2 == if drop "[deeper]" __lp_intern ret end
    dup 3 == if drop "[other stack]" __lp_intern ret end
    drop "[unknown]" __lp_intern
end

#__lp_zeros [*] -> [* | da]
# An array of a 0 per name id.
word __lp_zeros
    __lp_names @ strlist_len 64 + dup da_new swap
    for 0 da_push end
end

#__lp_cmp_count [*, a | b] -> [* | order]
# The ids by their counts in __lp_count, most first.
word __lp_cmp_count
    __lp_count @ swap da_get swap __lp_count @ swap da_get -
end

#__lp_cmp_incl [*, a | b] -> [* | order]
# The ids by their counts, most first, then by their names.
word __lp_cmp_incl
    let a b in
        __lp_count @ b da_get __lp_count @ a da_get -
        dup 0 != if ret end
        drop a __lp_name b __lp_name strcmp
    end
end

#__lp_most [*, ids | counts] -> [* | ids]
# The ids sorted by their counts, most first (as they were for equal ones).
word __lp_most
    __lp_count!
    q( __lp_cmp_count ) da_sort_by
end

#__lp_tally [*] -> [* | order]
# Each word's self and total samples, and the words in the order they
# first come up as where a sample ran (__lp_count: that order's list).
word __lp_tally
    __lp_zeros __lp_self! __lp_zeros __lp_incl! __lp_zeros __lp_stamp!
    64 da_new 0
    with order s in
        while s @ __lp_nsamples < do
            __lp_len @ s @ da_get 0 > if
                s @ 0 __lp_word
                let w in
                    __lp_self @ w da_get 0 == if order @ w da_push order swap ! end
                    __lp_self @ w __lp_self @ w da_get 1 + da_set_at
                end
            end
            0
            while dup __lp_len @ s @ da_get < do
                s @ over __lp_word
                let w in
                    __lp_stamp @ w da_get s @ 1 + != if
                        __lp_stamp @ w s @ 1 + da_set_at
                        __lp_incl @ w __lp_incl @ w da_get 1 + da_set_at
                    end
                end
                1 +
            end
            drop
            s s @ 1 + !
        end
        order @
    end
end

# ---------------------------------------------------------------------------
#  The report's parts
# ---------------------------------------------------------------------------

#__lp_take [*, ids | top] -> [* | n]
# How many of the ids a table of the TOP first shows.
word __lp_take swap da_len min 0 max end

#__lp_busiest [*, order, top | total] -> [*]
# The words the samples were taken in, most first: their share, samples
# and (with call chains) total share; on a terminal with a bar.
word __lp_busiest
    1 isatty if chart_new else 0 end
    let order top total chart in
        # (the names' widest, 4 for none)
        order top __lp_take 0 == if 4 else 0 end 0
        while dup order top __lp_take < do
            order over da_get __lp_name __lp_ulen rot max swap
            1 +
        end
        drop
        let width in
            "%" 6 __lp_right " " __lp_append "samples" 8 __lp_right "  " __lp_append "word" width __lp_left
            __lp_walked @ if "  total%" __lp_append end
            "" __lp_put
            0
            while dup order top __lp_take < do
                order over da_get
                let w in
                    __lp_self @ w da_get total over __lp_row
                    w __lp_name width __lp_left
                    __lp_walked @ if
                        "  " __lp_append __lp_incl @ w da_get total 6 __lp_pctw
                    end
                    chart if
                        "  " __lp_append __lp_out @ chart __lp_self @ w da_get __lp_self @ order 0 da_get da_get 20 chart_gauge drop
                    end
                    "" __lp_put
                end
                1 +
            end
            drop
        end
        chart if chart chart_free end
    end
end

#__lp_when [*, order | total] -> [*]
# When the busiest words ran: a row for each, the time from left to right.
word __lp_when
    let order total in
        chart_new total 8 * halloc
        let c:Chart at in
            defer c chart_free at hfree end
            CHART_NS c.x_unit! 0.0 c.x_low! total int>float 1000000.0 f* c.x_high!
            CHART_PERCENT c.unit! 100.0 c.high!
            order 12 __lp_take for i in
                order i da_get
                let w in
                    total for k in at k k 0 __lp_word w == if 100 else 0 end cell! end
                    c w __lp_name at total chart_series
                end
            end
            "" __lp_put
            "when they ran, by CPU time" __lp_put
            __lp_out @ c chart_heat drop
        end
    end
end

#__lp_totals [*, top | total] -> [*]
# The words by their total time (in them or their callees), most first.
word __lp_totals
    let top total in
        "" __lp_put
        "total%" 6 __lp_right " " __lp_append "samples" 8 __lp_right "  word (in it or its callees)" __lp_put
        64 da_new 0
        with ids w in
            while w @ __lp_incl @ da_len < do
                __lp_incl @ w @ da_get 0 > if ids @ w @ da_push ids swap ! end
                w w @ 1 + !
            end
            __lp_incl @ __lp_count!
            ids @ q( __lp_cmp_incl ) da_sort_by drop
            0
            while dup ids @ top __lp_take < do
                ids @ over da_get
                let i in
                    __lp_incl @ i da_get total over __lp_row i __lp_name __lp_put
                end
                1 +
            end
            drop
            ids @ da_free
        end
    end
end

#__lp_related [*, word, word_len, step, top, total, title | title_len] -> [*]
# The words WORD was called from (step 1, "callers") or called (step -1,
# "callees"): per sample, each one once (recursion of the word itself left
# out), by the share of the samples WORD is in.  A caller the walk did not
# reach is [unknown] (or [deeper], [other stack]); the time in WORD's own
# code is (self).
word __lp_related
    let wa wn step top total ta tn in
        wa wn __lp_intern __lp_zeros __lp_zeros 64 da_new 0 0
        with w counts stamp order within s in
            while s @ __lp_nsamples < do
                0 0
                with k found in
                    while k @ __lp_len @ s @ da_get < do
                        s @ k @ __lp_word w @ == if
                            found 1 !
                            k @ step +
                            let j in
                                j 0 < if
                                    "(self)" __lp_intern
                                else
                                    j __lp_len @ s @ da_get >= if
                                        __lp_end @ s @ da_get
                                        dup __LP_COMPLETE == if drop "(root)" __lp_intern else __lp_outer end
                                    else
                                        s @ j __lp_word
                                    end
                                end
                            end
                            let o in
                                o w @ != stamp @ o da_get s @ 1 + != and if
                                    stamp @ o s @ 1 + da_set_at
                                    counts @ o da_get 0 == if order @ o da_push order swap ! end
                                    counts @ o counts @ o da_get 1 + da_set_at
                                end
                            end
                        end
                        k k @ 1 + !
                    end
                    found @ if within within @ 1 + ! end
                end
                s s @ 1 + !
            end
            "" __lp_put
            within @ 0 == if
                ta tn __lp_append " of " __lp_append wa wn __lp_append ": no samples in it" __lp_put ret
            end
            ta tn __lp_append " of " __lp_append wa wn __lp_append " (" __lp_append
            __lp_self @ w @ da_get total 2 __lp_pct __lp_append "% of the samples in it, " __lp_append
            within @ total 2 __lp_pct __lp_append "% with its callees)" __lp_put
            "%" 6 __lp_right " " __lp_append "of all" 7 __lp_right " " __lp_append "samples" 8 __lp_right
            "  " __lp_append ta tn 1 - __lp_put
            order @ counts @ __lp_most drop
            0
            while dup order @ top __lp_take < do
                order @ over da_get counts @ swap da_get
                let c in
                    c within @ 6 __lp_pctw " " __lp_append c total 7 __lp_pctw " " __lp_append
                    c 8 __lp_int "  " __lp_append
                end
                order @ over da_get __lp_name __lp_put
                1 +
            end
            drop
        end
    end
end

global __lp_keys        # a counter's strings (a string list of copies), in the order they came
global __lp_kcount      # each one's count
global __lp_kmap        # string -> its index

#__lp_counter [*] -> [*]
# A new, empty counter of strings.
word __lp_counter
    strlist_new __lp_keys! 64 da_new __lp_kcount! 64 smap_new_borrowed __lp_kmap!
end

#__lp_count_str [*, addr | len] -> [*]
# Counts the string once more (it is copied the first time).
word __lp_count_str
    let a n in
        __lp_kmap @ a n smap_get if
            nip __lp_kcount @ over da_get 1 + swap __lp_kcount @ -rot swap da_set_at ret
        end
        2drop
        a n str_copy
        let ca cn in
            __lp_kmap @ ca cn __lp_keys @ strlist_len smap_set __lp_kmap!
            __lp_keys @ ca cn strlist_push __lp_keys!
            __lp_kcount @ 1 da_push __lp_kcount!
        end
    end
end

#__lp_cmp_kcount [*, a | b] -> [* | order]
word __lp_cmp_kcount __lp_kcount @ swap da_get swap __lp_kcount @ swap da_get - end

#__lp_cmp_key [*, a | b] -> [* | order]
word __lp_cmp_key __lp_keys @ swap strlist_get rot __lp_keys @ swap strlist_get 2swap strcmp end

#__lp_kindex [* | cmp] -> [* | ids]
# The counter's indexes, sorted by the comparator (stable).
word __lp_kindex
    __lp_keys @ strlist_len dup da_new swap 0
    while 2dup > do rot over da_push -rot 1 + end
    2drop swap da_sort_by
end

#__lp_chains [*, order, top, depth:int | total] -> [*]
# For each of the busiest words, its callers' most common chains.
word __lp_chains
    let order top depth total in
        0
        while dup order top __lp_take < do
            order over da_get
            let w in
                __lp_counter
                0
                while dup __lp_nsamples < do
                    dup __lp_len @ swap da_get 0 > if
                        dup 0 __lp_word w == if
                            dup dup __lp_len @ swap da_get 64 strbuf_new 0
                            with s n sb k in
                                while k @ n @ < k @ depth <= and do
                                    k @ if sb @ " <- " strbuf_append drop end
                                    sb @ s @ k @ __lp_word __lp_name strbuf_append drop
                                    k k @ 1 + !
                                end
                                n @ depth <= __lp_end @ s @ da_get __LP_COMPLETE != and if
                                    sb @ " <- " strbuf_append __lp_end @ s @ da_get __lp_outer __lp_name strbuf_append drop
                                end
                                sb @ strbuf_data sb @ strbuf_len __lp_count_str
                                sb @ strbuf_free
                            end
                        end
                    end
                    1 +
                end
                drop
                "" __lp_put
                __lp_self @ w da_get
                let c in
                    w __lp_name __lp_append ": " __lp_append c total 2 __lp_pct __lp_append
                    "% of the samples, by its callers" __lp_put
                    q( __lp_cmp_kcount ) __lp_kindex
                    let ids in
                        0
                        while dup ids 5 __lp_take < do
                            ids over da_get
                            let i in
                                __lp_kcount @ i da_get
                                let m in
                                    m c 6 __lp_pctw " " __lp_append m 8 __lp_int "  " __lp_append
                                end
                                __lp_keys @ i strlist_get __lp_put
                            end
                            1 +
                        end
                        drop
                        ids da_free
                    end
                end
            end
            1 +
        end
        drop
    end
end

#__lp_rooted [*, sample | sb] -> [*]
# The sample's chain outermost first, its names between ;s ([unknown] (or
# [deeper], [other stack]) before one the walk did not finish).
word __lp_rooted
    let s sb in
        __lp_end @ s da_get __LP_COMPLETE != if
            sb __lp_end @ s da_get __lp_outer __lp_name strbuf_append drop
            __lp_len @ s da_get if sb 59 strbuf_append_char drop end
        end
        __lp_len @ s da_get
        while dup 0 > do
            1 -
            sb s 2 pick __lp_word __lp_name strbuf_append drop
            dup if sb 59 strbuf_append_char drop end
        end
        drop
    end
end

#__lp_node [*, parent | name] -> [* | node]
# The child of the call tree's node with the name (a new one the first
# time).
word __lp_node
    let p nm in
        __lp_child @ p 2097152 * nm + 1 + hm_get if nip ret end
        2drop
        __lp_nname @ da_len
        let n in
            __lp_nname @ nm da_push __lp_nname!
            __lp_ncount @ 0 da_push __lp_ncount!
            __lp_kids @ 0 da_push __lp_kids!
            __lp_kids @ p da_get dup 0 == if drop 4 da_new end
            n da_push __lp_kids @ p rot da_set_at
            __lp_child @ p 2097152 * nm + 1 + n hm_set __lp_child!
            n
        end
    end
end

#__lp_step [*, node | name] -> [* | node]
# The child with the name, its count one more.
word __lp_step
    __lp_node dup __lp_ncount @ swap da_get 1 + over __lp_ncount @ -rot swap da_set_at
end

#__lp_cmp_node [*, a | b] -> [* | order]
word __lp_cmp_node __lp_ncount @ swap da_get swap __lp_ncount @ swap da_get - end

#__lp_show [*, node, indent, total | minimum] -> [*]
# The node's children, busiest first (those with less than MINIMUM percent
# of the samples left out), each with the children of its own below it.
word __lp_show
    let node indent total minimum in
        __lp_kids @ node da_get dup 0 == if drop ret end
        da_clone q( __lp_cmp_node ) da_sort_by
        let kids in
            0
            while dup kids da_len < do
                kids over da_get
                let c in
                    __lp_ncount @ c da_get
                    let n in
                        n int>float 100 int>float f* total int>float f/ minimum f< not if
                            n total n __lp_row indent 2 * __lp_spaces
                            __lp_nname @ c da_get __lp_name __lp_put
                            c indent 1 + total minimum __lp_show
                        end
                    end
                end
                1 +
            end
            drop
            kids da_free
        end
    end
end

#__lp_tree [*, total | minimum] -> [*]
# The call tree from the outermost callers down.
word __lp_tree
    let total minimum in
        1 da_new -1 da_push __lp_nname! 1 da_new 0 da_push __lp_ncount!
        1 da_new 0 da_push __lp_kids! 1024 hm_new __lp_child!
        0
        while dup __lp_nsamples < do
            let s in
                0
                __lp_end @ s da_get __LP_COMPLETE != if __lp_end @ s da_get __lp_outer __lp_step end
                __lp_len @ s da_get
                while dup 0 > do
                    1 - swap s 2 pick __lp_word __lp_step swap
                end
                2drop
                s 1 +
            end
        end
        drop
        "" __lp_put
        "total%" 6 __lp_right " " __lp_append "samples" 8 __lp_right "  call tree (at least " __lp_append
        minimum 6 f>str_g __lp_append "%)" __lp_put
        0 0 total minimum __lp_show
    end
end

#__lp_collapsed [*, path | path_len] -> [*]
# The samples' chains as collapsed stacks (root;...;word COUNT, sorted),
# written to the file.
word __lp_collapsed
    let pa pn in
        __lp_counter
        0
        while dup __lp_nsamples < do
            64 strbuf_new
            let sb in
                dup sb __lp_rooted
                sb strbuf_data sb strbuf_len __lp_count_str
                sb strbuf_free
            end
            1 +
        end
        drop
        q( __lp_cmp_key ) __lp_kindex 4096 strbuf_new
        with ids sb in
            0
            while dup ids @ da_len < do
                ids @ over da_get
                let i in
                    sb @ __lp_keys @ i strlist_get strbuf_append 32 strbuf_append_char
                    __lp_kcount @ i da_get int>str strbuf_append 10 strbuf_append_char sb swap !
                end
                1 +
            end
            drop
            pa pn sb @ strbuf_data sb @ strbuf_len file_write ignore
            "wrote " __lp_append ids @ da_len int>str __lp_append " call chain" __lp_append
            ids @ da_len 1 != if "s" __lp_append end
            " to " __lp_append pa pn __lp_put
        end
    end
end

#__lp_lines [*, program, program_len, top | total] -> [*]
# The source lines the samples were taken at (addr2line over a --debug
# build), most first.
word __lp_lines
    let pa pn top total in
        "" __lp_put
        "%" 6 __lp_right " " __lp_append "samples" 8 __lp_right "  source line" __lp_put
        # (the distinct addresses, in order)
        __lp_first @ da_clone da_sort
        let sorted in
            64 da_new 0
            with distinct i in
                while i @ sorted da_len < do
                    sorted i @ da_get __lp_slide @ -
                    distinct @ da_len 0 == if 1 else distinct @ dup da_len 1 - da_get over != end
                    if distinct @ swap da_push distinct swap ! else drop end
                    i i @ 1 + !
                end
                distinct @ da_len 0 == if ret end
                "addr2line" cmd_new "-e" cmd_arg pa pn cmd_arg
                i 0 !
                while i @ distinct @ da_len < do
                    "0x" distinct @ i @ da_get int>hex str_cat
                    let ha hn in ha hn cmd_arg ha hn str_free end
                    i i @ 1 + !
                end
                cmd_output ignore lines
                let where in
                    __lp_counter
                    i 0 !
                    while i @ __lp_first @ da_len < do
                        # (the line of the address: its index among the distinct ones)
                        __lp_first @ i @ da_get __lp_slide @ -
                        0 distinct @ da_len
                        with x lo hi in
                            while lo @ hi @ < do
                                lo @ hi @ + 2 /
                                let mid in
                                    distinct @ mid da_get x @ < if lo mid 1 + ! else hi mid ! end
                                end
                            end
                            lo @ where strlist_len < if where lo @ strlist_get else "??:0" end
                            __lp_count_str
                        end
                        i i @ 1 + !
                    end
                    q( __lp_cmp_kcount ) __lp_kindex
                    let ids in
                        0
                        while dup ids top __lp_take < do
                            ids over da_get
                            let k in
                                __lp_kcount @ k da_get total over __lp_row
                                __lp_keys @ k strlist_get __lp_put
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

#__lp_hot [*, order, total, minimum, path | path_len] -> [*]
# The words with at least MINIMUM percent of the samples (their own code's)
# written to the file, a line each, for --hot-words.
word __lp_hot
    let order total minimum pa pn in
        256 strbuf_new 0 0
        with sb i n in
            while i @ order da_len < do
                order i @ da_get
                let w in
                    __lp_self @ w da_get int>float 100 int>float f* total int>float f/ minimum f< not
                    w __lp_name "_" starts_with? w __lp_name "[" starts_with? or not and if
                        sb @ w __lp_name strbuf_append 10 strbuf_append_char sb swap !
                        n n @ 1 + !
                    end
                end
                i i @ 1 + !
            end
            pa pn sb @ strbuf_data sb @ strbuf_len file_write ignore
            "wrote " __lp_append n @ int>str __lp_append " hot word" __lp_append
            n @ 1 != if "s" __lp_append end
            " to " __lp_append pa pn __lp_put
        end
    end
end

# ---------------------------------------------------------------------------
#  The command line
# ---------------------------------------------------------------------------

global __lp_opts        # the options' values (cells, see l2prof_run)

#__lp_opt [* | k] -> [* | addr]
# The address of option cell k.
word __lp_opt 8 * __lp_opts @ + end

#__lp_number [*, addr, len | float] -> [*, value | ok]
# The option's value: an integer, or (FLOAT) a double; 0 (said) when it is
# not one.
word __lp_number
    let a n fl in
        a n fl if str>float else parse_int end
        dup not if
            "l2prof: not a number: " a n str_cat __lp_say_err
        end
    end
end

#l2prof_run [* | args] -> [* | status]
# The profile tool's command line (a string list: PROGRAM [SAMPLES] and
# the options in the usage text): the report on stdout, and its exit
# status.
word l2prof_run
    dup "--heap" strlist_has? if l2heap_run ret end
    # (the options: 0 top, 1 hot, 2 hot's length, 3 minimum, 4 minimum
    # given, 5 lines, 6 chains, 7 depth, 8 tree, 9 collapsed, 10 its
    # length, 11 callers, 12 callees, 13 positionals, 14 time)
    15 8 * alloc __lp_opts!
    0 __lp_opt 20 ! 7 __lp_opt 4 ! 11 __lp_opt strlist_new ! 12 __lp_opt strlist_new !
    13 __lp_opt strlist_new !
    4096 strbuf_new __lp_out!
    0
    with args i in
        while i @ args @ strlist_len < do
            args @ i @ strlist_get
            let t tn in
                # (the options that take a value: their cell, or -1)
                -1
                t tn "--top" streq if drop 0 end
                t tn "--hot" streq if drop 1 end
                t tn "--min" streq if drop 3 end
                t tn "--depth" streq if drop 7 end
                t tn "--collapsed" streq if drop 9 end
                t tn "--callers" streq if drop 11 end
                t tn "--callees" streq if drop 12 end
                let k in
                    k 0 >= if
                        i i @ 1 + !
                        i @ args @ strlist_len >= if
                            "l2prof: " t tn str_cat " needs a value" str_cat __lp_say_err 2 ret
                        end
                        args @ i @ strlist_get
                        let va vn in
                            k 0 == k 7 == or if
                                va vn 0 __lp_number not if drop 2 ret end
                                k __lp_opt swap !
                            end
                            k 3 == if
                                va vn 1 __lp_number not if drop 2 ret end
                                3 __lp_opt swap ! 4 __lp_opt 1 !
                            end
                            k 1 == k 9 == or if
                                k __lp_opt va ! k 1 + __lp_opt vn !
                            end
                            k 11 == k 12 == or if
                                k __lp_opt dup @ va vn strlist_push !
                            end
                        end
                    else
                        t tn "--lines" streq if 5 __lp_opt 1 ! end
                        t tn "--chains" streq if 6 __lp_opt 1 ! end
                        t tn "--tree" streq if 8 __lp_opt 1 ! end
                        t tn "--time" streq if 14 __lp_opt 1 ! end
                        t tn "-h" streq t tn "--help" streq or if __lp_usage puts 0 ret end
                        t tn "--lines" streq t tn "--chains" streq or t tn "--tree" streq or t tn "--time" streq or not if
                            13 __lp_opt dup @ t tn strlist_push !
                        end
                    end
                end
            end
            i i @ 1 + !
        end
    end
    13 __lp_opt @
    let pos in
        pos strlist_len 0 == if __lp_usage puts 2 ret end
        pos 0 strlist_get
        pos strlist_len 1 > if pos 1 strlist_get else "l2prof.out" end
        let pa pn sa sn in
            pa pn is_file? not if
                "l2prof: no program " pa pn str_cat " (give the executable the profile was taken of)" str_cat
                __lp_say_err 2 ret
            end
            sa sn is_file? not if
                "l2prof: no profile " sa sn str_cat " (run a --profile build first)" str_cat __lp_say_err 2 ret
            end
            pa pn sa sn __lp_read
            let st in
                st 1 == if
                    "l2prof: no samples in " sa sn str_cat
                    " (did the program run for at least a millisecond of CPU time?)" str_cat __lp_put __lp_flush 1 ret
                end
                st if 1 ret end
            end
            __lp_tally __lp_self @ __lp_most
            __lp_nsamples 0 __lp_opt @
            let order total top in
                total int>str __lp_append " samples (" __lp_append total int>str __lp_append " ms of CPU time)" __lp_append
                __lp_walked @ if
                    0 0
                    while dup total < do
                        __lp_end @ over da_get __LP_COMPLETE == if swap 1 + swap end
                        1 +
                    end
                    drop
                    "; " __lp_append total 1 __lp_pct __lp_append "% with their whole call chain" __lp_append
                end
                "" __lp_put
                order top total __lp_busiest
                14 __lp_opt @ if order total __lp_when end
                __lp_walked @ top 0 > and if top total __lp_totals end
                11 __lp_opt @
                let sl in
                    0
                    while dup sl strlist_len < do
                        sl over strlist_get 1 top total "callers" __lp_related
                        1 +
                    end
                    drop
                end
                12 __lp_opt @
                let sl in
                    0
                    while dup sl strlist_len < do
                        sl over strlist_get -1 top total "callees" __lp_related
                        1 +
                    end
                    drop
                end
                6 __lp_opt @ if order top 7 __lp_opt @ total __lp_chains end
                8 __lp_opt @ if
                    total 4 __lp_opt @ if 3 __lp_opt @ else 1 int>float end __lp_tree
                end
                9 __lp_opt @ if 9 __lp_opt @ 10 __lp_opt @ __lp_collapsed end
                5 __lp_opt @ if pa pn top total __lp_lines end
                1 __lp_opt @ if
                    order total 4 __lp_opt @ if 3 __lp_opt @ else 2 int>float end
                    1 __lp_opt @ 2 __lp_opt @ __lp_hot
                end
            end
        end
    end
    __lp_flush
    0
end

#l2prof_main [*] -> [* | status]
# l2prof_run on the program's arguments (after its name).
word l2prof_main
    strlist_new 1
    with sl i in
        while i @ argc < do
            sl @ i @ arg strlist_push sl swap !
            i i @ 1 + !
        end
        sl @ l2prof_run
    end
end
