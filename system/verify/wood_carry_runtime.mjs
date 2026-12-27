// Run the existing allocation/lifecycle fixture against actual Luau modules.
import { readFileSync } from "node:fs";
const { LuauState } = await import(process.env.LUAU_WEB_MODULE || "luau-web");
const read = path => readFileSync(new URL("../../" + path, import.meta.url), "utf8");
const fixture = read("system/verify/wood_carry_m811.lua")
    .replace("table.freeze=function(t)return t end", "")
    .replace(/dofile\('([^']+)'\)/g, (_, path) => "(function()\n" + read(path) + "\nend)()");
const vm = await LuauState.createAsync({ print: console.log, warn: console.warn });
try { await vm.loadstring(fixture, "wood carry runtime", true)(); }
finally { vm.destroy(); }
