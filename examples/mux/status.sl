# The status line with the load of the machine, its memory and the battery.
# Where there is no battery (or a file cannot be read) nothing is shown.

import tools/mux/api.sl

# These run for as long as the multiplexer does, so they keep no memory: a file
# is read into `read_`, a text is written into `said_`.
sized_global read_ 4096
sized_global said_ 64

# The file's text, good until the next one is read; "" when it cannot be read.
[* | path:str] -> [* | text:str]
word text-of read_ 4096 file_read_into ignore read_ swap end

[* | path:str] -> [* | line:str]
word line-of text-of '\n' str_cut drop 2drop end

[*, value:int, warn:int | bad:int] -> [* | style:str]
word colour
    let v warn bad in
        v bad >= if "#[fg=red,bold]" elif v warn >= if "#[fg=yellow]" else "" end
    end
end

"load" 5000 q( "/proc/loadavg" line-of ' ' str_cut drop 2drop ) status-part

[* | name:str] -> [* | kib:int]
word meminfo
    let name:str in
        "/proc/meminfo" text-of let all:str in
            all name index_of let at in
                at 0 < if 0 ret end
                all.ptr at + name.len + all.len at - name.len - ltrim ' ' str_cut drop 2drop parse_int drop
            end
        end
    end
end

"memory" 5000 q(
    "MemTotal:" meminfo "MemAvailable:" meminfo let all free_ in
        all 0 == if "" else
            all free_ - 100 * all / let used in
                said_ dup 64 used 80 95 colour used "%s%d%%#[default]" bprintf
            end
        end
    end
) status-part

"battery" 30000 q(
    "/sys/class/power_supply/BAT0/capacity" line-of parse_int let left ok in
        ok not if "" else
            "/sys/class/power_supply/BAT0/status" line-of "Charging" streq if "+" else "" end
            100 left - 80 95 colour left let sign:str style:str n in
                said_ dup 64 style n sign " %s%d%%%s#[default]" bprintf
            end
        end
    end
) status-part

"status-interval" "5" set
"status-right" "#{load} #{memory}#{battery} %H:%M" set
