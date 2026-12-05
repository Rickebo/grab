import QtQuick
import QtTest
import "../logic/SelectionMath.js" as SelectionMath

// Geometry and DPI rules (design/requirements.md section 4.3, criteria DPI-01..06).
TestCase {
    name: "SelectionMath"

    // Deterministic pseudo-random numbers so that failures reproduce.
    property int seed: 12345

    function rnd(): real {
        seed = (seed * 1103515245 + 12345) % 2147483648;
        return seed / 2147483648;
    }

    function rndInt(lo: int, hi: int): int {
        return lo + Math.floor(rnd() * (hi - lo + 1));
    }

    function test_fit_data() {
        return [
            { tag: "scale 1", win: [1920, 1080], img: [1920, 1080], s: 1, d: [1920, 1080], o: [0, 0] },
            { tag: "scale 1.25", win: [2048, 1152], img: [2560, 1440], s: 0.8, d: [2048, 1152], o: [0, 0] },
            { tag: "scale 1.5", win: [2560, 1440], img: [3840, 2160], s: 1 / 1.5, d: [2560, 1440], o: [0, 0] },
            { tag: "scale 2", win: [1920, 1080], img: [3840, 2160], s: 0.5, d: [1920, 1080], o: [0, 0] },
            { tag: "letterbox (DPI-04)", win: [1600, 1000], img: [1920, 1080], s: 1600 / 1920, d: [1600, 900], o: [0, 50] },
            { tag: "pillarbox", win: [1600, 900], img: [1200, 900], s: 1, d: [1200, 900], o: [200, 0] }
        ];
    }

    function test_fit(data) {
        var f = SelectionMath.fit(data.win[0], data.win[1], data.img[0], data.img[1]);
        fuzzyCompare(f.s, data.s, 1e-9);
        fuzzyCompare(f.dw, data.d[0], 1e-6);
        fuzzyCompare(f.dh, data.d[1], 1e-6);
        fuzzyCompare(f.ox, data.o[0], 1e-6);
        fuzzyCompare(f.oy, data.o[1], 1e-6);
    }

    function test_fitWithoutImageIsHarmless() {
        var f = SelectionMath.fit(800, 600, 0, 0);
        compare(f.dw, 0);
        compare(f.s, 1);
    }

    // DPI-01: 2560x1440 frame at scale 1.25, drag logical (100,100) -> (900,500).
    function test_dragAtScale125() {
        var f = SelectionMath.fit(2048, 1152, 2560, 1440);
        var r = SelectionMath.rectFromDrag(f, 2560, 1440, 100, 100, 900, 500, false);
        compare([r.x, r.y, r.w, r.h], [125, 125, 1000, 500]);
        compare(SelectionMath.readoutText(r), "1000 × 500");
    }

    function test_dragInAnyDirectionNormalizes() {
        var f = SelectionMath.fit(1000, 1000, 1000, 1000);
        var r = SelectionMath.rectFromDrag(f, 1000, 1000, 600, 500, 200, 100, false);
        compare([r.x, r.y, r.w, r.h], [200, 100, 400, 400]);
    }

    function test_squareDrag() {
        var f = SelectionMath.fit(1000, 1000, 1000, 1000);
        var r = SelectionMath.rectFromDrag(f, 1000, 1000, 100, 100, 400, 250, true);
        compare([r.x, r.y, r.w, r.h], [100, 100, 150, 150]);
        r = SelectionMath.rectFromDrag(f, 1000, 1000, 400, 400, 100, 300, true);
        compare([r.x, r.y, r.w, r.h], [300, 300, 100, 100]);
    }

    // DPI-02: 3840x2160 at scale 1.5, three Right presses move x by 3 px = 2.0 logical px.
    function test_nudgeAtScale150() {
        var f = SelectionMath.fit(2560, 1440, 3840, 2160);
        var r = SelectionMath.makeRect(300, 200, 600, 400);
        var before = SelectionMath.logicalRect(r, f).x;
        for (var i = 0; i < 3; i++)
            r = SelectionMath.moveRect(r, 1, 0, 3840, 2160);
        compare(r.x, 303);
        compare(r.w, 600);
        fuzzyCompare(SelectionMath.logicalRect(r, f).x - before, 2.0, 0.01);
    }

    // DPI-04: letterboxed frame; a press in the bar clamps to the image edge.
    function test_letterboxClamps() {
        var f = SelectionMath.fit(1600, 1000, 1920, 1080);
        compare(SelectionMath.toPhysical(20, f.oy, f.s, 1080), 0);
        compare(SelectionMath.toPhysical(990, f.oy, f.s, 1080), 1080);
        compare(SelectionMath.toPhysical(50, f.oy, f.s, 1080), 0);
        compare(SelectionMath.toPhysical(500, f.oy, f.s, 1080), 540);
        var r = SelectionMath.rectFromDrag(f, 1920, 1080, 0, 0, 1600, 1000, false);
        compare([r.x, r.y, r.w, r.h], [0, 0, 1920, 1080]);
    }

    // DPI-03: for many rects and scale factors, both ways core may crop return the rect exactly.
    function test_confirmArgsRoundTrip_data() {
        return [
            { tag: "dpr 1", dpr: 1 }, { tag: "dpr 1.25", dpr: 1.25 }, { tag: "dpr 1.5", dpr: 1.5 },
            { tag: "dpr 1.75", dpr: 1.75 }, { tag: "dpr 2", dpr: 2 }, { tag: "dpr 3", dpr: 3 }
        ];
    }

    function test_confirmArgsRoundTrip(data) {
        var iw = 3840, ih = 2160;
        var failures = 0;
        for (var n = 0; n < 10000 && failures === 0; n++) {
            // Odd window sizes and letterboxing included.
            var f = n % 3 === 0 ? SelectionMath.fit(iw / data.dpr, ih / data.dpr, iw, ih)
                                : SelectionMath.fit(rndInt(800, 3000), rndInt(600, 2000), iw, ih);
            var x = rndInt(0, iw - 4), y = rndInt(0, ih - 4);
            var r = SelectionMath.makeRect(x, y, rndInt(4, iw - x), rndInt(4, ih - y));
            var args = SelectionMath.confirmArgs(r, f);
            if (!SelectionMath.sameRect(SelectionMath.coreCrop(args, iw, ih), r)
                    || !SelectionMath.sameRect(SelectionMath.coreCropCover(args, iw, ih), r)) {
                failures++;
                fail("round trip failed for " + JSON.stringify(r) + " fit " + JSON.stringify(f));
            }
        }
        compare(failures, 0);
    }

    function test_confirmArgsAreRelativeToTheImage() {
        var f = SelectionMath.fit(1600, 1000, 1920, 1080);     // offset (0, 50)
        var a = SelectionMath.confirmArgs(SelectionMath.makeRect(0, 0, 1920, 1080), f);
        verify(a[0] >= 0 && a[0] < 0.01);
        verify(a[1] >= 0 && a[1] < 0.01);                       // no letterbox offset in the arguments
        fuzzyCompare(a[2], 1600, 0.01);
        fuzzyCompare(a[3], 900, 0.01);
        compare(a[4], 1600);
        compare(a[5], 900);
    }

    // DPI-05: drags that end outside the window stay inside the frame with positive size order.
    function test_randomDragsStayInFrame() {
        var iw = 2560, ih = 1440;
        var f = SelectionMath.fit(2048, 1152, iw, ih);
        for (var n = 0; n < 1000; n++) {
            var r = SelectionMath.rectFromDrag(f, iw, ih, rndInt(0, 2048), rndInt(0, 1152),
                                               rndInt(-3000, 6000), rndInt(-3000, 6000), n % 4 === 0);
            verify(r.x >= 0 && r.y >= 0 && r.w >= 0 && r.h >= 0);
            verify(r.x + r.w <= iw && r.y + r.h <= ih);
        }
    }

    function test_moveClampsWithoutShrinking() {
        var r = SelectionMath.moveRect(SelectionMath.makeRect(10, 10, 100, 50), -500, -500, 1000, 800);
        compare([r.x, r.y, r.w, r.h], [0, 0, 100, 50]);
        r = SelectionMath.moveRect(r, 5000, 5000, 1000, 800);
        compare([r.x, r.y, r.w, r.h], [900, 750, 100, 50]);
    }

    function test_resizeFromBottomRight() {
        var r = SelectionMath.makeRect(100, 100, 200, 100);
        r = SelectionMath.resizeFromBottomRight(r, 1, 0, 1000, 800, 4);
        compare([r.x, r.y, r.w, r.h], [100, 100, 201, 100]);
        r = SelectionMath.resizeFromBottomRight(r, -1000, -1000, 1000, 800, 4);
        compare([r.w, r.h], [4, 4]);                            // never below the minimum
        r = SelectionMath.resizeFromBottomRight(r, 5000, 5000, 1000, 800, 4);
        compare([r.x, r.y, r.w, r.h], [100, 100, 900, 700]);    // stops at the frame edge
    }

    function test_nudgeHandleMovesOnlyItsEdges() {
        var r = SelectionMath.makeRect(100, 100, 200, 100);
        var e = SelectionMath.nudgeHandle(r, "e", 10, 10, 1000, 800, 4);
        compare([e.x, e.y, e.w, e.h], [100, 100, 210, 100]);
        var nw = SelectionMath.nudgeHandle(r, "nw", -10, -1, 1000, 800, 4);
        compare([nw.x, nw.y, nw.w, nw.h], [90, 99, 210, 101]);
        var stop = SelectionMath.nudgeHandle(r, "w", 5000, 0, 1000, 800, 4);
        compare([stop.x, stop.w], [296, 4]);                    // stops at the minimum, no flip
    }

    // SNIP-10: dragging the SE handle past the NW corner flips with positive width and height.
    function test_dragHandleFlips() {
        var r = SelectionMath.makeRect(400, 300, 200, 100);
        var out = SelectionMath.dragHandle(r, "se", 250, 200, 1000, 800, 4);
        compare([out.rect.x, out.rect.y, out.rect.w, out.rect.h], [250, 200, 150, 100]);
        compare(out.handle, "nw");
        out = SelectionMath.dragHandle(r, "w", 900, 0, 1000, 800, 4);
        compare([out.rect.x, out.rect.y, out.rect.w, out.rect.h], [600, 300, 300, 100]);
        compare(out.handle, "e");
        out = SelectionMath.dragHandle(r, "n", 0, 350, 1000, 800, 4);
        compare([out.rect.x, out.rect.y, out.rect.w, out.rect.h], [400, 350, 200, 50]);
    }

    function test_dragHandleKeepsMinimum() {
        var r = SelectionMath.makeRect(400, 300, 200, 100);
        var out = SelectionMath.dragHandle(r, "se", 401, 301, 1000, 800, 4);
        compare([out.rect.x, out.rect.y, out.rect.w, out.rect.h], [400, 300, 4, 4]);
        out = SelectionMath.dragHandle(SelectionMath.makeRect(996, 796, 4, 4), "nw", 1000, 800, 1000, 800, 4);
        verify(out.rect.w >= 4 && out.rect.h >= 4);
        verify(out.rect.x + out.rect.w <= 1000 && out.rect.y + out.rect.h <= 800);
    }

    function test_defaultAndFullRect() {
        var d = SelectionMath.defaultRect(2560, 1440);
        compare([d.x, d.y, d.w, d.h], [640, 360, 1280, 720]);
        var full = SelectionMath.fullRect(2560, 1440);
        compare(SelectionMath.readoutText(full), "2560 × 1440");   // DPI-06
    }

    function test_validity() {
        verify(!SelectionMath.isValidRect(null, 4));
        verify(!SelectionMath.isValidRect(SelectionMath.makeRect(0, 0, 3, 100), 4));
        verify(SelectionMath.isValidRect(SelectionMath.makeRect(0, 0, 4, 4), 4));
    }

    function test_handleNames() {
        compare(SelectionMath.HANDLES, ["nw", "n", "ne", "e", "se", "s", "sw", "w"]);
        for (var i = 0; i < SelectionMath.HANDLES.length; i++)
            verify(SelectionMath.handleName(SelectionMath.HANDLES[i]) !== "");
        compare(SelectionMath.handleName("nw"), "Top-left corner handle");
    }

    function test_dockPosition() {
        var below = SelectionMath.dockPosition(SelectionMath.makeRect(100, 100, 400, 200), 300, 50, 1000, 800, 8);
        compare([below.x, below.y], [200, 308]);
        var above = SelectionMath.dockPosition(SelectionMath.makeRect(100, 500, 400, 290), 300, 50, 1000, 800, 8);
        compare(above.y, 442);
        var inside = SelectionMath.dockPosition(SelectionMath.makeRect(0, 0, 1000, 800), 300, 50, 1000, 800, 8);
        verify(inside.y + 50 <= 800 && inside.x + 300 <= 1000);
        // With a handle clearance the panel keeps that distance from the edge it docks to.
        compare(SelectionMath.dockPosition(SelectionMath.makeRect(100, 100, 400, 200), 300, 50, 1000, 800, 8, 16).y, 316);
        compare(SelectionMath.dockPosition(SelectionMath.makeRect(100, 500, 400, 290), 300, 50, 1000, 800, 8, 16).y, 434);
        compare(SelectionMath.dockPosition(SelectionMath.makeRect(0, 0, 1000, 800), 300, 50, 1000, 800, 8, 16).y, 734);
    }
}
