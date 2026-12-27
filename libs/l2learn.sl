# l2learn: lessons with exercises, read from the tutorials, for `l2 learn`
# (tools/l2learn.sl) and lev's :learn (tools/lev_learn.sl).
#
# A lesson is a tutorial, a page of docs/tutorials; the lessons' order is that
# of the links to the tutorials in docs/README.md.  An exercise is a part of
# the page, so that the page and the lesson are the same text:
#
#   ## Words
#   ...                            what the exercise is about: the text of its
#                                  section (from the exercise before on)
#   ### Try it: twice a number     its title
#   <!-- exercise: double -->      its name (after it, options for the compiler:
#                                  <!-- exercise: charge --Werror -->)
#
#   `double` shall leave ...       the task
#
#   ```l2 start                    the program one starts with
#   ```l2 tests                    its tests (test.sl), put after the program;
#                                  or ```output: what the program shall print.
#                                  One marked @xfail is good when it fails: for
#                                  a page where one writes the checks oneself
#   <details>
#   <summary>Hints</summary>
#
#   1. A nudge.                    the hints, one more each time
#   2. More.
#
#   </details>
#   <details>
#   <summary>Solution</summary>
#
#   ```l2 solution                 a program that passes, written the usual way
#
#   Worth keeping: `swap -` ...    a line to remember, shown when it is solved
#   </details>
#
# A project is a page of docs/projects, listed in docs/README.md after the
# tutorials: a program built in steps.  Its exercises are the steps:
#
#   ## Step 2: count them          its title, and what it is about
#   ### To do
#   <!-- exercise: count -->       (then as above)
#
#   ```l2 start                    the first step: the program.  A later one:
#                                  what is new at the start (comments, stubs),
#                                  put into the program of the step before, the
#                                  one that one wrote or the page's
#   ```l2 solution                 the definitions that are new or changed
#   ```input                       before ```output: what the program reads
#   <!-- args: 5 -->               and its arguments
#
# So the page's program grows step by step, and after the last one it has the
# definitions of examples/NAME.sl (`l2 learn --verify` checks that).  When the
# example does the same in another way, the page has a line
#   <!-- example: the same output -->
# and the last step's ```output is what examples/NAME.expected has.
#
# What one writes is in a file of its own for each exercise, and what is done
# in the file `progress`, in the folder learn_dir names.

import stdlib.sl
import arena.sl
import dyn_arr.sl
import fmt.sl
import fs.sl
import json.sl
import process.sl
import str.sl
import strbuf.sl
import time.sl
import unicode.sl

const LEARN_OPEN 0          # an exercise's state: not done yet,
const LEARN_DONE 1          # solved,
const LEARN_SKIPPED 2       # left out for now

# The line between the program and its tests in the file one writes.
#LEARN_LINE [*] -> [* | s:str]
word LEARN_LINE "# ---- The tests (leave them as they are) ----" end

struct Learn
    field ar ptr            # the arena all of it is in
    field docs ptr          # the folder of README.md and tutorials/
    field docsn int
    field dir ptr           # the folder of what one writes
    field dirn int
    field lessons ptr       # a dyn_arr of LearnLesson*
    field wrong ptr         # what is wrong in the pages (a strlist)
end

struct LearnLesson
    field name ptr          # getting_started
    field namen int
    field title ptr         # Getting started with L2
    field titlen int
    field path ptr          # the page
    field pathn int
    field exercises ptr     # a dyn_arr of LearnExercise*
    field at int            # its number, from 0
    field project int       # a program built in steps
    field end_title ptr     # what a project's page says after the last step:
    field end_titlen int    # its heading
    field end_text ptr      # and its text
    field end_textn int
end

struct LearnExercise
    field lesson LearnLesson*
    field at int            # its number in the lesson, from 0
    field name ptr
    field namen int
    field title ptr
    field titlen int
    field section ptr       # the section's heading
    field sectionn int
    field text ptr          # what it is about (Markdown)
    field textn int
    field task ptr          # (Markdown)
    field taskn int
    field start ptr         # the program at the start
    field startn int
    field tests ptr         # its tests (0: what it prints is compared)
    field testsn int
    field out ptr           # what it shall print
    field outn int
    field input ptr         # what the program reads
    field inputn int
    field args ptr          # and its arguments ("-n 5")
    field argsn int
    field flags ptr         # options for the compiler ("--Werror")
    field flagsn int
    field hints ptr         # a strlist (Markdown)
    field solution ptr
    field solutionn int
    field part ptr          # what the page shows of it: a step's is what is
    field partn int         # new or changed
    field add ptr           # what a step's start adds to the program before
    field addn int
    field keep ptr          # what is worth keeping (Markdown)
    field keepn int
    field more ptr          # the page's sections since the exercise before
    field moren int         # that no exercise is about: "A, B"
    field line int          # where it is in the page, from 1
    field state int         # LEARN_
end

# How a check went.
struct LearnResult
    field ok int            # all is as asked
    field built int         # it compiled
    field said ptr          # what the compiler said (a new string)
    field saidn int
    field tests ptr         # a dyn_arr of LearnTest*
end

struct LearnTest
    field ok int
    field name ptr          # (new strings)
    field namen int
    field why ptr           # what is wrong, in lines
    field whyn int
end

#__learn_read [*, path:ptr | len:int] -> [*, text:ptr, len:int | ok:flag]
# file_read, "" for a file that cannot be read.
word __learn_read file_read dup not if drop 2drop 0 0 0 end end

# ---------------------------------------------------------------------------
#  Reading a page
# ---------------------------------------------------------------------------

const __LP_PAGE 0           # the page's text
const __LP_TASK 1           # after an exercise's name
const __LP_CHECK 2          # after its program
const __LP_HINTS 3          # after its tests
const __LP_END 4            # after its solution

# The page being read.
global __lp_learn
global __lp_lesson
global __lp_ex
global __lp_state
global __lp_line            # the line's number
global __lp_from            # where the text for the next exercise begins
global __lp_section         # the section's heading
global __lp_sectionn
global __lp_used            # an exercise is about the section
global __lp_more            # the sections without one (a strbuf)
global __lp_try             # the heading of an exercise, and where it is
global __lp_tryn
global __lp_tryat           # (-1: none)
global __lp_flags           # the exercise's options
global __lp_flagsn
global __lp_part            # where the task or the hint began (-1: none)

#__lp_wrong [*, what:ptr | len:int] -> [*]
# Something wrong at the line.
word __lp_wrong
    let what:str in
        __lp_learn @ __lp_lesson @
        let l:Learn s:LearnLesson in
            s.path@ s.pathn@ __lp_line @
            __lp_ex @ if __lp_ex @ let e:LearnExercise in "exercise " e.name@ e.namen@ str_cat ": " str_cat end else "" str_copy end
            what "%s:%d: %s%s" sprintf
            l.wrong@ -rot strlist_push l.wrong!
        end
    end
end

#__lp_keep [*, text:ptr | len:int] -> [*, text:ptr | len:int]
# A copy in the arena, without the empty lines around it.
word __lp_keep
    while dup 0 > if over u8@ 10 == else 0 end do 1 - swap 1 + swap end
    rtrim
    let t:str in __lp_learn @ Learn.ar@ t arena_strdup end
end

#__lp_leave [*] -> [*]
# The exercise ends here: what it lacks is said.
word __lp_leave
    __lp_state @ __LP_PAGE == if ret end
    __lp_ex @
    let e:LearnExercise in
        e.taskn@ not if "no task" __lp_wrong end
        e.start@ not if "no ```l2 start" __lp_wrong end
        e.tests@ e.out@ or not if "no ```l2 tests and no ```output" __lp_wrong end
        e.hints@ strlist_len 2 < if "fewer than two hints" __lp_wrong end
        e.solution@ not if "no ```l2 solution" __lp_wrong end
        e.input@ e.args@ or e.tests@ and if "```input and args are for ```output" __lp_wrong end
        e.solution@ e.keep@ not and if "no `Worth keeping: ` after its solution" __lp_wrong end
    end
    __LP_PAGE __lp_state! 0 __lp_ex!
end

