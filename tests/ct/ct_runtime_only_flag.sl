import stdlib.sl

# runtime-only, declared or set by compile-time code, is what introspection
# reports; handles compare equal by identity
word a 1 end runtime-only
word b 2 end
word c 3 end

word q
  "a" ct-definition-get-by-name drop "runtime-only?" map-get drop static-assert
  "b" ct-definition-get-by-name drop "runtime-only?" map-get drop 0 == static-assert
  "c" map-new "runtime-only" 1 map-set ct-definition-set-flags-by-name static-assert
  "c" ct-definition-get-by-name drop "runtime-only?" map-get drop static-assert
  "b" ct-definition-candidates 0 list-get "handle" map-get drop
  "b" ct-definition-candidates 0 list-get "handle" map-get drop == static-assert
  "b" ct-definition-candidates 0 list-get "handle" map-get drop
  "a" ct-definition-candidates 0 list-get "handle" map-get drop != static-assert
end compile-only
compile-time q

word main b puti cr 0 end
