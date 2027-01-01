#!/bin/sh
# try_packages.sh - tries the packages of ./build.sh deb and ./build.sh arch with
# the real package managers, in roots that are thrown away.
#
#   tools/scripts/try_packages.sh [deb] [arch] [--dir DIR] [--keep]
#
# Each package is installed, used (programs built and run, the tools, the
# editor on a terminal, the manual), upgraded to a newer version and removed,
# after which nothing of it may be left.
#
#   deb    on Debian and its relatives: this system's files under an overlay
#          whose changes are in memory
#   arch   on any system: the official bootstrap image of Arch Linux, whose
#          signature is checked; needs the network
#
# Nothing is installed on this machine.  It asks sudo for the mounts and
# chroot, which are in namespaces of their own: the mounts and every process
# started there end with them.
# What it needs is in DIR (~/.cache/l2/try-packages), removed at the end but
# for the image's archive (--keep leaves all).  L2_TRY_KEEP=1 in the environment
# builds with selfhost/l2s as it is.  See docs/tools.md.

set -eu
cd "$(dirname "$0")/../.."

DIR=${XDG_CACHE_HOME:-$HOME/.cache}/l2/try-packages
KEEP= WHAT= INSIDE=
IMAGE=archlinux-bootstrap-x86_64.tar.zst
MIRROR=https://geo.mirror.pkgbuild.com
# who signs the images (https://archlinux.org/download/)
SIGNER=3E80CA1A8B89F69CBA57D98A76A5EF9054449A5C
SIGNER_KEY='https://openpgpkey.archlinux.org/.well-known/openpgpkey/archlinux.org/hu/9hy3wi4ewwiicomnjmhewifn6d1gi87i?l=pierre'

fail() { echo "try_packages: $*" >&2; exit 1; }
step() { echo "== $*"; }
need() { command -v "$1" >/dev/null || fail "$1 is needed${2:+ ($2)}"; }

while [ $# -gt 0 ]; do
    case $1 in
    deb | arch) WHAT="$WHAT $1" ;;
    --dir) shift; DIR=$1 ;;
    --keep) KEEP=1 ;;
    --inside) shift; INSIDE=$1 ;;
    -h | --help) sed -n '2,/^$/s/^# \{0,1\}//p' "$0"; exit 0 ;;
    *) fail "what is $1? (--help)" ;;
    esac
    shift
done
[ "$WHAT" ] || WHAT="deb arch"

# ---- What is done with an installed package, as a user who may not write to it

