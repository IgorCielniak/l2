# `l2 rewrite` and `l2 find` (tools/rewrite/rules.sl, tools/rewrite/main.sl): what
# patterns match, what the replacement keeps of the text (comments, line
# breaks, the formatting), the options and the exit status.  Then over the
# repository: patterns made at random from its code find the place they came
# from; a pattern replaced by itself changes nothing; a swap made twice
# leaves the tokens as they were; and l2s built after a neutral rewrite of
# its source is the same file.
#
#   REWRITE_SEED=1 REWRITE_CASES=3000   the random part's options

import ./tools_support.sl
import ./fuzz_support.sl
import rand.sl
import diff.sl
import ../rewrite/rules.sl
import lang/short_circuit.sl

# ---------------------------------------------------------------------------
#  Patterns
# ---------------------------------------------------------------------------

[*, pat:ptr, pat_len:int, rep:ptr | rep_len:int] -> [* | r:Lrw]
word rule
    1 lrw_compile
    dup let r:Lrw in r.why@ if r.why@ r.whyn@ fail-test end end
end

# The text with every place replaced.
[*, text:ptr, text_len:int, pat:ptr, pat_len:int, rep:ptr | rep_len:int] -> [*, addr:ptr | len:int]
word rewritten
    rule
    let t tn r in r t tn "" lrw_scan drop lrw_result r lrw_free end
end

[*, text:ptr, text_len:int, pat:ptr, pat_len:int, rep:ptr, rep_len:int, expected:ptr | expected_len:int] -> [*]
word becomes let e en in rewritten e en assert-str= end end

[*, text:ptr, text_len:int, pat:ptr | pat_len:int] -> [* | n:int]
word places
    "" 0 lrw_compile
    let t tn r:Lrw in
        r.why@ if r.why@ r.whyn@ fail-test end
        r t tn "" lrw_scan da_len
        lrw_scan_free r lrw_free
    end
end

# The pattern (or its replacement) is not one, and what is said.
[*, pat:ptr, pat_len:int, rep:ptr, rep_len:int, why:ptr | why_len:int] -> [*]
word wrong
    let w wn in
        1 lrw_compile
        let r:Lrw in
            r.why@ 0 == if "the pattern is taken" fail-test end
            r.why@ r.whyn@ w wn assert-str=
            r lrw_free
        end
    end
end

test "tokens, whatever is between them"
    "word a dup 0 == end\n" "dup 0 ==" "0=?" "word a 0=? end\n" becomes
    "word a\n    dup   0\n    ==\nend\n" "dup 0 ==" "0=?" "word a\n    0=?\nend\n" becomes
    "word a dup 00 == end\n" "dup 0 ==" places 0 assert=
    "word a dup dup dup end\n" "dup dup" places 1 assert=
    "dup 0 == dup 0 ==" "dup 0 ==" places 2 assert=
end

test "not in strings, comments, backticks and :asm words"
    "word a \"dup 0 ==\" puts end # dup 0 ==\n" "dup 0 ==" places 0 assert=
    "word a `dup 0 ==` end\n[* | dup:any] -> [*]\n:asm dup0 { dup 0 == } ;\n" "dup 0 ==" places 0 assert=
    ":asm f {\n    dup\n} ;\nword a dup end\n" "dup" places 1 assert=
    # (a string is a token)
    "word a \"x\" puts end\n" "\"x\" puts" "\"y\" eputs" "word a \"y\" eputs end\n" becomes
    "word a 'x' \"x\" end\n" "'x'" places 1 assert=
end

test "the name a definition defines is no use of it"
    "word dup end\nword b dup end\n" "dup" "dup2" "word dup end\nword b dup2 end\n" becomes
    "word dup 1 end\n" "word $n $$b end" "word $n $$b $$b end" "word dup 1 1 end\n" becomes
end

test "a hole for one token"
    "a b + c d +" "$x $y +" "$y $x +" "b a + d c +" becomes
    "a a + a b +" "$x $x +" "2 $x *" "2 a * a b +" becomes
    "a a + a b +" "$_ $_ +" places 2 assert=
    # (no word of a block, no comma or bracket)
    "x if drop else drop end" "$x drop" places 0 assert=
    "[a, b] b" "$x b" places 0 assert=
