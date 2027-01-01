# tools/lev/keymaps - the keymaps, what scripts registered, the maps of the : commands (a
# part of tools/lev/main.sl).

# ---------------------------------------------------------------------------
#  Keymaps
# ---------------------------------------------------------------------------

# The keys (a dyn_arr) as a keymap's key, a new string.
[* | keys:ptr] -> [*, addr:ptr | len:int]
word keys-enc
    let ks in
        32 strbuf_new
        ks da_len for j in j ks swap da_get strbuf_append_int 44 strbuf_append_char end
        strbuf_detach
    end
end

# The key a <name> stands for (without the brackets), its case ignored:
# Esc, CR, Enter, Return, NL, Tab, BS, Del, Insert, Up, Down, Left, Right,
# Home, End, PageUp, PageDown, Space, lt, Bar, Bslash, Leader and
# LocalLeader (\), F1-F12, S-Tab, C-x (Ctrl and a letter), A-x and M-x
# (Alt); 0 for none.
[*, addr:ptr | len:int] -> [* | key:int]
word key-named
    let a n in
        a n "Esc" streq_ci if TUI_KEY_ESC ret end
        a n "CR" streq_ci a n "Enter" streq_ci or a n "Return" streq_ci or if TUI_KEY_ENTER ret end
        a n "NL" streq_ci if 10 ret end
        a n "Tab" streq_ci if TUI_KEY_TAB ret end
        a n "BS" streq_ci if TUI_KEY_BACKSPACE ret end
        a n "Del" streq_ci if TUI_KEY_DELETE ret end
        a n "Insert" streq_ci if TUI_KEY_INSERT ret end
        a n "Up" streq_ci if TUI_KEY_UP ret end
        a n "Down" streq_ci if TUI_KEY_DOWN ret end
        a n "Left" streq_ci if TUI_KEY_LEFT ret end
        a n "Right" streq_ci if TUI_KEY_RIGHT ret end
        a n "Home" streq_ci if TUI_KEY_HOME ret end
        a n "End" streq_ci if TUI_KEY_END ret end
        a n "PageUp" streq_ci if TUI_KEY_PGUP ret end
        a n "PageDown" streq_ci if TUI_KEY_PGDN ret end
        a n "Space" streq_ci if 32 ret end
        a n "lt" streq_ci if 60 ret end
        a n "Bar" streq_ci if 124 ret end
        a n "Bslash" streq_ci a n "Leader" streq_ci or a n "LocalLeader" streq_ci or if 92 ret end
        a n "S-Tab" streq_ci if TUI_KEY_BACKTAB ret end
        # (C- A- M- S- before a named key: C-Down, A-Up, S-Left ...)
        n 3 > and-if a 1 + u8@ 45 == end if
            a 2 + n 2 - key-named
            dup if
                a u8@ 32 bor
                let m in
                    m 99 == if TUI_MOD_CTRL bor ret end
                    m is? [97 | 109] if TUI_MOD_ALT bor ret end
                    m 115 == if TUI_MOD_SHIFT bor ret end
                end
            end
            drop
        end
        n 3 == a 1 + u8@ 45 == and if
            a u8@ 32 bor
            let m in
                m 99 == if a 2 + u8@ tui_ctrl ret end
                m is? [97 | 109] if a 2 + u8@ TUI_MOD_ALT bor ret end
            end
        end
        n 2 >= a u8@ 32 bor 102 == and if
            a 1 + n 1 - parse_int if 1 - TUI_KEY_F1 + ret end
            drop
        end
        0
    end
end

# The keys of a notation (dd, gg, <C-w>s, <Esc>): a new dyn_arr.
[*, addr:ptr | len:int] -> [* | keys:any]
word parse-keys
    8 da_new
    let a n ks in
        while n 0 > do
            a u8@ 60 == if
                a n 62 index_of_byte
                dup 1 > if
                    let e in
                        # (<Nop>: no key)
                        a 1 + e 1 - "Nop" streq_ci if e 1 + a+! n e - 1 - n! continue end
                        a 1 + e 1 - key-named
                        dup if
                            &ks swap push
                            e 1 + a+! n e - 1 - n!
                            continue
                        end
                        drop
                    end
                else
                    drop
                end
            end
            a n utf8_decode
            let cp size in
                &ks cp push
                size a+! n size - n!
            end
        end
        ks
    end
end

