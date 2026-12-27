import stdlib.sl

# A remainder after the quotient of the same operands is a - q * b in the
# SSA form (-O3): constant divisors (powers of two, negative ones, others)
# and divisors known only when it runs, negative dividends, a remainder in
# a block the quotient's dominates, across a call, and one before its
# quotient (made on its own); remainders made in rax, a dividend a call
# leaves in rax; a quotient by 2^k of a value of either sign made in its own
# register (by 2: the sign bit added), the dividend kept.

[*, int | y:int] -> [* | z:int]
word halves over 2 / over 16 / + * swap 32 % + end noinline

[* | int] -> [*, q:int | r:int]
word qr10 dup 10 / swap 10 % end noinline

[* | int] -> [*, q:int | r:int]
word qr8 dup 8 / swap 8 % end noinline

[* | int] -> [*, q:int | r:int]
word qrm7 dup -7 / swap -7 % end noinline

[*, int | y:int] -> [*, q:int | r:int]
word qr 2dup / rot rot % end noinline

[*, int | y:int] -> [* | v:int]
word later
    2dup / dup 3 > if drop % 100 + else nip nip end
end noinline

[* | n:int] -> [* | s:any]
word digits dup 10 < if else dup 10 / digits swap 10 % + end end

[*, int | y:int] -> [*, r:int | q:int]
word rq 2dup % rot rot / end noinline

[* | int] -> [* | r:int]
word m10 10 % end noinline

[* | int] -> [* | r:int]
word m8 8 % end noinline

[* | int] -> [* | int]
word id1 1 + end noinline

[* | int] -> [* | v:int]
word after_call id1 7 / id1 6 % end noinline

word main
    1234 qr10 puti 32 putc puti 32 putc -1234 qr10 puti 32 putc puti cr
    29 qr8 puti 32 putc puti 32 putc -29 qr8 puti 32 putc puti cr
    50 qrm7 puti 32 putc puti 32 putc -50 qrm7 puti 32 putc puti cr
    47 5 qr puti 32 putc puti 32 putc -47 5 qr puti 32 putc puti 32 putc 47 -5 qr puti 32 putc puti cr
    47 5 later puti 32 putc 12 5 later puti 32 putc -47 3 later puti cr
    987654321 digits puti 32 putc 7 digits puti cr
    -1234 m10 puti 32 putc 1234 m10 puti 32 putc -29 m8 puti 32 putc 29 m8 puti 32 putc -100 after_call puti 32 putc 100 after_call puti cr
    47 5 rq puti 32 putc puti 32 putc -47 -5 rq puti 32 putc puti cr
    -33 5 halves puti 32 putc 33 -5 halves puti 32 putc -9223372036854775808 -1 halves puti 32 putc 7 7 halves puti cr
    0
end
