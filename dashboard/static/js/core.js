import { THEMES, prefs, setPref } from "./prefs.js";

export { THEMES };

const TOKEN = document.querySelector('meta[name="token"]').content;

export class ApiError extends Error {}

async function call(method, path, body) {
    const reply = await fetch("/api/v2/" + path, {
        method,
        headers: { "X-Token": TOKEN, "X-Author": "you", "Content-Type": "application/json" },
        body: body === undefined ? undefined : JSON.stringify(body),
    });

    let data = {};

    try {
        data = await reply.json();
    } catch {}

    if (!reply.ok) throw new ApiError(data.error || "request failed (" + reply.status + ")");

    return data;
}

export const api = {
    get(path, query = {}) {
        const q = Object.entries(query).filter(([, v]) => v !== undefined && v !== null && v !== "");
        return call("GET", path + (q.length ? "?" + new URLSearchParams(q) : ""));
    },
    post: (path, body = {}) => call("POST", path, body),
    stream(path, query, onData) {
        const source = new EventSource("/api/v2/" + path + "?" + new URLSearchParams({ ...query, token: TOKEN }));
        source.onmessage = (e) => onData(JSON.parse(e.data));

        return source;
    },
};

export function put(node, ...kids) {
    node.replaceChildren(...kids.flat(Infinity).filter((k) => k !== null && k !== undefined && k !== false));
    return node;
}

const PASSING = new Set(["arrive", "working"]);
const drawn = new WeakMap();

function shapeOf(node, out) {
    if (node.nodeType === 3) {
        out.push("#" + node.data);
        return;
    }

    if (node.nodeType !== 1 || node.classList.contains("ind")) return;

    const attrs = [];

    for (const a of node.attributes) {
        if (a.name === "class") {
            const cls = [...node.classList]
                .filter((c) => !PASSING.has(c))
                .sort()
                .join(" ");

            if (cls) attrs.push("class=" + cls);
        } else if (a.name === "style" && !a.value.trim()) continue;
        else if (a.name !== "disabled" || !node.classList.contains("working")) attrs.push(a.name + "=" + a.value);
    }

    if (node.type === "checkbox" || node.type === "radio") attrs.push(":checked=" + node.checked);
    else if (/^(INPUT|TEXTAREA|SELECT)$/.test(node.tagName)) attrs.push(":value=" + node.value);

    out.push("<" + node.tagName + " " + attrs.sort().join(" "));

    for (const kid of node.childNodes) shapeOf(kid, out);

    out.push(">");
}

export function shape(node) {
    const out = [];
    shapeOf(node, out);

    return out.join("\u0000");
}

export function patch(container, ...kids) {
    const fresh = kids
        .flat(Infinity)
        .filter((k) => k !== null && k !== undefined && k !== false)
        .map((k) => (k instanceof Node ? k : document.createTextNode(String(k))));

    const live = [...container.childNodes];
    const shapes = new Map();

    const shapeAt = (i) => {
        if (!shapes.has(i)) shapes.set(i, shape(fresh[i]));

        return shapes.get(i);
    };

    const keep = (old, i) => {
        if (old === fresh[i]) return true;

        const next = shapeAt(i);

        if (drawn.get(old) !== next && shape(old) !== next) return false;

        drawn.set(old, next);

        return true;
    };

    const swap = (old, i) => {
        old.replaceWith(fresh[i]);
        drawn.set(fresh[i], shapeAt(i));
    };

    let start = 0;

    while (start < live.length && start < fresh.length && keep(live[start], start)) start++;

    let liveEnd = live.length;
    let freshEnd = fresh.length;

    while (liveEnd > start && freshEnd > start && keep(live[liveEnd - 1], freshEnd - 1)) {
        liveEnd--;
        freshEnd--;
    }

    if (liveEnd === freshEnd) {
        for (let i = start; i < freshEnd; i++) if (!keep(live[i], i)) swap(live[i], i);

        return;
    }

    const anchor = live[liveEnd] || null;

    for (let i = start; i < liveEnd; i++) live[i].remove();

    for (let i = start; i < freshEnd; i++) {
        container.insertBefore(fresh[i], anchor);
        drawn.set(fresh[i], shapeAt(i));
    }
}

