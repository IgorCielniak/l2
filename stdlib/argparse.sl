# argparse - command line options and arguments
#
# Declare the options, parse argv, then ask for the values by name:
#
#   "copy" "Copies a file." ap_new
#   "verbose" 'v' "print each step" ap_flag
#   "mode" 'm' "file mode (default 644)" ap_option
#   "level" 0 "compression level" ap_option      # 0: no short form
#   "source" "the file to copy" ap_positional
#   "target" "where to copy it" ap_positional
#   dup ap_parse AP_OK != if ap_free 1 exit end
#   dup "verbose" ap_flag? if ... end
#   dup "mode" "644" ap_get_or ...                # the value, or a default
#   dup "source" ap_get drop ...                  # addr len found
#   ap_free
#
# The command line may give:
#   --name / -n                 a flag (counted: -vvv is 3, see ap_count)
#   --name VALUE, --name=VALUE,
#   -n VALUE, -nVALUE           an option's value (the last one given wins)
#   -abc                        several short flags at once (the last may
#                               be an option, taking the rest or the next
#                               argument as its value)
#   --                          everything after it is positional
#   --/name, -/n, -/n VALUE     commented out: ignored, with the value the
#                               option would take (io.sl's arg_commented?)
#   anything else               a positional argument ("-" and "-5" too,
#                               unless -5 is a declared short option)
# The declared positionals take the first positional arguments in order and
# are required; further positional arguments are allowed (ap_pos_len,
# ap_pos).
#
# -h and --help are declared by ap_new: ap_parse then prints the help (to
# stdout) and returns AP_HELP.  On a mistake (an unknown option, a missing
# value or positional) it prints the usage line and the error to stderr and
# returns AP_ERROR; ap_error gives the message.  The names, help texts and
# values point to the strings given and to argv; nothing is copied.
#
# Parser layout (80 bytes):
#   [ap +  0]  program name addr      [ap +  8]  its len
#   [ap + 16]  description addr       [ap + 24]  its len
#   [ap + 32]  declarations           [ap + 40]  their count
#   [ap + 48]  room for declarations
#   [ap + 56]  positional arguments (addr len pairs)
#   [ap + 64]  their count
#   [ap + 72]  error message (a strbuf)
# Declaration layout (80 bytes):
#   [d +  0]  name addr   [d +  8]  name len   [d + 16]  short letter or 0
#   [d + 24]  kind: 0 flag, 1 option, 2 positional
#   [d + 32]  help addr   [d + 40]  help len
#   [d + 48]  value addr  [d + 56]  value len  [d + 64]  times given
#   [d + 72]  every value given, a string list (0 until the first)

import stdlib.sl
import strbuf.sl
import str.sl
import dyn_arr.sl

const AP_OK 0
const AP_HELP 1
const AP_ERROR 2

const __AP_DECL 80

# ---------------------------------------------------------------------------
#  Declarations
# ---------------------------------------------------------------------------

#__ap_decl [*, ap:ptr | i:int] -> [* | d:ptr]
# Declaration i.
word __ap_decl __AP_DECL * swap 32 + @ + end

#__ap_add [*, ap:ptr, name_addr:ptr, name_len:int, short:int, kind:int, help_addr:ptr | help_len:int] -> [* | ap:ptr]
# Adds a declaration, growing the table when it is full.
word __ap_add
    let ap na nl short kind ha hl in
        ap 40 + @ ap 48 + @ == if
            ap 48 + @ 2 *
            ap 32 + @ over __AP_DECL * hrealloc ap 32 + swap !
            ap 48 + swap !
        end
        ap dup 40 + @ __ap_decl
        dup na !
        dup 8 + nl !
        dup 16 + short !
        dup 24 + kind !
        dup 32 + ha !
        dup 40 + hl !
        dup 48 + 0 !
        dup 56 + 0 !
        dup 64 + 0 !
        72 + 0 !
        ap 40 + dup @ 1 + !
        ap
    end
end