#__lp_fence [*, page:ptr, start:int, tag:str, text:ptr | len:int] -> [*]
# A fenced block of the page (its first line at START).
word __lp_fence
    let page start tag:str text:str in
        __lp_ex @
        let e:LearnExercise in
            __lp_state @ __LP_TASK == tag "l2 start" streq and if
                page __lp_part @ + start __lp_part @ - __lp_keep e.taskn! e.task!
                text __lp_keep e.startn! e.start!
                __LP_CHECK __lp_state! ret
            end
            __lp_state @ __LP_CHECK == tag "l2 tests" streq and if
                text __lp_keep e.testsn! e.tests! -1 __lp_part! __LP_HINTS __lp_state! ret
            end
            __lp_state @ __LP_CHECK == tag "input" streq and if
                text __lp_keep e.inputn! e.input! ret
            end
            __lp_state @ __LP_CHECK == tag "output" streq and if
                text __lp_keep e.outn! e.out! -1 __lp_part! __LP_HINTS __lp_state! ret
            end
            __lp_state @ __LP_HINTS == tag "l2 solution" streq and if
                page start __lp_hint
                text __lp_keep e.solutionn! e.solution!
                -1 __lp_part! __LP_END __lp_state! ret
            end
            tag "l2 start" streq tag "l2 tests" streq or tag "l2 solution" streq or if
                "a ```" tag str_cat " that is not in its place" str_cat __lp_wrong
            end
        end
    end
end

#__lp_hint [*, page:ptr | end:int] -> [*]
# The hint that ends here kept, if there is one.
word __lp_hint
    let page end_ in
        __lp_part @ 0 < if ret end
        page __lp_part @ + end_ __lp_part @ - __lp_keep __lp_dedent
        __lp_ex @
        let t:str e:LearnExercise in e.hints@ t strlist_push e.hints! end
        -1 __lp_part!
    end
end

#__lp_dedent [*, text:ptr | len:int] -> [*, text:ptr | len:int]
# A list item's text with its other lines as far left as its first (in the
# arena).
word __lp_dedent
    let t:str in
        t 10 str_cut not if 2drop ret end
        dedent
        let first:str rest:str in
            __lp_learn @ Learn.ar@ first "\n" str_cat rest str_cat arena_strdup
            rest str_free
        end
    end
end

#__lp_item [*, line:ptr | len:int] -> [* | n:int]
# How long the "N. " at the line's start is, 0 for none.
word __lp_item
    let t:str in
        0 while dup t.len < if dup t.ptr + u8@ is_digit? else 0 end do 1 + end
        let n in
            n 0 > n 2 + t.len <= and if t.ptr n + u8@ '.' == t.ptr n + 1 + u8@ ' ' == and else 0 end
            if n 2 + else 0 end
        end
    end
end

#__lp_new [*, page:ptr, at:int, next:int, name:ptr | len:int] -> [*]
# An exercise begins at the line AT (its task at NEXT): its name and options.
word __lp_new
    trim ' ' str_cut drop trim __lp_flagsn! __lp_flags!
    let page at next name:str in
        __lp_learn @ Learn.ar@ LearnExercise.size arena_zalloc __lp_lesson @
        let e:LearnExercise s:LearnLesson in
            s e.lesson! s.exercises@ da_len e.at! __lp_line @ e.line!
            name __lp_keep e.namen! e.name!
            __lp_flags @ __lp_flagsn @ __lp_keep e.flagsn! e.flags!
            strlist_new e.hints!
            __lp_tryat @ 0 < if name else __lp_try @ __lp_tryn @ end __lp_keep e.titlen! e.title!
            __lp_section @ __lp_sectionn @ __lp_keep e.sectionn! e.section!
            page __lp_from @ + __lp_tryat @ 0 < if at else __lp_tryat @ end __lp_from @ - __lp_keep e.textn! e.text!
            __lp_more @ strbuf_str __lp_keep e.moren! e.more! __lp_more @ strbuf_reset drop
            e __lp_ex!
            __lp_tryat @ 0 < if "no `### Try it: TITLE` before it" __lp_wrong end
            s.exercises@ da_foreach
                let o:LearnExercise in o.name@ o.namen@ name streq if "there are two of the name" __lp_wrong end end
            end
            s.exercises@ e da_push s.exercises!
            __LP_TASK __lp_state! next __lp_part! 1 __lp_used! -1 __lp_tryat!
        end
    end
end

#__lp_text [*, page:ptr, at:int, next:int, line:ptr | len:int] -> [*]
# A line outside the fenced blocks (the next one starts at NEXT).
word __lp_text
    let page at next line:str in
        line "<!-- exercise: " starts_with? line " -->" ends_with? and if
            __lp_leave
            page at next line.ptr 15 + line.len 19 - __lp_new ret
        end
        __lp_state @ __LP_CHECK == line "<!-- args: " starts_with? and line " -->" ends_with? and if
            line.ptr 11 + line.len 15 - __lp_keep
            __lp_ex @ let e:LearnExercise in e.argsn! e.args! end ret
        end
        __lp_state @ __LP_PAGE == if
            line "# " starts_with? if
                __lp_lesson @
                let s:LearnLesson in s.title@ not if line.ptr 2 + line.len 2 - __lp_keep s.titlen! s.title! end end
            end
            line "### Try it: " starts_with? if line.ptr 12 + line.len 12 - __lp_tryn! __lp_try! at __lp_tryat! end
            line "### To do" streq if __lp_section @ __lp_sectionn @ __lp_tryn! __lp_try! at __lp_tryat! end
        end
        line "## " starts_with? if
            __lp_leave
            __lp_used @ __lp_sectionn @ 0 == or not if
                __lp_more @ strbuf_len if __lp_more @ ", " strbuf_append drop end
                __lp_more @ __lp_section @ __lp_sectionn @ strbuf_append drop
            end
            line.ptr 3 + line.len 3 - __lp_sectionn! __lp_section! 0 __lp_used! next __lp_from!
        end
        __lp_state @ __LP_HINTS == if
            line __lp_item
            let n in
                n line "<" starts_with? or if page at __lp_hint end
                n if at n + __lp_part! end
            end
        end
        __lp_state @ __LP_END == if
            line "Worth keeping: " starts_with? if at 15 + __lp_part! end
            line "</details>" streq if
                __lp_part @ 0 >= if
                    page __lp_part @ + at __lp_part @ - __lp_keep
                    __lp_ex @ let e:LearnExercise in e.keepn! e.keep! end
                    -1 __lp_part!
                end
                __lp_leave next __lp_from!
            end
        end
    end
end

#__lp_page [*, page:ptr | len:int] -> [*]
# The page's exercises, into __lp_lesson.
word __lp_page
    __LP_PAGE __lp_state! 0 __lp_ex! 0 __lp_from! "" __lp_sectionn! __lp_section! 0 __lp_used! -1 __lp_tryat! -1 __lp_part!
    __lp_more @ strbuf_reset drop 0 __lp_line!
    let page n in
        0 -1 0 "" 0
        let at fence body tag:str next in
            while at n < do
                1 __lp_line+!
                page at + n at - 10 index_of_byte dup 0 < if drop n at - end at +
                dup 1 + n min next!
                page at + swap at -
                let line:str in
                    fence 0 >= if
                        line trim "```" streq if
                            page fence tag page body + at body - __lp_fence
                            -1 fence!
                        end
                    elif line trim "```" starts_with? if
                        at fence! next body! line trim 3 - swap 3 + swap trim tag!
                    else
                        page at next line rtrim __lp_text
                    end
                end
                next at!
            end
        end
        __lp_leave
    end
end

#__learn_end [*, lesson, page:ptr | len:int] -> [*]
# What the page says after its last step.
word __learn_end
    let s:LearnLesson page:str in
        page "\n</details>\n\n## " last_index_of
        let at in
            at 0 < if ret end
            page.ptr at + 16 + page.len at - 16 - 10 str_cut drop
            let head:str text:str in
                __lp_learn @ Learn.ar@ let ar in
                    ar head arena_strdup s.end_titlen! s.end_title!
                    ar text trim arena_strdup s.end_textn! s.end_text!
                end
            end
        end
    end
end

#learn_end [* | exercise] -> [*, title:ptr, title_len:int, text:ptr | len:int]
# What the page says when the last step is done, empty at the others.
word learn_end
    let e:LearnExercise in
        e.lesson@ let s:LearnLesson in
            s.end_title@ e.at@ 1 + s.exercises@ da_len == and not if "" "" ret end
            s.end_title@ s.end_titlen@ s.end_text@ s.end_textn@
        end
    end
end

