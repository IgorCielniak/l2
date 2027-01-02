# fs - paths, files and directories
#
#   "logs" "today.txt" path_join          # a new string: logs/today.txt
#   2dup "hello\n" file_write ignore      # create or truncate, then write
#   2dup file_read ignore ... str_free    # the whole file as a new string
#   str_free
#
#   "/usr/lib/libc.so.6" path_base        # libc.so.6 (a part of the input)
#   "src" listdir                         # names, sorted: dl_len, dl_name
#
# Paths are ordinary strings (addr len): they need no NUL terminator, as
# each one is copied into a static buffer for the system call (so a path
# must be shorter than 4096 bytes, else the call fails with -36,
# ENAMETOOLONG, and hold no NUL byte, else it fails with -22, EINVAL).
# What can fail leaves an error on top (an Err: 0 when all went well, else
# the system call's, -2 for a file that is not there): test it, hand it on
# with ?ret, or write `ignore`.
#
# path_base, path_dir, path_ext and path_stem return a part of their input
# (or a constant such as "."), nothing to free.  path_join and file_read
# return new strings: free them with str_free.  A listing is freed with
# dl_free.
#
# Listing layout (24 bytes):
#   [dl +  0]  number of entries
#   [dl +  8]  names (a strbuf: each with a NUL and its type after it)
#   [dl + 16]  entries (a strbuf of 24-byte records: name offset, name
#              length, file type as getdents64 reports it)

import stdlib.sl
import strbuf.sl
import str.sl
import arr.sl
import lang/quot.sl
import lang/short_circuit.sl
import lang/is.sl

const DT_UNKNOWN 0
const DT_DIR 4
const DT_REG 8
const DT_LNK 10

const S_IFMT 61440
const S_IFDIR 16384
const S_IFREG 32768

# Two path buffers (a call may take two paths) and a struct stat, in .bss.
[*] -> [*]
word __fs_reserve
end
immediate compile-only
__fs_reserve

# The two static 4096-byte buffers that paths are copied into,
# NUL-terminated, for the system calls.
[*] -> [* | addr:ptr:rax]
:asm __fs_path_buf {
    lea rax, [rel __tls_main]
    cmp qword [rel l2_tls_on], 0
    je .tls1
    mov rax, [gs:8]
.tls1:
    add rax, 4096
}
;

# The static struct stat (144 bytes) that __fs_stat and file_read fill.
[*] -> [* | addr:ptr:rax]
:asm _fs_stat_buf {
    lea rax, [rel __tls_main]
    cmp qword [rel l2_tls_on], 0
    je .tls2
    mov rax, [gs:8]
.tls2:
    add rax, 272
}
;

# The path copied, NUL-terminated, into path buffer 0 or 1; -36
# (ENAMETOOLONG) when it is too long, -22 (EINVAL) when it holds a NUL
# byte (the system would read a shorter path than the one given).
[*, addr:ptr, len:int | slot:int] -> [*, cstr:ptr | err:Err]
word _fs_cpath
    4096 * __fs_path_buf +
    let a n buf in
        n 4096 >= if
            -36 fail-ret
        elif a n 0 index_of_byte 0 >= if
            -22 fail-ret
        end
        buf a n memcpy + 0 u8!
        buf 0
    end
end

# ---------------------------------------------------------------------------
#  Path strings
# ---------------------------------------------------------------------------

# Drops trailing slashes, keeping at least one byte.
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word __fs_strip_slashes
    while dup 1 > and-if 2dup + 1 - u8@ 47 == end do 1 - end
end

# The last component: "/usr/lib/" -> "lib", "a" -> "a", "/" -> "/",
# "" -> "".
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word path_base
    __fs_strip_slashes
    let a n in
        n 0 == if
            a 0
        elif n 1 == a u8@ 47 == and if
            a 1
        else
            a n 47 last_index_of_byte 1 +
            a over + swap n swap -
        end
    end
end

