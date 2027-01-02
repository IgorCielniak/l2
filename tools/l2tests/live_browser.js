// A small browser for test_live_web.sl: as much of a document as stdlib/web/live_pages.js uses, with the
// real script in it and real requests to the server under test.
//
//   node live_browser.js URL SCRIPT.js      SCRIPT is run with `b`, and writes with say(...)
"use strict";
const fs = require("fs"), vm = require("vm");
const VOID = new Set("area base br col embed hr img input link meta source track wbr".split(" "));

class Node {
    constructor(type, name, value) {
        this.nodeType = type; this.nodeName = name; this.nodeValue = value;
        this.childNodes = []; this.parentNode = null; this.listeners = {};
    }
    get firstChild() { return this.childNodes[0] || null; }
    get nextSibling() { const c = this.parentNode && this.parentNode.childNodes; return (c && c[c.indexOf(this) + 1]) || null; }
    remove() { if (this.parentNode) { const c = this.parentNode.childNodes; c.splice(c.indexOf(this), 1); this.parentNode = null; } }
    insertBefore(n, at) {
        n.remove();
        const c = this.childNodes;
        c.splice(at ? c.indexOf(at) : c.length, 0, n);
        n.parentNode = this;
        return n;
    }
    append(...all) { for (const n of all) this.insertBefore(n, null); }
    get textContent() { return this.nodeType === 3 ? this.nodeValue : this.childNodes.map((c) => c.textContent).join(""); }
    set textContent(v) { for (const c of [...this.childNodes]) c.remove(); this.append(new Node(3, "#text", v)); }
    addEventListener(name, f) { (this.listeners[name] = this.listeners[name] || []).push(f); }
    dispatchEvent(e) {
        if (!e.target) e.target = this;
        for (let n = this; n; n = n.parentNode) for (const f of n.listeners[e.type] || []) f(e);
        return !e.defaultPrevented;
    }
    *all() { for (const c of this.childNodes) if (c.nodeType === 1) { yield c; yield* c.all(); } }
    querySelectorAll(s) { return [...this.all()].filter((e) => e.matches(s)); }
    querySelector(s) { return this.querySelectorAll(s)[0] || null; }
}

