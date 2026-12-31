# l2extract - code made a word, with the program shown to do the same
# (`l2 extract`)
#
#   selfhost/l2s tools/extract/main.sl -o build/l2extract   (./build.sh l2extract)
#
# The findings are the lint's (stdlib/plugins/lint/repeated.sl), the change
# is tools/extract/pieces.sl's.  What is new here is the check (check-texts): the
# words that differ between two texts of a file, each shown to be the same as
# before in one of three ways, the best first:
#
#   - the same code: both texts are compiled (-O3, then -O1) with the words that were
#     made of repeated code inlined; when the assembly of a word is the same,
#     so is what it does, for every input
#   - no difference found: `l2 fuzz --same` gives the word and a copy of the
#     old one the same inputs for some seconds
#   - not checked, and why
#
# What is allocated stays until the end: a run is one change.

import stdlib.sl
import str.sl
import strbuf.sl
import dyn_arr.sl
import smap.sl
import fs.sl
import process.sl
import errno.sl
import diff.sl
import ../shared/source.sl
import repeats.sl
import lang/short_circuit.sl
import lang/is.sl

[*] -> [*, addr:ptr | len:int]
word usage
    "l2 extract --repeated FILE             the code that is in FILE several times, numbered
l2 extract --repeated FILE N NAME      number N made a word NAME (without NAME where it
                                       is the body of a word there is: that is called)
l2 extract FILE LINES NAME             the code of LINES made a word NAME, elsewhere in
                                       FILE too: 12, 12-15, or 12:5-14:20 with columns
l2 extract --check OLD NEW             whether the words that differ between two texts of
                                       a file do the same

A change is shown as a diff and nothing is written, but with --write.  It is checked
that the changed words do what they did before: their code is the same (`same code`), or
`l2 fuzz --same` finds no input that shows a difference, or it says why it cannot tell.

  --write             changes FILE (not when a difference was found)
  --inline            the new word is `inline`: the program is as fast as before
  --here              only the lines given, not the same code elsewhere
  --no-check          no check
  --time S            how long the fuzzer may look at all the words, in seconds (6)
  --program FILE      the program that imports FILE, when that does not compile by itself
  --at FILE           for --check: the file the texts are of (NEW): what they import is
                      found from there
  --compiler PATH     the compiler (l2s)
  --l2 PATH           the l2 whose `fuzz` is used (l2)

-I DIR, -D NAME, -l LIB and -L DIR go to the compiler.  The exit status is 0 when all
is as before, 1 when a word does something else, 2 when that could not be checked for
each word or something else went wrong."
end

global o_repeated
global o_check
global o_write
global o_inline
global o_here
global o_no_check
global o_time
global o_program        # --program (absolute), 0: none
global o_program_len
global o_at             # --at
global o_at_len
global o_compiler
global o_compiler_len
global o_l2
global o_l2_len
global o_build          # what goes to the compiler (a string list)
global g_args           # the others
global g_dir            # a directory of this run's own, 0: not made yet
global g_dir_len
global g_copies         # the copies beside the files (a string list)

# What the run made is removed.
[*] -> [*]
word clean
    g_copies @ strlist_len for i in g_copies @ i strlist_get unlink ignore end
    g_dir @ if g_dir @ g_dir_len @ rm_tree ignore end
end

# The message on stderr, and exit status 2.
[*, addr:ptr | len:int] -> [*]
word fail clean "l2 extract: " ewrite_buf eputs 2 exit end
noreturn

# (Ctrl-C stops the program that runs; this one still removes its copies.)
callback void on-stop(int sig)

[* | sig:int] -> [*]
word on-stop drop 1 g_stopped! end

global g_stopped

# A file of the run's directory.
[*, name:ptr | name_len:int] -> [*, path:ptr | path_len:int]
word temp
    g_dir @ 0 == if "l2extract" mkdtemp 0 < if "cannot make a temporary directory" fail end g_dir_len! g_dir! end
    g_dir @ g_dir_len @ 2swap path_join
end

[*, path:ptr | path_len:int] -> [*, text:ptr | len:int]
word read-text
    let a n in a n file_read not if nip neg strerror let e en in a n ": " str_cat e en str_cat fail end end end
end

[*, path:ptr, path_len:int, text:ptr | text_len:int] -> [*]
word write-text
    let a n t tn in
        a n t tn file_write dup 0 < if neg strerror let e en in a n ": " str_cat e en str_cat fail end else drop end
    end
end

# The program: a name without a / is looked for in PATH.
[*, name:ptr | name_len:int] -> [* | cmd:ptr]
word a-program cmd_new cmd_group cmd_tied end

# ---------------------------------------------------------------------------
#  The words of a text
# ---------------------------------------------------------------------------

struct Word
    field name ptr
    field name_len int
    field start int         # its comment
    field kw int            # `word`
    field name_at int
    field end int
    field inlined int       # it is `inline`
    field twice int         # the text defines the name more than once
end

struct Text
    field text ptr
    field len int
    field words ptr         # Word* (a dynamic array)
    field main int          # it has a main
