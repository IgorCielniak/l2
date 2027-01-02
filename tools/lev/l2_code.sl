# tools/lev/l2_code - L2 files: the analysis, the stack at the cursor, K, gd, :fmt (a part
# of tools/lev/main.sl).

# The buffer's file as an absolute path (a new string; in the working
# directory for a buffer with none).
[* | buf:Buf] -> [*, addr:ptr | len:int]
word buf-abs Buf.tb@ tb_path dup 0 == if 2drop "unnamed.sl" end path_abs end

# The current buffer's text for the analysis, in the block that the one
# before last had: a new block for each change, a byte longer than the
# last, would not fit where the undo history's small ones are put
# meanwhile, and the heap would grow by a text every few changes.
[*] -> [*, addr:ptr | len:int]
word ana-text
    ctb tb_len
    let n in
        n g_ana_nextcap @ >= if
            g_ana_next @ if g_ana_next @ hfree end
            n n 4 / + 4096 + dup g_ana_nextcap! halloc g_ana_next!
        end
        g_ana_next @ ctb 0 n g_ana_next @ _tb_slice_to
    end
end

# The current buffer analysed for its text as it is now: 1 for an L2 file.
[*] -> [* | ok:bool]
word analyse
    cbuf l2-file? not if 0 ret end
    g_ana_buf @ cbuf == g_ana_chg @ g_changes @ == and if 1 ret end
    cbuf buf-abs ana-text
    let pa pn ta tn in
        pa pn ta tn ll_reanalyse
        # (the analysis keeps the path and the text: those before go now,
        # the text's block to the next)
        g_ana_path @ if g_ana_path @ g_ana_pathn @ str_free end
        g_ana_path pa ! g_ana_pathn pn !
        g_ana_text @ g_ana_cap @ g_ana_nextcap @ g_ana_cap! g_ana_nextcap! g_ana_next!
        g_ana_text ta ! g_ana_textn tn !
        g_ana_buf cbuf ! g_changes @ g_ana_chg!
        ll_kept_toks @ if kinds-moved else kinds-forget end
        1
    end
end

# The index of the analysed document's token at the cursor (or before it).
[*] -> [* | i:int]
word cursor-token 0 cpos ll_tok_index end

# The stack after the token at the cursor, when it is in a word's body
# (a new string; "" outside one, or outside L2).
[*] -> [*, addr:ptr | len:int]
word stack-at-cursor
    analyse not if "" str_copy ret end
    cursor-token dup 0 < if drop "" str_copy ret end
    _ls_stack_at not if 2drop "" str_copy end
end

# The stack at the cursor, as shown (the analysis's string, kept until
# the cursor or the text moves).
[*] -> [*, addr:ptr | len:int]
word stack-line
    g_stk_buf @ cbuf == g_stk_chg @ g_changes @ == and g_stk_pos @ cpos == and if g_stk_text @ g_stk_n @ ret end
    # (in a big text, while the typing goes on, the stack shown stays: the
    # analysis, of the whole text, runs once it pauses)
    g_headless @ not g_stk_text @ 0 != and g_stk_buf @ cbuf == and g_stk_chg @ g_changes @ != and
    ctb tb_len 100000 > and monotonic_ns g_changed_at @ - 300000000 < and if
        g_stk_timer @ if g_stk_timer @ ev_cancel end
        g_stk_timer g_loop @ 320 0 q( drop 0 g_stk_timer! draw g_scr@ tui_render ) ev_timer ignore !
        g_stk_text @ g_stk_n @ ret
    end
    g_stk_text @ if g_stk_text @ g_stk_n @ str_free end
    stack-at-cursor g_stk_n! g_stk_text!
    g_stk_buf cbuf ! g_changes @ g_stk_chg! g_stk_pos cpos !
    g_stk_text @ g_stk_n @
end

global g_shints                 # the stack hints of the current L2 buffer: line, byte column,
global g_shints_buf:Buf         # ... text (4 cells each, as a server's inlay hints), for that
global g_shints_chg             # ... buffer at that change
global g_stackhints             # :set stackhints: the stack after each line of a word, shown
global g_stackline              # :set stackline: only on the cursor's line

[*] -> [*]
word shints-clear
    g_shints @ 0 == if 8 da_new g_shints! ret end
    g_shints @ da_len 4 / for j in j 4 * 2 + g_shints @ over da_get g_shints @ rot 1 + da_get str_free end
    g_shints @ da_clear g_shints!
