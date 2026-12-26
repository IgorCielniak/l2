# never - promises about what a word calls, checked when the program is
# compiled
#
#   import never.sl
#
#   word mix_audio ... end no-alloc              # takes no memory
#   word checksum ... end never puts             # puts is not called
#   word spin ... end no-alloc never syscall     # several on one word
#   no-alloc inline word gain ... end            # or in front
#
#   trust da_each no-alloc                       # da_each keeps it: my word
#   trust sin no-alloc never syscall             # a C function too
#
# A promise holds for the word and everything it calls, at any depth.  A
# broken one is an error at the promise, with the way to the call:
#
#   error[promise-broken]: 'mix_audio' is no-alloc, but takes memory:
#   mix_audio -> push_sample -> str_copy -> halloc (called at str.sl:140)
#
#   never WORD      it does not call WORD (nor take its address)
#   never syscall   it makes no system call
#   no-alloc        it takes no memory: no system call that maps memory
#                   (mmap, mremap, brk, shmat), no list literal [ ... ], no
#                   allocator of C's.  halloc, alloc and all the others come
#                   to one of these.  Giving memory back is allowed.
#
# What is read is the source: every branch counts, also one that never runs,
# and the optimization level changes nothing.  A promise adds nothing to the
# program.
#
# Some calls cannot be followed: one of an address (`call`, `qcall`), of a C
# function, a jump of an :asm body to an address, a system call whose number
# is not written before it (for no-alloc).  The promise is then an error too
# (promise-unproved), which names the words.  `trust NAME PROMISE ...`, a line
# outside the words, is the author's word that NAME keeps the promises: NAME
# is not looked into.  An address (`&f`, a quotation) counts as a call where
# it is taken, so a trusted da_each does not hide what it is given.
#
# See docs/reference/modifiers.md, "Promises: never.sl".

import core.sl
import ct_store.sl

# ---- What takes memory: the one list -----------------------------------------

#__nv-memory-calls [*] -> [* | map]
# The system calls that take memory, by number.
word __nv-memory-calls
    map-new 9 "mmap" map-set 12 "brk" map-set 25 "mremap" map-set 30 "shmat" map-set
end
compile-only

#__nv-c-allocators [*] -> [* | words]
# The C functions that take memory (the others are not known).
word __nv-c-allocators
    " malloc calloc realloc reallocarray aligned_alloc posix_memalign memalign valloc pvalloc strdup strndup asprintf vasprintf mmap mmap64 mremap brk sbrk shmat "
end
compile-only

#__nv-allocators [*] -> [* | words]
# The stdlib's words for it: a message's way ends at one.  (Only that: a word
# not listed is found by the system call it comes to.)
word __nv-allocators
    " halloc hrealloc try_halloc try_hrealloc alloc realloc map_alloc map_realloc try_alloc a_alloc a_alloc0 a_realloc blk_alloc blk_alloc0 blk_realloc salloc srealloc slab_alloc slab_realloc pool_alloc arena_alloc arena_alloc_aligned mmap "
end
compile-only

# ---- Calls of an address -----------------------------------------------------

#__nv-callers [*] -> [* | words]
# The words that call an address they are given: the word using one is the one
# that cannot be followed.
word __nv-callers " call jmp qcall " end
compile-only

#__nv-known [*] -> [* | list]
# The stdlib's calls of an address that is known: a word, its file and what it
# calls there.  throw goes on in a catch part and runs the defers of the words
# it leaves, which are read where they are written.
word __nv-known
    list-new
    list-new "throw" list-append "except.sl" list-append list-new list-append list-append
    list-new "__try_resume" list-append "except.sl" list-append list-new list-append list-append
    list-new "__redirect_alloc" list-append "mem.sl" list-append
        list-new "arena.sl:__arena_scope_alloc" list-append list-append list-append
    list-new "__redirect_free" list-append "mem.sl" list-append
        list-new "arena.sl:__arena_scope_free" list-append list-append list-append
    list-new "__redirect_realloc" list-append "mem.sl" list-append
        list-new "arena.sl:__arena_scope_realloc" list-append list-append list-append
end
compile-only

# ---- The checks' code ----------------------------------------------------------
#
# What an option adds to the stdlib's words is not the program's, so that a
# promise holds the same with every option.  It is known by two things: the
# compiler's own labels are __l2_NAME (an :asm body that calls one, or an
# address it reads from one), and the words that only an option has are its
# own: memcheck.sl's (--check-memory) and mem.sl's _hp_NAME, with which the
# allocators tell of each block (--heap-profile).  The words those branches stand in keep the calls they have
# without the option.

#__nv-own-label? [* | operand] -> [* | flag]
# One of the compiler's labels, or the cell at one ([rel __l2_mc_hook]); or
# clock_read's, where the kernel's own code is (its system call is in the
# body too, so a clock is never without one).
word __nv-own-label?
    dup "__l2_" string-starts-with? over "[rel __l2_" string-starts-with? or
    swap "[rel __tls_main + 49456]" string-equal? or
