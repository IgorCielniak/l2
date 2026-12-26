# minigrep - search lines for a regular expression, a small grep
#
#   l2 build examples/minigrep.sl -o minigrep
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
# argparse.sl's ap_parse_args, as the real command line would be.
#
# docs/projects/minigrep.md builds this program step by step.

import stdlib.sl
import argparse.sl
import fmt.sl
import fs.sl
import gvars.sl
import process.sl
import regex.sl
import str.sl

# What to look for, how to show it, and what was found.
struct Grep
    field re ptr            # the compiled pattern
    field count? flag       # -c
    field number? flag      # -n
    field invert? flag      # -v
    field only? flag        # -o
    field name? flag        # "FILE:" before each line (several files)
    field selected int      # lines selected in all the inputs
end

global stdin_addr           # standard input, read once (a str_free string)
global stdin_len

# ── Searching one text ────────────────────────────────────────

#selected? [*, g:Grep, line:ptr | len:int] -> [* | flag:flag]
# Whether the line is selected: it matches, or with -v it does not.
word selected?
    let g:Grep line:str in g.re@ line regex_search 0 != g.invert?@ 0 != != end
end

#prefix [*, g:Grep, name:ptr, name_len:int | lineno:int] -> [*]
# "NAME:" and "LINENO:" as the options ask.
word prefix
    let g:Grep name:str lineno in
        g.name?@ if name write_buf ':' putc end
        g.number?@ if lineno puti ':' putc end
    end
end

#print_matches [*, g:Grep, line:ptr | len:int] -> [*]
# -o: each match in the line on a line of its own.
word print_matches
    0
    let g:Grep line:str at in
        while g.re@ line at regex_search_from do
            g.re@ 0 regex_group
            let from to in
                # (a match of nothing, as x* has: one further, or it is found again)
                to from == if to 1 + at!
                else line.ptr from + to from - puts to at!
                end
            end
        end
    end
end

#grep_text [*, g:Grep, name:ptr, name_len:int, text:ptr | len:int] -> [*]
# Prints the selected lines of the text (or their count with -c).
word grep_text
    1 0
    let g:Grep name:str text:str lineno count in
        while text.len do
            text 10 str_cut drop
            let line:str rest:str in
                g line selected? if
                    count 1 + count!
                    g.count?@ not if
                        g name lineno prefix
                        g.only?@ g.invert?@ not and if g line print_matches else line puts end
                    end
                end
                rest text.len! text.ptr!
            end
            lineno 1 + lineno!
        end
        g.count?@ if
            g.name?@ if name write_buf ':' putc end
            count puti cr
        end
        g.selected@ count + g.selected!
    end
end

# ── Inputs ────────────────────────────────────────────────────

#stdin_text [*] -> [*, text:ptr | len:int]
# Standard input, read to its end the first time.
word stdin_text
    stdin_addr @ 0 == if read_stdin drop stdin_len! stdin_addr! end
    stdin_addr @ stdin_len @
end

#grep_file [*, g:Grep, name:ptr | len:int] -> [* | ok:flag]
# Searches the file; 0 (after a message) when it cannot be read.
word grep_file
    let g name:str in
        name file_read
        let text:str ok in
            ok if g name text grep_text text str_free
            else name "minigrep: %s: cannot read the file\n" eprintf
            end
            ok
        end
    end
end

# ── The command ───────────────────────────────────────────────

#declare [*] -> [* | ap:ptr]
word declare
    "minigrep" "Prints the lines that match a regular expression." ap_new
    "ignore-case" 'i' "ignore case" ap_flag
    "line-number" 'n' "number the lines" ap_flag
    "count" 'c' "print only the number of selected lines" ap_flag
    "invert-match" 'v' "select the lines that do not match" ap_flag
    "only-matching" 'o' "print each match on a line of its own" ap_flag
    "pattern" "the regular expression" ap_positional
end

#grep_all [*, g:Grep | ap:ptr] -> [* | status:int]
# Searches the files that were named, or standard input: the exit status.
word grep_all
    1
    let g:Grep ap ok in
        ap ap_pos_len 1 -                        # (the first is the pattern)
        let files in
            files 1 > g.name?!
            files 0 == if g "(standard input)" stdin_text grep_text end
            files for i in
                g ap i 1 + ap_pos grep_file not if 0 ok! end
            end
        end
        ok not if 2 elif g.selected@ if 0 else 1 end
    end
end

#minigrep [*, argv:ptr | argc:int] -> [* | status:int]
# The whole command, on the arguments (C strings, without the program
# name): the exit status.
word minigrep
    declare Grep.size halloc
    let argv argc ap g:Grep in
        defer g hfree end
        defer ap ap_free end
        ap argv argc ap_parse_args
        match
            [AP_HELP] => 0 ret
            [AP_OK] =>
            [_] => 2 ret
        end
        ap "count" ap_flag? g.count?!
        ap "line-number" ap_flag? g.number?!
        ap "invert-match" ap_flag? g.invert?!
        ap "only-matching" ap_flag? g.only?!
        0 g.selected!

        ap "pattern" ap_get drop
        ap "ignore-case" ap_flag? if REGEX_ICASE else 0 end
        regex_compile g.re!
        g.re@ 0 == if regex_error "minigrep: bad pattern: %s\n" eprintf 2 ret end
        g ap grep_all
        g.re@ regex_free
    end
end

# ── The demo ──────────────────────────────────────────────────

#demo [* | cmd:ptr] -> [*]
# Runs one sample command line: a list (a count, then C strings).
word demo
    let cmd in
        "$ minigrep" write_buf
        cmd @ for i in
            cmd i 1 + 8 * + @ dup strlen shell_quote
            let quoted:str in ' ' putc quoted write_buf quoted str_free end
        end
        cr
        cmd 8 + cmd @ minigrep "(exit status %d)\n\n" printf
        cmd cmd @ 1 + 8 * free
    end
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
    argc 1 == if run_demo 0 else argv 8 + argc 1 - minigrep end
    stdin_addr @ if stdin_addr @ stdin_len @ str_free end
end
