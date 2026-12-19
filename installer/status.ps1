$ErrorActionPreference = 'Stop'
$taskName = 'ClubEsmeraldaHikEnrollerLegacy'
$task = Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
if (-not $task) { throw 'No se encontró la tarea del enrollador.' }
Write-Host "Tarea: $($task.State)"
$response = Invoke-RestMethod 'http://127.0.0.1:49176/health' `
    -Headers @{ Origin = 'https://clubesmeralda.arwantech.com' } -TimeoutSec 3
if ($response.available -ne $true) { throw 'El agente respondió, pero no está disponible.' }
Write-Host 'Agente local activo en esta PC.' -ForegroundColor Green
