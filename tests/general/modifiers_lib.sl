import stdlib.sl
import lang/modifiers.sl

# modifiers.sl: its modifiers, and ones made by modifier-word,
# wrap-modifier and check-modifier.

modifier-word fast sets inline preserve ;

# A warning when the word's body is more than 2 tokens.
[* | h:any] -> [*]
word small-check
    ct-def-tokens syntax-length 2 > if "not small" ct-modifier-warning end
end
compile-only

word defs
    "noted" nil "\"left {name}\" puts" wrap-modifier
    "small" "small-check" check-modifier
end
compile-only
compile-time defs

[* | int] -> [* | int]
word sq dup * end hot
[* | n:int] -> [* | any]
word half 2 / end traced
[*] -> [*]
word spin 100 for end end timed
[*, a:int | b:int] -> [* | int]
word add + end leaf
[* | n:int] -> [* | m:int]
word calc sq 1 + end nosys
[*] -> [* | n:int]
word w 5 end tag owner "net" tag weight 3
[*] -> [* | n:int]
tag owner core
word v 6 end
[* | n:int] -> [* | int]
word tri 3 * end fast small
[*] -> [* | n:int]
word four 1 2 + 1 + end noted small

[*] -> [*]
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