export function el(tag, attrs, ...kids) {
    const [head, ...classes] = tag.split(".");
    const [name, id] = head.split("#");
    const node = document.createElement(name || "div");

    if (id) node.id = id;
    if (classes.length) node.className = classes.join(" ");

    for (const [key, value] of Object.entries(attrs || {})) {
        if (value === undefined || value === null || value === false) continue;

        if (key.startsWith("on")) node.addEventListener(key.slice(2), value);
        else if (key === "class") node.className += (node.className ? " " : "") + value;
        else if (key === "text") node.textContent = value;
        else if (key === "value") node.value = value;
        else if (key === "checked") node.checked = !!value;
        else if (key === "width") node.style.width = value;
        else node.setAttribute(key, value === true ? "" : value);
    }

    for (const kid of kids.flat(Infinity)) {
        if (kid === undefined || kid === null || kid === false) continue;

        node.append(kid instanceof Node ? kid : document.createTextNode(String(kid)));
    }

    if (attrs?.onclick && classes.includes("link") && !node.hasAttribute("tabindex")) node.tabIndex = 0;

    return node;
}

const ICONS = {
    search: "M7 12.5a5.5 5.5 0 1 0 0-11 5.5 5.5 0 0 0 0 11zM11 11l3.5 3.5",
    settings:
        "M2 4.5h6.2M11.8 4.5H14M2 11.5h1.2M6.8 11.5H14M10 2.7a1.8 1.8 0 1 1 0 3.6 1.8 1.8 0 0 1 0-3.6zM5 9.7a1.8 1.8 0 1 1 0 3.6 1.8 1.8 0 0 1 0-3.6z",
    help: "M8 14.5a6.5 6.5 0 1 0 0-13 6.5 6.5 0 0 0 0 13zM6.2 6.3a1.9 1.9 0 1 1 2.6 1.8c-.5.2-.8.6-.8 1.1v.5M8 11.4v.2",
    close: "M4 4l8 8M12 4l-8 8",
    more: "M3.5 8h.01M8 8h.01M12.5 8h.01",
    menu: "M2.5 4h11M2.5 8h11M2.5 12h11",
    trash: "M2.5 4.5h11M6 4.5V3h4v1.5M4 4.5l.7 9h6.6l.7-9",
    plus: "M8 3v10M3 8h10",
    activity: "M1.5 8h3l2-5 3 10 2-5h3",
    sidebar: "M2 3h12v10H2zM6 3v10",
    keyboard: "M1.5 4h13v8h-13zM4 6.5h.01M6.5 6.5h.01M9 6.5h.01M11.5 6.5h.01M4.5 9.5h7",
    bookmark: "M4 2.5h8v11L8 10.5l-4 3z",
};

export function icon(name, label) {
    const ns = "http://www.w3.org/2000/svg";
    const svg = document.createElementNS(ns, "svg");
    svg.setAttribute("viewBox", "0 0 16 16");
    svg.setAttribute("aria-hidden", "true");
    svg.setAttribute("focusable", "false");

    const path = document.createElementNS(ns, "path");
    path.setAttribute("d", ICONS[name] || "");

    if (name === "more") path.setAttribute("stroke-width", "2.4");

    svg.append(path);

    return label ? [svg, el("span.sr", {}, label)] : svg;
}

export function iconBtn(name, label, onclick, cls = "") {
    const button = btn(icon(name), onclick, label, "quiet icon-btn " + cls);
    button.setAttribute("aria-label", label);

    return button;
}

export function segmented(label, options, value, onpick, cls = "") {
    const box = el("div.seg" + (cls ? "." + cls : ""), { role: "radiogroup", "aria-label": label });

    const pick = (button) => {
        for (const b of box.children) {
            const on = b === button;
            b.classList.toggle("on", on);
            b.setAttribute("aria-checked", on ? "true" : "false");
            b.tabIndex = on ? 0 : -1;
        }

        onpick(button.dataset.v);
    };

    for (const [v, text, title] of options) {
        const on = String(v) === String(value);

        box.append(
            el(
                "button" + (on ? ".on" : ""),
                {
                    type: "button",
                    role: "radio",
                    "aria-checked": on ? "true" : "false",
                    tabindex: on ? "0" : "-1",
                    "data-v": v,
                    title,
                    onclick: (e) => pick(e.currentTarget),
                },
                text,
            ),
        );
    }

    if (!box.querySelector(".on") && box.firstChild) box.firstChild.tabIndex = 0;

    box.addEventListener("keydown", (e) => {
        const all = [...box.children];
        const at = all.indexOf(document.activeElement);
        let next = null;

        if (e.key === "ArrowRight" || e.key === "ArrowDown") next = all[(at + 1) % all.length];
        else if (e.key === "ArrowLeft" || e.key === "ArrowUp") next = all[(at - 1 + all.length) % all.length];
        else if (e.key === "Home") next = all[0];
        else if (e.key === "End") next = all[all.length - 1];

        if (!next) return;

        e.preventDefault();
        e.stopPropagation();
        next.focus();
        pick(next);
    });

    return box;
}