end
compile-only

#__nv-own-word? [* | record] -> [* | flag]
word __nv-own-word?
    dup "memcheck.sl" __nv-of-file? if drop 1 ret end
    dup "name" __nv-get "_hp_" string-starts-with? if "mem.sl" __nv-of-file? else drop 0 end
end
compile-only

# ---- Helpers -----------------------------------------------------------------

#__nv-one-of? [*, words | word] -> [* | flag]
# The word is one of the words, a text with a space before and after each.
word __nv-one-of? " " swap string-append " " string-append string-contains? end
compile-only

#__nv-get [*, map | key] -> [* | value]
word __nv-get map-get drop end
compile-only

#__nv-def [* | name] -> [* | record]
# The definition the program has of the name; nil when none.
word __nv-def ct-definition-get-by-name not if drop nil end end
compile-only

#__nv-private? [* | name] -> [* | flag]
# A private word of another file, FILE.sl:NAME.
word __nv-private? ".sl:" string-contains? end
compile-only

#__nv-shown [* | name] -> [* | name]
# A name as the source has it; a quotation's is q( ... ).
word __nv-shown
    dup __nv-private? if ".sl:" string-split list-last end
    dup "quot_" string-starts-with? if
        dup 5 over string-length string-slice try-string>int nip if drop "q( ... )" end
    end
end
compile-only

#__nv-base [* | name] -> [* | name]
# The name in its own file: without the ALIAS. of an import.
word __nv-base
    dup __nv-private? if __nv-shown ret end
    let n in
        n "." string-split list-last
        dup "" string-equal? if drop n end
    end
end
compile-only

#__nv-of-file? [*, record | file] -> [* | flag]
# The definition is in the stdlib's FILE.
word __nv-of-file?
    let r f in
        r "source-origin" __nv-get dup nil? if drop 0 ret end
        source-origin-path "/" f string-append string-ends-with?
    end
end
compile-only

#__nv-int [* | value] -> [*, n | found]
# A literal's value, when it is an integer.
word __nv-int dup nil? if drop 0 0 ret end repr try-string>int end
compile-only

#__nv-fail [*, message, code | token] -> [*]
# An error at the token.
word __nv-fail
    let msg code tok in
        "error" code "ct_diagnostic" nil msg tok token-origin list-new
        diagnostic-new ct-diagnostic-raise
    end
end
compile-only

#__nv-quoted [* | text] -> [* | text]
word __nv-quoted "'" swap string-append "'" string-append end
compile-only

# ---- What an :asm body calls -------------------------------------------------
#
# facts, a map: what a definition does itself.
#   calls     [name line file] each: the words it calls or takes the address of
#   syscalls  [number asks line file] each: number nil when it is not known, asks
#             1 for a brk that only asks where the break is
#   called    the names in calls, each there once
#   holes     [why line file] each: calls that cannot be followed
#   lists     ["[ ... ]" line file] each: list literals

#__nv-facts-new [*] -> [* | facts]
word __nv-facts-new
    map-new "calls" list-new map-set "syscalls" list-new map-set "holes" list-new map-set
    "lists" list-new map-set "called" map-new map-set
end
compile-only

#__nv-add [*, facts, key, first, line | file] -> [*]
word __nv-add
    let fs key a line file in
        fs key __nv-get list-new a list-append line list-append file list-append list-append drop
    end
end
compile-only

#__nv-calls [*, facts, name, line | file] -> [*]
# A word called, noted at its first call.
word __nv-calls
    let fs n line file in
        fs "called" __nv-get n map-has? if ret end
        fs "called" __nv-get n 1 map-set drop
        fs "calls" n line file __nv-add
    end
end
compile-only

#__nv-asm-name [* | text] -> [* | name]
# The name an operand is (`w_fill`, `puts wrt ..plt`); nil when it is an
# address in a register or in memory.
word __nv-asm-name
    " " string-split
    let ws in
        while ws list-length 0 > if
            " near short far qword " ws 0 list-get __nv-one-of?
        else 0 end do ws list-pop-front 2drop ws! end
        ws list-length 0 == if nil ret end
        ws 0 list-get let w in
            w "." string-starts-with? if w ret end
            w identifier? not if nil ret end
            " rax rbx rcx rdx rsi rdi rbp rsp r8 r9 r10 r11 r12 r13 r14 r15 " w string-lower __nv-one-of? if nil else w end
        end
    end
end
compile-only

#__nv-asm-word [* | label] -> [* | name]
# The word a label is (`w_fill`, or the word's own name after call); nil
# when it is none.
word __nv-asm-word
    let w in
        w "w_" string-starts-with? if
            w 2 w string-length string-slice dup __nv-def nil? if drop else ret end
        end
        w __nv-def nil? if nil else w end
    end
end
compile-only

