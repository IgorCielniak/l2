# fs - paths, files and directories
#
#   "logs" "today.txt" path_join          # a new string: logs/today.txt
#   2dup "hello\n" file_write drop        # create or truncate, then write
#   2dup file_read drop ... str_free      # the whole file as a new string
#   str_free
#
#   "/usr/lib/libc.so.6" path_base        # libc.so.6 (a part of the input)
#   "src" listdir                         # names, sorted: dl_len, dl_name
#
# Paths are ordinary strings (addr len): they need no NUL terminator, as
# each one is copied into a static buffer for the system call (so a path
# must be shorter than 4096 bytes, else the call fails with -36,
# ENAMETOOLONG, and hold no NUL byte, else it fails with -22, EINVAL).
# The calls return 0 (or a count) on success and a negative errno on
# failure, as the system calls do.
#
# path_base, path_dir, path_ext and path_stem return a part of their input
# (or a constant such as "."), nothing to free.  path_join and file_read
# return new strings: free them with str_free.  A listing is freed with
# dl_free.
#
# Listing layout (24 bytes):
#   [dl +  0]  number of entries
#   [dl +  8]  names (a strbuf, NUL-separated)
#   [dl + 16]  entries (a strbuf of 24-byte records: name offset, name
#              length, file type as getdents64 reports it)

import stdlib.sl
import strbuf.sl
import str.sl
import arr.sl

const DT_UNKNOWN 0
const DT_DIR 4
const DT_REG 8
const DT_LNK 10

const S_IFMT 61440
const S_IFDIR 16384
const S_IFREG 32768

# Two path buffers (a call may take two paths) and a struct stat, in .bss.
#__fs_reserve [*] -> [*]
word __fs_reserve
end
immediate compile-only
__fs_reserve

#__fs_path_buf [*] -> [* | addr]
# The two static 4096-byte buffers that paths are copied into,
# NUL-terminated, for the system calls.
:asm __fs_path_buf {
    lea rax, [rel __tls_main]
    cmp qword [rel l2_tls_on], 0
    je .tls1
    mov rax, [gs:8]
.tls1:
    add rax, 4096
    sub r12, 8
    mov [r12], rax
}
;

#__fs_stat_buf [*] -> [* | addr]
# The static struct stat (144 bytes) that __fs_stat and file_read fill.
:asm __fs_stat_buf {
    lea rax, [rel __tls_main]
    cmp qword [rel l2_tls_on], 0
    je .tls2
    mov rax, [gs:8]
.tls2:
    add rax, 272
    sub r12, 8
    mov [r12], rax
}
;

#__fs_cpath [*, addr, len | slot] -> [* | cstr]
# The path copied, NUL-terminated, into path buffer 0 or 1; -36
# (ENAMETOOLONG) when it is too long, -22 (EINVAL) when it holds a NUL
# byte (the system would read a shorter path than the one given).
word __fs_cpath
    4096 * __fs_path_buf +
    with a n buf in
        n @ 4096 >= if
            -36
        else a @ n @ 0 index_of_byte 0 >= if
            -22
        else
            buf @ a @ n @ memcpy + 0 c!
            buf @
        end end
    end
end

# ---------------------------------------------------------------------------
#  Path strings
# ---------------------------------------------------------------------------

#__fs_strip_slashes [*, addr | len] -> [*, addr | len]
# Drops trailing slashes, keeping at least one byte.
word __fs_strip_slashes
    while dup 1 > 2 pick 2 pick + 1 - c@ 47 == and do 1 - end
end

#path_base [*, addr | len] -> [*, addr | len]
# The last component: "/usr/lib/" -> "lib", "a" -> "a", "/" -> "/",
# "" -> "".
word path_base
    __fs_strip_slashes
    with a n in
        n @ 1 == a @ c@ 47 == and if
            a @ 1
        else
            a @ n @ 47 last_index_of_byte 1 +
            a @ over + swap n @ swap -
        end
    end
end

#path_dir [*, addr | len] -> [*, addr | len]
# All but the last component: "/usr/lib" -> "/usr", "usr" -> ".",
# "/usr" -> "/", "/" -> "/", "a//b" -> "a", "" -> ".".
word path_dir
    __fs_strip_slashes
    with a n in
        a @ n @ 47 last_index_of_byte
        dup 0 < if
            drop "."
        else
            while dup 0 > a @ 2 pick + 1 - c@ 47 == and do 1 - end
            dup 0 == if drop a @ 1 else a @ swap end
        end
    end
