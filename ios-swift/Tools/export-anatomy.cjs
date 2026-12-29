/* Übernimmt die Muskelumrisse (Body Muscles, Apache-2.0) und den Lizenztext aus der Web-App.
 *   node ios-swift/Tools/export-anatomy.cjs */
"use strict";
const fs = require("node:fs"), path = require("node:path"), vm = require("node:vm");
const root = path.resolve(__dirname, "../.."), out = path.join(root, "ios-swift/App/Resources");
const source = fs.readFileSync(path.join(root, "muscle-map.js"), "utf8"), html = fs.readFileSync(path.join(root, "index.html"), "utf8");
const cut = (text, from, to) => { const a = text.indexOf(from); if (a < 0) throw Error(from); return text.slice(a, text.indexOf(to, a) + to.length); };
const shapes = vm.runInNewContext(`${cut(source, "const shapes = {", "\n  };")} shapes`);
const keys = vm.runInNewContext(`${cut(html, "const MUSCLES", "};")} MUSCLES`);
const regions = vm.runInNewContext(`${cut(html, "const BODY_MUSCLES_MAP=", "};")} BODY_MUSCLES_MAP`, { M: keys });
fs.writeFileSync(path.join(out, "anatomy.json"), JSON.stringify({ front: shapes.front, back: shapes.back, regions }) + "\n");
const notice = source.slice(source.indexOf("Body Muscles\nCopyright"), source.indexOf("*/")).trimEnd();
fs.writeFileSync(path.join(out, "BodyMuscles-LICENSE.txt"), notice + "\n");
console.log(shapes.front.length, shapes.back.length, Object.keys(regions).length, notice.length);