#ap_new [*, prog_addr:ptr, prog_len:int, desc_addr:ptr | desc_len:int] -> [* | own ap:ptr]
# A parser for the program named prog (for the usage line), with a
# description for the help ("" for none).  -h / --help are declared.
word ap_new
    let pa pl da dl in
        80 halloc
        dup pa !
        dup 8 + pl !
        dup 16 + da !
        dup 24 + dl !
        dup 32 + 8 __AP_DECL * halloc !
        dup 40 + 0 !
        dup 48 + 8 !
        dup 56 + 0 !
        dup 64 + 0 !
        dup 72 + 64 strbuf_new !
        "help" 104 0 "show this help and exit" __ap_add
    end
end
must-use

#ap_free [* | ap:ptr] -> [*]
# Frees the parser, its declarations, positional list and error message;
# the strings it points to (names, help texts, argv) are not freed.
word ap_free
    dup 40 + @ upto
        over swap __ap_decl 72 + @ dup if strlist_free else drop end
    end
    dup 32 + @ hfree
    dup 56 + @ dup if hfree else drop end
    dup 72 + @ strbuf_free
    hfree
end

#ap_flag [*, ap:ptr, name_addr:ptr, name_len:int, short:int, help_addr:ptr | help_len:int] -> [* | ap:ptr]
# Declares the flag --name (and -short, unless short is 0).
word ap_flag
    >r >r 0 r> r> __ap_add
end

#ap_option [*, ap:ptr, name_addr:ptr, name_len:int, short:int, help_addr:ptr | help_len:int] -> [* | ap:ptr]
# Declares the option --name VALUE (and -short VALUE, unless short is 0).
word ap_option
    >r >r 1 r> r> __ap_add
end

#ap_positional [*, ap:ptr, name_addr:ptr, name_len:int, help_addr:ptr | help_len:int] -> [* | ap:ptr]
# Declares a required positional argument.
word ap_positional
    >r >r 0 2 r> r> __ap_add
end

#__ap_find [*, ap:ptr, name_addr:ptr | name_len:int] -> [* | d:ptr]
# The declaration with this name, or 0.
word __ap_find
    0 with ap na nl found in
        ap @ 40 + @ for
            ap @ ap @ 40 + @ r@ - __ap_decl
            dup @ over 8 + @ na @ nl @ streq if found swap ! break end
            drop
        end
        found @
    end
end

#__ap_find_short [*, ap:ptr | letter:int] -> [* | d:ptr]
# The flag or option with this short letter, or 0.
word __ap_find_short
    0 with ap c found in
        c @ 0 != if
            ap @ 40 + @ for
                ap @ ap @ 40 + @ r@ - __ap_decl
                dup 16 + @ c @ == over 24 + @ 2 != and if found swap ! break end
                drop
            end
        end
        found @
    end
end

# ---------------------------------------------------------------------------
#  Help
# ---------------------------------------------------------------------------

#__ap_upper [*, sb:ptr, addr:ptr | len:int] -> [* | sb:ptr]
# Appends the name in upper case, '-' as '_'.
word __ap_upper
    let a n in
        n for
            a n r@ - + u8@
            dup 97 >= over 122 <= and if 32 - end
            dup 45 == if drop 95 end
            strbuf_append_char
        end
    end
end

#__ap_left [*, sb:ptr | d:ptr] -> [* | sb:ptr]
# Appends the left column of a declaration's help line:
# "-s, --name VALUE", "    --name" or "name".
word __ap_left
    let d in
        d 24 + @ 2 == if
            d @ d 8 + @ strbuf_append
        else
            d 16 + @ if
                45 strbuf_append_char d 16 + @ strbuf_append_char ", " strbuf_append
            else
                "    " strbuf_append
            end
            "--" strbuf_append d @ d 8 + @ strbuf_append
            d 24 + @ 1 == if
                32 strbuf_append_char d @ d 8 + @ __ap_upper
            end
        end
    end
end

#__ap_usage [*, sb:ptr | ap:ptr] -> [* | sb:ptr]
# Appends "usage: prog [options] pos1 pos2\n".
word __ap_usage
    let ap in
        "usage: " strbuf_append ap @ ap 8 + @ strbuf_append
        " [options]" strbuf_append
        ap 40 + @ for
            ap ap 40 + @ r@ - __ap_decl
            dup 24 + @ 2 == if
                swap 32 strbuf_append_char swap
                dup @ swap 8 + @ strbuf_append
            else
                drop
            end
        end
        10 strbuf_append_char
    end
