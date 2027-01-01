# l2package - writes the packages of an L2 installation without any tool of
# the system they are for (`./build.sh deb`, `./build.sh arch` run it):
#
#   build/l2package deb ROOT VERSION COMMIT DATE MAINTAINER OUT.deb
#       # the files under ROOT (what ./build.sh install put there with
#       # PREFIX=/usr and DESTDIR=ROOT) as a Debian package
#   build/l2package arch VERSION COMMIT MAINTAINER SOURCE SUM OUT_DIR
#       # OUT_DIR/PKGBUILD, which builds SOURCE (a tar file beside it, with
#       # its SHA-256, or git+URL) with makepkg
#   build/l2package gzip FILE OUT.gz
#   build/l2package sha256 FILE
#
# DATE is seconds since 1970, every file's time in the package: the same
# commit gives the same package, byte for byte.  A .deb is an ar file of
# three: the format's version, a tar file about the package and one with its
# files.

import stdlib.sl
import str.sl
import strbuf.sl
import dyn_arr.sl
import fs.sl
import hash.sl
import float.sl
import compress.sl
import time.sl
import process.sl
import lang/short_circuit.sl

[*, addr:ptr | len:int] -> [*]
word fail "l2package: " 2swap str_cat eputs 1 exit end

[*, path:ptr | path_len:int] -> [*, addr:ptr | len:int]
word slurp 2dup file_read if 2drop "cannot read " 2swap str_cat fail "" else 2swap 2drop end end

[*, path:ptr, path_len:int, text:ptr | text_len:int] -> [*]
word put
    let p pn a n in p pn a n file_write if "cannot write " p pn str_cat fail end end
end

# ---------------------------------------------------------------------------
#  MD5 (dpkg --verify compares it; nothing here relies on it)
# ---------------------------------------------------------------------------

# How far step i (0 to 63) turns its sum.
[* | i:int] -> [* | bits:int]
word md5-shift
    let i in
        i 16 / match [0] => 7 12 17 22 [1] => 5 9 14 20 [2] => 4 11 16 23 [_] => 6 10 15 21 end
        let a b c d in i 3 band match [0] => a [1] => b [2] => c [_] => d end end
    end
end

# The 64 numbers floor(2^32 * |sin(i + 1)|), by a series of sin.
[*] -> [* | table:ptr]
word md5-constants
    64 8 * halloc
    let t in
        64 for i in
            i 1 + int>float fsin fabs 4294967296.0 f* float>int t i 8 * + swap !
        end
        t
    end
end

[*, state:ptr, block:ptr | table:ptr] -> [*]
word md5-block
    let s p t in
        s @ s 8 + @ s 16 + @ s 24 + @
        let a b c d in
            64 for i in
                i 16 / match
                    [0] => b c band b 4294967295 bxor d band bor i
                    [1] => d b band d 4294967295 bxor c band bor i 5 * 1 + 15 band
                    [2] => b c bxor d bxor i 3 * 5 + 15 band
                    [_] => c b d 4294967295 bxor bor bxor i 7 * 15 band
                end
                let f g in
                    f a + t i 8 * + @ + p g 4 * + u32@ + 4294967295 band
                    let x in
                        x i md5-shift shl x 32 i md5-shift - shr bor b + 4294967295 band
                        let y in d a! c d! b c! y b! end
                    end
                end
            end
            s a +! s 8 + b +! s 16 + c +! s 24 + d +!
            4 for i in s i 8 * + let q in q q @ 4294967295 band ! end end
        end
    end
end

# The MD5 of the bytes in hex (a new string).
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word md5-hex
    let a n in
        n 8 + 64 / 1 + 64 *
        let m in
            m halloc 32 halloc md5-constants
            let buf s t in
                buf m memzero buf a n memcpy 2drop
                buf n + 128 u8! buf m + 8 - n 8 * !
                s 1732584193 ! s 8 + 4023233417 ! s 16 + 2562383102 ! s 24 + 271733878 !
                m 64 / for i in s buf i 64 * + t md5-block end
                32 strbuf_new
                4 for i in 4 for j in s i 8 * + @ j 8 * shr 255 band let b in b 16 / hex-digit strbuf_append_char b 15 band hex-digit strbuf_append_char end end end
                buf hfree s hfree t hfree
                strbuf_detach
            end
        end
    end
