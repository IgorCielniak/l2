# files - the served directory, opened so that nothing outside is reached
#
# Every file is opened with openat2(2) and RESOLVE_BENEATH: the kernel
# refuses a path that leaves the directory at any step, by `..`, by an
# absolute symbolic link or by one to somewhere else, and there is no moment
# between a check and the opening for someone to swap a name in.  A link
# that stays inside works.

import stdlib.sl
import linux.sl
import errno.sl
import enum.sl
import str.sl
import strbuf.sl
import fs.sl
import gen.sl
import arena.sl
import ./request.sl

# A descriptor of a file or a directory; -1 for none.
kind File int

# ---------------------------------------------------------------------------
#  stat
# ---------------------------------------------------------------------------

struct Timespec
    field sec i64
    field nsec i64
end

# struct stat, as x86-64 Linux has it.
struct Stat
    field dev u64
    field ino u64
    field nlink u64
    field mode u32
    field uid u32
    field gid u32
    field pad u32
    field rdev u64
    field size i64
    field blksize i64
    field blocks i64
    field accessed Timespec
    field modified Timespec
    field changed Timespec
    field reserved i64 3
end

#folder? [* | st:Stat] -> [* | flag]
inline word folder? Stat.mode@ S_IFMT band S_IFDIR == end

#regular? [* | st:Stat] -> [* | flag]
inline word regular? Stat.mode@ S_IFMT band S_IFREG == end

# ---------------------------------------------------------------------------
#  Opening
# ---------------------------------------------------------------------------

const SYS_openat2 437
const RESOLVE_NO_MAGICLINKS 0x02
const RESOLVE_BENEATH 0x08

struct OpenHow
    field flags u64
    field mode u64
    field resolve u64
end

# Not to wait: opening a named pipe would, for someone to write to it.
const READ_ONLY 0x80900                 # O_CLOEXEC, O_NONBLOCK, O_NOCTTY

#open_beneath [*, root:File, path:str | flags] -> [* | file:File] || [* | neg_errno]
# Opens a path under the root.  (Call it in an arena-scope: the system call
# wants the path with a NUL after it, and the copy is made there.)
word open_beneath
    let root path:str flags in
        arena_current path arena_strdup drop
        arena_current OpenHow.size arena_alloc
        let name how:OpenHow in
            how flags OpenHow.flags!
            how 0 OpenHow.mode!
            how RESOLVE_BENEATH RESOLVE_NO_MAGICLINKS bor OpenHow.resolve!
            root name how OpenHow.size 4 SYS_openat2 syscall
        end
    end
end
must-use

#open_error_status [* | neg_errno] -> [* | s:Status]
# What a client is told when a file cannot be opened.
word open_error_status
    neg match
        [ENOENT | ENOTDIR | ENAMETOOLONG | ELOOP] => Status.not_found
        [EACCES | EPERM | EXDEV] => Status.forbidden
        [EMFILE | ENFILE | ENOMEM] => Status.busy
        [_] => Status.broken
    end
end

# ---------------------------------------------------------------------------
#  Listing a directory
# ---------------------------------------------------------------------------

struct Entry
    field name ptr
    field name_len i64
    field folder flag
    field size i64
    field modified i64
end

struct Listing
    field root File             # the served directory
    field folder File           # the one listed
    field path ptr              # and its path under the root
    field path_len i64
    field names ptr             # fs.sl's listdir
    field hidden flag           # names that start with a dot too
    field info Stat
    field entry Entry           # the entry yielded last
end

#Entry.text [* | e:Entry] -> [* | name:str]
inline word Entry.text dup Entry.name@ swap Entry.name_len@ end

#look [*, l:Listing, name:str | type] -> [* | ok:flag]
# Fills l's Stat for a name in the listed directory.  A symbolic link is
# followed as a request for it would be, so one that leads out is no entry.
word look
    let l:Listing name:str type in
        type DT_LNK == if
            arena-scope
                arena_current arena_allocator
                let mem in
                    defer mem allocator_free end
                    256 mem strbuf_new_in
                    l Listing.path@ l Listing.path_len@ strbuf_append
                    '/' strbuf_append_char name strbuf_append
                    let path in l Listing.root@ path strbuf_str O_PATH O_CLOEXEC bor open_beneath end
                end
                dup 0 < if drop 0 ret end
                let target in
                    target l Listing.info.addr syscall.fstat 0 ==
                    target close ignore
                end
            end
            ret
        end
        # (listdir's names have a NUL after them)
        l Listing.folder@ name drop l Listing.info.addr AT_SYMLINK_NOFOLLOW syscall.newfstatat 0 ==
    end
end

#entries [* | l:Listing] -> [*]
# A generator: yields the directory's folders, then its files, each in the
# order of the names, as an Entry that is good until the next one.  What
# cannot be served (sockets, links out of the root, hidden files) is left
# out, so the page never shows a link that would be refused.
word entries
    let l:Listing in
        l Listing.names@ l Listing.entry.addr
        let names e:Entry in
            2 for pass in
                names dl_len for i in
                    names i dl_name names i dl_type
                    let name:str type in
                        name "." starts_with? l Listing.hidden@ not and if continue end
                        # (the kernel often says what a name is: no need to ask twice)
                        type DT_REG == pass 0 == and type DT_DIR == pass 1 == and or if continue end
                        l name type look not if continue end
                        l Listing.info.addr
                        let st:Stat in
                            st folder? pass 0 == != if continue end
                            st folder? st regular? or not if continue end
                            e name.ptr Entry.name! e name.len Entry.name_len!
                            e st folder? Entry.folder!
                            e st Stat.size@ Entry.size!
                            e st Stat.modified.sec@ Entry.modified!
                        end
                        e gen_yield
                    end
                end
            end
        end
    end
end
