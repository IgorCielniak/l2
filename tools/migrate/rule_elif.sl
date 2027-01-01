# tools/migrate/rule_elif - the rule elif: else-if chains as elif (a part of
# tools/migrate/main.sl).

#
# Today's parser reads `else COND if` with the if on the else's line as
# an else-if chain one end closes; an if on a later line nests.  It also
# counts the ends that follow (up to the next definition starting in the
# first column) and adapts: a chain on one line followed by one end per
# block is nested blocks, and when too few ends follow, an end also closes
# the innermost if and else blocks still open.  With elif, `else ... if`
# always nests and needs its own end.  So, exactly as today's parser
# decides (l2s's --chain-report says it: for each else read, whether an if
# continued its chain; for each end, the blocks it closed besides its
# own):
#   - an else an if continued becomes elif (when every report of it says
#     so);
#   - an end that closed N blocks besides its own gets N ends after it
#     (" end" each, on its line).
# The reports are --report's files, or else each file compiled alone
# (l2s FILE --check --no-cache --chain-report=..., -j at a time, in the
# file's root-of): its reports and its imports' count, also when it fails
# after them.  An else in code no report covers, reports that disagree
# about a place, a report naming a place where the file has no such
# token, and an else and an if on one line of a string literal's text (an
# L2 program in a string) are listed, not rewritten.

global e_map:Map(int int)    # the records: (file << 40) | (offset << 1) | (1 for an end) -> value
                             # (an else's: 1 not continued, 2 continued; an end's: N << 4, 1 when
                             # readings disagree; 8 once the file's token took it)
global e_count:List(int)     # each file's records
global e_seen:List(int)      # each file's records its tokens took
global e_cache:Map(str int)  # a report's "BASE\tPATH" -> the file it names, or -1

# The compiles, by file.
global j_dir              # their reports' directory, and its length
global j_dir_n
global j_pid:List(Pid)    # the compile's pid (0: not running)
global j_start:List(int)  # when it started (monotonic ns)
global j_late:List(int)   # 1 when it ran past the time limit and was killed
global j_cwd              # where it ran (a string list)
global j_null:Fd          # /dev/null

# The file a report's path names (relative to base when not absolute),
# when it is one of the files migrated, else -1.
[*, base:ptr, base_len:int, path:ptr | path_len:int] -> [* | k:any]
word resolve-input
    let b bn p pn in
        64 strbuf_new b bn strbuf_append "\t" strbuf_append p pn strbuf_append strbuf_detach
        let ka kn in
            e_cache@ ka kn smap_find
            let v found in
                found if ka kn str_free v ret end
            end
            b bn p pn path_from
            let fa fn in
                fa fn realpath
                let ra rn err in
                    err 0 == if in_set@ ra rn smap_find not if drop -1 end else -1 end
                    ra rn str_free
                end
                fa fn str_free
            end
            let k in
                e_cache@ ka kn k smap_set drop
                ka kn str_free
                k
            end
        end
    end
end

# A record of file k: an else at offset (n 1 when an if continued its
# chain) or an end (n the blocks it closed besides its own).
[*, k:int, offset:int, end?:bool | n:int] -> [*]
word add-record
    let k o isn n in
        k 40 shl o 1 shl + isn +
        let key in
            e_map@ key hm_find
            let v found in
                found not if
                    e_count@ k over k da_get 1 + da_set_at
                    isn if n 4 shl elif n if 2 else 1 end
                else
                    isn if
                        v 4 shr n != if v 1 bor else v end
                    else
                        v n if 2 else 1 end bor
                    end
                end
                e_map@ key rot hm_set e_map!
            end
        end
    end
end

# A line of a report: "else\tPATH\tOFFSET\tCHAINED" or
# "ends\tPATH\tOFFSET\tN" (a place in no file, "?\t-1", is left out).
[*, line:ptr, line_len:int, base:ptr | base_len:int] -> [*]
word report-line
    let l ln b bn in
        l ln 9 split_char
        let f in
            f strlist_len 4 == if
                f 0 strlist_get "else" streq f 0 strlist_get "ends" streq
                let ise isn in
                    ise isn or if
                        f 2 strlist_get parse_int f 3 strlist_get parse_int
                        let off ok1 v ok2 in
                            ok1 ok2 and off 0 >= and if
                                b bn f 1 strlist_get resolve-input
                                dup 0 >= if off isn v add-record else drop end
                            end
                        end
                    end
                end
            end
            f strlist_free
        end
    end
