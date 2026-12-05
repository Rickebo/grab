.pragma library
// SelectionMath: pure geometry for the snip overlay (requirements.md section 4.3).
// The same text (plus a leading ".pragma library" line) ships as client/qml/logic/SelectionMath.js.
//
// Terms: "physical" = pixels of the frozen frame (imageWidth x imageHeight); "logical" = window units.
// A fit is { s, dw, dh, ox, oy }: scale (logical per physical), displayed size, letterbox offset.
// A rect is { x, y, w, h } in whole physical pixels and is the source of truth for the selection.

var HANDLES = ["nw", "n", "ne", "e", "se", "s", "sw", "w"];

function clampNumber(v, lo, hi) {
    return Math.max(lo, Math.min(hi, v));
}

// Aspect-preserving fit of the frame into the window.
function fit(winW, winH, imgW, imgH) {
    if (!(winW > 0 && winH > 0 && imgW > 0 && imgH > 0))
        return { s: 1, dw: 0, dh: 0, ox: 0, oy: 0 };
    var s = Math.min(winW / imgW, winH / imgH);
    var dw = imgW * s;
    var dh = imgH * s;
    return { s: s, dw: dw, dh: dh, ox: (winW - dw) / 2, oy: (winH - dh) / 2 };
}

// One logical coordinate to a physical edge, clamped to the frame (letterbox is not selectable).
function toPhysical(p, origin, s, max) {
    return clampNumber(Math.round((p - origin) / s), 0, max);
}

function toLogical(v, origin, s) {
    return origin + v * s;
}

function makeRect(x, y, w, h) {
    return { x: x, y: y, w: w, h: h };
}

function sameRect(a, b) {
    return !!a && !!b && a.x === b.x && a.y === b.y && a.w === b.w && a.h === b.h;
}

function isValidRect(r, minPx) {
    return !!r && r.w >= minPx && r.h >= minPx;
}

function fullRect(imgW, imgH) {
    return makeRect(0, 0, imgW, imgH);
}

// Centered rect covering 50% of each frame dimension (first arrow key press).
function defaultRect(imgW, imgH) {
    var w = Math.round(imgW / 2);
    var h = Math.round(imgH / 2);
    return makeRect(Math.round((imgW - w) / 2), Math.round((imgH - h) / 2), w, h);
}

// Rect between two logical points (anchor and pointer). Edges are rounded, not sizes.
// With square = true the shorter side wins and the anchor corner stays fixed.
function rectFromDrag(f, imgW, imgH, ax, ay, bx, by, square) {
    var x0 = toPhysical(ax, f.ox, f.s, imgW);
    var y0 = toPhysical(ay, f.oy, f.s, imgH);
    var x1 = toPhysical(bx, f.ox, f.s, imgW);
    var y1 = toPhysical(by, f.oy, f.s, imgH);
    if (square) {
        var side = Math.min(Math.abs(x1 - x0), Math.abs(y1 - y0));
        x1 = x0 + (x1 < x0 ? -side : side);
        y1 = y0 + (y1 < y0 ? -side : side);
    }
    return makeRect(Math.min(x0, x1), Math.min(y0, y1), Math.abs(x1 - x0), Math.abs(y1 - y0));
}

// Move the whole rect; it clamps at the frame edge without changing size.
function moveRect(r, dx, dy, imgW, imgH) {
    return makeRect(clampNumber(r.x + dx, 0, Math.max(0, imgW - r.w)),
                    clampNumber(r.y + dy, 0, Math.max(0, imgH - r.h)), r.w, r.h);
}

// Keyboard resize from the bottom-right corner (top-left stays put).
function resizeFromBottomRight(r, dw, dh, imgW, imgH, minPx) {
    return makeRect(r.x, r.y,
                    clampNumber(r.w + dw, Math.min(minPx, imgW - r.x), imgW - r.x),
                    clampNumber(r.h + dh, Math.min(minPx, imgH - r.y), imgH - r.y));
}

