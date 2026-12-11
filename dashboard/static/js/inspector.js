import {
    api,
    el,
    btn,
    action,
    state,
    href,
    go,
    select,
    show,
    where,
    describe,
    loadLabels,
    runTime,
    kv,
    put,
    clip,
    plural,
    entry,
    toast,
    caret,
    iconBtn,
} from "./core.js";

let drawn = 0;

export async function details(right, selection) {
    const mine = ++drawn;

    if (!selection) {
        setTimeout(() => mine === drawn && put(right), 600);
        return;
    }

    const opening = !right.firstChild;
    const target = selection.target;
    const [kind, ...rest] = target.split(":");
    const value = rest.join(":");
    const close = iconBtn("close", "close details (esc)", () => select(null));
    const sections = [];
    let title = "details";
    let labelTarget = null;

    try {
        if (kind === "event") {
            const at = value.lastIndexOf(":");
            const run = value.slice(0, at);
            const seq = Number(value.slice(at + 1));

            const [{ events }, info] = await Promise.all([
                api.get("runs/" + run + "/events", { q: "seq:" + seq, limit: 1 }),
                api.get("runs/" + run),
            ]);

            if (mine !== drawn) return;

            const e = events[0];
            title = "event " + seq;

            if (!e) {
                sections.push(sec(null, el("div.faint", {}, "not found")));
            } else {
                sections.push(
                    sec(null, el("div.d-lead", {}, describe(e)), el("div", { class: "kvwrap" }, eventFacts(e))),
                );

                const similar = [];

                if (e.site) similar.push(["same place", "site:" + e.site]);
                if (e.api) similar.push(["same function", "api:" + quote(e.api)]);
                if (e.target) similar.push(["same object", "target:" + quote(e.target)]);
                if (e.th) similar.push(["same thread", "th:" + e.th]);

                const box = el("div");

                const actions = el(
                    "div.btns",
                    {},
                    action(
                        "state here",
                        () => inspectAt(box, run, seq),
                        "replay to this event and show the script's registers, upvalues and constants",
                        "primary small",
                    ),
                    e.k === "check" ? action("force true", () => forceFrom(info, e.site, true), "", "small") : null,
                    e.k === "check" ? action("force false", () => forceFrom(info, e.site, false), "", "small") : null,
                    e.k === "check"
                        ? btn(
                              "origin of " + clip(e.a, 14),
                              () => originOf(box, run, e.a),
                              "engine calls that took or gave this exact value",
                              "small",
                          )
                        : null,
                    e.k === "check"
                        ? btn(
                              "origin of " + clip(e.b, 14),
                              () => originOf(box, run, e.b),
                              "engine calls that took or gave this exact value",
                              "small",
                          )
                        : null,
                    btn("bookmark", () => bookmark(actions, run, seq), "", "small"),
                );

                sections.push(sec("actions", actions, box));

                if (similar.length)
                    sections.push(
                        sec(
                            "show in timeline",
                            el(
                                "div.btns",
                                {},
                                similar.map(([label, q]) =>
                                    btn(label, () => go(state.game, "run", run, "trace", { q }), "", "small"),
                                ),
                            ),
                        ),
                    );

                if (info.config.case) {
                    const found = entry(
                        "finding from this event",
                        (text) =>
                            api
                                .post("cases/" + info.config.case + "/findings", { text, evidence: { run, seq } })
                                .then(() => saved(found, "added to findings")),
                        { placeholder: "add finding" },
                    );

                    sections.push(sec("finding", found));
                }

                if (e.site) labelTarget = ["site:" + e.site, "name this place"];
            }
        } else if (kind === "site") {
            title = "place in the script";
            labelTarget = [target, "name"];
            const bits = value.split("|");

            sections.push(
                sec(
                    null,
                    kv(
                        "function",
                        bits[bits.length - 2],
                        "instruction",
                        bits[bits.length - 1],
                        "chunk",
                        el("span.mono.small", {}, bits.slice(0, -2).join("|")),
                    ),
                    selection.text ? el("div.mono.small.wrap", {}, selection.text) : null,
                ),
            );

            const m = location.hash.match(/run\/([^/?]+)/);

            if (m) {
                const run = decodeURIComponent(m[1]);

                sections.push(
                    sec(
                        "actions",
                        el(
                            "div.btns",
                            {},
                            btn(
                                "events from here",
                                () => go(state.game, "run", run, "trace", { q: "site:" + value }),
                                "",
                                "small",
                            ),
                            action(
                                "force true",
                                async () => forceFrom(await api.get("runs/" + run), value, true),
                                "",
                                "small",
                            ),
                            action(
                                "force false",
                                async () => forceFrom(await api.get("runs/" + run), value, false),
                                "",
                                "small",
                            ),
                        ),
                    ),
                );
            }
        } else if (kind === "experiment") {
            const x = await api.get("experiments/" + value);

            if (mine !== drawn) return;

            title = "try " + x.id;

            sections.push(
                sec(
                    null,
                    el("div.d-lead", {}, x.title),
                    kv(
                        "from",
                        x.base_run ? el("a", { href: href(state.game, "run", x.base_run) }, runTime(x.base_run)) : "–",
                        "run",
                        x.run ? el("a", { href: href(state.game, "run", x.run) }, runTime(x.run)) : "–",
                        "result",
                        x.result ? x.result.text : "pending",
                        "by",
                        x.author,
                    ),
                ),
                x.run && x.base_run
                    ? sec(
                          null,
                          btn("diff", () => go(state.game, "compare", x.base_run, x.run), "", "small"),
                      )
                    : null,
            );
        } else {
            const names = {
                run: "run",
                value: "asked of the game",
                string: "text",
                instance: "object",
                remote: "remote",
                check: "check",
                case: "case",
            };

            title = names[kind] || kind;
            sections.push(sec(null, el("div.mono.small.wrap", {}, selection.text || value)));

            if (["value", "string", "instance", "remote"].includes(kind)) labelTarget = [target, "name"];
        }
    } catch (problem) {
        sections.push(sec(null, el("div.error-line", {}, problem.message)));
    }

    if (labelTarget) {
        const [t, label] = labelTarget;

        const input = entry(
            "name for " + t,
            async (text) => {
                await api.post("labels", { game: state.game, target: t, name: text.trim() });
                await loadLabels();
                saved(input, text.trim() ? "saved" : "removed");
            },
            {
                placeholder: "e.g. keyLengthCheck",
                value: state.labels.get(t) || "",
                keep: true,
                submit: "save",
                submitTitle: "save the name, or save it empty to remove it",
            },
        );

        sections.push(sec(label, input));
    }

    let notes = [];
    let messages = [];

    try {
        [{ notes }, { messages }] = await Promise.all([
            api.get("notes", { game: state.game, target }),
            api.get("messages", { game: state.game, all: 1 }),
        ]);
    } catch {}

    if (mine !== drawn) return;

    const note = entry(
        "note",
        (text) => api.post("notes", { game: state.game, target, text }).then(() => details(right, selection)),
        { placeholder: "add note" },
    );

    const ask = entry(
        "ask the agent",
        (text) => api.post("messages", { game: state.game, text, ref: target }).then(() => details(right, selection)),
        { placeholder: "ask the agent about this", submit: "send" },
    );

    const asked = messages.filter((m) => m.ref === target);

    sections.push(
        sec(
            "notes",
            notes.map((n) =>
                el(
                    "div.note",
                    {},
                    el("span.tag" + (n.author === "agent" ? ".agent" : ""), {}, n.author),
                    el("span.wrap.grow", {}, n.text),
                    btn(
                        "remove",
                        () =>
                            api
                                .post("notes/" + n.id + "/remove")
                                .then(() => details(right, selection))
                                .catch(toast),
                        "",
                        "quiet small",
                    ),
                ),
            ),
            note,
        ),
    );

    sections.push(
        sec(
            "agent",
            asked.map((m) =>
                el(
                    "div.note",
                    {},
                    el("span.tag" + (m.done ? ".ok" : ""), {}, m.done ? "answered" : "waiting"),
                    el("span.wrap.grow", {}, m.text),
                ),
            ),
            ask,
        ),
    );

    if (opening) {
        right.classList.add("opening");
        clearTimeout(details.timer);
        details.timer = setTimeout(() => right.classList.remove("opening"), 800);
    }

    put(right, el("div.d-head", {}, el("h2.nowrap", {}, title), close), sections.filter(Boolean));
}

