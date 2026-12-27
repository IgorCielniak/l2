# l2heap - the heap profile of a program built with --heap-profile: what each
# source line allocated, and what of it is still in use
#
#   args l2heap_run                    # -> status: `l2prof --heap`'s command line (a string list)
#
#   "app" "l2heap.out" heap_open       # heap (0: heap_error says why)
#   dup Heap.lines@ da_len for i in dup Heap.lines@ i da_get ... end    # HeapLine's
#   heap_free
#
# The program writes l2heap.out as it runs (stdlib/plugins/heap.sl has its
# form): a record for each path of calls that led to a block.  A record
# counts for the line of the program's own files nearest to the block: the
# line that called into the stdlib.  A program of the stdlib's own files
# only has the line that called the allocator.

import stdlib.sl
import str.sl
import strbuf.sl
import fs.sl
import hashmap.sl
import dyn_arr.sl
import time.sl
import float.sl
import elf.sl
import chart.sl

# "L2HEAP\0\1"
const __HEAP_MAGIC 0x010050414548324c

# A place in the program's code.
struct HeapPlace
    field name ptr              # the word (a string of its own)
    field name_len int
    field file int              # its file (elf_line_file's number; 0: not known)
    field line int
    field std int               # it is in the stdlib
end

# A path of calls and what it allocated.
struct HeapPath
    field at int                # its record in the file
    field kind int              # 1 a heap block, 2 a mapping, 3 a piece of an arena, 4 of a pool, 5 of slab
    field times int             # the blocks (pieces) allocated, and their bytes
    field bytes int
    field blocks int            # those still in use
    field live int
    field peak int              # the bytes in use when the program used the most
    field grown_blocks int      # how many more are in use than at the last look
    field grown int
    field own int               # the frame of the line it counts for (-1: none)
end

# A source line: the sum of its paths.
struct HeapLine
    field place HeapPlace*      # 0: no line known
    field times int
    field bytes int
    field blocks int
    field live int
    field peak int
    field grown_blocks int
    field grown int
    field pieces int            # what arenas, pools and slab handed out there
    field piece_bytes int
end

struct Heap
    field data ptr              # the profile read, and its length
    field len int
    field elf ptr
    field rows ptr              # its line table (0: none)
    field addrs ptr             # its code's symbols by address (a da), and their numbers
    field syms ptr
    field slide int             # where it ran, less where the file says
    field places ptr            # address -> HeapPlace
    field std ptr               # the stdlib's directory (a string; 0: not known)
    field std_len int
    field paths ptr             # a da of HeapPath
    field lines ptr             # a da of HeapLine
end

global __heap_why               # what heap_error says
global __heap_why_n

#heap_error [*] -> [*, addr | len]
# Why heap_open gave 0.
word heap_error __heap_why @ __heap_why_n @ end

#__heap_fail [*, addr:ptr | len:int] -> [* | heap:Heap]
word __heap_fail __heap_why_n! __heap_why! 0 as Heap end

#__heap_cell [*, heap:Heap | at] -> [* | x]
word __heap_cell swap Heap.data@ + @ end

# The program's counters.
#heap_in_use [* | heap] -> [*, bytes | blocks]
word heap_in_use dup 40 __heap_cell swap 48 __heap_cell end
#heap_peak [* | heap] -> [* | bytes]
word heap_peak 56 __heap_cell end
#heap_total [* | heap] -> [*, bytes | blocks]
word heap_total dup 72 __heap_cell swap 80 __heap_cell end
#heap_pid [* | heap] -> [* | pid]
word heap_pid 24 __heap_cell end
#heap_started [* | heap] -> [* | ns]
# When the program started (the clock's time).
word heap_started 32 __heap_cell end
#heap_full? [* | heap] -> [* | flag]
# Some paths had no room for a record of their own.
word heap_full? 88 __heap_cell end

# ---------------------------------------------------------------------------
#  The program's words and lines
# ---------------------------------------------------------------------------