// Keyboard: move the edge(s) a handle owns. Stops at the minimum size instead of flipping.
function nudgeHandle(r, handle, dx, dy, imgW, imgH, minPx) {
    var x0 = r.x, y0 = r.y, x1 = r.x + r.w, y1 = r.y + r.h;
    if (handle.indexOf("w") >= 0)
        x0 = clampNumber(x0 + dx, 0, x1 - minPx);
    if (handle.indexOf("e") >= 0)
        x1 = clampNumber(x1 + dx, x0 + minPx, imgW);
    if (handle.indexOf("n") >= 0)
        y0 = clampNumber(y0 + dy, 0, y1 - minPx);
    if (handle.indexOf("s") >= 0)
        y1 = clampNumber(y1 + dy, y0 + minPx, imgH);
    return makeRect(x0, y0, x1 - x0, y1 - y0);
}

// One axis of a pointer resize: fixed anchor edge, moving edge at the pointer. Returns
// [lo, hi, flipped]. The span never gets smaller than minPx and never leaves [0, max].
function spanFromEdges(anchor, moving, max, minPx, movingIsHigh) {
    var flipped = movingIsHigh ? moving < anchor : moving > anchor;
    var lo = Math.min(anchor, moving);
    var hi = Math.max(anchor, moving);
    if (hi - lo < minPx) {
        var growUp = movingIsHigh ? !flipped : flipped;
        if (growUp)
            hi = lo + minPx;
        else
            lo = hi - minPx;
        if (hi > max) {
            hi = max;
            lo = max - minPx;
        }
        if (lo < 0) {
            lo = 0;
            hi = Math.min(max, minPx);
        }
    }
    return [lo, hi, flipped];
}

// Pointer resize. px/py are physical pointer edges (already clamped to the frame).
// Dragging past the opposite edge flips the rect; the returned handle names the corner or
// edge that is now under the pointer. Result: { rect, handle }.
function dragHandle(r, handle, px, py, imgW, imgH, minPx) {
    var x0 = r.x, y0 = r.y, x1 = r.x + r.w, y1 = r.y + r.h;
    var horiz = handle.indexOf("w") >= 0 ? "w" : (handle.indexOf("e") >= 0 ? "e" : "");
    var vert = handle.indexOf("n") >= 0 ? "n" : (handle.indexOf("s") >= 0 ? "s" : "");
    var sx, sy;
    if (horiz === "e") {
        sx = spanFromEdges(x0, px, imgW, minPx, true);
        x0 = sx[0]; x1 = sx[1];
        if (sx[2]) horiz = "w";
    } else if (horiz === "w") {
        sx = spanFromEdges(x1, px, imgW, minPx, false);
        x0 = sx[0]; x1 = sx[1];
        if (sx[2]) horiz = "e";
    }
    if (vert === "s") {
        sy = spanFromEdges(y0, py, imgH, minPx, true);
        y0 = sy[0]; y1 = sy[1];
        if (sy[2]) vert = "n";
    } else if (vert === "n") {
        sy = spanFromEdges(y1, py, imgH, minPx, false);
        y0 = sy[0]; y1 = sy[1];
        if (sy[2]) vert = "s";
    }
    return { rect: makeRect(x0, y0, x1 - x0, y1 - y0), handle: vert + horiz };
}

// Arguments for controller.confirm(): logical coordinates relative to the displayed image.
// Each edge is moved CONFIRM_INSET physical pixels into the selection, so that core recovers
// the physical rect exactly whether it rounds each value or takes floor(left)/ceil(right),
// and floating-point noise can never push an edge across a pixel boundary.
var CONFIRM_INSET = 0.001;

function confirmArgs(r, f) {
    return [(r.x + CONFIRM_INSET) * f.s, (r.y + CONFIRM_INSET) * f.s,
            (r.w - 2 * CONFIRM_INSET) * f.s, (r.h - 2 * CONFIRM_INSET) * f.s, f.dw, f.dh];
}

// What core computes from confirm() arguments when it rounds each value (requirements.md 4.3).
function coreCrop(args, imgW, imgH) {
    return makeRect(Math.round(args[0] * imgW / args[4]), Math.round(args[1] * imgH / args[5]),
                    Math.round(args[2] * imgW / args[4]), Math.round(args[3] * imgH / args[5]));
}

