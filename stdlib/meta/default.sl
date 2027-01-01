# meta/default.sl - the metaprogram that compiles what its arguments say
#
#   l2s --metaprogram default app.sl -O2 -o app
#
# does what `l2s app.sl -O2 -o app` does.  It is where a metaprogram of
# one's own starts: a program that imports it, says which options it has of
# its own, does what they ask for and calls default-main:
#
#   # tools/ours.sl: l2s --metaprogram tools/ours.sl app.sl --server
#   import stdlib.sl
#   import meta/options.sl
#   import meta/default.sl as default
#
#   word main
#       "Our project" options_heading
#       "--server" option_new
#           "the build for the servers" option_short
#           "--debug" "the servers get what is done" option_excludes
#       "--no-gs" option_remove     # nobody here may use it
#       default.default-args let args in
#           args "--server" default.default-take if
#               args "-O3" default.default-add "-DSERVER" default.default-add args!
#           end
#           args default.default-main
#       end
#   end
#
# --help then lists --server with the compiler's own options, --server --help
# tells about it, --server --debug is refused, and --no-gs is an unknown option.
#
# (imported, its main is the importing program's: write `as`.)

import stdlib.sl
import ../lang/short_circuit.sl
import ../lang/is.sl
import str.sl
# (by its path: the project it is run in may have a build.sl of its own)
import stdlib/build.sl
import meta/options.sl

private
    # How many of the arguments are the compiler's: those before a `--`.
    [* | args:List(str)] -> [* | n:int]
    word before-dashes let args:List(str) in args "--" strlist_index_of dup 0 < if drop args strlist_len end end end

    # The arguments from i on, n of them, taken out.
    [*, args:List(str), i:int | n:int] -> [*]
    word cut-args
        let args:List(str) i n in
            args as List(any) let cells in
                n 2 * for cells i 2 * da_remove 2drop end
            end
        end
    end

    # Where the option stands among the compiler's arguments (its last place, by
    # any of its names), -1: it was not given.
    [*, args:List(str) | name:str] -> [* | i:int]
    word place-of
        let args:List(str) name:str in
            name option_find -1 0
            let asked found i in
                while i args before-dashes < do
                    args i strlist_get let a n in
                        n 2 >= and-if a u8@ '-' == end if
                            a n option_name name streq or-if asked 0 != and-if a n option_name option_find asked == end end if i found! end
                            # (the next one may be this one's value)
                            i 1 + args strlist_len < and-if a n args i 1 + strlist_get option_takes_next? end if 1 i+! end
                        end
                    end
                    1 i+!
                end
                found
            end
        end
    end
end

# --help is among the compiler's arguments.
[* | args:List(str)] -> [* | bool]
word default-help?
    let args:List(str) in
        args before-dashes for i in args i strlist_get is? ["-h" | "--help" | "--help-all"] if 1 ret end end
        0
    end
end

private
    # What the options given exclude or need is said, exit 2.  (The compiler
    # says so too, but knows none of a metaprogram's own.)
    [* | args:List(str)] -> [*]
    word check-together
        strlist_new 0
        let args:List(str) given i in
            "exe" let artifact:str in
                while i args before-dashes < do
                    args i strlist_get let a n in
                        n 2 >= and-if a u8@ '-' == end if
                            given a n option_name strlist_push given!
                            i 1 + args strlist_len < and-if a n args i 1 + strlist_get option_takes_next? end if
                                1 i+!
                                a n "--artifact" streq if args i strlist_get artifact! end
                            elif a n "--artifact=" starts_with? if a 11 + n 11 - artifact! end
                        end
                    end
                    1 i+!
                end
                given artifact options_refused let why n in
                    n if "[error] " ewrite_buf why n eputs 2 exit end
                    why n str_free
                end
            end
            given strlist_free
        end
    end
end

# The program's arguments, a string list.  Options that do not go together, by
# what was said of them, are an error, exit 2 (not with --help).
[*] -> [* | args:List(str)]
word default-args
    strlist_new
    argc 1 - 0 max for i in i 1 + arg strlist_push end
    dup default-help? not if dup check-together end
end

# An option (or its value) put after the compiler's arguments, before a `--`:
# the arguments, which may lie elsewhere now.
[*, own args:List(str) | text:str] -> [* | own args:List(str)]
word default-add
    let args:List(str) text:str in
        args before-dashes 2 * let i in
            args as List(any) i text.len da_insert i text.ptr da_insert as List(str)
        end
    end
end

