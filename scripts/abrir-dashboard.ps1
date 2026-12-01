[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
$runtimePath = Join-Path $root 'runtime'
$windowPath = Join-Path $runtimePath 'dashboard-window.json'
$profilePath = Join-Path $env:LOCALAPPDATA 'PI40\DashboardEdgeProfile'
$dashboardUrl = 'http://localhost:3000/?boot=1'
$edgeCandidates = @(
    (Join-Path ${env:ProgramFiles(x86)} 'Microsoft\Edge\Application\msedge.exe'),
    (Join-Path $env:ProgramFiles 'Microsoft\Edge\Application\msedge.exe')
)
$edgePath = $edgeCandidates | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1

if (-not $edgePath) {
    throw 'Microsoft Edge não encontrado. Instale o Edge para abrir o dashboard em uma janela que possa ser fechada pelo atalho.'
}

New-Item -ItemType Directory -Path $runtimePath -Force | Out-Null
New-Item -ItemType Directory -Path $profilePath -Force | Out-Null

$arguments = '--app="{0}" --user-data-dir="{1}" --no-first-run --no-default-browser-check' -f `
    $dashboardUrl, $profilePath
$browser = Start-Process -FilePath $edgePath -ArgumentList $arguments -PassThru
Start-Sleep -Seconds 2

$browser.Refresh()
$processId = $browser.Id
if ($browser.HasExited) {
    $profileArgument = '--user-data-dir="{0}"' -f $profilePath
    $browserProcess = Get-CimInstance Win32_Process | Where-Object {
        $_.ExecutablePath -eq $edgePath -and
        $_.CommandLine -like "*$profileArgument*" -and
        $_.CommandLine -notmatch '--type='
    } | Select-Object -First 1
    if (-not $browserProcess) {
        throw 'O Edge não permaneceu aberto com o perfil dedicado do dashboard.'
    }
    $processId = [int]$browserProcess.ProcessId
}

$window = [ordered]@{
    processId = $processId
    executable = $edgePath
    profilePath = $profilePath
    openedAt = (Get-Date).ToUniversalTime().ToString('o')
}
$json = $window | ConvertTo-Json
[IO.File]::WriteAllText($windowPath, $json, (New-Object System.Text.UTF8Encoding($false)))

Write-Host "Dashboard aberto em uma janela dedicada do Microsoft Edge: $dashboardUrl"
