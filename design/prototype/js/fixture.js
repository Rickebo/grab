// Draws the fixture "frozen desktop" into a canvas of imageWidth x imageHeight physical pixels.
// k is the simulated device scale factor: the desktop is laid out in logical units and every
// stroke is k physical pixels wide, as on a real scaled display.
"use strict";
var Fixture = (function () {
    function win(ctx, k, x, y, w, h, title, dark) {
        ctx.fillStyle = "rgba(0,0,0,.28)";
        ctx.fillRect((x + 6) * k, (y + 10) * k, w * k, h * k);
        ctx.fillStyle = dark ? "#000000" : "#FFFFFF";
        ctx.fillRect(x * k, y * k, w * k, h * k);
        ctx.fillStyle = dark ? "#1E2227" : "#E4E7EB";
        ctx.fillRect(x * k, y * k, w * k, 30 * k);
        ctx.fillStyle = dark ? "#D7DBE0" : "#30343A";
        ctx.font = "600 " + 13 * k + "px system-ui, sans-serif";
        ctx.textBaseline = "middle";
        ctx.fillText(title, (x + 12) * k, (y + 15) * k);
        ["#E0645C", "#E2B13C", "#58B368"].forEach(function (c, i) {
            ctx.fillStyle = c;
            ctx.beginPath();
            ctx.arc((x + w - 18 - i * 20) * k, (y + 15) * k, 5.5 * k, 0, Math.PI * 2);
            ctx.fill();
        });
        ctx.strokeStyle = dark ? "#3A3F46" : "#9AA1AA";
        ctx.lineWidth = k;
        ctx.strokeRect(x * k + k / 2, y * k + k / 2, w * k - k, h * k - k);
    }

    function draw(canvas, imgW, imgH, k) {
        canvas.width = imgW;
        canvas.height = imgH;
        var ctx = canvas.getContext("2d");
        var W = imgW / k, H = imgH / k;

        var g = ctx.createLinearGradient(0, 0, imgW, imgH);
        g.addColorStop(0, "#27496D"); g.addColorStop(.55, "#3F7A8C"); g.addColorStop(1, "#D9A05B");
        ctx.fillStyle = g;
        ctx.fillRect(0, 0, imgW, imgH);
        ctx.fillStyle = "rgba(255,255,255,.07)";
        for (var i = 0; i < 5; i++) {
            ctx.beginPath();
            ctx.arc((W * (.15 + i * .2)) * k, (H * (.75 - (i % 2) * .3)) * k, (120 + i * 40) * k, 0, Math.PI * 2);
            ctx.fill();
        }

        // File manager
        var fx = Math.round(W * .06), fy = Math.round(H * .10), fw = Math.round(Math.min(520, W * .44)), fh = Math.round(Math.min(340, H * .5));
        win(ctx, k, fx, fy, fw, fh, "Home — Files", false);
        ctx.fillStyle = "#F1F3F5";
        ctx.fillRect(fx * k, (fy + 30) * k, 120 * k, (fh - 30) * k);
        ctx.font = 12 * k + "px system-ui, sans-serif";
        ["Home", "Documents", "Downloads", "Pictures", "my-folder"].forEach(function (name, n) {
            ctx.fillStyle = n === 4 ? "#2563D9" : "#30343A";
            ctx.fillText(name, (fx + 14) * k, (fy + 52 + n * 24) * k);
        });
        for (var r = 0; r < 3; r++) {
            for (var c = 0; c < 4; c++) {
                var ix = fx + 144 + c * 92, iy = fy + 50 + r * 92;
                if (ix + 64 > fx + fw || iy + 80 > fy + fh) continue;
                ctx.fillStyle = (r + c) % 3 === 0 ? "#E2B13C" : "#5B8DEF";
                ctx.fillRect(ix * k, (iy + 8) * k, 56 * k, 40 * k);
                ctx.fillRect(ix * k, iy * k, 24 * k, 10 * k);
                ctx.fillStyle = "#30343A";
                ctx.fillText("item " + (r * 4 + c + 1), ix * k, (iy + 64) * k);
            }
        }

        // Terminal (pure black background: contrast test for the selection chrome)
        var tx = Math.round(W * .42), ty = Math.round(H * .42), tw = Math.round(Math.min(480, W * .5)), th = Math.round(Math.min(280, H * .42));
        win(ctx, k, tx, ty, tw, th, "Terminal", true);
        ctx.font = 12 * k + "px ui-monospace, monospace";
        ["$ grab upload ~/my-folder", "archiving my-folder (zip)…", "uploading my-folder.zip (4.2 MB)…",
         "https://grab.home.lan/f/k3Tq9x/my-folder.zip", "$ _"].forEach(function (line, n) {
            ctx.fillStyle = n === 3 ? "#7BE09A" : "#D7DBE0";
            ctx.fillText(line, (tx + 12) * k, (ty + 52 + n * 20) * k);
        });

        // Document (pure white page with a 1-physical-pixel ruler: shows pixel accuracy in the magnifier)
        var dx = Math.round(W * .56), dy = Math.round(H * .06), dw = Math.round(Math.min(360, W * .38)), dh = Math.round(Math.min(250, H * .32));
        win(ctx, k, dx, dy, dw, dh, "notes.txt", false);
        ctx.fillStyle = "#1A1C1F";
        ctx.font = "600 " + 15 * k + "px system-ui, sans-serif";
        ctx.fillText("Homelab notes", (dx + 16) * k, (dy + 56) * k);
        ctx.fillStyle = "#5A6068";
        for (var l = 0; l < 6; l++)
            ctx.fillRect((dx + 16) * k, (dy + 78 + l * 16) * k, (dw - 32 - (l % 3) * 40) * k, 6 * k);
        for (var p = 0; p < Math.floor((dw - 32) * k / 2); p++) {
            ctx.fillStyle = p % 10 === 0 ? "#B3261E" : "#1A1C1F";
            ctx.fillRect((dx + 16) * k + p * 2, (dy + dh - 30) * k, 1, (p % 10 === 0 ? 12 : 6) * k);
        }

        // Panel
        ctx.fillStyle = "rgba(20,22,26,.92)";
        ctx.fillRect(0, (H - 44) * k, imgW, 44 * k);
        for (var a = 0; a < 6; a++) {
            ctx.fillStyle = ["#5B8DEF", "#E2B13C", "#58B368", "#E0645C", "#9B7BEA", "#D7DBE0"][a];
            ctx.fillRect((14 + a * 40) * k, (H - 34) * k, 24 * k, 24 * k);
        }
        ctx.fillStyle = "#FFFFFF";
        ctx.font = 13 * k + "px system-ui, sans-serif";
        ctx.textAlign = "right";
        ctx.fillText("16:45", (W - 16) * k, (H - 22) * k);
        ctx.textAlign = "left";
    }
    return { draw: draw };
})();
