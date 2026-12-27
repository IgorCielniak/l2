# --check-threads: the program with stdlib/threadcheck.sl's checks in it.
#
# The definitions are read, checked and run at compile time as always.  Then,
# in the ops of each word the program reaches (but the runtime part's own and
# the allocators'), the calls that threadcheck.sl has a word for are changed:
#
#   W   with a word _tcb_W   becomes   PLACE _tcb_W W
#       with a word _tca_W             W PLACE _tca_W
#       with a word _tci_W             PLACE _tci_W
#
# PLACE is a number: the line, the file, the word it is in and W, in a table
# written with the program.  A struct's field words are taken apart first
# (P.x@ is an offset, + and @), so that the place is the one the field is
# used at, and a global's NAME! and NAME+! get the check of a store before
# them.  A local (with, let) read or written by its name is not checked: it
# is its thread's own.  Before a call of the stdlib in the program's own
# code stands PLACE _tcb_from: the reports name it for an access in the
# stdlib.
#
# Everything the checks do is in threadcheck.sl; a library of the program's
# that needs more of it only needs a word there.

# With --check-threads=order nothing is checked: threadorder.sl's _tc_turn, which
# takes and gives nothing, goes before each word that loads or stores
# (TURN_WORDS), and _tc_ask before the one that makes a thread.

global opt-tc           # 1: --check-threads, 2: --check-threads=order
global tc-words         # by entry number: _tcb_, _tca_, _tci_'s entries, 1 once looked for
global tc-sites         # the places: two cells each
global tc-n
global tc-cap
global tc-names         # the texts (names, paths): an address, its length and 2^32 for a stdlib file each
global tc-names-n
global tc-names-cap
global tc-hash          # their numbers + 1, by hash
global tc-by            # the definition whose ops are changed
global tc-in-threads    # it is in threads.sl
global tc-own           # it is in one of the program's own files
global tc-fields        # how deep field words are taken apart
global tc-wcap          # the entries tc-words has room for

const TURN_WORDS "@ c@ u8@ i8@ u16@ i16@ u32@ i32@ f32@ be32@ be64@ ! +! c! u8! u16! u32! f32! be32! be64! cell@ cell! cells_swap v2f@ v2f! v2f_aligned@ v2f_aligned! v4f@ v4f! v4f_aligned@ v4f_aligned! v4i@ v4i! v4i_aligned@ v4i_aligned! v2i@ v2i! v2i_aligned@ v2i_aligned! v16b@ v16b! v16b_aligned@ v16b_aligned! memcpy memmove memcmp memeq memset memset_bytes strlen index_of_byte last_index_of_byte sort atomic_load atomic_store atomic_xchg"

struct TcWords
    field before Entry*
    field after Entry*
    field instead Entry*
    field known flag
    field always flag       # in threads.sl too (--check-threads=order)
end

#tc-checks? [*] -> [* | flag:flag]
# The program checks itself (--check-threads).
word tc-checks? opt-tc @ 1 == end

#tc-options-off [*] -> [*]
# As if none was given: the last one counts.
word tc-options-off 0 opt-tc! "__L2_CHECK_THREADS" undefine "__L2_ORDER_THREADS" undefine end

#tc-text [*, addr:ptr, n:int | mark:int] -> [* | k:int]
# A text's number.
word tc-text
    tc-names @ 0 == if tc-names 262144 16 * zero-pages ! tc-names-cap 262144 ! tc-hash 524288 8 * zero-pages ! end
    let a n m in
        1469598103
        n for i in a i + u8@ bxor 0x100000001b3 * end
        dup 32 shr bxor 524287 band
        let h in
            while tc-hash @ h 8 * + @ do
                tc-hash @ h 8 * + @ 1 -
                let k in
                    tc-names @ k 16 * +
                    let t in
                        t 8 + @ n m bor == if t @ n a n s= if k ret end end
                    end
                end
                h 1 + 524287 band h!
            end
            tc-names-n @
            let k in
                k tc-names-cap @ >= if 0 ret end
                tc-names @ k 16 * + let t in t a ! t 8 + n m bor ! end
                tc-hash @ h 8 * + k 1 + !
                tc-names-n k 1 + !
                k
            end
        end
    end
end wrapping

#tc-plain-name [* | entry:Entry] -> [*, addr:ptr | n:int]
# Its name without the FILE: of a private one.
word tc-plain-name
    dup Entry.name@ swap Entry.name_len@
    let a n in
        n 1 - 0 max for i in
            a i + u8@ ':' == a i + 1 + u8@ '_' == and if a i + 1 + n i - 1 - ret end
        end
        a n
    end