# ---------------------------------------------------------------------------
#  What scripts registered
# ---------------------------------------------------------------------------
#
# A map, a command or a timer a script makes while it is sourced is
# recorded as the script's: :source FILE again, or :unload FILE, takes
# them away (a map or a command back to the one before), and so does an
# error in the script.  A record is 9 cells: the owner (a string), the
# kind, the keymap, the keys or the name (a string), the quotation before
# (0: none), the script's, and a timer's watcher (0 once it ran).

const OW_MAP 0
const OW_CMD 1
const OW_TIMER 2
const OW_HOOK 3
# (the words a script defined: from the mark in the keymap's cell to the
# one in the timer's)
const OW_WORDS 4
# (a command of run-out: a cell to be set to 0)
const OW_RUN 5

# A registration recorded as the script's being sourced.
[*, kind:int, keymap:int, key:ptr, key_len:int, prev:any | new:ptr] -> [* | rec:ptr]
word own
    let k km ka kn pv nw in
        72 halloc
        let r in
            g_owner @ g_owner_n @ str_copy
            let oa on in r oa ! r 8 + on ! end
            r 16 + k ! r 24 + km !
            ka kn str_copy
            let sa sn in r 32 + sa ! r 40 + sn ! end
            r 48 + pv ! r 56 + nw ! r 64 + 0 !
            g_owned r push
            r
        end
    end
end

# A quotation freed elsewhere: no record keeps it any more.
[* | q:any] -> [*]
word owned-forget
    let q in
        g_owned @ da_len for j in
            j g_owned @ swap da_get
            let r in
                r 48 + @ q == if r 48 + 0 ! end
                r 56 + @ q == if r 56 + 0 ! end
            end
        end
    end
end

# The map a map's or a command's record is in.
[* | rec:ptr] -> [* | smap:any]
word rec-map
    dup 16 + @ OW_CMD == if drop g_cmds @ ret end
    24 + @ g_maps @ swap da_get
end

# Takes the registration away: a timer cancelled; a map or a command back
# to the one before, when it is still the script's (else whoever came after
# keeps it, and the one before is theirs to put back).
[* | rec:ptr] -> [*]
word rec-undo
    let r in
        r 16 + @ OW_TIMER == if r 64 + @ dup if ev_cancel else drop end ret end
        r 16 + @ OW_RUN == if r 64 + @ dup if 0 ! else drop end ret end
        r 16 + @ OW_HOOK == if r 56 + @ hook-remove ret end
        r 16 + @ OW_WORDS == if r 24 + @ r 64 + @ l2_words_forget drop ret end
        r 56 + @
        let nw in
            nw 0 == if r 48 + @ dup if dup owned-forget qfree else drop end ret end
            r rec-map dup r 32 + @ r 40 + @ smap_find
            let sm cur found in
                found cur nw == and if
                    r 48 + @ if
                        sm r 32 + @ r 40 + @ r 48 + @ smap_set drop
                    else
                        sm r 32 + @ r 40 + @ smap_remove 2drop
                    end
                else
                    # (who came after it puts the one before back)
                    g_owned @ da_len for j in
                        j g_owned @ swap da_get
                        dup 48 + @ nw == if 48 + r 48 + @ ! else drop end
                    end
                end
            end
            nw owned-forget
            r 16 + @ OW_MAP == if nw qfree end
        end
    end
end

# The hook taken away (and freed).
[* | hook:ptr] -> [*]
word hook-remove
    let h in
        g_hooks @ da_len for j in
            j g_hooks @ over da_get h == if g_hooks @ swap da_remove drop g_hooks! break else drop end
        end
        h @ h 8 + @ str_free h 16 + @ qfree h hfree
    end
end

# The hooks on the event (on), oldest first, in the current window.
[*, event:ptr | event_len:int] -> [*]
word hooks-run
    let ea en in
        g_hooks @ 0 == if ret end
        # (a copy: a hook may add or take away hooks)
        g_hooks @ da_clone
        let hs in
            hs da_len for j in
                j hs swap da_get
                let h in
                    # (not one an earlier hook took away)
                    g_hooks @ h da_find 0 >= if
                        h @ h 8 + @ ea en streq if h 16 + @ qcall end
                    end
                end
            end
            hs da_free
        end
    end
end

