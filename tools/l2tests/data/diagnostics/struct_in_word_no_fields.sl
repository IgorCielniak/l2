# A struct with no fields in a definition: after the nested-definition
# error the definition is skipped to its end in column 0.
word main
  struct P end
  0
end
word other 1 end
end