end

test "a hole of a kind"
    "1 f 0x1f f -2 f 1_000 f 1.5 f \"s\" f 'c' f w f"
    let t n in
        t n "$x:int f" places 4 assert=
        t n "$x:float f" places 1 assert=
        t n "$x:number f" places 5 assert=
        t n "$x:string f" places 1 assert=
        t n "$x:char f" places 1 assert=
        t n "$x:literal f" places 7 assert=
        t n "$x:ident f" places 1 assert=
        t n "$x:any f" places 8 assert=
    end
end

test "a hole as a part of a word"
    "x 1 + x! y 1 + z!" "$x 1 + $x!" "1 $x+!" "1 x+! y 1 + z!" becomes
    "p.name@ use" "p.$f@ use" "p use-$f" "p use-name" becomes
    "word a $x end\n" "\\$x" "\\$y" "word a $y end\n" becomes
end

test "a hole for nodes"
    "if a if b end c end" "if $$x end" "$$x" "a b c" becomes
    "f ( a ( b ) c ) d" "f ( $$x )" "g[ $$x ]" "g[ a ( b ) c ] d" becomes
    "a x y b a b" "a $$m b" "< $$m >" "< x y > < >" becomes
    "[1, 2] [1, 2] same [1, 2] [1, 3] same" "[$$a] [$$a] same" places 1 assert=
    # (nothing of a block's parts, nothing past its end)
    "if a else b end c" "if $$x c" places 0 assert=
    "x if a else b end" "if $$x end" places 0 assert=
    "while a do b end" "while $$c do $$b end" places 1 assert=
end

test "a match has whole blocks when the pattern has"
    # (an elif's if has no end of its own)
    "x if a elif y if b end" "if $$x end" places 0 assert=
    "x if a elif y if b else c end" "y if $$b else $$c end" places 0 assert=
    "x if a elif y if b else c end" "if $$a elif $$c if $$b else $$d end" places 1 assert=
    # (a pattern that opens one alone: anywhere)
    "x if a elif y if b end" "y if" "z if" "x if a elif z if b end" becomes
    "word a 1 let x in x end drop end\n" "let $x in $x end" "" "word a 1 drop end\n" becomes
end

test "a place in the hole of another"
    "if a if b end end if c end" "if $$x end" places 3 assert=
    "word w f( a f( b ) ) end\n" "f( $$x )" "g( $$x 1 )" "word w g( a g( b 1 ) 1 ) end\n" becomes
end

# ---------------------------------------------------------------------------
#  What stays
# ---------------------------------------------------------------------------

test "comments and line breaks"
    "word a
    x if    # why
        # (first)
        1
    else
        2   # two
    end
end
" "if $$a else $$b end" "not if $$b else $$a end" "word a
    x not if    # why
        2   # two
    else
        # (first)
        1
    end
end
" becomes
    # (a comment between tokens that go: after what comes instead)
    "word a
    dup    # the count
    0 == if 1 end
end
" "dup 0 ==" "0=?" "word a
    0=?  # the count
    if 1 end
end
" becomes
    "word a
    x if  # c
        1  # d
    end
    2
end
" "if $$a end" "$$a" "word a
    x 1  # d
    # c
    2
end
" becomes
end

test "the text is formatted when it was"
    "word a\n    x if\n        if\n            1\n        end\n    end\nend\n" "x if $$a end" "$$a"
    "word a\n    if\n        1\n    end\nend\n" becomes
    "word a\n  x if\n        if\n            1\n        end\n    end\nend\n" "x if $$a end" "$$a"
    "word a\n  if\n            1\n        end\nend\n" becomes
    "word a 1 end\n" "word $n $$b end" "word $n\n$$b\nend" "word a\n    1\nend\n" becomes
end

test "a place replaced by nothing"
    "word a\n    1\n    nop\n    2\nend\n" "nop" "" "word a\n    1\n    2\nend\n" becomes
    "word a 1 nop 2 end\n" "nop" "" "word a 1 2 end\n" becomes
    "word a\n    1 nop\n    2\nend\n" "nop" "" "word a\n    1\n    2\nend\n" becomes
