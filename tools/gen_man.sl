# Writes the man pages: l2c(1) from l2c's option table (build/l2c --help,
# which l2s's options follow) and l2(1) from the l2 driver's usage text
# (build/l2 --help, tools/l2.sl).
#
#   build/gen_man [OUT_DIR]      # default build/man (make man)

import stdlib.sl
import str.sl
import strbuf.sl
import dyn_arr.sl
import fs.sl
import process.sl
import regex.sl

global gm_root
global gm_root_n

#set-root [*] -> [*]
# The repository: the directory above build/, where the executable is.
word set-root
    "/proc/self/exe" realpath
    if
        2drop "."
    else
        path_dir path_dir
    end
    gm_root_n swap ! gm_root swap !
end

#root-path [*, rel | rel_len] -> [*, addr | len]
word root-path gm_root @ gm_root_n @ 2swap path_join end

#fail-run [*, addr | len] -> [*]
# The message on stderr, and exit status 1.
word fail-run eputs 1 exit end

#capture [*, rel, rel_len, arg | arg_len] -> [*, addr | len]
# The output of ROOT/REL ARG (a new string); a failure ends the run.
word capture
    with ra rn aa an in
        ra @ rn @ root-path cmd_new aa @ an @ cmd_arg
        dup cmd_capture
        with cmd oa on ea en code in
            code @ 0 != if "gen_man: " ra @ rn @ str_cat " " str_cat aa @ an @ str_cat " failed" str_cat fail-run end
            ea @ en @ str_free cmd @ cmd_free
            oa @ on @
        end
    end
end

#roff [*, sb, text | text_len] -> [* | sb]
# The text appended for roff: \ as \e, - as \-, and \& before a . or ' at
# the start of a line.
word roff
    with sb ta tn in
        sb @
        tn @ upto
            with i in
                ta @ i @ + c@
                with c in
                    c @ 92 == if
                        "\\e" strbuf_append
                    else
                        c @ 45 == if
                            "\\-" strbuf_append
                        else
                            c @ 46 == c @ 39 == or ta @ i @ line-start? and if
                                "\\&" strbuf_append
                            end
                            c @ strbuf_append_char
                        end
                    end
                end
            end
        end
    end
end

#line-start? [*, text | i] -> [* | flag]
# Whether byte i of the text starts a line.
word line-start?
    dup 0 == if 2drop 1 ret end
    + 1 - c@ 10 ==
end

#line [*, sb, addr | len] -> [* | sb]
word line strbuf_append 10 strbuf_append_char end

#roff-line [*, sb, addr | len] -> [* | sb]
word roff-line roff 10 strbuf_append_char end

#bold-line [*, sb, addr | len] -> [* | sb]
# \fBTEXT\fR (the text for roff) and a newline.
word bold-line
    with sb ta tn in
        sb @ "\\fB" strbuf_append ta @ tn @ roff "\\fR" line
    end
end

#version [*] -> [*, addr | len]
# The commit l2c prints with --version (its second word).
word version
    "build/l2c" "--version" capture split_ws
    dup strlist_len 2 < if "gen_man: build/l2c --version printed no version" fail-run end
    1 strlist_get str_copy
end

#header [*, sb, name, name_len, version | version_len] -> [* | sb]
word header
    with sb na nn va vn in
        sb @ ".TH " strbuf_append na @ nn @ strbuf_append " 1 \"\" \"l2 " strbuf_append va @ vn @ strbuf_append
        "\" \"User Commands\"" line
    end
end

#option-spec? [*, line | line_len] -> [* | flag]
# Whether the help line starts an option ("  -x ..."), not prose that
# starts with one.
word option-spec?
    with la ln in
        ln @ 3 < if 0 ret end
        la @ 2 "  " streq la @ 2 + c@ 45 == and
        ln @ 3 > if la @ 3 + c@ 32 != else 1 end and
        not if 0 ret end
        la @ 2 + ln @ 2 - spec-end
        with sn in
            la @ 2 + sn @ "-[A-Za-z0-9-]+[.:;]" regex_matches? not
        end
    end
end