end

[* | n:int] -> [* | byte:int]
word hex-digit dup 10 < if 48 else 87 end + end

# ---------------------------------------------------------------------------
#  tar and ar
# ---------------------------------------------------------------------------

# The number in width octal digits, and a zero byte.
[*, sb:ptr, n:int | width:int] -> [* | sb:ptr]
word octal
    let sb n w in
        w for i in sb n w 1 - i - 3 * shr 7 band 48 + strbuf_append_char sb! end
        sb 0 strbuf_append_char
    end
end

[*, sb:ptr | n:int] -> [* | sb:ptr]
word zeros for 0 strbuf_append_char end end

# The text in a field of the width, zero bytes after it.
[*, sb:ptr, addr:ptr, len:int | width:int] -> [* | sb:ptr]
word field let sb a n w in sb a n strbuf_append w n - zeros end end

# A path of more than 100 bytes: cut at a /, as ustar has it.
[*, name:ptr | name_len:int] -> [*, prefix:ptr, prefix_len:int, name:ptr | name_len:int]
word tar-name
    let a n in
        n 100 <= if "" a n ret end
        n 101 -
        let k in
            while k n < and-if a k + u8@ 47 != end do 1 k+! end
            k n >= k 155 > or if "a path is too long for a tar file: " a n str_cat fail end
            a k a k + 1 + n k - 1 -
        end
    end
end

# A file (type 48), a link to data (50) or a directory (53), root's.
[*, sb:ptr, name:ptr, name_len:int, mode:int, date:int, type:int, data:ptr | data_len:int] -> [* | sb:ptr]
word tar-entry
    let sb na nn mode date type da dn in
        sb strbuf_len
        type 48 == if dn else 0 end
        let at size in
            na nn tar-name
            let pa pn ba bn in
                sb ba bn 100 field mode 7 octal 0 7 octal 0 7 octal size 11 octal date 11 octal
                "        " strbuf_append type strbuf_append_char
                type 50 == if da dn else "" end 100 field "ustar" strbuf_append 0 strbuf_append_char "00" strbuf_append
                "root" 32 field "root" 32 field 0 7 octal 0 7 octal pa pn 155 field 12 zeros sb!
            end
            # (the sum of the header's bytes, in its field)
            0 512 for i in sb strbuf_data at + i + u8@ + end
            let sum in
                6 for i in sb strbuf_data at + 148 + i + sum 5 i - 3 * shr 7 band 48 + u8! end
                sb strbuf_data at + 154 + 0 u8!
            end
            size if sb da dn strbuf_append 511 size 511 + 511 band - zeros sb! end
        end
        sb
    end
end

[* | sb:ptr] -> [* | sb:ptr]
word tar-end 1024 zeros end

[*, sb:ptr, addr:ptr, len:int | width:int] -> [* | sb:ptr]
word pad let sb a n w in sb a n strbuf_append w n - for 32 strbuf_append_char end end end

[*, sb:ptr, name:ptr, name_len:int, date:int, data:ptr | data_len:int] -> [* | sb:ptr]
word ar-entry
    let sb na nn date da dn in
        sb na nn 16 pad date int>str 12 pad "0" 6 pad "0" 6 pad "100644" 8 pad dn int>str 10 pad
        96 strbuf_append_char 10 strbuf_append_char da dn strbuf_append
        dn 1 band if 10 strbuf_append_char end
    end
end

# ---------------------------------------------------------------------------
#  Debian
# ---------------------------------------------------------------------------

global g_date
global g_tar                    # data.tar (a strbuf)
global g_sums                   # md5sums (a strbuf)
global g_size                   # the files' bytes, in KiB each

