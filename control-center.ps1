[CmdletBinding()]param([switch]$NoBrowser,[switch]$RestartAgent,[switch]$BuildWeb)
$erroractionpreference = 'stop'
$root = $psscriptroot
. (join-path $root 'system\tools\local-services.ps1')
$runtime = join-path $root '.control-center'
new-item -itemtype directory -force $runtime | out-null
$pidfile = join-path $runtime 'agent.pid'
$agentpath = join-path $root 'system\control-center\host_agent.py'
$agent = get-game1-agent $pidfile $agentpath
$listener = get-game1-port-process 43821
if ($listener -and -not (test-game1-agent-listener $listener $agent $agentpath)) {
    throw "host agent port 43821 occupied by untracked pid $($listener.processid); no process was stopped"
}
if ($restartagent -and $agent) {
    stop-process -id $agent.processid -force
    wait-process -id $agent.processid -timeout 10 -erroraction silentlycontinue
    wait-game1-agent-workers $agent $agentpath
    $agent = $null
}
# Compose reconciles only changed services. Do not tear down MySQL for patch updates.
push-location (join-path $root 'system\control-center')
try {
    if ($buildweb) { docker compose build control-center; if ($lastexitcode -ne 0) { throw 'control center web build failed' } }
    docker compose up -d
    if ($lastexitcode -ne 0) { throw 'control center compose failed' }
} finally { pop-location }
# The Windows task, not Docker, owns Rojo and receives native project file changes.
# Only an explicitly installed/enabled task starts alongside Control Center.
try { & (join-path $root 'sync.ps1') -action ensure }
catch { write-warning ('rojo companion unchanged: ' + $_.Exception.Message) }
if (-not $agent) {
    $p = start-process python -argumentlist ('-u "' + $agentpath + '" --supervise') -workingdirectory $root -redirectstandardoutput (join-path $runtime 'agent.log') -redirectstandarderror (join-path $runtime 'agent-error.log') -passthru -windowstyle hidden
    $p.id | set-content -literalpath $pidfile
    write-host 'host agent started; waiting for readiness'
} else { write-host "host agent kept: pid $($agent.processid)" }
$deadline = (get-date).addseconds(90)
do {
    try {
        $info = invoke-restmethod -uri 'http://127.0.0.1:43820/api/agent/info' -timeoutsec 3 -erroraction stop
        $owner = get-game1-port-process 43821
        $expected = get-game1-agent $pidfile $agentpath
        if ((test-game1-agent-listener $owner $expected $agentpath) -and $info.project -eq 'game1' -and $info.projectRoot -eq $root) {
            write-host 'game1 control center ready: http://127.0.0.1:43820' -foregroundcolor green
            if (-not $nobrowser) { start-process 'http://127.0.0.1:43820' }
            return
        }
    } catch { }
    start-sleep -milliseconds 500
} while ((get-date) -lt $deadline)
throw "control center not ready; inspect $runtime\agent-error.log and docker compose logs control-center"