#__heap_symbols [* | heap:Heap] -> [*]
# The words' code symbols, by address.
word __heap_symbols
    let h:Heap in
        h.elf@ elf_sym_count
        let n in
            n 16 + da_new
            n for i in
                h.elf@ i elf_sym_code? if
                    h.elf@ i elf_sym_name
                    let a m in
                        a m elf_word_symbol? if
                            # (the address and the symbol in a cell, to sort them)
                            h.elf@ i elf_sym_value 24 shl i bor da_push
                        end
                    end
                end
            end
            da_sort h.syms!
        end
    end
end

#__heap_symbol [*, heap:Heap | address] -> [* | i]
# The symbol whose code the address is in, or -1.
word __heap_symbol
    let h:Heap x in
        0 h.syms@ da_len
        let lo hi in
            while lo hi < do
                lo hi + 2 /
                let mid in h.syms@ mid da_get 24 shr x <= if mid 1 + lo! else mid hi! end end
            end
            lo if h.syms@ lo 1 - da_get 0xffffff band else -1 end
        end
    end
end

#__heap_std? [*, heap:Heap, addr | len] -> [* | flag]
# The path is one of the stdlib's files.
word __heap_std?
    let h:Heap a n in
        h.std@ not if 0 ret end
        a n h.std@ h.std_len@ starts_with?
    end
end

#__heap_place [*, heap:Heap | address] -> [* | place:HeapPlace]
# The place of the call that returns to the address.
word __heap_place
    let h:Heap x in
        h.places@ x hm_get if nip ret end
        2drop
        x 1 - h.slide@ -
        HeapPlace.size halloc
        let at p:HeapPlace in
            h at __heap_symbol
            dup 0 < if drop "?" str_copy else h.elf@ swap elf_sym_name elf_word_name end p.name_len! p.name!
            0 p.file! 0 p.line! 0 p.std!
            h.rows@ if
                h.rows@ at elf_line_of p.line! p.file!
                p.file@ if h h.rows@ p.file@ elf_line_file __heap_std? p.std! end
            end
            h.places@ x p hm_set h.places!
            p
        end
    end
end

#heap_place_file [*, heap:Heap | place:HeapPlace] -> [*, addr | len]
# The place's file (its whole path), "" when it is not known.
word heap_place_file
    let h:Heap p:HeapPlace in
        p if p.file@ else 0 end if h.rows@ p.file@ elf_line_file else "" end
    end
end

# ---------------------------------------------------------------------------
#  The paths
# ---------------------------------------------------------------------------

#heap_depth [*, heap | path:HeapPath] -> [* | n]
# How many calls the path has.
word heap_depth HeapPath.at@ 8 + __heap_cell 0xffffffff band end

#heap_frame [*, heap, path:HeapPath | k] -> [* | place:HeapPlace]
# The path's k-th call, from the allocator (0) to the program's start.
word heap_frame
    let h p:HeapPath k in h h p.at@ 64 + k 8 * + __heap_cell __heap_place end
end

#heap_path_ends [*, heap | path:HeapPath] -> [* | why]
# Where the path ends: at the program's start (0), where the caller is not
# known (1), or it is deeper than what is recorded (2).
word heap_path_ends HeapPath.at@ 8 + __heap_cell 40 shr end

#__heap_inner? [* | place:HeapPlace] -> [* | flag]
# A word an allocator is made of (_NAME, FILE:__NAME): paths are shown
# from the word that was called.
word __heap_inner?
    let p:HeapPlace in
        p.std@ not if 0 ret end
        p.name@ p.name_len@ ':' index_of_byte 1 +
        let k in k p.name_len@ < if p.name@ k + u8@ '_' == else 0 end end
    end
end

#heap_first [*, heap | path] -> [* | k]
# The first call of the path that is shown: the allocator's word.
word heap_first
    let h p in
        h p heap_depth
        let n in
            0
            while dup 1 + n < if h p 2 pick heap_frame __heap_inner? else 0 end do 1 + end
        end
    end
end

