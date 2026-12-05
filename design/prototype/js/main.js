// Hash router: #launcher, #snip, #settings, #folder.
"use strict";
(function () {
    var VIEWS = ["launcher", "snip", "settings", "folder"];
    function route() {
        var name = location.hash.replace("#", "");
        if (VIEWS.indexOf(name) < 0) name = "launcher";
        VIEWS.forEach(function (v) { Proto.$("view-" + v).hidden = v !== name; });
        document.title = { launcher: "grab UI prototype", snip: "Snip overlay · grab prototype",
                           settings: "Settings · grab prototype", folder: "Folder upload · grab prototype" }[name];
        if (name === "snip") Snip.open(); else Snip.hide();
        if (name === "settings") Settings.ensureOpen();
        if (name === "folder") Folder.refresh();
        if (name === "launcher") Proto.$("launcher-h").setAttribute("tabindex", "-1");
    }
    Proto.init();
    Snip.init();
    Settings.init();
    Folder.init();
    window.addEventListener("hashchange", route);
    route();
})();
