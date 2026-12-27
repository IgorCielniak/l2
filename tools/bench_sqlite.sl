# stdlib/sqlite.sl and sqlite_write.sl against SQLite's own library: the
# same work on the same files, by tools/bench/sqlite_speed.sl (L2) and
# tools/bench/c/sqlite_speed.c (prepared statements, built with cc -O2).
#
#   build/bench_sqlite                      # every case, the best of 3 runs
#   build/bench_sqlite -n 5 scan-int order  # only these, the best of 5
#   build/bench_sqlite --json out.json      # also write the results
#
# Both have the same page size, 64 MB of page cache, a DELETE journal and
# wait for the disk as often: insert-each as synchronous FULL (sq_full_sync),
# insert-each-extra as EXTRA, which is what L2 does when nothing is said; the
# others commit once, SQLite with FULL.  The files are in the kernel's memory.  The runs take
# turns.  Time is the processor's, the program's own and the kernel's for it
# together (how it is split between the two is sampled, so neither alone can
# be compared), and the wall's, which a busy machine and the disk make
# uncertain.  A ratio below 1 is L2 being faster.
#
# Each pair must come to the same number (what was read), and leave files
# with the same rows, the same order in each index, and no fault for
# SQLite's integrity_check; else the run fails.
#
# The cases q-... are SELECTs over a million rows with an index: SQLite's
# prepared, L2's by the database viewer's libs/dbview_sql.sl, which keeps the
# answer in memory; both read each value of it.
#
# Needs cc and libsqlite3.so.0 (its header is not needed).

import stdlib.sl
import str.sl
import strbuf.sl
import dyn_arr.sl
import fs.sl
import linux.sl
import process.sl
import argparse.sl
import json.sl
import float.sl
import fmt.sl

const DIR "build/bench_sqlite.d"
const CASES "open scan-int scan-text scan-all scan-last scan-long scan-million order find-rowid find-int find-text range count insert-each insert-each-extra insert insert-auto insert-1-index insert-3-indexes insert-random insert-million insert-long update update-index delete index-int index-real index-text index-mixed index-unique index-million q-count q-sums q-where q-distinct q-join q-join-range q-join-few q-join-rowid q-join-index q-join-left q-join-three q-count-distinct q-count-distinct-any q-order q-sort q-all q-group q-group-int q-group-first q-range"

struct Times
    field cpu i64
    field wall i64
    field check i64
end

#fail-run [*, text:str] -> [*]
word fail-run "bench_sqlite: " ewrite_buf eputs 1 exit end

#must-run [*, line:str] -> [*, out | out_len]
# Runs a command (its words split at spaces): what it printed.
word must-run
    let line:str in
        line split_ws let words in
            words 0 strlist_get cmd_new let cmd in
                words strlist_len 1 - for i in cmd words i 1 + strlist_get cmd_arg drop end
                cmd cmd_capture let out:str err:str code in
                    code if line err "%s\n%s" sprintf fail-run end
                    err str_free cmd cmd_free words strlist_free
                    out
                end
            end
        end
    end
end

#run-case [*, who:str, name:str | best:Times] -> [*]
# Runs a case once and keeps the least times.
word run-case
    let who:str name:str best:Times in
        DIR who name DIR "%s/%s %s %s" sprintf let line:str in
            line must-run let out:str in
                out split_ws let n in
                    n 0 strlist_get parse_int drop n 1 strlist_get parse_int drop n 2 strlist_get parse_int drop
                    let cpu wall check in
                        best.cpu@ cpu min best.cpu! best.wall@ wall min best.wall! check best.check!
                    end
                    n strlist_free
                end
                out str_free
            end
            line str_free
        end
    end
end

#same-files [*, name:str] -> [*]
# What both wrote is the same.
word same-files
    let name:str in
        DIR DIR "%s/sqlite verify %s sqlite_w.db" sprintf must-run
        DIR DIR "%s/sqlite verify %s l2_w.db" sprintf must-run let a:str b:str in
            a b streq a "ok" starts_with? and not if name a b "%s: the files differ\n%s%s" sprintf fail-run end
            a str_free b str_free
        end
    end
end

#ms [* | us:int] -> [* | x:float]
word ms int>float 1000.0 f/ end

#ratio [*, a:int | b:int] -> [* | x:float]
word ratio let a b in a int>float b 1 max int>float f/ end end

#new-times [*] -> [* | t:Times]
word new-times Times.size halloc as Times let t:Times in 1 62 shl t.cpu! 1 62 shl t.wall! 0 t.check! t end end

