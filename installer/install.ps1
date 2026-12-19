param([string]$SdkZip)
$ErrorActionPreference = 'Stop'
trap {
    Write-Host ('ERROR DEL INSTALADOR: ' + $_.Exception.Message) -ForegroundColor Red
    if ((New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())).IsInRole(
            [Security.Principal.WindowsBuiltInRole]::Administrator)) {
        Read-Host 'Toma una foto de este error y presiona Enter para cerrar' | Out-Null
    }
    exit 1
}

$source = $PSScriptRoot
Write-Host 'Paso 1/5: verificando archivos del instalador...'
if (-not (Test-Path -LiteralPath (Join-Path $source 'HikEnrollerAgent.exe') -PathType Leaf) -and
    (Test-Path -LiteralPath (Join-Path $source 'descargar-instalar.ps1') -PathType Leaf)) {
    & (Join-Path $source 'descargar-instalar.ps1')
    return
}
$taskName = 'ClubEsmeraldaHikEnrollerLegacy'
$destination = Join-Path $env:ProgramData 'ClubEsmeralda\HikEnrollerAgent'
$legacy = Join-Path $env:LOCALAPPDATA 'ClubEsmeralda\HikEnrollerAgent'
$legacyShortcut = Join-Path ([Environment]::GetFolderPath('Startup')) 'Club Esmeralda - Enrollador.lnk'
if (-not $SdkZip) {
    $downloadedV13 = Join-Path $env:USERPROFILE 'Downloads\ClubEsmeralda-HikEnroller-Automatico-LAN-v13.zip'
    if (Test-Path -LiteralPath $downloadedV13 -PathType Leaf) { $SdkZip = $downloadedV13 }
}
foreach ($file in @('HikEnrollerAgent.exe','HikEnroller.exe','run.ps1')) {
    if (-not (Test-Path -LiteralPath (Join-Path $source $file) -PathType Leaf)) {
        throw "Falta $file. Extrae el ZIP completo antes de instalar."
    }
}

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$admin = New-Object Security.Principal.WindowsPrincipal($identity)
if (-not $admin.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host 'Solicitando permisos de administrador...'
    $arguments = '-NoProfile -ExecutionPolicy Bypass -File "' + $PSCommandPath + '"'
    if ($SdkZip) { $arguments += ' -SdkZip "' + $SdkZip + '"' }
    $elevated = Start-Process -FilePath powershell.exe -ArgumentList $arguments -Verb RunAs -Wait -PassThru
    exit $elevated.ExitCode
}

Write-Host 'Paso 2/5: comprobando agentes instalados...'
$newAgent = Join-Path $env:LOCALAPPDATA 'ClubEsmeralda\HikEnrollerAgent-v17\HikEnrollerAgent.exe'
$activeNew = @(Get-CimInstance Win32_Process -Filter "Name = 'HikEnrollerAgent.exe'" |
    Where-Object { $_.ExecutablePath -and [string]::Equals(
        [IO.Path]::GetFullPath($_.ExecutablePath), [IO.Path]::GetFullPath($newAgent),
        [StringComparison]::OrdinalIgnoreCase) })
if ($activeNew.Count) { throw 'El agente v20 ya ocupa el puerto 49176 en esta PC.' }

Add-Type -AssemblyName System.Security
$existing = Join-Path $destination 'config.json'
$oldConfig = Join-Path $legacy 'config.json'
$config = if (Test-Path -LiteralPath $existing -PathType Leaf) {
    Get-Content -LiteralPath $existing -Raw | ConvertFrom-Json
} else { $null }

