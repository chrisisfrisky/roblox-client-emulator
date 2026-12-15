import { el, put, segmented } from "./core.js";
import { modal } from "./dialog.js";

const START = [
    [
        "pick a script",
        "the sidebar lists the game's scripts by where they live. type in the filter box, or press ctrl+k to search everything.",
    ],
    [
        "run it",
        "start case runs it inside a case, which keeps its runs, tries, findings and questions together. run once runs it on its own.",
    ],
    [
        "read the summary",
        "it says how the run ended, what was missing, what it sent and what it compared. buttons there fix the usual problems, like adding a missing object and running again.",
    ],
    [
        "try one change",
        "the try panel runs it again with one thing changed: add an object, force a comparison, have the server fire or answer a remote, or change settings. every try is kept and can be compared with the run it came from.",
    ],
    [
        "look closer",
        "the timeline lists every event. click one to see it on the right, where you can name it, take a note, bookmark it, replay to it, or ask the agent about it.",
    ],
    ["write it down", "findings are what you learned, questions are what is still open. both stay with the case."],
    [
        "clean up",
        "delete runs and cases from their ⋯ menu, or use clean up on the start page to remove runs nothing points to.",
    ],
];

const WORDS = [
    ["run", "one go of a script in the emulator, with everything it did recorded"],
    ["case", "one investigation: a script, its runs, tries, findings and questions"],
    ["try", "a run made from another run with one change; it shows whether the result moved"],
    [
        "chain",
        "several scripts started in order, with modules mounted and server steps, saved as a json file in the game folder",
    ],
    ["summary", "how the run ended and what needs attention"],
    ["timeline", "every event the script caused, in order"],
    ["environment", "everything the script asked the game, the answers it got, and where each answer came from"],
    ["network", "http requests and their answers, remotes it fired or invoked, and the server events it listens to"],
    ["executor", "code loaded with loadstring, files written, and the files kept for this game"],
    [
        "executor settings",
        "in run settings or a chain: executor globals, real network, mocked urls, starting files, name and hwid",
    ],
    ["checks", "comparisons the script made, like a < b; you can force one to come out true or false"],
    ["output", "errors, prints and warnings, and errors the script caught itself"],
    ["phases", "the run split into stretches of similar activity"],
    ["strings, objects, threads", "every string it handled, every object it touched, every thread it ran"],
    ["profile", "where the script spent its time, recorded when profile is on"],
    ["log", "the raw log the emulator wrote"],
    [
        "engine calls",
        "calls into the fake roblox api; recorded when engine calls is on, needed for the environment tab",
    ],
    ["comparisons", "recorded when comparisons is on, needed for the checks tab and forcing"],
    ["make up missing objects", "the emulator creates objects the script waits for that are not in the dump"],
    ["deferred signals", "events fire the way roblox's deferred signal mode fires them"],
    ["game time", "how many seconds of in-game time the run gets"],
    ["state here", "replays the run up to an event and shows the script's registers, upvalues and constants"],
    ["fold repeats", "identical events in a row show as one row with a count"],
    ["trust", "places where the emulator's answer may differ from real roblox"],
    ["follow agent", "when on, the dashboard goes wherever the agent points"],
    [
        "waiting",
        "the run ended while the script was still waiting on something, often a missing object or a server reply",
    ],
];

const KEYS = [
    ["ctrl+k", "search scripts, cases, runs and commands"],
    ["?", "this help"],
    ["ctrl+,", "settings"],
    ["ctrl+b", "show or hide the sidebar"],
    ["esc", "close a menu, dialog or the details panel"],
    ["1 … 6", "on a run: summary, timeline, environment, network, checks, output"],
    ["j / k", "timeline: next / previous event"],
    ["↓ / ↑", "timeline: next / previous event while the event list has focus"],
    ["/", "timeline: search"],
    ["enter", "open the focused row"],
    ["tab", "move between controls; the first tab on a page offers skip to content"],
];

const QUERY = [
    ["kind:call", "only one kind: call, read, send, server, check, print, warn, engine, caught, touch, main"],
    ["api:buffer.*", "the function called, * matches anything"],
    ["target:Players.*", "the object it was called on"],
    ["th:1", "one thread"],
    ["t:0..5", "game time in seconds, from..to"],
    ["seq:100..200", "event numbers, from..to"],
    ["site:<chunk>|14|*", "one place in the script"],
    ["is:error", "only events that failed"],
    ['"some text"', "text anywhere in the event"],
    ["-kind:read", "a minus in front leaves those out"],
];

const PAGES = [
    ["start", "getting started"],
    ["words", "words"],
    ["keys", "keyboard"],
    ["query", "timeline search"],
];

export function openHelp(page = "start") {
    const body = el("div.help");

    const show = (name) => {
        page = name;

        if (name === "start") {
            put(
                body,
                el(
                    "ol.steps",
                    {},
                    START.map(([title, text]) => el("li", {}, el("strong", {}, title), el("p.dim", {}, text))),
                ),
            );
        } else if (name === "words") {
            put(
                body,
                el(
                    "dl.words",
                    {},
                    WORDS.map(([word, text]) => [el("dt", {}, word), el("dd", {}, text)]),
                ),
            );
        } else if (name === "keys") {
            put(
                body,
                el(
                    "dl.words.keys",
                    {},
                    KEYS.map(([keys, text]) => [
                        el(
                            "dt",
                            {},
                            keys.split(" / ").map((k, i) => [i ? " / " : "", el("kbd", {}, k)]),
                        ),
                        el("dd", {}, text),
                    ]),
                ),
            );
        } else {
            put(
                body,
                el(
                    "p.dim",
                    {},
                    "the query box under the timeline's filters takes these, separated by spaces. they all have to match.",
                ),
                el(
                    "dl.words.query",
                    {},
                    QUERY.map(([q, text]) => [el("dt", {}, el("code", {}, q)), el("dd", {}, text)]),
                ),
            );
        }
    };

    const tabs = segmented("help pages", PAGES, page, show, "help-tabs");
    show(page);

    modal("help", el("div", {}, tabs, body), { wide: true });
}