// What core computes when it takes the smallest pixel rect covering the selection:
// floor(left/top), ceil(right/bottom), each clamped to the frame (the current C++ behavior).
function coreCropCover(args, imgW, imgH) {
    var x0 = Math.floor(clampNumber(args[0] / args[4], 0, 1) * imgW);
    var y0 = Math.floor(clampNumber(args[1] / args[5], 0, 1) * imgH);
    var x1 = Math.ceil(clampNumber((args[0] + args[2]) / args[4], 0, 1) * imgW);
    var y1 = Math.ceil(clampNumber((args[1] + args[3]) / args[5], 0, 1) * imgH);
    return makeRect(x0, y0, x1 - x0, y1 - y0);
}

// The selection in window logical coordinates (for drawing).
function logicalRect(r, f) {
    return makeRect(f.ox + r.x * f.s, f.oy + r.y * f.s, r.w * f.s, r.h * f.s);
}

// Readout text, always physical pixels, U+00D7 between the numbers.
function readoutText(r) {
    return r.w + " × " + r.h;
}

function positionText(r) {
    return r.x + ", " + r.y;
}

function handleName(handle) {
    switch (handle) {
    case "nw": return qsTr("Top-left corner handle");
    case "n": return qsTr("Top edge handle");
    case "ne": return qsTr("Top-right corner handle");
    case "e": return qsTr("Right edge handle");
    case "se": return qsTr("Bottom-right corner handle");
    case "s": return qsTr("Bottom edge handle");
    case "sw": return qsTr("Bottom-left corner handle");
    case "w": return qsTr("Left edge handle");
    }
    return "";
}

// Where a handle sits on the rect, as fractions of its width and height.
function handleAnchor(handle) {
    return {
        fx: handle.indexOf("w") >= 0 ? 0 : (handle.indexOf("e") >= 0 ? 1 : 0.5),
        fy: handle.indexOf("n") >= 0 ? 0 : (handle.indexOf("s") >= 0 ? 1 : 0.5)
    };
}

function handleBoxes(rect) {
    return HANDLES.map(function (handle) {
        var anchor = handleAnchor(handle);
        return makeRect(rect.x + rect.w * anchor.fx - 12, rect.y + rect.h * anchor.fy - 12, 24, 24);
    });
}

function overlaps(a, b) {
    return a.x < b.x + b.w && b.x < a.x + a.w && a.y < b.y + b.h && b.y < a.y + a.h;
}

// Top-left position for a floating panel of size pw x ph docked to the logical rect `lr`
// inside a window of winW x winH: below the rect, else above, else inside its bottom edge.
// `gap` is the margin to the window edge. `clear` is the distance kept from the rect's edge so
// that the panel never covers the resize handles (default: gap).
function dockPosition(lr, pw, ph, winW, winH, gap, clear, avoid) {
    var c = clear === undefined ? gap : clear;
    var x = clampNumber(lr.x + lr.w - pw, gap, Math.max(gap, winW - pw - gap));
    var y;
    if (lr.y + lr.h + c + ph <= winH - gap)
        y = lr.y + lr.h + c;
    else if (lr.y - c - ph >= gap)
        y = lr.y - c - ph;
    else
        y = Math.max(gap, Math.min(winH - ph - gap, lr.y + lr.h - ph - c));
    var preferred = { x: Math.round(x), y: Math.round(y) };
    if (!avoid || !avoid.length)
        return preferred;

    var maxX = Math.floor(winW - pw - gap);
    var maxY = Math.floor(winH - ph - gap);
    var xs = [preferred.x, gap, maxX];
    var ys = [preferred.y, gap, maxY];
    // A free placement can slide up to a window edge or an obstacle without
    // intersecting it. Use those edges instead of searching every pixel.
    avoid.forEach(function (item) {
        xs.push(Math.floor(item.x - pw), Math.ceil(item.x + item.w));
        ys.push(Math.floor(item.y - ph), Math.ceil(item.y + item.h));
    });
    for (var i = 0; i < ys.length; i++) {
        if (ys[i] < gap || ys[i] > maxY)
            continue;
        for (var j = 0; j < xs.length; j++) {
            if (xs[j] < gap || xs[j] > maxX)
                continue;
            var candidate = makeRect(xs[j], ys[i], pw, ph);
            if (!avoid.some(function (item) { return overlaps(candidate, item); }))
                return { x: candidate.x, y: candidate.y };
        }
    }
    return preferred;
}
