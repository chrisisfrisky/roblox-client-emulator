import {
    api,
    el,
    btn,
    action,
    state,
    href,
    go,
    pill,
    runTime,
    runDay,
    select,
    clip,
    put,
    patch,
    redraw,
    keepState,
    plural,
    lastPart,
    kv,
    menu,
    toast,
    entry,
    panel,
    CASE_STATES,
    scriptByRef,
    KINDS,
    HIDE,
    iconBtn,
    segmented,
    tell,
} from "./core.js";

import { onActivity, refreshGame, crumbs } from "./app.js";
import { pref } from "./prefs.js";
import { confirmBox } from "./dialog.js";
import { outcomePanel, tryPanel, tryChange, scriptOf } from "./try.js";
import { settle } from "./pulse.js";
import { VIEWS, eventTable } from "./views.js";

const MAIN = [
    ["summary", "summary"],
    ["trace", "timeline"],
    ["surface", "environment"],
    ["network", "network"],
    ["executor", "executor"],
    ["checks", "checks"],
    ["output", "output"],
];

const MORE = [
    ["story", "phases"],
    ["strings", "strings"],
    ["objects", "objects"],
    ["threads", "threads"],
    ["profile", "profile"],
    ["raw", "log"],
];

const ALIAS = { overview: "summary" };

const TAB_HELP = {
    summary: "how the run ended and what needs attention",
    trace: "every event, in order",
    surface: "everything the script asked the game and the answers it got",
    network: "http requests, remotes it fired or invoked and what it listens to",
    executor: "code it loaded with loadstring and files it wrote",
    checks: "comparisons the script made, and forcing them",
    output: "errors, prints and warnings",
    story: "the run split into stretches of similar activity",
    strings: "every string the script handled",
    objects: "every object the script touched",
    threads: "every thread and how it ended",
    profile: "where the script spent its time",
    raw: "the raw log",
};

