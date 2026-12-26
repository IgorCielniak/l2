# users - the names of users and groups by their numbers, and back
#
#   1000 user_name 2dup puts str_free         # ada
#   "ada" user_id if puti cr else drop end    # 1000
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

#__users_number [* | rest:str] -> [*, id:int | ok:flag]
# The number in a line's rest behind the name (x:ID:...).
word __users_number ':' str_cut drop 2swap 2drop ':' str_cut drop 2drop parse_int end

#id_name [*, text:str | id:int] -> [*, name:str | found:flag]
# The name with the number in a text like /etc/passwd or /etc/group (NAME:x:ID:...):
# a part of the text, "" when no line has it.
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

#name_id [*, text:str | name:str] -> [*, id:int | found:flag]
# The number of the name in such a text; 0 0 when no line has it.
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

#__users_text [* | path:str] -> [* | text:str]
# The file's text (a new string), "" when it cannot be read.
word __users_text file_read not if 2drop "" str_copy end end

#__users_name [*, id:int | path:str] -> [* | name:str]
word __users_name
    __users_text let id text:str in
        text id id_name if str_copy else 2drop id int>str str_copy end
        text str_free
    end
end

#user_name [* | uid:int] -> [* | own name:str]
# The user's name, or the number as text when it has none (a new string).
word user_name "/etc/passwd" __users_name end
must-use

#group_name [* | gid:int] -> [* | own name:str]
# The group's name, or the number as text when it has none (a new string).
word group_name "/etc/group" __users_name end
must-use

#__users_id [*, name:str | path:str] -> [*, id:int | found:flag]
word __users_id
    __users_text let name:str text:str in text name name_id text str_free end
end

#user_id [* | name:str] -> [*, uid:int | found:flag]
# The number of the user with the name.
word user_id "/etc/passwd" __users_id end

#group_id [* | name:str] -> [*, gid:int | found:flag]
# The number of the group with the name.
word group_id "/etc/group" __users_id end
