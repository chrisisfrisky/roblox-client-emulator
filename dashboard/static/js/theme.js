(function () {
    var p = {};

    try {
        p = JSON.parse(localStorage.getItem("rce-prefs") || "{}") || {};
    } catch (e) {}

    var root = document.documentElement;
    root.dataset.theme = p.theme || localStorage.getItem("v2-theme") || "graphite";
    root.dataset.size = p.size || "m";
    root.dataset.density = p.density || "comfortable";
    root.dataset.motion = p.motion || "system";
    root.dataset.font = p.font || "inter";
    root.dataset.links = p.links || "plain";

    if (p.side) root.style.setProperty("--side-pref", p.side + "px");
    if (p.right) root.style.setProperty("--right-pref", p.right + "px");
})();