#__learn_lesson [*, learn, project:flag, name:ptr | len:int] -> [*]
# The tutorial or project of the name read, a lesson if it has exercises.
word __learn_lesson
    let l:Learn project name:str in
        l.ar@ LearnLesson.size arena_zalloc
        let s:LearnLesson in
            l.ar@ name arena_strdup s.namen! s.name!
            project s.project!
            l.docs@ l.docsn@ project if "projects" else "tutorials" end name "%s/%s/%s.md" sprintf
            let path:str in l.ar@ path arena_strdup s.pathn! s.path! path str_free end
            l.lessons@ da_len s.at!
            8 da_new s.exercises!
            s.path@ s.pathn@ __learn_read
            let page:str ok in
                ok if l __lp_learn! s __lp_lesson! page __lp_page project if s page __learn_end end end
                page str_free
            end
            s.title@ not if s.name@ s.namen@ s.titlen! s.title! end
            l s __learn_steps
            s.exercises@ da_len if l.lessons@ s da_push l.lessons! else s.exercises@ da_free end
        end
    end
end

# ---------------------------------------------------------------------------
#  A program put together from its definitions
# ---------------------------------------------------------------------------

#__learn_line [*, text:ptr, len:int | at:int] -> [* | next:int]
# Where the line at AT ends, its newline included; a string goes on over it.
word __learn_line
    0
    let t:str at quoted in
        while at t.len < do
            t.ptr at + u8@
            let c in
                at 1 + at!
                quoted if
                    c '\\' == if at 1 + at! end
                    c '"' == if 0 quoted! end
                elif c 10 == if break
                elif c '"' == if 1 quoted!
                elif c '#' == if
                    while at t.len < if t.ptr at + u8@ 10 != else 0 end do at 1 + at! end
                elif c '\'' == if
                    # (a character: '"', '\'')
                    at t.len < if t.ptr at + u8@ '\\' == if 3 else 2 end else 0 end
                    let n in at n + t.len <= if t.ptr at + n + 1 - u8@ '\'' == if at n + at! end end end
                end
            end
        end
        at t.len min
    end
end

# (what begins a definition, and which of them go on to an `end`)
const __LEARN_BLOCKS " word struct enum union variant macro inline relative grammar bits extend test test-each "
const __LEARN_LINES " import const global sized_global extern callback "

#__learn_first [*, line:ptr | len:int] -> [*, word:ptr | len:int]
# Its first word (a view).
word __learn_first
    let l:str in
        l ' ' index_of_byte let k in l.ptr k 0 < if l.len else k end end
    end
end

#__learn_is? [*, line:ptr, len:int, words:ptr | words_len:int] -> [* | flag]
# Its first word is one of those.
word __learn_is?
    let l:str words:str in
        l __learn_first " %s " sprintf
        let w:str in words w contains? w str_free end
    end
end

#__learn_ended? [*, line:ptr | len:int] -> [* | flag]
# Its last word, a comment after it left out, is `end`.
word __learn_ended?
    let l:str in
        l " #" last_index_of let k in l.ptr k 0 < if l.len else k end rtrim end
        let t:str in t "end" streq t " end" ends_with? or end
    end
end

#__learn_pieces [*, program:ptr | len:int] -> [* | list]
# Its imports and definitions (views), each with the comment and the effect right
# above it.  A comment
# with an empty line after it is one too.  A definition goes on with
# lines that are not indented when its `end` has not come.
word __learn_pieces
    strlist_new 0 -1 -1 0 0
    let t:str list at from note open ended in
        while at t.len < do
            t at __learn_line
            let next in
                t.ptr at + next at - rtrim
                let l:str in
                    l.len 0 == if
                        note 0 >= if list t.ptr note + at note - rtrim strlist_push list! -1 note! end
                    elif l __learn_above? open ended not and not and if
                        from 0 >= if list t.ptr from + at from - rtrim strlist_push list! -1 from! end
                        note 0 < if at note! end 0 open!
                    elif l __learn_goes_on? if
                        l "end" starts_with? if 0 open! end
                        l __learn_ended? ended!
                    elif open l __LEARN_BLOCKS __learn_is? l __LEARN_LINES __learn_is? or not and if
                        l __learn_ended? ended!
                    else
                        from 0 >= if list t.ptr from + at from - rtrim strlist_push list! end
                        note 0 >= if note else at end from! -1 note!
                        l __learn_ended? ended!
                        l __LEARN_BLOCKS __learn_is? ended not and open!
                    end
                end
                next at!
            end
        end
        from 0 < if note from! end
        from 0 >= if list t.ptr from + t.len from - rtrim strlist_push list! end
        list
    end
end

#__learn_above? [*, line:ptr | len:int] -> [* | flag]
# The line stands above a definition: a comment or an effect.
word __learn_above?
    let l:str in l.ptr u8@ let c in c '#' == c '[' == or end l "R:" starts_with? or end
end

#__learn_goes_on? [*, line:ptr | len:int] -> [* | flag]
# The line belongs to the definition before it.
word __learn_goes_on?
    let l:str in
        l.ptr u8@ let c in c ' ' == c 9 == or c '}' == or c ';' == or c ')' == or end
        l "end" starts_with? l.len 3 == if 1 else l.ptr 3 + u8@ ' ' == end and or
    end
end

#__learn_key [*, piece:ptr | len:int] -> [*, key:ptr | len:int]
# What it defines (a view): `word NAME`, `const NAME`, a whole import; a
# comment alone is its own key.
word __learn_key
    let p:str in
        p
        while dup if 2dup __learn_above? >r over u8@ ' ' == r> or else 0 end do 10 str_cut drop 2swap 2drop end
        10 str_cut drop 2drop
        let l:str in
            l.len not if p ret end
            # (`inline word NAME` is a word, `relative struct NAME` a struct)
            l "inline " starts_with? if l.ptr 7 + l.len 7 - l.len! l.ptr! end
            l "relative " starts_with? if l.ptr 9 + l.len 9 - l.len! l.ptr! end
            l "import" starts_with? l "callback " starts_with? or l "extern " starts_with? or if l ret end
            l l.ptr l.len ' ' index_of_byte
            let k in
                k 0 < if ret end
                l.ptr k 1 + + l.len k 1 + - 2dup ' ' index_of_byte
                let r:str n in 2drop l.ptr n 0 < if l.len else k 1 + n + end end
            end
        end
    end
end

#learn_merge [*, program:ptr, len:int, new:ptr, new_len:int | keep:flag] -> [*, text:ptr | len:int]
# The program with the definitions of NEW put in (a new string), those it has
# already in their place, or left as they are with KEEP.
word learn_merge
    let p:str n:str keep in p __learn_pieces n __learn_pieces keep end
    let have new keep in
        new strlist_foreach i in
            let w:str in
                have w __learn_key __learn_at
                let at in
                    at 0 < if have new i __learn_place at! have at w __learn_insert have!
                    elif keep not if have at w __learn_put end
                end
            end
        end
        have __learn_join
        have strlist_free new strlist_free
    end
end

#__learn_at [*, list, key:ptr | len:int] -> [* | at:int]
# The definition's place in the list, -1 for none.
word __learn_at
    let list k:str in
        list strlist_foreach i in __learn_key k streq if i ret end end
        -1
    end
end

#__learn_place [*, have, new | i:int] -> [* | at:int]
# Where the new definition I goes: an import after the imports, data before the
# words, a word before the next one of NEW that is there, else before main.
word __learn_place
    let have new i in
        new i strlist_get __learn_key
        let k:str in
            k "import" starts_with? if
                0 let last in have strlist_foreach j in "import" __learn_kind? if j 1 + last! end end last end ret
            end
            k "const " starts_with? k "global " starts_with? or k "sized_global " starts_with? or k "struct " starts_with? or k "enum " starts_with? or if
                have strlist_foreach j in "word " __learn_kind? if j ret end end
                have strlist_len ret
            end
        end
        new strlist_len i - for j in
            have new i j + strlist_get __learn_key __learn_at
            dup 0 >= if ret end drop
        end
        have "word main" __learn_at dup 0 < if drop have strlist_len end
    end
end

#__learn_kind? [*, piece:ptr, len:int, kind:ptr | kind_len:int] -> [* | flag]
word __learn_kind? 2swap __learn_key 2swap starts_with? end

#__learn_insert [*, list, at:int, piece:ptr | len:int] -> [* | list]
# (a strlist is an array with two cells for each)
word __learn_insert let list at p:str in list at 2 * p.len da_insert at 2 * p.ptr da_insert end end

#__learn_put [*, list, at:int, piece:ptr | len:int] -> [*]
word __learn_put let list at p:str in list at 2 * p.ptr da_set_at list at 2 * 1 + p.len da_set_at end end

