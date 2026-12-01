[CmdletBinding()]
param(
    [ValidateSet('Start', 'Stop', 'Status')]
    [string]$Action = 'Status',

    [string]$DockerPath,
    [string]$DockerConfigPath
)

$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
$statusPath = Join-Path $root 'dashboard\frontend\system-status.json'
$installerPath = Join-Path $root 'gateway\scripts\install-service.ps1'
$serviceId = 'PI40Gateway'
$backendUrl = 'http://localhost:3000'
$script:dockerPath = $DockerPath
if ($DockerConfigPath) {
    $script:dockerConfigPath = $DockerConfigPath
}
elseif ($env:DOCKER_CONFIG) {
    $script:dockerConfigPath = $env:DOCKER_CONFIG
}
else {
    $script:dockerConfigPath = Join-Path $env:USERPROFILE '.docker'
}

$script:status = [ordered]@{
    state     = 'idle'
    action    = $null
    steps     = @()
    message   = ''
    updatedAt = $null
}

function Test-Administrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()

    # O gateway roda como LocalSystem (S-1-5-18). Ele já tem privilégio para
    # gerenciar o serviço, mas não pode mostrar o prompt de UAC; sem esta
    # exceção o script tentaria elevar a partir da sessão 0 e sairia sem agir.
    if ($identity.User -and $identity.User.Value -eq 'S-1-5-18') { return $true }

    $principal = [Security.Principal.WindowsPrincipal]::new($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Ensure-Administrator {
    if (Test-Administrator) { return }

    $dockerPath = Get-DockerCommand
    # Os atalhos .cmd chamam este script sem elevação; o UAC aparece aqui.
    # -Wait/-PassThru evita que o atalho manual reporte sucesso antes de o
    # processo elevado terminar (ou antes de o operador responder ao UAC).
    $elevated = Start-Process -FilePath 'powershell.exe' -Verb RunAs -PassThru -Wait -ArgumentList @(
        '-NoProfile',
        '-ExecutionPolicy', 'Bypass',
        '-File', ('"' + $PSCommandPath + '"'),
        '-Action', $Action,
        '-DockerPath', ('"' + $dockerPath + '"'),
        '-DockerConfigPath', ('"' + $script:dockerConfigPath + '"')
    )
    exit $elevated.ExitCode
}

function Write-Status {
    param(
        [string]$State = $script:status.state,
        [string]$Message = $script:status.message
    )

    $script:status.state = $State
    $script:status.message = $Message
    $script:status.updatedAt = (Get-Date).ToUniversalTime().ToString('o')
    $json = $script:status | ConvertTo-Json -Depth 6
    [IO.File]::WriteAllText($statusPath, $json, (New-Object System.Text.UTF8Encoding($false)))
}

function Initialize-Steps {
    param([string[]]$Definitions)

    $script:status.action = $Action
    $script:status.steps = @($Definitions | ForEach-Object {
        $parts = $_ -split '\|', 3
        [ordered]@{ id = $parts[0]; label = $parts[1]; status = 'pending'; detail = $parts[2] }
    })
    Write-Status -State 'running' -Message 'Operação iniciada.'
}

function Set-Step {
    param(
        [string]$Id,
        [string]$Status,
        [string]$Detail
    )

    $step = $script:status.steps | Where-Object { $_.id -eq $Id } | Select-Object -First 1
    if ($step) {
        $step.status = $Status
        $step.detail = $Detail
    }
    Write-Status
}

function Get-DockerCommand {
    if ($script:dockerPath) {
        & $script:dockerPath --config $script:dockerConfigPath compose version 2>$null | Out-Null
        if ($LASTEXITCODE -eq 0) { return $script:dockerPath }
        throw "Docker CLI não encontrou o plugin Compose na configuração '$script:dockerConfigPath'."
    }

    $candidates = @()
    $command = Get-Command docker -ErrorAction SilentlyContinue
    if ($command -and $command.Source) {
        $candidates += $command.Source
    }

    $fallback = 'C:\Program Files\Rancher Desktop\resources\resources\win32\bin\docker.exe'
    if (($candidates -notcontains $fallback) -and (Test-Path -LiteralPath $fallback)) {
        $candidates += $fallback
    }

    foreach ($candidate in $candidates) {
        if (-not (Test-Path -LiteralPath $candidate)) { continue }
        & $candidate --config $script:dockerConfigPath compose version 2>$null | Out-Null
        if ($LASTEXITCODE -eq 0) {
            $script:dockerPath = $candidate
            return $candidate
        }
    }

    throw 'Docker CLI com suporte a "docker compose" não encontrado. Abra o Rancher Desktop ou ajuste o PATH.'
}

function Wait-DockerReady {
    param([string]$DockerPath, [int]$Attempts = 60, [int]$DelaySeconds = 2)

    $announced = $false
    for ($i = 0; $i -lt $Attempts; $i++) {
        & $DockerPath --config $script:dockerConfigPath info --format '{{.ServerVersion}}' 2>$null | Out-Null
        if ($LASTEXITCODE -eq 0) { return }

        if (-not $announced) {
            Write-Host 'Aguardando o daemon Docker do Rancher Desktop...'
            $announced = $true
        }
        Start-Sleep -Seconds $DelaySeconds
    }

    throw "O daemon Docker não respondeu após $($Attempts * $DelaySeconds) segundos. Abra o Rancher Desktop e aguarde o runtime ficar pronto."
}

function Invoke-Docker {
    param([string[]]$DockerArguments)

    $docker = Get-DockerCommand
    Wait-DockerReady -DockerPath $docker
    Push-Location $root
    try {
        & $docker --config $script:dockerConfigPath @DockerArguments
        if ($LASTEXITCODE -ne 0) {
            throw "docker $($DockerArguments -join ' ') falhou com código $LASTEXITCODE."
        }
    }
    finally {
        Pop-Location
    }
}

function Test-HttpOk {
    param([string]$Url, [int]$TimeoutSec = 3)

    try {
        $response = Invoke-WebRequest -UseBasicParsing -TimeoutSec $TimeoutSec $Url
        return $response.StatusCode -ge 200 -and $response.StatusCode -lt 300
    }
    catch {
        return $false
    }
}

function Wait-ForUrl {
    param([string]$Url, [int]$Attempts = 40, [int]$DelaySeconds = 2)

    for ($i = 0; $i -lt $Attempts; $i++) {
        if (Test-HttpOk $Url) { return $true }
        Start-Sleep -Seconds $DelaySeconds
    }
    return $false
}

function Invoke-ServiceAction {
    param([string]$ServiceAction)

    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $installerPath -Action $ServiceAction
    if ($LASTEXITCODE -ne 0) {
        throw "install-service.ps1 -Action $ServiceAction falhou com código $LASTEXITCODE."
    }
}

function Wait-ServiceState {
    param([string]$Desired, [int]$Attempts = 20)

    for ($i = 0; $i -lt $Attempts; $i++) {
        $service = Get-Service -Name $serviceId -ErrorAction SilentlyContinue
        if ($service -and $service.Status -eq $Desired) { return $true }
        Start-Sleep -Seconds 1
    }
    return $false
}

switch ($Action) {
    'Status' {
        if (Test-Path -LiteralPath $statusPath) {
            Get-Content -LiteralPath $statusPath -Raw -Encoding UTF8
        }
        else {
            '{ "state": "idle", "steps": [], "message": "Nenhuma operação de sistema em andamento." }'
        }
    }

    'Stop' {
        Ensure-Administrator
        Initialize-Steps @(
            'dashboard|Pausar dashboard e stream|Ao detectar esta ação, o painel encerra o monitoramento e fecha o SSE.',
            'gateway|Parar serviço PI40Gateway|Interrompe a leitura ADS; nenhum comando é escrito no CLP.',
            'persistence|Confirmar últimos dados no banco|Conta as amostras já persistidas no PostgreSQL.',
            'containers|Parar todos os containers|Usa docker compose stop; o volume do banco não é removido.',
            'safe|Ambiente seguro|Confere que nenhum processo da PI40 ficou ativo.'
        )

        $current = 'dashboard'
        $persistenceWarning = $null
        try {
            Set-Step $current 'done' 'Dashboard pausado e stream fechado.'

            $current = 'gateway'
            Set-Step $current 'active' 'Parando o serviço PI40Gateway...'
            Invoke-ServiceAction -ServiceAction 'Stop'
            if (-not (Wait-ServiceState -Desired 'Stopped')) {
                throw "O serviço $serviceId não parou no tempo esperado."
            }
            Set-Step $current 'done' 'Serviço PI40Gateway parado.'

            $current = 'persistence'
            Set-Step $current 'active' 'Consultando o banco...'
            Start-Sleep -Seconds 2
            try {
                $databaseSettings = @(((Invoke-Docker -DockerArguments @(
                    'compose', 'exec', '-T', 'postgres', 'printenv', 'POSTGRES_USER', 'POSTGRES_DB'
                )) | Out-String).Trim() -split '\r?\n' | ForEach-Object { $_.Trim() })
                if ($databaseSettings.Count -ne 2 -or -not $databaseSettings[0] -or -not $databaseSettings[1]) {
                    throw 'Não foi possível obter POSTGRES_USER e POSTGRES_DB do container.'
                }

                $samples = ((Invoke-Docker -DockerArguments @(
                    'compose', 'exec', '-T', 'postgres', 'psql',
                    '-U', $databaseSettings[0], '-d', $databaseSettings[1],
                    '-tAc', 'SELECT count(*) FROM telemetry;'
                )) | Out-String).Trim()
                if ($samples -notmatch '^\d+$') {
                    throw "A consulta retornou uma contagem inválida: '$samples'."
                }
                Set-Step $current 'done' "$samples amostras persistidas no PostgreSQL."
            }
            catch {
                $persistenceWarning = $_.Exception.Message
                $detail = "Contagem indisponível; o volume será preservado pelo docker compose stop. Motivo: $persistenceWarning"
                Write-Warning $detail
                Set-Step $current 'done' $detail
            }

            $current = 'containers'
            Set-Step $current 'active' 'Parando backend, PostgreSQL e simulador...'
            $containersStopped = $false
            for ($attempt = 1; $attempt -le 3; $attempt++) {
                try {
                    Invoke-Docker -DockerArguments @('compose', 'stop')
                    $containersStopped = $true
                    break
                }
                catch {
                    if ($attempt -eq 3) { throw }
                    Write-Warning "docker compose stop falhou (tentativa $attempt de 3): $($_.Exception.Message)"
                    Start-Sleep -Seconds 2
                }
            }
            if (-not $containersStopped) {
                throw 'Não foi possível parar os containers após três tentativas.'
            }
            Set-Step $current 'done' 'Todos os containers parados; volume do banco preservado.'

            $current = 'safe'
            Set-Step $current 'active' 'Conferindo processos remanescentes...'
            $remanescentes = @(Get-CimInstance Win32_Process | Where-Object {
                $_.CommandLine -match 'gateway[\\/]src[\\/]index\.js|plc-simulator\.js|node-api[\\/]server\.js'
            })
            if ($remanescentes.Count -gt 0) {
                $nomes = ($remanescentes | ForEach-Object { "PID $($_.ProcessId)" }) -join ', '
                throw "Processos da PI40 ainda ativos: $nomes"
            }
            Set-Step $current 'done' 'Nenhum processo da PI40 em execução. Não use docker compose down -v.'
            $message = 'Encerramento seguro concluído.'
            if ($persistenceWarning) {
                $message += " Aviso: a contagem de amostras não foi confirmada: $persistenceWarning"
            }
            Write-Status -State 'done' -Message $message
            Write-Host 'PI40 encerrada com segurança. É seguro desligar o computador.'
        }
        catch {
            Set-Step $current 'error' $_.Exception.Message
            Write-Status -State 'error' -Message $_.Exception.Message
            throw
        }
    }

    'Start' {
        Ensure-Administrator
        Initialize-Steps @(
            'containers|Iniciar backend e PostgreSQL|Sobe os containers do Compose; o simulador permanece parado.',
            'health|Aguardar API|GET /health do backend.',
            'gateway|Iniciar serviço PI40Gateway|Retoma a leitura ADS do host.',
            'line|Aguardar leitura da linha|Heartbeat e telemetria de Linha-01.',
            'ready|Plataforma pronta|Ao concluir, o dashboard pode ser aberto.'
        )

        $current = 'containers'
        try {
            Set-Step $current 'active' 'Subindo backend e PostgreSQL...'
            Invoke-Docker -DockerArguments @('compose', 'up', '-d', 'backend', 'postgres')
            Set-Step $current 'done' 'Containers em execução.'

            $current = 'health'
            Set-Step $current 'active' 'Aguardando /health...'
            if (-not (Wait-ForUrl -Url "$backendUrl/health")) {
                throw 'A API não respondeu /health no tempo esperado.'
            }
            Set-Step $current 'done' 'Backend respondeu com sucesso.'

            $current = 'gateway'
            Set-Step $current 'active' 'Iniciando o serviço PI40Gateway...'
            Invoke-ServiceAction -ServiceAction 'Start'
            if (-not (Wait-ServiceState -Desired 'Running')) {
                throw "O serviço $serviceId não iniciou no tempo esperado."
            }
            Set-Step $current 'done' 'Serviço PI40Gateway em execução.'

            $current = 'line'
            Set-Step $current 'active' 'Aguardando heartbeat e telemetria...'
            $online = $false
            for ($i = 0; $i -lt 45; $i++) {
                try {
                    $connection = Invoke-RestMethod -UseBasicParsing -TimeoutSec 3 "$backendUrl/api/machines/1/connection"
                    if ($connection.state -eq 'online') { $online = $true; break }
                }
                catch { }
                Start-Sleep -Seconds 2
            }
            if ($online) {
                Set-Step $current 'done' 'Gateway e CLP respondendo; telemetria em andamento.'
            }
            else {
                Set-Step $current 'error' 'Sem comunicação com a linha. Verifique se o PLC está conectado no TwinCAT XAE e se o runtime está em Run.'
            }

            $current = 'ready'
            if ($online) {
                Set-Step $current 'done' 'Abrindo a tela de inicialização em http://localhost:3000/?boot=1.'
                Write-Status -State 'done' -Message 'PI40 pronta para uso.'
            }
            else {
                Set-Step $current 'done' 'Plataforma no ar, mas sem leitura do CLP.'
                Write-Status -State 'error' -Message 'PI40 no ar; a linha ainda não está respondendo.'
            }

            Write-Host 'Inicialização da PI40 concluída.'
        }
        catch {
            Set-Step $current 'error' $_.Exception.Message
            Write-Status -State 'error' -Message $_.Exception.Message
            throw
        }
    }
}
