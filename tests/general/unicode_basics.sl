import stdlib.sl
import unicode.sl
word main
    0x4E2D uc_width puti cr
    0x0301 uc_width puti cr
    65 uc_width puti cr
    0 uc_width puti cr
    0x1F600 uc_width puti cr
    "é!" grapheme_count puti cr
    "日本" str_width puti cr
    0xC9 uc_lower 0xE9 == puti cr
    0x3B1 uc_upper 0x391 == puti cr
    "ÉCOLE" utf8_lower 2dup puts str_free
    "Straße" "STRASSE" utf8_eq_ci puti cr
    "Ωmega" "ωMEGA" utf8_eq_ci puti cr
    "🇵🇱🇩🇪" grapheme_count puti cr
    "🇵🇱🇩🇪" str_width puti cr
    "👨‍👩‍👧" grapheme_count puti cr
    "👨‍👩‍👧" str_width puti cr
    "\r\nx" grapheme_count puti cr
    "한국어" str_width puti cr
    0
end
