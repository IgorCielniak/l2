# tools/cov/report.sl: the coverage report of a program built with --coverage
# (`l2 cov`, tools/cov/main.sl)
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
import lang/short_circuit.sl
import lang/is.sl

global __lc_points:List(int)    # the points: path, path length, line, word, word length, ran (6 cells each)
global __lc_files:Map(str int)  # path -> file index
global __lc_paths:List(str)     # each file's path
global __lc_maxl:List(int)      # each file's highest line
global __lc_state:List(ptr)     # each file's lines: a byte each, 0 none, 1 not run, 2 run
global __lc_words:Map(str int)  # word -> whether it ran
global __lc_out                 # the report
global __lc_trace               # the same lines as an LCOV file, 0 when none is asked for

[*] -> [*, addr:ptr | len:int]
word __lc_usage
    "l2cov: the coverage of an L2 program built with --coverage.

    l2cov PROGRAM [COUNTS]          lines and words of the program's own files that
                                    ran (COUNTS: l2cov.out by default; PROGRAM.covmap
                                    lists the points)
    options:
      --all                         also the stdlib's files
      --file PATH                   only this source file
      --lcov FILE                   write the lines to FILE as well, in the format of
                                    lcov (coverage.info), which other programs read

A --coverage build records each source line its code reaches (a byte per
line in l2cov.out, written however the program ends).  The report lists, per
file, the lines run and the lines not run (branches not taken show up as
their lines), and the words defined in the file that never ran (also those
the compiler left out because nothing calls them).  `l2 cov FILE [ARGS]`
builds, runs and reports in one go."
end

# Whitespace as Python's str.isspace() has it for ASCII.
[* | byte:int] -> [* | bool]
word __lc_ws?
    dup 32 == if drop 1 ret end
    dup is? [9..13] if drop 1 ret end
    is? [28..31]
end

# Without whitespace at either end.
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word __lc_strip
    while dup 0 > and-if 2dup + 1 - u8@ __lc_ws? end do 1 - end
    while dup 0 > and-if over u8@ __lc_ws? end do 1 - swap 1 + swap end
end

# A line of the report.
[*, addr:ptr | len:int] -> [*]
word __lc_put __lc_out @ -rot strbuf_append 10 strbuf_append_char drop end

# Text added to the report's line.
[*, addr:ptr | len:int] -> [*]
word __lc_append __lc_out @ -rot strbuf_append drop end

[* | n:int] -> [*]
word __lc_int int>str __lc_append end

# The share, as Python's f"{100.0 * part / whole:.1f}" (100.0 for a whole
# of 0).
[*, part:any | whole:any] -> [*]
word __lc_percent
    let p w in
        w 0 == if "100.0" __lc_append ret end
        p int>float 100 int>float f* w int>float f/ 1 f>str_f __lc_append
    end
end

# Python's text for the error (an OSError) of the file.
[*, path:ptr, path_len:int | err:Err] -> [*]
word __lc_oserror
    as int neg let p pn e in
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

# A cell at the end of the points.
[* | any] -> [*]
word __lc_push __lc_points@ swap da_push __lc_points! end

# The points of PROGRAM.covmap, each run or not as COUNTS says; 0 (the
# error said) when a file cannot be read.
[*, program:ptr, program_len:int, counts:ptr | counts_len:int] -> [* | ok:bool]
word __lc_load
    64 da_new __lc_points!
    let pa pn ca cn in
        pa pn ".covmap" str_cat
        let ma mn in
            ma mn file_read dup if
                nip nip ma mn rot __lc_oserror 0 ret
            end drop
        end
        ca cn file_read dup if
            nip nip ca cn rot __lc_oserror 2drop 0 ret
        end drop
        let ta tn ba bn in
            ta tn lines 0
            let sl i in
                while i sl strlist_len < do
                    sl i strlist_get 9 split_char
                    let f in
                        f strlist_len 3 == if
                            f 1 strlist_get parse_int
                            let line ok in
                                ok if
                                    f 0 strlist_get str_copy swap __lc_push __lc_push
                                    line __lc_push
                                    f 2 strlist_get str_copy swap __lc_push __lc_push
                                    # (the index is the point's, among the points)
                                    __lc_points@ da_len 6 / dup bn < if ba + u8@ 0 != else drop 0 end
                                    __lc_push
                                end
                            end
                        end
                        f strlist_free
                    end
                    1 i+!
                end
                sl strlist_free
            end
        end
        1
    end