end

#tc-place [*, place | callee:Entry] -> [* | n:int]
# The number of the place of a call of callee in tc-by.
word tc-place
    tc-n @ 1 + tc-cap @ >= if
        tc-cap @ 2 * 4096 max
        let c in
            tc-sites tc-sites @ dup if c 16 * hrealloc else drop c 16 * halloc end !
            tc-cap c !
        end
    end
    let pl w in
        # (0 is no place)
        tc-n @ 1 + tc-n!
        pl 0x7ffffffffff8 band as File
        let f:File in
            f 4096 > if f.path@ f.path_len@ f file-stdlib? if 0x100000000 else 0 end tc-text else "?" 0 tc-text end
        end
        20 shl tc-by @ tc-fn? if 0 else pl 47 shr 0xfffff band end bor
        # (a word whose address was taken: it is called by whatever has that)
        tc-by @ tc-fn? if w else tc-by @ end tc-plain-name 0 tc-text 40 shl bor
        tc-sites @ tc-n @ 16 * + swap !
        tc-sites @ tc-n @ 16 * + 8 + w tc-plain-name 0 tc-text !
        tc-n @
    end
end

#tc-look [*, prefix:ptr, pn:int | entry:Entry] -> [* | entry:Entry]
# The word prefix and the entry's name make, or 0.
word tc-look
    tc-plain-name
    ct-tb-n @
    let p pn a n s in
        p pn tb-append a n tb-append
        ct-tb s + ct-tb-n @ s - find-name
        ct-tb-n s !
    end
end

#tc-of [* | entry:Entry] -> [* | w:TcWords]
# The words of the checks for a word of the stdlib (0: none).
word tc-of
    let e:Entry in
        e 0 == if 0 ret end
        e entry-no tc-wcap @ >= if 0 ret end
        tc-words @ e entry-no TcWords.size * +
        let w:TcWords in
            w.known@ not if
                1 w.known!
                opt-tc @ 2 == if 0 ret end
                e dict == if 1 else e lw-rec Def.file@ file-stdlib? end if
                    "_tcb_" e tc-look w.before! "_tca_" e tc-look w.after! "_tci_" e tc-look w.instead!
                end
            end
            w.before@ 0 != w.after@ 0 != or w.instead@ 0 != or if w else 0 end
        end
    end
end

#tc-call [* | entry:Entry] -> [*]
word tc-call let e:Entry in 7 e.name@ e.name_len@ 0 rc-out4 end end

#tc-lit [* | n:int] -> [*]
word tc-lit 3 swap 0 0 rc-out4 end

#tc-exempt? [* | file:File] -> [* | flag:flag]
# The file is the checks' own, or an allocator's (what they do under their
# lock is theirs).
word tc-exempt?
    dup 0 == if drop 1 ret end
    dup file-stdlib? not if drop 0 ret end
    dup File.path@ swap File.path_len@
    let a n in
        a n dir-length
        let d in
            a d + n d -
            match
                ["core.sl" | "hma.sl" | "sma.sl" | "slab.sl" | "threadcheck.sl" | "threadorder.sl" | "memcheck.sl"] => 1
                [_] => 0
            end
        end
    end
end

#tc-text-op? [*, op:CodeOp, text:ptr | n:int] -> [* | flag:flag]
# The op is code that is text by now, and starts so.
word tc-text-op?
    let o:CodeOp a n in
        o.kind@ 0 == o.y@ n >= and if obuf @ o.x@ + n a n s= else 0 end
    end
end

#tc-inner [* | entry:Entry] -> [*, at:CodeOp | count:int]
# A short word's ops without its start and end (count 0: it is none).  --debug's
# has text there: the line mark with the stacks' check, and the return.
word tc-inner
    rc-rec dup CodeOps.at@ swap CodeOps.count@
    let p n in
        n 4 < n 9 > or if 0 0 ret end
        p n 1 - CodeOp.[] let o:CodeOp in o.kind@ 15 == if 1 else o "    ret\n" tc-text-op? end end
        p CodeOp.kind@ 4 == and not if 0 0 ret end
        p 1 CodeOp.[] "%line 1+1 \"<generated>\"\n" tc-text-op? if p 2 CodeOp.[] n 3 - else p 1 CodeOp.[] n 2 - end
    end
end

