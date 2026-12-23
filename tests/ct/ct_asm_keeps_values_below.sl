import stdlib.sl

# An :asm word run at compile time (`and`, `or`, `band`, `neg`, `max`, ...)
# leaves the values below its operands as they were: a string stays a
# string, nil stays nil, a list stays a list.

word check
  "s" 1 0 and 0 == static-assert "s" string-equal? static-assert
  "s" 0 2 or 1 == static-assert "s" string-equal? static-assert
  "s" 6 3 band 2 == static-assert "s" string-equal? static-assert
  "s" 5 neg -5 == static-assert "s" string-equal? static-assert
  "s" 1 2 max 2 == static-assert "s" string-equal? static-assert
  "s" 1 2 shl 4 == static-assert "s" string-equal? static-assert
  "s" 1 2 u< static-assert "s" string-equal? static-assert
  "a" "b" 1 1 and drop "b" string-equal? static-assert "a" string-equal? static-assert
  nil 1 1 and drop nil? static-assert
  list-new 7 list-append "s" 1 1 and drop "s" string-equal? static-assert
  list-length 1 == static-assert
end compile-only
compile-time check

word main "ok" puts 0 end