class Element extends Node {
    constructor(name) {
        super(1, name.toUpperCase());
        this.attributes = [];
        this.dataset = new Proxy(this, {
            get: (t, k) => (typeof k === "string" ? t.getAttribute("data-" + k) ?? undefined : undefined),
        });
        this.focused = 0;
        this.style = {};
    }
    getAttribute(n) { const a = this.attributes.find((a) => a.name === n); return a ? a.value : null; }
    hasAttribute(n) { return this.getAttribute(n) !== null; }
    setAttribute(n, v) { const a = this.attributes.find((a) => a.name === n); if (a) a.value = String(v); else this.attributes.push({ name: n, value: String(v) }); }
    removeAttribute(n) { this.attributes = this.attributes.filter((a) => a.name !== n); }
    get id() { return this.getAttribute("id") || ""; }
    get target() { return this.getAttribute("target") || ""; }
    get src() { return this.hasAttribute("src") ? new URL(this.getAttribute("src"), world.location.href).href : ""; }
    get href() { return new URL(this.getAttribute("href"), world.location.href).href; }
    get method() { return (this.getAttribute("method") || "get").toLowerCase(); }
    get enctype() { return this.getAttribute("enctype") || "application/x-www-form-urlencoded"; }
    get name() { return this.getAttribute("name") || ""; }
    get form() { return this.hasAttribute("form") ? world.document.getElementById(this.getAttribute("form")) : this.closest("form"); }
    get elements() { return [...world.document.all()].filter((e) => /^(INPUT|TEXTAREA|SELECT|BUTTON)$/.test(e.nodeName) && e.form === this); }
    // A field's value is what was typed, else what the page says.
    get defaultValue() { return this.nodeName === "TEXTAREA" ? this.textContent.replace(/^\n/, "") : this.getAttribute("value") || ""; }
    get defaultChecked() { return this.hasAttribute("checked"); }
    get value() {
        if (this.typed !== undefined) return this.typed;
        if (this.nodeName !== "SELECT") return this.defaultValue;
        const o = this.querySelector("option[selected]") || this.querySelector("option");
        return o ? o.getAttribute("value") : "";
    }
    set value(v) { this.typed = v; }
    get checked() { return this.ticked === undefined ? this.defaultChecked : this.ticked; }
    set checked(v) { this.ticked = v; }
    closest(s) { for (let n = this; n && n.nodeType === 1; n = n.parentNode) if (n.matches(s)) return n; return null; }
    matches(s) {
        const m = /^([a-z0-9]*)((?:\.[\w-]+|#[\w-]+|\[[\w-]+(?:="[^"]*")?\])*)$/.exec(s);
        if (!m) throw new Error("selector " + s);
        if (m[1] && this.nodeName !== m[1].toUpperCase()) return false;
        return (m[2].match(/\.[\w-]+|#[\w-]+|\[[^\]]*\]/g) || []).every((p) => {
            if (p[0] === ".") return (this.getAttribute("class") || "").split(" ").includes(p.slice(1));
            if (p[0] === "#") return this.id === p.slice(1);
            const [n, v] = p.slice(1, -1).split("=");
            return v === undefined ? this.hasAttribute(n) : this.getAttribute(n) === v.slice(1, -1);
        });
    }
    get children() { return this.childNodes.filter((n) => n.nodeType === 1); }
    showModal() { this.setAttribute("open", ""); }
    close() { this.removeAttribute("open"); this.dispatchEvent(event("close")); }
    focus() { world.document.activeElement = this; }
    blur() { world.document.activeElement = world.document.body; }
    select() { world.document.selected = this; }
    scrollIntoView() { world.scrolled = this.id; }
    click() {
        const e = event("click", { button: 0 });
        if (this.dispatchEvent(e) && this.nodeName === "BUTTON" && this.form) this.form.requestSubmit(this);
    }
    requestSubmit(by) { this.dispatchEvent(event("submit", { submitter: by || null })); }
    get outerHTML() { return html(this); }
}

const text = (s) => s.replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&quot;/g, '"').replace(/&#39;/g, "'").replace(/&amp;/g, "&");
const html = (n) => {
    if (n.nodeType === 3) return n.nodeValue;
    if (n.nodeType !== 1) return n.childNodes.map(html).join("");
    const name = n.nodeName.toLowerCase();
    return `<${name}${n.attributes.map((a) => ` ${a.name}="${a.value}"`).join("")}>` + (VOID.has(name) ? "" : n.childNodes.map(html).join("") + `</${name}>`);
};

class Document extends Node {
    constructor() { super(9, "#document"); this.readyState = "complete"; this.hidden = false; }
    // (what is selected, as Ctrl C takes it)
    execCommand(what) { b.copied = what === "copy" ? this.selected.value : ""; return true; }
    get documentElement() { return this.childNodes.find((n) => n.nodeName === "HTML"); }
    get head() { return this.querySelector("head"); }
    get body() { return this.querySelector("body"); }
    get scripts() { return this.querySelectorAll("script"); }
    get title() { const t = this.querySelector("title"); return t ? t.textContent : ""; }
    set title(v) { const t = this.querySelector("title"); if (t) t.textContent = v; }
    getElementById(id) { return [...this.all()].find((e) => e.id === id) || null; }
    createElement(n) { return new Element(n); }
    importNode(n) {
        const c = n.nodeType === 1 ? new Element(n.nodeName) : new Node(n.nodeType, n.nodeName, n.nodeValue);
        if (n.nodeType === 1) c.attributes = n.attributes.map((a) => ({ ...a }));
        for (const k of n.childNodes) c.append(this.importNode(k));
        return c;
    }
}

function parse(s) {
    const doc = new Document();
    let at = doc;
    for (const [part] of s.matchAll(/<!doctype[^>]*>|<\/?[a-zA-Z](?:"[^"]*"|[^>"])*>|[^<]+/g)) {
        if (part.startsWith("<!")) continue;
        if (part[0] !== "<") { if (at !== doc) at.append(new Node(3, "#text", text(part))); continue; }
        if (part[1] === "/") {
            while (at.nodeName !== part.slice(2, -1).toUpperCase()) at = at.parentNode;
            at = at.parentNode;
            continue;
        }
        const name = /^<([\w-]+)/.exec(part)[1], e = new Element(name);
        for (const m of part.slice(name.length + 1, -1).matchAll(/([\w:-]+)(?:="([^"]*)")?/g)) e.setAttribute(m[1], text(m[2] || ""));
        at.append(e);
        if (!VOID.has(name)) at = e;
    }
    // (a piece of a page: a browser puts it in a body)
    if (!doc.documentElement) {
        const h = new Element("html"), b = new Element("body");
        h.append(new Element("head")); h.append(b);
        for (const n of [...doc.childNodes]) b.append(n);
        doc.append(h);
    }
    return doc;
}

const event = (type, more) => ({ type, defaultPrevented: false, preventDefault() { this.defaultPrevented = true; }, ...more });

class EventSource {
    constructor(url) {
        this.readyState = 0;
        this.stop = new AbortController();
        b.sources.push(this);
        this.run(new URL(url, world.location.href).href);
    }
    async run(url) {
        try {
            const r = await fetch(url, { signal: this.stop.signal });
            if (r.status !== 200) { this.readyState = 2; this.onerror(); return; }
            this.readyState = 1;
            let have = "";
            for await (const piece of r.body.pipeThrough(new TextDecoderStream())) {
                have += piece;
                for (let i; (i = have.indexOf("\n\n")) >= 0; have = have.slice(i + 2)) {
                    const got = {};
                    for (const l of have.slice(0, i).split("\n")) { const k = l.indexOf(": "); if (k > 0) got[l.slice(0, k)] = l.slice(k + 2); }
                    if (got.data) { b.heard.push(got.data); this.onmessage({ data: got.data, lastEventId: got.id || "" }); }
                }
            }
        } catch (e) { /* the server is gone */ }
        // (a browser connects again by itself)
        if (this.readyState === 2) return;
        this.readyState = 0;
        this.onerror();
        setTimeout(() => { if (this.readyState !== 2) this.run(url); }, 300);
    }
    close() { this.readyState = 2; this.stop.abort(); }
}

const world = {
    fs, console, URL, URLSearchParams, AbortController, CustomEvent: class { constructor(type, o) { Object.assign(this, event(type, o)); } },
    setTimeout, clearTimeout, EventSource, navigator: { clipboard: { writeText: async (t) => { b.copied = t; } } },
    FormData: class {
        constructor(form) {
            this.list = [];
            for (const e of form.elements) {
                if (!e.name || !/^(INPUT|TEXTAREA|SELECT)$/.test(e.nodeName)) continue;
                if (/^(checkbox|radio)$/.test(e.getAttribute("type")) && !e.checked) continue;
                this.append(e.name, e.value);
            }
        }
        append(k, v) { this.list.push([k, v]); }
        [Symbol.iterator]() { return this.list[Symbol.iterator](); }
    },
    DOMParser: class { parseFromString(s) { return parse(s); } },
    fetch: async (url, o = {}) => {
        b.asked.push((o.method || "GET") + " " + url.replace(world.location.origin, "") + (o.headers && o.headers["X-Live-Part"] ? " #" + o.headers["X-Live-Part"] : ""));
        const r = await fetch(url, o);
        return r;
    },
    scrollY: 0, scrollTo: (x, y) => { world.scrollY = y; world.scrolled = "top"; }, confirm: (q) => { b.questions.push(q); return b.yes; },
    history: {
        list: [], at: 0,
        pushState(s, _, u) { this.list.splice(this.at + 1); this.list.push({ s, u: new URL(u || world.location.href, world.location.href).href }); this.at++; place(u); },
        replaceState(s, _, u) { this.list[this.at] = { s, u: new URL(u || world.location.href, world.location.href).href }; if (u) place(u); },
        back() { this.at--; place(this.list[this.at].u); for (const f of windowListeners.popstate || []) f({ state: this.list[this.at].s }); },
    },
};
const windowListeners = {};
world.addEventListener = (n, f) => (windowListeners[n] = windowListeners[n] || []).push(f);
world.window = world;
let loads = 0;
const place = (u) => { const l = new URL(u, world.location ? world.location.href : undefined); Object.defineProperty(l, "href", { get: () => l.toString(), set: (v) => load(new URL(v, l.toString()).toString()) }); l.reload = () => load(l.toString()); world.location = l; };

// Loads a page as a whole, with its script.
async function load(url) {
    loads++;
    const r = await fetch(url);
    place(r.url);
    const doc = parse(await r.text());
    doc.activeElement = doc.body;
    doc.implementation = { createHTMLDocument: (t) => parse(`<html><head><title>${t}</title></head><body></body></html>`) };
    world.document = doc;
    world.history.list = [{ s: null, u: r.url }]; world.history.at = 0;
    for (const s of doc.scripts) {
        doc.currentScript = s;
        vm.runInNewContext(await (await fetch(s.src)).text(), world, { filename: s.src });
        doc.currentScript = null;
    }
}

const b = {
    world, load, sources: [], heard: [], asked: [], questions: [], yes: true, copied: "",
    get loads() { return loads; },
    get doc() { return world.document; },
    $: (s) => world.document.querySelector(s),
    // Waits until it is so (a second at most).
    async until(f) { for (let i = 0; i < 200; i++) { if (f()) return true; await new Promise((r) => setTimeout(r, 5)); } return false; },
    rest: (ms) => new Promise((r) => setTimeout(r, ms)),
    type(s, v) { const e = b.$(s); e.value = v; e.focus(); e.dispatchEvent(event("input", {})); },
    key(k) { (world.document.activeElement || world.document.body).dispatchEvent(event("keydown", { key: k })); },
    event,
};
(async () => {
    await load(process.argv[2]);
    await vm.runInNewContext("(async () => {" + fs.readFileSync(process.argv[3], "utf8") + "\n})()",
        { b, $: b.$, say: (...x) => console.log(...x), fetch, setTimeout, URLSearchParams });
    process.exit(0);
})().catch((e) => { console.log("FAILED", e.stack); process.exit(1); });
