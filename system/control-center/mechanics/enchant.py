"""Named visual enchant presets. One authored catalog; no combat effects."""
import json, math, re, uuid, os
from tempfile import NamedTemporaryFile
from collections import OrderedDict
from pathlib import Path
from threading import RLock
from .settings import _atomic

ROOT=Path(__file__).resolve().parents[3]
SCHEMA="config/mechanics/enchant-fx-schema.json"
SOURCE="config/mechanics/enchant-presets.json"
SCHEMA_OUTPUT="src/shared/weapon/EnchantFxSchema.luau"
OUTPUT="src/shared/weapon/EnchantPresetData.luau"
LOCK=RLock()
MAX_PRESETS=200
MAX_CATEGORIES=64
CATEGORY_ACTIONS=("category_create","category_rename","category_delete")
_RECEIPTS=OrderedDict()

def schema(root=ROOT):
    data=json.loads((root/SCHEMA).read_text(encoding="utf-8"))
    if data["schemaVersion"]!=1: raise ValueError("Invalid enchant schema")
    return data

def validate_settings(value,contract):
    defaults=contract["defaults"]
    if not isinstance(value,dict) or set(value)!=set(defaults): raise ValueError("Complete enchant settings required")
    result={}
    for field in contract["fields"]:
        key=field["key"];number=value[key]
        if type(number) not in (int,float) or not math.isfinite(number) or not field["min"]<=number<=field["max"] or (field.get("integer") and number%1):
            raise ValueError(f"{key}: expected {field['min']}..{field['max']}")
        result[key]=int(number) if field.get("integer") else number
    for key in ("flame","glow","particleSpeedAuto","flameBlink","light","lightColorAuto","spiral","spiralColorAuto"):
        if type(value[key]) is not bool: raise ValueError(f"{key}: expected boolean")
        result[key]=value[key]
    for key in ("flameColor","glowColor","lightColor","spiralColor"):
        color=value[key]
        if not isinstance(color,str) or not re.fullmatch(r"#[0-9a-fA-F]{6}",color): raise ValueError(f"{key}: expected #RRGGBB")
        result[key]=color.lower()
    if value["flameStyle"] not in contract["styles"]: raise ValueError("Unknown flame style")
    result["flameStyle"]=value["flameStyle"]
    mode=value["flameColorMode"];palette=value["flamePalette"]
    if mode not in contract["colorModes"]: raise ValueError("Unknown flame color mode")
    if not isinstance(palette,list) or not 1<=len(palette)<=contract["maxPaletteColors"] or any(not isinstance(c,str) or not re.fullmatch(r"#[0-9a-fA-F]{6}",c) for c in palette):
        raise ValueError("Flame palette must contain 1–6 #RRGGBB colors")
    result["flamePalette"]=[c.lower() for c in palette]
    if result["flamePalette"][0]!=result["flameColor"]: raise ValueError("Flame color must match the first palette color")
    result["flameColorMode"]=mode
    return result

def source_settings(value,contract):
    if not isinstance(value,dict):
        return value
    if "flamePalette" not in value and "flameColorMode" not in value:
        value=dict(value,flamePalette=[value.get("flameColor")],flameColorMode="basic")
    # Old saved presets retain their exact appearance; no effect is enabled
    # by migration. Partial spiral data is rejected instead of silently repaired.
    spiral={k:v for k,v in contract["defaults"].items() if k.startswith("spiral")}
    if not spiral.keys() & value.keys():
        value=dict(value,**spiral)
    return value

def validate_name(value):
    if not isinstance(value,str): raise ValueError("Preset name required")
    value=value.strip()
    if not 1<=len(value)<=64 or any(ord(c)<32 or ord(c)==127 for c in value): raise ValueError("Preset name must be 1–64 printable characters")
    return value

def validate_category_name(value):
    name=validate_name(value)
    if name.casefold() in ("all","uncategorized"):
        raise ValueError("Category name is reserved")
    return name


def load_categories(value):
    if not isinstance(value,list) or len(value)>MAX_CATEGORIES:
        raise ValueError("Invalid preset categories")
    ids=set();names=set();rows=[]
    for row in value:
        if not isinstance(row,dict): raise ValueError("Invalid category")
        id=row.get("id");name=validate_category_name(row.get("name"))
        if not isinstance(id,str) or not re.fullmatch(r"fxcat_[a-z0-9]{4,32}",id) or id in ids or name.casefold() in names:
            raise ValueError("Duplicate or invalid category")
        ids.add(id);names.add(name.casefold());rows.append(dict(id=id,name=name))
    return rows


