import stdlib.sl

# Source origins: LF, CRLF and a lone CR each end a line, and a CR is no
# column; a token-slice of a token the tokenizer read is placed at its
# code points.

# (origin -> text)
# start, end, start line and column, end line and column, as a list's text.
word so
    list-new swap
    dup source-origin-start swap >r list-append r>
    dup source-origin-end swap >r list-append r>
    dup source-origin-start-line swap >r list-append r>
    dup source-origin-start-column swap >r list-append r>
    dup source-origin-end-line swap >r list-append r>
    source-origin-end-column list-append repr
end compile-only

word ct-check
    "x\ryz\r\nwv" "<t>" ct-tokenizer-run
    dup 1 list-get token-origin so "[2,4,2,1,2,3]" string-equal? static-assert
    2 list-get token-origin so "[6,8,3,1,3,3]" string-equal? static-assert
    "hello world" "<t>" ct-tokenizer-run 1 list-get 1 3 token-slice
    dup token-lexeme "or" string-equal? static-assert
    token-origin so "[7,9,1,8,1,10]" string-equal? static-assert
    "größe x" "<t>" ct-tokenizer-run 0 list-get 2 4 token-slice
    dup token-lexeme "öß" string-equal? static-assert
    dup token-column 3 == static-assert
    token-origin so "[2,4,1,3,1,5]" string-equal? static-assert
end compile-only
compile-time ct-check

word main "ok" puts 0 end