#__nv-asm-lines [* | text] -> [* | list]
# The instructions: [label mnemonic operands] each, label or mnemonic ""
# when there is none.  Those that change no answer are left out: in a body
# with no system call and none of the compiler's labels, all but the calls,
# jumps, pushes and rets.
word __nv-asm-lines
    "\t" " " string-replace dup "syscall" string-contains? over "sysenter" string-contains? or over "0x80" string-contains? or over "__l2_" string-contains? or
    swap dup "w_" string-contains? rot or swap "\n" string-split list-new
    let all ls out in
        ls list-length for i in
            ls i list-get ";" string-split 0 list-get string-strip "" let s label in
                s " " string-split 0 list-get let w in
                    w ":" string-ends-with? if
                        w 0 -1 string-slice label!
                        s w string-length s string-length string-slice string-strip s!
                    elif w ":" string-contains? if
                        # (`label:mov ...`)
                        s ":" string-split 0 list-get label!
                        s label string-length 1 + s string-length string-slice string-strip s!
                    end
                end
                s " " string-split 0 list-get string-lower let mn in
                    s mn string-length s string-length string-slice string-strip s!
                    # (a prefix: the instruction after it)
                    while " lock rep repe repz repne repnz bnd notrack " mn __nv-one-of? do
                        s " " string-split 0 list-get mn!
                        s mn string-length s string-length string-slice string-strip s!
                        mn string-lower mn!
                    end
                    all mn "j" string-starts-with? or " call push ret loop loope loopne " mn __nv-one-of? or
                    mn "" string-equal? not and label "" string-equal? not or if
                        out list-new label list-append mn list-append s list-append list-append drop
                    end
                end
            end
        end
        out
    end
end
compile-only

#__nv-own-register? [*, instructions | register] -> [* | flag]
# All that the body puts in the register is read from the compiler's labels.
word __nv-own-register?
    0 let ins reg found in
        ins list-length for i in
            ins i list-get dup 1 list-get swap 2 list-get "," string-split let mn ops in
                " cmp test push call jmp " mn __nv-one-of? not if ops 0 list-get string-strip reg string-equal? else 0 end if
                    mn "mov" string-equal? ops list-length 2 == and if ops 1 list-get string-strip __nv-own-label? else 0 end
                    not if 0 ret end
                    1 found!
                end
            end
        end
        found
    end
end
compile-only

#__nv-asm-facts [*, facts, text, line | file] -> [*]
# What the body calls, read an instruction at a time.  The number of a
# syscall is what rax was given last; when code jumps to a label between the
# two with another number, it is not known.
word __nv-asm-facts
    map-new list-new list-new list-new nil 0 ""
    let fs text line file labels sys jumps crossed nr zero before in
        text __nv-asm-lines let ins in
            ins list-length for i in
                ins i list-get 0 list-get dup "" string-equal? if drop else labels swap 1 map-set drop end
            end
            ins list-length for i in
                ins i list-get dup 0 list-get swap dup 1 list-get swap 2 list-get let label mn ops in
                    label "" string-equal? not if crossed list-clone label list-append crossed! end
                    ops "," string-split dup 0 list-get string-strip
                    swap dup list-length 1 > if 1 list-get string-strip else drop "" end
                    let a b in
                        "w_" ops swap string-contains? mn "call" string-equal? not and mn "j" string-starts-with? not and if
                            ops "[" " " string-replace "]" " " string-replace "," " " string-replace "+" " " string-replace
                            "-" " " string-replace " " string-split let ws in
                                ws list-length for k in
                                    ws k list-get let w in
                                        w "w_" string-starts-with? if labels w map-has? not else 0 end if
                                            w __nv-asm-word dup nil? if
                                                drop fs "holes" "the :asm label " w string-append " is no word it knows" string-append line file __nv-add
                                            else fs swap line file __nv-calls end
                                        end
                                    end
                                end
                            end
                        end
                        mn "syscall" string-equal? mn "sysenter" string-equal? or mn "int" string-equal? ops "0x80" string-equal? and or if
                            sys list-new mn "syscall" string-equal? if nr else nil end list-append zero list-append crossed list-append
                            list-append drop
                            nil nr!
                        elif mn "call" string-equal? mn "j" string-starts-with? or mn "loop" string-starts-with? or if
                            ops __nv-asm-name let t in
                                t nil? if ins ops __nv-own-register? else 0 end ops __nv-own-label? or if
                                    # (exit's last checks: then it is exit's)
                                    ops "__l2_mc_exit" string-equal? if sys list-new 60 list-append 0 list-append list-new list-append list-append drop end
                                elif t nil? if
                                    fs "holes" "an :asm body goes to an address" line file __nv-add
                                elif t "." string-starts-with? labels t map-has? or if
                                    jumps list-new t list-append nr list-append list-append drop
                                else
                                    t __nv-asm-word dup nil? if
                                        drop fs "holes" "an :asm body calls " t string-append ", which is no word" string-append line file __nv-add
                                    else fs swap line file __nv-calls end
                                end
                            end
                            mn "call" string-equal? if nil nr! 0 zero! end
                        elif mn "ret" string-equal? before "push" string-equal? and if
                            fs "holes" "an :asm body goes to an address" line file __nv-add
                        else
                            " cmp test push " mn __nv-one-of? not if
                                " rax eax ax al " a string-lower __nv-one-of?
                                if
                                    mn "mov" string-equal? if b try-string>int not if drop nil end
                                    elif mn "xor" string-equal? mn "sub" string-equal? or a b string-equal? and if 0
                                    else nil end nr!
                                    list-new crossed!
                                end
                                " rdi edi di dil " a string-lower __nv-one-of? if
                                    mn "xor" string-equal? a b string-equal? and
                                    mn "mov" string-equal? b "0" string-equal? and or zero!
                                end
                                # (those that write rax or rdi without naming them first)
                                " mul imul div idiv cpuid rdtsc rdtscp xgetbv cmpxchg cbw cwde cdqe lodsb lodsw lodsd lodsq xlatb "
                                mn __nv-one-of? mn "xchg" string-equal? or mn "xadd" string-equal? or if nil nr! end
                                " xchg xadd " mn __nv-one-of? mn "movs" string-starts-with? or
                                mn "stos" string-starts-with? or mn "scas" string-starts-with? or mn "cmps" string-starts-with? or if 0 zero! end
                            end
                        end
                        mn "" string-equal? not if mn before! end
                    end
                end
            end
        end
        sys list-length for i in
            sys i list-get dup 0 list-get swap dup 1 list-get swap 2 list-get let n z over in
                jumps list-length for k in
                    over jumps k list-get 0 list-get list-contains? if
                        jumps k list-get 1 list-get dup nil? if drop 1 else n nil? if drop 1 else n == not end end
                        if nil n! end
                    end
                end
                fs "syscalls" __nv-get list-new n list-append z list-append line list-append file list-append list-append drop
            end
        end
    end