end

global g_path           # the file the texts are of (absolute)
global g_path_len

# The words the text defines, as the file's.
[*, text:ptr | len:int] -> [* | t:Text]
word read-words
    Text.size halloc 8 da_new
    let a n t:Text words in
        g_path @ g_path_len @ a n ll_analyse
        a t.text! n t.len! 0 t.main!
        ll_ndefs for d in
            d 3 ll_def 0 == d 2 ll_def LD_WORD == and if
                Word.size halloc
                let w:Word in
                    d ll_def_name str_copy w.name_len! w.name!
                    d lx_word_places w.end! w.name_at! w.kw! w.start!
                    d lx_word_inline? w.inlined! 0 w.twice!
                    words w.name@ w.name_len@ word-of let v:Word in v if 1 v.twice! 1 w.twice! end end
                    w.name@ w.name_len@ "main" streq if 1 t.main! end
                    words w da_push words!
                end
            end
        end
        words t.words!
        t
    end
end

# The list's word of the name, or 0.
[*, words:ptr, name:ptr | name_len:int] -> [* | w:Word]
word word-of
    let l a n in
        l da_len for i in l i da_get let w:Word in w.name@ w.name_len@ a n streq if w ret end end end
        0
    end
end

# From its `word` to its `end` (a part of the text).
[*, t:Text | w:Word] -> [*, addr:ptr | len:int]
word source-of let t:Text w:Word in t.text@ w.kw@ + w.end@ w.kw@ - end end

# Whether the old text has the new text's word as it is (one of a name defined
# more than once, as in the two branches of an ifdef).
[*, old:Text, new:Text | w:Word] -> [* | bool]
word as-before?
    let old:Text new:Text w:Word in
        old.words@ da_len for i in
            old.words@ i da_get
            let v:Word in
                v.name@ v.name_len@ w.name@ w.name_len@ streq if
                    old v source-of new w source-of streq if 1 ret end
                end
            end
        end
        0
    end
end

# The new text's words that the old one has another way.
[*, old:Text | new:Text] -> [* | words:ptr]
word changed
    8 da_new
    let old:Text new:Text out in
        new.words@ da_len for i in
            new.words@ i da_get
            let w:Word in
                old.words@ w.name@ w.name_len@ word-of
                if old new w as-before? not if out w da_push out! end end
            end
        end
        out
    end
end

# Whether one of the source's tokens is the name.
[*, addr:ptr, len:int, name:ptr | name_len:int] -> [* | bool]
word names-word?
    let a n w wn in
        a n ll_tokens
        let toks in
            toks ll_ntoks for i in a n toks i ll_text w wn streq if toks da_free 1 ret end end
            toks da_free
        end
        0
    end
end

# What the changed words call now and did not before: the new words, and those
# that were there and stand for repeated code now.
[*, old:Text, new:Text | changed:ptr] -> [* | words:ptr]
word made
    8 da_new
    let old:Text new:Text l out in
        new.words@ da_len for i in
            new.words@ i da_get
            let w:Word in
                l da_len for k in
                    l k da_get
                    let c:Word in
                        c w != if
                            new c source-of w.name@ w.name_len@ names-word?
                            old dup Text.words@ c.name@ c.name_len@ word-of source-of w.name@ w.name_len@ names-word? not and
                            if out w da_push out! break end
                        end
                    end
                end
            end
        end
        out
    end
end

# The text with these words `inline` (a new string).
[*, t:Text | names:ptr] -> [*, addr:ptr | len:int]
word inlined
    let t:Text names in
        t.len@ 64 + strbuf_new 0
        let sb at in
            t.words@ da_len for i in
                t.words@ i da_get
                let w:Word in
                    w.inlined@ not and-if names w.name@ w.name_len@ word-of 0 != end if
                        sb t.text@ at + w.kw@ at - strbuf_append "inline " strbuf_append sb! w.kw@ at!
                    end
                end
            end
            sb t.text@ at + t.len@ at - strbuf_append strbuf_detach
        end
    end
end

# ---------------------------------------------------------------------------
#  The first way: the same code
# ---------------------------------------------------------------------------

global g_copy           # the copy of the file that is compiled, beside it
global g_copy_len
global g_main           # what is compiled: the copy, or that of --program
global g_main_len
global g_main_obj       # it has no main

# A name for a copy in the file's directory (what it imports is found).
[*, path:ptr, path_len:int, end:ptr | end_len:int] -> [*, path:ptr | len:int]
word beside
    let a n e en in
        32 strbuf_new ".l2extract-" strbuf_append getpid as int strbuf_append_int e en strbuf_append strbuf_detach
        let b bn in a n path_dir b bn path_join end
        2dup g_copies @ -rot strlist_push g_copies!
    end
end

