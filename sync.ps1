[CmdletBinding()]param([switch]$InstallPlugin,[switch]$Status,[switch]$Restart)
$erroractionpreference = 'stop'
$root = $psscriptroot
. (join-path $root 'system\tools\local-services.ps1')
$project = join-path $root 'default.project.json'
$name = (get-content -literalpath $project -raw | convertfrom-json).name
$runtime = join-path $root '.control-center'
$port = 34882
# Status helper reads /api/rojo (MessagePack in Rojo 7.7+).

function read-rojo {
    $script:rojoProbeError = $null
    try {
        $raw = & python (join-path $root 'system\tools\rojo_status.py') $port
        if ($lastexitcode -ne 0) { throw 'Rojo status helper failed' }
        $result = $raw | convertfrom-json
        if (-not $result.ok) { throw $result.error }
        return $result.info
    } catch {
        $script:rojoProbeError = $_.Exception.Message
        return $null
    }
}
function test-rojo-owned($process) {
    return ($process -and $process.name -eq 'rojo.exe' -and (test-game1-process-path $process $project))
}
function test-rojo-legacy($process) {
    return ($process -and $process.name -eq 'rojo.exe' -and $process.commandline -match '(?:^|\s)serve\s+"?default\.project\.json"?\s+--port\s+34882(?:\s|$)')
}
function show-rojo($process, $info) {
    write-host "rojo ready: 127.0.0.1:$port | pid $($process.processid) | version $($info.serverVersion) | session $($info.sessionId)" -foregroundcolor green
    if (test-rojo-owned $process) { write-host "logs: $runtime\rojo.log / rojo-error.log" }
    else { write-host 'existing legacy listener kept; close its old sync window once to migrate to managed startup' -foregroundcolor yellow }
}

$process = get-game1-port-process $port
$info = $null
if ($process) { $info = read-rojo }
$healthy = $process -and ($info.projectName -eq $name) -and $info.sessionId -and ((test-rojo-owned $process) -or (test-rojo-legacy $process))
if ($status) {
    if ($healthy) { show-rojo $process $info }
    elseif ($process) { write-host "rojo unavailable or unexpected listener: pid $($process.processid) on port $port | probe: $script:rojoProbeError | project: $($info.projectName) | process: $($process.name)" -foregroundcolor yellow }
    else { write-host "rojo stopped: port $port is not listening" -foregroundcolor yellow }
    return
}
if ($installplugin) {
    push-location $root
    try { rojo plugin install; if ($lastexitcode -ne 0) { throw 'rojo plugin installation failed' } }
    finally { pop-location }
}
if ($healthy -and -not $restart) { show-rojo $process $info; return }
if ($process -and -not (test-rojo-owned $process)) {
    throw "port $port already in use by pid $($process.processid); inspect the listener, no process was stopped; probe: $script:rojoProbeError; project: $($info.projectName); process: $($process.name)"
}
if ($process -and -not $restart) {
    throw "rojo is listening but not healthy; probe: $script:rojoProbeError; project: $($info.projectName)"
}
& python -c "import msgpack"
if ($lastexitcode -ne 0) { throw 'install system/tools/requirements-rojo.txt before starting Rojo' }
& python (join-path $root 'system\verify\verify.py')
if ($lastexitcode -ne 0) { throw 'verification failed; rojo was not stopped' }
if ($process) {
    # Verify the same owned listener again before stopping it.
    $current = get-game1-port-process $port
    if (-not (test-rojo-owned $current) -or $current.processid -ne $process.processid) { throw 'rojo listener changed; retry' }
    stop-process -id $current.processid -force
    wait-process -id $current.processid -timeout 10 -erroraction silentlycontinue
}
new-item -itemtype directory -force $runtime | out-null
$rojo = (get-command rojo -commandtype application -erroraction stop).source
$started = start-process -filepath $rojo -argumentlist @('serve', ('"' + $project + '"'), '--port', "$port") -workingdirectory $root -redirectstandardoutput (join-path $runtime 'rojo.log') -redirectstandarderror (join-path $runtime 'rojo-error.log') -windowstyle hidden -passthru
$deadline = (get-date).addseconds(30)
do {
    start-sleep -milliseconds 300
    $process = get-game1-port-process $port
    $info = read-rojo
    if ((test-rojo-owned $process) -and $info.projectName -eq $name -and $info.sessionId) { show-rojo $process $info; return }
    if ($process -and -not (test-rojo-owned $process)) { throw "unexpected listener on port $port" }
} while ((get-date) -lt $deadline)
throw "rojo did not become ready; inspect $runtime\rojo-error.log (launcher pid $($started.id))"
