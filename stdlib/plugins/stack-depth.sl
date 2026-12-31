# stack-depth - how much a program takes of its three stacks: what `l2
# stack-depth FILE [WORD]` prints
#
#   l2s -p stack-depth app.sl --no-artifact            main, and each word that is
#                                                      started as a thread or a task
#   l2s -p stack-depth=handler app.sl --no-artifact    that word
#
# For each stack: the bytes, the words that add the most, and the deepest way,
# each word with what it adds.  The numbers are those of this build (give it the
# -O the program has); a program that imports max_stack.sl has its trusts
# counted.  What cannot be followed is listed: the numbers are then those of
# the rest.

import ../core/core.sl
import ../lang/ct_store.sl
import ../lang/stackdepth.sl

[* | s:any] -> [* | text:any]
word _stack-name let s in s 0 == if "data  " elif s 1 == if "return" else "native" end end end
compile-only

[*, title:any | need:SdNeed] -> [*]
word _shown
    let title need:SdNeed in
        title ":" string-append puts
        3 for s in
            need SdNeed.bytes.addr s 8 * + @ let bytes in
                "  " s _stack-name string-append "  " string-append bytes int>string string-append " bytes" string-append
                sd_out 2drop
                bytes if ": " string-append need s 3 sd_say_biggest sd_out sd-string string-append end puts
                bytes if need s sd_say_way sd_out "          " -rot sd-string string-append puts end
            end
        end
        need.holes@ if
            need sd_say_holes sd_out sd-string "  and what cannot be followed:" swap string-append puts
        end
    end
end
compile-only

# The word's needs printed.
[*, name:any | title:any] -> [* | found:any]
word _named
    let name title in
        0 2 for reg in
            name sd_text reg sd_label sd_need let need:SdNeed in
                dup 0 == need 0 != and if drop title need _shown 1 end
            end
        end
    end
end
compile-only

# The word asked for gets code of its own.
[* | event:any] -> [*]
word _on-checked
    drop "stack-depth:word" ct-store-get if
        dup ct-definition-get-by-name not if
            drop "[stack-depth] there is no word '" swap string-append "'" string-append ct-parser-error ret
        end
        nip "handle" map-get if dup ct-def-kind "word" string-equal? if "noinline" 1 ct-def-set-flag else drop end else drop end
    else drop end
end
compile-only

[* | event:any] -> [*]
word _on-emitted
    drop ct-program-code sd_new sd-give-trusts
    "stack-depth:word" ct-store-get if
        dup dup _named not if
            "'" swap string-append "' has no code in this program: nothing calls it" string-append puts
        else drop end
    else
        drop "main" "main" _named drop
        # those that main and they start (the newest is the first of the list)
        0 let shown in
            begin
                sd_spawned let list in
                    0 list while dup do swap 1 + swap SdLink.next@ end drop let n in
                        n shown == if break end
                        n shown - for i in
                            list n shown - i 1 + - for SdLink.next@ end SdLink.to@ let l:SdLabel in
                                sd_out 2drop l sd_say_label sd_out sd-string " (started as a thread or a task)" string-append
                                l.name@ l.len@ sd_need _shown
                            end
                        end
                        n shown!
                    end
                end
            again
        end
    end
    sd_free
end
compile-only

[*] -> [*]
word plugin-init
    ct-plugin-arg dup nil? if drop else "stack-depth:word" swap ct-store-set end
    "program.checked" "_on-checked" nil ct-event-subscribe drop
    "program.emitted" "_on-emitted" nil ct-event-subscribe drop
end
compile-only
