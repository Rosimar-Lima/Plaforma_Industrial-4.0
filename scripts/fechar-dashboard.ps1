[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
$windowPath = Join-Path $root 'runtime\dashboard-window.json'
$expectedProfilePath = Join-Path $env:LOCALAPPDATA 'PI40\DashboardEdgeProfile'

if (-not (Test-Path -LiteralPath $windowPath)) {
    Write-Warning 'Não há uma janela dedicada do dashboard registrada para fechar.'
    return
}

$window = Get-Content -LiteralPath $windowPath -Raw -Encoding UTF8 | ConvertFrom-Json
$process = Get-CimInstance Win32_Process -Filter "ProcessId = $($window.processId)"
$profileMatches = $process -and
    $window.profilePath -eq $expectedProfilePath -and
    $process.ExecutablePath -eq $window.executable -and
    $process.CommandLine.IndexOf($expectedProfilePath, [StringComparison]::OrdinalIgnoreCase) -ge 0

if (-not $profileMatches) {
    Write-Warning 'A janela registrada não corresponde mais ao processo dedicado do dashboard; nenhuma outra janela foi fechada.'
    Remove-Item -LiteralPath $windowPath -Force
    return
}

$browser = Get-Process -Id ([int]$window.processId) -ErrorAction Stop
if (-not $browser.CloseMainWindow()) {
    Write-Warning 'O Edge não aceitou o pedido para fechar a janela do dashboard.'
    return
}

$deadline = (Get-Date).AddSeconds(10)
do {
    Start-Sleep -Milliseconds 200
    $browser.Refresh()
} while ($browser.MainWindowHandle -ne 0 -and (Get-Date) -lt $deadline)

if ($browser.MainWindowHandle -ne 0) {
    Write-Warning 'A janela dedicada do dashboard ainda está aberta após o pedido de fechamento.'
    return
}

Remove-Item -LiteralPath $windowPath -Force
Write-Host 'Janela do dashboard fechada.'
