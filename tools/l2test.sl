# l2test - runs the test corpus as test.py does, many tests at a time
#
#   l2c tools/l2test.sl -o build/l2test
#   build/l2test --compiler build/l2c --build-dir build/matrix/mine
#   build/l2test --compiler selfhost/l2s_eval -j 8 general/ 'ct/*'
#   tools/l2tests/run.sh tools/l2test.sl -- --compiler build/l2c
#
# (l2c runs this file's compile-time code with the Keystone assembler:
# L2_KEYSTONE_PATH names it, as tools/l2tests/run.sh and test.py find it in
# the .venv.)  The summary ends with the run's time; --durations N lists
# the slowest cases.
#
# Run it from the repository's root (or name it with --root).  It finds the
# cases test.py finds (tests/, examples/, the l2 examples of README.md and
# docs/, extra_tests/ and --extra), reads their files as test.py does (the
# .meta.json, .expected, .stderr, .compile.expected, .stdin, .args, .c,
# .asm.forbid, .asm.require and .asm.golden next to each), builds each with
# the compiler and checks it the same way, and reports in test.py's words.
# Each case runs in a process of its own, at most -j of them at once (the
# CPUs by default); cases that build a program of one name never run at the
# same time.  `--help` lists the options.
#
# What differs from test.py: a failure's diff is a line diff of this
# program's own (not difflib's), regular expressions are regex.sl's (the
# corpus's are in the syntax both read), a Python module named in
# "requires" is looked for in the repository's .venv, and a program's
# output is read until it ends, not until every process that inherited it
# closes it.

import stdlib.sl
import strbuf.sl
import str.sl
import fs.sl
import json.sl
import regex.sl
import hash.sl
import process.sl
import time.sl

# ---------------------------------------------------------------------------
#  Strings
# ---------------------------------------------------------------------------

#s+ [*, a, an, b | bn] -> [*, addr | len]
# A new string: the two strings one after the other.
word s+
    with a an b bn in
        an @ bn @ + 16 + strbuf_new
        a @ an @ strbuf_append b @ bn @ strbuf_append strbuf_detach
    end
end

#s+3 [*, a, an, b, bn, c | cn] -> [*, addr | len]
# A new string of three.
word s+3
    with a an b bn c cn in
        an @ bn @ + cn @ + 16 + strbuf_new
        a @ an @ strbuf_append b @ bn @ strbuf_append c @ cn @ strbuf_append strbuf_detach
    end
end

#sdup [*, addr | len] -> [*, addr | len]
# A NUL-terminated copy.
word sdup "" s+ end

#int>s [* | n] -> [*, addr | len]
# The decimal digits of n, a new string.
word int>s
    32 strbuf_new swap strbuf_append_int strbuf_detach
end

#ws? [* | byte] -> [* | flag]
# Whether the byte is white space as Python's str.strip sees it.
word ws?
    with b in b @ 32 == b @ 9 >= b @ 13 <= and or end
end

#strip-ws [*, addr | len] -> [*, addr | len]
# The string without white space at either end (a part of it).
word strip-ws
    while dup 0 > if over c@ ws? else 0 end do swap 1 + swap 1 - end
    while dup 0 > if 2dup + 1 - c@ ws? else 0 end do 1 - end
end

#rstrip-nl [*, addr | len] -> [*, addr | len]
# The string without the newlines at its end.
word rstrip-nl
    while dup 0 > if 2dup + 1 - c@ 10 == else 0 end do 1 - end
end

#strip-nl [*, addr | len] -> [*, addr | len]
# The string without newlines at either end.
word strip-nl
    while dup 0 > if over c@ 10 == else 0 end do swap 1 + swap 1 - end
    rstrip-nl
end

#starts? [*, addr, len, p | pn] -> [* | flag]
# Whether the string starts with p.
word starts? startswith end

#ends? [*, addr, len, p | pn] -> [* | flag]
# Whether the string ends with p.
word ends?
    with a n p pn in
        pn @ n @ > if 0 ret end
        a @ n @ + pn @ - pn @ p @ pn @ streq
    end
end

#sfind [*, addr, len, sub, subn | from] -> [* | index]
# Where sub first occurs at or after from, or -1.
word sfind index_of_from end

#has? [*, addr, len, sub | subn] -> [* | flag]
# Whether sub occurs in the string.
word has? 0 sfind 0 >= end

#subst [*, addr, len, old, oldn, new | newn] -> [*, addr | len]
# A new string: every occurrence of old replaced by new.
word subst
    with a n o on w wn in
        n @ 16 + strbuf_new 0
        with sb i in
            begin
                a @ n @ o @ on @ i @ sfind dup 0 < if drop break end
                sb @ a @ i @ + 2 pick i @ - strbuf_append drop
                sb @ w @ wn @ strbuf_append drop
                on @ + i swap !
            again
            sb @ a @ i @ + n @ i @ - strbuf_append strbuf_detach
        end
    end
end

#lower [*, addr | len] -> [*, addr | len]
# A new string in lower case (ASCII).
word lower sdup to_lower! end

#translate-newlines [*, addr | len] -> [*, addr | len]
# A new string with "\r\n" and "\r" read as "\n" (Python's text mode).
word translate-newlines
    with a n in
        n @ 16 + strbuf_new 0
        with sb i in
            while i @ n @ < do
                a @ i @ + c@ dup 13 == if
                    drop sb @ 10 strbuf_append_char drop
                    i @ 1 + n @ < if a @ i @ + 1 + c@ 10 == if i @ 1 + i swap ! end end
                else
                    sb @ swap strbuf_append_char drop
                end
                i @ 1 + i swap !
            end
            sb @ strbuf_detach
        end
    end
end

#crlf>lf [*, addr | len] -> [*, addr | len]
# A new string with "\r\n" read as "\n".
word crlf>lf "\r\n" "\n" subst end

#lines [*, addr | len] -> [* | sl]
# The lines of a string (Python's splitlines on "\n": no empty last line).
word lines
    with a n in
        strlist_new 0 0
        with sl i start in
            while i @ n @ < do
                a @ i @ + c@ 10 == if
                    sl @ a @ start @ + i @ start @ - strlist_push sl swap !
                    i @ 1 + start swap !
                end
                i @ 1 + i swap !
            end
            start @ n @ < if sl @ a @ start @ + n @ start @ - strlist_push sl swap ! end
            sl @
        end
    end
end

#count-nl [*, addr | len] -> [* | n]
# The number of newlines in the string.
word count-nl
    0 swap for over r@ 1 - + c@ 10 == if 1 + end end nip
end

#indent [*, addr | len] -> [*, addr | len]
# A new string: each line that is not blank gets four spaces before it
# (textwrap.indent).
word indent
    with a n in
        n @ 64 + strbuf_new 0 0
        with sb i start in
            while start @ n @ < do
                start @ i swap !
                while i @ n @ < if a @ i @ + c@ 10 != else 0 end do i @ 1 + i swap ! end
                i @ n @ < if i @ 1 + i swap ! end
                a @ start @ + i @ start @ - strip-ws nip 0 > if sb @ "    " strbuf_append drop end
                sb @ a @ start @ + i @ start @ - strbuf_append drop
                i @ start swap !
            end
            sb @ strbuf_detach
        end
    end
end

#sb-line [*, sb, addr | len] -> [* | sb]
# Appends the string and a newline.
word sb-line strbuf_append 10 strbuf_append_char end

# ---------------------------------------------------------------------------
#  Globs, regular expressions
# ---------------------------------------------------------------------------

#glob-class [*, c, p, pn | i] -> [*, matched | next]
# Matches the byte c against the class at p[i] ("[abc]", "[a-z]", "[!x]"):
# whether it matched, and the index after the class (i itself when the
# class has no "]").
word glob-class
    with c p pn i in
        i @ 1 + 0 0
        with j ng m in
            j @ pn @ < if p @ j @ + c@ '!' == if 1 ng swap ! j @ 1 + j swap ! end end
            j @
            with start in
                begin
                    j @ pn @ >= if 0 i @ ret end
                    p @ j @ + c@ ']' == j @ start @ > and if break end
                    j @ 2 + pn @ < if
                        p @ j @ + 1 + c@ '-' == p @ j @ + 2 + c@ ']' != and
                    else
                        0
                    end
                    if
                        c @ p @ j @ + c@ >= c @ p @ j @ + 2 + c@ <= and if 1 m swap ! end
                        j @ 3 + j swap !
                    else
                        c @ p @ j @ + c@ == if 1 m swap ! end
                        j @ 1 + j swap !
                    end
                again
                m @ ng @ if not end j @ 1 +
            end
        end
    end
end

#glob? [*, s, sn, p | pn] -> [* | flag]
# Whether the string matches the pattern as Python's fnmatch reads it: *
# any run of bytes, ? any byte, [...] a class of bytes.
word glob?
    with s sn p pn in
        0 0 -1 0
        with si pi star mark in
            begin
                si @ sn @ >= if break end
                pi @ pn @ < if p @ pi @ + c@ else 0 end
                with pc in
                    pi @ pn @ < pc @ '*' == and if
                        pi @ star swap ! si @ mark swap ! pi @ 1 + pi swap !
                    else
                        0
                        pi @ pn @ < if
                            pc @ '?' == if
                                drop 1 pi @ 1 + pi swap !
                            else
                                pc @ '[' == if
                                    s @ si @ + c@ p @ pn @ pi @ glob-class
                                    dup pi @ == if
                                        2drop
                                        s @ si @ + c@ '[' == if drop 1 pi @ 1 + pi swap ! end
                                    else
                                        swap if pi swap ! drop 1 else drop end
                                    end
                                else
                                    s @ si @ + c@ pc @ == if drop 1 pi @ 1 + pi swap ! end
                                end
                            end
                        end
                        if
                            si @ 1 + si swap !
                        else
                            star @ 0 < if 0 ret end
                            star @ 1 + pi swap ! mark @ 1 + dup mark swap ! si swap !
                        end
                    end
                end
            again
            begin
                pi @ pn @ < if p @ pi @ + c@ '*' == else 0 end
                not if break end
                pi @ 1 + pi swap !
            again
            pi @ pn @ ==
        end
    end
end

#matches-any? [*, name, namen | patterns] -> [* | flag]
# test.py's match_patterns: no patterns, or one that is a glob of the name
# or a part of it.
word matches-any?
    with s sn pats in
        pats @ strlist_count 0 == if 1 ret end
        0 pats @ strlist_count for
            pats @ pats @ strlist_count r@ - strlist_get
            with p pn in
                s @ sn @ p @ pn @ glob? s @ sn @ p @ pn @ has? or if drop 1 end
            end
        end
    end
end

#re-search? [*, text, textn, pat, patn | flags] -> [* | flag]
# Whether the pattern (with REGEX_ flags) matches somewhere in the text; a
# wrong pattern matches nothing.
word re-search?
    regex_compile dup 0 == if nip nip ret end
    with re in
        re @ -rot regex_search
        re @ regex_free
    end
end

#re-match [*, text, textn, pat, patn | flags] -> [* | re]
# The regex after a search of the text (regex_group reads it), or 0 when
# nothing matched; free it with regex_free.
word re-match
    regex_compile dup 0 == if nip nip ret end
    with t tn re in
        re @ t @ tn @ regex_search if re @ else re @ regex_free 0 end
    end
end

#group [*, re, text | g] -> [*, addr | len]
# Group g of the regex's last match in the text (a part of the text).
word group
    with re t g in
        re @ g @ regex_group over 0 < if 2drop "" ret end
        over - swap t @ + swap
    end
end

# ---------------------------------------------------------------------------
#  Files and paths
# ---------------------------------------------------------------------------

#slurp [*, path | pathn] -> [*, addr, len | ok]
# The whole file (a new string), or 0 0 0.
word slurp
    sdup file_read dup 0 == if drop 2drop 0 0 0 end
end

#spit [*, path, pathn, data | datan] -> [*]
# Writes the file, making its directory first.
word spit
    with p pn d dn in
        p @ pn @ dirname sdup mkdir_p drop
        p @ pn @ sdup d @ dn @ file_write drop
    end
end

#exists [*, path | pathn] -> [* | flag]
# Whether there is a file (or directory) at the path.
word exists sdup exists? end

#with-ext [*, src, srcn, ext | extn] -> [*, addr | len]
# The source's path with ".sl" replaced by ext (Path.with_suffix).
word with-ext
    with s sn e en in
        s @ sn @ ".sl" ends? if s @ sn @ 3 - else s @ sn @ end e @ en @ s+
    end
end

#stem [*, path | pathn] -> [*, addr | len]
# The file name without its last suffix.
word stem basename path_stem end

#join-path [*, a, an, b | bn] -> [*, addr | len]
# a/b.
word join-path
    with a an b bn in a @ an @ "/" b @ bn @ s+3 end
end

#realpath [*, path | pathn] -> [*, addr, len | ok]
# The path with links and "." and ".." resolved (the file must exist): a
# new string, or 0 0 0.
word realpath
    sdup drop 0x280000 0 syscall.open
    dup 0 < if drop 0 0 0 ret end
    4096 alloc
    with fd buf in
        "/proc/self/fd/" fd @ int>s s+ drop buf @ 4095 syscall.readlink
        fd @ syscall.close drop
        dup 0 <= if drop 0 0 0 ret end
        buf @ swap sdup 1
    end
end

#dir? [*, path | pathn] -> [* | flag]
# Whether the path is a directory.
word dir? sdup is_dir? end

#walk [*, sl, dir, dirn, suffix, suffixn | nested] -> [* | sl]
# Adds the files under dir (nested: at every depth; else only dir's own)
# whose names end with suffix, as dir/... paths; the order is a directory's
# entries by name, a subdirectory's files after its name.
word walk
    with sl d dn sx sxn nested in
        d @ dn @ sdup listdir dup 0 < if drop sl @ ret end
        with dl in
            dl @ dl_count for
                dl @ dl_count r@ - dl @ over dl_name
                with i en enn in
                    d @ dn @ en @ enn @ join-path
                    with p pn in
                        dl @ i @ dl_type
                        dup DT_DIR == swap DT_UNKNOWN == p @ pn @ dir? and or if
                            nested @ if sl @ p @ pn @ sx @ sxn @ 1 walk sl swap ! end
                        else
                            en @ enn @ sx @ sxn @ ends? if sl @ p @ pn @ strlist_push sl swap ! end
                        end
                    end
                end
            end
            dl @ dl_free
            sl @
        end
    end
end

#path<? [*, a, an, b | bn] -> [* | flag]
# Whether path a sorts before path b part by part (pathlib's order: "/"
# before every other byte).
word path<?
    0 with a an b bn i in
        begin
            i @ an @ >= i @ bn @ >= or if an @ bn @ < ret end
            a @ i @ + c@ dup '/' == if drop 0 end
            b @ i @ + c@ dup '/' == if drop 0 end
            2dup != if < ret end
            2drop
            i @ 1 + i swap !
        again
    end
end

#sort-paths [* | sl] -> [* | sl]
# Sorts a string list of paths in place (insertion sort, path<?).
word sort-paths
    1 with sl i in
        while i @ sl @ strlist_count < do
            i @
            with j in
                while
                    j @ 0 > if
                        sl @ j @ strlist_get sl @ j @ 1 - strlist_get path<?
                    else 0 end
                do
                    sl @ arr_data j @ 16 * +
                    with p in
                        p @ @ p @ 8 + @ p @ 16 - @ p @ 8 - @
                        p @ 8 + swap ! p @ swap ! p @ 8 - swap ! p @ 16 - swap !
                    end
                    j @ 1 - j swap !
                end
            end
            i @ 1 + i swap !
        end
        sl @
    end