end

# The records of a report file (the relative paths in it from base); 0
# when it cannot be read.
[*, path:ptr, path_len:int, base:ptr | base_len:int] -> [* | ok:bool]
word read-report
    let p pn b bn in
        p pn file_read if 2drop 0 ret end
        0
        let t tn i in
            while i tn < do
                t i + tn i - 10 index_of_byte
                dup 0 < if drop tn i - end
                let ll in
                    t i + ll b bn report-line
                    ll 1 + i+!
                end
            end
            t tn str_free
        end
        1
    end
end

# The file K.SUFFIX in the reports' directory (a new string).
[*, k:int, suffix:ptr | suffix_len:int] -> [*, addr:ptr | len:int]
word job-file
    let k s sn in
        64 strbuf_new j_dir @ j_dir_n @ strbuf_append "/" strbuf_append k strbuf_append_int
        s sn strbuf_append strbuf_detach
    end
end

# What compiling file k alone said (copied).
[*, k:int, addr:ptr | len:int] -> [*]
word set-status
    str_copy
    let k a n in
        in_status @ k 2 * a da_set_at
        in_status @ k 2 * 1 + n da_set_at
    end
end

# The compile of file k started (its report and its stderr in the
# reports' directory): 1, or 0 when it could not start.
[* | k:int] -> [* | started:int]
word job-start
    let k in
        in_reals@ k strlist_get
        let p pn in
            o_cwd @ if o_cwd @ o_cwd_n @ str_copy else p pn root-of end
            let c cn in
                j_cwd @ k 2 * c da_set_at j_cwd @ k 2 * 1 + cn da_set_at
                k ".rep" job-file
                let ra rn in
                    "--chain-report=" ra rn str_cat
                    let oa on in
                        o_l2s @ o_l2s_n @ cmd_new p pn cmd_arg "--check" cmd_arg "--no-cache" cmd_arg
                        oa on cmd_arg c cn cmd_cwd
                        oa on str_free
                    end
                    ra rn str_free
                end
                k ".err" job-file
                let ea en in
                    ea en O_WRONLY O_CREAT bor O_TRUNC bor O_CLOEXEC bor 420 open_file
                    dup if nip
                        strerror
                        let ma mn in
                            "cannot write " ea en str_cat ": " str_cat ma mn str_cat
                            2dup k -rot set-status str_free
                        end
                        ea en str_free cmd_free 0 ret
                    end drop
                    ea en str_free
                end
                let cmd fd in
                    cmd j_null@ j_null@ fd cmd_spawn_fds
                    cmd cmd_free
                    fd close ignore
                    dup if nip
                        strerror
                        let ma mn in
                            "cannot run " o_l2s @ o_l2s_n @ str_cat ": " str_cat ma mn str_cat
                            2dup k -rot set-status str_free
                        end
                        0 ret
                    end drop
                    j_pid@ k rot da_set_at
                    j_start@ monotonic_ns k swap da_set_at
                    1
                end
            end
        end
    end
end

# What a compiler's stderr says first: its first line with "error" in it,
# else its first line that is not blank (a part of the text, at most 200
# bytes).
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word first-error
    lines
    let sl in
        sl strlist_len for j in
            j sl swap strlist_get trim
            2dup "error" contains? if 200 min sl strlist_free ret end
            2drop
        end
        sl strlist_len for j in
            j sl swap strlist_get trim
            dup 0 > if 200 min sl strlist_free ret end
            2drop
        end
        sl strlist_free ""
    end
end

# The compile of file k ended with the exit code: its records added, and
# what it said when it failed.
[*, k:int | code:int] -> [*]
word job-done
    let k code in
        k ".rep" job-file
        let ra rn in
            j_cwd @ k strlist_get
            let c cn in
                ra rn c cn read-report
            end
            let ok in
                128 strbuf_new
                let sb in
                    j_late@ k da_get if
                        sb "l2s ran past the time limit (" strbuf_append o_timeout @ strbuf_append_int " s) and was killed" strbuf_append drop
                    else
                        code 0 != if
                            sb "l2s exited with " strbuf_append code strbuf_append_int drop
                            k ".err" job-file
                            let ea en in
                                ea en file_read 0 == if
                                    let ta tn in
                                        ta tn first-error dup if sb ": " strbuf_append -rot strbuf_append drop else 2drop end
                                        ta tn str_free
                                    end
                                else
                                    2drop
                                end
                                ea en str_free
                            end
                        end
                    end
                    ok not if
                        sb strbuf_len if sb "; " strbuf_append drop end
                        sb "l2s wrote no report" strbuf_append drop
                    end
                    sb strbuf_len if k sb strbuf_str set-status end
                    o_verbose @ if
                        64 strbuf_new "[l2s] " strbuf_append in_paths@ k strlist_get strbuf_append
                        ": " strbuf_append sb strbuf_len if sb strbuf_str else "ok" end strbuf_append
                        " (" strbuf_append monotonic_ns j_start@ k da_get - 1000000 / strbuf_append_int " ms)" strbuf_append
                        dup strbuf_str eputs strbuf_free
                    end
                    sb strbuf_free
                end
            end
            ra rn unlink ignore ra rn str_free
        end
        k ".err" job-file 2dup unlink ignore str_free
    end