# Where the texts are compiled; with --program a copy of it that imports the
# copy of the file (0: it does not import the file).
[* | t:Text] -> [* | ok:bool]
word set-copies
    let t:Text in
        g_path @ g_path_len @ ".sl" beside g_copy_len! g_copy!
        o_program @ 0 == if g_copy @ g_main! g_copy_len @ g_main_len! t.main@ not g_main_obj! 1 ret end
        o_program @ o_program_len @ "-main.sl" beside g_main_len! g_main! 0 g_main_obj!
        o_program @ o_program_len @ read-text
        let a n in
            a n ll_tokens
            let toks in
                toks ll_ntoks 1 - for i in
                    a n toks i ll_text "import" streq if
                        o_program @ o_program_len @ path_dir a n toks i 1 + ll_text path_from let j jn in
                            j jn path_abs let p pn in p pn g_path @ g_path_len @ streq p pn str_free end j jn str_free
                        end if
                            g_main @ g_main_len @
                            n 256 + strbuf_new a toks i 1 + 0 ll_tok strbuf_append g_copy @ g_copy_len @ strbuf_append
                            a toks i 1 + 1 ll_tok + n toks i 1 + 1 ll_tok - strbuf_append strbuf_str write-text
                            1 ret
                        end
                    end
                end
            end
        end
        0
    end
end

# The options that go to the compiler.
[* | cmd:ptr] -> [* | cmd:ptr]
word add-build o_build @ strlist_len for i in o_build @ i strlist_get cmd_arg end end

# The compiler's first error, without its code.
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word first-error
    let a n in
        a n lines
        let l in
            l strlist_len for i in
                l i strlist_get
                let b m in
                    b m "error" starts_with? if
                        b m ": " index_of let k in k 0 >= if b k + 2 + m k - 2 - ret end end
                        b m ret
                    end
                end
            end
            # (an assembler's: FILE:LINE: error: ...)
            l strlist_len for i in
                l i strlist_get let b m in b m "error: " index_of let k in k 0 >= if b k + 7 + m k - 7 - ret end end end
            end
            l strlist_len if l 0 strlist_get else "the compiler failed" end
        end
    end
end

# The assembly of the program with the text in the file's place, at the level
# of optimization; ok 0: the compiler's first error.
[*, text:ptr, len:int, level:ptr | level_len:int] -> [*, addr:ptr, len:int | ok:bool]
word assembly
    let a n o on in
        g_copy @ g_copy_len @ a n write-text
        "out.asm" temp
        let p pn in
            o_compiler @ o_compiler_len @ a-program g_main @ g_main_len @ cmd_arg
            o on cmd_arg "--no-dce" cmd_arg "--no-cache" cmd_arg "--emit-asm" cmd_arg
            g_main_obj @ if "--artifact" cmd_arg "obj" cmd_arg end
            add-build "-o" cmd_arg p pn cmd_arg cmd_capture
            let oa on ea en code in
                code if ea en oa on str_cat first-error 0 else p pn read-text p pn unlink ignore 1 end
            end
        end
    end
end

# A word's name as the labels have it: other characters than letters, digits
# and a _ are _ and two hexadecimal digits.
[*, sb:ptr, name:ptr | name_len:int] -> [* | sb:ptr]
word asm-name
    let sb a n in
        n for i in
            a i + u8@
            let c in
                c is_alnum? c 95 == or if sb c strbuf_append_char
                else sb 95 strbuf_append_char "0123456789abcdef" drop c 16 / + u8@ strbuf_append_char "0123456789abcdef" drop c 15 band + u8@ strbuf_append_char end sb!
            end
        end
        sb
    end
end

struct Asm
    field lines ptr         # a string list
    field labels ptr        # an smap: the line of each label
end

[*, text:ptr | len:int] -> [* | a:Asm]
word read-asm
    Asm.size halloc
    let t n a:Asm in
        t n lines a.lines! 65536 smap_new a.labels!
        a.lines@ strlist_len for i in
            a.lines@ i strlist_get
            let b m in
                m and-if b u8@ 32 != end if
                    b m ':' index_of_byte let k in k 0 > if a.labels@ b k i smap_set a.labels! end end
                end
            end
        end
        a
    end
end

[*, a:Asm, label:ptr | len:int] -> [*, line:any | found:bool]
word label-line let a:Asm l n in a.labels@ l n smap_find end end

[* | c:int] -> [* | bool]
word label-char? dup is_alnum? swap 95 == or end

# The assembly from the label of a word on, up to the next word's.  What only
# says where in the program the word is becomes the same: its own labels are
# numbered from 0, a string's label is the string, a quotation's its code.
[*, sb:ptr, a:Asm, name:ptr, name_len:int | depth:int] -> [* | sb:ptr]
word code-of
    strlist_new
    let sb a:Asm w wn depth own in
        a w wn label-line
        let at found in
            found not depth 4 > or if sb "?" strbuf_append w wn strbuf_append own strlist_free ret end
            1 at+!
            while at a.lines@ strlist_len < do
                a.lines@ at strlist_get
                let b n in
                    b n "w_" starts_with? b n "wr_" starts_with? or b n "section" starts_with? or if break end
                    sb a own b n depth code-line 10 strbuf_append_char sb! own!
                end
                1 at+!
            end
        end
        own strlist_free
        sb
    end
