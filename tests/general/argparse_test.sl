import stdlib.sl
import argparse.sl

# Command line parsing on argument arrays built here: flags (counted,
# clustered), options in every spelling, positionals (declared, extra,
# after --, negative numbers), the generated help, and each error (also
# printed to stderr with the usage line).

#mkargv [*, strs ... | n] -> [*, argv | n]
# An argv array of the n strings on the stack (the first one deepest).
word mkargv
    dup 8 * alloc swap
    with argv n in
        n @ for
            drop argv @ r@ 1 - 8 * + swap !
        end
        argv @ n @
    end
end

#parse [*, ap, strs ... | n] -> [* | ap]
# Parses the n strings and prints the status (and the error, if any).
word parse
    mkargv
    with argv n in
        dup argv @ n @ ap_parse_args
        dup "status " write_buf puti
        AP_ERROR == if ": " write_buf dup ap_error write_buf end
        cr
        argv @ n @ 8 * free
    end
end

#show [*, ap, name_addr | name_len] -> [* | ap]
# Prints the count and value of an option.
word show
    with na nl in
        na @ nl @ write_buf
        " count=" write_buf dup na @ nl @ ap_count puti
        " value=" write_buf dup na @ nl @ ap_get
        puti 91 putc write_buf 93 putc cr
    end
end

#show_pos [* | ap] -> [* | ap]
# Prints every positional argument.
word show_pos
    "positionals:" write_buf
    dup ap_pos_len for
        32 putc dup over ap_pos_len r@ - ap_pos write_buf
    end
    cr
end

word main
    "copy" "Copies a file somewhere." ap_new
    "verbose" 118 "print each step" ap_flag
    "force" 0 "overwrite the target" ap_flag
    "mode" 109 "file mode" ap_option
    "level" 108 "compression level" ap_option
    "dry-run" 0 "show what would happen" ap_option
    "source" "the file to copy" ap_positional
    "target" "where to put it" ap_positional
    dup 1 ap_print_help

    "-v" "--mode" "755" "src" "dst" "extra" 6 parse
    "verbose" show "mode" show "force" show "source" show "target" show
    show_pos
    dup 2 ap_pos write_buf cr
    dup 3 ap_pos puti puti cr
    dup -1 ap_pos puti puti cr

    "-vvv" "-m644" "--level=9" "--dry-run=" "a" "b" 6 parse
    "verbose" show "mode" show "dry-run" show
    dup "level" 1 ap_get_int puti puti cr
    dup "force" ap_flag? puti cr
    dup "mode" "600" ap_get_or write_buf cr
    dup "force" "no" ap_get_or write_buf cr

    "--force" "--" "-v" "--mode" "x" 5 parse
    "force" show "verbose" show "mode" show show_pos

    "-vm" "600" "a" "b" 4 parse
    "verbose" show "mode" show

    "-5" "-" "--level" "-3" 4 parse
    show_pos "level" show
    dup "level" 0 ap_get_int puti puti cr

    "--level" "abc" "a" "b" 4 parse
    dup "level" 7 ap_get_int puti puti cr
    dup "nope" ap_flag? puti cr
    dup "nope" ap_get puti puti puti cr
    dup "nope" 5 ap_get_int puti puti cr

    # commented out (with the value an option would take), not after --
    "--/help" "-/v" "--/mode" "x" "-/vm" "y" "--/level=3" "--/bogus" "-/q" "a" "b" 11 parse
    "verbose" show "mode" show "level" show show_pos
    "-/m600" "a" "b" "--" "--/mode" 5 parse
    "mode" show show_pos
    "a" "b" "--/mode" 3 parse
    "mode" show show_pos
    "--/level=3" "a" "-/vl9" "b" 4 parse
    "level" show "verbose" show show_pos

    # mistakes
    "--bogus" "a" "b" 3 parse
    "-x" 1 parse
    "-vx" 1 parse
    "a" "b" "--mode" 3 parse
    "a" "b" "-m" 3 parse
    "--verbose=1" "a" "b" 3 parse
    "a" 1 parse
    0 parse
    dup ap_error write_buf cr

    # help: printed, and nothing else is checked
    "-h" 1 parse
    "x" "--help" 2 parse
    ap_free

    # a parser with nothing declared
    "tool" "" ap_new
    "one" "two" 2 parse show_pos
    "--help" 1 parse
    ap_free
    0
end
