# --live: a program whose words can be replaced while it runs.
#
# Each word of the program's own files is reached through a cell: its label
# w_NAME is a jump through lv_NAME, which holds the address of its code,
# v_NAME (the label its code was written with, renamed).  A word's new code is
# in force once its address is in the cell, for every caller and every address
# taken; code running then goes on to its end.
#
# l2_live_info tells the library (selfhost/libl2s_live.sl), which compiles
# the definitions sent, how the program was compiled: the directory, the
# input, the defines, the import directories, the plugins and the text of
# every file read, so that it reads what the program was built from, not what
# the files hold now.  stdlib/live.sl, imported into the program, listens for
# them; it starts before main.

global opt-live         # --live
global live-defs        # the defines the program was read with (a list), and
global live-incs        # how many import directories
global live-source      # the library's: a line of a file among them
                        # ([*, path:any, n:int | line:any] -> [*, addr:ptr, n:int | found:any]), 0 none
global live-reads       # 1: the compiler reads a program's files (not the library, nor a tool on it)
global live-open        # the library's: finds a file among those embedded
                        # ([*, path:any | n:int] -> [* | fd:any], fd < 0: not there), 0 none

# What --live means for the other options.
[*] -> [*]
word live-options
    opt-live @ 0 == if ret end
    opt-wt 1 ! no-dce 1 ! opt-noai 1 !
    # (in reach of the code compiled in it: see libl2s_live.sl)
    opt-pie 1 !
    # (a flags pragma's -O is not taken)
    opt-oset 1 !
end

# --live in a flags line: its part is read before the program's files, so the compiler starts
# again with it on its command line.  (A program that is live takes such a line for read.)
[*] -> [*]
word live-asked
    opt-live @ live-reads @ 0 == or if ret end
    in-path @ 0 == if "[live-invalid] flags: --live is an option of the command line for a program read from stdin" fail end
    argc 3 + 8 * ct-alloc
    let av in
        av argv @ !
        av 8 + "--live\0" drop !
        argc 1 - for i in av i 2 + 8 * + argv i 1 + 8 * + @ ! end
        av argc 1 + 8 * + 0 !
        l2s-exe av envp syscall.execve drop
    end
    "[live-invalid] flags: the compiler cannot be started again with --live" fail
end

# stdlib/live.sl read before the input.
[*] -> [*]
word live-begin
    opt-live @ 0 == if ret end
    live-defs list-make !
    ndefs @ for i in live-defs @ 1 i defs entry dup Text.at@ swap Text.len@ ct-str list-push end
    live-incs nincs @ !
    ct-tb-n @
    let s in
        "import \"live.sl\"\n" tb-append
        s tb-take at-end 0 ! str-text "<live>" compile-text
    end
    last-def 0 ! last-entry 0 !
end

# A definition with code, in force, of a file of the program's own.
[* | entry:Entry] -> [* | bool]
word live-own?
    let e:Entry in
        e.label@ 0 < if 0 ret end
        e.seen@ 0 == if 0 ret end
        obuf @ e.label@ + 2 "w_" s= not if 0 ret end
        e lw-rec Def.file@ dup if own-file? 0 != end
    end
end

# The label w_NAME (NAME given, mangled) and its cell.
[*, addr:ptr | n:int] -> [*]
word live-stub
    let a n in
        "w_" put a n put ":" say
        "    jmp [rel lv_" put a n put "]" say
        "section .data" say
        "align 8" say
        "lv_" put a n put ": dq v_" put a n put nl
        "section .text" say
    end
end

# Its code's label made v_NAME: NAME, mangled.
[* | entry:Entry] -> [*, addr:ptr | n:int]
word live-rename
    dup Entry.label@ obuf @ + 'v' u8!
    label-text let a n in a 2 + n 2 - end
end

# The program's own words' cells (in .text, after the words).
[*] -> [*]
word live-stubs
    nwords @ for i in
        dict i Entry.[]
        let e in
            e live-own? if
                # (copied: the output may move as it grows)
                ct-tb-n @
                let s in
                    e live-rename tb-append
                    s tb-take str-text live-stub
                end
            end
        end
    end
end

# The path, absolute, without its . and .. parts.
[*, addr:ptr | n:int] -> [* | str:StrRec]
word live-path
    let a n in
        ct-tb-n @
        let s in
            n 0 > if a u8@ '/' != else 1 end if
                s ct-tb + 4096 syscall.getcwd
                dup 0 > if 1 - ct-tb-n s rot + ! '/' tb-byte else drop end
            end
            a n tb-append
            s tb-take norm-path
        end
    end
end

# A string of the tables: its address and its length, its bytes in .rodata.
[*, addr:ptr | n:int] -> [*]
word live-str
    labels @ labels labels @ 1 + !
    let a n k in
        "    dq __l2_live_s" put k put-dec ", " put n put-dec nl
        "section .rodata" say
        "__l2_live_s" put k put-dec ": " put a n put-db-bytes0
        "section .data" say
    end
end

# The i-th file read is one of the disk's, the first of its path.
[* | i:int] -> [* | bool]
word live-file?
    let i in
        i files entry
        let f:File in
            f.path_len@ 0 == if 0 ret end
            f.path@ u8@ '<' == if 0 ret end
            f pg-added if 0 ret end
            f.path@ f.path_len@ live-path str-text
            let a n in
                i for j in
                    j files entry
                    let g:File in
                        g.path_len@ if g.path@ g.path_len@ live-path str-text a n s= if 0 ret end end
                    end
                end
            end
        end
        1
    end
end

# l2_live_info (in .data): its version, then the tables, each a count and its
# strings; a file's is its path and its text.
[*] -> [*]
word put-live-info
    "global l2_live_info:data" say
    "align 8" say
    "l2_live_info:" say
    "    dq 1" say
    "    dq 1" say
    "" live-path str-text live-str
    "    dq 1" say
    in-path @ dup strlen live-path str-text live-str
    "    dq " put live-defs @ CtList.count@ put-dec nl
    live-defs @ CtList.count@ for i in live-defs @ i list-at Value.payload@ str-text live-str end
    "    dq " put live-incs @ put-dec nl
    live-incs @ for i in
        ct-tb-n @
        let s in
            i incs entry dup Text.at@ swap Text.len@ live-path str-text tb-append "/" tb-append
            s tb-take str-text live-str
        end
    end
    "    dq " put plg-list @ if plg-list @ CtList.count@ else 0 end put-dec nl
    plg-list @ if plg-list @ CtList.count@ for i in plg-list @ i list-at Value.payload@ str-text live-str end end
    0 nfiles @ for i in i live-file? if 1 + end end
    "    dq " put put-dec nl
    nfiles @ for i in
        i live-file? if
            i files entry dup File.path@ swap File.path_len@ live-path str-text
            labels @ labels labels @ 1 + !
            let a n k in
                a n "\"" has-text? a n "\n" has-text? or if
                    "--live: a source file's path has a quote in it" fail
                end
                a n live-str
                "    dq __l2_live_s" put k put-dec ", __l2_live_e" put k put-dec " - __l2_live_s" put k put-dec nl
                "section .rodata" say
                "__l2_live_s" put k put-dec ": incbin \"" put a n put "\"" say
                "__l2_live_e" put k put-dec ": db 0" say
                "section .data" say
            end
        end
    end
end
