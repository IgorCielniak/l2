# unreachable - a lint: code after a `ret`, or after a call of a word that
# does not return (`exit`, one marked noreturn)
#
#   l2s -W unreachable app.sl

import ../../core/core.sl
import ../../lang/short_circuit.sl

[* | defs:any] -> [*]
word run
    let defs in
        defs list-length for i in
            defs i list-get let h in
                h "%exit %any" ct-def-find-ops let ms in
                    ms list-length for k in
                        ms k list-get 1 list-get lands? not if
                            ms k list-get let m in h m 0 list-get m 1 list-get after end
                        end
                    end
                end
            end
        end
    end
end
compile-only

# A branch comes to the operation: the code from it on is reached.
[* | op:any] -> [* | bool]
word lands?
    "op" map-get drop let op in "label for_end match_select match_leave" " " string-split op list-find nip end
end
compile-only

# The first operation after the way out that is code written there, before
# one a branch comes to, told of.
[*, h:any, way-out:any | next:any] -> [*]
word after
    let h out next in
        h ct-def-ops next "index" map-get drop
        let ops i in
            while i ops list-length < do
                ops i list-get let op in
                    op lands? if ret end
                    op "op" map-get drop "jump" string-equal? or-if op out closing? end not if
                        "unreachable"
                        "unreachable code after '" out "op" map-get drop "ret" string-equal? if "ret" else out "data" map-get drop end
                        string-append "'" string-append
                        op ct-lint-warn ret
                    end
                end
                1 i+!
            end
        end
    end
end
compile-only

# What a block's end compiles: the leaving of a let, a try or a finally, a
# deferred body (written before the way out), or an operation at an `end`.
[*, op:any | way-out:any] -> [* | bool]
word closing?
    let op out in
        "__with_leave _try_pop _fin_none" " " string-split op "data" map-get drop list-find nip if 1 ret end
        op "file" map-has? not if 0 ret end
        out "file" map-get if op "file" map-get drop string-equal? else drop 0 end if
            op "line" map-get drop out "line" map-get drop
            let ol wl in
                ol wl < if 1 ret end
                ol wl == if op "column" map-get drop out "column" map-get drop < if 1 ret end end
            end
        end
        op ct-source-token "end" string-equal?
    end
end
compile-only

[*] -> [*]
word plugin-init "unreachable" "run" ct-lint-define end
compile-only