# All but the last component: "/usr/lib" -> "/usr", "usr" -> ".",
# "/usr" -> "/", "/" -> "/", "a//b" -> "a", "" -> ".".
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word path_dir
    __fs_strip_slashes
    let a n in
        a n 47 last_index_of_byte
        dup 0 < if
            drop "."
        else
            while dup 0 > and-if a over + 1 - u8@ 47 == end do 1 - end
            dup 0 == if drop a 1 else a swap end
        end
    end
end

# The last component's path_ext, with its dot: "a/b.tar.gz" -> ".gz";
# "" for "a/b", ".bashrc" and "..".
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word path_ext
    path_base
    let a n in
        a n 46 last_index_of_byte
        dup 0 > a n is? [".."] not and if
            a over + n rot -
        else
            drop a n + 0
        end
    end
end

# The last component without its path_ext: "a/b.tar.gz" -> "b.tar".
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word path_stem
    path_base 2dup path_ext nip -
end

# 1 when the path starts with '/'.
[*, addr:ptr | len:int] -> [* | bool]
word is_absolute? 0 > if u8@ 47 == else drop 0 end end

# a and b as one path, with one '/' between them, as a new string (free it
# with str_free): "/usr" "/tools" is "/usr/tools", "a/" "b" is "a/b".  When one
# is empty it is the other.  For a path someone gives, which may be absolute
# and then stands for itself: path_from.
[*, a_addr:ptr, a_len:int, b_addr:ptr | b_len:int] -> [*, own addr:ptr | len:int]
word path_join
    let a an b bn in
        an 0 == if b bn str_copy ret end
        bn 0 == if a an str_copy ret end
        while an 0 > and-if a an + 1 - u8@ 47 == end do -1 an+! end
        while bn 0 > and-if b u8@ 47 == end do 1 b+! -1 bn+! end
        an bn + 2 + halloc
        dup a an memcpy 2drop
        dup an + 47 u8!
        dup an + 1 + b bn memcpy + 0 u8!
        an bn + 1 +
    end
end

# The file a path names when it is written in dir (an import, a line of a
# configuration, an argument), as a new string: the path itself when it is
# absolute, else dir and it (path_join).
[*, dir_addr:ptr, dir_len:int, addr:ptr | len:int] -> [*, own addr:ptr | len:int]
word path_from
    let d dn a n in
        a n is_absolute? if a n str_copy else d dn a n path_join end
    end
end

# ---------------------------------------------------------------------------
#  File information
# ---------------------------------------------------------------------------

# stat() into the static stat buffer.
[*, addr:ptr | len:int] -> [* | err:Err]
word __fs_stat
    0 _fs_cpath ?ret
    _fs_stat_buf syscall.stat as Err
end

# 1 when the path names something (a symbolic link is followed).
[*, addr:ptr | len:int] -> [* | bool]
word exists? __fs_stat 0 == end

# 1 when the path names a directory (a symbolic link is followed), else 0.
[*, addr:ptr | len:int] -> [* | bool]
word is_dir?
    __fs_stat 0 == and-if
        _fs_stat_buf 24 + u32@ S_IFMT band S_IFDIR ==
    end
end

# 1 for a regular file.
[*, addr:ptr | len:int] -> [* | bool]
word is_file?
    __fs_stat 0 == and-if
        _fs_stat_buf 24 + u32@ S_IFMT band S_IFREG ==
    end
end

# 1 when the directory has something, or a regular file, of that name.
[*, dir_addr:ptr, dir_len:int, name_addr:ptr | name_len:int] -> [* | bool]
word exists_in? path_join let p:str in p exists? p str_free end end

[*, dir_addr:ptr, dir_len:int, name_addr:ptr | name_len:int] -> [* | bool]
word is_file_in? path_join let p:str in p is_file? p str_free end end

# The size in bytes.
[*, addr:ptr | len:int] -> [*, size:int | err:Err]
word file_size
    __fs_stat ?ret
    _fs_stat_buf 48 + @ 0
end

