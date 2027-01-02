# tools/l2/editor.sl: `l2 editor NAME`, the L2 support in editors/ installed in an
# editor, with the language server (`l2 lsp`)
#
#   args root root_len l2editor_run     # -> status; args: a string list, the
#                                       # editor's name and its options
#
# Everything is copied, so the checkout or install it came from may move or
# change; the same command again replaces the copy with the newer one.
# Files are put where the editor looks by itself; the only file of the
# user's that is changed is Helix's languages.toml, which gets L2's entry
# when it has none.  The l2 command is the one on the PATH when there is
# one, else the tree's by its path, written into the copy.

import stdlib.sl
import str.sl
import strbuf.sl
import fs.sl
import process.sl
import ../shared/whole.sl
import hash.sl
import json.sl
import lang/short_circuit.sl
import lang/is.sl

global __ed_root        # the tree with editors/ (a path)
global __ed_rootn

[*] -> [*, addr:ptr | len:int]
word __ed_usage
    "usage: l2 editor NAME    installs L2 support in an editor, with the language server

    vim       ~/.vim/pack/l2/start/l2 (the server through vim-lsp or yegappan/lsp)
    nvim      ~/.local/share/nvim/site/pack/l2/start/l2 (with the tree-sitter
              grammar when the tree-sitter command and a C compiler are there)
    emacs     the package l2-mode (the server through eglot)
    vscode    the extension l2-lang.l2, by code (or codium, code-insiders, cursor);
              --vsix FILE writes it to FILE for an editor to install
    helix     ~/.config/helix: the language, its server and the tree-sitter grammar"
end

# Reports the error and ends the program.
[*, message:ptr | message_len:int] -> [*]
word __ed_fail "l2 editor: " 2swap str_cat eputs 1 exit end
noreturn

# A path in editors/ (a new string).
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word __ed_path
    __ed_root @ __ed_rootn @ "editors" path_join 2swap path_join
end

# The directory the variable names, else the default in the home directory
# (a new string).
[*, variable:ptr, variable_len:int, default:ptr | default_len:int] -> [*, addr:ptr | len:int]
word __ed_home
    let va vn da dn in
        va vn getenv if dup 0 > if str_copy ret end end
        2drop
        "HOME" getenv not if 2drop "HOME is not set" __ed_fail end
        da dn path_join
    end
end

# The l2 command the editor runs: l2 when it is on the PATH, else the
# checkout's or install's, by its path.
[*] -> [*, addr:ptr | len:int]
word __ed_l2
    "l2" which if 2drop "l2" ret end
    2drop __ed_root @ __ed_rootn @ "l2" path_join
end

# The file written, its directory made.
[*, path:ptr, path_len:int, text:ptr | text_len:int] -> [*]
word __ed_put
    let pa pn ta tn in
        pa pn path_dir mkdir_p ignore
        pa pn ta tn write_whole if "cannot write " pa pn str_cat __ed_fail end
    end
end

[*, path:ptr | path_len:int] -> [*, addr:ptr | len:int]
word __ed_get
    let pa pn in
        pa pn file_read if 2drop "cannot read " pa pn str_cat __ed_fail end
    end
end

# The file or directory (with everything in it) copied.
[*, from:ptr, from_len:int, to:ptr | to_len:int] -> [*]
word __ed_copy
    let fa fn ta tn in
        fa fn is_dir? not if ta tn fa fn __ed_get __ed_put ret end
        fa fn listdir if "cannot read " fa fn str_cat __ed_fail end
        let dl in
            dl dl_len for j in
                j dl swap dl_name
                let na nn in fa fn na nn path_join ta tn na nn path_join __ed_copy end
            end
            dl dl_free
        end
    end
end

# The text in the file replaced (it has to be there).
[*, path:ptr, path_len:int, from:ptr, from_len:int, to:ptr | to_len:int] -> [*]
word __ed_replace_in
    let pa pn fa fn ta tn in
        pa pn __ed_get
        let sa sn in
            sa sn fa fn contains? not if pa pn " has no " str_cat fa fn str_cat __ed_fail end
            pa pn sa sn fa fn ta tn replace __ed_put
        end
    end
end