# The window shows its buffer: the first time a file's buffer shows, the
# open hooks run on it.
[* | win:Win] -> [*]
word buf-shown
    dup Win.buf@
    let w b:Buf in
        b.seen@ b term? or if ret end
        1 b.seen!
        b.tb@ tb_path nip 0 == if ret end
        b lsp-attach
        b rec-notice
        g_win @
        let saved in
            g_win w ! "open" hooks-run
            # (the window may have gone)
            g_wins @ da_len for j in j g_wins @ swap da_get saved == if g_win saved ! end end
        end
    end
end

# Takes away what the script registered (the newest first): how many.
[*, path:ptr | path_len:int] -> [* | n:int]
word unload-owner
    g_owned @ da_len 0
    let a n i count_ in
        while i 0 > do
            -1 i+!
            g_owned @ i da_get
            let r in
                r @ r 8 + @ a n streq if
                    r rec-undo
                    g_owned @ i da_remove drop g_owned!
                    r @ r 8 + @ str_free r 32 + @ r 40 + @ str_free
                    r hfree
                    1 count_+!
                end
            end
        end
        count_
    end
end

# The name a script's registrations go by: its real path (else the path),
# a new string.
[*, path:ptr | path_len:int] -> [*, addr:ptr | len:int]
word owner-key
    2dup realpath not if 2swap 2drop ret end
    2drop str_copy
end

# Makes the keys (a notation, as parse-keys reads) run the quotation in the
# keymap (KM_NORMAL, KM_MOTION, KM_VISUAL); a motion's quotation gives a
# position ([*] -> [* | pos:any], -1 for none).  Keys mapped before are
# mapped again.
[*, keymap:int, addr:ptr, len:int | q:Quot] -> [*]
word key-map
    let km a n q in
        a n parse-keys
        let ks in
            ks keys-enc
            let ea en in
                g_maps @ km da_get dup ea en smap_find not if drop 0 end
                let sm prev in
                    # (a script's keeps the one before, to put it back)
                    g_owner @ if
                        OW_MAP km ea en prev q own drop
                    else
                        prev if prev owned-forget prev qfree end
                    end
                    sm ea en q smap_set drop
                end
                ea en str_free
            end
            # the prefixes, so that the first keys wait for the others
            ks da_len 1 - for i in
                ks 0 i 1 + da_slice
                let pk in
                    pk keys-enc
                    let pa pn in g_prefs @ km da_get pa pn 1 smap_set drop pa pn str_free end
                    pk da_free
                end
            end
            ks da_free
        end
    end
end

[*, keymap:int, addr:ptr | len:int] -> [*, q:any | found:bool]
word km-get rot g_maps @ swap da_get -rot smap_find end

[*, keymap:int, addr:ptr | len:int] -> [* | bool]
word km-prefix? rot g_prefs @ swap da_get -rot smap_contains? end

# ---------------------------------------------------------------------------
#  The maps of the : commands (:map :nmap :inoremap ...)
# ---------------------------------------------------------------------------
#
# A map types keys in place of others, in a mode (XM_...).  The keys typed
# that start one are held until they are one (its keys typed then) or are
# not (typed as they are, the first one with no map); a second with no key
# ends the wait too, on a terminal.  They come before the keymaps (and the
# scripts' maps).  The keys typed for a map are not kept for . or a macro:
# the ones that made it are, and make it again.

# Whether the keys (a dyn_arr) start with the others.
[*, keys:ptr | start:ptr] -> [* | bool]
word keys-starts?
    let ks st in
        st da_len ks da_len > if 0 ret end
        st da_len for j in j dup ks swap da_get swap st swap da_get != if 0 ret end end
        1
    end
end

# The mode's map of the keys (kind 2); else 0 and 1 when the keys start
# one, 0 0 when not.
[*, mode:int | keys:ptr] -> [*, map:Xmap|0 | kind:int]
word xmap-find
    let m ks in
        0
        g_xmaps @ da_len for j in
            j g_xmaps @ swap da_get
            let r:Xmap in
                r.mode@ m == if
                    r.lhs@ ks keys-starts? if
                        r.lhs@ da_len ks da_len == if drop r 2 ret end
                        drop 1
                    end
                end
            end
        end
        0 swap
    end
end

[* | map:Xmap] -> [*]
word xmap-free
    let r:Xmap in
        r.lhs@ da_free r.rhs@ da_free
        r.lt@ r.ltn@ str_free r.rt@ r.rtn@ str_free
        r hfree
    end
end

