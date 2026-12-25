# lev_prof - what a run of the program cost, beside the text (a part of
# tools/lev.sl): :profile shows at each hot line and word its share of the
# time, :coverage the lines that did not run.
#
# The program is built in a terminal window, with -O3 --profile (or with
# --coverage), and run there; when it ended its l2prof.out (l2cov.out) is
# read with libs/l2prof.sl (libs/l2cov.sl).  An -O3 --profile program knows
# its samples' source lines by a hash of their text, so the optimized
# program is measured and a word inlined into another is still told apart.
#
# What a measurement (a Meas) says is of the text that was built; a line goes
# from there to where it is now through a Dsrc (lev_debug.sl), and what is
# said of a word goes when its text is another.

import stdlib.sl
import smap.sl
import hashmap.sl
import ../libs/l2prof.sl
import ../libs/l2cov.sl

const MS_PROF 1
const MS_COV 2

struct Meas
    field kind 8
    field total 8               # the samples (a millisecond each); the lines with code
    field ran 8                 # the lines that ran (coverage)
    field paths 8               # the files of the program (a string list), the file run the first,
    field texts 8               # and their texts as built
    field lines 8               # each file's lines, 0 or two cells a line: the samples taken in it, and in
                                # it or what it called; or 0 no code, 1 not run, 2 run
    field nlines 8              # how many lines each has
    field defs 8                # its definitions, as they come (a da of MDef)
    field first 8               # each file's first one (a da, the end after it)
    field srcs 8                # buffer, its file's index (-1: none of these) and its Dsrc, 3 cells each
end

# A definition: a word, an :asm word or a test.
struct MDef
    field file 8
    field from 8                # its lines (from 0), the first and the last
    field to 8
    field name 8                # its name (in the text kept)
    field namen 8
    field own 8                 # the samples taken in it (or its lines that ran), and in it or what
    field all 8                 # it called (or its lines with code)
    field stamp 8               # the last sample counted for it
    field test 8                # it is a test
    field ct 8                  # it is compiled only for the compiler (immediate, compile-only)
end

global g_ms_prof                # what is shown: :profile's, :coverage's (0: nothing)
global g_ms_cov
global g_ms_new                 # the one its program runs for now (0: none)
global g_ms_buf                 # its terminal's buffer
global g_ms_out                 # where its program is built (a string)
global g_ms_outn
global g_ms_had                 # the file its data goes to was there before
global g_ms_last                # the program measured last, for a file that is none
global g_ms_lastn
global g_ms_sb                  # a note's text
global g_ms_stamp               # counts the lines' samples: file and line -> the last sample

# ---------------------------------------------------------------------------
#  A program's files and their definitions
# ---------------------------------------------------------------------------

#ms-free [* | meas] -> [*]
word ms-free
    let m:Meas in
        m.paths@ strlist_len for i in m.paths@ i strlist_get str_free m.texts@ i strlist_get str_free end
        m.paths@ strlist_free m.texts@ strlist_free
        m.lines@ da_len for i in m.lines@ i da_get dup if hfree else drop end end
        m.lines@ da_free m.nlines@ da_free
        m.defs@ da_len for i in m.defs@ i da_get hfree end
        m.defs@ da_free m.first@ da_free
        m.srcs@ da_len 3 / for i in m.srcs@ i 3 * 2 + da_get dup if dsrc-free else drop end end
        m.srcs@ da_free
        m hfree
    end
end

#text-word [*, addr | len] -> [*, addr, len, word | word_len]
# The text after its first word (and the spaces before it), and the word.
word text-word
    while dup if over c@ 32 == else 0 end do 1 - swap 1 + swap end
    2dup 32 index_of_byte dup 0 < if drop dup end
    let a n k in a k + n k - a k end
end

#def-line [*, addr | len] -> [*, name, name_len | kind]
# The definition a line starts: its name, and 1 for a word, 2 an :asm word,
# 3 a test (its name with the quotes), 0 for none.
word def-line
    let a n in
        n 6 < if "" 0 ret end
        a c@ 33 < if "" 0 ret end
        a n text-word
        2dup "inline" streq if 2drop text-word end
        2dup "word" streq if 2drop text-word 2swap 2drop 1 ret end
        2dup ":asm" streq if 2drop text-word 2swap 2drop 2 ret end
        2dup "test" streq if 2drop
            while dup if over c@ 34 != else 0 end do 1 - swap 1 + swap end
            dup 2 < if 2drop "" 0 ret end
            over 1 + over 1 - 34 index_of_byte dup 0 < if drop 2drop "" 0 ret end
            2 + nip 3 ret
        end
        2drop 2drop "" 0
    end
