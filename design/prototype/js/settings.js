// Settings window prototype. Mirrors client/qml/SettingsWindow.qml: QML-side draft, written to the
// controller only on Test or Save; all validation wording comes from FormLogic.
"use strict";
var Settings = (function () {
    var $ = Proto.$, F = FormLogic;
    var PAGES = ["upload", "files", "capture", "shortcut"];
    var HELP_HOST = "the server";
    var ctl = null, st = null, isOpen = false;

    // ------------------------------------------------------------------ mock controller
    function createController() {
        var cfg = Proto.getConfig(), timer = null;
        var c = {
            serverUrl: cfg.serverUrl, token: cfg.token, archiveFormat: cfg.archiveFormat, retentionDays: cfg.retentionDays,
            status: "", statusKind: "idle", busy: false, serverInfo: {}, shortcutCommand: "grab snip"
        };
        function set(patch) { for (var k in patch) c[k] = patch[k]; sync(); }
        c.testConnection = function () {
            Proto.log("settings", "testConnection", []);
            var scn = Proto.scenario.test;
            if (scn === "tls" && c.serverUrl.startsWith("http://")) scn = "ok";
            set({ busy: true, statusKind: "testing", status: "Testing connection…", serverInfo: {} }); // cleared when a test starts
            timer = setTimeout(function () {
                var errors = { auth: "The server rejected the upload token. Check it in grab settings.",
                               tls: "TLS handshake failed: the server's certificate is self-signed or its issuer is not trusted.",
                               network: "Could not connect to the server: connection refused." };
                if (errors[scn]) set({ busy: false, statusKind: "error", status: errors[scn] });
                else set({ busy: false, statusKind: "success", status: "Connected to the server.",
                           serverInfo: scn === "okNoInfo" ? {} : { maxRetentionDays: 365, defaultRetentionDays: 30, maxUploadBytes: 536870912 } });
            }, scn === "slow" ? 20000 : 900);
        };
        c.save = function () { // synchronous in core; busy is only for the connection test
            Proto.log("settings", "save", []);
            if (Proto.scenario.save === "error") {
                set({ statusKind: "error", status: "Could not save settings: permission denied." });
            } else {
                Proto.setConfig(c);
                set({ statusKind: "success", status: "Settings saved." });
            }
        };
        c.dispose = function () { clearTimeout(timer); };
        return c;
    }
    function writeDraftToController() {
        var d = cleanDraft();
        ["serverUrl", "token", "archiveFormat", "retentionDays"].forEach(function (k) {
            ctl[k] = d[k];
            Proto.log("settings", "set " + k, null, "= " + (k === "token" ? "(" + d.token.length + " characters, hidden)" : JSON.stringify(d[k])));
        });
        return d;
    }

    // ------------------------------------------------------------------ derived state
    function urlCheck() { return F.checkServerUrl(st.draft.serverUrl); }
    function tokenError() { return F.checkToken(st.draft.token); }
    function cleanDraft() {
        var u = urlCheck();
        return { serverUrl: u.error ? st.draft.serverUrl.trim() : u.value, token: st.draft.token,
                 archiveFormat: st.draft.archiveFormat, retentionDays: st.draft.retentionDays };
    }
    function isDirty() { return !F.sameDraft(cleanDraft(), st.baseline); }
    function isValid() { return !urlCheck().error && !tokenError(); }
    function isFirstRun() { return st.baseline.serverUrl === "" && st.baseline.token === ""; }
    function testing() { return ctl.busy || ctl.statusKind === "testing"; }
    function testedMatchesDraft() {
        var d = cleanDraft();
        return !!st.tested && st.tested.serverUrl === d.serverUrl && st.tested.token === d.token;
    }
    // Server limits apply only while they describe the values that were tested.
    function activeInfo() { return st.tested && st.tested.ok && testedMatchesDraft() ? st.tested.info : {}; }
    function hostOf(url) { var c = F.checkServerUrl(url); return c.host || HELP_HOST; }

    // ------------------------------------------------------------------ render
    function setDisabled(btn, reason) {
        if (reason) btn.setAttribute("aria-disabled", "true"); else btn.removeAttribute("aria-disabled");
        var why = $(btn.id + "-why");
        if (why) why.textContent = reason || "";
        btn.dataset.reason = reason || "";
    }
    // Field messages are announced once, with their own text, when they appear or change.
    function message(el, kind, text) {
        var key = text ? kind + "|" + text : "";
        if (el.dataset.shown !== key) {
            el.dataset.shown = key;
            if (text) Proto.announce(text);
        }
        el.textContent = "";
        if (!text) return;
        var p = document.createElement("p");
        p.className = "msg msg-" + kind;
        p.dataset.kind = kind;
        var icon = { error: "i-error", warn: "i-warning", info: "i-info" }[kind];
        p.innerHTML = '<svg class="icon"><use href="#' + icon + '"/></svg><span></span>';
        p.lastChild.textContent = text;
        el.appendChild(p);
    }
    function setFooter(text, cls, icon) {
        var el = $("settings-status");
        if (el.dataset.text === text) return;
        el.dataset.text = text;
        el.className = "footer-status" + (cls ? " " + cls : "");
        el.textContent = "";
        if (icon) el.innerHTML = '<svg class="icon"><use href="#' + icon + '"/></svg>';
        el.appendChild(document.createTextNode(text));
        // A text that was just announced in full (with core's status) is not announced twice.
        if (text && text !== st.announcedFooter) Proto.announce(text);
        st.announcedFooter = "";
    }

    function render() {
        if (!isOpen) return;
        var d = st.draft, u = urlCheck(), tErr = tokenError(), dirty = isDirty(), valid = !u.error && !tErr;
        var info = activeInfo(), busy = testing();

        // Fields (never overwrite what the user is typing)
        if (document.activeElement !== $("server-url")) $("server-url").value = d.serverUrl;
        if (document.activeElement !== $("token")) $("token").value = d.token;
        $("token").type = st.revealed ? "text" : "password";
        $("token-reveal").setAttribute("aria-pressed", String(st.revealed));
        $("token-reveal-label").textContent = st.revealed ? "Hide" : "Show";
        $("token-reveal").firstElementChild.firstElementChild.setAttribute("href", st.revealed ? "#i-eye-off" : "#i-eye");

        var urlErr = st.touched.url ? u.error : "";
        var tokErr = st.touched.token ? tErr : "";
        if (urlErr) message($("server-url-msg"), "error", urlErr);
        else if (u.warning) message($("server-url-msg"), "warn", u.warning);
        else message($("server-url-msg"), "info", st.urlNote);
        $("server-url").setAttribute("aria-invalid", String(!!urlErr));
        if (tokErr) message($("token-msg"), "error", tokErr);
        else message($("token-msg"), "info", st.tokenNote);
        $("token").setAttribute("aria-invalid", String(!!tokErr));

        // Retention
        var maxKnown = F.retentionMaxKnown(info), max = F.retentionMax(info);
        var ret = $("retention");
        if (document.activeElement !== ret) ret.value = F.retentionLabel(d.retentionDays, info);
        ret.setAttribute("aria-valuenow", String(d.retentionDays));
        ret.setAttribute("aria-valuemax", String(max));
        ret.setAttribute("aria-valuetext", F.retentionLabel(d.retentionDays, info));
        document.querySelectorAll('input[name="ret-chip"]').forEach(function (chip) {
            var v = Number(chip.value);
            chip.checked = v === d.retentionDays;
            chip.disabled = maxKnown && v > max;
            chip.nextElementSibling.title = chip.disabled ? "Server allows at most " + F.daysText(max) : "";
        });
        $("retention-unit").textContent = maxKnown
            ? "days · this server allows up to " + max
            : "Days. Your server may reject values above its limit. Run Test connection to see it.";
        $("retention-sentence").textContent = F.retentionSentence(d.retentionDays, info);
        $("retention-note").hidden = !st.retentionNote;
        $("retention-note").textContent = st.retentionNote;

        // Capability strip
        $("cap-size-text").textContent = F.maxSizeText(info);
        $("cap-folder-text").textContent = "As one " + (d.archiveFormat === "tar.zst" ? "tar.zst" : "ZIP") + " archive";
        $("cap-enc-text").textContent = F.encryptionText(u.error ? null : u);
        var encOk = !u.error && u.scheme === "https", encBad = !u.error && u.scheme === "http";
        $("cap-enc-icon").setAttribute("class", "icon" + (encOk ? " icon-success" : encBad ? " icon-warning" : ""));
        $("cap-enc-icon").firstElementChild.setAttribute("href", encBad ? "#i-warning" : "#i-lock");

        // Archive
        $("archive-zip").checked = d.archiveFormat === "zip";
        $("archive-tarzst").checked = d.archiveFormat === "tar.zst";
        $("archive-preview").textContent = F.archiveFileName(d.archiveFormat);

        // Banners
        $("setup-banner").hidden = !isFirstRun();
        $("next-shortcut").hidden = !st.showNextShortcut;

        // Result card
        var card = $("result-card"), c = st.card;
        card.hidden = !c;
        if (c) {
            var ok = c.type === "testOk";
            card.className = "card result-card " + (ok ? "is-ok" : "is-error");
            if (ok) card.removeAttribute("role"); else card.setAttribute("role", "alert");
            card.dataset.type = c.type;
            $("result-icon").setAttribute("class", "icon " + (ok ? "icon-success" : "icon-danger"));
            $("result-icon").firstElementChild.setAttribute("href", ok ? "#i-check" : "#i-error");
            $("result-title").textContent = ok ? "Connected to " + c.host : c.type === "testFailed" ? "Connection test failed" : "Couldn't save settings";
            $("result-status").textContent = c.status;
            $("result-stale").hidden = c.type === "saveFailed" || testedMatchesDraft();
            $("result-help").hidden = ok;
            var rows = $("result-rows");
            rows.textContent = "";
            (ok ? F.serverInfoRows(c.info) : []).forEach(function (r) {
                var dt = document.createElement("dt"), dd = document.createElement("dd");
                dt.textContent = r.label; dd.textContent = r.value; dd.dataset.key = r.key;
                rows.appendChild(dt); rows.appendChild(dd);
            });
        }

        // Sidebar dots
        var cd = cleanDraft(), b = st.baseline;
        var dots = { upload: cd.serverUrl !== b.serverUrl || cd.token !== b.token || cd.retentionDays !== b.retentionDays,
                     files: cd.archiveFormat !== b.archiveFormat };
        PAGES.forEach(function (p) {
            var tab = $("tab-" + p);
            tab.setAttribute("aria-selected", String(p === st.page));
            tab.tabIndex = p === st.page ? 0 : -1;
            tab.querySelector(".dirty-dot").hidden = !dots[p];
            $("page-" + p).hidden = p !== st.page;
        });

        // Footer. Test connection belongs to the server settings: it is hidden on pages that
        // have nothing to test.
        $("btn-test").hidden = st.page === "capture" || st.page === "shortcut";
        var stale = !!c && c.type !== "saveFailed" && !testedMatchesDraft();
        if (stale && !st.wasStale) { st.flash = ""; clearTimeout(st.flashTimer); }
        st.wasStale = stale;
        var problems = (urlErr ? 1 : 0) + (tokErr ? 1 : 0);
        $("btn-test-label").textContent = busy ? "Testing…" : "Test connection";
        $("btn-test").classList.toggle("is-busy", busy);
        setDisabled($("btn-test"), busy ? "A connection test is running." : !valid ? "Enter a valid server address and token first." : "");
        setDisabled($("btn-save"), busy ? "Wait for the connection test to finish." : !valid ? "Enter a valid server address and token first."
            : !dirty ? "There are no changes to save." : "");
        setDisabled($("btn-revert"), dirty ? "" : "There are no changes to revert.");
        $("btn-save").classList.toggle("btn-primary", true);

        var unverified = !dirty && st.savedNote === "unverified" && !(st.tested && st.tested.ok && testedMatchesDraft());
        $("test-now").hidden = !(unverified && !busy) || $("btn-test").hidden;
        if (busy) setFooter(st.stillWaiting ? "Still waiting. The server may be slow or unreachable." : "Contacting " + hostOf(cleanDraft().serverUrl) + "…", "");
        else if (st.flash) setFooter(st.flash, st.flashClass, st.flashClass === "is-ok" ? "i-check" : st.flashClass === "is-error" ? "i-error" : "");
        else if (problems) setFooter(problems === 1 ? "1 problem" : problems + " problems", "is-error", "i-error");
        else if (isFirstRun() && !valid) setFooter("Enter a server address and token.", "");
        else if (stale) setFooter(dirty ? "Unsaved changes · Settings changed since last test" : "Settings changed since last test", "");
        else if (dirty) setFooter("Unsaved changes", "");
        else if (unverified) setFooter("Saved, not verified", "", "i-info");
        else setFooter("", "");

        // Shortcut page
        var kde = Proto.scenario.platform === "kde";
        $("archive-scope").textContent = kde
            ? "Single files upload as they are. Applies to folders uploaded from the CLI or Dolphin."
            : "Single files upload as they are. Applies to folders uploaded from the CLI.";
        $("shortcut-command").value = ctl.shortcutCommand;
        $("shortcut-intro").textContent = kde
            ? "grab does not run in the background, so the key is set in KDE's System Settings. It runs the command below."
            : "Recording a shortcut inside grab is planned for a later release. Until then, use your system's shortcut tool to run the command below.";
        $("shortcut-steps").hidden = !kde;
        $("shortcut-spectacle").hidden = !kde;
        $("pref-recorder-why").textContent = kde ? "On KDE, shortcuts are set in System Settings." : "Planned for a later release.";
        $("pref-recorder").setAttribute("aria-label", "Record a shortcut in grab. Unavailable, coming later. " + $("pref-recorder-why").textContent);
        $("settings-window").dataset.platform = Proto.scenario.platform;
    }

    function flash(text, cls, ms) {
        st.flash = text; st.flashClass = cls || "";
        clearTimeout(st.flashTimer);
        st.flashTimer = setTimeout(function () { st.flash = ""; render(); }, ms || 3000);
        render();
    }

    // Reacts to controller changes (test finished).
    function sync() {
        if (!isOpen) return;
        if (st.lastAction === "test" && st.awaitingTest && !testing()) {
            st.awaitingTest = false;
            clearTimeout(st.waitTimer);
            st.stillWaiting = false;
            var ok = ctl.statusKind === "success";
            st.tested.ok = ok;
            st.tested.info = ok ? ctl.serverInfo : {};
            st.card = { type: ok ? "testOk" : "testFailed", status: ctl.status, info: st.tested.info, host: hostOf(st.tested.serverUrl) };
            if (ok) applyRetentionBound();
            // Core's own status text is announced, not just the outcome.
            Proto.announce(ok ? "Connected to " + st.card.host + ". " + ctl.status : "Connection test failed. " + ctl.status);
            st.announcedFooter = ok ? "Connection works" : "Connection test failed";
            flash(ok ? "Connection works" : "Connection test failed", ok ? "is-ok" : "is-error", 4000);
            $("result-card").scrollIntoView({ block: "nearest" });
        }
        render();
    }
    function applyRetentionBound() {
        var r = F.clampRetention(st.draft.retentionDays, activeInfo());
        var enteredClamp = r.clamped && r.note !== st.retentionNote;
        st.draft.retentionDays = r.value;
        st.retentionNote = r.clamped ? r.note : "";
        if (enteredClamp) Proto.announce(r.note);
    }

    // ------------------------------------------------------------------ actions
    function commitUrl() {
        var u = urlCheck();
        st.touched.url = st.touched.url || st.draft.serverUrl.trim() !== "";
        if (!u.error && u.value !== st.draft.serverUrl) {
            st.urlNote = u.addedScheme ? "Added https://" : "";
            st.draft.serverUrl = u.value;
            $("server-url").value = u.value;
        }
    }
    function test() {
        commitUrl();
        if ($("btn-test").dataset.reason) { st.touched.url = st.touched.token = true; flash($("btn-test").dataset.reason, "", 4000); return; }
        var d = writeDraftToController();
        st.lastAction = "test";
        st.awaitingTest = true;
        st.tested = { serverUrl: d.serverUrl, token: d.token, ok: false, info: {} };
        st.flash = "";
        st.stillWaiting = false;
        clearTimeout(st.waitTimer);
        st.waitTimer = setTimeout(function () { st.stillWaiting = true; render(); }, 15000);
        ctl.testConnection();
    }
    // Returns true when the settings were saved.
    function save() {
        commitUrl();
        if ($("btn-save").dataset.reason) { st.touched.url = st.touched.token = true; flash($("btn-save").dataset.reason, "", 4000); return false; }
        var wasFirstRun = isFirstRun();
        var d = writeDraftToController();
        st.lastAction = "save";
        ctl.save();
        if (ctl.statusKind === "error") {
            st.card = { type: "saveFailed", status: ctl.status, info: {}, host: "" };
            Proto.announce("Couldn't save settings. " + ctl.status);
            st.announcedFooter = "Couldn't save settings";
            flash("Couldn't save settings", "is-error", 4000);
            $("result-card").scrollIntoView({ block: "nearest" });
            return false;
        }
        st.baseline = d;
        st.draft = { serverUrl: d.serverUrl, token: d.token, archiveFormat: d.archiveFormat, retentionDays: d.retentionDays };
        var verified = !!(st.tested && st.tested.ok && testedMatchesDraft());
        if (!verified || (st.card && st.card.type === "saveFailed")) st.card = null;
        st.savedNote = verified ? "verified" : "unverified";
        if (wasFirstRun) st.showNextShortcut = true;
        flash(verified ? "Saved · Connection works" : "Saved, not verified", "is-ok");
        return true;
    }
    function revert() {
        if (!isDirty()) return;
        st.draft = { serverUrl: st.baseline.serverUrl, token: st.baseline.token, archiveFormat: st.baseline.archiveFormat, retentionDays: st.baseline.retentionDays };
        st.touched = { url: false, token: false };
        st.urlNote = st.tokenNote = st.retentionNote = "";
        $("server-url").value = st.draft.serverUrl;
        $("token").value = st.draft.token;
        flash("Reverted to the saved settings", "");
    }
    function setRetention(value) {
        var r = F.clampRetention(value, activeInfo());
        var enteredClamp = r.clamped && r.note !== st.retentionNote;
        st.draft.retentionDays = r.value;
        st.retentionNote = r.note;
        if (enteredClamp) Proto.announce(r.note);
        render();
    }
    function switchPage(page, focusTab) {
        st.page = page;
        render();
        $("settings-pages").scrollTop = 0;
        if (focusTab) $("tab-" + page).focus();
    }
    function copyCommand() {
        Proto.setClipboard(ctl.shortcutCommand);
        $("shortcut-copy-label").textContent = "Copied";
        Proto.announce("Copied");
        clearTimeout(st.copyTimer);
        st.copyTimer = setTimeout(function () { $("shortcut-copy-label").textContent = "Copy"; }, 2000);
    }
    function pasteToken(text) {
        var t = String(text || "").trim();
        if (!t) { st.tokenNote = "The clipboard is empty."; render(); return; }
        st.draft.token = t;
        $("token").value = t;
        st.touched.token = true;
        st.tokenNote = "Pasted, " + t.length + " characters";
        render();
    }

    // ------------------------------------------------------------------ open / close
    function open() {
        if (ctl) ctl.dispose();
        ctl = createController();
        var base = { serverUrl: ctl.serverUrl, token: ctl.token, archiveFormat: ctl.archiveFormat, retentionDays: ctl.retentionDays };
        st = { baseline: base, draft: { serverUrl: base.serverUrl, token: base.token, archiveFormat: base.archiveFormat, retentionDays: base.retentionDays },
               touched: { url: false, token: false }, page: "upload", revealed: false, lastAction: "", awaitingTest: false, tested: null, card: null,
               urlNote: "", tokenNote: "", retentionNote: "", flash: "", flashClass: "", savedNote: "", showNextShortcut: false, stillWaiting: false };
        isOpen = true;
        $("settings-window").hidden = false;
        $("settings-closed").hidden = true;
        $("close-guard").hidden = true;
        $("settings-status").dataset.text = "";
        $("server-url").value = base.serverUrl;
        $("token").value = base.token;
        $("more-providers").hidden = true;
        $("more-toggle").setAttribute("aria-expanded", "false");
        $("provider-note").textContent = "";
        $("server-url-msg").dataset.shown = $("token-msg").dataset.shown = "";
        render();
        if (!$("view-settings").hidden) (isFirstRun() ? $("server-url") : $("tab-upload")).focus();
    }
    function doClose() {
        isOpen = false;
        st.revealed = false;                 // the token re-masks when the window closes
        $("token").type = "password";
        clearTimeout(st.flashTimer); clearTimeout(st.waitTimer);
        ctl.dispose();
        $("settings-window").hidden = true;
        $("settings-closed").hidden = false;
        $("settings-reopen").focus();
    }
    function requestClose() {
        if (!isOpen || !$("close-guard").hidden) return;
        commitUrl();
        if (!isDirty()) { doClose(); return; }
        st.guardReturn = document.activeElement;
        $("guard-save").textContent = isValid() ? "Save" : "Fix problems";
        $("close-guard-d").textContent = isValid()
            ? "You have unsaved changes. Closing without saving discards them."
            : "You have unsaved changes, and some of them have problems that must be fixed before saving.";
        $("close-guard").hidden = false;
        $("guard-save").focus();
        Proto.announce("Save your changes? " + $("close-guard-d").textContent);
    }
    function closeGuard(restoreFocus) {
        $("close-guard").hidden = true;
        if (restoreFocus && st.guardReturn && document.contains(st.guardReturn)) st.guardReturn.focus();
    }
    function guardSave() {
        if (!isValid()) {
            closeGuard(false);
            st.touched = { url: true, token: true };
            switchPage("upload");
            (urlCheck().error ? $("server-url") : $("token")).focus();
            return;
        }
        if (testing()) { closeGuard(true); flash("Wait for the connection test to finish.", "", 4000); return; }
        closeGuard(false);
        if (save()) doClose();
        else $("btn-save").focus();
    }

    // ------------------------------------------------------------------ wiring
    function init() {
        var win = $("settings-window");

        $("server-url").addEventListener("input", function (e) {
            st.draft.serverUrl = e.target.value;
            st.urlNote = "";
            clearTimeout(st.urlTimer);
            st.urlTimer = setTimeout(function () { if (isOpen) { st.touched.url = true; render(); } }, 300);
            render();
        });
        $("server-url").addEventListener("blur", function () { if (isOpen) { commitUrl(); render(); } });
        $("token").addEventListener("input", function (e) {
            st.draft.token = e.target.value;
            st.tokenNote = "";
            clearTimeout(st.tokenTimer);
            st.tokenTimer = setTimeout(function () { if (isOpen) { st.touched.token = true; render(); } }, 300);
            render();
        });
        $("token").addEventListener("blur", function () { if (isOpen) { st.touched.token = st.touched.token || st.draft.token !== ""; render(); } });
        $("token").addEventListener("paste", function (e) {
            var text = e.clipboardData ? e.clipboardData.getData("text") : "";
            if (!text) return;
            e.preventDefault();
            pasteToken(text);
        });
        $("token-reveal").addEventListener("click", function () { st.revealed = !st.revealed; render(); });
        $("token-paste").addEventListener("click", function () {
            var sim = Proto.getClipboard();
            if (sim) { pasteToken(sim); return; }
            if (navigator.clipboard && navigator.clipboard.readText)
                navigator.clipboard.readText().then(pasteToken, function () { pasteToken(""); });
            else pasteToken("");
        });

        document.querySelectorAll('input[name="ret-chip"]').forEach(function (chip) {
            chip.addEventListener("change", function () { if (chip.checked) setRetention(Number(chip.value)); });
        });
        var ret = $("retention");
        function commitRetention() {
            var n = F.parseRetentionText(ret.value);
            if (n < 0) { st.retentionNote = "Enter a whole number of days, or 0 for the server default."; render(); ret.value = F.retentionLabel(st.draft.retentionDays, activeInfo()); return; }
            setRetention(n);
        }
        ret.addEventListener("focus", function () { ret.value = String(st.draft.retentionDays); ret.select(); });
        ret.addEventListener("blur", function () { if (isOpen) { commitRetention(); render(); } });
        ret.addEventListener("keydown", function (e) {
            var delta = { ArrowUp: 1, ArrowDown: -1, PageUp: 10, PageDown: -10 }[e.key];
            if (delta) {
                e.preventDefault();
                var cur = F.parseRetentionText(ret.value);
                setRetention(Math.max(0, (cur < 0 ? st.draft.retentionDays : cur) + delta));
                ret.value = String(st.draft.retentionDays);
            } else if (e.key === "Enter") {
                e.preventDefault();
                commitRetention();
                ret.value = String(st.draft.retentionDays);
                ret.select();
            }
        });
        $("retention-up").addEventListener("click", function () { setRetention(st.draft.retentionDays + 1); });
        $("retention-down").addEventListener("click", function () { setRetention(Math.max(0, st.draft.retentionDays - 1)); });

        ["archive-zip", "archive-tarzst"].forEach(function (id) {
            $(id).addEventListener("change", function (e) { if (e.target.checked) { st.draft.archiveFormat = e.target.value; render(); } });
        });

        // Other providers: listed and honest, never a fake form. Each row is focusable and
        // says why it is unavailable.
        $("settings-window").querySelectorAll(".pref[aria-disabled=true]").forEach(function (p) {
            function explain() {
                var reason = p.dataset.planned || p.getAttribute("aria-label");
                if (p.dataset.planned) $("provider-note").textContent = reason;
                Proto.announce(reason);
            }
            p.addEventListener("click", explain);
            p.addEventListener("keydown", function (e) { if (e.key === "Enter" || e.key === " ") { e.preventDefault(); explain(); } });
        });
        $("more-toggle").addEventListener("click", function () {
            var open = $("more-providers").hidden;
            $("more-providers").hidden = !open;
            $("more-toggle").setAttribute("aria-expanded", String(open));
            if (open) $("more-providers").scrollIntoView({ block: "start" });
        });
        $("result-dismiss").addEventListener("click", function () { st.card = null; render(); $("tab-" + st.page).focus(); });

        // Sidebar
        PAGES.forEach(function (p, i) {
            var tab = $("tab-" + p);
            tab.addEventListener("click", function () { switchPage(p); });
            tab.addEventListener("keydown", function (e) {
                var d = { ArrowDown: 1, ArrowUp: -1 }[e.key];
                if (d) { e.preventDefault(); switchPage(PAGES[(i + d + PAGES.length) % PAGES.length], true); }
                else if (e.key === "Home") { e.preventDefault(); switchPage(PAGES[0], true); }
                else if (e.key === "End") { e.preventDefault(); switchPage(PAGES[PAGES.length - 1], true); }
            });
        });

        $("btn-test").addEventListener("click", test);
        $("test-now").addEventListener("click", test);
        $("btn-save").addEventListener("click", save);
        $("btn-revert").addEventListener("click", function () {
            if ($("btn-revert").dataset.reason) flash($("btn-revert").dataset.reason, "", 3000); else revert();
        });
        $("settings-close").addEventListener("click", requestClose);
        $("shortcut-copy").addEventListener("click", copyCommand);
        $("next-shortcut-link").addEventListener("click", function () { st.showNextShortcut = false; switchPage("shortcut", true); });
        $("guard-cancel").addEventListener("click", function () { closeGuard(true); });
        $("guard-discard").addEventListener("click", function () { closeGuard(false); doClose(); });
        $("guard-save").addEventListener("click", guardSave);
        $("settings-reopen").addEventListener("click", open);

        win.addEventListener("keydown", function (e) {
            if (!isOpen || e.key === "F6") return;
            var ctrl = e.ctrlKey || e.metaKey;
            if (!$("close-guard").hidden) { // modal: Esc cancels, Tab stays inside
                if (e.key === "Escape") { e.preventDefault(); closeGuard(true); }
                else if (e.key === "Tab") {
                    var order = [$("guard-cancel"), $("guard-discard"), $("guard-save")];
                    var i = order.indexOf(document.activeElement);
                    e.preventDefault();
                    order[(i + (e.shiftKey ? -1 : 1) + order.length) % order.length].focus();
                } else if (ctrl) e.preventDefault();
                return;
            }
            if (e.key === "Escape" || (ctrl && (e.key === "w" || e.key === "W"))) { e.preventDefault(); requestClose(); return; }
            if (e.altKey && !ctrl) {
                var target = { s: "server-url", a: "token", r: "retention" }[e.key.toLowerCase()];
                if (target) { e.preventDefault(); switchPage("upload", false); $(target).focus(); return; }
            }
            if (ctrl && (e.key === "s" || e.key === "S")) { e.preventDefault(); save(); return; }
            if ((ctrl && e.key === "Enter") || e.key === "F5") { e.preventDefault(); test(); return; }
            if (ctrl && e.key >= "1" && e.key <= "4") { e.preventDefault(); switchPage(PAGES[Number(e.key) - 1], true); return; }
            // Enter in a text field never saves or tests.
            if (e.key === "Enter" && e.target.tagName === "INPUT" && e.target.type !== "radio" && e.target !== $("retention")) e.preventDefault();
        });

        Proto.on("scenario", function () { if (isOpen) render(); });
        Proto.on("config-reset", function () { if (!$("view-settings").hidden) open(); else if (isOpen) { isOpen = false; } });
        Proto.on("focus-product", function () { if (isOpen) $("tab-" + st.page).focus(); });
    }

    return {
        init: init, open: open,
        ensureOpen: function () { if (!isOpen) open(); else render(); },
        debug: function () { return isOpen ? { draft: cleanDraft(), baseline: st.baseline, dirty: isDirty(), valid: isValid(), page: st.page } : { closed: true }; }
    };
})();
