import {
    api,
    el,
    btn,
    state,
    href,
    go,
    pill,
    runTime,
    runDay,
    select,
    clip,
    put,
    plural,
    panel,
    lastPart,
} from "./core.js";

import { crumbs } from "./app.js";

const SETTING_NAMES = {
    force: "forced checks",
    add: "added objects",
    scenario: "server steps",
    watch: "watched values",
    trace: "engine calls",
    checks: "comparisons",
    invent: "made-up objects",
    seconds: "game time",
    gameid: "game id",
    place: "place id",
    player: "player",
    rig: "character",
    profile: "profile",
    deferred: "deferred signals",
};

export async function compareScreen(main, r) {
    const [a, b] = [r.a, r.b];

    const [runA, runB, data] = await Promise.all([
        api.get("runs/" + a),
        api.get("runs/" + b),
        api.get("compare", { a, b, window: 400 }),
    ]);

    const theCase = runB.config.case && state.cases.find((c) => c.id === runB.config.case);

    crumbs(
        theCase ? ["cases", href(state.game)] : null,
        theCase ? [theCase.title, href(state.game, "case", theCase.id)] : runB.config.name,
        "compare",
    );

    const side = (run, label, cls) =>
        el(
            "div.panel",
            {},
            el(
                "div.ph2",
                {},
                el("strong", { class: cls }, label),
                el("a", { href: href(state.game, "run", run.id) }, runTime(run.id)),
                el("span.faint.small", {}, runDay(run.id)),
                el("span.grow"),
                pill(run.result.verdict, run.running),
            ),
            el(
                "div.pb",
                {},
                el("div.mono.small.wrap", {}, run.result.verdict.text),
                el("div.faint.small", {}, plural(run.events, "event")),
            ),
        );

    const fmt = (v) =>
        v === undefined || v === null
            ? "–"
            : typeof v === "object"
              ? Array.isArray(v)
                  ? v
                        .map((x) =>
                            x.path ? lastPart(x.path) + " " + (x.class || "") : x.fire || x.reply || JSON.stringify(x),
                        )
                        .join(", ") || "none"
                  : Object.entries(v)
                        .map(([k, x]) => k.split("|").slice(-2).join("|") + "=" + x)
                        .join(", ") || "none"
              : String(v);

    const head = el(
        "div.ph",
        {},
        el(
            "div.title-row",
            {},
            el("h1", {}, "compare"),
            el("span.grow"),
            btn("swap", () => go(state.game, "compare", b, a), "", "small"),
        ),
        el("div.meta", {}, el("span", {}, runA.config.name), el("span.faint", {}, runTime(a) + "  vs  " + runTime(b))),
        el("div.tabs"),
    );

    const parts = [
        el("div.sides", {}, side(runA, "before", "cmp-a"), side(runB, "after", "cmp-b")),
        el(
            "div.section",
            {},
            panel(
                "set up differently",
                data.setup.length || null,
                null,
                data.setup.length
                    ? el(
                          "table.t",
                          {},
                          el(
                              "tr",
                              {},
                              ["setting", "before", "after"].map((h) => el("th", {}, h)),
                          ),
                          data.setup.map((s) =>
                              el(
                                  "tr",
                                  {},
                                  el("td.tight.dim", {}, SETTING_NAMES[s.setting] || s.setting),
                                  el("td.mono.small.text.cmp-a", {}, fmt(s.a)),
                                  el("td.mono.small.text.cmp-b", {}, fmt(s.b)),
                              ),
                          ),
                      )
                    : el("div.pb.empty", {}, "same settings"),
            ),
        ),
    ];

    if (data.identical) {
        parts.push(
            el(
                "div.section",
                {},
                el(
                    "div.panel",
                    {},
                    el(
                        "div.outcome.tone-ok",
                        {},
                        el(
                            "div.grow",
                            {},
                            el("div.headline", {}, "identical"),
                            el("div.detail", {}, "same " + plural(data.events[0], "event") + " in the same order"),
                        ),
                    ),
                ),
            ),
        );
    } else {
        parts.push(
            el(
                "div.section",
                {},
                el(
                    "div.panel",
                    {},
                    el(
                        "div.outcome.tone-warn",
                        {},
                        el(
                            "div.grow",
                            {},
                            el("div.headline", {}, "first difference after " + plural(data.same_start, "event")),
                            el(
                                "div.detail",
                                {},
                                plural(data.only_a, "event") +
                                    " only before, " +
                                    plural(data.only_b, "event") +
                                    " only after",
                            ),
                        ),
                    ),
                    el(
                        "div.rows",
                        {},
                        el(
                            "div.r.link",
                            { onclick: () => data.first.a && select("event:" + a + ":" + data.first.a) },
                            el("span.lbl.cmp-a", {}, "before"),
                            el("span.wrap.mono.small.grow", {}, data.first.a_text.trim()),
                        ),
                        el(
                            "div.r.link",
                            { onclick: () => data.first.b && select("event:" + b + ":" + data.first.b) },
                            el("span.lbl.cmp-b", {}, "after"),
                            el("span.wrap.mono.small.grow", {}, data.first.b_text.trim()),
                        ),
                    ),
                ),
            ),
        );

        const rows = data.aligned.map((row) => {
            if (row.op === "same")
                return el(
                    "div.r",
                    {},
                    el("span.lbl"),
                    el("span.faint.small", {}, plural(row.n, "event") + " the same"),
                );

            const run = row.op === "a" ? a : b;
            const seq = row.op === "a" ? row.a : row.b;

            return el(
                "div.r.link",
                { onclick: () => select("event:" + run + ":" + seq, { run, seq }) },
                el(
                    "span.lbl",
                    { class: row.op === "a" ? "cmp-a" : "cmp-b" },
                    row.op === "a" ? "before only" : "after only",
                ),
                el("span.nowrap.mono.small.grow", { title: row.text }, clip(row.text.trim(), 260)),
            );
        });

        parts.push(
            el(
                "div.section",
                {},
                panel(
                    "from there on",
                    data.aligned.length >= data.aligned_window ? "first " + data.aligned_window : null,
                    null,
                    el("div.rows.compact", {}, rows),
                ),
            ),
        );
    }

    put(main, head, el("div.body", {}, parts));
}