# The command run, its output shown when it fails.
[* | cmd:ptr] -> [* | code:int]
word __ed_quiet
    dup cmd_capture
    let cmd oa on ea en code in
        cmd cmd_free
        code 0 != if oa on eputs ea en eputs end
        oa on str_free ea en str_free
        code
    end
end

# The first of the two commands that is on the PATH.
[*, a:ptr, a_len:int, b:ptr | b_len:int] -> [*, addr:ptr, len:int | found:bool]
word __ed_which2
    let a an b bn in
        a an which if 1 ret end
        2drop b bn which
    end
end

# The tree-sitter parser built as the file to: 0 when the tree-sitter
# command or a C compiler is missing.
[*, to:ptr | to_len:int] -> [* | made:int]
word __ed_parser
    let ta tn in
        "tree-sitter" which not if 2drop 0 ret end 2drop
        "cc" "gcc" __ed_which2 not if 2drop 0 ret end
        let ca cn in
            "l2-tree-sitter-" mkdtemp if 2drop "cannot make a temporary directory" __ed_fail end
            let da dn in
                "tree-sitter-l2/grammar.js" __ed_path da dn "grammar.js" path_join __ed_copy
                "tree-sitter-l2/tree-sitter.json" __ed_path da dn "tree-sitter.json" path_join __ed_copy
                "tree-sitter-l2/src/scanner.c" __ed_path da dn "src/scanner.c" path_join __ed_copy
                "tree-sitter" cmd_new "generate" cmd_arg da dn cmd_cwd __ed_quiet
                0 != if da dn rm_tree ignore "tree-sitter generate failed" __ed_fail end
                ta tn path_dir mkdir_p ignore
                ca cn cmd_new "-shared" cmd_arg "-fPIC" cmd_arg "-O2" cmd_arg "-I" cmd_arg "src" cmd_arg
                "src/parser.c" cmd_arg "src/scanner.c" cmd_arg "-o" cmd_arg ta tn cmd_arg da dn cmd_cwd __ed_quiet
                da dn rm_tree ignore
                0 != if "the tree-sitter parser does not compile" __ed_fail end
            end
        end
        1
    end
end

# The grammar's queries of those names (separated by spaces) copied to the
# directory.
[*, to:ptr, to_len:int, names:ptr | names_len:int] -> [*]
word __ed_queries
    split_ws
    let ta tn sl in
        sl strlist_len for j in
            j sl swap strlist_get ".scm" str_cat
            let na nn in
                "tree-sitter-l2/queries/" na nn str_cat let sub:str in sub __ed_path sub str_free end
                ta tn na nn path_join let from:str into:str in
                    from into __ed_copy
                    from str_free into str_free
                end
                na nn str_free
            end
        end
        sl strlist_free
    end
end

# Vim's runtime files, in place of those there.
[*, to:ptr | to_len:int] -> [*]
word __ed_runtime
    let ta tn in
        ta tn rm_tree if "cannot replace " ta tn str_cat __ed_fail end
        "vim" __ed_path ta tn __ed_copy
        ta tn "plugin/l2.vim" path_join "'l2_command', 'l2'" __ed_l2
        let pa pn sa sn ca cn in
            ca cn "l2" streq not if pa pn sa sn "'l2_command', '" ca cn str_cat "'" str_cat __ed_replace_in end
        end
    end
end

# "WHAT: PATH (to remove it: rm -r PATH)".
[*, what:ptr, what_len:int, path:ptr | path_len:int] -> [*]
word __ed_done
    let wa wn pa pn in
        wa wn ": " str_cat pa pn str_cat " (to remove it: rm -r " str_cat pa pn str_cat ")" str_cat puts
    end
end

[*] -> [*]
word __ed_vim
    "" ".vim/pack/l2/start/l2" __ed_home
    let ta tn in
        ta tn __ed_runtime
        "installed for Vim" ta tn __ed_done
        "the language server runs when the plugin vim-lsp or yegappan/lsp is installed" puts
    end
end