# The directory ROOT/REL's entries in name order, their directories first.
[*, root:ptr, root_len:int, rel:ptr | rel_len:int] -> [*]
word add-tree
    let r rn p pn in
        g_tar @ "./" p pn str_cat pn if "/" str_cat end 0o755 g_date @ 53 "" tar-entry g_tar!
        1 g_size+!
        r rn p pn path_join listdir if "cannot read " r rn str_cat "/" str_cat p pn str_cat fail end
        let dl in
            dl dl_len for i in
                pn if p pn dl i dl_name path_join else dl i dl_name end
                let q qn in
                    r rn q qn path_join
                    let f fn in
                        f fn is_symlink? if
                            "./" q qn str_cat let e en in g_tar @ e en 0o777 g_date @ 50 f fn link-target tar-entry g_tar! e en str_free end
                        elif f fn is_dir? if r rn q qn add-tree
                        else
                            f fn slurp
                            let a n in
                                "./" q qn str_cat let e en in g_tar @ e en f fn file_mode ignore 0o755 band g_date @ 48 a n tar-entry g_tar! e en str_free end
                                a n md5-hex let sum:str in g_sums @ sum strbuf_append sum str_free end "  " strbuf_append q qn strbuf_append 10 strbuf_append_char g_sums!
                                n 1023 + 1024 / g_size+!
                                a n str_free
                            end
                        end
                        f fn str_free
                    end
                end
            end
            dl dl_free
        end
    end
end

# Where the symbolic link points (a new string).
[*, path:ptr | path_len:int] -> [*, addr:ptr | len:int]
word link-target
    let p pn in
        4096 halloc
        let b in p pn "\0" str_cat drop b 4095 syscall.readlink b swap 0 max end
    end
end

[* | sb:ptr] -> [*, addr:ptr | len:int]
word compressed strbuf_str gzip end

[*] -> [*]
word deb
    argc 8 != if "deb ROOT VERSION COMMIT DATE MAINTAINER OUT.deb" fail end
    2 arg 3 arg 4 arg 5 arg parse_int not if "the date is a number" fail end g_date! 6 arg
    let r rn ver vern com comn who whon in
        # (what Debian wants of every package in /usr/share/doc)
        r rn "usr/share/doc/l2" path_join
        let d dn in
            d dn mkdir_p if "cannot make " d dn str_cat fail end
            d dn "copyright" path_join "L2, a compiled stack language and its tools.\n\nLicense: Apache-2.0\n On Debian systems the text of the Apache License 2.0 is in\n /usr/share/common-licenses/Apache-2.0; it is also in /usr/lib/l2/LICENSE.\n" put
            "l2 (" ver vern str_cat ") unstable; urgency=medium\n\n  * The commit " str_cat com comn str_cat ".\n\n -- " str_cat who whon str_cat "  " str_cat
            g_date @ mail-date str_cat "\n" str_cat
            let a n in d dn "changelog.gz" path_join a n gzip put end
        end
        1048576 strbuf_new g_tar! 4096 strbuf_new g_sums! 0 g_size!
        r rn "" add-tree
        g_tar @ tar-end g_tar!
        "Package: l2\nVersion: " ver vern str_cat "\nArchitecture: amd64\nMaintainer: " str_cat who whon str_cat
        "\nInstalled-Size: " str_cat g_size @ int>str str_cat
        "\nDepends: libc6 (>= 2.34)\nRecommends: git\nSuggests: gdb, gcc\nSection: devel\nPriority: optional
Description: compiled stack language, with its compiler and tools
 L2 is a small systems language for Linux on x86-64, in the family of Forth:
 short words that pass values on a stack, compiled to machine code, and any
 of its code can also run while a program is compiled.
 .
 The package has the compiler l2s, which writes executables itself, the
 command l2 with the debugger, the profilers, the formatter, the language
 server and the editor lev, the standard library, and libl2, the compiler as
 a library for C.
