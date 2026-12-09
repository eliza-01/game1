[CmdletBinding()]param([string]$pluginsdirectory)
$erroractionpreference = 'stop'
$root = (resolve-path (join-path $psscriptroot '..\..')).path
if (get-process -name RobloxStudioBeta -erroraction silentlycontinue) {
    throw 'close Roblox Studio before installing Rojo'
}
if (-not $pluginsdirectory) {
    if (-not $env:localappdata) { throw 'LOCALAPPDATA is not available' }
    $pluginsdirectory = join-path $env:localappdata 'Roblox\Plugins'
}
# Pinned CLI/protocol unchanged. Never silently reinstall the unfixed 7.7.1 bundle.
$pin = '7.7.1'
$commit = 'ad67017913a3aa908ac1ccd2443ea43533742a15'
$manifest = get-content -literalpath (join-path $root 'rokit.toml') -raw
if ($manifest -notmatch 'rojo-rbx/rojo@7\.7\.1["'']') {
    throw 'Rojo pin changed; review upstream #1351 before installing this backport'
}
$work = join-path $env:temp ('game1-rojo-' + [guid]::newguid().tostring('N'))
$installed = join-path $pluginsdirectory 'Rojo.rbxm'
$duplicate = join-path $pluginsdirectory 'Rojo.rbxmx'
if (test-path -literalpath $duplicate) {
    throw "duplicate local Rojo.rbxmx found: $duplicate; back it up outside Plugins before retrying"
}
push-location $root
try {
    $version = & rojo --version
    if ($lastexitcode -ne 0 -or ($version -join ' ') -notmatch '\b7\.7\.1\b') { throw 'expected Rojo CLI 7.7.1' }
    git clone --branch "v$pin" --depth 1 --recurse-submodules https://github.com/rojo-rbx/rojo.git $work
    if ($lastexitcode -ne 0) { throw 'Rojo clone failed' }
    git -C $work fetch --depth 1 origin $commit
    if ($lastexitcode -ne 0) { throw 'Rojo upstream fix fetch failed' }
    git -C $work checkout $commit -- plugin/src/preloadAssets.luau
    if ($lastexitcode -ne 0) { throw 'Rojo backport failed' }
    remove-item -literalpath (join-path $work 'plugin/src/preloadAssets.lua')
    $source = get-content -literalpath (join-path $work 'plugin/src/preloadAssets.luau') -raw
    if ($source -notmatch 'Instance\.new\("Sound"\)' -or $source -notmatch 'PreloadAsync\(') { throw 'unexpected upstream preload module' }
    $project = join-path $work 'plugin.project.json'
    $binary = join-path $work 'Rojo.rbxm'
    $xmlpath = join-path $work 'Rojo.rbxmx'
    & rojo build $project -o $xmlpath
    if ($lastexitcode -ne 0) { throw 'Rojo XML audit build failed' }
    # XML audit: Rojo/rbx-dom may serialize Source as string instead of ProtectedString.
    $xml = new-object System.Xml.XmlDocument
    $xml.preservewhitespace = $true
    $xml.load($xmlpath)
    $modules = @($xml.selectnodes('//Item[@class="ModuleScript"][Properties/string[@name="Name"]="preloadAssets"]'))
    if ($modules.count -ne 1) { throw 'Rojo build must contain exactly one preloadAssets module' }
    $sources = @($modules[0].selectnodes('Properties/*[@name="Source"]'))
    if ($sources.count -ne 1 -or $sources[0].localname -cnotin @('string', 'ProtectedString')) {
        throw 'Rojo preloadAssets must contain exactly one text Source property'
    }
    $compiled = $sources[0].innertext
    if ($compiled -notmatch 'Instance\.new\("Sound"\)' -or $compiled -notmatch 'PreloadAsync\(') {
        throw 'Rojo build does not contain typed sound preload'
    }
    # XML normalizes CRLF; otherwise the embedded module must match the pinned source.
    if (($compiled -replace '\r\n?', "`n").trimend("`n") -cne ($source -replace '\r\n?', "`n").trimend("`n")) {
        throw 'Rojo built preloadAssets differs from pinned upstream source'
    }
    & rojo build $project -o $binary
    if ($lastexitcode -ne 0 -or -not (test-path -literalpath $binary -pathtype leaf)) { throw 'Rojo binary build failed' }
    new-item -itemtype directory -force $pluginsdirectory | out-null
    if (get-process -name RobloxStudioBeta -erroraction silentlycontinue) { throw 'Studio reopened; installation refused' }
    # Keep backups OUTSIDE Plugins so Studio cannot execute both versions.
    if (test-path -literalpath $installed) {
        $backups = join-path $root '.control-center\rojo-plugin-backups'
        new-item -itemtype directory -force $backups | out-null
        copy-item -literalpath $installed -destination (join-path $backups ('Rojo-' + [guid]::newguid().tostring('N') + '.rbxm'))
    }
    $expected = (get-filehash -literalpath $binary -algorithm sha256).hash
    copy-item -literalpath $binary -destination $installed -force
    if ((get-filehash -literalpath $installed -algorithm sha256).hash -ne $expected) { throw 'installed Rojo hash mismatch' }
    write-host "Rojo $pin + #1351 installed: $installed"
    write-host "SHA256: $expected"
    write-host 'Studio Manage Plugins: keep only this local Rojo enabled; disable any Creator Store copy.'
} finally {
    pop-location
    if (test-path -literalpath $work) { remove-item -literalpath $work -recurse -force }
}