#tc-field? [* | entry:Entry] -> [* | flag:flag]
# A word that is a field's (a few of swap, +, integers and offsets, and a
# load or store last), or a global's NAME@.
word tc-field?
    let e:Entry in
        e 0 == if 0 ret end
        e.kind@ 0 != e.kind@ 2 != and e.flags@ 16 band 0 != or if 0 ret end
        e.name_len@ 2 < if 0 ret end
        e.name@ e.name_len@ + 1 - u8@ dup '@' == swap '!' == or not if 0 ret end
        e tc-inner
        let p n in
            n 2 < n 6 > or if 0 ret end
            n for i in
                p i CodeOp.[]
                let o:CodeOp in
                    o.kind@ 3 == if o.z@ 2 == if 0 ret end continue end
                    o.kind@ 7 != if 0 ret end
                    i n 1 - == if
                        o rc-callee tc-of dup if TcWords.before@ end 0 == if 0 ret end
                    else
                        o.x@ o.y@
                        let a len in
                            a len "+" s= a len "swap" s= or
                            len 7 > if a len + 7 - 7 ".offset" s= or end
                            # (a global's NAME@ is NAME @)
                            n 2 == len e.name_len@ 1 - == and if a len e.name@ len s= or end
                            not if 0 ret end
                        end
                    end
                end
            end
            1
        end
    end
end

#tc-store-of [* | entry:Entry] -> [* | entry:Entry]
# For a global's NAME! or NAME+! (:asm that stores rax at a label's place),
# the word NAME; else 0.
word tc-store-of
    let e:Entry in
        e 0 == if 0 ret end
        e.flags@ 16 band 0 == e.asmtext@ 0 == or if 0 ret end
        e.name_len@
        let n in
            n 2 < if 0 ret end
            e.name@ n + 1 - u8@ '!' != if 0 ret end
            e.asmtext@ str-text "_global], rax" has-text? not if 0 ret end
            n 1 - n!
            e.name@ n + 1 - u8@ '+' == n 1 > and if n 1 - n! end
            e.name@ n find-name
        end
    end
end

#tc-after-local? [* | i:int] -> [* | flag:flag]
# Op i's address is a local's, pushed just before it (a swap may stand
# between, for a store).
word tc-after-local?
    let i in
        i 1 >= if i 1 - rc-op CodeOp.kind@ 17 == if 1 ret end end
        i 2 >= if
            i 1 - rc-op let o:CodeOp in
                o.kind@ 7 == if o.x@ o.y@ "swap" s= else 0 end if i 2 - rc-op CodeOp.kind@ 17 == ret end
            end
        end
        0
    end
end

#tc-op [*, op:CodeOp, place | i:int] -> [*]
# An op, with what the checks add (i: its number among those read, -1: one
# of a field word's).
word tc-op
    let o:CodeOp pl i in
        o.kind@ 7 != if o rc-out ret end
        o rc-callee
        let e:Entry in
            e tc-of
            let w:TcWords in
                w if
                    i 0 >= if i tc-after-local? else 0 end if o rc-out ret end
                    opt-tc @ 2 == if w.always@ tc-in-threads @ not or if w.before@ tc-call end o rc-out ret end
                    pl e tc-place
                    let n in
                        w.instead@ if n tc-lit w.instead@ tc-call ret end
                        w.before@ if n tc-lit w.before@ tc-call end
                        o rc-out
                        w.after@ if n tc-lit w.after@ tc-call end
                    end
                    ret
                end
            end
            e tc-store-of dup if
                opt-tc @ 2 == if drop tc-in-threads @ not if "_tc_turn" find-name tc-call end o rc-out ret end
                tc-call pl e tc-place tc-lit "_tc_store" find-name tc-call o rc-out ret
            end drop
            e tc-field? tc-fields @ 2 < and if
                tc-fields tc-fields @ 1 + !
                e tc-inner let p n in n for k in p k CodeOp.[] pl -1 tc-op end end
                tc-fields tc-fields @ 1 - !
                ret
            end
            # (a word of the stdlib called by the program)
            tc-own @ e 0 != and tc-checks? and if
                e.flags@ 16 band 0 == e.kind@ 0 == and if
                    e lw-rec Def.file@ dup if file-stdlib? end if
                        pl e tc-place tc-lit "_tcb_from" find-name tc-call
                    end
                end
            end
            o rc-out
        end
    end
end

#tc-ref-of [* | op:CodeOp] -> [* | entry:Entry]
# For the start of `&W`, of a word there is a check for: W (else 0).
word tc-ref-of
    let o:CodeOp in
        o.kind@ 22 != o.x@ 1 != or o.y@ 0 == or if 0 ret end
        o.y@ str-text find-name dup tc-of 0 == if drop 0 end
    end
end