end

# A compile that ended taken (1), or 0 when none had.
[*] -> [* | bool]
word job-reap
    -1 WNOHANG waitpid ignore
    let pid st in
        pid 0 <= if 0 ret end
        in_reals@ strlist_len for k in
            j_pid@ k da_get pid == if
                j_pid@ k 0 da_set_at
                k st exit_code job-done
                1 ret
            end
        end
        0
    end
end

# The compiles past the time limit killed.
[*] -> [*]
word job-check-time
    monotonic_ns
    let now in
        in_reals@ strlist_len for k in
            j_pid@ k da_get 0 > j_late@ k da_get not and if
                now j_start@ k da_get - o_timeout @ 1000000000 * > if
                    j_late@ k 1 da_set_at
                    j_pid@ k da_get SIGKILL kill ignore
                end
            end
        end
    end
end

# A dynamic array of n zeros.
[* | n:int] -> [* | da:ptr]
word zeros
    dup 16 max da_new swap
    for 0 da_push end
end

# Whether the compiler for the reports writes them: a file of one else
# compiled with --chain-report in the reports' directory, its report read
# (an l2s from after the layout rule for else-if chains was removed has no
# --chain-report).
[*] -> [* | ok:bool]
word reports?
    -1 ".sl" job-file -1 ".rep" job-file
    let sa sn ra rn in
        sa sn "word main 1 if 0 else 0 end end\n" file_write ignore
        o_l2s @ o_l2s_n @ cmd_new sa sn cmd_arg "--check" cmd_arg "--no-cache" cmd_arg
        "--chain-report=" ra rn str_cat
        let oa on in oa on cmd_arg oa on str_free end
        o_timeout @ 1000 * cmd_timeout
        dup cmd_capture
        let cmd oa on ea en code in
            cmd cmd_free oa on str_free ea en str_free
            code 0 == if
                ra rn file_read
                let ta tn err in
                    err 0 == and-if ta tn "else\t" starts_with? end
                    err 0 == if ta tn str_free end
                end
            else 0 end
        end
        sa sn str_free ra rn str_free
    end
end

# reports?, else (the compiler not given with --l2s) the same of the seed
# beside the program's tree, taken when it writes them; an error when no
# compiler does.
[*] -> [* | ok:bool]
word reporter?
    reports? if 1 ret end
    o_seed @ if
        o_l2s @ o_l2s_n @
        o_seed @ o_seed_n @ str_copy o_l2s_n! o_l2s!
        reports? if 2drop 1 ret end
        o_l2s @ o_l2s_n @ str_free o_l2s_n! o_l2s!
    end
    o_l2s @ o_l2s_n @ " writes no reports: the rule elif needs an l2s that reads else-if chains by layout (with --chain-report), from before that rule was removed (give it with --l2s)" str_cat
    2dup error str_free 0
end

# Each file compiled alone for its reports, o_jobs at a time.
[*] -> [*]
word compile-all
    in_reals@ strlist_len
    let n in
        "l2migrate-" mkdtemp
        let d dn err in
            err if d dn str_free "cannot make a temporary directory" error ret end
            j_dir d ! j_dir_n dn !
        end
        reporter? not if j_dir @ j_dir_n @ rm_tree ignore ret end
        n zeros j_pid! n zeros j_start! n zeros j_late!
        n 2 * zeros j_cwd!
        "/dev/null" O_RDWR O_CLOEXEC bor 0 open_file if drop -1 as Fd end j_null!
        0 0
        let next running in
            while next n < running 0 > or do
                running o_jobs @ < next n < and if
                    next job-start if 1 running+! end
                    1 next+!
                else
                    job-reap if
                        -1 running+!
                    else
                        job-check-time 5 sleep_ms
                    end
                end
            end
        end
        j_null@ close ignore
        j_dir @ j_dir_n @ rm_tree ignore
    end
