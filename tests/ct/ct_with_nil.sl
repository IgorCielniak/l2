import stdlib.sl

# Compile-time code keeps a value stored in a `with` local as it is: a
# string, a list, nil (nil read back as 0 in l2c).

#keep-nil [*] -> [* | value]
word keep-nil nil with s in s @ end end compile-only

#string-then-nil [*] -> [* | value]
word string-then-nil "w" with s in s nil ! s @ end end compile-only

#never-written [*] -> [* | value]
word never-written 0 0 with a b in b @ end end

#ct-check [*] -> [*]
word ct-check
    keep-nil nil? static-assert
    string-then-nil nil? static-assert
    never-written 0 == static-assert
    "abc" with s in s @ "abc" string-equal? static-assert end
end compile-only
compile-time ct-check

word main 0 end
