# A configuration for `l2 mux`: ~/.config/l2/mux.sl
#
# The other files here are scripts of their own; they work as they are in
# ~/.config/l2/plugins/.

import tools/mux/api.sl

"prefix" "C-a" set
"C-a" q( "send-prefix" mux ) bind

"mode-keys" "vi" set
"base-index" "1" set
"history-limit" "20000" set
"mouse" "on" set
"status-style" "bg=colour235,fg=white" set
"window-status-current-style" "bg=blue,bold" set

"|" q( "split-window -h -c '#{pane_current_path}'" mux ) bind
"-" q( "split-window -c '#{pane_current_path}'" mux ) bind
"|" "a pane at the right" key-doc
"-" "a pane below" key-doc
"r" q( "source-file" mux "read again" message ) bind

# a menu where the right mouse button is pressed
"MouseDown3Pane" q(
    "display-menu -T '#{pane_current_command}'
        'side by side' h 'split-window -h -t #{pane_id}'
        'one below the other' v 'split-window -t #{pane_id}'
        'as large as the window' z 'resize-pane -Z -t #{pane_id}'
        ''
        'close' x 'kill-pane -t #{pane_id}'" "\n" " " replace mux
) bind-root

# `l2 mux scratch`, or :scratch: a shell to try something, gone with its end
"scratch" q( this-pane "-l 30%" "" new-pane drop ) command
"scratch" "a small pane below" command-doc
