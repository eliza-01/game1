"""Regression checks for the existing NPC Multisell client/server contract."""
import json
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]


def source(path):
    return (ROOT / path).read_text(encoding="utf-8")


class ShopWindowContract(unittest.TestCase):
    def test_server_payload_routes_to_existing_window(self):
        server = source("src/server/npc/ShopService.luau")
        window = source("src/client/npc/ShopWindow.luau")
        self.assertIn('OpenWindow(player, npc, "blacksmith", {', server)
        self.assertIn('Router.Register("blacksmith"', window)
        self.assertIn("Offers.Build(shop, Items, backend)", server)
        self.assertIn("title = shop.title, iconKey = shop.iconKey, pages = book.pages", server)
        self.assertIn('WaitForChild("ShopWindow")).Start()', source("src/client/init.client.luau"))
        project = json.loads(source("default.project.json"))
        self.assertEqual(
            project["tree"]["StarterPlayer"]["StarterPlayerScripts"]["Game1Client"]["$path"],
            "src/client",
        )

    def test_fixture_catalog_uses_the_rendered_exchange_fields(self):
        model = json.loads(source("assets/manifests/quest-dialogs.model.json"))
        shop = json.loads(model["properties"]["Value"])["shops"]["village_blacksmith"]
        self.assertTrue(shop["pages"])
        for page in shop["pages"]:
            self.assertTrue(page["id"])
            self.assertTrue(page["title"])
            for recipe in page["recipes"]:
                self.assertTrue(recipe["product"]["slug"])
                self.assertGreater(recipe["product"]["count"], 0)
                for ingredient in recipe["ingredients"]:
                    self.assertTrue(ingredient["slug"])
                    self.assertGreater(ingredient["count"], 0)

    def test_presentation_does_not_add_a_second_transaction(self):
        for name in ("ShopWindow", "ShopUi", "ShopDetail"):
            with self.subTest(name=name):
                code = source(f"src/client/npc/{name}.luau")
                for term in ("FireServer", "MarketplaceService", "Heartbeat", "RenderStepped"):
                    self.assertNotIn(term, code)
                # Exactly one existing authoritative purchase request. Presentation
                # (including the new shop icon) cannot submit or perform trades.
                self.assertEqual(code.count("InvokeServer"), int(name == "ShopWindow"))
                if name == "ShopWindow":
                    self.assertIn("pcall(rpc.InvokeServer, rpc, data.session, recipe.offerKey, seq)",code)
        self.assertIn("HudIcons", source("src/client/npc/ShopUi.luau"))

    def test_selecting_an_offer_does_not_rebuild_the_catalog(self):
        window = source("src/client/npc/ShopWindow.luau")
        select = window.split("local function selectOffer", 1)[1].split("local function clearDetail", 1)[0]
        self.assertIn("selected = recipe", select)
        self.assertNotIn("Destroy", select)
        self.assertNotIn("CanvasPosition", select)


if __name__ == "__main__":
    unittest.main()