end

#rmtree [*, path | pathn] -> [*]
# Removes the directory and everything in it.
word rmtree
    with p pn in
        p @ pn @ sdup listdir dup 0 < if drop ret end
        with dl in
            dl @ dl_count for
                p @ pn @ dl @ dl @ dl_count r@ - dl_name join-path
                with q qn in
                    q @ qn @ dir? if q @ qn @ rmtree else q @ qn @ sdup unlink drop end
                end
            end
            dl @ dl_free
        end
        p @ pn @ sdup rmdir drop
    end
end

# ---------------------------------------------------------------------------
#  Options
# ---------------------------------------------------------------------------

global g_root
global g_rootn
global g_tests
global g_testsn
global g_examples
global g_examplesn
global g_build
global g_buildn
global g_build_rel          # the build directory under the root ("" when not under it)
global g_build_reln
global g_build_default      # the build directory is root/build
global g_docdir
global g_docdirn
global g_compiler           # the compiler's path, or 0 for main.py
global g_compilern
global g_python
global g_pythonn
global g_flags              # --flags, split (a string list)
global g_patterns
global g_run_example
global g_extra
global g_list
global g_update
global g_stop
global g_ctrm
global g_leak
global g_script
global g_no_examples
global g_timeout_ms
global g_verbose
global g_jobs
global g_color
global g_durations          # --durations N: the N slowest cases are listed
global g_ks                 # libkeystone.so, or 0
global g_ksn
global g_base_env           # the environment, a string list of "NAME=value"
global g_vm_env             # L2_CT_RUN_VM asks for main in the VM
global g_rstack_env         # L2_CHECK_RSTACK is set

# ---------------------------------------------------------------------------
#  Cases
# ---------------------------------------------------------------------------

struct Case
    field name 8
    field name_len 8
    field src 8
    field src_len 8
    field desc 8
    field desc_len 8
    field conly 8
    field xcerr 8
    field xexit 8
    field skip 8
    field skipwhy 8
    field skipwhy_len 8
    field env 8
    field args 8
    field stdin 8
    field stdin_len 8
    field binary 8
    field binary_len 8
    field requires 8
    field libs 8
    field cargs 8
    field events 8
    field ctrm 8
    field runex 8
    field smoke 8
    field outre 8
    field outre_len 8
    field errre 8
    field errre_len 8
    field cre 8
    field cre_len 8
    field native 8
    field tmo 8
    field ext 8
    field ext_len 8
    field usel2 8
    field merr 8
    field merr_len 8
    field status 8
    field stage 8
    field stage_len 8
    field msg 8
    field msg_len 8
    field det 8
    field det_len 8
    field ns 8
    field done 8
    field example 8
    field doc 8
end

const ST_PASSED 0
const ST_UPDATED 1
const ST_SKIPPED 2
const ST_FAILED 3

global g_cases              # a dynamic array of cases

#c-name [* | c] -> [*, addr | len]
word c-name dup Case.name@ swap Case.name_len@ end

#c-src [* | c] -> [*, addr | len]
word c-src dup Case.src@ swap Case.src_len@ end

#c-stub [* | c] -> [*, addr | len]
# The source's file name without ".sl".
word c-stub c-src stem end

#c-file [*, c, ext | extn] -> [*, addr | len]
# The file next to the source with that suffix in place of ".sl".
word c-file rot c-src 2swap with-ext end

#c-binary-name [* | c] -> [*, addr | len]
# The name of the case's program: "binary", or the source's name.
word c-binary-name
    dup Case.binary_len@ if dup Case.binary@ swap Case.binary_len@ else c-stub end
end

#c-binary [* | c] -> [*, addr | len]
# Where the case's program is built.
word c-binary
    c-binary-name g_build @ g_buildn @ 2swap join-path
end

#c-result [*, c, status, stage, stagen, msg, msgn, det | detn] -> [*]
# Records the case's result (detn -1: no details).
word c-result
    with c st sg sgn m mn d dn in
        c @ st @ Case.status!
        c @ sg @ Case.stage! c @ sgn @ Case.stage_len!
        c @ m @ Case.msg! c @ mn @ Case.msg_len!
        c @ d @ Case.det! c @ dn @ Case.det_len!
    end
end

# ---------------------------------------------------------------------------
#  Metadata (.meta.json)
# ---------------------------------------------------------------------------

#truthy [* | node] -> [* | flag]
# Python's bool() of a JSON value.
word truthy
    dup json_type
    with n t in
        t @ JSON_BOOL == if n @ json_bool ret end
        t @ JSON_INT == if n @ json_int 0 != ret end
        t @ JSON_NUMBER == if n @ json_str "^[^eE]*[1-9]" 0 re-search? ret end
        t @ JSON_STRING == if n @ json_str nip 0 != ret end
        t @ JSON_ARRAY == t @ JSON_OBJECT == or if n @ json_len 0 != ret end
        0
    end
end

#json-strings [*, node | strip] -> [* | sl]
# A JSON array of strings as a string list (each stripped, and empty ones
# left out, when strip is set), or 0 when it is not one.
word json-strings
    with n strip in
        n @ json_type JSON_ARRAY != if 0 ret end
        strlist_new 0
        with sl bad in
            n @ json_len for
                n @ n @ json_len r@ - json_at
                dup json_type JSON_STRING != if drop 1 bad swap ! else
                    json_str strip @ if strip-ws end
                    dup 0 == strip @ and if 2drop else sdup sl @ -rot strlist_push sl swap ! end
                end
            end
            bad @ if 0 else sl @ end
        end
    end
end

#json-secs>ms [* | node] -> [* | ms]
# A number of seconds (an integer or a decimal fraction) in milliseconds.
word json-secs>ms
    dup json_type JSON_INT == if json_int 1000 * ret end
    json_str 0 0 0 1000
    with a n i whole frac scale in
        while i @ n @ < if a @ i @ + c@ '.' != else 0 end do
            whole @ 10 * a @ i @ + c@ '0' - + whole swap !
            i @ 1 + i swap !
        end
        i @ 1 + i swap !
        while i @ n @ < scale @ 1 > and do
            scale @ 10 / scale swap !
            frac @ a @ i @ + c@ '0' - scale @ * + frac swap !
            i @ 1 + i swap !
        end
        whole @ 1000 * frac @ +
    end
end

#meta-fail [*, c, msg | msgn] -> [*]
# Marks the metadata wrong.
word meta-fail
    with c m mn in c @ m @ Case.merr! c @ mn @ Case.merr_len! end
end

#meta-str [*, c, node, key, keyn | strip] -> [*, addr, len | present]
# A string member: its value (stripped when asked), 1; or 0 0 0 when the
# key is not there; a value of another type marks the metadata wrong.
word meta-str
    with c n k kn strip in
        n @ k @ kn @ json_get dup 0 == if drop 0 0 0 ret end
        dup json_type JSON_STRING != if
            drop c @ k @ kn @ " must be a string" s+ meta-fail 0 0 0 ret
        end
        json_str strip @ if strip-ws end sdup 1
    end
end

#meta-list [*, c, node, key, keyn | strip] -> [* | sl]
# A member that is a list of strings, or 0 when the key is not there.
word meta-list
    with c n k kn strip in
        n @ k @ kn @ json_get dup 0 == if drop 0 ret end
        strip @ json-strings dup 0 == if
            c @ k @ kn @ " must be a list of strings" s+ meta-fail
        end
    end
end

#meta-regex [*, c, node, key | keyn] -> [*, addr | len]
# A regular expression member, or 0 -1 when the key is not there.
word meta-regex
    with c n k kn in
        c @ n @ k @ kn @ 0 meta-str if
            2dup 0 regex_compile dup 0 == if
                drop c @ k @ kn @ " is not a regular expression" s+ meta-fail
            else
                regex_free
            end
        else
            2drop 0 -1
        end
    end
end

#meta-flag [*, c, node, key | keyn] -> [* | flag]
# A member read as Python's bool(), 0 when it is not there.
word meta-flag
    with c n k kn in
        n @ k @ kn @ json_get dup if truthy end
    end
end

#read-meta-env [*, c | node] -> [*]
# The "env" member: NAME value pairs in the case's env list.
word read-meta-env
    with c e in
        e @ json_type JSON_OBJECT != if
            c @ "env must be an object of key/value pairs" meta-fail ret
        end
        e @ json_len for
            e @ json_len r@ -
            with i in
                c @ Case.env@ e @ i @ json_key_at sdup strlist_push
                e @ i @ json_at dup json_type JSON_INT == if
                    json_int int>s
                else
                    dup json_type JSON_BOOL == if
                        json_bool if "True" else "False" end
                    else
                        json_str sdup
                    end
                end
                strlist_push c @ swap Case.env!
            end
        end
    end
end

#read-meta [* | c] -> [*]
# Sets the case's configuration from its .meta.json (TestCaseConfig).
word read-meta
    with c in
        c @ -1 Case.stdin_len! c @ -1 Case.ctrm! c @ -1 Case.tmo!
        c @ -1 Case.outre_len! c @ -1 Case.errre_len! c @ -1 Case.cre_len!
        c @ strlist_new Case.env! c @ strlist_new Case.requires!
        c @ strlist_new Case.libs! c @ strlist_new Case.cargs! c @ strlist_new Case.events!
        c @ ".meta.json" c-file slurp not if 2drop ret end
        2dup strip-ws nip 0 == if 2drop ret end
        json_parse dup 0 == if
            drop c @ "invalid JSON in " c @ ".meta.json" c-file s+ meta-fail ret
        end
        with m in
            m @ json_type JSON_OBJECT != if c @ "metadata must be an object" meta-fail ret end
            c @ m @ "description" 1 meta-str if c @ swap Case.desc_len! c @ swap Case.desc! else 2drop end
            c @ c @ m @ "compile_only" meta-flag Case.conly!
            c @ c @ m @ "expect_compile_error" meta-flag Case.xcerr!
            m @ "expected_exit" json_get dup if json_int c @ swap Case.xexit! else drop end
            c @ c @ m @ "skip" meta-flag Case.skip!
            c @ m @ "skip_reason" 1 meta-str if
                c @ swap Case.skipwhy_len! c @ swap Case.skipwhy!
            else 2drop end
            m @ "env" json_get dup if c @ swap read-meta-env else drop end
            c @ m @ "args" 0 meta-list dup if c @ swap Case.args! else drop end
            c @ m @ "stdin" 0 meta-str if c @ swap Case.stdin_len! c @ swap Case.stdin! else 2drop end
            c @ m @ "binary" 1 meta-str if
                dup if c @ swap Case.binary_len! c @ swap Case.binary! else 2drop end
            else 2drop end
            c @ m @ "requires" 1 meta-list dup if c @ swap Case.requires! else drop end
            c @ m @ "libs" 1 meta-list dup if c @ swap Case.libs! else drop end
            c @ m @ "compile_args" 0 meta-list dup if c @ swap Case.cargs! else drop end
            m @ "ct_run_main" json_get dup if
                dup json_type JSON_BOOL != if
                    drop c @ "ct_run_main must be a boolean" meta-fail
                else
                    json_bool c @ swap Case.ctrm!
                end
            else drop end
            c @ m @ "expected_events" 1 meta-list dup if c @ swap Case.events! else drop end
            c @ c @ m @ "run_example" meta-flag Case.runex!
            c @ c @ m @ "smoke_run" meta-flag Case.smoke!
            c @ m @ "stdout_regex" meta-regex c @ swap Case.outre_len! c @ swap Case.outre!
            c @ m @ "stderr_regex" meta-regex c @ swap Case.errre_len! c @ swap Case.errre!
            c @ m @ "compile_output_regex" meta-regex c @ swap Case.cre_len! c @ swap Case.cre!
            c @ c @ m @ "native_only" meta-flag Case.native!
            m @ "runtime_timeout" json_get dup if
                json-secs>ms dup 0 <= if
                    drop c @ "runtime_timeout must be > 0" meta-fail
                else
                    c @ swap Case.tmo!
                end
            else drop end
            c @ m @ "external_caller" 1 meta-str if
                dup 0 == if 2drop c @ "external_caller must be a non-empty string" meta-fail
                else c @ swap Case.ext_len! c @ swap Case.ext! end
            else 2drop end
            m @ "use_l2" json_get if
                c @ c @ m @ "use_l2" meta-flag Case.usel2!
            else
                c @ c @ m @ "use_l2eval" meta-flag Case.usel2!
            end
            m @ json_free
        end
    end
end

# ---------------------------------------------------------------------------
#  Documentation examples
# ---------------------------------------------------------------------------

global g_doc_outputs        # string list: example source, its output, ...

#dedent [*, addr | len] -> [*, addr | len]
# A new string: textwrap.dedent (the white space every line that is not
# blank starts with taken away; blank lines emptied).
word dedent
    lines 0 -1
    with sl margin marginn in
        sl @ strlist_count for
            sl @ sl @ strlist_count r@ - strlist_get
            with a n in
                0 while dup n @ < if a @ over + c@ dup 32 == swap 9 == or else 0 end do 1 + end
                with k in
                    k @ n @ < if
                        marginn @ 0 < if
                            a @ margin swap ! k @ marginn swap !
                        else
                            0 while dup marginn @ < over k @ < and if margin @ over + c@ a @ 2 pick + c@ == else 0 end do 1 + end
                            marginn swap !
                        end
                    end
                end
            end
        end
        marginn @ 0 max marginn swap !
        256 strbuf_new
        sl @ strlist_count for
            sl @ sl @ strlist_count r@ - strlist_get
            with a n in
                a @ n @ strip-ws nip 0 > if
                    a @ marginn @ + n @ marginn @ - strbuf_append
                end
                10 strbuf_append_char
            end
        end
        strbuf_detach
    end
end

#looks-like-l2? [*, addr | len] -> [* | flag]
# _looks_like_l2_example: a keyword of L2, no <placeholder>, not a shell
# command.
word looks-like-l2?
    strip-ws
    with a n in
        n @ 0 == if 0 ret end
        a @ n @ "<[A-Za-z_][^>\\n]*>" 0 re-search? if 0 ret end
        a @ n @ "$" starts? a @ n @ "python " starts? or a @ n @ "python3 " starts? or
        a @ n @ "cc " starts? or a @ n @ "./" starts? or if 0 ret end
        a @ n @ "\\b(word|macro|:asm|:py|compile-time|compile-only|runtime|runtime-only|extern|import|struct|cstruct)\\b" 0 re-search?
    end
end

#doc-source [*, addr | len] -> [*, addr, len | ok]
# _normalize_doc_example_source: the example as a program (with an import
# of the standard library when it has none), or 0 0 0.
word doc-source
    dedent strip-ws
    2dup looks-like-l2? not if 2drop 0 0 0 ret end
    lines 256 strbuf_new
    with sl sb in
        sl @ strlist_count for
            r@ sl @ sl @ strlist_count r@ - strlist_get
            with left a n in
                while n @ 0 > if a @ n @ + 1 - c@ ws? else 0 end do n @ 1 - n swap ! end
                sb @ a @ n @ strbuf_append drop
                left @ 1 > if sb @ 10 strbuf_append_char drop end
            end
        end
        sb @ strbuf_str strip-ws
        dup 0 == if 2drop 0 0 0 ret end
        2dup "^\\s*import\\s+" REGEX_MULTILINE re-search? not if
            "import stdlib/stdlib.sl\n\n" 2swap s+
        end
        "\n" s+ 1
    end
