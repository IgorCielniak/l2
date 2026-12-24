# metaprogram - a program that follows its own compilation in one loop
#
#   import metaprogram.sl
#
#   word my-build
#       while compiler-next-message do          # the event's map
#           let e in
#               e event-name "program.checked" string-equal? if check-names end
#               e event-name "program.built" string-equal? if
#                   e "artifact" event-payload-get drop " is ready" string-append puts
#               end
#           end
#       end
#       "the compile is over" puts
#   end compile-only
#
#   compiler-loop my-build
#
# compiler-loop NAME runs the word at once, up to its first
# compiler-next-message, and goes on in it at each program.* event of the
# compile (program.parsed, program.checked, program.emitted,
# program.built): what the word does between two messages is done in that
# event's handler (so source is added after a program.parsed only).  It has
# its own stacks: its locals and what it has on the stack stay between the
# messages.  After the compile's last event compiler-next-message gives 0
# and the word ends; one that returns before is not run again.  A compile
# that fails does not go on in it.  Several loops run in the order they were
# started.

import stdlib.sl
import gen.sl
import ct_store.sl

#compiler-next-message [*] -> [*, map | 1] || [* | 0]
# In a compiler-loop's word: waits for the compile's next program.* event
# (the map a handler gets: event, timestamp_ns, payload), 0 when there is
# no other.
word compiler-next-message
    1 gen_yield
    ct-event-current
    # (after the last event: run once more, told so)
    "metaprogram.over" 0 ct-store-get-or if drop 0 else 1 end
end compile-only

#__mp-resume [* | gen] -> [* | flag]
# The loop's word run to its next compiler-next-message: 0, it returned.
word __mp-resume gen_next nip end compile-only

#_mp-on-event [* | event] -> [*]
# Every loop goes on with the event; after the last one, once more.
word _mp-on-event
    event-payload "last" map-get not if drop 0 end
    let last in
        "metaprogram.loops" list-new ct-store-get-or list-new
        let loops live in
            loops list-length for i in
                loops i list-get
                let g in
                    g __mp-resume
                    dup if last if "metaprogram.over" 1 ct-store-set drop g __mp-resume drop 0 "metaprogram.over" 0 ct-store-set end end
                    if live g list-append drop else g gen_free end
                end
            end
            "metaprogram.loops" live ct-store-set
        end
    end
end compile-only

#_mp-begin [* | fn] -> [*]
# A loop of the word at that address: run to its first
# compiler-next-message, its handler subscribed with the first loop.
word _mp-begin
    "metaprogram.loops" ct-store-has? not if
        "metaprogram.loops" list-new ct-store-set
        "program.*" "_mp-on-event" nil ct-event-subscribe drop
    end
    gen_new
    let g in
        g __mp-resume if
            "metaprogram.loops" dup list-new ct-store-get-or g list-append ct-store-set
        else g gen_free end
    end
end compile-only

#__mp-syntax [*, template | text] -> [* | syntax]
# The text's tokens, each where the template token is.
word __mp-syntax
    "<metaprogram.sl>" ct-tokenizer-run list-new
    let t toks out in
        toks list-length for k in
            out t toks k list-get token-lexeme token-with-lexeme list-append drop
        end
        out list>syntax
    end
end compile-only

# compiler-loop NAME
# Starts the word NAME (compile-only, [*] -> [*]) as a loop over the
# compile's events (see the top of the file).
word compiler-loop
    ct-parser-consume
    let t in
        t token-lexeme
        let name in
            t "word _mp-go-" name string-append " &" string-append name string-append
            " _mp-begin end compile-only compile-time _mp-go-" string-append name string-append __mp-syntax emit
        end
    end
end immediate compile-only