export const btn = (label, onclick, title, cls = "") =>
    el("button.btn" + (cls ? "." + cls.trim().split(/\s+/).join(".") : ""), { type: "button", onclick, title }, label);

export function action(label, run, title, cls = "") {
    const button = btn(
        label,
        async (e) => {
            e?.stopPropagation?.();

            if (button.disabled) return;

            button.disabled = true;
            button.classList.add("working");

            try {
                await run();
            } catch (problem) {
                toast(problem);
            } finally {
                button.disabled = false;
                button.classList.remove("working");
            }
        },
        title,
        cls,
    );

    return button;
}

export function entry(
    name,
    onenter,
    { placeholder, multiline = false, value = "", keep = false, submit = "add", submitTitle } = {},
) {
    const input = el(multiline ? "textarea" : "input", {
        "aria-label": name,
        placeholder,
        spellcheck: "false",
        autocomplete: "off",
        rows: multiline ? 2 : undefined,
    });

    input.value = value;

    const send = () => {
        const text = input.value;

        if (!keep && !text.trim()) return input.focus();
        if (!keep) input.value = "";

        sync();

        Promise.resolve()
            .then(() => onenter(text, input))
            .catch((problem) => {
                if (!input.value) input.value = text;

                sync();
                toast(problem);
            });
    };

    const button = btn(submit, send, submitTitle || (multiline ? "ctrl+enter" : "enter"), "small");
    const sync = () => button.classList.toggle("ready", keep || !!input.value.trim());

    input.addEventListener("input", sync);

    input.addEventListener("keydown", (e) => {
        e.stopPropagation();

        if (e.key === "Escape") return input.blur();
        if (e.key !== "Enter" || (multiline && !e.ctrlKey)) return;

        e.preventDefault();
        send();
    });

    sync();

    const box = el("div.entry", {}, input, button);
    box.input = input;

    return box;
}

export function toast(problem, kind = "bad") {
    document.querySelector(".toast")?.remove();

    const leave = () => {
        node.classList.add("closing");
        setTimeout(() => node.remove(), 240);
    };

    const node = el("div.toast." + kind, {
        role: kind === "bad" ? "alert" : "status",
        onclick: leave,
        title: "click to dismiss",
    });

    document.body.append(node);
    requestAnimationFrame(() => put(node, problem?.message || String(problem)));
    setTimeout(leave, kind === "bad" ? 9000 : 4000);
}

export const tell = (text) => toast(text, "ok");

let openMenu = null;
let menuAnchor = null;

export function menu(anchor, items, { width } = {}) {
    if (openMenu && menuAnchor === anchor) return closeMenu();

    closeMenu();
    menuAnchor = anchor;

    const box = el(
        "div.menu",
        { role: "menu" },
        items.map((item) =>
            item.section
                ? el("div.label", { role: "presentation" }, item.section)
                : el(
                      "button.opt" + (item.on ? ".on" : "") + (item.danger ? ".danger" : ""),
                      {
                          type: "button",
                          role: "menuitem",
                          tabindex: "-1",
                          title: item.title,
                          onclick: () => {
                              closeMenu(true);
                              item.run();
                          },
                      },
                      item.node || null,
                      el("span.grow.nowrap", {}, item.label),
                      item.hint ? el("span.faint.small", {}, item.hint) : null,
                  ),
        ),
    );

    box.addEventListener("keydown", (e) => {
        const opts = [...box.querySelectorAll(".opt")];
        const at = opts.indexOf(document.activeElement);
        let next = null;

        if (e.key === "ArrowDown") next = opts[(at + 1) % opts.length];
        else if (e.key === "ArrowUp") next = opts[(at - 1 + opts.length) % opts.length];
        else if (e.key === "Home") next = opts[0];
        else if (e.key === "End") next = opts[opts.length - 1];
        else if (e.key === "Escape") {
            e.preventDefault();
            e.stopPropagation();
            closeMenu(true);

            return;
        } else if (e.key === "Tab") closeMenu();

        if (!next) return;

        e.preventDefault();
        next.focus();
    });

    document.body.append(box);
    const r = anchor.getBoundingClientRect();

    if (width) box.style.width = width + "px";

    const w = box.offsetWidth;
    box.style.left = Math.max(8, Math.min(r.left, innerWidth - w - 8)) + "px";
    box.style.top = r.bottom + 4 + "px";

    if (r.bottom + 4 + box.offsetHeight > innerHeight - 8) {
        box.style.top = Math.max(8, r.top - box.offsetHeight - 4) + "px";
        box.classList.add("up");
    }

    if (box.offsetLeft + w / 2 > r.right)
        box.style.transformOrigin = (box.classList.contains("up") ? "bottom" : "top") + " right";

    openMenu = box;
    anchor.classList.add("open");
    anchor.setAttribute("aria-expanded", "true");
    (box.querySelector(".opt.on") || box.querySelector(".opt"))?.focus({ preventScroll: true });
    setTimeout(() => document.addEventListener("mousedown", outside), 0);
}

