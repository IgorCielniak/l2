# lang/match_clauses - a match's clauses as lists of tokens, for the libraries that rewrite one
# (match_name.sl, match_pattern.sl).  Compile time only; nothing here is for programs.
import ../stdlib.sl
import ct_store.sl
import short_circuit.sl

# The text of the k-th token, "" outside the list.
[*, toks:any | k:int] -> [* | text:any]
word _mc-lexeme
    let toks k in
        k 0 < k toks list-length >= or if "" ret end
        toks k list-get token-lexeme
    end
end
compile-only

# The place of the first token from the k-th on that is text, or -1.
[*, toks:any, k:any | text:any] -> [* | at:int]
word _mc-find
    let toks k text in
        while k toks list-length < do
            toks k list-get token-lexeme text string-equal? if k ret end
            1 k+!
        end
        -1
    end
end
compile-only

# The clause whose `[` is token open: its pattern (a list of tokens) and the
# places of its `[`, its `]` and its `=>`; nil when it is none.
[*, toks:any | open:int] -> [* | clause:any]
word _mc-clause
    let toks open in
        toks open "]" _mc-find
        let close in
            close 0 < if nil ret end
            toks close 1 + _mc-lexeme
            dup "=>" string-equal? swap "when" string-equal? or not if nil ret end
            list-new toks open 1 + close list-slice list-append open list-append close list-append
            toks close "=>" _mc-find list-append
        end
    end
end
compile-only

# The clauses of a match: toks are its tokens after `match`, the next ones the
# parser reads.  A match inside is passed over.
[* | toks:any] -> [* | clauses:any]
word _mc-clauses
    0 list-new ct-parser-checkpoint
    let toks at out back in
        while at toks list-length < do
            toks at _mc-lexeme
            let lx in
                lx "match" string-equal? if
                    # (the parser knows its end)
                    at 1 + for ct-parser-consume drop end
                    ct-parser-collect-block drop list-length 1 + at+!
                    back ct-parser-restore drop
                elif lx "[" string-equal? if
                    toks at _mc-clause
                    let c in
                        c nil? not if out c list-append drop c 2 list-get at! end
                    end
                end
            end
            1 at+!
        end
        out
    end
end
compile-only

# The text's words added to out, each a token at the place of the token at.
[*, out:any, at:any | text:any] -> [*]
word _mc-put
    " " string-split
    let out at ws in
        ws list-length for i in out at ws i list-get token-with-lexeme list-append drop end
    end
end
compile-only

# The tokens from..to added to out.
[*, out:any, toks:any, from:any | to:any] -> [*]
word _mc-copy
    let out toks from to in
        while from to < do out toks from list-get list-append drop 1 from+! end
    end
end
compile-only

# Where the k-th clause's code ends.
[*, toks:any, cs:any | k:int] -> [* | at:int]
word _mc-stop
    let toks cs k in
        k 1 + cs list-length < if cs k 1 + list-get 1 list-get else toks list-length end
    end
end
compile-only

# Whether the definition around is compile-time code (`end immediate`, `end
# compile-only`), whose match reads tokens.  The parser is moved.
[*] -> [* | bool]
word _mc-ct?
    "word" ct-parser-collect-until drop let toks in
        # (most have neither word: one search for each)
        toks list-empty? if 0 ret end
        toks toks 0 list-get "immediate" token-with-lexeme list-contains?
        toks toks 0 list-get "compile-only" token-with-lexeme list-contains? or not if 0 ret end
        toks list-length for i in
            toks i list-get token-lexeme "end" string-equal? if
                i 1 + let k in
                    while toks k _mc-lexeme "inline" string-equal? do 1 k+! end
                    toks k _mc-lexeme dup "immediate" string-equal? swap "compile-only" string-equal? or if 1 ret end
                end
            end
        end
    end
    0
end
compile-only

# The named pattern (match_pattern.sl's match-pattern) of that name: a list of the
# value's cells, how many arguments it has and its word; nil when there is none.
[* | name:any] -> [* | pattern:any]
word _mc-pattern
    "match.pattern:" swap string-append ct-store-get not if drop nil end
end
compile-only

# Where the pattern's last alternative begins.
[* | pat:any] -> [* | at:int]
word _mc-last-alt
    let pat in
        pat list-length for i in
            pat list-length 1 - i - let k in pat k list-get token-lexeme "|" string-equal? if k 1 + ret end end
        end
        0
    end
end
compile-only