end

#path_ext [*, addr | len] -> [*, addr | len]
# The last component's path_ext, with its dot: "a/b.tar.gz" -> ".gz";
# "" for "a/b", ".bashrc" and "..".
word path_ext
    path_base
    with a n in
        a @ n @ 46 last_index_of_byte
        dup 0 > a @ n @ ".." streq not and if
            a @ over + n @ rot -
        else
            drop a @ n @ + 0
        end
    end
end

#path_stem [*, addr | len] -> [*, addr | len]
# The last component without its path_ext: "a/b.tar.gz" -> "b.tar".
word path_stem
    path_base 2dup path_ext nip -
end

#path_join [*, a_addr, a_len, b_addr | b_len] -> [*, addr | len]
# The path b relative to a, as a new string (free it with str_free): a and
# b with one '/' between them; b alone when it is absolute or a is empty.
word path_join
    with a an b bn in
        an @ bn @ + 2 + strbuf_new
        bn @ 0 > if b @ c@ 47 == else 0 end an @ 0 == or not if
            a @ an @ strbuf_append
            a @ an @ + 1 - c@ 47 != if 47 strbuf_append_char end
        end
        b @ bn @ strbuf_append
        strbuf_detach
    end
end

# ---------------------------------------------------------------------------
#  File information
# ---------------------------------------------------------------------------

#__fs_stat [*, addr | len] -> [* | res]
# stat() into the static stat buffer: 0 or a negative errno.
word __fs_stat
    0 __fs_cpath dup 0 < if ret end
    __fs_stat_buf syscall.stat
end

#exists? [*, addr | len] -> [* | flag]
# 1 when the path names something (a symbolic link is followed).
word exists? __fs_stat 0 == end

#is_dir? [*, addr | len] -> [* | flag]
# 1 when the path names a directory (a symbolic link is followed), else 0.
word is_dir?
    __fs_stat 0 == if
        __fs_stat_buf 24 + @ 4294967295 band S_IFMT band S_IFDIR ==
    else
        0
    end
end

#is_file? [*, addr | len] -> [* | flag]
# 1 for a regular file.
word is_file?
    __fs_stat 0 == if
        __fs_stat_buf 24 + @ 4294967295 band S_IFMT band S_IFREG ==
    else
        0
    end
end

#file_size [*, addr | len] -> [* | size]
# The size in bytes, or a negative errno.
word file_size
    __fs_stat dup 0 == if drop __fs_stat_buf 48 + @ end
end

#file_mtime [*, addr | len] -> [* | seconds]
# The time of the last change of the contents (seconds since 1970), or a
# negative errno.
word file_mtime
    __fs_stat dup 0 == if drop __fs_stat_buf 88 + @ end
end

#file_mode [*, addr | len] -> [* | mode]
# The type and permission bits (st_mode), or a negative errno.
word file_mode
    __fs_stat dup 0 == if drop __fs_stat_buf 24 + @ 4294967295 band end
end

# ---------------------------------------------------------------------------
#  Changing the file system
# ---------------------------------------------------------------------------

#mkdir_mode [*, addr, len | mode] -> [* | res]
# Creates a directory with the permission bits mode (less the umask).
word mkdir_mode
    -rot 0 __fs_cpath dup 0 < if nip ret end
    swap syscall.mkdir
end

#mkdir [*, addr | len] -> [* | res]
# Creates a directory (permissions 0777 less the umask).
word mkdir 511 mkdir_mode end

#mkdir_p [*, addr | len] -> [* | res]
# Creates a directory and any missing parents; 0 also when it exists.
word mkdir_p
    1 with a n i in
        while i @ n @ < do
            a @ i @ + c@ 47 == if
                a @ i @ mkdir dup 0 < over -17 != and if ret end drop
            end
            i i @ 1 + !
        end
        a @ n @ mkdir
        dup -17 == if drop a @ n @ is_dir? if 0 else -17 end end
    end
end

#rmdir [*, addr | len] -> [* | res]
# Removes an empty directory.
word rmdir
    0 __fs_cpath dup 0 < if ret end
    syscall.rmdir