#__heap_allocator? [*, heap | place] -> [* | flag]
# The place is in one of the allocators' files.
word __heap_allocator?
    let h p:HeapPlace in
        p.std@ not if 0 ret end
        h p heap_place_file path_base
        let a n in
            a n "mem.sl" streq a n "hma.sl" streq or a n "blk.sl" streq or a n "sma.sl" streq or
            a n "arena.sl" streq or a n "pool.sl" streq or a n "slab.sl" streq or
        end
    end
end

#__heap_own [*, heap | path] -> [* | k]
# The call whose line the path counts for: the first of the program's own
# files, else the first that is not in an allocator (-1: none has a line).
word __heap_own
    let h p in
        h p heap_depth
        let n in
            n for i in h p i heap_frame let q:HeapPlace in q.line@ q.std@ not and if i ret end end end
            n for i in h p i heap_frame let q:HeapPlace in q.line@ if h q __heap_allocator? not else 0 end if i ret end end end
            -1
        end
    end
end

#__heap_read_paths [* | heap:Heap] -> [*]
# The file's records.
word __heap_read_paths
    let h:Heap in
        64 da_new h.paths!
        256 h 16 __heap_cell h.len@ min h 64 __heap_cell
        let at end_ epoch in
            # (a record that ends after them, of a file that was cut or
            # changed: no more is read)
            while at 64 + end_ <= if at 64 + h at 8 + __heap_cell 0xffffffff band 8 * + end_ <= else 0 end do
                h at 16 + __heap_cell if
                    HeapPath.size halloc
                    let p:HeapPath in
                        at p.at!
                        h at 8 + __heap_cell 32 shr 255 band p.kind!
                        h at 16 + __heap_cell p.times! h at 24 + __heap_cell p.bytes!
                        p.times@ h at 32 + __heap_cell - p.blocks! p.bytes@ h at 40 + __heap_cell - p.live!
                        h at 56 + __heap_cell epoch == if h at 48 + __heap_cell else p.live@ end p.peak!
                        p.kind@ 2 > if 0 p.blocks! 0 p.live! 0 p.peak! end
                        0 p.grown! 0 p.grown_blocks! -1 p.own!
                        h.paths@ p da_push h.paths!
                    end
                end
                at 64 + h at 8 + __heap_cell 0xffffffff band 8 * + at!
            end
        end
    end
end

#__heap_find_std [* | heap:Heap] -> [*]
# The stdlib's directory: that of the word every path starts in (mem.sl's).
word __heap_find_std
    let h:Heap in
        h.paths@ da_len for i in
            h h.paths@ i da_get
            2dup heap_depth if
                0 heap_frame h swap heap_place_file
                let a n in
                    n if a n path_dir str_copy h.std_len! h.std! ret end
                end
            else 2drop end
        end
    end
end

#__heap_sum [* | heap:Heap] -> [*]
# The lines' sums.
word __heap_sum
    64 hm_new
    let h:Heap by in
        h.lines@ if h.lines@ da_len for i in h.lines@ i da_get hfree end h.lines@ da_free end
        64 da_new h.lines!
        h.paths@ da_len for i in
            h.paths@ i da_get
            let p:HeapPath in
                p.own@ 0 < if 0 else h p p.own@ heap_frame end
                let q:HeapPlace in
                    q if q.file@ 32 shl q.line@ bor else 0 end
                    let key in
                        by key hm_get if nip else
                            2drop
                            HeapLine.size halloc dup HeapLine.size memzero
                            dup q HeapLine.place!
                            by key 2 pick hm_set by!
                            h.lines@ over da_push h.lines!
                        end
                    end
                end
                let l:HeapLine in
                    p.kind@ 2 > if
                        l.pieces@ p.times@ + l.pieces! l.piece_bytes@ p.bytes@ + l.piece_bytes!
                    else
                        l.times@ p.times@ + l.times! l.bytes@ p.bytes@ + l.bytes!
                        l.blocks@ p.blocks@ + l.blocks! l.live@ p.live@ + l.live! l.peak@ p.peak@ + l.peak!
                        l.grown@ p.grown@ + l.grown! l.grown_blocks@ p.grown_blocks@ + l.grown_blocks!
                    end
                end
            end
        end
        by hm_free
    end
