import {
    api,
    el,
    btn,
    route,
    go,
    href,
    state,
    select,
    onSelect,
    loadLabels,
    clip,
    put,
    patch,
    lastPart,
    toast,
    menu,
    closeMenu,
    THEMES,
    setTheme,
    mark,
    KINDS,
    plural,
    runTime,
    pill,
    icon,
    iconBtn,
    segmented,
    SCRATCH,
    gameLabel,
} from "./core.js";

import { calm, pref, setPref, onPrefs, SIZES } from "./prefs.js";
import { openSettings, openCleanup } from "./settings.js";
import { openHelp } from "./help.js";

import { windowChrome } from "./window.js";
import { homeScreen } from "./home.js";
import { scriptScreen } from "./script.js";
import { newChain } from "./chain.js";
import { workScreen } from "./work.js";
import { compareScreen } from "./compare.js";
import { details } from "./inspector.js";

const side = document.getElementById("side");
const top = document.getElementById("top");
const main = document.getElementById("main");
const right = document.getElementById("right");
const status = document.getElementById("status");

let games = [];
let activity = [];
let activitySource = null;
let lastActivity = 0;
let screenCleanup = null;
let booted = false;
let connected = true;
const listeners = new Set();

export function onActivity(fn) {
    listeners.add(fn);
    return () => listeners.delete(fn);
}

let sideFilter = "";
let sideKind = localStorage.getItem("v2-kind") || "client";

const groupState = (() => {
    try {
        const v = JSON.parse(localStorage.getItem("v2-groups") || "{}");
        return v && !Array.isArray(v) && typeof v === "object" ? v : {};
    } catch {
        return {};
    }
})();

function drawSide() {
    const pick = el(
        "select",
        { "aria-label": "game", title: "game", onchange: (e) => go(e.target.value) },
        [SCRATCH, ...games].map((g) =>
            el("option", { value: g, selected: g === state.game ? true : undefined }, gameLabel(g)),
        ),
    );

    const filter = el("input", {
        "aria-label": "filter cases, chains and scripts",
        placeholder: "filter scripts and cases",
        spellcheck: "false",
        autocomplete: "off",
        value: sideFilter,
    });

    const clear = iconBtn("close", "clear the filter", () => {
        filter.value = "";
        sideFilter = "";
        clear.hidden = true;
        drawSideList();
        filter.focus();
    });

    clear.hidden = !sideFilter;

    filter.addEventListener("input", () => {
        sideFilter = filter.value;
        clear.hidden = !sideFilter;
        drawSideList();
    });

    filter.addEventListener("keydown", (e) => {
        e.stopPropagation();

        if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === "b") {
            e.preventDefault();
            toggleSide();
        } else if (e.key === "Escape") {
            if (!filter.value && closeOverlay()) return;

            filter.value = "";
            sideFilter = "";
            clear.hidden = true;
            drawSideList();
            filter.blur();
        }
    });

    put(
        side,
        el("div.head", {}, games.length ? pick : el("div.game-name", {}, gameLabel(state.game))),
        el("div.filter", {}, el("span.filter-icon", {}, icon("search")), filter, clear),
        el("nav#side-list.scroll", { "aria-label": "cases, chains and scripts" }),
    );

    drawSideList();
}