#__learn_join [* | list] -> [*, text:ptr | len:int]
# The definitions with an empty line between them, but not between two imports,
# constants or the like of a line each.
word __learn_join
    1024 strbuf_new "" 0
    let list sb before:str lines in
        list strlist_foreach
            let p:str in
                p 10 index_of_byte 0 < if p ' ' str_cut drop 2drop else "" end
                let kind:str in
                    sb strbuf_len if sb "\n" strbuf_append kind before streq kind.len and kind "word" streq not and not if "\n" strbuf_append end sb! end
                    kind before.len! before.ptr!
                end
                sb p strbuf_append sb!
            end
        end
        sb "\n" strbuf_append strbuf_detach
    end
end

#__learn_steps [*, learn | lesson] -> [*]
# Each exercise's whole program: a tutorial's is the page's, a project's grows
# from step to step.
word __learn_steps
    let l:Learn s:LearnLesson in
        s.exercises@ da_foreach i in
            let e:LearnExercise in
                e.solution@ e.solutionn@ e.partn! e.part!
                s.project@ if
                    e.start@ e.startn@ e.addn! e.add!
                    i if
                        s.exercises@ i 1 - da_get let b:LearnExercise in b.solution@ b.solutionn@ end e.add@ e.addn@ 1 learn_merge
                        let t:str in l.ar@ t arena_strdup e.startn! e.start! t str_free end
                    end
                    e.start@ e.startn@ e.part@ e.partn@ 0 learn_merge
                    let t:str in l.ar@ t arena_strdup e.solutionn! e.solution! t str_free end
                end
            end
        end
    end
end

#learn_differs [*, program:ptr, len:int, other:ptr | other_len:int] -> [*, text:ptr | len:int]
# The definitions one of the programs has and the other has not, or has
# otherwise (a new string, "" for none).  Their order and comments that stand
# alone make no difference.
word learn_differs
    let a:str b:str in a __learn_pieces b __learn_pieces end
    64 strbuf_new
    let one two sb in
        2 for turn in
            turn if two one else one two end
            let these those in
                these strlist_foreach
                    let p:str in
                        p __learn_key p streq p "import" starts_with? not and not if
                            0 let there in
                                those strlist_foreach p streq if 1 there! end end
                                there not if sb turn if "only in the second: " else "only in the first: " end strbuf_append p __learn_key strbuf_append "\n" strbuf_append sb! end
                            end
                        end
                    end
                end
            end
        end
        one strlist_free two strlist_free
        sb strbuf_detach
    end
end

# ---------------------------------------------------------------------------
#  The lessons
# ---------------------------------------------------------------------------

#learn_dir [*] -> [*, path:ptr | len:int]
# The folder of what one writes: $XDG_DATA_HOME/l2-learn, else
# ~/.local/share/l2-learn (a new string).
word learn_dir
    "XDG_DATA_HOME" getenv over 0 > and if "l2-learn" path_join ret end
    2drop
    "HOME" getenv not if 2drop "." end
    ".local/share/l2-learn" path_join
end

#learn_open [*, docs:ptr, docs_len:int, dir:ptr | dir_len:int] -> [* | learn]
# The lessons of the folder DOCS, the tutorials and then the projects, with
# what is done in the folder DIR; free it with learn_free.  Without a README.md
# there it has no lessons.
word learn_open
    let docs:str dir:str in
        65536 arena_new
        let ar in
            ar Learn.size arena_zalloc
            let l:Learn in
                ar l.ar! ar docs arena_strdup l.docsn! l.docs! ar dir arena_strdup l.dirn! l.dir!
                32 da_new l.lessons! strlist_new l.wrong!
                64 strbuf_new __lp_more!
                docs "README.md" path_join
                let p:str in p __learn_read p str_free end
                let page:str ok in
                    2 for project in
                        page project if "(projects/" else "(tutorials/" end split
                        let parts in
                            parts strlist_foreach i in
                                let t:str in
                                    t ".md)" index_of
                                    let k in i 0 > k 0 > and if l project t.ptr k __learn_lesson end end
                                end
                            end
                            parts strlist_free
                        end
                    end
                    page str_free
                end
                __lp_more @ strbuf_free
                l __learn_progress
                l
            end
        end
    end
end

#learn_free [* | learn] -> [*]
word learn_free
    let l:Learn in
        l.lessons@ da_foreach
            let s:LearnLesson in
                s.exercises@ da_foreach LearnExercise.hints@ strlist_free end
                s.exercises@ da_free
            end
        end
        l.lessons@ da_free
        l.wrong@ strlist_foreach str_free end l.wrong@ strlist_free
        l.ar@ arena_free
    end
end

#learn_find [*, learn, what:ptr | len:int] -> [* | exercise]
# The exercise LESSON/NAME; for LESSON its first one that is open (the first
# when none is); 0 for none.
word learn_find
    '/' str_cut
    let l:Learn lesson:str name:str whole in
        l.lessons@ da_foreach
            let s:LearnLesson in
                s.name@ s.namen@ lesson streq if
                    whole not if s learn_lesson_next ret end
                    s.exercises@ da_foreach
                        let e:LearnExercise in e.name@ e.namen@ name streq if e ret end end
                    end
                end
            end
        end
        0
    end
end

#learn_lesson_next [* | lesson] -> [* | exercise]
# The lesson's first exercise that is open, else its first.
word learn_lesson_next
    let s:LearnLesson in
        s.exercises@ da_foreach
            let e:LearnExercise in e.state@ LEARN_OPEN == if e ret end end
        end
        s.exercises@ 0 da_get
    end
end

#learn_next [*, learn | exercise] -> [* | exercise]
# The one after it, 0 after the last.
word learn_next
    let l:Learn e:LearnExercise in
        e.lesson@
        let s:LearnLesson in
            e.at@ 1 + s.exercises@ da_len < if s.exercises@ e.at@ 1 + da_get ret end
            s.at@ 1 + l.lessons@ da_len < if l.lessons@ s.at@ 1 + da_get LearnLesson.exercises@ 0 da_get ret end
        end
        0
    end
end

#learn_before [*, learn | exercise] -> [* | exercise]
# The one before it, 0 before the first.
word learn_before
    let l:Learn e:LearnExercise in
        e.lesson@
        let s:LearnLesson in
            e.at@ if s.exercises@ e.at@ 1 - da_get ret end
            s.at@ if l.lessons@ s.at@ 1 - da_get LearnLesson.exercises@ dup da_len 1 - da_get ret end
        end
        0
    end
end

#learn_current [* | learn] -> [* | exercise]
# Where to go on: the first one that is open, else the first skipped one,
# else 0.
word learn_current
    let l:Learn in
        2 for state in
            l.lessons@ da_foreach
                LearnLesson.exercises@ da_foreach
                    let e:LearnExercise in e.state@ state if LEARN_SKIPPED else LEARN_OPEN end == if e ret end end
                end
            end
        end
        0
    end
end

#learn_done [* | lesson] -> [* | n:int]
# How many of the lesson's exercises are solved.
word learn_done
    0 let s:LearnLesson n in
        s.exercises@ da_foreach LearnExercise.state@ LEARN_DONE == if n 1 + n! end end
        n
    end
end

# ---------------------------------------------------------------------------
#  What is done: the file `progress`, a line "STATE LESSON/NAME" each
# ---------------------------------------------------------------------------

#__learn_progress [* | learn] -> [*]
# The states read.
word __learn_progress
    let l:Learn in
        l.lessons@ da_foreach LearnLesson.exercises@ da_foreach LEARN_OPEN LearnExercise.state! end end
        l.dir@ l.dirn@ "progress" path_join
        let p:str in p __learn_read p str_free end
        let t:str ok in
            t lines
            let ls in
                ls strlist_foreach
                    ' ' str_cut drop
                    let state:str what:str in
                        what '/' index_of_byte 0 > if l what learn_find else 0 end
                        let e:LearnExercise in
                            e if
                                state "done" streq if LEARN_DONE e.state! elif state "skipped" streq if LEARN_SKIPPED e.state! end
                            end
                        end
                    end
                end
                ls strlist_free
            end
            t str_free
        end
    end
end

#learn_mark [*, learn, exercise | state] -> [* | res:int]
# The exercise's state set and kept: 0, or a negative errno.  (The file is read
# again first: another program may have changed it.)
word learn_mark
    let l:Learn e:LearnExercise state in
        l __learn_progress
        # (a skipped one that was solved before stays solved)
        state LEARN_SKIPPED == e.state@ LEARN_DONE == and if 0 ret end
        state e.state!
        l.dir@ l.dirn@ mkdir_p
        let res in res 0 < if res ret end end
        1024 strbuf_new
        let sb in
            l.lessons@ da_foreach
                let s:LearnLesson in
                    s.exercises@ da_foreach
                        let x:LearnExercise in
                            x.state@ LEARN_OPEN != if
                                sb x.state@ LEARN_DONE == if "done" else "skipped" end s.name@ s.namen@ x.name@ x.namen@ "%s %s/%s\n" strbuf_printf sb!
                            end
                        end
                    end
                end
            end
            l.dir@ l.dirn@ "progress" path_join
            let p:str in p sb strbuf_str file_write_atomic p str_free end
            0 min
            sb strbuf_free
        end
    end
