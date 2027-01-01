# toml.sl: what a file gives, and what is refused and where.
import stdlib.sl
import toml.sl
import json.sl
import strbuf.sl

[* | text:str] -> [*]
word show
    toml_parse let doc in
        doc 0 == if
            toml_error_line swap int>str write_buf ":" write_buf int>str write_buf " " write_buf toml_error puts ret
        end
        256 strbuf_new doc json_emit let sb in sb strbuf_str puts sb strbuf_free end
        doc json_free
    end
end

word main
    "title = \"demo\"  # a comment\n\n[server]\nports = [80, 443,]\nhost.name = 'a\\b'\nhost.\"the port\" = 0x1F\n" show
    "[[fruit]]\nname = \"apple\"\n[fruit.look]\nred = true\n[[fruit.kind]]\nn = 1\n[[fruit.kind]]\nn = 2\n[[fruit]]\nname = \"pear\"\n" show
    "a = { b = 1, c.d = +2_000,\n  e = [ {}, [1.5, -1e3] ], # more\n}\n" show
    "s = \"\"\"\nx \\\n    y\\tz \\u00e9 \\x41\"\"\"\"\nl = '''one\n''two'''\n" show
    "i = -9223372036854775808\no = 0o17\nb = 0b1010\nf = -0.5\nbig = 1e+1000\nn = -inf\n" show
    "d = 2027-02-28 08:30z\nt = 07:32:00.5\nday = 2024-02-29\nz = 1979-05-27T00:32:00-07:00\n" show
    "" show
    # (a header may come after the one below it)
    "[a.b]\nx = 1\n[a]\ny = 2\n" show

    "d = 2027-02-28\ns = '2027-02-28'" toml_parse let doc in
        doc if doc "d" json_get toml_date? puti doc "s" json_get toml_date? puti cr end
        doc json_free
    end

    "a = 1\na = 2\n" show
    "[a]\n[b]\n[a]\n" show
    "a = {}\na.b = 1\n" show
    "a = [1]\n[[a]]\n" show
    "a.b.c = 1\n[a]\n" show
    "a = 1 b = 2" show
    "a = [1 2]" show
    "a = 9223372036854775808" show
    "a = 012" show
    "a = 1__2" show
    "day = 2027-02-29" show
    "a = \"x\ny\"" show
    "a = \"\\q\"" show
    "a = \"\xff\"" show
    "a =\n" show
    "= 1" show
    "a = \"\"\"never" show
    600 strbuf_new "a = " strbuf_append let sb in
        600 for sb "[" strbuf_append drop end
        sb strbuf_str show
        sb strbuf_free
    end
    0
end
