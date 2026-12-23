# The compiler under test (support.sl's l2c-path) reports errors as
# recorded in tools/goldens/test_c_diagnostics.json (l2s's reports, the
# same as l2c's from when they matched the Python compiler's): the codes,
# messages, locations, source excerpts, notes and help, several parse
# errors per compile (at most 20), then the count.  Warnings, notes and the
# redefinition reports are checked too.
#
# The cases are tools/diagnostic_cases/*.sl (a `# flags:` line gives a
# case its compiler flags) and the test suite's tests that expect a
# compile error (a tests/**/X.meta.json with expect_compile_error and no
# compile_args).  Each is compiled from the root with --no-artifact (and
# L2_ROOT set to the root); its report is the lines of stderr that are part
# of one (report-line?), white space at their ends removed, an assembler's
# failure reduced to its code, and the root's path written as <root>.
#
#   selfhost/l2s tools/l2tests/test_c_diagnostics.sl -o build/l2tests/test_c_diagnostics
#   build/l2tests/test_c_diagnostics

import ./parity_support.sl

#cases [*] -> [* | sl]
# The cases' paths from the root: tools/diagnostic_cases/*.sl, then the
# tests expecting a compile error, each in name order.
word cases
    "tools/diagnostic_cases" ".sl" files-in
    "tests" ".meta.json" files-under
    with sl metas in
        metas @ strlist_len upto
            metas @ swap strlist_get
            with m mn in
                m @ mn @ file_read if json_parse else 2drop 0 end
                dup "expect_compile_error" meta? swap "compile_args" meta? not and if
                    sl @ m @ mn @ 10 - ".sl" str_cat strlist_push sl swap !
                end
            end
        end
        sl @
    end
end

#flags-of [*, source | source_len] -> [* | sl]
# A case's compiler flags: the words of its first line starting with
# "# flags:" (none when it has no such line).
word flags-of
    file_read not if 2drop strlist_new ret end
    py-lines
    0 0 with sl a n in
        sl @ strlist_len upto
            sl @ swap strlist_get
            2dup "# flags:" starts_with? a @ 0 == and if n swap ! a swap ! else 2drop end
        end
        a @ if a @ 8 + n @ 8 - split_ws else strlist_new end
    end
end

#space-byte? [* | byte] -> [* | flag]
# Whether the byte is white space to Python (an ASCII one: \t \n \v \f \r,
# \x1c to \x1f, the space).
word space-byte? dup 128 < swap py-space? and end

#gutter? [*, addr | len] -> [* | flag]
# Whether the line is a source excerpt's (r"\s+\d* \|(?! *$)"): white
# space, a line number or none, " |", then something other than spaces.
word gutter?
    0 with s n k in
        # the white space, then the digits
        begin
            k @ n @ >= if break end
            s @ k @ + c@ space-byte? not if break end
            k k @ 1 + !
        again
        k @ 0 == if 0 ret end
        k @ n @ < if s @ k @ + c@ is_digit? else 0 end
        if
            begin
                k @ n @ >= if break end
                s @ k @ + c@ is_digit? not if break end
                k k @ 1 + !
            again
            k @ n @ < if s @ k @ + c@ 32 == else 0 end not if 0 ret end
            k k @ 1 + !
        else
            # (no number: the white space's last byte is the space before |)
            k @ 2 < if 0 ret end
            s @ k @ 1 - + c@ 32 != if 0 ret end
        end
        k @ n @ < if s @ k @ + c@ 124 == else 0 end not if 0 ret end
        # what follows the | is not only spaces
        s @ k @ 1 + + n @ k @ 1 + -
        with r rn in
            0 rn @ upto r @ swap + c@ 32 != or end
        end
    end
end

global __report_re

#report-line? [*, addr | len] -> [* | flag]
# Whether the line of stderr is part of a report: c_diagnostics_parity.py's
# pattern r"^((error|warning|note)(\[[^\]]*\])?: |  --> |tried:$|  - |\s+\d* \|(?! *$)|\s+= help: |\d+ (error|warning)\(s\).* emitted|\[(warn|note)\] )".
word report-line?
    __report_re @ 0 == if
        "^((error|warning|note)(\\[[^\\]]*\\])?: |  --> |tried:$|  - |\\s+= help: |\\d+ (error|warning)\\(s\\).* emitted|\\[(warn|note)\\] )"
        0 regex_compile __report_re swap !
    end
    2dup gutter? if 2drop 1 ret end
    __report_re @ -rot regex_search
end

#diagnostics [*, rel | rel_len] -> [*, addr | len]
# The report of compiling the case (its path from the root) with
# --no-artifact and its flags.
word diagnostics
    with p pn in
        l2s "L2_ROOT" root cmd_env
        p @ pn @ cmd_arg "--no-artifact" cmd_arg
        p @ pn @ flags-of
        with fl in fl @ strlist_len upto fl @ swap strlist_get cmd_arg end end
        300000 cmd_timeout run
        err py-lines
        with sl in
            strlist_new
            sl @ strlist_len upto
                sl @ swap strlist_get
                2dup report-line? if
                    2dup "error[ct-asm-failed]:" starts_with? if
                        2drop "error[ct-asm-failed]:"
                    else py-rstrip end
                    rel-root strlist_push
                else 2drop end
            end
            join-lines
        end
    end
end

# The cases are split among four tests, which run at once.
@timeout 600000
test-each "reports as recorded" ( 0 ) ( 1 ) ( 2 ) ( 3 )
    cases
    with shard sl in
        sl @ strlist_len 0 assert>
        sl @ strlist_len upto
            with i in
                i @ shard @ 4 shard? if
                    sl @ i @ strlist_get
                    with c cn in
                        c @ cn @ diagnostics
                        # (the case reports something)
                        dup 0 == if c @ cn @ ": no report" str_cat "" assert-str= end
                        with t tn in "test_c_diagnostics" c @ cn @ t @ tn @ golden-each end
                    end
                end
            end
        end
    end
end
