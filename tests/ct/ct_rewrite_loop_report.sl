import stdlib.sl

# A rewrite loop's error reaches compiler.error's handlers (an error of no
# code: "compile-error"), its report kept: the step, the rule, the
# sequence it would make (the parser's tokens to the input's end; a run on
# a list's whole list): a run on a list here.
# tail6: the list's last six items.
word tail6 dup list-length 6 - over list-length list-slice end

word on_error
    event-payload "diagnostic" map-get drop
    list-new swap
    dup diagnostic-code rot swap list-append swap
    diagnostic-category list-append
    ct-rewrite-get-loop-reports
    dup list-length rot swap list-append swap
    0 list-get
    dup "step" map-get drop rot swap list-append swap
    dup "previous_step" map-get drop rot swap list-append swap
    dup "rule" map-get drop rot swap list-append swap
    "sequence" map-get drop tail6 list-append
    repr ct-diagnostic-warning
end on-event compiler.error

word setup
  list-new "a" list-append list-new "b" list-append "grammar" nil ct-rewrite-add drop
  list-new "b" list-append list-new "a" list-append "grammar" nil ct-rewrite-add drop
  "grammar" list-new "x" list-append "a" list-append "y" list-append 20 ct-rewrite-dry-run
end
compile-time setup

word main x a y z 0 end
word w2 2 end
