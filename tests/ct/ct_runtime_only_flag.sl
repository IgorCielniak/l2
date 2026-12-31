import stdlib.sl

# runtime-only, declared or set by compile-time code, is what introspection
# reports; handles compare equal by identity
word a 1 end runtime-only
word b 2 end
word c 3 end

word q
  "a" "runtime-only" ct-def-flag? static-assert
  "b" "runtime-only" ct-def-flag? 0 == static-assert
  "c" "runtime-only" 1 ct-def-set-flag
  "c" "runtime-only" ct-def-flag? static-assert
  "b" ct-def-find
  "b" ct-def-find == static-assert
  "b" ct-def-find
  "a" ct-def-find != static-assert
end compile-only
compile-time q

word main b puti cr 0 end
