import {
    api,
    el,
    btn,
    action,
    state,
    go,
    pill,
    runTime,
    runDay,
    put,
    lastPart,
    KINDS,
    scriptByRef,
    panel,
} from "./core.js";

import { onActivity, crumbs, openScript, refreshGame } from "./app.js";
import { settingsFields } from "./try.js";
import { verdictCell } from "./home.js";
import { chainEditor, newChain } from "./chain.js";

export async function scriptScreen(main, r) {
    const ref = r.a;
    const script = scriptByRef(ref);

    if (!script) throw new Error("no script " + ref + " in this game");

    if (script.case && script.kind !== "Chain") {
        go(state.game, "case", script.case);
        return;
    }

    state.currentRunScript = ref;
    crumbs("scripts", lastPart(script.path));
    const tree = await api.get("tree", { game: state.game });
    const fields = settingsFields({}, tree.defaults || {});
    const head = el("div.ph");
    const body = el("div.body");
    put(main, head, body);

    const isChain = script.kind === "Chain";

    const settings = () => {
        const out = fields.read({});

        if (isChain) delete out.seconds;

        return out;
    };

    const editor = isChain
        ? await chainEditor(ref.slice(6), {
              onSaved: () => refreshGame().catch(() => {}),
              onRemoved: () => refreshGame().catch(() => {}),
          })
        : null;

    const ready = async () => editor && (await editor.saveIfDirty());

    put(
        head,
        el(
            "div.title-row",
            {},
            el("h1", {}, lastPart(script.path)),
            el("span.tag", {}, KINDS[script.kind] || script.kind),
            script.protected ? el("span.tag.warn", {}, "protected") : null,
            el("span.grow"),
            el(
                "div.btns",
                {},
                action(
                    "run once",
                    async () => {
                        await ready();
                        const { id } = await api.post("runs", { game: state.game, script: ref, ...settings() });
                        go(state.game, "run", id);
                    },
                    "a single run outside any case",
                ),
                isChain
                    ? null
                    : action(
                          "new chain",
                          async () => {
                              const name = await newChain(script);

                              if (!name) return;

                              await refreshGame();
                              go(state.game, "script", "chain:" + name);
                          },
                          "start a chain with this script first, then add modules, server steps and more scripts",
                      ),
                action(
                    script.case ? "open case" : "start case",
                    async () => {
                        await ready();
                        await openScript(script, settings());
                    },
                    "run it inside a new case that keeps findings, questions and tries",
                    "primary",
                ),
            ),
        ),
        el(
            "div.meta",
            {},
            el("span.path", {}, isChain ? script.title || script.path : script.path),
            script.size ? el("span", {}, (script.size / 1024).toFixed(1) + " KB") : null,
        ),
        el("div.tabs"),
    );

    const draw = async () => {
        const { runs } = await api.get("runs", { game: state.game, script: ref, limit: 100 });

        put(
            body,
            editor ? editor.node : null,
            el(
                "div.grid2",
                {},
                el(
                    "div",
                    {},
                    panel(
                        "runs",
                        runs.length || null,
                        null,
                        runs.length
                            ? el(
                                  "table.t",
                                  {},
                                  el(
                                      "tr",
                                      {},
                                      ["when", "result", "events", "sent"].map((h) => el("th", {}, h)),
                                  ),
                                  runs.map((run) =>
                                      el(
                                          "tr.link",
                                          { onclick: () => go(state.game, "run", run.id) },
                                          el(
                                              "td.tight.num",
                                              {},
                                              runTime(run.id),
                                              el("span.faint.small", {}, "  " + runDay(run.id)),
                                          ),
                                          el("td", {}, verdictCell(run)),
                                          el("td.tight.dim.num", {}, run.events),
                                          el("td.tight.num", { class: run.sent ? "send" : "faint" }, run.sent),
                                      ),
                                  ),
                              )
                            : el("div.pb.empty", {}, "not run yet"),
                    ),
                ),
                el("div", {}, settingsPanel),
            ),
        );
    };

    const settingsPanel = panel(
        "run settings",
        null,
        null,
        el("div.pb", {}, el("div.form", {}, isChain ? fields.rows.slice(2) : fields.rows)),
    );

    await draw();

    return onActivity((row) => {
        if (row.kind === "run" && !state.leaving) draw().catch(() => {});
    });
}

export { btn };