end

#def-line-ends? [*, addr, len | kind] -> [* | flag]
# Whether the line that starts a definition ends it too.
word def-line-ends?
    2 == if rtrim "}" ends_with? ret end
    rtrim 2dup " end" ends_with? if 2drop 1 ret end
    # (word NAME ... end inline)
    " end " contains?
end

#ms-scan [*, meas | file] -> [*]
# The file's definitions, by their lines.
word ms-scan
    let m:Meas f in
        m.texts@ f strlist_get lines
        let ls in
            m.nlines@ ls strlist_len da_push m.nlines!
            m.lines@ 0 da_push m.lines!
            m.first@ m.defs@ da_len da_push m.first!
            0
            let i in
                while i ls strlist_len < do
                    ls i strlist_get def-line
                    let na nn k in
                        k if
                            i
                            ls i strlist_get k def-line-ends? not if
                                1 +
                                while dup ls strlist_len < if ls over strlist_get k 2 == if "}" else "end" end starts_with? not else 0 end do 1 + end
                                ls strlist_len 1 - min
                            end
                            let to in
                                MDef.size halloc
                                let d:MDef in
                                    d MDef.size 0 memset
                                    f d.file! i d.from! to d.to! na d.name! nn d.namen! k 3 == d.test!
                                    to 1 + ls strlist_len < if
                                        ls to 1 + strlist_get 2dup "immediate" starts_with? -rot "compile-only" starts_with? or d.ct!
                                    end
                                    m.defs@ d da_push m.defs!
                                end
                                to i!
                            end
                        end
                    end
                    i 1 + i!
                end
            end
            ls strlist_free
        end
    end
end

#ms-capture [* | kind] -> [* | meas]
# The files of the program analysed (its main file's document) as they are
# now on the disk.
word ms-capture
    Meas.size halloc
    let k m:Meas in
        m Meas.size 0 memset
        k m.kind!
        strlist_new m.paths! strlist_new m.texts!
        8 da_new m.lines! 8 da_new m.nlines! 64 da_new m.defs! 8 da_new m.first! 8 da_new m.srcs!
        ll_paths @ strlist_len for i in
            ll_paths @ i strlist_get
            let pa pn in
                pa pn file_read not if 2drop "" str_copy end
                let ta tn in m.texts@ ta tn strlist_push m.texts! end
                pa pn str_copy
                let ca cn in m.paths@ ca cn strlist_push m.paths! end
            end
            m i ms-scan
        end
        m.first@ m.defs@ da_len da_push m.first!
        m
    end
end

#ms-runs? [* | meas] -> [* | flag]
# Whether its first file is a program: it has a main, or tests.
word ms-runs?
    let m:Meas in
        m.first@ da_len 2 < if 0 ret end
        m.first@ 1 da_get for i in
            m.defs@ i da_get
            let d:MDef in d.test@ if 1 ret end d.name@ d.namen@ "main" streq if 1 ret end end
        end
        0
    end
end

#ms-def-at [*, meas, file | line] -> [* | def]
# The definition the file's line is in, or 0.
word ms-def-at
    let m:Meas f l in
        m.first@ f da_get m.first@ f 1 + da_get
        let lo hi in
            while lo hi < do
                lo hi + 2 /
                let mid in m.defs@ mid da_get MDef.from@ l <= if mid 1 + lo! else mid hi! end end
            end
            lo m.first@ f da_get == if 0 ret end
            m.defs@ lo 1 - da_get
            dup MDef.to@ l < if drop 0 end
        end
    end
end

#ms-line [*, meas, file | line] -> [* | cells]
# The two cells of the file's line, made when it has none yet.
word ms-line
    let m:Meas f l in
        m.lines@ f da_get dup 0 == if
            drop m.nlines@ f da_get 1 + 16 *
            let n in n halloc dup n 0 memset end
            dup m.lines@ swap f da_set
        end
        l m.nlines@ f da_get min 0 max 16 * +
    end
end

