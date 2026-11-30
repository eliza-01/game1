# A responsive Rojo project is safe to leave running, even when its command
# line cannot prove the working directory. Stopping it requires stronger proof.
function get-rojo-ownership($process, [string]$project) {
    if (-not $process -or $process.name -ne 'rojo.exe') { return 'foreign' }
    if (-not $process.commandline) { return 'unverified' }

    # Rojo serve accepts an optional positional project file/directory. A bare
    # serve or relative path cannot establish the process's working directory.
    $match = [regex]::match([string]$process.commandline, '^\s*(?:"[^"]+"|\S+)\s+serve(?:\s+(?:"(?<quoted>[^"]+)"|(?<bare>\S+)))?(?:\s|$)', 'IgnoreCase')
    if (-not $match.success) { return 'unverified' }
    $argument = $match.groups['quoted'].value
    if (-not $argument) { $argument = $match.groups['bare'].value }
    if ($argument -notmatch '^(?:[a-z]:[\\/]|[\\/]{2})') { return 'unverified' }

    try {
        $candidate = [io.path]::getfullpath($argument).trimend([char[]]@('\','/'))
        $expected = [io.path]::getfullpath($project)
        $directory = [io.path]::getdirectoryname($expected).trimend([char[]]@('\','/'))
        if ($candidate -eq $expected -or $candidate -eq $directory) { return 'owned' }
        return 'foreign'
    } catch {
        return 'unverified'
    }
}
