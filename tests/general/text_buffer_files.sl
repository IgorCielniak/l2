# text.sl's files: open, edit and save (atomically, the mode kept), a
# change made by something else noticed, a new file created, a regex
# and a literal search.

import stdlib.sl
import str.sl
import fs.sl
import core/linux.sl
import regex.sl
import text.sl

word main
    "tbtest" mkdtemp ignore
    let d dn in
        d dn "a.txt" path_join
        let p pn in
            p pn "one\ntwo\nthree\n" file_write ignore
            p pn 416 chmod ignore
            p pn tb_open
            let tb err in
                err as int puti " " write_buf tb tb_line_count puti " " write_buf
                tb tb_modified? puti cr
                tb 4 3 "TWO" tb_replace
                tb 1 tb_line 2dup puts str_free
                tb tb_modified? puti " " write_buf
                tb tb_save as int puti " " write_buf
                tb tb_modified? puti " " write_buf
                p pn file_mode ignore 511 band puti cr
                p pn file_read ignore 2dup write_buf str_free
                tb tb_changed_on_disk? puti " " write_buf
                p pn "changed elsewhere, longer\n" file_write ignore
                tb tb_changed_on_disk? puti cr
                # searching
                tb 0 "three" tb_find puti " " write_buf
                tb 0 "four" tb_find puti " " write_buf
                "T[A-Z]+" 0 regex_compile
                let re in
                    tb 0 re tb_regex_find swap puti " " write_buf puti cr
                    re regex_free
                end
                tb tb_free
            end
            p pn unlink ignore
            # a buffer of a file not there yet
            p pn tb_open
            let tb err in
                err as int puti " " write_buf
                tb 0 "new\n" tb_insert
                tb tb_save as int puti " " write_buf
                p pn file_mode ignore 511 band puti cr
                tb tb_free
            end
            # through a symbolic link: its file is written and the link stays, also for a large text
            2 for large in
                p pn "one\n" file_write ignore
                d dn "link" path_join let l ln in
                    "a.txt\0" drop l ln 0 _fs_cpath ignore syscall.symlink drop
                    l ln large if tb_open_large else tb_open end drop let tb in
                        tb 0 "zero " tb_insert
                        tb tb_save as int puti " " write_buf
                        l ln is_symlink? puti " " write_buf p pn is_symlink? puti " " write_buf
                        p pn file_read ignore 2dup write_buf str_free
                        tb l ln tb_save_copy as int puti " " write_buf l ln is_symlink? puti cr
                        tb tb_free
                    end
                    l ln unlink ignore l ln str_free
                end
                p pn unlink ignore
            end
            p pn str_free
        end
        d dn rmdir as int puti cr
        d dn str_free
    end
    0
end
