import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
const { LuauState } = await import(process.env.LUAU_WEB_MODULE || "luau-web");
const base = new URL("../../", import.meta.url);
const read = p => readFileSync(new URL(p, base), "utf8");
const vm = await LuauState.createAsync({ print: console.log });
try {
    const grid = read("src/client/world/BoundaryHexGrid.luau");
    for (const p of ["src/client/world/BoundaryHexGrid.luau","src/client/world/BoundaryForceFieldController.luau",
        "src/client/combat/BowShotVisualController.luau","src/client/init.client.luau"]) {
        vm.loadstring(read(p),p,true);
    }
    await vm.loadstring("local Grid=(function()\n"+grid+"\nend)()\n"+`
local tiles=Grid.Build(4,0.72,0.065)
assert(#tiles==61)
local counts={0,0,0,0,0}
local byKey={}
for _,tile in ipairs(tiles) do
    counts[tile.ring+1]+=1
    local key=tostring(tile.q)..":"..tostring(tile.r)
    assert(not byKey[key])
    byKey[key]=tile
end
for i,expected in ipairs({1,6,12,18,24}) do assert(counts[i]==expected) end
assert(byKey["0:0"].x==0 and byKey["0:0"].y==0)
for _,tile in ipairs(tiles) do
    local neighbors=0
    for _,delta in ipairs({{1,0},{1,-1},{0,-1},{-1,0},{-1,1},{0,1}}) do
        if byKey[tostring(tile.q+delta[1])..":"..tostring(tile.r+delta[2])] then neighbors+=1 end
    end
    assert(neighbors>=3, "No dangling tips")
end
local expected=math.sqrt(3)*(0.72+0.065)
assert(math.abs(byKey["1:0"].x-expected)<1e-8)
print("Boundary field grid: 61 tiles, complete rings; source syntax PASS")
`, "boundary grid", true)();
} finally { vm.destroy(); }
