import { el, btn } from "./core.js";

const EMPTY = {
    executor: false,
    network: false,
    persist_files: false,
    hwid: "",
    executor_name: "",
    files: {},
    mock_network: {},
};

const quiet = (input) => {
    input.addEventListener("keydown", (e) => e.stopPropagation());
    return input;
};

const field = (tag, label, value, attrs = {}) => {
    const node = quiet(el(tag, { "aria-label": label, spellcheck: "false", autocomplete: "off", ...attrs }));
    node.value = value ?? "";

    return node;
};

function list(entries, make, addLabel, addTitle) {
    const box = el("div.env-rows");
    const rows = [];
    const changed = () => box.dispatchEvent(new Event("input", { bubbles: true }));

    const add = (entry) => {
        const row = make(entry);

        const node = el(
            "div.env-row",
            {},
            row.cells,
            btn(
                "×",
                () => {
                    rows.splice(rows.indexOf(row), 1);
                    changed();
                    node.remove();
                },
                "remove this row",
                "small danger",
            ),
        );

        rows.push(row);
        box.insertBefore(node, box.lastChild);
    };

    box.append(
        el(
            "div",
            {},
            btn(
                addLabel,
                () => {
                    add(["", null]);
                    changed();
                },
                addTitle,
                "small",
            ),
        ),
    );

    for (const entry of entries) add(entry);

    return { box, read: () => Object.fromEntries(rows.map((r) => r.read()).filter(Boolean)) };
}

function fileRow([path, content]) {
    const name = field("input", "file path", path, { placeholder: "path, e.g. folder/key.json" });
    const text = field("textarea.mono", "file content", content, { rows: 2, placeholder: "content" });

    return {
        cells: [name, text],
        read: () => (name.value.trim() ? [name.value.trim(), text.value] : null),
    };
}

function mockRow([pattern, reply]) {
    const original = reply?.body;
    const shown = original === undefined || typeof original === "string" ? original : JSON.stringify(original);
    const url = field("input", "url pattern", pattern, { placeholder: "part of the url, * matches anything" });
    const status = field("input.num", "status", reply?.status ?? 200, { type: "number", title: "status code" });
    const body = field("textarea.mono", "response body", shown, { rows: 2, placeholder: "response body" });

    return {
        cells: [url, status, body],
        read: () => {
            if (!url.value.trim()) return null;

            const kept = original !== undefined && body.value === shown ? original : body.value;

            return [url.value.trim(), { status: Number(status.value) || 200, body: kept }];
        },
    };
}

export function envFields(env = {}) {
    const check = (name, value) => el("input", { "aria-label": name, type: "checkbox", checked: !!value });
    const box = (input, text, title) => el("label", { title }, input, text);

    const f = {
        executor: check("executor globals", env.executor),
        network: check("real network", env.network),
        persist_files: check("keep written files", env.persist_files),
        executor_name: field("input", "executor name", env.executor_name, { placeholder: "emulator" }),
        hwid: field("input", "hwid", env.hwid, { placeholder: "emulator" }),
    };

    const files = list(Object.entries(env.files || {}), fileRow, "+ file", "a file the executor already has");
    const mocks = list(Object.entries(env.mock_network || {}), mockRow, "+ response", "answer matching requests");

    const rows = [
        el("label", {}, "executor"),
        el(
            "div.checks",
            {},
            box(f.executor, "executor globals", "loadstring, request, getgenv and files for the first script"),
            box(f.network, "real network", "requests really leave this machine; mocked urls still answer from here"),
            box(f.persist_files, "keep written files", "writefile is saved per game and later runs start with it"),
        ),
        el("label", {}, "executor name"),
        f.executor_name,
        el("label", {}, "hwid"),
        f.hwid,
        el("label", {}, "files"),
        files.box,
        el("label", {}, "mocked urls"),
        mocks.box,
    ];

    const values = () => ({
        executor: f.executor.checked,
        network: f.network.checked,
        persist_files: f.persist_files.checked,
        executor_name: f.executor_name.value.trim(),
        hwid: f.hwid.value.trim(),
        files: files.read(),
        mock_network: mocks.read(),
    });

    const read = (base = {}) =>
        Object.fromEntries(
            Object.entries(values()).filter(([k, v]) => JSON.stringify(v) !== JSON.stringify(base[k] ?? EMPTY[k])),
        );

    return { rows, read, keys: Object.keys(EMPTY) };
}