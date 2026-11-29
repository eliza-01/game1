# Local process ownership and readiness. No global process-name kills.
function get-game1-port-process([int]$port) {
    $owners = @(get-nettcpconnection -localport $port -state listen -erroraction silentlycontinue | select-object -expandproperty owningprocess -unique)
    if ($owners.count -gt 1) { throw "multiple listeners on port $port" }
    if ($owners.count -eq 1) { return (get-ciminstance win32_process -filter "ProcessId=$($owners[0])") }
    return $null
}

function test-game1-process-path($process, [string]$path) {
    if (-not $process -or -not $process.commandline) { return $false }
    # Match an entire command argument, not a sibling directory or filename suffix.
    $pattern = '(?:^|\s)"?' + [regex]::escape($path) + '"?(?:\s|$)'
    return ($process.commandline -match $pattern)
}

function get-game1-agent([string]$pidfile, [string]$scriptpath) {
    if (-not (test-path -literalpath $pidfile)) { return $null }
    $saved = ([string](get-content -literalpath $pidfile -raw)).trim()
    if ($saved -notmatch '^\d+$') { return $null }
    $process = get-ciminstance win32_process -filter "ProcessId=$saved"
    if ($process -and $process.name -match '^python(?:w|[0-9.]*)?\.exe$' -and (test-game1-process-path $process $scriptpath)) { return $process }
    return $null
}