end

#__ap_section [*, sb:ptr, ap:ptr, kind:int, width:int, title_addr:ptr | title_len:int] -> [* | sb:ptr]
# Appends the help lines of the declarations of one kind (positionals for
# kind 2, else flags and options) under a title, if there are any.
word __ap_section
    0 with sb ap kind width ta tl any in
        ap @ 40 + @ for
            ap @ ap @ 40 + @ r@ - __ap_decl
            let d in
                d 24 + @ 2 == kind @ 2 == == if
                    any @ not if
                        sb @ 10 strbuf_append_char ta @ tl @ strbuf_append drop
                        any 1 !
                    end
                    sb @ "  " strbuf_append
                    dup strbuf_len swap d __ap_left
                    dup strbuf_len rot -
                    width @ swap - 2 + 32 swap
                    let b count in count for b strbuf_append_char end end
                    d 32 + @ d 40 + @ strbuf_append
                    10 strbuf_append_char drop
                end
            end
        end
        sb @
    end
end

#__ap_help_text [*, sb:ptr | ap:ptr] -> [* | sb:ptr]
# Appends the whole help text.
word __ap_help_text
    0 with ap width in
        # the widest left column
        ap @ 40 + @ for
            32 strbuf_new ap @ ap @ 40 + @ r@ - __ap_decl __ap_left
            dup strbuf_len width @ max width swap !
            strbuf_free
        end
        ap @ __ap_usage
        ap @ 24 + @ if
            10 strbuf_append_char ap @ 16 + @ ap @ 24 + @ strbuf_append 10 strbuf_append_char
        end
        ap @ 2 width @ "positional arguments:\n" __ap_section
        ap @ 0 width @ "options:\n" __ap_section
    end
end

#ap_print_help [*, ap:ptr | fd:Fd] -> [*]
# Writes the help text to fd.
word ap_print_help
    swap 256 strbuf_new swap __ap_help_text
    let fd sb in
        fd sb strbuf_str write_all ignore
        sb strbuf_free
    end
end

#ap_error [* | ap:ptr] -> [*, addr:ptr | len:int]
# The message of the last parse error, "" when there was none.
word ap_error 72 + @ strbuf_str end

# ---------------------------------------------------------------------------
#  Parsing
# ---------------------------------------------------------------------------

#__ap_fail [*, ap:ptr, msg_addr:ptr, msg_len:int, arg_addr:ptr | arg_len:int] -> [* | status:int]
# Records the error "msg arg", prints the usage line and the error to
# stderr, and gives AP_ERROR.
word __ap_fail
    let ap ma ml aa al in
        ap 72 + @ strbuf_reset ma ml strbuf_append aa al strbuf_append drop
        256 strbuf_new ap __ap_usage
        ap @ ap 8 + @ strbuf_append ": error: " strbuf_append
        ap ap_error strbuf_append 10 strbuf_append_char
        dup strbuf_str 2 -rot write_all ignore
        strbuf_free
        AP_ERROR
    end
end

#__ap_unknown [*, ap:ptr, name:ptr | name_len:int] -> [* | status:int]
# An option (--NAME) that is none: the error, with the one it is near to.
word __ap_unknown
    128 strbuf_new
    let ap a n sb in
        ap 40 + @ for i in
            ap i __ap_decl let d in
                d 24 + @ 2 != if sb "--" strbuf_append d @ d 8 + @ strbuf_append 32 strbuf_append_char drop end
            end
        end
        a n sb strbuf_str did_you_mean let b m in
            a n b m str_cat let t tn in ap "unknown option " t tn __ap_fail t tn str_free end
            b m str_free
        end
        sb strbuf_free
    end
end

#__ap_set [*, d:ptr, addr:ptr | len:int] -> [*]
# Gives the declaration a value (and counts it).
word __ap_set
    let d a n in
        d 48 + a !
        d 56 + n !
        d 64 + dup @ 1 + !
        d 72 + @ 0 == if d 72 + strlist_new ! end
        d 72 + dup @ a n strlist_push !
    end
