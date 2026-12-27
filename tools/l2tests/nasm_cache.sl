# nasm - runs the real nasm, or gives what it gave for the same input.
# For the tests only: the matrix builds this as build/l2tests/nasm-cache/nasm
# and puts that directory first in its suites' PATH (not with --no-cache),
# so that the compiler's and the suites' nasm runs come here.
#
# L2_NASM_CACHE_DIR names the store (without it nasm just runs).  An object
# is stored under the SHA-256 of all it is made from: the real nasm's path
# and contents (and those of any nasm after it in the PATH), the arguments
# but the output's name, the input's name (for a format other than bin: an
# object holds it) and the input's text.  Only a run that exits with 0 and
# prints nothing is stored.  nasm runs without the store for arguments not
# known here (-l, -M, ...), with NASMENV set, and for an input that names
# another file, the time or the environment (reads-more?).
#
# An entry is written beside its place and renamed there, so parallel runs
# see whole entries or none; it starts with its object's length and CRC-32C,
# and one that does not match them is not used.  The store is kept under
# L2_NASM_CACHE_MB (256): about one store in 64 removes the entries used
# longest ago until three quarters are left (each store does with
# L2_NASM_CACHE_TRIM set).  The store may be copied to another machine (CI
# keeps it between its runs, .forgejo/workflows/test.yml): a nasm's contents
# are its SHA-256, kept in a file .nasm-ID of the store for the inode, size
# and times ID is of.

import stdlib.sl
import str.sl
import strbuf.sl
import dyn_arr.sl
import fs.sl
import hash.sl
import process.sl

# Changes when what an entry holds or its key does.
const VERSION "l2 nasm cache 3"

# An entry's first bytes: this mark, the object's length, its CRC-32C (a
# cell each).
const HEAD 24
const MAGIC 0x31434e324c

global real                 # the real nasm's path (a string)
global real_n
global nasms                # the contents (contents-id) of each nasm of the PATH after this one
global store_dir            # the store, "" for none
global store_dirn
global rest                 # the PATH from the real nasm's directory on
global rest_n
global source               # the input's path, 0 when none was given
global source_n
global output
global output_n
global format               # -f's
global format_n
global key                  # what the key is the hash of (a strbuf)
global entry                # the entry's path
global entry_n

#fail [*, msg | len] -> [*]
word fail "nasm (the tests' cache): " 2swap str_cat eputs 1 exit end

#+cell [*, sb | addr] -> [* | sb]
# Appends the number in the cell and a space.
word +cell @ strbuf_append_int 32 strbuf_append_char end

#file-id [*, sb, path | len] -> [* | sb]
# Appends which file this is, and in what state: its device, inode, size
# and the times its contents and its inode last changed.
word file-id
    256 alloc
    let sb p pn st in
        p pn str_copy drop st syscall.stat 0 < if sb "?" strbuf_append ret end
        # (st_dev, st_ino, st_size, st_mtim, st_ctim)
        sb st +cell st 8 + +cell st 48 + +cell
        st 88 + +cell st 96 + +cell st 104 + +cell st 112 + +cell
    end
end

#contents-id [*, id, id_len, path | len] -> [*, addr | len]
# The SHA-256 of the file's contents, as the store has it for the file in
# this state (ID: file-id's), else read and kept there.
word contents-id
    let id idn p pn in
        store_dirn @ 0 == if id idn ret end
        store_dir @ store_dirn @ "/.nasm-" str_cat id idn 80 alloc sha256_hex str_cat
        let f fn in
            f fn file_read if dup 64 == if ret end end 2drop
            p pn file_read not if 2drop id idn ret end
            80 alloc sha256_hex
            let h hn in
                store_dir @ store_dirn @ mkdir_p drop
                f fn "." str_cat getpid as int int>str str_cat
                let t tn in
                    t tn h hn file_write 0 < if t tn unlink ignore
                    elif t tn f fn rename 0 < if t tn unlink ignore end
                end
                h hn
            end
        end
    end
end