# The time of the last change of the contents (seconds since 1970; 0 when there is no such
# file, so that it is older than any).
[*, addr:ptr | len:int] -> [*, seconds:int | err:Err]
word file_mtime
    __fs_stat ?ret
    _fs_stat_buf 88 + @ 0
end

# The type and permission bits (st_mode).
[*, addr:ptr | len:int] -> [*, mode:int | err:Err]
word file_mode
    __fs_stat ?ret
    _fs_stat_buf 24 + u32@ 0
end

# ---------------------------------------------------------------------------
#  Changing the file system
# ---------------------------------------------------------------------------

# Creates a directory with the permission bits mode (less the umask).
[*, addr:ptr, len:int | mode:int] -> [* | err:Err]
word mkdir_mode
    -rot 0 _fs_cpath ?ret
    swap syscall.mkdir as Err
end

# Creates a directory (permissions 0777 less the umask).
[*, addr:ptr | len:int] -> [* | err:Err]
word mkdir 511 mkdir_mode end

# Creates a directory and any missing parents; 0 also when it exists.
[*, addr:ptr | len:int] -> [* | err:Err]
word mkdir_p
    1 let a n i in
        # (most often only the last one is missing, or none)
        a n mkdir dup 0 == if ret end
        -17 == if a n is_dir? if 0 else -17 end as Err ret end
        while i n < do
            a i + u8@ 47 == if
                a i mkdir dup -17 != if ?ret else drop end
            end
            1 i+!
        end
        a n mkdir
        dup -17 == if drop a n is_dir? if 0 else -17 end end
    end
end

# Removes an empty directory.
[*, addr:ptr | len:int] -> [* | err:Err]
word rmdir
    0 _fs_cpath ?ret
    syscall.rmdir as Err
end

# Removes a file.
[*, addr:ptr | len:int] -> [* | err:Err]
word unlink
    0 _fs_cpath ?ret
    syscall.unlink as Err
end

# Renames (moves) a file or directory, replacing an existing target file.
[*, from_addr:ptr, from_len:int, to_addr:ptr | to_len:int] -> [* | err:Err]
word rename
    1 _fs_cpath ?ret
    -rot 0 _fs_cpath ?ret
    swap syscall.rename as Err
end

# ---------------------------------------------------------------------------
#  Whole files
# ---------------------------------------------------------------------------

# Opens the path (no NUL needed) with the open(2) flags (O_RDONLY,
# O_WRONLY O_CREAT bor O_TRUNC bor, ...: see linux.sl) and the permission
# bits for a file it creates (0o644 is 420): the descriptor.  (The error is
# -36, ENAMETOOLONG, for a path of 4096 bytes or more.)
[*, path_addr:ptr, path_len:int, flags:int | mode:int] -> [*, fd:Fd | err:Err]
word open_file
    2swap 0 _fs_cpath ?ret
    -rot syscall.open checked
end

# Lets the process have as many files open at once as the system allows it (most start with
# 1024, far below that): how many.  Programs it starts later have the same limit.
[*] -> [* | n:int]
word raise_open_files
    16 blk_alloc let now:ptr in
        defer now 16 blk_free end
        # (7: RLIMIT_NOFILE; a limit is two cells, the one in force and what it may be raised to)
        0 7 0 as ptr now syscall.prlimit64 0 < if 1024 ret end
        now @ now 8 + @ == if now @ ret end
        now @ let before in
            now now 8 + @ !
            0 7 now 0 as ptr syscall.prlimit64 0 < if before else now @ end
        end
    end
end

