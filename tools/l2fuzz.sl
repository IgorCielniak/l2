# l2fuzz: finds inputs that make a word fail (`l2 fuzz`)
#
#   selfhost/l2s tools/l2fuzz.sl -o build/l2fuzz        (`l2 fuzz` builds it)
#   build/l2fuzz FILE.sl WORD [OPTIONS]
#
# It builds the program with stdlib/plugins/fuzz.sl and the checks of the
# memory and the stack, runs it and removes it.  stdlib/fuzz.sl is what
# runs the word, stdlib/values.sl what makes the values.

import stdlib.sl
import str.sl
import strbuf.sl
import fs.sl
import process.sl
import errno.sl

#usage [*] -> [*, addr | len]
word usage
    "l2 fuzz [FILE] WORD [OPTIONS]             inputs that make WORD fail
l2 fuzz --same OLD NEW [FILE] [OPTIONS]   inputs for which NEW does not do what OLD does
l2 fuzz --laws [FILE] [OPTIONS]           whether the program's laws hold (law.sl)

The values come from the kinds in the word's effect comment
(`#parse_port [* | s:str] -> [*, port:int | ok:flag]`).  A failure is a crash,
a wrong stack effect, memory used wrongly, a hang, the program's end.  FILE is
the project (project.sl) when there is none.

  --time S            how long, in seconds (10; for each law: 2)
  --runs N            at most N runs
  --seed N            the same inputs as the run that printed N
  --save              each failure as a test in the project's tests/ (tests/ next to FILE)
  --all               goes on after a failure, to find others
  --throws-fail       a throw is a failure
  --leaks             memory that is not freed, and that nothing left leads to, is a failure
  --range NAME=LO..HI the numbers for the input NAME
  --max-text N        the most bytes of a text (256)
  --limit MS          the time a run may take (1000)
  --memory MB         the memory the word may use (1024)
  --fast              does not check each access to memory: 4 times the runs, but a read of
                      freed memory, or past the end of a block, is not seen
  --allow-system      lets the word write files, start programs and use the network
  --compiler PATH     the compiler (l2s)

Other options go to the compiler (-I DIR, -D NAME, -O2 ...).  The exit status is
0 when nothing was found, 1 when something was, 2 when it could not be tried."
end

global g_file           # the program (a path), or 0
global g_filen
global g_word           # WORD, or OLD,NEW
global g_wordn
global g_same
global g_laws
global g_timed          # --time or --runs was given
global g_save
global g_fast
global g_compiler
global g_compilern
global g_build          # options for the compiler (a string list)
global g_run            # options for the program

#fail [*, addr | len] -> [*]
# The message on stderr, and exit status 2.
word fail "l2 fuzz: " ewrite_buf eputs 2 exit end

# (Ctrl-C stops the program; this one still removes what it built.)
callback void on-stop(int sig)

#on-stop [* | sig:int] -> [*]
word on-stop drop end

#next-arg [*, i | what:str] -> [*, addr | len]
# The argument after argument i.
word next-arg
    let i a n in
        i 1 + argc >= if a n " needs a value" str_cat fail end
        i 1 + arg
    end
end

#compiler-values [*] -> [*, addr | len]
# The compiler's options that take a value of their own.
word compiler-values "-I -D -U -L -l -W -p --plugin --stack-size --rstack-size --cc" end

#has-word? [*, addr, len, word | word_len] -> [* | flag]
# One of the text's words.
word has-word?
    let a n w wn in " " a n str_cat " " str_cat " " w wn str_cat " " str_cat contains? end
end

#take-args [*] -> [*]
word take-args
    strlist_new g_build! strlist_new g_run!
    1 let i in
        while i argc < do
            i arg i 1 + let a n k in
                a n "--help" streq a n "-h" streq or if usage puts 0 exit end
                a n "--save" streq if 1 g_save!
                elif a n "--fast" streq if 1 g_fast!
                elif a n "--laws" streq if 1 g_laws! "@laws" g_wordn! g_word!
                elif a n "--all --throws-fail --leaks --allow-system" 2swap has-word? if g_run @ a n strlist_push g_run!
                elif a n "--time --runs --seed --range --max-text --limit --memory" 2swap has-word? if
                    g_run @ a n strlist_push i a n next-arg strlist_push g_run! k 1 + k!
                    a n "--time" streq a n "--runs" streq or if 1 g_timed! end
                elif a n "--compiler" streq if i a n next-arg g_compilern! g_compiler! k 1 + k!
                elif a n "--same" streq if
                    i 2 + argc >= if "--same needs two words: --same OLD NEW" fail end
                    1 g_same! i 1 + arg "," str_cat 2dup i 2 + arg str_cat 2swap str_free g_wordn! g_word! k 2 + k!
                elif a n "-" starts_with? if
                    g_build @ a n strlist_push g_build!
                    compiler-values a n has-word? if g_build @ i a n next-arg strlist_push g_build! k 1 + k! end
                elif g_file @ 0 == a n is_file? a n ".sl" ends_with? or and if n g_filen! a g_file!
                elif g_word @ 0 == if n g_wordn! a g_word!
                else a n " is one word too many: l2 fuzz FILE WORD" str_cat fail end
                k i!
            end
        end
    end
    g_laws @ if
        g_save @ if "--save is for a word: a law is its own test" fail end
        g_timed @ not if g_run @ "--time" strlist_push "2" strlist_push g_run! end
    end
    g_word @ 0 == if
        g_build @ strlist_len if " (l2 fuzz has no option " g_build @ 0 strlist_get str_cat ", it is for the compiler)" str_cat else "" end
        "no WORD given" 2swap str_cat ": l2 fuzz FILE WORD (l2 fuzz --help tells more)" str_cat fail
    end
