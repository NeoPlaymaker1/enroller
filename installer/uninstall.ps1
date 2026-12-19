$ErrorActionPreference = 'Stop'
$taskName = 'ClubEsmeraldaHikEnrollerLegacy'
$destination = Join-Path $env:ProgramData 'ClubEsmeralda\HikEnrollerAgent'
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$admin = New-Object Security.Principal.WindowsPrincipal($identity)
if (-not $admin.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    $arguments = '-NoProfile -ExecutionPolicy Bypass -File "' + $PSCommandPath + '"'
    $elevated = Start-Process -FilePath powershell.exe -ArgumentList $arguments -Verb RunAs -Wait -PassThru
    exit $elevated.ExitCode
}
$task = Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
if ($task) {
    Stop-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
    Unregister-ScheduledTask -TaskName $taskName -Confirm:$false
}
$running = @(Get-CimInstance Win32_Process -Filter "Name = 'HikEnrollerAgent.exe'" |
    Where-Object { $_.ExecutablePath -and [string]::Equals(
        [IO.Path]::GetFullPath($_.ExecutablePath), (Join-Path $destination 'HikEnrollerAgent.exe'),
        [StringComparison]::OrdinalIgnoreCase) })
foreach ($process in $running) { Stop-Process -Id $process.ProcessId -Force }
if ($running.Count) { Start-Sleep -Milliseconds 500 }
if (Test-Path -LiteralPath $destination -PathType Container) {
    Remove-Item -LiteralPath $destination -Recurse -Force
}
Write-Host 'Agente de esta PC desinstalado.' -ForegroundColor Green