function outside(e) {
    if (openMenu && !openMenu.contains(e.target) && !menuAnchor?.contains(e.target)) closeMenu();
}

export function closeMenu(refocus = false) {
    if (!openMenu) return false;

    const box = openMenu;
    const anchor = menuAnchor;
    box.classList.add("closing");
    setTimeout(() => box.remove(), 240);
    openMenu = null;
    anchor?.classList.remove("open");
    anchor?.setAttribute("aria-expanded", "false");
    menuAnchor = null;
    document.removeEventListener("mousedown", outside);

    if (refocus && anchor?.isConnected && box.contains(document.activeElement)) anchor.focus({ preventScroll: true });

    return true;
}

export function theme() {
    return prefs().theme;
}

export function setTheme(name) {
    setPref("theme", name);
}

export function swatch(colors) {
    return el(
        "span.swatch",
        {},
        colors.map((c) => {
            const s = el("span");
            s.style.background = c;

            return s;
        }),
    );
}

export function outcome(verdict, running) {
    if (running) return { word: "running", tone: "run" };

    const text = verdict?.text || "";

    if (verdict?.level === "bad")
        return {
            word: /did not load/.test(text) ? "did not load" : /step budget/.test(text) ? "never stopped" : "failed",
            tone: "bad",
        };

    if (/still waiting/.test(text)) return { word: "waiting", tone: "warn" };
    if (verdict?.level === "warn") return { word: "stopped", tone: "warn" };

    return { word: "finished", tone: "ok" };
}

export function pill(verdict, running) {
    const o = outcome(verdict, running);
    return el("span.pill." + o.tone, { title: verdict?.text || "" }, o.word);
}

export function mark(verdict, running) {
    if (!verdict && !running) return null;

    const o = outcome(verdict, running);
    return o.tone === "ok" ? null : el("span.mark." + o.tone, { title: verdict?.text || "" }, o.word);
}

export const CASE_STATES = [
    ["open", "open"],
    ["stuck", "stuck"],
    ["done", "done"],
];

export function runTime(id) {
    const m = /^\d{8}-(\d\d)(\d\d)(\d\d)/.exec(id || "");
    return m ? m[1] + ":" + m[2] + ":" + m[3] : id;
}

export function runDay(id) {
    const m = /^(\d{4})(\d\d)(\d\d)-/.exec(id || "");

    if (!m) return "";

    const d = new Date(+m[1], +m[2] - 1, +m[3]);
    const today = new Date();

    if (d.toDateString() === today.toDateString()) return "today";

    today.setDate(today.getDate() - 1);

    if (d.toDateString() === today.toDateString()) return "yesterday";

    return d.toLocaleDateString(undefined, { month: "short", day: "numeric" });
}

export function clip(text, n = 200) {
    text = String(text ?? "");
    return text.length > n ? text.slice(0, n) + "…" : text;
}

export function plural(n, word, many) {
    return n + " " + (n === 1 ? word : many || word + "s");
}

export function dotted(path) {
    return String(path)
        .split(".")
        .flatMap((part, i) => (i ? [".", document.createElement("wbr"), part] : [part]));
}

export function lastPart(path) {
    return String(path || "")
        .split(".")
        .slice(-1)[0];
}

export function show(value) {
    if (!value || typeof value !== "object") return String(value);

    const kind = value.type;

    if (kind === "Instance") return value.class === "DataModel" ? "game" : value.path || "<" + value.class + ">";

    if (kind === "string")
        return JSON.stringify(value.v ?? "") + (value.n > (value.v || "").length ? "…(" + value.n + " chars)" : "");

    if (kind === "buffer") return "buffer of " + value.n + " bytes";
    if (kind === "boolean") return value.v ? "true" : "false";
    if (kind === "number") return String(value.v);
    if (kind === "nil") return "nil";
    if ("v" in value) return kind + "(" + value.v + ")";

    return "a " + (kind || "value");
}

