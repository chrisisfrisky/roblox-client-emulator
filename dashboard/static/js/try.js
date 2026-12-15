import { api, el, btn, action, state, go, outcome, plural, lastPart, clip, put, toast, segmented } from "./core.js";
import { pulse } from "./pulse.js";
import { envFields } from "./env.js";

const SETTINGS = [
    "seconds",
    "rig",
    "invent",
    "deferred",
    "trace",
    "checks",
    "profile",
    "input",
    "player",
    "place",
    "gameid",
    "executor",
    "network",
    "persist_files",
    "executor_name",
    "hwid",
    "files",
    "mock_network",
];

export function scriptOf(config) {
    if (config.chain) return "chain:" + config.chain;

    return config.mine ? "mine:" + config.mine : "dump:" + config.number;
}

export async function tryChange(run, change, title) {
    const config = run.config;

    if (config.case) {
        const x = await api.post("cases/" + config.case + "/experiments", { change, title, base_run: run.id });
        return x.run;
    }

    const body = { game: config.game, script: scriptOf(config) };
    for (const key of SETTINGS) body[key] = key in (config.env || {}) ? config.env[key] : config[key];
    Object.assign(body, change.settings || {});
    body.force = { ...(config.force || {}), ...(change.force || {}) };
    body.watch = [...(config.watch || []), ...(change.watch || [])];
    const added = new Map((config.add || []).map((a) => [a.path, a]));
    for (const a of change.add || []) added.set(a.path, a);
    body.add = [...added.values()];
    body.scenario = [...(config.scenario || []), ...(change.scenario || [])];

    if (change.force) body.checks = true;

    const { id } = await api.post("runs", body);
    return id;
}

export function moduleFailure(result) {
    if (!/Requested module experienced an error while loading/.test(result.verdict.text)) return null;

    const errors = result.errors.map((e) => e.text).filter((t) => !/Requested module experienced/.test(t));
    const last = errors[errors.length - 1];

    if (!last) return null;

    const m = /^(\S+?)(?: did not compile)?: ([\s\S]*)$/.exec(last);
    const firstLine = (text) => text.split("\n")[0];

    return m ? { path: m[1], reason: firstLine(m[2]) } : { path: "a module", reason: firstLine(last) };
}

export function headline(run) {
    const result = run.result;
    const o = outcome(result.verdict, run.running);
    const text = result.verdict.text.replace(/^died: /, "");

    if (o.word === "running") return ["running", ""];
    if (o.word === "did not load") return ["did not load", text];
    if (o.word === "never stopped") return ["used up its step budget", text];

    if (o.word === "failed") {
        const module = moduleFailure(result);

        if (module) return ["a required module failed", module.path + ": " + module.reason];

        return ["stopped with an error", text];
    }

    if (o.word === "waiting") {
        const on = result.trust.find((t) => /^waiting on/.test(t));
        return ["waiting", on ? on.replace(/^waiting on:?\s*/, "on ") : text];
    }

    if (o.word === "stopped") return ["stopped", text];

    return ["finished", run.config.seconds + " s of game time, no errors"];
}

