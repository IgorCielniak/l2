# Names made by the defining words of libraries (forms_def.sl, hook.sl,
# stack.sl, enum.sl, template.sl) no file has imported before this one.
import ../../../stdlib/stdlib.sl
import forms_def.sl
import ../../../stdlib/lang/hook.sl
import ../../../stdlib/stack.sl
import ../../../stdlib/lang/enum.sl
import ../../../stdlib/lang/gvars.sl

global count
pair ab 1 2
pair __cd 3 4
stack pts 8
stack fds:Fd 2
stack __kept:Fd 2
# Called with each number.
[* | int] -> [*]
hook told
[* | int] -> [*]
hook __noted
enum Side left right end
private
    pair ef 5 6
    stack own 2
    [* | int] -> [*]
    hook inner
    word show puti " " write_buf end
    word pair_local 7 let pair in pair end end
end

word lib_run
    ab puti puti un-ab puti puti 2 ab? puti cr
    __cd puti puti un-__cd puti puti 9 __cd? puti cr
    ef puti puti un-ef puti puti pair_local puti cr
    1 >pts 2 >pts pts@ puti pts> pts> + puti pts.depth puti cr
    1 as Fd >__kept __kept@ as int puti __kept> as int puti 8 >own own@ puti own> puti cr
    &show is told &show is __noted &show is inner
    10 told 11 __noted 12 inner cr
end
