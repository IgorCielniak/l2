import stdlib.sl
import tz.sl

# The offsets of five rules (weeks 1 to 5, summers over the new year, a change in February and
# one in December) at times from 1336 to 4821: the hash the first tz_offset gave.
word main
    "EST5EDT,M3.2.0,M11.1.0" tz_parse "CET-1CEST,M3.5.0,M10.5.0/3" tz_parse "AAA3BBB,M2.5.6/1,M12.5.3" tz_parse
    "AAA-10BBB,M10.1.0,M4.4.1/3" tz_parse "AAA3BBB,M1.5.2,M2.5.1" tz_parse
    let a b c d e in
        0 -20000000000 let h t in
            while t 90000000000 < do
                h 31 * a t tz_offset + 31 * b t tz_offset + 31 * c t tz_offset + 31 * d t tz_offset + 31 * e t tz_offset + h!
                t 391190 + t!
            end
            h puti cr
        end
        a tz_free b tz_free c tz_free d tz_free e tz_free
    end
    0
end
wrapping
