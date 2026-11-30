$erroractionpreference = 'stop'
. (join-path $psscriptroot '..\tools\rojo-identity.ps1')
$project = 'E:\RobloxProjects\game1\default.project.json'
$cases = @(
    @{ commandline = '"C:\Users\User\.rokit\rojo.exe" serve'; name = 'rojo.exe'; expected = 'unverified' },
    @{ commandline = 'rojo.exe serve default.project.json --port 34882'; name = 'rojo.exe'; expected = 'unverified' },
    @{ commandline = 'rojo.exe serve --port 34882'; name = 'rojo.exe'; expected = 'unverified' },
    @{ commandline = 'rojo.exe serve "e:\robloxprojects\game1\default.project.json" --port 34882'; name = 'rojo.exe'; expected = 'owned' },
    @{ commandline = 'rojo.exe serve E:/RobloxProjects/game1/default.project.json --port 34882'; name = 'rojo.exe'; expected = 'owned' },
    @{ commandline = 'rojo.exe serve "E:\RobloxProjects\game1"'; name = 'rojo.exe'; expected = 'owned' },
    @{ commandline = 'rojo.exe serve "E:\RobloxProjects\game10\default.project.json"'; name = 'rojo.exe'; expected = 'foreign' },
    @{ commandline = 'rojo.exe serve "E:\Another Project\default.project.json"'; name = 'rojo.exe'; expected = 'foreign' },
    @{ commandline = ''; name = 'rojo.exe'; expected = 'unverified' },
    @{ commandline = 'python.exe serve'; name = 'python.exe'; expected = 'foreign' }
)
foreach ($case in $cases) {
    $result = get-rojo-ownership ([pscustomobject]$case) $project
    if ($result -ne $case.expected) { throw "ownership mismatch: $($case.commandline) => $result, expected $($case.expected)" }
}
write-host "rojo identity cases passed: $($cases.count)"
