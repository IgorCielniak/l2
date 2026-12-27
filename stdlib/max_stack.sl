# max_stack - promises about how much a word takes of the stacks, proved from
# the program's code when it is compiled
#
#   import max_stack.sl
#
#   word handler ... end max-stack 2048          # at most 2048 bytes of each stack
#   word parse ... end max-stack data 256 native 1024      # of these two
#   max-stack 512 word tick ... end              # or in front
#
#   &handler conn stack-need handler thread_spawn_sized    # a thread with stacks
#                                                # as small as handler allows
#
#   trust each_line max-stack 4096               # each_line keeps to it: my word
#   trust cbrt max-stack 16384                   # a C function too
#   trust tree_sum max-nested 40                 # at most 40 calls of it at once
#
# A limit is in bytes (a number, or a const that is one) and holds for the word and all it calls, at any depth:
# how far each of the three stacks goes below where it was when the word was
# called (data, r12; return, r13; native, rsp, with the word's own return
# address).  A broken one is an error at the promise, with the deepest way and
# what each word on it adds:
#
#   error[max-stack-broken]: 'handler' promises max-stack 512, but can take 1240 bytes of the native stack:
#     handler 88 -> parse_line 64 -> puts 1088
#
# What is read is the code the optimizer left, so a number is true of the
# build it is made in: -O0 and -O3 differ, and each build is looked at.  Every
# way through a word counts, also one that never runs.  The promise adds
# nothing to the program, but the word gets code of its own (noinline).
#
# What cannot be followed is an error too (max-stack-unproved), which says what
# to trust: a call of an address that is not known, a C function, a word that
# calls itself, a loop that leaves more on a stack each time, :asm code that
# sets a stack's pointer to something else.  `trust NAME max-stack N` is the
# author's word that NAME takes at most N bytes of each stack; it is not looked
# into.  `trust NAME max-nested N`: at most N calls of NAME are open at once.
#
# A signal handler that runs on the thread's own stack is not counted, nor are
# the defers of the words a throw leaves outside of the word.  Nothing is
# looked at with --check, in an eval and in the REPL, nor in a build whose code
# has more in it than the program's: --check-memory, --check-threads,
# --leak-check, --heap-profile, --live (stack-need gives 256 KB more there).
# In an eval and in the REPL stack-need gives 1 MB, 1 MB and 8 MB: more than a
# program's own stacks have, and only what is used of them takes memory.
#
# See docs/reference/modifiers.md, "Promises about the stacks: max_stack.sl".

import core.sl
import ct_store.sl
import never.sl
import stackdepth.sl

# ---- Helpers -------------------------------------------------------------------

#__ms-fail [*, message, code | token] -> [*]
# An error at the token.
word __ms-fail
    let msg code tok in
        "error" code "ct_diagnostic" nil msg tok token-origin list-new
        diagnostic-new ct-diagnostic-raise
    end
end
compile-only

#__ms-quoted [* | text] -> [* | text]
word __ms-quoted "'" swap string-append "'" string-append end
compile-only

#__ms-shown [* | name] -> [* | text]
# A name as its file has it.
word __ms-shown dup ".sl:" string-contains? if ".sl:" string-split list-last end __ms-quoted end
compile-only

#__ms-stack [* | s] -> [* | name]
word __ms-stack let s in s 0 == if "data" elif s 1 == if "return" else "native" end end end
compile-only

#__ms-more? [* | token] -> [* | flag]
# Something more is on the token's line.
word __ms-more?
    ct-parser-eof? if drop 0 ret end
    token-line 0 ct-parser-peek token-line ==
end
compile-only

#__ms-number? [* | token] -> [*, n | flag]
# A number, or a const that is one.
word __ms-number?
    token-lexeme 0 let s steps in
        begin
            s try-string>int if dup 0 >= ret end drop
            s ct-definition-source-by-name not if drop break end
            " " string-split let ps in
                ps 0 list-get "const" string-equal? steps 32 < and not if break end
                ps list-last string-strip s!
            end
            steps 1 + steps!
        again
    end
    0 0
end
compile-only

#__ms-bytes [* | token] -> [* | n]
# The number after the token, read.
word __ms-bytes
    let tok in
        tok __ms-more? if 0 ct-parser-peek __ms-number? if ct-parser-consume drop ret end drop end
        tok token-lexeme " needs a number of bytes" string-append "max-stack-invalid" tok __ms-fail 0
    end
end
compile-only

