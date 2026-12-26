# The toy frontend of the frontend_*.sl cases (tools/test_ct_frontend.py's
# CALC): plus is +, say is puti cr; the bad-* entries misbehave on purpose.
import stdlib.sl

# calc-strip-header [* | tokens] -> [* | tokens]
word calc-strip-header
  dup list-length 0 == if exit end
  dup 0 list-get token-lexeme "frontend" string-equal? 0 == if exit end
  dup list-length 2 > if
    dup 2 list-get token-line over 0 list-get token-line == if 3 else 2 end
  else 2 end
  over list-length list-slice
end
compile-only

# calc-emit [*, out | token] -> [* | out]
word calc-emit
  dup token-lexeme "plus" string-equal? if "+" token-with-lexeme list-append exit end
  dup token-lexeme "say" string-equal? if
    dup "puti" token-with-lexeme rot swap list-append
    swap "cr" token-with-lexeme list-append exit
  end
  list-append
end
compile-only

# frontend-parse [*, text | path] -> [* | tokens]
word frontend-parse
  ct-tokenizer-run calc-strip-header
  list-new swap
  dup list-length for i in
    dup i list-get rot swap calc-emit swap
  end
  drop
end
compile-only

word calc-parse frontend-parse end
compile-only

word bad-two drop drop 1 2 end
compile-only
word bad-item drop drop list-new "x" list-append end
compile-only
word bad-fail drop drop "boom" ct-parser-error end
compile-only
word bad-runtime drop drop list-new end
runtime-only