end

#heap_free [* | heap:Heap] -> [*]
word heap_free
    let h:Heap in
        h.places@ if
            h.places@ hm_cap for i in
                h.places@ hm_flags i + u8@ 1 == if h.places@ hm_vals i 8 * + @ let p:HeapPlace in p.name@ p.name_len@ str_free p hfree end end
            end
            h.places@ hm_free
        end
        h.paths@ if h.paths@ da_len for i in h.paths@ i da_get hfree end h.paths@ da_free end
        h.lines@ if h.lines@ da_len for i in h.lines@ i da_get hfree end h.lines@ da_free end
        h.std@ if h.std@ h.std_len@ str_free end
        h.syms@ if h.syms@ da_free end
        h.rows@ if h.rows@ elf_lines_free end
        h.elf@ if h.elf@ elf_free end
        h.data@ if h.data@ h.len@ str_free end
        h hfree
    end
end

#heap_open [*, program, program_len, file | file_len] -> [* | heap:Heap]
# The profile of the program read, or 0 (heap_error).
word heap_open
    Heap.size halloc dup Heap.size memzero
    let pa pn fa fn h:Heap in
        fa fn file_read not if
            2drop h hfree "no heap profile " fa fn str_cat " (run a program built with --heap-profile first)" str_cat __heap_fail ret
        end
        h.len! h.data!
        h.len@ 256 < if 1 else h 0 __heap_cell __HEAP_MAGIC != end if
            h heap_free fa fn " is no heap profile (l2heap.out of a program built with --heap-profile)" str_cat __heap_fail ret
        end
        pa pn elf_open h.elf!
        h.elf@ not if h heap_free "cannot read the program " pa pn str_cat __heap_fail ret end
        h.elf@ "__l2_hp_entry" elf_sym_find not if
            drop h heap_free pa pn " is not built with --heap-profile" str_cat __heap_fail ret
        end
        h 8 __heap_cell swap - h.slide!
        # (another build's profile: its addresses are not this one's; only a
        # position independent program runs elsewhere than its file says)
        h.slide@ h.elf@ Elf.data@ 16 + u8@ 3 == if 4095 band end
        h.elf@ "__l2_text_end" elf_sym_find if h.slide@ + h 104 __heap_cell != else drop 1 end or if
            h heap_free fa fn " is of another build of " str_cat pa pn str_cat " (run it again)" str_cat __heap_fail ret
        end
        h.elf@ elf_lines h.rows!
        h __heap_symbols
        256 hm_new h.places!
        h __heap_read_paths
        h __heap_find_std
        # (the places read before the directory was known)
        h.places@ hm_cap for i in
            h.places@ hm_flags i + u8@ 1 == if
                h.places@ hm_vals i 8 * + @ let q:HeapPlace in h h q heap_place_file __heap_std? q.std! end
            end
        end
        h.paths@ da_len for i in h.paths@ i da_get let p:HeapPath in h p __heap_own p.own! end end
        h __heap_sum
        h
    end
end

# ---------------------------------------------------------------------------
#  A program that runs
# ---------------------------------------------------------------------------

#heap_file_of [* | pid] -> [*, path, len | ok]
# The l2heap.out the running process writes: 1, or its error and 0.
word heap_file_of
    let pid in
        "/proc/" pid int>str str_cat "/maps" str_cat file_read not if
            2drop "no process " pid int>str str_cat " that can be read" str_cat 0 ret
        end
        lines
        let ls in
            ls strlist_len for i in
                ls i strlist_get
                let a n in
                    a n '/' index_of_byte
                    let k in
                        k 0 >= if
                            a k + n k - path_base "l2heap.out" starts_with? if
                                a n " (deleted)" ends_with? if
                                    "the l2heap.out of process " pid int>str str_cat " was replaced: another program built with --heap-profile was started in its directory" str_cat 0 ret
                                end
                                a k + n k - str_copy 1 ret
                            end
                        end
                    end
                end
            end
        end
        "process " pid int>str str_cat " is not built with --heap-profile: build it with it, and start it again" str_cat 0
    end
