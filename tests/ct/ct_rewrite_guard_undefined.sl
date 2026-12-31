import stdlib.sl

# A guard that names no word: the error names the guard.
word setup
  list-new "zz" list-append list-new "1" list-append "grammar" nil ct-rewrite-add
  "no-such-guard" ct-rewrite-rule-set-guard drop
end
compile-time setup

word main zz 0 end
