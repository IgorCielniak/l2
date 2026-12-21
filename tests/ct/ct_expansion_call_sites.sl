import stdlib.sl

# The call sites of expansions, in order down the file, and the place of
# a macro's body (before them): each line and column as the text has it.
word site
    0 ct-parser-peek token-expansion-chain list-last
    dup expansion-frame-call-site list-new swap
    dup source-origin-start-line swap >r list-append r>
    source-origin-start-column list-append
    swap "definition-origin" map-get drop
    dup source-origin-start-line swap >r list-append r>
    source-origin-start-column list-append
    repr puts
end
immediate compile-only

macro m1
  `site 0 drop` emit
;

word filler 1 drop end
word user
    m1 m1   m1
  m1
        m1 m1
    filler m1
end
word main
    m1 user 0
end