# The whole file as a new string (NUL-terminated; free it with str_free).
[*, path_addr:ptr | path_len:int] -> [*, own addr:ptr, len:int | err:Err]
word file_read
    O_RDONLY O_CLOEXEC bor 0 open_file ?ret
    dup _fs_stat_buf syscall.fstat 0 < if 0 else _fs_stat_buf 48 + @ 0 max end 0 0 as ptr let fd size got to in
        # the size is only a hint: files in /proc report 0
        size if
            size 1 + halloc to!
            to 0 == if "file_read: out of memory" die end
            begin
                fd to got + size 1 + got - syscall.read
                dup -4 == if drop continue end
                dup 0 <= if break end
                got + got!
                got size > if 0 break end
            again
            as Err let err in
                err if to hfree fd close ignore err fail-ret end
            end
            got size <= if fd close ignore to got + 0 u8! to got 0 ret end
        end
        # (the rest of a file that has more)
        got 2 * 1 + strbuf_new to if to got strbuf_append to hfree end
        fd strbuf_read_fd let sb err in
            fd close ignore
            err if sb strbuf_free err fail-ret end
            sb strbuf_detach 0
        end
    end
end

# Reads the file into buf, at most cap bytes (no allocation): the number of
# bytes read.  It reads until buf is full or the file ends.
[*, path_addr:ptr, path_len:int, buf:ptr | cap:int] -> [*, n:int | err:Err]
word file_read_into
    2swap O_RDONLY O_CLOEXEC bor 0 open_file ?ret
    let buf cap fd in
        fd buf cap read_all
        fd close ignore
    end
end

# Appends everything that can be read from fd until the end of its input;
# what was read before an error is in the buffer too.  A program that reads
# many files keeps one buffer for them (strbuf_reset empties it).
[*, sb:ptr | fd:Fd] -> [*, sb:ptr | err:Err]
word strbuf_read_fd
    let sb fd in
        begin
            sb strbuf_cap sb strbuf_len - 0 == if sb 4096 strbuf_reserve drop end
            fd sb strbuf_data sb strbuf_len +
            sb strbuf_cap sb strbuf_len - syscall.read
            dup -4 == if drop continue end
            dup 0 <= if break end
            sb 8 + sb strbuf_len rot + !
        again
        sb swap as Err
    end
end

# Everything that can be read from fd until the end of its input, as a new
# string (free it with str_free); it holds what was read before an error too.
[* | fd:Fd] -> [*, own addr:ptr, len:int | err:Err]
word fd_read_all
    256 strbuf_new swap strbuf_read_fd let sb err in sb strbuf_detach err end
end

# fd_read_all of standard input.
[*] -> [*, own addr:ptr, len:int | err:Err]
word read_stdin 0 as Fd fd_read_all end

# The descriptor closed after a write that left err: err, else the close's own (a write the
# system did not do until then, as over a network, and could not do; a signal is none).
[*, err:Err | fd:Fd] -> [* | err:Err]
word __fs_close_written
    close let err closed in
        err if err ret end
        closed -4 == if 0 as Err else closed end
    end
end

# Opens the path with oflags (permissions 0666 less the umask), writes all
# the data and closes it.
[*, path_addr:ptr, path_len:int, data_addr:ptr, data_len:int | oflags:int] -> [* | err:Err]
word __fs_write
    let pa pl da dl oflags in
        pa pl oflags O_CLOEXEC bor 0o666 open_file ?ret
        let fd in
            fd da dl write_all
            fd __fs_close_written
        end
    end
end

# Creates or truncates the file and writes the data (permissions 0666 less
# the umask).
[*, path_addr:ptr, path_len:int, data_addr:ptr | data_len:int] -> [* | err:Err]
word file_write
    O_WRONLY O_CREAT bor O_TRUNC bor __fs_write
end

# Appends the data to the file, creating it if needed.
[*, path_addr:ptr, path_len:int, data_addr:ptr | data_len:int] -> [* | err:Err]
word file_append
    O_WRONLY O_CREAT bor O_APPEND bor __fs_write
end

# ---------------------------------------------------------------------------
#  Listing a directory
# ---------------------------------------------------------------------------

# The number of entries in the listing (0 for a listing of 0, none).
[* | dl:ptr|0] -> [* | n:int]
word dl_len dup if @ end as int end

# The address of entry i's 24-byte record (name offset, name length,
# type); i is not checked.
[*, dl:ptr | i:int] -> [* | entry:ptr]
word __dl_entry 24 * swap 16 + @ strbuf_data + end