#spec-end [*, text | text_len] -> [* | n]
# Where the first run of two spaces is (the text's length without one).
word spec-end
    with ta tn in
        tn @
        tn @ 1 - upto
            with i in
                ta @ i @ + 2 "  " streq if dup tn @ == if drop i @ end end
            end
        end
    end
end

#l2c-page [*, version | version_len] -> [*, addr | len]
# The l2c page (a new string).
word l2c-page
    with va vn in
        4096 strbuf_new "L2C" va @ vn @ header
        ".SH NAME" line "l2c \\- the L2 compiler written in C" line
        ".SH SYNOPSIS" line ".B l2c" line ".I SOURCE.sl" line
        "[\\fIoptions\\fR] [\\fB\\-\\-\\fR \\fIprogram arguments\\fR]" line
        ".SH DESCRIPTION" line
        "l2c compiles an L2 program (SOURCE.sl and what it imports) to an x86-64 Linux executable, a shared or static library, an object, or a module with its importable interface. l2s, the compiler written in L2, takes the same options and emits the same assembly."
        roff-line
        ".SH OPTIONS" line
        "build/l2c" "--help" capture lines
        with sb ls in
            # (each option: its spec in bold, then its description, the
            # rest of its first line and its continuation lines joined)
            0 0 0
            with spec specn desc in
                ls @ strlist_len upto
                    ls @ swap strlist_get
                    with la ln in
                        la @ ln @ option-spec? if
                            spec @ if sb @ spec @ specn @ desc @ emit-option drop end
                            la @ 2 + ln @ 2 - 2dup spec-end
                            with ta tn sn in
                                ta @ sn @ str_copy specn swap ! spec swap !
                                desc @ if desc @ strbuf_free end
                                256 strbuf_new ta @ sn @ + tn @ sn @ - trim strbuf_append desc swap !
                            end
                        else
                            spec @ ln @ 4 >= and if
                                la @ 4 "    " streq la @ ln @ trim nip 0 > and if
                                    desc @ dup strbuf_len 0 > if 32 strbuf_append_char end
                                    la @ ln @ trim strbuf_append drop
                                else
                                    sb @ spec @ specn @ desc @ emit-option drop spec 0 !
                                end
                            else
                                spec @ if sb @ spec @ specn @ desc @ emit-option drop spec 0 ! end
                            end
                        end
                    end
                end
                spec @ if sb @ spec @ specn @ desc @ emit-option drop end
                desc @ if desc @ strbuf_free end
            end
            sb @
        end
        ".SH ENVIRONMENT" line
        "L2_BACKEND" "native (the default), keystone or nasm: the assembler and ELF writer, as --backend." env-entry
        "L2_CACHE_DIR" "a build cache shared between build directories and checkouts." env-entry
        "L2_CACHE_MAX_MB"
        "the build cache's size limit in MB (default 512, 0: none); least recently used entries go first." env-entry
        "L2_ROOT" "the directory holding stdlib/ (default: where the compiler was built or installed)." env-entry
        "NO_COLOR" "diagnostics without colour." env-entry
        ".SH EXIT STATUS" line
        "0 on success, 1 when the compile fails, 2 for a usage error; with --run, the program's exit status (128+N when it dies of signal N)."
        roff-line
        ".SH SEE ALSO" line "\\fBl2\\fR(1), \\fBnasm\\fR(1), \\fBld\\fR(1)" line
        strbuf_detach
    end
end

#emit-option [*, sb, spec, spec_len | desc] -> [* | sb]
# One option's entry; frees the spec (its string) and empties DESC.
word emit-option
    with sb sa sn d in
        sb @ ".TP" line sa @ sn @ bold-line d @ strbuf_str roff-line
        sa @ sn @ str_free d @ strbuf_reset drop
    end
end

#env-entry [*, sb, name, name_len, desc | desc_len] -> [* | sb]
word env-entry
    with sb na nn da dn in
        sb @ ".TP" line na @ nn @ bold-line da @ dn @ roff-line
    end
end

#command? [*, line | line_len] -> [* | flag]
# Whether the usage line is a command's ("    l2 ...").
word command?
    dup 7 < if 2drop 0 ret end drop 7 "    l2 " streq
end

