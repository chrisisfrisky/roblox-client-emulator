import { api, el, HIDE, describe, eventTone } from "./core.js";

const EVERY = 400;
const STEP = 3;
const BAR = 2;
const HEIGHT = 44;
const SETTLE = 900;

const live = new Map();
const calm = () => matchMedia("(prefers-reduced-motion: reduce)").matches;

export function pulse(run) {
    let p = live.get(run.id);

    if (!p) {
        p = start(run);
        live.set(run.id, p);
    }

    return p.node;
}

export function settle(runId) {
    const p = live.get(runId);

    if (!p) return Promise.resolve();

    live.delete(runId);
    return p.settle();
}

function start(run) {
    const canvas = el("canvas");
    const fill = el("i");
    const count = el("b", {}, "0");
    const clock = el("span", {}, "");
    const line = el("div.pulse-last");

    const node = el(
        "div.pulse",
        {},
        canvas,
        el("div.pulse-bar", {}, fill),
        el("div.pulse-facts", {}, el("span", {}, count, " events"), clock),
        line,
    );

    const limit = Number(run.config.seconds) || 0;
    const query = (HIDE + (run.config.trace ? " -is:echo" : "")).trim();
    const samples = [];
    let total = run.events || 0;
    let shown = total;
    let seenTotal = null;
    let tickAt = performance.now();
    let scale = 1;
    let lastSeq = 0;
    let saidAt = 0;
    let busy = false;
    let away = 0;
    let ending = null;
    let colours = null;
    let coloursAt = 0;
    let frame = 0;
    const born = performance.now();

    const look = async () => {
        if (busy || ending || !node.isConnected) return;

        busy = true;

        try {
            const data = await api.get("runs/" + run.id + "/events", { q: query, limit: 1, last: 1 });
            const now = data.total ?? total;

            samples.unshift(seenTotal === null ? 0 : Math.max(0, now - seenTotal));
            samples.length = Math.min(samples.length, 1200);
            seenTotal = now;
            total = now;
            tickAt = performance.now();

            const e = data.events?.[0];

            if (e) {
                if (limit && e.t != null) {
                    fill.style.width = Math.min(100, (e.t / limit) * 100).toFixed(2) + "%";
                    clock.textContent = e.t.toFixed(1) + " / " + limit + " s game time";
                }

                if (e.seq !== lastSeq && performance.now() - saidAt > 1200) {
                    lastSeq = e.seq;
                    saidAt = performance.now();
                    say(describe(e), eventTone(e));
                }
            }
        } catch {
        } finally {
            busy = false;
        }
    };

    const say = (text, tone) => {
        const fresh = el("span" + (tone ? "." + tone : ""), {}, text);

        for (const old of line.children) {
            if (calm()) old.remove();
            else {
                old.className += " out";
                setTimeout(() => old.remove(), 440);
            }
        }

        if (!calm()) fresh.classList.add("in");

        line.append(fresh);
    };

    const colour = (now) => {
        if (!colours || now - coloursAt > 1000) {
            const css = getComputedStyle(document.documentElement);
            colours = { ink: css.getPropertyValue("--ink").trim(), faint: css.getPropertyValue("--faint").trim() };
            coloursAt = now;
        }

        return colours;
    };

    const draw = (now) => {
        const width = canvas.clientWidth;
        const ratio = devicePixelRatio || 1;

        if (canvas.width !== Math.round(width * ratio) || canvas.height !== Math.round(HEIGHT * ratio)) {
            canvas.width = Math.round(width * ratio);
            canvas.height = Math.round(HEIGHT * ratio);
        }

        const g = canvas.getContext("2d");
        g.setTransform(ratio, 0, 0, ratio, 0, 0);
        g.clearRect(0, 0, width, HEIGHT);

        const { ink, faint } = colour(now);
        const slide = calm() ? 0 : Math.min(1, (now - tickAt) / EVERY);
        const columns = Math.ceil(width / STEP) + 1;
        const fits = Math.min(samples.length, columns);
        const peak = Math.max(1, ...samples.slice(0, fits));

        const reach = calm() ? columns : columns * easeOut(Math.min(1, (now - born) / 700));
        g.fillStyle = faint;
        g.globalAlpha = 0.35;

        for (let i = fits; i < reach; i++) g.fillRect(Math.round(width - BAR - (i + slide) * STEP), HEIGHT - 1, BAR, 1);

        scale += (peak - scale) * 0.08;

        for (let i = 0; i < fits; i++) {
            const x = width - BAR - (i + slide) * STEP;
            const n = samples[i];
            let h = n ? Math.max(2, Math.round((HEIGHT - 2) * Math.sqrt(Math.min(1, n / scale)))) : 1;

            if (ending) {
                const t = (now - ending.at - (i / fits) * SETTLE * 0.5) / (SETTLE * 0.5);
                const k = 1 - easeOut(Math.min(1, Math.max(0, t)));
                h = Math.max(1, Math.round(h * k));
            }

            g.globalAlpha = 0.2 + 0.8 * (1 - i / fits);
            g.fillStyle = h > 1 ? ink : faint;
            g.fillRect(Math.round(x), HEIGHT - h, BAR, h);
        }

        g.globalAlpha = 1;

        shown = calm() ? total : shown + (total - shown) * 0.2;
        count.textContent = Math.round(Math.abs(total - shown) < 0.5 ? total : shown).toLocaleString("en-US");
    };

    const loop = (now) => {
        if (!node.isConnected) {
            away = away || now;

            if (now - away > 3000 && !ending) return stop();
        } else {
            away = 0;
            draw(now);
        }

        if (ending && now - ending.at > SETTLE) {
            stop();
            return ending.done();
        }

        frame = requestAnimationFrame(loop);
    };

    const timer = setInterval(look, EVERY);

    const stop = () => {
        clearInterval(timer);
        cancelAnimationFrame(frame);

        if (live.get(run.id)?.node === node) live.delete(run.id);
    };

    look();
    frame = requestAnimationFrame(loop);

    return {
        node,
        settle: () =>
            new Promise((done) => {
                if (calm() || !node.isConnected) {
                    stop();
                    return done();
                }

                setTimeout(() => {
                    stop();
                    done();
                }, SETTLE + 1500);

                look().finally(() => {
                    ending = { at: performance.now(), done };
                    node.classList.add("ending");
                });
            }),
    };
}

function easeOut(t) {
    return 1 - Math.pow(1 - t, 3);
}