end
compile-only

# ---- What a word calls -------------------------------------------------------

#__nv-op-is? [*, ops, i, op | data] -> [* | flag]
# The operation there is OP of DATA (nil: of any).
word __nv-op-is?
    let ops i op data in
        i 0 < if 0 ret end
        ops i list-get let o in
            o "op" __nv-get op string-equal? not if 0 ret end
            data nil? if 1 else o "data" __nv-get data string-equal? end
        end
    end
end
compile-only

#__nv-op-int [*, ops | i] -> [* | n]
# The integer literal there; nil when it is none.
word __nv-op-int
    let ops i in
        i 0 < if nil ret end
        ops i list-get let o in
            o "op" __nv-get dup "literal" string-equal? swap "int" string-equal? or if
                o "data" __nv-get __nv-int if ret end drop
            end
            nil
        end
    end
end
compile-only

#__nv-op-syscall [*, facts, ops, i, line | file] -> [*]
# The system call there: `COUNT NR syscall`, or linux.sl's `NR COUNT
# _linux_swap syscall`.
word __nv-op-syscall
    nil 0
    let fs ops i line file nr args in
        ops i 1 - __nv-op-int nr!
        i 3 - args!
        nr nil? if
            ops i 1 - "word" nil __nv-op-is? if
                ops i 1 - list-get "data" __nv-get __nv-base let w in
                    w "_linux_swap" string-equal? w "swap" string-equal? or if
                        ops i 2 - __nv-op-int nil? not if ops i 3 - __nv-op-int nr! i 4 - args! end
                    end
                end
            end
        end
        fs "syscalls" __nv-get
        list-new nr list-append
        ops args __nv-op-int dup nil? if drop 0 else 0 == end list-append
        line list-append file list-append
        list-append drop
    end
end
compile-only

#__nv-op-word [*, facts, ops, i, line | file] -> [*]
# The word called there.
word __nv-op-word
    let fs ops i line file in
        ops i list-get "data" __nv-get let n in
            n __nv-def let r in
                # (none: a cell of with, let or for, or a word to come)
                r nil? if
                    n "__wl_" string-starts-with? n "__with_" string-starts-with? or n "__loop_index_" string-starts-with? or not if
                        fs n line file __nv-calls
                    end
                    ret
                end
                n "syscall" string-equal? r "source-origin" __nv-get nil? and if fs ops i line file __nv-op-syscall ret end
                __nv-callers n __nv-base __nv-one-of? if r "core.sl" __nv-of-file? r "quot.sl" __nv-of-file? or else 0 end if
                    # (an address or a quotation written right before it is a
                    # call already)
                    ops i 1 - "word_ptr" nil __nv-op-is? if ret end
                    ops i 1 - "word" nil __nv-op-is? if
                        ops i 1 - list-get "data" __nv-get __nv-base "_quot_static" string-equal? if ret end
                    end
                    fs "holes" "a call of an address" line file __nv-add
                    ret
                end
                fs n line file __nv-calls
            end
        end
    end
end
compile-only

#__nv-quiet-ops [*] -> [* | words]
# The operations that call nothing.
word __nv-quiet-ops
    " literal int float str char branch_zero jump label for_begin for_end for_drop ret match_select match_leave list_begin bss_list_literal "
end
compile-only