if (-not $config) {
    $old = if (Test-Path -LiteralPath $oldConfig -PathType Leaf) {
        Get-Content -LiteralPath $oldConfig -Raw | ConvertFrom-Json
    } else { $null }
    $hostAddress = if ($old) { [string]$old.host } else { (Read-Host 'IP del enrollador Hikvision').Trim() }
    $parsed = $null
    if (-not [Net.IPAddress]::TryParse($hostAddress, [ref]$parsed) -or
        $parsed.AddressFamily -ne [Net.Sockets.AddressFamily]::InterNetwork) { throw 'IP del enrollador inválida.' }
    $port = if ($old) { [int]$old.port } else { 0 }
    if (-not $old) {
        $portText = Read-Host 'Puerto SDK [8000]'
        if (-not $portText) { $portText = '8000' }
        if (-not [int]::TryParse($portText, [ref]$port)) { throw 'Puerto inválido.' }
    }
    if ($port -lt 1 -or $port -gt 65535) { throw 'Puerto inválido.' }
    $user = if ($old) { [string]$old.user } else { (Read-Host 'Usuario del enrollador [admin]').Trim() }
    if (-not $user) { $user = 'admin' }
    $password = if ($old -and $old.password) {
        try { ConvertTo-SecureString ([string]$old.password) }
        catch { Write-Host 'Ingresa otra vez la contraseña del equipo.'; Read-Host 'Contraseña del enrollador' -AsSecureString }
    } else { Read-Host 'Contraseña del enrollador' -AsSecureString }
    if (-not $password -or $password.Length -eq 0) { throw 'Falta la contraseña.' }
    $pointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($password)
    try {
        $clear = [Text.Encoding]::UTF8.GetBytes([Runtime.InteropServices.Marshal]::PtrToStringBSTR($pointer))
        try {
            $protected = [Security.Cryptography.ProtectedData]::Protect(
                $clear, $null, [Security.Cryptography.DataProtectionScope]::LocalMachine)
            $encryptedPassword = [Convert]::ToBase64String($protected)
        } finally { [Array]::Clear($clear, 0, $clear.Length) }
    } finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($pointer) }
    $config = [pscustomobject]@{
        host = $hostAddress; port = $port; user = $user; password = $encryptedPassword
        allowedOrigins = if ($old) { [string]$old.allowedOrigins } else { '' }
    }
}

$origins = @(([string]$config.allowedOrigins -split ';') | ForEach-Object { $_.Trim() } | Where-Object { $_ })
$origins += @('http://localhost:3000','http://127.0.0.1:3000',
    'https://clubesmeralda.arwantech.com','https://stg.d1vhflqcgzqb4v.amplifyapp.com')
$config.allowedOrigins = (@($origins | Select-Object -Unique) -join ';')

$sdkSource = if (Test-Path -LiteralPath (Join-Path $source 'sdk\HCNetSDK.dll')) {
    Join-Path $source 'sdk'
} elseif (Test-Path -LiteralPath (Join-Path $destination 'sdk\HCNetSDK.dll')) {
    Join-Path $destination 'sdk'
} elseif (Test-Path -LiteralPath (Join-Path $legacy 'sdk\HCNetSDK.dll')) {
    Join-Path $legacy 'sdk'
} elseif ($SdkZip) {
    if (-not (Test-Path -LiteralPath $SdkZip -PathType Leaf)) { throw 'No se encontró el ZIP del SDK.' }
    $temporary = Join-Path $env:TEMP ('ClubEsmeralda-Enroller-' + [Guid]::NewGuid().ToString('N'))
    Expand-Archive -LiteralPath $SdkZip -DestinationPath $temporary
    Join-Path $temporary 'sdk'
} else {
    $SdkZip = (Read-Host 'Ruta completa del ZIP original v13 con el SDK').Trim('"')
    if (-not (Test-Path -LiteralPath $SdkZip -PathType Leaf)) {
        throw 'Falta el SDK. Indica el ZIP original de la v13.'
    }
    $temporary = Join-Path $env:TEMP ('ClubEsmeralda-Enroller-' + [Guid]::NewGuid().ToString('N'))
    Expand-Archive -LiteralPath $SdkZip -DestinationPath $temporary
    Join-Path $temporary 'sdk'
}
if (-not (Test-Path -LiteralPath (Join-Path $sdkSource 'HCNetSDK.dll') -PathType Leaf)) {
    throw 'No se encontró HCNetSDK.dll en el SDK indicado.'
}

Write-Host 'Paso 3/5: copiando SDK y configuracion local...'
$task = Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
if ($task) { Stop-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue }
$oldProcesses = @(Get-CimInstance Win32_Process -Filter "Name = 'HikEnrollerAgent.exe'" |
    Where-Object { $_.ExecutablePath -and
        ([string]::Equals([IO.Path]::GetFullPath($_.ExecutablePath),
            (Join-Path $legacy 'HikEnrollerAgent.exe'), [StringComparison]::OrdinalIgnoreCase) -or
         [string]::Equals([IO.Path]::GetFullPath($_.ExecutablePath),
            (Join-Path $destination 'HikEnrollerAgent.exe'), [StringComparison]::OrdinalIgnoreCase)) })
foreach ($process in $oldProcesses) { Stop-Process -Id $process.ProcessId -Force }
if ($oldProcesses.Count) { Start-Sleep -Milliseconds 500 }

New-Item -ItemType Directory -Path (Join-Path $destination 'sdk') -Force | Out-Null
& icacls.exe $destination /inheritance:r /grant:r '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-544:(OI)(CI)F' | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'No se pudieron proteger los archivos del agente.' }
Copy-Item -LiteralPath (Join-Path $source 'HikEnrollerAgent.exe'),
    (Join-Path $source 'HikEnroller.exe'),(Join-Path $source 'run.ps1') -Destination $destination -Force