def category_id(value,categories):
    if value is None or value=="": return None
    if not isinstance(value,str) or not any(row["id"]==value for row in categories):
        raise ValueError("Preset category not found")
    return value


def reorder_category(payload,data):
    """Reorder only slots belonging to one category; every other row stays put."""
    if "categoryId" not in payload: raise ValueError("Choose a category to reorder")
    category=category_id(payload["categoryId"],data["categories"])
    ids=payload.get("presetIds")
    rows=[row for row in data["presets"] if row["categoryId"]==category]
    by_id={row["id"]:row for row in rows}
    if not isinstance(ids,list) or len(ids)!=len(rows) or any(not isinstance(id,str) or id not in by_id for id in ids) or len(set(ids))!=len(ids):
        raise ValueError("Provide every preset in this category exactly once")
    ordered=iter(by_id[id] for id in ids)
    changed=ids!=[row["id"] for row in rows]
    if changed:
        data["presets"]=[next(ordered) if row["categoryId"]==category else row for row in data["presets"]]
    return changed


def mutate_category(action,payload,data):
    categories=data["categories"]
    id=payload.get("categoryId")
    if action=="category_create":
        if len(categories)>=MAX_CATEGORIES: raise ValueError("Category catalog is full")
        id="fxcat_"+uuid.uuid4().hex[:12]
        row=None
    else:
        row=next((x for x in categories if x["id"]==id),None)
        if row is None: raise ValueError("Preset category not found")
    if action=="category_delete":
        categories.remove(row)
        for preset in data["presets"]:
            if preset["categoryId"]==id: preset["categoryId"]=None
        return None
    name=validate_category_name(payload.get("name"))
    if any(x["name"].casefold()==name.casefold() and x["id"]!=id for x in categories):
        raise ValueError("Category name already exists")
    if row is None: categories.append(dict(id=id,name=name))
    else: row["name"]=name
    return id


def validate_presentation(value,contract):
    fields=contract["presentationFields"]
    if not isinstance(value,dict) or set(value)!={f["key"] for f in fields}: raise ValueError("Complete presentation settings required")
    result={}
    for field in fields:
        number=value[field["key"]]
        if type(number) not in (int,float) or not math.isfinite(number) or not field["min"]<=number<=field["max"] or (field.get("integer") and number%1):
            raise ValueError(f"{field['label']}: expected {field['min']}..{field['max']}")
        result[field["key"]]=int(number) if field.get("integer") else number
    return result


def validate_chances(value,contract):
    if not isinstance(value,list) or len(value)!=len(contract["defaultSuccessByRank"]):
        raise ValueError("Provide chances for every target rank +1 through +20")
    for rank,chance in enumerate(value,1):
        if type(chance) not in (int,float) or not math.isfinite(chance) or not 0<=chance<=100:
            raise ValueError(f"+{rank}: success chance must be 0..100")
    return value


def validate_failure_rank(value,contract):
    if type(value) is not int or not 0<=value<=len(contract["defaultSuccessByRank"]):
        raise ValueError("Failure rank must be an integer from 0 to 20")
    return value