end

[*, sb:ptr, a:Asm, own:ptr, line:ptr, len:int | depth:int] -> [*, own:ptr | sb:ptr]
word code-line
    0
    let sb a:Asm own b n depth i in
        while i n < do
            i
            let j in
                while j n < and-if b j + u8@ label-char? end do 1 j+! end
                j i == if sb b i + u8@ strbuf_append_char sb! 1 i+! continue end
                b i + j i -
                let t m in
                    t m "L_" starts_with? if
                        own t m strlist_find
                        let k in
                            k 0 < if own strlist_len k! own t m strlist_push own! end
                            sb "L" strbuf_append k strbuf_append_int sb!
                        end
                    elif t m "S" numbered? if
                        a t m label-line
                        let l found in
                            sb found if a.lines@ l strlist_get m skip-label else t m end strbuf_append sb!
                        end
                    elif t m "w_quot_" numbered? t m "wr_quot_" numbered? or if sb "{" strbuf_append a t m depth 1 + code-of "}" strbuf_append sb!
                    else sb t m strbuf_append sb! end
                end
                j i!
            end
        end
        own sb
    end
end

# The line after so many bytes.
[*, line:ptr, len:int | label_len:int] -> [*, addr:ptr | len:int]
word skip-label let a n k in a k + n k - end end

# Whether the name is START and a number.
[*, name:ptr, len:int, start:ptr | start_len:int] -> [* | bool]
word numbered?
    let a n s sn in
        n sn > and-if a n s sn starts_with? end not if 0 ret end
        a sn + n sn - parse_int nip
    end
end

# The code of the word (as the program's labels name it); "" when it has none.
[*, a:Asm, name:ptr | name_len:int] -> [*, addr:ptr | len:int]
word word-code
    let a:Asm w wn in
        a "w_" w wn str_cat label-line nip not if "" ret end
        1024 strbuf_new a "w_" w wn str_cat 0 code-of
        a "wr_" w wn str_cat label-line nip if a "wr_" w wn str_cat 0 code-of end
        strbuf_detach
    end
end

[*, sl:List(str), addr:ptr | len:int] -> [* | i:int]
word strlist_find let l a n in l strlist_len for i in l i strlist_get a n streq if i ret end end -1 end end

# ---------------------------------------------------------------------------
#  The second way: the fuzzer
# ---------------------------------------------------------------------------

# What the copy of the old word is called.
[*, name:ptr | name_len:int] -> [*, addr:ptr | len:int]
word before-name "__before" str_cat end

# The new text with the old word v in it too, before the new one w, under its
# other name, with the comment that says what it takes.
[*, old:Text, new:Text, w:Word | v:Word] -> [*, addr:ptr | len:int]
word with-old
    let old:Text new:Text w:Word v:Word in
        new.len@ v.end@ + v.start@ - 64 + strbuf_new new.text@ w.start@ strbuf_append
        old.text@ v.start@ + v.kw@ v.start@ - lines
        v.name@ v.name_len@ before-name
        let sb l was wasn in
            l strlist_len for i in
                l i strlist_get trim
                let a n in
                    # (`#NAME [...`, and what modifies it)
                    a n "#" strip_prefix drop v.name@ v.name_len@ strip_prefix drop " [" starts_with? a n "#" starts_with? and if
                        sb "#" strbuf_append was wasn strbuf_append a 1 + v.name_len@ + n 1 - v.name_len@ - strbuf_append
                        10 strbuf_append_char sb!
                    end
                    n and-if a u8@ 35 != end if sb a n strbuf_append 32 strbuf_append_char sb! end
                end
            end
            sb old.text@ v.kw@ + v.name_at@ v.kw@ - strbuf_append was wasn strbuf_append
            old.text@ v.name_at@ + v.name_len@ + v.end@ v.name_at@ - v.name_len@ - strbuf_append "\n\n" strbuf_append
            new.text@ w.start@ + new.len@ w.start@ - strbuf_append strbuf_detach
            was wasn str_free l strlist_free
        end
    end
end

# What `l2 fuzz --same` says of the two words (its messages when it could not
# try).
[*, name:ptr, name_len:int, other:ptr, other_len:int | seconds:int] -> [*, out:ptr, out_len:int | code:int]
word fuzz
    let a n b bn s in
        o_l2 @ o_l2_len @ a-program "fuzz" cmd_arg "--same" cmd_arg a n cmd_arg b bn cmd_arg g_main @ g_main_len @ cmd_arg
        "--compiler" cmd_arg o_compiler @ o_compiler_len @ cmd_arg "--all" cmd_arg "--time" cmd_arg s int>str cmd_arg add-build cmd_capture
        let oa on ea en code in code is? [0 | 1] if oa on else ea en oa on str_cat end code end
    end
end

const VERDICT_SAME 0        # the same code
const VERDICT_ALIKE 1       # no difference found
const VERDICT_OTHER 2       # it does something else
const VERDICT_UNKNOWN 3     # not checked