#__ms-limits [* | token] -> [* | limits]
# What stands after max-stack: N, or the stacks by name, `data N`, `return N`,
# `native N`: a list of three (nil: not named).
word __ms-limits
    list-new nil list-append nil list-append nil list-append 0 let tok ls n in
        tok __ms-more? if 0 ct-parser-peek __ms-number? nip else 0 end if
            tok __ms-bytes let b in list-new b list-append b list-append b list-append end ret
        end
        while tok __ms-more? if 0 ct-parser-peek token-lexeme dup "data" string-equal? over "return" string-equal? or swap "native" string-equal? or else 0 end do
            ct-parser-consume let t in
                ls t token-lexeme "data" string-equal? if 0 elif t token-lexeme "return" string-equal? if 1 else 2 end
                t __ms-bytes list-set drop
                n 1 + n!
            end
        end
        n 0 == if "max-stack needs a number of bytes (max-stack 512), or the stacks by name (max-stack data 128 native 1024)" "max-stack-invalid" tok __ms-fail end
        ls
    end
end
compile-only

#__ms-limits-text [* | limits] -> [* | text]
word __ms-limits-text
    let ls in
        ls 0 list-get nil? ls 1 list-get nil? or ls 2 list-get nil? or not if
            ls 0 list-get ls 1 list-get == ls 1 list-get ls 2 list-get == and if ls 0 list-get int>string ret end
        end
        list-new 3 for s in
            ls s list-get let n in n nil? not if s __ms-stack " " string-append n int>string string-append list-append end end
        end
        " " string-join
    end
end
compile-only

#__ms-def [* | name] -> [* | record]
# The definition the program has of the name; nil when none.
word __ms-def ct-definition-get-by-name not if drop nil end end
compile-only

# ---- What is looked at -----------------------------------------------------------

#__ms-keep-code [*, name | seen] -> [*]
# The word and those it calls: one that calls an address gets code of its own,
# so that the way to it can be said, and it can be trusted.
word __ms-keep-code
    let name seen in
        seen name map-has? if ret end
        seen name 1 map-set drop
        name __ms-def dup nil? if drop ret end
        "handle" map-get not if drop ret end
        dup ct-def-callees let h cs in
            cs list-length for i in
                cs i list-get ct-def-name let c in
                    c "qcall" string-equal? c "call" string-equal? or if h __ms-noinline end
                    c seen __ms-keep-code
                end
            end
        end
    end
end
compile-only

#__ms-noinline [* | h] -> [*]
word __ms-noinline
    dup ct-def-kind "word" string-equal? if "noinline" 1 ct-def-set-flag else drop end
end
compile-only

#__ms-trusts [*] -> [* | map]
# What is trusted, by name: a map with "limits" and "nested".
word __ms-trusts "max-stack:trusts" map-new ct-store-get-or end
compile-only

#__ms-needs [*] -> [* | list]
# The words of stack-need: [name token] each.
word __ms-needs "max-stack:needs" list-new ct-store-get-or end
compile-only

#_ms-on-checked [* | event] -> [*]
# Before the program's code is made: the words that have to have their own.
word _ms-on-checked
    drop map-new __ms-trusts dup map-keys "max-stack" ct-defs-tagged __ms-needs let seen ts names hs needs in
        names list-length for i in
            names i list-get dup __ms-def let name r in
                ts name map-get drop "token" map-get drop let tok in
                    r nil? if "trust: there is no word " name __ms-shown string-append "max-stack-invalid" tok __ms-fail end
                    name "qcall" string-equal? name "call" string-equal? or if
                        "trust: " name __ms-shown string-append " calls any address: trust the word that uses it" string-append "max-stack-invalid" tok __ms-fail
                    end
                end
                r "handle" map-get if __ms-noinline else drop end
            end
        end
        hs list-length for i in hs i list-get ct-def-name seen __ms-keep-code end
        needs list-length for i in
            needs i list-get 0 list-get let name in
                name __ms-def "handle" map-get if __ms-noinline else drop end
                name seen __ms-keep-code
            end
        end
    end
end
compile-only