end

# Cell k of point i.
[*, i:int | k:int] -> [* | any]
word __lc_point swap 6 * + __lc_points@ swap da_get end

# The points of the program's .covmap, each run or not (the counts:
# l2cov.out), for another program (lev shows them beside the text); 0
# when a file cannot be read.  l2cov_free gives them back.
[*, program:ptr, program_len:int, counts:ptr | counts_len:int] -> [* | ok:bool]
word l2cov_load 256 strbuf_new __lc_out! __lc_load end

[*] -> [* | n:int]
word l2cov_points __lc_points@ da_len 6 / end

# Point i: its file, its line (from 1) and whether it ran.
[* | i:int] -> [*, path:ptr, path_len:int, line:any | ran:any]
word l2cov_point
    let i in i 0 __lc_point i 1 __lc_point i 2 __lc_point i 5 __lc_point end
end

[*] -> [*]
word l2cov_free
    __lc_points@ if
        l2cov_points for i in i 0 __lc_point i 1 __lc_point str_free i 3 __lc_point i 4 __lc_point str_free end
        __lc_points@ da_free 0 __lc_points!
    end
    __lc_out @ if __lc_out @ strbuf_free 0 __lc_out! end
end

# The file index of point i.
[* | i:int] -> [* | file:any]
word __lc_file_of
    __lc_files@ over 0 __lc_point 2 pick 1 __lc_point smap_find drop nip
end

# The files (their paths, highest lines and lines' states) and the words
# that ran, from the points.
[*] -> [*]
word __lc_index
    64 smap_new_borrowed __lc_files!
    strlist_new __lc_paths!
    16 da_new __lc_maxl!
    64 smap_new_borrowed __lc_words!
    __lc_points@ da_len 6 / 0
    let n i in
        while i n < do
            i 0 __lc_point i 1 __lc_point
            let a l in
                __lc_files@ a l smap_find nip not if
                    __lc_files@ a l __lc_paths@ strlist_len smap_set __lc_files!
                    __lc_paths@ a l strlist_push __lc_paths!
                    __lc_maxl@ 0 da_push __lc_maxl!
                end
            end
            i __lc_file_of
            let fi in
                __lc_maxl@ i 2 __lc_point __lc_maxl@ fi da_get max fi swap da_set_at
            end
            # (a word ran when any of its points did)
            i 3 __lc_point i 4 __lc_point
            let a l in
                __lc_words@ a l smap_find drop i 5 __lc_point or
                let v in
                    __lc_words@ a l v smap_set __lc_words!
                end
            end
            1 i+!
        end
        # (each file's lines: a byte each, 0 none, 1 not run, 2 run)
        16 da_new __lc_state!
        0 i!
        while i __lc_paths@ strlist_len < do
            __lc_state@ __lc_maxl@ i da_get 2 + alloc da_push __lc_state!
            1 i+!
        end
        0 i!
        while i n < do
            __lc_state@ i __lc_file_of da_get i 2 __lc_point
            dup 0 >= if
                + dup u8@ i 5 __lc_point if 2 else 1 end max u8!
            else
                2drop
            end
            1 i+!
        end
    end
end

# Two files by their paths.
[*, a:int | b:int] -> [* | order:int]
word __lc_cmp
    let a b in __lc_paths@ a strlist_get __lc_paths@ b strlist_get strcmp end
end

# Whether there is a byte i and it is whitespace.
[*, addr:ptr, len:int | i:int] -> [* | bool]
word __lc_sp?
    let a n i in
        i n < dup if drop a i + u8@ __lc_ws? end
    end
end

# The length of the keyword the text starts with (word, :asm or macro),
# or 0.
[*, addr:ptr | len:int] -> [* | n:int]
word __lc_keyword
    let a n in
        a n "word" starts_with? if 4 ret end
        a n ":asm" starts_with? if 4 ret end
        a n "macro" starts_with? if 5 ret end
        0
    end
end

