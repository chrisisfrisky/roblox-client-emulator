import {
    HIDE,
    api,
    el,
    btn,
    action,
    state,
    href,
    go,
    select,
    clip,
    where,
    describe,
    eventTone,
    put,
    plural,
    lastPart,
    toast,
    caret,
    segmented,
} from "./core.js";

import { tryChange, requestTry } from "./try.js";
import { openHelp } from "./help.js";
import { confirmBox } from "./dialog.js";

let stripRun = null;

export function eventTable(run, events, selected) {
    const table = el("table.trace");
    for (const e of events) table.append(eventRow(run, e, selected));

    return table;
}

function eventRow(run, e, selected) {
    return el(
        "tr" + (selected === e.seq ? ".sel" : ""),
        {
            "data-seq": e.seq,
            onclick: (ev) => {
                ev.currentTarget
                    .closest("table")
                    ?.querySelectorAll("tr.sel")
                    .forEach((x) => x.classList.remove("sel"));

                ev.currentTarget.classList.add("sel");
                select("event:" + run.id + ":" + e.seq, { run: run.id, seq: e.seq });
            },
        },
        el("td.seq", {}, String(e.seq)),
        el("td.time", {}, (e.t ?? 0).toFixed(2)),
        el("td.what", { class: eventTone(e) }, clip(describe(e), 300)),
        el("td.count"),
        el("td.where", { title: e.site || "", "data-site": e.site, "data-ln": e.ln }, where(e.site, e.ln)),
    );
}

const SHOW = [
    ["all", "all", ""],
    ["call", "calls", "kind:call"],
    ["read", "reads", "kind:read"],
    ["send", "sent", "kind:send"],
    ["server", "received", "kind:server"],
    ["check", "checks", "kind:check"],
    ["error", "errors", "is:error"],
    ["output", "output", "kind:print kind:warn kind:engine"],
];

const QUERY_HELP =
    'kind:call api:buffer.* target:Players.* th:1 t:0..5 seq:100..200 site:<chunk>|14|* "text"   * wildcard, -field: excludes';