end

# The compiler for the reports: the path (which's), absolute, since each
# file is compiled in its own root (the path freed).
[*, path:ptr | path_len:int] -> [*]
word set-l2s
    2dup path_abs
    let p pn a an in
        p pn str_free
        o_l2s a ! o_l2s_n an !
    end
end

# o_seed: the path (which's), absolute (the path freed).
[*, path:ptr | path_len:int] -> [*]
word set-seed
    2dup path_abs
    let p pn a an in
        p pn str_free
        o_seed a ! o_seed_n an !
    end
end

# The compiler for the reports: --l2s's, else selfhost/l2s in the
# repository the program was built in (or its seed, selfhost/seed/l2s,
# when selfhost/l2s writes no reports and the seed does), else l2s on PATH.
[*] -> [* | ok:bool]
word choose-l2s
    o_l2s @ if
        o_l2s @ o_l2s_n @ which if
            set-l2s 1 ret
        end
        2drop "no compiler at" o_l2s @ o_l2s_n @ error-of 0 ret
    end
    "/proc/self/exe" realpath
    let e en err in
        err 0 == if
            e en path_dir path_dir "selfhost/seed/l2s" path_join
            2dup which if set-seed else 2drop end str_free
            e en path_dir path_dir "selfhost/l2s" path_join
            2dup which if
                set-l2s str_free e en str_free 1 ret
            end
            2drop str_free
        end
        e en str_free
    end
    "l2s" which if set-l2s 1 ret end
    2drop o_optional @ if 0 ret end
    "no compiler: neither selfhost/l2s beside the program's directory nor l2s on PATH (give --l2s PATH)" error 0
end

# The reports: the --report files, or else each file compiled alone.
[*] -> [*]
word elif-prepare
    4096 hm_new e_map!
    in_reals@ strlist_len dup zeros e_count! zeros e_seen!
    64 smap_new e_cache!
    o_reports@ strlist_len 0 == if choose-l2s if compile-all end ret end
    o_reports@ strlist_len for i in
        o_reports@ i strlist_get o_rep_cwds@ i strlist_get read-report not if
            "cannot read the report" o_reports@ i strlist_get error-of
        end
    end
end

# The record's key, in the file being migrated.
[*, offset:int | end?:int] -> [* | key:int]
word elif-key swap 1 shl + cur_i @ 40 shl + end

# The record of an else (end? 0) or an end at offset.
[*, offset:int | end?:int] -> [*, value:any | found:bool]
word elif-lookup elif-key e_map@ swap hm_find end

# The record taken by the file's token.
[*, offset:int, end?:int | value:int] -> [*]
word elif-mark
    let o isn v in
        v 8 band if ret end
        e_map@ o isn elif-key v 8 bor hm_set e_map!
        e_seen@ cur_i @ over cur_i @ da_get 1 + da_set_at
    end
end

# Whether an if follows token i on its line.
[* | i:int] -> [* | bool]
word if-follows?
    let i in
        i tok-off line-of i 1 +
        let ln j in
            while j ntoks < do
                j tok-off line-of ln != if 0 ret end
                j "if" tok= if 1 ret end
                1 j+!
            end
            0
        end
    end
end

# An else (token i) no report covers: listed, with what may explain it.
[*, offset:int | i:int] -> [*]
word elif-unreported
    let o i in
        256 strbuf_new "no report covers this else" strbuf_append
        i tok-kind Kind.quoted == if " (in a quotation)" strbuf_append end
        e_count@ cur_i @ da_get 0 == if " (no report names this file)" strbuf_append end
        i if-follows? if "; an if follows it on its line" strbuf_append end
        in_status @ cur_i @ strlist_get
        let s sn in
            sn if "; compiling this file alone: " strbuf_append s sn strbuf_append end
        end
        strbuf_detach
        let ra rn in o ra rn undecided ra rn str_free end
    end
end

# An else (token i): elif when an if continued its chain.
[* | i:int] -> [*]
word elif-else
    let i in
        i tok-off
        let o in
            o 0 elif-lookup
            let v found in
                found not if o i elif-unreported ret end
                o 0 v elif-mark
                v 3 band 3 == if
                    o "conflicting reports: an if continued this else's chain in one reading and not in another" undecided ret
                end
                v 2 band if o 4 "elif" "else -> elif" edit end
            end
        end
    end
