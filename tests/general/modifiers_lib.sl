import stdlib.sl
import modifiers.sl

# modifiers.sl: its modifiers, and ones made by flags-modifier,
# wrap-modifier and check-modifier.

#small-check [* | h] -> [*]
# A warning when the word's body is more than 2 tokens.
word small-check
    ct-def-tokens syntax-length 2 > if "not small" ct-modifier-warning end
end
compile-only

word defs
    "fast" "inline preserve" flags-modifier
    "noted" nil "\"left {name}\" puts" wrap-modifier
    "small" "small-check" check-modifier
end
compile-only
compile-time defs

#sq [* | x] -> [* | x*x]
word sq dup * end hot
#half [* | n] -> [* | n/2]
word half 2 / end traced
#spin [*] -> [*]
word spin 100 for end end timed
#add [*, a | b] -> [* | a+b]
word add + end leaf
#calc [* | n] -> [* | m]
word calc sq 1 + end nosys
#w [*] -> [* | n]
word w 5 end tag owner "net" tag weight 3
tag owner core
#v [*] -> [* | n]
word v 6 end
#tri [* | n] -> [* | 3n]
word tri 3 * end fast small
#four [*] -> [* | n]
word four 1 2 + 1 + end noted small

#show-tags [*] -> [*]
word show-tags
    "owner" ct-defs-tagged
    let hs in
        hs list-length for
            hs hs list-length r@ - list-get
            let h in
                h ct-def-name ": " string-append h ct-tags-of "owner" map-get drop string-append
                ct-diagnostic-note
            end
        end
    end
    "w" ct-definition-get-by-name drop "handle" map-get drop ct-tags-of "weight" map-get drop
    3 == if "weight is the integer 3" ct-diagnostic-note end
    "tri" ct-definition-get-by-name drop dup "inline?" map-get drop swap "preserve?" map-get drop and
    if "tri is inline and kept" ct-diagnostic-note end
end
compile-only
compile-time show-tags

word main
    7 sq puti cr
    10 half puti cr
    spin
    1 2 add puti cr
    4 calc puti cr
    w v + puti cr
    5 tri puti cr
    four puti cr
    0
end
