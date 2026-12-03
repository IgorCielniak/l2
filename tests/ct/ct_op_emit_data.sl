import stdlib.sl

# ct-op-emit checks its data: a label op names its label.
word bad-label "label" nil ct-op-emit end
compile-time bad-label

word main 0 end