end

#__ap_cstr [*, argv:ptr | i:int] -> [*, addr:ptr | len:int]
# Argument i as a string.
word __ap_cstr
    8 * + @ dup strlen
end

#__ap_commented_value? [*, ap:ptr, addr:ptr, len:int | more:flag] -> [* | flag:flag]
# The commented-out argument would take the next one as its value (more:
# there is a next one): "--/name" of an option without "=VALUE", or
# "-/abc" ending in an option's letter.
word __ap_commented_value?
    let ap a n more in
        more not if 0 ret end
        a 1 + u8@ '/' == if
            2 with j in
                while j @ n < do
                    ap a j @ + u8@ __ap_find_short
                    dup 0 == if drop 0 ret end
                    24 + @ 1 == if j @ 1 + n == ret end
                    j j @ 1 + !
                end
            end
            0 ret
        end
        a 3 + n 3 - '=' index_of_byte 0 >= if 0 ret end
        ap a 3 + n 3 - __ap_find
        dup if 24 + @ 1 == else drop 0 end
    end
end

#ap_parse_args [*, ap:ptr, argv:ptr | argc:int] -> [* | status:int]
# Parses argc arguments from the array argv of C strings (without the
# program name): AP_OK, AP_HELP (the help was printed) or AP_ERROR.
word ap_parse_args
    0 0 with ap argv argc i only_pos in
        # forget an earlier parse
        ap @ 72 + @ strbuf_reset drop
        ap @ 40 + @ for
            ap @ ap @ 40 + @ r@ - __ap_decl
            dup 48 + 0 ! dup 56 + 0 ! dup 64 + 0 !
            72 + dup @ dup if strlist_free else drop end 0 !
        end
        ap @ 56 + @ dup if hfree else drop end
        ap @ 56 + argc @ 16 * 16 max halloc !
        ap @ 64 + 0 !

        while i @ argc @ < do
            argv @ i @ __ap_cstr
            let a n in
                only_pos @ not if a n arg_commented? else 0 end if
                    # commented out, and the value it would take
                    ap @ a n i @ 1 + argc @ < __ap_commented_value? if i i @ 1 + ! end
                    i i @ 1 + !
                    continue
                end
                only_pos @ n 2 < or a u8@ 45 != or if
                    # a positional argument
                    ap @ 56 + @ ap @ 64 + @ 16 * +
                    dup a ! 8 + n !
                    ap @ 64 + dup @ 1 + !
                elif a n "--" streq if
                    only_pos 1 !
                elif a 1 + u8@ 45 == if
                    # --name or --name=value
                    a 2 + n 2 - 61 index_of_byte
                    dup 0 < if drop n 2 - end
                    let nl in
                        ap @ a 2 + nl __ap_find
                        dup if dup 24 + @ 2 == if drop 0 end end
                        dup 0 == if
                            drop ap @ a nl 2 + __ap_unknown ret
                        end
                        let d in
                            d 24 + @ 0 == if
                                nl 2 + n < if
                                    ap @ "option takes no value: " a nl 2 + __ap_fail ret
                                end
                                d 0 0 __ap_set
                            elif nl 2 + n < if
                                d a nl + 3 + n nl - 3 - __ap_set
                            else
                                i @ 1 + argc @ >= if
                                    ap @ "option needs a value: " a n __ap_fail ret
                                end
                                i i @ 1 + !
                                d argv @ i @ __ap_cstr __ap_set
                            end
                        end
                    end
                else
                    # -abc: short flags, the last one maybe an option
                    ap @ a 1 + u8@ __ap_find_short 0 ==
                    a 1 + u8@ 48 >= and a 1 + u8@ 57 <= and if
                        # -5 and the like, when no such option exists
                        ap @ 56 + @ ap @ 64 + @ 16 * +
                        dup a ! 8 + n !
                        ap @ 64 + dup @ 1 + !
                    else
                        1 with j in
                            while j @ n < do
                                ap @ a j @ + u8@ __ap_find_short
                                dup 0 == if
                                    drop ap @ "unknown option -" a j @ + 1 __ap_fail ret
                                end
                                let d in
                                    d 24 + @ 0 == if
                                        d 0 0 __ap_set
                                        j j @ 1 + !
                                    else
                                        j @ 1 + n < if
                                            d a j @ + 1 + n j @ - 1 - __ap_set
                                        else
                                            i @ 1 + argc @ >= if
                                                ap @ "option needs a value: -" a j @ + 1 __ap_fail ret
                                            end
                                            i i @ 1 + !
                                            d argv @ i @ __ap_cstr __ap_set
                                        end
                                        j n !
                                    end
                                end
                            end
                        end
                    end
                end
            end
            i i @ 1 + !
        end

        ap @ "help" ap_flag? if
            ap @ 1 ap_print_help AP_HELP ret
        end
        # the declared positionals take the first positional arguments
        0 with p in
            ap @ 40 + @ for
                ap @ ap @ 40 + @ r@ - __ap_decl
                dup 24 + @ 2 == if
                    p @ ap @ 64 + @ >= if
                        >r ap @ "missing argument " r> dup @ swap 8 + @ __ap_fail
                        ret
                    end
                    ap @ 56 + @ p @ 16 * + dup @ swap 8 + @ __ap_set
                    p p @ 1 + !
                else
                    drop
                end
            end
        end
        AP_OK
    end