end

#heap_since [*, heap:Heap, file | file_len] -> [* | ok]
# How much more each path and line has in use than in an earlier copy of the
# same run's profile (0: the file is none).  A record stays where it is.
word heap_since
    file_read
    let h:Heap a n ok in
        ok if n 256 >= else 0 end if
            a @ __HEAP_MAGIC == a 24 + @ h heap_pid == and a 32 + @ h heap_started == and
        else 0 end
        if
            a 16 + @ n min
            let end_ in
                h.paths@ da_len for i in
                    h.paths@ i da_get
                    let p:HeapPath in
                        p.kind@ 3 < if
                            p.at@ 64 + end_ <= if
                                p.at@ a +
                                let r in
                                    p.live@ r 24 + @ r 40 + @ - - p.grown!
                                    p.blocks@ r 16 + @ r 32 + @ - - p.grown_blocks!
                                end
                            else
                                p.live@ p.grown! p.blocks@ p.grown_blocks!
                            end
                        end
                    end
                end
            end
            h __heap_sum
            1
        else 0 end
        ok if a n str_free end
    end
end

# ---------------------------------------------------------------------------
#  The report
# ---------------------------------------------------------------------------

global __heap_sb                # the report's text
global __heap_by                # what the tables are sorted by: 0 allocated, 1 times, 2 peak, 3 in use, 4 grown

#__heap_say [*, addr | len] -> [*]
word __heap_say __heap_sb @ -rot strbuf_append __heap_sb! end

#__heap_right [*, addr, len | width] -> [*]
word __heap_right
    let a n w in while w n > do " " __heap_say w 1 - w! end a n __heap_say end
end

#__heap_right_free [*, own addr, len | width] -> [*]
# __heap_right for a string of its own, freed then.
word __heap_right_free let a n w in a n w __heap_right a n str_free end end

#heap_size [* | bytes] -> [*, addr | len]
# The bytes as they are said: 512 B, 12.0 KB, 3.4 MB, 1.2 GB.
word heap_size
    dup 0 < if neg heap_size "-" 2swap str_cat ret end
    dup 1024 < if int>str " B" str_cat ret end
    1024 "KB"
    let n unit un ul in
        n 1048576 >= if 1048576 unit! "MB" ul! un! end
        n 1073741824 >= if 1073741824 unit! "GB" ul! un! end
        n unit / int>str "." str_cat n unit % 10 * unit / int>str str_cat " " str_cat un ul str_cat
    end
end

#__heap_blocks [* | n] -> [*, addr | len]
word __heap_blocks dup int>str rot 1 == if " block" else " blocks" end str_cat end

#__heap_short [*, addr | len] -> [*, addr | len]
# A path from the working directory when it is under it.
word __heap_short
    getcwd "/" str_cat
    let a n c cn in
        a n c cn starts_with? if a cn + n cn - else a n end
    end
end

#__heap_where [*, heap | place:HeapPlace] -> [*, addr | len]
# FILE:LINE of the place, a file of the stdlib by its name alone.
word __heap_where
    let h p:HeapPlace in
        p if p.line@ else 0 end not if "(no line known)" ret end
        h p heap_place_file p.std@ if path_base else __heap_short end
        ":" str_cat p.line@ int>str str_cat
    end
end

#__heap_line_key [* | line:HeapLine] -> [* | n]
word __heap_line_key
    let l:HeapLine in
        __heap_by @ match [0] => l.bytes@ [1] => l.times@ [2] => l.peak@ [3] => l.live@ [_] => l.grown@ end
    end
end
#__heap_path_key [* | path:HeapPath] -> [* | n]
word __heap_path_key
    let l:HeapPath in
        __heap_by @ match [0] => l.bytes@ [1] => l.times@ [2] => l.peak@ [3] => l.live@ [_] => l.grown@ end
    end
