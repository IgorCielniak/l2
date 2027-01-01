# tui/events - a tui.sl program's keys and resizes from an evloop.sl loop
#
#   ev_new ignore
#   tui_init drop  tui_term_size tui_screen_new
#   let loop scr in
#       loop q( loop scr | loop scr on-key ) tui_ev_attach   # te; on-key: [*, key, loop | scr]
#       ... (timers, descriptors, children on the same loop)
#       loop ev_run
#       tui_ev_detach  scr tui_screen_free  tui_end  loop ev_free
#   end
#
# tui_ev_attach watches stdin and SIGWINCH on the loop and calls the
# quotation with each key ([* | key:any] -> [*]), as tui_read_key gives them:
# TUI_KEY_RESIZE when the terminal changed size, TUI_KEY_EOF when stdin
# ended (and then no more keys), an ESC alone once 30 ms pass with
# nothing after it.  tui_ev_detach ends the watchers and frees the
# quotation.
#
# Attachment layout (40 bytes):
#   [te +  0] the loop        [te +  8] the quotation
#   [te + 16] stdin's watcher, or 0 after its end
#   [te + 24] SIGWINCH's      [te + 32] the ESC timer's, or 0

import ../stdlib.sl
import ../hma.sl
import ../lang/quot.sl
import ../evloop.sl
import ./tui.sl
import ../lang/is.sl

# Calls the quotation with each whole key queued.
[* | te:any] -> [*]
word __tui_ev_keys
    let te in
        while _tui_incomplete? not tui_pending 0 > and do
            tui_next_key dup TUI_KEY_NONE == if drop else te 8 + @ qcall end
        end
    end
end

# The ESC timer: what is queued is keys, whole or not.
[*, count:int | te:any] -> [*]
word __tui_ev_flush
    nip
    let te in
        te 32 + 0 !
        while tui_pending 0 > do
            tui_next_key dup TUI_KEY_NONE == if drop else te 8 + @ qcall end
        end
    end
end

# stdin can be read: its bytes queued, the keys given.
[*, events:any | te:any] -> [*]
word __tui_ev_input
    nip
    let te in
        _tui_read_more
        dup is? [-11 | -4] if drop ret end
        0 <= if
            te 16 + @ ev_cancel te 16 + 0 !
            TUI_KEY_EOF te 8 + @ qcall
            ret
        end
        te __tui_ev_keys
        _tui_incomplete? te 32 + @ 0 == and if
            te 32 + te @ 30 0 te &__tui_ev_flush quot curry ev_timer ignore !
        end
    end
end

[*, sig:any | te:any] -> [*]
word __tui_ev_winch nip TUI_KEY_RESIZE swap 8 + @ qcall end

# Calls q with the keys stdin gives and TUI_KEY_RESIZE for SIGWINCH, as
# the loop runs (the attachment owns q).
[*, loop:ptr | q:(key:int -> )] -> [* | te:ptr]
word tui_ev_attach
    40 halloc
    let loop q te in
        te loop !
        te 8 + q !
        te 32 + 0 !
        te 16 + loop 0 EPOLLIN te &__tui_ev_input quot curry ev_on_fd ignore !
        te 24 + loop 28 te &__tui_ev_winch quot curry ev_signal ignore !
        te
    end
end

# Ends the watchers and frees the quotation and the attachment.
[* | own te:ptr] -> [*]
word tui_ev_detach
    let te in
        te 16 + @ if te 16 + @ ev_cancel end
        te 24 + @ if te 24 + @ ev_cancel end
        te 32 + @ if te 32 + @ ev_cancel end
        te 8 + @ qfree
        te hfree
    end
end
