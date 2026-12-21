[CmdletBinding()]param(
    [switch]$InstallPlugin,[switch]$Status,[switch]$Restart,
    [ValidateSet('start','stop','status','ensure')][string]$Action
)
$erroractionpreference = 'stop'
$root = $psscriptroot
. (join-path $root 'system\tools\local-services.ps1')
. (join-path $root 'system\tools\rojo-identity.ps1')
$project = join-path $root 'default.project.json'
$name = (get-content -literalpath $project -raw | convertfrom-json).name
$runtime = join-path $root '.control-center'

if ($action) {
    if ($installplugin -or $status -or $restart) { throw 'use -action by itself for managed Rojo' }
    $taskName = 'Eyesland-Rojo-34872'
    $managedPort = 34872
    $supervisor = join-path $root 'system\tools\rojo_supervisor.py'
    $python = (get-command python -commandtype application -erroraction stop | select-object -first 1).source
    $pythonw = join-path (split-path -parent $python) 'pythonw.exe'
    $arguments = '-B "' + $supervisor + '" run "' + $project + '" ' + $managedPort
    $identity = whoami /user /fo csv /nh | convertfrom-csv -header account,sid
    if ($lastexitcode -ne 0 -or -not $identity.sid) { throw 'cannot verify the interactive Windows user' }
    $owner = "$env:userdomain\$env:username"
    $acceptedOwners = @($owner, $identity.sid)
    if ($env:userdomain -eq $env:computername) { $acceptedOwners += $env:username }
    # Task Scheduler CIM exposes numeric state, interactive logon, and least privilege.
    $taskDisabled = 1
    $interactiveLogon = 3
    $leastPrivilege = 0
    $task = get-scheduledtask -taskname $taskName -taskpath '\' -erroraction silentlycontinue
    if ($action -eq 'ensure' -and (-not $task -or [int]$task.state -eq $taskDisabled)) { return }
    if ($task -and ($task.actions.count -ne 1 -or $task.actions[0].execute -ne $pythonw -or
                   $task.actions[0].arguments -ne $arguments -or $task.actions[0].workingdirectory -ne $root -or
                   $task.principal.userid -notin $acceptedOwners -or
                   [int]$task.principal.logontype -ne $interactiveLogon -or
                   [int]$task.principal.runlevel -ne $leastPrivilege)) {
        throw 'the task name is already in use with a different action; it was not changed'
    }
    function read-managed-rojo {
        $raw = & $python -B $supervisor status $project $managedPort
        if ($lastexitcode -ne 0) { throw 'managed Rojo status unavailable' }
        return $raw | convertfrom-json
    }
    switch ($action) {
        'status' {
            $managed = read-managed-rojo
            if ($managed.managed -and $managed.childPid -and $managed.listening) {
                $raw = & $python -B (join-path $root 'system\tools\rojo_status.py') $managedPort
                $probe = $raw | convertfrom-json
                if ($probe.ok -and $probe.info.projectName -eq $name) {
                    write-host "managed rojo: 127.0.0.1:$managedPort | pid $($managed.childPid) | version $($probe.info.serverVersion) | session $($probe.info.sessionId)"
                } else { write-host 'managed rojo launched; protocol not ready' }
            } elseif ($managed.listening -and -not $managed.childPid) { write-host "port $managedPort already occupied; listener untouched" }
            elseif ($managed.managed -or $managed.reserved) { write-host 'managed rojo waiting to start or retry' }
            else { write-host 'managed rojo is stopped' }
            if ($task) {
                $taskLabel = @('Unknown','Disabled','Queued','Ready','Running')[[int]$task.state]
                write-host "logon task: $taskLabel"
            }
            write-host "log: $($managed.log)"
        }
        { $_ -in @('start','ensure') } {
            $managed = read-managed-rojo
            if ($action -eq 'ensure' -and $managed.managed) { return }
            if ($managed.listening -and -not ($managed.managed -and $managed.childPid)) {
                throw "port $managedPort already occupied; its listener was not stopped"
            }
            if (-not (test-path -literalpath $pythonw -pathtype leaf)) { throw 'pythonw.exe is required for a hidden logon task' }
            if (-not $task) {
                $entry = new-scheduledtaskaction -execute $pythonw -argument $arguments -workingdirectory $root
                $trigger = new-scheduledtasktrigger -atlogon -user $owner
                $principal = new-scheduledtaskprincipal -userid $owner -logontype interactive -runlevel limited
                $settingsArgs = @{
                    multipleinstances = 'ignorenew'
                    startwhenavailable = $true
                    executiontimelimit = (new-timespan -seconds 0)
                    allowstartifonbatteries = $true
                    dontstopifgoingonbatteries = $true
                    restartcount = 3
                    restartinterval = (new-timespan -minutes 1)
                }
                $settings = new-scheduledtasksettingsset @settingsArgs
                $taskArgs = @{
                    taskname = $taskName
                    taskpath = '\'
                    action = $entry
                    trigger = $trigger
                    principal = $principal
                    settings = $settings
                    description = 'Eyesland local Rojo supervisor, no network exposure'
                }
                $task = register-scheduledtask @taskArgs
            }
            if ($action -eq 'start' -and [int]$task.state -eq $taskDisabled) {
                enable-scheduledtask -inputobject $task | out-null
            }
            if (-not $managed.managed) { start-scheduledtask -taskname $taskName -taskpath '\' }
            write-host 'managed rojo requested; check .\sync.ps1 -action status'
        }
        'stop' {
            # Stop the logon trigger before signaling the owned child's job.
            if ($task -and [int]$task.state -ne $taskDisabled) {
                disable-scheduledtask -inputobject $task | out-null
            }
            & $python -B $supervisor stop $project $managedPort
            if ($lastexitcode -ne 0) { throw 'managed Rojo did not confirm shutdown' }
        }
    }
    return
}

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
    return ((get-rojo-ownership $process $project) -eq 'owned')
}
function test-rojo-ready($process, $info) {
    return ($process -and ($info.projectName -eq $name) -and $info.sessionId -and ((get-rojo-ownership $process $project) -ne 'foreign'))
}
function show-rojo($process, $info) {
    write-host "rojo ready: 127.0.0.1:$port | pid $($process.processid) | version $($info.serverVersion) | session $($info.sessionId)" -foregroundcolor green
    if (test-rojo-owned $process) { write-host "logs: $runtime\rojo.log / rojo-error.log" }
    else { write-host 'existing Rojo session kept; project name verified by API, source directory not verified; automatic restart disabled for this listener' -foregroundcolor yellow }
}

