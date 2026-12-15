import { api, el, btn, action, state, put, panel, toast, go, tell, SCRATCH } from "./core.js";
import { confirmBox, promptBox } from "./dialog.js";
import { envFields } from "./env.js";

const KINDS = ["LocalScript", "ModuleScript", "Script"];
const STEPS = ["reply", "fire", "invoke"];
let lists = null;

const keep = (node) => {
    node.addEventListener("keydown", (e) => e.stopPropagation());
    return node;
};

const text = (label, value, placeholder, list) =>
    keep(
        el("input", {
            "aria-label": label,
            value: value ?? "",
            placeholder,
            spellcheck: "false",
            autocomplete: "off",
            list,
        }),
    );

const number = (label, value, placeholder) =>
    keep(el("input.num", { "aria-label": label, type: "number", step: "any", value: value ?? "", placeholder }));

const choice = (label, options, value) =>
    el(
        "select",
        { "aria-label": label },
        options.map((o) => el("option", { value: o, selected: o === value ? true : undefined }, o)),
    );

const json = (value) => (value === undefined ? "" : JSON.stringify(value));

function parsed(input, what) {
    const raw = input.value.trim();

    if (!raw) return [];

    try {
        const value = JSON.parse(raw.startsWith("[") ? raw : "[" + raw + "]");
        return value;
    } catch {
        throw new Error(what + " is not valid json: " + raw.slice(0, 60));
    }
}

async function datalists(game) {
    if (lists?.game === game) return lists.nodes;

    const { files } = await api.get("files", { game });
    const scripts = state.scripts.filter((s) => s.kind !== "Chain");

    const nodes = [
        el(
            "datalist#chain-scripts",
            {},
            scripts.map((s) => el("option", { value: s.ref }, s.path)),
            files.map((f) => el("option", { value: "file:" + f })),
        ),
        el(
            "datalist#chain-files",
            {},
            files.map((f) => el("option", { value: f })),
        ),
        el(
            "datalist#chain-remotes",
            {},
            (state.remotes || []).map((r) => el("option", { value: r.path }, r.kind)),
        ),
        el(
            "datalist#chain-paths",
            {},
            scripts.filter((s) => s.path.includes(".")).map((s) => el("option", { value: s.path })),
        ),
    ];

    lists = { game, nodes };
    return nodes;
}

function rowList(make, items, empty) {
    const box = el("div.chain-rows");
    const rows = [];

    const redraw = () => {
        put(
            box,
            rows.length
                ? rows.map((r, i) =>
                      el(
                          "div.chain-row",
                          {},
                          r.cells(i),
                          el(
                              "div.chain-tools",
                              {},
                              btn("↑", () => move(i, -1), "move up"),
                              btn("↓", () => move(i, 1), "move down"),
                              btn("×", () => remove(i), "remove this row", "danger"),
                          ),
                      ),
                  )
                : el("div.dim.small", {}, empty),
        );
    };

    const move = (i, by) => {
        const j = i + by;

        if (j < 0 || j >= rows.length) return;

        [rows[i], rows[j]] = [rows[j], rows[i]];
        redraw();
        box.dispatchEvent(new Event("input", { bubbles: true }));
    };

    const remove = (i) => {
        rows.splice(i, 1);
        redraw();
        box.dispatchEvent(new Event("input", { bubbles: true }));
    };

    const add = (item) => {
        rows.push(make(item || {}));
        redraw();
        box.dispatchEvent(new Event("input", { bubbles: true }));
    };

    for (const item of items || []) rows.push(make(item));

    redraw();

    return { box, add, read: () => rows.map((r) => r.read()).filter(Boolean) };
}