export async function workScreen(main, r) {
    const following = r.screen === "case";

    const view =
        ALIAS[r.b] ||
        ([...MAIN, ...MORE].some(([v]) => v === r.b) ? r.b : pref("view") === "trace" ? "trace" : "summary");

    const w = {
        following,
        view,
        q: r.q,
        caseId: following ? Number(r.a) : null,
        run: null,
        theCase: null,
        unblocking: false,
    };

    const load = async () => {
        if (!following) w.run = await api.get("runs/" + r.a);
        if (!following && w.run.config.case) w.caseId = w.run.config.case;

        w.theCase = w.caseId ? await api.get("cases/" + w.caseId) : null;

        if (following) {
            const latest = w.theCase.state_line.latest;
            w.run = latest ? await api.get("runs/" + latest.id) : null;
        }

        state.currentRunScript = w.run ? scriptOf(w.run.config) : w.theCase?.script || null;
    };

    await load();

    const head = el("div.ph");
    const body = el("div.body");
    put(main, head, body);
    let stopView = null;

    const tabHref = (v) => (following ? href(state.game, "case", w.caseId, v) : href(state.game, "run", w.run.id, v));
    const tab = (v) => (location.hash = tabHref(v));

    const openRun = (id) => {
        if (!id) return;

        if (w.caseId) go(state.game, "case", w.caseId);
        else go(state.game, "run", id);
    };

    w.openRun = openRun;
    w.tab = tab;
    w.view = view;

    w.go = (v, query) =>
        following ? go(state.game, "case", w.caseId, v, query || {}) : go(state.game, "run", w.run.id, v, query || {});

    w.href = (v, query) =>
        following
            ? href(state.game, "case", w.caseId, v, query || {})
            : href(state.game, "run", w.run.id, v, query || {});

    const drawHead = () => {
        const run = w.run;
        const c = w.theCase;
        const script = scriptByRef(c?.script || (run && scriptOf(run.config)));
        const name = c ? c.title : run.config.name;

        crumbs(
            c ? ["cases", href(state.game)] : null,
            c
                ? [c.title, href(state.game, "case", c.id)]
                : script
                  ? [lastPart(script.path), href(state.game, "script", script.ref)]
                  : run.config.name,
            run ? "run " + runTime(run.id) : null,
        );

        const rename = () => editInline(title, c.title, (v) => change({ title: v }));

        const title = c
            ? el("h1.editable.link", { title: "click to rename", onclick: rename }, name)
            : el("h1", {}, name);

        const removeRun = async () => {
            if (run.running) throw new Error("stop the run first");

            const yes = await confirmBox(
                "delete this run?",
                "run " + runTime(run.id) + " and everything it recorded is removed from disk. this cannot be undone.",
                { ok: "delete run" },
            );

            if (!yes) return;

            await api.post("runs/" + run.id + "/remove");
            tell("run " + runTime(run.id) + " deleted");
            await refreshGame();

            if (c) {
                if (w.following) await reload();
                else go(state.game, "case", c.id);
            } else if (script) go(state.game, "script", script.ref);
            else go(state.game);
        };

        const removeCase = async () => {
            const yes = await confirmBox(
                "delete the case " + c.title + "?",
                "its findings, questions and tries are removed. the runs stay and can be cleaned up later. this cannot be undone.",
                { ok: "delete case" },
            );

            if (!yes) return;

            await api.post("cases/" + c.id + "/remove");
            tell("case " + c.title + " deleted");
            await refreshGame();
            go(state.game);
        };

        const more = iconBtn("more", "more actions", (e) =>
            menu(
                e.currentTarget,
                [
                    c ? { section: "case" } : null,
                    c ? { label: "rename", run: rename } : null,
                    c
                        ? {
                              label: w.theCase?.goal ? "edit goal" : "add goal",
                              run: () => {
                                  const node = head.querySelector(".goal.editable, .goal .btn");

                                  if (node) editInline(node, w.theCase?.goal || "", (v) => change({ goal: v }));
                              },
                          }
                        : null,
                    c ? { label: "delete case…", danger: true, run: () => removeCase().catch(toast) } : null,
                    run ? { section: "run " + runTime(run.id) } : null,
                    run
                        ? {
                              label: "copy run id",
                              hint: run.id,
                              run: () => navigator.clipboard.writeText(run.id).then(() => tell("copied " + run.id)),
                          }
                        : null,
                    run ? { label: "open the raw log", run: () => tab("raw") } : null,
                    run && !run.running
                        ? { label: "delete this run…", danger: true, run: () => removeRun().catch(toast) }
                        : null,
                ].filter(Boolean),
            ),
        );

        more.setAttribute("aria-haspopup", "menu");

        const actions = el(
            "div.btns",
            {},
            run && run.running ? action("stop", () => api.post("runs/" + run.id + "/stop"), "", "danger") : null,
            run && !run.running
                ? action(
                      "run again",
                      async () => openRun(await tryChange(run, { settings: {} }, "run again")),
                      "same setup once more",
                  )
                : null,
            run ? btn("compare", (e) => pickCompare(e.currentTarget, w), "put this run next to another") : null,
            !c && script && !script.case
                ? action(
                      "start case",
                      async () => {
                          const settings = {};

                          for (const k of [
                              "seconds",
                              "rig",
                              "trace",
                              "checks",
                              "profile",
                              "invent",
                              "deferred",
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
                          ]) {
                              if (run.config[k] !== undefined && run.config[k] !== null && run.config[k] !== "")
                                  settings[k] = run.config[k];
                          }

                          const made = await api.post("cases", {
                              game: state.game,
                              script: script.ref,
                              title: lastPart(script.path),
                              settings,
                          });

                          await refreshGame();
                          go(state.game, "case", made.id);
                      },
                      "runs it again inside a new case",
                  )
                : null,
            !c && script?.case ? btn("open case", () => go(state.game, "case", script.case)) : null,
            c
                ? segmented(
                      "case state",
                      CASE_STATES.map(([v, label]) => [
                          v,
                          label,
                          v === "open" ? "still working on it" : v === "stuck" ? "blocked for now" : "finished",
                      ]),
                      c.state,
                      (v) => change({ state: v }),
                      "case-state",
                  )
                : null,
            more,
        );

        const meta = el(
            "div.meta",
            {},
            script?.kind === "Chain"
                ? el(
                      "a.path",
                      { href: href(state.game, "script", script.ref), title: "edit this chain" },
                      "edit chain " + lastPart(script.path),
                  )
                : script
                  ? el("span.path", { title: script.path }, script.path)
                  : el("span.path", {}, run?.config.path || ""),
            run
                ? el(
                      "button.run-picker",
                      { type: "button", onclick: (e) => pickRun(e.currentTarget, w) },
                      "run " + runTime(run.id),
                      el("span.faint", {}, runDay(run.id)),
                      run.config.experiment
                          ? el("span.faint", {}, "· " + clip(tryTitle(w, run.config.experiment), 40))
                          : null,
                  )
                : null,
            run ? el("span", {}, settingsLine(run.config)) : null,
            run && run.config.author === "agent" ? el("span.tag.agent", {}, "by agent") : null,
        );

        const goal = c
            ? c.goal
                ? el(
                      "div.goal.editable",
                      {
                          title: "edit goal",
                          onclick: (e) => editInline(e.currentTarget, c.goal, (v) => change({ goal: v })),
                      },
                      c.goal,
                  )
                : el(
                      "div.goal",
                      {},
                      btn(
                          "+ add a goal",
                          (e) => editInline(e.currentTarget, "", (v) => change({ goal: v })),
                          "what you want to find out in this case",
                          "quiet small",
                      ),
                  )
            : null;

        const counts = run
            ? {
                  trace: run.events,
                  network: run.result.network.remotes.reduce((n, x) => n + x.count, 0) || null,
                  checks: run.result.checks.length || null,
                  output: run.result.errors.length || null,
              }
            : {};

        const tabs = run
            ? el(
                  "div.tabs",
                  { role: "tablist", "aria-label": "views of this run" },
                  MAIN.map(([v, label], i) => tabButton(v, label, counts[v], i)),
                  el("span.gap", { "aria-hidden": "true" }),
                  MORE.map(([v, label]) => tabButton(v, label)),
              )
            : null;

        const next = el("div");

        put(
            next,
            el(
                "div.title-row",
                {},
                title,
                run ? arriving(pill(run.result.verdict, run.running), w.justEnded) : null,
                el("span.grow"),
                actions,
            ),
            meta,
            goal,
            tabs || el("div", { class: "tabs" }),
        );

        patch(head, ...next.childNodes);

        if (tabs?.isConnected) slideIndicator(tabs, following ? "case:" + w.caseId : "run:" + w.run.id);
    };

    const tabButton = (v, label, n, i) =>
        el(
            "button" + (v === view ? ".on" : ""),
            {
                type: "button",
                role: "tab",
                "aria-selected": v === view ? "true" : "false",
                title: (TAB_HELP[v] || "") + (i !== undefined ? "  (key " + (i + 1) + ")" : ""),
                onclick: () => tab(v),
            },
            label,
            n ? el("span.n", {}, String(n)) : null,
        );

    const change = (fields) =>
        api
            .post("cases/" + w.caseId, fields)
            .then(refreshGame)
            .then(reload)
            .catch(toast);

    const drawBody = async () => {
        if (stopView) stopView();

        stopView = null;

        if (!w.run) {
            put(
                body,
                el(
                    "div.panel",
                    {},
                    el("div.outcome", {}, el("div.grow", {}, el("div.headline", {}, "no run yet"))),
                    el(
                        "div.rows",
                        {},
                        el(
                            "div.r",
                            {},
                            el("div.what"),
                            action(
                                "run",
                                () =>
                                    api
                                        .post("cases/" + w.caseId + "/experiments", {
                                            change: { settings: {} },
                                            title: "first run",
                                        })
                                        .then(reload),
                                "",
                                "primary small",
                            ),
                        ),
                    ),
                ),
            );

            return;
        }

        if (view === "summary") return summary(body, w);

        stopView = (await VIEWS[view](body, w.run, w.q, w)) || null;
    };

    const reload = async () => {
        const before = w.run?.id;
        await load();
        drawHead();

        if (view === "summary" || w.run?.id !== before) await drawBody();
    };

    w.reload = reload;

    drawHead();
    await drawBody();

    let timer = null;
    let busy = false;
    let closed = false;

    const tick = async () => {
        let fresh;

        try {
            fresh = await api.get("runs/" + w.run.id);
        } catch {
            return;
        }

        if (closed) return;

        if (!fresh.running) {
            clearInterval(timer);
            await settle(fresh.id);
            w.justEnded = true;
        }

        if (closed) return;

        w.run = fresh;
        drawHead();

        if (!w.run.running) {
            if (w.theCase) w.theCase = await api.get("cases/" + w.caseId).catch(() => w.theCase);
        }

        if (!closed && (view !== "trace" || !w.run.running)) await drawBody();

        w.justEnded = false;
    };

    const poll = () => {
        clearInterval(timer);

        if (!w.run?.running) return;

        timer = setInterval(async () => {
            if (busy) return;

            busy = true;

            try {
                await tick();
            } finally {
                busy = false;
            }
        }, 1500);
    };

    poll();

    const keys = (e) => {
        if (e.target.closest?.("input, textarea, select, .menu") || e.ctrlKey || e.metaKey || e.altKey) return;

        const n = Number(e.key);

        if (n >= 1 && n <= MAIN.length) tab(MAIN[n - 1][0]);
    };

    document.addEventListener("keydown", keys);

    const stopActivity = onActivity(async (row) => {
        if (row.kind === "label") {
            for (const td of document.querySelectorAll("[data-site]"))
                td.textContent = (await import("./core.js")).where(td.dataset.site, td.dataset.ln);

            return;
        }

        if (!w.caseId && row.kind !== "run") return;
        if (row.kind === "unblock" && /nothing more|stopped|no longer fails/.test(row.text)) w.unblocking = false;

        const was = w.run?.id;
        await reload().catch(() => {});

        if (w.run?.id !== was || w.run?.running) poll();
    });

    return () => {
        closed = true;
        clearInterval(timer);
        document.removeEventListener("keydown", keys);
        stopActivity();

        if (stopView) stopView();
    };
}