$process = get-game1-port-process $port
$info = $null
if ($process) { $info = read-rojo }
$healthy = test-rojo-ready $process $info
if ($status) {
    if ($healthy) { show-rojo $process $info }
    elseif ($process) { write-host "rojo unavailable or unexpected listener: pid $($process.processid) on port $port | probe: $script:rojoProbeError | project: $($info.projectName) | process: $($process.name)" -foregroundcolor yellow }
    else { write-host "rojo stopped: port $port is not listening" -foregroundcolor yellow }
    return
}
if ($installplugin) {
    & (join-path $root 'system\studio-plugin\install-rojo-plugin.ps1')
}
if ($healthy -and -not $restart) { show-rojo $process $info; return }
if ($healthy -and $restart -and -not (test-rojo-owned $process)) {
    throw "rojo pid $($process.processid) is healthy but its source directory is not verified; stop that session manually only if you intend to restart it"
}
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
    if (-not (test-rojo-owned $current) -or $current.processid -ne $process.processid -or $current.creationdate -ne $process.creationdate) { throw 'rojo listener changed; retry' }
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
    if (test-rojo-ready $process $info) { show-rojo $process $info; return }
    if ($process -and (get-rojo-ownership $process $project) -eq 'foreign') { throw "unexpected listener on port $port" }
} while ((get-date) -lt $deadline)
throw "rojo did not become ready; inspect $runtime\rojo-error.log (launcher pid $($started.id))"
