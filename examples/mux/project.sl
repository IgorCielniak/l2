# A session for a project: `:project ~/src/thing` in l2 mux, or
# `l2 mux project ~/src/thing` in a shell.  When it is there already, it is shown.

import libs/mux_api.sl

#shown [* | name:str] -> [*]
# Goes to the session, when somebody looks at one.
word shown
    let name:str in
        "list-clients" mux-out nip if
            "switch-client -t " name mux-quoted str_cat mux
        else
            name "l2 mux attach -t %s" sprintf message
        end
    end
end

#there? [* | name:str] -> [* | flag:flag]
word there?
    let name:str in
        sessions let all in
            defer all da_free end
            all da_len for i in
                all i da_get as Session "#S" session-format let other:str in other name streq other str_free end if 1 ret end
            end
        end
        0
    end
end

#project [* | dir:str] -> [*]
word project
    let dir:str in
        dir is_dir? not if "there is no directory " dir str_cat throw_msg end
        dir path_base let name:str in
            name there? if name shown ret end
            name dir new-session let s in
                # its first window: the editor, and at the right two shells
                s windows 0 da_get as Window panes 0 da_get as Pane let editor in
                    editor "-h -l 35%" "" new-pane let right in
                        right "" "git status; exec $SHELL" new-pane drop
                    end
                    editor "${EDITOR:-vi} .\r" type-text
                end
                # and one that is only for what runs all the time
                s "-n logs" "" new-window drop
            end
            name shown
        end
    end
end

"project" q( cmd-arg trim project ) command
"project" "DIR: a session for the project there" command-doc
