# The places of a file's tokens asked for from its last to its first, and
# again from the first: each is where the token is, in code points, however
# far the places asked for before are (lines of several hundred bytes, some
# of several bytes a character, between them).
import stdlib.sl
import ct_store.sl

#here [*] -> [*]
# Its own token noted.
word here
    ct-parser-current
    "here" list-new ct-store-get-or swap list-append
    "here" swap ct-store-set
end immediate compile-only

#place [* | token] -> [* | n:int]
# line * 1000 + column, checked against the token's own.
word place
    dup token-origin
    dup source-origin-start-line 1000 * over source-origin-start-column +
    over source-origin-end 2 pick source-origin-start - 4 == static-assert
    nip
    over token-line 1000 * 2 pick token-column + over == static-assert
    nip
end compile-only

word marked
    here  # plain text plain text plain text plain text plain text plain text 
    # é
    "漢字ö" 2drop here
    here  # größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 
    # ééééééééééééééééééééééééééééééééééééééééé
    here  # plain text plain text plain text plain text plain text plain text plain text plain text plain text plain text plain text plain text plain text plain text 
    # ééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééé
    here  # größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 
    # ééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééé
    "漢字ö" 2drop here
    here  # plain text plain text plain text plain text plain text plain text plain text plain text plain text plain text plain text plain text plain text plain text plain text plain text plain text plain text plain text plain text plain text plain text 
    # ééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééé
    here  # größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 
    # ééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééé
    here  # plain text plain text plain text plain text plain text plain text plain text plain text plain text plain text plain text plain text plain text plain text plain text plain text plain text plain text plain text plain text plain text plain text plain text plain text plain text plain text plain text plain text plain text plain text 
    # ééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééé
    "漢字ö" 2drop here
    here  # größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 größe öß 漢字 
    # ééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééé
end

#places [*] -> [* | list]
# The places of the tokens noted, asked for from the last back; then the
# first's again.
word places
    "here" ct-store-get drop
    list-new over list-length
    for over r@ 1 - list-get place list-append end
    over 0 list-get place list-append
    nip
end compile-only

word ct-check
    places repr
    "[45005,44017,42005,40005,38005,37017,35005,33005,31005,30017,28005,28005]" string-equal? static-assert
end compile-only
compile-time ct-check

word main marked "ok" puts 0 end