#__nv-word-facts [*, facts | ops] -> [*]
word __nv-word-facts
    let fs ops in
        ops list-length for i in
            ops i list-get dup "op" __nv-get swap dup "line" __nv-get swap "file" __nv-get let op line file in
                op "word" string-equal? if fs ops i line file __nv-op-word
                elif op "word_ptr" string-equal? if fs ops i list-get "data" __nv-get line file __nv-calls
                elif op "list_end" string-equal? if fs "lists" "[ ... ]" line file __nv-add
                elif __nv-quiet-ops op __nv-one-of? not if
                    fs "holes" "code it cannot read (" op string-append ")" string-append line file __nv-add
                end
            end
        end
    end
end
compile-only

#__nv-find-word [* | name] -> [* | name]
# The program's word of the name, or one with it after an import's ALIAS.;
# nil when there is none.
word __nv-find-word
    let n in
        n __nv-def nil? not if n ret end
        ct-program-events? if
            "." n string-append ct-program-defs let suffix defs in
                defs list-length for i in
                    defs i list-get ct-def-name dup suffix string-ends-with? if ret end drop
                end
            end
        end
        nil
    end
end
compile-only

#__nv-known-calls [*, facts, name | record] -> [*]
# For a word of __nv-known: what it calls instead of its holes.
word __nv-known-calls
    list-new let fs n r known in
        " throw __try_resume __redirect_alloc __redirect_free __redirect_realloc " n __nv-base __nv-one-of? not if ret end
        __nv-known known!
        known list-length for i in
            known i list-get let k in
                n __nv-base k 0 list-get string-equal? if r k 1 list-get __nv-of-file? else 0 end if
                    fs "holes" list-new map-set drop
                    k 2 list-get let cs in
                        cs list-length for j in
                            cs j list-get __nv-find-word dup nil? if drop else fs swap 0 "" __nv-calls end
                        end
                    end
                    ret
                end
            end
        end
    end
end
compile-only

#__nv-facts [*, cache | name] -> [* | facts]
# What the definition does itself, looked at once (cache: the facts by name,
# and "fine:GOAL", see a walk's fine).
word __nv-facts
    __nv-facts-new let cache n fs in
        cache n map-get if ret end drop
        cache n fs map-set drop
        n __nv-def let r in
            r "source-origin" __nv-get dup nil? if drop "" 0 else dup source-origin-path swap source-origin-start-line end
            let file line in
                r "kind" __nv-get "external" string-equal? if
                    fs "holes" "a C function" line file __nv-add
                else
                    r "handle" __nv-get dup ct-def-ops let h ops in
                        ops nil? not if fs ops __nv-word-facts
                        elif h ct-definition-asm if fs swap line file __nv-asm-facts
                        else
                            drop fs "holes" "its body is not in this compile" line file __nv-add
                        end
                    end
                    fs n r __nv-known-calls
                end
            end
        end
        fs
    end
end
compile-only

# ---- Promises ----------------------------------------------------------------
#
# A promise's goal is "no-alloc", "syscall" or a word's name; the definitions
# that promise it have the tag "never:GOAL", its value the promise's token.
# The store has the goals in use, "never:goals", and what is trusted,
# "never:trust": a map from a word's name to its goals.

#__nv-goal-text [* | goal] -> [* | text]
# A promise as it is written.
word __nv-goal-text
    dup "no-alloc" string-equal? not if __nv-shown "never " swap string-append end
end
compile-only

#__nv-promises? [*, record | goal] -> [* | flag]
word __nv-promises?
    swap "handle" __nv-get ct-tags-of swap "never:" swap string-append map-has?
end
compile-only

#__nv-place [*, line | file] -> [* | text]
word __nv-place let l f in f ":" string-append l int>string string-append end end
compile-only

#__nv-way [*, from | name] -> [* | list]
# The names from the promise's word to NAME (from: each word's
# [caller line file]).
word __nv-way
    list-new let from n out in
        begin
            out n list-push-front drop
            from n __nv-get dup nil? if drop break end
            0 list-get n!
        again
        out
    end
end
compile-only

#__nv-chain [* | names] -> [* | text]
word __nv-chain
    list-new let ns out in
        ns list-length for i in out ns i list-get __nv-shown list-append drop end
        out " -> " string-join
    end
end
compile-only

#__nv-said [*, top, goal | what] -> [* | text]
# How a message about the promise starts.
word __nv-said
    let top goal what in
        top __nv-shown __nv-quoted
        goal "no-alloc" string-equal? if " is no-alloc" else " promises " goal __nv-goal-text string-append end
        string-append what string-append
    end
end
compile-only

# A walk is a map: goal, top (the promise's word), from (each word met:
# [caller line file]), queue (the words to look into, nearest first),
# holes ([name why line file] each), broken (the message, once it is), trust
# ("never:trust"), fine (the words known to keep the goal, from the walks
# before that found nothing).