#ms-std? [*, meas | file] -> [* | flag]
# Whether the file is one of the standard library's.
word ms-std?
    let m:Meas f in
        "stdlib/" root-file
        let ra rn in m.paths@ f strlist_get ra rn starts_with? ra rn str_free end
    end
end

# ---------------------------------------------------------------------------
#  A program's samples and its points
# ---------------------------------------------------------------------------

#ms-names [* | meas] -> [* | map]
# The definitions by their names (the newest of a name), a private one's
# (__NAME) with its file's before it (FILE:__NAME), as the profile has them.
word ms-names
    1024 smap_new
    let m:Meas map in
        m.defs@ da_len for i in
            m.defs@ i da_get
            let d:MDef in
                d.name@ d.namen@ "__" starts_with? if
                    m.paths@ d.file@ strlist_get path_base_of ":" str_cat 2dup d.name@ d.namen@ str_cat 2swap str_free
                    let na nn in map na nn d smap_set map! na nn str_free end
                else map d.name@ d.namen@ d smap_set map! end
            end
        end
        map
    end
end

#ms-count [*, meas, names, keys | sample] -> [*]
# A sample counted: for the line and the word it ran in, and for all it was
# called from.
word ms-count
    let m:Meas names keys s in
        s l2prof_frames for k in
            s k l2prof_frame
            let na nn key in
                0
                key if keys key hm_get not if drop -1 end nip else -1 end
                let d at in
                    at 0 >= if
                        at 32 shr at 0xffffffff band
                        let f l in
                            m f l ms-line
                            let c in
                                k 0 == if c @ 1 + c swap ! end
                                g_ms_stamp @ at hm_get not if drop -1 end nip s != if
                                    g_ms_stamp @ at s hm_set g_ms_stamp!
                                    c 8 + @ 1 + c 8 + swap !
                                end
                            end
                            m f l ms-def-at d!
                        end
                    end
                    names na nn smap_get not if drop 0 end nip
                    let e in
                        # (the line's word first: one inlined is in another's code)
                        d 0 == if e d! end
                        k 0 == if d if d MDef.own@ 1 + d swap MDef.own! end end
                        2 for i in
                            i if e else d end
                            dup if
                                let x:MDef in
                                    x.stamp@ s 1 + != if s 1 + x.stamp! x.all@ 1 + x.all! end
                                end
                            else drop end
                        end
                    end
                end
            end
        end
    end
end

#ms-profile-read [* | meas] -> [* | ok]
# The program's l2prof.out read into the measurement.
word ms-profile-read
    let m:Meas in
        g_ms_out @ g_ms_outn @ "l2prof.out" l2prof_load
        dup if
            1 == if "profile: no samples (the program ran for less than a millisecond, or took the SIGPROF timer itself)" else "profile: the program's symbols cannot be read (nm)" end say-err
            l2prof_free 0 ret
        end drop
        m ms-names 4096 hm_new
        let names keys in
            # (a key two lines have is the first's)
            m.paths@ strlist_len for f in
                m.paths@ f strlist_get m.texts@ f strlist_get l2prof_line_keys
                let ks in
                    ks da_len for l in
                        keys ks l da_get hm_has? not nip if keys ks l da_get f 32 shl l bor hm_set keys! end
                    end
                    ks da_free
                end
            end
            4096 hm_new g_ms_stamp!
            l2prof_samples m.total!
            m.total@ for s in m names keys s ms-count end
            g_ms_stamp @ hm_free names smap_free keys hm_free
        end
        l2prof_free
        1
    end
end

#ms-coverage-read [* | meas] -> [* | ok]
# The program's points read into the measurement.
word ms-coverage-read
    let m:Meas in
        g_ms_out @ g_ms_outn @ "l2cov.out" l2cov_load not if
            "coverage: no l2cov.out: the program did not start" say-err l2cov_free 0 ret
        end
        l2cov_points for i in
            i l2cov_point
            let pa pn l ran in
                pa pn path_abs
                let xa xn in
                    m.paths@ xa xn strlist_index_of
                    let f in
                        f 0 >= l 0 > and if m f l 1 - ms-line let c in c @ ran if 2 else 1 end max c swap ! end end
                    end
                    xa xn str_free
                end
            end
        end
        l2cov_free
        # (the words' lines, and all the program's own)
        m.paths@ strlist_len for f in
            m f ms-std?
            let std in
                m.lines@ f da_get if
                    m.nlines@ f da_get for l in
                        m f l ms-line @
                        let v in
                            v if
                                std not if m.total@ 1 + m.total! v 2 == if m.ran@ 1 + m.ran! end end
                                m f l ms-def-at
                                let d:MDef in d if d.all@ 1 + d.all! v 2 == if d.own@ 1 + d.own! end end end
                            end
                        end
                    end
                end
            end
        end
        1
    end
