// Snip overlay prototype. Mirrors client/qml/SnipWindow.qml: same states, keys, copy and math.
"use strict";
var Snip = (function () {
    var $ = Proto.$, M = SelectionMath;

    // Selection behaviors (QML properties of SnipWindow, not controller members).
    var props = { minSelectionPx: 4, doubleClickConfirms: false, confirmOnRelease: false, showMagnifier: true,
                  inputGuardMs: 150, startDragDistance: 4 };
    var WINDOW_REASON = "Window capture isn't available on this system yet. Region and Display work.";
    var OPEN_ANNOUNCEMENT = "Screenshot captured. Drag or press an arrow key to select, D for full display, Escape to cancel.";

    var root, selEl, ctl = null, st = null, isOpen = false;

    // ------------------------------------------------------------------ mock controller
    function createController(imgW, imgH) {
        var timer = null, closeTimer = null, attempts = 0;
        var c = {
            imageWidth: imgW, imageHeight: imgH, busy: false, status: "", statusKind: "idle", progress: -1,
            resultUrl: "", copied: false,
            capabilities: { region: true, fullDisplay: true, activeWindow: false, windowPick: false, coveredWindows: false }
        };
        function set(patch) { for (var k in patch) c[k] = patch[k]; sync(); }
        function scheduleClose() {
            clearTimeout(closeTimer);
            closeTimer = setTimeout(function () { close("success"); }, 1500); // core closes ~1.5 s after a copied success
        }
        function finish(scn) {
            var err = { serverError: "Server returned 500 Internal Server Error.",
                        networkError: "Could not reach grab.home.lan:8443: connection refused.",
                        authError: "The server rejected the upload token. Check it in grab settings." }[scn];
            if (scn === "errorThenSuccess" && attempts === 1) err = "Server returned 503 Service Unavailable.";
            if (err) { set({ busy: false, statusKind: "error", status: err, progress: -1 }); return; }
            var url = "https://grab.home.lan/s/7Hq2mZ.png";
            var copied = scn !== "copyFailed" && scn !== "copyFailedAlways";
            if (copied) Proto.setClipboard(url);
            set({ busy: false, statusKind: "success", progress: 1, resultUrl: url, copied: copied,
                  status: copied ? "Link copied." : "Uploaded, but the link could not be copied." });
            if (copied) scheduleClose();
        }
        function start() {
            attempts++;
            var scn = Proto.scenario.upload;
            var total = scn === "slow" || scn === "slowIndeterminate" ? 8000 : 1200;
            var determinate = scn !== "slowIndeterminate";
            var t0 = Date.now();
            set({ busy: true, statusKind: "uploading", status: "Uploading…", progress: determinate ? 0 : -1, resultUrl: "", copied: false });
            timer = setInterval(function () {
                var f = (Date.now() - t0) / total;
                if (f >= 1) { clearInterval(timer); timer = null; finish(scn); }
                else if (determinate) set({ progress: f });
            }, 100);
        }
        c.confirm = function (x, y, w, h, dw, dh) {
            var crop = M.coreCropCover([x, y, w, h, dw, dh], c.imageWidth, c.imageHeight);
            Proto.log("snip", "confirm", [x, y, w, h, dw, dh], "→ core crops " + crop.w + "×" + crop.h + " at " + crop.x + "," + crop.y + " px");
            start();
        };
        c.confirmFull = function () { Proto.log("snip", "confirmFull", []); start(); };
        c.cancel = function () {
            Proto.log("snip", "cancel", [], c.busy ? "(aborts the upload)" : "(dismisses the overlay)");
            if (c.busy) {
                clearInterval(timer); timer = null;
                set({ busy: false, statusKind: "idle", status: "Upload canceled.", progress: -1 });
            } else {
                clearTimeout(closeTimer);
                close(c.statusKind === "success" ? (c.copied ? "success" : "dismissedAfterSuccess") : c.statusKind === "error" ? "dismissedAfterError" : "cancel");
            }
        };
        c.retryCopy = function () {
            Proto.log("snip", "retryCopy", []);
            if (Proto.scenario.upload === "copyFailedAlways") {
                set({ status: "Could not copy the link to the clipboard." });
                st.copyRetryFailed = true;
                sync();
                Proto.announce("Copy failed again. Select the link and press Control C.", $("snip-live"));
            } else {
                Proto.setClipboard(c.resultUrl);
                set({ copied: true, status: "Link copied." });
                scheduleClose();
            }
        };
        c.dispose = function () { clearInterval(timer); clearTimeout(closeTimer); };
        return c;
    }

    // ------------------------------------------------------------------ state
    function state() {
        if (!isOpen) return "closed";
        if (ctl.busy || ctl.statusKind === "uploading") return "uploading";
        if (ctl.statusKind === "error" && !st.errorDismissed) return "error";
        if (ctl.statusKind === "success") return ctl.copied ? "success" : "successCopyFailed";
        if (st.drag && st.drag.kind === "new" && st.drag.started) return "dragging";
        if (st.drag && st.drag.kind !== "new") return "adjusting";
        if (st.mode === "display") return "display";
        return st.sel ? "selected" : "initial";
    }
    function canEdit() {
        var s = state();
        return !st.pending && s !== "uploading" && s !== "error" && s !== "success" && s !== "successCopyFailed";
    }
    function displayEnabled() {
        return !!(ctl.capabilities && ctl.capabilities.fullDisplay === true && typeof ctl.confirmFull === "function");
    }
    function guarded() { return Date.now() < st.guardUntil; }

    // ------------------------------------------------------------------ layout and render
    function layout() {
        var stage = $("snip-stage");
        var w = Math.max(320, Math.floor(stage.clientWidth / 4) * 4);
        var h = Math.max(240, Math.floor(stage.clientHeight / 4) * 4);
        root.style.width = w + "px";
        root.style.height = h + "px";
        st.winW = w; st.winH = h;
        st.fit = M.fit(w, h, ctl.imageWidth, ctl.imageHeight);
        $("scn-frame-info").textContent = "frame " + ctl.imageWidth + " × " + ctl.imageHeight + " px · window " + w + " × " + h
            + " · s = " + (Math.round(st.fit.s * 10000) / 10000) + " · offset " + Math.round(st.fit.ox * 100) / 100 + ", " + Math.round(st.fit.oy * 100) / 100;
    }
    function place(el, x, y, w, h) {
        el.style.left = x + "px"; el.style.top = y + "px";
        if (w !== undefined) { el.style.width = Math.max(0, w) + "px"; el.style.height = Math.max(0, h) + "px"; }
    }
    function setDisabled(btn, disabled) {
        if (disabled) btn.setAttribute("aria-disabled", "true"); else btn.removeAttribute("aria-disabled");
    }
    function show(el, visible) { el.hidden = !visible; }

    function render() {
        if (!isOpen) return;
        var s = state(), f = st.fit, W = st.winW, H = st.winH;
        root.dataset.state = s;
        root.dataset.mode = st.mode;
        root.dataset.pending = String(st.pending);
        place($("snip-frame"), f.ox, f.oy, f.dw, f.dh);

        var sel = st.sel, lr = sel ? M.logicalRect(sel, f) : null;
        var hasRect = !!sel && (s !== "dragging" || sel.w > 0 || sel.h > 0);
        show(selEl, hasRect);
        show($("scrim-full"), !hasRect);
        ["scrim-t", "scrim-b", "scrim-l", "scrim-r"].forEach(function (id) { show($(id), hasRect); });
        if (hasRect) {
            place(selEl, lr.x, lr.y, lr.w, lr.h);
            place($("scrim-t"), 0, 0, W, lr.y);
            place($("scrim-b"), 0, lr.y + lr.h, W, H - lr.y - lr.h);
            place($("scrim-l"), 0, lr.y, lr.x, lr.h);
            place($("scrim-r"), lr.x + lr.w, lr.y, W - lr.x - lr.w, lr.h);
        } else {
            place($("scrim-full"), 0, 0, W, H);
        }
        var handles = s === "selected" || s === "adjusting";   // they rest while a status card is shown
        root.classList.toggle("no-handles", !handles);
        selEl.setAttribute("aria-label", s === "display" ? "Whole display selected" : "Selection");

        // Readout: always physical pixels.
        var readout = $("snip-readout");
        show(readout, hasRect);
        if (hasRect) {
            readout.textContent = "";
            var sizeEl = document.createElement("strong"), posEl = document.createElement("span");
            sizeEl.textContent = M.readoutText(sel); sizeEl.dataset.testid = "snip-readout-size";
            posEl.textContent = "at " + M.positionText(sel); posEl.className = "pos";
            readout.appendChild(sizeEl); readout.appendChild(posEl);
            readout.dataset.size = M.readoutText(sel);
            readout.dataset.rect = [sel.x, sel.y, sel.w, sel.h].join(",");
            var rh = readout.offsetHeight || 26;
            var ry = lr.y - rh - 8 >= 4 ? lr.y - rh - 8 : lr.y + 8;
            place(readout, Math.max(4, Math.min(W - readout.offsetWidth - 4, lr.x + (lr.y - rh - 8 >= 4 ? 0 : 8))), ry);
        }

        // Toolbar or status panel.
        var panelState = s === "uploading" || s === "error" || s === "success" || s === "successCopyFailed";
        show($("snip-toolbar"), !panelState);
        show($("snip-panel"), panelState);
        show($("panel-uploading"), s === "uploading");
        show($("panel-error"), s === "error");
        show($("panel-success"), s === "success");
        show($("panel-copyfailed"), s === "successCopyFailed");
        $("mode-region").setAttribute("aria-pressed", String(st.mode === "region"));
        $("mode-display").setAttribute("aria-pressed", String(st.mode === "display"));
        setDisabled($("mode-display"), !displayEnabled());
        $("mode-window-reason").textContent = WINDOW_REASON;
        $("mode-window").title = WINDOW_REASON;
        setDisabled($("snip-upload"), !(s === "selected" || s === "display") || st.pending);

        if (s === "uploading") {
            var bar = $("upload-progress"), det = ctl.progress >= 0;
            bar.classList.toggle("is-indeterminate", !det);
            if (det) {
                var pct = Math.round(ctl.progress * 100);
                $("upload-bar").style.width = pct + "%";
                bar.setAttribute("aria-valuenow", String(pct));
                $("upload-label").textContent = "Uploading… " + pct + "%";
            } else {
                $("upload-bar").style.width = "";
                bar.removeAttribute("aria-valuenow");
                $("upload-label").textContent = "Uploading…";
            }
        }
        if (s === "error") {
            $("snip-error-status").textContent = ctl.status;
            $("snip-lock-note").textContent = st.mode === "display" ? "The whole display stays selected."
                : "Selection kept. Choose Adjust selection to change it.";
            var actions = $("snip-error-actions");
            actions.classList.remove("is-stacked");
            if (actions.scrollWidth > actions.clientWidth + 1) actions.classList.add("is-stacked");
        }
        if (s === "success") $("snip-success-url").textContent = ctl.resultUrl;
        if (s === "successCopyFailed") {
            $("snip-result-url").value = ctl.resultUrl;
            $("copyfailed-detail").textContent = st.copyRetryFailed
                ? "Still couldn't copy the link. Select it below and press Ctrl+C."
                : "The upload finished, but grab couldn't put the link on the clipboard. Select the link and press Ctrl+C, or try again.";
        }

        // Toolbar collapse steps when it does not fit (large text, small screens):
        // 0 = labels and key caps, 1 = labels, 2 = icons only, wrapping to a second row if needed.
        if (!panelState) {
            var tb = $("snip-toolbar");
            $("snip-dock").style.left = "0px";         // measure with the full width available
            for (var level = 0; level <= 2; level++) {
                root.dataset.toolbar = String(level);
                if (tb.scrollWidth <= tb.clientWidth + 1) break;
            }
        }

        // Dock position: at the selection (16 px clear of the handles), or top center when there is none.
        var dock = $("snip-dock");
        var dw = dock.offsetWidth, dh = dock.offsetHeight, pos;
        var occupied = handles ? M.handleBoxes(lr) : [];
        if (hasRect) occupied.push(M.makeRect(readout.offsetLeft, readout.offsetTop, readout.offsetWidth, readout.offsetHeight));
        if (hasRect && s !== "dragging") pos = M.dockPosition(lr, dw, dh, W, H, 8, 16, occupied);
        else pos = { x: Math.round((W - dw) / 2), y: 16 };
        place(dock, pos.x, pos.y);
        dock.style.visibility = s === "dragging" ? "hidden" : "visible";

        // Hint line: derived from the state and mode. A transient message about an earlier
        // state is dropped as soon as either changes.
        var hintKey = s + "|" + st.mode;
        if (hintKey !== st.hintKey) {
            if (st.hintKey && st.hintMsg) { st.hintMsg = ""; clearTimeout(st.hintTimer); }
            st.hintKey = hintKey;
        }
        var hint = $("snip-hint");
        hint.classList.toggle("is-alert", !!st.hintMsg);
        var focusedAction = document.activeElement.closest("#snip-toolbar button");
        var focusHint = focusedHandle() ? "Arrows resize · Shift moves by 10 pixels · Enter uploads"
            : (focusedAction ? focusedAction.title || focusedAction.getAttribute("aria-label") : "");
        hint.textContent = st.hintMsg || focusHint || {
            initial: "Drag to select · D full display · Esc discards · F1 keys",
            dragging: "Release to finish · Shift for a square · Esc cancels the drag",
            selected: "Enter uploads · Arrows move · Tab reaches the handles · Esc discards",
            adjusting: "Release to finish · Esc cancels the change",
            display: "Enter uploads the whole display · R region · Esc discards",
            uploading: "Esc stops the upload",
            error: "Enter retries · Esc discards this screenshot",
            success: "",
            successCopyFailed: "Enter tries the copy again · Esc closes"
        }[s];

        // Keep the hint clear of the dock, handles and size readout.
        hint.classList.remove("at-top", "is-aside");
        if (s !== "dragging") occupied.push(M.makeRect(pos.x, pos.y, dw, dh));
        function hintObscuresSelection() {
            var hr = hint.getBoundingClientRect(), origin = root.getBoundingClientRect();
            var area = M.makeRect(hr.left - origin.left, hr.top - origin.top, hr.width, hr.height);
            return occupied.some(function (item) { return M.overlaps(area, item); });
        }
        if (hintObscuresSelection()) hint.classList.add("at-top");
        hint.classList.toggle("is-aside", hintObscuresSelection());

        renderMagnifier(s);
        fixFocus(s);
    }

    function renderMagnifier(s) {
        var mag = $("snip-magnifier"), p = st.pointer, f = st.fit;
        var active = st.magnifier && p && !st.help && (s === "initial" || s === "dragging" || s === "adjusting")
            && p.x >= f.ox && p.x <= f.ox + f.dw && p.y >= f.oy && p.y <= f.oy + f.dh;
        show(mag, !!active);
        if (!active) return;
        var px = Math.min(ctl.imageWidth - 1, Math.max(0, Math.floor((p.x - f.ox) / f.s)));
        var py = Math.min(ctl.imageHeight - 1, Math.max(0, Math.floor((p.y - f.oy) / f.s)));
        var ctx = $("snip-mag-canvas").getContext("2d");
        ctx.imageSmoothingEnabled = false;
        ctx.fillStyle = "#111315";
        ctx.fillRect(0, 0, 120, 120);
        ctx.drawImage($("snip-frame"), px - 7, py - 7, 15, 15, 0, 0, 120, 120);
        ctx.strokeStyle = "#000"; ctx.lineWidth = 3; ctx.strokeRect(56, 56, 8, 8);
        ctx.strokeStyle = "#fff"; ctx.lineWidth = 1; ctx.strokeRect(56, 56, 8, 8);
        $("snip-mag-coords").textContent = px + ", " + py;
        var mx = p.x + 20, my = p.y + 20;
        if (mx + 140 > st.winW) mx = p.x - 150;
        if (my + 150 > st.winH) my = p.y - 160;
        place(mag, mx, my);
    }

    // ------------------------------------------------------------------ focus
    function focusOrder(s) {
        var handles = Array.prototype.slice.call(selEl.querySelectorAll(".snip-handle"));
        var toolbar = [$("mode-region"), $("mode-display"), $("mode-window"), $("snip-upload"), $("snip-cancel"), $("snip-help-btn")];
        switch (s) {
        case "initial": return [root].concat(toolbar);
        case "selected": case "adjusting": return [selEl].concat(handles, toolbar);
        case "display": return [selEl].concat(toolbar);
        case "uploading": return [root, $("snip-abort")];
        case "error": return [$("snip-retry"), $("snip-adjust"), $("snip-error-cancel")];   // Tab stays in the card
        case "successCopyFailed": return [$("snip-result-url"), $("snip-close"), $("snip-copy")];
        default: return [root];
        }
    }
    function focusEl(el) { if (el && document.activeElement !== el) el.focus({ preventScroll: true }); }
    // Moves focus when a state change hides the focused element or the new state has a default.
    function fixFocus(s) {
        if (st.help) return;
        if (!root.contains(document.activeElement) && document.activeElement !== document.body) return; // focus is in the prototype controls
        if (s !== st.lastState) {
            var prev = st.lastState;
            st.lastState = s;
            if (s === "error") { focusEl($("snip-retry")); return; }
            if (s === "successCopyFailed") { focusEl($("snip-copy")); return; }
            if (s === "uploading" || s === "success") { focusEl(root); return; }
            if ((prev === "uploading" || prev === "error") && (s === "selected" || s === "display")) { focusEl(selEl); return; }
        }
        var order = focusOrder(s);
        if (order.indexOf(document.activeElement) < 0) focusEl(order[0]);
    }
    function cycleFocus(back) {
        var order = focusOrder(state());
        var i = order.indexOf(document.activeElement);
        var next = i < 0 ? 0 : (i + (back ? -1 : 1) + order.length) % order.length;
        order[next].focus({ preventScroll: true });
    }
    function focusedHandle() {
        var a = document.activeElement;
        return a && a.classList && a.classList.contains("snip-handle") ? a.dataset.handle : "";
    }

    // ------------------------------------------------------------------ announcements and hints
    function say(text) { Proto.announce(text, $("snip-live")); }
    function flashHint(text) {
        st.hintMsg = text;
        clearTimeout(st.hintTimer);
        st.hintTimer = setTimeout(function () { st.hintMsg = ""; render(); }, 3500);
        say(text);
        render();
    }
    // Selection announcements: debounced, at most one per second.
    function announceSelection() {
        clearTimeout(st.announceTimer);
        var wait = Math.max(600, 1000 - (Date.now() - st.lastAnnounce));
        st.announceTimer = setTimeout(function () {
            if (!isOpen || !st.sel) return;
            st.lastAnnounce = Date.now();
            say("Selection " + st.sel.w + " by " + st.sel.h + " pixels at " + st.sel.x + ", " + st.sel.y);
        }, wait);
    }

    // Reacts to controller property changes.
    function sync() {
        if (!isOpen) return;
        var kind = ctl.statusKind + "|" + ctl.busy + "|" + ctl.copied;
        if (kind !== st.lastKind) {
            var before = st.lastKind;
            st.lastKind = kind;
            st.errorDismissed = false;
            st.pending = false;
            clearTimeout(st.pendingTimer);
            if (ctl.busy) say("Uploading");
            else if (ctl.statusKind === "error") say("Upload failed. " + ctl.status);
            else if (ctl.statusKind === "success" && ctl.copied) say("Link copied. " + ctl.resultUrl);
            else if (ctl.statusKind === "success") say("Copy failed. Copy the link manually. " + ctl.resultUrl);
            else if (before && before.indexOf("uploading") === 0) {
                // Shown in the hint line for a few seconds as well as announced. Presentation
                // only: the state is already back to selected or display.
                st.hintKey = state() + "|" + st.mode;
                flashHint(ctl.status || "Upload canceled.");
            }
        }
        render();
    }

    // ------------------------------------------------------------------ actions
    function setSelection(rect, announce) {
        st.sel = rect;
        if (announce !== false && rect) announceSelection();
    }
    function confirmNow() {
        if (st.pending || ctl.busy) return;
        var s = state();
        if (st.mode === "display") {
            if (!displayEnabled()) return;
        } else if (!M.isValidRect(st.sel, props.minSelectionPx)) {
            return;
        }
        if (s !== "selected" && s !== "display" && s !== "error") return;
        st.pending = true;
        clearTimeout(st.pendingTimer);
        st.pendingTimer = setTimeout(function () { st.pending = false; render(); }, 2000);
        if (st.mode === "display") ctl.confirmFull();
        else ctl.confirm.apply(ctl, M.confirmArgs(st.sel, st.fit));
        render();
    }
    function defaultAction() {
        switch (state()) {
        case "initial": flashHint("Select an area first"); break;
        case "selected": case "display": case "error": confirmNow(); break;
        case "successCopyFailed": retryCopy(); break;
        }
    }
    function retryCopy() {
        if (typeof ctl.retryCopy === "function") ctl.retryCopy();
        else copyUrl();
    }
    function copyUrl() {
        Proto.setClipboard(ctl.resultUrl);
        flashHint("Copied");
    }
    function setMode(mode) {
        if (!canEdit()) return;
        if (mode === "window") { flashHint(WINDOW_REASON); return; }
        if (mode === "display") {
            if (!displayEnabled()) { flashHint("Display capture isn't available on this system."); return; }
            if (st.mode !== "display") st.regionSel = st.sel;
            st.mode = "display";
            setSelection(M.fullRect(ctl.imageWidth, ctl.imageHeight), false);
            say("Whole display selected, " + ctl.imageWidth + " by " + ctl.imageHeight + " pixels. Press Enter to upload.");
        } else if (st.mode === "display") {
            st.mode = "region";
            setSelection(st.regionSel || null);
            say(st.sel ? "Region mode" : "Region mode. No selection.");
        }
        render();
        focusEl(st.sel ? selEl : root);
    }
    // Esc and the Discard / Stop upload buttons. Core decides what cancel() means: while
    // uploading it stops the upload and keeps the overlay, otherwise it closes the overlay.
    function cancel() {
        var s = state();
        if (s !== "uploading") say(s === "successCopyFailed" ? "Closed. The link was uploaded." : s === "success" ? "Closed" : "Screenshot discarded");
        ctl.cancel();
    }
    function adjustAfterError() {
        st.errorDismissed = true;
        render();
        focusEl(selEl);
        say("Adjust the selection, then press Enter to upload.");
    }

    function open() {
        if (isOpen) closeSilently();
        $("snip-closed").hidden = true;
        var cfg = Proto.getConfig();
        if (!cfg.serverUrl || !cfg.token) {
            // Core never shows the overlay when grab is not configured (core-replies-round2.md, answer 5).
            showClosed("grab snip did not open the overlay",
                       "Notification: \"No server configured. Open grab settings to configure uploads.\"");
            return;
        }
        var stage = $("snip-stage"), dpr = Proto.scenario.dpr;
        var w = Math.max(320, Math.floor(stage.clientWidth / 4) * 4), h = Math.max(240, Math.floor(stage.clientHeight / 4) * 4);
        var imgW = Math.round(w * dpr), imgH = Math.round(h * dpr);
        if (Proto.scenario.letterbox) {
            if (w / h > 4 / 3) imgW = Math.round(imgH * 4 / 3); else imgH = Math.round(imgW * 9 / 21);
        }
        ctl = createController(imgW, imgH);
        st = { sel: null, regionSel: null, mode: "region", drag: null, pending: false, help: false, magnifier: props.showMagnifier,
               hintMsg: "", pointer: null, lastKind: "", lastState: "", lastAnnounce: 0, guardUntil: Date.now() + props.inputGuardMs,
               copyRetryFailed: false, errorDismissed: false, hintKey: "" };
        Fixture.draw($("snip-frame"), imgW, imgH, dpr);
        isOpen = true;
        root.hidden = false;
        $("snip-help").hidden = true;
        layout();
        st.lastKind = ctl.statusKind + "|" + ctl.busy + "|" + ctl.copied;
        render();
        root.focus({ preventScroll: true });
        say(OPEN_ANNOUNCEMENT);
    }
    function closeSilently() {
        if (ctl) ctl.dispose();
        clearTimeout(st && st.pendingTimer); clearTimeout(st && st.hintTimer); clearTimeout(st && st.announceTimer);
        isOpen = false;
        root.hidden = true;
        root.dataset.state = "closed";
    }
    function showClosed(title, detail) {
        $("snip-closed-title").textContent = title;
        $("snip-closed-detail").textContent = detail;
        $("snip-closed").hidden = false;
        if ($("view-snip").hidden === false) $("snip-reopen").focus();
    }
    function close(reason) {
        var url = ctl.resultUrl;
        closeSilently();
        var text = {
            cancel: ["Screenshot discarded. Nothing was uploaded.", "grab snip closed."],
            success: ["Link copied", url],
            dismissedAfterSuccess: ["Closed. The link was uploaded but not copied.", url],
            dismissedAfterError: ["Screenshot discarded after a failed upload.", "Nothing was uploaded."]
        }[reason];
        showClosed(text[0], text[1]);
    }

    // ------------------------------------------------------------------ keyboard
    function onKeyDown(e) {
        if (!isOpen) return;
        var key = e.key, ctrl = e.ctrlKey || e.metaKey;
        if (key === "F6") return;
        if (st.help) {
            if (key === "Escape" || key === "F1" || key === "?") { e.preventDefault(); toggleHelp(false); }
            else if (key === "Tab") { e.preventDefault(); $("snip-help-close").focus(); }
            else if (!(key === "Enter" || key === " ")) e.preventDefault();
            return;
        }
        if (guarded()) { e.preventDefault(); return; }
        var s = state();
        var inField = e.target === $("snip-result-url");
        var onButton = e.target.closest && e.target.closest("button") && !e.target.classList.contains("snip-handle");

        if (key === "F1" || key === "?") { e.preventDefault(); toggleHelp(true); return; }
        if (key === "Tab") { e.preventDefault(); cycleFocus(e.shiftKey); return; }
        if (key === "Escape") {
            e.preventDefault();
            if (e.repeat) return;
            if (st.drag) abortDrag(); else cancel();
            return;
        }
        if (key === "Enter") {
            if (e.repeat) { e.preventDefault(); return; }      // auto-repeat never confirms
            if (onButton) return;                               // the focused button gets its own click
            e.preventDefault();
            defaultAction();
            return;
        }
        if (key === " ") { if (!onButton && !inField) e.preventDefault(); return; } // Space never confirms from the frame
        if (ctrl && (key === "c" || key === "C")) {
            if (s === "success" || s === "successCopyFailed") {
                if (inField && $("snip-result-url").selectionStart !== $("snip-result-url").selectionEnd) {
                    Proto.setClipboard($("snip-result-url").value.slice($("snip-result-url").selectionStart, $("snip-result-url").selectionEnd));
                    return;
                }
                e.preventDefault();
                copyUrl();
            }
            return;
        }
        if (!canEdit()) return;

        var arrows = { ArrowLeft: [-1, 0], ArrowRight: [1, 0], ArrowUp: [0, -1], ArrowDown: [0, 1] };
        if (arrows[key]) {
            e.preventDefault();
            if (e.altKey) return;
            var step = e.shiftKey ? 10 : 1, dx = arrows[key][0] * step, dy = arrows[key][1] * step;
            var iw = ctl.imageWidth, ih = ctl.imageHeight;
            if (!st.sel) {
                st.mode = "region";
                setSelection(M.defaultRect(iw, ih));
                render();
                focusEl(selEl);
                return;
            }
            if (st.mode === "display") { st.mode = "region"; render(); return; } // becomes an editable full-size region
            var handle = focusedHandle();
            if (ctrl) setSelection(M.resizeFromBottomRight(st.sel, dx, dy, iw, ih, props.minSelectionPx));
            else if (handle) setSelection(M.nudgeHandle(st.sel, handle, dx, dy, iw, ih, props.minSelectionPx));
            else setSelection(M.moveRect(st.sel, dx, dy, iw, ih));
            render();
            return;
        }
        if (ctrl && (key === "a" || key === "A")) { e.preventDefault(); setMode("display"); return; }
        if (ctrl || e.altKey) return;
        switch (key.toLowerCase()) {
        case "d": e.preventDefault(); setMode("display"); break;
        case "r": e.preventDefault(); setMode("region"); break;
        case "w": e.preventDefault(); setMode("window"); break;
        case "m": e.preventDefault(); st.magnifier = !st.magnifier; flashHint(st.magnifier ? "Magnifier on" : "Magnifier off"); break;
        }
    }
    function toggleHelp(openIt) {
        st.help = openIt;
        $("snip-help").hidden = !openIt;
        if (openIt) {
            st.helpReturn = document.activeElement;
            focusEl($("snip-help-close"));
            $("snip-help").scrollTop = 0;
        }
        else { focusEl(st.helpReturn && root.contains(st.helpReturn) ? st.helpReturn : root); render(); }
    }

    // ------------------------------------------------------------------ pointer
    function localPoint(e) {
        var r = root.getBoundingClientRect();
        return { x: e.clientX - r.left, y: e.clientY - r.top };
    }
    function physPoint(p) {
        return { x: M.toPhysical(p.x, st.fit.ox, st.fit.s, ctl.imageWidth), y: M.toPhysical(p.y, st.fit.oy, st.fit.s, ctl.imageHeight) };
    }
    function abortDrag() {
        var d = st.drag;
        st.drag = null;
        st.sel = d.orig;
        st.mode = d.origMode;
        render();
    }
    function onPointerDown(e) {
        if (!isOpen || e.button !== 0 || st.help) return;
        if (e.target.closest(".snip-dock, .snip-help")) return;
        e.preventDefault();
        if (guarded() || !canEdit()) return;
        var p = localPoint(e);
        var handle = e.target.classList.contains("snip-handle") ? e.target.dataset.handle : "";
        var inside = !handle && st.mode === "region" && (e.target === selEl);
        st.drag = { kind: handle ? "resize" : inside ? "move" : "new", handle: handle, start: p, orig: st.sel, origMode: st.mode, started: false };
        try { root.setPointerCapture(e.pointerId); } catch (err) { /* synthetic events */ }
        if (handle) e.target.focus({ preventScroll: true });
        else if (inside) selEl.focus({ preventScroll: true });
        else root.focus({ preventScroll: true });
        render();
    }
    function onPointerMove(e) {
        if (!isOpen) return;
        var p = localPoint(e);
        st.pointer = p;
        var d = st.drag;
        if (d) {
            var iw = ctl.imageWidth, ih = ctl.imageHeight;
            if (d.kind === "new") {
                if (!d.started && Math.abs(p.x - d.start.x) < props.startDragDistance && Math.abs(p.y - d.start.y) < props.startDragDistance) {
                    renderMagnifier(state());
                    return;
                }
                d.started = true;
                st.mode = "region";
                setSelection(M.rectFromDrag(st.fit, iw, ih, d.start.x, d.start.y, p.x, p.y, e.shiftKey));
            } else if (d.kind === "move") {
                var a = physPoint(d.start), b = physPoint(p);
                setSelection(M.moveRect(d.orig, b.x - a.x, b.y - a.y, iw, ih));
            } else {
                var q = physPoint(p);
                setSelection(M.dragHandle(d.orig, d.handle, q.x, q.y, iw, ih, props.minSelectionPx).rect);
            }
            render();
        } else {
            renderMagnifier(state());
        }
    }
    function onPointerUp(e) {
        if (!isOpen || !st.drag) return;
        var d = st.drag;
        st.drag = null;
        if (d.kind === "new") {
            if (!d.started) {
                st.sel = d.orig; st.mode = d.origMode;           // a click is never a selection and never uploads
            } else if (!M.isValidRect(st.sel, props.minSelectionPx)) {
                st.sel = null;                                    // smaller than 4 x 4 physical pixels
            } else {
                render();
                focusEl(selEl);
                if (props.confirmOnRelease) confirmNow();
            }
        }
        render();
    }
    function onContextMenu(e) {
        if (!isOpen) return;
        if (e.target.closest(".snip-help") || e.target === $("snip-result-url")) return;
        e.preventDefault();
        if (guarded() || st.help) return;
        if (st.drag) { abortDrag(); return; }
        if (!canEdit()) return;
        if (st.sel) {
            st.sel = null; st.regionSel = null; st.mode = "region";
            render();
            focusEl(root);
            say("Selection cleared");
        } else {
            cancel();
        }
    }
    function onDblClick(e) {
        if (!isOpen || !props.doubleClickConfirms) return;
        if (e.target === selEl && state() === "selected") confirmNow();
    }

    // ------------------------------------------------------------------ wiring
    function init() {
        root = $("snip");
        selEl = $("snip-sel");
        root.addEventListener("keydown", onKeyDown);
        root.addEventListener("focusin", function () { if (isOpen && !st.help) queueMicrotask(render); });
        root.addEventListener("pointerdown", onPointerDown);
        root.addEventListener("pointermove", onPointerMove);
        root.addEventListener("pointerup", onPointerUp);
        root.addEventListener("pointercancel", function () { if (isOpen && st.drag) abortDrag(); });
        root.addEventListener("pointerleave", function () { if (isOpen) { st.pointer = null; renderMagnifier(state()); } });
        root.addEventListener("contextmenu", onContextMenu);
        root.addEventListener("dblclick", onDblClick);
        function click(id, fn) {
            $(id).addEventListener("click", function () { if (isOpen && !guarded()) fn(); });
        }
        click("mode-region", function () { setMode("region"); });
        click("mode-display", function () { setMode("display"); });
        click("mode-window", function () { setMode("window"); });
        click("snip-upload", defaultAction);
        click("snip-cancel", cancel);
        click("snip-abort", cancel);
        click("snip-error-cancel", cancel);
        click("snip-retry", confirmNow);
        click("snip-adjust", adjustAfterError);
        click("snip-close", cancel);
        click("snip-copy", retryCopy);
        click("snip-help-btn", function () { toggleHelp(true); });
        click("snip-help-close", function () { toggleHelp(false); });
        $("snip-reopen").addEventListener("click", open);
        window.addEventListener("resize", function () { if (isOpen) { layout(); render(); } });
        Proto.on("layout", function () { if (isOpen) { layout(); render(); } });
        Proto.on("scenario", function (key) {
            if ((key === "dpr" || key === "letterbox" || key === "scale") && !$("view-snip").hidden) open();
        });
        Proto.on("focus-product", function () { if (isOpen) focusEl(st.sel ? selEl : root); });
    }

    return {
        init: init, open: open, props: props,
        hide: function () { if (isOpen) closeSilently(); },
        // For automated testers: the selection in physical pixels and the current fit.
        debug: function () { return isOpen ? { state: state(), sel: st.sel, mode: st.mode, fit: st.fit, imageWidth: ctl.imageWidth, imageHeight: ctl.imageHeight } : { state: "closed" }; }
    };
})();