function drawSideList() {
    const list = document.getElementById("side-list");

    if (!list) return;

    const r = route();
    const lower = sideFilter.trim().toLowerCase();
    const here = currentScript(r);
    const scroll = list.scrollTop;

    const cases = state.cases.filter(
        (c) =>
            !lower ||
            c.title.toLowerCase().includes(lower) ||
            (c.script && (scriptPath(c.script) || "").toLowerCase().includes(lower)),
    );

    const caseRows = cases.map((c) => {
        const s = c.script && state.scripts.find((x) => x.ref === c.script);
        const on = (r.screen === "case" && String(c.id) === r.a) || (here?.case === c.id && r.screen !== "case");

        return el(
            "a.item" + (on ? ".here" : ""),
            { href: href(state.game, "case", c.id), title: s ? s.path : c.title },
            el("span.nowrap", {}, c.title),
            el(
                "span.end",
                {},
                mark(s?.last?.verdict, running(s)),
                c.state !== "open" ? el("span.tag" + (c.state === "stuck" ? ".warn" : ""), {}, c.state) : null,
            ),
        );
    });

    const chainRows = state.scripts
        .filter(
            (s) =>
                s.kind === "Chain" &&
                (!lower || s.path.toLowerCase().includes(lower) || (s.title || "").toLowerCase().includes(lower)),
        )
        .map((s) => scriptItem(s, here));

    const counts = { client: 0, module: 0, protected: 0, all: state.scripts.length };

    for (const s of state.scripts) {
        if (s.kind === "LocalScript") counts.client++;
        if (s.kind === "ModuleScript") counts.module++;
        if (s.protected) counts.protected++;
    }

    const kinds = [
        ["client", "client"],
        ["module", "modules"],
        ["protected", "protected"],
        ["all", "all"],
    ].filter(([k]) => k !== "protected" || counts.protected);

    if (!kinds.some(([k]) => k === sideKind)) sideKind = "client";

    const seg = segmented(
        "which scripts",
        kinds.map(([k, label]) => [k, label, label + ": " + plural(counts[k], "script")]),
        sideKind,
        (k) => {
            sideKind = k;
            localStorage.setItem("v2-kind", k);
            drawSideList();
            document.querySelector("#side-list .seg button.on")?.focus();
        },
    );

    const scripts = state.scripts.filter(
        (s) =>
            (sideKind === "all" ||
                (sideKind === "client" && s.kind === "LocalScript") ||
                (sideKind === "module" && s.kind === "ModuleScript") ||
                (sideKind === "protected" && s.protected)) &&
            (!lower || s.path.toLowerCase().includes(lower)),
    );

    const groups = new Map();

    for (const s of scripts) {
        const g = s.path.split(".")[0];

        if (!groups.has(g)) groups.set(g, []);

        groups.get(g).push(s);
    }

    const scriptRows = [];

    for (const [g, items] of groups) {
        const explicit = groupState[g];
        const open = lower ? true : explicit !== undefined ? explicit : !!(here && here.path.split(".")[0] === g);

        scriptRows.push(
            el(
                "button.group" + (open ? ".open" : ""),
                {
                    type: "button",
                    "aria-expanded": open ? "true" : "false",
                    onclick: (e) => {
                        if (lower) return;

                        const button = e.currentTarget;
                        const opening = !button.classList.contains("open");

                        groupState[g] = opening;
                        localStorage.setItem("v2-groups", JSON.stringify(groupState));
                        button.classList.toggle("open", opening);
                        button.setAttribute("aria-expanded", opening ? "true" : "false");

                        if (opening) {
                            const box = el(
                                "div.items",
                                {},
                                items.slice(0, 2000).map((s) => scriptItem(s, here)),
                            );

                            button.after(box);
                            unfold(box);
                        } else {
                            fold(button.nextElementSibling);
                        }
                    },
                },
                el("span.caret"),
                el("span.nowrap", {}, g),
                el("span.n", {}, String(items.length)),
            ),
        );

        if (!open) continue;

        scriptRows.push(
            el(
                "div.items",
                {},
                items.slice(0, lower ? 400 : 2000).map((s) => scriptItem(s, here)),
            ),
        );
    }

    const title = (text, n, extra) =>
        el(
            "div.side-title",
            {},
            el("h2", {}, text, n ? el("span.n", {}, String(n)) : null),
            el("span.grow"),
            extra || null,
        );

    patch(
        list,
        title("cases", cases.length),
        caseRows.length ? caseRows : el("div.side-empty", {}, lower ? "no match" : "none yet"),
        title(
            "chains",
            chainRows.length,
            btn(
                [icon("plus"), "new"],
                async () => {
                    try {
                        const name = await newChain(null);

                        if (!name) return;

                        await refreshGame();
                        go(state.game, "script", "chain:" + name);
                    } catch (problem) {
                        toast(problem);
                    }
                },
                "new chain: scripts started in order, with mounted modules and server steps",
                "quiet small side-add",
            ),
        ),
        chainRows.length ? chainRows : el("div.side-empty", {}, lower ? "no match" : "none"),
        title("scripts", scripts.length),
        el("div.side-seg", {}, seg),
        scriptRows.length ? scriptRows : el("div.side-empty", {}, lower ? "no match" : "none yet"),
    );

    list.scrollTop = scroll;
}

