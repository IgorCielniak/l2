# A match clause's template keeps its string literals as they are: "c\\d"
# is fine, the \` in "x\`y" is no escape a string takes.
import stdlib.sl
macro e1
  match
    [go] => `"c\\d" puts cr "x\`y" puts cr` emit
  end
;
word main e1 go 0 end