const TOUCH = [
    [/^GetService (.+)$/, "got the service $1"],
    [/^connect (.+)$/, "listens to $1"],
    [/^signal wait (.+)$/, "waits for $1"],
    [/^write (.+?) = (.+)$/, "set $1 to $2"],
    [/^read (.+?) \(unset\)$/, "read $1 (never set)"],
    [/^task\.wait (.+)$/, "waits $1 s"],
    [/^wait (.+)$/, "waits $1 s"],
    [/^task\.delay (.+)$/, "schedules something in $1 s"],
    [/^Instance\.new (.+)$/, "created a $1"],
    [/^Destroy (.+)$/, "destroyed $1"],
    [/^WaitForChild created (.+) \/ (.+)$/, "invented $2 in $1 (not in the dump)"],
    [/^WaitForChild (.+) \/ (.+)$/, "waits for $2 in $1"],
    [/^FindFirstChild miss (.+) \/ (.+)$/, "looked for $2 in $1, not found"],
    [/^GetAttribute (.+?) (".*?") -> (.+)$/, "read attribute $2 of $1 → $3"],
    [/^SetAttribute (.+?) (".*?") = (.+)$/, "set attribute $2 of $1 to $3"],
    [/^THREAD ERROR (.+)$/, "thread died: $1"],
    [/^unimplemented (.+)$/, "used $1, not in the emulator"],
    [/^loadstring called$/, "called loadstring"],
    [/^require (.+)$/, "required $1"],
];

export const HIDE =
    " -kind:time -kind:count -kind:report -kind:checkhits -kind:exit -kind:capped -kind:profile -kind:inspect";

export function describe(e) {
    const args = Array.isArray(e.args) ? e.args : [];
    const ret = Array.isArray(e.ret) ? e.ret : [];
    const list = (values) => values.map(show).join(", ");

    switch (e.k) {
        case "call": {
            const own = e.target && args[0]?.type === "Instance" ? args.slice(1) : args;
            const result = e.ok === 0 ? " → error: " + list(ret) : ret.length ? " → " + list(ret) : "";
            const on = e.tclass === "DataModel" ? "game" : e.target;
            return "called " + e.api + (on ? " on " + on : "") + (own.length ? " with " + list(own) : "") + result;
        }

        case "read":
            return "read " + (e.target || "?") + "." + (args[0]?.v ?? "?") + " → " + list(ret);

        case "send":
            return (
                "sent " +
                e.api +
                " to " +
                (e.target || "?") +
                (args.length ? " with " + args.map((a) => a.text ?? show(a)).join(", ") : "")
            );

        case "server":
            return e.api === "OnClientEvent"
                ? "server fired " + e.target + (args.length ? " with " + list(args) : "")
                : "server answered " + e.target + " with " + list(ret);

        case "check":
            return (
                "compared " +
                (e.a ?? "?") +
                " " +
                (e.api || "==") +
                " " +
                (e.b ?? "?") +
                " → " +
                e.r +
                (e.forced ? " (forced)" : "")
            );

        case "http":
            return e.api + " " + e.target + " → " + e.status + " (" + e.source + ", " + e.size + " bytes)";

        case "chunk":
            return "loadstring " + e.target + " (" + e.size + " bytes): " + (e.body || "");

        case "file":
            return "wrote file " + e.target + " (" + e.size + " bytes)";

        case "main":
            return e.line ? "stopped with an error: " + e.line : "start-up code finished";

        case "print":

        case "warn":
            return (e.k === "warn" ? "warned: " : "printed: ") + (e.line || "");

        case "engine":
            return "engine: " + (e.line || "");

        case "caught":
            return "caught error: " + (e.line || "");

        case "touch": {
            const line = e.line || "";
            for (const [pattern, text] of TOUCH) if (pattern.test(line)) return line.replace(pattern, text);
            return line;
        }

        default:
            return e.k + (e.line ? ": " + e.line : "");
    }
}

export function eventTone(e) {
    if (e.k === "send" || e.k === "server") return "send";
    if ((e.k === "main" && e.line) || e.ok === 0 || /ERROR/.test(e.line || "")) return "bad";
    if (e.k === "check") return "check";

    return "";
}

export function where(site, ln) {
    if (!site) return "";

    const name = state.labels.get("site:" + site);

    if (name) return name;

    return ln ? "line " + ln : "fn " + site.split("|").slice(-2, -1)[0];
}

