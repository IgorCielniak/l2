# Enums (enum.sl): the constants, their values with numbers set and
# counted on, count, name, and match on them (enum_O0, enum_O2, enum_O3
# run it at those levels).
import stdlib.sl
import enum.sl

enum Color red green 5 blue end
enum Sign minus -1 zero plus end
enum Big a 0x100 b end
enum Shade dark_red light_blue end
enum One only end

#show [* | n:any] -> [*]
word show puti 32 putc end

#temperature [* | c] -> [*]
word temperature
    match
        [Color.red] => "warm"
        [Color.green | Color.blue] => "cool"
    end
    puts
end

#sign-text [* | s] -> [*]
word sign-text
    match
        [Sign.minus] => "-"
        [Sign.plus] => "+"
        [_] => "0"
    end
    puts
end

word main
    Color.red show Color.green show Color.blue show Color.count show cr
    Sign.minus show Sign.zero show Sign.plus show Sign.count show cr
    Big.a show Big.b show Big.count show cr
    Shade.dark_red show Shade.light_blue show One.only show One.count show cr
    Color.red Color.name puts
    Color.green Color.name puts
    Color.blue Color.name puts
    Shade.light_blue Shade.name puts
    Sign.minus Sign.name puts
    Big.b Big.name puts
    1 as Color Color.name nip show 99 as Color Color.name nip show -1 as Color Color.name nip show cr
    Color.red Color.name drop Color.red Color.name drop == show cr
    Color.red temperature Color.blue temperature
    Sign.minus sign-text Sign.zero sign-text Sign.plus sign-text
    7 for k in k as Color Color.name nip 0 > if k as Color Color.name write_buf 32 putc end end cr
    0
end
