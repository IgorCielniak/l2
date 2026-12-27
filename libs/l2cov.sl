# l2cov.sl: the coverage report of a program built with --coverage
# (`l2 cov`, tools/l2cov.sl)
#
#   args l2cov_run      # -> status; args: a string list, as l2cov's command line
#   program n counts n l2cov_load       # -> ok; then l2cov_point's words
#
# A --coverage build records each source line its code reaches (a byte per
# line in l2cov.out, written however the program ends; PROGRAM.covmap lists
# the points: a file, a line and a word, tab-separated, a line each).  The
# report lists, per file, the lines run and the lines not run (branches not
# taken show up as their lines), and the words defined in the file that
# never ran (also those the compiler left out because nothing calls them).
# The stdlib's files are left out unless --all is given; it is the one in
# L2_ROOT, else beside the directory the tool's executable is in.  The
# report is the Python tool's (tools/l2cov.py) was, byte for byte.

import stdlib.sl
import str.sl
import strbuf.sl
import fs.sl
import smap.sl
import float.sl
import dyn_arr.sl

global __lc_points      # the points: path, path length, line, word, word length, ran (6 cells each)
global __lc_files       # path -> file index
global __lc_paths       # each file's path (a string list)
global __lc_maxl        # each file's highest line
global __lc_state       # each file's lines: a byte each, 0 none, 1 not run, 2 run
global __lc_words       # word -> whether it ran
global __lc_out         # the report

#__lc_usage [*] -> [*, addr | len]
word __lc_usage
    "l2cov: the coverage of an L2 program built with --coverage.

    l2cov PROGRAM [COUNTS]          lines and words of the program's own files that
                                    ran (COUNTS: l2cov.out by default; PROGRAM.covmap
                                    lists the points)
    options:
      --all                         also the stdlib's files
      --file PATH                   only this source file

A --coverage build records each source line its code reaches (a byte per
line in l2cov.out, written however the program ends).  The report lists, per
file, the lines run and the lines not run (branches not taken show up as
their lines), and the words defined in the file that never ran (also those
the compiler left out because nothing calls them).  `l2 cov FILE [ARGS]`
builds, runs and reports in one go."
end

#__lc_ws? [* | byte] -> [* | flag]
# Whitespace as Python's str.isspace() has it for ASCII.
word __lc_ws?
    dup 32 == if drop 1 ret end
    dup 9 >= over 13 <= and if drop 1 ret end
    dup 28 >= swap 31 <= and
end

#__lc_strip [*, addr | len] -> [*, addr | len]
# Without whitespace at either end.
word __lc_strip
    while dup 0 > if 2dup + 1 - u8@ __lc_ws? else 0 end do 1 - end
    while dup 0 > if over u8@ __lc_ws? else 0 end do 1 - swap 1 + swap end
end

#__lc_put [*, addr | len] -> [*]
# A line of the report.
word __lc_put __lc_out @ -rot strbuf_append 10 strbuf_append_char drop end

#__lc_append [*, addr | len] -> [*]
# Text added to the report's line.
word __lc_append __lc_out @ -rot strbuf_append drop end

#__lc_int [* | n] -> [*]
word __lc_int int>str __lc_append end

#__lc_percent [*, part | whole] -> [*]
# The share, as Python's f"{100.0 * part / whole:.1f}" (100.0 for a whole
# of 0).
word __lc_percent
    let p w in
        w 0 == if "100.0" __lc_append ret end
        p int>float 100 int>float f* w int>float f/ 1 f>str_f __lc_append
    end
end

#__lc_oserror [*, path, path_len | err] -> [*]
# Python's text for the error (an OSError) of the file.
word __lc_oserror
    neg
    let p pn e in
        "l2cov: [Errno " __lc_append e __lc_int "] " __lc_append
        e 2 == if "No such file or directory" else
            e 13 == if "Permission denied" else
                e 21 == if "Is a directory" else "error" end
            end
        end
        __lc_append ": '" __lc_append p pn __lc_append
        "' (build with --coverage and run the program first)" __lc_put
    end
end

#__lc_push [* | x] -> [*]
# A cell at the end of the points.
word __lc_push __lc_points @ swap da_push __lc_points! end