end

#ap_parse [* | ap:ptr] -> [* | status:int]
# Parses the program's own arguments (argv after the program name).
word ap_parse
    argv 8 + argc 1 - ap_parse_args
end

# ---------------------------------------------------------------------------
#  Results
# ---------------------------------------------------------------------------

#ap_count [*, ap:ptr, name_addr:ptr | name_len:int] -> [* | n:int]
# How many times the flag or option was given (0 for an unknown name).
word ap_count
    __ap_find dup if 64 + @ end
end

#ap_flag? [*, ap:ptr, name_addr:ptr | name_len:int] -> [* | flag:flag]
# 1 when the flag (or option) was given.
word ap_flag?
    ap_count 0 >
end

#ap_get [*, ap:ptr, name_addr:ptr | name_len:int] -> [*, addr:ptr, len:int | found:flag]
# The value of an option or positional; found is 0 (and addr len 0 0)
# when it was not given.
word ap_get
    __ap_find
    dup 0 == if drop 0 0 0 ret end
    dup 64 + @ 0 == if drop 0 0 0 ret end
    dup 48 + @ swap 56 + @ 1
end

#ap_get_all [*, ap:ptr, name_addr:ptr | name_len:int] -> [* | own sl:ptr]
# Every value given to an option (or positional), in order, as a new
# string list (free it with strlist_free; the strings are argv's or the
# ones given to the parser).
word ap_get_all
    __ap_find
    strlist_new swap
    dup 0 == if drop ret end
    72 + @ dup 0 == if drop ret end
    let sl in sl strlist_len upto sl swap strlist_get strlist_push end end
end

#ap_get_or [*, ap:ptr, name_addr:ptr, name_len:int, default_addr:ptr | default_len:int] -> [*, addr:ptr | len:int]
# The value of an option or positional, or the default when not given.
word ap_get_or
    let da dl in
        ap_get if else 2drop da dl end
    end
end

#ap_get_int [*, ap:ptr, name_addr:ptr, name_len:int | default:int] -> [*, value:int | ok:flag]
# The value of an option as a decimal integer, or the default (ok 1) when
# not given; ok is 0 (and value 0) when the value is not a number.
word ap_get_int
    let fallback in
        ap_get if parse_int else 2drop fallback 1 end
    end
end

#ap_pos_len [* | ap:ptr] -> [* | n:int]
# The number of positional arguments, declared or not.
word ap_pos_len 64 + @ end

#ap_pos [*, ap:ptr | i:int] -> [*, addr:ptr | len:int]
# Positional argument i (from 0); "" past the last one.
word ap_pos
    over ap_pos_len over <= over 0 < or if 2drop 0 0 ret end
    16 * swap 56 + @ + dup @ swap 8 + @
end