use_script() {
    cat <<'EOF'
set -eu
fail() { echo "FAILED: $*" >&2; exit 1; }
# want TEXT COMMAND...: it succeeds and its output has the text
want() {
    text=$1; shift
    out=$("$@" 2>&1 </dev/null) || fail "$* ends with $?: $out"
    case $out in *"$text"*) echo "   $*" ;; *) fail "$*: no '$text' in: $out" ;; esac
}
export HOME=$1 TERM=xterm; NEWS=$2 BY=$3
unset L2_COMPILER L2_ROOT XDG_CACHE_HOME XDG_CONFIG_HOME || :
mkdir -p "$HOME/w"; cd "$HOME/w"; rm -rf ./*
want "(l2s)" l2 version
want "(l2s)" l2s --version
! l2 version | grep unknown || fail "the version is not known"
want "one entry point" l2 --help
# a project: built, run, tested, with and without optimization
want "" l2 new hello
cd hello
want "" l2 run
want "" l2 build --release
want "" l2 test
cd ..
cat > p.sl <<'P'
import stdlib.sl
import str.sl
import hashmap.sl
import eval.sl
#shout [* | s:str] -> [* | t:str]
word shout to_upper "!" str_cat end
word main "installed" shout puts "6 7 *" eval drop puti cr 0 end
P
want "INSTALLED!
42" l2 run p.sl
want "" l2s -O3 p.sl -o p
want "INSTALLED!" ./p
want "INSTALLED!" l2s --script p.sl
# the tools
want "shout" l2 trace shout -- p.sl
want "lines (" l2 cov p.sl
want "INSTALLED!" l2 prof p.sl
want "" l2 fmt --check p.sl
want "" l2 lint p.sl
want "[addr len]" l2 stack p.sl main
want "str.sl:" l2 docs str_cat
want "compile_time_api.md:" l2 docs --tab ct ct-def-name
want "to_upper" l2 find '"abc" -> "ABC"'
want "shout" l2 find '"abc" -> "ABC!"' p.sl
want "getting_started" l2 learn --list
want "" l2 editor vim
[ -f .vim/pack/l2/start/l2/syntax/l2.vim ] || [ -f "$HOME/.vim/pack/l2/start/l2/syntax/l2.vim" ] || fail "no files for vim"
want "3" sh -c 'echo "1 2 + puti cr" | l2 repl'
# the editor and the explorer, on a terminal
want "shout" sh -c '(sleep 1; printf ":q!\r") | script -qec "stty rows 24 cols 80; l2 lev p.sl" /dev/null'
want "L2 docs" sh -c '(sleep 1; printf q) | script -qec "stty rows 24 cols 80; l2 docs" /dev/null'
# a program for C, with the library
want "-ll2" sh -c 'grep "^Libs" /usr/lib/pkgconfig/libl2.pc'
want "" sh -c 'ldconfig -p 2>/dev/null | grep libl2.so || /sbin/ldconfig -p | grep libl2.so'
if command -v cc >/dev/null; then
    printf '#include <l2.h>\n#include <stdio.h>\nint main(void) { puts("linked"); return 0; }\n' > c.c
    want "" cc c.c -o c -ll2
    want "linked" ./c
fi
# the manual
if command -v man >/dev/null; then
    want "l2 build" sh -c 'man l2 | cat'
    want "--check-memory" sh -c 'man l2s | cat'
fi
# it is the package manager's
out=$(l2 upgrade 2>&1) && fail "l2 upgrade did something" || :
case $out in *"$BY"*) ;; *) fail "l2 upgrade: $out" ;; esac
# (what the newer version brought and what it no longer has)
if [ "$NEWS" = new ]; then
    [ -f /usr/lib/l2/docs/new-file ] || fail "the upgrade brought no new file"
    [ ! -e /usr/lib/l2/docs/philosophy.md ] || fail "the upgrade left a file that is gone"
    printf 'import stdlib.sl\nimport brand_new.sl\nword main brand puti cr 0 end\n' > n.sl
    want "2027" l2 run n.sl
fi
# (a user cannot change it)
[ -z "$(find /usr/lib/l2 /usr/bin/l2* /usr/lib/libl2* ! -type l -writable | head -1)" ] || fail "a user may write to the package's files"
EOF
}

# as_user COMMAND...: in the root $M, as nobody
as_user() {
    chroot "$M" setpriv --reuid 65534 --regid 65534 --clear-groups env -i SHELL=/bin/sh PATH=/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin LANG=C.UTF-8 "$@"
}

# used NEWS BY: the package is used
used() {
    mkdir -p "$M/tmp/l2-try"
    use_script > "$M/tmp/l2-try/use.sh"
    chown -R 65534:65534 "$M/tmp/l2-try"
    as_user sh /tmp/l2-try/use.sh /tmp/l2-try "$1" "$2"
}

# nothing_left BEFORE AFTER: the lists of files are the same but for the package manager's own
nothing_left() {
    diff "$1" "$2" | sed -n 's/^[<>] //p' |
        grep -v -E '^\./(var/(lib/(dpkg|pacman|apt|systemd)|log|cache/(man|ldconfig|apt|debconf|pacman|fontconfig))|etc/ld\.so\.cache|tmp|dev|proc|sys|run)(/|$)' > "$2.left" || :
    [ ! -s "$2.left" ] || fail "left after the removal: $(head -20 "$2.left")"
}

files() { (cd "$M" && find . -path ./proc -prune -o -path ./dev -prune -o -path ./sys -prune -o -path ./tmp -prune -o -path ./run -prune -o -path ./home -prune -o -print 2>/dev/null | sort); }

mounts() {
    mount -t proc proc "$M/proc"
    mount --rbind /dev "$M/dev"
}

# ---- Debian, as root in a mount namespace

inside_deb() {
    M=$DIR/deb/root
    mount -t tmpfs tmpfs "$DIR/deb/mem"
    mkdir "$DIR/deb/mem/upper" "$DIR/deb/mem/work"
    mount -t overlay overlay -o "lowerdir=/,upperdir=$DIR/deb/mem/upper,workdir=$DIR/deb/mem/work" "$M"
    mounts
    mount -t tmpfs tmpfs "$M/tmp"
    cp "$DIR"/deb/*.deb "$M/tmp/"
    chroot "$M" dpkg -s l2 >/dev/null 2>&1 && fail "this system has the package l2: remove it first, or try on another"
    in_deb() { chroot "$M" env DEBIAN_FRONTEND=noninteractive LC_ALL=C.UTF-8 "$@"; }
    files > "$DIR/deb/before"
    step "deb: install"
    in_deb apt-get install -y --no-install-recommends /tmp/old.deb
    [ -z "$(in_deb dpkg -V l2)" ] || fail "dpkg -V: files are not as in the package"
    [ -z "$(in_deb dpkg --audit)" ] || fail "dpkg --audit: $(in_deb dpkg --audit)"
    step "deb: use"
    used old "Debian package"
    step "deb: upgrade"
    in_deb apt-get install -y --no-install-recommends /tmp/new.deb
    [ -z "$(in_deb dpkg -V l2)" ] || fail "dpkg -V: files are not as in the package"
    used new "Debian package"
    step "deb: remove"
    in_deb apt-get purge -y l2
    files > "$DIR/deb/after"
    nothing_left "$DIR/deb/before" "$DIR/deb/after"
    ! chroot "$M" ldconfig -p | grep libl2 || fail "the loader still knows libl2"
}

try_deb() {
    need dpkg "to try the Debian package"
    mkdir -p "$DIR/deb/root" "$DIR/deb/mem"
    step "deb: the packages"
    ./build.sh ${L2_TRY_KEEP:+KEEP=1} deb >/dev/null
    v=$(ls -t build/pkg/l2_*_amd64.deb | head -1)
    cp "$v" "$DIR/deb/old.deb"
    # (a newer one: a commit later, a file more, one less, one changed)
    rm -rf "$DIR/deb/tree"
    dpkg -x "$v" "$DIR/deb/tree"
    newer "$DIR/deb/tree/usr/lib/l2"
    rm -rf "$DIR/deb/tree/usr/share/doc/l2"
    old=$(dpkg-deb -f "$v" Version)
    new=$(echo "$old" | awk -F. '{ sub(/r/, "", $2); print "0.r" $2 + 1 ".g000000000000" }')
    dpkg --compare-versions "$new" gt "$old" || fail "$new is not newer than $old"
    build/l2package deb "$DIR/deb/tree" "$new" 0000000000000000000000000000000000000000 1800000000 "A Tester <a@b.example>" "$DIR/deb/new.deb"
    sudo unshare -m -p -f --kill-child sh tools/scripts/try_packages.sh --inside deb --dir "$DIR"
}

# newer TREE: what a later version has
newer() {
    rm "$1/docs/philosophy.md"
    echo new > "$1/docs/new-file"
    printf '# brand_new - the newer version has it\nword brand 2027 end\n' > "$1/stdlib/brand_new.sl"
}

# ---- Arch, as root in a mount namespace

inside_arch() {
    M=$DIR/arch/root.x86_64
    mount --bind "$M" "$M"
    mounts
    mount -t tmpfs tmpfs "$M/tmp"
    cp /etc/resolv.conf "$M/tmp/resolv.conf"
    mount --bind "$M/tmp/resolv.conf" "$M/etc/resolv.conf"
    in_arch() { chroot "$M" env -i PATH=/usr/bin HOME=/root LANG=C.UTF-8 "$@"; }
    step "arch: what makepkg and the manual need, by pacman"
    echo "Server = $MIRROR/\$repo/os/\$arch" > "$M/etc/pacman.d/mirrorlist"
    # (its downloads in a sandbox of the kernel's: not every kernel has it)
    sed -i 's/^#DisableSandbox/DisableSandbox/' "$M/etc/pacman.conf"
    in_arch pacman-key --init >/dev/null 2>&1
    in_arch pacman-key --populate archlinux >/dev/null 2>&1
    in_arch pacman -Syu --noconfirm --needed fakeroot debugedit man-db >/dev/null
    step "arch: makepkg"
    rm -rf "$M/home/build"
    mkdir -p "$M/home/build/pkg"
    cp "$DIR"/arch/src/* "$M/home/build/pkg/"
    chown -R 1000:1000 "$M/home/build"
    make_package() {
        chroot "$M" setpriv --reuid 1000 --regid 1000 --clear-groups env -i PATH=/usr/bin HOME=/home/build LANG=C.UTF-8 \
            sh -c "cd /home/build/pkg && makepkg $*"
    }
    make_package --noprogressbar > "$DIR/arch/makepkg.log" 2>&1 || { tail -40 "$DIR/arch/makepkg.log"; fail "makepkg"; }
    grep '^.*WARNING' "$DIR/arch/makepkg.log" && fail "makepkg warns"
    # (a newer one: a file more, one less)
    sed -i 's/^pkgrel=1/pkgrel=2/' "$M/home/build/pkg/PKGBUILD"
    cat >> "$M/home/build/pkg/PKGBUILD" <<'EOF'
eval "$(declare -f package | sed '1s/package/package_1/')"
package() {
    package_1
    local t=$pkgdir/usr/lib/l2
    rm "$t/docs/philosophy.md"
    echo new > "$t/docs/new-file"
    printf '# brand_new - the newer version has it\nword brand 2027 end\n' > "$t/stdlib/brand_new.sl"
}
EOF
    make_package --noprogressbar -e >> "$DIR/arch/makepkg.log" 2>&1 || { tail -40 "$DIR/arch/makepkg.log"; fail "makepkg, the newer version"; }
    files > "$DIR/arch/before"
    step "arch: install"
    in_arch sh -c 'pacman -U --noconfirm --noprogressbar /home/build/pkg/l2-*-1-x86_64.pkg.tar.zst'
    in_arch pacman -Qkk l2 | tee "$DIR/arch/check"
    grep -q ' 0 altered files' "$DIR/arch/check" || fail "pacman -Qkk: files are not as in the package"
    step "arch: use"
    used old pacman
    step "arch: upgrade"
    in_arch sh -c 'pacman -U --noconfirm --noprogressbar /home/build/pkg/l2-*-2-x86_64.pkg.tar.zst'
    in_arch pacman -Qkk l2 | grep ' 0 altered files' || fail "pacman -Qkk: files are not as in the package"
    used new pacman
    step "arch: remove"
    in_arch pacman -Rns --noconfirm l2
    files > "$DIR/arch/after"
    nothing_left "$DIR/arch/before" "$DIR/arch/after"
    ! chroot "$M" ldconfig -p | grep libl2 || fail "the loader still knows libl2"
}

try_arch() {
    need curl; need zstd
    mkdir -p "$DIR/arch"
    step "arch: the image"
    if [ ! -f "$DIR/arch/$IMAGE" ]; then
        curl -fL --no-progress-meter -o "$DIR/arch/$IMAGE.part" "$MIRROR/iso/latest/$IMAGE"
        curl -fsSL -o "$DIR/arch/$IMAGE.sig" "$MIRROR/iso/latest/$IMAGE.sig"
        curl -fsSL -o "$DIR/arch/key.pgp" "$SIGNER_KEY"
        if command -v sqv >/dev/null; then
            signed=$(sqv --keyring "$DIR/arch/key.pgp" "$DIR/arch/$IMAGE.sig" "$DIR/arch/$IMAGE.part") || fail "the image's signature is wrong"
        else
            need gpg "or sqv, to check the image's signature"
            export GNUPGHOME="$DIR/arch/gnupg"
            mkdir -p -m 700 "$GNUPGHOME"
            gpg --batch --yes --dearmor -o "$DIR/arch/key.gpg" "$DIR/arch/key.pgp" 2>/dev/null || cp "$DIR/arch/key.pgp" "$DIR/arch/key.gpg"
            signed=$(gpg --batch --no-default-keyring --keyring "$DIR/arch/key.gpg" --status-fd 1 --verify "$DIR/arch/$IMAGE.sig" "$DIR/arch/$IMAGE.part" 2>/dev/null) || fail "the image's signature is wrong"
        fi
        case $signed in *$SIGNER*) ;; *) fail "the image is signed by another: $signed" ;; esac
        mv "$DIR/arch/$IMAGE.part" "$DIR/arch/$IMAGE"
    fi
    sudo rm -rf --one-file-system "$DIR/arch/root.x86_64"
    sudo tar -C "$DIR/arch" -x --warning=no-unknown-keyword --use-compress-program="$(command -v zstd)" -f "$DIR/arch/$IMAGE" root.x86_64
    step "arch: the PKGBUILD"
    ./build.sh ${L2_TRY_KEEP:+KEEP=1} arch >/dev/null
    rm -rf "$DIR/arch/src"
    cp -r build/pkg/arch "$DIR/arch/src"
    sudo unshare -m -p -f --kill-child sh tools/scripts/try_packages.sh --inside arch --dir "$DIR"
}

if [ "$INSIDE" ]; then
    "inside_$INSIDE"
    exit 0
fi

need sudo; need unshare; need setpriv
[ "$(id -u)" != 0 ] || fail "run it as a user: it asks sudo for what needs it"
clean() {
    [ "$KEEP" ] && return
    # (the mounts were in a namespace that has ended; nothing is deleted while one is there)
    if grep -q " $DIR/" /proc/self/mountinfo; then echo "something is still mounted below $DIR: not deleted" >&2; return; fi
    sudo rm -rf --one-file-system "$DIR/deb" "$DIR/arch/root.x86_64" "$DIR/arch/src" "$DIR/arch/gnupg" \
        "$DIR/arch/before" "$DIR/arch/after" "$DIR/arch/after.left" "$DIR/arch/check" "$DIR/arch/makepkg.log"
}
trap clean EXIT
for w in $WHAT; do "try_$w"; done
step "all is well"
