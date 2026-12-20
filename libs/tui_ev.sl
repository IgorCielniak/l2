# tui_ev - a tui.sl program's keys and resizes from an evloop.sl loop
#
#   ev_new
#   tui_init drop  tui_term_size tui_screen_new
#   with loop scr in
#       loop @ q( loop scr | on-key ) tui_ev_attach     # te
#       ... (timers, descriptors, children on the same loop)
#       loop @ ev_run
#       tui_ev_detach  scr @ tui_screen_free  tui_end  loop @ ev_free
#   end
#
# tui_ev_attach watches stdin and SIGWINCH on the loop and calls the
# quotation with each key ([* | key] -> [*]), as tui_read_key gives them:
# TUI_KEY_RESIZE when the terminal changed size, TUI_KEY_EOF when stdin
# ended (and then no more keys), an ESC alone once 30 ms pass with
# nothing after it.  tui_ev_detach ends the watchers and frees the
# quotation.
#
# Attachment layout (40 bytes):
#   [te +  0] the loop        [te +  8] the quotation
#   [te + 16] stdin's watcher, or 0 after its end
#   [te + 24] SIGWINCH's      [te + 32] the ESC timer's, or 0

import stdlib.sl
import hma.sl
import quot.sl
import evloop.sl
import ./tui.sl

#__tui_ev_keys [* | te] -> [*]
# Calls the quotation with each whole key queued.
word __tui_ev_keys
    with te in
        while __tui_incomplete? not tui_pending 0 > and do
            tui_next_key dup TUI_KEY_NONE == if drop else te @ 8 + @ qcall end
        end
    end
end

#__tui_ev_flush [*, count | te] -> [*]
# The ESC timer: what is queued is keys, whole or not.
word __tui_ev_flush
    nip
    with te in
        te @ 32 + 0 !
        while tui_pending 0 > do
            tui_next_key dup TUI_KEY_NONE == if drop else te @ 8 + @ qcall end
        end
    end
end

#__tui_ev_input [*, events | te] -> [*]
# stdin can be read: its bytes queued, the keys given.
word __tui_ev_input
    nip
    with te in
        __tui_read_more
        dup -11 == over -4 == or if drop ret end
        0 <= if
            te @ 16 + @ ev_cancel te @ 16 + 0 !
            TUI_KEY_EOF te @ 8 + @ qcall
            ret
        end
        te @ __tui_ev_keys
        __tui_incomplete? te @ 32 + @ 0 == and if
            te @ 32 + te @ @ 30 0 te @ &__tui_ev_flush quot curry ev_timer !
        end
    end
end

#__tui_ev_winch [*, sig | te] -> [*]
word __tui_ev_winch nip TUI_KEY_RESIZE swap 8 + @ qcall end

#tui_ev_attach [*, loop | q] -> [* | te]
# Calls q with the keys stdin gives and TUI_KEY_RESIZE for SIGWINCH, as
# the loop runs (the attachment owns q).
word tui_ev_attach
    40 halloc
    with loop q te in
        te @ loop @ !
        te @ 8 + q @ !
        te @ 32 + 0 !
        te @ 16 + loop @ 0 EPOLLIN te @ &__tui_ev_input quot curry ev_on_fd !
        te @ 24 + loop @ 28 te @ &__tui_ev_winch quot curry ev_signal !
        te @
    end
end

#tui_ev_detach [* | te] -> [*]
# Ends the watchers and frees the quotation and the attachment.
word tui_ev_detach
    with te in
        te @ 16 + @ if te @ 16 + @ ev_cancel end
        te @ 24 + @ ev_cancel
        te @ 32 + @ if te @ 32 + @ ev_cancel end
        te @ 8 + @ qfree
        te @ hfree
    end
end