end

# The current L2 buffer's stack hints (the stack after the last token of
# each line of a word's body that changes it, as `l2 stack` follows it):
# lines, columns and texts as draw-hints takes them.
[*] -> [* | hints:any]
word stack-hints
    g_shints_buf@ cbuf == g_shints_chg @ g_changes @ == and g_shints @ 0 != and if g_shints @ ret end
    shints-clear
    cbuf g_shints_buf! g_changes @ g_shints_chg!
    analyse not if g_shints @ ret end
    0 _ll_ftoks
    let toks in
        ll_ndefs for d in
            d 3 ll_def 0 == d 2 ll_def LD_WORD == and if
                d ll_stack_rows
                let rows in
                    rows da_len 2 / for j in
                        j 2 *
                        let r in
                            toks rows r da_get 2 ll_tok
                            let line in
                                # (a line's last row)
                                r 2 + rows da_len < and-if toks rows r 2 + da_get 2 ll_tok line == end
                                not if
                                    g_shints @ line da_push toks rows r da_get 1 ll_tok da_push
                                    rows r 1 + da_get ll_stack_text
                                    let ha hn in ha da_push hn da_push end
                                    g_shints!
                                end
                            end
                        end
                    end
                    rows ll_rows_free
                end
            end
        end
    end
    g_shints @
end

# The hints drawn after the buffer's line (a server's inlay hints, or the
# stack hints of an L2 file), 0 for none.
[*, buf:Buf | line:int] -> [* | hints:any]
word buf-vhints
    let b l in
        b lsp-doc
        let d in
            d if g_lsp_hints @ if d Ldoc.hints@ else 0 end ret end
        end
        g_stackhints @ b cbuf == and b l2-file? and not if 0 ret end
        g_stackline @ l cline != and if 0 ret end
        stack-hints
    end
end

# (the words' kinds: macros, compile-time words, :asm words, locals)

global g_kinds:List(int)        # the analysed text's coloured word tokens: start, end, class
global g_kinds_from             # ... (3 cells each, in order), of its bytes from here
global g_kinds_to               # ... up to here (0: none yet)
global g_kinds_show             # (kinds-run's: those that end after this are kept)
global g_kinds_safe:List(int)   # offsets of tokens outside of every definition, in order from
                                # 0: the colours can be found from each on
global g_kinds_ct:List(int)     # per definition 2 cells: 0 not known yet, 1 runtime, 2
global g_ct_known               # ... compile-time, and where the text that says so ends; how
                                # many definitions it has
global g_wordkinds              # :set wordkinds: the words coloured by kind

# A with's or let's name without its kind (NAME of NAME:KIND).
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word local-name
    let a n in
        0
        while dup n < and-if a over + u8@ 58 != end do 1 + end
        a swap
    end
end

# The local a word names: NAME of NAME! and NAME+!, NAME.ptr and NAME.len (a let
# local set, a str's parts), else the word.
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word local-use
    let a n in
        a n ll_local_set dup if a n rot - ret end drop
        n 4 > and-if a n + 4 - 4 ".ptr" streq a n + 4 - 4 ".len" streq or end if a n 4 - ret end
        a n
    end
end

# Whether the word that ends there is the q of a `q(`: the quotation, also
# where a local is called q.
[*, word:str, text:str | end:int] -> [* | bool]
word quotation-open?
    let one:str text:str end_ in
        one "q" streq end_ text.len < and and-if text.ptr end_ + u8@ '(' == end
    end
end

# Whether the word opens a block that an end closes (if aside).
[*, addr:ptr | len:int] -> [* | bool]
word block-opener?
    is? ["word" | "while" | "for" | "range" | "let" | "defer" | "arena-scope" | "task-group" | "task-group-ms" | "and-if" | "or-if" |
        "match" | "struct" | "cstruct" | "cunion" | "begin" | "private"]
end

# The end of the definition whose name is token i (-1 for none): the blocks
# inside counted (elif takes back the if after it).
[*, toks:ptr, text:ptr, text_len:int | i:int] -> [* | e:int]
word def-end-tok
    let toks ta tn i in
        0 i 1 +
        let depth j in
            while j toks ll_ntoks < do
                toks j 4 ll_tok LK_WORD == if
                    ta tn toks j ll_text
                    let xa xn in
                        xa xn is? ["end" | "again" | "elif"] if
                            depth 0 == if j ret end
                            -1 depth+!
                        elif xa xn block-opener? xa xn "if" streq or if
                            1 depth+!
                        end
                    end
                end
                1 j+!
            end
            -1
        end
    end