end

#doc-slug [*, addr | len] -> [*, addr | len]
# _doc_location_slug: lower case, runs of other bytes than letters and
# digits as "_", at most 72 bytes.
word doc-slug
    with a n in
        n @ 1 + strbuf_new 0 0
        with sb i gap in
            while i @ n @ < do
                a @ i @ + c@
                dup 'A' >= over 'Z' <= and if 32 + end
                dup 'a' >= over 'z' <= and over '0' >= 2 pick '9' <= and or if
                    gap @ sb @ strbuf_len@ 0 > and if sb @ '_' strbuf_append_char drop end
                    0 gap swap !
                    sb @ swap strbuf_append_char drop
                else
                    drop 1 gap swap !
                end
                i @ 1 + i swap !
            end
            sb @ strbuf_str 72 min
            while dup 0 > if 2dup + 1 - c@ '_' == else 0 end do 1 - end
            dup 0 == if 2drop "unknown" end
            sdup
        end
    end
end

#md-examples [*, sl, path, pathn, label | labeln] -> [* | sl]
# Adds the l2 (or sl) fenced blocks of a Markdown file to sl as source,
# location pairs; an ```output block right after one is its output.
word md-examples
    with sl p pn l ln in
        p @ pn @ slurp not if 2drop sl @ ret end
        "```([^\\n`]*)\\n(.*?)```" REGEX_DOTALL regex_compile 0
        with t tn re pos in
            "\\A\\s*\\n```output\\n(.*?)```" REGEX_DOTALL regex_compile
            with ore in
                while re @ t @ tn @ pos @ regex_search_from do
                    re @ 0 regex_group
                    with ms me in
                        me @ pos swap !
                        re @ t @ 1 group strip-ws lower
                        2dup "l2" streq 2swap "sl" streq or if
                            re @ t @ 2 group strip-nl
                            2dup "^\\s*(?:#\\s*)?(?:docs:skip-check|l2-test:skip)\\b"
                            REGEX_MULTILINE REGEX_ICASE bor re-search? if 2drop else
                                doc-source if
                                    with s sn in
                                        ore @ t @ me @ + tn @ me @ - regex_search if
                                            g_doc_outputs @ s @ sn @ strlist_push
                                            ore @ t @ me @ + 1 group strlist_push g_doc_outputs swap !
                                        end
                                        sl @ s @ sn @ strlist_push
                                        l @ ln @ ":L" s+ t @ ms @ count-nl 1 + int>s s+ strlist_push
                                        sl swap !
                                    end
                                else 2drop end
                            end
                        end
                    end
                end
            end
            sl @
        end
    end
end

#doc-output [*, src | srcn] -> [*, addr, len | found]
# The output shown after the example (the last one, as test.py's dict).
word doc-output
    with s sn in
        0 0 0
        g_doc_outputs @ strlist_count 2 / for
            g_doc_outputs @ strlist_count 2 / r@ - 2 *
            with i in
                g_doc_outputs @ i @ strlist_get s @ sn @ streq if
                    drop 2drop g_doc_outputs @ i @ 1 + strlist_get 1
                end
            end
        end
    end
end

#json-esc [*, sb, addr | len] -> [* | sb]
# Appends the string as a JSON string literal.
word json-esc
    with sb a n in
        sb @ '"' strbuf_append_char drop
        n @ for
            a @ n @ + r@ - c@
            dup '"' == over '\\' == or if sb @ '\\' strbuf_append_char swap strbuf_append_char drop else
            dup 10 == if drop sb @ "\\n" strbuf_append drop else
            dup 32 < if sb @ "\\u00" strbuf_append over 16 / '0' + strbuf_append_char
                swap 15 band dup 10 < if '0' else 87 end + strbuf_append_char drop else
                sb @ swap strbuf_append_char drop
            end end end
        end
        sb @ '"' strbuf_append_char
    end
end

#doc-cases [* | sl] -> [* | sl]
# Writes the documentation examples under the build directory (a .sl and a
# .meta.json each, and a .expected for one shown with its output) and adds
# their paths to sl.
word doc-cases
    with out in
        strlist_new g_doc_outputs swap !
        strlist_new g_root @ g_rootn @ "README.md" join-path "README.md" md-examples
        strlist_new g_root @ g_rootn @ "docs" join-path ".md" 1 walk
        with ex mds in
            mds @ sort-paths drop
            mds @ strlist_count for
                mds @ mds @ strlist_count r@ - strlist_get
                with p pn in
                    ex @ p @ pn @ p @ g_rootn @ + 1 + pn @ g_rootn @ - 1 - md-examples ex swap !
                end
            end
            ex @ strlist_count 0 == if out @ ret end
            g_docdir @ g_docdirn @ dir? if g_docdir @ g_docdirn @ rmtree end
            g_docdir @ g_docdirn @ sdup mkdir_p drop
            strlist_new 64 alloc
            with seen digest in
                0
                with k in
                    while k @ ex @ strlist_count < do
                        ex @ k @ strlist_get ex @ k @ 1 + strlist_get
                        with s sn l ln in
                            s @ sn @ digest @ sha1_hex drop 10
                            with d dn in
                                0 seen @ strlist_count for
                                    seen @ seen @ strlist_count r@ - strlist_get d @ dn @ streq if drop 1 end
                                end
                                not if
                                    seen @ d @ dn @ sdup strlist_push seen swap !
                                    "readme_" l @ ln @ doc-slug s+ "_" d @ dn @ s+3
                                    g_docdir @ g_docdirn @ 2swap join-path
                                    with base basen in
                                        base @ basen @ ".sl" s+ 2dup s @ sn @ spit
                                        out @ -rot strlist_push out swap !
                                        256 strbuf_new
                                        s @ sn @ doc-output if
                                            base @ basen @ ".expected" s+ 2swap spit
                                            "{\n  \"description\": " strbuf_append
                                            "documentation example (" l @ ln @ "), with its output" s+3 json-esc
                                            ",\n  \"run_example\": true,\n  \"tags\": [\n    \"docs\",\n    \"generated\"\n  ]\n}\n" strbuf_append
                                        else
                                            2drop
                                            "{\n  \"compile_args\": [\n    \"--artifact\",\n    \"obj\",\n    \"--check\"\n  ],\n  \"compile_only\": true,\n  \"description\": " strbuf_append
                                            "documentation example (" l @ ln @ ")" s+3 json-esc
                                            ",\n  \"tags\": [\n    \"docs\",\n    \"generated\"\n  ]\n}\n" strbuf_append
                                        end
                                        base @ basen @ ".meta.json" s+ rot strbuf_detach spit
                                    end
                                end
                            end
                        end
                        k @ 2 + k swap !
                    end
                end
            end
            out @
        end
    end
end

# ---------------------------------------------------------------------------
#  Finding the cases
# ---------------------------------------------------------------------------

#extra-defaults [* | sl] -> [* | sl]
# Adds the cases test.py always takes from extra_tests/.
word extra-defaults
    "extra_tests/ct_test.sl" strlist_push "extra_tests/args.sl" strlist_push
    "extra_tests/c_extern.sl" strlist_push "extra_tests/c_extern_structs.sl" strlist_push
    "extra_tests/fn_test.sl" strlist_push "extra_tests/nob_test.sl" strlist_push
    "extra_tests/termios_test.sl" strlist_push "extra_tests/ct_parser_controls_test.sl" strlist_push
    "extra_tests/fn_dsl_test.sl" strlist_push "extra_tests/fn_test2.sl" strlist_push
    "extra_tests/eval_test.sl" strlist_push "extra_tests/eval_test_simple.sl" strlist_push
end

#under? [*, path, pathn, dir | dirn] -> [* | flag]
# Whether the path is in the directory (at any depth).
word under?
    with p pn d dn in
        p @ pn @ d @ dn @ starts? if pn @ dn @ > if p @ dn @ + c@ '/' == else 0 end else 0 end
    end
end

#resolve [*, path | pathn] -> [*, addr | len]
# A path given on the command line, under the root unless absolute.
word resolve
    with p pn in
        p @ pn @ "./" starts? if p @ 2 + p swap ! pn @ 2 - pn swap ! end
        while pn @ 1 > if p @ pn @ + 1 - c@ '/' == else 0 end do pn @ 1 - pn swap ! end
        p @ c@ '/' == if p @ pn @ sdup else g_root @ g_rootn @ p @ pn @ join-path end
    end
end

#run-example? [* | c] -> [* | flag]
# Whether an example is run, not only compiled.
word run-example?
    dup Case.runex@ if drop 1 ret end
    g_run_example @ strlist_count 0 == if drop 0 ret end
    c-name g_run_example @ matches-any?
end

#new-case [*, src | srcn] -> [* | c]
# The case of a source file (_case_from_source).
word new-case
    with s sn in
        Case.size alloc dup Case.size memzero
        with c in
            c @ s @ Case.src! c @ sn @ Case.src_len!
            c @ read-meta
            s @ sn @ g_docdir @ g_docdirn @ under? c @ swap Case.doc!
            c @ Case.doc@ if
                "docs/" s @ sn @ stem s+
            else
                s @ sn @ g_root @ g_rootn @ under? if
                    s @ g_rootn @ + 1 + sn @ g_rootn @ - 1 -
                else s @ sn @ end
                2dup ".sl" ends? if 3 - end sdup
            end
            c @ swap Case.name_len! c @ swap Case.name!
            s @ sn @ g_examples @ g_examplesn @ under? c @ Case.doc@ or c @ swap Case.example!
            c @ Case.example@ if
                c @ run-example? not if
                    c @ 1 Case.conly!
                    0 c @ Case.cargs@ strlist_count for
                        c @ Case.cargs@ c @ Case.cargs@ strlist_count r@ - strlist_get "--check" streq if drop 1 end
                    end
                    not if c @ Case.cargs@ "--check" strlist_push c @ swap Case.cargs! end
                else
                    c @ ".expected" c-file exists not c @ ".stderr" c-file exists not and
                    c @ Case.outre_len@ 0 < and c @ Case.errre_len@ 0 < and if c @ 1 Case.smoke! end
                end
            end
            c @
        end
    end
end

#discover [*] -> [*]
# Finds the cases, in test.py's order, into g_cases.
word discover
    strlist_new
    g_tests @ g_testsn @ dir? if
        g_tests @ g_testsn @ ".sl" 0 walk
        with sl in
            strlist_new g_tests @ g_testsn @ ".sl" 1 walk
            with nested in
                nested @ strlist_count for
                    nested @ nested @ strlist_count r@ - strlist_get
                    with p pn in
                        p @ pn @ dirname g_tests @ g_testsn @ streq not
                        p @ pn @ "/import_helpers/" has? not and
                        p @ pn @ "/__pycache__/" has? not and if
                            sl @ p @ pn @ strlist_push sl swap !
                        end
                    end
                end
            end
            sl @
        end
    end
    g_no_examples @ not if
        g_examples @ g_examplesn @ ".sl" 1 walk
        doc-cases
    end
    with sl in
        strlist_new extra-defaults g_extra @ strlist_count for
            g_extra @ g_extra @ strlist_count r@ - strlist_get strlist_push
        end
        with extra in
        extra @ strlist_count for
            extra @ extra @ strlist_count r@ - strlist_get resolve
            2dup dir? if
                with p pn in sl @ p @ pn @ ".sl" 1 walk sl swap ! end
            else
                sl @ -rot strlist_push sl swap !
            end
        end
        end
        64 arr_new strlist_new
        with cases seen in
            sl @ strlist_count for
                sl @ sl @ strlist_count r@ - strlist_get realpath if
                    with p pn in
                        0 seen @ strlist_count for
                            seen @ seen @ strlist_count r@ - strlist_get p @ pn @ streq if drop 1 end
                        end
                        not if
                            seen @ p @ pn @ strlist_push seen swap !
                            cases @ p @ pn @ new-case arr_push cases swap !
                        end
                    end
                else 2drop end
            end
            cases @ g_cases swap !
        end
    end
    # by name (insertion sort, stable)
    1
    with i in
        while i @ g_cases @ arr_len < do
            i @
            with j in
                while
                    j @ 0 > if
                        g_cases @ j @ dyn_arr_get c-name g_cases @ j @ 1 - dyn_arr_get c-name strcmp 0 <
                    else 0 end
                do
                    g_cases @ arr_data j @ 8 * +
                    with q in q @ @ q @ 8 - @ q @ swap ! q @ 8 - swap ! end
                    j @ 1 - j swap !
                end
            end
            i @ 1 + i swap !
        end
    end
end

# ---------------------------------------------------------------------------
#  Running programs
# ---------------------------------------------------------------------------

struct Proc
    field code 8
    field out 8
    field out_len 8
    field err 8
    field err_len 8
    field timed_out 8
end

#p-out [* | p] -> [*, addr | len]
word p-out dup Proc.out@ swap Proc.out_len@ end

#p-err [* | p] -> [*, addr | len]
word p-err dup Proc.err@ swap Proc.err_len@ end

#new-proc [*, code, out, outn, err | errn] -> [* | p]
# A result made up (of a step that did not run a program, or ran one whose
# output was changed).
word new-proc
    with code o on e en in
        Proc.size alloc dup Proc.size memzero
        dup code @ Proc.code!
        dup o @ Proc.out! dup on @ Proc.out_len!
        dup e @ Proc.err! dup en @ Proc.err_len!
    end
end

#env-get [*, env, name | namen] -> [*, addr, len | found]
# A variable of an environment list ("NAME=value" strings).
word env-get
    with e k kn in
        0 0 0
        e @ strlist_count for
            e @ e @ strlist_count r@ - strlist_get
            with a n in
                n @ kn @ > if
                    a @ kn @ k @ kn @ streq a @ kn @ + c@ '=' == and if
                        drop 2drop a @ kn @ + 1 + n @ kn @ - 1 - 1
                    end
                end
            end
        end
    end
end

#env-set [*, env, name, namen, value | valuen] -> [* | env]
# A copy of the environment list with the variable set.
word env-set
    with e k kn v vn in
        strlist_new
        e @ strlist_count for
            e @ e @ strlist_count r@ - strlist_get
            with a n in
                n @ kn @ > if a @ kn @ k @ kn @ streq a @ kn @ + c@ '=' == and else 0 end
                not if a @ n @ strlist_push end
            end
        end
        k @ kn @ "=" v @ vn @ s+3 strlist_push
    end
end

#which [*, name | namen] -> [*, addr, len | found]
# The program's path: the name itself when it has a "/", else the first
# file of that name in the directories of PATH.
word which
    with p pn in
        p @ pn @ "/" has? if p @ pn @ 1 ret end
        g_base_env @ "PATH" env-get not if 2drop 0 0 0 ret end
        ':' split_char
        with dirs in
            0 0 0
            dirs @ strlist_count for
                dirs @ dirs @ strlist_count r@ - strlist_get p @ pn @ join-path
                2dup sdup is_file? 3 pick 0 == and if
                    2swap 2drop rot drop 1
                else
                    2drop
                end
            end
        end
    end
end

