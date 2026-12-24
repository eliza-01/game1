"""Single equipment grade band policy. Names are classification; item gates stay by level."""
from pathlib import Path
from functools import lru_cache
import json, math

ROOT=Path(__file__).resolve().parents[3]
SOURCE="config/balance/equipment-grades.json"
LUA="src/shared/balance/EquipmentGrade.luau"
JS="system/control-center/static/equipment-grade.js"

@lru_cache(maxsize=8)
def load(root=ROOT):
    data=json.loads((Path(root)/SOURCE).read_text(encoding="utf-8"))
    if data["schemaVersion"]!=1 or len(data["bands"])!=8:raise ValueError("Invalid equipment grade policy")
    return data

def band(level,root=ROOT):
    doc=load(Path(root))
    return max(0,min(len(doc["bands"])-1,math.floor(level/doc["bandSize"])))

def grade(level,root=ROOT):
    doc=load(Path(root));i=band(level,root)
    return doc["bands"][i]["grade"]+("+" if i>=doc["plusFromBand"] and level%doc["bandSize"]>=doc["plusAt"] else ""),max(1,i*doc["bandSize"])

def max_fish_tier(level,root=ROOT):
    return load(Path(root))["bands"][band(level,root)]["maxFishTier"]

def compiled_lua(doc):
    names=", ".join(json.dumps(b["grade"]) for b in doc["bands"])
    colors=", ".join(json.dumps(b["color"]) for b in doc["bands"])
    fish=", ".join(str(b["maxFishTier"]) for b in doc["bands"])
    size=doc["bandSize"];plus=doc["plusFromBand"]+1;at=doc["plusAt"]
    return f"""--!strict
-- Generated from config/balance/equipment-grades.json.
-- Grade D begins at level 1; requirement remains the item's established level band.
local Grade = {{}}
local names = {{{names}}}
local colors = {{{colors}}}
local fish = {{{fish}}}
local function index(level: number): number
    return math.clamp(math.floor(level / {size}) + 1, 1, #names)
end
function Grade.ForLevel(level: number): (string, number)
    local band = index(level)
    local plus = band >= {plus} and level % {size} >= {at}
    return names[band] .. (if plus then "+" else ""), math.max(1, (band - 1) * {size})
end
function Grade.Color(level: number): Color3
    return Color3.fromHex(colors[index(level)])
end
function Grade.MaxFishTier(level: number): number
    return fish[index(level)]
end
return table.freeze(Grade)
"""

def compiled_js(doc):
    names=json.dumps([b["grade"] for b in doc["bands"]],separators=(",",":"))
    colors=json.dumps([b["color"] for b in doc["bands"]],separators=(",",":"))
    fish=json.dumps([b["maxFishTier"] for b in doc["bands"]],separators=(",",":"))
    return f"""/* Generated from config/balance/equipment-grades.json. */
(()=>{{
const names={names},colors={colors},fish={fish};
window.game1EquipmentGrade=level=>{{const band=Math.max(0,Math.min(names.length-1,Math.floor(level/{doc["bandSize"]})));return {{name:names[band]+(band>={doc["plusFromBand"]}&&level%{doc["bandSize"]}>={doc["plusAt"]}?'+':''),required:Math.max(1,band*{doc["bandSize"]}),color:colors[band],maxFishTier:fish[band]}}}};
}})();
"""

def export(root=ROOT):
    root=Path(root);doc=load(root)
    (root/LUA).write_text(compiled_lua(doc),encoding="utf-8")
    (root/JS).write_text(compiled_js(doc),encoding="utf-8")

def verify(root=ROOT):
    root=Path(root);doc=load(root)
    for path,text in ((LUA,compiled_lua(doc)),(JS,compiled_js(doc))):
        if (root/path).read_text(encoding="utf-8")!=text:raise ValueError("Stale grade policy: "+path)
