# evloop.sl: a child's exit code, inotify events on a write, a rename and
# a delete, a pipe's data; each step starts the next, and the loop ends
# when no watcher is left.

import stdlib.sl
import str.sl
import fs.sl
import evloop.sl
import process.sl

[*, mask:int, addr:ptr | len:int] -> [*]
word show
    rot
    dup IN_CREATE band if "create " write_buf end
    dup IN_MODIFY band if "modify " write_buf end
    dup IN_MOVED_FROM band if "moved_from " write_buf end
    dup IN_MOVED_TO band if "moved_to " write_buf end
    dup IN_DELETE band if "delete " write_buf end
    drop puts
end

# Writes a, renames it to b and deletes b.
[*, dir_addr:ptr | dir_len:int] -> [*]
word files
    2dup "a" path_join 2swap "b" path_join
    let a an b bn in
        a an "x" file_write ignore
        a an b bn rename ignore
        b bn unlink ignore
        a an str_free b bn str_free
    end
end

word main
    ev_new ignore
    "evtest" mkdtemp ignore
    open_pipe ignore
    0 box_new
    let loop d dn r w ww in
        # the pipe: read what the watcher writes, then end
        loop r EPOLLIN 0 box_new
        let rw in
            q( r rw |
                drop
                {}:8 8 +
                let buf in
                    r buf 64 syscall.read buf swap "read " write_buf puts
                end
                rw box@ ev_cancel rw box_free ) ev_on_fd ignore
            rw swap box!
        end
        # the directory: show the events; after the delete, write to the pipe
        loop d dn IN_CREATE IN_MODIFY bor IN_MOVE bor IN_DELETE bor
        q( ww w |
            2 pick IN_DELETE band
            let del in
                show
                del if
                    ww box@ ev_cancel
                    w "hello" write_all ignore
                end
            end ) ev_watch ignore
        ww swap box!
        # a child: show its exit code, then make the file events
        fork if "no fork" die end dup 0 == if drop 7 exit end
        loop swap q( d dn | "child exited " write_buf puti cr d dn files ) ev_child ignore drop
        loop ev_run
        r close ignore w close ignore ww box_free
        d dn rmdir as int puti cr
        d dn str_free
        loop ev_count puti cr
        loop ev_free
    end
    0
end
