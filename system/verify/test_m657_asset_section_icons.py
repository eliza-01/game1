"""Asset Manager section icons share the Options tile without changing navigation."""
from pathlib import Path
import re
import unittest

STATIC = Path(__file__).resolve().parents[2] / 'system/control-center/static'


class AssetSectionIconsM657(unittest.TestCase):
    def setUp(self):
        self.html = (STATIC / 'index.html').read_text(encoding='utf-8')

    def test_every_navigation_button_has_decorative_icon_and_label(self):
        buttons = re.findall(r'<button id="(nav-[\w-]+)" class="asset-section(?: active)?" type="button">(.*?)</button>', self.html)
        self.assertEqual(len(buttons), 19)
        self.assertEqual(len({key for key, _ in buttons}), 19)
        for key, body in buttons:
            with self.subTest(section=key):
                self.assertRegex(body, r'^<span class="game1-section-icon" aria-hidden="true">[^<]+</span><span class="asset-section-label"><b>[^<]+</b><small>[^<]+</small></span>$')
        children = re.findall(r'<button id="nav-[\w-]+" type="button" class="database-subnav-item">(.*?)</button>', self.html)
        self.assertEqual(len(children), 3)
        for body in children:
            self.assertRegex(body, r'^<span class="game1-section-icon" aria-hidden="true">[^<]+</span><span>[^<]+</span>$')

    def test_options_reuse_same_tile_and_stylesheet_is_versioned(self):
        summaries = re.findall(r'<details class="game1-option-section"[^>]*>\s*<summary>(.*?)</summary>', self.html, re.S)
        self.assertTrue(summaries)
        self.assertTrue(all('class="game1-section-icon" aria-hidden="true"' in s for s in summaries))
        self.assertNotIn('game1-option-icon', self.html)
        css = (STATIC / 'asset-manager.css').read_text(encoding='utf-8')
        self.assertIn('.game1-section-icon{display:grid;place-items:center;', css)
        self.assertIn('.asset-sections .game1-section-icon{width:28px;height:28px;', css)
        self.assertIn('asset-manager.css?v=657', self.html)
        self.assertIn('m337-options.css?v=658', self.html)

    def test_existing_section_order_and_navigation_contract(self):
        order = (STATIC / 'asset-section-order.js').read_text(encoding='utf-8')
        self.assertIn('game1.assetManager.sectionOrder.v1', order)
        self.assertIn("container.querySelectorAll(':scope > button.asset-section')", order)
        self.assertIn('row.append(handle, button)', order)
        self.assertIn("button.querySelector('b')?.textContent", order)
