// Simulated CLI / file manager uploads: terminal transcript plus OS notification. grab shows no
// window for these (requirements.md F12); nothing here is a QML surface.
"use strict";
var Folder = (function () {
    var $ = Proto.$;
    var NOT_CONFIGURED = "No server configured. Open grab settings to configure uploads.";
    var running = false;

    function line(kind, text, copyable) {
        var row = document.createElement("div");
        row.className = "term-line " + kind;
        row.dataset.stream = kind;
        var stream = document.createElement("span");
        stream.className = "stream";
        stream.textContent = kind === "cmd" ? "" : kind;
        var t = document.createElement("span");
        t.className = "text";
        t.textContent = text;
        row.appendChild(stream); row.appendChild(t);
        if (copyable) {
            var b = document.createElement("button");
            b.type = "button"; b.className = "term-copy"; b.textContent = "Copy";
            b.dataset.testid = "terminal-copy";
            b.setAttribute("aria-label", "Copy link from terminal");
            b.addEventListener("click", function () { Proto.setClipboard(text); b.textContent = "Copied"; Proto.announce("Copied"); });
            row.appendChild(b);
        }
        $("terminal").appendChild(row);
        $("terminal").scrollTop = $("terminal").scrollHeight;
    }
    function notify(title, body, url, kind) {
        var n = document.createElement("div");
        n.className = "notif";
        n.dataset.testid = "notification";
        n.dataset.kind = kind;
        n.setAttribute("role", "group");
        n.setAttribute("aria-label", "Notification: " + title);
        var app = document.createElement("div"); app.className = "notif-app";
        app.textContent = "grab · " + { kde: "Plasma notification", windows: "Windows notification (planned)", macos: "macOS notification (planned)" }[Proto.scenario.platform];
        var h = document.createElement("strong"); h.textContent = title; h.dataset.testid = "notification-title";
        var b = document.createElement("div"); b.className = "notif-body mono"; b.textContent = body; b.dataset.testid = "notification-body";
        n.appendChild(app); n.appendChild(h); n.appendChild(b);
        if (url) {
            var row = document.createElement("div"); row.className = "row";
            var c = document.createElement("button");
            c.type = "button"; c.className = "btn btn-small"; c.textContent = "Copy link"; c.dataset.testid = "notification-copy";
            c.addEventListener("click", function () { Proto.setClipboard(url); c.textContent = "Copied"; Proto.announce("Copied"); });
            row.appendChild(c); n.appendChild(row);
        }
        $("notifications").prepend(n);
        Proto.announce("Notification: " + title + ". " + body);
        return n;
    }
    function setRunning(on) {
        ["run-cli", "run-dolphin", "run-snip-cli"].forEach(function (id) {
            if (on) $(id).setAttribute("aria-disabled", "true"); else $(id).removeAttribute("aria-disabled");
        });
        $("folder-status").textContent = on ? "A simulated upload is running…" : "";
    }
    function wait(ms) { return new Promise(function (r) { setTimeout(r, Proto.reducedMotion() ? 0 : ms); }); }

    function upload(fromTerminal) {
        if (running) return;                       // one run at a time, so one notification per run
        var cfg = Proto.getConfig(), scn = Proto.scenario.upload;
        var fmt = cfg.archiveFormat === "tar.zst" ? "tar.zst" : "zip";
        var file = "my-folder." + fmt;
        var url = "https://grab.home.lan/f/k3Tq9x/" + file;
        var slow = scn === "slow" || scn === "slowIndeterminate";
        var out = fromTerminal ? line : function () {};
        var progressNote = null;
        function done() { running = false; setRunning(false); }
        // The result replaces the "Uploading" notification of the same run.
        function result(title, body, link, kind) {
            if (progressNote) progressNote.remove();
            notify(title, body, link, kind);
        }
        running = true;
        setRunning(true);
        $("terminal").textContent = "";            // every run starts from a clean transcript
        $("terminal-none").hidden = fromTerminal;
        $("terminal").hidden = !fromTerminal;
        if (fromTerminal) line("cmd", "$ grab upload ~/my-folder");
        if (!cfg.serverUrl || !cfg.token) {
            out("stderr", "error: " + NOT_CONFIGURED);
            if (fromTerminal) line("cmd", "$ echo $?   → 2");
            notify("grab is not set up", NOT_CONFIGURED, "", "error");
            done();
            return;
        }
        out("stderr", "archiving my-folder (" + fmt + ")…");
        wait(500).then(function () {
            out("stderr", "uploading " + file + " (" + (fmt === "zip" ? "4.2 MB" : "3.1 MB") + ")…");
            if (!slow) return wait(700);
            // Slow uploads: progress on stderr, and a notification for runs without a terminal.
            if (!fromTerminal) progressNote = notify("Uploading " + file + "…", "grab is still working. This notification is replaced by the result.", "", "progress");
            var steps = scn === "slow" ? ["25%", "50%", "75%"] : ["still uploading…", "still uploading…", "still uploading…"];
            return steps.reduce(function (p, step) {
                return p.then(function () { return wait(1000); }).then(function () {
                    out("stderr", scn === "slow" ? "uploading " + file + "… " + step : step);
                });
            }, Promise.resolve()).then(function () { return wait(1000); });
        }).then(function () {
            var err = { serverError: "Server returned 500 Internal Server Error.",
                        networkError: "Could not reach grab.home.lan:8443: connection refused.",
                        authError: "The server rejected the upload token. Check it in grab settings." }[scn];
            if (err) {
                if (scn !== "authError") err += " Check the server, then retry the upload.";
                out("stderr", "error: " + err);
                if (fromTerminal) line("cmd", "$ echo $?   → 1");
                result("Upload failed", err, "", "error");
                return;
            }
            var copied = scn !== "copyFailed" && scn !== "copyFailedAlways";
            if (!copied) out("stderr", "warning: could not copy the link to the clipboard; copy it from the line below");
            if (fromTerminal) { line("stdout", url, true); line("cmd", "$ echo $?   → 0"); }
            if (copied) {
                Proto.setClipboard(url);
                result("Link copied", url, url, "success");
            } else {
                result("Uploaded — link not copied", url + "\nCopy it here" + (fromTerminal ? " or from the terminal." : "."), url, "warning");
            }
        }).then(done, done);
    }
    function snipCli() {
        if (running) return;
        var cfg = Proto.getConfig();
        $("terminal").textContent = "";
        $("terminal-none").hidden = true;
        $("terminal").hidden = false;
        line("cmd", "$ grab snip");
        if (!cfg.serverUrl || !cfg.token) {
            line("stderr", "error: " + NOT_CONFIGURED);
            line("cmd", "$ echo $?   → 2");
            notify("grab is not set up", NOT_CONFIGURED, "", "error");
        } else {
            line("cmd", "# The snip overlay opens. Try it on the Snip overlay page.");
        }
    }
    function refresh() {
        var cfg = Proto.getConfig(), p = Proto.scenario.platform;
        $("folder-format").textContent = cfg.archiveFormat;
        $("run-dolphin-label").textContent = { kde: "Dolphin: right-click my-folder → Upload with grab",
            windows: "Explorer (planned): right-click my-folder → Upload with grab",
            macos: "Finder (planned): right-click my-folder → Upload with grab" }[p];
        $("notif-help").textContent = p === "kde"
            ? "Plasma keeps notifications in its history, so the link can be copied later."
            : "Planned for this system: a native notification with the same text and a Copy link action.";
    }
    function init() {
        $("run-cli").addEventListener("click", function () { upload(true); });
        $("run-dolphin").addEventListener("click", function () { upload(false); });
        $("run-snip-cli").addEventListener("click", snipCli);
        $("folder-clear").addEventListener("click", function () {
            if (running) return;
            $("terminal").textContent = ""; $("notifications").textContent = "";
            $("terminal-none").hidden = true; $("terminal").hidden = false;
        });
        Proto.on("config", refresh);
        Proto.on("scenario", refresh);
    }
    return { init: init, refresh: refresh };
})();
