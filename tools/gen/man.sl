# Writes the man pages: l2s(1) from l2s's option table (selfhost/l2s
# --help) and l2(1) from the l2 driver's usage text (build/l2 --help,
# tools/l2/main.sl).
#
#   build/gen_man [OUT_DIR]      # default build/man (./build.sh man)

import stdlib.sl
import str.sl
import strbuf.sl
import dyn_arr.sl
import fs.sl
import process.sl
import regex.sl
import lang/short_circuit.sl
import lang/is.sl

global gm_root
global gm_root_n

# The repository: the directory above build/, where the executable is.
[*] -> [*]
word set-root
    "/proc/self/exe" realpath
    if
        2drop "."
    else
        path_dir path_dir
    end
    gm_root_n! gm_root!
end

[*, rel:ptr | rel_len:int] -> [*, addr:ptr | len:int]
word root-path gm_root @ gm_root_n @ 2swap path_join end

# The message on stderr, and exit status 1.
[*, addr:ptr | len:int] -> [*]
word fail-run eputs 1 exit end

# The output of ROOT/REL ARG (a new string); a failure ends the run.
[*, rel:ptr, rel_len:int, arg:ptr | arg_len:int] -> [*, addr:ptr | len:int]
word capture
    let ra rn aa an in
        ra rn root-path cmd_new aa an cmd_arg
        dup cmd_capture
        let cmd oa on ea en code in
            code 0 != if "gen_man: " ra rn str_cat " " str_cat aa an str_cat " failed" str_cat fail-run end
            ea en str_free cmd cmd_free
            oa on
        end
    end
end

# The text appended for roff: \ as \e, - as \-, and \& before a . or ' at
# the start of a line.
[*, sb:ptr, text:ptr | text_len:int] -> [* | sb:ptr]
word roff
    let sb ta tn in
        sb
        tn for i in
            ta i + u8@
            let c in
                c 92 == if
                    "\\e" strbuf_append
                else
                    c 45 == if
                        "\\-" strbuf_append
                    else
                        c is? [46 | 39] ta i line-start? and if
                            "\\&" strbuf_append
                        end
                        c strbuf_append_char
                    end
                end
            end
        end
    end
end

# Whether byte i of the text starts a line.
[*, text:ptr | i:int] -> [* | bool]
word line-start?
    dup 0 == if 2drop 1 ret end
    + 1 - u8@ 10 ==
end

[*, sb:ptr, addr:ptr | len:int] -> [* | sb:ptr]
word line strbuf_append 10 strbuf_append_char end

[*, sb:ptr, addr:ptr | len:int] -> [* | sb:ptr]
word roff-line roff 10 strbuf_append_char end

# \fBTEXT\fR (the text for roff) and a newline.
[*, sb:ptr, addr:ptr | len:int] -> [* | sb:ptr]
word bold-line
    let sb ta tn in
        sb "\\fB" strbuf_append ta tn roff "\\fR" line
    end
end

# The commit l2s prints with --version (its second word).
[*] -> [*, addr:ptr | len:int]
word version
    "selfhost/l2s" "--version" capture split_ws
    dup strlist_len 2 < if "gen_man: selfhost/l2s --version printed no version" fail-run end
    1 strlist_get str_copy
end

[*, sb:ptr, name:ptr, name_len:int, version:ptr | version_len:int] -> [* | sb:ptr]
word header
    let sb na nn va vn in
        sb ".TH " strbuf_append na nn strbuf_append " 1 \"\" \"l2 " strbuf_append va vn strbuf_append
        "\" \"User Commands\"" line
    end
end

# Whether the help line starts an option ("  -x ..."), not prose that
# starts with one.
[*, line:ptr | line_len:int] -> [* | bool]
word option-spec?
    let la ln in
        ln 3 < if 0 ret end
        la 2 "  " streq la 2 + u8@ 45 == and
        ln 3 > if la 3 + u8@ 32 != else 1 end and
        not if 0 ret end
        la 2 + ln 2 - spec-end
        let sn in
            la 2 + sn "-[A-Za-z0-9-]+[.:;]" regex_matches? not
        end
    end