end

#unlink [*, addr | len] -> [* | res]
# Removes a file.
word unlink
    0 __fs_cpath dup 0 < if ret end
    syscall.unlink
end

#rename [*, from_addr, from_len, to_addr | to_len] -> [* | res]
# Renames (moves) a file or directory, replacing an existing target file.
word rename
    1 __fs_cpath dup 0 < if nip nip ret end
    -rot 0 __fs_cpath dup 0 < if nip ret end
    swap syscall.rename
end

# ---------------------------------------------------------------------------
#  Whole files
# ---------------------------------------------------------------------------

#open_file [*, path_addr, path_len, flags | mode] -> [* | fd]
# Opens the path (no NUL needed) with the open(2) flags (O_RDONLY,
# O_WRONLY O_CREAT bor O_TRUNC bor, ...: see linux.sl) and the permission
# bits for a file it creates (0o644 is 420): the descriptor, or a
# negative errno (-36, ENAMETOOLONG, for a path of 4096 bytes or more).
word open_file
    2swap 0 __fs_cpath dup 0 < if nip nip ret end
    -rot syscall.open
end

#file_read [*, path_addr | path_len] -> [*, addr, len | ok]
# The whole file as a new string (NUL-terminated; free it with str_free).
# On failure ok is 0, addr 0 and len the negative errno.
word file_read
    O_RDONLY O_CLOEXEC bor 0 open_file
    dup 0 < if 0 swap 0 ret end
    # the size is only a hint: files in /proc report 0
    dup __fs_stat_buf syscall.fstat drop
    __fs_stat_buf 48 + @ 0 max 1 + strbuf_new
    with fd sb in
        begin
            sb @ strbuf_cap sb @ strbuf_len == if sb @ 4096 strbuf_reserve drop end
            fd @ sb @ strbuf_data sb @ strbuf_len +
            sb @ strbuf_cap sb @ strbuf_len - read
            dup -4 == if drop continue end
            dup 0 < if
                fd @ syscall.close drop
                sb @ strbuf_free
                0 swap 0 ret
            end
            dup 0 == if drop break end
            sb @ 8 + sb @ strbuf_len rot + !
        again
        fd @ syscall.close drop
        sb @ strbuf_detach 1
    end
end

#file_read_into [*, path_addr, path_len, buf | cap] -> [* | n]
# Reads the file into buf, at most cap bytes (no allocation): the number of
# bytes read, or a negative errno.  It reads until buf is full or the file
# ends; an error after some bytes were read gives those bytes.
word file_read_into
    0 with pa pl buf cap got in
        pa @ pl @ O_RDONLY O_CLOEXEC bor 0 open_file
        dup 0 < if ret end
        with fd in
            begin
                got @ cap @ >= if break end
                fd @ buf @ got @ + cap @ got @ - read
                dup -4 == if drop continue end
                dup 0 < if got @ 0 > if drop else fd @ syscall.close drop ret end break end
                dup 0 == if drop break end
                got @ + got swap !
            again
            fd @ syscall.close drop
            got @
        end
    end
end

#fd_read_all [* | fd] -> [*, addr, len | res]
# Everything that can be read from fd until the end of its input, as a new
# string (free it with str_free).  res is 0 when the input ended, or the
# negative errno of a read that failed; the string holds what was read
# before it either way.
word fd_read_all
    256 strbuf_new
    with fd sb in
        begin
            sb @ strbuf_cap sb @ strbuf_len - 0 == if sb @ 4096 strbuf_reserve drop end
            fd @ sb @ strbuf_data sb @ strbuf_len +
            sb @ strbuf_cap sb @ strbuf_len - read
            dup -4 == if drop continue end
            dup 0 <= if break end
            sb @ 8 + sb @ strbuf_len rot + !
        again
        sb @ strbuf_detach rot
    end
end

#read_stdin [*] -> [*, addr, len | res]
# fd_read_all of standard input.
word read_stdin 0 fd_read_all end

#__fs_write [*, path_addr, path_len, data_addr, data_len | oflags] -> [* | res]
# Opens the path with oflags (permissions 0666 less the umask), writes all
# the data and closes it: the number of bytes written, or a negative errno.
word __fs_write
    with pa pl da dl oflags in
        pa @ pl @ oflags @ O_CLOEXEC bor 438 open_file
        dup 0 < if ret end
        with fd in
            fd @ da @ dl @ write_all
            fd @ syscall.close drop
        end
    end