end

# ---------------------------------------------------------------------------
#  The lists
# ---------------------------------------------------------------------------

#percent [*, sb, part | whole] -> [* | sb]
# "12.3%".
word percent
    let p w in
        p 1000 * w 1 max 2 / + w 1 max /
        let t in t 10 / strbuf_append_int 46 strbuf_append_char t 10 % strbuf_append_int 37 strbuf_append_char end
    end
end

#ms-never? [*, meas | def] -> [* | flag]
# Whether the program had none of the word's code (nothing called it), in a
# file of which it had some.
word ms-never?
    let m:Meas d:MDef in
        d.all@ d.ct@ or if 0 ret end
        m.lines@ d.file@ da_get 0 !=
    end
end

#ms-now-line [*, meas, file | line] -> [* | line]
# Where the file's line is now, when a buffer has the file.
word ms-now-line
    let m:Meas f l in
        m.srcs@ da_len 3 / for i in
            m.srcs@ i 3 * 1 + da_get f == if m.srcs@ i 3 * 2 + da_get l dsrc-now ret end
        end
        l
    end
end

#ms-by-own [*, a | b] -> [* | order]
word ms-by-own MDef.own@ swap MDef.own@ - end

#ms-list [* | meas] -> [*]
# What the measurement says on the quickfix list: the words by their time,
# or those with lines that did not run.
word ms-list
    let m:Meas in
        m.kind@ MS_PROF == if "profile" else "coverage" end qf-clear
        m.kind@ MS_PROF == if
            m.defs@ da_clone q( ms-by-own ) da_sort_by
            let ds in
                ds da_len 200 min for i in
                    ds i da_get
                    let d:MDef in
                        d.own@ 1000 * m.total@ 2 * >= d.own@ 0 > and if
                            64 strbuf_new
                            let sb in
                                sb d.own@ m.total@ percent "  " strbuf_append d.own@ strbuf_append_int " ms" strbuf_append
                                d.all@ d.own@ > if "  (" strbuf_append d.all@ m.total@ percent " with its calls)" strbuf_append end
                                "  " strbuf_append d.name@ d.namen@ strbuf_append sb!
                                m.paths@ d.file@ strlist_get m d.file@ d.from@ ms-now-line 1 + 1 sb strbuf_str qf-add
                                sb strbuf_free
                            end
                        end
                    end
                end
                ds da_free
            end
        else
            m.defs@ da_len for i in
                m.defs@ i da_get
                let d:MDef in
                    d.own@ d.all@ < m d ms-never? or if m d.file@ ms-std? not else 0 end if
                        64 strbuf_new
                        let sb in
                            d.own@ 0 == if sb "never ran" strbuf_append else
                                sb d.all@ d.own@ - strbuf_append_int " of " strbuf_append d.all@ strbuf_append_int
                                " lines did not run" strbuf_append
                            end
                            "  " strbuf_append d.name@ d.namen@ strbuf_append sb!
                            d.from@ d.all@ if while m d.file@ 2 pick ms-line @ 1 != do 1 + end end
                            let l in m.paths@ d.file@ strlist_get m d.file@ l ms-now-line 1 + 1 sb strbuf_str qf-add end
                            sb strbuf_free
                        end
                    end
                end
            end
        end
        qf-refresh
    end
end

#ms-say [* | meas] -> [*]
# What was measured, in a line.
word ms-say
    96 strbuf_new
    let m:Meas sb in
        m.kind@ MS_PROF == if
            sb "profile: " strbuf_append m.total@ strbuf_append_int " ms" strbuf_append sb!
            0
            let top in
                m.defs@ da_len for i in m.defs@ i da_get let d:MDef in d.own@ top if top MDef.own@ else 0 end > if d top! end end end
                top if sb ", " strbuf_append top MDef.own@ m.total@ percent " in " strbuf_append top MDef.name@ top MDef.namen@ strbuf_append sb! end
            end
        else
            sb "coverage: " strbuf_append m.ran@ strbuf_append_int " of " strbuf_append m.total@ strbuf_append_int " lines ran (" strbuf_append
            m.ran@ m.total@ percent ")" strbuf_append sb!
        end
        sb strbuf_str say sb strbuf_free
    end
