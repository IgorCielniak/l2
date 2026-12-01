; The body of an :asm definition is NASM.
((asm_body) @injection.content
  (#set! injection.language "nasm"))

((comment) @injection.content
  (#set! injection.language "comment"))
