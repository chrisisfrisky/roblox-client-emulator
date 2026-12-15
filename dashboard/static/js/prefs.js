const KEY = "rce-prefs";

export const DEFAULTS = {
    theme: "graphite",
    size: "m",
    density: "comfortable",
    motion: "system",
    font: "inter",
    links: "plain",
    view: "summary",
    side: null,
    right: null,
};

export const THEMES = [
    ["graphite", "graphite", "dark, neutral", ["#0b0b0c", "#ededee"]],
    ["terminal", "terminal", "green phosphor, all mono, scanlines", ["#040805", "#4dff88"]],
    ["blueprint", "blueprint", "drafting grid, technical type", ["#0a1f3c", "#8fd6ff"]],
    ["manuscript", "manuscript", "parchment and serif ink", ["#f3ead6", "#7a2e17"]],
    ["neon", "neon", "dark violet with glowing pink", ["#0c0614", "#ff4fd8"]],
    ["paper", "paper", "light", ["#fcfcfb", "#141414"]],
    ["contrast", "high contrast", "dark, strongest contrast", ["#000000", "#ffd166"]],
    ["contrast_light", "high contrast light", "light, strongest contrast", ["#ffffff", "#0047b3"]],
];

export const SIZES = [
    ["s", "small"],
    ["m", "normal"],
    ["l", "large"],
    ["xl", "larger"],
];

const ATTRS = ["theme", "size", "density", "motion", "font", "links"];
const listeners = new Set();
let current = load();

function load() {
    let saved = {};

    try {
        saved = JSON.parse(localStorage.getItem(KEY) || "{}") || {};
    } catch {}

    if (!saved.theme && localStorage.getItem("v2-theme")) saved.theme = localStorage.getItem("v2-theme");
    if (!THEMES.some(([k]) => k === saved.theme)) delete saved.theme;

    return { ...DEFAULTS, ...saved };
}

export function prefs() {
    return current;
}

export function pref(key) {
    return current[key];
}

export function setPref(key, value) {
    if (current[key] === value) return;

    const theming = key === "theme";
    current = { ...current, [key]: value };
    localStorage.setItem(KEY, JSON.stringify(current));

    if (theming) {
        const root = document.documentElement;
        root.classList.add("theming");
        clearTimeout(setPref.timer);
        setPref.timer = setTimeout(() => root.classList.remove("theming"), 520);
    }

    apply();
    for (const fn of listeners) fn(key, value);
}

export function resetPrefs() {
    current = { ...DEFAULTS };
    localStorage.setItem(KEY, JSON.stringify(current));
    apply();
    for (const fn of listeners) fn(null, null);
}

export function onPrefs(fn) {
    listeners.add(fn);
    return () => listeners.delete(fn);
}

export function apply() {
    const root = document.documentElement;

    for (const key of ATTRS) root.dataset[key] = current[key];

    for (const [key, name] of [
        ["side", "--side-pref"],
        ["right", "--right-pref"],
    ]) {
        if (current[key]) root.style.setProperty(name, current[key] + "px");
        else root.style.removeProperty(name);
    }
}

export function calm() {
    if (current.motion === "reduced") return true;
    if (current.motion === "full") return false;

    return matchMedia("(prefers-reduced-motion: reduce)").matches;
}

apply();