export function outcomePanel(run, { onRun, onTab, unblock, unblocking, arrive } = {}) {
    const result = run.result;
    const o = outcome(result.verdict, run.running);
    const [title, text] = headline(run);
    const rows = [];

    const row = (what, sub, buttons, tone) =>
        el(
            "div.r",
            {},
            el("div.what", {}, el("div", { class: tone || "" }, what), sub ? el("div.sub.wrap", {}, sub) : null),
            el("div.btns", {}, buttons),
        );

    const config = run.config;
    const redo = (change, label) => async () => onRun?.(await tryChange(run, change, label));

    const module = moduleFailure(result);

    if (module) {
        const script = state.scripts.find((x) => x.path === module.path);

        rows.push(
            row(el("span", {}, "failing module ", el("span.mono", {}, module.path)), module.reason, [
                script
                    ? btn(script.case ? "open its case" : "open module", () =>
                          go(state.game, script.case ? "case" : "script", script.case || script.ref),
                      )
                    : null,
            ]),
        );
    }

    for (const b of result.blockers.filter((x) => x.kind === "retype")) {
        rows.push(
            row(
                el("span", {}, el("span.mono", {}, lastPart(b.what)), " should be a ", el("strong", {}, b.guess)),
                "uses ." + b.member,
                [
                    action(
                        "make it a " + b.guess,
                        redo({ add: [{ class: b.guess, path: b.what }] }, lastPart(b.what) + " as " + b.guess),
                        "",
                        "primary small",
                    ),
                ],
            ),
        );
    }

    for (const b of result.blockers.filter((x) => x.kind === "standin")) {
        rows.push(
            row(
                el(
                    "span",
                    {},
                    el("span.mono", {}, lastPart(b.what)),
                    " is a stand-in folder, expected ",
                    el("strong", {}, b.guess),
                ),
                "uses ." + b.member + (b.full ? "" : " on a copy of " + b.what),
                b.full
                    ? [
                          action(
                              "make it a " + b.guess,
                              redo({ add: [{ class: b.guess, path: b.what }] }, lastPart(b.what) + " as " + b.guess),
                              "",
                              "primary small",
                          ),
                      ]
                    : [btn("add object", () => requestTry({ form: "add" }), "", "small")],
            ),
        );
    }

    for (const b of result.blockers.filter((x) => x.kind === "nomember")) {
        rows.push(
            row(
                el(
                    "span",
                    {},
                    "emulator gap: ",
                    el("span.mono", {}, lastPart(b.what.replace(/\.[^.]+$/, "")) + "." + b.member),
                ),
                "",
                [],
            ),
        );
    }

    const missing = result.blockers.filter((b) => b.kind === "missing" || b.kind === "waiting");

    if (missing.length) {
        rows.push(
            row(
                el(
                    "span",
                    {},
                    "missing ",
                    missing.map((b, i) => [
                        i ? ", " : "",
                        el("span.mono", { title: b.what }, lastPart(b.what)),
                        el("span.faint", {}, " " + (b.guess || "Folder")),
                    ]),
                ),
                "",
                [
                    action(
                        missing.length > 1 ? "add all and run" : "add and run",
                        redo(
                            { add: missing.map((b) => ({ class: b.guess || "Folder", path: b.what })) },
                            "add " + missing.map((b) => lastPart(b.what)).join(", "),
                        ),
                        "",
                        "primary small",
                    ),
                    unblock && !unblocking
                        ? action(
                              "add until it runs",
                              unblock,
                              "add what is missing, run, repeat (up to 8 rounds)",
                              "small",
                          )
                        : null,
                ],
            ),
        );
    }

    if (unblocking) rows.push(row(el("span.working", {}, "adding missing objects round by round"), "", []));

    const sent = result.network.remotes;

    if (sent.length) {
        const total = sent.reduce((n, r) => n + r.count, 0);

        rows.push(
            row(
                el(
                    "span",
                    {},
                    "sent ",
                    plural(total, "message"),
                    el(
                        "span.dim",
                        {},
                        "  " +
                            sent
                                .slice(0, 3)
                                .map((r) => lastPart(r.target) + (r.count > 1 ? " ×" + r.count : ""))
                                .join(", ") +
                            (sent.length > 3 ? ", …" : ""),
                    ),
                ),
                sent.some((r) => r.encrypted) ? "some look packed or encrypted" : "",
                [onTab ? btn("network", () => onTab("network"), "", "small") : null],
                "send",
            ),
        );
    }

    const listens = result.network.listens.filter((l) => /OnClientEvent|OnClientInvoke/.test(l.what));

    if (listens.length) {
        rows.push(
            row(
                el(
                    "span",
                    {},
                    "listens to the server  ",
                    el(
                        "span.dim",
                        {},
                        listens
                            .slice(0, 3)
                            .map((l) => lastPart(l.what.replace(/\.OnClient(Event|Invoke)$/, "")))
                            .join(", ") + (listens.length > 3 ? ", …" : ""),
                    ),
                ),
                "",
                [
                    btn(
                        "fire one",
                        () => requestTry({ form: "fire", remote: listens[0].what.replace(/\.OnClientEvent$/, "") }),
                        "",
                        "small",
                    ),
                ],
            ),
        );
    }

    if (config.checks && result.stats.watched) {
        rows.push(
            row(
                plural(result.stats.watched, "check") + " against your game, place or player",
                "",
                [onTab ? btn("checks", () => onTab("checks"), "", "small") : null],
                "check",
            ),
        );
    } else if (config.checks && result.stats.checks) {
        rows.push(
            row(plural(result.stats.checks, "comparison"), "", [
                onTab ? btn("checks", () => onTab("checks"), "", "small") : null,
            ]),
        );
    }

    const notRecorded = [];

    if (!config.trace) notRecorded.push("engine calls");
    if (!config.checks) notRecorded.push("comparisons");

    if (notRecorded.length && !run.running) {
        rows.push(
            row("not recorded: " + notRecorded.join(", "), "", [
                action(
                    "record and run",
                    redo({ settings: { trace: true, checks: true } }, "record everything"),
                    "",
                    "small",
                ),
            ]),
        );
    }

    if (result.errors.length > (o.word === "failed" ? 1 : 0)) {
        rows.push(
            row(
                plural(result.errors.length, "error"),
                clip(result.errors.map((e) => e.text.split("\n")[0]).join("  /  "), 300),
                [onTab ? btn("output", () => onTab("output"), "", "small") : null],
                "bad",
            ),
        );
    }

    const doubts = result.trust.filter((t) => !/^(did not finish|stopped early|waiting on)/.test(t));

    if (doubts.length) rows.push(row(el("span.dim", {}, "trust"), doubts.join("; "), []));

    return el(
        "div.panel",
        {},
        el(
            "div.outcome.tone-" + o.tone + (arrive ? ".arrive" : ""),
            {},
            el(
                "div.grow",
                {},
                el("div.headline" + (run.running ? ".working" : ""), {}, title),
                text ? el("div.detail", {}, text) : null,
                run.running ? pulse(run) : null,
            ),
        ),
        rows.length ? el("div.rows", { class: "issues" }, rows) : null,
    );
}

