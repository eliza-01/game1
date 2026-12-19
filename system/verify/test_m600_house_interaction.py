from pathlib import Path
import re
import unittest
import xml.etree.ElementTree as ET
from diagnostic_payloads import require_payloads

ROOT = Path(__file__).resolve().parents[2]
def read(path):
    return (ROOT / path).read_text(encoding='utf-8')

class M600(unittest.TestCase):
    def test_shared_house_icon_art(self):
        data = read('src/client/HudIconArt.luau')
        for state, sprite in [('LockClosed','lock_closed'), ('LockOpen','lock_open'), ('DoorClosed','door_closed'), ('DoorOpen','door_open')]:
            self.assertIn(f'{state} = "badge.{sprite}"', data)
        self.assertIn('Icons.Apply(action, iconState)', read('src/client/world/HouseSocketPromptController.luau'))
        self.assertFalse((ROOT/'src/client/world/HouseInteractionIconData.luau').exists())
    def test_volume_gated_door_and_activation(self):
        hud = read('src/client/world/HouseSocketPromptController.luau')
        self.assertLess(hud.index('Registry.Use(entry,root.Position)'),hud.index('Registry.Aim(entry,ray.Origin,ray.Direction)'))
        self.assertIn('selected.Parent ~= socket',hud)
        self.assertFalse((ROOT/'src/client/world/DoorInteractionRaycast.luau').exists())
        self.assertNotIn('DoorRaycast',read('src/client/world/HouseVisualAdapter.luau'))
    def test_authority_and_icons(self):
        server = read('src/server/world/HouseSocketService.luau')
        policy = read('src/server/world/HouseDoorActions.luau')
        for text, icon in [("Открыть дверь", "DoorOpen"), ("Закрыть дверь", "DoorClosed"), ("Снять замок · ключ", "LockOpen"), ("Навесить замок · ключ", "LockClosed")]:
            self.assertIn(f'text = "{text}", icon = "{icon}"', policy)
        self.assertIn('if hasLock and locked then return UNLOCK, nil end', policy)
        self.assertIn('doorAction = if key == "E" then primary else alternate', server)
        self.assertIn('Volumes.Allows(house,name,pos,origin,direction)', server)
        self.assertIn('cooldown[player] = current', server)
        self.assertIn('at = now, unlockedHouse = nil', server)
    def test_npc_format_only(self):
        hud = read('src/client/combat/HealthBarView.luau')
        self.assertIn('NpcText.ModelName(model)', hud)
        self.assertIn('model:GetAttribute("Game1NpcRuntime") == true or model:GetAttribute("NpcSlug") ~= nil', hud)
        text = read('src/client/npc/NpcText.luau')
        self.assertIn('Formatter.Format(inherited,actorKey)', text)
        formatter = read('src/client/combat/NpcDisplayNameFormatter.luau')
        self.assertIn('assetKey:match("_(%d+)$")', formatter)
        self.assertNotIn('gsub("%d+", "")', formatter)
