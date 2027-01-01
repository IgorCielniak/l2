# A struct in a macro's body of code: as in a definition, the
# nested-definition error at its name.
macro make-point ()
  struct Point field x end
;
word main 0 end