function sec(title, ...body) {
    return el("div.d-sec", {}, title ? el("h3", {}, title) : null, body);
}

function saved(input, text) {
    const old = input.parentElement?.querySelector(".saved");
    old?.remove();
    const mark = el("div.saved", {}, text);
    input.after(mark);
    setTimeout(() => mark.classList.add("closing"), 2300);
    setTimeout(() => mark.remove(), 2540);
}

function bookmark(actions, run, seq) {
    if (actions.parentElement.querySelector("[aria-label='bookmark']")) return;

    const input = entry(
        "bookmark",
        (text) =>
            api.post("pins", { game: state.game, run, seq, text }).then(() => {
                saved(input, "bookmarked");
                input.remove();
            }),
        { placeholder: "why it matters", keep: true },
    );

    input.style.marginTop = "8px";
    actions.after(input);
    input.input.focus();
}

function quote(text) {
    return /\s/.test(text) ? '"' + text.replace(/"/g, '\\"') + '"' : text;
}

function eventFacts(e) {
    const rows = ["time", (e.t ?? 0).toFixed(3) + " s", "thread", e.th ? "#" + e.th : "–"];

    if (e.target)
        rows.push(
            "object",
            el(
                "span.mono.small",
                {},
                e.target + (e.tclass ? "  " : ""),
                e.tclass ? el("span.faint", {}, e.tclass) : null,
            ),
        );

    (e.args || []).forEach((a, i) =>
        rows.push(i === 0 && e.target && a?.type === "Instance" ? "self" : "arg " + (i + 1), typed(a)),
    );

    (e.ret || []).forEach((a, i) =>
        rows.push(e.ok === 0 ? "error" : "returned" + (e.ret.length > 1 ? " " + (i + 1) : ""), typed(a)),
    );

    if (e.rep > 1) rows.push("seen", plural(e.rep, "time"));
    if (e.site) rows.push("where", el("span", { title: e.site }, where(e.site, e.ln)));

    const node = kv(...rows);
    node.style.marginTop = "12px";

    return node;
}

function typed(value) {
    return el("span.typed.wrap", {}, show(value), el("span.t", {}, value?.type || ""));
}

async function forceFrom(info, site, value) {
    const { tryChange } = await import("./try.js");
    const id = await tryChange(info, { force: { [site]: value } }, "force " + where(site) + " " + value);

    if (info.config.case) go(state.game, "case", info.config.case);
    else go(state.game, "run", id);
}

async function inspectAt(box, run, seq) {
    put(box, el("div.dim.small.working", {}, "replaying to " + seq));
    box.style.marginTop = "12px";
    let data;

    try {
        data = await api.post("runs/" + run + "/inspect", { seq });
    } catch (problem) {
        put(box, el("div.error-line", {}, problem.message));
        return;
    }

    const slot = (prefix, values, params = 0) =>
        el(
            "div.slots",
            {},
            values.length
                ? values.map((v, n) =>
                      el(
                          "div",
                          {},
                          el("span.k", {}, prefix + n),
                          el("span.wrap.grow", {}, v),
                          n < params ? el("span.faint", {}, "arg") : null,
                      ),
                  )
                : el("div.faint", {}, "none"),
        );

    put(
        box,
        data.note ? el("div.warn.small", {}, data.note) : null,
        data.same ? null : el("div.warn.small", {}, "replay reached a different event; state may differ"),
        data.frames.map((f, i) =>
            el(
                "details.frame",
                { open: i === 0 ? true : undefined },
                el(
                    "summary",
                    {},
                    caret(),
                    el("strong", {}, i === 0 ? "here" : "caller " + i),
                    "  ",
                    el("span.dim.small", { title: f.site }, where(f.site, f.line)),
                ),
                el("div.slots", {}, el("h3", {}, "registers " + f.registers.length)),
                slot("r", f.registers, f.params),
                f.upvalues.length
                    ? [el("div.slots", {}, el("h3", {}, "upvalues " + f.upvalues.length)), slot("u", f.upvalues)]
                    : null,
                el(
                    "details",
                    {},
                    el("summary.slots", {}, caret(), el("span.dim", {}, "constants " + f.constant_count)),
                    slot("k", f.constants),
                ),
            ),
        ),
    );
}

async function originOf(box, run, value) {
    put(box, el("div.dim.small.working", {}, "searching"));
    box.style.marginTop = "12px";

    try {
        const data = await api.get("runs/" + run + "/origin", { value: String(value) });

        put(
            box,
            el("h3", {}, "origin of " + clip(String(value), 30)),
            data.matches.length
                ? el(
                      "div",
                      {},
                      data.matches.map((m) =>
                          el(
                              "div.note",
                              {},
                              el(
                                  "a.mono.small",
                                  { href: href(state.game, "run", run, "trace", { seq: m.seq }) },
                                  "#" + m.seq,
                              ),
                              el(
                                  "span.small",
                                  {},
                                  (m.side === "gave" ? "returned by " : "passed to ") + (m.api || m.k),
                              ),
                              el("span.nowrap.dim.small.grow", {}, m.target || ""),
                          ),
                      ),
                  )
                : el("div.faint.small", {}, "no engine call took or gave exactly this value"),
        );
    } catch (problem) {
        put(box, el("div.error-line", {}, problem.message));
    }
}