end
#__heap_line_order [*, a | b] -> [* | order]
word __heap_line_order __heap_line_key swap __heap_line_key - end
#__heap_path_order [*, a | b] -> [* | order]
word __heap_path_order __heap_path_key swap __heap_path_key - end
#__heap_piece_order [*, a | b] -> [* | order]
word __heap_piece_order HeapLine.piece_bytes@ swap HeapLine.piece_bytes@ - end

#__heap_place_say [*, heap | place] -> [*]
word __heap_place_say
    let h p:HeapPlace in
        h p __heap_where __heap_say
        p if "  " __heap_say p.name@ p.name_len@ __heap_say end
        "\n" __heap_say
    end
end

#__heap_lines_say [*, heap:Heap | top] -> [*]
# The lines, the most first: those with something of what they are sorted
# by, on a terminal with a bar of it.
word __heap_lines_say
    1 isatty if chart_new else 0 end 0
    let h:Heap top chart most in
        h.lines@ q( __heap_line_order ) da_sort_by h.lines!
        __heap_by @ 4 == if
            "     grown   blocks    in use   blocks  " __heap_say
        else
            " allocated    times      peak    in use   blocks  " __heap_say
        end
        chart if "            " __heap_say end
        "line\n" __heap_say
        0
        let shown in
            h.lines@ da_len for i in
                h.lines@ i da_get
                let l:HeapLine in
                    l __heap_line_key 0 > if
                        shown top < if
                            __heap_by @ 4 == if
                                l.grown@ heap_size let a n in "+" a n str_cat 10 __heap_right_free a n str_free end
                                l.grown_blocks@ dup int>str rot 0 >= if "+" else "" end 2swap str_cat 9 __heap_right_free
                            else
                                l.bytes@ heap_size 10 __heap_right_free l.times@ int>str 9 __heap_right
                                l.peak@ heap_size 10 __heap_right_free
                            end
                            l.live@ heap_size 10 __heap_right_free l.blocks@ int>str 9 __heap_right
                            "  " __heap_say
                            chart if
                                most l __heap_line_key max most!
                                __heap_sb @ chart l __heap_line_key most 10 chart_gauge "  " strbuf_append drop
                            end
                            h l.place@ __heap_place_say
                        end
                        shown 1 + shown!
                    end
                end
            end
            chart if chart chart_free end
            shown 0 == if "    (none)\n" __heap_say end
            shown top > if "    ... and " __heap_say shown top - int>str __heap_say " more (--top N shows more)\n" __heap_say end
        end
    end
end

#__heap_paths_say [*, heap:Heap, top, at | at_len] -> [*]
# The paths, the most first, each with its calls from the allocator's word
# out; with AT ("FILE:LINE") only those that count for the line.
word __heap_paths_say
    let h:Heap top wa wn in
        h.paths@ q( __heap_path_order ) da_sort_by h.paths!
        0
        let shown in
            h.paths@ da_len for i in
                h.paths@ i da_get
                let p:HeapPath in
                    p __heap_path_key 0 > p.kind@ 3 < and if
                        wn if p.own@ 0 < if 0 else h h p p.own@ heap_frame __heap_where wa wn ends_with? end else 1 end
                    else 0 end
                    if
                        shown top < if
                            "\n" __heap_say
                            __heap_by @ 4 == if
                                "+" __heap_say p.grown@ heap_size __heap_say " since the last look, " __heap_say
                            end
                            p.live@ heap_size __heap_say " in " __heap_say p.blocks@ __heap_blocks __heap_say " in use, of " __heap_say
                            p.bytes@ heap_size __heap_say " in " __heap_say p.times@ __heap_blocks __heap_say
                            " allocated; at the peak " __heap_say p.peak@ heap_size __heap_say "\n" __heap_say
                            h p heap_first
                            let k in
                                while k h p heap_depth < do
                                    # (the last one returns to the program's start: no word's)
                                    k 1 + h p heap_depth == h p heap_path_ends 0 == and not if
                                        k p.own@ == if "  > " else "    " end __heap_say
                                        h h p k heap_frame __heap_place_say
                                    end
                                    k 1 + k!
                                end
                            end
                            h p heap_path_ends match
                                [1] => "    (called from code whose caller is not known)\n" __heap_say
                                [2] => "    ... (more than 64 calls deep)\n" __heap_say
                                [_] =>
                            end
                        end
                        shown 1 + shown!
                    end
                end
            end
            shown 0 == if "    (none)\n" __heap_say end
            shown top > if "\n... and " __heap_say shown top - int>str __heap_say " more paths (--top N shows more)\n" __heap_say end
        end
    end