end

test "patterns that are none"
    "" "a" "the pattern is empty" wrong
    "$x $$y" "$x" "$$y ends the pattern: say what comes after it" wrong
    "$$y a" "a" "$$y starts the pattern: say what comes before it" wrong
    "$x:foo" "a" "'$x:foo': there is no kind 'foo' (any ident int float number string char literal)" wrong
    "$x a" "$y" "the replacement has $y, the pattern does not" wrong
    "$x a" "$x:int" "'$x:int': a hole's kind belongs into the pattern" wrong
    "$_ a" "$_" "$_ has no name: a replacement cannot use it" wrong
    "a $$x b" "$x" "$x and $$x: a hole is for one token or for several" wrong
    "a $$x:int b" "a" "'$$x:int': only a hole for one token ($x) has a kind" wrong
    "a$x$y" "a" "'a$x$y': a word has one hole at most" wrong
    "a # b" "a" "a comment in the pattern: '# b'" wrong
    "a" "a \"b" "\"b: its closing quote is missing" wrong
    ":asm a { } ;" "a" ":asm words are not matched" wrong
    "if $$a end" "if $$a" "the pattern and its replacement do not open and close the same blocks" wrong
end

# ---------------------------------------------------------------------------
#  Over the repository
# ---------------------------------------------------------------------------

global g_files          # the repository's sources (a strlist)

[*] -> [* | files:any]
word sources
    g_files @ if g_files @ ret end
    strlist_new "stdlib" root-path strlist_push "tools" root-path strlist_push
    "tests" root-path strlist_push "selfhost" root-path strlist_push
    lrw_files drop g_files!
    g_files @
end

# Per token: it is a part of an :asm word, or an elif's `if` (a dyn_arr); 1
# for each in a file whose blocks are not whole.
[*, toks:ptr, text:ptr | len:int] -> [* | flags:ptr]
word in-asm
    let toks t tn in
        t tn l2fmt_blocks_start
        toks ll_ntoks 1 + da_new 0 0
        let out asm level in
            toks ll_ntoks for i in
                t tn toks i ll_text toks i 4 ll_tok
                let a n kind in
                    kind LK_WORD == a n ":asm" streq a n ":py" streq or and if 1 asm! end
                    asm if
                        out 1 da_push out!
                        kind LK_ASM == if 0 asm! end
                    elif kind LK_WORD == kind LK_PUNCT == or if
                        a n toks i 2 ll_tok l2fmt_block
                        let now in
                            out now level == a n "if" streq and da_push out!
                            now level!
                        end
                    else out 0 da_push out! end
                end
            end
            level if out da_len for i in out i 1 da_set_at end end
            out
        end
    end
end

const PARTS "if else elif end while do begin again for in let with during match => when word macro struct cstruct cunion enum bits variant private template defer range try catch finally foreach dup foreach foreach foreach task-group-ms and-if or-if test test-each property before-each before-all after-each after-all arena-scope task-group derive format grammar table static-assert const global field cfield as ; ( ) [ ] { } , block-opener modifier-word wrap-modifier check-modifier"

# Whether token i can be a hole.
[*, toks:ptr, i:int, text:ptr | len:int] -> [* | bool]
word plain?
    let toks i t tn in
        toks i 4 ll_tok LK_STRING == if 1 ret end
        toks i 4 ll_tok LK_WORD != if 0 ret end
        # (a type after `as` belongs to it)
        i 0 > and-if t tn toks i 1 - ll_text "as" streq end if 0 ret end
        PARTS t tn toks i ll_text _ll_word_in? not
        t tn toks i ll_text "foreach" ends_with? not and
    end
end