[*] -> [*]
word __ed_nvim
    "XDG_DATA_HOME" ".local/share" __ed_home "nvim/site/pack/l2/start/l2" path_join
    let ta tn in
        ta tn __ed_runtime
        ta tn "parser/l2.so" path_join __ed_parser
        let made in
            made if ta tn "queries/l2" path_join "highlights injections locals folds indents" __ed_queries end
            "installed for Neovim, with the language server" ta tn __ed_done
            made not if "no tree-sitter grammar: it takes the tree-sitter command and a C compiler" puts end
        end
    end
end

[*] -> [*]
word __ed_emacs
    "emacs" which not if 2drop "emacs is not on the PATH" __ed_fail end 2drop
    "l2-emacs-" mkdtemp if 2drop "cannot make a temporary directory" __ed_fail end
    let da dn in
        da dn "l2-mode.el" path_join
        let fa fn in
            "emacs/l2-mode.el" __ed_path fa fn __ed_copy
            __ed_l2
            let ca cn in
                ca cn "l2" streq not if
                    fa fn "(defcustom l2-command \"l2\"" "(defcustom l2-command \"" ca cn str_cat "\"" str_cat __ed_replace_in
                end
            end
            "emacs" cmd_new "--batch" cmd_arg "--eval" cmd_arg
            "(progn (require 'package) (package-initialize) (package-install-file \"" fa fn str_cat "\"))" str_cat cmd_arg
            __ed_quiet
            da dn rm_tree ignore
            0 != if "emacs could not install the package" __ed_fail end
        end
    end
    "installed for Emacs: the package l2-mode, with the language server through eglot (to remove it: M-x package-delete)" puts
end

# ---------------------------------------------------------------------------
#  VS Code: a .vsix, a zip file with a manifest
# ---------------------------------------------------------------------------

global __ed_zip         # the zip file being made (a strbuf)
global __ed_dir         # its central directory (a strbuf)
global __ed_files       # how many files are in it

# A file put in the zip, uncompressed.
[*, name:ptr, name_len:int, data:ptr | data_len:int] -> [*]
word __ed_zip_add
    let na nn da dn in
        __ed_zip @ strbuf_len da dn crc32
        let at crc in
            # (what the two headers share: version 2.0, no flags, stored,
            # midnight of 1980-01-01, the checksum, the sizes, the name's
            # length and no extra field)
            30 strbuf_new 20 2 strbuf_append_le 0 2 strbuf_append_le 0 2 strbuf_append_le 0 2 strbuf_append_le 33 2 strbuf_append_le
            crc 4 strbuf_append_le dn 4 strbuf_append_le dn 4 strbuf_append_le nn 2 strbuf_append_le 0 2 strbuf_append_le
            let head in
                __ed_zip @ 0x04034b50 4 strbuf_append_le head strbuf_str strbuf_append
                na nn strbuf_append da dn strbuf_append __ed_zip!
                __ed_dir @ 0x02014b50 4 strbuf_append_le 20 2 strbuf_append_le head strbuf_str strbuf_append
                # (no comment, the first disk, no attributes)
                0 2 strbuf_append_le 0 2 strbuf_append_le 0 2 strbuf_append_le 0 4 strbuf_append_le
                at 4 strbuf_append_le na nn strbuf_append __ed_dir!
                head strbuf_free
            end
        end
        1 __ed_files+!
    end
end

# The file, or everything in the directory, put in the zip under the name.
[*, name:ptr, name_len:int, path:ptr | path_len:int] -> [*]
word __ed_zip_tree
    let na nn pa pn in
        pa pn is_dir? not if na nn pa pn __ed_get __ed_zip_add ret end
        pa pn listdir if "cannot read " pa pn str_cat __ed_fail end
        let dl in
            dl dl_len for j in
                j dl swap dl_name
                let ea en in
                    na nn ea en path_join pa pn ea en path_join let ia in_ fa fn in
                        ia in_ fa fn __ed_zip_tree
                        ia in_ str_free fa fn str_free
                    end
                end
            end
            dl dl_free
        end
    end
end

# The finished zip file.
[*] -> [*, addr:ptr | len:int]
word __ed_zip_end
    __ed_zip @ strbuf_len
    let at in
        __ed_zip @ __ed_dir @ strbuf_str strbuf_append
        0x06054b50 4 strbuf_append_le 0 4 strbuf_append_le
        __ed_files @ 2 strbuf_append_le __ed_files @ 2 strbuf_append_le
        __ed_dir @ strbuf_len 4 strbuf_append_le at 4 strbuf_append_le 0 2 strbuf_append_le
        strbuf_detach __ed_dir @ strbuf_free
    end