# The name a line defines, as ^\s*(?:inline\s+)?(word|:asm|macro)\s+(\S+)
# matches it.
[*, addr:ptr | len:int] -> [*, name:ptr, name_len:int | found:int]
word __lc_def
    0
    let a n i in
        while a n i __lc_sp? do 1 i+! end
        # (inline and whitespace before the keyword, when a keyword follows)
        a i + n i - "inline" starts_with? if
            i 6 +
            let k in
                a n k __lc_sp? if
                    while a n k __lc_sp? do 1 k+! end
                    a k + n k - __lc_keyword 0 > if k i! end
                end
            end
        end
        a i + n i - __lc_keyword
        dup 0 == if drop 0 0 0 ret end
        i+!
        a n i __lc_sp? not if 0 0 0 ret end
        while a n i __lc_sp? do 1 i+! end
        i
        let s in
            while i n < dup if drop a n i __lc_sp? not end do 1 i+! end
            i s == if 0 0 0 ret end
            a s + i s - 1
        end
    end
end

# Whether a line from FROM up to, not including, TO ran.
[*, state:ptr, from:int, to:int | max:int] -> [* | bool]
word __lc_ran?
    let st m to mx in
        while m to < m mx <= and do
            st m + u8@ 2 == if 1 ret end
            1 m+!
        end
        0
    end
end

# The report's line of the words the file defines that never ran: a word
# ran when code of its own lines (up to the next definition) ran, as an
# inlined word's code is its caller's in the map.
[*, src:ptr, state:ptr | max:int] -> [*]
word __lc_never
    32 da_new 0 0
    let src st mx starts j first in
        while j src strlist_len < do
            src j strlist_get __lc_def if
                let na nl in
                    starts j 1 + da_push na da_push nl da_push starts!
                end
            else
                2drop
            end
            1 j+!
        end
        0 j!
        while j starts da_len 3 / < do
            starts j 3 * da_get starts j 3 * 1 + da_get starts j 3 * 2 + da_get
            let num na nl in
                na nl "main" streq
                __lc_words@ na nl smap_find drop or not if
                    j 1 + starts da_len 3 / < if
                        starts j 1 + 3 * da_get
                    else
                        src strlist_len 1 +
                    end
                    st num rot mx __lc_ran? not if
                        first if ", " else "  words that never ran: " end __lc_append
                        1 first!
                        na nl __lc_append " (" __lc_append num __lc_int ")" __lc_append
                    end
                end
            end
            1 j+!
        end
        first if "" __lc_put end
        starts da_free
    end
end

# Whether the path is in the directory (or below it).
[*, path:ptr, path_len:int, dir:ptr | dir_len:int] -> [* | bool]
word __lc_under?
    let pa pn da dn in
        pa pn da dn starts_with? not if 0 ret end
        pn dn > not if 0 ret end
        pa dn + u8@ '/' ==
    end
end

# A file's lines for the LCOV file: which there are, and whether each ran.
[*, path:ptr, path_len:int, state:ptr, max:int, ran:int | total:int] -> [*]
word __lc_traced
    let pa pn st mx ran total_ in
        __lc_trace @ 0 == if ret end
        __lc_trace @ "SF:" strbuf_append pa pn strbuf_append 10 strbuf_append_char
        1
        let k in
            while k mx <= do
                st k + u8@
                let was in
                    was if "DA:" strbuf_append k strbuf_append_int was 2 == if ",1\n" else ",0\n" end strbuf_append end
                end
                1 k+!
            end
        end
        "LF:" strbuf_append total_ strbuf_append_int "\nLH:" strbuf_append ran strbuf_append_int
        "\nend_of_record\n" strbuf_append __lc_trace!
    end
end

