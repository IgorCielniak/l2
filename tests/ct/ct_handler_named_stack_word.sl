import stdlib.sl

# An event handler named after a stack word: its event runs its definition;
# the `dup` and `drop` in its body are the built-ins (no recursion).
word dup
    dup drop
    drop
end on-event custom

word fire "custom" event-new ct-event-emit-object drop end compile-only
compile-time fire

word main
    "ok" puts
    0
end
