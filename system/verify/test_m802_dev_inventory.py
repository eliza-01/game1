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
            subprocess.run([lua, str(ROOT/'system/verify/dev_inventory_m802.lua'), str(path), str(wallet_path), str(guard_path)], cwd=ROOT, check=True, timeout=20)

    def test_registry_and_starter_contract(self):
        registry = read('src/shared/weapon/WeaponRegistry.luau')
        balance = read('src/shared/balance/BalanceRegistry.luau')
        config = read('src/shared/inventory/DevInventoryConfig.luau')
        self.assertIn('InventorySlots = 9', config)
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
        use = service.split('"UseDevInventoryItem").OnServerInvoke',1)[1].split('Players.PlayerRemoving',1)[0]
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
        self.assertIn('Instance.new("TextButton")',wallet)
        self.assertNotIn('WorldInputPassthrough',wallet)
        self.assertIn('Icons.Mount(coin,"Coins"',wallet)
        controller = read('src/client/inventory/DevInventoryController.luau')
        self.assertIn('if Input.TouchEnabled and not Input.KeyboardEnabled then return end',controller)
        self.assertIn('not Config.Enabled or not SelectionConfig.Enabled',controller)
        self.assertIn('DevInventoryState',controller)
        view = read('src/client/inventory/DevInventoryView.luau')
        self.assertIn('Toggle = coin',view)
        self.assertIn('coin.Active = available',view)
        self.assertIn('coin.Interactable = available',view)
        self.assertNotIn('DevInventoryToggle',view)
        self.assertIn('not Access.ClientAllowed()',controller)
        self.assertIn('use:InvokeServer(itemSlot)',controller)
        self.assertEqual(controller.count('InvokeServer('),2)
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
        self.assertIn('WaitForChild("WalletHud")).Start()',read('src/client/init.client.luau'))

if __name__ == '__main__': unittest.main()
