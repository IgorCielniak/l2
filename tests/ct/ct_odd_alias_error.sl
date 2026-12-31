# An import's name after as is written before each name of the file: one a
# rule gives that no source could have is refused.
import stdlib.sl
word setup
    list-new "take" list-append
    list-new "import" list-append "ct_parser_counts.sl" list-append "as" list-append "o\"d" list-append
    "grammar" nil ct-rewrite-add drop
end compile-only
compile-time setup
take
word main 0 end
