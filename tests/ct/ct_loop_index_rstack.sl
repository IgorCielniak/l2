import stdlib.sl

# the name of a compile-time for loop is the loop's index with values >r put
# above it on the return stack.

word ct-check
    list-new 3 for i in 5 >r i list-append 7 >r i list-append rdrop rdrop end
    repr "[0,0,1,1,2,2]" string-equal? static-assert
    list-new 2 for i in 9 >r 2 for i in i list-append end i list-append rdrop end
    repr "[0,1,0,0,1,1]" string-equal? static-assert
end compile-only
compile-time ct-check

word main "ok" puts 0 end
