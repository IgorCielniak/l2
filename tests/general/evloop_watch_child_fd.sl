# evloop.sl: a child's exit code, inotify events on a write, a rename and
# a delete, a pipe's data; each step starts the next, and the loop ends
# when no watcher is left.

import stdlib.sl
import str.sl
import fs.sl
import evloop.sl
import process.sl

#show [*, mask, addr | len] -> [*]
word show
    rot
    dup IN_CREATE band if "create " write_buf end
    dup IN_MODIFY band if "modify " write_buf end
    dup IN_MOVED_FROM band if "moved_from " write_buf end
    dup IN_MOVED_TO band if "moved_to " write_buf end
    dup IN_DELETE band if "delete " write_buf end
    drop puts
end

#files [*, dir_addr | dir_len] -> [*]
# Writes a, renames it to b and deletes b.
word files
    2dup "a" path_join 2swap "b" path_join
    with a an b bn in
        a @ an @ "x" file_write drop
        a @ an @ b @ bn @ rename drop
        b @ bn @ unlink drop
        a @ an @ str_free b @ bn @ str_free
    end
end

word main
    ev_new
    "evtest" mkdtemp drop
    open_pipe
    0 box_new
    with loop d dn r w ww in
        # the pipe: read what the watcher writes, then end
        loop @ r @ EPOLLIN 0 box_new
        with rw in
            q( r rw |
                drop
                {}:8 8 +
                with buf in
                    r @ buf @ 64 syscall.read buf @ swap "read " write_buf puts
                end
                rw @ box@ ev_cancel rw @ box_free ) ev_on_fd
            rw @ swap box!
        end
        # the directory: show the events; after the delete, write to the pipe
        loop @ d @ dn @ IN_CREATE IN_MODIFY bor IN_MOVE bor IN_DELETE bor
        q( ww w |
            2 pick IN_DELETE band
            with del in
                show
                del @ if
                    ww @ box@ ev_cancel
                    w @ "hello" write_all drop
                end
            end ) ev_watch
        ww @ swap box!
        # a child: show its exit code, then make the file events
        fork dup 0 == if drop 7 exit end
        loop @ swap q( d dn | "child exited " write_buf puti cr d @ dn @ files ) ev_child drop
        loop @ ev_run
        r @ close drop w @ close drop ww @ box_free
        d @ dn @ rmdir puti cr
        d @ dn @ str_free
        loop @ ev_count puti cr
        loop @ ev_free
    end
    0
end