# The maps of the modes (a set of XM_...) whose keys are the keys (all of
# the modes' for 0) taken away: how many.
[*, modes:int | keys:ptr] -> [* | n:int]
word xmap-remove
    g_xmaps @ da_len 0
    let m ks i count_ in
        while i 0 > do
            -1 i+!
            g_xmaps @ i da_get
            let r:Xmap in
                r.mode@ m band
                ks if r.lhs@ ks keys-starts? r.lhs@ da_len ks da_len == and and end
                if
                    g_xmaps @ i da_remove drop g_xmaps!
                    r xmap-free
                    1 count_+!
                end
            end
        end
        count_
    end
end

# A map of the keys written as lhs to the ones written as rhs, in the
# mode (the one it had before replaced).
[*, mode:int, lhs:ptr, lhs_len:int, rhs:ptr, rhs_len:int | nore:int] -> [*]
word xmap-add
    let m la ln ra rn nore in
        Xmap.size halloc
        let r:Xmap in
            m r.mode!
            r la ln parse-keys Xmap.lhs! r ra rn parse-keys Xmap.rhs!
            la ln str_copy let xa xn in xa r.lt! xn r.ltn! end
            ra rn str_copy let xa xn in xa r.rt! xn r.rtn! end
            nore r.nore!
            m r.lhs@ xmap-remove drop
            g_xmaps r push
        end
    end
end

# The map's keys typed (a nore map's, and those that start with its own
# keys, with no map applying to those); an error stops them.
[* | map:Xmap] -> [*]
word xmap-run
    g_maprun @ 50 >= if drop "maps nested too deep (a map that types its own keys?)" say-err reset-op ret end
    dup Xmap.rhs@ da_clone
    over Xmap.rhs@ 2 pick Xmap.lhs@ keys-starts? if over Xmap.lhs@ da_len else 0 end
    rot Xmap.nore@
    let ks own nore in
        1 g_maprun+! g_noremap g_noremap @ nore + !
        0 g_failed!
        ks da_len for i in
            g_failed @ not if
                i own < if 1 g_noremap+! end
                ks i da_get handle-one
                i own < if -1 g_noremap+! end
            end
        end
        -1 g_maprun+! g_noremap g_noremap @ nore - !
        ks da_free
    end
end

# A key kept for . (not one a map typed).
[* | key:int] -> [*]
word rec-key g_maprun @ if drop else g_rec swap push end end

# Normal mode's keys held for a map they turned out not to be: the first
# typed with no map, the others again (kept for . once).
[*] -> [*]
word pend-retype
    g_pend @ da_clone g_pend @ da_clear drop 0 g_xheld!
    let ks in
        1 g_xskip! ks 0 da_get normal-key 0 g_xskip!
        1 g_maprun+!
        ks da_len 1 - for j in j 1 + ks swap da_get handle-one end
        -1 g_maprun+!
        ks da_free
    end
end

# A key in insert mode or on the command line, with no map.
[* | key:int] -> [*]
word typed-plain g_mode @ M_INSERT == if insert-key else cmd-key end end

# The keys insert mode or the command line held for a map they turned out
# not to be: the first typed with no map, the others again (all of them
# with no map, for all).
[* | all:int] -> [*]
word ipend-retype
    g_ipend @ da_clone g_ipend @ da_clear drop
    let all ks in
        ks 0 da_get typed-plain
        1 g_maprun+!
        ks da_len 1 - for j in
            j 1 + ks swap da_get
            all g_mode @ M_INSERT == g_mode @ M_CMD == or and if typed-plain else handle-one end
        end
        -1 g_maprun+!
        ks da_free
    end
end

# A key in insert mode or on the command line, through the mode's maps
# (:imap :cmap): held while it may start one; not while a paste goes in.
[* | key:int] -> [*]
word typed-key
    let k in
        g_noremap @ g_pasting @ or g_ipend @ da_len 0 == and if k typed-plain ret end
        g_ipend k push
        g_mode @ M_INSERT == if XM_I else XM_C end g_ipend @ xmap-find
        let r kind in
            kind 2 == if g_ipend @ da_clear drop r xmap-run ret end
            kind 1 == if map-wait ret end
        end
        0 ipend-retype
    end
end

[*] -> [*]
word map-wait-end g_map_timer @ if g_map_timer @ ev_cancel 0 g_map_timer! end end

# Keys held for a map: typed as they are after a second with no other key
# (on a terminal).
[*] -> [*]
word map-wait
    g_headless @ if ret end
    map-wait-end
    g_map_timer g_loop @ 1000 0 q( drop 0 g_map_timer! map-timeout draw g_scr @ tui_render ) ev_timer ignore !