let lastIndicator = null;

function slideIndicator(tabs, key) {
    const on = tabs.querySelector("button.on");

    if (!on) return;

    const ind = el("span.ind");
    tabs.append(ind);

    const place = () => [
        on.offsetLeft + (on === tabs.firstElementChild ? 0 : 10),
        on.offsetWidth - (on === tabs.firstElementChild ? 10 : 20),
    ];

    const [x, wdt] = place();
    const from = lastIndicator && lastIndicator[2] === key ? lastIndicator : [x, wdt];
    const bar = ([left, width]) => "translateX(" + left + "px) scaleX(" + width / 100 + ")";
    ind.style.transition = "none";
    ind.style.transform = bar(from);
    void ind.offsetWidth;
    ind.style.transition = "";
    ind.style.transform = bar([x, wdt]);
    lastIndicator = [x, wdt, key];
}

function settingsLine(c) {
    return [
        c.seconds + " s",
        c.rig,
        c.trace ? "calls" : null,
        c.checks ? "comparisons" : null,
        c.profile ? "profiled" : null,
        c.env?.executor ? "executor" : null,
        c.env?.network ? "real network" : null,
        c.invent ? "invents objects" : null,
        Object.keys(c.force || {}).length ? plural(Object.keys(c.force).length, "forced check") : null,
        (c.add || []).length ? plural(c.add.length, "added object") : null,
        (c.scenario || []).length ? plural(c.scenario.length, "server step") : null,
    ]
        .filter(Boolean)
        .join(" · ");
}

