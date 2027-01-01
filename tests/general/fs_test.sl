import stdlib.sl
import fs.sl
import str.sl
import fmt.sl

# Path strings (path_base, path_dir, path_ext, path_stem, path_join), then
# files and directories in a fresh directory under /tmp: create, write,
# append, read back, stat, rename, list, remove, and the errors of each.

# The value, or the error in its place.
[*, v:any | err:Err] -> [* | v:any]
inline word either dup if nip else drop end end

[*, addr:ptr | len:int] -> [*]
word show 91 putc write_buf 93 putc cr end

# Prints the path and its parts.
[*, addr:ptr | len:int] -> [*]
word parts
    let a n in
        a n "%-20s" printf
        a n path_base a n path_dir a n path_ext a n path_stem
        "base=%-9s dir=%-6s ext=%-4s stem=%s\n" printf
    end
end

[*, a_addr:ptr, a_len:int, b_addr:ptr | b_len:int] -> [*]
word joined path_join 2dup show str_free end

# Prints a directory's entries and their types.
[*, addr:ptr | len:int] -> [*]
word listing
    listdir either
    dup 0 < if "listdir failed: %d\n" printf ret end
    dup dl_len "%d entries:" printf
    dup dl_len for
        dup dup dl_len r@ -
        let dl i in
            dl i dl_name
            dl i dl_type DT_DIR == if "/" else "" end
            " %s%s" printf
        end
    end
    cr
    dl_free
end

# Runs word on dir/name for each ';'-separated name, printing nothing.
[*, dir_addr:ptr, dir_len:int, names_addr:ptr, names_len:int | word:ptr] -> [*]
word each_name
    let d dn names namesn fn in
        names namesn ";" split
        dup strlist_len for
            dup r@ 1 - strlist_get
            d dn 2swap path_join
            2dup fn call
            str_free
        end
        strlist_free
    end
end

[*, addr:ptr | len:int] -> [*]
word __make "" file_write ignore end

[*, addr:ptr | len:int] -> [*]
word __remove unlink ignore end

[*, dir_addr:ptr, dir_len:int, names_addr:ptr | names_len:int] -> [*]
word makefiles &__make each_name end

[*, dir_addr:ptr, dir_len:int, names_addr:ptr | names_len:int] -> [*]
word removefiles &__remove each_name end

word main
    "/usr/lib/libc.so.6" parts
    "/usr/lib/" parts
    "usr" parts
    "/usr" parts
    "/" parts
    "a//b.txt" parts
    "archive.tar.gz" parts
    ".bashrc" parts
    "dir.d/file" parts
    "a/.." parts
    "name." parts
    "" parts

    "a" "b" joined
    "a/" "b" joined
    "a" "/b" joined
    "" "b" joined
    "a" "" joined
    "a" 0 0 joined
    "/" "etc/passwd" joined

    syscall.getpid "/tmp/l2-fs-test-%d" sprintf
    let d dn in
        d dn "x/y/z" path_join
        d dn "a.txt" path_join
        d dn "b.txt" path_join
        let deep deepn a an b bn in
            d dn exists? puti cr
            d dn mkdir as int puti cr
            d dn mkdir as int puti cr
            d dn exists? d dn is_dir? d dn is_file? "exists=%d dir=%d file=%d\n" printf

            a an "hello\n" file_write as int puti cr
            a an " world\n" file_append as int puti cr
            a an file_size either puti cr
            a an file_mtime ignore 1600000000 > puti cr
            a an file_mode ignore S_IFMT band S_IFREG == puti cr
            a an exists? a an is_dir? a an is_file? "exists=%d dir=%d file=%d\n" printf
            a an file_read "err=%d " printf dup "len=%d " printf 2dup write_buf str_free

            deep deepn mkdir as int puti cr
            deep deepn mkdir_p as int puti cr
            deep deepn mkdir_p as int puti cr
            deep deepn is_dir? puti cr
            a an mkdir_p as int puti cr

            a an b bn rename as int puti cr
            a an b bn rename as int puti cr
            a an exists? b bn exists? "a=%d b=%d\n" printf
            d dn listing
            # more entries, created out of order
            d dn "zeta;Beta;alpha;b10;b2;_x;alpha2" makefiles
            d dn listing
            d dn "zeta;Beta;alpha;b10;b2;_x;alpha2" removefiles
            b bn listing
            "/nonexistent-dir-l2" listing

            "/nonexistent-dir-l2/f" file_read "addr=%x len=%d err=%d\n" printf
            "/nonexistent-dir-l2/f" "x" file_write as int puti cr
            "/nonexistent-dir-l2" file_size either puti cr

            # a path holding a NUL byte is refused (not cut there, which
            # would remove b)
            bn 2 + alloc let z in
                z b bn memcpy 2drop
                z bn + 0 u8! z bn + 1 + 'x' u8!
                z bn 2 + unlink as int puti cr
                z bn 2 + free
            end
            b bn unlink as int puti cr
            b bn unlink as int puti cr
            deep deepn rmdir as int puti cr
            deep deepn path_dir rmdir as int puti cr
            deep deepn path_dir path_dir rmdir as int puti cr
            d dn rmdir as int puti cr
            d dn rmdir as int puti cr
            d dn exists? puti cr

            deep deepn str_free
            a an str_free
            b bn str_free
        end
        d dn str_free
    end

    # a path too long for the static buffer
    5000 alloc dup 5000 47 memset_bytes
    dup 5000 exists? puti cr
    dup 5000 mkdir as int puti cr
    5000 free
    0
end
