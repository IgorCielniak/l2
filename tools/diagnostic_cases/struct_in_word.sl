# A struct in a definition: the nested-definition error at its name; its
# fields' words are made at the top level (l2c's recovery reads on there),
# so the definition's own end has nothing to close.
word main
  struct P field a 8 field b 4 end
  P.a.offset
end
