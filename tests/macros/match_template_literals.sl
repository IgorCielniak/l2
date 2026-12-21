import stdlib.sl

# A match clause's template keeps its string and character literals as
# they are: "c\\d" is c\d, "$x" and "$(x)" no splice, '\\' one backslash;
# $x outside them is the capture.
macro show
    match
        [$x] => `"c\\d" puts cr "$x $(x)" puts cr '\\' putc cr $x puti cr` emit
    end
;

word main
    show 7
    0
end
