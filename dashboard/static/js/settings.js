import { api, el, btn, action, put, state, swatch, segmented, tell, plural, gameLabel } from "./core.js";
import { modal, confirmBox } from "./dialog.js";
import { prefs, setPref, resetPrefs, THEMES, SIZES } from "./prefs.js";
import { openHelp } from "./help.js";

const CLEARS = [
    ["activity", "activity log", "the list in the status bar of what you and the agent did"],
    ["notes", "notes", "notes on events, places and values"],
    ["labels", "names", "names you gave to places in the script"],
    ["pins", "bookmarks", "bookmarked events"],
    ["messages", "messages to the agent", "questions you asked the agent, answered or not"],
];

export function openSettings({ onLayout } = {}) {
    const body = el("div.settings");

    const row = (label, hint, control) =>
        el("div.set-row", {}, el("div.set-label", { title: hint || "" }, label), control);

    const choice = (label, hint, key, options) =>
        row(
            label,
            hint,
            segmented(label, options, prefs()[key], (v) => setPref(key, v)),
        );

    const draw = () => {
        const p = prefs();

        const themes = el(
            "div.theme-grid",
            { role: "radiogroup", "aria-label": "theme" },
            THEMES.map(([key, label, about, colors]) =>
                el(
                    "button.theme-card" + (p.theme === key ? ".on" : ""),
                    {
                        type: "button",
                        role: "radio",
                        "aria-checked": p.theme === key ? "true" : "false",
                        onclick: () => {
                            setPref("theme", key);
                            draw();
                            body.querySelector(".theme-card.on")?.focus();
                        },
                    },
                    swatch(colors),
                    el("span.grow", {}, el("span.name", {}, label), el("span.about", {}, about)),
                ),
            ),
        );

        put(
            body,
            el("h3", {}, "look"),
            row("theme", null, themes),
            choice("text size", "makes all text bigger or smaller, the layout follows", "size", SIZES),
            choice("font", null, "font", [
                ["inter", "inter"],
                ["system", "windows (segoe ui)"],
            ]),
            choice("spacing", "compact fits more rows on screen", "density", [
                ["comfortable", "comfortable"],
                ["compact", "compact"],
            ]),
            choice("links", null, "links", [
                ["plain", "plain"],
                ["underline", "underlined"],
            ]),
            choice("motion", "follow windows uses the animation setting in windows", "motion", [
                ["system", "follow windows"],
                ["full", "on"],
                ["reduced", "off"],
            ]),
            el("h3", {}, "behaviour"),
            choice("opening a run shows", null, "view", [
                ["summary", "summary"],
                ["trace", "timeline"],
            ]),
            row(
                "panels",
                "drag the edge of the sidebar or the details panel to resize them",
                el(
                    "div.btns",
                    {},
                    btn(
                        "reset widths",
                        () => {
                            setPref("side", null);
                            setPref("right", null);
                            onLayout?.();
                            tell("panel widths reset");
                        },
                        "",
                        "small",
                    ),
                    btn(
                        document.body.classList.contains("noside") ? "show sidebar" : "hide sidebar",
                        () => {
                            onLayout?.("toggle");
                            draw();
                        },
                        "ctrl+b",
                        "small",
                    ),
                ),
            ),
            state.game ? el("h3", {}, "data for " + gameLabel(state.game)) : null,
            state.game
                ? row(
                      "runs",
                      "remove old runs that no case, try, finding or bookmark points to",
                      el(
                          "div.btns",
                          {},
                          btn("clean up runs…", () => openCleanup(), "", "small"),
                      ),
                  )
                : null,
            state.game
                ? row(
                      "clear",
                      "removes them for this game only; cases, findings and questions stay",
                      el(
                          "div.btns",
                          {},
                          CLEARS.map(([what, label, about]) =>
                              action(
                                  label,
                                  async () => {
                                      const yes = await confirmBox(
                                          "clear " + label + "?",
                                          "this removes all " +
                                              about +
                                              " for " +
                                              gameLabel(state.game) +
                                              ". it cannot be undone.",
                                          { ok: "clear " + label },
                                      );

                                      if (!yes) return;

                                      const { removed } = await api.post("clear/" + what, { game: state.game });
                                      tell("cleared " + plural(removed, "item"));
                                  },
                                  "clear " + about,
                                  "small",
                              ),
                          ),
                      ),
                  )
                : null,
        );
    };

    draw();

    modal("settings", body, {
        wide: true,
        sub: "saved in this browser",
        actions: [
            btn("keyboard shortcuts", () => openHelp("keys"), "", "quiet"),
            el("span.grow"),
            btn(
                "reset all",
                () => {
                    resetPrefs();
                    onLayout?.();
                    draw();
                },
                "put every setting back to its default",
            ),
        ],
    });
}

export function openCleanup({ onDone } = {}) {
    const hours = el("input", { "aria-label": "older than hours", type: "number", min: "0", step: "1", value: "24" });
    hours.style.width = "90px";
    const preview = el("div.cleanup-preview", { "aria-live": "polite" });
    let picked = [];

    const look = async () => {
        put(preview, el("span.dim.working", {}, "looking"));

        try {
            const data = await api.post("runs/clean", {
                game: state.game,
                older_than_hours: Number(hours.value) || 0,
                dry_run: true,
            });

            picked = data.would_remove;

            put(
                preview,
                el(
                    "p",
                    {},
                    picked.length
                        ? el("strong", {}, plural(picked.length, "run") + " would be removed")
                        : el("strong", {}, "nothing to remove"),
                    el("span.dim", {}, ", " + data.kept.length + " kept"),
                ),
            );

            go.disabled = !picked.length;
        } catch (problem) {
            put(preview, el("p.error-line", {}, problem.message));
        }
    };

    const go = action(
        "remove runs",
        async () => {
            const data = await api.post("runs/clean", {
                game: state.game,
                older_than_hours: Number(hours.value) || 0,
                dry_run: false,
            });

            const failed = Object.keys(data.failed || {}).length;

            tell(
                "removed " +
                    plural(data.removed.length, "run") +
                    (failed ? ", " + failed + " could not be removed" : ""),
            );

            dialog.close();
            onDone?.();
        },
        "",
        "danger solid",
    );

    hours.addEventListener("input", () => {
        clearTimeout(look.timer);
        look.timer = setTimeout(look, 300);
    });

    const dialog = modal(
        "clean up runs",
        el(
            "div",
            {},
            el(
                "p.dim",
                {},
                "removes runs of " +
                    gameLabel(state.game) +
                    " that no case, try, finding or bookmark points to. running runs are never removed.",
            ),
            el(
                "div.form",
                {},
                el("label", {}, "older than"),
                el("div.flex", {}, hours, el("span.dim", {}, "hours (0 for any age)")),
            ),
            preview,
        ),
        { actions: [btn("cancel", () => dialog.close()), go] },
    );

    look();
}