# File FILE's part of the report (nothing when it is left out), and its
# lines run and recorded.
[*, file:int, stdlib:ptr, stdlib_len:int, all:int, only:ptr | only_len:int] -> [*, ran:any | total:any]
word __lc_file
    let f sa sn all oa on in
        __lc_paths@ f strlist_get __lc_state@ f da_get __lc_maxl@ f da_get
        let pa pn st mx in
            all not if
                pa pn sa sn __lc_under? if 0 0 ret end
            end
            on 0 >= if
                pa pn oa on streq not if 0 0 ret end
            end
            0 0 1
            let ran total_ k in
                while k mx <= do
                    st k + u8@ dup 0 > if 1 total_+! end
                    2 == if 1 ran+! end
                    1 k+!
                end
                pa pn st mx ran total_ __lc_traced
                pa pn __lc_append ": " __lc_append ran __lc_int "/" __lc_append total_ __lc_int
                " lines (" __lc_append ran total_ __lc_percent "%)" __lc_put
                # (the source's lines: split at newlines, as Python's split)
                pa pn file_read if 2drop strlist_new else 10 split_char end
                let src in
                    1 k!
                    while k mx <= do
                        st k + u8@ 1 == if
                            "  not run " __lc_append k __lc_int ": " __lc_append
                            k src strlist_len <= if
                                src k 1 - strlist_get __lc_strip
                            else
                                ""
                            end
                            __lc_put
                        end
                        1 k+!
                    end
                    src st mx __lc_never
                    src strlist_free
                end
                ran total_
            end
        end
    end
end

# The stdlib's directory, resolved: $L2_ROOT's, else the one beside the
# directory the executable is in.
[*] -> [*, addr:ptr | len:int]
word __lc_stdlib
    "L2_ROOT" getenv if
        "stdlib" path_join
    else
        2drop "/proc/self/exe" realpath ignore path_dir path_dir "stdlib" path_join
    end
    2dup realpath not if 2swap 2drop else 2drop end
end

# The path resolved (symbolic links, . and ..), or joined to the working
# directory when it does not exist.
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word __lc_absolute
    2dup realpath not if 2swap 2drop ret end
    2drop
    getcwd 2swap path_from
end

# The coverage tool's command line (a string list: PROGRAM [COUNTS],
# --all, --file PATH, --lcov FILE, -h): the report on stdout, and its exit status.
[* | args:ptr] -> [* | status:int]
word l2cov_run
    0 0 -1 0 -1 strlist_new 0
    let args all_ oa on_ la ln_ pos i in
        while i args strlist_len < do
            args i strlist_get
            let t tn in
                t tn "--all" streq if
                    1 all_!
                else
                    t tn "--file" streq if
                        1 i+!
                        i args strlist_len < if
                            args i strlist_get on_! oa!
                        end
                    elif t tn "--lcov" streq if
                        1 i+!
                        i args strlist_len < if
                            args i strlist_get ln_! la!
                        end
                    else
                        t tn is? ["-h" | "--help"] if __lc_usage puts 0 ret end
                        pos t tn strlist_push pos!
                    end
                end
            end
            1 i+!
        end
        pos strlist_len 0 == if __lc_usage puts 2 ret end
        4096 strbuf_new __lc_out!
        ln_ 0 > if 4096 strbuf_new else 0 end __lc_trace!
        pos 0 strlist_get
        pos strlist_len 1 > if pos 1 strlist_get else "l2cov.out" end
        __lc_load not if
            1 __lc_out @ strbuf_data __lc_out @ strbuf_len write_all ignore 1 ret
        end
        __lc_index
        on_ 0 >= if
            oa on_ __lc_absolute on_! oa!
        end
        __lc_stdlib
        # (the files in order of their paths)
        __lc_paths@ strlist_len dup da_new 0
        let sa sn nf order_ k in
            while k nf < do order_ k da_push order_! 1 k+! end
            order_ q( __lc_cmp ) da_sort_by drop
            0 0
            let ran total_ in
                0 k!
                while k nf < do
                    order_ k da_get sa sn all_ oa on_ __lc_file
                    total_+! ran+!
                    1 k+!
                end
                "total: " __lc_append ran __lc_int "/" __lc_append total_ __lc_int
                " lines (" __lc_append ran total_ __lc_percent "%)" __lc_put
            end
        end
        1 __lc_out @ strbuf_data __lc_out @ strbuf_len write_all ignore
        __lc_trace @ if
            la ln_ __lc_trace @ strbuf_data __lc_trace @ strbuf_len file_write if
                "l2cov: cannot write " ewrite_buf la ln_ eputs 1 ret
            end
        end
        0
    end
end

# l2cov_run on the program's arguments (after its name).
[*] -> [* | status:int]
word l2cov_main
    strlist_new 1
    let sl i in
        while i argc < do
            sl i arg strlist_push sl!
            1 i+!
        end
        sl l2cov_run
    end
end
