"""M737: exercise actual server contact/capture/release and damage acceptance
with deterministic Lua engine doubles. No Studio geometry/network claim."""
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
def src(path): return (ROOT / path).read_text(encoding='utf-8')


def untype(code):
    code = re.sub(r': (?:Instance|Model|BasePart|Vector3|CFrame|Player|RemoteEvent|RaycastParams|number|string|boolean|any)\??(?=\s*[,)=\n])', '', code)
    code = re.sub(r'\): \((?:any\??|boolean|number\??|string\??|Model\??)(?:, (?:any\??|boolean|number\??|string\??|Model\??))*\)', ')', code)
    return code


def adapt_hitscan():
    s = src('src/server/combat/BowHitscanService.luau')
    s = s[s.index('local Service = {}'):s.index('function Service.Start()')]
    s = untype(s)
    # Luau-specific conditional expressions; boolean cases retain nil semantics.
    cases = {
        'if world then world.Distance else castDistance': '(world and world.Distance or castDistance)',
        'if actor then actor.hitPosition elseif worldWithinRange then world.Position else origin + direction * range': '(actor and actor.hitPosition or (worldWithinRange and world.Position or origin + direction * range))',
        'if part and part:IsA("BasePart") then safeLocalContact(part, surface.Position) else nil': '(part and part:IsA("BasePart") and safeLocalContact(part, surface.Position) or nil)',
        'if actor then actor.model.Name elseif world then "world" else "none"': '(actor and actor.model.Name or (world and "world" or "none"))',
        'if actor then actor.zone else "none"': '(actor and actor.zone or "none")',
        'if actor then actor.model else nil': '(actor and actor.model or nil)',
        'if actor then actor.zone else nil': '(actor and actor.zone or nil)',
        'if launch then root.CFrame:PointToObjectSpace(launch) else nil': '(launch and root.CFrame:PointToObjectSpace(launch) or nil)',
        'if typeof(localPoint) == "Vector3"\n        then Geometry.ValidateLaunch(root, root.CFrame:PointToWorldSpace(localPoint)) else nil': '(typeof(localPoint) == "Vector3" and Geometry.ValidateLaunch(root, root.CFrame:PointToWorldSpace(localPoint)) or nil)',
        'if name ~= "" then visual:FindFirstChild(name, true) else nil': '(name ~= "" and visual:FindFirstChild(name, true) or nil)',
        'if withinRange and snapshot.target and snapshot.target.Parent\n        and snapshot.target:GetAttribute("Damageable") == true\n        and snapshot.target:GetAttribute("LifeState") == "Alive"\n        then snapshot.target else nil': '(withinRange and snapshot.target and snapshot.target.Parent and snapshot.target:GetAttribute("Damageable") == true and snapshot.target:GetAttribute("LifeState") == "Alive" and snapshot.target or nil)',
        'if snapshot.contactPart and snapshot.contactPart:IsA("BasePart") then snapshot.contactPart else nil': '(snapshot.contactPart and snapshot.contactPart:IsA("BasePart") and snapshot.contactPart or nil)',
        'if allowed and withinRange and snapshot.contactPart\n        and snapshot.contactPart:IsA("BasePart") and snapshot.contactPart.Parent\n        then snapshot.contactPart else nil': '(allowed and withinRange and snapshot.contactPart and snapshot.contactPart:IsA("BasePart") and snapshot.contactPart.Parent and snapshot.contactPart or nil)',
        'if hitPart then snapshot.contactLocal else nil': '(hitPart and snapshot.contactLocal or nil)',
        'if blocker.Instance:IsA("BasePart") then blocker.Instance else nil': '(blocker.Instance:IsA("BasePart") and blocker.Instance or nil)',
        'if hitPart then safeLocalContact(hitPart, blocker.Position) else nil': '(hitPart and safeLocalContact(hitPart, blocker.Position) or nil)',
        'if arrowRow then arrowRow.penetrationStuds else 0.12': '(arrowRow and arrowRow.penetrationStuds or 0.12)',
        'if target then snapshot.contactBone else nil': '(target and snapshot.contactBone or nil)',
        'if target then snapshot.contactBoneLocal else nil': '(target and snapshot.contactBoneLocal or nil)',
        'if target then snapshot.zone else nil': '(target and snapshot.zone or nil)',
        'if headshot then AttackConfig.HeadshotDamageMultiplier else 1': '(headshot and AttackConfig.HeadshotDamageMultiplier or 1)',
        'if headshot then "head" else "body"': '(headshot and "head" or "body")',
        'if target then target.Name else "world"': '(target and target.Name or "world")',
        'if hitPart then hitPart.Name else "no-embedded-arrow"': '(hitPart and hitPart.Name or "no-embedded-arrow")',
    }
    for a,b in cases.items():
        if a not in s: raise AssertionError(a)
        s=s.replace(a,b)
    s=s.replace('shotSerial += 1','shotSerial = shotSerial + 1')
    return 'local Ammo={Spend=function()return true end}\n'+s+'\nremote = visualRemote\n'


