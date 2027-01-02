# tools/shared/whole - a file somebody has is written anew, whole or not at all
#
#   path text write_whole           # [*, path:str | text:str] -> [* | err:Err]
#
# For files that are not the tool's own (a source, a project's settings): a full
# disk must not leave half of one, or nothing.

import stdlib.sl
import str.sl
import fs.sl
import lang/is.sl

# The file's text.  One that is there is replaced when the new one is written and
# on the disk, and keeps its permissions; a symbolic link stays one.  What cannot
# be replaced so (a device, a file in a folder that takes no new ones) and a file
# that is not there are written as file_write does; one that was there gets its old
# text back when that fails.
[*, path:str | text:str] -> [* | err:Err]
word write_whole
    let path:str text:str in
        path is_file? not if path text file_write ret end
        path realpath let real:str err in
            err if path text file_write ret end
            real text file_write_atomic let res in
                # (-13 EACCES, -1 EPERM, -30 EROFS: nothing is changed yet)
                res is? [-13 | -1 | -30] if
                    real file_read let old:str unread in
                        real text file_write res!
                        res 0 != unread 0 == and if real old file_write ignore end
                        old str_free
                    end
                end
                real str_free
                res
            end
        end
    end
end