def load(root=ROOT):
    root=Path(root)
    contract=schema(root)
    data=json.loads((root/SOURCE).read_text(encoding="utf-8"))
    if data.get("schemaVersion")!=1 or type(data.get("revision")) is not int or data["revision"]<1 or not isinstance(data.get("presets"),list) or len(data["presets"])>MAX_PRESETS: raise ValueError("Invalid enchant catalog")
    categories=load_categories(data.get("categories",[]))
    seen=set();names=set();rows=[]
    for row in data["presets"]:
        id=row.get("id");name=validate_name(row.get("name"))
        if not isinstance(id,str) or not re.fullmatch(r"enchant_[a-z0-9]{4,32}",id) or id in seen or name.casefold() in names: raise ValueError("Duplicate or invalid enchant preset")
        seen.add(id);names.add(name.casefold())
        rows.append(dict(id=id,name=name,categoryId=category_id(row.get("categoryId"),categories),settings=validate_settings(source_settings(row.get("settings"),contract),contract)))
    upgrade=data.get("upgrade",{"successByRank":contract["defaultSuccessByRank"],"failureRank":contract["defaultFailureRank"],"bindings":{}})
    if not isinstance(upgrade,dict) or set(upgrade)!={"successByRank","failureRank","bindings"}: raise ValueError("Invalid upgrade settings")
    validate_chances(upgrade["successByRank"],contract)
    validate_failure_rank(upgrade["failureRank"],contract)
    bindings=upgrade["bindings"]
    if not isinstance(bindings,dict) or len(bindings)>4096: raise ValueError("Invalid upgrade bindings")
    for slug,ranks in bindings.items():
        if not isinstance(slug,str) or not re.fullmatch(r"[a-z][a-z0-9_]{0,63}",slug) or not isinstance(ranks,dict) or not ranks: raise ValueError("Invalid weapon binding")
        for rank,preset_id in ranks.items():
            if not isinstance(rank,str) or rank not in map(str,range(1,21)) or not isinstance(preset_id,str) or preset_id not in seen: raise ValueError("Invalid rank or missing preset")
    presentation=validate_presentation(data.get("presentation",{f["key"]:f["default"] for f in contract["presentationFields"]}),contract)
    return dict(schemaVersion=1,revision=data["revision"],presets=rows,categories=categories,upgrade=upgrade,presentation=presentation)

def compiled(data,source):
    encoded=json.dumps(data,ensure_ascii=True,separators=(",",":"),sort_keys=True)
    # JSON string held in a Luau long literal, never executable author input.
    delim="="
    while "]"+delim+"]" in encoded: delim+="="
    return f"-- Generated from {source}. Edit Mechanics / Enchant.\nreturn game:GetService(\"HttpService\"):JSONDecode([{delim}[{encoded}]{delim}])\n"

def _projection_atomic(root,path,text):
    # Stage outside Rojo's watched src tree: transient files in watched
    # directories can crash Rojo 7.7.1 when the atomic rename is observed.
    target=root/path
    stage_dir=root/"config/mechanics"
    with NamedTemporaryFile(mode="w",encoding="utf-8",newline="\n",dir=stage_dir,delete=False) as f:
        f.write(text);f.flush();os.fsync(f.fileno());staged=Path(f.name)
    try: os.replace(staged,target)
    finally:
        if staged.exists(): staged.unlink()

def export(root=ROOT):
    root=Path(root)
    _projection_atomic(root,SCHEMA_OUTPUT,compiled(schema(root),SCHEMA))
    _projection_atomic(root,OUTPUT,compiled(load(root),SOURCE))

def verify(root=ROOT):
    root=Path(root)
    for path,data,source in ((SCHEMA_OUTPUT,schema(root),SCHEMA),(OUTPUT,load(root),SOURCE)):
        if (root/path).read_text(encoding="utf-8")!=compiled(data,source): raise ValueError("Enchant projection stale: "+path)

def snapshot(root=ROOT):
    return {"catalog":load(root),"schema":schema(root)}

