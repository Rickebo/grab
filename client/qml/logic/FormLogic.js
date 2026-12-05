.pragma library
// FormLogic: pure validation and wording for the Settings form (requirements.md section 4.5).
// The same text (plus a leading ".pragma library" line) ships as client/qml/logic/FormLogic.js.

// Without server info the only hard limit is the server's duration range (Go: 106751 days).
var RETENTION_HARD_MAX = 106751;
var TOKEN_MAX_LENGTH = 512;
var RETENTION_PRESETS = [0, 1, 7, 30, 90];

function isLocalHost(host) {
    var h = String(host).toLowerCase();
    if (h.charAt(0) === "[")
        h = h.slice(1, h.indexOf("]") > 0 ? h.indexOf("]") : h.length);
    if (h === "localhost" || h === "::1")
        return true;
    if (/\.(local|lan|home\.arpa)$/.test(h))
        return true;
    var m = /^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$/.exec(h);
    if (!m)
        return false;
    var a = Number(m[1]), b = Number(m[2]);
    return a === 127 || a === 10 || (a === 192 && b === 168) || (a === 172 && b >= 16 && b <= 31);
}

// Checks and tidies a server address. Never throws. Result:
//   value        normalized text (scheme added, trailing slashes removed) or the trimmed input
//   error        "" or a message; an error blocks Test and Save
//   warning      "" or a message; allowed, shown persistently
//   addedScheme  true when "https://" was put in front
//   scheme, host parsed parts ("" when invalid)
function checkServerUrl(text) {
    var out = { value: "", error: "", warning: "", addedScheme: false, scheme: "", host: "" };
    var t = String(text === undefined || text === null ? "" : text).trim();
    out.value = t;
    if (t === "") {
        out.error = qsTr("Enter the server address.");
        return out;
    }
    if (/\s/.test(t)) {
        out.error = qsTr("The address can't contain spaces.");
        return out;
    }
    if (!/^[A-Za-z][A-Za-z0-9+.\-]*:\/\//.test(t)) {
        t = "https://" + t;
        out.addedScheme = true;
    }
    var m = /^([A-Za-z][A-Za-z0-9+.\-]*):\/\/([^\/?#]*)([^?#]*)(\?[^#]*)?(#.*)?$/.exec(t);
    if (!m) {
        out.error = qsTr("Enter a valid address, like https://grab.example.lan");
        return out;
    }
    var scheme = m[1].toLowerCase();
    var authority = m[2];
    var path = m[3] || "";
    if (scheme !== "https" && scheme !== "http") {
        out.error = qsTr("Use an https:// or http:// address.");
        return out;
    }
    if (authority.indexOf("@") >= 0) {
        out.error = qsTr("Put the token in the token field, not the URL");
        return out;
    }
    if (m[4] !== undefined || m[5] !== undefined) {
        out.error = qsTr("Remove everything after the address (? or #)");
        return out;
    }
    var hm = /^(\[[0-9A-Fa-f:.]+\]|[^:\[\]]+)(?::(\d{1,5}))?$/.exec(authority);
    if (!hm || (hm[2] !== undefined && Number(hm[2]) > 65535)) {
        out.error = qsTr("Enter a valid address, like https://grab.example.lan");
        return out;
    }
    var host = hm[1].toLowerCase();
    path = path.replace(/\/+$/, "");
    out.scheme = scheme;
    out.host = host;
    out.value = scheme + "://" + host + (hm[2] !== undefined ? ":" + hm[2] : "") + path;
    if (scheme === "http" && !isLocalHost(host))
        out.warning = qsTr("This connection is not encrypted. Your token and files can be read on the network.");
    return out;
}

function checkToken(text) {
    var t = String(text === undefined || text === null ? "" : text);
    if (t === "")
        return qsTr("Enter the access token.");
    if (/\s/.test(t))
        return qsTr("The token can't contain spaces or line breaks.");
    if (t.length > TOKEN_MAX_LENGTH)
        return qsTr("The token is too long (512 characters at most).");
    return "";
}

function infoNumber(serverInfo, key) {
    if (!serverInfo || serverInfo[key] === undefined || serverInfo[key] === null)
        return -1;
    var n = Number(serverInfo[key]);
    return isFinite(n) && n >= 0 ? n : -1;
}

// Upper bound for retention: the server's maximum when known (and positive), else the hard limit.
function retentionMax(serverInfo) {
    var n = infoNumber(serverInfo, "maxRetentionDays");
    return n > 0 ? Math.floor(n) : RETENTION_HARD_MAX;
}

function retentionMaxKnown(serverInfo) {
    return infoNumber(serverInfo, "maxRetentionDays") > 0;
}

// Result: { value, clamped, note }.
function clampRetention(value, serverInfo) {
    var max = retentionMax(serverInfo);
    var n = Math.floor(Number(value));
    if (!isFinite(n) || n < 0)
        n = 0;
    if (n > max) {
        return {
            value: max, clamped: true,
            note: retentionMaxKnown(serverInfo)
                  ? qsTr("Server allows at most %1 days.").replace("%1", max)
                  : qsTr("grab allows at most %1 days.").replace("%1", max)
        };
    }
    return { value: n, clamped: false, note: "" };
}

function daysText(n) {
    return n === 1 ? qsTr("1 day") : qsTr("%1 days").replace("%1", n);
}

function retentionLabel(days, serverInfo) {
    if (days !== 0)
        return daysText(days);
    var d = infoNumber(serverInfo, "defaultRetentionDays");
    return d > 0 ? qsTr("Server default (%1)").replace("%1", daysText(d)) : qsTr("Server default");
}

function retentionSentence(days, serverInfo) {
    if (days === 0) {
        var d = infoNumber(serverInfo, "defaultRetentionDays");
        return d > 0 ? qsTr("New uploads follow the server default (%1).").replace("%1", daysText(d))
                     : qsTr("New uploads follow the server default.");
    }
    var pattern = retentionMaxKnown(serverInfo)
        ? qsTr("New uploads expire after %1 (server-enforced).")
        : qsTr("Request expiry after %1 for new uploads.");
    return pattern.replace("%1", daysText(days));
}

// Parses spin box text. "" or "Server default" is 0. Returns -1 when it is not a number.
function parseRetentionText(text) {
    var t = String(text).trim();
    if (t === "" || /^server default/i.test(t))
        return 0;
    var m = /^(\d{1,9})(\s*days?)?$/i.exec(t);
    return m ? Number(m[1]) : -1;
}

function formatBytes(bytes) {
    var n = Number(bytes);
    if (!isFinite(n) || n < 0)
        return "";
    var units = ["bytes", "KB", "MB", "GB", "TB"];
    var i = 0;
    while (n >= 1024 && i < units.length - 1) {
        n /= 1024;
        i++;
    }
    var rounded = n >= 100 || i === 0 ? Math.round(n) : Math.round(n * 10) / 10;
    return rounded + " " + units[i];
}

function maxSizeText(serverInfo) {
    var n = infoNumber(serverInfo, "maxUploadBytes");
    return n > 0 ? qsTr("Up to %1, reported by server").replace("%1", formatBytes(n))
                 : qsTr("Not known yet — run Test connection");
}

function encryptionText(urlCheck) {
    if (!urlCheck || urlCheck.scheme === "")
        return qsTr("HTTPS recommended");
    return urlCheck.scheme === "https" ? qsTr("Encrypted (HTTPS)") : qsTr("Not encrypted (HTTP)");
}

function archiveFileName(format) {
    return format === "tar.zst" ? "my-folder.tar.zst" : "my-folder.zip";
}

// Rows for the test result card: only the keys the server reported.
function serverInfoRows(serverInfo) {
    var rows = [];
    var d = infoNumber(serverInfo, "defaultRetentionDays");
    var m = infoNumber(serverInfo, "maxRetentionDays");
    var b = infoNumber(serverInfo, "maxUploadBytes");
    if (d > 0)
        rows.push({ key: "defaultRetentionDays", label: qsTr("Default retention"), value: daysText(d) });
    if (m > 0)
        rows.push({ key: "maxRetentionDays", label: qsTr("Longest retention"), value: daysText(m) });
    if (b > 0)
        rows.push({ key: "maxUploadBytes", label: qsTr("Largest upload"), value: formatBytes(b) });
    return rows;
}

function sameDraft(a, b) {
    return a.serverUrl === b.serverUrl && a.token === b.token
        && a.archiveFormat === b.archiveFormat && a.retentionDays === b.retentionDays;
}
