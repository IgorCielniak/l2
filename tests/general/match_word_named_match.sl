import stdlib.sl

# A word named `match` is an error: it does not replace the keyword (only a
# registered control override does), `match` still opens a match.
word match 5 end
word main match puti cr 0 end
