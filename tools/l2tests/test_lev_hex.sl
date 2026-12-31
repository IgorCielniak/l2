# test_lev_hex - a binary file's bytes and fields (tools/lev/hex.sl: :hex), on
# a pseudo-terminal.

import ./lev_screen.sl

# The editor on a small file.
[*, rows:int | cols:int] -> [*]
word started
    let rows cols in
        "p.txt" "some text\n" write-scratch 2drop
        "p.txt" rows cols lev-start
        "some text" wait-screen
    end
end

# How the cell there is drawn.
[*, row:int | col:int] -> [* | attr:int]
word at-attr g_lev_vt @ -rot vt_cell vt_cell_attr end

# A PNG of 2x1 pixels, its parts at 0, 8 (IHDR), 33 (IDAT), 57 (IEND).
const PNG "printf '\\211PNG\\r\\n\\032\\n\\0\\0\\0\\015IHDR\\0\\0\\0\\002\\0\\0\\0\\001\\010\\002\\0\\0\\0\\173\\100\\350\\335\\0\\0\\0\\002tEXtab\\063\\171\\204\\036\\0\\0\\0\\0IEND\\256\\102\\140\\202' > a.png; ls -l a.png"

test "the bytes of a file, and around in them"
    "i=0; while [ $i -lt 1000 ]; do printf 'line %03d ' $i; i=$((i+1)); done > d.bin" sh
    20 100 started
    ":hex d.bin\r" keys
    "00000000  6c 69 6e 65 20 30 30 30  20 6c 69 6e 65 20 30 30  |line 000 line 00|" wait-screen
    "0x0  u8 108  u16 26988 be 27753  u32 1701734764 be 1818848869" wait-screen
    screen "00000110  " assert-contains screen "00000120  " assert-not-contains
    "l" keys "0x1  u8 105" wait-screen
    "j" keys "0x11  u8" wait-screen
    "$" keys "0x1f  u8" wait-screen
    "w" keys "0x20  u8" wait-screen
    "^F" ctl keys "0x140  u8" wait-screen
    screen "00000120  6c 69 6e 65 20 30 33 32" assert-contains screen "00000110  " assert-not-contains
    "^B" ctl keys "0x20  u8" wait-screen
    # (the file's last line, a part of one)
    "G" keys "0x2327  u8 32" wait-screen
    "00002320  6e 65 20 39 39 39 20                               |ne 999 |" screen 2drop 2drop
    screen "00002320  " assert-contains
    "gg" keys "0x0  u8 108" wait-screen
    ":hex +0x1000\r" keys "0x1000  u8" wait-screen
    ":hex +99999\r" keys "0x2327  u8" wait-screen
    # (after an error a click still says what is there)
    ":w! d.bin\r" keys "a binary file is only shown" wait-screen 0 10 click "0x2210  u8 32" wait-screen
    # what is not a move here is as anywhere: nothing can be changed
    "ggx" keys "cannot" wait-screen
    # a click on a byte, and on its text
    0 13 click "0x1  u8 105" wait-screen
    1 62 click "0x11  u8" wait-screen
    # a search is one of what is shown, and says so
    "/999\r" keys "not in the bytes shown (no others are searched): 999" wait-screen
    "q" keys "some text" wait-screen
    # a name with a space in it
    "cp d.bin 'a b.bin'" sh
    ":hex a b.bin\r" keys "[hex] a b.bin" wait-screen
    "q" keys "some text" wait-screen
    lev-quit
end

test "a file far larger than the memory: only what is shown is read"
    "truncate -s 4T big.bin && printf 'the end' >> big.bin" sh code 0 assert=
    20 100 started
    ":hex big.bin\r" keys "000000000000  00 00 00 00" wait-screen
    "G" keys "|the end|" wait-screen
    "0x40000000006  u8 100" wait-screen
    ":hex +0x100000000\r" keys "000100000000  00 00" wait-screen
    lev-quit
end

