# l2learn: the lessons in a terminal without an editor (`l2 learn --plain`;
# tools/learn/lessons.sl, which says how a tutorial page holds the exercises;
# without an option `l2 learn` opens them in lev, tools/lev/lessons.sl)
#
#   l2learn --plain [LESSON[/EXERCISE]]
#   l2learn --list | --check [WHAT] | --reset WHAT | --verify [WHAT]

import stdlib.sl
import bufio.sl
import poll.sl
import term.sl
import lessons.sl
import lang/is.sl

[*] -> [*, addr:ptr | len:int]
word usage
    "l2 learn: lessons with exercises, from the tutorials, and projects in steps.

    l2 learn [LESSON[/EXERCISE]]
    l2 learn --plain [LESSON[/EXERCISE]]
    l2 learn --list
    l2 learn --check [LESSON[/EXERCISE]]
    l2 learn --reset LESSON[/EXERCISE]
    l2 learn --take PROJECT/STEP

`l2 learn` opens the lessons in lev, the editor, with the results as you type.
It goes on where you stopped; LESSON is a tutorial's name (strings), EXERCISE
one in it (strings/tail).  A project (wordfreq) is a program you build in steps; each
step goes on with what you wrote in the one before.

    --plain          without lev: the task is printed, you edit the file it names
                     in any editor, and each time you save it, it is checked
    --list           the lessons and what is done
    --check          the files as they are now checked once
    --reset          the exercise's file as it was at the start (a lesson: all its)
    --take           a project's step begun with the page's program of the step
                     before, not with yours
    --verify         for who writes lessons: each exercise is complete, its start
                     fails and its solution passes
    --docs DIR       lessons of your own: DIR/README.md links to them in their
                     order, (tutorials/NAME.md) and (projects/NAME.md); $L2_LEARN_DOCS is the same
    --compiler PATH  the compiler (l2s)

What you write and what is done is in ~/.local/share/l2-learn ($XDG_DATA_HOME).

Exit status: 0 when all that was checked passes, 1 when not, 2 for an error."
end

global g_learn:Learn
global g_compiler
global g_compiler_n
global g_docs
global g_docs_n
global g_color
global g_hints          # how many of the exercise's hints were shown
global g_in:BufReader   # stdin

[*, message:ptr | len:int] -> [*]
word fail "l2learn: " ewrite_buf eputs 2 exit end

[* | code:int] -> [*]
word sgr g_color @ if term_sgr else drop end end

# The text in a colour or a style.
[*, text:ptr, len:int | code:int] -> [*]
word say
    let t:str c in c sgr t write_buf SGR_RESET sgr end
end

# The text's width: the terminal's, but no more than one likes to read.
[*] -> [* | n:int]
word width
    1 isatty if 1 term_size nip else 80 end
    dup 20 < if drop 80 end 84 min 2 -
end

# ---------------------------------------------------------------------------
#  What is shown
# ---------------------------------------------------------------------------

[*, markdown:ptr | len:int] -> [*]
word show-text width learn_render 2dup puts str_free end

# The lessons with what is done, the tutorials' and then the projects.
[*] -> [*]
word show-list
    0 0 0
    let done all part in
        g_learn@ Learn.lessons@ foreach
            let s:LearnLesson in
                s.project@ part != if
                    s.project@ part!
                    cr "Projects: a program each, built in steps" SGR_BOLD say cr
                end
                s learn_done s.exercises@ da_len
                let d n in
                    s.name@ s.namen@ d n "%-24s %2d of %2d  " printf
                    s.exercises@ foreach
                        LearnExercise.state@ match
                            [LEARN_DONE] => "#" SGR_GREEN say
                            [LEARN_SKIPPED] => "-" SGR_YELLOW say
                            [_] => "." write_buf
                        end
                    end
                    cr
                    d done+! n all+!
                end
            end
        end
        done all "\n%d of %d exercises are done.\n" printf
    end
end