function tryTitle(w, experimentId) {
    return w.theCase?.experiments.find((x) => x.id === experimentId)?.title || "try " + experimentId;
}

function editInline(node, value, save) {
    const input = el("input.inline-edit", { "aria-label": "edit", value, spellcheck: "false" });
    const restore = () => input.replaceWith(node);

    input.addEventListener("keydown", (e) => {
        e.stopPropagation();

        if (e.key === "Enter") {
            const v = input.value.trim();
            restore();

            if (v !== value) save(v);
        } else if (e.key === "Escape") restore();
    });

    input.addEventListener("blur", () => input.isConnected && restore());
    node.replaceWith(input);
    input.focus();
    input.select();
}

async function pickRun(anchor, w) {
    const runs = w.theCase
        ? w.theCase.runs
        : (await api.get("runs", { game: state.game, script: scriptOf(w.run.config), limit: 60 })).runs;

    const items = runs.map((run, i) => ({
        label:
            runTime(run.id) +
            "  " +
            (run.experiment
                ? tryTitle(w, run.experiment)
                : i === runs.length - 1 && w.theCase
                  ? "first run"
                  : run.verdict.text),
        hint: runDay(run.id),
        on: run.id === w.run.id,
        run: () =>
            i === 0 && w.theCase ? go(state.game, "case", w.caseId, w.view) : go(state.game, "run", run.id, w.view),
    }));

    menu(anchor, [{ section: w.theCase ? "runs in this case" : "runs of this script" }, ...items], { width: 420 });
}