end

# The object's string, for XML text.
[*, node:ptr, key:ptr | key_len:int] -> [*, addr:ptr | len:int]
word __ed_member
    json_get json_str "&" "&amp;" replace "<" "&lt;" replace "\"" "&quot;" replace
end

# The extension as a .vsix file's bytes.
[*] -> [*, addr:ptr | len:int]
word __ed_vsix
    4096 strbuf_new __ed_zip! 1024 strbuf_new __ed_dir! 0 __ed_files!
    "vscode/package.json" __ed_path __ed_get
    let ja jn in
        ja jn json_parse
        let m in
            m 0 == if "editors/vscode/package.json is no JSON" __ed_fail end
            "extension.vsixmanifest"
            1024 strbuf_new "<?xml version=\"1.0\" encoding=\"utf-8\"?>
<PackageManifest Version=\"2.0.0\" xmlns=\"http://schemas.microsoft.com/developer/vsx-schema/2011\" xmlns:d=\"http://schemas.microsoft.com/developer/vsx-schema-design/2011\">
  <Metadata>
    <Identity Language=\"en-US\" Id=\"" strbuf_append m "name" __ed_member strbuf_append
            "\" Version=\"" strbuf_append m "version" __ed_member strbuf_append
            "\" Publisher=\"" strbuf_append m "publisher" __ed_member strbuf_append
            "\"/>\n    <DisplayName>" strbuf_append m "displayName" __ed_member strbuf_append
            "</DisplayName>\n    <Description xml:space=\"preserve\">" strbuf_append m "description" __ed_member strbuf_append
            "</Description>
    <Categories>Programming Languages,Debuggers,Snippets,Formatters</Categories>
    <Properties>
      <Property Id=\"Microsoft.VisualStudio.Code.Engine\" Value=\"" strbuf_append
            m "engines" json_get "vscode" __ed_member strbuf_append
            "\"/>
    </Properties>
  </Metadata>
  <Installation>
    <InstallationTarget Id=\"Microsoft.VisualStudio.Code\"/>
  </Installation>
  <Dependencies/>
  <Assets>
    <Asset Type=\"Microsoft.VisualStudio.Code.Manifest\" Path=\"extension/package.json\" Addressable=\"true\"/>
  </Assets>
</PackageManifest>
" strbuf_append strbuf_detach __ed_zip_add
            m json_free
        end
        "[Content_Types].xml" "<?xml version=\"1.0\" encoding=\"utf-8\"?>
<Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\"><Default Extension=\".json\" ContentType=\"application/json\"/><Default Extension=\".vsixmanifest\" ContentType=\"text/xml\"/><Default Extension=\".js\" ContentType=\"application/javascript\"/><Default Extension=\".txt\" ContentType=\"text/plain\"/></Types>
" __ed_zip_add
        # (the manifest with the l2 command, then the files it names)
        "extension/package.json"
        __ed_l2
        let ca cn in
            ca cn "l2" streq if
                ja jn
            else
                "\"default\": \"l2\"" "\"default\": \"" ca cn str_cat "\"" str_cat
                let fa fn ta tn in
                    ja jn fa fn contains? not if "editors/vscode/package.json has no l2.serverCommand" __ed_fail end
                    ja jn fa fn ta tn replace
                end
            end
        end
        __ed_zip_add
    end
    "README.txt client.js extension.js language-configuration.json snippets syntaxes" split_ws
    let sl in
        sl strlist_len for j in
            j sl swap strlist_get
            let na nn in
                "vscode/" na nn str_cat let sub:str in sub __ed_path sub str_free end
                "extension/" na nn str_cat let from:str name:str in
                    name from __ed_zip_tree
                    name str_free from str_free
                end
            end
        end
        sl strlist_free
    end
    __ed_zip_end
end

# The first of VS Code's commands on the PATH.
[*] -> [*, addr:ptr, len:int | found:int]
word __ed_code
    "code codium code-insiders cursor" split_ws
    let sl in
        sl strlist_len for j in
            j sl swap strlist_get which if sl strlist_free 1 ret end
            2drop
        end
        sl strlist_free
        "" 0
    end