end

# Whether token i is immediate or compile-only.
[*, toks:ptr, text:ptr, text_len:int | i:int] -> [* | bool]
word ct-mark?
    let toks ta tn i in
        i toks ll_ntoks >= if 0 ret end
        toks i 4 ll_tok LK_WORD != if 0 ret end
        ta tn toks i ll_text is? ["immediate" | "compile-only"]
    end
end

# Whether the definition is a word marked immediate or compile-only (after
# its end; found once, until its text changes).
[* | def:int] -> [* | bool]
word def-ct?
    let d in
        while g_kinds_ct@ da_len d 2 * <= do g_kinds_ct@ 0 da_push 0 da_push g_kinds_ct! end
        g_kinds_ct@ d 2 * da_get
        dup 0 == if
            drop 1 0
            d 2 ll_def LD_WORD == if
                d 3 ll_def
                let f in
                    f _ll_ftoks ll_texts@ f strlist_get
                    let toks ta tn in
                        toks ta tn f d 4 ll_def ll_tok_index def-end-tok
                        let e in
                            # (without an end: the whole text says so)
                            drop 1 62 shl
                            e 0 >= if
                                toks ta tn e 1 + ct-mark? toks ta tn e 2 + ct-mark? or if nip 2 swap end
                                e 2 + toks ll_ntoks < if drop toks e 2 + 1 ll_tok end
                            end
                        end
                    end
                end
            end
            g_kinds_ct@ d 2 * 1 + rot da_set_at
            dup g_kinds_ct@ d 2 * rot da_set_at
        end
        2 ==
    end
end

# The compile-time flags after a change the analysis was moved by: those of
# the document's words with the change in what says them are forgotten.
[*] -> [*]
word cts-moved
    g_kinds_ct@ da_data
    g_kinds_ct@ da_len 2 / for j in
        j let ct d in
            ct d 16 * + @ if
                d 3 ll_def 0 == d 2 ll_def LD_WORD == and if
                    ct d 16 * + 8 +
                    let to in
                        # (its place is the new one already)
                        d 4 ll_def ll_kept_from @ >= if
                            to @ 1 61 shl < if to to @ ll_kept_off @ + ! end
                        elif to @ ll_kept_from @ 16 - >= if
                            ct d 16 * + 0 !
                        end
                    end
                end
            end
            ct
        end
    end
    drop
end

# A coloured word, when it is to be kept.
[*, start:any, end:int | class:int] -> [*]
word kinds-add
    let s e c in e g_kinds_show @ > if g_kinds@ s da_push e da_push c da_push g_kinds! end end
end

# The class of a word that names a definition: a macro's, an :asm word's,
# a compile-time word's (0 for any other).
[*, addr:ptr | len:int] -> [* | class:int]
word word-kind
    ll_find
    let d in
        d 0 < if 0 ret end
        d 2 ll_def
        let k in
            k LD_MACRO == if HL_MACRO ret end
            k LD_ASM == if HL_ASM ret end
            k LD_WORD == if d def-ct? if HL_CT ret end end
            0
        end
    end
end