function unfold(box) {
    if (calm()) return;

    const full = box.scrollHeight;
    const shown = Math.min(full, document.getElementById("side-list").clientHeight);

    box.style.overflow = "hidden";

    const run = box.animate(
        [
            { height: "0px", opacity: 0 },
            { height: shown + "px", opacity: 1 },
        ],
        { duration: foldTime(shown), easing: easing("--ease") },
    );

    run.onfinish = run.oncancel = () => (box.style.overflow = "");
}

function fold(box) {
    if (!box?.classList.contains("items")) return;

    if (calm()) return box.remove();

    const shown = Math.min(box.offsetHeight, document.getElementById("side-list").clientHeight);

    box.style.overflow = "hidden";
    box.style.pointerEvents = "none";

    const run = box.animate(
        [
            { height: shown + "px", opacity: 1 },
            { height: "0px", opacity: 0 },
        ],
        { duration: foldTime(shown) * 0.8, easing: easing("--ease-in-out"), fill: "forwards" },
    );

    run.onfinish = run.oncancel = () => box.remove();
}

const foldTime = (px) => Math.round(Math.min(520, 260 + px * 0.5));
const easing = (name) => getComputedStyle(document.documentElement).getPropertyValue(name).trim() || "ease";

function scriptItem(s, here) {
    const parts = s.path.split(".");
    const parent = parts.length > 2 ? parts[parts.length - 2] : "";
    const on = here && here.ref === s.ref;

    return el(
        "a.item" + (on ? ".here" : ""),
        { href: href(state.game, "script", s.ref), title: s.path },
        el("span.nowrap", {}, lastPart(s.path), parent ? el("span.sub", {}, "  " + parent) : null),
        el(
            "span.end",
            {},
            mark(s.last?.verdict, running(s)),
            s.protected ? el("span.tag.warn", {}, "protected") : null,
            sideKind === "all" && s.kind !== "LocalScript" ? el("span.tag", {}, KINDS[s.kind] || s.kind) : null,
        ),
    );
}

function running(s) {
    return s?.last && state.running.includes(s.last.id);
}

function scriptPath(ref) {
    return state.scripts.find((s) => s.ref === ref)?.path;
}

function currentScript(r) {
    if (r.screen === "script") return state.scripts.find((s) => s.ref === r.a);

    if (r.screen === "case") {
        const c = state.cases.find((x) => String(x.id) === r.a);
        return c && state.scripts.find((s) => s.ref === c.script);
    }

    if (r.screen === "run" && state.currentRunScript)
        return state.scripts.find((s) => s.ref === state.currentRunScript);

    return null;
}

let crumbParts = [];
let crumbsSet = false;

export function crumbs(...parts) {
    crumbParts = parts;
    crumbsSet = true;
    drawCrumbs();
}

function drawCrumbs() {
    const nav = top.querySelector("nav.crumbs");

    if (!nav) return drawTop();

    const items = [el("a", { href: href(state.game) }, gameLabel(state.game) || "emulator")];

    for (const p of crumbParts.filter(Boolean)) {
        items.push(el("span.sep", { "aria-hidden": "true" }, "/"));
        items.push(Array.isArray(p) ? el("a", { href: p[1] }, p[0]) : el("span", {}, p));
    }

    items[items.length - 1].setAttribute("aria-current", "page");

    const key = items.map((n) => n.outerHTML).join("");

    if (nav.dataset.key !== key) {
        put(nav, items);
        nav.dataset.key = key;
    }
}

function drawTop() {
    put(
        top,
        iconBtn("sidebar", "show or hide the sidebar (ctrl+b)", toggleSide, "side-toggle"),
        el("nav.crumbs", { "aria-label": "where you are" }),
        el(
            "button.search-btn",
            { type: "button", onclick: openPalette, title: "search scripts, cases, runs and commands (ctrl+k)" },
            icon("search"),
            el("span.grow", {}, "search"),
            el("kbd", {}, "ctrl K"),
        ),
        iconBtn("help", "help and keyboard shortcuts (?)", () => openHelp()),
        iconBtn("settings", "settings (ctrl+,)", showSettings),
    );

    drawCrumbs();
}

function showSettings() {
    openSettings({
        onLayout: (what) => {
            if (what === "toggle") toggleSide();

            placeResizers();
        },
    });
}