# The name of entry i (from 0; the entries are sorted by name).
[*, dl:ptr | i:int] -> [*, addr:ptr in dl | len:int]
word dl_name
    over swap __dl_entry
    swap 8 + @ strbuf_data over @ + swap 8 + @
end

# The file type of entry i: DT_DIR, DT_REG, DT_LNK, ... or DT_UNKNOWN when
# the file system does not report it.
[*, dl:ptr | i:int] -> [* | type:int]
word dl_type __dl_entry 16 + @ end

# Frees the listing: its names, its entries and the listing itself (0: nothing).
[* | own dl:ptr|0] -> [*]
word dl_free
    dup 0 == if drop ret end
    dup 8 + @ strbuf_free
    dup 16 + @ strbuf_free
    hfree
end

# The names of n bytes of getdents64's records put in the names, each with a NUL and its
# type after it; how many.  (length at +16, type at +18, name at +19)
[*, names:ptr, buf:ptr | n:int] -> [* | count:int]
word __dl_take
    2 pick over strbuf_reserve drop
    0 3 pick dup strbuf_data swap strbuf_len + let names rec size count out in
        rec size + let end_ in
            while rec end_ < do
                rec 19 + dup strlen let na nl in
                    na nl is? ["." | ".."] not if
                        out na nl memcpy + 0 u8!
                        out nl + 1 + rec 18 + u8@ u8!
                        nl 2 + out+! 1 count+!
                    end
                end
                rec 16 + u16@ rec+!
            end
        end
        names 8 + out names strbuf_data - !
        count
    end
end

# The entries of a listing, in the order of their names.
[*, names:ptr | count:int] -> [* | entries:ptr]
word __dl_entries
    dup 24 * 1 max strbuf_new strlist_new let names n entries sl in
        names strbuf_data n for dup dup strlen let na nl in sl na nl strlist_push sl! nl 2 + + end end drop
        sl strlist_sort sl!
        entries strbuf_data n for i in
            sl i strlist_get let na nl in
                dup na names strbuf_data - ! dup 8 + nl ! dup 16 + na nl + 1 + u8@ !
            end
            24 +
        end drop
        entries 8 + n 24 * !
        sl strlist_free
        entries
    end
end

# The entries of a directory (without . and ..), sorted by name.  Free the
# listing with dl_free; it is 0, which has no entries, when there is an error.
[*, addr:ptr | len:int] -> [*, own dl:ptr|0 | err:Err]
word listdir
    O_RDONLY O_CLOEXEC bor 65536 bor 0 open_file ?ret
    32768 blk_alloc 256 strbuf_new 0
    let fd buf names count in
        begin
            fd buf 32768 syscall.getdents64
            dup -4 == if drop continue end
            dup 0 <= if break end
            names buf rot __dl_take count+!
        again
        fd close ignore
        buf 32768 blk_free
        dup 0 < if names strbuf_free fail-ret end drop
        24 halloc let dl in
            dl count ! dl 8 + names ! dl 16 + names count __dl_entries !
            dl 0
        end
    end
end

# ---------------------------------------------------------------------------
#  The working directory and absolute paths
# ---------------------------------------------------------------------------

# The working directory, as a new string (free it with str_free); empty
# when the system cannot tell it.
[*] -> [*, own addr:ptr | len:int]
word getcwd
    4096 strbuf_new
    dup strbuf_data 4096 syscall.getcwd
    dup 0 > if 1 - over 8 + swap ! else drop end
    strbuf_detach
end

# Makes the directory the working directory.
[*, addr:ptr | len:int] -> [* | err:Err]
word chdir
    0 _fs_cpath ?ret
    syscall.chdir as Err
end

