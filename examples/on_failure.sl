# Cleaning up only when something fails: `defer on-failure` (on_failure.sl).
#
# A word that makes several things and hands them to its caller must take
# back the ones it made when a later one fails, and must not when all went
# well.  Three such words: two files opened, a struct with memory of its
# own, and a file that is written whole or not at all.
#
# A word fails here in the stdlib's two ways: with a negative errno as its
# result, passed on by `?ret`, or with a throw.  A plain `ret` is no failure.

import stdlib.sl
import errno.sl
import except.sl
import fs.sl
import hma.sl
import str.sl
import on_failure.sl

# ---- 1. Two files, both open or neither -------------------------------------

struct Store
    field data Fd
    field index Fd
end

#store_open [*, s:Store, dir | dir_len] -> [* | res:int]
# Opens the store's two files in the directory: 0, or a negative errno, and
# then neither is open.
word store_open
    let s:Store dir:str in
        dir "data" path_join let path:str in
            defer path str_free end
            path O_RDONLY 0 open_file ?ret s.data!
        end
        defer on-failure "  (the data file closed again)" puts s.data@ close ignore end
        dir "index" path_join let path:str in
            defer path str_free end
            path O_RDONLY 0 open_file ?ret s.index!
        end
        0
    end
end

#store_close [* | s:Store] -> [*]
word store_close
    let s:Store in s.data@ close ignore s.index@ close ignore end
end

#try_store [*, dir | dir_len] -> [*]
word try_store
    Store.size halloc let dir:str s:Store in
        defer s hfree end
        s dir store_open let res in
            res 0 < if "not opened: " write_buf res strerror puts ret end
            "both files are open" puts
            s store_close
        end
    end
end

# ---- 2. A struct with several allocations -----------------------------------

struct Person
    field name str
    field tags ptr
    field scores ptr
end

#person_new [*, name, name_len | scores:int] -> [* | p:Person]
# A person with room for the scores.  Throws when a part of it is wrong;
# then nothing stays allocated.
word person_new
    let name:str n in
        Person.size halloc let p:Person in
            defer on-failure p hfree end
            name str_copy p.name!
            defer on-failure p.name@ str_free end
            64 halloc p.tags!
            defer on-failure p.tags@ hfree end
            n 0 <= if "a person needs room for scores" throw_msg end
            n 8 * halloc p.scores!
            p
        end
    end
end

#person_free [* | p:Person] -> [*]
word person_free
    let p:Person in p.scores@ hfree p.tags@ hfree p.name@ str_free p hfree end
end

#try_person [*, name, name_len | scores:int] -> [*]
word try_person
    halloc_count let name:str n before in
        try
            name n person_new
            "made: " write_buf dup Person.name@ puts
            person_free
        catch
            "not made: " write_buf dup err_msg puts err_free
        end
        halloc_count before - puti " blocks stay allocated" puts
    end
end

# ---- 3. A file that is written whole or not at all --------------------------

#report_write [*, path, path_len | rows:int] -> [* | res:int]
# Writes the rows to a new file: 0, or a negative errno, and then there is
# no file.
word report_write
    let path:str rows in
        path O_WRONLY O_CREAT bor O_EXCL bor 0o644 open_file ?ret let fd in
            # (the latest first: closed, then removed)
            defer on-failure path unlink ignore end
            defer fd close ignore end
            rows for i in
                # (the fourth row cannot be written, as on a full disk)
                i 3 == if ENOSPC neg ?ret drop end
                fd "a row\n" write_all ?ret drop
            end
            0
        end
    end
end

#try_report [*, path, path_len | rows:int] -> [*]
word try_report
    let path:str rows in
        path rows report_write dup 0 < if "failed: " write_buf strerror puts else drop "written" puts end
        path exists? if "the file is there" else "there is no file" end puts
        path unlink ignore
    end
end

word main
    "/tmp/on_failure-" mkdtemp ?fail "no directory" drop let dir:str in
        defer dir rm_tree ignore dir str_free end
        dir "data" path_join let data:str in
            defer data str_free end
            data "d" file_write ignore
        end
        dir try_store
        dir "index" path_join let index:str in
            defer index str_free end
            index "i" file_write ignore
        end
        dir try_store
        cr
        "Ada" 3 try_person
        "Bob" 0 try_person
        cr
        dir "report" path_join let report:str in
            defer report str_free end
            report 3 try_report
            report 5 try_report
        end
    end
    0
end