function closeOverlay() {
    if (!document.body.classList.contains("showside")) return false;

    document.body.classList.remove("showside");
    document.querySelector("#top .side-toggle")?.focus();

    return true;
}

function toggleSide() {
    if (innerWidth <= 1000) {
        if (closeOverlay()) return;

        document.body.classList.add("showside");
        side.querySelector("input, select")?.focus();

        return;
    }

    document.body.classList.toggle("noside");
    localStorage.setItem("v2-side", document.body.classList.contains("noside") ? "off" : "on");
    placeResizers();

    if (side.contains(document.activeElement)) document.querySelector("#top .side-toggle")?.focus();
}

const resizers = {};

function placeResizers() {
    for (const [key, edge] of Object.entries(resizers)) {
        const width = key === "side" ? side.getBoundingClientRect().width : right.getBoundingClientRect().width;
        edge.setAttribute("aria-valuenow", String(Math.round(width)));
    }
}

function makeResizer(key) {
    const limits = key === "side" ? [200, 520] : [300, 820];

    const edge = el("div.resizer." + key, {
        role: "separator",
        tabindex: "0",
        "aria-orientation": "vertical",
        "aria-label": key === "side" ? "sidebar width" : "details panel width",
        "aria-valuemin": String(limits[0]),
        "aria-valuemax": String(limits[1]),
        title: "drag to resize, double-click to reset",
    });

    const width = () => (key === "side" ? side : right).getBoundingClientRect().width;

    const set = (px, save) => {
        const value = Math.round(Math.max(limits[0], Math.min(limits[1], px)));
        document.documentElement.style.setProperty(key === "side" ? "--side-pref" : "--right-pref", value + "px");
        edge.setAttribute("aria-valuenow", String(value));

        if (save) setPref(key, value);
    };

    edge.addEventListener("pointerdown", (e) => {
        if (e.button !== 0) return;

        e.preventDefault();
        edge.setPointerCapture(e.pointerId);
        edge.classList.add("dragging");
        document.body.classList.add("resizing");

        const move = (ev) => set(key === "side" ? ev.clientX : innerWidth - ev.clientX, false);

        const up = (ev) => {
            edge.releasePointerCapture(ev.pointerId);
            edge.classList.remove("dragging");
            document.body.classList.remove("resizing");
            edge.removeEventListener("pointermove", move);
            edge.removeEventListener("pointerup", up);
            set(width(), true);
        };

        edge.addEventListener("pointermove", move);
        edge.addEventListener("pointerup", up);
    });

    edge.addEventListener("dblclick", () => {
        setPref(key, null);
        placeResizers();
    });

    edge.addEventListener("keydown", (e) => {
        const step = e.shiftKey ? 64 : 16;
        const grow = key === "side" ? 1 : -1;

        if (e.key === "ArrowLeft") set(width() - step * grow, true);
        else if (e.key === "ArrowRight") set(width() + step * grow, true);
        else return;

        e.preventDefault();
        e.stopPropagation();
    });

    resizers[key] = edge;
    document.body.append(edge);
}

let recentRuns = [];

