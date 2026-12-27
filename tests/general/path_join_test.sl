import ../../stdlib/stdlib.sl
import ../../stdlib/str.sl
import ../../stdlib/fs.sl

# path_join joins whatever it is given, with one '/' at the seam; path_from takes an
# absolute path as it is.  The same in the program and at compile time.

#same [*, a:ptr, an:int, b:ptr, bn:int, got:ptr, gn:int, want:ptr | wn:int] -> [*]
# Tells what a word gave for a and b when it is not what it should be.
word same
    let a an b bn got gn want wn in
        got gn want wn streq if ret end
        "'" write_buf a an write_buf "' and '" write_buf b bn write_buf
        "' give '" write_buf got gn write_buf "', not '" write_buf want wn write_buf "'" puts
    end
end

#joins [*, a:ptr, an:int, b:ptr, bn:int, want:ptr | wn:int] -> [*]
word joins
    let a an b bn want wn in
        a an b bn path_join let got gn in
            a an b bn got gn want wn same
            got gn str_free
        end
    end
end

#from [*, a:ptr, an:int, b:ptr, bn:int, want:ptr | wn:int] -> [*]
word from
    let a an b bn want wn in
        a an b bn path_from let got gn in
            a an b bn got gn want wn same
            got gn str_free
        end
    end
end

#cases [*] -> [*]
word cases
    "a" "b" "a/b" joins
    "/usr" "tools" "/usr/tools" joins
    "/usr" "/tools" "/usr/tools" joins
    "/usr/" "tools" "/usr/tools" joins
    "/usr/" "/tools" "/usr/tools" joins
    "/usr//" "///tools//x/" "/usr/tools//x/" joins
    "/" "etc" "/etc" joins
    "/" "/etc" "/etc" joins
    "/" "/" "/" joins
    "a" "/" "a/" joins
    "." "b" "./b" joins
    # (an empty one: the other as it is)
    "" "etc" "etc" joins
    "" "/etc" "/etc" joins
    "a" "" "a" joins
    "a/" "" "a/" joins
    "/" "" "/" joins
    "" "" "" joins
    "/usr" "tools" "/usr/tools" from
    "/usr" "/tools" "/tools" from
    "/usr/" "../a" "/usr/../a" from
    "" "/etc" "/etc" from
    "" "etc" "etc" from
    "a" "" "a" from
    "a" "/" "/" from
end

#cases-at-compile-time [*] -> [*]
word cases-at-compile-time cases end
immediate compile-only
cases-at-compile-time

word main
    cases
    # (an empty string of address 0)
    0 as ptr 0 "b" "b" joins
    "a" 0 as ptr 0 "a" joins
    "checked" puts
    0
end
