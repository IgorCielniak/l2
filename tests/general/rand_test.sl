import stdlib.sl
import rand.sl

# xorshift64* and PCG32: PCG32's reference outputs for seed 42 on stream
# 54, xorshift64* sequences, unbiased ranges (histograms of fixed seeds),
# shuffles, random bytes and the entropy seed.

#sp [*] -> [*]
word sp 32 putc end

#histogram [*, rng, n, draws | lo] -> [*]
# Draws `draws` values in lo .. lo+n-1 and prints how often each came up.
word histogram
    with rng n draws lo in
        n @ 8 * alloc with counts in
            draws @ for
                rng @ lo @ lo @ n @ + 1 - rng_range lo @ - 8 * counts @ +
                dup @ 1 + !
            end
            0 while dup n @ < do
                dup 0 > if sp end
                counts @ over 8 * + @ puti
                1 +
            end drop cr
            counts @ n @ 8 * free
        end
    end
end

#show_cells [*, addr | n] -> [*]
word show_cells
    with a n in
        0 while dup n @ < do
            dup 0 > if sp end
            a @ over 8 * + @ puti
            1 +
        end drop cr
    end
end

word main
    RNG_SIZE alloc RNG_SIZE alloc with r q in
        r @ 42 54 pcg32_init drop
        6 for r @ pcg32_next putu r@ 1 > if sp end end cr

        q @ 42 xs64_init drop
        4 for q @ xs64_next putu r@ 1 > if sp end end cr
        q @ 0 xs64_init xs64_next putu cr
        r @ 42 54 pcg32_init rng_next putu cr

        # dice and a 0..9 histogram: close to flat
        q @ 7 xs64_init 6 6000 1 histogram
        r @ 7 1 pcg32_init 10 10000 0 histogram

        q @ 99 xs64_init drop
        10 for q @ -5 5 rng_range puti r@ 1 > if sp end end cr
        q @ 0 rng_below puti cr                       # any cell
        q @ 9223372036854775807 12346 + rng_below putu cr
        q @ 1 rng_below puti cr                       # always 0

        # shuffles: permutations of 0..9 and 1..20
        80 alloc with a in
            0 while dup 10 < do a @ over 8 * + over ! 1 + end drop
            q @ 2024 xs64_init a @ 10 rng_shuffle
            a @ 10 show_cells
            a @ 80 free
        end
        160 alloc with a in
            0 while dup 20 < do a @ over 8 * + over 1 + ! 1 + end drop
            r @ 2024 3 pcg32_init a @ 20 rng_shuffle
            a @ 20 show_cells
            a @ 160 free
        end
        16 alloc with a in
            a @ 7 !
            q @ a @ 1 rng_shuffle q @ a @ 0 rng_shuffle   # nothing to do
            a @ @ puti cr
            a @ 16 free
        end

        32 alloc with b in
            q @ 5 xs64_init b @ 11 rng_bytes
            0 while dup 11 < do dup 0 > if sp end b @ over + c@ puti 1 + end drop cr
            b @ 11 + c@ puti cr                          # untouched
            b @ 32 free
        end

        rng_entropy rng_entropy != puti cr
        q @ rng_entropy xs64_init 100 rng_below 100 < puti cr
        q @ 5 3 rng_range dup 3 >= swap 5 <= and puti cr     # bounds swapped: 3 .. 5

        r @ RNG_SIZE free q @ RNG_SIZE free
    end
    0
end
