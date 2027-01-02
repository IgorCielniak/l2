// The browser's part of stdlib/web/live_pages.sl: links and forms change the page in place, and elements
// are fetched again when the server says that they changed. Without it all of them work as
// plain links and forms do. The top of live_web.sl says which attributes a page can have.
(() => {
    "use strict";
    const script = document.currentScript;
    const eventsAt = (script && script.dataset.events) || "/live";
    const root = document.documentElement;
    root.setAttribute("data-scripts", "");      // for what a style shows only then
    const FIELD = /^(INPUT|TEXTAREA|SELECT)$/;
    const hooks = [];           // of live.on: [selector, code, the elements it had]
    const busyForms = new WeakSet();
    let going = null;           // the page that is being fetched
    let here = location.href.split("#")[0];
    // What was changed before this is in what is shown (the server's clock).
    let since = (script && script.dataset.now) || "0";
    let done = null;            // the form or component whose answer led on: it begins anew

    // ---- Changing what is there into what came -------------------------------------------

    const keyOf = (n) => (n.nodeType === 1 ? n.id || n.getAttribute("data-key") : null) || null;

    // fresh: another page, on which nothing that was typed or opened stays.
    function morph(from, to, fresh) {
        if (from.nodeType !== 1) {
            if (from.nodeValue !== to.nodeValue) from.nodeValue = to.nodeValue;
            return;
        }
        if (from === done) fresh = true;
        if (!fresh && from.hasAttribute("data-keep") && to.hasAttribute("data-keep")) return;
        if (!fresh && from !== acting && isPart(from) && isPart(to) && keptPart(from, to)) return;
        const name = from.nodeName;
        const field = name === "INPUT" || name === "TEXTAREA";
        // What the server says of a field: when that is as before, what was typed stays.
        const said = field && (from.defaultValue !== to.defaultValue || from.defaultChecked !== to.defaultChecked);
        const chosen = name === "SELECT" && choice(from) !== choice(to);
        for (const a of [...from.attributes]) {
            if (!to.hasAttribute(a.name) && a.name !== "data-scripts" && !(a.name === "open" && !fresh)) from.removeAttribute(a.name);
        }
        for (const a of to.attributes) {
            if (from.getAttribute(a.name) !== a.value) from.setAttribute(a.name, a.value);
        }
        children(from, to, fresh);
        if (sent && sent.has(from)) {
            // (what was typed since it was sent stays, and what is wrong)
            if (shownOf(from) === sent.get(from) && !to.hasAttribute("aria-invalid")) {
                if (ticks(from)) from.checked = to.defaultChecked;
                else if (from.value !== valueOf(to)) from.value = valueOf(to);
            }
            return;
        }
        if (field && (fresh || said) && !(document.activeElement === from && !fresh)) {
            from.value = to.defaultValue;
            from.checked = to.defaultChecked;
        }
        if (name === "SELECT" && (fresh || chosen)) from.value = to.value;
    }

    const choice = (s) => [...s.querySelectorAll("option[selected]")].map((o) => o.value).join("\n");

    function children(from, to, fresh) {
        const news = [...to.childNodes], keys = news.map(keyOf);
        let at = from.firstChild, coming = null, had = null;
        // (most have none with a key)
        if (keys.some(Boolean)) {
            coming = new Set(keys.filter(Boolean));
            had = new Map();
            for (let n = at; n; n = n.nextSibling) if (keyOf(n)) had.set(keyOf(n), n);
        }
        for (let i = 0; i < news.length; i++) {
            const n = news[i], key = keys[i];
            let old = key ? had.get(key) : at;
            // (one that comes later keeps its element)
            while (!key && old && coming && coming.has(keyOf(old))) old = old.nextSibling;
            if (old && old.nodeName === n.nodeName && keyOf(old) === key) {
                if (old === at) at = at.nextSibling;
                else from.insertBefore(old, at);
                morph(old, n, fresh);
            } else {
                from.insertBefore(document.importNode(n, true), at);
            }
        }
        while (at) {
            const next = at.nextSibling;
            if (!(coming && coming.has(keyOf(at)))) at.remove();
            at = next;
        }
    }

    // ---- Fetching --------------------------------------------------------------------------

    // The page or the part of it at the address: {url, doc}, or null when it is no page.
    async function get(url, options, part) {
        const headers = { "X-Live": "1" };
        if (part) headers["X-Live-Part"] = part;
        const answer = await fetch(url, { credentials: "same-origin", ...options, headers });
        const type = answer.headers.get("Content-Type") || "";
        if (type.startsWith("text/html")) {
            return { url: answer.url, status: answer.status, doc: new DOMParser().parseFromString(await answer.text(), "text/html") };
        }
        if (answer.ok || !type.startsWith("text/plain")) return null;
        // (an error said in plain text)
        const doc = document.implementation.createHTMLDocument(String(answer.status));
        doc.body.append(doc.createElement("pre"));
        doc.body.firstChild.textContent = await answer.text();
        return { url: answer.url, status: answer.status, doc, plain: true };
    }

    let ahead = null;           // a page fetched when the pointer came to its link: {url, page, at}
    function fetchAhead(url) {
        if (ahead && ahead.url === url && Date.now() - ahead.at < 10000) return;
        if (navigator.connection && navigator.connection.saveData) return;
        ahead = { url, at: Date.now(), page: get(url).catch(() => null) };
    }

    const tell = (name, detail) => document.dispatchEvent(new CustomEvent(name, { detail }));

    // A page with a script that this one does not have is loaded as a whole.
    const known = new Set([...document.scripts].map((s) => s.src));
    const newScripts = (doc) => [...doc.querySelectorAll("script[src]")].some((s) => !known.has(new URL(s.getAttribute("src"), location.href).href));

    // Shows the page in the place of this one. how: "push", "replace" or "back".
    async function go(url, { form, by, how = "push", part, y = 0 } = {}) {
        if (going) going.abort();
        const mine = (going = new AbortController());
        const wait = setTimeout(() => root.setAttribute("aria-busy", "true"), 150);
        try {
            const early = !form && !part && ahead && ahead.url === url && Date.now() - ahead.at < 10000 ? ahead.page : null;
            ahead = null;
            const options = { signal: mine.signal };
            if (form) Object.assign(options, { method: "POST", body: form });
            const page = (await early) || (await get(url, options, part));
            if (mine !== going) return;
            if (!page || new URL(page.url).origin !== location.origin || (!part && !page.plain && newScripts(page.doc))) {
                // (a form is not sent twice)
                location.href = form && page ? page.url : url;
                return;
            }
            show(page, url, { form, by, how, part, y });
        } catch (e) {
            if (e.name === "AbortError") return;
            if (form) tell("live:failed", { url, error: e });
            else location.href = url;
        } finally {
            clearTimeout(wait);
            if (mine === going) {
                going = null;
                root.removeAttribute("aria-busy");
            }
        }
    }

    // Puts what came in the place of what is shown.
    function show(page, url, { form, by, how, part, y = 0 }) {
        const hash = url.split("#")[1];
        const target = part && document.getElementById(part), source = part && page.doc.getElementById(part);
        if (how === "push" && !(form && page.url.split("#")[0] === here)) {
            history.replaceState({ y: scrollY }, "");
            history.pushState({ y: 0 }, "", page.url.split("#")[0] + (hash ? "#" + hash : ""));
        } else if (how === "replace") history.replaceState({ y: scrollY }, "", page.url);
        const shown = page.url.split("#")[0];
        // Another page: nothing stays. The same one with another query starts at its top, but
        // not after a form that changed something.
        // (what a form was opened in is done with, when it led on)
        if (form && shown !== url.split("#")[0]) document.querySelectorAll("[popover]").forEach((e) => e.hidePopover && e.hidePopover());
        const other = new URL(shown).pathname !== new URL(here).pathname, moved = shown !== here && (other || !form);
        here = shown;
        if (target && source) morph(target, source, false);
        else {
            document.title = page.doc.title;
            if (!page.plain) children(document.head, page.doc.head, false);
            const now = page.doc.querySelector("script[data-now]");
            if (now) since = now.dataset.now;
            done = form && shown !== url.split("#")[0] ? by : null;
            morph(document.body, page.doc.body, other);
            done = null;
            if (moved) {
                const goal = hash && document.getElementById(decodeURIComponent(hash));
                if (goal) goal.scrollIntoView();
                else scrollTo(0, y);
            }
            if (other) {
                const first = document.querySelector("[autofocus]") || document.querySelector("main") || document.body;
                if (!first.hasAttribute("autofocus") && !first.hasAttribute("tabindex")) first.tabIndex = -1;
                first.focus({ preventScroll: true });
            }
        }
        changed();
    }

    // ---- Components: parts with a state of their own (component.sl) ---------------------------

    const given = new WeakMap();    // of those that somebody changed: which state the page gave them
    const lines = new WeakMap();    // what was pressed in one goes after what was pressed before
    const idle = new WeakSet();     // it will be fetched anyway
    const stale = new Set();        // kept while the page around them was renewed
    let acting = null, sent = null;

    const isPart = (e) => e.hasAttribute("data-part");
    const stateOf = (e) => [...e.childNodes].find((n) => n.nodeName === "FORM" && n.id === e.id + ".");
    const saidOf = (e) => (stateOf(e) && stateOf(e).dataset.of) || "";
    const partOf = (form) => (form && form.parentNode && form.id && form.id === form.parentNode.id + "." && isPart(form.parentNode) ? form.parentNode : null);
    const ticks = (e) => e.nodeName === "INPUT" && /^(checkbox|radio)$/.test(e.getAttribute("type") || "");
    const shownOf = (e) => (ticks(e) ? e.checked : e.value);
    const valueOf = (e) => (e.nodeName === "SELECT" ? e.value : e.defaultValue);

    // Whether the component stays as it is when the page around it comes again: somebody changed it, and
    // the page gives it the same state to begin with.
    function keptPart(from, to) {
        if (!given.has(from)) return false;
        if (given.get(from) === saidOf(to)) {
            stale.add(from);
            return true;
        }
        given.delete(from);
        return false;
    }

    // Calls the word of a `do` ("" for none: it is only shown again).
    function act(part, word) {
        if (!word && idle.has(part)) return;
        if (!word) idle.add(part);
        lines.set(part, (lines.get(part) || Promise.resolve()).then(() => {
            if (!word) idle.delete(part);
            return press(part, word);
        }));
    }

    async function press(part, word) {
        const form = stateOf(part);
        if (!form || document.getElementById(part.id) !== part) return;
        const to = new URL(form.getAttribute("action"), location.href).href;
        const wait = setTimeout(() => part.setAttribute("aria-busy", "true"), 150);
        try {
            const fields = new FormData(form), was = new Map();
            fields.append("live-do", word);
            for (const e of form.elements) if (e.hasAttribute("data-bind")) was.set(e, shownOf(e));
            const body = new URLSearchParams([...fields].map(([k, v]) => [k, typeof v === "string" ? v : v.name]));
            const page = await get(to, { method: "POST", body }, part.id);
            if (!page) return;
            if (page.status === 409) {
                // (the program is another one by now: the page has a state that it knows)
                given.delete(part);
                return go(here, { how: "replace" });
            }
            const next = page.url === to && !page.plain && page.doc.getElementById(part.id);
            if (!next) {
                // (another page, or what went wrong)
                if (page.url === to) return show({ ...page, url: here }, here, { form: true });
                given.delete(part);
                stale.delete(part);
                return show(page, to, { form: true, by: part, how: "push" });
            }
            if (document.getElementById(part.id) !== part) return;
            if (!given.has(part)) given.set(part, saidOf(part));
            acting = part;
            sent = was;
            try {
                morph(part, next, false);
            } finally {
                acting = sent = null;
            }
            changed();
        } catch (error) {
            tell("live:failed", { url: to, error });
        } finally {
            clearTimeout(wait);
            part.removeAttribute("aria-busy");
        }
    }

    // ---- Links and forms -------------------------------------------------------------------

    // The link's address when it is one to follow in place.
    function followed(a) {
        if (!a || a.target || a.hasAttribute("download") || a.closest("[data-plain]")) return null;
        const url = new URL(a.href, location.href);
        if (url.origin !== location.origin) return null;
        if (url.hash && url.href.split("#")[0] === location.href.split("#")[0]) return null;
        return url.href;
    }

    document.addEventListener("click", (e) => {
        if (e.defaultPrevented || e.button || e.metaKey || e.ctrlKey || e.shiftKey || e.altKey) return;
        const a = e.target.closest && e.target.closest("a[href]"), url = followed(a);
        if (!url) return;
        e.preventDefault();
        go(url, { part: a.dataset.live });
    });

    let near = 0;
    document.addEventListener("pointerover", (e) => {
        clearTimeout(near);
        const a = e.target.closest && e.target.closest("a[href]"), url = followed(a);
        if (url && !a.dataset.live) near = setTimeout(fetchAhead, 60, url);
    });

    async function send(form, button, how) {
        const method = (button && button.getAttribute("formmethod")) || form.getAttribute("method") || "get";
        const to = new URL((button && button.getAttribute("formaction")) || form.getAttribute("action") || location.href, location.href);
        const fields = new FormData(form);
        if (button && button.name) fields.append(button.name, button.value);
        const text = new URLSearchParams([...fields].map(([k, v]) => [k, typeof v === "string" ? v : v.name]));
        if (method.toLowerCase() === "get") {
            to.search = text;
            return go(to.href, { part: form.dataset.live, how });
        }
        if (busyForms.has(form)) return;
        busyForms.add(form);
        try {
            await go(to.href, { form: text, by: form, part: form.dataset.live, how });
        } finally {
            busyForms.delete(form);
        }
    }

    const sendable = (form, button) =>
        !form.closest("[data-plain]") && !form.target && form.method !== "dialog" && form.enctype !== "multipart/form-data" &&
        new URL((button && button.getAttribute("formaction")) || form.getAttribute("action") || "", location.href).origin === location.origin;

    document.addEventListener("submit", (e) => {
        if (e.defaultPrevented) return;
        const ask = (e.submitter && e.submitter.dataset.ask) || e.target.dataset.ask;
        if (ask && !confirm(ask)) return e.preventDefault();
        if (!sendable(e.target, e.submitter)) return;
        e.preventDefault();
        const part = partOf(e.target);
        if (part) return act(part, (e.submitter && e.submitter.value) || "");
        send(e.target, e.submitter, "push");
    });

    // data-when="input" or "change": the form is sent as it is filled in.
    const timers = new WeakMap();
    for (const when of ["input", "change"]) {
        document.addEventListener(when, (e) => {
            const form = e.target.form, part = partOf(form);
            if (part && e.target.dataset.when === when && sendable(form)) {
                clearTimeout(timers.get(e.target));
                timers.set(e.target, setTimeout(act, when === "input" ? 150 : 0, part, e.target.getAttribute("data-do") || ""));
                return;
            }
            if (!form || form.dataset.when !== when || !sendable(form)) return;
            clearTimeout(timers.get(form));
            timers.set(form, setTimeout(send, when === "input" ? 150 : 0, form, null, "replace"));
        });
    }

    // ---- Copying, and keys -----------------------------------------------------------------

    document.addEventListener("click", (e) => {
        const button = e.target.closest && e.target.closest("[data-copy]");
        const from = button && document.getElementById(button.dataset.copy);
        if (!from) return;
        const text = FIELD.test(from.nodeName) ? from.value : from.textContent;
        // (over plain http a browser has no clipboard for a page, only the old way)
        const copied = navigator.clipboard ? navigator.clipboard.writeText(text).then(() => true, () => copySelected(text)) : Promise.resolve(copySelected(text));
        copied.then((done) => {
            // (it is selected at least, for the keys that copy)
            if (!done) return from.select ? from.select() : getSelection().selectAllChildren(from);
            button.setAttribute("data-copied", "");
            setTimeout(() => button.removeAttribute("data-copied"), 1500);
        });
    });

    // The old way to copy: a field with the text is selected. Whether it is copied.
    function copySelected(text) {
        const field = document.createElement("textarea"), before = document.activeElement;
        field.value = text;
        field.readOnly = true;
        field.style.cssText = "position:fixed;top:0;left:0;width:1px;height:1px;opacity:0;font-size:16px;white-space:pre";
        document.body.append(field);
        field.focus({ preventScroll: true });
        field.select();
        let done = false;
        try { done = document.execCommand("copy"); } catch (e) { /* it is not */ }
        field.remove();
        if (before && before.focus) before.focus({ preventScroll: true });
        return done;
    }

    document.addEventListener("keydown", (e) => {
        if (e.defaultPrevented || e.ctrlKey || e.metaKey || e.altKey || e.isComposing) return;
        const at = e.target;
        if (at.isContentEditable || FIELD.test(at.nodeName)) {
            if (e.key === "Escape") at.blur();
            return;
        }
        // (what stands last is the page's own, before it is what every page has)
        const goal = [...document.querySelectorAll("[aria-keyshortcuts]")].filter((n) => keysOf(n).includes(e.key)).pop();
        if (goal && FIELD.test(goal.nodeName)) {
            goal.focus();
            if (goal.select) goal.select();
        } else if (goal) goal.click();
        else if (e.key === "j" || e.key === "k") {
            const rows = [...document.querySelectorAll("[data-walk]")].flatMap((l) => [...l.children]).map((n) => n.querySelector("a[href]")).filter(Boolean);
            const next = rows[rows.indexOf(document.activeElement) + (e.key === "j" ? 1 : -1)];
            if (!next) return;
            next.focus();
        } else if (e.key === "?") showKeys();
        else return;
        e.preventDefault();
    });

    const keysOf = (n) => n.getAttribute("aria-keyshortcuts").split(" ");

    // The keys that this page has.
    function showKeys() {
        const box = document.createElement("dialog"), list = document.createElement("dl");
        const row = (key, text) => {
            for (const [name, what] of [["dt", key], ["dd", text]]) {
                const e = document.createElement(name);
                e.textContent = what;
                list.append(e);
            }
        };
        for (const n of document.querySelectorAll("[aria-keyshortcuts]")) {
            row(keysOf(n).join(" "), n.getAttribute("aria-label") || n.textContent.trim().replace(/\s+/g, " "));
        }
        if (document.querySelector("[data-walk]")) row("j k", "\u2193 \u2191");
        if (!list.firstChild) return;
        box.setAttribute("class", "keys");
        box.append(list);
        box.addEventListener("close", () => box.remove());
        box.addEventListener("click", () => box.close());
        document.body.append(box);
        box.showModal();
    }

    history.scrollRestoration = "manual";
    addEventListener("popstate", (e) => {
        if (location.href.split("#")[0] === here) return;
        go(location.href, { how: "back", y: (e.state && e.state.y) || 0 });
    });

    // ---- What the server says changed ------------------------------------------------------

    let source = null, listening = "", again = 0;
    const waiting = new Set();
    const topicsOf = (e) => e.dataset.on.split(" ").filter(Boolean);

    function listen() {
        const topics = new Set();
        for (const e of document.querySelectorAll("[data-on]")) for (const t of topicsOf(e)) topics.add(t);
        // (a page nobody sees listens to nothing: it hears what it missed when it is seen)
        const wanted = document.hidden ? "" : [...topics].sort().join(" ");
        if (wanted === listening) return;
        listening = wanted;
        clearTimeout(again);
        if (source) source.close();
        source = null;
        if (!wanted) return;
        const mine = (source = new EventSource(eventsAt + "?since=" + since + "&on=" + encodeURIComponent(wanted)));
        // (the browser connects again by itself, and says what it heard last; not when it was refused)
        mine.onerror = () => {
            if (mine.readyState === 2 && mine === source) again = setTimeout(() => { listening = ""; listen(); }, 15000);
        };
        mine.onmessage = (e) => {
            if (e.lastEventId) since = e.lastEventId;
            refresh([...document.querySelectorAll("[data-on]")].filter((n) => e.data === "*" || topicsOf(n).includes(e.data)));
        };
    }

    // Fetches the elements again, all that are asked for in a short time at once.
    let refreshing = false;
    function refresh(elements) {
        for (const e of elements) {
            const part = e.closest("[data-part]");
            if (part) act(part, "");
            else if (e.id) waiting.add(e.id);
        }
        if (refreshing || !waiting.size) return;
        refreshing = true;
        setTimeout(async () => {
            const ids = [...waiting], url = here;
            waiting.clear();
            try {
                const page = await get(url, { cache: "no-store" }, ids.length === 1 ? ids[0] : "");
                if (page && url === here) {
                    for (const id of ids) {
                        const from = document.getElementById(id), to = page.doc.getElementById(id);
                        if (from && to) morph(from, to, false);
                        else if (from) from.remove();
                    }
                    changed();
                }
            } catch (e) { /* the next change fetches it */ }
            refreshing = false;
            refresh([]);
        }, 40);
    }

    document.addEventListener("visibilitychange", listen);

    // ---- For scripts of the page's own -----------------------------------------------------

    function changed() {
        const again = [...stale];
        stale.clear();
        for (const e of again) act(e, "");
        listen();
        for (const [selector, code, seen] of hooks) {
            for (const e of document.querySelectorAll(selector)) {
                if (!seen.has(e)) {
                    seen.add(e);
                    code(e);
                }
            }
        }
        tell("live:changed");
    }

    window.live = {
        // live.on("canvas.chart", (e) => ...): for each such element, now and when one comes.
        on(selector, code) {
            hooks.push([selector, code, new WeakSet()]);
            changed();
        },
        go: (url) => go(new URL(url, location.href).href),
        // live.refresh("found"): these elements fetched again; live.refresh(): the page.
        refresh: (...ids) => !ids.length ? go(here, { how: "replace" }) : refresh(ids.map((id) => document.getElementById(id)).filter(Boolean)),
    };
    if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", changed);
    else changed();
})();
