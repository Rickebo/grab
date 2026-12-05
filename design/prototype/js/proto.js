// Prototype infrastructure: scenario state, mock clipboard, call log, announcements, routing.
// Nothing in this file is product UI.
"use strict";

function qsTr(s) { return s; } // the shared logic files use qsTr() like the QML originals

var SelectionMath = {
    HANDLES: HANDLES, fit: fit, toPhysical: toPhysical, toLogical: toLogical, makeRect: makeRect, sameRect: sameRect,
    isValidRect: isValidRect, fullRect: fullRect, defaultRect: defaultRect, rectFromDrag: rectFromDrag,
    moveRect: moveRect, resizeFromBottomRight: resizeFromBottomRight, nudgeHandle: nudgeHandle,
    dragHandle: dragHandle, confirmArgs: confirmArgs, coreCrop: coreCrop, coreCropCover: coreCropCover, logicalRect: logicalRect,
    readoutText: readoutText, positionText: positionText, handleName: handleName,
    handleBoxes: handleBoxes, overlaps: overlaps, dockPosition: dockPosition
};
var FormLogic = {
    RETENTION_PRESETS: RETENTION_PRESETS, checkServerUrl: checkServerUrl, checkToken: checkToken,
    retentionMax: retentionMax, retentionMaxKnown: retentionMaxKnown, clampRetention: clampRetention,
    retentionLabel: retentionLabel, retentionSentence: retentionSentence, parseRetentionText: parseRetentionText,
    formatBytes: formatBytes, maxSizeText: maxSizeText, encryptionText: encryptionText,
    archiveFileName: archiveFileName, serverInfoRows: serverInfoRows, sameDraft: sameDraft, daysText: daysText
};

