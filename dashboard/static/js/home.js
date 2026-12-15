import {
    api,
    el,
    btn,
    state,
    href,
    go,
    pill,
    dotted,
    runTime,
    runDay,
    put,
    lastPart,
    SCRATCH,
    plural,
    scriptByRef,
    CASE_STATES,
    clip,
} from "./core.js";

import { onActivity, crumbs, refreshGame } from "./app.js";
import { openCleanup } from "./settings.js";
import { quickRun } from "./quick.js";

export async function homeScreen(main) {
    crumbs();
    const page = el("div.page");
    put(main, page);

    const scratch = state.game === SCRATCH;
    const box = scratch ? quickRun() : null;

    const draw = async () => {
        const { runs } = await api.get("runs", { game: state.game, limit: 60 });
        const lastOf = new Map();
        for (const run of runs) if (run.case && !lastOf.has(run.case)) lastOf.set(run.case, run);
        const stateName = Object.fromEntries(CASE_STATES);

        const caseTable = el(
            "table.t",
            {},
            el(
                "tr",
                {},
                ["case", "script", "last run", "tries", "findings", "questions", "state"].map((h) => el("th", {}, h)),
            ),
            state.cases.map((c) => {
                const run = lastOf.get(c.id);
                const script = scriptByRef(c.script);

                return el(
                    "tr.link",
                    { onclick: () => go(state.game, "case", c.id) },
                    el("td", {}, el("strong", {}, c.title), c.goal ? el("div.dim.small", {}, c.goal) : null),
                    el("td.mono.small.dim", {}, script ? dotted(script.path) : c.script || "–"),
                    el("td", {}, run ? verdictCell(run) : el("span.faint", {}, "–")),
                    el("td.tight.num", {}, c.experiments || el("span.faint", {}, "0")),
                    el("td.tight.num", {}, c.findings || el("span.faint", {}, "0")),
                    el("td.tight.num", {}, c.questions_open || el("span.faint", {}, "0")),
                    el(
                        "td.tight",
                        {},
                        el(
                            "span.tag" + (c.state === "done" ? ".ok" : c.state === "stuck" ? ".warn" : ""),
                            {},
                            stateName[c.state] || c.state,
                        ),
                    ),
                );
            }),
        );

        const runTable = el(
            "table.t",
            {},
            el(
                "tr",
                {},
                ["when", "script", "result", "events", "sent", ""].map((h) => el("th", {}, h)),
            ),
            runs.map((run) => {
                const script = scriptByRef(run.script);
                const theCase = run.case && state.cases.find((c) => c.id === run.case);

                return el(
                    "tr.link",
                    { onclick: () => go(state.game, "run", run.id) },
                    el(
                        "td.tight.num",
                        {},
                        el("span", {}, runTime(run.id)),
                        el("span.faint.small", {}, "  " + runDay(run.id)),
                    ),
                    el(
                        "td",
                        {},
                        el("div", {}, run.name),
                        script
                            ? el(
                                  "div.mono.small.faint",
                                  { title: script.path },
                                  dotted(script.path.split(".").slice(0, -1).join(".")),
                              )
                            : null,
                    ),
                    el("td", {}, verdictCell(run)),
                    el("td.tight.dim.num", {}, run.events),
                    el("td.tight.num", { class: run.sent ? "send" : "faint" }, run.sent),
                    el(
                        "td.tight",
                        {},
                        theCase ? el("span.tag", {}, theCase.title + (run.experiment ? " · try" : "")) : null,
                        run.author === "agent" ? el("span.tag.agent", {}, "agent") : null,
                    ),
                );
            }),
        );

        const client = state.scripts.filter((s) => s.kind === "LocalScript").length;
        const modules = state.scripts.filter((s) => s.kind === "ModuleScript").length;
        const protectedCount = state.scripts.filter((s) => s.protected).length;

        put(
            page,
            el(
                "div.flex",
                {},
                el("h1", {}, scratch ? "run a script" : state.game),
                el("span.grow"),
                scratch
                    ? null
                    : el(
                          "span.dim.small",
                          {},
                          [
                              plural(client, "client script"),
                              plural(modules, "module"),
                              protectedCount ? protectedCount + " protected" : null,
                          ]
                              .filter(Boolean)
                              .join(" · "),
                      ),
            ),
            box,
            state.cases.length
                ? el(
                      "div.section",
                      {},
                      el("div.section-head", {}, el("h2", {}, "cases", el("span.n", {}, String(state.cases.length)))),
                      el("div.panel", {}, caseTable),
                  )
                : null,
            el(
                "div.section",
                {},
                el(
                    "div.section-head",
                    {},
                    el("h2.grow", {}, "recent runs", el("span.n", {}, runs.length ? String(runs.length) : "")),
                    runs.length
                        ? btn(
                              "clean up…",
                              () => openCleanup({ onDone: () => refreshGame().then(draw) }),
                              "remove runs that no case, try, finding or bookmark points to",
                              "small",
                          )
                        : null,
                ),
                runs.length ? el("div.panel", {}, runTable) : el("div.empty", {}, "no runs yet"),
            ),
        );
    };

    await draw();

    return onActivity((row) => {
        if (["case", "run", "result", "finding", "question", "experiment"].includes(row.kind)) draw().catch(() => {});
    });
}

export function verdictCell(run) {
    const text = run.verdict.text.replace(/^died: /, "");
    const says = text && text !== "returned" && text !== "still waiting";

    return el(
        "div",
        {},
        pill(run.verdict, run.running),
        says ? el("div.dim.small", { title: run.verdict.text }, clip(text, 110)) : null,
    );
}

export { lastPart };