end

# Where the first run of two spaces is (the text's length without one).
[*, text:ptr | text_len:int] -> [* | n:int]
word spec-end
    let ta tn in
        tn
        tn 1 - for i in
            ta i + 2 "  " streq if dup tn == if drop i end end
        end
    end
end

# The l2s page (a new string).
[*, version:ptr | version_len:int] -> [*, addr:ptr | len:int]
word l2s-page
    let va vn in
        4096 strbuf_new "L2S" va vn header
        ".SH NAME" line "l2s \\- the L2 compiler" line
        ".SH SYNOPSIS" line ".B l2s" line ".I SOURCE.sl" line
        "[\\fIoptions\\fR] [\\fB\\-\\-\\fR \\fIprogram arguments\\fR]" line
        ".SH DESCRIPTION" line
        "l2s compiles an L2 program (SOURCE.sl and what it imports) to an x86-64 Linux executable, a shared or static library, an object, or a module with its importable interface. It is written in L2 and compiles itself."
        roff-line
        ".SH OPTIONS" line
        "selfhost/l2s" "--help-all" capture lines
        let sb ls in
            # (each option: its spec in bold, then its description, the
            # rest of its first line and its continuation lines joined)
            0 0 0
            let spec specn desc in
                ls strlist_len for j in
                    j ls swap strlist_get
                    let la ln in
                        la ln option-spec? if
                            spec if sb spec specn desc emit-option drop end
                            la 2 + ln 2 - 2dup spec-end
                            let ta tn sn in
                                ta sn str_copy specn! spec!
                                desc if desc strbuf_free end
                                256 strbuf_new ta sn + tn sn - trim strbuf_append desc!
                            end
                        else
                            spec ln 4 >= and if
                                la 4 "    " streq la ln trim nip 0 > and if
                                    desc dup strbuf_len 0 > if 32 strbuf_append_char end
                                    la ln trim strbuf_append drop
                                else
                                    sb spec specn desc emit-option drop 0 spec!
                                end
                            else
                                spec if sb spec specn desc emit-option drop 0 spec! end
                            end
                        end
                    end
                end
                spec if sb spec specn desc emit-option drop end
                desc if desc strbuf_free end
            end
            sb
        end
        ".SH ENVIRONMENT" line
        "L2_BACKEND" "native (the default) or nasm: the assembler and ELF writer, as --backend." env-entry
        "L2_CACHE_DIR" "a build cache shared between build directories and checkouts." env-entry
        "L2_CACHE_MAX_MB"
        "the build cache's size limit in MB (default 512, 0: none); least recently used entries go first." env-entry
        "L2_PREFIX_IMAGE"
        "off: no images of a program's imports in the build cache; check: each compile that uses one is compared with a compile from nothing; wait: l2s ends after its image is written." env-entry
        "L2_ROOT" "the directory holding stdlib/ (default: where the compiler was built or installed)." env-entry
        "NO_COLOR" "diagnostics without colour." env-entry
        ".SH EXIT STATUS" line
        "0 on success, 1 when the compile fails, 2 for a usage error; with --run, the program's exit status (128+N when it dies of signal N)."
        roff-line
        ".SH SEE ALSO" line "\\fBl2\\fR(1), \\fBnasm\\fR(1), \\fBld\\fR(1)" line
        strbuf_detach
    end
end

# One option's entry; frees the spec (its string) and empties DESC.
[*, sb:ptr, spec:ptr, spec_len:int | desc:ptr] -> [* | sb:ptr]
word emit-option
    let sb sa sn d in
        sb ".TP" line sa sn bold-line d strbuf_str roff-line
        sa sn str_free d strbuf_reset drop
    end
end

[*, sb:ptr, name:ptr, name_len:int, desc:ptr | desc_len:int] -> [* | sb:ptr]
word env-entry
    let sb na nn da dn in
        sb ".TP" line na nn bold-line da dn roff-line
    end
end