end

# ---------------------------------------------------------------------------
#  Running
# ---------------------------------------------------------------------------

#analyse-path [*, path | path_len] -> [* | ok]
# A file analysed in place of the current buffer's (whose analysis is made
# again when it is asked for).
word analyse-path
    let pa pn in
        pa pn file_read not if 2drop 0 ret end
        let ta tn in
            tn 1 + halloc
            let ca in
                ca ta tn memcpy 2drop ta tn str_free
                pa pn str_copy
                let xa xn in
                    xa xn ca tn ll_reanalyse
                    g_ana_path @ if g_ana_path @ g_ana_pathn @ str_free end
                    xa g_ana_path! xn g_ana_pathn!
                    g_ana_text @ if g_ana_text @ hfree end
                    ca g_ana_text! tn g_ana_textn! tn 1 + g_ana_cap!
                    0 g_ana_buf! kinds-forget
                end
            end
        end
        1
    end
end

#ms-write [*] -> [* | ok]
# The program's files that have changes written.
word ms-write
    1
    let ok in
        g_bufs @ da_len for i in
            g_bufs @ i da_get
            let b in
                b git-file? if b l2-file? b Buf.tb@ tb_modified? and else 0 end if
                    b buf-abs
                    let pa pn in
                        ll_paths @ pa pn strlist_index_of 0 >= if b buf-write not if 0 ok! end end
                        pa pn str_free
                    end
                end
            end
        end
        ok
    end
end

#ms-start [*, kind, args | args_len] -> [*]
# The program measured: the current file (one that is no program: the one
# measured last), its changes written, built and run in a window.
word ms-start
    let k aa an in
        g_ms_new @ if "a program is measured already (:profile stop ends it)" say-err ret end
        cbuf l2-file? not if k MS_PROF == if "profile: not an L2 file" else "coverage: not an L2 file" end say-err ret end
        # (from anew: another file of it may have changed)
        0 g_ana_buf! analyse not ms-write not or if ret end
        k ms-capture
        let m:Meas in
            m ms-runs? not g_ms_last @ 0 != and if
                g_ms_last @ g_ms_lastn @ analyse-path if ms-write not if m ms-free ret end m ms-free k ms-capture m! end
            end
            m ms-runs? not if m ms-free "the file has no main and no tests" say-err ret end
            g_ms_last @ if g_ms_last @ g_ms_lastn @ str_free end
            m.paths@ 0 strlist_get str_copy g_ms_lastn! g_ms_last!
            m aa an ms-spawn
        end
    end
end

#ms-spawn [*, meas, args | args_len] -> [*]
word ms-spawn
    let m:Meas aa an in
        find-compiler
        run-output "-m" str_cat g_ms_outn! g_ms_out!
        g_ms_out @ g_ms_outn @ unlink ignore
        m.kind@ MS_PROF ==
        let prof in
            prof if "l2prof.out" else "l2cov.out" end is_file? g_ms_had!
            "sh" cmd_new "-c" cmd_arg
            prof if "\"$0\" \"$1\" -O3 --profile -o \"$2\" && o=$2 && shift 2 && exec \"$o\" \"$@\""
            else "\"$0\" \"$1\" --coverage -o \"$2\" && o=$2 && shift 2 && exec \"$o\" \"$@\"" end cmd_arg
            g_compiler @ g_compiler_n @ cmd_arg m.paths@ 0 strlist_get cmd_arg g_ms_out @ g_ms_outn @ cmd_arg
            aa an split_ws let ws in ws strlist_len for i in ws i strlist_get cmd_arg end ws strlist_free end
            prof if "[profiled] " else "[covered] " end m.paths@ 0 strlist_get path_base_of str_cat
            let cmd na nn in
                g_ms_buf @ if g_ms_buf @ dbg-term-close 0 g_ms_buf! end
                m g_ms_new!
                g_win @ cbuf
                let w b in
                    cmd na nn term-start na nn str_free
                    cbuf term? not if m ms-free 0 g_ms_new! ret end
                    cbuf g_ms_buf!
                    g_win @ w == if w b win-show else
                        NK_ROWS 0 win-to-edge NK_ROWS g_scr @ tui_rows 5 / 3 max win-resize
                        w g_win!
                    end
                end
            end
            prof if "profile: building" else "coverage: building" end say
            # (no loop: waited for)
            g_headless @ if
                g_ms_buf @
                let b in 60 for i in b Buf.term@ Term.done@ if break end 1000 b Buf.term@ swap Term.wait! b term-pump end end
                g_ms_buf @ if g_ms_buf @ Buf.term@ Term.done@ if g_ms_buf @ ms-ended end end
            end
        end
    end
