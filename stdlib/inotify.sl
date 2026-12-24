# inotify - changes to files and directories, read from a descriptor
#
#   inotify_new                                   # fd (or a negative errno)
#   dup "src" IN_CREATE IN_MODIFY bor IN_DELETE bor inotify_add drop
#   dup buf 4096 inotify_read                     # bytes of events, 0: none
#   buf swap while dup 0 > do inotify_next        # each event:
#       dup inev_mask puti  inev_name puts        #   what, and the name
#   end 2drop
#
# Each inotify_add gives a watch descriptor; an event carries the watch's
# descriptor, what happened (IN_ bits), a cookie pairing the two halves
# of a rename, and for a watched directory the name of the file in it.
# The descriptor is nonblocking: inotify_read gives 0 when nothing
# happened.  Errors are negative errnos.

import stdlib.sl
import linux.sl
import fs.sl

const IN_ACCESS 1
const IN_MODIFY 2
const IN_ATTRIB 4
const IN_CLOSE_WRITE 8
const IN_CLOSE_NOWRITE 16
const IN_CLOSE 24
const IN_OPEN 32
const IN_MOVED_FROM 64
const IN_MOVED_TO 128
const IN_MOVE 192
const IN_CREATE 256
const IN_DELETE 512
const IN_DELETE_SELF 1024
const IN_MOVE_SELF 2048
const IN_ALL_EVENTS 4095
const IN_UNMOUNT 8192
const IN_Q_OVERFLOW 16384
const IN_IGNORED 32768
const IN_ONLYDIR 16777216
const IN_DONT_FOLLOW 33554432
const IN_EXCL_UNLINK 67108864
const IN_MASK_ADD 536870912
const IN_ISDIR 1073741824
const IN_ONESHOT 2147483648
const IN_NONBLOCK 2048
const IN_CLOEXEC 524288

#inotify_new [*] -> [* | fd:int]
# A new inotify descriptor (nonblocking, close-on-exec), or a negative
# errno.
word inotify_new IN_NONBLOCK IN_CLOEXEC bor syscall.inotify_init1 end
must-use

#inotify_add [*, fd:int, path_addr:ptr, path_len:int | mask:int] -> [* | wd:int]
# Watches the file or directory for the events in mask: a watch
# descriptor (the same one again for a path already watched), or a
# negative errno.
word inotify_add
    let fd a n mask in
        a n 0 _fs_cpath ?ret
        fd swap mask syscall.inotify_add_watch
    end
end
must-use

#inotify_remove [*, fd:int | wd:int] -> [* | res:int]
# Stops a watch (an IN_IGNORED event for it follows).
word inotify_remove syscall.inotify_rm_watch end

#inotify_read [*, fd:int, buf:ptr | cap:int] -> [* | n:int]
# Reads the waiting events into buf: their bytes (whole events; 4096
# bytes always hold one), 0 when none waits, or a negative errno.
word inotify_read
    syscall.read dup -11 == if drop 0 end
end

#inotify_next [*, addr:ptr | len:int] -> [*, addr:ptr, len:int | ev:ptr]
# Splits the first event off events read by inotify_read: the rest, then
# the event.
word inotify_next
    over dup 12 + u32@ 16 +
    let a n ev size in
        a size + n size - ev
    end
end

#inev_wd [* | ev:ptr] -> [* | wd:int]
# The event's watch descriptor.
word inev_wd i32@ end

#inev_mask [* | ev:ptr] -> [* | mask:int]
# What happened: IN_ bits (IN_ISDIR when it was a directory).
word inev_mask 4 + u32@ end

#inev_cookie [* | ev:ptr] -> [* | cookie:int]
# The same for the IN_MOVED_FROM and IN_MOVED_TO of one rename, else 0.
word inev_cookie 8 + u32@ end

#inev_name [* | ev:ptr] -> [*, addr:ptr | len:int]
# The name of the file in the watched directory, or "" (the watched file
# itself).
word inev_name
    dup 12 + u32@ swap 16 + swap
    let a n in
        a n 0 index_of_byte dup 0 < if drop n end
        a swap
    end
end