end

# ---------------------------------------------------------------------------
#  The file one writes
# ---------------------------------------------------------------------------

#learn_text [* | exercise] -> [*, text:ptr | len:int]
# The program the page starts with and its tests (a new string).
word learn_text
    let e:LearnExercise in e e.start@ e.startn@ __learn_with_tests end
end

#learn_start [*, learn | exercise] -> [*, text:ptr | len:int]
# The file at the start (a new string): learn_text's, but a project's step
# goes on with one's own program when one solved the step before.
word learn_start
    let l:Learn e:LearnExercise in
        e.lesson@ LearnLesson.project@ e.at@ and if
            e.lesson@ LearnLesson.exercises@ e.at@ 1 - da_get
            let b:LearnExercise in
                b.state@ LEARN_DONE == if
                    l b learn_path let p:str in p __learn_read p str_free end
                    let t:str ok in
                        ok if
                            b t __learn_own e.add@ e.addn@ 1 learn_merge
                            let now:str in e now __learn_with_tests now str_free end
                            t str_free ret
                        end
                        t str_free
                    end
                end
            end
        end
        e learn_text
    end
end

#__learn_with_tests [*, exercise, program:ptr | len:int] -> [*, text:ptr | len:int]
word __learn_with_tests
    rtrim
    let e:LearnExercise p:str in
        e.tests@ not if p "%s\n" sprintf ret end
        p LEARN_LINE e.tests@ e.testsn@ "%s\n\n%s\n\n%s\n" sprintf
    end
end

#__learn_own [*, exercise, text:ptr | len:int] -> [*, text:ptr | len:int]
# The file's part that is one's own: what is before the tests (their line
# may have been deleted: then up to the tests' first one).
word __learn_own
    let e:LearnExercise t:str in
        t LEARN_LINE index_of
        dup 0 < e.tests@ and if
            drop
            "\n" e.tests@ e.testsn@ '\n' str_cut drop 2drop str_cat
            let first:str in t first index_of first str_free end
        end
        let k in t k 0 >= if drop k end end
    end
end

#learn_path [*, learn | exercise] -> [*, path:ptr | len:int]
# The file for the exercise (a new string).
word learn_path
    let l:Learn e:LearnExercise in
        e.lesson@ let s:LearnLesson in l.dir@ l.dirn@ s.name@ s.namen@ e.name@ e.namen@ "%s/%s/%s.sl" sprintf end
    end
end

#learn_reset [*, learn | exercise] -> [* | res:int]
# The file as it was at the start: 0, or a negative errno.
word learn_reset let l e in l e l e learn_start end learn_write end

#learn_take [*, learn | exercise] -> [* | res:int]
# The page's program of the step before in place of one's own.
word learn_take dup learn_text learn_write end

#learn_write [*, learn, exercise, text:ptr | len:int] -> [* | res:int]
# The exercise's file with the text (taken): 0, or a negative errno.
word learn_write
    let l:Learn e:LearnExercise t:str in
        l e learn_path t
        let p:str t:str in
            p path_dir mkdir_p dup 0 < not if drop p t file_write 0 min end
            p str_free t str_free
        end
    end
end

#learn_work [*, learn | exercise] -> [*, path:ptr, len:int | res:int]
# The exercise's file, made when it is not there (a new string), with the
# page's tests: 0, or a negative errno.
word learn_work
    let l:Learn e:LearnExercise in
        l e learn_path
        let p:str in
            p __learn_read
            let t:str ok in
                ok if
                    e e t __learn_own __learn_with_tests
                    let now:str in now t streq if 0 else p now file_write 0 min end now str_free end
                else l e learn_reset end
                t str_free
            end
            let res in p res end
        end
    end
end

# ---------------------------------------------------------------------------
#  Checking it
# ---------------------------------------------------------------------------

# The limits, of CPU time, so that a slow or busy machine stops nothing: in
# seconds, or milliseconds (_MS), that pass for a whole compile or test run.
const __LEARN_BUILD_S 20
const __LEARN_BUILD_MS 1200000
const __LEARN_RUN_S 2           # (process_late's; the test runner has it for each test)
const __LEARN_TESTS_MS 1200000
const __LEARN_XCPU 152          # what sh says of a program stopped by SIGXCPU
const __LEARN_MEM "1048576"     # and its memory (KB)

#learn_compiles? [* | exercise] -> [* | flag:flag]
# The program runs the compiler (build.sl) or has it in it (eval.sl,
# l2build.sl), or makes large blocks that it saves (relptr.sl).  It reserves
# more addresses than a lesson's program may have otherwise, so there is no
# limit then, and its files may be larger.
word learn_compiles?
    let e:LearnExercise in
        e.start@ e.startn@
        let s:str in
            s "import build.sl" contains? s "import eval.sl" contains? or
            s "import l2build.sl" contains? or s "import relptr.sl" contains? or
        end
    end
end

const __LEARN_XFSZ 25           # SIGXFSZ

#learn_can_stop [*] -> [*]
# Before a program is started with a limit for what it prints: the signal that
# stops it has its default action.  A program that Python started (a CI's
# script) ignores it, and so would all that it starts.
word learn_can_stop __LEARN_XFSZ signal_default ignore end

#learn_file_limit [* | compiles:flag] -> [* | blocks:int]
# The limit for the files of a program, what it prints among them, in the
# shell's blocks of 512 bytes: one that prints without an end is stopped at
# 512 KB.  One that compiles writes larger ones.
word learn_file_limit if 524288 else 1024 end end

#learn_compiler [*, compiler:ptr | len:int] -> [*, path:ptr | len:int]
# The compiler for a program in any folder: its path made absolute, or the
# name that is looked up in the PATH (a new string).
word learn_compiler 2dup "/" contains? if path_abs else str_copy end end

#learn_check [*, exercise, text:ptr, text_len:int, path:ptr, path_len:int, compiler:ptr | compiler_len:int] -> [* | result]
# The text of the exercise's file (PATH, whose folder the imports are looked
# up in) compiled and run: free the result with learn_result_free.  It is a
# copy with the page's tests that runs.
word learn_check
    LearnResult.size halloc
    let e:LearnExercise text:str path:str compiler:str r:LearnResult in
        r LearnResult.size memzero 8 da_new r.tests!
        "l2-learn-" mkdtemp ignore
        let tmp:str in
            path path_dir getpid "%s/.learn-%d.sl" sprintf
            tmp "program" path_join
            let copy:str exe:str in
                e e text __learn_own __learn_with_tests
                e __learn_unmain
                let t:str in copy t file_write ignore t str_free end
                "sh" cmd_new "-c" cmd_arg __LEARN_BUILD_S "ulimit -c 0; ulimit -S -t %d; exec \"$0\" \"$@\"" sprintf let s:str in s cmd_arg s str_free end
                compiler cmd_arg copy cmd_arg "-o" cmd_arg exe cmd_arg "--temp-dir" cmd_arg tmp cmd_arg "--no-cache" cmd_arg "--no-effects" cmd_arg
                "--crash-handler" cmd_arg e.flags@ e.flagsn@ __learn_args __LEARN_BUILD_MS cmd_timeout
                let cmd in cmd cmd_capture cmd cmd_free end
                let o:str err:str code in
                    # (not run at all, or stopped for its time)
                    code 0 < code 126 == or code 127 == or code __LEARN_XCPU == or if
                        err str_free
                        compiler code -110 == code __LEARN_XCPU == or if "%s took too long" else "the compiler %s cannot be run" end sprintf err!
                    end
                    err copy path replace
                    let said:str in said __learn_said r.saidn! r.said! said str_free end
                    o str_free err str_free
                    code 0 == r.built!
                end
                r.built@ if r e exe path compiler __learn_run end
                copy unlink ignore copy str_free exe str_free
            end
            tmp rm_tree ignore tmp str_free
        end
        r.built@
        r.tests@ da_foreach LearnTest.ok@ and end
        r.tests@ da_len 0 > and r.ok!
        r
    end
end

#__learn_unmain [*, text:ptr, len:int | exercise] -> [*, text:ptr | len:int]
# A step's program has a main and its tests need the place: it gets another
# name (the text taken).
word __learn_unmain
    let e:LearnExercise in
        e.tests@ e.lesson@ LearnLesson.project@ and if
            let t:str in t "\nword main\n" "\nword mai_\n" replace t str_free end
            let t:str in t "\nword main " "\nword mai_ " replace t str_free end
        end
    end