end

# args: the options after the name.
[* | args:ptr] -> [*]
word __ed_vscode
    let args in
        args strlist_len 2 == and-if args 0 strlist_get "--vsix" streq end if
            args 1 strlist_get __ed_vsix __ed_put
            "wrote " args 1 strlist_get str_cat puts ret
        end
        __ed_code not if
            2drop "no code, codium, code-insiders or cursor on the PATH (--vsix FILE writes the extension to a file)" __ed_fail
        end
        let ca cn in
            "l2-vscode-" mkdtemp if 2drop "cannot make a temporary directory" __ed_fail end
            let da dn in
                da dn "l2.vsix" path_join
                let fa fn in
                    fa fn __ed_vsix __ed_put
                    ca cn cmd_new "--install-extension" cmd_arg fa fn cmd_arg "--force" cmd_arg __ed_quiet
                    da dn rm_tree ignore
                    0 != if ca cn " could not install the extension" str_cat __ed_fail end
                end
            end
            "installed for VS Code, with the language server (to remove it: " ca cn path_base str_cat
            " --uninstall-extension l2-lang.l2)" str_cat puts
        end
    end
end

[*] -> [*]
word __ed_helix
    "XDG_CONFIG_HOME" ".config" __ed_home "helix" path_join __ed_l2
    let ta tn ca cn in
        ta tn "languages.toml" path_join
        let la ln in
            la ln file_read let sa sn err in
                # (one that is there and cannot be read is not written over)
                err if err as int -2 != if "cannot read " la ln str_cat __ed_fail end "" sn! sa! end
                sa sn "name = \"l2\"" contains? not if
                    la ln sa sn
                    sn 0 > if "\n" str_cat end
                    "[[language]]
name = \"l2\"
scope = \"source.l2\"
file-types = [\"sl\"]
shebangs = [\"l2\"]
comment-token = \"#\"
indent = { tab-width = 4, unit = \"    \" }
language-servers = [\"l2-lsp\"]
formatter = { command = \"" str_cat ca cn str_cat "\", args = [\"fmt\", \"-\"] }

[language-server.l2-lsp]
command = \"" str_cat ca cn str_cat "\"
args = [\"lsp\"]
" str_cat __ed_put
                end
            end
            "installed for Helix, with the language server: the entry l2 in " la ln str_cat puts
        end
        ta tn "runtime/grammars/l2.so" path_join __ed_parser if
            # (the queries whose captures are Helix's too)
            ta tn "runtime/queries/l2" path_join "highlights injections locals" __ed_queries
            "and the tree-sitter grammar in " ta tn "runtime" path_join str_cat puts
        else
            "no highlighting: the grammar takes the tree-sitter command and a C compiler" puts
        end
    end
end

# The command's arguments (a string list) and the tree editors/ is in.
[*, args:ptr, root:ptr | root_len:int] -> [* | status:int]
word l2editor_run
    __ed_rootn! __ed_root!
    let args in
        args strlist_len 0 == if __ed_usage puts 0 ret end
        args 0 strlist_get
        let na nn in
            na nn is? ["--help" | "-h"] if __ed_usage puts 0 ret end
            na nn "vscode" streq args strlist_len 3 == and args strlist_len 1 == or not if __ed_usage eputs 2 ret end
            "" __ed_path is_dir? not if "no directory " "" __ed_path str_cat __ed_fail end
            na nn "vim" streq if __ed_vim 0 ret end
            na nn is? ["nvim" | "neovim"] if __ed_nvim 0 ret end
            na nn "emacs" streq if __ed_emacs 0 ret end
            na nn "helix" streq if __ed_helix 0 ret end
            na nn is? ["vscode" | "code"] if
                strlist_new args strlist_len 1 - for j in j args swap 1 + strlist_get strlist_push end __ed_vscode 0 ret
            end
            na nn "-" starts_with? if "l2 editor: unknown option " na nn str_cat " (l2 editor --help)" str_cat eputs 2 ret end
            "no editor '" na nn str_cat "'\n" str_cat __ed_usage str_cat eputs 2
        end
    end
end