#__lc_load [*, program, program_len, counts | counts_len] -> [* | ok]
# The points of PROGRAM.covmap, each run or not as COUNTS says; 0 (the
# error said) when a file cannot be read.
word __lc_load
    64 da_new __lc_points!
    let pa pn ca cn in
        pa pn ".covmap" str_cat
        let ma mn in
            ma mn file_read not if
                nip ma mn rot __lc_oserror 0 ret
            end
        end
        ca cn file_read not if
            nip ca cn rot __lc_oserror 2drop 0 ret
        end
        let ta tn ba bn in
            ta tn lines 0
            with sl i in
                while i @ sl @ strlist_len < do
                    sl @ i @ strlist_get 9 split_char
                    let f in
                        f strlist_len 3 == if
                            f 1 strlist_get parse_int
                            let line ok in
                                ok if
                                    f 0 strlist_get str_copy swap __lc_push __lc_push
                                    line __lc_push
                                    f 2 strlist_get str_copy swap __lc_push __lc_push
                                    # (the index is the point's, among the points)
                                    __lc_points @ da_len 6 / dup bn < if ba + u8@ 0 != else drop 0 end
                                    __lc_push
                                end
                            end
                        end
                        f strlist_free
                    end
                    i i @ 1 + !
                end
                sl @ strlist_free
            end
        end
        1
    end
end

#__lc_point [*, i | k] -> [* | x]
# Cell k of point i.
word __lc_point swap 6 * + __lc_points @ swap da_get end

#l2cov_load [*, program, program_len, counts | counts_len] -> [* | ok]
# The points of the program's .covmap, each run or not (the counts:
# l2cov.out), for another program (lev shows them beside the text); 0
# when a file cannot be read.  l2cov_free gives them back.
word l2cov_load 256 strbuf_new __lc_out! __lc_load end

#l2cov_points [*] -> [* | n]
word l2cov_points __lc_points @ da_len 6 / end

#l2cov_point [* | i] -> [*, path, path_len, line | ran]
# Point i: its file, its line (from 1) and whether it ran.
word l2cov_point
    let i in i 0 __lc_point i 1 __lc_point i 2 __lc_point i 5 __lc_point end
end

#l2cov_free [*] -> [*]
word l2cov_free
    __lc_points @ if
        l2cov_points for i in i 0 __lc_point i 1 __lc_point str_free i 3 __lc_point i 4 __lc_point str_free end
        __lc_points @ da_free 0 __lc_points!
    end
    __lc_out @ if __lc_out @ strbuf_free 0 __lc_out! end
end

#__lc_file_of [* | i] -> [* | file]
# The file index of point i.
word __lc_file_of
    __lc_files @ over 0 __lc_point 2 pick 1 __lc_point smap_get drop nip nip
end

#__lc_index [*] -> [*]
# The files (their paths, highest lines and lines' states) and the words
# that ran, from the points.
word __lc_index
    64 smap_new_borrowed __lc_files!
    strlist_new __lc_paths!
    16 da_new __lc_maxl!
    64 smap_new_borrowed __lc_words!
    __lc_points @ da_len 6 / 0
    with n i in
        while i @ n @ < do
            i @ 0 __lc_point i @ 1 __lc_point
            let a l in
                __lc_files @ a l smap_get nip not if
                    __lc_files @ a l __lc_paths @ strlist_len smap_set __lc_files!
                    __lc_paths @ a l strlist_push __lc_paths!
                    __lc_maxl @ 0 da_push __lc_maxl!
                end
                drop
            end
            i @ __lc_file_of
            let fi in
                __lc_maxl @ i @ 2 __lc_point __lc_maxl @ fi da_get max fi swap da_set_at
            end
            # (a word ran when any of its points did)
            i @ 3 __lc_point i @ 4 __lc_point
            let a l in
                __lc_words @ a l smap_get drop nip i @ 5 __lc_point or
                let v in
                    __lc_words @ a l v smap_set __lc_words!
                end
            end
            i i @ 1 + !
        end
        # (each file's lines: a byte each, 0 none, 1 not run, 2 run)
        16 da_new __lc_state!
        i 0 !
        while i @ __lc_paths @ strlist_len < do
            __lc_state @ __lc_maxl @ i @ da_get 2 + alloc da_push __lc_state!
            i i @ 1 + !
        end
        i 0 !
        while i @ n @ < do
            __lc_state @ i @ __lc_file_of da_get i @ 2 __lc_point
            dup 0 >= if
                + dup u8@ i @ 5 __lc_point if 2 else 1 end max u8!
            else
                2drop
            end
            i i @ 1 + !
        end
    end
end

