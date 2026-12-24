import stdlib.sl

# The tokens left (ct-parser-remaining) are the ones there are to read
# (ct-parser-tail), however often and wherever they are counted: after
# tokens read, a position moved to and back, text put in, and a quotation
# (as many tokens as are in it).
word as-counted
  token-lexeme
  dup "`a b`" string-equal? if drop 4 ret end
  "`a b a`" string-equal? if 5 else 1 end
end compile-only

word agree
  0 ct-parser-tail
  begin
    dup list-length 0 == if drop break end
    list-pop drop as-counted swap >r + r>
  again
  ct-parser-remaining == static-assert
end compile-only

word counts
  agree agree
  ct-parser-remaining
  ct-parser-consume drop agree ct-parser-consume drop agree
  ct-parser-remaining - 2 == static-assert
  ct-parser-get-pos ct-parser-remaining + ct-parser-set-pos agree
  ct-parser-set-pos drop agree
  # (forward, and back)
  ct-parser-get-pos 3 + ct-parser-set-pos agree
  0 ct-parser-peek token-lexeme "fourth" string-equal? static-assert
  ct-parser-set-pos drop agree
  0 ct-parser-peek token-lexeme "first" string-equal? static-assert
end immediate

word puts-in
  ct-parser-remaining
  list-new ct-parser-current "1" token-with-lexeme list-append
  ct-parser-current "drop" token-with-lexeme list-append ct-parser-inject
  agree
  ct-parser-remaining swap - 2 == static-assert
end immediate

word passed-over "done" ct-parser-collect-until static-assert drop end immediate

word x end word y end word first end word second end word third end word fourth end word a end word b end

word one puts-in counts x y first second third fourth end
word two counts x y first second third fourth
  passed-over `a b` "a string" `a b a` 'c' done
end
word main 0 end
word three counts x y first second third fourth a b a b a b a b a b end

word four puts-in counts x y first second third fourth puts-in end