#c-array [* | sl] -> [* | addr]
# The strings as a NULL-terminated array of C strings (copies).
word c-array
    with sl in
        sl @ strlist_count 1 + 8 * alloc
        sl @ strlist_count for
            sl @ strlist_count r@ -
            with i in
                dup i @ 8 * + sl @ i @ strlist_get sdup drop !
            end
        end
        dup sl @ strlist_count 8 * + 0 !
    end
end

#quote-arg [*, sb, addr | len] -> [* | sb]
# Appends the argument as a shell would read it (shlex.quote).
word quote-arg
    with sb a n in
        n @ 0 == if sb @ "''" strbuf_append ret end
        1 n @ for
            a @ n @ + r@ - c@
            dup is_alnum? over "@%+=:,./-_" rot indexof 0 >= or nip
            not if drop 0 end
        end
        if sb @ a @ n @ strbuf_append ret end
        sb @ "'" strbuf_append a @ n @ "'" "'\"'\"'" subst strbuf_append "'" strbuf_append
    end
end

#show-cmd [* | argv] -> [*]
# Prints the command (test.py's -v).
word show-cmd
    with argv in
        256 strbuf_new
        g_color @ if "\e[94m[CMD]\e[0m" else "[CMD]" end strbuf_append
        argv @ strlist_count for
            32 strbuf_append_char argv @ argv @ strlist_count r@ - strlist_get quote-arg
        end
        10 strbuf_append_char
        dup strbuf_str write_buf strbuf_free
    end
end

#strerror [* | errno] -> [*, addr | len]
# The message Python gives for an errno.
word strerror
    dup 2 == if drop "No such file or directory" ret end
    dup 13 == if drop "Permission denied" ret end
    dup 8 == if drop "Exec format error" ret end
    dup 20 == if drop "Not a directory" ret end
    "[Errno " rot int>s "]" s+3
end

#pipe [*] -> [*, read_fd | write_fd]
# A pipe, closed on exec.
word pipe
    16 alloc dup 0x80000 syscall.pipe2 drop
    @ dup 0xffffffff band swap 32 shr
end

#read-into [*, sb | fd] -> [*, sb | n]
# Reads what the descriptor has (up to 64 KiB) onto the buffer.
word read-into
    with sb fd in
        sb @ 65536 strbuf_reserve drop
        fd @ sb @ strbuf_data@ sb @ strbuf_len@ + 65536 syscall.read
        dup 0 > if sb @ 8 + over sb @ strbuf_len@ + ! end
        sb @ swap
    end
end

#poll-entry [*, addr | fd] -> [*]
# Writes a struct pollfd waiting for input on fd (-1: none).
word poll-entry
    0xffffffff band 4294967296 bor !
end

#revents [* | addr] -> [* | revents]
# The events a struct pollfd reports.
word revents @ 48 shr 0xffff band end

#run [*, argv, env, in, inn | timeout_ms] -> [* | proc]
# Runs the command (argv: a string list, the program found in PATH; env: a
# list of "NAME=value") in the root, with the input (inn -1: /dev/null),
# killed after timeout_ms (-1: never): its exit status (-SIG for a signal,
# 124 when it was killed for time, 127 when it could not start), stdout
# and stderr.
word run
    with argv env inp inn tmo in
        g_verbose @ if argv @ show-cmd end
        argv @ 0 strlist_get which not if
            2drop 127 "" "<cannot run " argv @ 0 strlist_get ": No such file or directory>" s+3 new-proc ret
        end
        sdup drop pipe pipe pipe 0 0
        with path outr outw errr errw failr failw infd pid in
            inn @ 0 < if
                "/dev/null" drop 0x80000 0 syscall.open infd swap !
            else
                inn @ 60000 < if
                    pipe swap infd swap !
                    dup inp @ inn @ syscall.write drop syscall.close drop
                else
                    "l2test-in" drop 1 syscall.memfd_create infd swap !
                    infd @ inp @ inn @ syscall.write drop
                    infd @ 0 0 syscall.lseek drop
                end
            end
            argv @ c-array env @ c-array
            with cargv cenv in
                syscall.fork pid swap !
                pid @ 0 == if
                    infd @ 0 syscall.dup2 drop
                    outw @ 1 syscall.dup2 drop
                    errw @ 2 syscall.dup2 drop
                    path @ cargv @ cenv @ syscall.execve
                    8 alloc dup rot ! failw @ swap 8 syscall.write drop
                    127 syscall.exit_group drop
                end
            end
            infd @ syscall.close drop outw @ syscall.close drop
            errw @ syscall.close drop failw @ syscall.close drop
            8 alloc
            with fb in
                failr @ fb @ 8 syscall.read 8 == if
                    failr @ syscall.close drop outr @ syscall.close drop errr @ syscall.close drop
                    pid @ 0 0 0 syscall.wait4 drop
                    127 "" "<cannot run " argv @ 0 strlist_get ": " s+3
                    fb @ @ neg strerror ">" s+ s+ new-proc ret
                end
            end
            failr @ syscall.close drop
            pid @ 0 syscall.pidfd_open
            4096 strbuf_new 1024 strbuf_new 24 alloc 0 0
            tmo @ 0 < if -1 else monotonic_ns tmo @ 1000000 * + end
            with pfd ob eb fds exited killed deadline in
                begin
                    outr @ 0 < errr @ 0 < and exited @ and if break end
                    fds @ outr @ poll-entry
                    fds @ 8 + errr @ poll-entry
                    fds @ 16 + exited @ if -1 else pfd @ end poll-entry
                    fds @ 3
                    exited @ if 100 else
                        deadline @ 0 < if -1 else deadline @ monotonic_ns - 999999 + 1000000 / 0 max end
                    end
                    syscall.poll
                    dup -4 == if drop continue end
                    0 == if
                        exited @ if break end
                        pid @ 9 syscall.kill drop
                        1 killed swap ! 1 exited swap !
                        break
                    end
                    fds @ revents if
                        ob @ outr @ read-into nip 0 <= if outr @ syscall.close drop -1 outr swap ! end
                    end
                    fds @ 8 + revents if
                        eb @ errr @ read-into nip 0 <= if errr @ syscall.close drop -1 errr swap ! end
                    end
                    fds @ 16 + revents if 1 exited swap ! end
                again
                pfd @ syscall.close drop
                outr @ 0 >= if outr @ syscall.close drop end
                errr @ 0 >= if errr @ syscall.close drop end
                8 alloc
                with st in
                    pid @ st @ 0 0 syscall.wait4 drop
                    st @ @ 0xffff band
                    dup 0x7f band 0 == if 8 shr 0xff band else 0x7f band neg end
                end
                killed @ if
                    drop 124
                    eb @ strbuf_len@ 0 > if
                        eb @ strbuf_str + 1 - c@ 10 != if eb @ 10 strbuf_append_char drop end
                    end
                    eb @ "<timed out after " strbuf_append tmo @ 1000 / strbuf_append_int "." strbuf_append
                    tmo @ 1000 % dup 0 == if drop "0" strbuf_append else
                        dup 100 % 0 == if 100 / strbuf_append_int else
                        dup 10 % 0 == if 10 / dup 10 < if "0" strbuf_append end strbuf_append_int else
                        dup 100 < if "0" strbuf_append end dup 10 < if "0" strbuf_append end strbuf_append_int
                        end end
                    end
                    "s>" strbuf_append drop
                end
                ob @ strbuf_detach eb @ strbuf_detach new-proc
            end
        end
    end
end

#format-proc [* | p] -> [*, addr | len]
# _format_process_output: the outputs, stripped, under "stdout:" and
# "stderr:", or "(no output)".
word format-proc
    with p in
        256 strbuf_new
        p @ Proc.out_len@ if "stdout:\n" strbuf_append p @ p-out strip-ws strbuf_append end
        p @ Proc.err_len@ if
            dup strbuf_len@ if "\n\n" strbuf_append end
            "stderr:\n" strbuf_append p @ p-err strip-ws strbuf_append
        end
        dup strbuf_len@ 0 == if "(no output)" strbuf_append end
        strbuf_detach
    end
end

# ---------------------------------------------------------------------------
#  Comparing outputs
# ---------------------------------------------------------------------------

# The note and details of the last check (details: length -1 for none).
global g_note
global g_noten
global g_det
global g_detn

#check [*, note, noten, det | detn] -> [*]
# Sets the last check's note and details.
word check
    g_detn swap ! g_det swap ! g_noten swap ! g_note swap !
end

#passed [*] -> [* | status]
word passed "" 0 -1 check ST_PASSED end

#rstrip-ws [*, addr | len] -> [*, addr | len]
# The string without white space at its end.
word rstrip-ws
    while dup 0 > if 2dup + 1 - c@ ws? else 0 end do 1 - end
end

#op@ [*, ops, i | field] -> [* | x]
# Field 0 (the kind: 0 a line of both, 1 only of a, 2 only of b), 1 (the
# line of a) or 2 (of b) of edit i.
word op@
    with o i f in o @ i @ 3 * f @ + dyn_arr_get end
end

#lcs [*, a, b, i | j] -> [* | n]
# Entry (i, j) of the table of longest common subsequences.
word lcs
    with t m i j in
        t @ i @ m @ 1 + * j @ + 8 * + @
    end
end

#lcs-diff [*, sb, a, b | t] -> [* | sb]
# Appends a unified diff of the lists of lines a and b (3 lines of context;
# t: the table of longest common subsequences of their tails, or 0 to treat
# every line as changed).
word lcs-diff
    with sb a b t in
        a @ strlist_count b @ strlist_count 64 arr_new 0 0
        with n m ops i j in
            while i @ n @ < j @ m @ < or do
                i @ n @ < j @ m @ < and t @ and if
                    a @ i @ strlist_get b @ j @ strlist_get streq
                else 0 end
                if
                    ops @ 0 arr_push i @ arr_push j @ arr_push ops swap !
                    i @ 1 + i swap ! j @ 1 + j swap !
                else
                    j @ m @ >= if 1 else
                        i @ n @ < if
                            t @ 0 == if 1 else
                                t @ m @ i @ 1 + j @ lcs t @ m @ i @ j @ 1 + lcs >=
                            end
                        else 0 end
                    end
                    if
                        ops @ 1 arr_push i @ arr_push j @ arr_push ops swap ! i @ 1 + i swap !
                    else
                        ops @ 2 arr_push i @ arr_push j @ arr_push ops swap ! j @ 1 + j swap !
                    end
                end
            end
            ops @ arr_len 3 / 0
            with k p in
                begin
                    while p @ k @ < if ops @ p @ 0 op@ 0 == else 0 end do p @ 1 + p swap ! end
                    p @ k @ >= if break end
                    p @ 3 - 0 max p @
                    with hs he in
                        begin
                            while he @ k @ < if ops @ he @ 0 op@ 0 != else 0 end do he @ 1 + he swap ! end
                            he @
                            with q in
                                while q @ k @ < if ops @ q @ 0 op@ 0 == else 0 end do q @ 1 + q swap ! end
                                q @ k @ < q @ he @ - 6 <= and if q @ he swap ! 1 else 0 end
                            end
                            not if break end
                        again
                        he @ 3 + k @ min he swap !
                        0 0
                        with la lb in
                            he @ hs @ - for
                                ops @ he @ r@ - 0 op@
                                dup 2 != if la @ 1 + la swap ! end
                                1 != if lb @ 1 + lb swap ! end
                            end
                            sb @ "@@ -" strbuf_append
                            ops @ hs @ 1 op@ la @ unified-range
                            " +" strbuf_append
                            ops @ hs @ 2 op@ lb @ unified-range
                            " @@\n" strbuf_append drop
                        end
                        he @ hs @ - for
                            he @ r@ -
                            with q in
                                ops @ q @ 0 op@
                                dup 0 == if drop sb @ " " strbuf_append a @ ops @ q @ 1 op@ strlist_get sb-line drop else
                                1 == if sb @ "-" strbuf_append a @ ops @ q @ 1 op@ strlist_get sb-line drop
                                else sb @ "+" strbuf_append b @ ops @ q @ 2 op@ strlist_get sb-line drop end end
                            end
                        end
                        he @ p swap !
                    end
                again
            end
        end
        sb @
    end
end

#unified-range [*, sb, start | len] -> [* | sb]
# Appends a hunk's range as difflib writes it.
word unified-range
    with sb s l in
        l @ 1 == if sb @ s @ 1 + strbuf_append_int ret end
        sb @ l @ 0 == if s @ else s @ 1 + end strbuf_append_int
        "," strbuf_append l @ strbuf_append_int
    end
end

#lcs-table [*, a | b] -> [* | t]
# The table of longest common subsequences of the tails of two lists of
# lines, or 0 when it would be too large.
word lcs-table
    with a b in
        a @ strlist_count b @ strlist_count
        with n m in
            n @ 1 + m @ 1 + * dup 4000000 > if drop 0 ret end
            8 * alloc
            with t in
                n @ 1 + for
                    r@ 1 -
                    with i in
                        m @ 1 + for
                            r@ 1 -
                            with j in
                                t @ i @ m @ 1 + * j @ + 8 * +
                                i @ n @ == j @ m @ == or if 0 else
                                    a @ i @ strlist_get b @ j @ strlist_get streq if
                                        t @ m @ i @ 1 + j @ 1 + lcs 1 +
                                    else
                                        t @ m @ i @ 1 + j @ lcs t @ m @ i @ j @ 1 + lcs max
                                    end
                                end
                                !
                            end
                        end
                    end
                end
                t @
            end
        end
    end
end

#diff-text [*, exp, expn, act, actn, label | labeln] -> [*, addr | len]
# A unified diff of the expected and the actual text, or "" when they have
# the same lines.
word diff-text
    with e en x xn l ln in
        e @ en @ lines x @ xn @ lines
        with a b in
            a @ strlist_count b @ strlist_count == if
                1 a @ strlist_count for
                    a @ a @ strlist_count r@ - strlist_get b @ b @ strlist_count r@ - strlist_get streq not if drop 0 end
                end
                if "" ret end
            end
            512 strbuf_new
            "--- " strbuf_append l @ ln @ strbuf_append " (expected)\n+++ " strbuf_append
            l @ ln @ strbuf_append " (actual)\n" strbuf_append
            a @ b @ a @ b @ lcs-table lcs-diff strbuf_detach
        end
    end
end

#sort-lines [*, addr | len] -> [*, addr | len]
# A new string: the lines sorted (a final newline kept).
word sort-lines
    with t tn in
        t @ tn @ lines
        with sl in
            sl @ strlist_count 0 == if t @ tn @ sdup ret end
            1
            with i in
                while i @ sl @ strlist_count < do
                    i @
                    with j in
                        while j @ 0 > if sl @ j @ strlist_get sl @ j @ 1 - strlist_get strcmp 0 < else 0 end do
                            sl @ arr_data j @ 16 * +
                            with p in
                                p @ @ p @ 8 + @ p @ 16 - @ p @ 8 - @
                                p @ 8 + swap ! p @ swap ! p @ 8 - swap ! p @ 16 - swap !
                            end
                            j @ 1 - j swap !
                        end
                    end
                    i @ 1 + i swap !
                end
            end
            sl @ "\n" join
            t @ tn @ "\n" ends? if "\n" s+ end
        end
    end
end