#bench-case [*, name:str, runs:int | results:ptr] -> [* | logratio:float]
# Times a case, prints its line and adds it to the results.
word bench-case
    let name:str runs results in
        new-times new-times let c:Times l2:Times in
            runs for i in
                i 1 band if "sqlite" name c run-case "l2" name l2 run-case
                else "l2" name l2 run-case "sqlite" name c run-case end
            end
            c.check@ l2.check@ != if name c.check@ l2.check@ "%s: SQLite comes to %d, L2 to %d" sprintf fail-run end
            name "insert" starts_with? name "update" starts_with? or name "delete" starts_with? or name "index" starts_with? or if
                name same-files
            end
            name c.cpu@ ms l2.cpu@ ms l2.cpu@ c.cpu@ ratio c.wall@ ms l2.wall@ ms l2.wall@ c.wall@ ratio
            "%-20s %9.1f %9.1f %6.2f %11.1f %9.1f %6.2f\n" printf
            results name json_new_object
                "sqlite_cpu_us" c.cpu@ json_new_int json_set "l2_cpu_us" l2.cpu@ json_new_int json_set
                "sqlite_wall_us" c.wall@ json_new_int json_set "l2_wall_us" l2.wall@ json_new_int json_set
            json_set drop
            l2.cpu@ c.cpu@ ratio flog
            c hfree l2 hfree
        end
    end
end

#children-us [*] -> [* | us:int]
# The processor time of the programs that ran so far.
word children-us
    144 halloc let r in
        -1 r syscall.getrusage drop
        r @ r 16 + @ + 1000000 * r 8 + @ + r 24 + @ +
        r hfree
    end
end

#compile-us [*, source:str] -> [* | us:int]
# The least processor time of ten compilations without a cache.
word compile-us
    let source:str in
        1 62 shl let best in
            10 for
                children-us let t0 in
                    source DIR "selfhost/l2s --no-cache --emit-asm %s -o %s/x.asm" sprintf must-run str_free
                    best children-us t0 - min best!
                end
            end
            best
        end
    end
end

#print-import [*] -> [*]
# What the library costs a program that uses it.
word print-import
    DIR "/none.sl" str_cat DIR "/uses.sl" str_cat let none:str uses:str in
        none "import stdlib.sl\nword main 0 end\n" file_write ignore
        uses "import stdlib.sl\nimport sqlite_write.sl\nword main \"x.db\" sq_open let db:Sqlite in db \"t\" sq_rows sq-each a:int in a puti cr end db sq_close end 0 end\n" file_write ignore
        none compile-us uses compile-us let a b in
            uses DIR "selfhost/l2s -O3 --no-cache %s -o %s/uses" sprintf must-run str_free
            DIR "/uses" str_cat let p:str in
                "" puts
                b a - ms p file_size int>float 1024.0 f/ "import sqlite_write.sl: %.0f ms more to compile; a program that prints a table: %.0f KB\n" printf
            end
        end
    end
end

#build-both [*] -> [*]
word build-both
    DIR mkdir_p drop
    DIR "cc -O2 -o %s/sqlite tools/bench/c/sqlite_speed.c -l:libsqlite3.so.0" sprintf must-run str_free
    DIR "selfhost/l2s -O3 tools/bench/sqlite_speed.sl -o %s/l2" sprintf must-run str_free
    DIR DIR "%s/sqlite make %s" sprintf must-run str_free
end

word main
    "bench_sqlite" "Times L2's SQLite library against SQLite's own." ap_new
    "runs" 'n' "the best of so many (3)" ap_option
    "json" 'j' "also write the results to this file" ap_option
    let ap in
        ap ap_parse match [AP_HELP] => 0 ret [AP_ERROR] => 2 ret [_] => end
        ap "runs" 3 ap_get_int not if "-n takes a number" fail-run end let runs in
            build-both
            "                          processor ms                  wall ms" puts
            "                        SQLite        L2  ratio      SQLite        L2  ratio" puts
            CASES split_ws let names in
                ap ap_pos_len if names strlist_free strlist_new names! ap ap_pos_len for i in names ap i ap_pos strlist_push names! end end
                    json_new_object 0.0 let results sum in
                        names strlist_len for i in sum names i strlist_get runs results bench-case f+ sum! end
                        names strlist_len sum names strlist_len int>float f/ fexp "\nall %d together (geometric mean): %.2f\n" printf
                        ap "json" ap_get if
                            4096 strbuf_new results 2 json_emit_pretty strbuf_str file_write 0 < if "cannot write the results" fail-run end
                        else 2drop end
                    end
                    names strlist_free
            end
            print-import
        end
    end
    0
end
