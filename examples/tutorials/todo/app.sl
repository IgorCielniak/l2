# app - the to-do list of docs/tutorials/terminal_app.md, without a terminal:
# the items and their file, the drawing, and what each key does.
#
# todo.sl runs it in a terminal, test_todo.sl with keys from a test.

import stdlib.sl
import str.sl
import strbuf.sl
import dyn_arr.sl
import gvars.sl
import fs.sl
import errno.sl
import fmt.sl
import ../../../libs/tui.sl

# ---------------------------------------------------------------------------
#  The items
# ---------------------------------------------------------------------------

struct Item
  field done i64
  field text ptr        # a strbuf
end

#Item.new [*, text | len] -> [* | item:Item]
word Item.new
  let text:str in
    Item.size alloc as Item let item:Item in
      text.len 16 + strbuf_new text strbuf_append item.text!
      item
    end
  end
end

#Item.free [* | item:Item] -> [*]
word Item.free let item:Item in item.text@ strbuf_free item Item.size free end end

#Item.str [* | item:Item] -> [*, text | len]
word Item.str Item.text@ strbuf_str end

#Item.parse [*, line | len] -> [* | item:Item]
# "[x] milk" is done, "[ ] milk" is not, and "milk" is taken as not done.
word Item.parse
  let line:str in
    line "[x] " starts_with? let done in
      done line "[ ] " starts_with? or if line.ptr 4 + line.len 4 - else line end
      Item.new let item:Item in done item.done! item end
    end
  end
end

struct App
  field path ptr        # the file (the path is the caller's)
  field path_len i64
  field items ptr       # Items
  field list ptr        # the list on the screen
  field input ptr       # the line a new item is typed on
  field adding i64      # whether it is open
  field quit i64
  field error i64       # why the file was not read or written, or 0
end

#App.count [* | app:App] -> [* | n]
word App.count App.items@ da_len end

#App.item [*, app:App | i] -> [* | item:Item]
word App.item let app:App i in app.items@ i da_get as Item end end

#App.add [*, app:App | item:Item] -> [*]
# Adds the item at the end, and selects it.
word App.add
  let app:App item:Item in
    app.items@ item da_push app.items!
    app.list@ app App.count tui_list_set_count
    app.list@ app App.count 1 - tui_list_select
  end
end

#App.new [*, path | len] -> [* | app:App]
# The items of the file; none when there is no such file yet.  When it is
# there and cannot be read, the error is in the App.
word App.new
  let path:str in
    App.size alloc as App let app:App in
      path.ptr app.path!  path.len app.path_len!
      8 da_new app.items!  tui_list_new app.list!  tui_input_new app.input!
      path file_read if
        let text:str in
          text let rest:str in
            while rest.len do
              rest '\n' str_cut drop rest!
              let line:str in line.len if app line Item.parse App.add end end
            end
          end
          text str_free
        end
      else
        nip dup ENOENT neg == if drop 0 end app.error!
      end
      app.list@ 0 tui_list_select
      app
    end
  end
end

#App.free [* | app:App] -> [*]
word App.free
  let app:App in
    app App.count for i in app i App.item Item.free end
    app.items@ da_free  app.list@ tui_list_free  app.input@ tui_input_free
    app App.size free
  end
end

#App.save [* | app:App] -> [*]
# Writes the file; the error, if any, is for App.draw to show.
word App.save
  let app:App in
    256 strbuf_new let sb in
      app App.count for i in
        app i App.item let item:Item in
          sb item.done@ if "[x] " else "[ ] " end strbuf_append
          item Item.str strbuf_append "\n" strbuf_append sb!
        end
      end
      app.path@ app.path_len@ sb strbuf_str file_write_atomic app.error!
      sb strbuf_free
    end
  end
end

# ---------------------------------------------------------------------------
#  The screen
# ---------------------------------------------------------------------------

global g_app            # the App that draw-item draws an item of

#draw-item [*, scr, row, col, width, index | selected] -> [*]
word draw-item
  let scr row col width index selected in
    g_app @ as App index App.item let item:Item in
      item.done@ if TUI_DIM TUI_STRIKE bor else 0 end
      selected if TUI_REVERSE bor end
      let attr in
        item.done@ if " [x] " else " [ ] " end item Item.str str_cat
        let line:str in
          scr row col line attr width tui_put_pad
          line str_free
        end
      end
    end
  end
end

#App.draw-title [*, app:App | scr] -> [*]
word App.draw-title
  let app:App scr in
    0 app App.count for i in app i App.item Item.done@ + end let done in
      app.error@ if
        app.error@ strerror " not saved: %s" sprintf
      else
        done app App.count " todo - %d of %d done" sprintf
      end
      let title:str in
        scr 0 title TUI_BOLD TUI_WHITE tui_fg TUI_BLUE tui_bg tui_bar
        title str_free
      end
    end
  end
end

#App.draw [*, app:App | scr] -> [*]
# Draws everything: the title, the items, and the line at the bottom.
word App.draw
  let app:App scr in
    scr tui_rows 1 - let last in
      scr tui_clear  scr tui_cursor_hide
      app scr App.draw-title
      app g_app!
      app.list@ scr 1 0 last 1 - scr tui_cols &draw-item tui_list_draw
      app App.count 0 == if scr 1 1 "Nothing to do." TUI_DIM tui_put drop end
      app.adding@ if
        scr last 1 "new:" TUI_BOLD tui_put drop
        app.input@ scr last 6 scr tui_cols 7 - 0 tui_input_draw
      else
        scr last 1 "a add  Space done  d delete  q quit" TUI_BOLD TUI_DIM scr tui_cols tui_hints drop
      end
    end
  end
end

# ---------------------------------------------------------------------------
#  The keys
# ---------------------------------------------------------------------------

#App.toggle [* | app:App] -> [*]
word App.toggle
  let app:App in
    app App.count 0 == if ret end
    app app.list@ tui_list_sel App.item let item:Item in item.done@ not item.done! end
    app App.save
  end
end

#App.delete [* | app:App] -> [*]
word App.delete
  let app:App in
    app App.count 0 == if ret end
    app.items@ app.list@ tui_list_sel da_remove as Item Item.free app.items!
    app.list@ app App.count tui_list_set_count
    app App.save
  end
end

#App.input-key [*, app:App | key] -> [*]
# A key while a new item is typed.
word App.input-key
  let app:App key in
    app.input@ key tui_input_key match
      [TUI_INPUT_SUBMIT] =>
        app.input@ tui_input_text trim let text:str in
          text.len if app text Item.new App.add app App.save end
        end
        0 app.adding!
      [TUI_INPUT_CANCEL] => 0 app.adding!
      [_] =>
    end
  end
end

#App.key [*, app:App | key] -> [*]
word App.key
  let app:App key in
    # (Ctrl-C, or the terminal is gone: also while an item is typed)
    key 3 == key TUI_KEY_EOF == or if 1 app.quit! ret end
    app.adding@ if app key App.input-key ret end
    app.list@ key tui_list_key match
      [1] => ret
      [2] => app App.toggle ret
      [_] =>
    end
    key match
      ['a'] => app.input@ "" tui_input_set 1 app.adding!
      [' ' | TUI_KEY_ENTER] => app App.toggle
      ['d' | TUI_KEY_DELETE] => app App.delete
      ['q' | TUI_KEY_ESC] => 1 app.quit!
      [_] =>
    end
  end
end