# Whether the usage line is a command's ("    l2 ...").
[*, line:ptr | line_len:int] -> [* | bool]
word command?
    dup 7 < if 2drop 0 ret end drop 7 "    l2 " streq
end

# The l2 page (a new string): the commands, then the prose of the usage
# text, a paragraph each.
[*, version:ptr | version_len:int] -> [*, addr:ptr | len:int]
word l2-page
    let va vn in
        4096 strbuf_new "L2" va vn header
        ".SH NAME" line "l2 \\- the L2 toolchain's entry point" line
        ".SH SYNOPSIS" line ".B l2" line ".I COMMAND" line "[\\fIarguments\\fR]" line
        ".SH COMMANDS" line
        "build/l2" "--help" capture trim lines
        let sb ls in
            # (a command's continuation lines, indented further, join its
            # description)
            0 0 0
            let cmd cn desc in
                ls strlist_len for j in
                    j ls swap strlist_get
                    let la ln in
                        la ln command? if
                            cmd if sb cmd cn desc emit-command drop end
                            la 4 + ln 4 - 2dup spec-end
                            let ta tn sn in
                                sn cn! ta cmd!
                                desc if desc strbuf_free end
                                256 strbuf_new ta sn + tn sn - trim strbuf_append desc!
                            end
                        else
                            cmd la ln trim nip 0 > and ln 8 > and and-if
                                la 8 "        " streq
                            end
                            if
                                desc 32 strbuf_append_char la ln trim strbuf_append drop
                            else
                                cmd if sb cmd cn desc emit-command drop 0 cmd! end
                            end
                        end
                    end
                end
                cmd if sb cmd cn desc emit-command drop end
                desc if desc strbuf_free end
            end
            sb ".SH DESCRIPTION" line drop
            # (the prose: what follows the first empty line, but the
            # commands and their continuation lines)
            256 strbuf_new 0 0
            let para seen_ inside in
                ls strlist_len for j in
                    j ls swap strlist_get
                    let la ln in
                        la ln command? if
                            1 inside!
                        else
                            inside la 8 "        " streq ln 8 > and and if
                                # (a command's continuation)
                            else
                                0 inside!
                                la ln trim nip 0 == if
                                    seen_ para strbuf_len 0 > and if sb para emit-para drop end
                                    1 seen_!
                                else
                                    seen_ if
                                        para dup strbuf_len 0 > if 32 strbuf_append_char end
                                        la ln trim strbuf_append drop
                                    end
                                end
                            end
                        end
                    end
                end
                para strbuf_len 0 > if sb para emit-para drop end
                para strbuf_free
            end
            ls strlist_free
            sb
        end
        ".SH SEE ALSO" line "\\fBl2s\\fR(1)" line
        strbuf_detach
    end
end

# One command's entry; empties DESC.
[*, sb:ptr, cmd:ptr, cmd_len:int | desc:ptr] -> [* | sb:ptr]
word emit-command
    let sb ca cn d in
        sb ".TP" line ca cn bold-line d strbuf_str roff-line
        d strbuf_reset drop
    end
end

# One paragraph of prose; empties PARA.
[*, sb:ptr | para:ptr] -> [* | sb:ptr]
word emit-para
    let sb p in
        sb p strbuf_str roff-line ".PP" line
        p strbuf_reset drop
    end
end

[*, dir:ptr, dir_len:int, name:ptr, name_len:int, text:ptr | text_len:int] -> [*]
word write
    let da dn na nn ta tn in
        da dn na nn path_join ta tn file_write
        0 < if "gen_man: cannot write " na nn str_cat fail-run end
    end
end

word main
    set-root
    argc 1 > if 1 arg else "build/man" root-path end
    "man1" path_join str_copy
    let da dn in
        da dn mkdir_p 0 < if "gen_man: cannot create " da dn str_cat fail-run end
        version
        let va vn in
            da dn "l2s.1" va vn l2s-page write
            da dn "l2.1" va vn l2-page write
        end
        "[info] wrote " da dn str_cat "/l2s.1 and l2.1" str_cat puts
    end
    0
end
