# files - the served directory, opened so that nothing outside is reached
#
# Every file is opened with openat2(2) and RESOLVE_BENEATH: the kernel
# refuses a path that leaves the directory at any step, by `..`, by an
# absolute symbolic link or by one to somewhere else, and there is no moment
# between a check and the opening for someone to swap a name in.  A link
# that stays inside works.

import stdlib.sl
import core/linux.sl
import errno.sl
import lang/enum.sl
import str.sl
import strbuf.sl
import fs.sl
import gen.sl
import arena.sl
import ./request.sl

# A descriptor of a file or a directory; -1 for none.
type File Fd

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

[* | st:Stat] -> [* | bool]
inline word folder? Stat.mode@ S_IFMT band S_IFDIR == end

[* | st:Stat] -> [* | bool]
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

# Opens a path under the root.  (Call it in an arena-scope: the system call
# wants the path with a NUL after it, and the copy is made there.)
[*, root:File, path:str | flags:int] -> [*, file:File | err:Err]
word open_beneath
    let root path:str flags in
        arena_current path arena_strdup drop
        arena_current OpenHow.size arena_alloc
        let name how:OpenHow in
            flags how.flags!
            0 how.mode!
            RESOLVE_BENEATH RESOLVE_NO_MAGICLINKS bor how.resolve!
            # EAGAIN: something was renamed somewhere while a `..` was followed, and
            # the kernel cannot say that it stays beneath the root. Ask again.
            EAGAIN neg 0 let got tries in
                while got EAGAIN neg == tries 1000 < and do
                    root name how OpenHow.size 4 SYS_openat2 syscall got!
                    1 tries+!
                end
                got checked
            end
        end
    end
end

# What a client is told when a file cannot be opened.
[* | err:Err] -> [* | s:Status]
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
    field folder bool
    field size i64
    field modified i64
end

struct Listing
    field root File             # the served directory
    field folder File           # the one listed
    field path ptr              # and its path under the root
    field path_len i64
    field names ptr             # fs.sl's listdir
    field hidden bool           # names that start with a dot too
    field info Stat
    field entry Entry           # the entry yielded last
end

[* | e:Entry] -> [* | name:str]
inline word Entry.text dup Entry.name@ swap Entry.name_len@ end

# Fills l's Stat for a name in the listed directory.  A symbolic link is
# followed as a request for it would be, so one that leads out is no entry.
[*, l:Listing, name:str | type:int] -> [* | ok:bool]
word look
    let l:Listing name:str type in
        type DT_LNK == if
            arena-scope
                arena_current arena_allocator
                let mem in
                    defer mem allocator_free end
                    256 mem strbuf_new_in
                    l.path@ l.path_len@ strbuf_append
                    '/' strbuf_append_char name strbuf_append
                    let path in l.root@ path strbuf_str O_PATH O_CLOEXEC bor open_beneath end
                end
                if drop 0 ret end
                let target in
                    target l.info.addr syscall.fstat 0 ==
                    target close ignore
                end
            end
            ret
        end
        # (listdir's names have a NUL after them)
        l.folder@ name drop l.info.addr AT_SYMLINK_NOFOLLOW syscall.newfstatat 0 ==
    end
end

# A generator: yields the directory's folders, then its files, each in the
# order of the names, as an Entry that is good until the next one.  What
# cannot be served (sockets, links out of the root, hidden files) is left
# out, so the page never shows a link that would be refused.
[* | l:Listing] -> [*]
word entries
    let l:Listing in
        l.names@ l.entry.addr
        let names e:Entry in
            2 for pass in
                names dl_len for i in
                    names i dl_name names i dl_type
                    let name:str type in
                        name "." starts_with? l.hidden@ not and if continue end
                        # (the kernel often says what a name is: no need to ask twice)
                        type DT_REG == pass 0 == and type DT_DIR == pass 1 == and or if continue end
                        l name type look not if continue end
                        l.info.addr
                        let st:Stat in
                            st folder? pass 0 == != if continue end
                            st folder? st regular? or not if continue end
                            name.ptr e.name! name.len e.name_len!
                            st folder? e.folder!
                            st.size@ e.size!
                            st.modified.sec@ e.modified!
                        end
                        e gen_yield
                    end
                end
            end
        end
    end
end