export function route() {
    const [path, query] = location.hash.replace(/^#\/?/, "").split("?");

    const parts = path
        .split("/")
        .filter(Boolean)
        .map((part) => {
            try {
                return decodeURIComponent(part);
            } catch {
                return part;
            }
        });

    return {
        game: parts[0],
        screen: parts[1] || "home",
        a: parts[2],
        b: parts[3],
        c: parts[4],
        q: Object.fromEntries(new URLSearchParams(query || "")),
    };
}

export function href(game, ...parts) {
    let query = "";

    if (parts.length && parts[parts.length - 1] && typeof parts[parts.length - 1] === "object") {
        const q = Object.entries(parts.pop()).filter(([, v]) => v !== undefined && v !== null && v !== "");
        query = q.length ? "?" + new URLSearchParams(q) : "";
    }

    return (
        "#/" +
        [game, ...parts]
            .filter((p) => p !== undefined && p !== null)
            .map(encodeURIComponent)
            .join("/") +
        query
    );
}

export function go(...args) {
    location.hash = href(...args);
}

const listeners = new Set();

export const SCRATCH = "-";

export const gameLabel = (game) => (game === SCRATCH ? "single scripts" : game);

export const state = {
    game: null,
    selection: null,
    labels: new Map(),
    cases: [],
    scripts: [],
    remotes: [],
    classes: [],
    follow: false,
    running: [],
};

export function select(target, info = {}) {
    state.selection = target ? { target, game: state.game, ...info } : null;
    for (const fn of listeners) fn(state.selection);
    clearTimeout(select.timer);
    select.timer = setTimeout(() => api.post("ui/selection", { selection: state.selection }).catch(() => {}), 250);
}

export function onSelect(fn) {
    listeners.add(fn);
}

export async function loadLabels() {
    if (!state.game) return;

    const { labels } = await api.get("labels", { game: state.game });
    state.labels = new Map(labels.map((l) => [l.target, l.name]));
}

export function scriptByRef(ref) {
    return state.scripts.find((s) => s.ref === ref);
}

export const KINDS = { LocalScript: "client", ModuleScript: "module", Script: "server", Chain: "chain" };

export function redraw(container, ...children) {
    keepState(container, () => put(container, ...children));
}

export function keepState(container, change) {
    const typed = new Map();

    for (const input of container.querySelectorAll("input:not([type=checkbox]), textarea")) {
        const key = input.getAttribute("aria-label");

        if (key && input.value) typed.set(key, input.value);
    }

    const open = new Set(
        [...container.querySelectorAll("details[data-key]")].filter((n) => n.open).map((n) => n.dataset.key),
    );

    const active = document.activeElement && container.contains(document.activeElement) ? document.activeElement : null;
    const focusKey = active?.getAttribute("aria-label");

    const caret =
        active && "selectionStart" in active && active.tagName !== "SELECT"
            ? [active.selectionStart, active.selectionEnd]
            : null;

    const scroller = container.closest("#main, #right") || container;
    const scroll = scroller.scrollTop;
    change();

    for (const node of container.querySelectorAll("details[data-key]"))
        if (open.has(node.dataset.key)) node.open = true;

    for (const input of container.querySelectorAll("input:not([type=checkbox]), textarea")) {
        const key = input.getAttribute("aria-label");

        if (typed.has(key) && !input.value) input.value = typed.get(key);

        if (focusKey && key === focusKey) {
            input.focus();

            if (caret) {
                try {
                    input.setSelectionRange(caret[0], caret[1]);
                } catch {}
            }
        }
    }

    scroller.scrollTop = scroll;
}

export function kv(...pairs) {
    const cells = [];

    for (let i = 0; i < pairs.length; i += 2) {
        if (pairs[i] === null || pairs[i] === undefined) continue;

        for (const p of [pairs[i], pairs[i + 1]])
            cells.push(
                p instanceof Node ? p : el("span", {}, p === undefined || p === null || p === "" ? "–" : String(p)),
            );
    }

    return el("div.kv", {}, cells);
}

export function panel(title, count, extra, ...body) {
    return el(
        "div.panel",
        {},
        title
            ? el(
                  "div.ph2",
                  {},
                  el(
                      "h2.grow",
                      {},
                      title,
                      count !== undefined && count !== null ? el("span.n", {}, String(count)) : null,
                  ),
                  extra,
              )
            : null,
        body,
    );
}

export const caret = () => el("span.caret");