end

#ms-fit [*] -> [*]
# The program ended: its window made as high as its output needs (a sixth
# of the screen at most), the list's as its entries do, the text's has the
# rest.
word ms-fit
    0 qf-window
    let t q in
        g_wins @ da_len for i in g_wins @ i da_get dup Win.buf@ g_ms_buf @ == if t! else drop end end
        t 0 == q 0 == or if ret end
        t Win.buf@ Buf.tb@ tb_line_count g_scr @ tui_rows 6 / min 3 max
        g_qf @ da_len 10 min 2 max
        g_win @
        let th qh w in
            # (the lower one first: what it gives goes to the other, and from
            # there to the text)
            t Win.row@ q Win.row@ > if t th q qh else q qh t th end
            let lo loh up uph in
                lo g_win! NK_ROWS loh win-resize layout-all
                w g_win! up Win.h@ uph > if NK_ROWS w Win.h@ up Win.h@ + uph - win-resize end
            end
        end
    end
end

#ms-ended [* | buf] -> [*]
# A terminal's program ended: when it was measured, what it cost is shown.
word ms-ended
    g_ms_buf @ != g_ms_new @ 0 == or if ret end
    g_ms_new @
    let m:Meas in
        0 g_ms_new!
        g_ms_out @ g_ms_outn @ is_file? not if
            m ms-free "the build failed: see the program's window" say-err ret
        end
        m.kind@ MS_PROF == if m ms-profile-read else m ms-coverage-read end
        g_ms_had @ not if m.kind@ MS_PROF == if "l2prof.out" else "l2cov.out" end unlink ignore end
        g_ms_out @ g_ms_outn @ unlink ignore
        g_ms_out @ g_ms_outn @ ".covmap" str_cat 2dup unlink ignore str_free
        not if m ms-free ret end
        m.kind@ MS_PROF == if g_ms_prof @ m g_ms_prof! else g_ms_cov @ m g_ms_cov! end
        dup if ms-free else drop end
        m ms-list
        # (typing is not disturbed: the list is there for :copen then)
        g_mode @ M_NORMAL == if ex-copen ms-fit end
        m ms-say
    end
end

#ms-drop-buf [* | buf] -> [*]
# A buffer goes away.
word ms-drop-buf
    let b in
        b g_ms_buf @ == b 0 != and if 0 g_ms_buf! g_ms_new @ if g_ms_new @ ms-free 0 g_ms_new! end end
        2 for i in
            i if g_ms_prof @ else g_ms_cov @ end
            let m:Meas in
                m if
                    m.srcs@ da_len 3 / for j in
                        m.srcs@ j 3 * da_get b == if
                            m.srcs@ j 3 * 2 + da_get dup if dsrc-free else drop end
                            m.srcs@ 0 j 3 * da_set m.srcs@ -1 j 3 * 1 + da_set m.srcs@ 0 j 3 * 2 + da_set
                        end
                    end
                end
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Beside the text
# ---------------------------------------------------------------------------

#ms-src [*, meas | buf] -> [* | at]
# Where the buffer's file stands in the measurement's srcs, or -1.
word ms-src
    let m:Meas b in
        m.srcs@ da_len 3 / for i in
            m.srcs@ i 3 * da_get b == if m.srcs@ i 3 * 1 + da_get 0 < if -1 else i 3 * end ret end
        end
        b git-file? if b l2-file? else 0 end not if -1 ret end
        b buf-abs
        let pa pn in
            m.paths@ pa pn strlist_index_of pa pn str_free
            let f in
                f 0 >= if m.texts@ f strlist_get str_copy b -rot dsrc-new else 0 end
                let s in m.srcs@ b da_push f da_push s da_push m.srcs! end
                f 0 < if -1 else m.srcs@ da_len 3 - end
            end
        end
    end