end

#__heap_pieces_say [*, heap:Heap | top] -> [*]
# What arenas, pools and slab handed out, by line (none: nothing said).
word __heap_pieces_say
    let h:Heap top in
        h.lines@ q( __heap_piece_order ) da_sort_by h.lines!
        0
        let shown in
            h.lines@ da_len for i in
                h.lines@ i da_get
                let l:HeapLine in
                    l.pieces@ if
                        shown 0 == if
                            "\nHanded out by arenas, pools and slab (their chunks are in the table above):\n" __heap_say
                            "     bytes    times  line\n" __heap_say
                        end
                        shown top < if
                            l.piece_bytes@ heap_size 10 __heap_right l.pieces@ int>str 9 __heap_right
                            "  " __heap_say h l.place@ __heap_place_say
                        end
                        shown 1 + shown!
                    end
                end
            end
        end
    end
end

#__heap_usage [*] -> [*, addr | len]
word __heap_usage
    "l2prof --heap: what a program built with --heap-profile allocates

    l2prof --heap PROGRAM [FILE]      what each source line allocated, and what is still
                                      in use (FILE: l2heap.out by default)
    l2prof --heap --attach PID        the same of a program that runs, and what has grown
                                      since the last look
    options:
      --top N                         the N first lines (default 20)
      --by WHAT                       sorted by the bytes allocated (default), or by
                                      times, peak or use (in use at the end)
      --leaks                         only what was not freed, the most first
      --paths                         each path of calls that led to the blocks, too
      --at FILE:LINE                  only the paths of that line
      --every SECONDS                 with --attach: look again and again

A block counts for the line of your own files that asked for it: str_cat in
your word is that word's line, not the stdlib's halloc; --paths shows the way
there (> marks the line).  allocated and times are all blocks the line ever
got, peak is what it had when the program used the most, in use is what was not
freed.  A block made larger counts for the line that made it so.
Memory from halloc and its like, and from alloc, is counted; what an arena, a
pool or slab hands out is counted on its own, as its chunks are the memory.
C's malloc and a mapping made with mmap itself are not."
end

#__heap_look [*, heap, leaks, paths, top, at | at_len] -> [*]
# The report of a program's profile.
word __heap_look
    let h leaks paths top wa wn in
        h heap_total h heap_in_use h heap_pid heap_file_of if str_free 1 else 2drop 0 end
        let tb tn ub un runs in
            tb heap_size __heap_say " in " __heap_say tn __heap_blocks __heap_say " allocated, " __heap_say
            h heap_peak heap_size __heap_say " in use at most, " __heap_say
            ub heap_size __heap_say " in " __heap_say un __heap_blocks __heap_say
            runs if " in use now (it runs)\n" else " never freed\n" end __heap_say
        end
        h heap_full? if "(some paths had no room for a record: they are without a line)\n" __heap_say end
        wn 0 == if "\n" __heap_say h top __heap_lines_say end
        paths wn or if h top wa wn __heap_paths_say end
        leaks wn or not if h top __heap_pieces_say end
    end
end

#__heap_flush [*] -> [*]
word __heap_flush
    1 __heap_sb @ strbuf_data __heap_sb @ strbuf_len write_all ignore
    __heap_sb @ strbuf_reset drop
