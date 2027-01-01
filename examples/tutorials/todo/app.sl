# app - the to-do list of docs/tutorials/terminal_app.md, without a terminal:
# the items and their file, the drawing, and what each key does.
#
# todo.sl runs it in a terminal, test_todo.sl with keys from a test.

import stdlib.sl
import str.sl
import strbuf.sl
import dyn_arr.sl
import lang/gvars.sl
import lang/fill.sl
import fs.sl
import errno.sl
import fmt.sl
import ../../../stdlib/tui/tui.sl

# ---------------------------------------------------------------------------
#  The items
# ---------------------------------------------------------------------------

struct Item
  field done bool = 0
  field text str
end

[* | text:str] -> [* | own item:Item]
word Item.new str_copy let text:str in Item.size halloc Item{ text: text } end end

[* | own item:Item] -> [*]
word Item.free let item in item.text@ str_free item hfree end end

# "[x] milk" is done, "[ ] milk" is not, and "milk" is taken as not done.
[* | line:str] -> [* | own item:Item]
word Item.parse
  let line:str in
    line "[x] " starts_with? let done in
      done line "[ ] " starts_with? or if line.ptr 4 + line.len 4 - else line end
      Item.new let item in done item.done! item end
    end
  end
end

struct App
  field path str        # the file (the path is the caller's)
  field items List(Item)
  field list ptr        # the list on the screen
  field input ptr       # the line a new item is typed on
  field adding bool = 0 # whether it is open
  field quit bool = 0
  field error Err = 0   # why the file was not read or written, or 0
end

[* | app:App] -> [* | n:int]
word App.count App.items@ da_len end

[*, app:App | i:int] -> [* | item:Item]
word App.item let app:App i in app.items@ i da_get end end

# Adds the item at the end, and selects it.
[*, app:App | own item:Item] -> [*]
word App.add
  let app:App item:Item in
    app.items@ item da_push app.items!
    app.list@ app App.count tui_list_set_count
    app.list@ app App.count 1 - tui_list_select
  end
end

# The items of the file; none when there is no such file yet.  When it is
# there and cannot be read, the error is in the App.
[* | path:str] -> [* | own app:App]
word App.new
  let path:str in
    App.size halloc App{ path: path items: 8 da_new list: tui_list_new input: tui_input_new } let app in
      path file_read let text:str err in
        text lines let all in
          all foreach let line:str in
            line.len if app line Item.parse App.add end
          end end
          all strlist_free
        end
        text str_free
        err ENOENT neg != if err app.error! end
      end
      app.list@ 0 tui_list_select
      app
    end
  end
end

[* | own app:App] -> [*]
word App.free
  let app:App in
    app.items@ foreach Item.free end
    app.items@ da_free  app.list@ tui_list_free  app.input@ tui_input_free
    app hfree
  end
end

# Writes the file; the error, if any, is for App.draw to show.
[* | app:App] -> [*]
word App.save
  let app:App in
    256 strbuf_new let sb in
      app.items@ foreach let item in
        sb item.done@ if "[x] " else "[ ] " end strbuf_append
        item.text@ strbuf_append "\n" strbuf_append drop
      end end
      app.path@ sb strbuf_str file_write_atomic app.error!
      sb strbuf_free
    end
  end
end

# ---------------------------------------------------------------------------
#  The screen
# ---------------------------------------------------------------------------

global g_app            # the App that draw-item draws an item of

[*, scr:TuiScreen, row:int, col:int, width:int, index:int | selected:bool] -> [*]
word draw-item
  let scr row col width index selected in
    g_app@ as App index App.item let item in
      item.done@ if TUI_DIM TUI_STRIKE bor else 0 end
      selected if TUI_REVERSE bor end
      let attr in
        item.done@ if " [x] " else " [ ] " end item.text@ str_cat let line:str in
          scr row col line attr width tui_put_pad
          line str_free
        end
      end
    end
  end
end

[*, app:App | scr:TuiScreen] -> [*]
word App.draw-title
  let app:App scr in
    0 app.items@ foreach Item.done@ + end let done in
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

# Draws everything: the title, the items, and the line at the bottom.
[*, app:App | scr:TuiScreen] -> [*]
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

[* | app:App] -> [*]
word App.toggle
  let app:App in
    app App.count 0 == if ret end
    app app.list@ tui_list_sel App.item let item in item.done@ not item.done! end
    app App.save
  end
end

[* | app:App] -> [*]
word App.delete
  let app:App in
    app App.count 0 == if ret end
    app.items@ app.list@ tui_list_sel da_remove as Item Item.free app.items!
    app.list@ app App.count tui_list_set_count
    app App.save
  end
end

# A key while a new item is typed.
[*, app:App | key:int] -> [*]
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

[*, app:App | key:int] -> [*]
word App.key
  let app:App key in
    # (Ctrl-C, or the terminal is gone: also while an item is typed)
    key is? [3 | TUI_KEY_EOF] if 1 app.quit! ret end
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
