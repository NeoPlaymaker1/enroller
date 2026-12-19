$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$stage = Join-Path $root 'dist\stage-public'
$package = Join-Path $stage 'ClubEsmeralda-Enrollador-v13-Compatible'
$release = Join-Path $root 'dist\ClubEsmeralda-Enrollador-v13-Compatible-v1.0.1-SIN-SDK-SIN-FIRMA.zip'
New-Item -ItemType Directory -Path $package -Force | Out-Null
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
