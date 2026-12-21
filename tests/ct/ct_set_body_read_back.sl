import stdlib.sl

# A body set from compile-time code is the one ct-definition-body reads
# back at once, and the definition keeps its source.
word w1 1 2 + end
word reset
  "w1" `5 6 *` ct-definition-set-body-by-name static-assert
  "w1" ct-definition-body-by-name static-assert
  0 list-get "data" map-get drop 5 == static-assert
  "w1" ct-definition-source-by-name static-assert
  "word w1 1 2 + end" string-equal? static-assert
  w1 30 == static-assert
end
compile-time reset

word main w1 puti cr 0 end