function startRow(item) {
    const script = text("script", item.script, "dump:<n>, mine:<file> or file:<path>", "chain-scripts");
    const path = text("path", item.path, "path (optional)", "chain-paths");
    const after = number("after", item.after, "0");
    const kind = choice("class", ["LocalScript", "Script"], item.class || "LocalScript");
    const name = item.name;
    const env = choice("environment", ["script", "executor"], item.env || "script");
    env.title = "executor: loadstring, request, getgenv and files";

    return {
        cells: (i) => [
            el("span.chain-n", {}, i === 0 ? "first" : "then"),
            script,
            path,
            i === 0
                ? el("span.dim.small", {}, "starts the run")
                : el("label.flex", {}, after, el("span.dim", {}, "s later")),
            kind,
            env,
        ],
        read: () => {
            if (!script.value.trim()) return null;

            const out = { script: script.value.trim() };

            if (path.value.trim()) out.path = path.value.trim();
            if (kind.value !== "LocalScript") out.class = kind.value;
            if (after.value !== "" && Number(after.value)) out.after = Number(after.value);
            if (name) out.name = name;
            if (env.value !== "script") out.env = env.value;

            return out;
        },
    };
}

function mountRow(item) {
    const folder = "glob" in item;
    const kind = choice("class", KINDS, item.class || "ModuleScript");

    const where = text(
        folder ? "under" : "path",
        folder ? item.under : item.path,
        folder ? "parent path" : "path",
        "chain-paths",
    );

    const file = text(
        folder ? "glob" : "file",
        folder ? item.glob : item.file,
        folder ? "files, glob" : "file",
        folder ? undefined : "chain-files",
    );

    const numbers = text("numbers", item.numbers ? item.numbers.join("-") : "", "21-116 (optional)");

    return {
        cells: () => [
            el("span.chain-n", {}, folder ? "folder" : "file"),
            kind,
            where,
            file,
            folder ? numbers : el("span"),
        ],
        read: () => {
            if (!where.value.trim() || !file.value.trim()) return null;

            if (!folder) return { class: kind.value, path: where.value.trim(), file: file.value.trim() };

            const out = { class: kind.value, under: where.value.trim(), glob: file.value.trim() };
            const range = numbers.value.match(/^\s*(\d+)\s*-\s*(\d+)\s*$/);

            if (range) out.numbers = [Number(range[1]), Number(range[2])];
            else if (numbers.value.trim()) throw new Error("numbers is low-high, like 21-116");

            return out;
        },
    };
}

function addRow(item) {
    const kind = choice("class", state.classes || ["Folder"], item.class || "Folder");
    const path = text("path", item.path, "full path of the object", "chain-paths");

    if (item.class && !(state.classes || []).includes(item.class))
        kind.append(el("option", { value: item.class, selected: true }, item.class));

    return {
        cells: () => [kind, path],
        read: () => (path.value.trim() ? { class: kind.value, path: path.value.trim() } : null),
    };
}

function stepRow(item) {
    const type = STEPS.find((k) => k in item) || "reply";
    const kind = choice("step", STEPS, type);
    const remote = text("remote", item[type], "remote path", "chain-remotes");
    const at = number("at", item.at, "0");

    const values = text(
        "values",
        json(item.values ?? item.args)?.replace(/^\[|\]$/g, ""),
        'values as json, e.g. 1, "x", {"$buffer": "0c31"}',
    );

    return {
        cells: () => [
            kind,
            remote,
            el("label.flex", {}, el("span.dim", {}, "at"), at, el("span.dim", {}, "s")),
            values,
        ],
        read: () => {
            if (!remote.value.trim()) return null;

            const list = parsed(values, "values");

            if (kind.value === "reply") return { reply: remote.value.trim(), values: list };

            return { [kind.value]: remote.value.trim(), at: Number(at.value) || 0, args: list };
        },
    };
}

function scriptForRow(item) {
    const module = text("module", item.module, "module path", "chain-paths");
    const script = text("script", item.script, "the script it reports as `script`", "chain-paths");

    return {
        cells: () => [module, el("span.dim", {}, "runs as"), script],
        read: () =>
            module.value.trim() && script.value.trim()
                ? { module: module.value.trim(), script: script.value.trim() }
                : null,
    };
}

