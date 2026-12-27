# import_data.sl: structs from JSON, CSV and INI files, read, changed and
# written; the elements of arrays, fields that may be missing, the names that
# are no fields' names, corrections, a struct written by hand.

import stdlib.sl
import enum.sl
import import_data.sl

kind UserId int
enum Mode slow fast 7 best end

import-json "import_data_sample.json" as Sample with
    id UserId
    big u64
    small i8
    ratio f32
    +mode Mode?
    tree.leaves.deep.on ?
end
import-csv "import_data_sales.csv" as Sales
import-ini "import_data_settings.ini" as Settings with
    verbose flag
    window.width u16
    +window.height u16?
end

# by hand: a list of itself, a kind, an optional struct, another key
struct Node.List field data Node* field count int end
struct Node field name str field size i32 field kids Node.List field kids? flag end
data-words Node json with strict key Node.size "size in kB" end

#show_text [* | sb:ptr] -> [*]
word show_text dup strbuf_str write_buf strbuf_free end

#check_node [* | text:str] -> [*]
word check_node
    Node.parse let n:Node err:str in
        err nip if err puts err str_free else
            64 strbuf_new n Node.text show_text
            n Node.free
        end
    end
end

word main
    "tests/general/import_data_sample.json" Sample.load exit_if_error let s:Sample in
        s.id@ as int puti cr
        s.big@ uint>str puts
        s.small@ puti cr
        s.ratio@ f>str_short puts
        s.text@ puts
        s.none@ json_type puti cr
        s.mixed.count@ puti 1 s.mixed@[] json_str puts
        s.empty.count@ puti cr
        0 s.flags@[] puti 1 s.flags@[] puti cr
        1 s.floats@[] f>str_short puts
        s.matrix.count@ for i in
            i s.matrix[] let m:Sample.Matrix in
                m.items.count@ for k in k m.items@[] puti " " write_buf end cr
            end
        end
        s.tree.leaves.count@ for i in
            i s.tree.leaves[] let l:Sample.Tree_.Leaves in
                l.n@ f>str_short write_buf " " write_buf l.deep?@ if l.deep.on@ puti else "-" write_buf end cr
            end
        end
        s.a_b@ puti s._2nd@ write_buf s.end_@ puti s.Tree@ puti cr
        s.mode?@ puti cr
        # written as it is, then changed
        Mode.fast s.mode! 1 as flag s.mode?!
        "new" s.text!
        256 strbuf_new s Sample.text show_text
        s Sample.free
    end

    Sales.sample Sales.parse exit_if_error let t:Sales in
        t.items.count@ for i in
            i t.items[] let r:Sales.Items in
                r.region@ write_buf " " write_buf r.amount@ f>str_short write_buf " " write_buf
                r.returned?@ if r.returned@ puti else "?" write_buf end
                " [" write_buf r.note@ write_buf "]" puts
            end
        end
        0 t.items[] "say \"hi\"" Sales.Items.region!
        256 strbuf_new t Sales.text show_text
        t Sales.free
    end

    Settings.sample Settings.parse exit_if_error let v:Settings in
        v.verbose@ puti v.window.title@ puts v.max_size._2nd@ puts
        480 v.window.height! 1 as flag v.window.height?!
        "a\nb" v.window.title!
        256 strbuf_new v Settings.text let sb in
            sb strbuf_str write_buf
            # and read again
            sb strbuf_str Settings.parse exit_if_error let w:Settings in
                w.window.title@ puts w.window.height@ puti cr
                w Settings.free
            end
            sb strbuf_free
        end
        v Settings.free
    end

    "{\"name\": \"a\", \"size in kB\": 3, \"kids\": [{\"size in kB\": -1, \"name\": \"b\"}, {\"size in kB\": 0, \"name\": \"\", \"kids\": []}]}" check_node
    "{\"name\": \"a\", \"size in kB\": 3, \"kids\": [{\"size in kB\": -1, \"name\": \"b\", \"kids\": [1]}]}" check_node
    "{\"name\": \"a\",\n \"size\": 3}" check_node
    0
end
