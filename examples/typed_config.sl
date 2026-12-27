# typed_config - a configuration file whose types the compiler makes
#
#   l2s examples/typed_config.sl -o typed_config
#   ./typed_config                       # the file it was compiled with
#   ./typed_config my.json               # another one, checked against its types
#
# import-json reads typed_config.json while this file is compiled: `Config` is a
# struct with the fields of the file, so `c.server.prot@` is an error of the
# compiler and not a surprise at run time.  What a sample cannot say stands after
# it: the port's range, the log level as an enum, a field that may be missing.
#
# A file that does not fit is refused with the place and what was expected:
#   error: my.json:4:43: server.port: expected an int from 0 to 65535, got 80800

import stdlib.sl
import enum.sl
import import_data.sl
import short_circuit.sl

enum Level debug info warn end

import-json "typed_config.json" as Config with
    server.port u16
    log_level Level
    +server.workers int?
end

#show_user [* | u:Config.Users] -> [*]
word show_user
    let u:Config.Users in
        u.id@ puti ". " write_buf u.name@ write_buf
        # (a field some of the users do not have)
        u.mail?@ if " <" write_buf u.mail@ write_buf ">" write_buf end
        u.admin?@ and-if u.admin@ end if " (admin)" write_buf end
        cr
    end
end

word main
    # Config.sample is the text of the file the program was compiled with
    argc 1 > if 1 argv@ dup strlen Config.load else Config.sample Config.parse end
    exit_if_error
    let c:Config in
        c.name@ write_buf " on " write_buf c.server.host@ write_buf ":" write_buf c.server.port@ puti
        ", log level " write_buf c.log_level@ Level.name puts
        c.features.count@ for i in "  feature " write_buf i c.features@[] puts end
        c.users.count@ for i in "  user " write_buf i c.users[] show_user end

        # changed, and written as it would be saved (c PATH Config.save)
        9000 c.server.port!  4 c.server.workers!  1 as flag c.server.workers?!
        256 strbuf_new c Config.text let sb in
            sb strbuf_str write_buf
            sb strbuf_free
        end
        c Config.free
    end
    0
end
