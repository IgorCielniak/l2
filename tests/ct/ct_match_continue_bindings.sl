import stdlib.sl

# A `continue` (or `break`) out of a compile-time match clause leaves the
# clause: its bindings go, and the outer `$x` is the outer clause's again.

word inject-int int>string ct-parser-current swap token-with-lexeme list-new swap list-append ct-parser-inject end compile-only

word total
  match [$x:int] =>
    0 begin
      match
        [done] => break
        [$x:int] => $x token-lexeme try-string>int drop + continue
      end
    again
    $x token-lexeme try-string>int drop +
  end
  inject-int
end immediate

word main total 100 1 2 3 done puti cr 0 end
