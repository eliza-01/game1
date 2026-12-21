"""M802: session-only inventory and desktop hotbar; Roblox native QA separate."""
from pathlib import Path
import os
import shutil
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[2]
def read(path):
    return (ROOT / path).read_text(encoding='utf-8')


class DevInventoryM802(unittest.TestCase):
    def test_actual_luau(self):
        node = shutil.which('node')
        module = os.getenv('LUAU_WEB_MODULE')
        if not node or (not module and not (ROOT/'node_modules/luau-web').exists()):
            self.skipTest('Node with luau-web required')
        subprocess.run([node, str(ROOT/'system/verify/inventory_slot_presentation.mjs')],
                       cwd=ROOT, check=True, timeout=30)

    def test_registry_and_starter_contract(self):
        registry = read('src/shared/weapon/WeaponRegistry.luau')
        balance = read('src/shared/balance/BalanceRegistry.luau')
        config = read('src/shared/inventory/DevInventoryConfig.luau')
        self.assertIn('InventoryColumns = 6', config)
        self.assertIn('InventoryRows = 5', config)
        self.assertIn('InventorySlots = 30', config)
        self.assertIn('HotbarSlots = 10', config)
        self.assertIn('HotbarSlots = 5', read('src/client/character/mobile/MobileLayout.luau'))
        for kind,slug,letter in [('dagger','newbie_dagger','d'),('sword','newbie_sword_01','s'),('bigsword','newbie_slayer_01','B'),('bow','newbie_bow','b')]:
            row = registry.split('["'+slug+'"] = table.freeze({',1)[1].split('serverStoragePath',1)[0]
            self.assertIn('weaponType = "'+kind+'"', row)
            self.assertRegex(balance, r'\["'+slug+r'"\] = "weapon_\d+"')
            self.assertIn(kind+' = "'+letter+'"', config)
        server = read('src/server/inventory/DevInventorySession.luau')
        self.assertIn('weapons.TestModel(kind)',server)
        self.assertIn('weapons.GetAvailable(slug)',server)
        self.assertNotIn('DataStore',server)

    def test_scope_and_existing_authority(self):
        service = read('src/server/weapon/WeaponSelectionService.luau')
        self.assertIn('not Access.ServerEnabled()',service)
        use = service.split('"UseDevInventoryItem").OnServerInvoke',1)[1].split('return table.freeze(Service)',1)[0]
        self.assertIn('not Access.ServerAllowed(player)',use)
        self.assertIn('inventory.Resolve(player, slot)',use)
        self.assertIn('return selectWeapon(player, item.slug, true)',use)
        self.assertIn('return selectWeapon(player, request)',service)
        self.assertIn('WeaponEquipService.Equip(character, slug)',service)
        self.assertIn('WeaponEquipService.Equip(character, previous, nil, nil, true)',service)
        self.assertIn('if ownedSlot and previous == slug',service)
        self.assertIn('GetAvailable(slug)', service)
        wallet = read('src/client/combat/WalletHud.luau')
        self.assertIn('InputMode.IsTouchLayout()',wallet)
        self.assertIn('local coin=Instance.new("Frame")',wallet)
        self.assertNotIn('Instance.new("TextButton")',wallet)
        self.assertNotIn('WorldInputPassthrough',wallet)
        self.assertIn('Controls.MountBadge(coin,"Coins"',wallet)
        self.assertNotIn('showCoinFallback',wallet)
        self.assertNotIn('immediateFallback',read('src/client/HudIcons.luau'))
        controller = read('src/client/inventory/DevInventoryController.luau')
        self.assertIn('local touchLayout = InputMode.IsTouchLayout()',controller)
        self.assertIn('if shortcutsEnabled then Actions:BindActionAtPriority',controller)
        self.assertIn('Config.Enabled and SelectionConfig.Enabled and Access.ClientAllowed()',controller)
        self.assertIn('remotes:WaitForChild("GetItemInventory", 12)',controller)
        self.assertIn('if not use or busy or not pending then return end',controller)
        self.assertIn('DevInventoryState',controller)
        view = read('src/client/inventory/DevInventoryView.luau')
        self.assertIn('Toggle = panel.Toggle',view)
        self.assertNotIn('coin.Active = available',view)
        self.assertNotIn('coin.Interactable = available',view)
        self.assertIn('coin.BackgroundTransparency=1; coin.Active=false',wallet)
        self.assertNotIn('connect(coin.InputBegan',controller)
        self.assertIn('plate.Position=UDim2.new(0,bounds.margin,1,',wallet)
        self.assertIn('plate.AbsolutePosition.Y-gui.AbsolutePosition.Y-gap',view)
        self.assertIn('plate.AbsolutePosition.X-gui.AbsolutePosition.X+coinWidth/2',view)
        self.assertIn('view.Toggle.Activated',controller)
        panel = read('src/client/inventory/InventoryPanel.luau')
        self.assertIn('toggle.AnchorPoint = Vector2.new(1,1)',panel)
        self.assertIn('Panel.DesktopTogglePosition = UDim2.new(1,-16,1,-14)',panel)
        self.assertIn('toggle.Position = Panel.DesktopTogglePosition',panel)
        self.assertIn('Controls.Position("InventoryToggle",Panel.DesktopTogglePosition,false)',view)
        materials = read('src/server/inventory/ItemInventoryService.luau')
        self.assertIn('local items, reason = Service.Snapshot(player)',materials)
        self.assertIn('keys = Service.KeySnapshot(player)',materials)
        self.assertIn('pcall(use.InvokeServer,use,argument,request.character,request.expectedEquipped)',controller)
        self.assertIn('Game1GameplayTestActive',controller)
        for path in ('src/client/UiInputGuard.luau','src/client/combat/AttackController.luau'):
            self.assertIn('Game1InventoryInputBlocked',read(path))
        for path in ('src/client/inventory/DevInventoryController.luau','src/client/inventory/DevInventoryView.luau','src/server/inventory/DevInventorySession.luau'):
            code = read(path)
            for token in ('Heartbeat','RenderStepped','while true','Raycast(','DataStoreService'):
                self.assertNotIn(token,code)

    def test_rojo_runtime_auto_paths(self):
        import json
        tree = json.loads(read('default.project.json'))['tree']
        self.assertEqual(tree['ReplicatedStorage']['Game1Shared']['$path'],'src/shared')
        self.assertEqual(tree['ServerScriptService']['Game1Server']['$path'],'src/server')
        self.assertEqual(tree['StarterPlayer']['StarterPlayerScripts']['Game1Client']['$path'],'src/client')
        self.assertIn('WaitForChild("WeaponSelectionService")).Start()',read('src/server/bootstrap/ServiceCatalog.luau'))
        self.assertIn('require(wallet).Start()',read('src/client/init.client.luau'))

    def test_wallet_is_independent_of_gameplay_boot_and_inventory(self):
        init = read('src/client/init.client.luau')
        early = init.split('local ReplicatedStorage', 1)[0]
        self.assertIn('task.spawn(function()', early)
        self.assertIn('pcall(function()', early)
        self.assertIn('require(wallet).Start()', early)
        self.assertEqual(init.count('require(wallet).Start()'), 1)
        self.assertNotIn('require(CombatRoot:WaitForChild("WalletHud"))', init)
        wallet = read('src/client/combat/WalletHud.luau')
        self.assertIn('gui.Enabled=character~=nil and character:GetAttribute("LifeState")=="Alive"',wallet)
        self.assertNotIn('and gold~=nil',wallet)
        self.assertNotIn('WalletArtState',wallet)
        self.assertIn('if gui.Enabled then startInventory() end',wallet)

    def test_inventory_startup_is_optional_and_bounded(self):
        service = read('src/server/weapon/WeaponSelectionService.luau')
        core, optional = service.split('function Service.StartInventory()',1)
        self.assertNotIn('WaitForChild("inventory")', service)
        self.assertNotIn('DevInventoryConfig', core)
        self.assertIn('remote(remotes, "SelectWeapon")', core)
        self.assertIn('Shared:FindFirstChild("inventory")', optional)
        self.assertIn('script.Parent.Parent:FindFirstChild("inventory")', optional)
        catalog = read('src/server/bootstrap/ServiceCatalog.luau')
        self.assertIn('name = "DevInventoryService", critical = false, dependsOn = {"WeaponSelectionService"}', catalog)
        self.assertLess(catalog.index('name = "DevInventoryService"'), catalog.index('name = "TestLoadoutService"'))
        self.assertIn('WaitForChild("WeaponSelectionService")).StartInventory()', catalog)

if __name__ == '__main__': unittest.main()
