import { el } from "./core.js";

const DRAG = "#top, #side .head";
const NOT_DRAG = "a, button, input, select, textarea, label";

const GLYPHS = {
    minimize: "M3 4.5l3 3 3-3",
    maximize: "M2 4.5V2h2.5M7.5 2H10v2.5M10 7.5V10H7.5M4.5 10H2V7.5",
    restore: "M4.5 2v2.5H2M10 4.5H7.5V2M7.5 10V7.5H10M2 7.5h2.5V10",
    close: "M3 3l6 6M9 3l-6 6",
};

function glyph(name) {
    const ns = "http://www.w3.org/2000/svg";
    const svg = document.createElementNS(ns, "svg");
    svg.setAttribute("viewBox", "0 0 12 12");
    const path = document.createElementNS(ns, "path");
    path.setAttribute("d", GLYPHS[name]);
    svg.append(path);

    return svg;
}

export function windowChrome(api) {
    if (document.getElementById("win")) return;

    document.body.classList.add("app");
    const maxBtn = el("button.wbtn", { type: "button", onclick: () => api.toggle() });

    const sync = async () => {
        const max = (await api.state()) === "max";
        document.body.classList.toggle("maxed", max);
        maxBtn.replaceChildren(glyph(max ? "restore" : "maximize"));
        maxBtn.title = max ? "restore" : "maximize";
    };

    document.body.append(
        el(
            "div#win",
            {},
            el("button.wbtn", { type: "button", title: "minimize", onclick: () => api.minimize() }, glyph("minimize")),
            maxBtn,
            el("button.wbtn.close", { type: "button", title: "close", onclick: () => api.close() }, glyph("close")),
        ),
        ...["top", "topleft", "topright"].map((edge) =>
            el("div.wedge." + edge, {
                onmousedown: (e) => {
                    if (e.button === 0) {
                        e.preventDefault();
                        api.resize(edge);
                    }
                },
            }),
        ),
    );

    let start = null;
    const draggable = (e) => e.target.closest?.(DRAG) && !e.target.closest(NOT_DRAG);

    document.addEventListener("mousedown", (e) => {
        if (e.button !== 0 || !draggable(e)) return;

        e.preventDefault();
        start = [e.screenX, e.screenY];
    });

    document.addEventListener("mousemove", (e) => {
        if (!start) return;
        if (!(e.buttons & 1)) return void (start = null);
        if (Math.abs(e.screenX - start[0]) + Math.abs(e.screenY - start[1]) < 4) return;

        start = null;
        api.drag();
    });

    document.addEventListener("mouseup", () => (start = null));

    document.addEventListener("dblclick", (e) => {
        if (draggable(e)) api.toggle();
    });

    addEventListener("resize", sync);
    sync();
}