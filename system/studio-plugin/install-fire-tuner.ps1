# Explicit opt-in installation of Fire Tuner M723. Independent from Game1Bridge.
$ErrorActionPreference = 'Stop'
$source = Join-Path $PSScriptRoot 'fire-tuner\fire_bone.lua'
if (-not (Test-Path -LiteralPath $source -PathType Leaf)) { throw "Missing Fire Tuner script: $source" }
$module = Join-Path $PSScriptRoot 'fire-tuner\fire_block.lua'
if (-not (Test-Path -LiteralPath $module -PathType Leaf)) { throw "Missing Block Fire module: $module" }
$template = [System.IO.File]::ReadAllText($source)
$factory = [System.IO.File]::ReadAllText($module)
$profile = Join-Path $PSScriptRoot '..\..\src\shared\world\BlockFireProfile.luau'
$profileSource = [System.IO.File]::ReadAllText($profile)
$profileMarker = '__GAME1_BLOCK_PROFILE__'
if ([regex]::Matches($factory, $profileMarker).Count -ne 1) { throw 'Block Fire profile marker mismatch' }
$factory = $factory.Replace($profileMarker, ('(function()' + "`n" + $profileSource + "`n" + 'end)()'))
$marker = '__GAME1_BLOCK_MODULE__'
if ([regex]::Matches($template, $marker).Count -ne 1) { throw 'Fire Tuner module marker mismatch' }
# Keep a single installed local plugin script, with separate authored source modules.
$bundle = $template.Replace($marker, ('(function()' + "`n" + $factory + "`n" + 'end)()'))
$suspension = [System.IO.File]::ReadAllText((Join-Path $PSScriptRoot 'fire-tuner\fire_suspension.lua'))
$systemFolders = [System.IO.File]::ReadAllText((Join-Path $PSScriptRoot '..\..\src\shared\world\WorkspaceSystemFolders.luau'))
$systemMarker = '__GAME1_SYSTEM_FOLDERS__'
if ([regex]::Matches($suspension, $systemMarker).Count -ne 1) { throw 'System folders marker mismatch' }
$suspension = $suspension.Replace($systemMarker, ('(function()' + "`n" + $systemFolders + "`n" + 'end)()'))
$pose = [System.IO.File]::ReadAllText((Join-Path $PSScriptRoot '..\..\src\shared\world\LandscapeSuspensionPose.luau'))
$poseMarker = '__GAME1_SUSPENSION_POSE__'
$suspensionMarker = '__GAME1_SUSPENSION_MODULE__'
if ([regex]::Matches($suspension, $poseMarker).Count -ne 1 -or [regex]::Matches($bundle, $suspensionMarker).Count -ne 1) { throw 'Suspension module marker mismatch' }
$suspension = $suspension.Replace($poseMarker, ('(function()' + "`n" + $pose + "`n" + 'end)()'))
$bundle = $bundle.Replace($suspensionMarker, ('(function()' + "`n" + $suspension + "`n" + 'end)()'))

$orb = [System.IO.File]::ReadAllText((Join-Path $PSScriptRoot 'fire-tuner\fire_orb.lua'))
$orbMarker = '__GAME1_ORB_MODULE__'
if ([regex]::Matches($bundle, $orbMarker).Count -ne 1) { throw 'Firefly module marker mismatch' }
$bundle = $bundle.Replace($orbMarker, ('(function()' + "`n" + $orb + "`n" + 'end)()'))

$palette = [System.IO.File]::ReadAllText((Join-Path $PSScriptRoot 'modules\StudioColorPalette.luau'))
$paletteMarker = '__GAME1_COLOR_PALETTE__'
if ([regex]::Matches($bundle, $paletteMarker).Count -ne 1) { throw 'Color palette module marker mismatch' }
$bundle = $bundle.Replace($paletteMarker, ('(function()' + "`n" + $palette + "`n" + 'end)()'))

if (-not $env:LOCALAPPDATA) { throw 'LOCALAPPDATA is not available' }
$destination = Join-Path $env:LOCALAPPDATA 'Roblox\Plugins\fire_bone.lua'
$backupRoot = Join-Path $env:LOCALAPPDATA 'Game1\FireTunerBackups'
New-Item -ItemType Directory -Force -Path (Split-Path $destination) | Out-Null
if (Test-Path -LiteralPath $destination -PathType Leaf) {
    New-Item -ItemType Directory -Force -Path $backupRoot | Out-Null
    $backup = Join-Path $backupRoot ('fire_bone_before_m723_' + (Get-Date -Format 'yyyyMMdd_HHmmss_fff') + '.lua')
    Copy-Item -LiteralPath $destination -Destination $backup -ErrorAction Stop
    Write-Host "Existing Fire Tuner backed up: $backup"
}
$staged = Join-Path $backupRoot ('fire_bone_stage_' + [guid]::NewGuid().ToString('N') + '.lua')
New-Item -ItemType Directory -Force -Path $backupRoot | Out-Null
try {
    [System.IO.File]::WriteAllText($staged, $bundle, [System.Text.UTF8Encoding]::new($false))
    Copy-Item -LiteralPath $staged -Destination $destination -Force -ErrorAction Stop
    if ((Get-FileHash -LiteralPath $staged -Algorithm SHA256).Hash -ne (Get-FileHash -LiteralPath $destination -Algorithm SHA256).Hash) {
        throw 'Fire Tuner installation hash mismatch'
    }
} finally {
    Remove-Item -LiteralPath $staged -Force -ErrorAction SilentlyContinue
}
Write-Host "Fire Tuner M752 installed: $destination"
Write-Host 'Restart Roblox Studio. This script never installs through Game1Bridge.'
