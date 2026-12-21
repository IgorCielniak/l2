import stdlib.sl

# ct-parser-inject takes a list of tokens: another value is an error that
# names its index and kind.
word probe
    list-new 0 ct-parser-peek list-append 5 list-append ct-parser-inject
end
immediate compile-only
word main probe 0 end