# A pattern that the tokens listed match: some of them holes (the same token
# the same hole), a run of them perhaps one for nodes.
[*, toks:ptr, text:ptr, len:int | at:ptr] -> [*, pattern:ptr | len:int]
word pattern-from
    strlist_new 64 strbuf_new 0 0
    let toks t tn at names sb k nodes in
        while k at da_len < do
            sb strbuf_len if sb g_rng @ 8 rng_below if 32 else 10 end strbuf_append_char drop end
            at k da_get
            let i in
                t tn toks i ll_text toks i t tn plain? dup g_rng @ 3 rng_below 0 == and
                let a n plain hole in
                    nodes not plain and k 0 > and k 1 + at da_len < and and-if g_rng @ 6 rng_below 0 == end if
                        # (as many plain ones as follow, but the last)
                        while k 2 + at da_len < and-if toks at k 1 + da_get t tn plain? end do 1 k+! end
                        1 nodes!
                        sb "$$nodes" strbuf_append drop
                    elif hole if
                        names a n strlist_index_of
                        let j in
                            j 0 < if names strlist_len j! names a n strlist_push names! end
                            sb "$h" strbuf_append j strbuf_append_int drop
                        end
                    elif toks i 4 ll_tok LK_WORD == if
                        a n "$" "\\$" replace let e en in sb e en strbuf_append drop e en str_free end
                    else sb a n strbuf_append drop end
                end
            end
            1 k+!
        end
        names strlist_free
        sb strbuf_detach
    end
end

global g_rng

# Whether a place starts at start, or one that starts before it goes on past
# it.
[*, places:ptr, start:int | end:int] -> [* | bool]
word place-over?
    let list start end_ in
        list da_len for i in
            list i da_get
            let pl:LrwPlace in
                pl.start@ start == pl.end@ end_ <= and if 1 ret end
                pl.start@ start < pl.end@ start > and if 1 ret end
            end
        end
        0
    end
end

# A pattern made from a random place of the text: the place is found, and
# replaced by the pattern itself it stays as it is.
[*, path:ptr, path_len:int, toks:ptr, flags:ptr, text:ptr | len:int] -> [* | tried:int]
word from-code
    let p pn toks flags t tn in
        toks ll_ntoks 2 < if 0 ret end
        # (an enum without its end: the word after it is read as its names)
        p pn "/enum_no_end.sl" ends_with? if 0 ret end
        # (a block word's own definition: its name is no block there)
        t tn "\nblock-word " contains? if 0 ret end
        g_rng @ toks ll_ntoks rng_below g_rng @ 12 rng_below 1 + 16 da_new
        let i count at in
            while i toks ll_ntoks < at da_len count < and do
                toks i 4 ll_tok LK_COMMENT != if
                    flags i da_get if break end
                    at i da_push at!
                end
                1 i+!
            end
            at da_len count < if at da_free 0 ret end
            # (not from a name that is defined)
            at 0 da_get 1 -
            while dup 0 > and-if toks over 4 ll_tok LK_COMMENT == end do 1 - end
            0 max
            let before in
                # (nor from the type after an `as`: by itself `List(any)` is no code, but four tokens)
                t tn toks before ll_text "as" streq if at da_free 0 ret end
                # (the same for a field's type, after `field NAME`)
                before 0 > and-if t tn toks before 1 - ll_text "field" streq end if at da_free 0 ret end
                t tn toks before ll_text
            end
            "word macro struct cstruct cunion enum bits variant const global field cfield template" 2swap _ll_word_in? if at da_free 0 ret end
            toks t tn at pattern-from
            let a an in
                a an a an 1 lrw_compile
                toks at 0 da_get 0 ll_tok toks at da_last 1 ll_tok
                let r:Lrw start end_ in
                    # (a file with a string that has no end)
                    r.why@ and-if r.why@ r.whyn@ "closing quote is missing" ends_with? end if r lrw_free a an str_free at da_free 0 ret end
                    r.why@ if r.why@ r.whyn@ a an p pn "%s: '%s': %s" sprintf fail-test end
                    r t tn lrw_may? not if a an p pn start "'%s' (%s, byte %d) is passed over" sprintf fail-test end
                    r t tn "" lrw_scan start end_ place-over? not if
                        a an p pn start "'%s' does not match what it was made from (%s, byte %d)" sprintf fail-test
                    end
                    lrw_outer if a an p pn "'%s' replaced by itself changes %s" sprintf fail-test end
                    lrw_scan_free r lrw_free
                end
                a an str_free
            end
            at da_free
            1
        end
    end
end