#mask-build [*, c, addr | len] -> [*, addr | len]
# _mask_build_path: the build directory as <build>, other paths of the
# program as <build>/NAME.
word mask-build
    with c t tn in
        t @ tn @ g_build @ g_buildn @ "<build>" subst
        "/\\S*/build/" c @ c-stub s+ 0 regex_compile
        with re in
            re @ -rot "<build>/" c @ c-stub s+ regex_replace
            re @ regex_free
        end
    end
end

#re-sub [*, text, textn, pat, patn, flags, repl | repln] -> [*, addr | len]
# A new string: every match of the pattern replaced (regex_replace).
word re-sub
    with t tn p pn f r rn in
        p @ pn @ f @ regex_compile
        dup t @ tn @ r @ rn @ regex_replace rot regex_free
    end
end

#normalize-output [*, c, label, labeln, text | textn] -> [*, addr | len]
# _normalize_case_output.
word normalize-output
    with c l ln t tn in
        t @ tn @
        g_build_default @ not g_build_reln @ 0 > and if
            "./" g_build_rel @ g_build_reln @ "/" s+3 "./build/" subst
        end
        c @ c-stub "nob_test" streq l @ ln @ "stdout" streq and if sort-lines ret end
        c @ c-stub "ct_test" streq l @ ln @ "compile" streq and if
            c @ -rot mask-build
            "^\\[info\\] built <build>/ct_test\\n?" REGEX_MULTILINE "" re-sub
            "^\\[info\\] <build>/ct_test is up to date\\n?" REGEX_MULTILINE "" re-sub
            "^\\[info\\] skipped artifact generation \\(--no-artifact\\)\\n?" REGEX_MULTILINE "" re-sub
            ret
        end
        l @ ln @ "compile" streq if
            "^(\\[ctvm\\]   .*?)0x[0-9a-f]+" REGEX_MULTILINE "\\g<1>0x<addr>" re-sub
            c @ c-src dirname "/" s+ "" subst
            g_root @ g_rootn @ "/" s+ "" subst
        end
    end
end

#write-file [*, path, pathn, text | textn] -> [*]
word write-file spit end

#ct-mode? [* | c] -> [* | flag]
# Whether main runs at compile time for the case (--ct-run-main, --script
# or --leak-check).
word ct-mode?
    dup ctrm? over script-mode? or swap leak-mode? or
end

#compare [*, c, label, labeln, path, pathn, actual, actualn, create | ignore] -> [* | status]
# _compare_stream: the actual text against the expectation file (created
# or updated with --update).
word compare
    with c l ln p pn x xn create ignore in
        x @ xn @ crlf>lf c @ -rot l @ ln @ 2swap normalize-output
        with ax axn in
            ax @ axn @ rstrip-nl
            with ac acn in
                p @ pn @ exists not if
                    ignore @ if passed ret end
                    g_update @ create @ and if
                        p @ pn @ ax @ axn @ write-file
                        "created " p @ pn @ basename s+ 0 -1 check ST_UPDATED ret
                    end
                    "missing expectation " p @ pn @ basename s+
                    ax @ axn @ axn @ 0 == if drop -1 end check ST_FAILED ret
                end
                p @ pn @ slurp drop crlf>lf c @ -rot l @ ln @ 2swap normalize-output
                with ex exn in
                    ex @ exn @ rstrip-nl ac @ acn @ streq if passed ret end
                    l @ ln @ "compile" streq c @ ct-mode? and if
                        ex @ exn @ rstrip-nl dup 0 > if
                            ac @ acn @ 2swap ends? if passed ret end
                        else 2drop end
                    end
                    g_update @ create @ and if
                        p @ pn @ ax @ axn @ write-file
                        "updated " p @ pn @ basename s+ 0 -1 check ST_UPDATED ret
                    end
                    l @ ln @ " mismatch" s+
                    ex @ exn @ ax @ axn @ l @ ln @ diff-text
                    dup 0 == if
                        2drop "expected:\n" ex @ exn @ "\nactual:\n" s+3 ax @ axn @ s+
                    end
                    check ST_FAILED
                end
            end
        end
    end
end

#check-regex [*, label, labeln, pat, patn, text | textn] -> [* | status]
# _check_regex_stream.
word check-regex
    with l ln p pn t tn in
        t @ tn @ crlf>lf
        with x xn in
            x @ xn @ p @ pn @ REGEX_MULTILINE re-search? if passed ret end
            l @ ln @ " regex mismatch" s+
            256 strbuf_new "pattern: '" strbuf_append p @ pn @ strbuf_append "'\nactual " strbuf_append
            l @ ln @ strbuf_append ":\n" strbuf_append
            xn @ if x @ xn @ else "(empty)" end strbuf_append
            strbuf_detach rstrip-nl check ST_FAILED
        end
    end
end

# ---------------------------------------------------------------------------
#  Assembly checks
# ---------------------------------------------------------------------------

#asm-hits [*, c, file | filen] -> [*, matched, missing | ok]
# The patterns of the file (one a line, "re:" a regular expression, "#" a
# comment) found and not found in the case's generated assembly.
word asm-hits
    with c f fn in
        g_build @ g_buildn @ c @ c-stub ".asm" s+ join-path
        2dup exists not if
            basename "missing generated asm file " 2swap s+ 0 -1 check
            0 0 0 ret
        end
        slurp drop
        with asm asmn in
            f @ fn @ slurp drop lines strlist_new strlist_new
            with pats hit miss in
                pats @ strlist_count for
                    pats @ pats @ strlist_count r@ - strlist_get strip-ws
                    with q qn in
                        qn @ 0 > if q @ c@ '#' != else 0 end if
                            q @ qn @ "re:" starts? if
                                asm @ asmn @ q @ 3 + qn @ 3 - REGEX_MULTILINE re-search?
                            else
                                asm @ asmn @ q @ qn @ has?
                            end
                            if hit @ q @ qn @ strlist_push hit swap !
                            else miss @ q @ qn @ strlist_push miss swap ! end
                        end
                    end
                end
                hit @ miss @ 1
            end
        end
    end
end

#bullets [*, sb | sl] -> [* | sb]
# Appends "- ITEM" lines.
word bullets
    with sb sl in
        sl @ strlist_count for
            sb @ "\n- " strbuf_append sl @ sl @ strlist_count r@ - strlist_get strbuf_append drop
        end
        sb @
    end
end

#check-asm-forbid [* | c] -> [* | status]
word check-asm-forbid
    with c in
        c @ ".asm.forbid" c-file
        2dup exists not if 2drop passed ret end
        c @ -rot asm-hits not if 2drop ST_FAILED ret end
        drop
        dup strlist_count 0 == if drop passed ret end
        "assembly contains forbidden patterns"
        256 strbuf_new "forbidden asm pattern(s) matched:" strbuf_append rot bullets strbuf_detach
        check ST_FAILED
    end
end

#check-asm-require [* | c] -> [* | status]
word check-asm-require
    with c in
        c @ ".asm.require" c-file
        2dup exists not if 2drop passed ret end
        c @ -rot asm-hits not if 2drop ST_FAILED ret end
        nip
        dup strlist_count 0 == if drop passed ret end
        "assembly lacks required patterns"
        256 strbuf_new "required asm pattern(s) not found:" strbuf_append rot bullets strbuf_detach
        check ST_FAILED
    end
end

#word-label [*, name | namen] -> [*, addr | len]
# A word's assembly label (the compilers' sanitize_label).
word word-label
    with a n in
        n @ 8 + strbuf_new "w_" strbuf_append
        n @ 0 > if a @ c@ '0' >= a @ c@ '9' <= and if '_' strbuf_append_char end end
        n @ for
            a @ n @ + r@ - c@
            dup is_alnum? over '_' == or over 128 < and if
                strbuf_append_char
            else
                swap '_' strbuf_append_char swap
                dup 4 shr dup 10 < if '0' else 87 end + rot swap strbuf_append_char swap
                15 band dup 10 < if '0' else 87 end + strbuf_append_char
            end
        end
        n @ 0 == if "anon" strbuf_append end
        strbuf_detach
    end
end

#golden-asm [*, asm, asmn, src | srcn] -> [*, addr | len]
# golden_word_asm: the assembly of the words the source defines, branch and
# data labels numbered in order of appearance.
word golden-asm
    with asm asmn s sn in
        strlist_new
        "(?m)^\\s*(?:inline\\s+)?(?:word|:asm)\\s+(\\S+)" 0 regex_compile 0
        with wanted re pos in
            while re @ s @ sn @ pos @ regex_search_from do
                re @ 0 regex_group nip pos swap !
                wanted @ re @ s @ 1 group word-label strlist_push wanted swap !
            end
            re @ regex_free
            asm @ asmn @ lines strlist_new 0
            with ls out keep in
                ls @ strlist_count for
                    ls @ ls @ strlist_count r@ - strlist_get
                    with l ln in
                        ln @ 0 > if l @ c@ ws? not else 0 end if
                            l @ ln @ strip-ws nip 0 > l @ ln @ rstrip-ws ":" ends? and if
                                l @ ln @ ":" 0 sfind l @ swap
                                with h hn in
                                    h @ hn @ "w_" starts? if
                                        0 wanted @ strlist_count for
                                            wanted @ wanted @ strlist_count r@ - strlist_get h @ hn @ streq if drop 1 end
                                        end
                                        keep swap !
                                    else
                                        h @ hn @ "L_" starts? h @ hn @ "." starts? or not if 0 keep swap ! end
                                    end
                                end
                            else
                                0 keep swap !
                            end
                        end
                        keep @ if out @ l @ ln @ rstrip-ws strlist_push out swap ! end
                    end
                end
                # renumber
                "\\b(L_[A-Za-z_]*?|str|flt)_(\\d+)\\b" 0 regex_compile
                strlist_new 64 arr_new 1024 strbuf_new
                with rn keys counts sb in
                    out @ strlist_count for
                        out @ out @ strlist_count r@ - strlist_get 0
                        with l ln at in
                            while rn @ l @ ln @ at @ regex_search_from do
                                rn @ 0 regex_group
                                with ms me in
                                    sb @ l @ at @ + ms @ at @ - strbuf_append drop
                                    rn @ l @ 1 group rn @ l @ 2 group
                                    with g1 g1n g2 g2n in
                                        g1 @ g1n @ " " g2 @ g2n @ s+3
                                        with key keyn in
                                            -1 keys @ strlist_count for
                                                keys @ keys @ strlist_count r@ - strlist_get key @ keyn @ streq if
                                                    drop keys @ strlist_count r@ -
                                                end
                                            end
                                            dup 0 < if
                                                drop
                                                0 keys @ strlist_count for
                                                    keys @ keys @ strlist_count r@ - strlist_get
                                                    g1 @ g1n @ starts? if
                                                        keys @ keys @ strlist_count r@ - strlist_get drop g1n @ + c@ 32 == if 1 + end
                                                    end
                                                end
                                                keys @ key @ keyn @ strlist_push keys swap !
                                                counts @ over arr_push counts swap !
                                            else
                                                counts @ swap dyn_arr_get
                                            end
                                            sb @ g1 @ g1n @ strbuf_append "_" strbuf_append swap strbuf_append_int drop
                                        end
                                    end
                                    me @ at swap !
                                end
                            end
                            sb @ l @ at @ + ln @ at @ - strbuf_append 10 strbuf_append_char drop
                        end
                    end
                    rn @ regex_free
                    sb @ strbuf_detach
                end
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Modes
# ---------------------------------------------------------------------------

#vm-forced? [* | leak] -> [* | flag]
# Whether main is interpreted rather than run as native code: another
# compiler than main.py (except for --leak-check), or L2_CT_RUN_VM.
word vm-forced?
    g_compiler @ 0 != swap not and if 1 else g_vm_env @ end
end

#script-mode? [* | c] -> [* | flag]
word script-mode?
    with c in
        g_script @ not if 0 ret end
        c @ Case.native@ 0 vm-forced? and if 0 ret end
        c @ Case.ext_len@ 0 != c @ Case.ctrm@ 0 == or if 0 ret end
        c @ Case.xcerr@ c @ Case.conly@ or not
    end
end

#ctrm? [* | c] -> [* | flag]
# Whether the case's main runs at compile time under --ct-run-main.
word ctrm?
    with c in
        c @ Case.native@ 0 vm-forced? and if 0 ret end
        c @ Case.ctrm@ 0 >= if g_ctrm @ c @ Case.ctrm@ and ret end
        g_ctrm @ not if 0 ret end
        c @ Case.xcerr@ not
    end
end

#runtime-args [* | c] -> [* | sl]
# The program's arguments: "args", or the .args file split as a shell
# would split it.
word runtime-args
    dup Case.args@ dup if nip ret end drop
    ".args" c-file slurp not if 2drop strlist_new ret end
    strlist_new 256 strbuf_new 0 0 0
    with a n sl sb i quote any in
        while i @ n @ < do
            a @ i @ + c@
            with ch in
                quote @ if
                    ch @ quote @ == if 0 quote swap ! else
                        ch @ '\\' == quote @ '"' == and i @ 1 + n @ < and if
                            i @ 1 + i swap ! sb @ a @ i @ + c@ strbuf_append_char drop
                        else sb @ ch @ strbuf_append_char drop end
                    end
                else
                    ch @ ws? if
                        any @ if sl @ sb @ strbuf_str sdup strlist_push sl swap ! sb @ strbuf_reset drop 0 any swap ! end
                    else
                        1 any swap !
                        ch @ '\'' == ch @ '"' == or if ch @ quote swap ! else
                            ch @ '\\' == i @ 1 + n @ < and if
                                i @ 1 + i swap ! sb @ a @ i @ + c@ strbuf_append_char drop
                            else sb @ ch @ strbuf_append_char drop end
                        end
                    end
                end
            end
            i @ 1 + i swap !
        end
        any @ if sl @ sb @ strbuf_str sdup strlist_push sl swap ! end
        sl @
    end
end

#leak-mode? [* | c] -> [* | flag]
word leak-mode?
    with c in
        g_leak @ not if 0 ret end
        c @ Case.native@ 1 vm-forced? and if 0 ret end
        c @ Case.ext_len@ 0 != c @ Case.ctrm@ 0 == or if 0 ret end
        c @ Case.conly@ c @ Case.xcerr@ or if 0 ret end
        c @ Case.xexit@ 0 != if 0 ret end
        c @ runtime-args strlist_count 0 ==
    end
end

#stdin-data [* | c] -> [*, addr | len]
# The program's input ("stdin", or the .stdin file), or 0 -1.
word stdin-data
    dup Case.stdin_len@ 0 >= if dup Case.stdin@ swap Case.stdin_len@ ret end
    ".stdin" c-file slurp not if 2drop 0 -1 end
end

#case-env [* | c] -> [* | env]
# The environment of the case's commands: this program's, the case's
# "env", and L2_KEYSTONE_PATH when it is not set and keystone was found.
word case-env
    with c in
        g_base_env @
        c @ Case.env@ strlist_count 2 / for
            c @ Case.env@ strlist_count 2 / r@ - 2 *
            with i in
                c @ Case.env@ i @ strlist_get c @ Case.env@ i @ 1 + strlist_get env-set
            end
        end
        dup "L2_KEYSTONE_PATH" env-get nip nip not g_ks @ and if
            "L2_KEYSTONE_PATH" g_ks @ g_ksn @ env-set
        end
    end
end

