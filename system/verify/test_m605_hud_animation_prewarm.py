from pathlib import Path
import re
import unittest
import xml.etree.ElementTree as ET
import struct
ROOT = Path(__file__).resolve().parents[2]
def read(p): return (ROOT/p).read_text(encoding='utf8')
class M605(unittest.TestCase):
    def test_world_entry_reuses_existing_cache_and_waits_before_curtain(self):
        ui=read('src/client/character/CharacterCreationController.luau').split('local function sync()')[1]
        self.assertLess(ui.index('MeshPreloader.PreloadModel, model, current'),ui.index('AnimationController.WaitForPrewarm(model, current, deadline)'))
        self.assertLess(ui.index('AnimationController.WaitForPrewarm(model, current, deadline)'),ui.index('cover(false)'))
        self.assertNotIn('WorldAnimations.Wait',ui)
        self.assertIn('local deadline = os.clock() + 12',ui)
        self.assertIn('player.Character == model and leaving',ui)
        ctrl=read('src/client/character/animation/CharacterAnimationController.luau')
        self.assertEqual(ctrl.count('AnimationTrackCache.new(animator)'),1)
        self.assertRegex(ctrl,r'if character ~= newCharacter or cache ~= boundCache then return end\s+warmResult = result')
        self.assertIn('while current() and os.clock() < deadline',ctrl)
    def test_world_content_is_batched_and_session_cached(self):
        source=read('src/client/character/animation/WorldAnimationPreloader.luau')
        for name in ('MonsterAnimationRegistry','NpcAnimationRegistry','profile.slots','local BATCH = 4','Instance.new("Animation")','ContentProvider:PreloadAsync(requests','Enum.AssetFetchStatus.Success','animation:Destroy()','loaded[id] = true','function Preloader.Update'):
            self.assertIn(name,source)
        self.assertNotIn('LoadAnimation(',source)
        self.assertNotIn('Instance.new("Animator")',source)
        self.assertNotIn('WorldAnimationPreloader',read('src/client/init.client.luau'))
        self.assertIn('WorldAnimations.Update(warmDistances)',read('src/client/actor/MnpcLodController.luau'))
    def test_death_has_exclusive_pose_owner(self):
        source=read('src/server/monster/MonsterDeathLifecycle.luau').split('local function beginDeath')[1]
        self.assertLess(source.index('DeathAnimationPolicy.Start(track,'),source.index('stopWanderMovement(entry)'))
        source=read('src/server/npc/NpcAnimationService.luau').split('local function beginDeath()')[1]
        self.assertLess(source.index('DeathAnimationPolicy.Start(death,'),source.index('idle:Stop()'))
        for filename,gate in [('monster/MonsterAttackLocomotionController.luau','if not alive then'),('actor/NpcAttackLocomotionController.luau','if entry.model:GetAttribute("LifeState") ~= "Alive" then')]:
            step=read('src/client/'+filename).split('local function step(')[1]
            self.assertLess(step.index(gate),step.index('targetBone.Transform ='))
            self.assertIn('entry.weight = 0',step)
    def test_mobile_uses_shared_icon_renderer(self):
        art=read('src/client/HudIconArt.luau')
        self.assertRegex(art, r'\bAim = ')
        icons=read('src/client/HudIcons.luau')
        self.assertIn('Attack = "badge.sword"',icons)
        self.assertIn('Jump = "badge.run"',icons)
        self.assertIn('UIAspectRatioConstraint',icons)
        self.assertNotIn('CreateEditableImage(',icons)
        self.assertFalse((ROOT/'src/client/character/mobile/MobileActionIconData.luau').exists())
        self.assertIn('Icons.Apply(button, name)',read('src/client/character/mobile/MobileControlsView.luau'))
    def test_alignment_theme_and_lock_order(self):
        layout=read('src/client/character/mobile/MobileLayout.luau')
        self.assertIn('local attackRight = 2',layout); self.assertIn('local weaponMargin = 2',layout)
        self.assertIn('if i == 4 then x = attackRight end',layout); self.assertIn('x = skills[1].x',layout)
        self.assertIn('gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets',read('src/client/character/mobile/MobileControlsView.luau'))
        for path in ('character/mobile/MobileControlsView','weapon/MobileWeaponSlots','combat/WalletHud','localization/LanguageMenuController','dev/StudioDebugDock'):
            self.assertIn('Theme.Apply(',read('src/client/'+path+'.luau'))
        prompt=read('src/client/world/HouseSocketPromptController.luau')
        self.assertIn('actions[1], actions[2] = actions[2], actions[1]',prompt)
if __name__ == '__main__': unittest.main()