async function pickCompare(anchor, w) {
    const runs = w.theCase
        ? w.theCase.runs
        : (await api.get("runs", { game: state.game, script: scriptOf(w.run.config), limit: 60 })).runs;

    const others = runs.filter((x) => x.id !== w.run.id);

    menu(
        anchor,
        others.length
            ? [
                  { section: "compare with" },
                  ...others.map((run) => ({
                      label: runTime(run.id) + "  " + (run.experiment ? tryTitle(w, run.experiment) : run.verdict.text),
                      hint: runDay(run.id),
                      run: () => go(state.game, "compare", run.id, w.run.id),
                  })),
              ]
            : [{ section: "no other runs" }],
        { width: 420 },
    );
}

function arriving(node, yes) {
    if (yes) node.classList.add("arrive");

    return node;
}

async function summary(body, w) {
    const run = w.run;
    const c = w.theCase;

    const [story, last] = await Promise.all([
        run.events ? api.get("runs/" + run.id + "/story").catch(() => ({ phases: [] })) : { phases: [] },
        run.events
            ? api
                  .get("runs/" + run.id + "/events", {
                      q: (HIDE + (run.config.trace ? " -is:echo" : "")).trim(),
                      limit: 8,
                      last: 1,
                  })
                  .catch(() => ({ events: [] }))
            : { events: [] },
    ]);

    const left = [
        outcomePanel(run, {
            arrive: w.justEnded,
            onRun: w.openRun,
            onTab: w.tab,
            unblocking: w.unblocking,
            unblock: c
                ? async () => {
                      w.unblocking = true;
                      await api.post("cases/" + c.id + "/unblock", {});
                      w.reload();
                  }
                : null,
        }),
        run.running ? null : tryPanel(run, async (change, title) => w.openRun(await tryChange(run, change, title))),
    ];

    if (run.pins?.length) left.push(bookmarks(run, w));

    if (story.phases?.length) {
        left.push(
            panel(
                "phases",
                story.phases.length,
                btn("open", () => w.tab("story"), "", "quiet small"),
                el(
                    "div.rows.compact",
                    {},
                    story.phases.map((p) =>
                        el(
                            "div.r.link",
                            { onclick: () => w.go("trace", { q: "seq:" + p.from + ".." + p.to }) },
                            el("span.faint.mono.small.num", {}, (p.t0 ?? 0).toFixed(2) + "s"),
                            el(
                                "div.what",
                                {},
                                el(
                                    "div",
                                    {
                                        class:
                                            p.kind === "error"
                                                ? "bad"
                                                : p.kind === "send" || p.kind === "server"
                                                  ? "send"
                                                  : "",
                                    },
                                    p.title,
                                ),
                                el(
                                    "div.sub.nowrap",
                                    {},
                                    p.top
                                        .slice(0, 4)
                                        .map(([n, k]) => n + (k > 1 ? " ×" + k : ""))
                                        .join(", "),
                                    p.errors?.length ? el("span.bad", {}, "  " + p.errors.join(" / ")) : null,
                                ),
                            ),
                            el("span.faint.small.num", {}, plural(p.events, "event")),
                        ),
                    ),
                ),
            ),
        );
    }

    if (last.events?.length) {
        left.push(
            panel(
                run.running ? "latest events" : "last events",
                null,
                btn("timeline", () => w.tab("trace"), "", "quiet small"),
                el("div.pb.flush", {}, eventTable(run, last.events)),
            ),
        );
    }

    const rightSide = c ? casePanels(c, run, w) : loosePanels(run, w);

    const grid = body.firstElementChild;

    if (body.childElementCount === 1 && grid.matches(".grid2") && grid.childElementCount === 2)
        keepState(body, () => {
            patch(grid.children[0], left);
            patch(grid.children[1], rightSide);
        });
    else redraw(body, el("div.grid2", {}, el("div", {}, left), el("div", {}, rightSide)));
}

