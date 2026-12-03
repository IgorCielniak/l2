import stdlib.sl

# A handler that leaves a value fails its dispatch: the error is reported
# once, at the code that published the event.
word h end on-event custom

word fire "custom" event-new ct-event-emit-object drop end
compile-time fire

word main 0 end