#__ms-look [*, name | limits] -> [* | problem]
# The word's needs against the limits (nil: only that they are known): nil, or
# [message code].
word __ms-look
    list-new 0 let name ls broken unproved in
        2 for reg in
            name sd_text reg sd_label sd_need let need:SdNeed in
                need if
                    ls nil? not if
                        3 for s in
                            ls s list-get let n in
                                n nil? if 0 else need SdNeed.bytes.addr s 8 * + @ n > end if
                                    broken list-length if "\nand " else "but can take " end
                                    need SdNeed.bytes.addr s 8 * + @ int>string string-append " bytes of the " string-append s __ms-stack string-append " stack:\n  " string-append
                                    sd_out 2drop need s sd_say_way sd_out sd-string string-append
                                    broken swap list-append drop
                                end
                            end
                        end
                    end
                    broken list-length 0 == need.holes@ 0 != and unproved 0 == and if
                        sd_out 2drop need sd_say_holes sd_out sd-string 1 unproved!
                    end
                end
            end
            broken list-length if break end
        end
        broken list-length if
            unproved if drop end
            list-new name __ms-shown " promises max-stack " string-append ls __ms-limits-text string-append ", " string-append broken "" string-join string-append list-append
            "max-stack-broken" list-append ret
        end
        unproved if
            let holes in
                list-new
                ls nil? if "what " name __ms-shown string-append " takes of the stacks cannot be proved:" string-append
                else name __ms-shown " promises max-stack " string-append ls __ms-limits-text string-append ", which cannot be proved:" string-append end
                holes string-append list-append "max-stack-unproved" list-append
            end
            ret
        end
        nil
    end
end
compile-only

#__ms-need-data [* | needs] -> [*]
# The table stack-need's code reads: three cells a word.
word __ms-need-data
    let needs in
        "align 8\nms_needs:" ct-output-append-data
        needs list-length for i in
            needs i list-get 0 list-get sd_text 0 sd_label sd_need let need:SdNeed in
                "    dq " 3 for s in
                    s if ", " string-append end
                    # (what a thread has on its stacks before the word: its argument,
                    # the way back)
                    need if need SdNeed.bytes.addr s 8 * + @ 128 + else 0 end __ms-tool? if 262144 + end int>string string-append
                end
                ct-output-append-data
            end
        end
    end
end
compile-only

#__ms-tool? [*] -> [* | flag]
# A build whose allocations or accesses are looked at while it runs, or whose
# words can be replaced: what is put in for that is not the program's, and calls
# addresses.  (--leak-check runs the program in the compiler, where each
# :asm word is a call.)
word __ms-tool?
    "live.sl:__live_main" ct-definition-exists?
ifdef __L2_CHECK_MEMORY
    drop 1
endif
ifdef __L2_CHECK_THREADS
    drop 1
endif
ifdef __L2_ORDER_THREADS
    drop 1
endif
ifdef __L2_HEAP_PROFILE
    drop 1
endif
ifdef __L2_LEAK_CHECK
    drop 1
endif
end
compile-only

#_ms-on-emitted [* | event] -> [*]
# Every promise of the program looked at; the error is the first one's.
word _ms-on-emitted
    drop ct-program-code sd_new
    __ms-tool? if sd-give-trusts __ms-needs dup list-length if __ms-need-data else drop end sd_free ret end
    nil 0 let first more in
        sd-give-trusts
        "max-stack" ct-defs-tagged let hs in
            hs list-length for i in
                hs i list-get dup ct-tags-of "max-stack" map-get drop let h t in
                    h ct-def-name t 1 list-get __ms-look dup nil? if drop else
                        first nil? if t 0 list-get list-append first! else drop more 1 + more! end
                    end
                end
            end
        end
        __ms-needs let needs in
            needs list-length if
                needs list-length for i in
                    needs i list-get let nd in
                        nd 0 list-get dup sd_text 0 sd_label sd_need 0 == if
                            "stack-need: " over __ms-shown string-append " is not in the program: nothing calls it or takes its address" string-append
                            "max-stack-invalid" nd 1 list-get __ms-fail
                        end
                        nil __ms-look dup nil? if drop else
                            first nil? if nd 1 list-get list-append first! else drop more 1 + more! end
                        end
                    end
                end
                needs __ms-need-data
            end
        end
        sd_free
        first nil? not if
            first 0 list-get
            more 0 > if "\n  (" string-append more int>string string-append " more broken or unproved)" string-append end
            first 1 list-get first 2 list-get __ms-fail
        end
    end
end
compile-only

#__ms-look-later [*] -> [*]
# The handlers come with the first promise: without one an import costs
# nothing.
word __ms-look-later
    "max-stack:on" ct-store-get nip if ret end
    "max-stack:on" 1 ct-store-set
    "program.checked" "_ms-on-checked" nil ct-event-subscribe drop
    "program.emitted" "_ms-on-emitted" nil ct-event-subscribe drop
end
compile-only

#__ms-looked-at? [*] -> [* | flag]
word __ms-looked-at? ct-event-enabled? if ct-program-events? else 0 end end
compile-only

# ---- The words ---------------------------------------------------------------------