let openForm = null;
let pending = null;

export function requestTry(detail) {
    pending = detail;
    document.dispatchEvent(new CustomEvent("try", { detail }));
}

const CHOICES = [
    ["add", "add object", "put an object the script looks for into the game"],
    ["check", "force a check", "make one comparison come out true or false"],
    ["fire", "server fires", "the server fires a remote event at the script"],
    ["reply", "server answers", "set what the server returns when the script invokes a remote function"],
    ["settings", "settings", "game time, what is recorded, character, ids and player name"],
];

export function tryPanel(run, submit) {
    const box = el("div");
    const buttons = el("div.btns");

    const mark = () =>
        buttons.querySelectorAll("button").forEach((b) => {
            b.classList.toggle("on", openForm?.name === b.dataset.form);
            b.setAttribute("aria-pressed", openForm?.name === b.dataset.form ? "true" : "false");
        });

    const close = () => {
        openForm = null;
        put(box);
        mark();
    };

    const open = (name, preset = {}, focus = true) => {
        if (openForm && openForm.name === name && focus && !preset.form) return close();

        openForm = { name, preset, run: run.id };
        mark();

        put(
            box,
            el(
                "div.try-forms",
                {},
                FORMS[name](
                    run,
                    async (change, title) => {
                        await submit(change, title);
                        close();
                    },
                    preset,
                    close,
                ),
            ),
        );

        if (focus) box.querySelector("input:not([type=checkbox]), select")?.focus();
    };

    for (const [name, label, title] of CHOICES) {
        const b = btn(label, () => open(name), title, "small");
        b.dataset.form = name;
        buttons.append(b);
    }

    const panelNode = el("div.panel.try", {}, buttons, box);

    const listen = (e) => {
        if (!panelNode.isConnected) return document.removeEventListener("try", listen);

        pending = null;
        open(e.detail.form, e.detail);
        panelNode.scrollIntoView({ block: "nearest", behavior: "smooth" });
    };

    document.addEventListener("try", listen);

    if (pending) {
        const p = pending;
        pending = null;
        open(p.form, p, true);
    } else if (openForm && openForm.run === run.id) open(openForm.name, openForm.preset, false);
    else openForm = null;

    return panelNode;
}

function form(rows, submitLabel, onSubmit, close) {
    const go = action(submitLabel, onSubmit, "", "primary");
    return el("div.form", {}, rows, el("div.submit", {}, go, btn("cancel", close, "", "quiet")));
}

function jsonList(text, what) {
    text = (text || "").trim();

    if (!text) return [];

    let value;

    try {
        value = JSON.parse(text);
    } catch {
        throw new Error(what + ': expected a JSON list, e.g. ["hello", 42, true]');
    }

    if (!Array.isArray(value)) throw new Error(what + ': expected a JSON list, e.g. ["hello", 42, true]');

    return value;
}

function remotesOf(kind) {
    return (state.remotes || []).filter((r) => !kind || r.kind === kind).map((r) => r.path);
}

function stop(input) {
    input.addEventListener("keydown", (e) => e.stopPropagation());
    return input;
}