#collect-output [* | p] -> [*, addr | len]
# _collect_compile_output: stdout, then stderr on a line of its own.
word collect-output
    with p in
        p @ p-out p @ Proc.err_len@ if
            dup 0 > if 2dup + 1 - c@ 10 != if "\n" s+ end end
            p @ p-err s+
        end
    end
end

#strs-push [*, sl | other] -> [* | sl]
# Appends the strings of another list.
word strs-push
    with sl o in
        o @ strlist_count for
            sl @ o @ o @ strlist_count r@ - strlist_get strlist_push sl swap !
        end
        sl @
    end
end

# ---------------------------------------------------------------------------
#  Building and running a case
# ---------------------------------------------------------------------------

#compile [*, c, libs, src | srcn] -> [* | proc]
# Runs the compiler on the case (_compile).
word compile
    with c libs s sn in
        strlist_new
        g_compiler @ if
            g_compiler @ g_compilern @ strlist_push
        else
            g_python @ g_pythonn @ strlist_push g_root @ g_rootn @ "main.py" join-path strlist_push
        end
        s @ sn @ strlist_push "-o" strlist_push c @ c-binary strlist_push "--no-cache" strlist_push
        g_build_default @ not if "--temp-dir" strlist_push g_build @ g_buildn @ strlist_push end
        c @ Case.libs@ strlist_count for
            "-l" strlist_push c @ Case.libs@ c @ Case.libs@ strlist_count r@ - strlist_get strlist_push
        end
        libs @ strlist_count for
            "-l" strlist_push libs @ libs @ strlist_count r@ - strlist_get strlist_push
        end
        c @ Case.cargs@ strs-push
        g_flags @ strs-push
        c @ Case.events@ strlist_count if
            "--events-stream" strlist_push
            g_build @ g_buildn @ c @ c-stub ".events.jsonl" s+ join-path strlist_push
        end
        c @ leak-mode? if "--leak-check" strlist_push else
            c @ script-mode? if "--ct-run-main" strlist_push "--no-artifact" strlist_push else
                c @ ctrm? c @ Case.conly@ not and if "--ct-run-main" strlist_push end
            end
        end
        c @ ct-mode?
        with cmd ct in
            ct @ if
                c @ runtime-args
                with ra in
                    ra @ strlist_count for
                        cmd @ "--ct-argv" strlist_push
                        ra @ ra @ strlist_count r@ - strlist_get strlist_push cmd swap !
                    end
                end
            end
            cmd @ c @ case-env
            ct @ if c @ stdin-data else 0 -1 end
            -1 run
            with p in
                p @ p-out translate-newlines p @ swap Proc.out_len! p @ swap Proc.out!
                p @ p-err translate-newlines p @ swap Proc.err_len! p @ swap Proc.err!
                p @
            end
        end
    end
end

#runtime-entry [* | c] -> [*, addr | len]
# How the program is named on its command line: ./PATH from the root, or
# its absolute path when it is not under the root.
word runtime-entry
    c-binary
    2dup g_root @ g_rootn @ under? if
        swap g_rootn @ + 1 + swap g_rootn @ - 1 - "./" 2swap s+
    end
end

#c-timeout [* | c] -> [* | ms]
word c-timeout
    Case.tmo@ dup 0 < if drop g_timeout_ms @ end
end

#run-binary [* | c] -> [* | proc]
# Runs the case's program (_run_binary).
word run-binary
    with c in
        strlist_new c @ runtime-entry strlist_push c @ runtime-args strs-push
        c @ case-env c @ stdin-data c @ c-timeout run
    end
end

#find-cc [*] -> [*, addr, len | found]
# A C compiler: cc, gcc or clang.
word find-cc
    "cc" which if 1 ret end 2drop
    "gcc" which if 1 ret end 2drop
    "clang" which
end

#native-libs [* | c] -> [*, libs | ok]
# Builds the case's C fixture (NAME.c next to it) or names libl2 (l2s's,
# build/libl2s.a, as test.py links it): the libraries to link; ok 0 when
# that failed (the note says why).
word native-libs
    with c in
        c @ Case.usel2@ if
            g_root @ g_rootn @ "build/libl2s.a" join-path
            2dup exists not if
                "l2 library missing after build: " 2swap s+ 0 -1 check 0 0 ret
            end
            strlist_new -rot strlist_push "c" strlist_push 1 ret
        end
        c @ ".c" c-file 2dup exists not if 2drop strlist_new 1 ret end
        find-cc not if 2drop 2drop "no C compiler found (expected one of: cc, gcc, clang)" 0 -1 check 0 0 ret end
        "ar" which not if 2drop 2drop 2drop "'ar' is required to build static C fixtures" 0 -1 check 0 0 ret end
        with src srcn cc ccn ar arn in
            g_build @ g_buildn @ c @ c-stub "_fixture.o" s+ join-path
            g_build @ g_buildn @ "lib" c @ c-stub "_fixture.a" s+3 join-path
            with o on lib libn in
                strlist_new cc @ ccn @ strlist_push "-O2" strlist_push "-fno-stack-protector" strlist_push
                "-c" strlist_push src @ srcn @ strlist_push "-o" strlist_push o @ on @ strlist_push
                c @ case-env 0 -1 -1 run
                dup Proc.code@ if
                    format-proc "failed to compile C fixture:\n" 2swap s+ 0 -1 check 0 0 ret
                end
                drop
                strlist_new ar @ arn @ strlist_push "rcs" strlist_push lib @ libn @ strlist_push o @ on @ strlist_push
                c @ case-env 0 -1 -1 run
                dup Proc.code@ if
                    format-proc "failed to archive C fixture:\n" 2swap s+ 0 -1 check 0 0 ret
                end
                drop
                strlist_new lib @ libn @ realpath drop strlist_push 1
            end
        end
    end
end

#doc-fallback [*, c, proc | libs] -> [* | proc]
# _compile_doc_example_fallback: a documentation example of top-level code
# compiled again as the body of a word, or 0.
word doc-fallback
    with c p libs in
        c @ Case.doc@ not if 0 ret end
        p @ p-err "\n" p @ p-out s+3 "top-level literals or word references are not supported yet" has? not if 0 ret end
        c @ c-src slurp drop lines strlist_new 256 strbuf_new
        with ls imps body in
            ls @ strlist_count for
                ls @ ls @ strlist_count r@ - strlist_get
                with l ln in
                    l @ ln @ "^\\s*import\\s+" 0 re-search? if
                        l @ ln @ strip-ws
                        with t tn in
                            0 imps @ strlist_count for
                                imps @ imps @ strlist_count r@ - strlist_get t @ tn @ streq if drop 1 end
                            end
                            not if imps @ t @ tn @ strlist_push imps swap ! end
                        end
                    else
                        l @ ln @ strip-ws nip if body @ "  " strbuf_append l @ ln @ rstrip-ws sb-line drop end
                    end
                end
            end
            body @ strbuf_len@ 0 == if 0 ret end
            256 strbuf_new
            imps @ strlist_count if imps @ "\n" join strbuf_append "\n\n" strbuf_append end
            "word __doc_example_main\n" strbuf_append body @ strbuf_str strbuf_append "end\n" strbuf_append
            c @ ".wrapped.sl" c-file
            with w wn in
                w @ wn @ rot strbuf_detach spit
                c @ libs @ w @ wn @ compile
            end
        end
    end
end

#events-error [* | c] -> [*, addr, len | failed]
# _check_expected_events: which expected events the event stream lacks.
word events-error
    with c in
        c @ Case.events@ strlist_count 0 == if 0 0 0 ret end
        g_build @ g_buildn @ c @ c-stub ".events.jsonl" s+ join-path
        2dup slurp not if
            2drop "event stream was not written: [Errno 2] No such file or directory: '" 2swap "'" s+3 1 ret
        end
        2swap 2drop lines strlist_new 0
        with ls types bad in
            ls @ strlist_count for
                ls @ ls @ strlist_count r@ - strlist_get json_parse
                dup 0 == if drop 1 bad swap ! break end
                dup "type" json_get dup 0 == if drop dup "event" json_get end
                json_str sdup types @ -rot strlist_push types swap !
                json_free
            end
            bad @ if "event stream contains invalid JSON: " json_error s+ 1 ret end
            strlist_new
            with missing in
                c @ Case.events@ strlist_count for
                    c @ Case.events@ c @ Case.events@ strlist_count r@ - strlist_get
                    with e en in
                        0 types @ strlist_count for
                            types @ types @ strlist_count r@ - strlist_get e @ en @ streq if drop 1 end
                        end
                        not if missing @ e @ en @ strlist_push missing swap ! end
                    end
                end
                missing @ strlist_count 0 == if 0 0 0 ret end
                "event stream is missing expected events: " missing @ ", " join s+ 1
            end
        end
    end
end

#run-external [* | c] -> [*, proc | ok]
# Builds the C caller of the case's library and runs it (_run_external_caller).
word run-external
    with c in
        c @ Case.ext@ c @ Case.ext_len@
        over c@ '/' != if c @ c-src dirname 2swap join-path end
        2dup exists not if "external caller not found: " 2swap s+ 0 -1 check 0 0 ret end
        find-cc not if 2drop 2drop "no C compiler found (expected one of: cc, gcc, clang)" 0 -1 check 0 0 ret end
        c @ c-binary-name
        with caller callern cc ccn b bn in
            b @ bn @ ".so" ends? b @ bn @ ".a" ends? or not if
                "external caller requires a library artifact, got " b @ bn @ s+ 0 -1 check 0 0 ret
            end
            b @ bn @ "lib" starts? if b @ 3 + b swap ! bn @ 3 - bn swap ! end
            b @ bn @ path_stem
            g_build @ g_buildn @ c @ c-stub "_caller" s+ join-path
            with ln lnn exe exen in
                strlist_new cc @ ccn @ strlist_push "-O2" strlist_push "-I" strlist_push
                g_build @ g_buildn @ strlist_push caller @ callern @ strlist_push
                "-L" strlist_push g_build @ g_buildn @ strlist_push "-l" ln @ lnn @ s+ strlist_push
                "-Wl,-rpath," g_build @ g_buildn @ s+ strlist_push "-o" strlist_push exe @ exen @ strlist_push
                c @ case-env 0 -1 -1 run
                dup Proc.code@ if
                    format-proc "failed to compile external caller:\n" 2swap s+ 0 -1 check 0 0 ret
                end
                drop
                strlist_new exe @ exen @ strlist_push c @ runtime-args strs-push
                c @ case-env c @ stdin-data c @ c-timeout run
                dup Proc.code@ 124 == if
                    dup p-err "\nexternal caller timed out" s+ 2 pick swap Proc.err_len! over swap Proc.err!
                end
                1
            end
        end
    end
end

#script-stdout [*, addr | len] -> [*, addr | len]
# _script_runtime_stdout: the program's output from the compiler's, without
# the compiler's own notes.
word script-stdout
    with t tn in
        "[info] skipped artifact generation (--no-artifact)"
        with mk mkn in
            t @ tn @ mk @ mkn @ has? not
            t @ tn @ "\\[ctvm\\] (?:mmap|fd) leak check (?:passed|failed):[^\\n]*(?:\\n|$)" 0 re-search? not and if
                t @ tn @ ret
            end
            t @ tn @ lines 256 strbuf_new
            with ls sb in
                ls @ strlist_count for
                    ls @ strlist_count r@ -
                    with i in
                        ls @ i @ strlist_get 2dup strip-ws mk @ mkn @ streq if 2drop else
                            mk @ mkn @ "" subst sb @ -rot strbuf_append drop
                            i @ 1 + ls @ strlist_count < t @ tn @ "\n" ends? or if sb @ 10 strbuf_append_char drop end
                        end
                    end
                end
                sb @ strbuf_detach
                "\\[ctvm\\] (?:mmap|fd) leak check (?:passed|failed):[^\\n]*(?:\\n|$)" 0 "" re-sub
            end
        end
    end
end

#fail [*, c, stage, stagen, msg, msgn, det | detn] -> [*]
# Records a failure.
word fail
    with c sg sgn m mn d dn in c @ ST_FAILED sg @ sgn @ m @ mn @ d @ dn @ c-result end
end

#fail-check [*, c, stage | stagen] -> [*]
# Records the last check's failure.
word fail-check
    g_note @ g_noten @ g_det @ g_detn @ fail
end

#expected-compile-failure [*, c | proc] -> [*]
# _handle_expected_compile_failure.
word expected-compile-failure
    with c p in
        p @ Proc.code@ 0 == if
            c @ "compile" "expected compilation to fail" p @ format-proc fail ret
        end
        c @ "compile" c @ ".compile.expected" c-file
        p @ Proc.err_len@ if p @ p-err else p @ p-out end 1 0 compare
        dup ST_FAILED == if drop c @ "compile" fail-check ret end
        ST_UPDATED == if c @ ST_UPDATED "compile" g_note @ g_noten @ 0 -1 c-result ret end
        c @ ST_PASSED "compile" "expected failure observed" 0 -1 c-result
    end
end

#compile-output-check [*, c | proc] -> [* | status]
# _check_compile_output: the compiler's output against .compile.expected.
word compile-output-check
    with c p in
        c @ ".compile.expected" c-file exists
        with have in
            have @ not g_update @ not and if ST_SKIPPED ret end
            p @ collect-output
            have @ not if
                2dup lines 1
                with ls ok in
                    ls @ strlist_count for
                        ls @ ls @ strlist_count r@ - strlist_get
                        2dup strip-ws nip if "[info] " starts? not if 0 ok swap ! end else 2drop end
                    end
                    ok @ if 2drop ST_SKIPPED ret end
                end
            end
            with o on in c @ "compile" c @ ".compile.expected" c-file o @ on @ 1 0 compare end
        end
    end
end