end

#__learn_args [*, cmd, words:ptr | len:int] -> [* | cmd]
# Each of the words an argument.
word __learn_args
    split_ws
    let ls in
        ls strlist_foreach cmd_arg end
        ls strlist_free
    end
end

#__learn_said [*, text:ptr | len:int] -> [*, text:ptr | len:int]
# What the compiler said without its lines on what it did, also in its own
# compile-time code (a new string).
word __learn_said
    lines 256 strbuf_new
    let ls sb in
        ls strlist_foreach
            let t:str in
                t "[info]" starts_with? t " emitted" ends_with? or t "= note: compile-time stack:" contains? or
                t "= note: raised by compile-time code" contains? or t "= note: event handler " contains? or not if sb t strbuf_append "\n" strbuf_append sb! end
            end
        end
        ls strlist_free
        sb strbuf_str __learn_trim str_copy sb strbuf_free
    end
end

#__learn_trim [*, text:ptr | len:int] -> [*, text:ptr | len:int]
# The text without the empty lines around it.
word __learn_trim while dup 0 > if over u8@ 10 == else 0 end do 1 - swap 1 + swap end rtrim end

#__learn_run [*, result, exercise, exe:ptr, exe_len:int, path:ptr, path_len:int, compiler:ptr | compiler_len:int] -> [*]
# The program run, its tests' results or what it printed.  One that compiles
# others (build.sl) does it with the same compiler.
word __learn_run
    let r:LearnResult e:LearnExercise exe:str path:str compiler:str in
        # (what a main or a test prints goes to a file, 512 KB at most: one that
        # never ends printing is stopped)
        learn_can_stop
        "sh" cmd_new "-c" cmd_arg e learn_compiles? learn_file_limit e learn_compiles? if "unlimited" else __LEARN_MEM end e.tests@ if "" else "exec > \"$0.out\" 2> \"$0.err\"; " end "ulimit -c 0; ulimit -f %d; ulimit -t 600; ulimit -v %s; %sexec \"$0\" \"$@\"" sprintf
        let s:str in s cmd_arg s str_free end
        exe cmd_arg e.args@ e.argsn@ __learn_args e.input@ if e.input@ e.inputn@ "\n" str_cat let s:str in s cmd_stdin s str_free end else "" cmd_stdin end __LEARN_TESTS_MS cmd_timeout cmd_group
        compiler learn_compiler let c:str in "L2S" c cmd_env c str_free end
        # (a file it writes goes away with the program)
        exe path_dir cmd_cwd
        e.tests@ if "--format" cmd_arg "json" cmd_arg "--color" cmd_arg "never" cmd_arg "--timeout" cmd_arg __LEARN_RUN_S 1000 * int>str cmd_arg "--cpu-time" cmd_arg end
        let cmd in e.tests@ if cmd cmd_capture else exe cmd __learn_wait end cmd cmd_free end
        let o:str err:str code in
            e.tests@ if
                r o __learn_tests
                r.tests@ da_len 0 == if
                    r 0 "the tests" path __learn_main? if
                        "None of them ran: your code has a word `main`, which is then the program. Give it another name." str_copy
                    else code err __learn_ended end __learn_add
                end
            elif code 0 < code 128 >= or if
                r 0 "it runs to its end" code err __learn_ended __learn_add
            else
                exe ".out" str_cat let p:str in p __learn_read drop p str_free end
                let all:str in all e.out@ e.outn@ learn_compare all str_free end
                let why:str in r why.len 0 == "it prints what it shall" why __learn_add end
            end
            o str_free err str_free
        end
    end
end

#__learn_main? [*, path:ptr | len:int] -> [* | flag]
# Whether the file defines main.
word __learn_main?
    __learn_read not if 2drop 0 ret end
    let t:str in t "\nword main" contains? t.ptr t.len str_free end
end

#__learn_wait [*, exe:ptr, exe_len:int | cmd] -> [*, out:ptr, out_len:int, err:ptr, err_len:int | code:int]
# A program that writes to files run within its time: "", what it said on
# stderr and its exit code (-110: it waited too long).
word __learn_wait
    let exe:str cmd in
        monotonic_ns cmd cmd_spawn 0
        let start pid code in
            pid 0 < if pid code!
            else
                begin
                    pid WNOHANG waitpid code!
                    pid == if code exit_code code! break end
                    pid __LEARN_RUN_S 1000 * start process_late
                    let why ms in
                        why if
                            pid SIGKILL kill_tree ignore pid wait_code ignore
                            why 2 == if -110 else __LEARN_XCPU end code! break
                        end
                    end
                    2 sleep_ms
                again
            end
            "" str_copy
            exe ".err" str_cat let p:str in p file_read not if 2drop "" str_copy end p str_free end
            code
        end
    end
end

#__learn_ended [*, code:int, err:ptr | len:int] -> [*, text:ptr | len:int]
# How a program that did not end well ended (a new string).
word __learn_ended
    trim
    let code err:str in
        code -110 == if "it had not ended after its time, most of it spent waiting" __learn_why ret end
        err learn_plain nip if err __learn_why ret end
        code 128 > if code 128 - signal_name else "" end
        let sig:str in
            sig learn_plain nip if sig learn_plain str_copy ret end
            sig.len if sig "it crashed (%s)" sprintf else code "it ended with exit code %d" sprintf end
        end
        let said:str in
            err.len if said err "%s\n%s" sprintf said str_free else said end
        end
    end
end

#__learn_add [*, result, ok:flag, name:ptr, name_len:int, why:ptr | why_len:int] -> [*]
# A test's result (the name copied, WHY taken).
word __learn_add
    LearnTest.size halloc
    let r:LearnResult ok name:str why:str t:LearnTest in
        ok t.ok! name str_copy t.namen! t.name! why t.whyn! t.why!
        r.tests@ t da_push r.tests!
    end
end

#__learn_good? [*, status:ptr | len:int] -> [* | flag:flag]
# A test marked @xfail is good when it fails: so a page checks that a test the
# learner writes finds a mistake.
word __learn_good? 2dup "passed" streq -rot "xfailed" streq or end

#__learn_tests [*, result, report:ptr | len:int] -> [*]
# The tests' results from test.sl's JSON report.
word __learn_tests
    json_parse
    let r:LearnResult j in
        j not if ret end
        j "tests" json_get
        let ts in
            ts if
                ts json_len for i in
                    ts i json_at
                    let t in
                        t "status" json_get json_str __learn_good?
                        let ok in r ok t "name" json_get json_str ok if "" str_copy
                            else
                                t "message" json_get json_str
                                # (of a test that crashed, what it said is in "stderr")
                                2dup learn_plain nip if t "stderr" json_get json_str else "" end str_cat
                                let m:str in m __learn_why m str_free end
                            end __learn_add
                        end
                    end
                end
            end
        end
        j json_free
    end
end

#__learn_why [*, message:ptr | len:int] -> [*, text:ptr | len:int]
# A test's message without the places, its lines' indent off; of a crash what
# happened in plain words, and the word it was in (a new string).
word __learn_why
    2dup learn_plain
    let said:str plain:str in
        plain.len if
            said "error: " index_of
            let k in
                k 0 < if plain str_copy ret end
                said.ptr k + said.len k - crash_brief
                let what:str in
                    what " in word __" index_of dup 0 >= if what.ptr swap what! else drop end
                    plain what "%s\n(%s)" sprintf ret
                end
            end
        end
        said
    end
    lines 128 strbuf_new
    let ls sb in
        ls strlist_foreach
            let t:str in
                # (PATH:LINE: assert= failed; the source line follows it)
                t " " starts_with? not if
                    t ": " index_of let k in k 0 >= if t.ptr k + 2 + t.len k - 2 - t! end end
                    t " failed" ends_with? if continue end
                    sb t strbuf_append "\n" strbuf_append sb!
                else
                    sb t.len 4 > if t.ptr 4 + t.len 4 - else t end strbuf_append "\n" strbuf_append sb!
                end
            end
        end
        ls strlist_free
        sb strbuf_str rtrim str_copy sb strbuf_free
    end
end

