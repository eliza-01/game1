"""Quest catalog wire compatibility with Roblox Studio XML byte entities."""
import json
from pathlib import Path
import sys
import tempfile
import unittest
from xml.etree import ElementTree as ET
from xml.sax.saxutils import escape

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'system/control-center'))
from services.npc_shop_publication import catalog_wire_json, validate_runtime
from services.quest_dialog_catalog import QuestDialogCatalog


class QuestCatalogXmlEncodingTests(unittest.TestCase):
    def setUp(self):
        self.catalog = {'schemaVersion': 3, 'revision': 44, 'roles': {}, 'shops': {},
                        'questDefinitions': {'quest_1': {'title': '\u041f\u0440\u0438\u0432\u0435\u0442 \U0001f600 & < >',
                                              'dialogs': {'offer': '\u041a\u0443\u043f\u0438 \u0442\u043e\u043f\u043e\u0440!'}}}}
        self.items = {'schemaVersion': 2, 'revision': 1, 'items': []}

    def tree(self, raw, *, byte_entities=False):
        raw = escape(raw)
        if byte_entities:
            raw = ''.join(chr(b) if b < 128 else f'&#{b};' for b in raw.encode('utf-8'))
        return ET.ElementTree(ET.fromstring(
            '<roblox><Item class="ServerScriptService"><Item class="Folder"><Properties>'
            '<string name="Name">Game1Server</string></Properties><Item class="StringValue"><Properties>'
            '<string name="Name">QuestDialogData</string><string name="Value">' + raw +
            '</string></Properties></Item></Item></Item></roblox>'))

    def value(self, tree):
        return tree.getroot().find('.//string[@name="Value"]').text

    def test_native_legacy_byte_entities_and_compiled_output(self):
        tree = self.tree(json.dumps(self.catalog, ensure_ascii=False), byte_entities=True)
        self.assertNotEqual(json.loads(self.value(tree)), self.catalog)
        validate_runtime(tree, self.catalog, self.items)
        compiled = ET.ElementTree(ET.fromstring(ET.tostring(tree.getroot(), encoding='utf-8')))
        self.assertTrue(self.value(compiled).isascii())
        self.assertEqual(json.loads(self.value(compiled)), self.catalog)

    def test_ascii_wire_and_unicode_round_trip(self):
        for raw in (catalog_wire_json(self.catalog), json.dumps(self.catalog, ensure_ascii=False)):
            tree = self.tree(raw)
            validate_runtime(tree, self.catalog, self.items)
            self.assertEqual(json.loads(self.value(tree)), self.catalog)
        with tempfile.TemporaryDirectory() as tmp:
            store = QuestDialogCatalog(Path(tmp))
            store.path.parent.mkdir(parents=True)
            store._persist(self.catalog)
            self.assertTrue(json.loads(store.path.read_text(encoding='utf-8'))['properties']['Value'].isascii())
            self.assertEqual(store.read(), self.catalog)

    def test_changed_text_and_revision_still_fail(self):
        for changed in ({**self.catalog, 'revision': 43},
                        {**self.catalog, 'questDefinitions': {'quest_1': {'title': '\u041d\u0435\u0442'}}}):
            for entities in (False, True):
                tree = self.tree(json.dumps(changed, ensure_ascii=False), byte_entities=entities)
                original = self.value(tree)
                with self.assertRaisesRegex(ValueError, 'QuestDialogData'):
                    validate_runtime(tree, self.catalog, self.items)
                self.assertEqual(self.value(tree), original)


if __name__ == '__main__':
    unittest.main()