#run-case [* | c] -> [*]
# Runs the case and records its result (_run_case).
word run-case
    with c in
        c @ Case.merr_len@ if c @ "meta" c @ Case.merr@ c @ Case.merr_len@ 0 -1 fail ret end
        strlist_new
        c @ Case.requires@ strlist_count for
            c @ Case.requires@ c @ Case.requires@ strlist_count r@ - strlist_get
            2dup module? if 2drop else strlist_push end
        end
        dup strlist_count if
            sort-strings ", " join "missing dependency: " 2swap s+
            with m mn in c @ ST_SKIPPED "deps" m @ mn @ 0 -1 c-result end ret
        end
        drop
        c @ Case.skip@ if
            c @ ST_SKIPPED "skip"
            c @ Case.skipwhy_len@ if c @ Case.skipwhy@ c @ Case.skipwhy_len@ else "skipped via metadata" end
            0 -1 c-result ret
        end
        c @ native-libs not if drop c @ "fixture" g_note @ g_noten @ 0 -1 fail ret end
        c @ script-mode? c @ leak-mode? strlist_new
        with libs script leak notes in
            script @ leak @ or
            c @ libs @ c @ c-src compile
            with ctexec p in
                c @ Case.xcerr@ not p @ Proc.code@ 0 != and ctexec @ not and if
                    c @ p @ libs @ doc-fallback dup if
                        dup Proc.code@ 0 == if p swap ! else drop end
                    else drop end
                end
                c @ Case.xcerr@ if c @ p @ expected-compile-failure ret end
                c @ ctrm? p @ Proc.code@ c @ Case.xexit@ == and c @ c-binary exists and
                with ctrun in
                    p @ Proc.code@ 0 != ctexec @ not and ctrun @ not and if
                        c @ "compile" "compiler exited " p @ Proc.code@ int>s s+ p @ format-proc fail ret
                    end
                end
                c @ events-error if with m mn in c @ "events" m @ mn @ 0 -1 fail end ret end 2drop
                ctexec @ not if
                    c @ p @ compile-output-check
                    dup ST_FAILED == if drop c @ "compile" fail-check ret end
                    ST_UPDATED == g_noten @ and if notes @ g_note @ g_noten @ strlist_push notes swap ! end
                    c @ Case.cre_len@ 0 >= if
                        "compile output" c @ Case.cre@ c @ Case.cre_len@ p @ collect-output check-regex
                        ST_FAILED == if c @ "compile" fail-check ret end
                    end
                end
                ctexec @ g_flags @ strlist_count or not if
                    c @ check-asm-forbid ST_FAILED == if c @ "asm" fail-check ret end
                    c @ check-asm-require ST_FAILED == if c @ "asm" fail-check ret end
                end
                c @ ".asm.golden" c-file exists
                ctexec @ g_rstack_env @ or g_flags @ strlist_count or c @ ctrm? or not and if
                    g_build @ g_buildn @ c @ c-stub ".asm" s+ join-path slurp not if 2drop "" end
                    c @ c-src slurp drop golden-asm
                    with g gn in c @ "asm" c @ ".asm.golden" c-file g @ gn @ 1 0 compare end
                    dup ST_FAILED == if drop c @ "asm" fail-check ret end
                    ST_UPDATED == g_noten @ and if notes @ g_note @ g_noten @ strlist_push notes swap ! end
                end
                c @ Case.conly@ if
                    notes @ strlist_count if
                        c @ ST_UPDATED "compile" notes @ "; " join 0 -1 c-result
                    else
                        c @ ST_PASSED "compile" "compile-only" 0 -1 c-result
                    end
                    ret
                end
                c @ Case.ext_len@ if
                    c @ run-external not if drop c @ "external-run" g_note @ g_noten @ 0 -1 fail ret end
                else
                    ctexec @ if
                        p @ Proc.code@ p @ p-out script-stdout p @ p-err new-proc
                    else
                        c @ run-binary
                    end
                end
                with r in
                    r @ Proc.code@ c @ Case.xexit@ != if
                        c @ "run" "expected exit " c @ Case.xexit@ int>s ", got " s+3 r @ Proc.code@ int>s s+
                        r @ format-proc fail ret
                    end
                    c @ Case.outre_len@ 0 >= if
                        "stdout" c @ Case.outre@ c @ Case.outre_len@ r @ p-out check-regex
                    else
                        c @ c-stub "nob_test" streq if
                            c @ r @ p-out nob-check
                        else
                            c @ Case.smoke@ c @ ".expected" c-file exists not and if
                                passed
                            else
                                c @ "stdout" c @ ".expected" c-file r @ p-out 1 0 compare
                            end
                        end
                    end
                    dup ST_FAILED == if drop c @ "stdout" fail-check ret end
                    ST_UPDATED == g_noten @ and if notes @ g_note @ g_noten @ strlist_push notes swap ! end
                    c @ Case.errre_len@ 0 >= if
                        "stderr" c @ Case.errre@ c @ Case.errre_len@ r @ p-err check-regex
                    else
                        c @ Case.smoke@ c @ ".stderr" c-file exists not and if
                            r @ p-err strip-ws nip if
                                "unexpected stderr output during smoke run" r @ p-err check ST_FAILED
                            else passed end
                        else
                            c @ "stderr" c @ ".stderr" c-file r @ p-err 1 1 compare
                        end
                    end
                    dup ST_FAILED == if drop c @ "stderr" fail-check ret end
                    ST_UPDATED == g_noten @ and if notes @ g_note @ g_noten @ strlist_push notes swap ! end
                    notes @ strlist_count if
                        c @ ST_UPDATED "compare" notes @ "; " join 0 -1 c-result ret
                    end
                    c @ ST_PASSED "run" c @ Case.smoke@ if "smoke-run ok" else "ok" end 0 -1 c-result
                end
            end
        end
    end
end

#nob-check [*, c, out | outn] -> [* | status]
# nob_test lists the root: its output against ls's, both sorted.
word nob-check
    with c o on in
        strlist_new "ls" strlist_push c @ case-env 0 -1 -1 run
        dup Proc.code@ if
            with q in "ls exited " q @ Proc.code@ int>s s+ q @ format-proc check end ST_FAILED ret
        end
        p-out crlf>lf sort-lines o @ on @ crlf>lf sort-lines
        with e en a an in
            e @ en @ rstrip-nl a @ an @ rstrip-nl streq if passed ret end
            "stdout mismatch" e @ en @ a @ an @ "stdout" diff-text check ST_FAILED
        end
    end
end

#sort-strings [* | sl] -> [* | sl]
# Sorts a string list in place (byte order).
word sort-strings
    1
    with sl i in
        while i @ sl @ strlist_count < do
            i @
            with j in
                while j @ 0 > if sl @ j @ strlist_get sl @ j @ 1 - strlist_get strcmp 0 < else 0 end do
                    sl @ arr_data j @ 16 * +
                    with p in
                        p @ @ p @ 8 + @ p @ 16 - @ p @ 8 - @
                        p @ 8 + swap ! p @ swap ! p @ 8 - swap ! p @ 16 - swap !
                    end
                    j @ 1 - j swap !
                end
            end
            i @ 1 + i swap !
        end
        sl @
    end
end

#venv-site [*] -> [*, addr, len | found]
# The site-packages directory of the root's .venv.
word venv-site
    g_root @ g_rootn @ ".venv/lib" join-path
    2dup sdup listdir dup 0 < if drop 2drop 0 0 0 ret end
    with lib libn dl in
        0 0 0
        dl @ dl_count for
            dup 0 == if
                drop 2drop
                lib @ libn @ dl @ dl @ dl_count r@ - dl_name join-path "site-packages" join-path
                2dup dir?
            end
        end
        dl @ dl_free
    end
end

#module? [*, name | namen] -> [* | flag]
# Whether a Python module of that name is installed in the root's .venv.
word module?
    with m mn in
        venv-site not if 2drop 0 ret end
        with s sn in
            s @ sn @ m @ mn @ join-path dir?
            s @ sn @ m @ mn @ ".py" s+ join-path exists or
        end
    end
end

# ---------------------------------------------------------------------------
#  Reporting
# ---------------------------------------------------------------------------

#out [*, addr | len] -> [*]
word out write_buf end

#tag [*, text, textn, color | colorn] -> [*]
# Writes "[TEXT]" in the color (an ANSI code) on a terminal.
word tag
    with t tn k kn in
        g_color @ if "\e[" out k @ kn @ out "m" out end
        "[" out t @ tn @ out "]" out
        g_color @ if "\e[0m" out end
    end
end

#print-result [* | c] -> [*]
# _print_result.
word print-result
    with c in
        c @ Case.status@
        dup ST_PASSED == if " OK " "92" tag end
        dup ST_UPDATED == if "UPD" "94" tag end
        dup ST_SKIPPED == if "SKIP" "93" tag end
        ST_FAILED == if "ERR" "91" tag end
        " " out c @ c-name out
        c @ Case.status@ ST_FAILED == c @ Case.det_len@ 0 > and if
            " (" out c @ Case.stage@ c @ Case.stage_len@ out ") " out c @ Case.msg@ c @ Case.msg_len@ out
        else
            c @ Case.msg_len@ if " " out c @ Case.msg@ c @ Case.msg_len@ out end
        end
        cr
        c @ Case.status@ ST_FAILED == c @ Case.det_len@ 0 > and if
            c @ Case.det@ c @ Case.det_len@ indent out cr
        end
    end
end

#print-summary [*, cases, n | ns] -> [*]
# _print_summary, and how long the run took.
word print-summary
    with cs n ns in
        0 0 0 0
        with np nu nsk nf in
            n @ for
                cs @ n @ r@ - dyn_arr_get Case.status@
                dup ST_PASSED == if np @ 1 + np swap ! end
                dup ST_UPDATED == if nu @ 1 + nu swap ! end
                dup ST_SKIPPED == if nsk @ 1 + nsk swap ! end
                ST_FAILED == if nf @ 1 + nf swap ! end
            end
            cr
            "Total: " out n @ puti ", passed: " out np @ puti ", updated: " out nu @ puti
            ", skipped: " out nsk @ puti ", failed: " out nf @ puti cr
            "Time: " out ns @ 1000000000 / puti "." out
            ns @ 1000000000 % 10000000 / dup 10 < if "0" out end puti
            "s (-j " out g_jobs @ puti ")" out cr
            nf @ if
                cr "Failures:" out cr
                n @ for
                    cs @ n @ r@ - dyn_arr_get
                    with c in
                        c @ Case.status@ ST_FAILED == if
                            "- " out c @ c-name out " (" out c @ Case.stage@ c @ Case.stage_len@ out ") " out
                            c @ Case.msg@ c @ Case.msg_len@ out cr
                            c @ Case.det_len@ 0 > if c @ Case.det@ c @ Case.det_len@ indent out cr end
                        end
                    end
                end
            end
        end
    end
end

#print-durations [*, cases | n] -> [*]
# The g_durations slowest cases, slowest first.
word print-durations
    with cs n in
        g_durations @ n @ min 8 * alloc g_durations @ n @ min
        with top k in
            k @ 0 == if ret end
            k @ for top @ k @ r@ - 8 * + 0 ! end
            n @ for
                cs @ n @ r@ - dyn_arr_get
                with c in
                    # insert c among the k slowest
                    -1 k @ for
                        top @ k @ r@ - 8 * + @
                        dup 0 == if drop dup 0 < if drop k @ r@ - end else
                            Case.ns@ c @ Case.ns@ < over 0 < and if drop k @ r@ - end
                        end
                    end
                    with at in
                        at @ 0 >= if
                            k @ 1 - at @ - 0 max for
                                top @ at @ r@ + 8 * + dup 8 - @ !
                            end
                            top @ at @ 8 * + c @ !
                        end
                    end
                end
            end
            cr "slowest:" out cr
            k @ for
                top @ k @ r@ - 8 * + @ dup if
                    "  " out dup Case.ns@ 1000000 / puti "ms  " out c-name out cr
                else drop end
            end
        end
    end
end

#print-listing [*, cases | n] -> [*]
# _print_listing: the names, and their descriptions.
word print-listing
    with cs n in
        0 n @ for cs @ n @ r@ - dyn_arr_get Case.name_len@ max end
        with w in
            n @ for
                cs @ n @ r@ - dyn_arr_get
                with c in
                    c @ c-name out
                    w @ c @ Case.name_len@ - for " " out end
                    c @ Case.desc_len@ if " - " out c @ Case.desc@ c @ Case.desc_len@ out end
                    cr
                end
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Running cases side by side
# ---------------------------------------------------------------------------

#put-cell [*, sb | x] -> [* | sb]
# Appends a cell.
word put-cell
    8 alloc dup rot ! 8 strbuf_append
end

#send-result [*, c | fd] -> [*]
# Writes the case's result to the descriptor (in the case's process).
word send-result
    with c fd in
        256 strbuf_new
        c @ Case.status@ put-cell c @ Case.ns@ put-cell
        c @ Case.stage_len@ put-cell c @ Case.msg_len@ put-cell c @ Case.det_len@ put-cell
        c @ Case.stage@ c @ Case.stage_len@ strbuf_append
        c @ Case.msg@ c @ Case.msg_len@ strbuf_append
        c @ Case.det_len@ 0 > if c @ Case.det@ c @ Case.det_len@ strbuf_append end
        dup strbuf_str
        with sb a n in
            0 while dup n @ < do
                fd @ a @ 2 pick + n @ 3 pick - syscall.write
                dup 0 <= if drop break end +
            end drop
        end
    end
end

#receive-result [*, c | fd] -> [*]
# Reads the case's result back (in the runner).
word receive-result
    with c fd in
        fd @ 0 2 syscall.lseek 0 max
        dup 1 + alloc
        with size buf in
            0 while dup size @ < do
                fd @ buf @ 2 pick + size @ 3 pick - 3 pick syscall.pread64
                dup 0 <= if drop break end +
            end
            40 < if
                c @ "run" "the case's process ended without a result" 0 -1 fail ret
            end
            c @ buf @ @ Case.status! c @ buf @ 8 + @ Case.ns!
            buf @ 16 + @ buf @ 24 + @ buf @ 32 + @
            with sn mn dn in
                buf @ 40 + sn @ sdup c @ swap Case.stage_len! c @ swap Case.stage!
                buf @ 40 + sn @ + mn @ sdup c @ swap Case.msg_len! c @ swap Case.msg!
                dn @ 0 > if
                    buf @ 40 + sn @ + mn @ + dn @ sdup c @ swap Case.det_len! c @ swap Case.det!
                else
                    c @ dn @ Case.det_len!
                end
            end
        end
    end
end

#case-process [* | c] -> [*]
# Runs the case in this (forked) process and ends it.
word case-process
    with c in
        monotonic_ns
        c @ run-case
        monotonic_ns swap - c @ swap Case.ns!
    end
end

global g_l2_failure         # why libl2 could not be built, or 0
global g_l2_failuren

#l2s-newest [*] -> [* | seconds]
# The time of the latest change of l2s or of a source of its library
# (a missing one counts for nothing).
word l2s-newest
    -1
    g_root @ g_rootn @ "selfhost/l2s" join-path sdup file_mtime max
    g_root @ g_rootn @ "selfhost/l2s.sl" join-path sdup file_mtime max
    g_root @ g_rootn @ "selfhost/libl2s.sl" join-path sdup file_mtime max
    g_root @ g_rootn @ "selfhost/l2s_ssa.sl" join-path sdup file_mtime max
    g_root @ g_rootn @ "selfhost/l2s_ssa_c.sl" join-path sdup file_mtime max
end

#ensure-libl2 [* | cases] -> [*]
# Builds build/libl2s.a and build/libl2s.so (l2s's library, libl2's by
# default) when a selected case needs them and they are missing or older
# than l2s or its sources (tools/build_libl2s.sh, under
# build/libl2s.build-lock as test.py takes it).
word ensure-libl2
    with cs in
        0 cs @ arr_len for cs @ cs @ arr_len r@ - dyn_arr_get Case.usel2@ or end
        not if ret end
        g_root @ g_rootn @ "build/libl2s.a" join-path g_root @ g_rootn @ "build/libl2s.so" join-path
        with a an so son in
            g_root @ g_rootn @ "build" join-path sdup mkdir_p drop
            g_root @ g_rootn @ "build/libl2s.build-lock" join-path sdup drop 0x80241 420 syscall.open
            dup 0 >= if dup 2 syscall.flock drop end
            with lk in
                a @ an @ exists so @ son @ exists and if
                    a @ an @ sdup file_mtime so @ son @ sdup file_mtime min l2s-newest >=
                else 0 end
                not if
                    strlist_new "bash" strlist_push g_root @ g_rootn @ "tools/build_libl2s.sh" join-path strlist_push
                    g_base_env @ 0 -1 -1 run
                    dup Proc.code@ if
                        format-proc "failed to build l2 library:\n" 2swap s+
                        g_l2_failuren swap ! g_l2_failure swap !
                    else drop end
                end
                lk @ 0 >= if lk @ syscall.close drop end
            end
        end
    end
