import { el, btn, iconBtn, put } from "./core.js";

let count = 0;

export function modal(title, body, { actions = [], wide = false, onclose, sub } = {}) {
    const back = document.activeElement;
    const id = "dialog-" + ++count;

    const box = el(
        "div.dialog" + (wide ? ".wide" : ""),
        { role: "dialog", "aria-modal": "true", "aria-labelledby": id, tabindex: "-1" },
        el(
            "div.dialog-head",
            {},
            el("div.grow", {}, el("h2", { id }, title), sub ? el("div.dim.small", {}, sub) : null),
            iconBtn("close", "close (esc)", () => close()),
        ),
        el("div.dialog-body", {}, body),
        actions.length ? el("div.dialog-foot", {}, actions) : null,
    );

    const shade = el(
        "div.shade",
        {
            onmousedown: (e) => {
                if (e.target === shade) close();
            },
        },
        box,
    );

    let closed = false;

    const close = (value) => {
        if (closed) return;

        closed = true;
        shade.classList.add("closing");
        setTimeout(() => shade.remove(), 240);

        if (back?.isConnected && !document.querySelector(".shade:not(.closing)")) back.focus({ preventScroll: true });

        onclose?.(value);
    };

    box.addEventListener("keydown", (e) => {
        if (e.key === "Escape") {
            e.preventDefault();
            close();
        } else if (e.key === "Tab") {
            const stops = [
                ...box.querySelectorAll(
                    "button:not(:disabled), [href], input:not(:disabled), select, textarea, [tabindex]:not([tabindex='-1'])",
                ),
            ].filter((n) => n.offsetParent !== null);

            if (!stops.length) return;

            const first = stops[0];
            const last = stops[stops.length - 1];

            if (e.shiftKey && document.activeElement === first) {
                e.preventDefault();
                last.focus();
            } else if (!e.shiftKey && document.activeElement === last) {
                e.preventDefault();
                first.focus();
            }
        }

        e.stopPropagation();
    });

    document.body.append(shade);

    const start =
        box.querySelector("[autofocus]") ||
        box.querySelector(".dialog-body input:not([type=checkbox]), .dialog-body textarea") ||
        box.querySelector(".dialog-foot .primary") ||
        box;

    start.focus({ preventScroll: true });

    return { box, close, body: box.querySelector(".dialog-body") };
}

export function confirmBox(title, text, { ok = "delete", danger = true } = {}) {
    return new Promise((done) => {
        let answer = false;

        const yes = btn(
            ok,
            () => {
                answer = true;
                dialog.close();
            },
            "",
            danger ? "danger solid" : "primary",
        );

        const no = btn("cancel", () => dialog.close());

        const dialog = modal(title, el("p", {}, text), {
            actions: [no, yes],
            onclose: () => done(answer),
        });

        (danger ? no : yes).focus();
    });
}

export function promptBox(title, { label, value = "", placeholder, ok = "save", hint, check } = {}) {
    return new Promise((done) => {
        let answer = null;

        const input = el("input", {
            "aria-label": label || title,
            value,
            placeholder,
            spellcheck: "false",
            autocomplete: "off",
        });

        const problem = el("div.error-line", { role: "alert" });

        const submit = () => {
            const text = input.value.trim();
            const wrong = check ? check(text) : text ? null : "type something first";

            if (wrong) {
                put(problem, wrong);
                input.setAttribute("aria-invalid", "true");
                input.focus();

                return;
            }

            answer = text;
            dialog.close();
        };

        input.addEventListener("input", () => {
            input.removeAttribute("aria-invalid");
            put(problem);
        });

        input.addEventListener("keydown", (e) => {
            if (e.key === "Enter") {
                e.preventDefault();
                submit();
            }
        });

        const dialog = modal(
            title,
            el(
                "div.form.one",
                {},
                label ? el("label", {}, label) : null,
                input,
                hint ? el("p.dim.small", {}, hint) : null,
                problem,
            ),
            {
                actions: [btn("cancel", () => dialog.close()), btn(ok, submit, "", "primary")],
                onclose: () => done(answer),
            },
        );

        input.select();
    });
}