if (-not [string]::Equals([IO.Path]::GetFullPath($sdkSource),
        [IO.Path]::GetFullPath((Join-Path $destination 'sdk')), [StringComparison]::OrdinalIgnoreCase)) {
    Copy-Item -Path (Join-Path $sdkSource '*') -Destination (Join-Path $destination 'sdk') -Recurse -Force
}
if ($temporary) {
    $tempRoot = [IO.Path]::GetFullPath($env:TEMP).TrimEnd('\') + '\'
    $tempTarget = [IO.Path]::GetFullPath($temporary)
    if (-not $tempTarget.StartsWith($tempRoot, [StringComparison]::OrdinalIgnoreCase)) {
        throw 'La carpeta temporal está fuera de TEMP; no se eliminó.'
    }
    Remove-Item -LiteralPath $tempTarget -Recurse -Force
}
$config | ConvertTo-Json -Depth 3 | Set-Content -LiteralPath $existing -Encoding UTF8

Write-Host 'Paso 4/5: creando e iniciando la tarea de Windows...'
$arguments = '-NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File "' + (Join-Path $destination 'run.ps1') + '"'
$action = New-ScheduledTaskAction -Execute (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe') -Argument $arguments -WorkingDirectory $destination
$trigger = New-ScheduledTaskTrigger -AtLogOn -User $identity.Name
$principal = New-ScheduledTaskPrincipal -UserId $identity.Name -LogonType Interactive -RunLevel Highest
$settings = New-ScheduledTaskSettingsSet -RestartCount 999 -RestartInterval (New-TimeSpan -Minutes 1) `
    -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable `
    -ExecutionTimeLimit (New-TimeSpan -Seconds 0) -MultipleInstances IgnoreNew -Hidden
Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger -Principal $principal `
    -Settings $settings -Force | Out-Null
if (Test-Path -LiteralPath $legacyShortcut -PathType Leaf) {
    $shortcut = (New-Object -ComObject WScript.Shell).CreateShortcut($legacyShortcut)
    if ($shortcut.Arguments -like '*HikEnrollerAgent*run.ps1*') {
        Remove-Item -LiteralPath $legacyShortcut -Force
    }
}
Get-NetFirewallRule -DisplayName 'Club Esmeralda - Hik Enroller' -ErrorAction SilentlyContinue |
    Remove-NetFirewallRule -ErrorAction SilentlyContinue
Start-ScheduledTask -TaskName $taskName
Write-Host 'Paso 5/5: esperando respuesta del agente local (hasta 60 segundos)...'
$ready = $false
$timer = [Diagnostics.Stopwatch]::StartNew()
while ($timer.ElapsedMilliseconds -lt 60000) {
    try {
        $request = [Net.HttpWebRequest]::Create('http://127.0.0.1:49176/health')
        $request.Proxy = $null
        $request.Headers['Origin'] = 'https://clubesmeralda.arwantech.com'
        $request.Timeout = [Math]::Max(1, [Math]::Min(1000, [int](60000 - $timer.ElapsedMilliseconds)))
        $request.ReadWriteTimeout = $request.Timeout
        $response = $request.GetResponse()
        try {
            $reader = [IO.StreamReader]::new($response.GetResponseStream())
            try { $health = $reader.ReadToEnd() | ConvertFrom-Json }
            finally { $reader.Dispose() }
        } finally { $response.Dispose() }
        if ($health.available -eq $true) { $ready = $true; break }
    } catch { }
    Start-Sleep -Milliseconds 250
}
if (-not $ready) {
    $taskInfo = Get-ScheduledTaskInfo -TaskName $taskName -ErrorAction SilentlyContinue
    if ($taskInfo) { Write-Host "Ultimo resultado de la tarea: $($taskInfo.LastTaskResult)" }
    $errorLog = Join-Path $destination 'agent-error.log'
    if (Test-Path -LiteralPath $errorLog -PathType Leaf) {
        Write-Host 'Ultimas lineas del agente:'
        Get-Content -LiteralPath $errorLog -Tail 15 | ForEach-Object { Write-Host $_ }
    }
    throw 'La tarea se creó, pero el agente no respondió en 127.0.0.1:49176. Revisa la tarea en el Programador de tareas.'
}
Write-Host 'Instalado para esta PC; el agente escucha solo en 127.0.0.1:49176.' -ForegroundColor Green
Write-Host 'La tarea se inicia al entrar a Windows y se reinicia si el agente falla.'
