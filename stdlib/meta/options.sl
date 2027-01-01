# meta/options.sl - the options of the compiler, and those of a metaprogram
#
# Of each option it is said once what it is called, what comes after it, what
# it does and what it does not go with (meta/compiler_options.sl).  The
# compiler reads its command line by it and prints --help from it, and so
# does a metaprogram, which may add options of its own or take some away:
#
#   import meta/options.sl
#
#   "My project" options_heading
#   "--fast" option_new
#       "the build for the servers" option_short
#       "--fast\n-O3, and everything else the servers want." option_long
#       "--debug" "it is for a program that is done" option_excludes
#   "--name -N" option_new
#       OPT_VALUE "NAME" option_value
#       "what the program calls itself" option_short
#   "--no-gs" option_remove
#
#   option_find       what is said of an option
#   option_takes      whether a value comes after it
#   option_name       the option an argument names (--NAME of --NAME=VALUE)
#   options_refused   what is wrong with the options given together
#   options_help      the text of --help: the options of every day
#   options_help_all  the text of --help-all
#   option_help       the text of --help OPTION
#   options_completion  what makes bash complete them
#
# (meta/default.sl has the words for a whole command line.)

import stdlib.sl
import ../lang/short_circuit.sl
import ../lang/is.sl
import strbuf.sl
import str.sl
import dyn_arr.sl

# What comes after an option: nothing; a value, always; the next argument
# when it is no option, when it is that and no .sl file, when it is a number.
const OPT_NONE 0
const OPT_VALUE 1
const OPT_PATH 2
const OPT_FILE 3
const OPT_NUMBER 4

# What an option does not go with: "X cannot be used with Y: WHY", the same
# with all of the error given, or what it needs.
const RULE_EXCLUDES 0
const RULE_REFUSES 1
const RULE_NEEDS 2

struct OptionRule
    field next ptr          # the option's next one (0: none)
    field kind int          # RULE_*
    field options str       # the options it is about, a blank between them
    field text str
end

struct OptionInfo
    field names str         # all of its names, a blank between them
    field kind int          # OPT_*
    field arg str           # what the help calls its value ("": it takes none)
    field values str        # the values there are, a blank between them ("": any)
    field short str         # the lines of --help-all
    field everyday str      # those of --help ("": it is not in it)
    field long str          # the text of --help OPTION
    field title str         # the heading it is under
    field rules ptr         # its first OptionRule (0: none)
    field gone bool         # it was taken away, or said anew
end

private
    global all              # the options, in their order (0: not made yet)
    global own_from         # where those of a metaprogram start
    global now              # the option that is being told about
    global title
    global title_n

    global room             # memory for what is said next, and how much is left
    global room_n

    # Memory for one of these: they are never given back, so many share a block.
    [* | n:int] -> [* | p:ptr]
    word take
        let n in
            room_n @ n < if 16384 alloc room! 16384 room_n! end
            room @ room n +! room_n 0 n - +!
        end
    end

    [* | i:int] -> [* | o:OptionInfo]
    word nth all @ swap da_get as OptionInfo end

    # The compiler's own, made at the first use.
    [*] -> [*]
    word ready
        all @ 0 == if
            128 da_new all!
            compiler_options
            all @ da_len own_from!
        end
    end

    # The word at the front of the list, and what is after it.
    [* | list:str] -> [*, word:str | rest:str]
    word cut-word
        let a n in
            a n ' ' index_of_byte let i in
                i 0 < if a n a n + 0
                else a i a i + 1 + n i - 1 - end
            end
        end
    end

    # The line at the front of the text, without its newline, and what is after it.
    [* | text:str] -> [*, line:str | rest:str]
    word cut-line
        let a n in
            a n '\n' index_of_byte let i in
                i 0 < if a n a n + 0
                else a i a i + 1 + n i - 1 - end
            end
        end
    end

    # One of the names is that one.
    [*, names:str | name:str] -> [* | bool]
    word named?
        let a n name:str in
            while n 0 > do
                a n cut-word n! a! name streq if 1 ret end
            end
            0
        end
    end

    # The option of that name, taken away or not; 0 when none is.
    [* | name:str] -> [* | o:ptr]
    word look-up
        let name:str in
            ready
            # (the last first: it may be said anew)
            all @ da_len dup for i in
                dup 1 - i - nth let o:OptionInfo in
                    o.names@ name named? if drop o ret end
                end
            end
            drop 0 as ptr
        end
    end

    [*, list:str, text:str | kind:int] -> [*]
    word add-rule
        OptionRule.size take now @ as OptionInfo
        let list:str text:str kind r:OptionRule o:OptionInfo in
            0 as ptr r.next! kind r.kind! list r.options! text r.text!
            o.rules@ 0 == if r o.rules!
            else
                o.rules@ as OptionRule let last:OptionRule in
                    while last.next@ 0 != do last.next@ as OptionRule last! end
                    r last.next!
                end
            end
        end
    end
