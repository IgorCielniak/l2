import stdlib.sl

# Compile-time code keeps a value stored in a `let` local as it is: a
# string, a list, nil (which is not 0).

#keep-nil [*] -> [* | value]
word keep-nil nil let s in s end end compile-only

#string-then-nil [*] -> [* | value]
word string-then-nil "w" let s in &s nil ! s end end compile-only

#never-written [*] -> [* | value]
word never-written 0 0 let a b in b end end

#ct-check [*] -> [*]
word ct-check
    keep-nil nil? static-assert
    string-then-nil nil? static-assert
    never-written 0 == static-assert
    "abc" let s in s "abc" string-equal? static-assert end
end compile-only
compile-time ct-check

word main 0 end
