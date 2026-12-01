[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'

$startScript = Join-Path $PSScriptRoot 'pi40-dia.ps1'
$openScript = Join-Path $PSScriptRoot 'abrir-dashboard.ps1'
$backendUrl = 'http://localhost:3000'
$startup = Start-Process -FilePath 'powershell.exe' -NoNewWindow -PassThru -ArgumentList @(
    '-NoProfile',
    '-ExecutionPolicy', 'Bypass',
    '-File', ('"' + $startScript + '"'),
    '-Action', 'Start'
)

$deadline = (Get-Date).AddMinutes(3)
$apiReady = $false
while ((Get-Date) -lt $deadline) {
    try {
        $response = Invoke-WebRequest -UseBasicParsing -TimeoutSec 2 "$backendUrl/health"
        if ($response.StatusCode -ge 200 -and $response.StatusCode -lt 300) {
            $apiReady = $true
            break
        }
    }
    catch {
    }

    $startup.Refresh()
    if ($startup.HasExited) { break }
    Start-Sleep -Seconds 1
}

if (-not $apiReady) {
    $startup.Refresh()
    if ($startup.HasExited -and $startup.ExitCode -ne 0) {
        throw "A inicialização da PI40 falhou com código $($startup.ExitCode); o dashboard não foi aberto."
    }
    throw 'A API não ficou disponível em 3 minutos; o dashboard não foi aberto. Verifique o Rancher Desktop.'
}

& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $openScript
if ($LASTEXITCODE -ne 0) {
    throw "Não foi possível abrir o dashboard (código $LASTEXITCODE)."
}

$startup.WaitForExit()
if ($startup.ExitCode -ne 0) {
    exit $startup.ExitCode
}

exit 0