end

#own-names [* | words:str] -> [* | words:str]
# WORD, or OLD,NEW: the names of private words with their file's before them,
# which is how the compiler knows them.
word own-names
    let words:str in
        64 strbuf_new words "," split let sb parts in
            parts strlist_len for i in
                parts i strlist_get let w:str in
                    i if sb "," strbuf_append drop end
                    w "__" starts_with? if
                        g_save @ if w " is private to its file, so a test cannot call it: --save needs a word that calls it" str_cat fail end
                        sb g_file @ g_filen @ path_base strbuf_append ":" strbuf_append drop
                    end
                    sb w strbuf_append drop
                end
            end
            parts strlist_free
            sb strbuf_str
        end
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

#tests-dir [*] -> [*, addr | len]
# Where the project's tests are: beside its project.sl, or beside FILE.
word tests-dir
    g_file @ g_filen @ path_abs path_dir let d n in
        d n project-of if path_dir n! d! else 2drop end
        d n "tests" path_join
    end
end

#build-program [*, out:str | cwd:str] -> [* | ok]
# The program with the fuzzer in it.
word build-program
    let oa on ca cn in
        g_compiler @ g_compilern @ cmd_new "L2_COMMAND" "fuzz" cmd_env
        g_file @ g_filen @ path_abs cmd_arg
        "-p" cmd_arg "fuzz=" g_word @ g_wordn @ str_cat cmd_arg
        g_fast @ if "--check-memory" else "--check-memory=full" end cmd_arg "--check-dstack" cmd_arg
        g_build @ strlist_len for i in g_build @ i strlist_get cmd_arg end
        "-o" cmd_arg oa on cmd_arg
        cn if ca cn cmd_cwd end
        dup cmd_capture let cmd ta tn ea en code in
            cmd cmd_free
            # (127: the child that could not start it)
            code 0 < code 127 == or if "l2 fuzz: cannot run the compiler " g_compiler @ g_compilern @ str_cat ": --compiler names it" str_cat eputs 0 ret end
            code 0 != if
                # (the warnings are a build's matter: `l2 check` tells them)
                ta tn errors-only ea en errors-only
            end
            code 0 ==
        end
    end
end

#errors-only [*, addr | len] -> [*]
# The compiler's messages from the first error on, to stderr.
word errors-only
    let a n in
        a n "error" starts_with? if 0 else a n "\nerror" index_of dup 0 >= if 1 + end end let i in
            i 0 < if a n ewrite_buf else a i + n i - ewrite_buf end
        end
    end
end

#main [*] -> [* | status:int]
word main
    take-args
    SIGINT on-stop.cb signal_handle ignore SIGTERM on-stop.cb signal_handle ignore
    g_compiler @ 0 == if "selfhost/l2s" is_file? if "selfhost/l2s" path_abs else "l2s" end g_compilern! g_compiler! end
    "" let ca cn in
        g_file @ 0 == if
            "." project-of not if 2drop "no FILE given, and no project.sl here or above" fail end
            2dup g_filen! g_file! path_dir cn! ca!
        end
        g_file @ g_filen @ is_file? not if g_file @ g_filen @ " is not a file" str_cat fail end
        g_word @ g_wordn @ own-names g_wordn! g_word!
        "l2fuzz" mkdtemp 0 < if "cannot make a temporary directory" fail end
        let da dn in
            da dn "fuzz" path_join let pa pn in
                pa pn ca cn build-program if
                    pa pn cmd_new
                    g_run @ strlist_len for i in g_run @ i strlist_get cmd_arg end
                    g_save @ if "--save" cmd_arg tests-dir cmd_arg "--file" cmd_arg g_file @ g_filen @ path_abs cmd_arg end
                    dup cmd_run swap cmd_free
                else 2 end
            end
            da dn rm_tree ignore
        end
    end
end