#learn_compare [*, out:ptr, out_len:int, want:ptr | want_len:int] -> [*, text:ptr | len:int]
# Where what a program printed is not what it shall print (a new string, ""
# when it is).  Spaces at a line's end and empty lines at the end do not count.
word learn_compare
    rtrim lines -rot rtrim lines
    let want have in
        want strlist_len have strlist_len max
        let n in
            0 "" str_copy
            let i why:str in
                while i n < why.len 0 == and do
                    want i __learn_nth have i __learn_nth
                    let w:str whas h:str hhas in
                        w h streq whas hhas == and not if
                            why str_free
                            hhas not if i 1 + w "line %d is missing: %s" sprintf
                            elif whas not if i 1 + h "line %d is too much: %s" sprintf
                            else i 1 + w h "line %d shall be: %s\n        but it is: %s" sprintf end why!
                        end
                    end
                    i 1 + i!
                end
                want strlist_free have strlist_free
                why
            end
        end
    end
end

#__learn_nth [*, list | i:int] -> [*, text:ptr, len:int | there:flag]
word __learn_nth
    let ls i in i ls strlist_len < if ls i strlist_get rtrim 1 else "" 0 end end
end

#learn_plain [*, said:ptr | len:int] -> [*, text:ptr | len:int]
# In plain words what a program did that crashed or did not end, from what the
# crash handler, the test runner or this library said ("" for anything else),
# and what a test marked @xfail says that passes.
word learn_plain
    let t:str in
        t "marked @xfail" contains? if "There is a mistake in this one, and nothing was said about it." ret end
        t "native stack overflow" contains? if "A word calls itself again and again. Where shall it stop?" ret end
        t "stack overflow" contains? if "The stack grew and grew: a loop leaves something on it each time round." ret end
        t "SIGXFSZ" contains? t "printed more than" contains? or if "It printed and printed, so it was stopped. What shall end the loop?" ret end
        t "spent waiting" contains? if "It did not end and did little meanwhile, so it was stopped. What does it wait for?" ret end
        t "far longer than its" contains? if "It did not end for a very long time, so it was stopped." ret end
        t "time limit" contains? t "ran longer" contains? or t "SIGXCPU" contains? or t "stopped after" contains? or if "It ran and ran, so it was stopped. What shall end the loop?" ret end
        t "out of memory" contains? if "It asked for more memory than there is. Is a size wrong, or does a loop ask for more each time round?" ret end
        t "segmentation fault" contains? t "SIGSEGV" contains? or if
            "It crashed: it read or wrote at a place that is not its own. `@` and `!` need an address, and for `!` the address comes first: `addr value !`." ret
        end
        t "arithmetic error" contains? t "division" contains? or t "SIGFPE" contains? or if "It crashed: it divided by 0." ret end
        t "crashed" contains? if "It crashed." ret end
        t "before it ended" contains? if "The program ended itself in the middle of the test, with `exit` or with an error." ret end
        ""
    end
end

# ---------------------------------------------------------------------------
#  One's program beside the page's
# ---------------------------------------------------------------------------

#learn_other_way [*, exercise, text:ptr | len:int] -> [*, way:ptr, way_len:int | shorter:flag]
# The words of the page's solution that one's program (the exercise's file)
# writes in another way, when they are not longer (a new string, "" for none),
# and whether they are shorter.  Names of locals, comments and line breaks make
# no difference.
word learn_other_way
    let e:LearnExercise text:str in e e text __learn_own end
    let e:LearnExercise own:str in
        own __learn_words e.part@ e.partn@ __learn_words 256 strbuf_new 0 0
        let mine theirs sb a b in
            # (of a step's program the words that are the step's)
            e.lesson@ LearnLesson.project@ if mine theirs __learn_named mine! end
            theirs strlist_foreach
                let w:str in
                    w __learn_same let ws:str n in
                        n b + b! 0
                        let known in
                            mine strlist_foreach __learn_same drop let ms:str in ms ws streq if 1 known! end ms str_free end end
                            known not if
                                sb strbuf_len if sb "\n\n" strbuf_append sb! end
                                sb w strbuf_append sb!
                            end
                        end
                        ws str_free
                    end
                end
            end
            mine strlist_foreach __learn_same a + a! str_free end
            mine strlist_free theirs strlist_free
            # (one's own is the shorter one)
            a b < if "" str_copy sb strbuf_free else sb strbuf_detach end
            b a <
        end
    end
end

#__learn_named [*, list | like] -> [* | list]
# The definitions of the list (taken) that have the name of one in the other.
word __learn_named
    strlist_new
    let all like some in
        all strlist_foreach
            let w:str in
                like strlist_foreach __learn_key w __learn_key streq if some w strlist_push some! end end
            end
        end
        all strlist_free some
    end
end

#__learn_words [*, program:ptr | len:int] -> [* | list]
# Its definitions of words (views): from a line that begins with `word` to the
# line before the next one that begins at the left, `end` included.
word __learn_words
    strlist_new -1
    let t:str list from in
        t.len for at in
            at 0 == if 1 else t.ptr at + 1 - u8@ 10 == end
            t.ptr at + u8@ dup 32 != swap 10 != and and if
                t.ptr at + t.len at -
                let l:str in
                    l "word " starts_with? if
                        from 0 >= if list t.ptr from + at from - rtrim strlist_push list! end
                        at from!
                    elif l "end" starts_with? not if
                        from 0 >= if list t.ptr from + at from - rtrim strlist_push list! end
                        -1 from!
                    end
                end
            end
        end
        from 0 >= if list t.ptr from + t.len from - rtrim strlist_push list! end
        list
    end
end

#__learn_same [*, word:ptr | len:int] -> [*, form:ptr, len:int | n:int]
# The word with one space between its tokens, without comments, its locals
# numbered (a new string), and how many tokens it has.
word __learn_same
    __learn_tokens
    128 strbuf_new strlist_new 0
    let toks sb names naming in
        toks strlist_foreach i in
            let t:str in
                t "in" streq if 0 naming! end
                t __learn_base let k in
                    naming if names t.ptr k strlist_push names! end
                    -1
                    let at in
                        names strlist_foreach j in t.ptr k streq if j at! end end
                        at 0 >= if sb at "$%d" sprintf let s:str in s strbuf_append s str_free end t.ptr k + t.len k - strbuf_append
                        else sb t strbuf_append end
                        " " strbuf_append sb!
                    end
                end
                # (`for i in`: its name; `for` alone has none)
                t "let" streq if 1 naming! end
                t "for" streq t "_foreach" ends_with? or if i 2 + toks strlist_len < if toks i 2 + strlist_get "in" streq if 1 naming! end end end
            end
        end
        sb strbuf_detach toks strlist_len
        toks strlist_free names strlist_free
    end
end

#__learn_base [*, token:ptr | len:int] -> [* | n:int]
# How long the name is a token begins with: `sum` of `sum!` and `sum+!`, `r` of
# `r.w@`.
word __learn_base
    let t:str in
        t "+!" ends_with? if t.len 2 - for i in t.ptr i + u8@ '.' == if i ret end end t.len 2 - ret end
        t.len for i in t.ptr i + u8@ let c in c '.' == c ':' == or c '!' == or c '@' == or if i ret end end end
        t.len
    end
end

#__learn_tokens [*, text:ptr | len:int] -> [* | list]
# Its tokens (views), a string whole, comments left out.
word __learn_tokens
    strlist_new 0
    let t:str list at in
        while at t.len < do
            t.ptr at + u8@
            let c in
                c 32 <= if at 1 + at! continue end
                c '#' == if while at t.len < if t.ptr at + u8@ 10 != else 0 end do at 1 + at! end continue end
                at
                let from in
                    c '"' == if
                        at 1 + at!
                        while at t.len < if t.ptr at + u8@ '"' != else 0 end do at t.ptr at + u8@ '\\' == if 2 else 1 end + at! end
                        at 1 + t.len min at!
                    end
                    while at t.len < if t.ptr at + u8@ 32 > else 0 end do at 1 + at! end
                    list t.ptr from + at from - strlist_push list!
                end
            end
        end
        list
    end
end

#learn_result_free [* | result] -> [*]
word learn_result_free
    let r:LearnResult in
        r.tests@ da_foreach
            let t:LearnTest in t.name@ t.namen@ str_free t.why@ t.whyn@ str_free t hfree end
        end
        r.tests@ da_free r.said@ r.saidn@ str_free r hfree
    end
end

# ---------------------------------------------------------------------------
#  The page's text in plain letters
# ---------------------------------------------------------------------------

const __LR_SPACE 1          # a space that stays in its line, until the end