function openPalette() {
    if (document.querySelector("#palette:not(.closing)")) return;

    const back = document.activeElement;

    const input = el("input", {
        "aria-label": "search everything",
        placeholder: "search scripts, cases, runs, commands",
        spellcheck: "false",
        autocomplete: "off",
        role: "combobox",
        "aria-expanded": "true",
        "aria-controls": "palette-results",
        "aria-autocomplete": "list",
    });

    const results = el("div.results#palette-results", { role: "listbox", "aria-label": "results" });

    const shade = el(
        "div#palette",
        {
            onmousedown: (e) => {
                if (e.target === shade) close();
            },
        },
        el(
            "div.box",
            { role: "dialog", "aria-modal": "true", "aria-label": "search" },
            input,
            results,
            el(
                "div.palette-foot",
                {},
                el("span", {}, el("kbd", {}, "↑"), " ", el("kbd", {}, "↓"), " move"),
                el("span", {}, el("kbd", {}, "enter"), " open"),
                el("span", {}, el("kbd", {}, "esc"), " close"),
            ),
        ),
    );

    let items = [];
    let at = 0;

    const close = () => {
        if (shade.classList.contains("closing")) return;

        shade.classList.add("closing");
        setTimeout(() => shade.remove(), 240);

        if (back?.isConnected && document.activeElement === input) back.focus({ preventScroll: true });
    };

    const take = (item) => {
        close();
        Promise.resolve(item.run()).catch(toast);
    };

    const fill = () => {
        items = paletteItems(input.value);
        at = Math.min(at, Math.max(0, items.length - 1));

        put(
            results,
            items.length ? null : el("div.palette-empty", {}, "nothing found"),
            items.slice(0, 60).map((item, i) =>
                el(
                    "button.opt" + (i === at ? ".at" : ""),
                    {
                        type: "button",
                        role: "option",
                        id: "palette-" + i,
                        tabindex: "-1",
                        "aria-selected": i === at ? "true" : "false",
                        onmousemove: () => {
                            if (at !== i) {
                                at = i;
                                fill();
                            }
                        },
                        onclick: () => take(item),
                    },
                    el("span.kind", {}, item.kind),
                    el("span.nowrap.grow", {}, item.text),
                    item.hint ? el("span.faint.small.nowrap", {}, item.hint) : null,
                ),
            ),
        );

        results.querySelector(".at")?.scrollIntoView({ block: "nearest" });

        if (items.length) input.setAttribute("aria-activedescendant", "palette-" + at);
        else input.removeAttribute("aria-activedescendant");
    };

    input.addEventListener("input", () => {
        at = 0;
        fill();
    });

    input.addEventListener("keydown", (e) => {
        e.stopPropagation();

        if (e.key === "ArrowDown") {
            at = Math.min(at + 1, items.length - 1);
            fill();
            e.preventDefault();
        } else if (e.key === "ArrowUp") {
            at = Math.max(at - 1, 0);
            fill();
            e.preventDefault();
        } else if (e.key === "Enter" && items[at]) take(items[at]);
        else if (e.key === "Escape") close();
        else if (e.key === "Tab") e.preventDefault();
    });

    document.body.append(shade);
    input.focus();
    fill();

    api.get("runs", { game: state.game, limit: 40 })
        .then(({ runs }) => {
            recentRuns = runs;

            if (shade.isConnected) fill();
        })
        .catch(() => {});
}

function paletteItems(text) {
    const words = text.trim().toLowerCase().split(/\s+/).filter(Boolean);
    const hit = (s) => words.every((w) => s.toLowerCase().includes(w));
    const out = [];

    const commands = [
        { kind: "go", text: "start page", run: () => go(state.game) },
        { kind: "go", text: "run a single script", run: () => go(SCRATCH) },
        { kind: "command", text: "settings", hint: "ctrl ,", run: showSettings },
        { kind: "command", text: "help: getting started", hint: "?", run: () => openHelp("start") },
        { kind: "command", text: "help: words", run: () => openHelp("words") },
        { kind: "command", text: "help: keyboard shortcuts", run: () => openHelp("keys") },
        { kind: "command", text: "help: timeline search", run: () => openHelp("query") },
        { kind: "command", text: "show or hide the sidebar", hint: "ctrl B", run: toggleSide },
        { kind: "command", text: "clean up runs", run: () => openCleanup({ onDone: refreshGame }) },
        { kind: "command", text: "new chain", run: () => side.querySelector(".side-add")?.click() },
        ...SIZES.map(([k, label]) => ({
            kind: "text",
            text: "text size: " + label,
            hint: k === pref("size") ? "now" : "",
            run: () => setPref("size", k),
        })),
        ...THEMES.map(([k, label]) => ({
            kind: "theme",
            text: "theme: " + label,
            hint: k === pref("theme") ? "now" : "",
            run: () => setTheme(k),
        })),
    ];

    for (const c of state.cases)
        if (!words.length || hit(c.title))
            out.push({ kind: "case", text: c.title, hint: c.state, run: () => go(state.game, "case", c.id) });

    if (words.length) {
        for (const s of state.scripts) {
            if (out.length > 120) break;

            if (hit(s.path))
                out.push({
                    kind: KINDS[s.kind] || "script",
                    text: lastPart(s.path),
                    hint: s.path,
                    run: () => go(state.game, "script", s.ref),
                });
        }
    }

    for (const r of recentRuns)
        if (!words.length || hit(r.name + " " + r.id + " " + r.verdict.text))
            out.push({
                kind: "run",
                text: r.name + "  " + runTime(r.id),
                hint: r.verdict.text.replace(/^died: /, ""),
                run: () => go(state.game, "run", r.id),
            });

    for (const c of commands) if (!words.length || hit(c.text)) out.push(c);
    return out;
}