#__lc_cmp [*, a | b] -> [* | order]
# Two files by their paths.
word __lc_cmp
    let a b in __lc_paths @ a strlist_get __lc_paths @ b strlist_get strcmp end
end

#__lc_sp? [*, addr, len | i] -> [* | flag]
# Whether there is a byte i and it is whitespace.
word __lc_sp?
    let a n i in
        i n < dup if drop a i + u8@ __lc_ws? end
    end
end

#__lc_keyword [*, addr | len] -> [* | n]
# The length of the keyword the text starts with (word, :asm or macro),
# or 0.
word __lc_keyword
    let a n in
        a n "word" starts_with? if 4 ret end
        a n ":asm" starts_with? if 4 ret end
        a n "macro" starts_with? if 5 ret end
        0
    end
end

#__lc_def [*, addr | len] -> [*, name, name_len | found]
# The name a line defines, as ^\s*(?:inline\s+)?(word|:asm|macro)\s+(\S+)
# matches it.
word __lc_def
    0
    with a n i in
        while a @ n @ i @ __lc_sp? do i i @ 1 + ! end
        # (inline and whitespace before the keyword, when a keyword follows)
        a @ i @ + n @ i @ - "inline" starts_with? if
            i @ 6 +
            with k in
                a @ n @ k @ __lc_sp? if
                    while a @ n @ k @ __lc_sp? do k k @ 1 + ! end
                    a @ k @ + n @ k @ - __lc_keyword 0 > if i k @ ! end
                end
            end
        end
        a @ i @ + n @ i @ - __lc_keyword
        dup 0 == if drop 0 0 0 ret end
        i swap i @ + !
        a @ n @ i @ __lc_sp? not if 0 0 0 ret end
        while a @ n @ i @ __lc_sp? do i i @ 1 + ! end
        i @
        let s in
            while i @ n @ < dup if drop a @ n @ i @ __lc_sp? not end do i i @ 1 + ! end
            i @ s == if 0 0 0 ret end
            a @ s + i @ s - 1
        end
    end
end

#__lc_ran? [*, state:ptr, from:int, to:int | max:int] -> [* | flag]
# Whether a line from FROM up to, not including, TO ran.
word __lc_ran?
    with st m to mx in
        while m @ to @ < m @ mx @ <= and do
            st @ m @ + u8@ 2 == if 1 ret end
            m m @ 1 + !
        end
        0
    end
end

#__lc_never [*, src, state | max] -> [*]
# The report's line of the words the file defines that never ran: a word
# ran when code of its own lines (up to the next definition) ran, as an
# inlined word's code is its caller's in the map.
word __lc_never
    32 da_new 0 0
    with src st mx starts j first in
        while j @ src @ strlist_len < do
            src @ j @ strlist_get __lc_def if
                let na nl in
                    starts @ j @ 1 + da_push na da_push nl da_push starts swap !
                end
            else
                2drop
            end
            j j @ 1 + !
        end
        j 0 !
        while j @ starts @ da_len 3 / < do
            starts @ j @ 3 * da_get starts @ j @ 3 * 1 + da_get starts @ j @ 3 * 2 + da_get
            let num na nl in
                na nl "main" streq
                __lc_words @ na nl smap_get drop nip or not if
                    j @ 1 + starts @ da_len 3 / < if
                        starts @ j @ 1 + 3 * da_get
                    else
                        src @ strlist_len 1 +
                    end
                    st @ num rot mx @ __lc_ran? not if
                        first @ if ", " else "  words that never ran: " end __lc_append
                        first 1 !
                        na nl __lc_append " (" __lc_append num __lc_int ")" __lc_append
                    end
                end
            end
            j j @ 1 + !
        end
        first @ if "" __lc_put end
        starts @ da_free
    end
end

#__lc_under? [*, path, path_len, dir | dir_len] -> [* | flag]
# Whether the path is in the directory (or below it).
word __lc_under?
    let pa pn da dn in
        pa pn da dn starts_with? not if 0 ret end
        pn dn > not if 0 ret end
        pa dn + u8@ '/' ==
    end
end