export async function chainEditor(name, { onSaved, onRemoved } = {}) {
    const holder = el("div.chain");
    let saved = null;
    let dirty = false;
    let raw = false;
    let form = null;

    const status = el("span.dim.small");

    const mark = (on) => {
        dirty = on;
        status.textContent = on ? "not saved" : "saved";
        status.className = on ? "warn small" : "dim small";
    };

    holder.addEventListener("input", () => mark(true));
    holder.addEventListener("change", () => mark(true));

    const build = (c) => {
        const starts = rowList(startRow, [c.entry, ...(c.then || [])].filter(Boolean), "no scripts yet");
        const mounts = rowList(mountRow, c.mount, "nothing mounted");
        const adds = rowList(addRow, c.add, "no objects");
        const steps = rowList(stepRow, c.scenario, "the server does nothing");

        const scriptFor = rowList(
            scriptForRow,
            Object.entries(c.script_for || {}).map(([module, script]) => ({ module, script })),
            "none",
        );

        const title = text("title", c.title, "short title");
        const about = keep(el("textarea", { "aria-label": "about", rows: 2, placeholder: "what this chain is for" }));
        about.value = c.about || "";
        const tree = el("input", { type: "checkbox", checked: c.tree !== false, "aria-label": "mount the dump" });
        const settings = c.settings || {};
        const seconds = number("seconds", settings.seconds, "60");
        const timeout = number("timeout", settings.timeout, "120");
        const executor = envFields(settings);

        const lua = keep(
            el("textarea.mono", {
                "aria-label": "lua",
                rows: 6,
                placeholder:
                    "extra setup lua, runs before the first script and sees R (R.add, R.module, R.serverReply, R.after…)",
            }),
        );

        lua.value = c.lua || "";

        const node = el(
            "div",
            {},
            panel(
                "about",
                null,
                null,
                el("div.pb", {}, el("div.form", {}, el("label", {}, "title"), title, el("label", {}, "about"), about)),
            ),
            panel(
                "scripts, in start order",
                null,
                btn("+ script", () => starts.add(), "add a script that starts after the ones above"),
                el("div.pb", {}, starts.box),
            ),
            panel(
                "modules mounted for require",
                null,
                el(
                    "div.btns",
                    {},
                    btn("+ file", () => mounts.add({}), "one file at one path"),
                    btn("+ folder", () => mounts.add({ glob: "" }), "every matching file, named from its file name"),
                ),
                el(
                    "div.pb",
                    {},
                    el(
                        "label.check",
                        {},
                        tree,
                        " also mount the game's whole dump (",
                        el("code", {}, "dump/_index.txt"),
                        ")",
                    ),
                    mounts.box,
                ),
            ),
            panel(
                "objects",
                null,
                btn("+ object", () => adds.add(), "an empty instance at a path"),
                el("div.pb", {}, adds.box),
            ),
            panel(
                "server",
                null,
                btn("+ step", () => steps.add(), "a reply to an invoke, or a fire/invoke from the server at a time"),
                el("div.pb", {}, steps.box),
            ),
            panel(
                "script for module",
                null,
                btn("+ pair", () => scriptFor.add(), "make a module see another instance as its script"),
                el("div.pb", {}, scriptFor.box),
            ),
            panel(
                "settings",
                null,
                null,
                el(
                    "div.pb",
                    {},
                    el(
                        "div.form",
                        {},
                        el("label", {}, "game time"),
                        el("div.flex", {}, seconds, el("span.dim", {}, "seconds")),
                        el("label", {}, "time limit"),
                        el("div.flex", {}, timeout, el("span.dim", {}, "real seconds")),
                        executor.rows,
                    ),
                ),
            ),
            panel("extra lua", null, null, el("div.pb", {}, lua)),
        );

        const read = () => {
            const [entry, ...then] = starts.read();

            if (!entry) throw new Error("add at least one script");

            const out = { title: title.value.trim() || name };

            if (about.value.trim()) out.about = about.value.trim();

            out.entry = entry;

            if (then.length) out.then = then;
            if (!tree.checked) out.tree = false;

            const m = mounts.read();
            const a = adds.read();
            const s = steps.read();
            const f = scriptFor.read();

            if (m.length) out.mount = m;
            if (a.length) out.add = a;
            if (f.length) out.script_for = Object.fromEntries(f.map((x) => [x.module, x.script]));
            if (s.length) out.scenario = s;
            if (lua.value.trim()) out.lua = lua.value;

            const st = { ...settings };

            for (const k of executor.keys) delete st[k];

            Object.assign(st, executor.read());

            for (const [k, input] of [
                ["seconds", seconds],
                ["timeout", timeout],
            ]) {
                if (input.value === "") delete st[k];
                else st[k] = Number(input.value);
            }

            if (Object.keys(st).length) out.settings = st;

            return out;
        };

        return { node, read };
    };

    const jsonBox = keep(el("textarea.mono.chain-json", { "aria-label": "chain json", rows: 28, spellcheck: "false" }));
    const body = el("div");
    const error = el("p.error-line");

    const current = () => (raw ? JSON.parse(jsonBox.value) : form.read());

    const show = (c) => {
        if (raw) {
            jsonBox.value = JSON.stringify(c, null, 2);
            put(body, jsonBox);
        } else {
            form = build(c);
            put(body, form.node);
        }
    };

    const toggle = btn(
        "json",
        () => {
            try {
                const c = current();
                raw = !raw;
                toggle.classList.toggle("on", raw);
                show(c);
            } catch (problem) {
                toast(problem);
            }
        },
        "edit the chain file as json",
    );

    const save = async () => {
        const c = current();
        const reply = await api.post("chains/" + encodeURIComponent(name), { game: state.game, chain: c });
        saved = reply.chain;
        error.textContent = reply.error || "";
        mark(false);
        onSaved?.(reply);
    };

    const { chain, error: problem } = await api.get("chains/" + encodeURIComponent(name), { game: state.game });
    saved = chain;
    error.textContent = problem || "";

    put(
        holder,
        await datalists(state.game),
        el(
            "div.chain-bar",
            {},
            action("save", save, "check and save the chain file", "primary"),
            toggle,
            status,
            el("span.grow"),
            el(
                "span.dim.small",
                {},
                (state.game === SCRATCH ? "scripts" : "games/" + state.game) + "/chains/" + name + ".json",
            ),
            action(
                "delete",
                async () => {
                    const yes = await confirmBox(
                        "delete the chain " + name + "?",
                        "the file " + name + ".json is deleted from the game folder. its runs and cases stay.",
                        { ok: "delete chain" },
                    );

                    if (!yes) return;

                    await api.post("chains/" + encodeURIComponent(name) + "/remove", { game: state.game });
                    tell("chain " + name + " deleted");
                    await onRemoved?.();
                    go(state.game);
                },
                "delete this chain file",
                "danger",
            ),
        ),
        error,
        body,
    );

    show(chain);
    mark(false);

    return {
        node: holder,
        saveIfDirty: async () => {
            if (dirty) await save();
        },
    };
}

export async function newChain(entry) {
    const name = await promptBox("new chain", {
        label: "name",
        value: entry ? entry.path.split(".").pop() : "",
        placeholder: "e.g. radar_boot",
        ok: "create",
        hint:
            "a chain starts scripts in order, with modules mounted and server steps. it is saved as chains/<name>.json in the game folder." +
            (entry ? " it starts with " + entry.path.split(".").pop() + "." : ""),
        check: (text) =>
            !text
                ? "give it a name"
                : !/^[A-Za-z0-9_.-]+$/.test(text)
                  ? "use letters, digits, _ - and . only"
                  : state.scripts.some((s) => s.ref === "chain:" + text)
                    ? "there is already a chain " + text
                    : null,
    });

    if (!name) return null;

    const c = { title: name.trim(), entry: { script: entry ? entry.ref : "file:" } };

    if (entry?.path && entry.ref.startsWith("dump:")) c.entry.path = entry.path;

    await api.post("chains/" + encodeURIComponent(name.trim()), { game: state.game, chain: c });

    return name.trim();
}