export async function refreshGame() {
    const [{ cases }, list, tree, g] = await Promise.all([
        api.get("cases", { game: state.game }),
        api.get("scripts", { game: state.game }),
        api.get("tree", { game: state.game }),
        api.get("games"),
    ]);

    state.cases = cases;
    state.scripts = list.scripts;
    state.remotes = tree.remotes;
    state.classes = tree.classes;
    state.running = g.running;
    drawSideList();
    drawStatus();
}

export async function openScript(s, settings = { trace: true, checks: true }) {
    if (s.case) return go(state.game, "case", s.case);

    const c = await api.post("cases", { game: state.game, script: s.ref, title: lastPart(s.path), settings });
    state.leaving = true;

    for (let i = 0; i < 20; i++) {
        const fresh = await api.get("cases/" + c.id).catch(() => null);

        if (fresh?.state_line?.latest) break;

        await new Promise((done) => setTimeout(done, 150));
    }

    await refreshGame();
    state.leaving = false;
    go(state.game, "case", c.id);
}

let lastShown = null;

function drawStatus() {
    const last = activity[activity.length - 1];
    const key = last ? (last.id ?? last.text) : null;
    const fresh = lastShown !== null && key !== lastShown;
    lastShown = key;
    const agent = agentState();
    const runningRuns = state.running;

    const drawer = document.getElementById("activity");
    const open = !!drawer && !drawer.classList.contains("closing");

    patch(
        status,
        connected
            ? el("span.pill.ok", { title: "connected to the dashboard server" }, "connected")
            : el(
                  "span.flex",
                  { role: "alert" },
                  el("span.pill.bad", {}, "disconnected"),
                  btn("reload", () => location.reload(), "reload the page", "small"),
              ),
        runningRuns.length
            ? el(
                  "button.pill.run.status-btn",
                  {
                      type: "button",
                      "aria-haspopup": "menu",
                      title: "runs still going, click to open one",
                      onclick: (e) =>
                          menu(e.currentTarget, [
                              { section: "running now" },
                              ...runningRuns.map((id) => ({
                                  label: runTime(id),
                                  hint: id,
                                  run: () => go(state.game, "run", id),
                              })),
                          ]),
                  },
                  plural(runningRuns.length, "run") + " going",
              )
            : null,
        el(
            "button.last.status-btn" + (fresh ? ".arrive" : ""),
            {
                type: "button",
                onclick: toggleActivity,
                title: "everything you and the agent did",
                "aria-expanded": open ? "true" : "false",
                "aria-controls": "activity",
            },
            el("span.status-label", {}, icon("activity"), "activity"),
            last ? activityBits(last) : el("span.faint", {}, "nothing yet"),
        ),
        el("span.pill" + (agent.busy ? ".agent" : ".idle"), { title: agent.title }, "agent " + agent.text),
        el(
            "label.status-btn",
            { title: "when on, the dashboard goes wherever the agent points" },
            el("input", { type: "checkbox", checked: state.follow, onchange: toggleFollow }),
            "follow agent",
        ),
        drawer,
    );

    if (open) fillActivity(drawer);
}

function toggleActivity() {
    const open = document.getElementById("activity");

    if (open && !open.classList.contains("closing")) return closeActivity();

    open?.remove();

    const drawer = el("div#activity", { role: "region", "aria-label": "activity" });
    status.append(drawer);
    fillActivity(drawer);
    status.querySelector(".last")?.setAttribute("aria-expanded", "true");
}

function closeActivity() {
    const drawer = document.getElementById("activity");

    if (!drawer || drawer.classList.contains("closing")) return false;

    drawer.classList.add("closing");
    setTimeout(() => drawer.remove(), 240);
    status.querySelector(".last")?.setAttribute("aria-expanded", "false");

    return true;
}