end

# The options after this are listed under that heading.
[* | text:str] -> [*]
word options_heading ready title_n! title! end

# An option, by all of its names, a blank between them; the words below say
# the rest of it.  Until then it takes no value.  One that has the first of
# the names already is no more.  (The strings are not copied.)
[* | names:str] -> [*]
word option_new
    ready
    OptionInfo.size take let names:str o:OptionInfo in
        names cut-word 2drop look-up as OptionInfo let old:OptionInfo in old if 1 old.gone! end end
        names o.names! OPT_NONE o.kind! "" o.arg! "" o.values! "" o.short! "" o.everyday! "" o.long!
        title @ title_n @ o.title! 0 as ptr o.rules! 0 o.gone!
        o now!
        all @ o da_push all!
    end
end

# What comes after it (OPT_*), and what the help calls that.
[*, kind:int | arg:str] -> [*]
word option_value
    now @ as OptionInfo let kind arg:str o:OptionInfo in kind o.kind! arg o.arg! end
end

# The values there are, a blank between them: a shell completes them.
[* | list:str] -> [*]
word option_values now @ as OptionInfo let list:str o:OptionInfo in list o.values! end end

# Its lines in --help-all.
[* | text:str] -> [*]
word option_short now @ as OptionInfo let text:str o:OptionInfo in text o.short! end end

# Its lines in --help, which has only the options that say this (and those of
# a metaprogram).
[* | text:str] -> [*]
word option_everyday now @ as OptionInfo let text:str o:OptionInfo in text o.everyday! end end

# What --help OPTION prints (%c in it is the program's name).
[* | text:str] -> [*]
word option_long now @ as OptionInfo let text:str o:OptionInfo in text o.long! end end

# It cannot be given with any of these options (by their first names, a blank
# between them), and why; the kind of what is built, exe shared static obj
# module, may be one of them.
[*, list:str | why:str] -> [*]
word option_excludes RULE_EXCLUDES add-rule end

# The same, text being all of the error.
[*, list:str | text:str] -> [*]
word option_refuses RULE_REFUSES add-rule end

# It needs one of these, else text is the error.
[*, list:str | text:str] -> [*]
word option_needs RULE_NEEDS add-rule end

# The option is none any more, by any of its names.
[* | name:str] -> [*]
word option_remove look-up as OptionInfo let o:OptionInfo in o if 1 o.gone! end end end

# What is said of the option of that name; 0 when there is none.
[* | name:str] -> [* | o:ptr]
word option_find look-up as OptionInfo let o:OptionInfo in o and-if o.gone@ not end if o else 0 as ptr end end end

# Whether the option of that name was taken away (option_remove).
[* | name:str] -> [* | bool]
word option_removed? look-up as OptionInfo let o:OptionInfo in o and-if o.gone@ end end end

# Whether, and which, value comes after the option of that name (OPT_*).
[* | name:str] -> [* | kind:int]
word option_takes option_find as OptionInfo let o:OptionInfo in o if o.kind@ else OPT_NONE end end end

private
    # The text is a whole number, a - before it allowed.
    [*, a:ptr | n:int] -> [* | bool]
    word number-text?
        let a n in
            n 0 > if a u8@ '-' == if 1 a+! -1 n+! end end
            n 0 <= if 0 ret end
            n for i in a i + u8@ dup '0' < swap '9' > or if 0 ret end end
            1
        end
    end

    # The names of the option and what its value is called, as the help has them.
    [*, sb:ptr | o:OptionInfo] -> [* | sb:ptr]
    word put-names
        let sb o:OptionInfo in
            o.names@ let a n in
                n for i in a i + u8@ let c in c ' ' == if sb ", " strbuf_append else sb c strbuf_append_char end drop end end
            end
            o.arg@ let a n in
                n if
                    # (written right after the name: --emit-header[=FILE], -Wl,OPT)
                    a u8@ ',' == or-if n 2 >= and-if a "[=" drop 2 memeq end end if else sb ' ' strbuf_append_char drop end
                    sb a n strbuf_append drop
                end
            end
            sb
        end
    end

    const HELP_COLUMN 22

    # An option's lines of the list, with that text.
    [*, sb:ptr, o:OptionInfo | text:str] -> [* | sb:ptr]
    word put-line
        let sb o:OptionInfo text:str in
            sb strbuf_len let from in
                sb "  " strbuf_append o put-names strbuf_len from - let wide in
                    text wide let a n column in
                        n 0 == if sb '\n' strbuf_append_char drop end
                        while n 0 > do
                            a n cut-line n! a! let l ln in
                                column HELP_COLUMN 2 - > if sb '\n' strbuf_append_char drop 0 column! end
                                HELP_COLUMN column - 0 max for sb ' ' strbuf_append_char drop end
                                sb l ln strbuf_append '\n' strbuf_append_char drop
                                0 column!
                            end
                        end
                    end
                end
            end
            sb
        end
    end