end

#file_write [*, path_addr, path_len, data_addr | data_len] -> [* | res]
# Creates or truncates the file and writes the data (permissions 0666 less
# the umask): the number of bytes written, or a negative errno.
word file_write
    O_WRONLY O_CREAT bor O_TRUNC bor __fs_write
end

#file_append [*, path_addr, path_len, data_addr | data_len] -> [* | res]
# Appends the data to the file, creating it if needed.
word file_append
    O_WRONLY O_CREAT bor O_APPEND bor __fs_write
end

# ---------------------------------------------------------------------------
#  Listing a directory
# ---------------------------------------------------------------------------

#dl_len [* | dl] -> [* | n]
# The number of entries in the listing.
word dl_len @ end

#__dl_entry [*, dl | i] -> [* | entry]
# The address of entry i's 24-byte record (name offset, name length,
# type); i is not checked.
word __dl_entry 24 * swap 16 + @ strbuf_data + end

#dl_name [*, dl | i] -> [*, addr | len]
# The name of entry i (from 0; the entries are sorted by name).
word dl_name
    over swap __dl_entry
    swap 8 + @ strbuf_data over @ + swap 8 + @
end

#dl_type [*, dl | i] -> [* | type]
# The file type of entry i: DT_DIR, DT_REG, DT_LNK, ... or DT_UNKNOWN when
# the file system does not report it.
word dl_type __dl_entry 16 + @ end

#dl_free [* | dl] -> [*]
# Frees the listing: its names, its entries and the listing itself.
word dl_free
    dup 8 + @ strbuf_free
    dup 16 + @ strbuf_free
    hfree
end

#__dl_swap [*, a | b] -> [*]
# Exchanges two 24-byte entries.
word __dl_swap
    with a b in
        3 for
            a @ r@ 1 - 8 * + @
            b @ r@ 1 - 8 * + @
            a @ r@ 1 - 8 * + swap !
            b @ r@ 1 - 8 * + swap !
        end
    end
end

#__dl_less? [*, dl, i | j] -> [* | flag]
# 1 when entry i's name sorts before entry j's.
word __dl_less?
    with dl i j in
        dl @ i @ dl_name dl @ j @ dl_name strcmp 0 <
    end
end

#__dl_sort [* | dl] -> [*]
# Sorts the entries by name (Shell sort).
word __dl_sort
    dup dl_len 2 / 0 0
    with dl gap i j in
        while gap @ 0 > do
            i gap @ !
            while i @ dl @ dl_len < do
                j i @ !
                while j @ gap @ >= if dl @ j @ dup gap @ - __dl_less? else 0 end do
                    dl @ j @ __dl_entry dl @ j @ gap @ - __dl_entry __dl_swap
                    j j @ gap @ - !
                end
                i i @ 1 + !
            end
            gap gap @ 2 / !
        end
    end
end

#__dl_put [*, sb | x] -> [* | sb]
# Appends a cell to a strbuf.
word __dl_put
    with sb x in
        sb @ 8 strbuf_reserve
        dup strbuf_data over strbuf_len + x @ !
        dup 8 + over strbuf_len 8 + !
    end
end

#listdir [*, addr | len] -> [* | dl]
# The entries of a directory (without . and ..), sorted by name, or a
# negative errno.  Free the listing with dl_free.
word listdir
    O_RDONLY O_CLOEXEC bor 65536 bor 0 open_file
    dup 0 < if ret end
    32768 alloc
    24 halloc
    with fd buf dl in
        dl @ 0 !
        dl @ 8 + 256 strbuf_new !
        dl @ 16 + 256 strbuf_new !
        begin
            fd @ buf @ 32768 syscall.getdents64
            dup -4 == if drop continue end
            dup 0 < if
                fd @ syscall.close drop
                buf @ 32768 free
                dl @ dl_free
                ret
            end
            dup 0 == if drop break end
            # walk the records: length at +16, type at +18, name at +19
            0
            while 2dup > do
                buf @ over +
                with rec in
                    rec @ 19 + dup strlen
                    with na nl in
                        na @ nl @ "." streq na @ nl @ ".." streq or not if
                            dl @ 16 + @
                            dl @ 8 + @ strbuf_len __dl_put
                            nl @ __dl_put
                            rec @ 18 + c@ __dl_put drop
                            dl @ 8 + @ na @ nl @ strbuf_append 0 strbuf_append_char drop
                            dl @ dup @ 1 + !
                        end
                    end
                    rec @ 16 + @ 65535 band +
                end
            end
            2drop
        again
        fd @ syscall.close drop
        buf @ 32768 free
        dl @ dup __dl_sort
    end
