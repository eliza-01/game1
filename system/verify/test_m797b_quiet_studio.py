"""M797b: execute actual account-store modules with narrow Luau-to-Lua adaptation.
Windows plugin install and Studio engine acceptance remain native-only.
"""
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[2]
SERVER = ROOT / 'src/server'


def lua_source(path):
    s = path.read_text(encoding='utf-8')
    # These modules only use single-line function annotations, local table/any
    # annotations and the explicitly enumerated Luau expressions below.
    s = re.sub(r'^(\s*(?:local function|function) [^(]+\()([^)]*)(\))(?::[^\n]*?(?= return | end$|\n))?',
               lambda m: m[1]+re.sub(r':\s*[A-Za-z]+\??', '', m[2])+m[3], s, flags=re.M)
    s = re.sub(r'^(\s*local \w+):[^\n=]+(=)', r'\1\2', s, flags=re.M)
    s = s.replace('Roster.Decode(if ok then raw else nil)', 'Roster.Decode(ok and raw or nil)')
    s = s.replace('expected = if ok then raw else nil', 'expected = ok and raw or nil')
    s = s.replace('tostring(if conflict then "revision_conflict" else lastError)', 'tostring(conflict and "revision_conflict" or lastError)')
    s = s.replace('return if record then decodeFrame(record.lastWorldCFrame) else nil', 'return record and decodeFrame(record.lastWorldCFrame) or nil')
    s = s.replace('Colors.Normalize(if raw then raw.colors else nil)', 'Colors.Normalize(raw and raw.colors or nil)')
    s = s.replace('Colors.Add(if previous then previous.colors else nil, value)', 'Colors.Add(previous and previous.colors or nil, value)')
    s = s.replace('return if ok then result else {ok = false}', 'return ok and result or {ok = false}')
    s = s.replace('color :: string', 'color').replace('(remote :: RemoteFunction).OnServerInvoke', 'remote.OnServerInvoke')
    # Function expressions (not declarations) in Bind.
    s = s.replace('function(player: Player, action: any, value: any)', 'function(player, action, value)')
    return s