#find-real [*] -> [*]
# The first nasm in PATH that is not this program, and what comes with it:
# the nasms after it, and the PATH it gets (it may be another worktree's
# cache, which looks for its real one after itself in turn).
word find-real
    "PATH" getenv not if 2drop "/usr/bin:/bin" end
    256 strbuf_new nasms!
    64 strbuf_new "/proc/self/exe" file-id strbuf_str
    0
    let path pathn self selfn at in
        path pathn 58 split_char
        let dirs in
            dirs strlist_len upto
                dirs swap strlist_get
                let d dn in
                    d dn "nasm" path_join
                    let p pn in
                        p pn is_file? if
                            64 strbuf_new p pn file-id strbuf_str
                            let id idn in
                                id idn self selfn streq not if
                                    nasms @ id idn p pn contents-id strbuf_append drop
                                    real @ 0 == if
                                        p real! pn real_n!
                                        path at + rest! pathn at - rest_n!
                                    end
                                end
                            end
                        end
                    end
                    at dn 1 + + at!
                end
            end
        end
    end
    real @ 0 == if "no nasm in PATH" fail end
end

#run-real [*] -> [*]
# The real nasm in this process's place.
word run-real
    real @ real_n @ cmd_new "PATH" rest @ rest_n @ cmd_env
    argc 1 > if argc 1 - upto 1 + arg cmd_arg end end
    cmd_exec ignore "cannot run nasm" fail
end

#keyed [*, addr | len] -> [*]
# A part of the key: its length, then itself.
word keyed
    let a n in key @ n strbuf_append_int 58 strbuf_append_char a n strbuf_append drop end
end

#read-args [*] -> [* | ok]
# The arguments into the key, the output, the input and the format; 0 for
# ones not known here.
word read-args
    "bin" format_n! format!
    1
    with i in
        while i @ argc < do
            i @ arg
            let a n in
                a n "-o" streq if
                    i @ 1 + argc >= if 0 ret end
                    i @ 1 + arg output_n! output!
                    i i @ 2 + !
                elif a n "-f" streq a n "-F" streq or a n "--before" streq or if
                    i @ 1 + argc >= if 0 ret end
                    a n keyed i @ 1 + arg keyed
                    a n "-f" streq if i @ 1 + arg format_n! format! end
                    i i @ 2 + !
                elif a n "-g" streq a n "-O0" streq or a n "-O1" streq or a n "-Ox" streq or a n "-w-all" streq or if
                    a n keyed i i @ 1 + !
                elif a n "-" starts_with? source @ or if
                    0 ret
                else
                    a source! n source_n! i i @ 1 + !
                end
            end
        end
    end
    source @ 0 != output @ 0 != and
end

#reads-more? [*, addr | len] -> [* | flag]
# Whether the text may take something in besides itself: a file (incbin,
# %include, %depend, %pathsearch), the environment (%!), or the time or the
# place (__DATE__, __?UTC_TIME?__, ...: their names are upper case).
word reads-more?
    let a n in
        0
        with i in
            while i @ n < do
                a i @ + u8@
                dup '%' == if
                    drop i @ 1 + n < if
                        a i @ + 1 + u8@
                        dup '!' == if drop 1 ret end
                        32 bor dup 'i' == over 'd' == or swap 'p' == or if
                            a i @ + n i @ - 12 min to_lower
                            2dup "%include" starts_with? 2 pick 2 pick "%depend" starts_with? or
                            -rot "%pathsearch" starts_with? or if 1 ret end
                        end
                    end
                elif 32 bor 'i' == if
                    a i @ + n i @ - 6 min to_lower "incbin" streq if 1 ret end
                elif a i @ + u8@ '_' == i @ 1 + n < and if
                    a i @ + 1 + u8@ '_' == if
                        a i @ + 2 + n i @ - 2 - 0 max
                        2dup "?" starts_with? if 1 - swap 1 + swap end
                        2dup "DATE" starts_with? 2 pick 2 pick "TIME" starts_with? or
                        2 pick 2 pick "UTC_" starts_with? or 2 pick 2 pick "POSIX_" starts_with? or
                        -rot "FILE" starts_with? or if 1 ret end
                    end
                end
                i i @ 1 + !
            end
        end
        0
    end
end

#zeros? [*, addr | len] -> [* | flag]
word zeros?
    let a n in
        n 8 / upto 8 * a + @ if 0 ret end end
        n 8 % upto a + n 8 / 8 * + u8@ if 0 ret end end
        1
    end
end

#write-sparse [*, path, path_len, head, head_len, data | len] -> [* | ok]
# Writes the file, HEAD then DATA, with holes for DATA's blocks of zeros
# (an object's data is mostly those): 1, or 0 when it cannot.
word write-sparse
    let p pn h hn d n in
        p pn O_WRONLY O_CREAT bor O_TRUNC bor O_CLOEXEC bor 438 open_file
        let fd in
            fd 0 < if 0 ret end
            hn if fd h hn write_all 0 < if fd close ignore 0 ret end end
            0
            with i in
                while i @ n < do
                    # (blocks of the file: the first ends HEAD's)
                    4096 i @ hn + 4096 % - n i @ - min
                    let k in
                        d i @ + k zeros? if
                            fd k 1 syscall.lseek drop
                        else
                            fd d i @ + k write_all 0 < if fd close ignore 0 ret end
                        end
                        i i @ k + !
                    end
                end
            end
            fd hn n + syscall.ftruncate 0 ==
            fd close 0 == and
        end
    end
