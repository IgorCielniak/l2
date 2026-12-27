# l2find: finds words by an example of what they do (`l2 find '3 4 -> 7'`)
#
#   selfhost/l2s tools/l2find.sl -o build/l2find        (`l2 find` builds it)
#   build/l2find '3 4 -> 7' [FILE.sl] [OPTIONS]
#
# It builds a program of the library's words and those of FILE, or of the
# project, with stdlib/plugins/find.sl, and runs it with the examples.  The
# program stays in ~/.cache/l2/find, so the next search has it at once.
# stdlib/find.sl is what tries the words, and keeps them from doing harm.

import stdlib.sl
import str.sl
import strbuf.sl
import fs.sl
import hash.sl
import process.sl
import errno.sl
import float.sl
import ../libs/l2cache.sl
import short_circuit.sl
import is.sl

#usage [*] -> [*, addr | len]
word usage
    "l2 find EXAMPLE [FILE] [OPTIONS]    the words that do what the example says

  l2 find '3 4 -> 7'
  l2 find '\"hello\" -> \"HELLO\"'
  l2 find '[3 1 2] -> [1 2 3]'
  l2 find '3 4 -> 7 ; 5 5 -> 10'     several examples: what fits all of them

Before the arrow are the values a word is given, after it those it leaves:
numbers, \"texts\", 'c' and [1 2 3], a list.  The library's words are tried, and
those of FILE, or of the project (project.sl) when there is one here or above.
When no single word does it, short programs are looked for: `3 4 -> 14` is
`+ 2 *`.  What was found is then tried with other values: words that do not
agree on them are shown apart, with an example of what they do.  A word that could do harm is not tried: nothing here writes a file or
starts a program.

  --most N            programs of at most N words (3; at most 4)
  --time S            how long, in seconds (5)
  --show N            how many are shown (10)
  --words             the words that are tried, instead of a search
  --compiler PATH     the compiler (l2s)

Other options go to the compiler (-I DIR, -D NAME ...).  The exit status is 0
when something was found, 1 when nothing was, 2 when it could not be tried.
(`l2 find PATTERN` with a pattern of code looks for places in files: see
`l2 rewrite --help`.)"
end

global g_text           # the examples (strbuf.sl)
global g_file           # the user's program (a path), or 0
global g_filen
global g_compiler
global g_compilern
global g_build          # options for the compiler (a string list)
global g_run            # options for the program

#fail [*, addr | len] -> [*]
# The message on stderr, and exit status 2.
word fail "l2 find: " ewrite_buf eputs 2 exit end

#next-arg [*, i | what:str] -> [*, addr | len]
# The argument after argument i.
word next-arg
    let i a n in
        i 1 + argc >= if a n " needs a value" str_cat fail end
        i 1 + arg
    end
end

#one-of? [*, word:str | words:str] -> [* | flag]
word one-of?
    let w:str words:str in " " words str_cat " " str_cat " " w str_cat " " str_cat contains? end
end

#take-args [*] -> [*]
word take-args
    strlist_new g_build! strlist_new g_run! 64 strbuf_new g_text!
    1 0 let i words in
        while i argc < do
            i arg i 1 + let a n k in
                a n is? ["--help" | "-h"] if usage puts 0 exit end
                a n "--words" streq if 1 words! g_run @ a n strlist_push g_run!
                elif a n "--time --most --show" one-of? if g_run @ a n strlist_push i a n next-arg strlist_push g_run! 1 k+!
                elif a n "--compiler" streq if i a n next-arg g_compilern! g_compiler! 1 k+!
                elif a n "-" starts_with? n 1 > and a n "->" streq not and a n parse_int nip not and a n str>float nip not and a n " " contains? not and if
                    g_build @ a n strlist_push g_build!
                    a n "-I -D -U -L -l -W -p --plugin" one-of? if g_build @ i a n next-arg strlist_push g_build! 1 k+! end
                elif a n ".sl" ends_with? a n "\"" starts_with? not and if
                    g_file @ if a n " is one file too many" str_cat fail end
                    n g_filen! a g_file!
                else g_text @ a n strbuf_append " " strbuf_append drop end
                k i!
            end
        end
        g_text @ strbuf_len 0 == words not and if "no example given: l2 find '3 4 -> 7' (l2 find --help tells more)" fail end
    end
end

#project-of [*, dir | dir_len] -> [*, addr, len | found]
# The project.sl in the directory or one above it.
word project-of
    path_abs let d n in
        begin
            d n "project.sl" path_join let p pn in p pn is_file? if p pn 1 ret end end
            d n "/" streq if 0 0 0 ret end
            d n path_dir n! d!
        again
    end
