"""Browser-level regression for the Place Registry UI; Studio replies are fixtures."""
import shutil
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
STATIC = ROOT / 'system/control-center/static'


class M674PlaceRegistryNavigation(unittest.TestCase):
    def test_warning_navigation_and_scan_lifecycle(self):
        try:
            from playwright.sync_api import sync_playwright
        except ImportError:
            self.skipTest('Playwright not installed')
        chromium = shutil.which('chromium') or shutil.which('chrome') or shutil.which('msedge')
        if not chromium:
            self.skipTest('Chromium executable not on PATH')
        index = (STATIC / 'index.html').read_text('utf8')
        self.assertRegex(index, r'place-registry\.js\?v=\d+')
        self.assertRegex(index, r'place-registry\.css\?v=\d+')
        # The section contains nested divs; extract through its next sibling instead.
        start = index.index('<div id="place-registry-view" hidden>')
        end = index.index('\n</div>\n', index.index('id="pr-revision-details"', start)) + len('\n</div>')
        section = index[start:end].replace('id="place-registry-view" hidden', 'id="place-registry-view"', 1)
        with sync_playwright() as pw:
            browser = pw.chromium.launch(executable_path=chromium, args=['--no-sandbox'])
            page = browser.new_page(viewport={'width': 1100, 'height': 750})
            errors = []
            page.on('pageerror', lambda error: errors.append(str(error)))
            page.set_content('<header>Asset Manager</header>' + section + '<div style="height:900px"></div>')
            for filename in ['asset-manager.css', 'place-registry.css']:
                page.add_style_tag(path=STATIC / filename)
            page.evaluate('''() => {
                window.state = {view:'place-registry'};
                window.setInterval = fn => { window.autoScan = fn; };
                window.confirm = () => true;
                window.calls = [];
                window.request = async (url, opts) => {
                    if(url.includes('/revisions')) return {revisions:[]};
                    if(url.includes('/actions')) return {actions:[]};
                    const payload=JSON.parse(opts.body);calls.push(payload);
                    if(payload.phase!=='scan') return {studio:{changed:1}};
                    return {studio:{placements:window.rows,protected:window.protectedRows||[],
                        summary:{placements:window.rows.length},scanToken:'scan-token',revision:{revisionId:1}}};
                };
                window.makeRow = (slug,key,flags={}) => ({slug,key,name:key,path:'Workspace.'+key,issues:[],...flags});
                window.rows=[makeRow('a_clean','clean'), ...Array.from({length:20},(_,i)=>makeRow('b_problem','ok-'+i)),
                    makeRow('b_problem','repair-target',{canRepair:true,needsStructure:true}),
                    makeRow('c_sync','sync-target',{canSync:true,needsTexture:true}),
                    makeRow('d_manual','manual-target',{requiresRepublish:true,issues:['Republish required']})];
                window.protectedRows=[{kind:'landscape_attachment',key:'protected',name:'protected',canSync:false},
                    {kind:'landscape_attachment',key:'external',name:'external',canSync:true,needsTexture:true}];
            }''')
            page.add_script_tag(path=STATIC / 'place-registry.js')
            page.locator('#pr-scan').click()
            target = page.locator('[data-group="b_problem"] [data-pr-problem]')
            target.wait_for(state='visible')
            page.wait_for_function('document.querySelector(\'[data-group="b_problem"] .pr-rows\').scrollTop > 0')
            self.assertEqual(page.locator('.pr-group-warning').count(), 4)
            self.assertEqual(page.locator('[data-group="a_clean"] .pr-group-warning').count(), 0)
            self.assertIn('Repair 1 · Sync 0', page.locator('[data-group="b_problem"] summary').inner_text())
            self.assertIn('Repair 0 · Sync 0', page.locator('[data-group="d_manual"] summary').inner_text())
            self.assertIn('repair-target', target.inner_text())
            self.assertGreaterEqual(target.bounding_box()['y'], 82)
            self.assertLess(target.bounding_box()['y'], 750)
            # Auto-scan must not open a new first problem or move the page.
            page.evaluate('''() => {
                rows[0]={...rows[0],canRepair:true,needsStructure:true};
                document.querySelector('[data-group="a_clean"]').open=false;
                document.querySelector('#pr-auto-scan').checked=true;
            }''')
            page.wait_for_timeout(100)
            old_scroll = page.evaluate('window.scrollY')
            page.evaluate('autoScan()')
            page.wait_for_function('calls.length===2 && !document.querySelector("#pr-scan").disabled')
            page.wait_for_timeout(100)
            self.assertFalse(page.locator('details[data-group="a_clean"]').evaluate('(e)=>e.open'))
            self.assertEqual(page.evaluate('window.scrollY'), old_scroll)
            # Manual scan when only external rows need work.
            page.evaluate('window.rows=[makeRow("a_clean","clean")]')
            page.locator('#pr-scan').click()
            external = page.locator('[data-group="landscape-attachments"] [data-pr-problem]')
            external.wait_for(state='visible')
            self.assertEqual(page.locator('.pr-group-warning').count(), 1)
            self.assertIn('external', external.inner_text())
            # All clean: no warning and no jump after a fresh manual scan.
            page.evaluate('window.protectedRows=window.protectedRows.slice(0,1)')
            page.locator('#pr-scan').click()
            page.wait_for_function('calls.length===4 && !document.querySelector("#pr-scan").disabled')
            self.assertEqual(page.locator('.pr-group-warning').count(), 0)
            self.assertEqual(page.locator('[data-pr-problem]').count(), 0)
            # Explicit transform rows are excluded from ordinary Sync, and
            # the separate confirmed action uses the same scan token + key.
            page.evaluate('''() => {
                rows=[makeRow('stone','p1',{canSync:true,needsCollision:true,needsTransform:true,transformRatios:[2,1,1]})];
                window.confirmations=[];
                window.confirm=message=>{confirmations.push(message);return true;};
            }''')
            page.locator('#pr-scan').click()
            page.locator('button[data-pr-action="transform-sync"]').wait_for(state='visible')
            self.assertIn('Transform 1', page.locator('[data-group="stone"] summary').inner_text())
            self.assertIn('2.000 / 1.000 / 1.000', page.locator('details[data-group="stone"]').inner_text())
            self.assertTrue(page.locator('[data-group="stone"] button[data-pr-action="sync-group"]').is_disabled())
            page.locator('button[data-pr-action="transform-sync"]').click()
            page.wait_for_function('calls.some(c=>c.phase==="transform-sync") && !document.querySelector("#pr-scan").disabled')
            self.assertEqual(page.evaluate('calls.find(c=>c.phase==="transform-sync").keys'), ['p1'])
            self.assertIn('Size/CFrame', page.evaluate('confirmations[0]'))
            # A warning is a two-step operation; declining sends no write.
            page.evaluate("""() => {
                window.request = async (url, opts) => {
                    if(url.includes('/revisions')) return {revisions:[]};
                    if(url.includes('/actions')) return {actions:[]};
                    const payload=JSON.parse(opts.body);calls.push(payload);
                    if(payload.phase==='scan') return {studio:{placements:rows,protected:[],summary:{placements:rows.length},scanToken:'scan-token',revision:{revisionId:2}}};
                    if(payload.approvalToken) return {studio:{changed:1}};
                    return {studio:{changed:0,approvalRequired:true,approvalToken:'approval-token',warningDetails:[{name:'stone_fence_02',key:'p1',shape:'Block',reason:'enlarged',excessStuds:[0,0,0.32]}]}};
                };
                window.calls=[];
            }""")
            page.locator('button[data-pr-action="sync"]').click()
            notice=page.locator('.pr-collision-confirm')
            notice.wait_for(state='visible')
            self.assertIn('0.320', notice.inner_text())
            self.assertTrue(page.locator('#pr-scan').is_disabled())
            notice.locator('[data-pr-decline]').click()
            self.assertEqual(page.evaluate('calls.length'),1)
            self.assertIn('Place не изменён',page.locator('#pr-action-status').inner_text())
            page.locator('button[data-pr-action="transform-sync"]').click()
            notice.wait_for(state='visible')
            notice.locator('[data-pr-accept]').click()
            page.wait_for_function('calls.length===4 && !document.querySelector("#pr-scan").disabled')
            self.assertEqual(page.evaluate('calls[2].approvalToken'),'approval-token')
            self.assertEqual(page.evaluate('calls[2].keys'),['p1'])
            self.assertEqual(page.evaluate('calls[2].phase'),'transform-sync')
            self.assertEqual(errors, [])
            browser.close()
