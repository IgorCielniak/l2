# Alt-h, j, k, l go to the pane at the left, below, above, at the right, and
# when lev or vim runs in the pane, through its windows first.
#
# lev has to give the key back at its edge.  In ~/.config/lev/init.sl:
#
#   word mux-move           # [notation:str way:str]
#       let key:str way:str in
#           g_win @ let before in
#               key keys
#               g_win @ before == if
#                   "l2" cmd_new "mux" cmd_arg "select-pane" cmd_arg way cmd_arg
#                   dup cmd_run drop cmd_free
#               end
#           end
#       end
#   end
#   "<M-h>" q( "<C-w>h" "-L" mux-move ) nmap
#   "<M-j>" q( "<C-w>j" "-D" mux-move ) nmap
#   "<M-k>" q( "<C-w>k" "-U" mux-move ) nmap
#   "<M-l>" q( "<C-w>l" "-R" mux-move ) nmap
#
# (Ctrl-h and Ctrl-j would do as well in a shell, but a terminal sends for them
# what Backspace and Enter do in an editor.)

import libs/mux_api.sl

#move [*, key:str | way:str] -> [*]
word move
    let key:str way:str in
        this-pane "#{pane_current_command}" pane-format let program:str in
            program "lev" streq program "vim" streq or program "nvim" streq or if
                "send-keys " key str_cat mux
            else
                "select-pane " way str_cat mux
            end
        end
    end
end

"M-h" q( "M-h" "-L" move ) bind-root
"M-j" q( "M-j" "-D" move ) bind-root
"M-k" q( "M-k" "-U" move ) bind-root
"M-l" q( "M-l" "-R" move ) bind-root
