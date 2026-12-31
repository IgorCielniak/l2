import stdlib.sl

word foo
  1 2 +
end

:asm foo_asm {
  nop
};

word ct_word_introspection_checks
  "" ct-def-names list-length 1 > static-assert

  "dup" ct-def-exists? static-assert
  "__definitely_missing_word__" ct-def-exists? 0 == static-assert

  "foo" ct-def-asm nil? static-assert
  "foo_asm" ct-def-asm
  string-length 0 > static-assert
  "__definitely_missing_word__" ct-def-find nil? static-assert

  "foo" ct-def-body
  dup list-length 3 == static-assert

  dup 0 list-get "op" map-get static-assert
  "literal" string-equal? static-assert

  dup 0 list-get "data" map-get static-assert
  1 == static-assert

  dup 2 list-get "op" map-get static-assert
  "word" string-equal? static-assert

  dup 2 list-get "data" map-get static-assert
  "+" string-equal? static-assert

  drop

  "foo_asm" ct-def-body nil? static-assert
  "__definitely_missing_word__" ct-def-find nil? static-assert
end compile-only
compile-time ct_word_introspection_checks

word main
  "ct-word-introspection-ok" puts
end