# What the fuzzer tells of a failure of the word: from `NAME: ` at a line's
# start to its summary ("" when it tells none).
[*, out:ptr, out_len:int, name:ptr | name_len:int] -> [*, addr:ptr | len:int]
word paragraph-of
    let a n w wn in
        a n w wn ": " str_cat starts_with? if 0 elif a n "\n" w wn str_cat ": " str_cat index_of dup 0 >= if 1 + end
        let i in
            i 0 < if "" ret end
            a i + n i -
            let b m in
                b m "\n  found after" index_of let k in b k 0 < if m else k end end trim
            end
        end
    end
end

# How many runs there were.
[*, out:ptr | out_len:int] -> [* | n:int]
word runs-in
    let a n in
        a n " runs in " index_of
        let i in
            i 0 <= if 0 ret end
            i
            let j in
                while j 0 > and-if a j 1 - + u8@ is_digit? end do -1 j+! end
                a j + i j - parse_int drop
            end
        end
    end
end

# As the fuzzer names it: a private word with its file.
[*, name:ptr | name_len:int] -> [*, addr:ptr | len:int]
word shown-name
    let a n in a n "__" starts_with? if g_copy @ g_copy_len @ path_base ":" str_cat a n str_cat else a n end end
end

# Whether the word w does what v did, and in words.
[*, old:Text, new:Text, w:Word, v:Word | seconds:int] -> [*, text:ptr, text_len:int | verdict:int]
word compare
    let old:Text new:Text w:Word v:Word s in
        w.name@ w.name_len@ "main" streq if "it runs the program, and that is not tried" VERDICT_UNKNOWN ret end
        w.twice@ v.twice@ or if "it is defined more than once" VERDICT_UNKNOWN ret end
        g_copy @ g_copy_len @ old new w v with-old write-text
        v.name@ v.name_len@ before-name w.name@ w.name_len@
        let oa on na nn in
            oa on na nn s fuzz
            let a n code in
                code 0 == if a n no-difference VERDICT_ALIKE ret end
                code 1 != if a n why-not VERDICT_UNKNOWN ret end
                a n na nn shown-name paragraph-of
                let b m in
                    m if
                        # (the old word may not do the same twice itself: the time, a random number)
                        oa on oa on s 2 min 1 max fuzz
                        let c k code2 in
                            code2 1 == and-if c k " does not do what " index_of 0 >= end if
                                "it does not do the same twice with one input" VERDICT_UNKNOWN ret
                            end
                        end
                        b m ".l2extract-" getpid as int int>str str_cat ".sl:" str_cat "" replace VERDICT_OTHER ret
                    end
                end
                # (the old word alone fails)
                a n oa on shown-name paragraph-of
                let b m in
                    b m "a system call that is not allowed here: " index_of
                    let i in
                        i 0 >= if "it does more than compute (" b i + 40 + m i - 40 - first-line str_cat ")" str_cat VERDICT_UNKNOWN ret end
                    end
                    # (no run that went well: nothing was compared)
                    a n ", 0 places of the code reached" contains? if
                        "it fails with every input tried (" b m oa on shown-name nip 2 + skip-label crash_brief str_cat ")" str_cat VERDICT_UNKNOWN ret
                    end
                    a n no-difference " (with some inputs it fails, as before)" str_cat VERDICT_ALIKE
                end
            end
        end
    end
end

