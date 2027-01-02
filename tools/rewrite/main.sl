# l2rewrite: search and replace by structure over a project (`l2 rewrite`,
# `l2 find`; tools/rewrite/rules.sl, which says what a pattern is)
#
#   l2rewrite [OPTIONS] PATTERN REPLACEMENT [FILE|DIR]...
#   l2rewrite --find [OPTIONS] PATTERN [FILE|DIR]...
#
# The exit status is grep's: 0 when there are places, 1 when there are none,
# 2 for an error.

import stdlib.sl
import term.sl
import bufio.sl
import rules.sl
import diff.sl
import process.sl
import ../shared/whole.sl
import lang/short_circuit.sl
import lang/is.sl

[*] -> [*, addr:ptr | len:int]
word usage
    "l2 rewrite: search and replace by structure over a project.

    l2 rewrite [OPTIONS] PATTERN REPLACEMENT [FILE|DIR]...
    l2 find [OPTIONS] PATTERN [FILE|DIR]...

Without a FILE or DIR: the *.sl files under the working directory (not in
build, node_modules and names that start with a dot).  `l2 rewrite` shows
what would change as a diff; with --write it changes the files.

    PATTERN          tokens of L2 with holes; the line breaks and comments between
                     them do not matter:
      $x             one token (no word that opens, parts or ends a block)
      $x:int         one of a kind: int float number string char literal ident
      $$body         any number of whole nodes: tokens, blocks with their end
      $x!  p.$f@     a hole as a part of a word
      $_  $$_        a hole without a name; the same name twice: the same tokens
      \\$x            the word $x itself
    REPLACEMENT      tokens, with the pattern's holes; \"\" removes the place

    --write          write the files
    -i               ask for each place (y yes, n no, a all the rest, q no more)
    --in WORD        only in the definition of WORD
    --files          only the names of the files
    --check          say where the stack effect of a definition is another
                     afterwards, and compile the files: one that does not compile
                     any more is an error, and with --write nothing stays written
    --opener WORD    WORD opens a block that an end closes (one your code makes a
                     block opener; what the file itself says and the standard
                     library's are known)
    --compiler PATH  the compiler for that (l2s)

    l2 rewrite 'dup 0 ==' '0=?'
    l2 rewrite '$x 1 + $x!' '1 $x+!' src
    l2 find 'if $$a else end'

Exit status: 0 when there are places, 1 when there are none, 2 for an error."
end

global o_find
global o_write
global o_ask
global o_files
global o_check
global o_in
global o_in_n
global o_compiler
global o_compiler_n
global g_rule:Lrw              # what is looked for
global g_color
global g_status
global g_places                # how many places there are,
global g_kept                  # and how many of them are to be replaced
global g_changes:List(Change)  # the files that change
global g_input:BufReader       # the answers
global g_quit                  # q was answered
global g_all                   # a was

# A file that changes.
struct Change
    field path ptr
    field pathn int
    field old ptr
    field oldn int
    field new ptr
    field newn int
    field places int
    field effects ptr       # its definitions' effects before (0: it did not compile then)
end

[*] -> [*, addr:ptr | len:int]
word my-name o_find @ if "l2 find: " else "l2 rewrite: " end end

[*, text:ptr | len:int] -> [*]
word give-up my-name 2swap str_cat eputs 2 exit end

[*, text:ptr | len:int] -> [*]
word say-error my-name 2swap str_cat eputs 2 g_status! end

[* | code:int] -> [*]
word sgr g_color @ if term_sgr else drop end end

# ---------------------------------------------------------------------------
#  What is shown
# ---------------------------------------------------------------------------

# The change as a unified diff.
[*, path:ptr, path_len:int, old:ptr, old_len:int, new:ptr | new_len:int] -> [*]
word show-diff
    let p pn o on t tn in
        SGR_BOLD sgr p pn p pn "--- %s\n+++ %s\n" printf SGR_RESET sgr
        o on diff_keep_lines t tn diff_keep_lines
        let a b in
            a b diff_lines
            let edits in
                1024 strbuf_new a b edits 3 diff_unified
                edits diff_free
                let sb in
                    g_color @ if sb strbuf_str show-colored else sb strbuf_str write_buf end
                    sb strbuf_free
                end
            end
            a strlist_free b strlist_free
        end
    end
end

[*, text:ptr | len:int] -> [*]
word show-colored
    lines
    let ls in
        ls strlist_len for i in
            ls i strlist_get
            let l n in
                n if l u8@ else 0 end
                let c in
                    c '-' == if SGR_RED sgr elif c '+' == if SGR_GREEN sgr elif c '@' == if SGR_CYAN sgr end
                    l n write_buf
                    c is? ['-' | '+' | '@'] if SGR_RESET sgr end
                    cr
                end
            end
        end
        ls strlist_free
    end
end

# The line of the text a byte is on.
[*, text:ptr, len:int | pos:int] -> [*, start:int | end:int]
word line-around
    let a n pos in
        pos
        while dup 0 > and-if a over 1 - + u8@ 10 != end do 1 - end
        a pos + n pos - 10 index_of_byte
        dup 0 < if drop n else pos + end
    end
end

# PATH:LINE:COLUMN:
[*, path:ptr, path_len:int | pl:LrwPlace] -> [*]
word show-where
    let p pn pl:LrwPlace in
        SGR_MAGENTA sgr p pn write_buf SGR_RESET sgr
        pl.line@ 1 + pl.col@ 1 + ":%d:%d:" printf
    end
end

# A place found: where, and the line it starts on.
[*, path:ptr, path_len:int, text:ptr, len:int | pl:LrwPlace] -> [*]
word show-found
    let p pn t tn pl:LrwPlace in
        p pn pl show-where
        t tn pl.start@ line-around
        let from to in
            pl.end@ to min
            let stop in
                " " write_buf t from + pl.start@ from - ltrim write_buf
                SGR_BOLD sgr SGR_RED sgr t pl.start@ + stop pl.start@ - write_buf SGR_RESET sgr
                t stop + to stop - write_buf cr
            end
        end
    end
end

# A place and what would be there instead: the lines it is on.
[*, path:ptr, path_len:int, text:ptr, len:int | pl:LrwPlace] -> [*]
word show-place
    let p pn t tn pl:LrwPlace in
        p pn pl show-where cr
        t tn pl.start@ line-around drop
        t tn pl.end@ line-around nip
        let from to in
            64 strbuf_new "-" strbuf_append t from + to from - "\n" "\n-" replace strbuf_append "\n+" strbuf_append
            64 strbuf_new t from + pl.start@ from - strbuf_append pl.text@ pl.textn@ strbuf_append
            t pl.end@ + to pl.end@ - strbuf_append strbuf_detach
            "\n" "\n+" replace strbuf_append
            let sb in sb strbuf_str show-colored sb strbuf_free end
        end
    end
end

# What is answered to a question (q at the input's end).
[*] -> [* | byte:int]
word answer
    begin
        "Replace this one? [y,n,a,q] " write_buf
        g_input@ br_line
        let a n ok in
            ok not if cr 'q' ret end
            a n trim
            let l ln in
                ln 1 == if l u8@ "ynaq" 2 pick index_of_byte 0 >= if ret end drop end
            end
        end
        "y: replace it, n: leave it, a: replace it and all that follow, q: leave it and all that follow" puts
    again
end

# ---------------------------------------------------------------------------
#  A file
# ---------------------------------------------------------------------------

# Each place asked about (-i): those not to be replaced marked.
[*, places:ptr, path:ptr, path_len:int, text:ptr | len:int] -> [*]
word ask-places
    let list p pn t tn in
        list da_len for i in
            list i da_get
            let pl:LrwPlace in
                pl lrw_changes? not if continue end
                g_quit @ if 1 pl.off! continue end
                g_all @ if continue end
                p pn t tn pl show-place
                answer
                let c in
                    c is? ['n' | 'q'] if 1 pl.off! end
                    c 'q' == if 1 g_quit! end
                    c 'a' == if 1 g_all! end
                end
            end
        end
    end
end

# The file's places shown, or its change noted.
[*, path:ptr | path_len:int] -> [*]
word search-file
    let p pn in
        p pn file_read
        let t tn err in
            err if t tn str_free p pn "cannot read %s" sprintf say-error ret end
            # (binary, or without the pattern's words)
            g_rule@ t tn lrw_may? not if t tn str_free ret end
            g_rule@ t tn o_in @ o_in_n @ lrw_scan
            let list in
                list da_len 0 == if t tn str_free ret end
                list da_len g_places+!
                o_find @ if
                    o_files @ if p pn puts else
                        list da_len for i in p pn t tn list i da_get show-found end
                    end
                    t tn str_free ret
                end
                o_ask @ if list p pn t tn ask-places end
                lrw_outer
                let n in
                    n 0 == if t tn str_free ret end
                    n g_kept+!
                    Change.size halloc
                    let c:Change in
                        p c.path! pn c.pathn! t c.old! tn c.oldn! n c.places! 0 c.effects!
                        lrw_result c.newn! c.new!
                        g_changes@ c da_push g_changes!
                    end
                end
            end
        end
    end
end

# An error when no file defines --in's word.
[* | files:ptr] -> [*]
word check-in
    let files in
        files strlist_len for i in
            files i strlist_get file_read
            let t tn err in
                err 0 == and-if t tn o_in @ o_in_n @ lrw_defines? end
                t tn str_free
                if ret end
            end
        end
        o_in @ o_in_n @ "no definition of %s" sprintf say-error
    end
end

# ---------------------------------------------------------------------------
#  --check
# ---------------------------------------------------------------------------

# The file compiled (nothing written) with the option.
[*, path:ptr, path_len:int, option:ptr | option_len:int] -> [*, out:ptr, out_len:int, err:ptr, err_len:int | code:int]
word compile
    let p pn o on in
        o_compiler @ o_compiler_n @ cmd_new p pn cmd_arg o on cmd_arg "--artifact" cmd_arg "obj" cmd_arg
        cmd_capture
    end
end

# The file's definitions, each as l2s --emit-effects has it: NAME IN OUT
# FILE:LINE (the lines of the file alone); 0 when it does not compile.
[*, path:ptr | path_len:int] -> [* | sl:List(str)|0]
word effects-of
    let p pn in
        p pn "--check" compile
        let o on e en code in
            o on str_free e en str_free
            code 0 < if o_compiler @ o_compiler_n @ "cannot run the compiler %s (--compiler PATH)" sprintf give-up end
            code if 0 ret end
        end
        p pn "--emit-effects" compile
        let o on e en code in
            e en str_free
            p pn realpath ignore ":" str_cat
            let w wn in
                strlist_new
                o on lines
                let sl ls in
                    ls strlist_len for i in
                        ls i strlist_get split_ws
                        let f in
                            f strlist_len 4 >= and-if f 3 strlist_get w wn starts_with? end if
                                sl ls i strlist_get strlist_push sl!
                            end
                            f strlist_free
                        end
                    end
                    ls strlist_free
                    sl
                end
            end
        end
    end
end

[*, in:ptr, in_len:int, out:ptr | out_len:int] -> [*, addr:ptr | len:int]
word effect-text
    let a an b bn in
        b bn "noreturn" streq if a an "takes %s and does not return" sprintf ret end
        a an b bn "takes %s and leaves %s" sprintf
    end
end

# Each definition whose effect is another now.
[*, path:ptr, path_len:int, before:ptr | after:ptr] -> [*]
word compare-effects
    let p pn before after in
        before strlist_len after strlist_len min for i in
            before i strlist_get split_ws after i strlist_get split_ws
            let a b in
                defer a strlist_free b strlist_free end
                a 0 strlist_get b 0 strlist_get streq not if ret end
                a 1 strlist_get b 1 strlist_get streq a 2 strlist_get b 2 strlist_get streq and if continue end
                b 1 strlist_get "?" streq b 2 strlist_get "?" streq or if continue end
                a 1 strlist_get "?" streq a 2 strlist_get "?" streq or if continue end
                b 3 strlist_get 2dup ":" last_index_of 1 +
                let l ln at in
                    b 1 strlist_get b 2 strlist_get effect-text a 1 strlist_get a 2 strlist_get effect-text
                    let now:str was:str in
                        p pn l at + ln at - b 0 strlist_get now was "%s:%s: warning: %s %s, before the change it %s\n" eprintf
                        now str_free was str_free
                    end
                end
            end
        end
    end
end

# A pattern as code of its own, for its stack effect: a value for each hole
# for one token, nothing for one for several; "" when a hole is a part of a
# word.
[* | parts:ptr] -> [*, text:ptr | len:int]
word sample
    let parts in
        64 strbuf_new
        let sb in
            parts da_len for i in
                parts i da_get
                let p:LrwPart in
                    p.pren@ p.sufn@ + if "" ret end
                    p.kind@ LRW_TOKEN == if sb p.text@ p.textn@ strbuf_append drop
                    elif p.kind@ LRW_HOLE == if
                        sb p.con@ p.conn@ "string" streq if "\"\"" elif p.con@ p.conn@ "float" streq if "0.0" else "0" end
                        strbuf_append drop
                    end
                    sb 32 strbuf_append_char drop
                end
            end
            sb strbuf_str
        end
    end
end

# A warning when the pattern and the replacement have different effects (as
# code of their own; nothing when one of them is none).
[*] -> [*]
word check-rule
    g_rule@
    let r:Lrw in
        r.pat@ sample r.rep@ sample
        let a an b bn in
            an 0 == r.rep@ da_len and-if bn 0 == end or if ret end
            "TMPDIR" getenv not if 2drop "/tmp" end "l2rewrite-" path_join getpid as int int>str str_cat ".sl" str_cat
            let p pn in
                p pn a an b bn "import stdlib.sl\nword before %s\nend\nword after %s\nend\nword main end\n" sprintf
                file_write if p pn unlink ignore ret end
                p pn effects-of
                let sl in
                    p pn unlink ignore
                    sl 0 == if ret end
                    sl strlist_len 2 < if ret end
                    sl 0 strlist_get split_ws sl 1 strlist_get split_ws
                    let f g in
                        f 1 strlist_get "?" streq g 1 strlist_get "?" streq or if ret end
                        f 1 strlist_get g 1 strlist_get streq f 2 strlist_get g 2 strlist_get streq and if ret end
                        f 1 strlist_get f 2 strlist_get effect-text g 1 strlist_get g 2 strlist_get effect-text
                        "l2 rewrite: warning: the pattern %s, the replacement %s" sprintf eputs
                    end
                end
            end
        end
    end
end

# What the files that change are before the change.
[*] -> [*]
word check-before
    g_changes@ da_len for i in
        g_changes@ i da_get
        let c:Change in
            c.path@ c.pathn@ effects-of c.effects!
            c.effects@ 0 == if
                c.path@ c.pathn@ "%s: does not compile by itself as it is, so it is not checked\n" eprintf
            end
        end
    end
end

# The changed text, which is in the file at path, compiled and its
# definitions' effects compared.
[*, c:Change, path:ptr | path_len:int] -> [* | ok:bool]
word check-changed
    let c:Change p pn in
        c.effects@ 0 == if 1 ret end
        p pn effects-of
        let after in
            after if c.path@ c.pathn@ c.effects@ after compare-effects 1 ret end
        end
        p pn "--check" compile
        let o on e en code in
            e en p pn c.path@ c.pathn@ replace ewrite_buf
            c.path@ c.pathn@ "%s does not compile any more" sprintf say-error
        end
        0
    end
end

# The files that would change checked: each as a copy beside it.
[*] -> [*]
word check-shown
    g_changes@ da_len for i in
        g_changes@ i da_get
        let c:Change in
            c.effects@ 0 == if continue end
            getpid ".l2rewrite-%d.sl" sprintf let name:str in c.path@ c.pathn@ path_dir name path_join name str_free end
            let p pn in
                p pn c.new@ c.newn@ file_write if
                    "cannot write " p pn str_cat let what:str in what say-error what str_free end p pn unlink ignore continue
                end
                c p pn check-changed drop
                p pn unlink ignore  p pn str_free
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  The command
# ---------------------------------------------------------------------------

# The files written; with --check none stays written when one of them does
# not compile any more.
[*] -> [*]
word write-changes
    1
    let ok in
        g_changes@ da_len for i in
            g_changes@ i da_get
            let c:Change in
                c.path@ c.pathn@ c.new@ c.newn@ write_whole if
                    "cannot write " c.path@ c.pathn@ str_cat let what:str in what say-error what str_free end 0 c.places!
                end
            end
        end
        o_check @ if
            g_changes@ da_len for i in
                g_changes@ i da_get
                let c:Change in c c.path@ c.pathn@ check-changed ok and ok! end
            end
            ok not if
                1 let all in
                    g_changes@ da_len for i in
                        g_changes@ i da_get
                        let c:Change in
                            c.places@ and-if c.path@ c.pathn@ c.old@ c.oldn@ write_whole end if
                                c.path@ c.pathn@ "cannot write %s as it was: it stays changed" sprintf let what:str in what say-error what str_free end 0 all!
                            end
                        end
                    end
                    all if "nothing is changed" say-error end
                end
                ret
            end
        end
        g_changes@ da_len for i in
            g_changes@ i da_get
            let c:Change in
                c.places@ if
                    o_files @ if c.path@ c.pathn@ puts else c.path@ c.pathn@ c.places@ dup 1 == if "" else "s" end "%s: %d place%s\n" printf end
                end
            end
        end
    end
end

[*] -> [*]
word show-changes
    g_changes@ da_len for i in
        g_changes@ i da_get
        let c:Change in
            o_files @ if c.path@ c.pathn@ puts else c.path@ c.pathn@ c.old@ c.oldn@ c.new@ c.newn@ show-diff end
        end
    end
    o_check @ if check-shown end
    o_files @ not if
        g_kept @ g_kept @ 1 == if "" else "s" end g_changes@ da_len dup 1 == if "" else "s" end g_kept @ 1 == if "it" else "them" end
        "%d place%s in %d file%s; --write changes %s" sprintf eputs
    end
end

# The options read; the other arguments.
[*] -> [* | names:ptr]
word read-options
    "l2s" o_compiler_n! o_compiler!
    strlist_new 1 0
    let names i rest in
        while i argc < do
            i arg 1 i+!
            let a n in
                a n 32 index_of_byte 0 >= n 0 == or n 1 == or rest or if names a n strlist_push names! continue end
                a n "--" streq if 1 rest! continue end
                a n is? ["-h" | "--help"] if usage puts 0 exit end
                a n "--find" streq if 1 o_find! continue end
                a n "--write" streq if 1 o_write! continue end
                a n "-i" streq if 1 o_ask! 1 o_write! continue end
                a n "--files" streq if 1 o_files! continue end
                a n "--check" streq if 1 o_check! continue end
                a n is? ["--in" | "--compiler" | "--opener"] if
                    i argc >= if a n "%s needs an argument" sprintf give-up end
                    i arg a n "--in" streq if o_in_n! o_in! elif a n "--opener" streq if lrw_opener
                    else o_compiler_n! o_compiler! end
                    1 i+! continue
                end
                a u8@ '-' == a 1 + u8@ dup '-' == swap is_alpha? or and if
                    a n o_find @ if "find" else "rewrite" end
                    "there is no option %s (l2 %s --help lists them; after -- it is a pattern)" sprintf give-up
                end
                names a n strlist_push names!
            end
        end
        names
    end
end

word main
    1 term_color? g_color!
    read-options
    let names in
        o_find @ if 1 else 2 end
        let k in
            names strlist_len k < if usage eputs 2 exit end
            # (the replacement forgotten: the file's name would be it)
            o_find @ not names strlist_len 2 == and if
                names 1 strlist_get 2dup ".sl" ends_with? if exists? else 2drop 0 end if
                    names 1 strlist_get "the replacement is missing (%s is a file): l2 rewrite PATTERN REPLACEMENT [FILE|DIR]..., or l2 find PATTERN" sprintf give-up
                end
            end
            names 0 strlist_get o_find @ if "" 0 else names 1 strlist_get 1 end lrw_compile g_rule!
            g_rule@
            let r:Lrw in r.why@ if r.why@ r.whyn@ give-up end end
            strlist_new
            let paths in
                names strlist_len k - for i in paths names i k + strlist_get strlist_push paths! end
                paths strlist_len 0 == if paths "." strlist_push paths! end
                paths lrw_files
                let files missing in
                    missing 0 >= if paths missing strlist_get "there is no %s" sprintf give-up end
                    16 da_new g_changes! 0 4096 br_new g_input!
                    files strlist_len for i in files i strlist_get search-file end
                    g_places @ 0 == o_in_n @ 0 > and if files check-in end
                    # (a script sees it by the exit status)
                    g_places @ 0 == g_status @ 0 == and and-if 2 as Fd isatty end if
                        my-name files strlist_len dup 1 == if "" else "s" end "%sno place like that in %d file%s\n" sprintf let said:str in said ewrite_buf said str_free end
                    end
                end
            end
        end
    end
    o_find @ o_check @ not or not if check-rule check-before end
    o_find @ not g_changes@ da_len 0 > and if o_write @ if write-changes else show-changes end end
    g_status @ if g_status @ exit end
    o_ask @ if g_kept else g_places end @ 0 == exit
end
