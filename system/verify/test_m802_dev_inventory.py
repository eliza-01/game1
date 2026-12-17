"""M802: session-only inventory and desktop hotbar; Roblox native QA separate."""
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
def read(path):
    return (ROOT / path).read_text(encoding='utf-8')


class DevInventoryM802(unittest.TestCase):
    def test_actual_lua(self):
        lua = shutil.which('texlua') or shutil.which('lua')
        if not lua:
            self.skipTest('Lua interpreter unavailable')
        # The existing typed Luau selection service has two conditional
        # expressions. Translate only these and its annotations for Lua doubles.
        source = read('src/server/weapon/WeaponSelectionService.luau')
        source = source.replace('local lastChange: {[Player]: number}', 'local lastChange')
        source = source.replace('local inventory: any', 'local inventory')
        source = source.replace('parent: Instance, name: string): RemoteFunction', 'parent, name)')
        source = source.replace('player: Player, request: any, ownedSlot: boolean?', 'player, request, ownedSlot')
        source = source.replace('player: Player', 'player')
        source = source.replace('if russian ~= "" then russian else tostring(row.nameEn)', '(russian ~= "" and russian or tostring(row.nameEn))')
        source = source.replace('if success then tostring(reason or "Оружие недоступно")\n            else "Не удалось применить оружие"', '(success and tostring(reason or "Оружие недоступно") or "Не удалось применить оружие")')
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp)/'selection.lua'; path.write_text(source, encoding='utf-8')
            wallet = read('src/client/combat/WalletHud.luau')
            wallet = wallet.replace('local coin: GuiObject', 'local coin')
            wallet = wallet.replace('local connections: {RBXScriptConnection}', 'local connections')
            wallet = wallet.replace('local watched: Model?', 'local watched').replace('character: Model?', 'character')
            wallet = wallet.replace('if not desktop then bounds.margin+bounds.stick+bounds.gap else bounds.margin',
                                    '(not desktop and (bounds.margin+bounds.stick+bounds.gap) or bounds.margin)')
            wallet = wallet.replace('if character then tonumber(character:GetAttribute("Gold")) else nil',
                                    '(character and tonumber(character:GetAttribute("Gold")) or nil)')
            wallet_path = Path(tmp)/'wallet.lua'; wallet_path.write_text(wallet, encoding='utf-8')
            guard = read('src/client/UiInputGuard.luau')
            guard = guard.replace('object: Instance, playerGui: PlayerGui', 'object, playerGui')
            guard = guard.replace('local current: Instance?', 'local current').replace('local position: Vector2', 'local position')
            guard = guard.replace('input: InputObject?', 'input').replace('gameProcessed: boolean?', 'gameProcessed').replace('): boolean', ')')
            guard_path = Path(tmp)/'guard.lua'; guard_path.write_text(guard, encoding='utf-8')
            bootstrap = read('src/server/bootstrap/ServiceBootstrap.luau')
            bootstrap = re.sub(r'export type \w+ = \{.*?\n\}', '', bootstrap, flags=re.S)
            bootstrap = bootstrap.replace('entries: {Entry}, report: ((string, Result) -> ())?): ({[string]: Result}, boolean)', 'entries, report)')
            bootstrap = bootstrap.replace('GetSnapshot(): {[string]: Result}', 'GetSnapshot()')
            bootstrap = re.sub(r'local (\w+): (?:\{\[string\]: (?:Result|boolean)\}|string\?|Result)', r'local \1', bootstrap)
            bootstrap_path = Path(tmp)/'bootstrap.lua'; bootstrap_path.write_text(bootstrap, encoding='utf-8')
            icons = read('src/client/HudIcons.luau')
            icons = icons.replace('if sprite then nil else assert(Art[state], "Unknown HUD icon: " .. state)', 'nil\n    if not sprite then paths = assert(Art[state], "Unknown HUD icon: " .. state) end')
            icons = icons.replace('(if sprite then 1 else .70)', '(sprite and 1 or .70)')
            icons = re.sub(r': (?:GuiObject|TextButton|string|Color3|number|UDim2|boolean)\??(?=[,)=\s])', '', icons)
            icons_path = Path(tmp)/'icons.lua'; icons_path.write_text(icons, encoding='utf-8')
            subprocess.run([lua, str(ROOT/'system/verify/dev_inventory_m802.lua'), str(path), str(wallet_path), str(guard_path), str(bootstrap_path), str(icons_path)], cwd=ROOT, check=True, timeout=20)

    def test_registry_and_starter_contract(self):
        registry = read('src/shared/weapon/WeaponRegistry.luau')
        balance = read('src/shared/balance/BalanceRegistry.luau')
        config = read('src/shared/inventory/DevInventoryConfig.luau')
        self.assertIn('InventoryColumns = 6', config)
        self.assertIn('InventoryRows = 5', config)
        self.assertIn('InventorySlots = 30', config)
        self.assertIn('HotbarSlots = 10', config)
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
        self.assertIn('local desktop=not Input.TouchEnabled or Input.KeyboardEnabled',wallet)
        self.assertIn('local coin=Instance.new("Frame")',wallet)
        self.assertNotIn('Instance.new("TextButton")',wallet)
        self.assertNotIn('WorldInputPassthrough',wallet)
        self.assertIn('Icons.Mount(coin,"Coins",nil,1)',wallet)
        self.assertNotIn('showCoinFallback',wallet)
        self.assertNotIn('immediateFallback',read('src/client/HudIcons.luau'))
        controller = read('src/client/inventory/DevInventoryController.luau')
        self.assertIn('if Input.TouchEnabled and not Input.KeyboardEnabled then return end',controller)
        self.assertIn('Config.Enabled and SelectionConfig.Enabled and Access.ClientAllowed()',controller)
        self.assertIn('remotes:WaitForChild("GetItemInventory", 12)',controller)
        self.assertIn('if not use or busy or not pending then return end',controller)
        self.assertIn('DevInventoryState',controller)
        view = read('src/client/inventory/DevInventoryView.luau')
        self.assertIn('Toggle = panel.Toggle',view)
        self.assertNotIn('coin.Active = available',view)
        self.assertNotIn('coin.Interactable = available',view)
        self.assertIn('coin.BackgroundTransparency=1; coin.Active=true',wallet)
        self.assertIn('connect(coin.InputBegan',controller)
        self.assertIn('view.Toggle.Activated',controller)
        panel = read('src/client/inventory/InventoryPanel.luau')
        self.assertIn('toggle.AnchorPoint = Vector2.new(1,1)',panel)
        self.assertIn('toggle.Position = UDim2.new(1,-16,1,-14)',panel)
        materials = read('src/server/inventory/ItemInventoryService.luau')
        self.assertIn('items = Service.Snapshot(player), keys = Service.KeySnapshot(player)',materials)
        self.assertIn('use:InvokeServer(itemSlot)',controller)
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
