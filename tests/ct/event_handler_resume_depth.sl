import stdlib/stdlib.sl

# A handler's error resumed by a compiler.error handler, seven times: each
# resume puts the compile-time state back (the call depth among it), so
# the depth limit is never reached and each event runs its handler.

word flaky drop "flaky" ct-parser-error end
word fixer drop ct-recovery-resume drop end

word setup
    "app.*" "flaky" nil ct-event-subscribe drop
    "compiler.error" "fixer" nil ct-event-subscribe drop
    "app.a" nil ct-event-emit drop "app.b" nil ct-event-emit drop "app.c" nil ct-event-emit drop
    "app.d" nil ct-event-emit drop "app.e" nil ct-event-emit drop "app.f" nil ct-event-emit drop
    "app.one" nil ct-event-emit drop
end
compile-time setup

word main 7 putu cr end