#_ms-max-stack [* | h] -> [*]
# max-stack N, max-stack data N return N native N
word _ms-max-stack
    ct-parser-current let h tok in
        tok __ms-limits let ls in
            __ms-looked-at? not if "max-stack: no code is looked at here (in an eval, or with --no-events)" ct-modifier-warning ret end
            h "max-stack" list-new tok list-append ls list-append ct-def-tag
            h ct-modifier-place "suffix" string-equal? if __ms-noinline else "_ms-prefixed" ct-modifier-later end
            __ms-look-later
        end
    end
end
compile-only

#_ms-prefixed [* | h] -> [*]
word _ms-prefixed __ms-noinline end
compile-only

#__ms-trust [*, event, key | value] -> [*]
# A trust noted: value for the key.
word __ms-trust
    let e key value in
        e event-payload dup "name" map-get drop swap "promise" map-get drop __ms-trusts let name tok ts in
            ts name token-lexeme map-get not if drop map-new end
            key value map-set "token" name map-set
            ts name token-lexeme rot map-set drop
            "max-stack:trusts" ts ct-store-set
        end
    end
end
compile-only

#_ms-trust-stack [* | event] -> [*]
# trust NAME max-stack N
word _ms-trust-stack
    let e in
        e event-payload "promise" map-get drop let tok in
            tok __ms-limits let ls in
                ls 0 list-get nil? ls 1 list-get nil? or ls 2 list-get nil? or if
                    "trust NAME max-stack needs one number, or all three stacks by name" "max-stack-invalid" tok __ms-fail
                end
                e "limits" ls __ms-trust
            end
        end
    end
end
compile-only

#_ms-trust-nested [* | event] -> [*]
# trust NAME max-nested N
word _ms-trust-nested
    let e in
        e event-payload "promise" map-get drop let tok in
            tok __ms-more? if 0 ct-parser-peek __ms-number? if 0 > else drop 0 end else 0 end not if
                "max-nested needs how many calls of the word are open at once" "max-stack-invalid" tok __ms-fail
            end
            e "nested" ct-parser-consume __ms-number? drop __ms-trust
        end
    end
end
compile-only

#__ms-need-word [*] -> [*]
# _ms_need_at [* | i] -> [*, data, return | native], stack-need's: the i-th
# word's.  Only in a program's build: its table comes with program.emitted.
word __ms-need-word
    __ms-looked-at? not if ret end
    `:asm _ms_need_at [* | i:int:rdi] -> [*, data:int:rax, ret:int:rcx | native:int:rdx] {
        lea rsi, [rel ms_needs]
        lea rdi, [rdi + rdi*2]
        lea rsi, [rsi + rdi*8]
        mov rax, [rsi]
        mov rcx, [rsi + 8]
        mov rdx, [rsi + 16]
    } ;` emit
end
compile-only
compile-time __ms-need-word

#_ms_need_most [* | i:int] -> [*, data_bytes:int, return_bytes:int | native_bytes:int]
# stack-need's where no code is looked at: 1 MB, 1 MB and 8 MB.
word _ms_need_most drop 1048576 1048576 8388608 end

#_ms-need-word [*] -> [* | name]
# The word that gives stack-need's numbers in this build.
word _ms-need-word __ms-looked-at? if "_ms_need_at" else "_ms_need_most" end end
compile-only

#_ms-need-index [* | token] -> [* | i]
# stack-need WORD's place in the table.
word _ms-need-index
    let tok in
        ct-event-enabled? not if "stack-need: no code is looked at here (with --no-events)" "max-stack-invalid" tok __ms-fail end
        tok token-lexeme __ms-def nil? if "stack-need: there is no word " tok token-lexeme __ms-shown string-append " above here" string-append "max-stack-invalid" tok __ms-fail end
        __ms-looked-at? not if 0 ret end
        __ms-look-later
        __ms-needs let ns in
            ns list-length for i in ns i list-get 0 list-get tok token-lexeme string-equal? if i ret end end
            "max-stack:needs" ns list-new tok token-lexeme list-append tok list-append list-append ct-store-set
            ns list-length 1 -
        end
    end
end
compile-only

#__ms-defs [*] -> [*]
word __ms-defs
    "max-stack" "_ms-max-stack" "both" nil ct-modifier-define
    "max-stack" "_ms-trust-stack" trust-kind
    "max-nested" "_ms-trust-nested" trust-kind
end
compile-only
compile-time __ms-defs

#stack-need [*] -> [*, data_bytes:int, return_bytes:int | native_bytes:int]
# stack-need WORD: how much a thread that runs WORD needs of each stack, for
# thread_spawn_sized: what WORD takes in this build, and room for its start.
macro stack-need (name) `$( $name _ms-need-index ) $( _ms-need-word )` emit ;