def adapt_damage():
    s=src('src/server/combat/DamageService.luau')
    s=untype(s[s.index('function DamageService.Apply'):s.index('return DamageService')])
    for a,b in {
        'if periodic then 0 else math.max(0, tonumber(target:GetAttribute("Defense")) or 0)': '(periodic and 0 or math.max(0, tonumber(target:GetAttribute("Defense")) or 0))',
        'if attacker then Critical.Chance(tonumber(attacker:GetAttribute("CritChance")) or 0) else 0': '(attacker and Critical.Chance(tonumber(attacker:GetAttribute("CritChance")) or 0) or 0)',
        'if attacker then Critical.Multiplier(attacker:GetAttribute("CritMultiplier")) else CRITICAL_DAMAGE_MULTIPLIER': '(attacker and Critical.Multiplier(attacker:GetAttribute("CritMultiplier")) or CRITICAL_DAMAGE_MULTIPLIER)',
        'if critical then criticalMultiplier else 1': '(critical and criticalMultiplier or 1)',
    }.items():
        if a not in s: raise AssertionError(a)
        s=s.replace(a,b)
    return s


def adapt_hitboxes():
    s=src('src/server/combat/HitboxSpatialQueries.luau')
    s=untype(s[s.index('local function rayBoxDistance'):s.index('return table.freeze(HitboxSpatialQueries)')])
    s=s.replace('return if t >= 0 and t <= limit then t else nil','return t >= 0 and t <= limit and t or nil')
    s=s.replace('''local distance = if projectilePrecision
            then rayHeadEllipsoidDistance(
            rayOrigin, rayDirection, maxDistance, binding.worldHeadCFrame, binding.headBox.size
        ) else rayBoxDistance(
            rayOrigin, rayDirection, maxDistance, binding.worldHeadCFrame, binding.headBox.size
        )''','''local distance
        if projectilePrecision then
            distance = rayHeadEllipsoidDistance(rayOrigin, rayDirection, maxDistance, binding.worldHeadCFrame, binding.headBox.size)
        else
            distance = rayBoxDistance(rayOrigin, rayDirection, maxDistance, binding.worldHeadCFrame, binding.headBox.size)
        end''')
    s=s.replace('if bodyBox.anchor:IsA("Bone") then bodyBox.anchor.Name else ""','bodyBox.anchor:IsA("Bone") and bodyBox.anchor.Name or ""')
    return s


class BowContactM737(unittest.TestCase):
    def test_production_capture_release_and_damage(self):
        lua=shutil.which('texlua') or shutil.which('lua')
        if not lua: self.skipTest('Lua CLI unavailable')
        fixture=src('system/verify/bow_contact_m737.lua')
        contact=untype(src('src/shared/combat/BowContactPolicy.luau')).replace('local Policy = {}','local Contact = {}').replace('Policy.', 'Contact.').replace('return table.freeze(Policy)','')
        feedback=src('src/server/combat/CombatFeedbackService.luau')
        feedback=untype(feedback[feedback.index('local function rootOf'):feedback.index('-- All outcome labels')])
        feedback=feedback.replace('if root and root:IsA("BasePart") then root else nil','(root and root:IsA("BasePart") and root or nil)')
        for marker,code in {'-- CONTACT':contact,'-- DAMAGE':adapt_damage(),'-- HITSCAN':adapt_hitscan(),'-- FEEDBACK':feedback,'-- HITBOX':adapt_hitboxes()}.items():
            fixture=fixture.replace(marker,code)
        with tempfile.TemporaryDirectory() as td:
            p=Path(td)/'m737.lua';p.write_text(fixture,encoding='utf-8')
            out=subprocess.run([lua,str(p)],cwd=ROOT,capture_output=True,text=True,timeout=20)
        self.assertEqual(out.returncode,0,out.stdout+out.stderr)

    def test_authority_and_budget(self):
        hit=src('src/server/combat/BowHitscanService.luau')
        self.assertIn('table.insert(excluded, owner)',hit)
        self.assertIn('for _ = 1, 12 do',hit)
        self.assertIn('if exhausted then return nil end',hit)
        self.assertEqual(hit.count('DamageService.Apply('),1)
        self.assertEqual(hit.count('Surface.ResolveEntity('),1)
        self.assertIn('if not actor and not world then',hit)
        self.assertIn('local farOrigin = origin + direction * castDistance',hit)
        self.assertNotIn('Heartbeat:Connect',hit)
        self.assertNotIn('RenderStepped',hit)
        self.assertIn('if not accepted then',hit)
        attack=src('src/server/combat/AttackService.luau')
        finish=attack.split('local function finishBowRelease',1)[1].split('local function updateBowAim',1)[0]
        self.assertNotIn('AttackFeedbackTargeting',finish)
        self.assertNotIn('PublishAttackOutcome',finish)

    def test_body_bounds_and_client_contract(self):
        q=src('src/server/combat/HitboxSpatialQueries.luau')
        self.assertIn('worldCFrame, bodyBox.size)',q)
        self.assertNotIn('bodyBox.size * 0.90',q)
        self.assertIn('size.X * 0.375',q)
        self.assertIn('distance < bestDistance - SAT_EPSILON',q)
        vis=src('src/client/combat/BowShotVisualController.luau')
        self.assertIn('Contact.CanEmbed(part, entry.target)',vis)
        self.assertIn('if t >= 1 then',vis)
        self.assertNotIn('Controller.Predict',vis)
        self.assertNotIn('DamageService',vis)
        self.assertIn('not damage or damage < 0',src('src/client/combat/CombatFeedbackController.luau'))
        self.assertIn('math.max(0, math.floor(amount + 0.5))',src('src/client/combat/CombatFloatingText.luau'))

if __name__=='__main__': unittest.main()
