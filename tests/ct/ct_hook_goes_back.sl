import stdlib.sl

# A token hook that reads on and goes back, and a second hook made later: the
# bodies read so far, an import's too, are compiled then, with the first one run
# on them again.

#at-match [* | token] -> [* | handled]
word at-match
    drop ct-parser-checkpoint
    let back in
        ct-parser-collect-block 2drop
        back ct-parser-restore drop
    end
    0
end
compile-only
word at-nothing drop 0 end compile-only

word hook-on
    "one" ct-lang-create drop
    "one" "at-match" ct-lang-add-token-hook list-new "match" list-append ct-lang-set-token-hook-words drop
    "one" ct-lang-activate drop
end
compile-only
compile-time hook-on

word mine match [1] => 5 [_] => 6 end end
import errno.sl
word second-on "one" "at-nothing" ct-lang-add-token-hook drop end compile-only
compile-time second-on

word main 1 mine puti cr 2 strerror puts 0 end