end

#ms-at [*, meas, buf | line] -> [*, file | line]
# The line of the text built the buffer's line is, -1 for one that is new or
# in a word that has another text now.
word ms-at
    let m:Meas b l in
        m b ms-src
        let at in
            at 0 < if -1 -1 ret end
            m.srcs@ at 1 + da_get m.srcs@ at 2 + da_get
            let f s:Dsrc in
                s l dsrc-built
                let o in
                    o 0 < if f -1 ret end
                    m f o ms-def-at
                    let d:MDef in
                        d if s d.from@ d.to@ dsrc-same? not if f -1 ret end end
                    end
                    f o
                end
            end
        end
    end
end

#dsrc-same? [*, src, from | to] -> [* | flag]
# Whether the lines of the text built are all still there, one after the
# other.
word dsrc-same?
    let s:Dsrc a b in
        s dsrc-map if 1 ret end
        # (all in what both texts start with, or in what they end with)
        b s.head@ < a s.head@ s.b2c@ da_len + >= or if 1 ret end
        s a dsrc-now
        let c in
            s b dsrc-now c - b a - != if 0 ret end
            b a - 1 + for i in s c i + dsrc-built a i + != if 0 ret end end
        end
        1
    end
end

#ms-weight [*, part | whole] -> [* | colour]
# How a share is drawn: from 15% red, from 4% yellow, else dim (0).
word ms-weight
    let p w in p 100 * w 15 * >= if TUI_RED ret end p 100 * w 4 * >= if TUI_YELLOW ret end 0 end
end

#ms-share [*, sb, own, all | total] -> [* | sb]
# "12.0%  39 ms, 45.1% with its calls".
word ms-share
    let sb own all total in
        own 100 * total >= own 0 > and if
            sb own total percent "  " strbuf_append own strbuf_append_int " ms" strbuf_append sb!
            all own - 100 * total >= if sb ", " strbuf_append all total percent " with its calls" strbuf_append sb! end
        elif all 100 * total >= all 0 > and if
            sb all total percent " with its calls" strbuf_append sb!
        end
        sb
    end
end

#ms-note [*, buf | line] -> [*, addr, len | colour]
# What the measurements say of the line (0: dim): of a definition's first
# line what the whole of it took, or that it never ran.
word ms-note
    g_ms_prof @ g_ms_cov @ bor 0 == if 2drop "" 0 ret end
    g_ms_sb @ 0 == if 64 strbuf_new g_ms_sb! end
    g_ms_sb @ strbuf_reset 0
    let b l sb c in
        g_ms_prof @
        let m:Meas in
            m if
                m b l ms-at
                let f o in
                    o 0 >= if
                        m f o ms-def-at
                        let d:MDef in
                            d if d.from@ o == else 0 end if
                                d.all@ 100 * m.total@ >= d.all@ 0 > and if
                                    sb d.test@ if "test " else "word " end strbuf_append d.own@ d.all@ m.total@ ms-share sb!
                                    d.own@ m.total@ ms-weight c!
                                end
                                # (a word on a line of its own: said of it all)
                                d.to@ o == if sb strbuf_str c ret end
                            end
                        end
                        m.lines@ f da_get if
                            m f o ms-line
                            let x in
                                sb strbuf_len 0 > x 8 + @ 0 > and if sb "  line " strbuf_append sb! end
                                sb x @ x 8 + @ m.total@ ms-share sb!
                                x @ m.total@ ms-weight dup if c! else drop end
                            end
                        end
                    end
                end
            end
        end
        g_ms_cov @
        let m:Meas in
            m if
                m b l ms-at
                let f o in
                    o 0 >= if
                        m f o ms-def-at
                        let d:MDef in
                            d if d.from@ o == if d.own@ d.all@ < m d ms-never? or else 0 end else 0 end if
                                sb strbuf_len if sb "  " strbuf_append sb! end
                                d.own@ 0 == if
                                    sb "never ran" strbuf_append sb! TUI_RED c!
                                else
                                    sb d.own@ strbuf_append_int " of " strbuf_append d.all@ strbuf_append_int " lines ran" strbuf_append sb!
                                end
                            end
                        end
                    end
                end
            end
        end
        sb strbuf_str c
    end