[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word first-line let a n in a n 10 index_of_byte let i in a i 0 < if n else i end end end end

# And which globals the fuzzer could not compare.
[*, out:ptr | out_len:int] -> [*, addr:ptr | len:int]
word no-difference
    let a n in
        64 strbuf_new "no difference in " strbuf_append a n runs-in strbuf_append_int " runs" strbuf_append
        a n "\n" split let ls in
            ls strlist_len for i in
                ls i strlist_get let l k in l k "  left out: " starts_with? l k "  compared in part: " starts_with? or if "\n" strbuf_append l k trim strbuf_append end end
            end
            ls strlist_free
        end
        strbuf_detach
    end
end

# Why the fuzzer could not try the word: the first sentence of its error.
[*, out:ptr | out_len:int] -> [*, addr:ptr | len:int]
word why-not
    first-error
    let a n in
        # (what imports the file it is imported by: two copies of it are there)
        a n "inconsistently redefined" contains? if "a file it imports imports it, so its copy cannot be tried beside it" ret end
        a n "l2 fuzz: " starts_with? if 9 a+! -9 n+! end
        a n ". " index_of let i in i 0 > if i n! end end
        a n "__before" "" replace
    end
end

# ---------------------------------------------------------------------------
#  The check
# ---------------------------------------------------------------------------

# A line of the result, more lines of the text below it.
[*, name:ptr, name_len:int, text:ptr | text_len:int] -> [*]
word tell
    let a n t tn in
        "  " write_buf a n write_buf ": " write_buf t tn "\n" "\n    " replace "\n    \n" "\n\n" replace puts
    end
end

# The names, commas between them.
[* | words:ptr] -> [*, addr:ptr | len:int]
word names-text
    64 strbuf_new
    let l sb in
        l da_len for i in
            l i da_get let w:Word in sb i if ", " strbuf_append end w.name@ w.name_len@ strbuf_append sb! end
        end
        sb strbuf_str
    end
end

# The words that differ between two texts of the file compared; what is found
# is printed: a line that sums it up, then a line for each word.
[*, old:ptr, old_len:int, new:ptr | new_len:int] -> [* | status:int]
word check-texts
    read-words -rot read-words
    let new:Text old:Text in
        old new changed dup old new rot made
        let words calls in
            words da_len 0 == if "same code: no word differs" puts 0 ret end
            new set-copies not if
                "not checked: " o_program @ o_program_len @ path_base str_cat " does not import the file itself" str_cat puts 2 ret
            end
            old new words calls "-O3" same-code
            let others why whyn in
                why if
                    "not checked: it does not compile by itself: " why whyn str_cat puts
                    2 ret
                end
                # (what -O3 makes of a word depends on its size too: -O1 may
                # show what it hides)
                others da_len if old new others calls "-O1" same-code 2drop others! end
                others da_len 0 == if
                    "same code: " write_buf words names-text write_buf
                    words da_len 1 == if " compiles to what it was" else " compile to what they were" end write_buf
                    calls da_len if ", with " write_buf calls names-text write_buf " inlined" write_buf end
                    "" puts 0 ret
                end
                old new words others compare-all
            end
        end
    end
end

# The words whose code is another at the level with the calls inlined; why:
# the new text does not compile.
[*, old:Text, new:Text, words:ptr, calls:ptr, level:ptr | level_len:int] -> [*, others:ptr, why:ptr|0 | why_len:int]
word same-code
    let old:Text new:Text words calls o on in
        old calls inlined o on assembly
        let a n ok in
            ok not if words a n ret end
            new calls inlined o on assembly
            let b m ok2 in
                # (a word that cannot be inlined: compared as they are)
                ok2 not if new.text@ new.len@ o on assembly ok2! m! b! end
                ok2 not if words b m ret end
                a n b m streq if 8 da_new 0 0 ret end
                a n read-asm b m read-asm 8 da_new
                let l r out in
                    words da_len for i in
                        words i da_get
                        let w:Word in
                            32 strbuf_new
                            w.name@ w.name_len@ "__" starts_with? if g_copy @ g_copy_len @ path_base asm-name ":" asm-name end
                            w.name@ w.name_len@ asm-name
                            let sb in
                                l sb strbuf_str word-code r sb strbuf_str word-code
                                let p pn q qn in
                                    pn 0 != p pn q qn streq and not if out w da_push out! end
                                    pn if p pn str_free end qn if q qn str_free end
                                end
                                sb strbuf_free
                            end
                        end
                    end
                    out 0 0
                end
            end
        end
    end
end

# The others given to the fuzzer; the words' results printed.
[*, old:Text, new:Text, words:ptr | others:ptr] -> [* | status:int]
word compare-all
    strlist_new 8 da_new 0 0
    let old:Text new:Text words others texts verdicts bad unknown in
        words da_len for i in
            words i da_get
            let w:Word in
                others w da_find 0 < if "the same code" VERDICT_SAME else
                    old new w old.words@ w.name@ w.name_len@ word-of o_time @ others da_len / 1 max compare
                end
                let a n v in
                    texts a n strlist_push texts! verdicts v da_push verdicts!
                    v VERDICT_OTHER == if 1 bad+! end v VERDICT_UNKNOWN == if 1 unknown+! end
                end
                g_stopped @ if clean 130 exit end
            end
        end
        bad if "different: " write_buf VERDICT_OTHER words verdicts of-verdict names-text write_buf bad 1 == if " does" else " do" end write_buf " something else now" puts
        elif unknown if "not checked: " write_buf VERDICT_UNKNOWN words verdicts of-verdict names-text puts
        else "no difference found: " write_buf words names-text puts end
        words da_len for i in words i da_get let w:Word in w.name@ w.name_len@ end texts i strlist_get tell end
        bad if 1 elif unknown if 2 else 0 end
    end
end

[*, verdict:int, words:ptr | verdicts:ptr] -> [* | words:ptr]
word of-verdict
    8 da_new
    let v l vs out in l da_len for i in vs i da_get v == if out l i da_get da_push out! end end out end
end

# ---------------------------------------------------------------------------
#  The change
# ---------------------------------------------------------------------------

global g_text           # the file's text
global g_text_len

[*, new:ptr | new_len:int] -> [*]
word show-diff let a n in g_text @ g_text_len @ a n 2 diff_text write_buf end end

# The plan shown, checked, and with --write done.
[* | p:LxPlan] -> [* | status:int]
word change
    let p:LxPlan in
        p.why@ if p.why@ p.whyn@ fail end
        o_inline @ if p lx_inline end
        p.spots@ dup if da_len end o_here @ not and if
            p.spots@ da_len 1 + puti " places" write_buf
        else "1 place" write_buf end
        " in " write_buf g_path @ g_path_len @ path_base puts "" puts
        p o_here @ not lx_apply
        let a n in
            a n show-diff "" puts
            o_no_check @ if 0 else g_text @ g_text_len @ a n check-texts end
            let status in
                o_write @ if
                    status 1 == if "nothing is written" puts
                    else g_path @ g_path_len @ a n file_write_atomic dup 0 < if neg strerror fail end drop "written" puts end
                end
                status
            end
        end
    end
end

# What the lint is run on: the file, or the program of it.  The lint tells
# nothing of the stdlib's own files, so one of them is read as a copy.
[*] -> [*, path:any | len:int]
word linted
    o_program @ if o_program @ o_program_len @ ret end
    g_path @ g_path_len @ "/stdlib/" contains? not if g_path @ g_path_len @ ret end
    g_path @ g_path_len @ path_base temp
    let a n in a n g_text @ g_text_len @ write-text a n end
end

# What the lint finds in the file.
[*] -> [* | list:ptr]
word findings
    linted
    let la ln in
        la ln lint
        let a n in
            # (a copy of the file is the file)
            o_program @ if a n else a n la ln g_path @ g_path_len @ replace end rp_read
        end
    end
end

# The compiler's findings in the program, a line of JSON each.
[*, path:ptr | path_len:int] -> [*, out:ptr | out_len:int]
word lint
    o_compiler @ o_compiler_len @ a-program -rot cmd_arg "--check" cmd_arg "-W" cmd_arg "repeated" cmd_arg
    "--diagnostics-format" cmd_arg "json" cmd_arg add-build
    "-I" cmd_arg g_path @ g_path_len @ path_dir cmd_arg cmd_capture
    let oa on ea en code in
        code 126 > code 0 < or if "cannot run " o_compiler @ o_compiler_len @ str_cat fail end
        ea en oa on str_cat
        let a n in
            code if
                a n lines
                let l in
                    l strlist_len for i in
                        l i strlist_get 2dup "\"severity\":\"error\"" contains? if
                            json_parse "message" json_get json_str "the file does not compile: " 2swap str_cat fail
                        else 2drop end
                    end
                end
                "the file does not compile" fail
            end
            a n
        end
    end
end

# Those with a place in the file.
[* | list:ptr] -> [* | list:ptr]
word in-file
    8 da_new
    let l out in l da_len for i in l i da_get dup g_path @ g_path_len @ rp_here if out swap da_push out! else drop end end out end
end

[* | list:ptr] -> [* | status:int]
word list-findings
    let l in
        l da_len 0 == if "nothing is repeated" puts 0 ret end
        l da_len for i in
            l i da_get
            let f:RpFind in
                i 1 + puti ". " write_buf f g_path @ g_path_len @ rp_what 2dup puts str_free
                0
                let told in
                    f.places@ da_len for k in
                        f.places@ k da_get
                        let p:RpPlace in
                            "     " write_buf p.path@ p.pathn@ shorter write_buf ":" write_buf p.line@ puti ":" write_buf p.col@ puti
                            # (what is there, once)
                            told not if p g_path @ g_path_len @ rp_in? if "  " write_buf g_text @ g_text_len @ p.line@ line-text write_buf 1 told! end end
                            "" puts
                        end
                    end
                end
            end
        end
        0
    end
end

# The path from the working directory when it is under it.
[*, path:ptr | len:int] -> [*, path:ptr | len:int]
word shorter
    getcwd "/" str_cat
    let a n c cn in a n c cn starts_with? if a cn + n cn - else a n end end
end

# The line's text.
[*, text:ptr, len:int | line:int] -> [*, addr:ptr | len:int]
word line-text
    let a n l in
        a n l 1 rp_offset let at in a at + n at - first-line trim end
    end
end

# What is before the first such byte, and after it ("" when there is none).
[*, text:ptr, len:int | byte:int] -> [*, a:ptr, a_len:int, b:ptr, b_len:int | found:int]
word cut-at
    let a n c in
        a n c index_of_byte
        let i in i 0 < if a n "" 0 else a i a i + 1 + n i - 1 - 1 end end
    end
end

# LINE[:COL][-LINE[:COL]] as places in the text: whole lines without columns,
# the last column included.
[*, range:ptr | range_len:int] -> [*, from:int | to:int]
word take-lines
    let a n in
        a n '-' cut-at not if 2drop a n end
        let x xn y yn in
            g_text @ g_text_len @ x xn 1 place-of g_text @ g_text_len @ y yn 0 place-of 2dup >= if a n " is no part of the file" str_cat fail end
        end
    end
end

[*, text:ptr, len:int, place:ptr, place_len:int | first:int] -> [* | at:int]
word place-of
    let a n p pn first in
        p pn ':' cut-at
        let l ln c cn has in
            l ln parse_int not if "LINES is 12, 12-15 or 12:5-14:20, not " p pn str_cat fail end
            let line in
                has if
                    c cn parse_int not if "no column: " p pn str_cat fail end
                    first if a n rot line swap rp_offset else 1 + a n rot line swap rp_offset end
                else
                    a n first if line else line 1 + end 1 rp_offset
                end
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  The command line
# ---------------------------------------------------------------------------

[*, option:ptr | len:int] -> [* | bool]
word takes-value?
    let a n in
        "--time --program --at --compiler --l2 -I -D -l -L" split_ws
        let l in l a n strlist_contains? l strlist_free end
    end
end

[*] -> [*]
word take-args
    strlist_new g_args! strlist_new o_build! strlist_new g_copies! 6 o_time!
    1
    let i in
        while i argc < do
            i arg 1 i+!
            let a n in
                a n is? ["--help" | "-h"] if usage puts 0 exit end
                a n "--repeated" streq if 1 o_repeated!
                elif a n "--check" streq if 1 o_check!
                elif a n "--write" streq if 1 o_write!
                elif a n "--inline" streq if 1 o_inline!
                elif a n "--here" streq if 1 o_here!
                elif a n "--no-check" streq if 1 o_no_check!
                elif a n takes-value? if
                    i argc >= if a n " needs a value" str_cat fail end
                    i arg 1 i+!
                    let v vn in
                        a n "--time" streq if v vn parse_int not if "--time is a number of seconds" fail end o_time!
                        elif a n "--program" streq if v vn path_abs o_program_len! o_program!
                        elif a n "--at" streq if v vn path_abs o_at_len! o_at!
                        elif a n "--compiler" streq if v vn o_compiler_len! o_compiler!
                        elif a n "--l2" streq if v vn o_l2_len! o_l2!
                        else o_build @ a n strlist_push v vn strlist_push o_build! end
                    end
                elif a n "-I" starts_with? a n "-D" starts_with? or a n "-l" starts_with? or a n "-L" starts_with? or if o_build @ a n strlist_push o_build!
                elif a n "-" starts_with? n 1 > and if "there is no option " a n str_cat " (l2 extract --help lists them)" str_cat fail
                else g_args @ a n strlist_push g_args! end
            end
        end
    end
end

# The compiler and the l2 there are, when none is given: those of this tree.
[*] -> [*]
word set-programs
    _ll_set_root
    o_compiler @ 0 == if
        ll_root @ ll_root_n @ "selfhost/l2s" path_join 2dup is_file? not if 2drop "l2s" end o_compiler_len! o_compiler!
    end
    o_l2 @ 0 == if
        ll_root @ ll_root_n @ "build/l2" path_join 2dup is_file? not if 2drop "l2" end o_l2_len! o_l2!
    end
end

[*, path:ptr | path_len:int] -> [*]
word set-file path_abs g_path_len! g_path! g_path @ g_path_len @ read-text g_text_len! g_text! end

[*, least:int | most:int] -> [*]
word arg-count
    let lo hi in g_args @ strlist_len dup lo < swap hi > or if "wrong arguments: l2 extract --help tells them" fail end end
end

[*] -> [* | status:int]
word run-repeated
    1 3 arg-count
    g_args @ 0 strlist_get set-file
    findings in-file
    let l in
        g_args @ strlist_len 1 == if l list-findings ret end
        g_args @ 1 strlist_get parse_int
        let k ok in
            ok k 1 >= and k l da_len <= and not if
                "there is no number " g_args @ 1 strlist_get str_cat " (without it the findings are listed)" str_cat fail
            end
            g_path @ g_path_len @ g_text @ g_text_len @ ll_analyse
            l k 1 - da_get
            let f:RpFind in
                g_args @ strlist_len 3 == if g_args @ 2 strlist_get else "" end
                let na nn in
                    f.call@ 0 == if na nn check-name end
                    f g_path @ g_path_len @ na nn rp_plan
                end
                f g_path @ g_path_len @ rp_elsewhere
                let more in more if more puti " of its places are in other files, which this does not change; " write_buf end end
                change
            end
        end
    end
end

[*, name:ptr | name_len:int] -> [*]
word check-name lx_name_ok let w wn in w if w wn fail end end end

[*] -> [* | status:int]
word run-lines
    3 3 arg-count
    g_args @ 0 strlist_get set-file
    g_path @ g_path_len @ g_text @ g_text_len @ ll_analyse
    g_args @ 2 strlist_get check-name
    g_args @ 1 strlist_get take-lines g_args @ 2 strlist_get lx_plan
    let p:LxPlan in
        p.why@ 0 == o_here @ not and if p lx_repeats drop end
        p change
    end
end

[*] -> [* | status:int]
word run-check
    2 2 arg-count
    o_at @ if o_at @ o_at_len @ else g_args @ 1 strlist_get path_abs end g_path_len! g_path!
    g_args @ 0 strlist_get read-text g_args @ 1 strlist_get read-text check-texts
end

[*] -> [* | status:int]
word main
    take-args set-programs
    SIGINT on-stop.cb signal_handle ignore SIGTERM on-stop.cb signal_handle ignore
    o_check @ if run-check elif o_repeated @ if run-repeated else run-lines end
    clean
end