end

# The option an argument names: --NAME of --NAME=VALUE, -Wl of -Wl,OPT, -D of
# -DNAME, -v of -vv; an argument that is one as it stands is that one.
[* | arg:str] -> [* | name:str]
word option_name
    let arg:str in
        arg option_find if arg ret end
        arg let a n in
            n 2 > and-if a 1 + u8@ '-' == end if
                a n '=' index_of_byte let i in a i 0 < if n else i end end
            elif a n "-Wl," starts_with? if a 3
            else a n 2 min end
        end
    end
end

# Whether the argument next is the value of the option of that name.
[*, name:str | next:str] -> [* | bool]
word option_takes_next?
    let name:str next:str in
        name option_takes
        match
            [OPT_VALUE] => 1
            [OPT_PATH] => next.len 0 == or-if next.ptr u8@ '-' != end
            [OPT_FILE] => next.len 0 == or-if next.ptr u8@ '-' != and-if next ".sl" contains? not end end
            [OPT_NUMBER] => next number-text?
            [_] => 0
        end
    end
end

private
    [* | name:str] -> [* | bool]
    word level? let a n in n 3 == and-if a "-O" drop 2 memeq end end end

    # The last level of -O given ("": none).
    [* | given:List(str)] -> [* | name:str]
    word last-level
        let given:List(str) in
            "" given strlist_len for i in given i strlist_get let a n in a n level? if 2drop a n end end end
        end
    end

    # The names given, each as the option has it first.
    [* | given:List(str)] -> [* | own names:List(str)]
    word first-names
        strlist_new let given:List(str) names in
            given strlist_len for i in
                given i strlist_get 2dup option_find as OptionInfo let g:str o:OptionInfo in
                    names o if o.names@ cut-word 2drop else g end strlist_push names!
                end
            end
            names
        end
    end

    # Whether what a rule names was given: an option, a level of -O when it is
    # the last one, or the artifact's kind.
    [*, given:List(str), artifact:str | what:str] -> [* | bool]
    word rule-given?
        let given:List(str) artifact:str what:str in
            what artifact streq if 1 ret end
            what level? if given last-level what streq ret end
            given what strlist_contains?
        end
    end

    # The first of the rule's options that was given ("": none).
    [*, given:List(str), artifact:str | list:str] -> [* | what:str]
    word rule-hit
        let given:List(str) artifact:str a n in
            while n 0 > do
                a n cut-word n! a! let what:str in given artifact what rule-given? if what ret end end
            end
            ""
        end
    end

    [* | what:str] -> [* | bool]
    word artifact-kind? is? ["exe" | "shared" | "static" | "obj" | "module"] end

    # What is wrong with the option g by its rules (a new string), 0 0 when
    # nothing is.
    [*, names:List(str), artifact:str, g:str | o:OptionInfo] -> [*, own why:ptr | n:int]
    word broken-rule
        let names:List(str) artifact:str g:str o:OptionInfo in
            o.rules@ as OptionRule let r:OptionRule in
                while r 0 != do
                    names artifact r.options@ rule-hit let hit:str in
                        r.kind@ RULE_NEEDS == if hit.len 0 == else hit.len 0 != end if
                            r.kind@ RULE_EXCLUDES != if r.text@ str_copy ret end
                            128 strbuf_new g strbuf_append " cannot be used with " strbuf_append
                            hit artifact-kind? if "--artifact " strbuf_append end
                            hit strbuf_append ": " strbuf_append r.text@ strbuf_append strbuf_detach
                            ret
                        end
                    end
                    r.next@ as OptionRule r!
                end
            end
            0 as ptr 0
        end
    end
end