end

# Whether compiling the file being migrated alone failed with an error a
# file of words without main has not: the blocks its parser closed there
# may be its recovery's.
[*] -> [* | bool]
word cur-broken?
    in_status @ cur_i @ strlist_get
    let s sn in
        sn 0 == if 0 ret end
        s sn "emission-main-missing" contains? not
    end
end

# An end (token i): when it closed blocks besides its own, an end for
# each after it (in a file whose compile fails, listed: the program may
# be one that is to fail).
[* | i:int] -> [*]
word elif-end
    let i in
        i tok-off
        let o in
            o 1 elif-lookup
            let v found in
                found not if ret end
                o 1 v elif-mark
                v 1 band if
                    o "conflicting reports: the readings disagree on the blocks this end closes" undecided ret
                end
                v 4 shr
                let n in
                    n 0 > cur-broken? and if
                        o "an end that closed blocks besides its own, in a file whose compile fails: not rewritten" undecided ret
                    end
                    n 0 > if
                        64 strbuf_new 64 strbuf_new
                        let t d in
                            d "end -> end" strbuf_append drop
                            n for t " end" strbuf_append drop d " end" strbuf_append drop end
                            o 3 + 0 t strbuf_str d strbuf_str edit
                            t strbuf_free d strbuf_free
                        end
                    end
                end
            end
        end
    end
end

global s_base       # where the string's text starts in the file
global s_word       # the word being read in it (-1: none)
global s_else       # an else read on its line (-1: none)
global s_comment    # 1 in a comment, to its line's end

# The word read in a string's text (at addr) ends before byte j.
[*, addr:ptr | j:int] -> [*]
word str-word-end
    let a j in
        s_word @ 0 < if ret end
        a s_word @ + j s_word @ -
        let w wn in
            w wn "else" streq if s_word @ s_else! end
            w wn "if" streq s_else @ 0 >= and if
                s_base @ s_else @ + "a line of this string literal's text reads as an else-if chain (an L2 program in a string?): not rewritten" undecided
                -1 s_else!
            end
        end
        -1 s_word!
    end
end

# A line of a string's text ends before byte j.
[*, addr:ptr | j:int] -> [*]
word str-line-end
    str-word-end
    -1 s_else! 0 s_comment!
end

# A string literal (token i): each else with an if after it on a line of
# its text (an L2 program in a string, `\n` ending its lines too) listed,
# not rewritten.
[* | i:int] -> [*]
word elif-string
    let i in
        i tok-off 1 + s_base!
        cur_text @ s_base @ + i tok-len 2 - 0 max 0
        let a n j in
            -1 s_word! -1 s_else! 0 s_comment!
            while j n < do
                a j + u8@
                let c in
                    c '\\' == if
                        a n j 1 + 'n' lx-at? if a j str-line-end else a j str-word-end end
                        2 j+!
                        continue
                    end
                    c 10 == if a j str-line-end 1 j+! continue end
                    s_comment @ if 1 j+! continue end
                    c lx-space? c lx-single? or c '"' == or c '\'' == or c '`' == or if
                        a j str-word-end 1 j+! continue
                    end
                    c '#' == if a j str-word-end 1 s_comment! 1 j+! continue end
                    s_word @ 0 < if s_word j ! end
                    1 j+!
                end
            end
            a n str-word-end
        end
    end
end

# A record its file's tokens did not take (of the file being migrated):
# listed.
[*, key:int | value:int] -> [*]
word elif-stray
    let key v in
        key 40 shr cur_i @ == v 8 band 0 == and if
            key 0xffffffffff band 1 shr
            let o in
                o cur_text_n @ < if
                    o key 1 band if
                        "a report names an end here, but no end of the code starts here"
                    else
                        "a report names an else here, but no else of the code starts here"
                    end
                    undecided
                else
                    cur_text_n @ "a report names a place past the file's end" undecided
                end
            end
        end
    end
end

# The rule elif on the file being migrated.
[*] -> [*]
word elif-file
    ntoks for i in
        i "else" tok= if i elif-else end
        i "end" tok= if i elif-end end
        i tok-kind Kind.string == if i elif-string end
    end
    e_count@ cur_i @ da_get e_seen@ cur_i @ da_get > if
        e_map@ foreach elif-stray end
    end
end