@timeout 600000
test "a pattern made from code finds the place it came from"
    RNG_SIZE halloc "REWRITE_SEED" 1 env-int xs64_init g_rng!
    "REWRITE_CASES" 3000 env-int 0 sources
    let cases done files in
        while done cases < do
            files g_rng @ files strlist_len rng_below strlist_get
            let p pn in
                p pn file_read ignore
                let t tn in
                    t tn ll_tokens
                    let toks in
                        toks t tn in-asm
                        let flags in
                            # (several of a file; fewer of a large one)
                            100000000 tn 1 + / 1 max 30 min for i in p pn toks flags t tn from-code done+! end
                            flags da_free
                        end
                        toks da_free
                    end
                    t tn str_free
                end
            end
        end
    end
end

# The text's tokens, comments left out, a line each.
[*, text:ptr | len:int] -> [*, addr:ptr | len:int]
word tokens-of
    let t tn in
        t tn ll_tokens tn 16 + strbuf_new
        let toks sb in
            toks ll_ntoks for i in
                toks i 4 ll_tok LK_COMMENT != if sb t tn toks i ll_text strbuf_append 10 strbuf_append_char drop end
            end
            toks da_free
            sb strbuf_detach
        end
    end
end

[*, text:ptr | len:int] -> [* | n:int]
word comments-in
    ll_tokens
    let toks in
        0
        toks ll_ntoks for i in toks i 4 ll_tok LK_COMMENT == if 1 + end end
        toks da_free
    end
end

@timeout 600000
test "a pattern replaced by itself changes nothing in the repository"
    strlist_new "$x $y" strlist_push "if $$a end" strlist_push "word $n $$b end" strlist_push
    "let $$n in\n $$b end" strlist_push "$x $$b $x" strlist_push
    let pats in
        pats strlist_len for k in
            pats k strlist_get
            let a an in
                a an a an rule 0
                let r found in
                    sources strlist_len for i in
                        sources i strlist_get file_read ignore
                        let t tn in
                            r t tn "" lrw_scan da_len found+!
                            lrw_outer if a an sources i strlist_get "'%s' replaced by itself changes %s" sprintf fail-test end
                            lrw_scan_free t tn str_free
                        end
                    end
                    found 1000 > assert-true
                    r lrw_free
                end
            end
        end
        pats strlist_free
    end
end

@timeout 600000
test "branches swapped twice are the tokens they were, with every comment"
    "if $$a else $$b end" "if $$b else $$a end" rule
    let r in
        sources strlist_len for i in
            sources i strlist_get file_read ignore
            let t tn in
                r t tn "" lrw_scan drop
                lrw_outer 0 == if t tn str_free continue end
                lrw_result
                let u un in
                    u un comments-in t tn comments-in assert=
                    r u un "" lrw_scan drop lrw_result
                    let v vn in
                        v vn tokens-of t tn tokens-of assert-str=
                        v vn comments-in t tn comments-in assert=
                        v vn str_free
                    end
                    lrw_scan_free u un str_free
                end
                t tn str_free
            end
        end
        r lrw_free
    end
end

# ---------------------------------------------------------------------------
#  The command
# ---------------------------------------------------------------------------

global g_tool               # the tool this test built (a path), or 0

[*] -> [* | cmd:ptr]
word tool-cmd
    g_tool "l2rewrite" _sup_tool dup strlen cmd_new 300000 cmd_timeout cmd_tied
    "L2_ROOT" root cmd_env "NO_COLOR" "1" cmd_env scratch cmd_cwd
end

# `l2 rewrite` in the scratch directory.
[*, pat:ptr, pat_len:int, rep:ptr, rep_len:int, args:ptr | args_len:int] -> [*]
word rw
    let p pn r rn a an in
        tool-cmd "--compiler" cmd_arg compiler-path cmd_arg p pn cmd_arg r rn cmd_arg a an args run
    end
end

[*, pat:ptr, pat_len:int, args:ptr | args_len:int] -> [*]
word find-it let p pn a an in tool-cmd "--find" cmd_arg p pn cmd_arg a an args run end end

const ONE "word a
    dup 0 == if drop end
end

word b dup 0 == end
"

const LIB "import stdlib.sl

[* | a:any] -> [* | b:any]
word f
    dup 0 == if drop 1 end
