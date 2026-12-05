pragma Singleton
import QtQuick

// Design tokens (design/requirements.md section 5.4). Colors come from the system palette; the
// hex values are the fallbacks, used when `scheme` is forced to "light" or "dark".
QtObject {
    id: theme

    // "system": derive roles from the system palette. "light" / "dark": fixed fallback tokens.
    property string scheme: "system"
    // Multiplies every font size (tests and previews use 2.0 for the 200% check).
    property real textScale: 1.0
    // Durations become 0 and indeterminate indicators stop moving.
    property bool reducedMotion: false
    property bool highContrast: theme.platformHighContrast()

    readonly property SystemPalette sys: SystemPalette { colorGroup: SystemPalette.Active }
    readonly property bool fromSystem: scheme !== "light" && scheme !== "dark"
    readonly property bool dark: fromSystem ? luminance(sys.window) < 0.2 : scheme === "dark"

    // ---- color roles
    readonly property color bg: fromSystem ? sys.window : (dark ? "#1B1D21" : "#F6F7F9")
    readonly property color surface: fromSystem ? sys.base : (dark ? "#24272C" : "#FFFFFF")
    readonly property color text: fromSystem ? sys.windowText : (dark ? "#E8EAED" : "#1A1C1F")
    readonly property color surfaceAlt: fromSystem ? mix(bg, text, 0.06) : (dark ? "#2C3036" : "#EDEFF2")
    readonly property color textMuted: fromSystem ? readable(text, bg, 4.5, 0.38) : (dark ? "#A3A9B1" : "#5A6068")
    readonly property color border: fromSystem ? mix(bg, text, 0.16) : (dark ? "#3A3F46" : "#D5D9DE")
    readonly property color borderStrong: fromSystem ? readable(text, bg, 3.0, 0.55) : (dark ? "#737A85" : "#8A9099")
    readonly property color accent: fromSystem ? sys.highlight : (dark ? "#6EA1FF" : "#2563D9")
    readonly property color onAccent: fromSystem ? sys.highlightedText : (dark ? "#0B1A33" : "#FFFFFF")
    readonly property color success: dark ? "#5BC47B" : "#1E7B3A"
    readonly property color danger: dark ? "#FF8A80" : "#B3261E"
    readonly property color warning: dark ? "#FFC857" : "#8A5A00"
    // Focus ring: the accent, or the text color when the accent is too close to the background.
    readonly property color focusColor: contrast(accent, bg) >= 3.0 ? accent : text
    readonly property int focusWidth: highContrast ? 3 : 2

    // ---- snip overlay (fixed: must hold over any image)
    readonly property color scrim: Qt.rgba(0, 0, 0, highContrast ? 0.7 : (dark ? 0.55 : 0.45))
    readonly property color scrimBusy: Qt.rgba(0, 0, 0, highContrast ? 0.8 : (dark ? 0.70 : 0.62))
    readonly property color snipPill: Qt.rgba(0, 0, 0, highContrast ? 1.0 : 0.80)
    readonly property color snipPanel: highContrast ? "#000000" : Qt.rgba(0.07, 0.075, 0.086, 0.94)
    readonly property color snipText: "#FFFFFF"
    readonly property color snipTextMuted: "#C9CDD3"
    readonly property color snipBorder: Qt.rgba(1, 1, 1, 0.45)
    readonly property color snipSuccess: "#7BE09A"
    readonly property color snipDanger: "#FF9C94"
    readonly property color snipWarning: "#FFD166"

    // ---- typography
    readonly property real base: {
        var px = Qt.application.font.pixelSize;
        if (px <= 0) {
            var pt = Qt.application.font.pointSizeF;
            px = pt > 0 ? pt * 96 / 72 : 14;
        }
        return Math.round(Math.max(12, Math.min(18, px)) * textScale);
    }
    readonly property real fsCaption: Math.max(11, Math.round(base * 0.86))
    readonly property real fsBody: base
    readonly property real fsTitle: Math.round(base * 1.25)
    readonly property real fsHeading: Math.round(base * 1.5)
    readonly property real fsMono: Math.round(base * 0.93)
    readonly property string fontFamily: Qt.application.font.family
    // QML has no access to the system fixed font, so this is a per-platform choice.
    readonly property string monoFamily: Qt.platform.os === "windows" ? "Consolas"
                                       : (Qt.platform.os === "osx" || Qt.platform.os === "macos" ? "Menlo" : "monospace")

    // ---- spacing, radius, sizes
    readonly property int s1: 4
    readonly property int s2: 8
    readonly property int s3: 12
    readonly property int s4: 16
    readonly property int s5: 24
    readonly property int s6: 32
    readonly property int radiusControl: 6
    readonly property int radiusCard: 10
    readonly property int radiusHandle: 2
    readonly property real controlHeight: Math.max(32, Math.round(base * 2.3))
    readonly property real iconSize: Math.round(base * 1.15)

    // ---- motion
    readonly property int tFast: reducedMotion ? 0 : 120
    readonly property int tState: reducedMotion ? 0 : 180
    readonly property int tSwap: reducedMotion ? 0 : 240

    function mix(a: color, b: color, t: real): color {
        return Qt.rgba(a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t, 1);
    }

    function channel(v: real): real {
        return v <= 0.03928 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4);
    }

    // WCAG relative luminance.
    function luminance(c: color): real {
        return 0.2126 * channel(c.r) + 0.7152 * channel(c.g) + 0.0722 * channel(c.b);
    }

    // WCAG contrast ratio, 1..21.
    function contrast(a: color, b: color): real {
        var la = luminance(a), lb = luminance(b);
        return (Math.max(la, lb) + 0.05) / (Math.min(la, lb) + 0.05);
    }

    // `fg` blended toward `back` by `amount`, backing off until the result keeps `ratio` against `back`.
    function readable(fg: color, back: color, ratio: real, amount: real): color {
        var t = amount;
        var c = mix(fg, back, t);
        while (t > 0.02 && contrast(c, back) < ratio) {
            t -= 0.06;
            c = mix(fg, back, Math.max(0, t));
        }
        return c;
    }

    // Qt 6.10+ reports the platform contrast preference; older versions have no hint.
    function platformHighContrast(): bool {
        var a11y = member(Qt.styleHints, "accessibility");
        if (a11y === undefined || a11y === null)
            return false;
        var pref = member(a11y, "contrastPreference");
        return pref !== undefined && Number(pref) === 1;
    }

    // Dynamic lookup, so that a property missing in older Qt versions reads as undefined.
    function member(object: var, name: string): var {
        return object[name];
    }
}
