# Of l2s.sl, the compiler: what the compile reads, noted for the build cache
# (l2s_build.sl, which keeps it beside the assembly).

var bc-on                       # the build cache is used: what the compile reads recorded
var bc-fx                       # compile-time code with effects ran
var bc-deps                     # the files read ('f' and the path) and the places not found ('a'), a list
var bc-key                      # the options' text (a string record)
var bc-dir                      # the cache's directory (a C string)
var bc-man                      # the entry's manifest (a C string)
var bc-cwd                      # the working directory (a C string)
var bc-notes                    # what the compile told on stderr

# A file of size 0 gives something all the same.
[* | path:ptr] -> [* | bool]
word bc-more?
    0 0 syscall.open
    dup 0 < if drop 0 ret end
    dup statbuf 1 syscall.read 0 >
    swap syscall.close drop
end

# The bytes written to the file.
[*, path:ptr, addr:ptr | n:int] -> [*]
word bc-write
    let p a n in
        p 0x241 420 syscall.open
        dup 0 < if drop ret end
        dup a n write-all
        syscall.close drop
    end
end

# Compile-time code looks a key of a map up: an event's times are an input
# (the compile is not cached).
[*, key:ptr | n:int] -> [*]
word bc-time-key
    2dup "timestamp_ns" s= rot rot "duration_ns" s= or if bc-fx 1 ! end
end

# It takes all of a map's values.
[* | m:CtMap] -> [*]
word bc-map-times
    let m:CtMap in
        bc-on @ 0 == if ret end
        m.keys@ CtList.count@ for i in
            m.keys@ i list-at val@
            let k v in k 1 == if v str-text bc-time-key end end
        end
    end
end

# The file's identity (its times, size and inode; flag: it is there).
[* | path:ptr] -> [* | bool]
word tb-identity
    statbuf syscall.newstat 0 < if 0 ret end
    statbuf Stat.mtime@ tb-dec '.' tb-byte statbuf Stat.mtime_ns@ tb-dec ':' tb-byte
    statbuf Stat.size@ tb-dec ':' tb-byte
    statbuf Stat.ctime@ tb-dec '.' tb-byte statbuf Stat.ctime_ns@ tb-dec ':' tb-byte
    statbuf Stat.ino@ tb-dec
    1
end

# The file's bytes, in a buffer of the heap (0 0: it cannot be read; the
# caller frees the buffer).
[* | path:ptr] -> [*, addr:ptr | n:int]
word bc-read
    0 0 syscall.open
    dup 0 < if drop 0 0 ret end
    dup statbuf syscall.fstat drop
    statbuf Stat.size@ dup 1 + halloc 0
    let fd size buf got in
        while got size < do
            fd buf got + size got - syscall.read
            dup 1 < if drop got size! else got+! end
        end
        fd syscall.close drop
        buf got
    end
end

# The file's content's hash (flag: it could be read, and is a file whose size
# is that of its content: not a directory, a device, or one the kernel makes
# as it is read).
[* | path:ptr] -> [* | bool]
word tb-file-hash
    let p in
        p statbuf syscall.newstat 0 < if 0 ret end
        statbuf Stat.mode@ 0xf000 band 0x8000 == not if 0 ret end
        statbuf Stat.size@ p bc-read
        let size b n in
            b 0 == if 0 ret end
            n size == n 0 == if p bc-more? not else 1 end and
            dup if b n tb-hash end
            b hfree
        end
    end
end

[* | path:ptr] -> [* | bool]
word file-there? 0 syscall.access 0 == end

# What the compile read ('f' a file) or looked for and did not find
# ('a'), recorded (its absolute path, once) while the cache is used.
[*, kind:int, addr:ptr | n:int] -> [*]
word bc-note
    bc-on @ 0 == if drop 2drop ret end
    let k a n in
        n 0 == if ret end
        a u8@ '<' == if ret end
        ct-tb-n @
        let s in
            k tb-byte
            a u8@ '/' != if bc-cwd @ dup strlen tb-append '/' tb-byte end
            a n tb-append
            ct-tb s + ct-tb-n @ s -
            let t tn in
                t tn "\n" has-text? if
                    # (a name that is no line's: not cached)
                    bc-fx 1 !
                else
                    t tn bc-dep if t u8@ 'f' == if t 1 + tn 1 - else "" end bc-dep-id end
                end
            end
            ct-tb-n s !
        end
    end
end

global bc-ids           # for each of bc-deps a file's identity as it was read (else "")