end

word main 3 f puti cr end
"

test "it shows the change, and makes it with --write"
    "p/one.sl" ONE "p" scratch-path mkdir_p ignore write-scratch 2drop
    "p/two.sl" "word c 1 end\n" write-scratch 2drop
    "dup 0 ==" "0=?" "" rw
    code 0 assert=
    out "--- p/one.sl
+++ p/one.sl
@@ -1,5 +1,5 @@
 word a
-    dup 0 == if drop end
+    0=? if drop end
 end\n \n-word b dup 0 == end
+word b 0=? end
" assert-str=
    err "2 places in 1 file; --write changes them\n" assert-str=
    "p/one.sl" read-scratch ONE assert-str=
    "dup 0 ==" "0=?" "--files" rw out "p/one.sl\n" assert-str=
    "dup 0 ==" "0=?" "--in b --write" rw out "p/one.sl: 1 place\n" assert-str=
    "p/one.sl" read-scratch "word a\n    dup 0 == if drop end\nend\n\nword b 0=? end\n" assert-str=
    "dup 0 ==" "0=?" "--write" rw code 0 assert=
    "p/one.sl" read-scratch "word a\n    0=? if drop end\nend\n\nword b 0=? end\n" assert-str=
    # (nothing there any more)
    "dup 0 ==" "0=?" "--write" rw code 1 assert= out+err "" assert-str=
end

test "a replacement forgotten: the file is not taken for it"
    "one.sl" ONE write-scratch 2drop
    "dup 0 ==" "one.sl" "" rw
    code 2 assert= err "l2 rewrite: the replacement is missing (one.sl is a file)" assert-starts-with
    "dup 0 ==" "none.sl" "" rw
    code 0 assert= out "+word b none.sl end\n" assert-contains
end

# diff.sl's unified diff of two texts.
[*, old:ptr, old_len:int, new:ptr, new_len:int | context:int] -> [*, addr:ptr | len:int]
word hunks
    let o on t tn ctx in
        o on diff_keep_lines t tn diff_keep_lines
        let a b in
            a b diff_lines
            let ed in 64 strbuf_new a b ed ctx diff_unified strbuf_detach ed diff_free end
            a strlist_free b strlist_free
        end
    end
end

test "diff_unified writes diff -u's hunks"
    "1\n2\n3\n4\n5\n6\n7\n8\n9\n" "1\n2\n3\nx\n5\n6\n7\n8\n9\n10\n" 1 hunks
    "@@ -3,3 +3,3 @@\n 3\n-4\n+x\n 5\n@@ -9 +9,2 @@\n 9\n+10\n" assert-str=
    "1\n2\n3\n4\n" "1\nx\n3\ny\n" 1 hunks "@@ -1,4 +1,4 @@\n 1\n-2\n+x\n 3\n-4\n+y\n" assert-str=
    "a" "a\n" 3 hunks "@@ -1 +1 @@\n-a\n\\ No newline at end of file\n+a\n" assert-str=
    "" "a\n" 3 hunks "@@ -0,0 +1 @@\n+a\n" assert-str=
    "a\n" "a\n" 3 hunks "" assert-str=
end

test "l2 find: where, with grep's exit status"
    "one.sl" ONE write-scratch 2drop
    "dup 0 ==" "one.sl" find-it code 0 assert=
    out "one.sl:2:5: dup 0 == if drop end\none.sl:5:8: word b dup 0 == end\n" assert-str=
    "dup 0 ==" "--files ." find-it out "one.sl\n" assert-str=
    "swap" "one.sl" find-it code 1 assert= out "" assert-str=
    "swap" "none.sl" find-it code 2 assert= err "l2 find: there is no none.sl\n" assert-str=
    "dup" "--in c one.sl" find-it code 2 assert= err "l2 find: no definition of c\n" assert-str=
    "$x:foo" "one.sl" find-it code 2 assert= err "there is no kind 'foo'" assert-contains
    "a" "--nope" find-it code 2 assert= err "there is no option --nope" assert-contains
end

