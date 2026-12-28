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
#   embed OURS "ours.txt"           # written as stdlib/meta/options.txt is
#
#   word main
#       OURS options_add
#       "--no-gs" options_remove    # nobody here may use it
#       default.default-args let args in
#           args "--server" default.default-take if
#               args "-O3" default.default-add "-DSERVER" default.default-add args!
#           end
#           args default.default-main
#       end
#   end
#
# --help then lists --server with the compiler's own options, --server --help
# tells about it, and --no-gs is an unknown option.
#
# (imported, its main is the importing program's: write `as`.)

import stdlib.sl
import short_circuit.sl
import is.sl
import str.sl
# (by its path: the project it is run in may have a build.sl of its own)
import stdlib/build.sl
import meta/options.sl

# The program's arguments, a string list.
[*] -> [* | args:List(str)]
word default-args
    strlist_new
    argc 1 - 0 max for i in i 1 + arg strlist_push end
end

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
        OptionInfo.size alloc OptionInfo.size alloc
        let args:List(str) name:str asked:OptionInfo o:OptionInfo in
            name asked option_find not if "" asked.names! end
            -1 0
            let found i in
                while i args before-dashes < do
                    args i strlist_get let a n in
                        n 2 >= and-if a u8@ '-' == end if
                            a n option_name name streq or-if
                                a n option_name o option_find and-if o.names@ drop asked.names@ drop == end
                            end if i found! end
                            # (the next one may be this one's value)
                            i 1 + args strlist_len < and-if a n args i 1 + strlist_get option_takes_next? end if 1 i+! end
                        end
                    end
                    1 i+!
                end
                asked OptionInfo.size free o OptionInfo.size free
                found
            end
        end
    end
end

# --help is among the compiler's arguments.
[* | args:List(str)] -> [* | bool]
word default-help?
    let args:List(str) in
        args before-dashes for i in args i strlist_get is? ["-h" | "--help"] if 1 ret end end
        0
    end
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
                        sb options_help '\n' strbuf_append_char strbuf_str write_buf
                    else
                        sb args about strlist_get "l2s" option_help not if
                            drop "[error] --help: no option " ewrite_buf args about strlist_get ewrite_buf " (--help lists them)" eputs
                            2 ret
                        end
                        strbuf_str write_buf
                    end
                    sb strbuf_free
                    0
                end
            end
        end
    end

    # An option that was taken away among the arguments: said so (true).
    [* | args:List(str)] -> [* | bool]
    word gone-given?
        let args:List(str) in
            args before-dashes for i in
                args i strlist_get let a n in
                    n 2 >= and-if a u8@ '-' == end and-if a n option_name option_removed? end if
                        "[error] unknown option: " ewrite_buf a n ewrite_buf " (l2s --help lists them)" eputs 1 ret
                    end
                end
            end
            0
        end
    end
end

# Runs the compiler on the arguments (a string list, without the program's
# name) as they are, on the program's terminal: its exit status.  --help is
# answered from the table of the options, those added to it too.
[* | args:List(str)] -> [* | status:int]
word default-main
    let sl:List(str) in
        sl help-asked dup 0 >= if ret end drop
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