test "a format's fields beside the bytes, each taking the other along"
    PNG sh out " 59 " assert-contains
    30 130 started
    ":hex a.png\r" keys "a.png begins like the format PngFile: :hex a.png PngFile" wait-screen
    ":hex a.png PngFile\r" keys "[PngFile]" wait-screen
    "0x0  magic" wait-screen
    screen "head PngHead" assert-contains
    screen "  width: 2" assert-contains
    screen "  height: 1" assert-contains
    "0x0  magic" wait-screen
    # to a field by w and b, the value and where it is said
    "w" keys "  (4 bytes at 0x8)" wait-screen
    ":hex +0x11\r" keys "0x11  width: 2  (4 bytes at 0x10)" wait-screen
    # (its bytes reversed, the next field's in a colour, in hex and as text)
    1 10 at-attr VT_REVERSE band 0 != assert-true 1 63 at-attr VT_REVERSE band 0 != assert-true
    1 22 at-attr dup VT_REVERSE band 0 == assert-true 0 != assert-true 1 67 at-attr 1 22 at-attr assert=
    1 24 at-attr 1 22 at-attr assert= 1 34 at-attr 1 22 at-attr assert!=
    "w" keys "0x14  height: 1  (4 bytes at 0x14)" wait-screen
    "b" keys "0x10  width: 2" wait-screen
    # the listing's cursor takes the bytes' along
    "^Wlj" ctl keys "4 bytes at 0x14" wait-screen
    "^Whl" ctl keys "0x15  height: 1" wait-screen
    # a field gone to has its listing line shown
    "G" keys "0x3a  crc: 2923585666 = 0xae426082  (4 bytes at 0x37)" wait-screen
    ":bd\r" keys "[PngFile]" wait-gone
    ":ls\r" keys "p.txt" wait-screen
    screen "a.png" assert-not-contains
    "\r" keys lev-quit
end

test "a file that is not right: the fields as far as they go, and the error"
    PNG sh
    "head -c 40 a.png > cut.png; printf 'GIF89a..........' > b.gif" sh
    30 130 started
    ":hex cut.png PngFile\r" keys "! " wait-screen
    screen "  width: 2" assert-contains
    ":hex b.gif PngFile\r" keys "! PngFile.magic at 0" wait-screen
    lev-quit
end

const OWN "import stdlib.sl
import format.sl
import lang/enum.sl
enum Place attic cellar end
format Reading big
    field magic text 2 = \"RD\"
    field place u8:Place
    field count u8
    field temps u16 count
    field name rest_text
end
word main 0 end
"

test "a format that an L2 file describes: an open one, one named, a wrong one"
    "printf 'RD\\001\\002\\001\\000\\000\\377tab\\there' > r.bin" sh
    "own.sl" OWN "rest_text" "text rest" replace write-scratch 2drop
    30 130 started
    ":hex r.bin Reading\r" keys "no format Reading: lev has none" wait-screen
    ":hex r.bin Reading own.sl\r" keys "[Reading]" wait-screen
    screen "place: cellar" assert-contains screen "  [0]: 256" assert-contains screen "  [1]: 255" assert-contains
    screen "name: \"tab\\x09here\"" assert-contains
    "wwww" keys "[1]: 255 = 0xff  (2 bytes at 0x6)" wait-screen
    "q" keys "[Reading]" wait-gone
    # (as the text is now, not as the file is)
    ":e own.sl\r" keys "format Reading" wait-screen
    ":%s/count/number/g\r" keys "field number u8" wait-screen
    ":hex r.bin Reading\r" keys "number: 2" wait-screen
    "q" keys "field number u8" wait-screen
    ":%s/u8/u9/g\r:hex r.bin Reading\r" keys "own.sl does not build: error[format-invalid]" wait-screen
    ":ls\r" keys "own.sl" wait-screen screen "r.bin" assert-not-contains "\r" keys
    # (no more than 20000 are listed)
    "{ printf 'RD'; head -c 40000 /dev/zero | tr '\\0' '\\1'; } > many.bin" sh
    "many.sl" "import stdlib.sl\nimport format.sl\nformat Many\nfield magic text 2 = \"RD\"\nfield all u8 rest\nend\n" write-scratch 2drop
    ":hex many.bin Many many.sl\r" keys "all [40000]" wait-screen
    "^WlG" ctl keys "... the first 20000 fields" wait-screen "q" keys
    ":hex r.bin Reading none.sl\r" keys "cannot read none.sl" wait-screen
    lev-quit
    "ls -A" sh out ".lev-" assert-not-contains
end

test "wrong uses, a narrow screen"
    ": > none.bin; mkdir d; printf abc > c.bin" sh
    24 60 started
    ":hex\r" keys ":hex FILE [FORMAT [SOURCE.sl]]" wait-screen
    ":hex nowhere\r" keys "cannot read nowhere: No such file" wait-screen
    ":hex d\r" keys "d is a directory" wait-screen
    ":hex none.bin\r" keys "none.bin has no bytes to show" wait-screen
    ":hex +5\r" keys "no bytes shown here" wait-screen
    ":hex c.bin\r" keys "61 62 63" wait-screen
    ":hex +zz\r" keys "an offset" wait-screen
    ":hex c.bin GzipHead\r" keys "! GzipHead" wait-screen
    # (the listing under the bytes)
    screen "[hex] c.bin" assert-contains screen "[GzipHead]" assert-contains
    ":q\r" keys settle ":help hex\r" keys ":hex FILE shows the bytes" wait-screen
    lev-quit
end
