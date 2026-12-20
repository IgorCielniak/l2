# text.sl's files: open, edit and save (atomically, the mode kept), a
# change made by something else noticed, a new file created, a regex
# and a literal search.

import stdlib.sl
import str.sl
import fs.sl
import regex.sl
import libs/text.sl

word main
    "tbtest" mkdtemp drop
    with d dn in
        d @ dn @ "a.txt" path_join
        with p pn in
            p @ pn @ "one\ntwo\nthree\n" file_write drop
            p @ pn @ 416 chmod drop
            p @ pn @ tb_open
            with tb res in
                res @ puti " " write_buf tb @ tb_line_count puti " " write_buf
                tb @ tb_modified? puti cr
                tb @ 4 3 "TWO" tb_replace
                tb @ 1 tb_line 2dup puts str_free
                tb @ tb_modified? puti " " write_buf
                tb @ tb_save puti " " write_buf
                tb @ tb_modified? puti " " write_buf
                p @ pn @ file_mode 511 band puti cr
                p @ pn @ file_read drop 2dup write_buf str_free
                tb @ tb_changed_on_disk? puti " " write_buf
                p @ pn @ "changed elsewhere, longer\n" file_write drop
                tb @ tb_changed_on_disk? puti cr
                # searching
                tb @ 0 "three" tb_find puti " " write_buf
                tb @ 0 "four" tb_find puti " " write_buf
                "T[A-Z]+" 0 regex_compile
                with re in
                    tb @ 0 re @ tb_regex_find swap puti " " write_buf puti cr
                    re @ regex_free
                end
                tb @ tb_free
            end
            p @ pn @ unlink drop
            # a buffer of a file not there yet
            p @ pn @ tb_open
            with tb res in
                res @ puti " " write_buf
                tb @ 0 "new\n" tb_insert
                tb @ tb_save puti " " write_buf
                p @ pn @ file_mode 511 band puti cr
                tb @ tb_free
            end
            p @ pn @ unlink drop
            p @ pn @ str_free
        end
        d @ dn @ rmdir drop
        d @ dn @ str_free
    end
    0
end
