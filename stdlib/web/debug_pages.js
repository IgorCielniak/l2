// The browser's part of stdlib/web/debug_pages.sl: the page is shown again when a file of the program
// changed, and what is wrong in one is shown over it. web_debug.sl gives it `at`: which start of
// the program the page is from, and how many changes it has.
(function (at) {
    "use strict";
    let shown = at, box = null, text = null;

    function say(wrong, busy) {
        if (!wrong && !busy) {
            if (box) box.remove();
            box = null;
            return;
        }
        if (!box) {
            box = document.createElement("div");
            box.setAttribute("role", "alert");
            box.setAttribute("data-debug", "");
            Object.assign(box.style, {
                position: "fixed", left: 0, right: 0, bottom: 0, zIndex: 2147483647, maxHeight: "60vh", overflow: "auto",
                background: "#000", color: "#fff", borderTop: "1px solid #fff", padding: "1rem", boxSizing: "border-box",
            });
            const close = document.createElement("button");
            text = document.createElement("pre");
            close.type = "button";
            close.textContent = "Hide";
            Object.assign(close.style, { float: "right", background: "#000", color: "#fff", border: "1px solid #fff", padding: ".2rem .6rem", font: "14px sans-serif" });
            close.addEventListener("click", () => say(""));
            Object.assign(text.style, { margin: 0, background: "none", color: "inherit", border: 0, padding: 0, font: "14px/1.4 monospace", whiteSpace: "pre-wrap" });
            box.append(close, text);
            // (outside of the body, which a new page takes the place of)
            document.documentElement.append(box);
        }
        text.textContent = wrong || "Building the program anew...";
    }

    function again(whole) {
        if (whole || !window.live) return location.reload();
        for (const l of document.querySelectorAll('link[rel="stylesheet"]')) l.setAttribute("href", l.getAttribute("href"));
        window.live.refresh();
    }

    function listen() {
        const source = new EventSource("/-l2/debug");
        source.onmessage = (e) => {
            const said = JSON.parse(e.data);
            say(said.error, said.busy);
            if (said.at === shown) return;
            // (another start of the program: its scripts may be others too)
            const whole = said.whole || said.at.split(".")[0] !== shown.split(".")[0];
            shown = said.at;
            again(whole);
        };
        source.onerror = () => {
            if (source.readyState === 2) setTimeout(listen, 1000);
        };
    }
    listen();
})