# The identity of a file just read (none for the empty path) kept for
# bc-save.  One written a moment ago may be written again without a change of
# its times: its content's hash instead, after a "-".
[*, path:ptr | n:int] -> [*]
word bc-dep-id
    bc-ids @ 0 == if list-make bc-ids! end
    let a n in
        n 0 == if bc-ids @ 1 "" ct-str list-push ret end
        pool-free @ a n pool-append 0 pool-byte ct-tb-n @
        let p s in
            p tb-identity if
                now-ns statbuf Stat.ctime@ 1000000000 * statbuf Stat.ctime_ns@ + - 20000000 < if
                    ct-tb-n s ! '-' tb-byte p tb-file-hash not if ct-tb-n s ! end
                end
            end
            bc-ids @ 1 s tb-take list-push
            pool-free p !
        end
    end
end

# What the compile depends on, its kind first, recorded once.
[*, addr:ptr | n:int] -> [* | new:bool]
word bc-dep
    bc-deps @ 0 == if bc-deps list-make ! end
    0
    let t tn i in
        while i bc-deps @ CtList.count@ < do
            bc-deps @ i list-text t tn s= if 0 ret end
            1 i+!
        end
        bc-deps @ 1 t tn ct-str list-push
        1
    end
end

# A variable of the environment compile-time code asked for ('e'), recorded.
[*, addr:ptr | n:int] -> [*]
word bc-note-env
    let a n in
        bc-on @ 0 == if ret end
        # (a name that is no line's: not cached)
        a n "\n" has-text? if bc-fx 1 ! ret end
        ct-tb-n @
        let s in
            'e' tb-byte a n tb-append
            ct-tb s + ct-tb-n @ s - bc-dep if "" bc-dep-id end
            ct-tb-n s !
        end
    end
end

# The variable's value as the cache keeps it: its hash, - when it is not set.
[*, addr:ptr | n:int] -> [*]
word tb-env oa-getenv dup if dup strlen tb-hash else drop '-' tb-byte end end

# bc-note of a C string.
[*, kind:int | path:ptr] -> [*]
word bc-note-c dup strlen bc-note end

# The files of a make rule (cc -MF's): what the rule's target needs.
[* | path:ptr] -> [*]
word bc-note-deps
    bc-read
    let b n in
        b 0 == if ret end
        b 0 0
        let p first k in
            while p b n + < do
                while p b n + < and-if p u8@ 33 < end do 1 p+! end
                0 k!
                while p k + b n + < and-if p k + u8@ 32 > end do 1 k+! end
                k 0 > if
                    first 0 == if
                        1 first!
                    else
                        p k "\\" s= not if 'f' p k bc-note end
                    end
                end
                k p+!
            end
        end
        b hfree
    end
end

global bc-mmap          # the standard library's mmap, run at compile time

# mmap about to run at compile time: one of a file is an input.
[*] -> [*]
word bc-mmap-note
    bc-on @ 0 == if ret end
    ct-sp @ ct-floor @ - Value.size / 2 >= if
        ct-sp @ 2 Value.size * - val@ -1 == swap 0 == and if ret end
    end
    bc-fx 1 !
end

global pi-at                # where in the text the next image may be made (0: not):
global pi-looked            # and whether the parser looked past it
global pi-looked0
global pi-on                # an image is gone on from
global pi-end
global pi-file              # the source's File
global pi-form              # the line of the source's form that is read,
global pi-shared            # and of the one that had the memory shared (0: none)

# The record of the source a program.parsed handler added that is read as
# the file (0: another file).
[* | file:File] -> [* | record:AddedSource]
word pg-added
    dup if dup File.dev@ 0 == if File.ino@ as AddedSource else drop 0 end end
end