def mutate(payload,root=ROOT):
    root=Path(root)
    if not isinstance(payload,dict): raise ValueError("Invalid enchant request")
    with LOCK:
        nonce=payload.get("nonce")
        receipt_key=None
        if nonce is not None:
            if not isinstance(nonce,str) or not re.fullmatch(r"[a-fA-F0-9-]{36}",nonce): raise ValueError("Invalid request nonce")
            receipt_key=(str(root.resolve()),nonce)
            fingerprint=json.dumps(payload,sort_keys=True,ensure_ascii=True,separators=(",",":"))
            if receipt_key in _RECEIPTS:
                prior,receipt=_RECEIPTS[receipt_key]
                if fingerprint!=prior: raise ValueError("Request nonce already used")
                return receipt
        data=load(root)
        action=payload.get("action")
        if action=="list": return {"catalog":data}
        if action not in ("save","delete","assign","settings","visual_settings","reorder_category",*CATEGORY_ACTIONS): raise ValueError("Unknown enchant action")
        expected=payload.get("expectedRevision")
        if type(expected) is not int: raise ValueError("Enchant presets changed elsewhere; refresh before saving")
        id=payload.get("id")
        row=next((x for x in data["presets"] if x["id"]==id),None)
        saved_category=None
        if action=="save":
            name=validate_name(payload.get("name"))
            values=validate_settings(payload.get("settings"),schema(root))
            same=row if id is not None else next((x for x in data["presets"] if x["name"].casefold()==name.casefold()),None)
            category=category_id(payload.get("categoryId",same["categoryId"] if same else None),data["categories"])
            if same and same["name"]==name and same["settings"]==values and same["categoryId"]==category:
                # The earlier request may have committed even if the response
                # was lost. Report the exact existing record, never write it again.
                result={"catalog":data,"savedId":same["id"],"savedCategoryId":None}
                if receipt_key:
                    _RECEIPTS[receipt_key]=(fingerprint,result)
                    while len(_RECEIPTS)>128:_RECEIPTS.popitem(last=False)
                return result
        if expected!=data["revision"]:
            raise ValueError("Enchant presets changed elsewhere; refresh before saving")
        if id is not None and row is None: raise ValueError("Preset not found")
        if action=="reorder_category":
            if not reorder_category(payload,data):
                return {"catalog":data,"savedId":None,"savedCategoryId":None}
        elif action in CATEGORY_ACTIONS:
            saved_category=mutate_category(action,payload,data)
        elif action=="delete":
            if row is None: raise ValueError("Preset not found")
            if any(id in ranks.values() for ranks in data["upgrade"]["bindings"].values()): raise ValueError("Preset is assigned to a weapon; remove assignments first")
            data["presets"].remove(row)
        elif action=="assign":
            slug=payload.get("weaponSlug"); rank=payload.get("rank"); preset_id=payload.get("presetId")
            if not isinstance(slug,str) or type(rank) is not int or not 1<=rank<=20: raise ValueError("Invalid weapon or upgrade rank")
            items=json.loads((root/"assets/manifests/items.json").read_text(encoding="utf-8"))["items"]
            if not any(item["slug"]==slug and item["kind"]=="weapon" and not item.get("retired") for item in items): raise ValueError("Weapon not registered")
            if preset_id is not None and not any(p["id"]==preset_id for p in data["presets"]): raise ValueError("Preset not found")
            bindings=data["upgrade"]["bindings"]
            if preset_id is None:
                if slug in bindings:
                    bindings[slug].pop(str(rank),None)
                    if not bindings[slug]: del bindings[slug]
            else: bindings.setdefault(slug,{})[str(rank)]=preset_id
        elif action=="settings":
            contract=schema(root)
            data["upgrade"]["successByRank"]=validate_chances(payload.get("successByRank"),contract)
            data["upgrade"]["failureRank"]=validate_failure_rank(payload.get("failureRank"),contract)
        elif action=="visual_settings":
            data["presentation"]=validate_presentation(payload.get("presentation"),schema(root))
        else:
            name=validate_name(payload.get("name"))
            values=validate_settings(payload.get("settings"),schema(root))
            if any(x["name"].casefold()==name.casefold() and x["id"]!=id for x in data["presets"]): raise ValueError("Preset name already exists; select it to update")
            if row is None:
                if len(data["presets"])>=MAX_PRESETS: raise ValueError("Preset catalog is full")
                id="enchant_"+uuid.uuid4().hex[:12]
                data["presets"].append(dict(id=id,name=name,categoryId=category,settings=values))
            else: row.update(name=name,categoryId=category,settings=values)
        old_source=(root/SOURCE).read_text(encoding="utf-8")
        old_output=(root/OUTPUT).read_text(encoding="utf-8")
        data["revision"]+=1
        try:
            _atomic(root/SOURCE,json.dumps(data,ensure_ascii=False,indent=2)+"\n")
            _projection_atomic(root,OUTPUT,compiled(load(root),SOURCE))
        except BaseException:
            _atomic(root/SOURCE,old_source);_projection_atomic(root,OUTPUT,old_output)
            raise
        result={"catalog":load(root),"savedId":id if action=="save" else None,"savedCategoryId":saved_category}
        if receipt_key:
            _RECEIPTS[receipt_key]=(fingerprint,result)
            while len(_RECEIPTS)>128:_RECEIPTS.popitem(last=False)
        return result

ITEMS=[{"id":"enchant","title":"Upgrade presets","kind":"Visual effects","group":"Upgrade","scope":"shared",
        "summary":"Weapon upgrade success chance and individual rank FX assignments. Named flame and glow profiles shared with Studio FX Debug.",
        "sockets":[],"sections":[{"title":"Contract","lines":["Save and load presets in Studio or Control Center. Each preset contains independent flame and glow settings."]}],
        "sources":["enchant-schema","enchant-preview","enchant-runtime-presets"]}]
