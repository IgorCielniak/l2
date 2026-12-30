// The browser's part of stdlib/live_web.sl: links and forms change the page in place, and elements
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

    // ---- Changing what is there into what came -------------------------------------------

    const keyOf = (n) => (n.nodeType === 1 ? n.id || n.getAttribute("data-key") : null) || null;
    const alike = (a, b) => a.nodeType === b.nodeType && a.nodeName === b.nodeName && keyOf(a) === keyOf(b);

    // fresh: another page, on which nothing that was typed or opened stays.
    function morph(from, to, fresh) {
        if (from.nodeType !== 1) {
            if (from.nodeValue !== to.nodeValue) from.nodeValue = to.nodeValue;
            return;
        }
        if (!fresh && from.hasAttribute("data-keep") && to.hasAttribute("data-keep")) return;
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
        if (field && (fresh || said) && !(document.activeElement === from && !fresh)) {
            from.value = to.defaultValue;
            from.checked = to.defaultChecked;
        }
        if (name === "SELECT" && (fresh || chosen)) from.value = to.value;
    }

    const choice = (s) => [...s.querySelectorAll("option[selected]")].map((o) => o.value).join("\n");

    function children(from, to, fresh) {
        const coming = new Set(), had = new Map();
        for (const n of to.childNodes) if (keyOf(n)) coming.add(keyOf(n));
        for (const n of from.childNodes) if (keyOf(n)) had.set(keyOf(n), n);
        let at = from.firstChild;
        for (const n of [...to.childNodes]) {
            const key = keyOf(n);
            let old = key ? had.get(key) : at;
            // (one that comes later keeps its element)
            while (!key && old && keyOf(old) && coming.has(keyOf(old))) old = old.nextSibling;
            if (old && alike(old, n)) {
                if (old === at) at = at.nextSibling;
                else from.insertBefore(old, at);
                morph(old, n, fresh);
            } else {
                from.insertBefore(document.importNode(n, true), at);
            }
        }
        while (at) {
            const next = at.nextSibling;
            if (!(keyOf(at) && coming.has(keyOf(at)))) at.remove();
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
            return { url: answer.url, doc: new DOMParser().parseFromString(await answer.text(), "text/html") };
        }
        if (answer.ok || !type.startsWith("text/plain")) return null;
        // (an error said in plain text)
        const doc = document.implementation.createHTMLDocument(String(answer.status));
        doc.body.append(doc.createElement("pre"));
        doc.body.firstChild.textContent = await answer.text();
        return { url: answer.url, doc, plain: true };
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
    async function go(url, { form, how = "push", part, y = 0 } = {}) {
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
            const hash = url.split("#")[1];
            const target = part && document.getElementById(part), source = part && page.doc.getElementById(part);
            if (how === "push") {
                history.replaceState({ y: scrollY }, "");
                history.pushState({ y: 0 }, "", page.url.split("#")[0] + (hash ? "#" + hash : ""));
            } else if (how === "replace") history.replaceState({ y: scrollY }, "", page.url);
            const shown = page.url.split("#")[0];
            // Another page: nothing stays. The same one with another query starts at its top, but
            // not after a form that changed something.
            const other = new URL(shown).pathname !== new URL(here).pathname, moved = shown !== here && (other || !form);
            here = shown;
            if (target && source) morph(target, source, false);
            else {
                document.title = page.doc.title;
                if (!page.plain) children(document.head, page.doc.head, false);
                const now = page.doc.querySelector("script[data-now]");
                if (now) since = now.dataset.now;
                morph(document.body, page.doc.body, other);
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
            await go(to.href, { form: text, part: form.dataset.live, how });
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
        send(e.target, e.submitter, "push");
    });

    // data-when="input" or "change": the form is sent as it is filled in.
    const timers = new WeakMap();
    for (const when of ["input", "change"]) {
        document.addEventListener(when, (e) => {
            const form = e.target.form;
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
        navigator.clipboard.writeText(FIELD.test(from.nodeName) ? from.value : from.textContent).then(() => {
            button.setAttribute("data-copied", "");
            setTimeout(() => button.removeAttribute("data-copied"), 1500);
        });
    });

    document.addEventListener("keydown", (e) => {
        if (e.defaultPrevented || e.ctrlKey || e.metaKey || e.altKey || e.isComposing) return;
        const at = e.target;
        if (at.isContentEditable || FIELD.test(at.nodeName)) {
            if (e.key === "Escape") at.blur();
            return;
        }
        for (const goal of document.querySelectorAll("[aria-keyshortcuts]")) {
            if (!goal.getAttribute("aria-keyshortcuts").split(" ").includes(e.key)) continue;
            e.preventDefault();
            if (FIELD.test(goal.nodeName)) {
                goal.focus();
                if (goal.select) goal.select();
            } else goal.click();
            return;
        }
    });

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
        for (const e of elements) if (e.id) waiting.add(e.id);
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
        refresh: (...ids) => refresh(ids.map((id) => document.getElementById(id)).filter(Boolean)),
    };
    if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", changed);
    else changed();
})();
