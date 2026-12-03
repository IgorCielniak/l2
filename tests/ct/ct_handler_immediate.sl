import stdlib.sl

# An immediate word is no event handler: its dispatch fails, with the
# subscription's note.
word h drop end on-event custom
immediate

word fire "custom" event-new ct-event-emit-object drop end
compile-time fire

word main 0 end
