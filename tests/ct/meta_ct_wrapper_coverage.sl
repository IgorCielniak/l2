import stdlib.sl
import lang/meta.sl

word verify_meta_ct_wrapper_coverage
  "ct-parser-current" ct-def-exists? static-assert
  "ct-parser-get-pos" ct-def-exists? static-assert
  "ct-parser-remaining" ct-def-exists? static-assert
end compile-only
compile-time verify_meta_ct_wrapper_coverage

word main
  1 puti cr
end