# Goes through the words of the current L2 buffer from the offset FROM,
# outside of every definition, up to TO: those that end after SHOW are put
# in g_kinds, coloured by kind: locals (let's names, a named for's or
# range's, where they are seen, the operands an :asm word declares), and the
# words naming macros, :asm words and compile-time words.  Where it
# stopped (a token's start, or the text's end), and whether that is outside
# of every definition.
[*, from:int, to:int | show:int] -> [*, at:any | outside:bool]
word kinds-run
    dup g_kinds_show!
    let from to show in
        0 _ll_ftoks g_ana_text @ g_ana_textn @ strlist_new 16 da_new 0 from ll_tok_index 0 max 0
        g_kinds_safe@ da_last
        let toks ta tn locs blk i def safe in
            while i toks ll_ntoks < and-if toks i 0 ll_tok to < end do
                # (a place to begin at, every 2000 bytes or so)
                blk da_len locs strlist_len or def or not if
                    toks i 0 ll_tok
                    let at in
                        at safe 2000 + >= if at safe! g_kinds_safe@ at da_push g_kinds_safe! end
                    end
                end
                toks i 4 ll_tok LK_WORD == if
                    ta tn toks i ll_text
                    let xa xn in
                        xa xn "let" streq if
                            blk locs strlist_len da_push blk!
                            1 i+!
                            while i toks ll_ntoks < and-if toks i 4 ll_tok is? [LK_WORD | LK_PUNCT] and-if ta tn toks i ll_text "in" streq not end end do
                                ta tn toks i ll_text _ll_names_local? if
                                    locs ta tn toks i ll_text local-name strlist_push locs!
                                    toks i 0 ll_tok toks i 1 ll_tok HL_LOCAL kinds-add
                                end
                                1 i+!
                            end
                            1 i+!
                        elif xa xn is? ["for" | "range"] if
                            blk locs strlist_len da_push blk!
                            i 2 + toks ll_ntoks < and-if toks i 1 + 4 ll_tok LK_WORD == ta tn toks i 2 + ll_text "in" streq and end
                            if
                                locs ta tn toks i 1 + ll_text strlist_push locs!
                                toks i 1 + 0 ll_tok toks i 1 + 1 ll_tok HL_LOCAL kinds-add
                                3 i+!
                            else
                                1 i+!
                            end
                        elif xa xn "macro" streq if
                            # (its body: to the ;)
                            while i toks ll_ntoks < and-if toks i 4 ll_tok LK_PUNCT == if ta tn toks i ll_text ";" streq not else 1 end end do 1 i+! end
                            1 i+!
                        elif xa xn is? ["end" | "again" | "elif"] if
                            blk da_len if blk da_pop let b2 v in locs v 2 * da_truncate locs! b2 blk! end end
                            1 i+!
                        elif xa xn block-opener? xa xn "if" streq or if
                            blk locs strlist_len da_push blk!
                            xa xn is? ["word" | "struct" | "cstruct" | "cunion"] def!
                            1 i+!
                        elif xa xn ":asm" streq if
                            # (the operands it declares)
                            toks i ll_asm_decl_end
                            let j in
                                j i - 2 - 0 max for k in
                                    i 2 + k +
                                    let o in
                                        ta tn toks o ll_asm_operand? if toks o 0 ll_tok toks o 1 ll_tok HL_LOCAL kinds-add end
                                    end
                                end
                                j i!
                            end
                        elif xa xn is? ["const" | "global" | "sized_global" | "field" | "cfield" | "extern" | "callback" | "import" | "embed"] if
                            1 def! 1 i+!
                        else
                            def if
                                0 def!
                            elif locs xa xn local-use strlist_index_of 0 >= xa xn ta tn toks i 1 ll_tok quotation-open? not and if
                                toks i 0 ll_tok toks i 1 ll_tok HL_LOCAL kinds-add
                            elif toks i 1 ll_tok show > if
                                xa xn word-kind
                                let c in c if toks i 0 ll_tok toks i 1 ll_tok c kinds-add end end
                            end
                            1 i+!
                        end
                    end
                else
                    # (an effect above a word names none of the words there are)
                    ta tn toks i ll_effect_tokens i 1 + max i!
                end
            end
            i toks ll_ntoks < if toks i 0 ll_tok else tn end
            blk da_len locs strlist_len or def or not
            locs strlist_free blk da_free
        end
    end
end

# Nothing is known of the kinds of the words: another text is analysed.
[*] -> [*]
word kinds-forget
    g_kinds@ 0 == if 64 da_new g_kinds! 1024 da_new g_kinds_ct! 64 da_new g_kinds_safe! end
    g_kinds@ da_clear g_kinds! g_kinds_ct@ da_clear g_kinds_ct! g_kinds_safe@ da_clear 0 da_push g_kinds_safe!
    g_kinds_from 0 ! g_kinds_to 0 !
end

# How many of the places in g_kinds_safe are at the offset or before it.
[* | offset:int] -> [* | i:int]
word safe-index
    0 g_kinds_safe@ da_len
    let at lo hi in
        while lo hi < do
            lo hi + 2 /
            let m in g_kinds_safe@ m da_get at <= if m 1 + lo! else m hi! end end
        end
        lo
    end
end

