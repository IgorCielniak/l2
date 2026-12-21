import stdlib.sl

# Source-cursor-read at the end of the source: the error names the cursor's place.
word w1
  "a\nbc" "x" source-cursor-new 4 source-cursor-set-pos source-cursor-read
end compile-only
compile-time w1
word main 0 end