# What it is about, the task and the file.
[* | exercise:LearnExercise] -> [*]
word show-exercise
    0 g_hints!
    let e:LearnExercise in
        e.lesson@
        let s:LearnLesson in
            cr s.title@ s.titlen@ SGR_BOLD say
            e.at@ 1 + s.exercises@ da_len ", %d of %d: " printf
            e.title@ e.titlen@ SGR_BOLD say cr cr
            e.moren@ if s.path@ s.pathn@ e.more@ e.moren@ "(The page %s has more: %s.)\n\n" printf end
            # (a step's section is its title)
            s.project@ not if e.section@ e.sectionn@ SGR_CYAN say cr cr end
            e.text@ e.textn@ show-text cr
            "Your task" SGR_CYAN say cr cr
            e.task@ e.taskn@ show-text
            e.args@ if e.args@ e.argsn@ "\nIt is started with the arguments: %s\n" printf end
            e.input@ if "\nIt reads\n" puts e.input@ e.inputn@ 4 indent 2dup puts str_free end
            e.tests@ not if "\nIt shall print\n" puts e.out@ e.outn@ 4 indent 2dup puts str_free end
            cr
        end
    end
end

[*] -> [*]
word show-help
    "h a hint   s the solution   n the next one   b the one before   r start again\np start with the page's program (a project)   t the task   l the lessons   q quit (each with Enter)" SGR_DIM say cr
end

# The exercise is solved, which is kept.
[* | exercise:LearnExercise] -> [*]
word mark-done
    let e:LearnExercise in
        g_learn@ e LEARN_DONE learn_mark dup if strerror "(that it is solved is not kept: %s)" sprintf let m:str in m puts m str_free end else drop end
    end
end

# It is solved: what is worth keeping, and the page's way beside one's own.
[* | exercise:LearnExercise] -> [*]
word show-done
    let e:LearnExercise in
        cr "Worth keeping: " e.keep@ e.keepn@ str_cat let k:str in k show-text k str_free end
        g_learn@ e learn_path let p:str in p file_read ignore p str_free end
        let t:str in
            e t learn_other_way
            let way:str shorter in
                way.len if
                    cr shorter if "A shorter way" else "The usual way" end SGR_CYAN say cr cr
                    way 4 indent 2dup puts str_free
                end
                way str_free
            end
            t str_free
        end
        e learn_end
        let head:str text:str in
            head.len if cr head SGR_CYAN say cr cr text show-text end
        end
    end
end

# What the compiler said, then the tests.
[* | result:LearnResult] -> [*]
word show-result
    let r:LearnResult in
        r.saidn@ if r.said@ r.saidn@ puts end
        r.tests@ foreach
            let t:LearnTest in
                t.ok@ if "  ok  " SGR_GREEN else "  --  " SGR_RED end say
                t.name@ t.namen@ puts
                t.whyn@ if t.why@ t.whyn@ 8 indent 2dup puts str_free end
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Checking
# ---------------------------------------------------------------------------

# The exercise's file as it is now.
[* | exercise:LearnExercise] -> [* | result:any]
word check-file
    let e in
        g_learn@ e learn_work let p:str err in
            err if p err strerror "cannot write %s: %s" sprintf fail end
            p file_read ignore
            let t:str in e t p g_compiler @ g_compiler_n @ learn_check t str_free end
            p str_free
        end
    end
end

# q ([* | exercise:any] -> [*]) for the exercise, the lesson's all, or all ("").
[*, what:ptr, len:int | q:Quot] -> [*]
word each-of
    let what:str q in
        0
        let n in
            what.len what '/' index_of_byte 0 < and if g_learn@ what learn_find not if what "there is no lesson %s (l2 learn --list)" sprintf fail end end
            g_learn@ Learn.lessons@ foreach
                let s:LearnLesson in
                    s.exercises@ foreach
                        let e:LearnExercise in
                            s.name@ s.namen@ e.name@ e.namen@ "%s/%s" sprintf
                            let full:str in
                                what.len 0 == what full streq or what s.name@ s.namen@ streq or
                                full str_free
                            end
                            if 1 n+! e q qcall end
                        end
                    end
                end
            end
            n not if what "there is no exercise %s (l2 learn --list)" sprintf fail end
        end
    end
end

global g_bad

[* | exercise:LearnExercise] -> [*]
word full-name
    let e:LearnExercise in e.lesson@ let s:LearnLesson in s.name@ s.namen@ write_buf "/" write_buf e.name@ e.namen@ write_buf end end
end

# --check: checked, and what is done kept.
[* | exercise:LearnExercise] -> [*]
word check-one
    let e:LearnExercise in
        e check-file
        let r:LearnResult in
            r.ok@ if "ok  " SGR_GREEN else "--  " SGR_RED 1 g_bad! end say e full-name cr
            r.ok@ if e mark-done else r show-result end
            r learn_result_free
        end
    end
