import stdlib.sl

# Compile-time code keeps a value stored in a `let` local as it is: a
# string, a list, nil (which is not 0).

[*] -> [* | value:any]
word keep-nil nil let s in s end end compile-only

[*] -> [* | value:any]
word string-then-nil "w" let s in &s nil ! s end end compile-only

[*] -> [* | value:int]
word never-written 0 0 let a b in b end end

[*] -> [*]
word ct-check
    keep-nil nil? static-assert
    string-then-nil nil? static-assert
    never-written 0 == static-assert
    "abc" let s in s "abc" string-equal? static-assert end
end compile-only
compile-time ct-check

word main 0 end