#l2-page [*, version | version_len] -> [*, addr | len]
# The l2 page (a new string): the commands, then the prose of the usage
# text, a paragraph each.
word l2-page
    with va vn in
        4096 strbuf_new "L2" va @ vn @ header
        ".SH NAME" line "l2 \\- the L2 toolchain's entry point" line
        ".SH SYNOPSIS" line ".B l2" line ".I COMMAND" line "[\\fIarguments\\fR]" line
        ".SH COMMANDS" line
        "build/l2" "--help" capture trim lines
        with sb ls in
            # (a command's continuation lines, indented further, join its
            # description)
            0 0 0
            with cmd cn desc in
                ls @ strlist_len upto
                    ls @ swap strlist_get
                    with la ln in
                        la @ ln @ command? if
                            cmd @ if sb @ cmd @ cn @ desc @ emit-command drop end
                            la @ 4 + ln @ 4 - 2dup spec-end
                            with ta tn sn in
                                cn sn @ ! cmd ta @ !
                                desc @ if desc @ strbuf_free end
                                256 strbuf_new ta @ sn @ + tn @ sn @ - trim strbuf_append desc swap !
                            end
                        else
                            cmd @ la @ ln @ trim nip 0 > and ln @ 8 > and if
                                la @ 8 "        " streq
                            else
                                0
                            end
                            if
                                desc @ 32 strbuf_append_char la @ ln @ trim strbuf_append drop
                            else
                                cmd @ if sb @ cmd @ cn @ desc @ emit-command drop cmd 0 ! end
                            end
                        end
                    end
                end
                cmd @ if sb @ cmd @ cn @ desc @ emit-command drop end
                desc @ if desc @ strbuf_free end
            end
            sb @ ".SH DESCRIPTION" line drop
            # (the prose: what follows the first empty line, but the
            # commands and their continuation lines)
            256 strbuf_new 0 0
            with para seen inside in
                ls @ strlist_len upto
                    ls @ swap strlist_get
                    with la ln in
                        la @ ln @ command? if
                            inside 1 !
                        else
                            inside @ la @ 8 "        " streq ln @ 8 > and and if
                                # (a command's continuation)
                            else
                                inside 0 !
                                la @ ln @ trim nip 0 == if
                                    seen @ para @ strbuf_len 0 > and if sb @ para @ emit-para drop end
                                    seen 1 !
                                else
                                    seen @ if
                                        para @ dup strbuf_len 0 > if 32 strbuf_append_char end
                                        la @ ln @ trim strbuf_append drop
                                    end
                                end
                            end
                        end
                    end
                end
                para @ strbuf_len 0 > if sb @ para @ emit-para drop end
                para @ strbuf_free
            end
            ls @ strlist_free
            sb @
        end
        ".SH SEE ALSO" line "\\fBl2c\\fR(1)" line
        strbuf_detach
    end
end

#emit-command [*, sb, cmd, cmd_len | desc] -> [* | sb]
# One command's entry; empties DESC.
word emit-command
    with sb ca cn d in
        sb @ ".TP" line ca @ cn @ bold-line d @ strbuf_str roff-line
        d @ strbuf_reset drop
    end
end

#emit-para [*, sb | para] -> [* | sb]
# One paragraph of prose; empties PARA.
word emit-para
    with sb p in
        sb @ p @ strbuf_str roff-line ".PP" line
        p @ strbuf_reset drop
    end
end

#write [*, dir, dir_len, name, name_len, text | text_len] -> [*]
word write
    with da dn na nn ta tn in
        da @ dn @ na @ nn @ path_join ta @ tn @ file_write
        0 < if "gen_man: cannot write " na @ nn @ str_cat fail-run end
    end
end

word main
    set-root
    argc 1 > if 1 arg else "build/man" root-path end
    "man1" path_join str_copy
    with da dn in
        da @ dn @ mkdir_p 0 < if "gen_man: cannot create " da @ dn @ str_cat fail-run end
        version
        with va vn in
            da @ dn @ "l2c.1" va @ vn @ l2c-page write
            da @ dn @ "l2.1" va @ vn @ l2-page write
        end
        "[info] wrote " da @ dn @ str_cat "/l2c.1 and l2.1" str_cat puts
    end
    0
end