end

# ---------------------------------------------------------------------------
#  The working directory and absolute paths
# ---------------------------------------------------------------------------

#getcwd [*] -> [*, addr | len]
# The working directory, as a new string (free it with str_free); empty
# when the system cannot tell it.
word getcwd
    4096 strbuf_new
    dup strbuf_data 4096 syscall.getcwd
    dup 0 > if 1 - over 8 + swap ! else drop end
    strbuf_detach
end

#chdir [*, addr | len] -> [* | res]
# Makes the directory the working directory: 0, or a negative errno.
word chdir
    0 __fs_cpath dup 0 < if ret end
    syscall.chdir
end

#is_absolute? [*, addr | len] -> [* | flag]
# 1 when the path starts with '/'.
word is_absolute? 0 > if c@ 47 == else drop 0 end end

#path_normalize [*, addr | len] -> [*, addr | len]
# The path with no empty, "." or "dir/.." parts, as a new string (free it
# with str_free), from the text alone (symbolic links are not followed):
# "a//b/./c/../d/" is "a/b/d"; a relative path keeps the ".." parts it
# starts with; "" and "." are ".".
word path_normalize
    with a n in
        n @ 1 + strbuf_new strlist_new
        a @ n @ is_absolute?
        with sb parts abs in
            a @ n @ 47 split_char
            with all in
                all @ strlist_len upto
                    all @ swap strlist_get
                    2dup "" streq >r 2dup "." streq r> or if
                        2drop
                    else 2dup ".." streq if
                        parts @ strlist_len 0 > if
                            parts @ dup strlist_len 1 - strlist_get ".." streq not
                        else 0 end
                        if
                            2drop parts @ da_pop drop da_pop drop drop
                        else
                            abs @ if 2drop else parts @ -rot strlist_push parts swap ! end
                        end
                    else
                        parts @ -rot strlist_push parts swap !
                    end
                end
                all @ strlist_free
            end
            abs @ if sb @ 47 strbuf_append_char drop end
            parts @ "/" join
            with ja jn in sb @ ja @ jn @ strbuf_append drop ja @ jn @ str_free end
            sb @ strbuf_len 0 == if sb @ 46 strbuf_append_char drop end
            parts @ strlist_free
            sb @ strbuf_detach
        end
    end
end

#path_abs [*, addr | len] -> [*, addr | len]
# The path made absolute (from the working directory) and normalized, as
# a new string.
word path_abs
    2dup is_absolute? if path_normalize ret end
    getcwd 2swap
    with c cn p pn in
        c @ cn @ p @ pn @ path_join
        c @ cn @ str_free
        2dup path_normalize 2swap str_free
    end
end

#realpath [*, addr | len] -> [*, addr, len | res]
# The path with every symbolic link, "." and ".." resolved, as a new
# string, and 0; or an empty string and a negative errno (the path must
# exist).
word realpath
    2097152 0 open_file
    dup 0 < if 0 strbuf_new strbuf_detach rot ret end
    with fd in
        64 strbuf_new "/proc/self/fd/" strbuf_append fd @ strbuf_append_int
        0 strbuf_append_char
        4096 strbuf_new
        with link sb in
            link @ strbuf_data sb @ strbuf_data 4096 syscall.readlink
            dup 0 >= if sb @ 8 + swap ! 0 end
            link @ strbuf_free
            fd @ syscall.close drop
            sb @ strbuf_detach rot
        end
    end
end

#__fs_parts [*, addr | len] -> [* | sl]
# The names between the slashes of a path, none empty, as a string list
# of parts of it.
word __fs_parts
    47 split_char strlist_new
    with all parts in
        all @ strlist_len upto
            all @ swap strlist_get dup if parts @ -rot strlist_push parts swap ! else 2drop end
        end
        all @ strlist_free
        parts @
    end
