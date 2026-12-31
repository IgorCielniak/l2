# law - what the laws of a program (law.sl) do: a plugin
#
#   l2s -p law=show app.sl      a note at each place where a law was used
#   l2s -p law=cost app.sl      how often each was used, and how long that took
#   l2s -p law=off app.sl       the program without them, to compare
#
# `l2 fuzz --laws app.sl` tests them.

import ../core/core.sl
import ../lang/law.sl
import ../lang/ct_store.sl
import ../lang/effect_items.sl

[*] -> [* | ns:int:rax]
:asm _law_now {
    sub rsp, 16
    mov eax, 228
    mov edi, 1
    mov rsi, rsp
    syscall
    imul rax, [rsp], 1000000000
    add rax, [rsp + 8]
    add rsp, 16
}
;

[*, n:int, one:any | more:any] -> [* | text:any]
word _law-count let n one more in n int>string " " string-append n 1 == if one else more end string-append end end
compile-only

# program.parsed, with law=cost: uses the laws and tells about it.
[* | event:any] -> [*]
word _law-cost
    let e in
        "law.list" ct-store-has? not if ret end
        _law_now let t0 in
            e "cost" _law-use let c in
                _law_now t0 - 1000 / let us in
                    c nil? if ret end
                    c "laws" _vals-get 0 let ws all in
                        ws list-length for i in ws i list-get "uses" map-get not if drop 0 end all+! end
                        # (the round that reads the new bodies)
                        all 0 == e "round" event-payload-get drop 1 > and if ret end
                        "laws: " all "place" "places" _law-count string-append " in " string-append c "words" _vals-get "word" "words" _law-count string-append ", " string-append
                        us 1000 / int>string string-append "." string-append us 100 / 10 % int>string string-append " ms\n" string-append ewrite_buf
                        ws list-length for i in
                            ws i list-get let w in
                                "  " w "uses" map-get not if drop 0 end int>string string-append "  law " string-append w "text" _vals-get string-append "\n" string-append ewrite_buf
                            end
                        end
                    end
                end
            end
        end
    end
end
compile-only

[*] -> [*]
word plugin-init
    ct-plugin-arg dup nil? if drop "" end let mode in
        "show off cost" " " string-split mode list-contains? not if "-p law=show, -p law=cost or -p law=off" ct-diagnostic-error end
        "law.mode" mode ct-store-set
        mode "cost" string-equal? if "program.parsed" "_law-cost" nil ct-event-subscribe drop end
    end
end
compile-only