#learn_render [*, markdown:ptr, len:int | width:int] -> [*, text:ptr | len:int]
# Markdown as text in lines of at most WIDTH columns (a new string): code is
# four columns in, a heading's marks, a link's address, an HTML comment and a
# mark for the docs' tests are left out.
word learn_render
    let md:str width in
        md lines 1024 strbuf_new 64 strbuf_new 0
        let ls sb par fence in
            0
            let i in
                while i ls strlist_len < do
                    ls i strlist_get
                    let t:str in
                        fence if
                            t trim "```" streq if 0 fence! sb __lr_gap sb!
                            elif t trim "# docs:skip-check" starts_with? not if sb "    " strbuf_append t strbuf_append "\n" strbuf_append sb! end
                        elif t trim "```" starts_with? if
                            sb par width __lr_flush sb!
                            1 fence!
                            t trim "```output" streq if sb __lr_ungap "\nprints\n\n" strbuf_append sb! else sb __lr_gap sb! end
                        elif t "|" starts_with? if
                            sb par width __lr_flush sb!
                            sb ls i width __lr_table i! sb!
                        elif t trim nip 0 == t "<" starts_with? or if
                            sb par width __lr_flush sb!
                        elif t "#" starts_with? if
                            sb par width __lr_flush __lr_gap t __lr_unhead strbuf_append "\n\n" strbuf_append sb!
                        else
                            t __lr_item if sb par width __lr_flush sb! end
                            par strbuf_len if par " " strbuf_append par! end
                            par t par strbuf_len if ltrim end __lr_inline par!
                        end
                    end
                    i 1 + i!
                end
            end
            sb par width __lr_flush sb!
            par strbuf_free ls strlist_free
            sb strbuf_str __learn_trim str_copy sb strbuf_free
            let t:str in
                t.len for k in t.ptr k + u8@ __LR_SPACE == if t.ptr k + ' ' u8! end end
                t
            end
        end
    end
end

#__lr_unhead [*, line:ptr | len:int] -> [*, text:ptr | len:int]
word __lr_unhead while dup 0 > if over u8@ '#' == else 0 end do 1 - swap 1 + swap end trim end

#__lr_ungap [* | sb] -> [* | sb]
# The newlines at the end off but one.
word __lr_ungap
    let sb in
        while sb strbuf_len 1 > if sb strbuf_str drop sb strbuf_len + 2 - dup u8@ 10 == swap 1 + u8@ 10 == and else 0 end do
            sb dup strbuf_len 1 - strbuf_truncate sb!
        end
        sb
    end
end

#__lr_gap [* | sb] -> [* | sb]
# An empty line at the end, unless nothing is there yet.
word __lr_gap __lr_ungap dup strbuf_len if "\n" strbuf_append end end

#__lr_item [*, line:ptr | len:int] -> [* | n:int]
# How long a list item's mark at the line's start is ("- ", "2. "), 0 for none.
word __lr_item
    2dup "- " starts_with? if 2drop 2 ret end
    __lp_item
end

#__lr_inline [*, sb, text:ptr | len:int] -> [* | sb]
# The text without what marks links and bold.
word __lr_inline
    0 0 0
    let sb t:str i code open_ in
        while i t.len < do
            t.ptr i + u8@
            let c in
                c '`' == if code not code! end
                c '[' == code not and if
                    # ([TEXT](ADDRESS))
                    t.ptr i + t.len i - "](" index_of t.ptr i + t.len i - ')' index_of_byte
                    let mid end_ in
                        mid 0 > end_ mid > and if
                            sb t.ptr i + 1 + mid 1 - __lr_inline sb! i end_ + 1 + i! continue
                        end
                    end
                end
                c '*' == code not and i 1 + t.len < and if t.ptr i + 1 + u8@ '*' == else 0 end if i 2 + i! continue end
                # (*TEXT*)
                c '*' == code not and if
                    i 1 + t.len < if t.ptr i + 1 + u8@ is_alnum? else 0 end
                    i 0 == if 1 else t.ptr i + 1 - u8@ is_alnum? not end and
                    open_ or if open_ not open_! i 1 + i! continue end
                end
                # (a space in code: no place to break the line)
                sb code c ' ' == and if __LR_SPACE else c end strbuf_append_char sb! i 1 + i!
            end
        end
        sb
    end
end

#__lr_flush [*, sb, par | width:int] -> [* | sb]
# The paragraph gathered in PAR added in lines, PAR emptied.
word __lr_flush
    let sb par width in
        par strbuf_len 0 == if sb ret end
        # (a list's items stand together)
        par strbuf_str __lr_item
        let hang in
            hang sb strbuf_len and if sb __lr_ungap sb! sb __lr_last_item? not if sb "\n" strbuf_append sb! end else sb __lr_gap sb! end
            sb par strbuf_str hang width learn_fill "\n" strbuf_append
        end
        par strbuf_reset drop
    end
end

#__lr_last_item? [* | sb] -> [* | flag]
# Whether the last paragraph is a list's item.
word __lr_last_item?
    strbuf_str rtrim
    let t:str in
        t "\n\n" last_index_of let k in k 0 >= if t.ptr k + 2 + t.len k - 2 - t! end end
        t __lr_item 0 !=
    end
end

#__lr_width [*, text:ptr | len:int] -> [* | n:int]
# Its columns (str_width counts none for a __LR_SPACE).
word __lr_width 2dup __LR_SPACE count_byte -rot str_width + end

#learn_fill [*, sb, text:ptr, len:int, hang:int | width:int] -> [* | sb]
# The text's words in lines of at most WIDTH columns, each but the first HANG
# columns in, and a newline.
word learn_fill
    let sb t:str hang width in
        t split_ws 0
        let ws col in
            ws strlist_foreach i in
                let w:str in
                    w __lr_width
                    let n in
                        i 0 > if
                            col n + 1 + width > if sb "\n" strbuf_append sb! hang for sb ' ' strbuf_append_char sb! end hang col!
                            else sb ' ' strbuf_append_char sb! col 1 + col! end
                        end
                        sb w strbuf_append sb! col n + col!
                    end
                end
            end
            ws strlist_free
        end
        sb "\n" strbuf_append
    end
end

#__lr_cells [*, line:ptr | len:int] -> [* | cells]
# A table's row: its cells, `\|` a bar (a strlist of new strings).
word __lr_cells
    strlist_new 32 strbuf_new 1
    let t:str cells sb i in
        while i t.len < do
            t.ptr i + u8@
            let c in
                c '\\' == i 1 + t.len < and if sb t.ptr i + 1 + u8@ strbuf_append_char sb! i 1 + i!
                elif c '|' == if
                    16 strbuf_new sb strbuf_str trim __lr_inline
                    let cell in cells cell strbuf_detach strlist_push cells! end
                    sb strbuf_reset sb!
                else sb c strbuf_append_char sb! end
            end
            i 1 + i!
        end
        sb strbuf_free cells
    end
end

#__lr_table [*, sb, lines, i:int | width:int] -> [*, sb | i:int]
# The table that starts at the line I: its columns under each other, the last
# one on a line of its own when there is no room.  The table's last line.
word __lr_table
    8 da_new 8 da_new
    let sb ls i width rows wide in
        while i ls strlist_len < if ls i strlist_get "|" starts_with? else 0 end do
            ls i strlist_get
            let t:str in
                t "|-" starts_with? t "|:" starts_with? or t "| -" starts_with? or not if
                    t __lr_cells
                    let cells in
                        rows cells da_push rows!
                        cells strlist_foreach k in
                            __lr_width let n in k wide da_len < if wide k da_get n max wide swap k swap da_set_at else wide n da_push wide! end end
                        end
                    end
                end
            end
            i 1 + i!
        end
        wide da_len 1 - 0
        let last_ total in
            wide da_foreach 2 + total + total! end
            sb __lr_gap sb!
            rows da_foreach
                let cells in
                    cells strlist_foreach k in
                        let c:str in
                            k last_ == total 2 - width > and k 0 > and c.len 0 > and if
                                sb __lr_unpad "\n  " strbuf_append sb!
                                sb c 2 width learn_fill dup dup strbuf_len 1 - strbuf_truncate drop sb!
                            else
                                sb c strbuf_append sb!
                                k last_ < if wide k da_get 2 + c __lr_width - 0 max for sb ' ' strbuf_append_char sb! end end
                            end
                            c str_free
                        end
                    end
                    cells strlist_free
                    sb __lr_unpad "\n" strbuf_append sb!
                end
            end
        end
        rows da_free wide da_free
        sb __lr_gap i 1 -
    end
end

#__lr_unpad [* | sb] -> [* | sb]
# The spaces at the end off.
word __lr_unpad
    let sb in
        sb strbuf_str
        while dup 0 > if 2dup + 1 - u8@ ' ' == else 0 end do 1 - end
        nip sb swap strbuf_truncate
    end
end
