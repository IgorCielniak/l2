# users - the names of users and groups by their numbers, and back
#
#   1000 user_name 2dup puts str_free         # ada
#   "ada" user_id if puti cr else drop end    # 1000
#   "www" become_user                         # root's rights given up for good
#
# From /etc/passwd and /etc/group, read again by each call.  For many numbers read
# the file once and ask its text:
#
#   "/etc/passwd" file_read ... text st.uid@ id_name if ... end
#
# Only these files are looked at: users that a directory service knows (LDAP,
# systemd's) are not in them, and a container may have neither file.  A number
# without a name is shown as the number then, as ls does.

import stdlib.sl
import str.sl
import scan.sl
import fs.sl
import core/linux.sl
import errno.sl
import lang/short_circuit.sl

# The number in a line's rest behind the name (x:ID:...).
[* | rest:str] -> [*, id:int | ok:bool]
word __users_number ':' str_cut drop 2swap 2drop ':' str_cut drop 2drop parse_int end

# The name with the number in a text like /etc/passwd or /etc/group (NAME:x:ID:...):
# a part of the text, "" when no line has it.
[*, text:str | id:int] -> [*, name:str | found:bool]
word id_name
    let text:str id in
        while text.len do
            text scan_line text! ':' str_cut drop let name:str rest:str in
                rest __users_number swap id == and if name 1 ret end
            end
        end
        "" 0
    end
end

# The number of the name in such a text; 0 0 when no line has it.
[*, text:str | name:str] -> [*, id:int | found:bool]
word name_id
    let text:str name:str in
        while text.len do
            text scan_line text! ':' str_cut drop let its:str rest:str in
                its name streq if rest __users_number ret end
            end
        end
        0 0
    end
end

# The file's text (a new string), "" when it cannot be read.
[* | path:str] -> [* | text:str]
word __users_text file_read not if 2drop "" str_copy end end

[*, id:int | path:str] -> [* | name:str]
word __users_name
    __users_text let id text:str in
        text id id_name if str_copy else 2drop id int>str str_copy end
        text str_free
    end
end

# The user's name, or the number as text when it has none (a new string).
[* | uid:int] -> [* | own name:str]
word user_name "/etc/passwd" __users_name end
must-use

# The group's name, or the number as text when it has none (a new string).
[* | gid:int] -> [* | own name:str]
word group_name "/etc/group" __users_name end
must-use

[*, name:str | path:str] -> [*, id:int | found:bool]
word __users_id
    __users_text let name:str text:str in text name name_id text str_free end
end

# The number of the user with the name.
[* | name:str] -> [*, uid:int | found:bool]
word user_id "/etc/passwd" __users_id end

# The number of the group with the name.
[* | name:str] -> [*, gid:int | found:bool]
word group_id "/etc/group" __users_id end

# The number of the user's own group.
[* | name:str] -> [*, gid:int | found:bool]
word user_group_id
    "/etc/passwd" __users_text let name:str text:str in
        defer text str_free end
        text let rest:str in
            while rest.len do
                rest scan_line rest! ':' str_cut drop let its:str fields:str in
                    # (x:UID:GID:...)
                    its name streq if
                        fields ':' str_cut drop 2swap 2drop ':' str_cut drop 2swap 2drop
                        ':' str_cut drop 2drop parse_int ret
                    end
                end
            end
        end
        0 0
    end
end

# Makes the process one of that user, in the user's own group and no other, for
# good: 0, -ENOENT for a name that is not known, or the negative errno of what
# was refused (only root may do it).  For a server that is started as root to
# open a port below 1024.  Not once threads run: it is for the one that calls.
[* | name:str] -> [* | res:int]
word become_user
    let name:str in
        name user_id name user_group_id let uid known gid grouped in
            known grouped and not if ENOENT neg ret end
            0 0 syscall.setgroups dup 0 < if ret end drop
            gid gid gid syscall.setresgid dup 0 < if ret end drop
            uid uid uid syscall.setresuid dup 0 < if ret end drop
            # (it must not be able to come back)
            uid 0 != and-if 0 0 0 syscall.setresuid 0 == end if EPERM neg ret end
            0
        end
    end
end
must-use