#__nv-broken! [*, walk, name, last, line | file] -> [*]
# The promise is broken: NAME calls LAST at the place.  For no-alloc the way
# ends at the first of the allocators.
word __nv-broken!
    let w n last line file in
        w "from" __nv-get n __nv-way let way in
            w "goal" __nv-get "no-alloc" string-equal? if
                way list-length for i in
                    i 0 > if __nv-allocators way i list-get __nv-base __nv-one-of? else 0 end if
                        way i list-get last!
                        w "from" __nv-get last __nv-get dup 1 list-get line! 2 list-get file!
                        way 0 i list-slice way!
                        break
                    end
                end
            end
            way last list-append drop
            w "broken"
            w "top" __nv-get w "goal" __nv-get w "goal" __nv-get "no-alloc" string-equal? if ", but takes memory: " else ", but calls it: " end __nv-said
            way __nv-chain string-append
            last "[" string-starts-with? if " (at " else " (called at " end string-append line file __nv-place string-append ")" string-append
            map-set drop
        end
    end
end
compile-only

#__nv-hole [*, walk, name, why, line | file] -> [*]
word __nv-hole
    let w n why line file in
        w "holes" __nv-get list-new n list-append why list-append line list-append file list-append list-append drop
    end
end
compile-only

#__nv-visit-syscall [*, walk, name | call] -> [*]
# A system call of the word (facts' syscalls).
word __nv-visit-syscall
    dup 0 list-get swap dup 1 list-get swap dup 2 list-get swap 3 list-get
    let w n nr asks line file in
        w "goal" __nv-get "syscall" string-equal? if w n "syscall" line file __nv-broken! ret end
        nr nil? if w n "a system call whose number is not known" line file __nv-hole ret end
        __nv-memory-calls nr map-get if
            nr 12 == asks and if drop ret end
            "the system call " swap string-append let what in w n what line file __nv-broken! end
        else drop end
    end
end
compile-only

#__nv-visit-call [*, walk, name | call] -> [*]
# A word the word calls (facts' calls).
word __nv-visit-call
    dup 0 list-get swap dup 1 list-get swap 2 list-get
    let w n c line file in
        c w "goal" __nv-get string-equal? if w n c line file __nv-broken! ret end
        w "from" __nv-get c map-has? w "fine" __nv-get c map-has? or if ret end
        # (a page for the records of more than 256 tries open at once: a try
        # would break no-alloc for it)
        c "except.sl:__rec_page" string-equal? if ret end
        w "trust" __nv-get c map-get if w "goal" __nv-get list-contains? else drop 0 end if ret end
        c __nv-def let r in
            # (in a whole program the compiler says so itself)
            r nil? if
                ct-program-events? not if w n c __nv-quoted " is not defined yet" string-append line file __nv-hole end
                ret
            end
            r __nv-own-word? if ret end
            # (a word with the promise itself is looked at for its own)
            r w "goal" __nv-get __nv-promises? if ret end
            r "kind" __nv-get "external" string-equal? w "goal" __nv-get "no-alloc" string-equal? and if
                __nv-c-allocators c __nv-base __nv-one-of? if w n c line file __nv-broken! ret end
            end
        end
        w "from" __nv-get c list-new n list-append line list-append file list-append map-set drop
        w "queue" __nv-get c list-append drop
    end
end
compile-only

#__nv-visit [*, walk, name | facts] -> [*]
# What the word does itself, until the promise is broken.
word __nv-visit
    let w n fs in
        w "goal" __nv-get dup "no-alloc" string-equal? swap "syscall" string-equal? or if
            fs "lists" __nv-get let ls in
                ls list-length 0 > if
                    ls 0 list-get dup 0 list-get swap dup 1 list-get swap 2 list-get
                    let what line file in w n what line file __nv-broken! end ret
                end
            end
            fs "syscalls" __nv-get let ss in
                ss list-length for i in w n ss i list-get __nv-visit-syscall w "broken" map-has? if ret end end
            end
        end
        fs "holes" __nv-get let hs in
            hs list-length for i in
                hs i list-get dup 0 list-get swap dup 1 list-get swap 2 list-get let why line file in
                    # (a C function: where it is called)
                    why "a C function" string-equal? if w "from" __nv-get n __nv-get dup nil? if drop else dup 1 list-get line! 2 list-get file! end end
                    w n why line file __nv-hole
                end
            end
        end
        fs "calls" __nv-get let cs in
            cs list-length for i in w n cs i list-get __nv-visit-call w "broken" map-has? if ret end end
        end
    end
end
compile-only

#__nv-vouch [* | way] -> [* | name]
# The word to trust for what the last of the way does: the last one that can
# be named from outside its file; nil when only the promise's own is left.
word __nv-vouch
    let way in
        way list-length 1 - let i in
            while i 0 > do
                way i list-get dup __nv-private? over __nv-shown "q( ... )" string-equal? or if drop else ret end
                i 1 - i!
            end
        end
        nil
    end
end
compile-only

