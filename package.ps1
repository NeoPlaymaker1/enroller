param([Parameter(Mandatory = $true)][string]$SdkZip)
$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$stage = Join-Path $root 'dist\stage-public'
$package = Join-Path $stage 'ClubEsmeralda-Enrollador-v13-Compatible'
$release = Join-Path $root 'dist\ClubEsmeralda-Enrollador-v13-Compatible-v1.0.2-SIN-FIRMA.zip'
if (-not (Test-Path -LiteralPath $SdkZip -PathType Leaf)) { throw 'No se encontró el ZIP original del SDK.' }
New-Item -ItemType Directory -Path $package -Force | Out-Null
$sdkStage = Join-Path $stage 'sdk-source'
Expand-Archive -LiteralPath $SdkZip -DestinationPath $sdkStage -Force
if (-not (Test-Path -LiteralPath (Join-Path $sdkStage 'sdk\HCNetSDK.dll') -PathType Leaf)) {
    throw 'El ZIP original no contiene sdk\HCNetSDK.dll.'
}
New-Item -ItemType Directory -Path (Join-Path $package 'sdk') -Force | Out-Null
Copy-Item -Path (Join-Path $sdkStage 'sdk\*') -Destination (Join-Path $package 'sdk') -Recurse -Force
foreach ($project in @('HikEnroller', 'HikEnrollerAgent')) {
    $path = Join-Path $root "src\$project\$project.csproj"
    $output = Join-Path $stage $project
    dotnet publish $path -c Release -r win-x64 --self-contained true -p:PublishSingleFile=true -o $output
    if ($LASTEXITCODE -ne 0) { throw "Falló la compilación de $project." }
    Copy-Item -LiteralPath (Join-Path $output "$project.exe") -Destination $package -Force
}
Copy-Item -LiteralPath (Join-Path $root 'installer\install.ps1'),(Join-Path $root 'installer\run.ps1'),
    (Join-Path $root 'installer\status.ps1'),(Join-Path $root 'installer\uninstall.ps1'),
    (Join-Path $root 'installer\Instalar.cmd'),(Join-Path $root 'installer\Comprobar.cmd'),
    (Join-Path $root 'installer\Desinstalar.cmd') -Destination $package
Compress-Archive -Path (Join-Path $package '*') -DestinationPath $release -CompressionLevel Optimal -Force
Get-FileHash -LiteralPath $release -Algorithm SHA256