const FORMS = {
    add(run, done, _preset, close) {
        const suggestions = run.result.blockers.map((b) => b.what);

        const path = stop(
            el("input", {
                "aria-label": "object path",
                list: "add-suggestions",
                placeholder: "ReplicatedStorage.Remotes.Ping",
                value: suggestions[0] || "",
                spellcheck: "false",
            }),
        );

        const kind = el(
            "select",
            { "aria-label": "object class" },
            (state.classes || ["Folder"]).map((c) => el("option", { value: c }, c)),
        );

        const sync = () => {
            const g = run.result.blockers.find((b) => b.what === path.value)?.guess;

            if (g) kind.value = g;
        };

        sync();
        path.addEventListener("input", sync);

        return form(
            [
                el("label", {}, "path"),
                el(
                    "div",
                    {},
                    path,
                    el(
                        "datalist#add-suggestions",
                        {},
                        suggestions.map((s) => el("option", { value: s })),
                    ),
                ),
                el("label", {}, "class"),
                kind,
            ],
            "add and run",
            () => {
                if (!/^[A-Za-z]+(\.[^.]+)+$/.test(path.value.trim()))
                    throw new Error("needs a full path, e.g. ReplicatedStorage.Remotes.Ping");

                return done(
                    { add: [{ class: kind.value, path: path.value.trim() }] },
                    "add " + lastPart(path.value) + " (" + kind.value + ")",
                );
            },
            close,
        );
    },
    check(run, done, _preset, close) {
        const checks = run.result.checks;

        if (!run.config.checks || !checks.length) {
            return el(
                "div.flex",
                {},
                el(
                    "span.dim",
                    {},
                    run.config.checks ? "no comparisons in this run." : "comparisons were not recorded.",
                ),
                run.config.checks
                    ? null
                    : action(
                          "record and run",
                          () => done({ settings: { checks: true } }, "record comparisons"),
                          "",
                          "primary small",
                      ),
            );
        }

        const pick = el(
            "select",
            { "aria-label": "which check" },
            checks
                .slice(0, 300)
                .map((c, i) =>
                    el(
                        "option",
                        { value: String(i) },
                        (c.level === 2 ? "[game] " : "") +
                            "line " +
                            (c.line ?? "?") +
                            ":  " +
                            clip(c.a, 40) +
                            " " +
                            c.op +
                            " " +
                            clip(c.b, 40) +
                            "  → " +
                            c.r +
                            (c.n > 1 ? "  ×" + c.n : ""),
                    ),
                ),
        );

        let wanted = "true";
        const wantBox = el("div");

        const setWant = (v) => {
            wanted = v;

            put(
                wantBox,
                segmented(
                    "comes out",
                    [
                        ["true", "true"],
                        ["false", "false"],
                    ],
                    v,
                    (x) => (wanted = x),
                ),
            );
        };

        const sync = () => setWant(String(!checks[Number(pick.value)].r));
        pick.addEventListener("change", sync);
        sync();

        return form(
            [el("label", {}, "check"), pick, el("label", {}, "comes out"), wantBox],
            "force and run",
            () => {
                const c = checks[Number(pick.value)];
                return done({ force: { [c.site]: wanted === "true" } }, "force line " + c.line + " " + wanted);
            },
            close,
        );
    },
    fire(run, done, preset = {}, close) {
        const listened = run.result.network.listens
            .filter((l) => /\.OnClientEvent$/.test(l.what))
            .map((l) => l.what.replace(/\.OnClientEvent$/, ""));

        const events = [...new Set([...listened, ...remotesOf("RemoteEvent")])];

        const remote = stop(
            el("input", {
                "aria-label": "remote event",
                list: "fire-remotes",
                value: preset.remote || listened[0] || "",
                spellcheck: "false",
            }),
        );

        const at = stop(
            el("input", { "aria-label": "fire after seconds", type: "number", min: "0", step: "0.1", value: "1" }),
        );

        const values = stop(
            el("input", { "aria-label": "fire values", placeholder: '["hello", 42]', spellcheck: "false" }),
        );

        at.style.width = "100px";

        return form(
            [
                el("label", {}, "remote event"),
                el(
                    "div",
                    {},
                    remote,
                    el(
                        "datalist#fire-remotes",
                        {},
                        events.map((p) => el("option", { value: p })),
                    ),
                ),
                el("label", {}, "at"),
                el("div.flex", {}, at, el("span.dim", {}, "s")),
                el("label", {}, "arguments"),
                values,
            ],
            "fire and run",
            () => {
                if (!remote.value.trim()) throw new Error("pick a remote event");

                return done(
                    {
                        scenario: [
                            {
                                fire: remote.value.trim(),
                                at: Number(at.value || 0),
                                args: jsonList(values.value, "arguments"),
                            },
                        ],
                    },
                    "server fires " + lastPart(remote.value),
                );
            },
            close,
        );
    },
    reply(run, done, _preset, close) {
        const functions = remotesOf("RemoteFunction");
        const asked = run.result.network.remotes.filter((r) => r.method === "InvokeServer").map((r) => r.target);

        const remote = stop(
            el("input", {
                "aria-label": "remote function",
                list: "reply-remotes",
                value: asked[0] || functions[0] || "",
                spellcheck: "false",
            }),
        );

        const values = stop(
            el("input", { "aria-label": "answer values", placeholder: '["ok", 1]', spellcheck: "false" }),
        );

        return form(
            [
                el("label", {}, "remote function"),
                el(
                    "div",
                    {},
                    remote,
                    el(
                        "datalist#reply-remotes",
                        {},
                        [...new Set([...asked, ...functions])].map((p) => el("option", { value: p })),
                    ),
                ),
                el("label", {}, "returns"),
                values,
            ],
            "answer and run",
            () =>
                done(
                    { scenario: [{ reply: remote.value.trim(), values: jsonList(values.value, "returns") }] },
                    "server answers " + lastPart(remote.value),
                ),
            close,
        );
    },
    settings(run, done, _preset, close) {
        const c = run.config;
        const f = settingsFields(c);

        return form(
            f.rows,
            "run with these",
            () => {
                const settings = f.read({ ...c, ...(c.env || {}) });

                if (!Object.keys(settings).length) throw new Error("nothing changed");

                return done(
                    { settings },
                    Object.entries(settings)
                        .map(([k, v]) => (typeof v === "object" ? k : k + "=" + v))
                        .join(", "),
                );
            },
            close,
        );
    },
};

