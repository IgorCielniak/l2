# meta/options.sl - the options of the compiler, from one table
#
# meta/options.txt says of each option what it is called, what comes after
# it and what it does.  The compiler reads its command line by it and
# prints --help from it, and so does a metaprogram, which may add options
# of its own or take some away:
#
#   import meta/options.sl
#
#   "=== My project
#   ~~~ --fast
#   : none
#   | the build for the servers
#   --fast
#   -O3, and everything else the servers want.
#   " options_add
#
#   option_find       what the table says of an option
#   option_takes      whether a value comes after it
#   option_name       the option an argument names (--NAME of --NAME=VALUE)
#   options_help      the text of --help
#   option_help       the text of --help OPTION
#
# (meta/default.sl has the words for a whole command line.)

import stdlib.sl
import short_circuit.sl
import strbuf.sl
import str.sl

embed _OPT_FILE "options.txt"

# What comes after an option: nothing; a value, always; the next argument
# when it is no option, when it is that and no .sl file, when it is a number.
const OPT_NONE 0
const OPT_VALUE 1
const OPT_PATH 2
const OPT_FILE 3
const OPT_NUMBER 4
const OPT_HIDDEN 5      # it is gone (options_remove)

# An option of the table.
struct OptionInfo
    field names str         # all of its names, a blank between them
    field kind int          # OPT_*
    field arg str           # what the help calls its value ("": it takes none)
    field lines str         # the lines of the short help, each after a `| `
    field long str          # the text of --help OPTION
    field title str         # the heading it is under
end

private

    # The table (0: not looked at yet).
    global text
    global text_n

    # The line at a, without its newline, and what is after it.
    [*, a:ptr | n:int] -> [*, line:ptr, len:int, a:ptr | n:int]
    word cut-line
        let a n in
            a n '\n' index_of_byte let i in
                i 0 < if a n a n + 0
                else a i a i + 1 + n i - 1 - end
            end
        end
    end

    # A line that starts an option or a heading.
    [*, a:ptr | n:int] -> [* | bool]
    word mark?
        let a n in n 4 >= and-if a "~~~ " drop 4 memeq a "=== " drop 4 memeq or end end
    end

    # Up to the next such line.
    [*, a:ptr | n:int] -> [* | len:int]
    word up-to-mark
        let a n in
            0
            while dup n < and-if a over + n 2 pick - mark? not end do
                dup a + n 2 pick - '\n' index_of_byte
                dup 0 < if 2drop n else + 1 + end
            end
        end
    end

    # From its first heading or option on: the file's comment shows how one is
    # written.
    [*] -> [*, addr:ptr | n:int]
    word table
        text @ 0 == if
            _OPT_FILE let a n in a n up-to-mark let k in a k + text! n k - text_n! end end
        end
        text @ text_n @
    end

    [*, a:ptr | n:int] -> [* | kind:int]
    word kind-of
        match
            ["value"] => OPT_VALUE
            ["path"] => OPT_PATH
            ["file"] => OPT_FILE
            ["number"] => OPT_NUMBER
            ["hidden"] => OPT_HIDDEN
            [_] => OPT_NONE
        end
    end

    # The option at the start of the text read into o (its title stays when no
    # heading comes before it): what is after it, 0 0 when there is none.
    [*, a:ptr, n:int | o:OptionInfo] -> [*, a:ptr | n:int]
    word next-option
        let a n o:OptionInfo in
            begin
                n 0 <= if 0 as ptr 0 ret end
                a n mark? if
                    a n cut-line n! a! let l ln in
                        l 4 + ln 4 - l u8@ '=' == if o.title! else o.names! break end
                    end
                else a n cut-line n! a! 2drop end
            again
            OPT_NONE o.kind! "" o.arg! a 0 o.lines!
            n 2 >= and-if a ": " drop 2 memeq end if
                a n cut-line n! a! let l ln in
                    l 2 + ln 2 - let k kn in
                        k kn ' ' index_of_byte let i in
                            i 0 < if k kn kind-of o.kind!
                            else k i kind-of o.kind! k i + 1 + kn i - 1 - o.arg! end
                        end
                    end
                end
            end
            a let from in
                while n 2 >= and-if a "| " drop 2 memeq end do a n cut-line n! a! 2drop end
                from a from - o.lines!
            end
            a n up-to-mark let k in a k o.long! a k + n k - end
        end
    end

    # One of the names is that one.
    [*, names:str | name:str] -> [* | bool]
    word named?
        let names:str name:str in
            names let a n in
                while n 0 > do
                    a n ' ' index_of_byte dup 0 < if drop n end let k in
                        a k name streq if 1 ret end
                        a k + 1 + a! n k - 1 - n!
                    end
                end
            end
            0
        end
    end

end

# Options added to the table, written as in meta/options.txt.  One that is
# there already is now what is said here.
[*, addr:ptr | n:int] -> [*]
word options_add
    table let a n t tn in
        n tn + 2 + strbuf_new a n strbuf_append '\n' strbuf_append_char t tn strbuf_append
        strbuf_detach text_n! text!
    end
end

