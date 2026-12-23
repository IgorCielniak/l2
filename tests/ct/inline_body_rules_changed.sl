# An inline word's body is read with the rewrite rules in force at its
# definition, as l2c reads it once: its uses after the rules changed copy
# what they made of it (l2s stopped: it could not read the body again).
import stdlib.sl

#ADD-TW [*] -> [*]
# A rule: tw is 2.
word ADD-TW
  "tw-rule"
  list-new "tw" list-append
  list-new "2" list-append
  ct-rewrite-add-grammar-named drop
end
immediate compile-only

#DROP-TW [*] -> [*]
# The rules gone.
word DROP-TW ct-rewrite-clear-grammar drop end
immediate compile-only

#literal [* | n] -> [*]
word literal
    ct-parser-current swap int>string token-with-lexeme
    list-new swap list-append ct-parser-inject
end compile-only

ADD-TW
inline word scale
    dup 0 < if
        "neg tw" puts tw neg *
    else
        tw *
    end
end
inline word plain 3 + end
inline word loop-tw 0 swap for tw + end end
word before 5 scale puti cr end
DROP-TW
word tw 100 end

#AT-CT [*] -> [*]
# scale run at compile time, after the change.
word AT-CT 21 scale literal end
immediate compile-only

word main
    before
    21 scale puti cr
    -4 scale puti cr
    1 plain puti cr
    3 loop-tw puti cr
    tw puti cr
    AT-CT puti cr
    0
end