end

#next-case [*, cases, n, launched, pids, idxs | from] -> [* | i]
# The first case from `from` not started yet whose program's name no
# running case shares, or -1.
word next-case
    with cs n launched pids idxs i in
        -1
        while i @ n @ < over 0 < and do
            launched @ i @ 8 * + @ not if
                cs @ i @ dyn_arr_get c-binary-name 0
                with bn bnn busy in
                    g_jobs @ for
                        pids @ g_jobs @ r@ - 8 * + @ if
                            cs @ idxs @ g_jobs @ r@ - 8 * + @ dyn_arr_get c-binary-name bn @ bnn @ streq
                            if 1 busy swap ! end
                        end
                    end
                    busy @ not if drop i @ end
                end
            end
            i @ 1 + i swap !
        end
    end
end

#launch [*, i, c, pids, idxs | fds] -> [*]
# Starts case i (c) in a process of its own, in a free slot.
word launch
    with i c pids idxs fds in
        "l2test-result" drop 1 syscall.memfd_create
        syscall.fork
        with fd pid in
            pid @ 0 == if
                c @ case-process
                c @ fd @ send-result
                0 syscall.exit_group drop
            end
            0
            g_jobs @ for
                pids @ g_jobs @ r@ - 8 * + @ 0 == if drop g_jobs @ r@ - end
            end
            with slot in
                pids @ slot @ 8 * + pid @ !
                idxs @ slot @ 8 * + i @ !
                fds @ slot @ 8 * + fd @ !
            end
        end
    end
end

#run-cases [*, cases | n] -> [* | done]
# Runs the cases, at most g_jobs at a time, printing each result in order
# as soon as it and those before it are in; the number of cases reported
# (fewer than n after a failure with --stop-on-fail).
word run-cases
    with cs n in
        g_jobs @ 8 * alloc g_jobs @ 8 * alloc g_jobs @ 8 * alloc
        n @ 8 * alloc dup n @ 8 * memzero
        0 0 0 0
        with pids idxs fds launched running printed first stop in
            g_jobs @ for pids @ g_jobs @ r@ - 8 * + 0 ! end
            begin
                # start cases while there is room
                begin
                    running @ g_jobs @ < stop @ not and not if break end
                    while first @ n @ < if launched @ first @ 8 * + @ else 0 end do first @ 1 + first swap ! end
                    cs @ n @ launched @ pids @ idxs @ first @ next-case
                    dup 0 < if drop break end
                    cs @ over dyn_arr_get launched @ 2 pick 8 * + 1 !
                    dup Case.usel2@ g_l2_failure @ and if
                        dup "fixture" g_l2_failure @ g_l2_failuren @ 0 -1 fail
                        1 Case.done! drop
                    else
                        dup Case.merr_len@ over Case.skip@ or over Case.requires@ strlist_count or if
                            dup run-case 1 Case.done! drop
                        else
                            pids @ idxs @ fds @ launch
                            running @ 1 + running swap !
                        end
                    end
                again
                # report what is done, in order
                while printed @ n @ < if cs @ printed @ dyn_arr_get Case.done@ else 0 end stop @ not and do
                    cs @ printed @ dyn_arr_get
                    dup print-result
                    Case.status@ ST_FAILED == g_stop @ and if 1 stop swap ! end
                    printed @ 1 + printed swap !
                end
                running @ 0 == if
                    printed @ n @ >= stop @ or if break end
                end
                running @ 0 > if
                    16 alloc
                    with st in
                        -1 st @ 0 0 syscall.wait4
                        with pid in
                            pid @ 0 > if
                                g_jobs @ for
                                    pids @ g_jobs @ r@ - 8 * + @ pid @ == if
                                        g_jobs @ r@ - with slot in
                                            cs @ idxs @ slot @ 8 * + @ dyn_arr_get
                                            with c in
                                                c @ fds @ slot @ 8 * + @ receive-result
                                                c @ 1 Case.done!
                                            end
                                            fds @ slot @ 8 * + @ syscall.close drop
                                            pids @ slot @ 8 * + 0 !
                                        end
                                        running @ 1 - running swap !
                                    end
                                end
                            end
                        end
                    end
                end
            again
            printed @
        end
    end
end

# ---------------------------------------------------------------------------
#  The command line
# ---------------------------------------------------------------------------

#usage [*] -> [*]
word usage
    "usage: l2test [options] [patterns ...]\n" out
    "Runs the L2 test corpus as test.py does, many cases at a time.\n\n" out
    "  patterns              glob or substring filters for case names\n" out
    "  -j, --jobs N          cases at once (default: the CPUs)\n" out
    "  --compiler PATH       the compiler to test (default: main.py)\n" out
    "  --flags \"FLAGS\"       compiler flags for every case (the asm checks are then skipped)\n" out
    "  --build-dir DIR       directory for compiled programs (default build)\n" out
    "  --tests-dir DIR       directory of .sl cases (default tests)\n" out
    "  --examples-dir DIR    directory of examples to compile (default examples)\n" out
    "  --no-compile-examples leave out examples and documentation examples\n" out
    "  --run-example PAT     run the examples matching PAT, not only compile them\n" out
    "  --extra PATH          another .sl file or directory of cases\n" out
    "  --ct-run-main         run each case's main at compile time\n" out
    "  --script              compile cases with --script (main at compile time, no program)\n" out
    "  --leak-check          run eligible cases through the compiler's --leak-check\n" out
    "  --runtime-timeout S   seconds a program may run (default 300)\n" out
    "  --update              write the expectation files from the actual output\n" out
    "  --stop-on-fail, -x    stop after the first failure\n" out
    "  --list                list the cases\n" out
    "  --durations N         list the N slowest cases\n" out
    "  -v, --verbose         show the commands\n" out
    "  --root DIR            the repository (default: the current directory)\n" out
    "  -h, --help            this help\n" out
end

#arg-error [*, msg | msgn] -> [*]
# Reports a command-line mistake and exits with status 2.
word arg-error
    "l2test: " ewrite_buf ewrite_buf "\n" ewrite_buf 2 syscall.exit_group drop
end

global g_ai
global g_td
global g_tdn
global g_ed
global g_edn
global g_bd
global g_bdn
global g_rd
global g_rdn

#next-arg [*, name | namen] -> [*, addr | len]
# The value of an option (the next argument).
word next-arg
    with nm nmn in
        g_ai @ 1 + argc >= if nm @ nmn @ " needs a value" s+ arg-error end
        g_ai @ 1 + g_ai swap !
        g_ai @ argv@ dup strlen
    end
end

#opt-value [*, arg, argn, name | namen] -> [*, value, valuen | matched]
# "--name VALUE" or "--name=VALUE".
word opt-value
    with a an o on in
        a @ an @ o @ on @ streq if o @ on @ next-arg 1 ret end
        a @ an @ o @ on @ "=" s+ starts? if a @ on @ + 1 + an @ on @ - 1 - 1 ret end
        0 0 0
    end
end

#parse-int-arg [*, addr | len] -> [* | n]
word parse-int-arg
    with a n in
        a @ n @ parse_int not if drop a @ n @ " is not a number" s+ arg-error 0 end
    end
end

#parse-secs [*, addr | len] -> [* | ms]
# A number of seconds (with a decimal fraction) in milliseconds.
word parse-secs
    json_parse dup 0 == if drop "--runtime-timeout needs a number of seconds" arg-error 0 end
    json-secs>ms
end

#set-flags [*, addr | len] -> [*]
# --flags: the compiler flags, split at spaces.
word set-flags
    ' ' split_char strlist_new
    with parts fl in
        parts @ strlist_count for
            parts @ parts @ strlist_count r@ - strlist_get
            dup if sdup fl @ -rot strlist_push fl swap ! else 2drop end
        end
        fl @ g_flags swap !
    end
end

#handle-arg [*, arg | argn] -> [*]
# One argument of the command line (an option takes its value with it).
word handle-arg
    with a an in
        a @ an @ "-h" streq a @ an @ "--help" streq or if usage 0 syscall.exit_group drop end
        a @ an @ "--list" streq if 1 g_list swap ! ret end
        a @ an @ "--update" streq if 1 g_update swap ! ret end
        a @ an @ "--stop-on-fail" streq a @ an @ "-x" streq or if 1 g_stop swap ! ret end
        a @ an @ "--ct-run-main" streq if 1 g_ctrm swap ! ret end
        a @ an @ "--leak-check" streq if 1 g_leak swap ! ret end
        a @ an @ "--script" streq if 1 g_script swap ! ret end
        a @ an @ "--no-compile-examples" streq if 1 g_no_examples swap ! ret end
        a @ an @ "-v" streq a @ an @ "--verbose" streq or if 1 g_verbose swap ! ret end
        a @ an @ "-j" streq if "-j" next-arg parse-int-arg 1 max g_jobs swap ! ret end
        a @ an @ "--jobs" opt-value if parse-int-arg 1 max g_jobs swap ! ret end 2drop
        a @ an @ "-j" starts? an @ 2 > and if a @ 2 + an @ 2 - parse-int-arg 1 max g_jobs swap ! ret end
        a @ an @ "--compiler" opt-value if sdup g_compilern swap ! g_compiler swap ! ret end 2drop
        a @ an @ "--flags" opt-value if set-flags ret end 2drop
        a @ an @ "--build-dir" opt-value if g_bdn swap ! g_bd swap ! ret end 2drop
        a @ an @ "--tests-dir" opt-value if g_tdn swap ! g_td swap ! ret end 2drop
        a @ an @ "--examples-dir" opt-value if g_edn swap ! g_ed swap ! ret end 2drop
        a @ an @ "--root" opt-value if g_rdn swap ! g_rd swap ! ret end 2drop
        a @ an @ "--run-example" opt-value if g_run_example @ -rot strlist_push g_run_example swap ! ret end 2drop
        a @ an @ "--extra" opt-value if g_extra @ -rot strlist_push g_extra swap ! ret end 2drop
        a @ an @ "--runtime-timeout" opt-value if parse-secs g_timeout_ms swap ! ret end 2drop
        a @ an @ "--durations" opt-value if parse-int-arg g_durations swap ! ret end 2drop
        an @ 1 > if a @ c@ '-' == else 0 end if "unrecognized arguments: " a @ an @ s+ arg-error end
        g_patterns @ a @ an @ strlist_push g_patterns swap !
    end
end

#parse-args [*] -> [*]
word parse-args
    strlist_new g_patterns swap !
    strlist_new g_run_example swap !
    strlist_new g_extra swap !
    strlist_new g_flags swap !
    300000 g_timeout_ms swap !
    0 g_jobs swap !
    "tests" g_tdn swap ! g_td swap !
    "examples" g_edn swap ! g_ed swap !
    "build" g_bdn swap ! g_bd swap !
    1 g_ai swap !
    while g_ai @ argc < do
        g_ai @ argv@ dup strlen handle-arg
        g_ai @ 1 + g_ai swap !
    end
    g_rdn @ if
        g_rd @ g_rdn @ realpath not if 2drop "the root is not a directory" arg-error 0 0 end
    else
        4096 alloc dup 4096 syscall.getcwd drop dup strlen
    end
    g_rootn swap ! g_root swap !
    g_td @ g_tdn @ resolve g_testsn swap ! g_tests swap !
    g_ed @ g_edn @ resolve g_examplesn swap ! g_examples swap !
    g_bd @ g_bdn @ resolve g_buildn swap ! g_build swap !
end

#env-flag [*, name | namen] -> [* | flag]
# Whether the variable is set to something other than "", 0, false or no.
word env-flag
    g_base_env @ -rot env-get not if 2drop 0 ret end
    strip-ws lower
    with v vn in
        v @ vn @ "" streq v @ vn @ "0" streq or v @ vn @ "false" streq or v @ vn @ "no" streq or not
    end
end

#setup [*] -> [*]
# Everything the options imply: the build directory, the compiler, the
# environment, keystone, the number of jobs and colors.
word setup
    g_build @ g_buildn @ g_root @ g_rootn @ "build" join-path streq g_build_default swap !
    g_build @ g_buildn @ g_root @ g_rootn @ under? if
        g_build @ g_rootn @ + 1 + g_buildn @ g_rootn @ - 1 -
    else "" end
    g_build_reln swap ! g_build_rel swap !
    g_build @ g_buildn @ "_doc_examples" join-path g_docdirn swap ! g_docdir swap !
    g_build @ g_buildn @ sdup mkdir_p drop
    g_compiler @ if g_compiler @ g_compilern @ resolve g_compilern swap ! g_compiler swap ! end
    g_root @ g_rootn @ ".venv/bin/python" join-path 2dup exists not if 2drop "python3" end
    g_pythonn swap ! g_python swap !
    strlist_new envp
    with sl e in
        while e @ @ do
            sl @ e @ @ dup strlen strlist_push sl swap !
            e @ 8 + e swap !
        end
        sl @ g_base_env swap !
    end
    "L2_CT_RUN_VM" env-flag g_vm_env swap !
    "L2_CHECK_RSTACK" env-flag g_rstack_env swap !
    g_root @ g_rootn @ "tools/vendor/libkeystone.so" join-path 2dup exists if
        g_ksn swap ! g_ks swap !
    else
        2drop venv-site if "keystone/libkeystone.so" join-path 2dup exists if
            g_ksn swap ! g_ks swap ! else 2drop end
        else 2drop end
    end
    g_jobs @ 0 == if cpus g_jobs swap ! end
    1 isatty g_base_env @ "NO_COLOR" env-get nip nip not and g_color swap !
end

#cpus [*] -> [* | n]
# The number of CPUs this process may run on (sched_getaffinity), at
# least 1.
:asm cpus {
    sub rsp, 128
    xor edi, edi
    mov esi, 128
    mov rdx, rsp
    mov eax, 204
    syscall
    xor ecx, ecx
    xor edx, edx
.next:
    cmp rdx, rax
    jge .done
    popcnt r8, qword [rsp + rdx]
    add rcx, r8
    add rdx, 8
    jmp .next
.done:
    add rsp, 128
    test rcx, rcx
    jnz .some
    mov ecx, 1
.some:
    sub r12, 8
    mov [r12], rcx
}
;

#isatty [* | fd] -> [* | flag]
# Whether the descriptor is a terminal.
word isatty
    21505 64 alloc syscall.ioctl 0 ==
end

word main
    parse-args
    setup
    g_tests @ g_testsn @ dir? not if "tests directory not found" eputs 1 ret end
    g_compiler @ 0 == g_root @ g_rootn @ "main.py" join-path exists not and if
        "main.py missing; cannot compile tests" eputs 1 ret
    end
    discover
    64 arr_new
    g_cases @ arr_len for
        g_cases @ g_cases @ arr_len r@ - dyn_arr_get
        dup c-name g_patterns @ matches-any? if arr_push else drop end
    end
    with sel in
        sel @ arr_len 0 == if "no tests matched the provided filters" eputs 1 ret end
        g_list @ if sel @ sel @ arr_len print-listing 0 ret end
        sel @ ensure-libl2
        monotonic_ns
        sel @ sel @ arr_len run-cases
        with t0 done in
            sel @ done @ monotonic_ns t0 @ - print-summary
            g_durations @ 0 > if sel @ done @ print-durations end
            0 done @ for sel @ done @ r@ - dyn_arr_get Case.status@ ST_FAILED == or end
        end
    end
end