function runFacts(run) {
    const c = run.config;

    return panel(
        "run",
        null,
        null,
        el(
            "div.pb",
            {},
            kv(
                "started",
                runDay(run.id) + " " + runTime(run.id),
                "by",
                c.author === "agent" ? "agent" : "you",
                "game time",
                c.seconds + " s",
                "character",
                c.rig,
                "recorded",
                [c.trace ? "engine calls" : null, c.checks ? "comparisons" : null, c.profile ? "profile" : null]
                    .filter(Boolean)
                    .join(", ") || "nothing extra",
                "events",
                String(run.events),
                "game / place",
                (c.gameid || 0) + " / " + (c.place || 0),
                "player",
                c.player || "default",
                (c.add || []).length ? "added" : null,
                (c.add || []).length
                    ? el("span.mono.small", {}, c.add.map((a) => lastPart(a.path) + " " + a.class).join(", "))
                    : null,
                Object.keys(c.force || {}).length ? "forced" : null,
                Object.keys(c.force || {}).length
                    ? el(
                          "span.mono.small",
                          {},
                          Object.entries(c.force)
                              .map(([s, v]) => s.split("|").slice(-2).join("|") + "=" + v)
                              .join(", "),
                      )
                    : null,
                (c.scenario || []).length ? "server" : null,
                (c.scenario || []).length
                    ? el(
                          "span.mono.small",
                          {},
                          c.scenario
                              .map((s) =>
                                  s.fire
                                      ? "fires " + lastPart(s.fire) + " at " + s.at + "s"
                                      : "answers " + lastPart(s.reply),
                              )
                              .join(", "),
                      )
                    : null,
            ),
        ),
    );
}

function loosePanels(run) {
    return [runFacts(run)];
}

function bookmarks(run, w) {
    return panel(
        "bookmarks",
        run.pins.length,
        null,
        el(
            "div.rows.compact",
            {},
            run.pins.map((pin) =>
                el(
                    "div.r.link",
                    { onclick: () => w.go("trace", { seq: pin.seq }), title: "show it in the timeline" },
                    el("span.mono.small.dim.num", {}, "#" + pin.seq),
                    el("div.what", {}, el("div.wrap", {}, pin.text || el("span.faint", {}, "no note"))),
                    pin.author === "agent" ? el("span.tag.agent", {}, "agent") : null,
                    btn(
                        "remove",
                        (e) => {
                            e.stopPropagation();

                            api.post("pins/" + pin.id + "/remove")
                                .then(() => w.reload())
                                .catch(toast);
                        },
                        "remove this bookmark",
                        "quiet small",
                    ),
                ),
            ),
        ),
    );
}

