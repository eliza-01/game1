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

function test-game1-agent-worker($process, $agent, [string]$scriptpath) {
    if (-not $process -or -not $agent) { return $false }
    return ($process.parentprocessid -eq $agent.processid -and
        $process.name -match '^python(?:w|[0-9.]*)?\.exe$' -and
        (test-game1-process-path $process $scriptpath) -and
        (test-game1-process-path $process '--worker'))
}

function test-game1-agent-listener($listener, $agent, [string]$scriptpath) {
    if (-not $listener -or -not $agent) { return $false }
    return ($listener.processid -eq $agent.processid -or
        (test-game1-agent-worker $listener $agent $scriptpath))
}

function wait-game1-agent-workers($agent, [string]$scriptpath) {
    $workers = get-ciminstance win32_process -filter "ParentProcessId=$($agent.processid)" |
        where-object { test-game1-agent-worker $_ $agent $scriptpath }
    foreach ($worker in $workers) {
        $process = get-process -id $worker.processid -erroraction silentlycontinue
        if ($process -and -not $process.waitforexit(90000)) {
            throw "host agent worker $($worker.processid) is finishing active work"
        }
    }
}