# After a change that left the analysis its tokens: the colours are to be found
# again (those shown), but not where they can be found from, when the
# definitions end where they did.
[*] -> [*]
word kinds-moved
    g_kinds@ 0 == if ret end
    ll_kept @ if cts-moved else g_kinds_ct@ da_clear g_kinds_ct! end
    g_kinds@ da_clear g_kinds! g_kinds_from 0 ! g_kinds_to 0 !
    # (the places before the change, and those after it, moved)
    ll_kept_from @ 16 - safe-index 1 max ll_kept_to @ 1 - safe-index
    g_kinds_safe@ da_len
    let before after n in
        n after - 0 max da_new
        let rest in
            n after - 0 max for j in j after + g_kinds_safe@ swap da_get ll_kept_off @ + rest swap da_push drop end
            g_kinds_safe@ before da_truncate g_kinds_safe!
            rest da_len if
                g_kinds_safe@ da_last rest 0 da_get 1 62 shl kinds-run
                let at outside in
                    outside at rest 0 da_get == and if
                        # (it may have put the first there itself)
                        rest da_len for j in
                            j rest swap da_get
                            dup g_kinds_safe@ da_last > if g_kinds_safe@ swap da_push g_kinds_safe! else drop end
                        end
                    end
                end
            end
            rest da_free
        end
    end
end

# The coloured words of the current L2 buffer between the two offsets, and
# more (found once a change).
[*, from:int | to:int] -> [* | kinds:any]
word kinds-of
    let from to in
        analyse not if g_kinds@ 0 == if kinds-forget end g_kinds@ ret end
        g_kinds@ 0 == if kinds-forget end
        from g_kinds_from @ >= to g_kinds_to @ <= and if g_kinds@ ret end
        # (the lines around too: they are asked for next)
        g_kinds@ da_clear g_kinds!
        from 4000 - 0 max to 8000 +
        let a b in
            g_kinds_safe@ a safe-index 1 - da_get b a kinds-run drop
            b max g_kinds_to! a g_kinds_from!
        end
        g_kinds@
    end
end

# g_semb set to the classes of the words on the line (len bytes) of the
# current L2 buffer: 1 when it has some.
[*, buf:Buf, line:int | len:int] -> [* | bool]
word kinds-line
    let b l n in
        g_wordkinds @ b cbuf == and b l2-file? and not if 0 ret end
        l lstart dup dup n + kinds-of
        let ls ks in
            # (the first that ends past the line's start)
            0 ks da_len 3 /
            let lo hi in
                while lo hi < do
                    lo hi + 2 /
                    let m in ks m 3 * 1 + da_get ls <= if m 1 + lo! else m hi! end end
                end
                lo 3 * ks da_len >= if 0 ret end
                ks lo 3 * da_get ls n + >= if 0 ret end
                g_semb @ 0 == if 256 strbuf_new g_semb! end
                g_semb @ strbuf_reset drop
                n for g_semb @ 0 strbuf_append_char drop end
                lo 3 *
                let j in
                    while j ks da_len < and-if ks j da_get ls n + < end do
                        ks j da_get ls - 0 max ks j 1 + da_get ls - n min ks j 2 + da_get
                        let p q c in
                            q p - 0 max for j in j p + g_semb @ strbuf_data swap + c u8! end
                        end
                        3 j+!
                    end
                end
                1
            end
        end
    end
end

# The token at the cursor (a new string, "" for none).
[*] -> [*, addr:ptr | len:int]
word name-at-cursor
    near-text
    let a n p in
        p n < and-if a p + u8@ byte-class 0 != end not if a n str_free "" str_copy ret end
        p p
        let st e in
            while st 0 > and-if a st 1 - + u8@ byte-class 0 != end do -1 st+! end
            while e n < and-if a e + u8@ byte-class 0 != end do 1 e+! end
            a st + e st - str_copy
        end
        a n str_free
    end
end

# A new string of it: NAME for a global's NAME@, NAME! and NAME+!.
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word name-of-global
    2dup ll_global_part dup if nip else drop end str_copy
end

# A path in the L2 tree from the tree (a part of the path), else the path.
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word short-path
    let a n in
        a n ll_root @ ll_root_n @ starts_with? n ll_root_n @ > and if
            a ll_root_n @ + u8@ 47 == if a ll_root_n @ + 1 + n ll_root_n @ - 1 - ret end
        end
        a n
    end
end