# The option is none any more, by any of its names.
[* | name:str] -> [*]
word options_remove
    let name:str in
        64 strbuf_new "~~~ " strbuf_append name strbuf_append "\n: hidden\n" strbuf_append
        strbuf_detach let a n in a n options_add a n str_free end
    end
end

private
    # The entry of that name read into o (not its title); false when none is.
    [*, name:str | o:OptionInfo] -> [* | bool]
    word look-up
        let name:str o:OptionInfo in
            name.len 0 == if 0 ret end
            "" o.title!
            table let a n in
                begin
                    # (every line that starts an option has a ~, and hardly another)
                    a n '~' index_of_byte let i in
                        i 0 < if 0 ret end
                        a i + a! n i - n!
                    end
                    n 4 > and-if a "~~~ " drop 4 memeq end if
                        a 4 + n 4 - 2dup '\n' index_of_byte dup 0 < if drop else nip end
                        name named? if a n o next-option 2drop 1 ret end
                        a 4 + a! n 4 - n!
                    else a 1 + a! n 1 - n! end
                again
            end
        end
    end
end

# What the table says of the option of that name, read into o (not its title);
# false when there is none.
[*, name:str | o:OptionInfo] -> [* | bool]
word option_find
    let name:str o:OptionInfo in name o look-up and-if o.kind@ OPT_HIDDEN != end end
end

private
    # The option looked up last.
    global one_at
    [*] -> [* | o:OptionInfo]
    word one
        one_at @ 0 == if OptionInfo.size alloc one_at! end
        one_at @ as OptionInfo
    end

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

    # An option's lines of the short help.
    [*, sb:ptr | o:OptionInfo] -> [* | sb:ptr]
    word put-short
        let sb o:OptionInfo in
            sb strbuf_len let from in
                sb "  " strbuf_append o put-names strbuf_len from - let wide in
                    o.lines@ wide let a n column in
                        while n 0 > do
                            a n cut-line n! a! let l ln in
                                column HELP_COLUMN 2 - > if sb '\n' strbuf_append_char drop 0 column! end
                                HELP_COLUMN column - 0 max for sb ' ' strbuf_append_char drop end
                                sb l 2 + ln 2 - strbuf_append '\n' strbuf_append_char drop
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

# Whether, and which, value comes after the option of that name (OPT_*).
[* | name:str] -> [* | kind:int]
word option_takes one option_find if one OptionInfo.kind@ else OPT_NONE end end

# Whether the option of that name was taken away (options_remove).
[* | name:str] -> [* | bool]
word option_removed? one look-up and-if one OptionInfo.kind@ OPT_HIDDEN == end end

# The option an argument names: --NAME of --NAME=VALUE, -Wl of -Wl,OPT, -D of
# -DNAME, -v of -vv; an argument that is one as it stands is that one.
[* | arg:str] -> [* | name:str]
word option_name
    let arg:str in
        arg one option_find if arg ret end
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

# The options, each under its heading, added to the text.
[* | sb:ptr] -> [* | sb:ptr]
word options_help
    OptionInfo.size alloc OptionInfo.size alloc table 0 0
    let sb o:OptionInfo first:OptionInfo a n under under_n in
        "" o.title!
        begin
            a n o next-option n! a!
            a 0 == if break end
            # (not one that is said anew before, or is gone)
            o.kind@ OPT_HIDDEN != and-if
                o.names@ let l ln in
                    l ln ' ' index_of_byte dup 0 < if drop ln end l swap first option_find
                end
                and-if first.names@ drop o.names@ drop == end
            end if
                under under_n o.title@ streq not if
                    o.title@ under_n! under!
                    sb '\n' strbuf_append_char under under_n strbuf_append ":\n" strbuf_append drop
                end
                sb o put-short drop
            end
        again
        o OptionInfo.size free first OptionInfo.size free
        sb
    end
end

# The text about the option an argument names, added to sb (%c in it: the
# program's name); false when there is no such option.
[*, sb:ptr, name:str | program:str] -> [*, sb:ptr | bool]
word option_help
    let sb name:str program:str in
        name option_name one option_find not if sb 0 ret end
        one OptionInfo.long@ let a n in
            0
            let i in
                while i n < do
                    a i + n i - "%c" index_of let k in
                        k 0 < if sb a i + n i - strbuf_append drop break end
                        sb a i + k strbuf_append program strbuf_append drop
                        i k + 2 + i!
                    end
                end
            end
        end
        sb 1
    end
end

# All the names there are, for a completion or to find the nearest one.
[*] -> [* | names:List(str)]
word options_names
    strlist_new OptionInfo.size alloc table
    let names o:OptionInfo a n in
        begin
            a n o next-option n! a!
            a 0 == if break end
            o.kind@ OPT_HIDDEN != if
                o.names@ let l ln in
                    while ln 0 > do
                        l ln ' ' index_of_byte dup 0 < if drop ln end let k in
                            names l k strlist_push names!
                            l k + 1 + l! ln k - 1 - ln!
                        end
                    end
                end
            end
        again
        o OptionInfo.size free
        names
    end
end