test "-i asks for each place"
    "one.sl" ONE write-scratch 2drop
    tool-cmd "-i" cmd_arg "dup 0 ==" cmd_arg "0=?" cmd_arg "one.sl" cmd_arg "what\nn\ny\n" cmd_stdin run
    code 0 assert=
    out "one.sl:2:5:\n-    dup 0 == if drop end\n+    0=? if drop end\nReplace this one? [y,n,a,q] " starts_with? assert-true
    "one.sl" read-scratch "word a\n    dup 0 == if drop end\nend\n\nword b 0=? end\n" assert-str=
    # (the input's end is q)
    tool-cmd "-i" cmd_arg "dup" cmd_arg "over" cmd_arg "one.sl" cmd_arg "" cmd_stdin run
    code 1 assert=
    "one.sl" read-scratch "word a\n    dup 0 == if drop end\nend\n\nword b 0=? end\n" assert-str=
end

test "--check: other effects are told, and what does not compile stays out"
    "lib.sl" LIB write-scratch 2drop
    "dup 0 ==" "0 over ==" "--check lib.sl" rw code 0 assert=
    err "1 place in 1 file; --write changes it\n" assert-str=
    "dup 0 ==" "0 ==" "--check lib.sl" rw code 2 assert=
    err "l2 rewrite: warning: the pattern takes 1 and leaves 2, the replacement takes 1 and leaves 1" assert-contains
    err "error[effect-wrong]: 'f' " assert-contains
    # (a word without an effect above it)
    "bare.sl" LIB "[* | a:any] -> [* | b:any]" "# f" replace "main 3 f" "main 3 3 f" replace write-scratch 2drop
    "dup 0 ==" "0 ==" "--check bare.sl" rw code 0 assert=
    err "bare.sl:4: warning: f takes 2 and leaves 1, before the change it takes 1 and leaves 1" assert-contains
    "dup 0 ==" "nope" "--check lib.sl" rw code 2 assert=
    err "unknown word 'nope'" assert-contains err "l2 rewrite: lib.sl does not compile any more" assert-contains
    "dup 0 ==" "nope" "--check --write lib.sl" rw code 2 assert=
    err "l2 rewrite: nothing is changed" assert-contains
    "lib.sl" read-scratch LIB assert-str=
    # (no copy stays)
    "test -z \"$(ls -A | grep l2rewrite)\"" sh-ok
    "dup 0 ==" "0 over ==" "--check --write lib.sl" rw code 0 assert=
    "lib.sl" read-scratch "0 over ==" assert-contains
end

# A shell command in the scratch directory.
[*, command:ptr | len:int] -> [*]
word sh-ok let c n in "/bin/sh" cmd_new "-c" cmd_arg c n cmd_arg scratch cmd_cwd 60000 cmd_timeout run ok end end

# The tree's l2s built by its own copy of the compiler.
[*] -> [*]
word build-l2s
    "tree/selfhost/l2s" scratch-path cmd_new "selfhost/l2s.sl" cmd_arg "--no-cache" cmd_arg "-o" cmd_arg "l2s-new" cmd_arg
    "L2_ROOT" cmd_unset_env "tree" scratch-path cmd_cwd 300000 cmd_timeout run ok
end

@timeout 600000
test "l2s built after a neutral rewrite of its source is the same file"
    "selfhost/l2s" root-path "the compiler that is built" require
    # (a tree of its own: the compiler finds the library above it)
    "mkdir tree && cp -rL " root str_cat "/selfhost " str_cat root str_cat "/stdlib tree/ && mkdir tree/tools && cp -r " str_cat root str_cat "/tools/shared tree/tools/" str_cat sh-ok
    build-l2s
    "cp tree/l2s-new before" sh-ok
    "$x 0 ==" "$x 0x0 ==" "--write tree/selfhost tree/stdlib" rw code 0 assert=
    "let $$n in $$b end" "let $$n\nin $$b end" "--write tree/selfhost tree/stdlib" rw code 0 assert=
    "if $$a else $$b end" "if $$b else $$a end" "--write tree/selfhost tree/stdlib" rw code 0 assert=
    "if $$a else $$b end" "if $$b else $$a end" "--write tree/selfhost tree/stdlib" rw code 0 assert=
    build-l2s
    "cmp before tree/l2s-new" sh-ok
end