#__nv-unproved [* | walk] -> [* | text]
# The message for the calls that cannot be followed, one for each word to
# trust.
word __nv-unproved
    list-new list-new 0 let w seen out own in
        w "holes" __nv-get let hs in
            hs list-length for i in
                hs i list-get dup 0 list-get swap dup 1 list-get swap dup 2 list-get swap 3 list-get
                let n why line file in
                    w "from" __nv-get n __nv-way let way in
                        way __nv-vouch dup nil? if drop 1 own! "" end
                        let v in
                            "\n  " way __nv-chain string-append ": " string-append why string-append
                            " (" string-append line file __nv-place string-append ")" string-append let text in
                                v "" string-equal? if out text else seen v end list-contains? not if
                                    seen v list-append drop out text list-append drop
                                end
                            end
                        end
                    end
                end
            end
        end
        w "top" __nv-get w "goal" __nv-get ", which cannot be proved:" __nv-said out "" string-join string-append
        seen list-length for i in
            seen i list-get dup "" string-equal? if drop else
                let v in "\n  if you know it keeps the promise: trust " string-append v string-append " " string-append w "goal" __nv-get __nv-goal-text string-append end
            end
        end
        own if "\n  put such a call of the word itself in a word of its own, and trust that" string-append end
    end
end
compile-only

#__nv-check [*, cache, name | goal] -> [* | problem]
# The definition's promise looked at: nil when it holds, else [message code].
word __nv-check
    map-new let cache top goal w in
        w "goal" goal map-set "top" top map-set "from" map-new top nil map-set map-set
        "queue" list-new top list-append map-set "holes" list-new map-set
        "trust" "never:trust" map-new ct-store-get-or map-set
        cache "fine:" goal string-append map-get not if drop map-new cache "fine:" goal string-append 2 pick map-set drop end
        "fine" swap map-set drop
        w "queue" __nv-get 0 let queue at in
            while at queue list-length < do
                w queue at list-get cache queue at list-get __nv-facts __nv-visit
                w "broken" map-get if list-new swap list-append "promise-broken" list-append ret end drop
                at 1 + at!
            end
        end
        w "holes" __nv-get list-length 0 == if w "fine" __nv-get w "from" __nv-get map-merge drop nil ret end
        list-new w __nv-unproved list-append "promise-unproved" list-append
    end
end
compile-only

#__nv-check-trust [*] -> [*]
# Each trusted name is a word, and does not promise the same.
word __nv-check-trust
    "never:trusts" list-new ct-store-get-or let ts in
        ts list-length for i in
            ts i list-get dup 0 list-get swap 1 list-get let tok goal in
                tok token-lexeme __nv-def let r in
                    r nil? if
                        "trust: there is no word " tok token-lexeme __nv-shown __nv-quoted string-append "promise-invalid" tok __nv-fail
                    end
                    r goal __nv-promises? if
                        tok token-lexeme __nv-shown __nv-quoted " promises " string-append goal __nv-goal-text string-append
                        " itself: trust the word it calls instead" string-append "promise-invalid" tok __nv-fail
                    end
                    __nv-callers tok token-lexeme __nv-base __nv-one-of? if r "core.sl" __nv-of-file? r "quot.sl" __nv-of-file? or else 0 end if
                        "trust: " tok token-lexeme __nv-quoted string-append " calls any address: trust the word that uses it"
                        string-append "promise-invalid" tok __nv-fail
                    end
                end
            end
        end
    end
end
compile-only

#__nv-check-goal [*, goal | token] -> [*]
# WORD of `never WORD` is a word that code calls.
word __nv-check-goal
    let goal tok in
        goal "no-alloc" string-equal? goal "syscall" string-equal? or if ret end
        goal __nv-def let r in
            r nil? if "never: there is no word " goal __nv-shown __nv-quoted string-append "promise-invalid" tok __nv-fail end
            r "kind" __nv-get "macro" string-equal? if
                "never: " goal __nv-shown __nv-quoted string-append " is a macro: name a word it calls" string-append "promise-invalid" tok __nv-fail
            end
            r "immediate?" __nv-get r "compile-only?" __nv-get or if
                "never: " goal __nv-shown __nv-quoted string-append " runs at compile time: the program does not call it" string-append
                "promise-invalid" tok __nv-fail
            end
        end
    end
end
compile-only

#_nv-on-checked [* | event] -> [*]
# Every promise of the program looked at; the error is the first one's.  In an
# eval, those made since the last (they have not the tag "never-seen:GOAL").
word _nv-on-checked
    drop
    __nv-check-trust
    ct-program-events? not if "never:trusts" list-new ct-store-set end
    "never:goals" map-new ct-store-get-or map-keys map-new nil 0 let goals cache first more in
        goals list-length for i in
            goals i list-get "never:" over string-append ct-defs-tagged let goal hs in
                hs list-length for j in
                    hs j list-get dup ct-tags-of "never:" goal string-append __nv-get let h tok in
                        # (not of a definition another replaced)
                        h ct-tags-of "never-seen:" goal string-append map-has? not if h ct-def-name __nv-def else nil end
                        dup nil? if drop 0 else "handle" __nv-get h == end if
                            ct-program-events? not if h "never-seen:" goal string-append 1 ct-def-tag end
                            goal tok __nv-check-goal
                            cache h ct-def-name goal __nv-check let p in
                                p nil? not if
                                    first nil? if p tok list-append first! else more 1 + more! end
                                end
                            end
                        end
                    end
                end
            end
        end
        first nil? not if
            first 0 list-get
            more 0 > if "\n  (" string-append more int>string string-append " more broken or unproved)" string-append end
            first 1 list-get first 2 list-get __nv-fail
        end
    end