end

#path_relative [*, path_addr, path_len, base_addr | base_len] -> [*, addr | len]
# The path as seen from the directory base (both made absolute and
# normalized first, from their text): "../c" for /a/c from /a/b; "." for
# the base itself.  A new string.
word path_relative
    path_abs 2swap path_abs
    with b bn p pn in
        b @ bn @ __fs_parts p @ pn @ __fs_parts
        with bs ps in
            # the parts both start with
            0
            while dup bs @ strlist_len < over ps @ strlist_len < and if
                bs @ over strlist_get ps @ 3 pick strlist_get streq
            else 0 end do 1 + end
            with common in
                64 strbuf_new
                bs @ strlist_len common @ - upto
                    drop dup strbuf_len if 47 strbuf_append_char end ".." strbuf_append
                end
                common @ ps @ strlist_len range
                    >r dup strbuf_len if 47 strbuf_append_char end
                    ps @ r> strlist_get strbuf_append
                end
                dup strbuf_len 0 == if 46 strbuf_append_char end
                strbuf_detach
            end
            bs @ strlist_free ps @ strlist_free
        end
        b @ bn @ str_free p @ pn @ str_free
    end
end

# ---------------------------------------------------------------------------
#  More file information
# ---------------------------------------------------------------------------

#is_symlink? [*, addr | len] -> [* | flag]
# 1 when the path itself is a symbolic link (lstat: it is not followed).
word is_symlink?
    0 __fs_cpath dup 0 < if drop 0 ret end
    __fs_stat_buf syscall.lstat 0 == if
        __fs_stat_buf 24 + @ 4294967295 band S_IFMT band 40960 ==
    else
        0
    end
end

#file_mtime_ns [*, addr | len] -> [* | ns]
# The time of the last change of the contents in nanoseconds since 1970,
# or a negative errno.
word file_mtime_ns
    __fs_stat dup 0 == if
        drop __fs_stat_buf 88 + @ 1000000000 * __fs_stat_buf 96 + @ +
    end
end

#chmod [*, addr, len | mode] -> [* | res]
# Sets the permission bits of the file (0o644 = 420): 0 or a negative
# errno.
word chmod
    -rot 0 __fs_cpath dup 0 < if nip ret end
    swap syscall.chmod
end

# ---------------------------------------------------------------------------
#  Copying, removing and walking trees
# ---------------------------------------------------------------------------

#copy_file [*, from_addr, from_len, to_addr | to_len] -> [* | res]
# Copies the file's contents to a new or emptied file with the same
# permission bits: 0, or a negative errno.
word copy_file
    with f fn t tn in
        f @ fn @ O_RDONLY O_CLOEXEC bor 0 open_file
        dup 0 < if ret end
        dup __fs_stat_buf syscall.fstat drop
        __fs_stat_buf 24 + @ 4095 band
        with src mode in
            t @ tn @ O_WRONLY O_CREAT bor O_TRUNC bor O_CLOEXEC bor mode @ open_file
            dup 0 < if src @ syscall.close drop ret end
            with out in
                0
                begin
                    drop
                    out @ src @ 0 1073741824 syscall.sendfile
                    dup -4 == if continue end
                    dup 0 <= if break end
                again
                0 min
                out @ mode @ syscall.fchmod drop
                out @ syscall.close drop
                src @ syscall.close drop
            end
        end
    end
end

#rm_tree [*, addr | len] -> [* | res]
# Removes the file, or the directory and everything in it (symbolic links
# themselves, not what they point to): 0, or the first negative errno
# met (after removing what it could).  0 also when nothing is there.
word rm_tree
    with a n in
        a @ n @ is_symlink? a @ n @ is_dir? not or if
            a @ n @ unlink dup -2 == if drop 0 end ret
        end
        a @ n @ listdir
        dup 0 < if ret end
        0
        with dl res in
            dl @ dl_len upto
                dl @ swap dl_name a @ n @ 2swap path_join
                2dup rm_tree res @ 0 == if res swap ! else drop end
                str_free
            end
            dl @ dl_free
            a @ n @ rmdir res @ 0 == if res swap ! else drop end
            res @
        end
    end
end

