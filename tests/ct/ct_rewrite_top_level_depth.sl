import stdlib.sl

# The input's last token came from a rewrite: the top-level form's error
# notes its expansion depth.
word setup
  list-new "zz" list-append list-new "@@" list-append "grammar" nil ct-rewrite-add drop
end
compile-time setup

zz
