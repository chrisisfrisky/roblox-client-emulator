import { api, el, btn, action, state, go } from "./core.js";
import { refreshGame } from "./app.js";

export function quickRun() {
    let bytes = null;
    const hint = "paste a script here, or drop a file on this box";

    const source = el("textarea.mono", {
        rows: 12,
        spellcheck: "false",
        "aria-label": "script source",
        placeholder: hint,
    });

    const name = el("input", {
        "aria-label": "script name",
        placeholder: "name (optional)",
        spellcheck: "false",
        autocomplete: "off",
    });

    const executor = el("input", { type: "checkbox" });

    const take = async (file) => {
        if (!file) return;

        name.value = file.name;

        if (file.name.toLowerCase().endsWith(".bin")) {
            bytes = file;
            source.value = "";
            source.placeholder = file.name + " is loaded (bytecode, " + (file.size / 1024).toFixed(1) + " KB)";
        } else {
            bytes = null;
            source.value = await file.text();
            source.placeholder = hint;
        }
    };

    const picker = el("input", {
        type: "file",
        accept: ".lua,.luau,.txt,.bin",
        hidden: true,
        onchange: async () => {
            await take(picker.files[0]);
            picker.value = "";
        },
    });

    source.addEventListener("input", () => {
        bytes = null;
        source.placeholder = hint;
    });

    const save = async () => {
        const body = { name: name.value };

        if (bytes) body.base64 = await base64(bytes);
        else body.source = source.value;

        const { ref } = await api.post("scripts/add", body);
        await refreshGame();

        return ref;
    };

    const run = action(
        "run",
        async () => {
            const script = await save();
            const { id } = await api.post("runs", { game: state.game, script, executor: executor.checked });
            go(state.game, "run", id);
        },
        "save it to scripts and run it (ctrl+enter)",
        "primary",
    );

    source.addEventListener("keydown", (e) => {
        if (e.key === "Enter" && (e.ctrlKey || e.metaKey)) {
            e.preventDefault();
            run.click();
        }
    });

    return el(
        "div.section.quick",
        {
            ondragover: (e) => e.preventDefault(),
            ondrop: (e) => {
                e.preventDefault();
                take(e.dataTransfer.files[0]);
            },
        },
        source,
        el(
            "div.quick-row",
            {},
            btn("open file…", () => picker.click(), "a .lua, .luau, .txt or .bin file", "small"),
            picker,
            name,
            el("label", { title: "loadstring, request, getgenv and files" }, executor, "executor globals"),
            el("span.grow"),
            action(
                "set up first",
                async () => go(state.game, "script", await save()),
                "save it and pick settings before running",
            ),
            run,
        ),
    );
}

function base64(file) {
    return new Promise((done, failed) => {
        const reader = new FileReader();
        reader.onload = () => done(reader.result.slice(reader.result.indexOf(",") + 1));
        reader.onerror = () => failed(reader.error);
        reader.readAsDataURL(file);
    });
}