end
compile-only

#_nv-now [* | h] -> [*]
# Without events (--no-events): the promises of the definition just read.
word _nv-now
    map-new let h cache in
        __nv-check-trust
        h ct-tags-of dup map-keys let tags keys in
            keys list-length for i in
                keys i list-get let k in
                    k "never:" string-starts-with? if
                        k 6 k string-length string-slice let goal in
                            goal tags k __nv-get __nv-check-goal
                            cache h ct-def-name goal __nv-check dup nil? if drop else
                                dup 0 list-get swap 1 list-get tags k __nv-get __nv-fail
                            end
                        end
                    end
                end
            end
        end
    end
end
compile-only

#__nv-promise [*, h, goal | token] -> [*]
# The definition promises it.
word __nv-promise
    let h goal tok in
        h "never:" goal string-append tok ct-def-tag
        "never:goals" map-new ct-store-get-or let goals in
            # (the handler comes with the first promise: without one an
            # import costs nothing)
            goals map-empty? if ct-event-enabled? else 0 end if
                ct-program-events? if "program.checked" else "eval.checked" end "_nv-on-checked" nil ct-event-subscribe drop
            end
            "never:goals" goals goal 1 map-set ct-store-set
        end
        ct-event-enabled? not if h "_nv-now" ct-modifier-later end
    end
end
compile-only

#__nv-line-ends? [* | token] -> [* | flag]
# Nothing more is on the token's line.
word __nv-line-ends?
    ct-parser-eof? if drop 1 ret end
    token-line 0 ct-parser-peek token-line == not
end
compile-only

#__nv-goal [* | token] -> [* | goal]
# The word after `never`, read.
word __nv-goal
    let tok in
        tok __nv-line-ends? if "never needs a word after it: never puts" "promise-invalid" tok __nv-fail end
        ct-parser-consume token-lexeme
    end
end
compile-only

#_nv-never [* | h] -> [*]
# never WORD
word _nv-never ct-parser-current dup __nv-goal swap __nv-promise end
compile-only

#_nv-no-alloc [* | h] -> [*]
# no-alloc
word _nv-no-alloc "no-alloc" ct-parser-current __nv-promise end
compile-only

#trust-kind [*, promise | word] -> [*]
# What another file lets a trust say (max_stack.sl's max-stack): `trust NAME
# PROMISE` publishes the event trust:PROMISE, for which WORD is subscribed; its
# payload has the tokens "name" and "promise".  WORD reads what stands after it.
word trust-kind
    let promise w in
        "never:kinds" "never:kinds" map-new ct-store-get-or promise 1 map-set ct-store-set
        ct-event-enabled? if "trust:" promise string-append w nil ct-event-subscribe drop end
    end
end
compile-only

#trust [*] -> [*]
# trust NAME PROMISE ...
word trust
    ct-parser-current let tok in
        ct-parser-definition nil? not if "trust NAME PROMISE stands outside the words" "promise-invalid" tok __nv-fail end
        tok __nv-line-ends? if "trust needs a word and what it keeps: trust sin no-alloc" "promise-invalid" tok __nv-fail end
        ct-parser-consume 0 let name n in
            begin
                tok __nv-line-ends? if break end
                ct-parser-consume dup token-lexeme let t s in
                    # (another file's: see trust-kind)
                    "never:kinds" map-new ct-store-get-or s map-has? if
                        "trust:" s string-append map-new "name" name map-set "promise" t map-set ct-event-emit drop
                        n 1 + n! continue
                    end
                    s "no-alloc" string-equal? if "no-alloc"
                    elif s "never" string-equal? if t __nv-goal
                    else "trust: " s __nv-quoted string-append " is no promise (no-alloc, never WORD)" string-append "promise-invalid" t __nv-fail "" end
                    let goal in
                        "never:trust" map-new ct-store-get-or let m in
                            m name token-lexeme map-get not if drop list-new end goal list-append
                            let gs in "never:trust" m name token-lexeme gs map-set ct-store-set end
                        end
                        "never:trusts" "never:trusts" list-new ct-store-get-or list-new name list-append goal list-append list-append ct-store-set
                    end
                    n 1 + n!
                end
            again
            n 0 == if "trust needs what the word keeps: trust sin no-alloc" "promise-invalid" tok __nv-fail end
        end
    end
end
immediate compile-only

#__nv-defs [*] -> [*]
word __nv-defs
    "never" "_nv-never" "both" nil ct-modifier-define
    "no-alloc" "_nv-no-alloc" "both" nil ct-modifier-define
end
compile-only
compile-time __nv-defs