end

[* | exercise:LearnExercise] -> [*]
word take-one
    let e:LearnExercise in
        e.lesson@ LearnLesson.project@ not if "--take: only a project has a program to take" fail end
        g_learn@ e learn_take ignore
    end
end

# Whether the project's page says that the example does the same in another way;
# then the last step's output is compared with the example's.
[*, exercise:LearnExercise, name:ptr | len:int] -> [* | bool]
word same-output
    let e:LearnExercise name:str in
        g_docs @ g_docs_n @ name "%s/projects/%s.md" sprintf let p:str in p file_read ignore p str_free end
        let page:str in page "\n<!-- example: the same output -->\n" contains? page str_free end
        not if 0 ret end
        g_docs @ g_docs_n @ name "%s/../examples/%s.expected" sprintf
        let p:str in
            p file_read ignore
            let t:str in
                e.out@ e.outn@ t learn_compare let why:str in t.len 0 == why.len 0 != or why str_free end
                if e full-name p ": the last program's output and %s differ\n" printf 1 g_bad! end
                t str_free
            end
            p str_free
        end
        1
    end
end

[*, exercise:LearnExercise, name:ptr | len:int] -> [*]
word verify-example
    2 pick 2 pick 2 pick same-output if 2drop drop ret end
    g_docs @ g_docs_n @ 2swap "%s/../examples/%s.sl" sprintf
    let e:LearnExercise p:str in
        p file_read if 2drop ""  end
        let t:str in
            t.len if
                e.solution@ e.solutionn@ t learn_differs
                let d:str in d.len if e full-name p d ": the last program and %s differ:\n%s" sprintf let m:str in m write_buf m str_free end 1 g_bad! end d str_free end
                t str_free
            end
        end
        p str_free
    end
end

# --verify: the start fails, the solution passes, without a warning, and a
# project's last step has the definitions of the example of its name.
[* | exercise:LearnExercise] -> [*]
word verify-one
    let e:LearnExercise in
        e.lesson@ let s:LearnLesson in
            s.project@ e.at@ 1 + s.exercises@ da_len == and if e s.name@ s.namen@ verify-example end
        end
        "l2-verify-" mkdtemp if 2drop "l2 learn: cannot make a temporary folder" eputs 1 exit end
        let tmp:str in
            tmp "exercise.sl" path_join
            let p:str in
                e e.start@ e.startn@ p g_compiler @ g_compiler_n @ learn_check
                let r:LearnResult in
                    r.ok@ if e full-name ": the start passes already" puts 1 g_bad! end
                    r learn_result_free
                end
                e e.solution@ e.solutionn@ p g_compiler @ g_compiler_n @ learn_check
                let r:LearnResult in
                    r.ok@ r.saidn@ 0 == and not if e full-name ": the solution is not right" puts r show-result 1 g_bad! end
                    r learn_result_free
                end
                p str_free
            end
            tmp rm_tree ignore tmp str_free
        end
    end
end

# ---------------------------------------------------------------------------
#  --plain
# ---------------------------------------------------------------------------

# Another number when the file was written.
[*, path:ptr | len:int] -> [* | n:int]
word stamp let p:str in p file_mtime_ns ignore p file_size ignore 1000003 * + end end

# A line of stdin when there is one within that time; "q" at its end.
[* | ms:int] -> [*, line:ptr, len:int | came:int]
word answer
    let ms in
        g_in@ br_buffered not if 0 POLLIN ms wait_fd ignore not if "" 0 ret end end
        g_in@ br_line not if 2drop "q" end trim 1
    end
end

# The next hint.
[* | exercise:LearnExercise] -> [*]
word show-hint
    let e:LearnExercise in
        g_hints @ e.hints@ strlist_len >= if "That was the last hint; s shows the solution." puts ret end
        g_hints @ 1 + e.hints@ strlist_len "Hint %d of %d" sprintf 2dup SGR_CYAN say str_free cr cr
        e.hints@ g_hints @ strlist_get show-text cr
        1 g_hints+!
    end
end

[* | exercise:LearnExercise] -> [*]
word show-solution
    let e:LearnExercise in
        "A solution" SGR_CYAN say e.lesson@ LearnLesson.project@ if " (what is new or changed)" write_buf end cr cr
        e.part@ e.partn@ 4 indent 2dup puts str_free cr
    end
end

