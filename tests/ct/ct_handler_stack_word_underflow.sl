import stdlib.sl

# In a handler named after a stack word, that word is the built-in: given
# an empty stack, it underflows.
word dup
    drop dup
end on-event custom

word fire "custom" event-new ct-event-emit-object drop end
compile-time fire

word main 0 end
