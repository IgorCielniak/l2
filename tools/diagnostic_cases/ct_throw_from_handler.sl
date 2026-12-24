# A throw in an event handler, the try around the code that sent the event.
import stdlib.sl
import except.sl

word handler drop 4 throw end
compile-only

word sending
    "my.event" "handler" nil ct-event-subscribe drop
    try "my.event" map-new ct-event-emit drop catch drop end
end
compile-only
compile-time sending

word main 0 end