end

#__heap_grown_look [*, pid, paths, top | first] -> [* | status]
# One look at a running program: what has grown since the last one, whose
# copy of the profile is beside it (l2heap.out.last); with none, what is
# in use.
word __heap_grown_look
    let pid paths top first in
        pid heap_file_of not if "l2prof: " 2swap str_cat eputs 1 ret end
        2dup ".last" str_cat "/proc/" pid int>str str_cat "/exe" str_cat
        let fa fn la ln pa pn in
            pa pn fa fn heap_open
            let h:Heap in
                h not if "l2prof: " heap_error str_cat eputs 1 ret end
                h la ln heap_since
                let since in
                    since if 4 else 3 end __heap_by!
                    h heap_in_use
                    let ub un in
                        ub heap_size __heap_say " in " __heap_say un __heap_blocks __heap_say " in use; " __heap_say
                    end
                    since if
                        realtime_ns 1000000000 / la ln file_mtime - 0 max
                        "grown in the " __heap_say int>str __heap_say " s since the last look:\n" __heap_say
                    else "the first look: what is in use (look again to see what grows)\n" __heap_say end
                    h top __heap_lines_say
                    paths if h top "" __heap_paths_say end
                end
                la ln h.data@ h.len@ file_write 0 < if
                    "l2prof: cannot write " la ln str_cat ": the next look will not know this one" str_cat eputs
                end
                h heap_free
            end
        end
        __heap_flush
        0
    end
end

#l2heap_run [* | args] -> [* | status]
# `l2prof --heap`'s command line: the report on stdout, and its exit status.
word l2heap_run
    8192 strbuf_new __heap_sb!
    0 __heap_by!
    0 20 0 0 0 0 0 "" "" "l2heap.out" 0
    let args i top leaks paths pid every npos wa wn pa pn fa fn bad in
        while i args strlist_len < do
            args i strlist_get
            let t tn in
                t tn "--top" streq t tn "--by" streq or t tn "--at" streq or t tn "--attach" streq or t tn "--every" streq or if
                    i 1 + i!
                    i args strlist_len >= if "l2prof: " t tn str_cat " needs a value" str_cat eputs 2 ret end
                    args i strlist_get
                    let va vn in
                        t tn "--at" streq if vn wn! va wa!
                        elif t tn "--by" streq if
                            va vn "allocated" streq if 0
                            elif va vn "times" streq if 1
                            elif va vn "peak" streq if 2
                            elif va vn "use" streq if 3
                            else "l2prof: --by is allocated, times, peak or use, not " va vn str_cat eputs 2 ret end
                            __heap_by!
                        else
                            va vn parse_int not if drop "l2prof: not a number: " va vn str_cat eputs 2 ret end
                            t tn "--top" streq if top! elif t tn "--every" streq if every! else pid! end
                        end
                    end
                elif t tn "--leaks" streq if 1 leaks! 3 __heap_by!
                elif t tn "--paths" streq if 1 paths!
                elif t tn "--heap" streq if
                elif t tn "-h" streq t tn "--help" streq or if __heap_usage puts 0 ret
                elif t tn "--" starts_with? if "l2prof: --heap has no option " t tn str_cat eputs 2 ret
                else
                    npos 0 == if tn pn! t pa! else tn fn! t fa! end
                    npos 1 + npos!
                end
            end
            i 1 + i!
        end
        pid if
            begin
                pid paths top 0 __heap_grown_look
                every 0 <= over or if ret end
                drop
                every sleep_seconds
                "\n" __heap_say
            again
        end
        npos 0 == if __heap_usage puts 2 ret end
        pa pn fa fn heap_open
        let h in
            h not if "l2prof: " heap_error str_cat eputs 1 ret end
            pa pn file_mtime_ns h heap_started > if
                "l2prof: " pa pn str_cat " was built after the program of the profile ran: the lines may be others" str_cat eputs
            end
            h leaks paths top wa wn __heap_look
            __heap_flush
            h heap_free
        end
        0
    end
end
