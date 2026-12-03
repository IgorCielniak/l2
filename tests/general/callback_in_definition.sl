import stdlib.sl

# A callback declaration where a definition is still open (its `end` left
# out) is refused: callbacks are top-level forms.
word weigh 2 *
callback long weigh(long a)

word main 0 end