function fillActivity(drawer) {
    put(
        drawer,
        el(
            "div.drawer-head",
            {},
            el("h2.grow", {}, "activity"),
            el("span.dim.small", {}, "newest first"),
            iconBtn("close", "close (esc)", closeActivity),
        ),
        activity.length
            ? activity
                  .slice(-150)
                  .reverse()
                  .map((a) =>
                      el(
                          "div.a",
                          {},
                          ...activityBits(a),
                          a.ref
                              ? btn(
                                    a.kind === "focus" ? "show" : "open",
                                    (e) => {
                                        e.stopPropagation();
                                        closeActivity();
                                        goTarget(a.ref);
                                    },
                                    a.ref,
                                    "quiet small",
                                )
                              : null,
                      ),
                  )
            : el("div.a.faint", {}, "no activity"),
    );
}

function activityBits(a) {
    return [
        el("span.faint.num", {}, new Date(a.at * 1000).toTimeString().slice(0, 5)),
        el("span.tag" + (a.author === "agent" ? ".agent" : ""), {}, a.author === "agent" ? "agent" : "you"),
        el("span.nowrap.grow", {}, a.text),
    ];
}

function agentState() {
    const last = [...activity].reverse().find((a) => a.author === "agent");

    if (!last || Date.now() / 1000 - last.at > 90)
        return { text: "idle", busy: false, title: last ? "last: " + last.text : "" };

    return { text: clip(last.text, 40), busy: true, title: last.text };
}

async function toggleFollow(e) {
    state.follow = e.target.checked;
    await api.post("ui/follow", { follow: state.follow }).catch(() => {});
}

export function goTarget(target) {
    const [kind, ...rest] = target.split(":");
    const value = rest.join(":");

    if (kind === "event") {
        const at = value.lastIndexOf(":");
        go(state.game, "run", value.slice(0, at), "trace", { seq: value.slice(at + 1) });
        select(target);
    } else if (kind === "run") go(state.game, "run", value);
    else if (kind === "case") go(state.game, "case", value);
    else if (kind === "script") go(state.game, "script", value);
    else if (kind === "experiment")
        api.get("experiments/" + value)
            .then((x) => go(state.game, "case", x.case_id))
            .catch(() => {});
    else select(target);
}

function startActivity() {
    if (activitySource) activitySource.close();

    activity = [];

    activitySource = api.stream("activity/stream", { game: state.game, after: 0 }, (row) => {
        activity.push(row);

        if (activity.length > 500) activity.shift();

        const fresh = row.id > lastActivity;
        lastActivity = Math.max(lastActivity, row.id);

        if (!connected) connected = true;
        if (!booted || !fresh) return drawStatus();

        const after =
            row.kind === "label"
                ? loadLabels()
                : ["case", "run", "result", "finding", "question", "experiment", "unblock"].includes(row.kind)
                  ? refreshGame()
                  : Promise.resolve();

        drawStatus();
        after.then(() => listeners.forEach((fn) => fn(row)));

        if (row.kind === "focus" && row.author === "agent" && state.follow && row.ref) goTarget(row.ref);
    });

    activitySource.onopen = () => {
        if (!connected) {
            connected = true;
            drawStatus();
        }
    };

    activitySource.onerror = () => {
        if (activitySource.readyState !== EventSource.CLOSED) return;

        connected = false;
        drawStatus();
    };
}

let rendering = false;
let renderAgain = false;

async function render() {
    if (rendering) {
        renderAgain = true;
        return;
    }

    rendering = true;

    try {
        await renderNow();
    } finally {
        rendering = false;

        if (renderAgain) {
            renderAgain = false;
            render();
        }
    }
}

const SCREENS = {
    home: homeScreen,
    cases: homeScreen,
    script: scriptScreen,
    case: workScreen,
    run: workScreen,
    compare: compareScreen,
};