# K: the word at the cursor's effect, where it is defined and its comment,
# in a box over the windows (until the next key).
[*] -> [*]
word c-hover
    cbuf "hoverProvider" lsp-cap dup if lsp-hover ret end drop
    analyse not if "K: not an L2 file" say-err ret end
    name-at-cursor
    let a n in
        a n ll_named
        let d in
            d 0 < if "not defined in the analysis: " a n str_cat say-err-str a n str_free ret end
            g_popup @ strbuf_reset a n strbuf_append
            d ll_hover_effect
            let ea en in en if "  " strbuf_append ea en strbuf_append end ea en str_free end
            10 strbuf_append_char
            ll_paths@ d 3 ll_def strlist_get short-path strbuf_append 58 strbuf_append_char
            d ll_def_line strbuf_append_int
            d ll_doc
            let da dn in
                # (without the header line, which the first line shows)
                a n " [" str_cat
                let ha hn in
                    da dn ha hn starts_with? if
                        da dn 10 index_of_byte dup 0 < if drop dn end
                        da over + dn rot - dup if 1 - swap 1 + swap end
                    else
                        da dn
                    end
                    ha hn str_free
                end
                let xa xn in
                    xn if 10 strbuf_append_char 10 strbuf_append_char xa xn strbuf_append end
                end
                da dn str_free
            end
            drop
        end
        a n str_free
    end
end

# The jump list's last entry removed (its mark freed).
[*] -> [*]
word jump-drop-last
    g_jumps @ da_pop swap da_pop
    let m arr b:Buf in
        g_jumps arr !
        b.tb@ m tb_mark_free
    end
end

[*] -> [* | n:int]
word jump-count g_jumps @ da_len 2 / end

[* | i:int] -> [*, buf:ptr | pos:any]
word jump-at
    2 * g_jumps @ over da_get swap 1 + g_jumps @ swap da_get tb_mark_pos
end

# To the jump list's entry.
[* | i:int] -> [*]
word jump-go
    dup g_jidx!
    jump-at
    let b pos in
        b cbuf != if g_win@ b win-show end
        pos tlen min cpos! clamp-normal set-want
    end
end

# The cursor recorded as a jump (before a jump: G, gg, a search, %, { },
# marks, :N, gd): the entries after the one Ctrl-O went back to dropped,
# the same line not twice in a row, the oldest dropped past 100.
[*] -> [*]
word jump-push
    1 g_jumped!
    while jump-count g_jidx @ > do jump-drop-last end
    jump-count 0 > if
        jump-count 1 - jump-at
        let b pos in
            b cbuf == if pos tlen min line-of cline == if jump-count g_jidx! ret end end
        end
    end
    g_jumps cbuf push g_jumps ctb cpos 0 tb_mark_new push
    jump-count 100 > if
        g_jumps @ 0 da_remove swap 0 da_remove
        let b:Buf arr m in
            g_jumps arr !
            b.tb@ m tb_mark_free
        end
    end
    jump-count g_jidx!
end

# Ctrl-I (Tab): forward in the jump list, after Ctrl-O.
[*] -> [*]
word c-jump-forward
    g_jidx @ jump-count 1 - >= if "no jump to go forward to" say-err ret end
    g_jidx @ 1 + jump-go
end

# Ctrl-O: back in the jump list (the cursor recorded first, for Ctrl-I).
[*] -> [*]
word c-jump-back
    g_jidx @ jump-count == if
        jump-push
        jump-count 1 - g_jidx!
    end
    g_jidx @ 1 < if "no jump to go back to" say-err ret end
    g_jidx @ 1 - jump-go
end

# gd: to the definition of the word at the cursor (its file opened when it
# is another; Ctrl-O goes back).
[*] -> [*]
word c-definition
    cbuf "definitionProvider" lsp-cap dup if LQ_DEF lsp-goto ret end drop
    analyse not if "gd: not an L2 file" say-err ret end
    name-at-cursor
    let a n in
        a n ll_named
        a n str_free
        let d in
            d 0 < if "no definition found" say-err ret end
            jump-push
            d 3 ll_def 0 != if
                ll_paths@ d 3 ll_def strlist_get str_copy
                let pa pn in
                    g_win@ pa pn buf-open win-show
                    pa pn str_free
                end
            end
            d 4 ll_def cpos! clamp-normal set-want
        end
    end
end

# gD: to the declaration of the word at the cursor, as the server knows it
# (without one, as gd).
[*] -> [*]
word c-declaration
    cbuf "declarationProvider" lsp-cap dup if LQ_DECL lsp-goto ret end drop
    cbuf lsp-of if "gD: the server has no declarations" say-err ret end
    c-definition
end
