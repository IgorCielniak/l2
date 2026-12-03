import stdlib.sl

# A remainder after the quotient of the same operands is a - q * b in the
# SSA form (-O3): constant divisors (powers of two, negative ones, others)
# and divisors known only when it runs, negative dividends, a remainder in
# a block the quotient's dominates, across a call, and one before its
# quotient (made on its own); remainders made in rax, a dividend a call
# leaves in rax; a quotient by 2^k of a value of either sign made in its own
# register (by 2: the sign bit added), the dividend kept.

#halves [*, x | y] -> [* | z]
word halves over 2 / over 16 / + * swap 32 % + end noinline

#qr10 [* | x] -> [*, q | r]
word qr10 dup 10 / swap 10 % end noinline

#qr8 [* | x] -> [*, q | r]
word qr8 dup 8 / swap 8 % end noinline

#qrm7 [* | x] -> [*, q | r]
word qrm7 dup -7 / swap -7 % end noinline

#qr [*, x | y] -> [*, q | r]
word qr 2dup / rot rot % end noinline

#later [*, x | y] -> [* | v]
word later
    2dup / dup 3 > if drop % 100 + else nip nip end
end noinline

#digits [* | n] -> [* | s]
word digits dup 10 < if else dup 10 / digits swap 10 % + end end

#rq [*, x | y] -> [*, r | q]
word rq 2dup % rot rot / end noinline

#m10 [* | x] -> [* | r]
word m10 10 % end noinline

#m8 [* | x] -> [* | r]
word m8 8 % end noinline

#id1 [* | x] -> [* | x]
word id1 1 + end noinline

#after_call [* | x] -> [* | v]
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