end

# No key came after keys held for a map: they are typed as they are.
[*] -> [*]
word map-timeout
    g_ipend @ da_len if 1 ipend-retype end
    g_pend @ da_len g_xheld @ and if pend-retype end
    g_incmd @ idle? and if command-end end
end

# The letter :map shows for the mode.
[* | mode:int] -> [* | char:int]
word xm-letter
    dup XM_N == if drop 110 ret end
    dup XM_V == if drop 118 ret end
    dup XM_O == if drop 111 ret end
    XM_I == if 105 else 99 end
end

# The maps of the modes whose keys start with lhs's, oldest first: the
# mode's letter, the keys, * for a nore map, the keys typed for them.
[*, modes:int, lhs:ptr | lhs_len:int] -> [*]
word map-list
    let m la ln in
        la ln parse-keys 256 strbuf_new 0
        let ks sb k in
            g_xmaps @ da_len for j in
                j g_xmaps @ swap da_get
                let r:Xmap in
                    r.mode@ m band r.lhs@ ks keys-starts? and if
                        k if sb 10 strbuf_append_char drop end
                        1 k+!
                        sb r.mode@ xm-letter strbuf_append_char "  " strbuf_append
                        r.lt@ r.ltn@ strbuf_append
                        12 r.ltn@ - 1 max sb-spaces
                        r.nore@ if "* " else "  " end strbuf_append
                        r.rt@ r.rtn@ strbuf_append drop
                    end
                end
            end
            ks da_free
            k 0 == if sb strbuf_free "no maps" say ret end
            sb strbuf_detach
            k 1 == if say-str else 2dup popup str_free end
        end
    end
end

# The length of the <silent> (<nowait> <unique> <buffer> <special>
# <script>) the text starts with, 0 for none.
[*, addr:ptr | len:int] -> [* | n:int]
word map-option
    let a n in
        n 0 == if 0 ret end
        a u8@ 60 != if 0 ret end
        a n 62 index_of_byte
        let e in
            e 0 < if 0 ret end
            a 1 + e 1 -
            let na nn in
                na nn "silent" streq_ci na nn "nowait" streq_ci or na nn "unique" streq_ci or
                na nn "buffer" streq_ci or na nn "special" streq_ci or na nn "script" streq_ci or
                if e 1 + else 0 end
            end
        end
    end
end

# A map command's argument without the <silent> and the like before it
# (lev's maps are all as those say, or need none of it).
[*] -> [*, addr:ptr | len:int]
word map-arg
    ex-arg ltrim
    begin
        2dup map-option
        dup 0 == if drop break end
        let k in swap k + swap k - ltrim end
    again
end

# The modes a map command is for: :map's and :unmap's normal, visual and
# after an operator are insert mode and the command line with ! (:map!).
[* | modes:int] -> [* | modes:int]
word map-modes
    dup XM_N XM_V bor XM_O bor == g_bang @ and if drop XM_I XM_C bor end
end

# :map {lhs} {rhs} and its kin: lhs's keys type rhs's in the modes (with no
# map applying to them, for nore); {lhs} alone lists the maps that start
# with it, nothing all of them.
[*, modes:int | nore:int] -> [*]
word ex-map
    swap map-modes swap
    map-arg
    let m nore a n in
        a n "<expr>" starts_with? if "<expr> maps are not supported" say-err ret end
        0
        while dup n < and-if a over + u8@ dup 32 != swap 9 != and end do 1 + end
        let i in
            a i + n i - ltrim
            let ra rn in
                rn 0 == if m a i map-list ret end
                1
                while dup XM_C <= do
                    dup m band if dup a i ra rn nore xmap-add end
                    2 *
                end
                drop
            end
        end
    end
end

# :unmap {lhs} and its kin: the modes' maps of lhs's keys taken away.
[* | modes:int] -> [*]
word ex-unmap
    map-modes
    map-arg
    let m a n in
        n 0 == if "unmap: the keys of a map" say-err ret end
        a n parse-keys
        let ks in
            m ks xmap-remove 0 == if "no such map: " a n str_cat say-err-str end
            ks da_free
        end
    end
end

# :mapclear and its kin: the modes' maps taken away.
[* | modes:int] -> [*]
word ex-mapclear map-modes 0 xmap-remove drop end