async function renderNow() {
    const r = route();
    closeMenu();
    document.querySelector(".toast.bad")?.remove();
    document.body.classList.remove("showside");

    if (!r.game || (r.game !== SCRATCH && !games.includes(r.game))) return go(games[0] || SCRATCH);

    if (r.game !== state.game) {
        state.game = r.game;
        select(null);
        await Promise.all([refreshGame(), loadLabels()]);
        drawSide();
        startActivity();
    }

    if (r.screen === "home" && r.q.script) return go(state.game, "script", r.q.script);
    if (screenCleanup) screenCleanup();

    screenCleanup = null;
    state.currentRunScript = null;
    crumbsSet = false;

    if (!top.firstChild) drawTop();

    drawSideList();
    const screen = SCREENS[r.screen] || homeScreen;
    const key = [r.game, r.screen, r.a].join("/");
    const view = key + "/" + (r.b || "");
    expectScreen(key !== lastScreenKey ? "entering" : view !== lastViewKey ? "switching" : "refining");
    lastScreenKey = key;
    lastViewKey = view;

    try {
        screenCleanup = (await screen(main, r)) || null;

        if (!crumbsSet) crumbs();

        screenReady();
        drawSideList();
        side.querySelector(".item.here")?.scrollIntoView({ block: "nearest" });
    } catch (problem) {
        crumbs();
        screenReady();

        put(
            main,
            el(
                "div.page",
                {},
                el("h1", {}, "could not open this"),
                el("p.error-line", {}, problem.message || String(problem)),
                el("p", {}, el("a", { href: href(state.game) }, "start page")),
            ),
        );
    }
}

let lastScreenKey = null;
let lastViewKey = null;
let pendingMotion = null;
let motionKind = null;
let busyTimer = null;
let motionTimer = null;
let screenDone = false;

function expectScreen(kind) {
    pendingMotion = kind;
    motionKind = kind;
    screenDone = false;
    clearTimeout(busyTimer);
    busyTimer = setTimeout(() => document.body.classList.add("busy"), 150);
}

function screenReady() {
    motionKind = null;
    screenDone = true;
    pendingMotion = null;
    clearTimeout(busyTimer);
    document.body.classList.remove("busy");
    clearTimeout(motionTimer);
    motionTimer = setTimeout(() => main.classList.remove("entering", "switching", "refining"), 1400);
}

new MutationObserver(() => {
    if (!pendingMotion) return;

    main.classList.remove("entering", "switching", "refining");
    main.classList.add(pendingMotion);
    main.scrollTop = 0;
    pendingMotion = null;
    clearTimeout(motionTimer);

    if (screenDone) motionTimer = setTimeout(() => main.classList.remove("entering", "switching", "refining"), 1400);
}).observe(main, { childList: true });

onSelect((selection) => {
    document.body.classList.toggle("has-details", !!selection);
    details(right, selection);
});

document.addEventListener("keydown", (e) => {
    if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === "k") {
        e.preventDefault();
        openPalette();

        return;
    }

    if ((e.ctrlKey || e.metaKey) && e.key === ",") {
        e.preventDefault();
        showSettings();

        return;
    }

    if (e.target.closest?.("input, textarea, select")) return;

    if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === "b") {
        e.preventDefault();
        toggleSide();
    } else if (e.key === "?" && !e.ctrlKey && !e.metaKey && !e.altKey) {
        e.preventDefault();
        openHelp();
    } else if ((e.key === "Enter" || e.key === " ") && e.target.matches?.(".link, tr.link")) {
        e.preventDefault();
        e.target.click();
    } else if (e.key === "Escape") {
        if (closeMenu(true)) return;
        if (closeActivity()) return;
        if (closeOverlay()) return;

        select(null);
    }
});

window.addEventListener("hashchange", render);
document.addEventListener("investigate", (e) => openScript(e.detail).catch(toast));

if (window.pywebview?.api?.drag) windowChrome(window.pywebview.api);
else addEventListener("pywebviewready", () => windowChrome(window.pywebview.api), { once: true });

(async function boot() {
    if (localStorage.getItem("v2-side") === "off") document.body.classList.add("noside");

    requestAnimationFrame(() => requestAnimationFrame(() => document.body.classList.add("ready")));

    main.tabIndex = -1;

    document.body.prepend(el("button.skip", { type: "button", onclick: () => main.focus() }, "skip to content"));

    makeResizer("side");
    makeResizer("right");
    onPrefs(() => placeResizers());

    ({ games } = await api.get("games"));
    const ui = await api.get("ui");
    state.follow = ui.follow;
    await render();
    booted = true;

    setInterval(async () => {
        try {
            const { running } = await api.get("games");

            if (running.join() !== state.running.join()) {
                const ended = state.running.some((id) => !running.includes(id));
                state.running = running;

                if (ended) await refreshGame();
                else {
                    drawSideList();
                    drawStatus();
                }
            }
        } catch {}
    }, 2500);
})();

export { pill };