async function trace(body, run, query, w) {
    const showing = SHOW.find(([key]) => key === (query.show || "all")) || SHOW[0];
    const find = query.find || "";
    const advanced = query.q || "";
    const parts = [showing[2], find ? '"' + find.replace(/"/g, "") + '"' : "", advanced].filter(Boolean).join(" ");
    const effective = /(^|\s)kind:/.test(parts) ? parts : (parts + HIDE + (run.config.trace ? " -is:echo" : "")).trim();
    const wanted = query.seq ? Number(query.seq) : null;
    const nav = (change) => w.go("trace", { show: query.show, find, q: advanced, ...change });

    const seg = segmented(
        "show",
        SHOW.map(([key, label]) => [key, label]),
        showing[0],
        (key) => nav({ show: key === "all" ? undefined : key, seq: undefined }),
    );

    const search = el("input.search", {
        "aria-label": "search the timeline",
        placeholder: "search, then enter  ( / )",
        value: find,
        spellcheck: "false",
    });

    search.addEventListener("keydown", (e) => {
        e.stopPropagation();

        if (e.key === "Enter") nav({ find: search.value.trim() || undefined, seq: undefined });
        if (e.key === "Escape") search.blur();
    });

    const queryBox = el("input.query", {
        "aria-label": "advanced filter",
        value: advanced,
        placeholder: "advanced filter, e.g. kind:call api:buffer.* t:0..5  (enter to apply)",
        title: QUERY_HELP,
        spellcheck: "false",
    });

    queryBox.addEventListener("keydown", (e) => {
        e.stopPropagation();

        if (e.key === "Enter") nav({ q: queryBox.value.trim() || undefined, seq: undefined });
    });

    queryBox.hidden = !advanced && localStorage.getItem("v2-query") !== "on";

    const queryBtn = btn(
        "advanced",
        () => {
            queryBox.hidden = !queryBox.hidden;
            queryBox.classList.toggle("drop", !queryBox.hidden);
            localStorage.setItem("v2-query", queryBox.hidden ? "off" : "on");
            queryBtn.classList.toggle("on", !queryBox.hidden);

            if (!queryBox.hidden) queryBox.focus();
        },
        QUERY_HELP,
        "small" + (queryBox.hidden ? "" : " on"),
    );

    const counter = el("span.dim.small.num");
    const strip = el("div.strip");
    const scale = el("div.strip-scale");
    const table = el("table.trace");
    const more = el("div.empty");
    const fold = localStorage.getItem("v2-fold") !== "off";

    const foldBox = el(
        "label.toggle",
        { title: "fold repeated events into one row" },
        el("input", {
            type: "checkbox",
            checked: fold,
            onchange: (e) => {
                localStorage.setItem("v2-fold", e.target.checked ? "on" : "off");
                nav({ n: Date.now() % 1000 });
            },
        }),
        "fold repeats",
    );

    queryBtn.setAttribute("aria-expanded", queryBox.hidden ? "false" : "true");

    queryBtn.addEventListener("click", () =>
        queryBtn.setAttribute("aria-expanded", queryBox.hidden ? "false" : "true"),
    );

    const queryRow = el(
        "div.query-row",
        {},
        queryBox,
        btn("syntax", () => openHelp("query"), "what the advanced filter understands", "quiet small"),
    );

    queryRow.hidden = queryBox.hidden;
    new MutationObserver(() => (queryRow.hidden = queryBox.hidden)).observe(queryBox, { attributes: true });

    table.tabIndex = 0;
    table.setAttribute("aria-label", "events. j and k or the arrow keys move between them");

    put(
        body,
        el(
            "div.toolbar",
            {},
            seg,
            search,
            queryBtn,
            find || advanced || query.show ? btn("clear filters", () => w.go("trace"), "", "quiet small") : null,
            el("span.grow"),
            foldBox,
            counter,
        ),
        queryRow,
        strip,
        scale,
        table,
        more,
    );

    let after = 0;
    let loading = false;
    let done = false;
    let lastKey = null;
    let loadedOnce = false;
    let lastRow = null;
    let repeat = 1;
    let live = null;
    const keyOf = (e) => [e.k, e.api, e.target, e.site, e.line].join("\u0001");

    const load = async (limit = 300) => {
        if (loading || done) return;

        loading = true;

        try {
            const data = await api.get("runs/" + run.id + "/events", { q: effective, after, limit });
            counter.textContent = plural(data.total, "event");

            for (const e of data.events) {
                after = e.seq;

                if (fold && keyOf(e) === lastKey && e.seq !== wanted) {
                    repeat++;
                    lastRow.querySelector(".count").textContent = "×" + repeat;

                    continue;
                }

                lastKey = keyOf(e);
                repeat = 1;
                lastRow = eventRow(run, e, wanted);

                if (run.running && loadedOnce) lastRow.classList.add("arrive");

                table.append(lastRow);
            }

            if (!data.next) {
                done = !run.running;
                more.textContent = run.running ? "" : table.children.length ? "" : "nothing matches";
                more.hidden = !more.textContent;
            }
        } catch (problem) {
            toast(problem);
            done = true;
            clearInterval(live);
        }

        loading = false;
        loadedOnce = true;
    };

    api.get("runs/" + run.id + "/density", { q: effective, buckets: 180 })
        .then((d) => {
            if (!d.buckets?.length) return;

            const bySeq = d.by === "seq";
            const peak = Math.max(1, ...d.buckets.map((b) => b.n));
            strip.classList.toggle("grow", stripRun !== run.id);
            stripRun = run.id;

            put(
                strip,
                d.buckets.map((b, i) => {
                    const at = d.start + (i * (d.end - d.start)) / d.buckets.length;

                    const bar = el("div", {
                        class: b.error ? "has-error" : b.send ? "has-send" : b.call ? "has-call" : "",
                        title: (bySeq ? "#" + Math.round(at) : at.toFixed(2) + " s") + "  " + plural(b.n, "event"),
                    });

                    bar.style.height = b.n ? Math.max(10, (Math.log(1 + b.n) / Math.log(1 + peak)) * 100) + "%" : "1px";

                    bar.onclick = async () => {
                        const found = await api.get("runs/" + run.id + "/events", {
                            q: (
                                effective + (bySeq ? " seq:" + Math.floor(at) + ".." : " t:" + at.toFixed(4) + "..")
                            ).trim(),
                            limit: 1,
                        });

                        if (found.events[0]) nav({ seq: found.events[0].seq });
                    };

                    return bar;
                }),
            );

            put(
                scale,
                el("span", {}, bySeq ? "#" + d.start : d.start.toFixed(2) + " s"),
                el(
                    "span.legend",
                    {},
                    el("span", {}, el("i.has-error"), "errors"),
                    el("span", {}, el("i.has-send"), "network"),
                    el("span", {}, el("i.has-call"), "engine calls"),
                ),
                el("span", {}, bySeq ? "#" + d.end : d.end.toFixed(2) + " s"),
            );
        })
        .catch(() => {});

    if (wanted) {
        const before = await api.get("runs/" + run.id + "/events", {
            q: (effective + " seq:.." + (wanted - 1)).trim(),
            after: Math.max(0, wanted - 40),
            limit: 40,
        });

        after = before.events.length ? before.events[0].seq - 1 : wanted - 1;
    }

    await load();
    while (wanted && after < wanted && !done) await load();
    const row = wanted && table.querySelector('tr[data-seq="' + wanted + '"]');

    if (row) {
        row.scrollIntoView({ block: "center" });
        select("event:" + run.id + ":" + wanted, { run: run.id, seq: wanted });
    }

    const scroller = body.closest("main");

    const onScroll = () => {
        if (scroller.scrollTop + scroller.clientHeight > scroller.scrollHeight - 500) load();
    };

    scroller.addEventListener("scroll", onScroll);

    live = run.running
        ? setInterval(() => {
              done = false;
              load();
          }, 1000)
        : null;

    const keys = (e) => {
        if (e.target.closest?.("input, textarea, select") || e.ctrlKey || e.metaKey) return;

        if (e.key === "/") {
            e.preventDefault();
            search.focus();
        } else if (
            e.key === "j" ||
            e.key === "k" ||
            ((e.key === "ArrowDown" || e.key === "ArrowUp") && table.contains(document.activeElement))
        ) {
            const rows = [...table.querySelectorAll("tr")];
            const at = rows.findIndex((x) => x.classList.contains("sel"));

            const next =
                rows[Math.min(rows.length - 1, Math.max(0, at + (e.key === "j" || e.key === "ArrowDown" ? 1 : -1)))];

            if (next) {
                e.preventDefault();
                next.click();
                next.scrollIntoView({ block: "nearest" });
            }
        }
    };

    document.addEventListener("keydown", keys);

    return () => {
        scroller.removeEventListener("scroll", onScroll);
        document.removeEventListener("keydown", keys);
        clearInterval(live);
    };
}

function searchTable(body, total, columns, rowsOf, extra) {
    const search = el("input.search", { "aria-label": "filter", placeholder: "filter", spellcheck: "false" });
    search.addEventListener("keydown", (e) => e.stopPropagation());
    const table = el("table.t");
    const count = el("span.dim.small.num");

    const fill = () => {
        const text = search.value.toLowerCase();
        const rows = rowsOf(text);
        const none = el("tr", {}, el("td.faint", { colspan: columns.length }, text ? "no match" : "none"));

        put(
            table,
            el(
                "tr",
                {},
                columns.map((h) => el("th", {}, h)),
            ),
            rows.length
                ? rows.slice(0, 1500).map(([cells, onclick]) => el("tr" + (onclick ? ".link" : ""), { onclick }, cells))
                : none,
        );

        count.textContent = rows.length + (total > rows.length && !text ? " of " + total : "");
    };

    search.addEventListener("input", fill);

    put(body, el("div.toolbar", {}, search, extra, el("span.grow"), count), el("div.panel", {}, table));

    fill();
}

function jump(w, label, query) {
    return el("a.mono.small", { href: w.href("trace", query), onclick: (e) => e.stopPropagation() }, label);
}

function needs(body, run, what, setting, label, w) {
    put(
        body,
        el(
            "div.panel",
            {},
            el(
                "div.outcome",
                {},
                el(
                    "div.grow",
                    {},
                    el("div.headline", {}, what + " not recorded"),
                    el(
                        "p.dim",
                        {},
                        "this run was made with " + what + " off. " + label + " makes a new run with it on.",
                    ),
                ),
            ),
            el(
                "div.rows",
                {},
                el(
                    "div.r",
                    {},
                    el("div.what"),
                    action(
                        label,
                        async () =>
                            w.openRun(await tryChange(run, { settings: { [setting]: true } }, "record " + what)),
                        "",
                        "primary small",
                    ),
                ),
            ),
        ),
    );
}

async function surface(body, run, _q, w) {
    if (!run.config.trace) return needs(body, run, "engine calls", "trace", "record and run", w);

    const data = await api.get("runs/" + run.id + "/surface");

    const SOURCE = {
        emulator: ["emulator", "dim"],
        settings: ["your settings", "accent"],
        invented: ["made up", "warn"],
    };

    searchTable(body, data.total, ["asked", "answer", "times", "source", "compared", "where", ""], (text) =>
        data.questions
            .filter(
                (q) =>
                    !text ||
                    q.asked.toLowerCase().includes(text) ||
                    q.answers.some(([a]) => a.toLowerCase().includes(text)),
            )
            .map((q) => [
                [
                    el("td.text.mono.small", { title: q.asked }, clip(q.asked, 120)),
                    el(
                        "td.text.mono.small",
                        {},
                        q.answers.map(([a, n]) => clip(a, 70) + (q.distinct > 1 ? " ×" + n : "")).join(" | ") +
                            (q.distinct > 5 ? " …" : ""),
                    ),
                    el("td.tight.dim.num", {}, q.n),
                    el(
                        "td.tight",
                        { class: (SOURCE[q.source] || [q.source, "dim"])[1] },
                        (SOURCE[q.source] || [q.source])[0],
                    ),
                    el("td.tight", { class: q.compared ? "" : "faint" }, q.compared ? "yes" : "no"),
                    el(
                        "td.tight.dim",
                        { "data-site": q.site, "data-ln": q.ln, title: q.site || "" },
                        where(q.site, q.ln),
                    ),
                    el("td.tight", {}, jump(w, "#" + q.first, { seq: q.first })),
                ],
                () =>
                    select("value:" + q.asked.slice(0, 370), {
                        text: q.asked + "\n= " + q.answers.map(([a]) => a).join(" | "),
                    }),
            ]),
    );
}

async function eventsOf(run, kind) {
    const { events } = await api.get("runs/" + run.id + "/events", { q: "kind:" + kind, limit: 1000 });
    return events;
}

function captured(title, events, none, head) {
    return el(
        "div.panel",
        {},
        el("div.ph2", {}, el("h2", {}, title, el("span.n", {}, String(events.length || "")))),
        events.length
            ? el(
                  "div.rows.compact",
                  {},
                  events.map((e) =>
                      el(
                          "details.capture",
                          {},
                          el(
                              "summary.r",
                              {},
                              el("span.faint.mono.small.num", {}, (e.t ?? 0).toFixed(2) + "s"),
                              head(e),
                          ),
                          e.headers ? el("pre.wrap.small.dim", {}, "headers: " + e.headers) : null,
                          e.request ? el("pre.wrap.small.dim", {}, "sent: " + e.request) : null,
                          el("pre.wrap.small", {}, e.body || "(empty)"),
                          e.size > (e.body || "").length
                              ? el("div.dim.small", {}, "first part of " + e.size + " bytes")
                              : null,
                      ),
                  ),
              )
            : el("div.pb.empty", {}, none),
    );
}

async function network(body, run, _q, w) {
    const { remotes, listens } = run.result.network;
    const calls = await eventsOf(run, "http");

    put(
        body,
        captured("http requests", calls, "no requests (made only with executor globals)", (e) => [
            el("span.tight.send", {}, e.api),
            el("span.mono.small.grow.wrap", {}, e.target),
            el("span.small.num", { class: e.status < 400 ? "" : "bad" }, String(e.status)),
            el("span.small.dim", {}, e.source),
            el("span.small.dim.num", {}, e.size + " B"),
        ]),
        el(
            "div.panel",
            {},
            el("div.ph2", {}, el("h2", {}, "sent", el("span.n", {}, String(remotes.length || "")))),
            remotes.length
                ? el(
                      "table.t",
                      {},
                      el(
                          "tr",
                          {},
                          ["method", "remote", "times", "first", "interval", "packed", "example"].map((h) =>
                              el("th", {}, h),
                          ),
                      ),
                      remotes.map((x) =>
                          el(
                              "tr.link",
                              { onclick: () => w.go("trace", { show: "send", find: lastPart(x.target) }) },
                              el("td.tight.send", {}, x.method),
                              el("td.mono.small", {}, x.target),
                              el("td.tight.num", {}, x.count),
                              el("td.tight.dim.num", {}, x.first.toFixed(2) + " s"),
                              el("td.tight.dim.num", {}, x.every == null ? "" : x.every.toFixed(2) + " s"),
                              el("td.tight", { class: x.encrypted ? "warn" : "faint" }, x.encrypted ? "likely" : "no"),
                              el("td.text.mono.small.dim", {}, clip(x.samples[0]?.args || "", 160)),
                          ),
                      ),
                  )
                : el("div.pb.empty", {}, "nothing sent"),
        ),
        el(
            "div.panel",
            {},
            el(
                "div.ph2",
                {},
                el("h2.grow", {}, "listens to", el("span.n", {}, String(listens.length || ""))),
                listens.some((l) => /OnClientEvent/.test(l.what))
                    ? btn(
                          "fire one",
                          () => {
                              requestTry({ form: "fire" });
                              w.tab("summary");
                          },
                          "",
                          "small",
                      )
                    : null,
            ),
            listens.length
                ? el(
                      "div.rows.compact",
                      {},
                      listens.map((l) =>
                          el(
                              "div.r",
                              {},
                              el("span.faint.mono.small.num", {}, l.t.toFixed(2) + "s"),
                              el("span.mono.small.grow", {}, l.what),
                          ),
                      ),
                  )
                : el("div.pb.empty", {}, "nothing"),
        ),
    );
}

async function checks(body, run, _q, w) {
    if (!run.config.checks) return needs(body, run, "comparisons", "checks", "record and run", w);

    const list = run.result.checks;

    const force = (c, value) =>
        action(
            String(value),
            async () =>
                w.openRun(
                    await tryChange(
                        run,
                        { force: { [c.site]: value } },
                        "force " + where(c.site, c.line) + " " + value,
                    ),
                ),
            "run again with this check forced " + value,
            "small",
        );

    put(
        body,
        el(
            "div.panel",
            {},
            list.length
                ? el(
                      "table.t",
                      {},
                      el(
                          "tr",
                          {},
                          ["", "compared", "result", "times", "where", "force"].map((h) => el("th", {}, h)),
                      ),
                      list
                          .slice(0, 500)
                          .map((c) =>
                              el(
                                  "tr.link",
                                  { onclick: () => select("site:" + c.site, { text: c.a + " " + c.op + " " + c.b }) },
                                  el(
                                      "td.tight",
                                      {},
                                      c.level === 2
                                          ? el("span.tag.warn", { title: "against your game, place or player" }, "game")
                                          : null,
                                  ),
                                  el(
                                      "td.text.mono.small",
                                      {},
                                      clip(c.a, 80),
                                      " ",
                                      el("span.dim", {}, c.op),
                                      " ",
                                      clip(c.b, 80),
                                  ),
                                  el(
                                      "td.tight.mono.small",
                                      { class: c.r === true ? "ok" : c.r === false ? "bad" : "dim" },
                                      String(c.r),
                                      c.forced ? el("span.faint", {}, " forced") : null,
                                  ),
                                  el("td.tight.dim.num", {}, c.n > 1 ? "×" + c.n : ""),
                                  el("td.tight.dim", { "data-site": c.site, "data-ln": c.line }, where(c.site, c.line)),
                                  el("td.tight", {}, el("div.btns.nowrap-btns", {}, force(c, true), force(c, false))),
                              ),
                          ),
                  )
                : el("div.pb.empty", {}, "no comparisons"),
        ),
        run.result.caught.length
            ? el(
                  "details.panel",
                  {},
                  el(
                      "summary.ph2",
                      {},
                      caret(),
                      el("h2", {}, "caught errors", el("span.n", {}, String(run.result.caught.length))),
                  ),
                  el(
                      "div.rows.compact",
                      {},
                      run.result.caught.map((c) => el("div.r.mono.small.dim.wrap", {}, c.text)),
                  ),
              )
            : null,
    );
}

async function story(body, run, _q, w) {
    const data = await api.get("runs/" + run.id + "/story");

    if (!data.phases?.length) return put(body, el("div.empty", {}, "no events"));

    put(
        body,
        data.phases.map((p, i) => {
            const d = el("details.panel", { "data-key": "phase" + i });

            d.append(
                el(
                    "summary.ph2",
                    {},
                    caret(),
                    el("span.faint.mono.small.num", {}, (p.t0 ?? 0).toFixed(2) + "s"),
                    el(
                        "h2",
                        { class: p.kind === "error" ? "bad" : p.kind === "send" || p.kind === "server" ? "send" : "" },
                        p.title,
                    ),
                    el(
                        "span.dim.small.nowrap.grow",
                        {},
                        p.top
                            .slice(0, 5)
                            .map(([n, c]) => n + (c > 1 ? " ×" + c : ""))
                            .join(", "),
                    ),
                    el("span.faint.small.num", {}, plural(p.events, "event")),
                ),
            );

            d.addEventListener("toggle", async () => {
                if (!d.open || d.dataset.loaded) return;

                d.dataset.loaded = "1";

                const { events, next } = await api.get("runs/" + run.id + "/events", {
                    q: "seq:" + p.from + ".." + p.to + " -kind:time -kind:count",
                    limit: 60,
                });

                d.append(eventTable(run, events));

                if (next)
                    d.append(
                        el(
                            "div.pb",
                            {},
                            jump(w, "all " + p.events + " in the timeline", { q: "seq:" + p.from + ".." + p.to }),
                        ),
                    );
            });

            return d;
        }),
    );
}

async function strings(body, run, _q, w) {
    const data = await api.get("runs/" + run.id + "/strings");

    searchTable(body, data.total, ["text", "length", "times", "passed to", ""], (text) =>
        data.strings
            .filter((x) => !text || x.text.toLowerCase().includes(text))
            .map((x) => [
                [
                    el("td.text.mono.small", { title: x.text }, JSON.stringify(clip(x.text, 160))),
                    el("td.tight.dim.num", {}, x.length),
                    el("td.tight.dim.num", {}, x.n),
                    el("td.dim.small", {}, x.apis.join(", ")),
                    el("td.tight", {}, jump(w, "#" + x.first, { seq: x.first })),
                ],
                () => select("string:" + x.text.slice(0, 370), { text: x.text }),
            ]),
    );
}

async function objects(body, run, _q, w) {
    const data = await api.get("runs/" + run.id + "/objects");

    searchTable(body, data.total, ["object", "events", "what it did", ""], (text) =>
        data.objects
            .filter((x) => !text || x.path.toLowerCase().includes(text))
            .map((x) => [
                [
                    el("td.text.mono.small", {}, x.path),
                    el("td.tight.dim.num", {}, x.n),
                    el("td.text.dim.small", {}, x.what.map(([a, n]) => a + (n > 1 ? " ×" + n : "")).join(", ")),
                    el("td.tight", {}, jump(w, "#" + x.first, { seq: x.first })),
                ],
                () => w.go("trace", { q: "target:" + (/\s/.test(x.path) ? '"' + x.path + '"' : x.path) }),
            ]),
    );
}

async function threads(body, run, _q, w) {
    const data = await api.get("runs/" + run.id + "/threads");
    const total = Math.max(1, ...data.threads.map((t) => t.to));

    put(
        body,
        el(
            "div.panel",
            {},
            el(
                "table.t",
                {},
                el(
                    "tr",
                    {},
                    ["thread", "active", "events", "state", "last"].map((h) => el("th", {}, h)),
                ),
                data.threads.map((t) => {
                    const tone = t.state === "died" ? "bad" : t.state.startsWith("waits") ? "warn" : "";
                    const bar = el("div.lane-bar" + (tone ? "." + tone : ""));
                    bar.style.marginLeft = (100 * (t.from - 1)) / total + "%";
                    bar.style.width = Math.max(0.5, (100 * (t.to - t.from + 1)) / total) + "%";
                    const lane = el("td", {}, el("div.lane", {}, bar));
                    lane.style.width = "32%";

                    return el(
                        "tr.link",
                        { onclick: () => w.go("trace", { q: "th:" + t.th }) },
                        el("td.tight.mono", {}, "#" + t.th),
                        lane,
                        el("td.tight.dim.num", {}, t.events),
                        el("td.tight", { class: tone || "dim" }, t.state),
                        el("td.text.dim.small", {}, clip(t.last, 120)),
                    );
                }),
            ),
        ),
    );
}

async function profile(body, run, _q, w) {
    if (!run.config.profile) return needs(body, run, "profile", "profile", "profile and run", w);

    const data = await api.get("runs/" + run.id + "/profile");

    if (!data.protos?.length) return put(body, el("div.empty", {}, data.note || "no profile written"));

    put(
        body,
        el(
            "div.panel",
            {},
            el("div.ph2", {}, el("h2", {}, "hottest functions")),
            el(
                "div.rows",
                {},
                data.protos.slice(0, 20).map((p, i) => {
                    const share = el("div.lane-bar");
                    share.style.width = Math.max(0.5, 100 * p.share) + "%";

                    return el(
                        "details",
                        { "data-key": "proto" + i },
                        el(
                            "summary.r",
                            {},
                            caret(),
                            el("span.mono.num", {}, (100 * p.share).toFixed(1) + "%"),
                            el(
                                "div.what",
                                {},
                                el(
                                    "div",
                                    {},
                                    p.name || "function " + p.proto.split("|").pop(),
                                    el("span.faint.small", {}, "  line " + p.line + " · " + p.steps + " instructions"),
                                ),
                                el("div.lane", {}, share),
                            ),
                        ),
                        el(
                            "table.t",
                            {},
                            el(
                                "tr",
                                {},
                                ["pc", "times", "op", "line"].map((h) => el("th", {}, h)),
                            ),
                            p.hot.map((h) =>
                                el(
                                    "tr",
                                    {},
                                    el("td.mono.small", {}, h.pc),
                                    el("td.dim.num", {}, h.n),
                                    el("td.mono.small", {}, h.op),
                                    el("td.dim.num", {}, h.line),
                                ),
                            ),
                        ),
                    );
                }),
            ),
        ),
        el(
            "div.panel",
            {},
            el("div.ph2", {}, el("h2", {}, "decoding signs")),
            el(
                "div.pb",
                {},
                el("h3", {}, "calls"),
                data.decode.length
                    ? el("div.mono.small", {}, data.decode.map(([a, n]) => a + " ×" + n).join(",  "))
                    : el("div.faint", {}, "none"),
                el("h3", { class: "section" }, "buffer sizes"),
                data.buffer_sizes.length
                    ? el(
                          "div.mono.small",
                          {},
                          data.buffer_sizes.map(([size, n]) => size + " B" + (n > 1 ? " ×" + n : "")).join(",  "),
                      )
                    : el("div.faint", {}, "none"),
            ),
        ),
        el(
            "details.panel",
            {},
            el("summary.ph2", {}, caret(), el("h2", {}, "library calls", el("span.n", {}, String(data.calls.length)))),
            el(
                "div.rows.compact",
                {},
                data.calls.map(([a, n]) => el("div.r.mono.small", {}, el("span.dim.num", {}, "×" + n), a)),
            ),
        ),
    );

    const sec = body.querySelector("h3.section");

    if (sec) sec.style.marginTop = "14px";
}

async function executor(body, run) {
    const [chunks, files, saved] = await Promise.all([
        eventsOf(run, "chunk"),
        eventsOf(run, "file"),
        api.get("saved_files", { game: run.config.game }),
    ]);

    const named = (e) => [el("span.mono.small.grow.wrap", {}, e.target), el("span.small.dim.num", {}, e.size + " B")];

    const kept = el("div.kept");

    const showKept = (data) =>
        put(
            kept,
            el(
                "div.panel",
                {},
                el(
                    "div.ph2",
                    {},
                    el("h2.grow", {}, "kept files", el("span.n", {}, String(data.files.length || ""))),
                    data.files.length
                        ? action(
                              "delete all",
                              async () => {
                                  const yes = await confirmBox(
                                      "delete the kept files?",
                                      "every file in " + data.folder + " is deleted.",
                                      { ok: "delete files" },
                                  );

                                  if (yes) showKept(await api.post("saved_files/clear", { game: run.config.game }));
                              },
                              "later runs start without them",
                              "small danger",
                          )
                        : null,
                ),
                el("div.pb.dim.small", {}, data.folder + ", filled by runs with keep written files on"),
                data.files.map((f) =>
                    el(
                        "details.capture",
                        {},
                        el(
                            "summary.r",
                            {},
                            el("span.mono.small.grow", {}, f.name),
                            el("span.small.dim", {}, f.size + " B"),
                        ),
                        el("pre.wrap.small", {}, f.text || "(empty)"),
                    ),
                ),
            ),
        );

    put(
        body,
        captured("loaded code", chunks, "nothing loaded with loadstring", named),
        captured("written files", files, "nothing written", named),
        kept,
    );

    showKept(saved);
}

async function output(body, run) {
    const r = run.result;

    put(
        body,
        el(
            "div.panel",
            {},
            el("div.ph2", {}, el("h2", {}, "errors", el("span.n", {}, String(r.errors.length || "")))),
            r.errors.length
                ? el(
                      "div.rows.compact",
                      {},
                      r.errors.map((e) =>
                          el(
                              "div.r",
                              {},
                              el("span.faint.mono.small.num", {}, e.t.toFixed(2) + "s"),
                              el("span.wrap.bad.mono.small.grow", {}, e.text),
                          ),
                      ),
                  )
                : el("div.pb.empty", {}, "none"),
        ),
        el(
            "div.panel",
            {},
            el("div.ph2", {}, el("h2", {}, "printed", el("span.n", {}, String(r.output.length || "")))),
            r.output.length
                ? el(
                      "div.rows.compact",
                      {},
                      r.output.map((o) =>
                          el(
                              "div.r",
                              {},
                              el("span.faint.mono.small.num", {}, o.t.toFixed(2) + "s"),
                              o.kind === "warn" ? el("span.tag.warn", {}, "warn") : null,
                              el("span.wrap.mono.small.grow", {}, o.text),
                          ),
                      ),
                  )
                : el("div.pb.empty", {}, "nothing"),
        ),
        el(
            "div.panel",
            {},
            el("div.ph2", {}, el("h2", {}, "caught", el("span.n", {}, String(r.caught.length || "")))),
            r.caught.length
                ? el(
                      "div.rows.compact",
                      {},
                      r.caught.map((c) => el("div.r.wrap.dim.mono.small", {}, c.text)),
                  )
                : el("div.pb.empty", {}, "none"),
        ),
    );
}

async function raw(body, run) {
    const { lines, total } = await api.get("runs/" + run.id + "/log");
    const search = el("input.search", { "aria-label": "filter the log", placeholder: "filter", spellcheck: "false" });
    search.addEventListener("keydown", (e) => e.stopPropagation());
    const pre = el("pre.wrap");
    const box = el("div.panel", {}, el("div.pb", {}, pre));

    const fill = () => {
        const text = search.value.toLowerCase();
        pre.textContent = lines.filter((l) => !text || l.toLowerCase().includes(text)).join("\n");
    };

    search.addEventListener("input", fill);

    put(
        body,
        el(
            "div.toolbar",
            {},
            search,
            el("span.grow"),
            el(
                "span.dim.small.num",
                {},
                total > lines.length
                    ? "last " + lines.length + " of " + total + " lines"
                    : plural(lines.length, "line"),
            ),
        ),
        box,
    );

    fill();
}

export const VIEWS = {
    trace,
    surface,
    network,
    executor,
    checks,
    output,
    story,
    strings,
    objects,
    threads,
    profile,
    raw,
};