#tc-ref-name [*, entry:Entry, prefix:ptr | n:int] -> [*, addr:ptr | n:int]
# prefix and the entry's number.
word tc-ref-name
    ct-tb-n @
    let e p n s in p n tb-append e entry-no tb-dec s tb-take str-text end
end

#tc-refs [* | entry:Entry] -> [*]
# For each `&W` in the definition: __l2_tc_fn_K calls W, and gets the checks
# as any word, and __l2_tc_at_K is its address.
word tc-refs
    rc-rec dup CodeOps.at@ swap CodeOps.count@
    let p n in
        n for i in
            p i CodeOp.[] tc-ref-of
            let w:Entry in
                w if w "__l2_tc_at_" tc-ref-name find-name 0 == else 0 end if
                    ct-tb-n @
                    let s in
                        "word " tb-append w "__l2_tc_fn_" tc-ref-name tb-append " " tb-append w.name@ w.name_len@ tb-append
                        " end word " tb-append w "__l2_tc_at_" tc-ref-name tb-append
                        " &" tb-append w "__l2_tc_fn_" tc-ref-name tb-append " end" tb-append
                        s tb-take str-text tail-add
                        compile-tail
                    end
                end
            end
        end
    end
end

#tc-fn? [* | entry:Entry] -> [* | flag:flag]
word tc-fn? dup Entry.name@ swap Entry.name_len@ let a n in n 11 > if a 11 "__l2_tc_fn_" s= else 0 end end end

#tc-threads-file? [* | file:File] -> [* | flag:flag]
word tc-threads-file?
    dup file-stdlib? not if drop 0 ret end
    dup File.path@ swap File.path_len@
    let a n in a n dir-length let d in a d + n d - "threads.sl" s= end end
end

#tc-word [* | entry:Entry] -> [*]
# A definition's ops.
word tc-word
    dup rc-load
    let e:Entry in
        tc-by e !
        # (its own loads and stores, of which starting a thread has many, would only
        # make the program's rarer among the places to change)
        e tc-fn? if 0 else e lw-rec Def.file@ tc-threads-file? end tc-in-threads!
        tc-own e tc-fn? not if e lw-rec Def.file@ file-stdlib? not else 0 end !
        rc-out-reset
        0
        let i in
            while i rc-wn @ < do
                i rc-at
                i rc-op tc-ref-of
                let w:Entry in
                    w if
                        w "__l2_tc_at_" tc-ref-name find-name tc-call
                        while i rc-op CodeOp.kind@ 23 != do i 1 + i! end
                    else
                        # (only --check-threads has the ops' places kept)
                        i rc-op tc-checks? if rc-wl @ i 8 * + @ else 0 end i tc-op
                    end
                end
                i 1 + i!
            end
        end
        rc-at-end
        rc-turn
        e rc-save
    end
end

#tc-caller? [* | entry:Entry] -> [* | flag:flag]
# A word of slab.sl that is not the allocator but calls it: its allocator
# record's (the quotations are its only ones) and slab_realloc.
word tc-caller?
    dup Entry.name@ swap Entry.name_len@
    let a n in
        a n "slab_allocator" s= a n "slab_realloc" s= or
        n 5 > if a 5 "quot_" s= or end
    end
end

#tc-checked? [*, i:int | entry:Entry] -> [* | flag:flag]
# The definition (entry i) is one the checks go into.
word tc-checked?
    let i e:Entry in
        e tc-fn? if 1 ret end
        reached i + u8@ e.flags@ 16 band 0 == and if e rc-rec CodeOps.count@ 0 != else 0 end if
            e lw-rec Def.file@ tc-exempt? not e tc-caller? or
        else 0 end
    end
end

#tc-turns [*] -> [*]
# The words that threadorder.sl's go before, noted.
word tc-turns
    TURN_WORDS "_tc_turn" find-name
    let a n turn:Entry in
        while n 0 > do
            a n ' ' index_of_byte dup 0 < if drop n end
            let k in
                a k find-name turn k 7 > if a 7 "atomic_" s= else 0 end tc-turn-at
                a k + 1 + a! n k - 1 - n!
            end
        end
    end
    # (private to its file)
    "threads.sl:__thread_clone" find-name "_tc_ask" find-name 1 tc-turn-at
end

#tc-turn-at [*, entry:Entry, turn:Entry | always:flag] -> [*]
word tc-turn-at
    let e:Entry t:Entry always in
        e 0 == if ret end
        # (a word of the program's own by that name)
        e dict == if 1 else e lw-rec Def.file@ file-stdlib? end not if ret end
        tc-words @ e entry-no TcWords.size * + let w:TcWords in 1 w.known! t w.before! always w.always! end
    end
end