# What is wrong with these options given together, by what they exclude and
# need: a new string, "" when nothing is.  given: the options' names in their
# order (option_name); artifact: what is built (exe, shared, static, obj,
# module).
[*, given:List(str) | artifact:str] -> [* | own why:str]
word options_refused
    let given:List(str) artifact:str in
        given first-names let names in
            given strlist_len for i in
                given i strlist_get 2dup option_name option_find as OptionInfo let g:str o:OptionInfo in
                    # (a level of -O before the last one counts for nothing)
                    o 0 == or-if g level? and-if names last-level g streq not end end if continue end
                    names artifact g o broken-rule let why n in
                        why if names strlist_free why n ret end
                    end
                end
            end
            names strlist_free
            "" str_copy
        end
    end
end

private
    # Those from one place to another, each under its heading; or those of
    # every day only.
    [*, sb:ptr, from:int, to:int | everyday:bool] -> [* | sb:ptr]
    word put-options
        let sb i to everyday in
            "" let under:str in
                while i to < do
                    i nth let o:OptionInfo in
                        o.gone@ not everyday not o.everyday@ nip 0 > or and if
                            under o.title@ streq not if
                                o.title@ under!
                                sb '\n' strbuf_append_char under strbuf_append ":\n" strbuf_append drop
                            end
                            sb o everyday if o.everyday@ else o.short@ end put-line drop
                        end
                    end
                    1 i+!
                end
            end
            sb
        end
    end
end

# The options, each under its heading, added to the text; those of a
# metaprogram first.
[* | sb:ptr] -> [* | sb:ptr]
word options_help_all
    ready
    own_from @ all @ da_len 0 put-options
    0 own_from @ 0 put-options
end

# Those of every day (option_everyday), and all of a metaprogram's.
[* | sb:ptr] -> [* | sb:ptr]
word options_help
    ready
    own_from @ all @ da_len 0 put-options
    0 own_from @ 1 put-options
end

# The text about the option an argument names, added to sb; false when there
# is no such option.
[*, sb:ptr, name:str | program:str] -> [*, sb:ptr | bool]
word option_help
    let sb name:str program:str in
        name option_name option_find as OptionInfo let o:OptionInfo in
            o 0 == if sb 0 ret end
            # (nothing long said of it: the short lines)
            o.long@ dup 0 == if 2drop sb o o.short@ put-line 1 ret end
            let a n in
                while n 0 > do
                    a n "%c" index_of let k in
                        k 0 < if sb a n strbuf_append drop break end
                        sb a k strbuf_append program strbuf_append drop
                        a k + 2 + a! n k - 2 - n!
                    end
                end
            end
            sb '\n' strbuf_append_char 1
        end
    end
end

# What makes bash complete the program's options, added to the text: their
# names, and the values of those that have a few; anything else is a file.
[*, sb:ptr | program:str] -> [* | sb:ptr]
word options_completion
    let sb program:str in
        # (a name bash takes for a function: letters, digits and _)
        64 strbuf_new program let p pn in pn for i in p i + u8@ dup is? ['a'..'z' | 'A'..'Z' | '0'..'9'] not if drop '_' end strbuf_append_char end end
        strbuf_detach let f:str in
            sb "_" strbuf_append f strbuf_append "() {\n    local cur=\"${COMP_WORDS[COMP_CWORD]}\"\n    COMPREPLY=()\n    case \"${COMP_WORDS[COMP_CWORD-1]}\" in\n" strbuf_append sb!
            options_names let names in
                names strlist_len for i in
                    names i strlist_get 2dup option_find as OptionInfo let name:str o:OptionInfo in
                        o.values@ nip if
                            sb "        " strbuf_append name strbuf_append ") COMPREPLY=($(compgen -W \"" strbuf_append
                            o.values@ strbuf_append "\" -- \"$cur\")); return ;;\n" strbuf_append sb!
                        end
                    end
                end
                sb "    esac\n    case \"$cur\" in\n        -*) COMPREPLY=($(compgen -W \"" strbuf_append sb!
                names strlist_len for i in i if sb ' ' strbuf_append_char sb! end sb names i strlist_get strbuf_append sb! end
                names strlist_free
            end
            sb "\" -- \"$cur\")) ;;\n        *) COMPREPLY=($(compgen -f -- \"$cur\")) ;;\n    esac\n}\ncomplete -o filenames -F _" strbuf_append
            f strbuf_append ' ' strbuf_append_char program strbuf_append '\n' strbuf_append_char
            f str_free
        end
    end
end

# All the names there are, for a completion or to find the nearest one.
[*] -> [* | own names:List(str)]
word options_names
    ready
    strlist_new let names in
        all @ da_len for i in
            own_from @ i + all @ da_len % nth let o:OptionInfo in
                o.gone@ not if
                    o.names@ let a n in
                        while n 0 > do a n cut-word n! a! let name:str in names name strlist_push names! end end
                    end
                end
            end
        end
        names
    end
end

import compiler_options.sl