" str_cat
        let c cn in
            4096 strbuf_new "./" 0o755 g_date @ 53 "" tar-entry
            "./control" 0o644 g_date @ 48 c cn tar-entry
            "./md5sums" 0o644 g_date @ 48 g_sums @ strbuf_str tar-entry
            # (libl2.so is in a directory of the loader's)
            "./triggers" 0o644 g_date @ 48 "activate-noawait ldconfig\n" tar-entry tar-end
        end
        let ctl in
            1048576 strbuf_new "!<arch>\n" strbuf_append
            "debian-binary" g_date @ "2.0\n" ar-entry
            "control.tar.gz" g_date @ ctl compressed ar-entry
            "data.tar.gz" g_date @ g_tar @ compressed ar-entry
            7 arg rot strbuf_str put
        end
    end
end

# Fri, 26 Dec 2026 01:02:03 +0000
[* | seconds:int] -> [*, addr:ptr | len:int]
word mail-date "%a, %d %b %Y %H:%M:%S +0000" rot 0 time_format end

# ---------------------------------------------------------------------------
#  Arch
# ---------------------------------------------------------------------------

[*] -> [*]
word arch
    argc 8 != if "arch VERSION COMMIT MAINTAINER SOURCE SUM OUT_DIR" fail end
    2 arg 3 arg 4 arg 5 arg 6 arg
    let ver vern com comn who whon src srcn sum sumn in
        src srcn "git+" starts_with?
        let hosted in
            1024 strbuf_new
            "# Maintainer: " strbuf_append who whon strbuf_append
            "\n# Written by ./build.sh arch: makepkg -si builds and installs it, pacman -R l2 removes it.\npkgname=l2\npkgver=" strbuf_append
            ver vern strbuf_append "\npkgrel=1\npkgdesc='Compiled stack language for Linux, with its compiler, debugger, editor and tools'\narch=('x86_64')" strbuf_append
            hosted if "\nurl='" strbuf_append src 4 + srcn 4 - 2dup 35 index_of_byte dup 0 >= if nip else drop end strbuf_append "'" strbuf_append end
            "\nlicense=('Apache-2.0')\ndepends=('glibc')\noptdepends=('git: l2 add, l2 merge' 'gdb: l2 debug' 'gcc: cimport')\n" strbuf_append
            hosted if "makedepends=('git')\n" strbuf_append end
            # (the programs carry data after their sections that strip would take)
            "options=('!strip' '!debug' 'staticlibs')\nsource=('" strbuf_append hosted if "l2-" strbuf_append ver vern strbuf_append "::" strbuf_append end src srcn strbuf_append
            "')\nsha256sums=('" strbuf_append sum sumn strbuf_append "')\n_commit=" strbuf_append com comn strbuf_append
            "

build() {
    cd \"l2-$pkgver\"
    # (the version the programs say: a source file has no git)
    echo \"$_commit\" > selfhost/COMMIT
    ./build.sh
    ./build.sh libl2s-install lev-installed man PREFIX=/usr SHARE=/usr/lib/l2
}

package() {
    cd \"l2-$pkgver\"
    ./build.sh install PREFIX=/usr SHARE=/usr/lib/l2 DESTDIR=\"$pkgdir\" BY=pacman
    install -Dm644 LICENSE \"$pkgdir/usr/share/licenses/l2/LICENSE\"
}
" strbuf_append
        end
        let sb in 7 arg "PKGBUILD" path_join sb strbuf_str put end
    end
end

word main
    argc 2 < if "deb, arch, gzip or sha256 (the header of tools/l2package.sl)" fail end
    1 arg
    let a n in
        a n "deb" streq if deb
        elif a n "arch" streq if arch
        elif a n "gzip" streq argc 4 == and if 3 arg 2 arg slurp gzip put
        elif a n "sha256" streq argc 3 == and if 65 halloc let b in 2 arg slurp b sha256_hex puts end
        else "no command " a n str_cat fail end
    end
    0
end