# A line of a manifest holds: 1, 2 the assembly's line, 0 not.
[*, addr:ptr | n:int] -> [* | k:int]
word bc-line-ok?
    let a n in
        n 4 > and-if a 4 "key " s= end if
            a 4 + n 4 - bc-key @ str-text s= ret
        end
        n 4 > and-if a 4 "asm " s= end if 2 ret end
        # (a flags pragma's word for the linker, or its output: taken by
        # bc-pragmas once the whole entry holds)
        n 8 > and-if a 7 "pragma " s= end if 1 ret end
        n 7 > and-if a 7 "absent " s= end if
            ct-tb-n @
            let s in
                a 7 + n 7 - tb-append s tb-cstr
            end
            file-there? not ret
        end
        # (env HASH NAME)
        n 4 > and-if a 4 "env " s= end if
            a 4 + n 4 - 0
            let p m k in
                while k m < and-if p k + u8@ 32 != end do 1 k+! end
                k m >= if 0 ret end
                ct-tb-n @
                let s in
                    p k + 1 + m k - 1 - tb-env
                    ct-tb s + ct-tb-n @ s - p k s=
                    ct-tb-n s !
                end
            end
            ret
        end
        n 5 > and-if a 5 "file " s= end if
            # (file IDENTITY HASH PATH)
            a 5 + n 5 -
            let p m in
                0
                let k in
                    while k m < and-if p k + u8@ 32 != end do 1 k+! end
                    k m >= if 0 ret end
                    p k + 1 + m k - 1 -
                    0
                    let h hm j in
                        while j hm < and-if h j + u8@ 32 != end do 1 j+! end
                        j hm >= if 0 ret end
                        ct-tb-n @
                        let s in
                            h j + 1 + hm j - 1 - tb-append s tb-cstr
                            let path in
                                ct-tb-n @
                                let s2 in
                                    path tb-identity not if ct-tb-n s2 ! 0 ret end
                                    ct-tb s2 + ct-tb-n @ s2 - p k s=
                                    ct-tb-n s2 !
                                    if 1 ret end
                                    path tb-file-hash not if ct-tb-n s2 ! 0 ret end
                                    ct-tb s2 + ct-tb-n @ s2 - h j s=
                                    ct-tb-n s2 !
                                end
                            end
                        end
                    end
                end
            end
            ret
        end
        n 5 >= and-if a 5 "told " s= a 5 "tole " s= or end if 1 ret end
        # (for the images of the source's start, see pi-choose)
        n 6 > and-if a 6 "start " s= end if 1 ret end
        n 0 == if 1 ret end
        0
    end
end

# What the compile read so far, a line each (see bc-line-ok?), but for the first
# from; 0: a file of it is not as it was read.
[* | from:int] -> [* | bool]
word tb-dep-lines
    bc-deps @ 0 == if drop 1 ret end
    let i in
        while i bc-deps @ CtList.count@ < do
            bc-deps @ i list-text
            let a n in
                a u8@ 'a' == if
                    "absent " tb-append a 1 + n 1 - tb-append '\n' tb-byte
                elif a u8@ 'e' == if
                    "env " tb-append a 1 + n 1 - tb-env ' ' tb-byte a 1 + n 1 - tb-append '\n' tb-byte
                else
                    pool-free @ a 1 + n 1 - pool-append 0 pool-byte
                    let path in
                        "file " tb-append
                        path bc-ids @ i list-text tb-same-file not if 0 ret end
                        ' ' tb-byte a 1 + n 1 - tb-append '\n' tb-byte
                    end
                end
            end
            1 i+!
        end
    end
    1
end

# IDENTITY HASH of a file the compile read (flag: it is still as it was then,
# id: see bc-dep-id).  A file whose content's hash is the id: - for the
# identity, so that its content is always compared.
[*, path:ptr, id:ptr | n:int] -> [* | bool]
word tb-same-file
    let p a n in
        n 0 == if 0 ret end
        ct-tb-n @
        let s in
            a u8@ '-' == if
                '-' tb-byte ' ' tb-byte
                p tb-file-hash not if 0 ret end
                ct-tb s + 2 + ct-tb-n @ s - 2 - a 1 + n 1 - s= ret
            end
            p tb-identity not if 0 ret end
            ct-tb s + ct-tb-n @ s - a n s= not if 0 ret end
            ' ' tb-byte
            p tb-file-hash
        end
    end
end

# How many MB the cache may hold: $L2_CACHE_MAX_MB, else 512 (0: any).
[*] -> [* | n:int]
word bc-max-mb
    512
    "L2_CACHE_MAX_MB" oa-getenv
    dup and-if dup u8@ 0 != end if
        nip 0 swap
        while dup u8@ is? ['0'..'9'] do
            dup u8@ '0' - rot 10 * + swap 1 +
        end
        drop
    else
        drop
    end
end

global live-reads       # 1: the compiler reads a program's files (not the library, nor a tool on it)
global live-open        # the library's: finds a file among those embedded
                        # ([*, path:any | n:int] -> [* | fd:any], fd < 0: not there), 0 none
global live-source      # the library's: a line of a file among them
                        # ([*, path:any, n:int | line:any] -> [*, addr:ptr, n:int | found:any]), 0 none

var t-start                     # when l2s started (ns)
