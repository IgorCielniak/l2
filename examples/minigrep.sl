# minigrep - search lines for a regular expression, a small grep
#
#   ./build/l2c examples/minigrep.sl -o minigrep
#   ./minigrep [-i] [-n] [-c] [-v] [-o] PATTERN [FILE...]
#   ./minigrep -n 'ERROR|WARN' app.log
#   dmesg | ./minigrep -i -c usb
#   ./minigrep < examples/minigrep.stdin    # no arguments: a demo
#
#   -i  ignore case          -n  number the lines
#   -c  count matching lines -v  select the lines that do not match
#   -o  print each match on a line of its own
#
# The pattern is Python's re syntax (regex.sl).  With no FILE, standard
# input is read.  The exit status is grep's: 0 when a line was selected, 1
# when none was, 2 on an error (a bad option or pattern, a missing file).
#
# Run without any argument, it runs a few sample command lines over its
# standard input instead: each one is an array of C strings handed to
# argparse.sl's ap_parse_args, as the real command line would be by
# ap_parse.

import stdlib.sl
import regex.sl
import argparse.sl
import fs.sl
import strbuf.sl
import str.sl
import fmt.sl
import gvars.sl

global re                   # the compiled pattern
global opt_count            # the options given
global opt_number
global opt_invert
global opt_only
global show_name            # print "FILE:" before each line (several files)
global selected             # lines selected in all the inputs
global stdin_text           # standard input, read once (a strbuf)

# ── Searching one text ────────────────────────────────────────

#selected? [*, addr | len] -> [* | flag]
# Whether the line is selected: it matches, or with -v it does not.
word selected?
    re @ -rot regex_search 0 != opt_invert @ !=
end

#prefix [*, name_addr, name_len | lineno] -> [*]
# "NAME:" and "LINENO:" as the options ask.
word prefix
    -rot show_name @ if write_buf ':' putc else 2drop end
    opt_number @ if puti ':' putc else drop end
end

#print_matches [*, addr | len] -> [*]
# -o: each match in the line on a line of its own.
word print_matches
    0 with line n from in
        while re @ line @ n @ from @ regex_search_from do
            re @ 0 regex_group                   # start end
            2dup == if nip 1 + from swap ! continue end   # empty: move on
            dup from swap !
            over - swap line @ + swap puts
        end
    end
end

#grep_text [*, name_addr, name_len, addr | len] -> [*]
# Prints the selected lines of the text (or their count with -c).
word grep_text
    0 1 0
    with name nlen text tlen start lineno count in
        while start @ tlen @ < do
            text @ start @ + tlen @ start @ -    # rest
            2dup 10 index_of_byte dup 0 < if drop dup end
            nip                                  # line_addr line_len
            2dup selected? if
                count count @ 1 + !
                opt_count @ not if
                    name @ nlen @ lineno @ prefix
                    opt_only @ opt_invert @ not and if
                        2dup print_matches
                    else
                        2dup puts
                    end
                end
            end
            nip start @ + 1 + start swap !
            lineno lineno @ 1 + !
        end
        opt_count @ if
            show_name @ if name @ nlen @ write_buf ':' putc end
            count @ puti cr
        end
        selected selected @ count @ + !
    end
end

# ── Inputs ────────────────────────────────────────────────────

#read_stdin [*] -> [*, addr | len]
# Standard input, read to its end the first time.
word read_stdin
    stdin_text @ 0 == if
        4096 strbuf_new
        4096 alloc with sb buf in
            begin
                0 buf @ 4096 read
                dup 0 <= if drop break end
                sb @ buf @ rot strbuf_append drop
            again
            buf @ 4096 free
            stdin_text sb @ !
        end
    end
    stdin_text @ strbuf_str
end

#grep_file [*, addr | len] -> [* | ok]
# Searches the file; 0 (after a message) when it cannot be read.
word grep_file
    2dup file_read not if
        2drop "minigrep: %s: cannot read the file\n" eprintf 0 ret
    end
    with name nlen text tlen in
        name @ nlen @ text @ tlen @ grep_text
        text @ tlen @ str_free
    end
    1
end

# ── The command ───────────────────────────────────────────────

#declare [*] -> [* | ap]
word declare
    "minigrep" "Prints the lines that match a regular expression." ap_new
    "ignore-case" 'i' "ignore case" ap_flag
    "line-number" 'n' "number the lines" ap_flag
    "count" 'c' "print only the number of selected lines" ap_flag
    "invert-match" 'v' "select the lines that do not match" ap_flag
    "only-matching" 'o' "print each match on a line of its own" ap_flag
    "pattern" "the regular expression" ap_positional
end

#minigrep [*, argv | argc] -> [* | status]
# The whole command, on the arguments (C strings, without the program
# name): the exit status.
word minigrep
    declare dup 2swap ap_parse_args              # ap status
    dup AP_HELP == if drop ap_free 0 ret end
    AP_OK != if ap_free 2 ret end
    with ap in
        ap @ "count" ap_flag? opt_count swap !
        ap @ "line-number" ap_flag? opt_number swap !
        ap @ "invert-match" ap_flag? opt_invert swap !
        ap @ "only-matching" ap_flag? opt_only swap !
        selected 0 !

        ap @ "pattern" ap_get drop
        ap @ "ignore-case" ap_flag? if REGEX_ICASE else 0 end
        regex_compile dup re swap !
        0 == if
            regex_error "minigrep: bad pattern: %s\n" eprintf
            ap @ ap_free 2 ret
        end

        ap @ ap_pos_len 1 -                    # the files
        dup 1 > show_name swap !
        dup 0 == if
            drop "(standard input)" read_stdin grep_text 1
        else
            1                                    # files ok
            swap for
                ap @ dup ap_pos_len r@ - ap_pos grep_file and
            end
        end
        re @ regex_free
        ap @ ap_free
        not if 2 ret end
        selected @ 0 > if 0 else 1 end
    end
end

# ── The demo ──────────────────────────────────────────────────

#plain? [*, addr | len] -> [* | flag]
# Whether the argument needs no quotes in a shell: letters, digits, '-'.
word plain?
    1 -rot for                                   # flag addr
        dup c@ dup is_alnum? swap '-' == or rot and swap 1 +
    end drop
end

#demo [* | cmd] -> [*]
# Runs one sample command line: a list (a count, then C strings).
word demo
    "$ minigrep" write_buf
    dup @ for
        dup over @ r@ - 1 + 8 * + @          # the next argument
        dup strlen
        2dup plain? if
            32 putc write_buf
        else
            " '" write_buf write_buf "'" write_buf
        end
    end
    cr
    dup 8 + over @ minigrep
    "(exit status %d)\n\n" printf
    dup @ 1 + 8 * free
end

#run_demo [*] -> [*]
word run_demo
    [ "-n" drop "ERROR" drop ] demo
    [ "-i" drop "-c" drop "warn" drop ] demo
    [ "-o" drop "\\d+ms" drop ] demo
    [ "-n" drop "-v" drop "INFO|DEBUG|WARN" drop ] demo
    [ "-in" drop "^\\S+ \\S+ (info|warn) " drop ] demo
    [ "panic" drop ] demo
    [ "(unclosed" drop ] demo                    # the errors go to stderr
    [ "-x" drop "ERROR" drop ] demo
    [ "--help" drop ] demo
end

word main
    argc 1 == if
        run_demo 0
    else
        argv 8 + argc 1 - minigrep
    end
    stdin_text @ dup if strbuf_free else drop end
end