# Whether the option was given; it is taken out of the arguments, for the
# compiler does not know it.  (With --help it is not, and stays: the help is
# about it.)
[*, args:List(str) | name:str] -> [* | given:bool]
word default-take
    let args:List(str) name:str in
        args default-help? if 0 ret end
        0
        begin
            args name place-of let i in
                i 0 < if break end
                args i 1 cut-args drop 1
            end
        again
    end
end

# The value of an option that takes one (--NAME VALUE or --NAME=VALUE, the last
# one given), and whether it was given; both are taken out of the arguments
# (not with --help).  With no value after it: an error, exit 2, as the
# compiler's.
[*, args:List(str) | name:str] -> [*, value:str | given:bool]
word default-take-value
    let args:List(str) name:str in
        args default-help? if "" 0 ret end
        "" 0
        let value:str given in
            begin
                args name place-of let i in
                    i 0 < if break end
                    args i strlist_get let a n in
                        a n option_name nip let k in
                            k n < if
                                # (after the name, and a = after a long one)
                                a k + u8@ '=' == if k 1 + else k end let k2 in given not if a k2 + n k2 - value! end end
                                args i 1 cut-args
                            else
                                i 1 + args strlist_len < if
                                    given not if args i 1 + strlist_get value! end
                                    args i 2 cut-args
                                else
                                    "[error] argument " ewrite_buf a n ewrite_buf ": expected one argument" eputs 2 exit
                                end
                            end
                        end
                    end
                    1 given!
                end
            again
            value given
        end
    end
end

private
    # --help among the arguments: all the options, or the one it is given
    # with; -1 when there is none.
    [* | args:List(str)] -> [* | status:int]
    word help-asked
        let args:List(str) in
            0 -1 0
            let help about i in
                while i args before-dashes < do
                    args i strlist_get let a n in
                        a n is? ["-h" | "--help"] if
                            help about 0 < and if i about! end
                            1 help!
                        elif a n "--help-all" streq help not and if 2 help!
                        elif n 2 >= and-if a u8@ '-' == end if
                            about 0 < if i about! end
                            i 1 + args strlist_len < and-if a n args i 1 + strlist_get option_takes_next? end if 1 i+! end
                        end
                    end
                    1 i+!
                end
                help not if -1 ret end
                32768 strbuf_new let sb in
                    about 0 < if
                        "usage: l2s [options] [SOURCE.sl] [-- program arguments]" puts
                        sb help 2 == if options_help_all '\n' strbuf_append_char
                        else options_help "\nl2s --help-all lists the others, l2s --help OPTION tells all about one.\n" strbuf_append end
                        strbuf_str write_buf
                    else
                        sb args about strlist_get "l2s" option_help not if
                            drop "[error] --help: no option " ewrite_buf args about strlist_get ewrite_buf " (--help-all lists them)" eputs
                            sb strbuf_free 2 ret
                        end
                        strbuf_str write_buf
                    end
                    sb strbuf_free
                    0
                end
            end
        end
    end

    # --completion bash: what makes the shell complete these options; -1 when
    # it is not asked for (another shell's is the compiler's error).
    [* | args:List(str)] -> [* | status:int]
    word completion-asked
        let args:List(str) in
            args "--completion" place-of let i in
                i 0 < if -1 ret end
                args i strlist_get "--completion=bash" streq or-if
                    i 1 + args strlist_len < and-if args i 1 + strlist_get "bash" streq end
                end not if -1 ret end
            end
            8192 strbuf_new "l2s" options_completion let sb in sb strbuf_str write_buf sb strbuf_free end
            0
        end
    end

    # An option that was taken away among the arguments: said so (true).
    [* | args:List(str)] -> [* | bool]
    word gone-given?
        let args:List(str) in
            args before-dashes for i in
                args i strlist_get let a n in
                    n 2 >= and-if a u8@ '-' == end and-if a n option_name option_removed? end if
                        "[error] unknown option: " ewrite_buf a n ewrite_buf " (l2s --help-all lists them)" eputs 1 ret
                    end
                end
            end
            0
        end
    end
end

# Runs the compiler on the arguments (a string list, without the program's
# name) as they are, on the program's terminal: its exit status.  --help and
# --completion are answered here, with the metaprogram's own options.
[* | args:List(str)] -> [* | status:int]
word default-main
    let sl:List(str) in
        sl help-asked dup 0 >= if ret end drop
        sl completion-asked dup 0 >= if ret end drop
        sl gone-given? if 2 ret end
        compilation-new
        sl strlist_len for i in sl i strlist_get compilation-argument end
        let c in
            c compilation-exec
            c compilation-free
        end
    end
end

[*] -> [* | status:int]
word main default-args default-main end
