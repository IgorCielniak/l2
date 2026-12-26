# The status line with the load of the machine, its memory and the battery.
# Where there is no battery (or a file cannot be read) nothing is shown.

import libs/mux_api.sl

const BATTERY "/sys/class/power_supply/BAT0/"

#line-of [* | path:str] -> [* | text:str]
# The first line of a file, "" when it cannot be read.
word line-of file_read if '\n' str_cut drop 2drop else 2drop "" end end

#colour [*, value:int, warn:int | bad:int] -> [* | style:str]
word colour
    let v warn bad in
        v bad >= if "#[fg=red,bold]" elif v warn >= if "#[fg=yellow]" else "" end
    end
end

"load" 5000 q( "/proc/loadavg" line-of ' ' str_cut drop 2drop ) status-part

#meminfo [* | name:str] -> [* | kib:int]
word meminfo
    let name:str in
        "/proc/meminfo" file_read ignore lines let all in
            all strlist_len for i in
                all i strlist_get let line:str in
                    line name starts_with? if line split_ws 1 strlist_get parse_int drop ret end
                end
            end
        end
        0
    end
end

"memory" 5000 q(
    "MemTotal:" meminfo "MemAvailable:" meminfo let all free_ in
        all 0 == if "" else
            all free_ - 100 * all / let used in used 80 95 colour used "%s%d%%#[default]" sprintf end
        end
    end
) status-part

"battery" 30000 q(
    BATTERY "capacity" str_cat line-of parse_int let left ok in
        ok not if "" else
            BATTERY "status" str_cat line-of "Charging" streq if "+" else "" end
            100 left - 80 95 colour left 2swap let sign:str style:str n in
                style n sign " %s%d%%%s#[default]" sprintf
            end
        end
    end
) status-part

"status-interval" "5" set
"status-right" "#{load} #{memory}#{battery} %H:%M" set
