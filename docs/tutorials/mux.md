# Your own terminal multiplexer

`l2 mux` divides a terminal into panes and keeps your shells when the terminal is closed, as tmux
does ([its keys and commands](../tools.md#several-terminals-in-one-l2-mux)). Its configuration is a
program in L2. So a key can do whatever you can write: here you will make a command, a part of the
status line, a layout for a project, and a word that is told when a window is made.

Read [getting_started.md](getting_started.md) and [strings.md](strings.md) first. You need no
multiplexer that runs already: everything happens in a server of its own, named `demo`, and
nothing in your home folder changes until the last section.

## A command of your own

<!-- file: demo.sl -->

```l2
# docs:skip-check (a script of l2 mux: it has no main)
import tools/mux/api.sl

"base-index" "1" set
"hello" q( "hello " cmd-arg str_cat puts ) command
"hello" "NAME: says hello" command-doc
```

There is no `main`. What stands outside of words runs once, from top to bottom, when the server
starts. The first line sets an option, as `set base-index 1` does in tmux. The second gives a
*quotation* a name: code between `q(` and `)` that runs later, each time somebody asks for
`hello`.

```bash
l2 mux -L demo -f demo.sl new -d -s work
l2 mux -L demo hello Ann
l2 mux -L demo list-commands | grep hello
```

```text
hello Ann
hello                      # demo.sl: NAME: says hello
```

- `-L demo` is the name of the server, `-f demo.sl` the file it reads. `new -d -s work` makes a
  session named `work`, without showing it.
- `cmd-arg` is what follows the command's name. What the quotation prints is the answer.
- In a session `Ctrl-b :` and then `hello Ann` does the same, and the answer is shown there.

To look at the session, run `l2 mux -L demo attach` in another terminal. `Ctrl-b d` leaves it.

## Keys

`mux` runs a command of the multiplexer, any that `Ctrl-b :` takes. Add this to the file:

<!-- file: keys.sl -->

```l2
# docs:skip-check (a script of l2 mux: it has no main)
import tools/mux/api.sl

"|" q( "split-window -h" mux ) bind
"-" q( "split-window" mux ) bind
"M-z" q( "resize-pane -Z" mux ) bind-root

"T" q(
    this-pane "#{pane_current_path}" pane-format let dir:str in
        "this pane is in " dir str_cat message
    end
) bind
"T" "where this pane is" key-doc
```

`bind` is for a key after Ctrl-b, `bind-root` for one that needs none, here Alt-z. A key may run
more than one command: `T` asks for the pane's directory and shows it. `this-pane` is the pane
where the key was pressed. The names between `#{` and `}` are those of the status line.

A script does not have to wait for you to press a key. `keys` types for you:

<!-- file: demo.sl -->

```l2
# docs:skip-check (a script of l2 mux: it has no main)
import tools/mux/api.sl

"|" q( "split-window -h" mux ) bind
"side" q( "split-window -h -d" mux this-window panes da_len "%d panes" sprintf puts ) command
```

```bash
l2 mux -L demo source-file
l2 mux -L demo side
l2 mux -L demo list-keys | grep demo.sl
l2 mux -L demo hello Ann
```

```text
2 panes
bind-key    -T prefix        |           # demo.sl
l2 mux: there is no command hello
```

`source-file` reads the file again. What the old one had made is taken back first, so `hello` is
gone. `panes` gives the panes of a window in a dynamic array, `da_len` counts them.

## When something is wrong

<!-- file: demo.sl -->

```l2
# docs:skip-check (a mistake: there is no such option)
import tools/mux/api.sl

"side" q( "split-window -h -d" mux ) command
"status-lift" "#S" set
```

```bash
l2 mux -L demo source-file
l2 mux -L demo side
```

```text
l2 mux: demo.sl:5: there is no option status-lift
(the one before is used again)
3 panes
```

The message has the line. The file is left as a whole, and the one before goes on. That is also
what happens when it does not compile. A script is a process of its own: when it crashes or
never comes back, it is ended, and your shells do not notice. `l2 check demo.sl` finds many
mistakes before.

## The status line

`status-part` makes a part of the status line: a name, how often it is made anew in
milliseconds, and a quotation that leaves the text. This one shows how many lines of `todo.txt`
are not done:

<!-- file: demo.sl -->

```l2
# docs:skip-check (a script of l2 mux: it has no main)
import tools/mux/api.sl

# The lines that do not start with an x.
[* | text:str] -> [* | n:int]
word open-items
    lines let all in
        0 all foreach let line:str in line.len and-if line "x " starts_with? not end if 1 + end end end
        all strlist_free
    end
end

"todo" 200 q(
    "todo.txt" file_read ignore open-items let n in
        n if n "#[fg=yellow]%d to do" sprintf else "all done" end
    end
) status-part
"status-right" "#{todo} #[default]%H:%M" set
```

```bash
printf 'x buy tea\ncall Bob\nwrite the letter\n' > todo.txt
l2 mux -L demo source-file
l2 mux -L demo display-message -p '#{todo}'
printf 'x buy tea\nx call Bob\nx write the letter\n' > todo.txt
sleep 1
l2 mux -L demo display-message -p '#{todo}'
```

```text
#[fg=yellow]2 to do
all done
```

`#[fg=yellow]` is a style, for the text after it. A script works in the folder of its file, so
`todo.txt` is the one beside `demo.sl`. `file_read` leaves the text and an error. When there is
no such file the text is empty, which is right here, so `ignore` drops the error. The picture
never waits for the quotation: until a new text comes, the last one is shown. So a slow file
system makes the number old, and nothing else.

### Try it: a bar

<!-- exercise: bar -->

A number is quicker to see as a bar. `bar` takes a share in percent and leaves ten characters, a
`#` for each full ten percent and a `.` for the rest: 34 gives `###.......`. More than 100 is a
full bar, less than 0 an empty one. Here you write the whole word.

```l2 start
import stdlib.sl

[* | percent:int] -> [* | own text:str]
```

```l2 tests
import test.sl

test "some, none, all"
  34 bar "###......." assert-str=
  0 bar ".........." assert-str=
  100 bar "##########" assert-str=
end

test "only full ten percents count"
  9 bar ".........." assert-str=
  10 bar "#........." assert-str=
end

test "numbers that no share has"
  250 bar "##########" assert-str=
  -5 bar ".........." assert-str=
end
```

<details>
<summary>Hints</summary>

1. `strbuf_new` makes a text that grows (`import strbuf.sl`), and `strbuf_append_char` puts one
   character at its end. `strbuf_detach` leaves the text.
2. Go through the ten places with `10 for i in ... end`. The place `i` is a `#` when `i` is less
   than the percent divided by 10. Then the numbers above 100 and below 0 need no extra care.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import strbuf.sl

[* | percent:int] -> [* | own text:str]
word bar
  10 / let full in
    10 strbuf_new
    10 for i in i full < if '#' else '.' end strbuf_append_char end
    strbuf_detach
  end
end
```

Worth keeping: let the loop's own range do the limits. Ten places are always ten characters,
whatever the number was.

In the status line: `"load" 5000 q( ... bar ) status-part`. A `#` there begins a style, so a
text for the status line is better off with another character, such as `=`.

</details>

## A layout for a project

Now a command that makes a session: an editor at the left, two shells at the right, and a second
window for a server.

<!-- file: demo.sl -->

```l2
# docs:skip-check (a script of l2 mux: it has no main)
import tools/mux/api.sl

[*, name:str | dir:str] -> [*]
word project
    new-session let s in
        s windows 0 da_get panes 0 da_get let editor in
            editor "-h -l 40%" "" new-pane let shell in
                shell "" "" new-pane drop
                shell "echo ready\r" type-text
            end
        end
        s "-n server" "" new-window drop
    end
end

"project" q( cmd-arg "/tmp" project ) command
```

```bash
l2 mux -L demo source-file
l2 mux -L demo project tea
l2 mux -L demo list-panes -a -F '#S:#I.#P #{pane_width}x#{pane_height}' | grep tea
```

```text
tea:0.0 47x24
tea:0.1 32x12
tea:0.2 32x11
tea:1.0 80x24
```

- `new-session`, `new-window` and `new-pane` leave the new one. Their texts of options are those
  of the commands `new-window` and `split-window`; the last text is the command to run, `""` a
  shell.
- `Session`, `Window` and `Pane` are [kinds](kinds.md). Give a window where a pane belongs, and the
  compiler says so. `da_get` leaves just a cell, so `as Pane` tells what it is.
- `type-text` writes for the program in a pane, `\r` is Enter.

[examples/mux/project.sl](../../examples/mux/project.sl) is such a command to use every day: it
shows the session when it is there already.

## What happens by itself

`on` runs a quotation when something happens, `after` once after some time, `every` again and again.
`run-out` starts a command of the shell and gives you its output when it has ended. Meanwhile
everything goes on:

<!-- file: demo.sl -->

```l2
# docs:skip-check (a script of l2 mux: it has no main)
import tools/mux/api.sl

global made

"window-created" q( 1 made+! ) on
"made" q( made@ "%d windows" sprintf puts ) command

"count" q(
    "seq 1000 | wc -l" q(
        let out:str code in out trim " lines" str_cat message end
    ) run-out
) command
```

```bash
l2 mux -L demo source-file
l2 mux -L demo new-window -d
l2 mux -L demo new-window -d
l2 mux -L demo made
l2 mux -L demo count
sleep 1
l2 mux -L demo show-messages
```

```text
2 windows
1000 lines
```

The events are listed in [tools.md](../tools.md#settings-and-scripts). A quotation has five
seconds; then its script is ended, as something in it must hang. What may take longer is for
`run-out`.

## At home

Your own file is `~/.config/l2/mux.sl`. Start with what you know from here, or with
[examples/mux/mux.sl](../../examples/mux/mux.sl). If you have a `tmux.conf`, one line is enough
at first:

```l2
# docs:skip-check (a script of l2 mux: it has no main)
import tools/mux/api.sl

"~/.tmux.conf" source-tmux
```

Then `l2 mux` starts with it, and `l2 mux source-file` reads it again after a change. Files in
`~/.config/l2/plugins/` are read after it, each a script of its own: when one fails, the others
work. The server for the examples can go:

```bash
l2 mux -L demo kill-server
l2 mux -L demo has-session 2> /dev/null || echo gone
```

```text
gone
```

## Exercises

1. Let Ctrl-b `H` show the time for two seconds in the status line.
2. Write a command `quiet` that closes all windows of the session but the one you are in, after
   a question.
3. Let a pane that is closed say how many there are left in its window.

### Solutions

1. `"H" q( "display-message -d 2000 %H:%M:%S" mux ) bind`
2. The multiplexer can ask by itself:
   `"quiet" q( "confirm-before -p 'close the others? (y/n)' 'kill-window -a'" mux ) command`
3. `this-window` is the one the event is about. It may be gone with its last pane, and then
   asking about it is an error that is thrown:

   ```l2
   # docs:skip-check (it goes into the script)
   "pane-closed" q(
       try this-window panes da_len "%d left" sprintf message catch err_free end
   ) on
   ```

## Next steps

- [examples/mux](../../examples/mux/): the load and the battery, moving between panes and an
  editor's windows with the same keys, sessions that are there again after a restart.
- [tools.md](../tools.md#settings-and-scripts): all words of a script.
- [terminal_app.md](terminal_app.md): a program that fills a pane.
