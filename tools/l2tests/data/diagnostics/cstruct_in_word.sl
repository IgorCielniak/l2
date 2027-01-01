# A cstruct in a definition: the nested-definition error names the cstruct,
# at its name; its words are made at the top level (the parse goes
# on there), so the definition's own end has nothing to close.
word main
  cstruct P cfield x int cfield y double end
  P.y.offset
end
