# Bit sets (enum.sl's bits): the bits, set and counted on, all, count, bit,
# name with the bits no name has and 0, and the bit operations on them
# (bits_O0, bits_O2, bits_O3 run it at those levels).
import stdlib.sl
import enum.sl

bits Perm read write exec end
bits Open rd 4 wr big 0x4000000000000000 end
bits One only end

#show [* | n:any] -> [*]
word show puti 32 putc end

#can-write? [* | p] -> [* | flag]
word can-write? Perm.write band 0 != end

word main
    Perm.read show Perm.write show Perm.exec show Perm.all show Perm.count show cr
    Open.rd show Open.wr show Open.big show Open.all show Open.count show cr
    One.only show One.all show One.count show cr
    Perm.read Perm.exec bor Perm.name puts
    Perm.all Perm.name puts
    0 Perm.name puts
    Perm.write 8 bor 0x100 bor Perm.name puts
    16 as Perm Perm.name puts
    -1 as Perm Perm.name puts
    Open.all Open.name puts
    Open.wr Open.name puts
    Perm.all Perm.write bxor Perm.name puts
    Perm.all Perm.exec bnot band Perm.name puts
    Perm.read can-write? show Perm.all can-write? show cr
    3 for i in i Perm.bit write_buf 32 putc show end cr
    5 Perm.bit nip show show cr
    Perm.read Perm.name drop Perm.write Perm.name drop == show cr
    0
end