end

#program-dir [*] -> [*, addr, len | ours]
# Where the program is built: the cache's directory for the file and the compiler; ours: a
# temporary one, to be removed, as there is no other place to write to.
word program-dir
    65 alloc let hex in
        g_file @ if g_file @ g_filen @ else "" end "\n" str_cat g_compiler @ g_compilern @ str_cat
        g_build @ strlist_len for i in
            let before:str in
                before "\n" str_cat let line:str in line g_build @ i strlist_get str_cat line str_free end
                before str_free
            end
        end
        hex sha256_hex drop 16 let h hn in
            cache_home dup if "l2/find" path_join h hn path_join end let d n in
                # (held until this process ends)
                n 0 == or-if d n cache_use 0 < end if
                    "l2find" mkdtemp 0 < if "cannot make a temporary directory" fail end 1
                else cache_clean_sometimes d n 0 end
            end
        end
    end
end

#write-new [*, path:str | text:str] -> [*]
# The file with the text; one that has it already keeps its time, so that
# what was built from it is not built again.
word write-new
    let p:str t:str in
        p is_file? if p file_read if t streq if ret end else 2drop end end
        p t file_write_atomic 0 < if "cannot write " p str_cat fail end
    end
end

#fresh? [* | dir:str] -> [* | flag:flag]
# Whether the program is there and nothing it was made from changed.
word fresh?
    let d:str in
        d "find" path_join let p:str in
            p is_file? not if 0 ret end
            g_compiler @ g_compilern @ let c:str in c is_file? if c file_mtime_ns p file_mtime_ns >= if 0 ret end end end
            p cmd_new "--fresh" cmd_arg dup cmd_run swap cmd_free 0 ==
        end
    end
end

#build-program [*, dir:str, cwd:str | whole] -> [*, ok:flag | said:str]
# The program in the directory: with all of the library, or only what FILE
# imports of it; what the compiler said when it cannot be built.  (Another
# search may build it at the same time, or run it: it is made beside and moved there.)
word build-program
    let d:str cwd:str whole in
        "word main 0 end\n" whole if "import find_all.sl\n" str_cat end
        g_file @ if "import " str_cat g_file @ g_filen @ str_cat "\n" str_cat end
        let text:str in d "words.sl" path_join text write-new end
        d "build-" getpid as int int>str str_cat path_join let tmp:str in
            g_compiler @ g_compilern @ cmd_new "L2_COMMAND" "find" cmd_env
            d "words.sl" path_join cmd_arg "-p" cmd_arg "find" cmd_arg
            g_build @ strlist_len for i in g_build @ i strlist_get cmd_arg end
            "--temp-dir" cmd_arg tmp cmd_arg "-o" cmd_arg tmp "find" path_join cmd_arg
            cwd nip if cwd cmd_cwd end
            dup cmd_capture let cmd ta tn ea en code in
                cmd cmd_free
                code 0 == and-if tmp "find" path_join d "find" path_join rename 0 == end
                tmp rm_tree ignore
                ta tn ea en str_cat
            end
        end
    end
end

#errors-only [* | said:str] -> [*]
# The compiler's messages from the first error on, to stderr.
word errors-only
    let a n in
        a n "error" starts_with? if 0 else a n "\nerror" index_of 1 + end let i in a i + n i - ewrite_buf end
    end
end

#main [*] -> [* | status:int]
word main
    take-args
    g_compiler @ 0 == if "selfhost/l2s" is_file? if "selfhost/l2s" path_abs else "l2s" end g_compilern! g_compiler! end
    "" let cwd:str in
        g_file @ 0 == if
            "." project-of if 2dup g_filen! g_file! path_dir cwd! else 2drop end
        else
            g_file @ g_filen @ is_file? not if g_file @ g_filen @ " is not a file" str_cat fail end
            g_file @ g_filen @ path_abs g_filen! g_file!
        end
        program-dir let d:str ours in
            d fresh? if 1 "" else d cwd 1 build-program end let ok said:str in
                # (a program that has the names of the library's words for others: its own imports only)
                ok not g_file @ and if d cwd 0 build-program 2drop if 1 ok! end end
                ok if
                    d "find" path_join cmd_new
                    g_run @ strlist_len for i in g_run @ i strlist_get cmd_arg end
                    "--" cmd_arg g_text @ strbuf_str cmd_arg
                    dup cmd_run swap cmd_free
                else
                    said nip 0 == if "l2 find: the compiler did not run: " ewrite_buf g_compiler @ g_compilern @ ewrite_buf "\n" ewrite_buf else said errors-only end
                    2
                end
            end
            ours if d rm_tree ignore end
        end
    end
end