var Proto = (function () {
    var $ = function (id) { return document.getElementById(id); };
    var params = new URLSearchParams(location.search);
    var listeners = {};

    var SAMPLE_TOKEN = "grb_9fQ2mZx7Lk4Tq8Rw1Vb6Nc3Hd5Js0Pa2Ye7Ug4X";
    var CONFIGURED = { serverUrl: "https://grab.home.lan:8443", token: SAMPLE_TOKEN, archiveFormat: "zip", retentionDays: 0 };
    var EMPTY = { serverUrl: "", token: "", archiveFormat: "zip", retentionDays: 0 };

    var PRESETS = {
        success: { upload: "success", test: "ok", save: "ok" },
        slow: { upload: "slow" },
        uploadError: { upload: "serverError" },
        errorThenSuccess: { upload: "errorThenSuccess" },
        authError: { upload: "authError", test: "auth" },
        copyFailed: { upload: "copyFailed" },
        notConfigured: { config: "empty" },
        capWindowOff: {},
        tlsError: { test: "tls" }
    };

    // Scenario: what the mock controllers answer.
    var scenario = {
        preset: "", upload: "success", test: "ok", save: "ok", platform: "kde",
        dpr: 1, letterbox: false, scale: 1, motion: false, theme: "auto"
    };

    function emit(name, arg) { (listeners[name] || []).forEach(function (fn) { fn(arg); }); }
    function on(name, fn) { (listeners[name] = listeners[name] || []).push(fn); }

    // ---- stored config (what the mock "config file" holds) ----
    var config = null;
    function loadConfig() {
        try {
            var raw = localStorage.getItem("grab-proto-config");
            if (raw) return JSON.parse(raw);
        } catch (e) { /* storage unavailable: keep in memory */ }
        return null;
    }
    function setConfig(c) {
        config = { serverUrl: c.serverUrl, token: c.token, archiveFormat: c.archiveFormat, retentionDays: c.retentionDays };
        try { localStorage.setItem("grab-proto-config", JSON.stringify(config)); } catch (e) { /* ignore */ }
        $("cfg-readout").textContent = config.serverUrl
            ? config.serverUrl + " · token " + (config.token ? "set" : "empty") + " · " + config.archiveFormat + " · " + config.retentionDays + " d"
            : "(empty: first run)";
        emit("config", config);
    }

    // ---- logs ----
    function fmtArg(a) {
        if (typeof a === "number") return String(Math.round(a * 1000) / 1000);
        return JSON.stringify(a);
    }
    function log(target, name, args, note) {
        var li = document.createElement("li");
        li.dataset.target = target;
        li.dataset.call = name;
        li.dataset.args = JSON.stringify(args || []);
        li.textContent = target + "." + name + (args ? "(" + args.map(fmtArg).join(", ") + ")" : "") + (note ? "  " + note : "");
        $("call-log").appendChild(li);
        li.scrollIntoView({ block: "nearest" });
    }
    function announce(text, liveEl) {
        if (!text) return;
        if (liveEl) {
            liveEl.textContent = "";
            setTimeout(function () { liveEl.textContent = text; }, 20);
        }
        var li = document.createElement("li");
        li.textContent = text;
        $("announce-log").appendChild(li);
        li.scrollIntoView({ block: "nearest" });
    }

    // ---- clipboard (simulated, plus the real one when the browser allows it) ----
    var clipboardText = "";
    function setClipboard(text) {
        clipboardText = String(text);
        $("sim-clipboard").textContent = clipboardText || "(empty)";
        try {
            if (navigator.clipboard && window.isSecureContext)
                navigator.clipboard.writeText(clipboardText).catch(function () { /* simulated copy still holds */ });
        } catch (e) { /* ignore */ }
        return true;
    }
    function getClipboard() { return clipboardText; }

    // ---- scenario plumbing ----
    function applyPreset(name) {
        var p = PRESETS[name];
        if (!p) return;
        scenario.preset = name;
        scenario.upload = p.upload || "success";
        scenario.test = p.test || "ok";
        scenario.save = p.save || "ok";
        if (p.config === "empty") setConfig(EMPTY);
    }
    function syncControls() {
        $("scn-preset").value = scenario.preset;
        $("scn-upload").value = scenario.upload;
        $("scn-test").value = scenario.test;
        $("scn-save").value = scenario.save;
        $("scn-platform").value = scenario.platform;
        $("scn-dpr").value = String(scenario.dpr);
        $("scn-letterbox").checked = scenario.letterbox;
        $("scn-scale").value = String(scenario.scale);
        $("scn-motion").checked = scenario.motion;
        document.documentElement.dataset.theme = scenario.theme;
        document.documentElement.dataset.scale = String(scenario.scale);
        if (scenario.motion) document.documentElement.dataset.motion = "reduce";
        else delete document.documentElement.dataset.motion;
        var label = { auto: "system", light: "light", dark: "dark" }[scenario.theme];
        $("theme-toggle").textContent = "Theme: " + label;
        $("theme-toggle").setAttribute("aria-label", "Theme: " + label + ". Activate to change.");
    }
    function changed(key) {
        syncControls();
        emit("scenario", key);
    }
    function reducedMotion() {
        return scenario.motion || (window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)").matches);
    }

    function init() {
        config = loadConfig() || CONFIGURED;
        setConfig(config);
        if (params.get("scenario")) applyPreset(params.get("scenario"));
        ["upload", "test", "save", "platform", "theme"].forEach(function (k) {
            if (params.get(k)) scenario[k] = params.get(k);
        });
        if (params.get("dpr")) scenario.dpr = Number(params.get("dpr")) || 1;
        if (params.get("letterbox")) scenario.letterbox = params.get("letterbox") === "1";
        if (params.get("scale")) scenario.scale = Number(params.get("scale")) === 2 ? 2 : 1;
        if (params.get("motion")) scenario.motion = params.get("motion") === "reduce";
        if (params.get("config") === "empty") setConfig(EMPTY);
        if (params.get("config") === "configured") setConfig(CONFIGURED);
        if (params.get("dev") === "0") document.body.classList.add("no-dev");
        if (params.get("drawer") === "0") toggleDrawer(false);
        syncControls();

        $("scn-preset").addEventListener("change", function (e) { if (e.target.value) { applyPreset(e.target.value); changed("preset"); } });
        [["scn-upload", "upload"], ["scn-test", "test"], ["scn-save", "save"], ["scn-platform", "platform"]]
            .forEach(function (pair) {
                $(pair[0]).addEventListener("change", function (e) {
                    scenario[pair[1]] = e.target.value;
                    if (pair[1] !== "platform") scenario.preset = "";
                    changed(pair[1]);
                });
            });
        $("scn-dpr").addEventListener("change", function (e) { scenario.dpr = Number(e.target.value); changed("dpr"); });
        $("scn-letterbox").addEventListener("change", function (e) { scenario.letterbox = e.target.checked; changed("letterbox"); });
        $("scn-scale").addEventListener("change", function (e) { scenario.scale = Number(e.target.value); changed("scale"); });
        $("scn-motion").addEventListener("change", function (e) { scenario.motion = e.target.checked; changed("motion"); });
        $("theme-toggle").addEventListener("click", function () {
            scenario.theme = { auto: "light", light: "dark", dark: "auto" }[scenario.theme];
            changed("theme");
        });
        $("dev-toggle").addEventListener("click", function () { toggleDrawer(); });
        $("cfg-configured").addEventListener("click", function () { setConfig(CONFIGURED); emit("config-reset"); });
        $("cfg-empty").addEventListener("click", function () { setConfig(EMPTY); emit("config-reset"); });
        $("clip-token").addEventListener("click", function () { setClipboard("  " + SAMPLE_TOKEN + "\n"); });
        $("log-clear").addEventListener("click", function () { $("call-log").textContent = ""; $("announce-log").textContent = ""; });

        // F6 moves focus between the product UI and the prototype controls.
        document.addEventListener("keydown", function (e) {
            if (e.key !== "F6") return;
            e.preventDefault();
            var drawer = $("dev-drawer");
            if (drawer.contains(document.activeElement)) emit("focus-product");
            else { toggleDrawer(true); $("scn-preset").focus(); }
        }, true);
    }
    function toggleDrawer(open) {
        var drawer = $("dev-drawer");
        var show = open === undefined ? drawer.classList.contains("is-collapsed") : open;
        drawer.classList.toggle("is-collapsed", !show);
        $("dev-toggle").setAttribute("aria-expanded", String(show));
        emit("layout");
    }

    return {
        $: $, on: on, emit: emit, init: init, scenario: scenario, log: log, announce: announce,
        setClipboard: setClipboard, getClipboard: getClipboard, reducedMotion: reducedMotion,
        getConfig: function () { return config; }, setConfig: setConfig, SAMPLE_TOKEN: SAMPLE_TOKEN
    };
})();