end

#hit [*] -> [* | flag]
# Writes the output from the entry, when there is a right one.
word hit
    entry @ entry_n @ file_read not if 2drop 0 ret end
    let a n in
        n HEAD < if 0 ret end
        a @ MAGIC != a 8 + @ n HEAD - != or if 0 ret end
        a 16 + @ a HEAD + n HEAD - crc32c != if 0 ret end
        # (used now: the last to be removed)
        -100 entry @ entry_n @ str_copy drop 0 0 syscall.utimensat drop
        output @ output_n @ "" a HEAD + n HEAD - write-sparse
    end
end

#store [*] -> [*]
# Keeps the output as the entry; when that cannot be done, nothing is kept.
word store
    output @ output_n @ file_read not if 2drop ret end
    HEAD alloc entry @ entry_n @ "." str_cat getpid as int int>str str_cat
    let d n h t tn in
        h MAGIC ! h 8 + n ! h 16 + d n crc32c !
        t tn h HEAD d n write-sparse if
            t tn entry @ entry_n @ rename 0 < if t tn unlink ignore end
        else
            t tn unlink ignore
        end
    end
end

#by-time [*, f | g] -> [* | order]
word by-time @ swap @ swap - end

#trim-store [*, dir | len] -> [*]
# When the entries take more than the limit: removes those used longest ago
# until three quarters of it are left.
word trim-store
    256 alloc 64 da_new 0
    "L2_NASM_CACHE_MB" getenv if parse_int not if drop 256 end else 2drop 256 end 1048576 *
    with d dn st files total limit in
        d @ dn @ listdir
        dup 0 < if drop ret end
        let dl in
            dl dl_len upto
                d @ dn @ dl 3 pick dl_name path_join rot drop
                let p pn in
                    p pn str_copy drop st @ syscall.stat 0 == if
                        # [time used, disk space, path]
                        24 alloc
                        let f in
                            f st @ 88 + @ 1000000000 * st @ 96 + @ + !
                            f 8 + st @ 64 + @ 512 * !
                            f 16 + p pn str_copy drop !
                            total total @ f 8 + @ + !
                            files files @ f da_push !
                        end
                    end
                end
            end
        end
        total @ limit @ <= if ret end
        files @ q( by-time ) da_sort_by drop
        files @ da_len upto
            files @ swap da_get
            let f in
                total @ limit @ 4 / 3 * > if
                    f 16 + @ dup strlen unlink ignore
                    total total @ f 8 + @ - !
                end
            end
        end
    end
end

word main
    "L2_NASM_CACHE_DIR" getenv drop store_dirn! store_dir!
    find-real
    "L2_NASM_CACHE_DIR" getenv
    let dir dirn known in
        known not dirn 0 == or if run-real end
        "NASMENV" getenv nip nip if run-real end
        4096 strbuf_new key!
        VERSION keyed
        real @ real_n @ keyed nasms @ strbuf_str keyed
        read-args not if run-real end
        source @ source_n @ file_read not if 2drop run-real end
        let t tn in
            t tn reads-more? if run-real end
            format @ format_n @ "bin" streq not if source @ source_n @ keyed end
            t tn keyed
        end
        key @ strbuf_str 80 alloc sha256_hex
        let hash hashn in
            dir dirn hash hashn path_join entry_n! entry!
            hit if 0 ret end
            real @ real_n @ cmd_new "PATH" rest @ rest_n @ cmd_env
            argc 1 - upto 1 + arg cmd_arg end
            cmd_capture
            let oa on ea en code in
                oa on write_buf ea en ewrite_buf
                code 0 < if "cannot run nasm" fail end
                code on or en or if code ret end
                dir dirn mkdir_p drop
                store
                "L2_NASM_CACHE_TRIM" getenv nip nip
                hash hashn 2 - + 2 "00" streq or hash hashn 2 - + 2 "40" streq or
                hash hashn 2 - + 2 "80" streq or hash hashn 2 - + 2 "c0" streq or if dir dirn trim-store end
            end
        end
    end
    0
end