function casePanels(c, run, w) {
    const linked = () => {
        const t = state.selection?.target || "";
        const m = /^event:(.+):(\d+)$/.exec(t);

        return m ? "#" + m[2] : null;
    };

    const finding = entry(
        "new finding",
        (text) => api.post("cases/" + c.id + "/findings", { text, evidence: evidenceFromSelection() }).then(w.reload),
        { placeholder: "add finding" },
    );

    const findings = panel(
        "findings",
        c.findings.length || null,
        c.findings.length
            ? btn(
                  "copy",
                  () => navigator.clipboard.writeText(c.findings.map((f) => "- " + f.text).join("\n")),
                  "copy as a list",
                  "quiet small",
              )
            : null,
        el(
            "div.rows",
            {},
            c.findings.map((f) =>
                el(
                    "div.r",
                    {},
                    el(
                        "div.what",
                        {},
                        el("div.wrap", {}, f.text),
                        evidenceLink(f.evidence) || f.author === "agent"
                            ? el(
                                  "div.sub",
                                  {},
                                  evidenceLink(f.evidence),
                                  f.author === "agent" ? el("span.tag.agent", {}, "agent") : null,
                              )
                            : null,
                    ),
                    btn(
                        "remove",
                        () =>
                            api
                                .post("findings/" + f.id + "/remove")
                                .then(w.reload)
                                .catch(toast),
                        "remove this finding",
                        "quiet small hover-only",
                    ),
                ),
            ),
            el(
                "div.r.input-row",
                {},
                finding,
                linked()
                    ? el("span.tag", { title: "the selected event is saved with it as evidence" }, linked())
                    : null,
            ),
        ),
    );

    const openOnes = c.questions.filter((q) => q.state === "open");

    const question = entry(
        "new question",
        (text) => api.post("cases/" + c.id + "/questions", { text }).then(w.reload),
        { placeholder: "add question" },
    );

    const questions = panel(
        "questions",
        openOnes.length || null,
        null,
        el(
            "div.rows",
            {},
            openOnes.map((q) =>
                el(
                    "div.r",
                    {},
                    el("div.what.wrap", {}, q.text, q.author === "agent" ? el("span.tag.agent", {}, " agent") : null),
                    el(
                        "div.btns.hover-only",
                        {},
                        btn(
                            "answered",
                            () =>
                                api
                                    .post("questions/" + q.id, { state: "closed" })
                                    .then(w.reload)
                                    .catch(toast),
                            "mark it answered and hide it",
                            "quiet small",
                        ),
                        btn(
                            "remove",
                            () =>
                                api
                                    .post("questions/" + q.id + "/remove")
                                    .then(w.reload)
                                    .catch(toast),
                            "remove this question",
                            "quiet small",
                        ),
                    ),
                ),
            ),
            el("div.r.input-row", {}, question),
        ),
    );

    const tries = c.experiments.length
        ? panel(
              "tries",
              c.experiments.length,
              null,
              el(
                  "div.rows",
                  {},
                  [...c.experiments].reverse().map((x) => {
                      const r = c.runs.find((one) => one.id === x.run);
                      const here = x.run === run.id;

                      return el(
                          "div.r.link",
                          { onclick: () => x.run && go(state.game, "run", x.run) },
                          el(
                              "div.what",
                              {},
                              el("div.nowrap", {}, x.title, here ? el("span.faint", {}, "  (shown)") : null),
                              el(
                                  "div.sub",
                                  { class: x.result && !x.result.moved ? "faint" : "" },
                                  x.result
                                      ? x.result.moved
                                          ? x.result.text.replace(/^died: /, "").replace(/ → died: /, " → ")
                                          : "no change"
                                      : r?.running
                                        ? "running"
                                        : "waiting",
                              ),
                          ),
                          x.author === "agent" ? el("span.tag.agent", {}, "agent") : null,
                          x.run && x.base_run
                              ? btn(
                                    "diff",
                                    (e) => {
                                        e.stopPropagation();
                                        go(state.game, "compare", x.base_run, x.run);
                                    },
                                    "compare with the run it started from",
                                    "quiet small",
                                )
                              : null,
                          btn(
                              "remove",
                              async (e) => {
                                  e.stopPropagation();

                                  const yes = await confirmBox(
                                      "remove this try?",
                                      "the try " + x.title + " is removed from the case. its run stays.",
                                      { ok: "remove try" },
                                  );

                                  if (yes)
                                      await api
                                          .post("experiments/" + x.id + "/remove")
                                          .then(w.reload)
                                          .catch(toast);
                              },
                              "remove this try from the case",
                              "quiet small hover-only",
                          ),
                      );
                  }),
              ),
          )
        : null;

    return [findings, questions, tries, runFacts(run)];
}

function evidenceFromSelection() {
    const target = state.selection?.target || "";
    let m;

    if ((m = /^event:(.+):(\d+)$/.exec(target))) return { run: m[1], seq: Number(m[2]) };
    if ((m = /^run:(.+)$/.exec(target))) return { run: m[1] };
    if ((m = /^experiment:(\d+)$/.exec(target))) return { experiment: Number(m[1]) };
    if ((m = /^site:(.+)$/.exec(target))) return { site: m[1] };

    return {};
}

function evidenceLink(evidence) {
    if (!evidence) return null;

    if (evidence.run && evidence.seq)
        return el(
            "a",
            { href: href(state.game, "run", evidence.run, "trace", { seq: evidence.seq }) },
            "#" + evidence.seq + " in run " + runTime(evidence.run),
        );

    if (evidence.run) return el("a", { href: href(state.game, "run", evidence.run) }, "run " + runTime(evidence.run));
    if (evidence.experiment) return el("span", {}, "try " + evidence.experiment);
    if (evidence.site) return el("span.mono", {}, clip(evidence.site, 60));

    return null;
}

export { KINDS };