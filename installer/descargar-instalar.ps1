param([string]$ArchivePath, [switch]$VerifyOnly)
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$name = 'ClubEsmeralda-Enrollador-v13-Compatible-v1.0.6-SIN-FIRMA.zip'
$url = "https://github.com/NeoPlaymaker1/enroller/releases/download/v1.0.6/$name"
$expectedHash = '6CFABB8FD9B2A1C1A4D2AF8CF426D7A9A6134EF715871524B27AFD34F1154590'
$temporary = Join-Path $env:TEMP ('ClubEsmeralda-Enrollador-' + [Guid]::NewGuid().ToString('N'))
$downloaded = -not $ArchivePath
if ($downloaded) { $ArchivePath = Join-Path $temporary $name }

try {
    New-Item -ItemType Directory -Path $temporary -Force | Out-Null
    if ($downloaded) {
        Write-Host 'Descargando el instalador completo con el SDK desde GitHub...'
        Invoke-WebRequest -Uri $url -OutFile $ArchivePath -UseBasicParsing -TimeoutSec 300
    }
    if (-not (Test-Path -LiteralPath $ArchivePath -PathType Leaf)) { throw 'No se encontró el ZIP del instalador.' }
    $hash = (Get-FileHash -LiteralPath $ArchivePath -Algorithm SHA256).Hash
    if (-not [string]::Equals($hash, $expectedHash, [StringComparison]::OrdinalIgnoreCase)) {
        throw 'El ZIP descargado no coincide con la versión publicada. No se instalará.'
    }
    $extracted = Join-Path $temporary 'extraido'
    Expand-Archive -LiteralPath $ArchivePath -DestinationPath $extracted
    foreach ($file in @('HikEnrollerAgent.exe', 'HikEnroller.exe', 'sdk\HCNetSDK.dll', 'install.ps1')) {
        if (-not (Test-Path -LiteralPath (Join-Path $extracted $file) -PathType Leaf)) {
            throw "El paquete está incompleto: falta $file."
        }
    }
    Write-Host 'Paquete completo e íntegro.' -ForegroundColor Green
    if ($VerifyOnly) { return }
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $extracted 'install.ps1')
    if ($LASTEXITCODE -ne 0) { throw "La instalación terminó con el código $LASTEXITCODE." }
} finally {
    $tempRoot = [IO.Path]::GetFullPath($env:TEMP).TrimEnd('\') + '\'
    $target = [IO.Path]::GetFullPath($temporary)
    if (-not $target.StartsWith($tempRoot, [StringComparison]::OrdinalIgnoreCase)) {
        throw 'La carpeta temporal está fuera de TEMP; no se eliminó.'
    }
    if (Test-Path -LiteralPath $target -PathType Container) {
        Remove-Item -LiteralPath $target -Recurse -Force
    }
}