class QuietStudioM797b(unittest.TestCase):
    def run_lua(self, sources, script):
        lua = shutil.which('texlua') or shutil.which('lua')
        if not lua:
            self.skipTest('Lua interpreter unavailable')
        with tempfile.TemporaryDirectory() as d:
            base = Path(d)
            args = []
            for i, source in enumerate(sources):
                file = base / f'module{i}.lua'
                file.write_text(source, encoding='utf-8')
                args.append(str(file))
            f = base / 'test.lua'
            f.write_text(script, encoding='utf-8')
            r = subprocess.run([lua, str(f), *args], capture_output=True, text=True, timeout=20)
            self.assertEqual(r.returncode, 0, r.stdout + r.stderr)

    def test_account_store_studio_and_live(self):
        paths = [SERVER/'localization/PlayerLanguageService.luau',
                 SERVER/'character/CharacterCreationProfileStore.luau',
                 SERVER/'character/CharacterCreationSavedColorStore.luau',
                 SERVER/'character/CharacterProfileRoster.luau',
                 ROOT/'src/shared/character/CharacterCreationSavedColors.luau']
        self.run_lua([lua_source(p) for p in paths], r'''
table.freeze = function(t) return t end
table.find = function(t,v) for i,x in ipairs(t) do if x==v then return i end end end
typeof = type
local Roster=assert(loadfile(arg[4]))()
local Colors=assert(loadfile(arg[5]))()
local function exercise(studio, failure)
    local calls={open=0,read=0,write=0}; local warnings,infos={},{}
    local dbs={}; local ds={}
    function ds:GetDataStore(name)
        calls.open=calls.open+1
        if failure=='open' then error('offline') end
        local db={value=nil}
        function db:GetAsync(key)
            calls.read=calls.read+1
            if failure=='read' then error('read failed') end
            return Roster.Copy(self.value)
        end
        function db:SetAsync(key,value)
            calls.write=calls.write+1
            if failure=='write' then error('write failed') end
            self.value=Roster.Copy(value)
        end
        function db:UpdateAsync(key,callback)
            calls.write=calls.write+1
            if failure=='write' then error('write failed') end
            local value=callback(Roster.Copy(self.value))
            if value~=nil then self.value=Roster.Copy(value) end
            return value
        end
        dbs[name]=db; return db
    end
    local signal={Connect=function() end}
    local players={PlayerAdded=signal,PlayerRemoving=signal}
    local player={Parent=players,UserId=7,attrs={CharacterCreationStatus='creation'}}
    function player:SetAttribute(k,v) self.attrs[k]=v end
    function player:GetAttribute(k) return self.attrs[k] end
    function players:GetPlayers() return {player} end
    local languageRemote={IsA=function() return true end}
    local remotes={FindFirstChild=function(_,name) assert(name=='SetPlayerLanguage'); return languageRemote end}
    local tree={}; function tree:WaitForChild(name) if name=='GameTextCatalog' then return {} end return name end
    -- Return a child namespace for chained lookups; final require gets a name.
    local namespace={WaitForChild=function(_,n) return n end}
    local shared={WaitForChild=function() return namespace end}
    local rs={WaitForChild=function() return shared end,FindFirstChild=function(_,n) assert(n=='Game1Remotes'); return remotes end}
    local serial=0; local clock=0; local paletteRemote
    local services={DataStoreService=ds,Players=players,ReplicatedStorage=rs,
        RunService={IsStudio=function() return studio end},HttpService={GenerateGUID=function() serial=serial+1; return 'id'..serial end}}
    local deps={CharacterProfileRoster=Roster,CharacterCreationSavedColors=Colors,
        Balance={NormalizeXP=function(x)return x or 0 end,NormalizeGold=function(x)return x or 0 end,LevelForXP=function()return 1 end},
        LanguageContract={IsSupported=function(v)return v=='en-us' end}}
    local env=setmetatable({game={GetService=function(_,n)return assert(services[n]) end},script={Parent=namespace},
        require=function(n)return assert(deps[n],n)end,task={spawn=function(fn,...)fn(...)end},
        warn=function(...) warnings[#warnings+1]={...} end,print=function(...) infos[#infos+1]={...} end,
        Instance={new=function(n)assert(n=='RemoteFunction'); paletteRemote={}; return paletteRemote end},
        os={clock=function() clock=clock+2; return clock end}}, {__index=_G})
    local language=assert(loadfile(arg[1],'t',env))(); language.Start()
    local profile=assert(loadfile(arg[2],'t',env))()
    local palette=assert(loadfile(arg[3],'t',env))(); palette.Bind(remotes)
    assert(player.attrs.Game1LanguageReady==true)
    local l=languageRemote.OnServerInvoke(player,'en-us')
    assert(l.ok and l.locale=='en-us' and player.attrs.Game1LanguageChoice=='en-us')
    local _,persistent,loaded=profile.Load(player)
    local colors=paletteRemote.OnServerInvoke(player,'read')
    if studio then
        assert(calls.open==0 and calls.read==0 and calls.write==0)
        assert(loaded and not persistent and not l.persisted and colors.ok and not colors.persisted)
        local ok,saved=profile.Create(player,'human_male',{}); assert(ok and not saved)
        assert(profile.Get(player).archetype=='human_male' and profile.Save(player))
        local list,id,p=profile.List(player); assert(#list==1 and not p and profile.Delete(player,id))
        local c=paletteRemote.OnServerInvoke(player,'save','#abcdef'); assert(c.ok and not c.persisted and c.colors[1]=='#ABCDEF')
        c=paletteRemote.OnServerInvoke(player,'read'); assert(c.colors[1]=='#ABCDEF')
        assert(calls.open==0 and calls.read==0 and calls.write==0 and #warnings==0 and #infos==2)
    elseif failure=='open' or failure=='read' then
        assert(not loaded and not persistent and not colors.ok and not profile.Ready(player))
        assert(not profile.Create(player,'human_male',{}))
        assert(calls.open==3 and #warnings>0)
        if failure=='open' then assert(calls.read==0 and calls.write==0) end
    elseif failure=='write' then
        assert(loaded and persistent and colors.ok and not l.persisted)
        assert(not profile.Create(player,'human_male',{}))
        assert(not profile.Ready(player))
        assert(not paletteRemote.OnServerInvoke(player,'save','#abcdef').ok and #warnings>0)
    else
        assert(loaded and persistent and l.persisted and colors.ok and colors.persisted)
        local ok,saved=profile.Create(player,'human_female',{}); assert(ok and saved)
        local c=paletteRemote.OnServerInvoke(player,'save','#abcdef'); assert(c.ok and c.persisted)
        assert(dbs.game1_character_profiles_v1.value.characters[1].archetype=='human_female')
        assert(calls.open==3 and calls.read==3 and calls.write==3 and #warnings==0)
    end
end
exercise(true,'open'); exercise(true,nil); exercise(false,nil)
exercise(false,'open'); exercise(false,'read'); exercise(false,'write')
''')

    def test_edit_cleanup_only_exact_toolbar_script(self):
        source = (ROOT/'system/verify/studio_m797b_clean_edit.luau').read_text(encoding='utf-8')
        self.run_lua([source.replace('in game:GetService("ServerScriptService"):GetChildren() do', 'in ipairs(game:GetService("ServerScriptService"):GetChildren()) do')], r'''
string.split=function(s,sep)local t={} for line in (s..sep):gmatch('(.-)'..sep) do t[#t+1]=line end return t end
local function run(running, scripts)
    local writes, selection=0,nil
    local services={RunService={IsRunning=function()return running end},
        ServerScriptService={GetChildren=function()return scripts end},Selection={Set=function(_,s)selection=s end}}
    local env=setmetatable({game={GetService=function(_,n)return services[n]end},
        workspace={SetAttribute=function()writes=writes+1 end},print=function()end},{__index=_G})
    local ok=pcall(assert(loadfile(arg[1],'t',env)))
    return ok,writes,selection
end
local function script(name,line,kind)
    return {Name=name,Source=string.rep('--\n',7)..line,Disabled=false,IsA=function(_,c)return c==kind end,GetFullName=function()return name end}
end
local target=script('Script','local toolbar=plugin:CreateToolbar("x")','Script')
local other=script('Other','local toolbar=plugin:CreateToolbar("x")','Script')
local innocent=script('Script','print("hello")','Script')
local ok,writes=run(true,{target}); assert(not ok and writes==0 and not target.Disabled)
ok,writes=run(false,{target,other}); assert(ok and writes==3 and target.Disabled and not other.Disabled)
local selected; ok,writes,selected=run(false,{innocent}); assert(ok and not innocent.Disabled and selected[1]==innocent)
target.Disabled=false; ok,writes,selected=run(false,{target,innocent}); assert(ok and not target.Disabled and #selected==2)
''')

    def test_client_session_only_is_informational(self):
        s = (ROOT/'src/client/localization/LanguageMenuController.luau').read_text()
        branch = s.split('elseif response.persisted == false then', 1)[1].split('end)', 1)[0]
        self.assertIn('if RunService:IsStudio() then', branch)
        self.assertIn('print("[game1][language] preference applied for this Studio session")', branch)
        self.assertIn('else\n                    warn(', branch)
        self.assertIn('warn("[game1][language] preference confirmation unavailable;', s)

    def test_all_project_rojo_install_routes_use_pinned_backport(self):
        installer = (ROOT/'system/studio-plugin/install-rojo-plugin.ps1').read_text()
        for path in ('sync.ps1', 'bootstrap.ps1'):
            s = (ROOT/path).read_text()
            self.assertIn('install-rojo-plugin.ps1', s)
            self.assertNotIn('rojo plugin install;', s)
        self.assertIn('ad67017913a3aa908ac1ccd2443ea43533742a15', installer)
        self.assertIn('preloadAssets.lua', installer)
        self.assertIn('preloadAssets.luau', installer)
        self.assertIn('rojo-plugin-backups', installer)
        self.assertLess(installer.index('Rojo build does not contain typed sound preload'), installer.index('copy-item -literalpath $binary -destination $installed'))
        self.assertIn('installed Rojo hash mismatch', installer)

    def test_rojo_xml_source_variants(self):
        installer = (ROOT/'system/studio-plugin/install-rojo-plugin.ps1').read_text()
        audit = installer.split('    # XML audit:', 1)[1].split('    & rojo build $project -o $binary', 1)[0]
        audit = '    # XML audit:' + audit
        source = 'local s = Instance.new("Sound")\nContentProvider:PreloadAsync({s})\n'
        fixtures = []
        for tag in ('string', 'ProtectedString'):
            root = ET.Element('roblox')
            props = ET.SubElement(ET.SubElement(root, 'Item', {'class':'ModuleScript'}), 'Properties')
            ET.SubElement(props, 'string', {'name':'Name'}).text = 'preloadAssets'
            ET.SubElement(props, tag, {'name':'Source'}).text = source
            fixtures.append((ET.tostring(root, encoding='unicode'), None))
        good = fixtures[0][0]
        typed_error = b'Rojo build does not contain typed sound preload'
        source_error = b'Rojo preloadAssets must contain exactly one text Source property'
        fixtures += [(good.replace('Instance.new', 'Other.new'), typed_error),
                     (good.replace('PreloadAsync', 'OtherAsync'), typed_error),
                     (good.replace('local s', 'local different'), b'Rojo built preloadAssets differs from pinned upstream source'),
                     (good.replace('name="Source"', 'name="Other"'), source_error),
                     (good.replace('<string name="Source">', '<string name="Source"/><string name="Source">'), source_error),
                     (good.replace('</roblox>', good.removeprefix('<roblox>').removesuffix('</roblox>')+'</roblox>'), b'Rojo build must contain exactly one preloadAssets module')]
        self.assertIn('Properties/*[@name="Source"]', audit)
        self.assertIn("@('string', 'ProtectedString')", audit)
        self.assertIn('differs from pinned upstream source', audit)
        ps = shutil.which('powershell') or shutil.which('pwsh')
        if not ps:
            self.skipTest('PowerShell unavailable; native XML audit NOT_RUN')
        with tempfile.TemporaryDirectory() as d:
            base = Path(d)
            script = base/'audit.ps1'
            script.write_text("param($xmlpath, $sourcepath)\n$erroractionpreference='stop'\ntry {\n$source=get-content -literalpath $sourcepath -raw\n"+audit+"\n} catch { [Console]::Error.WriteLine($_.Exception.Message); exit 1 }\n", encoding='utf-8')
            src = base/'source.luau'; src.write_text(source, encoding='utf-8')
            for i, (xml, expected) in enumerate(fixtures):
                f = base/'Rojo.rbxmx'; f.write_text(xml, encoding='utf-8')
                # Windows PowerShell may emit stderr in the local console code page.
                # Keep raw bytes: PYTHONUTF8 must not cause reader-thread failures.
                result = subprocess.run([ps, '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', str(script), str(f), str(src)], capture_output=True, timeout=30)
                with self.subTest(fixture=i):
                    if expected is None:
                        self.assertEqual(result.returncode, 0, (result.stdout, result.stderr))
                    else:
                        self.assertEqual(result.returncode, 1, (result.stdout, result.stderr))
                        self.assertIn(expected, result.stderr)

if __name__ == '__main__':
    unittest.main()
