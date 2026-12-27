# Explicit full shutdown only; not part of routine patch installation.
$erroractionpreference = 'stop'
$root = $psscriptroot
. (join-path $root 'system\tools\local-services.ps1')
$pidfile = join-path $root '.control-center\agent.pid'
$agentpath = join-path $root 'system\control-center\host_agent.py'
$agent = get-game1-agent $pidfile $agentpath
if ($agent) {
    stop-process -id $agent.processid -force
    wait-process -id $agent.processid -timeout 10 -erroraction silentlycontinue
    wait-game1-agent-workers $agent $agentpath
}
if (test-path -literalpath $pidfile) { remove-item -literalpath $pidfile -force }
push-location (join-path $root 'system\control-center')
try { docker compose down; if ($lastexitcode -ne 0) { throw 'control center shutdown failed' } }
finally { pop-location }