export function settingsFields(c = {}, defaults = {}) {
    const number = (name, value, step = "1") => {
        const input = stop(
            el("input", {
                "aria-label": name,
                type: "number",
                step,
                value: value === undefined || value === null ? "" : String(value),
            }),
        );

        input.style.width = "140px";
        return input;
    };

    const check = (name, value) => el("input", { "aria-label": name, type: "checkbox", checked: value });
    const fresh = !Object.keys(c).length;

    let rig = c.rig || "R15";

    const f = {
        seconds: number("seconds", c.seconds ?? 60),
        rig: segmented(
            "character",
            [
                ["R15", "R15"],
                ["R6", "R6"],
            ],
            rig,
            (v) => (rig = v),
        ),
        trace: check("record engine calls", fresh || !!c.trace),
        checks: check("record comparisons", fresh || !!c.checks),
        profile: check("profile", c.profile),
        invent: check("make up missing objects", c.invent),
        deferred: check("deferred signals", c.deferred),
        gameid: number("game id", c.gameid ?? defaults.gameid ?? 0),
        place: number("place id", c.place ?? defaults.place ?? 0),
        player: stop(
            el("input", {
                "aria-label": "player name",
                value: c.player || "",
                placeholder: "default",
                spellcheck: "false",
            }),
        ),
    };

    f.player.style.width = "220px";
    const box = (input, text, title) => el("label", { title }, input, text);
    const executor = envFields(c.env || {});

    const rows = [
        el("label", {}, "game time"),
        el("div.flex", {}, f.seconds, el("span.dim", {}, "seconds of in-game time")),
        el("label", {}, "record"),
        el(
            "div.checks",
            {},
            box(f.trace, "engine calls", "calls into the fake roblox api, needed for the environment tab"),
            box(f.checks, "comparisons", "comparisons the script makes, needed for the checks tab and forcing"),
            box(f.profile, "profile", "where the script spends its time; slower"),
        ),
        el("label", {}, "behaviour"),
        el(
            "div.checks",
            {},
            box(f.invent, "make up missing objects", "create objects the script waits for that are not in the dump"),
            box(f.deferred, "deferred signals", "fire events the way roblox's deferred signal mode does"),
        ),
        el("label", {}, "character"),
        el("div", {}, f.rig),
        el("label", {}, "game id"),
        f.gameid,
        el("label", {}, "place id"),
        f.place,
        el("label", {}, "player"),
        f.player,
        executor.rows,
    ];

    const read = (base) => {
        const out = {};
        const nums = { seconds: Number(f.seconds.value), gameid: Number(f.gameid.value), place: Number(f.place.value) };

        for (const [k, v] of Object.entries(nums))
            if (f[k].value !== "" && Number.isFinite(v) && v !== base[k]) out[k] = k === "seconds" ? v : Math.trunc(v);

        for (const k of ["trace", "checks", "profile", "invent", "deferred"])
            if (f[k].checked !== !!base[k]) out[k] = f[k].checked;

        if (rig !== (base.rig || (Object.keys(base).length ? "R15" : undefined))) out.rig = rig;
        if (f.player.value.trim() && f.player.value.trim() !== base.player) out.player = f.player.value.trim();

        return Object.assign(out, executor.read(base.env || {}));
    };

    return { rows, read };
}

export { toast };