# The path with no empty, "." or "dir/.." parts, as a new string (free it
# with str_free), from the text alone (symbolic links are not followed):
# "a//b/./c/../d/" is "a/b/d"; a relative path keeps the ".." parts it
# starts with; "" and "." are ".".
[*, addr:ptr | len:int] -> [*, own addr:ptr | len:int]
word path_normalize
    # (w: the end of what is written; no ".." takes away what is before low)
    dup 2 + halloc 0 0 0 let p n out part before c in
        p n is_absolute? if out 47 u8! end
        p n + out p n is_absolute? + dup dup let end_ root low w in
            while p end_ < do
                p u8@ c!
                1 p+!
                c 47 == if continue end
                w before!
                w root > if w 47 u8! 1 w+! end
                w part!
                begin
                    w c u8! 1 w+!
                    p end_ >= if break end
                    p u8@ c!
                    1 p+!
                    c 47 == if break end
                again
                part u8@ 46 == if
                    w part - 1 == if before w!
                    elif w part - 2 == and-if part 1 + u8@ 46 == end if
                        before low > if
                            # (the name before it goes, and its slash)
                            before w!
                            begin -1 w+! w low <= or-if w u8@ 47 == end if break end again
                        elif root out > if before w!
                        else w low! end
                    end
                end
            end
            w out == if out 46 u8! 1 w+! end
            w 0 u8!
            out w out -
        end
    end
end

# The path made absolute (from the working directory) and normalized, as
# a new string.
[*, addr:ptr | len:int] -> [*, own addr:ptr | len:int]
word path_abs
    2dup is_absolute? if path_normalize ret end
    getcwd 2swap
    let c cn p pn in
        c cn p pn path_join
        c cn str_free
        2dup path_normalize 2swap str_free
    end
end

# The path with every symbolic link, "." and ".." resolved, as a new
# string (the path must exist).
[*, addr:ptr | len:int] -> [*, own addr:ptr, len:int | err:Err]
word realpath
    2097152 0 open_file ?ret
    let fd in
        64 strbuf_new "/proc/self/fd/" strbuf_append fd as int strbuf_append_int
        0 strbuf_append_char
        4096 strbuf_new
        let link sb in
            link strbuf_data sb strbuf_data 4096 syscall.readlink
            link strbuf_free
            fd close ignore
            dup 0 < if sb strbuf_free fail-ret end
            sb 8 + swap !
            sb strbuf_detach 0
        end
    end
end

# The names between the slashes of a path, none empty, as a string list
# of parts of it.
[*, addr:ptr | len:int] -> [* | sl:List(str)]
word __fs_parts
    47 split_char strlist_new
    let all parts in
        all strlist_len for j in
            j all swap strlist_get dup if parts -rot strlist_push parts! else 2drop end
        end
        all strlist_free
        parts
    end
end

# The path as seen from the directory base (both made absolute and
# normalized first, from their text): "../c" for /a/c from /a/b; "." for
# the base itself.  A new string.
[*, path_addr:ptr, path_len:int, base_addr:ptr | base_len:int] -> [*, own addr:ptr | len:int]
word path_relative
    path_abs 2swap path_abs
    let b bn p pn in
        b bn __fs_parts p pn __fs_parts
        let bs ps in
            # the parts both start with
            0
            while dup bs strlist_len < over ps strlist_len < and and-if
                bs over strlist_get ps 3 pick strlist_get streq
            end do 1 + end
            let common in
                64 strbuf_new
                bs strlist_len common - for
                    dup strbuf_len if 47 strbuf_append_char end ".." strbuf_append
                end
                common ps strlist_len range j in
                    j >r dup strbuf_len if 47 strbuf_append_char end
                    ps r> strlist_get strbuf_append
                end
                dup strbuf_len 0 == if 46 strbuf_append_char end
                strbuf_detach
            end
            bs strlist_free ps strlist_free
        end
        b bn str_free p pn str_free
    end
end

# ---------------------------------------------------------------------------
#  More file information
# ---------------------------------------------------------------------------

# 1 when the path itself is a symbolic link (lstat: it is not followed).
[*, addr:ptr | len:int] -> [* | bool]
word is_symlink?
    0 _fs_cpath if drop 0 ret end
    _fs_stat_buf syscall.lstat 0 == and-if
        _fs_stat_buf 24 + u32@ S_IFMT band 40960 ==
    end