# One exercise: checked each time its file is written, until another one is
# asked for; 0 to quit.
[* | exercise:LearnExercise] -> [* | next:LearnExercise|0]
word work-on
    let e:LearnExercise in
        e show-exercise
        g_learn@ e learn_work let p:str err in
            err if p err strerror "cannot write %s: %s" sprintf fail end
            "Edit this file and save it: " write_buf p SGR_BOLD say cr
            show-help cr
            0 0
            let seen good in
                begin
                    p stamp seen != if
                        p stamp seen!
                        e check-file
                        let r:LearnResult in
                            r show-result
                            r.ok@ good!
                            r learn_result_free
                        end
                        good if
                            e mark-done
                            e show-done
                            "\nAll green. Enter: the next one." SGR_GREEN say cr
                        end
                    end
                    200 answer
                    if
                        2dup "" streq good and if 2drop "n" end
                        match
                            [""] => show-help
                            ["h" | "hint"] => e show-hint
                            ["s" | "solution"] => e show-solution
                            ["t" | "task"] => e show-exercise
                            ["l" | "list"] => show-list
                            ["r" | "reset"] => g_learn@ e learn_reset if "The file cannot be written." else "The file is as it was at the start: load it again in your editor." end puts
                            ["p" | "take"] => g_learn@ e learn_take if "The file cannot be written." else "The file has the page's program of the step before: load it again in your editor." end puts
                            ["b" | "back"] => g_learn@ e learn_before dup if p str_free ret end drop "This is the first one." puts
                            ["n" | "next"] =>
                                good not if g_learn@ e LEARN_SKIPPED learn_mark ignore end
                                p str_free
                                g_learn@ e learn_next dup not if drop "That was the last one." puts show-list 0 end
                                ret
                            ["q" | "quit"] => p str_free 0 ret
                            [_] => show-help
                        end
                    else 2drop end
                again
            end
        end
    end
end

[*, what:ptr | len:int] -> [*]
word plain
    let what:str in
        what.len if g_learn@ what learn_find else g_learn@ learn_current end
        let e in
            e not what.len and if what "there is no exercise %s (l2 learn --list)" sprintf fail end
            e not if "Everything is done." puts show-list ret end
            0 4096 br_new g_in!
            while e do e work-on e! end
            g_in@ br_free
        end
    end
end

word main
    1 term_color? g_color!
    "L2_LEARN_DOCS" getenv drop g_docs_n! g_docs!
    "l2s" g_compiler_n! g_compiler!
    "" ""
    let mode:str what:str in
        1
        let i in
            while i argc < do
                i arg 1 i+!
                let a:str in
                    a is? ["--help" | "-h"] if usage puts 0 ret end
                    a is? ["--compiler" | "--docs"] if
                        i argc >= if a "%s needs a value" sprintf fail end
                        i arg 1 i+!
                        a "--docs" streq if g_docs_n! g_docs! else g_compiler_n! g_compiler! end
                        continue
                    end
                    a "--" starts_with? if
                        a is? ["--plain" | "--list" | "--check" | "--reset" | "--take" | "--verify"] not if
                            a "unknown option %s (l2 learn --help)" sprintf fail
                        end
                        a mode!
                    else a what! end
                end
            end
        end
        g_docs_n @ not if
            # (the tree's: $L2_ROOT, else the one the program is in)
            "L2_ROOT" getenv over 0 > and not if 2drop "/proc/self/exe" realpath ignore path_dir path_dir end "docs" path_join g_docs_n! g_docs!
        end
        learn_dir let d:str in g_docs @ g_docs_n @ d learn_open g_learn! d str_free end
        g_learn@ Learn.lessons@ da_len not if g_docs @ g_docs_n @ "there are no lessons in %s" sprintf fail end
        mode match
            ["--list"] => show-list
            ["--check"] => what q( check-one ) each-of
            ["--reset"] =>
                what.len not if "--reset needs a LESSON or LESSON/EXERCISE" fail end
                what q( g_learn@ swap learn_reset dup if strerror "cannot write the file: %s" sprintf fail else drop end ) each-of
            ["--take"] =>
                what.len not if "--take needs a PROJECT/STEP" fail end
                what q( take-one ) each-of
            ["--verify"] =>
                g_learn@ Learn.wrong@ foreach puts 1 g_bad! end
                what q( verify-one ) each-of
            [_] => what plain
        end
        g_learn@ learn_free
        g_bad @
    end
end