end

#ms-sign [*, buf | line] -> [*, addr, len | colour]
# The line's mark in the margin: it did not run, or it is hot.
word ms-sign
    let b l in
        g_ms_cov @
        let m:Meas in
            m if
                m b l ms-at
                let f o in o 0 >= if m.lines@ f da_get if m f o ms-line @ 1 == if "✗" TUI_RED ret end end end end
            end
        end
        g_ms_prof @
        let m:Meas in
            m if
                m b l ms-at
                let f o in
                    o 0 >= if m.lines@ f da_get if
                        m f o ms-line @ m.total@ ms-weight dup if "▌" rot ret end drop
                    end end
                end
            end
        end
        "" 0
    end
end

#ms-signs? [* | buf] -> [* | flag]
# Whether the buffer's lines may have marks.
word ms-signs?
    let b in
        g_ms_prof @ if g_ms_prof @ b ms-src 0 >= if 1 ret end end
        g_ms_cov @ if g_ms_cov @ b ms-src 0 >= if 1 ret end end
        0
    end
end

# ---------------------------------------------------------------------------
#  The commands
# ---------------------------------------------------------------------------

#ms-command [* | kind] -> [*]
# :profile and :coverage.
word ms-command
    let k in
        k MS_PROF == if g_ms_prof else g_ms_cov end ex-arg
        let at a n in
            a n "off" streq if at @ if at @ ms-free at 0 ! else "nothing measured is shown" say end ret end
            a n "list" streq if
                at @ 0 == if "nothing measured: :profile (:coverage) runs the program" say-err ret end
                at @ ms-list ex-copen at @ ms-say ret
            end
            a n "stop" streq if
                g_ms_new @ 0 == if "no program is measured now" say-err ret end
                g_ms_buf @ 3 key-bytes term-send ret
            end
            a n "-- " starts_with? if a 3 + a! n 3 - n! end
            k a n ms-start
        end
    end
end

#ex-profile [*] -> [*]
word ex-profile MS_PROF ms-command end command "profile"

#ex-coverage [*] -> [*]
word ex-coverage MS_COV ms-command end command "coverage"

#ms-cmd-docs [*] -> [*]
word ms-cmd-docs
    "profile" ":profile [ARGS|list|stop|off]" "the L2 file (or its tests) built with -O3 --profile and run with ARGS in a window; then each hot line and word has its share of the time and its milliseconds beside it, and the quickfix list the words by their time.  A file that is no program: the one measured last again.  list: the list again; stop: the program ended now (what it did so far is shown); off: nothing shown" doc-cmd
    "coverage" ":coverage [ARGS|list|stop|off]" "the same built with --coverage: the lines that did not run are marked, the words with such lines on the quickfix list" doc-cmd
end

#help-profiling [* | sb] -> [* | sb]
# The profiling topic's text.
word help-profiling
    "PROFILING

:profile builds the L2 file as l2s -O3 --profile does and runs it in a
window at the bottom (i there types to it).  A file of tests runs its
tests; one with neither runs the program measured last.  The program is
sampled each millisecond of its CPU time, and when it ended the text shows
where it was:

" strbuf_append
    "12.0%  39 ms" "at a line's end: the share of the time spent in its own code" help-row
    "45.1% with its calls" "with what it called" help-row
    "word 12.0%  39 ms" "at a definition's first line: the whole of it (inlined into others too)" help-row
    "▌" "in the margin: a hot line, red from 15%, yellow from 4%" help-row
    "
The quickfix list has the words by their own time, the standard library's
too: Enter goes there (:profile list shows it again).  What is said of a
word stays right while other text is edited, and goes when its own text
changes (u brings it back).  :profile off takes all of it away.  A program
that runs on: :profile stop (or Ctrl-C in its window) ends it.

COVERAGE

:coverage builds with --coverage and marks what did not run:

" strbuf_append
    "✗" "in the margin: the line did not run" help-row
    "never ran" "at a definition's first line; or how many of its lines ran" help-row
    "
The quickfix list has the program's own words that have such lines.

COMMANDS
" strbuf_append
    "profile coverage" help-cmds-of
end
