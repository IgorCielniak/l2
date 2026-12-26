# `l2 upgrade` (tools/l2upgrade.sl, built by selfhost/l2s) with a
# repository the test makes, whose build.sh installs this checkout's l2s, l2
# and stdlib: what it shows, the exchange, --rollback, and that the old
# version stays when the new one does not build or run.  No network, and
# nothing outside the scratch directory.

import ./tools_support.sl

const ENV "export HOME=$PWD GIT_CONFIG_NOSYSTEM=1 GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t; unset XDG_CACHE_HOME L2_COMPILER; P=$PWD/prefix; V=$P/share/l2/COMMIT; "

# The repository's build.sh: ROOT is this checkout.
const INSTALL_SH "#!/bin/sh
for a; do case $a in PREFIX=*) P=${a#*=};; DESTDIR=*) D=${a#*=};; esac; done
[ -e nobuild ] && { echo 'it does not build'; exit 1; }
S=$P/share/l2
mkdir -p $D$S/tools $D$S/build $D$P/bin $D$P/lib
cp -r $ROOT/stdlib $ROOT/libs $D$S/
cp $ROOT/build/l2 $ROOT/selfhost/l2s $D$S/
cp $TOOL $D$S/tools/l2upgrade
cp $ROOT/build/libl2s.a $D$P/lib/libl2.a
ln -s ../../../lib/libl2.a $D$S/build/libl2s.a
ln -sf $S/l2 $D$P/bin/l2
files='bin/l2 lib/libl2.a'
for f in extra*; do [ -e $f ] && { cp $f $D$P/bin/; files=\"$files bin/$f\"; }; done
[ -e norun ] && echo 'exit 3' > $D$S/l2s
git describe --tags > $D$S/COMMIT
printf 'by build.sh\\nprefix %s\\nshare %s\\ncommit %s\\nfiles %s\\nurl %s\\nbranch main\\n' $P $S $(git rev-parse HEAD) \"$files\" $REPO > $D$S/INSTALL
"

#prepared [*] -> [*]
# repo/ with the tags v1 (installed in prefix/) and v2.
word prepared
    "selfhost/l2s" root-path "the compiler the tool is built by" require
    "build/l2" root-path "l2, which ./build.sh builds" require
    "build/libl2s.a" root-path "l2s's library" require
    root "selfhost/l2s" root-path _sup_command "tools/l2upgrade.sl" root-path cmd_arg "--no-cache" cmd_arg
    "-o" cmd_arg "l2upgrade" scratch-path cmd_arg 300000 cmd_timeout run ok
    "install.sh" INSTALL_SH write-scratch 2drop
    ENV "mkdir repo; cd repo; git init -q -b main .
{ echo '#!/bin/sh'; echo \"ROOT='" str_cat root str_cat "' TOOL='$HOME/l2upgrade' REPO='$HOME/repo'\"; cat ../install.sh; } > build.sh; chmod +x build.sh
printf '# Changelog\\n\\n- one\\n' > CHANGELOG.md; echo 1 > extra1; echo same > extra; git add -A; git commit -qm 'first'; git tag v1
./build.sh install PREFIX=$P
printf '# Changelog\\n\\n- two: a new word\\n- one\\n' > CHANGELOG.md; git rm -q extra1; echo 2 > extra2; echo other > extra; git add -A; git commit -qm 'second'; git tag v2" str_cat sh-ok
end

#go [*, script | script_len] -> [*]
# The shell's lines, `up` being the installed l2 upgrade.
word go let a n in ENV "up() { $P/bin/l2 upgrade \"$@\"; }; " str_cat a n str_cat sh end end

const STATE "; cat $V; { ls $P/bin; ls $P/share; } | tr '\\n' ' '; cat $P/bin/extra"

@timeout 900000
test "check, upgrade, and back"
    prepared
    "up --check" STATE str_cat go ok
    out "installed: " assert-contains out "  first\n" assert-contains out "newest:    " assert-contains out "  second\n" assert-contains
    out "What is new (CHANGELOG.md):\n  - two: a new word\n\n" assert-contains out "- one" assert-not-contains
    out "v1\n" assert-contains out "extra extra1 l2" assert-contains out "same\n" assert-ends-with
    "up" go code 1 assert= err "--yes installs it" assert-contains
    "up --yes" STATE str_cat go ok
    out "l2 v2 is installed; the version before is kept (l2 upgrade --rollback)\nv2\n" assert-contains
    out "extra extra2 l2" assert-contains out "l2-previous" assert-contains out "other\n" assert-ends-with
    out "l2-previous.new" assert-not-contains
    "up -y; cd prefix && cat share/l2/INSTALL && ls ../.cache/l2/upgrade" go ok
    out "it is the newest version\n" assert-contains out "files " assert-contains out "\nbranch main\n" assert-contains out "stage" assert-not-contains
    "echo 'import stdlib.sl word main 5 puti cr 0 end' > p.sl; $P/bin/l2 run p.sl; up --rollback" STATE str_cat go ok
    out "5\nv1 is installed again" assert-starts-with
    out "v1\nextra extra1 l2" assert-contains out "same\n" assert-ends-with
    "up --rollback" STATE str_cat go ok
    out "v2\nextra extra2 l2" assert-contains out "other\n" assert-ends-with
    # (an older one by its name, and back to the newest)
    "up --to v1 --yes" STATE str_cat go ok out "\nv1\nextra extra1 l2" assert-contains
    "up --yes" STATE str_cat go ok out "\nv2\nextra extra2 l2" assert-contains
    "up --to v9 --check" go code 1 assert= err "the repository has no v9" assert-contains
    # (a subject that is a text is cut)
    "cd repo; git commit -q --allow-empty -m \"third $(seq -s ' ' 200)\"; cd ..; up --check" go ok
    out " 26 2...\n" assert-contains out "The commits:\n  third 1 2" assert-contains out " 40" assert-not-contains
end

@timeout 900000
test "the old version stays when the new one is no good"
    prepared
    "cd repo; touch nobuild; git add -A; git commit -qm bad; git tag v3; cd ..; up --yes" STATE str_cat "; ls .cache/l2/upgrade" str_cat go
    err "the new version does not build: the old one stays" assert-contains
    out "\nv1\nextra extra1 l2 l2 same\n" assert-contains
    "cd repo; git rm -qf nobuild; touch norun; git add -A; git commit -qm worse; git tag v4; cd ..; up --yes" STATE str_cat go
    err "the new version does not run: the old one stays" assert-contains
    out "\nv1\nextra extra1 l2 l2 same\n" assert-contains
    "up --rollback" go code 1 assert= err "no version before this one is kept" assert-contains
    # (a directory of the prefix that cannot be written: nothing is changed;
    # root may write in any: for it the directory is not there)
    "cd repo; git rm -qf norun; git commit -qm good; git tag v5; cd ..; chmod a-w $P/lib; [ ! -w $P/lib ] || mv $P/lib lib.away; up --yes" STATE str_cat
    "; [ ! -d lib.away ] || mv lib.away $P/lib; chmod u+w $P/lib" str_cat go
    err "you may not write in " assert-contains out "v1\nextra extra1 l2 l2 same\n" assert-contains
    "up --yes" STATE str_cat go ok out "\nv5\nextra extra2 l2" assert-contains
end

@timeout 900000
test "who upgrades what"
    prepared
    "sed -i 's/^by .*/by deb/' $P/share/l2/INSTALL; up" go code 1 assert= err "is a Debian package" assert-contains
    "sed -i 's/^by .*/by pacman/' $P/share/l2/INSTALL; up" go code 1 assert= err "makepkg" assert-contains
    "sed -i 's/^by .*/by build.sh/' $P/share/l2/INSTALL; mv prefix moved; moved/share/l2/l2 upgrade" go code 1 assert= err "the installation was moved" assert-contains
    "mv moved prefix; rm $P/share/l2/INSTALL; up" go code 1 assert= err "does not say where it came from" assert-contains
    "build/l2" root-path cmd_new "upgrade" cmd_arg run code 1 assert= err "from a checkout: git pull and ./build.sh" assert-contains
    # (an installed commit the repository has not, and one it has not merged)
    "cd repo; ./build.sh install PREFIX=$P; cd ..; git clone -q repo other; cd repo; echo x > x; git add x; git commit -qm mine; rm -rf $P; ./build.sh install PREFIX=$P; cd ..; up --check --from other; up --yes --from other" go
    code 1 assert= out "which the repository does not have" assert-contains err "--force installs it all the same" assert-contains
    "up --yes --force --from other; grep url $P/share/l2/INSTALL; up --nothing" go
    code 2 assert= out "/other\n" assert-ends-with out "l2 v2 is installed" assert-contains err "unknown argument --nothing" assert-contains
end