#tc-apply [*] -> [*]
# The program's words changed.
word tc-apply
    opt-tc @ not rc-off @ or if ret end
    # (a program without threads.sl)
    tc-checks? if "_tc_run" else "_tc_turn" end find-name 0 == if ret end
    tc-wcap nwords @ 4096 + !
    tc-words tc-wcap @ TcWords.size * zero-pages !
    opt-tc @ 2 == if tc-turns end
    mark-reached
    nwords @ for i in i dict i Entry.[] tc-checked? if dict i Entry.[] tc-refs end end
    mark-reached
    # (the words of fields last: those that call them take them apart)
    nwords @ for i in i dict i Entry.[] tc-checked? if dict i Entry.[] dup tc-field? if drop else tc-word end end end
    nwords @ for i in i dict i Entry.[] tc-checked? if dict i Entry.[] dup tc-field? if tc-word else drop end end end
end

#tc-size [*, addr:ptr | n:int] -> [* | size:int]
# The bytes at the label, by its line in the data or bss: "L: dq 0",
# "L: times N db 0", "L: resb N", "L: resq N" (0: another line).
word tc-size
    let a n in
        ct-data ct-data-n @ a n tc-after-label
        let p in
            p if
                p 6 "times " s= if p 6 + tc-digits ret end
                p 5 "dq 0\n" s= if 8 ret end
            end
        end
        ct-bss ct-bss-n @ a n tc-after-label
        let p in
            p if
                p 5 "resb " s= if p 5 + tc-digits ret end
                p 5 "resd " s= if p 5 + tc-digits 4 * ret end
                p 5 "resq " s= if p 5 + tc-digits 8 * ret end
            end
        end
        0
    end
end

#tc-digits [* | p:ptr] -> [* | n:int]
word tc-digits
    0 let p v in
        while p u8@ dup '0' >= swap '9' <= and do v 10 * p u8@ '0' - + v! p 1 + p! end
        v
    end
end

#tc-after-label [*, text:ptr, len:int, label:ptr | n:int] -> [* | p:ptr]
# What follows "LABEL: " in the text, or 0.
word tc-after-label
    ct-tb-n @
    let t tn a n s in
        "\n" tb-append a n tb-append ": " tb-append
        t tn ct-tb s + ct-tb-n @ s - text-find
        ct-tb-n s !
        dup 0 < if drop 0 ret end
        t + n 3 + +
    end
end

#tc-global-name [* | entry:Entry] -> [*, addr:ptr | n:int]
# The label whose address the word NAME (a global's, or :asm of that one
# line) gives, or 0 0.
word tc-global-name
    dup Entry.flags@ 16 band 0 == over Entry.asmtext@ 0 == or if drop 0 0 ret end
    dup Entry.name_len@ swap Entry.asmtext@ str-text
    let nn a n in
        # (lea rax, [rel LABEL])
        a n "lea rax, [rel " text-find
        let i in
            i 0 < if 0 0 ret end
            a i 14 + + a! n i 14 + - n!
        end
        a n ']' index_of_byte
        let i in i 0 > if a i else 0 0 end end
    end
end

#tc-tables [*] -> [*]
# The tables the checks read: the places, the names, the globals (those the
# program has code for).
word tc-tables
    tc-checks? not tc-words @ 0 == or if ret end
    "section .data\nalign 8\n__l2_tc_sites: dq " type tc-n @ put-dec nl
    tc-n @ 1 + for i in
        i if tc-sites @ i 16 * + let p in "dq " type p @ put-dec ", " type p 8 + @ put-dec nl end else "dq 0, 0" say end
    end
    "__l2_tc_globals: dq (__l2_tc_globals_end - __l2_tc_globals - 8) / 24" say
    nwords @ for i in
        dict i Entry.[]
        let e:Entry in
            reached i + u8@ e.seen@ 0 != and if e tc-global-name else 0 0 end
            let a n in
                n if a n tc-size else 0 end if
                    "dq " type a n type ", " type a n tc-size put-dec ", " type e tc-plain-name 0 tc-text put-dec nl
                end
            end
        end
    end
    "__l2_tc_globals_end:" say
    "__l2_tc_texts:" say
    0
    tc-names-n @ for i in
        "dq __l2_tc_t + " type dup put-dec
        ", " type tc-names @ i 16 * + 8 + @ dup put-dec nl
        0xffffffff band +
    end drop
    "__l2_tc_t:" say
    tc-names-n @ for i in tc-names @ i 16 * + dup @ swap 8 + @ 0xffffffff band dup if put-db-bytes else 2drop end end
    "db 0\nsection .text" say
end