end

# The time of the last change of the contents in nanoseconds since 1970 (0
# when there is no such file).
[*, addr:ptr | len:int] -> [*, ns:int | err:Err]
word file_mtime_ns
    __fs_stat ?ret
    _fs_stat_buf 88 + @ 1000000000 * _fs_stat_buf 96 + @ + 0
end

# Sets the permission bits of the file (0o644 = 420).
[*, addr:ptr, len:int | mode:int] -> [* | err:Err]
word chmod
    -rot 0 _fs_cpath ?ret
    swap syscall.chmod as Err
end

# ---------------------------------------------------------------------------
#  Copying, removing and walking trees
# ---------------------------------------------------------------------------

# Copies the file's contents to a new or emptied file with the same
# permission bits (a file copied to itself stays as it is).
[*, from_addr:ptr, from_len:int, to_addr:ptr | to_len:int] -> [* | err:Err]
word copy_file
    let f fn t tn in
        f fn O_RDONLY O_CLOEXEC bor 0 open_file ?ret
        dup _fs_stat_buf syscall.fstat as Err dup if swap close ignore ret end drop
        _fs_stat_buf 24 + @ 4095 band _fs_stat_buf @ _fs_stat_buf 8 + @
        let src mode dev ino in
            # (emptied only when it is known to be another file)
            t tn O_WRONLY O_CREAT bor O_CLOEXEC bor mode open_file
            dup if src close ignore fail-ret end drop
            let out in
                out _fs_stat_buf syscall.fstat
                dup 0 == if
                    _fs_stat_buf @ dev == _fs_stat_buf 8 + @ ino == and if drop out close ignore src close ignore 0 ret end
                    # (-22, EINVAL: nothing that has a length)
                    _fs_stat_buf 48 + @ if drop out 0 syscall.ftruncate dup -22 == if drop 0 end end
                end
                dup 0 == if begin
                    drop
                    out src 0 1073741824 syscall.sendfile
                    dup -4 == if continue end
                    dup 0 <= if break end
                again end
                out mode syscall.fchmod drop
                src close ignore
                as Err out __fs_close_written
            end
        end
    end
end

# rm_tree of a path that is a directory.
[*, addr:ptr | len:int] -> [* | err:Err]
word __rm_dir
    let a n in
        a n listdir ?ret
        0 as Err
        let dl res in
            dl dl_len for j in
                a n dl j dl_name path_join
                # (what it is stands in the listing)
                2dup dl j dl_type match
                    [DT_DIR] => __rm_dir
                    [DT_UNKNOWN] => rm_tree
                    [_] => unlink dup -2 == if drop 0 end
                end
                res 0 == if res! else drop end
                str_free
            end
            dl dl_free
            a n rmdir res 0 == if res! else drop end
            res
        end
    end
end

# Removes the file, or the directory and everything in it (symbolic links
# themselves, not what they point to).  The first error met is handed on
# after removing what it could; that nothing is there is none.
[*, addr:ptr | len:int] -> [* | err:Err]
word rm_tree
    2dup is_symlink? not and-if 2dup is_dir? end if __rm_dir ret end
    unlink dup -2 == if drop 0 end
end

# Calls the quotation fn for every
# file and directory under the directory (not the directory itself), a
# directory before what is in it, names in order; type is DT_DIR, DT_REG,
# DT_LNK, ...  Symbolic links are not followed.  The path is valid only
# during the call.  The error is that of a directory that could not be
# listed (the walk goes on past it).
[*, addr:ptr, len:int | fn:(... path:str type:int -> ...)] -> [* | err:Err]
word walk
    0 as Err let a n fn res in
        a n listdir ?ret
        let dl in
            dl dl_len for i in
                dl i dl_name a n 2swap path_join
                dl i dl_type
                let p pn type in
                    type DT_UNKNOWN == if
                        p pn is_symlink? if DT_LNK else
                        p pn is_dir? if DT_DIR else DT_REG end end
                        type!
                    end
                    p pn type fn qcall
                    type DT_DIR == if
                        p pn fn walk dup res 0 == and if res! else drop end
                    end
                    p pn str_free
                end
            end
            dl dl_free
        end
        res
    end
