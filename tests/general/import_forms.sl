# import ... as, import ... only and private names for the names a library's
# defining words make (ct-parser-register-definition-form): NAME, NAME.WORD and
# those made from it (>NAME, NAME>, un-NAME).
import stdlib.sl
import import_helpers/forms_lib.sl as m
import import_helpers/forms_lib.sl only pts ab un-ab Side count
import import_helpers/forms_lib.sl as A only fds told lib_run >pts
import hook.sl

# names forms_lib.sl keeps for itself
stack own 1
word ef 100 end
word un-ef 101 end

#less [* | x:int] -> [*]
word less 1 - puti cr end

word main
    m.lib_run A.lib_run
    # a stack each
    3 >m.pts 4 >pts 5 >A.pts
    m.pts@ puti m.pts> puti m.pts.depth puti pts@ puti pts> puti pts.depth puti cr
    2 as Fd >A.fds A.fds> as int puti A.fds.depth puti cr
    m.ab puti puti un-m.ab puti puti 3 m.ab? puti ab puti puti un-ab puti puti 1 ab? puti cr
    m.Side.right as int puti Side.left Side.name write_buf cr
    20 m.told &less is m.told 20 m.told cr
    20 A.told &m.told is A.told 30 A.told
    5 count! 2 count+! count @ puti m.count @ puti cr
    6 >own own> puti ef puti un-ef puti cr
    0
end
