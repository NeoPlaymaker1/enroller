$ErrorActionPreference = 'Stop'
$taskName = 'ClubEsmeraldaHikEnrollerLegacy'
$healthy = $false
try {
    $response = Invoke-RestMethod 'http://127.0.0.1:49176/health' `
        -Headers @{ Origin = 'https://clubesmeralda.arwantech.com' } -TimeoutSec 3
    if ($response.available -ne $true) { throw 'El agente respondió, pero no está disponible.' }
    Write-Host 'Agente local activo en esta PC.' -ForegroundColor Green
    $healthy = $true
} catch {
    Write-Host 'El agente no responde en 127.0.0.1:49176.' -ForegroundColor Red
    Write-Host $_.Exception.Message
}
$task = Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
if ($task) { Write-Host "Tarea de Windows: $($task.State)" }
else { Write-Host 'La tarea no aparece para esta cuenta. Ejecuta Comprobar.cmd como administrador para consultarla.' -ForegroundColor Yellow }
if (-not $healthy) {
    $errorLog = Join-Path $env:ProgramData 'ClubEsmeralda\HikEnrollerAgent\agent-error.log'
    if (Test-Path -LiteralPath $errorLog -PathType Leaf) {
        Write-Host 'Ultimas lineas del agente:'
        Get-Content -LiteralPath $errorLog -Tail 15 | ForEach-Object { Write-Host $_ }
    }
}
if (-not $healthy) { exit 1 }
