import ../../stdlib/stdlib.sl
import ../../stdlib/regex.sl

# Patterns with no single first byte skip to a byte of the set of their possible first bytes
# (kind 4); the matches are the same as without.  Prints the pattern's start kind, then the end and
# the start of the first match (or -1).

[*, pattern:ptr, pattern_len:int, text:ptr, text_len:int | flags:int] -> [*]
word t
    let p pn tx tn fl in
        p pn fl regex_compile
        dup 56 + @ puti 32 putc
        dup tx tn regex_search if
            dup 0 regex_group puti 32 putc puti
        else
            "-1" write_buf
        end
        cr
        regex_free
    end
end

word main
    "(foo|bar|[xyz]+)baz" "........ yzbaz" 0 t       # 4: a set; end 14 start 9
    "(foo|bar|[xyz]+)baz" "nothing here" 0 t           # 4: none
    "(foo|bar|[xyz]+)baz" "a foobaz" 0 t               # 8 2
    "(foo|bar|[xyz]+)baz" "BARBAZ" REGEX_ICASE t       # 6 0 (a case-folded set)
    "[a-c]x|[0-9]y" "..9y" 0 t                         # 4 2
    "\\d+px" "width: 120px;" 0 t                       # 12 7
    "a*b" "xxaab" 0 t                                  # 5 2
    "x?" "abc" 0 t                                     # 0: matches empty at 0
    "^abc|def" "xdef" 0 t                              # 4 1
    "\\bfoo|bar" "a bar" 0 t                           # 5 2
    "." "" 0 t                                         # 0: -1
    "(?:ab|cd)+e" "xxcdabe" 0 t                        # 7 2
    0
end