#__lc_file [*, file, stdlib, stdlib_len, all, only | only_len] -> [*, ran | total]
# File FILE's part of the report (nothing when it is left out), and its
# lines run and recorded.
word __lc_file
    let f sa sn all oa on in
        __lc_paths @ f strlist_get __lc_state @ f da_get __lc_maxl @ f da_get
        let pa pn st mx in
            all not if
                pa pn sa sn __lc_under? if 0 0 ret end
            end
            on 0 >= if
                pa pn oa on streq not if 0 0 ret end
            end
            0 0 1
            with ran total k in
                while k @ mx <= do
                    st k @ + u8@ dup 0 > if total total @ 1 + ! end
                    2 == if ran ran @ 1 + ! end
                    k k @ 1 + !
                end
                pa pn __lc_append ": " __lc_append ran @ __lc_int "/" __lc_append total @ __lc_int
                " lines (" __lc_append ran @ total @ __lc_percent "%)" __lc_put
                # (the source's lines: split at newlines, as Python's split)
                pa pn file_read if 10 split_char else 2drop strlist_new end
                let src in
                    k 1 !
                    while k @ mx <= do
                        st k @ + u8@ 1 == if
                            "  not run " __lc_append k @ __lc_int ": " __lc_append
                            k @ src strlist_len <= if
                                src k @ 1 - strlist_get __lc_strip
                            else
                                ""
                            end
                            __lc_put
                        end
                        k k @ 1 + !
                    end
                    src st mx __lc_never
                    src strlist_free
                end
                ran @ total @
            end
        end
    end
end

#__lc_stdlib [*] -> [*, addr | len]
# The stdlib's directory, resolved: $L2_ROOT's, else the one beside the
# directory the executable is in.
word __lc_stdlib
    "L2_ROOT" getenv if
        "stdlib" path_join
    else
        2drop "/proc/self/exe" realpath ignore path_dir path_dir "stdlib" path_join
    end
    2dup realpath 0 == if 2swap 2drop else 2drop end
end

#__lc_absolute [*, addr | len] -> [*, addr | len]
# The path resolved (symbolic links, . and ..), or joined to the working
# directory when it does not exist.
word __lc_absolute
    2dup realpath 0 == if 2swap 2drop ret end
    2drop
    getcwd 2swap path_from
end

#l2cov_run [* | args] -> [* | status]
# The coverage tool's command line (a string list: PROGRAM [COUNTS],
# --all, --file PATH, -h): the report on stdout, and its exit status.
word l2cov_run
    0 0 -1 strlist_new 0
    with args all oa on pos i in
        while i @ args @ strlist_len < do
            args @ i @ strlist_get
            let t tn in
                t tn "--all" streq if
                    all 1 !
                else
                    t tn "--file" streq if
                        i i @ 1 + !
                        i @ args @ strlist_len < if
                            args @ i @ strlist_get on swap ! oa swap !
                        end
                    else
                        t tn "-h" streq t tn "--help" streq or if __lc_usage puts 0 ret end
                        pos @ t tn strlist_push pos swap !
                    end
                end
            end
            i i @ 1 + !
        end
        pos @ strlist_len 0 == if __lc_usage puts 2 ret end
        4096 strbuf_new __lc_out!
        pos @ 0 strlist_get
        pos @ strlist_len 1 > if pos @ 1 strlist_get else "l2cov.out" end
        __lc_load not if
            1 __lc_out @ strbuf_data __lc_out @ strbuf_len write_all ignore 1 ret
        end
        __lc_index
        on @ 0 >= if
            oa @ on @ __lc_absolute on swap ! oa swap !
        end
        __lc_stdlib
        # (the files in order of their paths)
        __lc_paths @ strlist_len dup da_new 0
        with sa sn nf order k in
            while k @ nf @ < do order @ k @ da_push order swap ! k k @ 1 + ! end
            order @ q( __lc_cmp ) da_sort_by drop
            0 0
            with ran total in
                k 0 !
                while k @ nf @ < do
                    order @ k @ da_get sa @ sn @ all @ oa @ on @ __lc_file
                    total swap total @ + ! ran swap ran @ + !
                    k k @ 1 + !
                end
                "total: " __lc_append ran @ __lc_int "/" __lc_append total @ __lc_int
                " lines (" __lc_append ran @ total @ __lc_percent "%)" __lc_put
            end
        end
        1 __lc_out @ strbuf_data __lc_out @ strbuf_len write_all ignore
        0
    end
end

#l2cov_main [*] -> [* | status]
# l2cov_run on the program's arguments (after its name).
word l2cov_main
    strlist_new 1
    with sl i in
        while i @ argc < do
            sl @ i @ arg strlist_push sl swap !
            i i @ 1 + !
        end
        sl @ l2cov_run
    end
end