end

# ---------------------------------------------------------------------------
#  Temporary files and safe writes
# ---------------------------------------------------------------------------

# The prefix and 12 random letters and digits, as a new string; a prefix
# without a '/' is put in $TMPDIR (or /tmp).
[*, prefix_addr:ptr | prefix_len:int] -> [*, addr:ptr | len:int]
word __fs_tmp_name
    let p pn in
        64 strbuf_new
        p pn 47 index_of_byte 0 < if
            "TMPDIR" getenv not if 2drop "/tmp" end strbuf_append 47 strbuf_append_char
        end
        p pn strbuf_append
        16 blk_alloc
        let sb buf in
            buf 12 0 syscall.getrandom drop
            12 for j in
                j buf swap + u8@ 36 % hex_char
                sb swap strbuf_append_char drop
            end
            buf 16 blk_free
            sb strbuf_detach
        end
    end
end

# Creates a new directory (permissions 0700) named the prefix and random
# characters, in $TMPDIR or /tmp when the prefix has no '/': its path as a
# new string (free it with str_free).
[*, prefix_addr:ptr | prefix_len:int] -> [*, own addr:ptr, len:int | err:Err]
word mkdtemp
    let p pn in
        8 for
            p pn __fs_tmp_name
            2dup 0o700 mkdir_mode
            dup 0 == if ret end
            -rot str_free
            dup -17 != if fail-ret end drop
        end
        -17 fail-ret
    end
end

# Creates and opens (read and write, permissions 0600) a new file named
# the prefix and random characters, as mkdtemp names directories: its path
# as a new string (free it with str_free) and the descriptor.
[*, prefix_addr:ptr | prefix_len:int] -> [*, own addr:ptr, len:int, fd:Fd | err:Err]
word temp_file
    let p pn in
        8 for
            p pn __fs_tmp_name
            2dup O_RDWR O_CREAT bor O_EXCL bor O_CLOEXEC bor 0o600 open_file
            dup 0 == if ret end
            nip -rot str_free
            dup -17 != if fail-ret end drop
        end
        -17 fail-ret
    end
end

# The new file fd gets the permissions and the owner of the one at the path it will
# replace, when there is one.  (Without its owner it gets no set-user-ID and the like.)
[*, path_addr:ptr, path_len:int | fd:Fd] -> [* | err:Err]
word __fs_keep_mode
    let p pn fd in
        p pn __fs_stat dup if dup -2 == if drop 0 end ret end drop
        _fs_stat_buf 24 + u32@
        fd _fs_stat_buf 28 + u32@ _fs_stat_buf 32 + u32@ syscall.fchown 0 < if 0o777 else 0o7777 end band
        fd swap syscall.fchmod as Err
    end
end

# Writes the file so that readers see the old contents or the new, never a
# part: the data goes to a new file beside it, which is synced and renamed
# over the path, which is unchanged when there is an error.  A file that is
# there keeps its permissions and (where it may) its owner; a new one is its
# owner's alone (0600).
[*, path_addr:ptr, path_len:int, data_addr:ptr | data_len:int] -> [* | err:Err]
word file_write_atomic
    let p pn d dn in
        p pn 47 index_of_byte 0 < if "./" p pn str_cat else p pn str_copy end
        2dup ".tmp-" str_cat 2swap str_free
        let pre:str in pre temp_file pre str_free end
        ?ret
        let t tn fd in
            fd d dn write_all
            dup 0 == if drop p pn fd __fs_keep_mode end
            dup 0 == if drop fd syscall.fsync as Err end
            fd close ignore
            dup 0 == if drop t tn p pn rename end
            dup if t tn unlink ignore end
            t tn str_free
        end
    end
end