#walk [*, addr, len | fn] -> [* | res]
# Calls the word at fn [*, path_addr, path_len | type] -> [*] for every
# file and directory under the directory (not the directory itself), a
# directory before what is in it, names in order; type is DT_DIR, DT_REG,
# DT_LNK, ...  Symbolic links are not followed.  The path is valid only
# during the call.  0, or the negative errno of a directory that could not
# be listed (the walk goes on past it).
word walk
    0 with a n fn res in
        a @ n @ listdir
        dup 0 < if ret end
        with dl in
            dl @ dl_len upto
                with i in
                    dl @ i @ dl_name a @ n @ 2swap path_join
                    dl @ i @ dl_type
                    with p pn type in
                        type @ DT_UNKNOWN == if
                            p @ pn @ is_symlink? if DT_LNK else
                            p @ pn @ is_dir? if DT_DIR else DT_REG end end
                            type swap !
                        end
                        p @ pn @ type @ fn @ call
                        type @ DT_DIR == if
                            p @ pn @ fn @ walk dup res @ 0 == and if res swap ! else drop end
                        end
                        p @ pn @ str_free
                    end
                end
            end
            dl @ dl_free
        end
        res @
    end
end

# ---------------------------------------------------------------------------
#  Temporary files and safe writes
# ---------------------------------------------------------------------------

#__fs_tmp_name [*, prefix_addr | prefix_len] -> [*, addr | len]
# The prefix and 12 random letters and digits, as a new string; a prefix
# without a '/' is put in $TMPDIR (or /tmp).
word __fs_tmp_name
    with p pn in
        64 strbuf_new
        p @ pn @ 47 index_of_byte 0 < if
            "TMPDIR" getenv not if 2drop "/tmp" end strbuf_append 47 strbuf_append_char
        end
        p @ pn @ strbuf_append
        16 alloc
        with sb buf in
            buf @ 12 0 syscall.getrandom drop
            12 upto
                buf @ swap + c@ 36 % hex_char
                sb @ swap strbuf_append_char drop
            end
            buf @ 16 free
            sb @ strbuf_detach
        end
    end
end

#mkdtemp [*, prefix_addr | prefix_len] -> [*, addr, len | res]
# Creates a new directory (permissions 0700) named the prefix and random
# characters, in $TMPDIR or /tmp when the prefix has no '/': its path as a
# new string (free it with str_free, also on failure), and 0 or a negative
# errno.
word mkdtemp
    with p pn in
        8 for
            p @ pn @ __fs_tmp_name
            2dup 448 mkdir_mode
            dup -17 != if rdrop ret end
            drop str_free
        end
        p @ pn @ __fs_tmp_name -17
    end
end

#temp_file [*, prefix_addr | prefix_len] -> [*, addr, len | fd]
# Creates and opens (read and write, permissions 0600) a new file named
# the prefix and random characters, as mkdtemp names directories: its path
# as a new string (free it with str_free, also on failure) and the
# descriptor, or a negative errno.
word temp_file
    with p pn in
        8 for
            p @ pn @ __fs_tmp_name
            2dup O_RDWR O_CREAT bor O_EXCL bor O_CLOEXEC bor 384 open_file
            dup -17 != if rdrop ret end
            drop str_free
        end
        p @ pn @ __fs_tmp_name -17
    end
end

#file_write_atomic [*, path_addr, path_len, data_addr | data_len] -> [* | res]
# Writes the file so that readers see the old contents or the new, never a
# part: the data goes to a new file beside it, which is synced and renamed
# over the path.  0, or a negative errno (the path unchanged).
word file_write_atomic
    with p pn d dn in
        p @ pn @ 47 index_of_byte 0 < if "./" p @ pn @ str_cat else p @ pn @ str_copy end
        2dup ".tmp-" str_cat 2swap str_free
        with t tn in
            t @ tn @ temp_file
            with fd in
                fd @ 0 < if fd @ else
                    fd @ d @ dn @ write_all
                    dup dn @ == if drop fd @ syscall.fsync else dup 0 >= if drop -5 end end
                    fd @ syscall.close drop
                    dup 0 == if drop 2dup p @ pn @ rename end
                    dup 0 < if >r 2dup unlink drop r> end
                end
                >r str_free r>
            end
            t @ tn @ str_free
        end
    end
end
